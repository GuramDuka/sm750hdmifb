#!/bin/sh
# SPDX-License-Identifier: GPL-2.0-only
#
# Colour-correction gate. It compiles the table builder from src/sm750_color.h
# on the host with stub u8/u16/s32 typedefs, then checks the tone curve, the
# quantiser bounds and the runtime rebuild path in src/sm750_drm.c.
#
# Invoked from tests/check-drm-policy.sh, so the documented count of 18
# `make check` recipe commands is unchanged.
set -eu
export TMPDIR=${TMPDIR:-/mega/tmp/sm750/tmp}

project_dir=$(CDPATH= cd -- "$(dirname -- "$0")/.." && pwd)

single_dir=
if [ "${1:-}" = "--single" ]; then
	[ -n "${2:-}" ] || { echo "--single needs a directory" >&2; exit 2; }
	single_dir=$2
fi

# Neutral tables captured from the 0.6.15 init loop before the curve existed:
# a byte-for-byte baseline, so a curve change cannot silently alter the
# neutral rendering.
baseline_red=31d7e44a79dcb01caff5a342be1d2770754c00cc238c67838017c4eb0f743eac
baseline_green=a5a1496d6ca4f791500e89a36ab56aa0a10ec81104d7495ebe988240d0febebb

assertions=0
controls=0

fail() {
	echo "FAIL: $*" >&2
	exit 1
}
require_in() { # text literal message
	printf '%s\n' "$1" | grep -F -- "$2" >/dev/null || fail "$3"
	assertions=$((assertions + 1))
}
require_file() { # file literal message
	grep -F -- "$2" "$1" >/dev/null || fail "$3"
	assertions=$((assertions + 1))
}

if [ -n "$single_dir" ]; then
	color_header=$single_dir/sm750_color.h
	drm_source=$single_dir/sm750_drm.c
	include_dir=$single_dir
else
	color_header=$project_dir/src/sm750_color.h
	drm_source=$project_dir/src/sm750_drm.c
	include_dir=$project_dir/src
fi

work=$(mktemp -d "${TMPDIR}/check-color-correction.XXXXXX")
trap 'rm -rf "$work"' EXIT INT TERM

cat >"$work/harness.c" <<'HARNESS'
#include <stdio.h>
#include <stdlib.h>
#include <string.h>

typedef unsigned char u8;
typedef unsigned short u16;
typedef int s32;

#include "sm750_color.h"

#define TABLE_BYTES ((size_t)SM750_COLOR_POSITION_COUNT * \
		     SM750_COLOR_VALUE_COUNT)

static u8 red_t[SM750_COLOR_POSITION_COUNT][SM750_COLOR_VALUE_COUNT];
static u8 blue_t[SM750_COLOR_POSITION_COUNT][SM750_COLOR_VALUE_COUNT];
static u8 green_t[SM750_COLOR_POSITION_COUNT][SM750_COLOR_VALUE_COUNT];

static int write_table(const char *prefix, const char *name, u8 *table)
{
	char path[4096];
	FILE *file;
	int written;

	snprintf(path, sizeof(path), "%s.%s", prefix, name);
	file = fopen(path, "wb");
	if (!file)
		return 1;
	written = fwrite(table, 1, TABLE_BYTES, file);
	fclose(file);
	return written == (int)TABLE_BYTES ? 0 : 1;
}

static int load_table(const char *path, u8 *table)
{
	FILE *file = fopen(path, "rb");
	int read;

	if (!file)
		return 1;
	read = fread(table, 1, TABLE_BYTES, file);
	fclose(file);
	return read == (int)TABLE_BYTES ? 0 : 1;
}

int main(int argc, char **argv)
{
	struct sm750_color color = SM750_COLOR_NEUTRAL;
	u8 table[TABLE_BYTES];
	unsigned long long total = 0;
	unsigned int index, max = 0, min = 255;
	int pivot = 128;

	if (argc < 2)
		return 2;

	if (!strcmp(argv[1], "dump")) {
		if (argc != 9)
			return 2;
		color.brightness = atoi(argv[3]);
		color.contrast = atoi(argv[4]);
		color.gain_red = atoi(argv[5]);
		color.gain_green = atoi(argv[6]);
		color.gain_blue = atoi(argv[7]);
		color.green_percent = atoi(argv[8]);
		sm750_color_build_tables(red_t, blue_t, green_t, &color);
		if (write_table(argv[2], "red", &red_t[0][0]))
			return 1;
		if (write_table(argv[2], "blue", &blue_t[0][0]))
			return 1;
		return write_table(argv[2], "green", &green_t[0][0]);
	}
	if (!strcmp(argv[1], "tone")) {
		if (argc != 6)
			return 2;
		printf("%d\n", sm750_color_tone(atoi(argv[5]), atoi(argv[2]),
						atoi(argv[3]), atoi(argv[4])));
		return 0;
	}
	if (argc < 3 || load_table(argv[2], table))
		return 2;
	if (!strcmp(argv[1], "sum")) {
		for (index = 0; index < TABLE_BYTES; index++)
			total += table[index];
		printf("%llu\n", total);
		return 0;
	}
	if (!strcmp(argv[1], "dev")) {
		if (argc > 3)
			pivot = atoi(argv[3]);
		for (index = 0; index < TABLE_BYTES; index++)
			total += table[index] > pivot ? table[index] - pivot :
				pivot - table[index];
		printf("%llu\n", total);
		return 0;
	}
	if (!strcmp(argv[1], "max")) {
		for (index = 0; index < TABLE_BYTES; index++)
			if (table[index] > max)
				max = table[index];
		printf("%u\n", max);
		return 0;
	}
	if (!strcmp(argv[1], "min")) {
		for (index = 0; index < TABLE_BYTES; index++)
			if (table[index] < min)
				min = table[index];
		printf("%u\n", min);
		return 0;
	}
	if (!strcmp(argv[1], "entry")) {
		if (argc != 4 || (unsigned int)atoi(argv[3]) >= TABLE_BYTES)
			return 2;
		printf("%u\n", table[atoi(argv[3])]);
		return 0;
	}
	return 2;
}
HARNESS

"${CC:-cc}" -O2 -Wall -Wextra -Werror -I"$include_dir" \
	-o "$work/harness" "$work/harness.c" ||
	fail "the colour table builder does not compile on the host"

harness=$work/harness
dump_tables() { # prefix brightness contrast gain_r gain_g gain_b green_pct
	"$harness" dump "$work/$1" "$2" "$3" "$4" "$5" "$6" "$7" || exit 1
}

# (a) Neutral settings reproduce the captured baseline byte for byte, and the
# red and blue tables agree while both gains are neutral.
dump_tables neutral 0 0 100 100 100 100
[ "$(sha256sum "$work/neutral.red" | cut -d' ' -f1)" = "$baseline_red" ] ||
	fail "(a) the neutral red table no longer matches the captured baseline"
assertions=$((assertions + 1))
[ "$(sha256sum "$work/neutral.green" | cut -d' ' -f1)" = "$baseline_green" ] ||
	fail "(a) the neutral green table no longer matches the captured baseline"
assertions=$((assertions + 1))
cmp -s "$work/neutral.red" "$work/neutral.blue" ||
	fail "(a) the neutral red and blue tables diverge"
assertions=$((assertions + 1))
neutral_red_sum=$("$harness" sum "$work/neutral.red")
neutral_green_sum=$("$harness" sum "$work/neutral.green")
neutral_red_dev=$("$harness" dev "$work/neutral.red" 15)

# (b) A positive brightness offset lifts every code, so the table mean rises.
dump_tables bright 20 0 100 100 100 100
[ "$("$harness" sum "$work/bright.red")" -gt "$neutral_red_sum" ] ||
	fail "(b) color_brightness=20 does not raise the red codes"
assertions=$((assertions + 1))
[ "$("$harness" sum "$work/bright.green")" -gt "$neutral_green_sum" ] ||
	fail "(b) color_brightness=20 does not raise the green codes"
assertions=$((assertions + 1))

# (c) Negative contrast pulls both sides toward the 128 pivot: the codes
# spread less around mid grey and the peak code drops.
dump_tables flat 0 -50 100 100 100 100
[ "$("$harness" dev "$work/flat.red" 15)" -lt "$neutral_red_dev" ] ||
	fail "(c) color_contrast=-50 does not compress the codes toward mid grey"
assertions=$((assertions + 1))
[ "$("$harness" max "$work/flat.red")" -lt "$("$harness" max "$work/neutral.red")" ] ||
	fail "(c) color_contrast=-50 does not lower the peak code"
assertions=$((assertions + 1))
[ "$("$harness" tone 100 0 -50 200)" -lt 200 ] ||
	fail "(c) the tone curve does not pull a bright value down under -50 contrast"
assertions=$((assertions + 1))
[ "$("$harness" tone 100 0 -50 60)" -gt 60 ] ||
	fail "(c) the tone curve does not pull a dark value up under -50 contrast"
assertions=$((assertions + 1))

# (d) A red gain raises only the red channel.
dump_tables redder 0 0 120 100 100 100
[ "$("$harness" sum "$work/redder.red")" -gt "$neutral_red_sum" ] ||
	fail "(d) color_gain_red=120 does not raise the red codes"
assertions=$((assertions + 1))
cmp -s "$work/redder.green" "$work/neutral.green" ||
	fail "(d) color_gain_red=120 changes the green channel"
assertions=$((assertions + 1))
cmp -s "$work/redder.blue" "$work/neutral.blue" ||
	fail "(d) color_gain_red=120 changes the blue channel"
assertions=$((assertions + 1))

# (e) Codes stay inside their field width and clamp at both ends.
dump_tables hot 100 100 150 150 150 100
[ "$("$harness" max "$work/hot.red")" -le 31 ] ||
	fail "(e) a saturated red table leaves the 5-bit range"
assertions=$((assertions + 1))
[ "$("$harness" max "$work/hot.blue")" -le 31 ] ||
	fail "(e) a saturated blue table leaves the 5-bit range"
assertions=$((assertions + 1))
[ "$("$harness" max "$work/hot.green")" -le 63 ] ||
	fail "(e) a saturated green table leaves the 6-bit range"
assertions=$((assertions + 1))
[ "$("$harness" entry "$work/hot.red" 0)" -eq 31 ] ||
	fail "(e) the tone curve does not clamp at white"
assertions=$((assertions + 1))
dump_tables cold -100 0 100 100 100 100
[ "$("$harness" entry "$work/cold.red" 16383)" -eq 0 ] ||
	fail "(e) the tone curve does not clamp at black"
assertions=$((assertions + 1))
[ "$("$harness" min "$work/cold.green")" -eq 0 ] ||
	fail "(e) the green table does not clamp at black"
assertions=$((assertions + 1))

# (f) dither_green_gain halves the green table alone.
dump_tables halfgreen 0 0 100 100 100 50
[ "$("$harness" sum "$work/halfgreen.green")" -lt "$neutral_green_sum" ] ||
	fail "(f) dither_green_gain=50 does not lower the green codes"
assertions=$((assertions + 1))
cmp -s "$work/halfgreen.red" "$work/neutral.red" ||
	fail "(f) dither_green_gain=50 changes the red channel"
assertions=$((assertions + 1))

# (g) The curve order is gain, brightness, contrast about 128, then clamp.
tone_body=$(sed -n '/^static inline int sm750_color_tone(/,/^}/p' "$color_header")
gain_line=$(printf '%s\n' "$tone_body" | grep -n 'value \* gain_percent' |
	head -n 1 | cut -d: -f1)
bright_line=$(printf '%s\n' "$tone_body" | grep -n 'brightness \* 255' |
	head -n 1 | cut -d: -f1)
contrast_line=$(printf '%s\n' "$tone_body" | grep -n 'delta \* (100 + contrast)' |
	head -n 1 | cut -d: -f1)
clamp_line=$(printf '%s\n' "$tone_body" | grep -n 'scaled > 255' |
	head -n 1 | cut -d: -f1)
[ -n "$gain_line" ] && [ -n "$bright_line" ] && [ -n "$contrast_line" ] &&
	[ -n "$clamp_line" ] ||
	fail "(g) the tone curve no longer holds gain, brightness, contrast and clamp"
[ "$gain_line" -lt "$bright_line" ] && [ "$bright_line" -lt "$contrast_line" ] &&
	[ "$contrast_line" -lt "$clamp_line" ] ||
	fail "(g) the tone curve applies gain, brightness, contrast and clamp out of order"
assertions=$((assertions + 1))

# (h) Every colour parameter is writable at runtime and rebuilds the tables.
for parameter in color_brightness color_contrast color_gain_red \
	color_gain_green color_gain_blue dither_green_gain; do
	require_file "$drm_source" "module_param_cb($parameter, &sm750_color_param_ops," \
		"(h) $parameter is not a runtime-writable parameter"
done
require_file "$drm_source" '&sm750_color_brightness_param, 0644);' \
	"(h) color_brightness is not writable at runtime"
require_file "$drm_source" '&sm750_color_contrast_param, 0644);' \
	"(h) color_contrast is not writable at runtime"
require_file "$drm_source" '&sm750_color_gain_red_param, 0644);' \
	"(h) color_gain_red is not writable at runtime"
require_file "$drm_source" '&sm750_color_gain_green_param, 0644);' \
	"(h) color_gain_green is not writable at runtime"
require_file "$drm_source" '&sm750_color_gain_blue_param, 0644);' \
	"(h) color_gain_blue is not writable at runtime"
require_file "$drm_source" '&sm750_color_gen_green_param, 0644);' \
	"(h) dither_green_gain is not writable at runtime"
require_file "$drm_source" 'module_param_cb(panel_gamma, &sm750_panel_gamma_ops, NULL, 0644);' \
	"(h) panel_gamma is not a runtime-writable parameter"

setter_body=$(sed -n '/^static int sm750_color_param_set(const char \*val,$/,/^}/p' \
	"$drm_source")
require_in "$setter_body" '*param->value = value;' \
	"(h) the colour setter does not store the new value"
require_in "$setter_body" 'ret = sm750_color_apply_locked();' \
	"(h) the colour setter does not rebuild the tables"

apply_body=$(sed -n '/^static int sm750_color_apply_locked(/,/^}/p' "$drm_source")
require_in "$apply_body" 'sm750_dither_init(sdev->dither, &sm750_color_ctx.color);' \
	"(h) the rebuild path does not rebuild the dither tables"
require_in "$apply_body" 'drm_dev_enter(&sdev->drm, &idx)' \
	"(h) the rebuild path does not pin the device"
require_in "$apply_body" 'ret = -EOPNOTSUPP;' \
	"(h) the rebuild path does not refuse a backend without dither tables"
require_in "$apply_body" 'drm_mode_config_helper_suspend(&sdev->drm);' \
	"(h) the rebuild path does not suspend the pipe"
require_in "$apply_body" 'drm_mode_config_helper_resume(&sdev->drm);' \
	"(h) the rebuild path does not resume the pipe"

# (i) panel_gamma is a read-modify-write of PANEL_DISPLAY_CTRL, applied
# silently after a reset or resume and logged only after the resume.  The
# resume re-programs the mode and rewrites PANEL_DISPLAY_CTRL, so the log must
# report a value read back from the register, never the value written before.
gamma_body=$(sed -n '/^static void sm750_panel_gamma_apply(/,/^}/p' "$drm_source")
require_in "$gamma_body" 'u32 value = peek32(PANEL_DISPLAY_CTRL);' \
	"(i) panel_gamma does not read the live display control"
require_in "$gamma_body" 'value |= DISPLAY_CTRL_GAMMA;' \
	"(i) panel_gamma does not set the gamma bit"
require_in "$gamma_body" 'value &= ~DISPLAY_CTRL_GAMMA;' \
	"(i) panel_gamma does not clear the gamma bit"
require_in "$gamma_body" 'poke32(PANEL_DISPLAY_CTRL, value);' \
	"(i) panel_gamma does not write the display control back"
if printf '%s\n' "$gamma_body" | grep -F -- 'panel_gamma=%u applied:' >/dev/null
then
	fail "(i) panel_gamma logs the value it wrote before the resume"
fi
assertions=$((assertions + 1))
gamma_set_body=$(sed -n '/^static int sm750_color_gamma_apply_locked(/,/^}/p' \
	"$drm_source")
require_in "$gamma_set_body" 'sm750_panel_gamma_apply();' \
	"(i) the panel_gamma setter does not apply the bit live"
require_in "$gamma_set_body" 'drm_mode_config_helper_suspend(&sdev->drm);' \
	"(i) the panel_gamma setter does not suspend the pipe"
resume_line=$(printf '%s\n' "$gamma_set_body" |
	grep -n 'drm_mode_config_helper_resume(&sdev->drm);' |
	head -n 1 | cut -d: -f1)
log_line=$(printf '%s\n' "$gamma_set_body" |
	grep -n 'panel_gamma=%u applied: PANEL_DISPLAY_CTRL=0x%08x' |
	head -n 1 | cut -d: -f1)
[ -n "$resume_line" ] && [ -n "$log_line" ] ||
	fail "(i) the panel_gamma setter has no resume and no log"
[ "$log_line" -gt "$resume_line" ] ||
	fail "(i) panel_gamma logs before the resume re-programs the mode"
assertions=$((assertions + 1))
log_value=$(printf '%s\n' "$gamma_set_body" | sed -n "${log_line},/);/p")
require_in "$log_value" 'peek32(PANEL_DISPLAY_CTRL)' \
	"(i) panel_gamma logs a value it did not read back from the register"
hw_init_body=$(sed -n '/^static int sm750_hw_init(/,/^}/p' "$drm_source")
require_in "$hw_init_body" 'sm750_panel_gamma_apply();' \
	"(i) a reset or resume does not re-apply panel_gamma silently"

echo "colour correction checks passed ($assertions assertions)"

# --- planted controls ------------------------------------------------------
# A gate that cannot reject a planted defect is decorative. Each control
# deletes one property in a copy of the sources and requires a named rejection.
plant_no_rounding() {
	# Drop the ordered-quantiser rounding at the top code.
	python3 - "$1/sm750_color.h" <<'MUT'
import sys
p = sys.argv[1]
s = open(p).read()
old = "if (rem * 128 > midpoint && q < max_code)"
new = "if (rem * 128 > midpoint && q < max_code - 1)"
assert s.count(old) == 1, s.count(old)
open(p, 'w').write(s.replace(old, new))
MUT
}
plant_no_brightness() {
	# Ignore the brightness offset in the tone curve.
	python3 - "$1/sm750_color.h" <<'MUT'
import sys
p = sys.argv[1]
s = open(p).read()
old = "\tscaled += brightness * 255 / 100;\n"
new = "\tscaled += brightness * 0 / 100;\n"
assert s.count(old) == 1, s.count(old)
open(p, 'w').write(s.replace(old, new))
MUT
}
plant_no_contrast() {
	# Ignore the contrast term in the tone curve.
	python3 - "$1/sm750_color.h" <<'MUT'
import sys
p = sys.argv[1]
s = open(p).read()
old = "\tscaled = 128 + delta * (100 + contrast) / 100;\n"
new = "\tscaled = 128 + delta * (100 + contrast * 0) / 100;\n"
assert s.count(old) == 1, s.count(old)
open(p, 'w').write(s.replace(old, new))
MUT
}
plant_no_gain() {
	# Ignore the per-channel gain in the tone curve.
	python3 - "$1/sm750_color.h" <<'MUT'
import sys
p = sys.argv[1]
s = open(p).read()
old = "\tint scaled = (value * gain_percent + 50) / 100;\n"
new = "\tint scaled = (value * (gain_percent * 0 + 100) + 50) / 100;\n"
assert s.count(old) == 1, s.count(old)
open(p, 'w').write(s.replace(old, new))
MUT
}
plant_no_clamp() {
	# Let the curve return values outside 0..255.
	python3 - "$1/sm750_color.h" <<'MUT'
import sys
p = sys.argv[1]
s = open(p).read()
old = "\tif (scaled < 0)\n\t\treturn 0;\n\tif (scaled > 255)\n\t\treturn 255;\n"
assert s.count(old) == 1, s.count(old)
open(p, 'w').write(s.replace(old, ""))
MUT
}
plant_no_rebuild() {
	# Accept a colour write without rebuilding the dither tables.
	python3 - "$1/sm750_drm.c" <<'MUT'
import sys
p = sys.argv[1]
s = open(p).read()
old = "\t*param->value = value;\n\tret = sm750_color_apply_locked();\n"
new = "\t*param->value = value;\n\tret = 0;\n"
assert s.count(old) == 1, s.count(old)
open(p, 'w').write(s.replace(old, new))
MUT
}
plant_gamma_literal() {
	# Overwrite the display control instead of read-modify-writing it.
	python3 - "$1/sm750_drm.c" <<'MUT'
import sys
p = sys.argv[1]
s = open(p).read()
old = "\tu32 value = peek32(PANEL_DISPLAY_CTRL);\n"
new = "\tu32 value = 0;\n"
assert s.count(old) == 1, s.count(old)
open(p, 'w').write(s.replace(old, new))
MUT
}

plant_gamma_log_before_resume() {
	# Move the success log back to before the resume that rewrites the mode.
	python3 - "$1/sm750_drm.c" <<'MUT'
import sys
p = sys.argv[1]
s = open(p).read()
start = s.index('\tdrm_info(&sdev->drm,\n\t\t "panel_gamma=%u applied')
end = s.index('peek32(PANEL_DISPLAY_CTRL));\n', start) + \
	len('peek32(PANEL_DISPLAY_CTRL));\n')
log = s[start:end]
s = s[:start] + s[end:]
gstart = s.index('static int sm750_color_gamma_apply_locked(')
anchor = '\tret = drm_mode_config_helper_resume(&sdev->drm);\n'
at = s.index(anchor, gstart)
s = s[:at] + log + s[at:]
assert s.count('panel_gamma=%u applied') == 1, s.count('panel_gamma=%u applied')
open(p, 'w').write(s)
MUT
}

control() { # name plant_fn expected_fragment
	name=$1
	plant=$2
	expected=$3
	dir=$work/control.$name
	mkdir -p "$dir"
	cp "$color_header" "$dir/sm750_color.h"
	cp "$drm_source" "$dir/sm750_drm.c"
	"$plant" "$dir"
	if output=$("$0" --single "$dir" 2>&1); then
		fail "planted control $name was accepted"
	fi
	printf '%s\n' "$output" | grep -F -- "$expected" >/dev/null ||
		fail "planted control $name failed for the wrong reason: $output"
	controls=$((controls + 1))
	echo "negative control $name: rejected ($(printf '%s\n' "$output" |
		head -n 1))"
}

if [ -z "$single_dir" ]; then
	control no_rounding plant_no_rounding \
		"(a) the neutral red table no longer matches the captured baseline"
	control no_brightness plant_no_brightness \
		"(b) color_brightness=20 does not raise the red codes"
	control no_contrast plant_no_contrast \
		"(c) color_contrast=-50 does not compress the codes toward mid grey"
	control no_gain plant_no_gain \
		"(d) color_gain_red=120 does not raise the red codes"
	control no_clamp plant_no_clamp \
		"(e) a saturated red table leaves the 5-bit range"
	control no_rebuild plant_no_rebuild \
		"(h) the colour setter does not rebuild the tables"
	control gamma_literal plant_gamma_literal \
		"(i) panel_gamma does not read the live display control"
	control gamma_log_before_resume plant_gamma_log_before_resume \
		"(i) panel_gamma logs before the resume re-programs the mode"

	echo "colour correction checks passed ($assertions assertions, $controls planted controls)"
fi

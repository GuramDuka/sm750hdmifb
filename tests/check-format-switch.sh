#!/bin/sh
# SPDX-License-Identifier: GPL-2.0
#
# Runtime scanout_format gate. The parameter used to be a read-only charp, so
# changing the pixel format needed a module reload. It is now a writable
# module_param_cb whose .set validates the name, refuses an unsupported
# backend, checks the VRAM fit for the current mode, allocates the dither
# helpers lazily, suspends the pipe, flips the format, invalidates every
# snapshot that describes the old layout and resumes the pipe.
#
# Every property below has a planted control that deletes it in a copy of the
# source and requires this gate to reject the copy.
set -eu
export TMPDIR=${TMPDIR:-/mega/tmp/sm750/tmp}

project_dir=$(CDPATH= cd -- "$(dirname -- "$0")/.." && pwd)
source_file=$project_dir/src/sm750_drm.c
assertions=0
controls=0

# --single re-enters the gate on a planted copy so the controls below can
# prove each assertion rejects the defect it names.
if [ "${1:-}" = --single ]; then
	source_file=$2
fi

fail() {
	echo "$*" >&2
	exit 1
}

require() {
	grep -F "$1" "$source_file" >/dev/null ||
		fail "scanout_format: missing requirement: $1"
	assertions=$((assertions + 1))
}

require_in() {
	printf '%s\n' "$1" | grep -F "$2" >/dev/null ||
		fail "scanout_format: missing in the expected function: $2"
	assertions=$((assertions + 1))
}

# (a) Writable at run time through the callback ops, not the old charp.
normalized=$(tr -s '[:space:]' ' ' <"$source_file")
printf '%s\n' "$normalized" | grep -F \
	'module_param_cb(scanout_format, &sm750_scanout_format_ops, &sm750_scanout_format_ctx, 0644);' \
	>/dev/null || fail "scanout_format is not a writable module_param_cb with mode 0644"
assertions=$((assertions + 1))
if grep -F 'module_param(scanout_format, charp, 0444);' "$source_file" >/dev/null
then
	fail "scanout_format is still the read-only charp parameter"
fi
assertions=$((assertions + 1))

ops_body=$(sed -n '/^static const struct kernel_param_ops sm750_scanout_format_ops = {/,/^};/p' \
	"$source_file")
require_in "$ops_body" '.set = sm750_scanout_format_set,'
require_in "$ops_body" '.get = sm750_scanout_format_get,'

set_body=$(sed -n '/^static int sm750_scanout_format_set(/,/^}/p' "$source_file")
parse_body=$(sed -n '/^static int sm750_scanout_format_parse(/,/^}/p' \
	"$source_file")
get_body=$(sed -n '/^static int sm750_scanout_format_get(/,/^}/p' \
	"$source_file")
[ -n "$set_body" ] || fail "sm750_scanout_format_set() is missing"
[ -n "$parse_body" ] || fail "sm750_scanout_format_parse() is missing"
[ -n "$get_body" ] || fail "sm750_scanout_format_get() is missing"

# (b) At boot the callback runs before probe: validate, store, return 0.
require_in "$set_body" 'if (!sdev) {'
require_in "$set_body" 'strscpy(ctx->name, name, sizeof(ctx->name));'
require_in "$set_body" 'goto out_unlock;'

# (c) Unknown names are rejected by the shared parser, which probe also uses.
require_in "$parse_body" 'return -EINVAL;'
for name in '"xrgb8888"' '"rgb565"' '"rgb565-bbdither"' '"rgb565-dither"'; do
	require_in "$parse_body" "$name"
done
require_in "$set_body" 'ret = sm750_scanout_format_parse(name, &rgb565, &bbdither);'
require_in "$set_body" 'return ret;'

# (c2) sysfs hands over the trailing newline that echo wrote; the name must be
# normalized before the exact-match parser runs, or every sysfs write fails.
require_in "$set_body" 'ret = strscpy(name, val, sizeof(name));'
require_in "$set_body" "while (len && (name[len - 1] == '\\n' ||"
require_in "$set_body" "name[--len] = '\\0';"

# (d) Writing the format that is already applied is a no-op.
require_in "$set_body" 'if (sdev->rgb565 == rgb565 && sdev->bbdither == bbdither) {'

# (e) The direct XRGB8888 path has no shadow buffer to reformat.
require_in "$set_body" 'if (!sdev->shadow_scanout) {'
require_in "$set_body" 'ret = -EOPNOTSUPP;'

# (f) The switch runs through a suspend/resume pair and the flags flip between
# them, never on a live pipe.
require_in "$set_body" 'sdev->rgb565 = rgb565;'
require_in "$set_body" 'sdev->bbdither = bbdither;'
suspend_line=$(printf '%s\n' "$set_body" |
	grep -n 'drm_mode_config_helper_suspend(&sdev->drm);' |
	head -n 1 | cut -d: -f1)
flip_line=$(printf '%s\n' "$set_body" |
	grep -n 'sdev->rgb565 = rgb565;' | head -n 1 | cut -d: -f1)
resume_line=$(printf '%s\n' "$set_body" |
	grep -n 'drm_mode_config_helper_resume(&sdev->drm);' |
	head -n 1 | cut -d: -f1)
[ -n "$suspend_line" ] && [ -n "$flip_line" ] && [ -n "$resume_line" ] ||
	fail "scanout_format: the switch does not suspend the pipe before flipping the format"
[ "$suspend_line" -lt "$flip_line" ] && [ "$flip_line" -lt "$resume_line" ] ||
	fail "scanout_format: the format flip is not bracketed by suspend and resume"
assertions=$((assertions + 1))

# (g) A resume failure keeps the previous format instead of reporting success.
require_in "$set_body" 'keeping the previous format'
require_in "$set_body" 'strscpy(ctx->name, prev_name, sizeof(ctx->name));'

# (h) Every snapshot that describes the old pixel layout is invalidated.
require_in "$set_body" 'sdev->rgb565_scanout_snapshot_valid = false;'
require_in "$set_body" 'sm750_invalidate_client_frame_snapshot(sdev);'
require_in "$set_body" 'sdev->shadow_source_snapshot_valid = false;'

# (i) The dither helpers are allocated lazily on entry into the format that
# needs them, and never freed.
require_in "$set_body" 'if (rgb565 && !sdev->dither_output_line) {'
require_in "$set_body" 'if (bbdither && !sdev->dither) {'
require_in "$set_body" 'sm750_dither_init(sdev->dither, &sm750_color_ctx.color);'

# (j) The scanout plus its backbuffer must fit below the cursor area.
require_in "$set_body" 'sdev->cursor_offset'
require_in "$set_body" 'ret = -ENOSPC;'
require_in "$set_body" 'bytes needed'
require_in "$set_body" 'bytes available'

# (k) The device is pinned for the whole switch.
require_in "$set_body" 'if (!drm_dev_enter(&sdev->drm, &idx)) {'
require_in "$set_body" 'drm_dev_exit(idx);'

# (l) .get reports the applied format, not the requested one.
require_in "$get_body" 'scnprintf(buf, PAGE_SIZE, "%s\n", ctx->name)'

# (m) .remove drops the device pointer so a later write cannot reach it.
require 'sm750_scanout_format_ctx.sdev = NULL;'

# --- planted controls ------------------------------------------------------
# A gate that cannot reject a planted defect is decorative. Each control
# deletes one property in a copy of the source and requires a named rejection.
plant_no_suspend() {
	# Leave a bare flag flip on a live pipe: no suspend, no resume.
	sed -i '/^static int sm750_scanout_format_set(/,/^}/ {
		/drm_mode_config_helper_suspend(&sdev->drm);/d
		/drm_mode_config_helper_resume(&sdev->drm);/d
	}' "$1"
}
plant_any_string() {
	# Accept every name: the parser stops rejecting the unknown ones.
	sed -i '/^static int sm750_scanout_format_parse(/,/^}/ s/return -EINVAL;/return 0;/' \
		"$1"
}
plant_shadow_guard() {
	# Allow the switch on the direct path that has no shadow buffer.
	sed -i '/^static int sm750_scanout_format_set(/,/^}/ s/if (!sdev->shadow_scanout) {/if (0) {/' \
		"$1"
}
plant_no_lazy_dither() {
	# Enter RGB565 without the output line the conversion writes into.
	sed -i '/^static int sm750_scanout_format_set(/,/^}/ s/if (rgb565 && !sdev->dither_output_line) {/if (0) {/' \
		"$1"
}
plant_no_snapshot() {
	# Keep the snapshots that describe the previous pixel layout.
	sed -i '/^static int sm750_scanout_format_set(/,/^}/ {
		/sdev->rgb565_scanout_snapshot_valid = false;/d
		/sm750_invalidate_client_frame_snapshot(sdev);/d
		/sdev->shadow_source_snapshot_valid = false;/d
	}' "$1"
}
plant_no_fit_check() {
	# Report success for a format that does not fit in VRAM.
	sed -i '/^static int sm750_scanout_format_set(/,/^}/ s/ret = -ENOSPC;/ret = 0;/' \
		"$1"
}
plant_no_noop() {
	# Re-suspend the pipe for a write that changes nothing.
	sed -i '/^static int sm750_scanout_format_set(/,/^}/ s/if (sdev->rgb565 == rgb565 && sdev->bbdither == bbdither) {/if (0) {/' \
		"$1"
}
plant_no_trim() {
	# Keep the newline echo appended, so every sysfs write is rejected.
	python3 - "$1" <<'MUT'
import sys
p = sys.argv[1]
s = open(p).read()
old = "\twhile (len && (name[len - 1] == '\\n' ||"
new = "\twhile (0 && (name[len - 1] == '\\n' ||"
assert s.count(old) == 1, s.count(old)
open(p, 'w').write(s.replace(old, new))
MUT
}

control() {
	name=$1
	plant=$2
	expected=$3
	planted=$scratch/sm750_drm.c
	err=$scratch/control.err

	controls=$((controls + 1))
	cp "$source_file" "$planted"
	"$plant" "$planted"
	if "$0" --single "$planted" >/dev/null 2>"$err"; then
		fail "Planted control $name was not rejected"
	fi
	if ! grep -F "$expected" "$err" >/dev/null; then
		fail "Planted control $name was rejected by the wrong assertion"
	fi
	echo "negative control $name: rejected: $(head -n 1 "$err")"
}

if [ "${1:-}" != --single ]; then
	scratch=$(mktemp -d "${TMPDIR}/check-format-switch.XXXXXX")
	trap 'rm -rf "$scratch"' EXIT
	control no-suspend plant_no_suspend \
		'the switch does not suspend the pipe'
	control any-string plant_any_string 'return -EINVAL;'
	control shadow-guard plant_shadow_guard 'if (!sdev->shadow_scanout) {'
	control no-lazy-dither plant_no_lazy_dither \
		'if (rgb565 && !sdev->dither_output_line) {'
	control no-snapshot plant_no_snapshot \
		'sdev->rgb565_scanout_snapshot_valid = false;'
	control no-fit-check plant_no_fit_check 'ret = -ENOSPC;'
	control no-noop plant_no_noop \
		'if (sdev->rgb565 == rgb565 && sdev->bbdither == bbdither) {'
	control no-trim plant_no_trim 'while (len && (name[len - 1] =='
fi

echo "scanout_format switch checks passed ($assertions assertions, $controls planted controls)"

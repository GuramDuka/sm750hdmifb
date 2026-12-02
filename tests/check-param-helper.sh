#!/usr/bin/env bash
# SPDX-License-Identifier: GPL-2.0-only
#
# Gate for tools/sm750-param.sh, the narrow root grant installed as
# /usr/local/sbin/sm750-param and allowlisted in docs/ROOT-ACTIONS.md.
#
# Why the helper exists: the 0.6.15 measurements that matter (the per-frame
# DMA1 staging counters behind `staging_timing`, and a live `scanout_format`
# switch) are behind mode 0644 files under /sys/module/sm750hdmidrm/parameters,
# which an unprivileged shell cannot write. A blanket write grant on /sys would
# be worse than the problem, so the grant is this helper: a fixed whitelist of
# eleven names, a value validated per name, one write, and a read-back that prints
# what the driver actually took.
#
# This gate pins what makes that grant narrow rather than a sysfs write primitive:
# the root check runs before the first write, the whitelist is a literal list and
# the only way a name becomes a path, a value is validated per name instead of
# being passed through, the driver's read-only shadow_dma_min_bytes is refused
# rather than attempted, the writability of the target is checked, and every
# accepted write is read back and printed.
#
# The behavioural arm runs a copy whose PARAM_DIR is redirected into a throwaway
# directory of regular files, and a stub `id` on PATH reports uid 0, because the
# real files are root-only. Nothing here writes /sys or needs root.
#
# Usage: tests/check-param-helper.sh [script]
#        tests/check-param-helper.sh --single [script]   (no planted controls)
#
# Each planted control deletes one property from a scratch copy and requires this
# gate to reject it; every control re-enters through --single.
#
# Exit 0 when every assertion holds, 1 otherwise.
set -uo pipefail
export TMPDIR=${TMPDIR:-/mega/tmp/sm750/tmp}

project_dir=$(CDPATH= cd -- "$(dirname -- "$0")/.." && pwd)

single=0
if [ "${1:-}" = "--single" ]; then
	single=1
	shift
fi
helper=${1:-$project_dir/tools/sm750-param.sh}

fail=0
assertions=0
bad() {
	printf 'FAIL: %s\n' "$*" >&2
	fail=1
}
ok() {
	assertions=$((assertions + 1))
	printf 'ok: %s\n' "$*"
}
expect_exit() { # expect_exit LABEL GOT WANT
	[ "$2" -eq "$3" ] || bad "$1: exit $2, expected $3"
}

scratch=$(mktemp -d "${TMPDIR}/sm750-param-check.XXXXXX")
trap 'rm -rf -- "$scratch"' EXIT

has() { # has FILE NEEDLE MESSAGE
	grep -qF -- "$2" "$1" || bad "$3: $1 lacks '$2'"
}
hasnt() { # hasnt FILE NEEDLE MESSAGE
	grep -qF -- "$2" "$1" && bad "$3: $1 unexpectedly has '$2'"
	return 0
}
contains() { # contains LABEL TEXT NEEDLE
	case $2 in
	*"$3"*) ;;
	*) bad "$1: output does not contain '$3'" ;;
	esac
}
func_body() { # func_body FILE NAME
	# The helper may open a function with a trailing comment, so match the
	# definition at the start of the line rather than requiring an exact line.
	awk -v fn="$2() {" 'index($0, fn) == 1 { f = 1 } f { print } f && $0 == "}" { exit }' "$1"
}
line_of() { # line_of FILE NEEDLE
	grep -nF -- "$2" "$1" | head -n 1 | cut -d: -f1
}

[ -f "$helper" ] || {
	printf 'FAIL: missing helper %s\n' "$helper" >&2
	exit 1
}

# --- syntax and shape -------------------------------------------------------
sh -n "$helper" || bad "$helper does not parse"
ok "sh -n"

if LC_ALL=C grep -qP '[^\x00-\x7F]' "$helper"; then
	bad "$helper carries non-ASCII bytes"
fi
ok "ASCII only"

has "$helper" 'set -u' "strict unset handling"
has "$helper" 'exit 2' "usage exit code"
has "$helper" 'unknown parameter' "unknown names are refused by name"

# The root check must precede the action that writes. Comparing it against the
# write itself would be meaningless: the write lives inside set_value(), whose
# definition is above the check by construction. The check has to come before
# the set branch that calls it.
root_line=$(line_of "$helper" '[ "$(id -u)" -eq 0 ]')
write_line=$(line_of "$helper" 'set_value "$1" "$2"')
if [ -z "$root_line" ] || [ -z "$write_line" ]; then
	bad "root check or the set_value call is missing"
elif [ "$root_line" -ge "$write_line" ]; then
	bad "root check at line $root_line does not precede the write at line $write_line"
fi
ok "root check before the first write"

# The whitelist is a literal list of twelve names, with no wildcard branch.
known_body=$(func_body "$helper" known)
for name in staging_timing scanout_format dma_batch_rows shadow_dma_min_bytes \
	color_brightness color_contrast color_gain_red color_gain_green color_gain_blue \
	panel_gamma dither_green_gain cursor_debug; do
	case $known_body in
	*"$name"*) ;;
	*) bad "known() does not list $name" ;;
	esac
done
case $known_body in
*'*)'*'return 0'*) bad "known() accepts any name through a wildcard" ;;
esac
ok "whitelist of twelve names, no wildcard"

# Per-name validation instead of pass-through.
valid_body=$(func_body "$helper" valid_value)
for value in xrgb8888 rgb565 rgb565-bbdither rgb565-dither; do
	case $valid_body in
	*"$value"*) ;;
	*) bad "valid_value() does not accept $value" ;;
	esac
done
case $valid_body in
*'-ge 1'*'-le 128'*) ;;
*) bad "valid_value() does not bound dma_batch_rows to 1..128" ;;
esac
ok "scanout_format enumerated, dma_batch_rows bounded"

# Colour knobs: exact per-name ranges, enumerated gamma, no pass-through.
case $valid_body in
*'-ge -100'*'-le 100'*) ;;
*) bad "valid_value() does not bound color_brightness/color_contrast to -100..100" ;;
esac
case $valid_body in
*'-ge 50'*'-le 150'*) ;;
*) bad "valid_value() does not bound the color_gain_* channels to 50..150" ;;
esac
case $valid_body in
*'-ge 0'*'-le 100'*) ;;
*) bad "valid_value() does not bound dither_green_gain to 0..100" ;;
esac
case $valid_body in
*'0 | 1 | Y | N'*) ;;
*) bad "valid_value() does not enumerate panel_gamma as 0|1|Y|N" ;;
esac
ok "colour ranges bounded, panel_gamma enumerated"

# cursor_debug is a bool knob, so it takes the same enumeration as panel_gamma
# and must be a branch of its own rather than falling through to no branch.
case $valid_body in
*'panel_gamma | cursor_debug)'*) ;;
*) bad "valid_value() does not handle cursor_debug" ;;
esac
ok "cursor_debug enumerated as a boolean"

# `show` must judge the mode bits: root passes -w on a 0444 file.
has "$helper" '-?w*' "show judges the file mode instead of -w"
ok "show reads the mode bits, not -w"

# shadow_dma_min_bytes is published read-only, so set must refuse it.
shadow_branch=$(printf '%s\n' "$valid_body" | awk '
	/shadow_dma_min_bytes\)/ { f = 1 }
	f { print }
	f && /;;/ { exit }')
case $shadow_branch in
*'return 1'*) ;;
*) bad "valid_value() does not refuse shadow_dma_min_bytes" ;;
esac
case $shadow_branch in
*'return 0'*) bad "valid_value() accepts a write to the read-only shadow_dma_min_bytes" ;;
esac
ok "read-only parameter refused by name"

# Writability and read-back must live in the function that writes. A bare
# substring test on the whole file passes even when the write path loses the
# check, because the show branch tests writability too.
set_body=$(func_body "$helper" set_value)
case $set_body in
*'[ -w "$file" ] || fail'*) ;;
*) bad "set_value() does not refuse a read-only parameter before writing" ;;
esac
case $set_body in
*'after=$(cat "$file"'*) ;;
*) bad "set_value() does not read the applied value back" ;;
esac
case $set_body in
*' -> '*) ;;
*) bad "set_value() does not print the before/after transition" ;;
esac
ok "write path checks writability and reads the value back"

# --- behavioural arm --------------------------------------------------------
params=$scratch/params
mkdir -p "$params" "$scratch/bin"
printf 'N' >"$params/staging_timing"
printf 'rgb565-bbdither' >"$params/scanout_format"
printf '16' >"$params/dma_batch_rows"
printf '4096' >"$params/shadow_dma_min_bytes"
printf '0' >"$params/color_brightness"
printf '0' >"$params/color_contrast"
printf '100' >"$params/color_gain_red"
printf '100' >"$params/color_gain_green"
printf '100' >"$params/color_gain_blue"
printf 'Y' >"$params/panel_gamma"
printf '50' >"$params/dither_green_gain"
printf 'N' >"$params/cursor_debug"
chmod 0644 "$params/staging_timing" "$params/scanout_format" "$params/dma_batch_rows" \
	"$params/color_brightness" "$params/color_contrast" "$params/color_gain_red" \
	"$params/color_gain_green" "$params/color_gain_blue" "$params/panel_gamma" \
	"$params/dither_green_gain" "$params/cursor_debug"
chmod 0444 "$params/shadow_dma_min_bytes"
printf '#!/bin/sh\nprintf "0\\n"\n' >"$scratch/bin/id"
chmod 0755 "$scratch/bin/id"

patched=$scratch/param-patched
sed "s|^PARAM_DIR=.*|PARAM_DIR=$params|" "$helper" >"$patched"
chmod 0755 "$patched"
if cmp -s "$helper" "$patched"; then
	bad "could not redirect PARAM_DIR for the behavioural arm"
fi

run() { # run ARGS... -> stdout+stderr in $out, status in $rc
	out=$(PATH="$scratch/bin:$PATH" sh "$patched" "$@" 2>&1)
	rc=$?
}

run show
expect_exit "show" "$rc" 0
contains "show" "$out" "staging_timing"
contains "show" "$out" "read-only"
contains "show" "$out" "writable"
# shadow_dma_min_bytes is 0444, so root must still see it as read-only.
shadow_line=$(printf '%s\n' "$out" | awk '$1 == "shadow_dma_min_bytes"')
case $shadow_line in
*read-only*) ;;
*) bad "show does not report shadow_dma_min_bytes read-only: $shadow_line" ;;
esac
# A 0644 colour knob is writable.
bright_line=$(printf '%s\n' "$out" | awk '$1 == "color_brightness"')
case $bright_line in
*writable*) ;;
*) bad "show does not report color_brightness writable: $bright_line" ;;
esac

run set staging_timing 1
expect_exit "set staging_timing" "$rc" 0
contains "set staging_timing" "$out" "staging_timing: N -> 1"
[ "$(cat "$params/staging_timing")" = "1" ] || bad "staging_timing file was not written"

run set scanout_format rgb565
expect_exit "set scanout_format rgb565" "$rc" 0
[ "$(cat "$params/scanout_format")" = "rgb565" ] || bad "scanout_format file was not written"

run set scanout_format magenta
expect_exit "set scanout_format magenta" "$rc" 1
contains "set scanout_format magenta" "$out" "refuses the value"

run set dma_batch_rows 0
expect_exit "set dma_batch_rows 0" "$rc" 1
run set dma_batch_rows 129
expect_exit "set dma_batch_rows 129" "$rc" 1
run set dma_batch_rows 32
expect_exit "set dma_batch_rows 32" "$rc" 0

# One accepted and one rejected value per colour knob.
run set color_brightness -100
expect_exit "set color_brightness -100" "$rc" 0
contains "set color_brightness -100" "$out" "color_brightness: 0 -> -100"
run set color_brightness -101
expect_exit "set color_brightness -101" "$rc" 1
contains "set color_brightness -101" "$out" "refuses the value"

run set color_contrast 100
expect_exit "set color_contrast 100" "$rc" 0
contains "set color_contrast 100" "$out" "color_contrast: 0 -> 100"
run set color_contrast 101
expect_exit "set color_contrast 101" "$rc" 1
contains "set color_contrast 101" "$out" "refuses the value"

run set color_gain_red 50
expect_exit "set color_gain_red 50" "$rc" 0
contains "set color_gain_red 50" "$out" "color_gain_red: 100 -> 50"
run set color_gain_red 49
expect_exit "set color_gain_red 49" "$rc" 1
contains "set color_gain_red 49" "$out" "refuses the value"

run set color_gain_green 150
expect_exit "set color_gain_green 150" "$rc" 0
contains "set color_gain_green 150" "$out" "color_gain_green: 100 -> 150"
run set color_gain_green 151
expect_exit "set color_gain_green 151" "$rc" 1
contains "set color_gain_green 151" "$out" "refuses the value"

run set color_gain_blue 100
expect_exit "set color_gain_blue 100" "$rc" 0
contains "set color_gain_blue 100" "$out" "color_gain_blue: 100 -> 100"
run set color_gain_blue 200
expect_exit "set color_gain_blue 200" "$rc" 1
contains "set color_gain_blue 200" "$out" "refuses the value"

run set panel_gamma 1
expect_exit "set panel_gamma 1" "$rc" 0
contains "set panel_gamma 1" "$out" "panel_gamma: Y -> 1"
run set panel_gamma 2
expect_exit "set panel_gamma 2" "$rc" 1
contains "set panel_gamma 2" "$out" "refuses the value"

run set cursor_debug 1
expect_exit "set cursor_debug 1" "$rc" 0
contains "set cursor_debug 1" "$out" "cursor_debug: N -> 1"
run set cursor_debug 2
expect_exit "set cursor_debug 2" "$rc" 1
contains "set cursor_debug 2" "$out" "refuses the value"

run set dither_green_gain 100
expect_exit "set dither_green_gain 100" "$rc" 0
contains "set dither_green_gain 100" "$out" "dither_green_gain: 50 -> 100"
run set dither_green_gain 101
expect_exit "set dither_green_gain 101" "$rc" 1
contains "set dither_green_gain 101" "$out" "refuses the value"

run set shadow_dma_min_bytes 4096
expect_exit "set shadow_dma_min_bytes" "$rc" 1
contains "set shadow_dma_min_bytes" "$out" "refuses the value"

run get bogus
expect_exit "get bogus" "$rc" 1
contains "get bogus" "$out" "unknown parameter"

run
expect_exit "no arguments" "$rc" 2
contains "no arguments" "$out" "usage:"

# A non-root caller is refused before anything is read or written.
if [ "$(id -u)" -ne 0 ]; then
	out=$(sh "$patched" set staging_timing 0 2>&1)
	rc=$?
	expect_exit "non-root set" "$rc" 1
	contains "non-root set" "$out" "root is required"
fi
ok "behavioural arm"

# --- planted controls -------------------------------------------------------
plant() { # plant NAME OLD NEW [OLD NEW ...]
	name=$1
	shift
	copy=$scratch/plant-$name
	cp "$helper" "$copy"
	python3 - "$copy" "$@" <<'PY'
import sys

path = sys.argv[1]
pairs = sys.argv[2:]
if not pairs or len(pairs) % 2:
    sys.exit("mutations must be old/new pairs")
with open(path, "r", encoding="ascii") as handle:
    text = handle.read()
for index in range(0, len(pairs), 2):
    old, new = pairs[index], pairs[index + 1]
    if old not in text:
        sys.exit("mutation target not found")
    text = text.replace(old, new, 1)
with open(path, "w", encoding="ascii") as handle:
    handle.write(text)
PY
	if [ $? -ne 0 ]; then
		bad "plant $name: mutation did not apply"
		return
	fi
	if cmp -s "$helper" "$copy"; then
		bad "plant $name: copy is identical to the helper"
		return
	fi
	if "$0" --single "$copy" >"$scratch/plant-$name.log" 2>&1; then
		bad "plant $name: gate accepted a helper without the property"
	else
		ok "plant $name: rejected"
	fi
}

if [ "$single" -eq 0 ]; then
	plant root-check-removed \
		'[ "$(id -u)" -eq 0 ] || fail "root is required: the parameter files are mode 0644 root-only"' \
		''
	plant whitelist-wildcard \
		'		return 0
		;;
	esac
	return 1
}' \
		'		return 0
		;;
	*)
		return 0
		;;
	esac
	return 1
}'
	plant no-readback \
		'	after=$(cat "$file" 2>/dev/null) || after=
' \
		''
	plant readonly-set-allowed \
		'		# Published read-only by the driver.
		return 1' \
		'		# Published read-only by the driver.
		return 0'
	plant format-any \
		'		xrgb8888 | rgb565 | rgb565-bbdither | rgb565-dither) return 0 ;;
		esac
		return 1' \
		'		*) return 0 ;;
		esac
		return 1'
	plant no-writable-check \
		'	[ -w "$file" ] || fail "$1 is read-only at run time: $file"
' \
		''
	# The read-only label must come from the mode bits, not from root's -w.
	plant show-mode-blind \
		'		perm=read-only
		mode=$(ls -ld -- "$file" 2>/dev/null) || mode=
		case $mode in
		-?w*) perm=writable ;;
		esac' \
		'		perm=writable'
fi

# --- verdict ----------------------------------------------------------------
if [ "$fail" -ne 0 ]; then
	printf 'param helper checks failed\n' >&2
	exit 1
fi
printf 'Parameter helper checks passed (%d assertions)\n' "$assertions"

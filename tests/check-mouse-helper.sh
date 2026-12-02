#!/usr/bin/env bash
# SPDX-License-Identifier: GPL-2.0-only
#
# Static gate for tools/sm750-mouse.c and its root wrapper
# tools/sm750-mouse.sh, the helper installed as /usr/local/sbin/sm750-mouse
# and allowlisted in docs/ROOT-ACTIONS.md section 3.20. The helper exists so the
# SM750 per-frame cost can be measured with synthetic pointer motion instead of
# a human at a real mouse.
#
# The grant is one uinput device, and it must stay a pointer and nothing else:
# a keyboard or button capability would turn a measurement tool into an input
# injection tool with a root allowlist. The gate pins the capability set to
# relative axes, the bounds on seconds and rate, the destroy path on both the
# normal and the signal exit, and a wrapper that checks root before it looks at
# an argument and resolves the binary from its own directory.
#
# Nothing here opens /dev/uinput, moves a pointer, needs root or starts the
# helper: the gate reads the sources and parses the wrapper with sh -n.
#
# Usage: tests/check-mouse-helper.sh [c-file] [sh-file]
#        tests/check-mouse-helper.sh --self-test
#        tests/check-mouse-helper.sh --single [c-file] [sh-file]
#
# --self-test copies both files into a scratch directory, applies one mutation
# per planted control and requires this gate to reject every one of them. Each
# control re-enters this script through --single, so the controls do not nest.
#
# Exit 0 when every assertion holds, 1 otherwise.
set -uo pipefail
export TMPDIR=${TMPDIR:-/mega/tmp/sm750/tmp}

project_dir=$(CDPATH= cd -- "$(dirname -- "$0")/.." && pwd)

self_test=0
single=0
if [ "${1:-}" = "--self-test" ]; then
	self_test=1
	shift
elif [ "${1:-}" = "--single" ]; then
	single=1
	shift
fi
c_file=${1:-$project_dir/tools/sm750-mouse.c}
sh_file=${2:-$project_dir/tools/sm750-mouse.sh}
makefile=$project_dir/Makefile
ignore_file=$project_dir/.gitignore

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

scratch=$(mktemp -d "${TMPDIR}/sm750-mouse-check.XXXXXX")
trap 'rm -rf -- "$scratch"' EXIT

has() { # has TEXT PATTERN MESSAGE
	case $1 in
	*"$2"*) ;;
	*) bad "$3" ;;
	esac
}

hasnt() { # hasnt FILE PATTERN MESSAGE
	if grep -qF -- "$2" "$1"; then
		bad "$3"
	fi
}

# lineno FILE TEXT - the line of the first literal occurrence, empty when absent
lineno() {
	grep -nF -e "$2" "$1" | head -n 1 | cut -d: -f1
}

# cfunc FILE NAME - the body of a top-level C function, from its signature to
# the closing brace in column 0. The helper's functions are all plain.
cfunc() {
	awk -v want="$2" '
		$0 ~ ("^[a-z].*[ *]" want "\\(") { infn = 1 }
		infn { print }
		infn && $0 == "}" { exit }
	' "$1"
}

# --- a. both files exist and parse -----------------------------------------
if [ ! -f "$c_file" ]; then
	bad "a: $c_file does not exist"
	printf 'Mouse helper: 0 assertions held, the source is missing\n' >&2
	exit 1
fi
if [ ! -f "$sh_file" ]; then
	bad "a: $sh_file does not exist"
	printf 'Mouse helper: 0 assertions held, the wrapper is missing\n' >&2
	exit 1
fi
has "$(head -n 1 "$sh_file")" '#!/bin/sh' \
	"a: the wrapper must start with #!/bin/sh, not a bash script"
if ! sh -n "$sh_file" 2>"$scratch/sh-n.err"; then
	bad "a: sh -n rejects $sh_file: $(head -n 1 "$scratch/sh-n.err")"
fi
if ! grep -qF 'UI_DEV_SETUP' "$c_file"; then
	bad "a: the source does not configure the uinput device"
fi
ok "a. both files exist, the wrapper is POSIX sh and passes sh -n"

cbody=$(cat "$c_file")
shbody=$(cat "$sh_file")

# --- b. the capability set is relative pointer motion and nothing else -----
# A keyboard, button, absolute or LED capability has no purpose here and would
# widen what the root allowlist grants; none may appear in the source at all.
for cap in EV_KEY BTN_ UI_SET_KEYBIT EV_ABS UI_SET_ABSBIT EV_LED UI_SET_LEDBIT; do
	hasnt "$c_file" "$cap" \
		"b: the source must not name the capability '$cap'"
done
for need in 'UI_SET_EVBIT, EV_REL' 'UI_SET_EVBIT, EV_SYN' \
	'UI_SET_RELBIT, REL_X' 'UI_SET_RELBIT, REL_Y'; do
	has "$cbody" "$need" \
		"b: the capability set must declare '$need'"
done
if [ "$(grep -cF 'UI_SET_EVBIT' "$c_file")" -ne 2 ]; then
	bad "b: exactly two event types (EV_REL, EV_SYN) may be declared, found $(grep -cF 'UI_SET_EVBIT' "$c_file")"
fi
if [ "$(grep -cF 'UI_SET_RELBIT' "$c_file")" -ne 2 ]; then
	bad "b: exactly two relative axes (REL_X, REL_Y) may be declared, found $(grep -cF 'UI_SET_RELBIT' "$c_file")"
fi
ok "b. only EV_REL, EV_SYN, REL_X and REL_Y are declared"

# --- c. the device is identifiable and the node is reported by name --------
has "$cbody" 'BUS_USB' "c: the bustype must be BUS_USB"
has "$cbody" '0x1d6b' "c: the vendor must be 0x1d6b"
has "$cbody" '0x0104' "c: the product must be 0x0104"
has "$cbody" '"sm750 probe pointer"' \
	"c: the device name must be the one the operator looks for"
has "$cbody" '/sys/class/input/event*/device/name' \
	"c: the node must be located by scanning the input class by name"
has "$cbody" 'virtual pointer: /dev/input/%s' \
	"c: the helper must print the node it created"
has "$cbody" 'UI_DEV_CREATE' "c: the device must be created"
ok "c. the device is named 'sm750 probe pointer' and its node is reported"

# --- d. seconds and rate are clamped, the pattern is a closed list ---------
has "$cbody" '--seconds' "d: the seconds option must exist"
has "$cbody" '--rate' "d: the rate option must exist"
for bound in 'seconds < 1' 'seconds = 1;' 'seconds > 300' 'seconds = 300;' \
	'rate < 1' 'rate = 1;' 'rate > 250' 'rate = 250;'; do
	has "$cbody" "$bound" "d: the bounds must clamp '$bound'"
done
has "$cbody" 'seconds = 30' "d: the default duration must be 30 s"
has "$cbody" 'rate = 120' "d: the default rate must be 120 Hz"
for pattern in '"circle"' '"sweep"' '"jitter"'; do
	has "$cbody" "$pattern" "d: the pattern list must contain $pattern"
done
ok "d. seconds clamp to 1..300, rate to 1..250, pattern is a closed list"

# --- e. each step emits relative motion followed by one sync ---------------
has "$cbody" 'EVENTS_PER_STEP 3' \
	"e: a step must be three events, so the printed count is steps"
has "$cbody" 'events[0].type = EV_REL' "e: the first event must be REL_X"
has "$cbody" 'events[0].code = REL_X' "e: the first event must be REL_X"
has "$cbody" 'events[1].code = REL_Y' "e: the second event must be REL_Y"
has "$cbody" 'events[2].code = SYN_REPORT' "e: the step must end in SYN_REPORT"
has "$cbody" '1000000000L / rate' \
	"e: the step delay must be derived from the requested rate"
has "$cbody" 'nanosleep' "e: the loop must sleep between steps"
has "$cbody" 'virtual pointer removed after %lu events' \
	"e: the removal line must report steps, not raw events"
ok "e. every step is REL_X, REL_Y, SYN_REPORT then a rate-derived sleep"

# --- f. the destroy path runs on the normal and the signal exit -----------
cleanupbody=$(cfunc "$c_file" cleanup)
if [ -z "$cleanupbody" ]; then
	bad "f: cleanup() must exist"
else
	has "$cleanupbody" 'UI_DEV_DESTROY' \
		"f: cleanup must destroy the uinput device"
	has "$cleanupbody" 'close(uinput_fd)' \
		"f: cleanup must close the uinput node"
	has "$cleanupbody" 'virtual pointer removed after' \
		"f: cleanup must report the removal"
fi
mainbody=$(cfunc "$c_file" main)
has "$mainbody" 'cleanup();' \
	"f: normal completion must call cleanup"
has "$mainbody" 'write(uinput_fd' \
	"f: the motion must be written to the uinput node"
has "$mainbody" 'cleanup();' \
	"f: a write failure must also reach cleanup before it returns"
signalbody=$(cfunc "$c_file" on_signal)
has "$signalbody" 'stop_requested = 1;' \
	"f: the signal handler must request a stop"
for signame in SIGINT SIGTERM SIGQUIT; do
	has "$mainbody" "signal($signame, on_signal)" \
		"f: $signame must be handled so the device is destroyed"
done
has "$mainbody" '!stop_requested' \
	"f: the emission loop must stop when a signal requested it, reaching the destroy"
ok "f. cleanup destroys the device on normal completion and on a signal"

# --- g. the wrapper checks root before it looks at any argument -----------
root_line=$(lineno "$sh_file" 'if [ "$(id -u)" -ne 0 ]')
if [ -z "$root_line" ]; then
	bad "g: the wrapper must check that it is root"
else
	for later in 'case $1 in' 'validate "$@"' 'dir=$(dirname -- "$0")' \
		'binary=$dir/sm750-mouse' 'exec "$binary" "$@"'; do
		later_line=$(lineno "$sh_file" "$later")
		if [ -z "$later_line" ]; then
			bad "g: the wrapper must contain '$later'"
		elif [ "$root_line" -ge "$later_line" ]; then
			bad "g: the root check at line $root_line must precede '$later' at line $later_line"
		fi
	done
fi
has "$shbody" 'must run as root' \
	"g: the root refusal must name the problem"
ok "g. the wrapper checks root before it reads a single argument"

# --- h. only the three documented options pass through --------------------
has "$shbody" '--seconds=*|--rate=*|--pattern=*)' \
	"h: the attached-value forms of the three options must be accepted"
has "$shbody" '--seconds|--rate|--pattern)' \
	"h: the separate-value forms of the three options must be accepted"
has "$shbody" '*)' "h: anything else must reach the usage branch"
has "$shbody" 'usage' "h: the wrapper must define a usage path"
has "$shbody" 'exit 2' "h: a bad option must exit 2"
if grep -nE '^[[:space:]]*(exec|eval|sh|bash)[[:space:]]' "$sh_file" |
	grep -vF 'exec "$binary" "$@"' >"$scratch/exec.hit"; then
	bad "h: the wrapper must only exec the resolved binary: $(head -n 1 "$scratch/exec.hit")"
fi
has "$shbody" 'dir=$(dirname -- "$0")' \
	"h: the script directory must come from dirname of \$0"
has "$shbody" 'binary=$dir/sm750-mouse' \
	"h: the binary must be resolved relative to the script directory"
has "$shbody" 'exec "$binary" "$@"' \
	"h: the wrapper must exec the resolved binary with the original arguments"
ok "h. only the three options pass through and the binary is a sibling"

# --- i. build and ignore wiring -------------------------------------------
if [ -f "$makefile" ]; then
	has "$(cat "$makefile")" 'tools/sm750-mouse: tools/sm750-mouse.c' \
		"i: the Makefile must build tools/sm750-mouse from its source"
	has "$(cat "$makefile")" 'tools: tools/sm750-smi tools/sm750-mouse' \
		"i: the tools aggregate must include sm750-mouse"
	has "$(cat "$makefile")" 'usr/local/lib/sm750hdmifb/sm750-mouse' \
		"i: install-tools must install the binary into the library directory"
	has "$(cat "$makefile")" 'tools/sm750-mouse.sh' \
		"i: install-tools must install the wrapper"
else
	bad "i: $makefile does not exist"
fi
if [ -f "$ignore_file" ]; then
	has "$(cat "$ignore_file")" '/tools/sm750-mouse' \
		"i: the built helper must be ignored"
else
	bad "i: $ignore_file does not exist"
fi
ok "i. the build target, install-tools and .gitignore wiring are present"

[ "$fail" -eq 0 ] || exit 1

if [ "$single" -eq 1 ]; then
	printf 'Mouse helper assertions passed (%s, %s)\n' "$c_file" "$sh_file"
	exit 0
fi

# --- planted controls -------------------------------------------------------
# Each mutation removes exactly one of the guarantees asserted above; the gate
# must reject every one with a message naming the missing guarantee.
plant_keyboard_capability() { # a key capability turns a probe into a keyboard
	python3 - "$1" <<'MUT'
import sys
p = sys.argv[1]
s = open(p).read()
old = "\tif (ioctl(uinput_fd, UI_SET_EVBIT, EV_REL) < 0)\n\t\treturn -1;\n"
assert s.count(old) == 1, s.count(old)
new = (old + "\tif (ioctl(uinput_fd, UI_SET_EVBIT, EV_KEY) < 0)\n"
       "\t\treturn -1;\n")
open(p, 'w').write(s.replace(old, new))
MUT
}
plant_no_signal_destroy() { # a signal leaves the virtual device behind
	python3 - "$1" <<'MUT'
import sys
p = sys.argv[1]
s = open(p).read()
for line in ("\tsignal(SIGINT, on_signal);\n",
             "\tsignal(SIGTERM, on_signal);\n",
             "\tsignal(SIGQUIT, on_signal);\n"):
    assert s.count(line) == 1, line
    s = s.replace(line, "")
open(p, 'w').write(s)
MUT
}
plant_no_clamp() { # --seconds 100000 runs forever, --rate 0 divides by zero
	python3 - "$1" <<'MUT'
import sys
p = sys.argv[1]
s = open(p).read()
for block in ("\tif (seconds < 1)\n\t\tseconds = 1;\n"
              "\telse if (seconds > 300)\n\t\tseconds = 300;\n",
              "\tif (rate < 1)\n\t\trate = 1;\n"
              "\telse if (rate > 250)\n\t\trate = 250;\n"):
    assert s.count(block) == 1, repr(block)
    s = s.replace(block, "")
open(p, 'w').write(s)
MUT
}
plant_root_check_late() { # a non-root caller is told about a bad option first
	python3 - "$1" <<'MUT'
import sys
p = sys.argv[1]
s = open(p).read()
block = ('if [ "$(id -u)" -ne 0 ]; then\n'
         '\techo "sm750-mouse: must run as root (it opens /dev/uinput)" >&2\n'
         '\texit 1\n'
         'fi\n\n')
assert s.count(block) == 1, s.count(block)
s = s.replace(block, "", 1)
anchor = 'validate "$@"\n'
assert s.count(anchor) == 1, s.count(anchor)
open(p, 'w').write(s.replace(anchor, anchor + "\n" + block))
MUT
}
plant_absolute_binary_path() { # the installed path is hardcoded, tools/ breaks
	python3 - "$1" <<'MUT'
import sys
p = sys.argv[1]
s = open(p).read()
old = "binary=$dir/sm750-mouse\n"
assert s.count(old) == 1, s.count(old)
open(p, 'w').write(s.replace(old, "binary=/usr/local/lib/sm750hdmifb/sm750-mouse\n"))
MUT
}

control() {
	local name=$1
	local planted_c=$scratch/sm750-mouse.c
	local planted_sh=$scratch/sm750-mouse.sh
	local err=$scratch/stderr

	cp "$c_file" "$planted_c"
	cp "$sh_file" "$planted_sh"
	shift
	"$@" "$planted_c" "$planted_sh"
	if bash "$0" --single "$planted_c" "$planted_sh" >/dev/null 2>"$err"; then
		bad "j: planted control $name was not rejected"
	elif [ ! -s "$err" ]; then
		bad "j: planted control $name was rejected without a message"
	else
		printf 'negative control %s: rejected: %s\n' "$name" "$(head -n 1 "$err")"
	fi
}

plant_keyboard_capability_on_c() { plant_keyboard_capability "$1"; }
plant_no_signal_destroy_on_c() { plant_no_signal_destroy "$1"; }
plant_no_clamp_on_c() { plant_no_clamp "$1"; }
plant_absolute_binary_path_on_sh() { plant_absolute_binary_path "$2"; }
plant_root_check_late_on_sh() { plant_root_check_late "$2"; }

control keyboard-capability-added plant_keyboard_capability_on_c
control no-signal-destroy plant_no_signal_destroy_on_c
control no-clamp plant_no_clamp_on_c
control root-check-late plant_root_check_late_on_sh
control absolute-binary-path plant_absolute_binary_path_on_sh

# The pristine copy must still pass, otherwise the controls prove nothing.
cp "$c_file" "$scratch/pristine.c"
cp "$sh_file" "$scratch/pristine.sh"
if ! bash "$0" --single "$scratch/pristine.c" "$scratch/pristine.sh" \
	>/dev/null 2>"$scratch/pristine.err"; then
	bad "j: the unmutated copy was rejected: $(head -n 1 "$scratch/pristine.err")"
fi
printf 'negative control pristine: accepted\n'

[ "$fail" -eq 0 ] || exit 1
controls=5
if [ "$self_test" -eq 1 ]; then
	printf 'Mouse helper checks passed (%s assertions, %s planted controls, self-test)\n' "$assertions" "$controls"
else
	printf 'Mouse helper checks passed (%s assertions, %s planted controls)\n' "$assertions" "$controls"
fi

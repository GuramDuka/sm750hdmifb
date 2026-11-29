#!/bin/bash
# check-soak-helper.sh - gate for tools/sm750-soak.sh, the long-window soak
# helper.
#
# Two arms. The static arm reads the helper text and asserts the properties a
# soak needs to be safe to leave running unattended on the owner's machine: it
# is POSIX sh and ASCII, it only ever reads, it never grabs a console, never
# switches a VT, never unshares /dev/input, never starts a graphical server and
# never signals a process, it writes only into a fresh directory under
# /mega/tmp/sm750, and it records every field the release report cites. The
# runtime arm runs the helper against a fixture root (no card, no root, no
# DRM node) and requires that a healthy fixture finishes PASS with a zero exit
# status, that a single planted out-of-range field turns the verdict into FAIL
# with a non-zero exit status naming that field, that a fault line already in
# the kernel buffer cannot fail a run, that a fault line logged during a run
# does fail it, and that an interrupted run is never PASS.
#
# Planted controls prove the arms are not vacuous: each of the five forbidden
# constructs is planted into a copy of the helper and the static arm must
# reject the copy with a non-zero exit status and a message on stderr.
#
# `status` is checked three ways: a chunk still running must print its progress
# block and exit 0, a directory holding neither file must exit 2, and a
# finished run must keep its verdict line and its exit status unchanged.
#
# Usage:
#   ./tests/check-soak-helper.sh              full gate
#   ./tests/check-soak-helper.sh --single F   static arm on one file, exit 1
#                                             on the first failure set
#
# This gate needs no card and no root. It exits 0 when every assertion holds.
set -uo pipefail
export TMPDIR=${TMPDIR:-/mega/tmp/sm750/tmp}

project_dir=$(cd "$(dirname "$0")/.." && pwd)
helper=$project_dir/tools/sm750-soak.sh
self=$0
assertions=0
failures=0
controls=0

fail() {
	printf 'FAIL: %s\n' "$*" >&2
	failures=$((failures + 1))
}

ok() { assertions=$((assertions + 1)); }

has() { # has BODY NEEDLE MESSAGE
	assertions=$((assertions + 1))
	case $1 in
	*"$2"*) ;;
	*) fail "$3 (missing: $2)" ;;
	esac
}

# nofind FILE REGEX MESSAGE - fail when a regular expression matches the
# executed text of FILE. Used where a plain substring would hit an unrelated
# occurrence, such as the "[[" inside the "[[:space:]]" character class.
nofind() { # nofind FILE REGEX MESSAGE
	assertions=$((assertions + 1))
	local hit
	hit=$(grep -nE "$2" "$1" 2>/dev/null | head -n 1) || hit=
	if [ -n "$hit" ]; then
		fail "$3 (found: $hit)"
	fi
}

hasnot() { # hasnot BODY NEEDLE MESSAGE
	assertions=$((assertions + 1))
	case $1 in
	*"$2"*) fail "$3 (found: $2)" ;;
	*) ;;
	esac
}

# exec_text FILE - the file with comment lines and the usage-heredoc body
# removed. A forbidden call in a comment or in help text is not a call; a
# forbidden call on an executed line is.
exec_text() {
	awk '
	BEGIN { h = 0 }
	h == 1 { if ($0 == "EOF") h = 0; next }
	/^[[:space:]]*#/ { next }
	/<<.EOF.$/ { h = 1 }
	{ print }
	' "$1"
}

check_static() { # check_static FILE
	local file=$1 body code
	[ -r "$file" ] || {
		fail "cannot read $file"
		return 0
	}
	body=$(cat "$file")
	code=$(exec_text "$file")

	# a. POSIX sh, ASCII, scratch discipline.
	has "$body" '#!/bin/sh' "a: the helper must declare /bin/sh, not bash"
	hasnot "$body" '#!/bin/bash' "a: the helper must not be a bash script"
	has "$body" 'set -eu' "a: the helper must run with set -eu"
	has "$body" 'export TMPDIR=${TMPDIR:-/mega/tmp/sm750/tmp}' \
		"a: the helper must pin TMPDIR to the approved scratch root"
	has "$code" 'mktemp -d "${TMPDIR}/sm750-soak.XXXXXX"' \
		"a: the scratch directory must be a mktemp template under ${TMPDIR}"
	hasnot "$code" 'local ' "a: local is not POSIX; the helper must not use it"
	hasnot "$code" 'pipefail' "a: pipefail is a bashism; the helper must be POSIX"
	nofind "$file" '(^|[[:space:];&|(])\[\[($|[[:space:]])' \
		"a: [[ is a bashism; the helper must be POSIX sh"
	nofind "$file" '^[[:space:]]*function[[:space:]]' \
		"a: shell functions must be declared as name(), not with function"
	bad=$(
		LC_ALL=C grep -n '[^ -~	]' "$file" 2>/dev/null | head -n 1
	) || bad=
	if [ -n "$bad" ]; then
		fail "a: the helper must be ASCII only, found $bad"
	else
		ok
	fi

	# b. Read-only: sysfs attributes, /proc and the kernel log, never a card
	# node, never a write to the kernel.
	hasnot "$code" '/dev/dri/' "b: the helper must not open a DRM node"
	hasnot "$code" 'ioctl' "b: the helper must not issue an ioctl"
	hasnot "$code" 'modprobe' "b: the helper must not load or unload a module"
	hasnot "$code" '>/sys/' "b: the helper must not write a sysfs attribute"
	has "$body" '[ -r "$1" ]' \
		"b: a sysfs attribute must be read only after a readable check"
	has "$body" 'sudo -n' "b: a privileged read must use the allowlisted sudo -n"
	has "$code" 'dmesg' "b: the helper must count new kernel log lines"
	has "$body" '/^MemAvailable:/' "b: the helper must read MemAvailable"
	has "$body" '/proc/modules' "b: the helper must read the resident module size"

	# c. The five forbidden constructs, on executed lines only.
	hasnot "$code" 'chvt' "c: no chvt"
	hasnot "$code" 'VT_ACTIVATE' "c: no VT_ACTIVATE"
	hasnot "$code" 'unshare' "c: no unshare"
	hasnot "$code" '/dev/input' "c: no access to /dev/input"
	hasnot "$code" 'weston' "c: no compositor launch"
	hasnot "$code" 'cage' "c: no compositor launch"
	hasnot "$code" 'Xorg' "c: no X server launch"
	hasnot "$code" 'startx' "c: no X server launch"
	hasnot "$code" 'kill' "c: no signal to a process"
	hasnot "$code" 'pkill' "c: no signal to a process"
	hasnot "$code" 'killall' "c: no signal to a process"

	# d. Every field a sample must carry.
	local needle
	for needle in '#sample' 'present' 'panel_cell' 'vram_used' 'vram_total' \
		'mem_info_vram_total' 'refcnt' 'version' 'module_size' 'mem_avail' \
		'vblank' 'panel_line' 'crc' 'b8_mode_attempts' 'b8_mode_failures' \
		'b8_mode_retries' 'b8_stage_failures' 'b8_i2c_write_timeouts' \
		'b8_i2c_recoveries' 'b8_ready_expired' 'b8_ddc_grant_timeouts' \
		'b8_edid_reads' 'b8_edid_failures' 'b8_epoch_s' 'gates' \
		'dmesg_lines' 'dmesg_faults'; do
		has "$body" "$needle" "d: a sample must record $needle"
	done
	has "$body" 'link_state' "d: the panel cell must carry the link state"
	has "$body" 'PANEL_CURRENT_LINE' "d: the panel current line must be recorded"
	has "$body" 'unavailable:' "d: an unavailable field must carry a reason"

	# e. The verdict and its criteria.
	has "$body" '"verdict"' "e: verdict.json must carry a verdict"
	has "$body" '"criteria"' "e: verdict.json must carry the criteria"
	has "$body" '"complete"' "e: verdict.json must record whether the window ran"
	has "$body" '"samples"' "e: verdict.json must record the sample count"
	for needle in card-present panel-vblank vram-range module-refcount \
		module-identity module-size mem-floor log-quiet \
		counters-monotonic gates-recorded coverage; do
		has "$body" "$needle" "e: the verdict must carry the $needle criterion"
	done
	has "$body" 'n >= 2' \
		"e: coverage must demand at least two samples; one reading is not a verdict"
	has "$body" 'complete + 0 == 1' \
		"e: coverage must demand a completed window, so a cut run cannot pass"
	has "$body" 'exit 3' "e: an environment problem must exit 3"
	has "$body" 'exit 2' "e: a usage error must exit 2"
	has "$body" 'exit 130' "e: an interrupted run must exit 130"
	has "$body" 'exit 143' "e: a terminated run must exit 143"
	has "$body" 'exit 129' "e: a hung-up run must exit 129"

	# f. Output discipline.
	has "$body" 'die_env "--outdir must be under $SOAK_BASE' \
		"f: an outdir outside the scratch root must be refused"
	has "$body" '[ ! -e "$OUT" ]' \
		"f: an existing outdir must be refused, never reused"
	has "$body" '--root' \
		"f: the fixture root option must exist so the gate needs no card"
	has "$body" 'fixture' \
		"f: the fixture root must be documented as a test-only option"
	# g. Persistent, checkpointed runs.
	has "$body" '--state' "g: the state directory option must exist"
	has "$body" '--resume' "g: a checkpointed run must be resumable"
	has "$body" '--accept-unknown-end' \
		"g: the unknown-end override must be explicit"
	has "$body" 'note-stop' "g: a planned stop marker must exist"
	has "$body" 'state.json.tmp' \
		"g: the state file must be written through a temp file"
	has "$body" 'mv -f "$tmp" "$OUT/state.json"' \
		"g: the state file must be replaced atomically"
	has "$body" '"max_block_seconds"' \
		"g: the verdict must record the longest block"
	has "$body" '"observed_seconds"' \
		"g: the verdict must record in-session time"
	has "$body" '"limitations"' "g: the verdict must state its limitations"
	has "$body" '\"epochs\"' "g: a counter epoch must be recorded"
	has "$body" '\"panel_changes\"' "g: a panel cell change must be recorded"
	has "$body" 'session_id' "g: samples must carry the session id"
	has "$body" 'boot_id' "g: samples must carry the boot id"
	has "$body" 'journalctl -k -b' \
		"g: the kernel log must be read from the current boot only"
	has "$body" '>>"$SAMPLES"' "g: samples must be append-only"
	has "$code" 'ACCEPT_UNKNOWN=1' \
		"g: --accept-unknown-end must set the override"
	has "$code" 'firstref[sid]' \
		"g: the refcount baseline must be per session"

	# h. `status` must read a chunk that is still running, not only a finished
	# run: ROOT-ACTIONS 3.18 tells the owner to run it between chunks, which is
	# exactly when verdict.json does not exist yet.
	has "$code" '[ -r "$dir/verdict.json" ]' \
		"h: status must dispatch on the finished-run verdict file"
	has "$code" '[ -r "$dir/state.json" ]' \
		"h: status must fall back to state.json while the run is in progress"
	has "$code" 'status_progress "$dir"' \
		"h: an in-progress state dir must print a progress block"
	has "$code" 'in progress' \
		"h: an in-progress state dir must say so and exit 0"
	has "$code" 'observed_seconds' \
		"h: the progress block must print observed_seconds"
	has "$code" 'budget_seconds' \
		"h: the progress block must print budget_seconds"
	has "$code" 'elapsed_seconds' \
		"h: the progress block must print elapsed_seconds"
	has "$code" 'max_block_seconds' \
		"h: the progress block must print max_block_seconds"
	has "$code" 'end_reason' \
		"h: the progress block must print each session end reason"
	has "$code" 'samples.tsv' \
		"h: the progress block must read the latest sample number"
	has "$code" 'open session' \
		"h: the progress block must say whether a session is open"
	has "$code" 'holds neither state.json nor verdict.json' \
		"h: a directory with neither file must name both files, not blame the soak"
	return 0
}

build_fixture() { # build_fixture DIR
	local dir=$1 dev mod
	dev=$dir/sys/bus/pci/devices/0000:01:00.0
	mod=$dir/sys/module/sm750hdmidrm
	mkdir -p "$dev" "$mod" "$dir/proc" "$dir/proc/sys/kernel/random"
	printf '1024x768\n' >"$dev/active_mode"
	printf '75.00\n' >"$dev/active_mode_refresh_hz"
	printf '0\n' >"$dev/active_crtc"
	printf '1\n' >"$dev/hpd"
	printf '1\n' >"$dev/rxsense"
	printf 'connected\n' >"$dev/link_state"
	printf '5505\n' >"$dev/vblank_count"
	printf '3147008\n' >"$dev/vram_used_bytes"
	printf '16777216\n' >"$dev/vram_total_bytes"
	printf '16777216\n' >"$dev/mem_info_vram_total"
	printf '1\n' >"$dev/crc_supported"
	printf '0\n' >"$dev/b8_mode_attempts"
	printf '0\n' >"$dev/b8_mode_failures"
	printf '0\n' >"$dev/b8_mode_retries"
	printf '0\n' >"$dev/b8_stage_failures"
	printf '0\n' >"$dev/b8_i2c_write_timeouts"
	printf '0\n' >"$dev/b8_i2c_recoveries"
	printf '0\n' >"$dev/b8_ready_expired"
	printf '0\n' >"$dev/b8_ddc_grant_timeouts"
	printf '3\n' >"$dev/b8_edid_reads"
	printf '0\n' >"$dev/b8_edid_failures"
	printf '1795000000\n' >"$dev/b8_counters_epoch_s"
	printf '1\n' >"$mod/refcnt"
	printf '0.6.10\n' >"$mod/version"
	printf 'sm750hdmidrm 208896 1 - Live 0x0000000000000000\n' >"$dir/proc/modules"
	{
		printf 'MemTotal:       32000000 kB\n'
		printf 'MemAvailable:    2000000 kB\n'
	} >"$dir/proc/meminfo"
	printf 'kernel: fixture boot\n' >"$dir/dmesg.log"
	printf 'fixture-boot-a\n' >"$dir/proc/sys/kernel/random/boot_id"
	# A gate log with the shape every real gate run has: the passing summaries
	# plus the rejected planted controls, whose lines carry the word FAIL.
	{
		printf 'DRM mode policy checks passed (17 runtime-guard assertions, 17 planted controls)\n'
		printf "negative control x11-primarygpu-reintroduced: rejected: FAIL: PrimaryGPU must not appear\n"
		printf "planted control 'field-without-getter' rejected: FAIL: no getter\n"
		printf 'Release audit passed\n'
	} >"$dir/gates.log"
	# A moving panel line: the raster runs whether or not vblank is counted,
	# so this is what keeps the liveness check honest on an idle pipe.
	cat >"$dir/sm750-regs" <<'REGS'
#!/bin/sh
printf '0x080034 PANEL_CURRENT_LINE 0x%08x\n' "$(date +%N | cut -c1-8)"
REGS
	cat >"$dir/sm750-crc" <<'CRC'
#!/bin/sh
echo '--- crc/source (supported sources)'
CRC
	chmod 0755 "$dir/sm750-regs" "$dir/sm750-crc"
	return 0
}

run_fixture() { # run_fixture ROOT OUTDIR [extra args...]
	local root=$1 out=$2
	shift 2
	"$helper" run --root "$root" --outdir "$out" --duration 2 --interval 1 \
		--gates "$root/gates.log" "$@"
	return $?
}

verdict_of() { # verdict_of OUTDIR - the verdict string
	sed -n 's/.*"verdict": "\([A-Z]*\)".*/\1/p' "$1/verdict.json" 2>/dev/null |
		head -n 1
}

failed_of() { # failed_of OUTDIR - the failed criterion names, one per line
	sed -n 's/.*"failed_criteria": \[\(.*\)\].*/\1/p' "$1/verdict.json" 2>/dev/null |
		tr -d '"' | tr ',' '\n' | sed 's/^ *//; s/ *$//' | grep -v '^$' || true
}

expect_fail() { # expect_fail NAME OUTDIR RC CRITERION
	local name=$1 out=$2 rc=$3 crit=$4 v failed
	controls=$((controls + 1))
	v=$(verdict_of "$out")
	failed=$(failed_of "$out")
	if [ "$rc" -eq 0 ]; then
		fail "$name: a planted out-of-range sample must exit non-zero, saw 0"
		return 0
	fi
	if [ "$v" != FAIL ]; then
		fail "$name: a planted out-of-range sample must be FAIL, saw '${v:-none}'"
		return 0
	fi
	case $failed in
	*"$crit"*) ok ;;
	*) fail "$name: the verdict must name $crit, saw '$(printf '%s' "$failed" | tr '\n' ' ')'" ;;
	esac
}

plant() { # plant FILE MARKER - apply one text mutation
	python3 - "$1" "$2" <<'PY'
import sys
path, mode = sys.argv[1], sys.argv[2]
text = open(path).read()
planted = {
    "chvt": '\n\tchvt 2\n',
    "vt-activate": '\n\tsh -c "printf %%s VT_ACTIVATE"\n',
    "unshare": '\n\tunshare --mount true\n',
    "dev-input": '\n\tcat /dev/input/event0 >/dev/null\n',
    "compositor": '\n\tweston --backend=headless >/dev/null\n',
    "signal": '\n\tkill -TERM 12345\n',
    "coverage": None,
}
repl = {
    "append-samples": ('>>"$SAMPLES"', '>"$SAMPLES"'),
    "state-inplace": ('mv -f "$tmp" "$OUT/state.json"', ':'),
    "no-observed": ('"observed_seconds"', '"observed"'),
    "no-epoch": ('\\"epochs\\"', '\\"epoch\\"'),
    "no-limitations": ('"limitations"', '"limits"'),
    "no-accept": ('ACCEPT_UNKNOWN=1', 'ACCEPT_UNKNOWN=0'),
    "global-refcount": ('firstref[sid]', 'firstref[0]'),
    "gap-coverage": ('complete + 0 == 1', '1 == 1'),
    "status-no-progress": ('status_progress "$dir"', ':'),
}
if mode in repl:
    old, new = repl[mode]
    if old not in text:
        sys.stderr.write("plant %s: marker not found\n" % mode)
        sys.exit(1)
    open(path, "w").write(text.replace(old, new))
    sys.exit(0)
if mode == "coverage":
    new = text.replace("n >= 2", "n >= 1")
    if new == text:
        sys.stderr.write("plant coverage: marker not found\n")
        sys.exit(1)
    open(path, "w").write(new)
    sys.exit(0)
if mode not in planted or planted[mode] is None:
    sys.stderr.write("plant: unknown mode %s\n" % mode)
    sys.exit(1)
marker = "sample_once() {"
if marker not in text:
    sys.stderr.write("plant: anchor not found\n")
    sys.exit(1)
head, tail = text.split(marker, 1)
open(path, "w").write(head + marker + planted[mode] + tail)
PY
}

control() { # control MARKER - the static arm must reject a planted helper
	local mode=$1 copy rc out
	controls=$((controls + 1))
	copy=$scratch/planted-$mode.sh
	cp "$helper" "$copy"
	if ! plant "$copy" "$mode"; then
		fail "$mode: could not plant the mutation"
		return 0
	fi
	out=$(bash "$self" --single "$copy" 2>&1)
	rc=$?
	if [ "$rc" -eq 0 ]; then
		fail "$mode: the static arm accepted a helper with $mode planted"
		return 0
	fi
	case $out in
	*FAIL:*) ok ;;
	*) fail "$mode: the rejection must print a FAIL line, saw '${out%%$'\n'*}'" ;;
	esac
}

if [ "${1:-}" = "--single" ]; then
	[ "$#" -eq 2 ] || {
		echo "usage: $0 --single FILE" >&2
		exit 2
	}
	check_static "$2"
	if [ "$failures" -ne 0 ]; then
		exit 1
	fi
	printf 'soak helper static checks passed (%s assertions)\n' "$assertions"
	exit 0
fi

scratch=$(mktemp -d "${TMPDIR}/sm750-soak-check.XXXXXX")
trap 'rm -rf "$scratch"' EXIT

# ---------------------------------------------------------------------------
# Static arm.
# ---------------------------------------------------------------------------
check_static "$helper"
printf 'static arm: %s assertions, %s failure(s)\n' "$assertions" "$failures"

# ---------------------------------------------------------------------------
# Runtime arm: a healthy fixture must PASS, and each planted fault must FAIL.
# ---------------------------------------------------------------------------
root=$scratch/root
build_fixture "$root"

msg=$(run_fixture "$root" "$scratch/ok" 2>&1)
rc=$?
[ "$rc" -eq 0 ] && ok || fail "healthy fixture: the run must exit 0, saw $rc: $msg"
[ "$(verdict_of "$scratch/ok")" = PASS ] && ok ||
	fail "healthy fixture: the verdict must be PASS, saw '$(verdict_of "$scratch/ok")'"
samples=$(awk 'NR > 1 { n++ } END { print n + 0 }' "$scratch/ok/samples.tsv" 2>/dev/null)
[ "${samples:-0}" -ge 2 ] && ok ||
	fail "healthy fixture: at least two samples are required, saw ${samples:-0}"
cols=$(awk -F'\t' 'NR == 1 { print NF }' "$scratch/ok/samples.tsv" 2>/dev/null)
rows=$(awk -F'\t' -v c="$cols" 'NF != c { bad++ } END { print bad + 0 }' \
	"$scratch/ok/samples.tsv" 2>/dev/null)
[ "${cols:-0}" -eq 31 ] && ok ||
	fail "healthy fixture: samples.tsv must carry 31 columns (29 original plus session_id and boot_id), saw ${cols:-0}"
[ "${rows:-1}" -eq 0 ] && ok ||
	fail "healthy fixture: $rows sample row(s) do not carry $cols columns"
crc=$(awk -F'\t' 'NR == 2 { print $15 }' "$scratch/ok/samples.tsv" 2>/dev/null)
case ${crc:-} in
unavailable:*) ok ;;
*) fail "healthy fixture: a crc cell must carry a value or an unavailable reason, saw '${crc:-}'" ;;
esac

# The status subcommand must read a finished run back and agree with it.
if "$helper" status "$scratch/ok" >/dev/null 2>&1; then ok; else
	fail "status: a PASS run must be readable back with a zero exit status"
fi

# A fault line that was already in the buffer before the window began cannot
# fail the run: the helper counts deltas, not totals.
cp -a "$root" "$scratch/root-dirty"
printf 'kernel: WARNING: pre-existing fixture noise\n' >>"$scratch/root-dirty/dmesg.log"
run_fixture "$scratch/root-dirty" "$scratch/dirty" >/dev/null 2>&1
rc=$?
[ "$rc" -eq 0 ] && ok ||
	fail "baseline: a fault already in the buffer must not fail a run, saw exit $rc"
[ "$(verdict_of "$scratch/dirty")" = PASS ] && ok ||
	fail "baseline: the verdict must stay PASS when no new fault line appeared"

# A driver fault line logged during the window must fail it.
cp -a "$root" "$scratch/root-live"
"$helper" run --root "$scratch/root-live" --outdir "$scratch/live" \
	--duration 3 --interval 1 --gates "$scratch/root-live/gates.log" \
	>/dev/null 2>&1 &
live_pid=$!
sleep 1
printf 'kernel: sm750hdmidrm 0000:01:00.0: flip_done timed out\n' \
	>>"$scratch/root-live/dmesg.log"
wait "$live_pid"
rc=$?
[ "$rc" -ne 0 ] && ok ||
	fail "delta: a driver fault logged during the window must fail the run"
[ "$(verdict_of "$scratch/live")" = FAIL ] && ok ||
	fail "delta: the verdict must be FAIL after a new driver fault line"

# Each planted out-of-range field: FAIL, non-zero exit, and the criterion named.
cp -a "$root" "$scratch/root-vram"
printf '99999999999\n' >"$scratch/root-vram/sys/bus/pci/devices/0000:01:00.0/vram_used_bytes"
run_fixture "$scratch/root-vram" "$scratch/vram" >/dev/null 2>&1
expect_fail "vram" "$scratch/vram" "$?" vram-range

cp -a "$root" "$scratch/root-ref"
printf '17\n' >"$scratch/root-ref/sys/module/sm750hdmidrm/refcnt"
run_fixture "$scratch/root-ref" "$scratch/ref" >/dev/null 2>&1
expect_fail "refcount" "$scratch/ref" "$?" module-refcount

# The refcount criterion is a leak detector, not a busy check. An idle host
# legitimately holds no reference at all - the driver takes none of its own,
# and with no fbdev client and no open DRM file there is nothing to count - so
# a run with refcnt 0 must pass. Pinning only the upper bound would let the
# helper fail the very host a 24 h soak is supposed to run on.
cp -a "$root" "$scratch/root-ref-idle"
printf '0\n' >"$scratch/root-ref-idle/sys/module/sm750hdmidrm/refcnt"
run_fixture "$scratch/root-ref-idle" "$scratch/ref-idle" >/dev/null 2>&1
rc=$?
[ "$rc" -eq 0 ] && ok ||
	fail "idle refcount: a loaded driver holding no reference must pass, saw $rc"
[ "$(verdict_of "$scratch/ref-idle")" = PASS ] && ok ||
	fail "idle refcount: the verdict must be PASS with refcnt 0"

# A leak is what the criterion exists to catch, so a value that climbs past
# first + 1 during the window must still fail even though it stays under 16.
cp -a "$root" "$scratch/root-ref-leak"
printf '0\n' >"$scratch/root-ref-leak/sys/module/sm750hdmidrm/refcnt"
"$helper" run --root "$scratch/root-ref-leak" --outdir "$scratch/ref-leak" \
	--duration 3 --interval 1 --gates "$scratch/root-ref-leak/gates.log" \
	>/dev/null 2>&1 &
leak_pid=$!
sleep 1
printf '3\n' >"$scratch/root-ref-leak/sys/module/sm750hdmidrm/refcnt"
wait "$leak_pid"
rc=$?
[ "$rc" -ne 0 ] && ok ||
	fail "leaking refcount: a value climbing past first + 1 must fail the run"
[ "$(failed_of "$scratch/ref-leak")" = module-refcount ] && ok ||
	fail "leaking refcount: the verdict must name module-refcount"

cp -a "$root" "$scratch/root-mem"
printf 'MemAvailable:       1024 kB\n' >"$scratch/root-mem/proc/meminfo"
run_fixture "$scratch/root-mem" "$scratch/mem" >/dev/null 2>&1
expect_fail "mem-floor" "$scratch/mem" "$?" mem-floor

# A b8 counter that goes down marks a new driver-side epoch (the counters are
# cumulative since the last re-init), so it is recorded rather than failed.
cp -a "$root" "$scratch/root-b8"
printf '0\n' >"$scratch/root-b8/sys/bus/pci/devices/0000:01:00.0/b8_edid_reads"
printf '5\n' >"$scratch/root-b8/sys/bus/pci/devices/0000:01:00.0/b8_mode_attempts"
"$helper" run --root "$scratch/root-b8" --outdir "$scratch/b8" \
	--duration 3 --interval 1 --gates "$scratch/root-b8/gates.log" \
	>/dev/null 2>&1 &
b8_pid=$!
sleep 1
printf '0\n' >"$scratch/root-b8/sys/bus/pci/devices/0000:01:00.0/b8_mode_attempts"
wait "$b8_pid"
rc=$?
[ "$rc" -eq 0 ] && ok ||
	fail "b8 epoch: a counter decrease must not fail the run, saw exit $rc"
[ "$(verdict_of "$scratch/b8")" = PASS ] && ok ||
	fail "b8 epoch: a counter decrease must leave the verdict PASS"
case $(failed_of "$scratch/b8") in
*counters-monotonic*) fail "b8 epoch: a counter decrease must not fail counters-monotonic" ;;
*) ok ;;
esac
grep -q '"epochs"' "$scratch/b8/state.json" && ok ||
	fail "b8 epoch: state.json must record an epochs array"
grep -q 'b8_mode_attempts' "$scratch/b8/state.json" && ok ||
	fail "b8 epoch: the epoch must name the b8 counter that decreased"

# An interrupted run is never PASS, and it exits with the signal's status.
"$helper" run --root "$root" --outdir "$scratch/cut" \
	--duration 30 --interval 1 --gates "$root/gates.log" >/dev/null 2>&1 &
cut_pid=$!
sleep 2
kill -TERM "$cut_pid" 2>/dev/null
wait "$cut_pid"
rc=$?
[ "$rc" -ne 0 ] && ok || fail "interrupt: a cut run must not exit 0"
[ "$(verdict_of "$scratch/cut")" = FAIL ] && ok ||
	fail "interrupt: a cut run must be FAIL, never PASS"
case $(failed_of "$scratch/cut") in
*coverage*) ok ;;
*) fail "interrupt: the verdict must fail on coverage" ;;
esac

# The gate log every real host produces carries the rejected planted controls,
# and those lines contain the word FAIL. They are gates passing, so they must
# not turn the gates criterion red. A gate that really failed still must.
gates_col=$(awk -F'\t' 'NR == 1 { for (i = 1; i <= NF; i++) if ($i == "gates") print i }' \
	"$scratch/ok/samples.tsv" 2>/dev/null)
grep -q 'rejected:' "$root/gates.log" && ok ||
	fail "gates: the fixture log must carry a rejected planted control"
bad=$(awk -F'\t' -v c="${gates_col:-0}" 'NR > 1 && $c != "PASS" { n++ } END { print n + 0 }' \
	"$scratch/ok/samples.tsv" 2>/dev/null)
[ "${bad:-1}" -eq 0 ] && ok ||
	fail "gates: a rejected planted control must not read as a gate failure, ${bad:-?} sample(s) not PASS"

cp -a "$root" "$scratch/root-gates"
{
	printf 'DRM mode policy checks passed (17 runtime-guard assertions, 17 planted controls)\n'
	printf 'FAIL: drm-policy: the CRC guard is unpinned\n'
} >"$scratch/root-gates/gates.log"
run_fixture "$scratch/root-gates" "$scratch/gates" >/dev/null 2>&1
expect_fail "gates" "$scratch/gates" "$?" gates-recorded

# A state dir that already holds a run must not be reused unless --resume is
# named: a silent reuse would truncate the append-only sample file.
"$helper" run --root "$root" --state "$scratch/ok" --duration 1 --interval 1 \
	--gates "$root/gates.log" >"$scratch/reuse.msg" 2>&1
rc=$?
[ "$rc" -eq 2 ] && ok ||
	fail "state: a non-empty state dir without --resume must exit 2, saw $rc"
grep -q -- '--resume' "$scratch/reuse.msg" && ok ||
	fail "state: the refusal must name the --resume flag"

# A planned stop and a resume must extend the same run: samples append, the
# stored budget wins, and the powered-off gap is not counted as observed time.
persist=$scratch/persist
"$helper" run --root "$root" --state "$persist" --duration 4 --interval 1 \
	--gates "$root/gates.log" >/dev/null 2>&1 &
p_pid=$!
sleep 2
"$helper" note-stop "$persist" >/dev/null 2>&1
wait "$p_pid"
rows1=$(awk 'END { print (NR > 1 ? NR - 1 : 0) }' "$persist/samples.tsv")
first1=$(awk 'NR == 2' "$persist/samples.tsv")
[ "${rows1:-0}" -ge 2 ] && ok ||
	fail "resume: the first session must append samples before the planned stop"
grep -q '"end_reason": "planned"' "$persist/state.json" && ok ||
	fail "note-stop: the open session must close as planned"
sleep 2
"$helper" run --resume --root "$root" --state "$persist" --duration 999 \
	--interval 1 --gates "$root/gates.log" >/dev/null 2>&1
rc=$?
[ "$rc" -eq 0 ] && ok ||
	fail "resume: a resumed run that reaches the budget must exit 0, saw $rc"
[ "$(verdict_of "$persist")" = PASS ] && ok ||
	fail "resume: a resumed run that reaches the budget must be PASS"
rows2=$(awk 'END { print (NR > 1 ? NR - 1 : 0) }' "$persist/samples.tsv")
[ "${rows2:-0}" -gt "${rows1:-0}" ] && ok ||
	fail "resume: the resumed session must append, not truncate (was ${rows1:-0}, now ${rows2:-0})"
[ "$(grep -c '^#sample' "$persist/samples.tsv")" -eq 1 ] && ok ||
	fail "resume: the sample header must appear exactly once"
first2=$(awk 'NR == 2' "$persist/samples.tsv")
[ "$first2" = "$first1" ] && ok ||
	fail "resume: the first session's first row must be preserved verbatim"
budget2=$(sed -n 's/.*"budget_seconds": \([0-9]*\).*/\1/p' "$persist/state.json")
[ "${budget2:-0}" -eq 4 ] && ok ||
	fail "resume: the stored budget must win over --duration, saw ${budget2:-none}"
obs=$(sed -n 's/.*"observed_seconds": \([0-9]*\).*/\1/p' "$persist/state.json")
ela=$(sed -n 's/.*"elapsed_seconds": \([0-9]*\).*/\1/p' "$persist/state.json")
span_sum=$(awk -F'\t' 'NR > 1 { id=$30+0; if (!(id in f)) f[id]=$3; l[id]=$3 } END { s=0; for (k in f) { d=l[k]-f[k]; if (d > 0) s+=d } print s }' "$persist/samples.tsv")
[ "${obs:-0}" -eq "${span_sum:-1}" ] && ok ||
	fail "gap: observed_seconds must equal the in-session spans (observed ${obs:-?}, spans ${span_sum:-?})"
[ "${obs:-9}" -lt "${ela:-0}" ] && ok ||
	fail "gap: observed_seconds must exclude the powered-off gap (observed ${obs:-?}, elapsed ${ela:-?})"
[ "${obs:-0}" -ge 4 ] && ok ||
	fail "resume: the resumed run must reach the budget, saw ${obs:-?}"
grep -q '"reason": "between-sessions"' "$persist/state.json" && ok ||
	fail "gap: state.json must record the between-session gap"
gaps=$(sed -n 's/.*"seconds": \([0-9]*\).*/\1/p' "$persist/state.json" | head -n 1)
[ "${gaps:-0}" -ge 1 ] && ok ||
	fail "gap: the recorded gap must be at least one second, saw ${gaps:-?}"
sess=$(sed -n 's/.*"session_count": \([0-9]*\).*/\1/p' "$persist/verdict.json")
[ "${sess:-0}" -eq 2 ] && ok ||
	fail "resume: the state must record two sessions, saw ${sess:-?}"

# A budget met only by adding a powered-off gap must FAIL: observed time is
# the sum of the in-session spans, never the wall clock between them.
gapstate=$scratch/gap-budget
"$helper" run --root "$root" --state "$gapstate" --duration 6 --interval 1 \
	--gates "$root/gates.log" >/dev/null 2>&1 &
g1=$!
sleep 2
kill -TERM "$g1" 2>/dev/null
wait "$g1"
sleep 3
"$helper" run --resume --root "$root" --state "$gapstate" --interval 1 \
	--gates "$root/gates.log" >/dev/null 2>&1 &
g2=$!
sleep 2
kill -TERM "$g2" 2>/dev/null
wait "$g2"
rc=$?
[ "$rc" -ne 0 ] && ok ||
	fail "gap budget: a run that only meets the budget across a gap must exit non-zero"
[ "$(verdict_of "$gapstate")" = FAIL ] && ok ||
	fail "gap budget: the verdict must be FAIL, not PASS"
case $(failed_of "$gapstate") in
*coverage*) ok ;;
*) fail "gap budget: coverage must be the failed criterion" ;;
esac
gobs=$(sed -n 's/.*"observed_seconds": \([0-9]*\).*/\1/p' "$gapstate/state.json")
gela=$(sed -n 's/.*"elapsed_seconds": \([0-9]*\).*/\1/p' "$gapstate/state.json")
[ "${gobs:-9}" -lt 6 ] && ok ||
	fail "gap budget: observed_seconds must stay under the budget, saw ${gobs:-?}"
[ "${gela:-0}" -ge 6 ] && ok ||
	fail "gap budget: elapsed_seconds must cover the budget once the gap is counted, saw ${gela:-?}"

# A reboot starts a new session, so the refcount baseline must reset: a
# reference held after the reboot is not a leak against the first boot.
cp -a "$root" "$scratch/root-reboot"
printf '0\n' >"$scratch/root-reboot/sys/module/sm750hdmidrm/refcnt"
"$helper" run --root "$scratch/root-reboot" --state "$scratch/reboot" \
	--duration 4 --interval 1 --gates "$scratch/root-reboot/gates.log" \
	>/dev/null 2>&1 &
r1=$!
sleep 2
kill -TERM "$r1" 2>/dev/null
wait "$r1"
printf '2\n' >"$scratch/root-reboot/sys/module/sm750hdmidrm/refcnt"
printf 'fixture-boot-b\n' >"$scratch/root-reboot/proc/sys/kernel/random/boot_id"
"$helper" run --resume --root "$scratch/root-reboot" --state "$scratch/reboot" \
	--interval 1 --gates "$scratch/root-reboot/gates.log" >/dev/null 2>&1
rc=$?
[ "$rc" -eq 0 ] && ok ||
	fail "reboot refcount: a per-session baseline must keep the run passing, saw exit $rc"
[ "$(verdict_of "$scratch/reboot")" = PASS ] && ok ||
	fail "reboot refcount: the verdict must be PASS after a reboot start"
case $(failed_of "$scratch/reboot") in
*module-refcount*) fail "reboot refcount: the leak detector must reset its baseline per session" ;;
*) ok ;;
esac
boots=$(sed -n 's/.*"boot_count": \([0-9]*\).*/\1/p' "$scratch/reboot/verdict.json")
[ "${boots:-0}" -eq 2 ] && ok ||
	fail "reboot refcount: the state must record two boots, saw ${boots:-?}"

# An end with no marker and no clean shutdown is unknown: it can only be
# INCOMPLETE, and only --accept-unknown-end may turn that into a PASS.
ub=$scratch/unknown
"$helper" run --root "$root" --state "$ub" --duration 4 --interval 1 \
	--gates "$root/gates.log" >/dev/null 2>&1 &
u1=$!
sleep 2
kill -9 "$u1" 2>/dev/null
wait "$u1" 2>/dev/null
"$helper" run --resume --root "$root" --state "$ub" --interval 1 \
	--gates "$root/gates.log" >/dev/null 2>&1
rc=$?
[ "$rc" -ne 0 ] && ok ||
	fail "unknown end: an unknown session end must not exit 0"
[ "$(verdict_of "$ub")" = INCOMPLETE ] && ok ||
	fail "unknown end: the verdict must be INCOMPLETE, saw '$(verdict_of "$ub")'"
grep -q '"end_reason": "unknown"' "$ub/state.json" && ok ||
	fail "unknown end: the reconciled session must be recorded as unknown"
"$helper" run --resume --accept-unknown-end --root "$root" --state "$ub" \
	--interval 1 --gates "$root/gates.log" >/dev/null 2>&1
rc=$?
[ "$rc" -eq 0 ] && ok ||
	fail "unknown end: --accept-unknown-end must let a complete run exit 0, saw $rc"
[ "$(verdict_of "$ub")" = PASS ] && ok ||
	fail "unknown end: --accept-unknown-end must clear INCOMPLETE to PASS"

# `status` must read a chunk that is still running. ROOT-ACTIONS 3.18 tells the
# owner to run it between chunks, and that is exactly when verdict.json does
# not exist: the check that is needed most must not fail then.
"$helper" run --root "$root" --state "$scratch/progress" --duration 20 \
	--interval 1 --gates "$root/gates.log" >/dev/null 2>&1 &
prog_pid=$!
sleep 3
[ -r "$scratch/progress/verdict.json" ] &&
	fail "status in progress: the fixture window must still be running"
prog_out=$("$helper" status "$scratch/progress" 2>&1)
prog_rc=$?
kill -TERM "$prog_pid" 2>/dev/null
wait "$prog_pid" 2>/dev/null
[ "$prog_rc" -eq 0 ] && ok ||
	fail "status in progress: a live state dir must exit 0, saw $prog_rc, said '$prog_out'"
case $prog_out in
*observed_seconds*) ok ;;
*) fail "status in progress: the progress block must print observed_seconds, saw '$prog_out'" ;;
esac
case $prog_out in
*budget_seconds*20*) ok ;;
*) fail "status in progress: the progress block must print the stored budget 20, saw '$prog_out'" ;;
esac
case $prog_out in
*'in progress'*) ok ;;
*) fail "status in progress: the progress block must end with in progress, saw '$prog_out'" ;;
esac
case $prog_out in
*'end null'*) ok ;;
*) fail "status in progress: an open session must be reported as end null, saw '$prog_out'" ;;
esac
case $prog_out in
*'"verdict"'*) fail "status in progress: no verdict may be printed before the run finished" ;;
*) ok ;;
esac

# A directory that holds neither file is an operator error, not a failed soak:
# exit 2 with a message naming both files, so it is not mistaken for a verdict.
miss_out=$("$helper" status "$scratch/no-such-state" 2>&1)
miss_rc=$?
[ "$miss_rc" -eq 2 ] && ok ||
	fail "status missing dir: a directory with no state must exit 2, saw $miss_rc"
case $miss_out in
*'neither state.json nor verdict.json'*) ok ;;
*) fail "status missing dir: the message must name both files, saw '$miss_out'" ;;
esac
case $miss_out in
*'finished run?'*) fail "status missing dir: a missing directory is not an unfinished soak" ;;
*) ok ;;
esac

# A finished run keeps its old shape: the verdict line first, then the summary,
# and the exit status of that verdict.
fin_out=$("$helper" status "$scratch/ok" 2>/dev/null)
rc=$?
[ "$rc" -eq 0 ] && ok || fail "status finished: a PASS run must still exit 0, saw $rc"
fin_first=$(printf '%s\n' "$fin_out" | head -n 1)
case $fin_first in
'"verdict": "PASS"'*) ok ;;
*) fail "status finished: the first line must be the verdict line, saw '$fin_first'" ;;
esac
case $fin_out in
*'criteria .....'*) ok ;;
*) fail "status finished: the summary must still be printed under the verdict" ;;
esac
"$helper" status "$gapstate" >/dev/null 2>&1
rc=$?
[ "$rc" -eq 1 ] && ok ||
	fail "status finished: a finished run that is not PASS must exit 1, saw $rc"

# ---------------------------------------------------------------------------
# Planted controls: the static arm must reject each forbidden construct.
# ---------------------------------------------------------------------------
control chvt
control vt-activate
control unshare
control dev-input
control compositor
control signal
control coverage
control append-samples
control state-inplace
control no-observed
control no-epoch
control no-limitations
control no-accept
control global-refcount
control gap-coverage
control status-no-progress

if [ "$failures" -ne 0 ]; then
	printf 'soak helper checks FAILED (%s failure(s) in %s assertions, %s planted controls)\n' \
		"$failures" "$assertions" "$controls" >&2
	exit 1
fi
printf 'soak helper checks passed (%s assertions, %s planted controls)\n' \
	"$assertions" "$controls"
exit 0

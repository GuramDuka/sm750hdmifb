#!/bin/sh
# sm750-soak - sample one SM750 panel for hours and write a machine-readable
# verdict, so a release report can cite a window longer than one command.
#
# Why it exists: every other helper in this tree measures one moment. A driver
# that stops scanning out, leaks a reference or starts failing mode sets does
# so after an hour of use, and a verdict taken from one sample cannot tell a
# transient from a failure. This helper takes a sample every INTERVAL seconds
# for a BUDGET of observed seconds, appends one tab-separated row per sample,
# and derives its verdict from the whole series: counts of out-of-range samples
# and counts of new fault lines, never a single reading. A run with fewer than
# two samples is never PASS.
#
# Persistent, checkpointed runs. A host that cannot stay powered for the whole
# budget is run in chunks: each chunk is one session, and the state directory
# carries the accumulated evidence across reboots. `--state DIR` names that
# directory; `--outdir DIR` is accepted as an alias. A first chunk creates the
# directory; `--resume` continues an existing one. A run WITHOUT `--resume` on
# a non-empty state directory refuses with exit 2, so a fresh chunk can never
# silently overwrite earlier evidence.
#
#   state.json        atomically rewritten after every sample (temp file plus
#                     rename, so a power cut cannot leave half a file): the
#                     schema, the budget, observed and elapsed seconds, the
#                     longest block, one entry per session and the gaps
#                     between them. Observed seconds count in-session sample
#                     spans only; a powered-off interval is recorded in gaps[]
#                     and is never counted as soak time.
#   samples.tsv       append-only across sessions, never truncated. The
#                     original 29 columns keep their order and meaning; the
#                     session id and the boot id are appended as columns 30
#                     and 31.
#   session-ends.tsv  append-only end record per session: id, end epoch, end
#                     time and end reason (planned, clean or unknown).
#   verdict.json      the machine-readable verdict, plus max_block_seconds and
#                     a limitations[] array a report must quote.
#   summary.txt       the same verdict as text.
#
# `note-stop DIR` writes a planned-stop marker; a session that sees it ends
# planned rather than unknown. A chunk stopped with a signal ends clean. A
# session with neither marker nor clean end is recorded unknown and makes the
# verdict INCOMPLETE unless `--accept-unknown-end` is given. PASS needs the
# observed seconds to reach the budget, zero criterion failures in every
# session, and every session to end planned or clean.
#
# Read-only, by construction. It reads 0444 sysfs attributes, /proc and the
# current boot's kernel log, and it may run one read-only register helper. It
# never opens a DRM node, never grabs a console, never switches a VT, never
# unshares /dev/input, never starts a graphical server and never signals a
# process: it has no reason to. It runs as the invoking user; the only
# privileged step is an optional `sudo -n /usr/local/sbin/sm750-regs`
# (allowlisted, read-only), and a refusal is recorded as an unavailable field,
# not treated as a failure.
#
# What one sample records (all of it in samples.tsv, header order):
#   panel state      mode, refresh_hz, crtc, hpd, rxsense, link_state in one
#                    cell, plus vblank_count on its own column
#   crc              a value when a read-only path yields one, else an explicit
#                    unavailable reason (enabling a CRC source writes debugfs,
#                    so this helper does not do it)
#   GAP-B8 counters  the eleven b8_* attributes, or `-` when the loaded module
#                    predates them
#   module           refcnt, version, resident size from /proc/modules
#   memory           MemAvailable from /proc/meminfo
#   kernel log       new lines and new hard fault lines since the previous
#                    sample (delta only, so an old fault cannot fail a run)
#   gates            PASS, FAIL or `unavailable:<reason>` from the last
#                    recorded gate log named by --gates
#
# Verdict criteria, each one a count or a range, never a transient:
#   card-present      the PCI device directory existed in every sample
#   panel-vblank      vblank_count was present in every sample and never
#                     decreased within a session, and PANEL_CURRENT_LINE took
#                     more than one value. A stalled vblank window is recorded
#                     and not failed: an idle pipe freezes vblank_count through
#                     DRM core's vblankoffdelay (runtime/34-vblank-idle-freeze),
#                     while the panel line keeps moving because the raster
#                     runs regardless. A panel_cell change is recorded in
#                     state.json, never failed.
#   vram-range        vram_used_bytes <= vram_total_bytes and vram_total_bytes
#                     equals mem_info_vram_total in every sample
#   module-refcount   0..16 in every sample and never more than the session's
#                     first sample + 1. The baseline resets at each session, so
#                     a value that differs after a reboot is not a leak. Zero
#                     is legitimate and expected on an idle host: the driver
#                     takes no reference of its own, and with no fbdev client
#                     and no open DRM file there is nothing to count. The
#                     criterion exists to catch a leak, so a rising value is
#                     the failure, not a low one.
#   module-identity   the module version never changed (a reload is a new
#                     driver instance, so the run no longer measures one)
#   module-size       the resident module size never changed
#   mem-floor         MemAvailable stayed above --mem-floor (default 65536 kB),
#                     so an unattended run cannot starve the owner's machine
#   log-quiet         zero new driver fault lines and zero new kernel-wide
#                     severe lines over the whole window. Only the current
#                     boot's slice of the log is read.
#   counters-monotonic  a b8_* counter decrease starts a new epoch and is
#                     recorded in state.json, never a failure (a decrease is a
#                     reload or a reset, not a soak failure)
#   gates-recorded    no sample read gates=FAIL
#   coverage          at least two samples and the budget completed
#
# Usage:
#   sm750-soak run [--state DIR] [--resume] [--accept-unknown-end]
#                  [--duration SECS] [--interval SECS]
#                  [--gates FILE] [--mem-floor KB] [--root DIR]
#   sm750-soak note-stop DIR
#   sm750-soak status DIR
#
# `--outdir DIR` is a documented alias for `--state DIR`.
#
# Exit codes:
#   0  the run finished and its verdict is PASS, or `status` read a state
#      directory whose run is still in progress
#   1  the run finished (or was interrupted) and its verdict is not PASS
#   2  usage error, a non-empty state directory without --resume, or `status`
#      on a directory that holds neither state.json nor verdict.json (a wrong
#      directory is an operator error, not a failed soak)
#   3  environment problem before the first sample: no device directory, no
#      loaded module, an unusable state directory, or a refused location
set -eu
export TMPDIR=${TMPDIR:-/mega/tmp/sm750/tmp}

PROG=sm750-soak
BDF=0000:01:00.0
SOAK_BASE=/mega/tmp/sm750
GATES_DEFAULT=$SOAK_BASE/soak/last-gate-results.txt
REGS_DEFAULT=/usr/local/sbin/sm750-regs
CRC_DEFAULT=/usr/local/sbin/sm750-crc

# Driver fault markers, verbatim from the census pinned by
# tests/check-scratch-policy.sh, applied to lines that name this driver.
CENSUS='failed to enable HDMI mode|flip_done timed out|commit wait timed out|refcount_t: underflow|did not latch|panel did not acknowledge|enable-fail state|WARNING|BUG:'
# Kernel-wide severe markers: an unattended host must not log these anywhere.
SEVERE='BUG:|Oops|general protection fault|kernel NULL pointer dereference|lockdep'

DURATION=86400
INTERVAL=60
MEM_FLOOR=65536
OUT=
GATES=$GATES_DEFAULT
ROOT=
SYS=/sys
PROC=/proc
REGS=$REGS_DEFAULT
CRC=$CRC_DEFAULT
LOGMODE=none
LOGPATH=
DEV=
MOD=
SAMPLES=
ENDS=
EXPECTED=0
STARTED_UTC=
FINALIZED=0
COMPLETE=0
TMPD=
LOGLINES_PREV=0
FAULTS_PREV=0
WRAPS=0
RESUME=0
ACCEPT_UNKNOWN=0
BUDGET=0
CREATED=
BOOT_ID=
SESSION_ID=0
SESSION_ACTIVE=0
SESSION_CLOSED=0
END_REASON=
OBSERVED=0
MAXBLOCK=0
NSESS=0
NBOOTS=0
VERDICT=

usage() {
	cat >&2 <<'EOF'
usage: sm750-soak run [--state DIR] [--resume] [--accept-unknown-end]
                      [--duration SECS] [--interval SECS] [--outdir DIR]
                      [--gates FILE] [--mem-floor KB] [--root DIR]
       sm750-soak note-stop DIR
       sm750-soak status DIR

  run        sample the panel, the b8_* counters, the module refcount, VRAM
             use, resident memory, dmesg delta counts and the last recorded
             gate results every --interval seconds until the observed time
             reaches --duration seconds. The evidence accumulates in --state
             (alias --outdir), default /mega/tmp/sm750/soak/<UTC stamp>.
  note-stop  write a planned-stop marker into an active state directory, so
             the running session ends planned.
  status     print the verdict line and the summary of a finished run; exit 0
             when it is PASS, 1 otherwise. A state directory without
             verdict.json but with state.json (a chunk still running, or a run
             between chunks) prints a progress block from state.json and the
             latest sample of samples.tsv, then `in progress`, and exits 0. A
             directory holding neither file exits 2: that is a wrong path, not
             a failed soak.

Options:
  --state DIR       persistent state directory. A first chunk creates it; a
                    non-empty directory needs --resume. --outdir is an alias.
  --resume          continue an existing state directory: append samples,
                    close any session the last boot left open, and keep the
                    stored budget.
  --accept-unknown-end
                    let an unknown session end fall through to the normal
                    criteria instead of forcing INCOMPLETE.
  --duration SECS   total budget in seconds, 1..172800. Default 86400 (24 h).
  --interval SECS   minimum seconds between samples, 1..3600; each sample's
                    own runtime adds to the gap. Default 60.
  --gates FILE      plain-text log of the last recorded gate results.
                    Default /mega/tmp/sm750/soak/last-gate-results.txt.
  --mem-floor KB    MemAvailable floor in kB. Default 65536.
  --root DIR        test fixture only, used by tests/check-soak-helper.sh.

The helper reads only. It never opens a DRM node, never grabs a console, never
switches a VT, never unshares /dev/input, never starts a graphical server and
never signals a process. A verdict needs at least two samples: one reading
cannot separate a transient from a failure.

Exit codes: 0 PASS/complete or in progress, 1 not PASS, 2 usage or a wrong
state directory, 3 environment problem.
EOF
	exit 2
}

die_env() {
	echo "$PROG: $*" >&2
	exit 3
}

isnum() {
	case ${1:-} in
	'' | *[!0-9]*) return 1 ;;
	*) return 0 ;;
	esac
}

# read_attr NAME - a trimmed single-line value from the PCI device directory,
# or `-`. No sysfs attribute this helper reads contains whitespace, so the
# trim is what keeps a stray newline out of a tab-separated cell.
read_attr() {
	read_file "$DEV/$1"
}

read_file() { # read_file PATH - trimmed value or -
	v=
	if [ -r "$1" ]; then
		v=$(tr -d '[:space:]' <"$1" 2>/dev/null) || v=
	fi
	printf '%s' "${v:--}"
}

# panel_line - PANEL_CURRENT_LINE from the read-only register helper. That
# helper needs debugfs, so it is tried unprivileged first and then through the
# grant the host already carries; a refusal yields `-`, never a failure.
panel_line() {
	out=
	if [ -n "$REGS" ] && [ -x "$REGS" ]; then
		# Keep partial output: the helper can print registers and still
		# report a non-zero status from one failed probe file.
		out=$("$REGS" 2>/dev/null) || :
	fi
	if [ -z "$out" ] && [ -z "$ROOT" ] && [ -x "$REGS" ] &&
		command -v sudo >/dev/null 2>&1; then
		out=$(sudo -n "$REGS" 2>/dev/null </dev/null) || :
	fi
	if [ -z "$out" ]; then
		printf '%s' "-"
		return 0
	fi
	line=$(printf '%s\n' "$out" | grep -F 'PANEL_CURRENT_LINE' |
		awk '{print $NF; exit}') || line=
	printf '%s' "${line:--}"
}

# crc_sample - a crc value if a read-only path yields one, else an explicit
# unavailable reason. Enabling a CRC source writes the debugfs control, so this
# helper never does it: `probe` is the read-only subcommand and it reports
# availability, not a value.
crc_sample() {
	out=
	if [ -n "$CRC" ] && [ -x "$CRC" ]; then
		out=$("$CRC" 2>/dev/null) || :
	fi
	if [ -z "$out" ] && [ -z "$ROOT" ] && [ -x "$CRC" ] &&
		command -v sudo >/dev/null 2>&1; then
		out=$(sudo -n "$CRC" 2>/dev/null </dev/null) || :
	fi
	if [ -z "$out" ]; then
		printf '%s' 'unavailable:no-read-only-crc-path'
		return 0
	fi
	if printf '%s\n' "$out" | grep -qF 'crc/source'; then
		supported=$(read_attr crc_supported)
		printf 'unavailable:probe-only-supported=%s' "$supported"
	else
		printf '%s' 'unavailable:probe-reported-no-source'
	fi
}

# init_log_source - the current boot's kernel log only. A persistent run must
# never read a previous boot's messages, so the journal form is always `-b`.
init_log_source() {
	if [ -n "$ROOT" ]; then
		if [ -r "$ROOT/dmesg.log" ]; then
			LOGMODE=file
			LOGPATH=$ROOT/dmesg.log
		else
			LOGMODE=none
		fi
		return 0
	fi
	if command -v dmesg >/dev/null 2>&1 && dmesg >/dev/null 2>&1; then
		LOGMODE=dmesg
	elif command -v journalctl >/dev/null 2>&1 &&
		journalctl -k -b --no-pager >/dev/null 2>&1; then
		LOGMODE=journal
	else
		LOGMODE=none
	fi
}

log_read() {
	case $LOGMODE in
	file) cat "$LOGPATH" 2>/dev/null || true ;;
	dmesg) dmesg 2>/dev/null || true ;;
	journal) journalctl -k -b --no-pager 2>/dev/null || true ;;
	*) : ;;
	esac
}

log_lines() {
	log_read | wc -l | tr -d ' '
}

# hard_faults - the number of fault lines in the current boot's buffer: severe
# lines anywhere plus driver-marked lines that name sm750. Counted over the
# whole buffer and differenced per session, so a ring-buffer wrap cannot rescan
# old lines as new ones.
hard_faults() {
	severe=$(log_read | grep -cE "$SEVERE" 2>/dev/null) || severe=0
	driver=$(log_read | grep -E "$CENSUS" 2>/dev/null | grep -cF 'sm750') ||
		driver=0
	isnum "$severe" || severe=0
	isnum "$driver" || driver=0
	printf '%s' "$((severe + driver))"
}

gates_sample() {
	if [ -z "$GATES" ] || [ ! -r "$GATES" ]; then
		printf '%s' 'unavailable:no-gate-log'
		return 0
	fi
	# A gate that plants a defect prints the rejected control, and those lines
	# carry the words FAIL or ERROR. They are a gate passing, so they cannot be
	# read as a gate failing; only a line that reports a real failure counts.
	scan=$(grep -vE 'rejected:' "$GATES" 2>/dev/null || :)
	if printf '%s\n' "$scan" |
		grep -qE '(^|[[:space:]])(FAIL|FAILED|ERROR|Traceback)(:|[[:space:]]|$)' \
			2>/dev/null; then
		printf '%s' 'FAIL'
	elif printf '%s\n' "$scan" | grep -qE '(^|[[:space:]])ok:' 2>/dev/null; then
		printf '%s' 'PASS'
	elif printf '%s\n' "$scan" | grep -qF 'passed' 2>/dev/null; then
		printf '%s' 'PASS'
	else
		printf '%s' 'unavailable:no-gate-marker'
	fi
}
sample_once() { # sample_once N
	n=$1
	present=0
	if [ -d "$DEV" ]; then
		present=1
	fi
	mode=$(read_attr active_mode)
	refresh=$(read_attr active_mode_refresh_hz)
	crtc=$(read_attr active_crtc)
	vblank=$(read_attr vblank_count)
	linkstate=$(read_attr link_state)
	hpd=$(read_attr hpd)
	rx=$(read_attr rxsense)
	vused=$(read_attr vram_used_bytes)
	vtot=$(read_attr vram_total_bytes)
	vmem=$(read_attr mem_info_vram_total)
	refcnt=$(read_file "$MOD/refcnt")
	version=$(read_file "$MOD/version")
	# Resident module size in bytes, field 2 of the /proc/modules row.
	modsize=$(awk -v m=sm750hdmidrm '$1 == m { print $2; exit }' \
		"$PROC/modules" 2>/dev/null) || modsize=
	[ -n "${modsize:-}" ] || modsize=-
	memavail=$(awk '/^MemAvailable:/ { print $2; exit }' \
		"$PROC/meminfo" 2>/dev/null) || memavail=
	[ -n "${memavail:-}" ] || memavail=-
	panel=$(panel_line)
	crc=$(crc_sample)
	gates=$(gates_sample)

	# The panel cell folds the four liveness attributes sysfs exposes without
	# a card node, so a report can read the panel from one column.
	panelcell=$mode:$refresh:$crtc:$hpd:$rx:$linkstate

	lines=$(log_lines)
	faults=$(hard_faults)
	dlines=0
	dfaults=0
	if isnum "$lines" && isnum "$faults"; then
		if [ "$lines" -ge "$LOGLINES_PREV" ]; then
			dlines=$((lines - LOGLINES_PREV))
		else
			WRAPS=$((WRAPS + 1))
		fi
		if [ "$faults" -ge "$FAULTS_PREV" ]; then
			dfaults=$((faults - FAULTS_PREV))
		else
			WRAPS=$((WRAPS + 1))
		fi
		LOGLINES_PREV=$lines
		FAULTS_PREV=$faults
	fi

	ROW=$n
	for field in "$(date -u +%Y-%m-%dT%H:%M:%SZ)" "$(date +%s)" "$present" \
		"$panelcell" "$vused" "$vtot" "$vmem" "$refcnt" "$version" \
		"$modsize" "$memavail" "$vblank" "$panel" "$crc"; do
		ROW=$ROW$TAB$field
	done
	for name in b8_mode_attempts b8_mode_failures b8_mode_retries \
		b8_stage_failures b8_i2c_write_timeouts b8_i2c_recoveries \
		b8_ready_expired b8_ddc_grant_timeouts b8_edid_reads \
		b8_edid_failures b8_counters_epoch_s; do
		ROW=$ROW$TAB$(read_attr "$name")
	done
	ROW=$ROW$TAB$gates$TAB$dlines$TAB$dfaults$TAB$SESSION_ID$TAB$BOOT_ID
	printf '%s\n' "$ROW" >>"$SAMPLES"

	printf '%s: sample %s session %s %s panel=%s vblank=%s vram=%s/%s refcnt=%s faults+=%s\n' \
		"$PROG" "$n" "$SESSION_ID" "$(date -u +%H:%M:%SZ)" "$mode" \
		"$vblank" "$vused" "$vtot" "$refcnt" "$dfaults"
}

# evaluate FILE COMPLETE - one criterion per line: name TAB ok(1|0) TAB detail.
# COMPLETE is 1 when the observed time reached the budget. Refcount and vblank
# baselines are per session, so a reboot does not read as a leak or a stall.
evaluate() {
	awk -F'\t' -v floor="$MEM_FLOOR" -v complete="$2" '
	NR == 1 { next }
	{
		n++
		sid = $30 + 0
		if (!(sid in seen)) { seen[sid] = 1; nsess++; order[nsess] = sid }
		cnt[sid]++
		if ($4 != 1) miss++
		if ($13 ~ /^[0-9]+$/) {
			vb++
			if (firstvb[sid] == "") firstvb[sid] = $13
			if (prevvb[sid] != "") {
				if ($13 + 0 < prevvb[sid] + 0) vdec[sid]++
				if ($13 + 0 == prevvb[sid] + 0) {
					stall[sid]++
					if (stall[sid] > maxstall) maxstall = stall[sid]
				} else stall[sid] = 0
			}
			prevvb[sid] = $13
			lastvb[sid] = $13
		}
		if ($14 != "" && $14 != "-") pl[sid SUBSEP $14] = 1
		if ($6 ~ /^[0-9]+$/ && $7 ~ /^[0-9]+$/ && $6 + 0 > $7 + 0) vrbad++
		if ($7 ~ /^[0-9]+$/ && $8 ~ /^[0-9]+$/ && $7 + 0 != $8 + 0) vrbad++
		if ($9 ~ /^[0-9]+$/) {
			if (!(sid in firstref)) firstref[sid] = $9
			if ($9 + 0 > 16) refbad++
			if ($9 + 0 > firstref[sid] + 1) refbad++
		}
		if (firstver == "") firstver = $10
		else if ($10 != firstver) verbad++
		if (firstsize == "") firstsize = $11
		else if ($11 != firstsize) sizebad++
		if ($12 ~ /^[0-9]+$/ && $12 + 0 < floor + 0) membad++
		if ($29 ~ /^[0-9]+$/) faults += $29
		for (i = 16; i <= 26; i++) {
			if ($i !~ /^[0-9]+$/) continue
			key = sid SUBSEP i
			if ((key in prevc) && $i + 0 < prevc[key] + 0) nepochs++
			prevc[key] = $i
		}
		if ($27 == "FAIL") gatesbad++
		else if ($27 ~ /^unavailable:/) gatesna++
	}
	END {
		vbok = (vb == n && n > 0)
		for (j = 1; j <= nsess; j++) {
			s = order[j]
			pn = 0
			for (k in pl) { split(k, pp, SUBSEP); if (pp[1] + 0 == s) pn++ }
			if (vdec[s] != 0) vbok = 0
			if (cnt[s] >= 2 && pn < 2) vbok = 0
			if (cnt[s] < 2 && pn < 1) vbok = 0
		}
		printf "card-present\t%d\t%d of %d samples found the PCI device directory\n", (miss == 0 && n > 0 ? 1 : 0), n - miss, n
		printf "panel-vblank\t%d\tpresent in %d of %d samples, %d session(s), %d decrease(s) within a session, longest stall %d sample(s), PANEL_CURRENT_LINE took more than one value per session (an idle pipe freezes vblank_count by design; a panel_cell change is recorded, not failed)\n", vbok, vb, n, nsess, vdec[order[1]] + 0, maxstall
		printf "vram-range\t%d\t%d sample(s) out of range or inconsistent\n", (vrbad == 0 ? 1 : 0), vrbad
		printf "module-refcount\t%d\t%d sample(s) outside 0..16 or above the session first+1\n", (refbad == 0 ? 1 : 0), refbad
		printf "module-identity\t%d\t%d sample(s) carried a different module version\n", (verbad == 0 ? 1 : 0), verbad
		printf "module-size\t%d\t%d sample(s) carried a different resident module size\n", (sizebad == 0 ? 1 : 0), sizebad
		printf "mem-floor\t%d\t%d sample(s) below MemAvailable %d kB\n", (membad == 0 ? 1 : 0), membad, floor
		printf "log-quiet\t%d\t%d new driver fault line(s) and kernel severe line(s)\n", (faults == 0 ? 1 : 0), faults
		printf "counters-monotonic\t1\t%d decrease(s) recorded as new epoch(s), none failed\n", nepochs
		printf "gates-recorded\t%d\t%d sample(s) read gates=FAIL, %d sample(s) had no gate log\n", (gatesbad == 0 ? 1 : 0), gatesbad, gatesna
		printf "coverage\t%d\t%d sample(s) taken, window %s\n", ((n >= 2 && complete + 0 == 1) ? 1 : 0), n, (complete + 0 == 1 ? "completed" : "cut short")
	}
	' "$1"
}
json_str() {
	printf '"%s"' "${1:-}"
}

# json_num FILE KEY - the first integer value of KEY in FILE, or `unknown` when
# the key is absent or the file is unreadable. state.json is one flat key per
# line, so a first match is enough and no JSON parser is needed.
json_num() {
	v=$(sed -n "s/.*\"$2\": \([0-9][0-9]*\).*/\1/p" "$1" 2>/dev/null |
		head -n 1) || v=
	printf '%s' "${v:-unknown}"
}

# write_state - rewrite state.json atomically. The JSON is built into a
# temporary file beside it and renamed, so a power cut leaves either the old
# complete file or the new complete file, never half of one. Called after every
# sample, so the checkpoint never trails the evidence by more than one row.
write_state() {
	[ -n "${OUT:-}" ] && [ -d "$OUT" ] || return 0
	[ -n "${SAMPLES:-}" ] || return 0
	[ -e "$ENDS" ] || : >"$ENDS"
	tmp=$OUT/state.json.tmp
	awk -F'\t' -v created="${CREATED:-unknown}" -v budget="${BUDGET:-0}" '
	BEGIN {
		cname[16] = "b8_mode_attempts"; cname[17] = "b8_mode_failures"
		cname[18] = "b8_mode_retries"; cname[19] = "b8_stage_failures"
		cname[20] = "b8_i2c_write_timeouts"; cname[21] = "b8_i2c_recoveries"
		cname[22] = "b8_ready_expired"; cname[23] = "b8_ddc_grant_timeouts"
		cname[24] = "b8_edid_reads"; cname[25] = "b8_edid_failures"
		cname[26] = "b8_counters_epoch_s"
	}
	FILENAME == ARGV[1] {
		if ($1 ~ /^[0-9]+$/) {
			er[$1 + 0] = $4; ee[$1 + 0] = $2; ei[$1 + 0] = $3
		}
		next
	}
	FNR == 1 { next }
	{
		id = $30 + 0
		if (!(id in seen)) {
			seen[id] = 1; order[++k] = id
			first[id] = $3; fts[id] = $2; boot[id] = $31; cnt[id] = 0
		}
		last[id] = $3; lts[id] = $2; cnt[id]++
		if (!($31 in seenb)) { seenb[$31] = 1; nb++ }
		if (firstpanel[id] == "") firstpanel[id] = $5
		else if ($5 != prevpanel[id]) {
			np++; p_sid[np] = id; p_from[np] = prevpanel[id]
			p_to[np] = $5; p_at[np] = $2
		}
		prevpanel[id] = $5
		for (i = 16; i <= 26; i++) {
			if ($i !~ /^[0-9]+$/) continue
			key = id SUBSEP i
			if ((key in prevc) && $i + 0 < prevc[key] + 0) {
				ne++; e_sid[ne] = id; e_ctr[ne] = cname[i]
				e_from[ne] = prevc[key]; e_to[ne] = $i; e_at[ne] = $2
			}
			prevc[key] = $i
		}
	}
	END {
		obs = 0; mx = 0
		for (i = 1; i <= k; i++) {
			s = last[order[i]] - first[order[i]]
			if (s < 0) s = 0
			obs += s
			if (s > mx) mx = s
		}
		el = 0
		if (k >= 2) el = last[order[k]] - first[order[1]]
		else if (k == 1) el = last[order[1]] - first[order[1]]
		if (el < 0) el = 0
		printf "{\n"
		printf "  \"schema\": 1,\n"
		printf "  \"created\": \"%s\",\n", created
		printf "  \"budget_seconds\": %d,\n", budget
		printf "  \"observed_seconds\": %d,\n", obs
		printf "  \"elapsed_seconds\": %d,\n", el
		printf "  \"max_block_seconds\": %d,\n", mx
		printf "  \"sessions\": ["
		for (i = 1; i <= k; i++) {
			id = order[i]
			printf "%s\n    {\"id\": %d, \"boot_id\": \"%s\", \"start\": \"%s\", \"end\": %s, \"end_reason\": %s, \"samples\": %d}", (i == 1 ? "" : ","), id, boot[id], fts[id], (id in ei ? "\"" ei[id] "\"" : "null"), (id in er ? "\"" er[id] "\"" : "null"), cnt[id]
		}
		printf "\n  ],\n"
		printf "  \"gaps\": ["
		for (i = 2; i <= k; i++) {
			p = order[i - 1]; c = order[i]
			s = first[c] - last[p]
			if (s < 0) s = 0
			printf "%s\n    {\"from\": \"%s\", \"to\": \"%s\", \"seconds\": %d, \"reason\": \"between-sessions\"}", (i == 2 ? "" : ","), lts[p], fts[c], s
		}
		printf "\n  ],\n"
		printf "  \"epochs\": ["
		for (i = 1; i <= ne; i++) {
			printf "%s\n    {\"session_id\": %d, \"counter\": \"%s\", \"from\": %d, \"to\": %d, \"at\": \"%s\"}", (i == 1 ? "" : ","), e_sid[i], e_ctr[i], e_from[i], e_to[i], e_at[i]
		}
		printf "\n  ],\n"
		printf "  \"panel_changes\": ["
		for (i = 1; i <= np; i++) {
			printf "%s\n    {\"session_id\": %d, \"from\": \"%s\", \"to\": \"%s\", \"at\": \"%s\"}", (i == 1 ? "" : ","), p_sid[i], p_from[i], p_to[i], p_at[i]
		}
		printf "\n  ]\n"
		printf "}\n"
	}' "$ENDS" "$SAMPLES" >"$tmp" || return 1
	mv -f "$tmp" "$OUT/state.json"
}

# close_session - append exactly one end record for the active session.
close_session() {
	[ -n "${OUT:-}" ] && [ -d "$OUT" ] || return 0
	[ -n "${ENDS:-}" ] || return 0
	[ "${SESSION_ACTIVE:-0}" -eq 1 ] || return 0
	[ "${SESSION_CLOSED:-0}" -eq 0 ] || return 0
	SESSION_CLOSED=1
	reason=${END_REASON:-clean}
	[ -n "$reason" ] || reason=clean
	endep=$(date +%s)
	endiso=$(date -u +%Y-%m-%dT%H:%M:%SZ)
	printf '%s\t%s\t%s\t%s\n' "$SESSION_ID" "$endep" "$endiso" "$reason" >>"$ENDS"
}

# read_stats - OBSERVED MAXBLOCK ELAPSED NSESS NBOOTS from the sample file.
# Observed is the sum of in-session sample spans; elapsed spans the first to
# the last sample and therefore includes the powered-off gaps.
read_stats() {
	set -- $(awk -F'\t' '
	NR == 1 { next }
	{
		id = $30 + 0
		if (!(id in first)) { first[id] = $3; order[++k] = id }
		last[id] = $3
		if (!($31 in b)) { b[$31] = 1; nb++ }
	}
	END {
		o = 0; mx = 0
		for (i = 1; i <= k; i++) {
			s = last[order[i]] - first[order[i]]
			if (s < 0) s = 0
			o += s
			if (s > mx) mx = s
		}
		el = 0
		if (k >= 2) el = last[order[k]] - first[order[1]]
		else if (k == 1) el = last[order[1]] - first[order[1]]
		if (el < 0) el = 0
		printf "%d %d %d %d %d", o, mx, el, k, nb + 0
	}' "$SAMPLES")
	OBSERVED=${1:-0}; MAXBLOCK=${2:-0}; ELAPSED=${3:-0}
	NSESS=${4:-0}; NBOOTS=${5:-0}
}

# finalize - close the session, checkpoint, evaluate every session and write
# verdict.json plus summary.txt. Runs once, whether reached normally or through
# the EXIT trap after a signal.
finalize() {
	[ "${FINALIZED:-0}" -eq 0 ] || return 0
	FINALIZED=1
	close_session || true
	[ -n "${OUT:-}" ] && [ -d "$OUT" ] || return 0
	[ -n "${SAMPLES:-}" ] && [ -f "$SAMPLES" ] || return 0
	read_stats
	if [ "$OBSERVED" -ge "$BUDGET" ]; then
		COMPLETE=1
	else
		COMPLETE=0
	fi
	write_state || true
	crit=${TMPD:-$OUT}/criteria.txt
	evaluate "$SAMPLES" "$COMPLETE" >"$crit" 2>/dev/null || true
	bad=$(awk -F'\t' '$2 + 0 != 1 { n++ } END { print n + 0 }' "$crit")
	unknowns=$(awk -F'\t' 'NF >= 4 && $4 == "unknown" { n++ } END { print n + 0 }' "$ENDS")
	# An unknown end means the evidence stopped without a marker and without a
	# clean shutdown, so no positive conclusion is possible: it forces
	# INCOMPLETE and is masked only by --accept-unknown-end.
	if [ "$unknowns" -gt 0 ] && [ "${ACCEPT_UNKNOWN:-0}" -eq 0 ]; then
		VERDICT=INCOMPLETE
	elif [ "$bad" -eq 0 ]; then
		VERDICT=PASS
	else
		VERDICT=FAIL
	fi
	finished=$(awk -F'\t' 'NR > 1 { t = $2 } END { print t }' "$SAMPLES")
	[ -n "${finished:-}" ] || finished=
	nsamples=$(awk 'END { print (NR > 1 ? NR - 1 : 0) }' "$SAMPLES")
	failedlist=$(awk -F'\t' '$2 + 0 != 1 { printf "%s ", $1 }' "$crit")
	vf=$OUT/verdict.json
	{
		printf '{\n'
		printf '  "helper": "%s",\n' "$PROG"
		printf '  "schema": 1,\n'
		printf '  "verdict": "%s",\n' "$VERDICT"
		printf '  "complete": %d,\n' "$COMPLETE"
		printf '  "started_utc": %s,\n' "$(json_str "${CREATED:-}")"
		printf '  "finished_utc": %s,\n' "$(json_str "${finished:-}")"
		printf '  "duration_requested_s": %d,\n' "$BUDGET"
		printf '  "budget_seconds": %d,\n' "$BUDGET"
		printf '  "observed_seconds": %d,\n' "$OBSERVED"
		printf '  "elapsed_seconds": %d,\n' "$ELAPSED"
		printf '  "max_block_seconds": %d,\n' "$MAXBLOCK"
		printf '  "session_count": %d,\n' "$NSESS"
		printf '  "boot_count": %d,\n' "$NBOOTS"
		printf '  "interval_s": %d,\n' "$INTERVAL"
		printf '  "samples": %d,\n' "$nsamples"
		printf '  "samples_expected": %d,\n' "$EXPECTED"
		printf '  "samples_file": %s,\n' "$(json_str "$SAMPLES")"
		printf '  "log_wraps": %d,\n' "$WRAPS"
		printf '  "criteria": {\n'
		awk -F'\t' -v total="$(wc -l <"$crit")" '
		{
			detail = $0
			sub(/^[^\t]*\t[^\t]*\t/, "", detail)
			gsub(/\\/, "\\\\", detail)
			gsub(/"/, "\\\"", detail)
			printf "    \"%s\": {\"ok\": %d, \"detail\": \"%s\"}%s\n", $1, $2 + 0, detail, (NR < total ? "," : "")
		}' "$crit"
		printf '  },\n'
		printf '  "failed_criteria": ['
		awk -F'\t' '$2 + 0 != 1 { printf "%s\"%s\"", (n++ ? ", " : ""), $1 }' "$crit"
		printf '],\n'
		printf '  "limitations": [\n'
		printf '    "the longest continuous block actually observed was %d s (max_block_seconds)",\n' "$MAXBLOCK"
		printf '    "the run spans %d session(s) across %d boot(s)",\n' "$NSESS" "$NBOOTS"
		printf '    "powered-off intervals between sessions have no evidence at all: nothing was sampled while the host was off",\n'
		printf '    "degradation that develops across reboots cannot be excluded by this verdict"\n'
		printf '  ]\n'
		printf '}\n'
	} >"$vf.tmp" && mv -f "$vf.tmp" "$vf"
	{
		echo "$PROG: $VERDICT"
		echo "budget ....... ${BUDGET}s, observed ${OBSERVED}s, elapsed ${ELAPSED}s, max block ${MAXBLOCK}s"
		echo "sessions ..... ${NSESS} session(s) across ${NBOOTS} boot(s)"
		echo "samples ...... ${nsamples} (expected about ${EXPECTED}), log wraps ${WRAPS}"
		echo "criteria ..... failed: ${failedlist:-none}"
		echo "limitations .."
		echo "  - the longest continuous block actually observed was ${MAXBLOCK}s"
		echo "  - the run spans ${NSESS} session(s) across ${NBOOTS} boot(s)"
		echo "  - powered-off intervals between sessions have no evidence at all"
		echo "  - degradation that develops across reboots cannot be excluded"
	} >"$OUT/summary.txt"
	printf '%s: verdict %s (observed %ss of %ss budget, %s session(s) across %s boot(s))\n' \
		"$PROG" "$VERDICT" "$OBSERVED" "$BUDGET" "$NSESS" "$NBOOTS"
}
write_header() {
	printf '#sample\tts\tepoch\tpresent\tpanel_cell\tvram_used\tvram_total\tvram_total_meminfo\trefcnt\tversion\tmodule_size\tmem_avail_kb\tvblank\tpanel_line\tcrc\tb8_mode_attempts\tb8_mode_failures\tb8_mode_retries\tb8_stage_failures\tb8_i2c_write_timeouts\tb8_i2c_recoveries\tb8_ready_expired\tb8_ddc_grant_timeouts\tb8_edid_reads\tb8_edid_failures\tb8_epoch_s\tgates\tdmesg_lines\tdmesg_faults\tsession_id\tboot_id\n'
}

cleanup() {
	rc=$?
	finalize "${COMPLETE:-0}" || true
	if [ -n "${TMPD:-}" ] && [ -d "$TMPD" ]; then
		rm -rf "$TMPD"
	fi
	return "$rc"
}

parse_run_opts() {
	while [ "$#" -gt 0 ]; do
		case $1 in
		--duration)
			[ "$#" -ge 2 ] || usage
			DURATION=$2
			shift 2
			;;
		--interval)
			[ "$#" -ge 2 ] || usage
			INTERVAL=$2
			shift 2
			;;
		--state | --outdir)
			[ "$#" -ge 2 ] || usage
			OUT=$2
			shift 2
			;;
		--resume)
			RESUME=1
			shift
			;;
		--accept-unknown-end)
			ACCEPT_UNKNOWN=1
			shift
			;;
		--gates)
			[ "$#" -ge 2 ] || usage
			GATES=$2
			shift 2
			;;
		--mem-floor)
			[ "$#" -ge 2 ] || usage
			MEM_FLOOR=$2
			shift 2
			;;
		--root)
			[ "$#" -ge 2 ] || usage
			ROOT=$2
			shift 2
			;;
		*) usage ;;
		esac
	done
	isnum "$DURATION" || usage
	isnum "$INTERVAL" || usage
	isnum "$MEM_FLOOR" || usage
	[ "$DURATION" -ge 1 ] && [ "$DURATION" -le 172800 ] || usage
	[ "$INTERVAL" -ge 1 ] && [ "$INTERVAL" -le 3600 ] || usage
	[ "$MEM_FLOOR" -ge 1024 ] || usage
	return 0
}

# status_progress DIR - the progress block for a state directory whose run has
# not written verdict.json yet, so `status` is usable between chunks. It reads
# state.json and the tail of samples.tsv only; both are safe to read while a
# chunk appends (state.json is renamed into place, samples.tsv is append-only).
status_progress() {
	dir=$1
	st=$dir/state.json
	printf 'schema .............. %s\n' "$(json_num "$st" schema)"
	printf 'budget_seconds ...... %s\n' "$(json_num "$st" budget_seconds)"
	printf 'observed_seconds .... %s\n' "$(json_num "$st" observed_seconds)"
	printf 'elapsed_seconds ..... %s\n' "$(json_num "$st" elapsed_seconds)"
	printf 'max_block_seconds ... %s\n' "$(json_num "$st" max_block_seconds)"
	awk '
	/"id": .*"boot_id":/ {
		line = $0
		id = line; sub(/.*"id": /, "", id); sub(/,.*/, "", id)
		boot = line; sub(/.*"boot_id": "/, "", boot); sub(/".*/, "", boot)
		start = line; sub(/.*"start": "/, "", start); sub(/".*/, "", start)
		end = line; sub(/.*"end": /, "", end); sub(/,.*/, "", end)
		why = line; sub(/.*"end_reason": /, "", why); sub(/,.*/, "", why)
		gsub(/"/, "", end)
		gsub(/"/, "", why)
		n++
		shown[n] = sprintf("  session %s: boot %s, start %s, end %s, end_reason %s", id, boot, start, end, why)
		if (end == "null") openid = id
	}
	END {
		printf "sessions ............ %d\n", n + 0
		for (i = 1; i <= n; i++) print shown[i]
		printf "open session ........ %s\n", (openid == "" ? "no" : "yes, session " openid " has end null")
	}' "$st" 2>/dev/null || true
	gaps=$(grep -c -F '"reason": "between-sessions"' "$st" 2>/dev/null) || gaps=0
	printf 'gaps ................ %s\n' "${gaps:-0}"
	last=$(tail -n 1 "$dir/samples.tsv" 2>/dev/null | cut -f 1) || last=
	case ${last:-} in
	'' | '#'*) last=none ;;
	esac
	printf 'latest sample ....... %s\n' "$last"
}

status_cmd() {
	dir=${1:-}
	[ -n "$dir" ] || usage
	if [ -r "$dir/verdict.json" ]; then
		line=$(grep -F '"verdict":' "$dir/verdict.json" 2>/dev/null | head -n 1) ||
			line=
		[ -n "$line" ] || line='  "verdict": "unknown"'
		printf '%s\n' "$line" | sed 's/^[[:space:]]*//'
		if [ -r "$dir/summary.txt" ]; then
			sed 's/^/  /' "$dir/summary.txt"
		fi
		case $line in
		*'"PASS"'*) exit 0 ;;
		*) exit 1 ;;
		esac
	fi
	if [ -r "$dir/state.json" ]; then
		status_progress "$dir"
		printf 'in progress\n'
		exit 0
	fi
	echo "$PROG: $dir holds neither state.json nor verdict.json; pass the state directory of a soak run, not a guess" >&2
	exit 2
}

note_stop_cmd() {
	dir=${1:-}
	[ -n "$dir" ] || usage
	[ -d "$dir" ] || die_env "$dir is not a state directory"
	ep=$(date +%s)
	printf '%s\n' "$ep" >"$dir/planned-stop.tmp" &&
		mv -f "$dir/planned-stop.tmp" "$dir/planned-stop"
	printf '%s: wrote planned-stop marker into %s\n' "$PROG" "$dir"
	exit 0
}

run_cmd() {
	parse_run_opts "$@"

	if [ -n "$ROOT" ]; then
		[ -d "$ROOT" ] || die_env "fixture root $ROOT does not exist"
		SYS=$ROOT/sys
		PROC=$ROOT/proc
		if [ -x "$ROOT/sm750-regs" ]; then
			REGS=$ROOT/sm750-regs
		else
			REGS=
		fi
		if [ -x "$ROOT/sm750-crc" ]; then
			CRC=$ROOT/sm750-crc
		else
			CRC=
		fi
	fi
	DEV=$SYS/bus/pci/devices/$BDF
	MOD=$SYS/module/sm750hdmidrm

	if [ -n "$OUT" ]; then
		case $OUT in
		/*) ;;
		*) die_env "--state must be an absolute path" ;;
		esac
		# Outside a fixture run the only writable place is the approved
		# scratch root; a soak must not write into the project tree.
		if [ -z "$ROOT" ]; then
			case $OUT in
			"$SOAK_BASE"/*) ;;
			*) die_env "--outdir must be under $SOAK_BASE (got $OUT)" ;;
			esac
		fi
	else
		OUT=$SOAK_BASE/soak/$(date -u +%Y%m%dT%H%M%SZ)
	fi

	if [ "$RESUME" -eq 1 ]; then
		[ -d "$OUT" ] || die_env "--resume: $OUT is not a state directory"
		[ -f "$OUT/state.json" ] ||
			die_env "--resume: $OUT/state.json is missing"
	else
		if [ -e "$OUT" ]; then
			if [ -n "$(ls -A "$OUT" 2>/dev/null)" ]; then
				printf '%s: %s is not empty; pass --resume to continue it, or use a fresh --state directory\n' "$PROG" "$OUT" >&2
				exit 2
			fi
		else
			[ ! -e "$OUT" ] || die_env "$OUT appeared during setup"
			mkdir -p "$(dirname "$OUT")" ||
				die_env "cannot create $(dirname "$OUT")"
			mkdir "$OUT" || die_env "cannot create $OUT"
		fi
	fi

	[ -d "$DEV" ] ||
		die_env "$DEV is absent; the SM750 is not bound to a PCI device"
	[ -r "$MOD/refcnt" ] ||
		die_env "$MOD/refcnt is absent; sm750hdmidrm is not loaded"

	init_log_source
	TMPD=$(mktemp -d "${TMPDIR}/sm750-soak.XXXXXX")
	SAMPLES=$OUT/samples.tsv
	ENDS=$OUT/session-ends.tsv
	TAB=$(printf '\t')

	if [ "$RESUME" -eq 1 ]; then
		# Append-only: an existing sample file is reused exactly as it is.
		[ -s "$SAMPLES" ] || write_header >"$SAMPLES"
	else
		write_header >"$SAMPLES"
	fi
	[ -e "$ENDS" ] || : >"$ENDS"

	BOOT_ID=$(read_file "$PROC/sys/kernel/random/boot_id")
	if [ -z "${BOOT_ID:-}" ] || [ "$BOOT_ID" = "-" ]; then
		BOOT_ID=unknown-boot
	fi

	if [ "$RESUME" -eq 1 ]; then
		CREATED=$(sed -n 's/.*"created": "\([^"]*\)".*/\1/p' \
			"$OUT/state.json" | head -n 1)
		[ -n "$CREATED" ] || CREATED=unknown
		BUDGET=$(sed -n 's/.*"budget_seconds": \([0-9][0-9]*\).*/\1/p' \
			"$OUT/state.json" | head -n 1)
		isnum "$BUDGET" || BUDGET=$DURATION
	else
		CREATED=$(date -u +%Y-%m-%dT%H:%M:%SZ)
		BUDGET=$DURATION
	fi
	isnum "$BUDGET" || BUDGET=$DURATION
	EXPECTED=$(((BUDGET + INTERVAL - 1) / INTERVAL + 1))

	# A session the previous boot left open has samples but no end record.
	# Close it now: planned if the marker names a time at or after its first
	# sample, otherwise unknown, which the verdict cannot turn into PASS.
	if [ "$RESUME" -eq 1 ]; then
		maxs=$(awk -F'\t' 'NR > 1 && $30 ~ /^[0-9]+$/ {
			if ($30 + 0 > m) m = $30 + 0
		} END { print m + 0 }' "$SAMPLES")
		closed=$(awk -F'\t' '$1 ~ /^[0-9]+$/ {
			if ($1 + 0 > m) m = $1 + 0
		} END { print m + 0 }' "$ENDS")
		if [ "$maxs" -gt 0 ] && [ "$maxs" -gt "$closed" ]; then
			open=1
			awk -F'\t' -v s="$maxs" '$1 + 0 == s { f = 1 } END { exit !f }' \
				"$ENDS" && open=0
			if [ "$open" -eq 1 ]; then
				reason=unknown
				if [ -f "$OUT/planned-stop" ]; then
					mstop=$(tr -d '[:space:]' <"$OUT/planned-stop" \
						2>/dev/null) || mstop=
					sstart=$(awk -F'\t' -v s="$maxs" \
						'NR > 1 && $30 + 0 == s { print $3; exit }' \
						"$SAMPLES")
					if isnum "$mstop" &&
						[ "$mstop" -ge "${sstart:-0}" ]; then
						reason=planned
					fi
				fi
				endep=$(date +%s)
				endiso=$(date -u +%Y-%m-%dT%H:%M:%SZ)
				printf '%s\t%s\t%s\t%s\n' "$maxs" "$endep" \
					"$endiso" "$reason" >>"$ENDS"
				rm -f "$OUT/planned-stop"
			fi
		fi
		SESSION_ID=$((maxs + 1))
	else
		SESSION_ID=1
	fi

	SESSION_ACTIVE=0
	SESSION_CLOSED=0
	END_REASON=
	COMPLETE=0
	trap 'cleanup' EXIT
	trap 'END_REASON=clean; exit 130' INT
	trap 'END_REASON=clean; exit 143' TERM
	trap 'END_REASON=clean; exit 129' HUP

	printf '%s: sampling every %s s, budget %s s, state %s, session %s, boot %s\n' \
		"$PROG" "$INTERVAL" "$BUDGET" "$OUT" "$SESSION_ID" "$BOOT_ID"
	printf '%s: read-only; no card node is opened and no VT is touched\n' \
		"$PROG"

	# Baseline the kernel-log counters before the first sample, so a fault
	# that was already in the buffer cannot be counted as new. Only the
	# current boot's slice is read.
	LOGLINES_PREV=$(log_lines)
	FAULTS_PREV=$(hard_faults)
	isnum "$LOGLINES_PREV" || LOGLINES_PREV=0
	isnum "$FAULTS_PREV" || FAULTS_PREV=0

	# A first checkpoint before the first sample, so a power cut in the first
	# interval still leaves a readable state file.
	write_state || true

	obs_before=$(awk -F'\t' 'NR > 1 {
		id = $30 + 0
		if (!(id in f)) f[id] = $3
		l[id] = $3
	} END {
		o = 0
		for (k in f) { s = l[k] - f[k]; if (s > 0) o += s }
		printf "%d", o + 0
	}' "$SAMPLES")
	isnum "$obs_before" || obs_before=0
	remaining=$((BUDGET - obs_before))
	[ "$remaining" -ge 0 ] || remaining=0

	if [ "$remaining" -le 0 ]; then
		finalize
		[ "$VERDICT" = PASS ] && exit 0 || exit 1
	fi

	SESSION_ACTIVE=1
	start=$(date +%s)
	n=0
	while :; do
		if [ -f "$OUT/planned-stop" ]; then
			END_REASON=planned
			rm -f "$OUT/planned-stop"
			break
		fi
		sample_once "$n"
		if [ "$n" -eq 0 ]; then
			# Anchor the budget to the first sample's own timestamp, not to the
			# wall second just before it, so a second boundary between them
			# cannot cost the session one second of observed span.
			start=$(awk -F'\t' 'END { print $3 }' "$SAMPLES")
			isnum "$start" || start=$(date +%s)
		fi
		n=$((n + 1))
		write_state || true
		# Break on the sample's own epoch, not on the wall clock: sample_once
		# can take most of a second, so wall time reaches the budget while the
		# last recorded sample is still one second short.
		last_ep=$(awk -F'\t' 'END { print $3 }' "$SAMPLES")
		isnum "$last_ep" || last_ep=$(date +%s)
		if [ "$((last_ep - start))" -ge "$remaining" ]; then
			END_REASON=clean
			break
		fi
		next=$((start + n * INTERVAL))
		target=$((start + remaining))
		# Sample the final budget boundary even when the interval overshoots it.
		[ "$next" -le "$target" ] || next=$target
		now=$(date +%s)
		if [ "$next" -gt "$now" ]; then
			sleep "$((next - now))"
		fi
	done
	finalize
	[ "$VERDICT" = PASS ] && exit 0 || exit 1
}

[ "$#" -ge 1 ] || usage
cmd=$1
shift
case $cmd in
run)
	run_cmd "$@"
	;;
status)
	[ "$#" -le 1 ] || usage
	status_cmd "${1:-}"
	;;
note-stop)
	[ "$#" -le 1 ] || usage
	note_stop_cmd "${1:-}"
	;;
*)
	usage
	;;
esac
#!/bin/bash
# ac4-measure.sh - one AC4 window with a correct dmesg cursor, a bounded
# window and a self-check on the result.
#
# Purpose: capture the staging-bench and cursor-write dmesg lines emitted while
# the owner moves the pointer, decide AC4 with tools/staging-results.py window
# mode, and restore the saved staging_timing and cursor_debug on every exit
# path. The cursor-write trace exists only while cursor_debug=Y, so the capture
# forces it on and puts the saved value back afterwards.
#
# Usage:   sudo tools/ac4-measure.sh
#          DRYRUN=1 tools/ac4-measure.sh
# Env:     DRYRUN=1    print the plan, touch nothing, exit 0.
#          OUT=path    output dir; only used if it is absent or owner-owned.
#          OUTBASE=dir parent for the timestamped fallback dir.
#          FAKE_DMESG=cmd  test hook, synthetic proofs only. Interface:
#                      `$FAKE_DMESG 0 POLL poll` prints dmesg text,
#                      `$FAKE_DMESG 1 POLL start|end` prints the clock,
#                      `$FAKE_DMESG 2 POLL POLL` advances the fake clock.
#                      Honoured ONLY when FAKE_DMESG is set AND the invoking
#                      uid is not 0, so a sudo run cannot take it and an
#                      unset variable leaves the real dmesg path untouched.
#          CAPTURE_SECS=65  loop length; the instruction window is this minus 5.
#          POLL_SLEEP=1     seconds between polls (integer).
# Needs:   root for the module parameter through the allowlisted
#          `sudo -n /usr/local/sbin/sm750-param` helper (set then restore) and
#          for dmesg; python3; tools/staging-results.py beside this script.
#          Both staging_timing and cursor_debug are written, so both parameters
#          must be settable; the capture sees no cursor-write line unless
#          cursor_debug is Y.
# Provenance: recovered 2026-12-06 from the scratch helper
#   /mega/tmp/sm750/ac4-r2-audit/ac4-measure-fixed.sh
#   sha256 046d5bd97d9873d87fff7c6e82a4f1f7294e68ae23b7ea7653db263fdaeb83a8,
#   276 lines. The paths (script root), the git_head read and this header
#   differ from that copy. Since commit 4883a91 the capture and restore logic
#   differs too, deliberately: the saved cursor_debug is read at :145-146, the
#   restore puts it back at :154-155, the capture forces it and refuses to open
#   the window unless it reads Y at :172-177, and run-meta.txt carries
#   cursor_debug_before at :188 and cursor_debug_after at :159. That copy is
#   therefore no longer byte-identical to this script outside the paths and the
#   git_head read; it remains the source the rest of the logic came from.
#
# git_head: the owner runs this as root under sudo while the tree is owned by
# coder (uid 1005), so `git -C "$REPO" rev-parse HEAD` refuses with
# "fatal: detected dubious ownership in repository" and the metadata recorded
# git_head=unknown. The commit is therefore read from the repository files:
# .git/HEAD names the ref and .git/<ref> holds the sha (a detached .git/HEAD
# holds the 40-hex sha itself). That read is independent of the caller's
# ownership, so it needs no safe.directory entry, no sudoers change and no
# root gitconfig edit. Residual risk: a ref that exists only in .git/packed-refs
# has no loose file, so the field falls back to `git rev-parse` and then to
# unknown; refs/heads/main is a loose file on this host.
set -euo pipefail
export LC_ALL=C LANG=C

SELF_ROOT=$(CDPATH= cd -- "$(dirname -- "$0")/.." && pwd)
OUTBASE=/mega/tmp/sm750
PARAM=/usr/local/sbin/sm750-param
REPO=$SELF_ROOT
PARSER=$SELF_ROOT/tools/staging-results.py
CAPTURE_SECS=${CAPTURE_SECS:-65}
# Poll pacing: advance_secs sleeps POLL_SLEEP seconds between polls (integer;
# default 1 = ~1 Hz over the capture). The deadline stays in kernel-clock
# seconds, so the capture still spans CAPTURE_SECS of kernel time.
POLL_SLEEP=${POLL_SLEEP:-1}
MARGIN=1.0

# Resolve the commit without git's ownership check (see the header note).
resolve_head() {
  local h
  h=$(sed -n 's/^ref: //p' "$REPO/.git/HEAD" 2>/dev/null || true)
  if [ -n "$h" ]; then
    cat "$REPO/.git/$h" 2>/dev/null \
      || git -C "$REPO" rev-parse HEAD 2>/dev/null \
      || echo unknown
  else
    sed -n 's/^\([0-9a-f]\{40\}\).*/\1/p' "$REPO/.git/HEAD" 2>/dev/null \
      || git -C "$REPO" rev-parse HEAD 2>/dev/null \
      || echo unknown
  fi
}

# --- H1: output directory ---------------------------------------------------
want_out=${OUT:-$OUTBASE/ac4-r2-fixed}
OUT=$want_out
OUT_WHY=kept
if [ -e "$OUT" ]; then
  if [ "$(stat -c %u "$OUT")" != "$(id -u)" ]; then
    OUT=$OUTBASE/ac4-r2-fixed-$(date -u +%Y%m%dT%H%M%SZ)
    OUT_WHY="fallback: $want_out is not owned by uid $(id -u)"
  fi
fi
DMESG_RAW=$OUT/capture.dmesg.raw
DMESG_FILE=$OUT/capture.dmesg
META=$OUT/run-meta.txt
RESULT=$OUT/AC4-RESULT.txt

# --- fake clock / fake dmesg hooks (test only, never as root) --------------
fake_ok=0
[ -n "${FAKE_DMESG:-}" ] && [ "$(id -u)" != 0 ] && fake_ok=1

# One kernel-clock read. Real runs: /proc/uptime field 1 (CLOCK_BOOTTIME, the
# clock dmesg prints). Test runs: the FAKE_DMESG clock, which is a pure
# function of the poll number, so the harness can model time without sleeping.
clock_now() {
  if [ "$fake_ok" = 1 ]; then
    "$FAKE_DMESG" 1 "$1" "${2:-poll}"
  else
    cut -d' ' -f1 /proc/uptime
  fi
}
advance_secs() {
  if [ "$fake_ok" = 1 ]; then "$FAKE_DMESG" 2 1 1 >/dev/null; else sleep "$POLL_SLEEP"; fi
}

if [ "${DRYRUN:-0}" = 1 ]; then
  cat <<EOF
DRYRUN: planned steps, no parameter write and no capture window.
  1. out dir: $OUT ($OUT_WHY); mkdir -p, chmod 0755, files chmod a+r
  2. save: sudo -n $PARAM get staging_timing and cursor_debug
  3. trap EXIT: restore both saved values on every path
  4. set: sudo -n $PARAM set staging_timing Y and cursor_debug Y, then require
     cursor_debug to read Y before the window opens (no Y, no cursor lines)
  5. window bounds: clock_now() before/after the loop (${CAPTURE_SECS} s),
     minus/plus ${MARGIN} s margin -> window_lo, window_hi
  6. capture ${CAPTURE_SECS} s of new dmesg lines at ~1 Hz with a monotonic
     cursor that is never reset -> $DMESG_RAW
  7. keep lines inside [window_lo, window_hi], one per kernel timestamp
     (sort -n | awk '!seen[\$1]++'), count dropped -> $DMESG_FILE
  8. self-check (H4): out-of-window kept lines, raw/kept ratio, unique
     timestamp fraction; fail exit 4 WINDOW-SELFCHECK
  9. write $META (utc start/end, uname -r, module version, git HEAD,
     staging_timing and cursor_debug before/after, window_lo/hi, counts)
 10. python3 $PARSER --window $DMESG_FILE | tee $RESULT
 11. print final line "RESULT: PASS|FAIL <token> out=$OUT" (exit 0 vs 1/2/3/4)
EOF
  exit 0
fi

mkdir -p "$OUT"
chmod 0755 "$OUT"

SAVED=$(sudo -n "$PARAM" get staging_timing)
[ -n "$SAVED" ] || { echo "ERROR: empty staging_timing from $PARAM" >&2; exit 1; }
SAVED_CURSOR=$(sudo -n "$PARAM" get cursor_debug)
[ -n "$SAVED_CURSOR" ] || { echo "ERROR: empty cursor_debug from $PARAM" >&2; exit 1; }

AFTER=unknown
CURSOR_AFTER=unknown
restore() {
  rc=$?
  sudo -n "$PARAM" set staging_timing "$SAVED" \
    || echo "WARN: staging_timing restore failed; value is still Y" >&2
  sudo -n "$PARAM" set cursor_debug "$SAVED_CURSOR" \
    || echo "WARN: cursor_debug restore failed; value is still Y" >&2
  AFTER=$(sudo -n "$PARAM" get staging_timing || true)
  CURSOR_AFTER=$(sudo -n "$PARAM" get cursor_debug || true)
  if [ -f "$META" ]; then
    printf 'staging_timing_after=%s\ncursor_debug_after=%s\nexit_code=%s\n' "${AFTER:-unknown}" "${CURSOR_AFTER:-unknown}" "$rc" >> "$META"
    chmod a+r "$META" 2>/dev/null || true
  fi
  exit "$rc"
}
trap restore EXIT
# A signal must restore too: EXIT alone is not run for SIGTERM/SIGINT/SIGHUP
# in bash, so each one re-raises into the exit path with its own status.
trap 'exit 130' INT
trap 'exit 143' TERM
trap 'exit 129' HUP

sudo -n "$PARAM" set staging_timing Y
sudo -n "$PARAM" set cursor_debug Y
CURSOR_NOW=$(sudo -n "$PARAM" get cursor_debug || true)
[ "$CURSOR_NOW" = Y ] || {
  echo "ERROR: cursor_debug reads '${CURSOR_NOW:-unknown}', not Y; the cursor-write trace is off and the capture needs cursor_debug=Y" >&2
  exit 1
}

UTC_START=$(date -u +%Y-%m-%dT%H:%M:%SZ)
MODVER=$(cat /sys/module/sm750hdmidrm/version 2>/dev/null || echo unknown)
GITHEAD=$(resolve_head)
{
  printf 'utc_start=%s\n' "$UTC_START"
  printf 'uname_r=%s\n' "$(uname -r)"
  printf 'module_version=%s\n' "$MODVER"
  printf 'git_head=%s\n' "$GITHEAD"
  printf 'staging_timing_before=%s\n' "$SAVED"
  printf 'cursor_debug_before=%s\n' "$SAVED_CURSOR"
  printf 'out_dir=%s\nout_dir_reason=%s\n' "$OUT" "$OUT_WHY"
} > "$META"

: > "$DMESG_RAW"

# --- H3: window start boundary ---------------------------------------------
poll=0
LO_READ=$(clock_now 0 start)
WIN_LO=$(awk -v t="$LO_READ" -v m="$MARGIN" 'BEGIN{printf "%.6f", t - m}')
printf 'window_lo=%s\nwindow_lo_clock_read=%s\n' "$WIN_LO" "$LO_READ" >> "$META"

INSTRUCTION="INSTRUCTION: move the pointer continuously for $((CAPTURE_SECS - 5)) seconds; capture runs for ${CAPTURE_SECS} s now. out=$OUT"
echo "$INSTRUCTION"

last_ts=$WIN_LO
deadline=$CAPTURE_SECS
# Snapshot naming: each poll writes its own file and the loop appends it to the
# raw file, so an empty poll cannot leave a stale snapshot behind and no awk
# process ever appends to a file the shell reopens later.
while [ "$poll" -lt "$deadline" ]; do
  snap=$OUT/.snap.$$
  if [ "$fake_ok" = 1 ]; then
    "$FAKE_DMESG" 0 "$poll" poll
  else
    dmesg
  fi | awk -v lt="$last_ts" '
    /^\[[ ]*[0-9]+\.[0-9]+\]/ {
      s = $0
      sub(/^\[[ ]*/, "", s)
      sub(/\].*/, "", s)
      v = s + 0
      if (v > lt) {
        print
        if (v > max) max = v
        seen = 1
      }
    }
    END { if (seen) printf "%.6f\n", max + 0 }
  ' > "$snap"
  if [ -s "$snap" ]; then
    new_ts=$(tail -n 1 "$snap")
    # Every line but the last is a captured line; the last is the new cursor.
    head -n -1 "$snap" >> "$DMESG_RAW"
    case "$new_ts" in
      ''|*[!0-9.]*) : ;;
      *) last_ts="$new_ts" ;;
    esac
  fi
  rm -f "$snap"
  poll=$((poll + 1))
  [ "$poll" -lt "$deadline" ] && advance_secs
done

UTC_END=$(date -u +%Y-%m-%dT%H:%M:%SZ)

# --- H3: window end boundary ------------------------------------------------
HI_READ=$(clock_now "$poll" end)
WIN_HI=$(awk -v t="$HI_READ" -v m="$MARGIN" 'BEGIN{printf "%.6f", t + m}')
printf 'utc_end=%s\nwindow_hi=%s\nwindow_hi_clock_read=%s\n' \
  "$UTC_END" "$WIN_HI" "$HI_READ" >> "$META"

# --- H2/H3: filter to the window, then one line per kernel timestamp. Dedupe
# is by timestamp, not by line: kernel timestamps are microsecond-unique, so
# `sort -u` would keep every re-appended copy of a distinct line. DROPPED is
# occurrences removed by that dedupe; OUT_WIN is occurrences removed for
# falling outside [window_lo, window_hi].
RAW_N=$(wc -l < "$DMESG_RAW")
INWIN_N=$(awk -v lo="$WIN_LO" -v hi="$WIN_HI" '
  match($0,/^\[[ ]*([0-9]+\.[0-9]+)\]/,a) {
    t = a[1] + 0
    if (t >= lo && t <= hi) n++
  }
  END { print n + 0 }' "$DMESG_RAW")
awk -v lo="$WIN_LO" -v hi="$WIN_HI" '
  match($0,/^\[[ ]*([0-9]+\.[0-9]+)\]/,a) {
    t = a[1] + 0
    if (t >= lo && t <= hi) printf "%.6f\t%s\n", t, $0
  }
' "$DMESG_RAW" | sort -n -k1,1 | awk -F'\t' '!seen[$1]++ {print $2}' > "$DMESG_FILE"
KEPT_N=$(wc -l < "$DMESG_FILE")
UNIQ_TS=$(awk 'match($0,/^\[[ ]*([0-9]+\.[0-9]+)\]/,a){print a[1]}' "$DMESG_FILE" \
  | sort -u | wc -l)
DROPPED=$((INWIN_N - KEPT_N))
OUT_WIN=$((RAW_N - INWIN_N))
echo "raw dmesg lines: $RAW_N; in-window occurrences: $INWIN_N; kept (one per kernel timestamp): $KEPT_N; dropped by timestamp dedupe: $DROPPED; dropped outside window: $OUT_WIN"
printf 'raw_lines=%s\nin_window_occurrences=%s\nkept_lines=%s\ndropped_occurrences=%s\ndropped_outside_window=%s\nunique_timestamps=%s\n' \
  "$RAW_N" "$INWIN_N" "$KEPT_N" "$DROPPED" "$OUT_WIN" "$UNIQ_TS" >> "$META"

# --- H4: self-check ---------------------------------------------------------
OOW=$(awk -v lo="$WIN_LO" -v hi="$WIN_HI" '
  match($0,/^\[[ ]*([0-9]+\.[0-9]+)\]/,a) { t = a[1] + 0; if (t < lo || t > hi) n++ }
  END { print n + 0 }' "$DMESG_FILE")
RATIO=$(awk -v r="$RAW_N" -v k="$KEPT_N" 'BEGIN { if (k == 0) print "inf"; else printf "%.3f", r / k }')
UNIQ_FRAC=$(awk -v u="$UNIQ_TS" -v k="$KEPT_N" 'BEGIN { if (k == 0) print "1.000"; else printf "%.3f", u / k }')
# The self-check block is self-contained in the log: window bounds, the two
# clock reads they were derived from, the three figures, the thresholds they
# were compared against and an explicit verdict in both directions.
echo "SELFCHECK: window=[$WIN_LO, $WIN_HI] clock_start=$LO_READ clock_end=$HI_READ out_of_window_kept=$OOW raw_over_kept=$RATIO unique_timestamp_fraction=$UNIQ_FRAC"
printf 'selfcheck_out_of_window=%s\nselfcheck_raw_over_kept=%s\nselfcheck_unique_fraction=%s\n' \
  "$OOW" "$RATIO" "$UNIQ_FRAC" >> "$META"
SELFCHECK_FAIL=""
[ "$OOW" -eq 0 ] || SELFCHECK_FAIL="kept line outside window"
awk -v r="$RAW_N" -v k="$KEPT_N" 'BEGIN { exit !(r > 3 * k) }' \
  && SELFCHECK_FAIL="${SELFCHECK_FAIL:+$SELFCHECK_FAIL; }raw/kept > 3"
awk -v u="$UNIQ_TS" -v k="$KEPT_N" 'BEGIN { exit !(u < 0.9 * k) }' \
  && SELFCHECK_FAIL="${SELFCHECK_FAIL:+$SELFCHECK_FAIL; }unique-timestamp fraction < 0.9"
chmod a+r "$DMESG_RAW" "$DMESG_FILE" "$META"

if [ -n "$SELFCHECK_FAIL" ]; then
  echo "WINDOW-SELFCHECK: FAIL: $SELFCHECK_FAIL" | tee "$RESULT"
  chmod a+r "$RESULT"
  echo "RESULT: FAIL WINDOW-SELFCHECK out=$OUT"
  exit 4
fi
echo "SELFCHECK: PASS thresholds: out_of_window_kept=0 (got $OOW) raw_over_kept<=3.000 (got $RATIO) unique_timestamp_fraction>=0.900 (got $UNIQ_FRAC)"

parse_rc=0
python3 "$PARSER" --window "$DMESG_FILE" 2>&1 | tee "$RESULT" || parse_rc=$?
token=$(grep -o 'WINDOW-[A-Z-]*' "$RESULT" | head -n 1 || true)
[ -n "$token" ] || token=UNKNOWN
chmod a+r "$DMESG_RAW" "$DMESG_FILE" "$RESULT" "$META"

if [ "$parse_rc" -eq 0 ]; then
  echo "RESULT: PASS $token out=$OUT"
else
  echo "RESULT: FAIL $token out=$OUT"
fi
exit "$parse_rc"

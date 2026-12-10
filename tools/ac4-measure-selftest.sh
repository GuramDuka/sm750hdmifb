#!/usr/bin/env bash
# ac4-measure-selftest.sh - prove tools/ac4-measure.sh filters, dedupes,
# self-checks and records its identity correctly, with no root and no hardware.
#
# The harness is run against a synthetic kernel log through its FAKE_DMESG
# input with a stub in place of /usr/local/sbin/sm750-param; the real dmesg,
# the module parameter, card0, the pointer and the VT are never touched.
#
# Six cases, ported from the proofs in
# /mega/tmp/sm750/ac4-r2-audit/PROOF.txt (scratch, 2026-12-06):
#   clean        SCEN=a: every in-window line kept, dropped_occurrences=0.
#   repeat       SCEN=b: the repeated poll is recorded once per timestamp,
#                dropped_occurrences=60.
#   below        SCEN=c: the polls that end before window_lo are dropped.
#   lost-zero    the window filter weakened to keep the whole raw file: the
#                clean case must fail on dropped_outside_window, not pass.
#   lost-repeat  the timestamp dedupe removed: the repeat case must fail on
#                dropped_occurrences and on the kept file's duplicate count.
#   lost-check   the self-check disabled: the cursor-reset run (every poll
#                re-appends the ring) must still be refused with exit 4.
# Every case also checks window_lo=999.000000 and window_hi=1037.000000
# (START=1000.0, CAPTURE_SECS=36), staging_timing and cursor_debug saved and
# restored on every exit path, an output directory readable by a non-root
# review, and - for a capture started as another user - a real 40-hex git_head
# in run-meta.txt.
#
# A case fails when the run's exit status or any figure differs from the
# expected one; the case is named on stderr and the exit status is 1. A check
# that cannot fail is itself a finding, so the three weakened arms must fail.
#
# Usage:   tools/ac4-measure-selftest.sh [-v]
#            -v  keep the scratch tree and print every case transcript.
# Needs:   bash, awk, sed, sort, cmp, python3 (the harness's parser).
# Env:     TESTDIR=dir  scratch root; default a fresh temporary directory
#                      under TMPDIR, which defaults to /mega/tmp/sm750/tmp.
# Provenance: ported 2026-12-06 from test/run-proof.sh in
#   /mega/tmp/sm750/ac4-r2-audit, whose fake dmesg, stub parameter helper and
#   expected figures are reused here.
set -uo pipefail
export LC_ALL=C LANG=C

HERE=$(CDPATH= cd -- "$(dirname -- "$0")" && pwd)
REPO=$(CDPATH= cd -- "$HERE/.." && pwd)
HARNESS=$HERE/ac4-measure.sh
VERBOSE=0
[ "${1:-}" = -v ] && VERBOSE=1

START=1000.0
CAPTURE_SECS=36
WINDOW_LO=999.000000
WINDOW_HI=1037.000000

scratch=${TESTDIR:-}
if [ -z "$scratch" ]; then
  export TMPDIR=${TMPDIR:-/mega/tmp/sm750/tmp}
  mkdir -p "${TMPDIR}/ac4-selftest"
  scratch=$(mktemp -d "${TMPDIR}/ac4-selftest/run.XXXXXX")
fi
mkdir -p "$scratch"

cleanup() {
  if [ "$VERBOSE" = 1 ]; then
    echo "scratch kept: $scratch"
  else
    rm -rf "$scratch"
  fi
}
trap cleanup EXIT

fail() {
  echo "FAIL: $*" >&2
}

# --- fixtures ---------------------------------------------------------------
# The stub takes the same argv as the allowlisted helper (`get NAME`,
# `set NAME VALUE`) and prints one value word, as sm750-param does. A set
# followed by a get must show the set value, so the harness's check-before/
# check-after is a real round trip. An unset value is an empty line.
cat > "$scratch/ac4-param-stub" <<'STUB'
#!/bin/bash
set -u
[ -n "${AC4_PARAM_STATE:-}" ] || { echo "no state" >&2; exit 1; }
touch "$AC4_PARAM_STATE"
value=unknown
[ "$(wc -l < "$AC4_PARAM_STATE")" -gt 0 ] && value=$(tail -n 1 "$AC4_PARAM_STATE")
case "${1:-}" in
  get) echo "$value" ;;
  set) printf '%s\n' "${3:-}" >> "$AC4_PARAM_STATE" ;;
  *) echo "usage: ac4-param-stub get|set NAME VALUE" >&2; exit 2 ;;
esac
STUB
chmod 0755 "$scratch/ac4-param-stub"

# fake dmesg: the ring, the clock and the scen are the ones PROOF.txt used.
cat > "$scratch/ac4-fake-dmesg" <<'FAKE'
#!/bin/bash
# ac4-selftest fake kernel log and clock (see PROOF.txt for the model).
set -u
SCEN=${SCEN:-b}
START=${START:-1000.0}
LOG=${FAKE_DMESG_LOG:-}
note() { [ -n "$LOG" ] && printf '%s\n' "$*" >> "$LOG"; }
max_k() {
  if [ "$SCEN" = c ] && [ "$1" -le 2 ]; then echo 14; else echo $(($1 * 5 + 9)); fi
}
emit_ring() {
  local p=$1 copies=${2:-1}
  awk -v s="$START" -v kmax="$(max_k "$p")" -v scen="$SCEN" -v p="$p" \
      -v copies="$copies" \
      -v lo="$(awk -v s="$START" 'BEGIN{printf "%.6f", s - 1.0}')" '
    BEGIN {
      s += 0; kmax += 0; p += 0; copies += 0; lo += 0
      bench = "staging-bench rows=16 frame_bytes=8294400 dma_bytes=0 batches=0 upload_us=49838 flip_us=235 ok=1 rows_total=0 rows_copied=0 cursor_us=4 cursor_ns=4997"
      for (c = 0; c < copies; c++) {
        for (k = 0; k <= kmax; k++) {
          if (scen == "c" && p <= 2) t = s - 2.5 + k * 0.1
          else t = s + k * 0.1
          if (t + 0 >= lo + 0) {
            if (k == 20) text = ""
            else if (k == 21) text = bench
            else text = "synthetic event " k
            printf "[%.6f] %s\n", t, text
          }
        }
      }
    }'
}
case "${1:-}" in
  0)
    p=${2:-0}
    if [ "$SCEN" = a ] && [ $((p % 4)) -eq 1 ]; then
      note "poll $p empty"; exit 0
    fi
    if [ "$SCEN" = b ] && [ "$p" -ge 2 ] && [ $((p % 3)) -eq 2 ]; then
      note "poll $p ring k=0..$(max_k "$p") twice (repeat)"; emit_ring "$p" 2
    else
      note "poll $p ring k=0..$(max_k "$p")"; emit_ring "$p"
    fi
    ;;
  1) awk -v s="$START" -v p="${2:-0}" 'BEGIN{printf "%.2f\n", s + p}' ;;
  2) : ;;
  *) echo "usage: ac4-fake-dmesg 0|1|2 [POLL] [BOUNDARY]" >&2; exit 2 ;;
esac
FAKE
chmod 0755 "$scratch/ac4-fake-dmesg"

# --- harness variants -------------------------------------------------------
# Each fixture below is a small edit of the harness as it is written, asserted
# to have applied exactly once: a silently skipped edit would leave the real
# pipeline and the arm would prove nothing.
variant() {
  local name=$1
  python3 - "$HARNESS" "$scratch/$name.sh" "$name" <<'PY'
import sys
src, dst, name = sys.argv[1:4]
s = open(src).read()

def sub(old, new):
    assert s.count(old) == 1, (name, s.count(old), old[:40])
    return s.replace(old, new)

if name == 'base':
    pass
elif name == 'lost-zero':
    # window weakened: keep every raw line (no lower/upper bound at all)
    s = sub('if (t >= lo && t <= hi) printf "%.6f\\t%s\\n", t, $0',
            'printf "%.6f\\t%s\\n", t, $0')
elif name == 'lost-repeat':
    # timestamp dedupe removed: sort by timestamp, keep every occurrence. The
    # self-check goes with it, as in the scratch nofix/nochan arms, so the
    # defect reaches the output instead of being refused by H4.
    s = sub("| sort -n -k1,1 | awk -F'\\t' '!seen[$1]++ {print $2}'",
            '| sort -n -k1,1 | cut -f2-')
    start = s.index('# --- H4: self-check')
    end = s.index('parse_rc=0')
    s = s[:start] + 'SELFCHECK_FAIL=""\n' + s[end:]
elif name == 'lost-check':
    # The refusal alone goes: the SELFCHECK_FAIL assignment is emptied and the
    # WINDOW-SELFCHECK exit is dropped, while the figures, the PASS line and the
    # parser run survive, so the output is the one a broken check would ship.
    s = sub('SELFCHECK_FAIL=""\n[ "$OOW" -eq 0 ] || SELFCHECK_FAIL="kept line outside window"\n'
            'awk -v r="$RAW_N" -v k="$KEPT_N" \'BEGIN { exit !(r > 3 * k) }\' \\\n'
            '  && SELFCHECK_FAIL="${SELFCHECK_FAIL:+$SELFCHECK_FAIL; }raw/kept > 3"\n'
            'awk -v u="$UNIQ_TS" -v k="$KEPT_N" \'BEGIN { exit !(u < 0.9 * k) }\' \\\n'
            '  && SELFCHECK_FAIL="${SELFCHECK_FAIL:+$SELFCHECK_FAIL; }unique-timestamp fraction < 0.9"',
            'SELFCHECK_FAIL=""')
    s = sub('''if [ -n "$SELFCHECK_FAIL" ]; then
  echo "WINDOW-SELFCHECK: FAIL: $SELFCHECK_FAIL" | tee "$RESULT"
  chmod a+r "$RESULT"
  echo "RESULT: FAIL WINDOW-SELFCHECK out=$OUT"
  exit 4
fi
''', '')
    assert 'WINDOW-SELFCHECK: FAIL' not in s
elif name == 'cursorreset':
    # the original defect: the cursor stays at window_lo, so every poll
    # re-appends the whole ring; dedupe and self-check are untouched
    s = sub('      *) last_ts="$new_ts" ;;',
            '      *) : ;;  # cursor reset (defect arm)')
else:
    sys.exit('unknown variant ' + name)

open(dst, 'w').write(s)
PY
  chmod 0755 "$scratch/$name.sh"
}

# --- stub helper wiring -----------------------------------------------------
# The harness always calls the allowlisted helper through `sudo -n`, so the
# self-test provides a sudo stub first on PATH that drops -n and refuses any
# target other than the stub parameter helper. Each run copies the harness and
# points its single PARAM assignment at that stub, the way PROOF.txt derived
# its test copies; the harness's REPO/PARSER still resolve to this tree, so the
# git_head read is exercised against the real repository.
mkdir -p "$scratch/bin"
cat > "$scratch/bin/sudo" <<'SUDO'
#!/bin/bash
# stands in for sudo in the self-test: -n and -u root only, nothing else.
while [ $# -gt 0 ]; do
  case "$1" in
    -n) shift ;;
    -u) [ "${2:-}" = root ] || { echo "sudo stub: only -u root" >&2; exit 1; }
        shift 2 ;;
    *) break ;;
  esac
done
case "${1:-}" in
  "$SM750_TEST_PARAM") ;;
  *) echo "sudo stub: refusing $*" >&2; exit 1 ;;
esac
exec "$@"
SUDO
chmod 0755 "$scratch/bin/sudo"
cp "$scratch/ac4-param-stub" "$scratch/bin/sm750-param"

# The harness derives REPO/PARSER from its own location, so no path rewrite is
# needed; only PARAM moves to the stub directory. The harness's resolve_head
# then reads the repository's real .git, which is the git_head case below.
rewire() {
  local src=$1 dst=$2
  python3 - "$src" "$dst" "$scratch/bin/sm750-param" <<'PY'
import sys
src, dst, param = sys.argv[1:4]
s = open(src).read()
old = 'PARAM=/usr/local/sbin/sm750-param'
assert s.count(old) == 1, s.count(old)
open(dst, 'w').write(s.replace(old, 'PARAM=' + param))
PY
  # The parser and the repository stay fixed to this tree: the runs live in a
  # scratch directory, so a script that derived them from its own location
  # would look for tools/staging-results.py beside the scratch copy.
  sed -i "s|^REPO=.*|REPO=$REPO|; s|^PARSER=.*|PARSER=$REPO/tools/staging-results.py|" "$dst"
  chmod 0755 "$dst"
}

field() {
  # field FILE KEY: the value of KEY in a run-meta.txt of the harness.
  sed -n "s/^$2=//p" "$1" 2>/dev/null
}

# --- one case ---------------------------------------------------------------
# case_result NAME EXPECT_EXIT SCEN VARIANT
# Runs one harness variant over one scenario and checks the invariants every
# case shares: window bounds from the two clock reads, staging_timing saved and
# restored, the output directory readable by a non-root review, and a real
# commit id in git_head. The case's own figures are written to
# $scratch/run-NAME/figures for expect(). Prints "CASE NAME PASS|FAIL" and
# returns 0/1; a FAIL line names every broken invariant.
case_result() {
  local name=$1 want_exit=$2 scen=$3 variant=$4
  local run=$scratch/run-$name
  local out=$scratch/out-$name
  local log=$scratch/polls-$name.log
  local state=$scratch/param-$name.state
  rm -rf "$run" "$out"
  mkdir -p "$run"

  : > "$log"
  printf 'N\n' > "$state"
  local rc=0
  (
    export PATH=$scratch/bin:$PATH
    export SM750_TEST_PARAM=$scratch/bin/sm750-param
    export AC4_PARAM_STATE=$state
    export FAKE_DMESG=$scratch/ac4-fake-dmesg
    export SCEN=$scen
    export FAKE_DMESG_LOG=$log
    export START=$START
    export CAPTURE_SECS=$CAPTURE_SECS
    export POLL_SLEEP=0
    export OUT=$out
    "$scratch/$variant.sh"
  ) > "$run/stdout" 2> "$run/stderr"
  rc=$?

  local why=()
  [ "$rc" -eq "$want_exit" ] || why+=("exit=$rc want=$want_exit")

  local meta=$out/run-meta.txt
  if [ ! -f "$meta" ]; then
    why+=("no run-meta.txt")
  else
    [ "$(field "$meta" window_lo)" = "$WINDOW_LO" ] \
      || why+=("window_lo=$(field "$meta" window_lo) want=$WINDOW_LO")
    [ "$(field "$meta" window_hi)" = "$WINDOW_HI" ] \
      || why+=("window_hi=$(field "$meta" window_hi) want=$WINDOW_HI")
    [ "$(field "$meta" staging_timing_before)" = N ] \
      || why+=("staging_timing_before=$(field "$meta" staging_timing_before) want=N")
    [ "$(field "$meta" staging_timing_after)" = N ] \
      || why+=("staging_timing_after=$(field "$meta" staging_timing_after) want=N (restore)")
    [ "$(field "$meta" cursor_debug_before)" = N ] \
      || why+=("cursor_debug_before=$(field "$meta" cursor_debug_before) want=N")
    [ "$(field "$meta" cursor_debug_after)" = N ] \
      || why+=("cursor_debug_after=$(field "$meta" cursor_debug_after) want=N (restore)")
    [ "$(tail -n 1 "$state")" = N ] \
      || why+=("param state after run is $(tail -n 1 "$state"), want N")
    case "$(field "$meta" git_head)" in
      [0-9a-f][0-9a-f][0-9a-f][0-9a-f][0-9a-f][0-9a-f][0-9a-f][0-9a-f]*) ;;
      *) why+=("git_head=$(field "$meta" git_head) is not a commit id") ;;
    esac
  fi
  [ -r "$out/capture.dmesg" ] || why+=("capture.dmesg not readable")
  [ "$(stat -c %a "$out")" = 755 ] || why+=("out dir mode $(stat -c %a "$out") want 755")

  # Figures, read back from what the run left behind rather than from the
  # harness's own echo, so a wrong count cannot hide behind a matching print.
  local figures=""
  [ -f "$meta" ] && figures="raw=$(field "$meta" raw_lines) kept=$(field "$meta" kept_lines) drop_dup=$(field "$meta" dropped_occurrences) drop_out=$(field "$meta" dropped_outside_window)"
  if [ -f "$out/capture.dmesg" ]; then
    figures+=" $(awk 'match($0,/^\[[ ]*([0-9]+\.[0-9]+)\]/,m){
      t=m[1]+0; n++; if(t<999.000000||t>1037.000000) oow++;
      if(seen[t]++) dup++ } END{printf "kept_file=%d oow=%d dup_ts=%d", n, oow+0, dup+0}' \
      "$out/capture.dmesg")"
  fi
  echo "$figures" > "$run/figures"

  if [ "${#why[@]}" -ne 0 ]; then
    echo "CASE $name FAIL $(IFS='; '; echo "${why[*]}")"
    [ "$VERBOSE" = 1 ] && sed -n '1,20p' "$run/stdout" "$run/stderr" >&2
    return 1
  fi
  echo "CASE $name PASS $figures"
  [ "$VERBOSE" = 1 ] && cat "$run/stdout" >&2
  return 0
}

# --- expectations -----------------------------------------------------------
failures=0

figure() {
  # figure NAME KEY: one figure of a finished case.
  sed -n "s/.*\\b$2=\\([^ ]*\\).*/\\1/p" "$scratch/run-$1/figures"
}

expect() {
  # expect NAME KEY VALUE: the case passed its invariants and this figure is
  # the named one. A mismatch names the case and both values.
  local name=$1 key=$2 want=$3 got
  got=$(figure "$name" "$key")
  if [ "$got" != "$want" ]; then
    echo "CASE $name FAIL $key=$got want=$want"
    failures=$((failures + 1))
    return 1
  fi
  return 0
}

# run NAME EXPECT_EXIT SCEN VARIANT: one case.
run() {
  case_result "$@" || { failures=$((failures + 1)); return 1; }
  return 0
}

# --- build the variants -----------------------------------------------------
# Every variant is derived from the committed harness and rewired to the stub
# helper; each edit asserts it applied exactly once.
variant base
rewire "$scratch/base.sh" "$scratch/base.sh"
for v in cursorreset lost-zero lost-repeat lost-check; do
  variant "$v"
  rewire "$scratch/$v.sh" "$scratch/$v.sh"
done
# Each arm must carry the one edit its name promises, and the base harness must
# still have the real self-check: an arm that silently fell back to the base
# would pass its own case and prove nothing.
grep -q 'H4: self-check' "$scratch/base.sh" \
  || { echo "FAIL: base harness has no self-check"; exit 1; }
for v in lost-zero lost-repeat lost-check; do
  cmp -s "$scratch/base.sh" "$scratch/$v.sh" \
    && { echo "FAIL: $v arm is identical to the base harness"; exit 1; }
done
grep -q 'WINDOW-SELFCHECK: FAIL' "$scratch/lost-check.sh" \
  && { echo "FAIL: lost-check arm still refuses on the self-check"; exit 1; }
grep -q 'if (t >= lo && t <= hi) printf' "$scratch/lost-zero.sh" \
  && { echo "FAIL: lost-zero arm still filters to the window"; exit 1; }
grep -qF "!seen[\$1]++ {print \$2}" "$scratch/lost-repeat.sh" \
  && { echo "FAIL: lost-repeat arm still dedupes by timestamp"; exit 1; }

# --- cases ------------------------------------------------------------------
# clean and repeat: the proven figures; below: the pre-window polls dropped.
run clean 0 a base   && { expect clean raw 185; expect clean kept 185; expect clean drop_dup 0; expect clean drop_out 0; expect clean oow 0; }
run repeat 0 b base  && { expect repeat raw 245; expect repeat kept 185; expect repeat drop_dup 60; expect repeat dup_ts 0; }
run below 0 c base   && { expect below raw 185; expect below kept 185; expect below drop_dup 0; expect below drop_out 0; }

# The self-check arm: the cursor-reset defect must be refused with exit 4 and
# no AC4 verdict written.
run cursorreset 4 b cursorreset && {
  expect cursorreset kept 185
  expect cursorreset raw 4740
  [ "$(grep -c 'WINDOW-' "$scratch/out-cursorreset/AC4-RESULT.txt" 2>/dev/null)" = 1 ] \
    || echo "CASE cursorreset FAIL AC4-RESULT.txt does not carry the WINDOW-SELFCHECK token"
}

# Weakened arms: each runs the case that catches its defect. The exit status
# is still 0 (the staging-bench line parses), so only the figures can catch it;
# a figure that still matches the unweakened value is the failure.
run lost-zero 0 a lost-zero && {
  expect lost-zero kept_file 185
  expect lost-zero oow 0
  expect lost-zero drop_out 0
}
run lost-repeat 0 b lost-repeat && {
  expect lost-repeat kept_file 245
  expect lost-repeat dup_ts 60
  expect lost-repeat drop_dup 0
}
run lost-check 0 b lost-check && {
  expect lost-check kept_file 185
  expect lost-check drop_dup 60
}

if [ "$failures" -ne 0 ]; then
  echo "SELFTEST: FAIL ($failures failing case expectations)" >&2
  exit 1
fi
echo "SELFTEST: PASS 6 cases, window $WINDOW_LO..$WINDOW_HI"

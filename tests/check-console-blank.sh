#!/usr/bin/env bash
# Copyright (c) 2026 SM750 DRM contributors
# SPDX-License-Identifier: GPL-2.0
#
# T31 gate: the driver names the blank-console precondition instead of letting
# an all-zero panel be read as a display-path regression. fbcon only paints the
# fbdev client's buffer while the foreground VT is in KD_TEXT (drivers/tty/vt/
# vt.c do_con_write drops console output when vc_mode is KD_GRAPHICS), so a
# module load on a graphical VT leaves that buffer blank and the panel scans
# zeros with nothing else wrong. The gate therefore requires:
#   - sm750_shadow_frame_is_blank() sampling the source on a coarse grid and
#     bailing out on an unusable map or geometry,
#   - the exact diagnostic text, emitted inside sm750_pipe_enable() after
#     sm750_program_mode() and behind a once-per-load latch,
#   - a diagnostic that cannot change behaviour (no return, no goto).
#
# A79 (docs/evidence/runtime/67-post-reload-blank-screen.txt): the card that
# covers an unpainted buffer was armed only by an enable, and an armed CRC
# source suppressed it at exactly that enable, so a load could scan zeros for
# minutes. The gate also requires:
#   - a one-shot recheck of the same decision on the existing work item,
#     armed after drm_client_setup() and cancelled by any arriving frame,
#   - the recheck to never paint over an armed CRC source, and to say so,
#   - the "painted a test card" line to be gated on a paint that happened.
#
# Usage: tests/check-console-blank.sh [source file]
#        tests/check-console-blank.sh --single [source file]   (no self-test)

set -euo pipefail
export TMPDIR=${TMPDIR:-/mega/tmp/sm750/tmp}

project_dir=$(CDPATH= cd -- "$(dirname -- "$0")/.." && pwd)

mode=full
if [ "${1:-}" = "--single" ]; then
	mode=single
	shift
fi
source_file=${1:-$project_dir/src/sm750_drm.c}

fail() {
	echo "Console blank: $1" >&2
	exit 1
}

# Print a top-level function body (definition line to the closing brace).
fn_body() {
	local file=$1
	local head=$2

	awk -v head="$head" '
		index($0, head) == 1 { in_fn = 1 }
		in_fn { print }
		in_fn && /^}/ { exit }' "$file"
}

# Line number of the first match of $2 inside text $1, empty when absent.
first_line() {
	local text=$1
	local pattern=$2

	{ grep -n -F "$pattern" <<<"$text" || true; } | head -n 1 | cut -d: -f1
}

# The sampler: bounded, allocation-free, and honest about unknown input.
check_helper() {
	local file=$1
	local body

	body=$(fn_body "$file" 'static bool sm750_shadow_frame_is_blank(')
	[ -n "$body" ] ||
		fail "$file: sm750_shadow_frame_is_blank not found"
	grep -F 'const struct drm_shadow_plane_state *shadow' <<<"$body" >/dev/null ||
		fail "the blank-frame helper does not take the shadow plane state"
	grep -F 'iosys_map_is_null(&shadow->data[0])' <<<"$body" >/dev/null ||
		fail "the blank-frame helper samples an unmapped buffer"
	grep -F 'iosys_map_memcpy_from(&pixel, &shadow->data[0],' <<<"$body" >/dev/null ||
		fail "the blank-frame helper does not read the shadow buffer"
	grep -F 'y += 16' <<<"$body" >/dev/null ||
		fail "the blank-frame helper does not sample on a coarse row stride"
	grep -F 'x += 16' <<<"$body" >/dev/null ||
		fail "the blank-frame helper does not sample on a coarse column stride"
	grep -F 'if (pixel)' <<<"$body" >/dev/null ||
		fail "the blank-frame helper does not stop at the first painted pixel"
	grep -F 'return true;' <<<"$body" >/dev/null ||
		fail "the blank-frame helper cannot report a blank frame"
	# A kmalloc here would run in the commit tail; the helper must stay static.
	if grep -qE '\b(kmalloc|kzalloc|vmalloc|kvmalloc)\b' <<<"$body"; then
		fail "the blank-frame helper allocates"
	fi
	grep -F 'u32 shadow_source_pitch;' "$file" >/dev/null ||
		fail "$file: the shadow source pitch is not recorded"
}

# The emit point: after the mode is programmed, once, and inert.
check_emit() {
	local file=$1
	local body block msg_line program_line

	body=$(fn_body "$file" 'static void sm750_pipe_enable(')
	[ -n "$body" ] || fail "$file: sm750_pipe_enable not found"
	grep -F 'console framebuffer is blank' <<<"$body" >/dev/null ||
		fail "sm750_pipe_enable never names the blank console buffer"
	msg_line=$(first_line "$body" 'console framebuffer is blank')
	program_line=$(first_line "$body" 'sm750_program_mode(sdev,')
	[ -n "$program_line" ] ||
		fail "sm750_pipe_enable no longer programs the mode"
	test "$msg_line" -gt "$program_line" ||
		fail "the blank-console diagnostic is emitted before sm750_program_mode()"

	# The diagnostic must be one drm_info() with the full explanation: a
	# terse line would read as a defect report rather than a precondition.
	# A79: the model above the sampler says fbcon paints only in KD_TEXT, so
	# a blank fbdev buffer means KD_GRAPHICS; the old text asked for the
	# inverse condition and taught the reader the wrong cause.
	grep -F 'the foreground VT is in KD_GRAPHICS' <<<"$body" >/dev/null ||
		fail "the diagnostic does not state the KD_GRAPHICS precondition"
	# A79: the latch moved from a function-static to the device so the
	# recheck on the work item can read it; once-per-load is unchanged,
	# because a new module load is a new device.
	grep -F 'bool blank_frame_reported;' "$file" >/dev/null ||
		fail "the blank-console latch is not recorded on the device"
	if grep -F 'static bool blank_frame_reported;' <<<"$body" >/dev/null; then
		fail "the blank-console latch is still a function-static"
	fi
	grep -F '!sdev->blank_frame_reported' <<<"$body" >/dev/null ||
		fail "the latch never guards the diagnostic"
	grep -F 'sdev->blank_frame_reported = true;' <<<"$body" >/dev/null ||
		fail "the latch is never set"

	# Behaviour: the block may only log. Any control flow here would let a
	# blank frame skip an upload or fail a commit.
	# T37 restructured the sample into a single `blank` result shared with
	# the test-card decision (docs/evidence/runtime/23-test-card-fallback.txt),
	# so the diagnostic is now guarded by the result rather than by the
	# sampler call itself.
	grep -F 'if (sdev->shadow_scanout && plane_state->fb)' <<<"$body" \
		>/dev/null ||
		fail "the blank frame is sampled without the shadow-path guard"
	block=$(awk '
		/if \(blank && !sdev->blank_frame_reported\) \{/ { in_block = 1 }
		in_block { print }
		in_block && /^\t\t\}$/ { exit }' <<<"$body")
	[ -n "$block" ] || fail "the blank-console guard is gone"
	if grep -qE '\b(return|goto)\b' <<<"$block"; then
		fail "the blank-console guard changes behaviour (return/goto)"
	fi
	if grep -qE '^\s*(drm_atomic_set|sm750_shadow_rect|sm750_shadow_upload|sm750_shadow_commit|sm750_present|sm750_program_mode)' \
		<<<"$block"; then
		fail "the blank-console guard calls into the upload path"
	fi

	# Nothing to sample outside the shadow path, and no leftover state.
	body=$(fn_body "$file" 'static void sm750_pipe_disable(')
	[ -n "$body" ] || fail "$file: sm750_pipe_disable not found"
	grep -F 'sdev->shadow_source_pitch = 0;' <<<"$body" >/dev/null ||
		fail "sm750_pipe_disable keeps a stale shadow source pitch"
}

# A79: the card decision must outlive the enable that was denied it. The
# incident transcript left the panel unpainted for 194 s because the only
# paint site is an enable whose CRC gate was closed, and nothing retried.
check_recheck() {
	local file=$1
	local body work

	grep -F 'bool test_pattern_recheck;' "$file" >/dev/null ||
		fail "$file: the card recheck has no pending state"

	body=$(fn_body "$file" 'static void sm750_test_pattern_arm_recheck(')
	[ -n "$body" ] || fail "$file: sm750_test_pattern_arm_recheck not found"
	grep -F 'sdev->test_pattern_recheck = true;' <<<"$body" >/dev/null ||
		fail "the recheck is never armed"
	grep -F 'SM750_TEST_PATTERN_AUTO' <<<"$body" >/dev/null ||
		fail "the recheck is armed even when test_pattern is not auto"
	grep -F 'sdev->test_pattern_active' <<<"$body" >/dev/null ||
		fail "the recheck is armed over a running card"
	grep -F 'schedule_delayed_work(&sdev->test_pattern_work,' <<<"$body" \
		>/dev/null ||
		fail "the recheck does not use the existing card work item"

	# The arm after drm_client_setup() is the fix: the fbdev enable a reload
	# lands in has already run (and been denied) by then.
	grep -A10 -F 'drm_client_setup(&sdev->drm,' "$file" |
		grep -F 'sm750_test_pattern_arm_recheck(sdev);' >/dev/null ||
		fail "the probe never arms the recheck after drm_client_setup()"

	work=$(fn_body "$file" 'static void sm750_test_pattern_work(')
	[ -n "$work" ] || fail "$file: sm750_test_pattern_work not found"
	grep -F 'sdev->test_pattern_recheck' <<<"$work" >/dev/null ||
		fail "the card work item never retries a denied card"
	grep -F 'sm750_async_source_is_blank(sdev)' <<<"$work" >/dev/null ||
		fail "the recheck does not re-sample the console shadow"
	grep -F 'sdev->frame_committed_since_enable' <<<"$work" >/dev/null ||
		fail "the recheck ignores a frame committed since the enable"

	# The definition, not the forward declaration next to sm750_crc_enable().
	body=$(awk '/^static void sm750_test_pattern_cancel\(struct sm750_drm_device \*sdev\)$/{ in_def = 1 } in_def { print } in_def && /^}/ { exit }' "$file")
	[ -n "$body" ] || fail "$file: sm750_test_pattern_cancel not found"
	grep -F 'sdev->test_pattern_recheck = false;' <<<"$body" >/dev/null ||
		fail "cancelling the card leaves a recheck pending"

	body=$(fn_body "$file" 'static void sm750_pipe_update(')
	[ -n "$body" ] || fail "$file: sm750_pipe_update not found"
	grep -F 'if (sdev->test_pattern_active || sdev->test_pattern_recheck)' \
		<<<"$body" >/dev/null ||
		fail "an arriving frame does not cancel a pending recheck"
	grep -F 'sdev->frame_committed_since_enable, true);' <<<"$body" \
		>/dev/null ||
		fail "a committed frame is not recorded for the card decision"

	# The master half was blind here (no drmSetMaster on this host); the
	# replacement must be observable and must keep the CRC guarantee.
	body=$(fn_body "$file" 'static bool sm750_test_pattern_should_paint(')
	[ -n "$body" ] || fail "$file: sm750_test_pattern_should_paint not found"
	if grep -F 'drm.master' <<<"$body" >/dev/null; then
		fail "the card decision still reads dev->master, which is never set here"
	fi
	grep -F 'sdev->frame_committed_since_enable' <<<"$body" >/dev/null ||
		fail "the card decision ignores a committed frame"
	grep -F 'READ_ONCE(sdev->crc_enabled)' <<<"$body" >/dev/null ||
		fail "the card decision no longer refuses an armed CRC source"
	grep -F 'would change the sampled frame' <<<"$body" >/dev/null ||
		fail "a CRC-suppressed card is not logged"

	# The transcript must not claim a card that was not painted.
	grep -F 'static bool sm750_paint_test_pattern(' "$file" >/dev/null ||
		fail "the painter cannot report a refusal"
	body=$(fn_body "$file" 'static bool sm750_paint_test_pattern(')
	grep -F 'test card not painted: geometry refused' <<<"$body" >/dev/null ||
		fail "a refused paint is still silent"
	body=$(fn_body "$file" 'static void sm750_pipe_enable(')
	grep -A2 -F 'if (painted)' <<<"$body" | grep -F 'painted a test card' \
		>/dev/null ||
		fail "the success line is not gated on a paint that happened"

	# The recheck needs a CPU copy of the frame it re-samples.
	body=$(fn_body "$file" 'static bool sm750_async_source_is_blank(')
	[ -n "$body" ] || fail "$file: sm750_async_source_is_blank not found"
	grep -F 'y += 16' <<<"$body" >/dev/null ||
		fail "the recheck does not use the sampler's row stride"
	grep -F 'x += 16' <<<"$body" >/dev/null ||
		fail "the recheck does not use the sampler's column stride"
	grep -F 'mutex_lock(&sdev->async_lock)' <<<"$body" >/dev/null ||
		fail "the recheck reads the async source without its lock"
	if grep -qE '\b(kmalloc|kzalloc|vmalloc|kvmalloc)\b' <<<"$body"; then
		fail "the recheck allocates"
	fi
}

check_helper "$source_file"
check_emit "$source_file"
check_recheck "$source_file"
echo "Console blank-frame diagnostics check passed: $source_file"

if [ "$mode" = single ]; then
	exit 0
fi

scratch=$(mktemp -d "${TMPDIR}/sm750-console-blank.XXXXXX")
trap 'rm -rf "$scratch"' EXIT

# The defect this gate exists for: a blank panel with no explanation at all.
plant_no_message() {
	sed -i '/console framebuffer is blank/d' "$1"
}
# A diagnostic that runs before the mode is programmed describes nothing.
plant_emit_early() {
	local block

	block=$(awk '
		index($0, "if (blank && !sdev->blank_frame_reported) {") > 0 { hold = 1 }
		hold { print }
		hold && $0 == "\t\t}" { exit }' "$1")
	[ -n "$block" ] || fail "planted: the blank diagnostic block was not found"
	# Re-insert the same guard above the call that programs the mode.
	BLOCK=$block awk '
		index($0, "\tret = sm750_program_mode(sdev,") == 1 && !done {
			printf "%s", ENVIRON["BLOCK"]
			done = 1
		}
		{ print }' "$1" >"$1.early"
	mv "$1.early" "$1"
}
# Sampling an unmapped buffer would fault in the commit tail.
plant_no_bail() {
	sed -i '/iosys_map_is_null(&shadow->data\[0\])/d' "$1"
}
# Without the latch the line prints on every modeset.
plant_no_latch() {
	sed -i 's/if (blank \&\& !sdev->blank_frame_reported)/if (blank)/' "$1"
}
# A79: without the recheck the panel keeps scanning an unpainted frame until
# some unrelated modeset happens (194 s in the incident).
plant_no_recheck() {
	sed -i '/sm750_test_pattern_arm_recheck(sdev);/d' "$1"
}
# A success line that prints for a refused paint cannot be trusted.
plant_unconditional_card_log() {
	sed -i 's/if (painted)/if (1)/' "$1"
}

# Every planted defect must be caught, otherwise the gate is decorative.
control() {
	local name=$1
	local planted=$scratch/sm750_drm.c
	local err=$scratch/stderr

	cp "$source_file" "$planted"
	shift
	"$@" "$planted"
	if "$0" --single "$planted" >/dev/null 2>"$err"; then
		fail "negative control $name was not rejected"
	fi
	echo "negative control $name: rejected (exit 1): $(head -n 1 "$err")"
}

control no_message plant_no_message
control emit_before_program_mode plant_emit_early
control no_map_bail plant_no_bail
control no_warn_once_latch plant_no_latch
control no_recheck plant_no_recheck
control unconditional_card_log plant_unconditional_card_log

echo "Console blank-frame diagnostics checks passed"
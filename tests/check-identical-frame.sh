#!/bin/sh
# SPDX-License-Identifier: GPL-2.0-only
#
# Identical-frame gate: a staged shadow upload may be skipped when the client
# hands over the frame the panel already shows.  A staged frame costs about
# 34 ms (dither, VRAM write, DMA and address flip), so the properties that
# matter are that a skip can never swallow a real change and can never leave
# the commit's vblank event pending.
#
# Pinned here, all from the source text:
#   - the snapshot is allocated next to async_source with the same dimensions,
#     only when async_updates is on, and freed with it,
#   - the comparison is row by row over width * sizeof(u32) against the
#     snapshot, never against async_source itself,
#   - only a complete frame with a valid snapshot qualifies,
#   - a skip uploads nothing, flips nothing, counts the frame and arms the
#     commit's vblank event before the loop continues,
#   - after a successful staged present the snapshot is refreshed, and never
#     when a copy landed during the upload (the generation check),
#   - every writer behind the client's back invalidates the snapshot: pipe
#     enable, the test card, the flip-timeout mirror fallback, resume and a
#     reseeded async_source,
#   - frames_skipped is a read-only sysfs counter like its b8 neighbours.
#
# Nothing here loads the module or touches hardware: it reads the source.
# Planted controls (--self-test, the default) re-enter through --single with
# one mutation each and require rejection.
#
# Usage: tests/check-identical-frame.sh [source file]
#        tests/check-identical-frame.sh --self-test [source file]
#        tests/check-identical-frame.sh --single [source file]  (no controls)
set -u
export TMPDIR=${TMPDIR:-/mega/tmp/sm750/tmp}

project_dir=$(CDPATH= cd -- "$(dirname -- "$0")/.." && pwd)

single=0
if [ "${1:-}" = "--single" ]; then
	single=1
	shift
elif [ "${1:-}" = "--self-test" ]; then
	shift
fi
source_file=${1:-$project_dir/src/sm750_drm.c}

fail=0
assertions=0
controls=0
fail_count=0
sec_fails=0

# A section summary is only printed when every assertion in that section
# passed: a reader who sees "ok: a." next to a FAIL line would otherwise
# believe the section was clean.
bad() {
	printf 'FAIL: %s\n' "$*" >&2
	fail=1
	fail_count=$((fail_count + 1))
}
ok() {
	assertions=$((assertions + 1))
	printf 'ok: %s\n' "$*"
}

has() { # has TEXT PATTERN MESSAGE
	case $1 in
	*"$2"*) ;;
	*) bad "$3" ;;
	esac
}

lineno() { # lineno TEXT PATTERN - first literal line number, empty absent
	printf '%s\n' "$1" | grep -nF -e "$2" | head -n 1 | cut -d: -f1
}

count_of() { # count_of TEXT PATTERN - literal occurrence count
	printf '%s\n' "$1" | grep -cF -e "$2"
}

lt() { # lt LEFT RIGHT MESSAGE - LEFT must be a present, smaller line number
	if [ -z "$1" ] || [ -z "$2" ]; then
		bad "$3 (a step is missing)"
	elif [ "$1" -ge "$2" ]; then
		bad "$3"
	fi
}

if [ ! -f "$source_file" ]; then
	printf 'FAIL: a: %s does not exist\n' "$source_file" >&2
	printf 'Identical-frame gate checks passed (0 assertions, 0 planted controls)\n'
	exit 1
fi

src=$(cat "$source_file")

body_of() { # body_of SIGNATURE - function text, empty when absent
	awk -v sig="$2" '
		index($0, sig) == 1 { start = NR }
		{ line[NR] = $0 }
		END {
			if (!start)
				exit
			for (i = start; i <= NR; i++) {
				print line[i]
				if (i > start && line[i] == "}")
					exit
			}
		}' "$1"
}
span_of() { # span_of START END - lines from START through END
	awk -v s="$1" -v e="$2" '
		!in_blk && index($0, s) { in_blk = 1 }
		in_blk { print }
		in_blk && index($0, e) { exit }' "$source_file"
}

worker_body=$(body_of "$source_file" \
	"static void sm750_async_shadow_work(struct work_struct *work)")
identical_body=$(body_of "$source_file" \
	"static bool sm750_client_frame_identical(struct sm750_drm_device *sdev)")
repeatable_body=$(body_of "$source_file" \
	"static bool sm750_client_frame_repeatable(struct sm750_drm_device *sdev,")
refresh_body=$(body_of "$source_file" \
	"static void sm750_refresh_client_frame_snapshot(struct sm750_drm_device *sdev,")
copy_body=$(body_of "$source_file" \
	"static void sm750_async_copy_rect_locked(struct sm750_drm_device *sdev,")
seed_body=$(body_of "$source_file" \
	"static bool sm750_async_seed_source(struct sm750_drm_device *sdev,")
queue_body=$(body_of "$source_file" \
	"static bool sm750_async_queue_damage(struct sm750_drm_device *sdev,")
present_body=$(body_of "$source_file" \
	"static bool sm750_present_staged_frame(struct sm750_drm_device *sdev)")
painter_body=$(body_of "$source_file" \
	"static void sm750_test_pattern_rect(struct sm750_drm_device *sdev,")
pipe_enable_body=$(body_of "$source_file" \
	"static void sm750_pipe_enable(struct drm_simple_display_pipe *pipe")
resume_body=$(body_of "$source_file" "static int sm750_pm_resume(struct device *dev)")
counter_show=$(body_of "$source_file" \
	"static ssize_t frames_skipped_show(struct device *dev,")
upload_body=$(body_of "$source_file" \
	"static void sm750_upload_rgb565_span(struct sm750_drm_device *sdev,")
shadow_row_body=$(body_of "$source_file" \
	"static u16 *sm750_backbuffer_shadow_row(struct sm750_drm_device *sdev,")
shadow_invalidate_body=$(body_of "$source_file" \
	"static void sm750_invalidate_backbuffer_shadows(struct sm750_drm_device *sdev)")
pipe_disable_body=$(body_of "$source_file" \
	"static void sm750_pipe_disable(struct drm_simple_display_pipe *pipe)")
format_body=$(body_of "$source_file" \
	"static int sm750_scanout_format_set(const char *val,")

[ -n "$worker_body" ] || bad "a: sm750_async_shadow_work() is missing"
[ -n "$identical_body" ] || bad "a: sm750_client_frame_identical() is missing"
[ -n "$repeatable_body" ] || bad "a: sm750_client_frame_repeatable() is missing"
[ -n "$refresh_body" ] || bad "a: sm750_refresh_client_frame_snapshot() is missing"

# --- a. the snapshot lives and dies with async_source -----------------------
sec_fails=$fail_count
has "$src" 'u32 *client_frame_snapshot;' \
	"a: client_frame_snapshot must be a u32 pointer next to async_source"
has "$src" 'bool client_frame_snapshot_valid;' \
	"a: client_frame_snapshot_valid must be a bool"
snap_alloc=$(printf '%s\n' "$src" |
	grep -A4 -F 'sdev->client_frame_snapshot = kvcalloc(')
has "$snap_alloc" 'SM750_DRM_MAX_WIDTH * SM750_DRM_MAX_HEIGHT' \
	"a: the snapshot must span the same dimensions as async_source"
has "$snap_alloc" 'sizeof(*sdev->client_frame_snapshot)' \
	"a: the snapshot element size must be its own"
if ! printf '%s\n' "$src" |
	grep -B1 -F 'sdev->client_frame_snapshot = kvcalloc(' |
	grep -qF 'if (async_updates)'; then
	bad "a: the snapshot must only be allocated when async_updates is on"
fi
if ! printf '%s\n' "$src" |
	grep -B3 -F 'sdev->client_frame_snapshot);' |
	grep -qF 'sm750_free_shadow_buffer,'; then
	bad "a: the snapshot must be freed where async_source is freed"
fi
has "$src" 'atomic64_t frames_skipped;' \
	"a: frames_skipped must be an atomic64_t counter"
if [ "$fail_count" -eq "$sec_fails" ]; then
	ok "a. the snapshot is allocated and freed with async_source"
fi

# --- b. the comparison is the snapshot, row by row -------------------------
sec_fails=$fail_count
if [ -z "$identical_body" ]; then
	bad "b: sm750_client_frame_identical() is missing"
else
	has "$identical_body" 'READ_ONCE(sdev->client_frame_snapshot_valid)' \
		"b: the comparison must require a valid snapshot"
	has "$identical_body" 'sdev->client_frame_snapshot +' \
		"b: the comparison must read the snapshot"
	has "$identical_body" 'sdev->shadow_source_height' \
		"b: the comparison must walk the rows"
	has "$identical_body" 'shadow_source_width * sizeof(u32)' \
		"b: the comparison must cover one full row per row"
	has "$identical_body" 'memcmp(' "b: the rows must be compared with memcmp"
	if [ "$(count_of "$identical_body" 'sdev->async_source +')" -ne 1 ] ||
	   [ "$(count_of "$identical_body" 'sdev->client_frame_snapshot +')" -ne 1 ]; then
		bad "b: the comparison must put async_source against the snapshot, not against itself"
	fi
	if ! printf '%s\n' "$identical_body" | grep -A1 -F 'bytes))' |
		grep -qF 'return false;'; then
		bad "b: a differing row must fall through to the upload path"
	fi
fi
if [ "$fail_count" -eq "$sec_fails" ]; then
	ok "b. rows are compared against the snapshot over width * sizeof(u32)"
fi

# --- c. only a complete frame with a valid snapshot qualifies --------------
sec_fails=$fail_count
if [ -z "$repeatable_body" ]; then
	bad "c: sm750_client_frame_repeatable() is missing"
else
	has "$repeatable_body" 'sm750_damage_is_full_frame(sdev, rects, count)' \
		"c: the skip must require full-frame damage"
	has "$repeatable_body" '!sdev->backbuffer_ready' \
		"c: the skip must require a ready backbuffer"
	has "$repeatable_body" 'mutex_lock(&sdev->async_lock)' \
		"c: the comparison must hold async_lock"
	has "$repeatable_body" 'sm750_client_frame_identical(sdev)' \
		"c: the skip must use the row comparison"
fi
if [ "$fail_count" -eq "$sec_fails" ]; then
	ok "c. only a complete frame over a ready backbuffer can be skipped"
fi

# --- d. a skip costs nothing and still finishes the commit -----------------
sec_fails=$fail_count
skip_start='if (sm750_client_frame_repeatable(sdev, rects, count)) {'
if [ -z "$(lineno "$worker_body" "$skip_start")" ]; then
	bad "d: the worker must test sm750_client_frame_repeatable()"
else
	skip_block=$(span_of "$skip_start" 'continue;')
	has "$skip_block" 'atomic64_inc(&sdev->frames_skipped);' \
		"d: a skipped frame must be counted"
	has "$skip_block" 'sm750_arm_vblank_event(&sdev->pipe);' \
		"d: a skipped frame must arm the commit's vblank event"
	has "$skip_block" 'continue;' \
		"d: the skip must return to the damage loop"
	for forbidden in sm750_begin_staged_frame \
		sm750_shadow_source_rect_locked \
		sm750_shadow_finish_uploads sm750_present_staged_frame; do
		if printf '%s\n' "$skip_block" | grep -qF "$forbidden"; then
			bad "d: a skipped frame must not call $forbidden"
		fi
	done
	arm_line=$(printf '%s\n' "$skip_block" |
		grep -nF 'sm750_arm_vblank_event' | cut -d: -f1)
	cont_line=$(printf '%s\n' "$skip_block" |
		grep -nF 'continue;' | cut -d: -f1)
	lt "$arm_line" "$cont_line" \
		"d: the vblank event must be armed before the loop continues"
	if [ "$(count_of "$worker_body" 'atomic64_inc(&sdev->frames_skipped);')" -ne 1 ]; then
		bad "d: the counter must move exactly once, in the skip branch"
	fi
	if [ "$(count_of "$worker_body" 'sm750_client_frame_repeatable(sdev, rects, count)')" -ne 1 ]; then
		bad "d: the skip test must appear exactly once in the worker"
	fi
	repeat_line=$(printf '%s\n' "$worker_body" |
		grep -nF 'if (sm750_client_frame_repeatable' | cut -d: -f1)
	staged_line=$(printf '%s\n' "$worker_body" |
		grep -nF 'staged = sm750_begin_staged_frame' | cut -d: -f1)
	lt "$repeat_line" "$staged_line" \
		"d: a differing frame must fall through to the staged upload"
fi
if [ "$fail_count" -eq "$sec_fails" ]; then
	ok "d. a skipped frame uploads nothing, counts itself and arms the vblank"
fi

# --- e. the snapshot is refreshed only from what was uploaded -------------
sec_fails=$fail_count
if [ -z "$refresh_body" ]; then
	bad "e: sm750_refresh_client_frame_snapshot() is missing"
else
	has "$refresh_body" 'sdev->async_generation != generation' \
		"e: the refresh must reject a generation that moved"
	has "$refresh_body" 'sm750_invalidate_client_frame_snapshot(sdev);' \
		"e: a moved generation must invalidate instead of refreshing"
	has "$refresh_body" 'sdev->async_source +' \
		"e: the refresh must copy from async_source"
	has "$refresh_body" 'sdev->client_frame_snapshot +' \
		"e: the refresh must copy into the snapshot"
	has "$refresh_body" 'client_frame_snapshot_valid, true' \
		"e: the refresh must mark the snapshot valid"
fi
has "$copy_body" 'sdev->async_generation++;' \
	"e: every copy into async_source must move the generation"
if [ -z "$(lineno "$worker_body" 'sm750_refresh_client_frame_snapshot(sdev, generation);')" ]; then
	bad "e: the worker must refresh the snapshot after a successful present"
fi
gen_line=$(printf '%s\n' "$worker_body" | grep -nF 'generation = sdev->async_generation;' |
	cut -d: -f1)
pop_unlock=$(printf '%s\n' "$worker_body" | grep -nF 'mutex_unlock(&sdev->async_lock);' |
	tail -n 1 | cut -d: -f1)
lt "$gen_line" "$pop_unlock" \
	"e: the generation must be sampled while async_lock is held"
present_line=$(printf '%s\n' "$worker_body" |
	grep -nF 'sm750_present_staged_frame(sdev)' | cut -d: -f1)
refresh_line=$(printf '%s\n' "$worker_body" |
	grep -nF 'sm750_refresh_client_frame_snapshot(sdev, generation);' | cut -d: -f1)
lt "$present_line" "$refresh_line" \
	"e: the snapshot must be refreshed after the present, not before"
if [ "$fail_count" -eq "$sec_fails" ]; then
	ok "e. the snapshot is refreshed only from the frame that was uploaded"
fi

# --- f. every writer behind the client's back invalidates ------------------
sec_fails=$fail_count
has "$src" "/* The card wrote VRAM behind the client's back. */
	sm750_invalidate_client_frame_snapshot(sdev);" \
	"f: the test card must invalidate the snapshot"
has "$src" "/* The mirror fallback writes behind the client's back. */
		sm750_invalidate_client_frame_snapshot(sdev);" \
	"f: the flip-timeout fallback must invalidate the snapshot"
has "$present_body" 'sm750_invalidate_client_frame_snapshot(sdev);' \
	"f: the flip-timeout branch must invalidate the snapshot"
if [ -n "$painter_body" ]; then
	has "$painter_body" 'sm750_invalidate_client_frame_snapshot(sdev);' \
		"f: the test card painter must invalidate the snapshot"
else
	bad "f: sm750_test_pattern_rect() is missing"
fi
if [ -n "$pipe_enable_body" ]; then
	has "$pipe_enable_body" 'sm750_invalidate_client_frame_snapshot(sdev);' \
		"f: pipe enable must invalidate the snapshot"
	inv_line=$(printf '%s\n' "$pipe_enable_body" |
		grep -nF 'sm750_invalidate_client_frame_snapshot(sdev);' |
		head -n 1 | cut -d: -f1)
	fail_line=$(printf '%s\n' "$pipe_enable_body" | grep -nF 'fail:' |
		head -n 1 | cut -d: -f1)
	lt "$inv_line" "$fail_line" \
		"f: pipe enable must invalidate before the failure label"
else
	bad "f: sm750_pipe_enable() is missing"
fi
if [ -n "$resume_body" ]; then
	has "$resume_body" 'sm750_invalidate_client_frame_snapshot(sdev);' \
		"f: resume must invalidate the snapshot"
	inv_line=$(printf '%s\n' "$resume_body" |
		grep -nF 'sm750_invalidate_client_frame_snapshot(sdev);' |
		head -n 1 | cut -d: -f1)
	resume_line=$(printf '%s\n' "$resume_body" |
		grep -nF 'drm_mode_config_helper_resume' | head -n 1 | cut -d: -f1)
	lt "$inv_line" "$resume_line" \
		"f: resume must invalidate before the modeset replay"
else
	bad "f: sm750_pm_resume() is missing"
fi
has "$seed_body" 'sm750_invalidate_client_frame_snapshot(sdev);' \
	"f: a reseeded async_source must invalidate the snapshot"
has "$queue_body" 'sm750_invalidate_client_frame_snapshot(sdev);' \
	"f: the first frame after a reseed must invalidate the snapshot"
if [ "$(count_of "$src" 'sm750_invalidate_client_frame_snapshot(sdev);')" -lt 6 ]; then
	bad "f: fewer invalidation sites than the paths that write behind the client"
fi
if [ "$fail_count" -eq "$sec_fails" ]; then
	ok "f. every write behind the client's back invalidates the snapshot"
fi

# --- g. frames_skipped is a read-only counter like its neighbours ---------
sec_fails=$fail_count
has "$src" 'static DEVICE_ATTR_RO(frames_skipped);' \
	"g: frames_skipped must be a read-only device attribute"
has "$src" '&dev_attr_frames_skipped.attr,' \
	"g: frames_skipped must be listed in sm750_attrs[]"
if [ -z "$counter_show" ]; then
	bad "g: frames_skipped_show() is missing"
else
	has "$counter_show" 'dev_get_drvdata(dev)' \
		"g: frames_skipped_show() must read the driver data"
	has "$counter_show" 'if (!sdev)' \
		"g: frames_skipped_show() must guard a missing device"
	has "$counter_show" 'sysfs_emit(buf, "%llu\n",' \
		"g: frames_skipped_show() must emit one decimal line"
	has "$counter_show" 'atomic64_read(&sdev->frames_skipped)' \
		"g: frames_skipped_show() must read the counter"
fi
if [ "$fail_count" -eq "$sec_fails" ]; then
	ok "g. frames_skipped is exposed like the b8 counters"
fi

# --- h. each frame buffer keeps its own row shadow ------------------------
# Two staging buffers alternate, so one copy per buffer is what makes a row
# comparison meaningful: comparing a row against the other buffer's contents
# would skip a write that the target buffer still needs.
sec_fails=$fail_count
has "$src" 'u16 *backbuffer_shadow[2];' \
	"h: the staging pair needs two row copies"
has "$src" 'bool backbuffer_shadow_valid[2];' \
	"h: each row copy needs its own validity"
has "$src" 'u64 rows_total;' "h: rows_total counter is missing"
has "$src" 'u64 rows_copied;' "h: rows_copied counter is missing"
has "$src" 'sdev->backbuffer_shadow[0] = kvcalloc(' \
	"h: the first buffer's row copy must be allocated"
has "$src" 'sdev->backbuffer_shadow[1] = kvcalloc(' \
	"h: the second buffer's row copy must be allocated"
has "$src" 'ARRAY_SIZE(sdev->backbuffer_shadow)' \
	"h: both row copies must be freed"
if [ -z "$shadow_row_body" ]; then
	bad "h: sm750_backbuffer_shadow_row() is missing"
else
	has "$shadow_row_body" 'dst_x2 != sdev->shadow_source_width' \
		"h: a partial row has no defined shadow"
	has "$shadow_row_body" 'sdev->backbuffer_shadow[index]' \
		"h: a row must be looked up in the buffer it targets"
fi
if [ -z "$upload_body" ]; then
	bad "h: sm750_upload_rgb565_span() is missing"
else
	has "$upload_body" 'sm750_backbuffer_shadow_row(sdev, y, dst_x1, dst_x2);' \
		"h: the row loop must ask for the target buffer's copy"
	has "$upload_body" '!memcmp(source, row, count * sizeof(*source))' \
		"h: an unchanged row must be recognised before copying"
	has "$upload_body" 'memcpy(row, source, count * sizeof(*source));' \
		"h: a changed row must update the copy"
	has "$upload_body" 'sdev->rows_total++;' \
		"h: every compared row counts as total"
	has "$upload_body" 'sdev->rows_copied++;' \
		"h: every copied row counts as copied"
	lt "$(lineno "$upload_body" '!memcmp(source, row')" \
		"$(lineno "$upload_body" 'memcpy(row, source')" \
		"h: the compare must come before the copy is updated"
fi
if [ -z "$shadow_invalidate_body" ]; then
	bad "h: sm750_invalidate_backbuffer_shadows() is missing"
else
	has "$shadow_invalidate_body" 'backbuffer_shadow_valid[0], false' \
		"h: invalidation must cover the first buffer"
	has "$shadow_invalidate_body" 'backbuffer_shadow_valid[1], false' \
		"h: invalidation must cover the second buffer"
	has "$shadow_invalidate_body" 'sdev->rows_total = 0;' \
		"h: invalidation must reset rows_total"
	has "$shadow_invalidate_body" 'sdev->rows_copied = 0;' \
		"h: invalidation must reset rows_copied"
fi
has "$present_body" 'rows_total=%llu rows_copied=%llu cursor_us=%llu cursor_ns=%llu' \
	"h: staging-bench must report both row counters and the cursor time"
has "$present_body" 'div_u64(READ_ONCE(sdev->cursor_write_ns), 1000)' \
	"h: staging-bench must pass the cursor-plane time, not drop the argument"
has "$present_body" 'READ_ONCE(sdev->cursor_write_ns));' \
	"h: staging-bench must report the cursor write time in nanoseconds"
has "$painter_body" 'sm750_invalidate_backbuffer_shadows(sdev);' \
	"h: the test card writes VRAM behind the row copies"
has "$pipe_enable_body" 'sm750_invalidate_backbuffer_shadows(sdev);' \
	"h: enabling the pipe must invalidate the row copies"
has "$pipe_disable_body" 'sm750_invalidate_backbuffer_shadows(sdev);' \
	"h: disabling the pipe must invalidate the row copies"
has "$format_body" 'sm750_invalidate_backbuffer_shadows(sdev);' \
	"h: a format switch must invalidate the row copies"
has "$resume_body" 'sm750_invalidate_backbuffer_shadows(sdev);' \
	"h: resume must invalidate the row copies"
shadow_sites=$(count_of "$src" 'sm750_invalidate_backbuffer_shadows(sdev);')
if [ "$shadow_sites" -lt 6 ]; then
	bad "h: only $shadow_sites invalidation sites, expected at least 6"
fi
row_resets=$(count_of "$src" 'sdev->rows_total = 0;')
if [ "$row_resets" -lt 2 ]; then
	bad "h: rows_total is reset in $row_resets places, expected the helper and the frame start"
fi
if [ "$fail_count" -eq "$sec_fails" ]; then
	ok "h. each frame buffer keeps its own invalidated row shadow"
fi

[ "$fail" -eq 0 ] || exit 1

if [ "$single" -eq 1 ]; then
	printf 'Identical-frame assertions passed (%s)\n' "$source_file"
	exit 0
fi

# --- planted controls -------------------------------------------------------
# Each mutation removes exactly one guarantee asserted above; the gate must
# reject every one of them, otherwise the gate is decorative.
scratch=$(mktemp -d "${TMPDIR}/sm750-identical-frame-check.XXXXXX")
trap 'rm -rf -- "$scratch"' EXIT

plant_snapshot_never_refreshed() { # every frame after the first is uploaded
	python3 - "$1" <<'MUT'
import sys
p = sys.argv[1]
s = open(p).read()
old = '\t\t\tsm750_refresh_client_frame_snapshot(sdev, generation);\n'
assert s.count(old) == 1, s.count(old)
open(p, 'w').write(s.replace(old, ''))
MUT
}
plant_skip_without_vblank() { # the skipped commit is left pending
	python3 - "$1" <<'MUT'
import sys
p = sys.argv[1]
s = open(p).read()
old = '\t\t\tsm750_arm_vblank_event(&sdev->pipe);\n'
assert s.count(old) == 1, s.count(old)
open(p, 'w').write(s.replace(old, ''))
MUT
}
plant_skip_uncounted() { # the saving disappears from the counter
	python3 - "$1" <<'MUT'
import sys
p = sys.argv[1]
s = open(p).read()
old = '\t\t\tatomic64_inc(&sdev->frames_skipped);\n'
assert s.count(old) == 1, s.count(old)
open(p, 'w').write(s.replace(old, ''))
MUT
}
plant_testcard_invalidation_removed() { # the card leaves a valid snapshot
	python3 - "$1" <<'MUT'
import sys
p = sys.argv[1]
s = open(p).read()
old = ("\tsm750_invalidate_client_frame_snapshot(sdev);\n"
       "}\n\n/* Guards and geometry in one place")
new = "}\n\n/* Guards and geometry in one place"
assert s.count(old) == 1, s.count(old)
open(p, 'w').write(s.replace(old, new))
MUT
}
plant_wrong_buffer_compare() { # the comparison is against async_source itself
	python3 - "$1" <<'MUT'
import sys
p = sys.argv[1]
s = open(p).read()
old = '\t\t\t   sdev->client_frame_snapshot +\n'
assert s.count(old) == 1, s.count(old)
open(p, 'w').write(s.replace(old, '\t\t\t   sdev->async_source +\n'))
MUT
}
plant_skip_when_different() { # a differing row no longer stops the skip
	python3 - "$1" <<'MUT'
import sys
p = sys.argv[1]
s = open(p).read()
old = '\t\t\treturn false;\n\t}\n\treturn true;\n}'
assert s.count(old) == 1, s.count(old)
open(p, 'w').write(s.replace(
	old, '\t\t\treturn true;\n\t}\n\treturn true;\n}'))
MUT
}
plant_partial_frame_skip() { # a partial damage rect may skip the rest
	python3 - "$1" <<'MUT'
import sys
p = sys.argv[1]
s = open(p).read()
old = ('\tif (!sdev->backbuffer_ready ||\n'
       '\t    !sm750_damage_is_full_frame(sdev, rects, count))\n'
       '\t\treturn false;\n')
assert s.count(old) == 2, s.count(old)
open(p, 'w').write(s.replace(old, '', 1))
MUT
}
plant_one_row_copy() { # both buffers share the first buffer's only copy
	python3 - "$1" <<'MUT'
import sys
p = sys.argv[1]
s = open(p).read()
old = ('\t\t\tsdev->backbuffer_shadow[1] = kvcalloc(\n'
       '\t\t\t\t(size_t)SM750_DRM_PHYSICAL_MAX_WIDTH *\n'
       '\t\t\t\tSM750_DRM_MAX_HEIGHT,\n'
       '\t\t\t\tsizeof(*sdev->backbuffer_shadow[1]), GFP_KERNEL);\n')
assert s.count(old) == 1, s.count(old)
open(p, 'w').write(s.replace(old, ''))
MUT
}
plant_row_compare_removed() { # every row is copied without looking first
	python3 - "$1" <<'MUT'
import sys
p = sys.argv[1]
s = open(p).read()
old = ('\t\tif (READ_ONCE(sdev->backbuffer_shadow_valid[index]) &&\n'
       '\t\t    !memcmp(source, row, count * sizeof(*source)))\n'
       '\t\t\treturn;\n')
assert s.count(old) == 1, s.count(old)
open(p, 'w').write(s.replace(old, ''))
MUT
}
plant_row_invalidation_removed() { # a stale copy survives a direct write
	python3 - "$1" <<'MUT'
import sys
p = sys.argv[1]
s = open(p).read()
old = '\tsm750_invalidate_backbuffer_shadows(sdev);\n'
assert s.count(old) == 6, s.count(old)
open(p, 'w').write(s.replace(old, ''))
MUT
}
plant_row_counters_removed() { # the saving is not measurable
	python3 - "$1" <<'MUT'
import sys
p = sys.argv[1]
s = open(p).read()
old_field = ' ok=%u rows_total=%llu rows_copied=%llu cursor_us=%llu cursor_ns=%llu\\n",\n'
assert s.count(old_field) == 1, s.count(old_field)
s = s.replace(old_field, ' ok=%u cursor_us=%llu cursor_ns=%llu\\n",\n')
old_args = '!ret,\n\t\t\t sdev->rows_total, sdev->rows_copied,\n'
assert s.count(old_args) == 1, s.count(old_args)
open(p, 'w').write(s.replace(old_args, '!ret,\n'))
MUT
}

plant_cursor_time_removed() { # the cursor cost is reported as zero
	python3 - "$1" <<'MUT'
import sys
p = sys.argv[1]
s = open(p).read()
old = '\t\t\t sdev->rows_total, sdev->rows_copied,\n\t\t\t div_u64(READ_ONCE(sdev->cursor_write_ns), 1000),\n\t\t\t READ_ONCE(sdev->cursor_write_ns));\n'
assert s.count(old) == 1, s.count(old)
open(p, 'w').write(s.replace(old, '\t\t\t sdev->rows_total, sdev->rows_copied);\n'))
MUT
}

control() {
	name=$1
	planted=$scratch/sm750_drm.c
	err=$scratch/stderr

	controls=$((controls + 1))
	cp "$source_file" "$planted"
	shift
	"$@" "$planted"
	if sh "$0" --single "$planted" >/dev/null 2>"$err"; then
		bad "planted control $name was not rejected"
	elif [ ! -s "$err" ]; then
		bad "planted control $name was rejected without a message"
	else
		printf 'negative control %s: rejected: %s\n' \
			"$name" "$(head -n 1 "$err")"
	fi
}

control snapshot-never-refreshed plant_snapshot_never_refreshed
control skip-without-vblank plant_skip_without_vblank
control skip-uncounted plant_skip_uncounted
control testcard-invalidation-removed plant_testcard_invalidation_removed
control wrong-buffer-compare plant_wrong_buffer_compare
control skip-when-different plant_skip_when_different
control partial-frame-skip plant_partial_frame_skip
control one-row-copy plant_one_row_copy
control row-compare-removed plant_row_compare_removed
control row-invalidation-removed plant_row_invalidation_removed
control row-counters-removed plant_row_counters_removed
control cursor-time-removed plant_cursor_time_removed

# The pristine copy must still pass, otherwise the controls prove nothing.
cp "$source_file" "$scratch/pristine.c"
if ! sh "$0" --single "$scratch/pristine.c" >/dev/null \
	2>"$scratch/pristine.err"; then
	bad "the unmutated copy was rejected: $(head -n 1 "$scratch/pristine.err")"
fi
printf 'negative control pristine: accepted\n'

[ "$fail" -eq 0 ] || exit 1
printf 'Identical-frame gate checks passed (%s assertions, %s planted controls)\n' \
	"$assertions" "$controls"

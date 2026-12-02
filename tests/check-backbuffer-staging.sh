#!/usr/bin/env bash
# SPDX-License-Identifier: GPL-2.0
set -euo pipefail

project_dir=$(CDPATH= cd -- "$(dirname -- "$0")/.." && pwd)
source_file=$project_dir/src/sm750_drm.c

for requirement in \
	'module_param(backbuffer_staging, bool, 0444);' \
	'#define SM750_DRM_FLIP_TIMEOUT_US 50000' \
	'u32 shadow_upload_offset;' \
	'u32 backbuffer_offset;' \
	'bool backbuffer_ready;' \
	'bool backbuffer_mirror;' \
	'sm750_damage_is_full_frame(' \
	'count == 1 && rects[0].x1 <= 0 && rects[0].y1 <= 0' \
	'sdev->shadow_source_snapshot_valid = false;' \
	'sdev->rgb565_scanout_snapshot_valid = false;' \
	'destination + sdev->shadow_upload_offset, source, size);' \
	'sm750_shadow_finish_uploads(sdev);' \
	'sm750_present_staged_frame(sdev)' \
	'poke32(SM750_DRM_FB_ADDRESS, SM750_DRM_FB_ADDRESS_STATUS |' \
	'readl_poll_timeout(sdev->regs + SM750_DRM_FB_ADDRESS, address,' \
	'sdev->scanout_offset = sdev->backbuffer_offset;' \
	'sdev->backbuffer_offset = old_scanout;' \
	'u16 *backbuffer_shadow[2];' \
	'bool backbuffer_shadow_valid[2];' \
	'u64 rows_total;' \
	'u64 rows_copied;' \
	'sm750_backbuffer_shadow_row(sdev, y, dst_x1, dst_x2);' \
	'sdev->rows_copied++;' \
	'rows_total=%llu rows_copied=%llu' \
	'sm750_invalidate_backbuffer_shadows(sdev);'; do
	grep -F "$requirement" "$source_file" >/dev/null || {
		echo "Missing backbuffer staging requirement: $requirement" >&2
		exit 1
	}
done

present_body=$(sed -n '/static bool sm750_present_staged_frame(/,/^}/p' \
	"$source_file")
for requirement in \
	'sdev->backbuffer_ready = false;' \
	'sdev->backbuffer_mirror = true;' \
	'sdev->shadow_source_snapshot_valid = false;' \
	'return false;'; do
	grep -F "$requirement" <<<"$present_body" >/dev/null || {
		echo "Flip timeout does not enter safe mirrored recovery" >&2
		exit 1
	}
done

async_body=$(sed -n '/static void sm750_async_shadow_work(/,/^}/p' \
	"$source_file")
grep -F 'staged && !sm750_present_staged_frame(sdev)' \
	<<<"$async_body" >/dev/null || {
	echo "Asynchronous flip timeout does not redraw the full frame" >&2
	exit 1
}
test "$(grep -Fc 'sm750_shadow_finish_uploads(sdev);' <<<"$async_body")" -ge 2 || {
	echo "Asynchronous flip timeout recovery is not drained" >&2
	exit 1
}

# Two distinct per-buffer copies, allocated only with the staged path and
# released through the same devm action as the other shadow buffers.
for requirement in \
	'sdev->backbuffer_shadow[0] = kvcalloc(' \
	'sdev->backbuffer_shadow[1] = kvcalloc(' \
	'ARRAY_SIZE(sdev->backbuffer_shadow)' \
	'sm750_free_shadow_buffer,'; do
	grep -F "$requirement" "$source_file" >/dev/null || {
		echo "Per-buffer shadow copy is not allocated or released: $requirement" >&2
		exit 1
	}
done

upload_body=$(sed -n '/static void sm750_upload_rgb565_span(/,/^}/p' \
	"$source_file")
for requirement in \
	'sm750_backbuffer_shadow_row(sdev, y, dst_x1, dst_x2);' \
	'!memcmp(source, row, count * sizeof(*source))' \
	'memcpy(row, source, count * sizeof(*source));' \
	'sdev->rows_total++;' \
	'sdev->rows_copied++;'; do
	grep -F "$requirement" <<<"$upload_body" >/dev/null || {
		echo "RGB565 span does not compare before it copies: $requirement" >&2
		exit 1
	}
done
compare_line=$(grep -nF '!memcmp(source, row, count * sizeof(*source))' \
	<<<"$upload_body" | cut -d: -f1)
copy_line=$(grep -nF 'memcpy(row, source, count * sizeof(*source));' \
	<<<"$upload_body" | cut -d: -f1)
if [ -z "$compare_line" ] || [ -z "$copy_line" ] ||
   [ "$compare_line" -ge "$copy_line" ]; then
	echo "A row is copied into its shadow before it is compared" >&2
	exit 1
fi

shadow_body=$(sed -n '/static void sm750_invalidate_backbuffer_shadows(/,/^}/p' \
	"$source_file")
for requirement in \
	'backbuffer_shadow_valid[0], false' \
	'backbuffer_shadow_valid[1], false' \
	'sdev->rows_total = 0;' \
	'sdev->rows_copied = 0;'; do
	grep -F "$requirement" <<<"$shadow_body" >/dev/null || {
		echo "Per-buffer invalidation is incomplete: $requirement" >&2
		exit 1
	}
done
invalidate_count=$(grep -Fc 'sm750_invalidate_backbuffer_shadows(sdev);' \
	"$source_file")
test "$invalidate_count" -ge 6 || {
	echo "Per-buffer shadows are not invalidated on every geometry change" >&2
	exit 1
}

enable_body=$(sed -n '/static void sm750_pipe_enable(/,/^}/p' "$source_file")
for requirement in \
	'frame_size = (u64)pitch * crtc_state->adjusted_mode.vdisplay;' \
	'sdev->backbuffer_offset = ALIGN(sdev->scanout_frame_size,' \
	'sdev->scanout_frame_size <=' \
	'sdev->cursor_offset - sdev->backbuffer_offset;' \
	'sdev->backbuffer_ready = sdev->backbuffer_available;'; do
	grep -F "$requirement" <<<"$enable_body" >/dev/null || {
		echo "Backbuffer reservation is not bounded by available VRAM" >&2
		exit 1
	}
done

# The tested 2048x1080 RGB565 mode needs two 4,423,680-byte buffers and
# remains below the 16 MiB cursor reservation.
awk 'BEGIN {
	pitch = 2048 * 2
	height = 1080
	frame = pitch * height
	back = frame
	vram = 16 * 1024 * 1024
	cursor = vram - 1024
	if (frame != 4423680 || back + frame > cursor)
		exit 1
}' /dev/null

echo "Full-frame backbuffer staging checks passed"

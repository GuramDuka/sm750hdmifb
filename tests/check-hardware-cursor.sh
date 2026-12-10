#!/usr/bin/env bash
# SPDX-License-Identifier: GPL-2.0
set -euo pipefail

project_dir=$(CDPATH= cd -- "$(dirname -- "$0")/.." && pwd)
source_file=$project_dir/src/sm750_drm.c
export TMPDIR=${TMPDIR:-/mega/tmp/sm750/tmp}

assertions=0
controls=0
fail=0

bad() {
	echo "Hardware cursor check failed: $*" >&2
	fail=1
}

# body_of FILE SIGNATURE: print the body of the function whose first line is
# SIGNATURE, up to the closing brace in column 1. A prototype line ends in a
# semicolon and must not start the body: sm750_mode_valid has one above its
# definition.
body_of() {
	awk -v sig="$2" 'index($0, sig) == 1 && $0 !~ /;[[:space:]]*$/ { in_fn = 1 }
		in_fn { print }
		in_fn && /^}/ { exit }' "$1"
}

for requirement in \
	'#define SM750_DRM_CURSOR_WIDTH 64' \
	'#define SM750_DRM_CURSOR_HEIGHT 64' \
	'module_param(disable_hardware_cursor, bool, 0444);' \
	'sdev->hardware_cursor = !disable_hardware_cursor;' \
	'struct drm_plane cursor_plane;' \
	'DRM_FORMAT_ARGB8888' \
	'DRM_PLANE_TYPE_CURSOR' \
	'DRM_GEM_SHADOW_PLANE_FUNCS' \
	'DRM_GEM_SHADOW_PLANE_HELPER_FUNCS' \
	'sdev->pipe.crtc.cursor = &sdev->cursor_plane;' \
	'drm->mode_config.cursor_width = SM750_DRM_CURSOR_WIDTH;' \
	'sm750_cursor_unpremultiply' \
	'sm750_cursor_palette' \
	'sm750_cursor_encode' \
	'bool cursor_image_valid;' \
	'bool rebuild_image;' \
	'state->fb != old_state->fb' \
	'state->fb_damage_clips != old_state->fb_damage_clips' \
	'output_width != sdev->cursor_encoded_width' \
	'if (rebuild_image) {' \
	'value << ((x & 3) * 2)' \
	'SM750_DRM_HWC_ADDRESS_ENABLE |' \
	'64x64 hardware cursor plane enabled with ARGB palette conversion' \
	'#include <drm/drm_blend.h>' \
	'drm_plane_create_blend_mode_property(&sdev->cursor_plane,' \
	'BIT(DRM_MODE_BLEND_PREMULTI)' \
	'bool cursor_committed_valid;' \
	'u32 cursor_committed_location;' \
	'bool cursor_committed_enabled;' \
	'u16 cursor_palette[3];' \
	'u64 cursor_location_writes;' \
	'u64 cursor_address_writes;' \
	'u32 cursor_pending_location;' \
	'bool cursor_pending_valid;' \
	'bool cursor_work_armed;' \
	'u64 cursor_writes_active;' \
	'u64 cursor_writes_blank;' \
	'u64 cursor_vblank_errors;' \
	'struct drm_vblank_work cursor_work;' \
	'sm750_cursor_work_cancel' \
	'sm750_cursor_work_fn' \
	'cursor_us=%llu cursor_ns=%llu'; do
	grep -F "$requirement" "$source_file" >/dev/null || {
		echo "Missing hardware-cursor requirement: $requirement" >&2
		exit 1
	}
	assertions=$((assertions + 1))
done

# The cursor plane advertises ARGB8888, so the DRM core requires a blend mode
# property (drm_mode_config_validate). The hardware has no plane-wide alpha, so
# exposing drm_plane_create_alpha_property would promise a blend the driver
# cannot perform - fail if it appears.
if grep -F 'drm_plane_create_alpha_property' "$source_file" >/dev/null; then
	echo "Cursor plane must not expose a plane alpha property" >&2
	exit 1
fi
assertions=$((assertions + 1))

awk '
function div_up(value, divisor) {
	return int((value + divisor - 1) / divisor)
}
BEGIN {
	packed = 1 * 4 + 2 * 16 + 3 * 64
	if (packed != 228)
		exit 1
	if (div_up(64 * 2048, 2464) != 54)
		exit 1
	if (int(1232 * 2048 / 2464) != 1024)
		exit 1
	if (248 * 256 + 252 * 8 + int(255 / 8) != 65535)
		exit 1
}
' /dev/null
assertions=$((assertions + 1))

# The cursor_debug parameter is diagnostic only: it must default to off, read
# and log the plane state, and never write a state field. check_cursor_debug()
# is also run against mutated copies below; each mutation must be rejected.
check_cursor_debug() {
	local file=$1
	local f=0
	local body fmt token new_code
	local work trace_line from guard

	probe() {
		if ! grep -F -- "$1" "$file" >/dev/null; then
			echo "Missing cursor-debug requirement in $file: $1" >&2
			f=1
		fi
		assertions=$((assertions + 1))
	}

	probe 'static bool cursor_debug;'
	if grep -F 'static bool cursor_debug = true;' "$file" >/dev/null; then
		echo "cursor_debug must be false by default in $file" >&2
		f=1
	fi
	assertions=$((assertions + 1))
	probe 'module_param(cursor_debug, bool, 0644);'
	probe 'MODULE_PARM_DESC(cursor_debug,'
	probe '"Log cursor plane atomic check state and the per-write trace (default off)"'

	body=$(body_of "$file" \
		'static void sm750_cursor_debug_check(struct drm_plane *plane,')
	if [ -z "$body" ]; then
		echo "Missing sm750_cursor_debug_check body in $file" >&2
		f=1
	fi
	assertions=$((assertions + 1))
	# Stop at the line that closes the format literal (\n"), so the tokens
	# are checked in the format string and not in the pr_info arguments.
	fmt=$(printf '%s\n' "$body" |
		awk '/pr_info\(/ { in_fmt = 1 } in_fmt { print } in_fmt && /\\n"/ { exit }')
	for token in x1 y1 x2 y2 dst visible ret; do
		if ! printf '%s\n' "$fmt" | grep -F -- "$token" >/dev/null; then
			echo "Cursor-debug log format lacks token $token in $file" >&2
			f=1
		fi
		assertions=$((assertions + 1))
	done
	if ! printf '%s\n' "$fmt" | grep -F -- 'decoded' >/dev/null; then
		echo "Cursor-debug log format lacks the decoded source in $file" >&2
		f=1
	fi
	assertions=$((assertions + 1))

	# The per-write trace line must obey the same parameter as the
	# atomic-check line: with cursor_debug off (the default) a Plasma session
	# must emit no "cursor write:" line at all. The guard has to sit on the
	# pr_info itself, within three lines above it.
	work=$(body_of "$file" "static void sm750_cursor_work_fn")
	trace_line=$(grep -n -F 'pr_info("cursor write:' <<<"$work" |
		head -n 1 | cut -d: -f1) || true
	guard=""
	if [ -n "$trace_line" ] && [ "$trace_line" -gt 1 ]; then
		from=$((trace_line - 3))
		if [ "$from" -lt 1 ]; then
			from=1
		fi
		guard=$(printf '%s\n' "$work" |
			sed -n "${from},$((trace_line - 1))p")
	fi
	if ! grep -F 'if (cursor_debug) {' <<<"$guard" >/dev/null; then
		echo "The cursor write trace line is not gated by cursor_debug in $file" >&2
		f=1
	fi
	assertions=$((assertions + 1))

	probe 'static struct sm750_cursor_debug_state cursor_debug_last;'
	probe 'static struct sm750_cursor_debug_update_state cursor_debug_update_last;'
	probe 'cursor_debug_last.x1 == state->src.x1'
	probe 'cursor_debug_last.ret == ret'
	probe 'cursor_debug_last.valid = false;'
	probe 'cursor_debug_update_last.valid = false;'
	probe 'cursor update: src width='
	probe '" (before HWC_ADDRESS poke)\n"'

	new_code=$(
		body_of "$file" \
			'static void sm750_cursor_debug_check(struct drm_plane *plane,'
		body_of "$file" \
			'static void sm750_cursor_debug_update(unsigned int width, unsigned int height,'
		body_of "$file" \
			'static int sm750_cursor_atomic_check(struct drm_plane *plane,'
		body_of "$file" \
			'static void sm750_cursor_atomic_update(struct drm_plane *plane,'
	)
	if printf '%s\n' "$new_code" |
		grep -Eq 'state->[A-Za-z0-9_.]*[[:space:]]*[-+*/]?=[^=]'; then
		echo "Cursor-debug code assigns a plane state field in $file" >&2
		f=1
	fi
	assertions=$((assertions + 1))

	return "$f"
}

check_cursor_debug "$source_file" || exit 1

# The framebuffer floor is 1: the compositor allocates each layer buffer at its
# targetRect size and the cursor layer is 24..64 px, so a 320x200 floor makes
# the cursor framebuffer AddFB2 fail with EINVAL and the cursor plane is never
# enabled. The display minimum stays in sm750_mode_valid, which must reject a
# sub-320x200 mode before the lowered framebuffer floor can admit it.
# Returns nonzero and names the defect in $file.
check_framebuffer_floor() {
	local file=$1
	local f=0 body guard hmin vmin after

	probe_floor() {
		if ! grep -F -- "$1" "$file" >/dev/null; then
			echo "Missing framebuffer-floor requirement in $file: $1" >&2
			f=1
		fi
		assertions=$((assertions + 1))
	}

	probe_floor 'drm->mode_config.min_width = 1;'
	probe_floor 'drm->mode_config.min_height = 1;'
	# The negative control: a restored 320/200 floor re-breaks the cursor fb.
	if grep -E 'drm->mode_config\.min_(width|height) = (320|200);' "$file" >/dev/null; then
		echo "Framebuffer floor restored to 320/200 in $file" >&2
		f=1
	fi
	assertions=$((assertions + 1))

	body=$(body_of "$file" 'sm750_mode_valid(')
	guard=$(printf '%s\n' "$body" |
		grep -E 'if \(mode->hdisplay < [0-9]+ \|\| mode->vdisplay < [0-9]+\)')
	hmin=$(printf '%s\n' "$guard" | sed -E 's/.*hdisplay < ([0-9]+).*/\1/')
	vmin=$(printf '%s\n' "$guard" | sed -E 's/.*vdisplay < ([0-9]+).*/\1/')
	if [ "$hmin" != 320 ] || [ "$vmin" != 200 ]; then
		echo "sm750_mode_valid does not reject sub-320x200 modes in $file" >&2
		f=1
	fi
	assertions=$((assertions + 1))
	after=$(printf '%s\n' "$body" |
		awk '/if \(mode->hdisplay < [0-9]+ \|\| mode->vdisplay < [0-9]+\)/ {
			if (getline > 0) print
			exit
		}')
	if [ "$(printf '%s\n' "$after" | tr -d '[:space:]')" != 'returnMODE_BAD;' ]; then
		echo "sm750_mode_valid minimum guard does not return MODE_BAD in $file" >&2
		f=1
	fi
	assertions=$((assertions + 1))
	# Evaluate that guard for the boundary cases the cursor fbs must not open:
	# 319x200 and 320x199 reject, 320x200 and 1920x1080 still accept.
	awk -v hmin="$hmin" -v vmin="$vmin" 'BEGIN {
		if (!((319 < hmin) || (200 < vmin))) exit 1
		if (!((320 < hmin) || (199 < vmin))) exit 1
		if ((320 < hmin) || (200 < vmin)) exit 1
		if ((1920 < hmin) || (1080 < vmin)) exit 1
	}' || {
		echo "sm750_mode_valid minimum guard does not reject 319x200/320x199 and accept 320x200/1920x1080 in $file" >&2
		f=1
	}
	assertions=$((assertions + 1))

	return "$f"
}

check_framebuffer_floor "$source_file" || exit 1

# The sprite fetch must stop before the image or the palette is written, and
# the enable word must be the last write: there is no double buffering, so a
# write into a sprite that a scanout may be fetching tears it.
check_cursor_rebuild_order() {
	local f=$1
	local body
	local work
	local address_off
	local image
	local palette
	local location
	local enable
	local probe
	local guarded

	body=$(body_of "$f" "static void sm750_cursor_atomic_update")
	if [ -z "$body" ]; then
		echo "Missing sm750_cursor_atomic_update in $f" >&2
		return 1
	fi
	work=$(body_of "$f" "static void sm750_cursor_work_fn")
	if [ -z "$work" ]; then
		echo "Missing sm750_cursor_work_fn in $f" >&2
		return 1
	fi

	# The image rebuild stops the fetch, copies the sprite and rewrites the
	# palette, and it stays in the commit path; the location and the enable
	# word are written by the vblank work.
	address_off=$(grep -n -F 'poke32(SM750_DRM_HWC_ADDRESS, 0);' <<<"$body" |
		head -n 1 | cut -d: -f1)
	image=$(grep -n -F 'memcpy_toio(sdev->vram + sdev->cursor_offset' <<<"$body" |
		head -n 1 | cut -d: -f1)
	palette=$(grep -n -F 'poke32(SM750_DRM_HWC_COLOR_12,' <<<"$body" |
		head -n 1 | cut -d: -f1)
	location=$(grep -n -F 'poke32(SM750_DRM_HWC_LOCATION, location);' <<<"$work" |
		head -n 1 | cut -d: -f1)
	enable=$(grep -n -F 'SM750_DRM_HWC_ADDRESS_ENABLE |' <<<"$work" |
		head -n 1 | cut -d: -f1)

	for probe in address_off image palette location enable; do
		if [ -z "${!probe}" ]; then
			echo "Missing cursor rebuild write in $f: $probe" >&2
			return 1
		fi
		assertions=$((assertions + 1))
	done

	if [ "$address_off" -ge "$image" ] || [ "$image" -ge "$palette" ]; then
		echo "Cursor rebuild writes out of order in $f: address=0@$address_off image@$image palette@$palette" >&2
		return 1
	fi
	assertions=$((assertions + 1))

	if [ "$location" -ge "$enable" ]; then
		echo "Cursor commit writes out of order in $f: location@$location enable@$enable" >&2
		return 1
	fi
	assertions=$((assertions + 1))

	# The palette must not be rewritten by an image rebuild, or the two
	# registers would change on every new frame with the image.
	guarded=$(awk '/if \(rebuild_image\) \{/ { in_block = 1 } in_block { print } in_block && /^\t\}/ { exit }' <<<"$body")
	if grep -F 'poke32(SM750_DRM_HWC_COLOR_12,' <<<"$guarded" >/dev/null; then
		echo "Palette is written inside the image rebuild block in $f" >&2
		return 1
	fi
	assertions=$((assertions + 1))

	return 0
}

# A rebuilt image needs the palette that belongs to it, and a bind after a
# disable needs the cached palette without re-uploading the image.
check_cursor_palette_rewrite() {
	local f=$1
	local body

	body=$(body_of "$f" "static void sm750_cursor_atomic_update")
	if [ -z "$body" ]; then
		echo "Missing sm750_cursor_atomic_update in $f" >&2
		return 1
	fi
	if ! grep -F 'rewrite_palette = rebuild_image || !sdev->cursor_committed_valid;' <<<"$body" >/dev/null; then
		echo "Palette rewrite must follow the image rebuild or a lost commit cache in $f" >&2
		return 1
	fi
	assertions=$((assertions + 1))
	if ! grep -F 'if (rewrite_palette) {' <<<"$body" >/dev/null; then
		echo "Missing rewrite_palette guard in $f" >&2
		return 1
	fi
	assertions=$((assertions + 1))
	if ! grep -F 'memcpy(sdev->cursor_palette, palette, sizeof(sdev->cursor_palette));' <<<"$body" >/dev/null; then
		echo "The committed palette must be cached so a re-bind keeps it in $f" >&2
		return 1
	fi
	assertions=$((assertions + 1))

	return 0
}

# The wobble: the compositor commits every frame and the cursor has no double
# buffer, so an unchanged commit must not touch HWC_LOCATION or HWC_ADDRESS at
# all - not even the enable word.
check_cursor_commit_cache() {
	local f=$1
	local body
	local work
	local guarded

	body=$(body_of "$f" "static void sm750_cursor_atomic_update")
	if [ -z "$body" ]; then
		echo "Missing sm750_cursor_atomic_update in $f" >&2
		return 1
	fi
	work=$(body_of "$f" "static void sm750_cursor_work_fn")
	if [ -z "$work" ]; then
		echo "Missing sm750_cursor_work_fn in $f" >&2
		return 1
	fi
	if ! grep -F 'write_location = !sdev->cursor_committed_valid ||' <<<"$body" >/dev/null; then
		echo "LOCATION write is not gated on the commit cache in $f" >&2
		return 1
	fi
	assertions=$((assertions + 1))
	if ! grep -F 'location != sdev->cursor_committed_location;' <<<"$body" >/dev/null; then
		echo "LOCATION is not compared with the cached location in $f" >&2
		return 1
	fi
	assertions=$((assertions + 1))
	if ! grep -F 'write_address = !sdev->cursor_committed_valid ||' <<<"$body" >/dev/null; then
		echo "ADDRESS write is not gated on the commit cache in $f" >&2
		return 1
	fi
	assertions=$((assertions + 1))
	if ! grep -F '!sdev->cursor_committed_enabled;' <<<"$body" >/dev/null; then
		echo "ADDRESS enable word is not compared with the cached state in $f" >&2
		return 1
	fi
	assertions=$((assertions + 1))

	guarded=$(awk '/if \(write_location \|\| write_address\) \{/ { in_guard = 1 } in_guard { print } in_guard && /^\t\}/ { exit }' <<<"$body")
	if grep -F 'poke32(SM750_DRM_HWC_LOCATION,' <<<"$guarded" >/dev/null ||
		grep -F 'SM750_DRM_HWC_ADDRESS_ENABLE |' <<<"$guarded" >/dev/null; then
		echo "The commit path must not poke the cursor registers in $f" >&2
		return 1
	fi
	if ! grep -F 'sdev->cursor_pending_location = location;' <<<"$guarded" >/dev/null ||
		! grep -F 'sdev->cursor_pending_valid = true;' <<<"$guarded" >/dev/null; then
		echo "The commit path must publish a pending cursor location in $f" >&2
		return 1
	fi
	assertions=$((assertions + 1))

	guarded=$(awk '/if \(write_location \|\| write_address\) \{/ { in_guard = 1 } in_guard { print } in_guard && /^\t\}/ { exit }' <<<"$work")
	if ! grep -F 'poke32(SM750_DRM_HWC_LOCATION, location);' <<<"$guarded" >/dev/null ||
		! grep -F 'SM750_DRM_HWC_ADDRESS_ENABLE |' <<<"$guarded" >/dev/null; then
		echo "LOCATION and ADDRESS pokes must both sit inside the vblank change guard in $f" >&2
		return 1
	fi
	assertions=$((assertions + 1))
	if ! grep -F 'sdev->cursor_committed_location = location;' <<<"$work" >/dev/null ||
		! grep -F 'sdev->cursor_committed_enabled = true;' <<<"$work" >/dev/null; then
		echo "The commit cache is not updated after the vblank write in $f" >&2
		return 1
	fi
	assertions=$((assertions + 1))
	# The write count is observable from the log only with cursor_debug=1;
	# with the default parameter both a stationary and a moving pointer leave
	# the log silent while the counters still advance.
	if ! grep -F 'pr_info("cursor write:' <<<"$work" >/dev/null; then
		echo "Missing cursor write diagnostic line in $f" >&2
		return 1
	fi
	assertions=$((assertions + 1))

	return 0
}

# Disable stops the fetch only: the VRAM block, the palette and
# cursor_image_valid survive, so a re-bind does not copy 1024 bytes again.
check_cursor_disable_keeps_image() {
	local f=$1
	local body

	body=$(body_of "$f" "static void sm750_cursor_atomic_disable")
	if [ -z "$body" ]; then
		echo "Missing sm750_cursor_atomic_disable in $f" >&2
		return 1
	fi
	if grep -F 'cursor_image_valid' <<<"$body" >/dev/null; then
		echo "Cursor disable must not clear cursor_image_valid in $f" >&2
		return 1
	fi
	assertions=$((assertions + 1))
	if ! grep -F 'sm750_cursor_disable_locked(sdev);' <<<"$body" >/dev/null; then
		echo "Cursor disable must stop the fetch in $f" >&2
		return 1
	fi
	assertions=$((assertions + 1))

	return 0
}

# ddk750_init_hw() resets the chip, so the cache no longer describes the
# registers and the next commit must rebuild and rewrite everything.
check_cursor_reset_invalidates_cache() {
	local f=$1
	local body

	body=$(body_of "$f" "static int sm750_hw_init")
	if [ -z "$body" ]; then
		echo "Missing sm750_hw_init in $f" >&2
		return 1
	fi
	if ! grep -F 'ddk750_init_hw(&init);' <<<"$body" >/dev/null; then
		echo "Missing ddk750_init_hw call in $f" >&2
		return 1
	fi
	assertions=$((assertions + 1))
	if ! grep -F 'sdev->cursor_committed_valid = false;' <<<"$body" >/dev/null ||
		! grep -F 'sdev->cursor_image_valid = false;' <<<"$body" >/dev/null; then
		echo "A chip reset must invalidate the cursor commit cache and the image in $f" >&2
		return 1
	fi
	assertions=$((assertions + 1))

	return 0
}

# The staging line keeps cursor_us as it was and adds the raw nanosecond value,
# because the hardware write is sub-microsecond and cursor_us prints 0.
check_cursor_staging_ns() {
	local f=$1

	if ! grep -F 'cursor_us=%llu cursor_ns=%llu' "$f" >/dev/null; then
		echo "Staging line must report cursor_ns after cursor_us in $f" >&2
		return 1
	fi
	assertions=$((assertions + 1))
	if ! grep -F 'div_u64(READ_ONCE(sdev->cursor_write_ns), 1000)' "$f" >/dev/null; then
		echo "cursor_us must stay the truncated microsecond value in $f" >&2
		return 1
	fi
	assertions=$((assertions + 1))
	if ! grep -F 'READ_ONCE(sdev->cursor_write_ns),' "$f" >/dev/null; then
		echo "cursor_ns must be the untruncated write duration in $f" >&2
		return 1
	fi
	assertions=$((assertions + 1))

	return 0
}

# Palette policy: low-alpha shadow samples must not win a slot, and no two
# slots may hold the same word unless a slot was deliberately dropped.
check_cursor_palette_policy() {
	local f=$1
	local body

	body=$(body_of "$f" "static void sm750_cursor_palette")
	if [ -z "$body" ]; then
		echo "Missing sm750_cursor_palette in $f" >&2
		return 1
	fi
	if ! grep -F 'if (alpha < 64)' <<<"$body" >/dev/null; then
		echo "Palette must ignore low-alpha shadow samples in $f" >&2
		return 1
	fi
	assertions=$((assertions + 1))
	if ! grep -F 'sample = (u64)alpha * alpha;' <<<"$body" >/dev/null; then
		echo "Palette must weight samples by alpha squared in $f" >&2
		return 1
	fi
	assertions=$((assertions + 1))
	if ! grep -F 'weight[i] * 8 < heaviest' <<<"$body" >/dev/null; then
		echo "Palette must drop a bin holding under one eighth of the heaviest weight in $f" >&2
		return 1
	fi
	assertions=$((assertions + 1))
	if ! grep -F 'palette[i] != palette[j]' <<<"$body" >/dev/null; then
		echo "Palette must collapse two bins that quantise to one RGB565 word in $f" >&2
		return 1
	fi
	assertions=$((assertions + 1))
	if ! grep -F 'three colours is the hardware ceiling' "$f" >/dev/null; then
		echo "The three-colour hardware ceiling must be stated in $f" >&2
		return 1
	fi
	assertions=$((assertions + 1))

	return 0
}

# Alpha contract: no per-pixel alpha exists, so alpha below 128 is transparent
# and only the 128..255 band may dither, on a 2x2 matrix.
check_cursor_alpha_contract() {
	local f=$1
	local body

	body=$(body_of "$f" "static void sm750_cursor_encode")
	if [ -z "$body" ]; then
		echo "Missing sm750_cursor_encode in $f" >&2
		return 1
	fi
	if ! grep -F 'static const u8 alpha_dither[4]' <<<"$body" >/dev/null; then
		echo "The dither matrix must be 2x2 in $f" >&2
		return 1
	fi
	assertions=$((assertions + 1))
	if ! grep -F 'if (alpha < 128)' <<<"$body" >/dev/null; then
		echo "Alpha below 128 must be transparent in $f" >&2
		return 1
	fi
	assertions=$((assertions + 1))
	if ! grep -F 'alpha < 128 + alpha_dither[((y & 1) << 1) | (x & 1)] * 32' <<<"$body" >/dev/null; then
		echo "Only the 128..255 band may dither, on a 2x2 matrix, in $f" >&2
		return 1
	fi
	assertions=$((assertions + 1))
	if grep -F 'alpha_dither[((y & 3) << 2) | (x & 3)]' "$f" >/dev/null; then
		echo "The 4x4 dither that forced the ring opaque is still present in $f" >&2
		return 1
	fi
	assertions=$((assertions + 1))

	return 0
}

# Host fixture: replay the palette and alpha rules on a real cursor theme image
# so the numbers are measured without a display.  Skipped, visibly, when the
# theme is not installed; the encoded buffer the compositor hands the driver is
# not captured, so this is the theme image at nominal size.
check_cursor_fixture() {
	local fixture=/usr/share/icons/breeze_cursors/cursors/default

	if [ ! -f "$fixture" ]; then
		echo "Cursor fixture skipped: $fixture not installed"
		return 0
	fi
	python3 - "$fixture" <<'PY' || return 1
import struct
import sys

path = sys.argv[1]
data = open(path, "rb").read()
magic, header, version, ntoc = struct.unpack_from("<IIII", data, 0)
if magic != 0x72756358:
    sys.exit("cursor fixture: not an Xcursor file")

chunks = []
for i in range(ntoc):
    ctype, subtype, pos = struct.unpack_from("<III", data, header + i * 12)
    if ctype != 0xfffd0002:
        continue
    hdr, ctype2, subtype2, ver, w, h, xhot, yhot, delay = struct.unpack_from(
        "<9I", data, pos)
    pixels = struct.unpack_from("<%dI" % (w * h), data, pos + 36)
    chunks.append((w, h, pixels))

if not chunks:
    sys.exit("cursor fixture: no image chunks")


def rgb565(r, g, b):
    return ((r & 0xF8) << 8) | ((g & 0xFC) << 3) | (b >> 3)


def unpremultiply(p):
    a = p >> 24
    r = (p >> 16) & 0xFF
    g = (p >> 8) & 0xFF
    b = p & 0xFF
    if a and a < 255:
        r = min(255, (r * 255 + a // 2) // a)
        g = min(255, (g * 255 + a // 2) // a)
        b = min(255, (b * 255 + a // 2) // a)
    return a, r, g, b


def mean(sums, weight):
    return [(s + weight // 2) // weight for s in sums]


def old_palette(pixels):
    sums = [[0, 0, 0] for _ in range(3)]
    weight = [0, 0, 0]
    for p in pixels:
        a, r, g, b = unpremultiply(p)
        if not a:
            continue
        i = min(((77 * r + 150 * g + 29 * b) >> 8) // 86, 2)
        sums[i][0] += r * a
        sums[i][1] += g * a
        sums[i][2] += b * a
        weight[i] += a
    out = [0x0000, 0x7BEF, 0xFFFF]
    for i in range(3):
        if weight[i]:
            out[i] = rgb565(*mean(sums[i], weight[i]))
    return out


def new_palette(pixels):
    sums = [[0, 0, 0] for _ in range(3)]
    weight = [0, 0, 0]
    for p in pixels:
        a, r, g, b = unpremultiply(p)
        if a < 64:
            continue
        i = min(((77 * r + 150 * g + 29 * b) >> 8) // 86, 2)
        s = a * a
        sums[i][0] += r * s
        sums[i][1] += g * s
        sums[i][2] += b * s
        weight[i] += s
    heaviest = max(weight)
    kept = [False, False, False]
    out = [0, 0, 0]
    for i in range(3):
        if not weight[i] or weight[i] * 8 < heaviest:
            continue
        out[i] = rgb565(*mean(sums[i], weight[i]))
        kept[i] = True
    for i in range(3):
        for j in range(i + 1, 3):
            if not kept[i] or not kept[j] or out[i] != out[j]:
                continue
            if weight[i] >= weight[j]:
                kept[j] = False
            else:
                kept[i] = False
    order = [i for i in range(3) if kept[i]]
    for i in range(3):
        if kept[i]:
            continue
        if not order:
            out[i] = 0xFFFF if i == 2 else 0x0000
            continue
        nearest = order[0]
        for j in order[1:]:
            if abs(j - i) < abs(nearest - i):
                nearest = j
        out[i] = out[nearest]
    return out, order


def touches_transparency(pixels, w, h, x, y):
    if x > 0 and (pixels[y * w + x - 1] >> 24) == 0:
        return True
    if x + 1 < w and (pixels[y * w + x + 1] >> 24) == 0:
        return True
    if y > 0 and (pixels[(y - 1) * w + x] >> 24) == 0:
        return True
    if y + 1 < h and (pixels[(y + 1) * w + x] >> 24) == 0:
        return True
    return False


fails = []
big_w, big_h, big_pixels = max(chunks, key=lambda c: c[0] * c[1])
old = old_palette(big_pixels)
new, kept = new_palette(big_pixels)

if 0x6000 <= new[1] <= 0x9000:
    fails.append("middle colour %#06x is still an opaque mid grey" % new[1])
if 0x6000 <= old[1] <= 0x9000:
    old_note = "reproduces"
else:
    old_note = "differs from"
if len({new[i] for i in kept}) != len(kept):
    fails.append("two kept palette slots hold the same RGB565 word")

small_w, small_h, small_pixels = min(chunks, key=lambda c: abs(c[0] - 24))
visible = 0
antialiased = 0
touching = 0
old_ring = 0
new_ring = 0
old_violations = 0
new_violations = 0
nonpremultiplied = 0
dither = (0, 8, 2, 10, 12, 4, 14, 6, 3, 11, 1, 9, 15, 7, 13, 5)


def old_opaque(a, y, x):
    return a > dither[((y & 3) << 2) | (x & 3)] * 16


def new_opaque(a, y, x):
    return a >= 128 and (a == 255 or
                         a >= 128 + ((0, 2, 1, 3)[((y & 1) << 1) | (x & 1)]) * 32)


for y in range(small_h):
    for x in range(small_w):
        pixel = small_pixels[y * small_w + x]
        a, r, g, b = unpremultiply(pixel)
        # The unpremultiply assumption is about the source word, not the
        # recovered channels, so compare the raw channels against alpha.
        raw = max((pixel >> 16) & 0xFF, (pixel >> 8) & 0xFF, pixel & 0xFF)
        if a:
            visible += 1
            if raw > a:
                nonpremultiplied += 1
        if 0 < a < 255:
            antialiased += 1
            if touches_transparency(small_pixels, small_w, small_h, x, y):
                touching += 1
                if old_opaque(a, y, x):
                    old_ring += 1
                if new_opaque(a, y, x):
                    new_ring += 1
        # The contract measured in diagnosis.md: no pixel whose source alpha is
        # below 128 may encode as an opaque sprite pixel.
        if 0 < a < 128:
            if old_opaque(a, y, x):
                old_violations += 1
            if new_opaque(a, y, x):
                new_violations += 1

if new_violations:
    fails.append("%d pixels with source alpha < 128 still encode as opaque"
                 % new_violations)
if not old_violations:
    fails.append("fixture no longer exercises the alpha contract")
if nonpremultiplied:
    fails.append("%d source pixels have max(r,g,b) > alpha; re-derive the "
                 "unpremultiply assumption" % nonpremultiplied)

print("cursor fixture %dx%d: old mid %#06x (%s the 0x738e defect), new %s"
      % (big_w, big_h, old[1], old_note,
         " ".join("%#06x" % v for v in new)))
print("cursor fixture %dx%d: %d visible, %d antialiased, %d touching "
      "transparency, ring opaque old %d new %d, alpha<128 opaque old %d new %d, "
      "non-premultiplied %d"
      % (small_w, small_h, visible, antialiased, touching, old_ring,
         new_ring, old_violations, new_violations, nonpremultiplied))

if fails:
    for line in fails:
        print("cursor fixture: " + line, file=sys.stderr)
    sys.exit(1)
PY
	assertions=$((assertions + 1))

	return 0
}

# The sprite fetch has no double buffer, so a location write that lands during
# active scanout makes the frame draw the sprite at the old offset above the
# write and the new offset below it.  The commit path therefore only publishes
# the newest location and arms one vblank work; the work writes it once.
check_cursor_vblank_deferral() {
	local f=$1
	local body
	local work
	local cancel
	local disable
	local pipe_disable
	local remove
	local location
	local wmb
	local enable
	local off

	body=$(body_of "$f" "static void sm750_cursor_atomic_update")
	if [ -z "$body" ]; then
		echo "Missing sm750_cursor_atomic_update in $f" >&2
		return 1
	fi
	if grep -F 'poke32(SM750_DRM_HWC_LOCATION,' <<<"$body" >/dev/null ||
		grep -F 'SM750_DRM_HWC_ADDRESS_ENABLE |' <<<"$body" >/dev/null; then
		echo "The commit path still pokes the cursor registers in $f" >&2
		return 1
	fi
	assertions=$((assertions + 1))

	work=$(body_of "$f" "static void sm750_cursor_work_fn")
	if [ -z "$work" ]; then
		echo "Missing sm750_cursor_work_fn in $f" >&2
		return 1
	fi
	if ! grep -F 'poke32(SM750_DRM_HWC_LOCATION, location);' <<<"$work" >/dev/null ||
		! grep -F 'SM750_DRM_HWC_ADDRESS_ENABLE |' <<<"$work" >/dev/null; then
		echo "The vblank work does not write the cursor in $f" >&2
		return 1
	fi
	assertions=$((assertions + 1))

	location=$(grep -n -F 'poke32(SM750_DRM_HWC_LOCATION, location);' <<<"$work" |
		head -n 1 | cut -d: -f1)
	wmb=$(grep -n -F 'wmb();' <<<"$work" | head -n 1 | cut -d: -f1)
	enable=$(grep -n -F 'SM750_DRM_HWC_ADDRESS_ENABLE |' <<<"$work" |
		head -n 1 | cut -d: -f1)
	if [ -z "$location" ] || [ -z "$wmb" ] || [ -z "$enable" ] ||
		[ "$location" -ge "$wmb" ] || [ "$wmb" -ge "$enable" ]; then
		echo "The vblank work does not order LOCATION before the enable word in $f" >&2
		return 1
	fi
	assertions=$((assertions + 1))

	if ! grep -F 'if (vdisplay && line < vdisplay)' <<<"$work" >/dev/null ||
		! grep -F 'sdev->cursor_writes_active++;' <<<"$work" >/dev/null ||
		! grep -F 'sdev->cursor_writes_blank++;' <<<"$work" >/dev/null; then
		echo "The vblank work cannot tell a blanking-side write from a scanout one in $f" >&2
		return 1
	fi
	assertions=$((assertions + 1))

	if [ "$(grep -c -F 'pr_info("cursor write:' <<<"$work")" -ne 1 ] ||
		! grep -F 'active=%llu blank=%llu errors=%llu' <<<"$work" >/dev/null; then
		echo "The cursor write diagnostic line does not report the deferral counters in $f" >&2
		return 1
	fi
	assertions=$((assertions + 1))

	if ! grep -F 'sdev->cursor_pending_location = location;' <<<"$body" >/dev/null ||
		! grep -F 'sdev->cursor_pending_valid = true;' <<<"$body" >/dev/null; then
		echo "The commit path does not publish the pending cursor location in $f" >&2
		return 1
	fi
	assertions=$((assertions + 1))

	if ! grep -F 'if (!sdev->cursor_work_armed) {' <<<"$body" >/dev/null ||
		! grep -F 'drm_vblank_work_schedule(' <<<"$body" >/dev/null ||
		! grep -F '&sdev->cursor_work,' <<<"$body" >/dev/null ||
		! grep -F 'drm_crtc_vblank_count(&sdev->pipe.crtc) + 1' <<<"$body" >/dev/null; then
		echo "The commit path does not arm the one-shot vblank work in $f" >&2
		return 1
	fi
	assertions=$((assertions + 1))

	if ! grep -F 'sdev->cursor_vblank_errors++;' <<<"$body" >/dev/null; then
		echo "A failed vblank arm is not counted instead of poked in $f" >&2
		return 1
	fi
	assertions=$((assertions + 1))

	# Coalescing: consume the pending flag once and schedule only while no
	# work is armed, so N commits before one vblank produce one write.
	if ! grep -F 'if (!sdev->cursor_pending_valid || !sdev->cursor_work_armed) {' <<<"$work" >/dev/null ||
		! grep -F 'sdev->cursor_pending_valid = false;' <<<"$work" >/dev/null ||
		! grep -F 'sdev->cursor_work_armed = false;' <<<"$work" >/dev/null; then
		echo "The vblank work is not a one-shot consumer in $f" >&2
		return 1
	fi
	assertions=$((assertions + 1))

	# The work only writes when the composed location differs from the value
	# the device already has; otherwise an idle pointer would still be poked.
	if ! grep -F 'location != sdev->cursor_committed_location;' <<<"$work" >/dev/null; then
		echo "The vblank work does not compare the pending location with the committed one in $f" >&2
		return 1
	fi
	assertions=$((assertions + 1))

	# The enable word is rewritten only when the cursor is not enabled;
	# otherwise an idle pointer would still restart the fetch.
	if ! grep -F 'write_address = !sdev->cursor_committed_valid ||' <<<"$work" >/dev/null ||
		! grep -F '!sdev->cursor_committed_enabled;' <<<"$work" >/dev/null; then
		echo "The vblank work does not gate the enable word on the committed state in $f" >&2
		return 1
	fi
	assertions=$((assertions + 1))

	cancel=$(body_of "$f" "static void sm750_cursor_work_cancel")
	if [ -z "$cancel" ]; then
		echo "Missing sm750_cursor_work_cancel in $f" >&2
		return 1
	fi
	if ! grep -F 'drm_vblank_work_cancel_sync(&sdev->cursor_work);' <<<"$cancel" >/dev/null ||
		! grep -F 'sdev->cursor_pending_valid = false;' <<<"$cancel" >/dev/null ||
		! grep -F 'sdev->cursor_work_armed = false;' <<<"$cancel" >/dev/null; then
		echo "Cursor work cancellation leaves pending state behind in $f" >&2
		return 1
	fi
	assertions=$((assertions + 1))

	if ! grep -F 'if (was_armed)' <<<"$cancel" >/dev/null ||
		! grep -F 'drm_crtc_vblank_put(&sdev->pipe.crtc);' <<<"$cancel" >/dev/null; then
		echo "Cursor work cancellation does not release the vblank reference in $f" >&2
		return 1
	fi
	assertions=$((assertions + 1))

	disable=$(body_of "$f" "static void sm750_cursor_atomic_disable")
	if [ -z "$disable" ] ||
		! grep -F 'sm750_cursor_work_cancel(sdev);' <<<"$disable" >/dev/null; then
		echo "Cursor atomic_disable does not cancel the vblank work in $f" >&2
		return 1
	fi
	assertions=$((assertions + 1))

	pipe_disable=$(body_of "$f" "static void sm750_pipe_disable(")
	if [ -z "$pipe_disable" ] ||
		! grep -F 'sm750_cursor_work_cancel(sdev);' <<<"$pipe_disable" >/dev/null; then
		echo "CRTC disable does not cancel the cursor vblank work in $f" >&2
		return 1
	fi
	assertions=$((assertions + 1))

	# The vblank work waits on an absolute count, so it has to be cancelled
	# before drm_crtc_vblank_off(): a later arm would never be met.
	off=$(grep -n -F 'drm_crtc_vblank_off(&pipe->crtc);' <<<"$pipe_disable" |
		head -n 1 | cut -d: -f1)
	location=$(grep -n -F 'sm750_cursor_work_cancel(sdev);' <<<"$pipe_disable" |
		head -n 1 | cut -d: -f1)
	if [ -z "$off" ] || [ -z "$location" ] || [ "$location" -ge "$off" ]; then
		echo "CRTC disable does not cancel the cursor work before vblank_off in $f" >&2
		return 1
	fi
	assertions=$((assertions + 1))

	remove=$(body_of "$f" "static void sm750_pci_remove")
	if [ -z "$remove" ] ||
		! grep -F 'sm750_cursor_work_cancel(sdev);' <<<"$remove" >/dev/null; then
		echo "sm750_pci_remove does not cancel the cursor vblank work in $f" >&2
		return 1
	fi
	assertions=$((assertions + 1))

	return 0
}

check_cursor_rebuild_order "$source_file" || exit 1
check_cursor_vblank_deferral "$source_file" || exit 1
check_cursor_palette_rewrite "$source_file" || exit 1
check_cursor_commit_cache "$source_file" || exit 1
check_cursor_disable_keeps_image "$source_file" || exit 1
check_cursor_reset_invalidates_cache "$source_file" || exit 1
check_cursor_staging_ns "$source_file" || exit 1
check_cursor_palette_policy "$source_file" || exit 1
check_cursor_alpha_contract "$source_file" || exit 1
check_cursor_fixture || exit 1

scratch=$(mktemp -d "${TMPDIR}/hwc-cursor.XXXXXX")
trap 'rm -rf "$scratch"' EXIT

# Planted control 1: remove the writable 0644 mode from the parameter.
cp "$source_file" "$scratch/mode.c"
sed -i 's/module_param(cursor_debug, bool, 0644);/module_param(cursor_debug, bool, 0444);/' \
	"$scratch/mode.c"
if grep -F 'module_param(cursor_debug, bool, 0644);' "$scratch/mode.c" >/dev/null; then
	echo "Planted control did not apply: 0644 mode removal" >&2
	exit 1
fi
controls=$((controls + 1))
if ( check_cursor_debug "$scratch/mode.c" ) >/dev/null 2>&1; then
	echo "Planted control accepted: cursor_debug mode 0444" >&2
	fail=1
fi

# Planted control 2: remove the differ-from-last guard on the returned value.
cp "$source_file" "$scratch/dedup.c"
python3 - "$scratch/dedup.c" <<'PY'
import sys

path = sys.argv[1]
old = "cursor_debug_last.ret == ret)"
new = "cursor_debug_last.valid)"
text = open(path, encoding="ascii").read()
assert text.count(old) == 1, text.count(old)
open(path, "w", encoding="ascii").write(text.replace(old, new))
PY
controls=$((controls + 1))
if ( check_cursor_debug "$scratch/dedup.c" ) >/dev/null 2>&1; then
	echo "Planted control accepted: differ-from-last guard removed" >&2
	fail=1
fi

# Planted control 3: remove the visible token from the log format.
cp "$source_file" "$scratch/format.c"
python3 - "$scratch/format.c" <<'PY'
import sys

path = sys.argv[1]
old = " visible=%d ret=%d"
new = " vis=%d ret=%d"
text = open(path, encoding="ascii").read()
assert text.count(old) == 1, text.count(old)
open(path, "w", encoding="ascii").write(text.replace(old, new))
PY
controls=$((controls + 1))
if ( check_cursor_debug "$scratch/format.c" ) >/dev/null 2>&1; then
	echo "Planted control accepted: visible token removed" >&2
	fail=1
fi

# Planted control 4: restore the 320 framebuffer floor that rejected the
# cursor framebuffer with EINVAL.
cp "$source_file" "$scratch/floor.c"
sed -i 's/drm->mode_config.min_width = 1;/drm->mode_config.min_width = 320;/' \
	"$scratch/floor.c"
if ! grep -F 'drm->mode_config.min_width = 320;' "$scratch/floor.c" >/dev/null; then
	echo "Planted control did not apply: framebuffer floor restored to 320" >&2
	exit 1
fi
controls=$((controls + 1))
if ( check_framebuffer_floor "$scratch/floor.c" ) >/dev/null 2>&1; then
	echo "Planted control accepted: framebuffer floor restored to 320" >&2
	fail=1
fi

# Planted control 5: drop the mode_valid minimum, so lowering the framebuffer
# floor would let a sub-320x200 display mode through the mode-config minimums.
cp "$source_file" "$scratch/mode-valid.c"
python3 - "$scratch/mode-valid.c" <<'PY'
import sys

path = sys.argv[1]
old = "if (mode->hdisplay < 320 || mode->vdisplay < 200)"
new = "if (false)"
text = open(path, encoding="ascii").read()
assert text.count(old) == 1, text.count(old)
open(path, "w", encoding="ascii").write(text.replace(old, new))
PY
controls=$((controls + 1))
if ( check_framebuffer_floor "$scratch/mode-valid.c" ) >/dev/null 2>&1; then
	echo "Planted control accepted: mode_valid minimum removed" >&2
	fail=1
fi

# Planted control 6: drop the ADDRESS=0 that stops the fetch before the image
# is rewritten, which is the order the driver used before this change.
cp "$source_file" "$scratch/order.c"
python3 - "$scratch/order.c" <<'PY'
import sys

path = sys.argv[1]
text = open(path).read()
old = "\t\tpoke32(SM750_DRM_HWC_ADDRESS, 0);\n"
assert text.count(old) == 1
open(path, "w").write(text.replace(old, ""))
PY
if [ "$(grep -c -F 'poke32(SM750_DRM_HWC_ADDRESS, 0);' "$scratch/order.c")" -ne 1 ]; then
	echo "Planted control did not apply: ADDRESS=0 before the image removed" >&2
	exit 1
fi
controls=$((controls + 1))
if ( check_cursor_rebuild_order "$scratch/order.c" ) >/dev/null 2>&1; then
	echo "Planted control accepted: ADDRESS=0 before the image removed" >&2
	fail=1
fi

# Planted control 7: write the palette from inside the image rebuild block, so
# a new frame would poke both colour registers while the sprite is live.
cp "$source_file" "$scratch/inblock.c"
python3 - "$scratch/inblock.c" <<'PY'
import sys

path = sys.argv[1]
text = open(path).read()
old = "\t\tsdev->cursor_encoded_width = output_width;\n"
assert text.count(old) == 1
open(path, "w").write(text.replace(
    old, "\t\tpoke32(SM750_DRM_HWC_COLOR_12, 0);\n" + old))
PY
if [ "$(grep -c -F 'poke32(SM750_DRM_HWC_COLOR_12,' "$scratch/inblock.c")" -ne 2 ]; then
	echo "Planted control did not apply: palette written inside the rebuild block" >&2
	exit 1
fi
controls=$((controls + 1))
if ( check_cursor_rebuild_order "$scratch/inblock.c" ) >/dev/null 2>&1; then
	echo "Planted control accepted: palette written inside the rebuild block" >&2
	fail=1
fi

# Planted control 8: rewrite the palette on every commit instead of only when
# the image was rebuilt or the cache was lost.
cp "$source_file" "$scratch/palette-always.c"
python3 - "$scratch/palette-always.c" <<'PY'
import sys

path = sys.argv[1]
text = open(path).read()
old = "\trewrite_palette = rebuild_image || !sdev->cursor_committed_valid;\n"
assert text.count(old) == 1
open(path, "w").write(text.replace(old, "\trewrite_palette = true;\n"))
PY
if grep -F 'rewrite_palette = rebuild_image ||' "$scratch/palette-always.c" >/dev/null; then
	echo "Planted control did not apply: unconditional palette rewrite" >&2
	exit 1
fi
controls=$((controls + 1))
if ( check_cursor_palette_rewrite "$scratch/palette-always.c" ) >/dev/null 2>&1; then
	echo "Planted control accepted: unconditional palette rewrite" >&2
	fail=1
fi

# Planted control 9: make the vblank work write every time instead of only
# when the composed location differs from the committed one, which restores
# the per-frame register churn the deferral exists to remove.
cp "$source_file" "$scratch/location-always.c"
python3 - "$scratch/location-always.c" <<'PY'
import sys

path = sys.argv[1]
text = open(path).read()
old = ("\twrite_location = !sdev->cursor_committed_valid ||\n"
       "\t\t\t location != sdev->cursor_committed_location;\n")
assert text.count(old) == 1
open(path, "w").write(text.replace(old, "\twrite_location = true;\n"))
PY
if ! grep -F 'write_location = true;' "$scratch/location-always.c" >/dev/null; then
	echo "Planted control did not apply: unconditional LOCATION write" >&2
	exit 1
fi
controls=$((controls + 1))
if ( check_cursor_vblank_deferral "$scratch/location-always.c" ) >/dev/null 2>&1; then
	echo "Planted control accepted: unconditional LOCATION write" >&2
	fail=1
fi

# Planted control 10: drop the change guard around both pokes, so an identical
# commit still writes the location and the enable word.
cp "$source_file" "$scratch/guard-gone.c"
sed -i 's/if (write_location || write_address) {/if (1) {/' "$scratch/guard-gone.c"
if grep -F 'if (write_location || write_address) {' "$scratch/guard-gone.c" >/dev/null; then
	echo "Planted control did not apply: change guard removed" >&2
	exit 1
fi
controls=$((controls + 1))
if ( check_cursor_commit_cache "$scratch/guard-gone.c" ) >/dev/null 2>&1; then
	echo "Planted control accepted: change guard removed" >&2
	fail=1
fi

# Planted control 11: clear cursor_image_valid on disable again, which would
# force a 1024-byte re-upload on every re-bind.
cp "$source_file" "$scratch/disable-clears.c"
python3 - "$scratch/disable-clears.c" <<'PY'
import sys

path = sys.argv[1]
text = open(path).read()
old = ("\tsm750_cursor_disable_locked(sdev);\n"
       "\tmutex_unlock(&sdev->cursor_lock);\n")
assert text.count(old) == 1
open(path, "w").write(text.replace(
    old,
    "\tsm750_cursor_disable_locked(sdev);\n"
    "\tsdev->cursor_image_valid = false;\n"
    "\tmutex_unlock(&sdev->cursor_lock);\n"))
PY
if ! body_of "$scratch/disable-clears.c" "static void sm750_cursor_atomic_disable" |
	grep -F 'cursor_image_valid' >/dev/null; then
	echo "Planted control did not apply: disable clears cursor_image_valid" >&2
	exit 1
fi
controls=$((controls + 1))
if ( check_cursor_disable_keeps_image "$scratch/disable-clears.c" ) >/dev/null 2>&1; then
	echo "Planted control accepted: disable clears cursor_image_valid" >&2
	fail=1
fi

# Planted control 12: leave the commit cache valid across the chip reset in
# sm750_hw_init, so the first commit after probe or resume would skip the
# rebuild and the register writes.
cp "$source_file" "$scratch/no-invalidate.c"
python3 - "$scratch/no-invalidate.c" <<'PY'
import sys

path = sys.argv[1]
text = open(path).read()
start = text.index("static int sm750_hw_init")
end = text.index("\n}\n", start)
body = text[start:end]
old = "\tsdev->cursor_committed_valid = false;\n"
assert body.count(old) == 1
body = body.replace(old, "")
open(path, "w").write(text[:start] + body + text[end:])
PY
if body_of "$scratch/no-invalidate.c" "static int sm750_hw_init" |
	grep -F 'cursor_committed_valid' >/dev/null; then
	echo "Planted control did not apply: reset leaves the commit cache valid" >&2
	exit 1
fi
controls=$((controls + 1))
if ( check_cursor_reset_invalidates_cache "$scratch/no-invalidate.c" ) >/dev/null 2>&1; then
	echo "Planted control accepted: reset leaves the commit cache valid" >&2
	fail=1
fi

# Planted control 13: drop the nanosecond field from the staging line.
cp "$source_file" "$scratch/no-ns.c"
python3 - "$scratch/no-ns.c" <<'PY'
import sys

path = sys.argv[1]
text = open(path).read()
old = " cursor_ns=%llu\\n"
assert text.count(old) == 1
open(path, "w").write(text.replace(old, "\\n"))
PY
if grep -F 'cursor_ns=%llu' "$scratch/no-ns.c" >/dev/null; then
	echo "Planted control did not apply: cursor_ns field removed" >&2
	exit 1
fi
controls=$((controls + 1))
if ( check_cursor_staging_ns "$scratch/no-ns.c" ) >/dev/null 2>&1; then
	echo "Planted control accepted: cursor_ns field removed" >&2
	fail=1
fi

# Planted control 14: weight the palette by alpha instead of alpha squared, the
# linear weighting that let a 29-pixel shadow bin take a third of the palette.
cp "$source_file" "$scratch/linear.c"
python3 - "$scratch/linear.c" <<'PY'
import sys

path = sys.argv[1]
text = open(path).read()
old = "\t\t\tsample = (u64)alpha * alpha;\n"
assert text.count(old) == 1
open(path, "w").write(text.replace(old, "\t\t\tsample = (u64)alpha;\n"))
PY
if grep -F 'sample = (u64)alpha * alpha;' "$scratch/linear.c" >/dev/null; then
	echo "Planted control did not apply: linear alpha weighting restored" >&2
	exit 1
fi
controls=$((controls + 1))
if ( check_cursor_palette_policy "$scratch/linear.c" ) >/dev/null 2>&1; then
	echo "Planted control accepted: linear alpha weighting restored" >&2
	fail=1
fi

# Planted control 15: keep two bins that quantise to the same RGB565 word.
cp "$source_file" "$scratch/dupes.c"
python3 - "$scratch/dupes.c" <<'PY'
import sys

path = sys.argv[1]
text = open(path).read()
old = "\t\t\tif (!kept[i] || !kept[j] || palette[i] != palette[j])\n"
assert text.count(old) == 1
open(path, "w").write(text.replace(old, "\t\t\tif (!kept[i] || !kept[j])\n"))
PY
if grep -F 'palette[i] != palette[j]' "$scratch/dupes.c" >/dev/null; then
	echo "Planted control did not apply: duplicate palette slots allowed" >&2
	exit 1
fi
controls=$((controls + 1))
if ( check_cursor_palette_policy "$scratch/dupes.c" ) >/dev/null 2>&1; then
	echo "Planted control accepted: duplicate palette slots allowed" >&2
	fail=1
fi

# Planted control 16: put the 4x4 matrix back, which forced 27 of the 34 ring
# pixels opaque and read as a checkerboard.
cp "$source_file" "$scratch/bayer4.c"
python3 - "$scratch/bayer4.c" <<'PY'
import sys

path = sys.argv[1]
text = open(path).read()
old = "\tstatic const u8 alpha_dither[4] = {\n\t\t0, 2,\n\t\t1, 3,\n\t};\n"
assert text.count(old) == 1
new = ("\tstatic const u8 alpha_dither[16] = {\n"
       "\t\t0, 8, 2, 10,\n\t\t12, 4, 14, 6,\n"
       "\t\t3, 11, 1, 9,\n\t\t15, 7, 13, 5,\n\t};\n")
open(path, "w").write(text.replace(old, new))
PY
if grep -F 'static const u8 alpha_dither[4]' "$scratch/bayer4.c" >/dev/null; then
	echo "Planted control did not apply: 4x4 dither matrix restored" >&2
	exit 1
fi
controls=$((controls + 1))
if ( check_cursor_alpha_contract "$scratch/bayer4.c" ) >/dev/null 2>&1; then
	echo "Planted control accepted: 4x4 dither matrix restored" >&2
	fail=1
fi

# Planted control 17: lower the transparency threshold, so the half-transparent
# ring is dithered again instead of being dropped.
cp "$source_file" "$scratch/alpha32.c"
sed -i 's/if (alpha < 128)/if (alpha < 32)/' "$scratch/alpha32.c"
if grep -F 'if (alpha < 128)' "$scratch/alpha32.c" >/dev/null; then
	echo "Planted control did not apply: transparency threshold lowered" >&2
	exit 1
fi
controls=$((controls + 1))
if ( check_cursor_alpha_contract "$scratch/alpha32.c" ) >/dev/null 2>&1; then
	echo "Planted control accepted: transparency threshold lowered" >&2
	fail=1
fi

# Planted control 18: make the fixture replay use the old dither rule, so the
# host check would stop catching the ring regression.  The copy runs from
# $scratch, so it is given a src/ copy of the real source to read.
if [ -f /usr/share/icons/breeze_cursors/cursors/default ]; then
	mkdir -p "$scratch/src"
	cp "$source_file" "$scratch/src/sm750_drm.c"
	cp "$project_dir/tests/check-hardware-cursor.sh" "$scratch/fixture.sh"
	applied=$(python3 - "$scratch/fixture.sh" <<'PY'
import sys

path = sys.argv[1]
text = open(path).read()
old = ("def new_opaque(a, y, x):\n"
       "    return a >= 128 and (a == 255 or\n"
       "                         a >= 128 + ((0, 2, 1, 3)[((y & 1) << 1) | (x & 1)]) * 32)\n")
new = ("def new_opaque(a, y, x):\n"
       "    return old_opaque(a, y, x)\n")
if text.count(old) != 1:
    print("missing")
else:
    open(path, "w").write(text.replace(old, new))
    print("applied")
PY
)
	if [ "$applied" != applied ]; then
		echo "Planted control did not apply: fixture replayed with the old rule" >&2
		exit 1
	fi
	controls=$((controls + 1))
	if ( bash "$scratch/fixture.sh" ) >/dev/null 2>&1; then
		echo "Planted control accepted: fixture replayed with the old rule" >&2
		fail=1
	fi
else
	echo "Cursor fixture control skipped: theme not installed"
fi

# Planted control 19: poke LOCATION from the commit path again, which is the
# mid-scanout write the deferral exists to remove.
cp "$source_file" "$scratch/immediate-location.c"
python3 - "$scratch/immediate-location.c" <<'PY'
import sys

path = sys.argv[1]
text = open(path).read()
old = "\t\tsdev->cursor_pending_location = location;\n"
assert text.count(old) == 1
new = ("\t\tpoke32(SM750_DRM_HWC_LOCATION, location);\n"
       "\t\tsdev->cursor_pending_location = location;\n")
open(path, "w").write(text.replace(old, new))
PY
if [ "$(grep -c -F 'poke32(SM750_DRM_HWC_LOCATION, location);' "$scratch/immediate-location.c")" -ne 2 ]; then
	echo "Planted control did not apply: immediate LOCATION poke" >&2
	exit 1
fi
controls=$((controls + 1))
if ( check_cursor_vblank_deferral "$scratch/immediate-location.c" ) >/dev/null 2>&1; then
	echo "Planted control accepted: immediate LOCATION poke" >&2
	fail=1
fi

# Planted control 20: rewrite the enable word on every commit instead of only
# when the cursor is not enabled.
cp "$source_file" "$scratch/address-always.c"
python3 - "$scratch/address-always.c" <<'PY'
import sys

path = sys.argv[1]
text = open(path).read()
old = ("\twrite_address = !sdev->cursor_committed_valid ||\n"
       "\t\t\t!sdev->cursor_committed_enabled;\n")
assert text.count(old) == 1
open(path, "w").write(text.replace(old, "\twrite_address = true;\n"))
PY
if ! grep -F 'write_address = true;' "$scratch/address-always.c" >/dev/null; then
	echo "Planted control did not apply: unconditional enable word" >&2
	exit 1
fi
controls=$((controls + 1))
if ( check_cursor_vblank_deferral "$scratch/address-always.c" ) >/dev/null 2>&1; then
	echo "Planted control accepted: unconditional enable word" >&2
	fail=1
fi

# Planted control 21: stop cancelling the work when the plane is disabled, so
# a write can still land after the display is powered down.
cp "$source_file" "$scratch/no-cancel-plane.c"
python3 - "$scratch/no-cancel-plane.c" <<'PY'
import sys

path = sys.argv[1]
text = open(path).read()
old = ("\t\tcontainer_of(plane, struct sm750_drm_device, cursor_plane);\n"
       "\n"
       "\tif (sdev->hardware_cursor)\n"
       "\t\tsm750_cursor_work_cancel(sdev);\n")
assert text.count(old) == 1
new = "\t\tcontainer_of(plane, struct sm750_drm_device, cursor_plane);\n"
open(path, "w").write(text.replace(old, new))
PY
if [ "$(grep -c -F 'sm750_cursor_work_cancel(sdev);' "$scratch/no-cancel-plane.c")" -ne 2 ]; then
	echo "Planted control did not apply: plane disable cancel removed" >&2
	exit 1
fi
controls=$((controls + 1))
if ( check_cursor_vblank_deferral "$scratch/no-cancel-plane.c" ) >/dev/null 2>&1; then
	echo "Planted control accepted: plane disable cancel removed" >&2
	fail=1
fi

# Planted control 22: count every write as scanout, which hides the smear the
# diagnostic counter exists to expose.
cp "$source_file" "$scratch/active-always.c"
python3 - "$scratch/active-always.c" <<'PY'
import sys

path = sys.argv[1]
text = open(path).read()
old = ("\t\tif (vdisplay && line < vdisplay)\n"
       "\t\t\tsdev->cursor_writes_active++;\n")
assert text.count(old) == 1
open(path, "w").write(text.replace(old, "\t\tif (true)\n\t\t\tsdev->cursor_writes_active++;\n"))
PY
if grep -F 'if (vdisplay && line < vdisplay)' "$scratch/active-always.c" >/dev/null; then
	echo "Planted control did not apply: scanout condition bypassed" >&2
	exit 1
fi
controls=$((controls + 1))
if ( check_cursor_vblank_deferral "$scratch/active-always.c" ) >/dev/null 2>&1; then
	echo "Planted control accepted: scanout condition bypassed" >&2
	fail=1
fi

# Planted control 23: drop the write barrier between LOCATION and the enable
# word, so the device can fetch with the old location.
cp "$source_file" "$scratch/no-wmb.c"
python3 - "$scratch/no-wmb.c" <<'PY'
import sys

path = sys.argv[1]
text = open(path).read()
old = ("\t\t\tpoke32(SM750_DRM_HWC_LOCATION, location);\n"
       "\t\t\twmb();\n")
assert text.count(old) == 1
open(path, "w").write(text.replace(old, "\t\t\tpoke32(SM750_DRM_HWC_LOCATION, location);\n"))
PY
if grep -A1 -F 'poke32(SM750_DRM_HWC_LOCATION, location);' "$scratch/no-wmb.c" |
	grep -F 'wmb();' >/dev/null; then
	echo "Planted control did not apply: write barrier removed" >&2
	exit 1
fi
controls=$((controls + 1))
if ( check_cursor_vblank_deferral "$scratch/no-wmb.c" ) >/dev/null 2>&1; then
	echo "Planted control accepted: write barrier removed" >&2
	fail=1
fi

# Planted control 24: publish the valid flag without the newest location, so
# the work writes whatever the previous commit left behind.
cp "$source_file" "$scratch/no-pending-location.c"
python3 - "$scratch/no-pending-location.c" <<'PY'
import sys

path = sys.argv[1]
text = open(path).read()
old = "\t\tsdev->cursor_pending_location = location;\n"
assert text.count(old) == 1
open(path, "w").write(text.replace(old, ""))
PY
if grep -F 'sdev->cursor_pending_location = location;' "$scratch/no-pending-location.c" >/dev/null; then
	echo "Planted control did not apply: pending location dropped" >&2
	exit 1
fi
controls=$((controls + 1))
if ( check_cursor_vblank_deferral "$scratch/no-pending-location.c" ) >/dev/null 2>&1; then
	echo "Planted control accepted: pending location dropped" >&2
	fail=1
fi

# Planted control 25: arm the work on every commit, so several commits before
# one vblank are no longer coalesced into a single write.
cp "$source_file" "$scratch/arma-always.c"
sed -i 's/if (!sdev->cursor_work_armed) {/if (1) {/' "$scratch/arma-always.c"
if grep -F 'if (!sdev->cursor_work_armed) {' "$scratch/arma-always.c" >/dev/null; then
	echo "Planted control did not apply: arm guard removed" >&2
	exit 1
fi
controls=$((controls + 1))
if ( check_cursor_vblank_deferral "$scratch/arma-always.c" ) >/dev/null 2>&1; then
	echo "Planted control accepted: arm guard removed" >&2
	fail=1
fi

# Planted control 26: leave the work armed across CRTC disable, where the
# absolute vblank count it waits on is rebuilt and the write never happens.
cp "$source_file" "$scratch/no-cancel-crtc.c"
python3 - "$scratch/no-cancel-crtc.c" <<'PY'
import sys

path = sys.argv[1]
text = open(path).read()
old = ("\tsm750_crc_suspend(sdev);\n"
       "\tif (sdev->hardware_cursor)\n"
       "\t\tsm750_cursor_work_cancel(sdev);\n"
       "\tdrm_crtc_vblank_off(&pipe->crtc);\n")
assert text.count(old) == 1
new = ("\tsm750_crc_suspend(sdev);\n"
       "\tdrm_crtc_vblank_off(&pipe->crtc);\n")
open(path, "w").write(text.replace(old, new))
PY
if [ "$(grep -c -F 'sm750_cursor_work_cancel(sdev);' "$scratch/no-cancel-crtc.c")" -ne 2 ]; then
	echo "Planted control did not apply: CRTC disable cancel removed" >&2
	exit 1
fi
controls=$((controls + 1))
if ( check_cursor_vblank_deferral "$scratch/no-cancel-crtc.c" ) >/dev/null 2>&1; then
	echo "Planted control accepted: CRTC disable cancel removed" >&2
	fail=1
fi

# Planted control 27: leave the work armed when the device is removed, past
# the point where no commit can consume it.
cp "$source_file" "$scratch/no-cancel-remove.c"
python3 - "$scratch/no-cancel-remove.c" <<'PY'
import sys

path = sys.argv[1]
text = open(path).read()
old = ("\ta65_mark(\"after unplug\");\n"
       "\tif (sdev->hardware_cursor)\n"
       "\t\tsm750_cursor_work_cancel(sdev);\n")
assert text.count(old) == 1
open(path, "w").write(text.replace(old, "\ta65_mark(\"after unplug\");\n"))
PY
if grep -A1 -F 'a65_mark("after unplug");' "$scratch/no-cancel-remove.c" |
	grep -F 'sm750_cursor_work_cancel(sdev);' >/dev/null; then
	echo "Planted control did not apply: remove cancel removed" >&2
	exit 1
fi
controls=$((controls + 1))
if ( check_cursor_vblank_deferral "$scratch/no-cancel-remove.c" ) >/dev/null 2>&1; then
	echo "Planted control accepted: remove cancel removed" >&2
	fail=1
fi

# Planted control 28: drop the deferral counters from the diagnostic line, so
# a write that lands in scanout can no longer be counted.
cp "$source_file" "$scratch/no-active-fields.c"
python3 - "$scratch/no-active-fields.c" <<'PY'
import sys

path = sys.argv[1]
text = open(path).read()
old = " active=%llu blank=%llu errors=%llu"
assert text.count(old) == 1
open(path, "w").write(text.replace(old, ""))
PY
if grep -F 'active=%llu blank=%llu errors=%llu' "$scratch/no-active-fields.c" >/dev/null; then
	echo "Planted control did not apply: deferral counters dropped" >&2
	exit 1
fi
controls=$((controls + 1))
if ( check_cursor_vblank_deferral "$scratch/no-active-fields.c" ) >/dev/null 2>&1; then
	echo "Planted control accepted: deferral counters dropped" >&2
	fail=1
fi

# Planted control 29: drop the cursor_debug guard on the per-write trace, so
# the default build floods the ring buffer on every pointer move again.
cp "$source_file" "$scratch/trace-ungated.c"
sed -i 's/if (cursor_debug) {/if (1) {/' "$scratch/trace-ungated.c"
if grep -F 'if (cursor_debug) {' "$scratch/trace-ungated.c" >/dev/null; then
	echo "Planted control did not apply: trace guard removed" >&2
	exit 1
fi
controls=$((controls + 1))
if ( check_cursor_debug "$scratch/trace-ungated.c" ) >/dev/null 2>&1; then
	echo "Planted control accepted: trace guard removed" >&2
	fail=1
fi

if [ "$fail" -ne 0 ]; then
	echo "Hardware cursor plane checks failed" >&2
	exit 1
fi

printf 'Hardware cursor plane checks passed (%s assertions, %s planted controls)\n' \
	"$assertions" "$controls"

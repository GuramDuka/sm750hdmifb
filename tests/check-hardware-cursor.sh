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
	'BIT(DRM_MODE_BLEND_PREMULTI)'; do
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
	probe '"Log cursor plane atomic check state (default off)"'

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

if [ "$fail" -ne 0 ]; then
	echo "Hardware cursor plane checks failed" >&2
	exit 1
fi

printf 'Hardware cursor plane checks passed (%s assertions, %s planted controls)\n' \
	"$assertions" "$controls"

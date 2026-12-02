#!/bin/sh
# SPDX-License-Identifier: GPL-2.0-only
#
# sm750-param - read and write the run-time parameters of sm750hdmidrm.
#
# Several driver knobs only matter while the module is loaded: staging_timing
# turns the per-frame staging measurement on, scanout_format switches the scanout
# backend without a reload, dma_batch_rows sizes the DMA1 batch, and the colour
# knobs (color_brightness, color_contrast, the per-channel color_gain_*,
# panel_gamma, dither_green_gain and cursor_debug) tune the panel without a
# reload. The driver
# exposes them as mode 0644 files under /sys/module, so only root can write them,
# and a blanket write grant on /sys would be worse than the problem it solves.
# This helper is the narrow grant: a fixed whitelist of names, a value validated
# per name, one write, and a read-back that prints what the driver actually took.
#
# shadow_dma_min_bytes is in the whitelist so `get` and `show` cover it, but the
# driver publishes it read-only, so `set` refuses it instead of attempting a write
# that the kernel would reject with EACCES.
#
# Installed as /usr/local/sbin/sm750-param and allowlisted in docs/ROOT-ACTIONS.md.
#
# Exit codes: 0 the request ran and the applied value was printed; 1 environment
# problem (not root, driver absent, write refused, value rejected); 2 bad usage.
set -u

PROG=sm750-param
PARAM_DIR=/sys/module/sm750hdmidrm/parameters
NAMES="staging_timing scanout_format dma_batch_rows shadow_dma_min_bytes
color_brightness color_contrast color_gain_red color_gain_green color_gain_blue
panel_gamma dither_green_gain cursor_debug"

usage() {
	printf 'usage: %s show | get <name> | set <name> <value>\n' "$PROG" >&2
	printf 'names: %s\n' "$NAMES" >&2
	exit 2
}

say() { printf '%s\n' "$*"; }
fail() { printf '%s: %s\n' "$PROG" "$*" >&2; exit 1; }

known() { # known NAME - the whitelist, and the only way a name becomes a path
	case $1 in
	staging_timing | scanout_format | dma_batch_rows | shadow_dma_min_bytes | \
	color_brightness | color_contrast | color_gain_red | color_gain_green | \
	color_gain_blue | panel_gamma | dither_green_gain | cursor_debug)
		return 0
		;;
	esac
	return 1
}

path_of() { printf '%s/%s' "$PARAM_DIR" "$1"; }

read_value() { # read_value NAME
	file=$(path_of "$1")
	[ -r "$file" ] || fail "$1 is not readable: $file (is sm750hdmidrm loaded?)"
	cat "$file"
}

valid_value() { # valid_value NAME VALUE
	case $1 in
	staging_timing)
		# The driver stores a bool and prints Y or N back.
		case $2 in
		0 | 1 | N | Y | n | y | on | off | no | yes) return 0 ;;
		esac
		return 1
		;;
	scanout_format)
		case $2 in
		xrgb8888 | rgb565 | rgb565-bbdither | rgb565-dither) return 0 ;;
		esac
		return 1
		;;
	dma_batch_rows)
		# The driver clamps to 1..128; refuse rather than silently clamp.
		case $2 in
		'' | *[!0-9]*) return 1 ;;
		esac
		[ "$2" -ge 1 ] && [ "$2" -le 128 ] && return 0
		return 1
		;;
	shadow_dma_min_bytes)
		# Published read-only by the driver.
		return 1
		;;
	color_brightness | color_contrast)
		# Signed percentage, -100..100.
		case $2 in
		'')
			return 1
			;;
		-*)
			# A leading minus must be followed by digits only.
			case ${2#-} in
			'' | *[!0-9]*) return 1 ;;
			esac
			;;
		*[!0-9]*)
			return 1
			;;
		esac
		[ "$2" -ge -100 ] && [ "$2" -le 100 ] && return 0
		return 1
		;;
	color_gain_red | color_gain_green | color_gain_blue)
		# Unsigned gain, 50..150.
		case $2 in
		'' | *[!0-9]*) return 1 ;;
		esac
		[ "$2" -ge 50 ] && [ "$2" -le 150 ] && return 0
		return 1
		;;
	panel_gamma | cursor_debug)
		case $2 in
		0 | 1 | Y | N) return 0 ;;
		esac
		return 1
		;;
	dither_green_gain)
		# Unsigned percentage, 0..100.
		case $2 in
		'' | *[!0-9]*) return 1 ;;
		esac
		[ "$2" -ge 0 ] && [ "$2" -le 100 ] && return 0
		return 1
		;;
	esac
	return 1
}

set_value() { # set_value NAME VALUE
	file=$(path_of "$1")
	[ -e "$file" ] || fail "$1 does not exist: $file (is sm750hdmidrm loaded?)"
	[ -w "$file" ] || fail "$1 is read-only at run time: $file"
	before=$(cat "$file" 2>/dev/null) || before=
	if ! printf '%s' "$2" >"$file" 2>/dev/null; then
		fail "$1 rejected the value '$2'"
	fi
	after=$(cat "$file" 2>/dev/null) || after=
	say "$1: $before -> $after"
	[ -n "$after" ] || fail "$1 read back empty after the write"
}

[ $# -ge 1 ] || usage
action=$1
shift

case $action in
show | get | set) ;;
*) usage ;;
esac

[ "$(id -u)" -eq 0 ] || fail "root is required: the parameter files are mode 0644 root-only"

case $action in
show)
	[ $# -eq 0 ] || usage
	for name in $NAMES; do
		file=$(path_of "$name")
		if [ ! -e "$file" ]; then
			printf '%-22s %s\n' "$name" absent
			continue
		fi
		# Root passes -w on a 0444 file, so judge the mode bits instead.
		perm=read-only
		mode=$(ls -ld -- "$file" 2>/dev/null) || mode=
		case $mode in
		-?w*) perm=writable ;;
		esac
		printf '%-22s %-12s %s\n' "$name" "$(cat "$file" 2>/dev/null)" "$perm"
	done
	;;
get)
	[ $# -eq 1 ] || usage
	known "$1" || fail "unknown parameter '$1' (names: $NAMES)"
	say "$(read_value "$1")"
	;;
set)
	[ $# -eq 2 ] || usage
	known "$1" || fail "unknown parameter '$1' (names: $NAMES)"
	valid_value "$1" "$2" || fail "$1 refuses the value '$2'"
	set_value "$1" "$2"
	;;
esac

exit 0

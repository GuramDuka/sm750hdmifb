#!/bin/sh
# SPDX-License-Identifier: GPL-2.0-only
#
# sm750-mouse - root wrapper for the synthetic pointer generator.
#
# The grant is one uinput device with relative axes only: the binary declares
# REL_X/REL_Y and has no way to emit a key, a button, an absolute event or an
# LED event, so this helper cannot type and cannot click.
#
# The root check runs first, before any argument is examined.  Only the three
# documented options pass through; everything else is a usage error.
set -eu

if [ "$(id -u)" -ne 0 ]; then
	echo "sm750-mouse: must run as root (it opens /dev/uinput)" >&2
	exit 1
fi

usage() {
	echo "usage: sm750-mouse [--seconds N] [--rate HZ] [--pattern circle|sweep|jitter]" >&2
	exit 2
}

# validate gets its own copy of the positional parameters, so the caller's
# arguments survive for the exec below.
validate() {
	while [ "$#" -gt 0 ]; do
		case $1 in
		--seconds=*|--rate=*|--pattern=*)
			shift
			;;
		--seconds|--rate|--pattern)
			[ "$#" -ge 2 ] || usage
			shift 2
			;;
		*)
			usage
			;;
		esac
	done
}

validate "$@"

# Resolve the compiled helper next to this script (works from tools/), and
# fall back to the installed library directory when the sibling is this same
# file (the installed wrapper is /usr/local/sbin/sm750-mouse).
dir=$(dirname -- "$0")
binary=$dir/sm750-mouse
if [ ! -x "$binary" ] ||
	[ "$(readlink -f -- "$binary")" = "$(readlink -f -- "$0")" ]; then
	binary=/usr/local/lib/sm750hdmifb/sm750-mouse
fi

exec "$binary" "$@"

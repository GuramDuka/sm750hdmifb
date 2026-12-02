#!/bin/sh
# SPDX-License-Identifier: GPL-2.0-only
#
# sm750-mesa - install, remove or inspect the locally built sm750hdmifb-mesa
# package, the rebuilt Mesa gallium stack for sm750hdmidrm.
#
# Installed as /usr/local/sbin/sm750-mesa (mode 0755 root:root). The allowlist
# grants that path once, with any arguments:
#
#   coder ALL=(root) NOPASSWD: /usr/local/sbin/sm750-mesa
#
# The grant matches the command plus ANY argument, so this script validates its
# own argv: three fixed subcommands and nothing else. It takes no path, no
# version and no package name from the caller. It installs exactly one artifact,
# the reproducible RPM that tests/check-mesa-rpm.sh builds at the fixed path
# below, and only after its sha256 matches the value pinned in this file.
#
# The blast radius is this package plus what dnf resolves for it: the three
# exact Mesa pins and the automatic ELF dependencies (libLLVM.so.21.1,
# libdrm.so.2, libgbm.so.1, ...). It is not "install an RPM as root".
#
# The artifact is reproducible (docs/PACKAGING-RPM.md section 11: two plain
# rpmbuild runs, identical RPM and SRPM sha256), so a rebuild of the same inputs
# produces the same bytes and the same pin. A Mesa update changes the pin
# together with the spec version; that is a reviewed change to this file, not a
# runtime choice.
#
# TOCTOU: the artifact lives in a user-owned tree, so it is copied into a
# root-only temporary directory, the copy is hashed, and the copy is what dnf
# installs. A file swapped after the copy cannot change what gets installed.
#
# GPG policy: dnf5 5.2.18 rejects the literal "--nogpgcheck=false", so the
# intent - signature checking not disabled - is expressed as
# --setopt=gpgcheck=True, which dnf5 parses. dnf keeps localpkg_gpgcheck off for
# a file argument, so an unsigned local build still installs; the sha256 pin is
# the integrity check here.
#
# Every external command is echoed on a "running:" line before it executes, so
# a captured transcript shows exactly what ran; set -x stays off on purpose.
#
# Exit codes: 0 success, 1 failure or wrong privileges, 2 bad usage.
set -u

PROG=sm750-mesa
PACKAGE=sm750hdmifb-mesa
VERSION=25.3.6
RELEASE=2.fc43
ARCH=x86_64
RPM_PATH=/mega/tmp/sm750/check-mesa-rpm/rt-a/RPMS/$ARCH/$PACKAGE-$VERSION-$RELEASE.$ARCH.rpm
RPM_SHA256=ded81177171307c35e4322142ac3f7a8006ff058e45409172bc576a8e3f6c1d7

usage() {
	cat >&2 <<'EOF'
usage: sm750-mesa install | remove | status

  install  copy the one pinned RPM from
           /mega/tmp/sm750/check-mesa-rpm/rt-a/RPMS/x86_64 into a root-only
           temporary directory, verify its sha256 against the value pinned in
           /usr/local/sbin/sm750-mesa, install that copy with dnf, then print
           the installed NEVRA and its four files. Replaces the superseded
           25.3.6-1 prefix-only package, whose files this transaction removes.
           Fails if the artifact is missing or its bytes differ; run
           tests/check-mesa-rpm.sh to build it.
  remove   rpm -e sm750hdmifb-mesa; skips a package that is not installed.
  status   read-only: the installed NEVRA and file list, or "not installed".
           Runs unprivileged.

install and remove need root. status needs no privilege.
Exit codes: 0 ok, 1 failure or wrong privileges, 2 bad usage.
EOF
	exit 2
}

say() { printf '%s\n' "$*"; }
fail() {
	printf '%s: %s\n' "$PROG" "$*" >&2
	exit 1
}

# echo_cmd CMD... - print the "running:" line for a command run separately.
echo_cmd() {
	printf 'running: %s\n' "$*"
}

# run CMD... - echo the command, then run it.
run() {
	echo_cmd "$@"
	"$@"
}

need_root() {
	if [ "$(id -u)" -ne 0 ]; then
		printf '%s: %s needs root: sudo %s %s\n' \
			"$PROG" "$1" "$PROG" "$1" >&2
		exit 1
	fi
}

check_artifact() { # artifact path: 0 when it is the pinned regular file
	_art=$1
	[ -e "$_art" ] ||
		fail "missing $_art; run tests/check-mesa-rpm.sh to build it"
	[ ! -L "$_art" ] || fail "$_art is a symlink"
	[ -f "$_art" ] || fail "$_art is not a regular file"
	_sha=$(sha256sum "$_art" | cut -d' ' -f1) ||
		fail "sha256sum failed on $_art"
	if [ "$_sha" != "$RPM_SHA256" ]; then
		fail "$_art sha256 is $_sha, pinned $RPM_SHA256"
	fi
	_nevra=$(rpm -qp --qf '%{NAME}-%{VERSION}-%{RELEASE}.%{ARCH}' "$_art") ||
		fail "rpm cannot read $_art"
	[ "$_nevra" = "$PACKAGE-$VERSION-$RELEASE.$ARCH" ] ||
		fail "$_art is $_nevra, expected $PACKAGE-$VERSION-$RELEASE.$ARCH"
	printf 'artifact ok: %s, %s, sha256 %s\n' "$_art" "$_nevra" "$_sha"
}

installed() {
	rpm -q "$PACKAGE" >/dev/null 2>&1
}

do_install() {
	need_root install
	check_artifact "$RPM_PATH"
	# A fixed root-only directory, not a template: this is a root installer, so
	# its staging directory must not follow a coder TMPDIR or a shared /tmp.
	tmp=/var/tmp/sm750-mesa.$$
	mkdir -m 0700 -- "$tmp" 2>/dev/null ||
		fail "cannot create root-only staging directory $tmp (stale copy?)"
	trap 'rm -rf -- "$tmp"' EXIT HUP INT TERM
	# The copy is made as root into a root-only directory; the pinned sha256 is
	# verified on the copy, and dnf installs the copy, so the source tree cannot
	# change the bytes after the check.
	umask 077
	install -m 0600 "$RPM_PATH" "$tmp/$PACKAGE.rpm" ||
		fail "copying $RPM_PATH failed"
	check_artifact "$tmp/$PACKAGE.rpm"
	if installed && [ "$(rpm -q --qf '%{VERSION}-%{RELEASE}.%{ARCH}' "$PACKAGE")" = \
		"$VERSION-$RELEASE.$ARCH" ]; then
		say "$PACKAGE $VERSION-$RELEASE.$ARCH is already installed"
	else
		run dnf install -y --setopt=gpgcheck=True "$tmp/$PACKAGE.rpm" ||
			fail "dnf install failed"
	fi
	echo_cmd rpm -q "$PACKAGE"
	rpm -q "$PACKAGE" || fail "$PACKAGE is not installed after the transaction"
	echo_cmd rpm -ql "$PACKAGE"
	rpm -ql "$PACKAGE" || fail "rpm -ql $PACKAGE failed"
	say "note: the four files are selected by the sm750hdmidrm kernel driver name,"
	say "note: with no environment variable: stock libgbm loads"
	say "note: /usr/lib64/gbm/sm750hdmidrm_gbm.so and the 05_ glvnd vendor file"
	say "note: sorts before 10_nvidia.json and 50_mesa.json (see the package README)"
}

do_remove() {
	need_root remove
	if ! installed; then
		say "$PACKAGE is not installed"
		return 0
	fi
	run rpm -e "$PACKAGE" || fail "rpm -e $PACKAGE failed"
	if installed; then
		fail "$PACKAGE is still installed after rpm -e"
	fi
	say "removed $PACKAGE; the four payload paths are gone and the stock"
	say "gbm backend and EGL vendors resume selection"
}

do_status() {
	if installed; then
		rpm -q "$PACKAGE"
		echo_cmd rpm -V "$PACKAGE"
		rpm -V "$PACKAGE" || say "$PACKAGE file verification reported changes"
		echo_cmd rpm -ql "$PACKAGE"
		rpm -ql "$PACKAGE"
	else
		say "$PACKAGE is not installed"
		say "artifact: $RPM_PATH"
		if [ -e "$RPM_PATH" ]; then
			say "artifact sha256: $(sha256sum "$RPM_PATH" | cut -d' ' -f1)"
			say "pinned sha256:   $RPM_SHA256"
		fi
	fi
}

case ${1:-} in
install) do_install ;;
remove) do_remove ;;
status) do_status ;;
*) usage ;;
esac

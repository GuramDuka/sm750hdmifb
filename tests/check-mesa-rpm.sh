#!/bin/bash
# Rootless packaging check for the rebuilt Mesa gallium stack (T4).
#
# Builds packaging/sm750hdmifb-mesa.spec twice in two fresh topdirs from the
# same validated inputs and requires:
#   - an x86_64 RPM, built reproducibly: identical RPM and SRPM sha256, an
#     identical payload file list, and identical payload file sha256;
#   - the rebuilt stack under the package's own prefix only, plus a glvnd
#     vendor json; no Fedora-owned file, no /usr/lib64/dri, no
#     /usr/share/glvnd/egl_vendor.d path in the payload;
#   - exact mesa-libEGL, mesa-dri-drivers and mesa-libgbm version pins;
#   - empty scriptlets (erasing the package only removes its own files);
#   - SONAME and RUNPATH ($ORIGIN) of both libraries, no build-path strings,
#     and a dlopen that reaches the driver-facing libEGL_mesa entry point.
# The source of record is mesa/build.sh's output in $MESA_WORKDIR; the spec
# verifies the two sha256 values at build time and so does this script.
#
# Usage: tests/check-mesa-rpm.sh
# Environment:
#   MESA_WORKDIR    build tree (default /mnt/.../tmp/sm750/mesa-gallium)
#   SM750_MESA_RPM_WORK  scratch root (default /mega/tmp/sm750/check-mesa-rpm)
# Evidence: docs/evidence/mesa-gallium/10-rpmbuild.txt (overwritten; a run
# that fails prints its tail and leaves the transcript for diagnosis).
set -euo pipefail
export LC_ALL=C
export LANG=C
export TZ=UTC

project_dir=$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)
spec=$project_dir/packaging/sm750hdmifb-mesa.spec
readme=$project_dir/packaging/sm750hdmifb-mesa.README
evidence=${SM750_MESA_RPM_EVIDENCE:-$project_dir/docs/evidence/mesa-gallium}
work=${SM750_MESA_RPM_WORK:-/mega/tmp/sm750/check-mesa-rpm}
mesa_workdir=${MESA_WORKDIR:-/mnt/INTEL_SSDSC2KB038T8_PHYF320200Y73P8EGN/tmp/sm750/mesa-gallium}
stack_src=$mesa_workdir/build-sm750/src/gallium/targets/dri/libgallium-25.3.6.so
egl_src=$mesa_workdir/build-sm750/src/egl/libEGL_mesa.so.0.0.0
prefix=/usr/lib64/sm750hdmifb-mesa
vendor_dir=/usr/share/glvnd/egl_vendor.d

fail() {
	printf 'check-mesa-rpm: %s\n' "$*" >&2
	exit 1
}
note() { printf 'check-mesa-rpm: %s\n' "$*"; }
log_header() {
	printf '\n=== %s ===\n' "$*"
	printf 'utc: %s\n' "$(date -u +%Y-%m-%dT%H:%M:%SZ)"
}

[ "$(id -u)" -ne 0 ] ||
	fail "run this as the normal user; rpmbuild and the inspection must stay rootless"
for f in "$spec" "$readme" "$stack_src" "$egl_src"; do
	[ -e "$f" ] || fail "missing input: $f (set MESA_WORKDIR to the T2 build tree)"
done
command -v rpmbuild >/dev/null || fail "rpmbuild not found"
command -v patchelf >/dev/null || fail "patchelf not found"

# Parse the spec instead of duplicating its constants here.
spec_value() { # field-regex
	sed -n "s/^$1[[:space:]]\{1,\}//p" "$spec" | head -n 1
}
version=$(spec_value 'Version:')
[ "$version" = 25.3.6 ] || fail "unexpected Version '$version' in the spec"
source_date_epoch=$(spec_value '%global source_date_epoch')
[ -n "$source_date_epoch" ] || fail "the spec has no source_date_epoch"
libgallium_sha=$(spec_value '%global stack_libgallium_sha256')
libegl_sha=$(spec_value '%global stack_libegl_sha256')
[ -n "$libgallium_sha" ] && [ -n "$libegl_sha" ] ||
	fail "the spec has no stack sha256 globals"
echo_opts=$(spec_value '%global __os_install_post')
[ "$echo_opts" = '%{nil}' ] ||
	fail "the spec must disable __os_install_post so the packaged bytes are the validated bytes"

# The sources of record must be the ones the spec pins.
[ "$(sha256sum "$stack_src" | cut -d' ' -f1)" = "$libgallium_sha" ] ||
	fail "$stack_src is not the libgallium the spec pins (rebuild with mesa/build.sh)"
[ "$(sha256sum "$egl_src" | cut -d' ' -f1)" = "$libegl_sha" ] ||
	fail "$egl_src is not the libEGL_mesa the spec pins (rebuild with mesa/build.sh)"

mkdir -p "$evidence"
transcript=$evidence/10-rpmbuild.txt
exec > >(tee "$transcript") 2>&1
trap 'rc=$?; [ "$rc" -eq 0 ] || tail -n 40 "$transcript" >&2; exit "$rc"' EXIT

log_header "check-mesa-rpm: $spec"
printf 'version: %s\nsource_date_epoch: %s\nwork: %s\n' \
	"$version" "$source_date_epoch" "$work"
printf 'libgallium source: %s sha256 %s\n' "$stack_src" "$libgallium_sha"
printf 'libEGL source: %s sha256 %s\n' "$egl_src" "$libegl_sha"

rm -rf "$work"
mkdir -p "$work"

# Build once into $1; echoes the RPM and SRPM sha256 as "rpm srpm".
build_once() {
	local topdir=$1 out
	mkdir -p "$topdir"/{SOURCES,SPECS,BUILD,BUILDROOT,RPMS,SRPMS}
	install -m 0644 "$spec" "$topdir/SPECS/sm750hdmifb-mesa.spec"
	install -m 0644 "$stack_src" "$topdir/SOURCES/libgallium-25.3.6.so"
	install -m 0644 "$egl_src" "$topdir/SOURCES/libEGL_mesa.so.0.0.0"
	install -m 0644 "$readme" "$topdir/SOURCES/sm750hdmifb-mesa.README"
	touch -d "@$source_date_epoch" "$topdir/SOURCES/"*
	SOURCE_DATE_EPOCH=$source_date_epoch \
		TMPDIR=${TMPDIR:-$work/tmp} \
		rpmbuild -ba \
		--define "_topdir $topdir" \
		--define "_buildhost reproducible.sm750" \
		"$topdir/SPECS/sm750hdmifb-mesa.spec" \
		>"$topdir/rpmbuild.log" 2>&1 || {
		cat "$topdir/rpmbuild.log" >&2
		return 1
	}
	out=$(find "$topdir/RPMS" "$topdir/SRPMS" -type f -name '*.rpm' | sort)
	[ "$(printf '%s\n' "$out" | wc -l)" -eq 2 ] ||
		fail "expected one RPM and one SRPM under $topdir, found: $out"
	printf '%s\n' "$out" >"$topdir/artifacts.txt"
}

log_header "build 1 (rt-a)"
build_once "$work/rt-a" || fail "first rpmbuild failed"
rpm_a=$(grep '/RPMS/' "$work/rt-a/artifacts.txt")
srpm_a=$(grep '/SRPMS/' "$work/rt-a/artifacts.txt")
log_header "build 2 (rt-b)"
build_once "$work/rt-b" || fail "second rpmbuild failed"
rpm_b=$(grep '/RPMS/' "$work/rt-b/artifacts.txt")
srpm_b=$(grep '/SRPMS/' "$work/rt-b/artifacts.txt")

sha_a=$(sha256sum "$rpm_a" | cut -d' ' -f1)
sha_b=$(sha256sum "$rpm_b" | cut -d' ' -f1)
srpm_sha_a=$(sha256sum "$srpm_a" | cut -d' ' -f1)
srpm_sha_b=$(sha256sum "$srpm_b" | cut -d' ' -f1)
printf 'build 1 rpm:  %s\n' "$rpm_a"
printf 'build 2 rpm:  %s\n' "$rpm_b"
printf 'build 1 sha256: %s (%s bytes)\n' "$sha_a" "$(stat -c%s "$rpm_a")"
printf 'build 2 sha256: %s (%s bytes)\n' "$sha_b" "$(stat -c%s "$rpm_b")"
printf 'build 1 srpm sha256: %s\nbuild 2 srpm sha256: %s\n' \
	"$srpm_sha_a" "$srpm_sha_b"
[ "$sha_a" = "$sha_b" ] ||
	fail "the two builds are not reproducible: $sha_a != $sha_b"
[ "$srpm_sha_a" = "$srpm_sha_b" ] ||
	fail "the two source packages differ: $srpm_sha_a != $srpm_sha_b"

# The installer helper pins these bytes and installs the rt-a path built here.
# A stale pin made it refuse a correct build and would have installed
# pre-repair bytes; assert the two values here so they cannot drift again.
helper=$project_dir/packaging/sm750-mesa.sh
pinned=$(sed -n 's/^RPM_SHA256=//p' "$helper" | head -n 1)
[ -n "$pinned" ] || fail "no RPM_SHA256 pin in $helper"
[ "$pinned" = "$sha_a" ] ||
	fail "$helper pins '$pinned', the rebuild is $sha_a; update RPM_SHA256"
printf 'installer pin matches the rebuilt RPM: %s\n' "$pinned"

# Package identity.
[ "$(rpm -qp --qf '%{NAME} %{VERSION}-%{RELEASE} %{ARCH}\n' "$rpm_a")" = \
	"sm750hdmifb-mesa $version-1.fc43 x86_64" ] ||
	fail "unexpected package identity: $(rpm -qp --qf '%{NAME}-%{VERSION}-%{RELEASE}.%{ARCH}' "$rpm_a")"
[ "$(rpm -qp --qf '%{BUILDTIME}' "$rpm_a")" = "$source_date_epoch" ] ||
	fail "BUILDTIME is not pinned to source_date_epoch"

# Empty scriptlets: erasing the package cannot run an updater.
[ -z "$(rpm -qp --scripts "$rpm_a")" ] ||
	fail "the package carries scriptlets: $(rpm -qp --scripts "$rpm_a")"

# Exact Mesa pins, and nothing else requesting Mesa.
requires=$(rpm -qpR "$rpm_a")
printf '\n--- rpm -qpR ---\n%s\n' "$requires"
for pin in 'mesa-libEGL = 25.3.6-3.fc43' 'mesa-dri-drivers = 25.3.6-3.fc43' \
	'mesa-libgbm = 25.3.6-3.fc43'; do
	printf '%s\n' "$requires" | grep -Fqx "$pin" ||
		fail "missing exact requirement: $pin"
done
printf '%s\n' "$requires" |
	grep -E '^mesa-(libEGL|dri-drivers|libgbm)([[:space:]<>=]|$)' |
	grep -vF -e 'mesa-libEGL = 25.3.6-3.fc43' \
		-e 'mesa-dri-drivers = 25.3.6-3.fc43' \
		-e 'mesa-libgbm = 25.3.6-3.fc43' >/dev/null &&
	fail "an unpinned or additional Mesa requirement is present"

# Payload: one path list, one sha256 list, both compared.
payload=$work/payload
rm -rf "$payload"
mkdir -p "$payload"
# Stage the cpio stream: cpio stops at the trailer while rpm2cpio still
# writes padding, and pipefail would report SIGPIPE (141) on success.
rpm2cpio "$rpm_a" >"$work/payload-a.cpio" ||
	fail "rpm2cpio failed on $rpm_a"
(cd "$payload" && cpio -idm --quiet <"$work/payload-a.cpio") ||
	fail "cpio failed on $rpm_a"
payload_list=$work/payload.list
payload_sha=$work/payload.sha256
(
	cd "$payload"
	find . \( -type f -o -type l \) -printf '%P\n' | sort
) >"$payload_list"
(
	cd "$payload"
	while IFS= read -r f; do
		if [ -L "$f" ]; then
			printf '%s -> %s\n' "$f" "$(readlink "$f")"
		else
			printf '%s  %s\n' "$(sha256sum "$f" | cut -d' ' -f1)" "$f"
		fi
	done <"$payload_list"
) >"$payload_sha"
printf '\n--- payload (%s entries) ---\n' "$(wc -l <"$payload_list")"
cat "$payload_sha"
# rpm -qpl counts directories, the extracted payload does not; both are
# checked so a lost directory entry cannot pass unnoticed.
[ "$(wc -l <"$payload_list")" -eq 5 ] ||
	fail "expected 5 payload files, found $(wc -l <"$payload_list")"
# Cache the listing: grep -q closes the pipe at the first match and pipefail
# would report SIGPIPE (141) on a successful match.
rpm -qpl "$rpm_a" >"$work/rpm-contents.txt" ||
	fail "rpm -qpl failed on $rpm_a"
for want_dir in /usr/lib64/sm750hdmifb-mesa /usr/lib64/sm750hdmifb-mesa/glvnd /usr/share/doc/sm750hdmifb-mesa; do
	grep -Fqx "$want_dir" "$work/rpm-contents.txt" ||
		fail "the RPM does not carry the directory $want_dir"
done

# The second build's payload must be the same list and the same bytes.
payload_b=$work/payload-b
rm -rf "$payload_b"
mkdir -p "$payload_b"
rpm2cpio "$rpm_b" >"$work/payload-b.cpio" ||
	fail "rpm2cpio failed on $rpm_b"
(cd "$payload_b" && cpio -idm --quiet <"$work/payload-b.cpio") ||
	fail "cpio failed on $rpm_b"
(
	cd "$payload_b"
	find . \( -type f -o -type l \) -printf '%P\n' | sort
) >"$work/payload-b.list"
(
	cd "$payload_b"
	while IFS= read -r f; do
		if [ -L "$f" ]; then
			printf '%s -> %s\n' "$f" "$(readlink "$f")"
		else
			printf '%s  %s\n' "$(sha256sum "$f" | cut -d' ' -f1)" "$f"
		fi
	done <"$work/payload-b.list"
) >"$work/payload-b.sha256"
diff -u "$payload_list" "$work/payload-b.list" ||
	fail "the two builds ship different payload file lists"
diff -u "$payload_sha" "$work/payload-b.sha256" ||
	fail "the two builds ship different payload bytes"
printf 'payload file list and payload sha256 identical across both builds\n'

# The vendor json is content, not just bytes: it must parse, declare the glvnd
# file format, name the payload library by absolute path and have that path in
# the payload, or a glvnd client would load nothing.
json_rel=usr/lib64/sm750hdmifb-mesa/glvnd/60-sm750hdmifb-mesa.json
json=$payload/$json_rel
[ -f "$json" ] || fail "missing payload file: /$json_rel"
python3 -m json.tool "$json" >/dev/null ||
	fail "/$json_rel is not valid JSON"
json_py='import json, sys; d = json.load(open(sys.argv[1], encoding="utf-8")); print(d[sys.argv[2]][sys.argv[3]] if len(sys.argv) > 3 else d[sys.argv[2]])'
json_format=$(python3 -c "$json_py" "$json" file_format_version) ||
	fail "/$json_rel has no file_format_version"
[ "$json_format" = 1.0.0 ] ||
	fail "/$json_rel file_format_version is '$json_format', expected 1.0.0"
json_lib=$(python3 -c "$json_py" "$json" ICD library_path) ||
	fail "/$json_rel has no ICD.library_path"
[ "$json_lib" = "$prefix/libEGL_mesa.so.0" ] ||
	fail "/$json_rel library_path is '$json_lib', expected '$prefix/libEGL_mesa.so.0'"
[ -e "$payload$json_lib" ] ||
	fail "/$json_rel names $json_lib, which is not in the payload"
printf 'vendor json %s: file_format_version %s, ICD.library_path %s present\n' \
	"/$json_rel" "$json_format" "$json_lib"

# Prefix-only ownership: nothing outside the package tree, nothing that a
# Fedora package owns, nothing under the three host Mesa/glvnd directories.
while IFS= read -r f; do
	case $f in
	usr/lib64/sm750hdmifb-mesa/* | usr/share/doc/sm750hdmifb-mesa/*) ;;
	*) fail "payload path outside the package tree: /$f" ;;
	esac
	case /$f in
	/usr/lib64/dri/* | /usr/lib64/gbm/* | "$vendor_dir"/*)
		fail "payload writes a host Mesa/glvnd path: /$f"
		;;
	esac
done <"$payload_list"
if [ -e "$payload/usr/lib64/dri" ] || [ -e "$payload/usr/lib64/gbm" ] ||
	[ -e "$payload$vendor_dir" ]; then
	fail "the payload tree contains a host driver directory"
fi
# rpm -qf on the payload paths (as absolute host paths) must name no owner,
# proving the package neither replaces nor shares a Fedora-owned file.
while IFS= read -r f; do
	host_path=/$f
	if [ -e "$host_path" ] || [ -L "$host_path" ]; then
		if rpm -qf "$host_path" >/dev/null 2>&1; then
			fail "payload path is already owned by $(rpm -qf "$host_path"): $host_path"
		fi
	else
		rpm -qf "$host_path" >/dev/null 2>&1 &&
			fail "an installed package claims $host_path"
	fi
done <"$payload_list"
# The Fedora files the replace-Fedora route would have overwritten stay owned
# by their packages and untouched here.
for fedora_path in /usr/lib64/libgallium-25.3.6.so /usr/lib64/dri/swrast_dri.so \
	"$vendor_dir/50_mesa.json"; do
	if [ -e "$fedora_path" ]; then
		rpm -qf "$fedora_path" >/dev/null 2>&1 ||
			fail "$fedora_path exists but has no owning package"
	fi
done

# Library properties: SONAME, $ORIGIN-only RUNPATH, patched bytes, no build
# paths, and the libEGL_mesa entry point a driver loader looks for.
for pair in "usr/lib64/sm750hdmifb-mesa/libgallium-25.3.6.so:libgallium-25.3.6.so" \
	"usr/lib64/sm750hdmifb-mesa/libEGL_mesa.so.0.0.0:libEGL_mesa.so.0"; do
	rel=${pair%%:*}
	want_soname=${pair##*:}
	file=$payload/$rel
	[ -f "$file" ] || fail "missing payload file: /$rel"
	soname=$(readelf -d "$file" | sed -n 's/.*SONAME.*\[\(.*\)\].*/\1/p')
	[ "$soname" = "$want_soname" ] ||
		fail "/$rel SONAME is '$soname', expected '$want_soname'"
	rpath=$(patchelf --print-rpath "$file")
	[ "$rpath" = '$ORIGIN' ] ||
		fail "/$rel RUNPATH is '$rpath', expected '\$ORIGIN'"
	printf '%-40s SONAME %-24s RUNPATH %s\n' "/$rel" "$soname" "$rpath"
done
if strings -a "$payload/usr/lib64/sm750hdmifb-mesa/libgallium-25.3.6.so" \
	"$payload/usr/lib64/sm750hdmifb-mesa/libEGL_mesa.so.0.0.0" |
	grep -E '/mnt/|/mega/tmp/|pkgshim|mesa-gallium' >/dev/null; then
	fail "a build tree path survived into the packaged libraries"
fi
[ "$(strings -a "$payload/usr/lib64/sm750hdmifb-mesa/libgallium-25.3.6.so" |
	grep -c sm750hdmidrm)" -ge 1 ] ||
	fail "the packaged libgallium does not name the sm750hdmidrm descriptor"

# The packaged bytes are the validated bytes after patchelf, nothing else.
checkdir=$work/patched
mkdir -p "$checkdir"
install -m 0755 "$stack_src" "$checkdir/libgallium-25.3.6.so"
install -m 0755 "$egl_src" "$checkdir/libEGL_mesa.so.0.0.0"
patchelf --set-rpath '$ORIGIN' "$checkdir/libgallium-25.3.6.so"
patchelf --set-rpath '$ORIGIN' "$checkdir/libEGL_mesa.so.0.0.0"
for f in libgallium-25.3.6.so libEGL_mesa.so.0.0.0; do
	want=$(sha256sum "$checkdir/$f" | cut -d' ' -f1)
	got=$(sha256sum "$payload/usr/lib64/sm750hdmifb-mesa/$f" | cut -d' ' -f1)
	printf '%-28s packaged %s expected %s\n' "$f" "$got" "$want"
	[ "$got" = "$want" ] ||
		fail "$f in the payload is not the validated artifact"
done

# dlopen the payload library by its absolute path (no glvnd, no vendor json
# involved); the object's $ORIGIN runpath resolves its libgallium beside it,
# and the object must export __egl_Main (Mesa's
# vendor entry point) but not eglGetProcAddress (that lives in libEGL itself,
# not the vendor library).
printf '\n--- dlopen through %s ---\n' "$prefix"
LD_LIBRARY_PATH=$payload$prefix python3 - "$payload$prefix/libEGL_mesa.so.0.0.0" <<'PY'
import ctypes
import os
import sys

lib = ctypes.CDLL(sys.argv[1], mode=ctypes.RTLD_GLOBAL | os.RTLD_NOW)
if not hasattr(lib, "__egl_Main"):
    sys.exit("libEGL_mesa does not export __egl_Main")
if hasattr(lib, "eglGetProcAddress"):
    sys.exit("libEGL_mesa unexpectedly exports eglGetProcAddress")
print("dlopen ok: __egl_Main present, eglGetProcAddress absent")
PY

# Rollback reasoning, asserted from the payload itself: every path is inside
# the package tree, the scriptlets are empty, and nothing under the Fedora
# renderer directories is touched, so `rpm -e sm750hdmifb-mesa` removes only
# these files and leaves every software renderer in place.
printf '\nrollback: %s payload entries, all under /usr/lib64/sm750hdmifb-mesa or /usr/share/doc/sm750hdmifb-mesa, empty scriptlets\n' \
	"$(wc -l <"$payload_list")"
note "PASS: reproducible x86_64 RPM, prefix-only payload, exact Mesa pins"

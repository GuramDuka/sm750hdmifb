#!/bin/bash
# Rootless packaging check for the kernel-name SM750 gbm backend stack (T7).
#
# Builds packaging/sm750hdmifb-mesa.spec twice in two fresh topdirs from the
# same measured inputs and requires:
#   - an x86_64 RPM, built reproducibly: identical RPM and SRPM sha256, an
#     identical payload path list, and identical payload file sha256;
#   - the payload is exactly the four selector-05-gbm files at the paths the
#     spike measured (docs/evidence/mesa-gallium/17-gbm-backend-spike.txt):
#     the backend, the private libgallium, the private libEGL and the 05_
#     glvnd vendor file, each with the sha256 the spec pins;
#   - no payload path is owned by another package, and the stock gbm backend,
#     the stock vendor files and the stock 50_mesa.json digest are untouched;
#   - the installed library properties: SONAMEs, the private NEEDED and
#     RUNPATH $ORIGIN, the vendor json parsed and absolute, the vendor name
#     sorting before 10_nvidia.json and 50_mesa.json;
#   - exact mesa-libEGL, mesa-dri-drivers and mesa-libgbm version pins, no
#     other Mesa requirement, and the installed Mesa NEVRA matching the pins;
#   - empty scriptlets (erasing the package only removes its four files), no
#     build-path strings in the payload, and a dlopen that reaches __egl_Main;
#   - the installer helper pin, path and NEVRA matching this build.
#
# The four legacy selector tokens (a 60_ vendor name and the two environment
# variables that selected the old private prefix) must not reappear in the
# spec, the README or the helper. The guard assembles the three tokens from
# parts so this check file itself names none of them, as the T7 changed-check
# rule requires of every file that describes selection.
#
# Usage: tests/check-mesa-rpm.sh            (non-destructive; scratch transcript)
#        SM750_MESA_RPM_CAPTURE=docs/evidence/mesa-gallium/19-package-gbm.txt \
#          tests/check-mesa-rpm.sh          (explicit append-only capture)
# Environment:
#   MESA_SELECTOR_GBM     measured build output (default
#                         /mega/tmp/sm750/mesa-gallium/selector-05-gbm)
#   SM750_MESA_RPM_WORK   scratch root (default /mega/tmp/sm750/check-mesa-rpm);
#                         the helper's fixed RPM_PATH is rebased onto it, and a
#                         control below proves the rebase with a second root
#   SM750_MESA_RPM_RUN    run root for the transcript (default
#                         /mega/tmp/sm750/mesa-rpm-run); a plain run writes
#                         only here, never to a tracked file
#   SM750_MESA_RPM_EVIDENCE  transcript path (default
#                         $SM750_MESA_RPM_RUN/check-mesa-rpm.txt); when set
#                         explicitly it must lie outside the project tree and
#                         not be tracked by git, because the transcript is
#                         truncated per run
#   SM750_MESA_RPM_CAPTURE   explicit capture mode: append the run to this file
#                         with a dated header and a prefix-digest guard; the
#                         only way to add a run to a tracked transcript
set -euo pipefail
export LC_ALL=C
export LANG=C
export TZ=UTC

project_dir=$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)
spec=$project_dir/packaging/sm750hdmifb-mesa.spec
readme=$project_dir/packaging/sm750hdmifb-mesa.README
helper=$project_dir/packaging/sm750-mesa.sh
work=${SM750_MESA_RPM_WORK:-/mega/tmp/sm750/check-mesa-rpm}
selector=${MESA_SELECTOR_GBM:-/mega/tmp/sm750/mesa-gallium/selector-05-gbm}
run_root=${SM750_MESA_RPM_RUN:-/mega/tmp/sm750/mesa-rpm-run}
tracked_rel=docs/evidence/mesa-gallium/19-package-gbm.txt
capture=${SM750_MESA_RPM_CAPTURE:-}

fail() {
	printf 'check-mesa-rpm: %s\n' "$*" >&2
	exit 1
}
note() { printf 'check-mesa-rpm: %s\n' "$*"; }
log_header() {
	printf '\n=== %s ===\n' "$*"
	printf 'utc: %s\n' "$(date -u +%Y-%m-%dT%H:%M:%SZ)"
}

is_tracked() { # path
	local out
	out=$(git -C "$project_dir" ls-files --error-unmatch -- "$1" 2>/dev/null) ||
		return 1
	[ -n "$out" ]
}
inside_project() { # path
	case "$1" in
	"$project_dir"|"$project_dir"/*) return 0 ;;
	esac
	return 1
}
resolve_path() { # path as given -> absolute, relative to the project tree
	case $1 in
	/*) printf '%s' "$1" ;;
	*) printf '%s/%s' "$project_dir" "$1" ;;
	esac
}
if [ -n "$capture" ]; then
	capture=$(resolve_path "$capture")
	if [ -e "$capture" ] && ! is_tracked "$capture"; then
		fail "refusing to append the capture to $capture: it already exists and is not tracked by git, so it is neither a pinned transcript nor a file this tree records; choose a tracked transcript, or remove the scratch file"
	fi
	transcript=$capture
	capture_mode=1
else
	evidence=$(resolve_path "${SM750_MESA_RPM_EVIDENCE:-$run_root/check-mesa-rpm.txt}")
	if inside_project "$evidence" && [ "${SM750_MESA_RPM_EVIDENCE:-}" != "" ]; then
		fail "refusing to write the transcript to $evidence: it is inside the project tree, so a plain run would rewrite a pinned file. Use SM750_MESA_RPM_CAPTURE=<tracked transcript> for an explicit append-only capture, or leave the path unset (default $run_root/check-mesa-rpm.txt)"
	fi
	if is_tracked "$evidence"; then
		fail "refusing to write the transcript to the tracked file $evidence; use SM750_MESA_RPM_CAPTURE=<path> for an explicit append-only capture"
	fi
	transcript=$evidence
	capture_mode=0
fi
tracked_abs=$(realpath -m -- "$project_dir/$tracked_rel")

[ "$(id -u)" -ne 0 ] ||
	fail "run this as the normal user; rpmbuild and the inspection must stay rootless"
command -v rpmbuild >/dev/null || fail "rpmbuild not found"
command -v cpio >/dev/null || fail "cpio not found"
for f in "$spec" "$readme" "$helper"; do
	[ -e "$f" ] || fail "missing input: $f"
done
for f in "$selector/MANIFEST" "$selector/SHA256SUMS"; do
	[ -e "$f" ] ||
		fail "missing $f (run mesa/build.sh --clean under $selector)"
done

# Parse the spec instead of duplicating its constants here.
spec_value() { # field-regex
	sed -n "s/^$1[[:space:]]\{1,\}//p" "$spec" | head -n 1
}
version=$(spec_value 'Version:')
[ "$version" = 25.3.6 ] || fail "unexpected Version '$version' in the spec"
rel_base=$(spec_value 'Release:')
rel_base=${rel_base%\%\{\?dist\}}
dist=$(rpm --eval '%{?dist}')
release=$rel_base$dist
source_date_epoch=$(spec_value '%global source_date_epoch')
[ -n "$source_date_epoch" ] || fail "the spec has no source_date_epoch"
backend_sha=$(spec_value '%global backend_sha256')
libgallium_sha=$(spec_value '%global stack_libgallium_sha256')
libegl_sha=$(spec_value '%global stack_libegl_sha256')
json_sha=$(spec_value '%global vendor_json_sha256')
for v in "$backend_sha" "$libgallium_sha" "$libegl_sha" "$json_sha"; do
	[ -n "$v" ] || fail "the spec is missing one of the four payload sha256 globals"
done
echo_opts=$(spec_value '%global __os_install_post')
[ "$echo_opts" = '%{nil}' ] ||
	fail "the spec must disable __os_install_post so the packaged bytes are the measured bytes"

libdir=/usr/lib64/gbm
vendor_dir=/usr/share/glvnd/egl_vendor.d
backend=$libdir/sm750hdmidrm_gbm.so
libgallium=$libdir/libgallium-sm750hdmifb-$version.so
libegl=$libdir/libEGL_sm750hdmifb.so.0
vendor_json=$vendor_dir/05_sm750hdmifb-mesa.json
expected_files=$(printf '%s\n' "$backend" "$libgallium" "$libegl" "$vendor_json" | sort)

# The measured build output is the source of record: the MANIFEST names the
# four install paths, SHA256SUMS the four digests, and the spec must agree with
# both before anything is built.
[ "$(wc -l <"$selector/MANIFEST")" -eq 4 ] ||
	fail "$selector/MANIFEST does not list exactly four files"
[ "$(sort "$selector/MANIFEST")" = "$(printf '%s\n' \
	"lib/sm750hdmidrm_gbm.so $backend" \
	"lib/libgallium-sm750hdmifb-$version.so $libgallium" \
	"lib/libEGL_sm750hdmifb.so.0 $libegl" \
	"05_sm750hdmifb-mesa.json $vendor_json" | sort)" ] ||
	fail "$selector/MANIFEST does not name the four measured install paths"
(cd "$selector" && sha256sum --quiet -c SHA256SUMS) ||
	fail "$selector is not the measured selector-05-gbm output"
[ "$(sha256sum "$selector/lib/sm750hdmidrm_gbm.so" | cut -d' ' -f1)" = "$backend_sha" ] ||
	fail "the selector backend is not the sha256 the spec pins"
[ "$(sha256sum "$selector/lib/libgallium-sm750hdmifb-$version.so" | cut -d' ' -f1)" = "$libgallium_sha" ] ||
	fail "the selector libgallium is not the sha256 the spec pins"
[ "$(sha256sum "$selector/lib/libEGL_sm750hdmifb.so.0" | cut -d' ' -f1)" = "$libegl_sha" ] ||
	fail "the selector libEGL is not the sha256 the spec pins"
[ "$(sha256sum "$selector/05_sm750hdmifb-mesa.json" | cut -d' ' -f1)" = "$json_sha" ] ||
	fail "the selector vendor json is not the sha256 the spec pins"

mkdir -p "$(dirname -- "$transcript")" "$work"
# Guard 1 (scratch mode): the run may not write a tracked file. Guard 2
# (capture mode): every byte that existed before the run must survive, and the
# run may only append. Guard 3 (both modes, in finish): the tracked evidence
# transcript must have the same `git status --short` line after the run as
# before it, so this check catches its own destructive behaviour instead of
# trusting that the write mode is right.
if [ "$capture_mode" -eq 0 ] &&
	[ -n "$(git -C "$project_dir" status --short -- "$tracked_rel" 2>/dev/null)" ]; then
	fail "refusing to run: $tracked_rel is already modified, so the transcript guard could not attribute a change to this run; commit or restore it first (or use SM750_MESA_RPM_CAPTURE for an append)"
fi
status_before=$(git -C "$project_dir" status --short -- "$tracked_rel" 2>/dev/null || true)
capture_prefix_bytes=
capture_prefix_sha=
if [ "$capture_mode" -eq 1 ] && [ -e "$transcript" ]; then
	capture_prefix_bytes=$(stat -c %s -- "$transcript")
	capture_prefix_sha=$(head -c "$capture_prefix_bytes" -- "$transcript" | sha256sum)
fi
finish() {
	rc=$?
	[ "$rc" -eq 0 ] || tail -n 60 -- "$transcript" >&2
	if [ -n "${capture_prefix_sha:-}" ]; then
		if [ "$(head -c "$capture_prefix_bytes" -- "$transcript" | sha256sum)" != \
			"$capture_prefix_sha" ]; then
			printf 'check-mesa-rpm: GUARD: capture rewrote the first %s bytes of %s\n' \
				"$capture_prefix_bytes" "$transcript" >&2
			exit 1
		fi
	fi
	status_after=$(git -C "$project_dir" status --short -- "$tracked_rel" 2>/dev/null || true)
	if [ "$status_after" != "$status_before" ]; then
		if ! { [ "$capture_mode" -eq 1 ] &&
			[ "$(realpath -m -- "$transcript")" = "$tracked_abs" ]; }; then
			printf 'check-mesa-rpm: GUARD: this run modified %s (status now: %s); the check must not rewrite evidence\n' \
				"$tracked_rel" "$status_after" >&2
			exit 1
		fi
	fi
	exit "$rc"
}
trap finish EXIT
if [ "$capture_mode" -eq 1 ]; then
	printf '\n=== capture run %s commit %s ===\n' \
		"$(date -u +%Y-%m-%dT%H:%M:%SZ)" \
		"$(git -C "$project_dir" rev-parse --short HEAD 2>/dev/null || printf unknown)" \
		>>"$transcript"
	exec > >(tee -a "$transcript") 2>&1
else
	: >"$transcript"
	exec > >(tee "$transcript") 2>&1
fi

log_header "check-mesa-rpm: $spec"
printf 'version-release: %s-%s\nsource_date_epoch: %s\nwork: %s\nselector: %s\n' \
	"$version" "$release" "$source_date_epoch" "$work" "$selector"
printf 'payload pins:\n  %s  %s\n  %s  %s\n  %s  %s\n  %s  %s\n' \
	"$backend_sha" "$backend" "$libgallium_sha" "$libgallium" \
	"$libegl_sha" "$libegl" "$json_sha" "$vendor_json"

log_header "changed checks versus the superseded prefix-only package (reason per check)"
cat <<'REASONS'
- payload path list: four measured install paths instead of a private prefix
  tree; the spike measured selection at /usr/lib64/gbm and the 05_ vendor file,
  and a prefix needs an environment variable, which T7 forbids.
- vendor file name and library_path: 05_sm750hdmifb-mesa.json with the
  absolute private libEGL path instead of a 60_ file under the prefix; glvnd
  reads vendor files in filename order and the private EGL must be the first
  vendor for the SM750 display, with no environment override.
- patchelf byte-equivalence check and its patchelf requirement: removed. The
  measured bytes already carry RUNPATH $ORIGIN; patching them would change the
  payload sha256 the spec pins and the spike validated.
- ownership check: narrowed from "every payload path lies under the prefix" to
  "no payload path is owned by another package", because the measured paths are
  inside shared directories and a file conflict, not a location, is the risk.
  `/usr/lib64/gbm` itself is owned by nvidia-driver-libs-580.196.07-1.fc42;
  adding uniquely named files to another package's directory is legal rpm
  behaviour, so the payload paths are the check. rpm answers an owner query in
  two shapes: `rpm -qa --filesbypkg` prints the bare package name (measured
  here with rpm 6.0.2) and `rpm -qf` prints name-version-release.arch, so the
  check parses name, name-version-release and name-version-release.arch from
  the header of the RPM it just built and accepts an owner only on exact
  equality with one of those three strings. A prefix match would also accept
  sm750hdmifb-mesa-tools or sm750hdmifb-mesa-docs, and a NEVRA-only match
  failed the installed package because filesbypkg prints the bare name; the
  planted control below fails the run if either half of that rule regresses.
  The arm runs in both states: an installed path is confirmed with rpm -qf,
  an absent path has no rpmdb answer, and both compare through the same
  parsed predicate. Reason: absence must not read as success.
  Evidence: this transcript, the ownership lines below, measured with the
  package installed and against the built header.
- desktop dlopen check: kept, but against the private libEGL at its measured
  path; the payload's RUNPATH resolves the private libgallium, so no
  environment variable is needed for the check either.
- rpmbuild invocation: the caller-only --define "_buildhost
  reproducible.sm750" is removed; packaging/sm750hdmifb-mesa.spec pins the
  value with %global _buildhost, so a plain rpmbuild reproduces the helper
  digest instead of shipping the build host name (725bd213..., 4903550 bytes
  on deneb). Reason: the pin must not depend on a define only this test
  passes. Evidence: this transcript, the build 1/2 sha256 lines below.
REASONS

# Build once into $1; echoes the RPM and SRPM sha256 as "rpm srpm".
build_once() {
	local topdir=$1 out
	mkdir -p "$topdir"/{SOURCES,SPECS,BUILD,BUILDROOT,RPMS,SRPMS}
	install -m 0644 "$spec" "$topdir/SPECS/sm750hdmifb-mesa.spec"
	install -m 0644 "$selector/lib/sm750hdmidrm_gbm.so" \
		"$topdir/SOURCES/sm750hdmidrm_gbm.so"
	install -m 0644 "$selector/lib/libgallium-sm750hdmifb-$version.so" \
		"$topdir/SOURCES/libgallium-sm750hdmifb-$version.so"
	install -m 0644 "$selector/lib/libEGL_sm750hdmifb.so.0" \
		"$topdir/SOURCES/libEGL_sm750hdmifb.so.0"
	install -m 0644 "$selector/05_sm750hdmifb-mesa.json" \
		"$topdir/SOURCES/05_sm750hdmifb-mesa.json"
	install -m 0644 "$readme" "$topdir/SOURCES/sm750hdmifb-mesa.README"
	touch -d "@$source_date_epoch" "$topdir/SOURCES/"* "$topdir/SPECS/"*
	mkdir -p "$work/tmp"
	SOURCE_DATE_EPOCH=$source_date_epoch TMPDIR=$work/tmp \
		rpmbuild -ba \
		--define "_topdir $topdir" \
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

rm -rf "$work/rt-a" "$work/rt-b" "$work/payload" "$work/payload-b"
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
helper_sha=$(sed -n 's/^RPM_SHA256=//p' "$helper" | head -n 1)
[ -n "$helper_sha" ] || fail "no RPM_SHA256 pin in $helper"
[ "$helper_sha" = "$sha_a" ] ||
	fail "$helper pins '$helper_sha', the rebuild is $sha_a; update RPM_SHA256"
helper_path=$(sed -n 's/^RPM_PATH=//p' "$helper" | head -n 1)
# The helper keeps RPM_PATH as a $VARIABLE template so that a release bump edits
# one line; expand it from the helper's own constants before comparing, instead
# of comparing a basename of the literal template text.
helper_package=$(sed -n 's/^PACKAGE=//p' "$helper" | head -n 1)
helper_version=$(sed -n 's/^VERSION=//p' "$helper" | head -n 1)
helper_release=$(sed -n 's/^RELEASE=//p' "$helper" | head -n 1)
helper_arch=$(sed -n 's/^ARCH=//p' "$helper" | head -n 1)
for helper_value in "$helper_path" "$helper_package" "$helper_version" \
	"$helper_release" "$helper_arch"; do
	[ -n "$helper_value" ] || fail "an empty constant in $helper"
done
expanded_path=$helper_path
expanded_path=${expanded_path//'$ARCH'/$helper_arch}
expanded_path=${expanded_path//'$PACKAGE'/$helper_package}
expanded_path=${expanded_path//'$VERSION'/$helper_version}
expanded_path=${expanded_path//'$RELEASE'/$helper_release}
# The helper names the default scratch root. A non-default SM750_MESA_RPM_WORK
# moves the whole tree, so rebase the helper's path onto the active $work;
# without this the documented override failed at the comparison below although
# the build it pinned was correct.
helper_root=/mega/tmp/sm750/check-mesa-rpm
rebase_work() { # expanded-path active-work
	local p=$1 w=$2
	case "$p" in
		"$helper_root"/*) p=$w/${p#"$helper_root"/} ;;
	esac
	printf '%s' "$p"
}
template_path=$expanded_path
expanded_path=$(rebase_work "$expanded_path" "$work")
[ "$expanded_path" = "$rpm_a" ] ||
	fail "$helper installs '$expanded_path', the rebuild is '$rpm_a'"
# Control: the documented non-default invocation must rebase to the same
# relative layout, so the function above is exercised without a second build.
control_work=/mega/tmp/sm750/check-mesa-rpm-control
control_path=$(rebase_work "$template_path" "$control_work")
[ "$control_path" = "$control_work/rt-a/RPMS/$helper_arch/$helper_package-$helper_version-$helper_release.$helper_arch.rpm" ] ||
	fail "the SM750_MESA_RPM_WORK control did not rebase to the expected path: $control_path"
printf 'WORK override control: %s\n' "$control_path"
# The helper installs the rt-a path this script built, so the pin above and the
# path must both name the same artifact.
printf 'installer pin matches the rebuilt RPM: %s\n' "$helper_sha"
printf 'installer path matches the rebuilt RPM: %s\n' "$expanded_path"

# Package identity.
identity=$(rpm -qp --qf '%{NAME} %{VERSION}-%{RELEASE} %{ARCH}\n' "$rpm_a")
[ "$identity" = "sm750hdmifb-mesa $version-$release x86_64" ] ||
	fail "unexpected package identity: $identity"
[ "$(rpm -qp --qf '%{BUILDTIME}' "$rpm_a")" = "$source_date_epoch" ] ||
	fail "BUILDTIME is not pinned to source_date_epoch"
printf 'identity: %s\n' "$identity"

# Empty scriptlets: erasing the package cannot run an updater.
[ -z "$(rpm -qp --scripts "$rpm_a")" ] ||
	fail "the package carries scriptlets: $(rpm -qp --scripts "$rpm_a")"
printf 'scriptlets: none\n'

# Exact Mesa pins, and nothing else requesting Mesa.
requires=$(rpm -qpR "$rpm_a")
printf '\n--- rpm -qpR ---\n%s\n' "$requires"
for pin in "mesa-libEGL = $version-3.fc43" "mesa-dri-drivers = $version-3.fc43" \
	"mesa-libgbm = $version-3.fc43"; do
	printf '%s\n' "$requires" | grep -Fqx "$pin" ||
		fail "missing exact requirement: $pin"
done
printf '%s\n' "$requires" |
	grep -E '^mesa-(libEGL|dri-drivers|libgbm)([[:space:]<>=]|$)' |
	grep -vF -e "mesa-libEGL = $version-3.fc43" \
		-e "mesa-dri-drivers = $version-3.fc43" \
		-e "mesa-libgbm = $version-3.fc43" >/dev/null &&
	fail "an unpinned or additional Mesa requirement is present"
printf 'exact Mesa pins: %s-3.fc43 (three, nothing else)\n' "$version"

# The intra-package NEEDED must be satisfiable from the same transaction, and
# no payload file may provide a distribution SONAME (that would let another
# package bind our private copy).
provides=$(rpm -qp --provides "$rpm_a")
printf '\n--- rpm -qp --provides ---\n%s\n' "$provides"
printf '%s\n' "$requires" | grep -Fq "libgallium-sm750hdmifb-$version.so" ||
	fail "the payload does not record the private libgallium NEEDED"
printf '%s\n' "$provides" | grep -Fq "libgallium-sm750hdmifb-$version.so" ||
	fail "the private libgallium SONAME is not provided by the same package"
# Every automatic private requirement must be matched verbatim by an explicit
# Provides line; with AutoProv off an unmatched one makes the package
# uninstallable even though the build succeeds.
while IFS= read -r req; do
	[ -n "$req" ] || continue
	printf '%s\n' "$provides" | grep -Fqx "$req" ||
		fail "the package requires '$req' but does not provide it"
done <<EOF
$(printf '%s\n' "$requires" | grep -F "libgallium-sm750hdmifb-$version.so" || true)
EOF
# rpm prints every library provide as NAME(VERSION)(64bit); VERSION is empty or
# repeats the ELF version-definition name. The pre-repair regex required
# whitespace or end-of-line after the bare SONAME, so it could never match a
# provide line and the arm reported success without inspecting anything (T7
# review N1). Cut the name at the first "(" and compare fixed strings.
provided_sonames() {
	sed 's/(.*//' |
		grep -Fx -e 'libgbm.so.1' -e 'libEGL_mesa.so.0' \
			-e "libgallium-$version.so" ||
		true
}
hits=$(printf '%s\n' "$provides" | provided_sonames)
[ -z "$hits" ] ||
	fail "the package provides a distribution SONAME: $hits"
# Negative control: the same function must match both provide forms rpm emits,
# or a later edit could silence the arm without failing anything.
for control in "libgallium-$version.so()(64bit)" \
	"libgallium-$version.so(libgallium-$version.so)(64bit)"; do
	printf '%s\n' "$control" | provided_sonames |
		grep -Fqx "libgallium-$version.so" ||
		fail "negative control: the SONAME guard did not match '$control'"
done
printf 'guard negative control: %s and %s both match\n' \
	"libgallium-$version.so()(64bit)" \
	"libgallium-$version.so(libgallium-$version.so)(64bit)"
printf 'private NEEDED satisfied inside the package; no distribution SONAME provided (negative control fires)\n'

# Payload: one path list, one sha256 list, both compared across the builds.
payload=$work/payload
mkdir -p "$payload"
# Stage the cpio stream: cpio stops at the trailer while rpm2cpio still writes
# padding, and pipefail would report SIGPIPE (141) on success.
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
[ "$(wc -l <"$payload_list")" -eq 4 ] ||
	fail "expected the four measured payload files, found $(wc -l <"$payload_list")"
printf '%s\n' "$(sed 's|^|/|' "$payload_list")" |
	sort >"$work/payload.installed"
[ "$(cat "$work/payload.installed")" = "$expected_files" ] ||
	fail "the payload paths are not the four measured paths"
rpm -qpl "$rpm_a" >"$work/rpm-contents.txt" ||
	fail "rpm -qpl failed on $rpm_a"
[ "$(sort "$work/rpm-contents.txt")" = "$expected_files" ] ||
	fail "rpm -qpl lists $(tr '\n' ' ' <"$work/rpm-contents.txt"), not the four measured paths"
printf 'rpm -qpl matches the four measured paths\n'

# Per-file digests are the measured digests, for both builds.
check_payload_sha() { # extracted payload dir
	local dir=$1 f want got
	while IFS= read -r f; do
		case $f in
		usr/lib64/gbm/sm750hdmidrm_gbm.so) want=$backend_sha ;;
		usr/lib64/gbm/libgallium-sm750hdmifb-$version.so) want=$libgallium_sha ;;
		usr/lib64/gbm/libEGL_sm750hdmifb.so.0) want=$libegl_sha ;;
		usr/share/glvnd/egl_vendor.d/05_sm750hdmifb-mesa.json) want=$json_sha ;;
		*) fail "unexpected payload path /$f" ;;
		esac
		got=$(sha256sum "$dir/$f" | cut -d' ' -f1)
		[ "$got" = "$want" ] ||
			fail "/$f is $got in the payload, the spec pins $want"
		printf '  /%s %s\n' "$f" "$got"
	done <"$payload_list"
}
check_payload_sha "$payload"

payload_b=$work/payload-b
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
	fail "the two builds ship different payload path lists"
diff -u "$payload_sha" "$work/payload-b.sha256" ||
	fail "the two builds ship different payload bytes"
printf 'payload path list and payload sha256 identical across both builds\n'

# No build-path string may survive in the payload.
if grep -a -F -e "$work" -e "$project_dir" -e "$selector" \
	"$payload/usr/lib64/gbm/sm750hdmidrm_gbm.so" \
	"$payload/usr/lib64/gbm/libgallium-sm750hdmifb-$version.so" \
	"$payload/usr/lib64/gbm/libEGL_sm750hdmifb.so.0" >/dev/null; then
	fail "the payload carries a build path string"
fi
printf 'no build-path string in the payload\n'

# Installed library properties: SONAME, the private NEEDED, RUNPATH $ORIGIN.
readelf -d "$payload/usr/lib64/gbm/sm750hdmidrm_gbm.so" >"$work/readelf-backend.txt"
readelf -d "$payload/usr/lib64/gbm/libEGL_sm750hdmifb.so.0" >"$work/readelf-egl.txt"
for pair in \
	"$work/readelf-backend.txt:sm750hdmidrm_gbm.so" \
	"$work/readelf-egl.txt:libEGL_sm750hdmifb.so.0"; do
	file=${pair%:*}
	soname=${pair#*:}
	grep -F "Library soname: [$soname]" "$file" >/dev/null ||
		fail "$soname: missing SONAME"
	grep -F "Shared library: [libgallium-sm750hdmifb-$version.so]" "$file" >/dev/null ||
		fail "$soname: missing NEEDED libgallium-sm750hdmifb-$version.so"
	grep -F 'Library runpath: [$ORIGIN]' "$file" >/dev/null ||
		fail "$soname: RUNPATH is not \$ORIGIN"
	grep -F 'Library rpath:' "$file" >/dev/null &&
		fail "$soname: carries a DT_RPATH, not only a RUNPATH"
	printf '%s: SONAME %s, NEEDED private libgallium, RUNPATH $ORIGIN\n' "$soname" "$soname"
done
grep -F "Shared library: [libgbm.so.1]" "$work/readelf-egl.txt" >/dev/null ||
	fail "the private libEGL does not link the distribution libgbm.so.1"

# libgallium itself carries RUNPATH [$ORIGIN], like the backend and the private
# libEGL. The four sha256 pins above require the bytes unchanged, so the spec
# ignores exactly check-rpaths bit 0x0002 (docs/PACKAGING-RPM.md section 11);
# assert the value so a rebuild that changes the path is visible.
readelf -d "$payload/usr/lib64/gbm/libgallium-sm750hdmifb-$version.so" \
	>"$work/readelf-gallium.txt"
gallium_runpath=$(sed -n 's/.*Library runpath: \[\(.*\)\]$/\1/p' \
	"$work/readelf-gallium.txt")
[ "$gallium_runpath" = '$ORIGIN' ] ||
	fail "the libgallium RUNPATH is '$gallium_runpath', not the measured \$ORIGIN"
printf 'libgallium: RUNPATH %s (set by the Mesa build, kept because the sha256 is pinned)\n' \
	"$gallium_runpath"

# The vendor json is content, not just bytes: it must parse, declare the glvnd
# file format, name the private libEGL by absolute path and sort first.
json=$payload/usr/share/glvnd/egl_vendor.d/05_sm750hdmifb-mesa.json
python3 -m json.tool "$json" >/dev/null ||
	fail "/$vendor_json is not valid JSON"
json_py='import json, sys; d = json.load(open(sys.argv[1], encoding="utf-8")); print(d[sys.argv[2]][sys.argv[3]] if len(sys.argv) > 3 else d[sys.argv[2]])'
json_format=$(python3 -c "$json_py" "$json" file_format_version) ||
	fail "/$vendor_json has no file_format_version"
[ "$json_format" = 1.0.0 ] ||
	fail "/$vendor_json file_format_version is '$json_format', expected 1.0.0"
json_lib=$(python3 -c "$json_py" "$json" ICD library_path) ||
	fail "/$vendor_json has no ICD.library_path"
case $json_lib in
/*) ;;
*) fail "/$vendor_json library_path '$json_lib' is not absolute" ;;
esac
[ "$json_lib" = "$libegl" ] ||
	fail "/$vendor_json library_path is '$json_lib', expected '$libegl'"
[ -e "$payload$json_lib" ] ||
	fail "/$vendor_json names $json_lib, which is not in the payload"
first_vendor=$(printf '%s\n' \
	"$(basename "$vendor_json")" 10_nvidia.json 50_mesa.json |
	LC_ALL=C sort | head -n 1)
[ "$first_vendor" = "$(basename "$vendor_json")" ] ||
	fail "/$vendor_json does not sort before 10_nvidia.json and 50_mesa.json"
printf 'vendor json: file_format_version %s, ICD.library_path %s (first vendor)\n' \
	"$json_format" "$json_lib"

# The payload must load: the private libEGL exports __egl_Main, and its
# RUNPATH resolves the private libgallium beside it.
nm -D --defined-only "$payload/usr/lib64/gbm/sm750hdmidrm_gbm.so" |
	grep -Fq ' gbmint_get_backend' ||
	fail "the packaged backend does not export gbmint_get_backend"
python3 - "$payload$libegl" <<'PY'
import ctypes
import os
import sys

lib = ctypes.CDLL(sys.argv[1], mode=os.RTLD_NOW | os.RTLD_LOCAL)
if not hasattr(lib, "__egl_Main"):
    sys.exit("the packaged libEGL does not export __egl_Main")
print("dlopen ok: the packaged libEGL exports __egl_Main and resolves its RUNPATH")
PY

# Footprint on the host: no payload path may be owned by another package, and
# the stock gbm backend, vendor files and 50_mesa.json must be untouched.
# rpm reports an owner in two shapes: `rpm -qa --filesbypkg` prints the bare
# package NAME (rpm 6.0.2 here, measured) and `rpm -qf` prints
# NAME-VERSION-RELEASE.ARCH. Both arms below compare through one predicate
# built by parsing the header of the RPM this run built, exactly. A prefix
# match would also accept sm750hdmifb-mesa-tools and sm750hdmifb-mesa-docs; a
# NEVRA-only exact match failed the installed package because filesbypkg
# prints the bare name. The predicate works in both states: an absent path has
# no rpmdb answer, so the filesbypkg arm decides, and an installed path is
# confirmed with rpm -qf.
pkg_name=$(rpm -qp --qf '%{NAME}' "$rpm_a")
pkg_version_release=$(rpm -qp --qf '%{VERSION}-%{RELEASE}' "$rpm_a")
pkg_arch=$(rpm -qp --qf '%{ARCH}' "$rpm_a")
pkg_nvr=$pkg_name-$pkg_version_release
pkg_nevra=$pkg_nvr.$pkg_arch
[ "$pkg_name" = "sm750hdmifb-mesa" ] ||
	fail "the built RPM is named '$pkg_name', not sm750hdmifb-mesa"
own_owner() { # rpm owner string; empty means the path is unowned
	case $1 in
	'') return 0 ;;
	"$pkg_name" | "$pkg_nvr" | "$pkg_nevra") return 0 ;;
	esac
	return 1
}
# Planted control for the predicate itself: accept every shape of this
# package, reject a prefix extension of its name and the measured foreign
# owner of /usr/lib64/gbm. A predicate that cannot fail is not a check.
for own in "$pkg_name" "$pkg_nvr" "$pkg_nevra"; do
	own_owner "$own" ||
		fail "ownership predicate rejects its own package form '$own'"
done
for foreign in "$pkg_name-tools" "$pkg_name-docs" \
	"$pkg_name-tools-0.6.20-5.fc43.x86_64" \
	nvidia-driver-libs-580.196.07-1.fc42.x86_64; do
	own_owner "$foreign" &&
		fail "ownership predicate accepts the foreign owner '$foreign'"
done
printf 'ownership predicate control: accepts %s, %s, %s; rejects %s-tools, %s-docs and nvidia-driver-libs-580.196.07-1.fc42.x86_64\n' \
	"$pkg_name" "$pkg_nvr" "$pkg_nevra" "$pkg_name" "$pkg_name"
filesbypkg=$work/rpm-filesbypkg.txt
rpmdb_err=$work/rpm-filesbypkg.err
LC_ALL=C rpm -qa --filesbypkg >"$filesbypkg" 2>"$rpmdb_err" ||
	fail "rpm -qa --filesbypkg failed"
# rpm pads the skipped header number with blanks; strip trailing blanks so the
# committed transcript stays clean for ./tests/check-whitespace.sh.
sed 's/[[:blank:]]*$//' "$rpmdb_err" | sed '/^$/d' || true
for path in "$backend" "$libgallium" "$libegl" "$vendor_json"; do
	owners=$(awk -v p="$path" '$2 == p { print $1 }' "$filesbypkg" |
		LC_ALL=C sort -u)
	while IFS= read -r owner; do
		own_owner "$owner" ||
			fail "$path is owned by '$owner'; the package may not take it over (accepted owners: $pkg_name, $pkg_nvr, $pkg_nevra)"
	done <<<"$owners"
	if [ -e "$path" ]; then
		owner=$(rpm -qf "$path" 2>/dev/null) ||
			fail "rpm -qf $path failed although the path exists"
		own_owner "$owner" ||
			fail "$path exists and is owned by '$owner' (accepted owners: $pkg_name, $pkg_nvr, $pkg_nevra)"
	fi
done
[ "$(sha256sum /usr/share/glvnd/egl_vendor.d/50_mesa.json | cut -d' ' -f1)" = \
	cd3881df4227c13ca7f9cfe6c78820f21d5f7a00a41b299214f6f827e63be369 ] ||
	fail "the stock 50_mesa.json digest changed"
if [ -e "$libdir/dri_gbm.so" ]; then
	[ "$(sha256sum "$libdir/dri_gbm.so" | cut -d' ' -f1)" = \
		182ec3db4bc862720dbbb45d63978bb22880466b55808fdab47b78628a0f3234 ] ||
		fail "the stock dri_gbm.so digest changed"
fi
for stock in "$libdir/dri_gbm.so" "$libdir/nvidia-drm_gbm.so"; do
	[ -e "$stock" ] || fail "the stock gbm file $stock disappeared"
done
printf 'ownership clean: no payload path owned by another package (rpm -qa --filesbypkg name form and rpm -qf NEVRA form, both compared exactly; installed and pristine states); stock dri_gbm.so, nvidia-drm_gbm.so and 50_mesa.json unchanged\n'

# The spec's %files block is exactly the four paths and nothing else.
files_block=$(sed -n '/^%files$/,/^%changelog$/p' "$spec" | sed '1d;$d')
[ "$(printf '%s\n' "$files_block" | sed '/^$/d' | wc -l)" -eq 4 ] ||
	fail "the %%files block does not list exactly four entries"
printf '%s\n' "$files_block" | grep -q '^%doc' &&
	fail "the payload must be exactly four files; %%doc would add a fifth"
grep -Fq 'BuildRequires' "$spec" &&
	fail "the spec has a BuildRequires; nothing is compiled or patched"
grep -Fq 'patchelf' "$spec" &&
	fail "the spec still names patchelf; the measured bytes are shipped unpatched"
printf 'spec %%files: four entries, no %%doc, no BuildRequires, no patchelf\n'

# The installed Mesa NEVRA must match the three pins (docs/PACKAGING-RPM.md
# section 11 states the same command as the operational rule).
pins=$(sed -n 's/^Requires:[[:space:]]*\(mesa-[A-Za-z-]*\) = \(.*\)$/\1 \2/p' "$spec")
[ "$(printf '%s\n' "$pins" | wc -l)" -eq 3 ] ||
	fail "the spec does not carry exactly three Mesa pins"
while read -r pkg want; do
	want=${want//%\{version\}/$version}
	got=$(rpm -q --qf '%{VERSION}-%{RELEASE}' "$pkg") ||
		fail "the Mesa package $pkg is not installed"
	[ "$got" = "$want" ] ||
		fail "Mesa drift: $pkg $got, the spec pins $want; rebuild this package after the Mesa update"
	printf 'mesa pin: %s = %s (installed %s)\n' "$pkg" "$want" "$got"
done <<<"$pins"

# The four legacy selector tokens must not reappear in the files that describe
# selection. The tokens are assembled from parts so this guard file itself
# names none of them.
legacy_vendor='60-sm750hdmifb''-mesa.json'
legacy_gbm_env='LD_LIBRARY''_PATH'
legacy_egl_env='__EGL_VENDOR''_LIBRARY_FILENAMES'
for f in "$spec" "$readme" "$helper"; do
	for token in "$legacy_vendor" "$legacy_gbm_env" "$legacy_egl_env"; do
		if grep -Fq "$token" "$f"; then
			fail "$f still names the legacy selector token; selection is by kernel driver name, with no environment variable"
		fi
	done
done
printf 'no legacy selector token in the spec, the README or the helper\n'

# Positive description: the four measured paths and the no-environment rule.
for want in "gbm/sm750hdmidrm_gbm.so" "gbm/libgallium-sm750hdmifb-$version.so" \
	"gbm/libEGL_sm750hdmifb.so.0" "05_sm750hdmifb-mesa.json"; do
	grep -Fq "$want" "$readme" ||
		fail "the README does not describe $want"
done
grep -Fq 'no environment variable' "$readme" ||
	fail "the README does not state that selection needs no environment variable"
# The README is Source5 and repeats the four payload digests. N2 of the T7
# review was a withdrawn pre-$ORIGIN digest that shipped in the documentation
# while the spec was correct, so compare the set of README digests with the
# spec globals instead of trusting the prose.
readme_shas=$(grep -E '^[[:space:]]+sha256 [0-9a-f]{64}$' "$readme" |
	awk '{print $2}')
[ "$(printf '%s\n' "$readme_shas" | wc -l)" -eq 4 ] ||
	fail "the README does not carry exactly four sha256 lines"
for pin in "$backend_sha" "$libgallium_sha" "$libegl_sha" "$json_sha"; do
	printf '%s\n' "$readme_shas" | grep -Fxq "$pin" ||
		fail "the README carries $pin, which is not one of the spec payload pins"
done
printf 'README describes the four paths, the environment-free selection and the four spec digests\n'

note "PASS: reproducible x86_64 RPM $rpm_a, four measured payload paths, exact Mesa pins, no environment selector"

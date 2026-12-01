#!/usr/bin/env bash
# SPDX-License-Identifier: GPL-2.0-only
set -euo pipefail

project_dir=$(CDPATH= cd -- "$(dirname -- "$0")/.." && pwd)
builder=$project_dir/build-package.sh
dkms_config=$project_dir/dkms.conf

bash -n "$builder" "$project_dir/packaging/write-xorg-config.sh"
sh -n "$project_dir/packaging/drm-postinst" \
	"$project_dir/packaging/drm-prerm" \
	"$project_dir/packaging/drm-postrm"
# The version is read from the builder instead of being written here: a gate
# that hardcodes the release number silently pins the tree to one version and
# fails the moment the number moves, which is not a packaging defect.
version=$(sed -n 's/^readonly version=//p' "$builder")
[[ $version =~ ^[0-9]+\.[0-9]+\.[0-9]+$ ]] || {
	echo "Cannot read the release version from $builder" >&2
	exit 1
}
grep -Fx "PACKAGE_VERSION=\"$version\"" "$dkms_config" >/dev/null
grep -F 'BUILT_MODULE_NAME[0]="sm750hdmidrm"' "$dkms_config" >/dev/null
grep -F 'BUILD_EXCLUSIVE_KERNEL="^(6\\.(1[7-9]|[2-9][0-9])\\.|[7-9]\\.|[1-9][0-9]\\.)"' \
	"$dkms_config" >/dev/null
grep -F '6.1[7-9].*|6.[2-9][0-9].*|[7-9].*|[1-9][0-9].*) ;;' \
	"$project_dir/packaging/drm-postinst" >/dev/null
grep -F 'Removing stale DKMS registration:' \
	"$project_dir/packaging/drm-postinst" >/dev/null
grep -F '[ "$1" = remove ] || [ "$1" = deconfigure ] || [ "$1" = upgrade ]' \
	"$project_dir/packaging/drm-prerm" >/dev/null
grep -F -- "-name 'linux-headers-6.17.*-generic'" \
	"$project_dir/docs/ci/build.yml" >/dev/null
grep -F 'readonly package=sm750hdmifb' "$builder" >/dev/null
grep -F 'readonly deb="${dist_dir}/${package}_${version}_${arch}.deb"' \
	"$builder" >/dev/null
grep -F 'Maintainer: kodemunkie <kodemunkie@users.noreply.github.com>' \
	"$builder" >/dev/null
# A14: the payload needs a dpkg manifest.
grep -F 'DEBIAN/md5sums' "$builder" >/dev/null
# Two packages: the module payload stays noarch and sm750-smi, a compiled ELF,
# ships from its own arch spec. rpm 6.0.2 refuses "BuildArch: x86_64" inside a
# noarch spec and an arch-less subpackage inherits noarch, so a %package tools
# section in the module spec would either fail or ship an x86_64 binary to every
# architecture (docs/PACKAGING-RPM.md section 10).
module_spec=$project_dir/packaging/sm750hdmifb.spec
tools_spec=$project_dir/packaging/sm750hdmifb-tools.spec
grep -Eq '^BuildArch:[[:space:]]+noarch$' "$module_spec" >/dev/null
! grep -F '%package' "$module_spec" >/dev/null
grep -Fx 'Name:           sm750hdmifb-tools' "$tools_spec" >/dev/null
grep -Fx "Version:        $version" "$tools_spec" >/dev/null
grep -Fx 'BuildRequires:  gcc' "$tools_spec" >/dev/null
grep -Fx 'BuildRequires:  libdrm-devel' "$tools_spec" >/dev/null
! grep -Eq '^BuildArch:' "$tools_spec" >/dev/null
grep -Fx '%{_bindir}/sm750-smi' "$tools_spec" >/dev/null
grep -F 'install -m 0755 tools/sm750-smi "%{buildroot}%{_bindir}/sm750-smi"' \
	"$tools_spec" >/dev/null
grep -F 'pkg-config --exists libdrm' "$tools_spec" >/dev/null
# The deb side must carry the same two package names and the same skip rule.
grep -F 'readonly tools_package="${package}-tools"' "$builder" >/dev/null
grep -F 'readonly tools_deb="${dist_dir}/${tools_package}_${version}_${tools_arch}.deb"' \
	"$builder" >/dev/null
grep -F 'Depends: libdrm2' "$builder" >/dev/null
grep -F 'pkg-config --exists libdrm' "$builder" >/dev/null
grep -F 'skipping %s: pkg-config cannot find libdrm' "$builder" >/dev/null
grep -F 'sm750hdmifb-tools compiles tools/sm750-smi.c' "$builder" >/dev/null
# A02/A22/A29: the archive is the tracked tree without the development-only
# directories, and that list is declared once, in packaging/source-excludes.sh,
# which both the packager and the release audit read.
excludes=$project_dir/packaging/source-excludes.sh
bash -n "$excludes"
grep -F 'docs/plan' "$excludes" >/dev/null
grep -F 'docs/evidence' "$excludes" >/dev/null
grep -F 'docs/images' "$excludes" >/dev/null
grep -F 'docs/notes' "$excludes" >/dev/null
grep -F 'sm750_dev_only_pathspecs' "$builder" >/dev/null
grep -F 'sm750_dev_only_pathspecs' "$project_dir/tests/audit-release.sh" >/dev/null
grep -F 'packaging/source-excludes.sh' "$builder" >/dev/null
grep -F 'packaging/source-excludes.sh' "$project_dir/tests/audit-release.sh" >/dev/null
# No consumer may hard-code its own copy of the list again.
if grep -F ":(exclude)docs/" "$builder" >/dev/null ||
	grep -F ":(exclude)docs/" "$project_dir/tests/audit-release.sh" >/dev/null; then
	echo "A development-only path is hard-coded outside source-excludes.sh" >&2
	exit 1
fi
# A08: initramfs refresh must not depend on a Debian-only tool.
grep -F 'command -v update-initramfs' "$project_dir/packaging/drm-postinst" \
	>/dev/null
grep -F 'command -v dracut' "$project_dir/packaging/drm-postinst" >/dev/null
# Every update-initramfs call must sit directly under its command -v guard.
for script in drm-postinst drm-postrm; do
	awk '
		/^[[:space:]]*update-initramfs/ {
			if (prev !~ /command -v update-initramfs/) {
				print "unguarded update-initramfs at line " NR > "/dev/stderr"
				bad = 1
			}
		}
		{ prev = $0 }
		END { exit bad }
	' "$project_dir/packaging/$script"
done
grep -F 'Recommends: initramfs-tools | dracut' "$builder" >/dev/null
grep -F 'SM750_DRM_SCANOUT_DEFAULT' "$project_dir/src/Makefile" >/dev/null
grep -F 'SM750_DRM_DEFAULT_SCANOUT_FORMAT "rgb565-bbdither"' \
	"$project_dir/src/sm750_drm.c" >/dev/null
grep -F 'SM750_DRM_DEFAULT_SCANOUT_FORMAT "xrgb8888"' \
	"$project_dir/src/sm750_drm.c" >/dev/null
grep -F 'SM750_DRM_DEFAULT_SCANOUT_FORMAT "rgb565"' \
	"$project_dir/src/sm750_drm.c" >/dev/null
! grep -F 'sm750hdmifb.o' "$project_dir/src/Makefile" >/dev/null
! grep -F 'sm750fb' "$project_dir/dkms.conf" >/dev/null

# Every tracked source file must be shipped by both packaging paths. Both lists
# are hand-maintained, so a new header can compile in the working tree and land
# in the source tarball (built from git ls-files) while still missing from the
# deb and RPM payloads: 0.6.16 shipped without src/sm750_color.h that way and
# every DKMS build failed with "sm750_color.h: No such file or directory" (A76).
if git -C "$project_dir" rev-parse --git-dir >/dev/null 2>&1; then
	spec=$project_dir/packaging/sm750hdmifb.spec
	unshipped=0
	while IFS= read -r path; do
		name=${path#src/}
		if ! grep -qF "\$srcroot/src/$name" "$spec"; then
			echo "packaging/sm750hdmifb.spec %install does not ship $path" >&2
			unshipped=1
		fi
		# %install alone is not enough: rpmbuild rejects the build with
		# "installed (but unpackaged) file(s)" when %files omits the file.
		if ! grep -qF "%{_usrsrc}/%{name}-%{version}/src/$name" "$spec"; then
			echo "packaging/sm750hdmifb.spec %files does not list $path" >&2
			unshipped=1
		fi
		if grep -qF "\${project_dir}/src/$name" "$builder"; then
			continue
		fi
		# The deb builder is allowed to cover a file with a glob such as
		# "ddk750*.c", so a literal miss is not yet a failure.
		covered=0
		while IFS= read -r glob; do
			# shellcheck disable=SC2254
			case $name in
			$glob) covered=1 ;;
			esac
		done < <(grep -oE 'src"/[A-Za-z0-9_.-]+\*[A-Za-z0-9_.*-]*' "$builder" |
			sed 's|^src"/||')
		if [ "$covered" = 0 ]; then
			echo "build-package.sh does not ship $path" >&2
			unshipped=1
		fi
	done < <(git -C "$project_dir" ls-files 'src/*.c' 'src/*.h')
	[ "$unshipped" = 0 ]
fi

echo "Unified DRM package checks passed"

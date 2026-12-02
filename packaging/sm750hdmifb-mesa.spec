# SPDX-License-Identifier: GPL-2.0-only
#
# The rebuilt Mesa gallium stack (Mesa 25.3.6 plus the SM750 overlay) as its
# own architecture-specific package.
#
# Why this is a separate spec and not a subpackage of packaging/sm750hdmifb.spec:
# the module package is noarch (a DKMS source carrier), while this package
# ships x86_64 ELF libraries under /usr/lib64; rpm 6.0.2 cannot place an
# arch-dependent subpackage under a noarch parent (the measurement is in
# docs/PACKAGING-RPM.md section 10).
#
# Why a private prefix and not a replacement of Fedora's libgallium: the SM750
# descriptor is compiled into libgallium, and a drop-in replacement of
# /usr/lib64/libgallium-25.3.6.so would conflict with its owner
# (mesa-dri-drivers-25.3.6-3.fc43) and shadow the distribution library for
# every other driver. The
# chosen route ships the whole stack under /usr/lib64/sm750hdmifb-mesa plus a
# glvnd vendor json, leaving every Fedora-owned file untouched. The rejected
# route and its file-conflict constraint are recorded in
# docs/PACKAGING-RPM.md section 11.
#
# Reproduction (rootless, two builds compared): tests/check-mesa-rpm.sh, which
# records docs/evidence/mesa-gallium/10-rpmbuild.txt. The recipe and the
# rebuild-per-Mesa-update policy are in docs/PACKAGING-RPM.md section 11.

Name:           sm750hdmifb-mesa
Version:        25.3.6
Release:        1%{?dist}
Summary:        SM750 gallium driver stack for the sm750hdmidrm kernel driver
License:        MIT AND BSD-3-Clause AND SGI-B-2.0
URL:            https://github.com/KodeMunkie/sm750hdmifb
BuildArch:      x86_64

# The two libraries are build products, not distribution sources: they are the
# exact bytes tests/check-mesa-gallium.sh validated on the SM750 card. The
# spec does not rebuild Mesa in %build on purpose - that would package an
# untested binary and drag llvm-devel, meson, ninja and an xshmfence shim into
# the release build. Their sha256 values are pinned below and verified again
# in %prep, so the packaged bytes are traceable to mesa/build.sh in this tree.
Source1:        libgallium-25.3.6.so
Source2:        libEGL_mesa.so.0.0.0
Source3:        sm750hdmifb-mesa.README

%global stack_libgallium_sha256 dc72cc9197ad4ce23ec7464f511f144108c2e4884bad9a09761d4f54fd9162b8
%global stack_libegl_sha256 0ef9cfbd9559d88a981d3927337a8e5455fc7ef473afe1faee5a8175cf74dffd

# Fixed build epoch: install timestamps come from this value, and the two-build
# reproducibility check exports SOURCE_DATE_EPOCH with the same number.
# The payload mtimes are pinned to this instant and BUILD TIME follows it, so
# two builds from the same sources produce a byte-identical package.
%global source_date_epoch 1764547200
%global use_source_date_epoch_as_buildtime 1

# This package installs prebuilt ELF libraries whose bytes must stay identical
# to the validated build. The distribution post-install hooks would strip them
# and add a build-id, so the payload sha256 would no longer be the sha256 of
# the tested file; the package is small enough that stripping buys nothing.
%global __os_install_post %{nil}
%global debug_package %{nil}

# patchelf rewrites the runpath so no build tree path survives in the payload.
BuildRequires:  patchelf

# The two libraries carry a distribution soname, but this is a private copy:
# advertising the soname as provided would let an unrelated package satisfy a
# dependency from a path the loader never searches. The automatic requires stay
# (they record the real NEEDED set), the automatic provides for the private
# prefix are dropped.
%global __provides_exclude_from ^%{_libdir}/sm750hdmifb-mesa/

# D2: exact pins. The rebuilt stack links the distribution libgbm, loads the
# distribution gbm dri backend and coexists with the distribution software
# renderers; an unannounced ABI change in any of them must not silently mix
# with this build. A Mesa update therefore requires a matching sm750hdmifb-mesa
# rebuild (docs/PACKAGING-RPM.md section 11).
Requires:       mesa-libEGL = %{version}-3.fc43
Requires:       mesa-dri-drivers = %{version}-3.fc43
Requires:       mesa-libgbm = %{version}-3.fc43

%description
This package carries libgallium and libEGL_mesa built from Mesa 25.3.6 with
the SM750 gallium screen and winsys from the sm750hdmifb tree, so the SM750
descriptor is selected by kernel driver name when the sm750hdmidrm module owns
the card.

The stack lives under its own prefix and is selected with either
LD_LIBRARY_PATH=/usr/lib64/sm750hdmifb-mesa or
__EGL_VENDOR_LIBRARY_FILENAMES=/usr/lib64/sm750hdmifb-mesa/glvnd/60-sm750hdmifb-mesa.json.
No Fedora-owned library, vendor file or gbm backend is replaced; erasing the
package removes only its own files.

%prep
%{__mkdir_p} -p build
# $RPM_SOURCE_DIR rather than the source-file macros: rpm records the expanded
# script text in the source package, and an absolute build-tree path there
# would make the source and the binary depend on where they were built.
for pair in "$RPM_SOURCE_DIR/libgallium-25.3.6.so:%{stack_libgallium_sha256}" "$RPM_SOURCE_DIR/libEGL_mesa.so.0.0.0:%{stack_libegl_sha256}"; do
	file=${pair%:*}
	expected=${pair#*:}
	actual=$(sha256sum "$file" | cut -d' ' -f1)
	if [ "$actual" != "$expected" ]; then
		echo "sm750hdmifb-mesa: $file is not the validated build" >&2
		echo "  expected sha256 $expected" >&2
		echo "  actual   sha256 $actual" >&2
		echo "  rebuild the stack with mesa/build.sh (see mesa/build.sh)" >&2
		exit 1
	fi
done

%build
%{__install} -m 0755 "$RPM_SOURCE_DIR/libgallium-25.3.6.so" libgallium-25.3.6.so
%{__install} -m 0755 "$RPM_SOURCE_DIR/libEGL_mesa.so.0.0.0" libEGL_mesa.so.0.0.0
# $ORIGIN only: the two libraries find each other in their own directory and
# nothing points back at the build tree.
patchelf --set-rpath '$ORIGIN' libgallium-25.3.6.so
patchelf --set-rpath '$ORIGIN' libEGL_mesa.so.0.0.0

%install
stackdir="$RPM_BUILD_ROOT%{_libdir}/sm750hdmifb-mesa"
%{__install} -d "$stackdir/glvnd"
%{__install} -m 0755 libgallium-25.3.6.so "$stackdir/libgallium-25.3.6.so"
%{__install} -m 0755 libEGL_mesa.so.0.0.0 "$stackdir/libEGL_mesa.so.0.0.0"
ln -s libEGL_mesa.so.0.0.0 "$stackdir/libEGL_mesa.so.0"
cat >"$stackdir/glvnd/60-sm750hdmifb-mesa.json" <<EOF
{
  "file_format_version": "1.0.0",
  "ICD": {
    "library_path": "%{_libdir}/sm750hdmifb-mesa/libEGL_mesa.so.0"
  }
}
EOF
chmod 0644 "$stackdir/glvnd/60-sm750hdmifb-mesa.json"
%{__install} -m 0644 "$RPM_SOURCE_DIR/sm750hdmifb-mesa.README" README.sm750hdmifb-mesa

# Every path in the payload carries the same timestamp, so the payload listing
# and the file digests depend only on the bytes above.
find "$RPM_BUILD_ROOT" -exec touch -h -d "@%{source_date_epoch}" {} +

%files
%{_libdir}/sm750hdmifb-mesa
%doc README.sm750hdmifb-mesa

%changelog
* Wed Dec 02 2026 kodemunkie <kodemunkie@users.noreply.github.com> - 25.3.6-1
- First package of the rebuilt SM750 gallium stack (Mesa 25.3.6) under its own
  prefix with a glvnd vendor json; no Fedora-owned file is replaced.

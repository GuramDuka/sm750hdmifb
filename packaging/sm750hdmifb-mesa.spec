# SPDX-License-Identifier: GPL-2.0-only
#
# The rebuilt Mesa 25.3.6 gallium stack for the sm750hdmidrm kernel driver,
# shipped at the four paths the kernel-name selector was measured at
# (docs/evidence/mesa-gallium/17-gbm-backend-spike.txt, GO at bbf458d).
#
# Why the payload lives in the host gbm and glvnd directories and not under a
# private prefix: stock libgbm picks a backend by drmGetVersion(fd)->name and
# dlopens '<name>_gbm.so' from /usr/lib64/gbm (Mesa src/gbm/main/backend.c:
# 148-163). NVIDIA already ships /usr/lib64/gbm/nvidia-drm_gbm.so that way.
# The measured bytes carry SONAME sm750hdmidrm_gbm.so, SONAME
# libEGL_sm750hdmifb.so.0, RUNPATH $ORIGIN and an absolute vendor
# library_path, so any other prefix would need a repatch and a re-probe of
# bytes the spike never tested.
#
# Why this is a separate spec and not a subpackage of packaging/sm750hdmifb.spec:
# the module package is noarch (a DKMS source carrier), while this package
# ships x86_64 ELF libraries; rpm 6.0.2 cannot place an arch-dependent
# subpackage under a noarch parent (docs/PACKAGING-RPM.md section 10).
#
# No Fedora-owned file is replaced: every payload path is uniquely named, the
# stock /usr/lib64/gbm/dri_gbm.so and /usr/lib64/gbm/nvidia-drm_gbm.so and the
# stock 10_nvidia.json and 50_mesa.json stay in place and keep their owners.
# The vendor file is named 05_ so it sorts before 10_nvidia.json and
# 50_mesa.json; glvnd tries vendor files in filename order and the first
# vendor that creates the display wins, so no environment variable is set.
#
# Reproduction (rootless, two builds compared): tests/check-mesa-rpm.sh, which
# records docs/evidence/mesa-gallium/19-package-gbm.txt. The rollback test and
# the Mesa pin rule are in docs/PACKAGING-RPM.md section 11.

Name:           sm750hdmifb-mesa
Version:        25.3.6
Release:        2%{?dist}
Summary:        SM750 gallium driver stack for the sm750hdmidrm kernel driver
License:        MIT AND BSD-3-Clause AND SGI-B-2.0
URL:            https://github.com/KodeMunkie/sm750hdmifb
BuildArch:      x86_64

# The four payload files are build products, not distribution sources: they are
# exactly the selector-05-gbm SHA256SUMS entries tests/check-mesa-gallium.sh and
# the spike validated on the SM750 card. No compiler runs in %build and no
# repatch runs on the bytes, so the packaged files are the measured files.
Source1:        sm750hdmidrm_gbm.so
Source2:        libgallium-sm750hdmifb-25.3.6.so
Source3:        libEGL_sm750hdmifb.so.0
Source4:        05_sm750hdmifb-mesa.json
Source5:        sm750hdmifb-mesa.README

%global backend_sha256 c72c0dc40afabc1f4b8e94e6706b36935adc42d37420adbd3e29fa64910d2d6c
%global stack_libgallium_sha256 769eb87bd0f3fe3efd0b1d26253cb820be6b0c5f1654f12bbaf2c22f92606ec9
%global stack_libegl_sha256 ada76664f48f1f121266a6b73ba0077227e66a6ac0b3add000a8e1a07025c29c
%global vendor_json_sha256 2b9f2fe295a92fcf43a30e0a470fde7ff8680f3d09ac38043fc47003bdb77b77

# Fixed build epoch: install timestamps come from this value, and the two-build
# reproducibility check exports SOURCE_DATE_EPOCH with the same number.
%global source_date_epoch 1764547200
%global use_source_date_epoch_as_buildtime 1
# The RPM header records BUILDHOST, which defaults to the build machine's
# hostname; a plain rpmbuild would then ship a host-dependent digest (measured
# with the value unpinned on deneb: 725bd213..., 4903550 bytes). Pin it in the
# spec, so a plain rpmbuild is reproducible and no caller passes --define.
%global _buildhost reproducible.sm750

# The package installs prebuilt ELF binaries whose bytes must stay identical to
# the measured build. The distribution post-install hooks would strip them and
# add a build-id, so the payload sha256 would no longer be the sha256 of the
# tested file; the package is small enough that stripping buys nothing.
%global __os_install_post %{nil}
%global debug_package %{nil}

# The measured payload carries RUNPATH [$ORIGIN]: the Mesa build patched the
# private libraries and the gbm backend to resolve each other from the install
# directory. The four sha256 pins require those bytes unchanged, and the
# distribution rpath QA rejects a non-absolute RUNPATH as invalid (bit 0x0002).
# Ignore exactly that bit, keep the buildroot check, and note the value in
# docs/PACKAGING-RPM.md section 11; tests/check-mesa-rpm.sh asserts it so a
# rebuild that changes the path is visible.
%global __arch_install_post [ "%{buildarch}" = "noarch" ] || QA_CHECK_RPATHS=1 ; case "${QA_CHECK_RPATHS:-}" in [1yY]*) QA_RPATHS=0x0002 /usr/lib/rpm/check-rpaths ;; esac ; /usr/lib/rpm/check-buildroot

# Both library SONAMEs are private to this stack (libgallium-sm750hdmifb and
# libEGL_sm750hdmifb), but the ELF version-definition node inside libgallium
# still carries the distribution name libgallium-25.3.6.so. With automatic
# provides on, rpm advertises
# "libgallium-25.3.6.so(libgallium-25.3.6.so)(64bit)", which lets a consumer
# bind this private copy under a distribution SONAME. AutoProv is therefore
# off, and the three providers this package needs are listed explicitly.
#
# The private libgallium must also provide its versioned form:
# libgallium-sm750hdmifb-25.3.6.so(libgallium-25.3.6.so)(64bit). The backend
# and the private EGL declare that name as a NEEDED entry, rpm turns it into an
# automatic requirement, and without the explicit provide the package's own
# dependency is unsatisfiable; rpm -i --test refused the automatic-only build
# (2026-12-03, T7 repair 3). The automatic requires (libgbm.so.1, libdrm.so.2,
# the X11 libraries) stay as recorded.
AutoProv:       no
Provides:       libgallium-sm750hdmifb-25.3.6.so()(64bit)
Provides:       libgallium-sm750hdmifb-25.3.6.so(libgallium-25.3.6.so)(64bit)
Provides:       libEGL_sm750hdmifb.so.0()(64bit)

# D2: exact pins. The stack links the distribution libgbm, is loaded by the
# stock libgbm, and coexists with the distribution EGL vendors; an unannounced
# ABI change in any of them must not silently mix with this build. A Mesa
# update therefore requires a matching sm750hdmifb-mesa rebuild
# (docs/PACKAGING-RPM.md section 11).
Requires:       mesa-libEGL = %{version}-3.fc43
Requires:       mesa-dri-drivers = %{version}-3.fc43
Requires:       mesa-libgbm = %{version}-3.fc43

%description
This package carries the Mesa 25.3.6 stack built from the sm750hdmifb tree at
the four paths the SM750 kernel driver is selected at: the gbm backend
sm750hdmidrm_gbm.so, the private libgallium and libEGL beside it, and the glvnd
vendor file 05_sm750hdmifb-mesa.json. When the sm750hdmidrm module owns the
card, stock libgbm loads sm750hdmidrm_gbm.so by kernel driver name and the
vendor file sorts before the stock vendors, so a client reaches the SM750
screen with no environment variable set.

No Fedora-owned file is replaced; erasing the package removes only its four
files, and the stock gbm backend and EGL vendors resume selection.

%prep
# $RPM_SOURCE_DIR rather than the source-file macros: rpm records the expanded
# script text in the source package, and an absolute build-tree path there
# would make the source and the binary depend on where they were built.
for pair in \
	"$RPM_SOURCE_DIR/sm750hdmidrm_gbm.so:%{backend_sha256}" \
	"$RPM_SOURCE_DIR/libgallium-sm750hdmifb-25.3.6.so:%{stack_libgallium_sha256}" \
	"$RPM_SOURCE_DIR/libEGL_sm750hdmifb.so.0:%{stack_libegl_sha256}" \
	"$RPM_SOURCE_DIR/05_sm750hdmifb-mesa.json:%{vendor_json_sha256}"; do
	file=${pair%:*}
	expected=${pair#*:}
	actual=$(sha256sum "$file" | cut -d' ' -f1)
	if [ "$actual" != "$expected" ]; then
		echo "sm750hdmifb-mesa: $file is not the measured selector-05-gbm file" >&2
		echo "  expected sha256 $expected" >&2
		echo "  actual   sha256 $actual" >&2
		echo "  rebuild the selector with mesa/build.sh --clean (see mesa/build.sh)" >&2
		exit 1
	fi
done

%build
# Nothing is compiled and nothing is patched on purpose: the packaged bytes are
# the measured bytes, verified above.

%install
install -d -m 0755 "$RPM_BUILD_ROOT%{_libdir}/gbm"
install -d -m 0755 "$RPM_BUILD_ROOT%{_datadir}/glvnd/egl_vendor.d"
install -m 0755 "$RPM_SOURCE_DIR/sm750hdmidrm_gbm.so" \
	"$RPM_BUILD_ROOT%{_libdir}/gbm/sm750hdmidrm_gbm.so"
install -m 0755 "$RPM_SOURCE_DIR/libgallium-sm750hdmifb-25.3.6.so" \
	"$RPM_BUILD_ROOT%{_libdir}/gbm/libgallium-sm750hdmifb-25.3.6.so"
install -m 0755 "$RPM_SOURCE_DIR/libEGL_sm750hdmifb.so.0" \
	"$RPM_BUILD_ROOT%{_libdir}/gbm/libEGL_sm750hdmifb.so.0"
install -m 0644 "$RPM_SOURCE_DIR/05_sm750hdmifb-mesa.json" \
	"$RPM_BUILD_ROOT%{_datadir}/glvnd/egl_vendor.d/05_sm750hdmifb-mesa.json"

# Every path in the payload carries the same timestamp, so the payload listing
# and the file digests depend only on the bytes above.
find "$RPM_BUILD_ROOT" -exec touch -h -d "@%{source_date_epoch}" {} +

%files
%{_libdir}/gbm/sm750hdmidrm_gbm.so
%{_libdir}/gbm/libgallium-sm750hdmifb-25.3.6.so
%{_libdir}/gbm/libEGL_sm750hdmifb.so.0
%{_datadir}/glvnd/egl_vendor.d/05_sm750hdmifb-mesa.json

%changelog
* Wed Dec 02 2026 kodemunkie <kodemunkie@users.noreply.github.com> - 25.3.6-2
- Ship the measured kernel-name selector instead of the private prefix: the
  payload is now /usr/lib64/gbm/sm750hdmidrm_gbm.so,
  /usr/lib64/gbm/libgallium-sm750hdmifb-25.3.6.so,
  /usr/lib64/gbm/libEGL_sm750hdmifb.so.0 and
  /usr/share/glvnd/egl_vendor.d/05_sm750hdmifb-mesa.json, selected with no
  environment variable. The -1 prefix payload is superseded; the payload files
  differ in name and path, and the release is bumped so an installed -1 is
  upgraded rather than silently kept.
* Wed Dec 02 2026 kodemunkie <kodemunkie@users.noreply.github.com> - 25.3.6-1
- First package of the rebuilt SM750 gallium stack (Mesa 25.3.6) under its own
  prefix with a glvnd vendor json; no Fedora-owned file is replaced.

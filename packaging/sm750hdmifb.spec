# SPDX-License-Identifier: GPL-2.0-only
#
# DKMS source RPM for the SM750G10 / SiI9024A HDMI DRM-KMS driver.
#
# The package is a noarch source carrier: dkms builds the out-of-tree module
# against each installed kernel, so nothing is compiled at RPM build time. The
# shipped file set mirrors the Debian builder (build-package.sh) exactly; the
# one deliberate difference is the maintainer-script layer, documented at the
# %posttrans section below.
#
# sm750-smi is deliberately NOT in this spec. rpm 6.0.2 rejects an
# arch-dependent subpackage of a noarch package, and a subpackage without
# BuildArch inherits noarch, so the compiled utility ships from
# packaging/sm750hdmifb-tools.spec instead (docs/PACKAGING-RPM.md section 10).
#
# Reproduction (never uses rpmdev-setuptree and never writes to $HOME):
#   docs/PACKAGING-RPM.md
# Verification (rootless, exits non-zero on regression):
#   tests/check-rpm-dkms.sh

%global dkms_name     sm750hdmifb
%global dkms_version  0.6.20
%global module_name   sm750hdmidrm

Name:           sm750hdmifb
Version:        0.6.20
Release:        6%{?dist}
Summary:        DKMS source for the SM750G10 SiI9024A HDMI DRM-KMS driver
License:        GPL-2.0-only
URL:            https://github.com/KodeMunkie/sm750hdmifb
Source0:        %{name}-%{version}-source.tar.gz
BuildArch:      noarch

# BuildRequires: no compilation happens here. gcc and make are declared because
# a DKMS payload is only meaningful when the local toolchain can build it, and
# so a missing toolchain fails early rather than on the first kernel update.
BuildRequires:  rpm-build
BuildRequires:  dkms
BuildRequires:  make
BuildRequires:  gcc

# Runtime: the source tree is inert without dkms.
Requires:       dkms

# Scriptlet-scoped requirements. %posttrans runs in the same transaction as
# %post, so a tool required by %post is unpacked before %posttrans too; kmod is
# required for the depmod -a call that follows dkms install.
Requires(post): dkms
Requires(post): kmod
Requires(preun): dkms

# Upgrade parity with the Debian package (Conflicts/Replaces in
# build-package.sh:71-72): the predecessor package families must not stay
# installed next to this one.
Provides:       sm750hdmi-dkms = %{version}-%{release}
Obsoletes:      sm750hdmi-dkms < %{version}
Provides:       sm750hdmidrm-xrgb8888-dkms = %{version}-%{release}
Obsoletes:      sm750hdmidrm-xrgb8888-dkms < %{version}
Provides:       sm750hdmidrm-rgb565-dither-dkms = %{version}-%{release}
Obsoletes:      sm750hdmidrm-rgb565-dither-dkms < %{version}

%description
Out-of-tree DRM/KMS driver for SE-DP750A-HDMI boards using an SM750G10 and an
external SiI9024A HDMI transmitter. Includes EDID, atomic modesetting, RGB565
dither, wide softscaling, coalesced shadow updates, hardware cursor and
interrupt-completed DMA shadow uploads.

This package contains the DKMS source tree and the modprobe, modules-load and
Xorg configuration assets; the kernel module is built on the target host.

%prep
%setup -q -n %{name}-%{version}

%build
# Nothing to compile: DKMS builds src/ against each installed kernel tree.

%install
srcroot=%{_builddir}/%{name}-%{version}
install -d "%{buildroot}%{_usrsrc}/%{name}-%{version}/src"
install -d "%{buildroot}%{_sysconfdir}/modprobe.d"
install -d "%{buildroot}%{_sysconfdir}/modules-load.d"
install -d "%{buildroot}%{_datadir}/X11/xorg.conf.d"
install -d "%{buildroot}%{_prefix}/lib/%{name}"

# /usr/src/%{name}-%{version}: the DKMS source tree, identical to the Debian
# payload (build-package.sh:25-36).
install -m 0644 "$srcroot/Makefile" "$srcroot/README.md" "$srcroot/LICENSE" \
	"$srcroot/dkms.conf" "%{buildroot}%{_usrsrc}/%{name}-%{version}/"
install -m 0644 "$srcroot/src/Makefile" "$srcroot/src/Kconfig" \
	"$srcroot/src/ddk750.h" \
	"$srcroot/src/ddk750_chip.c" "$srcroot/src/ddk750_chip.h" \
	"$srcroot/src/ddk750_display.c" "$srcroot/src/ddk750_display.h" \
	"$srcroot/src/ddk750_hwi2c.c" "$srcroot/src/ddk750_hwi2c.h" \
	"$srcroot/src/ddk750_mode.c" "$srcroot/src/ddk750_mode.h" \
	"$srcroot/src/ddk750_power.c" "$srcroot/src/ddk750_power.h" \
	"$srcroot/src/ddk750_reg.h" \
	"$srcroot/src/ddk750_swi2c.c" "$srcroot/src/ddk750_swi2c.h" \
	"$srcroot/src/sii902x.c" "$srcroot/src/sii902x.h" \
	"$srcroot/src/sm750_color.h" \
	"$srcroot/src/sm750_dither.c" "$srcroot/src/sm750_dither.h" \
	"$srcroot/src/sm750_drm.c" \
	"$srcroot/src/sm750_drm_mode.c" "$srcroot/src/sm750_drm_mode.h" \
	"%{buildroot}%{_usrsrc}/%{name}-%{version}/src/"

# Configuration assets. The two files carried in DEBIAN/conffiles are %config;
# the Xorg snippet is not a conffile on the Debian side either, so it is a
# plain file here as well.
install -m 0644 "$srcroot/packaging/%{module_name}.conf" \
	"%{buildroot}%{_sysconfdir}/modprobe.d/%{module_name}.conf"
install -m 0644 "$srcroot/packaging/%{module_name}.modules-load" \
	"%{buildroot}%{_sysconfdir}/modules-load.d/%{module_name}.conf"
install -m 0644 "$srcroot/packaging/20-%{module_name}.conf" \
	"%{buildroot}%{_datadir}/X11/xorg.conf.d/20-%{module_name}.conf"
install -m 0755 "$srcroot/packaging/write-xorg-config.sh" \
	"%{buildroot}%{_prefix}/lib/%{name}/write-xorg-config"

%post
# --rpm_safe_upgrade semantics: register with DKMS only on first install
# ($1 == 1). On an upgrade ($1 == 2) /usr/src/%{name}-%{version} is already
# registered, and a second "dkms add" on a populated tree is an error that
# would abort the transaction. The same guard keeps "rpm -U --replacepkgs"
# from re-adding.
#
# A warning, never a non-zero exit: an exiting scriptlet aborts the RPM
# transaction, which for a driver package is worse than an unregistered tree
# (the %posttrans build then warns and the admin can run dkms add by hand).
if [ "$1" -eq 1 ]; then
	dkms add -m %{dkms_name} -v %{dkms_version} >/dev/null || \
		echo "warning: dkms add %{dkms_name}/%{dkms_version} failed; run it manually" >&2
fi
exit 0

%posttrans
# Build and install only after the whole transaction: kernel-devel packages
# installed in the same transaction are unpacked by %posttrans but not by
# %post, and building before headers exist would fail the install.
#
# Divergence from packaging/drm-postinst (Debian), recorded deliberately:
#   - packaging/drm-postinst:66-73 calls update-initramfs; this driver is not
#     needed to mount the root filesystem, so dkms install plus depmod -a is
#     the Fedora path and no initramfs is regenerated here.
#   - packaging/drm-postinst:86-89 exits 1 when no supported kernel has usable
#     headers; here that case prints warnings and exits 0 (see the final block).
#
# modules_root and dkms_root are overridable so tests/check-rpm-dkms.sh can
# exercise every branch without writing to /lib/modules or /var/lib/dkms. rpm
# never sets either variable, so the installed defaults are always
# /lib/modules and /var/lib/dkms.
modules_root=${SM750_RPM_MODULES_ROOT:-/lib/modules}
dkms_root=${SM750_RPM_DKMS_ROOT:-/var/lib/dkms}

# Stale-registration purge, before the build loop on purpose. Releases before
# 0.6.0 registered other versions of %{dkms_name} and left them registered.
# Both dkms.conf files declare DEST_MODULE_LOCATION="/updates/dkms", which
# override_dest_module_location() in /usr/sbin/dkms rewrites to /extra on
# Fedora, so every registered version of this module name shares the one
# destination path /lib/modules/<kernel>/extra/%{module_name}.ko.xz.
# "dkms autoinstall" (what dkms.service runs on boot) installs only the newest
# registered version and skips kernels where the module already looks
# installed, so a stale version that stays registered takes the destination
# path back on the next kernel update. Rationale and host evidence:
# docs/PACKAGING-RPM.md section 4.
#
# The ordering is load-bearing. "dkms install" of the new version first
# uninstalls the older registered version for the same kernel, and when that
# registration is broken - its /var/lib/dkms/<name>/<version>/source symlink
# dangles because rpm erased the older package's files - dkms exits with
# "Error! Could not locate dkms.conf file." and installs nothing, so the
# destination path keeps the old module. Purging first leaves install with no
# stale registration to uninstall. Observed on this host with 0.6.1 left
# broken while 0.6.2 installed; transcript:
# docs/evidence/runtime/27-posttrans-install-failure.txt.
#
# Bounded by construction: only a status line whose module name is exactly
# %{dkms_name} is considered ("<name>/" is matched, so a module named
# "%{dkms_name}-something" is never touched), %{dkms_version} itself is never
# removed, each distinct version is removed at most once, and a version that is
# not a plain release token (empty, ".", "..", containing "/" or any byte
# outside [0-9A-Za-z._-]) is skipped before it can reach a path. A failed
# removal is a warning, never a non-zero exit: an exiting scriptlet aborts the
# transaction.
#
# A failed removal escalates once: when the registration tree is demonstrably
# broken - the version directory exists and its source/dkms.conf is not a
# readable file - the tree itself is removed, which is what dkms instructs
# ("If this module version is no longer needed, you can remove the stale
# directory"). A tree whose dkms.conf is readable is never deleted here; dkms
# remove owns that case.
#
# Deliberately left alone: /usr/src/sm750hdmifb-0.5.9 predates packaging and no
# RPM owns it, so %files cannot remove it. It is a documented manual step.
seen_versions=' '
dkms status 2>/dev/null | while IFS= read -r status_line; do
	# "<name>/<version>, <kernel>, <arch>: <state>" or "<name>/<version>: <state>".
	# Parsed with cut, not with parameter expansion: rpm collapses a doubled
	# percent sign in a scriptlet, so a shell expansion written with the
	# longest-suffix form would reach the host as the shortest-suffix form and
	# silently mis-parse the version.
	stale_entry=$(printf '%s\n' "$status_line" | cut -d, -f1)
	stale_name=$(printf '%s\n' "$stale_entry" | cut -d/ -f1)
	stale_version=$(printf '%s\n' "$stale_entry" | cut -d/ -f2 | cut -d: -f1)
	# Not this package's module name: leave it alone.
	[ "$stale_name" = "%{dkms_name}" ] || continue
	[ -n "$stale_version" ] || continue
	# This is the version being installed: never remove it.
	if [ "$stale_version" = "%{dkms_version}" ]; then
		continue
	fi
	# "name/version" without a registered source tree parses as "name/";
	# anything with a path separator is not a version, and neither is "." or
	# ".." (each would resolve the tree path elsewhere) nor a token carrying a
	# byte outside the release-string class.
	case "$stale_version" in
		*/*|.|..) continue ;;
	esac
	case "$stale_version" in
		*[!0-9A-Za-z._-]*) continue ;;
	esac
	case "$seen_versions" in
		*" $stale_version "*) continue ;;
	esac
	seen_versions="$seen_versions$stale_version "
	echo "removing stale DKMS registration: %{dkms_name}/$stale_version" >&2
	if dkms remove -m %{dkms_name} -v "$stale_version" --all; then
		continue
	fi
	echo "warning: dkms remove %{dkms_name}/$stale_version failed; remove it by hand" >&2
	stale_tree=$dkms_root/%{dkms_name}/$stale_version
	if [ -d "$stale_tree" ] && [ ! -r "$stale_tree/source/dkms.conf" ]; then
		echo "warning: removing broken DKMS registration tree: $stale_tree" >&2
		rm -rf -- "$stale_tree"
	fi
done

# Second shape of the same leftover (defect A40), and the loop above cannot see
# it. do_install() in dkms 3.4.4 (/usr/sbin/dkms:1768) builds the active-version
# link path "$dkms_tree/$module/kernel-$kernelver-$arch", derives the version
# from the link target alone (:1783-1784, "old_active_version=${old_active_version%%/*}")
# without checking that the version is still registered or still on disk, and
# at :1866-1868 runs "do_uninstall" for it, dying with die 6
# ("Failed to uninstall ...") when that fails. A dangling active link is not a
# dkms registration, so "dkms status" never lists it: the version loop above
# iterates registrations and skips it, and the link alone is then enough to
# abort "dkms install" for that kernel. Clearing the link is safe because dkms
# recreates it on the next successful install and installs nothing through it.
# Bounded by construction: only symlinks under "$dkms_root/%{dkms_name}" whose
# name starts with "kernel-" are considered, and a link that resolves is never
# touched. dkms always points these links at a version directory
# ("<version>/<kernel>/<arch>"), so -d with a trailing slash is the resolution
# test; a regular file or directory that merely shares the name is skipped.
for dkms_link in "$dkms_root/%{dkms_name}"/kernel-*; do
	[ -L "$dkms_link" ] || continue
	if [ ! -d "$dkms_link/" ]; then
		echo "removing dangling DKMS kernel link: $dkms_link" >&2
		rm -f -- "$dkms_link"
	fi
done

built_count=0
for kernel_dir in "$modules_root"/*; do
	[ -d "$kernel_dir" ] || continue
	kernel_version=${kernel_dir##*/}
	# Same supported floor as BUILD_EXCLUSIVE_KERNEL in dkms.conf. The pattern
	# is byte-identical to packaging/drm-postinst:73-76; tests/check-rpm-dkms.sh
	# fails if the three ever diverge.
	case "$kernel_version" in
		6.1[7-9].*|6.[2-9][0-9].*|[7-9].*|[1-9][0-9].*) ;;
		*) continue ;;
	esac
	if [ ! -f "$kernel_dir/build/Makefile" ]; then
		echo "warning: skipping $kernel_version: matching kernel headers are absent" >&2
		continue
	fi
	dkms build -m %{dkms_name} -v %{dkms_version} -k "$kernel_version" || {
		echo "warning: dkms build failed for $kernel_version; run it manually" >&2
		continue
	}
	dkms install -m %{dkms_name} -v %{dkms_version} -k "$kernel_version" --force || {
		echo "warning: dkms install failed for $kernel_version; run it manually" >&2
		continue
	}
	depmod -a "$kernel_version" || \
		echo "warning: depmod -a $kernel_version failed" >&2
	built_count=$((built_count + 1))
done
if [ "$built_count" -eq 0 ]; then
	echo "warning: no kernel received the module; check the warnings above and run: dkms install -m %{dkms_name} -v %{dkms_version} -k <kernel>" >&2
fi
exit 0

# No %postun scriptlet is defined on purpose. dkms remove must run while
# /usr/src/sm750hdmifb-%{version} is still present (%preun), and no initramfs
# rebuild is required after an erase.
%preun
# --rpm_safe_upgrade semantics: unregister only when the last installed version
# is erased ($1 == 0). On an upgrade ($1 == 1) the new version still needs the
# DKMS registration, so removing it here would uninstall the module mid-upgrade.
#
# %preun, not %postun: dkms needs /usr/src/%{name}-%{version} to still exist
# when it removes the registration.
if [ "$1" -eq 0 ]; then
	dkms remove -m %{dkms_name} -v %{dkms_version} --all || \
		echo "warning: dkms remove %{dkms_name}/%{dkms_version} failed; run it manually" >&2
fi
exit 0

%files
# Ship/no-ship decision for every asset build-package.sh installs
# (build-package.sh:25-55). Full table: docs/PACKAGING-RPM.md.
#   ship     Makefile, dkms.conf, src/Makefile, src/Kconfig, src/*.c, src/*.h
#   ship     /etc/modprobe.d/sm750hdmidrm.conf
#   ship     /etc/modules-load.d/sm750hdmidrm.conf (source name *.modules-load)
#   ship     /usr/share/X11/xorg.conf.d/20-sm750hdmidrm.conf
#   ship     /usr/lib/sm750hdmifb/write-xorg-config (0755, same as the .deb)
#   ship     README.md, LICENSE, docs/RELEASE-NOTES.md, docs/TESTING.md,
#            packaging/copyright (all via %doc, into /usr/share/doc/sm750hdmifb)
#   no-ship  DEBIAN/control, DEBIAN/conffiles, DEBIAN/md5sums - RPM metadata and
#            its payload digest replace them
#   no-ship  DEBIAN/postinst, DEBIAN/prerm, DEBIAN/postrm (packaging/drm-*):
#            dpkg maintainer scripts whose arguments and tools do not exist
#            under rpm; replaced by the %post/%posttrans/%preun above
#   no-ship  build-package.sh, tests/, tools/, docs/ (except the two
#            documents listed above) - repository tooling, not runtime assets
%dir %{_usrsrc}/%{name}-%{version}
%{_usrsrc}/%{name}-%{version}/Makefile
%{_usrsrc}/%{name}-%{version}/README.md
%{_usrsrc}/%{name}-%{version}/LICENSE
%{_usrsrc}/%{name}-%{version}/dkms.conf
%dir %{_usrsrc}/%{name}-%{version}/src
%{_usrsrc}/%{name}-%{version}/src/Makefile
%{_usrsrc}/%{name}-%{version}/src/Kconfig
%{_usrsrc}/%{name}-%{version}/src/ddk750.h
%{_usrsrc}/%{name}-%{version}/src/ddk750_chip.c
%{_usrsrc}/%{name}-%{version}/src/ddk750_chip.h
%{_usrsrc}/%{name}-%{version}/src/ddk750_display.c
%{_usrsrc}/%{name}-%{version}/src/ddk750_display.h
%{_usrsrc}/%{name}-%{version}/src/ddk750_hwi2c.c
%{_usrsrc}/%{name}-%{version}/src/ddk750_hwi2c.h
%{_usrsrc}/%{name}-%{version}/src/ddk750_mode.c
%{_usrsrc}/%{name}-%{version}/src/ddk750_mode.h
%{_usrsrc}/%{name}-%{version}/src/ddk750_power.c
%{_usrsrc}/%{name}-%{version}/src/ddk750_power.h
%{_usrsrc}/%{name}-%{version}/src/ddk750_reg.h
%{_usrsrc}/%{name}-%{version}/src/ddk750_swi2c.c
%{_usrsrc}/%{name}-%{version}/src/ddk750_swi2c.h
%{_usrsrc}/%{name}-%{version}/src/sii902x.c
%{_usrsrc}/%{name}-%{version}/src/sii902x.h
%{_usrsrc}/%{name}-%{version}/src/sm750_color.h
%{_usrsrc}/%{name}-%{version}/src/sm750_dither.c
%{_usrsrc}/%{name}-%{version}/src/sm750_dither.h
%{_usrsrc}/%{name}-%{version}/src/sm750_drm.c
%{_usrsrc}/%{name}-%{version}/src/sm750_drm_mode.c
%{_usrsrc}/%{name}-%{version}/src/sm750_drm_mode.h
%config(noreplace) %{_sysconfdir}/modprobe.d/%{module_name}.conf
%config(noreplace) %{_sysconfdir}/modules-load.d/%{module_name}.conf
%{_datadir}/X11/xorg.conf.d/20-%{module_name}.conf
%dir %{_prefix}/lib/%{name}
%{_prefix}/lib/%{name}/write-xorg-config
%doc README.md LICENSE docs/RELEASE-NOTES.md docs/TESTING.md packaging/copyright

%changelog
* Thu Dec 10 2026 kodemunkie <kodemunkie@users.noreply.github.com> - 0.6.20-6
- Release 0.6.20-6: the per-write cursor trace now requires cursor_debug=1.
  sm750_cursor_work_fn printed "cursor write:" on every cursor location or
  address write regardless of the parameter, at about 25 lines per second in
  a moving-pointer Plasma session (1723 lines in a 67.7 s window, see
  docs/evidence/mesa-gallium/38-ac4-acceptance-arm-r5.txt), which flooded the
  kernel ring buffer. The line is now wrapped in if (cursor_debug), so a
  default build (cursor_debug=N) logs nothing from that path; the deferral
  counters and the cursor_write_ns timestamp stay unconditional, and the
  atomic-check line is gated as before. Set cursor_debug=1 to get the trace.
* Fri Dec 04 2026 kodemunkie <kodemunkie@users.noreply.github.com> - 0.6.20-5
- Release 0.6.20-5: defer the cursor location write to the vertical blank.
  The commit path now publishes the newest composed location and arms a
  one-shot drm_vblank_work for the next vblank instead of poking
  HWC_LOCATION from atomic_update, where the write could land in active
  scanout and restart the sprite fetch with no double buffer. The work
  coalesces every commit before that vblank into one write of the newest
  location, rewrites the enable word only when the cursor is not enabled,
  and is cancelled from plane disable, CRTC disable and remove so no MMIO
  write follows a powered-down display. A failed arm is counted in
  cursor_vblank_errors and never falls back to an immediate poke. The new
  read-only cursor_writes_active counter compares PANEL_CURRENT_LINE with
  the display height before each write and is the instrument for a real
  smear; it does not measure the compositor's Shake Cursor effect, which
  scales the sprite uniformly and decays on its own.
* Thu Dec 03 2026 kodemunkie <kodemunkie@users.noreply.github.com> - 0.6.20-4
- Release 0.6.20-4: cursor sprite quality and register churn. The palette is
  now estimated with alpha-squared weights and a low-alpha cut-off, so the
  three RGB565 entries are distinct and the soft shadow no longer drags the
  middle entry to an opaque mid grey (0x738e measured); the alpha decision
  keeps alpha below 128 transparent and dithers only the 128..255 band on a
  2x2 matrix, so the antialiased ring stops reading as a checkerboard. The
  sprite is rebuilt with HWC_ADDRESS=0 held across the image and palette
  writes, and an identical commit no longer rewrites HWC_LOCATION or
  HWC_ADDRESS, which removes the mid-scanout fetch restart that read as
  pointer wobble. Disable keeps the uploaded image, so a re-bind re-enables
  the sprite without a second 1024-byte copy, and the staging-bench line
  gained a cursor_ns field after the unchanged cursor_us.
* Thu Dec 03 2026 kodemunkie <kodemunkie@users.noreply.github.com> - 0.6.20-3
- Release 0.6.20-3: lower the DRM framebuffer floor to 1x1 so the compositor's
  cursor-sized ARGB8888 framebuffer is accepted and the hardware cursor plane
  can be enabled; sm750_mode_valid keeps the 320x200 display minimum.
* Wed Dec 02 2026 kodemunkie <kodemunkie@users.noreply.github.com> - 0.6.20-2
- Rebuild carrier at release 2: the shipped source tree now matches HEAD
  54b4662, whose staging-bench line appends cursor_us (commit 3037ec7).
  Release 1 shipped the pre-3037ec7 tree, so a DKMS rebuild for
  7.3.5-100.fc43 kept the older format string. No source change relative
  to git; only the packaged tree and the release number move.
* Wed Dec 02 2026 kodemunkie <kodemunkie@users.noreply.github.com> - 0.6.20-1
- Release 0.6.20: add the cursor_debug module parameter, off by default,
  which logs the cursor plane state on each changed atomic check and
  update so a rejected KWin TEST_ONLY commit can be diagnosed.
* Wed Dec 02 2026 kodemunkie <kodemunkie@users.noreply.github.com> - 0.6.19-1
- Release 0.6.19: the CPU shadow path keeps one RGB565 copy per backbuffer
  and compares each dithered row before copying it, so a row the target
  buffer already holds is skipped. staging-bench reports rows_total and
  rows_copied next to the existing upload and flip timings.
* Tue Dec 01 2026 kodemunkie <kodemunkie@users.noreply.github.com> - 0.6.18-1
- Release 0.6.18: CPU shadow copies are the default again. On a full
  1920x1080 RGB565 frame memcpy_toio measured 171 MB/s against 59 MB/s for
  DMA1, so enable_dma is now opt-in for experiments and disable_dma still
  vetoes it. The DMA timeout rises to 30 ms, enough for the largest 524288 B
  batch at the measured rate, so an explicit enable_dma=1 run cannot abort
  its own transfer.
* Tue Dec 01 2026 kodemunkie <kodemunkie@users.noreply.github.com> - 0.6.17-1
- Release 0.6.17: the panel_gamma success message reports the register value
  read back after the resume, not the intermediate value written before it.
  Behaviour is unchanged; the message was misleading.
* Tue Dec 01 2026 kodemunkie <kodemunkie@users.noreply.github.com> - 0.6.16-1
- Release 0.6.16: the rgb565-bbdither backend gains a colour-correction stage.
  color_brightness, color_contrast and color_gain_red/green/blue (all writable
  at runtime) are compiled into the dither tables, so gain, brightness and
  contrast around the 128 pivot cost nothing per pixel. dither_green_gain is
  writable and defaults to 100, the neutral green gain.
- Release 0.6.16: panel_gamma is a writable boolean that sets or clears
  PANEL_DISPLAY_CTRL.DISPLAY_CTRL_GAMMA with a read-modify-write on the live
  pipe, and re-applies the stored value after a resume.
* Tue Dec 01 2026 kodemunkie <kodemunkie@users.noreply.github.com> - 0.6.15-1
- Release 0.6.15: shadow uploads batch by the real scanout pitch, so the DMA1
  engine finally engages on 1920-wide RGB565 rows (61440 bytes per transfer,
  about 68 transfers per frame instead of 1080).
- Release 0.6.15: scanout_format is writable at runtime. A switch validates the
  name, checks that the new frame and its backbuffer still fit below the cursor,
  allocates the dither state on demand, and suspends and resumes the pipe
  instead of requiring a module reload.
* Tue Dec 01 2026 kodemunkie <kodemunkie@users.noreply.github.com> - 0.6.14-1
- Release 0.6.14: the DMA1 completion interrupt bit is corrected to bit 9 per the datasheet, so the PCI interrupt line asserts.
* Tue Dec 01 2026 kodemunkie <kodemunkie@users.noreply.github.com> - 0.6.13-1
- Release 0.6.13: a client frame identical to the one already on the panel is
  no longer uploaded. The shadow worker keeps a snapshot of the pixels it last
  presented, compares the queued frame against it row by row, and on a match
  skips the dither, the 4 MB upload and the FB_ADDRESS flip while still
  completing the commit through the vblank event. A repeated frame cost about
  34 ms (25 ms upload plus 8-12 ms flip wait) at roughly two frames per second
  on a static 1920x1080 desktop; the comparison costs well under 1 ms. The
  snapshot is invalidated on mode set, pipe enable, resume, test-card paint,
  flip timeout, partial upload and async reseed, and a generation counter that
  moved during an upload invalidates instead of refreshing, so a stale
  snapshot costs one full upload and can never skip a real change.
- New sysfs attribute frames_skipped beside the b8 counters exposes how many
  frames took the skip path.
* Sat Nov 28 2026 kodemunkie <kodemunkie@users.noreply.github.com> - 0.6.12-1
- Release 0.6.12: the A65 teardown watchdog reports a stuck teardown by
  name; A65 stays open.
* Sat Nov 28 2026 kodemunkie <kodemunkie@users.noreply.github.com> - 0.6.11-1
- Release 0.6.11: the instrumented build. The remove path now follows the
  teardown contract measured for A65: the DRM client list is torn down under
  its mutex, `drm_atomic_helper_shutdown()` runs before the shadow workqueue
  teardown, the queue is destroyed inside `.remove` with its devres action
  removed, and `drm_dev_unplug()` is last. The two fbcon-reachable pipe paths
  no longer block on `mode_lock`: they use `mutex_trylock()` and defer the
  drain instead of waiting on a lock the teardown path owns.
- The teardown trace carries nineteen `A65: <mark>` records instead of
  sixteen, and `tests/check-a65-trace.sh` pins the new order with nine
  planted controls.
- Eleven GAP-B8 counters join the existing sysfs group as 0444 attributes:
  `b8_mode_attempts`, `b8_mode_failures`, `b8_mode_retries`,
  `b8_stage_failures`, `b8_i2c_write_timeouts`, `b8_i2c_recoveries`,
  `b8_ready_expired`, `b8_ddc_grant_timeouts`, `b8_edid_reads`,
  `b8_edid_failures` and `b8_counters_epoch_s`. They are readable without
  privilege so a soak can match a recurrence without root.
* Fri Nov 27 2026 kodemunkie <kodemunkie@users.noreply.github.com> - 0.6.10-1
- Release 0.6.10: a default-off teardown trace that makes the next hot-reload
  capture possible. With `a65_trace=1` the remove path prints sixteen
  bracketed marks through `pr_err` - before and after `drm_dev_unplug()`,
  around the atomic shutdown, the framebuffer release, the client and work
  teardown - so the wedge that leaves `modprobe -r` stuck in `Unloading`
  can be located instead of guessed. The parameter is off by default, the
  order of every call in the path is unchanged, and the marks are covered
  by a source gate so they cannot drift.
- Also in this release: the A54 last-close limitation is proven rather than
  suspected, and the static gate compares each kernel tree against its own
  baseline instead of against every tree at once.
* Fri Nov 27 2026 kodemunkie <kodemunkie@users.noreply.github.com> - 0.6.9-1
- Release 0.6.9: a root-only pm_probe attribute beside the DRM device drives
  the suspend and resume callback bodies directly, because a devices-level
  pm_test cycle is refused by the two neighbouring Tesla P100s on the
  reference host and the driver's sleep path has never executed there. The
  write returns the byte count on success and propagates a callback failure,
  so a probe script under `set -e` stops on an error. The attribute logs the
  command and each callback result with the `pm probe: ` prefix. It is a
  measurement aid, not a system sleep: no PCI config save/restore, no D3hot,
  no power-state change.
* Thu Nov 26 2026 kodemunkie <kodemunkie@users.noreply.github.com> - 0.6.8-1
- Release 0.6.8: a production-readiness pass over the whole driver. The direct
  scanout path now rejects a primary plane whose framebuffer does not cover the
  mode and bounds its window against VRAM, so a client can no longer make the
  engine read past the buffer it handed over. A failed hardware enable no
  longer arms vblank, CRC and the commit event - the commit times out visibly
  instead of reporting success on a dark panel. EDID reads under get_modes are
  a single bounded attempt, so a monitor with absent DDC no longer stalls
  unrelated modesets. drm_crtc_vblank_get moved out from under event_lock, the
  DMA completion is re-read before a timeout is declared, INT_MASK_DMA1 is
  re-armed after ddk750_init_hw, the SWI2C pin parameters are validated before
  they narrow to u8, the test_pattern parameter is parsed once at probe rather
  than per commit, and too-small VRAM is refused at probe. The CRC reader no
  longer reports a 0x0 window with the previous mode's pitch after the last
  client exits.
* Wed Nov 25 2026 kodemunkie <kodemunkie@users.noreply.github.com> - 0.6.7-1
- Release 0.6.7: the device withdraws the framebuffer-modifier capability
  (.fb_modifiers_not_supported on both mode_config function structs), because
  the simple display pipe advertises DRM_FORMAT_MOD_LINEAR alone. KWin 6.7.5
  submitted a modifier the plane did not advertise, AddFB2 failed with EINVAL
  and the panel stopped scanning; DRM_CAP_ADDFB2_MODIFIERS now reports 0 and
  every client submits a modifiers-free AddFB2.
* Wed Nov 25 2026 kodemunkie <kodemunkie@users.noreply.github.com> - 0.6.6-1
- Release 0.6.6: crc_window_bytes is writable at runtime (mode 0644), so the
  scanout CRC source and the sm750_scanout debugfs dump can read back a whole
  visible frame instead of the 262144-byte default. The reader still clamps the
  window to the visible frame, so a large write cannot read past it. A full
  1920x1080 XRGB8888 frame is 8294400 bytes: the dump becomes a diagnostic
  action, not something to poll.
* Wed Nov 25 2026 kodemunkie <kodemunkie@users.noreply.github.com> - 0.6.5-1
- Release 0.6.5: the driver advertises DRIVER_RENDER, so the card registers a
  render node (/dev/dri/renderDN) alongside card0. kwin 6.7.5 skips a DRM
  device that has no render node, so compositors which demand one can at least
  open the device. SM750 has no 3D engine: the node carries only dumb-buffer
  and PRIME/dma-buf primitives plus the render-allowed core ioctls, and it is
  not a claim of GL capability (Mesa has no SM750 driver; kms_swrast only).
  DRIVER_MODESET is kept on the same line so the card keeps its modesetting.
  New gate tests/check-render-node.sh, with three planted controls.
* Sun Nov 22 2026 kodemunkie <kodemunkie@users.noreply.github.com> - 0.6.4-2
- Rebuild so this package carries the same release number as
  sm750hdmifb-tools 0.6.4-2, which fixes the sm750-smi banner alignment. The
  module payload is unchanged from 0.6.4-1; sm750-pkg refuses a mismatched
  release pair, so both halves move together.
* Sun Nov 22 2026 kodemunkie <kodemunkie@users.noreply.github.com> - 0.6.4-1
- Release 0.6.4: the driver publishes twelve monitoring attributes on the
  device node (/sys/class/drm/cardN/device): mem_info_vram_total,
  vram_total_bytes, vram_used_bytes, active_mode, active_mode_refresh_hz,
  active_mode_pixel_clock_khz, hpd, rxsense, link_state, active_crtc,
  vblank_count, crc_supported; the attribute group attaches before
  drm_dev_register and every show handler is sysfs_emit with a driver-data
  null guard; gate tests/check-sysfs-attributes.sh. The SiI9024A DDC grant
  waits up to 2000 ms in 200 ms polls with one bus clear and one retry per
  mode set, and the grant switch is released on every exit path; gate
  tests/check-sii902x-recovery.sh now rejects nine planted controls.
- Release 0.6.3: the SiI9024A readiness wait gates on the live HPD bit stable
  for 100 ms with a 500 ms budget instead of requiring the powered-receiver
  bit for 2000 ms, so a plugged but unpowered sink no longer reads as "not
  ready"; a TPI write that times out on the bit-banged bus clears the bus,
  waits 10 ms and retries, three attempts in total, before continuing on the
  compatibility path, so a transient stall no longer fails the modeset with
  -110; the EDID read is skipped while the transmitter is powered down; defect
  A42, gate tests/check-sii902x-recovery.sh.
- sm750-smi is not in this package: rpm cannot attach an arch-dependent
  subpackage to a noarch parent, so the utility is packaging/
  sm750hdmifb-tools.spec (sm750hdmifb-tools) from the same source archive.
  The file list of this package is unchanged.
* Sat Nov 21 2026 kodemunkie <kodemunkie@users.noreply.github.com> - 0.6.2-3
- The stale purge in %posttrans now also clears a dangling DKMS active-version
  link. 0.6.2-2 moved the purge ahead of the build loop, but a host whose
  /var/lib/dkms/sm750hdmifb/kernel-<kernel>-<arch> link still points at a
  version rpm erased an earlier time kept failing: do_install() in dkms 3.4.4
  reads the version out of that link target without checking that it is still
  registered, uninstalls it before installing the new version, and dies 6 when
  that fails, so no kernel received the module while "dkms status" listed only
  the new version. A dangling link is not a registration, so the
  version-driven purge could not see it; the second loop removes it before the
  build loop, leaves a link that resolves and any other path alone.
* Sat Nov 21 2026 kodemunkie <kodemunkie@users.noreply.github.com> - 0.6.2-2
- The stale-registration purge in %posttrans now runs before the DKMS build
  loop: a registration left broken by an earlier package (version directory
  present, source/dkms.conf gone) makes "dkms install" abort while uninstalling
  the older version, so 0.6.2 was never installed and /lib/modules kept the
  0.6.1 module; a removal that fails now also deletes a demonstrably broken
  registration tree, which is what dkms itself instructs. The CLEAN directive is
  dropped from dkms.conf: dkms 3.4.4 only prints "Deprecated feature: CLEAN"
  for it and never runs it. The console helper prints the zero-frame hint only
  when the read crc32 is the zero-frame value.
* Sat Nov 21 2026 kodemunkie <kodemunkie@users.noreply.github.com> - 0.6.2-1
- Release 0.6.2: a test-card fallback paints an EBU colour bar pattern, a
  grayscale staircase, a grid, a crosshair and a border into the scanout window
  when the pipe is enabled with an unowned, entirely blank frame, so a panel
  with no client is never dead-black; the card rotates its palette every five
  seconds and carries a bouncing disc whose tick repaints only the two bounding
  boxes it touches (about 35 KiB at 1080p in 32 bpp, not the 8 MiB frame), which
  keeps a static panel from burning in; parameters test_pattern,
  test_pattern_period_ms and test_pattern_anim_ms, the last two writable at
  runtime; an armed scanout CRC source cancels the card and owns the window for
  its whole lifetime, so the CRC stream can no longer be torn by a repaint, and
  a frame from a userspace DRM master is never overwritten; new gate
  tests/check-test-pattern.sh; new helper tools/sm750-console.sh reports the
  VT mode, the fbcon bind state and the scanout content.
* Fri Nov 20 2026 kodemunkie <kodemunkie@users.noreply.github.com> - 0.6.1-1
- Release 0.6.1: the display-control transition waits compare through a mask
  and re-poke the register on every poll, and the mode wait budget is derived
  from the vertical period instead of a fixed iteration count, so a modeset no
  longer reports "failed to enable HDMI mode" on this panel; the display-off
  result is no longer discarded and an enable failure dumps PANEL_DISPLAY_CTRL,
  PANEL_PLL_CTRL, SYSTEM_CTRL and PANEL_CURRENT_LINE; a blank console
  framebuffer now names the KD_GRAPHICS precondition once; new gates
  tests/check-restore-path.sh and tests/check-console-blank.sh.
* Wed Nov 18 2026 kodemunkie <kodemunkie@users.noreply.github.com> - 0.6.0-1
- Release 0.6.0: driver reports its version through drm_driver major/minor/
  patchlevel so modetest no longer prints 0.1.0; read-only debugfs "regs"
  register dump; RPM/DKMS packaging path with the rootless gate.
* Wed Nov 18 2026 kodemunkie <kodemunkie@users.noreply.github.com> - 0.5.9-1
- Initial DKMS source RPM: mirrors the 0.5.9 Debian payload, registers in %post,
  builds and installs in %posttrans, unregisters in %preun.

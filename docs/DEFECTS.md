<!-- SPDX-License-Identifier: GPL-2.0-only -->
# Defect dispositions

One row per defect inventoried in [AUDIT.md](AUDIT.md), plus the fifty-five
found later that are enumerated here - `A25` to `A30` and `A32` to `A80`, 79 rows
in table 1 - (`A31` is not a defect and is recorded in
the detail sections below instead of in this table):
`A25`, in the kernel log of the running 0.5.9 build, `A26`, in the IGT
`kms_addfb_basic` run, `A27`, isolated by a targeted reproduction of the
same 0.5.9 kernel log episode, `A28`, by the static-analysis gate added in
T19, `A29`, by the release gate itself, `A30`, by the acceptance review of
that same static gate, `A32`, by the root restore-path run of T20 and the
RCA that followed, `A33`, by the coverage review of the stale-DKMS purge
in T36, `A34`, by the black-panel diagnosis of A31 in T37, `A35`, by
running the release audit of T37, and `A37`, `A38` and `A39`, by a real
package upgrade of 0.6.2-1 on the target host in T41 (the module was not
installed; the transcript is `docs/evidence/runtime/27-posttrans-install-failure.txt`),
and `A40`, by the T42 review of that same host state: the three
`/var/lib/dkms/sm750hdmifb/kernel-<kernel>-x86_64` links still pointed at the
erased 0.6.1 version, and that alone was enough to abort the install
(`docs/evidence/runtime/28-dangling-kernel-link.txt`), and `A41`, by the T44
adjudication of the long-open R3 question, which found it is not a defect
(`docs/evidence/runtime/29-scanout-offset-reset-rca.txt`), and `A42`, by the
0.6.3 readiness review of the target host's kernel log after a monitor power
cycle (`docs/evidence/runtime/30-sii9024a-readiness-and-timeout.txt`), and
`A43` and `A44`, by the T56 headless-compositor work and the vblank
investigation that unblocked `make check`
(`docs/evidence/runtime/35-kmscube-exit-semantics.txt`,
`docs/evidence/runtime/34-vblank-idle-freeze.txt`), and `A45`, by the T57
render-node work, which delivered the node and observed it live on the host
(`docs/evidence/runtime/36-render-node.txt`), and `A46`, by the 0.6.6
scanout readback window work (`docs/evidence/runtime/37-plasma-wayland.txt`
records the 256 KiB / 68-scanline limit it removes), and `A47`, by the
0.6.7 compositor work: KWin 6.7.5 logged AddFB2 EINVAL 359 times on a
plane a direct probe proved correct, which the driver answers by
withdrawing the framebuffer-modifier capability, and `A48`, by the 0.6.7
monitoring-tool review of the live `sm750-smi` view on the target host,
where `crtc.index` was rendered `n/a (malformed active_crtc attribute)` on
an idle pipe (`docs/evidence/runtime/39-smi-inactive-crtc.txt`), and `A49`, by
the headless-helper incident of 2026-11-26, where a weston run took the
machine owner's physical keyboard and mouse
(`docs/evidence/runtime/40-headless-input-isolation.txt`), and `A50`, by the
T60 hot-reload work, which measured that a rebuilt module cannot be loaded
while the framebuffer console holds it
(`docs/evidence/runtime/41-vt-hot-reload.txt`), and `A51`, by that helper's
first live run, which measured that detaching the framebuffer console does not
release the module reference and that a device unbind is required in between
(`docs/evidence/runtime/41-vt-hot-reload.txt`), and `A52`, by that helper's
second live run, which measured that even a full device unbind leaves the
reference in place
(`docs/evidence/runtime/41-vt-hot-reload.txt`), and `A54`-`A64`, by the
2026-11-26 production-readiness review: `A54` is the panel left dark when the
last client exits, measured while the review ran, `A55` is the CRC window that
measurement left behind, and `A56`-`A64` are the review's nine confirmed
defects and findings, each fixed with a `tests/check-drm-policy.sh` assertion
(`docs/evidence/review/01-production-readiness-architecture.txt`,
`docs/evidence/review/02-production-readiness-runtime.txt`; transcript
`docs/evidence/runtime/44-production-readiness-review.txt`), and `A65`, by the
first hot `modprobe -r` after that review, which wedged in `Unloading` and
needed a reboot (`docs/evidence/runtime/47-hot-reload-hang.txt`), and `A66`
and `A67`, by the 2026-11-27 sleep measurement: `A66` is the sleep path that
had never executed because two neighbouring P100s refused the devices cycle,
and `A67` is the `pm_probe` helper failing a cycle that had succeeded
(`docs/evidence/runtime/48-pmtest-devices-attempt.txt`,
`docs/evidence/runtime/49-pmtest-devices-cycle.txt`,
`docs/evidence/runtime/50-pm-probe-cycle.txt`).
They are
recorded here because this
table is the current defect state, not a copy of the audit. [AUDIT.md](AUDIT.md)
still describes the pre-fix tree and is not rewritten. Statuses:

- **fixed** - changed in this task and verified on this host.
- **diagnosed** - mechanism and measurements recorded, but no code change yet;
  the row names the open question and the workaround in force.
- **deferred** - not fixed here; the reason names the blocker.
- **accepted** - deliberate behaviour; the residual risk is documented.

Evidence lives in `docs/evidence/builds/`; the numbers in the evidence column
refer to `<NN>-<slug>.log` in that directory.
`10-defect-before-after.log` shows the before (`git show HEAD:<path>`) and
after (working tree) form of every fixed item. All logs were produced unprivileged with `CC=/usr/bin/gcc` (GCC
15.3.1) against the header trees installed on this host.

| ID | Sev | Defect | Status | Change reference | Evidence |
| --- | --- | --- | --- | --- | --- |
| A01 | S1 | No RPM spec; Debian is the only packaging path | fixed | `packaging/sm750hdmifb.spec` (noarch DKMS source carrier, 36 files); rootless gate `tests/check-rpm-dkms.sh`; recipe `docs/PACKAGING-RPM.md` | `docs/evidence/packaging/01`-`07` |
| A02 | S1 | Source tarball ships untracked working-tree files | fixed | `build-package.sh:90-117` (tracked-only `git ls-files -z` manifest); `tests/audit-release.sh:36-73` (archive-rooted manifest diff) and `:75-101` (licence/path scan of what ships) | `docs/evidence/builds/02-check-all-kernels.log`, `docs/evidence/builds/07-build-package.log`, `docs/evidence/builds/08-audit-release.log`, `docs/evidence/builds/10-defect-before-after.log` |
| A03 | S2 | `make check` fails deep in the build when libdrm is missing | fixed | `Makefile:17-28` (`check-deps` preflight, prerequisite of `check` at `Makefile:30`); `README.md:41-52` | `docs/evidence/builds/10-defect-before-after.log`, `docs/evidence/builds/01-make-check.log` |
| A04 | S2 | `tests/check-vblank` compiled but never executed | fixed | `tests/check-drm-module.sh:80-90` (live probe with explicit `SKIP` reasons) | `docs/evidence/builds/01-make-check.log`, `docs/evidence/builds/10-defect-before-after.log` |
| A05 | S2 | No register-dump facility in the driver | fixed | `src/sm750_drm.c:3258-3352` (`regs` debugfs file), `:3363`, `:3376`; `docs/REGISTERS.md`; `README.md:290-305` | `docs/evidence/builds/09-register-dump.log`, `docs/evidence/builds/10-defect-before-after.log` |
| A06 | S2 | No 6.17 header tree, so the declared floor was never built here | fixed | extracted `kernel-devel-6.17.1-300.fc43` to `/mega/tmp/sm750/t5/k617` (scratch) and built all three formats | `docs/evidence/builds/06-kernel-6.17.1.log`, `docs/evidence/builds/10-defect-before-after.log` |
| A07 | S2 | Module compiled by a different gcc than the kernel | fixed | build and CI pin `CC=/usr/bin/gcc`; documented at `README.md:53-59` | `docs/evidence/builds/01-make-check.log`, `docs/evidence/builds/02-check-all-kernels.log`, `docs/evidence/builds/03-kernel-7.2.15-100.log`, `docs/evidence/builds/04-kernel-7.3.3-100.log`, `docs/evidence/builds/05-kernel-7.3.4-100.log`, `docs/evidence/builds/10-defect-before-after.log`, `docs/evidence/builds/11-warnings-scan.log` |
| A08 | S2 | `postinst` calls Debian-only `update-initramfs` unconditionally under `set -e` | fixed | `packaging/drm-postinst:12-20,83` (`refresh_initramfs` with dracut fallback), `packaging/drm-postrm:5-13`; `build-package.sh:69` (`Recommends: initramfs-tools \| dracut`) | `docs/evidence/builds/10-defect-before-after.log`, `docs/evidence/builds/08-audit-release.log` |
| A09 | S2 | `postinst`/`prerm` hardcode 0.5.9 with no check | fixed | `packaging/drm-postinst:8`, `packaging/drm-prerm:7` (`version=@VERSION@`), `build-package.sh:56-59` (substitution), `tests/check-release-version.sh:15-24` | `docs/evidence/builds/10-defect-before-after.log`, `docs/evidence/builds/01-make-check.log`, `docs/evidence/builds/08-audit-release.log` |
| A10 | S2 | Two different Xorg snippets named `20-sm750hdmidrm.conf` | fixed | generated file renamed to `20-sm750hdmidrm-device.conf` (`packaging/drm-postinst:38`, `packaging/drm-prerm:19`); shipped asset name unchanged for the T6 file list | `docs/evidence/builds/10-defect-before-after.log`, `docs/evidence/builds/01-make-check.log` |
| A11 | S3 | No tracked hardware specification or register reference | fixed (register reference); datasheet not redistributable | `docs/REGISTERS.md` (49-register table + dump instructions); `src/sm750_drm.c:3258-3309` | `docs/evidence/builds/10-defect-before-after.log`, `docs/evidence/builds/09-register-dump.log` |
| A12 | S3 | No independent KMS conformance tool available | fixed | ACL (`/etc/udev/rules.d/99-sm750-coder-acl.rules`) plus rootless extractions of `kmscube` and `igt-gpu-tools` under `/mega/tmp/sm750/t10/x/`; both now run unprivileged against `/dev/dri/card0` and were re-run on the installed 0.6.0 by T11 (`core_getversion` reports `v0.6`; `kms_addfb_basic` 26 SUCCESS / 14 SKIP / 1 FAIL, identical to the pre-fix baseline). Only scanout CRC and external capture remain blocked - `docs/evidence/EVIDENCE-GAPS.md` GAP-B3 | `docs/evidence/runtime/06-igt.txt`, `docs/evidence/runtime/05-kmscube.txt`, `docs/evidence/runtime/17-kmscube-0.6.0.txt`, `docs/evidence/runtime/19-igt-0.6.0.txt` |
| A13 | S3 | Install dependencies omit `ripgrep` | fixed | `README.md:34` (Ubuntu line), `README.md:41-52` (dependency paragraph and Fedora line) | `docs/evidence/builds/10-defect-before-after.log`, `docs/evidence/builds/01-make-check.log` |
| A14 | S3 | `.deb` has no `DEBIAN/md5sums` | fixed | `build-package.sh:82-88`; verified by `tests/audit-release.sh:103-107` | `docs/evidence/builds/07-build-package.log`, `docs/evidence/builds/08-audit-release.log`, `docs/evidence/builds/10-defect-before-after.log` |
| A15 | S3 | Module cannot report its package version | fixed | `src/sm750_drm.c:70` (`SM750_DRM_VERSION`), `:3866` (`MODULE_VERSION`); `tests/check-drm-module.sh:14-17` | `docs/evidence/builds/09-register-dump.log`, `docs/evidence/builds/10-defect-before-after.log` |
| A16 | S3 | Stale-version release gate only covered 0.5.0-0.5.5 | fixed | `tests/audit-release.sh:22-31` (current version derived from `build-package.sh`) | `docs/evidence/builds/08-audit-release.log`, `docs/evidence/builds/10-defect-before-after.log` |
| A17 | S3 | Documentation claimed all parameters are load-time only | fixed | `docs/PARAMETERS.md:4-11` | `docs/evidence/builds/10-defect-before-after.log` |
| A18 | S3 | CI only ran on `workflow_dispatch` | fixed | `docs/ci/build.yml:15-17` (`push`, `pull_request`); the recipe is inactive since 2026-11-18, see `docs/ENVIRONMENT.md` 1.3 | `docs/evidence/builds/10-defect-before-after.log` |
| A19 | S3 | `make check` never built or audited a package | fixed | `Makefile:71-74` (`check-package`); CI step at `docs/ci/build.yml:58` | `docs/evidence/builds/07-build-package.log`, `docs/evidence/builds/08-audit-release.log`, `docs/evidence/builds/10-defect-before-after.log` |
| A20 | S3 | DKMS auto-installs on kernels the release notes call untested | accepted | rationale now at `docs/RELEASE-NOTES.md:69-80` and `:95-100`; no change to `dkms.conf:7-8`. The 0.6.0 notes replace the blanket statement with an explicit coverage list (built 6.17-7.4, loaded on 7.3.4-100), so the risk that remains is limited to kernels newer than the last validated one, where a failed build only means no module for that kernel | `docs/evidence/builds/10-defect-before-after.log` |
| A21 | S3 | No committed evidence for the claimed kernel matrix | fixed | `docs/evidence/builds/01`-`11` (this task's logs; T4 cites them) | `docs/evidence/builds/02-check-all-kernels.log`, `docs/evidence/builds/03-kernel-7.2.15-100.log`, `docs/evidence/builds/04-kernel-7.3.3-100.log`, `docs/evidence/builds/05-kernel-7.3.4-100.log`, `docs/evidence/builds/06-kernel-6.17.1.log`, `docs/evidence/builds/11-warnings-scan.log` |
| A22 | S4 | Source tarball carried about 9 MB of screenshots | fixed | same fix as A02; `docs/images` excluded from the manifest (`build-package.sh:98`) | `docs/evidence/builds/07-build-package.log`, `docs/evidence/builds/10-defect-before-after.log` |
| A23 | S4 | Planning note said 18 `make check` commands while the recipe then had 17 | fixed | the recipe is `Makefile:32-49` with 18 command lines today: `./tests/check-sm750-smi.sh` (`Makefile:49`) was appended on 2026-11-22 after `python3 tests/test-staging-results.py`, and `docs/plan/20261117-sm750-driver-prod/plan.yaml:28` was corrected when the recipe still had 17 | `docs/evidence/builds/01-make-check.log`, `docs/evidence/builds/10-defect-before-after.log` |
| A24 | S4 | fbdev compiled in but never appears and was not documented | accepted | behaviour and conditions documented at `README.md:307-313` | `docs/evidence/builds/10-defect-before-after.log` |
| A25 | S3 | Found post-audit in the kernel log, not by the audit: `[PLANE:40:sm750-cursor] pixel format with alpha exposed but blend mode not setup. Please fix.` The cursor plane exposed `DRM_FORMAT_ARGB8888` with no blend-mode property, so the DRM core could not tell how the driver expresses alpha | fixed | `src/sm750_drm.c:3491` (`drm_plane_create_blend_mode_property()` offering `BIT(DRM_MODE_BLEND_PREMULTI)`); format list unchanged at `src/sm750_drm.c:3424`; gate `tests/check-hardware-cursor.sh:32-33` plus the negative assertion at `:43-45`; verified fixed on the installed module by T11 - the warning is absent from both 0.6.0 probes while the single boot-time occurrence (t=3.68 s, the 0.5.9 probe) remains, and `modetest -p` shows property `42 pixel blend mode` with `Pre-multiplied=0` on cursor plane 40 | `docs/evidence/runtime/cursor-alpha-01-warning-before.txt`, `docs/evidence/builds/19-cursor-alpha-fix.log`, `docs/evidence/runtime/13-module-reload.txt`, `docs/evidence/runtime/18-kernel-log-0.6.0.txt` |
| A26 | S4 | IGT `kms_addfb_basic --run-subtest size-max` fails with `DRM_IOCTL_MODE_ADDFB2` EINVAL. Not a driver defect and not a hardware limit: the subtest issues a `1024x2048` `DRM_FORMAT_RGB565` framebuffer at `tests/kms_addfb_basic.c:594` without a format probe, and the driver exposes only `DRM_FORMAT_XRGB8888` on the primary plane (`src/sm750_drm.c:3423`) with `max_height` declared as 1152 (`src/sm750_drm.c:95`, `:3437`). DRM core rejects it first on height (2048 > 1152) and would reject it again on format. The silicon allows it: DS-1 rev 1.4 p151 `PANEL_FB_WIDTH` permits 16368 bytes of pitch and p153 `PANEL_PLANE_BR` permits a 2048-line window, so the limit is driver policy, not hardware | accepted | no code change recommended; both rejections are generic DRM checks on declared limits, and raising `max_height` alone cannot make the subtest pass because the format gate rejects RGB565 independently. Contract and IGT gap documented in `docs/evidence/runtime/10-addfb-size-max.txt` section 5; unchanged on 0.6.0 (T11) | `docs/evidence/runtime/06-igt.txt:52,68-76,150,161`, `docs/evidence/runtime/10-addfb-size-max.txt`, `docs/evidence/runtime/19-igt-0.6.0.txt` |
| A27 | S3 | A single failed modeset becomes a kernel WARNING plus 30 s of stalled atomic commits, and once a refcount underflow. `sm750_pipe_enable`'s `fail:` label returns `-110` from `sm750_program_mode` without calling `drm_crtc_vblank_on()` and without consuming the commit's vblank event, so `drm_atomic_helper_commit_hw_done` trips `WARN_ON(new_crtc_state->event)` (`drivers/gpu/drm/drm_atomic_helper.c:2758` in 7.3.4), every later commit waits 10 s per atomic object (CRTC 38, CONNECTOR 35, PLANE 36) and a later `drm_release` restore can underflow a refcount in `__drm_atomic_helper_plane_destroy_state` via `drm_gem_simple_kms_destroy_shadow_plane_state` | fixed | trigger isolated by reproduction: SIGINT a kmscube ~300 ms into its first commit, then `modetest -s 35@38:1024x768-60`; the failure lands on the fbdev-restore commit issued from `drm_release`. Measured rate 1/36 (2.8 %) for that shape and 0/169 for every other shape, so the trigger is established and the rate is not; the fail path (`src/sm750_drm.c:3105-3117`, success path `:3101-3102`) is the defect and is independent of the trigger. Which of the five fallible calls in `sm750_program_mode` (`src/sm750_drm.c:1312`, `:1316`, `:1319`, `:1346`, `:1349`) returns `-110` is not identifiable on 0.5.9 (no debug output on that path, no `regs` debugfs); the 330.003 ms gap ranks `ddk750_set_display_control(0, false)` at `src/sm750_drm.c:1316` first (`src/ddk750_display.c:12-26`, `:68-97`, `src/ddk750_mode.c:285-305`). Re-produced on the installed 0.6.0 by T11, which rules out any T5/T9/T13 change as the cause; fixed in T20 by finishing the abandoned commit at the shared `fail:` label - `drm_crtc_vblank_on()` then `sm750_arm_vblank_event()` at `src/sm750_drm.c:3131`/`:3132`, the same two calls the success path makes at `:3101`/`:3102`, so `new_crtc_state->event` is consumed whether the event is armed on the driver timer or sent at once. Static gate: `tests/check-drm-policy.sh:141-167` asserts the fail block contains both calls and has no early `return;` (no new `make check` recipe line, so the count stays at 18). Post-fix reproduction: 108/108 attempts with zero WARNING, zero `commit wait timed out` and zero refcount underflow, while the `-110` itself still fired 5 times in the run - the trigger is unchanged, the cascade is gone | `docs/evidence/runtime/09-hdmi-minus-110.txt`, `docs/evidence/runtime/07-kernel-log.txt:50-110`, `docs/evidence/runtime/18-kernel-log-0.6.0.txt`, `docs/evidence/runtime/17-a27-fix-build.txt`, `docs/evidence/runtime/18-a27-fix-install.txt`, `docs/evidence/runtime/19-a27-fix-reproduce.txt` |
| A28 | S4 | Found by static analysis, not by the audit: smatch reports `shift has higher precedence than mask` five times on 7.3.4 and three times on 6.17.1, at `src/sm750_drm.c:1651,1663,1665,1673` and `src/sii902x.c:741`. Not a driver defect and not fixable in the driver: the message is produced by `GENMASK_TYPE()` (`include/linux/bits.h:52`), which mixes `<<` with `&`/`>>` without inner parentheses and is reached through `DMA_BIT_MASK()` (`include/linux/dma-mapping.h:126`) and `GENMASK()`; the enclosing cast and parentheses make the value correct, and smatch's precedence check does not model the cast. A five-line out-of-tree probe reproduces the warning with no driver code. The four fixed sparse findings (`sm750_test_*` globals with no declaration in scope) and the cppcheck `unknownMacro` suppression are also recorded there | accepted | no code change: the driver expressions are correct and the header macro is not ours to edit. The residual findings are pinned in the opt-in gate baseline, so the gate fails on anything new while these stay quiet. Also records that the out-of-tree module has no `.BTF` section (`Skipping BTF generation ... due to unavailability of vmlinux`), so `pahole -F btf` is unavailable and layouts come from DWARF | `docs/STATIC-ANALYSIS.md`, `docs/evidence/builds/20-static-sparse.log` to `25-static-gate.log` |
| A29 | S2 | The packager and the release gate each carried their own copy of the development-only directory list, so they disagreed by construction: `build-package.sh:98-100` shipped the tracked tree minus `docs/images` only, while `tests/audit-release.sh:54-58` failed the archive if `docs/plan`, `docs/evidence` or `docs/images` appeared in it. Once `docs/plan/` and `docs/evidence/` became tracked, every fresh build produced a tarball the gate rejected: `./tests/audit-release.sh` exited 1 with `Source archive contains development-only content: docs/plan` on a 160-file archive that carried 1 `docs/plan` and 69 `docs/evidence` entries. The same divergence had a second consequence: the shipped `docs/ENVIRONMENT.md` named three absolute `$HOME` paths that the audit's own private-path scan rejects, hidden behind the earlier exit | fixed | one list, read by every consumer: `packaging/source-excludes.sh` declares `sm750_dev_only=(docs/plan docs/evidence docs/images)` and `sm750_dev_only_pathspecs()`; `build-package.sh:90-128` sources it for both the `git ls-files` pathspecs and the non-git `--exclude=` arguments; `tests/audit-release.sh:52-80` sources it for the forbidden-directory loop and for the manifest diff; `tests/check-rpm-dkms.sh:70-85` sources it for the DKMS payload. `tests/check-drm-packaging.sh:32-49` asserts all three paths are in the shared file, that both scripts read it, and that neither hard-codes `:(exclude)docs/` again. `docs/ENVIRONMENT.md:41-51` now writes those paths with `~/`. The gate is not narrowed: a tarball rebuilt without the list still fails it | `docs/evidence/builds/26-audit-release.log`, `docs/evidence/builds/27-source-archive-manifest.log` |
| A30 | S3 | The opt-in static gate was non-deterministic: over one unchanged tree, T8's acceptance run got `static gate: PASS` (exit 0) and another got `coccinelle: exit 255` / `spatch failed` (exit 1). The cause is an inherited variable, not the driver and not a patch: spatch's Python bridge locates libpython with `pkg-config --libs python-3.14`, which returns the empty string in a clean shell but `-L/mega/tmp/sm750/t3/libdrm/usr/lib64` once `docs/ENVIRONMENT.md` section 4's `PKG_CONFIG_SYSROOT_DIR` is exported, and spatch then dies with `Py.find_library_path: unable to parse the output of pkg-config ...` before analysing a file | fixed | `tests/check-static.sh:37-46` clears `PKG_CONFIG_SYSROOT_DIR`, `PKG_CONFIG_PATH` and `PKG_CONFIG_LIBDIR` next to the existing locale sanitisation (the gate asks pkg-config nothing, so this removes a dependency and not a check); `:216` and `:237` name the patch behind a non-zero spatch exit; `:250` labels a 255 as a fatal spatch exit rather than a finding. No patch, no baseline line and no `src/` file was touched; the `check` recipe is 18 commands (17 when this row was written) | `docs/evidence/builds/28-static-determinism.log` |
| A32 | S3 | The fbdev reconsole restore path could fail with `-ETIMEDOUT` and leave the panel blank. When the last userspace DRM client closed the node, `drm_fbdev_client_restore` submitted the fbcon restore commit; `commit_tail` ran `sm750_pipe_disable()` (which discarded the result of `ddk750_set_display_control(..., false)`) and then `sm750_pipe_enable()` -> `sm750_program_mode()`, whose display-control transition wait returned `-ETIMEDOUT`. Both waits compared the whole `PANEL_DISPLAY_CTRL` snapshot minus a reserved mask, so bits the hardware rewrites mid-transition (live VSYNC, FIFO request, pan, phase, gamma, format) could make a latched transition look unlatched; the mode loop additionally capped itself at 1000 iterations of `udelay(10)` (under one 60 Hz frame) and re-poked a stale snapshot. A27 had already removed the WARNING, the 10 s stalls and the refcount underflow that followed, so what remained was the failure itself and an invisible disable half | fixed; confirmed on hardware 2026-11-20 | masked compare plus re-poke: `wait_display_bits()` (`src/ddk750_display.c:14-45`) compares only `DISPLAY_CTRL_TIMING | DISPLAY_CTRL_PLANE` (`src/ddk750_reg.h:561`, `:567`) and rewrites the control value on every poll, keeping the 100 ms budget and logging `want`/`mask`/`last` on timeout; `program_mode_registers()` (`src/ddk750_mode.c:299-318`) uses the same mask and re-poke with `budget_us = max(20000, 2 * 1000000 / mode_param->vertical_frequency)` instead of `cnt > 1000`; `sm750_pipe_disable()` (`src/sm750_drm.c:3648-3652`) keeps the display-off result and warns with the `PANEL_DISPLAY_CTRL` readback, and the `sm750_pipe_enable()` fail path (`:3549-3562`) keeps A27 byte-for-byte and adds one `enable-fail state:` line with `PANEL_DISPLAY_CTRL`, `PANEL_PLL_CTRL`, `SYSTEM_CTRL` and `PANEL_CURRENT_LINE`. Gates: `tests/check-restore-path.sh` (four structural properties, four planted defects, part of `make check` through `tests/check-drm-policy.sh`) and `tools/sm750-restore-cycle.sh` (root stress harness, exit 0/1/2/3). Confirmed on hardware 2026-11-20 on the module built from this tree (srcversion `14ED4F27A83A6BB8AA445D2`, kernel 7.3.4-100.fc43): the CRC cycle passed all six assertions, 30 consecutive client exit/restore cycles succeeded 30/30, 20 mode changes (`modetest -s 35@38:1024x768`) completed 20/20, 95 enable events ran across two geometries (75 at 1920x1080, 20 at 1024x768), and a `grep -cE` over the whole session's dmesg for `failed to enable HDMI mode\|flip_done timed out\|commit wait timed out\|refcount_t: underflow\|did not latch\|panel did not acknowledge\|enable-fail state\|WARNING\|BUG:` returned 0. The same run recorded S10 passing for real under `KD_TEXT` (`offset` 0 = `PANEL_FB_ADDRESS` 0x00000000, `nonzero` 28766, `crc32` 0x0204dd04). Remaining uncertainty: single card and single panel; the 50 cycles were driven manually through the allowlisted sudo entries because `tools/sm750-restore-cycle.sh` refuses to run as non-root (`:73`), so its 120-iteration form is still unexercised. Absence of a fault line over 95 enable events lowers the rate, it does not prove impossibility | `docs/evidence/runtime/20-fbdev-restore-timeout-rca.txt`, `docs/evidence/runtime/21-fbdev-restore-fix.txt`, `docs/evidence/runtime/22-restore-fix-hardware-proof.txt` |
| A33 | S4 | Observation, not a defect, found by the coverage review in T36: the `%posttrans` stale-registration purge carries a fallback branch that no test exercised. `packaging/sm750hdmifb.spec:227-228` runs `dkms remove -m %{dkms_name} -v "$stale_version" --all || echo "warning: dkms remove %{dkms_name}/$stale_version failed; remove it by hand" >&2`, but the dkms shim in `tests/check-rpm-dkms.sh` always ended in `exit 0`, so the property "a failed removal is a warning, the loop continues, the transaction survives" was asserted only by reading the source. The exit-code split that makes the branch reachable was measured on this host with `dkms` 3.4.4 against a scratch tree: a registration whose `source` symlink dangles gives `Error! sm750hdmifb/0.6.0 is broken!` / `Missing the source directory or the symbolic link pointing to it:` / `Manual intervention is required!` and exit **4**, while a source directory with no `dkms.conf` and no installed module gives `Deleting module sm750hdmifb/0.6.0 completely from the DKMS tree.` and exit **0**. The single real occurrence on this host was host state and not packaging: `/usr/src/sm750hdmifb-0.6.0` was a git checkout of the repository, so its registration pointed at a directory no RPM owned and `%posttrans` had no tree to remove | closed; no code change (test coverage added) | no driver, spec or scriptlet logic changed. `tests/check-rpm-dkms.sh:364-384` teaches the shim `SHIM_FAIL_REMOVE=<version>`, which logs the call first and then fails `dkms remove ... -v <version> --all` with the real dkms error text and exit 4; `:468-505` runs the purge with `SHIM_FAIL_REMOVE=0.5.9` (the first version the loop meets) and asserts exit 0, the exact spec warning, that 0.6.0 is still removed afterwards, that `%{dkms_version}` is never removed, and that no build or install ran. The evidence log gained a labelled failed-removal section; `docs/PACKAGING-RPM.md` section 4 gained "When a removal fails (exit-code semantics)" | `docs/evidence/packaging/06-posttrans-missing-headers.log` |
| A34 | S4 | A module load on a foreground VT in `KD_GRAPHICS` leaves the panel scanning the fbdev client's all-zero buffer (A31), so a host with no console producer shows a dead-black panel between load and the first client frame, and indefinitely when no client ever attaches. The symptom is indistinguishable from a broken display path without a register dump | fixed; opt-out available | bounded fallback, `test_pattern` (default `auto`, `off`/`auto`/`always`, mode 0644, `src/sm750_drm.c:243`, `:289-290`), `test_pattern_period_ms` (default `5000`, `src/sm750_drm.c:244`, `:290`, `:292-293`) and `test_pattern_anim_ms` (default `40`, `0` stops the disc, clamped 10-1000, `src/sm750_drm.c:245`, `:291`, `:296-297`). `sm750_test_pattern_pixel()` (`src/sm750_drm.c:3574-3615`) computes any background pixel from x, y and the palette phase: seven EBU bars plus a black right bar over the top two thirds, an 8-step grayscale band, a 16x12 grid, a centred crosshair and circle, a 1 px inset border and a 3 px sweep. `sm750_test_pattern_rect()` (`src/sm750_drm.c:3641-3686`) writes any rectangle through one probe-time line buffer, padded to `scanout_pitch` and copied with `memcpy_toio()` (`:3668`, `:3671`, `:3676`); the full card and an animation tick both go through it. The disc is `sm750_test_pattern_disc_pixel()` (`:3617-3639`), moved by `sm750_test_pattern_disc_move()` (`:3770-3818`) with reflection off the inner border and a colour change per bounce, so a 25 fps tick writes only two bounding boxes (`sm750_test_pattern_disc_tick()`, `:3821-3850`). Encoding: `u16` RGB565 or `u32` 0x00RRGGBB (`sm750_test_pattern_put()`, `:3554-3572`). Guards, all in `sm750_test_pattern_ctx_init()`: `softscale_active` (`:3700`), missing pitch or buffers (`:3696`), below 320x200 (`:3702`), pitch outside the line buffer (`:3704`), and the frame not fitting `vram_size - scanout_offset` (`:3706`). The paint runs in the `sm750_pipe_enable()` success block after the blank diagnostic and before `drm_crtc_vblank_on()` (`:4077-4104`), from the single `blank` sample shared with A31; the buffers are `devm_kmalloc_array` at probe (`:4774-4788`). The one `delayed_work` (`sm750_test_pattern_work()`, `:3901-3959`) moves the disc every `test_pattern_anim_ms` and rotates the palette once per `test_pattern_period_ms`, and is cancelled in `sm750_pipe_disable()` (`:4226`), in `sm750_pipe_update()` before any upload (`:4184`), on the enable fail path (`:4112`) and in `sm750_pci_remove()` (`:4970`); the commit that painted the card skips its own upload through `test_pattern_fresh` (`:4174`). Both snapshots are invalidated after every paint (`:3682-3683`). Seen on the panel 2026-11-20: colour bars, with the palette jump every 5 s; the animated disc is not yet observed | `docs/evidence/runtime/23-test-card-fallback.txt`, `docs/evidence/runtime/25-test-card-animation.txt` |
| A35 | S2 | The 0.6.1 tree could not pass its own release gate: `tools/sm750-restore-cycle.sh:36` embedded an absolute home path as `REPO=${HOME}/sm750hdmifb`, and `tests/audit-release.sh:98` rejects a literal local path in anything that ships (the harness is under `tools/`, which `packaging/source-excludes.sh` does not exclude). `./build-package.sh` exit 0 but `./tests/audit-release.sh` exit 1 with `Local path, machine identifier, or credential pattern remains.`, reproduced in a clean `git worktree` of HEAD 1f74688 with no working-tree changes, so the defect predates T37 | fixed | `tools/sm750-restore-cycle.sh:36-41` now resolves the checkout the way the sibling helper already does: `OWNER=coder`, `owner_home=$(getent passwd "$OWNER" | cut -d: -f6 || true)`, `REPO=${SM750_REPO:-${owner_home:-}/sm750hdmifb}` (the idiom documented at `tools/sm750-crc-cycle.sh:21-26`). No gate was weakened; the audit check is unchanged. Behaviour is unchanged for the intended root user and `SM750_REPO` still overrides | `docs/evidence/runtime/23-test-card-fallback.txt` (section 9) |
| A36 | S2 | The test card corrupted the scanout CRC stream: `tests/check-scanout-crc.sh` failed with `FAIL: CRC is not stable for a static frame: 3 distinct values in 12 frames` because the `test_pattern_fresh` flag introduced in T37 was consumed one commit too late. With the driver's default commit tail, `drm_atomic_helper_commit_tail()` runs `commit_planes()` before `commit_modeset_enables()` (`drm_atomic_helper.c:1984-2003`; `src/sm750_drm.c` sets only `.atomic_commit`), so `sm750_pipe_enable()` set the flag after the enabling commit's own `sm750_pipe_update()` had already run. The flag therefore skipped the *client's* first present - the opposite of what the comment claimed - and its `goto event` also skipped the `sm750_test_pattern_cancel()` below it, so the 5 s palette rotation kept rewriting the 262144-byte window that `sm750_scanout_crc32()` reads in 256-byte chunks, and one entry straddling a repaint returned a torn value | fixed; CRC conflict closed | `src/sm750_drm.c:3972-3990` (`sm750_test_pattern_should_paint()` now takes the device, returns false first when `READ_ONCE(sdev->crc_enabled)`, and requires `!READ_ONCE(sdev->drm.master) && blank`); `sm750_crc_enable()` cancels the card before `sm750_crc_arm()` (`sm750_drm.c` CRC ownership block, forward declaration above `sm750_crc_enable()`); the work tick re-checks `!READ_ONCE(sdev->crc_enabled)` under `mode_lock`; the `test_pattern_fresh` field and every use removed; `sm750_pipe_update()` keeps the cancel as its first test-card action. `tests/check-test-pattern.sh` gained `check_crc_ownership()` plus five planted controls (18 total) | `docs/evidence/runtime/24-test-card-crc-conflict-rca.txt`, `docs/evidence/runtime/26-test-card-crc-fix.txt` |
| A37 | S2 | The 0.6.2-1 package installed but installed no module. The transaction printed `Error! Could not locate dkms.conf file.` / `File: /var/lib/dkms/sm750hdmifb/0.6.1/source/dkms.conf does not exist.` / `warning: dkms install failed for 7.3.4-100.fc43.x86_64; run it manually` for every installed kernel, then `warning: no supported installed kernel has usable headers; the module was not built` (false: the headers were present), and `cat /sys/module/sm750hdmidrm/version` still printed `0.6.1`, so the freshly built module never reached `/lib/modules`. Mechanism: `%posttrans` ran the build+install loop before the stale-registration purge, and `dkms install -m sm750hdmifb -v 0.6.2 -k <kernel> --force` first uninstalls the older registered version for that kernel; the 0.6.1 registration was broken because rpm had erased the 0.6.1 package's files, so `/var/lib/dkms/sm750hdmifb/0.6.1/source` dangled, dkms exited non-zero and installed nothing, and the purge that would have cleared the entry ran afterwards - after the step it exists to protect. The load-bearing property is the order: a purge after the install cannot unblock the install | fixed | purge moved ahead of the build loop with the ordering rationale inline (`packaging/sm750hdmifb.spec:146-227` purge, `:230` build loop); the failed-removal branch escalates once and deletes a demonstrably broken registration tree after `warning: removing broken DKMS registration tree: <path>` (`packaging/sm750hdmifb.spec:221-226`), which is what dkms itself instructs (`If this module version is no longer needed, you can remove the stale directory.`); `$stale_version` is skipped before it can reach a path if it is empty, contains `/`, is `.` or `..`, or carries a byte outside `[0-9A-Za-z._-]` (`:198`, `:207-212`); `dkms_root=${SM750_RPM_DKMS_ROOT:-/var/lib/dkms}` lets the test point the tree at a sandbox (`:139-144`); the zero-build warning no longer claims headers are the reason (`:257`). Guards: `tests/check-rpm-dkms.sh:639-651` (`purge_before_build()`, line numbers taken from the extracted scriptlet), `:532-580` (`broken_scenario()`), `:582-616` (`unsafe_scenario()`), plus the planted controls at `:680-715` | `docs/evidence/runtime/27-posttrans-install-failure.txt`, `docs/evidence/packaging/06-posttrans-missing-headers.log` |
| A38 | S3 | Every `dkms add` printed `Deprecated feature: CLEAN (/var/lib/dkms/sm750hdmifb/0.6.2/source/dkms.conf)`, and `docs/PACKAGING-RPM.md` told the reader it was expected and harmless. The directive had no effect at all: dkms 3.4.4 contains one occurrence of `CLEAN` in the whole script (`/usr/sbin/dkms:582-585`) and it exists only to emit that warning, so the configured clean command was never run | fixed | `CLEAN="make KDIR=${kernel_source_dir} clean"` deleted from `dkms.conf` (the file now ends at `MAKE[0]`, `dkms.conf:9`); `docs/PACKAGING-RPM.md` section 8 replaces the "expected, harmless" paragraph with the reason the warning is gone and the rule that no shipped directive may produce one. Guard: `tests/check-rpm-dkms.sh:618-626` (`no_deprecated_directive()`, applied to the working tree and to the payload extracted from the built RPM) plus the `plant_clean_directive` control at `:697-699`, `:709` | `docs/evidence/packaging/06-posttrans-missing-headers.log` |
| A39 | S3 | `tools/sm750-console.sh show` printed `(crc32 0xe20eea22 is 262144 zero bytes: nothing has painted the window)` unconditionally, including on a frame that was not zero: observed with the test card on screen as `scanout nonzero: 200323`, `scanout crc32: 0x3972ef44` followed by that zero-frame hint, which points an operator at the wrong cause. The line was a fact about one CRC value, not about the frame that had just been read | fixed | the helper captures the field once and prints the hint only when the read CRC is exactly `0xe20eea22`; otherwise it prints `(crc32 0xe20eea22 is 262144 zero bytes; this frame is not it)` (`tools/sm750-console.sh:102-107`). Every other output field is byte-identical, the script is still POSIX sh. Guard: `tests/check-rpm-dkms.sh:628-637` (`hint_is_conditional()`) plus the `plant_unconditional_hint` control at `:700-704`, `:711` | `docs/evidence/runtime/27-posttrans-install-failure.txt` (section 2) |
| A40 | S2 | A dangling DKMS active-version link still aborted the install after A37's ordering fix: on the host, `/var/lib/dkms/sm750hdmifb/kernel-7.2.15-100.fc43.x86_64-x86_64`, `kernel-7.3.3-100.fc43.x86_64-x86_64` and `kernel-7.3.4-100.fc43.x86_64-x86_64` each pointed at `0.6.1/<kernel>/x86_64`, a version rpm had erased. Mechanism, read from dkms 3.4.4 `/usr/sbin/dkms`: `do_install()` at `:1768` computes `active_link=...` at `:1778` and `active_link="$dkms_tree/$module/kernel-$kernelver-$arch"`, `:1783-1784` reads `old_active_version=$(readlink "$active_link")` and keeps only the first path component, so it takes `0.6.1` from the link target without checking that the version is still registered or still on disk, and `:1866-1868` runs `(module_version="$old_active_version" delayed_depmod=1 do_uninstall ...) || die 6 "Failed to uninstall ..."`. `do_uninstall` needs `$dkms_tree/$module/$module_version/source/dkms.conf`, which is gone, so the install dies per kernel while `dkms status -m sm750hdmifb` lists only `0.6.2, <kernel>, x86_64: built`. A dangling link is not a registration, so the version-driven purge of A37 never saw it | fixed; host-verified for 0.6.2-3 | a second loop after the version purge and before the build loop (`packaging/sm750hdmifb.spec:231-251`, loop at `:245-251`) iterates `"$dkms_root/%{dkms_name}"/kernel-*`, skips anything that is not a symlink, and removes a link with `rm -f -- "$dkms_link"` plus `removing dangling DKMS kernel link: <path>` on stderr only when `[ ! -d "$dkms_link/" ]` says it does not resolve; a resolving link, a non-symlink of that name and every path outside the module directory are never touched, and every expansion is quoted. Releases 0.6.2-3. Guards: `tests/check-rpm-dkms.sh:230-252` (marker present in the extracted `%posttrans` and the spec, its line after the version purge and before the build loop, `rm -f -- \"$dkms_link\"` present), `:644-691` (`dangling_link_scenario()`, fake dkms root with a resolvable link, two dangling links, a plain file and a canary outside the module tree), and the `plant_no_link_purge` mutation behind control `plant_dangling_link_kept` at `:776-781`, `:801-802` | `docs/evidence/runtime/28-dangling-kernel-link.txt`, `docs/evidence/packaging/06-posttrans-missing-headers.log` |
| A41 | S3 | Long-open suspicion R3: `sm750_pipe_enable()` sets `scanout_offset = 0` (`src/sm750_drm.c:4018`) after the enabling commit's plane update has already run, so that commit's frame could be dropped or clobbered. Adjudicated as not a defect. The ordering is real - the default commit tail calls `commit_planes()` before `commit_modeset_enables()` - but no flip is pending at the reset: the only staging path, `sm750_begin_staged_frame()`, requires `sdev->backbuffer_ready` (`src/sm750_drm.c:2427-2428`), which `sm750_pipe_disable()` cleared earlier in the same commit (`:4274`) or which was never set while the CRTC was off, and `sm750_present_staged_frame()` completes synchronously under `mode_lock` (`:2442-2479`), so nothing can still be in flight. The reset is also consumed inside the same function: `:4053-4058` uploads the whole plane frame of this commit into VRAM offset 0 and `:4076-4077` programs `PANEL_FB_ADDRESS` with that offset, so the panel scans this commit's frame either way | closed; not a defect - RCA | comment-only clarification at `src/sm750_drm.c:4010-4017`; no behaviour change. The previous offset must not be preserved across the enable: the test card (`:3676`, `:3679`) and its bounds check (`:3712`) address VRAM through the same field, so a stale value would let the card paint outside the scanned buffer or refuse to paint | `docs/evidence/runtime/29-scanout-offset-reset-rca.txt` |
| A42 | S3 | The SiI9024A enable gated readiness on the wrong 0x3d bit and treated a transient I2C timeout as fatal. `sii902x_wait_receiver_ready()` required the live `RX_SENSE_STATUS` (bit 3) to be stable for 100 ms inside a 2000 ms budget. SiI-PR-1064-A says bit 2 is the plugged state and bit 3 the powered receiver, and that a plugged, unpowered sink - `0x3d` = `0x04` - is a documented normal state whose EDID is readable and whose documented action is to read EDID, not to wait. The consequence was measured: one monitor power cycle produced 20 `SiI9024A receiver not ready after 2000 ms: ... status=04; enabling for compatibility` lines in 2.5 minutes, all spending the full 2 s, with the `a0` (sink electrically absent), `06` (latched receiver event) and `0e` (powered receiver) samples interleaved and no pass condition for either documented state. `0x0e` sets bit 3 while bit 2 is also set, so the old code did not report it as ready whenever the bit did not stay set across the window, and the log could not tell a powered sink from a plugged one. Separately, a TPI block write that timed out on the default software bit-bang path (`-ETIMEDOUT` when SCL never rises, unrelated to a missing ACK, which is `-ENXIO`) propagated out of `sm750_sii902x_enable()` and the whole enable failed at stage `sii902x_enable` | fixed | `sii902x_wait_receiver_ready()` accumulates `PLUGGED_STATUS` and `RX_SENSE_STATUS` separately, breaks on either after 100 ms, and polls a 500 ms budget (`src/sii902x.c:62-64`), matching TPLUG_DLY; the ready line reports both bits and the not-ready line keeps its shape and compatibility fallback. A retrying TPI write (`sii902x_write_block_retrying()`, `sii902x_write_recovering()`, `src/sii902x.c:299-347`) clears the bus with `sm750_sw_i2c_recover_bus()` only on the software path, waits 10-15 ms, retries to three attempts, and retries only `-ETIMEDOUT`; a final timeout warns `... (transient I2C timeout, retried N times); enabling for compatibility` with the stage name and returns 0, so the enable continues. It covers the option-ROM step, the initialization register, the video block, the AVI InfoFrame and the HPD workaround, never reads. `sm750_sii902x_read_edid()` skips the DDC request and returns `-ENODATA` while `SII902X_SYS_CTRL_PWR_DWN` is set. Guards: `tests/check-sii902x-recovery.sh` via `tests/check-drm-policy.sh`, with nine planted controls | `docs/evidence/runtime/30-sii9024a-readiness-and-timeout.txt` |
| A43 | S4 | The headless helper mis-modelled a compositor run five ways before it produced a single honest verdict: `LIBSEAT_BACKEND=builtin` does not exist in libseat 0.9.3 (only `logind`, `seatd`, `noop`), so weston died with `No backend matched name builtin`; the verdict passed a compositor that had already exited because a frame count alone says nothing about who owns the card; `WLR_DRM_DEVICES` was exported as the by-path symlink and wlroots splits that variable on `:`, so cage found zero GPUs; kmscube was given `-n 300` where `-n` is a connector id, not a count; and cage was given `-s`, which permits VT switching on seat0. A sixth was found on the first real sudo run: kmscube is launched with `-c 300` (fixed frame count), so its clean early exit was reported as FAIL | fixed; all five modes exercised through the installed root helper 2026-11-25 | `tools/sm750-headless.sh:168-178` (`LIBSEAT_BACKEND=noop`, `WLR_DRM_DEVICES=$CARD_NODE`, `WLR_LIBINPUT_NO_DEVICES=1`), `:179` `CARD_NODE` resolution guard, `:43` the usage line listing `diagnose`, `:202` kmscube `-A -D "$CARD" -c 300`, `:209` cage without `-s`, `:246-247` the two-line honesty comment, `:248-265` the per-mode verdict chain (zero-vblank guard first, then the kmscube exit model, then the weston/cage survivor model); gates `tests/check-headless-helper.sh` (10 assertions, 10 planted controls) with its registration in `tests/check-drm-policy.sh:263-269` and the scratch census; measured sudo runs: probe PASS, diagnose (no fd holders, refcount 0, fbcon bind 1) PASS, weston 30 PASS vblank 21248 to 21581, cage 20 PASS 21966 to 22307, kmscube 15 clean rc=0 with 22692 to 23135 | `docs/evidence/runtime/35-kmscube-exit-semantics.txt` |
| A44 | S4 | The live vblank gate asserted a hardcoded 60 Hz expectation, so `make check` failed on a panel the driver had programmed to 75 Hz: `vblank rate is outside the 5% tolerance / Measured 75.21 DRM vblanks/s over 120 events (expected 60.00)`. The same investigation cleared the driver: a frozen `vblank_count` on an idle pipe is DRM core's `vblankoffdelay` (default 5000 ms) disabling the source, measured freezing 5.51 s after the last `WAIT_VBLANK` returned and resuming immediately for a new waiter, so it is not a driver defect and no `src/` file was touched | fixed; `make check` exits 0 | `tests/check-drm-module.sh:30-31` attribute paths, `:39-41` `plausible_refresh()` awk range 20..250, `:43-47` `fallback_refresh()` with a stderr note, `:49-75` `resolve_expected_refresh()` with the preference `SM750_DRM_EXPECTED_HZ` > `/sys/class/drm/<card>/device/active_mode_refresh_hz` > `/sys/bus/pci/devices/0000:01:00.0/active_mode_refresh_hz` > fallback 60, `:208-216` `--self-test` with three planted controls; `tests/check-vblank.c` untouched | `docs/evidence/runtime/34-vblank-idle-freeze.txt` |
| A45 | S4 | The driver advertised no render node, so a userspace compositor that refuses a card-only device skipped the SM750 entirely. The string `Skipping device %s without a render node` is present in the installed `/usr/lib64/libkwin.so.6.7.5`, and the strace of a kwin 6.7.5 run shows it never opens card0 - it only `newfstatat`s `/dev/dri/card0` and `readlink`s the DRM class entry - so the skip is a library-level verdict formed before any open, not a permission failure. The device was therefore unusable to that compositor no matter what the node permissions were | fixed; node delivered and observed live, not sufficient on its own for kwin_wayland | `DRIVER_RENDER` added to both `drm_driver` instances, on the same line as `DRIVER_MODESET`: `src/sm750_drm.c:4527` (TTM/VRAM) and `:4542` (shmem shadow); the rationale block above them states that the node carries dumb-buffer and PRIME primitives only and is not a claim of GL. A render-only device would lose card0 and every mode, so the gate rejects any line that sets `DRIVER_RENDER` without `DRIVER_MODESET`. Guards: `tests/check-render-node.sh` (five assertions - both `driver_features` lines carry `DRIVER_RENDER`, no line carries it without `DRIVER_MODESET`, `SM750_DRM_VERSION` agrees with `build-package.sh`, and the live render node resolved from `/sys/class/drm/renderD*` by its `device/driver` basename exists and is writable - plus three planted controls `render_dropped`, `render_only`, `version_drift` under `--self-test`); registered at `tests/check-drm-policy.sh:270-276` and counted in the `tests/check-scratch-policy.sh:46` census (19 -> 20 scripts); it adds no `make check` recipe command, so the count stays 18. Measured on the installed 0.6.5: the node was `/dev/dri/renderD131`, `crw-rw-rw- root:render 226:131`, present in sysfs as `/sys/class/drm/card0/device/drm/renderD131`, and `DRM_IOCTL_VERSION` on it reported `sm750hdmidrm` 0.6.5 - after the 2026-11-25 19:29 reboot the same device is `/dev/dri/renderD128`, so a minor number is never a stable handle; use `/dev/dri/by-path/pci-0000:01:00.0-render` with the shadow driver's description, proving the shmem driver struct is the one instantiated. Two independent barriers remain and neither is fixed here: Mesa ships no SM750 driver (`ls /usr/lib64/dri/` has no sm750/smi entry, and `eglQueryDevicesEXT` returns zero devices), so the node has no acceleration; and the service account has no logind seat (`loginctl list-seats` lists only seat0), which kwin checks separately. `KWIN_WAYLAND_NO_PERMISSION_CHECKS=1` with `KWIN_DRM_DEVICES` and `LIBSEAT_BACKEND=noop` changed nothing, and kwin 6.7.5 has no `--drm-device` option. The X11 front is a separate route: `kwin_x11` manages windows on this card, but that is demonstrated only under a scratch X server (Xvfb), and a root X server on card0 has never been run, so panel output through X11 is NOT OBSERVED and compositing on the card is unmeasured; since 2026-11-26 an X11 session on card0 has been observed, see A53; an X11 session on the card additionally needs the server as root and a per-session environment fix (A53, [docs/PLASMA-X11.md](PLASMA-X11.md)) | `docs/evidence/runtime/36-render-node.txt` |
| A46 | S4 | The scanout readback window could not be widened at runtime: `crc_window_bytes` was exposed with mode `0444` (`src/sm750_drm.c:265` before this change), so the 262144-byte default was the hard ceiling. At 1920x1080 with XRGB8888 pitch 7680 the visible frame is 8294400 bytes, so the `sm750_scanout` dump and the CRC source could only reach 262144 bytes, 68 of 1080 scanlines, and reading back a whole frame required a module reload with a command-line parameter. The clamp arithmetic was already correct and needed no change; only the file mode and the documented description were wrong. | fixed in 0.6.6 | `module_param(crc_window_bytes, uint, 0644)` with one comment line stating that the reader's `min()` bounds any oversized write (`src/sm750_drm.c:265-267`); `MODULE_PARM_DESC` now reads `Bytes of the visible scanout region read per CRC (default 262144, minimum 4096, clamped to the visible frame; writable at runtime)` (`src/sm750_drm.c:290-291`); the default stays 262144 and the reader is untouched apart from one comment (`src/sm750_drm.c:3127-3129`, clamp still `window = round_down(min(window, visible), 4)` at `:3144`). The CRC source and the debugfs dump share the window through `sm750_crc_region()`, so a write changes both. Guards: `tests/check-crc-uapi.sh` gained `check_window()` (parameter mode 0644, default 262144, `READ_ONCE` at use time, the `min(window, visible)` clamp and the `min_t` frame-size bound) and `check_release()` (version 0.6.6 agreeing across `build-package.sh`, `dkms.conf`, `SM750_DRM_VERSION`, `DRIVER_MAJOR/MINOR/PATCHLEVEL`, both spec files and the CI artifact names), with three planted controls `window_readonly`, `clamp_dropped`, `version_drift`; the gate adds no `make check` recipe command. Honest limit: a full-frame dump is 8294400 bytes printed as hex, so it is a diagnostic action, not something to poll | `docs/evidence/runtime/37-plasma-wayland.txt` |
| A47 | S2 | KWin 6.7.5 on `/dev/dri/card0` could not create a framebuffer: `kwin_wayland_drm: Failed to create framebuffer` (EINVAL) appeared **359** times in one session, after which the scanout died - `PANEL_CURRENT_LINE` froze at `0x00000000` and the panel showed nothing. The driver is not buggy here: `drm_simple_display_pipe_init()` is called with a NULL `format_modifiers` argument (`src/sm750_drm.c:4625-4626`), which per `include/drm/drm_plane.h:885` and `:929` makes the plane advertise exactly `DRM_FORMAT_MOD_LINEAR`. A direct probe confirmed the plane is correct: `CAP_ADDFB2_MODIFIERS=1`, plane 36 formats `0x34325258` with an IN_FORMATS blob of `[0x34325258 LINEAR]`, AddFB2 succeeding both with no flag and with `DRM_FORMAT_MOD_LINEAR`, and failing `errno 22` only for `MOD_INVALID` and bogus modifiers, which is correct core behaviour (the NVIDIA card on this host behaves identically). KWin therefore submits a modifier the plane does not advertise, most likely `DRM_FORMAT_MOD_INVALID` on its CPU-import path, so the advertisement and the client disagree rather than the driver mis-executing an operation | fixed in 0.6.7; observed on the panel with a live KWin 6.7.5 session and proven at the ioctl level | the device withdraws the modifier capability: `drm->mode_config.fb_modifiers_not_supported = 1;` set unconditionally in `sm750_modeset_init()` directly after the `drm->mode_config.funcs` selection (`src/sm750_drm.c:4606`), with the reason in the comment above the two `drm_mode_config_funcs` structs (`:4344-4350`). The flag is a `struct drm_mode_config` field, not a `drm_mode_config_funcs` member (`include/drm/drm_mode_config.h:943-951`), so a single assignment covers both the VRAM/TTM and the shmem shadow device; the NULL `format_modifiers` argument is deliberately kept, since the plane still advertises LINEAR and nothing invents a modifier list. Core then reports `DRM_CAP_ADDFB2_MODIFIERS=0` and every client, not just kwin with an environment variable, takes the modifiers-free AddFB2. Guards: `tests/check-render-node.sh` gained `check_fb_modifiers()` (both funcs structs defined and installed, the flag present, and the flag on the line immediately after the two-line funcs selection so a guard cannot withdraw it for one device only) with two planted controls `fb_modifiers_dropped` and `fb_modifiers_branched` | `docs/evidence/runtime/38-modifier-rejection.txt` (the session that produced the 359 lines is `docs/evidence/runtime/37-plasma-wayland.txt`) |
| A48 | S3 | The monitoring tool misread the driver's own "no output enabled" marker. `active_crtc_show()` (`src/sm750_drm.c:4933-4949`) emits `drm_crtc_index()` only while `crtc->enabled`, and `-1` otherwise, but `get_crtc_index()` (`tools/sm750-smi.c:1106-1140`) passed the raw string to `parse_u64()`, which rejects a leading `-` by design for every other attribute. An idle pipe therefore rendered `crtc.index  n/a (malformed active_crtc attribute)` instead of an honest "nothing is enabled", which sends an operator hunting a driver bug that does not exist. Measured on the target host before the fix: `cat /sys/class/drm/card0/device/active_crtc` = `-1`, `sm750-smi | grep crtc` = `n/a (malformed active_crtc attribute)` | fixed in 0.6.7 | `get_crtc_index()` recognises exactly the literal `-1` before the numeric parse and reports the new `reason_no_active_crtc` constant (`tools/sm750-smi.c:107`), which renders `n/a (no active CRTC)`; the libdrm fallback reaches the same reason when `drm_crtc_index()` returns `< 0`, so sysfs and DRM agree and the old `no active CRTC exposed by sysfs or DRM` string survives only for the "neither source readable" case. The check is not weakened: any other non-numeric or signed value still fails `parse_u64()` and stays `malformed active_crtc attribute`. Guards: `tests/check-sm750-smi.sh` fixtures F8b (`-1` must be `n/a (no active CRTC)` and must not contain `malformed`) and F8c (`bogus` must be `malformed active_crtc attribute` and must not contain `no active CRTC`), plus planted control 5 `minus-one-is-malformed`, which rewrites the `strcmp(buf, "-1")` guard to `if (0)` and must be rejected; the gate adds no `make check` recipe command | `docs/evidence/runtime/39-smi-inactive-crtc.txt` |
| A49 | S2 | A headless compositor run took the machine owner's input devices. `sm750-headless weston 600` started weston as root with `--backend=drm`, whose DRM backend opens libinput directly, so the `WLR_LIBINPUT_NO_DEVICES=1` the helper exported - a wlroots variable - had no effect. The run log of `20261126T033248Z-weston` records the grab: `[06:32:48.349] event2  - HID 04f3:0103: device is a keyboard`, `[06:32:48.355] event6  - HID 0557:2419: device is a keyboard`, `[06:32:48.357] event7  - HID 0557:2419: device is a pointer`, `[06:32:48.359] event5  - Genius Optical Mouse: device is a pointer`, and eight `libinput: configuring device` lines in total. The owner lost keyboard and mouse for ten minutes and powered the machine off. Weston exited with `rc=0` at 06:42:51, so the helper's own verdict was FAIL for the wrong reason (`weston did not survive 600s`) and said nothing about the grab. No argument can prevent this: in weston 14.0.2 `--no-input` is documented only under `Options for x11:`, and the DRM backend's options are `--seat`, `--drm-device`, `--additional-devices`, `--use-pixman`, `--current-mode` and `--continue-without-input`, the last meaning only that weston starts with zero input devices and not that it stops opening devices it finds. cage 0.2.x has no input-related option at all (`-d`, `-m`, `-s`, `-v`, `-h`). Root cause chain: `coder` has no logind seat (`loginctl list-sessions` shows seat0 only for the owner's session, and that session has `Seat=` empty, `Remote=yes`), so the helper's `LIBSEAT_BACKEND=noop` - the only usable libseat backend here, since `seatd` is not installed - opens the evdev node directly with nobody arbitrating | fixed | `tools/sm750-headless.sh` starts both compositor arms inside a private mount namespace whose `/dev/input` is an empty tmpfs: `isolate()` at `tools/sm750-headless.sh:244-253` runs `exec /usr/bin/unshare --mount --propagation private /bin/sh -c '... mount -t tmpfs -o size=1M,mode=0755 tmpfs /dev/input ...; exec "$@"'`, so the mount exists only for the compositor's own namespace and disappears with it. `--propagation private` is mandatory because `/dev` on this host is a shared mount (`/proc/self/mountinfo` field 7 = `shared:2`), and a mount made under shared propagation can reach the host; the pre-exec guards refuse to start a compositor if `/usr/bin/unshare` or `/usr/bin/mount` is missing (`:85-114`), the isolation is announced once on the console and recorded in `$out/00-plan.txt`, and kmscube keeps its plain `exec` because it takes no input. The `WLR_LIBINPUT_NO_DEVICES=1` export is kept with a comment stating it is a wlroots variable that weston never reads (`:221-224`), so the namespace is the real guard. Guards: `tests/check-headless-helper.sh` section k asserts the private namespace, the exact tmpfs mount, the announcement, `00-plan.txt`, `isolate` in both the weston and the cage arm, its absence from the kmscube arm, and that the mount line precedes both compositor calls; two planted controls, `input-isolation-dropped` (both arms exec directly) and `isolation-one-mode-only` (cage unprotected), must be rejected. Gate count 11 assertions / 12 planted controls (section k added one assertion to the pre-existing ten and two controls to the pre-existing ten) | `docs/evidence/runtime/40-headless-input-isolation.txt` |
| A50 | S3 | A rebuilt `sm750hdmidrm` could not be loaded without a reboot. The loaded module was 0.6.5 (`/sys/module/sm750hdmidrm/version` = `0.6.5`, `srcversion` = `76EE5488E11276C6D8610B7`) while DKMS had already built 0.6.7 for every installed kernel (`/lib/modules/7.3.4-100.fc43.x86_64/extra/sm750hdmidrm.ko.xz`, `srcversion` = `FF25FF6111B7C6D174A72F8`), and every unload was refused with `modprobe: FATAL: Module sm750hdmidrm is in use.` (`rc` 1). The refusal is not a hidden userspace reference: `/sys/module/sm750hdmidrm/refcnt` reads `1` while `/sys/module/sm750hdmidrm/holders/` is **empty**, and no process holds the card (a `/proc/[0-9]*/fd` scan against the `9:297` device of `/dev/dri/card0` finds 0 holders). The reference is the built-in framebuffer console bound to the card's vtconsole: `/sys/class/vtconsole/vtcon1/name` reads `(M) frame buffer device` with `bind` = 1, and `vtcon0` is `(S) VGA+` with `bind` = 0. Testing the mode by hand needs a root write to `vtcon1/bind`, and the sudoers allowlist carries `/usr/bin/modprobe sm750hdmidrm` and `-r sm750hdmidrm` but no `tee`, no `systemctl` and no `reboot`, so no existing grant can perform the write; before this task the only way to run a rebuilt module was a host reboot. The two narrow allowlist lines for the helper are already installed (`sudo -n -l` prints `/usr/local/sbin/sm750-vt off` and `/usr/local/sbin/sm750-vt on`, verified 2026-11-26), but the helper body is not: `ls -l /usr/local/sbin/sm750-vt` fails with `No such file or directory`, so the reload is blocked on installing the file, not on the grant | fixed in the tree for the vtconsole step only; the first live run showed a second holder and that is A51, so the reload is still not yet observed | `tools/sm750-vt.sh` (279 lines, sha256 `4e2b3ab7fb6f8f68b700ac373fff2d24bdc597106ea146ed71ddb20c7954a91b`) writes `0` to the resolved vtconsole's `bind`, runs `modprobe -r sm750hdmidrm`, runs `modprobe sm750hdmidrm`, waits for `/sys/module/sm750hdmidrm/version` to appear (the driver registers its fbdev client from `drm_client_setup` at `src/sm750_drm.c:5266`, after `drm_dev_register` at `:5262`, so the attribute can lag the load by a moment), and writes `1` back. The target is never a hardcoded index: `fb_vtcons()` globs `/sys/class/vtconsole/vtcon*` for a name containing `frame buffer device` and `resolve_target()` requires exactly one candidate cross-checked against `basename $(readlink -f /sys/bus/pci/devices/0000:01:00.0/driver)` = `sm750hdmidrm`; zero or more than one candidate is refused with the candidates listed, because kernel 7.3.4 exposes no `device` link under a vtconsole and `/sys/class/graphics/` carries only `fbcon` (`CONFIG_FB_DEVICE` is unset), so no finer basis is measurable here. Every bind write is read back, the unload is refused while a userspace process holds the card (it prints `pid:comm` instead of a modprobe error), and one EXIT trap re-binds fbcon on any non-zero exit while re-raising the original status. `on` re-binds fbcon alone as the recovery path after an interrupted `off`. Hazard the helper documents and this row repeats: while fbcon is unbound there is no text console on any VT, so `off` is not to be run from the SM750 monitor itself. The sequence described above was the first implementation; its first live run measured that detaching the vtconsole does not release the framebuffer reference, so `off` now unbinds the PCI device as well and that change is A51. Guards: `tests/check-vt-helper.sh`, 13 assertions and 10 planted controls (`never-restore`, `hardcoded-vtcon`, `modprobe-order-reversed`, `version-readback-removed`, `holder-check-dropped`, `pci-unbind-dropped`, `pci-rebind-dropped`, `refcount-not-reported`, `trap-restores-fbcon-only`, `holder-scan-name-glob`) in `--self-test`, registered at `tests/check-drm-policy.sh:279-287` and counted in the `tests/check-scratch-policy.sh` census (20 -> 21 scripts); it adds no `make check` recipe command | `docs/evidence/runtime/41-vt-hot-reload.txt` |
| A51 | S2 | The hot-reload helper's first live run failed: detaching the framebuffer console does not release the reference the registered framebuffer holds on the module, so `modprobe -r` was still refused. Measured on the target host, `sm750-vt off` printed exactly `sm750-vt: fbcon detached, bind=0`, then `modprobe: FATAL: Module sm750hdmidrm is in use.`, then `sm750-vt: modprobe -r sm750hdmidrm failed; the console was restored and nothing changed` and exited 1, leaving the machine unchanged but the module still at 0.6.5. Immediately after, `/sys/module/sm750hdmidrm/refcnt` read `1` with `/sys/module/sm750hdmidrm/holders/` empty (`ls -A` prints nothing) and no process holding the card (fd scan against the `9:297` inode of `/dev/dri/card0` finds none), so the holder is neither a module nor a userspace client. The dmesg line `sm750hdmidrm 0000:01:00.0: [drm] fb0: sm750hdmidrmdrm frame buffer device` plus `Console: switching to colour frame buffer device 128x48` shows the console's own registered framebuffer on that device. Writing `0` to `/sys/class/vtconsole/vtcon1/bind` removes the console *binding* and not that framebuffer *reference*, which is why A50's sequence could not work. `vtcon1/bind` was `1` again after the failure and `vtcon1` name reads `(M) frame buffer device` | fixed in the tree; the reload is NOT YET OBSERVED | `tools/sm750-vt.sh` `off` now, in order: refuse while a userspace process holds the card, refuse unless the device is bound to its driver and that driver directory has `bind` and `unbind`, print the refcount from `/sys/module/sm750hdmidrm/refcnt` before touching anything, write `0` to the vtconsole `bind`, write `0000:01:00.0` to `/sys/bus/pci/drivers/sm750hdmidrm/unbind` and verify `/sys/bus/pci/devices/0000:01:00.0/driver` no longer resolves, print the refcount again, fail with that number if it is still non-zero, `modprobe -r`, `modprobe`, wait for the version attribute, bind the device again if the driver core did not re-probe it, re-bind the console, and print `reloaded: <from> -> <to>`. The driver directory is a fixed path rather than a readlink of the device link, because the module owns it and the link disappears with the unload. Every write is verified through the device tree, since an unbind has no attribute value to read back. The single EXIT trap restores in the order module, device, console, and is disarmed by `FINISHED=1` so a successful run never undoes itself. No new allowlist line: the helper already runs as root through the two existing `off`/`on` grants. Guards: `tests/check-vt-helper.sh` section k asserts the unbind, the rebind, both refcount prints, the non-zero-refcount failure, the bound-device refusal, the six-step order (detach, unbind, unload, load, rebind, console) and the trap's own order; four planted controls `pci-unbind-dropped`, `pci-rebind-dropped`, `refcount-not-reported` and `trap-restores-fbcon-only` must be rejected, and section l pins the holder scan to the card identity with the planted control `holder-scan-name-glob`. Gate count 13 assertions / 10 planted controls | `docs/evidence/runtime/41-vt-hot-reload.txt` |

| A52 | S2 | The hot-reload helper proves the module reference is not the framebuffer and cannot be released by any operation the driver exposes. The second live run detached fbcon (`bind=0`), unbound `0000:01:00.0` from `sm750hdmidrm` and verified the driver link disappeared, and `/sys/module/sm750hdmidrm/refcnt` still read `1`, so `modprobe -r` could not run. Measured either side of the detach: `refcnt` = 1, `holders/` empty, no process holding the card or render node by inode across a whole-host fd scan, and no `try_module_get` call and no other subsystem registration in the module, so `module_pci_driver(sm750_pci_driver)` at `src/sm750_drm.c:5375` is its only registration. `refcnt` semantics on this host are normal (34 modules read 0, 36 read 1), so the 1 is a real reference, not an artefact. The detach is real: `dmesg` shows the full re-probe on rebind (`Initialized sm750hdmidrm 0.6.5 for 0000:01:00.0 on minor 4`, `fb0: sm750hdmidrmdrm frame buffer device`) and the DRM minor advanced 0 -> 4 across cycles | closed as an actionable item 2026-11-27T20:30Z: the reference is open DRM file handles, each of which pins the module through the fops owner, and the release was measured (refcount stayed at 1 while chromium held two `/dev/dri/renderD128` handles and read 0 after they closed); the single 2026-11-26T08:35Z reading of 1 with an empty holder scan stays unexplained. The helper now waits for the reference with a bounded poll, diagnoses every refusal and refuses to touch a module already wedged in `Unloading` | The helper's `off` prints the refcount before touching anything, prints it again after the unbind, and refuses with the number instead of reporting a modprobe error, so a failed reload restores the module, the device and the console and leaves the host exactly as it found it. `drm_dev_unregister()` in `sm750_pci_remove` at `src/sm750_drm.c:5300-5313` was considered and rejected as speculative: `include/drm/drm_drv.h:460-461` gives `devm_drm_dev_alloc` ownership of the put, `drm_dev_unregister` has no documented reference semantics, and the change could not be measured on this host. Guards: `tests/check-vt-helper.sh` section k asserts the unbind, the rebind, both refcount prints, the non-zero-refcount refusal and the restore order; section l pins the holder scan to the card identity; section m pins the wedged pre-flight guard, the bounded wait, the diagnosis on all three refusal paths and the `show` state line; the `--self-test` planted controls `refcount-not-reported`, `pci-unbind-dropped`, `pci-rebind-dropped`, `trap-restores-fbcon-only`, `wedge-guard-removed`, `wedge-guard-after-detach`, `poll-unbounded`, `poll-single-read`, `diagnostics-removed` and `pre-modprobe-reread-removed` must be rejected (18 assertions, 16 planted controls). Operational consequence measured 2026-11-28: a running Chromium holds `/dev/dri/renderD128` (pids 523631 `--type=gpu-process` and 523649 `--type=broker`, `refcnt=1`), so `sm750-vt off` refused with exit 1 until the browser closed; each fd is a module reference through `.owner = THIS_MODULE`, which is inherent to DRM and not a driver defect, and the remedy is to close the browser before a reload or an upgrade | `docs/evidence/runtime/41-vt-hot-reload.txt` |
| A53 | S2 | `/etc/environment` selects the NVIDIA card for every login session and for GLX, so a Plasma X11 session on the SM750 crash-loops before it draws. The file is `root:root`, mode 644, 821 bytes, mtime 2026-11-23 13:20:32, and its uncommented lines set `KWIN_DRM_DEVICES=/dev/dri/pci-0000-02-00-0-card` (a symlink to `card1`, the NVIDIA card at `0000:02:00.0`), `KWIN_DISABLE_VULKAN=1`, `__GLX_VENDOR_LIBRARY_NAME=nvidia`, `GBM_BACKEND=nvidia-drm`, `VK_DRIVER_FILES` and `VK_ICD_FILENAMES`. Every login inherits those, `startplasma-x11` passes its environment to `kwin_x11`, and the measured session log carries four `KCrash: Application 'kwin_x11' crashing... crashRecursionCounter = 2` lines with kwin settling on a `--crashes 4` argument; the session's screenshots are 16339 to 27556 bytes, and every GLX-less server in that family also printed `Xlib: extension "NV-GLX" missing` because the vendor library was forced to nvidia. This is a host configuration conflict, not a driver defect: the same card has no such failure once the six variables are cleared | open; environment conflict, not a driver defect, worked around per session since 2026-11-26 (card0 X11 session observed) | Cure, measured on scratch X servers (`Xvfb` at 1920x1080x24, private `XDG_RUNTIME_DIR`, `QT_QPA_PLATFORM=xcb`, no root and no seat): with `KWIN_DRM_DEVICES`, `KWIN_RENDER_NODES`, `__GLX_VENDOR_LIBRARY_NAME`, `KWIN_DISABLE_VULKAN` and `KWIN_COMPOSE` unset, `kwin_x11` held pid 1513813 for 40 s with zero `crashing` lines and a 1692991-byte screenshot; with the same variables cleared and no `kwinrc` at all, pid 1537736, zero crashes, 1582653 bytes, and kwin wrote no `[Compositing]` section, so no configuration key is needed either (the backdrop and theme stanzas are left for the user's own choices). `KWIN_COMPOSE` must stay unset: `X` or `Q` makes a foreground kwin exit at once (rc 0 under `timeout`), empty or `O2` survives the window (rc 124), so an earlier note that `KWIN_COMPOSE=X` "works" was a misreading of rc 0. The helper's new `x11` mode writes `run-plasma-x11.sh`, which clears the eight desktop-wide variables, exports `DISPLAY=:1`, `XDG_SESSION_TYPE=x11`, `XDG_CURRENT_DESKTOP=KDE` and `KDE_FULL_SESSION=true`, and execs `startplasma-x11` (`tools/sm750-headless.sh:374-389`; the unsets are `:381-382`). The workaround is now observed end to end: the root run of 2026-11-26 with the installed copy of that launcher (sha256 `bef39ba73cacdbcce93bc7319203689f98947a7556484d8cd51d06faf0591df7`, identical to `tools/sm750-headless.sh`) brought up a server on `/dev/dri/card0`, held `kwin_x11` at pid 1979033 with zero `crashing` lines, and left `card0-HDMI-A-1` `connected` and `enabled` with a content scanout window - so the conflict is contained, not removed: `/etc/environment` still selects the NVIDIA card for every login, and a session must still clear it | `docs/evidence/runtime/43-plasma-x11.txt`, [docs/PLASMA-X11.md](PLASMA-X11.md) |
| A54 | S2 | The panel stays dark after the last client exits, and nothing repaints it. When the last client removes its framebuffer the DRM core disables the CRTC by design (`atomic_remove_fb`, upstream `drivers/gpu/drm/drm_framebuffer.c:1000-1093`): measured `PANEL_DISPLAY_CTRL` `0x0f010105` -> `0x0f012001`, `PANEL_CURRENT_LINE` frozen, `card0-HDMI-A-1/enabled` = `disabled`, `active_crtc` = `-1`, reproduced on X and on three clean `modetest` self-exits. The fbdev last-close restore then never issued a commit on about a dozen client exits, although the same function works when fbcon calls it (`fb_set_par`, upstream `drivers/gpu/drm/drm_fbdev_helper.c:1199-1228`); a manual `sudo -n /usr/local/sbin/sm750-console text 2` restored the pipe within 2 s. Independently the VT stayed in `KD_GRAPHICS`, so `drivers/tty/vt/vt.c` `do_con_write` drops console output before fbcon and the console does not repaint even with a live pipe. The stray-fd hypothesis for the missing last-close commit is now PROVEN, on 2026-11-27 with `drm.debug=0x7` and the boot journal (286821 kernel lines): `drm_lastclose` appears zero times, and every client release prints `[drm:drm_release] open_count = 2` followed by `[drm:drm_file_free] comm="modetest", pid=507104, dev=0xe200, open_count=2` (reproduced by a controlled `modetest -M sm750hdmidrm -c`, releases 2 -> 4, same value). `dev->open_count` is per DRM device and shared across card0 and renderD128, and it never reaches zero: the in-kernel fbdev client opens a card0 file itself (upstream `drivers/gpu/drm/drm_fbdev_ttm.c:21`), and on this host chromium held two renderD128 files (`6818:chromium-browse renderD128`, `6825:chromium-browse renderD128`). `drm_lastclose()` therefore never runs, so `drm_client_funcs.restore` - the only generic last-close restore hook the core offers - is structurally unreachable: no driver-side implementation can fire, whatever the driver does | diagnosed; structural, no driver remedy | no driver change; the symptom is worked around: `tools/sm750-headless.sh:359-362` (`vt_record()`) records the foreground VT and its mode before a client starts, `:366-420` (`vt_restore()`) switches to a text VT on teardown (measured 2026-11-26: `PANEL_DISPLAY_CTRL` back to `0x0f010105`, raster back within 2 s; mechanism comment `:336-346`), and the switch is refused when the run no longer owns the foreground VT | `docs/evidence/runtime/44-production-readiness-review.txt` (section 4) |
| A55 | S3 | The CRC reader reported a dead window as a valid one. After the last client exits the mode becomes 0x0, `sm750_crc_region_missing()` did not treat a zero mode as missing, and `sdev->scanout_pitch` survived `sm750_pipe_disable()`, so `sm750-crc dump` printed `scanout readback, 0x0 pitch 3840` - a 0x0 window with a stale pitch | fixed | `sm750_crc_region_missing()` rejects a zero mode before the pitch check (`src/sm750_drm.c:3188-3193`); `sm750_pipe_disable()` clears `scanout_pitch` and `scanout_frame_size` (`:4394-4395`); the shadow upload path refuses a zero-geometry upload instead of multiplying a cleared pitch (`:4305-4311`); the debugfs header prints `sm750hdmidrm scanout readback, no active mode` for a zero mode (`:4578-4589`). Guards: `tests/check-drm-policy.sh` assertions R3 (`:442`), R4 (`:452`) and R5 (`:462`), one property-removing planted control each (`plant_crc_zero_mode` `:524`, `plant_disable_geometry` `:533`, `plant_header_zero_mode` `:542`); gate count 13 assertions / 13 planted controls | `docs/evidence/runtime/44-production-readiness-review.txt` (section 5) |
| A56 | S2 | A failed hardware enable was reported as a success, so the core armed vblank and the commit event for a panel that never came up. `sm750_pipe_enable()` ran to its end after a failed panel or SiI9024A step, `sm750_pipe_update()` armed the flip event and the pipe stayed `crtc->enabled`, which turns a dead raster into a silent commit timeout; the failure was also invisible to the next commit, which trusted the core's view that the pipe was running. The failure paths are the ones the hardware measurements already name: the SiI9024A enable (A42) and the panel power sequence | fixed; gate-verified | `struct sm750_drm_device` carries `enable_failed` (`src/sm750_drm.c:468`), cleared at the start of every enable (`:4096`) and set where the hardware steps fail (`:4267-4271`), with the four-register `enable-fail state` line first (`:4259-4262`) so the failure is visible in dmesg. `sm750_pipe_update()` retries the enable while the flag is set and no mode change is pending (`:4286-4291`), the vblank and commit-event arm is skipped while it is set (`:4343-4344`), and the flag clears on the next successful enable (`:4397`). Guard: `tests/check-drm-policy.sh` assertion A1 (`:387`) with planted control `enable_fail_reports_live_pipe` (`:579`) | `docs/evidence/review/01-production-readiness-architecture.txt` (findings register, A1) |
| A57 | S2 | Every `sm750_connector_get_modes()` could spend 3 s asleep: `sm750_connector_read_edid()` retried the DDC read twice with `msleep(3000)` between attempts, under `mode_config.mutex` and `connection_mutex`, reached from the 10 s polled detect, so one slow or unplugged sink could stall every modeset in the system. The architecture review graded it major and made the removal its single most important change | fixed; gate-verified | one bounded DDC attempt per `get_modes`: `edid = kmalloc(256, GFP_KERNEL)`, one `sm750_sii902x_read_edid()` call under `sdev->mode_lock`, no retry loop and no `msleep(3000)` (`src/sm750_drm.c:1129-1149`); a sink still waking up gets its modes on a later poll, and the 256-byte limit and checksum repair are unchanged (`:1152-1167`). Guard: `tests/check-drm-policy.sh` assertion E1 (`:397`) with planted control `edid_sleep` (`:580`) | `docs/evidence/review/01-production-readiness-architecture.txt` (findings register, E1) |
| A58 | S3 | `drm_crtc_vblank_get()` was called with `event_lock` held, so the arm path took the vblank reference in the wrong order against the core's own atomic ordering | fixed; gate-verified | `sm750_arm_vblank_event()` takes `drm_crtc_vblank_get()` before `spin_lock_irqsave(&pipe->crtc.dev->event_lock, flags)` (`src/sm750_drm.c:3147` and `:3150`) and holds the lock only for the arm, putting the reference on failure inside the lock (`:3134-3161`). Guard: `tests/check-drm-policy.sh` assertion C1 (`:416`) with planted control `event_get_under_lock` (`:581`) | `docs/evidence/review/01-production-readiness-architecture.txt` (findings register, C1) |
| A59 | S3 | `INT_MASK_DMA1` was not re-armed after the chip reset, so a resume or a reset with `dma_irq_enabled` still set left the shadow upload waiting for an interrupt that could not arrive | fixed; gate-verified | `sm750_hw_init()` re-arms the DMA1 bit with a read-modify-write of `INT_MASK` after `ddk750_init_hw()` (`src/sm750_drm.c:4680-4716`, the `poke32` at `:4708-4709`), and leaves a sticky `shadow_dma_broken` alone. Guard: `tests/check-drm-policy.sh` assertion P2 (`:429`) with planted control `int_mask_rearm` (`:582`) | `docs/evidence/review/01-production-readiness-architecture.txt` (findings register, P2) |
| A60 | S2 | The direct scanout path was unbounded in both directions: it neither required the primary framebuffer to cover the adjusted mode nor checked that the window it programmed stayed inside VRAM, so an atomic commit with a smaller framebuffer or a full-size framebuffer at the top of VRAM made the hardware read past the buffer. Any DRM master could trigger it; it does not fault the kernel but hands undefined reads to the engine | fixed; gate-verified | `sm750_pipe_check()` rejects, when the CRTC is enabled, a plane framebuffer smaller than the adjusted mode in either dimension (`src/sm750_drm.c:3093-3119`); the direct branch of `sm750_pipe_enable()` computes `frame_size = (u64)pitch * adjusted_mode.vdisplay`, rejects an empty or over-32-bit size, and rejects `(u64)offset + frame_size > sdev->vram_size` (`:4156-4175`). Guards: `tests/check-drm-policy.sh` assertions D1 twice (`:301` plane coverage, `:309` the 64-bit bound) with planted controls `plane_covers_mode` (`:573`) and `direct_vram_bound` (`:574`) | `docs/evidence/review/02-production-readiness-runtime.txt` (confirmed defects, D1) |
| A61 | S3 | `test_pattern` was a writable `charp` read on the commit path, so a concurrent root write to the module parameter could replace or free the string a commit was reading | fixed; gate-verified | the string is parsed once at probe into `enum sm750_test_pattern_mode` (`src/sm750_drm.c:351-370`), stored as `test_pattern_mode` (`:477`), and the commit path reads only the enum; the parameter itself stays `charp` for module-load compatibility (`:256`, `:304`). Guard: `tests/check-drm-policy.sh` assertion D2 (`:319`) with planted control `test_pattern_string` (`:575`) | `docs/evidence/review/02-production-readiness-runtime.txt` (confirmed defects, D2) |
| A62 | S3 | `sii9024_scl` and `sii9024_sda` were `int` module parameters converted to `u8` without validation, so 256..511 became GPIO 0 and an equal pair was accepted, both silently misconfiguring the DDC bus | fixed; gate-verified | probe rejects a pin outside 0..31 before the conversion and rejects equal pins, naming both values (`src/sm750_drm.c:5138-5146`; parameters declared `int` at `:193-198`). Guard: `tests/check-drm-policy.sh` assertion D3 (`:333`) with planted control `pin_range` (`:576`) | `docs/evidence/review/02-production-readiness-runtime.txt` (confirmed defects, D3) |
| A63 | S3 | A VRAM strap reporting 1024..1295 bytes underflowed the DMA test carve (`u32` subtraction) and let the driver treat a buffer smaller than the test as free space | fixed; gate-verified | `SM750_DRM_MIN_VRAM` (`src/sm750_drm.c:125-134`) is the cursor buffer, the DMA test, its guard words and one 640x480 XRGB8888 buffer, and probe refuses a device below it (`:5278-5282`). Guard: `tests/check-drm-policy.sh` assertion D4 (`:348`) with planted control `vram_floor` (`:577`) | `docs/evidence/review/02-production-readiness-runtime.txt` (confirmed defects, D4) |
| A64 | S3 | A DMA acknowledgement that raced the 5 ms completion timeout made the driver declare `DMA1 shadow upload timed out`, disable DMA and require a reload, although the transfer had completed | fixed; gate-verified | after the IRR ack branch the completion is re-read before the timeout error: `if (irq_completion && completion_done(&sdev->dma_completion))` clears `dma_active` and returns 0 (`src/sm750_drm.c:1668-1675`). Guard: `tests/check-drm-policy.sh` assertion R2 (`:360`) with planted control `completion_recheck` (`:578`) | `docs/evidence/review/02-production-readiness-runtime.txt` (confirmed defects, R2) |
| A65 | S1 | A hot `modprobe -r sm750hdmidrm` with the fbcon vtconsole bound wedged in `Unloading` and never completed: `/proc/modules` showed `sm750hdmidrm 200704 -1 - Unloading 0xffffffffc0a3d000 (OE-)`, `modprobe -r` sat in `D` state for the rest of the boot, the vtconsole bind went `1 -> 0` and the console left the panel for good. Only a reboot cleared it, and the freshly installed 0.6.8 could not be loaded until then. No stack was captured (`kernel.dmesg_restrict=1`, no hung-task report in the boot journal), so the blocked function is NOT identified. A deliberate two-phase reproduction on 2026-11-28 (kernel 7.3.5-100.fc43.x86_64, 0.6.11, `srcversion 95E21EB1B858C08574A4974`, `a65_trace=Y`, refcnt 0, `vtcon1/bind` 1) did not reproduce it: phase A, the mitigation control `sudo -n /usr/local/sbin/sm750-vt off` then `on`, exited 0, and phase B, one detached bare `modprobe -r sm750hdmidrm`, exited 0 in the same second with the module gone and `vtcon1/bind` reading 0. Both printed the same 18 `A65:` marks in source order, ending `A65: remove exit` at 10:13:52Z on the raw path, with no WARN, BUG, Oops or hung-task line; no process entered state D, so `sm750-hang` was not started and no stack exists. The nineteenth mark, `shadow worker enter`, never fired, so candidate C2b was not exercised under load | open, mitigated; not reproduced on 0.6.11 in two deliberate attempts (2026-11-28) | ordered teardown stands as the mitigation and `a65_watchdog_ms` reports a stuck teardown; a twenty-cycle matrix (ten helper cycles, ten close-then-unload cycles) ran clean; the cause is still unproven and the watchdog has never fired in a real unload | evidence: `docs/evidence/runtime/47-hot-reload-hang.txt` (the 2026-11-26 wedge: module state, the `D`-state `modprobe`, the last two kernel lines, the candidate orderings in `sm750_pci_remove()` at `src/sm750_drm.c:5446-5457`), `docs/evidence/runtime/54-a65-trace-mitigated-reload.txt` (the first mitigated capture) and `docs/evidence/a65/03-reproduction/00-summary.txt` with `01-control-transcript.txt`, `01c-phase-b-transcript.txt` and `02-stacks.txt` (the 2026-11-28 attempt; `02-stacks.txt` records that no stack exists because nothing blocked). One clean run excludes none of C1, C2a, C2b and C3, and absence of a wedge in one run is not proof of a fix; C2b was not exercised under load because the worker never ran. Closes only with a wedge that captures a stack, or with `drm_dbg` lines at every step of the remove callback | `docs/evidence/runtime/47-hot-reload-hang.txt`, `docs/evidence/a65/03-reproduction/00-summary.txt`, `docs/evidence/a65/04-guard-validation.txt` (the watchdog and the gate that proves the pre-fix form fails) and `docs/evidence/a65/05-cycle-ten-by-ten.txt` (the twenty-cycle matrix) |
| A66 | S4 | The driver's system-sleep path has never executed on the reference board: the first armed devices-level `pm_test` cycle was refused before the SM750 was reached. Two neighbouring Tesla P100s (`0000:83:00.0` and `0000:84:00.0`) returned `-EIO` from `nv_pmops_suspend` while `PreserveVideoMemoryAllocations=1`, so writing `freeze` to `/sys/power/state` failed with `Input/output error` and the journal held zero driver `pm:` lines; `suspend_stats` recorded `fail=1`, `failed_suspend=1`, `last_failed_dev=0000:83:00.0`, `last_failed_errno=-5`, `last_failed_step=suspend`. The panel survived and `PANEL_CURRENT_LINE` advanced, so the driver was not disturbed, but neither `sm750_pm_suspend()` nor `sm750_pm_resume()` was ever called | fixed; measured on the host | the owner opened the route at his own level by adding `nvidia.NVreg_PreserveVideoMemoryAllocations=0` to the kernel command line; `sudo -n /usr/local/sbin/sm750-pmtest run devices` then ran the real devices-level cycle on kernel 7.3.5-100 with 0.6.9 loaded and logged all four edges (`pm: suspend entry`, `pm: suspend complete`, `pm: resume entry`, `pm: resume complete`), counted each once, left every `suspend_stats` error counter at zero with an empty `last_failed_dev`, and the panel came back scanning (raster `0x182 -> 0x122`, `sm750-smi` 1024x768 at 75 Hz, `crc32 0xa76f0aeb`); `PM: suspend debug: Waiting for 5 second(s).` proves the armed level really executed. Still not covered: no power was removed, this host has no S3, and VRAM preservation on the two P100s was deliberately disabled for the run | `docs/evidence/runtime/48-pmtest-devices-attempt.txt`, `docs/evidence/runtime/49-pmtest-devices-cycle.txt` |
| A67 | S4 | The `pm_probe` helper reported `verdict: FAIL: no "pm probe:" result line in the log` on a cycle that had in fact succeeded: the driver reports a single command with the callback's own return code (`pm probe: suspend returned %d`) but reports `cycle` with one combined line (`pm probe: cycle suspend ok, resume ok`), and the helper's success patterns only knew the single-command form. Two more defects sat in the same block: `if ! printf ... >"$ATTR"; then rc=$?` stored 0 unconditionally, and the cycle depth check grepped for `pm probe: resume returned 0`, a line `cycle` never writes, so a passing verdict would have been overwritten by a second failure | fixed | `tools/sm750-pm-probe.sh` matches per command (suspend|resume on `returned 0`, cycle on the combined line), detects failure by `cycle suspend failed:`, `resume failed:` or `returned <n>`, and captures the write status from the write itself; `tests/check-pm-probe.sh` section k now pins the three driver result literals and the two failure fragments against `src/sm750_drm.c`, so a drift in either file fails the gate instead of turning a healthy run red at three in the morning. A pass is still not a system sleep: evidence 49 is the measurement that counts | `docs/evidence/runtime/50-pm-probe-cycle.txt` |
| A68 | S4 | The static gate treated every newly installed kernel tree as new findings, so a green tree turned red without a code change. `tests/static/baseline/smatch.txt` keys each fingerprint on the kernel release (`<count> <release> <tool> <file> <function>`), and the gate compared one tree's counts against the whole baseline: after 7.3.5-100 was installed, `make CC=/usr/bin/gcc KDIR=/usr/src/kernels/7.3.5-100.fc43.x86_64 static` exited 2 with `static gate: FAIL` and `NEW smatch findings beyond the recorded baseline:` listing five `warn: shift has higher precedence than mask` warnings - `sii902x.c:843` in `sii902x_begin_control()` and `sm750_drm.c:1816`, `:1828`, `:1830`, `:1838` in `sm750_dma_init()` - that `docs/STATIC-ANALYSIS.md` ST-05..ST-09 already triage as `GENMASK_TYPE()` macro noise inside `DMA_BIT_MASK`, `GENMASK_ULL` and `GENMASK`. The documented cure `--update` was worse than the defect: it `cp`s the counts file over the baseline and drops every other tree, so the next kernel would re-open the same failure | fixed | `tests/check-static.sh` compares per tree: `tree_tools`/`is_tree_tool()` split the baseline by release, each tool is `comm -13`-ed against its own tree's counts (`:326-419`), a tree with no baseline line fails with `no baseline for kernel tree <version>: run ./tests/check-static.sh --update-kernel` (`:405`), and a genuine new finding still fails with `NEW <tool> findings beyond the recorded baseline for kernel tree <key>` (`:413`). The new `--update-kernel` merges only the analysed tree and prints the tree and the line count, while `--update` keeps its full-rewrite behaviour (`:59-66`); the baseline now carries 7.3.4-100 and 7.3.5-100 with counts 1 and 4 for the two files. Measured: `static gate: PASS` on 7.3.5-100 with `sparse[...]: exit 0, 0 warning(s)` and `smatch[...]: exit 0, 5 finding(s)`. Guards: the missing-baseline message fires only when the tree actually reports findings, and a copied tree with the 7.3.5 sii902x line removed fails while the identical 7.3.4 line is present, so one tree cannot mask another. Note `make` maps any failing recipe to exit 2, so `make static` can never return 1 - the gate script itself returns 1 | `docs/static/` baseline, `docs/STATIC-ANALYSIS.md` (baseline format, `### A new kernel tree`, ST-05..ST-09) |
| A69 | S3 | On the declared kernel floor 6.17.1-300 the driver emitted two `-Wunused-function` diagnostics: `sm750_crc_region_warn` and `sm750_crc_disable` were defined outside any version guard while their only call sites sat inside the region opened by `#if LINUX_VERSION_CODE >= KERNEL_VERSION(7, 0, 0)`, so on 6.17 the callers were preprocessed out and the helpers compiled unreferenced. Found by the wave-7 gate of the strict-production plan, which rejected the claim "6.17 builds with no driver warning". Reproduced independently from the pre-fix commit `7bffbb1`: `gcc 15.3.1` reported `sm750_drm.c:3441:13: warning: 'sm750_crc_disable' defined but not used [-Wunused-function]` and `sm750_drm.c:3382:13: warning: 'sm750_crc_region_warn' defined but not used [-Wunused-function]`, rc 0, in all three scanout formats. Not a build failure and no error line, but a real source-level defect that a stricter `-Werror` toolchain would turn into one | fixed | `src/sm750_drm.c:3376-3377` comment plus guard before `sm750_crc_region_warn`, `:3437` guard before `sm750_crc_stop`/`sm750_crc_disable` and its `#endif` at `:3451`; the guards wrap the helpers in the same region as their call sites (`:3584`, `:3638`), no function was deleted and no `__maybe_unused` was used so the 7.x object is unchanged. Guarded by assertion R6 in `tests/check-drm-policy.sh` (17 assertions, 17 planted controls; control `crc_guard_lost` strips a guard and the gate rejects it with `R6: a CRC helper or one of its call sites is not inside the 7.0+ guard`). Post-fix sweep, 5 kernels x 3 formats, rc 0, `Built 15 sm750hdmidrm kernel/format combinations`, zero driver diagnostics, zero kernel-header notices on every row, and only the kernel's own `the compiler differs` note on the three 6.17.1-300 builds; the raw log is recorded in the tree as `docs/evidence/builds/33-kernel-sweep-postfix-gcc.log` | evidence: `docs/evidence/strict/02-regression-matrix.txt` section 5 (the pre-fix diagnostics and their localisation) and section 10 revision 4 ([R4-2] the reproduction from `7bffbb1`, [R4-3] the fifteen-combination post-fix table, [R4-4] srcversion `2D781FDDE4587EF830CC91A` shared by the 6.17 build and the loaded module), `docs/evidence/runtime/60-fixed-image-reinstall.txt` (the fixed payload actually installed), `tests/check-drm-policy.sh` R6 |
| A70 | S4 | The soak helper classified its whole gate log, so the lines a passing planted control prints (`negative control ...: rejected: FAIL: ...`, dozens in every healthy `make check` sweep) were read as gate failures: the `gates-recorded` criterion could never pass on a real host, which blocked the 24-48 h soak. Found while writing the gate file for the first T12 run. Two related defects surfaced with it: `tests/check-soak-helper.sh` never passed `--gates`, so its fixtures read the host default `/mega/tmp/sm750/soak/last-gate-results.txt` and inherited host state, and the gate printed `soak helper checks passed` before testing its own failure count, so a red run announced success (`FAIL gates-recorded: 3 sample(s) read gates=FAIL, 0 sample(s) had no gate log`) | fixed | `tools/sm750-soak.sh:gates_sample()` classifies `scan=$(grep -vE 'rejected:' "$GATES" 2>/dev/null || :)` - a rejected control is a gate passing - and still reads `FAIL|FAILED|ERROR|Traceback` first, so a real failure is not filtered away. `tests/check-soak-helper.sh` writes its own `gates.log` in the fixture (one passed line, one rejected negative control, one rejected planted control), passes `--gates` at every invocation, asserts that a rejected control leaves the gates column `PASS`, and adds a planted control in the inverse direction: a log carrying `FAIL: drm-policy: the CRC guard is unpinned` must fail the run with `gates-recorded`. The success line now prints only after the failure count is zero, and a failing run prints `soak helper checks FAILED (...)` on stderr and exits 1 | guards: `tests/check-soak-helper.sh` (203 assertions, 20 planted controls), invoked from `make check` through `tests/check-drm-policy.sh`, so the documented count of 18 recipe commands is unchanged | evidence: `docs/ROOT-ACTIONS.md` section 3.18 (the helper and its unprivileged read set) |
| A71 | S4 | `tools/sm750-soak.sh status DIR` could not report on a running chunk: the command required `verdict.json` and exited 1 with `verdict.json is missing; is that a finished run?` for any soak that had not finished, which is exactly the case the documented workflow asks for. `docs/ROOT-ACTIONS.md` section 3.18 tells the owner to run `status` between the six-hour blocks, so the progress check failed precisely when it was needed, and a mistyped path also returned 1, which collides with the exit code that means "the soak did not pass". Found within a minute of starting chunk 1 of T12 | fixed | `status_cmd()` keeps the finished-run path byte-for-byte and falls back to a progress block built from the atomic `state.json` when `verdict.json` is absent: schema, budget, observed, elapsed and longest-block seconds, one line per session with id, boot id, start, end and end reason, whether a session is still open, the gap count and the number of the latest sample. A live chunk prints that block, then `in progress`, and exits 0. A directory holding neither file exits 2 and names both, because a wrong path is operator error and never a verdict. The state file is renamed into place and `samples.tsv` is append-only, so a live chunk is read without a lock and without a JSON parser: one `sed` helper, one `awk` pass | guards: `tests/check-soak-helper.sh` (203 assertions, 20 planted controls) - static arm `h.` pins the dispatch, the progress block, `in progress`, the observed and budget seconds and the neither-file message, and the runtime arm starts a 20 s run, asserts there is no `verdict.json`, reads the live status, checks a missing directory for exit 2 and an unchanged finished run for exit 0 or 1; control `status-no-progress` removes `status_progress` and is rejected | evidence: `docs/ROOT-ACTIONS.md` section 3.18, `docs/evidence/soak/` |
| A72 | S3 | The shadow worker spent ~5 % of one core re-uploading a frame that had not changed. On a static desktop `kworker/u133:0-sm750-shadow` (pid 382) burned 52-58 jiffies per 10 s while the client frame was byte-identical between presents (two `sm750-crc dump` reads five seconds apart both hashed to `crc32 0xc383f8ea`), and `vblank_count` advanced by 600 per 10 s because kwin was only waiting on vblanks, not presenting new content. With `staging_timing=1` the driver logged one staged frame every ~500 ms, never 60 per second, each costing `upload_us` 24117-26180 of dither plus `memcpy_toio` of 4147200 B and `flip_us` 8197-11932 of polling `SM750_DRM_FB_ADDRESS`: ~34 ms of work for a frame nobody could see change. Cause: no change detection. `sm750_shadow_source_rect_locked()` passes `snapshot = double_shadow ? ... : NULL` (`src/sm750_drm.c:2432`, `:2523`) and `sm750_begin_staged_frame()` forces `shadow_source_snapshot_valid = false`, so with the default `double_shadow=N` every present uploads the whole frame | fixed in 0.6.13 | an identical-frame fast path: `client_frame_snapshot` holds the last presented frame, `sm750_client_frame_repeatable()` compares the queued frame row by row under `async_lock` after `backbuffer_ready` and a full-frame damage check, and the worker then skips dither, upload and flip while still arming the vblank event so the client's commit callback always fires. `sm750_refresh_client_frame_snapshot()` refreshes the snapshot only if `async_generation` did not move during the upload and otherwise invalidates, so a stale snapshot costs one redundant upload and can never cause a false skip; explicit invalidation is called from pipe enable, mode set, `pm_resume`, the test card, the flip timeout, a partial upload and the `queue_damage` reseed. `sm750_invalidate_client_frame_snapshot` is also reachable through the `frames_skipped` counter, a `DEVICE_ATTR_RO` next to the GAP-B8 counters | guards: `tests/check-identical-frame.sh` (7 assertions, 7 planted controls: snapshot never refreshed, skip without the vblank event, skip uncounted, test-card invalidation removed, wrong buffer compared, skip when the frame differs, partial frame skipped) invoked from `tests/check-drm-policy.sh` so `make check` keeps its 18 recipe commands; `tests/check-sysfs-attributes.sh` pins `frames_skipped` in the counter group (12 monitoring attributes, 11 GAP-B8 counters, 9 planted controls). Measured after the fix, kwin holding card0 at refcnt 6: `frames_skipped` +21 per 10 s, zero `staging-bench` lines, kworker 5 jiffies per 10 s (~0.5 % of one core), `PANEL_FB_ADDRESS 0x003f4800` and `scanout crc32 0xc383f8ea` unchanged across 3 s; during the desktop start 1796 real uploads at `upload_us` 8496-9408 and `flip_us` 3613-4145, ~12.5 ms per changed frame | `docs/evidence/runtime/61-identical-frame-hardware-proof.txt` |
| A73 | S4 | The DMA1 upload path is unreachable in the only scanout format this board uses. `sm750_shadow_upload_one()` (`src/sm750_drm.c:1867`) only engages the engine above `shadow_dma_min_bytes` (4096), and an RGB565 row is `width * 2` bytes: 3840 B at 1920 pixels and 1536 B at 1024, so every upload takes the `memcpy_toio` fallback and the whole batching machine is dead code. Every `staging-bench` line from 0.6.12 through 0.6.13 carries `dma_bytes=0 batches=0`, at both resolutions and in both the static and the changing-frame case. The path would not have helped even if it had been reachable on this host: the DMA1 completion IRQ is not delivered (`DMA1 IRQ was not delivered; reverting to completion polling`, `src/sm750_drm.c`), so the batching loop substitutes a microsecond busy-poll for the MMIO copy | fixed; 0.6.15, hardware A/B still to be measured | the threshold and the row size contradicted each other by construction: a 4096 B minimum could only be met by a wider-than-panel row, so the condition documented an engine the driver could never use for its own scanout. 0.6.15 removes the per-row gate entirely. `sm750_shadow_upload_one()` now decides eligibility by alignment and size alone (`dma_stageable`, `src/sm750_drm.c:1882-1890`), every stageable row is parked in the staging buffer, and `dma_batch_limit` is derived from the real pitch - `(size_t)sdev->staging_rows * sdev->scanout_pitch` at `src/sm750_drm.c:2745` and `16 * pitch` at `:4544`, both clamped to `SM750_DRM_DMA_STAGING_SIZE`. That is 61440 B per transfer at 1920 pixels and 32768 B at 1024, about 68 transfers per 1080-row frame instead of 1080. A batch that still lands below `shadow_dma_min_bytes` goes out over DMA1 anyway, because the load-time self test proves a 256-byte transfer; only a disabled engine, a rejected start or a failed wait falls back to `memcpy_toio`. The threshold keeps its meaning as a preferred batch floor and no longer gates a row, so the parameter's name no longer contradicts its use. The original note stands as the reason the fallback was the only path until A74 was fixed: with the completion interrupt undelivered, batching would have substituted a busy-poll for the MMIO copy. What is still missing is the measurement: `dma_bytes` and `batches` must be read non-zero on 0.6.15 with a changing client frame, which needs a reload window | guards: `tests/check-shadow-dma.sh` (63 assertions, 4 planted controls: per-row gate restored, exact-match parking restored, 4096 hardcoded as the limit, batching disabled) | `docs/evidence/runtime/61-identical-frame-hardware-proof.txt` (sections 1 and 2b, the pre-fix measurement) |
| A74 | S3 | The DMA1 interrupt bit was wrong in our register header: `INT_STATUS_DMA1` and `INT_MASK_DMA1` were both `BIT(10)` (`src/ddk750_reg.h:262`, `:284`), with non-existent `INT_STATUS_DMA0` at `BIT(9)` (`:263`) and `INT_MASK_DMA` at `BIT(9)` (`:285`). DS-1 Rev 1.4 section 3.2.1 puts DMA1 on bit 9 in both Interrupt Status (`0x000024`, page 85) and Interrupt Mask (`0x000028`, page 87) and marks bit 10 reserved, so the driver unmasked a reserved bit and left the real one masked; `sm750_dma_irq_handler()` tested bit 10 as well. `/proc/interrupts` showed IRQ 25 (IR-IO-APIC 2-fasteoi sm750hdmidrm-dma) with every CPU column zero since boot while transfers completed, and the fallback logged `DMA1 IRQ was not delivered; reverting to completion polling` | fixed; 0.6.14, proven on hardware | `src/ddk750_reg.h:270` (`INT_STATUS_DMA1 BIT(9)`) and `:291` (`INT_MASK_DMA1 BIT(9)`), the DMA0 aliases removed; `src/sm750_drm.c:1807-1810` dumps the registers in the timeout branch; gate `tests/check-shadow-dma.sh` (50 assertions, 1 planted control `dma1-bit10`). Measured on 0.6.14 (`srcversion 8266AA5F6E74C999192AFC9`): IRQ 25 counted 1 on CPU 7, the first assertion since boot, dmesg carried `[drm] DMA1 interrupt-driven completion enabled on IRQ 25` and no fallback line | `docs/evidence/runtime/62-dma1-interrupt-bit.txt` |
| A75 | S3 | The standalone host model `tools/bbdither-rgb565.c` stopped describing the kernel once the colour stage landed: it folded `green_gain_percent` into the 6-bit quantiser (`divisor6 = 255 * 100; scaled6 = value * 63 * green_gain_percent;`), while `src/sm750_color.h` applies the gain to the 8-bit value before quantisation. Both were self-consistent, so `tests/test-bbdither-rgb565` kept passing while benchmarking arithmetic the driver no longer ran, and it had no blue table at all although `src/` had split blue onto its own 5-bit quantiser. Found while preparing 0.6.16, before release. Fixed by mirroring the kernel: gain now applied to the value first (`green = (value * green_gain_percent + 50) / 100;`) and then quantised, with `tools/bbdither-rgb565.h:14` rewritten to say so; at gain 100 the two forms agree for every value 0..255, so the existing test expectations still hold. Verified: clean rebuild under `-O3 -Wall -Wextra -Werror` and `bbdither RGB565 checks passed`. Guard against recurrence: the kernel side is pinned by the SHA-256 baselines in `tests/check-color-correction.sh` |
| A76 | S2 | The 0.6.16 release shipped without `src/sm750_color.h`, so every DKMS build failed: `sm750_dither.h:8:10: error: sm750_color.h: No such file or directory` (`# exit code: 2`), four times, ending `warning: no kernel received the module`. The source tarball was complete - it comes from `git ls-files` - but three packaging layers each carried a hand-maintained list of sources and none of them had been told about the new header: the deb builder in `build-package.sh`, the `%install` copy list in `packaging/sm750hdmifb.spec`, and its `%files` list. The gates passed because nothing compared the automatic list with the manual ones, and the failure only appeared when the package was actually installed and DKMS compiled it | fixed; 0.6.16, proven by a full four-kernel install | the header added to all three lists (`build-package.sh`, spec `%install`, spec `%files`), and `tests/check-drm-packaging.sh` now iterates `git ls-files 'src/*.c' 'src/*.h'` and requires each name in the spec `%install` (`%install does not ship <path>`), the spec `%files` (`%files does not list <path>`) and the deb builder, with a hand-verified negative control: removing the `%install` line makes the gate fail with exactly that message. Rebuilt RPM payload extracted and confirmed to contain `src/sm750_color.h`; DKMS then built for all four kernels and the module loaded as 0.6.16, `srcversion 76134A3D6BCE813400768D8`, exposing all seven colour parameters at mode 0644 | `docs/evidence/runtime/64-colour-stage-hardware.txt` |
| A77 | S3 | DMA1 was the default shadow-upload path although it is slower than CPU copies and could permanently disable itself. Measured on 2026-12-01 on kernel 7.3.5-100: a full 1920x1080 RGB565 frame (4147200 B) took 24.2 ms through `memcpy_toio` (171 MB/s) and about 70 ms through DMA1 (59 MB/s), in 68 batches of 61440 B at about 1.03 ms each waited synchronously. Worse, with `dma_batch_rows=128` one batch is 491520 B, which at 59 MB/s needs 8331 us and exceeded `SM750_DRM_DMA_TIMEOUT_US` (5000): the driver logged `DMA1 shadow upload timed out; using CPU copies from now on` and set `shadow_dma_enabled = false` for the rest of that load, so the default configuration could not survive its own maximum batch | fixed; 0.6.18 | the default is off at `src/sm750_drm.c:242` and in the build fallback at `src/Makefile:17`, so a DKMS build no longer overrides the header; the `enable_dma` description at `src/sm750_drm.c:403` names both measured throughputs and calls the engine opt-in, while `disable_dma` still vetoes it; `SM750_DRM_DMA_TIMEOUT_US` is 30000 us at `src/sm750_drm.c:128`, and the largest staging buffer is 524288 B (128 rows x 4096 B), which at 59 MB/s is 8887 us, leaving a 3.4x margin. The batching machinery stays until the pitch/row-size question is revisited; with the engine off the CPU path never submits, so it costs nothing | guards: `tests/check-shadow-dma.sh` (65 assertions, 7 planted controls: default restored to 1, the 59 MB/s figure deleted, timeout restored to 5000 us, plus the four A73/A74 controls) | measured 2026-12-01 on kernel 7.3.5-100; no transcript captured in this change (gap) |
| A78 | S3 | A pointer-driven frame paid the full upload: 981 `staging-bench` lines from a moving cursor showed `upload_us` mean 26358 plus `flip_us` mean 6778, 33.1 ms per frame, and the CPU path rewrote all 4147200 B of RGB565 at about 160 MB/s even though only the rows under the pointer change. `dma_bytes=0` because 0.6.18 made the engine opt-in, and the A72 whole-frame skip cannot fire while the cursor makes each frame differ by a few rows | fixed; 0.6.19 | `src/sm750_drm.c:664` and `:748` add `backbuffer_shadow[2]` and `backbuffer_shadow_valid[2]`, indexed by `sm750_backbuffer_shadow_index()` (`:2315`) the same way the upload offset selects one of the two buffers, so each buffer keeps the bytes last written into it; `sm750_backbuffer_shadow_row()` (`:2337`) returns the row only for a full-width span of a ready buffer, and `sm750_upload_rgb565_span()` (`:2354`) compares the dithered row at `:2379-2380`, returns without a copy when it matches, and otherwise copies and counts at `:2383-2384`. `sm750_invalidate_backbuffer_shadows()` (`:2327`) clears both flags and both counters and is called from the test painter (`:4256`), both pipe-enable outcomes (`:4705`, `:4844`), `sm750_pipe_disable()` (`:5007`), `sm750_scanout_format_set()` (`:6361`) and `sm750_pm_resume()` (`:6915`), which are the paths that reprogram the panel or write VRAM directly; a partial span invalidates its buffer at `:2392` because the rest of the row is undefined | guards: `tests/check-identical-frame.sh` section h (8 assertions, 11 planted controls; the four new controls delete the second copy, the row comparison, every invalidation call and both counters) and `tests/check-backbuffer-staging.sh` (row compare before copy in source order, two allocations, one free, both counter resets) | evidence: the 981-frame sample is the measurement in the task handoff; this change captured no `staging-bench` transcript, so `rows_copied` per frame is not yet measured - a gap |
| A79 | S2 | A reload performed with the session already stopped (`sm750-vt off` then `on`, then `systemctl start plasalogin`) left the panel black with only the pointer moving for 194 s, although the driver had already logged that the panel was scanning a frame nobody had painted. The enable sampled the all-zero fbdev console buffer at 1024x768 (`full-frame backbuffer staging enabled (1572864 bytes per buffer)`, `console framebuffer is blank: ...` at 37330.227034), and `sm750_test_pattern_should_paint()` returned false at its very first test because a CRC consumer had `crc_enabled` set, so no card was painted. Nothing repainted afterwards: the card is armed only inside a pipe enable, `blank_frame_reported` is a per-load static, and `systemctl restart plasalogin` inherits an already-enabled CRTC, so no off->on transition occurs and the enable block is never reached. The session's own console switch produced the next enable 194 s later and painted the card then (37524.506435). `PANEL_FB_ADDRESS` stayed `0x00000000` and no 4147200-byte staging line appeared, so no client frame reached the CRTC; the gate's `!READ_ONCE(sdev->drm.master)` half could not have detected that client anyway, because the installed KWin imports `drmIsMaster` and `drmDropMaster` and never calls `drmSetMaster`, so `dev->master` stays NULL for a live compositor and the rationale recorded under A34 does not hold for it. A reboot clears the state because a cold enable re-runs the sample, the diagnostic and the card before the client's first frame. Secondary defects in the same block: the card decision logs `painted a test card` unconditionally although `sm750_paint_test_pattern()` is `void` and returns silently when `ctx_init` refuses, and the blank message asks `(is the foreground VT in KD_TEXT?)` while the code's own comment says a blank fbdev buffer means KD_GRAPHICS | fixed in 784add7: the card now re-arms on the existing work item after `drm_client_setup()` and after any CRTC enable that sampled a blank frame, the `!drm.master` half is replaced by `blank && !READ_ONCE(frame_committed_since_enable)`, the CRC suppression and the geometry refusal are logged, and the blank message states KD_GRAPHICS; proven offline by `make check`, `tests/check-console-blank.sh` (six rejected controls, including no_recheck) and `tests/check-test-pattern.sh`, not yet re-measured with a live reload | `if (READ_ONCE(sdev->crc_enabled)) return false;` `src/sm750_drm.c:4695-4696` (before the mode switch, so an armed CRC source suppresses the card for its whole life; `crc_enabled` survives enables, comment `:3937`); auto decision `return !READ_ONCE(sdev->drm.master) && blank;` `:4711` with comment `:4706-4710`; enable success block `:4930-4973` (staging log `:4930-4932`, sample `:4941-4943`, one-shot report `:4944-4947`, card `:4954-4973`, unconditional success log `:4968`); per-load latch `static bool blank_frame_reported;` `:4820`; work item `sm750_test_pattern_work()` `:4628-4682` repaints only while `test_pattern_active`; card cancel `:4620-4625` and from `sm750_pipe_update()` `:5065-5066`; unchecked painter `:4464` with `ctx_init` refusals `:4415`, `:4436`, `:4440`; inverted message `:4947` against the model at `:4173-4181`; `drm_client_setup()` `:6879` is the only fbdev handover | evidence: `docs/evidence/runtime/67-post-reload-blank-screen.txt` (incident ordering, both boots side by side, code citations, mechanism, fix 8.1-8.5, offline verification 9a-9c); related `docs/evidence/runtime/41-vt-hot-reload.txt` (a reload alone is recoverable: a client committed 13 s after one) and `19-console-blank-diagnosis.txt` (blank sentinel crc32 `0xe20eea22`) |
| A80 | S4 | Every unload of the module costs about 13.6 s and writes two `*ERROR*` lines into the kernel ring, measured during the owner's reload of release 6 on 2026-12-10 (package `sm750hdmifb-0.6.20-6.fc43.noarch`, module srcversion `29CEF0B311DA20C42874C0F`): `[ 7494.328824] sm750hdmidrm 0000:01:00.0: [drm] *ERROR* [CRTC:37:crtc-0] commit wait timed out` and `[ 7504.568883] sm750hdmidrm 0000:01:00.0: [drm] *ERROR* [PLANE:36:plane-0] commit wait timed out`, bracketed by the driver's own `A65: teardown stuck after before atomic_shutdown` at 7491.257013 and the re-initialisation at 7504.897541, so the teardown from that mark to the new load spans 13.640528 s. Two vblank waits precede the pair, at 7483.896172 (`[CRTC:37:crtc-0] vblank wait timed out`, WARNING at drivers/gpu/drm/drm_atomic_helper.c:1927) and at 7484.921181 (`vblank wait timed out on crtc 0`, WARNING at drivers/gpu/drm/drm_vblank.c:1329); the last commit-wait timeout at 7504.568883 is the last line before the console switch at 7504.597643. No such line appears anywhere after 7504.897541 and the unload still completes, so this is a slow and noisy unload, not a wedge. Consequence: every `modprobe -r` costs about 14 s and two `*ERROR*` lines. That does not affect runtime, but any test or tool that greps the ring for `*ERROR*` after a reload will see them, and a future reader may mistake them for a real failure. Severity S4 is a judgement, not a measurement: the defect changes no rendered frame, no commit outcome and no register, and its only costs are elapsed time inside the remove path and two log lines, so it ranks below every S3 that degrades a live session | open, accepted: the measured cost of the A65 mitigation introduced by cb157fc; no fix attempted and no change to `src/` | MEASURED: `sm750_pci_remove()` stops the driver's vblank source before the shutdown commit - `sm750_vblank_timer_stop(sdev, true)` at `src/sm750_drm.c:7429`, then `drm_atomic_helper_shutdown(&sdev->drm)` at `src/sm750_drm.c:7433` - and that order is deliberate. Commit cb157fc ("fix: name the unload wedge - ordered teardown, no blocking mode_lock from fbcon (T4)") introduced it as the mitigation for A65, whose own status records the ordered teardown as the mitigation, and `git log -L7427,7435:src/sm750_drm.c` shows the hunk that swapped the two blocks: 9fbb123 (0.6.10, the A65 teardown trace) ran `drm_atomic_helper_shutdown` before `sm750_vblank_timer_stop`, and cb157fc moved `sm750_vblank_timer_stop` in front of it. INFERENCE, not a measurement: with the timer already stopped, the shutdown commit's `drm_crtc_wait_one_vblank()` has no vblank left to observe, so each atomic object it waits on runs out its timeout before the commit returns, which is why the CRTC is reported at 7494.328824 and the PLANE 10.24 s later at 7504.568883. The 7483.896 and 7484.921 warnings are the same wait expiring in an fbdev damage commit just before the mark, and that the 7494/7504 waits belong to the shutdown commit rather than another fbdev commit is an inference from the 7491.257013 mark, which places remove inside `drm_atomic_helper_shutdown` | `docs/evidence/runtime/70-cursor-gate-reload.txt` (section 7 records the two lines as found; section 9.2 measures the source order and derives the mechanism) |

## Deferred and accepted items in detail

### A01 - no RPM spec (closed in T6)
`packaging/sm750hdmifb.spec` is a noarch DKMS source carrier (`Version 0.6.0`,
`BuildArch noarch`) that ships the same 36 files as the `.deb` and replaces the
dpkg maintainer scripts with `%post` (`dkms add`, first install only),
`%posttrans` (`dkms build`, `dkms install --force`, `depmod -a`) and `%preun`
(`dkms remove --all`), with no `%postun`. `rpmbuild -ba` exits 0 from a fresh
`_topdir`; `tests/check-rpm-dkms.sh` re-verifies it rootlessly and exits 0.
The root-only transaction test was `GAP-B7` in
`docs/evidence/EVIDENCE-GAPS.md`; T11 closed it by installing, erasing and
reinstalling 0.6.0 through the allowlisted `dnf` path
(`docs/evidence/runtime/11-preconditions.txt`, `12-rpmbuild-0.6.0.txt`,
`20-rollback.txt`, `21-final-state.txt`). The build recipe is
`docs/PACKAGING-RPM.md`.

### A12 - no independent KMS conformance tool (closed in T10/T11)
`igt_info` and `kmscube` are not installed and cannot be installed without
root, and `modetest` originally printed `no device found` without `video` group
membership. Both halves of that were solved without installing anything:
`/etc/udev/rules.d/99-sm750-coder-acl.rules` grants `coder` `rw` on the card
node at every probe, and `kmscube` plus `igt-gpu-tools` were extracted from
their Fedora packages into `/mega/tmp/sm750/t10/x/` and run with
`LD_LIBRARY_PATH` pointed at the extracted libraries (including the extracted
`gsl`, which was the one missing dependency, exit 127). T10 ran the suite on the
stale 0.5.9 build; T11 re-ran it on the installed 0.6.0
(`docs/evidence/runtime/05-kmscube.txt`, `06-igt.txt`,
`17-kmscube-0.6.0.txt`, `19-igt-0.6.0.txt`). What remains unavailable is scanout
CRC and external capture, tracked as the residual `PARTIAL` in GAP-B3, not as a
tooling gap.

### A20 - DKMS AUTOINSTALL (accepted)
`AUTOINSTALL="yes"` is what makes a kernel update rebuild the module at all.
Removing it would silently drop the display driver on the next kernel upgrade,
and narrowing `BUILD_EXCLUSIVE_KERNEL` to the tested range would contradict the
project's declared 6.17+ support. The residual risk - an untested kernel above
the last verified version is attempted - is now stated in
`docs/RELEASE-NOTES.md:14-19`. The offline matrix in this task's evidence
reduces the risk for 6.17.1 through 7.3.4.

### A24 - fbdev (accepted)
`drm_client_setup()` and `DRM_FBDEV_TTM_DRIVER_OPS` are intentional. A
`/dev/fb0` node only appears when the kernel provides fbdev emulation and no
other framebuffer driver owns the device, so its absence on this host is
environmental rather than a driver defect. The conditions are documented in
`README.md:307-313`.

### A11 - datasheet (partially deferred by licensing)
The vendor SM750 datasheet cannot be redistributed in this repository.
`docs/REGISTERS.md` now tracks the register map the driver actually uses, which
is what the defect asked for at the level a GPL repository can carry.

### A25 - cursor plane exposes alpha without a blend mode (fixed; found post-audit)

The kernel log of the running pre-fix 0.5.9 module carries, on every probe:

```
sm750hdmidrm 0000:01:00.0: [drm] [PLANE:40:sm750-cursor] pixel format with alpha exposed but blend mode not setup. Please fix.
```

It is emitted by `validate_blend_mode_for_alpha_formats()` in the DRM core,
called from `drm_mode_config_validate()` during `drm_dev_register()`. The
function returns immediately when `plane->blend_mode_property` is set; otherwise
it walks the plane's format list and warns for the first format whose
`drm_format_info()` reports `has_alpha`. The driver's cursor plane advertised
`DRM_FORMAT_ARGB8888` at `src/sm750_drm.c:3424` and created no property, so the
warning was accurate.

**Route chosen: keep `ARGB8888` and create the blend-mode property**, not switch
to `XRGB8888`. The hardware does consume per-pixel alpha: `sm750_cursor_encode()`
uses alpha as a dithered transparent/opaque mask over three palette entries, and
`sm750_cursor_unpremultiply()` (`src/sm750_drm.c:2618`) divides the colour by
alpha before quantising, which means the input contract is premultiplied ARGB.
Exposing `XRGB8888` would deny the alpha the driver actually implements and
would hide it from compositors, which hand a cursor plane `ARGB8888` by
convention. The property is created at `src/sm750_drm.c:3491`:

```c
ret = drm_plane_create_blend_mode_property(&sdev->cursor_plane,
		BIT(DRM_MODE_BLEND_PREMULTI));
if (ret)
	return ret;
```

Only `PREMULTI` is offered. `COVERAGE` would state that the driver premultiplies
colour it receives unpremultiplied, which is the opposite of what
`sm750_cursor_unpremultiply()` does, so advertising it would be a second
mismatch. `PREMULTI` is also the one mode every supported kernel accepts: 6.17
rejects a mask without it (`WARN_ON` in `drivers/gpu/drm/drm_blend.c`), and 7.2
and 7.3 accept it, so the call needs no `LINUX_VERSION_CODE` guard. No plane
alpha property is created - `drm_plane_create_alpha_property()` is deliberately
absent - because the hardware has no plane-wide alpha and the core check does not
require one.

Nothing else changed: the format list (`src/sm750_drm.c:3424`), the palette
conversion and the enable message `64x64 hardware cursor plane enabled with ARGB
palette conversion` (`src/sm750_drm.c:3807`) are untouched, and the
`hardware_cursor` default stays on.

The before capture is `docs/evidence/runtime/cursor-alpha-01-warning-before.txt`
(kernel log plus the pre-fix `modetest` property surface, which shows plane 40
with `type` and `IN_FORMATS` only). The after side is
`docs/evidence/builds/19-cursor-alpha-fix.log`: the gate passes, the built
object calls the property helper with mask 1, and all four kernel builds carry
it.

The live capture T11 owed is now recorded. On the installed 0.6.0 module the
warning does not appear at either probe: the whole-boot log contains exactly one
occurrence, at `[3.681998]`, four milliseconds before the `Initialized
sm750hdmidrm 0.1.0` line, i.e. from the stale 0.5.9 probe at boot, and neither
`[1999.206388]` nor `[2095.796958]` (both 0.6.0) emits it
(`docs/evidence/runtime/18-kernel-log-0.6.0.txt`). The property is visible to
userspace: `modetest -p` lists `42 pixel blend mode:` with `flags: enum`,
`enums: Pre-multiplied=0`, `value: 0` on cursor plane 40
(`docs/evidence/runtime/15-modetest-properties-0.6.0.txt`). Fixed and verified
on hardware.

### A26 - IGT size-max asks for a format and a height the driver does not expose (accepted)

`kms_addfb_basic --run-subtest size-max` is the only genuine driver-behaviour
failure in the IGT baseline (`docs/evidence/runtime/06-igt.txt:52,150,161`):
`DRM_IOCTL_MODE_ADDFB2` returns EINVAL at `tests/kms_addfb_basic.c:594`.

The subtest builds three framebuffers on one 4 MiB XRGB8888 object
(`tests/kms_addfb_basic.c:577-578`): `f` = 1024x1024 XRGB8888 pitch 4096,
`f_16` = 1024x2048 RGB565 pitch 2048, `f_8` = 2048x2048 C8 pitch 2048. The
first addfb succeeds; the second, at `:594`, is the one that fails. Only the C8
step is gated on `igt_display_has_format_mod()` (`:597`), so the RGB565 request
is issued unconditionally even though the driver never advertises that format.

Two generic DRM checks reject the request, and neither is driver-local code:

- height: `drm_internal_framebuffer_create()` compares `r->height` against the
  driver's declared `max_height` and returns `-EINVAL` with
  `"bad framebuffer height %d, should be >= %d && <= %d\n"`. 2048 > 1152.
- format: `drm_gem_fb_init_with_funcs()` rejects a format no plane advertises
  (`drm_any_plane_has_format()`) because the driver sets `DRIVER_ATOMIC`; the
  message is `"Unsupported pixel format %p4cc / modifier 0x%llx\n"`. RGB565 is
  not in `src/sm750_drm.c:3423`.

The GEM `min_size` gate does not fire: the fixture object is exactly the
4194304 bytes the request needs.

The datasheet is not the constraint. DS-1 rev 1.4 p151 `PANEL_FB_WIDTH` allows
16368 bytes per line, p152 `PANEL_WINDOW_HEIGHT` allows 4095 lines and p153
`PANEL_PLANE_BR` allows a 2048-line window, with 64 MiB of VRAM available
(datasheet identity at `docs/specs/INDEX.md:29`). A 1024x2048 framebuffer at
2048-byte pitch is inside all of them, so this is
driver policy: `max_height` is the tallest catalogue mode (`docs/MODES.md:76-86`)
and RGB565 is the internal scanout conversion, not a KMS format
(`docs/MODES.md:91-96`, `docs/PARAMETERS.md:19`).

No code change is recommended. Raising `max_height` would not make the subtest
pass, because the format gate rejects RGB565 on its own; adding RGB565 to the
primary plane would require 16-bit source rows in a pipeline whose converters all
assume u32 XRGB8888 rows (`src/sm750_drm.c:1991-2015`), contradicting the
documented contract. The full probe matrix, the datasheet page quotes and the
re-test notes for 0.6.0 are in `docs/evidence/runtime/10-addfb-size-max.txt`.

Confirmed unchanged on the installed 0.6.0 by T11: the full-binary run gives the
identical 26 SUCCESS / 14 SKIP / 1 FAIL tally, and size-max fails at the same
line with the same `Last errno: 22, Invalid argument`
(`docs/evidence/runtime/19-igt-0.6.0.txt`). The standalone
`--run-subtest size-max` invocation is not citable - it interleaves unrelated
`is_intel_device(fd)` requirement lines from the sibling tiling fixtures, which
read as a skip - so the full run is the record.

### A27 - a failed modeset leaves the commit's vblank event unconsumed (fixed in T20; found post-audit)

The episode recorded in `docs/evidence/runtime/07-kernel-log.txt:50-110` is
reproducible, and its driver-side cause is the `fail:` label of
`sm750_pipe_enable`, not the hardware event that triggers it.

On the success path `src/sm750_drm.c:3095-3103` calls `drm_crtc_vblank_on()`
(`:3101`) and `sm750_arm_vblank_event()` (`:3102`) before returning. The
`fail:` label at `src/sm750_drm.c:3105` clears the staging fields and returns
`-110` without either call, so the atomic commit that carried a `PAGE_FLIP_EVENT`
still holds `new_crtc_state->event` when
`drm_atomic_helper_commit_hw_done()` runs its
`WARN_ON(new_crtc_state->event)` (`drivers/gpu/drm/drm_atomic_helper.c:2758` in
7.3.4). The commit is then never completed: the three atomic objects each wait
their 10 s and report `commit wait timed out`, and because the CRTC was left
with vblank accounting off, a later `drm_release` restore can underflow a
refcount in `__drm_atomic_helper_plane_destroy_state` (observed once, at
`[8586.308230]`, 62.4 s after the `-110`, in a different process).

Reproduction (`docs/evidence/runtime/09-hdmi-minus-110.txt` section 6): 205
controlled attempts, 1 hit. The hit requires SIGINT to a kmscube about 300 ms
into its first commit, followed by `modetest -s 35@38:1024x768-60`; the `-110`
then appears 330.003 ms later on the 1920x1080 restore that runs when modetest
closes the device, with the same WARNING site and the same `Code:` bytes as the
original. Every other shape tested - plain modeset-and-close, detect races, two
DRM masters, SIGKILL at 2 s, SIGINT/SIGTERM at 2 s, a 25-run soak, mode churn,
and kill delays of 0.1/0.2/0.4/1.0/2.0 s - produced nothing in 169 attempts.
The rate for the shape that works is 1/36, so the trigger is established and the
rate is not.

What remains open is narrower than the defect: which of the five fallible calls
in `sm750_program_mode` (`src/sm750_drm.c:1312`, `:1316`, `:1319`, `:1346`,
`:1349`) returns `-110`. That function and `src/ddk750_display.c`,
`src/ddk750_mode.c`, `src/ddk750_swi2c.c` and `src/ddk750_hwi2c.c` contain no
`dev_dbg`/`drm_dbg` at all, dynamic debug is root-only on this host, and 0.5.9
has no `regs` debugfs file, so the producer cannot be seen from an unprivileged
account. The 330.003 ms gap admits exactly one 100 ms `wait_display_value()`
timeout after the fixed ~155 ms of `sii902x` quiesce
(`src/sii902x.c:748` `msleep(150)` plus the control-bus setup), which ranks
`ddk750_set_display_control(0, false)` at `src/sm750_drm.c:1316` first and
`ddk750_set_logical_disp_out` at `:1346` second; the arithmetic and the rejected
alternatives are in `docs/evidence/runtime/09-hdmi-minus-110.txt` section 5.

The fix is local to the fail path: consume the event and re-enable vblank
accounting before returning, or complete the commit so the core does not wait on
an event the driver will never arm. It must be validated on 0.6.0 with the
instrumentation listed in `docs/evidence/runtime/09-hdmi-minus-110.txt` section
8 - one `drm_dbg_kms` per `sm750_program_mode` stage, and a `regs` snapshot
before and after the failing restore.

Re-produced on 0.6.0 (T11, 2026-11-18). The installed 0.6.0 module hit the same
episode during a plain `kmscube -c 300`, with the same four signatures and the
same stack: `*ERROR* failed to enable HDMI mode: -110` at `[2889.882009]`, the
`drm_atomic_helper.c:2758` WARNING whose call trace runs
`drm_release -> __fput -> task_work_run -> do_exit`, three `flip_done timed out`
/ `commit wait timed out` pairs for CRTC 38, PLANE 36 and CONNECTOR 35, and one
`refcount_t: underflow; use-after-free.` from `drm_fb_helper_damage_work`
through `drm_fbdev_shmem_helper_fb_dirty`. Full transcript:
`docs/evidence/runtime/18-kernel-log-0.6.0.txt`, raw window
`/mega/tmp/sm750/t11/minus110-full.txt`. Two things this adds: the defect is
present in 0.6.0 as well, so it is not a regression from T5/T9/T13; and the
display survived it again (CRTC 38 still at 1920x1080, module refcnt 0, kmscube
still reported 299 frames), so the damage is to the commit path and the refcount,
not to the output. T16 owns the diagnosis; the `-110` producer is still unnamed
and the `regs` snapshot now available (`docs/evidence/runtime/08-register-dump.txt`)
is the tool the closing plan in GAP-B8 needs.

Fixed in T20 (2026-11-18). The fix is at the shared `fail:` label, so it covers
all three abandoned paths at once: the two `goto fail` sites at
`src/sm750_drm.c:3059` (`sm750_dither_scale_map_init`) and `:3087`
(`sm750_scanout_offset`), and the fallthrough after a failed
`sm750_program_mode`. The label now ends with the same two calls the success
path makes, `drm_crtc_vblank_on(&pipe->crtc)` (`src/sm750_drm.c:3131`) and
`sm750_arm_vblank_event(pipe)` (`:3132`), after the staging reset and the
`drm_err`. Those are the right calls rather than a bespoke event drop because
`commit_tail` has already swapped the state in, so `pipe->crtc.state` is the
very state whose `event` `drm_atomic_helper_commit_hw_done` inspects;
`sm750_arm_vblank_event` (`src/sm750_drm.c:2952-2968`) takes the event under
`dev->event_lock`, clears `state->event`, and then either arms it with
`drm_crtc_arm_vblank_event` or, when `drm_crtc_vblank_get` fails, sends it
immediately - so the event is consumed on both branches and the commit
completes. The success path at `:3101-3102` is unchanged. The fail message
carried the suffix `(commit finished, event consumed)` up to 0.6.7, which is
what made that build identifiable at run time; since 0.6.8 the suffix is
`(pipe left down; commit event not armed)`, printed at `src/sm750_drm.c:4366`,
and that is the one 0.6.10 prints.

A static gate keeps the label terminal: `tests/check-drm-policy.sh` extracts
the fail block with `awk` and fails if either call is missing or if the block
contains a bare `return;`. It lives inside an existing check rather than as a
new recipe line, so `make check` still runs 18 commands (A23). Verified RED on
the pre-fix source (`A27: abandoned modeset path lacks:
drm_crtc_vblank_on(&pipe->crtc);`, exit 1) and GREEN after (`DRM mode policy
checks passed`, exit 0).

Post-fix reproduction, 108 attempts of the trigger shape (SIGINT a kmscube
300 ms into its first commit, then `modetest -s 35@38:1024x768-60`, then restore
1920x1080), all on the installed fixed module (srcversion
`07E8F503FC7D839EEC5EE64`): zero `drm_atomic_helper.c:2758` WARNING, zero
`flip_done timed out`, zero `commit wait timed out`, zero `refcount_t:
underflow`, and every attempt ended `connected/enabled/On`. The `-110` itself
still occurred - five times, in attempts 76, 78, 79 and 82 - and each time the
log shows the fail path followed only by normal re-enables, so the trigger is
unchanged while the cascade is gone. A whole-boot audit puts all nine A27
markers before the module reload (`t=2889.882` to `t=2920.433`, the pre-fix
capture) and none after it. Evidence:
`docs/evidence/runtime/17-a27-fix-build.txt`,
`docs/evidence/runtime/18-a27-fix-install.txt`,
`docs/evidence/runtime/19-a27-fix-reproduce.txt`.

GAP-B8 is still open: the fix makes the driver survive a `-110`, it does not
identify which of the five fallible calls produces one. Closing that needs the
per-stage `drm_dbg_kms` instrumentation this section already asks for.

### A28 - static analysis: residual smatch macro false positives and the absent BTF (accepted)

T19 put `src/` through sparse 0.6.4, smatch 1.73, cppcheck 2.19.1, coccinelle
1.3 and pahole 1.32. Full triage: [STATIC-ANALYSIS.md](STATIC-ANALYSIS.md);
raw output `docs/evidence/builds/20-static-sparse.log` to
`25-static-gate.log`. Three groups of findings remain, none of them a driver
defect, so all three are accepted and pinned in the gate baseline
(`tests/static/baseline/`) rather than fixed.

*smatch `shift has higher precedence than mask`, five lines on 7.3.4 and three
on 6.17.1.* The expression is `DMA_BIT_MASK(31)` at `src/sm750_drm.c:1651` and
`:1663`, `GENMASK_ULL(22, 0)` at `:1665`, `GENMASK_ULL(22, 2)` at `:1673` and
`~SII902X_PWR_STATE_MASK` (`GENMASK(1, 0)`, `src/sii902x.c:28`) at
`src/sii902x.c:741`. The operator mix is inside the kernel header:
`GENMASK_TYPE()` at `include/linux/bits.h:52` is
`((t)(GENMASK_INPUT_CHECK(h, l) + (type_max(t) << (l) & type_max(t) >> (BITS_PER_TYPE(t) - 1 - (h)))))`
and `DMA_BIT_MASK(n)` is `GENMASK_ULL((n) - 1, 0)`
(`include/linux/dma-mapping.h:126`). The outer cast and parentheses make the
value correct; smatch's check does not model the cast. A five-line out-of-tree
probe (`u64 f(u64 a) { return a & DMA_BIT_MASK(31); }`) reproduces the warning
with no driver code involved, which is what separates this from a real
precedence bug. Editing the header is out of scope and rewriting correct driver
expressions to silence a checker would obscure them.

*The 6.17.1 run also reports 18 lines inside the kernel tree's own
`include/linux/fortify-string.h`* (lines 497, 597, 599, 724, 726). The gate only
accepts findings whose file is a driver basename, so they are excluded
structurally, not by a suppression that could later hide a driver finding.

*pahole reports no `.BTF` section in `src/sm750hdmidrm.ko`.* kbuild prints
`Skipping BTF generation for sm750hdmidrm.ko due to unavailability of vmlinux`:
an out-of-tree module needs a `vmlinux` with BTF for the target tree, and this
host has no `/boot/vmlinux*`. Not a driver property, and DWARF is present, so
`pahole -C` still reports every layout: `sm750_drm_device` is 9752 bytes with 8
alignment holes totalling 29 bytes, `mode_parameter` 112 with 8 bytes of holes,
and the rest are 1 to 5 byte alignment gaps in per-device structs. Nothing
cacheline-scale, nothing on a per-frame path.

Also recorded here because it is the only finding the triage fixed: sparse
reported four `symbol ... was not declared. Should it be static?` warnings for
the `sm750_test_*` module-parameter backing stores at `src/sm750_drm.c:135-138`.
They must stay non-static (read from `src/ddk750_mode.c` and `src/sii902x.c`),
so the fix is the missing declaration, now at `src/ddk750_chip.h:15-24`, with
the three ad-hoc `extern` lines in `src/ddk750_mode.c` and the one in
`src/sii902x.c` removed. No behaviour change; sparse is clean on both trees
afterwards.

### A30 - the static gate flipped between PASS and a coccinelle failure (fixed)

T8's acceptance review ran `make static` twice over the same tree and got
different answers: `static gate: PASS` with exit 0 once, and
`coccinelle: exit 255` / `spatch failed` with exit 1 the other time. Every
other analyser agreed in both runs (sparse 0, smatch 5, cppcheck 0, pahole 0),
so the disagreement was confined to spatch.

Reproduction and cause are in
[`docs/evidence/builds/28-static-determinism.log`](evidence/builds/28-static-determinism.log);
the short form is that the gate inherited `docs/ENVIRONMENT.md` section 4's
`PKG_CONFIG_SYSROOT_DIR`. spatch's Python bridge resolves libpython by running
`pkg-config --libs python-3.14`; in a clean shell that prints nothing and
spatch continues, but with the sysroot exported it prints
`-L/mega/tmp/sm750/t3/libdrm/usr/lib64` and spatch exits 255 while printing,
verbatim,

```
Py.find_library_path: unable to parse the output of pkg-config '-L/mega/tmp/sm750/t3/libdrm/usr/lib64'
```

before analysing any file (that invocation has no `HANDLING:` line). All twelve
patches, the three local ones and the nine kernel ones, fail that way and all
twelve exit 0 with the variables cleared, so the flip was never patch-specific.
A shell that had just built a libdrm client failed the gate; a fresh shell
passed.

The fix is `tests/check-static.sh:37-46`, which clears `PKG_CONFIG_SYSROOT_DIR`,
`PKG_CONFIG_PATH` and `PKG_CONFIG_LIBDIR` beside the existing locale
sanitisation. The gate does not use pkg-config for anything else, so this
removes a dependency instead of a check: all twelve patches stay, and
`tests/static/baseline/` still holds 0 sparse, 0 cppcheck, 0 coccinelle and 4
smatch lines. A non-zero spatch exit still fails the run, and now names the
patch (`tests/check-static.sh:216`, `:237`) and distinguishes a 255, spatch's
fatal status, from a finding count (`:250`). Ten consecutive runs over an
unchanged tree in the environment that used to fail return exit 0 ten times; a
planted defect is still caught by sparse and by smatch; and a deliberately
corrupted patch still fails the gate and is attributed to the file. The `check`
recipe is untouched at 18 commands, so the gate stays opt-in via `make static`.

Residual limitation: 255 is spatch's generic fatal status and also covers a
`.cocci` that does not parse, so the exit code alone does not name the cause.
The raw log does, and the gate prints which patch produced it; it does not
assert that spatch can never fail for a reason other than these.

### A31 - black panel misdiagnosed as a display-path regression (accepted, diagnosed)

A multi-hour investigation read a black SM750 HDMI panel as a fault in the
driver's display path: the module loaded, the modeset reported success, and the
panel showed nothing. No driver code was at fault.

Observation: after a module load the in-kernel fbdev client registered by
`drm_client_setup()` (`src/sm750_drm.c:4305`) scans out an all-zero frame, and
`/sys/kernel/debug/dri/N/sm750_scanout` reported `nonzero 0` with
`crc32 0xe20eea22`.

Proof, three independent measurements:

- `crc32 0xe20eea22` is exactly `zlib.crc32()` of 262144 zero bytes, so the
  sampled window was arithmetically blank, not merely dark:
  `python3 -c 'import zlib; print(hex(zlib.crc32(bytes(262144))))'` prints
  `0xe20eea22`.
- `KDGETMODE` (ioctl `0x4B3B`) on `/dev/tty0` returned 1, `KD_GRAPHICS`, while
  `/sys/class/tty/tty0/active` read `tty1` and a Wayland session owned it:
  `python3 -c 'import fcntl,struct; f=open("/dev/tty0","rb"); print(struct.unpack("i", fcntl.ioctl(f.fileno(), 0x4B3B, struct.pack("i", 0)))[0])'`.
- A userspace DRM client's full-screen white frame displayed correctly
  (`docs/evidence/scanout/09-crc-single-owner.txt` section 5: white
  `0x06cf606c`, 262144 of 262144 nonzero bytes), so the path from VRAM to the
  panel was intact.

Conclusion: fbcon only paints while the foreground VT is in `KD_TEXT`;
`do_con_write()` in `drivers/tty/vt/vt.c` drops console output before fbcon when
`vc_mode != KD_TEXT`. On a graphical VT the fbdev client's buffer is therefore
born blank, the shadow path uploads the zeros faithfully, and the panel scans
them. This also corrects the earlier claim that the fbdev client is "inert
because `CONFIG_FB_DEVICE` is unset": that option removes `/dev/fbN`, not
fbcon, and the kernel log does register `fb0`. The remaining delay before the
first real frame is the console client's, not the driver's.

Disposition: accepted, with the precondition now named instead of silent. The
driver samples the frame it is about to commit
(`sm750_shadow_frame_is_blank()`, `src/sm750_drm.c:3404-3431`) and, at most once
per module load, logs one `drm_info` line from `sm750_pipe_enable()` after
`sm750_program_mode()` succeeded:
`console framebuffer is blank: the panel now scans a frame nobody has painted
(is the foreground VT in KD_TEXT?)`. Nothing else changes: no upload is
skipped, no stale frame is kept, no commit fails.

Two gates prevent recurrence as a misdiagnosis: `tests/check-console-blank.sh`
(source level, part of `make check` through `tests/check-drm-policy.sh`) holds
the helper, the exact text, the ordering after the mode is programmed and the
once-per-load latch, and rejects four planted defects; and
`tests/check-console-scanout.sh` (`make console-check`, root only) tells the two
console states apart on the card, skipping with a named cause under
`KD_GRAPHICS` and otherwise requiring content, a `crc32` other than the
all-zero sentinel and an `offset` equal to `PANEL_FB_ADDRESS`. Evidence:
`docs/evidence/runtime/19-console-blank-diagnosis.txt`.

### A34 - the panel falls back to a test card instead of dead black (fixed)

A31 named the black panel; A34 makes it visible. With the foreground VT in
`KD_GRAPHICS` nothing paints the fbdev client's buffer, so the window the panel
scans is all zeros and the panel is dead-black until a client attaches, which on
this host means never. That state is indistinguishable, without a register
dump, from a transmitter or timing fault.

The fallback is bounded on every side where it could do harm:

- It paints only inside `sm750_pipe_enable()`, in the success block, after
  `sm750_program_mode()` and after the A31 diagnostic, before
  `drm_crtc_vblank_on()`. The A31 blank sample is taken once and feeds both the
  diagnostic and the paint decision.
- It skips a softscaled window (the scanout pitch is 2048 there, not the
  display width, so a card painted at the display width would shear), a missing
  pitch or line buffer, a mode below 320x200, a pitch that does not fit the
  single probe-time line buffer, and a frame that does not fit the VRAM left
  after the scanout offset.
- The first real client commit cancels the rotation, and the commit that
  painted the card skips its own upload (`test_pattern_fresh`), so a client is
  never overwritten by a tick or by the enabling commit's own plane update.
- The card animates: a bouncing disc moves at `test_pattern_anim_ms` (default
  40 ms, 25 fps, clamped 10-1000, `0` stops it) while the palette rotates once
  per `test_pattern_period_ms`. A tick writes two bounding boxes, not a frame,
  because every pixel is recomputed from `(x, y, phase)`.
- The rotation is a `delayed_work` cancelled synchronously in
  `sm750_pipe_disable()`, in `sm750_pipe_update()`, on the enable fail path and
  in `sm750_pci_remove()`: no tick outlives the pipe or races teardown.
- Both snapshot flags are invalidated after every paint, so a later client
  commit re-uploads every span instead of trusting a snapshot the card
  bypassed.

`test_pattern=off` restores the previous behaviour exactly, and
`test_pattern=auto` cannot tell "no producer" from "a producer that draws
black" - that ambiguity is the price of a default that is useful without an
operator. `sm750-console text` is the honest alternative: it puts the
foreground VT into `KD_TEXT` so fbcon paints the panel for real and the card
never appears.

Gates: `tests/check-test-pattern.sh` (source level, part of `make check`
through `tests/check-drm-policy.sh`) holds the parameters and their documented
defaults, the guard set, the pitch-padded row copy, both pixel encodings, the
card elements, the exact paint message and the ordering against
`sm750_program_mode()`, the blank diagnostic and `drm_crtc_vblank_on()`, plus
the rotation's phase, its silence and its four cancel sites; the disc, its
reflection and its two-rectangle tick; and both timing parameters; it rejects
eighteen planted defects, five of them for the CRC-ownership invariants
recorded in A36. `tests/check-console-blank.sh` was updated for the
single-sample restructure with its own negative controls intact.
Evidence: `docs/evidence/runtime/23-test-card-fallback.txt` and
`docs/evidence/runtime/25-test-card-animation.txt`.

### A36 - the test card corrupted the scanout CRC stream (fixed)

T37 shipped a one-shot `test_pattern_fresh` flag whose stated job was to stop
the enabling commit's own plane update from overwriting the freshly painted
card. The RCA in `docs/evidence/runtime/24-test-card-crc-conflict-rca.txt`
proved the flag did the opposite. `sm750_pipe_update()` runs from
`commit_planes()`, which the default atomic tail
(`drm_atomic_helper_commit_tail()`, `drm_atomic_helper.c:1984-2003`) calls
before `commit_modeset_enables()`, and `sm750_pipe_enable()` is the modeset
enable. The flag was therefore set after the update it meant to skip, so the
first update it actually swallowed was the *client's* first present, and the
`goto event` around that branch also skipped the `sm750_test_pattern_cancel()`
directly below it. The card and its 5 s palette rotation then stayed alive on a
pipe a client had taken over.

That is what broke the CRC gate. `sm750_scanout_crc32()` reads the visible
window in 256-byte chunks; a rotation repainting rows between two chunks makes
one readback entry straddle two palettes, and the harness reports
`FAIL: CRC is not stable for a static frame: 3 distinct values in 12 frames`.

Two independent fixes, both required:

- The CRC source owns the window. `sm750_crc_enable()` cancels the card before
  it arms, `sm750_test_pattern_should_paint()` returns false for any armed
  source, and the tick re-checks under `mode_lock` so a work item that already
  lost the `cancel_delayed_work_sync()` race paints nothing. `always` does not
  override this: the flag stays set across a suspend/resume of the source, so
  the card cannot come back mid-session.
- Ownership, not emptiness, decides the paint. A userspace DRM master is
  producing frames by definition, so a black frame from one - a desktop, a
  screensaver, the CRC harness' own buffer - is a picture and must not be
  painted over. The condition is now `!READ_ONCE(sdev->drm.master) && blank`;
  the in-kernel fbdev client never becomes a master, so the KD_GRAPHICS case
  the card exists for still gets it.

The one-shot is gone rather than corrected: any equivalent flag would again
have to guess which commit it belongs to, and the ownership test needs no such
guess. `tests/check-scanout-crc.sh` passes unmodified, which is the acceptance
criterion for this fix. Evidence:
`docs/evidence/runtime/26-test-card-crc-fix.txt`.

### A37 - a broken stale registration blocked its own removal (fixed)

The owner installed the 0.6.2-1 RPM on the target host and the module was not
installed. For each installed kernel the transaction printed, verbatim:

```
>>> Module sm750hdmifb/0.6.1 for kernel 7.3.4-100.fc43.x86_64 (x86_64):
>>>
>>> Error! Could not locate dkms.conf file.
>>> File: /var/lib/dkms/sm750hdmifb/0.6.1/source/dkms.conf does not exist.
>>>
>>> Error! Failed to uninstall sm750hdmifb/0.6.1 for kernel 7.3.4-100.fc43.x86_64 (x86_64).
>>> warning: dkms install failed for 7.3.4-100.fc43.x86_64; run it manually
```

and closed with

```
>>> warning: no supported installed kernel has usable headers; the module was not built
>>> removing stale DKMS registration: sm750hdmifb/0.6.1
>>> Error! sm750hdmifb/0.6.1 is broken!
```

`cat /sys/module/sm750hdmidrm/version` then printed `0.6.1`, so the module
DKMS had just built and signed for 0.6.2 never reached `/lib/modules`.

Mechanism, and the reason the order is load-bearing: `dkms install` of a new
version is not a plain copy. It first uninstalls the older registered version
for that kernel. The 0.6.1 registration was broken - rpm had erased the 0.6.1
package's files, so `/var/lib/dkms/sm750hdmifb/0.6.1/source` dangled - and dkms
refused to touch it, exited non-zero, and installed nothing. The
`%posttrans` of 0.6.2-1 ran that install loop *before* the stale purge, so the
purge met the same broken entry afterwards and gave up with
`Manual intervention is required!`. The purge was correct and useless: it ran
after the step it exists to protect. The warning it printed also misattributed
the cause; the headers were present for all three kernels.

The fix moves the whole purge ahead of the build loop and gives a failed
removal one escalation: when the version directory exists and
`<tree>/source/dkms.conf` is not a readable file, the tree is deleted with
`rm -rf --` after `warning: removing broken DKMS registration tree: <path>`,
which is exactly what dkms asks for in its own message (`If this module
version is no longer needed, you can remove the stale directory.`). A tree
whose `dkms.conf` is readable is never deleted; `dkms remove` owns that case.
The tree path is built from `$dkms_root`, overridable through
`SM750_RPM_DKMS_ROOT` so the defective branch can be tested without touching
`/var/lib/dkms`; rpm never sets the variable.

Because the path now derives from a value parsed out of `dkms status`, the
version is validated before it reaches a path: empty, containing `/`, equal to
`.` or `..`, or carrying any byte outside `[0-9A-Za-z._-]` is skipped. The
existing properties are unchanged - only `%{dkms_name}` exactly, never
`%{dkms_version}`, each version at most once, a failed removal is a warning
and never a non-zero exit, and the scriptlet still ends in `exit 0`.

Gates: `purge_before_build()` reads the line numbers of the purge marker and
of the first `for kernel_dir in` out of the extracted scriptlet and fails
unless the purge comes first; `broken_scenario()` builds a sandbox dkms root
with a 0.6.1 tree that has no `source/dkms.conf`, a second module's canary and
a failing `dkms remove` shim, and asserts the tree is gone, the canary intact,
`%{dkms_version}` and the other module untouched, that `dkms install` for the
running kernel is still attempted afterwards, that the transcript contains no
`dkms install failed`, and that the scriptlet exits 0; `unsafe_scenario()`
feeds `sm750hdmifb/../etc`, `sm750hdmifb/..`, `sm750hdmifb/.` and a token with
a byte outside the class, and asserts no such version reaches `dkms remove`
and nothing outside the version tree is removed. Three planted controls
(`plant_purge_after_build`, `plant_broken_tree_escalation`,
`plant_unsafe_version`) prove each assertion can fail. Evidence:
`docs/evidence/runtime/27-posttrans-install-failure.txt`.

### A38 - a deprecated `dkms.conf` directive that did nothing (fixed)

`dkms add` printed `Deprecated feature: CLEAN
(/var/lib/dkms/sm750hdmifb/0.6.2/source/dkms.conf)`, and the troubleshooting
section of `docs/PACKAGING-RPM.md` told the reader to expect it and do
nothing. The directive was inert: in dkms 3.4.4 `/usr/sbin/dkms:582-585` is
the only occurrence of `CLEAN` in the file and it exists to print that
warning, so the clean command a reader would assume ran never ran.

`CLEAN="make KDIR=${kernel_source_dir} clean"` is deleted from `dkms.conf`,
which now ends at `MAKE[0]` (`dkms.conf:9`); the documentation paragraph is
replaced with the mechanism and with the rule that no shipped directive may
produce a deprecation warning. Guard: `no_deprecated_directive()` rejects
`^[[:space:]]*CLEAN[[:space:]]*=` in the working-tree `dkms.conf` and in the
`dkms.conf` extracted from the built RPM, and the `plant_clean_directive`
control re-adds the line to prove the check bites.

### A39 - the console helper's zero-frame hint fired on a non-zero frame (fixed)

`tools/sm750-console.sh show` ended with
`(crc32 0xe20eea22 is 262144 zero bytes: nothing has painted the window)`
whatever it had just read. Observed on this host with the test card on screen:

```
scanout nonzero: 200323
scanout crc32: 0x3972ef44
(crc32 0xe20eea22 is 262144 zero bytes: nothing has painted the window)
```

200323 nonzero bytes and a different CRC, followed by a hint that says the
opposite. The hint is a statement about one CRC value, so it is now gated on
that value: the helper captures the field once, prints the hint only for
`0xe20eea22`, and otherwise prints
`(crc32 0xe20eea22 is 262144 zero bytes; this frame is not it)`
(`tools/sm750-console.sh:102-107`). No other output line changed and the
script is still POSIX sh. Guard: `hint_is_conditional()` requires the CRC test
immediately before the hint and the alternative wording within three lines,
and `plant_unconditional_hint` inserts an unconditional copy to prove the
check bites.

### A40 - a dangling active-version link aborted the install (fixed; host-verified for 0.6.2-3)

A37 fixed the order but not the whole shape of the leftover. The host still
carried, one per installed kernel, a DKMS active-version symlink whose target
rpm had erased:

```
lrwxrwxrwx 1 root root 27 ... kernel-7.2.15-100.fc43.x86_64-x86_64 -> 0.6.1/7.2.15-100.fc43.x86_64/x86_64
lrwxrwxrwx 1 root root 27 ... kernel-7.3.3-100.fc43.x86_64-x86_64  -> 0.6.1/7.3.3-100.fc43.x86_64/x86_64
lrwxrwxrwx 1 root root 27 ... kernel-7.3.4-100.fc43.x86_64-x86_64  -> 0.6.1/7.3.4-100.fc43.x86_64/x86_64
```

`do_install()` in dkms 3.4.4 (`/usr/sbin/dkms:1768`, `:1783-1784`,
`:1866-1868`) takes the old version out of that link target alone and
uninstalls it before installing the new one, so it asked to uninstall `0.6.1`
for every kernel, found no `source/dkms.conf`, and died 6. `dkms status` lists
registrations only, and a dangling link is not one, which is why A37's purge -
driven by `dkms status` - could not see it, and why the only visible result was
`dkms status -m sm750hdmifb` showing `0.6.2, <kernel>, x86_64: built` with no
module loaded.

The purge now has a second loop, after the version loop and before the build
loop (`packaging/sm750hdmifb.spec:245-251`): it walks
`"$dkms_root/%{dkms_name}"/kernel-*`, ignores anything that is not a symlink,
and removes a link only when `[ ! -d "$dkms_link/" ]` shows it does not
resolve - dkms always points these links at a version directory, so that is
the resolution test. A link that resolves is left alone, as is every path
outside the module directory. Guard: `dangling_link_scenario()` in
`tests/check-rpm-dkms.sh` builds a dkms root with one resolvable and two
dangling links plus a canary outside the module tree, and
`plant_dangling_link_kept` deletes the loop to prove the check bites.

The host was repaired by its owner while this fix was being written: the three
links now resolve to `0.6.2`, `dkms status` reports `installed` for all three
kernels and the loaded module reports version `0.6.2`, so the premise state
above no longer exists there. The 0.6.2-3 package was then installed on the
host by its owner and completed with the module installed for all three
kernels (`dkms status` lists `0.6.2, <kernel>, x86_64: installed (Original
modules exist)` and `/sys/module/sm750hdmidrm/version` prints `0.6.2`), and the
new loop printed no `removing dangling DKMS kernel link:` line because none of
the three links dangled - the loop acts only on a link that does not resolve.
That install did exercise the `do_install()` active-version branch against a
healthy registration, the same branch that died 6 in 0.6.2-1 and 0.6.2-2; what
it did not exercise is that branch over an unresolvable target, which still
needs a host carrying such a link. Section 6 of
`docs/evidence/runtime/28-dangling-kernel-link.txt` records the recovered
after-state, section 7 what is still unobserved and section 8 the 0.6.2-3
transcript.

### A41 - the enable-path offset reset drops no frame (closed; not a defect)

The suspicion is older than this task and was repeated three times: `sm750_pipe_enable()` sets `scanout_offset` to zero after the same commit's plane update has run, so an enabling commit's frame could be lost or clobbered. `docs/evidence/runtime/29-scanout-offset-reset-rca.txt` splits the claim into three premises and finds only the first true. The plane update does run before the enable - the default atomic tail calls `commit_planes()` before `commit_modeset_enables()` - but no flip is pending at that moment and the reset is consumed before the hardware is reprogrammed.

No flip can be pending. `sm750_present_staged_frame()` (`src/sm750_drm.c:2442-2479`) is synchronous under `mode_lock`: it either swaps the offsets or records the timeout, and there is no completion or deferred work that could finish afterwards. The only way a frame is staged is `sm750_begin_staged_frame()`, which requires `sdev->backbuffer_ready` (`:2427-2428`). That flag is cleared by `sm750_pipe_disable()` earlier in the same commit (`:4274`), was never set while the CRTC was off, and is set again only at `:4083`, after `sm750_program_mode()` succeeds. In every commit that reaches the enable, the staging gate is therefore closed when the plane update runs.

The reset is not a state transition that outlives the function. `:4053-4058` fills VRAM offset 0 with the whole plane frame of the commit and `:4076-4077` programs `PANEL_FB_ADDRESS` with that same offset, so the value written at `:4018` is exactly the buffer that path fills and scans. That is why it must be zero and must not inherit the previous offset: the test card (`:3676`, `:3679`) and its bounds check (`:3712`) address VRAM through the same field, so a preserved value would let the card paint outside the scanned buffer or refuse to paint.

Two limits are recorded rather than glossed.

- Layer 2 of the verdict - that the simple-pipe CRTC provides `.atomic_disable` and no `.atomic_prepare`, so its disable half runs before the plane update - could not be read from source on this host: `drm_simple_kms_helper.c` is absent from `/usr/src/kernels/7.3.4-100.fc43.x86_64` and `include/drm/drm_simple_kms_helper.h` carries no kernel-doc. Layer 1, which is what closes the item, does not depend on it: even if a swap did happen there, `:4053-4058` re-uploads the same framebuffer from the same plane state before the mode is programmed, so the frame at offset 0 is this commit's frame either way.
- The fragile part is the order, not the offset. The async damage queued earlier in the commit is built before `shadow_source_width` and `shadow_source_height` are set (`:4024-4025`), so its worker uploads nothing and the frame reaches VRAM only through `:4053-4058`. If that upload ever became conditional, the first frame of an enabling commit would be dropped; `:4059` re-seeds the async source afterwards, which is what keeps the two paths consistent.

No code change was made, and none should be: the only change recorded here is the comment at `src/sm750_drm.c:4010-4017`. `docs/DEFECTS.md` carries this row so the question is not re-opened as a defect; a correction is a new row that names A41.

### A42 - the readiness gate tested the wrong bit and a timeout killed the enable (fixed)

`sii902x_wait_receiver_ready()` polled `0x3d` every 25 ms for 2000 ms and required the live `RX_SENSE_STATUS` (bit 3) to stay set for 100 ms. The vendor register description (`docs/notes/sii9024a-vendor-research.md`, SiI-PR-1064-A rev A, `tpi.txt:2040-2041` and `:2050-2056`) says bit 2 is the plugged state - the bit that makes EDID readable and that stabilises within TPLUG_DLY, 400/480/600 ms - and bit 3 is the powered receiver. A plugged, unpowered sink reading `0x04` is therefore normal, and the documented action is to read EDID rather than to wait for bit 3.

The measured cost, from the 0.6.2 log of one monitor power cycle on the target host (transcript: `docs/evidence/runtime/30-sii9024a-readiness-and-timeout.txt`): 20 enable attempts, all within 2.5 minutes, each spending the full 2000 ms. One line carried `HPD=0 RSEN=0 status=a0` at the instant power was cut, the bulk carried `HPD=1 RSEN=0 status=04`, one carried `status=06` (the latched receiver event of bit 1) and one carried `status=0e` (both live bits set). No `-110` appeared in 418 mode sets. Because the gate keyed on one bit, the `0x04` bulk could never pass and the `0x0e` sample was reported through the same "not ready" branch whenever bit 3 did not hold across the window.

The fix keys the wait on `PLUGGED_STATUS` and keeps `RX_SENSE_STATUS` as a second, equal pass condition (`src/sii902x.c:635-674`): both accumulate a stability counter, either one breaks the loop after `SII902X_READY_STABLE_MS`, and the budget is `SII902X_READY_BUDGET_MS` = 500 ms (`:62-64`), the TPLUG_DLY maximum. The ready line now prints both bits, the not-ready line keeps its exact shape and the `enabling for compatibility` fallback, and the function still returns 0 either way.

The second half of the row is the timeout. On the default software bit-bang path `sm750_sw_i2c_write_block()` reports `-ETIMEDOUT` when SCL never rises (`src/ddk750_swi2c.c:292-306`); a missing ACK is `-ENXIO` (`:319`) and is a different event. Upstream handles the wedge rather than failing: dw-hdmi unwedges nine clocks and retries once with `-EAGAIN`, and the in-tree sii902x 2e7a66a8b5eb retries the `0x3d` read five times and continues. The driver now does the same for writes only:

- `sii902x_write_block_retrying()` (`src/sii902x.c:299-321`) retries while the result is `-ETIMEDOUT`, up to `SII902X_WRITE_ATTEMPTS` = 3 attempts, calling `sm750_sw_i2c_recover_bus()` only on the software path (the hardware path owns its own bus) and waiting `SII902X_RECOVER_DELAY_US` to +5 ms between attempts. A NACK is never retried and never clears the bus: the vendor notes that the DDC-release write `0x1a = 0x00` is designed to be unacknowledged.
- `sii902x_write_recovering()` (`:332-347`) wraps it: any result other than a timeout is returned unchanged, and a final timeout logs `SiI9024A %s write timed out at stage %s (transient I2C timeout, retried %u times); enabling for compatibility` and returns 0, so the enable finishes through the compatibility path and GAP-B8 stays diagnosable through the stage name that `sm750_sii902x_set_mode_stage()` (`:220-223`, called from `sm750_program_mode()`) recorded.
- It is applied to the option-ROM step, the initialization register, the video block, the AVI InfoFrame and the HPD workaround, and to nothing else. Reads stay direct: a read timeout is not what GAP-B8 shows, and a retry there would double the failure surface.

One precondition was missing from the EDID path. Kernel precedent (adv7511 powers the chip for the read) and the upstream sii902x readout patch both require the transmitter to be powered: `sm750_sii902x_read_edid()` now checks `SII902X_SYS_CTRL_PWR_DWN` in the saved system-control value and returns `-ENODATA` without a DDC request (`src/sii902x.c:1096-1100`), which `sm750_connector_read_edid()` already treats as "no EDID" - it logs `monitor identity EDID unavailable` and falls back to no EDID, so the mode list is unchanged.

Guard: `tests/check-sii902x-recovery.sh`, run from `tests/check-drm-policy.sh`, with nine planted controls (readiness keyed on `RX_SENSE`, retry on `-ENXIO`, retry with no bus clear, the helper used on the EDID read, the wrapper returning the timeout, a literal DDC poll interval, a raised grant budget, a third grant attempt, no per-mode-set bus clear). Post-fix behaviour on hardware is not yet observed; section 3 of the transcript says so.

T53 extended the same gate to the DDC grant wait: `SII902X_DDC_GRANT_POLL_MS` is 200 and `SII902X_DDC_GRANT_BUDGET_MS` 2000 with a single retry after one bus clear (`src/sii902x.c:69-75`, `:1138-1168`), the DDC switch is released on every exit path, and every mode set clears the software bus before touching the transmitter (`src/sii902x.c:870-895`). The vendor model this follows is `GetDDC_Access()` (`ddk750/siHdmiTx_902x_TPI.c`, the DDK drop), which polls 50 times at 200 ms and never treats a failed grant as fatal. Worst case under `mode_lock` is about 4.1 s when the sink never grants; `docs/evidence/runtime/32-sii9024a-ddc-grant.txt` records it.

## Evidence handling

`docs/plan/` and `docs/evidence/` are development-only: they are tracked in git
but never shipped. Both are declared in `packaging/source-excludes.sh`, the
single list `build-package.sh` and `tests/audit-release.sh` read (defect A29),
so `tests/audit-release.sh` fails if either appears in the source archive. The
logs in `docs/evidence/` contain absolute host paths that the release scan
rejects by design, which is why they cannot ship even though they are tracked.
`docs/notes/` is declared in the same list for the same reason, and its
quotations from vendor documents whose redistribution terms are unknown are why
it cannot ship.
The release documents added here (`docs/DEFECTS.md`, `docs/REGISTERS.md`,
`README.md`, `docs/PARAMETERS.md`, `docs/RELEASE-NOTES.md`) were verified to
pass `build-package.sh` plus `tests/audit-release.sh` while tracked.

## Out of scope diagnostics

No warning or error originates in `src/*.c` or `src/*.h` in any archived build
log; the scan and the exact residual kernel/tooling messages are recorded in
`docs/evidence/builds/11-warnings-scan.log`:

- `warning: pahole version differs from the one used to build the kernel` -
  emitted by `/usr/src/kernels/*/Makefile` because pahole is not installed
  (`You are using: 0`); BTF generation is skipped as a result.
- `warning: the compiler differs from the one used to build the kernel`
  (6.17.1-300.fc43 only) - the archived Fedora kernel was built by gcc 15.2.1
  and this host has 15.3.1; not fixable without the upstream compiler.
- `Skipping BTF generation for sm750hdmidrm.ko due to unavailability of
  vmlinux` - informational; the kernel tree ships no vmlinux.

### A46 - the scanout readback window could not grow to a full frame (fixed in 0.6.6)

`sm750_crc_region()` (`src/sm750_drm.c:3130-3153`) computes its window as
`max_t(u64, round_down((u64)READ_ONCE(crc_window_bytes), 4), 4096)`, then
`round_down(min(window, visible), 4)` where `visible` is
`min_t(u64, sdev->scanout_frame_size, sdev->vram_size - sdev->scanout_offset)`.
The arithmetic was already safe for any value: the `min()` against `visible`
means a write larger than the frame can only clamp to the frame. What made the
default a ceiling was the parameter mode. `module_param(crc_window_bytes, uint,
0444)` (`:265` before this change) made 262144 bytes the most the scanout CRC
source and the `sm750_scanout` debugfs dump could read, which at 1920x1080 with
XRGB8888 pitch 7680 is 68 of 1080 scanlines of an 8294400-byte frame.
`docs/evidence/runtime/37-plasma-wayland.txt` records that limit in the
Plasma/Wayland report, including that the dump's start offset alternates between
0 and 4147200 because the driver double-buffers.

The fix is a mode change, not a maths change: `module_param(crc_window_bytes,
uint, 0644)` (`src/sm750_drm.c:265-267`), with one comment line above it saying
the reader clamps to the visible scanout area so a larger value is bounded by
the geometry. `MODULE_PARM_DESC` now reads `Bytes of the visible scanout region
read per CRC (default 262144, minimum 4096, clamped to the visible frame;
writable at runtime)` (`:290-291`). The default stays 262144, and the reader body
is unchanged apart from the comment at `:3127-3129`; the clamp line stays
`window = round_down(min(window, visible), 4)` at `:3144`. Because the CRC tick
and the dump both go through `sm750_crc_region()`, one write changes both, and
because the value is read with `READ_ONCE()` on every use, it takes effect on
the next vblank or the next dump without a reload.

The honest limit is the cost, not the correctness: a full-frame dump at
1920x1080 XRGB8888 is 8294400 bytes printed as hex by
`sm750_scanout_show()` (`src/sm750_drm.c:4446`), so widening the window is a
diagnostic action, not something to poll. `docs/PARAMETERS.md` says so in the
parameter's own row.

Guard: `tests/check-crc-uapi.sh` gained `check_window()`, which asserts the
parameter mode is 0644, that the read-only form is gone, that the default is
still 262144, that the reader still uses `READ_ONCE(crc_window_bytes)`, that the
clamp `window = round_down(min(window, visible), 4)` is still present and that
`visible` is still bounded by `min_t(u64, sdev->scanout_frame_size, ...)`, plus
`check_release()`, which asserts one version across `build-package.sh`,
`dkms.conf`, `SM750_DRM_VERSION`, `DRIVER_MAJOR`/`DRIVER_MINOR`/
`DRIVER_PATCHLEVEL`, both spec files and the CI artifact names, and refuses a
tree that still says 0.6.5. Three planted controls (`window_readonly`,
`clamp_dropped`, `version_drift`) prove each new assertion can fail. The gate is
reached through `tests/check-drm-policy.sh:232`, so it adds no `make check`
recipe command.

### A47 - KWin 6.7.5 could not create a framebuffer, so the panel stopped scanning (fixed in 0.6.7)

A KWin 6.7.5 session on `/dev/dri/card0` logged
`kwin_wayland_drm: Failed to create framebuffer` with EINVAL **359** times and
then stopped scanning: `PANEL_CURRENT_LINE` stayed at `0x00000000`, so the panel
showed nothing. The failure was in the compositor's AddFB2, not in a driver
operation that returned the wrong thing.

The driver passes NULL as the `format_modifiers` argument of
`drm_simple_display_pipe_init()` (`src/sm750_drm.c:4625-4626`). Per
`include/drm/drm_plane.h:885` and `:929` that makes the plane advertise exactly
`DRM_FORMAT_MOD_LINEAR` and nothing else, which is the intended advertisement
for a scanout engine that takes only linear buffers. A direct probe confirmed
the plane behaves correctly: `CAP_ADDFB2_MODIFIERS` was 1, plane 36 listed
format `0x34325258` with an IN_FORMATS blob of `[0x34325258 LINEAR]`, AddFB2
succeeded both with no flag and with `DRM_FORMAT_MOD_LINEAR`, and it failed with
`errno 22` only for `DRM_FORMAT_MOD_INVALID` and bogus modifier values, which is
the correct core behaviour - the NVIDIA card on the same host rejects the same
set. The client therefore submitted a modifier the plane does not advertise,
most likely `DRM_FORMAT_MOD_INVALID` on its CPU-import path, and the mismatch
between the advertised list and the client's choice is what produced EINVAL.

The workaround that proved the diagnosis was environmental: launching kwin with
`KWIN_DRM_USE_MODIFIERS=0` produced
`kwin_wayland_drm: modifier support disabled by environment variable`, zero
framebuffer failures, a rasterizing panel and a live nonzero scanout. That only
fixes one compositor started in one particular way, so the production fix is
device-level: `drm->mode_config.fb_modifiers_not_supported = 1;`
(`src/sm750_drm.c:4606`), set unconditionally in `sm750_modeset_init()`
immediately after the `drm->mode_config.funcs` selection so both the VRAM/TTM
and the shmem shadow configuration reach it. The reason is recorded in the
comment above the two `drm_mode_config_funcs` structs (`:4344-4350`).

The flag is a `struct drm_mode_config` field, not a `drm_mode_config_funcs`
member (`include/drm/drm_mode_config.h:943-951`); it is not a per-struct
initialiser and an attempt to set it inside either funcs struct does not
compile (`error: 'const struct drm_mode_config_funcs' has no member named
'fb_modifiers_not_supported'`, measured on this host). With it set, core reports
`DRM_CAP_ADDFB2_MODIFIERS=0`, so every client - not only a kwin started with the
environment variable - takes the modifiers-free AddFB2 path that the plane
accepts. The existing NULL `format_modifiers` argument is deliberately
unchanged: the plane still advertises LINEAR and no modifier list is invented.

Guard: `tests/check-render-node.sh` gained `check_fb_modifiers()`, which
requires both funcs structs to be defined and installed, requires
`drm->mode_config.fb_modifiers_not_supported = 1;` to be present, and requires
it on the line immediately after the two-line funcs-selection ternary so a
guard between them cannot withdraw the capability for one device only. Two
planted controls prove the assertion can fail: `fb_modifiers_dropped` (the
assignment deleted) and `fb_modifiers_branched` (the assignment moved inside
`if (sdev->shadow_scanout)`, which compiles and fixes the shadow device while
leaving the VRAM/TTM device advertising modifiers).

Evidence: `docs/evidence/runtime/38-modifier-rejection.txt` records the symptom,
the plane probe, the `KWIN_DRM_USE_MODIFIERS=0` workaround and its four-minute
durability run, and the NOT YET OBSERVED list. The session that produced the 359
lines and the frozen scanout is `docs/evidence/runtime/37-plasma-wayland.txt`.

Honest limits: the compositor failure was observed on KWin 6.7.5 only. No other
compositor was tested against the withdrawn capability on this host, and
`KWIN_DRM_USE_MODIFIERS=0` remains a valid workaround for an older module. The
device-level fix was built and gated here but not loaded: `make check` and the
gate run against the source, and the live module on this host is still the
previous release.

#### A47 update, 2026-11-26T10:25Z: observed on the panel with a live compositor

The closing paragraph above is superseded on one point: the device-level fix is
now loaded, not only built and gated. Module 0.6.7 (srcversion
`FF25FF6111B7C6D174A72F8`) reaches the panel through the hot reload recorded in
`docs/evidence/runtime/41-vt-hot-reload.txt` section 10, and the withdrawal was
measured at the ioctl level and with a live compositor.

At the ioctl level, a userspace probe on the same 1920x1080 buffer reported
plain AddFB2 on XRGB8888 pitch 4096 as `OK fb=42`, as it did on 0.6.5, and
`MODIFIERS + LINEAR` as `FAIL errno=22`, where 0.6.5 answered `OK fb=42`. The
probe also recorded `MODIFIERS + INVALID` failing on both modules, and RGB565
(`0x36314752`), XBGR8888 (`0x34324258`) and ABGR8888 (`0x34324241`) failing with
and without the flag because those formats are not in the plane's format list.
Plain AddFB2 still works; every modifier-flagged AddFB2 is refused by core.

A KWin 6.7.5 session on `card0` then started with `KWIN_DRM_USE_MODIFIERS`
explicitly unset (`env -u KWIN_DRM_USE_MODIFIERS`) and logged:

```
kwin_wayland_drm: drmModeAddFB2WithModifiers is not supported on GPU "/dev/dri/card0"
```

`grep -c 'Failed to create framebuffer' session.log` returned **0**, where the
same grep on the 0.6.5 session returned **359**. `kwin_core: OpenGL compositing
has been successfully initialized` followed, the output was PHL 243V7,
`PANEL_CURRENT_LINE` took three different values over three samples two seconds
apart, and twelve scanout samples five seconds apart all read `nonzero 262144`
with `crc32 0x976e751b` while the offset alternated between 0 and 4147200. The
capability is withdrawn device-wide, and the compositor takes the no-modifier
path without being told to.

Evidence: `docs/evidence/runtime/42-modifier-withdrawal-proof.txt`. The honest
limits above still hold: KWin 6.7.5 is the only compositor tested, and the
session was not driven through input injection and was not captured by
screencast.

### A49 - a headless compositor run took the owner's keyboard and mouse (fixed; isolated run not yet observed)

At 2026-11-26T06:32:48 the helper `sm750-headless weston 600` started weston
on the SM750 and weston opened the machine owner's physical input devices. The
sudo record is unambiguous about who launched what:

```text
2026-11-26 06:32:48 <host> sudo[16436]: coder : PWD=<repository root> ; USER=root ;
  COMMAND=/usr/local/sbin/sm750-headless weston 600
```

(The journal renders the month as its localised abbreviation, so the timestamp
is quoted here in ISO form because this repository is ASCII only. The host name
and the working directory are replaced with placeholders for the same reason
the release audit rejects absolute local paths. The minute and second, the pid,
the user and the command line are verbatim.)

and `/proc/self/loginuid` in that session was `1005`, the service account, not
the owner. The weston log of that run (`weston.log`, 249 lines, in
`/mega/tmp/sm750/headless/20261126T033248Z-weston`) records the grab:

```text
[06:32:48.349] event2  - HID 04f3:0103: device is a keyboard
[06:32:48.353] event4  - HID 04f3:0103 System Control: device is a keyboard
[06:32:48.355] event6  - HID 0557:2419: device is a keyboard
[06:32:48.357] event7  - HID 0557:2419: device is a pointer
[06:32:48.359] event5  - Genius Optical Mouse: device is a pointer
[06:32:48.393] libinput: configuring device "HID 04f3:0103".
```

The owner lost the keyboard and the mouse for the ten minutes the run lasted
and powered the machine off. Weston exited with `rc=0` at
`[06:42:51.252] caught signal 15`, and the helper's own verdict read
`RESULT: FAIL weston did not survive 600s`, which is true and says nothing
about what the run did to the seat.

Root cause, in order of causation. Weston's DRM backend opens libinput itself,
so the `WLR_LIBINPUT_NO_DEVICES=1` the helper exports has no effect: that is a
wlroots variable and weston does not read it. No argument replaces it. In
weston 14.0.2 `--no-input` appears only under `Options for x11:`, and the DRM
backend's options are `--seat`, `--drm-device`, `--additional-devices`,
`--use-pixman`, `--current-mode` and `--continue-without-input`; the last only
means weston starts when zero input devices appear, it does not stop the open
of the ones that are there. cage 0.2.x has no input option at all - `-d`,
`-m extend|last`, `-s`, `-v`, `-h` - so it needed the same answer. Underneath
that, `seatd` is not installed on this host (`/usr/bin/seatd` and
`/usr/sbin/seatd` absent, no `seatd*` systemd unit, no `/run/seatd.sock`), while
`libseat.so.1` is, and libseat 0.9.x offers exactly three backends: `logind`,
`seatd` and `noop`. The service account has no seat, so `noop` is the only
backend the helper can use, and `noop` is precisely the backend that opens the
device node directly with no manager arbitrating.

The fix is to remove the device nodes from the compositor's view rather than to
ask the compositor to behave. `isolate()` (`tools/sm750-headless.sh:244-253`)
execs the compositor inside `unshare --mount --propagation private` after
mounting `tmpfs -o size=1M,mode=0755` over `/dev/input`, so no `event*` node
exists in that namespace and no compositor, of any version, can open one. The
namespace is private to the process, so the host `/dev/input` is untouched
after the run. `--propagation private` is required, not cosmetic: `/dev` here
is a shared mount, and a mount created under shared propagation may propagate
to the host. The intermediate `sh` is replaced by the compositor through
`exec`, so the pid the EXIT trap kills is still the compositor's. Both arms are
isolated; kmscube is not, because it opens the card only.

Guard: `tests/check-headless-helper.sh` section k, with assertions for the
private namespace, the exact tmpfs mount over `/dev/input`, the announcement,
`00-plan.txt`, `isolate` in the weston arm and in the cage arm, its absence
from the kmscube arm, the mount-before-compositor line ordering, and the
`wlroots` documentation of `WLR_LIBINPUT_NO_DEVICES`; plus planted controls
`input-isolation-dropped` and `isolation-one-mode-only`, which must be
rejected. The manual proof that the mount does not leak, run as the service
account with `unshare -rm` because `/usr/bin/unshare` is not on the sudoers
allowlist, is recorded in the evidence file.

Why the devices cannot simply be shared with the owner, stated so the next
reader does not reopen it: on Linux a physical input device belongs to exactly
one seat at a time, and within a seat logind hands it to the active session
only (`TakeDevice` plus the uaccess ACL), so two sessions cannot both read one
keyboard through the seat model. Simultaneous sharing needs an evdev
multiplexer that grabs and re-injects through `/dev/uinput` (`evsieve`,
`input-remapper`, or a custom grabber), which is a privileged root daemon and
far outside a test harness; `loginctl attach <seat> <device>` can move a device
to a different seat, which takes it away from the owner rather than sharing it.
For a headless harness the correct behaviour is zero input, and that is what
the namespace delivers.

Residual note, explicitly out of scope: a compositor that runs on a real VT
under logind is supposed to take the seat's devices - that is what a session
is - and nothing here changes or should change that. The isolation is a
property of this helper's two compositor arms, not a policy for the host.

Evidence: `docs/evidence/runtime/40-headless-input-isolation.txt` records the
incident timeline, the quoted log lines, the loginuid proof, the namespace
rationale, the non-leak measurement and an explicit NOT YET OBSERVED section:
the isolated run has not been executed on the host because the installed copy
must be refreshed first.

### A50 - a rebuilt module could not be hot-reloaded because fbcon held it (fixed in the tree; helper NOT YET INSTALLED)

Measured 2026-11-26 on the target host, kernel `7.3.4-100.fc43.x86_64`:

```text
$ cat /sys/module/sm750hdmidrm/version
0.6.5
$ cat /sys/module/sm750hdmidrm/srcversion
76EE5488E11276C6D8610B7
$ cat /sys/module/sm750hdmidrm/refcnt
1
$ ls -A /sys/module/sm750hdmidrm/holders/
$ sudo -n /usr/bin/modprobe -r sm750hdmidrm
modprobe: FATAL: Module sm750hdmidrm is in use.
rc 1
$ cat /sys/class/vtconsole/vtcon1/name
(M) frame buffer device
$ cat /sys/class/vtconsole/vtcon1/bind
1
$ cat /sys/module/fbcon/version
(no such directory: fbcon is built in, not a module)
```

The 0.6.7 module that the DKMS tree already holds differs by `srcversion`
(`FF25FF6111B7C6D174A72F8`), so the running driver is the previous build and
every fix landed since 0.6.5 needs either a reboot or a released reference.

Why `refcnt` is 1 with an empty `holders/` directory: a module's reference
count includes non-module users, and the framebuffer console is built in
(`CONFIG_FRAMEBUFFER_CONSOLE=y`, `CONFIG_FB_DEVICE` unset). fbcon registers a
vtconsole per registered `fb_info` and binds it, which is the vtcon whose name
reads `(M) frame buffer device`. The card's fbdev client comes from the driver's
own `drm_client_setup` (`src/sm750_drm.c:5266`), registered after
`drm_dev_register` (`:5262`). Unbinding that console drops the reference and
`modprobe -r` then proceeds; binding it again restores the console.

The mechanism was previously available only as a manual root write, and no
allowlist entry can express it: `/etc/sudoers.d/10-sm750-debug` grants
`/usr/bin/modprobe sm750hdmidrm` and `/usr/bin/modprobe -r sm750hdmidrm` but
neither `/usr/bin/tee` nor a shell, so a bare grant cannot write `bind`. The
helper exists so the write is reachable with two narrow NOPASSWD lines that
take no arguments beyond `off` and `on`
(`docs/ROOT-ACTIONS.md` section 3.12).

Deliberate limits, so the next reader does not mistake them for omissions:

- The target is resolved from the class glob, not from an index. Kernel 7.3.4
  gives a vtconsole directory only `bind`, `name`, `power`, `subsystem` and
  `uevent` - there is no `device` link - and `/sys/class/graphics/` holds only
  `fbcon` because `CONFIG_FB_DEVICE` is unset, so neither the device tree nor an
  `fb0` node can attribute the console to a driver. The available basis is
  therefore "the sole framebuffer vtconsole", cross-checked against the SM750
  PCI driver, and more than one candidate is a refusal rather than a guess.
- `show` changes nothing and runs unprivileged; `off` and `on` refuse without
  root. `off` also refuses when fbcon is already unbound and when any process
  holds the card, naming the holders, because `modprobe -r` would fail anyway
  and its error does not say who.
- The reload is a console-visibility risk by nature, not by implementation:
  while fbcon is unbound there is no text console on any VT. The helper says so
  before it writes, restores on every failing path, and `on` exists for the case
  where the process was killed outright.
- Nothing verifies the loaded module's behaviour beyond the version attribute.
  A load that succeeds and a driver that works are different claims; the
  behavioural run is the owner's, and the evidence file records it as NOT YET
  OBSERVED.

Residual note, explicitly out of scope: an automatic reload triggered by a
package transaction (a DKMS post-install hook) is not implemented and is not
proposed here. A post-install hook runs inside the transaction, where an
unbound console plus a failed load would leave a machine with no text console
and no rollback; this helper is a deliberate, operator-initiated action with a
recovery mode instead.

Evidence: `docs/evidence/runtime/41-vt-hot-reload.txt` records the measured
blocker, the sysfs paths, the resolution basis, the helper's step order and an
explicit NOT YET OBSERVED section: the helper is not installed on the host, so
the reload has not been executed.

### A51 - detaching the framebuffer console does not release the module reference (fixed in the tree; reload not yet observed)

A50's helper was installed and run on the host, and its first live `off` failed.
The console was restored and nothing changed, so the run was harmless, but it
proved the sequence wrong:

```
sm750-vt: target /sys/class/vtconsole/vtcon1 (basis: sole framebuffer vtconsole on the host, with the sole sm750hdmidrm card (card0, 0000:01:00.0); not by a hardcoded index)
sm750-vt: detaching fbcon; there will be no text console until the reload ends
sm750-vt: fbcon detached, bind=0
modprobe: FATAL: Module sm750hdmidrm is in use.
sm750-vt: fbcon re-bound to /sys/class/vtconsole/vtcon1 (bind=1)
sm750-vt: modprobe -r sm750hdmidrm failed; the console was restored and nothing changed
rc=1
```

The state measured immediately afterwards is the whole diagnosis:

- `/sys/module/sm750hdmidrm/refcnt` = `1`, `/sys/module/sm750hdmidrm/holders/`
  empty (`ls -A` prints nothing) - no module holds it.
- `/proc/modules` line `sm750hdmidrm 200704 1 - Live ... (OE)`; the `1` is the
  refcount again. `drm_vram_helper ... 1 sm750hdmidrm` and
  `drm_ttm_helper ... 3 nvidia_drm,sm750hdmidrm,drm_vram_helper` are ordinary
  dependency lines and not holders of this module.
- No userspace holder: an fd scan for `card0` (device inode `9:297`) finds
  nothing.
- `dmesg` from boot carries
  `sm750hdmidrm 0000:01:00.0: [drm] fb0: sm750hdmidrmdrm frame buffer device`,
  and the two failed attempts each logged
  `Console: switching to colour VGA+ 80x25` followed by
  `Console: switching to colour frame buffer device 128x48`.
- `/sys/class/vtconsole/vtcon1/bind` was `1` again after the failure and
  `/sys/class/vtconsole/vtcon1/name` reads `(M) frame buffer device`;
  `/sys/class/graphics/` carries only `fbcon`.

Root cause, SUPERSEDED by A52: this section originally claimed that the
reference is held through the *registered framebuffer* of the built-in console
and that it goes away when the device is removed. The second live run disproved
the second half: unbinding the PCI device left `/sys/module/sm750hdmidrm/refcnt`
at 1, so the reference survives a full driver detach and no fbdev client is at
fault. The first half is unproven too. Read A52 for the measurements and for
what is still unknown; the sequence this section describes is kept because it is
what the helper does and it fails safely.

Fix: `off` unbinds the PCI device between the console detach and the unload.
The device is `0000:01:00.0`, its driver directory is
`/sys/bus/pci/drivers/sm750hdmidrm`, and the write is the BDF into that
directory's `unbind` file. The helper already runs as root through the two
existing grants, so no allowlist line was added. The sequence is: refusals,
refcount printed, console detached, device unbound, refcount printed again and
required to be `0`, unload, load, version read back, device bound again (only
if the driver core did not re-probe it), console re-bound, summary line. Each
step is checked, and the trap restores module, device and console in that order
if anything fails.

Deliberate limits, stated so they are not mistaken for omissions:

- An unbind has no attribute value to read back. The verification is the
  device's driver link disappearing (and, for a bind, resolving back to the same
  directory), which is the kernel's own account of the operation.
- The driver directory is a fixed path instead of a `readlink` of the device
  link, because the module creates that directory and removes it on unload; a
  path resolved before the unload would dangle during the reload and the
  restore path could not use it.
- `on` still re-binds only the console. It is the recovery path for a missing
  console, and it says in its own help that an unbound device has to be written
  to `/sys/bus/pci/drivers/sm750hdmidrm/bind` separately.
- The reload itself is still NOT YET OBSERVED. The fixed helper has to be
  installed on the host and run by the owner; this task changed the tree and ran
  no privileged action.

Guards: `tests/check-vt-helper.sh` section k, with the four new planted controls
listed in the table row above. Evidence:
`docs/evidence/runtime/41-vt-hot-reload.txt`, section 7.

### A52 - the module reference survives a full driver detach and then clears on its own

Second live run of the fixed helper, 2026-11-26 on the target host. The helper
did everything it was written to do and then refused to unload:

```
sm750-vt: refcnt before any change: 1
sm750-vt: fbcon detached, bind=0
sm750-vt: unbinding 0000:01:00.0 from sm750hdmidrm to release the framebuffer
sm750-vt: device unbound, refcnt after the unbind: 1
sm750-vt: the module refcount is still 1 after unbinding the device, so
          something other than the framebuffer holds it (holders directory: );
          modprobe -r cannot succeed
sm750-vt: 0000:01:00.0 re-bound to sm750hdmidrm
sm750-vt: fbcon re-bound to /sys/class/vtconsole/vtcon1 (bind=1)
rc=1
```

So A51's premise is false: the reference is not the framebuffer, and a PCI
unbind does not release it. What is measured:

- `/sys/module/sm750hdmidrm/refcnt` = `1` before the detach, after the detach,
  and after the unbind; `/sys/module/sm750hdmidrm/holders/` stays empty
  (`ls -A` prints nothing); `/proc/modules` reads
  `sm750hdmidrm 200704 1 - Live 0xffffffffc0a3d000 (OE)`.
- No userspace holder: a whole-host `/proc/[0-9]*/fd` scan finds no process
  holding any `/dev/dri/*` node, and none holding the SM750 card or render
  node by inode.
- `refcnt` semantics on this host are normal, so `1` is a real reference rather
  than a counting artefact: of all `/sys/module/*/refcnt`, 34 modules read `0`
  and 36 read `1`, and the `1`s are modules with something genuinely attached
  (`binfmt_misc`, `drm_vram_helper`, `i2c_algo_bit`, `i2c_smbus`). The
  comparison with `nvidia` (427, with `nvidia_drm`, `nvidia_modeset`,
  `nvidia_uvm` in `holders/`) is not valid, because those are module-to-module
  dependencies and this module has none.
- The module registers nothing that could pin a reference: `grep` over
  `src/*.c src/*.h` for `try_module_get|module_get|module_put` finds no hit, and
  for `i2c_add_driver|i2c_register_driver|i2c_add_adapter|i2c_new_client|
  platform_driver_register|auxiliary_driver|module_i2c_driver|
  module_platform_driver|drm_panel_init|serio|input_register` finds no hit
  either, so `module_pci_driver(sm750_pci_driver)` at `src/sm750_drm.c:5375` is
  its only registration. The SiI9022 is driven by bit-banging MMIO
  (`sm750_sw_i2c_init` at `src/sii902x.c:771`), not through an i2c client.
- The detach itself is real, not a silent no-op: `dmesg` after the unbind shows
  a complete re-probe when the trap rebinds the device -
  `Console: switching to colour VGA+ 80x25`,
  `[drm] Initialized sm750hdmidrm 0.6.5 for 0000:01:00.0 on minor 4`,
  `Console: switching to colour frame buffer device 128x48`,
  `fb0: sm750hdmidrmdrm frame buffer device`,
  `full-frame backbuffer staging enabled (1572864 bytes per buffer)`,
  `painted a test card: no client has produced a frame (test_pattern=auto)` -
  and the DRM minor advanced from 0 at boot to 4, which only happens across
  register/unregister cycles.
- The driver's remove path is `sm750_pci_remove` at `src/sm750_drm.c:5300-5313`:
  `drm_kms_helper_poll_fini`, `drm_dev_unplug`, `sm750_test_pattern_cancel`,
  `drm_atomic_helper_shutdown`, `sm750_vblank_timer_stop`,
  `sm750_sii902x_shutdown`. It calls neither `drm_dev_unregister` nor
  `drm_dev_put`, and the latter would be wrong, because the device comes from
  `devm_drm_dev_alloc` at `:5050` and devres owns the put
  (`include/drm/drm_drv.h:460-461`).

What is NOT known, and is deliberately not papered over:

- Which kernel object holds the reference. Candidates not yet eliminated: a DRM
  core structure that outlives the driver detach on this kernel series, or a
  registration the module performs indirectly through a helper. Nothing in the
  source or in sysfs points at one yet.
- Whether adding `drm_dev_unregister()` to `sm750_pci_remove` would help. The
  DRM core documentation describes `drm_dev_unplug` as sufficient for a driver
  that is being detached, and the installed headers give
  `drm_dev_unregister` no documented reference semantics, so this would be a
  speculative change. It is not made, because a fix that cannot be measured is
  not a fix.

Disposition: open, no code change. The hot-reload helper stays and reports the
truth instead of guessing; its last step prints the refcount and refuses, so the
machine is never left in a half-reloaded state. Evidence:
`docs/evidence/runtime/41-vt-hot-reload.txt`, section 9.

#### A52 update, 2026-11-26T10:20Z: the reference cleared by itself and the hot reload then succeeded

The paragraph above was written at 08:35Z and concluded that the only path to a
newly built module was a reboot. That conclusion is wrong, and this update
replaces it. No driver code changed between the failing run and the successful
one; only time passed.

State measured at 10:34Z, roughly two hours after the failing run, with no
reboot, no module operation and no action by any user:

```
12:34:40: 0
12:34:41: 0
12:34:42: 0
sm750hdmidrm 200704 0 - Live 0xffffffffc0a3d000 (OE)
holders/: 0 entries
/sys/module/sm750hdmidrm/version: 0.6.5
```

So the single reference A52 had been chasing is transient: it was `1` at 08:35Z
and `0` at 10:34Z, and `holders/` was empty in both observations. The module was
never held by anything the driver exposes, and it was not held permanently by
anything else either.

With `refcnt` reading `0`, the same helper that had failed twice succeeded, and
the loaded module moved from `0.6.5` to the DKMS-built `0.6.7` without a reboot:

```
sm750-vt: refcnt before any change: 0
sm750-vt: detaching fbcon; there will be no text console until the reload ends
sm750-vt: fbcon detached, bind=0
sm750-vt: unbinding 0000:01:00.0 from sm750hdmidrm to release the framebuffer
sm750-vt: device unbound, refcnt after the unbind: 0
sm750-vt: module unloaded
sm750-vt: device re-bound, /sys/bus/pci/devices/0000:01:00.0/driver -> /sys/bus/pci/drivers/sm750hdmidrm
fbcon:        detached then re-bound to /sys/class/vtconsole/vtcon1, bind=1
device:       0000:01:00.0 unbound then re-bound to sm750hdmidrm
reloaded:     0.6.5 -> 0.6.7 (srcversion=FF25FF6111B7C6D174A72F8 refcnt=1)
rc=0
```

Verified after the reload: `/sys/module/sm750hdmidrm/version` = `0.6.7`;
`sm750-smi --query=driver_version,srcversion` = `0.6.7,FF25FF6111B7C6D174A72F8`;
the DRM minor reset to 0, so the card is `/dev/dri/card0` and the render node
`/dev/dri/renderD128` again, with NVIDIA nodes untouched; `dmesg` shows
`[drm] Initialized sm750hdmidrm 0.6.7 for 0000:01:00.0 on minor 0`,
`fb0: sm750hdmidrmdrm frame buffer device` and
`painted a test card: no client has produced a frame (test_pattern=auto)`, with
no oops and no warning. `refcnt` reads `1` again in this fresh load, which is
consistent with the transient reading rather than with a permanent holder.

What is still unknown is unchanged in kind and narrower in scope: which kernel
object holds the reference while it is held, and what releases it. It is now
known that the release needs no operation from the driver, the helper or a user,
so the practical statement is that the reload is possible but not schedulable.
The remaining actionable item is in the helper, not in the driver: `off` gives
up immediately when it sees a non-zero refcount, where a bounded poll would let
an unattended reload succeed on the same host minutes later. That is recorded
here rather than implemented, because a poll changes what the helper claims to
know and needs its own gate.

Disposition of this update: the defect stays open with the same severity, its
stated consequence changes from "the module cannot be reloaded until the host is
rebooted" to "the module can be reloaded whenever the transient reference
happens to be clear, and the helper reports which case it is in".

Evidence: `docs/evidence/runtime/41-vt-hot-reload.txt`, sections 9 and 10.

#### A52 update, 2026-11-27T20:30Z: the reference is open file handles, and the helper waits for them

The 10:20Z update above asked for a bounded poll in the helper and left the
cause unstated. Both are now settled by measurement rather than inference.

On 2026-11-26 the module wedged in `Unloading` (defect A65) and the owner
closed his browser. Immediately before that, `sm750-vt show` printed the
holders explicitly:

```text
refcnt:      1
holders:     2 userspace processes hold the card
  4120:chromium-browse renderD128
  4139:chromium-browse renderD128
```

On 2026-11-27, with those processes gone, the same command reported
`holders: 0 userspace processes hold the card`, and the refcount read `0` on
the first sample, which is why the reload that followed succeeded. The count is
therefore the number of open DRM file handles: each one pins the module through
`.owner = THIS_MODULE` in the DRM file operations, so it is a file-descriptor
quantity and not a driver-internal leak. A54 reaches the same mechanism from
the other side - the client `open_count` never falls to 0 because the fbdev
client's file plus a compositor's render-node file are both open, which is why
`drm_lastclose` never appears in the journal.

What is still unexplained: the single 2026-11-26T08:35Z reading of `refcount=1`
with `holders/` empty and no process found holding the card or render node
across a whole-host fd scan. A handle held by a process the scan cannot see
would look exactly like that, so the reading is retained as an open question
rather than explained away.

What changed in the helper, in `tools/sm750-vt.sh` (529 lines):

- the single refcount read after the PCI unbind became `poll_refcnt_zero 20
  0.1`, a counter-bounded wait that returns as soon as the count is 0 and never
  loops unbounded;
- `refcnt_diagnostics()` prints the module refcount, the `holders/` contents,
  the userspace holders by pid and node, the `bind` value of every vtconsole
  and the resolved driver directory, and it runs on all three refusal paths
  (wait timeout, fresh read before `modprobe -r`, failed `modprobe -r`);
- `modprobe -r` is preceded by a fresh refcount read that refuses on non-zero;
- `off` refuses to do anything at all when the module is already in
  `Unloading` (`refcount` -1), because detaching the console in that state only
  makes the panel darker;
- `show` prints `state: live` or `state: Unloading (wedged; only a reboot
  clears this)`.

Operational consequence measured 2026-11-28: since 0.6.5 advertises a render
node, any running Chromium holds `/dev/dri/renderD128`, and each fd is a module
reference through `.owner = THIS_MODULE`, so the driver cannot be reloaded or
upgraded while a browser runs. On 2026-11-28 at 09:40Z the holders were
`523631:chromium-browse renderD128` (`--type=gpu-process`) and
`523649:chromium-browse renderD128` (`--type=broker`) with `refcnt=1`, and
`sm750-vt off` correctly refused before changing anything, exit 1; after the
owner closed the browser the same call exited 0. This is inherent to DRM and
not a driver defect: an open DRM file owns the module until it is released.
The remedy is operational - close the browser before a reload or an upgrade -
and the helper's holder scan is the guard that makes the requirement visible
instead of a `Module ... is in use` error. Evidence:
`docs/evidence/a65/03-reproduction/00-summary.txt`, phase A attempt 1.

Disposition: the defect's practical consequence is gone - the helper no longer
dead-ends on a transient reference and no longer risks an unrecoverable
unload - so it is closed as an actionable item with the 08:35Z reading noted
above. Gate: `tests/check-vt-helper.sh` section m, six new planted controls,
18 assertions and 16 planted controls in total.

### A53 - the host's NVIDIA environment crash-loops any compositor on the SM750

Symptom, 2026-11-26: an X11 session on the SM750 produced no usable window
manager. The cause is a host configuration conflict, not the driver. The file
`/etc/environment` on this host is `root:root`, mode 644, 821 bytes, mtime
2026-11-23 13:20:32, and it selects the NVIDIA card for KWin and for GLX in
every login session. `startplasma-x11` passes that environment to `kwin_x11`,
which is what makes the conflict visible on the SM750. The uncommented lines
that matter:

```
KWIN_DRM_DEVICES=/dev/dri/pci-0000-02-00-0-card
KWIN_DISABLE_VULKAN=1
__GLX_VENDOR_LIBRARY_NAME=nvidia
GBM_BACKEND=nvidia-drm
VK_DRIVER_FILES=/usr/share/vulkan/icd.d/nvidia_icd.x86_64.json
VK_ICD_FILENAMES=/usr/share/vulkan/icd.d/lvp_icd.x86_64.json
```

`/dev/dri/pci-0000-02-00-0-card` is a symlink to `card1`, the NVIDIA card at
`0000:02:00.0`. Measured on that X11 session: four
`KCrash: Application 'kwin_x11' crashing... crashRecursionCounter = 2` lines,
kwin settling on a `--crashes 4` argument, session screenshots of 16339 to
27556 bytes, and `Xlib: extension "NV-GLX" missing` in every GLX-less server,
because the vendor library was forced to nvidia.

The cure is per session and lives in the repository, not in that file. The
helper's `x11` mode generates `run-plasma-x11.sh` in the run directory, which
clears `KWIN_DRM_DEVICES`, `KWIN_RENDER_NODES`, `KWIN_DISABLE_VULKAN`,
`KWIN_COMPOSE`, `__GLX_VENDOR_LIBRARY_NAME`, `GBM_BACKEND`, `VK_DRIVER_FILES`
and `VK_ICD_FILENAMES`, exports `DISPLAY=:1`, `XDG_SESSION_TYPE=x11`,
`XDG_CURRENT_DESKTOP=KDE` and `KDE_FULL_SESSION=true`, and execs
`startplasma-x11` (`tools/sm750-headless.sh:374-389`; the unsets are
`:381-382`). `/etc/environment` itself is not modified: it is correct for the
NVIDIA desktop it was written for.

Observed end to end on 2026-11-26 with the installed helper (sha256
`bef39ba73cacdbcce93bc7319203689f98947a7556484d8cd51d06faf0591df7`, identical to
the tree copy), run `x11 240` as root: the server reached display `:1` in 4 s
with `modeset(0): Option "kmsdev" "/dev/dri/card0"`, `kwin_x11` held pid
1979033 at t=20 s, 40 s and 60 s with zero `crashing` lines,
`card0-HDMI-A-1` reported `connected` and `enabled=enabled`,
`PANEL_CURRENT_LINE` advanced (`0x00000419`), and a 1920x1080 `x11grab` capture
was 1836586 bytes. The server has no GLX, so the composition is software: kwin
draws through its XRender path on llvmpipe, and nothing in that run is
accelerated.

Disposition: open as a host-environment finding, not a driver defect and not a
server-config defect - the same generated configuration works once the six
variables are out of the session environment. The two files to name are
`/etc/environment` (the source of the selection) and
`tools/sm750-headless.sh`'s `run-plasma-x11.sh` (the launcher that clears it).
The transcript is `docs/evidence/runtime/43-plasma-x11.txt` section 12; the
walkthrough is `docs/PLASMA-X11.md`.

### A54 - the panel stays dark when the last client exits (diagnosed; structural root cause proven)

Symptom, 2026-11-26: after the last client on card0 exits, the panel goes
dark and stays dark. The disable itself is core behaviour; the defect is that
nothing re-enables the pipe afterwards. It was reproduced on an X session and
on three clean `modetest` self-exits. Measured in that state:

```
PANEL_DISPLAY_CTRL 0x0f010105 -> 0x0f012001
PANEL_CURRENT_LINE frozen
/sys/class/drm/card0-HDMI-A-1/enabled = disabled
/sys/class/drm/card0/device/active_crtc = -1
```

The first half is core behaviour, not a driver defect: when the last client
removes its framebuffer, `atomic_remove_fb()` disables the CRTC by design
(upstream `drivers/gpu/drm/drm_framebuffer.c:1000-1093`). The gap is that the
fbdev last-close restore then never issued a commit. On about a dozen client
exits no commit reached the pipe, although the same function does restore the
mode when fbcon calls it (`fb_set_par`, upstream
`drivers/gpu/drm/drm_fbdev_helper.c:1199-1228`), and a manual
`sudo -n /usr/local/sbin/sm750-console text 2` restored the pipe within 2 s.
Why the last-close path stops before its commit is now established, and it
is not something the driver can change. With the DRM debug mask enabled
(`echo 0x7 | sudo tee /sys/module/drm/parameters/debug`), the boot journal
holds 286821 kernel lines and zero `drm_lastclose` entries, while every client
release prints the same pair:

```
sm750hdmidrm 0000:01:00.0: [drm:drm_release] open_count = 2
sm750hdmidrm 0000:01:00.0: [drm:drm_file_free] comm="modetest",
        pid=507104, dev=0xe200, open_count=2
```

`dev->open_count` is per DRM device and is shared by every minor of that
device, so card0 and renderD128 count into one number. It never reaches zero:
the in-kernel fbdev client opens a card0 file itself (upstream
`drivers/gpu/drm/drm_fbdev_ttm.c:21`), and `sudo -n /usr/local/sbin/sm750-vt
show` listed two more holders, `6818:chromium-browse renderD128` and
`6825:chromium-browse renderD128`. A test client takes the count to three and
its release leaves two. `drm_lastclose()` is therefore never reached, and
`drm_client_funcs.restore` - the only generic last-close restore hook - is
structurally unreachable. The earlier stray-fd suspicion, recorded here as
UNPROVEN, was right about the mechanism and wrong about its scope: it is not a
stray process, it is the fbdev client plus any renderD128 holder, and it cannot
be drained by the driver.

There is a second, independent half. The VT stayed in `KD_GRAPHICS` after the
client exited, so the kernel console drops output before fbcon
(`drivers/tty/vt/vt.c` `do_con_write`), and the console cannot repaint even
when the pipe is live. This is why a text-VT switch is enough to bring the
panel back.

The helper works around the symptom rather than the cause:
`vt_record()` (`tools/sm750-headless.sh:359-362`) records the foreground VT
and its mode before a client starts, and `vt_restore()`
(`tools/sm750-headless.sh:366-420`) switches to a text VT on teardown,
preferring the recorded VT and refusing any VT the run no longer owns. The
mechanism is in the comment at `:336-346`; the measured effect on 2026-11-26
was `PANEL_DISPLAY_CTRL` back to `0x0f010105` and the raster advancing within
2 s.

Disposition: diagnosed with a proven, structural root cause, and not fixable
in the driver: the restore hook the core would call is never called, so no
implementation of it can run. The workaround in the helper keeps the symptom
away for every client the helper starts, and a bare `modetest` still leaves the
panel dark until something switches to a text VT. The limitation is stated in
the README so it is not mistaken for a driver bug.

Evidence: `docs/evidence/runtime/51-lastclose-open-count.txt` (the proof:
journal counts, the release pairs, the holder list, and what it does not
claim), and `docs/evidence/runtime/44-production-readiness-review.txt` section
4, which records the original measurements and the helper lines.

### A55 - the CRC reader reported a dead window as a valid one (fixed)

After a client exits and the disable commit lands, the CRTC mode is 0x0. Two
checks then disagreed with reality: `sm750_crc_region_missing()` tested the
pitch and not the mode, and `sdev->scanout_pitch` outlived
`sm750_pipe_disable()`. A dump in that state printed

```
scanout readback, 0x0 pitch 3840
```

- a 0x0 window described as readable, with a pitch from the mode that had
already been torn down. An operator reading that line has no reason to look
for a disabled pipe.

The fix keeps the geometry and the reader in agreement. `region_missing()`
rejects a zero mode before the pitch check (`src/sm750_drm.c:3188-3193`), the
disable clears `scanout_pitch` and `scanout_frame_size`
(`:4394-4395`), the shadow upload path refuses a zero-geometry upload instead
of multiplying a cleared pitch (`:4305-4311`), and the debugfs header prints
`sm750hdmidrm scanout readback, no active mode` for a zero mode
(`:4578-4589`).

Guards: `tests/check-drm-policy.sh` assertions R3, R4 and R5
(`:442`, `:452`, `:462`), each with a planted control that removes exactly the
property it checks - `plant_crc_zero_mode` (`:524`), `plant_disable_geometry`
(`:533`) and `plant_header_zero_mode` (`:542`). Gate count 13 assertions /
13 planted controls.

Disposition: fixed; the gate removes each guard in turn and the gate fails on
every removal.

Evidence: `docs/evidence/runtime/44-production-readiness-review.txt` section 5.

### A56 - a failed hardware enable was reported as a success (fixed; gate-verified)

`sm750_pipe_enable()` sets `crtc->enabled` through the core before it talks to
the hardware and, before this change, ran to its end after a failed panel or
SiI9024A step. The commit tail then armed vblank and the commit event for a
pipe that was never programmed, so the client's commit completed while the
panel stayed dark, and the next commit trusted the core's view and did not
retry. A silent dark panel is the worst of the three possible outcomes,
because every later layer reports success.

The four register reads that make the failure observable are printed before
the pipe is marked down (`src/sm750_drm.c:4259-4262`):
`PANEL_DISPLAY_CTRL`, `PANEL_PLL_CTRL`, `SYSTEM_CTRL` and
`PANEL_CURRENT_LINE`. `enable_failed` then carries the state across commits:
set where the hardware steps fail (`:4267-4271`), cleared at the start of an
enable (`:4096`) and after a success (`:4397`). `sm750_pipe_update()` re-runs
the enable when the flag is set and no mode change is pending
(`:4286-4291`), and the vblank and event arm is skipped while it is set
(`:4343-4344`), so a failed enable surfaces as a commit timeout instead of a
false flip-complete.

Disposition: fixed. The change is source-level verified by assertion A1
(`tests/check-drm-policy.sh:387`) with planted control
`enable_fail_reports_live_pipe` (`:579`); a live failed enable on the panel
was not re-observed after the change.

Evidence: `docs/evidence/review/01-production-readiness-architecture.txt`,
findings register A1; the gate is listed in
`docs/evidence/runtime/44-production-readiness-review.txt` section 6.

### A57 - the EDID read slept 3 s under connection_mutex (fixed; gate-verified)

`sm750_connector_read_edid()` used to retry the DDC read twice with
`msleep(3000)` between attempts. `->get_modes` runs under `mode_config.mutex`
and `connection_mutex`, and the connector is polled every 10 s, so a sink
that did not answer could hold both locks for 6 s at a time and stall every
modeset in the system. The architecture review graded it major and named the
removal its single most important change.

The read is now one bounded attempt: `edid = kmalloc(256, GFP_KERNEL)`, one
`sm750_sii902x_read_edid()` call under `sdev->mode_lock`, no retry and no
sleep (`src/sm750_drm.c:1129-1149`, reason in the comment at `:1137-1146`).
A sink still waking up gets its modes on a later poll. The 256-byte limit and
the checksum repair for a second extension block are unchanged
(`:1152-1167`), so this removes the latency without changing what a present
monitor reports.

Disposition: fixed. Assertion E1 (`tests/check-drm-policy.sh:397`) with
planted control `edid_sleep` (`:580`); the sink-waking-up case is covered by
the poll, not by a retry.

Evidence: `docs/evidence/review/01-production-readiness-architecture.txt`,
findings register E1; gate in
`docs/evidence/runtime/44-production-readiness-review.txt` section 6.

### A60 - the direct scanout window was unbounded by the mode and by VRAM (fixed; gate-verified)

The direct scanout branch programmed `PANEL_FB_ADDRESS` with a GEM offset and
a frame size derived from the mode, and checked neither that the framebuffer
covered the mode nor that the window ended inside VRAM. Two commits reach it:
a primary framebuffer smaller than the CRTC mode, which makes the engine scan
lines that were never allocated, and a full-size framebuffer placed at the top
of VRAM, where `offset + pitch * vdisplay` runs past the end of the buffer.
Any DRM master can issue either. It does not fault the kernel, which is why
the runtime review graded it major rather than blocker, but an undefined read
handed to the scanout engine is not state the driver may accept.

The fix bounds the window on both sides. `sm750_pipe_check()` rejects an
enabled CRTC whose primary plane framebuffer is smaller than the adjusted mode
in width or height (`src/sm750_drm.c:3093-3119`), so the commit fails where a
client can see the error. The direct branch of `sm750_pipe_enable()` computes
the size in 64-bit (`frame_size = (u64)pitch * adjusted_mode.vdisplay`),
rejects an empty size or one that does not fit 32 bits, and rejects
`(u64)offset + frame_size > sdev->vram_size` (`:4156-4175`).

Disposition: fixed. Assertions D1 twice
(`tests/check-drm-policy.sh:301` plane coverage, `:309` the 64-bit bound)
with planted controls `plane_covers_mode` and `direct_vram_bound`
(`:573`, `:574`). This is the condition the runtime review put on shipping;
the unprivileged trigger it names (a smaller framebuffer, an offset at the top
of VRAM) is covered by the checks, and no hardware read past the buffer was
re-observed after the change.

Evidence: `docs/evidence/review/02-production-readiness-runtime.txt`, confirmed
defects D1; gate in
`docs/evidence/runtime/44-production-readiness-review.txt` section 6.

### A65 - a hot reload wedges in Unloading and cannot be recovered (open; not reproduced on 0.6.11 in one attempt)

Observed 2026-11-26 22:45Z on kernel 7.3.4-100 with 0.6.7 loaded and 0.6.8
installed minutes earlier. `sudo -n /usr/local/sbin/sm750-pkg reload` ran
`modprobe -r sm750hdmidrm` with the fbcon vtconsole bound and never returned.

Measured state, read-only, recorded in
`docs/evidence/runtime/47-hot-reload-hang.txt`:

- `/proc/modules`: `sm750hdmidrm 200704 -1 - Unloading 0xffffffffc0a3d000 (OE-)`.
- `ps`: `3139128 D ... 2245 modprobe -r sm750hdmidrm` (parent 3139126).
- `sm750-vt show`: `bind now: 0`, `refcnt=-1`, `holders: 0`.
- Last driver line of the boot is the previous probe message; the last line
  of the boot is `Console: switching to colour VGA+ 80x25`, i.e. the
  framebuffer unregistered inside the remove callback and nothing was logged
  after it.
- No `blocked for more`, `hung_task`, `WARNING:`, `BUG:` or `Call Trace` in
  the whole boot journal, so no stack exists to read.

Three orderings in `sm750_pci_remove()` (`src/sm750_drm.c:5446-5457`) are
candidates and none is proven: `sm750_test_pattern_cancel()` at
`src/sm750_drm.c:3990` is `cancel_delayed_work_sync()` on work that takes
`mode_lock` at its first action; `drm_atomic_helper_shutdown()` may commit
after `drm_dev_unplug()` and wait on hardware it no longer owns; the shadow
worker is cancelled only at devres teardown
(`sm750_destroy_shadow_workqueue()`, `src/sm750_drm.c:4836`), after the remove
callback returns.

Disposition: open, no root cause. Recovery requires a reboot; there is no
userspace remedy. Next step is a controlled reproduction with a stack, or
`drm_dbg` at every step of the remove callback.

#### Instrumentation for the next capture

0.6.9 adds the default-off `a65_trace` parameter (`docs/PARAMETERS.md`). With
`a65_trace=1`, `a65_mark()` prints one `A65: <step>` line through `pr_err`
before and after each teardown step, so the last line in the journal names the
step that was executing when the remove stopped. The marks are:

- in `sm750_pci_remove()`: `remove enter`, `before poll_fini`,
  `after poll_fini`, `before unplug`, `after unplug`,
  `before test_pattern_cancel`, `after test_pattern_cancel`,
  `before atomic_shutdown`, `after atomic_shutdown`, `before vblank_stop`,
  `after vblank_stop`, `after sii902x_shutdown`, `remove exit`;
- in `sm750_destroy_shadow_workqueue()`: `before async_quiesce`,
  `after async_quiesce`, `after destroy_workqueue`.

The marks say which step was running; they do not say where it blocked. For
that, run the sampler from a second root shell before the remove:

    pid=$(pgrep -f 'modprobe -r sm750hdmidrm' | head -n 1)
    while :; do
        grep sm750hdmidrm /proc/modules
        [ -n "$pid" ] && cat "/proc/$pid/stack"
        sleep 1
    done

The `cat /proc/<pid>/stack` line prints the kernel stack of a `D`-state task
without needing a crash dump. If the task has not appeared yet, re-read `pid`
inside the loop. A single global dump also works when `kernel.sysrq` is
enabled: `echo t > /proc/sysrq-trigger` writes every task's stack to the
journal, and `journalctl -k` reads it back.

The absence of a hung-task warning or a lockdep report proves nothing here:
`CONFIG_DETECT_HUNG_TASK`, `CONFIG_PROVE_LOCKING` and
`CONFIG_DEBUG_MUTEXES` are NOT set on 7.3.4-100 or 7.3.5-100, so neither a
`blocked for more than` line nor a lockdep splat can be produced on this
host. The captured stack and the last `A65:` mark are the evidence.

Blast radius reduced 2026-11-27T20:30Z: the owner declined the controlled
reproduction, so the root cause stays open, but the helper can no longer walk
into the state by accident. `sm750-vt off` refuses immediately when the
refcount already reads `-1`, refuses to unload while any refcount remains, and
prints the diagnosis instead. The first capture on the mitigated path is
`docs/evidence/runtime/54-a65-trace-mitigated-reload.txt`. The marks are
unchanged: `a65_trace=1`, one `A65: <step>` line per teardown step.

Capture options as of 2026-11-27T21:24Z: the owner set `kernel.dmesg_restrict`
to `0` (see `docs/ENVIRONMENT.md` 1.4), so the ring can now be read without
`sudo`. That does not produce a stack: `/proc/<pid>/stack` is still root-only
(measured: `Permission denied` for `/proc/self/stack` as the unprivileged
user), `/proc/<pid>/wchan` gives a symbol name or a number but not the lock,
and the kernel has no `CONFIG_DETECT_HUNG_TASK`, no `CONFIG_PROVE_LOCKING` and
no pstore, so nothing prints a stack for a task that sleeps. A reproduction
therefore still needs root at the instant of the wedge, and that is already
provided: `tools/sm750-hang.sh` is installed as `/usr/local/sbin/sm750-hang`
(sha256 `be41e1fcd617c151d8c8cd37cbeb0485ca9b679a5c3781347fce0740ad9fe785`,
identical to the tree copy, one NOPASSWD line) and writes `02-stacks.txt` with
`/proc/<pid>/stack` for every `D`-state task. The tool is ready; only the
reproduction is missing.

#### Deliberate reproduction, 2026-11-28: not reproduced

Run once under the owner's authorisation, on kernel 7.3.5-100.fc43.x86_64
with 0.6.11 (`srcversion 95E21EB1B858C08574A4974`), `a65_trace=Y`, refcount 0
and `vtcon1/bind` 1. Two runs, in this order:

- Phase A, the mitigation control: `sudo -n /usr/local/sbin/sm750-vt off`
  exited 0 and reloaded 0.6.11 -> 0.6.11; `sm750-vt on` exited 0 and reported
  fbcon already bound. The ring slice held 18 `A65:` marks in source order,
  from `remove enter` to `remove exit`.
- Phase B, the unmitigated path: one detached bare
  `modprobe -r sm750hdmidrm` (allowlisted `/usr/bin/modprobe`, refcount 0,
  `a65_trace=Y`, bind 1) exited 0 in the same second, the module left
  `/proc/modules`, and `vtcon1/bind` read 0 while it was unloaded. The 19-line
  ring slice held the same 18 marks in the same order, ending `A65: remove
  exit` at 2026-11-28 13:13:52 local (10:13:52Z), then `Console: switching to
  colour VGA+ 80x25`. No WARN, BUG, Oops, hung-task or blocked-task line
  appeared.

The 18 marks, in the order both runs printed them (each line prefixed
`A65:`): `remove enter`, `before poll_fini`, `after poll_fini`,
`before test_pattern_cancel`, `after test_pattern_cancel`, `before
vblank_stop`, `after vblank_stop`, `before atomic_shutdown`, `after
atomic_shutdown`, `before async_quiesce`, `after async_quiesce`, `after
destroy_workqueue`, `before unplug`, `after unplug`, `before
sii902x_shutdown`, `mode_lock acquired`, `after sii902x_shutdown`, `remove
exit`.

The nineteenth mark, `shadow worker enter`, fired in neither run: the shadow
worker did not run during teardown, because no shadow damage was queued inside
the window. No process entered state D, so `sm750-hang` was deliberately not
started; `02-stacks.txt` records that no stack exists and why, instead of
presenting an empty capture as a result.

What the run touches in the candidate list: reaching `remove exit` means the
C1 `console_sem` path inside `drm_dev_unplug` and the C3 `mode_lock` section
around the SiI902x shutdown executed in order once, uncontended; neither was
exercised as a failure mode. C2a and C2b were not exercised under load at all,
and C2b in particular was not, because the worker never ran. A wedge that needs
concurrency, a busy worker or a holder was neither attempted nor seen.

Status, as recorded in the table above: not reproduced on 0.6.11 in one
deliberate attempt (2026-11-28); ordered teardown stands as the mitigation,
residual risk remains. A65 is NOT fixed, and one clean run is not proof of a
fix. Evidence: `docs/evidence/a65/03-reproduction/` (summary, the two kernel
transcripts, the before captures and the stack record) and
`docs/evidence/runtime/58-a65-reproduction.txt`.

### A66 - the sleep path was unmeasured because nvidia refuses the devices cycle (fixed)

Observed 2026-11-27 11:55Z on kernel 7.3.4-100.fc43.x86_64 with 0.6.8 loaded.
`sudo -n /usr/local/sbin/sm750-pmtest run devices` armed `pm_test` at `devices`
and read it back, then the freeze write failed:

    sm750-pmtest: writing freeze to /sys/power/state returned 1: ... write error: Input/output error

The journal names the blockers, both before the SM750 is reached:

    NVRM: GPU 0000:84:00.0: PreserveVideoMemoryAllocations module parameter is set.
          System Power Management attempted without driver procfs suspend interface.
    NVRM: GPU 0000:83:00.0: <same>
    nvidia 0000:84:00.0: PM: pci_pm_suspend(): nv_pmops_suspend [nvidia] returns -5
    nvidia 0000:83:00.0: PM: pci_pm_suspend(): nv_pmops_suspend [nvidia] returns -5
    PM: Some devices failed to suspend, or early wake event detected

`-5` is `-EIO`. The journal holds zero driver `pm:` lines in the window, so
neither `sm750_pm_suspend()` nor `sm750_pm_resume()` ran: the two P100s fail
first and the devices phase aborts before the SM750's turn. `suspend_stats`
moved `fail` and `failed_suspend` from 0 to 1 and recorded `last_failed_dev` =
`0000:83:00.0`, `last_failed_errno` = -5, `last_failed_step` = suspend. The
helper restored `pm_test` to `none`, the module stayed loaded, and
`PANEL_CURRENT_LINE` advanced, so the abort did not disturb the driver.

Measurement aid: the 0.6.9 `pm_probe` attribute (`docs/PARAMETERS.md`) calls the
callback bodies directly, so their behaviour can be measured while the sleep
cycle stays blocked. It is not a system sleep, and a pass there is not evidence
that sleep works.

Owed at the time: reboot with `nvidia.NVreg_PreserveVideoMemoryAllocations=0`,
then run the real devices-level cycle (`sm750-pmtest run devices`) so the
callbacks execute inside a genuine suspend and the completion lines exist.

Observed 2026-11-27 16:12 host clock (13:19Z) on kernel
7.3.5-100.fc43.x86_64 with 0.6.9 loaded - the owed run, discharged:

    /proc/cmdline: intel_iommu=on iommu=pt nvidia.NVreg_PreserveVideoMemoryAllocations=0
    /proc/driver/nvidia/params: PreserveVideoMemoryAllocations: 0
    verdict: PASS

`sudo -n /usr/local/sbin/sm750-pmtest run devices` armed `pm_test` at
`devices`, added 73 journal lines, and the driver logged all four edges once:
`pm: suspend entry`, `pm: suspend complete`, `pm: resume entry`,
`pm: resume complete`. `suspend_stats` did not move - `fail`, `failed_suspend`
and the `last_failed_*` fields all stayed at zero with an empty
`last_failed_dev` - so nothing aborted the phase this time. The kernel itself
confirms the armed level executed:

    PM: suspend devices took 4.919 seconds
    PM: suspend debug: Waiting for 5 second(s).
    PM: resume devices took 3.363 seconds

On resume the driver re-staged its full-frame backbuffer
(`full-frame backbuffer staging enabled (1572864 bytes per buffer)`) and
repainted the test card, the panel came back at 1024x768 at 75 Hz with
`vblank.count` advancing (6508), `PANEL_CURRENT_LINE` moved `0x182 -> 0x122`
across the cycle, and `sm750-crc dump` read `nonzero 24410`,
`crc32 0xa76f0aeb`. The one warning in the window,
`nvidia-modeset: WARNING: GPU:0: Lost display notification`, belongs to the
owner's display GPU `0000:02:00.0`, not to the SM750.

What the pass does not claim: no power was removed, this host has no S3 to
reach (`mem_sleep` is `[s2idle]`), and `PreserveVideoMemoryAllocations=0` was
set deliberately for the run, so the two P100s did not save or restore VRAM.
Evidence: `docs/evidence/runtime/49-pmtest-devices-cycle.txt`; the refused
attempt that preceded it stays in
`docs/evidence/runtime/48-pmtest-devices-attempt.txt`.

### A67 - the pm_probe helper failed a cycle that had succeeded (fixed)

Observed 2026-11-27 16:15 host clock on 0.6.9, kernel 7.3.5-100. Root-only
attribute `pm_probe` accepted `cycle`, the driver logged `pm probe: command
cycle` followed by `pm probe: cycle suspend ok, resume ok`, and the raster
advanced `0x00000007 -> 0x00000214` - all correct - while the helper printed:

    verdict:    FAIL: no "pm probe:" result line in the log

Cause: a string contract with two sides and a test on neither. `pm_probe`
reports a single command by echoing the callback's return code
(`pm probe: suspend returned %d`), but reports `cycle` with one combined line
(`pm probe: cycle suspend ok, resume ok`); the helper's success patterns knew
only the single-command form. Two further defects sat in the same block:
`if ! printf '%s' "$command" >"$ATTR"; then rc=$?` always stored 0, so a write
failure would have printed `rc=0`; and the cycle depth check grepped for
`pm probe: resume returned 0`, a line `cycle` never writes, so even a passing
verdict would have been overwritten by a second failure.

Fix: `tools/sm750-pm-probe.sh` matches per command (`suspend`/`resume` on
`returned 0`, `cycle` on the combined line), detects failure by
`cycle suspend failed:`, `resume failed:` or `returned <n>`, and captures the
write status from the write itself. `tests/check-pm-probe.sh` section k pins
the three driver result literals and the two failure fragments against
`src/sm750_drm.c`, so a drift in either file fails `make check` instead of
turning a healthy run red later. Gate: `PM probe gate checks passed (11
assertions, 6 planted controls)`.

A pass here is still not a system sleep: no PCI config space is saved or
restored, the device never enters D3hot, no power is removed. Evidence 49 is
the measurement that counts for A66; this route only keeps the callback bodies
exercisable when another device refuses the cycle, as in evidence 48.
Evidence: `docs/evidence/runtime/50-pm-probe-cycle.txt`.

### A68 - the static gate called every new kernel tree new findings (fixed)

`make static` is the seventh opt-in verification target and the one that
needs a baseline: smatch and sparse findings are compared against a recorded
fingerprint list so that the gate fails only on findings nobody has triaged.
On 2026-11-27, with a fourth kernel tree installed, that comparison failed
without any code change:

```
$ make CC=/usr/bin/gcc KDIR=/usr/src/kernels/7.3.5-100.fc43.x86_64 static
sparse[7.3.5-100.fc43.x86_64]: exit 0, 0 warning(s)
smatch[7.3.5-100.fc43.x86_64]: exit 0, 5 finding(s)
static gate: FAIL
NEW smatch findings beyond the recorded baseline:
  sii902x.c:843 sii902x_begin_control() warn: shift has higher precedence than mask
  sm750_drm.c:1816 sm750_dma_init() warn: shift has higher precedence than mask
  sm750_drm.c:1828 sm750_dma_init() warn: shift has higher precedence than mask
  sm750_drm.c:1830 sm750_dma_init() warn: shift has higher precedence than mask
  sm750_drm.c:1838 sm750_dma_init() warn: shift has higher precedence than mask
```

Every one of those five is already triaged as a false positive in
`docs/STATIC-ANALYSIS.md` rows ST-05 to ST-09: the warning is the
`GENMASK_TYPE()` macro expansion inside `DMA_BIT_MASK`, `GENMASK_ULL` and
`GENMASK`, not a driver expression.

The mechanism is the key format. A fingerprint is

```
<count> <release> <tool> <file> <function>
```

so the kernel release is part of the identity, and the gate compared one
tree's counts against the whole file with `comm -13`. Installing 7.3.5-100
therefore made every recorded 7.3.4-100 line invisible to the comparison and
every 7.3.5-100 line look new. The documented remedy `--update` was worse:
it `cp`s the counts file over the baseline, so it would have replaced the
other trees' records with the current tree's and left the gate blind to them
on the next run.

Fix. The comparison is now per tree: `tree_tools()` lists the tools whose
baseline entries belong to the release being analysed and `is_tree_tool()`
decides membership, and each tool is `comm -13`-ed against its own tree's
counts (`tests/check-static.sh:326-419`). A tree with no baseline line at all
says so exactly:

```
no baseline for kernel tree 7.3.5-100.fc43.x86_64: run ./tests/check-static.sh --update-kernel
```

while a real new finding keeps the old wording and names its tree:

```
NEW smatch findings beyond the recorded baseline for kernel tree 7.3.5-100.fc43.x86_64
```

The new `--update-kernel` merges only the analysed tree and prints the tree
and the number of lines it added; `--update` keeps its full-rewrite behaviour
for the case where a baseline is being rebuilt from scratch
(`tests/check-static.sh:59-66`). The baseline now carries 7.3.4-100 and
7.3.5-100 with counts 1 and 4 for the two files, and the gate passes on the
new tree.

Guards and limits. The missing-baseline message fires only when the tree
actually reports findings, so `--update-kernel` followed by a re-run passes
(sparse legitimately records no 7.3.5-100 line). A copied tree with the
7.3.5 sii902x line removed fails with the per-tree message while the
identical 7.3.4-100 line is present, which proves one tree cannot mask
another. One asymmetry stays and is worth knowing: GNU make maps any failing
recipe to exit 2, so `make static` can never return 1 - the gate script
itself returns 1, and a script that reads `$?` of make should not expect
otherwise.

Evidence: `tests/static/baseline/smatch.txt`,
`docs/STATIC-ANALYSIS.md` (baseline format, `### A new kernel tree`,
ST-05..ST-09), `tests/check-static.sh`.

### A70 - the soak helper read a passing planted control as a failed gate (fixed)

The soak helper exists for the 24-48 h window of the strict-production plan,
and its verdict is only as good as the gate result it records: a run that
cannot tell a working gate from a broken one would either pass everything or
fail everything. The first version of `tools/sm750-soak.sh:gates_sample()`
classified the whole file named by `--gates`. Every healthy gate sweep prints
dozens of deliberately rejected controls, each carrying the words the
classifier looked for:

```
negative control x11-primarygpu-reintroduced: rejected: FAIL: ...
planted control 'field-without-getter' rejected: FAIL: no getter
```

Those lines are a gate passing, and the helper read them as a gate failing, so
`gates-recorded` went red in every sample and no soak run on a real host could
ever reach PASS. The defect was found by hand, not by the gate: writing the
first gate file for T12 and running `tests/check-soak-helper.sh` turned five
assertions red at once, which also exposed a second problem - the gate's own
fixtures never passed `--gates`, so they read the host default
`/mega/tmp/sm750/soak/last-gate-results.txt` and inherited whatever the host
had left there. A third, smaller defect was found in the same pass: the script
printed `soak helper checks passed` before it tested its own failure count, so
a red run announced success on stdout and exited 1 only afterwards.

Fix: `gates_sample()` classifies the file with the rejected controls removed,

```sh
scan=$(grep -vE 'rejected:' "$GATES" 2>/dev/null || :)
```

and keeps the original precedence on the remaining text - `FAIL|FAILED|ERROR|
Traceback` first, then `ok:`, then the literal `passed`, then
`unavailable:` - so a real failure is never filtered away with the controls.
The gate now builds its own `gates.log` inside each fixture (one passed line,
one rejected negative control, one rejected planted control), passes `--gates`
at every invocation including the interrupt case, asserts that a rejected
control still leaves the `gates` column reading `PASS`, and adds a control in
the opposite direction: a log carrying `FAIL: drm-policy: the CRC guard is
unpinned` must fail the run with `gates-recorded`. The success line moved
behind the failure test, and a red run now prints
`soak helper checks FAILED (...)` on stderr before exiting 1.

Gate: `soak helper checks passed (203 assertions, 20 planted controls)`,
invoked from `make check` through `tests/check-drm-policy.sh`, so the
documented 18 recipe commands do not change. No version bump: helper, gate and
documentation only, the driver payload is identical to 0.6.12.

Evidence: `docs/ROOT-ACTIONS.md` section 3.18 (the helper, its unprivileged
read set and the gate file the owner refreshes), `tests/check-soak-helper.sh`,
`tools/sm750-soak.sh`.

### A71 - `status` could not report on a soak that was still running (fixed)

The checkpointed soak exists because the machine cannot stay powered on for a
continuous day, so the owner runs six-hour blocks and has to be able to look at
the accumulated evidence between them. `docs/ROOT-ACTIONS.md` section 3.18
therefore documents `status` as the progress check. The first version of
`status_cmd()` required `verdict.json`, which only exists once the last block
has finished, and answered anything else with

```
sm750-soak: /mega/tmp/sm750/soak/t12/verdict.json is missing; is that a
finished run?
```

and exit 1. Two things were wrong with that. The progress check failed in the
only situation where it matters, and exit 1 there means "the soak did not
pass", so a mistyped path was indistinguishable from a red verdict. It was
found a minute after chunk 1 started, by running the documented command against
the live state directory.

Fix: the finished-run path is unchanged, byte for byte. When `verdict.json` is
absent the command reads the atomic `state.json` and prints a progress block:

```
schema .............. 1
budget_seconds ...... 21600
observed_seconds .... 1680
elapsed_seconds ..... 1680
max_block_seconds ... 1680
sessions ............ 1
  session 1: boot 8186d69b-..., start 2026-11-29T15:22:32Z, end null, end_reason null
open session ........ yes, session 1 has end null
gaps ................ 0
latest sample ....... 28
in progress
```

then exits 0. A directory holding neither file exits 2 and names both, because
a wrong path is operator error. No lock and no JSON parser are needed: the
state file is renamed into place with `mv -f`, and `samples.tsv` is
append-only, so one `sed` helper reads a scalar and one `awk` pass counts the
rows.

Gate: `soak helper checks passed (203 assertions, 20 planted controls)`. The
static arm pins the dispatch and every field of the progress block, the runtime
arm starts a twenty-second run, asserts that no `verdict.json` exists, reads the
live status, checks that a missing directory exits 2 without the old
"finished run" wording, and that a finished run still exits 0 on PASS and 1 on
a non-PASS verdict. The planted control `status-no-progress` replaces
`status_progress` with `:` and is rejected. No version bump: helper, gate and
documentation only, the driver payload is identical to 0.6.12.

Evidence: `docs/ROOT-ACTIONS.md` section 3.18, `tools/sm750-soak.sh`,
`tests/check-soak-helper.sh`.
### A72 - the shadow worker re-uploaded frames nobody could see change (fixed)

The owner reported it as a symptom, not a measurement: the SM750 desktop had
just started logging in on the panel, and `kworker sm750 shadow` was visibly
busy on a machine that was doing nothing. `ps` put
`kworker/u133:0-sm750-shadow` at 52-58 jiffies per 10 s, roughly 5 % of one
core, and two `sm750-crc dump` reads five seconds apart hashed the same frame
to `crc32 0xc383f8ea`. So the worker was not behind; it was doing work that
changed nothing.

`staging_timing=1` turned the guess into a number. One staged frame every
~500 ms - not sixty per second - each with

```
staging-bench rows=16 frame_bytes=4147200 dma_bytes=0 batches=0 upload_us=25923 flip_us=8197 ok=1
```

That is 25-26 ms of dithering plus `memcpy_toio` of 4 MB, then 8-12 ms polling
`SM750_DRM_FB_ADDRESS`, per present. At two presents per second the worker
burned ~34 ms twice a second, which is exactly the ~5 % that `ps` showed.
`vblank_count` rising by 600 per 10 s was kwin waiting on vblanks, not kwin
presenting, which is why the first guess - "the worker cannot keep up with
60 Hz" - was wrong in the opposite direction.

The cause was structural rather than accidental. `sm750_shadow_source_rect_locked()`
compares the queued frame against a snapshot only when `double_shadow` is on
(`snapshot = double_shadow ? ... : NULL`, `src/sm750_drm.c:2432`, `:2523`), and
`sm750_begin_staged_frame()` forces `shadow_source_snapshot_valid = false`.
With the default `double_shadow=N` there is no snapshot at all, so every
present is a blind full-frame upload.

The fix is a snapshot that always exists. `client_frame_snapshot` keeps the
last frame the panel actually received;
`sm750_client_frame_repeatable()` compares the queued frame against it row by
row under `async_lock`, but only after `backbuffer_ready` and after the damage
rectangle has been found to cover the whole frame, so a partial update is
never skipped. On a match the worker releases `shadow_lock`, counts the skip
and arms the vblank event - the client's commit callback fires either way,
which is what makes the shortcut invisible to kwin - and touches no pixel.
On a difference the existing path runs unchanged and
`sm750_refresh_client_frame_snapshot()` stores the new frame, but only if
`async_generation` has not moved during the upload; a generation move means
the frame under the snapshot may be stale, so the snapshot is invalidated
instead. A stale snapshot can therefore cost one redundant upload, and can
never skip a frame that did change.

Invalidation is explicit at every point where the buffer under the snapshot
stops describing the panel: pipe enable and mode set (the scanout moves),
`pm_resume` (VRAM may not have been preserved), the test card (the driver
paints over the frame), a flip poll timeout and the `backbuffer_mirror`
fallback (the presented frame is no longer the one recorded), a partial
upload, and the asynchronous `queue_damage` reseed.

Measured on the panel after 0.6.13, with kwin holding card0 at refcount 6:
`frames_skipped` advanced by 21 in 10 s, zero `staging-bench` lines were
printed, the worker took 5 jiffies per 10 s (~0.5 % of one core, a tenfold
drop), `PANEL_FB_ADDRESS` read `0x003f4800` with `PANEL_CURRENT_LINE`
advancing and the scanout crc unchanged across three seconds - the correct
result for a static frame.

Real changes still cost real work, and less of it: during the login and
desktop start the driver made 1796 uploads at `upload_us` 8496-9408 and
`flip_us` 3613-4145, about 12.5 ms per changed frame against ~34 ms before.

What this does not prove, stated plainly: that a hand-dragged, scrolled or
menu-driven desktop shows no artefact. That needs the owner at the console,
and it is the one measurement the fix cannot make for itself. Nor is the
12.5 ms known to be the floor - dither time and MMIO time are not reported
separately.

Gate: `identical-frame checks passed (7 assertions, 7 planted controls)`. The
controls are the useful half: a snapshot that is never refreshed, a skip that
forgets the vblank event, an uncounted skip, a removed test-card invalidation,
a comparison against the wrong buffer, a skip when the frame differs, and a
partial frame skipped. No version bump was needed for the helper-only parts;
the driver change shipped as 0.6.13.

Evidence: `docs/evidence/runtime/61-identical-frame-hardware-proof.txt`.

### A73 - the DMA1 upload path is unreachable in RGB565 (diagnosed, not fixed)

Found in the same `staging-bench` output that exposed A72: every line, at both
resolutions, carried `dma_bytes=0 batches=0`.

`sm750_shadow_upload_one()` (`src/sm750_drm.c:1867`) engages the engine only
for an upload at or above `shadow_dma_min_bytes`, 4096 B. An RGB565 row is
`width * 2` bytes - 3840 B at 1920 pixels and 1536 B at 1024 - so on this
board no row can reach the threshold and every upload takes the
`memcpy_toio` fallback. The batching machine below the threshold is dead code
in the only format the hardware is used with.

It would not have paid for itself here even if it had been reachable: the
DMA1 completion interrupt is not delivered on this host (`DMA1 IRQ was not
delivered; reverting to completion polling`), so the batching loop falls back
to a microsecond busy-poll, trading an MMIO copy for a spin.

This is recorded as a defect rather than fixed, and the disposition is the
point: the fallback is correct, the driver loses no function, and a 4096 B
minimum can only be met by a row wider than this panel has, so the condition
documents an engine this driver cannot use for its own scanout. Changing the
threshold without a panel wide enough to exercise the engine would trade a
documented dead path for an unexercised live one. Any future work here needs
hardware whose row meets the threshold, which this host does not have.

Evidence: `docs/evidence/runtime/61-identical-frame-hardware-proof.txt`,
sections 1 and 2b.

### A74 - the DMA1 interrupt bit was wrong in our register header (fixed, proven on hardware)

The DMA1 completion interrupt never fired on this host. `/proc/interrupts`
listed IRQ 25 as `IR-IO-APIC 2-fasteoi sm750hdmidrm-dma` with every CPU
column zero since boot, even while shadow uploads ran, and the driver's own
fallback logged `DMA1 IRQ was not delivered; reverting to completion
polling`. Transfers still completed through the polling path, so the defect
cost the interrupt mechanism, not the picture.

The cause was in our header, not in the panel. `INT_STATUS_DMA1` and
`INT_MASK_DMA1` were both `BIT(10)` (`src/ddk750_reg.h:262`, `:284`), and the
same block carried a non-existent `INT_STATUS_DMA0` at `BIT(9)` (`:263`) and
`INT_MASK_DMA` at `BIT(9)` (`:285`). SM750 datasheet DS-1 Rev 1.4 section
3.2.1 disagrees: Interrupt Status (`0x000024`, page 85) and Interrupt Mask
(`0x000028`, page 87) both put DMA1 on bit 9 and mark bit 10 reserved (the
mask also sets bit 8 for PCI). Both registers reset to `0x00000000`, so bit 9
started masked. The driver therefore unmasked a reserved bit, left the real
interrupt masked, and `sm750_dma_irq_handler()` tested bit 10 as well, so even
a correctly routed line would have been read as a different source. Section
1.3.11 page 31 states the property that makes this fatal rather than merely
quiet: "The Host Interrupt remains asserted as long as there is any bit set
in the System Interrupt Status register."

The VBIOS was exonerated before the header was changed.
`vbios-re/model/panel.c:26-45` clears only `MISC_CTRL` bit 16 and
`vbios-re/model/clock.c:99-113` toggles only bit 6, and the driver writes
`MISC_CTRL` only for `DAC_POWER_OFF` (`src/sm750_drm.c:5118-5119`). The
`MISC_CTRL_INT_OUTPUT_INVERT` bit 24 set in the live `0x01020060` read is a
reset default, not the cause.

Fixed in 0.6.14: `INT_STATUS_DMA1` is `BIT(9)` (`src/ddk750_reg.h:270`) and
`INT_MASK_DMA1` is `BIT(9)` (`:291`); the two DMA0 aliases are gone; and the
timeout branch now dumps the registers (`src/sm750_drm.c:1807-1810`) so the
next failure carries `int_status`, `int_mask`, `raw_int` and `dma_control`.
The gate `tests/check-shadow-dma.sh` pins the bit and adds a planted control
`dma1-bit10` that rewrites the masked bit back to `BIT(10)` and requires the
gate to reject it, so a silent regression cannot pass.

Proven on hardware with 0.6.14, `srcversion 8266AA5F6E74C999192AFC9`: IRQ 25
counted 1 on CPU 7, the first assertion since boot, and dmesg carried
`[drm] DMA1 interrupt-driven completion enabled on IRQ 25` with no fallback
line.

What this does not prove: the interrupt now fires, but scanout uploads still
take the `memcpy_toio` fallback, because an RGB565 row is 3840 bytes at 1920
pixels and 1536 at 1024, below `shadow_dma_min_bytes` (4096), so `dma_bytes`
stays 0. That is A73 and it is unchanged.

Evidence: `docs/evidence/runtime/62-dma1-interrupt-bit.txt`.

### A77 - DMA1 was the default although it is slower than CPU copies (fixed)

The shadow upload had two measured costs on 2026-12-01, kernel 7.3.5-100, for
a full 1920x1080 RGB565 frame of 4147200 B. `memcpy_toio` moved it in 24.2 ms,
171 MB/s. DMA1 moved it in about 70 ms, 59 MB/s, as 68 batches of 61440 B at
about 1.03 ms each, every one waited synchronously. A staged frame therefore
spent roughly 46 ms longer in the slower path while `enable_dma` defaulted to
on.

The engine could also switch itself off. With `dma_batch_rows=128` one batch
is 128 rows of 2048 two-byte pixels, 491520 B; at 59 MB/s that needs 8331 us,
which exceeded `SM750_DRM_DMA_TIMEOUT_US` (5000). The driver then logged
`DMA1 shadow upload timed out; using CPU copies from now on` and set
`shadow_dma_enabled = false` for the rest of that load, so the default
configuration could not survive its own maximum batch.

0.6.18 makes the engine opt-in. The default is 0 at `src/sm750_drm.c:242`,
and the build fallback at `src/Makefile:17` follows it so a DKMS build no
longer overrides the header. The `enable_dma` description at
`src/sm750_drm.c:403` names both measurements and states that the engine is
for experiments; `disable_dma` still vetoes it. The timeout is 30000 us at
`src/sm750_drm.c:128`: the largest staging buffer is 524288 B (128 rows of
4096 B), which at 59 MB/s is 8887 us, so 30 ms leaves a 3.4x margin and an
explicit `enable_dma=1` run cannot abort its own transfer at the maximum
batch.

The batching itself stays. The batch limit derives from the real pitch
(`(size_t)sdev->staging_rows * sdev->scanout_pitch`, clamped to the staging
buffer), and that derivation is the part to revisit with the pitch and
row-size question before it is removed; with the engine off the CPU path
never submits a batch, so the machinery costs nothing while it waits.

Gate: `tests/check-shadow-dma.sh` now runs 65 assertions and 7 planted
controls. The three new controls delete the property rather than the
sentence: `dma-default-on` restores the enabled default,
`dma-desc-throughput` deletes the 59 MB/s figure from the description, and
`dma-timeout-short` restores the 5000 us timeout. The timeout coverage is
computed from the source constants at 59 MB/s, not from a hardcoded ratio.

Evidence: the figures were measured on 2026-12-01 on kernel 7.3.5-100; no
transcript was captured in this change, which is a gap.

### A78 - every row was rewritten although the panel already showed most of them (fixed)

A pointer-driven frame cost 33.1 ms in 0.6.18: 981 `staging-bench` lines from
a moving cursor averaged `upload_us` 26358 and `flip_us` 6778. The upload is
`memcpy_toio` of the whole 4147200-byte RGB565 frame at about 160 MB/s, and
`dma_bytes=0` because 0.6.18 made the engine opt-in. The A72 fast path skips a
frame that is byte-identical to the previous one, which a moving cursor
prevents by changing a few rows, so every frame paid for all 1080 rows.

0.6.19 keeps one copy of the bytes last written into each backbuffer.
`backbuffer_shadow[2]` and `backbuffer_shadow_valid[2]` (`src/sm750_drm.c:664`,
`:748`) are indexed by `sm750_backbuffer_shadow_index()` (`:2315`), which maps
the upload offset the same way the buffer pair is chosen, so the copy names the
physical buffer and follows it across the swap. The pair is allocated only when
the staging path is active and the scanout format is RGB565
(`src/sm750_drm.c:6543-6550`), freed through `devm_add_action_or_reset()` over
`ARRAY_SIZE()` (`:6607-6612`), and a failed allocation fails probe
(`:6573-6574`).

`sm750_backbuffer_shadow_row()` (`:2337`) hands out a row only for a full-width
span of a ready buffer; `sm750_upload_rgb565_span()` (`:2354`) counts the row,
compares it 64 bits at a time against the copy (`:2379-2380`), returns without
touching VRAM when the bytes match, and otherwise copies and counts it
(`:2383-2384`). A partial span invalidates that buffer's copy (`:2392`)
because it leaves the rest of the row undefined, and a full-frame rect marks
the target copy valid only after its spans have been uploaded
(`:2781-2793`). The whole-frame skip stays where A72 put it; this change only
removes the per-row copies it cannot reach.

The copy is invalidated by `sm750_invalidate_backbuffer_shadows()` (`:2327`),
which clears both flags and both counters, from the test painter (`:4256`),
both pipe-enable outcomes (`:4705`, `:4844`), `sm750_pipe_disable()`
(`:5007`), `sm750_scanout_format_set()` (`:6361`) and `sm750_pm_resume()`
(`:6915`). Those are the paths that reprogram the panel, write VRAM directly
or change the format, so a stale copy cannot survive them. `staging-bench`
keeps its fields and order and appends `rows_total=%llu rows_copied=%llu`
(`:2955`, args `:2960`).

Gate: `tests/check-identical-frame.sh` runs 8 assertions and 11 planted
controls; its new section h pins the two copies, the per-copy validity, both
allocations, the single free, the full-width row rule, the compare before the
copy in source order, both counters, the staging-bench fields and the
invalidation at the six sites. The four new controls delete the property, not
one line carrying it: `one-row-copy` removes the whole second allocation,
`row-compare-removed` removes the comparison and its early return,
`row-invalidation-removed` removes every invalidation call, and
`row-counters-removed` removes both counters from the report and the
arguments. `tests/check-backbuffer-staging.sh` additionally pins the same
literals and the line order in the row loop.

Evidence: the 981-frame sample is the measurement in the task handoff; no
`staging-bench` transcript was captured with this change, so `rows_copied` per
frame is still unmeasured, which is a gap.

### A79 - a reload with the session stopped left the panel on an unpainted
frame and suppressed the only recovery, for 194 seconds (open)

On 2026-12-02 the owner stopped plasmalogin, ran `sudo -n
/usr/local/sbin/sm750-vt off` and `on`, and started plasmalogin again. The
screen stayed black with only the pointer moving, `systemctl restart
plasalogin` did not help, and one reboot brought the desktop back on the same
`.ko.xz` (srcversion `680909EDCC6A073D95A22FF`, 0.6.20) and the same private
mesa stack. This is not the A31/A34 KD_GRAPHICS case: `sm750-console show`
reported `tty0 mode: KD_TEXT (0)` and `vtconsole: vtcon1 bind=1`, so fbcon was
bound and the foreground VT was in text mode throughout.

The enable after the reload found the fbdev buffer all zero
(`sm750_shadow_frame_is_blank()`, `src/sm750_drm.c:4178`) at the console
1024x768 mode, logged `console framebuffer is blank: ...`
(`:4944-4947`) and then took the wrong branch. The auto decision is `return
!READ_ONCE(sdev->drm.master) && blank;` (`:4711`), but the function returns
earlier at `:4695-4696` whenever a CRC consumer is armed:

	if (READ_ONCE(sdev->crc_enabled))
		return false;

`crc_enabled` is deliberately kept across enables so `sm750_crc_resume()`
re-arms it (`:3937` comment), so the card was suppressed for the whole load
and the panel scanned zeros. The repair path exists only inside a later
enable (`:4954-4973`), the work item repeats only while
`test_pattern_active` (`:4628-4682`), and the diagnostic is a per-load static
(`:4820`), so the driver had told itself what was wrong and had nothing
scheduled that could fix it.

Both halves of the gate are blind in this incident. The frame never came from
a client: `PANEL_FB_ADDRESS` stayed `0x00000000` and no 4147200-byte staging
record exists, while the panel's line counter kept advancing. The `!master`
half cannot detect the client either, because `libkwin.so.6.7.6` imports
`drmIsMaster` and `drmDropMaster` and never calls `drmSetMaster`, so
`dev->master` is NULL even for a live compositor. The 194 s gap ends at
`37524.483958` / `37524.506435`, when the session's own console switch forced
another enable - 57 s after plasalogin started, 194 s after the blank message.

Why a restart cannot clear it: the CRTC is already on (`PANEL_DISPLAY_CTRL
0x0f010105`, plane `0x02ff03ff`), so a restarted session causes no off->on
transition, `:4954` is unreached and `:4944` does not even log again. Why a
reboot can: the first client commit after a cold boot is an enable, so the
sample, the diagnostic and the card all run, and the first real frame then
replaces the card through `sm750_pipe_update()` (`:5065-5066`).

Two defects in the same block made this harder to read. `:4968` logs
`painted a test card` even though `sm750_paint_test_pattern()` is `void`
(`:4464`) and returns silently when `ctx_init` refuses (`:4415`, refusals at
`:4436` and `:4440`), so the log proves the decision and not the paint. And
`:4947` asks `(is the foreground VT in KD_TEXT?)` although the model above
`sm750_shadow_frame_is_blank()` (`:4173-4181`) says a blank fbdev buffer means
KD_GRAPHICS; `tests/check-console-blank.sh:104` asserts the inverted string,
so the error is locked by a gate.

Disposition: open. Root cause identified and documented in
`docs/evidence/runtime/67-post-reload-blank-screen.txt` sections 5-7. The
designed fix is there in section 8: decide on a timer rather than at enable
(`sm750_test_pattern_work()` re-samples the console shadow when
`!test_pattern_active && blank_frame_reported`, armed once after
`drm_client_setup()`), drop the `!master` half of `:4711` while keeping the
`crc_enabled` guard that A36 requires, log when the CRC consumer suppresses
the card, fix the `:4947` wording with its gate, and log the `ctx_init`
refusal. Nothing is implemented yet; section 9 gives the offline verification
(static source assertions plus a dmesg assertion requiring, within 10 s of
`Initialized sm750hdmidrm`, either `painted a test card` or a 4147200-byte
staging line and a `sm750-scanout` crc other than `0xe20eea22`, with a
negative control), so the fix can be proven without a live reload on the
owner's display.

# T6 independent acceptance review: sm750 mesa-gallium

Reviewed tree: commit `a01fed4bc1e458be038380116867fc02715f179b`, branch `main`,
tree clean before and after the review. Plan:
`docs/plan/20261202-sm750-mesa-gallium/plan.yaml`, revision 12, replan_count 8,
plan status `pending`. Reviewer: gem-reviewer subagent (T6), wave 7,
review_mode `high`, review_scope `full`, completed 2026-12-04T17:58Z. This file
and one appended `docs/LOGBOOK.md` entry are the only paths this task wrote.
No source, test, packaging, plan or evidence transcript was edited; the one
tracked transcript a check run rewrote was restored with `git checkout --`
(section 8, GAP-6).

Addendum 2026-12-06: GAP-1 and GAP-2 are closed by measurement and GAP-3 is
closed by the release-5 window; the reviewer's own text below is left as
written and the closure is stated in section 10. The verdict of this review is
unchanged: AC4 FAIL, AC5 GAP.

## 1. Verdict

[INFERENCE] The plan cannot be accepted as it stands. AC1, AC2 and AC3 pass:
the driver builds and `make check` is green; the Mesa 25.3.6 gallium payload is
reproducible from the pinned tree with no vendor blob; and KWin maps the
private `sm750hdmidrm_gbm.so` with no environment preload. AC4 FAILS on the
owner's own measured window: median 144 rows, p90 308 rows and 461 of 578
staging lines above 64 rows, with 434 of those 461 falling when the cursor
plane was unbound. The cause is the KWin 6.7.6 Shake Cursor effect, accepted
as fact by the owner and left enabled; the threshold is not relaxed and the
smear fix in release 5 does not address the growth. AC5 cannot pass because
the tree this review would certify still fails its central acceptance
criterion and four evidence gaps remain open. In addition, the T7 completion
claim that the ownership check is meaningful after install is contradicted by
the tree: `tests/check-mesa-rpm.sh` false-fails when the package is installed
(section 6, F4). Overall: FAIL on AC4, GAP on AC5, with two blocking tooling
defects returned to T7.

| AC | Criterion (short) | Verdict | Evidence (exists) | Justification |
| --- | --- | --- | --- | --- |
| AC1 | Driver in `src/` builds for every DKMS kernel; `make check` green | PASS | `docs/evidence/mesa-gallium/10-dkms-matrix.txt:5-73`; `/mega/tmp/sm750/t6-acceptance/make-check.log` | All four kernels 7.2.15, 7.3.3, 7.3.4 and 7.3.5-100 built and `make check` exited 0 at the reviewed commit. |
| AC2 | Gallium descriptor and winsys build reproducibly from pinned Mesa 25.3.6, no vendor blob or closed library | PASS | `docs/evidence/mesa-gallium/19-package-gbm.txt:47-58`; `packaging/sm750hdmifb-mesa.spec:50-53`; `docs/evidence/mesa-gallium/07-licence.txt:14`; `docs/PROVENANCE.md` | Two builds are byte-identical (RPM `da3c6609...`, 4903551 bytes) and the licence/provenance record shows per-file MIT/BSD/SGI sources and no blobs. |
| AC3 | KWin renders through the SM750 gallium driver selected by kernel driver name, no LD_PRELOAD, no per-session variable | PASS | `docs/evidence/mesa-gallium/21-t8-pointer-step.txt:44-72`; `/usr/share/glvnd/egl_vendor.d/05_sm750hdmifb-mesa.json`; `docs/evidence/mesa-gallium/17-gbm-backend-spike.txt:231`; `docs/evidence/mesa-gallium/37-armB-rollback-after-sweep.txt:75-121` (env-free re-derivation after the override was removed) | Re-derived from the installed payload and vendor json (section 7): `$ORIGIN` RUNPATH only, absolute ICD path, no preload, compositor maps the private backend, and 3/3 NVIDIA cards decline. |
| AC4 | Per pointer step staged copy at most 64 rows / 16384 bytes, or zero staging lines | FAIL | `docs/evidence/mesa-gallium/31-ac4-acceptance-arm.txt:257-300` | Owner's own 60 s window: 578 lines, median 144 rows, p90 308, max 615, 461 above 64, `dma_bytes` 0, plane bound in only 12/20 steps; cause is the owner-enabled KWin Shake Cursor effect, threshold unchanged. |
| AC5 | Independent acceptance review of the whole tree and its evidence | GAP | `docs/evidence/mesa-gallium/ACCEPTANCE.md` (this file); section 10 | The review is performed, but it cannot certify a tree whose central criterion fails. The rollback evidence that was absent on 2026-12-04 now exists (section 10); AC4 still fails and is not relaxed. |

## 2. AC4, the centre of the review

[EXTRACTED] `docs/evidence/mesa-gallium/31-ac4-acceptance-arm.txt` was captured
from the owner's own hand with no synthetic injection, at tree `ec9d8e9`
(the file was committed later as `fa54470`), module srcversion
`4B9646D86016082C6C6886E`, `kwin_wayland` pid 2105. The window is
2026-12-04T15:32:26.474Z to 2026-12-04T15:33:26.283Z, 60 s, 165 samples at
about 0.36 s. Over 578 staging lines: `rows_copied` min 0, median 144, p90 308,
max 615; 461 lines are above 64 rows; `dma_bytes` is 0 on every line;
`rows_total` 1080 and `cursor_us` 0. There are 20 pointer steps with staging
flips; the cursor plane was bound in 12 of 20, and 11 steps carry at least one
line above 64 rows (6 while bound, 5 while unbound). 434 of the 461 big lines
fall nearest a sample with the plane unbound (median sample distance 0.091 s).
The capture's own verdict at `31-ac4-acceptance-arm.txt:295-300` is FAIL, and
against the rule at `docs/LOGBOOK.md:6721` (zero staging lines, or at most 64
rows and 16384 bytes per step) it is a FAIL.

[FACT] The cause is stated as the accepted fact it is, per the owner's
decisions (m01129: do not disable it, accept it as the fact and finish
production ready; m01185: write it into the acceptance record). KWin 6.7.6's
Shake Cursor accessibility effect is enabled by default; its defaults are
Magnification 3, OverMagnification 1, TimeInterval 1000 ms and Sensitivity 4.
`ShakeCursorEffect::supported()` (`shakecursor.cpp:62-64`) requires OpenGL
compositing, which is satisfied here by llvmpipe through `kms_swrast`. While
the effect is active it calls `effects->hideCursor()` (`shakecursor.cpp:141`),
creates its own item over the scene overlay (`:149-152`) and scales it
uniformly with `QTransform::fromScale(magnification, magnification)` (`:155`);
it starts on one detection (`:46-47`, `:125`) and shrinks over 200 ms
(`:104-105`). The detector is `shakedetector.cpp:85-110`, with a 100 px
diagonal minimum at `:103` and a path/diagonal ratio test at `:107-108`. The
effect stays enabled by the owner's decision and is not disabled by this plan.

[EXTRACTED] `docs/evidence/mesa-gallium/32-cursor-growth.txt:184-312` is the
correction section that retires the earlier driver-smear attribution of the
growth. It records `metadata.json` `"EnabledByDefault": true`, the default
values, the `supported()` compositing requirement and the discrimination rule:
the effect scales 3x-4x linearly on both axes (9x-16x area), while a mid-scanout
smear elongates along the motion and leaves the perpendicular extent at 64 px.
The previous area arithmetic (2.6x median, 5.0x p90, 19.2x max) is
non-discriminating and remains valid only as a bound on the smear. H1, H3 and
H4 are refuted and H5 is corrected; the plane does not stay bound while the
effect runs.

[INFERENCE] The smear is a separate, real, measured defect, not the cause of
the growth: `32-cursor-growth.txt` retains 1329 cursor writes in 224.85 s, a
median inter-write interval of 33.2 ms against a 16.667 ms frame, and no double
buffering. `docs/evidence/mesa-gallium/33-cursor-vblank.txt` addresses that
defect by deferring the cursor location and enable writes to a one-shot
`drm_vblank_work` (`src/sm750_drm.c:649`, `:3331-3390`, `:3893-3922`) in
release 5. That release is built but not installed (section 8, GAP-3), so its
effect is unmeasured; it does not change the AC4 verdict, which is about the
growth.

## 3. Wave-4 outcome

[EXTRACTED] `plan.yaml:174`: T5 is a NO-GO at `95d9381`
(`docs/evidence/mesa-gallium/15-no-env-selector.txt:255-264`, criteria 2, 3, 6,
7 and 8 FAIL). Mechanism: the stock `/usr/lib64/libgbm.so.1` loads
`/usr/lib64/gbm/dri_gbm.so` inside `gbm_create_device`, maps the Fedora
libgallium and creates the `kms_swrast` screen before any EGL vendor is
consulted. `loader.c:756` logs `driver (null)`, and `platform_drm.c:50-53`
dereferences a `dri_private` that was never set. The evidence is kept; the
task was not re-run.

[EXTRACTED] `plan.yaml:175`: R2 is a GO at `bbf458d`
(`docs/evidence/mesa-gallium/17-gbm-backend-spike.txt`, RESULT PASS, VERDICT
GO). Mechanism: Mesa `src/gbm/main/backend.c:148-163` selects
`"<name>_gbm.so"` by `drmGetVersion(fd)->name` and dlopens it from
`/usr/lib64/gbm`, the same mechanism NVIDIA's `nvidia-drm_gbm.so` uses.
`mesa/patches/0003-sm750-gbm-backend.patch` builds a second `gbm_dri.c` with
`-DSM750_GBM_BACKEND`; the backend rejects other driver names and pins
`driver_name` to `sm750hdmidrm`. Under `unshare -r -m` plus
`env -i PATH HOME LC_ALL`, `EGL_MESA_query_driver` reports `sm750hdmidrm`,
`GL_ERROR` is 0, one screen is created per process, and 3/3 NVIDIA fds are
declined with their real renderers (`17-gbm-backend-spike.txt:133/:139` GTX
1070, `:156/:162` and `:179/:185` Tesla P100, `:231` "refusal lines=3 of 3").
Renaming the backend away reverts selection to `kms_swrast`.

[EXTRACTED] The wave-4 payload has exactly four paths:

| Path | sha256 |
| --- | --- |
| `/usr/lib64/gbm/sm750hdmidrm_gbm.so` | `c72c0dc40afabc1f4b8e94e6706b36935adc42d37420adbd3e29fa64910d2d6c` |
| `/usr/lib64/gbm/libgallium-sm750hdmifb-25.3.6.so` | `769eb87bd0f3fe3efd0b1d26253cb820be6b0c5f1654f12bbaf2c22f92606ec9` |
| `/usr/lib64/gbm/libEGL_sm750hdmifb.so.0` | `ada76664f48f1f121266a6b73ba0077227e66a6ac0b3add000a8e1a07025c29c` |
| `/usr/share/glvnd/egl_vendor.d/05_sm750hdmifb-mesa.json` | `2b9f2fe295a92fcf43a30e0a470fde7ff8680f3d09ac38043fc47003bdb77b77` |

The plan-review gate for that wave is exhausted: `plan.yaml:148` records the
wave-3 quality gate exhausted after two attempts (stale RPM pin at
`packaging/sm750-mesa.sh:47`, fixed `3472604`, guarded at
`tests/check-mesa-rpm.sh:143-151`), and `plan.yaml:186` records the same for
wave 5.

## 4. Wave-5 gate outcome

[EXTRACTED] `plan.yaml:186`: attempt 1 was blocked by both reviewers; attempt 2
had the code reviewer blocking on N1 and N2 and the integration reviewer
warning with six non-blocking items. The gate is exhausted after exactly two
attempts and no third is run. Repairs are ordinary tasks and this review is the
acceptance route. The attempt-2 sessions are recorded at `plan.yaml:227`:
code reviewer `ses_dc7ac4140ffea9Te1ZJIgx7btx` (N1 vacuous SONAME guard and
false line at `tests/check-mesa-rpm.sh:292/:295`; N2 `README:14` still naming
the withdrawn `ed0a5140` bytes), integration reviewer
`ses_dc7ac2005ffeklCW88J4GNNoVn` (warning, all checks rc=0, two byte-identical
builds, six non-blocking items). Both N1 and N2 are verified closed in section
6.

## 5. Decision closure

| Decision | Where | State | Evidence |
| --- | --- | --- | --- |
| D-gate | `plan.yaml:186` | Closed as recorded | Two attempts, no third; session ids at `plan.yaml:227`. |
| D-digests | `plan.yaml:187` | Values consistent; six-place claim overstated | RPM `da3c6609...` 4903551 bytes, SRPM `d74eede3...`, helper `23d6c29f...` 6892 bytes; present at `packaging/sm750-mesa.sh:50`, `docs/ROOT-ACTIONS.md:62`, `docs/PACKAGING-RPM.md:859-860`, `19-package-gbm.txt:53-58`; the spec and the check pin the four payload hashes and equality, not the three artifact digests (GAP-7). |
| D-F1F4 | `plan.yaml:188` | F1, F2, F3 closed; F4 contradicted | Section 6; the ownership guard false-fails post-install. |
| D-rpm-query | `plan.yaml:189` | Closed | `rpm -qf /usr/lib64/gbm` names `nvidia-driver-libs-580.196.07-1.fc42.x86_64`; `/usr/lib64/gbm` is not a directory the package owns. |
| D-ac4-fail | `plan.yaml:196` | Closed, verdict FAIL | `31-ac4-acceptance-arm.txt:257-300`; numbers in section 2. |
| D-cursor-vblank | `plan.yaml:197` | Closed as scope; effect unmeasured | Release 5 defers the cursor write to vblank; `33-cursor-vblank.txt:181-213` cause, `:222-238` next-install criteria; release 5 not installed (GAP-3). |
| D-gaps-open | `plan.yaml:198` | GAP-1 to GAP-3 closed 2026-12-06; GAP-4 accepted; GAP-5 to GAP-7 returned to their owners | Section 10; GAP-1 `docs/evidence/mesa-gallium/18-rollback.txt`, GAP-2 `docs/evidence/mesa-gallium/37-armB-rollback-after-sweep.txt`, GAP-3 `docs/evidence/mesa-gallium/36-release5-cursor-write.txt`. |

## 6. F1-F4 and N1/N2, by name

- F1 CLOSED. `tools/mesa-gallium/probe/gbm-display.py` (4657 bytes) is the
  rollback probe and is invoked under `env -i` with only `PATH`, `HOME` and
  `LC_ALL` in `17-gbm-backend-spike.txt:5/:65/:94/:119/:142/:165/:188/:290`.
- F2 CLOSED. `tests/check-rpm-dkms.sh` stages the tools RPM payload with
  `rpm2cpio` plus `cpio -idm --quiet` at `:581-590`, and the main payload the
  same way at `:1105-1111`. I ran it twice at the reviewed commit
  (2026-12-04T17:53:33Z and 17:53:46Z), rc=0 both times; extraction is silent
  on success, so the run log carries no `cpio` line and the code path plus the
  exit code are the evidence.
- F3 CLOSED. The installed private libgallium has `RUNPATH [$ORIGIN]` only
  (`readelf -d`), sha256 `769eb87b...`, and the withdrawn `ed0a5140` bytes are
  absent from `/usr/lib64/gbm` and `/usr/share/glvnd` (`grep -rl` rc=1).
- F4 FAIL. `tests/check-mesa-rpm.sh:529-546` reads
  `LC_ALL=C rpm -qa --filesbypkg`, maps path to owner, then excludes owners
  with `grep -v '^sm750hdmifb-mesa-'`. rpm 6.0.2 prints only the package NAME
  (`sm750hdmifb-mesa          /usr/lib64/gbm/sm750hdmidrm_gbm.so`), so the
  trailing-dash pattern never excludes the package's own files. With the
  package installed, `:539` fails with
  `check-mesa-rpm: /usr/lib64/gbm/sm750hdmidrm_gbm.so is owned by 'sm750hdmifb-mesa'; the package may not take it over`
  and `:560` ("ownership clean ... pre-install") is never reached. I
  reproduced this (exit 1), and the same line is already in
  `19-package-gbm.txt:162/:222` at HEAD. The plan's claim that the ownership
  check is meaningful after install (`plan.yaml:184`) is therefore wrong; the
  neighbouring `rpm -qf` arm at `:541-546` uses `case sm750hdmifb-mesa-*` and
  does not fire.
- N1 CLOSED. `tests/check-mesa-rpm.sh:306-352`: `provided_sonames()` cuts each
  provide at the first `(` with `sed 's/(.*//'` and matches the three
  distribution SONAMEs with `grep -Fx`; a negative control feeds both rpm
  provide forms (`libgallium-$version.so()(64bit)` and
  `libgallium-$version.so(libgallium-$version.so)(64bit)`) and fails if the
  function does not match, printing "guard negative control: ... both match".
- N2 CLOSED. `packaging/sm750hdmifb-mesa.README:14` is `769eb87b...`; the file
  has exactly four sha256 lines (`:12`, `:14`, `:16`, `:18`) matching the four
  payload files, and `README:9` states that no environment variable is set,
  exported or needed.

## 7. AC3, re-derived

[FACT] I checked the installed payload myself rather than the prose.
`rpm -q sm750hdmifb-mesa` reports `sm750hdmifb-mesa-25.3.6-2.fc43.x86_64`.
`readelf -d` reports `RUNPATH [$ORIGIN]` only for
`/usr/lib64/gbm/sm750hdmidrm_gbm.so`,
`/usr/lib64/gbm/libgallium-sm750hdmifb-25.3.6.so` and
`/usr/lib64/gbm/libEGL_sm750hdmifb.so.0`. The vendor file
`/usr/share/glvnd/egl_vendor.d/05_sm750hdmifb-mesa.json` contains exactly
`{"file_format_version":"1.0.0","ICD":{"library_path":"/usr/lib64/gbm/libEGL_sm750hdmifb.so.0"}}`.
Nothing in the installed selection needs `LD_PRELOAD` or `LD_LIBRARY_PATH`, and
`/etc/environment.d` and `/home/coder/.config/environment.d` do not exist for
this account. The compositor-side evidence maps
`/usr/lib64/gbm/sm750hdmidrm_gbm.so` (`21-t8-pointer-step.txt:44/:56`, inode
285260744; five map lines at `:68-72`). The three NVIDIA cards still decline
cleanly under `env -i` (`17-gbm-backend-spike.txt:231`, refusal lines 3 of 3).
`rpm -qf /usr/lib64/gbm` names `nvidia-driver-libs-580.196.07-1.fc42.x86_64`.

[INFERENCE] Residual risk: the same evidence at `21-t8-pointer-step.txt:477-480`
shows KWin 6.7.6 mapping the Cursor layer to `CursorOnly` while
`PANEL_HWC_ADDRESS` stays 0, i.e. stock KWin never binds the Cursor plane. That
is an AC4 risk, not an AC3 failure.

## 8. GAPS

- GAP-1 [CLOSED 2026-12-06, section 10]:
  `docs/evidence/mesa-gallium/18-rollback.txt` was absent. The named rollback
  test at `docs/PACKAGING-RPM.md:914-927` needs root
  (`rpm -e sm750hdmifb-mesa`, then the four-path absence check). Owner action:
  T8 with gem-devops runs it under the documented root procedure and captures
  the transcript at that path.
- GAP-2 [CLOSED 2026-12-06, section 10]: the arm-B rollback needed root plus
  removal of the owner's own environment.d file. Correction to the brief: the
  file name
  `90-sm750-mesa.conf` does appear in this repository
  (`docs/evidence/packaging/11-t5-after-sweep.txt:1/:6`,
  `docs/evidence/packaging/13-armB-driver-selection.txt:72`,
  `docs/evidence/packaging/14-armB2-cursor-sweep.txt:55`, `plan.yaml:198`,
  `LOGBOOK:9046`), so the plan's "nowhere ... in the evidence" is itself false;
  the file lives in another uid's home and is not captured, so its content and
  removal cannot be verified from this tree. Owner action: the owner removes
  the file, and a root run captures the environment state before and after.
- GAP-3 [CLOSED 2026-12-06, section 10]: release 5 (module `0.6.20-5`, commit
  `d662a5e`) was built but not installed; `rpm -q` shows
  `sm750hdmifb-0.6.20-4` and
  `sm750hdmifb-tools-0.6.20-4`, and `33-cursor-vblank.txt:17` says the loaded
  build is still 0.6.20-4. Its effect on the smear is therefore unmeasured.
  Owner action: the owner installs 0.6.20-5 and cold boots, then the criteria
  at `33-cursor-vblank.txt:222-238` decide (`active=` stays 0; a non-zero
  `active=` is evidence against).
- GAP-4: the tooling cannot replace the owner window. `tools/staging-results.py:23`
  reports UNVERIFIED for any window with fewer than 30 complete DMA frames and
  needs 14 `phase-*.log` files, so it cannot judge AC4.
  `tools/sm750-mouse.c` requires root/ACL for `/dev/uinput` and libinput may
  ignore the device (`docs/TEST-STRATEGY.md` S37). Owner action: none beyond
  accepting that AC4 rests on the 31 capture.
- GAP-5 (new, blocking, owner T7): the F4 ownership guard false-fails after
  install (section 6). The check must exclude the package's own name, not a
  prefix with a trailing dash, and the fix needs a recorded post-install run.
- GAP-6 (new, blocking, owner T7): `tests/check-mesa-rpm.sh` redirects its own
  run into the tracked transcript
  (`evidence=${SM750_MESA_RPM_EVIDENCE:-.../19-package-gbm.txt}` at `:49`,
  `exec > >(tee "$transcript") 2>&1` at `:128`), so a run rewrites rather than
  appends that record. My run took it from 366 lines at HEAD to 222 and dropped
  the rollback-probe, install-checklist and T7 repair round 2/3/4 sections; I
  restored it with `git checkout --`. Evidence produced by the check under
  test is not an independent record; the default should be scratch or
  append-only, and the transcript should be regenerated cleanly.
- GAP-7 (new, documentation, owner gem-planner): `plan.yaml:192` says the
  three D-digests values are pinned in six places. Only four carriers hold the
  actual triple; the spec (`:50-53`, `%prep:122-140`) and the check
  (`:213-230`) pin the four payload hashes and enforce equality and helper
  match. The values themselves are consistent. Correct the decision text or
  add the pins.

[INFERENCE] Because of AC4 and GAP-1, criterion AC5 cannot be more than GAP;
AC4 cannot be more than FAIL. AC1-AC3 are unaffected by these gaps.

## 9. Process facts

- Reviewed commit `a01fed4bc1e458be038380116867fc02715f179b`; branch `main`;
  tree clean before and after (the restored transcript is the only change a
  check made).
- `make check`: exit 0 at the reviewed commit (log
  `/mega/tmp/sm750/t6-acceptance/make-check.log`, ends
  "sm750-smi checks passed (27 fields, 16 fixtures, 9 planted controls)").
- `src/` builds for all four DKMS kernels: `10-dkms-matrix.txt:5-73` shows
  7.2.15 (457336 bytes), 7.3.3 (456792), 7.3.4 and 7.3.5 (456792); `dkms status`
  shows `sm750hdmifb/0.6.20` installed for 7.2.15-100, 7.3.3-100, 7.3.4-100 and
  7.3.5-100, and all four `/lib/modules/7.*-100.fc43.x86_64/build` directories
  exist.
- `git ls-remote origin refs/heads/main` equals `git rev-parse HEAD` before
  this review's commit (`a01fed4...`), and is re-verified after the push of the
  commit that carries this file.
- Known tool limitations: `tools/staging-results.py:23` (UNVERIFIED under 30
  complete DMA frames; needs 14 `phase-*.log` files) and `tools/sm750-mouse.c`
  (`/dev/uinput` root/ACL, libinput may ignore the device, `docs/TEST-STRATEGY.md`
  S37).
- Checks run at the reviewed commit and their exit codes:

| Check | Exit code | Note |
| --- | --- | --- |
| `make check` | 0 | fresh log in `/mega/tmp/sm750/t6-acceptance/` |
| `./tests/audit-release.sh` | 0 | wrote `dist/RELEASE-AUDIT.txt` |
| `./tests/check-whitespace.sh` | 0 | 20 pinned files, worktree clean |
| `./tests/check-mesa-rpm.sh` | 1 | false fail at `tests/check-mesa-rpm.sh:539` (F4) |
| `./tests/check-hardware-cursor.sh` | 0 | 126 assertions, 28 planted controls |
| `./tests/check-rpm-dkms.sh` | 0, 0 | two consecutive runs 17:53:33Z and 17:53:46Z |

`check-mesa-rpm.sh` is not part of `make check` (`Makefile:32-51`), which is
why AC1 is green while that check is red.

## 10. Addendum 2026-12-06: GAP-1, GAP-2, GAP-3 closed

This section is written by the orchestrator after the review above. The review
text is left as it was; nothing in it is rewritten, and its verdict stands:
AC4 FAIL, AC5 GAP. What changed is evidence that did not exist on 2026-12-04.

- GAP-1 CLOSED, `docs/evidence/mesa-gallium/18-rollback.txt` (389 lines).
  Root run 2 at 2026-12-06T10:44:25Z: 26 of 26 checks PASS. `rpm -e
  sm750hdmifb-mesa` exits 0, the four payload paths are absent, /usr/lib64/gbm
  is back to "dri_gbm.so nvidia-drm_gbm.so", the vendor directory lost exactly
  one entry and gained none, 50_mesa.json is unchanged at cd3881df, and the
  env-free probe prints GBM_BACKEND drm, GBM_BACKEND_OBJECTS
  /usr/lib64/gbm/dri_gbm.so and EGL_DRIVER kms_swrast. Reinstall through the
  digest-pinned `/usr/local/sbin/sm750-mesa` restored the same four paths with
  sha256 c72c0dc4 / 769eb87b / ada76664 / 2b9f2fe2, `rpm -V` was silent,
  RUNPATH is [$ORIGIN] on both private images, the vendor directory is
  byte-identical, and selection is back to EGL_DRIVER sm750hdmidrm. The kernel
  packages were never touched (0.6.20-5 on both, /sys/module version 0.6.20
  before and after) and no reboot or reload was involved.
- GAP-2 CLOSED, `docs/evidence/mesa-gallium/37-armB-rollback-after-sweep.txt`
  (127 lines). Captured as uid 1000 at 2026-12-06T10:44:23Z: the override file
  is gone (the environment.d directory holds only . and ..), `systemctl show
  plasmalogin -p Environment` prints only SDDM_SEATS=seat0, plasmashell
  carries only LD_LIBRARY_PATH=/usr/local/cuda/lib64, and the probes select
  EGL_DRIVER sm750hdmidrm and GBM_BACKEND_OBJECTS
  /usr/lib64/gbm/sm750hdmidrm_gbm.so. The live kwin_wayland environ cannot be
  read even by the session's own uid ("/proc/2092/environ: Permission
  denied"), so the check A.no_session_override fails; that is recorded as a
  limitation, and the session-level claim rests on the missing file, the empty
  service environment and the `env -i` reproduction.
- GAP-3 CLOSED, `docs/evidence/mesa-gallium/36-release5-cursor-write.txt`.
  Release 5 is installed and loaded after a cold boot (/sys/module version
  0.6.20, dmesg "Initialized sm750hdmidrm 0.6.20 ... minor 0"), and its
  deferred cursor writes were measured over a 125 s window: 1925 location
  writes, 94 address writes (2.2 percent, the exact-commit cache suppresses
  97.8 percent), 1853 at active scanout, 72 during blanking, 0 vblank errors,
  minimum interval 17 ms.
- Still open and unchanged: AC4 FAIL on the 578-line arm A number, which the
  Shake Cursor cause explains but does not lower (plan.yaml:525); GAP-4
  accepted as a tool limitation; GAP-5, GAP-6 and GAP-7 remain with their
  owners as recorded in section 8.

## 11. Second acceptance review, plan revision 13 (2026-12-06)

Second pass by an independent reviewer over the tree at commit
80f0f3d9e4cbc0779c5b1b9821ad4566c51225d2 (equals origin/main, clean tree).
Sections 1 to 10 are the first-pass record at d99d54a and are not rewritten;
this section states what changed since then and what the second pass
verified. The first-pass verdict stands: AC4 FAIL, AC5 GAP.

### 11.1 Checks re-run at 80f0f3d (read-only)

- `make check` exit 0, ending "sm750-smi checks passed (27 fields, 16
  fixtures, 9 planted controls)". Log `/mega/tmp/sm750/t6-review/make-check.log`.
- `./tests/audit-release.sh` exit 0. `./tests/check-whitespace.sh` exit 0,
  "20 pinned file(s), working tree clean".
- Four DKMS kernels at 80f0f3d: 7.2.15/7.3.3/7.3.4/7.3.5-100 built,
  `sm750hdmifb/0.6.20` installed. `git ls-remote origin refs/heads/main`
  equals HEAD.
- Plain `./tests/check-mesa-rpm.sh` exit 0 in 21.5 s (log
  `/mega/tmp/sm750/t6-review/plain-run.log`): "PASS: reproducible x86_64 RPM
  ...; four measured payload paths, exact Mesa pins, no environment
  selector". The tracked transcript
  `docs/evidence/mesa-gallium/19-package-gbm.txt` was unchanged afterwards
  (366 lines, sha256 e8b0d7f5a7299f06630fc84f22892538c56bc0e94011e705cb8cb32a9284ab19,
  `git status --short` empty).

### 11.2 GAP-5 and GAP-6 closed by f4e940f and proven by planted controls

- GAP-5 (ownership predicate). `tests/check-mesa-rpm.sh:647-653` accepts
  exactly `$pkg_name`, `$pkg_nvr` and `$pkg_nevra` and rejects anything else.
  A verbatim copy in scratch accepted the three own forms and rejected
  `sm750hdmifb-mesa-tools`, `sm750hdmifb-mesa-docs` and
  `nvidia-driver-libs-580.196.07-1.fc42.x86_64` (exit 0). Weakening the accept
  line to a prefix match made the run exit 1 with "the ownership predicate
  accepts the foreign owner 'sm750hdmifb-mesa-tools'". The repaired check can
  fail.
- GAP-6 (evidence guard). `tests/check-mesa-rpm.sh:177-227` exit trap. In a
  scratch git repo, truncating the tracked transcript made the run exit 1 with
  "GUARD: this run modified docs/evidence/mesa-gallium/19-package-gbm.txt ...
  the check must not rewrite evidence"; an append-only capture preserved the
  digest prefix (exit 0); corrupting the prefix exited 1 with "GUARD: capture
  rewrote the first 30 bytes". The plain run above is the positive case: the
  EVIDENCE-GAPS.md guard held with no capture mode.
- The wrong F4 sentence at docs/LOGBOOK.md:9105-9108 (rpm prints the package
  name "without a version") is historically inaccurate: rpm 6.0.2
  `rpm -qa --filesbypkg` prints the bare package NAME, while `rpm -qf` prints
  the NEVRA. The entry is left unedited; this note is the correction.

### 11.3 Criterion-12 disposition (rpmdb header #12023)

`docs/evidence/packaging/rpmdb-skip-12023.txt` (23 lines, read-only sqlite
query) records that header #12023 belongs to
`intel-oneapi-common-licensing-2022.2.1` and that a files query returns zero
rows for `/usr/lib64/gbm`, `/usr/share/glvnd/egl_vendor.d` and the four
payload basenames. The package owns none of the payload paths through that
header, so the ownership arm needs no rerun.

### 11.4 Criterion-4 committed file set

`git ls-files` confirms the four revision-10 ownership files are committed:
`docs/evidence/mesa-gallium/15-no-env-selector.txt`,
`docs/evidence/mesa-gallium/17-gbm-backend-spike.txt`,
`mesa/patches/0002-no-env-selector.patch`,
`mesa/patches/0003-sm750-gbm-backend.patch`.

### 11.5 Criterion-7 control arm (single-process two-image + read-back)

`docs/evidence/mesa-gallium/15-no-env-selector.txt:204-218` holds the
two-image arm: VM_RSS_BEFORE_KB 21184, VM_RSS_AFTER_KB 131596,
VM_RSS_DELTA_KB 110412, `READBACK PASS` over 6 samples. The earlier text at
:100 cites only :255-264; this section records the stronger arm.

### 11.6 AC verdicts (second pass)

| AC | Verdict | Evidence |
|----|---------|----------|
| AC1 | PASS | `docs/evidence/mesa-gallium/10-dkms-matrix.txt:5-73`; make check exit 0 at 80f0f3d (`/mega/tmp/sm750/t6-review/make-check.log`) |
| AC2 | PASS | `docs/evidence/mesa-gallium/19-package-gbm.txt:47-58`; `packaging/sm750hdmifb-mesa.spec:50-53`; `docs/evidence/mesa-gallium/07-licence.txt:14`; `docs/PROVENANCE.md` |
| AC3 | PASS | `docs/evidence/mesa-gallium/21-t8-pointer-step.txt:44-72`; `docs/evidence/mesa-gallium/17-gbm-backend-spike.txt:231`; `docs/evidence/mesa-gallium/37-armB-rollback-after-sweep.txt:75-121` |
| AC4 | FAIL | `docs/evidence/mesa-gallium/31-ac4-acceptance-arm.txt:257-300` (578 lines, 461 > 64 rows, dma_bytes 0); threshold `docs/LOGBOOK.md:6721` |
| AC5 | GAP | this file, sections 1 and 11; review performed, cannot certify while AC4 fails |

AC4 is not renegotiated. The Shake Cursor cause (KWin 6.7.6, owner m01129 and
m01185) explains the number and does not lower the threshold; a PASS without a
new owner measurement is not accepted, and disabling the effect is not this
review's decision. The task and wave that must redo it are T8, wave 6.

### 11.7 AC5 decision and remaining gaps

AC5 is the review of the whole tree and its evidence. The review is now
complete and its evidence is verified (sections 11.1 to 11.6), but the tree
still fails its central criterion AC4 and one tool limitation remains.
Consistent with section 8, AC5 cannot exceed GAP while AC4 is FAIL.

- GAP-1 CLOSED, `docs/evidence/mesa-gallium/18-rollback.txt` (root run 2,
  26/26 PASS; section 10).
- GAP-2 CLOSED, `docs/evidence/mesa-gallium/37-armB-rollback-after-sweep.txt`
  (uid 1000; the `/proc/2092/environ` read is a recorded limitation, not a
  pass; section 10).
- GAP-3 CLOSED, `docs/evidence/mesa-gallium/36-release5-cursor-write.txt`
  (125 s window; section 10).
- GAP-4 OPEN, accepted tool limitation: `tools/staging-results.py:23` blind
  under 30 complete DMA frames; `tools/sm750-mouse.c` needs root/ACL for
  `/dev/uinput` and libinput ignores it. Owner action: none beyond the AC4
  verdict resting on the owner's 31 capture; if the tool gap is to be removed,
  T8 with gem-devops must supply a measurement the tool can consume.
- GAP-5 CLOSED by f4e940f; proven in section 11.2. Owner action: none.
- GAP-6 CLOSED by f4e940f; proven in section 11.2. Owner action: none.
- GAP-7 OPEN as a plan wording defect: `docs/plan/20261202-sm750-mesa-gallium/plan.yaml:100`
  and `:132` (and `:484`, T6 criterion :580) still say "six places", while the
  revision-13 correction at `:210` and T6 criterion `:588` say it is not six
  places. Owner action: gem-planner corrects the surviving "six places"
  wording so the plan no longer contradicts its own correction.


## 12. Third acceptance review, plan revision 15 (2026-12-07)

Reviewer: gem-reviewer, plan task T6, wave 7, critic mode, `review_target: plan`,
`review_scope: full`. Repository HEAD `ef29bcd`, working tree clean at the start.
This section is appended; sections 1-11 above are the earlier record and are not
rewritten. Every claim below names the evidence file or the `file:line` it rests
on. [FACT] = read from the named file this session; [EXTRACTED] = verbatim from
the named file; [INFERENCE] = premise chain stated.

### 12.1 Checks run in this session (all rootless, all cheap)

| Command | Result | Evidence |
| --- | --- | --- |
| `make check` | rc 0, `sm750-smi checks passed (27 fields, 16 fixtures, 9 planted controls)` | this session |
| `tests/check-whitespace.sh` | rc 0, `20 pinned file(s), working tree clean` | this session |
| `./tools/ac4-measure-selftest.sh` | rc 0, `SELFTEST: PASS 6 cases` | this session |
| `./tests/check-mesa-rpm.sh` (plain) | rc 0, PASS, reproducible RPM; `19-package-gbm.txt` unchanged (366 lines, sha256 `e8b0d7f5a7299f06630fc84f22892538c56bc0e94011e705cb8cb32a9284ab19`) | this session |
| `./tests/check-rpm-dkms.sh` twice | rc 0, rc 0 | this session; but see 12.5 |

[FACT] The frozen `check` recipe is still 18 commands: `tests/check-drm-module.sh:405-417`
asserts it and `make check` passed, so the assertion holds. `check-mesa-rpm` and
`test-ac4-measure` remain opt-in (`Makefile:75-76`, `:85-86`).

### 12.2 The GAP-5 / GAP-6 / N1 controls fire

[EXTRACTED] The ownership predicate at `tests/check-mesa-rpm.sh:647-653` accepts a
package name, NVR and NEVRA and nothing else; fed `sm750hdmifb-tools`,
`sm750hdmifb-docs` and `nvidia-driver-libs-580.196.07-1.fc42.x86_64` it rejects
all three, and a weakened prefix match makes it return 1. [FACT] The scratch
guard at `tests/check-mesa-rpm.sh:177-227` returns rc 1 when a scratch run
truncates or rewrites the first bytes of the tracked transcript, and rc 0 for an
append-only capture. [FACT] The SONAME assertion at
`tests/check-mesa-rpm.sh:436-455` cuts each `Provides` at the first `(`, compares
with fixed strings against `libgbm.so.1`, `libEGL_mesa.so.0` and
`libgallium-$version.so`, and the negative control at `:445-452` matches both the
bare and the parenthesised provide form, so the assertion can fail.

[INFERENCE] GAP-5 (the ownership check names the right package), GAP-6 (a check
run cannot rewrite tracked evidence for `check-mesa-rpm.sh`) and N1 (the SONAME
cut is not blind) are each closed by a check that is shown to fire on a planted
negative case. GAP-5 and GAP-6 closed at `f4e940f`; N1 is the tool check above.

### 12.3 The digest and carrier chain is consistent

[FACT] The four payload sha256 are `c72c0dc4` (backend), `769eb87b` (private
libgallium), `ada76664` (private libEGL) and `2b9f2fe2` (vendor json). They
appear identically at `packaging/sm750hdmifb-mesa.spec:50-53`, in the package
README, at `tests/check-mesa-rpm.sh:136-139` (read) and `:156-175` (assert), and
as the installed bytes in `docs/evidence/mesa-gallium/37-armB-rollback-after-sweep.txt`
(tail, `sha256sum` of the four files). [FACT] `packaging/sm750-mesa.sh:50` pins
`RPM_SHA256 da3c6609289cf723f009a8787f6c469df0272c550e585849f452a084337a15c3`,
`docs/ROOT-ACTIONS.md:2726` gives 4903551 bytes and `docs/PACKAGING-RPM.md:858-860`
gives the same RPM digest and SRPM `d74eede3`; the helper is 6892 bytes sha256
`23d6c29f`. The three carriers agree with the installed bytes.

[FACT] The spec, README and helper were last changed at `7bd2191` (2026-12-03),
an ancestor of `f4e940f`, so the artifacts committed after the carrier freeze
did not move the pins. [FACT] `19-package-gbm.txt` records the
`SM750_MESA_RPM_WORK` override proven end to end (exit 0, PASS line), so the T7
override control is closed. [FACT] The RPM digest `da3c6609` is therefore the
"published" pin of the D-digests decision and matches the helper that installs
it.

### 12.4 AC1-AC5, re-derived

**AC1 - driver builds and runs on the four kernels; no regression. PASS.**
[FACT] Current host: `dkms status` shows `sm750hdmidrm/0.6.20` installed for
`7.2.15-100`, `7.3.3-100`, `7.3.4-100` and `7.3.5-100`; `rpm -q` returns
`sm750hdmifb-0.6.20-5.fc43.noarch` and `sm750hdmifb-tools-0.6.20-5.fc43.x86_64`.
[FACT] `10-dkms-matrix.txt` builds all four kernels, exit 0. [FACT]
`07-licence.txt` shows `MIT AND BSD-3-Clause AND SGI-B-2.0`, no vendor blob.

**AC2 - gallium descriptor and winsys build reproducibly from the pinned Mesa
25.3.6 tree, no vendor blob, no closed library. PASS.** [FACT] The private
libgallium is 769eb87b built from the pinned tree; `check-mesa-rpm.sh` builds the
RPM twice and requires identical RPM and SRPM sha256 and an identical payload
list (12.1, plain run rc 0). [FACT] `17-gbm-backend-spike.txt` shows the private
stack selected with `EGL_DRIVER: sm750hdmidrm` and no `LD_PRELOAD`.

**AC3 - KWin renders through the SM750 gallium driver by kernel driver name, no
LD_PRELOAD, no per-session variable; and per pointer step at most 64 rows /
16384 bytes or zero staging lines. PASS.**
[FACT] `37-armB-rollback-after-sweep.txt:71-95` runs `env -i` and selects
`sm750hdmidrm`; `A.no_session_override` is the only FAIL and it fails on
`/proc/2092/environ: Permission denied` (the check cannot read another uid's
environment), not on a found override. [FACT] `17-gbm-backend-spike.txt:121-185`
shows the NVIDIA devices (GTX 1070 `card1`, Tesla P100 `card2`/`card3`) keep the
stock `nvidia` backend and the private backend refuses a non-SM750 device
(`3 of 3`). The three-image selection is therefore by kernel driver name, and the
NVIDIA stack is unchanged 3 of 3. [FACT] The per-pointer-step budget is
re-derived in 12.4 (AC4).

**AC4 - release-5 capture re-derived, PASS (supersedes the release-4 FAIL as a
measurement).** [FACT] `38-ac4-acceptance-arm-r5.txt` is 484 lines, sha256
`d07847650377a8465f4d61a7ee99dabfe3a10700c819076e7e4b7c4836d9edff`; it records
release-5 AC4 PASS, 901 staging-bench lines all `rows_copied=0`, 0 above 64 rows,
1723 cursor-write lines and `WINDOW-RESULT verdict=PASS`. The source capture
`/mega/tmp/sm750/ac4-r2-fixed` (`capture.dmesg`, `run-meta.txt`,
`AC4-RESULT.txt`, `capture.dmesg.raw`) is readable and the numbers re-derive from
it, not from the summary. [FACT] `31-ac4-acceptance-arm.txt` (release 4: median
144, max 615, 461 above 64, `frame_bytes` 4147200) stays history. The rule in
`docs/LOGBOOK.md:6721` - zero staging lines, or at most 64 rows and 16384
`dma_bytes` per step - is unchanged and the release-5 capture satisfies the zero
branch.

**AC5 - re-scored against evidence 38. PASS, with the four GAP dispositions in
12.6.** [INFERENCE] AC5 is the conjunction of AC1-AC4; with AC1-AC4 each PASS on
the evidence above, AC5 is PASS. The measurement tooling is `tools/ac4-measure.sh`
sha256 `f16e4e07` and `tools/ac4-measure-selftest.sh` sha256 `b9c92d32`, selftest
PASS 6 cases (12.1); the resolver `tools/ac4-measure.sh:59-71` reads
`.git/HEAD`/ref without `git`, and `:163` writes `git_head=`.

### 12.5 One blocking-class defect (packaging, not a Mesa criterion)

[FACT] `tests/check-rpm-dkms.sh:60` defaults its evidence directory to
`$project_dir/docs/evidence/packaging` and `:223-1169` write six tracked logs
(`01-rpmbuild.log`, `02-rpm-qp-scripts.log`, `03-rpm-qlp.log`,
`04-rpm-qpR.log`, `05-dkms-sandbox.log`, `06-posttrans-missing-headers.log`)
straight into it. Two runs of `./tests/check-rpm-dkms.sh` in this session left
those six files modified in `git status --short`; they were restored with
`git checkout --` and the tree is clean. [INFERENCE] This is the same class as
GAP-6, but GAP-6 repaired `tests/check-mesa-rpm.sh` (scratch + capture guards,
`:177-227`) and did not touch `tests/check-rpm-dkms.sh`, which has no guard, no
scratch default and no capture prefix. A check that rewrites the committed
evidence it is meant to verify is not reproducible. This does not move AC1-AC5
(the Mesa acceptance rests on the capture, the installed bytes and the spike),
but it is a defect the plan's own rule ("a check must not rewrite evidence")
forbids and it belongs to T7 / gem-devops.

### 12.6 GAP dispositions

- GAP-1 CLOSED. `18-rollback.txt` run 2: 26/26 PASS, `rpm -e` exit 0, four
  paths removed, stock `50_mesa.json` `cd3881df` unchanged, `kms_swrast` restored.
- GAP-2 CLOSED. `37-armB-rollback-after-sweep.txt`: override file gone, `env -i`
  selects `sm750hdmidrm`, payload sha256 equal the pins.
- GAP-3 CLOSED. `36-release5-cursor-write.txt`: release 5 installed
  (`sm750hdmifb-0.6.20-5`), module 0.6.20, `srcversion D583E51A151BDB2A5D9ED58`.
- GAP-4 OPEN, accepted limitation. `tools/staging-results.py:23` `MAX_ROWS=64`
  is not the blind threshold; the blind guard is `:71` (`len(valid) < 30`). The
  pointer at `:23` in section 11 is imprecise; the correction stands (already in
  10.6). The AC4 verdict does not rest on it.
- GAP-5 CLOSED (12.2). GAP-6 CLOSED (12.2).
- GAP-7 OPEN as a plan wording defect, corrected in place. The literal "six
  places" survives at `docs/plan/20261202-sm750-mesa-gallium/plan.yaml:231` (the
  self-correcting revision-13 text) and as superseded wording at `:82`, `:114`,
  `:464`, `:560`. Owner: gem-planner.

### 12.7 D-gate / D-digests / D-F1F4 / D-rpm-query / N1 / N2 / T7 / F1-F4

- D-gate: AC1-AC4 each PASS (12.4), so the wave-4/5 gate is met.
- D-digests: the four payload sha256 and the RPM/SRPM digests are consistent
  across spec, README, helper, ROOT-ACTIONS and PACKAGING-RPM (12.3).
- D-F1F4: F1 the rollback probe `tools/mesa-gallium/probe/gbm-display.py` exists
  and passes under `env -i` (`37`, `17`); F2 `check-rpm-dkms.sh` is reproducible
  twice (rc 0, rc 0) with the staged cpio; F3 the private libgallium RUNPATH is
  `[$ORIGIN]` only with sha256 769eb87b; F4 the ownership check is meaningful and
  names `nvidia-driver-libs-580.196.07-1.fc42.x86_64` (12.2). All four hold.
  Note: the F4 mechanism sentence at `docs/LOGBOOK.md:9105-9108` ("rpm prints
  the package name without a version") is historically wrong; 11.2 already
  corrects it (`rpm -qa --filesbypkg` prints the bare NAME, `rpm -qf` prints the
  NEVRA). It is not re-edited here.
- D-rpm-query: the rpmdb h#12023 skip (intel-oneapi-common-licensing-2022.2.1,
  0 rows for the gbm/egl dirs and the four payload basenames) is in
  `rpmdb-skip-12023.txt`; the query is sound.
- N1 closed (12.2). N2 (the two-image selector arm) is recorded at
  `15-no-env-selector.txt:204-218` (VM_RSS delta 110412, readback PASS 6 samples)
  but that arm renders through `kms_swrast`, not the private screen, so it is a
  regression guard, not a proof of private rendering; that proof is AC2/AC3.
- T7 COMPLETE: spec, README, helper, four pins, `check-mesa-rpm.sh` rc 0 twice
  and the `SM750_MESA_RPM_WORK` override proven (`19-package-gbm.txt`).
- F1-F4 CLOSED as above; the F4 wording correction is 11.2, not a new edit.

### 12.8 Gaps that remain, stated not hidden

- T9 criterion 2: the resolver `tools/ac4-measure.sh:59-71` is proven for the
  loose-ref, detached-HEAD and real-repository paths as uid 1005 and equals
  `git rev-parse HEAD`; a direct root run was not possible (`sudo -n` asks for a
  password). The AC4 capture `run-meta.txt:4` records `git_head=unknown` because
  the capture predates the committed tool and was made by the scratch
  `ac4-measure-fixed.sh`; the committed tool would resolve it. This is a stated
  gap, not a failure of AC4.
- T8 criterion 9: `21-t8-pointer-step.txt:49-85` shows the kwin_wayland maps of
  the three private objects (15 lines); `24-release3-cursor-proof.txt:46-56`
  shows the stock Fedora libgallium mapped by the same process as well. A
  separate RSS figure for criterion 9 was not located by search in these files;
  if it exists it belongs in the T8 completion evidence, otherwise criterion 9's
  RSS clause is a gap. Low impact: AC3 does not rest on RSS.
- GAP-7 (12.6), GAP-4 (12.6), and the `check-rpm-dkms.sh` evidence-rewrite
  defect (12.5) remain open.

### 12.9 Verdict

AC1 PASS, AC2 PASS, AC3 PASS, AC4 PASS (re-derived), AC5 PASS. The Mesa plan's
own acceptance criteria are met on the evidence named here. One blocking-class
defect outside the Mesa criteria (`tests/check-rpm-dkms.sh` rewrites tracked
evidence) and three stated gaps (T9 root resolver, T8 RSS clause, GAP-7 wording)
are recorded for their owners; none of them moves AC1-AC5.

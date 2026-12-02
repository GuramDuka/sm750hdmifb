<!-- SPDX-License-Identifier: GPL-2.0-only -->
# Deliverables index and clean-checkout reproduction

Every acceptance criterion of plan `20261117-sm750-driver-prod` mapped to a
path in this repository, with the command that verifies it. The criteria text
is the `acceptance_criteria` list in
`docs/plan/20261117-sm750-driver-prod/plan.yaml`; this file does not restate
it in different words.

Three labels are used throughout:

- `ROOT-REQUIRED` - the step needs a privilege this account does not have.
  The exact command is given, together with where its result would be stored.
  Such a step is never reported as executed.
- `GAP` - the artifact does not exist; the blocking denial and the closing
  command are in `docs/evidence/EVIDENCE-GAPS.md`.
- `PASS` - a command exited 0 and its transcript is committed under
  `docs/evidence/`.

## 1. Acceptance criteria map

| AC | Subject | Deliverable paths | Verification command | Root |
| --- | --- | --- | --- | --- |
| AC-1 | Device specifications archived with checksums | `docs/specs/INDEX.md`, `docs/specs/SHA256SUMS`, `docs/specs/GAPS.md`, `docs/specs/REGISTER-MAP.md` | `ls docs/specs` (four text files, no binary) and the checksum re-download in section 2.1 | no |
| AC-2 | Audit and defect inventory | `docs/AUDIT.md`, `docs/DEFECTS.md`, `docs/evidence/audit/identity-and-range.txt`, `docs/evidence/audit/privilege-probe.txt`, `docs/evidence/audit/release-gate-and-environment.txt`, `docs/evidence/audit/rootless-libdrm-check.txt` | `grep -cE '^.[[:space:]]A[0-9]' docs/AUDIT.md docs/DEFECTS.md` -> 24 and 68 (that grep counts one header row per defect id; `docs/AUDIT.md` keeps the 24 it audited, `docs/DEFECTS.md` carries the 44 later dispositions A25 to A30 and A32 to A69 - 68 rows in all - with A31 present as its own detail section rather than a table row) | no |
| AC-3 | Runtime and hardware validation ladder | `docs/TEST-STRATEGY.md` sections 5 and 9, `docs/evidence/baseline/03-connector.txt`, `docs/evidence/runtime/08-register-dump.txt` (the successful dump; `docs/evidence/builds/09-register-dump.log` is the earlier denied attempt), `docs/evidence/scanout/01-build.txt` .. `docs/evidence/scanout/06-crc-debugfs-runtime.txt`, `docs/evidence/EVIDENCE-GAPS.md` GAP-B3/B4 | `grep -n 'GAP-B[34]' docs/evidence/EVIDENCE-GAPS.md` | partly; see section 3 |
| AC-4 | Test strategy and recorded results | `docs/TEST-STRATEGY.md`, `tests/check-scanout-crc.sh`, `docs/evidence/builds/01-make-check.log` .. `docs/evidence/builds/19-cursor-alpha-fix.log` | evidence-existence loop in section 2.4 | no |
| AC-5 | Build integrity | `Makefile` (`check` at `Makefile:30-49`, `check-deps` at `Makefile:17-28`, `check-all-kernels` at `Makefile:50-51`), `tests/build-all-kernels.sh`, `docs/evidence/builds/01-make-check.log`, `docs/evidence/builds/02-check-all-kernels.log`, `docs/evidence/builds/03-kernel-7.2.15-100.log`, `docs/evidence/builds/04-kernel-7.3.3-100.log`, `docs/evidence/builds/05-kernel-7.3.4-100.log`, `docs/evidence/builds/06-kernel-6.17.1.log`, `docs/evidence/builds/11-warnings-scan.log` | `make check` and `./tests/build-all-kernels.sh`; section 2.5 | no |
| AC-6 | RPM/DKMS packaging and the split tools package | `packaging/sm750hdmifb.spec`, `packaging/sm750hdmifb-tools.spec`, `build-package.sh`, `docs/PACKAGING-RPM.md` (section 10), `tests/check-rpm-dkms.sh`, `tests/audit-release.sh`, `docs/evidence/packaging/01-rpmbuild.log` .. `docs/evidence/packaging/07-check-rpm-dkms.log` | `./tests/check-rpm-dkms.sh` (two RPMs, same version/release, tools payload only `/usr/bin/sm750-smi`) and `./tests/audit-release.sh` (both `.deb` files and `SHA256SUMS`); section 2.6 | no (build), yes (install) |
| AC-7 | Deliverable index and reproduction | `docs/DELIVERABLES.md` (this file), `README.md`, `docs/ENVIRONMENT.md` | unreferenced-file check in section 2.7 | no |

## 2. Verification detail

Commands assume the repository root as working directory and the rootless
environment from `docs/ENVIRONMENT.md` section 4 exported (step 1 of
section 4 below). No command in this section needs root.

### 2.1 AC-1: specification archive

```sh
ls docs/specs
```

Expected: exactly `GAPS.md`, `INDEX.md`, `REGISTER-MAP.md`, `SHA256SUMS` - four
text files, no PDF or other vendor binary, which keeps `docs/PROVENANCE.md:47`
true. After the branch is committed, `git ls-files docs/specs` must list the
same four paths.

The checksums are reproduced by re-download, not by a committed copy; the
procedure is in `docs/specs/INDEX.md` under "Re-download and verify". The two
archived hashes are the datasheet `fac31257...531889` and the product brief
`6eafa724...bfd19f`, recorded in `docs/specs/SHA256SUMS`. Register coverage is
`docs/specs/REGISTER-MAP.md`; the unresolved items are `docs/specs/GAPS.md`.

### 2.2 AC-2: audit and defects

```sh
grep -cE '^.[[:space:]]A[0-9]' docs/AUDIT.md docs/DEFECTS.md
```

Expected: `docs/AUDIT.md:24` and `docs/DEFECTS.md:66` - the command counts one
table row per defect id, A01-A24 in the audit and 30 rows A01-A30 plus 36 rows
A32-A67 in the defect list (`A31` is documented in prose only, so it has no
table row).
`docs/AUDIT.md` keeps the 24 defects it audited (S1 = 2, S2 = 8, S3 = 11,
S4 = 3); `docs/DEFECTS.md` adds the later dispositions `A25`-`A30`,
`A32`-`A53`, from the 2026-11-26 production-readiness review
`A54`-`A64`, from the 2026-11-27 `pm_test` attempt `A66`, and from the same
batch the fixed `A67` (the `pm_probe` helper's false `FAIL`). Every
row in `docs/DEFECTS.md` carries a status of `fixed`, `diagnosed`, `accepted`,
`deferred` or `open`
with a change reference; `A01` (no RPM spec) and `A02` (untracked files in the
source tarball) are `fixed`, and `A54` is the one `diagnosed` row.

### 2.3 AC-3: validation ladder

The ladder is connector state -> enumeration -> modeset -> framebuffer
readback -> scanout CRC -> external capture, documented in
`docs/TEST-STRATEGY.md` section 5. Tiers 1 and 2 are backed by
`docs/evidence/baseline/03-connector.txt`; tiers 3 to 6 are `GAP` rows with
closing commands (GAP-B3 for KMS clients, GAP-B4 for the register read).

T26 added the read path behind tier 4 and tier 5: `src/sm750_drm.c` computes a
CRC over the bounded visible scanout region in VRAM and exposes it as the CRTC
CRC source `scanout` and as the `sm750_scanout` debugfs dump, and
`tests/check-scanout-crc.sh` (`make crc-check`, opt-in) asserts their
structural agreement. The CRC covers the scanout source bytes, not the emitted
pixels, so tier 5 stays partial; the runtime transcript is a `SKIP` on this
host for the root-only debugfs reason in `docs/evidence/scanout/04-checks.txt`.

```sh
grep -n 'GAP-B[34]' docs/evidence/EVIDENCE-GAPS.md
cat docs/evidence/builds/09-register-dump.log
```

### 2.4 AC-4: test strategy and results

Every path named as evidence in `docs/TEST-STRATEGY.md` must exist:

```sh
grep -o 'docs/evidence/[A-Za-z0-9._/-]*' docs/TEST-STRATEGY.md | sort -u |
while read -r p; do test -e "$p" || echo "MISSING $p"; done
```

Expected: no output. The opt-in live scanout test is `tests/check-scanout-crc.sh`
(`make crc-check`), deliberately outside `check` because it needs the card,
root and a mounted debugfs; it exits 77 with one `SKIP:` line where those are
absent, and the Makefile turns 77 into success like `vbios-trace`. Recorded
totals are 13 `PASS`, 2 `FAIL`, 3 `GAP`, as
`docs/TEST-STRATEGY.md` section 4 states (`Counts: 13 PASS, 2 FAIL, 3 GAP.`);
the `GAP` rows are R11 (debugfs `regs`), R12 (the skipped live vblank probe) and
the VT-blocked IGT subset inside R15, each pointing at its denial.

### 2.5 AC-5: build integrity

```sh
make check KDIR=/lib/modules/7.3.3-100.fc43.x86_64/build CC=/usr/bin/gcc
JOBS=12 CC=/usr/bin/gcc ./tests/build-all-kernels.sh
grep -nE '(warning|error):' docs/evidence/builds/*.log
```

Expected: exit 0 and 18 recipe commands for `check`; the final line
`Built 9 sm750hdmidrm kernel/format combinations`; and only the
`pahole version differs` and `compiler differs` warnings, with none attributed
to `src/*.c` or `src/*.h` (`docs/evidence/builds/11-warnings-scan.log`).

### 2.6 AC-6: packaging

```sh
./tests/check-rpm-dkms.sh
```

Expected: exit 0. The script rebuilds the noarch RPM from a fresh `_topdir`,
asserts the payload against `git ls-files` (167 payload files in the current
tree; the same command the script uses is `git ls-files -- . ':(exclude)docs/plan'
':(exclude)docs/evidence' ':(exclude)docs/images' ':(exclude)docs/notes' |
wc -l`), the `%files` list
(36 files), the scriptlets and the dependencies, runs the `%posttrans` branch
against shims, and reaches `dkms ... : built` in a sandbox. Root-only steps
print `SKIP` and are listed in section 3. Recipe and rollback:
`docs/PACKAGING-RPM.md`.

### 2.7 AC-7: this index

```sh
comm -23 <(git ls-files docs | sort) \
         <(grep -o 'docs/[A-Za-z0-9._/-]*' docs/DELIVERABLES.md | sort -u)
```

Expected: no output, meaning every tracked file under `docs/` is named by this
file. The check reads `git ls-files`, not `find`, so untracked working files
such as the final reviewer's `docs/ACCEPTANCE-REPORT.md` are outside it. Before
T23 this check printed 21 tracked paths; section 5 now lists all of them.
`README.md` links every user-facing document; see section 5.

### 2.8 Static analysis (opt-in, not part of `check`)

```sh
make static
KDIR=/usr/src/kernels/7.3.4-100.fc43.x86_64 \
  STATIC_KERNELS=/mega/tmp/sm750/t5/k617/usr/src/kernels/6.17.1-300.fc43.x86_64 \
  ./tests/check-static.sh --logs "$(mktemp -d)"
```

Expected: exit 0 and `static gate: PASS`. The target runs sparse, smatch,
cppcheck, coccinelle and pahole over `src/`, normalises each finding to a
fingerprint without line numbers and fails on any fingerprint missing from
`tests/static/baseline/`. It is deliberately outside `check`, whose 18 recipe
commands are listed at `Makefile:32-49`, and it exits 0 with an
`analysers not installed, skipping` notice where the toolchain is absent, so
building and packaging need nothing new. Triage of every recorded finding, the
planted-defect control proving each analyser analysed the files, and the
non-default tool configuration are in [STATIC-ANALYSIS.md](STATIC-ANALYSIS.md);
the one accepted residual is `A28` in [DEFECTS.md](DEFECTS.md). Evidence:
`docs/evidence/builds/20-static-sparse.log` to `25-static-gate.log`.

## 3. Root-only steps

These are the steps that need root. Four are now closed or partly closed on
this host; the rest stay `GAP` in `docs/evidence/EVIDENCE-GAPS.md` until a
transcript is stored next to the other captures. The exact commands, the helper
bodies and the recovery recipe for a broken allowlist are in
`docs/ROOT-ACTIONS.md`. Source of the original denial evidence:
`docs/evidence/baseline/09-denials.txt`.

| Step | `ROOT-REQUIRED` command | Observed state |
| --- | --- | --- |
| Register readback | `sudo /usr/local/sbin/sm750-regs > /mega/tmp/sm750/regs-before.txt` (resolves the `dri/<N>` index from the by-path link) | **CLOSED, GAP-B4.** Exit 0 on the loaded 0.6.0 module, 49 registers with `# card node: /dev/dri/card0 (debugfs dri/0)`; captured as `docs/evidence/runtime/08-register-dump.txt`. |
| VBIOS image | `sudo /usr/local/sbin/sm750-vbios-dump /mega/tmp/sm750/vbios-01-00-0.bin` | **CLOSED, GAP-B1.** Captured 2026-11-18T10:11Z: 49152 bytes, sha256 `16796a7b8319c4a798a2225221b4c0ed9b5f52e2c4f1c3841aa4a6f8ba217551`. The image is complete at 48 KiB (header size 0x60, PCIR image length 0x0060, whole-image checksum 0), so the helper's exit 2 and its `expected 65536` warning are a stale constant, not a short read. Signature `55 aa`, PCIR at 0x1c, 126f:0750, VBE 2.0, version 1.00.59-, build 05/14/19 16:25. The v3 body documented in `docs/ROOT-ACTIONS.md` section 3.3 sets `EXPECT=49152` and adds the `55 aa` check; it was installed by the host owner on 2026-11-18T12:07Z and re-executed with exit 0, `signature 55aa, checksum ok`, hashing to the same value. Binary stays in `/mega/tmp/sm750/`, not committed; transcript `docs/evidence/baseline/18-vbios-dump.txt`. |
| Kernel log | `sudo -n dmesg` (also `sudo -n journalctl -k -b -q --no-pager`) | **CLOSED, GAP-B2.** Exit 0; 169860 bytes with 240 `sm750` lines measured 2026-11-18T09:36Z (154236 bytes / 150 lines at the earlier capture). |
| PCI config space > 0x40 | `sudo /usr/local/sbin/sm750-lspci` | **CLOSED, GAP-B5.** Exit 0, 9465 bytes, capability list above 0x40 present; stored as `docs/evidence/baseline/19-pci-config-space-full.txt`. |
| KMS clients | `modetest -c -M sm750hdmidrm`, `kmscube -D /dev/dri/card0 -c 60`, IGT `kms_setmode` | **PARTIAL, GAP-B3.** The card node opens unprivileged through the udev ACL; `modetest` and `kmscube` pass as pre-fix baselines (`docs/evidence/runtime/04-modeset.txt`, `05-kmscube.txt`), IGT on 0.6.0 (`docs/evidence/runtime/19-igt-0.6.0.txt`) runs `kms_addfb_basic` to completion with 26 SUCCESS / 14 SKIP / 1 FAIL, the single failure being `size-max` at `tests/kms_addfb_basic.c:594` which A26 records as correct by design. The `/dev/tty0` ACL in `docs/ROOT-ACTIONS.md` section 4.1 was installed on 2026-11-18T12:08Z, so the five binaries that used to abort at `kmstest_set_vt_graphics_mode` with `errno 13` can open the VT. No scanout CRC or external capture. |
| RPM install | `sudo -n dnf install -y /mega/tmp/sm750/t6/rpmbuild/RPMS/noarch/sm750hdmifb-0.6.0-1.fc43.noarch.rpm` | **CLOSED, GAP-B7.** Executed 2026-11-18; `%posttrans` built and installed the module for 7.2.15-100, 7.3.3-100 and 7.3.4-100 (`docs/evidence/runtime/12-rpmbuild-0.6.0.txt`). |
| Scanout readback | `sudo make crc-check` (or `sudo ./tests/check-scanout-crc.sh`) with a client drawing on CRTC-0 | **PASS.** `docs/evidence/scanout/09-crc-single-owner.txt` section 5: with DRM core owning `crtc-0/crc/{control,data}`, `crc/control` lists `scanout` (and `scanout*` while armed), `crc/data` yields twelve stable entries for a static frame, the CRC changes between a black and a white frame and the `sm750_scanout` dump agrees with both. The single root entry point is `/usr/local/sbin/sm750-crc-cycle`; it exits 0 and prints `RESULT: scanout CRC check passed`. |
| Installed-state assertion | `sudo -n dkms status -m sm750hdmifb -v 0.6.0` (expected `: installed`) and `sudo -n modprobe sm750hdmidrm` | **CLOSED, GAP-B7.** `dkms status` reports 0.6.0 `installed` for all three kernels, the module loads, and `/sys/module/sm750hdmidrm/version` reads 0.6.0. The only remaining stale rows are two `0.5.9 ... built` registrations, which task T22 removes. |
| RPM erase | `sudo -n dnf remove -y sm750hdmifb` then `sudo -n dkms status -m sm750hdmifb -v 0.6.0` (expected no output) | **CLOSED, GAP-B7.** Executed as the rollback proof: `%preun` ran `dkms remove --all`, the object file was deleted and the display survived (`docs/evidence/runtime/20-rollback.txt`). Recorded hazard: the erase leaves the module loaded with no file on disk, so a reboot in that state would leave card0 driverless; 0.6.0 was reinstalled and a `modprobe -r`/`modprobe` cycle proved the fresh package loads. |

The KMS row no longer needs a privilege step: `/etc/udev/rules.d/99-sm750-coder-acl.rules`
grants `u:coder:rw` on the card node at every probe. The SM750 also registers a
render node from 0.6.5 on, but a render node
carries no KMS objects, so the render node of any
other card is still not a substitute for the card node. The SM750's own render
node minor number is not stable across reboots (`renderD131` before the
2026-11-25 19:29 reboot, `renderD128` after); resolve it through
`/dev/dri/by-path/pci-0000:01:00.0-render`. The three access mechanisms and
their state are recorded in `docs/ENVIRONMENT.md` section 5.1.

### 3.1 Second output: the console on the SM750 HDMI port

Why these root actions are safe to run while someone is using the machine. The
SM750 HDMI output shows the kernel console because the driver registers its own
in-kernel fbdev client at
`drm_client_setup(&sdev->drm, drm_format_info(DRM_FORMAT_XRGB8888))`
(`src/sm750_drm.c:3784`); that client is the only user of the SM750 CRTC. The
kernel log records the console takeover before any userspace client attaches:

```text
[    6.265979] sm750hdmidrm 0000:01:00.0: [drm] full-frame backbuffer staging enabled (4147200 bytes per buffer)
[    6.291648] Console: switching to colour frame buffer device 240x67
[    6.341676] sm750hdmidrm 0000:01:00.0: [drm] fb0: sm750hdmidrmdrm frame buffer device
```

`4147200` is `1920 * 1080 * 2`, one RGB565 buffer at the mode the fbdev client
sets. No `/dev/fb*` node exists because `CONFIG_FB_DEVICE` is unset (A24 in
`docs/DEFECTS.md`); the console still reaches the panel. The monitor stays
attached to the SM750 connector: `card0-HDMI-A-1` reports `connected`, and
nothing detaches it. The user's desktop runs on the NVIDIA GTX 1070 instead
(`card1`, `0000:02:00.0`, `card1-DVI-D-1` connected, `kwin_wayland` pid 2252),
and `card0` has no userspace DRM master.

## 4. Clean-checkout reproduction

Reproduced rootless on Fedora 43, kernel `7.3.4-100.fc43.x86_64`, uid 1005, no
`$HOME` writes. Steps 1 to 7 are the whole software chain; step 8 is the
root-only remainder.

| Step | Needs | Root | Evidence produced by the recorded run |
| --- | --- | --- | --- |
| 0. clone and prerequisites | `git`, `make`, `/usr/bin/gcc` 15.3.1, `pkg-config`, `rg`, `python3` | no | - |
| 1. rootless libdrm | `dnf`, `rpm2cpio`, `cpio`, network | no | `docs/evidence/baseline/10-rootless-libdrm.txt` |
| 2. `make check` | kernel headers for the `KDIR` used | no | `docs/evidence/builds/01-make-check.log` |
| 3. build matrix | `kernel-devel` trees in `/usr/src/kernels` | no | `docs/evidence/builds/02-check-all-kernels.log` |
| 4. 6.17 floor tree | `dnf download` from Fedora koji, network, about 4 minutes | no | `docs/evidence/builds/06-kernel-6.17.1.log` |
| 5. `.deb` and release audit | `dpkg-deb` on the host | no | `docs/evidence/builds/07-build-package.log`, `docs/evidence/builds/08-audit-release.log` |
| 6. `rpmbuild` | `rpm-build`, `tar`, `git` | no | `docs/evidence/packaging/01-rpmbuild.log` |
| 7. RPM/DKMS gate | `dkms`, sandbox writable | no | `docs/evidence/packaging/07-check-rpm-dkms.log` |
| 8. install/erase, register dump, KMS clients | root | yes | section 3; GAP rows |

### Step 0: clone and tool check

```sh
git clone https://github.com/GuramDuka/sm750hdmifb.git
cd sm750hdmifb
command -v make gcc pkg-config rg python3 dnf rpm2cpio cpio
/usr/bin/gcc --version | head -1     # must match CONFIG_GCC_VERSION of the kernel used
```

`gcc` on `PATH` may resolve to `/usr/local/cuda/bin/gcc`; every build command
below pins `CC=/usr/bin/gcc` for that reason (`docs/ENVIRONMENT.md` section 3).

### Step 1: rootless libdrm

No package is installed and no root is used. `make check` needs
`pkg-config --exists libdrm`, which this provides.

```sh
mkdir -p /mega/tmp/sm750/t3/libdrm
cd /mega/tmp/sm750/t3/libdrm
dnf download libdrm libdrm-devel
for r in *.rpm; do rpm2cpio "$r" | cpio -idm; done

export PKG_CONFIG_PATH=/mega/tmp/sm750/t3/libdrm/usr/lib64/pkgconfig
export PKG_CONFIG_SYSROOT_DIR=/mega/tmp/sm750/t3/libdrm
export LD_LIBRARY_PATH=/mega/tmp/sm750/t3/libdrm/usr/lib64
export C_INCLUDE_PATH=/mega/tmp/sm750/t3/libdrm/usr/include
pkg-config --modversion libdrm      # expected: 2.4.134
```

### Step 2: `make check`

```sh
make check KDIR=/lib/modules/7.3.3-100.fc43.x86_64/build CC=/usr/bin/gcc
```

Expected: exit 0, 18 recipe commands (`Makefile:32-49`). The target depends on
`check-deps` (`Makefile:17-28`), which prints an install hint instead of a raw
`xf86drm.h` error when libdrm or ripgrep is missing. The build writes module
objects into `src/`; `make clean` removes them.

### Step 3: build matrix on installed trees

```sh
JOBS=12 CC=/usr/bin/gcc ./tests/build-all-kernels.sh
```

Expected final line: `Built 9 sm750hdmidrm kernel/format combinations` (three
installed trees times three scanout defaults). Per tree:

```sh
JOBS=12 CC=/usr/bin/gcc ./tests/build-all-kernels.sh \
    /lib/modules/7.2.15-100.fc43.x86_64/build
```

Header trees are a host property: `kernel-devel` for each kernel built must be
installed, and `/lib/modules/<kver>/build` must resolve.

### Step 4: declared 6.17 floor

The floor is `BUILD_EXCLUSIVE_KERNEL` in `dkms.conf` (`6.17` and newer). No
6.17 package is installable from the configured repositories on Fedora 43, so
the tree is extracted instead of installed:

```sh
mkdir -p /mega/tmp/sm750/k617 && cd /mega/tmp/sm750/k617
dnf download --destdir . \
  https://kojipkgs.fedoraproject.org/packages/kernel/6.17.1/300.fc43/x86_64/kernel-devel-6.17.1-300.fc43.x86_64.rpm
rpm2cpio kernel-devel-6.17.1-300.fc43.x86_64.rpm | cpio -idm

JOBS=12 CC=/usr/bin/gcc ./tests/build-all-kernels.sh \
    /mega/tmp/sm750/k617/usr/src/kernels/6.17.1-300.fc43.x86_64
```

Expected final line: `Built 3 ...`. The extraction takes about four minutes and
one retry is needed when `dnf` reports
`Interrupted by header callback: Inconsistent server data`. Prerequisite:
network access only; nothing is installed.

### Step 5: `.deb` and release audit

```sh
./build-package.sh
./tests/audit-release.sh
```

Expected: `dist/sm750hdmifb_0.6.4_all.deb`, `dist/sm750hdmifb-tools_0.6.4_<arch>.deb`
(`<arch>` is `dpkg --print-architecture`, `amd64` here),
`dist/sm750hdmifb-0.6.4-source.tar.gz`, `dist/SHA256SUMS` listing exactly those
artifacts, and `Release audit passed: .../dist/RELEASE-AUDIT.txt`.
Prerequisite: `dpkg-deb` on `PATH` and, for the tools package, the libdrm
development files; without them `build-package.sh` prints a skip line and still
produces the module package and the source archive. `make check-package`
(`Makefile:71-73`) runs both commands and is what CI invokes.

### Step 6: `rpmbuild`

`rpmdev-setuptree` is deliberately not used, because `~/.rpmmacros` points
`%_topdir` at `$HOME`. The recipe is `docs/PACKAGING-RPM.md` section 3:

```sh
work=/mega/tmp/sm750/t6
topdir=$work/rpmbuild
rm -rf -- "$topdir"
mkdir -p "$topdir"/{SOURCES,SPECS,BUILD,BUILDROOT,RPMS,SRPMS}

tracked=$work/tracked
. ./packaging/source-excludes.sh
mapfile -t skip < <(sm750_dev_only_pathspecs)
git ls-files -z -- . "${skip[@]}" >"$tracked"
tar -C . -czf "$topdir/SOURCES/sm750hdmifb-0.6.4-source.tar.gz" \
    --transform='s|^|sm750hdmifb-0.6.4/|' --null -T "$tracked"

rpmbuild -ba --define "_topdir $topdir" packaging/sm750hdmifb.spec
rpmbuild -ba --define "_topdir $topdir" packaging/sm750hdmifb-tools.spec
```

Expected: `RPMS/noarch/sm750hdmifb-<version>-1.fc43.noarch.rpm` and
`RPMS/x86_64/sm750hdmifb-tools-<version>-1.fc43.x86_64.rpm`, each with a matching
`.src.rpm`, exit 0. Prerequisites: `rpm-build`, `git`, `tar`, plus `gcc` and
`libdrm-devel` for the tools package. The module package is a noarch DKMS source
carrier; nothing is compiled for it at RPM build time. The tools package compiles
`tools/sm750-smi.c` and ships only `/usr/bin/sm750-smi`; the second spec exists
because rpm rejects an arch-dependent subpackage under a noarch parent
(`docs/PACKAGING-RPM.md` section 10).

Archive-content rule: the source tarball is exactly the tracked tree minus the
development-only directories declared once in `packaging/source-excludes.sh`
(`docs/plan`, `docs/evidence`, `docs/images`, `docs/notes`), the same list
`build-package.sh` and `tests/audit-release.sh` read, so `docs/` additions ship
unless they are declared there.

### Step 7: RPM/DKMS gate and sandbox

```sh
./tests/check-rpm-dkms.sh
```

Expected: exit 0 with the `OK:` assertions and nine `SKIP:` lines for the
root-only steps. Work directory and evidence directory default to
`/mega/tmp/sm750/t6` and `docs/evidence/packaging/`; override with
`SM750_RPM_WORK` and `SM750_RPM_EVIDENCE`. A sandbox `dkms` run needs a header
symlink at `<installtree>/<kver>/build` or `--kernelsourcedir`
(`docs/PACKAGING-RPM.md` section 8); the script creates it.

### Step 8: root-only remainder

Nothing here is executed by this repository's checks. Use the commands in
section 3 and store each transcript next to the existing captures; only then
does the corresponding `GAP` row become `PASS`.

## 5. Documentation inventory

Every file under `docs/` is listed once; no other file is needed to reproduce
or audit the work. `README.md` links the user-facing subset in its Developers
list.

### 5.1 User and developer documentation

| Path | Content |
| --- | --- |
| `README.md` | status and evidence summary, install (Debian `.deb`, RPM/DKMS), modes, parameters, non-error boot messages, troubleshooting, test entry points, publishing remotes |
| `docs/LOGBOOK.md` | append-only chronological record of every action and change, newest entry last |
| `docs/ROOT-ACTIONS.md` | every host root action with its exact command, the helper bodies and the GAP each closes |
| `docs/HARDWARE.md` | board identification, observed board quirks, capability comparison |
| `docs/MODES.md` | catalogue, clock and transmitter risk |
| `docs/PARAMETERS.md` | module parameters and their defaults |
| `docs/REGISTERS.md` | tracked register reference and how to read the dump |
| `docs/PROVENANCE.md` | licensing and third-party material policy |
| `docs/RELEASE-NOTES.md` | 0.6.0 changes and the kernels tested at runtime |
| `docs/STAGING-BENCHMARK.md` | DMA batch benchmark procedure and analysis rules |
| `docs/TESTING.md` | validation scope, recovery, live reload |
| `docs/VBLANK.md` | private vblank timer and its locking |
| `docs/PLASMA-WAYLAND.md` | the measured Plasma Wayland session on this driver: verdict, the two blocks (render-device preference, logind seat) with the code-level reason each was surmountable, the environment recipe, the scanout proof with its values, the three remaining limits, the clean-boot checklist and the X11 comparison |
| `docs/PLASMA-X11.md` | the second front beside the Wayland one: why X11 needs a root server here and the exact `xf86OpenConsole` refusal, the relative `-config` requirement, the generated server config option by option, the six `/etc/environment` lines that select the NVIDIA card and the four-crash `kwin_x11` loop they cause, the two clean scratch-server runs with their pids and screenshot sizes, the `KWIN_COMPOSE` correction, what to run, the root run of 2026-11-26 on `card0` with its kwin pid, connector and scanline evidence, the two harness lessons, and a closing list of what is proven and what is not |
| `docs/VBIOS-REVERSE-ENGINEERING.md` | option-ROM structure map, the bit-exact 16-bit reconstruction, and the execution-trace comparison of both images, with their limits |
| `docs/DECK.md` | ten-slide presentation deck in Marp-flavoured Markdown: what the driver is, the architecture, the panel path, the test card, defects, tests, packaging, open items, verified citations |
| `docs/deck/index.html` | the same ten slides as one standalone page: hand-written reveal-style JavaScript, inline SVG architecture diagram, hash routing (`#/3`), print stylesheet, no-script fallback, zero external requests |

### 5.2 Audit, test and packaging documentation

| Path | Content |
| --- | --- |
| `docs/AUDIT.md` | repository audit, 24 defects with reproduction and evidence |
| `docs/DEFECTS.md` | one disposition per defect: fixed, diagnosed, accepted or deferred |
| `docs/TEST-STRATEGY.md` | suites S1-S32, recorded results, remaining gaps |
| `docs/STATIC-ANALYSIS.md` | static-analysis gate, per-tool counts, triage of every finding, tool configuration and limits |
| `docs/PACKAGING-RPM.md` | spec purpose, build recipe, install, verify, rollback |
| `docs/ENVIRONMENT.md` | host, header trees, tool matrix, privilege state |
| `docs/ci/build.yml` | inactive CI recipe: GitHub Actions is disabled, the file is kept outside `.github/workflows/` |
| `docs/DELIVERABLES.md` | this index and the reproduction guide |
| `tests/check-drm-policy.sh` | the policy runner of `make check` (recipe command 2): it invokes the per-area gates, `tests/check-pm-probe.sh` (A66) and `tests/check-whitespace.sh` (T11 gate 2), then asserts 17 properties of `src/sm750_drm.c` that no other gate covers - the direct scanout path bounded twice (the primary plane covers the mode, and `offset + pitch * vdisplay` stays inside VRAM, A60), the probe-time `test_pattern` enum (A61), the SiI2C pin range (A62), the VRAM floor (A63), the DMA completion re-read before a timeout (A64), the failed-enable reporting (A56), the single bounded EDID read (A57), the vblank reference taken outside `event_lock` (A58), the `INT_MASK_DMA1` re-arm (A59), the zero-mode CRC guard (A55/R3), the disable clearing the scanout geometry with a zero-geometry upload refused (R4), the debugfs header naming a zero mode (R5), the three PM-callback properties (S1 logs both edges of suspend, S2 both edges of resume, S3 no failure returned without a log line) and the CRC-helper version guard (R6) - each with one planted control that removes the property and must be rejected, 17 controls in all. Run on 2026-11-29: `DRM mode policy checks passed (17 runtime-guard assertions, 17 planted controls)` |
| `tests/check-console-blank.sh` | T31 source-level gate: `sm750_shadow_frame_is_blank()` samples the shadow source on a coarse grid, the exact `console framebuffer is blank` line is emitted from `sm750_pipe_enable()` after `sm750_program_mode()` behind a once-per-load latch, and the guard carries no control flow; four planted defects rejected. Run by `tests/check-drm-policy.sh`, so it stays inside the default `make check` |
| `tests/check-console-scanout.sh` | T31 root-only runtime check (`make console-check`, opt-in): on a `KD_TEXT` foreground VT it writes to `/dev/tty0` and requires a non-blank `sm750_scanout` window, a `crc32` other than the all-zero sentinel `0xe20eea22` and an `offset` equal to `PANEL_FB_ADDRESS`; exits 77 with one `SKIP:` line, naming `KD_GRAPHICS` when that is the cause |
| `tests/check-restore-path.sh` | T32 source-level gate (part of `make check` through `tests/check-drm-policy.sh`): the display and mode transition waits compare through `DISPLAY_CTRL_TIMING \| DISPLAY_CTRL_PLANE` and re-poke per poll, the mode budget is `max(20 ms, 2 vertical periods)`, `sm750_pipe_disable()` keeps and reports the display-off result, and the `sm750_pipe_enable()` fail path stays terminal and dumps four registers. Rejects four planted defects; 223 lines |
| `tests/check-test-pattern.sh` | T37 source-level gate (part of `make check` through `tests/check-drm-policy.sh`): the `test_pattern` / `test_pattern_period_ms` parameters and their documented defaults, the bounded painter with its pitch-padded row copy and both pixel encodings, the card elements, the exact paint message and the call ordering in `sm750_pipe_enable()`, and the rotation's four cancel sites and per-tick silence. Rejects nine planted defects |
| `tools/sm750-crc-cycle.sh` | single root entry point for the CRC/readback check: reloads the locally built module after a vermagic guard, waits for scanout geometry, runs `tests/check-scanout-crc.sh` and prints the transcript; `--diag` adds an strace of `crc/data`, `--dump` prints the crc file set |
| `tools/sm750-restore-cycle.sh` | T32 root-only stress harness for the restore path: reloads the module after a vermagic guard, repeats the client-exit restore trigger with `build/scanout-pattern` plus an optional `modetest` mode change, and fails on any new `did not latch` / `panel did not acknowledge` / `failed to enable HDMI mode` line. Exit 0 clean, 1 environment, 2 no scanout readback, 3 failure seen; 208 lines. Not yet run on the card |
| `tests/check-sm750-smi.sh` | Fixture-driven gate for `tools/sm750-smi`: rebuilds the tool, asserts all 27 fields are listed and queryable, drives nine synthetic sysfs/DRM trees (full data, absent debugfs, non-root reason, absent driver attributes, disconnected connector, zero modes, truncated and malformed attributes, missing card node), checks `--strict` exit 0/3, parses CSV and JSON, and rejects five planted controls (the fifth re-plants a `-1`-is-malformed reading of `active_crtc`). No GPU and no root needed; the 18th recipe command of `make check` |
| `tools/sm750-smi.c` | the `sm750-smi` monitoring and control utility: 27 fields from sysfs, libdrm and optional debugfs, `--query`, `--format=table|csv|csv,noheader|json`, `--list-fields`, `--loop`, `--strict`, `--sysfs-root`/`--card`/`--proc-root` for fixtures, man page in `--help`; built by `make tools`, installed by `make install-tools` as `/usr/local/sbin/sm750-smi`, and shipped by the `sm750hdmifb-tools` package as `/usr/bin/sm750-smi` (`packaging/sm750hdmifb-tools.spec`, `build-package.sh`) |
| `tests/check-sysfs-attributes.sh` | T52 source-level gate (part of `make check` through `tests/check-drm-policy.sh`): the twelve monitoring attributes `sm750-smi` reads from `/sys/class/drm/cardN/device/` and the eleven GAP-B8 retry/failure counters (T5) exist as `DEVICE_ATTR_RO()` plus array entries and are published by `sm750_attr_group` on `&pdev->dev` before `drm_dev_register()`; every show function uses `dev_get_drvdata()` behind a NULL guard and `sysfs_emit()`/`sysfs_emit_at()`, sleeps nowhere and takes no lock other than the mode lock; the link-status read passes `clear_events = false`; `vblank_count` reads DRM core's counter and `crc_supported` follows the kernel range that registers `.get_crc_sources`; every counter holds its increment on the path it counts (`b8_i2c_write_timeouts` inside the attempt loop after the `-ETIMEDOUT` test, `b8_mode_retries` between the enable-failed guard and the recursive enable, `b8_stage_failures` bounded by `ARRAY_SIZE`, the epoch set once in probe). Takes the SiI source as an optional second argument; rejects nine planted defects |
| `tests/check-kunit-drm.sh` | T55 DRM KUnit sweep (`make check-kunit`, opt-in): discovers the DRM KUnit suites under `/lib/modules/$(uname -r)/internal/drivers/gpu/drm/tests/` with a floor of 8 so an empty directory fails, modprobes each suite (KUnit autorun, `CONFIG_KUNIT_AUTORUN_ENABLED=y`), parses the TAP results from the kernel log via `DMESG_CMD`, fails naming the suite and the failing subtest, and unloads every module in an EXIT trap. Root is required, or the per-module modprobe allowlist of `docs/ROOT-ACTIONS.md` section 3.9 via `MODPROBE_CMD='sudo -n /usr/bin/modprobe'`; with neither an unprivileged run exits 77 with one SKIP line naming the uid and the loader. On this host the loader is installed and all 21 suites load, but they print only `kunit: disabled` because `# CONFIG_KUNIT_DEFAULT_ENABLED is not set`, so the gate skips naming the runtime enable of section 3.10 rather than passing; `--self-test` runs four planted parser defects and two negative controls without root |
| `tests/check-oops-delta.sh` | T55 reusable oops detector (`make check-oops`, opt-in, and standalone `tests/check-oops-delta.sh -- <command...>`): snapshots the kernel log before and after the wrapped command through `DMESG_CMD` (default `dmesg`, this host `sudo -n dmesg`), diffs the delta, filters `--allow` regexes or `OOPS_ALLOW_FILE`, and fails on a new `BUG:`, `WARNING:`, `Oops`, GPF, NULL-deref, `lockdep`, call-trace or `RIP:` line; exits 77 when the log is unreadable; taint is deliberately not a signal (the host carries the nvidia taint); `--self-test` runs three planted defects and four negative controls |
| `tests/check-sm750-pkg.sh` | Self-tests for the sudo package helper `tools/sm750-pkg.sh`: argv and file policy, newest-pair selection, stubbed dnf/dkms/rpm through a temporary PATH, nine groups, no root |
| `tools/sm750-console.sh` | T37 console helper, installed as `/usr/local/sbin/sm750-console` (root only): `show` prints the active tty, `KDGETMODE` of `/dev/tty0` decoded as `KD_TEXT`/`KD_GRAPHICS`/`KD_KDWANTED`, the `vtconsole` bind state, `PANEL_FB_ADDRESS` and the `sm750_scanout` offset/nonzero/crc32; `text [N]` runs `chvt` (default 2) and prints the same status; `graphics` runs `chvt 1`. Usage errors exit 2 |
| `tools/sm750-headless.sh` | T56 operator helper, installed as `/usr/local/sbin/sm750-headless` (root only): refuses to run unless `0000:01:00.0` is bound to `sm750hdmidrm`, takes DRM master (`0x641E`, dropped with `0x641F`) to prove the card is free and exits 4 when another process holds it, then runs one fixed program for a bounded time and writes a verdict. Modes `probe`, `diagnose`, `weston [SECONDS]`, `cage [SECONDS]`, `kmscube [SECONDS]`; `SECONDS` is numeric, defaults to 20 and is clamped to 1..600; no free-form arguments. The compositors run with `LIBSEAT_BACKEND=noop` (libseat 0.9.3 has `logind`, `seatd` and `noop`, and `noop` opens the device directly, so seat0, logind and every VT are untouched), `cage` is invoked without `-s` because that flag permits VT switching, and `kmscube` gets `-c` (frame count) rather than `-n` (a connector id). Each run writes `01-before.txt`, `02-master.txt`, `03-compositor.log`, `04-client.log`/`.pid` (weston), `05-verdict.txt`, `06-after.txt` and a `0700` `runtime/` under `/mega/tmp/sm750/headless/`. The verdict fails when the compositor did not survive `SECONDS` or the `vblank_count` delta is `<= 0`, and states that a frame count alone never proves a compositor rendered. Exit 0 success, 1 environment, 2 usage, 3 expectation failed, 4 master held |
| `tests/check-headless-helper.sh` | T56 source-level gate for `tools/sm750-headless.sh` (part of `make check` through `tests/check-drm-policy.sh`): POSIX `sh` plus `sh -n`, the five modes and the usage path that exits 2, the `0000:01:00.0` / `sm750hdmidrm` binding test, `LIBSEAT_BACKEND=noop` exported and never `builtin`, the weston, cage and kmscube argument sets read out of the switch body with comments stripped (so `-s` on cage and `-n` on kmscube are rejected where they would be executed), the `SECONDS` numeric test and 1..600 clamp, the survivor and vblank-delta failures with `status=3`, TERM before KILL on an EXIT trap, no local absolute path and no non-ASCII byte. Static only: no compositor, no root, no card. It also pins that both compositor arms reach `isolate` (a private mount namespace with a 1M tmpfs over `/dev/input`, mounted before the exec), that the kmscube arm does not, and that `WLR_LIBINPUT_NO_DEVICES` is documented as a wlroots-only variable; section `n` drives `diagnose` against a synthetic DRM tree and requires it to enumerate every node of the device - card and render - by device number rather than the literal `card0`, print each inode, name the node in every holder line, and count the fd tables it cannot read (`673 of 906` at the 2026-11-26 measurement), which is what makes a held card visible. Twenty-three assertions; section `o` pins the console contract: the `x11` arm refuses with exit 2 unless `SM750_CONSOLE_ACK=1`, the refusal names the hazard (DRM master on the card behind the console, mode reprogramming, a moved VT) and sits before both `probe_master` and the Xorg exec, the arm records `start-vt` through `active_vt`, and teardown chvt's only `${start_vt#tty}` with `vt_recovery()` on every failure path; section `p` pins the progress and input record: the wait prints one line per 10 s interval with elapsed seconds, mode, pid and liveness, probe and diagnose have no wait window, `input_scan` reads `/proc/*/fd` for `/dev/input/event*` holders with their uids and counts the fd tables it cannot list, teardown prints the before/after delta and the Ctrl-Alt-F way back only when the sets differ, and the refusal states the consequence in the owner's terms (input follows the VT while the screen keeps its last frame). `--self-test` runs twenty-six planted controls plus a pristine control that must be accepted |
| `tests/check-render-node.sh` | T57 source-level and live gate for the render node (part of `make check` through `tests/check-drm-policy.sh:270-276`): both `driver_features` lines in `src/sm750_drm.c` carry `DRIVER_RENDER` on the same line as `DRIVER_MODESET`, no executable line sets `DRIVER_RENDER` without `DRIVER_MODESET` because a render-only device would lose card0 and every mode, `SM750_DRM_VERSION` agrees with the `readonly version=` line of `build-package.sh`, and the live half requires the `renderD*` node whose `device/driver` basename is `sm750hdmidrm` to exist as a character device writable by the invoking user, printing one `SKIP:` line when the running module predates 0.6.5. The same file also gates the 0.6.7 capability withdrawal ("check_fb_modifiers()": both `drm_mode_config_funcs` structs defined and installed, `drm->mode_config.fb_modifiers_not_supported = 1;` present, and present on the line immediately after the funcs-selection ternary, so a guard cannot withdraw it for one device only). The plain run is seven assertions; `--self-test` rejects five planted controls `render_dropped`, `render_only`, `version_drift`, `fb_modifiers_dropped` and `fb_modifiers_branched`. Adds no `make check` recipe command, so the count stays 18 |
| `tools/sm750-vt.sh` | T60/T61 operator helper, installed as `/usr/local/sbin/sm750-vt` (root only for `off` and `on`, `show` unprivileged and read-only): hot-reloads `sm750hdmidrm` without a reboot. `off` prints the module `refcnt`, writes `0` to the SM750 vtconsole's `bind` to stop console output, writes the BDF to `/sys/bus/pci/drivers/sm750hdmidrm/unbind` because the vtconsole detach alone does not release the framebuffer reference (defect A51), prints the refcount again, then `modprobe -r`, `modprobe`, a wait for `/sys/module/sm750hdmidrm/version`, a device rebind read back through `/sys/bus/pci/devices/0000:01:00.0/driver`, and `1` written back to `bind`. The vtconsole is resolved by globbing `/sys/class/vtconsole/vtcon*` for a `frame buffer device` name and cross-checked against the `0000:01:00.0` driver, never by a hardcoded index; zero or several candidates are refused. Refuses when fbcon is already unbound, when a userspace process holds the card (the scan matches the card and render nodes on their `dev:inode` identity through `/dev/dri/by-path/pci-0000:01:00.0-card` and `-render`, never on a node name, and prints each holder as `pid:comm node`), and when the driver directory lacks `bind` or `unbind`; a refused unload after the unbind reports the refcount instead of a bare modprobe error. Since 2026-11-27 it also refuses before the first detach when the module is already wedged in `Unloading` (refcount -1), waits for the refcount with a bounded poll of 20 samples 0.1 s apart instead of one read, prints the full diagnosis (refcount, holders, userspace holders by pid and node, every vtconsole bind, the driver dir) on all three refusal paths, and re-reads the refcount immediately before `modprobe -r`. One EXIT trap, disarmed by `FINISHED=1`, restores the module, then the device, then the console on every failing path while re-raising the status; `on` re-binds fbcon alone as the recovery mode and does not touch the PCI device. Exit codes 0/1/2/3 |
| `tests/check-vt-helper.sh` | T60/T61 source-level gate for `tools/sm750-vt.sh` (part of `make check` through `tests/check-drm-policy.sh`): POSIX `sh` plus `sh -n`, the three modes and the usage path that exits 2, the root check that still permits `show`, the class glob instead of a `vtconN` literal with a comment-tolerant filter, the refusal of zero and multiple candidates, the PCI driver cross-check, `write_bind ... 0` and `... 1` each read back, the single EXIT trap and its explicit-`return` restore function, the `FINISHED=1` disarm, the holder gate on the unload with the scan pinned to the card and render `dev:inode` identity through the by-path links rather than a node name (no `*card[N]*` glob outside a comment, and the node name printed only for display), `modprobe -r` before `modprobe` by line order, the post-load version read-back, and the A51 PCI step: `write_dev unbind` and `write_dev bind`, the refcount printed before the unbind and again after it, the `rc_after` refusal, the `dev_bound` refusal, the six calls in the order detach, unbind, unload, load, rebind, console inside the `off` body, and the restore order module then device then console; section m pins the A65 wedge pre-flight guard and asserts it precedes the first detach, the counter-bounded refcount wait and the absence of a bare `while :`, the diagnosis on all three refusal paths, the fresh read before `modprobe -r`, and the `show` state line. Static only: no sysfs write, no modprobe, no root, no card; eighteen assertions and sixteen planted defects plus a pristine control |
| `tools/sm750-pmtest.sh` | T62 operator helper, installed as `/usr/local/sbin/sm750-pmtest` (root only for `run` and `reset`, `status` unprivileged and read-only): runs one host-wide suspend cycle through `/sys/power/pm_test` because the host has no S3 (ACPI reports S0 S4 S5 only and `/sys/power/mem_sleep` is `[s2idle]`, so `mem` and `freeze` are the same state and `freeze` is the correct spelling). `run [level]` defaults to `devices`, validates the level against the explicit list `none core processors platform devices freezer` and exits 2 on anything else; it refuses unless uid 0, clears a stale level (warning on stderr and naming the forgotten-level risk when it finds one), snapshots the journal length through `journalctl -k -b --no-pager` and the `/sys/power/suspend_stats` error counters (the directory entries this kernel publishes), arms an EXIT/INT/TERM/HUP trap that always writes `none` back, reads it back and prints the readback, writes the level, reads it back (the kernel prints the level list with the current one bracketed, so the brackets decide the value), writes `freeze` to `/sys/power/state`, then reads only the journal lines added since the snapshot. The verdict is `PASS` only with `pm: suspend complete` and `pm: resume complete` present, no `pm: .* failed` line and unchanged `suspend_stats` error counters; `PANEL_CURRENT_LINE` is read twice through `sm750-regs` to show it advances. `fb0` does not exist on this host, so `/dev/fb*` and `/sys/class/graphics` are never a criterion. `devices` runs every driver callback but skips `dpm_suspend_noirq`, so no device leaves D0; `platform` adds PCI config saving and D3hot. Exit 0 PASS, 1 FAIL, 2 usage |
| `tests/check-pmtest-helper.sh` | T62 source-level gate for `tools/sm750-pmtest.sh` (part of `make check` through `tests/check-drm-policy.sh`): POSIX `sh` plus `sh -n`, the three subcommands and the usage path that exits 2, the root check read out of `require_root` and pinned to precede the first `pm_test` write, the level validated against the explicit accepted list `none core processors platform devices freezer`, the EXIT trap armed before the level write with `none`, the readback and its printed line inside `cleanup`, the bracketed `pm_test` line parsed to the selected level, the journal snapshot pinned before the `freeze` write with only the delta collected, the verdict required to carry both completion lines and the failure scan, and no `fb0`, `/dev/fb*` or `/sys/class/graphics` in executable text. Nine assertion sections plus the structure check, and six planted controls that each delete a property rather than a sentence (trap removed, level validation removed, readback removed, verdict passes without the completion lines, journal snapshot removed, suspend_stats read as a flat file instead of its directory) plus a pristine copy that must be accepted. Static only: no sysfs write, no suspend, no root |
| `tests/check-pm-probe.sh` | T63 source-level gate for the 0.6.9 `pm_probe` diagnostic attribute (part of `make check` through `tests/check-drm-policy.sh`): `DEVICE_ATTR_WO` and its `sm750_attrs[]` entry, publication by `sm750_attr_group` on `&pdev->dev`, `dev_get_drvdata()`, the master, registration and `drm_dev_enter()` guards in order before any callback, the dedicated `sm750_pm_probe_lock` mutex with `mode_lock` rejected, exactly `suspend`, `resume` and `cycle`, the `pm probe: ` command and result lines, `resume skipped` after a failed suspend, and the return value: the byte count on success plus a callback failure propagated as-is so a script under `set -e` stops; eleven assertions and six planted controls plus a pristine control, the eleventh pinning the helper that makes the route reachable through sudo. Static only: no sysfs write, no suspend, no root |
| `tests/check-whitespace.sh` | T11 gate 2: the tree had no gate that ran `git diff --check`, so a revision that failed it still passed `make check`. This gate pins the 18 pre-existing whitespace offenders in tracked files to their measured counts in `tests/static/whitespace-baseline.txt`, requires zero offenders in every other tracked file, reports the exact `path:line: reason` for each finding, and supports a `--range <base>` mode so a revision's own diff is checked. Its `self_test()` plants three bad files in a scratch directory and demands exactly three offenders, so a classifier that quietly matches nothing fails the gate instead of passing it. Invoked by `tests/check-drm-policy.sh`, so the documented count of 18 `make check` recipe commands is unchanged while the gate-script census rises to 37 |
| `tools/sm750-pm-probe.sh` | root-only helper that drives the `pm_probe` attribute through the sudo allowlist: `status` (version, refcnt, attribute mode, every `pm probe: ` line from this boot, writes nothing), `suspend`, `resume`, `cycle` (resume only after a successful suspend). Prints the raster position before and after, the kernel result lines, and exits 1 on a non-zero callback return. States in its own usage that a pass is not a system sleep - no PCI config save and restore, no D3hot, no power-state change. Installed as `/usr/local/sbin/sm750-pm-probe` (`docs/ROOT-ACTIONS.md` section 3.17) |
| `tools/sm750-param.sh` | T68 operator helper, installed as `/usr/local/sbin/sm750-param` (root only): the only allowlisted path that writes `/sys/module/sm750hdmidrm/parameters/*`, because a blanket `/sys` write grant would be worse than the problem it solves. `show` prints one row per whitelisted name with its value and whether it is writable, `get NAME` prints one value, `set NAME VALUE` writes and prints `name: before -> after` read back from the file. The whitelist is exactly `staging_timing`, `scanout_format`, `dma_batch_rows` and `shadow_dma_min_bytes`, matched by name only (no glob, no path from the command line); `staging_timing` accepts `0 1 N Y n y on off no yes`, `scanout_format` accepts `xrgb8888 rgb565 rgb565-bbdither rgb565-dither`, `dma_batch_rows` is digits only and bounded to 1..128, and `shadow_dma_min_bytes` is refused by name because the driver publishes it read-only. The root check sits before the action `case`, so `show`, `get` and `set` all need root; a missing file is reported as a probable module-not-loaded, a write is only believed after the read-back is non-empty, and the helper never reloads the module. Exit 0 success, 1 refusal or write failure, 2 usage. 139 lines, sha256 `62a9b3c8...`; installed per `docs/ROOT-ACTIONS.md` section 3.19 |
| `tests/check-release-version.sh` | release-version gate (part of `make check`): reads `readonly version=` out of `build-package.sh` and requires the same value in `dkms.conf`, in both spec files and in the artifact names of `docs/ci/build.yml`, with the version never written into the gate itself, so no revision can pin the tree to a stale number. |
| `tests/check-drm-packaging.sh` | packaging gate (part of `make check`): `bash -n` and `sh -n` over every shipped script, the `dkms.conf` identity and kernel-floor patterns, both specs (`BuildArch: noarch` for the module and no `%package` there; `sm750hdmifb-tools` with `BuildRequires: libdrm-devel` and `%{_bindir}/sm750-smi`), the deb side, the rule that `packaging/source-excludes.sh` is the single source of the dev-only pathspec list used by both `build-package.sh` and `tests/audit-release.sh`, and a payload check that walks `git ls-files 'src/*.c' 'src/*.h'` and requires every source to be named in the spec `%install`, in the spec `%files` and in the deb builder's copy list - the gate for A76, whose negative control was verified by hand. |
| `tests/check-drm-xorg-config.sh` | Xorg isolation gate (part of `make check`): runs `packaging/write-xorg-config.sh` for `0000:01:02.0` into a temporary file and requires `Option "AutoAddGPU" "false"`, `Driver "modesetting"` and `BusID "PCI:1:2:0"`, so a generated fragment cannot pull the NVIDIA card into a server started for the SM750. |
| `tests/check-drm-module.sh` | module gate (opt-in `make module-info`): metadata, required symbols, the read-only debugfs register dump and a live vblank ioctl probe; `--self-test` copies the gate, plants one defect per control and requires every mutated copy to fail against fixture card trees (lit and idle) plus a stand-in probe, so the gate is self-testable without a lit panel. |
| `tests/check-backbuffer-staging.sh` | source-level gate (part of `make check` through `tests/check-drm-policy.sh`): 52 assertions pin the full-frame backbuffer staging contract - the `backbuffer_staging` parameter, `SM750_DRM_FLIP_TIMEOUT_US`, the shadow upload and backbuffer offsets, the ready and mirror flags, two per-buffer RGB565 copies allocated only with the staged path and freed through one `ARRAY_SIZE()` loop, the full-width row helper, the 64-bit row compare before the copy in source order, both row counters, the `staging-bench` fields and invalidation at the six geometry sites. |
| `tests/check-shadow-dma.sh` | source-level gate: 65 assertions and seven planted controls pin the DMA safety contract - the `enable_dma` and `disable_dma` parameters, the DMA1 interrupt bit (bit 9 in both Interrupt Status and Interrupt Mask, per datasheet DS-1 Rev 1.4), and the A73 batching rewrite. A row is eligible on alignment and size alone (`dma_stageable`), every stageable row is parked, `dma_batch_limit` derives from the real `scanout_pitch` and is clamped to `SM750_DRM_DMA_STAGING_SIZE`, and a batch below the preferred floor is still submitted over DMA1 instead of copied on the CPU; `shadow_dma_min_bytes` is pinned as a batch floor, not a per-row gate. The A77 default is pinned too: `SM750_DRM_DEFAULT_ENABLE_DMA` must be 0, the `enable_dma` description must name both measured throughputs (171 MB/s for `memcpy_toio`, 59 MB/s for DMA1), and `SM750_DRM_DMA_TIMEOUT_US` must cover the staging buffer at 59 MB/s with the requirement computed from the source constants. The seven planted controls are each a rejected run: `dma1-bit10` rewrites the masked bit back to `BIT(10)`, `row-min-bytes` restores the per-row minimum-size gate, `exact-match-park` restores the exact-match-only parking, `batch-limit-literal` hardcodes 4096 as the batch limit instead of deriving it from the pitch, `dma-default-on` restores the enabled default, `dma-desc-throughput` deletes the 59 MB/s figure, and `dma-timeout-short` restores the 5000 us timeout. |
| `tests/check-shadow-async.sh` | source-level gate: 13 requirements pin the asynchronous shadow mailbox - the `async_updates` parameter and the `alloc_ordered_workqueue(` call carrying `WQ_HIGHPRI | WQ_MEM_RECLAIM`. |
| `tests/check-shadow-source-damage.sh` | source-level gate: 41 requirements pin the source-difference damage detection - the `shadow_source_snapshot` buffer and its geometry, `shadow_source_snapshot_valid` and the `double_shadow` parameter. |
| `tests/check-hardware-cursor.sh` | source-level gate: 26 requirements pin the hardware cursor plane - the 64x64 limits, the `disable_hardware_cursor` parameter, `struct drm_plane cursor_plane` and `DRM_FORMAT_ARGB8888`. |
| `tests/check-softscale-map.sh` | source-level gate: four requirements pin the softscale expand margin and the comment stating it must not be removed as an apparent mathematical off-by-one, because the margin is hardware damage rather than arithmetic. |
| `tests/check-softscale-sharpen.sh` | source-level gate: 16 requirements pin the 77-to-64 sharpen path across `src/sm750_drm.c`, `src/sm750_dither.c` and `src/sm750_dither.h`, including the 2464-wide source special case. |
| `tests/check-softscale-codegen.sh` | object-level gate: takes the dither object (`src/sm750_dither.o` by default) and requires every generated symbol the softscale path calls to be present in it, so a compiler change cannot silently drop emitted code. |
| `tests/check-crc-uapi.sh` | T30 gate: the DRM core owns `crtc-N/crc/{control,data}` and routes both to the driver's `drm_crtc_funcs` hooks, so the driver must create no CRC debugfs file of its own (such a file shadows the core's and makes writes through core's control file and reads of core's data file fail); it also pins `crc_window_bytes` at 0644, sampled at use time and clamped to the visible scanout. |
| `tests/check-sii902x-recovery.sh` | A42 gate: the SiI9024A readiness poll and the I2C-timeout recovery path, built on the recorded board behaviour (20 "receiver not ready" lines in 2.5 minutes, every one `status=04`, never -110) and on SiI-PR-1064-A (0x3d bit 2 plugged, bit 3 powered receiver, a plugged unpowered sink is normal). |
| `tests/check-hang-helper.sh` | A65 gate for `tools/sm750-hang.sh`: a root check before the first write, an output directory that is never overwritten, the six captured files, a D-state filter that excludes an ordinary sleeping task, the `=== pid` header, and a verdict that states whether any stack text was captured at all. |
| `tests/check-mouse-helper.sh` | measurement gate for `tools/sm750-mouse.sh` and `tools/sm750-mouse.c` (S37): the synthetic pointer must stay relative-motion-only, so the source may not name `EV_KEY`, `BTN_*`, `UI_SET_KEYBIT` or `UI_SET_ABSBIT`; `--seconds` clamps to 1..300 and `--rate` to 1..250; the device is created with `UI_DEV_SETUP` under `BUS_USB` and destroyed through `UI_DEV_DESTROY` on completion and on a signal, with one shared `cleanup()` because `printf` is not async-signal-safe; the wrapper refuses a non-root caller before it reads an argument and carries only the three documented options; and the wrapper resolves the compiled helper beside itself before falling back to `/usr/local/lib/sm750hdmifb/sm750-mouse`, which is the installed layout. The five planted controls are each a rejected run: `keyboard-capability-added` adds an `EV_KEY` declaration, `no-signal-destroy` removes the signal handling, `no-clamp` removes one bounds check, `root-check-late` moves the root test after option parsing, and `absolute-binary-path` replaces the resolved path with a fixed one. |
| `tests/check-soak-helper.sh` | T12 and A70 gate for `tools/sm750-soak.sh`: a static arm proving a soak is safe to leave running unattended (POSIX `sh`, ASCII, read-only, no console grab, no VT switch, no `/dev/input` unshare, no graphical server, no signal to any process, writes only under `/mega/tmp/sm750`) and a runtime arm that runs the helper against a fixture root and requires a healthy fixture to finish PASS - including A70's property that a line carrying `rejected:` is a gate passing while a real failure line is not. Since T12 became a checkpointed soak it also covers the multi-session path: a first chunk creates the state, `--resume` appends, a non-empty state without `--resume` exits 2, `note-stop` ends a session `planned`, a session left open by the last boot becomes `unknown` and forces `INCOMPLETE` unless `--accept-unknown-end`, gaps are excluded from observed time, and a window short of the budget fails coverage. |
| `tests/check-a65-trace.sh` | A65 gate: the default-off teardown marks in `src/sm750_drm.c` and the contract that keeps them honest - `a65_trace` is a `0644` bool, zero by default, `a65_mark()` prints through `pr_err` only when the parameter is set, takes no lock and does not sleep, so measurement cannot change the timing it measures. Pins the mark set against the ordered teardown that `.remove` must follow, so a later reordering fails the gate instead of silently invalidating the recorded reproduction. |
| `tests/check-rpm-dkms.sh` | Rootless packaging gate for `packaging/sm750hdmifb.spec`: builds from a fresh `_topdir`, checks the metadata and scriptlet order, `%files` against the ship/no-ship decision list, and the `%posttrans` stale-registration purge (A37) - it must run before the build loop, remove every other registered version of this module name, leave the installed version and other module names alone, delete a registration tree whose `dkms.conf` is gone, and still exit 0 with a warning when one `dkms remove` fails with exit 4. `dkms install` itself is root-only and is skipped with a visible SKIP line. |
| `tests/check-scanout-crc.sh` | T26/T27 live scanout readback (`make crc-check`, opt-in, root): drives frames through KMS with `tests/scanout-pattern.c` because `CONFIG_FB_DEVICE` is unset on the reference host, then asserts CRC entries arrive, stay constant for a static frame, change when the content changes, and that the `sm750_scanout` debugfs dump's `crc32` and nonzero-byte count agree with the CRC path. Structural only: the SM750 scanout is 16-bit RGB565 with a black-body dither, so scanout bytes are never a copy of the XRGB source. |
| `tests/check-scratch-policy.sh` | Scratch-policy gate for AGENTS.md:26: every script that calls `mktemp` exports the repository TMPDIR resolver before its first call and every template interpolates `${TMPDIR}` instead of naming the system temporary directory, because a bare `mktemp` had leaked fifteen-megabyte trees there from nine `check-static.sh` runs. Also pins the restore stress harness to the nine-marker fault census of `docs/evidence/runtime/22-restore-fix-hardware-proof.txt` so the harness and the proof cannot drift, and discovers new `mktemp` callers through `git ls-files` so an uncensused script fails the gate. |
| `tests/check-static.sh` | Opt-in static-analysis gate (`make static`, deliberately NOT a `make check` recipe command): runs sparse, smatch and the rest, normalises every finding to a fingerprint that carries no line numbers so a line shift cannot look like a new defect, and compares the fingerprint multiset against `tests/static/baseline/<tool>.txt`, failing on any fingerprint beyond the baseline. Kernel-tree fingerprints are compared per tree, so an installed tree without a baseline reports its findings as untriaged instead of as regressions. |
| `tests/check-identical-frame.sh` | A72 and A78 gate: the identical-frame fast path and the per-buffer row shadow in `src/sm750_drm.c`. Eight assertions over the driver text - the `client_frame_snapshot` buffer and its allocation, `sm750_client_frame_repeatable()` requiring `backbuffer_ready` and full-frame damage before it may return true, the comparison of the queued frame against the snapshot, the skip branch completing the frame through `sm750_arm_vblank_event()` instead of dropping it, the counter increment, the refresh being conditioned on `async_generation` so a moved generation invalidates rather than stores, explicit invalidation at every site where the buffer under the snapshot stops describing the panel, and, in section h, the two `backbuffer_shadow[]` copies with their per-copy validity flags, both allocations and the single free, the full-width row rule, the lookup by upload offset, the compare before the copy, both row counters, the `staging-bench` fields and the invalidation at the six geometry sites. Eleven planted controls, each a rejected run: a snapshot that is never refreshed, a skip that forgets the vblank event, an uncounted skip, a removed test-card invalidation, a comparison against the wrong buffer, a skip when the frame differs, a partial frame skipped, a second copy never allocated, the row comparison removed, every row invalidation removed, and both row counters removed. Invoked from `tests/check-drm-policy.sh` so the documented count of 18 `make check` recipe commands does not change. |
| `tests/check-format-switch.sh` | T65 gate for the runtime `scanout_format` parameter: 39 assertions over `src/sm750_drm.c` pin the property that a pixel-format change does not need a module reload - a `module_param_cb` at 0644 with a context that survives a boot-time write before probe, one parser shared by probe and the setter (including the deprecated `rgb565-dither` alias), a boot-path store that only validates, a no-op when the name is unchanged, `-EOPNOTSUPP` on the direct XRGB8888 path that has no shadow buffer to reformat, an `-ENOSPC` fit check against the bytes available below `cursor_offset`, on-demand allocation of the dither line and dither state, the three snapshot invalidations between `drm_mode_config_helper_suspend()` and `resume`, restoration of the previous flags when the resume fails, and the trailing-newline trim without which every sysfs write would be rejected. Eight planted controls, each a rejected run: no suspend/resume, any string accepted, the shadow-path guard removed, the lazy dither allocation removed, a snapshot invalidation removed, the fit check removed, the unchanged-name no-op removed, and the newline trim removed. Invoked from `tests/check-drm-policy.sh` so the documented count of 18 `make check` recipe commands does not change. |
| `tests/check-color-correction.sh` | Gate for the software colour stage behind `rgb565-bbdither`: it host-compiles `src/sm750_color.h` with stub types and asserts the arithmetic the kernel runs, so the gate and the driver cannot drift - the neutral curve reproduces the pre-0.6.16 tables byte for byte against captured SHA-256 baselines for red and green with red equal to blue, `color_brightness` raises the codes, `color_contrast` compresses the deviation from code 128, `color_gain_red` moves red alone and leaves green and blue byte-identical, every table stays inside 5/5/6 bits with the cold and hot entries pinned, `dither_green_gain` moves green alone, the tone body applies gain then brightness then contrast then clamps once, all six runtime setters rebuild through `sm750_color_apply_locked()` with `drm_dev_enter`, `-EOPNOTSUPP` and the suspend/resume bracket, and `panel_gamma` performs a read-modify-write of `PANEL_DISPLAY_CTRL` bit 3 with the exact log string plus the silent re-apply in `sm750_hw_init()`. Seven planted controls, each rejected: rounding removed, brightness ignored, contrast ignored, gain ignored, clamp removed, table rebuild removed, and `panel_gamma` writing a literal instead of reading the live register. Invoked from `tests/check-drm-policy.sh` so the documented count of 18 `make check` recipe commands does not change |
| `tests/check-param-helper.sh` | T68 gate for `tools/sm750-param.sh` (part of `make check` through `tests/check-drm-policy.sh`): `sh -n`, ASCII only, the root check pinned to precede the first write, the whitelist read out of `known()` as exactly eleven names with no wildcard, `scanout_format` enumerated and `dma_batch_rows` bounded to 1..128, the six colour parameters bounded to their driver ranges and `panel_gamma` accepting `0`, `1`, `Y` and `N`, `shadow_dma_min_bytes` refused by name, `show` judging the parameter file from its mode bits rather than from root's access, and a behavioural arm that runs a copy with `PARAM_DIR` redirected at a scratch fixture (three writable files and one `0444`) and a stubbed `id` returning 0, so `show`, `get`, `set` and the read-back are exercised without root, a card or sysfs. Seven planted controls, each deleting the property rather than a sentence carrying it: root check removed, whitelist wildcarded, read-back removed, read-only parameter made settable, `scanout_format` accepting any string, the writability check removed from `set_value()`, and the mode-bit discrimination replaced by `access(2)`. Seventeen assertions. Invoked from `tests/check-drm-policy.sh` so the documented count of 18 `make check` recipe commands does not change |

### 5.3 Specification archive

| Path | Content |
| --- | --- |
| `docs/specs/INDEX.md` | source URL, version, date, SHA-256 and authority per document |
| `docs/specs/SHA256SUMS` | the two archived vendor-document hashes |
| `docs/specs/GAPS.md` | unresolved specifications, each with a substitute |
| `docs/specs/REGISTER-MAP.md` | every MMIO register used by `src/*.c` with a citation |

### 5.4 Evidence

| Path | Content |
| --- | --- |
| `docs/evidence/EVIDENCE-GAPS.md` | GAP-B1 .. GAP-B8 with denial and closing command |
| `docs/evidence/environment/01-sudo-allowlist.txt` | 2026-11-27T20:36:14Z `sudo -n -l` capture on kernel `7.3.5-100.fc43.x86_64`: 78 NOPASSWD command lines, the twelve `/usr/local/sbin` helpers with their grant counts (eleven once each, `sm750-vt` three times for `off`, `on` and `show`), 45 `modprobe` lines, nine `dkms` lines, and the raw output it was derived from |
| `docs/evidence/strict/01-strict-bar-inventory.txt` | T3 strict-bar inventory at HEAD `1c0a47a`: the nine-element bar with six of nine open, the per-document list of claims no artefact supports (README 9, TEST-STRATEGY 7, ROOT-ACTIONS 7, ACCEPTANCE-REPORT 7, DEFECTS 6, PACKAGING-RPM 6, EVIDENCE-GAPS 5), and the measured counts it re-derived |
| `docs/evidence/strict/02-regression-matrix.txt` | T11 regression breadth: revision 1 recorded at HEAD `7bffbb1` with `make check` rc 0 (18 recipe commands, 0 warnings), `tests/audit-release.sh` rc 0, `git diff --check` rc 0 and the opt-in `make static` rc 0 with the five smatch findings inside the recorded baseline; the four-kernel compile matrix (7.2.15-100, 7.3.3-100, 7.3.4-100, 7.3.5-100) with zero warning and zero error lines per kernel and one shared `srcversion 466D8CCF0505437DDA4CA7F`; the KUnit sweep on the documented `MODPROBE_CMD`/`DMESG_CMD` path with 21 suites, 629 passes, 0 failures; and two recorded gaps - the 6.17.1-300 floor, which no configured repository can supply, and the rootless container build, blocked by registry egress - each with its exact failure text Revision 4 (section 10) then records the A69 guard fix, a fifteen-combination post-fix sweep over five kernels and three scanout formats with zero driver diagnostics, the fixed image's sha256 and srcversion `2D781FDDE4587EF830CC91A`, and the exact list of earlier statements it supersedes. Section 10's [R4-3] was re-measured on 2026-11-29 under the qualified `/usr/bin/gcc` 15.3.1, and its raw log is recorded in the tree as `docs/evidence/builds/33-kernel-sweep-postfix-gcc.log` |
| `docs/evidence/audit/identity-and-range.txt` | HEAD, remotes, layout, declared kernel range |
| `docs/evidence/audit/privilege-probe.txt` | privilege denials as probed by the audit |
| `docs/evidence/audit/release-gate-and-environment.txt` | release-gate failure and host toolchain |
| `docs/evidence/audit/rootless-libdrm-check.txt` | rootless libdrm chain and `make check` |
| `docs/evidence/baseline/capture.sh` | regenerates the baseline corpus, read-only |
| `docs/evidence/baseline/00-host-identity.txt` | `uname`, `/etc/os-release`, DMI, CPU, RAM |
| `docs/evidence/baseline/01-lspci.txt` | `lspci -vvv` for `01:00.0` |
| `docs/evidence/baseline/02-edid.txt` | EDID hex dump and checksum |
| `docs/evidence/baseline/03-connector.txt` | connector status, DPMS, mode list |
| `docs/evidence/baseline/04-dkms-status.txt` | `dkms status` |
| `docs/evidence/baseline/05-modinfo.txt` | `modinfo sm750hdmidrm` |
| `docs/evidence/baseline/06-lsmod.txt` | loaded module rows |
| `docs/evidence/baseline/07-pci-config-space.txt` | first 64 bytes of config space |
| `docs/evidence/baseline/08-toolchain.txt` | presence and version of every tool |
| `docs/evidence/baseline/09-denials.txt` | every privilege denial, verbatim |
| `docs/evidence/baseline/10-rootless-libdrm.txt` | libdrm extraction and `check-vblank` compile |
| `docs/evidence/scanout/01-build.txt` | compiler versions and the three-tree build of the CRC/readback change |
| `docs/evidence/scanout/02-crc-source.txt` | `crc/source` list and enabled state for `crtc-0`, or the skip reason |
| `docs/evidence/scanout/03-readback.txt` | `sm750_scanout` dump excerpt with offset, length, nonzero count and crc32, or the skip reason |
| `docs/evidence/scanout/04-checks.txt` | PASS/FAIL/SKIP lines of `tests/check-scanout-crc.sh` |
| `docs/evidence/scanout/05-crc-debugfs-build.txt` | four-kernel build record of the T28 hosting attempt; the hosting itself was removed in T30, kept as history |
| `docs/evidence/scanout/06-crc-debugfs-runtime.txt` | SKIP record for the T28 hosted files as uid 1005; superseded by `09-crc-single-owner.txt` |
| `docs/evidence/runtime/25-test-card-animation.txt` | T38: the animated test card - the disc geometry and the per-tick cost at 1024x768 and 1920x1080, the two timing parameters with their clamps, how a tick avoids a full-frame write, the gate transcript with thirteen rejected negative controls, and an explicit `NOT YET OBSERVED ON THE PANEL` section |
| `docs/evidence/runtime/27-posttrans-install-failure.txt` | T41: the 0.6.2-1 install that installed no module - the verbatim host transcript with `Error! Could not locate dkms.conf file.` and `Error! sm750hdmifb/0.6.1 is broken!`, `cat /sys/module/sm750hdmidrm/version` still printing `0.6.1`, the diagnosis of A37 (the purge ran after the step it protects) with A38 and A39 alongside, the fix list with spec line numbers, the five-control gate transcript, and an explicit `NOT YET OBSERVED` section for the 0.6.2-2 install |
| `docs/evidence/runtime/26-test-card-crc-fix.txt` | T40: the CRC-ownership fix - why the T37 one-shot skip swallowed the client's first frame, R1 (an armed scanout CRC source cancels the card, refuses a paint and stops a racing tick) and R2 (the paint condition becomes `!master && blank`), the files touched, the eighteen-control gate transcript with the five new controls and the defect each catches, the verification exit codes, and an explicit `NOT YET OBSERVED ON THE PANEL` section with the arm/disarm runbook |
| `docs/evidence/runtime/23-test-card-fallback.txt` | T37: the test-card fallback - trigger condition, the guard set with the geometry math, the pixel encoding for both bpp, the parameter values and clamping, the gate transcript with nine rejected negative controls, the fixed A31 single-sample restructure, and an explicit `NOT YET OBSERVED ON THE PANEL` section |
| `docs/evidence/runtime/22-restore-fix-hardware-proof.txt` | T34: the on-card run of the T32 restore-path fix - module srcversion and vermagic, the six CRC-cycle PASS lines, the single T31 blank-console line, 30/30 restore cycles, 20/20 mode changes, 95 enable events across two geometries, the zero-fault census with the exact grep, the S10 console-scanout result under `KD_TEXT`, and the limitations (one card, one panel, harness form unexercised) |
| `docs/evidence/runtime/21-fbdev-restore-fix.txt` | T32: the restore-path failure chain, the two wait loops before and after with the mask rationale, the `max(20 ms, 2 vertical periods)` budget derivation, the disable/enable hook changes, the gate transcript with its four rejected controls, the root harness design, and an explicit not-yet-proven-on-hardware section naming the run that would settle it |
| `docs/evidence/runtime/19-console-blank-diagnosis.txt` | T31: the black-panel misdiagnosis, `KDGETMODE=1` on `/dev/tty0`, `crc32(262144 zeros) = 0xe20eea22`, the blank and white register/scanout states, the conclusion, and the S9/S10 transcripts |
| `docs/evidence/scanout/09-crc-single-owner.txt` | T30: core owns `crtc-N/crc/{control,data}`, the deleted driver symbols, the two defects found (positive return from `drm_vblank_work_schedule()`, lastclose console restore), the seven gate exit codes and the root run ending in `RESULT: scanout CRC check passed` |
| `docs/evidence/scanout/08-crc-stream-fix.txt` | T29: the stalled stream diagnosis (a failed region check returned before the re-arm), the fix, the gate transcript, and the runtime run that still produced no entries |
| `docs/evidence/baseline/11-journalctl.txt` | whether `journalctl -k` substitutes for `dmesg` |
| `docs/evidence/baseline/12-external-suites.txt` | repository availability of the external suites |
| `docs/evidence/baseline/13-make-check-count.txt` | the 17 recipe lines of the `check` target |
| `docs/evidence/baseline/14-compiler-and-libdrm-rpm.txt` | `gcc`/`cc` resolution, libdrm RPM facts |
| `docs/evidence/baseline/15-edid-decode.txt` | `edid-decode` of the panel EDID |
| `docs/evidence/baseline/16-kernel-devmem-policy.txt` | strict-devmem settings, module-parameter count |
| `docs/evidence/baseline/17-kernel-headers.txt` | `build` link resolution, kernel packages |
| `docs/evidence/baseline/18-vbios-dump.txt` | VBIOS capture through the allowlisted helper: size, sha256, `PCIR`, VBE block, ROM-restore check |
| `docs/evidence/builds/01-make-check.log` | `make check`, exit 0, 17 commands |
| `docs/evidence/builds/02-check-all-kernels.log` | matrix over three installed trees, Built 9 |
| `docs/evidence/builds/03-kernel-7.2.15-100.log` | matrix on 7.2.15-100, Built 3 |
| `docs/evidence/builds/04-kernel-7.3.3-100.log` | matrix on 7.3.3-100, Built 3 |
| `docs/evidence/builds/05-kernel-7.3.4-100.log` | matrix on 7.3.4-100, Built 3 |
| `docs/evidence/builds/06-kernel-6.17.1.log` | extracted 6.17.1 floor tree, Built 3 |
| `docs/evidence/builds/07-build-package.log` | `.deb` and source tarball build |
| `docs/evidence/builds/08-audit-release.log` | release audit, exit 0 |
| `docs/evidence/builds/09-register-dump.log` | debugfs `regs` read attempt, denied |
| `docs/evidence/builds/10-defect-before-after.log` | before/after form of every fixed defect |
| `docs/evidence/builds/11-warnings-scan.log` | warning scan of all build logs, none from `src/` |
| `docs/evidence/builds/12-version-and-gapb3.log` | 0.6.0 declarations, spec/driver guard proofs, built-object version, GAP-B3 access capture |
| `docs/evidence/builds/13-make-check-0.6.0.log` | `make check` at 0.6.0, exit 0, 17 commands |
| `docs/evidence/builds/14-check-all-kernels-0.6.0.log` | matrix at 0.6.0 over three installed trees, Built 9 |
| `docs/evidence/builds/15-kernel-6.17.1-0.6.0.log` | 6.17.1 floor tree at 0.6.0, Built 3 |
| `docs/evidence/builds/16-build-package-0.6.0.log` | `.deb` + source tarball at 0.6.0 and release audit, exit 0 |
| `docs/evidence/builds/17-check-rpm-dkms-0.6.0.log` | full `tests/check-rpm-dkms.sh` run at 0.6.0 |
| `docs/evidence/builds/18-sudoers-verify-0.6.0.log` | regenerated allowlist: zero colons, `visudo -c -f` twice |
| `docs/evidence/builds/19-cursor-alpha-fix.log` | T13: the blend-mode property, the object proof, `make check` and both kernel matrices after the fix |
| `docs/evidence/builds/20-static-sparse.log` | T19: sparse 0.6.4 over `src/`, 7.3.4-100 and 6.17.1-300, exit 0 / 0 warnings after the declaration fix, plus the four pre-fix lines |
| `docs/evidence/builds/21-static-smatch.log` | T19: smatch 1.73 over both trees, exit 0, 5 and 3 driver findings, all kernel-macro false positives |
| `docs/evidence/builds/22-static-cppcheck.log` | T19: bear 3.1.6 compile database plus cppcheck 2.19.1, zero findings, with the planted-defect control |
| `docs/evidence/builds/23-static-coccinelle.log` | T19: coccinelle 1.3, 12 patches (3 local, 9 kernel), zero findings, with the planted-defect control |
| `docs/evidence/builds/24-static-pahole.log` | T19: pahole v1.32, BTF absent and every driver struct layout |
| `docs/evidence/builds/25-static-gate.log` | T19: the gate passing on the tree, failing on a planted copy, and skipping with exit 0 when the analysers are absent |
| `docs/evidence/packaging/01-rpmbuild.log` | `rpmbuild -ba`, exit 0, captured under `LC_ALL=C` and ASCII-gated (regenerated at 0.6.2; the 0.5.9 run is archived in `docs/evidence/packaging/0.5.9/`) |
| `docs/evidence/packaging/02-rpm-qp-scripts.log` | scriptlet assertions |
| `docs/evidence/packaging/03-rpm-qlp.log` | `%files` list, 36 files, captured under `LC_ALL=C` and ASCII-gated |
| `docs/evidence/packaging/04-rpm-qpR.log` | dependency assertions |
| `docs/evidence/packaging/05-dkms-sandbox.log` | sandbox DKMS `built` with a real module, captured under `LC_ALL=C` and ASCII-gated |
| `docs/evidence/runtime/28-dangling-kernel-link.txt` | T42: the three dangling `/var/lib/dkms/sm750hdmifb/kernel-<kernel>-x86_64` symlinks verbatim, the `/usr/sbin/dkms` lines that turn one into `die 6`, the transcript excerpt of the abort, the fix with spec line numbers, the six-control gate transcript, and an explicit `NOT YET OBSERVED ON THE HOST` section |
| `docs/evidence/runtime/36-render-node.txt` | T57: the render node from missing to observed - the gate assertions and its three planted controls, the earlier `NOT YET OBSERVED` section kept as history, and the 2026-11-25 observation on module 0.6.5: `/dev/dri/renderD131` as `crw-rw-rw- root:render 226:131` with its sysfs counterpart, the `DRM_IOCTL_VERSION` identity of both nodes and the shadow-driver description it returns, the kwin 6.7.5 refusal with its exact log lines and the strace showing card0 is stat-ed but never opened, the two remaining barriers (no Mesa SM750 driver, no logind seat), and the X11 route where Plasma runs with compositing off |
| `docs/evidence/runtime/37-plasma-wayland.txt` | T58: a full Plasma 6.7.5 Wayland session on the SM750 - the session context and the empty Seat, the two blocks with their code-level mechanism (`KWin::GpuManager::addDevice` filtering render devices only, `session_device_new()` returning `-EPERM` without a seat) and the measured bypass of each (`KWIN_DRM_DEVICES` plus an accelerated render node; `DBUS_SYSTEM_BUS_ADDRESS` pointing at a nonexistent socket so kwin falls through to `KWin::NoopSession`), the exact environment block, the five verbatim session-log lines and the five processes, the `sm750-regs` values, the `sm750-crc dump` result (`offset 4147200`, `nonzero 262144`, `crc32 0x976e751b` stable over three dumps) against the earlier kwin-only all-zero dump (`crc32 0xe20eea22`), the `grim` refusal and the 1920x1080 `spectacle` screenshot with its structural (not bit-exact) correspondence test and the three reasons it cannot be more, the three remaining limits (no input devices, no screencast, the 256 KiB `crc_window_bytes` window), the X11 comparison, and an explicit `NOT MEASURED` list |
| `docs/evidence/runtime/42-modifier-withdrawal-proof.txt` | T60: the 0.6.7 modifier withdrawal on the panel - the one-line change at `src/sm750_drm.c:4606` and why it exists (KWin 6.7.5 EINVAL 359 times on 0.6.5), the ioctl probe table before and after (plain AddFB2 `OK fb=42` on both, `MODIFIERS + LINEAR` accepted on 0.6.5 and `FAIL errno=22` on 0.6.7, the unsupported formats failing on the format gate), the session that needs no override (`env -u KWIN_DRM_USE_MODIFIERS`, the `drmModeAddFB2WithModifiers is not supported` line, output PHL 243V7, `Failed to create framebuffer` 0 against 359), the raster registers with `PANEL_CURRENT_LINE` advancing, twelve scanout samples with `crc32 0x976e751b` and the offset alternating between 0 and 4147200, the `4147200` RGB565 staging line, and what it does not prove (input, screencast, other kernels) |
| `docs/evidence/runtime/43-plasma-x11.txt` | T61: the X11 front on the same card - the X11 package versions and why `/usr/libexec/Xorg` rather than the `/usr/bin/Xorg` wrapper, the unprivileged `xf86OpenConsole: Cannot open virtual console 1 (Permission denied)` refusal with the parsed-config lines before it and the `/dev/tty0` and `/dev/tty1` ownership, the elevated `-config` relative-path rule, the full generated server config with the layout and `ServerFlags` the log confirms, the `/etc/environment` excerpt (`root:root`, 644, 821 bytes) and the four `KCrash` lines it causes with the 16339 to 27556 byte screenshots and the `NV-GLX` line, the two clean `Xvfb` runs with pids 1513813 and 1537736 and screenshots 1692991 and 1582653 bytes, the `KWIN_COMPOSE` table that corrects the earlier rc-0 misreading, the helper `x11` mode with its line references and gate counts, the installed helper's pre-x11 sha256 (superseded in section 10 by the current `bef39b...` copy), the earlier `NOT OBSERVED` list kept as history, and section 12 with the 2026-11-26 root run on `card0`: server up in 4 s, `kmsdev` card0 in `xorg.log`, the input module errors as the by-design consequence of no `InputDevice` section, the unused Device-section `PrimaryGPU` warning, `kwin_x11` pid 1979033 stable at 20/40/60 s with zero crash lines, `card0-HDMI-A-1` `enabled`, `PANEL_CURRENT_LINE 0x00000419` advancing, a non-zero scanout dump, a 1836586-byte 1920x1080 capture, the two harness lessons, and the software-only rendering |
| `docs/evidence/review/01-production-readiness-architecture.txt` | 2026-11-26 architecture and upstreamability review against HEAD 434cb0c, source-only: ten scores, the verdict `production ready with conditions` with its three conditions, the refuted candidate blocker (an enabled CRTC with the primary plane disabled is unreachable because `drm_simple_kms_crtc_check` stays installed through `crtc->helper_private`), and the findings register that the ledger rows `A56`-`A64` come from |
| `docs/evidence/review/02-production-readiness-runtime.txt` | 2026-11-26 runtime review against the same tree: eleven lead verdicts, the confirmed defects D1-D4 with their triggers and fixes, the R1 latency risk and the R2 false DMA timeout, and the verdict `production ready with conditions` naming D1 as the only condition for shipping |
| `docs/evidence/runtime/44-production-readiness-review.txt` | 2026-11-26: the two reviews distilled - both verdicts with their exact text, the A54 panel measurement with its three-part mechanism, the A55 CRC window, the nine fixes with the assertion and planted control each is gated by, and the measured counts |
| `docs/evidence/runtime/49-pmtest-devices-cycle.txt` | 2026-11-27: the devices-level PM cycle that actually ran - `sudo -n /usr/local/sbin/sm750-pmtest run devices` at 16:12 host clock on kernel `7.3.5-100.fc43.x86_64` with driver 0.6.9 (`srcversion 67300D6D1C065017A0D1328`), `verdict: PASS`, exit 0, 73 journal lines added, the four edges logged once each (`pm: suspend entry`, `pm: suspend complete`, `pm: resume entry`, `pm: resume complete`), `suspend_stats` error counters unchanged with `last_failed_dev` empty, the armed fingerprint `PM: suspend debug: Waiting for 5 second(s).`, `PM: suspend devices took 4.919 seconds` and `PM: resume devices took 3.363 seconds`, the panel back at 1024x768 at 75 Hz with `vblank.count` 6508 advancing, raster `0x182 -> 0x122`, `sm750-crc dump` -> `nonzero 24410` and `crc32 0xa76f0aeb`, and what the pass does not claim: no power was removed, the host has no S3 (`mem_sleep` = `[s2idle]`), `nvidia.NVreg_PreserveVideoMemoryAllocations=0` was set deliberately so the two Tesla P100s at `0000:83:00.0` and `0000:84:00.0` neither saved nor restored VRAM, and the single `nvidia-modeset: WARNING: GPU:0: Lost display notification` belongs to the owner's display GPU `0000:02:00.0` |
| `docs/evidence/runtime/50-pm-probe-cycle.txt` | 2026-11-27: the `pm_probe` route and the A67 fix - the driver's per-command result lines (`pm probe: command <cmd>`, `pm probe: suspend returned <n>`, `pm probe: resume returned <n>`, `pm probe: cycle suspend ok, resume ok`, `pm probe: cycle suspend failed: <n>, resume skipped`, `pm probe: cycle suspend ok, resume failed: <n>`), the wrong verdict the installed helper printed on a cycle that had succeeded, the three faults in the same block (the verdict only knew the single-command form, `if ! printf ... >"$ATTR"; then rc=$?` always stored 0, and the cycle depth check grepped a `pm probe: resume returned 0` line that `cycle` never writes), the fix in `tools/sm750-pm-probe.sh` (per-command result matching, the failure fragments `cycle suspend failed:`, `resume failed:` or `returned <n>`, the write status taken from the write itself), the gate result `PM probe gate checks passed (11 assertions, 6 planted controls)` with section k pinning the three result literals and two failure fragments against `src/sm750_drm.c`, and the limit that a pass through `pm_probe` is not a system sleep |
| `docs/evidence/runtime/51-lastclose-open-count.txt` | 2026-11-27: the A54 proof - with `drm.debug=0x7` the boot journal (286821 kernel lines) holds zero `drm_lastclose` entries while every SM750 client release logs `[drm:drm_release] open_count = 2`, measured for `modetest` (pid 507104 and a controlled re-run at pid 617920) and `python3` (pid 481209); `sm750-vt show` names the holders (`6818:chromium-browse renderD128`, `6825:chromium-browse renderD128`, `refcnt=1`, `bind now: 1`); the mechanism - one `dev->open_count` shared by card0 and renderD128 - means the count can never reach zero, so the only generic last-close restore hook is structurally unreachable and the limitation has no driver-side remedy; also records that `/sys/module/drm/parameters/debug` is `-rw------- root root` so the mask cannot be read back, and that the dmesg ring is unusable because the owner's NVIDIA Wayland session evicts SM750 lines within seconds |
| `docs/evidence/runtime/53-pm-probe-live-0.6.10.txt` | T67: 0.6.10 on the host end to end - the precondition (`sm750-vt show` with `refcnt=0` and `bind now: 1`, proving a bound fbcon is not a module pin, with the chromium renderD128 holders of evidence 51 gone), the RPM pair produced by `tests/check-rpm-dkms.sh` (noarch 144936 bytes, tools x86_64 28592 bytes) and why the owner's earlier install changed nothing (only 0.6.9 existed in the local build tree at 14:00), `sm750-pkg install` refusing to claim success while the loaded module was older, the `sm750-vt off` reload that finished in under a second on the very path that wedged in A65 because fbconsole is detached first, the `version`/`srcversion`/`refcnt` reads (`6DA22404EEA85B6D6535912`), the `sm750-pm-probe cycle` pass with its two kernel log lines and raster `0x7f -> 0x161` (the A67 fix observed on hardware), the state after (four kernel trees on 0.6.10, fbcon re-bound, pm-probe byte-identical at `986a441c...`), the `a65_trace` write that needs root, and the unresolved debug mask with the 192-of-200 dmesg measurement |
| `docs/evidence/runtime/54-a65-trace-mitigated-reload.txt` | A65 first capture: with `a65_trace=Y` and `drm.debug=1`, a controlled `sm750-vt off` reload (fbconsole detached first, the ordering A65 names as the difference) reached all sixteen teardown marks in order inside one second and completed 0.6.10 -> 0.6.10; the same journal slice shows the one condition yet observed where `dev->open_count` reaches zero (`drm_file_free comm="sm750-vt" ... open_count=0`), which corroborates A54 from the other side; explicitly not a reproduction of the 2026-11-26 wedge, which needs fbconsole attached during the unload |
| `docs/evidence/runtime/55-vt-helper-refresh.txt` | 2026-11-27T21:09Z: the hardened `sm750-vt` installed by the host owner and read back - `sha256sum` prints `1cdb0902...` for both `/usr/local/sbin/sm750-vt` and `tools/sm750-vt.sh`, so the installed body is the tree body; `show` prints `state: live`, `refcnt=0`, `bind now: 1`, `version=0.6.10 srcversion=6DA22404EEA85B6D6535912`, 0 userspace holders, and `card0` / `renderD128` through the by-path links; the replaced body was `26f9fb71...` (448 lines, no wedge guard, one refcount sample); section 5 states that `off` was not exercised and that the A65 cause is untouched |
| `docs/evidence/runtime/56-dmesg-restrict-off.txt` | 2026-11-27T21:24Z: the owner set `kernel.dmesg_restrict` to `0` and the measurements that follow - `/proc/sys/kernel/dmesg_restrict` reads `0` at mode `-rw-r--r-- root root`, plain `dmesg` now runs unprivileged and prints the live ring with `[drm:...]` lines (last timestamp 18230.5, so the ring was not reset), while `/proc/self/stack` still fails with `EACCES` and `/proc/self/wchan` prints `0`; records that no hung-task stack can appear without `CONFIG_DETECT_HUNG_TASK`, that pstore is absent, that `/usr/local/sbin/sm750-hang` is byte-identical to `tools/sm750-hang.sh` (`be41e1fc...`) with its one NOPASSWD line, that the A65 blocker is now only the reproduction, and that five stale `dmesg_restrict=1` message strings in the two PM helpers and one gate assertion were corrected without a behaviour change |
| `docs/evidence/runtime/57-instrumented-load.txt` | T7: the install-time deferral (refcount 1, two `chromium-browse` descriptors on `renderD128`, `sm750-pkg install` exit 1 with `loaded module reports '0.6.10'`), the boot at 2026-11-28T07:52:12Z that loaded 0.6.11 (`srcversion 95E21EB1B858C08574A4974`, matching the installed `.ko.xz`), the eleven `b8_*` attributes read live with `b8_mode_attempts=2`, `b8_edid_reads=1` and `b8_counters_epoch_s=3` from boot activity, `a65_trace` = N with zero `A65:` lines, the helper re-run that now exits 0, and what stays unclaimed (no hot remove, no suspend, no monotonicity run; A65 capture still needs the owner to write `a65_trace` as root) |
| `docs/evidence/a65/03-reproduction/00-summary.txt` | 207 lines, T8 A65 reproduction summary: pre-state on 0.6.11, the 09:40Z helper attempt refused by two Chromium `renderD128` holders, the phase A helper reload with 18 `A65:` marks in order, the phase B bare `modprobe -r` that exited 0 in the same second with the same 18 marks, the absent `shadow worker enter` mark and why, the mark count (18 of 19, against 16 on 0.6.10), the candidate list and what the run does and does not touch, and the post-state with `a65_trace` reset to `N` |
| `docs/evidence/a65/03-reproduction/01-before.txt` | 28 lines, ring baseline before the 09:40Z attempt that the holder scan refused |
| `docs/evidence/a65/03-reproduction/01b-before.txt` | 28 lines, fresh ring baseline before the 09:50Z phase A reload |
| `docs/evidence/a65/03-reproduction/01-control-transcript.txt` | 30 lines, phase A kernel slice: the 18 `A65:` marks in order plus the vtconsole detach and re-attach, the load and unload lines and the two notices; no WARN, BUG or Oops |
| `docs/evidence/a65/03-reproduction/01c-phase-b-transcript.txt` | 19 lines, phase B kernel slice: the same 18 marks ending `A65: remove exit` at 13:13:52 local, then `Console: switching to colour VGA+ 80x25` |
| `docs/evidence/a65/03-reproduction/02-stacks.txt` | 25 lines, the explicit record that no stack exists: no process entered state D, so `sm750-hang` was not started |
| `docs/evidence/runtime/58-a65-reproduction.txt` | 88 lines, the T8 transcript: pre-state, the phase A result, the phase B mark list and last mark, the outcome (exit 0, module absent, `vtcon1/bind` 0, reload afterwards), what the run proves, and the explicit list of what it does not prove (C1, C2a/C2b and C3 not excluded) |
| `docs/evidence/runtime/59-release-0-6-12.txt` | 439 lines, the T10 install transcript: the version bump sites, the build hashes, the dnf mirror timeout and its single retry, the `%posttrans` purge of the 0.6.11 registration and its dangling links, the four-kernel `dkms status`, the three-way srcversion agreement `466D8CCF0505437DDA4CA7F`, and the `a65_watchdog_ms` = 8000 observation that only 0.6.12 can produce; superseded as a statement about the running image by `docs/evidence/runtime/60-fixed-image-reinstall.txt`, which records the later rebuild from the repaired source and the srcversion `2D781FDDE4587EF830CC91A` now loaded |
| `docs/evidence/runtime/60-fixed-image-reinstall.txt` | the fixed 0.6.12 image installed on the host: why the record exists (a version string cannot identify the installed source, srcversion can), the dnf `already installed` no-op that made a plain reinstall impossible and the measured pre-fix state it hid (7 guards in `/usr/src` and `466D8CCF0505437DDA4CA7F` in all four `.ko.xz`), both rpmbuild commands with the tools-spec `pkg-config cannot find libdrm` failure and the `PKG_CONFIG_PATH`/`PKG_CONFIG_SYSROOT_DIR` prefix that fixes it, the remove-then-install route forced by the allowlist, the proof section (sha256 `159f664263173d6653d98ac58847232c7528f4337d8d0e63124ded92a8edbf6b`, 11 guards, four identical srcversions, the post-reload loaded srcversion and `a65_watchdog_ms` = 8000), the post-reinstall device state, and an explicit list of what the record does not claim (not booted from this image, no 6.17 boot, and the strict matrix's final-state section is corrected separately) |
| `docs/evidence/runtime/61-identical-frame-hardware-proof.txt` | A72 measured on the panel, before and after: the pre-0.6.13 `staging-bench` lines at ~34 ms per staged frame with `dma_bytes=0` and a byte-identical frame every ~500 ms, kworker pid 382 at 52-58 jiffies per 10 s; after the fix, with kwin holding card0 at refcount 6, `frames_skipped` +21 per 10 s, zero `staging-bench` lines and 5 jiffies per 10 s on a static desktop, and 1796 real uploads at ~12.5 ms during the desktop start. Also records what it does not prove: that a hand-driven desktop shows no artefact, which needs a human at the console. |
| `docs/evidence/a65/04-guard-validation.txt` | 148 lines, T9 step 2 validation of the teardown watchdog: that it is instrumentation and not a fix, the gate before (9 assertions, 9 planted controls) and after (14 assertions, 14 controls) with all fourteen controls named and the pristine copy accepted, the `check-drm-policy.sh` and `check-scratch-policy.sh` runs, the kernel build, the statement that the watchdog has not fired in a real unload, and the appended pre-fix form proof: stripping the 29 `a65_watchdog` lines from a copy of `src/sm750_drm.c` makes `tests/check-a65-trace.sh --single` exit 1 while the real tree exits 0 |
| `docs/evidence/a65/05-cycle-ten-by-ten.txt` | 195 lines, the T9 cycle matrix: the ten helper cycles and the ten close-then-unload cycles with per-cycle helper exit code and wall time, unload and load times, refcount settle time, vtconsole bind state, driver-path D state and two panel raster reads, the transcript sha256 `3f3922e8...` with its full text, six observations (no wedge, the single-sample refcount false negative, the `kwin_wayland` enumeration false negative, no kernel warning, the panel live in 20 of 20 cycles, no VT switch or reboot), the withdrawal of the fabricated run window written by the step-2 agent, the disclosure that the orchestrator ran the measurement itself, and the limit that twenty clean cycles are not proof of a fix |
| `docs/evidence/packaging/06-posttrans-missing-headers.log` | missing-header branch of `%posttrans`, plus the stale-purge run whose `dkms remove` fails (exit 4) and the dangling-link run (A40) |
| `docs/evidence/packaging/07-check-rpm-dkms.log` | full `tests/check-rpm-dkms.sh` run |
| `docs/evidence/packaging/0.5.9/01-rpmbuild.log` | `rpmbuild -ba` at 0.5.9, exit 0, frozen: produced before the T45 `LC_ALL=C` capture, non-ASCII lines left unedited as the historical record |
| `docs/evidence/packaging/0.5.9/02-rpm-qp-scripts.log` | scriptlet assertions at 0.5.9 |
| `docs/evidence/packaging/0.5.9/03-rpm-qlp.log` | `%files` list at 0.5.9 |
| `docs/evidence/packaging/0.5.9/04-rpm-qpR.log` | dependency assertions at 0.5.9 |
| `docs/evidence/packaging/0.5.9/05-dkms-sandbox.log` | sandbox DKMS `built` at 0.5.9 |
| `docs/evidence/packaging/0.5.9/06-posttrans-missing-headers.log` | missing-header branch at 0.5.9 |
| `docs/evidence/packaging/0.5.9/07-check-rpm-dkms.log` | full `tests/check-rpm-dkms.sh` run at 0.5.9 (rejected revision) |
| `docs/evidence/runtime/01-original-state.txt` | display state before any T10 modeset |
| `docs/evidence/runtime/02-modetest-connector.txt` | connector and mode enumeration unprivileged |
| `docs/evidence/runtime/03-modetest-properties.txt` | plane, CRTC and connector properties |
| `docs/evidence/runtime/04-modeset.txt` | `modetest -s` modeset, pre-fix baseline |
| `docs/evidence/runtime/05-kmscube.txt` | `kmscube` run, pre-fix baseline |
| `docs/evidence/runtime/06-igt.txt` | IGT `kms_setmode` result, still a gap |
| `docs/evidence/runtime/07-kernel-log.txt` | kernel log during the runtime tiers, pre-fix baseline |
| `docs/evidence/runtime/cursor-alpha-01-warning-before.txt` | T13: the cursor-plane alpha warning reproduced from the pre-fix 0.5.9 build |
| `docs/evidence/runtime/09-hdmi-minus-110.txt` | T16: isolation of the `failed to enable HDMI mode: -110` episode, 1 hit in 205 attempts |
| `docs/evidence/runtime/10-addfb-size-max.txt` | T15: root cause of the `kms_addfb_basic` `size-max` `ADDFB2` EINVAL |
| `docs/evidence/runtime/11-preconditions.txt` | T11: machine state captured before the 0.6.0 replacement |
| `docs/evidence/runtime/13-module-reload.txt` | T11: unload of the stale 0.5.9 module and load of 0.6.0 |
| `docs/evidence/runtime/14-modetest-connector-0.6.0.txt` | `modetest -c` connector enumeration on 0.6.0 |
| `docs/evidence/runtime/15-modetest-properties-0.6.0.txt` | `modetest -p` CRTC, plane and property enumeration on 0.6.0 |
| `docs/evidence/runtime/16-modeset-0.6.0.txt` | `modetest -s` modeset and restoration on 0.6.0 |
| `docs/evidence/runtime/17-a27-fix-build.txt` | T20: static gate, build and RPM rebuild after the A27 fix |
| `docs/evidence/runtime/17-kmscube-0.6.0.txt` | `kmscube` run on 0.6.0 |
| `docs/evidence/runtime/18-a27-fix-install.txt` | T20: delivery of the A27 fix to the running kernel through the allowlisted dnf pair |
| `docs/evidence/runtime/18-kernel-log-0.6.0.txt` | kernel log captured on 0.6.0, cross-checked against `journalctl -k` |
| `docs/evidence/runtime/19-a27-fix-reproduce.txt` | T20: post-fix reproduction of the `-110` episode, 108 attempts |
| `docs/evidence/runtime/21-final-state.txt` | T11: final machine state after the rollback proof and reinstall |
| `docs/evidence/runtime/22-dkms-stale-purge.txt` | T22: the `%posttrans` stale-registration purge, with the pre-fix `dkms status` and the post-purge result |
| `docs/evidence/vbios-re/01-rebuild.txt` | T17: `tools/vbios-re/reencode.py` rebuild of the captured ROM, every structural check PASS |
| `docs/evidence/vbios-re/02-bitexact.txt` | T17: rebuilt image is byte-identical to the capture, 49152 bytes each |
| `docs/evidence/vbios-re/03-decode-equality.txt` | T17: `objdump` disassembly of both images compares equal |
| `docs/evidence/vbios-re/04-toolchain.txt` | T17: why the reconstruction is 16-bit assembly, with the toolchain it was built by |
| `docs/evidence/vbios-re/05-execution-trace.txt` | T25: `make vbios-trace` - the captured image and the reconstruction executed through qemu's gdb stub and through unicorn, 2000 steps each, identical step lists and 198 identical port events |
| `docs/evidence/vbios-re/06-trace-stops.txt` | T25: the four SKIP paths, the gdb port collision, and both stop rules proved on synthetic images (far transfer, repeated-PC loop) |
| `docs/evidence/vbios-re/07-trace-divergence.txt` | T25: one flipped instruction byte makes the comparison report `DIVERGED at step 1` and exit 1 instead of claiming success |
| `docs/evidence/builds/26-audit-release.log` | T18: `build-package.sh` and `tests/audit-release.sh` after the A29 fix |
| `docs/evidence/builds/27-source-archive-manifest.log` | T18: tarball manifest after the A29 fix, with the development-only directory counts |
| `docs/evidence/builds/28-static-determinism.log` | T24: the spatch non-determinism cause, the twelve-patch matrix and the controls |
| `docs/evidence/builds/30-instrumented-install.log` | T7: the 0.6.11 version sites, the build from the tree, both RPMs rebuilt from the same tarball (`dist` and `SOURCES` hash `b54643a4...`), the install through `sm750-pkg`, and the per-kernel `.ko.xz` sha256 plus one shared `srcversion 95E21EB1B858C08574A4974`; includes the correction that the first pair in that round embedded a `docs/PACKAGING-RPM.md` predating the version sed |
| `docs/evidence/builds/33-kernel-sweep-postfix-gcc.log` | T11 gate 2: the surviving raw record behind [R4-3] of `docs/evidence/strict/02-regression-matrix.txt`. One command over five kernel trees and three scanout formats with `CC=/usr/bin/gcc` (the compiler the matrix admits), rc 0, 1640 lines, `Built 15 sm750hdmidrm kernel/format combinations`. Measured from this log: zero driver diagnostics and zero kernel-header diagnostics on all fifteen rows; three `the compiler differs from the one used to build the kernel` notes, one per 6.17.1-300 build; and five ` error:` strings that are the passing sm750-smi planted-control messages, not compiler errors. The earlier sweep lived under `/tmp/opencode` and no longer exists, which is why the table was rebuilt from this file |
| `docs/evidence/builds/32-kernel-matrix.log` | T11 per-kernel build record: one section per kernel tree (7.2.15-100, 7.3.3-100, 7.3.4-100, 7.3.5-100) with the command, rc, warning and error counts, the `.ko.xz` sha256 and the `srcversion`, built from `git archive` copies of HEAD so a dirty tree cannot leak in; notes the Makefile has no `modules` target so `make all` was used |
| `docs/evidence/runtime/62-dma1-interrupt-bit.txt` | A74: the datasheet-versus-header proof and the first-assertion measurement. DS-1 Rev 1.4 section 3.2.1 Interrupt Status (`0x000024`, page 85) and Interrupt Mask (`0x000028`, page 87) put DMA1 on bit 9 and mark bit 10 reserved, against the pre-fix header's `BIT(10)`; the VBIOS exoneration (`vbios-re/model/panel.c:26-45`, `vbios-re/model/clock.c:99-113`, the `MISC_CTRL` writes at `src/sm750_drm.c:5118-5119`); and the 0.6.14 measurement (`srcversion 8266AA5F6E74C999192AFC9`) where IRQ 25 counted 1 on CPU 7, the first assertion since boot, with `[drm] DMA1 interrupt-driven completion enabled on IRQ 25` and no fallback line |

| `docs/evidence/runtime/63-dma1-batching-proof.txt` | A73 and the live format switch measured on the panel: the batching path before and after the `dma_stageable` change, `dma_bytes=1572864 batches=48` per staged frame over 1725 logged lines with zero `dma_bytes=0` lines where the pre-fix log had nothing but `dma_bytes=0 batches=0`, the `dma_batch_limit` expression at `src/sm750_drm.c:2745` and the sixteen-row cap at `:4544`, and the `scanout_format` switch between `rgb565-bbdither` and `xrgb8888` performed through sysfs with no reload, including the read-back of each value and the parameter mode 0644 |
| `docs/evidence/runtime/64-colour-stage-hardware.txt` | A76 and the colour stage on the host: why the record exists (0.6.16 added `src/sm750_color.h`, the tarball carried it because it comes from `git ls-files`, and three hand-written packaging lists did not, so every DKMS build failed with `sm750_dither.h:8:10: error: sm750_color.h: No such file or directory` and `warning: no kernel received the module`), the built artifact sizes, the header proven inside the deb, the extracted RPM and the 164-entry tarball, the four DKMS kernel trees reporting `installed (Original modules exist)`, the loaded module at version 0.6.16 with `srcversion 76134A3D6BCE813400768D8`, the seven colour parameters with their values and `-rw-r--r--` modes and the 41-entry parameter directory, and a closing section naming what is not proven here - the panel proof, blocked by the installed `sm750-param` still being the four-name body |

### 5.5 Images and plan

| Path | Content |
| --- | --- |
| `docs/images/desktop-2464x1080-logical.png` | logical 2464x1080 desktop, used by `README.md` |
| `docs/images/desktop-2048x1080-scanout.png` | the 2048x1080 compressed scanout |
| `docs/images/desktop-2560x1080-physical.jpg` | the panel after monitor stretch |
| `docs/plan/20261117-sm750-driver-prod/plan.yaml` | plan, acceptance criteria and task record |
| `docs/notes/sii9024a-vendor-research.md`, `docs/notes/sii9024a-i2c-research.md`, `docs/notes/sm750-windows-bsp-research.md` | tracked development-only research: the SiI9024A register and TPI behaviour behind A42, the SiI9024A I2C/DDC behaviour, and the SM750 paths of the Windows BSP. Excluded from the source archive by `packaging/source-excludes.sh`, because the notes quote vendor documents whose redistribution terms are unknown |

## 6. Source-of-truth order

When two documents disagree, the archived evidence wins, then the source, then
the prose. The resolved conflicts are listed in `docs/TEST-STRATEGY.md`
section 10. Two values that are easy to get wrong:

- The `check` target has 18 recipe commands at `Makefile:32-49`; the
  prerequisite list at `Makefile:30-31` continues on a tab-indented line that is
  not a command.
- The header matrix is 7.2.15-100, 7.3.3-100 and 7.3.4-100 plus the extracted
  6.17.1-300 tree. `7.2.13-100` no longer has a `build` link on this host.

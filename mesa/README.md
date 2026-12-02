<!-- SPDX-License-Identifier: GPL-2.0-only -->
# Mesa gallium overlay for the SM750

This directory adds an SM750 screen and winsys to Mesa 25.3.6 so that the
stock glvnd EGL stack selects it by the kernel driver name `sm750hdmidrm`
on `/dev/dri/card0`. The driver is linked into `libgallium-25.3.6.so`; no
per-driver DRI object is produced and nothing is installed.

The SM750 has no 3D engine. The screen creates an llvmpipe renderer on top
of the KMS-DRI software winsys and presents through the kernel modesetting
driver, so `GL_RENDERER` stays `llvmpipe` while `EGL_MESA_query_driver`
reports `sm750hdmidrm`.

The screen owns its winsys. `sm750_screen_create()` passes the winsys to
llvmpipe, whose destroy frees only the screen, so the function replaces the
returned `pipe_screen.destroy` with a teardown that runs the llvmpipe destroy
and then `winsys->destroy()`. The creation failure paths destroy the winsys
themselves, so every winsys is freed exactly once.

## Contents

| Path | Purpose |
|---|---|
| `driver/sm750/` | gallium screen: winsys creation, llvmpipe screen, failure path |
| `winsys/sm750/drm/` | KMS winsys wrapper over `kms_dri_create_winsys()` |
| `patches/0001-sm750-gallium.patch` | registration in the standard gallium plumbing |
| `build.sh` | cold unpack, patch, meson setup and ninja build under `WORKDIR` |
| `README.md` | this file |

Mesa itself is not vendored. `build.sh` verifies and unpacks the pinned
`mesa-25.3.6.tar.xz` from the Fedora source package at build time, copies
these in-tree sources over it, applies the patch, and builds out of tree.
Everything is written under `WORKDIR` (default `/mega/tmp/sm750/mesa-gallium`).

## Build

```sh
MESA_TARBALL=/path/to/mesa-25.3.6.tar.xz ./mesa/build.sh --clean --jobs 32
```

The tarball must be the Fedora 25.3.6 release, sha256
`59217efeac3b64e7ced958324b9db7494f1e0741aeb22d780276514cc1b8f206`.
When only the source RPM is available, set `MESA_SRPM` and the script
extracts the tarball member itself. `-Dplatforms=x11` is required: without
it `libgallium` omits the `loader_dri3_*` symbols that `libEGL_mesa` needs.

The build also requires the llvmpipe Gallium driver: `sm750_screen.c` calls
`llvmpipe_create_screen()` directly, and configure fails when
`with_any_llvmpipe` is false. `build.sh` passes
`-Dgallium-drivers=llvmpipe,sm750`.

On a host without `libxshmfence-devel` (the case here) the script writes a
minimal header and pkg-config file under `WORKDIR/pkgshim/` and links the
host's `libxshmfence.so.1`. The shim is not committed and is not a copy of
the library.

A cold build of 1059 targets took 81 seconds on this host and the result is
`$WORKDIR/build-sm750/src/gallium/targets/dri/libgallium-25.3.6.so`.

## Load

```sh
B=$WORKDIR/build-sm750
LD_LIBRARY_PATH=$B/src/egl:$B/src/gbm:$B/src/gallium/targets/dri \
    python3 tools/mesa-gallium/load-probe.py --card /dev/dri/card0 \
    --expect-driver sm750hdmidrm --expect-renderer llvmpipe
```

The probe prints `EGL_DRIVER`, `GL_RENDERER`, `GL_ERROR` and `RESULT`, and
exits non-zero on a mismatch. `SM750_GALLIUM_FORCE_FAIL=1` makes the sm750
winsys fail so the fallback chain can be exercised; it must reach
`kms_swrast`. `GBM_ALWAYS_SOFTWARE=1` selects the software path directly.

## Check

```sh
SM750_MESA_GALLIUM=1 ./tests/check-mesa-gallium.sh
```

The check is opt-in (exit 77 otherwise), asserts that every registration
edit is present in the effective tree, proves that assertion fails on a
tree with the sm750 lines stripped, builds if needed, and runs the native,
forced-failure and always-software probes.

## Licence

The overlay files are GPL-2.0-only project work. The patched Mesa tree and
any binary built from it carry the upstream Mesa licences
(MIT AND BSD-3-Clause AND SGI-B-2.0). See `docs/PROVENANCE.md`.

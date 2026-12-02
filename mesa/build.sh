#!/bin/sh
# SPDX-License-Identifier: GPL-2.0-only
# Build libgallium for the SM750 from the pinned Mesa 25.3.6 tree.
#
# The driver lives inside libgallium: this script unpacks the pinned release,
# copies the finite in-tree driver sources from this repository, applies the
# registration and selector patches, and runs a cold meson + ninja build.
# Everything happens under $WORKDIR; nothing outside it is written.
#
# After the build it additionally stages the no-environment-variable selector
# pair under $WORKDIR/selector-05: the same libgallium and libEGL images with
# private SONAMEs, $ORIGIN RUNPATHs and a glvnd vendor file. The normal build
# artefacts are left byte-identical.
#
# Usage: mesa/build.sh [--clean] [--jobs N]
#   WORKDIR          build root                       (default /mega/tmp/sm750/mesa-gallium)
#   MESA_TARBALL     pinned release tarball           (default $WORKDIR/mesa-25.3.6.tar.xz)
#   MESA_TARBALL_SHA256  expected tarball digest
#   MESA_SRPM        fallback source RPM when the tarball is absent

set -eu

VERSION=25.3.6
TARBALL_SHA256=${MESA_TARBALL_SHA256:-59217efeac3b64e7ced958324b9db7494f1e0741aeb22d780276514cc1b8f206}
REPO=$(CDPATH= cd -- "$(dirname -- "$0")/.." && pwd)
WORKDIR=${WORKDIR:-/mega/tmp/sm750/mesa-gallium}
MESA_TARBALL=${MESA_TARBALL:-$WORKDIR/mesa-$VERSION.tar.xz}
MESA_SRPM=${MESA_SRPM:-/mega/tmp/sm750/mesa-$VERSION-3.fc43.src.rpm}
SRC=$WORKDIR/src/mesa-$VERSION
BUILD=$WORKDIR/build-sm750
JOBS=

while [ $# -gt 0 ]; do
    case $1 in
    --clean)
        rm -rf "$WORKDIR/src" "$WORKDIR/build-sm750"
        ;;
    --jobs)
        shift
        JOBS="-j$1"
        ;;
    *)
        echo "usage: $0 [--clean] [--jobs N]" >&2
        exit 2
        ;;
    esac
    shift
done

export LC_ALL=C
export TZ=UTC
export CC=/usr/bin/gcc

mkdir -p "$WORKDIR/src"

if [ ! -f "$MESA_TARBALL" ]; then
    if [ -f "$MESA_SRPM" ]; then
        rpm2cpio "$MESA_SRPM" | cpio -i --quiet --to-stdout -- '*mesa-*.tar.xz' >"$WORKDIR/.tar.xz"
        MESA_TARBALL=$WORKDIR/.tar.xz
    else
        echo "build.sh: no tarball at $MESA_TARBALL and no SRPM at $MESA_SRPM" >&2
        exit 2
    fi
fi

got=$(sha256sum "$MESA_TARBALL" | cut -d' ' -f1)
if [ "$got" != "$TARBALL_SHA256" ]; then
    echo "build.sh: $MESA_TARBALL has sha256 $got, expected $TARBALL_SHA256" >&2
    exit 2
fi

# Cold source tree: unpinned leftovers must not survive into the build.
rm -rf "$SRC"
tar -C "$WORKDIR/src" -xf "$MESA_TARBALL"
[ -d "$SRC" ] || { echo "build.sh: $SRC missing after unpack" >&2; exit 2; }

# In-tree driver sources, then the registration edits.
mkdir -p "$SRC/src/gallium/drivers/sm750" "$SRC/src/gallium/winsys/sm750/drm"
cp "$REPO"/mesa/driver/sm750/* "$SRC/src/gallium/drivers/sm750/"
cp "$REPO"/mesa/winsys/sm750/drm/* "$SRC/src/gallium/winsys/sm750/drm/"

(cd "$SRC" && patch -p1 --forward --batch <"$REPO"/mesa/patches/0001-sm750-gallium.patch)
(cd "$SRC" && patch -p1 --forward --batch <"$REPO"/mesa/patches/0002-no-env-selector.patch)
(cd "$SRC" && patch -p1 --forward --batch <"$REPO"/mesa/patches/0003-sm750-gbm-backend.patch)

# loader_dri3_helper.c needs xshmfence, whose devel package is not installed.
PKG_CONFIG_PATH=${PKG_CONFIG_PATH:-}
if ! pkg-config --exists xshmfence 2>/dev/null; then
    SHIM=$WORKDIR/pkgshim
    mkdir -p "$SHIM/include/X11" "$SHIM/lib/pkgconfig"
    cat >"$SHIM/include/X11/xshmfence.h" <<'EOF'
/* Minimal xshmfence interface: build shim, not a copy of the library. */
#ifndef XSHMFENCE_H
#define XSHMFENCE_H
#include <stdint.h>
struct xshmfence;
int xshmfence_trigger(struct xshmfence *f);
int xshmfence_await(struct xshmfence *f);
int xshmfence_query(struct xshmfence *f);
void xshmfence_reset(struct xshmfence *f);
int xshmfence_alloc_shm(void);
struct xshmfence *xshmfence_map_shm(int fd);
void xshmfence_unmap_shm(struct xshmfence *f);
#endif
EOF
    cat >"$SHIM/lib/pkgconfig/xshmfence.pc" <<EOF
prefix=/usr
libdir=/usr/lib64
includedir=$SHIM/include

Name: xshmfence
Description: X shared memory fence library (build shim)
Version: 1.3.2
Libs: $WORKDIR/pkgshim/libxshmfence.so.1
Cflags: -I\${includedir}
EOF
    PKG_CONFIG_PATH=$SHIM/lib/pkgconfig:$PKG_CONFIG_PATH
fi
# The shim links the host runtime by absolute path; provide it where asked.
if [ -n "${SHIM:-}" ] && [ ! -e "$SHIM/libxshmfence.so.1" ]; then
    ln -sf /usr/lib64/libxshmfence.so.1 "$SHIM/libxshmfence.so.1"
fi
export PKG_CONFIG_PATH

start=$(date +%s)
rm -rf "$BUILD"
meson setup "$BUILD" "$SRC" \
    --buildtype=release \
    --prefix=/usr \
    -Dplatforms=x11 \
    -Dglx=disabled \
    -Degl=enabled \
    -Dgbm=enabled \
    -Dgallium-drivers=llvmpipe,sm750 \
    -Dvulkan-drivers= \
    -Dllvm=enabled \
    -Dshared-glapi=disabled \
    -Dxmlconfig=disabled \
    -Dbuild-tests=false \
    -Dtools= \
    -Dvideo-codecs= \
    -Dxlib-lease=disabled \
    -Dwrap_mode=nofallback
ninja -C "$BUILD" $JOBS
elapsed=$(( $(date +%s) - start ))

LIB=$BUILD/src/gallium/targets/dri/libgallium-$VERSION.so
[ -f "$LIB" ] || { echo "build.sh: $LIB was not produced" >&2; exit 2; }
sha=$(sha256sum "$LIB" | cut -d' ' -f1)
echo "build.sh: libgallium $sha $(stat -c %s "$LIB") bytes in ${elapsed}s"

# Selector pair: private SONAMEs so glvnd can load both gallium images in one
# process, a $ORIGIN dependency so the pair is relocatable, and a vendor file
# that sorts before 50_mesa.json.
EGL=$BUILD/src/egl/libEGL_mesa.so.0.0.0
[ -f "$EGL" ] || { echo "build.sh: $EGL was not produced" >&2; exit 2; }
SEL=$WORKDIR/selector-05
GALLIUM_SEL=libgallium-sm750hdmifb-$VERSION.so
EGL_SEL=libEGL_sm750hdmifb.so.0
rm -rf "$SEL"
mkdir -p "$SEL/lib"
cp "$LIB" "$SEL/lib/$GALLIUM_SEL"
cp "$EGL" "$SEL/lib/$EGL_SEL"
patchelf --set-soname "$GALLIUM_SEL" "$SEL/lib/$GALLIUM_SEL"
# The link step bakes the pkgshim build dir into the gallium RUNPATH; replace
# it with $ORIGIN so the image carries no scratch path.
patchelf --set-rpath '$ORIGIN' "$SEL/lib/$GALLIUM_SEL"
patchelf --set-soname "$EGL_SEL" \
    --replace-needed "libgallium-$VERSION.so" "$GALLIUM_SEL" \
    --set-rpath '$ORIGIN' "$SEL/lib/$EGL_SEL"
cat >"$SEL/05_sm750hdmifb-mesa.json" <<EOF
{
    "file_format_version" : "1.0.0",
    "ICD" : {
        "library_path" : "$SEL/lib/$EGL_SEL"
    }
}
EOF
( cd "$SEL" && sha256sum lib/* 05_sm750hdmifb-mesa.json >SHA256SUMS )
echo "build.sh: selector $SEL ($(cut -d' ' -f1 "$SEL/SHA256SUMS" | tr '\n' ' '))"

# Kernel-name gbm backend: libgbm resolves "<drmGetVersion name>_gbm.so" under
# /usr/lib64/gbm, so this build provides the SM750 screen before EGL runs and
# the private EGL keeps its vendor file next to it for the stock backend case.
BACKEND=$BUILD/src/gbm/backends/dri/sm750hdmidrm_gbm.so
[ -f "$BACKEND" ] || { echo "build.sh: $BACKEND was not produced" >&2; exit 2; }
SEL_GBM=$WORKDIR/selector-05-gbm
BACKEND_SEL=sm750hdmidrm_gbm.so
rm -rf "$SEL_GBM"
mkdir -p "$SEL_GBM/lib"
cp "$LIB" "$SEL_GBM/lib/$GALLIUM_SEL"
cp "$EGL" "$SEL_GBM/lib/$EGL_SEL"
cp "$BACKEND" "$SEL_GBM/lib/$BACKEND_SEL"
patchelf --set-soname "$GALLIUM_SEL" "$SEL_GBM/lib/$GALLIUM_SEL"
patchelf --set-rpath '$ORIGIN' "$SEL_GBM/lib/$GALLIUM_SEL"
patchelf --set-soname "$EGL_SEL" \
    --replace-needed "libgallium-$VERSION.so" "$GALLIUM_SEL" \
    --set-rpath '$ORIGIN' "$SEL_GBM/lib/$EGL_SEL"
patchelf --replace-needed "libgallium-$VERSION.so" "$GALLIUM_SEL" \
    --set-rpath '$ORIGIN' "$SEL_GBM/lib/$BACKEND_SEL"
cat >"$SEL_GBM/05_sm750hdmifb-mesa.json" <<EOF
{
    "file_format_version" : "1.0.0",
    "ICD" : {
        "library_path" : "/usr/lib64/gbm/$EGL_SEL"
    }
}
EOF
cat >"$SEL_GBM/MANIFEST" <<EOF
lib/$BACKEND_SEL /usr/lib64/gbm/$BACKEND_SEL
lib/$GALLIUM_SEL /usr/lib64/gbm/$GALLIUM_SEL
lib/$EGL_SEL /usr/lib64/gbm/$EGL_SEL
05_sm750hdmifb-mesa.json /usr/share/glvnd/egl_vendor.d/05_sm750hdmifb-mesa.json
EOF
( cd "$SEL_GBM" && sha256sum lib/* 05_sm750hdmifb-mesa.json >SHA256SUMS )
echo "build.sh: selector-gbm $SEL_GBM ($(cut -d' ' -f1 "$SEL_GBM/SHA256SUMS" | tr '\n' ' '))"
if [ "$elapsed" -gt 1200 ]; then
    echo "build.sh: build took ${elapsed}s, over the 1200s budget" >&2
    exit 3
fi

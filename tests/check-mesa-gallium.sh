#!/usr/bin/env bash
# SPDX-License-Identifier: GPL-2.0-only
# Opt-in check for the SM750 gallium driver overlay: builds the pinned tree
# with mesa/build.sh, asserts the descriptor registration in the effective
# source tree, and runs the stock-glvnd EGL load probe against card0, then the
# T3 probes: screen from the card fd, dmabuf import (twice) and export. A
# forced-failure import run proves the probes are actually observed.
#
# Env: SM750_MESA_GALLIUM=1 enables the check (exit 77 otherwise).
#      WORKDIR  build root, default /mega/tmp/sm750/mesa-gallium.
#      CARD     DRM node, default /dev/dri/card0.
# Usage: check-mesa-gallium.sh [--no-build] [--card NODE]

set -u
export TMPDIR=${TMPDIR:-/mega/tmp/sm750/tmp}

if [ "${SM750_MESA_GALLIUM:-0}" != "1" ]; then
    echo "SKIP: set SM750_MESA_GALLIUM=1 to run the Mesa gallium check"
    exit 77
fi

ROOT=$(CDPATH= cd -- "$(dirname -- "$0")/.." && pwd)
WORKDIR=${WORKDIR:-/mega/tmp/sm750/mesa-gallium}
BUILD=$WORKDIR/build-sm750
SRC=$WORKDIR/src/mesa-25.3.6
LIB=$BUILD/src/gallium/targets/dri/libgallium-25.3.6.so
PROBE=$ROOT/tools/mesa-gallium/load-probe.py
CARD=/dev/dri/card0
DO_BUILD=1

while [ $# -gt 0 ]; do
    case $1 in
        --no-build) DO_BUILD=0 ;;
        --card) shift; CARD=$1 ;;
        *) echo "usage: $0 [--no-build] [--card NODE]" >&2; exit 2 ;;
    esac
    shift
done

fail() {
    echo "FAIL: $*" >&2
    exit 1
}

# A private image must search only its own directory: /mega/tmp/sm750 is mode
# 0777 non-sticky, so any other RUNPATH entry is an injection point.
runpath_of() {
    LC_ALL=C readelf -d "$1" | sed -n 's/.*(RUNPATH).*\[\(.*\)\]$/\1/p'
}

repository_files() {
    for f in mesa/driver/sm750/sm750_public.h \
             mesa/driver/sm750/sm750_screen.c \
             mesa/driver/sm750/meson.build \
             mesa/winsys/sm750/drm/sm750_drm_public.h \
             mesa/winsys/sm750/drm/sm750_drm_winsys.c \
             mesa/winsys/sm750/drm/meson.build \
             mesa/patches/0001-sm750-gallium.patch \
             mesa/build.sh \
             tools/mesa-gallium/load-probe.py \
             tools/mesa-gallium/probe/probe_common.py \
             tools/mesa-gallium/probe/screen-from-kms.py \
             tools/mesa-gallium/probe/dmabuf-import.py \
             tools/mesa-gallium/probe/dmabuf-export.py; do
        [ -f "$ROOT/$f" ] || fail "missing $f"
    done
    grep -q "with_gallium_sm750" "$ROOT/mesa/patches/0001-sm750-gallium.patch" ||
        fail "patch lacks with_gallium_sm750"
    grep -q "sm750hdmidrm" "$ROOT/mesa/patches/0001-sm750-gallium.patch" ||
        fail "patch lacks the sm750hdmidrm descriptor"
    grep -q "&sm750_driver_descriptor" "$ROOT/mesa/patches/0001-sm750-gallium.patch" ||
        fail "patch lacks the pipe-loader table entry"
}

# Returns 0 only when every registration point is present under DIR.
registration_present() {
    dir=$1
    [ -f "$dir/meson.options" ] || return 1
    [ -f "$dir/meson.build" ] || return 1
    [ -f "$dir/src/gallium/meson.build" ] || return 1
    [ -f "$dir/src/gallium/auxiliary/pipe-loader/pipe_loader_drm.c" ] || return 1
    [ -f "$dir/src/gallium/auxiliary/target-helpers/drm_helper.h" ] || return 1
    [ -f "$dir/src/gallium/auxiliary/target-helpers/drm_helper_public.h" ] || return 1
    [ -f "$dir/src/gallium/targets/dri/meson.build" ] || return 1
    grep -q "with_gallium_sm750 = gallium_drivers.contains('sm750')" "$dir/meson.build" || return 1
    grep -q "'sm750'" "$dir/meson.options" || return 1
    grep -q "subdir('drivers/sm750')" "$dir/src/gallium/meson.build" || return 1
    grep -q "subdir('winsys/sm750/drm')" "$dir/src/gallium/meson.build" || return 1
    grep -q "&sm750_driver_descriptor" "$dir/src/gallium/auxiliary/pipe-loader/pipe_loader_drm.c" || return 1
    grep -qF "screen = sm750_screen_create(fd, config)" "$dir/src/gallium/auxiliary/target-helpers/drm_helper.h" || return 1
    grep -q "sm750_driver_descriptor" "$dir/src/gallium/auxiliary/target-helpers/drm_helper_public.h" || return 1
    grep -q "driver_sm750" "$dir/src/gallium/targets/dri/meson.build" || return 1
    return 0
}

effective_tree_check() {
    [ -d "$SRC" ] || fail "no effective Mesa tree at $SRC (build first)"
    registration_present "$SRC" || fail "sm750 registration missing from $SRC"
    echo "PASS: registration present in the effective tree"
}

# Prove the predicate fails once the registration is stripped.
self_test() {
    tmp=$(mktemp -d "${TMPDIR}/check-tmp.XXXXXX") || fail "cannot create a temp dir"
    trap 'rm -rf "$tmp"' EXIT
    for f in meson.options meson.build \
             src/gallium/meson.build \
             src/gallium/auxiliary/pipe-loader/pipe_loader_drm.c \
             src/gallium/auxiliary/target-helpers/drm_helper.h \
             src/gallium/auxiliary/target-helpers/drm_helper_public.h \
             src/gallium/targets/dri/meson.build; do
        mkdir -p "$tmp/$(dirname "$f")"
        cp "$SRC/$f" "$tmp/$f"
        sed -i '/sm750/d' "$tmp/$f"
    done
    if registration_present "$tmp"; then
        fail "self-test: stripped tree still passes the registration check"
    fi
    echo "PASS: self-test detects a removed registration"
}

run_probe_script() {
    label=$1
    script=$2
    shift 2
    log=$WORKDIR/probe-$label.log
    envs=(-u SM750_PROBE_IMPORT_BREAK "LD_LIBRARY_PATH=$LIBPATH")
    while [ $# -gt 0 ] && [ "$1" != "--" ]; do
        envs+=("$1")
        shift
    done
    [ "${1:-}" = "--" ] && shift
    if ! env "${envs[@]}" python3 "$script" --card "$CARD" "$@" \
            >"$log" 2>&1; then
        cat "$log" >&2
        fail "probe $label failed (log $log)"
    fi
    grep -q "GL_ERROR: 0" "$log" || { cat "$log" >&2; fail "probe $label saw a GL error"; }
    echo "PASS: probe $label ($(grep '^EGL_DRIVER:' "$log" | sed 's/^EGL_DRIVER: //'))"
}

run_probe() {
    label=$1
    shift
    run_probe_script "$label" "$PROBE" "$@"
}

repository_files

if [ ! -f "$LIB" ]; then
    [ "$DO_BUILD" = 1 ] || fail "no build at $LIB and --no-build was given"
    log=$WORKDIR/check-build.log
    echo "BUILD: running mesa/build.sh (log $log)"
    start=$(date +%s)
    if ! MESA_TARBALL=${MESA_TARBALL:-/mega/tmp/sm750/review-mesa-loader/mesa-25.3.6.tar.xz} \
            WORKDIR="$WORKDIR" "$ROOT/mesa/build.sh" --clean --jobs "$(nproc)" \
            >"$log" 2>&1; then
        tail -40 "$log" >&2
        fail "mesa/build.sh failed (log $log)"
    fi
    elapsed=$(( $(date +%s) - start ))
    echo "PASS: build completed in ${elapsed}s"
fi
[ -f "$LIB" ] || fail "missing $LIB"

strings "$LIB" | grep -q "sm750hdmidrm" ||
    fail "libgallium does not carry the sm750hdmidrm descriptor"
found=$(find "$BUILD" -name '*sm750*_dri.so' -print -quit)
[ -z "$found" ] || fail "unexpected per-driver DRI file: $found"

effective_tree_check
self_test

LIBPATH=$BUILD/src/egl:$BUILD/src/gbm:$BUILD/src/gallium/targets/dri
run_probe native -- --expect-driver sm750hdmidrm --expect-renderer llvmpipe
run_probe forced-fail SM750_GALLIUM_FORCE_FAIL=1 -- \
    --expect-renderer llvmpipe
grep -q "^EGL_DRIVER: kms_swrast" "$WORKDIR/probe-forced-fail.log" ||
    fail "forced failure did not fall back to kms_swrast"
run_probe always-software GBM_ALWAYS_SOFTWARE=1 -- \
    --expect-driver kms_swrast --expect-renderer llvmpipe

P=$ROOT/tools/mesa-gallium/probe
run_probe_script screen-from-kms "$P/screen-from-kms.py" -- \
    --expect-driver sm750hdmidrm --expect-renderer llvmpipe \
    --expect-vendor 0x126f --expect-device 0x0750
slog=$WORKDIR/probe-screen-from-kms.log
grep -q "^DRM_IS_MASTER: 0" "$slog" ||
    fail "screen probe did not report DRM_IS_MASTER: 0"
grep -q "^SCREEN: created in-process from the card fd" "$slog" ||
    fail "screen probe did not report an in-process screen"
grep -q "^LIBGALLIUM: $BUILD/" "$slog" ||
    fail "screen probe did not load the rebuilt libgallium"

run_probe_script dmabuf-import "$P/dmabuf-import.py" -- \
    --expect-driver sm750hdmidrm --expect-renderer llvmpipe
run_probe_script dmabuf-import-again "$P/dmabuf-import.py" -- \
    --expect-driver sm750hdmidrm --expect-renderer llvmpipe
for label in dmabuf-import dmabuf-import-again; do
    ilog=$WORKDIR/probe-$label.log
    grep -q "^IMPORT: fourcc=ARGB8888" "$ilog" ||
        fail "probe $label did not import an ARGB8888 dmabuf by fd"
    grep -q "^READBACK: PASS" "$ilog" ||
        fail "probe $label did not read the imported pixels back"
done

run_probe_script dmabuf-export "$P/dmabuf-export.py" -- \
    --expect-driver sm750hdmidrm --expect-renderer llvmpipe
elog=$WORKDIR/probe-dmabuf-export.log
grep -q "^FB: .*format=XRGB8888" "$elog" ||
    fail "export probe did not create an XRGB8888 scanout resource"
grep -q "^EXPORT: fourcc=XRGB8888" "$elog" ||
    fail "export probe did not describe the exported dmabuf"
grep -q "stride=1280 offset=0 modifier=0x0 (DRM_FORMAT_MOD_LINEAR) planes=1" "$elog" ||
    fail "export probe did not report stride, offset, modifier and plane count"
grep -q "^REIMPORT: eglCreateImageKHR accepted" "$elog" ||
    fail "export probe did not re-import the exported fd"
grep -q "^READBACK: PASS" "$elog" ||
    fail "export probe did not read the re-imported pixels back"

# The import probe must be observed failing, not trusted.
flog=$WORKDIR/probe-dmabuf-import-forced.log
if env LD_LIBRARY_PATH="$LIBPATH" SM750_PROBE_IMPORT_BREAK=1 \
        python3 "$P/dmabuf-import.py" --card "$CARD" >"$flog" 2>&1; then
    cat "$flog" >&2
    fail "forced-failure import probe unexpectedly exited 0"
fi
grep -q "^FORCED_FAILURE: import with fd -1 rejected" "$flog" || {
    cat "$flog" >&2
    fail "forced-failure import probe did not report the rejected import"
}
echo "PASS: forced-failure import probe exits non-zero"

# The no-environment selector pair: distinct SONAMEs, private DT_NEEDED,
# $ORIGIN resolution, and a private vendor that glvnd loads with no variables.
SEL=$WORKDIR/selector-05
PEGL=$SEL/lib/libEGL_sm750hdmifb.so.0
PGAL=$SEL/lib/libgallium-sm750hdmifb-25.3.6.so
PJSON=$SEL/05_sm750hdmifb-mesa.json
for f in "$PEGL" "$PGAL" "$PJSON"; do
    [ -f "$f" ] || fail "missing selector artefact $f (build mesa/build.sh)"
done
readelf -d "$PEGL" | grep -q "SONAME.*libEGL_sm750hdmifb.so.0" ||
    fail "private EGL lacks its distinct SONAME"
readelf -d "$PEGL" | grep -q "NEEDED.*libgallium-sm750hdmifb-25.3.6.so" ||
    fail "private EGL does not name the private gallium SONAME"
[ "$(runpath_of "$PEGL")" = '$ORIGIN' ] ||
    fail "private EGL RUNPATH is '$(runpath_of "$PEGL")', expected \$ORIGIN only"
readelf -d "$PGAL" | grep -q "SONAME.*libgallium-sm750hdmifb-25.3.6.so" ||
    fail "private gallium lacks its distinct SONAME"
readelf -d "$PGAL" | grep -q "NEEDED.*libgallium-25.3.6.so" &&
    fail "private gallium still depends on the Fedora SONAME"
[ "$(runpath_of "$PGAL")" = '$ORIGIN' ] ||
    fail "private gallium RUNPATH is '$(runpath_of "$PGAL")', expected \$ORIGIN only"
python3 - "$PJSON" "$PEGL" <<'EOF' || fail "private vendor json is wrong"
import json, sys
doc = json.load(open(sys.argv[1], encoding="ascii"))
lib = doc["ICD"]["library_path"]
if lib != sys.argv[2]:
    raise SystemExit("library_path %r != %r" % (lib, sys.argv[2]))
EOF
grep -q "sm750hdmidrm" <(strings "$PGAL") ||
    fail "private gallium does not carry the sm750hdmidrm descriptor"
echo "PASS: selector pair SONAMEs, DT_NEEDED, runpath and json"

stage=$(mktemp -d "${TMPDIR}/check-vendor.XXXXXX") || fail "cannot stage a vendor dir"
trap 'rm -rf "$stage"' EXIT
for f in /usr/share/glvnd/egl_vendor.d/*.json; do
    [ -f "$f" ] && cp "$f" "$stage/"
done
cp "$PJSON" "$stage/"
nselog=$WORKDIR/probe-no-env-selector.log
if ! unshare -r -m sh -c "mount --bind '$stage' /usr/share/glvnd/egl_vendor.d && \
        env -i PATH=/usr/bin:/bin HOME=/mega/tmp/sm750 python3 \
        '$P/platform-display.py' --card '$CARD'" >"$nselog" 2>&1; then
    cat "$nselog" >&2
    fail "no-env selector probe failed (log $nselog)"
fi
grep -q "^DISPLAY: created" "$nselog" ||
    { cat "$nselog" >&2; fail "no-env selector did not create a display"; }
grep -q "^LIBGALLIUM: $SEL/lib/libgallium-sm750hdmifb-25.3.6.so" "$nselog" ||
    { cat "$nselog" >&2; fail "glvnd did not load the private vendor from the staged dir"; }
grep -q "^EGL_CONTEXT:" "$nselog" || fail "no-env selector did not make a context current"
grep -q "^GL_ERROR: 0" "$nselog" || fail "no-env selector saw a GL error"
echo "PASS: glvnd selects the private vendor with no environment variable"

twolog=$WORKDIR/probe-no-env-two-image.log
if ! unshare -r -m sh -c "mount --bind '$stage' /usr/share/glvnd/egl_vendor.d && \
        env -i PATH=/usr/bin:/bin HOME=/mega/tmp/sm750 python3 \
        '$P/two-image.py' --card '$CARD'" >"$twolog" 2>&1; then
    cat "$twolog" >&2
    fail "no-env two-image probe failed (log $twolog)"
fi
for pat in "^READBACK: PASS" "^SCREEN_IS_PRIVATE: " "^VM_RSS_DELTA_KB: " \
           "^LIBGALLIUM: $SEL/lib/libgallium-sm750hdmifb-25.3.6.so" \
           "^LIBGALLIUM: /usr/lib64/libgallium-25.3.6.so"; do
    grep -q "$pat" "$twolog" || {
        cat "$twolog" >&2
        fail "no-env two-image log lacks $pat"
    }
done
echo "PASS: both gallium images in one process, frame read back by fd"

# Kernel-name-selected gbm backend: the private vendor json lives beside the
# private EGL in /usr/lib64/gbm, stock libgbm resolves the backend from
# drmGetVersion(fd)->name, and the backend creates the screen from the private
# libgallium. Nothing here sets GBM_BACKEND or MESA_LOADER_DRIVER_OVERRIDE.
SELGBM=$WORKDIR/selector-05-gbm
GBACK=$SELGBM/lib/sm750hdmidrm_gbm.so
GEGL=$SELGBM/lib/libEGL_sm750hdmifb.so.0
GGAL=$SELGBM/lib/libgallium-sm750hdmifb-25.3.6.so
GJSON=$SELGBM/05_sm750hdmifb-mesa.json
GMAN=$SELGBM/MANIFEST
GSUMS=$SELGBM/SHA256SUMS
for f in "$GBACK" "$GEGL" "$GGAL" "$GJSON" "$GMAN" "$GSUMS"; do
    [ -f "$f" ] || fail "missing gbm selector artefact $f (build mesa/build.sh)"
done
belf=$(LC_ALL=C readelf -d "$GBACK")
printf '%s\n' "$belf" | grep -q "SONAME.*sm750hdmidrm_gbm.so" ||
    fail "private gbm backend lacks its SONAME"
printf '%s\n' "$belf" | grep -q "NEEDED.*libgallium-sm750hdmifb-25.3.6.so" ||
    fail "private gbm backend does not name the private gallium SONAME"
printf '%s\n' "$belf" | grep -q "RUNPATH.*\$ORIGIN" ||
    fail "private gbm backend lacks the \$ORIGIN runpath"
[ "$(runpath_of "$GBACK")" = '$ORIGIN' ] ||
    fail "private gbm backend RUNPATH is '$(runpath_of "$GBACK")', expected \$ORIGIN only"
[ "$(runpath_of "$GEGL")" = '$ORIGIN' ] ||
    fail "gbm selector EGL RUNPATH is '$(runpath_of "$GEGL")', expected \$ORIGIN only"
[ "$(runpath_of "$GGAL")" = '$ORIGIN' ] ||
    fail "gbm selector gallium RUNPATH is '$(runpath_of "$GGAL")', expected \$ORIGIN only"
LC_ALL=C nm -D --defined-only "$GBACK" | grep -q "gbmint_get_backend" ||
    fail "private gbm backend does not export gbmint_get_backend"
python3 - "$GJSON" <<'EOF' || fail "private gbm vendor json is wrong"
import json, sys
doc = json.load(open(sys.argv[1], encoding="ascii"))
lib = doc["ICD"]["library_path"]
if lib != "/usr/lib64/gbm/libEGL_sm750hdmifb.so.0":
    raise SystemExit("library_path %r" % lib)
EOF
grep -qx "lib/sm750hdmidrm_gbm.so /usr/lib64/gbm/sm750hdmidrm_gbm.so" "$GMAN" ||
    fail "MANIFEST lacks the gbm backend install path"
grep -qx "lib/libgallium-sm750hdmifb-25.3.6.so /usr/lib64/gbm/libgallium-sm750hdmifb-25.3.6.so" "$GMAN" ||
    fail "MANIFEST lacks the private gallium install path"
grep -qx "lib/libEGL_sm750hdmifb.so.0 /usr/lib64/gbm/libEGL_sm750hdmifb.so.0" "$GMAN" ||
    fail "MANIFEST lacks the private EGL install path"
grep -qx "05_sm750hdmifb-mesa.json /usr/share/glvnd/egl_vendor.d/05_sm750hdmifb-mesa.json" "$GMAN" ||
    fail "MANIFEST lacks the vendor json install path"
[ "$(wc -l <"$GMAN")" -eq 4 ] || fail "MANIFEST does not have four rows"
( cd "$SELGBM" && sha256sum -c --quiet SHA256SUMS ) ||
    fail "selector-05-gbm SHA256SUMS does not verify"
echo "PASS: gbm selector MANIFEST, json, SONAME, NEEDED, runpath, SHA256SUMS"

gbms=$(mktemp -d "${TMPDIR}/check-gbm.XXXXXX") || fail "cannot stage a gbm dir"
trap 'rm -rf "$stage" "$gbms"' EXIT
mkdir "$gbms/gbm" "$gbms/nogbm" "$gbms/vendor" || fail "cannot populate $gbms"
copy_host_gbm() {
    dest=$1
    for f in /usr/lib64/gbm/*; do
        n=${f##*/}
        if [ -L "$f" ]; then
            ln -s "$(readlink -f "$f")" "$dest/$n"
        else
            cp "$f" "$dest/$n"
        fi
    done
}
copy_host_gbm "$gbms/gbm"
copy_host_gbm "$gbms/nogbm"
cp "$SELGBM"/lib/* "$gbms/gbm/" || fail "cannot stage the private gbm selector"
for f in /usr/share/glvnd/egl_vendor.d/*.json; do
    [ -f "$f" ] && cp "$f" "$gbms/vendor/"
done
cp "$GJSON" "$gbms/vendor/" || fail "cannot stage the gbm vendor json"

gbm_probe_ns() {
    log=$1
    card=$2
    gbm_dir=$3
    unshare -r -m sh -c "mount --bind '$gbm_dir' /usr/lib64/gbm && \
            mount --bind '$gbms/vendor' /usr/share/glvnd/egl_vendor.d && \
            env -i PATH=/usr/bin:/bin HOME=/mega/tmp/sm750 LC_ALL=C \
            python3 '$P/gbm-display.py' --card '$card'" >"$log" 2>&1
}

gbmlog=$WORKDIR/probe-gbm-backend.log
gbm_probe_ns "$gbmlog" "$CARD" "$gbms/gbm" || {
    cat "$gbmlog" >&2
    fail "kernel-name gbm backend probe failed (log $gbmlog)"
}
grep -qx "GBM_BACKEND_OBJECTS: /usr/lib64/gbm/sm750hdmidrm_gbm.so" "$gbmlog" || {
    cat "$gbmlog" >&2
    fail "libgbm did not load the kernel-name-selected backend"
}
for pat in "^GBM_BACKEND: drm" "^DISPLAY: created" "^EGL_DRIVER: sm750hdmidrm" \
           "^EGL_MESA_query_driver: sm750hdmidrm" "^EGL_CONTEXT: 0x" \
           "^GL_ERROR: 0"; do
    grep -q "$pat" "$gbmlog" || {
        cat "$gbmlog" >&2
        fail "kernel-name gbm backend log lacks $pat"
    }
done
[ "$(grep -c 'sm750hdmidrm: SM750 screen created' "$gbmlog")" -eq 1 ] || {
    cat "$gbmlog" >&2
    fail "the SM750 screen line is not printed exactly once"
}
echo "PASS: kernel-name gbm backend creates the private SM750 screen, no env var"

declined=0
for card in /dev/dri/card*; do
    name=${card##*/}
    dev=/sys/class/drm/$name/device
    [ -r "$dev/vendor" ] || continue
    case $(cat "$dev/vendor") in
        0x10de|0x10DE) ;;
        *) continue ;;
    esac
    declined=$((declined + 1))
    dlog=$WORKDIR/probe-gbm-decline-$name.log
    gbm_probe_ns "$dlog" "$card" "$gbms/gbm" || {
        cat "$dlog" >&2
        fail "decline arm $name failed (log $dlog)"
    }
    for pat in "^GBM_BACKEND: nvidia" "^DISPLAY: created" "^GL_VENDOR: NVIDIA" \
               "^GL_ERROR: 0"; do
        grep -q "$pat" "$dlog" || {
            cat "$dlog" >&2
            fail "decline arm $name log lacks $pat"
        }
    done
    grep -q "^EGL_DRIVER: *$" "$dlog" &&
        grep -q "^EGL_MESA_query_driver: *$" "$dlog" || {
            cat "$dlog" >&2
            fail "decline arm $name reported a Mesa driver"
        }
    grep -q "llvmpipe" "$dlog" && {
        cat "$dlog" >&2
        fail "decline arm $name substituted llvmpipe"
    }
    [ "$(grep -c 'sm750hdmidrm: SM750 screen created' "$dlog")" -eq 0 ] || {
        cat "$dlog" >&2
        fail "decline arm $name printed the SM750 screen line"
    }
done
[ "$declined" -gt 0 ] || fail "no NVIDIA card found for the decline arm"
echo "PASS: $declined NVIDIA card(s) keep the stock backend and driver"

nblog=$WORKDIR/probe-gbm-nobackend.log
gbm_probe_ns "$nblog" "$CARD" "$gbms/nogbm" || {
    cat "$nblog" >&2
    fail "negative control probe failed (log $nblog)"
}
for pat in "^GBM_BACKEND: drm" "^EGL_DRIVER: kms_swrast" \
           "^EGL_MESA_query_driver: kms_swrast" "^GL_ERROR: 0"; do
    grep -q "$pat" "$nblog" || {
        cat "$nblog" >&2
        fail "negative control log lacks $pat"
    }
done
grep -q "sm750hdmidrm_gbm.so" "$nblog" && {
    cat "$nblog" >&2
    fail "negative control still loaded the private backend"
}
[ "$(grep -c 'sm750hdmidrm: SM750 screen created' "$nblog")" -eq 0 ] ||
    fail "negative control printed the SM750 screen line"
echo "PASS: with the private backend removed selection reverts to kms_swrast"

echo "RESULT: PASS"

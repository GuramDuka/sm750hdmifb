#!/usr/bin/env python3
# SPDX-License-Identifier: GPL-2.0-only
"""Prove which libraries the installed private EGL stack loads, read-only.

Purpose: after the no-environment-variable selector installs
/usr/lib64/gbm/libEGL_sm750hdmifb.so.0, this checks that the image is
self-contained: it dlopens the library, reports the first EGL entry point it
resolves, and lists the library paths the dynamic loader actually mapped.
Run it under `env -i` so the answer comes from the installed objects and not
from LD_LIBRARY_PATH in the calling shell.

It never opens the card, never takes DRM master, never touches a seat or a VT,
and writes nothing.

Usage: private-egl-dlopen.py [LIBPATH]
  LIBPATH  defaults to /usr/lib64/gbm/libEGL_sm750hdmifb.so.0

Exit codes: 0 all requested mappings reported, 1 library missing or dlopen
failed, 2 bad usage.

Provenance: written during the SM750 Mesa gallium work (T8 preflight);
recovered from scratch on 2026-12-03, scratch path
/mega/tmp/sm750/t8/dlopen-egl.py.
"""

import ctypes
import os
import sys

DEFAULT_PATH = "/usr/lib64/gbm/libEGL_sm750hdmifb.so.0"
SYMBOLS = ("__egl_Main", "eglGetPlatformDisplay", "eglGetProcAddress")
MARKERS = ("libEGL", "libgallium", "_gbm.so")


def main(argv):
    if len(argv) > 2:
        sys.stderr.write("usage: private-egl-dlopen.py [LIBPATH]\n")
        return 2
    path = argv[1] if len(argv) == 2 else DEFAULT_PATH
    if not os.path.exists(path):
        sys.stderr.write("private-egl-dlopen: %s does not exist\n" % path)
        return 1
    try:
        lib = ctypes.CDLL(path)
    except OSError as exc:
        sys.stderr.write("private-egl-dlopen: dlopen %s: %s\n" % (path, exc))
        return 1

    for name in SYMBOLS:
        try:
            sym = getattr(lib, name)
        except AttributeError:
            print("DLSYM: %s undefined" % name)
            continue
        print("DLSYM: %s -> 0x%x"
              % (name, ctypes.cast(sym, ctypes.c_void_p).value))
        break
    else:
        sys.stderr.write("private-egl-dlopen: no EGL entry point in %s\n" % path)
        return 1
    print("DLOPEN: %s ok" % path)

    seen = []
    with open("/proc/self/maps", "r", encoding="ascii",
              errors="replace") as maps:
        for line in maps:
            fields = line.split()
            if len(fields) < 6:
                continue
            mapped = fields[5]
            if any(marker in mapped for marker in MARKERS):
                if mapped not in seen:
                    seen.append(mapped)
    for mapped in seen:
        print("MAPPED: %s" % mapped)
    return 0


if __name__ == "__main__":
    sys.exit(main(sys.argv))

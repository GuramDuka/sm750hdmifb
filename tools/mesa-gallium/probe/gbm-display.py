#!/usr/bin/env python3
"""Create a KHR GBM platform display and report the gbm backend that served it.

Differences from platform-display.py, which is the EGL_PLATFORM_GBM_MESA probe:

- the platform enum is the KHR one (0x31D7, the same value glvnd and Mesa use
  for EGL_PLATFORM_GBM_MESA), and the entry point used is printed;
- the gbm backend object that answered gbm_create_device is printed from
  /proc/self/maps, so a private backend file cannot be confused with the stock
  dri_gbm.so;
- EGL_MESA_query_driver is printed with its own label next to EGL_DRIVER.

Exit codes: 0 pass, 2 card, 3 display, 4 config, 5 context, 6 current, 7 GL,
8 expectation.
"""

import argparse
import ctypes
import os
import sys

sys.path.insert(0, __file__.rsplit("/", 1)[0])

import probe_common as pc

EGL_PLATFORM_GBM_KHR = 0x31D7


def gbm_backend_objects():
    """Return the unique _gbm.so objects mapped into this process."""
    seen = []
    with open("/proc/self/maps", "r", encoding="ascii", errors="replace") as f:
        for line in f:
            fields = line.split()
            if len(fields) < 6:
                continue
            path = fields[5]
            if not path.endswith("_gbm.so"):
                continue
            if path not in seen:
                seen.append(path)
    return seen


def main():
    ap = argparse.ArgumentParser()
    ap.add_argument("--card", default="/dev/dri/card0")
    ap.add_argument("--expect-display", default="yes", choices=("yes", "no"))
    ap.add_argument("--expect-backend")
    ap.add_argument("--expect-driver")
    args = ap.parse_args()

    egl, gl, gbm = pc.load_egl_gl_gbm()
    drm = pc.load_drm()

    fd = pc.open_card(args.card)
    if fd < 0:
        pc.fail(2, "cannot open " + args.card)
    version = pc.drm_version(drm, fd)
    vendor, device = pc.pci_ids(args.card)
    print("CARD: " + args.card)
    name = version.name
    if isinstance(name, bytes):
        name = name.decode("ascii", "replace")
    print("KERNEL_DRIVER: " + name)
    print("PCI_IDS: 0x%04x:0x%04x" % (vendor, device))
    print("DRM_IS_MASTER: %d" % drm.drmIsMaster(fd))

    dev = gbm.gbm_create_device(fd)
    if not dev:
        pc.fail(2, "gbm_create_device failed")
    backend = gbm.gbm_device_get_backend_name(ctypes.c_void_p(dev))
    print("GBM_BACKEND: " + (backend.decode("ascii", "replace") if backend else ""))
    objects = gbm_backend_objects()
    print("GBM_BACKEND_OBJECTS: " + (" ".join(objects) if objects else "(none)"))

    get_platform = egl.eglGetProcAddress(b"eglGetPlatformDisplayEXT")
    if not get_platform:
        pc.fail(3, "eglGetPlatformDisplayEXT unavailable")
    print("PLATFORM: EGL_PLATFORM_GBM_KHR (0x%04x)" % EGL_PLATFORM_GBM_KHR)
    print("ENTRY: eglGetPlatformDisplayEXT")
    fn = ctypes.CFUNCTYPE(ctypes.c_void_p, ctypes.c_uint, ctypes.c_void_p,
                          ctypes.POINTER(ctypes.c_int))(get_platform)
    dpy = fn(EGL_PLATFORM_GBM_KHR, ctypes.c_void_p(dev), None)

    if not dpy:
        print("DISPLAY: declined (EGL_NO_DISPLAY)")
        print("EGL_ERROR: 0x%04x" % egl.eglGetError())
        gbm.gbm_device_destroy(ctypes.c_void_p(dev))
        os.close(fd)
        if args.expect_display == "no":
            print("RESULT: PASS")
            return 0
        print("RESULT: FAIL expected a display")
        return 3
    print("DISPLAY: created")

    major = ctypes.c_int(0)
    minor = ctypes.c_int(0)
    if not egl.eglInitialize(ctypes.c_void_p(dpy), ctypes.byref(major),
                             ctypes.byref(minor)):
        pc.fail(3, "eglInitialize failed (EGL error 0x%04x)" % egl.eglGetError())
    print("EGL_VERSION: %d.%d" % (major.value, minor.value))
    driver = pc.display_driver_name(egl, dpy)
    print("EGL_DRIVER: " + (driver if driver is not None else "?"))
    print("EGL_MESA_query_driver: " + (driver if driver is not None else "?"))

    ctx = pc.make_current(egl, dpy)
    print("EGL_CONTEXT: 0x%x" % ctx)
    print("GL_RENDERER: " + pc.gl_string(gl, pc.GL_RENDERER))
    print("GL_VENDOR: " + pc.gl_string(gl, pc.GL_VENDOR))
    pc.loaded_libgallium()
    pc.finish(egl, gl, gbm, dpy, ctx, dev, fd)

    if args.expect_display == "no":
        print("RESULT: FAIL expected a declined display")
        return 8
    if args.expect_backend and backend != args.expect_backend.encode():
        print("RESULT: FAIL expected backend " + args.expect_backend)
        return 8
    if args.expect_driver and driver != args.expect_driver:
        print("RESULT: FAIL expected driver " + args.expect_driver)
        return 8
    print("RESULT: PASS")
    return 0


if __name__ == "__main__":
    sys.exit(main())

#!/usr/bin/env python3
"""Create a GBM platform display for one card and report what the vendor decided.

The card is opened, a gbm device is created through the system libgbm, and
eglGetPlatformDisplay(EGL_PLATFORM_GBM_MESA) is requested through glvnd's
libEGL.so.1. A private vendor that declines the card returns EGL_NO_DISPLAY and
glvnd moves on to the next vendor, so the observable result is either a
declined display or an initialised one that names its DRI driver.

Exit codes: 0 pass, 2 card, 3 display, 4 config, 5 context, 6 current, 7 GL,
8 expectation.
"""

import argparse
import ctypes
import os
import sys

sys.path.insert(0, __file__.rsplit("/", 1)[0])

import probe_common as pc


def main():
    ap = argparse.ArgumentParser()
    ap.add_argument("--card", default="/dev/dri/card0")
    ap.add_argument("--expect-display", default="yes", choices=("yes", "no"))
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

    get_platform = egl.eglGetProcAddress(b"eglGetPlatformDisplayEXT")
    if get_platform:
        fn = ctypes.CFUNCTYPE(ctypes.c_void_p, ctypes.c_uint, ctypes.c_void_p,
                              ctypes.POINTER(ctypes.c_int))(get_platform)
        dpy = fn(pc.EGL_PLATFORM_GBM_MESA, ctypes.c_void_p(dev), None)
    else:
        dpy = egl.eglGetDisplay(ctypes.c_void_p(dev))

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

    ctx = pc.make_current(egl, dpy)
    print("EGL_CONTEXT: 0x%x" % ctx)
    print("GL_RENDERER: " + pc.gl_string(gl, pc.GL_RENDERER))
    print("GL_VENDOR: " + pc.gl_string(gl, pc.GL_VENDOR))
    pc.loaded_libgallium()
    pc.finish(egl, gl, gbm, dpy, ctx, dev, fd)

    if args.expect_display == "no":
        print("RESULT: FAIL expected a declined display")
        return 8
    if args.expect_driver and driver != args.expect_driver:
        print("RESULT: FAIL expected driver " + args.expect_driver)
        return 8
    print("RESULT: PASS")
    return 0


if __name__ == "__main__":
    sys.exit(main())

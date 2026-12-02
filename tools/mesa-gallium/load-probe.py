#!/usr/bin/env python3
# SPDX-License-Identifier: GPL-2.0-only
"""Open the DRM card with stock glvnd EGL and report the driver in use.

The probe loads libEGL.so.1, libGL.so.1 and libgbm.so.1 from LD_LIBRARY_PATH
when it is set (the rebuilt libgallium and libEGL_mesa live there), creates a
GBM device for the card node, initialises EGL, creates a context and prints
the EGL_MESA_query_driver name together with the GL strings.  It never writes
to the card and never touches a seat, a VT or another user's process.

Exit codes: 0 pass, 2 gbm/display, 3 initialize, 4 config, 5 context,
6 make current, 7 GL error, 8 expectation mismatch.
"""

import argparse
import ctypes
import os
import sys

EGL_PLATFORM_GBM_MESA = 0x31D7
EGL_NONE = 0x3038
EGL_SURFACE_TYPE = 0x3033
EGL_PBUFFER_BIT = 0x0001
EGL_WINDOW_BIT = 0x0004
EGL_RENDERABLE_TYPE = 0x3040
EGL_OPENGL_BIT = 0x0008
EGL_RED_SIZE = 0x3024
EGL_GREEN_SIZE = 0x3023
EGL_BLUE_SIZE = 0x3022
EGL_ALPHA_SIZE = 0x3021
EGL_CONTEXT_MAJOR_VERSION = 0x3098
EGL_CONTEXT_MINOR_VERSION = 0x3039
EGL_OPENGL_API = 0x30A2
EGL_WIDTH = 0x3057
EGL_HEIGHT = 0x3056
GL_VENDOR = 0x1F00
GL_RENDERER = 0x1F01
GL_VERSION = 0x1F02
GBM_FORMAT_XRGB8888 = 0x34325258
GBM_BO_USE_RENDERING = 0x00000004


def fail(code, message):
    print("FAIL: " + message, file=sys.stderr)
    raise SystemExit(code)


def load_libraries():
    egl = ctypes.CDLL("libEGL.so.1")
    gl = ctypes.CDLL("libGL.so.1")
    gbm = ctypes.CDLL("libgbm.so.1")

    egl.eglGetProcAddress.argtypes = [ctypes.c_char_p]
    egl.eglGetProcAddress.restype = ctypes.c_void_p
    egl.eglGetDisplay.argtypes = [ctypes.c_void_p]
    egl.eglGetDisplay.restype = ctypes.c_void_p
    egl.eglInitialize.argtypes = [ctypes.c_void_p, ctypes.POINTER(ctypes.c_int),
                                  ctypes.POINTER(ctypes.c_int)]
    egl.eglInitialize.restype = ctypes.c_uint
    egl.eglQueryString.argtypes = [ctypes.c_void_p, ctypes.c_int]
    egl.eglQueryString.restype = ctypes.c_char_p
    egl.eglBindAPI.argtypes = [ctypes.c_uint]
    egl.eglBindAPI.restype = ctypes.c_uint
    egl.eglChooseConfig.argtypes = [ctypes.c_void_p, ctypes.POINTER(ctypes.c_int),
                                    ctypes.POINTER(ctypes.c_void_p), ctypes.c_int,
                                    ctypes.POINTER(ctypes.c_int)]
    egl.eglChooseConfig.restype = ctypes.c_uint
    egl.eglCreatePbufferSurface.argtypes = [ctypes.c_void_p, ctypes.c_void_p,
                                            ctypes.POINTER(ctypes.c_int)]
    egl.eglCreatePbufferSurface.restype = ctypes.c_void_p
    egl.eglCreateWindowSurface.argtypes = [ctypes.c_void_p, ctypes.c_void_p,
                                           ctypes.c_void_p, ctypes.POINTER(ctypes.c_int)]
    egl.eglCreateWindowSurface.restype = ctypes.c_void_p
    egl.eglCreateContext.argtypes = [ctypes.c_void_p, ctypes.c_void_p, ctypes.c_void_p,
                                     ctypes.POINTER(ctypes.c_int)]
    egl.eglCreateContext.restype = ctypes.c_void_p
    egl.eglMakeCurrent.argtypes = [ctypes.c_void_p, ctypes.c_void_p, ctypes.c_void_p,
                                   ctypes.c_void_p]
    egl.eglMakeCurrent.restype = ctypes.c_uint
    egl.eglGetError.restype = ctypes.c_int
    egl.eglDestroySurface.argtypes = [ctypes.c_void_p, ctypes.c_void_p]
    egl.eglDestroyContext.argtypes = [ctypes.c_void_p, ctypes.c_void_p]
    egl.eglTerminate.argtypes = [ctypes.c_void_p]

    gl.glGetError.restype = ctypes.c_uint
    gl.glGetString.argtypes = [ctypes.c_uint]
    gl.glGetString.restype = ctypes.c_char_p

    gbm.gbm_create_device.argtypes = [ctypes.c_int]
    gbm.gbm_create_device.restype = ctypes.c_void_p
    gbm.gbm_device_destroy.argtypes = [ctypes.c_void_p]
    gbm.gbm_surface_create.argtypes = [ctypes.c_void_p, ctypes.c_uint, ctypes.c_uint,
                                       ctypes.c_uint, ctypes.c_uint]
    gbm.gbm_surface_create.restype = ctypes.c_void_p
    return egl, gl, gbm


def display_driver_name(egl, dpy):
    raw = egl.eglGetProcAddress(b"eglGetDisplayDriverName")
    if not raw:
        return None
    fn = ctypes.CFUNCTYPE(ctypes.c_char_p, ctypes.c_void_p)(raw)
    value = fn(ctypes.c_void_p(dpy))
    return value.decode("ascii", "replace") if value else ""


def as_int_array(values):
    return (ctypes.c_int * len(values))(*values)


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--card", default="/dev/dri/card0")
    parser.add_argument("--expect-driver", default=None,
                        help="required EGL_MESA_query_driver name")
    parser.add_argument("--expect-renderer", default=None,
                        help="required substring of GL_RENDERER")
    parser.add_argument("--expect-error", type=int, default=0)
    args = parser.parse_args()

    egl, gl, gbm = load_libraries()

    fd = os.open(args.card, os.O_RDWR | os.O_CLOEXEC)
    dev = gbm.gbm_create_device(fd)
    if not dev:
        fail(2, "gbm_create_device failed on " + args.card)

    get_platform = egl.eglGetProcAddress(b"eglGetPlatformDisplayEXT")
    if get_platform:
        fn = ctypes.CFUNCTYPE(ctypes.c_void_p, ctypes.c_uint, ctypes.c_void_p,
                              ctypes.POINTER(ctypes.c_int))(get_platform)
        dpy = fn(EGL_PLATFORM_GBM_MESA, ctypes.c_void_p(dev), None)
    else:
        dpy = egl.eglGetDisplay(ctypes.c_void_p(dev))
    if not dpy:
        fail(2, "eglGetPlatformDisplay failed")

    major = ctypes.c_int(0)
    minor = ctypes.c_int(0)
    if not egl.eglInitialize(ctypes.c_void_p(dpy), ctypes.byref(major),
                             ctypes.byref(minor)):
        fail(3, "eglInitialize failed (EGL error 0x%04x)" % egl.eglGetError())
    print("EGL_VERSION: %d.%d" % (major.value, minor.value))

    driver = display_driver_name(egl, dpy)
    if driver is None:
        fail(3, "eglGetDisplayDriverName is not available")
    print("EGL_DRIVER: " + driver)

    egl.eglBindAPI(EGL_OPENGL_API)

    config = None
    surface_type = None
    for surface_type in (EGL_PBUFFER_BIT, EGL_WINDOW_BIT):
        attribs = [
            EGL_SURFACE_TYPE, surface_type,
            EGL_RENDERABLE_TYPE, EGL_OPENGL_BIT,
            EGL_RED_SIZE, 8,
            EGL_GREEN_SIZE, 8,
            EGL_BLUE_SIZE, 8,
            EGL_ALPHA_SIZE, 8,
            EGL_NONE,
        ]
        configs = (ctypes.c_void_p * 1)()
        count = ctypes.c_int(0)
        if egl.eglChooseConfig(ctypes.c_void_p(dpy), as_int_array(attribs), configs,
                               1, ctypes.byref(count)) and count.value == 1:
            config = configs[0]
            break
    if not config:
        fail(4, "eglChooseConfig found no config (EGL error 0x%04x)" % egl.eglGetError())
    print("EGL_CONFIG: ok")

    surface = None
    gbm_surface = None
    if surface_type == EGL_PBUFFER_BIT:
        pattrs = as_int_array([EGL_WIDTH, 16, EGL_HEIGHT, 16, EGL_NONE])
        surface = egl.eglCreatePbufferSurface(ctypes.c_void_p(dpy),
                                              ctypes.c_void_p(config), pattrs)
    else:
        gbm_surface = gbm.gbm_surface_create(ctypes.c_void_p(dev), 16, 16,
                                             GBM_FORMAT_XRGB8888,
                                             GBM_BO_USE_RENDERING)
        if gbm_surface:
            surface = egl.eglCreateWindowSurface(ctypes.c_void_p(dpy),
                                                 ctypes.c_void_p(config),
                                                 ctypes.c_void_p(gbm_surface), None)
    if not surface:
        fail(5, "surface creation failed (EGL error 0x%04x)" % egl.eglGetError())

    ctx = None
    for cattrs in ([EGL_CONTEXT_MAJOR_VERSION, 3,
                    EGL_CONTEXT_MINOR_VERSION, 3, EGL_NONE],
                   [EGL_NONE]):
        ctx = egl.eglCreateContext(ctypes.c_void_p(dpy), ctypes.c_void_p(config),
                                   None, as_int_array(cattrs))
        if ctx:
            break
    if not ctx:
        fail(5, "eglCreateContext failed (EGL error 0x%04x)" % egl.eglGetError())

    ok = egl.eglMakeCurrent(ctypes.c_void_p(dpy), ctypes.c_void_p(surface),
                            ctypes.c_void_p(surface), ctypes.c_void_p(ctx))
    if not ok:
        # Surfaceless fallback: llvmpipe accepts it when the extension is there.
        ok = egl.eglMakeCurrent(ctypes.c_void_p(dpy), None, None, ctypes.c_void_p(ctx))
        if not ok:
            fail(6, "eglMakeCurrent failed (EGL error 0x%04x)" % egl.eglGetError())
    print("EGL_CURRENT: ok")

    error = gl.glGetError()
    print("GL_ERROR: %d" % error)
    for label, name in (("GL_VENDOR", GL_VENDOR), ("GL_RENDERER", GL_RENDERER),
                        ("GL_VERSION", GL_VERSION)):
        value = gl.glGetString(name)
        print("%s: %s" % (label, value.decode("ascii", "replace") if value else ""))

    renderer = gl.glGetString(GL_RENDERER)
    renderer = renderer.decode("ascii", "replace") if renderer else ""

    egl.eglMakeCurrent(ctypes.c_void_p(dpy), None, None, None)
    egl.eglDestroyContext(ctypes.c_void_p(dpy), ctypes.c_void_p(ctx))
    egl.eglDestroySurface(ctypes.c_void_p(dpy), ctypes.c_void_p(surface))
    egl.eglTerminate(ctypes.c_void_p(dpy))
    if gbm_surface:
        pass  # gbm_surface_destroy is optional; the device teardown frees it
    gbm.gbm_device_destroy(ctypes.c_void_p(dev))
    os.close(fd)

    if args.expect_driver is not None and driver != args.expect_driver:
        fail(8, "driver %r != expected %r" % (driver, args.expect_driver))
    if args.expect_renderer is not None and args.expect_renderer not in renderer:
        fail(8, "renderer %r does not contain %r" % (renderer, args.expect_renderer))
    if error != args.expect_error:
        fail(7, "GL error %d != expected %d" % (error, args.expect_error))

    print("RESULT: PASS")
    return 0


if __name__ == "__main__":
    sys.exit(main())

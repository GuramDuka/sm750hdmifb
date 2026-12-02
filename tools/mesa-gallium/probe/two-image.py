#!/usr/bin/env python3
# SPDX-License-Identifier: GPL-2.0-only
"""Map both gallium images in one process and read a frame back by fd.

The buffer is created through the stock libgbm (and therefore through
dri_gbm.so and the Fedora libgallium image) before the private vendor runs.
A frame with known colours is written through gbm_bo_map, exported as a fd,
imported through the EGL display and read back through its screen. Both image
paths must appear in /proc/self/maps; --require-private fails unless the
reading screen is sm750hdmidrm.

Exit codes: 0 pass, 2 card/gbm, 3 display, 4 config, 5 context, 6 current,
7 GL or readback, 8 expectation.
"""

import argparse
import ctypes
import os
import sys

import probe_common as pc


def vm_rss_kb():
    with open("/proc/self/status", "r", encoding="ascii") as handle:
        for line in handle:
            if line.startswith("VmRSS:"):
                return int(line.split()[1])
    return 0


def load_gbm_buffers(gbm):
    gbm.gbm_bo_create.argtypes = [ctypes.c_void_p, ctypes.c_uint32,
                                  ctypes.c_uint32, ctypes.c_uint32,
                                  ctypes.c_uint32]
    gbm.gbm_bo_create.restype = ctypes.c_void_p
    gbm.gbm_bo_destroy.argtypes = [ctypes.c_void_p]
    gbm.gbm_bo_get_fd.argtypes = [ctypes.c_void_p]
    gbm.gbm_bo_get_fd.restype = ctypes.c_int
    gbm.gbm_bo_map.argtypes = [ctypes.c_void_p, ctypes.c_uint32,
                               ctypes.c_uint32, ctypes.c_uint32,
                               ctypes.c_uint32, ctypes.c_uint32,
                               ctypes.POINTER(ctypes.c_uint32),
                               ctypes.POINTER(ctypes.c_void_p)]
    gbm.gbm_bo_map.restype = ctypes.c_void_p
    gbm.gbm_bo_unmap.argtypes = [ctypes.c_void_p, ctypes.c_void_p]


def sample_expected(x, y):
    return ((x * 3) & 0xFF, (y * 5) & 0xFF, 0x40)  # R, G, B


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--card", default="/dev/dri/card0")
    parser.add_argument("--expect-driver", default=None)
    parser.add_argument("--expect-renderer", default=None)
    parser.add_argument("--require-private", action="store_true")
    args = parser.parse_args()

    width = 64
    height = 64
    flags = 0x1 | 0x4  # GBM_BO_USE_LINEAR | GBM_BO_USE_RENDERING

    egl, gl, gbm = pc.load_egl_gl_gbm()
    load_gbm_buffers(gbm)

    rss_before = vm_rss_kb()
    fd = pc.open_card(args.card)
    dev = gbm.gbm_create_device(fd)
    if not dev:
        pc.fail(2, "gbm_create_device failed on " + args.card)
    backend = gbm.gbm_device_get_backend_name(ctypes.c_void_p(dev))
    print("GBM_BACKEND: "
          + (backend.decode("ascii", "replace") if backend else ""))
    print("VM_RSS_BEFORE_KB: %d" % rss_before)
    pc.loaded_libgallium()

    # The EGL platform must initialise the device before gbm_surface works:
    # v0.surface_lock_front_buffer is installed by Mesa's platform_drm
    # (src/egl/drivers/dri2/platform_drm.c:686), never by dri_gbm.so.
    dpy = None
    raw = egl.eglGetProcAddress(b"eglGetPlatformDisplayEXT")
    if raw:
        fn = ctypes.CFUNCTYPE(ctypes.c_void_p, ctypes.c_uint, ctypes.c_void_p,
                              ctypes.POINTER(ctypes.c_int))(raw)
        dpy = fn(pc.EGL_PLATFORM_GBM_MESA, ctypes.c_void_p(dev), None)
    else:
        dpy = egl.eglGetDisplay(ctypes.c_void_p(dev))
    if not dpy:
        pc.fail(3, "eglGetPlatformDisplay failed")
    major = ctypes.c_int(0)
    minor = ctypes.c_int(0)
    if not egl.eglInitialize(ctypes.c_void_p(dpy), ctypes.byref(major),
                             ctypes.byref(minor)):
        pc.fail(3, "eglInitialize failed (EGL error 0x%04x)" % egl.eglGetError())
    print("EGL_VERSION: %d.%d" % (major.value, minor.value))
    driver = pc.display_driver_name(egl, dpy)
    print("EGL_DRIVER: " + (driver if driver is not None else "(unavailable)"))
    ctx = pc.make_current(egl, dpy)
    print("EGL_CONTEXT: current (surfaceless)")
    renderer = pc.gl_string(gl, pc.GL_RENDERER)
    print("GL_RENDERER: " + renderer)
    pc.expect_driver(driver, args.expect_driver)
    if args.expect_renderer is not None and args.expect_renderer not in renderer:
        pc.fail(8, "renderer %r does not contain %r"
                % (renderer, args.expect_renderer))
    print("SCREEN: the display above owns the gbm device")

    # gbm_surface_create cannot be used here: an app-created surface has
    # dri_private == NULL and platform_drm's lock_front_buffer dereferences it
    # (src/egl/drivers/dri2/platform_drm.c:53), so lock_front_buffer segfaults.
    # gbm_bo_create goes through the same stock dri_gbm.so screen instead.
    bo = gbm.gbm_bo_create(ctypes.c_void_p(dev), width, height,
                           pc.DRM_FORMAT_ARGB8888, flags)
    if not bo:
        pc.fail(2, "gbm_bo_create failed")

    stride = ctypes.c_uint32(0)
    map_data = ctypes.c_void_p(0)
    addr = gbm.gbm_bo_map(ctypes.c_void_p(bo), 0, 0, width, height, 0x2,
                          ctypes.byref(stride), ctypes.byref(map_data))
    if not addr:
        pc.fail(2, "gbm_bo_map failed")
    print("GBM_BO: %dx%d ARGB8888 stride=%d"
          % (width, height, stride.value))
    row = bytearray(stride.value * height)
    for y in range(height):
        for x in range(width):
            red, green, blue = sample_expected(x, y)
            index = y * stride.value + x * 4
            row[index] = blue
            row[index + 1] = green
            row[index + 2] = red
            row[index + 3] = 0xFF
    ctypes.memmove(addr, bytes(row), len(row))
    gbm.gbm_bo_unmap(ctypes.c_void_p(bo), map_data)

    buffer_fd = gbm.gbm_bo_get_fd(ctypes.c_void_p(bo))
    if buffer_fd < 0:
        pc.fail(2, "gbm_bo_get_fd failed")
    import_fd = os.dup(buffer_fd)
    print("GBM_BO_FD: %d dup=%d" % (buffer_fd, import_fd))

    attribs = [pc.EGL_LINUX_DRM_FOURCC_EXT, pc.DRM_FORMAT_ARGB8888,
               pc.EGL_DMA_BUF_PLANE0_FD_EXT, import_fd,
               pc.EGL_DMA_BUF_PLANE0_OFFSET_EXT, 0,
               pc.EGL_DMA_BUF_PLANE0_PITCH_EXT, stride.value,
               pc.EGL_DMA_BUF_PLANE0_MODIFIER_LO_EXT, 0,
               pc.EGL_DMA_BUF_PLANE0_MODIFIER_HI_EXT, 0,
               pc.EGL_WIDTH, width,
               pc.EGL_HEIGHT, height,
               pc.EGL_NONE]
    image = pc.create_egl_image(egl, dpy, attribs)
    if not image:
        pc.fail(3, "eglCreateImageKHR failed (EGL error 0x%04x)"
                % egl.eglGetError())
    tex = pc.import_texture(egl, gl, dpy, image)
    buf = pc.read_texture_rgba(gl, tex, width, height)
    for x, y in ((0, 0), (63, 0), (0, 63), (63, 63), (32, 32), (17, 33)):
        index = (y * width + x) * 4
        got = (buf[index], buf[index + 1], buf[index + 2])
        want = sample_expected(x, y)
        if got != want:
            pc.fail(7, "readback at (%d,%d) is %r, expected %r"
                    % (x, y, got, want))
    print("READBACK: PASS (%d samples)" % 6)
    private = driver == "sm750hdmidrm"
    print("SCREEN_IS_PRIVATE: " + ("yes" if private else "no"))
    if args.require_private and not private:
        pc.fail(9, "readback went through %r, not the private screen"
                % (driver if driver is not None else "(unavailable)"))

    rss_after = vm_rss_kb()
    print("VM_RSS_AFTER_KB: %d" % rss_after)
    print("VM_RSS_DELTA_KB: %d" % (rss_after - rss_before))
    pc.loaded_libgallium()
    gbm.gbm_bo_destroy(ctypes.c_void_p(bo))
    os.close(import_fd)
    print("RESULT: PASS")

    pc.finish(egl, gl, gbm, dpy, ctx, dev, fd)
    return 0


if __name__ == "__main__":
    sys.exit(main())

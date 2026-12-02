#!/usr/bin/env python3
# SPDX-License-Identifier: GPL-2.0-only
"""Import a linear ARGB8888 dmabuf into the gallium screen by fd.

The dmabuf is a libdrm dumb buffer exported with drmPrimeHandleToFD, so no gbm
allocation or gbm header is involved.  The buffer is filled through the
exported fd, imported with eglCreateImageKHR, attached to a texture and read
back through a framebuffer; a mismatch is a failure.

SM750_PROBE_IMPORT_BREAK=1 forces the import to fail (fd -1) and exits 9; the
check script uses that to prove it notices a failing probe.

Exit codes: 0 pass, 2 card/gbm/dmabuf, 3 display/import, 4 config, 5 context,
6 current, 7 GL or readback, 8 expectation mismatch, 9 forced failure.
"""

import argparse
import ctypes
import os
import sys

import probe_common as pc


def sample_expected(x, y):
    return ((x * 3) & 0xFF, (y * 5) & 0xFF, 0x40, 0xFF)  # B, G, R, A


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--card", default="/dev/dri/card0")
    parser.add_argument("--expect-driver", default=None)
    parser.add_argument("--expect-renderer", default=None)
    args = parser.parse_args()

    egl, gl, gbm = pc.load_egl_gl_gbm()
    drm = pc.load_drm()

    fd, dev, dpy, driver = pc.make_display(egl, gbm, args.card)
    print("CARD: %s fd=%d" % (args.card, fd))
    print("DRM_IS_MASTER: %d" % drm.drmIsMaster(fd))

    ctx = pc.make_current(egl, dpy)
    print("EGL_CONTEXT: current (surfaceless)")
    renderer = pc.gl_string(gl, pc.GL_RENDERER)
    print("GL_RENDERER: " + renderer)
    pc.expect_driver(driver, args.expect_driver)
    if args.expect_renderer is not None and args.expect_renderer not in renderer:
        pc.fail(8, "renderer %r does not contain %r"
                % (renderer, args.expect_renderer))

    width = 64
    height = 64
    handle, pitch, size = pc.dumb_buffer(drm, fd, width, height)

    if os.environ.get("SM750_PROBE_IMPORT_BREAK") == "1":
        attribs = [pc.EGL_LINUX_DRM_FOURCC_EXT, pc.DRM_FORMAT_ARGB8888,
                   pc.EGL_DMA_BUF_PLANE0_FD_EXT, -1,
                   pc.EGL_DMA_BUF_PLANE0_OFFSET_EXT, 0,
                   pc.EGL_DMA_BUF_PLANE0_PITCH_EXT, pitch,
                   pc.EGL_WIDTH, width, pc.EGL_HEIGHT, height,
                   pc.EGL_NONE]
        image = pc.create_egl_image(egl, dpy, attribs)
        if image:
            print("FORCED_FAILURE: import with fd -1 unexpectedly succeeded")
        else:
            print("FORCED_FAILURE: import with fd -1 rejected, EGL error 0x%04x"
                  % egl.eglGetError())
        pc.fail(9, "forced failure requested")

    dmabuf_fd = pc.prime_export(drm, fd, handle)
    mapping = pc.map_dmabuf(dmabuf_fd, size)

    # A dumb buffer is linear.  Confirm the kernel advertises no modifier
    # support (linear only) and then import with the explicit linear modifier.
    cap = ctypes.c_uint64(0)
    if drm.drmGetCap(fd, pc.DRM_CAP_ADDFB2_MODIFIERS, ctypes.byref(cap)):
        pc.fail(4, "drmGetCap(DRM_CAP_ADDFB2_MODIFIERS) failed")
    if cap.value != 0:
        pc.fail(4, "kernel reports modifier support %d; expected linear only"
                % cap.value)
    modifier = pc.DRM_FORMAT_MOD_LINEAR
    if modifier != 0x0:
        pc.fail(4, "import modifier 0x%x is not DRM_FORMAT_MOD_LINEAR"
                % modifier)

    row = bytearray(pitch * height)
    for y in range(height):
        for x in range(width):
            b, g, r, a = sample_expected(x, y)
            off = y * pitch + x * 4
            row[off] = b
            row[off + 1] = g
            row[off + 2] = r
            row[off + 3] = a
    mapping[:] = bytes(row)

    attribs = [pc.EGL_LINUX_DRM_FOURCC_EXT, pc.DRM_FORMAT_ARGB8888,
               pc.EGL_DMA_BUF_PLANE0_FD_EXT, dmabuf_fd,
               pc.EGL_DMA_BUF_PLANE0_OFFSET_EXT, 0,
               pc.EGL_DMA_BUF_PLANE0_PITCH_EXT, pitch,
               pc.EGL_DMA_BUF_PLANE0_MODIFIER_LO_EXT, modifier & 0xffffffff,
               pc.EGL_DMA_BUF_PLANE0_MODIFIER_HI_EXT, modifier >> 32,
               pc.EGL_WIDTH, width, pc.EGL_HEIGHT, height,
               pc.EGL_NONE]
    image = pc.create_egl_image(egl, dpy, attribs)
    if not image:
        pc.fail(3, "eglCreateImageKHR(ARGB8888) failed, EGL error 0x%04x"
                % egl.eglGetError())
    print("IMPORT: fourcc=ARGB8888 fd=%d %dx%d pitch=%d offset=0 "
          "modifier=0x%x (DRM_FORMAT_MOD_LINEAR)"
          % (dmabuf_fd, width, height, pitch, modifier))

    tex = pc.import_texture(egl, gl, dpy, image)
    buf = pc.read_texture_rgba(gl, tex, width, height)
    pixels = bytes(buf)

    samples = [(0, 0), (width - 1, 0), (0, height - 1),
               (width - 1, height - 1), (width // 2, height // 2), (17, 33)]
    for x, y in samples:
        off = (y * width + x) * 4
        got = tuple(pixels[off:off + 4])
        b, g, r, a = sample_expected(x, y)
        want = (r, g, b, a)
        print("SAMPLE: (%d,%d) got=%s want=%s" % (x, y, got, want))
        if got != want:
            pc.fail(7, "readback mismatch at (%d,%d): got %s want %s"
                    % (x, y, got, want))
    print("READBACK: PASS (%d samples)" % len(samples))
    if drm.drmIsMaster(fd):
        pc.fail(2, "the probe acquired DRM master")
    print("DRM_IS_MASTER_AFTER: 0")

    print("GL_ERROR: %d" % gl.glGetError())
    pc.finish(egl, gl, gbm, dpy, ctx, dev, fd)
    print("RESULT: PASS")
    return 0


if __name__ == "__main__":
    sys.exit(main())

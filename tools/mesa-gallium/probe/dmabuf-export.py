#!/usr/bin/env python3
# SPDX-License-Identifier: GPL-2.0-only
"""Export a scanout resource by fd and import it back into the gallium screen.

The resource is a libdrm dumb buffer registered with drmModeAddFB2 (XRGB8888,
the only format the sm750 primary plane advertises).  Its dmabuf is exported
with drmPrimeHandleToFD, filled through the exported fd, described by format,
stride, modifier and plane count, then re-imported with eglCreateImageKHR and
read back through a framebuffer.  No DRM master is taken: no CRTC is touched.

Exit codes: 0 pass, 2 card/gbm/dmabuf/fb, 3 display/import, 4 config, 5 context,
6 current, 7 GL or readback, 8 expectation mismatch.
"""

import argparse
import ctypes
import os
import sys

import probe_common as pc


def sample_expected(x, y):
    return ((x * 3) & 0xFF, (y * 5) & 0xFF, 0xC0, 0xFF)  # B, G, R, X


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

    # The primary plane advertises XRGB8888 only and the mode config rejects
    # framebuffers below 320x200 (src/sm750_drm.c:5516,5528-5529).
    width = 320
    height = 200
    handle, pitch, size = pc.dumb_buffer(drm, fd, width, height)

    handles = (ctypes.c_uint32 * 4)(handle, 0, 0, 0)
    pitches = (ctypes.c_uint32 * 4)(pitch, 0, 0, 0)
    offsets = (ctypes.c_uint32 * 4)(0, 0, 0, 0)
    fb_id = ctypes.c_uint32(0)
    ret = drm.drmModeAddFB2(fd, width, height, pc.DRM_FORMAT_XRGB8888,
                            handles, pitches, offsets, ctypes.byref(fb_id), 0)
    if ret:
        pc.fail(2, "drmModeAddFB2 XRGB8888 %dx%d failed: %d"
                % (width, height, ret))
    print("FB: id=%d format=XRGB8888(0x%08x) %dx%d pitch=%d planes=1"
          % (fb_id.value, pc.DRM_FORMAT_XRGB8888, width, height, pitch))

    cap = ctypes.c_uint64(0)
    drm_cap_ret = drm.drmGetCap(fd, pc.DRM_CAP_ADDFB2_MODIFIERS,
                                ctypes.byref(cap))
    if drm_cap_ret:
        cap.value = 0
    print("FB_MODIFIERS: kernel_support=%d (linear scanout only)" % cap.value)

    dmabuf_fd = pc.prime_export(drm, fd, handle)
    print("EXPORT: fourcc=XRGB8888(0x%08x) stride=%d offset=0 "
          "modifier=0x%x (DRM_FORMAT_MOD_LINEAR) planes=1"
          % (pc.DRM_FORMAT_XRGB8888, pitch, 0))

    mapping = pc.map_dmabuf(dmabuf_fd, size)
    row = bytearray(pitch * height)
    for y in range(height):
        for x in range(width):
            b, g, r, _ = sample_expected(x, y)
            off = y * pitch + x * 4
            row[off] = b
            row[off + 1] = g
            row[off + 2] = r
            row[off + 3] = 0xFF
    mapping[:len(row)] = bytes(row)

    attribs = [pc.EGL_LINUX_DRM_FOURCC_EXT, pc.DRM_FORMAT_XRGB8888,
               pc.EGL_DMA_BUF_PLANE0_FD_EXT, dmabuf_fd,
               pc.EGL_DMA_BUF_PLANE0_OFFSET_EXT, 0,
               pc.EGL_DMA_BUF_PLANE0_PITCH_EXT, pitch,
               pc.EGL_WIDTH, width, pc.EGL_HEIGHT, height,
               pc.EGL_NONE]
    image = pc.create_egl_image(egl, dpy, attribs)
    if not image:
        pc.fail(3, "re-import of the exported fd failed, EGL error 0x%04x"
                % egl.eglGetError())
    print("REIMPORT: eglCreateImageKHR accepted fd=%d" % dmabuf_fd)

    tex = pc.import_texture(egl, gl, dpy, image)
    buf = pc.read_texture_rgba(gl, tex, width, height)
    pixels = bytes(buf)

    samples = [(0, 0), (width - 1, 0), (0, height - 1),
               (width - 1, height - 1), (width // 2, height // 2), (17, 33)]
    for x, y in samples:
        off = (y * width + x) * 4
        got = tuple(pixels[off:off + 4])
        b, g, r, _ = sample_expected(x, y)
        want = (r, g, b, 0xFF)
        print("SAMPLE: (%d,%d) got=%s want=%s" % (x, y, got, want))
        if got != want:
            pc.fail(7, "readback mismatch at (%d,%d): got %s want %s"
                    % (x, y, got, want))
    print("READBACK: PASS (%d samples)" % len(samples))
    if drm.drmIsMaster(fd):
        pc.fail(2, "the probe acquired DRM master")
    print("DRM_IS_MASTER_AFTER: 0")

    drm.drmModeRmFB(fd, fb_id.value)
    os.close(dmabuf_fd)
    drm.drmModeDestroyDumbBuffer(fd, handle)

    print("GL_ERROR: %d" % gl.glGetError())
    pc.finish(egl, gl, gbm, dpy, ctx, dev, fd)
    print("RESULT: PASS")
    return 0


if __name__ == "__main__":
    sys.exit(main())

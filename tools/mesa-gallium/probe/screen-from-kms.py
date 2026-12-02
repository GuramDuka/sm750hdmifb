#!/usr/bin/env python3
# SPDX-License-Identifier: GPL-2.0-only
"""Create a gallium screen from an open card0 fd and report the device.

The screen comes from the rebuilt libgallium through GBM and EGL; libgallium
itself is located in /proc/self/maps and hashed.  The probe never takes DRM
master, never sets a mode and never writes to the card.

Exit codes: 0 pass, 2 card/gbm, 3 display, 4 config, 5 context, 6 current,
7 GL, 8 expectation mismatch.
"""

import argparse
import ctypes
import sys

import probe_common as pc


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--card", default="/dev/dri/card0")
    parser.add_argument("--expect-driver", default=None)
    parser.add_argument("--expect-renderer", default=None)
    parser.add_argument("--expect-vendor", type=lambda v: int(v, 0), default=None)
    parser.add_argument("--expect-device", type=lambda v: int(v, 0), default=None)
    args = parser.parse_args()

    egl, gl, gbm = pc.load_egl_gl_gbm()
    drm = pc.load_drm()

    fd, dev, dpy, driver = pc.make_display(egl, gbm, args.card)
    print("CARD: %s fd=%d" % (args.card, fd))

    version = pc.drm_version(drm, fd)
    name = version.name.decode("ascii", "replace") if version.name else ""
    desc = version.desc.decode("ascii", "replace") if version.desc else ""
    print("DRM_NAME: " + name)
    print("DRM_DESC: " + desc)

    master = drm.drmIsMaster(fd)
    print("DRM_IS_MASTER: %d" % master)

    vendor, device = pc.pci_ids(args.card)
    print("PCI_VENDOR: 0x%04x" % vendor)
    print("PCI_DEVICE: 0x%04x" % device)

    ctx = pc.make_current(egl, dpy)
    print("EGL_CONTEXT: current (surfaceless)")
    master_after = drm.drmIsMaster(fd)
    print("DRM_IS_MASTER_AFTER: %d" % master_after)

    error = gl.glGetError()
    print("GL_ERROR: %d" % error)
    print("GL_VENDOR: " + pc.gl_string(gl, pc.GL_VENDOR))
    renderer = pc.gl_string(gl, pc.GL_RENDERER)
    print("GL_RENDERER: " + renderer)
    print("GL_VERSION: " + pc.gl_string(gl, pc.GL_VERSION))

    pc.loaded_libgallium()

    if master != 0 or master_after != 0:
        pc.fail(2, "the probe holds DRM master on %s" % args.card)
    if name != driver:
        pc.fail(8, "DRM name %r != EGL driver %r" % (name, driver))
    if args.expect_vendor is not None and vendor != args.expect_vendor:
        pc.fail(8, "vendor 0x%04x != expected 0x%04x"
                % (vendor, args.expect_vendor))
    if args.expect_device is not None and device != args.expect_device:
        pc.fail(8, "device 0x%04x != expected 0x%04x"
                % (device, args.expect_device))
    pc.expect_driver(driver, args.expect_driver)
    if args.expect_renderer is not None and args.expect_renderer not in renderer:
        pc.fail(8, "renderer %r does not contain %r"
                % (renderer, args.expect_renderer))
    if error:
        pc.fail(7, "GL error %d" % error)

    print("SCREEN: created in-process from the card fd, driver %s, no DRM master"
          % driver)
    pc.finish(egl, gl, gbm, dpy, ctx, dev, fd)
    print("RESULT: PASS")
    return 0


if __name__ == "__main__":
    sys.exit(main())

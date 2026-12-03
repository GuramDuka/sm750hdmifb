#!/usr/bin/env python3
# SPDX-License-Identifier: GPL-2.0
#
# Purpose: prove that the SM750 DRM driver accepts a cursor-sized framebuffer.
# KWin allocates the cursor layer buffer at the cursor size (24..64 px), so a
# driver-side framebuffer floor above that size makes drmModeAddFB2 return
# EINVAL and the hardware cursor is never programmed. This probe creates a
# dumb buffer and an ARGB8888 framebuffer at 64x64 and at 320x200 and prints
# the ioctl return codes, errno and framebuffer ids.
#
# Usage:
#   tools/sm750-cursor-probe.py [/dev/dri/card0]
#
# The optional argument is the DRM card node to probe (default card0). Exits
# nonzero when the 64x64 ARGB8888 framebuffer is rejected, so it is the
# before/after check for the cursor framebuffer-floor fix; 320x200 is the
# control that passed before the fix as well.
#
# Needs: libdrm.so.2 and a read-write DRM node (the video group suffices).
# No root, no module reload, no display change.
#
# Provenance: moved from the scratch probe /mega/tmp/sm750/t8-cursor-drv/
# probe3.py on 2026-12-03 (T8-FIX-MINFB); the code is the same dumb-buffer
# plus drmModeAddFB2 sequence, with the card node made an argument and a
# nonzero exit when 64x64 is rejected.
import ctypes
import fcntl
import os
import sys


def _iowr(nr, size):
    return (3 << 30) | (size << 16) | (ord("d") << 8) | nr


class CreateDumb(ctypes.Structure):
    _fields_ = [
        ("height", ctypes.c_uint32),
        ("width", ctypes.c_uint32),
        ("bpp", ctypes.c_uint32),
        ("flags", ctypes.c_uint32),
        ("handle", ctypes.c_uint32),
        ("pitch", ctypes.c_uint32),
        ("size", ctypes.c_uint64),
    ]


ARGB8888 = 0x34325241


def try_fb(lib, node, width, height):
    """Create a dumb buffer and an ARGB8888 fb; return addfb2's return code."""
    fd = os.open(node, os.O_RDWR | os.O_CLOEXEC)
    dumb = CreateDumb(height, width, 32, 0, 0, 0, 0)
    ctypes.set_errno(0)
    rc = fcntl.ioctl(fd, _iowr(0xB2, ctypes.sizeof(dumb)), dumb)
    dumb_errno = ctypes.get_errno()
    handles = (ctypes.c_uint32 * 4)(dumb.handle, 0, 0, 0)
    pitches = (ctypes.c_uint32 * 4)(dumb.pitch, 0, 0, 0)
    offsets = (ctypes.c_uint32 * 4)(0, 0, 0, 0)
    fb = ctypes.c_uint32(0)
    ctypes.set_errno(0)
    add_rc = lib.drmModeAddFB2(
        fd, width, height, ARGB8888, handles, pitches, offsets,
        ctypes.byref(fb), 0
    )
    add_errno = ctypes.get_errno()
    print(
        "%s %dx%d: dumb ret=%d errno=%d handle=%d pitch=%d size=%d"
        " | addfb2 ret=%d errno=%d fb=%d"
        % (node, width, height, rc, dumb_errno, dumb.handle, dumb.pitch,
           dumb.size, add_rc, add_errno, fb.value)
    )
    os.close(fd)
    if rc != 0:
        return rc, add_rc
    return rc, add_rc


def main(argv):
    node = argv[1] if len(argv) > 1 else "/dev/dri/card0"
    lib = ctypes.CDLL("libdrm.so.2", use_errno=True)
    lib.drmModeAddFB2.argtypes = [
        ctypes.c_int, ctypes.c_uint32, ctypes.c_uint32, ctypes.c_uint32,
        ctypes.POINTER(ctypes.c_uint32), ctypes.POINTER(ctypes.c_uint32),
        ctypes.POINTER(ctypes.c_uint32), ctypes.POINTER(ctypes.c_uint32),
        ctypes.c_uint32,
    ]
    try:
        dumb_rc, cursor_rc = try_fb(lib, node, 64, 64)
        _, control_rc = try_fb(lib, node, 320, 200)
    except OSError as ex:
        print("%s: %s" % (node, ex), file=sys.stderr)
        return 2
    if dumb_rc != 0 or cursor_rc != 0:
        print(
            "%s: 64x64 ARGB8888 framebuffer rejected; the framebuffer floor"
            " still blocks the cursor plane" % node,
            file=sys.stderr,
        )
        return 1
    if control_rc != 0:
        print("%s: 320x200 control framebuffer rejected" % node,
              file=sys.stderr)
        return 1
    print("%s: 64x64 cursor framebuffer accepted" % node)
    return 0


if __name__ == "__main__":
    sys.exit(main(sys.argv))

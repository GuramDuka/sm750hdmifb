#!/usr/bin/env python3
# SPDX-License-Identifier: GPL-2.0-only
"""Mimic a GPU client on the SM750 render node, then exit.

Purpose: open /dev/dri/renderD128, query the driver version, allocate a dumb
buffer, map it, export it as a dmabuf, then close the dmabuf and the device.
This is the shape Chromium's gpu-process had on 2026-11-26, the run in which a
following `modprobe -r` wedged in Unloading: every object the client owned is
destroyed at last-put time, after the file is gone, so a teardown that runs
immediately afterwards races that destruction.  The tool exists to reproduce
that timing on demand.

It never takes DRM master, never touches a seat or a VT, and only opens the
render node it is given.  The dumb-buffer and PRIME steps may be refused on an
unauthenticated render node; the refusal is printed and the run continues,
because the property under test is attach-then-detach, not allocation.

Usage: sm750-render-client.py [NODE [WIDTH HEIGHT]]
  NODE    defaults to /dev/dri/renderD128
  WIDTH   defaults to 1024
  HEIGHT  defaults to 768

Exit codes: 0 the client ran and closed cleanly, 2 bad usage, 1 the node could
not be opened.

Provenance: written during the SM750 Mesa gallium work (A65 teardown
investigation); recovered from scratch on 2026-12-03, scratch path
/mega/tmp/sm750/a65/renderclient.py.
"""

import fcntl
import os
import struct
import sys

IOC_READ = 2
IOC_WRITE = 1
IOC_NRBITS = 8
IOC_TYPEBITS = 8
IOC_SIZEBITS = 14
IOC_NRSHIFT = 0
IOC_TYPESHIFT = IOC_NRSHIFT + IOC_NRBITS
IOC_SIZESHIFT = IOC_TYPESHIFT + IOC_TYPEBITS
IOC_DIRSHIFT = IOC_SIZESHIFT + IOC_SIZEBITS


def iowr(nr, size):
    return ((IOC_READ | IOC_WRITE) << IOC_DIRSHIFT
            | size << IOC_SIZESHIFT
            | ord('d') << IOC_TYPESHIFT
            | nr << IOC_NRSHIFT)


DRM_IOCTL_VERSION = iowr(0x00, 64)
DRM_IOCTL_MODE_CREATE_DUMB = iowr(0xB2, 32)
DRM_IOCTL_MODE_MAP_DUMB = iowr(0xB3, 16)
DRM_IOCTL_PRIME_HANDLE_TO_FD = iowr(0x2D, 12)
DRM_IOCTL_SYNCOBJ_CREATE = iowr(0xBF, 8)


def main(argv):
    if len(argv) > 4:
        sys.stderr.write("usage: sm750-render-client.py [NODE [WIDTH HEIGHT]]\n")
        return 2
    node = argv[1] if len(argv) > 1 else '/dev/dri/renderD128'
    width = int(argv[2]) if len(argv) > 2 else 1024
    height = int(argv[3]) if len(argv) > 3 else 768

    try:
        fd = os.open(node, os.O_RDWR | os.O_CLOEXEC)
    except OSError as exc:
        sys.stderr.write("sm750-render-client: open %s: %s\n" % (node, exc))
        return 1
    print('opened %s fd=%d' % (node, fd), flush=True)

    buf = bytearray(64)
    fcntl.ioctl(fd, DRM_IOCTL_VERSION, buf, True)
    major, minor, patch = struct.unpack_from('<3I', buf, 0)
    print('drm version %d.%d.%d' % (major, minor, patch), flush=True)

    create = bytearray(32)
    struct.pack_into('<I', create, 0, height)
    struct.pack_into('<I', create, 4, width)
    struct.pack_into('<I', create, 8, 32)
    struct.pack_into('<I', create, 12, 0)
    handle = None
    dmabuf = None
    try:
        fcntl.ioctl(fd, DRM_IOCTL_MODE_CREATE_DUMB, create, True)
        handle = struct.unpack_from('<I', create, 16)[0]
        pitch = struct.unpack_from('<I', create, 20)[0]
        size = struct.unpack_from('<Q', create, 24)[0]
        print('dumb handle=%d pitch=%d size=%d'
              % (handle, pitch, size), flush=True)
    except OSError as exc:
        # The render node is never authenticated, and this driver's dumb
        # buffer ioctl needs authentication, so a plain GPU client cannot
        # allocate one here.  Record the fact and keep going: the property
        # under test is attach-then-detach, not allocation.
        print('dumb buffer refused: %s' % exc, flush=True)

    # A sync object is render-node legal, so the driver does see an object
    # created and destroyed around the close.
    syncobj = None
    so = bytearray(8)
    try:
        fcntl.ioctl(fd, DRM_IOCTL_SYNCOBJ_CREATE, so, True)
        syncobj = struct.unpack_from('<I', so, 0)[0]
        print('syncobj handle=%d' % syncobj, flush=True)
    except OSError as exc:
        print('syncobj refused: %s' % exc, flush=True)

    if handle is not None:
        mapbuf = bytearray(16)
        struct.pack_into('<I', mapbuf, 0, handle)
        fcntl.ioctl(fd, DRM_IOCTL_MODE_MAP_DUMB, mapbuf, True)
        offset = struct.unpack_from('<Q', mapbuf, 8)[0]
        print('dumb map offset=0x%x' % offset, flush=True)

        prime = bytearray(12)
        struct.pack_into('<I', prime, 0, handle)
        struct.pack_into('<I', prime, 4, 0)
        try:
            fcntl.ioctl(fd, DRM_IOCTL_PRIME_HANDLE_TO_FD, prime, True)
            dmabuf = struct.unpack_from('<i', prime, 8)[0]
            print('dmabuf fd=%d' % dmabuf, flush=True)
        except OSError as exc:
            print('dmabuf export refused: %s (continuing)' % exc, flush=True)

    # The close order Chromium's gpu-process used: dmabuf first, device last.
    if dmabuf is not None:
        os.close(dmabuf)
        print('closed dmabuf', flush=True)
    os.close(fd)
    print('closed %s' % node, flush=True)
    if syncobj is not None:
        # Destroyed by the close above; named here so the transcript shows
        # that the object lifetime ended with the file.
        print('syncobj %d released at close' % syncobj, flush=True)
    return 0


if __name__ == '__main__':
    sys.exit(main(sys.argv))

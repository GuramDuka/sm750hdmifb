#!/usr/bin/env python3
"""Call the private gbm backend's create_device directly, bypassing libgbm.

This is the unit-level check of the ABI contract and of the refusal path: the
backend object is dlopened from its staged location, gbmint_get_backend is
called with a gbm_core, and create_device is invoked for one accepted card and
one foreign card. libgbm itself never loads the backend for a foreign kernel
driver name, so this is the only way to observe the refusal branch.

Exit codes: 0 pass, 2 library/card, 3 ABI, 4 refusal, 5 expectation.
"""

import argparse
import ctypes
import os
import sys

GBM_GET_BACKEND_PROC = "gbmint_get_backend"
GBM_BACKEND_ABI_VERSION = 1


class gbm_backend_v0(ctypes.Structure):
    _fields_ = [
        ("backend_version", ctypes.c_uint32),
        ("backend_name", ctypes.c_char_p),
        ("create_device", ctypes.CFUNCTYPE(ctypes.c_void_p, ctypes.c_int,
                                           ctypes.c_uint32)),
    ]


class gbm_backend(ctypes.Structure):
    _fields_ = [("v0", gbm_backend_v0)]


class gbm_device_name(ctypes.Structure):
    """Only the front of gbm_device, enough to read v0.name."""
    _fields_ = [
        ("dummy", ctypes.c_void_p),
        ("backend_desc", ctypes.c_void_p),
        ("backend_version", ctypes.c_uint32),
        ("fd", ctypes.c_int),
        ("name", ctypes.c_char_p),
    ]


def main():
    ap = argparse.ArgumentParser()
    ap.add_argument("--backend", required=True)
    ap.add_argument("--accept", action="append", default=[])
    ap.add_argument("--refuse", action="append", default=[])
    args = ap.parse_args()

    lib = ctypes.CDLL(args.backend)
    if not hasattr(lib, GBM_GET_BACKEND_PROC):
        print("RESULT: FAIL " + GBM_GET_BACKEND_PROC + " not exported")
        return 2
    get_backend = getattr(lib, GBM_GET_BACKEND_PROC)
    get_backend.argtypes = [ctypes.c_void_p]
    get_backend.restype = ctypes.POINTER(gbm_backend)
    backend = get_backend(None)
    if not backend:
        print("RESULT: FAIL gbmint_get_backend returned NULL")
        return 2
    v0 = backend.contents.v0
    name = v0.backend_name
    if isinstance(name, bytes):
        name = name.decode("ascii", "replace")
    print("BACKEND_LIBRARY: " + args.backend)
    print("BACKEND_NAME: " + (name if name else "?"))
    print("BACKEND_VERSION: %d" % v0.backend_version)
    if v0.backend_version < GBM_BACKEND_ABI_VERSION:
        print("RESULT: FAIL backend_version below loader ABI")
        return 3

    ok = True
    for card in args.accept:
        fd = os.open(card, os.O_RDWR | os.O_CLOEXEC)
        dev = v0.create_device(fd, GBM_BACKEND_ABI_VERSION)
        if not dev:
            print("CARD %s: CREATE refused" % card)
            ok = False
        else:
            front = ctypes.cast(ctypes.c_void_p(dev),
                                ctypes.POINTER(gbm_device_name)).contents
            devname = front.name
            if isinstance(devname, bytes):
                devname = devname.decode("ascii", "replace")
            print("CARD %s: CREATE device name=%s fd=%d version=%d"
                  % (card, devname, front.fd, front.backend_version))
            if devname != "drm":
                print("RESULT: FAIL device name is not drm")
                return 5
        os.close(fd)
    for card in args.refuse:
        fd = os.open(card, os.O_RDWR | os.O_CLOEXEC)
        dev = v0.create_device(fd, GBM_BACKEND_ABI_VERSION)
        os.close(fd)
        if dev:
            print("CARD %s: CREATE device (expected refusal)" % card)
            ok = False
        else:
            print("CARD %s: CREATE refused" % card)

    if not ok:
        print("RESULT: FAIL")
        return 4
    print("RESULT: PASS")
    return 0


if __name__ == "__main__":
    sys.exit(main())

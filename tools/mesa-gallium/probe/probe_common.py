#!/usr/bin/env python3
# SPDX-License-Identifier: GPL-2.0-only
"""Shared ctypes plumbing for the SM750 gallium probes.

Everything is called through ctypes, so the tree needs no gbm, EGL or libdrm
headers at check time.  The probes never take DRM master, never set a mode and
never touch a seat, a VT or another user's process.

The dmabufs are created from libdrm dumb buffers plus drmPrimeHandleToFD, so
GBM is only used to open the card as an EGL platform device.
"""

import ctypes
import hashlib
import os
import sys

EGL_PLATFORM_GBM_MESA = 0x31D7
EGL_NONE = 0x3038
EGL_SURFACE_TYPE = 0x3033
EGL_PBUFFER_BIT = 0x0001
EGL_WINDOW_BIT = 0x0004
EGL_RENDERABLE_TYPE = 0x3040
EGL_OPENGL_BIT = 0x0008
EGL_OPENGL_API = 0x30A2
EGL_WIDTH = 0x3057
EGL_HEIGHT = 0x3056

GL_TEXTURE_2D = 0x0DE1
GL_TEXTURE_MIN_FILTER = 0x2801
GL_TEXTURE_MAG_FILTER = 0x2800
GL_NEAREST = 0x2600
GL_FRAMEBUFFER = 0x8D40
GL_COLOR_ATTACHMENT0 = 0x8CE0
GL_FRAMEBUFFER_COMPLETE = 0x8CD5
GL_RGBA = 0x1908
GL_UNSIGNED_BYTE = 0x1401
GL_VENDOR = 0x1F00
GL_RENDERER = 0x1F01
GL_VERSION = 0x1F02
GL_PACK_ALIGNMENT = 0x0D05

DRM_FORMAT_ARGB8888 = 0x34325241
DRM_FORMAT_XRGB8888 = 0x34325258
DRM_CLOEXEC = 0x80000
DRM_RDWR = 0x2
DRM_CAP_ADDFB2_MODIFIERS = 0x10
DRM_FORMAT_MOD_LINEAR = 0x0

EGL_LINUX_DMA_BUF_EXT = 0x3270
EGL_LINUX_DRM_FOURCC_EXT = 0x3271
EGL_DMA_BUF_PLANE0_FD_EXT = 0x3272
EGL_DMA_BUF_PLANE0_OFFSET_EXT = 0x3273
EGL_DMA_BUF_PLANE0_PITCH_EXT = 0x3274
EGL_DMA_BUF_PLANE0_MODIFIER_LO_EXT = 0x3443
EGL_DMA_BUF_PLANE0_MODIFIER_HI_EXT = 0x3444


def fail(code, message):
    print("FAIL: " + message, file=sys.stderr)
    raise SystemExit(code)


class drmVersion(ctypes.Structure):
    _fields_ = [
        ("major", ctypes.c_int),
        ("minor", ctypes.c_int),
        ("patchlevel", ctypes.c_int),
        ("name_len", ctypes.c_int),
        ("name", ctypes.c_char_p),
        ("date_len", ctypes.c_int),
        ("date", ctypes.c_char_p),
        ("desc_len", ctypes.c_int),
        ("desc", ctypes.c_char_p),
    ]


def load_egl_gl_gbm(egl_path=None):
    egl = ctypes.CDLL(egl_path or "libEGL.so.1")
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
    egl.eglCreateContext.argtypes = [ctypes.c_void_p, ctypes.c_void_p,
                                     ctypes.c_void_p, ctypes.POINTER(ctypes.c_int)]
    egl.eglCreateContext.restype = ctypes.c_void_p
    egl.eglMakeCurrent.argtypes = [ctypes.c_void_p, ctypes.c_void_p,
                                   ctypes.c_void_p, ctypes.c_void_p]
    egl.eglMakeCurrent.restype = ctypes.c_uint
    egl.eglGetError.restype = ctypes.c_int
    egl.eglDestroySurface.argtypes = [ctypes.c_void_p, ctypes.c_void_p]
    egl.eglDestroyContext.argtypes = [ctypes.c_void_p, ctypes.c_void_p]
    egl.eglTerminate.argtypes = [ctypes.c_void_p]

    gl.glGetError.restype = ctypes.c_uint
    gl.glGetString.argtypes = [ctypes.c_uint]
    gl.glGetString.restype = ctypes.c_char_p
    gl.glGenTextures.argtypes = [ctypes.c_int, ctypes.POINTER(ctypes.c_uint)]
    gl.glBindTexture.argtypes = [ctypes.c_uint, ctypes.c_uint]
    gl.glTexParameteri.argtypes = [ctypes.c_uint, ctypes.c_uint, ctypes.c_int]
    gl.glGenFramebuffers.argtypes = [ctypes.c_int, ctypes.POINTER(ctypes.c_uint)]
    gl.glBindFramebuffer.argtypes = [ctypes.c_uint, ctypes.c_uint]
    gl.glFramebufferTexture2D.argtypes = [ctypes.c_uint, ctypes.c_uint,
                                          ctypes.c_uint, ctypes.c_uint, ctypes.c_int]
    gl.glCheckFramebufferStatus.argtypes = [ctypes.c_uint]
    gl.glCheckFramebufferStatus.restype = ctypes.c_uint
    gl.glReadPixels.argtypes = [ctypes.c_int, ctypes.c_int, ctypes.c_int,
                                ctypes.c_int, ctypes.c_uint, ctypes.c_uint,
                                ctypes.c_void_p]
    gl.glPixelStorei.argtypes = [ctypes.c_uint, ctypes.c_int]
    gl.glFinish.argtypes = []

    gbm.gbm_create_device.argtypes = [ctypes.c_int]
    gbm.gbm_create_device.restype = ctypes.c_void_p
    gbm.gbm_device_destroy.argtypes = [ctypes.c_void_p]
    gbm.gbm_device_get_backend_name.argtypes = [ctypes.c_void_p]
    gbm.gbm_device_get_backend_name.restype = ctypes.c_char_p
    return egl, gl, gbm


def load_drm():
    drm = ctypes.CDLL("libdrm.so.2")
    drm.drmGetVersion.argtypes = [ctypes.c_int]
    drm.drmGetVersion.restype = ctypes.POINTER(drmVersion)
    drm.drmIsMaster.argtypes = [ctypes.c_int]
    drm.drmIsMaster.restype = ctypes.c_int
    drm.drmGetCap.argtypes = [ctypes.c_int, ctypes.c_uint64,
                              ctypes.POINTER(ctypes.c_uint64)]
    drm.drmGetCap.restype = ctypes.c_int
    drm.drmModeCreateDumbBuffer.argtypes = [
        ctypes.c_int, ctypes.c_uint32, ctypes.c_uint32, ctypes.c_uint32,
        ctypes.c_uint32, ctypes.POINTER(ctypes.c_uint32),
        ctypes.POINTER(ctypes.c_uint32), ctypes.POINTER(ctypes.c_uint64)]
    drm.drmModeCreateDumbBuffer.restype = ctypes.c_int
    drm.drmModeDestroyDumbBuffer.argtypes = [ctypes.c_int, ctypes.c_uint32]
    drm.drmModeDestroyDumbBuffer.restype = ctypes.c_int
    drm.drmPrimeHandleToFD.argtypes = [ctypes.c_int, ctypes.c_uint32,
                                       ctypes.c_uint32, ctypes.POINTER(ctypes.c_int)]
    drm.drmPrimeHandleToFD.restype = ctypes.c_int
    drm.drmModeAddFB2.argtypes = [
        ctypes.c_int, ctypes.c_uint32, ctypes.c_uint32, ctypes.c_uint32,
        ctypes.POINTER(ctypes.c_uint32), ctypes.POINTER(ctypes.c_uint32),
        ctypes.POINTER(ctypes.c_uint32), ctypes.POINTER(ctypes.c_uint32),
        ctypes.c_uint32]
    drm.drmModeAddFB2.restype = ctypes.c_int
    drm.drmModeRmFB.argtypes = [ctypes.c_int, ctypes.c_uint32]
    drm.drmModeRmFB.restype = ctypes.c_int
    return drm


def open_card(path):
    try:
        fd = os.open(path, os.O_RDWR | os.O_CLOEXEC)
    except OSError as exc:
        fail(2, "cannot open %s: %s" % (path, exc))
    return fd


def drm_version(drm, fd):
    ver = drm.drmGetVersion(fd)
    if not ver:
        fail(2, "drmGetVersion failed")
    return ver.contents


def pci_ids(card):
    name = os.path.basename(card)
    base = "/sys/class/drm/%s/device" % name
    try:
        with open(base + "/vendor", "r", encoding="ascii") as handle:
            vendor = int(handle.read().strip(), 16)
        with open(base + "/device", "r", encoding="ascii") as handle:
            device = int(handle.read().strip(), 16)
    except OSError as exc:
        fail(2, "cannot read PCI ids from %s: %s" % (base, exc))
    return vendor, device


def display_driver_name(egl, dpy):
    raw = egl.eglGetProcAddress(b"eglGetDisplayDriverName")
    if not raw:
        return None
    fn = ctypes.CFUNCTYPE(ctypes.c_char_p, ctypes.c_void_p)(raw)
    value = fn(ctypes.c_void_p(dpy))
    return value.decode("ascii", "replace") if value else ""


def as_int_array(values):
    return (ctypes.c_int * len(values))(*values)


def make_display(egl, gbm, card):
    """Open card without master, create the GBM device and its EGL display."""
    fd = open_card(card)
    dev = gbm.gbm_create_device(fd)
    if not dev:
        fail(2, "gbm_create_device failed on " + card)
    backend = gbm.gbm_device_get_backend_name(ctypes.c_void_p(dev))
    backend = backend.decode("ascii", "replace") if backend else ""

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
    print("GBM_BACKEND: " + backend)
    driver = display_driver_name(egl, dpy)
    if driver is None:
        fail(3, "eglGetDisplayDriverName is not available")
    print("EGL_DRIVER: " + driver)
    return fd, dev, dpy, driver


def make_current(egl, dpy):
    """Current OpenGL context with no window; llvmpipe accepts surfaceless.

    The sm750 GBM device exposes only a window-bit config, so ask for that
    first and fall back to a pbuffer config; no surface is ever created.
    """
    egl.eglBindAPI(EGL_OPENGL_API)
    config = None
    for surface_bit in (EGL_WINDOW_BIT, EGL_PBUFFER_BIT):
        attribs = [EGL_SURFACE_TYPE, surface_bit,
                   EGL_RENDERABLE_TYPE, EGL_OPENGL_BIT,
                   EGL_NONE]
        configs = (ctypes.c_void_p * 1)()
        count = ctypes.c_int(0)
        if egl.eglChooseConfig(ctypes.c_void_p(dpy), as_int_array(attribs),
                               configs, 1, ctypes.byref(count)) and count.value:
            config = configs[0]
            break
    if config is None:
        fail(4, "eglChooseConfig found no config (EGL error 0x%04x)"
             % egl.eglGetError())
    ctx = egl.eglCreateContext(ctypes.c_void_p(dpy), ctypes.c_void_p(config),
                               None, as_int_array([EGL_NONE]))
    if not ctx:
        fail(5, "eglCreateContext failed (EGL error 0x%04x)" % egl.eglGetError())
    if not egl.eglMakeCurrent(ctypes.c_void_p(dpy), None, None,
                              ctypes.c_void_p(ctx)):
        fail(6, "surfaceless eglMakeCurrent failed (EGL error 0x%04x)"
             % egl.eglGetError())
    return ctx


def gl_string(gl, name):
    value = gl.glGetString(name)
    return value.decode("ascii", "replace") if value else ""


def loaded_libgallium():
    paths = set()
    try:
        with open("/proc/self/maps", "r", encoding="ascii", errors="replace") as maps:
            for line in maps:
                parts = line.split()
                if not parts:
                    continue
                path = parts[-1]
                if path.startswith("/") and "libgallium" in path:
                    paths.add(path)
    except OSError:
        pass
    if not paths:
        fail(7, "no libgallium mapping in /proc/self/maps")
    for path in sorted(paths):
        digest = hashlib.sha256()
        with open(path, "rb") as handle:
            for chunk in iter(lambda: handle.read(1 << 20), b""):
                digest.update(chunk)
        print("LIBGALLIUM: %s sha256=%s" % (path, digest.hexdigest()))


def dumb_buffer(drm, fd, width, height, bpp=32):
    handle = ctypes.c_uint32(0)
    pitch = ctypes.c_uint32(0)
    size = ctypes.c_uint64(0)
    ret = drm.drmModeCreateDumbBuffer(fd, width, height, bpp, 0,
                                      ctypes.byref(handle), ctypes.byref(pitch),
                                      ctypes.byref(size))
    if ret:
        fail(2, "drmModeCreateDumbBuffer %dx%d failed: %d" % (width, height, ret))
    print("DUMB: %dx%d bpp=%d handle=%d pitch=%d size=%d"
          % (width, height, bpp, handle.value, pitch.value, size.value))
    return handle.value, pitch.value, size.value


def prime_export(drm, fd, handle):
    out = ctypes.c_int(-1)
    ret = drm.drmPrimeHandleToFD(fd, handle, DRM_CLOEXEC | DRM_RDWR,
                                 ctypes.byref(out))
    if ret or out.value < 0:
        fail(2, "drmPrimeHandleToFD failed: ret=%d fd=%d" % (ret, out.value))
    print("DMABUF_FD: %d (DRM_CLOEXEC|DRM_RDWR)" % out.value)
    return out.value


def map_dmabuf(dfd, size):
    import mmap
    try:
        return mmap.mmap(dfd, size, mmap.MAP_SHARED,
                         mmap.PROT_READ | mmap.PROT_WRITE)
    except (OSError, ValueError) as exc:
        fail(2, "mmap of dmabuf fd %d failed: %s" % (dfd, exc))


def create_egl_image(egl, dpy, attribs):
    raw = egl.eglGetProcAddress(b"eglCreateImageKHR")
    if not raw:
        fail(3, "eglCreateImageKHR is not available")
    fn = ctypes.CFUNCTYPE(ctypes.c_void_p, ctypes.c_void_p, ctypes.c_void_p,
                          ctypes.c_uint, ctypes.c_void_p,
                          ctypes.POINTER(ctypes.c_int))(raw)
    image = fn(ctypes.c_void_p(dpy), None, EGL_LINUX_DMA_BUF_EXT, None,
               as_int_array(attribs))
    return image


def import_texture(egl, gl, dpy, image):
    raw = egl.eglGetProcAddress(b"glEGLImageTargetTexture2DOES")
    if not raw:
        fail(3, "glEGLImageTargetTexture2DOES is not available")
    target = ctypes.CFUNCTYPE(None, ctypes.c_uint, ctypes.c_void_p)(raw)
    tex = ctypes.c_uint(0)
    gl.glGenTextures(1, ctypes.byref(tex))
    gl.glBindTexture(GL_TEXTURE_2D, tex.value)
    gl.glTexParameteri(GL_TEXTURE_2D, GL_TEXTURE_MIN_FILTER, GL_NEAREST)
    gl.glTexParameteri(GL_TEXTURE_2D, GL_TEXTURE_MAG_FILTER, GL_NEAREST)
    target(GL_TEXTURE_2D, ctypes.c_void_p(image))
    return tex.value


def read_texture_rgba(gl, tex, width, height):
    fbo = ctypes.c_uint(0)
    gl.glGenFramebuffers(1, ctypes.byref(fbo))
    gl.glBindFramebuffer(GL_FRAMEBUFFER, fbo.value)
    gl.glFramebufferTexture2D(GL_FRAMEBUFFER, GL_COLOR_ATTACHMENT0,
                              GL_TEXTURE_2D, tex, 0)
    status = gl.glCheckFramebufferStatus(GL_FRAMEBUFFER)
    if status != GL_FRAMEBUFFER_COMPLETE:
        fail(7, "framebuffer for the imported texture is incomplete: 0x%x"
             % status)
    gl.glPixelStorei(GL_PACK_ALIGNMENT, 1)
    buf = (ctypes.c_uint8 * (width * height * 4))()
    gl.glReadPixels(0, 0, width, height, GL_RGBA, GL_UNSIGNED_BYTE, buf)
    gl.glFinish()
    return buf


def expect_driver(actual, expected):
    if expected is not None and actual != expected:
        fail(8, "driver %r != expected %r" % (actual, expected))


def finish(egl, gl, gbm, dpy, ctx, dev, fd):
    error = gl.glGetError()
    egl.eglMakeCurrent(ctypes.c_void_p(dpy), None, None, None)
    egl.eglDestroyContext(ctypes.c_void_p(dpy), ctypes.c_void_p(ctx))
    egl.eglTerminate(ctypes.c_void_p(dpy))
    gbm.gbm_device_destroy(ctypes.c_void_p(dev))
    os.close(fd)
    print("GL_ERROR: %d" % error)
    if error:
        fail(7, "GL error %d" % error)

/* SPDX-License-Identifier: GPL-2.0-only */
/*
 * SM750 KMS dumb-buffer winsys.
 */

#ifndef SM750_DRM_PUBLIC_H
#define SM750_DRM_PUBLIC_H

struct sw_winsys;

struct sw_winsys *sm750_drm_winsys_create(int fd);

#endif /* SM750_DRM_PUBLIC_H */

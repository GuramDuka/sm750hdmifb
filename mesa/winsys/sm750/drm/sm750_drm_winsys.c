/* SPDX-License-Identifier: GPL-2.0-only */
/*
 * SM750 KMS dumb-buffer winsys.
 *
 * The hardware only provides a framebuffer, so presentation goes through
 * the generic sw/kms-dri winsys on the caller's DRM fd.
 */

#include "sm750_drm_public.h"

#include "util/u_debug.h"
#include "kms-dri/kms_dri_sw_winsys.h"

struct sw_winsys *
sm750_drm_winsys_create(int fd)
{
   if (fd < 0)
      return NULL;

   /* Test hook: force this descriptor to fail so the gbm fallback runs. */
   if (debug_get_bool_option("SM750_GALLIUM_FORCE_FAIL", false))
      return NULL;

   return kms_dri_create_winsys(fd);
}

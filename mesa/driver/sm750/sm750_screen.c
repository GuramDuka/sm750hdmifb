/*
 * SM750 gallium screen: llvmpipe over the KMS dumb-buffer winsys.
 */

#include <stdbool.h>
#include <stddef.h>

#include "sm750_public.h"

#include "sm750/drm/sm750_drm_public.h"
#include "frontend/sw_winsys.h"
#include "llvmpipe/lp_public.h"

struct pipe_screen *
sm750_screen_create(int fd, const struct pipe_screen_config *config)
{
   struct sw_winsys *winsys;
   struct pipe_screen *screen;

   (void)config;

   winsys = sm750_drm_winsys_create(fd);
   if (winsys == NULL)
      return NULL;

   screen = llvmpipe_create_screen(winsys);
   if (screen == NULL) {
      winsys->destroy(winsys);
      return NULL;
   }

   return screen;
}

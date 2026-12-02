/* SPDX-License-Identifier: GPL-2.0-only */
/*
 * SM750 gallium screen: llvmpipe over the KMS dumb-buffer winsys.
 *
 * Ownership: the screen owns the winsys. llvmpipe's destroy frees only the
 * screen, so this file chains the winsys destroy after it and keeps one
 * bookkeeping entry per live screen. The failure paths never reach the
 * registry, so the winsys is destroyed exactly once.
 */

#include <stdbool.h>
#include <stddef.h>
#include <stdio.h>

#include "sm750_public.h"

#include "pipe/p_screen.h"
#include "sm750/drm/sm750_drm_public.h"
#include "frontend/sw_winsys.h"
#include "llvmpipe/lp_public.h"
#include "util/simple_mtx.h"
#include "util/u_memory.h"

struct sm750_screen {
   struct pipe_screen *inner;
   struct sw_winsys *winsys;
   void (*inner_destroy)(struct pipe_screen *);
   struct sm750_screen *next;
};

static simple_mtx_t screens_lock = SIMPLE_MTX_INITIALIZER;
static struct sm750_screen *screens;
static bool screen_announced;

static void
sm750_screen_destroy(struct pipe_screen *screen)
{
   struct sm750_screen *entry;
   struct sm750_screen **link = &screens;

   simple_mtx_lock(&screens_lock);
   for (entry = screens; entry != NULL; entry = entry->next) {
      if (entry->inner == screen)
         break;
      link = &entry->next;
   }
   if (entry != NULL)
      *link = entry->next;
   simple_mtx_unlock(&screens_lock);

   /* A second destroy on the same pointer finds no entry and does nothing. */
   if (entry == NULL)
      return;

   entry->inner_destroy(screen);
   entry->winsys->destroy(entry->winsys);
   FREE(entry);
}

struct pipe_screen *
sm750_screen_create(int fd, const struct pipe_screen_config *config)
{
   struct sm750_screen *entry;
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

   entry = CALLOC_STRUCT(sm750_screen);
   if (entry == NULL) {
      screen->destroy(screen);
      winsys->destroy(winsys);
      return NULL;
   }

   entry->inner = screen;
   entry->winsys = winsys;
   entry->inner_destroy = screen->destroy;

   simple_mtx_lock(&screens_lock);
   if (!screen_announced) {
      fprintf(stderr, "sm750hdmidrm: SM750 screen created\n");
      screen_announced = true;
   }
   entry->next = screens;
   screens = entry;
   simple_mtx_unlock(&screens_lock);

   screen->destroy = sm750_screen_destroy;
   return screen;
}

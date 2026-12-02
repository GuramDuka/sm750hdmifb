/* SPDX-License-Identifier: GPL-2.0-only */
/*
 * SM750 gallium driver: screen entry point.
 *
 * The SM750 has no 3D engine, so this screen presents llvmpipe software
 * rendering through the KMS dumb-buffer winsys.
 */

#ifndef SM750_PUBLIC_H
#define SM750_PUBLIC_H

struct pipe_screen;
struct pipe_screen_config;

struct pipe_screen *sm750_screen_create(int fd,
                                        const struct pipe_screen_config *config);

#endif /* SM750_PUBLIC_H */

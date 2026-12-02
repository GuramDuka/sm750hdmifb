# SPDX-License-Identifier: GPL-2.0-only
libsm750drm = static_library(
  'sm750drm',
  'sm750_drm_winsys.c',
  gnu_symbol_visibility : 'hidden',
  include_directories : [
    inc_include, inc_src, inc_gallium, inc_gallium_aux, inc_gallium_winsys,
    inc_gallium_winsys_sw,
  ],
  dependencies : [dep_libdrm, idep_mesautil],
)

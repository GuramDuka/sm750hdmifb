# SPDX-License-Identifier: GPL-2.0-only
libsm750 = static_library(
  'sm750',
  'sm750_screen.c',
  gnu_symbol_visibility : 'hidden',
  include_directories : [
    inc_include, inc_src, inc_gallium, inc_gallium_aux, inc_gallium_drivers,
    inc_gallium_winsys,
  ],
  dependencies : [idep_mesautil, driver_swrast],
)

driver_sm750 = declare_dependency(
  compile_args : '-DGALLIUM_SM750',
  link_with : [libsm750, libsm750drm],
  dependencies : [driver_swrast],
)

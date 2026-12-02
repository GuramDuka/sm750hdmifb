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

driver_sm750 = declare_dependency(
  compile_args : '-DGALLIUM_SM750',
  link_with : libsm750drm,
)

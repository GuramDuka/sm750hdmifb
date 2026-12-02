STOP-GO: wave 1 of the SM750 Mesa gallium driver (plan 20261202-sm750-mesa-gallium, task T1)
Date: 2026-12-02. Actor: gem-researcher subagent. All runs rootless, card0 only, no seat,
no VT, no other uid, no compositor started. Host state: nothing installed, nothing replaced.

Summary
  The build, the load and both fallbacks are proven. Driver SELECTION as the plan describes
  it (a per-driver sm750hdmidrm_dri.so resolved by LIBGL_DRIVERS_PATH) does not exist in
  Mesa 25.3.6: an EGL/GBM client never dlopens a gallium driver, it links libgallium and
  picks a compile-time descriptor by kernel driver name. The working rootless selector is
  LD_LIBRARY_PATH over one rebuilt libgallium-25.3.6.so.
  Wave 1 is therefore GO as a mechanism proof and NO-GO as a plan-as-written proof: two of
  the seven gates (G2, G3 wording) and one plan assumption (plan.yaml:147) are contradicted
  by the source. A real SM750 driver and the KWin A/B need a plan revision before T2.

Gate table
  G1 build model            GO      01-build-model.txt
    cold meson setup 12.11 s + ninja 23.00 s = 35.11 s (gate 1200 s); product
    /mega/tmp/sm750/gallium-w1/build-g1/src/gallium/targets/dri/libgallium-25.3.6.so
    sha256 d5bfbfc32ade19e4e626e852a5315ec9e0a17fdba2b0bfd7a78f075941f67b03
    correction: the DRI target builds libgallium-<ver>.so, not a per-driver module;
    'sm750' is not a gallium-drivers value (meson.options:84).
  G2 selection              NO-GO as written, GO for substitute   02-loader-selection.txt
    file name: probe/fake-dri/sm750hdmidrm_dri.so + LIBGL_DRIVERS_PATH never opened
    (grep counts 0); kernel name -> pipe_loader_drm.c:95-101 -> kmsro descriptor.
    substitute: LD_LIBRARY_PATH over the rebuilt libgallium, stock glvnd EGL, PASS.
  G3 load                   GO (load model), driver identity deferred   03-load-probe.txt
    exit 0 RESULT PASS on /dev/dri/card0: display 0x555555881920, 1 config, current
    context, glGetError 0, EGL_MESA_query_driver "kms_swrast", GL_RENDERER
    "llvmpipe (LLVM 21.1.8, 256 bits)", GL_VERSION "4.5 (Compatibility Profile) Mesa 25.3.6";
    dmabuf import + export extensions present. The reported driver is kms_swrast because no
    sm750 descriptor exists yet; a file-based "sm750hdmidrm_dri.so" renderer string cannot
    occur in 25.3.6.
  G4 KWin renderer          NOT RUN (owner-gated)   04-kwin-egl.txt absent, see below
  G5 fallback               GO      05-fallback.txt
    forced primary failure -> kms_swrast/llvmpipe PASS (probe/05-force-primary, 05-stock-chain);
    zink is tried and fails with "ZINK: failed to choose pdev" (no render node on card0);
    GBM_ALWAYS_SOFTWARE=1 -> kms_swrast/llvmpipe PASS (probe/05-gbm-sw).
  G6 A/B staging timing     NOT RUN (owner-gated)   no numbers yet
  G7 licence/provenance     GO      07-licence.txt
    tree licence MIT AND BSD-3-Clause AND SGI-B-2.0; per-file table recorded; product has
    no vendor blob; T2 owns the docs/PROVENANCE.md attribution row.

G4/G6 preparation (deliverables, deliberately not executed)
  script   /mega/tmp/sm750/gallium-w1/owner-session/run-kwin-ab.sh   (read-only capture)
  runbook  docs/evidence/mesa-gallium/RUNBOOK-kwin-session.md
  Exact next action for the owner: read the runbook, then in HIS OWN session restart
  plasmalogin with the "after" environment
    LD_LIBRARY_PATH=/mega/tmp/sm750/gallium-w1/build-g1/src/gallium/targets/dri
  (NOT LIBGL_DRIVERS_PATH: that variable does nothing here) and capture, for before and
  after arms, the journal renderer line plus rows, frame_bytes, dma_bytes, batches,
  upload_us. The agent never restarts, signals or switches anything.

Reasons the plan needs a revision before T2
  1. plan.yaml:147 assumes LIBGL_DRIVERS_PATH file-name resolution. Source and experiments
     show it is dead for EGL/GBM (02-loader-selection.txt). Any acceptance criterion that
     names a driver file, or that expects the renderer string to come from
     sm750hdmidrm_dri.so, cannot pass and must be rewritten around the descriptor name.
  2. The delivery artefact changes: a new gallium driver is compiled INTO
     libgallium-25.3.6.so. Distribution packaging therefore cannot ship a
     one-file <name>_dri.so add-on without either replacing Fedora's libgallium (file
     conflict with mesa-libgallium) or shipping a complete libgallium plus a glvnd vendor
     json (the run-2 variant in 03-load-probe.txt). That is a packaging decision for
     wave 4/T5, not a wave-1 result.
  3. KWin under plasmalogin inherits the systemd user environment, so an env var only
     reaches it if it is set for the session itself (e.g. a drop-in or an owner-started
     session). This constrains how G6 can measure an A/B without installing anything.
  4. The gate G3 wording "from sm750hdmidrm_dri.so" should become "EGL_MESA_query_driver
     reports the sm750 descriptor" once T2 adds it; the load-model part already passes.

Options if the owner wants a driver effect this quarter
  A (recommended): revise T2 to add an sm750 descriptor + winsys inside libgallium, keep
    the wave-1 build/load/fallback model, and re-scope G6 to the full-libgallium variant.
  B: keep the plan text and switch to the full-stack variant (scratch libEGL_mesa + libgbm +
    libgallium + vendor json), which matches the plan's file-oriented wording only partly
    (still no per-driver file) and is already proven to load (03-load-probe.txt run 2).
  C: NO-GO on the Mesa plan; the kernel module keeps its own framebuffer path and the
    software fallback (kms_swrast) remains the only Mesa renderer for card0.

Evidence files written by this task
  docs/evidence/mesa-gallium/01-build-model.txt
  docs/evidence/mesa-gallium/02-loader-selection.txt
  docs/evidence/mesa-gallium/03-load-probe.txt
  docs/evidence/mesa-gallium/05-fallback.txt
  docs/evidence/mesa-gallium/07-licence.txt
  docs/evidence/mesa-gallium/STOP-GO.md
  docs/evidence/mesa-gallium/RUNBOOK-kwin-session.md
  docs/evidence/mesa-gallium/04-kwin-egl.txt      not produced (owner-gated, not run)
  raw logs: /mega/tmp/sm750/gallium-w1/probe/*.out,*.err,*.lddebug, build-g1.log

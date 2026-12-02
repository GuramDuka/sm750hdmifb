Runbook: the single owner-gated KWin session (G4 renderer + G6 A/B) - NOT RUN by the agent
Plan 20261202-sm750-mesa-gallium, wave 1. Prepared 2026-12-02.

Who runs it: the owner, in his own session. The agent must never start, stop or signal
KWin, plasmalogin, logind, or any VT, and never touches /sys/class/tty/tty0/active.

What this measures
  G4: the renderer string KWin itself reports (kwin_wayland journal), before and after.
  G6: per-step cost of one rendered frame and one pointer-driven present, before and after,
      with staging_timing=1, as rows, frame_bytes, dma_bytes, batches, upload_us.

Key fact before you start
  The switch variable is LD_LIBRARY_PATH, NOT LIBGL_DRIVERS_PATH.
  Mesa 25.3.6 never dlopens a gallium driver for EGL/GBM; the EGL vendor library and the
  GBM backend both link libgallium-25.3.6.so. Putting the rebuilt copy first in
  LD_LIBRARY_PATH replaces the whole gallium stack for that process tree.
  Evidence: docs/evidence/mesa-gallium/02-loader-selection.txt.

Preconditions (verify, all read-only)
  1. /dev/dri/card0 exists and /sys/class/drm/card0/device/driver is sm750hdmidrm.
  2. Probe still passes rootless:
       cd /mega/tmp/sm750/gallium-w1
       LD_LIBRARY_PATH=/mega/tmp/sm750/gallium-w1/build-g1/src/gallium/targets/dri \
         python3 probe/t1_probe.py | tail -1
     expected: RESULT: PASS
  3. sha256sum build-g1/src/gallium/targets/dri/libgallium-25.3.6.so
     expected: d5bfbfc32ade19e4e626e852a5315ec9e0a17fdba2b0bfd7a78f075941f67b03
  4. /usr/lib64/dri has not been written (mtime 2026-11-15 10:14:27).

Arm BEFORE (stock Mesa, no env change)
  a. Record the renderer line KWin logs:
       journalctl --user -b -u plasma-kwin_wayland --no-pager | grep -iE "renderer|OpenGL|EGL" | tail -20
     (if the unit name differs, journalctl --user -b | grep -i kwin | tail -50)
  b. Run the pointer-driven present and the frame capture with staging_timing=1 as usual for
     this project, and save rows, frame_bytes, dma_bytes, batches, upload_us to
     /mega/tmp/sm750/gallium-w1/owner-session/before-<utc>.txt
  c. Move the pointer during the fixed window so at least one present is pointer-driven.

Arm AFTER (rebuilt gallium)
  Restart your own session with the variable present in the environment KWin inherits,
  for example (owner's choice, one option):
    - a systemd user drop-in for plasma-kwin_wayland.service with
        Environment=LD_LIBRARY_PATH=/mega/tmp/sm750/gallium-w1/build-g1/src/gallium/targets/dri
    - or start the session from a shell that already exports it.
  Then repeat (a), (b), (c) and save to /mega/tmp/sm750/gallium-w1/owner-session/after-<utc>.txt.
  Expected after-string: renderer llvmpipe (LLVM 21.1.8, 256 bits) with driver
  "kms_swrast" until T2 adds the sm750 descriptor; if KWin reports zink or the stock llvmpipe
  from /usr/lib64, the variable did not reach the process tree - record that as the result.

Revert
  Remove the drop-in / unset the variable and restart your session the normal way.

Safety limits
  One session, owner present, stated duration. No VT change, no chvt, no signal to another
  uid, no card1, no seat or logind state. If anything looks wrong, stop and power-cycle is
  the owner's call.

Output to hand back
  /mega/tmp/sm750/gallium-w1/owner-session/{before,after}-<utc>.txt
  and the two renderer lines, so docs/evidence/mesa-gallium/04-kwin-egl.txt can be written.

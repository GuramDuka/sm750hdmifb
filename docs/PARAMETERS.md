<!-- SPDX-License-Identifier: GPL-2.0-only -->
# Module parameters

Most parameters are read when `sm750hdmidrm` loads and cannot be changed at
runtime. Use `sm750hdmidrm.name=value` on the kernel command line or an
`options sm750hdmidrm ...` line in `/etc/modprobe.d/`. Runtime parameters
override build-time defaults.

Seventeen parameters are deliberately writable after load and exposed with
mode `0644`, so they can be changed through
`/sys/module/sm750hdmidrm/parameters/` without a module reload: the scanout
format and the bbdither tone curve, upload batching and staging timing, the
test card, the scanout readback window, the A65 teardown trace and its
watchdog, and the panel gamma bit. Every other parameter is `0444` and is
fixed once the module is loaded.

`sm750-smi --list-fields` prints the allowed values or range of each writable
parameter next to its source line, and `sm750-smi --set NAME=VALUE` writes one
of these files directly. The tool checks the value against the same bound
before it opens the file, so a value the driver would clamp or reject is
refused rather than silently rounded.

## Writable parameters and their domains

The "Allowed" column is what the driver enforces, not a suggestion. Numeric
bounds are checked in `sm750_color_param_set` (`src/sm750_drm.c:6306`); the
rows that say "clamped" are bounded where the value is sampled, as noted.
`tests/check-sm750-smi.sh` asserts that the table the tool prints still
matches these lines.

| Parameter | Type | Default | Allowed | Declared at |
|---|---|---:|---|---|
| `scanout_format` | string | `rgb565-bbdither` | `xrgb8888`, `rgb565`, `rgb565-bbdither`; the deprecated alias `rgb565-dither` is accepted | `src/sm750_drm.c:344` |
| `dither_green_gain` | int | `100` | 0 to 100 | `src/sm750_drm.c:357` |
| `color_brightness` | int | `0` | -100 to 100; refused with `EOPNOTSUPP` while the bbdither backend is inactive | `src/sm750_drm.c:347` |
| `color_contrast` | int | `0` | -100 to 100; same backend condition | `src/sm750_drm.c:349` |
| `color_gain_red` | int | `100` | 50 to 150; same backend condition | `src/sm750_drm.c:351` |
| `color_gain_green` | int | `100` | 50 to 150; same backend condition | `src/sm750_drm.c:353` |
| `color_gain_blue` | int | `100` | 50 to 150; same backend condition | `src/sm750_drm.c:355` |
| `panel_gamma` | bool | `0` (`N`) | `0` or `1`; read back as `N` or `Y` | `src/sm750_drm.c:360` |
| `cursor_debug` | bool | `0` | `0` or `1`; gates the cursor atomic-check lines and the per-write `cursor write:` trace line. With `0` a Plasma session logs nothing from that path while the counters still advance | `src/sm750_drm.c:366` |
| `dma_batch_rows` | uint | `16` | 1 to 128 rows; clamped at sampling (`src/sm750_drm.c:2917`) | `src/sm750_drm.c:371` |
| `staging_timing` | bool | `0` | `0` or `1` | `src/sm750_drm.c:372` |
| `crc_window_bytes` | uint | `262144` | 4096 to 4294967295 bytes; rounded down to a multiple of 4 and clamped to the visible scanout area (`src/sm750_drm.c:3830`) | `src/sm750_drm.c:380` |
| `a65_trace` | bool | `0` | `0` or `1` | `src/sm750_drm.c:426` |
| `a65_watchdog_ms` | uint | `8000` | 0 disables it, otherwise 1000 to 120000 ms, clamped at sampling (`src/sm750_drm.c:523`) | `src/sm750_drm.c:437` |
| `test_pattern` | string | `auto` | `off`, `auto`, `always`; read once at probe, so a write takes effect on reload | `src/sm750_drm.c:473` |
| `test_pattern_period_ms` | uint | `5000` | 0 holds a static card, otherwise 500 to 600000 ms, clamped at sampling | `src/sm750_drm.c:474` |
| `test_pattern_anim_ms` | uint | `40` | 0 disables animation, otherwise 10 to 1000 ms, clamped at sampling | `src/sm750_drm.c:475` |

`pm_probe` is not a module parameter and is not reachable through `--set`; it
is the one writable device attribute and is described below.

## Everyday options

| Parameter | Default | Purpose |
|---|---:|---|
| `scanout_format` | `rgb565-bbdither` | `xrgb8888`, `rgb565`, or dithered `rgb565-bbdither`; writable at runtime, a live switch suspends and resumes the pipe instead of reloading the module. The deprecated `rgb565-dither` alias remains accepted. |
| `dither_green_gain` | `100` | Green-channel gain from 0 to 100 for `rgb565-bbdither`, applied to the green value before quantisation and composed with `color_gain_green`. `100` is neutral. Writable through sysfs and applied live. |
| `color_brightness` | `0` | -100 to 100, added after the gain stage and before contrast. Writable through sysfs, applied live, and refused with `EOPNOTSUPP` while the bbdither backend is inactive. |
| `color_contrast` | `0` | -100 to 100, scales the deviation from code 128 after brightness. Writable through sysfs, applied live, refused while the bbdither backend is inactive. |
| `color_gain_red` | `100` | 50 to 150, per-channel gain applied to the red value before quantisation. Writable through sysfs, applied live, refused while the bbdither backend is inactive. |
| `color_gain_green` | `100` | 50 to 150, per-channel gain for green, multiplied with `dither_green_gain`. Writable through sysfs, applied live, refused while the bbdither backend is inactive. |
| `color_gain_blue` | `100` | 50 to 150, per-channel gain for blue. Blue has its own 5-bit quantiser table so it no longer shares red's. Writable through sysfs, applied live, refused while the bbdither backend is inactive. |
| `panel_gamma` | `N` | Set or clear `PANEL_DISPLAY_CTRL` bit 3, the only gamma control the silicon has: it enables the panel's own fixed curve and there is no programmable LUT. Read-modify-write, applied live while a client scans out, re-applied after a chip reset or resume, and logged as `panel_gamma=<n> applied: PANEL_DISPLAY_CTRL=0x...`. Off by default because the reconstructed vendor VBIOS never enables it. |
| `edid_only` | `1` | Use valid EDID modes instead of the driver catalogue. |
| `softscale_wide` | `0` | Add logical 2464/2560x1080 modes when `edid_only=0`. |
| `sharpen` | `0` | Apply fixed 8% sharpening after horizontal soft scaling. |
| `double_shadow` | `0` | Snapshot source rows and trim update regions to pixels that really changed. |
| `disable_hardware_cursor` | `0` | Set to `1` to use a software-rendered cursor instead of the 64x64 hardware plane. |
| `async_updates` | `1` | Copy reported changed regions into a latest-frame mailbox and perform scaling, dithering and VRAM upload on a dedicated worker. Set to `0` to restore synchronous updates for diagnosis. |
| `enable_dma` | `0` | Opt-in eight-row DMA1 uploads. Off by default because a full 1920x1080 RGB565 frame measured 24.2 ms through `memcpy_toio` (171 MB/s) against about 70 ms through DMA1 (59 MB/s). Set to `1` only for experiments; `disable_dma` still vetoes it. The 30 ms `SM750_DRM_DMA_TIMEOUT_US` covers the largest 524288 B staging batch at the measured rate. |
| `dma_batch_rows` | `16` | Writable through sysfs. Sampled once per update, clamped to 1-128 rows. Two staging buffers reserve 512 KiB each to support runtime comparisons. |
| `staging_timing` | `0` | Writable through sysfs. Log full-frame conversion/upload time and subsequent flip wait separately. Enable only during measurement. |
| `disable_dma` | `0` | Deprecated safety veto. If set, CPU uploads are forced even when `enable_dma=1`. |
| `backbuffer_staging` | `1` | Render an exact full-frame update into off-screen VRAM, then present it with the display controller's vblank-synchronised address flip. It is automatically unavailable when two scanout buffers do not fit. |
| `shadow_dma_min_bytes` | `4096` | Smallest aligned upload span sent through DMA1. The one-RGB565-scanline default avoids DMA setup overhead for small interactive updates. Valid range is checked at probe. |
| `crc_window_bytes` | `262144` | Writable through sysfs. Bytes read from the visible scanout offset for each CRC entry and by the `sm750_scanout` debugfs dump; the CRC source and the dump share one window, so widening it changes both. The value is sampled on every use, so a write takes effect on the next vblank or dump. Values below 4096 are raised to 4096, the length is rounded down to a multiple of 4 and clamped to the visible frame, so a larger write cannot read past it. Growing it to a whole frame is a diagnostic action, not something to poll: a full 1920x1080 XRGB8888 frame at pitch 7680 is 8294400 bytes, and the dump prints every byte in hex. |
| `a65_trace` | `0` | Writable through sysfs. Print an `A65: <step>` line through `pr_err` (stderr-level printk, visible at the default loglevel) while the driver tears down: every step of `sm750_pci_remove()` and the shadow-workqueue teardown. It is instrumentation for defect A65, off by default, and it runs only during teardown. Enable it before a controlled hot remove that is expected to wedge; the last mark names the step that was executing. See `docs/DEFECTS.md` A65 and `docs/evidence/runtime/52-a65-teardown-trace.txt`. |
| `a65_watchdog_ms` | `8000` | Writable through sysfs. Instrumentation for defect A65, not a fix: a delayed work on a private workqueue prints `A65: teardown stuck after <step>` through `pr_err` when a teardown has not finished within this many milliseconds of starting, naming the step it had last entered. `0` disables it; any other value is clamped to 1000-120000 ms. The work takes no driver mutex, no console lock and no teardown path, so it can report while `.remove` is blocked on `console_lock` or `cancel_work_sync()`. A completed teardown cancels it and prints nothing. |
| `test_pattern` | `auto` | Writable through sysfs. Test-card fallback when no client paints the panel: `off` never paints, `auto` paints only a frame that samples as entirely blank and is not owned by a userspace DRM master, `always` paints on every enable. Skipped on softscaled windows, below 320x200, and when the frame does not fit the VRAM left after the scanout offset. Inert, in every mode, while a scanout CRC source is armed: arming it cancels a running card and the flag stays set across a suspend/resume of the source. |
| `test_pattern_period_ms` | `5000` | Writable through sysfs. Milliseconds between test-card palette rotations; `0` keeps the palette static. Values outside 500-600000 ms are clamped once with a `drm_info` line. |
| `test_pattern_anim_ms` | `40` | Writable through sysfs. Milliseconds between test-card animation ticks (25 fps at the default); `0` stops the bouncing disc and leaves the card with the palette rotation only. Values outside 10-1000 ms are clamped once with a `drm_info` line. |
| `preferred_width` | `0` | Preferred exposed mode width; use with height and refresh. |
| `preferred_height` | `0` | Preferred exposed mode height. |
| `preferred_refresh` | `0` | Preferred integer refresh rate in hertz. |

## Board wiring

| Parameter | Default | Purpose |
|---|---:|---|
| `dvo_clock_phase` | `-1` | `-1` uses the board option-ROM strap, `0` rising edge, `1` falling edge. |
| `sii9024_scl` | `12` | SM750 GPIO used for SiI9024A software-I2C clock. |
| `sii9024_sda` | `13` | SM750 GPIO used for SiI9024A software-I2C data. |

Changing these can prevent transmitter detection. Defaults match the tested
`SE-DP750A-HDMI`; they are not generic SM750 wiring.

## Transmitter diagnostics

These switches exist to reproduce individual hardware investigations. They are
not normal configuration and may blank or destabilize the link.

| Parameter | Default | Diagnostic effect |
|---|---:|---|
| `sii9024_dvi` | `0` | Force DVI signalling through the HDMI connector. |
| `sii9024_falling_edge` | `0` | Sample the 24-bit input bus on the falling pixel-clock edge. |
| `sii9024_tpi_totals` | `1` | Program TPI raster totals as documented by the programming guide and board ROM. |
| `sii9024_no_termination` | `0` | Disable internal TMDS source termination for an isolated electrical test. |
| `sii9024_force_termination` | `0` | Explicitly enable source termination, including in the ROM replay path. Do not combine with `sii9024_no_termination`. |
| `sii9024_clean_init` | `0` | Omit inherited board-ROM compatibility writes and use only documented TPI initialization. |
| `sii9024_rom_exact` | `0` | Replay the board's 720p option-ROM initialization order. Limited diagnostic modes only. |
| `sii9024_rom_hdmi` | `0` | With `sii9024_rom_exact`, replace the final DVI enable with HDMI and a valid AVI InfoFrame. |
| `sii9024_force_black` | `0` | With `sii9024_rom_exact`, replace incoming RGB with transmitter-generated black while retaining sync/TMDS. |

## Build-time defaults

One package supports every profile. Separate DKMS variants are unnecessary.
To compile different defaults:

```sh
make \
  SM750_DRM_SCANOUT_DEFAULT=rgb565-bbdither \
  SM750_DRM_DEFAULT_EDID_ONLY=1 \
  SM750_DRM_DEFAULT_SOFTSCALE_WIDE=0 \
  SM750_DRM_DEFAULT_SHARPEN=0 \
  SM750_DRM_DEFAULT_DOUBLE_SHADOW=0 \
  SM750_DRM_DEFAULT_DISABLE_HARDWARE_CURSOR=0 \
  SM750_DRM_DEFAULT_ENABLE_DMA=0 \
  SM750_DRM_DEFAULT_ASYNC_UPDATES=1
```

`SM750_DRM_SCANOUT_DEFAULT` also accepts `xrgb8888` and `rgb565`.

## Sysfs attributes

These are not module parameters and are not writable. Since 0.6.4 the driver
publishes twelve read-only monitoring attributes on the PCI device, so they
appear as `/sys/class/drm/cardN/device/<name>`. They exist for
`tools/sm750-smi`; the tool keeps its libdrm, debugfs and `n/a` fallbacks, so
an older module still works. Format is what `sysfs_emit()` writes, one value
per file.

Eleven more read-only attributes on the same node, the GAP-B8 retry and
failure counters, are documented in "GAP-B8 retry and failure counters" below.
They are additive: a module without them, 0.6.10 and older, has no `b8_*` file
at all. The 0.6.11 load on this host has all eleven, and
`docs/evidence/runtime/57-instrumented-load.txt` reads each one.

| Attribute | Format | Meaning |
|---|---|---|
| `mem_info_vram_total` | decimal bytes | Total VRAM. Same value as `vram_total_bytes`; the tool tries both names. |
| `vram_total_bytes` | decimal bytes | Total VRAM. |
| `vram_used_bytes` | decimal bytes | VRAM the driver reserves: the shadow front buffer, the staged backbuffer, the hardware cursor buffer and the DMA1 test buffer. Not total TTM usage; an exact VRAM-manager figure is not available on the shadow path. |
| `active_mode` | `WxH`, or empty | Active pipe's `hdisplay`x`vdisplay`. Empty when no pipe is enabled, which makes the tool fall back to the connector's modes list. |
| `active_mode_refresh_hz` | `NN.NN`, or empty | `drm_mode_vrefresh()` of the active mode, two decimals. |
| `active_mode_pixel_clock_khz` | decimal kHz, or empty | `mode->clock` of the active mode. |
| `hpd` | `0`, `1` or `-1` | SiI9024A hot-plug-detect bit. `-1` when the transmitter read fails. |
| `rxsense` | `0`, `1` or `-1` | SiI9024A receiver-sense bit. `-1` when the transmitter read fails. |
| `link_state` | `connected`, `receiver-only`, `hpd-only`, `disconnected`, or `unknown` | Derived from the same two bits. `unknown` when the read fails. |
| `active_crtc` | decimal index, or `-1` | Index of the enabled CRTC. `-1` when no pipe is enabled. |
| `vblank_count` | decimal | DRM core's vblank counter for the pipe, the one `drm_crtc_handle_vblank()` advances. |
| `crc_supported` | `0` or `1` | `1` only on kernels where the driver registers `.get_crc_sources` (`7.0.0` and later). |

`hpd`, `rxsense` and `link_state` read the transmitter's interrupt status over
the bit-banged i2c bus: two register reads, roughly a millisecond. They never
clear the latched event bits, so a monitoring read cannot consume a link event,
but they are not suitable for a tight polling loop.

### GAP-B8 retry and failure counters

Eleven further read-only attributes witness the failure path GAP-B8 is about
(`docs/evidence/gap-b8/02-counter-design.txt`). They are monotonic `atomic64_t`
counters incremented on the path they count and never under a lock, so reading
one cannot perturb a modeset, and they carry no state a read could consume.
`b8_counters_epoch_s` is the module-probe time in seconds of
`ktime_get_boottime_seconds()`: if it changes between two samples, the module
was reloaded and every other value restarted from zero.

| Attribute | Format | Meaning |
|---|---|---|
| `b8_mode_attempts` | decimal | Calls into the pipe enable, including the retry from `sm750_pipe_update()` and enables that fail before touching hardware. |
| `b8_mode_failures` | decimal | Enables that reached the enable's fail branch and logged `failed to enable HDMI mode`. |
| `b8_mode_retries` | decimal | Retries of a failed enable issued by `sm750_pipe_update()`; counted before the retry runs, so a hang still shows. |
| `b8_stage_failures` | six lines, `<stage> <decimal>` | The same failures split by `enum sm750_mode_stage`, in `sm750_mode_stage_names[]` order. The one multi-line attribute. |
| `b8_i2c_write_timeouts` | decimal | Register writes that returned `-ETIMEDOUT`, one per timed-out attempt, including ones a later attempt recovered. |
| `b8_i2c_recoveries` | decimal | Event-driven bus clears: the write-retry loop, the DDC-grant retry and the EDID sequential-read failure. The per-modeset pre-clear and the shutdown clear are housekeeping, not events, and are not counted. |
| `b8_ready_expired` | decimal | `sii902x_wait_receiver_ready()` exhausted its budget and the enable proceeded anyway. |
| `b8_ddc_grant_timeouts` | decimal | DDC grant attempts that never saw the grant bit, one per attempt. |
| `b8_edid_reads` | decimal | EDID reads that started on a powered-up transmitter (a powered-down part returns early and is not an attempt). |
| `b8_edid_failures` | decimal | EDID sequential-read failures and failures to release the DDC bus. |
| `b8_counters_epoch_s` | decimal seconds | `ktime_get_boottime_seconds()` at probe: the reload marker for the set above. |

The counters exist because a recovered i2c transient returns success and prints
nothing (defect A42), so the kernel log cannot witness it. Their invariants hold
by construction: `b8_mode_attempts >= b8_mode_failures >= b8_mode_retries`, the
six `b8_stage_failures` numbers sum to `b8_mode_failures`, and
`b8_i2c_recoveries` never exceeds
`b8_i2c_write_timeouts + b8_ddc_grant_timeouts + b8_edid_failures`.
`tests/check-sysfs-attributes.sh` holds them to the same show-function rules as
the monitoring attributes and rejects a counter whose increment is missing or
off the retry path.

### pm_probe

`/sys/bus/pci/devices/0000:01:00.0/pm_probe` is the one writable attribute the
driver publishes. Its mode is `0200`, so only root can write it, and it exists
only to call the driver's suspend and resume callback bodies from a running
system. Write one of three words:

| Write | Effect |
|---|---|
| `suspend` | Calls `sm750_pm_suspend()` once and logs its return value. |
| `resume` | Calls `sm750_pm_resume()` once and logs its return value. |
| `cycle` | Calls suspend, then resume only if suspend returned 0. A failed suspend logs `resume skipped` and nothing is resumed. |

Three guards run before either callback, each refusing with an error and a
`pm probe: refused: ...` line: a DRM client holds master (`-EBUSY`); the device
is not registered with DRM, so `sdev->drm.dev` is NULL (`-EBUSY`); or
`drm_dev_enter()` fails because the device is unplugged or already shutting
down (`-EBUSY`). A missing driver-data pointer is refused as well (`-ENODEV`);
that case can only be logged with `pr_info()`, because there is no DRM device
to name. A dedicated mutex serialises concurrent probes, and the callback runs
inside the `drm_dev_enter()` / `drm_dev_exit()` bracket.

The write returns the byte count on success, `-EINVAL` for anything that is not
one of the three words, and the callback's own non-zero return otherwise. A
failing callback therefore makes `echo cycle > pm_probe` fail, and a script
under `set -e` stops at that line. The kernel log carries the evidence, and the
wording differs per command:

| Write | Result lines in the kernel log |
|---|---|
| `suspend` | `pm probe: command suspend`, then `pm probe: suspend returned <n>` |
| `resume` | `pm probe: command resume`, then `pm probe: resume returned <n>` |
| `cycle` | `pm probe: command cycle`, then one of `pm probe: cycle suspend failed: <n>, resume skipped`, `pm probe: cycle suspend ok, resume failed: <n>`, or `pm probe: cycle suspend ok, resume ok` |

`<n>` is the callback return value; the guarded paths return 0. The three
`cycle` lines are the only result a guarded cycle writes, and a consumer that
matched only `<cmd> returned <n>` therefore read a successful `cycle` as a
missing result line. That was defect A67, fixed in `tools/sm750-pm-probe.sh`
and pinned against the literals above by `tests/check-pm-probe.sh` section k,
so a drift in either file fails `make check`
(`docs/evidence/runtime/50-pm-probe-cycle.txt`).

This is NOT a system sleep. It calls the driver's callback bodies only: there
is no PCI config space save and restore, the device never enters D3hot, and no
power state changes. A pass here says the callbacks run and return 0; it is not
evidence that system sleep works, because the parts of a real cycle the driver
does not own - PCI core state, the platform wake path, the firmware and every
other device on the bus - are not exercised.

Intended use: reach the callbacks without a system-wide cycle. On the reference
host two neighbouring Tesla P100s refused `pm_test=devices`
(`docs/DEFECTS.md` A66); the owner then set
`nvidia.NVreg_PreserveVideoMemoryAllocations=0` and the armed devices cycle
passed on 2026-11-27
(`docs/evidence/runtime/49-pmtest-devices-cycle.txt`). The attribute remains a
convenience for a running system, not the measurement itself.

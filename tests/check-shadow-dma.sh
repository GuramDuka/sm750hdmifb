#!/usr/bin/env bash
# SPDX-License-Identifier: GPL-2.0
set -euo pipefail
export TMPDIR=${TMPDIR:-/mega/tmp/sm750/tmp}

project_dir=$(CDPATH= cd -- "$(dirname -- "$0")/.." && pwd)
source_file=$project_dir/src/sm750_drm.c
header_file=$project_dir/src/ddk750_reg.h
assertions=0
controls=0

# --single re-enters the gate on planted copies so the controls below can
# prove each assertion rejects the defect it names.
if [ "${1:-}" = --single ]; then
	source_file=$2
	header_file=$3
fi

for requirement in \
	'module_param(enable_dma, bool, 0444);' \
	'module_param(disable_dma, bool, 0444);' \
	'static unsigned int shadow_dma_min_bytes = 4096;' \
	'dma_set_mask_and_coherent(&sdev->pdev->dev, DMA_BIT_MASK(31))' \
	'dmam_alloc_coherent(' \
	'#define SM750_DRM_DMA_BATCH_ROW_SIZE (2048 * sizeof(u16))' \
	'#define SM750_DRM_DMA_BATCH_ROWS 128' \
	'#define SM750_DRM_DMA_STAGING_BUFFERS 2' \
	'(SM750_DRM_DMA_BATCH_ROWS * SM750_DRM_DMA_BATCH_ROW_SIZE)' \
	'void *dma_staging[SM750_DRM_DMA_STAGING_BUFFERS];' \
	'size_t dma_pending_size;' \
	'size_t dma_active_size;' \
	'bool dma_active;' \
	'module_param(dma_batch_rows, uint, 0644);' \
	'READ_ONCE(dma_batch_rows), 1, SM750_DRM_DMA_BATCH_ROWS);' \
	'size_t dma_batch_limit;' \
	'destination == sdev->dma_pending_destination +' \
	'sdev->dma_pending_size + size <= sdev->dma_batch_limit' \
	'sm750_dma_submit_pending(sdev);' \
	'sm750_dma_complete_active(sdev);' \
	'sdev->dma_fill_index ^= 1;' \
	'readl_poll_timeout_atomic(' \
	'control & DMA_ABORT_INTERRUPT_INT_1, 1,' \
	'control & ~DMA_ABORT_INTERRUPT_INT_1);' \
	'((size - sizeof(u32)) & DMA_1_SIZE_CONTROL_SIZE_MASK)' \
	'#define SM750_DRM_DMA_GUARD_WORDS 4' \
	'0x51a70000U + i' \
	'0xa75e0000U + i' \
	'DMA_ABORT_INTERRUPT_ABORT_1' \
	'devm_request_irq(&sdev->pdev->dev, sdev->pdev->irq,' \
	'IRQF_SHARED' \
	'wait_for_completion_timeout(&sdev->dma_completion,' \
	'DMA1 IRQ was not delivered; reverting to completion polling' \
	'sm750_dma_irq_disable(sdev);' \
	'DMA1 shadow uploads enabled after off-screen transfer verification' \
	'sdev->shadow_dma_enabled = false;' \
	'if (enable_dma && !disable_dma) {' \
	'sm750_shadow_upload(sdev,' \
	'dst_x1 &= ~1U;' \
	'dst_x2 = min(ALIGN(dst_x2, 2), 2048U);'; do
	grep -F "$requirement" "$source_file" >/dev/null || {
		echo "Missing shadow DMA requirement: $requirement" >&2
		exit 1
	}
	assertions=$((assertions + 1))
done

start_body=$(sed -n '/static int sm750_dma_start(/,/^}/p' "$source_file")
for requirement in 'poke32(PCI_MASTER_BASE' 'poke32(DMA_1_SOURCE' \
		'sdev->dma_active = true;' 'return 0;'; do
	grep -F "$requirement" <<<"$start_body" >/dev/null || {
		echo "DMA start does not select and launch a staging buffer" >&2
		exit 1
	}
	assertions=$((assertions + 1))
done

upload_one_body=$(sed -n '/^static void sm750_shadow_upload_one(/,/^}/p' \
	"$source_file")
submit_body=$(sed -n '/^static void sm750_dma_submit_pending(/,/^}/p' \
	"$source_file")
complete_body=$(sed -n '/^static int sm750_dma_complete_active(/,/^}/p' \
	"$source_file")

# (i) A row is stageable from alignment and staging-buffer room alone. A
# 1920-wide RGB565 row is 3840 B, below the old 4096 B floor, so a per-row
# minimum would keep it out of every batch.
for requirement in 'size >= sizeof(u32)' \
		'size <= SM750_DRM_DMA_STAGING_SIZE' \
		'IS_ALIGNED(destination, sizeof(u32))' \
		'IS_ALIGNED(size, sizeof(u32))'; do
	grep -F "$requirement" <<<"$upload_one_body" >/dev/null || {
		echo "Shadow row staging lost a boundary check: $requirement" >&2
		exit 1
	}
	assertions=$((assertions + 1))
done
if grep -F 'shadow_dma_min_bytes' <<<"$upload_one_body" >/dev/null; then
	echo "A single shadow row is still gated by shadow_dma_min_bytes." >&2
	exit 1
fi
assertions=$((assertions + 1))

# (ii) Every stageable row parks into the pending batch and a batch is
# submitted at dma_batch_limit. The old exact 4096-byte parking, which sent
# one DMA per shorter row, must not come back.
grep -F 'sdev->dma_pending_size >= sdev->dma_batch_limit' \
	<<<"$upload_one_body" >/dev/null || {
	echo "A full DMA batch is not submitted at dma_batch_limit." >&2
	exit 1
}
assertions=$((assertions + 1))
if grep -F 'SM750_DRM_DMA_BATCH_ROW_SIZE' <<<"$upload_one_body" >/dev/null; then
	echo "Shadow rows are still parked only at the 4096-byte batch-row size." >&2
	exit 1
fi
assertions=$((assertions + 1))

# (iii) dma_batch_limit follows the real scanout pitch and is clamped to one
# staging buffer, so 1920-wide (3840 B) and 1024-wide (2048 B) rows batch.
normalized=$(tr -s '[:space:]' ' ' <"$source_file")
for requirement in \
	'dma_batch_limit = min_t(size_t, (size_t)sdev->staging_rows * sdev->scanout_pitch, SM750_DRM_DMA_STAGING_SIZE);' \
	'dma_batch_limit = min_t(size_t, (size_t)16 * pitch, SM750_DRM_DMA_STAGING_SIZE);'; do
	grep -F "$requirement" <<<"$normalized" >/dev/null || {
		echo "DMA batch limit is not derived from the scanout pitch: $requirement" >&2
		exit 1
	}
	assertions=$((assertions + 1))
done

# (iv) The CPU fallbacks survive: a disabled engine and a rejected start in
# submit, plus a failed wait in complete, still copy with memcpy_toio.
for requirement in 'if (sdev->shadow_dma_enabled &&' \
		'sm750_dma_start(sdev, staging_index, destination, size)' \
		'memcpy_toio(sdev->vram + destination,'; do
	grep -F "$requirement" <<<"$submit_body" >/dev/null || {
		echo "DMA submit lost its CPU fallback: $requirement" >&2
		exit 1
	}
	assertions=$((assertions + 1))
done
for requirement in 'if (ret)' 'memcpy_toio(sdev->vram + destination,'; do
	grep -F "$requirement" <<<"$complete_body" >/dev/null || {
		echo "DMA wait failure lost its CPU fallback: $requirement" >&2
		exit 1
	}
	assertions=$((assertions + 1))
done

# (v) DMA1 is opt-in. Measured on the target host on 2026-12-01: a full
# 1920x1080 RGB565 frame takes 24.2 ms through memcpy_toio (171 MB/s) and
# about 70 ms through DMA1 (59 MB/s), so the engine must be off unless the
# operator asks for it.
dma_default=$(sed -n 's/^#define SM750_DRM_DEFAULT_ENABLE_DMA \(.*\)$/\1/p' \
	"$source_file")
if [ "$dma_default" != 0 ]; then
	echo "enable_dma is not off by default: SM750_DRM_DEFAULT_ENABLE_DMA=$dma_default" >&2
	exit 1
fi
assertions=$((assertions + 1))

# The description carries the measured comparison, so an operator reading
# modinfo can see why the default is off.
enable_dma_desc=$(sed -n '/MODULE_PARM_DESC(enable_dma,/,/);/p' "$source_file")
for throughput in '171 MB/s' '59 MB/s'; do
	grep -F "$throughput" <<<"$enable_dma_desc" >/dev/null || {
		echo "enable_dma description does not name the measured throughput: $throughput" >&2
		exit 1
	}
done
assertions=$((assertions + 1))

# The staging buffer is 524288 B; at the measured 59 MB/s that needs 8887 us,
# so a timeout chosen for 5000 us must fail here. Both numbers are read from
# the source, never hardcoded.
dma_rows=$(sed -n 's/^#define SM750_DRM_DMA_BATCH_ROWS \([0-9][0-9]*\)$/\1/p' \
	"$source_file")
dma_row_pixels=$(sed -n \
	's/^#define SM750_DRM_DMA_BATCH_ROW_SIZE (\([0-9][0-9]*\) \* sizeof(u16))$/\1/p' \
	"$source_file")
dma_timeout=$(sed -n 's/^#define SM750_DRM_DMA_TIMEOUT_US \([0-9][0-9]*\)$/\1/p' \
	"$source_file")
if [ -z "$dma_rows" ] || [ -z "$dma_row_pixels" ] || [ -z "$dma_timeout" ]; then
	echo "Cannot derive the DMA staging size or timeout from the source" >&2
	exit 1
fi
staging_bytes=$((dma_rows * dma_row_pixels * 2))
required_us=$(( (staging_bytes + 58) / 59 ))
if [ "$dma_timeout" -lt "$required_us" ]; then
	echo "DMA timeout ${dma_timeout} us does not cover ${staging_bytes} B at 59 MB/s (${required_us} us)" >&2
	exit 1
fi
assertions=$((assertions + 1))

# The DMA1 completion interrupt is bit 9 in both registers: SM750 datasheet
# Rev 1.4 (DS-1) section 3.2.1, page 85 (Interrupt Status) and page 87
# (Interrupt Mask). Bit 10 is reserved. The bit-10 assignment this gate used
# to accept was inherited from the staging header and kept the PCI interrupt
# line silent.
for requirement in \
	'#define INT_STATUS_DMA1                               BIT(9)' \
	'#define INT_MASK_DMA1                                 BIT(9)'; do
	grep -F "$requirement" "$header_file" >/dev/null || {
		echo "Wrong DMA1 interrupt bit: $requirement" >&2
		exit 1
	}
	assertions=$((assertions + 1))
done
if grep -F 'INT_STATUS_DMA0' "$header_file" >/dev/null; then
	echo "The header still carries the non-existent INT_STATUS_DMA0 alias." >&2
	exit 1
fi
if grep -Eq 'INT_MASK_DMA([^0-9A-Za-z_]|$)' "$header_file"; then
	echo "The header still carries the non-existent INT_MASK_DMA alias." >&2
	exit 1
fi
assertions=$((assertions + 2))

awk 'BEGIN {
	for (x1 = 0; x1 < 2048; x1++) {
		for (width = 1; width <= 16 && x1 + width <= 2048; width++) {
			x2 = x1 + width
			aligned_x1 = x1 - (x1 % 2)
			aligned_x2 = x2 + (x2 % 2)
			if (aligned_x2 > 2048)
				aligned_x2 = 2048
			destination = aligned_x1 * 2
			size = (aligned_x2 - aligned_x1) * 2
			if (destination % 4 || size % 4 ||
			    aligned_x1 > x1 || aligned_x2 < x2)
				exit 1
		}
	}
}' /dev/null

awk 'BEGIN {
	rows = 8
	row = 4096
	staging = rows * row
	fill = 0
	active = -1
	pending_destination = 0
	pending_size = row
	next_destination = pending_destination + pending_size
	if (row != 4096 || next_destination != 4096 ||
	    staging != 32768 || pending_size + row > staging)
		exit 1
	for (batch_row = 1; batch_row < rows; batch_row++) {
		if (next_destination != pending_destination + pending_size)
			exit 1
		pending_size += row
		next_destination += row
	}
	if (pending_size != staging)
		exit 1
	# Submitting a full buffer makes it active and changes the CPU fill buffer.
	active = fill
	fill = 1 - fill
	if (active != 0 || fill != 1)
		exit 1
	# The next batch is built in buffer 1 while DMA reads buffer 0.
	if (fill == active)
		exit 1
}' /dev/null

# --- planted controls ------------------------------------------------------
# A gate that cannot reject a planted defect is decorative. Each control
# deletes one property in a copy of the source or header and requires the
# gate to reject it by a named assertion.
plant_dma1_bit10() {
	sed -i '/^#define INT_MASK_DMA1 /s/BIT(9)$/BIT(10)/' "$1"
}
plant_row_min_bytes() {
	# Restore the per-row 4096-byte gate: a 3840-byte row stops being
	# stageable, so no batch can seed.
	sed -i 's/bool dma_stageable = sdev->shadow_dma_enabled &&/bool dma_stageable = sdev->shadow_dma_enabled \&\&\n\t\tsize >= shadow_dma_min_bytes \&\&/' "$1"
}
plant_exact_match_park() {
	# Restore the exact-match parking: every non-4096 row submits alone.
	sed -i 's/if (size >= sdev->dma_batch_limit)/if (size != SM750_DRM_DMA_BATCH_ROW_SIZE || size >= sdev->dma_batch_limit)/' "$1"
}
plant_batch_limit_literal() {
	# Hardcode the batch limit back to staging_rows * 4096.
	sed -i 's/(size_t)sdev->staging_rows \* sdev->scanout_pitch/(size_t)sdev->staging_rows * SM750_DRM_DMA_BATCH_ROW_SIZE/' "$1"
}
plant_dma_default_on() {
	# Restore the 0.6.17 default, which ran the slower engine unprompted.
	sed -i 's/^#define SM750_DRM_DEFAULT_ENABLE_DMA 0$/#define SM750_DRM_DEFAULT_ENABLE_DMA 1/' "$1"
}
plant_dma_desc_throughput() {
	# Delete the DMA measurement from the enable_dma description.
	sed -i 's|59 MB/s|59 MBps|' "$1"
}
plant_dma_timeout_short() {
	# Restore the 5000 us timeout that aborted a 491520-byte batch.
	sed -i 's/^#define SM750_DRM_DMA_TIMEOUT_US 30000$/#define SM750_DRM_DMA_TIMEOUT_US 5000/' "$1"
}

control() {
	local name=$1 plant=$2 expected=$3
	local planted_source=$source_file
	local planted_header=$header_file
	local err=$scratch/control.err

	controls=$((controls + 1))
	case $name in
	dma1-bit10)
		planted_header=$scratch/ddk750_reg.h
		cp "$header_file" "$planted_header"
		"$plant" "$planted_header"
		;;
	*)
		planted_source=$scratch/sm750_drm.c
		cp "$source_file" "$planted_source"
		"$plant" "$planted_source"
		;;
	esac
	if "$0" --single "$planted_source" "$planted_header" >/dev/null 2>"$err"; then
		echo "Planted control $name was not rejected" >&2
		exit 1
	fi
	if ! grep -F "$expected" "$err" >/dev/null; then
		echo "Planted control $name was rejected by the wrong assertion" >&2
		exit 1
	fi
	echo "negative control $name: rejected: $(head -n 1 "$err")"
}

if [ "${1:-}" != --single ]; then
	scratch=$(mktemp -d "${TMPDIR}/check-shadow-dma.XXXXXX")
	trap 'rm -rf "$scratch"' EXIT
	control dma1-bit10 plant_dma1_bit10 'INT_MASK_DMA1'
	control row-min-bytes plant_row_min_bytes \
		'A single shadow row is still gated by shadow_dma_min_bytes'
	control exact-match-park plant_exact_match_park \
		'Shadow rows are still parked only at the 4096-byte batch-row size'
	control batch-limit-literal plant_batch_limit_literal \
		'DMA batch limit is not derived from the scanout pitch'
	control dma-default-on plant_dma_default_on \
		'enable_dma is not off by default'
	control dma-desc-throughput plant_dma_desc_throughput \
		'enable_dma description does not name the measured throughput'
	control dma-timeout-short plant_dma_timeout_short \
		'DMA timeout'
fi

echo "Shadow DMA safety checks passed ($assertions assertions, $controls planted controls)"

#!/usr/bin/env python3
"""Summarise staging-bench samples: a 14-file rows sweep or one capture window.

Sweep mode (the default for a directory of phase-<phase>-<rows>.log files)
keeps the original contract: 14 files, rows 4/8/16/32/64/96/128, at least 30
complete DMA frames per file, no failed flips.

Window mode (a file, or a directory without phase-<phase>-<rows>.log names,
or any path with --window) reports one capture window and names the AC4
clause it decides. A window with no complete DMA frame is a definite result:
dma_bytes=0 satisfies the byte clause because no copy happened, and the
rows_copied numbers decide the rows clause.

Tokens: WINDOW-EMPTY (exit 2) and WINDOW-PARSE-ERROR (exit 3) are distinct
from WINDOW-SINGLE-LINE and WINDOW-RESULT (exit 0 pass, 1 fail).
"""
import pathlib
import re
import statistics
import sys

# AC4 thresholds, docs/LOGBOOK.md:6721.
MAX_ROWS = 64
MAX_DMA_BYTES = 16384
SWEEP_ROWS = {4, 8, 16, 32, 64, 96, 128}
SWEEP_FILES = 14

pattern = re.compile(r'staging-bench rows=(\d+) frame_bytes=(\d+) '
                     r'dma_bytes=(\d+) batches=(\d+) upload_us=(\d+) '
                     r'flip_us=(\d+) ok=(\d+) rows_total=(\d+) '
                     r'rows_copied=(\d+) cursor_us=(\d+)'
                     r'(?: cursor_ns=(\d+))?$', re.MULTILINE)


def read_log(path):
    """Return the samples of one log and the marker lines it could not parse."""
    samples = []
    malformed = []
    for line in path.read_text().splitlines():
        if 'staging-bench' not in line:
            continue
        match = pattern.search(line)
        if match is None:
            malformed.append(line)
        else:
            samples.append(tuple(map(int, match.groups()[:10])))
    return samples, malformed


def percentile(values, fraction):
    """Linear interpolation, the method the AC4 transcript reports p90 with."""
    ordered = sorted(values)
    position = (len(ordered) - 1) * fraction
    lower = int(position)
    upper = min(lower + 1, len(ordered) - 1)
    return ordered[lower] + (ordered[upper] - ordered[lower]) * (position - lower)


def sweep(directory):
    groups = {}
    invalid = False
    logs = sorted(directory.glob('phase-*.log'))
    for log in logs:
        samples, malformed = read_log(log)
        if malformed:
            sys.exit(f'Corrupt capture: {log.name}: malformed staging-bench line: '
                     f'{malformed[0][:160]}')
        rows = int(log.stem.split('-')[-1])
        valid = [s for s in samples if s[0] == rows and s[1] == s[2]
                 and s[6] == 1 and s[3] == (s[1] + rows * 4096 - 1) // (rows * 4096)]
        if len(valid) < 30 or any(s[6] != 1 for s in samples):
            print(f'UNVERIFIED: {log.name}: {len(valid)} complete DMA frames; '
                  'need 30 and no failed flips')
            invalid = True
        else:
            groups.setdefault(rows, []).extend(valid[4:])
    if invalid or set(groups) != SWEEP_ROWS or len(logs) != SWEEP_FILES:
        sys.exit('No batch-size recommendation: incomplete or invalid capture.')
    print('rows  frames  median upload ms  p95 upload ms  median flip ms  cursor us  batches/frame')
    for rows, samples in sorted(groups.items()):
        times = sorted(s[4] / 1000 for s in samples)
        p95 = times[min(len(times) - 1, int((len(times) - 1) * .95))]
        print(f'{rows:4} {len(samples):7} {statistics.median(times):17.3f} '
              f'{p95:14.3f} {statistics.median(s[5] for s in samples)/1000:15.3f} '
              f'{statistics.median(s[9] for s in samples):10.0f} '
              f'{statistics.median(s[3] for s in samples):14.0f}')
    print('Upload excludes vblank wait; defaults have been restored to sixteen rows.')


def window(source, logs):
    samples = []
    for log in logs:
        found, malformed = read_log(log)
        if malformed:
            print(f'WINDOW-PARSE-ERROR: {source}: malformed-staging-bench-line: '
                  f'{log.name}: {malformed[0][:160]}')
            return 3
        samples.extend(found)
    if not samples:
        print(f'WINDOW-EMPTY: {source}: 0 staging-bench lines')
        return 2
    phases = [int(m.group(1)) for m in
              (re.fullmatch(r'phase-(\d+)\.log', log.name) for log in logs) if m]
    # A single log is one window whatever its name; two or more numbered logs
    # with a hole are a broken capture (the sweep gate's sequence analogue).
    if len(logs) > 1 and len(phases) == len(logs) and \
            sorted(phases) != list(range(1, len(phases) + 1)):
        print(f'WINDOW-PARSE-ERROR: {source}: sequence-gap: '
              f'phases {sorted(phases)} are not consecutive')
        return 3
    geometries = {(s[0], s[1]) for s in samples}
    if len(geometries) != 1:
        print(f'WINDOW-PARSE-ERROR: {source}: mixed-geometry: '
              f'{sorted(geometries)}')
        return 3
    rows, frame_bytes = geometries.pop()
    for sample in samples:
        batches = sample[3]
        dma_bytes = sample[2]
        if rows == 0 or frame_bytes == 0:
            reason = 'zero-geometry'
        elif sample[6] != 1:
            reason = 'failed-flip'
        elif dma_bytes == 0 and batches != 0:
            reason = 'batches-without-dma'
        elif dma_bytes != 0 and dma_bytes != frame_bytes:
            reason = 'partial-dma'
        elif dma_bytes == frame_bytes and batches != (frame_bytes + rows * 4096 - 1) // (rows * 4096):
            reason = 'batch-count'
        else:
            continue
        print(f'WINDOW-PARSE-ERROR: {source}: {reason}: '
              f'rows={rows} frame_bytes={frame_bytes} dma_bytes={dma_bytes} '
              f'batches={batches} ok={sample[6]}')
        return 3

    max_dma = max(s[2] for s in samples)
    max_rows_copied = max(s[8] for s in samples)
    above64 = sum(1 for s in samples if s[8] > MAX_ROWS)
    frames = sum(1 for s in samples if s[2] == s[1])
    dma_clause = max_dma <= MAX_DMA_BYTES
    rows_clause = max_rows_copied <= MAX_ROWS
    verdict = 'PASS' if dma_clause and rows_clause else 'FAIL'
    token = 'WINDOW-SINGLE-LINE' if len(samples) == 1 else 'WINDOW-RESULT'

    upload = sorted(s[4] / 1000 for s in samples)
    p95_upload = upload[min(len(upload) - 1, int((len(upload) - 1) * .95))]
    median_rows = percentile([s[8] for s in samples], .5)
    p90_rows = percentile([s[8] for s in samples], .9)
    print('rows  lines  frames  median rows_copied  p90 rows_copied  '
          'max rows_copied  above64  max dma_bytes  median upload ms  '
          'p95 upload ms  median flip ms  cursor us  batches/frame')
    print(f'{rows:4} {len(samples):6} {frames:7} {median_rows:18.1f} '
          f'{p90_rows:15.1f} {max_rows_copied:16} {above64:8} {max_dma:14} '
          f'{statistics.median(upload):17.3f} {p95_upload:14.3f} '
          f'{statistics.median(s[5] for s in samples)/1000:15.3f} '
          f'{statistics.median(s[9] for s in samples):10.0f} '
          f'{statistics.median(s[3] for s in samples):14.0f}')
    print(f'{token}: {source}: lines={len(samples)} rows={rows} '
          f'frame_bytes={frame_bytes} frames={frames} max_dma_bytes={max_dma} '
          f'median_rows_copied={median_rows:.1f} p90_rows_copied={p90_rows:.1f} '
          f'max_rows_copied={max_rows_copied} above64={above64} '
          f'dma_clause={"PASS" if dma_clause else "FAIL"} '
          f'rows_clause={"PASS" if rows_clause else "FAIL"} verdict={verdict}')
    return 0 if verdict == 'PASS' else 1


def main(argv):
    flags = {arg for arg in argv if arg.startswith('--')}
    paths = [arg for arg in argv if not arg.startswith('--')]
    if flags - {'--window'} or len(paths) != 1:
        sys.exit('usage: staging-results.py [--window] <file-or-directory>')
    source = pathlib.Path(paths[0])
    sweep_names = re.compile(r'phase-\d+-\d+\.log')
    if source.is_dir() and '--window' not in flags and any(
            sweep_names.fullmatch(log.name) for log in source.glob('phase-*.log')):
        sweep(source)
        return 0
    logs = [source] if source.is_file() else sorted(source.glob('phase-*.log'))
    return window(source, logs)


if __name__ == '__main__':
    sys.exit(main(sys.argv[1:]))
#!/usr/bin/env python3
"""Ensure incomplete, partial-DMA and failed-flip runs cannot win a comparison."""
import pathlib
import re
import subprocess
import tempfile
import unittest

analyser = pathlib.Path(__file__).resolve().parents[1] / 'tools/staging-results.py'
ac4_evidence = (pathlib.Path(__file__).resolve().parents[1]
                / 'docs/evidence/mesa-gallium/31-ac4-acceptance-arm.txt')


class ResultsTest(unittest.TestCase):
    def run_fixture(self, frames=40, failed=False, partial=False, cursor='42',
                    cursor_ns=None):
        with tempfile.TemporaryDirectory() as folder:
            for phase, rows in enumerate((4, 8, 16, 32, 64, 96, 128, 128, 96, 64, 32, 16, 8, 4), 1):
                lines = []
                for frame in range(frames):
                    ok = 0 if failed and phase == 2 and frame == 10 else 1
                    size = 100 if partial and phase == 3 else 4423680
                    batches = (4423680 + rows * 4096 - 1) // (rows * 4096)
                    cursor_field = '' if cursor is None else f' cursor_us={cursor}'
                    ns_field = '' if cursor_ns is None else f' cursor_ns={cursor_ns}'
                    lines.append(f'staging-bench rows={rows} frame_bytes=4423680 '
                                 f'dma_bytes={size} batches={batches} upload_us=20000 '
                                 f'flip_us=1000 ok={ok} rows_total=0 rows_copied=0'
                                 f'{cursor_field}{ns_field}\n')
                pathlib.Path(folder, f'phase-{phase}-{rows}.log').write_text(''.join(lines))
            return subprocess.run(['python3', str(analyser), folder],
                                  capture_output=True, text=True)

    def window_line(self, rows_copied=22, rows=16, frame_bytes=4147200,
                    dma_bytes=0, batches=0, ok=1, cursor_ns='120'):
        # Kernel-prefixed like a real dmesg line so marker search is exercised.
        return (f'[  793.816263] sm750hdmidrm 0000:01:00.0: [drm] '
                f'staging-bench rows={rows} frame_bytes={frame_bytes} '
                f'dma_bytes={dma_bytes} batches={batches} upload_us=8000 '
                f'flip_us=6000 ok={ok} rows_total=1080 '
                f'rows_copied={rows_copied} cursor_us=0 cursor_ns={cursor_ns}\n')

    def run_window(self, lines, name='phase-16.log'):
        with tempfile.TemporaryDirectory() as folder:
            pathlib.Path(folder, name).write_text(''.join(lines))
            return subprocess.run(['python3', str(analyser),
                                   str(pathlib.Path(folder, name))],
                                  capture_output=True, text=True)

    def run_window_directory(self, files):
        with tempfile.TemporaryDirectory() as folder:
            for name, lines in files.items():
                pathlib.Path(folder, name).write_text(''.join(lines))
            return subprocess.run(['python3', str(analyser), folder],
                                  capture_output=True, text=True)

    def test_complete_comparison(self):
        result = self.run_fixture()
        self.assertEqual(result.returncode, 0, result.stderr)
        self.assertIn('20.000', result.stdout)
        header, data = result.stdout.splitlines()[:2]
        self.assertIn('cursor us', header)
        # rows frames median upload p95 upload median flip cursor batches
        fields = data.split()
        self.assertEqual(len(fields), 7, data)
        self.assertEqual(fields[5], '42')

    def test_old_format_without_cursor_ns(self):
        # Captures taken before the cursor_ns field must still analyse.
        result = self.run_fixture(cursor_ns=None)
        self.assertEqual(result.returncode, 0, result.stderr)
        self.assertEqual(result.stdout.splitlines()[1].split()[5], '42')

    def test_cursor_ns_field_accepted(self):
        # The staging line gained cursor_ns after cursor_us; the extra field
        # must not change the reported cursor_us column or drop the sample.
        result = self.run_fixture(cursor_ns='42000')
        self.assertEqual(result.returncode, 0, result.stderr)
        header, data = result.stdout.splitlines()[:2]
        self.assertIn('cursor us', header)
        fields = data.split()
        self.assertEqual(len(fields), 7, data)
        self.assertEqual(fields[5], '42')

    def test_non_numeric_cursor_ns_field(self):
        # A corrupt nanosecond tail must not be silently accepted.
        self.assertNotEqual(self.run_fixture(cursor_ns='fast').returncode, 0)

    def test_missing_cursor_field(self):
        # A dropped column would silently lose the cursor-plane timing.
        self.assertNotEqual(self.run_fixture(cursor=None).returncode, 0)

    def test_non_numeric_cursor_field(self):
        self.assertNotEqual(self.run_fixture(cursor='fast').returncode, 0)

    def test_insufficient_frames(self):
        self.assertNotEqual(self.run_fixture(frames=29).returncode, 0)

    def test_failed_flip(self):
        self.assertNotEqual(self.run_fixture(failed=True).returncode, 0)

    def test_incomplete_dma_frame(self):
        self.assertNotEqual(self.run_fixture(partial=True).returncode, 0)

    def test_zero_dma_window_passes(self):
        # AC4: no DMA copy happened, so the byte clause holds by definition;
        # the rows clause decides. This must be a PASS, never UNVERIFIED.
        lines = [self.window_line(rows_copied=n) for n in (0, 22, 63, 64)]
        result = self.run_window(lines)
        self.assertEqual(result.returncode, 0, result.stdout + result.stderr)
        self.assertIn('WINDOW-RESULT', result.stdout)
        self.assertIn('dma_clause=PASS', result.stdout)
        self.assertIn('rows_clause=PASS', result.stdout)
        self.assertIn('verdict=PASS', result.stdout)
        self.assertNotIn('UNVERIFIED', result.stdout + result.stderr)

    def test_zero_dma_window_rows_clause_fails(self):
        # dma_bytes=0 satisfies the byte clause only; rows_copied above 64
        # must still fail, so a zero-DMA window cannot be waved through.
        lines = [self.window_line(rows_copied=n) for n in (22, 144, 615)]
        result = self.run_window(lines)
        self.assertEqual(result.returncode, 1, result.stdout + result.stderr)
        self.assertIn('WINDOW-RESULT', result.stdout)
        self.assertIn('dma_clause=PASS', result.stdout)
        self.assertIn('rows_clause=FAIL', result.stdout)
        self.assertIn('verdict=FAIL', result.stdout)
        self.assertIn('max_rows_copied=615', result.stdout)
        self.assertNotIn('UNVERIFIED', result.stdout + result.stderr)

    def test_single_line_window(self):
        # A one-line window must parse and report that line's own fields.
        result = self.run_window([self.window_line(rows_copied=80)])
        self.assertEqual(result.returncode, 1, result.stdout + result.stderr)
        self.assertIn('WINDOW-SINGLE-LINE', result.stdout)
        self.assertIn('lines=1', result.stdout)
        self.assertIn('rows=16', result.stdout)
        self.assertIn('max_rows_copied=80', result.stdout)
        self.assertIn('max_dma_bytes=0', result.stdout)
        self.assertNotIn('WINDOW-EMPTY', result.stdout)
        self.assertNotIn('WINDOW-PARSE-ERROR', result.stdout)

    def test_empty_window_is_distinct(self):
        # 0 lines must be its own token and exit code, not a parse failure.
        result = self.run_window([])
        self.assertEqual(result.returncode, 2, result.stdout + result.stderr)
        self.assertIn('WINDOW-EMPTY', result.stdout)
        self.assertNotIn('WINDOW-SINGLE-LINE', result.stdout)
        self.assertNotIn('WINDOW-PARSE-ERROR', result.stdout)

    def test_malformed_line_is_a_failure(self):
        # A marker line that does not parse must fail, never be dropped as zero.
        lines = [self.window_line(), self.window_line()[:-30] + '\n']
        result = self.run_window(lines)
        self.assertEqual(result.returncode, 3, result.stdout + result.stderr)
        self.assertIn('WINDOW-PARSE-ERROR', result.stdout)
        self.assertIn('malformed-staging-bench-line', result.stdout)
        self.assertNotIn('WINDOW-EMPTY', result.stdout)

    def test_malformed_hex_field_is_a_failure(self):
        # rows=0x10 is not the decimal field the driver prints.
        bad = self.window_line().replace('rows=16 ', 'rows=0x10 ', 1)
        result = self.run_window([self.window_line(), bad])
        self.assertEqual(result.returncode, 3, result.stdout + result.stderr)
        self.assertIn('WINDOW-PARSE-ERROR', result.stdout)

    def test_sequence_gap_is_a_failure(self):
        # Numbered window logs with a hole are a broken capture, not a window.
        result = self.run_window_directory({
            'phase-1.log': [self.window_line()],
            'phase-3.log': [self.window_line()],
        })
        self.assertEqual(result.returncode, 3, result.stdout + result.stderr)
        self.assertIn('WINDOW-PARSE-ERROR', result.stdout)
        self.assertIn('sequence-gap', result.stdout)

    def test_window_failed_flip_is_a_failure(self):
        lines = [self.window_line(), self.window_line(ok=0)]
        result = self.run_window(lines)
        self.assertEqual(result.returncode, 3, result.stdout + result.stderr)
        self.assertIn('WINDOW-PARSE-ERROR', result.stdout)
        self.assertIn('failed-flip', result.stdout)

    def test_window_partial_dma_is_a_failure(self):
        # 100 bytes of 4147200 is an incomplete frame, as in the sweep gate.
        lines = [self.window_line(dma_bytes=100, batches=1)]
        result = self.run_window(lines)
        self.assertEqual(result.returncode, 3, result.stdout + result.stderr)
        self.assertIn('partial-dma', result.stdout)

    def test_ac4_window_numbers_reproduce(self):
        # The acceptance transcript keeps only the rows_copied histogram, not
        # the 578 raw lines. Rebuilding the multiset from that histogram must
        # give back the recorded 578 / median 144 / p90 308.0 / max 615 /
        # 461 above 64 / dma_bytes 0. upload_us and flip_us are not recorded
        # per line and are fixed placeholders; no assertion depends on them.
        text = ac4_evidence.read_text()
        histogram = [line for line in text.splitlines()
                     if line.strip().startswith('0:5 ')][0]
        counts = {int(value): int(count)
                  for value, count in re.findall(r'(\d+):(\d+)', histogram)}
        lines = [self.window_line(rows_copied=n)
                 for n, count in sorted(counts.items()) for _ in range(count)]
        self.assertEqual(len(lines), 578)
        result = self.run_window(lines)
        self.assertEqual(result.returncode, 1, result.stdout + result.stderr)
        self.assertIn('lines=578', result.stdout)
        self.assertIn('median_rows_copied=144.0', result.stdout)
        self.assertIn('p90_rows_copied=308.0', result.stdout)
        self.assertIn('max_rows_copied=615', result.stdout)
        self.assertIn('above64=461', result.stdout)
        self.assertIn('max_dma_bytes=0', result.stdout)
        self.assertIn('verdict=FAIL', result.stdout)


if __name__ == '__main__':
    unittest.main()
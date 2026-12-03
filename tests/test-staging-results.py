#!/usr/bin/env python3
"""Ensure incomplete, partial-DMA and failed-flip runs cannot win a comparison."""
import pathlib
import subprocess
import tempfile
import unittest

analyser = pathlib.Path(__file__).resolve().parents[1] / 'tools/staging-results.py'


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


if __name__ == '__main__':
    unittest.main()

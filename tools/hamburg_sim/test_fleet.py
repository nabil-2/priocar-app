"""Offline regression checks for the Hamburg fleet simulator."""

import argparse
import csv
import tempfile
import unittest
from pathlib import Path

from tools.hamburg_sim import fleet


FIELDS = "stream phase onset received base corrected target begin end baseBegin baseEnd".split()


class FleetTests(unittest.TestCase):
    def write(self, folder, rows):
        path = folder / "predictions.csv"
        with path.open("w", newline="") as f:
            out = csv.writer(f)
            out.writerow(FIELDS)
            out.writerows(rows)
        return path

    def test_receipt_and_phases_must_match(self):
        with tempfile.TemporaryDirectory() as tmp:
            path = self.write(
                Path(tmp),
                [
                    # Forecast superseded at receipt, despite known future truth.
                    [35, 1, 0, 40, 40, 40, 40, 44, 60, 44, 60],
                    [35, 3, 40, 42, 65, 65, 65, "", "", "", ""],
                    # A missing transition must never jump to the next green.
                    [35, 1, 80, 81, 120, 120, 120, 124, 140, 124, 140],
                    [35, 3, 121, 122, 145, 145, 145, "", "", "", ""],
                    # Corrected timing was known before actual onset.
                    [35, 1, 150, 152, 190, 191, 192, 195, 210, 194, 210],
                    [35, 3, 192, 193, 212, 212, 214, "", "", "", ""],
                ],
            )
            [(stream, pairs)] = fleet.phases(path, 64)
            self.assertEqual(stream, 35)
            [pair] = pairs
            self.assertEqual(pair[0], 150_000_000)
            self.assertEqual(pair[1:5], (42.0, 22.0, 2.0, 43.0))
            self.assertEqual(pair[-1], [40.0, 44.0, 60.0, 41.0, 45.0, 60.0])

    def test_same_queue_as_dart(self):
        # Shared examples from test/queue_delay_test.dart.
        p = fleet.Prior(1.2, 0.20, 0.215)
        self.assertEqual(fleet.extra([], p, 100, 10), 0)
        self.assertAlmostEqual(fleet.extra([(0, 40, -999)], p, 100, 10), (4 + 9.2 - 2.15) / 4)
        self.assertEqual(fleet.extra([(0, 40, -999)], p, 25, 10), 0)
        self.assertAlmostEqual(fleet.extra([(0, 19, 7)], p, 18), 5.3)
        self.assertAlmostEqual(fleet.extra([(0, 19, 40)], p, 18), 5.8)
        self.assertEqual(fleet.extra([(0, 75, 40)], p, 80), 16)
        self.assertEqual(fleet.extra([], p, 1), 0)
        self.assertEqual(fleet.extra([], p, 81), 0)
        self.assertIsNone(fleet.fit([]))

    def test_prior_only_applies_after_history_when_moving(self):
        p = fleet.Prior(1.0, 0.2, 0.22)
        case = fleet.Case(
            35, 0, 1766401200000000, 40, 9, 40, 9, 130, 10, 5, 40, 9, 10, 15, 10, 95, 10, 1, 0
        )
        later = case._replace(onset=case.onset + 90_000_000)
        scores = fleet.evaluate([case, later], p)
        self.assertEqual(scores["stoppedFirst"]["n"], 1)
        self.assertEqual(scores["moving"]["n"], 2)
        self.assertEqual(scores["moving1"]["n"], 1)
        self.assertEqual(scores["moving1"]["adjusted"]["mae"], 2.3)
        self.assertEqual(scores["moving"]["adjusted"]["mae"], 3.65)

    def test_kernel_is_paired_reproducible_and_censors(self):
        with tempfile.TemporaryDirectory() as tmp:
            folder = Path(tmp)
            rows = []
            for i in range(10):
                t = 1766401200 + i * 90
                green = t + 56
                rows.extend(
                    [
                        [
                            35,
                            1,
                            t,
                            t + 2,
                            green,
                            green,
                            green,
                            green + 4,
                            green + 24,
                            green + 4,
                            green + 24,
                        ],
                        [35, 3, green, green + 1, t + 87, t + 87, t + 87, "", "", "", ""],
                    ]
                )
            self.write(folder, rows)
            params = argparse.Namespace(
                input=folder,
                binary=None,
                workers=1,
                seed=20261223,
                cycles=10,
                replicas=4,
                catalog=fleet.ROOT / "assets/drive/hamburg.json",
                prior=(1.48, 0.216, 0.388),
                records=folder / "records",
            )
            result = fleet.run(params, folder)
            first = params.records.read_bytes()
            params.binary = folder / "fleet"
            params.workers = 2
            self.assertEqual(result, fleet.run(params, folder))
            self.assertEqual(first, params.records.read_bytes())
            self.assertEqual(result["pairs"], 10)
            self.assertEqual(len(first.splitlines()), 40)
            self.assertEqual(result["policies"]["baseline"], result["policies"]["corrected"])
            self.assertEqual(result["policies"]["noAdvice"]["reacted"], 0)
            self.assertGreater(result["policies"]["corrected"]["reacted"], 0)
            self.assertGreater(result["simulatedSamples"], 0)
            for stats in result["policies"].values():
                self.assertLessEqual(stats["crossed"], result["syntheticCars"])
                self.assertLessEqual(stats["observedRestarts"], stats["stopped"])

            # The physical world still moves when a phase cannot be predicted.
            # Unavailable errors must remain null in the winter data export.
            for row in rows:
                for index in (4, 5, 7, 8, 9, 10):
                    row[index] = ""
            self.write(folder, rows)
            unpredicted = fleet.run(params, folder)
            self.assertEqual(
                unpredicted["policies"]["noAdvice"], unpredicted["policies"]["corrected"]
            )
            for line in params.records.read_text().splitlines():
                columns = line.split()
                r = fleet.Case(*map(int, columns[:3]), *map(float, columns[19:]))
                self.assertEqual(r.stop_error, fleet.MISSING)
                self.assertEqual(r.moving_error, fleet.MISSING)


if __name__ == "__main__":
    unittest.main()

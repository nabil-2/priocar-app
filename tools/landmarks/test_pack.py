"""No device or downloads required: check the shipped binary against the viewer."""

import json
import math
from pathlib import Path
import struct
import unittest

ROOT = Path(__file__).resolve().parents[2]
PACK = ROOT / "android/app/src/libre/assets/landmarks"


class ShippedCity(unittest.TestCase):
    def test_batch_and_catalog_integrity(self):
        blob = (PACK / "hamburg.pc3").read_bytes()
        tour = json.loads((ROOT / "assets/hamburg.json").read_text())
        magic, count, size = struct.unpack_from("<8sII", blob)
        self.assertEqual(magic, b"PRIOHH01")
        self.assertEqual(size, len(blob))
        self.assertEqual(count, 94)
        self.assertEqual(len({place["name"] for place in tour}), count)
        remaining = tour.copy()
        lit = 0
        beacon = False
        expected = 16 + 48 * count
        for i in range(count):
            values = struct.unpack_from("<ddffffIIII", blob, 16 + i * 48)
            lon, lat, sx, sy, height, bottom, vertices, coarse, total, start = values
            self.assertEqual(start, expected)
            self.assertTrue(0 < vertices <= 65535)
            self.assertTrue(0 < coarse <= total)
            self.assertEqual(total % 3 + coarse % 3, 0)
            expected += 10 * vertices + 2 * total
            indices = struct.unpack_from(f"<{total}H", blob, start + 10 * vertices)
            self.assertLess(max(indices), vertices)
            points = list(struct.iter_unpack("<hhhBBBB", blob[start : start + 10 * vertices]))
            xs, ys, zs = (list(axis) for axis in list(zip(*points))[:3])
            self.assertTrue(-3 < bottom < 10)
            for coords, extent in ((xs, sx), (ys, sy), (zs, height)):
                self.assertAlmostEqual(max(map(abs, coords)) / 100, extent, delta=0.01)
            lit += int(any(v[6] == 1 for v in points))
            beacon |= any(v[6] == 2 for v in points)
            cx = lon + (max(xs) + min(xs)) / (200 * 111319.49 * math.cos(math.radians(lat)))
            cy = lat + (max(ys) + min(ys)) / (200 * 111319.49)
            self.assertTrue(9.7 < cx < 10.3 and 53.4 < cy < 53.7)
            place = min(remaining, key=lambda x: math.hypot(x["lat"] - cy, x["lon"] - cx))
            self.assertAlmostEqual(place["lat"], cy, delta=1e-6)
            self.assertAlmostEqual(place["lon"], cx, delta=1e-6)
            self.assertAlmostEqual(place["height"], height, delta=0.1)
            remaining.remove(place)
        self.assertEqual(expected, size)
        self.assertFalse(remaining)
        self.assertGreaterEqual(lit, 92)
        self.assertTrue(beacon)

    def test_replace_only_unique_ways_and_relations(self):
        ids = list(map(int, (PACK / "replaced.txt").read_text().splitlines()))
        self.assertEqual(ids, sorted(set(ids)))
        self.assertIn(249813422, ids)
        self.assertTrue(all(i > 0 and i % 10 in (2, 3) for i in ids))
        self.assertGreater(max(ids), 2**32)

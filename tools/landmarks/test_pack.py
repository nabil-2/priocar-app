"""No device or downloads required: check the shipped binary against the viewer."""

import json
import math
from pathlib import Path
import struct
import unittest

if __package__:
    from .label_clearance import clearance
else:
    from label_clearance import clearance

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

    def test_label_clearance_matches_mesh_heights(self):
        encoded = (PACK / "clearance.json").read_text()
        self.assertEqual(encoded, clearance((PACK / "hamburg.pc3").read_bytes()))
        features = json.loads(encoded)["features"]
        groups = {f["properties"]["render_height"]: f["geometry"]["coordinates"] for f in features}
        # Test that the slender towers have anchors at their actual summits.
        for lon, lat, height in [(9.97581, 53.56313, 280), (9.9789, 53.5484, 135)]:
            self.assertTrue(
                any(math.hypot((x - lon) * 0.6, y - lat) < 0.0004 for x, y in groups[height])
            )

    def test_tile_coverage_includes_kontorhausviertel_and_every_model(self):
        blob = (PACK / "coverage.bin").read_bytes()
        count = struct.unpack_from(">H", blob)[0]
        offset = 2
        tiles = set()
        for _ in range(count):
            z, x, y, nrings = struct.unpack_from(">HHHH", blob, offset)
            self.assertIn(z, (13, 14))
            self.assertGreater(nrings, 0)
            self.assertNotIn((z, x, y), tiles)
            tiles.add((z, x, y))
            offset += 8
            for _ in range(nrings):
                size = struct.unpack_from(">H", blob, offset)[0]
                self.assertGreaterEqual(size, 3)
                offset += 2 + size * 4
        self.assertEqual(offset, len(blob))
        self.assertIn((14, 8647, 5295), tiles)
        for place in json.loads((ROOT / "assets/hamburg.json").read_text()):
            for z in (13, 14):
                x = int((place["lon"] + 180) * 2**z / 360)
                y = int(
                    (1 - math.asinh(math.tan(math.radians(place["lat"]))) / math.pi) * 2 ** (z - 1)
                )
                self.assertIn((z, x, y), tiles, place["name"])

    def test_replace_only_unique_ways_and_relations(self):
        ids = list(map(int, (PACK / "replaced.txt").read_text().splitlines()))
        self.assertEqual(ids, sorted(set(ids)))
        self.assertIn(249813422, ids)
        # Sternschanze hotel basement used to emerge as a 44 m wall.
        self.assertIn(6492917842, ids)
        self.assertTrue(all(i > 0 and i % 10 in (2, 3) for i in ids))
        self.assertGreater(max(ids), 2**32)

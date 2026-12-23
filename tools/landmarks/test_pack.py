"""Check the shipped city against the viewer without a device or downloads."""

from collections import defaultdict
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
TOUR = ROOT / "assets/hamburg.json"
SOURCES = Path(__file__).parent


class ShippedCity(unittest.TestCase):
    def test_tour_order_and_all_hamburg_quarters(self):
        stops = json.loads((SOURCES / "stops.json").read_text())
        tour = json.loads(TOUR.read_text())
        self.assertEqual(len(tour), len(stops))
        self.assertEqual([p["name"] for p in tour[:2]], ["Elbphilharmonie", "Hamburger Rathaus"])
        quarters = defaultdict(set)
        for stop, place in zip(stops, tour):
            name = stop.get("title", stop["key"])
            self.assertTrue(name and name.strip() == name)
            self.assertEqual(place["name"], name)
            for key in ("district", "quarter", "bearing"):
                self.assertEqual(place[key], stop[key], name)
            self.assertTrue(0 <= place["bearing"] < 360, name)
            quarter = place["quarter"]
            self.assertTrue(quarter and quarter.strip() == quarter, name)
            quarters[place["district"]].add(quarter)

        # Count distinct quarters, not stops. A repeated quarter in two
        # districts must not make up for a missing one elsewhere.
        self.assertEqual(
            {name: len(names) for name, names in quarters.items()},
            {
                "Altona": 14,
                "Bergedorf": 14,
                "Eimsbüttel": 9,
                "Hamburg-Mitte": 19,
                "Hamburg-Nord": 13,
                "Harburg": 17,
                "Wandsbek": 18,
            },
        )
        self.assertEqual(len(set.union(*quarters.values())), 104)
        self.assertIn("Neuwerk", quarters["Hamburg-Mitte"])

    def test_batch_and_catalog_integrity(self):
        blob = (PACK / "hamburg.pc3").read_bytes()
        tour = json.loads(TOUR.read_text())
        magic, count, size = struct.unpack_from("<8sII", blob)
        self.assertEqual(magic, b"PRIOHH01")
        self.assertEqual(size, len(blob))
        self.assertEqual(count, 520)
        self.assertEqual(len(tour), count)
        self.assertEqual(len({place["name"] for place in tour}), count)
        remaining = tour.copy()
        lit, beacons = set(), set()
        expected = 16 + 48 * count
        for i in range(count):
            values = struct.unpack_from("<ddffffIIII", blob, 16 + i * 48)
            lon, lat, sx, sy, height, bottom, vertices, coarse, total, start = values
            self.assertEqual(start, expected)
            self.assertTrue(0 < vertices <= 65535)
            self.assertTrue(0 < coarse <= total <= 2_000_000)
            self.assertEqual(total % 3 + coarse % 3, 0)
            expected += 10 * vertices + 2 * total
            indices = struct.unpack_from(f"<{total}H", blob, start + 10 * vertices)
            self.assertLess(max(indices), vertices)
            self.assertEqual(len(set(indices)), vertices)
            points = list(struct.iter_unpack("<hhhBBBB", blob[start : start + 10 * vertices]))
            xs, ys, zs, _, _, _, glow = zip(*points)
            self.assertTrue(-3 < bottom < 10)
            self.assertAlmostEqual(min(zs) / 100, bottom, delta=0.01)
            for coords, extent in ((xs, sx), (ys, sy), (zs, height)):
                self.assertAlmostEqual(max(map(abs, coords)) / 100, extent, delta=0.01)
            mx, my = (max(xs) + min(xs)) / 2, (max(ys) + min(ys)) / 2
            cx = lon + mx / (100 * 111319.49 * math.cos(math.radians(lat)))
            cy = lat + my / (100 * 111319.49)
            place = min(remaining, key=lambda x: math.hypot(x["lat"] - cy, x["lon"] - cx))
            name = place["name"]
            if place["quarter"] == "Neuwerk":
                self.assertEqual(name, "Leuchtturm Neuwerk")
                self.assertAlmostEqual(cx, 8.49585, delta=0.0001)
                self.assertAlmostEqual(cy, 53.91525, delta=0.0001)
            else:
                # The mainland now reaches from Zollenspieker to Wohldorf.
                self.assertTrue(9.7 < cx < 10.3 and 53.39 < cy < 53.72, name)
            self.assertAlmostEqual(place["lat"], cy, delta=1e-6)
            self.assertAlmostEqual(place["lon"], cx, delta=1e-6)
            self.assertAlmostEqual(place["height"], height, delta=0.1)
            # The tour frames the longest radius, including overhanging roofs.
            width = max(math.hypot(x - mx, y - my) for x, y in zip(xs, ys)) * 0.02
            self.assertAlmostEqual(place["width"], width, delta=0.1, msg=name)
            self.assertTrue(set(glow) <= {0, 1, 2}, name)
            if 1 in glow:
                lit.add(name)
            if 2 in glow:
                beacons.add(name)
            remaining.remove(place)
        self.assertEqual(expected, size)
        self.assertFalse(remaining)
        self.assertGreaterEqual(len(lit), 514)
        self.assertGreaterEqual(sum(p["name"] in lit for p in tour[:94]), 92)
        self.assertIn("Leuchtturm Neuwerk", lit)
        self.assertIn("Heinrich-Hertz-Turm", beacons)

    def test_label_clearance_matches_mesh_heights(self):
        encoded = (PACK / "clearance.json").read_text()
        self.assertEqual(encoded, clearance((PACK / "hamburg.pc3").read_bytes()))
        features = json.loads(encoded)["features"]
        groups = {f["properties"]["render_height"]: f["geometry"]["coordinates"] for f in features}
        # Test that the slender towers have anchors at their actual summits.
        for lon, lat, height in [
            (9.97581, 53.56313, 280),
            (9.9789, 53.5484, 135),
            (8.49585, 53.91525, 40),
        ]:
            self.assertTrue(
                any(math.hypot((x - lon) * 0.6, y - lat) < 0.0004 for x, y in groups[height])
            )

    def test_tile_coverage_includes_kontorhausviertel_and_every_model(self):
        blob = (PACK / "coverage.bin").read_bytes()
        count = struct.unpack_from(">H", blob)[0]
        offset = 2
        tiles = {}
        for _ in range(count):
            z, x, y, nrings = struct.unpack_from(">HHHH", blob, offset)
            self.assertIn(z, (13, 14))
            self.assertGreater(nrings, 0)
            self.assertNotIn((z, x, y), tiles)
            rings = tiles[z, x, y] = []
            offset += 8
            for _ in range(nrings):
                size = struct.unpack_from(">H", blob, offset)[0]
                self.assertGreaterEqual(size, 3)
                offset += 2
                ring = list(struct.iter_unpack(">hh", blob[offset : offset + size * 4]))
                self.assertNotEqual(
                    sum(u * ring[i - 1][1] - v * ring[i - 1][0] for i, (u, v) in enumerate(ring)), 0
                )
                rings.append(ring)
                offset += size * 4
        self.assertEqual(offset, len(blob))
        self.assertIn((14, 8647, 5295), tiles)
        for place in json.loads(TOUR.read_text()):
            for z in (13, 14):
                lat = math.radians(place["lat"])
                x = (place["lon"] + 180) * 2**z / 360
                y = (1 - math.asinh(math.tan(lat)) / math.pi) * 2 ** (z - 1)
                key = (z, int(x), int(y))
                self.assertIn(key, tiles, place["name"])
                # A neighbouring building can put a tile in the index without
                # covering this stop. Require an actual nearby mask boundary.
                cx, cy = (x - int(x)) * 4096, (y - int(y)) * 4096
                metres = 40075016.69 * math.cos(lat) / (4096 << z)
                radius = (place["width"] / 2 + 1) / metres
                self.assertTrue(
                    any(
                        math.hypot(u - cx, v - cy) <= radius for ring in tiles[key] for u, v in ring
                    ),
                    place["name"],
                )

    def test_replace_only_unique_ways_and_relations(self):
        ids = list(map(int, (PACK / "replaced.txt").read_text().splitlines()))
        self.assertEqual(ids, sorted(set(ids)))
        self.assertIn(249813422, ids)
        # Sternschanze hotel basement used to emerge as a 44 m wall.
        self.assertIn(6492917842, ids)
        self.assertIn(620409432, ids)  # Neuwerk lighthouse
        for row in json.loads((SOURCES / "catalog.json").read_text()):
            ref = row["osm"]
            if ref:
                self.assertIn(int(ref[1:]) * 10 + {"w": 2, "r": 3}[ref[0]], ids, row["name"])
        self.assertTrue(all(i > 0 and i % 10 in (2, 3) for i in ids))
        self.assertGreater(max(ids), 2**32)

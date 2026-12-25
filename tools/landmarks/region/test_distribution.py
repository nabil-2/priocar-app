"""Verify the district display and the full set of published positions."""

import json
import unittest
from collections import Counter
from pathlib import Path

import numpy as np
import shapely

from region.distribution import assign, atlas

GALLERY = Path(__file__).resolve().parents[3] / "docs" / "gallery"


class AtlasTest(unittest.TestCase):
    def setUp(self):
        self.wards = [
            {"properties": {"bezirk_name": "A", "stadtteil_name": name}}
            for name in ("Zentrum", "Neuwerk", "Hafen")
        ]
        self.shapes = [
            shapely.box(548000, 5955000, 549000, 5956000),
            shapely.box(400000, 5900000, 400100, 5900080),
            shapely.box(549000, 5955000, 550000, 5956000),
        ]
        self.points = np.array([[549023.2, 5955987.5], [548450, 5955010]])

    def test_rounding_preserves_previously_assigned_wards(self):
        result = atlas(self.wards, self.shapes, self.points, np.array([2, 0]))
        self.assertEqual([r["name"] for r in result], ["Hafen", "Neuwerk", "Zentrum"])
        self.assertEqual(result[0]["points"], [1023, 12])
        self.assertEqual(result[2]["points"], [450, 990])
        self.assertEqual((result[1]["points"], result[1]["outline"]), ([], ""))
        self.assertIn("1000,1000", result[0]["outline"])

    def test_incomplete_or_unknown_assignment_fails(self):
        for ids in ([0], [1, -1], [1, 3]):
            with self.assertRaises(ValueError):
                atlas(self.wards, self.shapes, self.points, np.array(ids))

    def test_straddling_buildings_are_counted_once_and_keep_an_inside_point(self):
        bounds = np.array([shapely.box(0, 0, 10, 10), shapely.box(10, 0, 20, 10)])
        tree = shapely.STRtree(bounds)
        # City border, shared edge, and an ordinary interior property.
        cases = np.array(
            [shapely.box(-10, 0, 1, 2), shapely.box(9, 0, 11, 1), shapely.box(12, 0, 13, 1)]
        )
        xy, ids, clipped = assign(cases, bounds, tree)
        self.assertEqual((ids.tolist(), clipped), ([0, 0, 1], 2))
        self.assertTrue(shapely.contains(bounds[ids], shapely.points(xy)).all())
        self.assertTrue(shapely.contains(cases, shapely.points(xy)).all())
        for outside in (shapely.box(-2, 0, -1, 2), shapely.box(-2, 0, 0, 2)):
            with self.assertRaisesRegex(ValueError, "No Hamburg footprint"):
                assign(np.array([outside]), bounds, tree)

    def test_site_contains_one_position_per_model_and_correct_totals(self):
        wards = json.loads((GALLERY / "stadtteile.json").read_text(encoding="utf-8"))
        self.assertEqual(len({w["name"] for w in wards}), 104)
        self.assertEqual([w["name"] for w in wards if not w["points"]], ["Neuwerk"])
        points = set()
        counts = Counter()
        for w in wards:
            self.assertEqual(bool(w["points"]), bool(w["outline"]))
            xy = w["points"]
            points.update(zip(xy[::2], xy[1::2], strict=True))
            counts[w["borough"]] += len(xy) // 2
        self.assertEqual(len(points), 250_000)
        self.assertEqual(sum(counts.values()), 250_000)
        self.assertEqual(
            counts,
            {
                "Hamburg-Mitte": 29595,
                "Hamburg-Nord": 26212,
                "Eimsbüttel": 31044,
                "Wandsbek": 70299,
                "Altona": 36752,
                "Harburg": 29398,
                "Bergedorf": 26700,
            },
        )
        self.assertEqual(
            (GALLERY / "media" / "abdeckung.svg").read_bytes(),
            (GALLERY.parent / "screens" / "hamburg-model-coverage.svg").read_bytes(),
        )

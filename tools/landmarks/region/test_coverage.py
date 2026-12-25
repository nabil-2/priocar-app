"""Coverage must measure the union, even across a buffered MVT seam."""

import struct
import unittest

import numpy as np
import shapely

from region.coverage import HIGH, LOW, SIZE, spans, validate


def rings(shape):
    return [
        shapely.get_coordinates(r).astype("i4")
        for r in shapely.get_rings(shapely.orient_polygons(shape))
    ]


def read(raw):
    validate(raw)
    first, end = struct.unpack_from(">hh", raw)
    counts = np.frombuffer(raw, offset=4, dtype=">u2", count=end - first)
    values = np.frombuffer(raw, offset=4 + 2 * len(counts), dtype=">i2").reshape(-1, 2)
    result = {}
    i = 0
    for y, count in enumerate(counts.tolist(), first):
        result[y] = values[i : i + count].tolist()
        i += count
    return result


class CoverageTest(unittest.TestCase):
    def test_adjacent_walls_and_overhangs_cover_each_cell_only_once(self):
        court = shapely.box(0, 0, 40, 35).difference(shapely.box(10, 8, 24, 21))
        adjacent = shapely.box(40, -1, 50, 20)
        overlap = shapely.box(29, 1, 48, 23)
        wing = shapely.box(16, 11, 37, 15)
        shapes = [court, adjacent, wing, overlap, court]
        raw = spans([line for s in shapes for line in rings(s)])
        rows = read(raw)
        self.assertEqual(rows[9], [[0, 10], [24, 50]])
        self.assertEqual(rows[13], [[0, 10], [16, 50]])
        self.assertEqual(rows[20], [[0, 10], [24, 48]])
        area = sum(b - a for line in rows.values() for a, b in line)
        self.assertEqual(area, shapely.union_all(shapes).area)

    def test_buffer_around_tile_matches_the_neighbour(self):
        line = rings(shapely.Polygon([(SIZE - 20, -8), (SIZE + 30, 2), (SIZE + 3, 64)]))
        a = read(spans(line))
        b = read(spans(line, 1, 0))
        self.assertEqual(a, {y: [[lo + SIZE, hi + SIZE] for lo, hi in row] for y, row in b.items()})

    def test_clipping_and_gaps(self):
        a = rings(shapely.box(LOW - 40, LOW - 1, HIGH + 500, LOW + 1))
        b = rings(shapely.box(1, HIGH - 1, 5, HIGH + 10))
        rows = read(spans(a + b))
        self.assertEqual(rows[LOW], [[LOW, HIGH]])
        self.assertEqual(rows[0], [])
        self.assertEqual(rows[HIGH - 1], [[1, 5]])
        self.assertIsNone(spans(rings(shapely.box(-5000, -5000, -4500, -4500))))

    def test_bad_rows_are_rejected(self):
        for start, end in ((4, 4), (12, 3), (LOW - 1, 2), (4, HIGH + 1)):
            with self.assertRaises(ValueError):
                validate(struct.pack(">5h", 13, 14, 1, start, end))
        with self.assertRaises(ValueError):
            validate(struct.pack(">7h", 20, 21, 2, 0, 10, 9, 20))

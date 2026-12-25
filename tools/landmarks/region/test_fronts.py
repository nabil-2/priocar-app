"""The nearby wall list follows the geometry used by the headlight pass."""

import unittest

from region.fronts import walls


def surface(x0, x1, z0, z1):
    return [(x0, 0, z0), (x1, 0, z0), (x1, 0, z1), (x0, 0, z1)]


class HeadlightTest(unittest.TestCase):
    def test_lower_edge_points_towards_street(self):
        outer = surface(5, 35, 13.2, 22)
        self.assertEqual(list(walls([outer], 13)), [(5, 0, 35, 0, 2, 52)])
        self.assertEqual(list(walls([outer[::-1]], 13)), [(35, 0, 5, 0, 2, 52)])

    def test_driveway_keeps_the_beam_and_shadow_below_a_lintel(self):
        outer = surface(5, 35, 13, 22)
        opening = surface(9, 12, 13, 16.3)
        self.assertCountEqual(
            list(walls([outer, opening], 13)),
            [(5, 0, 9, 0, 0, 52), (9, 0, 12, 0, 33, 52), (12, 0, 35, 0, 0, 52)],
        )

    def test_skip_bridge_and_split_warehouse(self):
        self.assertFalse(list(walls([surface(1, 9, 21, 24)], 13)))
        self.assertEqual(
            list(walls([surface(1, 301, 13, 17)], 13)),
            [(1, 0, 101, 0, 0, 40), (101, 0, 201, 0, 0, 40), (201, 0, 301, 0, 0, 40)],
        )

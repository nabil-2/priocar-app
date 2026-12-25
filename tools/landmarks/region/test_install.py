"""Validate every packaged block using local files, with no network or device."""

import unittest
from pathlib import Path

from region.audit import inspect

ROOT = Path(__file__).resolve().parents[3]
REGION = ROOT / "android/app/src/libre/assets/landmarks/region"


class ShippedDistricts(unittest.TestCase):
    def test_release_contains_complete_decodable_survey_and_matching_masks(self):
        totals = inspect(REGION, installed=True)
        self.assertEqual(totals["buildings"], 250_000)
        self.assertGreater(totals["triangles"], totals["overview_triangles"])
        self.assertGreater(totals["quads"], totals["lit_quads"])
        self.assertGreater(totals["lit_quads"], 0)
        self.assertGreater(totals["lights"], 0)

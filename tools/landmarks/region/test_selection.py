"""Small offline fixtures for the ranked extension and the retained tour."""

import hashlib
import json
import tempfile
import unittest
import zipfile
from collections import defaultdict
from pathlib import Path

import numpy as np
import shapely
from city import BLDG, GML, outline
from city import describe as geometry
from city_zip import RELEASES
from lxml import etree

from region.audit import verify_extension
from region.extract import (
    cached,
    extract_tile,
    remove_detached_installations,
    selection,
)
from region.rank import ASSETS, LANDMARKS, relevance, signals, tour_coverage
from region.streets import TO_GRID, Cue, describe
from region.survey_source import LocalSurvey, metadata


class SelectionTest(unittest.TestCase):
    def test_extension_preserves_sources_and_rejects_replacements(self):
        header = "zone\ttile\tordinal\tid\tfamily\tcues\trank\n"
        old = "1\t6431\t32\tretained\thomes\t8\t1\n"
        reranked = old[:-2] + "2\n"
        extra = "2\t4141\t12\tadded\t\t0\t1\n"
        with tempfile.TemporaryDirectory() as work:
            before, after = Path(work) / "old.tsv", Path(work) / "new.tsv"
            before.write_text(header + old)
            after.write_text(header + reranked + extra)
            self.assertEqual(verify_extension(before, after, 1, 2), {"retained": 1, "added": 1})
            for damaged in (
                reranked.replace("retained", "replacement"),
                reranked.replace("6431", "6432"),
                reranked.replace("homes", "shops"),
                reranked + extra,
                "",
            ):
                with self.subTest(damaged=damaged), self.assertRaises(ValueError):
                    after.write_text(header + damaged + extra)
                    verify_extension(before, after, 1, 2)

    def test_only_disconnected_accessories_are_removed_before_meshing(self):
        node = etree.Element(BLDG + "Building")

        def surface(parent, kind, ring):
            bound = etree.SubElement(parent, BLDG + "boundedBy")
            polygon = etree.SubElement(etree.SubElement(bound, BLDG + kind), GML + "Polygon")
            etree.SubElement(polygon, GML + "posList").text = ring

        surface(node, "GroundSurface", "0 0 2  4 0 2  4 3 2  0 3 2  0 0 2")
        surface(node, "RoofSurface", "0 0 8  4 0 8  4 3 9  0 3 9  0 0 8")
        # A long connected projection, an accessory above the roof and
        # a misattributed shaft. The last must not set the maximum height.
        for ring in (
            "100 1 4  100 1 8  4 1 8  4 1 4",
            "3 1 8  3 1 10  2 1 10  2 1 8",
            "1100 1 2  1100 1 20  1101 1 20  1101 1 2",
        ):
            outer = etree.SubElement(node, BLDG + "outerBuildingInstallation")
            surface(etree.SubElement(outer, BLDG + "BuildingInstallation"), "WallSurface", ring)
        surface(
            etree.SubElement(node, BLDG + "BuildingPart"),
            "WallSurface",
            "142 1 2  142 1 7  143 1 7  143 1 2",
        )
        ground = outline(node)
        self.assertEqual(remove_detached_installations(node, ground), 1)
        self.assertEqual(remove_detached_installations(node, ground), 0)
        result = geometry(Path("2/8019/8019.gml"), node, ground, detail=True)
        self.assertEqual(len(result["surfaces"]), 5)
        self.assertEqual(result["height"], 8)

    def test_selected_units_are_unique_and_outside_tour_catalogue(self):
        path = Path(__file__).with_name("selection.tsv")
        tiles = selection(path)
        self.assertEqual(len(tiles), 822)
        self.assertEqual({area for area, _ in tiles}, {1, 2, 3, 4, 5})
        rows = [r for key in tiles for r in tiles[key].values()]
        self.assertEqual(len(rows), 250_000)
        self.assertEqual(sorted(int(r["rank"]) for r in rows), list(range(1, 250_001)))
        old = {
            key
            for row in json.loads((LANDMARKS / "catalog.json").read_text())
            for key in row["gml"]
        }
        self.assertTrue(old.isdisjoint(row["id"] for row in rows))
        self.assertEqual(
            hashlib.sha256(path.read_bytes()).hexdigest(),
            "240eb57f27527aa7bec020ed6ca8ac92e4bd57cf355c65b3365006a5ea4f0530",
        )

    def test_tour_mask_covers_hand_model_and_survey(self):
        tree = tour_coverage(ASSETS / "coverage.bin")
        for lon, lat in ((9.9841032, 53.541238), (9.99204, 53.55044), (9.98951, 53.56065)):
            centre = shapely.Point(*TO_GRID.transform(lon, lat))
            self.assertTrue(len(tree.query(centre.buffer(75), predicate="intersects")))

    def test_rank_responds_to_visibility_and_public_value(self):
        def points(height=12, area=110, road=120, cue=0, family="homes"):
            return relevance(height, area, 5, 4000, road, 90, cue, family)

        self.assertGreater(points(height=60), points())
        self.assertGreater(points(area=500), points())
        self.assertGreater(points(road=10), points())
        self.assertGreater(points(cue=Cue.NOTABLE), points())
        self.assertLess(points(family="minor"), points())
        self.assertEqual(describe({"building": "office", "building:material": "glass"})[1], "glass")
        self.assertTrue(describe({"building": "hospital"})[0] & Cue.PUBLIC)
        self.assertTrue(describe({"building": "church"})[0] & Cue.NOTABLE)

    def test_footprint_match_ignores_neighbours_and_points_in_courtyards(self):
        groups = defaultdict(list)
        footprint = shapely.box(0, 0, 10, 10).difference(shapely.box(4, 4, 6, 6))
        groups["building"] = [
            (8, "brick", 12, shapely.box(0, 0, 10, 10).wkb),
            (1, "church", 22, shapely.box(9, 0, 17, 8).wkb),
        ]
        groups["poi"] = [
            (1, "", 0, shapely.Point(5, 5).wkb),
            (4, "", 0, shapely.Point(1, 2).wkb),
            (2, "", 0, shapely.Point(8, 8).wkb),
        ]
        points, families, protected = signals(np.array([footprint]), groups, {22})
        self.assertEqual(int(points[0]), 8 | 4 | 2)
        self.assertEqual(families, ["brick"])
        self.assertEqual(protected, set())
        self.assertEqual(signals(np.array([footprint]), groups, {12})[-1], {0})

    def test_interleaved_atlas_and_gml_reads_resume_after_cache_corruption(self):
        gml = b"""<CityModel xmlns:b="http://www.opengis.net/citygml/building/2.0"
             xmlns:g="http://www.opengis.net/gml"><member><b:Building g:id="one">
             <b:boundedBy><b:GroundSurface><g:Polygon><g:posList>
             0 0 2  4 0 2  4 3 2  0 3 2  0 0 2
             </g:posList></g:Polygon></b:GroundSurface></b:boundedBy>
             <b:boundedBy><b:RoofSurface><g:Polygon><g:posList>
             0 0 8  4 0 8  4 3 9  0 3 9  0 0 8
             </g:posList></g:Polygon></b:RoofSurface></b:boundedBy>
             </b:Building></member></CityModel>"""
        with tempfile.TemporaryDirectory() as directory:
            root = Path(directory)
            archive = root / f"LoD3-HH_Area2_{RELEASES[2]}.zip"
            name = "7424/images/7424 Prepare4CityGML0.jpg"
            with zipfile.ZipFile(archive, "w") as z:
                z.writestr("7424/7424.gml", gml, compress_type=zipfile.ZIP_DEFLATED)
                z.writestr(name, b"photo")
                z.writestr("7424/images/a-12.jpg", b"other")
            with LocalSurvey(root, 2) as source:
                self.assertEqual(source.tiles, [7424])
                scan = source.buildings(7424)
                row = metadata(next(scan))
                self.assertEqual(row[:6], ("one", 2, 1.5, 2, 7, 12))
                self.assertEqual(source.photo(name).getvalue(), b"photo")
                self.assertEqual(source.photo("7424/images/a-12.jpg").getvalue(), b"other")
                with self.assertRaises(ValueError):
                    source.photo("7424/images/../other.jpg")
                self.assertEqual(list(scan), [])
                file = root / "data.gz"
                expected = {0: {"id": "one"}}
                self.assertTrue(extract_tile(source, 7424, expected, file))
                self.assertFalse(extract_tile(source, 7424, expected, file))
                file.write_bytes(file.read_bytes()[:-2])
                self.assertTrue(extract_tile(source, 7424, expected, file))
                (record,) = cached(file, expected)
                self.assertEqual(record["height"], 7)
                with self.assertRaises(ValueError):
                    extract_tile(source, 7424, {0: {"id": "other"}}, file)


if __name__ == "__main__":
    unittest.main()

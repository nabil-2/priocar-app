"""Small offline regression fixtures for the landmark import and extrusion mask."""

import json
from pathlib import Path
import tempfile
from types import SimpleNamespace
import unittest

from lxml import etree
from PIL import Image, ImageDraw
from shapely.geometry import MultiPolygon, box, mapping

if __package__:
    from . import city, icons, mask, neuwerk, signature
else:
    import city
    import icons
    import mask
    import neuwerk
    import signature


HERE = Path(__file__).parent


class LandmarkTest(unittest.TestCase):
    def test_tour_has_one_stop_per_model(self):
        catalog = json.loads((HERE / "catalog.json").read_text())
        stops = json.loads((HERE / "stops.json").read_text())
        # The exporter combines the survey and three independent model registries.
        # Check keys before display aliases are applied or a dict hides duplicates.
        keys = [row["name"] for row in catalog]
        for module in (icons, signature, neuwerk):
            keys.extend(module.MODELS)
        self.assertEqual(len(keys), len(set(keys)))
        self.assertCountEqual([row["key"] for row in stops], keys)
        osm = [row["osm"] for row in catalog if row["osm"]]
        self.assertEqual(len(osm), len(set(osm)))
        for ref in osm:
            self.assertRegex(ref, r"^[wr][1-9][0-9]*$")

    def test_catalog_tiles(self):
        catalog = json.loads((HERE / "catalog.json").read_text())
        directory = json.loads((HERE / "city_tiles.json").read_text())
        self.assertTrue(all(row["gml"] for row in catalog))
        ids = [key for row in catalog for key in row["gml"]]
        self.assertEqual(len(ids), len(set(ids)))
        self.assertCountEqual([key for records in directory.values() for key in records], ids)
        ids = set(ids)
        all_tiles = city.catalog_paths(ids)
        self.assertEqual(len(all_tiles), len(directory))
        self.assertEqual({area for area, _ in all_tiles}, {1, 2, 3, 4, 5})
        first = city.catalog_paths(set(catalog[0]["gml"]))
        self.assertTrue(first and set(first).issubset(all_tiles))
        with self.assertRaises(ValueError):
            city.catalog_paths({"unknown"})

    def test_mask(self):
        main = box(10, 53, 10.001, 53.001)
        court = box(10.0002, 53.0002, 10.0008, 53.0008)
        row = box(10.001, 53, 10.002, 53.001)
        far = box(10.003, 53, 10.004, 53.001)
        models = {
            "church": SimpleNamespace(osm=["r125"]),
            "museum": SimpleNamespace(osm=[], footprint=row),
        }
        buildings = [
            ("w125", "building:part", box(10.0008, 53, 10.0012, 53.001)),
            ("r332", "building", MultiPolygon([row, far])),
            ("w333", "building", court),
            ("w334", "building", far),
            ("r125", "building", main.difference(court)),
            ("w300000000", "building", row),
        ]
        with tempfile.TemporaryDirectory() as work:
            folder = Path(work)
            data = folder / "osm.jsonl"
            with data.open("w") as out:
                for key, tag, geometry in buildings:
                    print(
                        json.dumps(dict(id=key, tags={tag: "yes"}, geometry=mapping(geometry))),
                        file=out,
                    )
            result = mask.mask(models, data, folder)
            self.assertEqual(result, {1252, 1253, 3000000002})
            self.assertEqual((folder / "replaced.txt").read_text(), "1252\n1253\n3000000002\n")

    def test_below_grade_extrusions(self):
        for tags in (
            {"level": "-1", "layer": "-1", "building:levels": "12"},
            {"level": "-1;-2", "layer": "-2"},
            {"location": "underground"},
        ):
            self.assertTrue(mask._underground(tags))
        for tags in (
            {"level": "-1;0", "layer": "-1"},
            {"level": "-1", "layer": "1"},
            {"level": "-1"},
            {"layer": "-1"},
            {"level": "0", "location": "underground"},
            {"level": "basement", "layer": "-1"},
        ):
            self.assertFalse(mask._underground(tags))

    def test_surface(self):
        # The lower half of an atlas is at low v in CityGML.
        image = Image.new("RGB", (20, 20), "#ff0000")
        ImageDraw.Draw(image).rectangle((0, 10, 19, 19), fill="#123456")
        target = etree.Element("target")
        coords = etree.SubElement(target, city.APP + "textureCoordinates")
        coords.text = ".2 .1 .8 .1 .8 .4 .2 .4 .2 .1"
        self.assertEqual(city.surface_color(image, target), "#123456")
        polygon = etree.Element(city.GML + "Polygon")
        for ring in ("0 0 2 4 0 2 4 4 2 0 0 2", "2 1 2 3 2 2 3 1 2 2 1 2"):
            etree.SubElement(polygon, city.GML + "posList").text = ring
        rings = city.rings(polygon)
        self.assertEqual([len(r) for r in rings], [3, 3])
        self.assertEqual(rings[1][0], (2, 1, 2))


if __name__ == "__main__":
    unittest.main()

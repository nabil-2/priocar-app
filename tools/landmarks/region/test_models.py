"""Check both survey levels against the geometry used by the original tour."""

import hashlib
import math
import tempfile
import unittest
import zlib
from pathlib import Path
from unittest.mock import patch

import numpy as np
import shapely
import survey
from mesh import Mesh
from shapely import box
from shapely.geometry import mapping

from region.audit import inspect
from region.labels import sample
from region.models import (
    DEGREE,
    QUAD,
    VERTEX,
    FacadeMesh,
    build,
    finishes,
    open_work,
    panels,
    partition,
    roof_outline,
)
from region.pack import (
    ENTRY,
    HEADER,
    SHARD,
    Shards,
    Unit,
    batches,
    encode,
    write_blocks,
)


def home(uid="building", x=565300, y=5934000):
    # A saddle roof with a visibly asymmetric ridge.
    def p(i, j, h):
        return [x + i, y + j, 2 + h]

    polygon = box(x, y, x + 12, y + 10)
    bottom = [p(0, 0, 0), p(12, 0, 0), p(12, 10, 0), p(0, 10, 0)]
    top = [p(a, b, 13) for a, b in ((0, 0), (12, 0), (12, 10), (0, 10))]
    a, b = p(0, 4, 17), p(12, 4, 17)
    walls = []
    for i, gable in enumerate(([], [b], [], [a])):
        j = (i + 1) % 4
        walls.append([bottom[i], bottom[j], top[j], *gable, top[i]])
    roofs = [[top[0], top[1], b, a], [a, b, top[2], top[3]]]
    return {
        "id": uid,
        "base": 2,
        "height": 17,
        "footprint": mapping(polygon),
        "surfaces": [
            {"kind": k, "rings": [s], "color": "#926254" if k == "wall" else "#596169"}
            for k, faces in (("roof", roofs), ("wall", walls))
            for s in faces
        ],
    }


def add_unit(db, data, family="homes", rank=1):
    row = build(data, {"family": family})
    db.execute("INSERT INTO models VALUES (?,?,?,?,?,?,?,?,?,?,?,?,?,?,?,?,?,?)", (1, 6534, *row))
    return Unit(row[0], db, row[1], row[2], rank, *row[9:-1])


class GeometryTest(unittest.TestCase):
    def test_only_highest_points_on_tall_buildings_reserve_extra_label_space(self):
        vertices = np.zeros(5, dtype=VERTEX)
        vertices["cm"] = [
            (0, 0, 4000),
            (0, 0, 4230),
            (0, 0, 4110),
            (2000, 0, 5000),
            (0, 5000, 3999),
        ]
        points = list(sample(vertices, 10.0, 53.55))
        self.assertEqual(len(points), 2)
        self.assertEqual(points[0], (45, [10, 53.55]))
        self.assertEqual(points[1][0], 50)
        self.assertGreater(points[1][1][0], 10.0002)

    def test_intersecting_eaves_retry_without_grid_snap(self):
        data = home()
        ground = shapely.geometry.shape(data["footprint"])
        original = shapely.union_all

        def snapped(parts, **kwargs):
            if "grid_size" in kwargs:
                raise shapely.errors.GEOSException("side location conflict")
            return original(parts)

        with patch.object(shapely, "union_all", side_effect=snapped) as union:
            outline = roof_outline(data, ground)
            self.assertEqual(union.call_count, 2)
            self.assertTrue(outline.is_valid and outline.equals(ground))

    def test_parallel_jobs_are_disjoint_complete_and_independent_of_input_order(self):
        tiles = {(1, i): list(range(n)) for i, n in enumerate((16, 8, 8, 1, 7, 7, 1))}
        tiles[2, 0] = list(range(56))
        groups = [partition(tiles, [1], (i, 3)) for i in range(1, 4)]
        self.assertEqual(set().union(*groups), set(tiles) - {(2, 0)})
        self.assertEqual(sum(map(len, groups)), 7)
        self.assertTrue(all(sum(map(len, g.values())) == 16 for g in groups))
        self.assertEqual(partition(dict(reversed(tiles.items())), [1], (2, 3)), groups[1])
        with self.assertRaises(ValueError):
            partition(tiles, [1, 2], (0, 3))

    def test_facade_instances_match_original_panels_including_paint_and_night(self):
        for family in ("homes", "brick", "church", "industrial", "glass", "hall"):
            with self.subTest(family=family):
                data = home()
                plain, compact = Mesh(), FacadeMesh()
                style, wall, roof, pitch, _ = finishes(data, family)
                for model in (plain, compact):
                    model.lon, model.lat = survey.TO_MAP.transform(565306, 5934005)
                    model.finish, model.storey = (wall, roof), pitch
                    survey.building(model, [data], style, data["id"])
                packed = panels(compact)
                self.assertGreater(len(packed), 1)
                # Reconstruct the same triangle diagonal and compare every
                # coordinate, RGB value and light byte on the 1 cm grid.
                expanded = Mesh()
                expanded.tris.extend(compact.tris)
                for quad in packed:
                    a, c = quad["cm"].astype(float) / 100
                    b, d = (*c[:2], a[2]), (*a[:2], c[2])
                    expanded.glow = int(quad["paint"][3])
                    expanded.quad(a, b, c, d, tuple(quad["paint"][:3]))

                def surface_set(model):
                    xyz, colours = model.arrays()
                    return sorted(
                        (tuple(points.flatten()), tuple(rgb))
                        for points, rgb in zip(np.rint(xyz * 100), colours, strict=True)
                    )

                self.assertEqual(surface_set(plain), surface_set(expanded))

    def test_per_building_rebase_in_one_batch_including_lights_and_window_diagonals(self):
        with open_work(":memory:") as db:
            group = [
                add_unit(db, home("west")),
                add_unit(db, home("east", 565380, 5934020), rank=2),
            ]
            bounds, totals, quick, data = encode(group)
            lon, lat = bounds[:2]
            cv, ci, lights, fv, fi, count = totals
            self.assertEqual(len(quick), (cv + lights) * 10 + ci * 2)
            payload = zlib.decompress(data)
            self.assertEqual(len(payload), fv * 10 + fi * 2 + count * 16)
            roofs = np.frombuffer(payload, dtype=VERTEX, count=fv)
            self.assertEqual(roofs["cm"][:, 2].max(), 1700)
            q = np.frombuffer(payload, dtype=QUAD, count=count, offset=fv * 10 + fi * 2)
            lit = np.frombuffer(quick, dtype=VERTEX, offset=cv * 10, count=lights)
            begin, lamp = 0, 0
            for unit in group:
                dx = round((unit.lon - lon) * DEGREE * math.cos(math.radians(lat)) * 100)
                dy = round((unit.lat - lat) * DEGREE * 100)
                self.assertGreater(abs(dx), 3500)
                for coords in (
                    q["cm"][begin : begin + unit.panels],
                    lit["cm"][lamp : lamp + unit.lamps],
                ):
                    self.assertGreater(len(coords), 0)
                    self.assertLess(float(np.max(abs(coords[..., 0] - dx))), 650)
                    self.assertLess(float(np.max(abs(coords[..., 1] - dy))), 550)
                begin += unit.panels
                lamp += unit.lamps

    def test_split_overflow_and_header_counts(self):
        with open_work(":memory:") as db, tempfile.TemporaryDirectory() as work:
            folder = Path(work)
            group = [add_unit(db, home("west")), add_unit(db, home("east", 566200), rank=2)]
            self.assertIsNone(encode(group))
            self.assertEqual(len(list(batches(group))), 2)
            write_blocks(folder, {(0, 0): group})
            index = (folder / "blocks.pc3").read_bytes()
            self.assertEqual(HEADER.unpack_from(index), (b"PRIOHN02", 2, len(index), 1, 2))
            self.assertEqual(ENTRY.size, 80)
            self.assertEqual(len(index), HEADER.size + 2 * ENTRY.size)
            first = ENTRY.unpack_from(index, HEADER.size)
            self.assertEqual(first[6:8], (1, SHARD.size))
            overview = (folder / "overview-00.pc3").read_bytes()
            self.assertEqual(SHARD.unpack_from(overview), (b"PRIOHO01", 0, 0))
            shard = (folder / "detail-00.pc3").read_bytes()
            self.assertEqual(SHARD.unpack_from(shard), (b"PRIOHD01", 0, 0))

    def test_overview_page_keeps_whole_blocks_including_exact_fit(self):
        with tempfile.TemporaryDirectory() as temp, patch("region.pack.SHARD_BYTES", 48):
            folder = Path(temp)
            pages = Shards(folder, "overview", b"PRIOHO01", 2)
            self.addCleanup(pages.close)
            self.assertEqual(pages.append(b"a" * 10), (0, 16))
            self.assertEqual(pages.append(b"b" * 22), (0, 26))
            self.assertEqual(pages.append(b"c" * 4), (1, 16))
            with self.assertRaisesRegex(ValueError, "Oversize"):
                pages.append(b"d" * 33)
            with self.assertRaisesRegex(ValueError, "Too many"):
                pages.append(b"d" * 32)
            self.assertEqual(pages.bytes, 68)
            second = (folder / "overview-01.pc3").read_bytes()
            self.assertEqual(second, SHARD.pack(b"PRIOHO01", 1, 0) + b"cccc")

    def test_audit_rejects_misnumbered_truncated_and_padded_pages(self):
        with open_work(":memory:") as db, tempfile.TemporaryDirectory() as work:
            folder = Path(work)
            write_blocks(folder, {(0, 0): [add_unit(db, home())]})
            page = folder / "overview-00.pc3"
            original = page.read_bytes()

            def verify(contents):
                page.write_bytes(contents)
                # Even a complete set of matching checksums must not hide a
                # structurally invalid pack produced by the writer.
                manifest = "".join(
                    f"{hashlib.sha256(file.read_bytes()).hexdigest()}  {file.name}\n"
                    for file in sorted(folder.glob("*.pc3"))
                )
                (folder / "blocks.sha256").write_text(manifest)
                return inspect(folder, expected=1)

            self.assertEqual(verify(original)["buildings"], 1)
            with self.assertRaisesRegex(ValueError, "Page order"):
                verify(SHARD.pack(b"PRIOHO01", 1, 0) + original[SHARD.size :])
            with self.assertRaisesRegex(ValueError, "Truncated overview"):
                verify(original[:-1])
            with self.assertRaisesRegex(ValueError, "Trailing data"):
                verify(original + b"\0")

    def test_coarse_building_keeps_real_courtyard(self):
        data = home()
        ground = box(565300, 5934000, 565312, 5934010)
        court = box(565302, 5934002, 565310, 5934008)
        data["footprint"] = mapping(ground.difference(court))
        data["surfaces"] = [s for s in data["surfaces"] if s["kind"] == "wall"]
        data["surfaces"].append(
            {
                "kind": "roof",
                "rings": [[(x, y, 15) for x, y in g.exterior.coords[:-1]] for g in (ground, court)],
            }
        )
        with open_work(":memory:") as db:
            unit = add_unit(db, data)
            _, totals, raw, _ = encode([unit])
            v, i, lamps = totals[:3]
            xyz = np.frombuffer(raw, dtype=VERTEX, count=v)["cm"].astype("f8") / 100
            triangles = np.frombuffer(raw, dtype="<u2", count=i, offset=(v + lamps) * 10).reshape(
                -1, 3
            )
            a, b, c = xyz[triangles].transpose(1, 0, 2)
            area = np.abs(np.cross(b - a, c - a)[:, 2]).sum() / 2
            self.assertAlmostEqual(area, ground.area - court.area, delta=0.55)


if __name__ == "__main__":
    unittest.main()

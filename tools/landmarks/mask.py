"""Identify the OpenFreeMap building extrusions covered by replacement meshes."""

import json
import math
import re
import struct

import numpy as np
import shapely

from shapely import STRtree, affinity, union_all
from shapely.geometry import shape


def tile_id(key):
    # Verified against building features of the 20261220_080001_pt planet.
    # Never mask IDs ending in zero. Planetiler can batch hundreds of
    # unrelated polygons with identical style into a single such feature.
    if not re.fullmatch(r"[wr][1-9][0-9]*", key):
        raise ValueError(f"Bad OSM building ID {key!r}")
    return int(key[1:]) * 10 + (2 if key[0] == "w" else 3)


def _underground(tags):
    # The vector tile keeps render_height but drops the OSM level and layer.
    # A basement can therefore inherit the height of the entire building.
    # Negative layer by itself is insufficient (e.g. buildings below bridges).
    levels = tags.get("level")
    explicit = tags.get("location") == "underground"
    if not levels:
        return explicit
    try:
        below = all(float(level) < 0 for level in levels.split(";"))
        return below and (explicit or float(tags.get("layer", "0")) < 0)
    except ValueError:
        return False


def _geometry(row):
    g = shape(row["geometry"])
    return g if g.is_valid else g.buffer(0)


def _covered(candidate, tree, part):
    # A building:part may extend slightly beyond the ground outline.
    # A separate neighbouring building needs a much closer fit. Test each
    # component of a multipolygon so an uncovered wing stays on the map.
    if candidate.is_empty:
        return False
    pieces = candidate.geoms if candidate.geom_type == "MultiPolygon" else [candidate]
    for poly in pieces:
        hits = tree.query(poly)
        if not len(hits) or poly.area <= 0:
            return False
        cover = union_all(tree.geometries[hits])
        ratio = cover.intersection(poly).area / poly.area
        if ratio < (0.75 if part else 0.92):
            return False
    return True


def _roof(model):
    triangles = shapely.polygons(model.arrays(detail=False)[0][:, :, :2])
    roof = union_all(triangles[shapely.area(triangles) > 0.01], grid_size=0.03)
    return affinity.affine_transform(
        roof,
        [
            1 / (111319.49 * math.cos(math.radians(model.lat))),
            0,
            0,
            1 / 111319.49,
            model.lon,
            model.lat,
        ],
    )


def mask(models, osm, assets, workers=1):
    """Write unique numeric tile IDs from explicit OSM references and footprints.

    The OSM catalogue is one JSON object per line, with id (w…/r…), tags
    and a Polygon or MultiPolygon in longitude/latitude. Model footprints
    must use the same coordinate system.
    """
    refs = {ref for model in models.values() for ref in model.osm}
    ids = {tile_id(ref) for ref in refs}
    outlines = []
    for model in models.values():
        outline = getattr(model, "footprint", None)
        if outline is not None and not outline.is_empty:
            outlines.append(outline if outline.is_valid else outline.buffer(0))

    # Load the explicit outlines first so a part may precede its building
    # in the OSM file. Ignore inner objects' IDs and avoid retaining a city
    # of polygons in memory just to resolve a few hundred references.
    if refs:
        pattern = re.compile(r'"id"\s*:\s*"([wr]\d+)"')
        with osm.open() as records:
            for line in records:
                match = pattern.search(line)
                if match and match[1] in refs:
                    outlines.append(_geometry(json.loads(line)))

    # The survey ground outlines omit arcades and public passages. Their
    # upper storeys still occlude the street (notably at the Sprinkenhof).
    from concurrent.futures import ThreadPoolExecutor

    with ThreadPoolExecutor(max_workers=workers) as pool:
        roofs = list(
            pool.map(
                _roof,
                [
                    m
                    for m in models.values()
                    if hasattr(m, "arrays") and getattr(m, "footprint", None) is not None
                ],
            )
        )
    write_coverage([*outlines, *roofs], assets)

    if outlines:
        tree = STRtree(outlines)
        cells = set()
        for outline in outlines:
            if outline.is_empty:
                continue
            left, bottom, right, top = outline.bounds
            for x in range(int(left * 100) - 1, int(right * 100) + 2):
                for y in range(int(bottom * 200) - 1, int(top * 200) + 2):
                    cells.add((x, y))

        with osm.open() as records:
            for line in records:
                row = json.loads(line)
                if row["id"] in refs:
                    continue
                tags = row["tags"]
                part = tags.get("building:part", "no") != "no"
                if not part and tags.get("building", "no") == "no":
                    continue
                if _underground(tags):
                    # Only suppress its own ID. Extending the coverage mask
                    # here would remove structures built above the basement.
                    ids.add(tile_id(row["id"]))
                    continue
                geom = row["geometry"]
                polygons = (
                    geom["coordinates"] if geom["type"] == "MultiPolygon" else [geom["coordinates"]]
                )
                if not any(
                    (int(p[0] * 100), int(p[1] * 200)) in cells
                    for polygon in polygons
                    if polygon
                    for p in polygon[0]
                ):
                    continue
                if _covered(_geometry(row), tree, part):
                    ids.add(tile_id(row["id"]))

    assets.mkdir(parents=True, exist_ok=True)
    (assets / "replaced.txt").write_text("".join(f"{n}\n" for n in sorted(ids)))
    return ids


def write_coverage(outlines, assets):
    """Project the same replacement footprints into OpenMapTiles coordinates.

    At zooms 13 and 14 a tile feature can group unrelated buildings across
    the whole tile. Its ID cannot safely be excluded. Ship one small polygon
    mask per affected tile for checking the individual parts when loading.
    """

    assets.mkdir(parents=True, exist_ok=True)
    records = {}
    if outlines:

        def project(lon, lat):
            return ((lon + 180) / 360, (1 - np.arcsinh(np.tan(np.radians(lat))) / np.pi) / 2)

        # Keep holes and enough of the tile buffer for features crossing a seam.
        all_shapes = shapely.transform(union_all(outlines), project, interleaved=False)
        for z in (13, 14):
            world = 4096 << z
            projected = affinity.scale(all_shapes, world, world, origin=(0, 0))
            snapped = shapely.set_precision(projected, 1)
            for polygon in shapely.get_parts(snapped):
                left, top, right, bottom = polygon.bounds
                for x in range(
                    math.floor((left - 256) / 4096), math.floor((right + 256) / 4096) + 1
                ):
                    for y in range(
                        math.floor((top - 256) / 4096), math.floor((bottom + 256) / 4096) + 1
                    ):
                        rings = records.setdefault((z, x, y), [])
                        for boundary in (polygon.exterior, *polygon.interiors):
                            points = [
                                (int(u) - x * 4096, int(v) - y * 4096)
                                for u, v in list(boundary.coords)[:-1]
                            ]
                            rings.append(points)
    with (assets / "coverage.bin").open("wb") as out:
        out.write(struct.pack(">H", len(records)))
        for (z, x, y), rings in sorted(records.items()):
            out.write(struct.pack(">HHHH", z, x, y, len(rings)))
            for points in rings:
                out.write(struct.pack(">H", len(points)))
                for a, b in points:
                    out.write(struct.pack(">hh", a, b))

"""Identify the OpenFreeMap building extrusions covered by replacement meshes."""

import json
import re

from shapely import STRtree, union_all
from shapely.geometry import shape


def tile_id(key):
    # Verified against building features of the 20261220_080001_pt planet.
    # Never mask IDs ending in zero. Planetiler can batch hundreds of
    # unrelated polygons with identical style into a single such feature.
    if not re.fullmatch(r"[wr][1-9][0-9]*", key):
        raise ValueError(f"Bad OSM building ID {key!r}")
    return int(key[1:]) * 10 + (2 if key[0] == "w" else 3)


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


def mask(models, osm, assets):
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

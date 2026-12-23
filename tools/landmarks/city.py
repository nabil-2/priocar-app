"""Extract LoD3.0-HH buildings as metric polygons, keeping holes and faceted roofs.

Input is the textured CityGML release from Hamburg's Landesbetrieb Geoinformation
und Vermessung. See https://suche.transparenz.hamburg.de/dataset/3d-gebaeudemodell-lod3-0-hh-hamburg17
and https://www.govdata.de/dl-de/by-2-0. Attribute the source and note changes
when publishing derivatives. No source images are written to the output.

Requires Python 3.10+, lxml, Shapely 2, pyproj and Pillow. Use --download to
cache selected ZIP entries (also requires requests and inflate64). Alternatively
extract each ZIP under DATA/<area number>/, e.g. DATA/1/6532/6532.gml.
TARGETS may be the supplied catalog.json or a subset of its entries. Example:
python city.py CACHE catalog.json OUT --download --colors

For discovery use a JSON list of {name, lon, lat}. The "nearby" field gives the
zero-based target index i and horizontal distance d to the footprint in metres.
Names are hints from these points. They do not identify cadastral records.

XYZ coordinates are absolute metres in EPSG:25832 with source vertical datum.
Footprints have MultiPolygon structure. Surface rings omit the repeated closing
point and preserve the original order, exterior first, then any interior rings.
"""

import argparse
import json
from pathlib import Path
import re

from lxml import etree
from PIL import Image, ImageDraw, ImageStat
from pyproj import Transformer
from shapely import STRtree
from shapely.geometry import MultiPolygon, Point, Polygon, mapping
from shapely.ops import unary_union


BLDG = "{http://www.opengis.net/citygml/building/2.0}"
GML = "{http://www.opengis.net/gml}"
GEN = "{http://www.opengis.net/citygml/generics/2.0}"
APP = "{http://www.opengis.net/citygml/appearance/2.0}"
ID = GML + "id"
KINDS = {BLDG + k + "Surface": k.lower() for k in ("Roof", "Wall", "Ground")}


def rings(polygon):
    result = []
    for pos in polygon.iter(GML + "posList"):
        coords = iter(map(float, pos.text.split()))
        ring = list(zip(coords, coords, coords, strict=True))
        if ring and ring[-1] == ring[0]:
            ring.pop()
        if len(ring) >= 3:
            result.append(ring)
    return result


def outline(node):
    shapes = []
    for face in node.iter(BLDG + "GroundSurface"):
        for poly in face.iter(GML + "Polygon"):
            parts = [[(x, y) for x, y, _ in r] for r in rings(poly)]
            if parts:
                p = Polygon(parts[0], parts[1:])
                shapes.append(p if p.is_valid else p.buffer(0))
    if not shapes:
        return None
    joined = unary_union(shapes) if len(shapes) > 1 else shapes[0]
    return MultiPolygon([joined]) if isinstance(joined, Polygon) else joined


def buildings(path, ids=None):
    for _, node in etree.iterparse(
        str(path), tag=BLDG + "Building", no_network=True, resolve_entities=False
    ):
        if ids is None or node.get(ID) in ids:
            footprint = outline(node)
            if footprint and not footprint.is_empty:
                yield node, footprint
        node.clear()
        parent = node.getparent()
        while parent.getprevious() is not None:
            del parent.getparent()[0]


def surface_color(image, target):
    # CityGML's UV origin is at bottom left. Restrict each mask to its
    # subrectangle of the atlas so even intricate roofs stay inexpensive.
    contours = []
    for ring in target.iter(APP + "textureCoordinates"):
        uv = iter(map(float, ring.text.split()))
        points = [
            (round(u * image.width), round((1 - v) * image.height))
            for u, v in zip(uv, uv, strict=True)
        ]
        if len(points) >= 3:
            contours.append(points)
    if not contours:
        return None
    xx, yy = zip(*contours[0])
    x, y = max(0, min(xx)), max(0, min(yy))
    right, bottom = min(image.width, max(xx) + 1), min(image.height, max(yy) + 1)
    if right <= x or bottom <= y:
        return None
    mask = Image.new("L", (right - x, bottom - y))
    draw = ImageDraw.Draw(mask)
    for i, ring in enumerate(contours):
        draw.polygon([(u - x, v - y) for u, v in ring], fill=255 if i == 0 else 0)
    if mask.histogram()[255] < 6:
        return None
    rgb = ImageStat.Stat(image.crop((x, y, right, bottom)), mask).median
    return "#%02x%02x%02x" % tuple(rgb) if max(rgb) >= 15 else None


def colors(path, node, source=None):
    palette = {}
    for texture in node.iter(APP + "ParameterizedTexture"):
        name = texture.findtext(APP + "imageURI", "").replace("\\", "/")
        if not re.fullmatch(r"images/[a-fA-F0-9-]+\.jpg", name):
            continue
        file = path.parent / name
        if not file.exists() and source:
            source.fetch(path.stem + "/" + name)
        if not file.exists():
            continue
        with Image.open(file) as jpg:
            rgb = jpg.convert("RGB")
            for target in texture.iter(APP + "target"):
                color = surface_color(rgb, target)
                if color:
                    palette[target.get("uri").removeprefix("#")] = color
    return palette


def describe(path, node, shape, detail=False, palette=None):
    base = node.findtext(f"{GEN}doubleAttribute[@name='Grundhöhe NN']/{GEN}value")
    faces = []
    low = float("inf")
    high = -low
    for bounded in node.iter(BLDG + "boundedBy"):
        for surface in bounded:
            kind = KINDS.get(surface.tag, "other")
            for poly in surface.iter(GML + "Polygon"):
                parts = rings(poly)
                if parts:
                    zz = [p[2] for p in parts[0]]
                    low = min(low, min(zz))
                    high = max(high, max(zz))
                    if detail:
                        face = dict(kind=kind, rings=parts)
                        if palette and poly.get(ID) in palette:
                            face["color"] = palette[poly.get(ID)]
                        faces.append(face)
    base = float(base) if base is not None else low
    result = dict(
        id=node.get(ID),
        area=int(path.parent.parent.name),
        tile=path.stem,
        name=node.findtext(GML + "name"),
        base=base,
        height=round(high - base, 3),
        footprint=mapping(shape),
    )
    if detail:
        result["surfaces"] = faces
    return result


def extract(path, tree, targets, radius, ids=None, painted=False, source=None):
    for node, footprint in buildings(path, ids):
        indices = tree.query(footprint, predicate="dwithin", distance=radius)
        near = sorted((round(footprint.distance(tree.geometries[i]), 2), int(i)) for i in indices)
        detail = bool(near) or ids is not None
        palette = colors(path, node, source) if detail and painted else None
        result = describe(path, node, footprint, detail, palette)
        if near:
            result["nearby"] = [dict(i=i, d=d) for d, i in near]
            if near[0][0] < 1:
                result["name"] = targets[near[0][1]].get("name")
        yield result


def catalog_paths(ids):
    directory = json.loads(Path(__file__).with_name("city_tiles.json").read_text())
    required, missing = [], ids.copy()
    for key, records in directory.items():
        if ids.intersection(records):
            area, tile = key.split("/")
            required.append((int(area), tile))
            missing.difference_update(records)
    if missing:
        raise ValueError(f"No tile for CityGML IDs {sorted(missing)}")
    return sorted(required)


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("data", type=Path)
    parser.add_argument("targets", type=Path, help="catalog.json or lon/lat targets")
    parser.add_argument("output", type=Path)
    parser.add_argument("--radius", type=float, default=170.0)
    parser.add_argument("--ids", type=Path, help="JSON array of selected CityGML identifiers")
    parser.add_argument("--colors", action="store_true", help="Estimate colors from atlas files")
    parser.add_argument("--download", action="store_true", help="Fetch missing tiles from Hamburg")
    args = parser.parse_args()
    targets = json.loads(args.targets.read_text())
    ids = set(json.loads(args.ids.read_text())) if args.ids else None
    if not targets or ids == set():
        parser.error("Choose at least one target")
    names = {}
    paths = None
    if all("gml" in row for row in targets):
        names = {key: row["name"] for row in targets for key in row["gml"]}
        ids = set(names) if ids is None else ids
        if not ids or not ids.issubset(names):
            parser.error("Selected buildings must appear in the catalog")
        paths = catalog_paths(ids)
        targets = []
    project = Transformer.from_crs(4326, 25832, always_xy=True)
    tree = STRtree([Point(project.transform(t["lon"], t["lat"])) for t in targets])
    if args.colors and args.download and not ids:
        parser.error("Supply a catalog or --ids for online color sampling")
    if args.download:
        if __package__:
            from .city_zip import tiles
        else:
            from city_zip import tiles
        files = tiles(args.data, tree.geometries, args.radius, paths)
    elif paths:
        files = ((args.data / str(area) / tile / f"{tile}.gml", None) for area, tile in paths)
    else:
        files = ((p, None) for p in sorted(args.data.glob("[1-5]/*/*.gml")))
    args.output.mkdir(parents=True, exist_ok=True)
    found = set()
    files_out = [args.output / name for name in ("index.jsonl", "details.jsonl")]
    pending = [path.with_suffix(".jsonl.part") for path in files_out]

    def write(file, row):
        print(
            json.dumps(row, ensure_ascii=False, separators=(",", ":"), allow_nan=False), file=file
        )

    with pending[0].open("w") as index, pending[1].open("w") as details:
        for path, source in files:
            for row in extract(path, tree, targets, args.radius, ids, args.colors, source):
                found.add(row["id"])
                if names:
                    row["name"] = names[row["id"]]
                if "surfaces" in row:
                    write(details, row)
                    del row["surfaces"]
                write(index, row)
    if not found or ids and ids - found:
        raise SystemExit(f"Missing CityGML records: {sorted((ids or set()) - found)}")
    for temp, target in zip(pending, files_out):
        temp.replace(target)
    print(f"{len(found)} buildings")


if __name__ == "__main__":
    main()

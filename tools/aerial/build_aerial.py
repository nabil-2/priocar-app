"""Create PrioCar's coarse, local WMS selector from VG250-EW (31.12.2025).
Boundary data © BKG (2026), dl-de/by-2-0. Reprojected, simplified, split.
https://sgx.geodatenzentrum.de/web_public/gdz/datenquellen/datenquellen_vg_nuts.pdf
Usage: python build_aerial.py vg250.zip aerial-v1.bin
Requires pyshp, pyproj, Shapely >= 2.1 (GEOS >= 3.12).
"""
import io
import struct
import sys
import zipfile
from collections import defaultdict
from pathlib import Path

import shapefile
import shapely as geo
from pyproj import Transformer

# Berlin is served by Brandenburg. Bremerhaven uses a separate layer.
STATES = "XX SH HH NI HB NRW HE RP BW BY SL BB BB MV SN ST TH".split()
HALF = 20037508.342789244
CELL = HALF * 2 / 512
SCALE = 32768


def polygons(shape):
    if not shape.is_empty:
        if shape.geom_type == "Polygon":
            yield shape
        elif hasattr(shape, "geoms"):
            for part in shape.geoms:
                yield from polygons(part)


def inputs(path):
    with zipfile.ZipFile(path) as source:
        stem = next(p[:-3] for p in source.namelist() if p.endswith("VG250_LAN.shp"))
        layers = {k: io.BytesIO(source.read(stem + k)) for k in ("shp", "shx", "dbf")}
    project = Transformer.from_crs(25832, 3857, always_xy=True).transform
    areas = defaultdict(list)
    for record in shapefile.Reader(**layers).iterShapeRecords():
        if int(record.record.GF) != 4:
            continue  # Land area only, excluding coastal administrative waters
        state = STATES[int(record.record.SN_L)]
        shape = geo.transform(geo.geometry.shape(record.shape.__geo_interface__), project, interleaved=False)
        for p in polygons(shape):
            name = "BHV" if state == "HB" and p.centroid.y > 7050000 else state
            areas[name].append(p)
    assert len(areas) == 16
    shapes = [geo.union_all(parts) for parts in areas.values()]
    # Simplify each common edge once. Independent simplification leaves gaps.
    assert geo.coverage_is_valid(shapes)
    return dict(zip(areas, geo.coverage_simplify(shapes, 21)))


def cells(shapes):
    indexed = defaultdict(dict)
    for state, shape in shapes.items():
        w, s, e, n = shape.bounds
        for x in range(int((w + HALF) / CELL), int((e + HALF) / CELL) + 1):
            for y in range(int((HALF - n) / CELL), int((HALF - s) / CELL) + 1):
                left = CELL * x - HALF
                top = HALF - CELL * y
                local = geo.intersection(shape, geo.box(left, top - CELL, left + CELL, top))
                rings = []
                for polygon in polygons(local):
                    for ring in [polygon.exterior, *polygon.interiors]:
                        points = []
                        for lon, lat in ring.coords:
                            pair = (round((lon - left) / CELL * SCALE), round((top - lat) / CELL * SCALE))
                            if not points or pair != points[-1]:
                                points.append(pair)
                        if len(set(points)) >= 3:
                            rings.append(points[:-1])
                if rings:
                    indexed[x, y][state] = rings
    return indexed


def encode(index):
    buf = io.BytesIO()
    buf.write(b"DOP1")
    buf.write(struct.pack(">H", len(index)))
    for (x, y), states in sorted(index.items()):
        buf.write(struct.pack(">HHB", x, y, len(states)))
        for state, rings in sorted(states.items()):
            buf.write(struct.pack(">3sH", state.encode(), len(rings)))
            for points in rings:
                buf.write(struct.pack(">H", len(points)))
                for a, b in points:
                    buf.write(struct.pack(">HH", a, b))
    return buf.getvalue()


if __name__ == "__main__":
    index = cells(inputs(sys.argv[1]))
    data = encode(index)
    print(f"{len(index)} cells, {len(data)} bytes")
    Path(sys.argv[2]).write_bytes(data)

"""Build the extended survey with the same walls, roofs and bays as the tour.

Working data lives in SQLite, keyed by source tile. A compact diagonal is
sufficient to reconstruct each vertical pane, sill, mullion and cornice.
The GL renderer draws those as real quads at the measured wall orientation.
"""

import argparse
import hashlib
import math
import sqlite3
import time
import zlib
from pathlib import Path

import facades
import mesh
import numpy as np
import shapely
import survey
from city_zip import RELEASES
from mesh import Mesh, color
from shapely.geometry import shape

from region.extract import cache_path, cached, selection

VERTEX = np.dtype([("cm", "<i2", 3), ("paint", "u1", 4)])
QUAD = np.dtype([("cm", "<i2", (2, 3)), ("paint", "u1", 4)])
DEGREE = 111319.49079327358
BLOCK = 256  # metres, EPSG:25832


class FacadeMesh(Mesh):
    def __init__(self):
        super().__init__()
        self.panels = []
        self.paint = []

    def quad(self, a, b, c, d, rgb):
        if self.detail and a[2] == b[2] and c[2] == d[2] and a[:2] == d[:2] and b[:2] == c[:2]:
            self.panels.append((a, c))
            self.paint.append((*color(rgb), int(self.glow)))
        else:
            super().quad(a, b, c, d, rgb)


def centimetres(coords):
    cm = np.rint(coords * 100)
    if not np.isfinite(cm).all() or np.max(np.abs(cm), initial=0) > 32767:
        raise ValueError("Geometry outside local centimetre range")
    return cm.astype("<i2")


def panels(model):
    packed = np.empty(len(model.panels), dtype=QUAD)
    if not len(packed):
        return packed
    p = packed["cm"]
    p[:] = centimetres(np.asarray(model.panels))
    packed["paint"] = model.paint
    valid = (p[:, 0, 2] != p[:, 1, 2]) & (p[:, 0, :2] != p[:, 1, :2]).any(axis=1)
    return packed[valid]


def pack_triangles(model):
    """Match PC3's flat paint and centimetre grid. Drop collapsed triangles."""
    xyz, paint = model.arrays()
    pts = centimetres(xyz)
    a = pts[:, 1].astype("i8") - pts[:, 0]
    b = pts[:, 2].astype("i8") - pts[:, 0]
    valid = np.any(np.cross(a, b), axis=1)
    raw = np.empty((int(valid.sum()), 3), dtype=VERTEX)
    if not raw.size:
        raise ValueError("Empty triangle mesh")
    raw["cm"] = pts[valid]
    raw["paint"] = paint[valid, None, :]
    # The first-use order gives better locality than sorted vertices.
    _, starts, inverse = np.unique(raw.view("V10"), return_index=True, return_inverse=True)
    order = np.argsort(starts)
    table = np.empty(len(order), dtype="<u4")
    table[order] = np.arange(len(order), dtype="<u4")
    return raw.reshape(-1)[starts[order]], table[inverse.reshape(-1)]


def finishes(data, family):
    """Choose base paint from large surfaces, then use survey.tint per face."""
    # Aerial shadows are usually blue. A grey or blue shadow is not, on
    # its own, evidence that the whole building is glass or painted blue.
    visible = {"wall": [], "roof": []}
    tops = []
    for face in data["surfaces"]:
        kind = face["kind"]
        if kind not in visible:
            continue
        coords = face["rings"][0]
        if len(coords) < 3:
            continue
        xx, yy, zz = zip(*coords, strict=True)
        width = math.hypot(max(xx) - min(xx), max(yy) - min(yy))
        height = max(zz) - min(zz)
        if kind == "wall" and width > 2 and height > 2:
            tops.append((width * height, max(zz) - data["base"]))
        if face.get("color"):
            weight = width * (height if kind == "wall" else width * 0.45)
            visible[kind].append((weight, color(face["color"])))

    def median(kind, default):
        samples = sorted(visible[kind], reverse=True)[:11]
        if not samples:
            return default
        return tuple(sorted(rgb[k] for _, rgb in samples)[len(samples) // 2] for k in range(3))

    key = zlib.crc32(data["id"].encode())
    r, g, b = median("wall", (128, 128, 128))
    rr, rg, rb = median("roof", (96, 101, 112))
    if family in ("industrial", "minor", "hall"):
        style = "hall" if family == "hall" or data["height"] < 10 else "factory"
        paint = ("#b8bdbe", "#d0cbc1", "#b3bfc9", "#c5c7c3")[key % 4]
    elif family == "church":
        style, paint = "gothic", "#bb785d" if r < 169 else "#dbccac"
    elif family == "glass" or family == "business" and b > r + 12 and g > r + 2:
        style, paint = "curtain", ("#95afbb", "#a9bec6", "#9eb5c5")[key % 3]
    elif family == "brick" or r > g + 16 and r > b + 10 and r < 187:
        style, paint = "brick", ("#b77058", "#ca8066", "#b26a57", "#bd795e")[key % 4]
    elif family == "business":
        style, paint = "arcade", ("#dfcfb9", "#c3c6c7", "#d9d3c7", "#d7c3b0")[key % 4]
    elif family == "house":
        style = "villa"
        paint = "#dfd6bf" if r >= 122 else "#c88067"
    elif r < 123 and (r >= g or r > b - 8):
        style, paint = "brick", ("#bd755e", "#c98a71", "#ac6956")[key % 3]
    else:
        style = "arcade" if family != "homes" and data["height"] >= 21 else "villa"
        paint = ("#e0d9c9", "#e7d8bd", "#cfb79f", "#d8d0bc", "#dedad0")[key % 5]
    if rg > rr + 8 and rg > rb - 2:
        roof = "#609187"
    elif rr > rg + 18 and rr > rb + 13:
        roof = ("#9f5945", "#ac604d", "#a06754")[key % 3]
    elif rr + rg + rb > 480:
        roof = ("#a5a8aa", "#b0b7bc", "#b3b8bd")[key % 3]
    elif rr + rg + rb > 315:
        roof = ("#7b8490", "#858990", "#8d8986")[key % 3]
    else:
        roof = ("#586779", "#5d656d", "#606e7b")[key % 3]

    # Align a whole number of courses to the measured principal eaves.
    peaks = sorted(t for _, t in sorted(tops, reverse=True)[:9])
    eaves = max(2.4, peaks[len(peaks) // 2]) if peaks else data["height"]
    pitch = {"factory": 4.65, "hall": 6.4, "gothic": 7.8, "curtain": 3.8, "arcade": 3.65}.get(
        style, 3.12
    )
    floors = max(1, round(eaves / pitch))
    storey = min(pitch * 1.18, max(pitch * 0.85, eaves / floors))
    return style, paint, roof, storey, eaves


def roof_outline(data, ground):
    """Include swept-back storeys and bridges over passages in the mask."""
    roofs = []
    for face in data["surfaces"]:
        if face["kind"] != "roof":
            continue
        loops = [[p[:2] for p in ring] for ring in face["rings"] if len(ring) >= 3]
        if not loops:
            continue
        polygon = shapely.Polygon(loops[0], loops[1:])
        if polygon.area > 0.08:
            if not polygon.is_valid:
                polygon = polygon.buffer(0)
            roofs.append(polygon)
    above = ground
    if roofs:
        parts = [ground, *roofs]
        try:
            above = shapely.union_all(parts, grid_size=0.04)
        except shapely.errors.GEOSException:
            # At the adjoining eaves of DEHHALKAJ0000zbc a four-centimetre
            # snap creates a conflict between otherwise valid polygons. Keep
            # the full survey precision before simplifying the silhouette.
            above = shapely.union_all(parts)
    if above.is_empty or not above.is_valid:
        raise ValueError(f"Invalid roof outline for {data['id']}")
    return above.simplify(0.12, preserve_topology=True)


def silhouette(model, footprint, height):
    shapes = shapely.get_parts(footprint.simplify(0.85, preserve_topology=True))
    quick = Mesh()

    def xy(ring):
        coords = np.asarray(ring.coords)[:-1, :]
        return list(zip(*model.xy(*survey.TO_MAP.transform(*coords.T)), strict=True))

    for part in shapes:
        if part.geom_type != "Polygon" or part.area < 1:
            continue
        holes = [xy(hole) for hole in part.interiors if shapely.Polygon(hole).area > 4]
        quick.extrude(xy(part.exterior), 0.0, height, *model.finish, holes=holes)
    return quick


def glints(quads, vertices, limit=14):
    """Take a bounded spatial sample of lit windows for the distant mesh."""
    glow = quads[quads["paint"][:, 3] == 1]
    if not len(glow):
        glow = vertices[vertices["paint"][:, 3] == 1]
        return glow[:limit]
    if len(glow) > limit:
        glow = glow[np.linspace(0, len(glow) - 1, limit, dtype=int)]
    result = np.empty(len(glow), dtype=VERTEX)
    result["cm"] = np.rint(glow["cm"].mean(axis=1))
    result["paint"] = glow["paint"]
    return result


def build(data, record):
    """Return one independently verifiable building with a metric origin."""
    uid = data["id"]
    ground = shape(data["footprint"])
    if not ground.is_valid:
        ground = ground.buffer(0)
    footprint = roof_outline(data, ground)
    x0, y0, x1, y1 = footprint.bounds
    x, y = (x0 + x1) / 2, (y0 + y1) / 2
    m = FacadeMesh()
    m.lon, m.lat = survey.TO_MAP.transform(x, y)
    style, wall, roof, storey, eaves = finishes(data, record["family"])
    m.finish, m.storey = (wall, roof), storey
    # This includes the same dominant-plane triangulation, interior rings,
    # recessed bays, piers, arches and lighting seeds as the landmark tour.
    survey.building(m, [data], style, uid)
    if not m.tris:
        raise ValueError(f"No measured geometry for {uid}")
    fv, fi = pack_triangles(m)
    quads = panels(m)
    peak = float(fv["cm"][:, 2].max()) / 100
    height = min(peak, max(eaves, peak * 0.77))
    cv, ci = pack_triangles(silhouette(m, footprint, height))
    lamps = glints(quads, fv)
    if not 0 < peak < 300 or len(ci) < 3 or len(fi) < 3:
        raise ValueError(f"Unusable measurements for {uid}")
    chunks = [cv, ci, lamps, fv, fi, quads]
    payload = zlib.compress(b"".join(chunk.tobytes() for chunk in chunks), 1)
    photos = sum(1 for face in data["surfaces"] if face.get("color"))
    return (
        uid,
        m.lon,
        m.lat,
        int(x // BLOCK),
        int(y // BLOCK),
        peak,
        style,
        photos,
        footprint.wkb,
        *(len(chunk) for chunk in chunks),
        payload,
    )


def open_work(path):
    db = sqlite3.connect(path)
    db.executescript("""
        PRAGMA cache_size=-12288;
        PRAGMA temp_store=FILE;
        CREATE TABLE IF NOT EXISTS tiles(zone INTEGER, tile INTEGER, digest TEXT,
            PRIMARY KEY(zone,tile));
        CREATE TABLE IF NOT EXISTS models(zone INTEGER, tile INTEGER, uid TEXT PRIMARY KEY,
            lon REAL, lat REAL, bx INTEGER, by INTEGER, height REAL, style TEXT, photos INTEGER,
            footprint BLOB, cv INTEGER, ci INTEGER, lamps INTEGER, fv INTEGER, fi INTEGER,
            panels INTEGER, payload BLOB);
        CREATE INDEX IF NOT EXISTS by_tile ON models(zone, tile);
        CREATE INDEX IF NOT EXISTS by_block ON models(bx, by);
        """)
    return db


def partition(tiles, areas, part):
    """Split whole tiles into disjoint jobs balanced by building count."""
    index, count = part
    if not 1 <= index <= count <= 64:
        raise ValueError("Expected 1 <= job number <= job count <= 64")
    loads = [0] * count
    selected = {}
    keys = [key for key in tiles if key[0] in areas]
    for key in sorted(keys, key=lambda k: (-len(tiles[k]), k)):
        slot = loads.index(min(loads))
        loads[slot] += len(tiles[key])
        if slot + 1 == index:
            selected[key] = tiles[key]
    return selected


def generate(table, inputs, destination, areas, available=False, limit=None, part=(1, 1)):
    """A tile and its receipt commit together. Edits invalidate previous results."""
    start = time.monotonic()
    tiles, saved = partition(selection(table), areas, part), 0
    code = hashlib.sha256()
    for path in (
        table,
        Path(__file__),
        Path(mesh.__file__),
        Path(survey.__file__),
        Path(facades.__file__),
    ):
        code.update(path.read_bytes())
    db = open_work(destination)
    for (zone, tile), wanted in sorted(tiles.items()):
        file = cache_path(inputs, zone, tile)
        if available and not file.exists():
            continue
        check = code.copy()
        with file.open("rb") as src:
            while buf := src.read(65536):
                check.update(buf)
        key = zone, tile
        if db.execute("SELECT digest FROM tiles WHERE zone=? AND tile=?", key).fetchone() == (
            check.hexdigest(),
        ):
            continue
        records = {r["id"]: r for r in wanted.values()}
        with db:
            db.execute("DELETE FROM models WHERE zone=? AND tile=?", key)
            for data in cached(file, wanted):
                try:
                    row = build(data, records[data["id"]])
                except Exception as error:
                    raise RuntimeError(f"Cannot build {zone}/{tile}/{data['id']}") from error
                db.execute(
                    "INSERT INTO models VALUES (?,?,?,?,?,?,?,?,?,?,?,?,?,?,?,?,?,?)", (*key, *row)
                )
                saved += 1
            db.execute("INSERT OR REPLACE INTO tiles VALUES (?,?,?)", (*key, check.hexdigest()))
        print(
            f"{zone}/{tile}  {len(wanted)} models  {saved} built  {time.monotonic() - start:.1f} s",
            flush=True,
        )
        if limit and saved >= limit:
            break
    print(
        "Working pack",
        db.execute("""
        SELECT count(*),sum(cv),sum(ci)/3,sum(lamps),sum(fv),sum(fi)/3,sum(panels),
            sum(photos),sum(length(payload)) FROM models""").fetchone(),
    )
    db.close()


if __name__ == "__main__":
    cli = argparse.ArgumentParser(description=__doc__)
    cli.add_argument("table", type=Path)
    cli.add_argument("inputs", type=Path)
    cli.add_argument("database", type=Path)
    cli.add_argument(
        "--areas", nargs="+", type=int, choices=sorted(RELEASES), default=sorted(RELEASES)
    )
    cli.add_argument(
        "--available", action="store_true", help="Build just the tiles already extracted"
    )
    cli.add_argument(
        "--limit", type=int, help="Stop after the first tile reaching this sample size"
    )
    cli.add_argument(
        "--part",
        type=int,
        nargs=2,
        metavar=("JOB", "TOTAL"),
        default=(1, 1),
        help="One numbered job, using a separate database per job",
    )
    args = cli.parse_args()
    generate(
        args.table, args.inputs, args.database, args.areas, args.available, args.limit, args.part
    )

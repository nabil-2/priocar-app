"""Choose distinct city buildings, keeping the existing tour and its site masks."""

import argparse
import csv
import json
import math
import sqlite3
import struct
import time
from collections import defaultdict
from pathlib import Path

import numpy as np
import shapely
from export import ASSETS
from shapely import STRtree

from region import BUILDINGS
from region.streets import TO_GRID, Cue

LANDMARKS = Path(__file__).resolve().parents[1]
CENTRE = TO_GRID.transform(9.99204, 53.55044)  # Hamburg Rathaus
COLUMNS = ("zone", "tile", "ordinal", "id", "family", "cues", "rank")


def read_only(path):
    if not path.is_file():
        raise FileNotFoundError(path)
    db = sqlite3.connect(path.resolve().as_uri() + "?mode=ro", uri=True)
    db.executescript("PRAGMA cache_size=-12288;PRAGMA temp_store=FILE;")
    return db


def tour_coverage(path):
    """Use the app's original fine masks, including manually built landmarks."""
    protected = []
    with path.open("rb") as src:
        count = struct.unpack(">H", src.read(2))[0]
        for _ in range(count):
            z, x, y, rings = struct.unpack(">4H", src.read(8))
            lines = []
            for _ in range(rings):
                size = struct.unpack(">H", src.read(2))[0]
                body = src.read(4 * size)
                if z == 14:
                    ring = np.frombuffer(body, dtype=">i2").astype("f8").reshape(-1, 2)
                    u, v = ((ring / 4096 + [x, y]) / (1 << z)).T
                    lon = 360 * u - 180
                    lat = np.degrees(np.arctan(np.sinh(np.pi * (1 - 2 * v))))
                    lines.append(shapely.linearrings(np.column_stack(TO_GRID.transform(lon, lat))))
            if lines:
                shape = shapely.build_area(shapely.multilinestrings(lines))
                protected.extend(shapely.get_parts(shape))
        if src.read(1):
            raise ValueError("Trailing bytes in tour mask")
    if not protected:
        raise ValueError("No tour footprints")
    return STRtree(protected)


def clean(polygons):
    invalid = ~shapely.is_valid(polygons)
    if np.any(invalid):
        polygons[invalid] = shapely.buffer(polygons[invalid], 0)
    return polygons


def nearby(streets, shapes):
    x0, y0, x1, y1 = shapely.total_bounds(shapes)
    groups = defaultdict(list)
    for row in streets.execute(
        """
        SELECT kind, cue, family, ref, geom
        FROM bounds b CROSS JOIN features f ON b.n=f.n
        WHERE b.x0<=? AND b.x1>=? AND b.y0<=? AND b.y1>=? ORDER BY f.n
    """,
        (x1 + 160, x0 - 160, y1 + 160, y0 - 160),
    ):
        groups[row[0]].append(row[1:])
    return groups


def distance(shapes, lines):
    result = np.full(len(shapes), np.inf)
    if lines:
        tree = STRtree(shapely.from_wkb([row[-1] for row in lines]))
        (a, _), d = tree.query_nearest(
            shapes, max_distance=160, return_distance=True, all_matches=False
        )
        result[a] = d
    return result


def signals(shapes, groups, old_ids):
    """Require a substantial footprint match before trusting a building tag."""
    cues = np.zeros(len(shapes), dtype=np.int32)
    family = [""] * len(shapes)
    excluded = set()
    rows = groups["building"]
    if rows:
        other = clean(shapely.from_wkb([r[-1] for r in rows]))
        a, b = STRtree(other).query(shapes, predicate="intersects")
        overlap = shapely.area(shapely.intersection(shapes[a], other[b]))
        area = shapely.area(shapes[a])
        valid = overlap > area * 0.45
        # Break ties by intersection over union, then numeric OSM id.
        quality = overlap / np.maximum(1, area + shapely.area(other[b]) - overlap)
        best = {}
        for i, j, q in zip(a[valid], b[valid], quality[valid], strict=True):
            cue, hint, ref, _ = rows[j]
            if ref in old_ids:
                excluded.add(i)
            if (q, -ref) > best.get(i, (-1, 0)):
                best[i] = (q, -ref)
                cues[i], family[i] = cue, hint
    rows = groups["poi"]
    if rows:
        points = shapely.from_wkb([r[-1] for r in rows])
        a, b = STRtree(points).query(shapes, predicate="covers")
        np.bitwise_or.at(cues, a, np.array([r[0] for r in rows], dtype=np.int32)[b])
    return cues, family, excluded


def relevance(height, area, roofs, centre, main, other, cue, family):
    """Driving visibility, scale and public use. No individual address overrides."""
    skyline = 28 * min(1, max(0, math.log(height / 3) / math.log(13)))
    footprint = 16 * min(1, max(0, math.log(area / 48) / math.log(28)))
    character = 5 * min(1, math.log1p(roofs) / math.log(55))
    exposed = max(18 * math.exp(-main / 55), 11 * math.exp(-other / 32))
    central = 12 * math.exp(-centre / 4200)
    public = min(
        26,
        (16 if cue & Cue.NOTABLE else 0)
        + (11 if cue & Cue.PUBLIC else 0)
        + (6 if cue & Cue.BUSY else 0)
        + (4 if cue & Cue.NAMED else 0)
        + (10 if cue & Cue.HISTORIC else 0),
    )
    penalty = 24 if family == "minor" else 6 if family == "industrial" else 0
    return round(100 * (skyline + footprint + character + exposed + central + public - penalty))


def score(inventory, streets, database):
    """Bound the spatial join to one source tile and its neighbours at a time."""
    start = time.monotonic()
    original = {
        key for row in json.loads((LANDMARKS / "catalog.json").read_text()) for key in row["gml"]
    }
    old_ids = set(map(int, (ASSETS / "replaced.txt").read_text().splitlines()))
    tour = tour_coverage(ASSETS / "coverage.bin")
    survey = read_only(inventory)
    maps = read_only(streets)
    temp = database.with_suffix(database.suffix + ".partial")
    if temp.exists():
        temp.unlink()
    db = sqlite3.connect(temp)
    db.executescript("""
        PRAGMA cache_size=-16384;
        PRAGMA temp_store=FILE;
        CREATE TABLE candidates(
            uid TEXT PRIMARY KEY, area REAL, score INTEGER, cellX INTEGER, cellY INTEGER,
            zone INTEGER, tile INTEGER, ordinal INTEGER, family TEXT, cue INTEGER,
            highway REAL, nearby REAL, footprint BLOB
        );
    """)
    tiles = list(survey.execute("SELECT zone,tile FROM tiles ORDER BY zone,tile"))
    for number, (zone, tile) in enumerate(tiles, 1):
        objects = [
            r
            for r in survey.execute(
                """
            SELECT ordinal, uid, area, height, roofs, footprint, x, y FROM units
            WHERE zone=? AND tile=? AND walls>0 AND roofs>0 AND area>=35 AND height>=3
            ORDER BY ordinal
        """,
                (zone, tile),
            )
            if r[1] not in original
        ]
        if not objects:
            continue
        shapes = clean(shapely.from_wkb([o[5] for o in objects]))
        groups = nearby(maps, shapes)
        cues, families, protected = signals(shapes, groups, old_ids)
        a, b = tour.query(shapes, predicate="intersects")
        common = shapely.area(shapely.intersection(shapes[a], tour.geometries[b]))
        protected.update(a[common > shapely.area(shapes[a]) * 0.08])
        main = distance(shapes, groups["main"])
        other = distance(shapes, groups["other"])
        values = []
        for i, (ordinal, uid, area, height, roofs, geometry, x, y) in enumerate(objects):
            if i in protected or not np.isfinite(area + height) or not 0 < height < 300:
                continue
            cue, family = int(cues[i]), families[i]
            value = relevance(
                height,
                area,
                roofs,
                math.hypot(x - CENTRE[0], y - CENTRE[1]),
                main[i],
                other[i],
                cue,
                family,
            )
            values.append(
                (
                    uid,
                    area,
                    value,
                    int(x // 500),
                    int(y // 500),
                    zone,
                    tile,
                    ordinal,
                    family,
                    cue,
                    float(main[i]),
                    float(other[i]),
                    geometry,
                )
            )
        with db:
            db.executemany(
                """
                INSERT INTO candidates VALUES (?,?,?,?,?,?,?,?,?,?,?,?,?)
                ON CONFLICT(uid) DO UPDATE SET area=excluded.area, score=excluded.score,
                  cellX=excluded.cellX, cellY=excluded.cellY, zone=excluded.zone, tile=excluded.tile,
                  ordinal=excluded.ordinal, family=excluded.family, cue=excluded.cue,
                  highway=excluded.highway, nearby=excluded.nearby, footprint=excluded.footprint
                WHERE excluded.area>candidates.area
            """,
                values,
            )
        if number % 50 == 0:
            print(f"{number}/{len(tiles)} tiles {time.monotonic() - start:.1f} s")
    print("Eligible", db.execute("SELECT count(*) FROM candidates").fetchone()[0])
    db.close()
    maps.close()
    survey.close()
    temp.replace(database)


def select(database, output, total):
    """Reserve one useful local leader per 500 m square and fill by city rank."""
    db = read_only(database)
    # Large overlaps usually indicate two survey records for the same object.
    # A grid of selected footprints avoids keeping the entire survey in RAM.
    cells = defaultdict(list)
    chosen = []
    overlaps = 0
    for uid, zone, tile, ordinal, family, cue, priority, value in db.execute("""
        WITH ranked AS (
            SELECT uid, zone, tile, ordinal, family, cue, score,
                row_number() OVER (PARTITION BY cellX,cellY ORDER BY score DESC,uid) AS position
            FROM candidates
        )
        SELECT uid,zone,tile,ordinal,family,cue,(position=1 AND score>=2400) AS leader,score
        FROM ranked ORDER BY leader DESC, score DESC, uid
    """):
        poly = shapely.from_wkb(
            db.execute("SELECT footprint FROM candidates WHERE uid=?", (uid,)).fetchone()[0]
        )
        if not poly.is_valid:
            poly = poly.buffer(0)
        x0, y0, x1, y1 = [math.floor(u / 80) for u in poly.bounds]
        keys = [(x, y) for x in range(x0, x1 + 1) for y in range(y0, y1 + 1)]
        skip = False
        for key in keys:
            candidates = cells[key]
            if candidates:
                others = np.asarray(candidates, dtype=object)
                hit = others[shapely.intersects(others, poly)]
                if len(hit) and np.any(
                    shapely.area(shapely.intersection(hit, poly))
                    > 0.70 * np.minimum(shapely.area(hit), poly.area)
                ):
                    skip = True
                    break
        if skip:
            overlaps += 1
            continue
        chosen.append((value, uid, zone, tile, ordinal, family, cue, priority))
        for key in keys:
            cells[key].append(poly)
        if len(chosen) == total:
            break
    if len(chosen) != total:
        raise ValueError(f"Wanted {total} unique buildings, found {len(chosen)}")
    chosen.sort(key=lambda r: (-r[0], r[1]))
    rows = [
        (zone, tile, ordinal, uid, family, cue, rank)
        for rank, (_, uid, zone, tile, ordinal, family, cue, _) in enumerate(chosen, 1)
    ]
    with output.open("w", newline="") as out:
        writer = csv.writer(out, delimiter="\t", lineterminator="\n")
        writer.writerow(COLUMNS)
        writer.writerows(sorted(rows))
    print(
        "Selected",
        len(rows),
        "local leaders",
        sum(r[-1] for r in chosen),
        "overlaps skipped",
        overlaps,
    )
    db.close()


if __name__ == "__main__":
    cli = argparse.ArgumentParser(description=__doc__)
    cli.add_argument("inventory", type=Path)
    cli.add_argument("streets", type=Path)
    cli.add_argument("database", type=Path)
    cli.add_argument("selection", type=Path)
    cli.add_argument("--total", type=int, default=BUILDINGS)
    cli.add_argument("--reuse-scores", action="store_true")
    args = cli.parse_args()
    if not args.reuse_scores:
        score(args.inventory, args.streets, args.database)
    select(args.database, args.selection, args.total)

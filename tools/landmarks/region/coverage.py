"""Compile union masks for individual OpenFreeMap tile components.

The app measures a component with Android's integer RegionIterator. Use the
same pixel grid for scan-line spans, preserving holes and avoiding a giant
citywide Region on the phone.
"""

import argparse
import csv
import hashlib
import math
import struct
import tempfile
import zlib
from collections import defaultdict
from contextlib import closing
from pathlib import Path

import numpy as np
import shapely
from survey import TO_MAP

from region import BUILDINGS
from region.pack import DEFAULT_TABLE
from region.rank import read_only

HEADER = struct.Struct(">8sIII")
ENTRY = struct.Struct(">4H3I")
SIZE = 4096
MARGIN = 256
LOW = -1024
HIGH = 5120
MAX_TILE = 2 * 1024**2
MAX_FILE = 88 * 1024**2


def project(x, y):
    lon, lat = TO_MAP.transform(x, y)
    return (lon + 180) / 360, (1 - np.arcsinh(np.tan(np.radians(lat))) / np.pi) / 2


def cells(databases, table, sample):
    with table.open() as records:
        wanted = {row["id"] for row in csv.DictReader(records, delimiter="\t")}
    tiles = defaultdict(list)
    count = 0
    for path in databases:
        with closing(read_only(path)) as db:
            cursor = db.execute("SELECT uid,footprint FROM models")
            while rows := cursor.fetchmany(384):
                for uid, _ in rows:
                    if uid not in wanted:
                        raise ValueError(f"Unknown or repeated footprint {uid}")
                    wanted.remove(uid)
                shapes = shapely.from_wkb([wkb for _, wkb in rows])
                shapes = shapely.transform(shapes, project, interleaved=False)
                # All outer rings have the same winding and holes the opposite.
                # This gives union coverage even where roof overhangs overlap.
                shapes = shapely.orient_polygons(shapes)
                count += len(rows)
                for shape in shapes:
                    rings = shapely.get_rings(shapely.get_parts(shapely.get_parts(shape)))
                    if not len(rings):
                        raise ValueError("Missing footprint")
                    edges = [shapely.get_coordinates(ring) for ring in rings]
                    for z in (13, 14):
                        world = SIZE << z
                        left, top, right, bottom = np.multiply(shape.bounds, world)
                        lines = [np.rint(a * world).astype("i4") for a in edges]
                        for x in range(
                            math.floor((left - MARGIN) / SIZE),
                            math.floor((right + MARGIN) / SIZE) + 1,
                        ):
                            for y in range(
                                math.floor((top - MARGIN) / SIZE),
                                math.floor((bottom + MARGIN) / SIZE) + 1,
                            ):
                                tiles[z, x, y].extend(lines)
    if not count or wanted and not sample:
        raise ValueError(f"Incomplete footprints ({count} buildings)")
    return tiles, count


def spans(rings, x=0, y=0):
    """Scan all directed edges at the centre of each integer row.

    A nonzero winding count covers overlapping buildings only once. Combine
    simultaneous edge events before identifying the start and end of spans.
    """
    starts = np.concatenate([r[:-1] for r in rings]) - [SIZE * x, SIZE * y]
    ends = np.concatenate([r[1:] for r in rings]) - [SIZE * x, SIZE * y]
    low = np.clip(np.minimum(starts[:, 1], ends[:, 1]), LOW, HIGH)
    high = np.clip(np.maximum(starts[:, 1], ends[:, 1]), LOW, HIGH)
    length = high - low
    if not np.any(length):
        return None
    ids = np.repeat(np.arange(len(length)), length)
    rows = (low - np.cumsum(length) + length)[ids] + np.arange(len(ids))
    dx, dy = (ends - starts)[ids].T
    left, top = starts[ids].T
    columns = np.floor(left + (rows + 0.5 - top) * dx / dy + 0.5).astype("i4")
    keys = (rows - LOW) * 8192 + np.clip(columns, LOW, HIGH) - LOW
    order = np.argsort(keys)
    keys = keys[order]
    unique = np.flatnonzero(np.r_[True, keys[1:] != keys[:-1]])
    delta = np.add.reduceat(np.sign(dy[order]), unique)
    winding = np.cumsum(delta)
    edges = keys[unique[(winding == 0) != (winding == delta)]]
    if not len(edges):
        return None
    pairs = edges.reshape(-1, 2)
    if winding[-1] or np.any(pairs[:, 0] // 8192 != pairs[:, 1] // 8192):
        raise ValueError("Unbalanced footprint")
    lines = pairs[:, 0] // 8192 + LOW
    counts = np.bincount(lines - lines[0])
    return (
        struct.pack(">hh", lines[0], lines[-1] + 1)
        + counts.astype(">u2").tobytes()
        + ((pairs % 8192) + LOW).astype(">i2").tobytes()
    )


def validate(raw):
    if not 10 <= len(raw) <= MAX_TILE:
        raise ValueError("Tile size")
    first, end = struct.unpack(">hh", raw[:4])
    if not LOW <= first < end <= HIGH:
        raise ValueError("Tile height")
    counts = np.frombuffer(raw, offset=4, dtype=">u2", count=end - first)
    data = np.frombuffer(raw, offset=4 + 2 * len(counts), dtype=">i2").reshape(-1, 2)
    if counts.sum() != len(data) or not counts[0] or not counts[-1]:
        raise ValueError("Missing spans")
    if np.any(data[:, 0] >= data[:, 1]) or data.min() < LOW or data.max() > HIGH:
        raise ValueError("Invalid span")
    same_row = np.ones(len(data), dtype=bool)
    same_row[np.cumsum(counts)[:-1]] = False
    if np.any((data[:-1, 1] >= data[1:, 0]) & same_row[1:]):
        raise ValueError("Unsorted spans")


def verify(file, expected=BUILDINGS):
    with file.open("rb") as src:
        magic, count, size, buildings = HEADER.unpack(src.read(HEADER.size))
        if (
            magic != b"PRIOHM01"
            or buildings != expected
            or not 1 <= count <= 4096
            or size != file.stat().st_size
            or size > MAX_FILE
        ):
            raise ValueError("Coverage header")
        seen = set()
        for z, x, y, reserved, offset, length, raw_size in ENTRY.iter_unpack(
            src.read(ENTRY.size * count)
        ):
            if (
                z not in (13, 14)
                or x >= 1 << z
                or y >= 1 << z
                or reserved
                or (z, x, y) in seen
                or offset != src.tell()
                or not 0 < raw_size <= MAX_TILE
                or not 0 < length <= MAX_TILE
            ):
                raise ValueError("Coverage index")
            seen.add((z, x, y))
            inflate = zlib.decompressobj()
            raw = inflate.decompress(src.read(length), raw_size + 1)
            if not inflate.eof or inflate.unused_data or len(raw) != raw_size:
                raise ValueError("Compressed tile")
            validate(raw)
        if len(seen) != count or src.tell() != size:
            raise ValueError("Unexpected coverage length")


def generate(output, databases, table=DEFAULT_TABLE, sample=False):
    tiles, count = cells(databases, table, sample)
    print("Footprints", count, "tiles", len(tiles))
    records = []
    peak = 0
    with tempfile.TemporaryDirectory(dir=output.parent) as temp:
        file = Path(temp) / "coverage.pc3"
        with file.open("wb") as target:
            target.seek(HEADER.size + len(tiles) * ENTRY.size)
            for key, rings in sorted(tiles.items()):
                z, x, y = key
                raw = spans(rings, x, y)
                if not raw:
                    raise ValueError(f"Empty tile {key}")
                peak = max(peak, len(raw))
                packed = zlib.compress(raw, 6)
                records.append(ENTRY.pack(z, x, y, 0, target.tell(), len(packed), len(raw)))
                target.write(packed)
            size = target.tell()
            target.seek(0)
            target.write(HEADER.pack(b"PRIOHM01", len(records), size, count))
            target.writelines(records)
        verify(file, count)
        with file.open("rb") as src:
            print("Total", size, "largest decoded tile", peak)
            print(hashlib.file_digest(src, "sha256").hexdigest(), " coverage.pc3")
        file.replace(output)


if __name__ == "__main__":
    cli = argparse.ArgumentParser(description=__doc__)
    cli.add_argument("output", type=Path)
    cli.add_argument("databases", nargs="+", type=Path)
    cli.add_argument("--table", type=Path, default=DEFAULT_TABLE)
    cli.add_argument("--sample", action="store_true", help="Allow incomplete development data")
    args = cli.parse_args()
    generate(args.output, args.databases, args.table, args.sample)

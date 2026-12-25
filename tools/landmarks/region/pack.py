"""Package geographic batches, an immediately drawable overview and detailed shards.

Only one spatial block is assembled in memory at a time. Raw PC3 vertices
remain centimetre positions plus flat RGB and the existing light byte.
"""

import argparse
import hashlib
import math
import sqlite3
import struct
import tempfile
import zlib
from collections import Counter, defaultdict
from contextlib import ExitStack
from dataclasses import dataclass
from pathlib import Path

import numpy as np

from region.extract import selection
from region.models import DEGREE, QUAD, VERTEX
from region.rank import read_only

HEADER = struct.Struct("<8sIIII")  # signature, batches, index bytes, detail shards, buildings
ENTRY = struct.Struct("<dd4f12I")
SHARD = struct.Struct("<8sII")
SHARD_BYTES = 32 * 1024**2
BATCH_BYTES = 900 * 1024
MAX_DETAIL = 4 * 1024**2
MAX_BLOCKS = 32_768
MAX_PAGES = 8
MAX_SHARDS = 64
DEFAULT_TABLE = Path(__file__).with_name("selection.tsv")


@dataclass(frozen=True)
class Unit:
    uid: str
    db: sqlite3.Connection
    lon: float
    lat: float
    rank: int
    cv: int
    ci: int
    lamps: int
    fv: int
    fi: int
    panels: int

    @property
    def size(self):
        return self.fv * 10 + self.fi * 2 + self.panels * 16


def collect(databases, table, sample=False):
    wanted = {
        r["id"]: (z, t, int(r["rank"]))
        for (z, t), rows in selection(table).items()
        for r in rows.values()
    }
    cells = defaultdict(list)
    for db in databases:
        for uid, zone, tile, bx, by, lon, lat, *counts in db.execute("""
            SELECT uid,zone,tile,bx,by,lon,lat,cv,ci,lamps,fv,fi,panels FROM models
        """):
            if uid not in wanted:
                raise ValueError(f"Unexpected or repeated building {uid}")
            a, t, rank = wanted.pop(uid)
            if (zone, tile) != (a, t):
                raise ValueError(f"Wrong tile for {uid}")
            cells[bx, by].append(Unit(uid, db, lon, lat, rank, *counts))
    if not cells or wanted and not sample:
        raise ValueError(f"Missing {len(wanted)} buildings")
    return cells


def unpack(unit):
    data = unit.db.execute("SELECT payload FROM models WHERE uid=?", (unit.uid,)).fetchone()[0]
    raw = zlib.decompress(data)
    offset = 0
    values = []
    for count, dtype in (
        (unit.cv, VERTEX),
        (unit.ci, "<u4"),
        (unit.lamps, VERTEX),
        (unit.fv, VERTEX),
        (unit.fi, "<u4"),
        (unit.panels, QUAD),
    ):
        array = np.frombuffer(raw, dtype=dtype, count=count, offset=offset).copy()
        offset += array.nbytes
        values.append(array)
    if offset != len(raw):
        raise ValueError(f"Bad mesh data for {unit.uid}")
    return values


def encode(group):
    """Rebase to a local origin. Split any batch that would overflow it."""
    lon = (max(u.lon for u in group) + min(u.lon for u in group)) / 2
    lat = (max(u.lat for u in group) + min(u.lat for u in group)) / 2
    scale = math.cos(math.radians(lat))
    totals = [
        sum(getattr(u, name) for u in group) for name in ("cv", "ci", "lamps", "fv", "fi", "panels")
    ]
    cv, ci, _, fv, fi, _ = totals
    if cv > 65535 or ci % 3 or fi % 3 or min(cv, ci, fv, fi) < 3:
        raise ValueError("Invalid vertex or index total")
    low = np.zeros(3, dtype=np.int64)
    high = np.zeros(3, dtype=np.int64)
    sections = [[] for _ in totals]
    offsets = [0, 0]
    for unit in group:
        dx = round((unit.lon - lon) * DEGREE * scale * 100)
        dy = round((unit.lat - lat) * DEGREE * 100)
        parts = unpack(unit)
        for i in (0, 2, 3, 5):
            if not len(parts[i]):
                continue
            cm = parts[i]["cm"]
            vertices = cm.reshape(-1, 3)
            shift = np.array([dx, dy, 0])
            low = np.minimum(low, vertices.min(axis=0) + shift)
            high = np.maximum(high, vertices.max(axis=0) + shift)
            if low.min() < -32767 or high.max() > 32767:
                if len(group) == 1:
                    raise ValueError(f"Cannot rebase {unit.uid} into signed centimetres")
                return None
            # A flattened diagonal may be a copy because each pair of
            # points is followed by four paint bytes. Write to the view.
            cm[:] = cm.astype("i4") + shift
        for index, j in enumerate((1, 4)):
            if np.max(parts[j]) >= len(parts[j - 1]):
                raise ValueError(f"Out-of-range index in {unit.uid}")
            parts[j] += offsets[index]
            offsets[index] += len(parts[j - 1])
        parts[1] = parts[1].astype("<u2")
        if fv <= 65535:
            parts[4] = parts[4].astype("<u2")
        for dst, array in zip(sections, parts, strict=True):
            dst.append(array.tobytes())
    east, north, _ = np.maximum(-low, high) / 100
    bounds = (lon, lat, east, north, high[2] / 100, low[2] / 100)
    coarse = b"".join(b"".join(sections[i]) for i in (0, 2, 1))
    detailed = b"".join(b"".join(sections[i]) for i in (3, 4, 5))
    if len(detailed) > MAX_DETAIL:
        raise ValueError(f"Oversize detail batch near {lon},{lat}")
    return bounds, totals, coarse, zlib.compress(detailed, 6)


def batches(units):
    """Split dense blocks on their longer axis, keeping each building whole."""
    if len(units) == 1 or (
        sum(u.fv for u in units) <= 65535 and sum(u.size for u in units) <= BATCH_BYTES
    ):
        result = encode(units)
        if result is not None:
            yield units, result
            return
    width = (max(u.lon for u in units) - min(u.lon for u in units)) * 0.595
    height = max(u.lat for u in units) - min(u.lat for u in units)
    ordered = sorted(units, key=lambda u: (u.lon if width >= height else u.lat, u.uid))
    half = len(units) // 2
    yield from batches(ordered[:half])
    yield from batches(ordered[half:])


class Shards:
    """Keep blocks whole and let the reader open each page independently."""

    def __init__(self, directory, prefix, magic, limit):
        self.directory = directory
        self.prefix = prefix
        self.magic = magic
        self.limit = limit
        self.stream = None
        self.count = 0
        self.bytes = 0

    def close(self):
        if self.stream is not None:
            self.stream.close()

    def append(self, data):
        if not 0 < len(data) <= SHARD_BYTES - SHARD.size:
            raise ValueError(f"Oversize {self.prefix} block")
        if self.stream is None or self.stream.tell() + len(data) > SHARD_BYTES:
            self.close()
            if self.count >= self.limit:
                raise ValueError(f"Too many {self.prefix} files")
            self.stream = (self.directory / f"{self.prefix}-{self.count:02}.pc3").open("wb")
            self.stream.write(SHARD.pack(self.magic, self.count, 0))
            self.bytes += SHARD.size
            self.count += 1
        start = self.stream.tell()
        self.stream.write(data)
        self.bytes += len(data)
        return self.count - 1, start


def write_blocks(directory, cells):
    entries = []
    count = 0
    sizes = Counter()
    pages = Shards(directory, "overview", b"PRIOHO01", MAX_PAGES)
    shards = Shards(directory, "detail", b"PRIOHD01", MAX_SHARDS)
    with ExitStack() as stack:
        stack.callback(pages.close)
        stack.callback(shards.close)
        for key in sorted(cells):
            for units, (bounds, totals, overview, detail) in batches(
                sorted(cells[key], key=lambda u: u.uid)
            ):
                page, pos = pages.append(overview)
                shard, start = shards.append(detail)
                entries.append(
                    (
                        *bounds,
                        len(units),
                        page * SHARD_BYTES + pos,
                        *totals,
                        shard,
                        start,
                        len(detail),
                        min(u.rank for u in units),
                    )
                )
                count += len(units)
                sizes.update(
                    dict(zip(("cv", "ci", "lamps", "fv", "fi", "panels"), totals, strict=True))
                )
        total = HEADER.size + len(entries) * ENTRY.size
        if not 0 < len(entries) <= MAX_BLOCKS:
            raise ValueError("Unexpected city pack size")
        with (directory / "blocks.pc3").open("wb") as target:
            target.write(HEADER.pack(b"PRIOHN02", len(entries), total, shards.count, count))
            for entry in entries:
                target.write(ENTRY.pack(*entry))
    print("Buildings", count, "batches", len(entries), "detail shards", shards.count)
    print("Overview pages", pages.count, "bytes", pages.bytes, "index", total)
    print("Geometry totals", dict(sizes))


def pack(databases, table, output, sample=False):
    if output.exists():
        raise FileExistsError(f"Package to a fresh directory, {output} already exists")
    output.parent.mkdir(exist_ok=True, parents=True)
    with tempfile.TemporaryDirectory(dir=output.parent) as temp, ExitStack() as stack:
        pending = Path(temp) / "blocks"
        pending.mkdir()
        sources = [db for db in map(read_only, databases)]
        for db in sources:
            stack.callback(db.close)
        cells = collect(sources, table, sample)
        write_blocks(pending, cells)
        size = 0
        with (pending / "blocks.sha256").open("w") as checks:
            for file in sorted(pending.glob("*.pc3")):
                with file.open("rb") as src:
                    digest = hashlib.file_digest(src, "sha256").hexdigest()
                print(digest, file.name, sep="  ", file=checks)
                size += file.stat().st_size
        print("Package bytes", size)
        pending.rename(output)


if __name__ == "__main__":
    cli = argparse.ArgumentParser(description=__doc__)
    cli.add_argument("output", type=Path)
    cli.add_argument("databases", nargs="+", type=Path)
    cli.add_argument("--table", type=Path, default=DEFAULT_TABLE)
    cli.add_argument("--sample", action="store_true", help="Allow incomplete development data")
    args = cli.parse_args()
    pack(args.databases, args.table, args.output, args.sample)

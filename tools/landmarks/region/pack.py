"""Package geographic batches, an immediately drawable overview and detailed shards.

Only one spatial block is assembled in memory at a time. Raw PC3 vertices
remain centimetre positions plus flat RGB and the existing light byte.
"""

import argparse
import hashlib
import math
import shutil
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

HEADER = struct.Struct("<8sIIII")  # signature, batches, total bytes, shard count, building count
ENTRY = struct.Struct("<dd4f12I")
SHARD = struct.Struct("<8sII")
SHARD_BYTES = 32 * 1024**2
BATCH_BYTES = 900 * 1024
MAX_DETAIL = 4 * 1024**2
MAX_BUFFER = 64 * 1024**2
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


def write_blocks(directory, cells):
    entries = []
    count = 0
    shards = 0
    sizes = Counter()
    compressed = None
    with ExitStack() as stack:
        raw = stack.enter_context(tempfile.TemporaryFile(dir=directory))
        for key in sorted(cells):
            for units, (bounds, totals, overview, detail) in batches(
                sorted(cells[key], key=lambda u: u.uid)
            ):
                if compressed is None or compressed.tell() + len(detail) > SHARD_BYTES:
                    if compressed is not None:
                        compressed.close()
                    compressed = stack.enter_context(
                        (directory / f"detail-{shards:02}.pc3").open("wb")
                    )
                    compressed.write(SHARD.pack(b"PRIOHD01", shards, 0))
                    shards += 1
                entries.append(
                    (
                        bounds,
                        len(units),
                        raw.tell(),
                        totals,
                        shards - 1,
                        compressed.tell(),
                        len(detail),
                        min(u.rank for u in units),
                    )
                )
                raw.write(overview)
                compressed.write(detail)
                count += len(units)
                sizes.update(
                    dict(zip(("cv", "ci", "lamps", "fv", "fi", "panels"), totals, strict=True))
                )
        start = HEADER.size + len(entries) * ENTRY.size
        total = start + raw.tell()
        if total > MAX_BUFFER or len(entries) > 20000 or shards > 64:
            raise ValueError("Unexpected city pack size")
        with (directory / "blocks.pc3").open("wb") as target:
            target.write(HEADER.pack(b"PRIOHN01", len(entries), total, shards, count))
            for bounds, n, offset, counts, part, begin, length, rank in entries:
                target.write(
                    ENTRY.pack(*bounds, n, start + offset, *counts, part, begin, length, rank)
                )
            raw.seek(0)
            shutil.copyfileobj(raw, target)
    print("Buildings", count, "batches", len(entries), "shards", shards, "overview bytes", total)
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

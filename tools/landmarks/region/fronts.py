"""Small ground-level wall index for the existing car headlight ray caster.

Keep the geographic endpoints and the near-ground opening heights. No vehicle
position is needed to build this file. At runtime a query touches only nearby
cells, without decoding meshes or consulting the map's replaced extrusions.
"""

import argparse
import hashlib
import math
import struct
import tempfile
from collections import defaultdict
from itertools import pairwise
from pathlib import Path

import numpy as np
from survey import TO_MAP

from region import BUILDINGS
from region.extract import cache_path, cached, selection
from region.pack import DEFAULT_TABLE

HEADER = struct.Struct(">8sIII")
CELL = struct.Struct(">HHII")
WALL = struct.Struct(">4hBB")
STEP = 20000  # 0.002 degrees
MAX_HEIGHT = 5.2
HALF_LENGTH = 50
LIMIT = 88 * 1024**2


def edges(ring):
    return zip(ring, ring[1:] + ring[:1], strict=True)


def walls(rings, datum):
    """Cut each vertical wall at opening jambs, respecting doors and passages."""
    if not rings or len(rings[0]) < 3:
        return
    outer = rings[0]
    if min(p[2] for p in outer) >= datum + MAX_HEIGHT:
        return
    a, b = max(edges(outer), key=lambda ab: math.dist(ab[0][:2], ab[1][:2]))
    length = math.dist(a[:2], b[:2])
    if length < 0.15:
        return
    ux, uy = (b[0] - a[0]) / length, (b[1] - a[1]) / length
    stations = set()
    lines = []
    for index, ring in enumerate(rings):
        points = []
        for x, y, z in ring:
            dx, dy = x - a[0], y - a[1]
            if abs(dx * uy - dy * ux) > 0.09:
                return  # Do not project a sloping roof or curved wall onto a line.
            u = round(dx * ux + dy * uy, 2)
            points.append((u, z - datum))
            stations.add(u)
        if index == 0:
            # Orient the segment so its right normal faces the street, as in survey.surface.
            forward = sum(x * v - y * u for (x, y), (u, v) in edges(points)) > 0
        lines.extend((x, z, u, v) for (x, z), (u, v) in edges(points) if x != u)
    ordered = sorted(stations)
    for left, right in pairwise(ordered):
        if right - left < 0.1:
            continue
        mid = (left + right) * 0.5
        crossings = []
        for x, z, u, v in lines:
            if min(x, u) < mid < max(x, u):
                slope = (v - z) / (u - x)
                crossings.append((z + slope * (mid - x), abs(slope * (mid - left))))
        crossings.sort()
        for (z0, dz), (z1, dh) in zip(crossings[::2], crossings[1::2]):
            low = max(0, round((z0 + dz) * 10))
            high = min(52, round((z1 - dh) * 10))
            if high <= low:
                continue
            n = math.ceil((right - left) / (2 * HALF_LENGTH))
            for i in range(n):
                x = left + i * (right - left) / n
                y = left + (i + 1) * (right - left) / n
                if not forward:
                    x, y = y, x
                yield a[0] + x * ux, a[1] + x * uy, a[0] + y * ux, a[1] + y * uy, low, high


def collect(inputs, table):
    cells = defaultdict(bytearray)
    count = 0
    represented = 0
    for (zone, tile), wanted in sorted(selection(table).items()):
        segments = []
        for data in cached(cache_path(inputs, zone, tile), wanted):
            n = len(segments)
            for surface in data["surfaces"]:
                if surface["kind"] == "wall":
                    segments.extend(walls(surface["rings"], data["base"]))
            represented += len(segments) > n
            count += 1
        if not segments:
            continue
        endpoints = np.asarray(segments)[:, :4].reshape(-1, 2)
        xy = np.column_stack(TO_MAP.transform(*endpoints.T))
        points = np.rint(xy * 10000000).astype("i4").reshape(-1, 4)
        for (x, y, u, v), (*_, base, top) in zip(points.tolist(), segments, strict=True):
            i, j = (x + u) // (2 * STEP), (y + v) // (2 * STEP)
            cells[i, j] += WALL.pack(
                x - i * STEP, y - j * STEP, u - i * STEP, v - j * STEP, base, top
            )
    print("Buildings", count, "with low walls", represented, "cells", len(cells))
    return cells, count


def verify(file, expected=BUILDINGS):
    with file.open("rb") as src:
        magic, count, size, buildings = HEADER.unpack(src.read(HEADER.size))
        if (
            magic != b"PRIOHW01"
            or not 1 <= count <= 65536
            or size != file.stat().st_size
            or size > LIMIT
            or buildings != expected
        ):
            raise ValueError("Invalid wall header")
        seen = set()
        for i, j, offset, n in CELL.iter_unpack(src.read(CELL.size * count)):
            if (i, j) in seen or offset != src.tell() or not 0 < n <= (size - offset) // WALL.size:
                raise ValueError("Invalid wall index")
            seen.add((i, j))
            for x, y, u, v, low, top in WALL.iter_unpack(src.read(n * WALL.size)):
                if not (0 <= x + u < 2 * STEP and 0 <= y + v < 2 * STEP and low < top <= 52):
                    raise ValueError("Invalid street wall")
                metres = math.hypot((u - x) * math.cos(math.radians(j * 0.002)), v - y) * 0.011132
                if not 0.07 < metres <= 2 * HALF_LENGTH + 0.5:
                    raise ValueError("Unexpected wall length")
        if len(seen) != count or size != src.tell():
            raise ValueError("Incomplete street walls")


def generate(output, inputs, table=DEFAULT_TABLE):
    cells, count = collect(inputs, table)
    with tempfile.TemporaryDirectory(dir=output.parent) as temp:
        file = Path(temp) / "fronts.pc3"
        index = []
        with file.open("wb") as target:
            target.seek(HEADER.size + len(cells) * CELL.size)
            for (i, j), raw in sorted(cells.items()):
                index.append(CELL.pack(i, j, target.tell(), len(raw) // WALL.size))
                target.write(raw)
            size = target.tell()
            target.seek(0)
            target.write(HEADER.pack(b"PRIOHW01", len(index), size, count))
            target.writelines(index)
        verify(file, count)
        with file.open("rb") as src:
            print("Total", size, "segments", sum(len(raw) // WALL.size for raw in cells.values()))
            print(hashlib.file_digest(src, "sha256").hexdigest(), " fronts.pc3")
        file.replace(output)


if __name__ == "__main__":
    cli = argparse.ArgumentParser(description=__doc__)
    cli.add_argument("inputs", type=Path)
    cli.add_argument("output", type=Path)
    cli.add_argument("--table", type=Path, default=DEFAULT_TABLE)
    args = cli.parse_args()
    generate(args.output, args.inputs, args.table)

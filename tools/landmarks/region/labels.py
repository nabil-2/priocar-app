"""Supplement the street-name collision points at tall survey rooflines."""

import argparse
import json
import math
import zlib
from collections import defaultdict
from contextlib import ExitStack
from pathlib import Path

import numpy as np
from label_clearance import ASSETS

from region.models import DEGREE, VERTEX
from region.pack import ENTRY, HEADER, MAX_BLOCKS, MAX_DETAIL, MAX_SHARDS

THRESHOLD_CM = 4000


def sample(vertices, lon, lat):
    """Keep the highest real vertex per 18 m cell, as in the original tour."""
    cells = {}
    tall = vertices["cm"][:, 2] >= THRESHOLD_CM
    for x, y, z in vertices["cm"][tall].tolist():
        key = round(x / 1800), round(y / 1800)
        if key not in cells or cells[key][2] < z:
            cells[key] = (x, y, z)
    cm = DEGREE * 100
    east = cm * math.cos(math.radians(lat))
    for x, y, z in cells.values():
        yield math.ceil(z / 500) * 5, [round(lon + x / east, 6), round(lat + y / cm, 6)]


def combined(directory, original=ASSETS / "clearance.json"):
    data = json.loads(original.read_text())
    levels = defaultdict(list)
    for feature in data["features"]:
        levels[feature["properties"]["render_height"]].extend(feature["geometry"]["coordinates"])
    with ExitStack() as stack:
        src = stack.enter_context((directory / "blocks.pc3").open("rb"))
        magic, count, size, shards, _ = HEADER.unpack(src.read(HEADER.size))
        if (
            magic != b"PRIOHN02"
            or not 1 <= count <= MAX_BLOCKS
            or not 1 <= shards <= MAX_SHARDS
            or size != HEADER.size + count * ENTRY.size
        ):
            raise ValueError("Invalid overview for street names")
        files = [
            stack.enter_context((directory / f"detail-{i:02}.pc3").open("rb"))
            for i in range(shards)
        ]
        for row in ENTRY.iter_unpack(src.read(ENTRY.size * count)):
            lon, lat, _, _, top, *_ = row
            if top * 100 < THRESHOLD_CM:
                continue
            vertices, _, _, shard, start, length, _ = row[-7:]
            if not 0 < vertices * 10 <= MAX_DETAIL or not 0 < length <= MAX_DETAIL + 65536:
                raise ValueError("Invalid roof block")
            file = files[shard]
            file.seek(start)
            prefix = zlib.decompressobj().decompress(file.read(length), vertices * 10)
            for height, point in sample(
                np.frombuffer(prefix, dtype=VERTEX, count=vertices), lon, lat
            ):
                levels[height].append(point)
    data["features"] = [
        {
            "type": "Feature",
            "properties": {"render_height": height},
            "geometry": {"type": "MultiPoint", "coordinates": points},
        }
        for height, points in sorted(levels.items())
    ]
    return json.dumps(data, separators=(",", ":")) + "\n"


if __name__ == "__main__":
    cli = argparse.ArgumentParser(description=__doc__)
    cli.add_argument("directory", type=Path)
    folder = cli.parse_args().directory
    output = combined(folder)
    (folder / "clearance.json").write_text(output)
    print("Combined street-name anchors", len(output), "bytes")

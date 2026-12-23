"""Generate sparse collision geometry for the MapLibre street name layout."""

from collections import defaultdict
from pathlib import Path
import json
import math
import struct

ASSETS = Path(__file__).resolve().parents[2] / "android/app/src/libre/assets/landmarks"


def clearance(blob):
    # For ordinary walls the app uses the vector building outlines. The
    # towers and rooflines of our own models can rise well above those.
    # Sample the tallest vertex in each ~18 m cell of the actual packed mesh.
    levels = defaultdict(list)
    magic, count, size = struct.unpack_from("<8sII", blob)
    assert magic == b"PRIOHH01" and size == len(blob)
    for i in range(count):
        lon, lat, _, _, _, _, n, _, _, start = struct.unpack_from("<ddffffIIII", blob, 16 + 48 * i)
        cm = 100 * 111319.49
        east = cm * math.cos(math.radians(lat))
        cells = {}
        for x, y, z in struct.iter_unpack("<hhh4x", blob[start : start + 10 * n]):
            if z < 2300:
                continue
            key = round(x / 1800), round(y / 1800)
            if key not in cells or cells[key][2] < z:
                cells[key] = (x, y, z)
        for x, y, z in cells.values():
            levels[math.ceil(z / 500) * 5].append(
                [round(lon + x / east, 6), round(lat + y / cm, 6)]
            )
    data = {
        "type": "FeatureCollection",
        "features": [
            {
                "type": "Feature",
                "properties": {"render_height": height},
                "geometry": {"type": "MultiPoint", "coordinates": points},
            }
            for height, points in sorted(levels.items())
        ],
    }
    return json.dumps(data, separators=(",", ":")) + "\n"


def write_clearance(assets):
    (assets / "clearance.json").write_text(clearance((assets / "hamburg.pc3").read_bytes()))


if __name__ == "__main__":
    write_clearance(ASSETS)

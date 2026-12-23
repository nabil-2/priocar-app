"""Pack centimetre positions and indexed flat colours into the offline map asset."""

import argparse
import importlib
import json
from pathlib import Path
import struct
import numpy as np
from mesh import Mesh

ROOT = Path(__file__).resolve().parents[2]
ASSETS = ROOT / "android/app/src/libre/assets/landmarks"
HEADER = struct.Struct("<8sII")
ENTRY = struct.Struct("<ddffffIIII")


def pack(m):
    # Coarse indices precede the detail pass, sharing vertices. Per-landmark
    # indices are 16 bits. Split very large landmarks between triangles.
    p, colors = m.arrays()
    pts = np.rint(p * 100)
    assert np.abs(pts).max() <= 32767
    lo = p.min(axis=(0, 1))
    hi = p.max(axis=(0, 1))
    # Resolve equal positions with different materials as separate vertices.
    # np.unique sorts byte strings. Restore insertion order for bit-for-bit
    # compatibility with the earlier streaming encoder.
    raw = np.empty((len(pts), 3, 10), dtype="u1")
    raw[:, :, :6] = pts.astype("<i2").view("u1")
    raw[:, :, 6:] = colors[:, None, :]
    packed = raw.view("V10").reshape(-1)
    first = 0
    while first < len(packed):
        chunk = packed[first:]
        _, starts, inverse = np.unique(chunk, return_index=True, return_inverse=True)
        order = np.argsort(starts)
        if len(order) > 65535:
            # Keep entire triangles in each batch, never split a face.
            end = (starts[order[65535]] // 3) * 3
            chunk = chunk[:end]
            order = order[starts[order] < end]
        table = np.empty(len(starts), dtype="<u2")
        table[order] = np.arange(len(order), dtype="<u2")
        indices = table[inverse.reshape(-1)[: len(chunk)]]
        body = chunk[starts[order]].tobytes() + indices.tobytes()
        coarse = max(0, min(m.coarse * 3 - first, len(indices)))
        yield (
            m.lon,
            m.lat,
            *np.maximum(abs(lo), abs(hi)),
            float(lo[2]),
            len(order),
            coarse,
            len(indices),
        ), body
        first += len(indices)


def write(models, assets):
    assets.mkdir(exist_ok=True, parents=True)
    records = []
    for name, m in models.items():
        records.extend(pack(m))
        print(f"{name:30} {len(m.arrays()[0]):6d} tris")
    offset = HEADER.size + ENTRY.size * len(records)
    index = bytearray()
    for fields, body in records:
        index.extend(ENTRY.pack(*fields, offset))
        offset += len(body)
    with (assets / "hamburg.pc3").open("wb") as out:
        out.write(HEADER.pack(b"PRIOHH01", len(records), offset))
        out.write(index)
        for _, body in records:
            out.write(body)
    print(f"{len(models)} landmarks, {len(records)} batches, {offset:,} bytes")
    from label_clearance import write_clearance

    write_clearance(assets)


if __name__ == "__main__":
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("survey", type=Path)
    parser.add_argument("osm", type=Path)
    parser.add_argument("--assets", type=Path, default=ASSETS)
    parser.add_argument("--tour", type=Path, default=ROOT / "assets/hamburg.json")
    parser.add_argument("--modules", nargs="*", default=["icons", "signature", "neuwerk"])
    parser.add_argument(
        "--workers", type=int, default=1, help="parallel survey and footprint workers"
    )
    args = parser.parse_args()
    if args.workers < 1:
        parser.error("--workers must be positive")
    from survey import load

    models = load(args.survey, args.workers)
    for module in args.modules:
        for name, build in importlib.import_module(module).MODELS.items():
            assert name not in models
            models[name] = m = Mesh()
            build(m)
            m.freeze()
    write(models, args.assets)
    from tour import catalog

    catalog(models, args.tour)
    from mask import mask

    mask(models, args.osm, args.assets, args.workers)

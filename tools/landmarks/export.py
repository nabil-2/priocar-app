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
    verts = {}
    indices = []
    coarse = 0

    def block():
        body = b"".join(verts) + np.asarray(indices, dtype="<u2").tobytes()
        return (
            m.lon,
            m.lat,
            *np.maximum(abs(lo), abs(hi)),
            float(lo[2]),
            len(verts),
            coarse,
            len(indices),
        ), body

    for ix in sorted(range(len(m.tris)), key=lambda i: m.tris[i][-1]):
        if len(verts) > 65532:
            yield block()
            indices.clear()
            verts.clear()
            coarse = 0
        for xyz in pts[ix]:
            key = struct.pack("<hhhBBBB", *map(int, xyz), *colors[ix])
            indices.append(verts.setdefault(key, len(verts)))
        if not m.tris[ix][-1]:
            coarse += 3
    if indices:
        yield block()


def write(models, assets):
    assets.mkdir(exist_ok=True, parents=True)
    records = []
    for name, m in models.items():
        records.extend(pack(m))
        print(f"{name:30} {len(m.tris):6d} tris")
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
    parser.add_argument("--modules", nargs="*", default=["icons", "signature"])
    args = parser.parse_args()
    from survey import load

    models = load(args.survey)
    for module in args.modules:
        for name, build in importlib.import_module(module).MODELS.items():
            assert name not in models
            models[name] = m = Mesh()
            build(m)
    write(models, args.assets)
    from tour import catalog

    catalog(models, args.tour)
    from mask import mask

    mask(models, args.osm, args.assets)

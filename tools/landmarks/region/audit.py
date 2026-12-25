"""Read back every installed survey batch, including compressed panels and indices."""

import argparse
import hashlib
import zlib
from collections import Counter
from contextlib import ExitStack
from pathlib import Path

import numpy as np

from region import coverage, fronts, labels
from region.models import QUAD, VERTEX
from region.pack import ENTRY, HEADER, MAX_BUFFER, MAX_DETAIL, SHARD, SHARD_BYTES


def require(condition, label):
    if not condition:
        raise ValueError(label)


def verify_files(directory):
    expected = {p.name for p in directory.glob("*.pc3")}
    for line in (directory / "blocks.sha256").read_text().splitlines():
        digest, name = line.split()
        require(name in expected, f"Extra or duplicate checksum for {name}")
        expected.remove(name)
        with (directory / name).open("rb") as file:
            require(
                hashlib.file_digest(file, "sha256").hexdigest() == digest, f"Hash mismatch {name}"
            )
    require(not expected, f"Unchecked files {expected}")


def check_positions(points, box):
    if not len(points):
        return
    xyz = points["cm"].reshape(-1, 3)
    east, north, top, bottom = box
    lo = np.rint(np.array([-east, -north, bottom]) * 100)
    hi = np.rint(np.array([east, north, top]) * 100)
    require(np.all(xyz.min(axis=0) >= lo) and np.all(xyz.max(axis=0) <= hi), "Culling bounds")
    require(points["paint"][:, 3].max() <= 1, "Unknown lighting code")


def check_triangles(vertices, indices):
    require(len(indices) % 3 == 0 and len(indices) >= 3, "Incomplete triangle")
    require(indices.max() < len(vertices), "Out of bounds index")
    require(vertices["cm"][:, 2].max() > 0, "Empty silhouette")
    a, b, c = vertices["cm"][indices].astype("i8").reshape(-1, 3, 3).transpose(1, 0, 2)
    require(np.all(np.any(np.cross(b - a, c - a), axis=1)), "Collapsed geometry")


def inspect(directory, expected=50000, installed=False):
    verify_files(directory)
    if installed:
        coverage.verify(directory / "coverage.pc3", expected)
        fronts.verify(directory / "fronts.pc3", expected)
    total = Counter()
    seen_rank = set()
    with ExitStack() as stack:
        file = stack.enter_context((directory / "blocks.pc3").open("rb"))
        magic, count, size, parts, buildings = HEADER.unpack(file.read(HEADER.size))
        require(magic == b"PRIOHN01" and buildings == expected, "Wrong release")
        require(0 < count <= 20000 and 0 < parts <= 64 and size <= MAX_BUFFER, "Index limits")
        if installed:
            names = {"coverage.pc3", "fronts.pc3", "blocks.pc3"}
            names.update(f"detail-{part:02}.pc3" for part in range(parts))
            require(names == {p.name for p in directory.glob("*.pc3")}, "Unexpected asset set")
        index = file.read(count * ENTRY.size)
        resources = []
        for number in range(parts):
            path = directory / f"detail-{number:02}.pc3"
            require(path.stat().st_size <= SHARD_BYTES, "Oversize shard")
            shard = stack.enter_context(path.open("rb"))
            require(SHARD.unpack(shard.read(SHARD.size)) == (b"PRIOHD01", number, 0), "Shard order")
            resources.append(shard)
        for record in ENTRY.iter_unpack(index):
            (
                lon,
                lat,
                east,
                north,
                top,
                bottom,
                n,
                pos,
                cv,
                ci,
                lamps,
                fv,
                fi,
                panels,
                part,
                start,
                length,
                rank,
            ) = record
            require(9.6 < lon < 10.4 and 53.38 < lat < 53.8, "Unexpected location")
            require(0 < east < 328 and 0 < north < 328 and 0 <= bottom < top < 300, "Extent")
            require(0 < n <= 1024 and 0 < rank <= 50000 and rank not in seen_rank, "Batch identity")
            seen_rank.add(rank)
            require(pos == file.tell() and 0 < cv <= 65535 and 0 < fv, "Overview offset")
            box = (east, north, top, bottom)
            points = np.frombuffer(file.read((cv + lamps) * 10), dtype=VERTEX)
            check_positions(points, box)
            require(np.all(points["paint"][cv:, 3] == 1), "Dim light in night pass")
            check_triangles(points[:cv], np.frombuffer(file.read(ci * 2), dtype="<u2"))
            shard = resources[part]
            expected_size = fv * 10 + fi * (2 if fv <= 65535 else 4) + panels * 16
            require(shard.tell() == start and expected_size <= MAX_DETAIL, "Detail range")
            inflate = zlib.decompressobj()
            raw = inflate.decompress(shard.read(length), expected_size + 1)
            require(
                inflate.eof and not inflate.unused_data and len(raw) == expected_size, "Detail size"
            )
            walls = np.frombuffer(raw, dtype=VERTEX, count=fv)
            elements = np.frombuffer(
                raw, offset=fv * 10, count=fi, dtype="<u2" if fv <= 65535 else "<u4"
            )
            panes = np.frombuffer(raw, offset=fv * 10 + elements.nbytes, dtype=QUAD, count=panels)
            check_positions(walls, box)
            check_positions(panes, box)
            check_triangles(walls, elements)
            if panels:
                a, b = panes["cm"].transpose(1, 0, 2)
                require(
                    np.all(np.any(a[:, :2] != b[:, :2], axis=1) & (a[:, 2] != b[:, 2])),
                    "Empty pane",
                )
            total.update(
                {
                    "batches": 1,
                    "buildings": n,
                    "overview_triangles": ci // 3,
                    "triangles": fi // 3,
                    "quads": panels,
                    "lights": lamps,
                    "lit_quads": int(panes["paint"][:, 3].sum()),
                }
            )
        require(file.tell() == size and not file.read(1), "Trailing data in overview")
        for shard in resources:
            require(shard.tell() > SHARD.size and not shard.read(1), "Empty or trailing detail")
        require(total["buildings"] == expected and total["batches"] == count, "Incomplete city")
    if installed:
        require(
            (directory / "clearance.json").read_text() == labels.combined(directory),
            "Mismatched street-name anchors",
        )
    return dict(total)


if __name__ == "__main__":
    cli = argparse.ArgumentParser(description=__doc__)
    cli.add_argument("directory", type=Path)
    cli.add_argument("--expected", type=int, default=50000)
    cli.add_argument(
        "--installed", action="store_true", help="Also require masks and light geometry"
    )
    args = cli.parse_args()
    print(inspect(args.directory, args.expected, args.installed))

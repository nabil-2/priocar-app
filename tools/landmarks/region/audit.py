"""Read back every installed survey batch, including compressed panels and indices."""

import argparse
import csv
import hashlib
import zlib
from collections import Counter
from contextlib import ExitStack
from pathlib import Path

import numpy as np

from region import BUILDINGS, coverage, fronts, labels
from region.models import QUAD, VERTEX
from region.pack import (
    ENTRY,
    HEADER,
    MAX_BLOCKS,
    MAX_DETAIL,
    MAX_PAGES,
    MAX_SHARDS,
    SHARD,
    SHARD_BYTES,
)


def require(condition, label):
    if not condition:
        raise ValueError(label)


def verify_extension(previous, current, retained=50_000, expected=BUILDINGS):
    """Compare survey identities even when a reserved local leader changed rank."""

    def objects(path):
        used = set()
        with path.open(newline="") as src:
            for record in csv.DictReader(src, delimiter="\t"):
                uid = record["id"]
                require(uid and uid not in used, f"Repeated or empty building ID {uid}")
                used.add(uid)
                yield uid, tuple(record[k] for k in ("zone", "tile", "ordinal", "family", "cues"))

    pending = dict(objects(previous))
    require(len(pending) == retained, "Unexpected previous selection size")
    added = 0
    for uid, source in objects(current):
        if uid in pending:
            require(pending.pop(uid) == source, f"Changed source or facade for {uid}")
        else:
            added += 1
    require(not pending, f"Missing {len(pending)} previous buildings")
    require(retained + added == expected, "Unexpected selection size")
    return {"retained": retained, "added": added}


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


def inspect(directory, expected=BUILDINGS, installed=False):
    verify_files(directory)
    if installed:
        coverage.verify(directory / "coverage.pc3", expected)
        fronts.verify(directory / "fronts.pc3", expected)
    total = Counter()
    seen_rank = set()
    with ExitStack() as stack:
        file = stack.enter_context((directory / "blocks.pc3").open("rb"))
        magic, count, size, parts, buildings = HEADER.unpack(file.read(HEADER.size))
        require(magic == b"PRIOHN02" and buildings == expected, "Wrong release")
        require(0 < count <= MAX_BLOCKS and 0 < parts <= MAX_SHARDS, "Index limits")
        require(size == HEADER.size + count * ENTRY.size, "Wrong index length")
        index = file.read(count * ENTRY.size)
        require(file.tell() == size and not file.read(1), "Truncated or trailing index")
        resources = []
        page = None
        page_id = -1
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
            require(
                0 < n <= 1024 and 0 < rank <= BUILDINGS and rank not in seen_rank, "Batch identity"
            )
            seen_rank.add(rank)
            require(0 < cv <= 65535 and 0 < fv and part < parts, "Block counts")
            length_coarse = (cv + lamps) * 10 + ci * 2
            require(0 < length_coarse <= SHARD_BYTES - SHARD.size, "Overview size")
            if page is None or page.tell() + length_coarse > SHARD_BYTES:
                if page is not None:
                    require(not page.read(1), "Trailing data in page")
                page_id += 1
                require(page_id < MAX_PAGES, "Too many overview pages")
                page = stack.enter_context((directory / f"overview-{page_id:02}.pc3").open("rb"))
                require(
                    SHARD.unpack(page.read(SHARD.size)) == (b"PRIOHO01", page_id, 0), "Page order"
                )
            require(pos == page_id * SHARD_BYTES + page.tell(), "Overview offset")
            box = (east, north, top, bottom)
            data = page.read(length_coarse)
            require(len(data) == length_coarse, "Truncated overview")
            points = np.frombuffer(data, dtype=VERTEX, count=cv + lamps)
            check_positions(points, box)
            require(np.all(points["paint"][cv:, 3] == 1), "Dim light in night pass")
            check_triangles(points[:cv], np.frombuffer(data, dtype="<u2", offset=points.nbytes))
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
        require(not page.read(1), "Trailing data in overview")
        if installed:
            names = {"coverage.pc3", "fronts.pc3", "blocks.pc3"}
            names.update(f"detail-{i:02}.pc3" for i in range(parts))
            names.update(f"overview-{i:02}.pc3" for i in range(page_id + 1))
            require(names == {p.name for p in directory.glob("*.pc3")}, "Unexpected asset set")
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
    cli.add_argument("--expected", type=int, default=BUILDINGS)
    cli.add_argument(
        "--previous", type=Path, help="Also verify the extension of the original 50,000 selections"
    )
    cli.add_argument(
        "--installed", action="store_true", help="Also require masks and light geometry"
    )
    args = cli.parse_args()
    if args.previous:
        print(verify_extension(args.previous, Path(__file__).with_name("selection.tsv")))
    print(inspect(args.directory, args.expected, args.installed))

#!/usr/bin/env python3
"""Verify the bundled PrioCar data against this checkout, without unpacking either APK."""

import argparse
import json
from pathlib import Path
import struct
from zipfile import BadZipFile, ZIP_STORED, ZipFile


ROOT = Path(__file__).resolve().parents[1]
REGION = "assets/landmarks/region/"


def sources(root):
    android = root / "android/app/src"
    libre = android / "libre/assets"
    tour = libre / "landmarks/hamburg.pc3"
    with tour.open("rb") as stream:
        magic, count, size = struct.unpack("<8sII", stream.read(16))
    stops = json.loads((root / "assets/hamburg.json").read_text(encoding="utf-8"))
    if magic != b"PRIOHH01" or size != tour.stat().st_size or count != 520 or len(stops) != count:
        raise ValueError("Expected the original 520 Hamburg models and tour stops")

    blocks = libre / "landmarks/region/blocks.pc3"
    with blocks.open("rb") as stream:
        magic, entries, size, shards, total = struct.unpack("<8sIIII", stream.read(24))
        if (
            magic != b"PRIOHN02" or size != blocks.stat().st_size or not 1 <= entries <= 32_768
            or size != 24 + 80 * entries or total != 250_000 or not 1 <= shards <= 64
        ):
            raise ValueError("Expected the Hamburg region pack with 250,000 additional buildings")
        pages = set()
        represented = 0
        for row in struct.iter_unpack("<dd4f12I", stream.read()):
            represented += row[6]
            pages.add(row[7] // (32 * 1024**2))
        if represented != total:
            raise ValueError(f"Region blocks contain {represented} of {total} buildings")
        if len(pages) > 8 or pages != set(range(len(pages))):
            raise ValueError("Unexpected overview page numbers")
    required = ["blocks.pc3", "coverage.pc3", "fronts.pc3", "clearance.json", "blocks.sha256"]
    required.extend(f"overview-{i:02}.pc3" for i in pages)
    required.extend(f"detail-{i:02}.pc3" for i in range(shards))
    staged = {path.name for path in blocks.parent.iterdir() if path.is_file()}
    if set(required) != staged:
        raise ValueError(f"Unexpected or missing region source: {min(set(required) ^ staged)}")

    files = {}
    for directory, prefix in [
        (libre, "assets/"),
        (android / "main/assets", "assets/"),
        (root / "assets", "assets/flutter_assets/assets/"),
    ]:
        for path in directory.rglob("*"):
            if path.is_file():
                files[prefix + path.relative_to(directory).as_posix()] = path
    return files


def verify(path, files, full):
    with ZipFile(path) as apk:
        names = set(apk.namelist())
        if len(names) != len(apk.infolist()):
            raise ValueError(f"{path}: duplicate ZIP entries")
        region = {name for name in names if name.startswith(REGION)}
        expected = {name for name in files if name.startswith(REGION)} if full else set()
        if region != expected:
            raise ValueError(f"{path}: unexpected or missing region asset: {min(region ^ expected)}")
        for item in [
            "AndroidManifest.xml", "assets/brouter/car-vario.brf", "assets/brouter/lookups.dat"
        ]:
            if item not in names or not apk.getinfo(item).file_size:
                raise ValueError(f"{path}: missing or empty {item}")
        for name, source in files.items():
            if not full and name.startswith(REGION):
                continue
            if name not in names:
                raise ValueError(f"{path}: missing {name}")
            entry = apk.getinfo(name)
            # Native mapping requires a direct file descriptor inside the APK.
            if name.endswith(".pc3") and entry.compress_type != ZIP_STORED:
                raise ValueError(f"{path}: {name} must be stored uncompressed")
            if entry.file_size != source.stat().st_size:
                raise ValueError(f"{path}: size differs from source for {name}")
            with apk.open(entry) as actual, source.open("rb") as original:
                while chunk := original.read(1024 * 1024):
                    if actual.read(len(chunk)) != chunk:
                        raise ValueError(f"{path}: content differs from source for {name}")
        return sum(apk.getinfo(name).compress_size for name in region)


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("lite", type=Path, metavar="LITE.apk")
    parser.add_argument("full", type=Path, metavar="FULL.apk")
    args = parser.parse_args()
    try:
        files = sources(ROOT)
        verify(args.lite, files, full=False)
        region = verify(args.full, files, full=True)
        lite, full = args.lite.stat().st_size, args.full.stat().st_size
    except (OSError, ValueError, BadZipFile, struct.error) as error:
        parser.error(str(error))
    print(f"Lite: {lite:,} bytes, 520 original models")
    print(f"Full: {full:,} bytes, 520 original models + 250,000 buildings")
    print(f"Region payload: {region:,} bytes. APK size difference: {full - lite:,} bytes.")


if __name__ == "__main__":
    main()

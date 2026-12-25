"""Read the selected CityGML objects and sample their photographed colours.

The cache is a set of independently replaceable compressed JSONL files, one
per survey tile. Only the derived measurements and colours leave the reader.
"""

import argparse
import csv
import gc
import gzip
import json
import multiprocessing
import sys
import time
import zlib
from collections import defaultdict
from pathlib import Path

from city import APP, BLDG, GML, ID, describe, outline, surface_color
from city_zip import RELEASES
from PIL import Image

from region.survey_source import LocalSurvey

CACHE_FORMAT = 2


def remove_detached_installations(node, footprint):
    """Keep the entire building, dropping only disconnected exterior accessories.

    A few source records link to installations on a different property, e.g.
    the four walls of a 0.5 m shaft over 1 km from DEHHALKAn0000j4t. Consider
    each complete installation, not individual vertices or building parts.
    Keep even long overhangs if any of their bounds approach the building.
    """
    installations = list(node.iter(BLDG + "outerBuildingInstallation"))
    if not installations:
        return 0
    x0, y0, x1, y1 = footprint.bounds
    removed = 0
    for item in installations:
        points = [
            tuple(map(float, pos.text.split())) for pos in item.iter(GML + "posList") if pos.text
        ]
        xx = [x for part in points for x in part[::3]]
        yy = [y for part in points for y in part[1::3]]
        if not xx or not yy:
            continue
        if max(x0 - max(xx), min(xx) - x1, y0 - max(yy), min(yy) - y1) > 80:
            item.getparent().remove(item)
            removed += 1
    return removed


def selection(path):
    tiles = defaultdict(dict)
    seen = set()
    with path.open(newline="") as src:
        for record in csv.DictReader(src, delimiter="\t"):
            key = int(record["zone"]), int(record["tile"])
            ordinal = int(record["ordinal"])
            uid = record["id"]
            if ordinal in tiles[key] or not uid or uid in seen:
                raise ValueError(f"Duplicate survey object {key} {ordinal} {uid}")
            seen.add(uid)
            tiles[key][ordinal] = record
    if not seen:
        raise ValueError("Empty selection")
    return tiles


def palette(node, archive, tile):
    """Reuse the landmark builder's UV masks and median, including inner rings."""
    samples = {}
    for texture in node.iter(APP + "ParameterizedTexture"):
        name = texture.findtext(APP + "imageURI", "").replace("\\", "/")
        with (
            archive.photo(f"{tile}/{name}") as source,
            Image.open(source, formats=("JPEG",)) as photo,
        ):
            # Decode particularly large oblique atlases at a native JPEG
            # reduction factor. Texture coordinates are normalised.
            photo.draft("RGB", (1920, 1920))
            if photo.width * photo.height > 32_000_000:
                raise ValueError(f"Unexpected atlas size {tile}/{name} {photo.size}")
            with photo.convert("RGB") as image:
                for target in texture.iter(APP + "target"):
                    colour = surface_color(image, target)
                    if colour:
                        samples[target.get("uri").removeprefix("#")] = colour
    return samples


def cache_path(directory, zone, tile):
    return directory / f"{zone}-{tile}.jsonl.gz"


def cached(file, wanted, crc=None):
    """Validate identities and the gzip footer even on a resumed run."""
    ids = {r["id"] for r in wanted.values()}
    with gzip.open(file, "rt", encoding="utf-8") as src:
        header = json.loads(src.readline())
        if header["format"] != CACHE_FORMAT or crc is not None and header["crc"] != crc:
            raise ValueError(f"Stale geometry in {file}")
        for line in src:
            record = json.loads(line)
            if record["id"] not in ids or not record["surfaces"]:
                raise ValueError(f"Unexpected object in {file}")
            ids.remove(record["id"])
            yield record
    if ids:
        raise ValueError(f"Missing {len(ids)} objects in {file}")


def extract_tile(archive, tile, wanted, output):
    crc = archive.index.getinfo(f"{tile}/{tile}.gml").CRC
    if output.exists():
        try:
            if sum(1 for _ in cached(output, wanted, crc)) == len(wanted):
                return False
        except (ValueError, KeyError, OSError, EOFError, zlib.error):
            pass
    path = Path(str(archive.area)) / str(tile) / f"{tile}.gml"
    temp = output.with_suffix(output.suffix + ".partial")
    with (
        temp.open("wb") as file,
        gzip.GzipFile(filename="", fileobj=file, mode="wb", compresslevel=2, mtime=0) as out,
    ):
        out.write((json.dumps({"format": CACHE_FORMAT, "crc": crc}) + "\n").encode())
        found = 0
        for ordinal, node in enumerate(archive.buildings(tile)):
            if ordinal not in wanted:
                continue
            uid = node.get(ID)
            if wanted[ordinal]["id"] != uid:
                raise ValueError(
                    f"Wrong release or changed order at {path}, object {ordinal}: {uid}"
                )
            footprint = outline(node)
            detached = remove_detached_installations(node, footprint)
            if detached:
                print(f"{uid}: removed {detached} remote installations", flush=True)
            data = describe(
                path, node, footprint, detail=True, palette=palette(node, archive, tile)
            )
            del data["name"]
            if not data["surfaces"]:
                raise ValueError(f"Missing faces for {uid}")
            out.write((json.dumps(data, separators=(",", ":"), allow_nan=False) + "\n").encode())
            found += 1
            if found % 80 == 0:
                gc.collect()
        if found != len(wanted):
            raise ValueError(f"Missing objects in {path}")
    temp.replace(output)
    return True


def isolated_tile(archive, tile, wanted, file):
    # Each child inherits the immutable ZIP directory, but needs its own
    # file cursor. No shared seeks, and no repeated scan of 190k entries.
    archive.stream.close()
    with archive.path.open("rb") as stream:
        archive.stream = stream
        extract_tile(archive, tile, wanted, file)


def extract(source, table, directory, zones, isolate=False):
    start = time.monotonic()
    tiles = selection(table)
    worker = multiprocessing.get_context("fork") if isolate else None
    directory.mkdir(exist_ok=True, parents=True)
    for zone in zones:
        done = 0
        with LocalSurvey(source, zone) as archive:
            selected = sorted((t, v) for (a, t), v in tiles.items() if a == zone)
            for i, (tile, wanted) in enumerate(selected, 1):
                file = cache_path(directory, zone, tile)
                if worker:
                    # The XML/JPEG libraries retain native allocations with
                    # varied sizes. Return all of them at the tile boundary.
                    task = worker.Process(target=isolated_tile, args=(archive, tile, wanted, file))
                    task.start()
                    task.join()
                    if task.exitcode:
                        raise RuntimeError(f"Failed tile {zone}/{tile}, exit {task.exitcode}")
                    task.close()
                else:
                    extract_tile(archive, tile, wanted, file)
                    gc.collect()
                done += len(wanted)
                print(
                    f"{zone}/{tile}  {i}/{len(selected)} tiles  {done} objects  "
                    f"{time.monotonic() - start:.1f} s",
                    flush=True,
                )
    print("Validated zones", zones)


if __name__ == "__main__":
    cli = argparse.ArgumentParser(description=__doc__)
    cli.add_argument("source", type=Path)
    cli.add_argument("table", type=Path)
    cli.add_argument("output", type=Path)
    cli.add_argument(
        "--isolate-tiles",
        action=argparse.BooleanOptionalAction,
        default=sys.platform == "linux",
        help="Retire the single reader after each tile on systems with fork (default on Linux)",
    )
    cli.add_argument(
        "--areas", nargs="+", type=int, choices=sorted(RELEASES), default=sorted(RELEASES)
    )
    args = cli.parse_args()
    extract(args.source, args.table, args.output, args.areas, args.isolate_tiles)

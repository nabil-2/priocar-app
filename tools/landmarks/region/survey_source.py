"""Stream the five local LGV archives without expanding them onto disk.

Reuses the original landmark builder's survey reader and colour sampling.
Every XML member or JPEG is size and CRC checked. Database commits are per
survey tile, so an interrupted run resumes at the first incomplete tile.
"""

import argparse
import gc
import io
import math
import re
import sqlite3
import struct
import time
import zipfile
import zlib
from pathlib import Path

import inflate64
from city import APP, BLDG, GEN, GML, ID, outline
from city_zip import RELEASES
from lxml import etree


class LocalSurvey:
    def __init__(self, source, area):
        self.area = area
        self.path = source / f"LoD3-HH_Area{area}_{RELEASES[area]}.zip"
        self.index = zipfile.ZipFile(self.path)
        self.stream = self.path.open("rb")
        self.tiles = sorted(
            int(m[1])
            for name in self.index.NameToInfo
            if (m := re.fullmatch(r"(\d{4})/\1\.gml", name))
        )
        if not self.tiles:
            raise ValueError(f"No Hamburg survey tiles in {self.path}")

    def __enter__(self):
        return self

    def __exit__(self, *exc):
        self.stream.close()
        self.index.close()
        self.index = None  # Release the directory before opening the next archive.

    def chunks(self, name):
        info = self.index.getinfo(name)
        limit = 16_000_000 if name.endswith(".jpg") else 200_000_000
        if info.file_size > limit or info.flag_bits & 1:
            raise ValueError(f"Unexpected member {name}")
        # A JPEG lookup can interleave with XML decompression. Each iterator
        # keeps its own logical cursor, independent of the shared file handle.
        f = self.stream
        f.seek(info.header_offset)
        header = f.read(30)
        n, extra = struct.unpack_from("<HH", header, 26)
        if header[:4] != b"PK\x03\x04" or f.read(n) != name.encode("ascii"):
            raise ValueError(f"Header mismatch for {name}")
        offset = f.tell() + extra
        if info.compress_type == 9:
            decode = inflate64.Inflater().inflate
        elif info.compress_type == zipfile.ZIP_DEFLATED:
            decode = zlib.decompressobj(-15).decompress
        elif info.compress_type == zipfile.ZIP_STORED:
            decode = bytes
        else:
            raise ValueError(f"Unsupported member {name}")
        crc = length = 0
        remaining = info.compress_size
        while remaining:
            f.seek(offset)
            data = f.read(min(16384, remaining))
            if not data:
                raise EOFError(f"Incomplete member {name}")
            offset += len(data)
            remaining -= len(data)
            chunk = decode(data)
            length += len(chunk)
            if length > info.file_size:
                raise ValueError(f"Oversize member {name}")
            crc = zlib.crc32(chunk, crc)
            if chunk:
                yield chunk
        if length != info.file_size or crc != info.CRC:
            raise ValueError(f"Bad CRC or size for {name}")

    def photo(self, name):
        # Older Area 2 tiles use numbered CityGRID photo atlases.
        if not re.fullmatch(r"(\d{4})/images/(?:[0-9a-fA-F-]+|\1 Prepare4CityGML\d+)\.jpg", name):
            raise ValueError(f"Invalid image reference {name}")
        return io.BytesIO(b"".join(self.chunks(name)))

    def buildings(self, tile):
        tag = BLDG + "Building"
        parser = etree.XMLPullParser(
            events=("end",), tag=tag, no_network=True, resolve_entities=False, load_dtd=False
        )
        for block in self.chunks(f"{tile}/{tile}.gml"):
            parser.feed(block)
            for _, node in parser.read_events():
                yield node
                node.clear()
                parent = node.getparent()
                while parent.getprevious() is not None:
                    del parent.getparent()[0]
        parser.close().clear()


def metadata(node):
    """Use only the footprint and upper envelope for ranking, never parts."""
    unit = node.get(ID)
    shape = outline(node)
    if not unit or shape is None or shape.is_empty:
        return None
    area = shape.area
    if not (math.isfinite(area) and area > 0):
        return None
    z0 = node.findtext(f"{GEN}doubleAttribute[@name='Grundhöhe NN']/{GEN}value")
    if z0 is None:
        z0 = min(
            (
                float(p.text.split()[2])
                for g in node.iter(BLDG + "GroundSurface")
                for p in g.iter(GML + "posList")
            ),
            default=0.0,
        )
    base = float(z0)
    roofs = 0
    peak = base
    for roof in node.iter(BLDG + "RoofSurface"):
        for positions in roof.iter(GML + "posList"):
            roofs += 1
            peak = max(peak, max(map(float, positions.text.split()[2::3]), default=base))
    walls = sum(1 for _ in node.iter(BLDG + "WallSurface"))
    if peak == base:
        for wall in node.iter(BLDG + "WallSurface"):
            for coords in wall.iter(GML + "posList"):
                peak = max(peak, max(map(float, coords.text.split()[2::3]), default=base))
    x, y = shape.centroid.coords[0]
    photo = next(node.iter(APP + "imageURI"), None) is not None
    return (unit, x, y, base, peak - base, area, roofs, walls, photo, shape.wkb)


def inventory(source, database, areas, limit):
    start = time.monotonic()
    db = sqlite3.connect(database)
    db.executescript("""
        PRAGMA cache_size=-12288;
        PRAGMA temp_store=FILE;
        CREATE TABLE IF NOT EXISTS tiles(
            zone INTEGER, tile INTEGER, crc INTEGER, objects INTEGER, valid INTEGER,
            PRIMARY KEY(zone,tile));
        CREATE TABLE IF NOT EXISTS units(
            zone INTEGER, tile INTEGER, ordinal INTEGER, uid TEXT,
            x REAL, y REAL, base REAL, height REAL, area REAL,
            roofs INTEGER, walls INTEGER, photo INTEGER, footprint BLOB,
            PRIMARY KEY(zone,tile,ordinal));
    """)
    complete = 0
    for area in areas:
        with LocalSurvey(source, area) as archive:
            for tile in archive.tiles:
                key = (area, tile)
                crc = archive.index.getinfo(f"{tile}/{tile}.gml").CRC
                if db.execute("SELECT crc FROM tiles WHERE zone=? AND tile=?", key).fetchone() == (
                    crc,
                ):
                    continue
                total = valid = 0
                with db:
                    db.execute("DELETE FROM units WHERE zone=? AND tile=?", key)
                    for ordinal, node in enumerate(archive.buildings(tile)):
                        total += 1
                        data = metadata(node)
                        if data is not None:
                            db.execute(
                                "INSERT INTO units VALUES (?,?,?,?,?,?,?,?,?,?,?,?,?)",
                                (*key, ordinal, *data),
                            )
                            valid += 1
                    db.execute(
                        "INSERT OR REPLACE INTO tiles VALUES (?,?,?,?,?)", (*key, crc, total, valid)
                    )
                node = None
                gc.collect()
                complete += 1
                print(
                    f"{area}/{tile}  {valid}/{total}  tile {complete}  "
                    f"{time.monotonic() - start:.1f} s",
                    flush=True,
                )
                if limit and complete >= limit:
                    db.close()
                    return
    print(db.execute("SELECT count(*),sum(objects),sum(valid) FROM tiles").fetchone())
    db.close()


if __name__ == "__main__":
    cli = argparse.ArgumentParser(description=__doc__)
    cli.add_argument("source", type=Path)
    cli.add_argument("database", type=Path)
    cli.add_argument(
        "--areas", nargs="+", type=int, choices=sorted(RELEASES), default=sorted(RELEASES)
    )
    cli.add_argument("--limit", type=int)
    args = cli.parse_args()
    inventory(args.source, args.database, args.areas, args.limit)

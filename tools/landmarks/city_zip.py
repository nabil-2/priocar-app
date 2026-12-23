"""Fetch only required files from the Hamburg LGV LoD3.0-HH ZIP releases.

The archives combine ZIP64 with Deflate64 (method 9). Python's zipfile can
read the index but needs an extra decoder for the compressed entries.
"""

import io
import math
from pathlib import Path
import re
import struct
from tempfile import NamedTemporaryFile
import time
import zipfile
import zlib

import inflate64
import requests


RELEASES = {1: "2023_12_14", 2: "2023_12_27", 3: "2024_04_04", 4: "2024_10_10", 5: "2024_02_23"}
BASE = "https://www.daten-hamburg.de/opendata/3d_stadtmodell_lod3"


def save(path, data):
    path.parent.mkdir(parents=True, exist_ok=True)
    with NamedTemporaryFile(dir=path.parent, delete=False) as tmp:
        tmp.write(data)
    Path(tmp.name).replace(path)


class Archive:
    """Cache the central directory and check each downloaded entry's CRC."""

    def __init__(self, data, area, session):
        self.folder = data / str(area)
        self.session = session
        self.next_request = time.monotonic() + 1
        self.url = f"{BASE}/LoD3-HH_Area{area}_{RELEASES[area]}.zip"
        index = data / f"area{area}.cdir"
        if not index.exists():
            last, size = self.read("-65536")
            data, _ = self.read(f"{self.offset(last)}-{size - 1}")
            save(index, data)
        directory = index.read_bytes()
        self.start = self.offset(directory)
        with zipfile.ZipFile(io.BytesIO(directory)) as archive:
            self.files = {f.filename: f for f in archive.infolist()}

    @staticmethod
    def offset(data):
        end = data.rfind(b"PK\x05\x06")
        if end < 0:
            raise ValueError("Missing ZIP directory")
        if data[end - 20 : end - 16] == b"PK\x06\x07":
            # The fixed ZIP64 end record precedes its 20-byte locator.
            return struct.unpack_from("<Q", data, end - 20 - 8)[0]
        return struct.unpack_from("<I", data, end + 16)[0]

    def read(self, span):
        headers = {"Range": f"bytes={span}", "Accept-Encoding": "identity"}
        for attempt in range(3):
            time.sleep(max(0, self.next_request - time.monotonic()))
            self.next_request = time.monotonic() + 1
            response = self.session.get(self.url, headers=headers, stream=True, timeout=60)
            if response.status_code not in (429, 503) or attempt == 2:
                break
            response.close()
            retry = response.headers.get("Retry-After", "")
            if retry and not retry.isdigit():
                raise IOError(f"Server busy. Resume after {retry}")
            self.next_request = time.monotonic() + max(60 * (attempt + 1), int(retry or 0))
        with response:
            if response.status_code != 206:
                raise IOError(f"HTTP {response.status_code}, expected a partial ZIP response")
            start, end, size = map(int, re.findall(r"\d+", response.headers["Content-Range"]))
            if span not in (f"{start}-{end}", f"-{size-start}") or end - start >= 128 << 20:
                raise IOError("Unexpected ZIP range")
            body = response.content
            if len(body) != end - start + 1:
                raise IOError("Incomplete ZIP response")
            return body, size

    def fetch(self, name):
        if not re.fullmatch(r"\d{4}/(?:\d{4}\.gml|images/[a-fA-F0-9-]+\.jpg)", name):
            raise ValueError(f"Unexpected CityGML entry {name}")
        path = self.folder / name
        entry = self.files[name]
        if path.is_file() and path.stat().st_size == entry.file_size:
            return path
        start = self.start + entry.header_offset
        # The local header may contain a different extra field from the index.
        stop = start + entry.compress_size + len(name) + 127
        data, _ = self.read(f"{start}-{stop}")
        name_size, extra_size = struct.unpack_from("<HH", data, 26)
        if data[:4] != b"PK\x03\x04" or data[30 : 30 + name_size] != name.encode("ascii"):
            raise ValueError(f"Unexpected ZIP header for {name}")
        offset = 30 + name_size + extra_size
        packed = data[offset : offset + entry.compress_size]
        if entry.compress_type == 9:
            decoded = inflate64.Inflater().inflate(packed)
        elif entry.compress_type == zipfile.ZIP_DEFLATED:
            decoded = zlib.decompress(packed, -15)
        elif entry.compress_type == zipfile.ZIP_STORED:
            decoded = packed
        else:
            raise ValueError(f"Unsupported compression method {entry.compress_type}")
        if zlib.crc32(decoded) != entry.CRC or len(decoded) != entry.file_size:
            raise ValueError(f"Failed CRC or size check for {name}")
        save(path, decoded)
        return path


def tiles(root, points, radius, paths=None):
    # The LGV tile names encode the last two kilometre digits on each axis.
    # Include adjoining squares for buildings crossing tile boundaries.
    pad = radius + 180
    names = set()
    for point in points:
        east = range(math.floor((point.x - pad) / 1000), math.floor((point.x + pad) / 1000) + 1)
        north = range(math.floor((point.y - pad) / 1000), math.floor((point.y + pad) / 1000) + 1)
        for x in east:
            for y in north:
                key = f"{x % 100:02}{y % 100:02}"
                names.add(f"{key}/{key}.gml")
    # Boundary tiles can be split between two area files.
    with requests.Session() as session:
        for area in RELEASES:
            required = [f"{k}/{k}.gml" for a, k in paths or [] if a == area]
            if paths and not required:
                continue
            source = Archive(root, area, session)
            for name in required or sorted(names.intersection(source.files)):
                yield source.fetch(name), source

#!/usr/bin/env python3
"""Build a local, indexed derivative of Bundesnetzagentur.de (CC BY 4.0).
See docs/charging-register.md for provenance, limitations and update steps.
"""
import argparse
import csv
import hashlib
import re
import struct
import zlib
from collections import Counter, defaultdict
from decimal import Decimal
from pathlib import Path

SNAPSHOT = 20261208
SOURCE_SHA256 = "99a321c3ae6014b97be267282f8d15a98333d47d9bf373b8fefd4248135ae43d"
# Stable numeric codes shared with ChargeRegister. Append only.
PLUGS = (
    "AC Typ 2 Steckdose", "AC Typ 2 Fahrzeugkupplung",
    "DC Fahrzeugkupplung Typ Combo 2 (CCS)", "DC CHAdeMO", "AC Schuko",
    "DC Megawatt Charging System (MCS)", "AC Typ 1 Steckdose",
    "AC CEE 5-polig", "AC CEE 3-polig", "DC Tesla Fahrzeugkupplung (Typ 2)",
)
HEADER = struct.Struct("<4sIIII")
CELL = struct.Struct("<III")
STATION = struct.Struct("<IIIHB")
EVSE = re.compile(r"DE\*?[A-Z0-9]{3}\*?E[A-Z0-9]+(?:\*[A-Z0-9]+)*")


def scaled(value, factor):
    number = Decimal(value.strip().replace(",", ".")) * factor
    if number != int(number) or number <= 0:
        raise ValueError("Invalid precision or non-positive number")
    return int(number)


def field(text):
    if re.search(r"[\x00-\x1f\x7f\u202a-\u202e\u2066-\u2069]", text):
        raise ValueError("Invalid text")
    value = text.encode("utf-8")
    return bytes([len(value)]) + value


def systems(types, ratings):
    # A row describes one physical port. Multiple systems are alternatives.
    names = [PLUGS.index(t.strip()) for t in types.split(";")]
    powers = [scaled(v, 10) for v in ratings.split(";")]
    if len(names) != len(powers) or len(set(names)) != len(names) or len(names) > 3:
        return [(code, 0) for code in dict.fromkeys(names)]
    return list(zip(names, powers))


def records(path):
    with path.open(encoding="utf-8-sig", newline="") as stream:
        rows = csv.reader(stream, delimiter=";", strict=True)
        for _ in range(10):
            next(rows)
        header = next(rows)
        if (len(header) != 47 or header[0] != "Ladeeinrichtungs-ID"
                or header[15:17] != ["Breitengrad", "Längengrad"]
                or header[23:26] != ["Steckertypen1", "Nennleistung Stecker1", "EVSE-ID1"]):
            raise ValueError("Unknown schema")
        for row in rows:
            if len(row) != 47 or row[3] not in ("In Betrieb", "In Wartung"):
                raise ValueError("Unknown row or operational state")
            sid = int(row[0])
            if not 1000000 <= sid <= 9999999:
                raise ValueError("Unexpected station ID")
            lat, lon = (scaled(v, 1000000) for v in row[15:17])
            street = " ".join(x.strip() for x in row[8:10] if x.strip())
            address = ", ".join(filter(None, [street, f"{row[11]} {row[12]}".strip()]))
            plugs = tuple((row[i], row[i + 1], row[i + 2].strip())
                          for i in range(23, 47, 4) if row[i])
            if (not 1 <= len(plugs) <= 6 or int(row[5]) != len(plugs)
                    or any(not row[23 + 4*i] for i in range(len(plugs)))):
                raise ValueError("Missing or shifted port")
            yield sid, (lat, lon, address, scaled(row[6], 10), row[3] == "In Wartung",
                        row[14], plugs)


def build(rows):
    by_id, conflicts, ids = {}, set(), Counter()
    stats = Counter()
    for sid, row in rows:
        if sid in by_id:
            if by_id[sid] == row:
                stats["duplicates"] += 1
                continue
            conflicts.add(sid)
        by_id[sid] = row
        # Reject repeat identifiers nationally, including mixed formatting.
        for _, _, evse in row[-1]:
            for token in re.split(r"[;,/\s]+", evse):
                if token:
                    ids[token.upper().replace("*", "")] += 1
    cells = defaultdict(bytearray)
    stats["conflicts"] = len(conflicts)
    regions = set()
    for sid, (lat, lon, address, kw, maintenance, region, plugs) in sorted(by_id.items()):
        if sid in conflicts:
            continue
        if not (47200000 <= lat <= 55100000 and 5800000 <= lon <= 15100000):
            stats["outside"] += 1
            continue
        data = cells[lat // 100000 * 1000 + lon // 100000]
        data.extend(STATION.pack(sid, lat, lon, kw, len(plugs) | (128 if maintenance else 0)))
        data.extend(field(address))
        stats["stations"] += 1
        stats["maintenance"] += maintenance
        regions.add(region)
        for types, ratings, evse in plugs:
            options = systems(types, ratings)
            stats["ports"] += 1
            stats["uncertain"] += int(any(not watts for _, watts in options))
            stats["options"] += len(options)
            # Do not export operators, public keys, links or unrelated EVSE IDs.
            if not (region == "Hamburg" and 53000000 <= lat <= 54000000
                    and 8000000 <= lon <= 11000000 and len(options) == 1 and options[0][1]
                    and len(evse) <= 36 and EVSE.fullmatch(evse)
                    and ids[evse.replace("*", "")] == 1):
                evse = ""
            stats["hamburg_ids"] += bool(evse)
            data.append(len(options))
            data.extend(field(evse))
            for code, power in options:
                data.extend(struct.pack("<BH", code, power))
    stats["regions"] = len(regions)
    stats["cells"] = len(cells)
    index = bytearray(HEADER.pack(b"PCR1", SNAPSHOT, stats["stations"], stats["ports"], len(cells)))
    payload = bytearray()
    start = HEADER.size + len(cells) * CELL.size
    for key, block in sorted(cells.items()):
        if len(block) > 1024 * 1024:
            raise ValueError("Cell exceeds reader limit")
        index.extend(CELL.pack(key, start + len(payload), len(block)))
        payload.extend(zlib.compress(block, 9))
    return bytes(index + payload), stats


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("source", type=Path)
    parser.add_argument("output", type=Path)
    args = parser.parse_args()
    digest = hashlib.sha256()
    with args.source.open("rb") as stream:
        for chunk in iter(lambda: stream.read(1024 * 1024), b""):
            digest.update(chunk)
    if digest.hexdigest() != SOURCE_SHA256:
        parser.error("Expected the pinned Bundesnetzagentur.de CSV (08.12.2026)")
    data, stats = build(records(args.source))
    if stats["regions"] != 16 or len(data) > 5_000_000:
        parser.error("Check coverage and size before updating the snapshot")
    if args.source.resolve() == args.output.resolve():
        parser.error("Choose a separate output file")
    args.output.write_bytes(data)
    print(dict(stats))
    print("bytes", len(data), "sha256", hashlib.sha256(data).hexdigest(),
          "zlib", zlib.ZLIB_RUNTIME_VERSION)


if __name__ == "__main__":
    main()

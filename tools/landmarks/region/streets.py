"""Index local OpenStreetMap features used only to prioritise the survey.

Geometry for the new models always comes from LGV. Keep the matching data
outside the checkout. No addresses, names or personal tags are persisted.
"""

import argparse
import hashlib
import sqlite3
import time
from enum import IntFlag
from pathlib import Path

import osmium
import shapely
from mask import _underground, tile_id
from pyproj import Transformer

TO_GRID = Transformer.from_crs(4326, 25832, always_xy=True)
MAIN = {"motorway", "trunk", "primary", "secondary"}
SECONDARY = {"tertiary", "unclassified", "busway"}
CIVIC = {
    "hospital",
    "clinic",
    "library",
    "community_centre",
    "university",
    "college",
    "courthouse",
    "townhall",
    "theatre",
    "cinema",
    "arts_centre",
    "fire_station",
    "police",
    "school",
    "marketplace",
}
LANDMARK = {"church", "cathedral", "chapel", "mosque", "synagogue", "temple", "religious", "castle"}
STATION = {"train_station", "transportation", "station", "terminal", "airport_terminal"}
SERVICES = {
    "public",
    "civic",
    "hospital",
    "school",
    "university",
    "college",
    "government",
    "stadium",
}
LIGHT_INDUSTRY = {"industrial", "warehouse", "manufacture", "factory"}
SMALL = {
    "shed",
    "garages",
    "garage",
    "carport",
    "hut",
    "roof",
    "greenhouse",
    "barn",
    "farm_auxiliary",
    "bunker",
    "container",
    "service",
    "construction",
    "ruins",
}


class Cue(IntFlag):
    NOTABLE = 1
    PUBLIC = 2
    BUSY = 4
    NAMED = 8
    HISTORIC = 16


def describe(tags):
    """Return a relevance bit mask and a hint for choosing facade spacing."""
    kind = tags.get("building", "")
    amenity = tags.get("amenity")
    tourism = tags.get("tourism")
    cue = Cue(0)
    if tags.get("name") or tags.get("official_name"):
        cue |= Cue.NAMED
    if tags.get("heritage") or tags.get("historic") not in (None, "no"):
        cue |= Cue.HISTORIC
    if (
        tags.get("wikipedia")
        or tags.get("wikidata")
        or kind in LANDMARK | STATION
        or tourism in ("attraction", "museum", "gallery", "aquarium", "zoo")
        or tags.get("railway") == "station"
        or tags.get("aeroway") == "terminal"
        or tags.get("leisure") in ("stadium", "sports_centre")
        or amenity == "place_of_worship"
    ):
        cue |= Cue.NOTABLE
    if kind in SERVICES or amenity in CIVIC:
        cue |= Cue.PUBLIC
    if (
        tags.get("shop")
        or tourism in ("hotel", "hostel")
        or kind in ("hotel", "retail", "supermarket")
        or amenity in ("doctors", "pharmacy", "restaurant", "kindergarten", "cinema", "post_office")
    ):
        cue |= Cue.BUSY
    material = tags.get("building:material")
    if kind in LANDMARK:
        family = "church"
    elif kind in SMALL:
        family = "minor"
    elif kind in LIGHT_INDUSTRY:
        family = "industrial"
    elif kind in STATION or kind in (
        "sports_hall",
        "stadium",
        "hangar",
        "riding_hall",
        "grandstand",
    ):
        family = "hall"
    elif material in ("glass", "glass_and_steel"):
        family = "glass"
    elif material in ("brick", "red_brick"):
        family = "brick"
    elif kind in ("commercial", "office", "retail", "supermarket", "hotel"):
        family = "business"
    elif kind in ("house", "detached", "semidetached_house", "villa", "mansion", "farm"):
        family = "house"
    elif kind in ("residential", "apartments", "terrace", "dormitory"):
        family = "homes"
    else:
        family = ""
    return int(cue), family


def sha(path):
    with path.open("rb") as source:
        return hashlib.file_digest(source, "sha256").hexdigest()


def index(osm, output):
    """One bounded batch at a time. SQLite's R-tree handles later local joins."""
    started = time.monotonic()
    proc = (
        osmium.FileProcessor(osm)
        .with_locations("sparse_mem_array")
        .with_areas()
        .with_filter(
            osmium.filter.KeyFilter(
                "highway",
                "building",
                "amenity",
                "wikipedia",
                "wikidata",
                "shop",
                "heritage",
                "historic",
                "tourism",
                "railway",
                "leisure",
                "aeroway",
            )
        )
    )
    factory = osmium.geom.WKBFactory()
    temp = output.with_suffix(output.suffix + ".partial")
    if temp.exists():
        temp.unlink()
    db = sqlite3.connect(temp)
    db.executescript("""
        PRAGMA cache_size=-12288;
        PRAGMA temp_store=FILE;
        CREATE TABLE source(digest TEXT, timestamp TEXT);
        CREATE TABLE features(n INTEGER PRIMARY KEY, ref INTEGER, kind TEXT, cue INTEGER,
                              family TEXT, geom BLOB);
        CREATE VIRTUAL TABLE bounds USING rtree(n, x0, x1, y0, y1);
    """)
    digest = sha(osm)
    stamp = proc.header.get("osmosis_replication_timestamp")
    print(f"OSM {stamp} {digest}")
    db.execute("INSERT INTO source VALUES (?,?)", (digest, stamp))
    batch = []
    count = rejected = 0

    def flush():
        nonlocal count
        if not batch:
            return
        shapes = shapely.transform(
            shapely.from_wkb([row[-1] for row in batch]), TO_GRID.transform, interleaved=False
        )
        items, bounds = [], []
        for record, geom, box in zip(
            batch, shapely.to_wkb(shapes), shapely.bounds(shapes), strict=True
        ):
            count += 1
            items.append((count, *record[:-1], geom))
            bounds.append((count, float(box[0]), float(box[2]), float(box[1]), float(box[3])))
        db.executemany("INSERT INTO features VALUES (?,?,?,?,?,?)", items)
        db.executemany("INSERT INTO bounds VALUES (?,?,?,?,?)", bounds)
        batch.clear()
        if count % 65536 == 0:
            db.commit()
            print(f"{count} features {time.monotonic() - started:.1f} s")

    for item in proc:
        tags = item.tags
        try:
            if item.is_way():
                highway = tags.get("highway", "").removesuffix("_link")
                if highway not in MAIN | SECONDARY or tags.get("tunnel") in (
                    "yes",
                    "building_passage",
                ):
                    continue
                route = "main" if highway in MAIN else "other"
                batch.append((0, route, 0, "", factory.create_linestring(item.nodes)))
            elif item.is_area():
                if tags.get("building", "no") == "no" or _underground(tags):
                    continue
                ref = ("w" if item.from_way() else "r") + str(item.orig_id())
                cues, family = describe(tags)
                batch.append(
                    (tile_id(ref), "building", cues, family, factory.create_multipolygon(item))
                )
            elif item.is_node():
                cues, _ = describe(tags)
                if cues & (Cue.NOTABLE | Cue.PUBLIC | Cue.BUSY | Cue.HISTORIC):
                    batch.append((0, "poi", cues, "", factory.create_point(item)))
        except (RuntimeError, osmium.InvalidLocationError):
            # Incomplete objects at an extract boundary can lack node locations.
            rejected += 1
        if len(batch) >= 2048:
            flush()
    flush()
    db.commit()
    print(
        "counts",
        db.execute("SELECT kind, count(*) FROM features GROUP BY kind ORDER BY kind").fetchall(),
        "incomplete",
        rejected,
    )
    db.close()
    temp.replace(output)


if __name__ == "__main__":
    cli = argparse.ArgumentParser(description=__doc__)
    cli.add_argument("osm", type=Path)
    cli.add_argument("database", type=Path)
    args = cli.parse_args()
    index(args.osm, args.database)

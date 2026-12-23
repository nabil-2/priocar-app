"""Extract polygons solely for matching the map's building features to our models."""

import argparse
import json
from pathlib import Path

import osmium


def extract(source, output):
    factory = osmium.geom.GeoJSONFactory()
    areas = (
        osmium.FileProcessor(source)
        .with_areas()
        .with_filter(osmium.filter.EntityFilter(osmium.osm.AREA))
    )
    with output.open("w", encoding="utf-8") as file:
        for area in areas:
            tags = area.tags
            if not (
                tags.get("building")
                or tags.get("building:part")
                or tags.get("man_made") in ("tower", "water_tower")
            ):
                continue
            try:
                geometry = factory.create_multipolygon(area)
            except RuntimeError:
                # A partially clipped way may not form a ring.
                continue
            key = ("w" if area.from_way() else "r") + str(area.orig_id())
            record = {"id": key, "tags": dict(tags), "geometry": json.loads(geometry)}
            print(json.dumps(record, separators=(",", ":"), ensure_ascii=False), file=file)


if __name__ == "__main__":
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("source", type=Path)
    parser.add_argument("output", type=Path)
    args = parser.parse_args()
    extract(args.source, args.output)

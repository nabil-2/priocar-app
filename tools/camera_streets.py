#!/usr/bin/env python3
"""Build a sparse offline Hamburg camera-to-street lookup. No geocoder calls.

Source: © OpenStreetMap contributors, ODbL 1.0.
https://www.openstreetmap.org/copyright
Extract: https://download.geofabrik.de/europe/germany/hamburg.html

Regenerate from a local Geofabrik extract with Python 3.10+ and osmium 4.4.0:
    python -m pip install osmium==4.4.0
    curl -fLO https://download.geofabrik.de/europe/germany/hamburg-latest.osm.pbf
    python tools/camera_streets.py hamburg-latest.osm.pbf

The generated streets.json is a derivative under ODbL 1.0, kept separate
from the camera list. Its keys are "latitude,longitude" in microdegrees.
The initial extract was timestamped 2026-12-20T21:21:20Z (SHA-256
bd893e5a3b30ec06057faf723fc27a51571847c6db132d458b42d392688b708c).
"""

import argparse
from collections import defaultdict
import json
import math
from pathlib import Path

import osmium


ASSETS = Path(__file__).resolve().parents[1] / 'assets/drive'
ROADS = ('motorway', 'trunk', 'primary', 'secondary', 'tertiary')
HIGHWAYS = (*ROADS, *(kind + '_link' for kind in ROADS),
            'residential', 'living_street', 'unclassified', 'service')
RADIUS = 20  # metres to the closest point on a drivable road centreline
CELL = 64
EAST = 111195 * math.cos(math.radians(53.55))
NORTH = 111195


def distance(x, y, a, b):
    """Distance to a segment, not just its closest OSM node."""
    dx, dy = b[0] - a[0], b[1] - a[1]
    u, v = x - a[0], y - a[1]
    length2 = dx * dx + dy * dy
    t = min(1.0, max(0.0, (u * dx + v * dy) / length2)) if length2 else 0
    return math.hypot(u - t * dx, v - t * dy)


def accessible(tags):
    # More specific exceptions take precedence over general access rules.
    for key in ('motorcar', 'motor_vehicle', 'vehicle', 'access'):
        value = tags.get(key)
        if value is not None:
            return value not in ('no', 'private', 'agricultural', 'forestry', 'customers')
    return True


def match(source, cameras):
    box = source.header.box()
    grid = defaultdict(list)
    for lat, lon, *_ in cameras:
        if not (box.bottom_left.lat <= lat / 1e6 <= box.top_right.lat
                and box.bottom_left.lon <= lon / 1e6 <= box.top_right.lon):
            continue
        x, y = lon / 1e6 * EAST, lat / 1e6 * NORTH
        grid[math.floor(x / CELL), math.floor(y / CELL)].append((f'{lat},{lon}', x, y))

    roads = source.with_locations().with_filter(osmium.filter.EntityFilter(osmium.osm.WAY))
    roads = roads.with_filter(osmium.filter.TagFilter(*(('highway', kind) for kind in HIGHWAYS)))
    nearby = defaultdict(dict)
    for way in roads:
        if not accessible(way.tags) or way.tags.get('area') == 'yes':
            continue
        name = (way.tags.get('name') or '').strip()
        a = None
        for node in way.nodes:
            if not node.location.valid():
                a = None
                continue
            b = (node.lon * EAST, node.lat * NORTH)
            if a is not None:
                low_x, high_x = sorted((a[0], b[0]))
                low_y, high_y = sorted((a[1], b[1]))
                for i in range(math.floor((low_x - RADIUS) / CELL), math.floor((high_x + RADIUS) / CELL) + 1):
                    for j in range(math.floor((low_y - RADIUS) / CELL), math.floor((high_y + RADIUS) / CELL) + 1):
                        for key, x, y in grid.get((i, j), ()):
                            # Reproject the final short segment at this camera's latitude.
                            k = 111195 * math.cos(math.radians(y / NORTH)) / EAST
                            d = distance(x * k, y, (a[0] * k, a[1]), (b[0] * k, b[1]))
                            if d <= RADIUS:
                                hits = nearby[key]
                                hits[name] = min(d, hits.get(name, math.inf))
            a = b

    results = {}
    for key, hits in nearby.items():
        # Both carriageways of a divided road may have the same name.
        # Avoid guessing at junctions and beside a closer unnamed road.
        named = [name for name in hits if name]
        if len(named) == 1 and hits[named[0]] + 3 < hits.get('', math.inf):
            results[key] = named[0]
    return results


def main():
    parser = argparse.ArgumentParser(description='Associate unambiguous Hamburg road names locally.')
    parser.add_argument('pbf', type=Path, help='Geofabrik Hamburg OSM PBF file')
    args = parser.parse_args()
    source = osmium.FileProcessor(str(args.pbf))
    print('OSM data timestamp:', source.header.get('osmosis_replication_timestamp'))
    cameras = json.loads((ASSETS / 'cameras.json').read_text(encoding='utf-8'))
    names = match(source, cameras)
    if not names:
        raise ValueError('No unambiguous matches, check the extract and camera dataset.')
    (ASSETS / 'streets.json').write_text(
        json.dumps(names, ensure_ascii=False, sort_keys=True, indent=2) + '\n', encoding='utf-8')
    print(f'{len(names)} street names assigned within {RADIUS} m')


if __name__ == '__main__':
    main()

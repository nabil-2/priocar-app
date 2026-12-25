"""Verify the selection against the municipal districts and draw the docs map."""

import argparse
import csv
import hashlib
import json
import zipfile
from collections import Counter
from contextlib import closing
from itertools import batched
from pathlib import Path
from xml.sax.saxutils import escape

import numpy as np
import shapely

from region import BUILDINGS
from region.pack import DEFAULT_TABLE
from region.rank import read_only

# LGV, ALKIS Verwaltungsgrenzen, GeoJSON of 20 May 2026, dl-de/by-2-0.
BOUNDARIES = "af2979e2b1b9f6d3dc29eef7c66fb45ec6f7f7d3ec6b1bce02ab9309a528bfb3"
INK = "#14394a"
PALETTE = ("#b1ded1", "#66c2ab", "#26998e", "#106275", "#102f55")
LABELS = {
    "Altona": (554100, 5938440),
    "Eimsbüttel": (561000, 5943270),
    "Hamburg-Nord": (566880, 5945100),
    "Wandsbek": (574000, 5946550),
    "Hamburg-Mitte": (565100, 5930850),
    "Bergedorf": (578200, 5921750),
    "Harburg": (558500, 5924420),
}


def atlas(wards, shapes, coordinates, ids):
    """Local metre grid for the website. One point per selected building.

    Administrative assignments use the full survey before rounding and
    boundary simplification. Neuwerk is listed with a zero and no mainland path.
    """

    def grid(points):
        return np.rint((points - [548000, 5956000]) * [1, -1]).astype(int)

    locations = grid(coordinates)
    if len(ids) != len(locations) or np.any((ids < 0) | (ids >= len(wards))):
        raise ValueError("Missing or unknown quarter assignment")
    result = []
    for i, ward in enumerate(wards):
        data = ward["properties"]
        paths = []
        if data["stadtteil_name"] != "Neuwerk":
            shape = shapes[i].simplify(22)
            for ring in shapely.get_rings(shapely.get_parts(shape)):
                points = grid(shapely.get_coordinates(ring)[:-1])
                paths.append("M" + " ".join(f"{x},{y}" for x, y in points) + "Z")
        result.append(
            {
                "name": data["stadtteil_name"],
                "borough": data["bezirk_name"],
                "outline": "".join(paths),
                "points": locations[ids == i].ravel().tolist(),
            }
        )
    return sorted(result, key=lambda a: a["name"])


def assign(footprints, shapes, tree):
    """Locate a point inside each footprint and its assigned quarter.

    A building can cross Hamburg's border. If the representative point is
    outside the city or exactly on a shared edge, use the largest measured
    intersection. Never move a building to an unrelated nearby district.
    """
    points = shapely.point_on_surface(footprints)
    a, b = tree.query(points, predicate="covered_by")
    ids = np.full(len(points), -1, dtype=int)
    ids[a] = b
    unusual = np.flatnonzero(np.bincount(a, minlength=len(points)) != 1)
    for i in unusual:
        footprint = footprints[i]
        if not footprint.is_valid:
            footprint = footprint.buffer(0)
        candidates = np.sort(tree.query(footprint))
        parts = shapely.intersection(shapes[candidates], footprint)
        if not len(parts) or not np.any(shapely.area(parts) > 0):
            raise ValueError(f"No Hamburg footprint at {points[i]}")
        best = shapely.area(parts).argmax()
        ids[i] = candidates[best]
        points[i] = shapely.point_on_surface(parts[best])
    return shapely.get_coordinates(points), ids, len(unusual)


def distribution(archive, scores, table, web=None):
    with archive.open("rb") as src:
        if hashlib.file_digest(src, "sha256").hexdigest() != BOUNDARIES:
            raise ValueError("Expected the pinned LGV boundary snapshot")
    with zipfile.ZipFile(archive) as source:
        wards = json.loads(source.read("app_stadtteile_EPSG_25832.json"))["features"]
        areas = json.loads(source.read("app_bezirke_EPSG_25832.json"))["features"]
    names = [w["properties"]["stadtteil_name"] for w in wards]
    shapes = np.array([shapely.geometry.shape(w["geometry"]) for w in wards])
    shapely.prepare(shapes)
    tree = shapely.STRtree(shapes)
    cells = Counter()
    locations = []
    assignments = []
    clipped = 0
    with closing(read_only(scores)) as db, table.open() as selected:
        for batch in batched(csv.DictReader(selected, delimiter="\t"), 4096):
            rows = [
                db.execute(
                    "SELECT cellX,cellY,footprint FROM candidates WHERE uid=?", (r["id"],)
                ).fetchone()
                for r in batch
            ]
            cells.update((x, y) for x, y, _ in rows)
            xy, ids, n = assign(shapely.from_wkb([w[2] for w in rows]), shapes, tree)
            locations.append(xy)
            assignments.append(ids)
            clipped += n
    if sum(cells.values()) != BUILDINGS:
        raise ValueError("Incomplete building selection")
    ids = np.concatenate(assignments)
    districts = Counter(wards[j]["properties"]["bezirk_name"] for j in ids)
    quarters = Counter(names[j] for j in ids)
    if web is not None:
        data = atlas(wards, shapes, np.concatenate(locations), ids)
        web.write_text(
            json.dumps(data, ensure_ascii=False, separators=(",", ":")) + "\n", encoding="utf-8"
        )
    print("Boroughs", districts)
    print(
        "Quarters",
        len(quarters),
        "without additional buildings",
        sorted(set(names) - set(quarters)),
    )
    print("Border footprints assigned by area", clipped)
    return areas, cells, districts, len(quarters)


def number(n):
    return f"{n:,}".replace(",", ".")


def xy(x, y):
    # Uniform scale in EPSG:25832. The map excludes Neuwerk.
    return (x - 548000) / 50 + 34, (5956000 - y) / 50 + 108


def diagram(areas, cells, counts, quarters):
    title = f"{number(sum(counts.values()))} zusätzliche Gebäude in Hamburg"
    svg = [
        '<svg xmlns="http://www.w3.org/2000/svg" width="1300" height="958" viewBox="0 0 1300 958" role="img" aria-labelledby="title description">',
        f'<title id="title">{title}</title>',
        f'<desc id="description">Verteilung auf {quarters} Stadtteile. Dunklere Felder stehen für mehr Gebäude. Die 520 Stationen der Tour sind separat erfasst.</desc>',
        '<rect width="1300" height="958" fill="#fcfcfa"/>',
        '<g font-family="DejaVu Sans, sans-serif">',
    ]

    def text(x, y, value, size=17, weight=400, anchor="start", color=INK, extra=""):
        svg.append(
            f'<text x="{x:.1f}" y="{y:.1f}" font-size="{size}" fill="{color}" font-weight="{weight}" text-anchor="{anchor}" {extra}>{escape(value)}</text>'
        )

    text(40, 54, title, 36, 700)
    text(
        42,
        86,
        f"PrioCar 2.33 Full  ·  {quarters} Stadtteile  ·  {number(len(cells))} Rasterfelder mit Modellen  ·  ohne die 520 Tourstationen",
        18,
        color="#426575",
    )
    paths = []
    for area in areas:
        shape = shapely.geometry.shape(area["geometry"])
        shape = shape.intersection(shapely.box(540000, 5909000, 590000, 5960000)).simplify(70)
        for ring in shapely.get_rings(shapely.get_parts(shape)):
            points = [xy(x, y) for x, y in ring.coords[:-1]]
            paths.append("M" + " ".join(f"{x:.1f},{y:.1f}" for x, y in points) + "Z")
    outline = " ".join(paths)
    svg.append(f'<path fill="#e7edec" fill-rule="evenodd" d="{outline}"/>')
    ranges = [(1, 14), (15, 49), (50, 99), (100, 199), (200, max(cells.values()))]
    for index, (lo, hi) in enumerate(ranges):
        marks = []
        for (i, j), n in sorted(cells.items()):
            if lo <= n <= hi:
                x, y = xy(i * 500, (j + 1) * 500)
                marks.append(f"M{x:.0f},{y:.0f}h9v9h-9Z")
        svg.append(f'<path fill="{PALETTE[index]}" d="{" ".join(marks)}"/>')
    svg.append(
        f'<path fill="none" stroke="#688790" stroke-width="1.2" stroke-linejoin="round" d="{outline}"/>'
    )
    for area, pos in LABELS.items():
        x, y = xy(*pos)
        svg.append(
            f'<rect fill="#fcfcfa" fill-opacity=".92" x="{x - 5.4 * len(area) - 5:.0f}" y="{y - 16:.0f}" width="{10.8 * len(area) + 10:.0f}" height="22" rx="4"/>'
        )
        text(x, y, area, 15, 700, "middle")
    svg.extend(
        [
            '<path d="M56 157l-8 26 8-5 8 5Z" fill="#14394a"/>',
            '<path d="M58 857v6h100v-6" fill="none" stroke="#14394a" stroke-width="2"/>',
        ]
    )
    text(56, 151, "N", 15, 700, "middle")
    text(108, 850, "5 km", 15, 500, "middle")
    text(887, 163, "Gebäude pro Bezirk", 23, 700)
    for i, (name, count) in enumerate(counts.most_common()):
        y = 206 + i * 50
        text(887, y, name, 18)
        text(1250, y, number(count), 18, 700, "end")
        svg.append(f'<rect x="888" y="{y + 9}" width="362" height="7" fill="#e4edeb"/>')
        svg.append(
            f'<rect x="888" y="{y + 9}" width="{362 * count / max(counts.values()):.1f}" height="7" fill="#167e79"/>'
        )
    text(887, 605, "Gebäude je 500 × 500 m", 22, 700)
    for i, (a, b) in enumerate(ranges):
        y = 647 + i * 35
        svg.append(f'<rect x="888" y="{y - 17}" width="27" height="21" fill="{PALETTE[i]}"/>')
        text(930, y, f"{a}–{b}", 17)
    text(887, 842, "Die Tour umfasst auch Neuwerk.", 16, color="#426575")
    text(887, 866, "Die Insel liegt außerhalb der Karte.", 16, color="#426575")
    text(
        40,
        931,
        "Stadtmodell und Grenzen vereinfacht  ·  © Freie und Hansestadt Hamburg, LGV  ·  DL-DE/BY 2.0  ·  © OpenStreetMap-Mitwirkende  ·  ODbL",
        15,
        color="#426575",
    )
    return "\n".join([*svg, "</g>", "</svg>", ""])


if __name__ == "__main__":
    cli = argparse.ArgumentParser(description=__doc__)
    cli.add_argument("archive", type=Path)
    cli.add_argument("scores", type=Path)
    cli.add_argument("output", type=Path)
    cli.add_argument("--table", type=Path, default=DEFAULT_TABLE)
    cli.add_argument(
        "--web", type=Path, help="Also write map outlines and positions for the gallery"
    )
    args = cli.parse_args()
    args.output.write_text(diagram(*distribution(args.archive, args.scores, args.table, args.web)))

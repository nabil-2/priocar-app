"""Interpret CityGML as small, palette-matched navigation models.

Measured geometry controls footprints, setbacks, dormers and roof pitch. Surface
colour samples only influence the tint: shadows in the original oblique imagery
must not become permanent shadows. Window rhythms are illustrative.
"""

import json
import math
from pathlib import Path
from functools import lru_cache

import numpy as np
from pyproj import Transformer
import shapely
from shapely.geometry import shape, Polygon
from mesh import Mesh, color, triangles
from facades import BAYS, aperture, embellish

TO_MAP = Transformer.from_crs(25832, 4326, always_xy=True)
# wall, roof, glass, bay width, storey height, fraction glazed
TYPES = {
    "brick": ("#c78268", "#596779", "#45576a", 3.65, 4.0, 0.45),
    "copper": ("#dbc7ab", "#55918c", "#49667a", 3.9, 4.5, 0.47),
    "arcade": ("#e5d7c3", "#687c8b", "#607a91", 3.7, 4.0, 0.56),
    "church": ("#bf7158", "#538c87", "#526271", 4.8, 8.5, 0.44),
    "music": ("#d4c2b4", "#98a9ba", "#6988a2", 4.2, 5.3, 0.64),
    "curtain": ("#9cb6c9", "#b9c9d6", "#6286a2", 4.25, 3.9, 0.92),
    "bronze": ("#b8876c", "#9d7966", "#4b6578", 3.5, 3.9, 0.56),
    "stadium": ("#aabace", "#ebeff4", "#556c83", 5.2, 5.2, 0.78),
    "terraces": ("#a2bbcc", "#d2d7d9", "#567489", 3.0, 3.5, 0.9),
}

# Overrides where an individual building differs from its district's palette.
PAINT = {
    "Alte Post": ("#d68a64", "#668988"),
    "Speicherstadtrathaus": ("#c97961", "#51928c"),
    "Hamburger Kunsthalle": ("#c57d68", "#679b91"),
    "Hamburgische Staatsoper": ("#e0cba9", "#888f97"),
    "Stage Theater im Hafen Hamburg": ("#afa99c", "#8597a8"),
    "Theater an der Elbe": ("#a4b9cd", "#dde5ed"),
    "Thalia Theater": ("#decaae", "#6d7988"),
    "Bahnhof Hamburg Dammtor": ("#bb997a", "#819ca8"),
    "Bäderland Alsterschwimmhalle": ("#9ebed1", "#eff2f5"),
    "Laeiszhalle Musikhalle Hamburg": ("#ba6c57", "#56918b"),
    "Hotel Atlantic": ("#f2eada", "#79888f"),
    "Sprinkenhof": ("#a87260", "#89766b"),
    "Davidwache": ("#b36d58", "#558f8c"),
    "Fischauktionshalle": ("#c6785d", "#7297a4"),
    "St. Pauli-Landungsbrücken": ("#d9cdb6", "#59968b"),
    "Universität Hamburg - Hauptgebäude": ("#dfcaaf", "#638d89"),
    "Wasserturm Sternschanze": ("#bf855d", "#6d808c"),
    "Deichtorhallen": ("#c6ad98", "#78919f"),
}


@lru_cache(maxsize=16384)
def tint(base, sample):
    a = color(base)
    if not sample:
        return a
    b = color(sample)
    amount = max(-12, min(12, (sum(b) / 3 - 120) * 0.17))
    return tuple(
        max(0, min(255, round(a[i] + amount + (b[i] - sum(b) / 3) * 0.21))) for i in range(3)
    )


def bays(m, outer, normal, style, name):
    """Fit windows in the actual vertical wall plane, excluding doors in
    courtyards, sloping gables and holes rather than projecting a screen grid."""
    glass, pitch, storey, fraction = BAYS[style] if style in BAYS else TYPES[style][2:]
    citywide = hasattr(m, "finish")
    if citywide:
        storey = getattr(m, "storey", storey)
    nx, ny, _ = normal
    w = math.hypot(nx, ny)
    nx, ny = nx / w, ny / w
    ox, oy = outer[0][0, :2]

    def wall(r):
        return np.column_stack(((r[:, 1] - oy) * nx - (r[:, 0] - ox) * ny, r[:, 2]))

    local = wall(outer[0])
    x0, z0 = local.min(0)
    x1, z1 = local.max(0)
    # Curved curtain walls often arrive in narrow facets. Retain the glazing
    # rhythm along the curve without filling dormers or upper roof facets.
    narrow = citywide and style in ("curtain", "terraces", "music", "factory", "gothic", "church")
    # Smaller chapels, sheds and half-timbered houses have low eaves.
    # Fit a single course in the nave before trying cathedral dimensions.
    if citywide and z0 < 2 and z1 - z0 > 1.8:
        storey = min(storey, (z1 - z0) * 0.985)
    if x1 - x0 < (0.63 if narrow else 2.45) or z1 - z0 < storey * 0.8 or z0 > 12 and z1 - z0 < 8:
        return
    poly = Polygon(local, [wall(h) for h in outer[1:]])
    if not poly.is_valid:
        poly = poly.buffer(0)
    if poly.area < (4.5 if narrow or citywide else 11):
        return
    shapely.prepare(poly)
    cols = max(1, round((x1 - x0) / pitch))
    step = (x1 - x0) / cols
    # Keep neighbouring bays on the same datum even under a stepped eave.
    xs = np.arange(cols) * step + x0 + 0.5 * step
    zs = np.arange(max(0.0, math.ceil((z0 - 0.28) / storey)) * storey + 0.53 * storey, z1, storey)
    if citywide and z0 < 2 and z1 - z0 >= 0.8 * storey:
        zs = np.arange(max(z0, 0.0) + 0.51 * storey, z1, storey)
    if not len(zs):
        return
    half = step * 0.5 * fraction
    height = storey * (0.37 if style in ("curtain", "music", "church") else 0.27)
    if citywide and style in ("hall", "gothic", "church", "villa"):
        height = storey * 0.338
    hits = np.ones((len(zs), len(xs)), dtype=bool)
    for dx, dz in ((-half, height), (half, height), (-half, -height), (half, -height), (0, 0)):
        hits &= shapely.contains_xy(poly, xs + dx, zs[:, None] + dz)
    if not hits.any():
        return

    def point(u, z, depth=0.115):
        return (ox - ny * u + nx * depth, oy + nx * u + ny * depth, z)

    m.detail = True
    for j, i in np.argwhere(hits):
        x, z = xs[i], zs[j]
        left, right = x - half, x + half
        bottom, top = z - height, z + height
        seed = (int(round(ox * 31 + oy * 13)) + int(i) * 43 + int(j) * 17 + int(i * j) * 11) % 101
        tone = (seed % 13) - 5
        pane = tuple(c + tone for c in color(glass))
        m.glow = seed < (12 if style in ("church", "brick") else 21)
        if citywide:
            aperture(m, point, x, z, half, height, pane, seed, style)
        elif style == "church" or (style in ("arcade", "brick") and j == 0 and z0 < 0.5):
            spring = top - half * 0.78
            m.quad(
                point(left, bottom),
                point(right, bottom),
                point(right, spring),
                point(left, spring),
                pane,
            )
            m.tri(point(left, spring), point(right, spring), point(x, top), pane)
        else:
            m.quad(
                point(left, bottom), point(right, bottom), point(right, top), point(left, top), pane
            )
        m.glow = False
    # Pale cornice strings on masonry; use only complete runs clear of the roof.
    if style in ("brick", "arcade", "copper", "villa", "factory") and cols >= 3:
        for j, z in enumerate(zs):
            if (j == 0 or j == len(zs) - 1 or (j % 3 == 1 and style == "brick")) and hits[
                j, :
            ].all():
                a, b = x0 + 0.12, x1 - 0.12
                z += height + 0.34
                if poly.contains(shapely.box(a, z, b, z + 0.17)):
                    m.quad(
                        point(a, z), point(b, z), point(b, z + 0.17), point(a, z + 0.17), "#dcc8ae"
                    )
    m.detail = False


def surface(m, rings, kind, sample, style, name):
    # Project onto the dominant plane. Triangulating horizontal XY only would
    # remove every vertical wall and fill some roof courtyards.
    v = rings[0]
    if len(v) < 3:
        return
    n = np.cross(v[1:-1] - v[0], v[2:] - v[0]).sum(0)
    length = math.sqrt(n @ n)
    if length < 0.025:
        return
    n /= length
    roof = kind == "roof" or abs(n[2]) > 0.72
    if hasattr(m, "finish"):
        base = m.finish[int(roof)]
        if m.osm == ["w37229036"] and np.mean(v[:, 2]) >= 9.6:
            base = "#52aab2"
        if style in ("church", "gothic") and roof and np.ptp(v[:, 2]) > 10 and abs(n[2]) < 0.42:
            base = "#58696d" if m.osm != ["w37785744"] else "#566e64"
        if m.osm == ["w144933805"] and not roof and v[:, 2].min() >= 19.5:
            base = "#e3d8c6"
    else:
        base = PAINT.get(name, TYPES[style])[int(roof)]
    rgb = tint(base, sample)
    if len(v) == 3 and len(rings) == 1:
        m.tri(*v, rgb)
    else:
        axes = ((1, 2), (0, 2), (0, 1))[int(abs(n).argmax())]
        points = np.concatenate(rings)
        for ia, ib, ic in triangles([r[:, axes] for r in rings]):
            m.tri(points[ia], points[ib], points[ic], rgb)
    if kind == "wall" and abs(n[2]) < 0.025 and length > (8 if hasattr(m, "finish") else 19):
        bays(m, rings, n, style, name)


def building(m, data, style, name):
    # Batch transform so tightly adjoining parts use the same local datum.
    raw = [(b, s) for b in data for s in b["surfaces"] if s["kind"] != "ground"]
    vertices = np.array([v for _, s in raw for r in s["rings"] for v in r], dtype="f8")
    x, y = TO_MAP.transform(vertices[:, 0], vertices[:, 1])
    vertices[:, 0], vertices[:, 1] = m.xy(x, y)
    signal = m.osm == ["w296780227"]
    if signal:
        import signal_box
    offset = 0
    for b, s in raw:
        rings = []
        for r in s["rings"]:
            part = vertices[offset : offset + len(r)]
            offset += len(r)
            part[:, 2] = np.maximum(0.0, part[:, 2] - b["base"])
            if len(part) >= 3:
                rings.append(part)
        if rings and not (signal and signal_box.complete(m, s["kind"], rings[0])):
            surface(m, rings, s["kind"], s.get("color"), style, name)
    if signal:
        signal_box.decks(m)


def construct(item):
    entry, data = item
    from stadium import MODELS as stadia
    from water import MODELS as towers
    from marco import terrace

    special = {**stadia, **towers, "Marco Polo Tower": terrace}
    name = entry["name"]
    footprint = shapely.union_all([shape(b["footprint"]).buffer(0) for b in data])
    m = Mesh()
    m.lon, m.lat = TO_MAP.transform(*footprint.centroid.coords[0])
    m.footprint = shapely.transform(footprint, TO_MAP.transform, interleaved=False)
    if entry["osm"]:
        m.osm = [entry["osm"]]
    if "finish" in entry:
        m.finish = entry["finish"]
    if "storey" in entry:
        m.storey = entry["storey"]
    if name in special:
        special[name](m)
    else:
        building(m, data, entry["style"], name)
        embellish(m, entry["osm"])
        if entry["osm"] in ("w52829066", "w241963452"):
            from storage import decorate

            decorate(m, entry["osm"])
        elif entry["osm"] == "w263812524":
            from bunker import decorate

            decorate(m)
        elif entry.get("mill"):
            from mills import decorate

            decorate(m, entry["osm"])
    m.freeze()
    return name, m


def load(path, workers=1):
    from concurrent.futures import ProcessPoolExecutor

    catalog = json.loads(Path(__file__).with_name("catalog.json").read_text())
    with path.open() as stream:
        index = {d["id"]: d for row in stream if (d := json.loads(row))}
    jobs = [(entry, [index[k] for k in entry["gml"]]) for entry in catalog]
    if workers == 1:
        return dict(map(construct, jobs))
    with ProcessPoolExecutor(max_workers=workers) as pool:
        return dict(pool.map(construct, jobs))

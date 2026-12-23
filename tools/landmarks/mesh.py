"""Small metric modelling tools. CCW rotations are in degrees about local up."""

import math
from functools import lru_cache

import mapbox_earcut
import numpy as np


@lru_cache(maxsize=2048)
def color(value):
    if isinstance(value, str):
        return tuple(bytes.fromhex(value.lstrip("#")))
    if isinstance(value, int):
        return (value >> 16 & 255, value >> 8 & 255, value & 255)
    return tuple(round(v) for v in value)


def triangles(loops):
    vertices = np.array([a for ring in loops for a in ring], dtype="f8")
    ends = np.cumsum([len(ring) for ring in loops], dtype="u4")
    return mapbox_earcut.triangulate_float64(vertices, ends).reshape(-1, 3)


class Mesh:
    def __init__(self):
        self.tris = []
        self.lon = self.lat = 0.0
        self.osm = []
        self.glow = False
        self.detail = False

    def xy(self, lon, lat):
        return (
            (lon - self.lon) * 111319.49 * math.cos(math.radians(self.lat)),
            (lat - self.lat) * 111319.49,
        )

    def tri(self, a, b, c, rgb):
        if isinstance(rgb, (list, np.ndarray)):
            rgb = tuple(rgb)
        self.tris.append((a, b, c, color(rgb), int(self.glow), self.detail))

    def quad(self, a, b, c, d, rgb):
        self.tri(a, b, c, rgb)
        self.tri(a, c, d, rgb)

    def box(self, center, dims, rgb, yaw=0):
        x, y, z = center
        a, b, h = (s * 0.5 for s in dims)
        ang = math.radians(yaw)
        c, s = math.cos(ang), math.sin(ang)
        base = [
            (x + c * u - s * v, y + s * u + c * v) for u, v in ((-a, -b), (a, -b), (a, b), (-a, b))
        ]
        p = [(u, v, z - h) for u, v in base]
        q = [(u, v, z + h) for u, v in base]
        self.quad(*q, rgb)
        self.quad(*reversed(p), rgb)
        for i in range(4):
            self.quad(p[i - 1], p[i], q[i], q[i - 1], rgb)

    def frustum(self, center, z1, z2, r1, r2, sides, rgb):
        x, y = center

        def at(i, r, z):
            a = math.tau * i / sides
            return (x + math.cos(a) * r, y + math.sin(a) * r, z)

        for i in range(sides):
            a, b, c, d = at(i, r1, z1), at(i + 1, r1, z1), at(i + 1, r2, z2), at(i, r2, z2)
            if r1:
                self.tri(a, b, c, rgb)
                self.tri((x, y, z1), b, a, rgb)
            if r2:
                self.tri(a, c, d, rgb)
                self.tri((x, y, z2), d, c, rgb)

    def extrude(self, poly, z1, z2, rgb, roof=None, holes=()):
        rings = [list(poly), *[list(h) for h in holes]]
        pts = []
        for ring in rings:
            for i, (x, y) in enumerate(ring):
                a, b = ring[i - 1]
                self.quad((a, b, z1), (x, y, z1), (x, y, z2), (a, b, z2), rgb)
                pts.append((x, y, z2))
        for a, b, c in triangles(rings):
            self.tri(pts[a], pts[b], pts[c], roof if roof is not None else rgb)

    def freeze(self):
        # A city of Python objects is expensive to send between workers.
        # Keep the buffers in drawing order so the exporter and map mask
        # can read the same geometry without materializing triangles again.
        self.tris.sort(key=lambda t: t[5])
        self.coarse = sum(not t[5] for t in self.tris)
        self._arrays = self.arrays()
        del self.tris

    def arrays(self, detail=True):
        if hasattr(self, "_arrays"):
            if detail:
                return self._arrays
            return tuple(buf[: self.coarse] for buf in self._arrays)
        t = [r for r in self.tris if detail or not r[5]]
        pos = np.asarray([r[:3] for r in t], dtype="f8")
        rgb = np.asarray([(*r[3], r[4]) for r in t])
        assert pos.ndim == 3 and pos.shape[-1] == 3 and np.isfinite(pos).all()
        assert rgb.shape[1] == 4 and rgb.min() >= 0 and rgb.max() <= 255
        return pos, rgb

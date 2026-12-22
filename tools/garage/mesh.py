"""Small parametric modelling toolkit. Dimensions in metres, +Y up, +Z aft."""

import gzip
from contextlib import contextmanager
import struct
from math import sin, cos, pi, sqrt, hypot, exp, atan2, acos, isfinite
from pathlib import Path
from bisect import bisect_right

X, Y, Z = (1, 0, 0), (0, 1, 0), (0, 0, 1)
sides = (-1, 1)
tau = 2 * pi


def add(a, b):
    return (a[0] + b[0], a[1] + b[1], a[2] + b[2])


def sub(a, b):
    return (a[0] - b[0], a[1] - b[1], a[2] - b[2])


def mul(a, f):
    return (a[0] * f, a[1] * f, a[2] * f)


def dot(a, b):
    return a[0] * b[0] + a[1] * b[1] + a[2] * b[2]


def cross(a, b):
    return (a[1] * b[2] - a[2] * b[1], a[2] * b[0] - a[0] * b[2], a[0] * b[1] - a[1] * b[0])


def norm(a):
    d = sqrt(dot(a, a))
    return mul(a, 1 / d) if d > 1e-10 else Y


def lerp(a, b, f):
    return a + (b - a) * f


def series(a, b, n):
    return [lerp(a, b, i / n) for i in range(n + 1)]


def blend(a, b, f):
    return add(a, mul(sub(b, a), f))


def span(t, a=0, b=1):
    return min(1, max(0, (t - a) / (b - a)))


def smooth(t, a=0, b=1):
    v = span(t, a, b)
    return v * v * (3 - 2 * v)


def curve(points):
    """Slope-limited piecewise cubic. Knot positions are actual distances."""
    xx, yy = zip(*points)
    vv = [(y1 - y0) / (x1 - x0) for (x0, y0), (x1, y1) in zip(points, points[1:])]
    dd = [vv[0]] + [2 * h * k / (h + k) if h * k > 0 else 0 for h, k in zip(vv, vv[1:])] + [vv[-1]]

    def at(x):
        i = max(0, min(len(vv) - 1, bisect_right(xx, x) - 1))
        t = span(x, xx[i], xx[i + 1])
        return lerp(yy[i], yy[i + 1], smooth(t)) + t * (1 - t) * (xx[i + 1] - xx[i]) * lerp(
            dd[i], -dd[i + 1], t
        )

    return at


def profiles(points):
    return [curve([(p[0], p[i]) for p in points]) for i in range(1, len(points[0]))]


def paint(rgb, metal=110, roughness=60, light=0, ao=255):
    return bytes.fromhex(rgb) + bytes([metal, roughness, light, ao, 0])


def body_paint(rgb, metal, roughness):
    # Mark only the painted panels. The last byte shares the slot with the
    # wheel tags, both of which are above the vertex shader's roll threshold.
    return paint(rgb, metal, roughness)[:7] + bytes([32])


def shadow(mat, ao):
    return mat[:6] + bytes([int(ao * mat[6]), mat[7]])


black = paint("11151b", 42, 118)
intake = paint("090c10", 10, 140, 0, 150)
carbon = paint("252930", 100, 80)
rubber = paint("25272b", 4, 194)
alloy = paint("b9c3cf", 205, 62)
chrome = paint("e1e9f4", 225, 43)
steel = paint("676d78", 165, 89)
glass = paint("23354b", 136, 34)


def glazing(mat):
    """Outward-facing window panes. Draw the far side before the near side."""
    return mat[:7] + bytes([16])


tint = paint("1b2939", 166, 33)
seal = paint("111419", 20, 97)
red = paint("e50b20", 28, 44, 74)
stop = paint("ff1a27", 18, 35, 165)
led = paint("e9f6ff", 7, 41, 169)
amber = paint("ff901b", 12, 42, 106)
clear = paint("8ca1b5", 165, 43)
brake = paint("e62120", 80, 72)
yellow = paint("ffc732", 51, 74)
white = paint("f3f5f9", 51, 56)
blue = paint("185aca", 100, 55)

data = bytearray()
vertex = struct.Struct("<6f8s")
_wheel_origin = None


@contextmanager
def rolling_wheel(origin=()):
    """Tag a road wheel, its optional cosmetic detail, or a fixed part (None).

    The last byte of finish is 0 for trim, 16 for glass, 32 for paint, 255 for rolling
    geometry and 128 for rolling vertices on the axle. Those hub vertices
    give the renderer the exact pivot after all model centering operations.
    """
    global _wheel_origin
    previous = _wheel_origin
    _wheel_origin = origin
    try:
        yield
    finally:
        _wheel_origin = previous


def tri(a, b, c, mat, face=None, n=None):
    e = cross(sub(b, a), sub(c, a))
    if dot(e, e) < 1e-20:
        return
    if n is None:
        normal = norm(e)
        if face and dot(face, normal) < 0:
            normal = mul(normal, -1)
        n = (normal,) * 3
    if dot(e, add(add(*n[:2]), n[2])) < 0:
        b, c = c, b
        n = (n[0], n[2], n[1])
    for p, v in zip((a, b, c), n):
        data.extend(vertex.pack(*p, *v, mat))
        if _wheel_origin is not None:
            data[-1] = 128 if p[1:] == _wheel_origin[1:] else 255


def quad(a, b, c, d, mat, face=None):
    tri(a, b, c, mat, face)
    tri(a, c, d, mat, face)


def grid(rows, mat, face=None, cyclic=False, ns=None):
    """A smooth, optionally periodic loft, with optional material per strip."""
    m, n = len(rows), len(rows[0])
    if ns is None:
        ns = []
        for j, r in enumerate(rows):
            col = []
            for i, p in enumerate(r):
                u = sub(
                    r[(i + 1) % n if cyclic else min(i + 1, n - 1)],
                    r[i - 1 if cyclic else max(i - 1, 0)],
                )
                v = sub(rows[min(m - 1, j + 1)][i], rows[max(0, j - 1)][i])
                q = cross(u, v)
                ref = face(p) if callable(face) else face
                if ref and dot(q, ref) < 0:
                    q = mul(q, -1)
                col.append(norm(q) if dot(q, q) > 1e-20 else (norm(ref) if ref else Y))
            ns.append(col)
    for j in range(m - 1):
        for i in range(n if cyclic else n - 1):
            k = (i + 1) % n
            col = mat(j, i) if callable(mat) else mat
            a, b, c, d = rows[j][i], rows[j][k], rows[j + 1][k], rows[j + 1][i]
            na, nb, nc, nd = ns[j][i], ns[j][k], ns[j + 1][k], ns[j + 1][i]
            tri(a, b, c, col, n=(na, nb, nc))
            tri(a, c, d, col, n=(na, nc, nd))


def surface(fn, xs, ys, mat, face):
    grid([[fn(x, y) for x in xs] for y in ys], mat, face)


def cap(points, face, mat):
    centre = mul(tuple(map(sum, zip(*points))), 1 / len(points))
    for p, q in zip(points, points[1:] + points[:1]):
        tri(centre, p, q, mat, face)


def basis(axis):
    u = norm(cross(axis, Y if abs(axis[1]) < 0.9 else Z))
    return u, cross(axis, u)


def radial(u, v, a):
    return add(mul(u, cos(a)), mul(v, sin(a)))


def lathe(origin, axis, profile, mat, n=24, offset=0):
    """Rotate a planar contour. Each section is (axial distance, radius)."""
    u, v = basis(axis)
    dirs = [radial(u, v, offset + tau * i / n) for i in range(n)]
    for j, ((h, r), (k, s)) in enumerate(zip(profile, profile[1:])):
        center = add(origin, mul(axis, h))
        end = add(origin, mul(axis, k))
        dr, dh = s - r, k - h
        normals = [norm(add(mul(axis, -dr), mul(t, dh))) for t in dirs]
        grid(
            [[add(center, mul(t, r)) for t in dirs], [add(end, mul(t, s)) for t in dirs]],
            mat[j] if isinstance(mat, list) else mat,
            cyclic=True,
            ns=[normals, normals],
        )


def rod(a, b, r, mat, n=10):
    delta = sub(b, a)
    length = sqrt(dot(delta, delta))
    if length > 1e-7:
        lathe(a, norm(delta), [(0, 0), (0, r), (length, r), (length, 0)], mat, n)


def tube(pts, r, mat, n=5, loop=False):
    """Sweep a circular trim along a sequence of control points."""
    if loop:
        pts = [*pts, pts[0]]
    rings, ns = [], []
    u = None
    for i, p in enumerate(pts):
        a = pts[i - 1] if i else (pts[-2] if loop else p)
        b = pts[i + 1] if i < len(pts) - 1 else (pts[1] if loop else p)
        t = norm(sub(b, a))
        if u is None or abs(dot(t, u)) > 0.97:
            u, v = basis(t)
        else:
            v = norm(cross(t, u))
            u = cross(v, t)
        if i == len(pts) - 1 and loop:
            rings.append(rings[0])
            ns.append(ns[0])
        else:
            dirs = [radial(u, v, tau * k / n) for k in range(n)]
            ns.append(dirs)
            rings.append([add(p, mul(d, r)) for d in dirs])
    grid(rings, mat, ns=ns, cyclic=True)


def oval(center, radii, mat, n=12, h=7):
    points, normals = [], []
    for b in series(-pi / 2, pi / 2, h):
        ds = [(cos(b) * cos(i * tau / n), sin(b), cos(b) * sin(i * tau / n)) for i in range(n)]
        points.append([add(center, tuple(a * b for a, b in zip(d, radii))) for d in ds])
        normals.append([norm(tuple(a / b for a, b in zip(d, radii))) for d in ds])
    grid(points, mat, ns=normals, cyclic=True)


def rounded(x, y, w, h, r, n=3):
    r = min(r, w / 2, h / 2)
    if r <= 0:
        return [(x + sx * w / 2, y + sy * h / 2) for sx, sy in [(1, 1), (-1, 1), (-1, -1), (1, -1)]]
    return [
        (x + sx * (w / 2 - r) + cos(a) * r, y + sy * (h / 2 - r) + sin(a) * r)
        for i, (sx, sy) in enumerate([(1, 1), (-1, 1), (-1, -1), (1, -1)])
        for a in series(i * pi / 2, (i + 1) * pi / 2, n)
    ]


def slab(pts, delta, mat, edge=None):
    back = [sub(p, delta) for p in pts]
    cap(pts, delta, mat)
    cap(back, mul(delta, -1), mat)
    center = mul(tuple(map(sum, zip(*pts))), 1 / len(pts))
    for i, p in enumerate(pts):
        quad(p, pts[i - 1], back[i - 1], back[i], edge or mat, sub(p, center))


def box(p, d, mat, r=0, axis=1):
    """Rounded extrusion in the plane normal to the selected axis."""
    i, j = (axis + 1) % 3, (axis + 2) % 3

    def point(a, b):
        v = list(p)
        v[i], v[j] = a, b
        v[axis] += d[axis] / 2
        return tuple(v)

    pts = [point(a, b) for a, b in rounded(p[i], p[j], d[i], d[j], r)]
    slab(pts, mul((X, Y, Z)[axis], d[axis]), mat)


def file(name):
    target = (
        Path(__file__).resolve().parents[2] / "android/app/src/main/assets/garage" / f"{name}.pcar"
    )
    target.parent.mkdir(exist_ok=True, parents=True)
    lo = [1e6] * 3
    hi = [-1e6] * 3
    hubs = {}
    for x, y, z, i, j, k, col in vertex.iter_unpack(data):
        assert abs(i * i + j * j + k * k - 1) < 0.0001 and all(map(isfinite, (x, y, z)))
        if col[-1] == 128:
            hub = hubs.setdefault((x > 0, z > 0), (y, z))
            assert hub == (y, z) and 0.2 < y < 0.6
        for d, c in enumerate((x, y, z)):
            lo[d] = min(lo[d], c)
            hi[d] = max(hi[d], c)
    assert len(hubs) == 4 and len(set(hubs.values())) == 2, "expected two complete axles"
    # A convex cabin intersects a ray at most twice. Group the panes at the
    # end so culling can order them without sorting triangles on the device.
    if any(16 <= tag < 32 for tag in data[31::32]):
        opaque, panes = bytearray(), bytearray()
        for i in range(0, len(data), 96):
            (panes if 16 <= data[i + 31] < 32 else opaque).extend(data[i : i + 96])
        data[:] = opaque + panes
    stream = gzip.compress(data, compresslevel=7, mtime=0)
    print(
        f"{name:8} {len(data)//96:6} tris {len(stream)//1024:4} KiB",
        [round(n, 3) for n in lo],
        [round(n, 3) for n in hi],
        flush=True,
    )
    target.write_bytes(stream)
    data.clear()

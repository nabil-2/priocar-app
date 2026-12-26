"""Bake the articulated front wipers directly against the final windscreen triangles."""

import gzip
from math import cos, sin, sqrt, radians, hypot, atan2, tau
from pathlib import Path
import struct
import sys

from mesh import X, Y, Z, add, sub, mul, blend, dot, norm, cross, vertex, series

ASSETS = Path(__file__).resolve().parents[2] / "android/app/src/main/assets/garage"
FLEET = "gt3rs spider lc70 g63 s63 bodo rs3 rs6 rs7 golf6r".split()


class Screen:
    """An orthogonal chart of the front pane in the finished, centred car."""

    def __init__(self, path):
        data = gzip.decompress(path.read_bytes())
        # Only the fixed, clear and lightly smoked glass families used by
        # the builders. Exclude door glazing, rear tint and horizontal roofs.
        faces = []
        for i in range(96, len(data), 96):
            if data[i + 31] != 16 or data[i + 24:i + 27].hex() not in ("23354b", "1c2838"):
                continue
            tri = [vertex.unpack_from(data, i + j) for j in (0, 32, 64)]
            if max(abs(p[3]) for p in tri) < 0.75 and max(p[2] for p in tri) < 0.05:
                faces.append(tri)
        assert len(faces) > 100, path
        central = [p for tri in faces for p in tri if abs(p[0]) < 0.12]
        base = min(central, key=lambda p: p[2])
        peak = max(central, key=lambda p: p[2])
        # These two panes use concentric rings, with only a single central
        # sample instead of a longitudinal grid through the entire screen.
        if path.stem in ("lc70", "g63"):
            base = min((p for tri in faces for p in tri), key=lambda p: p[1])
            peak = max((p for tri in faces for p in tri), key=lambda p: p[1])
        self.origin = (0, base[1], base[2])
        self.up = norm((0, peak[1] - base[1], peak[2] - base[2]))
        self.out = cross(self.up, X)
        # Invert each projected triangle once. A 5 cm grid narrows the
        # barycentric point queries to a handful of local triangles.
        self.bins = {}
        for tri in faces:
            a, b, c = [self.project(p) for p in tri]
            u, v = b[0] - a[0], b[1] - a[1]
            r, s = c[0] - a[0], c[1] - a[1]
            det = u * s - v * r
            if abs(det) < 1e-10:
                continue
            face = (a[0], a[1], s / det, -r / det, -v / det, u / det, tri)
            ix = [int(x[0] * 20) for x in (a, b, c)]
            iy = [int(x[1] * 20) for x in (a, b, c)]
            for i in range(min(ix), max(ix) + 1):
                for j in range(min(iy), max(iy) + 1):
                    self.bins.setdefault((i, j), []).append(face)

    def project(self, p):
        d = sub(p, self.origin)
        return p[0], dot(d, self.up), dot(d, self.out)

    def sample(self, x, y):
        for a, b, u, v, r, s, tri in self.bins.get((int(x * 20), int(y * 20)), ()):
            f = (x - a) * u + (y - b) * v
            g = (x - a) * r + (y - b) * s
            h = 1 - f - g
            if min(f, g, h) >= -1e-6:
                pa, pb, pc = tri
                values = tuple(pa[i] * h + pb[i] * f + pc[i] * g for i in range(6))
                return values[:3], norm(values[3:])
        raise ValueError(f"Outside windscreen at {x:.4f}, {y:.4f}")


# Pivot and parked clip in the glass chart (mm), rubber length (mm),
# parked blade angle and angular travel (degrees). The bottom of the
# visible aperture depends on the bonnet, especially on the sports cars.
RIG = {
    "gt3rs": ((-472, 198, -111, 277, 612, -5, 89), (7, 139, 337, 238, 554, 11, 80)),
    "spider": ((-386, 146, 11, 266, 503, -9, 91), (5, 13, 300, 215, 525, 20, 68)),
    "lc70": ((-494, 5, -194, 100, 454, -5, 84), (45, 5, 369, 62, 478, 3, 78)),
    "g63": ((-502, 4, -185, 103, 480, -5, 85), (39, 4, 363, 62, 490, 3, 80)),
    "s63": ((-479, 96, -88, 187, 664, -6, 91), (7, 4, 332, 108, 556, 12, 84)),
    "bodo": ((-451, 113, -74, 206, 610, -6, 89), (1, 74, 324, 156, 546, 12, 84)),
    "rs3": ((-472, 106, -86, 188, 650, -7, 92), (8, 4, 320, 119, 545, 13, 83)),
    "rs6": ((-475, 127, -85, 203, 634, -7, 92), (5, 4, 326, 128, 547, 14, 82)),
    "rs7": ((-465, 163, -84, 239, 638, -7, 92), (6, 108, 334, 191, 542, 13, 83)),
    "golf6r": ((-490, 25, -124, 126, 612, -5, 85), (28, 4, 339, 69, 526, 4, 84)),
}


class Arm:
    """Fixed spindle, sprung arm of constant length and conforming beam blade."""

    def __init__(self, screen, config):
        x, y, c, d, length, park, sweep = config
        self.screen = screen
        self.x, self.y = x * 0.001, y * 0.001
        self.half = length * 0.0005
        self.start = atan2(d - y, c - x)
        self.park = radians(park)
        self.sweep = radians(sweep)
        p, n = screen.sample(self.x, self.y)
        self.base = p
        self.normal = n
        self.pin = add(p, mul(n, 0.034))
        self.radius = dist(self.pin, self.joint(c * 0.001, d * 0.001))
        self.arch = 0.019 if screen.up[1] < 0.7 else 0.006

    def joint(self, x, y):
        p, n = self.screen.sample(x, y)
        return add(p, mul(n, 0.027))

    def pose(self, phase):
        delta = self.sweep * phase
        a = self.start + delta
        r = self.radius
        # The sprung joint permits pitch. Solve for the intersection of
        # its constant-radius sphere and the normal-offset pane.
        for _ in range(5):
            x = self.x + r * cos(a)
            y = self.y + r * sin(a)
            end = self.joint(x, y)
            r += self.radius - dist(end, self.pin)
        self.end = end
        self.angle = self.park + delta
        self.center = (x, y)
        self.direction = norm(sub(end, self.pin))
        self.lift = cross(self.direction, norm(cross(self.normal, self.direction)))

    def lip(self, t):
        x, y = self.center
        delta = self.angle
        p, n = self.screen.sample(x, y)
        length = t * self.half
        if abs(length) < 1e-8:
            return p, n
        # Integrate arc length along the projected blade, including the
        # steeper wrap around the shoulders of the roadster.
        steps = max(1, round(abs(t) * 6))
        for _ in range(steps):
            amount = length / steps
            dx, dy = cos(delta), sin(delta)
            u = amount / hypot(1, dot(n, add(mul(X, dx), mul(self.screen.up, dy))) / dot(n, self.screen.out))
            for _ in range(2):
                q, _ = self.screen.sample(x + dx * u, y + dy * u)
                u *= abs(amount) / dist(q, p)
            x, y = x + dx * u, y + dy * u
            p, n = self.screen.sample(x, y)
        return p, n

    def lever(self, t):
        return add(blend(self.pin, self.end, t), mul(self.lift, self.arch * 4 * t * (1 - t)))


def dist(p, q):
    d = sub(p, q)
    return sqrt(dot(d, d))


# Frame positions are in metres. Component profiles are in millimetres.
STEPS = 24
SLICES = 20
LEVER = (0, 0.08, 0.20, 0.28, 0.5, 0.76, 0.93, 1)
LIP, STEEL, GRAPHITE, TRIM, SATIN, PIN, PAD, EDGE = range(8)
PALETTE = [
    "11141806c100ba00", "596271a15900da00", "252b35447700f200",
    "191d241a9400ea00", "525e705b6200f200", "868e9aac5200e400",
    "0d101418a300ad00", "778394865500ff00",
]


def matrix(p, t, n):
    b = norm(cross(n, t))
    return p, cross(b, n), b, n


def frames(arm, phase):
    arm.pose(phase)
    basis = [matrix(arm.base, X, arm.normal)]
    # Beam, spring rail and rubber share sections, including the end caps.
    pane = [arm.lip(t) for t in series(-1, 1, SLICES)]
    for i, (p, n) in enumerate(pane):
        tangent = sub(pane[min(i + 1, SLICES)][0], pane[max(i - 1, 0)][0])
        basis.append(matrix(p, tangent, n))
    for f in LEVER:
        basis.append(matrix(arm.lever(f), arm.direction, arm.lift))
    return basis


class Mesh:
    """One indexed topology. Each distinct corner belongs to a moving frame."""

    def __init__(self):
        self.vertices = {}
        self.indices = []

    def face(self, material, *corners):
        tri = []
        for f, p, n in corners:
            key = (f, *(round(v * 100) for v in p), *(round(v * 127) for v in n), material)
            tri.append(self.vertices.setdefault(key, len(self.vertices)))
        self.indices.extend(tri[:3])
        if len(tri) == 4:
            self.indices.extend((tri[0], tri[2], tri[3]))

    def loft(self, sections, finishes):
        """Longitudinal loft with closed ends and hard profile creases."""
        def corner(section, i, n):
            frame, x, profile = section
            return frame, (x, *profile[i]), n
        for a, b in zip(sections, sections[1:]):
            ring = a[2]
            for i, (y, z) in enumerate(ring):
                j = (i + 1) % len(ring)
                dy, dz = ring[j][0] - y, ring[j][1] - z
                n = norm((0, dz, -dy))
                self.face(finishes[i], corner(a, i, n), corner(a, j, n), corner(b, j, n), corner(b, i, n))
        for section, sign in ((sections[0], -1), (sections[-1], 1)):
            for i in range(1, len(section[2]) - 1):
                order = (0, i, i + 1) if sign > 0 else (0, i + 1, i)
                self.face(finishes[0], *(corner(section, k, mul(X, sign)) for k in order))

    def barrel(self, frame, center, axis, radius, half, finish, cap, count=10):
        """Axial spindle or transverse hinge with a contrasting exposed pin."""
        u = X
        v = cross(axis, u)
        ring = [add(mul(u, cos(t)), mul(v, sin(t))) for t in series(0, tau, count)[:-1]]

        def corner(i, s, flat=False):
            p = add(add(center, mul(axis, s * half)), mul(ring[i], radius))
            return frame, p, mul(axis, s) if flat else ring[i]

        for i in range(count):
            j = (i + 1) % count
            self.face(finish, corner(i, -1), corner(j, -1), corner(j, 1), corner(i, 1))
        for s in (-1, 1):
            for i in range(1, count - 1):
                order = (0, i, i + 1) if s > 0 else (0, i + 1, i)
                self.face(cap, *(corner(k, s, True) for k in order))

    def assembly(self, root):
        # Rubber boot, pedestal, rotating collar and recessed shaft fastener.
        self.barrel(root, (0, 0, 2), Z, 23, 9, PAD, TRIM, 14)
        self.barrel(root, (0, 0, 16), Z, 16, 7, STEEL, GRAPHITE, 12)
        self.barrel(root, (0, 0, 31), Z, 18, 12, GRAPHITE, TRIM, 12)
        self.barrel(root, (0, 0, 44), Z, 8, 2, STEEL, SATIN, 6)
        start = root + 1
        center = start + SLICES // 2
        lever = start + SLICES + 1

        # The lip is narrow at the contact line. A spring strip sits under
        # an asymmetric, tapered aerodynamic spoiler with a satin leading edge.
        rubber, beam = [], []
        for i in range(SLICES + 1):
            f = 1 - abs(2 * i / SLICES - 1)
            w = 7.6 + 2.6 * f
            rubber.append((start + i, 0, [(-0.95, 0.36), (0.95, 0.36), (3.3, 6.5), (-3.3, 6.5)]))
            beam.append((start + i, 0, [
                (-w, 5.6), (w, 5.6), (w, 8.1), (0.48 * w, 10.4), (-0.22 * w, 13 + 5 * f),
                (-0.68 * w, 13 + 5 * f), (-w, 8.1)]))
        self.loft(rubber, [LIP] * 4)
        self.loft(beam, [TRIM, STEEL, TRIM, GRAPHITE, EDGE, TRIM, STEEL])

        def case(w, low, high):
            bevel = min(3, 0.50 * w)
            return [(-w, low), (w, low), (w, high - bevel), (w - bevel, high),
                    (bevel - w, high), (-w, high - bevel)]

        for node, side in ((start, -1), (start + SLICES, 1)):
            self.loft([(node, x, case(9, 4.6, 15)) for x in sorted((-10 * side, 2 * side))],
                      [TRIM, TRIM, GRAPHITE, GRAPHITE, GRAPHITE, TRIM])
        # Clip and articulated knuckle surround the exact arm endpoint.
        self.loft([(center, x, case(w, 9, h)) for x, w, h in
                   [(-33, 10, 19), (-19, 13, 31), (10, 13, 33), (28, 11, 21)]],
                  [TRIM, GRAPHITE, SATIN, GRAPHITE, SATIN, GRAPHITE])
        self.barrel(center, (0, 0, 27), Y, 5.6, 13.7, TRIM, PIN, 8)
        self.barrel(lever + 2, (0, 0, 0), Y, 6.4, 12.6, GRAPHITE, STEEL, 8)
        profile = [(14, 9), (14, 9), (11, 8), (9, 6), (7, 5), (6, 4), (5, 4), (5, 4)]
        self.loft([(lever + i, 0, case(w, -h, h)) for i, (w, h) in enumerate(profile)],
                  [TRIM, GRAPHITE, SATIN, GRAPHITE, SATIN, GRAPHITE])
        self.loft([(lever + i, 0, case(w, 3, 7)) for i, w in [(3, 5), (4, 4), (5, 3), (6, 3)]],
                  [TRIM, GRAPHITE, STEEL, SATIN, STEEL, GRAPHITE])



NODES = 1 + SLICES + 1 + len(LEVER)


def topology():
    mesh = Mesh()
    for i in range(2):
        mesh.assembly(i * NODES)
    data = bytearray(struct.pack("<4sBBHH", b"WIT1", 2 * NODES, len(PALETTE),
                                 len(mesh.vertices), len(mesh.indices)))
    data.extend(bytes.fromhex("".join(PALETTE)))
    for row in mesh.vertices:
        data.extend(struct.pack("<B3h3bB", *row))
    data.extend(struct.pack(f"<{len(mesh.indices)}H", *mesh.indices))
    return gzip.compress(data, compresslevel=9, mtime=0)


def generate(name):
    screen = Screen(ASSETS / (name + ".pcar"))
    arms = [Arm(screen, a) for a in RIG[name]]
    data = bytearray(struct.pack("<4sBBH", b"WIP1", STEPS + 1, 2 * NODES, 0))
    # Delta-coded positions (0.1 mm) and signed unit vectors. The lateral
    # axis is the cross product of normal and tangent, calculated at load.
    last = [0] * (2 * NODES * 9)
    for phase in series(0, 1, STEPS):
        row = []
        for arm in arms:
            for p, t, _, n in frames(arm, phase):
                row.extend(round(x * 10000) for x in p)
                row.extend(round(x * 32767) for x in (*t, *n))
        assert len(row) == len(last)
        data.extend(struct.pack(f"<{len(row)}h", *(v - p for v, p in zip(row, last))))
        last = row
    return gzip.compress(data, compresslevel=9, mtime=0)


if __name__ == "__main__":
    (ASSETS / "wipers.wit").write_bytes(topology())
    for name in sys.argv[1:] or FLEET:
        payload = generate(name)
        (ASSETS / (name + ".wip")).write_bytes(payload)
        print(name, len(payload), "bytes", flush=True)

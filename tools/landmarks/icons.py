"""Six handcrafted Hamburg landmarks. No photographs are embedded.

Footprint checks against OpenStreetMap contributors (ODbL) and Hamburg's
LoD3 city model (LGV). The shapes and surface details are our own
approximations for the driving map, in metres above local ground.
"""

from math import atan2, cos, degrees, hypot, pi, radians, sin, sqrt

TAU = 2 * pi
GOLD = "#e9c375"
LIMESTONE = "#d4c2a8"
TRIM = "#e4d8c0"
SHADOW = "#8d7e71"
DARK = "#28333a"
GLASS = "#415460"
COPPER = "#68a396"
PATINA = "#4d837b"
SLATE = "#3e4b54"


class Part:
    """Horizontal local frame. Façade details project away from the -Y face."""

    def __init__(self, m, x=0, y=0, angle=0):
        self.m = m
        self.x, self.y, self.angle = x, y, angle
        self.c, self.s = cos(radians(angle)), sin(radians(angle))

    def p(self, x, y, z):
        return self.x + x * self.c - y * self.s, self.y + x * self.s + y * self.c, z

    def turn(self, x, y, angle=0):
        return Part(self.m, *self.p(x, y, 0)[:2], self.angle + angle)

    def tri(self, a, b, c, color):
        self.m.tri(self.p(*a), self.p(*b), self.p(*c), color)

    def quad(self, a, b, c, d, color):
        self.m.quad(self.p(*a), self.p(*b), self.p(*c), self.p(*d), color)

    def box(self, x, y, lo, hi, w, d, col):
        self.m.box(self.p(x, y, (lo + hi) / 2), (w, d, hi - lo), col, yaw=self.angle)

    def panel(self, x, y, lo, hi, w, col, lit=False):
        self.m.glow = lit
        self.quad(
            (x - w / 2, y, lo), (x + w / 2, y, lo), (x + w / 2, y, hi), (x - w / 2, y, hi), col
        )
        self.m.glow = False

    def sides(self, w, d):
        return [
            self.turn(0, -d / 2),
            self.turn(w / 2, 0, 90),
            self.turn(0, d / 2, 180),
            self.turn(-w / 2, 0, -90),
        ]

    def cone(self, x, y, lo, hi, r1, r2, col, n=12):
        self.m.frustum(self.p(x, y, 0)[:2], lo, hi, r1, r2, n, col)

    def hip(self, x, y, lo, hi, w, d, w2, d2, col):
        """Four sides and cap of a hipped roof or tapering tower."""

        def corners(a, b, z):
            return [
                (x + u * a / 2, y + v * b / 2, z) for u, v in ((-1, -1), (1, -1), (1, 1), (-1, 1))
            ]

        a, b = corners(w, d, lo), corners(w2, d2, hi)
        for i in range(-1, 3):
            self.quad(a[i], a[i + 1], b[i + 1], b[i], col)
        self.quad(*b, col)

    def arch(self, x, y, z, w, h, col, peak=0.5, lit=False):
        # Shallow, rounded and pointed arches share the same spring line.
        r = w / 2
        spring = z + h - peak * w
        self.panel(x, y, z, spring, w, col, lit)
        self.m.glow = lit
        prev = (x + r, y, spring)
        for i in range(1, 9):
            a = pi * i / 8
            f = 1 - abs(cos(a))
            cur = (x + r * cos(a), y, spring + w * (0.5 * sin(a) + (peak - 0.5) * f * f))
            self.tri((x, y, spring), prev, cur, col)
            prev = cur
        self.m.glow = False

    def disc(self, x, y, z, r, col, n=32):
        prev = (x + r, y, z)
        for i in range(1, n + 1):
            a = TAU * i / n
            point = (x + r * cos(a), y, z + r * sin(a))
            self.tri((x, y, z), prev, point, col)
            prev = point

    def stroke(self, x, y, z, x2, z2, w, col):
        k = 0.5 * w / hypot(x2 - x, z2 - z)
        a, b = (z2 - z) * k, (x - x2) * k
        self.quad(
            (x + a, y, z + b), (x2 + a, y, z2 + b), (x2 - a, y, z2 - b), (x - a, y, z - b), col
        )

    def clock(self, x, z, r, light=False):
        metal = DARK if light else GOLD
        self.disc(x, -0.1, z, r * 1.07, metal)
        self.m.glow = light
        self.disc(x, -0.17, z, r, "#efe7d5" if light else "#20252a")
        self.m.glow = not light
        for i in range(12):
            a = TAU * i / 12
            l = r * (0.69 if i % 3 == 0 else 0.76)
            self.stroke(
                x + l * sin(a),
                -0.23,
                z + l * cos(a),
                x + 0.94 * r * sin(a),
                z + 0.94 * r * cos(a),
                r * 0.072,
                metal,
            )
        for a, l in ((-pi * 0.34, 0.57), (pi * 0.32, 0.8)):
            self.stroke(
                x - r * 0.11 * sin(a),
                -0.28,
                z - r * 0.11 * cos(a),
                x + r * l * sin(a),
                z + r * l * cos(a),
                r * 0.079,
                metal,
            )
        self.disc(x, -0.32, z, r * 0.099, metal, 12)
        self.m.glow = False

    def cross(self, x, y, z, h, col):
        self.box(x, y, z, z + h, h * 0.075, h * 0.075, col)
        self.box(x, y, z + 0.65 * h, z + 0.74 * h, 0.63 * h, h * 0.08, col)

    def rod(self, a, b, r, col, n=5):
        """Faceted beam between two arbitrary 3D points."""
        vx, vy, vz = (q - p for p, q in zip(a, b))
        length = sqrt(vx * vx + vy * vy + vz * vz)
        angle = atan2(vy, vx)
        k = vz / length
        u = (-sin(angle), cos(angle), 0)
        v = (-k * cos(angle), -k * sin(angle), hypot(vx, vy) / length)

        def at(p, i):
            s, c = sin(TAU * i / n), cos(TAU * i / n)
            return tuple(x + r * (y * c + z * s) for x, y, z in zip(p, u, v))

        for i in range(n):
            self.quad(at(a, i), at(a, i + 1), at(b, i + 1), at(b, i), col)


def edge(part, a, b):
    dx, dy = b[0] - a[0], b[1] - a[1]
    return part.turn((a[0] + b[0]) / 2, (a[1] + b[1]) / 2, degrees(atan2(dy, dx))), hypot(dx, dy)


# https://www.hamburg.de/tourismus/sehenswuerdigkeiten/michel-hamburg-306340
# https://de.wikipedia.org/wiki/Hauptkirche_Sankt_Michaelis_(Hamburg)
def build_michel(m):
    m.lon, m.lat = 9.978889, 53.548333
    m.osm = [
        "w22731336",
        "w361423181",
        "w697355085",
        "w697355088",
        "w697355087",
        "w361423190",
        "w697355086",
        "w314911907",
        "w361423189",
        "w314906417",
        "w314906416",
        "w362567699",
        "w361774959",
        "w362225607",
        "w361774960",
        "w361774961",
        "w361423180",
        "w361423186",
        "w361423184",
        "w1028649735",
        "w1028649734",
        "w1028649733",
        "w1028649732",
        "w1028649731",
        "w361423188",
        *[f"w{i}" for i in range(361423794, 361423801)],
    ]
    q = Part(m, 5, 8, 3.2)
    brick, stone, tile, lead = "#a15d49", "#e9d8bd", "#815244", "#48494a"
    # Nave, projecting transepts, clipped semi-octagonal apse.
    outline = [
        (-26, -16),
        (-12.6, -16),
        (-12.65, -24.4),
        (-7.5, -24.46),
        (-7.5, -26),
        (7.5, -26),
        (7.5, -24.43),
        (12.62, -24.4),
        (12.6, -16),
        (23, -16),
        (31.5, -7),
        (31.5, 7),
        (23, 16),
        (12.6, 16),
        (12.64, 24.4),
        (7.5, 24.43),
        (7.5, 26),
        (-7.5, 26),
        (-7.5, 24.46),
        (-12.61, 24.4),
        (-12.6, 16),
        (-26, 16),
    ]
    outline2 = [q.p(x, y, 0)[:2] for x, y in outline]
    m.extrude(outline2, 0, 23, brick)
    m.extrude(outline2, 23, 24, stone)
    for side in (-1, 1):
        q.quad((-26, side * 16, 24), (23, side * 16, 24), (17, 0, 37.45), (-26, 0, 37.45), tile)
        m.detail = True
        for k in (-19, -15, 15, 19):
            q.rod((k, side * 16, 24), (min(17, k), 0, 37.45), 0.09, "#74453b", 4)
    m.detail = False
    q.hip(0, 0, 24, 37.6, 25.4, 49.5, 0.25, 32, tile)
    # Radial roof facets over the choir.
    for a, b in zip(outline[8:13], outline[9:13]):
        q.tri((*a, 23.98), (*b, 23.98), (17, 0, 37.45), tile)
    for i, (a, b) in enumerate(zip(outline, outline[1:] + outline[:1])):
        f, w = edge(q, a, b)
        f.box(0, 0, 1.8, 2.4, w, 0.42, stone)
        f.box(0, 0, 22.3, 23.3, w, 0.85, stone)
        if w < 4:
            continue
        count = round(w / 5.3)
        for j in range(count):
            x = w * ((j + 0.5) / count - 0.5)
            f.arch(x, -0.12, 4, 3.15, 15, stone)
            f.arch(x, -0.18, 4.45, 2.55, 14.18, "#485259", lit=j % 2 == 0)
            m.detail = True
            f.panel(x, -0.24, 4.4, 18.55, 0.14, stone)
            for k in range(4):
                z = 6.9 + 2.9 * k
                f.panel(x, -0.25, z, z + 0.11, 2.52, stone)
            m.detail = False
        for j in range(count + 1):
            x = w * (j / count - 0.5)
            f.box(x, 0, 2.4, 22.35, 0.76, 0.93, "#b06952")
            f.box(x, 0, 20.9, 21.5, 1.11, 1.21, stone)
            f.box(x, 0, 2.35, 3.18, 1.18, 1.12, stone)
        if i in (4, 16):
            f.tri((-8, -0.25, 24), (8, -0.25, 24), (0, -0.25, 29.3), stone)
            f.tri((-6.15, -0.35, 24.4), (6.15, -0.35, 24.4), (0, -0.35, 28.3), brick)
            for u in (-8, 8):
                f.quad((u, -0.24, 24), (u, 5, 24), (0, 5, 29.3), (0, -0.24, 29.3), tile)
            f.disc(0, -0.45, 25.9, 1.17, stone, 20)
            f.disc(0, -0.55, 25.9, 0.87, DARK, 20)
            for x in (-7.9, 7.9):
                f.rod((x, -0.27, 24), (0, -0.27, 29.3), 0.31, stone)
            f.box(0, 0, 0, 9.3, 7, 2.75, brick)
            f.arch(0, -1.47, 0, 3.35, 7.75, DARK)
            for x in (-2.45, 2.45):
                f.cone(x, -1.68, 0, 8.7, 0.37, 0.31, stone)
            f.box(0, -0.3, 8.7, 9.5, 7.7, 3.5, stone)
            f.hip(0, -0.3, 9.5, 11, 7.85, 3.7, 0.3, 0.2, SLATE)
    # Low dormers along the terra-cotta roof.
    for sign in (-1, 1):
        for x in (-20, -15, 15, 20):
            q.box(x, sign * 12, 25.6, 28.5, 1.9, 3.8, lead)
            q.hip(x, sign * 12, 28.5, 29.5, 2.25, 4, 0.1, 3.5, tile)
        for y in (-18, 18):
            q.box(sign * 9, y, 25, 28.4, 3.1, 2.1, lead)
            q.hip(sign * 9, y, 28.4, 29.55, 3.6, 2.25, 3, 0.1, tile)
    # Square red-brick base and dark copper belfry.
    t = q.turn(-30, -0.3)
    t.box(0, 0, 0, 40.5, 19.5, 19.5, brick)
    for s in t.sides(19.5, 19.5):
        for x in (-8.56, -6.8, 6.8, 8.56):
            s.box(x, 0, 1.6, 39.75, 1.1, 0.95, "#b96c57")
            s.box(x, 0, 37.45, 39.5, 1.58, 1.25, stone)
        s.arch(0, -0.09, 2, 5.2, 15, stone)
        s.arch(0, -0.2, 2.25, 4.4, 14.25, DARK)
        for z in (21.5, 31.8):
            s.arch(0, -0.18, z, 3.1, 4.5, stone)
            s.arch(0, -0.27, z + 0.34, 2.52, 3.9, GLASS)
        s.box(0, -0.2, 27.7, 28, 5, 0.75, stone)
    portal = t.turn(-9.75, 0, -90)
    for x in (-5.9, -4.7, 4.7, 5.9):
        portal.cone(x, -1.6, 0, 12.4, 0.51, 0.44, stone, 10)
    portal.box(0, -0.8, 12, 13, 13.8, 3, stone)
    portal.tri((-7, -2.35, 13), (7, -2.35, 13), (0, -2.35, 17), stone)
    for z, h, w, col in [
        (0, 2, 20.2, stone),
        (39, 40, 20.7, stone),
        (40, 42, 21.7, TRIM),
        (42, 43.3, 20, stone),
        (43.3, 44, 21, TRIM),
        (44, 45, 19.6, lead),
    ]:
        t.box(0, 0, z, h, w, w, col)
    t.hip(0, 0, 45, 68, 17.4, 17.4, 15.2, 15.2, lead)
    for side in t.sides(15, 15):
        for x in (-6.6, -5.7, 5.7, 6.6):
            side.rod((x * 1.11, -1.18, 44), (x, -0.1, 68), 0.34, "#666361")
        for z, off in ((46, -1.27), (53, -0.94), (60, -0.65)):
            side.box(0, off + 0.35, z, z + 5.25, 4.4, 1.2, "#62615e")
            side.arch(0, off - 0.34, z + 0.55, 2.9, 4.15, DARK)
            side.box(0, off, z + 5.1, z + 5.55, 4.8, 1.1, "#89817a")
            for n in range(5):
                side.panel(0, off - 0.46, z + 1 + n * 0.51, z + 1.15 + n * 0.51, 2.9, "#76726e")
    t.box(0, 0, 67, 68.5, 18.5, 18.5, DARK)
    t.box(0, 0, 68.5, 81.7, 14.8, 14.8, lead)
    for side in t.sides(14.8, 14.8):
        for x in (-6.4, 6.4):
            side.box(x, 0, 68.5, 81.7, 0.74, 0.56, "#626562")
        side.clock(0, 75, 4.02)
    # 83 m platform, lantern of eight paired columns, curved dome, weather vane.
    for lo, hi, r, r2, col in [
        (81, 82.4, 10.45, 11.55, DARK),
        (82.4, 83.1, 11.6, 11.6, "#75746b"),
        (83.1, 83.95, 10.45, 10.45, lead),
        (83.95, 84.6, 10.6, 10.6, DARK),
    ]:
        t.cone(0, 0, lo, hi, r, r2, col, 32)
    for k in range(8):
        u = t.turn(0, 0, k * 45)
        for x in (-1.02, 1.02):
            u.cone(x, -5.9, 84.5, 97.8, 0.53, 0.42, lead, 8)
            u.cone(x, -5.9, 84.45, 85.6, 0.64, 0.65, "#827971", 8)
            u.cone(x, -5.9, 97, 98.05, 0.46, 0.77, "#75756e", 8)
        u.rod((-2.54, -6.36, 95.4), (-1.3, -6.36, 97.85), 0.27, lead)
        u.rod((2.54, -6.36, 95.4), (1.3, -6.36, 97.85), 0.27, lead)
    m.glow = True
    t.cone(0, 0, 84.65, 84.94, 8.35, 8.35, "#d0b894", 24)
    m.glow = False
    t.cone(0, 0, 84.5, 98, 1.4, 1.15, "#696761")
    dome = [
        (97.8, 7.2),
        (98.85, 8.3),
        (99.5, 8.45),
        (100.45, 7.72),
        (103, 7.45),
        (105, 6.95),
        (107.2, 5.85),
        (109.1, 4.4),
        (110.4, 2.55),
    ]
    for i, ((z, r), (h, s)) in enumerate(zip(dome, dome[1:])):
        t.cone(0, 0, z, h, r, s, DARK if i < 2 else "#52625f", 24)
        if i >= 3:
            m.detail = True
            for a in range(0, 360, 30):
                u = t.turn(0, 0, a)
                u.rod((0, -r, z), (0, -s, h), 0.075, "#82877b", 4)
            m.detail = False
    for a in range(0, 360, 45):
        t.turn(0, 0, a).cone(0, -1.92, 110.4, 112.8, 0.21, 0.21, lead, 6)
    for z, h, r, s, col in [
        (112.75, 113.4, 3.1, 3.1, lead),
        (113.4, 114.4, 2.65, 1.4, lead),
        (114.4, 121.8, 1.45, 0.59, lead),
        (121.8, 126.1, 0.57, 0.23, "#738e82"),
        (126.1, 132.14, 0.16, 0.11, GOLD),
        (126.2, 127, 0.51, 0.52, GOLD),
    ]:
        t.cone(0, 0, z, h, r, s, col)
    t.panel(1.1, 0, 129.3, 131.3, 2.1, GOLD)
    t.tri((2.15, 0, 129.3), (2.15, 0, 131.3), (4.36, 0, 130.3), GOLD)


# https://www.elbphilharmonie.de/en/elbphilharmonie
# Upper corners and undulations checked against Hamburg LGV LoD3,
# DEHHALKAJ0000pTk. Heights are relative to the plaza at 37 m.
def _wave(t, crests):
    for (a, z, drop), (b, h, _) in zip(crests, crests[1:]):
        if t <= b + 1e-8:
            f = (t - a) / (b - a)
            return z + (h - z) * f - 4 * drop * f * (1 - f)
    return crests[-1][1]


def _roof(u, v):
    # A patch interpolating four different scalloped cornices. The grand hall
    # lifts the centre, with a much lower saddle over the eastern lobby.
    south = _wave(u, [(0, 110, 8.9), (0.327, 101.2, 11.3), (0.702, 90.1, 6.1), (1, 84.5, 0)])
    north = _wave(u, [(0, 103, 6.8), (0.277, 101, 9.5), (0.72, 89, 4.2), (1, 84.3, 0)])
    west = _wave(v, [(0, 110, 6.1), (1, 103, 0)])
    east = _wave(v, [(0, 84.5, 5.9), (0.54, 88.3, 6.4), (1, 84.3, 0)])
    side = (1 - v) * south + v * north
    blend = (1 - u) ** 5 * (west - (110 - 7 * v)) + u**4 * (east - (84.5 - 0.2 * v))
    crown = min(1.0, 4 * u * (1 - u)) * sin(pi * v) * max(0, 10 - 65 * (u - 0.48) ** 2)
    return side + blend + crown


def build_elphi(m):
    m.lon, m.lat = 9.984194, 53.541417
    m.osm = ["w525401027", "w24981342", "w527238887", "w527238886"]
    q = Part(m, 0, 0, 4.4)
    outline = [(-62, -2.2), (46.4, -66.5), (46.4, 19.4), (-62, 19.4)]

    def shape(f=1):
        return [q.p(x * f, (y + 8) * f - 8, 0)[:2] for x, y in outline]

    m.extrude(shape(), 0, 36.4, "#a45239")
    m.extrude(shape(1.007), 0, 3.8, "#827469")
    # Warehouse coping, continuous courses and corner trim.
    m.extrude(shape(1.005), 4.13, 4.36, "#cc8863")
    m.extrude(shape(1.005), 34.25, 34.87, "#8b432d")
    m.extrude(shape(1.006), 36.4, 37.25, "#d7cdb5")
    m.extrude(shape(0.907), 37.2, 41.8, "#172933")
    m.extrude(shape(1.004), 41.63, 42.4, "#88989d")
    for idx, (a, b) in enumerate(zip(outline, outline[1:] + outline[:1])):
        wall, w = edge(q, a, b)
        # Masonry, expansion joints, cargo openings and service strips.
        count = round(w / 5.15)
        for j in range(count):
            x = w * ((j + 0.5) / count - 0.5)
            if j % 5 == 1 and idx != 3:
                wall.panel(x, -0.1, 3.85, 36.35, 2.1, "#67473c")
                for k in range(7):
                    wall.panel(x, -0.2, 4.6 + k * 4.38, 7.88 + k * 4.38, 1.22, "#27353b")
                wall.box(x, 0, 4, 36.25, 0.25, 0.6, "#75503e")
            else:
                for k in range(6):
                    z = 7.6 + 4.4 * k
                    wall.panel(
                        x, -0.12, z, z + 1.1, 1.12, "#362d2b", lit=(j * 37 + k * 13) % 31 == 0
                    )
                    wall.panel(x, -0.2, z, z + 0.09, 1.2, "#d3a989")
            if idx in (1, 3) and j % 2 == 0:
                wall.panel(x, -0.1, 0.2, 3.45, 3.4, DARK)
            if idx == 0 and j % 4 == 0:
                wall.panel(x, -0.12, 3, 7.2, 3.3, "#513a35")
        if idx == 1:
            wall.panel(0, -0.24, 0, 5.8, 24, DARK)
        if idx == 3:
            wall.panel(0, -0.23, 25.8, 30.34, 8.1, DARK)
        for k in range(round(w / 3.2)):
            x = w * ((k + 0.5) / round(w / 3.2) - 0.5)
            wall.panel(x, -0.08, 37.35, 37.99, 2.95, "#b3c5bf", lit=k % 3 == 0)
            m.detail = True
            wall.box(x - 1.6, 0.02, 37.2, 38.52, 0.083, 0.15, "#99a5a9")
            m.detail = False
        wall.box(0, 0, 38.44, 38.55, w, 0.15, "#c1d5dc")

        # The tapered glass rises in vertical bays whose heads follow the
        # roof exactly. Both bulging panels and inset balcony openings are
        # real meshes, with intermittent opaque night-light triangles.
        def height(t):
            return _roof(*[(t, 0), (1, t), (1 - t, 1), (0, 1 - t)][idx])

        bays = round(w / 3.43)
        for j in range(bays):
            x0 = w * (j / bays - 0.5)
            x1 = w * ((j + 1) / bays - 0.5)
            h0, h1 = height(j / bays), height((j + 1) / bays)
            wall.quad((x0, 0, 42.3), (x1, 0, 42.3), (x1, 0, h1), (x0, 0, h0), "#31465b")
            wall.quad(
                (x0, -0.08, h0 - 0.65),
                (x1, -0.08, h1 - 0.65),
                (x1, -0.08, h1),
                (x0, -0.08, h0),
                "#d0dce1",
            )
            base = 42.45
            k = 0
            while base < min(h0, h1) - 0.55:
                z0, z1 = min(h0 - 0.65, base + 3.46), min(h1 - 0.65, base + 3.46)
                if z0 <= base or z1 <= base:
                    break
                key = (j * 31 + k * 273 + idx * 177 + j * k * 47 + k * k * 7) % 97
                # Reflection across the curved crown, with a diffuse bright
                # strip lower on the façade and a darker band to the west.
                t = (base - 42) / 67
                tint = (
                    0.65 + 0.35 * sin(j * 0.172 + k * 0.28 + idx) + 0.15 * sin(j * 0.39 - k * 0.22)
                ) * 19
                shift = (key - 46) * 0.26 + tint + (15 if idx == 0 else 0)
                c = (103 - 38 * t + shift, 145 - 40 * t + shift, 168 - 32 * t + shift)
                x = (x0 + x1) / 2
                top = min(z0, z1)
                if key % 6 == 0 and top - base > 2.65:
                    wall.quad(
                        (x0 + 0.055, -0.075, base),
                        (x1 - 0.055, -0.075, base),
                        (x1 - 0.055, -0.075, z1),
                        (x0 + 0.055, -0.075, z0),
                        c,
                    )
                    m.detail = True
                    wall.arch(x, -0.16, base + 0.24, 2.38, 2.75, DARK, 0.43, lit=key % 4 == 0)
                    # Flared lower rim of a balcony, folded at the lip.
                    wall.quad(
                        (x - 1.25, -0.2, base + 0.14),
                        (x + 1.25, -0.2, base + 0.14),
                        (x + 1.08, -0.43, base + 0.88),
                        (x - 1.08, -0.43, base + 0.88),
                        "#b2c7cb",
                    )
                    m.detail = False
                elif key % 4 == 0:
                    wall.quad(
                        (x0 + 0.055, -0.065, base),
                        (x, -0.39, base),
                        (x, -0.43, (z0 + z1) / 2),
                        (x0 + 0.055, -0.065, z0),
                        c,
                    )
                    wall.quad(
                        (x, -0.39, base),
                        (x1 - 0.055, -0.065, base),
                        (x1 - 0.055, -0.065, z1),
                        (x, -0.43, (z0 + z1) / 2),
                        tuple(v + 22 for v in c),
                    )
                else:
                    wall.quad(
                        (x0 + 0.055, -0.065, base),
                        (x1 - 0.055, -0.065, base),
                        (x1 - 0.055, -0.065, z1),
                        (x0 + 0.055, -0.065, z0),
                        c,
                    )
                    if key % 5 == 0 and top - base > 2.9:
                        wall.panel(
                            x, -0.19, base + 0.56, base + 2.42, 1.56, "#465d69", lit=key % 10 == 0
                        )
                k += 1
                base += 3.57
            wall.panel(x0, -0.09, 42.4, h0 - 0.1, 0.087, "#dde3dd")
        if idx in (0, 2):
            # Two vaulted cutaways over the public plaza.
            x = w * (0.175 if idx == 0 else -0.097)
            height_ = 10 if idx == 0 else 19
            wall.arch(x, -0.49, 41.6, 16.9, height_, "#e5e5d9", 0.48)
            wall.arch(x, -0.57, 41.45, 15.65, height_ - 0.9, "#767e7f", 0.49)
            wall.arch(x, -0.64, 41.38, 14.4, height_ - 2, "#3e4b54", 0.49)

    def roof(u, v):
        return ((108.4 * u - 62), 19.4 * v + (-2.2 - 64.3 * u) * (1 - v), _roof(u, v))

    nx, ny = 48, 24
    for i in range(nx):
        for j in range(ny):
            u, v = i / nx, j / ny
            a, b, c, d = (
                roof(u, v),
                roof(u + 1 / nx, v),
                roof(u + 1 / nx, v + 1 / ny),
                roof(u, v + 1 / ny),
            )
            q.quad(a, b, c, d, "#e7e6db" if (i + j) % 3 else "#e3e1d8")
            if i % 2 == 1 and j % 2 == 0 and i > 1:
                # The white disc field is abstracted to alternating diamonds
                # on the surface, always below the highest roof peak.
                m.detail = True
                mid = tuple((a[k] + c[k]) / 2 for k in range(3))

                def inset(p):
                    return tuple(
                        0.52 * s + 0.48 * r + (0.12 if n == 2 else 0)
                        for n, (s, r) in enumerate(zip(p, mid))
                    )

                q.quad(*(inset(p) for p in (a, b, c, d)), "#fffdf3")
                m.detail = False


# https://www.hamburg.de/tourismus/sehenswuerdigkeiten/fernsehturm-323048
# https://de.wikipedia.org/wiki/Heinrich-Hertz-Turm
def build_fernsehturm(m):
    m.lon, m.lat = 9.975833, 53.563056
    m.osm = [
        *[f"w{i}" for i in range(248543788, 248543793)],
        *[f"w{i}" for i in range(284408093, 284408099)],
    ]
    q = Part(m, -1.13, 8.05)
    chalk, concrete, alloy, beacon = "#e5e2da", "#c7c3ba", "#8f9da3", "#b74535"
    q.cone(0, 0, 0, 204.5, 8.25, 3, concrete, 48)
    q.cone(0, 0, 0, 2.4, 10.15, 8.21, SHADOW, 40)
    for i in range(4):
        u = q.turn(0, 0, i * 90)
        u.box(0, -8.12, 0.1, 7.8, 3.8, 1.3, concrete)
        u.panel(0, -8.85, 0.1, 6.6, 2.65, DARK)
        for level in range(10):
            z = 11 + level * 10
            u.panel(0, -(8.35 - z * 0.0257), z, z + 1.79, 0.98, SHADOW)
    # Rotating restaurant and viewing level, then the separate technical deck.
    for z, b, t, r, col in [
        (117.5, 123.5, 5.1, 14.4, concrete),
        (123.5, 124.4, 14.5, 14.5, chalk),
        (124.4, 126.6, 14.3, 14.9, DARK),
        (126.6, 127.4, 15.25, 15.25, chalk),
        (127.4, 130.3, 14.8, 15.55, "#263843"),
        (130.3, 131.65, 16.08, 16.08, chalk),
        (131.65, 132.05, 16.08, 15.97, alloy),
        (132.05, 134.25, 15.97, 4.77, concrete),
        (143.4, 150.1, 4.65, 19.37, concrete),
        (150.1, 151.1, 19.4, 19.4, chalk),
        (151.1, 151.82, 19.3, 19.3, alloy),
        (151.82, 152.82, 19.4, 19.4, chalk),
        (152.82, 155.43, 19.35, 19.35, DARK),
        (155.43, 157.41, 19.4, 19.4, chalk),
        (157.41, 158.02, 19.4, 19.4, alloy),
        (158.02, 160.55, 19.4, 5.68, concrete),
        (160.55, 161.38, 5.68, 5.68, alloy),
    ]:
        q.cone(0, 0, z, b, t, r, col, 48)
    m.detail = True
    for i in range(48):
        u = q.turn(0, 0, i * 7.5)
        for z, h, a, b in [
            (124.4, 126.6, 14.31, 14.91),
            (127.4, 130.3, 14.81, 15.56),
            (152.8, 155.5, 19.37, 19.37),
        ]:
            u.rod((0, -a, z), (0, -b, h), 0.112, alloy, 4)
        if i % 4 == 0:
            u.panel(1.16, -19.44, 153.3, 155, 1.26, "#70858d", lit=True)
        if i % 6 == 0:
            u.cone(0, -17.35, 158.1, 160.23, 0.12, 0.12, alloy, 5)
    m.detail = False
    for j, (z, r) in enumerate(
        [(166, 8.25), (175, 11), (182.7, 10.25), (190.3, 9.5), (198, 8.75), (204.5, 8)]
    ):
        q.cone(0, 0, z - 1.6, z, 3.97, r, concrete, 28)
        q.cone(0, 0, z, z + 0.51, r, r, chalk, 28)
        # Recessed platform railings and individual microwave antennas.
        for i in range(18):
            u = q.turn(0, 0, i * 20 + j * 17)
            m.detail = True
            u.box(0, -r + 0.31, z + 0.51, z + 1.4, 0.11, 0.11, alloy)
            u.box(0, -r + 0.31, z + 1.35, z + 1.45, r * 0.36, 0.1, alloy)
            m.detail = False
            if j < 5 and (j * 5 + i * 7) % 13 < 5:
                rr = 0.55 + ((j * 7 + i * 19) % 12) * 0.088
                u.box(0, -r + 1.4, z + 0.51, z + 2.7, 0.24, 0.31, SLATE)
                u.rod((0, -r + 1.45, z + 2.7), (0, -r - 0.08, z + 2.7), rr, "#839299", 10)
                u.disc(0, -r - 0.15, z + 2.7, rr, chalk, 12)
        if j == 0:
            q.cone(0, 0, z + 1, z + 6.46, 7.96, 7.96, "#63918d", 32)
    # Hexagonal open lattice, two service crowns and striped mast extension.
    q.cone(0, 0, 204.5, 251.3, 1.07, 0.83, alloy, 12)
    for k in range(12):
        z = 205 + k * 3.85
        col = beacon if (k // 2) % 2 == 0 else chalk
        r, s = 3.58 - 0.084 * k, 3.58 - 0.084 * (k + 1)
        for i in range(6):
            u = q.turn(0, 0, i * 60)
            u.rod((0, -r, z), (0, -s, z + 3.85), 0.21, col)
            u.rod((0, -r, z), (0.866 * s, -s / 2, z + 3.85), 0.135, col, 4)
            u.rod((0, -r, z), (-0.866 * s, -s / 2, z + 3.85), 0.135, col, 4)
            u.rod((0, -r, z), (0.866 * r, -r / 2, z), 0.13, col, 4)
    for z, r in [(227, 4.43), (250.8, 3.56)]:
        q.cone(0, 0, z - 0.9, z, r, r, chalk, 12)
        q.cone(0, 0, z, z + 0.78, r, r, DARK, 12)
    for j in range(7):
        a, b = 251.15 + 4 * j, 251.15 + 4 * (j + 1)
        q.cone(0, 0, a, b, 1.28 - j * 0.04, 1.24 - j * 0.04, beacon if j % 2 == 0 else chalk, 16)
    m.glow = 2
    q.cone(0, 0, 279.1, 279.8, 1.12, 0.41, "#eb695b", 10)
    for z, r in ((158.2, 18.6), (205.1, 7.7), (251.6, 3.37)):
        for i in range(4):
            q.turn(0, 0, i * 90).cone(0, -r, z, z + 0.68, 0.37, 0.31, "#db574e", 6)
    m.glow = False


# https://www.mahnmal-st-nikolai.de/ausstellung-und-aussichtsturm/
# https://www.hamburg.de/tourismus/sehenswuerdigkeiten/nikolaikirche-314122
def build_nikolai(m):
    m.lon, m.lat = 9.99056, 53.54750
    m.osm = [
        "w380562777",
        "r2093989",
        "w110332499",
        "w313041226",
        "w313041227",
        "w380562775",
        "w380563892",
    ]
    q = Part(m, 6.1, 0.08, 2.1)
    stone, light, trim, brick, soot = "#615950", "#8e7d6a", "#ae9a7e", "#875541", "#423e3d"

    def point(u, x, y, base, h, w):
        u.box(x, y, base, base + h * 0.31, w, w, stone)
        u.box(x, y, base + h * 0.29, base + h * 0.36, 1.26 * w, 1.26 * w, light)
        u.hip(x, y, base + h * 0.36, base + h, w * 1.12, w * 1.12, 0.08, 0.08, stone)

    def gothic(u, x, y, base, w, h, r, col):
        # Genuinely open lancet with two curved arcs meeting in a cusp.
        for sign in (-1, 1):
            spring = base + h - w * 0.84
            points = [(x + sign * w * 0.5, y, base), (x + sign * w * 0.5, y, spring)]
            for j in range(1, 6):
                a = j * pi / 15
                points.append((x + sign * w * (cos(a) - 0.5), y, spring + w * 0.97 * sin(a)))
            for a, b in zip(points, points[1:]):
                u.rod(a, b, r, col, 5)

    # The former nave remains an open memorial. Ruined walls turn around
    # the choir, with only the old foundations on the southern edge.
    ground = [
        (-5, -6),
        (-1, -10),
        (10, -12),
        (42, -12),
        (42, -17),
        (53, -17),
        (53, -12.1),
        (62, -12.1),
        (70, -6.9),
        (73.5, 0.2),
        (70, 7.4),
        (63.4, 12.5),
        (57, 13.55),
        (11, 13.55),
        (5, 12),
        (-5, 7),
    ]
    m.extrude([q.p(x, y, 0)[:2] for x, y in ground], 0, 0.24, "#a19384")
    q.box(30, 0, 0.24, 0.31, 41.47, 11.8, "#b5a796")
    for s in (-1, 1):
        q.box(30.1, 6.27 * s, 0.23, 0.33, 41.75, 0.52, stone)
        for x in range(17, 48, 6):
            q.cone(x, s * 6.28, 0.25, 0.52, 1.32, 1.32, light, 8)
            q.cone(x, s * 6.28, 0.51, 0.71, 1.04, 1.04, stone, 8)
    q.box(43.6, -16.1, 0, 2.4, 19.5, 2.8, light)
    q.box(27, -11.65, 0, 1.4, 39, 1.9, light)
    for x in range(16, 49, 6):
        q.box(x, -12, 0.2, 2.9, 2.2, 3.8, stone)
    path = [
        (11, 13.55),
        (57, 13.55),
        (63.4, 12.5),
        (70, 7.4),
        (73.5, 0.2),
        (70, -6.9),
        (62, -12.1),
        (53, -12.1),
    ]
    for i, (a, b) in enumerate(zip(path, path[1:])):
        u, w = edge(q, a, b)
        levels = [9.4, 10.8, 11.6, 8.2, 8.4, 10.8, 7.65]
        h = levels[i]
        n = round(w / 6.5)
        u.box(0, 0, 0, 2.05, w, 1.4, stone)
        for j in range(n):
            x = w * ((j + 0.5) / n - 0.5)
            u.box(x - w * 0.5 / n, 0, 0, h + 1.55, 1.85, 2.95, light)
            u.box(x - w * 0.5 / n, 0, h + 1.55, h + 2.02, 2.04, 3.25, trim)
            u.box(x - w * 0.5 / n, 0, 0, 5.25, 2.37, 3.88, stone)
            if (i + j) % 3:
                u.box(x, 0, 2, h, w / n, 1.15, brick)
                for side in (-1, 1):
                    u.arch(x, side * 0.73, 2, w / n * 0.59, h - 2.6, soot, 0.77)
            gothic(u, x, 0, 2, w / n * 0.72, h - 1.6, 0.47, light)
            u.box(x, 0, h - 0.3, h + 0.25, w / n, 1.4, stone)
    for sign in (-1, 1):
        for x in (22, 34, 46, 58):
            q.box(x, sign * 10, 0.25, 0.86, 0.54, 0.54, stone)
            m.glow = True
            q.box(x, sign * 10, 0.86, 1.27, 0.39, 0.39, "#caa373")
            m.glow = False
    # Surviving side chapels and truncated lateral pinnacles.
    for sign in (-1, 1):
        u = q.turn(8, sign * 11)
        u.box(0, 0, 0, 10.5, 3.3, 8.7, brick)
        u.box(0, 0, 10.5, 11.2, 4, 9.3, stone)
        for y in (-2.85, 2.85):
            u.box(0, y, 11.2, 20.8, 2, 2, stone)
            point(u, 0, y, 20.8, 4.7, 1.42)
        u.rod((0, -2.85, 20.8), (0, 0, 24), 0.7, light)
        u.rod((0, 2.85, 20.8), (0, 0, 24), 0.7, light)
    q.box(10.3, 17.1, 0, 6.48, 7.7, 7.8, brick)
    q.hip(10.3, 17.1, 6.48, 9.36, 8.16, 8.36, 0.1, 3.3, SLATE)
    # Four massive masonry piers, ribs, and an exposed modern lift.
    for x in (-5.85, 5.85):
        for y in (-5.85, 5.85):
            q.hip(x, y, 0, 73.5, 4.38, 4.38, 2.24, 2.24, stone)
            point(q, x, y, 73.25, 13.75, 2.15)
    q.box(0, 0, 0, 76, 2.8, 2.7, "#3b5057")
    for u in q.sides(2.8, 2.7):
        u.panel(0, -0.015, 1.35, 30, 0.19, "#9dacac", lit=True)
        u.panel(0, -0.015, 48, 65.6, 0.19, "#9dacac", lit=True)
    m.detail = True
    for z in range(2, 76, 3):
        q.box(0, 0, z, z + 0.16, 3, 2.86, soot)
    for x in (-1.5, 1.5):
        for y in (-1.43, 1.43):
            q.box(x, y, 0, 76, 0.25, 0.23, "#797974")
    m.detail = False
    q.box(0, 0, 34, 48, 13.7, 13.7, brick)
    for i, u in enumerate(q.sides(13.45, 13.45)):
        for f in (-1, 1):
            x = f * 5.25
            u.box(x, -1.23, 0, 41, 2.08, 3.72, stone)
            for k in range(3):
                u.box(x, -1.26, 12 + 11 * k, 12.64 + 11 * k, 2.37, 4.21, light)
            u.hip(x, -1.21, 41, 47, 2.33, 4.17, 1.34, 0.9, light)
            u.rod((x, -1.02, 43), (x, -0.45, 72), 0.4, light)
            point(u, x, -1.52, 46, 5.8, 1.12)
        if i == 3:
            u.box(0, 0, 0, 7.2, 9, 3.8, soot)
            for x in (-2.6, 0, 2.6):
                u.arch(x, -2.01, 0, 2.1, 5.6, "#1b2428", 0.8)
                gothic(u, x, -2.28, 0, 2.2, 6.48, 0.24, light)
            u.box(0, -0.8, 7.2, 7.65, 9.2, 3.1, light)
        for y, w, r, c in [(-0.8, 9.9, 0.56, light), (-0.32, 8.63, 0.43, soot)]:
            gothic(u, 0, y, 0, w, 33.94, r, c)
        # Fill the spandrels above the open arch.
        for sign in (-1, 1):
            for j in range(6):
                a = j * pi / 18
                b = (j + 1) * pi / 18
                x1, x2 = [sign * (cos(t) - 0.5) * 9.1 for t in (a, b)]
                z1, z2 = [25.9 + 8.8 * sin(t) for t in (a, b)]
                u.quad((x1, 0, z1), (x2, 0, z2), (x2, 0, 34.8), (x1, 0, 34.8), brick)
        u.arch(0, -0.31, 36.3, 2.1, 4.5, DARK, 0.81)
        u.box(0, 0, 46.6, 48.4, 14.4, 1.7, stone)
        for x in (-2.35, 2.35):
            gothic(u, x, 0, 48, 4.7, 17.29, 0.43, light)
            for dx in (-0.97, 0.97):
                gothic(u, x + dx, 0, 48.15, 1.98, 13.8, 0.21, stone)
            u.rod((x - 2.5, -0.4, 63.9), (x, -0.4, 69.7), 0.33, stone)
            u.rod((x + 2.5, -0.4, 63.9), (x, -0.4, 69.7), 0.33, stone)
            u.disc(x, -0.45, 65.95, 0.87, soot, 12)
        for x in (-4.65, 0, 4.65):
            point(u, x, -0.32, 64.9, 8.8, 1.05)
    q.box(0, 0, 67.1, 72.4, 12.84, 12.84, stone)
    for z, w, c in [
        (71.2, 14.6, light),
        (72, 15.2, stone),
        (73.1, 14.65, trim),
        (74.2, 14.75, stone),
    ]:
        q.box(0, 0, z, z + 0.96, w, w, c)
    q.cone(0, 0, 75.16, 76.1, 7.65, 7.45, stone, 8)
    for u in q.sides(14.75, 14.75):
        for j in range(-4, 5):
            u.panel(j * 1.41, -0.09, 74.55, 74.93, 0.77, light, lit=True)
    # Open gallery above 76 m and an octagonal lantern.
    for i in range(8):
        u = q.turn(0, 0, i * 45 + 22.5)
        u.box(0, -6, 76, 90, 1.1, 1.14, stone)
        point(u, 0, -6, 88, 10.7, 1.22)
        u = q.turn(0, 0, i * 45)
        gothic(u, 0, -5.62, 76, 4.12, 12.72, 0.41, light)
        u.box(0, -5.68, 76.5, 77.24, 4.86, 0.52, stone)
        u.rod((-2.25, -5.62, 87), (0, -5.53, 93.04), 0.26, light)
        u.rod((2.25, -5.62, 87), (0, -5.53, 93.04), 0.26, light)
        u.disc(0, -5.59, 89.14, 0.91, soot, 12)
    q.cone(0, 0, 88, 91.8, 5.63, 5.14, soot, 8)
    # Tapered openwork spire, with staggered tracery and finial.
    for i in range(8):
        u = q.turn(0, 0, i * 45)
        u.rod((0, -5.6, 90.4), (0, -0.41, 142), 0.34, stone, 6)
        for k in range(15):
            z = 91 + 3.36 * k
            r = 5.56 - (z - 90.4) * 0.101
            u.rod((0, -r, z), (0.707 * r, -0.707 * r, z), 0.16, light, 4)
            u.rod((0, -r, z), (0.707 * (r - 0.34), -0.707 * (r - 0.34), z + 3.36), 0.17, stone, 4)
            m.detail = True
            u.rod((0, -r, z), (-0.707 * (r - 0.34), -0.707 * (r - 0.34), z + 3.36), 0.16, stone, 4)
            if k % 2 == 0:
                u.rod((0, -r, z), (0, -r - 0.66, z + 0.72), 0.13, light, 4)
            m.detail = False
    q.cone(0, 0, 141, 143.85, 0.88, 0.36, stone)
    q.cross(0, 0, 143.75, 3.55, trim)


# https://www.hamburg.de/resource/blob/146330/c3678829f4ce19a22a446f1944df49dd/hamburgerrathaus-deutsch-220815-web-data.pdf
def build_rathaus(m):
    m.lon, m.lat = 9.992222, 53.550278
    m.osm = [
        "w142944431",
        "w255885434",
        "w255885435",
        "w255659996",
        "w255659997",
        "w255659998",
        *[
            f"w{k}"
            for k in (
                284404483,
                284404484,
                284404485,
                284404486,
                284404490,
                284404492,
                284404493,
                284404494,
                284404495,
                284404496,
                284404497,
                284404498,
                284404499,
                284404500,
            )
        ],
    ]
    q = Part(m, 21, 24.7, 131.58)
    pale, honey, shadow, bronze = "#e0cfb3", "#c3ac8f", "#877260", "#416b66"

    def front(f, width, count, ornate=False):
        for z, h, c in [
            (0, 2.1, shadow),
            (2.1, 2.5, pale),
            (9.05, 9.54, honey),
            (10.4, 10.96, pale),
            (18.94, 19.65, pale),
            (24.8, 25.45, shadow),
            (25.45, 26.27, pale),
        ]:
            f.box(0, 0, z, h, width, 0.75, c)
        step = width / count
        for j in range(count):
            x = (j + 0.5 - count / 2) * step
            f.arch(x, -0.12, 3, step * 0.68, 5.26, shadow)
            f.arch(x, -0.17, 3.35, step * 0.56, 4.7, GLASS, lit=j % 4 == 0)
            for z, h in ((11.05, 17.8), (20, 23.9)):
                f.panel(x, -0.09, z, h, step * 0.74, shadow)
                f.panel(
                    x, -0.15, z + 0.21, h - 0.24, step * 0.6, "#46545d", lit=(j + int(z)) % 5 == 1
                )
                m.detail = True
                f.panel(x, -0.24, z + 0.15, h - 0.11, 0.14, pale)
                f.panel(x, -0.25, h - 1.6, h - 1.45, step * 0.65, pale)
                f.box(x, 0, z - 0.27, z + 0.09, step * 0.83, 0.74, pale)
                m.detail = False
            f.tri(
                (x - step * 0.38, -0.2, 17.86),
                (x + step * 0.38, -0.2, 17.86),
                (x, -0.2, 18.75),
                pale,
            )
            if ornate:
                f.panel(x, -0.26, 3.3, 7.79, 0.16, pale)
                f.panel(x, -0.26, 6.42, 6.57, step * 0.62, pale)
                # The gabled roof windows and tiny gilded finials.
                f.box(x, 1.25, 26.15, 29.3, 2.3, 3.24, LIMESTONE)
                f.panel(x, -0.45, 26.44, 29, 1.48, GLASS, lit=j % 3 == 1)
                f.panel(x, -0.54, 26.43, 29.04, 0.13, pale)
                f.hip(x, 1.2, 29.3, 30.96, 2.92, 3.6, 0.15, 3.22, bronze)
                f.tri((x - 1.35, -0.65, 29.28), (x + 1.35, -0.65, 29.28), (x, -0.65, 30.93), honey)
                f.cone(x, -0.51, 30.8, 31.9, 0.18, 0.072, GOLD, 6)
            if j:
                x -= step / 2
                f.box(x, 0, 10.8, 18.9, 0.49, 0.79, pale)
                f.box(x, 0, 18.42, 18.93, 0.75, 0.91, shadow)
                if ornate:
                    f.box(x, -0.45, 10.94, 11.67, 0.88, 1.1, honey)
                    f.cone(x, -0.82, 11.6, 14.2, 0.37, 0.31, bronze, 6)
                    f.cone(x, -0.82, 14.13, 14.74, 0.35, 0.19, bronze, 6)
                    f.hip(x, -0.82, 15.2, 16.3, 1.23, 1.32, 0.18, 0.18, pale)

    def gable(f):
        f.box(0, 2.6, 25.5, 29.25, 10, 5.3, honey)
        for k, w in enumerate((10.18, 8.35, 6.55, 4.35, 2.84)):
            z = 28.7 + k * 1.86
            f.box(0, 2.2, z, z + 1.9, w, 4.4, honey)
            f.box(0, 1.9, z + 1.86, z + 2.18, w + 0.23, 4.9, pale)
            for x in (-w / 2, w / 2):
                f.box(x, -0.12, z - 2.36, z + 2.16, 0.41, 0.62, LIMESTONE)
                f.cone(x, -0.12, z + 2.17, z + 3.89, 0.34, 0.072, shadow, 6)
        for row in range(3):
            for k in range(-2 + row, 3 - row):
                z = 26.87 + row * 3.16
                f.arch(k * 1.55, -0.39, z, 0.91, 2.48, GLASS)
        f.cone(0, 0.35, 37.89, 41.28, 0.88, 0.14, bronze, 8)
        f.cone(0, 0.35, 41.28, 42.01, 0.22, 0.07, GOLD, 6)

    # Recessed rear court and the higher council hall behind the front.
    q.box(0, 11.25, 0, 26, 109.8, 34.7, honey)
    q.hip(0, 1.5, 26, 37.6, 110.3, 15.32, 98, 0.3, COPPER)
    q.box(0, 17.35, 26, 31.5, 41, 22.3, LIMESTONE)
    q.hip(0, 17.35, 31.5, 42, 41.62, 23, 34.65, 5.45, PATINA)
    q.box(0, 17.35, 42, 42.6, 29.4, 3.41, "#8aabac")
    for s in (-1, 1):
        q.box(s * 37.65, 33.25, 0, 26, 34.5, 9.3, honey)
        q.box(s * 49.7, 14.8, 0, 26, 10.4, 46.2, honey)
        q.hip(s * 49.7, 14.8, 26, 38, 11.73, 46.77, 0.32, 40.5, PATINA)
        q.hip(s * 35, 33.17, 26, 35.6, 29.72, 10, 24.45, 0.4, COPPER)
        q.hip(s * 32.5, 18.55, 26, 27, 24, 20.2, 23.5, 19.8, "#838987")
        # Glazed light courts between steeply pitched copper roofs.
        q.box(s * 32.5, 18.77, 27, 27.47, 14.66, 13.58, "#6a716f")
        for k in range(7):
            q.box(s * 32.5 + 2 * (k - 3), 18.77, 27.47, 27.67, 1.75, 13.08, "#8ca5ab")
        for k in range(4):
            q.box(s * 32.5, 18.77 + 3.55 * (k - 1.5), 27.67, 27.76, 14.26, 0.14, bronze)
        front(q.turn(s * 26.15, -6.12), 36.8, 9, True)
        front(q.turn(s * 54.91, 14.85, 90 * s), 45.4, 12)
        front(q.turn(s * 37.65, 37.93, 180), 34.45, 9)
        front(q.turn(s * 49.7, -8.32), 10.45, 3)
        gable(q.turn(s * 49.7, -8.52))
        gable(q.turn(s * 49.7, 38.01, 180))
        for i in range(10):
            v = q.turn(s * 49.7, -3.6 + 4.03 * i)
            v.box(s * 4.52, 0, 26, 28.4, 2.6, 2.14, LIMESTONE)
            v.hip(s * 4.52, 0, 28.4, 30.27, 2.91, 2.33, 2, 0.15, bronze)
            v.turn(s * 5.96, 0, 90 * s).panel(0, 0, 26.27, 28.31, 1.35, GLASS)
    front(q.turn(0, 28.59, 180), 40.76, 9, True)
    # Copper roof seams, decorative ridge and bay turrets.
    m.detail = True
    for i in range(-22, 23):
        x = 2 * i
        q.rod((x, -6.18, 26.2), (x, 1.5, 37.7), 0.12, PATINA, 4)
        q.rod((x, 9.19, 26.2), (x, 1.5, 37.7), 0.12, PATINA, 4)
        q.cone(x, 1.5, 37.49, 38.37, 0.15, 0.06, bronze, 5)
    m.detail = False
    for sign in (-1, 1):
        for y in (8, 30):
            q.cone(20 * sign, y, 25, 34.9, 1.9, 1.85, honey, 8)
            q.cone(20 * sign, y, 34.9, 35.6, 2.22, 2.22, TRIM, 8)
            q.cone(20 * sign, y, 35.6, 41.12, 2.13, 0.14, bronze, 8)

    # The clock tower spans the central portal on the Rathausmarkt.
    t = q.turn(-0.51, -4.75)
    t.box(0, 0, 0, 28, 14.82, 13.87, LIMESTONE)
    t.box(0, 0, 28, 60, 12.31, 12.31, honey)
    for i in (-1, 1):
        u = t.turn(0, i * 6.28, 180 if i > 0 else 0)
        u.box(0, 0, 44.58, 45.21, 11.91, 0.73, pale)
        u.box(0, 0, 53.42, 53.84, 11.91, 0.72, pale)
    for side in t.sides(12.31, 12.31):
        for x in (-5.58, 5.58):
            side.box(x, 0, 28, 60, 0.75, 0.84, pale)
        side.panel(0, -0.12, 31.22, 55.72, 8.3, LIMESTONE)
        side.clock(0, 49.19, 2.74)
        for k in range(-2, 3):
            side.arch(k * 1.87, -0.25, 56.82, 1.27, 2.25, shadow)
        for x in (-4.2, -2.1, 0, 2.1, 4.2):
            side.arch(x, -0.08, 61.88, 1.5, 5.81, DARK, 0.62)
            side.box(x + 1.05, 0, 61.15, 68.18, 0.54, 0.85, pale)
    for z, h, w, c in [
        (26.58, 27.53, 15.8, TRIM),
        (29.1, 29.6, 13.67, pale),
        (55.9, 56.63, 13.73, pale),
        (59.81, 61.28, 14.43, TRIM),
        (61.28, 68, 12.25, honey),
        (68, 69.5, 14, TRIM),
        (69.5, 70.2, 13.75, PATINA),
    ]:
        t.box(0, 0, z, h, w, w, c)
    u = t.turn(0, -6.94)
    u.arch(0, -0.13, 0, 8.77, 14.26, shadow)
    u.arch(0, -0.29, 0, 7.77, 13.83, "#202d32")
    u.box(0, -0.7, 14.15, 15.24, 9.33, 2.15, pale)
    u.box(0, -0.95, 15.2, 16.37, 9.16, 1.45, shadow)
    for x in (-5.62, 5.62):
        u.box(x, 0, 0, 27, 1.42, 1.02, pale)
        u.cone(x, 0, 27, 34, 1.41, 0.07, bronze, 6)
    for x in (-2.47, 0, 2.47):
        u.arch(x, -0.24, 16.71, 1.89, 6.29, DARK)
    u.tri((-5.1, -0.38, 23.3), (5.1, -0.38, 23.3), (0, -0.38, 30.7), pale)
    u.disc(0, -0.44, 25.7, 1.39, bronze)
    # Civic shield and gold ornaments below the clock.
    u.disc(0, 0.36, 36.8, 3.13, shadow)
    u.disc(0, 0.23, 36.8, 2.26, "#9b2b2e")
    u.panel(0, 0.15, 35.72, 37.31, 2.46, TRIM)
    for x in (-0.96, 0, 0.96):
        u.panel(x, 0.09, 36.35, 38.35 - abs(x) * 0.49, 0.47, TRIM)
    u.disc(0, 0.15, 41, 0.65, GOLD, 12)
    for sign in (-1, 1):
        for k in range(5):
            u.stroke(
                0,
                0.21 - k * 0.02,
                39.6 + k * 0.55,
                (3.63 - k * 0.21) * sign,
                39.5 + k * 0.93,
                0.53,
                bronze,
            )
        u.stroke(0, 0.08, 39.44, 0.55 * sign, 41.91, 0.54, GOLD)
        u.stroke(0, 0.19, 34.25, 2.38 * sign, 33.03, 0.39, bronze)
    t.hip(0, 0, 70.2, 76.8, 13.26, 13.26, 6.3, 6.3, PATINA)
    for x in (-5.86, 5.86):
        for y in (-5.86, 5.86):
            t.box(x, y, 70.14, 73.75, 1.35, 1.35, LIMESTONE)
            t.cone(x, y, 73.75, 80.8, 1.27, 0.09, bronze, 8)
            t.cone(x, y, 80.8, 81.48, 0.24, 0.14, GOLD, 6)
    for lo, hi, r, r2, c in [
        (76.8, 77.4, 4.2, 4.2, bronze),
        (77.4, 79, 4.25, 3.25, COPPER),
        (79, 83, 2.81, 2.81, bronze),
        (82.9, 84, 4.18, 4.18, COPPER),
        (84, 85, 4.25, 3.86, bronze),
        (85, 87, 3.76, 3.33, PATINA),
        (87, 89, 3.33, 1.76, COPPER),
        (89, 90.13, 2.03, 1.96, bronze),
        (94.62, 95.3, 1.88, 1.88, PATINA),
        (95.3, 97.75, 1.86, 0.89, COPPER),
        (97.75, 104.5, 0.87, 0.27, bronze),
        (104.5, 112, 0.15, 0.085, GOLD),
        (104.5, 106.27, 0.73, 0.47, GOLD),
    ]:
        t.cone(0, 0, lo, hi, r, r2, c, 12)
    for i in range(8):
        u = t.turn(0, 0, i * 45)
        u.cone(0, -1.34, 90.05, 94.7, 0.155, 0.15, bronze, 6)
        u.cone(0, -3.47, 79, 83.5, 0.27, 0.25, bronze, 6)
    t.panel(1.37, 0, 109.23, 111.77, 2.61, GOLD)


# https://www.deutschebahn.com/de/presse/presse-regional/pr-hamburg-de/DB-im-Norden-1/Hamburg-Hauptbahnhof-8857550
# https://de.wikipedia.org/wiki/Hamburg_Hauptbahnhof
def build_hauptbahnhof(m):
    m.lon, m.lat = 10.006389, 53.552778
    m.osm = [
        "w137538320",
        "w358089267",
        "w358089268",
        "w362534417",
        "w362534420",
        "w643941509",
        "w643941511",
        "w643941513",
        "w643941506",
        "w733736690",
        "w733736685",
        *[f"w{k}" for k in range(733771933, 733771950)],
        *[
            f"w{k}"
            for k in (
                362537003,
                362588898,
                362537002,
                362537000,
                362536998,
                362588902,
                362588899,
                362537001,
                362588896,
                362588900,
                362588903,
                362588901,
                362588897,
            )
        ],
    ]
    q = Part(m, 28.38, 7.67, 16.54)
    steel, zinc, glass, rib, facade = "#444b54", "#6f797f", "#698796", "#abb4b6", "#baac95"

    # The 37 m hall is measured from track level. The street is above the
    # tracks, so the top of the roof sits about 29 m above the local map.
    def vault(x):
        t = abs(x) / 38
        return 17.35 + 11.87 * sqrt(max(0, 1 - t * t))

    q.box(-0.9, 0, 0, 15.86, 76.45, 179.6, "#514f4b")
    for i in range(-19, 19):
        x = i * 2
        a, b = vault(x), vault(x + 2)
        q.quad(
            (x - 0.9, -89.8, a), (x + 1.1, -89.8, b), (x + 1.1, 89.8, b), (x - 0.9, 89.8, a), steel
        )
        if i % 2 == 0:
            q.quad(
                (x - 0.9, -89.8, a + 0.06),
                (x - 0.76, -89.8, a + 0.06),
                (x - 0.76, 89.8, a + 0.06),
                (x - 0.9, 89.8, a + 0.06),
                zinc,
            )
        m.detail = True
        for y in (-83, -60, -37, -14, 9, 32, 55, 78):
            q.quad(
                (x - 0.9, y - 0.13, a + 0.12),
                (x + 1.1, y - 0.13, b + 0.12),
                (x + 1.1, y + 0.13, b + 0.12),
                (x - 0.9, y + 0.13, a + 0.12),
                zinc,
            )
        m.detail = False
    # Continuous raised twin skylight with narrow iron glazing bars.
    q.box(-0.9, -2, 27.46, 29.52, 20.07, 132.14, DARK)
    for sign in (-1, 1):
        q.box(-0.9 + sign * 5.7, -2, 29.49, 29.84, 8.35, 131.42, "#9bafb9")
        m.detail = True
        for i in range(44):
            y = -66.5 + i * 3
            q.box(-0.9 + sign * 5.7, y, 29.82, 30, 8.37, 0.19, zinc)
        m.detail = False
    q.box(-0.9, -2, 29.49, 30.96, 2.4, 132.4, steel)
    for sign in (-1, 1):
        f = q.turn(-0.9, 89.8 * sign, 180 if sign == 1 else 0)
        # Radial iron girders, outer curved stone collar, recessed glazing.
        for i in range(-19, 19):
            x = i * 2
            a, b = vault(x), vault(x + 2)
            f.quad((x, -0.15, 3.8), (x + 2, -0.15, 3.8), (x + 2, -0.15, b), (x, -0.15, a), glass)
            f.panel(x + 0.08, -0.24, 4.2, a - 0.75, 0.22 if i % 3 else 0.39, DARK)
            f.quad(
                (x, -0.37, a - 1.6),
                (x + 2, -0.37, b - 1.6),
                (x + 2, -0.37, b + 0.2),
                (x, -0.37, a + 0.2),
                rib,
            )
            f.rod((x, -0.45, a - 1.55), (x + 2, -0.45, b - 1.55), 0.26, DARK, 5)
            if i % 3:
                for k in (0, 1):
                    if (i + k) % 7 == 0:
                        f.panel(
                            x + 0.99, -0.21, 6.6 + k * 2.7, 8.9 + k * 2.7, 1.52, "#708790", lit=True
                        )
        for j in range(1, 9):
            z = 4.38 + 2.67 * j
            extent = 37.95 * sqrt(max(0, 1 - (max(z + 1.39 - 17.35, 0) / 11.87) ** 2))
            f.panel(0, -0.35, z, z + 0.23, extent * 2, DARK)
        f.box(0, 0, 3.73, 4.26, 76, 1.39, rib)
        for i in range(-6, 7):
            f.panel(i * 5.7, -0.12, 0.15, 3.71, 4.98, GLASS, lit=i % 3 == 0)
            f.panel(i * 5.7, -0.25, 1.3, 1.44, 4.98, zinc)
        for side in (-1, 1):
            f.box(side * 37.62, -0.13, 0, 17.92, 1.66, 1.19, rib)
        if sign == -1:
            f.box(0, -1.62, 3.42, 3.81, 75, 3.5, steel)
            for x in range(-36, 37, 6):
                f.box(x, -2.61, 0, 3.44, 0.36, 0.33, zinc)
    # Flanking platform sheds and station side windows.
    for sign in (-1, 1):
        side = q.turn(-0.9 + sign * 38, 0, 90 * sign)
        side.box(0, 0, 0, 17.5, 179.7, 1.4, zinc)
        for y in range(-86, 88, 4):
            side.panel(y, -0.8, 11.86, 16.34, 3.48, glass, lit=y % 12 == 2)
            side.panel(y, -0.88, 11.9, 16.31, 0.14, DARK)
            side.panel(y, -0.91, 13.8, 14, 3.52, DARK)
        side.box(0, 0, 16.57, 17.67, 180, 2.7, steel)
        for j in range(9):
            x = sign * (-81 + 15.35 * j)
            side.box(x, -9.6, 0, 7.4, 15.46, 19.65, "#645f58")
            side.hip(x, -9.77, 7.4, 10.42, 15.55, 20.17, 6.25, 17.82, steel)
            side.box(x, -9.77, 10.42, 10.63, 5.51, 16.86, "#9cabb2")
            for k in range(-3, 4):
                side.panel(x + k * 2.08, -19.58, 0.75, 6.66, 1.76, glass, lit=(j + k) % 7 == 0)
            side.box(x, -19.75, 6.78, 7.43, 15.44, 1.2, zinc)
        side.box(sign * -10, -23, 0, 8.14, 100, 7.5, facade)
        side.hip(sign * -10, -23, 8.14, 11.28, 100.45, 7.94, 95, 0.27, steel)
        for i in range(24):
            x = sign * (-57 + i * 4.06)
            side.arch(x, -26.85, 0.72, 2.47, 6.21, GLASS, 0.41, lit=i % 6 == 1)
        wing = side.turn(-79 * sign, -22)
        wing.box(0, 0, 0, 11.61, 21, 9, facade)
        wing.hip(0, 0, 11.61, 17, 21.5, 9.3, 16, 0.21, steel)
        for i in range(-2, 3):
            wing.arch(i * 3.65, -4.58, 2, 2.52, 7, GLASS)
        # Street-level stone entrance pavilions beside the south arch.
        x = sign * 61.5 - 0.9
        g = q.turn(x, -90.64)
        g.box(0, 4, 0.02, 10.69, 8.53, 8.51, facade)
        g.box(0, 4, 10.65, 11.18, 9.09, 9, LIMESTONE)
        g.hip(0, 4, 11.15, 14.23, 9.4, 9.54, 4.2, 4.2, zinc)
        g.cone(0, 4, 14.18, 15.46, 2.52, 1.3, steel, 8)
        g.cone(0, 4, 15.46, 17.41, 0.2, 0.08, LIMESTONE, 6)
        g.arch(0, -0.36, 1.05, 4.92, 7.83, LIMESTONE)
        g.arch(0, -0.44, 1.06, 4.15, 7.5, GLASS, lit=True)
        g.panel(0, -0.57, 1.07, 8.3, 0.19, zinc)
        g.panel(0, -0.57, 5, 5.25, 4.36, zinc)
        for i in range(7):
            sx = sign * (39.83 + 2.63 * i) - 0.9
            q.panel(sx, -89, 0.4, 6.93, 2.14, "#49606b", lit=i % 4 == 2)
            q.panel(sx, -89.1, 5.29, 5.57, 2.14, rib)
        q.box(47.6 * sign - 0.9, -88.67, 7.1, 7.54, 19.1, 1.12, zinc)
        # Recessed connecting bays in the long side façades.
        side.box(sign * 47.7, -21, 0, 8.09, 15.87, 8.4, facade)
        side.hip(sign * 47.7, -21, 8.08, 11.2, 16.3, 8.69, 12.8, 0.25, zinc)
        for j in range(4):
            side.arch(sign * (41.91 + 3.53 * j), -25.31, 0.8, 2.37, 5.88, GLASS)
    # The Wandelhalle crosses the tracks at a slight angle to the main roof.
    for sign in (-1, 1):
        x = sign * 51 - 3.1
        y = sign * 3.2 + 72
        q.box(x, y, 0, 13.4, 32.42, 36.3, facade)
        q.hip(x, y, 13.4, 20.28, 33.58, 36.86, 26.75, 22.64, steel)
        g = q.turn(x, y - 18.22)
        for i in range(-3, 4):
            g.arch(i * 4.11, -0.04, 7.88, 2.38, 4.41, GLASS, lit=i % 3 == 0)
            g.panel(i * 4.11, -0.14, 8, 11.86, 0.13, LIMESTONE)
        g.box(0, 0, 7.35, 7.82, 32.45, 0.67, LIMESTONE)
        g.box(0, 0, 13, 13.48, 32.45, 0.63, LIMESTONE)
        q.box(x, y, 20.27, 20.57, 24.3, 13.46, glass)
        q.box(x, y + 24, 0, 10.6, 30, 16, facade)
        q.hip(x, y + 24, 10.6, 15, 30.24, 16.85, 27, 0.25, steel)
        f = q.turn(x + sign * 16.19, y, sign * 90)
        f.arch(0, -0.15, 3.68, 27.58, 16.42, LIMESTONE, 0.44)
        f.arch(0, -0.34, 4.74, 24.77, 14.43, GLASS, 0.45)
        for j in range(-6, 7):
            h = 7.6 + 10.98 * sqrt(1 - (j / 6.75) ** 2)
            f.panel(j * 1.8, -0.52, 4.73, h, 0.18, steel)
        for z in (7.2, 9.9, 12.6, 15.3):
            f.panel(0, -0.54, z, z + 0.18, 24.54 * sqrt(1 - (max(0, z - 7.5) / 11.1) ** 2), steel)
        f.box(0, -1.2, 4.2, 4.72, 26.5, 4.52, steel)
        for i in range(-5, 6):
            f.box(i * 2.39, -3.47, 4.01, 4.31, 2.21, 6.28, "#80989e")
            f.box(i * 2.39 - 1.19, -3.47, 3.92, 4.39, 0.16, 6.29, zinc)
            if i % 3 == 0:
                f.box(i * 2.39 - 1.19, -5.64, 0.01, 4.08, 0.27, 0.25, zinc)
        for j in range(-3, 4):
            f.panel(j * 3.38, -0.15, 0.1, 4.1, 3.05, DARK)
            f.box(j * 3.38, -2.68, 0.1, 4.2, 0.23, 0.22, zinc)
        for s in (-1, 1):
            f.box(s * 14.5, 0, 0, 16.18, 2.18, 2.87, LIMESTONE)
            f.hip(s * 14.5, 0, 16.18, 18.19, 2.55, 3.04, 0.25, 0.25, steel)
            f.cone(s * 14.5, 0, 18.19, 20.38, 0.22, 0.07, GOLD, 6)
    # Northern addition, behind the elevated Wandelhalle.
    q.box(-4, 99.1, 0, 12.45, 119.78, 18.07, facade)
    q.hip(-4, 99.1, 12.45, 15.8, 120.2, 18.43, 105.15, 10.1, zinc)
    for j in range(-12, 13):
        f = q.turn(-4 + j * 4.6, 108.19, 180)
        f.arch(0, -0.18, 1.8, 3.25, 8.82, GLASS, lit=j % 4 == 0)
        f.panel(0, -0.27, 6.2, 6.46, 3.25, zinc)
    # Paired stone clock towers with fluted cap roofs.
    for x, y in [(-69.85, 81.37), (62.07, 90.26)]:
        t = q.turn(x, y)
        t.box(0, 0, 0, 32.25, 7.92, 7.92, facade)
        for u in t.sides(7.92, 7.92):
            for side in (-1, 1):
                u.box(side * 3.58, 0, 0.4, 32.7, 0.74, 0.66, LIMESTONE)
            for j in (-1, 0, 1):
                u.arch(1.43 * j, -0.12, 12.1, 1.03, 9.8, DARK)
            u.clock(0, 27.32, 2.82, light=True)
        for z, w in [
            (1.37, 8.43),
            (10.2, 8.73),
            (22.91, 8.37),
            (23.39, 8.84),
            (31.64, 8.81),
            (32.4, 9.67),
        ]:
            t.box(0, 0, z, z + 0.55, w, w, LIMESTONE)
        t.hip(0, 0, 32.95, 34.71, 9.22, 9.22, 7.4, 7.4, steel)
        t.hip(0, 0, 34.71, 38.2, 7.35, 7.35, 4.25, 4.25, zinc)
        t.box(0, 0, 38.2, 39, 4.85, 4.85, steel)
        t.cone(0, 0, 39, 42.22, 2.28, 0.51, steel, 8)
        t.cone(0, 0, 42.22, 45, 0.28, 0.08, GOLD, 6)
        for j in range(4):
            t.turn(0, 0, 90 * j).box(0, -1.74, 35.81, 38.48, 1.5, 2.14, LIMESTONE)
    # Octagonal southeast pedestrian entrance, locally called the Keksdose.
    t = q.turn(73, -67.3)
    t.cone(0, 0, 0, 24, 10.42, 10.42, facade, 8)
    for j in range(8):
        f = t.turn(0, 0, 45 * j + 22.5)
        for floor in range(6):
            z = 2.15 + floor * 3.58
            f.panel(0, -9.74, z, z + 2.35, 7.17, GLASS, lit=(j + floor) % 5 == 0)
            f.panel(0, -9.8, z, z + 2.35, 0.27, steel)
            f.panel(0, -9.89, z - 0.3, z, 7.91, rib)
    t.cone(0, 0, 24, 24.5, 10.8, 10.8, zinc, 8)
    t.cone(0, 0, 24.5, 26.8, 6.77, 6.77, steel, 8)
    q.box(61, -67, 0, 8.1, 10.36, 23.5, facade)
    q.hip(61, -67, 8.1, 11, 10.88, 23.75, 0.71, 20, steel)


MODELS = {
    "elphi": build_elphi,
    "rathaus": build_rathaus,
    "michel": build_michel,
    "fernsehturm": build_fernsehturm,
    "nikolai": build_nikolai,
    "hauptbahnhof": build_hauptbahnhof,
}

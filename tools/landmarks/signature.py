"""Hamburg landmarks, modelled in metres along each structure's axes.

Footprints and component heights checked against © OpenStreetMap contributors
(https://www.openstreetmap.org/copyright) and LGV Hamburg DOP 2026
https://geodienste.hamburg.de/wms_dop_zeitreihe_unbelaubt (dl-de/by-2-0).
Height cross-checks against Hamburg LoD3.0-HH (LGV, dl-de/by-2-0).
https://suche.transparenz.hamburg.de/dataset/3d-gebaeudemodell-lod3-0-hh-hamburg17
The small sculptural details and facade colours are interpretations.
References below were consulted for proportions. No photographs are embedded.
"""

from math import cos, sin, radians, pi, hypot, atan2, degrees

STONE = "#ccbda0"
DARK = "#33313a"
TRIM = "#e2d5b6"
GLASS = "#293c4b"
PATINA = "#60897f"
GOLD = "#eab95b"
COPPER = "#61483e"


class _Site:
    """A rotated building plan or a local facade. Front is toward -Y."""

    def __init__(self, m, x=0, y=0, yaw=0):
        self.m = m
        self.x, self.y, self.yaw = x, y, yaw
        self.c, self.s = cos(radians(yaw)), sin(radians(yaw))

    def xy(self, x, y):
        return (self.x + self.c * x - self.s * y, self.y + self.s * x + self.c * y)

    def at(self, x, y, a=0):
        return _Site(self.m, *self.xy(x, y), self.yaw + a)

    def p(self, x, y, z):
        return (*self.xy(x, y), z)

    def box(self, x, y, z, w, d, h, col):
        self.m.box(self.p(x, y, z), (w, d, h), col, self.yaw)

    def poly(self, poly, z, t, col, roof=None):
        self.m.extrude([self.xy(*p) for p in poly], z, t, col, roof)

    def face(self, points, col):
        v = [self.p(*p) for p in points]
        if len(v) == 4:
            self.m.quad(*v, col)
        else:
            for i in range(1, len(v) - 1):
                self.m.tri(v[0], v[i], v[i + 1], col)

    def panel(self, x, z, w, h, col, d=0.06, lit=False):
        self.m.glow = lit
        a, b = x - w / 2, x + w / 2
        self.face([(a, -d, z), (b, -d, z), (b, -d, z + h), (a, -d, z + h)], col)
        self.m.glow = False

    def round(self, z, t, r, q, col, n=24, x=0, y=0):
        self.m.frustum(self.xy(x, y), z, t, r, q, n, col)

    def disk(self, x, z, r, col, d=0.15, n=24):
        self.face(
            [(x + r * cos(a * 2 * pi / n), -d, z + r * sin(a * 2 * pi / n)) for a in range(n)], col
        )

    def arch(self, x, z, w, h, col, d=0.08, pointed=False):
        rise = min(h * 0.55, w * (1.12 if pointed else 0.5))
        y = z + h - rise
        row = [(x - w / 2, -d, z), (x + w / 2, -d, z)]
        for i in range(13):
            t = i * pi / 12
            top = 1 - abs(cos(t)) * 0.65 - 0.35 * cos(t) ** 2 if pointed else sin(t)
            row.append((x + w * cos(t) / 2, -d, y + top * rise))
        self.face(row, col)

    def lancet(self, x, z, w, h, trim=STONE, point=True, lit=False):
        self.arch(x, z, w, h, trim, 0.08, point)
        self.m.glow = lit
        self.arch(x, z + 0.23, w - 0.42, h - 0.55, "#49566a" if lit else GLASS, 0.14, point)
        self.m.glow = False
        self.m.detail = True
        for i in (-1, 1):
            self.panel(x + i * w * 0.155, z + 0.22, 0.14, h - w * 0.58 - 0.6, trim, 0.2)
        for v in (0.35, 0.67):
            self.panel(x, z + h * v, w - 0.35, 0.14, trim, 0.2)
        self.box(x, -0.1, z, w + 0.38, 0.45, 0.28, trim)
        self.m.detail = False

    def roof(self, x0, x1, y, w, z, t, col, wall, hip=0):
        a, b, c, d = (x0, y - w / 2, z), (x1, y - w / 2, z), (x1, y + w / 2, z), (x0, y + w / 2, z)
        l, r = (x0 + hip, y, t), (x1 - hip, y, t)
        self.face([a, b, r, l], col)
        self.face([c, d, l, r], col)
        self.face([b, c, r], col if hip else wall)
        self.face([d, a, l], col if hip else wall)
        self.box((x0 + x1) / 2, y, t, x1 - x0 - 2 * hip, 0.24, 0.23, col)

    def clock(self, z, r, stone=GOLD, dial="#192932", rose=False):
        self.disk(0, z, r, stone, 0.27, 32)
        self.m.glow = rose or dial not in ("#192932", GLASS)
        self.disk(0, z, r * 0.9, dial, 0.31, 32)
        self.m.glow = not self.m.glow

        def spoke(a, lo, hi, w, col, d):
            self.face(
                [
                    ((cos(a) * v + sin(a) * u) * r, -d, z + (sin(a) * v - cos(a) * u) * r)
                    for v, u in [(lo, -w), (hi, -w), (hi, w), (lo, w)]
                ],
                col,
            )

        for i in range(12):
            spoke(i * pi / 6, 0.14 if rose else 0.68, 0.9, 0.03, stone, 0.35)
        if not rose:
            spoke(2.6, -0.13, 0.53, 0.052, stone, 0.4)
            spoke(0.62, -0.13, 0.78, 0.038, stone, 0.41)
        self.disk(0, z, 0.17 * r, stone, 0.43, 12)
        self.m.glow = False


def _walls(s, w, d):
    for i in range(4):
        yield s.at(0, 0, 90 * i).at(0, -(w if i % 2 else d) / 2), d if i % 2 else w


def _ring(r, n, z):
    return [(cos((i + 0.5) * 2 * pi / n) * r, sin((i + 0.5) * 2 * pi / n) * r, z) for i in range(n)]


def _spire(s, r, z, t, col):
    # Octagonal spire, raised seams and alternating patina.
    ring = _ring(r, 8, z)
    for i, a in enumerate(ring):
        b = ring[(i + 1) % 8]
        s.face([a, b, (0, 0, t)], col[i % len(col)])
        s.face([a, (a[0] * 1.04, a[1] * 1.04, z), (0, 0, t)], "#aaa08a")
    s.round(t - 1, t + 1.5, 0.15, 0.13, GOLD, 8)
    s.round(t + 0.6, t + 1.1, 0.42, 0.28, GOLD, 10)
    s.box(0, 0, t + 1.22, 1.3, 0.13, 0.12, GOLD)


def _dome(s, profile, col, ribs, n=36):
    for (z, r), (t, q) in zip(profile, profile[1:]):
        s.round(z, t, r, q, col, n)
        for i in range(0, n, 2):
            a = s.at(0, 0, 360 * i / n)
            a.face(
                [
                    (r + 0.08, -0.075, z),
                    (r + 0.08, 0.075, z),
                    (q + 0.08, 0.075, t),
                    (q + 0.08, -0.075, t),
                ],
                ribs,
            )


def _tower(s, w, z, peak, cap, brick, slate):
    s.box(0, 0, z / 2, w, w, z, brick)
    for h in (1, 18, z - 13, z):
        s.box(0, 0, h, w + 0.6, w + 0.6, 0.53, "#947668")
    for f, _ in _walls(s, w, w):
        f.face([(-w / 2, 0, z), (w / 2, 0, z), (0, 0, peak)], brick)
        f.face([(-w / 2, 0, z), (0, 0, peak), (0, w / 2, peak - 2)], slate)
        f.face([(0, 0, peak), (w / 2, 0, z), (0, w / 2, peak - 2)], slate)
        for x in (-1, 1):
            f.box(x * (w / 2 - 0.4), -0.14, z * 0.48, 0.6, 0.44, z * 0.96, "#71453f")
            for j in (20, 32, z - 11) if cap > 80 else ():
                if j + 8 < z:
                    f.lancet(x * w * 0.17, j, w * 0.185, 8, "#844938", False)
        f.clock(
            z + 3, w * 0.185, "#77503c" if cap < 80 else STONE, "#ece2c2" if cap < 80 else GLASS
        )
    _spire(s, w * 0.45, z + 1, cap - 1.5, [slate, "#4e4d4a"])


def _side(f, length, count, eave, brick, stone, *, point=True, portal=False):
    span = length / count
    f.box(length / 2, -0.08, eave - 0.15, length, 0.48, 0.46, stone)
    f.box(length / 2, -0.08, 1.3, length, 0.36, 0.38, stone)
    for i in range(count + 1):
        x = i * span
        f.box(x, -0.45, eave * 0.45, 0.88, 1.18, eave * 0.9, brick)
        f.box(x, -0.7, eave * 0.17, 1.12, 1.62, eave * 0.34, brick)
        f.box(x, -0.7, eave * 0.34, 1.15, 1.66, 0.25, stone)
        f.box(x, -0.4, eave * 0.9, 0.98, 1.38, 0.42, stone)
        if i < count:
            if portal and i == count // 2:
                f.arch(x + span * 0.5, 0, span * 0.7, eave * 0.51, stone, 0.15, point)
                f.arch(x + span * 0.5, 0, span * 0.58, eave * 0.44, "#432f2b", 0.2, point)
                f.disk(x + span * 0.5, eave * 0.70, span * 0.17, GLASS)
            else:
                f.lancet(x + span * 0.5, 3, span * 0.59, eave - 4.5, stone, point, i % 4 == 1)


def _apse(s, x, depth, width, eave, peak, brick, roof, stone, count=5):
    # Faceted choir with a fan roof and buttresses on the radial joints.
    front = [
        (x + depth * sin(pi * i / count), -width / 2 * cos(pi * i / count))
        for i in range(count + 1)
    ]
    s.poly(front, 0, eave, brick)
    for i, (a, b) in enumerate(zip(front, front[1:])):
        s.face([(*a, eave), (*b, eave), (x, 0, peak)], roof)
        l = hypot(b[1] - a[1], b[0] - a[0])
        f = s.at(*a, degrees(atan2(b[1] - a[1], b[0] - a[0])))
        f.box(0, -0.3, eave * 0.49, 0.88, 1.08, eave * 0.98, brick)
        f.box(0, -0.3, eave * 0.91, 1, 1.25, 0.36, stone)
        f.box(l * 0.5, -0.05, eave - 0.2, l + 0.12, 0.36, 0.4, stone)
        f.lancet(l * 0.5, 4, l * 0.62, eave - 5.3, stone, True, i % 3 == 0)


def _entrance(front, brick):
    front.arch(0, 0.1, 8.6, 14, "#75473e", 0.2, True)
    front.arch(0, 0.1, 7.6, 13, STONE, 0.26, True)
    front.arch(0, 0.1, 6.8, 12, brick, 0.32, True)
    front.arch(0, 0.1, 5.6, 10.8, DARK, 0.38, True)
    for i in (-1, 1):
        front.box(3.9 * i, -0.37, 3.8, 0.7, 1, 7.6, STONE)
        front.panel(1.34 * i, 0.25, 2.52, 5, "#583b33", 0.43)


def build_petri(m):
    # https://de.wikipedia.org/wiki/Hauptkirche_Sankt_Petri
    m.lon, m.lat = 9.99638889, 53.55027778
    m.osm = [
        "w34322749",
        "w362580558",
        "w362580561",
        "w362580560",
        "w362580559",
        "w362580557",
        "w362583719",
        "w362583713",
        "w362583714",
        "w362583716",
        "w362583715",
        "w1327179547",
    ]
    s = _Site(m, -0.48, 10.02, 2.59)
    brick, roof, stone = "#9f5942", "#4b5554", "#bb9b7c"
    s.box(16.5, 0.65, 10.85, 48, 26.8, 21.7, brick)
    s.roof(-7.5, 40.5, 0.65, 26.8, 21.7, 37.5, roof, brick)
    _side(s.at(40.5, 14.05, 180), 48, 6, 21.7, brick, stone)
    _side(s.at(-7.5, -12.75), 16, 2, 21.7, brick, stone, portal=True)
    # The four southern chapels form their own deep row of cross gables.
    s.box(24.5, -17.35, 10.85, 32, 9.3, 21.7, brick)
    _side(s.at(8.5, -22), 32, 4, 21.7, brick, stone)
    for i in range(4):
        for north in [False, True]:
            y = 14.05 if north else -22
            f = s.at(12.5 + i * 8, y, 180 if north else 0)
            f.at(0, 0, 90).roof(0, 7.2 if north else 16.7, 0, 7.95, 21.7, 29, roof, brick)
            f.disk(0, 24.4, 1.06, stone)
            f.disk(0, 24.4, 0.74, GLASS, 0.2)
            for x in (-2.2, 2.2):
                f.arch(x, 22.2, 0.72, 2.1, "#6a3d32")
            f.box(0, 0, 29.3, 0.28, 0.32, 1.22, stone)
    _apse(s, 40.5, 15.4, 13.6, 21.7, 34.5, brick, roof, stone)
    for sign in (-1, 1):
        _apse(s.at(0, sign * 10), 40.5, 7.3, 7.9, 19.5, 28, brick, roof, stone, 3)
    _tower(s, 14.1, 53.1, 68.5, 132, brick, "#3f4648")
    f = s.at(-7.55, 0, -90)
    _entrance(f, brick)
    for i in (-1, 1):
        f.lancet(i * 2.15, 16, 2.88, 11.8, stone, True, True)
    f.disk(0, 30, 1.52, stone)
    f.disk(0, 30, 1.18, GLASS, 0.2)
    for sign in (-1, 1):
        f.round(0, 23, 1.06, 0.87, brick, 8, x=5.9 * sign)
        f.round(23, 26, 0.95, 0.04, roof, 8, x=5.9 * sign)
        f.lancet(10.3 * sign, 4, 3.4, 13, stone)
    for i in range(8):
        flank = s.at(0, 0, i * 45)
        for z in range(72, 123, 7):
            x = 14.1 * 0.45 * cos(pi / 8) * (130.5 - z) / (130.5 - 54.1)
            flank.at(0, -x).disk(0, z, 0.21, TRIM, 0.1, 8)


def build_jacobi(m):
    # https://de.wikipedia.org/wiki/St._Jacobi_(Hamburg)
    m.lon, m.lat = 10.00055556, 53.55027778
    m.osm = [
        "w142944360",
        "w363121701",
        "w363198780",
        "w363206150",
        "w363198770",
        "w363198779",
        "w363121696",
    ]
    s = _Site(m, -11.48, 9.54, 4.92)
    brick, roof, stone = "#a05a43", "#694941", "#c29b79"
    # Asymmetric roof. The lower slope continues over the fourth aisle.
    s.box(19.8, -3.94, 6.1, 54.1, 33.2, 12.2, brick)
    s.box(19.8, 0, 13.95, 54.1, 25.32, 5.9, brick)
    for y, z in [(-20.54, 12.2), (12.66, 16.9)]:
        s.face([(-7.25, y, z), (46.85, y, z), (46.85, 0, 34.3), (-7.25, 0, 34.3)], roof)
        for x in (-7.25, 46.85):
            s.face([(x, y, z), (x, 0, z), (x, 0, 34.3)], brick)
        f = s.at(-7.25, y) if y < 0 else s.at(46.85, y, 180)
        _side(f, 54.1, 7, z, brick, stone, portal=True)
        for k in range(1, 7):
            p = -7.25 + k * 54.1 / 7
            s.face(
                [(p, y, z + 0.08), (p + 0.13, y, z + 0.08), (p + 0.13, 0, 34.38), (p, 0, 34.38)],
                "#765952",
            )
    _apse(s, 46.85, 12.5, 14.6, 17.1, 34.3, brick, roof, stone)
    # Stepped brick sacristy adjoining the choir, facing the Steinstraße.
    s.box(43.1, -13.6, 6.45, 8.3, 12.8, 12.9, brick)
    s.roof(39, 47.5, -13.6, 13, 12.9, 17.7, "#965438", brick)
    wing = s.at(47.28, -13.6, 90)
    for z in [2.4, 8.4]:
        for x in [-4, 0, 4]:
            wing.lancet(x, z, 2.6, 3.7, TRIM, False, z > 6)
    s.box(0, 0, 21.75, 14.5, 14.5, 43.5, brick)
    for f, _ in _walls(s, 14.5, 14.5):
        for x in [-3.6, 0, 3.6]:
            f.arch(x, 34, 1.55, 5.5, "#463533", 0.09, True)
        f.box(0, -0.1, 42.9, 14.8, 0.7, 0.5, STONE)
    west = s.at(-7.29, 0, -90)
    _entrance(west, brick)
    for x in (-9.72, 9.72, 16.3):
        west.lancet(x, 3.8, 3.38, 11.5 if x < 12 else 7.3, stone, True, x < 12)
    for x in (-6.91, 6.91, 13.13, 19.87, -12.15):
        h = 28 if abs(x) < 7 else 11
        west.box(x, -0.47, h / 2, 0.84, 1.19, h, brick)
        west.box(x, -0.47, h, 0.94, 1.32, 0.37, stone)
    for x in (-3.46, 0, 3.46):
        west.lancet(x, 15.2, 2.28, 13.71 - abs(x) * 0.66, stone)
    # North rooms and gabled entrance on the south aisle.
    s.box(26.5, 16.1, 4.35, 43, 7.6, 8.7, brick)
    s.roof(4.8, 48.2, 16.1, 7.99, 8.7, 12.6, roof, brick, 3.45)
    wing = s.at(48, 19.91, 180)
    for i in range(12):
        wing.lancet(1.82 + 3.57 * i, 2.6, 1.94, 4.86, stone, False, i % 3 == 1)
    wing.box(21.54, -0.22, 8.37, 43.21, 0.42, 0.33, STONE)
    s.box(26.4, -23.28, 5.34, 8.0, 6.62, 10.68, brick)
    s.at(26.4, -26.59, 90).roof(0, 9.63, 0, 8.21, 10.68, 15.71, roof, brick)
    entry = s.at(26.4, -26.59)
    entry.arch(0, 0.1, 5.91, 9.5, stone, 0.13, True)
    entry.arch(0, 0.1, 5.25, 8.9, DARK, 0.21, True)
    entry.disk(0, 11.23, 0.99, STONE)
    entry.disk(0, 11.23, 0.79, GLASS, 0.24)
    for i in (-1, 1):
        entry.box(3.64 * i, -0.37, 5.36, 0.71, 1.48, 10.72, brick)
        entry.box(3.64 * i, -0.37, 10.76, 0.94, 1.54, 0.46, stone)
    # Hopp & Jäger's light metal lantern and angular corner fins.
    s.poly([(x, y) for x, y, z in _ring(5.96, 8, 0)], 43.5, 65, "#b1b8b2")
    for i in range(8):
        f = s.at(0, 0, i * 45).at(0, -5.51)
        for x in (-1.6, -0.8, 0, 0.8, 1.6):
            f.panel(x, 45, 0.26, 10, "#4e5150")
            f.panel(x, 59, 0.22, 4.7, "#727572")
        f.clock(57.2, 1.62, "#474749", "#d3cdbf")
        if i % 2:
            f.box(0, -1.45, 52, 1.12, 3, 17, "#67716e")
            f.box(0, -1.22, 61, 0.64, 2.5, 1.8, "#88928d")
    _spire(s, 5.98, 65, 123.5, ["#84928e", "#929e9f", "#7d8988"])


def build_katharinen(m):
    # https://de.wikipedia.org/wiki/St._Katharinen_(Hamburg)
    m.lon, m.lat = 9.99416667, 53.54583333
    m.osm = [
        "w363239302",
        "w429632206",
        "w363239299",
        "w429850672",
        "w429850671",
        "w380543420",
        "w429850689",
        "w380543438",
        "w429632210",
        "w429850683",
        "w429850687",
        "w429850674",
        "w429850675",
        "w429850676",
        "w429850669",
        "w429850679",
        "w429850682",
        "w429850686",
        "w429850678",
        "w429850673",
        "w429850670",
        "w429850677",
        "w429850684",
        "w429632197",
        "w429632202",
    ]
    s = _Site(m, -10.65, 16.77, -5.55)
    brick, roof, stone = "#995341", "#52433f", "#bd9779"
    s.box(27.5, 2.2, 10.3, 44, 30, 20.6, brick)
    s.roof(5.5, 49.5, 2.2, 30, 20.6, 39.7, roof, brick)
    _side(s.at(49.5, 17.2, 180), 44, 6, 20.6, brick, stone)
    _side(s.at(5.5, -12.8), 44, 6, 20.6, brick, stone)
    _apse(s.at(0, 2.2), 49.5, 16.4, 30, 20.6, 39.7, brick, roof, stone, 7)
    west = s.at(5.49, 0, -90)
    for x in (-12, 9.6):
        west.lancet(x, 4.1, 4.4, 14.9, stone, True, x < 0)
    for x in (-1, 37):
        s.face([(x, -20.3, 9.6), (x, -12.8, 9.6), (x, -12.8, 13.5)], brick)
    s.box(18, -16.5, 4.8, 38, 7.2, 9.6, brick)
    _side(s.at(-1, -20.1), 38, 6, 9.6, brick, stone, portal=True)
    s.face([(-1, -20.3, 9.7), (37, -20.3, 9.7), (37, -12.8, 13.5), (-1, -12.8, 13.5)], roof)
    s.box(2.3, -9.6, 6.8, 6.62, 6.7, 13.6, brick)
    s.roof(-1.04, 5.63, -9.62, 6.7, 13.6, 17.4, roof, brick)
    s.at(-1.04, -9.61, -90).lancet(0, 3.8, 3.39, 8.66, stone)
    s.box(0, 0, 22.5, 12.8, 12.8, 45, brick)
    for h in (1, 19, 21, 41, 43.7, 45):
        s.box(0, 0, h, 13.7, 13.7, 0.64, STONE)
    for f, _ in _walls(s, 12.8, 12.8):
        f.panel(0, 21, 7.8, 19, "#9b795f")
        for x in (-2.25, 2.25):
            f.lancet(x, 23, 2.3, 8.1, STONE, False)
        f.clock(36, 3.36)
        for x in (-5.85, 5.85):
            f.box(x, -0.27, 20.5, 1.08, 0.82, 41, "#a86650")
    f = s.at(-6.48, 0, -90)
    _entrance(f, stone)
    f.lancet(0, 12, 4.3, 6.6, STONE, False)
    # Bell-shaped copper domes separated by three open lanterns.
    tiers = [(45, 51, 6.85, 64), (64, 74, 4.82, 82), (82, 89, 3.56, 96)]
    for z, peak, r, t in tiers:
        s.round(z, z + 0.62, r * 1.07, r * 1.07, COPPER, 16)
        _dome(
            s,
            [
                (z + 0.56, r),
                (z + 1.6, r * 0.99),
                (z + 2.7, r * 0.9),
                (peak - 1.6, r * 0.68),
                (peak - 0.45, r * 0.62),
                (peak, r * 0.72),
            ],
            "#54413d",
            "#91796c",
            16,
        )
        s.round(peak, t, r * 0.37, r * 0.35, DARK, 12)
        for i in range(8):
            f = s.at(0, 0, i * 45)
            f.box(0, -r * 0.58, (peak + t) / 2, r * 0.155, r * 0.19, t - peak, "#7c584b")
            f.box(0, -r * 0.56, t - 0.6, r * 0.22, r * 0.23, 1, STONE)
            f.box(0, -r * 0.56, peak + 0.55, r * 0.23, r * 0.23, 0.8, "#ac8f72")
        s.round(t - 1, t, r * 0.70, r * 0.76, COPPER, 16)
    _dome(s, [(96, 2.53), (98, 2.56), (101, 1.1), (105, 0.67), (113, 0.16)], COPPER, "#8e775e", 16)
    s.round(112, 116.7, 0.15, 0.13, GOLD, 8)
    s.round(112.6, 113.8, 0.85, 1.1, GOLD, 10)
    for i in range(8):
        f = s.at(0, 0, i * 45)
        f.round(113.8, 114.6, 0.24, 0.06, GOLD, 5, y=1)


def build_mariendom(m):
    # https://de.wikipedia.org/wiki/St._Marien-Dom_(Hamburg)
    m.lon, m.lat = 10.0137, 53.55766
    m.osm = [
        "w362792050",
        "w362808396",
        "w362831072",
        "w362942071",
        "w362831077",
        "w362807109",
        "w362832535",
        "w362832536",
        "w362808394",
        "w362832537",
        "w362832538",
        "w362807108",
        "w362808395",
        "w362942073",
        "w844728225",
    ]
    s = _Site(m, -0.88, -0.25, 44)
    brick, roof, stone = "#b6654a", "#495756", "#c67f5b"
    s.box(-11.05, 0, 5.4, 46.3, 22.4, 10.8, brick)
    s.box(-11.05, 0, 10.8, 46.3, 10.8, 21.6, brick)
    s.roof(-34.2, 12.1, 0, 11.1, 21.6, 30, roof, brick)
    for sign in [-1, 1]:
        f = s.at(-28, -11.2) if sign < 0 else s.at(-6, 11.2, 180)
        _side(f, 22, 6, 10.8, brick, stone, point=False)
        g = s.at(8.99, 11.2 * sign, 180 if sign > 0 else 0)
        g.face([(-3.11, 0, 10.8), (3.11, 0, 10.8), (3.11, 6, 15), (-3.11, 6, 15)], roof)
        x = -3.11 * sign
        g.face([(x, 0, 10.8), (x, 6, 10.8), (x, 6, 15)], brick)
        for x in (-1.46, 1.46):
            g.lancet(x, 3, 1.81, 5.77, stone, False)
        f.face([(0, 0, 10.8), (22, 0, 10.8), (22, 6, 15), (0, 6, 15)], roof)
        upper = f.at(0, 5.4)
        for i in range(9):
            upper.arch(1.2 + 2.45 * i, 16, 1.38, 4, GLASS)
    # Transept, east apse and rose windows.
    s.box(0, 0, 10.8, 11.78, 25.6, 21.6, brick)
    s.at(0, 0, 90).roof(-12.8, 12.8, 0, 11.78, 21.6, 30, roof, brick)
    for y in (-1, 1):
        f = s.at(0, 12.8 * y, 180 if y > 0 else 0)
        f.clock(15.7, 3.5, STONE, "#597b9b", True)
        f.box(0, -0.1, 21.3, 12, 0.5, 0.5, stone)
        for x in (-0.94, 0.94):
            f.arch(x, 22.3, 0.79, 2.02, DARK)
    for sign in (-1, 1):
        f = s.at(0, 12.8 * sign, 180 if sign > 0 else 0)
        f.box(0, -0.14, 10.64, 11.89, 0.49, 0.39, stone)
        for x in (-5.45, 5.45):
            f.box(x, -0.21, 10.7, 0.74, 0.64, 21.4, "#a0573d")
            f.box(x, -0.24, 10.61, 0.96, 0.85, 0.58, STONE)
        for x in (-2.85, 0, 2.85):
            f.lancet(x, 2.1, 2.18, 6.57, stone, False, x == 0)
    f = s.at(12.13, 0, 90)
    for x in (-8.31, 8.31):
        f.lancet(x, 3, 2.52, 6.91, stone, False)
    s.round(0, 21.4, 5.38, 5.38, brick, 32, x=12.1)
    s.round(21.3, 25.6, 5.65, 0, roof, 32, x=12.1)
    for i in range(-4, 5):
        f = s.at(12.1, 0, 90 + i * 19).at(0, -5.4)
        f.arch(0, 17.9, 1.24, 2.7, TRIM)
        if not i % 2:
            f.lancet(0, 4, 2.05, 10, stone, False, True)
    for sign in (-1, 1):
        turret = s.at(-30.8, 8.1 * sign)
        _tower(turret, 7.3, 39, 45, 64, brick, "#566263")
        for f, _ in _walls(turret, 7.3, 7.3):
            for z in (8, 15, 22, 29, 35):
                f.box(0, -0.1, z, 7.48, 0.46, 0.39, "#774838")
            for z in (9, 16, 23):
                for x in (-1.35, 1.35):
                    f.arch(x, z, 1.64, 4.6, "#503a38")
            for x in (-2.28, 0, 2.28):
                f.arch(x, 30, 1.33, 3.85, DARK)
                f.arch(x, 35.65, 1.42, 2.3, TRIM)
        turret.at(-3.65, 0, -90).arch(0, 0, 3, 6, DARK)
    f = s.at(-34.21, 0, -90)
    f.clock(14.4, 3.52, STONE, "#5881a0", True)
    f.arch(0, 0, 5.2, 8.1, STONE, 0.36, True)
    f.arch(0, 0, 4.3, 7.3, DARK, 0.42, True)
    for x in range(-3, 4):
        f.arch(x, 21.3, 0.65, 4.4 - abs(x) * 0.77, "#573632")


def _half(r, dy=0):
    return [(cos(i * pi / 32) * r, sin(i * pi / 32) * r + dy) for i in range(33)]


def _gold_letters(f, z):
    # The raised gold caps are a distinctive part of the eastern portico.
    glyphs = {
        "P": "75744",
        "L": "44447",
        "A": "25755",
        "N": "57775",
        "E": "74647",
        "T": "72222",
        "R": "75765",
        "I": "72227",
        "U": "55557",
        "M": "57755",
    }
    for i, c in enumerate("PLANETARIUM"):
        for j, row in enumerate(glyphs[c][:5]):
            for x in range(3):
                if int(row) & (4 >> x):
                    f.panel(
                        (i - 5) * 1.34 + 0.236 * (x - 1),
                        z + (4 - j) * 0.22,
                        0.24,
                        0.23,
                        "#f2df99",
                        0.25,
                        True,
                    )


def build_planetarium(m):
    # https://de.wikipedia.org/wiki/Planetarium_Hamburg
    # https://metropolregion.hamburg.de/natur-und-kultur-erleben/industriekultur-am-wasser/wassertechnik/wasserturm-stadtpark-hh-11190
    m.lon, m.lat = 10.00888889, 53.5972222
    m.osm = [
        "w316456245",
        "w316456248",
        "w316456272",
        "w316456273",
        "w316456274",
        "w316456276",
        "w316456275",
        "w825390694",
    ] + ["w316456" + str(i) for i in [244, 247, *range(249, 272)]]
    s = _Site(m, 5.3, 10.65, 67.5)
    brick, trim, shade = "#b06d52", "#d3c3a9", "#724638"
    # Concentric steps and the half-round raised garden around the back.
    for i in range(8):
        r = 27.35 - i * 0.36
        s.poly(_half(r, 1) + [(-r, -6.7), (r, -6.7)], 0, 0.4 + 0.53 * i, "#aca38f")
    s.box(0, -8.5, 2.18, 37.5, 17.4, 4.36, trim)
    s.box(0, -3, 3.8, 37.8, 29, 1, trim)
    for i in range(12):
        s.box(0, -19.05 + i * 0.17, 0.19 + i * 0.34, 17, 0.59, 0.37, "#b3a995")
    for sign in (-1, 1):
        for i in range(2):
            s.box(sign * (10.3 + i * 5.7), -17.35, 2.34, 4.2, 1.58, 4.68, trim)
        s.box(sign * 11.55, -8.3, 24.7, 5.9, 16.6, 40.5, brick)
        s.box(sign * 11.56, -8.3, 45, 6.12, 16.93, 0.48, trim)
        wing = s.at(sign * 11.55, -16.6)
        wing.arch(0, 4.5, 2.95, 6.5, shade)
        wing.arch(0.06, 4.54, 2.6, 6.18, "#935840", 0.23)
        wing.panel(0, 39.5, 0.19, 5.6, shade)
        wing.box(0, -0.2, 39.4, 0.51, 0.5, 0.5, COPPER)
        # Long inset louvers on the flank.
        side = s.at(sign * 14.5, -7.7, 90 * sign)
        for x in range(-5, 7, 3):
            side.panel(x, 14, 0.62, 25, shade)
            for k in range(5):
                side.panel(x, 15 + k * 4.5, 0.3, 2.1, GLASS, 0.11)
    s.poly(_half(14.5) + [(-8.6, 0), (-8.6, -14.5), (8.6, -14.5), (8.6, 0)], 4.3, 45, brick)
    # Colonnade on the lower gallery. Beam follows the D-shaped perimeter.
    for i in range(13):
        f = s.at(0, 0, 90 + 15 * i)
        f.box(0, -17.32, 8.35, 0.93, 1.11, 7.74, brick)
        f.box(0, -17.32, 4.69, 1.04, 1.23, 0.42, trim)
        if i < 12:
            g = f.at(0, 0, 7.5)
            g.box(0, -17.28, 12.25, 4.86, 2.28, 0.6, trim)
            g.box(0, -14.51, 27, 0.56, 0.27, 31, shade)
            for j in range(5):
                g.panel(0, 15 + j * 5.3, 0.45, 2.81, GLASS, 14.74, j == 1 and i % 2 == 0)
    for sign in (-1, 1):
        s.box(16.55 * sign, -8.35, 12.25, 4.15, 16.9, 0.65, trim)
        for y in [-4.3, -8.7, -13.1, -16]:
            s.box(17.37 * sign, y, 8.36, 0.98, 0.85, 7.7, brick)
    # Monumental arch set into the wing tips. The opening is intentionally
    # deep with separate piers rather than a painted arch on a solid wall.
    front = s.at(0, -16.62)
    front.box(0, 1, 37.55, 17.2, 2, 14.9, brick)
    front.arch(0, 29.3, 13.4, 10.3, shade)
    front.arch(0.16, 29.6, 12.48, 9.33, "#965e4b", 0.13)
    for i in range(3):
        front.panel((i - 1) * 0.84, 34.8, 0.7, 1.7 + 0.61 * (i == 1), "#714137", 0.23)
    front.panel(0, 34, 2.62, 0.75, "#773d2c", 0.23)
    front.panel(0, 4.5, 16.84, 23.2, "#483530", -1.6)
    for i in range(-2, 3):
        front.panel(3 * i, 4.7, 1.96, 9.7, GLASS, -1.47, i % 2 == 0)
        front.box(3 * i, 0.9, 26.8, 2.8, 1.85, 3.02, shade)
        front.arch(3 * i, 24.95, 2.1, 1.66, "#442e29", 0.08)
    for i in range(6):
        x = (i - 2.5) * 3
        front.box(x, 1, 16.4, 0.95, 2.35, 23.9, brick)
        for z in [4.57, 7.3, 27.56]:
            front.box(x, 0.95, z, 1.21, 2.68, 0.46, trim)
    front.box(0, 0.66, 29.02, 17.22, 1.46, 2.98, brick)
    front.box(0, 0.69, 30.56, 17.55, 1.91, 0.37, "#66877c")
    front.box(0, 0.8, 45.05, 29.38, 1.98, 0.49, trim)
    m.detail = True
    _gold_letters(front, 28.54)
    m.detail = False
    # Observation deck rail around the curved perimeter and the wings.
    m.detail = True
    for i in range(12):
        f = s.at(0, 0, 97.5 + 15 * i).at(0, -14.29)
        f.box(0, 0, 46.18, 3.83, 0.083, 0.11, GLASS)
        f.box(1.84, 0, 45.55, 0.105, 0.106, 1.3, GLASS)
        f.box(0, 0, 45.55, 0.105, 0.106, 1.3, GLASS)
    for g, length in [
        (s.at(0, -16.31), 28.57),
        (s.at(14.28, -8.16, 90), 16.33),
        (s.at(-14.28, -8.16, -90), 16.33),
    ]:
        g.box(0, 0, 46.18, length, 0.105, 0.11, GLASS)
        posts = round(length / 2)
        for i in range(posts + 1):
            g.box((i / posts - 0.5) * length, 0, 45.65, 0.105, 0.105, 1.17, GLASS)
    m.detail = False
    s.round(45.25, 57.38, 13.34, 13.34, "#925944", 48)
    for z, col in ((45.59, trim), (53.72, trim), (57.45, "#eee0c7")):
        s.round(z - 0.14, z + 0.16, 13.58, 13.73, col, 48)
    for i in range(32):
        f = s.at(0, 0, i * 11.25).at(0, -13.3)
        f.box(-1.3, -0.03, 49.5, 0.4, 0.45, 7.8, brick)
        f.panel(0, 49, 0.55, 3.48, GLASS, 0.09, i % 5 == 1)
        f.disk(0, 56.16, 0.33, DARK, 0.08, 10)
    s.round(57.55, 58.18, 13.96, 13.92, trim, 48)
    # Flattened copper cap with radially raised ribs.
    _dome(
        s,
        [
            (58.15, 13.4),
            (59.6, 12.19),
            (61.07, 10.46),
            (62.46, 8.13),
            (63.45, 5.88),
            (64.21, 3.19),
            (64.5, 0.35),
        ],
        "#486a69",
        "#6e8885",
        48,
    )
    s.round(64.42, 65.77, 0.15, 0.07, GLASS, 8)


def build_elbtunnel(m):
    # https://de.wikipedia.org/wiki/St.-Pauli-Elbtunnel
    m.lon, m.lat = 9.9666361111, 53.545927778
    m.osm = ["w48361392", "w362565055", "w697524432", "w697624037", "w362565056"]
    s = _Site(m, -2.14, -8.23, -0.62)
    stone, light, trim = "#c7a773", "#d8be90", "#a18a69"
    s.round(0, 13.8, 12.51, 12.51, stone, 48)
    s.round(0.3, 1.8, 12.72, 12.66, trim, 48)
    s.round(12.83, 13.12, 12.82, 12.81, light, 48)
    for i in range(-5, 6):
        f = s.at(0, 0, 12 * i).at(0, -12.49)
        f.panel(0, 2.1, 1.61, 9.88, GLASS, 0.11, i % 2 == 0)
        f.box(0, -0.1, 7, 0.13, 0.28, 10, trim)
        f.box(-1.32, -0.09, 7, 0.62, 0.43, 11.86, light)
        for z in [3.7, 6, 8.2, 10.4]:
            f.panel(0, z, 1.61, 0.14, trim, 0.17)
    s.box(0, 4.26, 6.88, 30.4, 19.1, 13.76, stone)
    s.box(0, 4.26, 1, 30.75, 19.5, 2, trim)
    s.box(0, 4.26, 13.91, 31, 19.65, 0.42, light)
    for sign in (-1, 1):
        f = s.at(sign * 15.22, 4.26, sign * 90)
        f.face([(-9.78, 0, 14.06), (9.78, 0, 14.06), (0, 0, 16.82)], light)
        f.face([(-9.96, -0.3, 14.1), (0, -0.3, 17), (0, 7, 17), (-9.96, 7, 14.1)], "#635044")
        f.face([(9.96, -0.3, 14.1), (0, -0.3, 17), (0, 7, 17), (9.96, 7, 14.1)], "#635044")
        f.arch(0, 0, 7.4, 5.67, trim, 0.22)
        f.arch(0, 0, 6.57, 5.24, "#362f30", 0.3)
        f.arch(0, 0.25, 5.86, 4.73, "#51474a", 0.39)
        for i in (-1, 1):
            f.box(i * 4.35, -0.18, 7.06, 0.7, 0.53, 13.9, light)
            for j in range(3):
                x = (5.4 + j * 1.35) * i
                f.panel(x, 3.5, 0.69, 9.57, GLASS, 0.16, j == 0)
                for z in (5, 8, 11):
                    f.panel(x, z, 0.69, 0.15, trim, 0.28)
        for i in range(-2, 3):
            f.panel(1.38 * i, 10.05, 0.64, 1.76, DARK, 0.16)
    n = s.at(0, 13.8, 180)
    for i in [-2, -1, 0, 1, 2]:
        n.box(4.54 * i, -1.27, 4.14, 0.91, 2.54, 8.28, light)
        if i < 2:
            n.panel(4.54 * i + 2.27, 0, 3.64, 6.7, DARK, 0.12)
            n.panel(4.54 * i + 2.27, 5.2, 3.37, 1.22, GLASS, 0.2, True)
            n.box(4.54 * i + 2.27, -0.23, 3.14, 0.14, 0.12, 6.27, trim)
    for x in (-13, 13):
        n.box(x, -0.11, 7, 3.96, 0.21, 13.83, light)
        for z in (2, 4.7, 7.4, 10.1):
            n.panel(x, z, 1.37, 1.75, trim, 0.29)
            n.panel(x, z + 0.13, 1.08, 1.46, GLASS, 0.34, z == 4.7)
    n.box(0, -1.26, 8.18, 20.7, 2.84, 0.77, trim)
    n.face([(-10.5, -2.69, 8.4), (10.5, -2.69, 8.4), (0, -2.69, 10.84)], light)
    for sign in (-1, 1):
        n.face(
            [(10.51 * sign, -2.74, 8.4), (0, -2.74, 10.88), (0, 0, 10.88), (10.51 * sign, 0, 8.4)],
            "#6a5441",
        )
        n.face(
            [
                (10.52 * sign, -2.8, 8.4),
                (0, -2.8, 10.88),
                (0, -2.8, 11.06),
                (10.52 * sign, -2.8, 8.58),
            ],
            trim,
        )
    for x in range(-9, 10, 3):
        n.panel(x, 10.45, 1.29, 1.66, GLASS)
    # Copper drum, portholes with ridged reveals and the gently domed lid.
    _dome(
        s,
        [
            (13.5, 12.97),
            (14.6, 12.3),
            (16.32, 11.19),
            (17.65, 10.2),
            (19.2, 8.65),
            (20.55, 6.75),
            (21.64, 4.67),
            (22.19, 2.35),
            (22.3, 0.5),
        ],
        "#6e5043",
        "#967a62",
        48,
    )
    for i in range(16):
        f = s.at(0, 0, i * 22.5)
        f.box(0, -11.87, 15.29, 1.66, 1.25, 1.61, "#6e5043")
        f.disk(0, 15.29, 0.94, "#916f4c", 12.51)
        f.m.glow = i % 3 == 0
        f.disk(0, 15.29, 0.76, GLASS, 12.56)
        f.m.glow = False
        f.panel(0, 14.5, 0.1, 1.55, STONE, 12.59)
        f.panel(0, 15.24, 1.55, 0.1, STONE, 12.59)
    s.round(22.19, 22.64, 1.44, 1.16, "#645342", 32)


def build_wasserschloss(m):
    # https://de.wikipedia.org/wiki/Wasserschloss_(Hamburg)
    m.lon, m.lat = 10.000144, 53.54557
    m.osm = ["w60578576", "w800007389", "w800007387", "w800007388"]
    s = _Site(m, -5.42, -2.6, 26.6)
    brick, roof, cream, green = "#8a4d3a", "#4e555b", "#ecdcc3", "#6a9c8a"
    # Lower machinery hall on the tapered canal spur.
    s.poly([(5.2, -6.72), (20.52, -6.72), (20.52, 2.32), (5.2, 5.42)], 0, 9.6, brick)
    s.face(
        [(5.1, -6.88, 9.6), (20.8, -6.88, 9.6), (20.8, -2.1, 11.16), (5.1, -0.8, 11.16)], "#755957"
    )
    s.face(
        [(5.1, 5.68, 9.6), (20.8, 2.51, 9.6), (20.8, -2.1, 11.16), (5.1, -0.8, 11.16)], "#755957"
    )
    s.box(24.14, -5.25, 3.76, 7.3, 2.92, 7.52, brick)
    s.box(24.14, -5.25, 7.64, 7.53, 3.18, 0.24, "#817372")
    for wing in [s.at(5.95, -6.73), s.at(20.51, 2.33, 168.57)]:
        wing.box(7.2, -0.12, 9.33, 14.46, 0.38, 0.28, cream)
        wing.box(7.2, -0.12, 3.81, 14.46, 0.4, 0.24, "#c48557")
        for i in range(5):
            x = 1.5 + 2.78 * i
            wing.lancet(x, 4.8, 1.92, 3.34, cream, False, i % 3 == 1)
            wing.arch(x, 1.2, 1.48, 1.75, "#573e37", 0.13)
            wing.panel(x, 1.34, 1.15, 0.85, GLASS, 0.2)
    for f in [s.at(24.14, -6.73), s.at(24.14, -3.78, 180)]:
        f.box(0, -0.08, 3.85, 7.39, 0.31, 0.29, cream)
        for x in (-2.15, 0, 2.15):
            f.lancet(x, 4.5, 1.58, 2.69, cream, False, x == 0)
    f = s.at(20.54, -2.1, 90)
    f.face([(-4.56, 0, 9.6), (4.5, 0, 9.6), (0, 0, 11.14)], brick)
    for i in [-1, 1]:
        for j in range(2):
            x = i * (1.17 + j * 1.27)
            f.panel(x, 6.67, 1.28, 1.23, cream)
            f.panel(x, 6.77, 1.14, 1.03, "#466072", 0.14, j == 1)
        f.panel(i * 1.24, 2.2, 2.39, 3.54, "#474343")
    s.round(7.6, 11.35, 0.41, 0.42, brick, 12, x=22.3, y=-4.5)
    s.round(11.25, 11.66, 0.52, 0.52, "#534643", 12, x=22.3, y=-4.5)
    # Window hoods and stepped white facade of the lifting station.
    s.box(0, 0, 8.65, 11.59, 13.45, 17.3, brick)
    s.box(0, 0, 16.71, 11.61, 13.48, 1.24, cream)
    s.box(0, 0, 17.35, 11.91, 13.64, 0.27, green)
    s.at(0, 0, 90).roof(-6.89, 6.89, 0, 11.87, 17.39, 24.25, roof, brick, 5.66)
    for k, (f, w) in enumerate(_walls(s, 11.6, 13.46)):
        f.box(0, -0.11, 3.79, w + 0.29, 0.48, 0.22, cream)
        f.box(0, -0.08, 0.54, w + 0.31, 0.39, 1.05, "#725445")
        for j in range(5):
            x = (j - 2) * w * 0.16
            if k != 1:
                f.arch(x, 1.28, 1.47, 1.81, "#51342e", 0.14)
                f.panel(x, 1.41, 1.09, 1.06, GLASS, 0.21, j == 1)
            for z in (4.4, 8.5, 12.8):
                if k == 1 and z < 8:
                    continue
                f.arch(x, z, 1.72, 3.17, cream, 0.08)
                f.m.glow = (j + int(z) + k) % 4 == 0
                f.arch(x, z + 0.17, 1.44, 2.85, GLASS, 0.134)
                f.m.glow = False
                f.panel(x, z, 0.13, 2.53, cream, 0.18)
                f.panel(x, z + 1.93, 1.45, 0.12, cream, 0.18)
        for x in [-w * 0.48, w * 0.48]:
            f.box(x, -0.1, 7.9, 0.51, 0.4, 15.8, brick)
        for j in range(2):
            d = f.at((j - 0.5) * 4, -0.02)
            d.box(0, 1.44, 18.42, 1.84, 2.74, 1.84, "#54555a")
            d.panel(0, 17.7, 1.54, 1.66, cream)
            for x in [-0.35, 0.35]:
                d.panel(x, 17.82, 0.54, 1.28, GLASS, 0.14)
            d.round(19.3, 19.72, 1.35, 1.15, green, 8, y=1.16)
            d.round(19.72, 20.82, 1.15, 0.079, green, 8, y=1.16)
    for sign in [-1, 1]:
        s.box(-1.8, sign * 4.18, 20.05, 1.15, 1.11, 7.88, brick)
        s.box(-1.8, sign * 4.18, 23.84, 1.32, 1.36, 0.5, DARK)
    t = s.at(4.98, 5.66)
    t.round(0, 15.73, 1.7, 1.7, brick, 12)
    t.round(15.7, 19.6, 1.74, 1.74, cream, 12)
    t.round(19.41, 19.88, 2.16, 2.07, DARK, 12)
    _dome(t, [(19.77, 2.14), (20.2, 1.8), (21.62, 1.07), (23.16, 0.26)], green, "#abd4a1", 12)
    t.round(23.05, 24.1, 0.09, 0.04, GOLD, 8)
    for i in range(8):
        face = t.at(0, 0, i * 45).at(0, -1.72)
        face.disk(0, 18.05, 0.46, "#22393b")
        face.disk(0, 18.05, 0.31, PATINA, 0.19)
        face.arch(0, 12.5, 0.83, 3.2, cream)
        face.arch(0, 12.66, 0.61, 2.9, DARK, 0.14)


def _lerp(a, b, t):
    return tuple(x + (y - x) * t for x, y in zip(a, b))


def _unit(a, b):
    dx, dy = b[0] - a[0], b[1] - a[1]
    d = hypot(dx, dy)
    return dx / d, dy / d, d


def _glass(i, j):
    colors = ["#476275", "#547283", "#5f7c8e", "#3f5e73", "#698495", "#648091"]
    return colors[(i * i * 3 + j * j * 7 + j * i * 31 + 2 * i + 3 * j) % len(colors)]


def _dance_tower(s, plan, levels):
    peak = levels[-1][2]
    # Changes in rake use whole-storey creases. The angle of the steel
    # blades follows the actual facade instead of a texture on a cuboid.
    for j in range(len(plan)):
        a, b = plan[j - 1], plan[j]
        dx, dy, d = _unit(a, b)
        n = round(d / 2.32)
        for seg in range(len(levels) - 1):
            ux, uy, z = levels[seg]
            vx, vy, t = levels[seg + 1]
            floors = round((t - z) / 3.52)

            def p(u, v, out=0):
                return (
                    a[0] + dx * u + ux + (vx - ux) * v + dy * out,
                    a[1] + dy * u + uy + (vy - uy) * v - dx * out,
                    z + (t - z) * v,
                )

            s.face([p(0, 0), p(d, 0), p(d, 1), p(0, 1)], "#243542")
            for k in range(n):
                x = k * d / n
                x2 = (k + 1) * d / n
                for q in range(floors):
                    v = q / floors
                    lit = (k * 29 + q * 23 + j * 7 + seg * 19 + k * q * 3) % 17 in (3, 4)
                    s.m.detail = True
                    s.face(
                        [
                            p(x, v, 0.035),
                            p(x2, v, 0.035),
                            p(x2, v + 0.22 / floors, 0.035),
                            p(x, v + 0.22 / floors, 0.035),
                        ],
                        "#536274",
                    )
                    s.m.detail = False
                    s.m.glow = lit
                    s.face(
                        [
                            p(x + 0.17, v + 0.25 / floors, 0.06),
                            p(x2 - 0.12, v + 0.25 / floors, 0.06),
                            p(x2 - 0.12, v + 0.95 / floors, 0.06),
                            p(x + 0.17, v + 0.95 / floors, 0.06),
                        ],
                        _glass(k + j, q + seg),
                    )
                    s.m.glow = False
                s.face(
                    [p(x + 0.08, 0), p(x + 0.08, 0, 0.52), p(x + 0.08, 1, 0.52), p(x + 0.08, 1)],
                    "#84949e",
                )
                s.face(
                    [
                        p(x - 0.075, 0, 0.52),
                        p(x + 0.08, 0, 0.52),
                        p(x + 0.08, 1, 0.52),
                        p(x - 0.075, 1, 0.52),
                    ],
                    "#c0ccd1",
                )
                s.face(
                    [
                        p(x - 0.075, 0),
                        p(x - 0.075, 0, 0.52),
                        p(x - 0.075, 1, 0.52),
                        p(x - 0.075, 1),
                    ],
                    "#667887",
                )
        f = s.at(a[0] + vx, a[1] + vy, degrees(atan2(dy, dx)))
        f.box(d / 2, 0, t + 0.21, d, 0.57, 0.45, "#687980")
        s.m.detail = True
        for k in range(n):
            f.box(k * d / n, 0, t + 0.56, 0.15, 0.15, 1.21, "#454e52")
        f.box(d / 2, 0, t + 1.11, d, 0.13, 0.14, GLASS)
        s.m.detail = False
    s.poly([(x + vx, y + vy) for x, y in plan], peak - 0.12, peak + 0.06, "#5e626a")


def build_tanzende(m):
    # https://de.wikipedia.org/wiki/Tanzende_T%C3%BCrme
    m.lon, m.lat = 9.968167, 53.549611
    m.osm = ["w181630348", "w1383596417", "w284578901", "w284578900"]
    s = _Site(m)
    _dance_tower(
        s,
        [(-17.7, -22.82), (18.14, -17.51), (27.1, -0.12), (-14.33, -6.14)],
        [(0, 0, 0), (-2.01, 2.38, 24.5), (1.72, -0.44, 60), (-0.83, -2.62, 85)],
    )
    _dance_tower(
        s,
        [(-25.69, 0.43), (17.59, 7.6), (25.01, 21.57), (-21.93, 19.83)],
        [(0, 0, 0), (2.6, 0.6, 24), (-1.31, -2.35, 55), (1.4, -0.54, 75)],
    )
    link = s.at(0.6, 0.58, 8.7)
    link.box(0, 0, 34.8, 19.2, 15, 69.6, "#21313d")
    for i in range(20):
        link.box(0, 0, 1.88 + 3.46 * i, 19.28, 14.4, 2.63, "#36536a")
    for sign, x, y, z in [(1, -2, 9, 75), (-1, 1, -11, 85)]:
        top = s.at(x, y, 8.7)
        top.box(0, 0, z + 1.41, 18, 6.51, 2.81, "#545d60")
        top.box(0, 0, z + 2.9, 18.3, 6.83, 0.24, "#989d9a")
        for i in range(5):
            top.box(3.1 * i - 6.2, 0, z + 3.43, 2.19, 3.8, 1, "#858d90")
            top.round(z + 3.91, z + 4.05, 0.86, 0.81, DARK, 12, x=3.1 * i - 6.2)
            top.box(3.1 * i - 6.2, 0, z + 4.11, 1.91, 0.13, 0.13, STONE)
        for i in range(3):
            top.box(-6 - 1.42 * i, sign * 2, z + 4, 0.12, 0.12, 7, DARK)


def build_dockland(m):
    # https://de.wikipedia.org/wiki/Dockland
    m.lon, m.lat = 9.93427778, 53.54327778
    m.osm = ["w19742852"]
    s = _Site(m, 0, 7.63, 1.27)
    steel, light, trim = "#acb9bf", "#cbd4d6", "#6f858e"
    # Six office decks cantilever west over the Elbe. The two sloping
    # elevations use the same end points as the inclined lifts and stairs.
    z, t = 3.7, 25
    a, b, u, v = -31.7, 59.7, -76.4, 12.7
    s.box(14, 0, 0.57, 95.3, 18.2, 1.14, "#5e6566")
    for x in range(-27, 60, 13):
        for y in [-7, 7]:
            s.box(x, y, 2, 4, 4, 3.98, "#a8a495")
    for sign in (-1, 1):
        f = s.at(0, sign * 9.67)
        f.face([(a, 0, z), (b, 0, z), (v, 0, t), (u, 0, t)], "#294254")
        for j in range(6):
            low = j / 6
            high = (j + 1) / 6
            x0, x1 = _lerp((a, b), (u, v), low)
            x2, x3 = _lerp((a, b), (u, v), high)
            h = z + (t - z) * low
            depth = sign * 0.12
            f.face(
                [
                    (x0, depth, h),
                    (x1, depth, h),
                    (x1 - 1, depth, h + 0.48),
                    (x0 - 1, depth, h + 0.48),
                ],
                trim,
            )
            for k in range(-38, 30):
                # Clip the glazing to the diagonal front and back edges.
                x = k * 2.0
                if x < x2 or x + 2 > x1:
                    continue
                z0 = max(h + 0.48, z + (a - x) / (a - u) * (t - z))
                z1 = min(h + (t - z) / 6 - 0.21, z + (b - x - 2) / (b - v) * (t - z))
                if z1 - z0 < 0.12:
                    continue
                f.panel(
                    x + 1,
                    z0,
                    1.88,
                    z1 - z0,
                    _glass(k, j),
                    -0.14 * sign,
                    (k * 11 + j * 7 + k * j * 17 + k * k * 7) % 29 < 4,
                )
        for k in range(-38, 30):
            x = k * 2.0
            z0 = max(z, z + (a - x) / (a - u) * (t - z))
            z1 = min(t, z + (b - x) / (b - v) * (t - z))
            if z1 > z0:
                f.box(x, sign * 0.25, (z0 + z1) / 2, 0.12, 0.28, z1 - z0, steel)
        # Slender, recessed-looking diagonal trusses visible through glass.
        for x0, x1, z0, z1 in [
            (-20, 11, 7.3, 24),
            (-47, -21, 14.4, 24),
            (12, 39, 4.5, 12.5),
            (-31, 11, 24, 7.3),
        ]:
            depth = sign * 0.185
            f.face(
                [
                    (x0, depth, z0 - 0.23),
                    (x1, depth, z1 - 0.23),
                    (x1, depth, z1 + 0.23),
                    (x0, depth, z0 + 0.23),
                ],
                "#324551",
            )
        g = s.at(0, sign * 10.54)
        g.face(
            [(a, 0, z - 0.2), (b + 0.8, 0, z - 0.2), (b - 2, 0, z + 1.1), (a + 1, 0, z + 1.1)],
            steel,
        )
        g.face(
            [(u - 1.66, 0, t + 0.48), (v, 0, t + 0.48), (v, 0, t - 0.86), (u, 0, t - 0.86)], light
        )
        for start, end in [(a, u), (b, v)]:
            g.face(
                [
                    (start - 1.44, 0, z - 0.2),
                    (start + 1.44, 0, z - 0.2),
                    (end + 1.5, 0, t + 0.42),
                    (end - 1.5, 0, t + 0.42),
                ],
                light,
            )
            for over in [-1.45, 1.44]:
                g.face(
                    [
                        (start + over, 0, z),
                        (start + over, -sign * 1.14, z),
                        (end + over, -sign * 1.14, t),
                        (end + over, 0, t),
                    ],
                    steel,
                )
    s.box((a + b) / 2, 0, z, b - a, 21.1, 0.68, steel)
    s.box((u + v) / 2, 0, t, v - u, 21.1, 0.68, steel)
    s.face([(a, -9.7, z), (a, 9.7, z), (u, 9.7, t), (u, -9.7, t)], "#344757")
    for k in range(-4, 5):
        y = k * 2
        s.face(
            [
                (a, y - 0.12, z - 0.12),
                (a, y + 0.12, z - 0.12),
                (u, y + 0.12, t - 0.12),
                (u, y - 0.12, t - 0.12),
            ],
            trim,
        )
    for i in range(1, 12):
        x = a + (u - a) * i / 12
        s.box(x, 0, z + (t - z) * i / 12 - 0.16, 0.19, 19.26, 0.27, trim)
    # Inclined paired stairs with illuminated risers and a central lift.
    for sign in (-1, 1):
        m.detail = True
        for i in range(136):
            x = 63 - (i + 0.5) * (63 - v) / 136
            h = (i + 0.5) * 25.42 / 136 + 0.02
            s.box(x, sign * 6.92, h, 0.39, 3.82, 0.21, "#939c9e")
            m.glow = True
            s.box(x + 0.19, sign * 6.92, h + 0.09, 0.075, 3.59, 0.09, TRIM)
            m.glow = False
        m.detail = False
        for y in [4.85, 9]:
            y *= sign
            s.face([(63, y, 0), (63, y, 0.94), (v, y, 26.36), (v, y, 25.39)], trim)
            s.face(
                [(63, y, 0.94), (63, y + 0.18, 0.94), (v, y + 0.18, 26.36), (v, y, 26.36)], steel
            )
        s.face(
            [
                (63, sign * 4.92, 0),
                (63, sign * 8.95, 0),
                (v, sign * 8.95, 25.36),
                (v, sign * 4.92, 25.36),
            ],
            "#828a8d",
        )
    s.face([(62, -9.7, 0.32), (62, 9.7, 0.32), (v, 9.7, 25.24), (v, -9.7, 25.24)], "#344757")
    for j in range(-2, 3):
        y = j * 1.72
        s.face(
            [(62.1, y - 0.72, 0.52), (62.1, y + 0.72, 0.52), (v, y + 0.72, 26), (v, y - 0.72, 26)],
            "#557183",
        )
    s.box(-13, 0, 26.84, 37.18, 13.4, 3.1, GLASS)
    s.box(-13, 0, 28.46, 37.92, 13.9, 0.45, steel)
    for sign in (-1, 1):
        s.box(-13, sign * 6.83, 25.75, 37.9, 0.31, 0.89, steel)
        s.box(-32, sign * 10.34, 25.9, 88.62, 0.21, 1.18, steel)
        for x in range(-31, 6, 2):
            s.box(x, sign * 6.8, 26.97, 0.1, 0.24, 2.5, trim)
    s.box(-54, 0, 25.48, 43.32, 19, 0.25, "#8a8e8d")
    s.box(-75.63, 0, 26, 0.17, 20.72, 1.3, steel)
    for x in (-5, -9, -18):
        s.box(x, 0, 29.3, 2.96, 4.41, 1.28, "#adb5b4")


def _office_wall(f, w, z, top, floors, court, arcade=False):
    # Fritz Höger's alternating stepped brick piers and white joinery.
    pitch = (top - z) / floors
    bays = max(1, round(w / (2.59 if court else 2.21)))
    bay = w / bays
    if w < 1.6:
        return
    if arcade:
        for i in range(max(1, bays // 2)):
            span = w / max(1, bays // 2)
            x = span * (i + 0.5)
            f.arch(x, 0.06, span * 0.77, 5.87, "#412f29", 0.11)
            f.arch(x, 0.16, span * 0.62, 5.46, "#344554", 0.16)
            f.panel(x, 3.54, span * 0.6, 0.19, TRIM, 0.21)
            f.panel(x, 0.2, 0.11, 4.96, "#bea47a", 0.23)
            f.panel(x, 1, span * 0.56, 2, "#5d786e", 0.19, i % 3 == 1)
    for i in range(bays):
        x = (i + 0.5) * bay
        if not court and floors > 1 and i:
            # Folds on the pier face catch oblique light.
            p = x - bay / 2
            f.face(
                [(p - 0.29, 0, z), (p, -0.32, z), (p, -0.32, top), (p - 0.29, 0, top)], "#563327"
            )
            f.face(
                [(p, -0.32, z), (p + 0.29, 0, z), (p + 0.29, 0, top), (p, -0.32, top)], "#82523e"
            )
        for floor in range(floors):
            h = z + (floor + 0.18) * pitch
            f.panel(x, h, bay * 0.55, pitch * 0.68, "#d7cbb4", 0.083)
            f.panel(
                x,
                h + 0.16,
                bay * 0.415,
                pitch * 0.56,
                _glass(i, floor),
                0.14,
                (i * 37 + floor * 29 + i * floor * 3 + round(w * 5)) % 17 < 2,
            )
            if not court and floors > 1:
                if floor == floors - 1:
                    # Rounded heads directly below the first terrace.
                    for width, dep, c in ((0.275, 0.09, "#d7cbb4"), (0.207, 0.15, GLASS)):
                        radius = bay * width
                        f.face(
                            [
                                (
                                    x + radius * cos(k * pi / 6),
                                    -dep,
                                    h + 2.01 + radius * sin(k * pi / 6),
                                )
                                for k in range(7)
                            ],
                            c,
                        )
                f.m.detail = True
                f.panel(x, h + pitch * 0.45, bay * 0.46, 0.105, TRIM, 0.19)
                if i % 2 == 1:
                    f.panel(x, h, 0.085, pitch * 0.63, TRIM, 0.21)
                f.m.detail = False
    cap = "#b4af9d" if not court else "#867c71"
    f.box(w / 2, -0.12, top, w + 0.08, 0.73, 0.34, cap)
    if not court and top < 35.18:
        f.box(w / 2, -0.32, top + 0.87, w + 0.08, 0.09, 0.13, "#c9d2c8")
        f.m.detail = True
        for i in range(bays):
            x = i * bay
            f.panel(x, top, 0.09, 0.89, "#a4b0aa", 0.33)
        f.m.detail = False


def _block(m, outer, holes, z, t, brick, levels, arcade=False):
    m.extrude(outer, z, t, brick, "#666363", holes)
    s = _Site(m)
    for i, loop in enumerate([outer, *holes]):
        for a, b in zip(loop, loop[1:] + loop[:1]):
            dx, dy, d = _unit(a, b)
            f = s.at(*a, degrees(atan2(dy, dx)))
            skip = arcade and (
                (-3.4 <= a[0] <= 14.1 and -3.4 <= b[0] <= 14.1) or max(a[0], b[0]) > 99
            )
            _office_wall(f, d, z, t, levels, i > 0, arcade and not skip and i == 0)


def build_chilehaus(m):
    # https://www.hamburg.de/politik-und-verwaltung/behoerden/behoerde-fuer-kultur-und-medien/themen/unesco-welterbe/unesco-welterbe-chilehaus-105708
    # https://de.wikipedia.org/wiki/Chilehaus
    m.lon, m.lat = 10.00166666, 53.54805556
    m.osm = [
        "w59528562",
        "w59528550",
        "w59528554",
        "w363270176",
        "w59528553",
        "w59528564",
        "w59528557",
        "w59528556",
        "w407388546",
        "w59528561",
        "w59528558",
        "w799483289",
        "w429433351",
        "w429451222",
        "w799483288",
        "w799483287",
        "w799483290",
        "w799483291",
        "w799483292",
        "w799483293",
    ]
    brick = "#774a39"
    s = _Site(m)
    # The offices bridge the Fischertwiete twice. Both cuts go through
    # the plinth to the open central court. Western courts are open.
    west = [
        (-3.3, 40),
        (-16.5, 39.6),
        (-42.6, 38.1),
        (-49.5, 38.1),
        (-51.2, 34),
        (-56.9, 36.3),
        (-49.9, 53.7),
        (-32, 55.2),
        (-4, 56.4),
        (-4, 54.4),
    ]
    south = [
        (-1.9, -1.9),
        (-21, -2.6),
        (-24.1, -8),
        (-49.1, 5.6),
        (-44.3, 19.9),
        (-33.2, 14.2),
        (-16.6, 14.7),
        (-2.44, 15.07),
    ]
    east = [
        (13.68, 15.53),
        (27, 15.91),
        (33.36, 16.6),
        (44.41, 21.77),
        (53.98, 25.72),
        (61.4, 28.17),
        (71.48, 29.86),
        (47.2, 41.4),
        (27.5, 40.9),
        (12.81, 40.48),
    ]
    tip = [
        (14.03, -1.49),
        (24.44, -0.98),
        (27.4, -0.59),
        (33.72, 1.46),
        (40.14, 4.41),
        (49.84, 9.13),
        (59.23, 12.94),
        (68.25, 15.59),
        (78.3, 18.11),
        (91.34, 21.01),
        (90.73, 23.74),
        (100.09, 25.92),
        (91.61, 30.49),
        (93.06, 32.99),
        (46.9, 57.5),
        (43.6, 57.4),
        (43.5, 60.1),
        (29.2, 59.8),
        (29.3, 55.2),
    ]
    base = "#996747"
    m.extrude(south[:-1] + west[1:] + [(-2.44, 15.07)], 0, 7.2, base)
    m.extrude(
        tip[:11] + tip[12:] + [(12.6, 54.76), (13.68, 15.53)],
        0,
        7.2,
        base,
        holes=[east[1:-1][::-1]],
    )
    # The cantilever over the low east entrance carries a bronze Andean
    # condor. Use the spread of its wings to sharpen the projecting prow.
    s.face([(*tip[i], 7.2) for i in (10, 11, 12)], "#673f31")
    nose = s.at(100.09, 25.92, 82.48)
    nose.box(0, 6.89, 3.55, 1.2, 1.32, 7.1, "#a78163")
    nose.box(0, 6.89, 6.59, 1.93, 2.08, 0.94, "#c7a687")
    nose.box(0, 0.27, 7.11, 1.19, 1.51, 0.49, COPPER)
    m.detail = True
    bronze = "#4e5856"
    nose.round(7.31, 8.59, 0.18, 0.39, bronze, 8, y=-0.21)
    nose.round(8.57, 9.14, 0.36, 0.15, bronze, 8, y=-0.22)
    nose.round(8.99, 9.32, 0.19, 0.12, bronze, 8, y=-0.43)
    for sign in (-1, 1):
        nose.face(
            [
                (0, -0.32, 8.23),
                (0.93 * sign, -0.46, 8.01),
                (1.15 * sign, -0.32, 9.18),
                (0, -0.19, 8.8),
            ],
            bronze,
        )
        for j in range(4):
            x = (0.48 + j * 0.174) * sign
            nose.face(
                [
                    (x, -0.44, 8.55),
                    (x + 0.19 * sign, -0.44, 8.55),
                    (x + 0.085 * sign, -0.56, 7.49 + 0.12 * j),
                ],
                "#303734",
            )
    m.detail = False
    # Pier arch and architraves, visible under the pair of office bridges.
    for x, y, a in [(6.0, 0.99, 1.7), (4.5, 54.68, 181.6)]:
        f = s.at(x, y, a)
        f.box(0, 0, 6.52, 16.46, 0.65, 1.41, "#673c32")
        f.box(0, 0, 5.85, 16.32, 0.93, 0.32, STONE)
        for sign in (-1, 1):
            f.box(6.7 * sign, 0, 2.95, 1.45, 1.44, 5.9, "#69473d")
            f.box(6.7 * sign, 0, 5.4, 1.86, 1.94, 0.76, "#b58663")
            f.box(6.7 * sign, 0, 0.54, 1.85, 1.93, 1.08, "#b68f71")

    # Winding south facade and the blade at the eastern apex.
    def plans(d):
        out = [
            (-49.1 + d * 0.52, 5.6 + d * 0.91),
            (-24.1 - d * 0.52, -8 + d * 1.52),
            (-21 - d, -2.6 + d),
            (-1.9 - d, -1.9 + d),
            (-1.95 - d, 0.77 + d),
            (13.91 + d, 1.23 + d),
            (14.03 + d, -1.49 + d),
            (24.44, -0.98 + d),
            (27.4, -0.59 + d),
            (33.72, 1.46 + d),
            (40.14, 4.41 + d),
            (49.84, 9.13 + d),
            (59.23, 12.94 + d),
            (68.25, 15.59 + d * 0.86),
            (78.3, 18.11 + d * 0.88),
            (91.34 - d * 0.85, 21.01 + d * 0.7),
            (90.73 - d * 0.85, 23.74 + d * 0.3),
            (100.09 + d * 0.11, 25.92 - d * 0.02),
            (91.61 - d, 30.49 - d * 0.48),
            (93.06 - d, 32.99 - d * 0.61),
            (46.9, 57.5 - d * 1.11),
            (43.6 - d * 0.27, 57.4 - d),
            (43.5 - d * 0.27, 60.1 - d * 0.25),
            (29.2 + d * 0.27, 59.8 - d * 0.25),
            (29.3 + d * 0.27, 55.2 - d),
            (-4 - d, 54.4 - d),
            (-4 - d, 56.4 - d),
            (-32, 55.2 - d),
            (-49.9 + d, 53.7 - d),
            (-56.9 + d, 36.3 + d),
            (-51.2, 34 + d),
            (-49.5, 38.1 + d),
            (-42.6, 38.1 + d),
            (-16.5 + d, 39.6 + d),
            (-16.6 + d, 14.7 - d),
            (-33.2, 14.2 - d),
            (-44.3, 19.9 - d),
        ]
        central = [
            (-2.44 - d, 15.07 - d),
            (-3.3 - d, 40 + d),
            (12.81 + d, 40.48 + d),
            (13.68 + d, 15.53 - d),
        ]
        courtyard = [
            (27 - d, 15.91 - d),
            (27.5 - d, 40.9 + d),
            (47.2, 41.4 + d),
            (71.48 + 1.57 * d, 29.86 - d * 0.25),
            (61.4, 28.17 - d),
            (53.98, 25.72 - d),
            (44.41, 21.77 - d),
            (33.36, 16.6 - d),
        ]
        return out, [central, courtyard]

    _block(m, *plans(0), 7.2, 27.7, brick, 6, True)
    for i in range(3):
        z = 27.7 + 3.46 * i
        out, holes = plans((i + 1) * 1.24)
        _block(m, out, holes, z, z + 3.46, "#704233", 1)
        s.face([(*out[j], z) for j in (16, 17, 18)], "#704233")
    # Circular stairwells with penthouse roofs and street-side flagpole.
    for x, y, sign in [(-16.86, 27.22, -1), (27.67, 28.12, 1)]:
        s.round(0, 32.6, 5.14, 5.14, brick, 20, x=x, y=y)
        s.round(32.4, 32.9, 5.35, 5.35, STONE, 20, x=x, y=y)
        for j in range(7):
            f = s.at(x, y, sign * (29 + j * 20)).at(0, -5.17)
            for k in range(8):
                f.panel(0, 4 + 3.55 * k, 1.36, 2.39, TRIM)
                f.panel(0, 4.16 + 3.55 * k, 1.11, 2.05, GLASS, 0.14, (k + j) % 5 == 0)
    top = s.at(5.9, 7.24, 1.8)
    top.box(0, 0, 38.55, 32.5, 4.3, 1.03, "#635852")
    top.box(0, 0, 39.12, 32.8, 4.46, 0.13, "#4d5150")
    top.round(39.19, 42, 0.083, 0.061, STONE, 8, x=5.1)
    top.panel(5.99, 40.65, 1.78, 1.22, "#ac312d", 0)
    for x, y in [(-13, 50), (-38, 47), (21, 26), (-10, 26), (43, 49), (67, 38)]:
        s.box(x, y, 38.41, 2.2, 1.81, 0.68, "#a19387")
        s.box(x, y, 38.78, 2.12, 1.7, 0.08, "#665d56")


MODELS = {
    "petri": build_petri,
    "jacobi": build_jacobi,
    "katharinen": build_katharinen,
    "mariendom": build_mariendom,
    "planetarium": build_planetarium,
    "elbtunnel": build_elbtunnel,
    "wasserschloss": build_wasserschloss,
    "dockland": build_dockland,
    "tanzende": build_tanzende,
    "chilehaus": build_chilehaus,
}

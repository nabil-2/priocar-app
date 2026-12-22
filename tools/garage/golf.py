"""Three-door Golf VI R, Rising Blue. Distances in metres from the front bumper."""

from touring import TouringBody
from sports_body import Coupe
from mesh import *
from cabin import interior, deck


coat = body_paint("1871c4", 103, 53)
piano = paint("0a1019", 158, 44)
smoke = paint("1c2838", 114, 39)
burgundy = paint("570d1c", 108, 48)
lens = paint("9f1024", 93, 30)
reflector = paint("cc1826", 65, 53)
bright = paint("dfeaf5", 184, 37)


class Golf(TouringBody):
    def __init__(self):
        # Width at the shoulder, centre height and flank height. The rear
        # axle sits 2578 mm aft of the front. The sills sit below the rims.
        super().__init__(
            "golf6r",
            [
                (0, 0.782, 0.716, 0.699),
                (0.085, 0.817, 0.745, 0.716),
                (0.205, 0.849, 0.783, 0.747),
                (0.45, 0.864, 0.842, 0.787),
                (0.865, 0.865, 0.896, 0.842),
                (1.21, 0.862, 0.942, 0.877),
                (1.54, 0.861, 0.935, 0.898),
                (2.12, 0.865, 0.956, 0.916),
                (2.76, 0.870, 0.974, 0.940),
                (3.17, 0.875, 0.998, 0.960),
                (3.443, 0.869, 1.014, 0.968),
                (3.82, 0.863, 1.025, 0.971),
                (4.031, 0.842, 1.026, 0.964),
                (4.143, 0.827, 1.001, 0.946),
                (4.212, 0.797, 0.975, 0.927),
            ],
            (0.865, 0.326, 0.235, 0.2413),
            (3.443, 0.326, 0.235, 0.2413),
            0.187,
            coat,
            black,
        )
        self.bow = 0.179
        self.gap = 0.033

    def depth(self, z, u):
        # Substantial corner radii and a flatter centre for the number plates.
        return z + (0.056 * u**2 + 0.123 * u**6) * (
            smooth(z, 0.50, 0) - smooth(z, 3.78, self.length)
        )

    def side(self, s, z, y, dx=0):
        t = span(y, self.sill, self.h(z))
        arch = max(smooth(abs(z - a), 0.74, 0.36) for a, *_ in self.axles)
        # One crease through the handles and another above the rocker.
        d = self.h(z) - y
        pinch = smooth(d, 0.17, 0.056) * smooth(d, 0, 0.056)
        sill = 0.018 * smooth(t, 0.35, 0.1) * smooth(t, 0, 0.12)
        roll = sin(t * pi) * (0.018 + 0.011 * arch) - 0.012 * (1 - arch) * sin(t * pi) ** 2
        x = self.w(z) + roll - 0.042 * (1 - t) ** 3 + 0.013 * pinch + sill - 0.022 * t**4
        return s * (x + dx), y, self.depth(z, 1)

    def canopy(self):
        # The two axles are the datum for the three-door side elevation.
        # The roof crests just aft of the front seats, then falls to the hatch.
        crown, half = profiles(
            [
                (1.175, 0.918, 0.800),
                (1.275, 0.989, 0.785),
                (1.54, 1.163, 0.743),
                (1.79, 1.296, 0.704),
                (2.008, 1.376, 0.681),
                (2.233, 1.421, 0.665),
                (2.557, 1.454, 0.661),
                (2.837, 1.460, 0.662),
                (3.17, 1.451, 0.664),
                (3.465, 1.432, 0.668),
                (3.629, 1.416, 0.673),
                (3.714, 1.382, 0.686),
                (3.846, 1.255, 0.718),
                (3.992, 1.085, 0.759),
                (4.102, 0.995, 0.782),
            ]
        )

        def skin(z, u):
            roll = 0.051 * (0.61 * u**2 + 0.39 * u**8)
            offset = 0.099 * smooth(z, 3.54, 4.10) - 0.081 * smooth(z, 2.24, 1.22)
            return half(z) * u, crown(z) - roll, z + offset * (1 - u * u)

        widths = [0, 0.1, 0.21, 0.34, 0.50, 0.66, 0.77, 0.83, 0.88, 0.913, 0.936, 0.974, 1]
        us = [-t for t in widths[:0:-1]] + widths
        for a, b, pane in [(1.175, 2.055, smoke), (2.055, 3.668, None), (3.668, 4.102, tint)]:

            def material(j, i):
                edge = min(i, len(us) - i - 2)
                if pane is None or edge < 2 or j in (0, 23):
                    return coat
                if edge == 2 or j in (1, 22):
                    return piano
                return glazing(pane)

            surface(lambda u, z: skin(z, u), us, series(a, b, 24), material, Y)

        for z, d in [(1.175, -1), (4.102, 1)]:
            rim = [skin(z, u) for u in us]
            grid([rim, [add(p, (0, -0.091, 0)) for p in rim]], coat, mul(Z, d))

        # Carry the glass almost to the drip rails. The bottom of the small
        # triangular quarter window turns up into the characteristic C pillar.
        contours = [
            (1.316, 0.912, 0.913),
            (1.341, 0.913, 0.990),
            (1.412, 0.918, 1.064),
            (1.560, 0.926, 1.152),
            (1.829, 0.942, 1.273),
            (2.073, 0.956, 1.342),
            (2.302, 0.967, 1.372),
            (2.575, 0.981, 1.391),
            (2.853, 0.998, 1.393),
            (3.098, 1.014, 1.380),
            (3.233, 1.028, 1.364),
            (3.293, 1.039, 1.344),
            (3.324, 1.048, 1.314),
            (3.36, 1.066, 1.246),
            (3.393, 1.103, 1.160),
            (3.397, 1.127, 1.129),
        ]
        bottom, upper = profiles(contours)
        interior(1.175, 2.055, 2.32, 0.929, 1.409, 3.147, style="compact")
        deck(self, 1.171, 1.51)
        deck(self, 3.196, 4.063)
        for s in sides:

            def panel(z, t):
                base = self.top(0.935 * s, z, -0.013)
                top = skin(z, s)
                return add(blend(base, top, t), (s * 0.022 * sin(pi * t), 0, 0))

            def point(z, y, dx=0):
                p, q = panel(z, 0), panel(z, 1)
                return add(panel(z, span(y, p[1], max(p[1] + 0.0001, q[1]))), (s * dx, 0, 0))

            def window(z, t, dx=0):
                return point(z, lerp(bottom(z), upper(z), t), dx)

            rim = sorted(set(series(1.316, 3.397, 74) + [pt[0] for pt in contours]))
            for a, b in [(1.175, rim[0]), (rim[-1], 4.102)]:
                surface(panel, series(a, b, 22), series(0, 1, 8), coat, mul(X, s))
            for t in [0, 1]:
                surface(
                    lambda z, f: blend(panel(z, t), window(z, t), f), rim, [0, 1], coat, mul(X, s)
                )
            gasket = [window(z, 0) for z in rim] + [window(z, 1) for z in rim[::-1]]
            tube(gasket, 0.011, black, 6, True)
            tube([window(z, 0, 0.008) for z in rim], 0.004, carbon)
            # Fore and aft limits are sampled at the same Zs as the steel to
            # avoid light leaking through the rounded corners at high zoom.
            for i, (start, end) in enumerate([(1.316, 2.519), (2.519, 2.657), (2.657, 3.397)]):

                def pane(z, t):
                    lean = 0.061 * t * smooth(z, 1.5, 2.47) * smooth(z, 3.18, 2.66)
                    return window(z + lean, t, 0.003 if i == 1 else 0)

                zs = [start] + [z for z in rim if start < z < end] + [end]
                mat = [glazing(paint("283c50", 123, 35)), piano, glazing(tint)][i]
                surface(pane, zs, series(0, 1, 10), mat, mul(X, s))
            for z, r in [(2.519, 0.006), (2.578, 0.0035), (2.657, 0.006)]:
                tube([window(z + 0.061 * t, t, 0.006) for t in series(0, 1, 12)], r, seal)
            tube(
                [add(skin(z, 0.967 * s), (0, 0.002, 0)) for z in series(2.05, 3.665, 26)],
                0.006,
                shadow(coat, 0.47),
            )
            for z in [2.632]:
                tube([blend(window(z, 1), skin(z, s), t) for t in series(0, 1, 6)], 0.0035, seal)

            cap(
                [
                    window(z, t, 0.007)
                    for z, t in [(1.319, 0), (1.367, 0.87), (1.475, 0.93), (1.564, 0)]
                ],
                mul(X, s),
                seal,
            )
            tube(
                [point(z, y, 0.004) for z, y in [(1.301, 0.876), (1.31, 0.943), (1.338, 0.978)]],
                0.0036,
                seal,
            )

        # A low-profile aerial swept back on its rubber plinth.
        oval((0, 1.437, 3.346), (0.045, 0.012, 0.077), piano, 16, 6)
        slab(
            [
                (0.012, y, z)
                for z, y in [
                    (3.30, 1.435),
                    (3.303, 1.45),
                    (3.394, 1.492),
                    (3.412, 1.488),
                    (3.398, 1.451),
                    (3.369, 1.431),
                ]
            ],
            (0.024, 0, 0),
            carbon,
            piano,
        )
        for i in [0, 1]:
            tube(
                [
                    add(skin(1.295 + 0.003 * j, -0.77 + i * 0.795 + 0.052 * j), (0, 0.009, -0.005))
                    for j in range(14)
                ],
                0.009,
                black,
            )

        # A tapered roof extension with painted end plates and a shadowed return.
        def lip(u, t):
            return (
                0.668 * u,
                1.425 - 0.047 * u * u + 0.008 * sin(pi * t) - 0.024 * t,
                3.569 + (0.324 - 0.035 * u * u) * t,
            )

        def underside(u, t):
            return add(lip(u, t), (0, -lerp(0.098, 0.023, t) - 0.013 * u * u, 0))

        us = series(-1, 1, 30)
        surface(lip, us, series(0, 1, 8), coat, Y)
        surface(underside, us, series(0, 1, 8), piano, (0, -1, 0))
        for s in sides:
            surface(
                lambda t, f: blend(lip(s, t), underside(s, t), f),
                series(0, 1, 8),
                [0, 1],
                coat,
                mul(X, s),
            )
        surface(lambda u, f: blend(lip(u, 1), underside(u, 1), f), us, [0, 1], coat, Z)
        tube([add(lip(u, 1), (0, -0.014, 0.004)) for u in series(-0.38, 0.38, 12)], 0.0085, stop)
        oval(add(skin(4.017, 0), (0, 0.007, 0.016)), (0.039, 0.025, 0.032), black)
        tube(
            [add(skin(4.012 - 0.045 * t, t * 0.70), (0, 0.012, 0.021)) for t in series(0, 1, 18)],
            0.011,
            seal,
        )
        tube([add(skin(3.569, u), (0, 0.003, 0)) for u in series(-1, 1, 22)], 0.0035, piano)

    def deck(self, s, points, mat, r):
        # Subdivide along both the bonnet crown and the turned-down nose.
        pts = [
            self.top(s * lerp(u, v, t), lerp(z, w, t), 0.005)
            for (u, z), (v, w) in zip(points, points[1:])
            for t in series(0, 1, 1 + int(abs(w - z) / 0.027))[:-1]
        ]
        u, z = points[-1]
        tube(pts + [self.top(s * u, z, 0.005)], r, mat, 5)

    def flanks(self, s):
        self.seam(
            s,
            [
                (1.295, 0.898),
                (1.291, 0.78),
                (1.322, 0.489),
                (1.373, 0.285),
                (1.423, 0.241),
                (2.506, 0.241),
                (2.559, 0.258),
                (2.589, 0.329),
                (2.595, 0.647),
                (2.565, 0.943),
            ],
        )
        self.seam(s, [(0.06, 0.5), (0.168, 0.532), (0.376, 0.543), (0.517, 0.579)])
        self.seam(s, [(3.761, 0.558), (3.87, 0.638), (4.146, 0.649)])
        self.deck(
            s,
            [
                (0.59, 0.015),
                (0.672, 0.255),
                (0.727, 0.506),
                (0.789, 0.827),
                (0.85, 1.171),
                (0.88, 1.28),
            ],
            seal,
            0.0038,
        )
        self.deck(s, [(0.894, 1.292), (0.996, 1.299)], seal, 0.0038)
        self.deck(s, [(0.93, 2.58), (0.998, 2.566)], seal, 0.004)
        # Moulded lower returns on both bumpers and front/rear sill caps.
        for first, last in [(0, 0.502), (3.807, self.length)]:
            surface(
                lambda z, t: self.side(s, z, lerp(0.153, 0.222, t), 0.01 * sin(pi * t)),
                series(first, last, 16),
                series(0, 1, 5),
                coat,
                mul(X, s),
            )
            tube([self.side(s, z, 0.154, 0.005) for z in series(first, last, 16)], 0.006, carbon)
        for z, d in [(1.228, -1), (3.079, 1)]:
            surface(
                lambda h, t: self.side(
                    s, z, lerp(0.151, 0.25, h), lerp(-0.135, 0.006 + 0.031 * sin(pi * h), t)
                ),
                series(0, 1, 7),
                [0, 1],
                piano,
                mul(Z, d),
            )
        # Side skirt kicks up at the rear wheel.
        surface(
            lambda z, t: self.side(
                s, z, 0.151 + 0.10 * t, 0.005 + 0.026 * sin(pi * t) ** 2 + 0.009 * sin(2 * pi * t)
            ),
            series(1.228, 3.079, 26),
            series(0, 1, 6),
            coat,
            mul(X, s),
        )
        tube([self.side(s, z, 0.173, 0.035) for z in series(1.241, 3.072, 26)], 0.008, piano)
        p = self.side(s, 2.414, 0.815, 0.002)
        oval(p, (0.019, 0.039, 0.089), shadow(coat, 0.56))
        tube(
            [
                add(p, (s * dx, 0.008, dz))
                for dz, dx in [
                    (-0.108, 0.004),
                    (-0.081, 0.031),
                    (0.043, 0.033),
                    (0.077, 0.021),
                    (0.096, 0.003),
                ]
            ],
            0.021,
            coat,
            8,
        )
        if s == 1:
            edge = [
                (3.643 + 0.079 * cos(a), 0.881 + 0.079 * sin(a)) for a in series(0, tau, 36)[:-1]
            ]
            tube([self.side(s, z, y, 0.004) for z, y in edge], 0.0035, seal, 5, True)
        # Gloss black caps with clear indicator strips and inset mirror glass.
        tube(
            [(s * 0.802, 0.969, 1.41), (s * 0.876, 0.967, 1.428), (s * 0.913, 0.985, 1.434)],
            0.026,
            piano,
            9,
        )
        # Broad leading cap tapers into a canted, flat inset mirror.
        rings = []
        for dz, scale, dy in [
            (-0.089, 0.075, -0.01),
            (-0.082, 0.42, -0.004),
            (-0.059, 0.82, 0.001),
            (-0.024, 0.971, 0.004),
            (0.012, 1, 0.004),
            (0.045, 0.973, 0.002),
            (0.058, 0.928, 0),
            (0.059, 0.829, 0),
            (0.05, 0.81, 0),
        ]:
            rings.append(
                [
                    (s * (0.925 + u), 1.01 + h + dy - 0.065 * u, 1.439 + dz - 0.128 * u)
                    for u, h in rounded(0, 0, 0.209 * scale, 0.13 * scale, 0.056 * scale, 5)
                ]
            )
        grid(
            rings,
            lambda j, i: piano if j < 6 else seal,
            lambda p: sub(p, (0.925 * s, 1.01, 1.439)),
            True,
        )
        cap(rings[0], (0, 0, -1), piano)
        cap(rings[-1], (s * 0.128, 0, 1), clear)
        tube(
            [
                (
                    s * (0.92 + 0.104 * sin(a)),
                    1.003 - 0.009 * cos(a),
                    1.439 - 0.089 * cos(a) - 0.014 * sin(a),
                )
                for a in series(-0.32, 1.6, 13)
            ],
            0.007,
            clear,
        )
        for t in [0.0, 0.2, 0.4, 0.6, 0.8]:
            oval(
                (
                    s * (0.952 + 0.068 * t),
                    0.999,
                    1.435 - 0.009 * t - 0.089 * sqrt(max(0.02, 1 - (0.31 + 0.65 * t) ** 2)),
                ),
                (0.007, 0.005, 0.006),
                amber,
                6,
                4,
            )

    port = Coupe.port

    def badge(self, d, y):
        # The chrome letters are flat-faced castings with a shallow chamfer.
        # The hatch handle sits nearer to the paint than the grille medallion.
        scale = 1 if d < 0 else 0.87
        origin = self.end(d, 0, y, 0.039 if d < 0 else 0.012)
        lathe(
            origin,
            mul(Z, d),
            [
                (h * scale, r * scale)
                for h, r in [
                    (-0.012, 0.077),
                    (0.009, 0.079),
                    (0.015, 0.076),
                    (0.018, 0.074),
                    (0.018, 0.065),
                    (0.015, 0.062),
                    (0.011, 0.062),
                    (0.011, 0),
                ]
            ],
            [black, piano, steel, bright, chrome, steel, intake],
            40,
        )
        # Each pair is the inside and outside of one arm. The notch between
        # the two letters and the feet where the W meets the rim stay sharp.
        for s in sides:
            for a, b, c, e in [
                ((0.021, 0.062), (0.036, 0.054), (0, 0.023), (0, 0.004)),
                ((0.030, -0.038), (0.027, -0.062), (0, -0.005), (0, -0.027)),
                ((0.051, 0.032), (0.061, 0.019), (0.020, -0.061), (0.035, -0.054)),
            ]:

                def point(t, u, h):
                    x0, y0 = lerp(a[0], b[0], u), lerp(a[1], b[1], u)
                    x1, y1 = lerp(c[0], e[0], u), lerp(c[1], e[1], u)
                    return add(origin, mul((s * lerp(x0, x1, t), lerp(y0, y1, t), d * h), scale))

                grid(
                    [
                        [
                            point(t, u, h)
                            for u, h in [
                                (0, 0.011),
                                (0, 0.016),
                                (0.12, 0.019),
                                (0.88, 0.019),
                                (1, 0.016),
                                (1, 0.011),
                            ]
                        ]
                        for t in (0, 1)
                    ],
                    lambda j, i: [steel, chrome, bright, chrome, steel][i],
                    mul(Z, d),
                )

    def monogram(self, d, x, y):
        # Two-tone slanted R with a black inset and a polished sweeping leg.
        def glyph(dx, dy, depth, mat):
            def p(a, b):
                return self.end(d, x + d * (a + 0.28 * b + dx) * 0.001, y + (b + dy) * 0.001, depth)

            for coords in [
                [(-29, -16), (-18, -16), (-18, 10), (-29, 10)],
                [(-29, 7), (15, 7), (15, 16), (-29, 16)],
                [(1, -2), (14, -2), (14, 5), (1, 5)],
                [(1, -1), (15, -1), (28, -16), (13, -16)],
            ]:
                quad(*(p(*q) for q in coords), mat, mul(Z, d))
            surface(
                lambda a, r: p(13 + 1.38 * r * cos(a), 7 + r * sin(a)),
                series(-pi / 2, pi / 2, 8),
                [1.4, 9],
                mat,
                mul(Z, d),
            )

        glyph(-5, 3, 0.047, black)
        glyph(0, 0, 0.055, bright)
        # Show plate from the UK brochure. The letters sit on the same
        # raked plane as its frame instead of floating over the bumper.
        centre = self.end(d, 0, 0.444 if d < 0 else 0.42, 0.036)
        # Tessellate both plate and frame on the same curved grid. A single
        # fan across its full width would break through the face after rake.
        xs = [-0.262, -0.253, -0.16, 0, 0.16, 0.253, 0.262]
        ys = [-0.058] + series(-0.051, 0.051, 8) + [0.058]

        def plaque(u, v, h=0.013):
            return add(centre, (u, v, d * h))

        surface(
            plaque, xs, ys, lambda j, i: black if j in (0, 9) or i in (0, 5) else white, mul(Z, d)
        )
        edge = [(x, ys[0]) for x in xs] + [(xs[-1], y) for y in ys[1:]]
        edge += [(-x, -y) for x, y in edge[1:-1]]
        grid(
            [[plaque(x, y, h) for x, y in edge] for h in (0.013, -0.024)],
            black,
            lambda p: (p[0], p[1] - centre[1], 0),
            True,
        )
        for line in [
            [
                (-51, 16),
                (-59, 21),
                (-72, 21),
                (-82, 13),
                (-85, 0),
                (-82, -13),
                (-73, -21),
                (-59, -21),
                (-51, -17),
                (-51, -1),
                (-65, -1),
            ],
            [
                (-27, -22),
                (-35, -19),
                (-40, -10),
                (-39, 1),
                (-31, 8),
                (-22, 8),
                (-15, 1),
                (-14, -11),
                (-20, -20),
                (-27, -22),
            ],
            [(-4, -24), (-4, 24)],
            [(10, -24), (10, 15), (13, 20), (21, 20)],
            [(3, 6), (21, 6)],
        ]:
            tube(
                [add(centre, (d * a * 0.001, b * 0.001, 0.017 * d)) for a, b in line],
                0.0042,
                black,
                5,
            )
        x, y = d * 0.069, centre[1]
        glyph(0, 0, 0.068 if d < 0 else 0.073, piano)

    def lamps(self, s, d, outline, background):
        lo, hi = profiles(outline)
        face = (s * 0.45, 0.09, d)

        def at(x, y, h=0.016):
            # Follow the shoulder around the corners. The last part of the
            # lens turns nearly 90 degrees, so its relief shifts outboard.
            joint = 0.731
            if d > 0:
                h += (
                    0.044
                    * smooth(y, 0.795, 0.876)
                    * smooth(x, 0.64, 0.749)
                    * smooth(x, 0.91, 0.808)
                )
            q = self.end(d, s * min(x, joint), y, h)
            if x < joint:
                return q
            t = span(x, joint, 0.96)
            last = self.side(s, self.length - 0.359 if d > 0 else 0.413, y, h * 0.44)
            return (
                s * lerp(joint, abs(last[0]), 1 - (1 - t) ** 2.55),
                y,
                lerp(q[2], last[2], 0.54 * t + 0.46 * t * t) + d * 0.018 * sin(pi * t),
            )

        xs = sorted(set(series(outline[0][0], outline[-1][0], 19) + [q[0] for q in outline]))

        def cover(x, t):
            return at(x, lerp(lo(x), hi(x), t), 0.024)

        surface(cover, xs, series(0, 1, 6), background, face)
        border = [(x, lo(x)) for x in xs] + [(x, hi(x)) for x in reversed(xs)]
        edge = [at(x, y, 0.024) for x, y in border]
        grid([edge, [at(x, y, -0.021) for x, y in border]], black, face, True)
        tube(edge, 0.0065, black if d < 0 else burgundy, 5, True)

        def band(xs, low, high, mat, depth=0.032):
            surface(lambda x, t: at(x, lerp(low(x), high(x), t), depth), xs, [0, 0.5, 1], mat, face)

        def trace(xy, mat, r, h=0.038):
            tube([at(x, y, h) for x, y in xy], r, mat, 5)

        def pane(rows, mat, h=0.038):
            grid([[at(x, low, h), at(x, high, h)] for x, low, high in rows], mat, face)

        if d < 0:
            # Separate silver cradles below the high beam and the recessed
            # xenon lens. Dark housings are visible beneath both reflectors.
            band(xs, lambda x: lo(x) + 0.002, lambda x: lerp(lo(x), hi(x), 0.105), carbon)
            for rows in [
                [
                    (0.45, 0.566, 0.571),
                    (0.493, 0.555, 0.585),
                    (0.536, 0.562, 0.619),
                    (0.570, 0.572, 0.610),
                    (0.593, 0.594, 0.611),
                    (0.605, 0.617, 0.62),
                ],
                [
                    (0.596, 0.569, 0.574),
                    (0.637, 0.554, 0.611),
                    (0.68, 0.559, 0.623),
                    (0.726, 0.570, 0.636),
                    (0.755, 0.593, 0.653),
                    (0.773, 0.632, 0.644),
                ],
            ]:
                pane(rows, alloy)
                trace([(x, low) for x, low, _ in rows], bright, 0.0038, 0.042)
            trace(
                [(0.454, 0.568), (0.49, 0.589), (0.540, 0.613), (0.593, 0.633), (0.613, 0.652)],
                steel,
                0.004,
            )
            trace(
                [(0.619, 0.555), (0.702, 0.561), (0.776, 0.598), (0.827, 0.636), (0.885, 0.714)],
                steel,
                0.005,
            )
            # Circular stepped bezels and convex glass. Project each ring
            # onto the contoured lens so the projector never cuts the wing.
            for x, y, r, outer in [(0.539, 0.617, 0.044, False), (0.697, 0.645, 0.061, True)]:
                rings = [
                    (1.09, 0.033),
                    (1.04, 0.046),
                    (0.97, 0.052),
                    (0.89, 0.053),
                    (0.81, 0.057),
                    (0.74, 0.051),
                    (0.66, 0.043),
                    (0.58, 0.051),
                    (0.45, 0.059),
                    (0.25, 0.065),
                    (0, 0.068),
                ]
                mats = [
                    intake,
                    carbon,
                    bright if not outer else steel,
                    chrome,
                    black,
                    steel,
                    clear if not outer else smoke,
                    alloy if not outer else tint,
                    clear if not outer else smoke,
                    smoke,
                ]
                grid(
                    [
                        [
                            at(x + radius * r * cos(a), y + radius * r * sin(a), h)
                            for a in series(0, tau, 22)[:-1]
                        ]
                        for radius, h in rings
                    ],
                    lambda j, i: mats[j],
                    face,
                    True,
                )
                # Refractions at the upper and lower edges of the lens.
                for k, material in [(-1, steel), (1, led)]:
                    # Slightly bowed lens catchlights follow the optical axis.
                    pane(
                        [
                            (
                                x + u * r,
                                y + r * (k * 0.21 + 0.10 * (1 - u * u) - 0.058),
                                y + r * (k * 0.21 + 0.10 * (1 - u * u) + 0.058),
                            )
                            for u in [-0.42, -0.19, 0.13, 0.35]
                        ],
                        material,
                        0.068,
                    )
                if not outer:
                    oval(at(x, y, 0.070), (0.010, 0.012, 0.006), bright, 8, 4)
            # Four thin flute lines on the outboard lens returns.
            for x in [0.813, 0.827, 0.841, 0.855]:
                trace(
                    [(x, lo(x) + 0.018), (x + 0.008, 0.683), (x + 0.003, 0.719)],
                    smoke,
                    0.0017,
                    0.038,
                )
            # Angular upper eyelids leave the projectors partially hooded.
            pane(
                [
                    (0.483, 0.646, 0.649),
                    (0.516, 0.649, 0.662),
                    (0.553, 0.649, 0.667),
                    (0.583, 0.65, 0.66),
                ],
                clear,
                0.062,
            )
            pane(
                [
                    (0.639, 0.689, 0.69),
                    (0.665, 0.682, 0.698),
                    (0.703, 0.681, 0.707),
                    (0.735, 0.687, 0.708),
                    (0.753, 0.696, 0.705),
                ],
                alloy,
                0.063,
            )
            trace([(0.778, 0.71), (0.823, 0.726), (0.875, 0.732), (0.926, 0.739)], carbon, 0.008)
        else:
            # The VI R uses two dark red housings. Their prism strips bend
            # around the quarter panel while the liftgate cuts between them.
            low = lambda x: lerp(lo(x), hi(x), 0.06)
            high = lambda x: lerp(lo(x), hi(x), 0.176)
            band(xs, low, high, alloy, 0.033)
            trace([(x, low(x)) for x in xs], lens, 0.0035, 0.036)
            for x in series(0.424, 0.944, 39):
                trace([(x, low(x)), (x + 0.001, high(x))], bright, 0.00135, 0.038)
            band(xs, lambda x: lerp(lo(x), hi(x), 0.80), lambda x: hi(x) - 0.002, lens, 0.032)
            # Ribbed red reflex housing on the return to the wheel arch.
            pane(
                [
                    (0.847, 0.738, 0.822),
                    (0.864, 0.727, 0.833),
                    (0.897, 0.722, 0.80),
                    (0.926, 0.716, 0.765),
                ],
                reflector,
                0.039,
            )
            for x in series(0.855, 0.916, 7):
                trace([(x, lo(x) + 0.044), (x + 0.003, hi(x) - 0.034)], lens, 0.0025, 0.046)
            for x0, x1 in [(0.419, 0.563), (0.643, 0.803)]:
                cx = x0 + 0.41 * (x1 - x0)
                # Radiused rectangular Fresnel cups, with a central ruby.
                for w, h, depth, mat in [
                    (0.110, 0.064, 0.037, black),
                    (0.094, 0.057, 0.043, burgundy),
                    (0.078, 0.049, 0.048, reflector),
                    (0.059, 0.034, 0.054, lens),
                    (0.036, 0.021, 0.059, burgundy),
                ]:
                    ring = [at(x, y, depth) for x, y in rounded(cx, 0.814, w, h, h * 0.40, 3)]
                    cap(ring, face, mat)
                    if mat == reflector:
                        tube(ring, 0.0035, red, 4, True)
                for dy in [-0.008, 0, 0.008]:
                    trace([(cx - 0.022, 0.814 + dy), (cx + 0.02, 0.814 + dy)], lens, 0.0016, 0.061)
                trace(
                    [(cx - 0.026, 0.827), (cx - 0.011, 0.829), (cx + 0.021, 0.829)],
                    red,
                    0.002,
                    0.062,
                )
                # Rounded L light guide with twelve individual LED wells.
                chain = [
                    (x0, 0.744),
                    (x1 - 0.044, 0.744),
                    (x1 - 0.022, 0.748),
                    (x1 - 0.007, 0.759),
                    (x1, 0.780),
                    (x1, 0.847),
                ]
                trace(chain, reflector, 0.0105, 0.043)
                trace([(x - 0.009, y + 0.011) for x, y in chain], lens, 0.003, 0.042)
                cells = [(x, 0.744) for x in series(x0 + 0.005, x1 - 0.041, 5)]
                cells.extend([(x1 - 0.022, 0.748), (x1 - 0.007, 0.760)])
                cells.extend((x1, y) for y in series(0.778, 0.843, 4))
                for x, y in cells:
                    ring = [
                        at(x + dx, y + dy, 0.052)
                        for dx, dy in rounded(0, 0, 0.0165, 0.014, 0.003, 1)
                    ]
                    cap(ring, face, burgundy)
                    ring = [
                        at(x + dx, y + dy, 0.057)
                        for dx, dy in rounded(0, 0, 0.012, 0.011, 0.003, 1)
                    ]
                    cap(ring, face, stop)
                    cap(
                        [
                            at(x + 0.005 * cos(a), y + 0.004 * sin(a), 0.060)
                            for a in series(0, tau, 6)[:-1]
                        ],
                        face,
                        paint("ff6352", 60, 32, 158),
                    )
            cut = [(0.61, 0.679), (0.608, 0.75), (0.596, 0.868), (0.583, 0.90)]
            trace(cut, seal, 0.006, 0.056)

    def nose(self):
        # The upper grille runs into the inner corners of the headlamps.
        # Each slat has a rolled upper edge and a shaded, recessed underside.
        def vane(xs, y, h, lip=0.045):
            def row(v, depth):
                return [self.end(-1, x, y + 0.009 * x * x + h * v, depth) for x in xs]

            grid(
                [
                    row(-1, 0.024),
                    row(-0.38, lip),
                    row(0.28, lip),
                    row(0.58, lip - 0.003),
                    row(1, 0.024),
                ],
                lambda j, i: [black, carbon, smoke, black][j],
                (0, 0.15, -1),
            )

        self.relief(
            -1,
            [(-0.453, 0.54), (-0.477, 0.67), (0.477, 0.67), (0.453, 0.54)],
            intake,
            0.020,
            piano,
            0.008,
        )
        for y in [0.556, 0.59, 0.65]:
            vane(series(-0.463, 0.463, 18), y, 0.017, 0.041)
        self.badge(-1, 0.608)
        self.monogram(-1, 0.324, 0.616)
        # A separate, trapezoidal centre opening with recessed vertical ribs.
        self.relief(
            -1,
            [
                (-0.427, 0.204),
                (-0.449, 0.214),
                (-0.491, 0.382),
                (-0.478, 0.4),
                (0.478, 0.4),
                (0.491, 0.382),
                (0.449, 0.214),
                (0.427, 0.204),
            ],
            intake,
            0.022,
            piano,
            0.009,
        )
        for y in [0.245, 0.289, 0.333, 0.376]:
            w = 0.439 + (y - 0.22) * 0.242
            vane(series(-w, w, 18), y, 0.010)
        for x in [-0.315, -0.102, 0.102, 0.315]:
            self.strip(-1, [(x, 0.214), (x * 1.022, 0.398)], black, 0.0048, 0.036)
        for s in sides:
            self.lamps(
                s,
                -1,
                [
                    (0.437, 0.563, 0.579),
                    (0.469, 0.547, 0.659),
                    (0.58, 0.536, 0.702),
                    (0.70, 0.534, 0.738),
                    (0.784, 0.549, 0.75),
                    (0.853, 0.593, 0.763),
                    (0.934, 0.68, 0.768),
                    (0.953, 0.716, 0.767),
                    (0.96, 0.74, 0.758),
                ],
                piano,
            )
            # Radiused side openings. The vertical return folds into the
            # wheel-arch side of the bumper on the last 60 mm of each louvre.
            opening = [
                (0.513, 0.234, 0.254),
                (0.548, 0.217, 0.34),
                (0.585, 0.211, 0.436),
                (0.604, 0.209, 0.448),
                (0.713, 0.214, 0.45),
                (0.749, 0.217, 0.444),
                (0.781, 0.222, 0.414),
                (0.8, 0.227, 0.332),
                (0.813, 0.248, 0.273),
            ]
            self.port(-1, s, opening, intake, 0.024)
            for i, y in enumerate([0.242, 0.284, 0.326, 0.369, 0.406]):
                a, b = 0.532 + 0.014 * i, 0.8 - 0.008 * i
                vane(series(s * a, s * b, 10), y, 0.009, 0.052)
            for x in [0.604, 0.701]:
                self.strip(-1, [(s * x, 0.221), (s * x, 0.437)], piano, 0.005, 0.037)
            # Thin separate LED daytime-running light behind a stepped bezel.
            self.strip(
                -1,
                [(s * 0.607, 0.426), (s * 0.719, 0.428), (s * 0.754, 0.419)],
                steel,
                0.016,
                0.045,
            )
            self.strip(
                -1, [(s * 0.608, 0.426), (s * 0.723, 0.427), (s * 0.749, 0.42)], clear, 0.011, 0.058
            )
            for x in series(0.618, 0.733, 4):
                oval(self.end(-1, x * s, 0.426, 0.068), (0.0095, 0.008, 0.006), led, 8, 4)
            # Washer doors, tow-eye cover and split from bumper to wing.
            door = rounded(0.663, 0.495, 0.069, 0.032, 0.006, 2)
            self.strip(
                -1,
                [(s * (x + 0.22 * (y - 0.494)), y) for x, y in door + [door[0]]],
                seal,
                0.0023,
                0.022,
            )
            self.strip(
                -1, [(s * 0.736, 0.55), (s * 0.746, 0.527), (s * 0.76, 0.505)], seal, 0.003, 0.022
            )
            tube(
                [
                    self.end(-1, s * 0.76, 0.505, 0.022),
                    self.side(s, 0.012, 0.498, 0.009),
                    self.side(s, 0.06, 0.5, 0.005),
                ],
                0.003,
                seal,
                5,
            )
            # Outer ends of the side apertures are wrapped into the bumper.
            edge = [
                (0.812, 0.242),
                (0.811, 0.265),
                (0.806, 0.304),
                (0.8, 0.334),
                (0.793, 0.373),
                (0.781, 0.414),
                (0.762, 0.437),
                (0.744, 0.445),
            ]

            def surround(t, row):
                x, y = row
                p = self.end(-1, s * x, y, 0.023)
                q = self.side(s, 0.241, y, 0.003)
                return (lerp(p[0], q[0], 1 - (1 - t) ** 1.8), y, lerp(p[2], q[2], t))

            surface(surround, series(0, 1, 7), edge, coat, (s, 0.15, -0.5))
            tube([surround(0, row) for row in edge], 0.006, piano, 5)
            # Moulded air dam, a continuous lip extending round the corner.
            span_x = series(0, 0.785, 25) + [0.8, 0.814, 0.825, 0.833, 0.839]

            def jaw(x, t):
                k = span(x, 0.79, 0.839)
                lateral = s * min(x, 0.79)
                forward = [0.044, 0.092, 0.096, 0.067, 0.034, 0.010][t]
                y = [0.150, 0.156, 0.168, 0.184, 0.198, 0.211][t] + 0.009 * smooth(x, 0.50, 0.77)
                q = self.end(-1, lateral, y, forward)
                if k == 0:
                    return q
                corner = self.side(s, 0.238, y, 0.005)
                return (lerp(lateral, corner[0], 1 - (1 - k) ** 1.8), y, lerp(q[2], corner[2], k))

            grid(
                [[jaw(x, t) for x in span_x] for t in range(6)],
                lambda j, i: [black, piano, coat, coat, shadow(coat, 0.85)][j],
                (s * 0.2, -0.18, -1),
            )
        capline = rounded(-0.327, 0.446, 0.060, 0.045, 0.009, 3)
        self.strip(-1, capline + [capline[0]], seal, 0.0022, 0.012)

    def tail(self):
        self.badge(1, 0.797)
        self.monogram(1, -0.475, 0.634)
        for s in sides:
            self.lamps(
                s,
                1,
                [
                    (0.383, 0.714, 0.776),
                    (0.393, 0.690, 0.83),
                    (0.448, 0.681, 0.866),
                    (0.592, 0.68, 0.89),
                    (0.736, 0.671, 0.89),
                    (0.831, 0.67, 0.868),
                    (0.927, 0.683, 0.82),
                    (0.96, 0.698, 0.707),
                ],
                burgundy,
            )
            # Return of the pressed liftgate face, inset number-plate recess
            # and the edge over the two reverse lamps.
            xs = series(0, 0.576, 13)
            surface(
                lambda x, t: self.end(
                    1,
                    s * x,
                    0.536 + t * 0.052 + 0.018 * smooth(x, 0.47, 0.576),
                    0.005 + 0.024 * sin(pi * t),
                ),
                xs,
                series(0, 1, 5),
                coat,
                Z,
            )
            self.strip(
                1,
                [
                    (0, 0.532),
                    (s * 0.475, 0.532),
                    (s * 0.534, 0.535),
                    (s * 0.566, 0.544),
                    (s * 0.59, 0.564),
                    (s * 0.603, 0.596),
                    (s * 0.61, 0.679),
                ],
                seal,
                0.004,
                0.018,
            )
            self.strip(
                1,
                [(s * 0.587, 0.888), (s * 0.577, 0.915), (s * 0.584, 0.938), (s * 0.6, 0.958)],
                seal,
                0.004,
                0.023,
            )
            self.strip(
                1,
                [(0, 0.576), (s * 0.476, 0.574), (s * 0.575, 0.589)],
                shadow(coat, 0.72),
                0.0035,
                0.032,
            )
            self.strip(
                1,
                [(0, 0.49), (s * 0.248, 0.487), (s * 0.271, 0.471), (s * 0.308, 0.365)],
                shadow(coat, 0.58),
                0.006,
                0.014,
            )
            # Continuous gloss-black diffuser. A deep tunnel sits behind
            # each rolled exhaust pipe, with small vertical side strakes.
            opening = [
                (0, 0.150, 0.333),
                (0.187, 0.152, 0.334),
                (0.55, 0.162, 0.328),
                (0.652, 0.174, 0.322),
                (0.698, 0.182, 0.307),
                (0.735, 0.199, 0.269),
                (0.753, 0.203, 0.232),
            ]
            self.port(1, s, opening, piano, 0.026)
            self.strip(
                1,
                [
                    (0, 0.336),
                    (s * 0.348, 0.334),
                    (s * 0.56, 0.33),
                    (s * 0.65, 0.323),
                    (s * 0.7, 0.308),
                    (s * 0.736, 0.274),
                    (s * 0.758, 0.223),
                ],
                shadow(coat, 0.76),
                0.008,
                0.035,
            )
            # Two tapered red reflectors are recessed in the upper shelf.
            rows = [
                (0.431, 0.278, 0.288),
                (0.442, 0.273, 0.302),
                (0.54, 0.273, 0.302),
                (0.636, 0.267, 0.296),
                (0.675, 0.263, 0.284),
                (0.688, 0.269, 0.274),
            ]
            self.port(1, s, rows, reflector, 0.042)
            self.strip(
                1,
                [(s * 0.449, 0.294), (s * 0.552, 0.294), (s * 0.639, 0.288), (s * 0.67, 0.28)],
                lens,
                0.003,
                0.052,
            )
            for x in series(0.447, 0.668, 17):
                y = 0.281 - 0.012 * smooth(x, 0.533, 0.66)
                self.strip(1, [(s * x, y), (s * x, y + 0.01)], lens, 0.0013, 0.055)
            # Chamfer above the exhaust tips and a smaller diffuser lip.
            for y, start, end, rise in [(0.261, 0.178, 0.683, 0.004), (0.184, 0.193, 0.691, 0.024)]:
                xs = series(start, end, 15)
                grid(
                    [
                        [self.end(1, s * x, y + dy + rise * smooth(x, 0.19, 0.68), h) for x in xs]
                        for h, dy in [
                            (0.026, -0.012),
                            (0.053, -0.004),
                            (0.054, 0.003),
                            (0.031, 0.01),
                        ]
                    ],
                    lambda j, i: [black, carbon, piano][j],
                    (s * 0.15, 0, 1),
                )
            self.strip(
                1,
                [
                    (s * 0.181, 0.159),
                    (s * 0.188, 0.212),
                    (s * 0.192, 0.252),
                    (s * 0.225, 0.271),
                    (s * 0.424, 0.272),
                ],
                carbon,
                0.008,
                0.044,
            )
            p = self.end(1, s * 0.088, 0.211, 0.029)
            lathe(
                p,
                Z,
                [(-0.055, 0.066), (0.005, 0.066), (0.008, 0.061), (0.004, 0.055)],
                [intake, carbon, black],
                28,
            )
            lathe(
                p,
                Z,
                [
                    (-0.09, 0.049),
                    (0.014, 0.052),
                    (0.030, 0.052),
                    (0.035, 0.05),
                    (0.035, 0.045),
                    (0.032, 0.043),
                    (0.022, 0.043),
                    (0.004, 0.042),
                    (0.004, 0),
                ],
                [black, steel, chrome, bright, alloy, carbon, black, intake],
                32,
            )

    def finish(self):
        # Front and rear bumper returns. Keep wheel centres fixed throughout.
        Coupe.contour(
            self,
            [
                (0.13, 0.065),
                (0.214, 0.043),
                (0.325, 0.029),
                (0.444, 0.032),
                (0.51, 0.012),
                (0.558, 0.037),
                (0.642, 0.076),
                (0.728, 0.113),
                (0.866, 0.14),
                (0.985, 0),
            ],
            [
                (0.13, -0.126),
                (0.236, -0.091),
                (0.33, -0.055),
                (0.465, -0.021),
                (0.545, -0.044),
                (0.655, -0.062),
                (0.812, -0.078),
                (0.962, -0.093),
                (1.095, 0),
            ],
        )
        # Hold the manufacturer length through the centre of both bumpers.
        for aft in (False, True):
            bound = (max if aft else min)(z for _, _, z, *_ in vertex.iter_unpack(data))
            delta = (self.length if aft else 0) - bound
            for i in range(0, len(data), 32):
                (z,) = struct.unpack_from("<f", data, i + 8)
                dist = self.length - z if aft else z
                if dist < 0.41:
                    struct.pack_into("<f", data, i + 8, z + delta * smooth(dist, 0.41, 0.13))
        return self


def golf6r():
    c = Golf()
    c.shell()
    c.canopy()
    for s in sides:
        c.flanks(s)
    c.nose()
    c.tail()
    return c.finish()

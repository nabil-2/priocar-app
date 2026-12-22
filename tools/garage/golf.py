"""Three-door Golf VI R, Rising Blue. Distances in metres from the front bumper."""

from touring import TouringBody
from sports_body import Coupe
from mesh import *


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
                (0.45, 0.864, 0.831, 0.788),
                (0.865, 0.865, 0.890, 0.842),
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
        # Roof arches gently to the top of the tailgate. The Golf has a broad
        # painted C-pillar and uninterrupted rear quarter glass on each side.
        crown, half = profiles(
            [
                (1.213, 0.914, 0.793),
                (1.37, 1.049, 0.767),
                (1.73, 1.254, 0.715),
                (1.987, 1.356, 0.679),
                (2.199, 1.419, 0.662),
                (2.525, 1.453, 0.659),
                (2.902, 1.461, 0.662),
                (3.382, 1.445, 0.665),
                (3.606, 1.439, 0.666),
                (3.717, 1.412, 0.675),
                (3.905, 1.214, 0.720),
                (4.028, 1.083, 0.762),
                (4.102, 0.995, 0.782),
            ]
        )

        def skin(z, u):
            roll = 0.056 * (0.65 * u * u + 0.35 * u**8)
            offset = 0.099 * smooth(z, 3.54, 4.10) - 0.085 * smooth(z, 2.24, 1.22)
            return half(z) * u, crown(z) - roll, z + offset * (1 - u * u)

        # The steel roof is solid. Narrow perimeter frit around both screens.
        for a, b, glass_mat in [(1.213, 2.046, smoke), (2.046, 3.697, None), (3.697, 4.102, tint)]:
            widths = [0, 0.16, 0.34, 0.50, 0.66, 0.77, 0.83, 0.88, 0.913, 0.936, 0.974, 1]
            us = [-t for t in widths[:0:-1]] + widths
            stations = series(a, b, 24)

            def material(j, i):
                edge = min(i, len(us) - i - 2)
                if glass_mat is None or edge < 2 or j in (0, 23):
                    return coat
                if edge == 2 or j in (1, 22):
                    return piano
                return glass_mat

            surface(lambda u, z: skin(z, u), us, stations, material, Y)
        for z, d in [(1.213, -1), (4.102, 1)]:
            rim = [skin(z, u) for u in us]
            grid([rim, [add(p, (0, -0.091, 0)) for p in rim]], coat, mul(Z, d))

        bottom, upper = profiles(
            [
                (1.323, 0.923, 0.928),
                (1.376, 0.925, 1.01),
                (1.535, 0.934, 1.112),
                (1.854, 0.952, 1.263),
                (2.085, 0.963, 1.331),
                (2.325, 0.974, 1.363),
                (2.65, 0.986, 1.381),
                (3.105, 1.007, 1.379),
                (3.241, 1.023, 1.369),
                (3.303, 1.032, 1.347),
                (3.372, 1.05, 1.26),
                (3.429, 1.078, 1.162),
                (3.435, 1.11, 1.119),
            ]
        )

        for s in sides:

            def panel(z, t):
                base = self.top(0.935 * s, z, -0.013)
                top = skin(z, s)
                return add(blend(base, top, t), (s * 0.022 * sin(pi * t), 0, 0))

            surface(panel, series(1.213, 4.102, 79), series(0, 1, 9), coat, mul(X, s))

            def point(z, y, dx=0):
                p, q = panel(z, 0), panel(z, 1)
                return add(panel(z, span(y, p[1], max(p[1] + 0.0001, q[1]))), (s * dx, 0, 0))

            def window(z, t, dx):
                return point(z, lerp(bottom(z), upper(z), t), dx)

            rim = series(1.323, 3.435, 94)
            gasket = [window(z, 0, 0.009) for z in rim] + [window(z, 1, 0.009) for z in rim[::-1]]
            tube(gasket, 0.012, black, 6, True)
            tube([window(z, 0, 0.015) for z in rim], 0.005, carbon)
            divisions = [(1.323, 1.323), (2.477, 2.543), (2.619, 2.686), (3.435, 3.435)]
            for i, (start, end) in enumerate(zip(divisions, divisions[1:])):

                def pane(u, t):
                    z = lerp(lerp(*start, t), lerp(*end, t), u)
                    return window(z, t, 0.012 if i == 1 else 0.008)

                surface(
                    pane,
                    series(0, 1, 6 if i == 1 else 46),
                    series(0, 1, 10),
                    [paint("283c50", 123, 35), piano, tint][i],
                    mul(X, s),
                )
            tube([window(2.567 + 0.066 * t, t, 0.017) for t in series(0, 1, 13)], 0.004, seal)
            tube(
                [add(skin(z, 0.967 * s), (0, 0.002, 0)) for z in series(2.05, 3.665, 26)],
                0.006,
                shadow(coat, 0.51),
            )
            # Mirror base in the leading corner of the long front door.
            cap(
                [window(z, t, 0.019) for z, t in [(1.332, 0), (1.425, 0.89), (1.551, 0.05)]],
                mul(X, s),
                seal,
            )
            tube(
                [point(z, y, 0.004) for z, y in [(1.302, 0.887), (1.31, 0.943), (1.338, 0.978)]],
                0.004,
                seal,
            )

        for i in [0, 1]:
            tube(
                [
                    add(skin(1.373 + 0.003 * j, -0.77 + i * 0.795 + 0.052 * j), (0, 0.009, -0.005))
                    for j in range(14)
                ],
                0.009,
                black,
            )

        # Hatch spoiler with a deep underside, thin brake lamp and central wiper.
        def lip(u, t):
            return (
                0.669 * u,
                1.425 - 0.047 * u * u + 0.014 * sin(pi * t) - 0.018 * t,
                3.624 + (0.291 - 0.041 * u * u) * t,
            )

        us = series(-1, 1, 30)
        for depth, mat, face in [(0, coat, Y), (0.045, piano, (0, -1, 0))]:
            surface(lambda u, t: add(lip(u, t), (0, -depth, 0)), us, series(0, 1, 6), mat, face)
        for s in sides:
            surface(
                lambda t, h: add(lip(s, t), (0, h, 0)),
                series(0, 1, 7),
                [-0.045, 0],
                coat,
                mul(X, s),
            )
        surface(lambda u, h: add(lip(u, 1), (0, h, 0)), us, [-0.045, -0.012, 0], coat, Z)
        tube([add(lip(u, 1), (0, -0.025, 0.004)) for u in series(-0.35, 0.35, 12)], 0.009, stop)
        oval(add(skin(4.017, 0), (0, 0.007, 0.016)), (0.039, 0.025, 0.032), black)
        tube(
            [add(skin(4.012 - 0.06 * t, t * 0.70), (0, 0.012, 0.021)) for t in series(0, 1, 18)],
            0.012,
            seal,
        )
        tube([add(skin(3.683, u), (0, 0.003, 0)) for u in series(-1, 1, 22)], 0.004, piano)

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
            lambda z, t: self.side(s, z, 0.151 + 0.10 * t, 0.006 + 0.031 * sin(pi * t)),
            series(1.228, 3.079, 26),
            series(0, 1, 6),
            coat,
            mul(X, s),
        )
        tube([self.side(s, z, 0.173, 0.035) for z in series(1.241, 3.072, 26)], 0.008, piano)
        p = self.side(s, 2.414, 0.819, 0.002)
        oval(p, (0.016, 0.031, 0.087), shadow(coat, 0.56))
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
            0.017,
            coat,
            8,
        )
        if s == 1:
            edge = rounded(3.59, 0.845, 0.182, 0.128, 0.045, 5)
            tube([self.side(s, z, y, 0.004) for z, y in edge], 0.0035, seal, 5, True)
        # Gloss black caps with clear indicator strips and inset mirror glass.
        tube(
            [(s * 0.802, 0.969, 1.41), (s * 0.876, 0.967, 1.428), (s * 0.913, 0.985, 1.434)],
            0.026,
            piano,
            9,
        )
        oval((s * 0.92, 1.01, 1.439), (0.105, 0.066, 0.089), piano, 20, 10)
        oval((s * 0.924, 1.011, 1.481), (0.093, 0.054, 0.052), black, 16, 8)
        oval((s * 0.925, 1.015, 1.494), (0.083, 0.043, 0.045), clear, 16, 8)
        tube(
            [
                (s * (0.92 + 0.104 * sin(a)), 1.003 - 0.009 * cos(a), 1.439 - 0.089 * cos(a))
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
                    1.439 - 0.089 * sqrt(max(0.02, 1 - (0.31 + 0.65 * t) ** 2)),
                ),
                (0.007, 0.005, 0.006),
                amber,
                6,
                4,
            )

    port = Coupe.port

    def badge(self, d, y):
        # Chrome V over W with black backing. Its centre sits proud of the grille.
        origin = self.end(d, 0, y, 0.034)
        lathe(
            origin,
            mul(Z, d),
            [(-0.02, 0.079), (0.015, 0.081), (0.02, 0.076), (0.023, 0.066), (0.023, 0)],
            [piano, black, chrome, intake],
            40,
        )
        for pts in [
            [(-0.030, 0.063), (0, 0.010), (0.030, 0.063)],
            [(-0.061, 0.023), (-0.029, -0.057), (0, -0.008), (0.029, -0.057), (0.061, 0.023)],
        ]:
            tube([add(origin, (x, k, d * 0.027)) for x, k in pts], 0.0093, bright, 8)

    def monogram(self, d, x, y):
        for line in [
            [
                (-0.03, 0.014),
                (0.021, 0.014),
                (0.03, 0.009),
                (0.025, 0.002),
                (0.012, -0.002),
                (-0.016, -0.002),
                (-0.021, -0.015),
            ],
            [(0.004, -0.001), (0.019, -0.015), (0.027, -0.015)],
        ]:
            self.strip(d, [(x - d * a, y + b) for a, b in line], chrome, 0.0048, 0.054)

    def lamps(self, s, d, outline, background):
        # Lens returns on the wing and the inset optical components share
        # the same curved surface, all the way to the side of the bumper.
        lo, hi = profiles(outline)
        z = self.length if d > 0 else 0

        def at(x, y, h=0.016):
            if x < 0.754:
                return self.end(d, s * x, y, h)
            q = self.end(d, s * 0.754, y, h)
            t = (x - 0.754) / 0.206
            last = self.side(s, self.length - 0.369 if d > 0 else 0.40, y, h * 0.44)
            return (
                s * lerp(0.754, abs(last[0]), 1 - (1 - t) ** 2.7),
                y,
                lerp(q[2], last[2], 0.56 * t + 0.44 * t * t),
            )

        xs = sorted(set(series(outline[0][0], outline[-1][0], 30) + [q[0] for q in outline]))

        def cover(x, t):
            return at(x, lerp(lo(x), hi(x), t))

        surface(cover, xs, series(0, 1, 7), background, (s * 0.42, 0, d))
        edge = [cover(x, 0) for x in xs] + [cover(x, 1) for x in reversed(xs)]
        tube(edge, 0.009, piano if d < 0 else burgundy, 6, True)

        def band(xs, low, high, mat, depth=0.027):
            surface(
                lambda x, t: at(x, lerp(low(x), high(x), t), depth),
                xs,
                [0, 0.33, 0.68, 1],
                mat,
                (s * 0.5, 0, d),
            )

        def trace(xy, mat, r, h=0.034):
            tube([at(x, y, h) for x, y in xy], r, mat, 6)

        if d < 0:
            band(
                xs, lambda x: lo(x) + 0.003, lambda x: lo(x) + 0.16 * (hi(x) - lo(x)), carbon, 0.022
            )
            trace(
                [(0.474, 0.554), (0.522, 0.547), (0.632, 0.548), (0.701, 0.555), (0.748, 0.57)],
                clear,
                0.007,
            )
            # Two xenon barrels per side, angled inward at the grille end.
            for x, y, r in [(0.519, 0.613, 0.047), (0.685, 0.642, 0.069)]:
                axis = norm((s * (0.23 if x < 0.6 else 0.54), 0.08, -1))
                p = at(x, y, 0.031)
                lathe(
                    p,
                    axis,
                    [
                        (-0.037, r),
                        (0.01, r),
                        (0.015, r * 0.89),
                        (0.016, r * 0.72),
                        (0.005, r * 0.58),
                        (0.014, r * 0.43),
                        (0.015, 0),
                    ],
                    [black, steel, bright, carbon, clear, smoke],
                    24,
                )
                lathe(
                    p,
                    axis,
                    [(0.017, 0.72 * r), (0.018, 0.673 * r), (0.018, 0.61 * r)],
                    [steel, bright],
                    24,
                )
                oval(add(p, mul(axis, 0.018)), (r * 0.4, r * 0.4, r * 0.16), clear, 16, 8)
                oval(add(p, (0, 0.015, -0.026)), (0.014, 0.009, 0.007), led, 8, 4)
            trace(
                [(0.756, 0.567), (0.786, 0.585), (0.816, 0.61), (0.852, 0.642), (0.904, 0.699)],
                clear,
                0.009,
            )
        else:
            band(xs, lambda x: lo(x) + 0.007, lambda x: lo(x) + 0.25 * (hi(x) - lo(x)), lens, 0.022)
            band(
                xs, lambda x: lo(x) + 0.016, lambda x: lo(x) + 0.18 * (hi(x) - lo(x)), bright, 0.027
            )
            band(
                xs,
                lambda x: hi(x) - 0.19 * (hi(x) - lo(x)),
                lambda x: hi(x) - 0.002,
                reflector,
                0.027,
            )
            # Two separate L-shaped LED chains straddling the hatch shut line.
            for x0, x1 in [(0.428, 0.581), (0.615, 0.793)]:
                p = at((x0 + x1) / 2, 0.81, 0.039)
                oval(p, (0.05, 0.029, 0.016), lens, 18, 8)
                for rx, ry, mat in [(0.044, 0.024, red), (0.031, 0.017, reflector)]:
                    trace(
                        [
                            ((x0 + x1) / 2 + rx * cos(a), 0.812 + ry * sin(a))
                            for a in series(0, tau, 22)
                        ],
                        mat,
                        0.005,
                        0.056,
                    )
                trace(
                    [(x0, 0.754), (x1 - 0.023, 0.754), (x1, 0.772), (x1 + 0.005, 0.855)], red, 0.011
                )
                for x, y in [(x, 0.754) for x in series(x0, x1 - 0.025, 7)] + [
                    (x1, 0.768),
                    (x1 + 0.003, 0.786),
                    (x1 + 0.005, 0.806),
                    (x1 + 0.005, 0.826),
                    (x1 + 0.005, 0.846),
                ]:
                    oval(at(x, y, 0.047), (0.009, 0.009, 0.009), stop, 7, 5)
            trace([(0.61, 0.679), (0.608, 0.75), (0.596, 0.868), (0.583, 0.90)], seal, 0.006, 0.054)

    def nose(self):
        # Two gloss slats above the bumper. The lower intake and outer
        # intakes have independent frames, horizontal vanes and LED strips.
        self.relief(
            -1,
            [(-0.449, 0.544), (-0.473, 0.665), (0.473, 0.665), (0.449, 0.544)],
            piano,
            0.022,
            black,
            0.009,
        )
        for y in [0.553, 0.603, 0.656]:
            self.strip(-1, [(-0.452, y + 0.008), (0, y), (0.452, y + 0.008)], carbon, 0.011, 0.036)
        self.badge(-1, 0.607)
        self.monogram(-1, -0.324, 0.626)
        self.relief(
            -1,
            [
                (-0.438, 0.212),
                (-0.493, 0.388),
                (-0.468, 0.409),
                (0.468, 0.409),
                (0.493, 0.388),
                (0.438, 0.212),
            ],
            intake,
            0.022,
            piano,
            0.013,
        )
        for y in [0.251, 0.297, 0.344, 0.386]:
            w = 0.436 + (y - 0.219) * 0.24
            self.strip(-1, [(-w, y), (0, y - 0.006), (w, y)], carbon, 0.006, 0.038)
        for x in [-0.301, -0.099, 0.099, 0.301]:
            self.strip(-1, [(x, 0.215), (x, 0.392)], black, 0.004, 0.032)
        self.plate(-1, 0.439)
        for s in sides:
            self.lamps(
                s,
                -1,
                [
                    (0.423, 0.556, 0.589),
                    (0.465, 0.541, 0.659),
                    (0.58, 0.536, 0.702),
                    (0.70, 0.534, 0.738),
                    (0.784, 0.549, 0.75),
                    (0.853, 0.593, 0.763),
                    (0.934, 0.68, 0.77),
                    (0.96, 0.75, 0.759),
                ],
                piano,
            )
            self.port(
                -1,
                s,
                [
                    (0.509, 0.222, 0.242),
                    (0.575, 0.212, 0.414),
                    (0.607, 0.21, 0.451),
                    (0.719, 0.214, 0.45),
                    (0.748, 0.222, 0.436),
                    (0.792, 0.235, 0.305),
                ],
                intake,
                0.026,
            )
            for i, y in enumerate([0.254, 0.295, 0.339, 0.38, 0.414]):
                self.strip(
                    -1,
                    [
                        (s * (0.526 + 0.016 * i), y),
                        (s * 0.672, y),
                        (s * (0.78 - 0.012 * i), y + 0.002),
                    ],
                    carbon,
                    0.007,
                    0.043,
                )
            self.strip(
                -1, [(s * 0.596, 0.426), (s * 0.706, 0.429), (s * 0.736, 0.42)], clear, 0.015, 0.045
            )
            for x in series(0.603, 0.715, 5):
                oval(self.end(-1, x * s, 0.428, 0.059), (0.010, 0.009, 0.008), led, 8, 4)
            self.strip(
                -1,
                [
                    (s * x, y)
                    for x, y in [
                        (0.635, 0.51),
                        (0.7, 0.512),
                        (0.697, 0.486),
                        (0.642, 0.484),
                        (0.635, 0.51),
                    ]
                ],
                shadow(coat, 0.51),
                0.003,
                0.009,
            )
            self.strip(
                -1,
                [
                    (s * x, y)
                    for x, y in [
                        (0.443, 0.202),
                        (0.509, 0.203),
                        (0.596, 0.194),
                        (0.747, 0.193),
                        (0.808, 0.201),
                    ]
                ],
                coat,
                0.021,
                0.036,
            )
        self.strip(
            -1,
            [(-0.79, 0.179), (-0.57, 0.169), (0, 0.167), (0.57, 0.169), (0.79, 0.179)],
            piano,
            0.013,
            0.043,
        )

    def tail(self):
        self.badge(1, 0.79)
        self.monogram(1, 0.475, 0.604)
        self.plate(1, 0.42)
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
            self.strip(
                1,
                [
                    (s * x, y)
                    for x, y in [
                        (0, 0.532),
                        (0.475, 0.532),
                        (0.558, 0.543),
                        (0.594, 0.576),
                        (0.606, 0.675),
                    ]
                ],
                seal,
                0.005,
                0.016,
            )
            self.strip(1, [(s * 0.582, 0.89), (s * 0.600, 0.958)], seal, 0.005, 0.012)
            self.strip(
                1,
                [(0, 0.574), (s * 0.486, 0.572), (s * 0.58, 0.585)],
                shadow(coat, 0.75),
                0.007,
                0.014,
            )
            self.strip(
                1,
                [(0, 0.489), (s * 0.244, 0.486), (s * 0.267, 0.462), (s * 0.306, 0.376)],
                shadow(coat, 0.63),
                0.006,
                0.013,
            )
            # Black lower valance, red reflectors and the R's closely spaced
            # polished centre pipes. The bores extend behind the rolled tips.
            self.port(
                1,
                s,
                [
                    (0, 0.165, 0.343),
                    (0.529, 0.162, 0.336),
                    (0.678, 0.177, 0.324),
                    (0.748, 0.186, 0.234),
                ],
                piano,
                0.024,
            )
            self.strip(
                1,
                [(s * 0.438, 0.298), (s * 0.554, 0.296), (s * 0.665, 0.285)],
                reflector,
                0.014,
                0.028,
            )
            self.strip(
                1,
                [(s * 0.159, 0.201), (s * 0.461, 0.214), (s * 0.637, 0.215)],
                carbon,
                0.014,
                0.034,
            )
            lathe(
                self.end(1, s * 0.085, 0.239, 0.027),
                Z,
                [
                    (-0.087, 0.053),
                    (0.018, 0.053),
                    (0.024, 0.051),
                    (0.024, 0.045),
                    (-0.001, 0.045),
                    (-0.001, 0),
                ],
                [steel, alloy, chrome, black, intake],
                28,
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

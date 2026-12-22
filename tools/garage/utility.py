"""LC76 wagon and AMG G 63, modelled in metres from the front bumper.

Station plans use the wheelbase as reference. Front and rear pillars, wheel
openings and waist pressings are different on the two bodies. No photo textures.
"""

from chassis import rolling_wheel, wheel
from cabin import interior
from mesh import *

charcoal = paint("33363b", 30, 147)
jet = paint("0d0f15", 63, 77)
nickel = paint("acafb0", 179, 69)
graphite = paint("454950", 157, 72)
gasket = paint("0d0f11", 5, 194)
recess = paint("07090c", 2, 185, 0, 100)
sideglass = paint("283c50", 123, 35)
smoke = paint("1c2838", 114, 39)
lining = paint("22252b", 9, 161, 0, 164)
fabric = paint("40434a", 16, 173, 0, 175)
burgundy = paint("740412", 40, 45, 28)
indicator = paint("d76e12", 49, 53, 65)
pearl = paint("e3e5e9", 146, 57)


def lc70():
    # 2024 GXL wagon, 2.73 m wheelbase, high snorkel with pre-cleaner.
    return Wagon(True, body_paint("d6bb92", 49, 88))


def g63():
    # 2025 G 63, 2.89 m wheelbase, metallic graphite with polished trim.
    return Wagon(False, body_paint("74797d", 157, 54))


def framed(face, contours, materials):
    """Nested contours, with deliberate hard edges between unlike materials."""
    for a, b, m in zip(contours, contours[1:], materials):
        for i, p in enumerate(a):
            quad(a[i - 1], p, b[i], b[i - 1], m, face)
    cap(contours[-1], face, materials[-1])


def rounded_panel(center, w, h, r, color, lip=black, size=0.012, d=1):
    x, y, z = center
    f = (0, 0, d)
    framed(
        f,
        [
            [(u, v, z + d * t) for u, v in rounded(x, y, w - k * 2, h - k * 2, max(0.001, r - k))]
            for k, t in [(0, -0.013), (0, 0), (size, 0.006)]
        ],
        [lip, lip, color],
    )


def soften(corners):
    result = []
    for i, (x, y, r) in enumerate(corners):

        def step(p):
            x1, y1 = p[:2]
            k = min(0.46, r / hypot(x1 - x, y1 - y))
            return lerp(x, x1, k), lerp(y, y1, k)

        a, b = step(corners[i - 1]), step(corners[(i + 1) % len(corners)])
        for t in series(0, 1, 4):
            result.append(tuple(lerp(lerp(u, q, t), lerp(q, v, t), t) for u, q, v in zip(a, (x, y), b)))
    return result


def star(center, axis, r):
    lathe(
        center,
        axis,
        [
            (-0.023, r),
            (-0.003, r),
            (0.001, r * 0.97),
            (0.001, r * 0.908),
            (-0.005, r * 0.89),
            (-0.005, 0),
        ],
        [jet, alloy, chrome, steel, black],
        36,
    )
    for i in range(3):
        a = tau * i / 3

        def spoke(f, b, height):
            return add(center, (r * f * sin(a + b), r * f * cos(a + b), axis[2] * height))

        root = spoke(0, 0, 0.013)
        tip = spoke(0.93, 0, 0.001)
        for s in sides:
            tri(root, spoke(0.16, s * pi / 3, -0.001), tip, chrome if s == 1 else alloy, axis)


class Wagon:
    def __init__(self, toy, coat):
        self.toy, self.coat = toy, coat
        self.id = "lc70" if toy else "g63"
        self.length = 4.712 if toy else 4.701
        self.nose, self.tail = (0.166, 4.52) if toy else (0.147, 4.533)
        self.front, self.rear = (0.782, 3.512) if toy else (0.887, 3.777)
        self.sill = 0.505 if toy else 0.525
        self.belt = 1.193 if toy else 1.21
        self.foot = 1.382 if toy else 1.432
        self.peak = 1.802 if toy else 1.85
        self.peakrear = 4.322 if toy else 4.404
        self.gutter = 1.866 if toy else 1.893
        self.halfroof = 0.725 if toy else 0.798
        self.flare = 0.935 if toy else 0.992
        self.w = curve(
            [
                (0.46, 0.793),
                (0.516, 0.805),
                (0.553, 0.817),
                (0.693, 0.838),
                (0.712, 0.843),
                (0.74, 0.842),
                (0.992, 0.842),
                (1.01, 0.836),
                (1.04, 0.82),
                (1.115, 0.821),
                (1.127, 0.835),
                (1.153, 0.836),
                (self.belt, 0.825),
            ]
            if toy
            else [
                (0.51, 0.827),
                (0.54, 0.845),
                (0.575, 0.852),
                (0.803, 0.86),
                (0.814, 0.856),
                (0.828, 0.863),
                (0.992, 0.866),
                (1.028, 0.869),
                (1.086, 0.864),
                (1.176, 0.862),
                (self.belt, 0.858),
            ]
        )
        self.bonnet()
        self.body()
        self.cabin()
        for s in sides:
            self.doors(s)
            self.mirror(s)
            self.sill_plate(s)
        if toy:
            self.snorkel()
            self.lc_front()
            self.lc_tail()
        else:
            self.amg_front()
            self.amg_tail()

    def width(self, z, y):
        if y >= self.belt:
            return lerp(self.w(self.belt), self.halfroof, span(y, self.belt, self.gutter))
        return (
            self.w(y)
            - 0.028 * smooth(z, self.nose + 0.15, self.nose)
            - 0.04 * smooth(z, self.tail - 0.09, self.tail) * smooth(y, self.belt, self.belt - 0.062)
        )

    def side(self, s, z, y, lift=0):
        return (s * (self.width(z, y) + lift), y, z)

    def line(self, s, points, r=0.004, mat=seal, lift=0.002):
        pts = []
        for (z, y), (b, h) in zip(points, points[1:]):
            n = max(1, int(abs(h - y) / 0.016))
            for k in range(n):
                pts.append(self.side(s, lerp(z, b, k / n), lerp(y, h, k / n), lift))
        pts.append(self.side(s, *points[-1], lift))
        tube(pts, r, mat)

    def body(self):
        # Actual open wheel wells, above an inset frame and axles.
        toy = self.toy
        box((0, 0.466, 2.38), (1.196, 0.201, 3.8), shadow(black, 0.68), 0.096)
        for s in sides:
            box((0.553 * s, 0.394, 2.36), (0.136, 0.11, 3.93), black)
        cuts = {}
        for axle in [self.front, self.rear]:
            front = axle == self.front
            r = 0.392 if toy else 0.406
            track = (0.777 if front else 0.73) if toy else 0.826
            rod((-0.71, r, axle), (0.71, r, axle), 0.068, black, 14)
            oval((0, r, axle), (0.218, 0.16, 0.17), carbon)
            for s in sides:
                p = (s * track, r, axle)
                if toy:
                    with rolling_wheel(p):
                        offroad_wheel(p, (s, 0, 0))
                else:
                    wheel(p, (s, 0, 0), r, 0.295, 0.286, "g63", brake)
                    with rolling_wheel():
                        center = add(p, (s * 0.149, 0, 0))
                        lathe(
                            center,
                            (s, 0, 0),
                            [(-0.009, 0.291), (0.001, 0.29), (0.003, 0.282), (0.001, 0.277)],
                            [steel, chrome, alloy],
                            48,
                        )
                        polished_wheel(p, s)
                opening = self.fender(s, axle)
            cuts[axle] = curve(opening)
        samples = set(series(self.nose, self.tail, 53))
        samples.update(
            [1.47, 1.503, 1.534, 2.423, 2.453, 2.474, 2.891, 3.067, 3.417, 3.43]
            if toy else [1.58, 2.574, 2.605, 3.111, 3.414, 3.454]
        )
        for a in cuts:
            samples.update(series(a - 0.515, a + 0.515, 48))
        ys = (
            [
                0.50,
                0.518,
                0.553,
                0.684,
                0.701,
                0.714,
                0.743,
                0.788,
                0.88,
                0.958,
                0.986,
                1.001,
                1.013,
                1.04,
                1.1,
                1.115,
                1.129,
                1.149,
                1.172,
            ]
            if toy
            else [
                0.52,
                0.536,
                0.555,
                0.585,
                0.69,
                0.79,
                0.803,
                0.815,
                0.829,
                0.85,
                0.951,
                1.008,
                1.05,
                1.104,
                1.168,
                1.188,
            ]
        ) + [self.belt]

        def floor(z):
            end = (
                (0.653 if toy else 0.703)
                if z < self.front - 0.39
                else (0.646 if toy else 0.694) if z > self.rear + 0.39 else self.sill
            )
            return max(end, *(fn(z) for fn in cuts.values()))

        for s in sides:
            rows = []
            ns = []
            for z in sorted(samples):
                row = []
                normals = []
                for h in ys:
                    high = min(self.belt, self.wing(z)) if z <= self.foot else self.belt
                    y = min(high, max(floor(z), h))
                    row.append(self.side(s, z, y))
                    normals.append(
                        norm(
                            (
                                s,
                                (self.width(z, y - 0.004) - self.width(z, y + 0.004)) / 0.008,
                                (self.width(z - 0.004, y) - self.width(z + 0.004, y)) / 0.008,
                            )
                        )
                    )
                rows.append(row)
                ns.append(normals)
            grid(rows, self.coat, ns=ns)
            # Shadowed lower returns and liners extend into the engine bay.
            for row, other in zip(rows, rows[1:]):
                a, b = row[0], other[0]
                quad(a, b, (s * 0.55, *b[1:]), (s * 0.55, *a[1:]), intake, (0, -1, 0))
            # Stop the inboard liners at the floor or wheel arch. Extending
            # them all the way to the belt would bisect each seat.
            low = [(s * 0.556, r[0][1], r[0][2]) for r in rows]
            high = [(x, max(y + 0.028, 0.708) if z > self.foot else row[-1][1], z)
                    for (x, y, z), row in zip(low, rows)]
            grid([low, high], recess, (s, 0, 0))
        for d, z in [(-1, self.nose), (1, self.tail)]:
            limit = self.wing(z) if d == -1 else self.belt
            surface(
                lambda u, h: (self.width(z, h) * u, h, z),
                [-1, 0, 1],
                [min(limit, max(y, floor(z))) for y in ys],
                self.coat,
                (0, 0, d),
            )

    def fender(self, s, axle):
        # A polygonal crown and two tangential returns follow the real
        # openings. The lip rolls over the face and returns inside the well.
        toy = self.toy
        front = axle == self.front
        crown = (0.894 if front else 0.866) if toy else 0.891
        half = (
            [
                (0.0, 0),
                (0.156, 0.001),
                (0.248, 0.006),
                (0.289, 0.017),
                (0.335, 0.044),
                (0.37, 0.09),
                (0.403, 0.165),
                (0.45, 0.295),
                (0.495, 0.413),
            ]
            if toy
            else [
                (0, 0),
                (0.114, 0.001),
                (0.204, 0.004),
                (0.259, 0.013),
                (0.306, 0.035),
                (0.351, 0.074),
                (0.401, 0.148),
                (0.457, 0.251),
                (0.524, 0.387),
            ]
        )
        path = [
            (axle + a * k, crown - h) for k, seq in [(-1, reversed(half[1:])), (1, half)] for a, h in seq
        ]
        top = 0.118 if toy else 0.082
        rows = []
        for i, (z, y) in enumerate(path):
            z0, y0 = path[max(i - 1, 0)]
            z1, y1 = path[min(i + 1, len(path) - 1)]
            d = hypot(z1 - z0, y1 - y0)
            nz, ny = (y0 - y1) / d, (z1 - z0) / d
            at = lambda x, m: (s * x, y + ny * m, z + nz * m)
            root = self.w(y + ny * top)
            ext = self.flare - (0.012 if toy and not front else 0)
            rows.append(
                [
                    at(root - 0.028, top - 0.004),
                    at(root + 0.006, top),
                    at(root + 0.024, top - 0.004),
                    at(ext - 0.027, top * 0.77),
                    at(ext - 0.008, top * 0.63),
                    at(ext, top * 0.48),
                    at(ext - 0.002, 0.009),
                    at(ext - 0.011, 0.001),
                    at(ext - 0.029, -0.004),
                    at(ext - 0.062, -0.004),
                    at(0.55, -0.006),
                ]
            )
        surface_mat = charcoal if toy else self.coat
        grid(
            rows,
            lambda j, k: ([seal] + [surface_mat] * 6 + [black, intake, recess])[k],
            lambda p: (s * 0.6, p[1] - 0.37, p[2] - axle),
        )
        for edge in [rows[0], rows[-1]]:
            cap(edge, (0, -1, 0), shadow(surface_mat, 0.72))
        # Return the liner past the axle. A through-gap here reads as an
        # empty wheelhouse in a side elevation, particularly in bright themes.
        surface(
            lambda i, t: (s * 0.586, lerp(0.354, path[i][1], t), path[i][0]),
            range(len(path)),
            [0, 1],
            recess,
            (s, 0, 0),
        )
        for edge in [path[0], path[-1]]:
            z, y = edge
            quad(
                (s * 0.58, y, z),
                (s * 0.58, 0.354, z),
                (s * 0.843, 0.395, z),
                (s * 0.843, y, z),
                intake,
                (0, 0, axle - z),
            )
        if toy:
            slab(
                [
                    (s * 0.917, y, z)
                    for z, y in [
                        (axle + 0.463, 0.618),
                        (axle + 0.532, 0.556),
                        (axle + 0.572, 0.243),
                        (axle + 0.535, 0.232),
                    ]
                ],
                (s * 0.262, 0, 0),
                rubber,
            )
        else:
            slab(
                [
                    (s * 0.93, y, z)
                    for z, y in [
                        (axle + 0.461, 0.625),
                        (axle + 0.498, 0.58),
                        (axle + 0.559, 0.361),
                        (axle + 0.505, 0.361),
                    ]
                ],
                (s * 0.217, 0, 0),
                black,
            )
        return [(z, y + 0.013) for z, y in path]

    def cabin(self):
        toy = self.toy
        h = self.gutter
        self.front_plane = curve([(self.belt, self.foot), (h, self.peak)])
        self.tail_plane = curve([(self.belt, self.tail), (h, self.peakrear)])

        def ring(y, a, b, w, r):
            return [(x, y, z) for x, z in rounded(0, (a + b) * 0.5, 2 * w, b - a, r, 6)]

        def out(p):
            x, y, z = p
            return (x, -0.01, (z - self.foot - 1.6) * 0.52)

        # Only the four rounded corners are uninterrupted. Each flat wall
        # is built around the window openings, down to the actual seals.
        radius = 0.055 if toy else 0.08
        rings = [
            ring(y, self.front_plane(y), self.tail_plane(y), self.width(3, y), radius)
            for y in (self.belt, h)
        ]
        for i in range(0, 28, 7):
            grid([row[i:i + 7] for row in rings], self.coat, out)
        foot = ring(self.belt - 0.016, self.foot, self.tail, self.w(self.belt) - 0.018, radius)
        grid([foot, rings[0]], self.coat, out, cyclic=True)
        a, b = self.peak, self.peakrear
        w = self.halfroof
        # A continuous recessed drip rail overhangs the sides and rear glass.
        grid(
            [
                ring(h + dy, a - da, b + db, w + dw, r)
                for dy, da, db, dw, r in [
                    (-0.022, -0.002, -0.006, -0.003, 0.066),
                    (-0.012, 0.037, 0.019, 0.02, 0.062),
                    (-0.001, 0.045, 0.037, 0.029, 0.06),
                    (0.012, 0.037, 0.037, 0.024, 0.062),
                    (0.017, 0.021, 0.022, 0.008, 0.069),
                ]
            ],
            lambda j, i: nickel if toy and j in [1, 2] else black,
            out,
            cyclic=True,
        )
        dome = [
            ring(h + dy, a + pad, b - pad, w - pad, r)
            for dy, pad, r in [
                (0.004, -0.01, 0.067),
                (0.027, 0.005, 0.076),
                (0.046, 0.032, 0.091),
                (0.06, 0.099, 0.098),
                (0.068, 0.164, 0.1),
                (0.072, 0.227, 0.112),
            ]
        ]
        grid(dome, self.coat, Y, cyclic=True)
        lining_ring = ring(h - 0.005, a + 0.004, b - 0.004, w - 0.004, radius)
        if toy:
            cap(dome[-1], Y, self.coat)
            cap(lining_ring, mul(Y, -1), fabric)
        else:
            # The Mercedes sliding glass roof opens through both the roof
            # skin and the headliner. Keep the roof ribs aft of the seal.
            rim = ring(h + 0.072, 2.118, 2.699, 0.517, 0.047)
            inner = [add(p, (0, -0.077, 0)) for p in rim]
            grid([dome[-1], rim], self.coat, Y, cyclic=True)
            grid([lining_ring, inner], lining, mul(Y, -1), cyclic=True)
            grid([rim, inner], gasket, lambda p: sub((0, h, 2.41), p), cyclic=True)
            tube(rim, 0.012, gasket, 6, True)
            cap(rim, Y, glazing(tint))
        for k in range(-3, 4):
            x = k * 0.147
            if not toy and not k:
                continue
            start = a + (0.216 if toy else 0.969)
            end = b - 0.237
            y = h + 0.069 - 0.006 * abs(k) / 3
            # Pressed ribs die into the curved ends, not into the gutter.
            surface(
                lambda u, v: (
                    x + u * 0.026,
                    y + 0.014 * (1 - u * u) * smooth(min(v - start, end - v), 0, 0.072),
                    v,
                ),
                series(-1, 1, 6),
                [start, start + 0.025, start + 0.075, end - 0.075, end - 0.025, end],
                self.coat,
                Y,
            )
        self.furnish()
        for d in sides:
            plane = self.front_plane if d < 0 else self.tail_plane

            def pane(x, y, k=0):
                return (x, y, plane(y) + d * (k + 0.008))

            def glass_end(x0, x1, y0, y1, rad):
                points = rounded((x0 + x1) / 2, (y0 + y1) / 2, x1 - x0, y1 - y0, rad, 5)
                taper = 0.137 if toy else 0.069
                coords = [(x * (1 - taper * span(y, y0, y1)), y, plane(y)) for x, y in points]
                split = toy and d == 1

                def edge(s, y):
                    if split and ((s > 0) == (x1 < 0)):
                        x = lerp(-0.117, -0.104, span(y, self.belt, h))
                    else:
                        x = s * (self.width(3, y) - radius)
                    return (x, y, plane(y))

                corners = [edge(1, h), edge(-1, h), edge(-1, self.belt), edge(1, self.belt)]
                slope = abs(plane(self.gutter) - plane(self.belt)) / (self.gutter - self.belt)
                self.opening(corners, coords, (0, slope, d), smoke if d == -1 else tint)

            if toy and d == 1:
                glass_end(-0.721, -0.144, 1.298, 1.807, 0.031)
                glass_end(-0.09, 0.721, 1.298, 1.807, 0.031)
            else:
                glass_end(-0.74, 0.74, 1.279 if toy else 1.275, h - 0.051, 0.057)
            if d < 0:
                for s in sides:
                    tube(
                        [
                            pane(s * 0.48, 1.258, 0.014),
                            pane(s * 0.366, 1.315, 0.021),
                            pane(s * 0.266, 1.321, 0.021),
                        ],
                        0.012,
                        black,
                    )
                    tube(
                        [pane(s * 0.26 + t, 1.317 + t * s * 0.082, 0.026) for t in [-0.232, 0, 0.232]],
                        0.009,
                        black,
                    )
            else:
                tube(
                    [pane(0.316, 1.259, 0.02), pane(0.223, 1.325, 0.024), pane(0.011, 1.361, 0.027)],
                    0.012,
                    black,
                )
                tube([pane(t, 1.367 - t * 0.13, 0.034) for t in [-0.18, 0.201]], 0.01, black)
                rounded_panel(pane(0, h - 0.049, 0.027), 0.537, 0.043, 0.018, stop, black, 0.009)
        pillars = [(self.foot + radius, a + radius)]
        if toy:
            pillars += [(2.48, 2.48), (3.417, 3.348)]
            panes = [
                (1.566, 2.424, 1.901, 2.409, 1.286, 1.821, 0.019, sideglass),
                (2.542, 3.319, 2.551, 3.241, 1.286, 1.821, 0.012, sideglass),
                (3.527, 4.417, 3.435, 4.242, 1.292, 1.825, 0.077, tint),
            ]
        else:
            pillars += [(2.59, 2.59), (3.471, 3.436)]
            panes = [
                (1.654, 2.469, 1.98, 2.474, 1.307, 1.806, 0.071, sideglass),
                (2.727, 3.371, 2.728, 3.337, 1.307, 1.806, 0.065, tint),
                (3.59, 4.372, 3.537, 4.29, 1.307, 1.806, 0.067, tint),
            ]
        pillars.append((self.tail - radius, b - radius))
        for s in sides:
            self.line(s, [(self.foot + 0.043, self.belt), (a + 0.039, h - 0.013)], 0.013, black)
            for (p0, p1), (q0, q1), pane in zip(pillars, pillars[1:], panes):
                corners = [self.side(s, z, y) for z, y in [
                    (p0, self.belt), (q0, self.belt), (q1, h), (p1, h)
                ]]
                self.window(s, corners, *pane)
            if toy:
                self.line(s, [(2.992, 1.281), (2.994, 1.824)], 0.012, gasket, 0.018)
            else:
                self.line(s, [(4.427, 1.323), (4.342, 1.763)], 0.021, black, 0.001)
                self.line(s, [(4.427, 1.344), (4.352, 1.744)], 0.006, carbon, 0.021)

    def window(self, s, wall, left, right, left_top, right_top, base, top, r, color):
        rim = soften([(left, base, r), (right, base, r), (right_top, top, r), (left_top, top, r)])
        points = [self.side(s, z, y) for z, y in rim]
        slope = (self.w(self.belt) - self.halfroof) / (self.gutter - self.belt)
        self.opening(wall, points, (s, slope, 0), color)
        tube([self.side(s, z, y, 0.021) for z, y in rim], 0.005, carbon, 5, True)

    def opening(self, corners, rim, normal, color):
        # Each rounded quarter of the cutout fans out to one panel corner.
        # Give the exposed returns depth and line the inside of the pillars.
        axis = norm(normal)
        wall = [p for p in corners for _ in range(len(rim) // 4)]
        offset = mul(axis, -0.024)
        for i, p in enumerate(rim):
            face = (wall[i - 1], wall[i], p, rim[i - 1])
            quad(*face, self.coat, axis)
            quad(*(add(v, offset) for v in face), lining, mul(axis, -1))
            quad(rim[i - 1], p, add(p, offset), add(rim[i - 1], offset), gasket)
        seal_line = [add(p, mul(axis, 0.007)) for p in rim]
        tube(seal_line, 0.015, gasket, 7, True)
        crowned_pane(seal_line, axis, color)

    def furnish(self):
        toy = self.toy
        front, rear = (2.31, 3.193) if toy else (2.395, 3.315)
        width = 0.733 if toy else 0.765
        belt = 1.286 if toy else 1.307
        roof = self.gutter - 0.011
        start = self.front_plane(1.295) + 0.019
        interior(start, self.peak, front, belt, roof, rear, width, "truck" if toy else "luxury")

        # Footwells and the raised cargo floor above the live rear axle.
        end = self.tail - 0.045
        box((0, 0.673, (start + end) / 2), (width * 2.06, 0.08, end - start), lining)
        box((0, 0.945, start), (width * 2.02, 0.49, 0.101), lining)
        box((0, 0.886, (rear + end) / 2), (width * 1.96, 0.366, end - rear), lining, 0.032)
        box((0, 1.12, end - 0.02), (width * 2.04, 0.211, 0.037), lining)
        for s in sides:
            for z in [front, rear]:
                box((s * width * 0.508, 0.825, z - 0.202), (0.406, 0.244, 0.346), lining, 0.036)
            # Each inner door card ends at its own jamb. The aft pair step
            # up over the wheel arches alongside the rear seat cushions.
            cards = ([(1.551, 2.397, 2.397), (2.498, 3.36, 2.852)] if toy else
                     [(1.624, 2.529, 2.529), (2.652, 3.367, 3.063)])
            x = 0.767 if toy else 0.796
            for a, b, low in cards:
                outline = [(a, 0.629), (low, 0.629)]
                if low < b:
                    outline += [(low + 0.17, 0.975), (b, 1.014)]
                outline += [(b, belt - 0.049), (a, belt - 0.049)]
                slab([(s * x, y, z) for z, y in outline], (-s * 0.038, 0, 0), lining)
                arm = (a + b) / 2
                box((s * (x - 0.018), 1.051, arm), (0.058, 0.068, 0.463), fabric, 0.026, 0)
                box((s * (x - 0.011), 1.168, arm - 0.142),
                    (0.029, 0.036, 0.135), graphite if toy else nickel, 0.015, 0)
            # Solid trim below the rear quarter glass, clear of the wheel well.
            box((s * (width - 0.02), 1.099, (rear + end) / 2 + 0.126),
                (0.088, 0.265, end - rear - 0.246), fabric, 0.031, 0)
            # Front grab handles follow the A-pillars inside the glass.
            grip = []
            for y, inset in [(1.394, 0), (1.421, 0.042), (1.655, 0.042), (1.682, 0)]:
                grip.append(self.side(s, self.front_plane(y) + 0.085, y, -0.035 - inset))
            tube(grip, 0.013, fabric if toy else lining, 8)
            # Roof visors folded up. The central mirror is on a short stalk.
            box((s * 0.363, roof - 0.021, self.peak + 0.113),
                (0.418, 0.038, 0.184), fabric if toy else lining, 0.027)
        rod((0, roof + 0.003, self.peak + 0.018), (0, roof - 0.088, self.peak + 0.014), 0.014, black)

        if toy:
            # LC76 has an exposed ribbed load mat behind the rear bench.
            for i in range(-5, 6):
                box((i * 0.108, 1.073, (rear + end) / 2 + 0.067),
                    (0.053, 0.009, end - rear - 0.241), rubber, 0.018)
        else:
            # Retractable luggage shade and a satin handle in the Mercedes.
            z = rear + 0.145
            box((0, 1.228, (z + end) / 2), (1.418, 0.027, end - z - 0.091), fabric, 0.038)
            rod((-0.715, 1.235, z), (0.715, 1.235, z), 0.036, lining)
            box((0, 1.244, end - 0.122), (0.146, 0.008, 0.049), lining, 0.014)
            dash = front - 0.583
            box((-0.208, belt + 0.014, dash + 0.034), (0.765, 0.163, 0.041), black, 0.025, 2)
            box((-0.208, belt + 0.014, dash + 0.056), (0.722, 0.137, 0.008),
                paint("1c2736", 127, 56), 0.015, 2)
            tube([(0.275, belt - 0.019, dash), (0.296, belt - 0.019, dash + 0.076),
                  (0.567, belt - 0.019, dash + 0.076), (0.589, belt - 0.019, dash)], 0.02, graphite, 8)

    def bonnet(self):
        toy = self.toy
        knots = (
            [
                (self.nose, 1.142, 1.123, 0.797),
                (0.197, 1.191, 1.16, 0.821),
                (0.33, 1.226, 1.178, 0.838),
                (0.862, 1.296, 1.187, 0.836),
                (1.204, 1.346, 1.192, 0.831),
                (1.273, 1.34, 1.193, 0.829),
                (1.315, 1.289, 1.195, 0.828),
                (1.39, 1.227, 1.206, 0.825),
                (1.451, 1.228, 1.221, 0.812),
            ]
            if toy
            else [
                (self.nose, 1.118, 1.097, 0.828),
                (0.195, 1.15, 1.116, 0.847),
                (0.319, 1.19, 1.135, 0.865),
                (0.479, 1.22, 1.15, 0.867),
                (1.101, 1.286, 1.19, 0.865),
                (1.39, 1.302, 1.21, 0.859),
                (1.45, 1.257, 1.212, 0.858),
                (1.528, 1.253, 1.249, 0.854),
            ]
        )
        center, wing, edge = profiles(knots)
        self.wing = wing

        def deck(x, z):
            c, b, w = center(z), wing(z), edge(z)
            u = abs(x) / w
            return (
                x,
                c
                - 0.013 * u * u
                - (c - b - 0.026) * smooth(u, 0.636, 0.866)
                - 0.013 * smooth(u, 0.921, 1),
                z,
            )

        zz = sorted(set(series(knots[0][0], knots[-1][0], 32) + [p[0] for p in knots]))
        # Shoulder wraps the leading corners, raised central pressing falls
        # away towards a separate flat shelf above each front wheel.
        grid([[deck(u * edge(z), z) for u in series(-1, 1, 48)] for z in zz], self.coat, Y)
        for s in sides:
            border = []
            for z in zz:
                endpoint = deck(s * edge(z), z)
                y = min(self.belt, wing(z))
                lower = self.side(s, z, y - 0.018)
                mid = blend(lower, endpoint, 0.54)
                border.append([lower, add(mid, (s * 0.005, 0.004, 0)), endpoint])
            grid(border, self.coat, (s, 0.25, 0))
            # Low, rounded front quarter panel returns into the grille.
            lip = deck(s * edge(self.nose), self.nose)
            lower = self.side(s, self.nose, wing(self.nose) - 0.018)
            tri(lip, lower, (0, center(self.nose), self.nose), self.coat, (0, 0, -1))
            tube([deck(s * edge(z) * 0.815, z) for z in zz[:-2]], 0.006, black)
            # Round the leading edge down to the headlight recess.
            curves = [deck(s * edge(self.nose) * u, self.nose) for u in series(0, 1, 16)]
            grid(
                [
                    curves,
                    [(x, y - 0.026, z - 0.01) for x, y, z in curves],
                    [(x, y - 0.044, z) for x, y, z in curves],
                ],
                self.coat,
                (0, 0.6, -1),
            )
            if toy:
                tube([deck(s * (0.446 + 0.053 * z), z) for z in zz[3:-8]], 0.008, self.coat)
            else:
                box((s * 0.768, 1.163, 0.321), (0.141, 0.063, 0.17), black, 0.041)
                oval((s * 0.768, 1.189, 0.321), (0.068, 0.047, 0.081), clear, 16)
                box((s * 0.768, 1.197, 0.253), (0.097, 0.016, 0.018), indicator, 0.007, 2)
                for k in range(3):
                    tube(
                        [deck(s * (0.11 + 0.45 * u), 1.31 + 0.019 * k) for u in series(0, 1, 12)],
                        0.005,
                        black,
                    )

    def doors(self, s):
        toy = self.toy
        if toy:
            seams = [
                [
                    (1.507, 1.25),
                    (1.47, 0.73),
                    (1.534, 0.543),
                    (2.453, 0.543),
                    (2.423, 0.72),
                    (2.473, 1.284),
                    (2.48, 1.85),
                ],
                [
                    (2.453, 0.543),
                    (2.891, 0.543),
                    (3.067, 0.926),
                    (3.43, 0.973),
                    (3.417, 1.275),
                    (3.348, 1.849),
                ],
                [(1.483, 1.23), (1.845, 1.849), (3.348, 1.849)],
            ]
            for z in [2.251, 3.242]:
                p = self.side(s, z, 1.068, 0.011)
                box(p, (0.027, 0.058, 0.165), gasket, 0.012, 0)
                box(add(p, (s * 0.014, 0.011, 0)), (0.019, 0.028, 0.157), chrome, 0.009, 0)
            rod(self.side(s, 2.189, 1.162), self.side(s, 2.189, 1.162, 0.014), 0.016, chrome)
            # Recessed rear cabin vent and filler on the left quarter.
            box(self.side(s, 4.098, 1.069, 0.016), (0.039, 0.099, 0.25), charcoal, 0.015, 0)
            for k in range(3):
                for i in range(-1, 2):
                    box(
                        self.side(s, 4.098 + i * 0.073, 1.047 + 0.023 * k, 0.036),
                        (0.012, 0.012, 0.059),
                        recess,
                    )
            if s == -1:
                self.line(s, rounded(4.128, 0.896, 0.196, 0.182, 0.026) + [(4.226, 0.961)])
                rod(self.side(s, 4.181, 0.906), self.side(s, 4.181, 0.906, 0.012), 0.013, chrome)
            box(self.side(s, 1.244, 0.961, 0.011), (0.033, 0.064, 0.089), indicator, 0.014, 0)
            tube([self.side(s, z, 1.176, 0.003) for z in [0.21, 0.389, 0.812, 1.275, 1.478]], 0.005, seal)
        else:
            seams = [
                soften(
                    [
                        (1.58, 0.556, 0.08),
                        (2.574, 0.556, 0.064),
                        (2.574, 1.86, 0.074),
                        (1.907, 1.86, 0.068),
                        (1.58, 1.294, 0.047),
                    ]
                ),
                soften(
                    [
                        (2.605, 0.556, 0.083),
                        (3.111, 0.556, 0.067),
                        (3.454, 0.981, 0.062),
                        (3.414, 1.866, 0.084),
                        (2.605, 1.866, 0.083),
                    ]
                ),
            ]
            for q in seams:
                q.append(q[0])
            seams.append([(1.435, 1.206), (1.201, 0.853)])
            for z in [1.579, 2.609]:
                for y in [0.768, 1.126]:
                    p = self.side(s, z, y, 0.012)
                    box(p, (0.043, 0.08, 0.063), self.coat, 0.014, 0)
                    rod(add(p, (s * 0.026, -0.036, 0)), add(p, (s * 0.026, 0.036, 0)), 0.014, self.coat)
            # Broken mouldings leave gaps for the hinge, lock and handle.
            for a, b in [(0.293, 1.329), (1.623, 2.282), (2.669, 3.193), (3.526, 4.383)]:
                z = (a + b) * 0.5
                box(self.side(s, z, 1.027, 0.013), (0.033, 0.043, b - a), jet, 0.013, 0)
                box(self.side(s, z, 1.028, 0.031), (0.009, 0.009, b - a - 0.028), graphite)
            for z, mat in [(0.452, indicator), (4.214, red)]:
                box(self.side(s, z, 1.028, 0.038), (0.008, 0.015, 0.254), mat, 0.007, 0)
            for z in [2.43, 3.321]:
                p = self.side(s, z, 1.027, 0.028)
                oval(add(p, (-s * 0.026, 0, 0)), (0.015, 0.05, 0.058), shadow(self.coat, 0.46))
                box(p, (0.053, 0.046, 0.202), black, 0.011, 0)
                rod(add(p, (0, 0, 0.072)), add(p, (s * 0.031, 0, 0.072)), 0.013, chrome)
            box(self.side(s, 1.473, 1.021, 0.009), (0.022, 0.035, 0.113), jet, 0.01, 0)
            box(self.side(s, 1.471, 0.94, 0.006), (0.013, 0.019, 0.082), nickel)
            if s == 1:
                pts = rounded(3.877, 1.149, 0.276, 0.144, 0.034, 5)
                self.line(s, pts + [pts[0]], 0.004)
        for points in seams:
            self.line(s, points, 0.0046, seal)

    def mirror(self, s):
        if self.toy:
            p = (s * 0.981, 1.359, 1.715)
            base = self.side(s, 1.737, 1.249, 0.013)
            box(base, (0.071, 0.092, 0.121), black, 0.017, 0)
            tube(
                [base, (s * 0.903, 1.241, 1.724), (s * 0.948, 1.263, 1.73), (s * 0.95, 1.348, 1.727)],
                0.023,
                seal,
                10,
            )
            box(p, (0.142, 0.18, 0.083), black, 0.022, 2)
            rounded_panel(add(p, (0, 0, 0.043)), 0.133, 0.171, 0.023, clear, carbon, 0.009)
        else:
            base = self.side(s, 1.726, 1.274, 0.017)
            box(base, (0.062, 0.087, 0.134), black, 0.022, 0)
            tube([base, (s * 0.924, 1.3, 1.731), (s * 0.955, 1.378, 1.725)], 0.029, jet, 12)
            p = (s * 0.976, 1.394, 1.741)
            oval(p, (0.123, 0.077, 0.081), jet, 24, 12)
            oval(add(p, (0, 0.022, 0)), (0.125, 0.066, 0.079), self.coat, 24, 10)
            tube(
                [
                    (p[0] + s * 0.121 * sin(a), 1.401 + 0.015 * sin(a), 1.739 - 0.081 * cos(a))
                    for a in series(-0.35, 1.66, 12)
                ],
                0.009,
                pearl,
                6,
            )
            rounded_panel(add(p, (0, 0.001, 0.076)), 0.206, 0.115, 0.049, clear, black, 0.012)

    def sill_plate(self, s):
        a, b = self.front + 0.499, self.rear - 0.492
        z = (a + b) * 0.5
        w = b - a
        box((0.808 * s, 0.472, z), (0.096, 0.12, w), black if not self.toy else self.coat, 0.019, 0)
        if self.toy:
            box((0.852 * s, 0.476, z), (0.146, 0.051, w - 0.023), nickel, 0.013)
            box((0.922 * s, 0.479, z), (0.016, 0.039, w - 0.029), alloy)
            for x in [0.817, 0.849, 0.881, 0.913]:
                box((s * x, 0.504, z), (0.013, 0.009, w - 0.057), carbon)
            for k in sides:
                box((s * 0.858, 0.476, z + k * (w / 2 - 0.059)), (0.158, 0.064, 0.104), black, 0.018)
        else:
            box((0.875 * s, 0.446, z), (0.184, 0.061, w), jet, 0.017)
            box((0.896 * s, 0.394, z), (0.134, 0.043, w - 0.032), carbon, 0.019)
            rod((0.958 * s, 0.404, a), (0.958 * s, 0.404, b), 0.024, nickel, 16)
            rod((0.939 * s, 0.37, a + 0.036), (0.939 * s, 0.37, b - 0.036), 0.011, steel, 12)
            for x in [0.896, 0.92, 0.944]:
                box((s * x, 0.478, z), (0.01, 0.008, w - 0.039), graphite)
            for k in [2.828, 2.978]:
                tube(
                    [(0.489 * s, 0.335, k - 0.179), (0.611 * s, 0.288, k), (0.904 * s, 0.284, k)],
                    0.053,
                    steel,
                    12,
                )
                # Tip is oval in the side elevation and has a hollow return.
                profile = [
                    (0.865, 0.062),
                    (0.943, 0.07),
                    (0.978, 0.068),
                    (0.982, 0.065),
                    (0.979, 0.058),
                    (0.928, 0.052),
                    (0.912, 0.003),
                ]
                rows = [
                    [(s * x, 0.284 + 0.68 * r * sin(t), k + r * cos(t)) for t in series(0, tau, 22)[:-1]]
                    for x, r in profile
                ]
                grid(
                    rows,
                    lambda j, i: [steel, nickel, chrome, chrome, intake, recess][j],
                    lambda p: (s * 0.2, p[1] - 0.284, p[2] - k),
                    True,
                )

    def snorkel(self):
        # The raised intake on the right wing feeds a conical pre-cleaner.
        # Its broad rectangular foot necks down alongside the A-pillar.
        p = [
            (0.532, 1.123, 0.02),
            (0.617, 1.228, 0.044),
            (1.322, 1.248, 0.064),
            (1.462, 1.32, 0.014),
            (1.475, 1.121, 0.019),
            (1.421, 1.08, 0.025),
            (1.281, 1.124, 0.031),
            (0.597, 1.098, 0.023),
        ]
        slab([(0.922, y, z) for z, y in soften(p)], (0.134, 0, 0), charcoal, black)
        tube([(0.924, 1.117, 0.605), (0.924, 1.14, 1.275), (0.924, 1.108, 1.423)], 0.007, black)
        tube(
            [
                (0.842, 1.169, 0.651),
                (0.864, 1.164, 1.283),
                (0.864, 1.176, 1.359),
                (0.86, 1.224, 1.411),
                (0.825, 1.428, 1.535),
                (0.782, 1.672, 1.691),
                (0.754, 1.79, 1.752),
                (0.748, 1.828, 1.761),
                (0.748, 1.895, 1.761),
            ],
            0.065,
            black,
            20,
        )
        for z in [0.652, 1.352, 1.418]:
            rod((0.914, 1.177, z), (0.931, 1.177, z), 0.016, seal, 9)
        for i in range(3):
            tube([(0.929, 1.146, 0.673 + 0.036 * i), (0.929, 1.204, 0.706 + 0.036 * i)], 0.008, gasket)
        lathe(
            (0.748, 1.84, 1.761),
            Y,
            [
                (0, 0.074),
                (0.02, 0.074),
                (0.032, 0.086),
                (0.063, 0.086),
                (0.065, 0.108),
                (0.076, 0.108),
                (0.079, 0.097),
                (0.151, 0.062),
                (0.166, 0.054),
                (0.169, 0),
            ],
            [charcoal, black, carbon, seal, black, black, charcoal, black, carbon],
            26,
        )
        for a in series(0, tau, 20)[:-1]:
            rod(
                (0.748 + 0.086 * cos(a), 1.875, 1.761 + 0.086 * sin(a)),
                (0.748 + 0.086 * cos(a), 1.901, 1.761 + 0.086 * sin(a)),
                0.004,
                gasket,
                4,
            )

    def lamp(self, s):
        toy = self.toy
        p = (s * (0.621 if toy else 0.694), 0.936 if toy else 0.952, 0.133 if toy else 0.119)
        axis = (0, 0, -1)
        radius = 0.135 if toy else 0.144
        lathe(
            p,
            axis,
            [
                (-0.031, radius),
                (-0.002, radius),
                (0.01, radius - 0.006),
                (0.014, 0.122),
                (0.018, 0.113),
                (0.018, 0.101),
                (0.018, 0.096),
                (0.01, 0.091),
                (0.006, 0.078),
                (0.007, 0.062),
                (0.012, 0.049),
                (0.017, 0.041),
                (0.025, 0.027),
                (0.029, 0),
            ],
            [black, steel, chrome, graphite, led, white, steel, jet, carbon, steel, chrome, clear, tint],
            36,
        )
        if toy:
            for a in series(0, tau, 12)[:-1]:
                tube(
                    [add(p, (0.106 * sin(a + t), 0.106 * cos(a + t), -0.02)) for t in [-0.159, 0.158]],
                    0.01,
                    led,
                    6,
                )
        else:
            box(add(p, (0, 0.003, -0.026)), (0.175, 0.021, 0.011), clear, 0.006, 2)
            tube([add(p, (u, 0.009, -0.039)) for u in [-0.068, 0.068]], 0.004, pearl)

    def lc_front(self):
        # Central grille, three rows of diagonal expanded mesh behind the text.
        rounded_panel((0, 0.93, 0.143), 1.543, 0.366, 0.067, black, jet, 0.019, -1)
        rounded_panel((0, 0.932, 0.12), 0.964, 0.327, 0.039, recess, carbon, 0.015, -1)
        for s in sides:
            for k in range(-5, 6):
                x0 = k * 0.11
                a = max(-0.133, (-0.454 - x0 * s) / 1.066)
                b = min(0.133, (0.454 - x0 * s) / 1.066)
                if a < b:
                    tube([(x0 + s * t * 1.066, 0.932 + t, 0.107) for t in [a, b]], 0.007, charcoal)
            self.lamp(s)
            # Bold amber wraparound indicators on the outer front corners.
            box((s * 0.823, 1.021, 0.239), (0.074, 0.141, 0.15), gasket, 0.012)
            box((s * 0.828, 1.026, 0.24), (0.078, 0.113, 0.124), indicator, 0.012)
            for z in [0.206, 0.232, 0.258, 0.284]:
                box((s * 0.868, 1.025, z), (0.004, 0.098, 0.005), amber)
            box((s * 0.801, 0.536, 0.189), (0.264, 0.259, 0.321), black, 0.036)
            box((s * 0.794, 0.558, 0.029), (0.207, 0.191, 0.043), charcoal, 0.019, 2)
            lathe(
                (s * 0.804, 0.592, 0.009),
                (0, 0, -1),
                [(0, 0.04), (0.01, 0.04), (0.011, 0.029), (0.014, 0)],
                [carbon, steel, clear],
                16,
            )
            box((0.817 * s, 0.963, 0.305), (0.063, 0.201, 0.123), self.coat, 0.019, 0)
            rounded_panel((s * 0.832, 1.023, 0.155), 0.067, 0.139, 0.009, indicator, black, 0.008, -1)
            for y in [0.98, 1.004, 1.028, 1.052]:
                box((s * 0.832, y, 0.145), (0.047, 0.004, 0.006), amber)
            tube(
                [(s * 0.81, 1.093, 0.165), (s * 0.824, 0.975, 0.166), (s * 0.844, 0.95, 0.251)],
                0.01,
                gasket,
            )
            box((s * 0.725, 0.588, 0.014), (0.033, 0.204, 0.043), gasket, 0.01, 2)
        # Recessed die-cut letters on the black surround.
        for i, ch in enumerate("TOYOTA"):
            x = (i - 2.5) * 0.084
            glyph = {
                "T": [[(-0.033, 0.036), (0.033, 0.036)], [(0, 0.035), (0, -0.035)]],
                "O": [rounded(0, 0, 0.061, 0.071, 0.016) + [(0.03, 0.019)]],
                "Y": [[(-0.032, 0.036), (0, -0.003), (0.032, 0.036)], [(0, 0), (0, -0.035)]],
                "A": [
                    [(-0.035, -0.036), (0, 0.037), (0.035, -0.036)],
                    [(-0.021, -0.014), (0.021, -0.014)],
                ],
            }
            for points in glyph[ch]:
                tube([(-x - dx, 0.929 + dy, 0.079) for dx, dy in points], 0.008, pearl, 6)
        box((0, 1.126, 0.153), (0.721, 0.047, 0.048), jet, 0.009, 2)
        box((0, 1.126, 0.127), (0.674, 0.011, 0.011), steel)
        for x in [-0.279, 0, 0.279]:
            rounded_panel((x, 0.721, 0.148), 0.265, 0.042, 0.005, recess, jet, 0.004, -1)
        box((0, 0.532, 0.136), (1.406, 0.253, 0.251), chrome, 0.036)
        box((0, 0.639, 0.129), (1.397, 0.022, 0.241), alloy, 0.013)
        box((0, 0.467, 0.02), (1.424, 0.031, 0.042), steel, 0.012)
        for k in range(9):
            box((0, 0.656, 0.049 + k * 0.014), (1.335, 0.007, 0.004), steel)
        plate((0, 0.534, -0.006), -1, 0.368)
        box((0, 0.381, 0.247), (0.728, 0.078, 0.304), graphite, 0.024)

    def amg_front(self):
        for s in sides:
            rounded_panel((s * 0.69, 0.958, 0.142), 0.34, 0.353, 0.054, self.coat, self.coat, 0.023, -1)
            self.lamp(s)
        rounded_panel((0, 0.945, 0.125), 1.096, 0.361, 0.056, recess, nickel, 0.013, -1)
        for x in series(-0.466, 0.466, 13):
            z = 0.089 + 0.026 * (x / 0.47) ** 2
            box((x, 0.946, z), (0.025, 0.312, 0.046), jet, 0.009)
            box((x, 0.946, z - 0.023), (0.012, 0.307, 0.009), nickel, 0.004, 2)
        star((0, 0.945, 0.048), (0, 0, -1), 0.141)
        # Painted front bumper with separate scoops, splitter and protective hoop.
        bumper(0.0, 0.394, 0.722, 0.962, self.coat, False)
        rounded_panel((0, 0.512, 0.006), 1.004, 0.213, 0.03, recess, black, 0.013, -1)
        for y in series(0.43, 0.58, 5):
            box((0, y, -0.004), (0.96, 0.009, 0.012), charcoal)
        for s in sides:
            rounded_panel((s * 0.72, 0.552, -0.008), 0.337, 0.221, 0.067, recess, nickel, 0.018, -1)
            for x in [0.625, 0.695, 0.765, 0.833]:
                box((s * x, 0.547, -0.021), (0.018, 0.158, 0.023), graphite, 0.006)
            box((s * 0.48, 0.521, -0.031), (0.064, 0.281, 0.084), graphite, 0.013, 2)
            tube(
                [
                    (s * 0.48, 0.401, -0.041),
                    (s * 0.749, 0.402, -0.046),
                    (s * 0.869, 0.426, -0.037),
                    (s * 0.912, 0.474, -0.021),
                    (s * 0.914, 0.616, -0.021),
                    (s * 0.869, 0.651, -0.042),
                ],
                0.019,
                nickel,
                10,
            )
            tube(
                [
                    (s * 0.47, 0.651, 0.006),
                    (s * 0.578, 0.665, -0.04),
                    (s * 0.812, 0.664, -0.053),
                    (s * 0.89, 0.64, -0.036),
                    (s * 0.925, 0.62, 0.045),
                    (s * 0.936, 0.632, 0.138),
                ],
                0.023,
                nickel,
                10,
            )
        tube([(-0.593, 0.688, -0.024), (0, 0.698, -0.058), (0.593, 0.688, -0.024)], 0.024, nickel, 12)
        box((0, 0.384, 0.167), (1.747, 0.051, 0.242), carbon, 0.025)
        box((0, 0.354, 0.064), (0.748, 0.022, 0.074), steel, 0.009)
        plate((0, 0.509, -0.029), -1, 0.447)

    def lc_tail(self):
        z = self.tail
        # Both asymmetrical barn doors follow the same pressed belt recess.
        box((0, 0.963, z + 0.008), (1.528, 0.568, 0.021), self.coat, 0.015, 2)
        box((0, 1.076, z + 0.021), (1.492, 0.091, 0.012), shadow(self.coat, 0.86))
        for x in [-0.761, -0.119, 0.761]:
            tube(
                [
                    (x, 0.672, z + 0.021),
                    (x, 1.19, z + 0.023),
                    (x, 1.25, self.tail_plane(1.25) + 0.013),
                    (x * 0.89, 1.85, self.tail_plane(1.85) + 0.011),
                ],
                0.006,
                gasket,
            )
        box((-0.328, 1.152, z + 0.041), (0.172, 0.033, 0.026), chrome, 0.01, 2)
        rounded_panel((-0.422, 0.99, z + 0.053), 0.428, 0.084, 0.013, black)
        plate((-0.423, 0.861, z + 0.054), 1, 0.38)
        # Oval emblem and tailgate hardware on the smaller barn door.
        for cx, cy, w, h in [
            (-0.569, 1.167, 0.052, 0.033),
            (-0.569, 1.168, 0.013, 0.028),
            (-0.569, 1.179, 0.035, 0.01),
        ]:
            tube(
                [(cx + w * sin(t), cy + h * cos(t), z + 0.047) for t in series(0, tau, 22)],
                0.0045,
                chrome,
            )
        badges(-0.637, 1.063, z + 0.032, "GXL", 0.029)
        rod((-0.298, 1.074, z + 0.029), (-0.298, 1.074, z + 0.043), 0.015, nickel, 10)
        # Exposed mounting arm and full matching off-road spare.
        box((0.305, 1.121, z + 0.061), (0.476, 0.217, 0.138), black, 0.043, 2)
        offroad_wheel((0.328, 1.114, z + 0.221), Z, spare=True)
        for s in sides:
            for y in [0.78, 1.16]:
                box((s * 0.756, y, z + 0.03), (0.043, 0.061, 0.041), jet, 0.008)
                rod((s * 0.753, y - 0.035, z + 0.052), (s * 0.753, y + 0.035, z + 0.052), 0.01, graphite)
            # Tall wraparound stop cluster with separate lower turn signals.
            box((0.824 * s, 0.877, z - 0.039), (0.098, 0.369, 0.135), carbon, 0.033)
            for y, h, mat in [(0.741, 0.076, clear), (0.825, 0.082, red), (0.97, 0.187, burgundy)]:
                box((0.828 * s, y, z - 0.017), (0.115, h, 0.143), mat, 0.023)
            rounded_panel((0.835 * s, 0.975, z + 0.058), 0.099, 0.137, 0.016, red, burgundy, 0.009)
            box((s * 0.63, 0.585, 4.523), (0.601, 0.165, 0.404), charcoal, 0.044)
            box((s * 0.733, 0.554, 4.362), (0.351, 0.215, 0.57), charcoal, 0.061)
            box((s * 0.743, 0.453, 4.369), (0.296, 0.112, 0.44), black, 0.028)
            box((s * 0.555, 0.584, 4.668), (0.429, 0.157, 0.128), chrome, 0.013)
            rounded_panel((s * 0.648, 0.586, 4.738), 0.244, 0.104, 0.015, black)
            box((s * 0.691, 0.59, 4.746), (0.079, 0.071, 0.013), indicator, 0.007, 2)
            box((s * 0.59, 0.59, 4.746), (0.114, 0.071, 0.013), red, 0.007, 2)
            lathe(
                (s * 0.851, 0.59, 4.73),
                Z,
                [(0, 0.044), (0.007, 0.044), (0.01, 0.031), (0.013, 0)],
                [black, steel, red],
                18,
            )
            box((s * 0.764, 0.449, 4.433), (0.19, 0.132, 0.229), rubber, 0.019)
        box((0, 0.59, 4.578), (0.757, 0.146, 0.19), black, 0.014)
        box((0, 0.52, 4.665), (0.672, 0.026, 0.097), nickel)
        box((0, 0.389, 4.608), (0.093, 0.061, 0.287), carbon, 0.018)
        oval((0, 0.437, 4.735), (0.037, 0.045, 0.037), nickel)

    def amg_tail(self):
        z = self.tail
        box((0, 0.954, z + 0.006), (1.089, 0.51, 0.038), self.coat, 0.028, 2)
        for s in sides:
            tube(
                [
                    (s * 0.55, 0.703, z + 0.026),
                    (s * 0.55, 1.207, z + 0.027),
                    (s * 0.751, 1.262, self.tail_plane(1.262) + 0.006),
                    (s * 0.703, 1.861, self.tail_plane(1.861) + 0.006),
                ],
                0.005,
                black,
            )
            x = s * 0.698
            rounded_panel((x, 0.791, z + 0.024), 0.31, 0.119, 0.024, burgundy, jet, 0.012)
            tube(
                [(u, v, z + 0.037) for u, v in rounded(x, 0.79, 0.263, 0.077, 0.022, 5)],
                0.011,
                red,
                6,
                True,
            )
            rounded_panel((x, 0.79, z + 0.045), 0.215, 0.034, 0.013, clear, burgundy, 0.007)
            box((s * 0.851, 0.796, z - 0.035), (0.021, 0.107, 0.079), burgundy, 0.013, 0)
        box((0.445, 1.036, z + 0.036), (0.192, 0.049, 0.043), jet, 0.008, 2)
        rod((0.493, 1.035, z + 0.056), (0.493, 1.035, z + 0.065), 0.012, alloy)
        for y in [0.785, 1.165]:
            box((-0.543, y, z + 0.038), (0.096, 0.071, 0.048), jet, 0.008, 2)
        badges(-0.76, 1.023, z + 0.026, "//AMG", 0.029)
        badges(0.589, 1.023, z + 0.026, "G63", 0.039)
        # The spare has a rolled metal band, a body-colour convex face and
        # a single dark bar from the emblem out to the right of the cover.
        p = (0, 1.17, z)
        lathe(
            p,
            Z,
            [
                (0.008, 0.245),
                (0.041, 0.35),
                (0.053, 0.389),
                (0.065, 0.408),
                (0.088, 0.413),
                (0.249, 0.413),
                (0.262, 0.412),
                (0.269, 0.413),
                (0.278, 0.399),
                (0.302, 0.392),
                (0.325, 0.373),
                (0.334, 0.351),
                (0.338, 0.341),
                (0.341, 0.214),
                (0.342, 0),
            ],
            [
                black,
                jet,
                nickel,
                chrome,
                graphite,
                alloy,
                chrome,
                jet,
                self.coat,
                self.coat,
                self.coat,
                self.coat,
                self.coat,
                self.coat,
            ],
            56,
        )
        rounded_panel((0.128, 1.17, z + 0.347), 0.396, 0.146, 0.018, jet, black, 0.008)
        star((0, 1.17, z + 0.36), Z, 0.076)
        bumper(self.length, 0.356, 0.687, 0.964, self.coat, True)
        box((0, 0.398, self.length - 0.016), (1.141, 0.088, 0.072), charcoal, 0.027, 2)
        rounded_panel(
            (0, 0.5, self.length + 0.002), 0.632, 0.193, 0.019, shadow(self.coat, 0.64), charcoal, 0.016
        )
        plate((0, 0.494, self.length + 0.023), 1, 0.455)
        for s in sides:
            box((0.463 * s, 0.529, self.length - 0.047), (0.069, 0.319, 0.113), jet, 0.012, 2)
            box((0.541 * s, 0.694, self.length - 0.072), (0.219, 0.017, 0.127), black, 0.013)
            rounded_panel((0.73 * s, 0.598, self.length + 0.002), 0.243, 0.053, 0.019, red, seal, 0.009)
            for x in [0.379, 0.742]:
                lathe(
                    (x * s, 0.473, self.length + 0.002),
                    Z,
                    [(0, 0.017), (0.005, 0.017), (0.009, 0.013), (0.009, 0)],
                    [carbon, black, self.coat],
                    10,
                )


def bumper(end, base, top, w, mat, rear):
    # A tapered valance rolls under the vehicle in two stages.
    d = 1 if rear else -1
    rows = []
    for height, offset in [
        (base, 0.086),
        (base + 0.048, 0.033),
        (base + 0.082, 0.012),
        (top - 0.048, 0),
        (top - 0.019, 0.005),
        (top - 0.006, 0.019),
        (top, 0.035),
    ]:
        length = 0.364 - offset
        rows.append(
            [
                (x, height, z)
                for x, z in rounded(
                    0, end - d * (0.364 + offset) * 0.5, 2 * (w - offset), length, 0.095, 6
                )
            ]
        )
    grid(rows, mat, lambda p: (p[0], -0.16, p[2] - (end - d * 0.19)), True)
    cap(rows[-1], Y, mat)
    cap(rows[0], (0, -1, 0), carbon)


def plate(p, d, w):
    rounded_panel(p, w + 0.031, 0.139, 0.014, pearl, gasket, 0.012, d)
    x, y, z = p
    box((x - d * (0.5 * w - 0.017), y, z + d * 0.01), (0.029, 0.11, 0.008), paint("2c4774", 42, 78))
    for k in sides:
        rod(
            (x + k * 0.347 * w, y + 0.041, z),
            (x + k * 0.347 * w, y + 0.041, z + d * 0.014),
            0.006,
            steel,
            6,
        )


def offroad_wheel(origin, axis, spare=False):
    # 16" graphite five-spoke rims, high sidewall and staggered shoulder lugs.
    rubberwall = paint("222428", 7, 177)
    groove = paint("0f1113", 6, 221)
    profile = [
        (-0.132, 0.001),
        (-0.132, 0.327),
        (-0.119, 0.363),
        (-0.098, 0.383),
        (-0.047, 0.383),
        (-0.041, 0.371),
        (-0.031, 0.382),
        (0.027, 0.382),
        (0.033, 0.372),
        (0.041, 0.383),
        (0.098, 0.383),
        (0.12, 0.366),
        (0.133, 0.339),
        (0.135, 0.302),
        (0.131, 0.292),
        (0.132, 0.223),
        (0.127, 0.21),
        (0.079, 0.21),
        (0.079, 0),
    ]
    lathe(
        origin,
        axis,
        profile,
        [rubberwall] * 4
        + [groove] * 2
        + [rubberwall]
        + [groove] * 2
        + [rubberwall] * 7
        + [intake, recess],
        42,
    )
    u, v = basis(axis)

    def p(depth, r, a):
        return add(add(origin, mul(axis, depth)), mul(radial(u, v, a), r))

    for i in range(32):
        a = tau * i / 32
        for sign in sides:
            edge = a + sign * 0.03
            face = [
                p(k * sign, r, edge + t * sign)
                for k, r, t in [
                    (0.011, 0.389, -0.06),
                    (0.018, 0.389, 0.072),
                    (0.102, 0.387, 0.096),
                    (0.117, 0.38, -0.012),
                ]
            ]
            slab(face, mul(radial(u, v, edge), 0.019), rubberwall, rubber)
            if sign > 0 or spare:
                shoulder = [
                    p(k * sign, r, edge + t * sign)
                    for k, r, t in [
                        (0.119, 0.373, -0.017),
                        (0.117, 0.375, 0.095),
                        (0.138, 0.33, 0.094),
                        (0.138, 0.335, -0.005),
                    ]
                ]
                slab(shoulder, mul(axis, 0.012 * sign), rubberwall, groove)
    lathe(
        origin,
        axis,
        [
            (0.081, 0.21),
            (0.133, 0.216),
            (0.142, 0.212),
            (0.144, 0.199),
            (0.133, 0.189),
            (0.092, 0.183),
            (0.087, 0.121),
            (0.087, 0.0),
        ],
        [graphite, nickel, graphite, steel, charcoal, recess, intake],
        40,
    )
    for i in range(5):
        a = tau * i / 5 + pi * 0.09
        for sign in sides:
            blade = [
                p(k, r, a + t * sign)
                for k, r, t in [
                    (0.119, 0.039, 0),
                    (0.116, 0.055, 0.5),
                    (0.122, 0.09, 0.41),
                    (0.14, 0.146, 0.21),
                    (0.142, 0.197, 0.26),
                    (0.145, 0.195, 0.02),
                    (0.139, 0.15, 0.035),
                ]
            ]
            slab(blade, mul(axis, 0.023), graphite, black)
            tube(
                [
                    p(k, r, a + t * sign)
                    for k, r, t in [
                        (0.121, 0.059, 0.468),
                        (0.13, 0.092, 0.387),
                        (0.145, 0.148, 0.18),
                        (0.144, 0.189, 0.221),
                    ]
                ],
                0.004,
                steel,
            )
        bolt = add(p(0.133, 0.057, a + pi / 5), mul(axis, -0.021))
        rod(bolt, add(bolt, mul(axis, 0.029)), 0.012, nickel, 6)
        rod(p(0.149, 0.057, a + pi / 5), p(0.153, 0.057, a + pi / 5), 0.008, chrome, 6)
    lathe(
        origin,
        axis,
        [
            (0.084, 0.078),
            (0.117, 0.078),
            (0.126, 0.066),
            (0.126, 0.046),
            (0.151, 0.044),
            (0.159, 0.038),
            (0.159, 0),
        ],
        [graphite, steel, graphite, black, carbon, jet],
        22,
    )


def crowned_pane(points, normal, color):
    # A shallow crowned pane, with a ceramic border under the perimeter seal.
    color = glazing(color)
    n = norm(normal)
    center = mul(tuple(map(sum, zip(*points))), 1 / len(points))

    def ring(scale, rise):
        return [add(blend(center, p, scale), mul(n, rise)) for p in points]

    rings = [
        ring(1, 0),
        ring(0.967, 0.004),
        ring(0.944, 0.0045),
        ring(0.86, 0.006),
        ring(0.54, 0.009),
        ring(0.23, 0.0107),
    ]
    palette = [black, shadow(color, 0.64), shadow(color, 0.87), color, color]

    def normal_at(p):
        return norm(add(n, mul(sub(p, center), 0.067)))

    ns = [[normal_at(p) for p in ring] for ring in rings]
    grid(rings, lambda j, i: palette[j], cyclic=True, ns=ns)
    for i, p in enumerate(rings[-1]):
        tri(p, rings[-1][i - 1], add(center, mul(n, 0.011)), color, n=(normal_at(p), ns[-1][i - 1], n))


def polished_wheel(p, s):
    # Ten pairs of machined spokes stand proud of the drilled rotors.
    axis = (s, 0, 0)
    u, v = basis(axis)

    def pt(r, a, x):
        return add(add(p, mul(axis, x)), mul(radial(u, v, a), r))

    for j in range(10):
        a = tau * j / 10 + 0.19
        for sign in sides:
            face = [
                pt(r, a + sign * theta, x)
                for r, theta, x in [
                    (0.047, 0.0, 0.151),
                    (0.077, 0.147, 0.152),
                    (0.155, 0.114, 0.158),
                    (0.277, 0.122, 0.153),
                    (0.277, 0.046, 0.153),
                    (0.154, 0.007, 0.158),
                ]
            ]
            slab(face, mul(axis, 0.012), graphite, black)
            strip = [
                pt(r, a + sign * theta, x)
                for r, theta, x in [
                    (0.077, 0.14, 0.153),
                    (0.156, 0.103, 0.159),
                    (0.276, 0.113, 0.154),
                    (0.276, 0.086, 0.154),
                    (0.156, 0.058, 0.159),
                ]
            ]
            tri(strip[0], strip[1], strip[4], nickel, axis)
            quad(*strip[1:], nickel, axis)
        if j % 2 == 0:
            rod(pt(0.041, a, 0.151), pt(0.041, a, 0.159), 0.005, alloy, 6)
    lathe(
        p,
        axis,
        [(0.15, 0.033), (0.163, 0.035), (0.165, 0.033), (0.165, 0.028), (0.165, 0)],
        [graphite, chrome, alloy, jet],
        21,
    )
    for k in range(3):
        q = tau * k / 3
        tri(pt(0.004, q + pi / 2, 0.166), pt(0.004, q - pi / 2, 0.166), pt(0.03, q, 0.166), chrome, axis)


def badges(x, y, z, text, h=0.034):
    # Small raised tailgate letters. Use simple strokes so they survive a
    # side-lit view and shrink naturally without requiring decal textures.
    letters = {
        "G": [
            [
                (0.85, 0.85),
                (0.69, 1),
                (0.12, 1),
                (0, 0.75),
                (0, 0.17),
                (0.17, 0.0),
                (0.8, 0.0),
                (0.8, 0.45),
                (0.4, 0.45),
            ]
        ],
        "6": [
            [
                (0.8, 0.97),
                (0.55, 1),
                (0.25, 0.97),
                (0, 0.55),
                (0, 0.11),
                (0.16, 0),
                (0.7, 0),
                (0.8, 0.12),
                (0.8, 0.45),
                (0.65, 0.56),
                (0, 0.56),
            ]
        ],
        "3": [
            [
                (0, 1),
                (0.67, 1),
                (0.8, 0.85),
                (0.73, 0.59),
                (0.3, 0.52),
                (0.75, 0.45),
                (0.81, 0.17),
                (0.69, 0),
                (0, 0),
            ]
        ],
        "A": [[(0, 0), (0.45, 1), (0.86, 0)], [(0.18, 0.37), (0.65, 0.37)]],
        "M": [[(0, 0), (0, 1), (0.42, 0.36), (0.82, 1), (0.82, 0)]],
        "X": [[(0, 0), (0.8, 1)], [(0.8, 0), (0, 1)]],
        "L": [[(0, 1), (0, 0), (0.81, 0)]],
        "/": [[(0, 0), (0.45, 1)]],
    }
    for i, letter in enumerate(text):
        for stroke in letters[letter]:
            tube([(x + (i * 1.14 + u) * h, y + h * v, z) for u, v in stroke], h * 0.108, alloy, 6)

"""Audi RS 3 8Y and RS 6 / RS 7 C8 exterior fittings.

All fittings are shaped in the same bumper coordinates as the coachwork.
The end treatment subsequently bends them and the underlying skin together.
"""

from mesh import *


def _panel(c, d, s, rows, material, lift, trim=None, steps=14):
    """Loft a trim piece along the bumper, keeping the long edges conformal.

    Stations are (height, inner edge, outer edge), ordered from bottom to top.
    A triangle fan over the outline clips into a curved bumper at its centre.
    """

    def row(y, lo, hi):
        return [c.end(d, s * x, y, lift) for x in series(lo, hi, steps)]

    strips = [row(*r) for r in rows]
    grid(strips, material, (0, 0, d))
    if trim:
        outline = (
            strips[0]
            + [r[-1] for r in strips[1:-1]]
            + strips[-1][::-1]
            + [r[0] for r in strips[-2:0:-1]]
        )
        tube(outline, *trim, 5, True)


def _badge(c, d, y, rise):
    # Flat, overlapping rings with chamfered inner and outer edges.
    r = 0.042 if d == -1 else 0.034
    for i in [-1.5, -0.5, 0.5, 1.5]:
        p = c.end(d, i * r * 1.52, y, rise)
        lathe(
            p,
            (0, 0, d),
            [
                (-0.013, r),
                (0.002, r),
                (0.004, r - 0.0015),
                (0.004, r - 0.007),
                (0.001, r - 0.008),
                (-0.009, r - 0.008),
            ],
            [black, chrome, alloy, chrome, black],
            24,
        )


def _signature(c, d, x, y, lift, number):
    # Compact slanted enamel badge, with dark backing under the lettering.
    def glyph(points, colour):
        slab(
            [c.end(d, x + d * (u + v * 0.19), y + v, lift) for u, v in points],
            (0, 0, d * 0.006),
            colour,
            black,
        )

    glyph([(-0.023, -0.014), (0.006, -0.014), (0.006, 0.014), (-0.023, 0.014)], red)
    letters = {
        "R": [(0, 0), (0, 4), (2.6, 4), (3, 3.55), (3, 2.4), (2.6, 2), (0, 2)],
        "S": [
            (3, 4),
            (0.5, 4),
            (0, 3.5),
            (0, 2.5),
            (0.5, 2),
            (2.5, 2),
            (3, 1.5),
            (3, 0.5),
            (2.5, 0),
            (0, 0),
        ],
        "3": [
            (0, 4),
            (2.55, 4),
            (3, 3.55),
            (3, 2.6),
            (2.4, 2),
            (3, 1.4),
            (3, 0.45),
            (2.55, 0),
            (0, 0),
        ],
        "6": [
            (3, 4),
            (0.7, 4),
            (0, 3.25),
            (0, 0.5),
            (0.5, 0),
            (2.5, 0),
            (3, 0.5),
            (3, 1.5),
            (2.5, 2),
            (0, 2),
        ],
        "7": [(0, 4), (3, 4), (1, 0)],
    }
    for i, k in enumerate("RS" + number):

        def stroke(points):
            tube(
                [
                    c.end(
                        d,
                        x + d * (0.012 + 0.027 * i + 0.0065 * u + 0.001 * (v - 2)),
                        y + 0.0058 * (v - 2),
                        lift + 0.004,
                    )
                    for u, v in points
                ],
                0.0029,
                alloy,
                5,
            )

        stroke(letters[k])
        if k == "3":
            stroke([(1, 2), (2.4, 2)])
        if k == "R":
            stroke([(1.5, 2), (3, 0)])


def _wrap(c, d, s):
    # Unroll the corner into a continuous coordinate. Outer points run on
    # the side of the car so grazingly viewed lenses never float off the wing.
    z = 0 if d < 0 else c.length
    width = c.w(z) * 0.953

    def point(u, y, rise=0.017):
        if u <= width:
            return c.end(d, s * u, y, rise)
        side = c.side(s, z - d * max(0, u - width - 0.04), y, rise * 0.55)
        return blend(c.end(d, s * width, y, rise), side, span(u, width, width + 0.04))

    return point, width


def _lens(point, s, d, stations, material):
    top, bottom = profiles(stations)
    xs = sorted(set([x for x, *_ in stations] + series(stations[0][0], stations[-1][0], 22)))

    def face(x, t):
        return point(x, lerp(bottom(x), top(x), t), 0.024 + 0.007 * sin(pi * t))

    surface(face, xs, [0, 0.15, 0.44, 0.74, 1], material, (s, 0, d))
    tube([face(x, 0) for x in xs] + [face(x, 1) for x in reversed(xs)], 0.006, black, 5, True)
    return top, bottom


def _front_lamps(c, s):
    hatch = c.id == "rs3"
    point, w = _wrap(c, -1, s)
    if hatch:
        stations = [
            (0.321, 0.724, 0.721),
            (0.409, 0.733, 0.654),
            (0.502, 0.741, 0.633),
            (0.582, 0.746, 0.628),
            (0.585, 0.746, 0.559),
            (0.692, 0.749, 0.564),
            (w, 0.749, 0.575),
            (w + 0.087, 0.752, 0.586),
            (w + 0.219, 0.758, 0.611),
            (w + 0.326, 0.766, 0.718),
            (w + 0.378, 0.771, 0.762),
        ]
    else:
        stations = [
            (0.418, 0.625, 0.619),
            (0.503, 0.645, 0.551),
            (0.555, 0.654, 0.513),
            (0.71, 0.684, 0.531),
            (w, 0.69, 0.542),
            (w + 0.113, 0.702, 0.578),
            (w + 0.207, 0.711, 0.603),
            (w + 0.289, 0.716, 0.703),
        ]
    h, l = _lens(point, s, -1, stations, paint("19222f", 157, 33))
    # Silver reflectors around the individual projectors, under a smoked brow.
    for i in range(3):
        x = (0.501 if hatch else 0.545) + i * 0.081
        y = h(x) - 0.083
        if hatch and i == 0:
            y += 0.005

        def at(a, b):
            return point(x + a, y + b, 0.045)

        slab(
            [
                at(a, b)
                for a, b in [(-0.033, 0.022), (0.028, 0.024), (0.032, -0.023), (-0.019, -0.02)]
            ],
            (0, 0, -0.006),
            tint,
            clear,
        )
        tube([at(-0.019, -0.019), at(0.022, -0.019), at(0.03, 0.022)], 0.0035, clear, 5)
        oval(point(x, y, 0.051), (0.018, 0.014, 0.006), glass, 10, 5)
    if hatch:
        # Two rows of individual trapezoids in the facelift Matrix strip.
        for j in range(2):
            for i in range(10 - j):
                x = 0.38 + 0.039 * i + 0.023 * j
                y = h(x) - 0.011 - 0.02 * j
                quad(
                    *[
                        point(x + a, y + b, 0.046)
                        for a, b in [(0, 0), (0.032, 0), (0.05, -0.015), (0.018, -0.015)]
                    ],
                    led,
                    (s * 0.3, 0, -1)
                )
        tube(
            [point(x, h(x) - 0.018, 0.045) for x in series(w + 0.043, w + 0.249, 7)]
            + [point(w + 0.281, 0.727, 0.043), point(w + 0.237, 0.679, 0.045)],
            0.012,
            led,
            6,
        )
        tube([point(x, l(x) + 0.019, 0.044) for x in series(0.607, w + 0.211, 11)], 0.008, clear, 5)
    else:
        for i in range(7):
            x = 0.467 + 0.044 * i
            y = h(x) - 0.012
            quad(
                *[
                    point(x + a, y + b, 0.046)
                    for a, b in [(0, 0), (0.035, 0.005), (0.045, -0.018), (0.01, -0.023)]
                ],
                led,
                (s * 0.2, 0, -1)
            )
        tube([point(x, h(x) - 0.019, 0.046) for x in series(w, w + 0.219, 7)], 0.01, led, 6)
        tube([point(x, l(x) + 0.018, 0.045) for x in series(0.56, w + 0.158, 10)], 0.006, clear, 6)
        for k in range(3):
            x = w + 0.094 + k * 0.036
            tube(
                [point(x, h(x) - 0.056, 0.045), point(x + 0.025, h(x) - 0.029, 0.045)],
                0.008,
                led,
                6,
            )


def _grille(c):
    hatch = c.id == "rs3"
    mouth = (
        [
            (0.171, 0.363),
            (0.186, 0.403),
            (0.223, 0.425),
            (0.46, 0.484),
            (0.529, 0.473),
            (0.641, 0.371),
            (0.67, 0.309),
            (0.673, 0.259),
        ]
        if hatch
        else [
            (0.184, 0.39),
            (0.19, 0.429),
            (0.226, 0.459),
            (0.434, 0.547),
            (0.471, 0.551),
            (0.58, 0.444),
            (0.599, 0.395),
        ]
    )
    edges = curve(mouth)
    _panel(c, -1, 1, [(y, -w, w) for y, w in mouth], intake, 0.036, (0.019, carbon), 32)

    # Interlocking honeycomb mesh. Each shared edge is drawn only once.
    # Raised bevels catch sunlight even in the dark recesses.
    def rib(x, y, dx, dy):
        a, b = c.end(-1, x, y, 0.048), c.end(-1, x + dx, y + dy, 0.048)
        offset = mul(norm((-dy, dx, 0)), 0.0038)
        m, n = add(a, (0, 0, -0.003)), add(b, (0, 0, -0.003))
        quad(sub(a, offset), sub(b, offset), n, m, carbon, (0, -0.5, -1))
        quad(m, n, add(b, offset), add(a, offset), paint("39414b", 131, 83), (0, 0.5, -1))

    for j in range(12):
        y = 0.197 + j * 0.039
        if y + 0.021 >= mouth[-1][0]:
            break
        for i in range(-9, 10):
            x = 0.055 * i + 0.0275 * (j % 2)
            if abs(x) + 0.03 >= min(edges(y - 0.019), edges(y + 0.02)):
                continue
            rib(x - 0.0275, y - 0.007, 0, 0.014)
            rib(x - 0.0275, y + 0.007, 0.0275, 0.013)
            rib(x, y + 0.02, 0.0275, -0.013)
    # The RS3 front rings overlap the top edge of the grille.
    cy = 0.658 if hatch else 0.526
    _panel(
        c,
        -1,
        1,
        [
            (cy - 0.044, -0.127, 0.127),
            (cy - 0.035, -0.145, 0.145),
            (cy + 0.036, -0.145, 0.145),
            (cy + 0.044, -0.127, 0.127),
        ],
        black,
        0.069,
    )
    _badge(c, -1, cy, 0.078)
    if not hatch:
        _signature(c, -1, -0.221, 0.514, 0.064, c.id[-1])
        for s in sides:
            oval(c.end(-1, s * 0.275, 0.391, 0.052), (0.043, 0.043, 0.01), tint, 14, 6)


def _front(c):
    hatch = c.id == "rs3"
    if hatch:
        _panel(
            c,
            -1,
            1,
            [
                (0.18, -0.411, 0.411),
                (0.29, -0.487, 0.487),
                (0.462, -0.574, 0.574),
                (0.564, -0.615, 0.615),
                (0.619, -0.577, 0.577),
                (0.707, -0.389, 0.389),
                (0.729, -0.317, 0.317),
            ],
            black,
            0.015,
            steps=32,
        )
    _grille(c)
    for s in sides:
        _front_lamps(c, s)
        point, w = _wrap(c, -1, s)
        arch = (
            [
                (0.164, 0.434, w + 0.093),
                (0.199, 0.455, w + 0.167),
                (0.246, 0.492, w + 0.193),
                (0.431, 0.572, w + 0.116),
                (0.461, 0.597, w + 0.096),
                (0.467, 0.625, w + 0.078),
            ]
            if hatch
            else [
                (0.167, 0.473, w + 0.087),
                (0.203, 0.51, w + 0.124),
                (0.261, 0.56, w + 0.128),
                (0.453, 0.711, w + 0.083),
                (0.484, 0.753, w + 0.041),
                (0.486, 0.771, w + 0.012),
            ]
        )
        lo, hi = profiles(arch)
        rows = [
            [point(u, y, 0.045) for u in series(lo(y), hi(y), 18)]
            for y in series(arch[0][0], arch[-1][0], 15)
        ]
        grid(rows, intake, (s, 0, -1))
        tube(
            [r[0] for r in rows] + rows[-1][1:] + [r[-1] for r in rows[-2::-1]] + rows[0][-2:0:-1],
            0.011,
            black,
            6,
            True,
        )
        for y in series(0.216, 0.422, 6):
            for k in range(8):
                x = 0.46 + k * 0.051
                if lo(y) + 0.024 < x < min(w + 0.13, hi(y)) - 0.023:
                    tube(
                        [
                            point(x - 0.022, y, 0.061),
                            point(x, y + 0.015, 0.061),
                            point(x + 0.022, y, 0.061),
                        ],
                        0.0029,
                        carbon,
                        4,
                    )
        if hatch:
            # Carbon air curtain and the painted eyebrow across each intake.
            blade = [
                [
                    point(x, y, r)
                    for x, r in [
                        (w - 0.017, 0.026),
                        (w + 0.005, 0.066),
                        (w + 0.028, 0.075),
                        (w + width, 0.056),
                    ]
                ]
                for y, width in [(0.159, 0.153), (0.235, 0.188), (0.418, 0.125), (0.466, 0.068)]
            ]
            grid(blade, carbon, (s, 0, -1))
            tube([r[2] for r in blade], 0.007, steel, 5)
            tube(
                [
                    point(x, 0.487 + 0.019 * smooth(x, 0.491, w), 0.038)
                    for x in series(0.493, w + 0.066, 12)
                ],
                0.013,
                c.coat,
                7,
            )
        else:
            tube([point(x, y, 0.056) for y, x, _ in arch], 0.016, c.coat, 6)

        # Compound splitter with painted upper edge, dark leading bevel.
        def lip(u, t):
            y = (0.127 + 0.037 * t) + 0.02 * smooth(u, 0.325, 0.56) - 0.02 * smooth(u, 0.56, w)
            return point(u, y, 0.033 + 0.038 * (1 - t))

        surface(
            lip,
            series(0, w + 0.147, 33),
            [0, 0.25, 0.58, 1],
            lambda j, i: carbon if j < 2 else c.coat,
            (s * 0.4, 0.7, -1),
        )
        c.deck(
            s,
            [(0.472, 0.01), (0.562, 0.295), (0.703, 0.748), (0.866, 1.327)],
            shadow(c.coat, 0.58),
            0.0035,
        )
        c.deck(
            s,
            [(0.389, 0.049), (0.461, 0.32), (0.523, 0.647), (0.584, 1.128), (0.641, 1.292)],
            c.coat,
            0.007,
        )
        c.deck(s, [(0.879, 0.33), (0.903, 0.611), (0.955, 1.08), (0.929, 1.33)], seal, 0.003)


def audi_fascias(c):
    _front(c)
    _rear(c)
    c.finish()
    _trim_overhangs(c)
    return c


def _rear_lamps(c, s):
    hatch = c.id == "rs3"
    estate = c.id == "rs6"
    point, w = _wrap(c, 1, s)
    if hatch:
        stations = [
            (0.268, 0.823, 0.819),
            (0.411, 0.832, 0.762),
            (0.489, 0.833, 0.746),
            (0.578, 0.837, 0.741),
            (0.668, 0.844, 0.698),
            (w, 0.849, 0.698),
            (w + 0.065, 0.85, 0.7),
            (w + 0.136, 0.851, 0.75),
            (w + 0.219, 0.849, 0.813),
            (w + 0.233, 0.843, 0.832),
        ]
    elif estate:
        stations = [
            (0.218, 0.793, 0.785),
            (0.36, 0.818, 0.731),
            (0.508, 0.839, 0.691),
            (0.674, 0.849, 0.686),
            (w, 0.851, 0.677),
            (w + 0.081, 0.854, 0.692),
            (w + 0.204, 0.856, 0.802),
            (w + 0.25, 0.855, 0.85),
        ]
    else:
        stations = [
            (0.239, 0.803, 0.743),
            (0.409, 0.819, 0.713),
            (0.685, 0.845, 0.701),
            (w, 0.842, 0.703),
            (w + 0.052, 0.824, 0.706),
            (w + 0.135, 0.773, 0.713),
            (w + 0.193, 0.73, 0.72),
        ]
    h, l = _lens(point, s, 1, stations, paint("3b0810" if hatch else "5d0814", 118, 44))
    if hatch:
        # Louvres in the smoked lower lens, above a dark reversing strip.
        tube(
            [point(x, l(x) + 0.014, 0.042) for x in series(0.49, w + 0.063, 14)],
            0.007,
            paint("39252a", 174, 51),
            5,
        )
        for i in range(6):
            x = 0.349 + 0.070 * i
            y = h(x) - 0.038
            b = 0.013 + 0.002 * i
            for sign in sides:
                quad(
                    *[
                        point(x + dx, y + dy * sign, 0.048)
                        for dx, dy in [(0, 0.001), (0.038, 0.001), (0.024, b), (-0.012, b)]
                    ],
                    stop,
                    (s * 0.3, 0, 1)
                )
        tube(
            [point(x, h(x) - 0.032, 0.041) for x in series(w + 0.015, w + 0.157, 6)]
            + [point(w + 0.066, 0.759, 0.044)],
            0.013,
            red,
            5,
        )
    else:
        tube([point(x, h(x) - 0.013, 0.044) for x in series(0.249, w + 0.071, 20)], 0.009, stop, 6)
        for i in range(10):
            x = 0.363 + 0.044 * i
            y = h(x) - 0.038
            low = l(x) + 0.025
            lean = 0.017 if estate else -0.024
            quad(
                point(x, y, 0.045),
                point(x + 0.021, y, 0.045),
                point(x + 0.021 + lean, low, 0.044),
                point(x + lean, low, 0.044),
                stop,
                (s * 0.42, 0, 1),
            )
        if estate:
            tube(
                [point(x, l(x) + 0.019, 0.043) for x in series(0.344, w - 0.005, 15)], 0.005, red, 6
            )
            tube(
                [
                    point(w + 0.055, 0.818, 0.045),
                    point(w + 0.136, 0.818, 0.045),
                    point(w + 0.039, 0.727, 0.047),
                ],
                0.011,
                red,
                6,
            )
        else:
            tube(
                [
                    point(w + 0.049, 0.802, 0.043),
                    point(w + 0.143, 0.736, 0.042),
                    point(w + 0.02, 0.729, 0.045),
                ],
                0.009,
                stop,
                5,
            )
    # Tailgate parting gap crosses the lens. Narrower at the loading edge.
    shut = 0.597 if hatch else 0.553
    path = [(shut + 0.05, 0.958), (shut + 0.036, 0.896), (shut, 0.838), (shut - 0.018, 0.732)]
    c.strip(1, [(s * x, y) for x, y in path], seal, 0.0038, 0.052)
    path = (
        [
            (shut - 0.018, 0.732),
            (shut - 0.058, 0.595),
            (shut - 0.088, 0.566),
            (shut - 0.124, 0.553),
            (0.251, 0.545),
            (0, 0.543),
        ]
        if hatch
        else [
            (shut - 0.018, 0.732),
            (shut - 0.071, 0.566),
            (shut - 0.102, 0.53),
            (0.401, 0.522),
            (0, 0.509),
        ]
    )
    c.strip(1, [(s * x, y) for x, y in path], seal, 0.004, 0.012)
    if c.id == "rs7":
        c.seam(
            s,
            [
                (c.length - 0.084, 0.788),
                (c.length - 0.169, 0.718),
                (c.length - 0.28, 0.633),
                (c.length - 0.332, 0.622),
            ],
        )


def _tailpipes(c, s):
    # The shroud encloses two separate round tubes. Compensate for bumper
    # rake at their ends, or the bores appear to point down at the road.
    hatch = c.id == "rs3"
    cx = 0.543 if hatch else 0.626
    cy = 0.273

    def profile(x, a, b, depth=0):
        points = []
        for t in series(0, tau, 28)[:-1]:
            dx = a * cos(t)
            dy = b * sin(t)
            correction = (0.604 if hatch else 0.575) * dy
            z = c.length + 0.032 - 0.125 * (x + dx - cx) - correction + depth
            points.append((s * (x + dx), cy + dy, z))
        return points

    ax, ay = (0.131, 0.099) if hatch else (0.141, 0.106)
    rings = [
        profile(cx, ax + 0.018, ay + 0.021, -0.085),
        profile(cx, ax + 0.012, ay + 0.016, 0.001),
        profile(cx, ax + 0.004, ay + 0.008, 0.017),
        profile(cx, ax, ay, 0.018),
        profile(cx, ax - 0.006, ay - 0.006, 0.007),
        profile(cx, ax - 0.006, ay - 0.006, -0.022),
    ]
    grid(rings, lambda j, i: [black, carbon, steel, black, intake][j], Z, cyclic=True)
    cap(rings[-1], Z, intake)
    for dx in [-0.056, 0.056]:
        x = cx + dx
        rows = [
            profile(x, 0.052, 0.071, -0.023),
            profile(x, 0.052, 0.068, 0.009),
            profile(x, 0.047, 0.061, 0.009),
            profile(x, 0.046, 0.062, -0.017),
        ]
        grid(rows, lambda j, i: [black, steel, intake][j], Z, cyclic=True)
        cap(rows[-1], Z, paint("060809", 0, 206, 0, 88))


def _valance(c):
    hatch = c.id == "rs3"
    # Sportback and Avant use a raised surround around each oval, with
    # a lower honeycomb bridge. On the compact the top edge runs across.
    shoulder = (
        curve(
            [
                (-0.01, 0.463),
                (0.436, 0.461),
                (0.526, 0.45),
                (0.603, 0.414),
                (0.699, 0.319),
                (0.735, 0.242),
                (0.743, 0.201),
                (0.783, 0.18),
            ]
        )
        if hatch
        else curve(
            [
                (-0.01, 0.394),
                (0.338, 0.396),
                (0.426, 0.423),
                (0.492, 0.471),
                (0.569, 0.484),
                (0.695, 0.484),
                (0.757, 0.452),
                (0.812, 0.329),
                (0.842, 0.196),
            ]
        )
    )
    width = 0.782 if hatch else 0.842
    xs = series(-width, width, 66)

    def bed(x, t):
        y = lerp(0.125 + 0.018 * abs(x), shoulder(abs(x)), t)
        return c.end(1, x, y, 0.048 + 0.007 * sin(pi * t))

    surface(bed, xs, series(0, 1, 11), lambda j, i: black if j >= 9 else intake, Z)
    tube([bed(x, 1) for x in xs], 0.012, black, 6)
    tube([bed(x, 0.916) for x in xs], 0.006, steel if hatch else carbon, 5)
    tube([bed(x, 0.07) for x in xs], 0.013, carbon, 6)
    # Short longitudinal strakes, and horizontal cross braces.
    for x in [-0.373, -0.253, -0.126, 0.126, 0.253, 0.373]:
        pts = [
            c.end(1, x, y, r)
            for y, r in [
                (0.294, 0.069),
                (0.239, 0.104),
                (0.157, 0.132),
                (0.119, 0.123),
                (0.122, 0.032),
            ]
        ]
        slab(pts, (0.011, 0, 0), carbon, black)
    tube([c.end(1, x, 0.254, 0.077) for x in series(-0.458, 0.458, 18)], 0.009, carbon, 6)
    if hatch:
        tube([c.end(1, 0, y, 0.09) for y in series(0.204, 0.425, 7)], 0.019, carbon, 6)
        tube([c.end(1, 0, y, 0.124) for y in series(0.26, 0.421, 7)], 0.009, red, 6)
    else:
        for i in range(3):
            y = 0.283 + i * 0.028
            for j in range(21):
                x = (j - 10) * 0.037 + 0.018 * (i % 2)
                tube(
                    [
                        c.end(1, x + dx, y + dy, 0.078)
                        for dx, dy in [(-0.018, 0), (0.0, 0.012), (0.018, 0), (0.018, -0.015)]
                    ],
                    0.0024,
                    carbon,
                    4,
                )
    for s in sides:
        point, w = _wrap(c, 1, s)
        rows = (
            [
                (0.172, 0.69, w + 0.138),
                (0.231, 0.725, w + 0.09),
                (0.289, 0.704, w + 0.076),
                (0.417, 0.64, w + 0.054),
                (0.465, 0.625, w + 0.029),
                (0.522, 0.715, w - 0.021),
            ]
            if hatch
            else [
                (0.157, 0.717, w + 0.177),
                (0.241, 0.77, w + 0.131),
                (0.32, 0.748, w + 0.076),
                (0.444, 0.697, w + 0.025),
                (0.483, 0.661, w - 0.008),
            ]
        )
        grid(
            [[point(x, y, 0.067) for x in series(lo, hi, 16)] for y, lo, hi in rows],
            black,
            (s, 0, 0.81),
        )
        tube([point(hi - 0.018, y, 0.081) for y, lo, hi in rows[1:]], 0.009, carbon, 5)
        if hatch:
            path = [(0.753, 0.319), (0.747, 0.433), (0.74, 0.49)]
        else:
            path = [(0.816, 0.251), (0.768, 0.389), (0.739, 0.429)]
        tube([point(x, y, 0.089) for x, y in path], 0.013, red, 6)
        _tailpipes(c, s)


def _rear(c):
    hatch = c.id == "rs3"
    fast = c.id == "rs7"
    if fast:
        # Retractable blade in the stowed position follows the hatch crown.
        us = series(-1, 1, 36)

        def blade(u, t):
            z = c.length - (0.132 - 0.041 * u * u) * (1 - t)
            return c.top(u * 0.883, z, 0.004 + 0.009 * sin(t * pi / 2) * (1 - 0.68 * u * u))

        surface(blade, us, series(0, 1, 6), c.coat, Y)
        grid(
            [[blade(u, 1) for u in us], [c.top(0.883 * u, c.length, -0.006) for u in us]], c.coat, Z
        )
        tube([blade(u, 0) for u in us], 0.003, seal)
        tube([blade(u, 1) for u in us], 0.004, shadow(c.coat, 0.57))
        _panel(
            c,
            1,
            1,
            [(0.735, -0.34, 0.34), (0.752, -0.39, 0.39), (0.8, -0.4, 0.4)],
            paint("380810", 147, 38),
            0.019,
        )
        c.strip(1, [(-0.303, 0.796), (0, 0.785), (0.303, 0.796)], stop, 0.008, 0.046)
    elif hatch:
        c.strip(
            1,
            [(-0.695, 0.847), (-0.412, 0.831), (0, 0.819), (0.412, 0.831), (0.695, 0.847)],
            black,
            0.008,
            0.021,
        )
    else:
        c.strip(
            1,
            [(-0.731, 0.853), (-0.366, 0.812), (0, 0.79), (0.366, 0.812), (0.731, 0.853)],
            black,
            0.019,
            0.028,
        )
        c.strip(
            1,
            [(-0.731, 0.868), (-0.366, 0.829), (0, 0.809), (0.366, 0.829), (0.731, 0.868)],
            steel,
            0.004,
            0.036,
        )
    _badge(c, 1, 0.883 if hatch else 0.874, 0.019)
    _signature(c, 1, -0.446, 0.664 if hatch else 0.617, 0.027, c.id[-1])
    y = 0.735 if hatch else 0.657
    _panel(
        c,
        1,
        1,
        [
            (y - 0.075, -0.217, 0.217),
            (y - 0.06, -0.263, 0.263),
            (y + 0.047, -0.282, 0.282),
            (y + 0.067, -0.252, 0.252),
        ],
        shadow(c.coat, 0.63),
        0.011,
    )
    c.plate(1, y)
    for s in sides:
        _rear_lamps(c, s)
        for x in (0.237, 0.604):
            p = c.end(1, s * x, 0.499 if not hatch else 0.486, 0.009)
            lathe(
                p,
                Z,
                [(-0.005, 0.014), (0.002, 0.014), (0.002, 0.01), (0.003, 0.01), (0.003, 0)],
                [seal, steel, black, c.coat],
                10,
            )
    _valance(c)


def _trim_overhangs(c):
    # The body splines run from zero to catalogue length. Include the
    # thickness of the external trim and emblems inside that envelope, with
    # C1 falloff *outside* the wheels. This preserves spacing and tyre radii.
    near, far = 0, c.length
    for _, _, z, _, _, _, _ in vertex.iter_unpack(data):
        near, far = min(near, z), max(far, z)
    for i in range(0, len(data), vertex.size):
        x, y, z, nx, ny, nz, col = vertex.unpack_from(data, i)
        if z < 0.449:
            h = -near
            span_z = 0.449 - near
            t = (0.449 - z) / span_z
        elif z > c.length - 0.371:
            h = c.length - far
            span_z = 0.371 - h
            t = (z - c.length + 0.371) / span_z
        else:
            continue
        scale = 1 - 6 * t * (1 - t) * abs(h) / span_z
        normal = norm((nx, ny, nz / scale))
        vertex.pack_into(data, i, x, y, z + h * smooth(t), *normal, col)


def audi_mirror(c, s, p):
    # The stalk rises from the door skin. The cap twists back over the glass,
    # with a thin clear repeater under its outer edge.
    width = 0.992 if c.id == "rs3" else 1.06
    z = p[2] - 0.047
    y = p[1] + 0.081
    origin = (s * (width - 0.113), y, z)
    start = add(p, (s * 0.016, -0.016, 0))
    tube(
        [start, add(start, (s * 0.057, 0.007, 0)), add(origin, (-s * 0.024, -0.035, 0.011))],
        0.027,
        black,
        8,
    )

    def rim(rad, t, d):
        a, b = cos(t), sin(t)
        x = 0.109 * rad * a * (1 + 0.128 * b)
        dy = 0.065 * rad * b + 0.016 * a * rad
        return add(origin, (s * x, dy, d + 0.013 * a * rad))

    angles = series(0, tau, 22)[:-1]
    rows = [
        [rim(rad, t, d) for t in angles]
        for rad, d in [
            (0.03, -0.078),
            (0.54, -0.068),
            (0.88, -0.038),
            (1, 0.007),
            (0.977, 0.039),
            (0.912, 0.049),
            (0.89, 0.034),
            (0.55, 0.041),
            (0.025, 0.046),
        ]
    ]
    grid(
        rows,
        lambda j, i: carbon if j < 4 and i < 12 else black if j < 6 else clear,
        lambda p: sub(p, origin),
        True,
    )
    cap(rows[0], (0, 0, -1), carbon)
    cap(rows[-1], Z, clear)
    tube(
        [
            rim(r, -0.12, d)
            for r, d in [(0.25, -0.078), (0.54, -0.072), (0.88, -0.042), (1.01, 0.003), (1, 0.024)]
        ],
        0.004,
        clear,
        5,
    )

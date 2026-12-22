"""Upright station wagons with exposed spare wheels and bolt-on components."""

from chassis import *


def lc70():
    c = Body(
        "lc70",
        [
            (0, 0.817, 1.207, 1.087),
            (0.084, 0.845, 1.249, 1.125),
            (0.35, 0.858, 1.267, 1.138),
            (1.262, 0.86, 1.299, 1.177),
            (1.406, 0.861, 1.311, 1.25),
            (1.6, 0.862, 1.302, 1.297),
            (3.173, 0.863, 1.319, 1.312),
            (4.572, 0.863, 1.337, 1.325),
            (4.686, 0.818, 1.327, 1.315),
        ],
        (0.816, 0.392, 0.274, 0.212),
        (3.546, 0.392, 0.274, 0.212),
        0.43,
        paint("d9b479", 63, 98),
        steel,
    )
    c.shell()
    c.cabin(
        [
            (1.357, 1.286, 0.82),
            (1.509, 1.574, 0.786),
            (1.731, 1.932, 0.749),
            (1.859, 2.008, 0.749),
            (2.32, 2.023, 0.768),
            (4.442, 2.031, 0.754),
            (4.578, 1.996, 0.758),
            (4.662, 1.282, 0.814),
        ],
        1.779,
        4.582,
        [2.531, 3.535],
    )
    c.doors([1.418, 2.516, 3.527])
    wagon(c)
    return c


def g63():
    c = Body(
        "g63",
        [
            (0, 0.855, 1.202, 1.119),
            (0.138, 0.88, 1.288, 1.132),
            (0.816, 0.897, 1.31, 1.164),
            (1.336, 0.884, 1.337, 1.175),
            (1.45, 0.884, 1.317, 1.282),
            (2.276, 0.89, 1.309, 1.302),
            (3.519, 0.89, 1.31, 1.308),
            (4.599, 0.886, 1.327, 1.321),
            (4.703, 0.848, 1.329, 1.303),
        ],
        (0.892, 0.411, 0.295, 0.286),
        (3.783, 0.411, 0.295, 0.286),
        0.369,
        paint("535960", 151, 54),
    )
    c.shell()
    c.cabin(
        [
            (1.378, 1.298, 0.841),
            (1.516, 1.648, 0.802),
            (1.644, 1.88, 0.783),
            (1.749, 1.958, 0.784),
            (2.737, 1.971, 0.787),
            (4.434, 1.97, 0.793),
            (4.584, 1.92, 0.8),
            (4.677, 1.314, 0.821),
        ],
        1.683,
        4.586,
        [2.568, 3.612],
    )
    c.doors([1.476, 2.554, 3.645])
    wagon(c)
    return c


def wagon(c):
    toyota = c.id == "lc70"
    accent = black if toyota else c.coat
    L = c.length
    size = 0.864 if toyota else 0.894
    for s in sides:
        x = s * size
        # The gutters terminate behind the windscreen. Longitudinal crown
        # and embossed channels preserve the utility roof in plan view.
        h = 2.019 if toyota else 1.97
        tube(
            [
                (s * 0.744, h - 0.041, 1.775),
                (s * 0.769, h - 0.039, 2.114),
                (s * 0.772, h - 0.038, 4.536),
            ],
            0.022,
            c.coat,
            6,
        )
        for z in [1.804, 2.658, 3.54, 4.52]:
            box((s * 0.773, h - 0.044, z), (0.042, 0.07, 0.095), black, 0.013)
        for k in range(1, 5):
            lane = s * 0.133 * k
            if toyota:
                box((lane, 2.022 - 0.016 * k / 4, 3.205), (0.043, 0.023, 2.474), c.coat, 0.021)
            else:
                box((lane, 1.969 - 0.014 * k / 4, 3.6), (0.036, 0.024, 1.724), c.coat, 0.018)
        # Exposed hinges and latch hardware at each door.
        for z in [1.476 if not toyota else 1.439, 2.558 if not toyota else 2.532]:
            for y in (0.616, 1.176):
                p = c.side(s, z, y, 0.018)
                box(p, (0.036, 0.068, 0.106), c.coat, 0.011, 0)
                rod(
                    add(p, (s * 0.016, -0.041, 0)),
                    add(p, (s * 0.016, 0.041, 0)),
                    0.014,
                    carbon if toyota else c.coat,
                )
        a, b = c.front[0] + 0.442, c.rear[0] - 0.43
        box((x, 0.363, (a + b) * 0.5), (0.185, 0.056, b - a), black, 0.025)
        for k in range(3):
            box(
                (x + s * (0.027 * k), 0.396, (a + b) * 0.5),
                (0.019, 0.007, b - a - 0.041),
                steel if toyota else alloy,
            )
        # Bolt-on flares have a flat crown and vertical returns.
        for centre, r, *_ in c.axles:
            fl = r + c.gap
            rim = [
                (centre - fl - 0.027, c.sill),
                (centre - fl - 0.027, 0.653),
                (centre - fl + 0.093, 0.881),
                (centre - 0.221, 0.935),
                (centre + 0.227, 0.935),
                (centre + fl - 0.08, 0.873),
                (centre + fl + 0.028, 0.664),
                (centre + fl + 0.028, c.sill),
            ]
            inside = [(s * (size - 0.012), y + 0.015, z) for z, y in rim]
            out = [(s * (size + 0.111), y, z) for z, y in rim]
            inner = []
            for z, y in rim:
                a = atan2(y - r, z - centre)
                inner.append((s * (size + 0.111), r + fl * sin(a), centre + fl * cos(a)))
            for p, q in zip(range(7), range(1, 8)):
                quad(inside[p], inside[q], out[q], out[p], accent, (0, 1, rim[p][0] - centre))
                quad(inner[p], inner[q], out[q], out[p], accent, (s, 0, 0))
            tube(out, 0.01, accent)
            box((s * 0.828, 0.345, centre + fl + 0.036), (0.236, 0.265, 0.022), rubber)
            if toyota:
                for p in out[1:-1]:
                    rod(p, add(p, (s * 0.007, 0, 0)), 0.011, steel, 6)
        pts = [c.side(s, z, 0.994, 0.031) for z in series(0.2, L - 0.17, 30)]
        tube(pts, 0.028, carbon if toyota else black, 7)
        tube([add(p, (s * 0.021, 0.003, 0)) for p in pts], 0.009, black if toyota else steel, 5)
        c.strip(1, [(s * 0.744, 0.767), (s * 0.76, 1.243)], carbon, 0.017)
        # Flat outer fender shelves and bonnet shut line.
        c.deck(s, [(0.67, z) for z in series(0.027, 1.33, 16)], black, 0.01)
        c.deck(s, [(0.604, z) for z in series(0.22, 1.236, 14)], c.coat, 0.016)
        if not toyota:
            box((s * 0.753, 1.206, 0.199), (0.127, 0.063, 0.151), black, 0.031)
            box((s * 0.753, 1.242, 0.199), (0.116, 0.046, 0.128), clear, 0.023)
            box((s * 0.753, 1.239, 0.132), (0.102, 0.026, 0.008), amber)
            for k in range(2):
                z = 2.827 + k * 0.138
                lathe(
                    (s * 0.967, 0.281, z),
                    (s, 0, 0),
                    [(-0.21, 0.06), (0.01, 0.06), (0.012, 0.049), (-0.025, 0.049), (-0.025, 0)],
                    [steel, chrome, carbon, intake],
                    20,
                )
        # Round headlamp bowls sit in square surrounds.
        y = 0.93
        x = 0.666 if toyota else 0.697
        c.relief(
            -1,
            rounded(s * x, y, 0.329, 0.349, 0.043),
            carbon if toyota else c.coat,
            0.049,
            seal,
            0.009,
        )
        center = c.end(-1, s * x, y, 0.081)
        lathe(
            center,
            (0, 0, -1),
            [
                (-0.042, 0.149),
                (0.008, 0.149),
                (0.016, 0.14),
                (0.023, 0.132),
                (0.023, 0.112),
                (0.015, 0.102),
                (0.021, 0.076),
                (0.026, 0.06),
                (0.033, 0.044),
                (0.038, 0),
            ],
            [black, alloy, steel, led, carbon, tint, black, clear, glass],
            28,
        )
        rod(
            add(center, (-0.094, 0.009, -0.038)), add(center, (0.094, 0.009, -0.038)), 0.011, led, 6
        )
        if toyota:
            c.relief(-1, rounded(s * 0.787, 0.756, 0.116, 0.066, 0.013), amber, 0.056)
            c.relief(1, rounded(s * 0.737, 1.005, 0.137, 0.472, 0.038), black, 0.029)
            for k, mat in enumerate((red, stop, clear, amber, red)):
                c.relief(1, rounded(s * 0.737, 0.854 + 0.081 * k, 0.116, 0.073, 0.012), mat, 0.042)
        else:
            c.relief(1, rounded(s * 0.66, 0.691, 0.34, 0.15, 0.036), black, 0.031)
            c.relief(1, rounded(s * 0.66, 0.691, 0.302, 0.109, 0.029), red, 0.045, stop)
            c.strip(1, [(s * 0.54, 0.702), (s * 0.79, 0.702)], stop, 0.018, 0.062)
        c.relief(-1, rounded(s * 0.638, 0.54, 0.32, 0.196, 0.03), intake, 0.108, carbon, 0.021)
        c.relief(-1, rounded(s * 0.642, 0.549, 0.186, 0.033, 0.014), led, 0.116)
        c.relief(1, rounded(s * 0.684, 0.497, 0.204, 0.039, 0.011), red, 0.105)
    c.relief(1, rounded(0, 1.614, 1.427, 0.472, 0.05), glass, 0.034, seal, 0.023)
    if toyota:
        c.strip(1, [(-0.304, 1.375), (-0.304, 1.858)], c.coat, 0.035, 0.046)
        c.strip(1, [(-0.631, 0.663), (-0.629, 1.244), (-0.307, 1.244)], seal, 0.006, 0.02)
        c.relief(1, rounded(-0.464, 0.872, 0.146, 0.039, 0.013), black, 0.025)
    c.strip(1, [(-0.265, 1.41), (0.329, 1.474), (0.423, 1.412)], black, 0.014, 0.078)
    box((0, 0.546, -0.014), (1.839, 0.297, 0.158), carbon, 0.055)
    box((0, 0.481, L + 0.03), (1.795, 0.222, 0.155), carbon, 0.062)
    box((0, 0.419, -0.091), (0.845, 0.084, 0.093), steel, 0.026, 2)
    c.relief(
        -1, rounded(0, 0.92, 1.043, 0.427, 0.068), intake, 0.054, carbon if toyota else alloy, 0.024
    )
    if toyota:
        for i in range(6):
            c.strip(
                -1, [(-0.476, 0.772 + i * 0.063), (0.476, 0.772 + i * 0.063)], carbon, 0.016, 0.079
            )
        for i, ch in enumerate("TOYOTA"):
            x = (i - 2.5) * 0.11
            glyph = {
                "T": [[(-0.041, 0.051), (0.041, 0.051)], [(0, 0.051), (0, -0.055)]],
                "O": [rounded(0, 0, 0.074, 0.108, 0.023) + [(0.037, 0.031)]],
                "Y": [[(-0.04, 0.054), (0, 0.0), (0.04, 0.054)], [(0, 0), (0, -0.056)]],
                "A": [
                    [(-0.042, -0.056), (0, 0.06), (0.042, -0.056)],
                    [(-0.025, -0.017), (0.025, -0.017)],
                ],
            }
            for pts in glyph[ch]:
                c.strip(-1, [(-x - dx, 0.92 + dy) for dx, dy in pts], white, 0.012, 0.111)
        # A-Pillar snorkel, collar, pre-cleaner elbow and forward scoop.
        pts = [
            (-0.818, 1.065, 0.548),
            (-0.938, 1.065, 0.638),
            (-0.961, 1.141, 0.759),
            (-0.957, 1.19, 1.228),
            (-0.94, 1.264, 1.349),
            (-0.865, 1.778, 1.619),
            (-0.839, 1.914, 1.694),
            (-0.839, 2.016, 1.694),
        ]
        tube(pts, 0.064, rubber, 12)
        for z in (1.461, 1.624):
            rod(
                (-0.838, 1.51 + (z - 1.461) * 1.76, z),
                (-0.914, 1.51 + (z - 1.461) * 1.76, z),
                0.023,
                black,
            )
        rod((-0.839, 1.941, 1.694), (-0.839, 1.979, 1.694), 0.071, steel, 14)
        box((-0.839, 2.033, 1.653), (0.173, 0.147, 0.209), rubber, 0.043)
        box((-0.839, 2.04, 1.546), (0.139, 0.102, 0.018), intake, 0.017, 2)
        for y in series(2.006, 2.071, 3):
            box((-0.839, y, 1.534), (0.13, 0.009, 0.012), steel)
        wheel((0.185, 1.129, L + 0.164), Z, 0.392, 0.273, 0.212, "lc70", steel)
        box((-0.441, 0.771, L + 0.031), (0.396, 0.122, 0.025), alloy, 0.013, 2)
        c.strip(1, [(-0.304, 0.65), (-0.304, 1.298)], seal, 0.008)
    else:
        for x in series(-0.458, 0.458, 13):
            c.strip(-1, [(x, 0.749), (x, 1.096)], alloy, 0.014, 0.078)
        c.crest(-1, 0, 0.924, 0.155)
        box((0, 1.971, 2.274), (1.105, 0.024, 0.621), tint, 0.051)
        c.relief(1, rounded(0.582, 1.124, 0.172, 0.051, 0.021), black, 0.037)
        p = (0, 1.191, L + 0.174)
        lathe(
            p,
            Z,
            [
                (-0.159, 0.399),
                (-0.124, 0.423),
                (0.081, 0.423),
                (0.113, 0.409),
                (0.138, 0.384),
                (0.141, 0),
            ],
            [carbon, steel, alloy, c.coat, c.coat],
            40,
        )
        lathe(p, Z, [(0.142, 0.225), (0.155, 0.219), (0.157, 0)], [alloy, black], 36)
        lathe(add(p, (0, 0, 0.16)), Z, [(0, 0.109), (0.011, 0.108), (0.011, 0.1)], chrome, 24)
        for i in range(3):
            a = tau * i / 3
            rod(
                add(p, (0, 0, 0.171)),
                add(p, (0.105 * sin(a), 0.105 * cos(a), 0.171)),
                0.009,
                chrome,
            )
    box((0, 1.96 if not toyota else 1.99, L - 0.065), (0.472, 0.039, 0.046), red, 0.012)
    box((0, 0.546, -0.129), (0.469, 0.11, 0.015), white, 0.017, 2)

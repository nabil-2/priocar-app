"""Neuwerk island lies outside Hamburg's LoD3 survey.

Hand-built in metres. Base and rotation follow OSM way 62040943, dimensions
and level arrangement follow Winterfuchs, Bauforschung Neuwerk (2023), p. 16.
https://immobilien-lig.hamburg.de/resource/blob/780910/907dc7d0bfb98aa379b38bb009a51007/bauforschung-ergebnisbericht-winterfuchs-2023-data.pdf
Visual references on Commons: Leuchtturm_Neuwerk_2018.jpg (south),
Neuwerk-Turm_retusche.jpg (east), 11-09-04-fotoflug-nordsee-by-RalfR-036.jpg
(west) and Neuwerk_1993.jpg (north). No photos used as textures.
"""

import math


BRICK, BUTTRESS, REVEAL = 0xA2614C, 0x964F3F, 0x60392F
WOOD, FRAME, GLASS = 0xE2E0D6, 0xFAF2DF, 0x374855
COPPER, SEAM, RAIL = 0x749794, 0x4B6867, 0xC6D1CC


def _ring(n, radius, z):
    return [
        (radius * math.cos(a), radius * math.sin(a), z)
        for a in ((i + 0.5) * math.tau / n for i in range(n))
    ]


def _band(m, lower, upper, paint):
    for i in range(len(lower)):
        m.quad(lower[i - 1], lower[i], upper[i], upper[i - 1], paint)


def _lantern(m):
    # Copper hip with an octagonal gallery above, then the round lantern.
    lower = _ring(4, 6.95, 28.1)
    upper = _ring(4, 3.78, 31.7)
    _band(m, lower, upper, COPPER)
    m.quad(*upper, SEAM)
    m.detail = True
    for i in range(4):
        for j in range(1, 10):

            def interp(ring, t):
                return tuple(a + t * (b - a) for a, b in zip(ring[i - 1], ring[i]))

            a, b = interp(lower, j / 10), interp(upper, j / 10)
            shift = 0.035

            def rib(pt, sign):
                return (
                    pt[0] + sign * shift * (i % 2),
                    pt[1] + sign * shift * (1 - i % 2),
                    pt[2] + 0.055,
                )

            m.quad(rib(a, -1), rib(a, 1), rib(b, 1), rib(b, -1), SEAM)
    m.detail = False
    m.box((0, 0, 30.15), (7.12, 2.45, 3.15), SEAM)
    m.box((0, 0, 30.15), (2.45, 7.12, 3.12), SEAM)
    m.detail = True
    for sign in (-1, 1):
        for axis in (0, 1):

            def panel(z, depth, width, height, paint):
                pos = (sign * depth, 0) if axis else (0, sign * depth)
                dims = (0.055, width) if axis else (width, 0.055)
                m.box((*pos, z), (*dims, height), paint)

            panel(30.68, 3.57, 1.28, 1.18, FRAME)
            panel(30.68, 3.62, 1.13, 1.03, GLASS)
            panel(30.68, 3.67, 0.085, 1.04, FRAME)
            panel(30.68, 3.67, 1.13, 0.085, FRAME)

    for z in (32.27, 32.79):
        _band(m, _ring(8, 3.55, z), _ring(8, 3.55, z + 0.08), RAIL)
    for x, y, z in _ring(8, 3.55, 32.28):
        m.box((x, y, z), (0.09, 0.09, 1.14), RAIL)
    m.detail = False
    deck = _ring(8, 3.72, 31.67)
    m.extrude([(x, y) for x, y, _ in deck], 31.67, 31.89, SEAM)
    for i, vertex in enumerate(deck):
        m.tri((0, 0, 31.67), vertex, deck[i - 1], SEAM)
    m.frustum((0, 0), 31.88, 32.77, 2.04, 1.94, 16, COPPER)
    m.glow = True
    m.frustum((0, 0), 32.76, 35.18, 1.93, 1.93, 16, GLASS)
    m.glow = False
    m.detail = True
    for j in range(4):
        z = 32.75 + j * 0.61
        _band(m, _ring(16, 1.96, z), _ring(16, 1.96, z + 0.075), SEAM)
        for i in range(8):
            a = (2 * i + (j % 2) + 0.5) * math.pi / 8
            m.box((1.94 * math.cos(a), 1.94 * math.sin(a), z + 0.33), (0.075, 0.075, 0.6), SEAM)
    m.detail = False
    m.frustum((0, 0), 35.15, 35.29, 2.07, 2.07, 16, SEAM)
    m.frustum((0, 0), 35.27, 36.1, 2.02, 1.45, 16, 0x95BDB2)
    m.frustum((0, 0), 36.1, 36.55, 1.45, 0.4, 16, 0xA7C9B9)
    m.frustum((0, 0), 36.53, 37.6, 0.26, 0.15, 8, SEAM)
    m.frustum((0, 0), 37.5, 37.72, 0.31, 0.23, 8, GLASS)
    m.detail = True
    m.box((0, 0, 38), (0.08, 0.08, 0.62), GLASS)
    m.box((0, 0.24, 38.13), (0.09, 1.52, 0.09), GLASS)
    m.detail = False


def _entrance(m):
    # Two flights in white timber casings ascend from the NE corner to
    # a glazed landing over the lower open double staircase.
    def slope(x1, x2, y1, y2, z1, z2, height, paint):
        a = [(x1, y1, z1), (x2, y1, z1), (x2, y2, z2), (x1, y2, z2)]
        b = [(x, y, z + height) for x, y, z in a]
        _band(m, a, b, paint)
        m.quad(*b, paint)
        m.quad(*reversed(a), paint)

    m.box((8.05, 7.72, 3.05), (2.91, 2.99, 6.1), WOOD)
    eaves = [(x + 8.05, y + 7.72, z) for x, y, z in _ring(4, 2.36, 6.05)]
    m.quad(*reversed(eaves), SEAM)
    for i, vertex in enumerate(eaves):
        m.tri(eaves[i - 1], vertex, (8.05, 7.72, 8.32), COPPER)
    m.box((8.1, 4.65, 1.36), (2.54, 3.32, 2.78), WOOD)
    slope(6.7, 9.38, 3, 6.45, 0, 2.65, 3, WOOD)
    slope(6.52, 9.54, 2.94, 6.5, 2.97, 5.7, 0.18, SEAM)
    slope(6.7, 8.67, 0.4, 7.4, 7.39, 2.48, 2.63, WOOD)
    slope(6.58, 8.8, 0.42, 7.48, 9.94, 5.03, 0.25, SEAM)
    m.box((8.11, -0.97, 8.94), (2.88, 3.71, 2.99), WOOD)
    for sign in (-1, 1):
        y = -0.97 + sign * 1.85
        m.quad((6.74, y, 12.18), (9.55, y, 10.57), (9.55, y, 10.35), (6.74, y, 10.35), WOOD)
    m.quad(
        (6.71, -3.0, 12.19), (9.76, -3.0, 10.46), (9.76, 1.06, 10.46), (6.71, 1.06, 12.19), COPPER
    )
    m.box((9.59, -0.97, 10.46), (0.32, 4.08, 0.24), SEAM)
    m.box((7.3, 0, 3.02), (1.42, 1.61, 0.23), SEAM)
    for sign in (-1, 1):
        slope(6.68, 7.94, sign * 0.75, sign * 4.86, 2.99, -0.1, 0.17, WOOD)
        slope(7.87, 7.97, sign * 0.75, sign * 4.86, 4.01, 0.92, 0.09, WOOD)
        for j in range(4):
            m.box((7.92, sign * (0.75 + 1.37 * j), 3.53 - j * 1.03), (0.1, 0.1, 1.1), WOOD)
        m.box((7.88, sign * 0.74, 1.5), (0.15, 0.15, 3.03), WOOD)

    m.detail = True
    m.box((7.91, 0, 4.06), (0.1, 1.57, 0.08), WOOD)
    for y, z, w, h, x in [
        (-1.72, 9.43, 1.25, 1.38, 9.55),
        (-0.22, 9.43, 1.25, 1.38, 9.55),
        (7.72, 5.08, 0.78, 1.43, 9.51),
        (4.88, 3.59, 0.71, 0.69, 9.38),
        (1.83, 8, 0.66, 0.7, 8.67),
        (4.95, 5.65, 0.66, 0.7, 8.67),
    ]:
        m.box((x + 0.015, y, z), (0.055, w, h), GLASS)
        m.box((x + 0.055, y, z), (0.035, w, 0.07), FRAME)
        m.box((x + 0.055, y, z), (0.035, 0.07, h), FRAME)
    for j in range(1, 6):
        y = -3.0 + j * 0.676
        m.quad(
            (6.71, y, 12.24),
            (9.76, y, 10.51),
            (9.76, y + 0.07, 10.51),
            (6.71, y + 0.07, 12.24),
            SEAM,
        )
    m.box((9.4, 3.98, 1.18), (0.11, 0.94, 2.36), 0xC4CCC7)
    for j in range(15):
        m.box((7.31, -0.97 - j * 0.269, 2.97 - j * 0.2), (1.27, 0.29, 0.18), 0x856155)
    for z in (1.4, 4.26):
        m.box((6.78, 0, z), (0.1, 1.4, 2.64), 0x42342B)
    for y in (-1.68, 1.68):
        m.box((6.8, y, 4.9), (0.18, 0.9, 1.07), 0xC99E75)
    m.detail = False


def _windows(m):
    # Coordinates are from each facade's left as seen from outside.
    m.detail = True
    for side, bays in enumerate(
        (
            [
                (1.48, (0,)),
                (5.24, (0,)),
                (9.56, (-3.4, -1, 2.65)),
                (12.16, (-3.4, 2.65)),
                (14.61, (-3.4, 0)),
                (18.94, (-3.09, 2.23)),
                (23.93, (-3.6,)),
            ],
            [
                (12.16, (2.76,)),
                (14.61, (-2.85, 2.47)),
                (18.94, (-2.85, 0, 3.35)),
                (23.93, (-2.35, 2.26)),
            ],
            [
                (5.24, (-2.64,)),
                (9.56, (-2.97, 2.91)),
                (14.61, (-2.9, 2.48)),
                (18.94, (-2.91, 2.98)),
                (23.93, (-2.7, 2.49)),
            ],
            [
                (1.48, (0,)),
                (5.24, (0,)),
                (9.56, (0.34, 3.3)),
                (14.61, (-1.5, 2.35)),
                (18.94, (-1.5, 2.35)),
                (23.93, (-2.0, 2.1)),
            ],
        )
    ):

        def point(u, z, depth):
            x, y = u, -6.95 - depth
            if side % 2:
                x, y = 6.75 + depth, u
            return (-x, -y, z) if side >= 2 else (x, y, z)

        # Wrought-iron tie plates and recessed brick openings.
        for u, z in ((-3.72, 26.42), (-0.12, 26.5), (3.85, 26.42), (1.52, 17.35), (-2.67, 17.38)):
            if side == 2 and abs(u) < 1:
                continue
            m.box(point(u, z, 0.09), (0.1, 0.08, 0.79), REVEAL, 90 * side)
            m.box(point(u, z, 0.12), (0.32, 0.13, 0.19), REVEAL, 90 * side)
        for z, positions in bays:
            for u in positions:
                arched = z in (14.61, 18.94) or (side == 0 and z == 9.56 and u < 0)
                w, h = (1.11, 1.87) if arched else (0.77, 1.25)
                if side == 1 and z == 18.94 and u == 0:
                    h = 2.63

                def face(width, height, depth, paint, center=z, curved=False):
                    a, b = u - width / 2, u + width / 2
                    low = center - height / 2
                    high = center + height / 2 - (width / 2 if curved else 0)
                    m.quad(
                        point(a, low, depth),
                        point(b, low, depth),
                        point(b, high, depth),
                        point(a, high, depth),
                        paint,
                    )
                    if curved:
                        arc = [
                            point(
                                u + width / 2 * math.cos(i * math.pi / 6),
                                high + width / 2 * math.sin(i * math.pi / 6),
                                depth,
                            )
                            for i in range(7)
                        ]
                        for i in range(6):
                            m.tri(point(u, high, depth), arc[i], arc[i + 1], paint)

                face(w + 0.22, h + 0.27, 0.055, REVEAL, curved=arched)
                face(w, h, 0.1, WOOD, curved=arched)
                m.glow = (side + int(2 * u + z)) % 4 == 0
                face(w - 0.18, h - 0.18, 0.14, GLASS, curved=arched)
                m.glow = False
                face(0.075, h - 0.19, 0.17, FRAME)
                face(w, 0.08, 0.17, FRAME, z + h * 0.15)
    m.detail = False


def neuwerk(m):
    m.lon, m.lat = 8.4958466, 53.9152517
    m.osm = ["w62040943"]
    m.box((0, 0, 14.11), (13.5, 13.9, 28.22), BRICK)
    m.box((0, 0, 28.27), (13.63, 14.03, 0.14), REVEAL)
    # Buttresses at the foot of the two southern corners.
    for sign, length in ((1, 3.48), (-1, 2.12)):
        m.box((sign * 6.85, -5.97, 14.13), (0.72, 2.13, 28.26), BUTTRESS)
        p = [(sign * 5.86, -6.95, 0), (sign * 7.21, -5.92, 0)]
        q = [(x + sign * length * 0.71, y - length * 0.71, z) for x, y, z in p]
        t = [(x, y, 6.37) for x, y, _ in p]
        m.quad(*q, *reversed(t), 0xB6735B)
        m.quad(*p, *reversed(t), BUTTRESS)
        m.quad(*p, *reversed(q), BUTTRESS)
        for i in range(2):
            m.tri(p[i], q[i], t[i], BUTTRESS)
    m.box((6.88, 6.6, 18.65), (0.49, 0.83, 18.92), BUTTRESS)
    m.box((-6.88, 3.68, 8.04), (0.47, 1.82, 16.08), BUTTRESS)
    m.box((6.79, 5.85, 18.44), (0.13, 0.13, 19.33), REVEAL)
    # The north spiral stair changes from masonry to glazed steel.
    m.box((0, 7.74, 6.62), (1.89, 1.83, 13.24), BUTTRESS)
    m.frustum((0, 7.71), 13.21, 28.27, 1.02, 1.02, 10, 0x63767D)
    m.frustum((0, 7.71), 28.26, 28.47, 1.13, 1.08, 10, SEAM)
    m.detail = True
    for i in range(10):
        a = math.tau * i / 10
        m.box((1.02 * math.cos(a), 7.71 + 1.02 * math.sin(a), 20.73), (0.09, 0.09, 15.06), RAIL)
    for j in range(7):
        z = 13.22 + j * 2.14
        m.frustum((0, 7.71), z, z + 0.11, 1.08, 1.08, 10, RAIL)
    m.detail = False
    _lantern(m)
    _entrance(m)
    _windows(m)
    yaw = math.radians(-1.05)
    c, s = math.cos(yaw), math.sin(yaw)

    def rotate(p):
        x, y, z = p
        return (c * x - s * y, s * x + c * y, z)

    m.tris = [(rotate(a), rotate(b), rotate(d), *rest) for a, b, d, *rest in m.tris]


MODELS = {"Leuchtturm Neuwerk": neuwerk}

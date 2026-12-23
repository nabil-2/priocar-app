"""Hand-built silhouettes for two Hamburg utility towers, lengths in metres.

Shaft sizes and ground anchoring follow the LGV survey. References for
the upper galleries and lantern, not images used as textures:
https://www.hamburgwasser.de/magazin/wasserturm-rothenburgsort
https://de.wikipedia.org/wiki/Wasserturm_Hamburg-Lokstedt
https://de.wikipedia.org/wiki/Wasserturm_Hamburg-Rothenburgsort
"""

from math import cos, sin, tau

BRICK = 0xA16850
CLAY = 0xBE7855
EDGE = 0xCC946B
DARK = 0x422E2F
SHADE = 0x374741
PANEL = 0x63736B
PATINA = 0x83998A
COPPER = 0x819F86
GLASS = 0x344D5A
CREAM = 0xECDDC2


def polar(a, r, h, x=0):
    return r * cos(a) - x * sin(a), r * sin(a) + x * cos(a), h


def band(m, h, r, z, s, color, n=48):
    # Open surfaces avoid costly hidden caps between tapered sections.
    for i in range(n):
        a, b = tau * i / n, tau * (i + 1) / n
        c = color[i % len(color)] if isinstance(color, list) else color
        m.quad(polar(a, r, h), polar(b, r, h), polar(b, s, z), polar(a, s, z), c)


def turn(m, stages, n=48):
    h, r = stages[0]
    for z, s, color in stages[1:]:
        band(m, h, r, z, s, color, n)
        h, r = z, s


def stripe(m, a, h, r, z, s, w, c):
    m.quad(
        polar(a, r, h, -w / 2),
        polar(a, r, h, w / 2),
        polar(a, s, z, w / 2),
        polar(a, s, z, -w / 2),
        c,
    )


def arch(m, a, r, h, w, top, color):
    z = top - w / 2
    stripe(m, a, h, r, z, r, w, color)
    for i in range(6):

        def at(j):
            t = j * tau / 12
            return polar(a, r, z + sin(t) * w / 2, cos(t) * w / 2)

        m.tri(polar(a, r, z), at(i), at(i + 1), color)


def window(m, a, r, h, z, w, lit, frame=CREAM):
    arch(m, a, r, h, w, z, frame)
    m.glow = lit
    arch(m, a, r + 0.025, h + 0.09, w - 0.16, z - 0.09, GLASS)
    m.glow = False
    stripe(m, a, h, r + 0.05, z, r + 0.05, 0.045, frame)
    cross = h + 0.43 * (z - h)
    stripe(m, a, cross, r + 0.05, cross + 0.06, r + 0.05, w, frame)


def rail(m, h, r, posts):
    for dz in (0, 0.48, 0.95):
        band(m, h + dz, r, h + dz + 0.06, r, SHADE, posts)
    for i in range(posts):
        stripe(m, i * tau / posts, h, r + 0.01, h + 0.98, r + 0.01, 0.06, SHADE)


def rothenburgsort(m):
    # De Chateauneuf's high brick pressure shaft has an open flue.
    turn(
        m,
        [
            (0, 5),
            (1.2, 5, DARK),
            (1.42, 5.08, CLAY),
            (1.6, 4.94, EDGE),
            (57.6, 4.06, BRICK),
            (58.2, 4.06, DARK),
            (58.6, 4.24, CLAY),
            (59.05, 4.29, EDGE),
            (59.2, 4.36, DARK),
            (61.64, 4.36, BRICK),
            (61.8, 4.52, CLAY),
            (63.73, 4.52, BRICK),
            (64, 4.55, EDGE),
            (64, 4.05, 0x897568),
            (63.25, 4.05, DARK),
            (63.25, 1.65, 0x756763),
            (61, 1.65, 0x302529),
        ],
    )
    m.frustum((0, 0), 60.95, 61, 1.66, 1.66, 24, 0x1D1921)
    # The upper row of arches is echoed by stepped corbels underneath.
    for i in range(24):
        a = i * tau / 24
        arch(m, a, 4.55, 59.15, 0.84, 61.76, DARK)
        stripe(m, a, 59.19, 4.58, 60.89, 4.58, 0.53, EDGE)
        stripe(m, a, 59.25, 4.61, 60.8, 4.61, 0.36, 0xAF8B6B)
        m.glow = i % 4 == 1
        stripe(m, a, 59.53, 4.65, 60.50, 4.65, 0.21, 0xBCA687)
        m.glow = False
        for side in (-1, 1):
            stripe(m, a + 0.10 * side, 57.58, 4.09, 59.18, 4.58, 0.22, CLAY)
    m.detail = True
    for i in range(96):
        stripe(m, i * tau / 96, 62.12, 4.54, 63.73, 4.54, 0.07, 0x754533)
    # Small changes of fired brick colour, not horizontal concrete courses.
    for i in range(46):
        z = 1.6 + i * 1.21
        r = 4.94 - (z - 1.6) * 0.88 / 56
        for j in range(9):
            a = tau * ((i * 17 + j * 11 + 3 * j * j) % 127) / 127
            stripe(
                m, a, z, r + 0.01, z + 0.18, r + 0.01, 0.33, 0xAB6B52 if (i + j) % 3 else 0x985442
            )
    for i in range(4):
        for z in (7.2, 17.1, 27.5, 37.7, 47.6):
            a = tau * i / 4 + 0.21
            r = 4.94 - (z - 1.6) * 0.88 / 56
            stripe(m, a, z, r + 0.04, z + 1.42, r + 0.04, 0.44, EDGE)
            m.glow = (i + int(z)) % 4 == 2
            stripe(m, a, z + 0.09, r + 0.07, z + 1.34, r + 0.07, 0.23, CREAM)
            m.glow = False
    arch(m, -1.8, 5.02, 0.08, 1.8, 3.8, EDGE)
    arch(m, -1.8, 5.05, 0.08, 1.47, 3.57, DARK)
    m.frustum((1.7, -2.9), 63.3, 66.45, 0.065, 0.04, 6, SHADE)
    m.detail = False


def lokstedt(m):
    # Red masonry base, tapering copper cladding, a projecting tank and
    # belvedere. The thin weather vane is included above the roof.
    panels = [0x697F74, 0x72857B, 0x677B75, 0x738375, 0x758377, 0x6C7E73]
    turn(
        m,
        [
            (0, 6.37),
            (0.84, 6.37, DARK),
            (0.99, 6.45, EDGE),
            (1.1, 6.33, CLAY),
            (8.5, 6.11, BRICK),
            (8.8, 6.3, CLAY),
            (9.05, 6.36, EDGE),
            (9.45, 6.32, SHADE),
            (9.65, 6.19, PATINA),
            (24.65, 5.14, panels),
            (24.92, 5.24, SHADE),
            (25.12, 5.16, PATINA),
            (25.5, 5.16, PANEL),
            (25.68, 5.35, SHADE),
            (26.3, 5.58, PANEL),
            (26.97, 6.13, PANEL),
            (27.55, 6.96, PANEL),
            (27.81, 7.14, SHADE),
            (28.06, 7.12, PATINA),
            (28.18, 7.44, SHADE),
            (28.3, 7.42, PANEL),
            (28.37, 6.61, SHADE),
            (32.95, 6.61, panels),
            (33.16, 6.71, SHADE),
            (34.28, 6.92, PANEL),
            (34.55, 7.05, SHADE),
            (34.73, 7.04, PATINA),
            (35.35, 6.99, PANEL),
            (35.56, 6.94, PATINA),
            (35.8, 6.73, SHADE),
            (36.55, 6.73, PANEL),
            (36.77, 6.91, SHADE),
            (37.13, 6.86, PATINA),
            (40.65, 2.25, panels),
            (40.95, 2.51, SHADE),
            (41.2, 2.63, PATINA),
            (41.36, 2.63, SHADE),
            (41.39, 1.47, PANEL),
            (43.4, 1.47, PANEL),
            (43.64, 1.82, SHADE),
            (43.8, 1.85, PATINA),
            (44.5, 1.27, COPPER),
            (47.6, 0.35, PATINA),
            (48.2, 0.26, PANEL),
            (48.5, 0.4, COPPER),
            (48.85, 0.13, PATINA),
            (50.25, 0.04, SHADE),
        ],
    )
    for i in range(4):
        a = tau * i / 4 + 0.12
        # Gabled dormers interrupt the copper roof, with a pair of lights
        # and a round opening in each pediment.
        r = 7.04
        outline = [
            (r, -1.28, 35.8),
            (r, 1.28, 35.8),
            (r, 1.28, 37.67),
            (r, 0, 39.13),
            (r, -1.28, 37.67),
        ]
        front = [polar(a, y, z, x) for y, x, z in outline]
        back = [polar(a, y - 3, z, x) for y, x, z in outline]
        m.quad(*[front[k] for k in (0, 1, 2, 4)], SHADE)
        m.tri(*front[2:], SHADE)
        for j in range(1, 5):
            k = (j + 1) % 5
            m.quad(front[j], back[j], back[k], front[k], COPPER if j in (2, 3) else PANEL)
        for side in (-1, 1):
            window(m, a + side * 0.071, 7.13, 35.97, 37.74, 0.94, i == 2)
        arch(m, a, 7.09, 37.77, 0.44, 38.21, CREAM)
    m.detail = True
    for i in range(1, 9):
        z = 9.65 + i * 1.67
        r = 6.19 - i * 1.67 * 0.07 + 0.027
        band(m, z, r, z + 0.045, r, SHADE)
    rail(m, 28.27, 7.44, 48)
    rail(m, 41.34, 2.58, 24)
    for i in range(48):
        a = tau * i / 48
        stripe(m, a, 9.63, 6.235, 24.7, 5.20, 0.102, SHADE)
        stripe(m, a, 25.72, 5.38, 27.58, 7, 0.07, 0x445850)
        stripe(m, a, 28.35, 6.65, 33.02, 6.65, 0.1, SHADE)
        arch(m, a, 6.97, 33.13, 0.77, 34.44, SHADE)
        arch(m, a, 6.77, 35.88, 0.5, 36.47, SHADE)
        stripe(m, a, 37.14, 6.89, 40.64, 2.29, 0.061, SHADE)
    for i in range(4):
        for j in range(4):
            window(
                m,
                i * tau / 4 + 0.5 + (j - 1.5) * 0.177,
                6.7,
                29.03,
                31.25,
                0.84,
                (i * 5 + j) % 3 == 1,
            )
    for i in range(8):
        a = i * tau / 8 + 0.15
        window(m, a, 6.36, 1.59, 3.46, 1.19, i == 1, EDGE)
        window(m, a, 6.27, 5.55, 7.47, 1.22, i % 3 == 0, EDGE)
        window(m, a, 1.51, 41.78, 43.04, 0.87, i % 3 == 0)
        stripe(m, a, 43.8, 1.88, 47.62, 0.39, 0.07, SHADE)
    # A ladder and two upper safety rings lead to the weather vane.
    for z in (46.65, 47.23):
        band(m, z, 1.04, z + 0.055, 1.04, SHADE, 12)
    for i in range(8):
        stripe(m, tau * i / 8, 46.6, 1.04, 47.4, 1.04, 0.05, SHADE)
    for x in (-0.26, 0.26):
        for z, r, h, s in (
            (41.8, 1.9, 43.8, 1.9),
            (43.8, 1.9, 46.6, 1.03),
            (46.6, 1.03, 47.5, 1.03),
        ):
            m.quad(
                (x - 0.035, -r, z),
                (x + 0.035, -r, z),
                (x + 0.035, -s, h),
                (x - 0.035, -s, h),
                SHADE,
            )
    for i in range(15):
        z = 42.6 + 0.34 * i
        r = min(1.9, max(1.03, 1.9 - (z - 43.8) * 0.87 / 2.8))
        m.box((0, -r, z), (0.53, 0.06, 0.05), SHADE)
    m.box((0.13, 0, 49.75), (1.58, 0.085, 0.12), COPPER)
    m.frustum((0, 0), 50.2, 52.74, 0.06, 0.02, 6, SHADE)
    m.detail = False


MODELS = {"Rothenburgsorter Wasserturm": rothenburgsort, "Lokstedter Wasserturm": lokstedt}

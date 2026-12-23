"""Hamburg football grounds, surveyed local frames in metres.

Dimensions checked against LGV Hamburg CityGML and OpenStreetMap contributors.
Reference views (architecture only, no photos shipped):
https://www.sbp.de/projekt/volksparkstadion-hamburg/
https://de.wikipedia.org/wiki/Millerntor-Stadion
"""

from math import cos, sin, pi, atan2, degrees
from icons import Part

WHITE = "#eeeae0"
STEEL = "#97a3ad"
DARK = "#333b42"
GLASS = "#45606f"
LAMP = "#ffeaba"
T = 2 * pi


def pitch(q):
    # 105 by 68 inside the touchlines. Turf runs on past the goal lines.
    def mark(x, y, w, d, col=WHITE, z=0.36):
        q.quad(
            (x - w / 2, y - d / 2, z),
            (x + w / 2, y - d / 2, z),
            (x + w / 2, y + d / 2, z),
            (x - w / 2, y + d / 2, z),
            col,
        )

    q.box(0, 0, -0.2, 0.26, 79, 117, "#53874a")
    for j in range(16):
        mark(0, (j - 7.5) * 105 / 16, 76, 105 / 16, ("#5f9448", "#68a351")[j % 2], 0.3)
    for x in (-34, 34):
        mark(x, 0, 0.32, 105)
    mark(0, 0, 68, 0.32)
    mark(0, 0, 0.65, 0.65)
    for i in range(36):
        a, b = i * T / 36, (i + 1) * T / 36
        q.quad(
            *[(r * cos(t), r * sin(t), 0.36) for t, r in [(a, 9), (a, 9.3), (b, 9.3), (b, 9)]],
            WHITE,
        )
    for s in (-1, 1):
        mark(0, 52.5 * s, 68, 0.32)
        mark(0, 41.5 * s, 0.5, 0.5)
        for w, d in [(40.32, 16.5), (18.32, 5.5)]:
            mark(0, (52.5 - d) * s, w, 0.32)
            for x in (-w / 2, w / 2):
                mark(x, (52.5 - d / 2) * s, 0.32, d)
        for x in (-3.66, 3.66):
            q.box(x, 52.5 * s, 0.3, 2.88, 0.17, 0.17, WHITE)
            q.rod((x, 52.5 * s, 2.75), (x, 54.6 * s, 0.36), 0.07, WHITE, 4)
        q.box(0, 52.5 * s, 2.71, 2.88, 7.44, 0.17, WHITE)


def volkspark(m):
    q = Part(m, *m.xy(9.89861744, 53.5871481), -8.224)
    m.osm = ["r1686446"]
    pitch(q)

    def ring(i, x, z):
        a = T * i / 40
        u, v = cos(a), sin(a)
        # Rounded rectangle in plan. Use a squarer opening at the pitch.
        p = 4.6 - 0.8 * min(1, max(0, (x - 43) / 24))
        k = (abs(u) ** p + abs(v) ** p) ** (-1 / p)
        return x * k * u, (x + 19.5) * k * v, z

    def belt(i, inner, outer, color, step=1):
        q.quad(
            ring(i, *inner), ring(i + step, *inner), ring(i + step, *outer), ring(i, *outer), color
        )

    for i in range(40):
        # Façade galleries in the shadow of the inclined bowl.
        for x, z, y, h, c in [
            (38, 0.2, 43, 0.2, "#677679"),
            (43, 0.2, 43, 1.3, DARK),
            (86, 0, 86, 7, GLASS),
            (86, 7, 90, 8, STEEL),
            (90, 8, 90, 13, DARK),
            (90, 13, 94, 14, STEEL),
            (94, 14, 94, 20, GLASS),
            (94, 20, 96, 21, STEEL),
            (96, 21, 96, 27, DARK),
            (96, 27, 98, 28, STEEL),
            (98, 28, 98, 32, "#c7c8c0"),
            (98, 32, 98, 34.8, DARK),
            (97, 34.8, 100, 35.8, STEEL),
            (80.4, 29.06, 98, 34, DARK),
            (35.7, 39, 35.7, 41.5, DARK),
        ]:
            belt(i, (x, z), (y, h), c)
        for x, z in [(88, 7.6), (93, 13.7), (95.4, 20.8), (97.2, 27.7)]:
            belt(i, (x, z), (x, z + 0.62), WHITE)
        for j in range(17):
            x = 43 + 2.2 * j
            z = 1.3 + 1.48 * j
            if j >= 9:
                z += 2.6
            belt(i, (x, z), (x, z + 0.56), "#234c7a")
            belt(i, (x, z + 0.56), (x + 2.2, z + 1.48), "#3c7cba" if j % 2 else "#447fbc")
            if j == 8:
                belt(i, (x + 2.2, z + 1.48), (x + 2.2, z + 4.08), GLASS)
        for j in range(3):
            a = i + j / 3
            q.rod(ring(a, 92, 0.2), ring(a, 99.9, 35.8), 0.44, WHITE, 5)
            if j == 1:
                m.glow = True
                belt(a, (96.12, 24.3), (96.12, 25.3), LAMP, 0.24)
                m.glow = False
        for x, z, x2, z2 in [
            (43, 1.96, 45.2, 2.88),
            (45.2, 2.88, 62.8, 14.75),
            (62.8, 17.92, 80.4, 29.25),
        ]:
            if i % 2 == 0:
                belt(i + 0.41, (x, z), (x2, z2), "#afbbbe", 0.18)
        if i % 2 == 0:
            a, b = ring(i - 0.2, 100, 0), ring(i + 0.2, 100, 0)
            x, y, _ = ring(i, 99, 0)
            f = q.turn(x, y, degrees(atan2(b[1] - a[1], b[0] - a[0])))
            for u in (-3.8, 3.8):
                f.box(u, 1.5, 0, 22, 2.15, 7.5, WHITE)
            f.box(0, 1.5, 17.3, 22, 9.6, 7.5, WHITE)
            f.box(0, 1.5, 9.3, 11.5, 7.1, 7.5, WHITE)
            f.box(0, 6, 0.1, 18, 6.1, 5.2, GLASS)
            f.panel(0, 3.37, 1.2, 4.7, 4.6, DARK)
            f.panel(0, -2.36, 9.8, 10.55, 4.92, LAMP, True)
            for u in (-2.28, 0, 2.28):
                f.panel(u, 3.26, 0.06, 8.7, 0.16, STEEL)
            f.panel(0, -2.36, 18.1, 20.6, 4.2, "#305980")

        # Forty suspension pylons, cantilevered outriggers and catenary stays.
        cap = ring(i, 101.8, 60)
        for j in range(3):
            a = i + j / 3
            q.rod(ring(a, 92, 0.2), ring(a + 1 / 3, 98, 27.7), 0.15, STEEL, 4)
        for j in range(2):
            a = i + 0.5 * j
            belt(a, (89, 7.56), (92.3, 7.68), STEEL, 0.5)
            belt(a, (92.3, 7.68), (92.3, 8.48), WHITE, 0.5)
        q.rod(ring(i, 101.8, 0), cap, 0.55, "#d7d2c5", 8)
        q.rod(ring(i, 100, 34.9), ring(i, 111, 35.1), 0.47, STEEL)
        q.rod(cap, ring(i, 111, 35.1), 0.21, WHITE)
        q.rod(cap, ring(i, 36, 41.55), 0.24, "#c5c6c2")
        q.rod(ring(i, 100, 35.65), ring(i, 35.7, 41.5), 0.31, STEEL)
        m.detail = True
        q.rod(ring(i, 111, 35.1), ring(i, 100, 21), 0.25, STEEL)
        q.rod(ring(i, 100, 33.8), ring(i + 1, 100, 33.8), 0.31, WHITE)
        q.rod(ring(i, 101.8, 55), ring(i + 1, 101.8, 55), 0.105, STEEL)
        m.detail = False

        # Independently arched fabric bays between the radial cable pairs.
        def membrane(j, r):
            u, v = j / 6, r / 8
            return ring(
                i + u,
                100 - 64.3 * v,
                35.65
                + 5.85 * v
                + (2.42 - 1.34 * v) * sin(pi * u) ** 0.7 * (1 - 0.26 * cos(8 * pi * v)),
            )

        for j in range(6):
            for r in range(8):
                if r in (2, 4, 6):
                    a, b = membrane(j, r), membrane(j + 1, r)
                    q.rod(a, b, 0.129, "#889191", 3)
                q.quad(
                    membrane(j, r),
                    membrane(j + 1, r),
                    membrane(j + 1, r + 1),
                    membrane(j, r + 1),
                    "#e1e5e3",
                )
            x, y, z = membrane(j, 0)
            u, v, w = membrane(j + 1, 0)
            q.quad((x, y, z), (u, v, w), (u, v, 35.35), (x, y, 35.35), "#968f85")
            x, y, z = membrane(j, 8)
            u, v, w = membrane(j + 1, 8)
            q.quad((x, y, z), (u, v, w), (u, v, 41.45), (x, y, 41.45), STEEL)
        m.glow = True
        belt(i + 0.12, (35.55, 39.6), (35.55, 40.5), LAMP, 0.72)
        m.glow = False


def millerntor(m):
    q = Part(m, *m.xy(9.96772805, 53.55456568), -24.334432)
    m.osm = ["w34168814", "w52698258", "w52698260"] + [f"w{i}" for i in range(369968881, 369968907)]
    q.box(0, 0, -0.2, 0.15, 102, 148, "#7f7062")
    pitch(q)
    # Frames look toward the playing field. South entrance gets its own façade below.
    for i, (angle, w, d, r, offset) in enumerate(
        [
            (180, 80, 94.5, 61, 0),
            (0, 80, 94.5, 62.55, 0),
            (90, 121, 71.7, 42, 2.6),
            (-90, 121, 79.3, 42.19, -2.6),
        ]
    ):
        f = q.turn(0, 0, angle).turn(offset, d)
        s = f.turn(0, 0, 180)
        n = 8 if i < 2 else 12
        h = 22.5 if i != 0 else 23.6
        depth = d - r
        f.box(0, -8, 0, h - 4, w, 16, "#703e35")
        for side in (-1, 1):
            # Splayed, glazed stand end walls.
            x = side * w / 2
            f.quad((x, -16, 0.1), (x, -depth, 0.1), (x, -depth, 1), (x, -16, 11.3), "#774136")
            f.quad((x, -16, 11.3), (x, -depth, 1), (x, -depth, h - 0.3), (x, -16, h - 2), GLASS)
            # Roll-up access gates on the short ends of each stand.
            end = f.turn(x, -8, -side * 90)
            end.panel(0, 0.15, 0.05, 5.51, 7.8, DARK)
            end.panel(0, 0.21, 0.18, 4.93, 6.6, "#4e5e67")
            for z in range(1, 5):
                end.panel(0, 0.28, z, z + 0.09, 6.6, STEEL)
            end.panel(0, 0.24, 5.23, 5.53, 4.55, LAMP, True)
            for k in range(5):
                a = k / 4
                v = -16 - (depth - 16) * a
                f.rod((x, v, 11.3 - 10.3 * a), (x, v, h - 2 + 1.7 * a), 0.16, STEEL, 4)
        if i == 1:
            s.panel(0, -1.03, 4.7, 17.5, w - 5, "#c1c3ba")
            s.panel(0, -1.15, 5.6, 16.9, w - 9, DARK)
            for j in range(n):
                x = (j + 0.5 - n / 2) * (w - 9) / n
                s.panel(x, -1.27, 5.6, 16.9, 0.54, STEEL)
                s.panel(x + 1.1, -1.22, 7, 9.3, 0.96, WHITE)

        for z in [4.1, 9.1, 14.1]:
            s.panel(0, -0.09, z - 3.5, z, w - 0.5, GLASS)
            s.box(0, 0, z, z + 0.43, w, 0.75, "#bdc1bb")
            if i != 0:
                for j in range(n):
                    x = (j + 0.5 - n / 2) * w / n
                    s.panel(
                        x,
                        -0.2,
                        z - 2.8,
                        z - 0.7,
                        6.8,
                        "#46525a" if (j + int(z)) % 5 else LAMP,
                        (j + int(z)) % 5 == 0,
                    )
        for j in range(n + 1):
            x = (j - n / 2) * w / n
            s.box(x, 0, 0, h - 1.24, 0.69, 1.14, "#754338" if i == 1 else STEEL)
            for u in (-0.34, 0.34):
                f.rod((x + u, 0, h - 4), (x + u, -depth, h - 0.35), 0.2, DARK)
                f.rod((x + u, 0, h - 1.1), (x + u, -depth, h - 0.35), 0.18, STEEL)
            m.detail = True
            for k in range(6):
                a = k / 6
                f.rod(
                    (x, -depth * a, h - 4 + 3.65 * a),
                    (x, -depth * (a + 1 / 6), h - 1.1 + 0.75 * (a + 1 / 6)),
                    0.14,
                    STEEL,
                    4,
                )
            m.detail = False

        def sheet(x, y, x2, y2, z, col):
            def pos(u, v):
                return u, -depth * v, h - 1 + v + z

            f.quad(pos(x, y), pos(x2, y), pos(x2, y2), pos(x, y2), col)

        sheet(-w / 2 - 1, -0.04, w / 2 + 1, 0.78, 0, "#a1aeb5")
        sheet(-w / 2 - 1, 0.78, w / 2 + 1, 1, 0, "#cedfe2")
        for j in range(n * 4 + 1):
            x = (j / (n * 4) - 0.5) * w
            sheet(x - 0.11, 0, x + 0.11, 1, 0.1, "#76878b")
        for j in range(5):
            sheet(-w / 2, 0.78 + j * 0.054, w / 2, 0.787 + j * 0.054, 0.14, "#5e6f73")
        f.box(0, -depth, h - 0.77, h + 0.09, w + 2, 0.5, "#8dc6b0")
        if i == 2:
            for j in range(13):
                x = (j - 6) * 9.55
                f.rod((x, 0, h - 0.68), (x, -depth * 0.51, h + 0.01), 0.22, "#697c83")
        if i == 3:
            # Exposed triangular roof trusses over the Gegengerade.
            for j in range(7):
                x = (j - 3) * 16.84
                top = (x, -9.6, h + 5.25)
                for u, v in [(-8.42, 0), (8.42, 0), (0, -18.7), (0, 0)]:
                    f.rod(top, (x + u, v, h - 1 - v / depth), 0.3, "#c4cdcd")
            f.rod((-50.52, -9.6, h + 5.25), (50.52, -9.6, h + 5.25), 0.23, STEEL)
        if i >= 2:
            for x in (-34, 34):
                for sd in (-4.2, 4.2):
                    a = (x + sd, -depth * 0.77, h + 5.5)
                    f.rod(a, (x + sd, -depth * 0.77, h - 0.5), 0.24, STEEL)
                    f.rod(a, (x + sd, -depth * 0.54, h - 0.58), 0.24, STEEL)
                f.box(x, -depth * 0.77, h + 4.8, h + 6.46, 9.18, 1.17, DARK)
                for k in range(8):
                    f.panel(
                        x + (k - 3.5) * 1.1,
                        -depth * 0.77 - 0.63,
                        h + 5.07,
                        h + 6.21,
                        0.86,
                        LAMP,
                        True,
                    )

        f.box(0, 0.64, h - 4.4, h - 0.85, w + 2, 1.9, "#94a499")
        s.panel(0, -1.7, h - 3.9, h - 1.3, w - 6, GLASS)
        for j in range(n * 2):
            x = (j + 0.5 - n) * w / (n * 2)
            s.panel(x, -1.85, h - 3.95, h - 1.3, 0.16, STEEL)
        for j in range(n):
            x = (j + 0.5 - n / 2) * w / n
            f.panel(x, -16.13, 13.2, h - 4.8, w / n - 0.4, GLASS)
            f.panel(x, -16.22, h - 5.3, h - 4.92, 6.6, LAMP, j % 3 != 1)
        # Stepped terraces and contrasting gangways.
        for j in range(14):
            z = 1 + j * 0.94
            y = -depth + (depth - 8) * j / 14
            f.box(0, y, 0, z, w - 0.1, (depth - 8) / 14, "#693b35" if j % 2 else "#653532")
            if i == 2:
                for k in (-1, 1):
                    for a, col in [
                        (2.5, "#302b2d"),
                        (3.5, "#e1dacf"),
                        (4.5, "#9b3429"),
                        (5.5, "#e1dacf"),
                    ]:
                        f.box(
                            k * a * w / n,
                            y,
                            z - 0.91,
                            z + 0.03,
                            w / n - 0.1,
                            (depth - 8) / 14 + 0.06,
                            col,
                        )
            elif i == 3:
                f.panel(0, y - (depth - 8) / 28 - 0.05, z - 0.71, z - 0.46, w - 0.34, "#c08c84")
            for k in range(n // 2):
                f.box(
                    (k + 0.5 - n / 4) * w * 2 / n,
                    y,
                    z - 0.87,
                    z + 0.06,
                    1.18,
                    (depth - 8) / 14,
                    "#baa48f",
                )
        for j in range(n):
            x = (j + 0.5 - n / 2) * w / n
            f.panel(x, -depth + 0.1, h - 1.72, h - 0.93, 4.9, LAMP, True)
            f.panel(x, -depth - 1.23, 0.2, 1.2, 9.75, "#d6d3bc" if j % 3 else "#a13733")

    front = q.turn(0, -94.5)
    for i in range(-19, 20):
        x = i * 2
        if abs(x) > 8 and abs(abs(x) - 27) > 6:
            front.panel(x, -0.29, 0.1, 14.18, 0.15, "#aeafb0")
            if i % 3 == 1:
                front.panel(x + 0.8, -0.25, 10, 12.41, 1.47, LAMP, True)
    for x in [-27, 0, 27]:
        main = x == 0
        y = -5.85 if main else -1.15
        h = 23.1 if main else 16.8
        front.box(x, y / 2, 0, h, 15.9 if main else 11.6, -y, "#ad5938")
        front.arch(x, y - 0.07, 0, 11 if main else 8, h - 1.45, "#602f25")
        front.arch(x, y - 0.15, 0, 10.2 if main else 7.3, h - 2, GLASS)
        for k in range(-2, 3):
            front.panel(x + k * (1.9 if main else 1.37), y - 0.2, 0, h - 4, 0.14, "#a7ada9")
            front.panel(x + k * (1.9 if main else 1.37), y - 0.17, 0.13, 3.8, 1.25, DARK)
        if main:
            for k in (-2.63, 2.63):
                front.panel(k, y - 0.27, 6.61, 7.21, 2.32, LAMP, True)
        for j in range(3):
            front.panel(x, y - 0.23, 4 + j * 4, 4.4 + j * 4, 10.2 if main else 7.1, "#a8a397")
    front.box(0, -2.94, 23.01, 24.96, 9.2, 5.86, "#ab5736")
    front.disc(0, -6.17, 14.9, 2.34, WHITE)
    front.disc(0, -6.25, 14.9, 1.56, "#ac3129")
    for j in [-1, 0, 1]:
        front.box(j * 3, -3, 24.9, 29, 0.1, 0.1, STEEL)
        front.panel(j * 3 + 1, -3, 27.7, 29, 2, ["#796154", "#b42d2b", "#373435"][j + 1])
    for u in (-1, 1):
        for v in (-1, 1):
            corner = q.turn(u * 49, v * 68, degrees(atan2(-u, v)))
            corner.box(0, 1.5, 0, 3.8, 18, 3, "#754237")
            if u * v < 0:
                for x in (-4, 4):
                    corner.box(x, 1, 0, 11, 0.81, 0.81, STEEL)
                corner.box(0, 1, 7, 14, 12, 1, DARK)
                corner.panel(0, 0.37, 7.5, 13.5, 11, "#3b3e50")
                corner.disc(0, 0.28, 10.5, 2.03, WHITE)
                corner.disc(0, 0.21, 10.5, 1.49, "#ac3129")
            else:
                corner.box(0, 2, 0, 7, 18, 4, "#814934")
                for k in range(6):
                    corner.panel((k - 2.5) * 2.8, -0.08, 4.8, 6.6, 2.1, GLASS)
            q.turn(u * 42, v * 63, degrees(atan2(u, -v))).box(0, 0, 0, 2.4, 21, 0.78, "#744837")


MODELS = {"Volksparkstadion": volkspark, "Millerntor-Stadion": millerntor}

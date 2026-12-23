"""The detached solar skin on Wilhelmsburg's Energiebunker.

The concrete mass, four drums and north-east flue come from LoD3-HH. The
open steelwork is absent from the mesh. The LGV 2026 orthophoto gives the
roof plan and the missing collector at the flue. Elevations and glazing are
interpreted from HHS Planer + Architekten and IBA Hamburg project photos:
https://www.hhs.ag/projekte/energiebunker-47
https://www.internationale-bauausstellung-hamburg.de/projekte/energiebunker/projekt/energiebunker.html
"""

import math


def decorate(m):
    # The retained survey faces are labelled coarse. The ordinary generated
    # windows have no counterpart in the thick concrete of the bunker.
    m.tris[:] = [face for face in m.tris if not face[-1]]
    m.detail = m.glow = False
    # Use the long south wall as the x-axis. All dimensions below are metres.
    yaw = -math.atan(0.0768)
    c, s = math.cos(yaw), math.sin(yaw)

    def point(x, y, z):
        return c * x - s * y, s * x + c * y, z

    def box(x, y, z, width, depth, height, paint):
        m.box(point(x, y, z), (width, depth, height), paint, math.degrees(yaw))

    steel, zinc = "#667987", "#bccbd1"
    frame, dark = "#384e5d", "#263846"

    def brace(x, y0, z0, y1, z1):
        # A diagonal web member, with its narrow side in the x direction.
        dy, dz = y1 - y0, z1 - z0
        length = math.hypot(dy, dz)
        u, v = -dz * 0.095 / length, dy * 0.095 / length
        a, b = x - 0.1, x + 0.1
        for sign in (-1, 1):
            face = [
                point(x + sign * 0.1, y + f * u, z + f * v)
                for y, z, f in ((y0, z0, 1), (y0, z0, -1), (y1, z1, -1), (y1, z1, 1))
            ]
            m.quad(*face, steel)
            m.quad(
                point(a, y0 + sign * u, z0 + sign * v),
                point(b, y0 + sign * u, z0 + sign * v),
                point(b, y1 + sign * u, z1 + sign * v),
                point(a, y1 + sign * u, z1 + sign * v),
                zinc,
            )

    def collector(x0, x1, y, z, depth, rise, sections, glass):
        # North edge is higher. The exposed silver underside is visible
        # through the gaps when the camera drops to terrace level.
        def at(x, t, offset=0.0):
            return point(x, y + depth * t, z + rise * t + offset)

        p = [at(x0, 0), at(x1, 0), at(x1, 1), at(x0, 1)]
        q = [at(x0, 0, -0.14), at(x1, 0, -0.14), at(x1, 1, -0.14), at(x0, 1, -0.14)]
        m.quad(*p, glass)
        m.quad(*reversed(q), steel)
        for i in range(4):
            m.quad(p[i - 1], p[i], q[i], q[i - 1], zinc if i < 2 else frame)
        m.detail = True
        for i in range(1, sections):
            u = x0 + (x1 - x0) * i / sections
            m.quad(
                at(u - 0.035, 0, 0.04),
                at(u + 0.035, 0, 0.04),
                at(u + 0.035, 1, 0.04),
                at(u - 0.035, 1, 0.04),
                "#90a8be",
            )
        m.quad(at(x0, 0.958, 0.034), at(x1, 0.958, 0.034), at(x1, 1, 0.034), at(x0, 1, 0.034), zinc)
        m.detail = False

    # Low entrance plinth below the old gun platform.
    box(0, 0, 3.18, 60.8, 60.8, 6.36, "#a9a9a4")
    box(0, 0, 6.4, 60.9, 60.9, 0.18, "#cfcdc4")
    # Crown of the old gun pits and the thin terrace rail.
    m.detail = True
    for side in (-1, 1):
        for h in (30.48, 30.91):
            box(side * 29.31, 0, h, 0.10, 53.8, 0.10, zinc)
            box(0, side * 29.34, h, 53.8, 0.10, 0.10, zinc)
        for t in range(-27, 28, 3):
            box(side * 29.31, t, 30.4, 0.115, 0.115, 1.14, steel)
            box(t, side * 29.34, 30.4, 0.115, 0.115, 1.14, steel)
    for x, y, radius in (
        (-14.63, 14.94, 11.46),
        (-14.63, -15.00, 11.46),
        (15.20, -15.4, 10.79),
        (15.14, 15.14, 10.94),
    ):
        for i in range(40):
            a, b = math.tau * i / 40, math.tau * (i + 1) / 40

            def edge(angle, h):
                return point(
                    x + (radius + 0.16) * math.cos(angle), y + (radius + 0.16) * math.sin(angle), h
                )

            for h, thickness, tone in ((40.5, 0.15, "#9d9c99"), (41.8, 0.33, "#d4d3c8")):
                m.quad(edge(a, h), edge(b, h), edge(b, h + thickness), edge(a, h + thickness), tone)
    m.detail = False

    # The steel roof is borne by trestles above the existing concrete.
    for x in (-20.8, -10.4, 0, 10.4, 20.8):
        box(x, -3.4, 46.47, 0.35, 54.0, 0.53, steel)
        box(x, -3.4, 44.55, 0.28, 54.0, 0.28, frame)
        for y in (-18, 0, 18):
            # Shafts continue into the surveyed roof below the truss.
            box(x, y, 41.3, 0.45, 0.45, 7.3, steel)
        m.detail = True
        for i in range(18):
            y = -30.4 + i * 3
            a, b = (44.55, 46.47) if i % 2 else (46.47, 44.55)
            brace(x, y, a, y + 3, b)
        m.detail = False
    for y in (-30, -18, 0, 18, 23):
        box(0, y, 46.68, 43.9, 0.34, 0.31, zinc)

    # Sixteen banks of solar thermal collectors in four bays. The flue
    # pierces the north-east bay, leaving one collector position clear.
    for i in range(16):
        box(0, -29.37 + i * 3.23, 46.92, 43.83, 0.20, 0.43, steel)
        for j in range(4):
            if (i, j) == (13, 3):
                continue
            x = -22 + 11 * j
            paint = ("#455f80", "#506f91", "#3c5876", "#486685")[(i + 3 * j) % 4]
            collector(x + 0.12, x + 10.88, -29.45 + i * 3.23, 47.15, 2.44, 1.26, 5, paint)

    # Vertical array on the south side. A clear slot between the louvers
    # and the terrace edge keeps the concrete silhouette legible.
    for x in (-19, -11.4, -3.8, 3.8, 11.4, 19):
        box(x, -30.52, 29.5, 0.31, 0.3, 35.6, steel)
        for h in (12.2, 20.3, 29.55, 37.5, 46.55):
            box(x, -27, h, 0.29, 7.3, 0.33, frame)
        m.detail = True
        for z in (12.2, 20.3, 37.5):
            brace(x, -30.5, z, -23, z + 6.9)
        m.detail = False
    for i in range(18):
        z = 11.8 + i * 2.045
        collector(-22.7, 22.7, -31.82, z, 1.36, 0.69, 25, "#254869")
        box(0, -30.55, z + 0.65, 45.4, 0.26, 0.21, steel)

    # The only tall opening on the west wall is a staircase cut into the
    # concrete. Its floor lines and the narrow east/west slits read at night.
    box(-23.19, -5.3, 14.55, 0.2, 6.45, 15.1, frame)
    for i in range(6):
        m.glow = i in (0, 1, 4)
        box(-23.32, -5.3, 8.29 + i * 2.49, 0.08, 6.08, 2.32, "#6586a3")
    m.glow = False
    for y in (-5.85, -4.7):
        box(-23.39, y, 14.55, 0.12, 0.12, 14.9, steel)
    for side in (-1, 1):
        for y in (-26.5, 0, 26.5):
            width = 4.1 if y == 0 else 2.5
            m.glow = y == 0
            box(30.47 * side, y, 1.96, 0.18, width, 3.88, "#526d83")
            m.glow = False
            box(30.58 * side, y, 1.96, 0.1, 0.11, 3.88, steel)
        for x in (-12, -8, -3, 0, 3, 8, 12):
            box(x, side * 23.22, 20.52, 0.78, 0.19, 0.65, dark)
        for y in (1.7, 9.1):
            box(side * 23.14, y, 20.52, 0.18, 0.92, 0.74, dark)
        for offset in (-5.1, 5.1):
            box(23.12 * side, offset, 17.68, 0.15, 0.12, 21.23, "#777f82")
            box(offset, 23.17 * side, 17.68, 0.12, 0.15, 21.23, "#777f82")

        # Horizontal joints in the poured concrete and recessed grille strips.
        m.detail = True
        for z in (14.2, 21.5, 28.5):
            box(23.08 * side, 0, z, 0.13, 46.10, 0.091, "#a29e96")
            box(0, 23.13 * side, z, 46.09, 0.27, 0.091, "#a29e96")
        for y in (-10, 10):
            box(30.47 * side, y, 3.2, 0.14, 0.12, 6.4, "#81817b")
            box(y, 30.47 * side, 3.2, 0.12, 0.14, 6.4, "#81817b")
        m.detail = False
    for y, z, width in ((2, 16, 2.0), (1.7, 23.4, 1)):
        for i in range(5):
            box(-23.19, y, z + 0.32 * i, 0.17, width, 0.23, "#808587")

    # The café's panoramic, tapering window follows the north-west drum.
    def rim(t, level):
        a = math.radians(58 + t * 7.3)
        return point(-14.63 + 11.53 * math.cos(a), 14.94 + 11.53 * math.sin(a), level)

    def height(t):
        return 30.15 + min(3.2, (16 - t) * 0.47)

    m.detail = True
    for i in range(16):
        m.glow = i % 5 != 3
        lo, hi = i + 0.03, i + 0.96
        m.quad(rim(lo, 30.14), rim(hi, 30.14), rim(hi, height(hi)), rim(lo, height(lo)), "#52738a")
        m.glow = False
    m.detail = False

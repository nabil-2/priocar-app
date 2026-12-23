"""Architectural details for the citywide survey models. All lengths are metres."""

import math


# Window material, bay pitch, floor height and clear width as a fraction of pitch.
BAYS = {
    "villa": ("#58687a", 3.25, 3.85, 0.42),
    "hall": ("#597789", 5.2, 6.4, 0.72),
    "factory": ("#475c70", 3.65, 4.65, 0.64),
    "barn": ("#605451", 4.4, 4.2, 0.31),
    "tower": ("#495970", 3.7, 5.2, 0.29),
    "gothic": ("#405870", 4.5, 8.3, 0.47),
}


def aperture(m, point, x, z, half, height, pane, seed, style):
    """Sills, stone arches, tracery and panes on the actual plane of a wall."""
    a, b = x - half, x + half
    bottom, top = z - height, z + height
    stone = "#ddc7aa" if style != "villa" else "#f8edd7"

    def panel(x0, x1, z0, z1, material, depth):
        m.quad(
            point(x0, z0, depth),
            point(x1, z0, depth),
            point(x1, z1, depth),
            point(x0, z1, depth),
            material,
        )

    # Work in the already-tested opening rectangle so neither a cornice
    # nor an arch can run across a pitched roof or into a courtyard.
    if style in ("church", "gothic"):
        spring = top - min(half * 1.31, height * 0.71)
        panel(a, b, bottom, spring, pane, 0.12)
        for side in (-1, 1):
            foot = x + side * half
            knee = x + side * half * 0.79
            upper = spring + (top - spring) * 0.52
            m.tri(point(x, spring), point(foot, spring), point(knee, upper), pane)
            m.tri(point(x, spring), point(knee, upper), point(x, top), pane)
        m.glow = False
        panel(x - 0.061, x + 0.061, bottom, top - 0.15, stone, 0.165)
        panel(a, b, bottom, bottom + 0.13, stone, 0.17)
        if height > 2.45:
            panel(a, b, z + 0.24, z + 0.34, "#97867f", 0.165)
    else:
        panel(a, b, bottom, top, pane, 0.104)
        m.glow = False
        if style == "barn":
            panel(a, b, z - 0.04, z + 0.04, "#f4e3c2", 0.145)
            panel(x - 0.046, x + 0.046, bottom, top, "#f4e3c2", 0.145)
        if style in ("villa", "barn", "factory", "arcade") and half > 0.43:
            panel(a, b, bottom, bottom + 0.135, stone, 0.18)
            if style == "villa":
                panel(a, b, top - 0.17, top, stone, 0.17)
                panel(x - 0.048, x + 0.048, bottom, top, stone, 0.144)
            if style == "factory":
                panel(a, b, z + height * 0.29, z + height * 0.29 + 0.087, "#83776b", 0.145)
        elif style == "brick" and z < 5:
            panel(a, b, top - 0.18, top, "#edc299", 0.15)
        elif style in ("music", "hall") and half > 0.78:
            panel(x - 0.05, x + 0.05, bottom, top, "#b4bec7", 0.16)
    m.glow = False


def drum(m, centre, radius, bottom, top, count, material="#4b5765", alternate=False):
    """Glazed openings tangent to a round water tower or lantern."""
    width = math.pi * radius / count * 0.86
    for i in range(count):
        theta = math.tau * (i + 0.5) / count
        normal = math.cos(theta), math.sin(theta)

        def at(u, z):
            return (
                centre[0] + radius * normal[0] - u * normal[1],
                centre[1] + radius * normal[1] + u * normal[0],
                z,
            )

        m.glow = (i * 13 + int(top)) % 9 < 2
        x = width * (0.27 if alternate and i % 2 else 0.5)
        m.quad(at(-x, bottom), at(x, bottom), at(x, top), at(-x, top), material)
        m.glow = False
        m.quad(
            at(-x, bottom), at(x, bottom), at(x, bottom + 0.12), at(-x, bottom + 0.12), "#ddc09a"
        )


def embellish(m, osm):
    """Small-scale shapes absent in the survey. Centres are relative to its footprint."""

    def band(c, r, z, h, tone):
        m.frustum(c, z, z + h, r, r, 40, tone)

    stone = "#d6b69b"
    if osm == "w32613952":  # Groß Sand, copper cupola above a projecting brick cornice
        c = (0.08, 0.08)
        for z in (4.8, 24.7, 34.8):
            band(c, 7.79, z, 0.36, "#8a594b")
        band(c, 7.94, 25.2, 0.28, stone)
        band(c, 7.84, 35.25, 0.26, stone)
        for z in (7.2, 13.1, 19.3):
            drum(m, c, 7.74, z, z + 1.6, 8, alternate=True)
        drum(m, c, 7.74, 28.5, 32, 16)
        m.frustum(c, 35.72, 39.05, 7.94, 6.7, 44, "#77a59a")
        m.frustum(c, 39, 42.8, 6.72, 3.47, 44, "#7caea2")
        m.frustum(c, 42.75, 43.96, 3.5, 0.15, 44, "#679994")
    elif osm == "w144933805":  # Sander Dickkopp
        c = (0.09, -0.07)
        for z in (3.4, 9.7, 15.4):
            drum(m, c, 4.85, z, z + 1.5, 6)
        for z in (20.2, 29.68):
            band(c, 6, z, 0.32, "#805242")
        drum(m, c, 5.94, 24, 27.1, 15)
        band(c, 6.04, 30, 0.22, stone)
    elif osm == "w51366015":  # Barmbek
        c = (-13.72, -2.35)
        band(c, 6.94, 27.63, 0.37, stone)
        drum(m, c, 6.93, 24.1, 26.9, 15)
        drum(m, c, 6.29, 30.42, 33.25, 16)
    elif osm == "w37229036":  # Alster mosque, soften the stepped survey dome
        c = (-6.25, -0.87)
        for i in range(10):
            a, b = math.pi * i / 20, math.pi * (i + 1) / 20
            m.frustum(
                c,
                9.34 + 8.9 * math.sin(a),
                9.34 + 8.9 * math.sin(b),
                6.99 * math.cos(a),
                6.99 * math.cos(b),
                40,
                "#48a7ac",
            )
        m.frustum(c, 18.18, 19.68, 0.18, 0.05, 10, "#e1c07a")

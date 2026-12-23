"""Reconstruct the shaft, tank and galleries of two Hamburg water towers.

The LoD3-HH envelopes take the widest overhang straight down to the ground.
Preserve surveyed placement, heights, annexes and the Bergedorf dome. Fit the
recessed supports and galleries from elevations and LGV Hamburg DOP 2026.
Reference pictures for proportions and materials, not included in the asset:
https://de.wikipedia.org/wiki/Wasserturm_(Bahnbetriebswerk_Hamburg-Altona)
https://de.wikipedia.org/wiki/Wasserturm_Hamburg-Bergedorf
"""

from math import sin, tau

import numpy as np

from mesh import Mesh, color
from signature import _Site
from water import arch, band, polar, rail, stripe, turn

GLASS = "#354d5c"
SLATE = "#4c5a62"
STONE = "#ece3d4"
BRICK = "#ab6044"


def _shaft_fin(m, angle):
    # Four fins project farther from the stair shaft towards the top.
    left, right = [
        [
            polar(angle, radius, z, offset)
            for radius, z in ((1.85, 0), (3.08, 0), (4.39, 22.61), (1.85, 22.61))
        ]
        for offset in (-0.34, 0.34)
    ]
    m.quad(*left, "#96918a")
    m.quad(*reversed(right), "#96918a")
    for j in range(3):
        m.quad(left[j], right[j], right[j + 1], left[j + 1], "#a69f95")


def _railway(m):
    # Altona. Flat-bottomed concrete cylinder inside a tapered jacket.
    turn(
        m,
        [
            (0, 2.66),
            (0.84, 2.66, "#676762"),
            (1.02, 2.26, "#8d8982"),
            (22.52, 2.26, "#898680"),
            (22.52, 5.85, "#595550"),
            (22.78, 5.85, "#6a6661"),
            (33.66, 6.73, ["#968f85", "#9d958c", "#999287"]),
            (33.76, 6.94, "#85847f"),
            (33.94, 6.94, "#a9aeae"),
            (33.94, 6.18, "#7b766f"),
            (36.03, 6.18, "#425867"),
            (36.03, 7.79, SLATE),
            (36.31, 7.79, "#415560"),
            (36.96, 0.34, "#727979"),
        ],
    )
    m.frustum((0, 0), 36.95, 37, 0.36, 0.12, 16, "#9d9f9e")
    for i in range(4):
        a = tau * (i / 4 + 8 / 360)
        _shaft_fin(m, a)
        for j in range(5):
            z = 2.3 + j * 3.8
            theta = a + tau / 8
            stripe(m, theta, z, 2.29, z + 1.52, 2.29, 0.65, GLASS)
            stripe(m, theta, z + 0.85, 2.31, z + 0.93, 2.31, 0.68, "#b8b6a8")
    # The window band is recessed under the projecting, almost level roof.
    for i in range(48):
        a = tau * i / 48
        p = polar(a, 6.49, 34.98)
        m.box(p, (0.76, 0.14, 2.1), "#9caeaa", 360 * i / 48)
        if i % 11 == 2:
            m.glow = True
            stripe(m, a + tau / 96, 34.32, 6.21, 35.66, 6.21, 0.53, GLASS)
            m.glow = False
    m.detail = True
    rail(m, 33.94, 6.91, 48)
    band(m, 34.38, 6.19, 34.47, 6.19, "#a5a297")
    band(m, 35.65, 6.19, 35.71, 6.19, "#a5a297")
    # The shuttering joints are subtle and follow the taper of the tank.
    for j in range(1, 8):
        z, r = 22.78 + j * 1.36, 5.87 + j * 0.11
        band(m, z, r, z + 0.045, r + 0.0036, "#827e78")
    m.detail = False


def _entrance(m):
    # Rusticated portal with a round arch under the triangular pediment.
    f = _Site(m, yaw=-91).at(0, -5.22)
    f.box(0, 0.35, 2.89, 3.54, 1.3, 5.78, STONE)
    f.arch(0, 0.13, 2.03, 4.14, "#997f65", 0.33)
    f.arch(0, 0.16, 1.81, 3.99, "#3d4748", 0.38)
    f.panel(0, 0.18, 1.60, 2.95, "#787770", 0.413)
    for side in (-1, 1):
        for j in range(10):
            f.box(1.43 * side, -0.335, 0.28 + j * 0.515, 0.83, 0.145, 0.466, "#f7efdf")
        for z in (0.38, 1.64):
            f.panel(side * 0.39, z, 0.55, 0.99, GLASS, 0.45, lit=z > 1)
    f.box(0, -0.02, 5.27, 3.86, 0.98, 0.18, "#bca98f")
    f.box(0, -0.02, 5.46, 3.97, 1.03, 0.22, STONE)
    f.face([(-1.91, -0.41, 5.53), (1.91, -0.41, 5.53), (0, -0.41, 6.48)], STONE)
    for side in (-1, 1):
        f.face(
            [
                (0, -0.55, 6.64),
                (2.09 * side, -0.55, 5.59),
                (2.09 * side, 0.91, 5.59),
                (0, 0.91, 6.64),
            ],
            SLATE,
        )
        f.face(
            [
                (0, -0.55, 6.64),
                (2.09 * side, -0.55, 5.59),
                (2.09 * side, -0.55, 5.46),
                (0, -0.55, 6.51),
            ],
            "#bca98f",
        )
    f.disk(0, 5.88, 0.225, "#b69e76", 0.47, 10)
    for i in range(3):
        f.box(0, -0.68 - i * 0.22, 0.19 - i * 0.065, 3.12, 0.34, 0.15, "#a29a8c")


def _bergedorf(m):
    # Bergedorf. Retain the dormers and measured curvature of the slate
    # roof; restore the stepped lantern, gallery railing and tapered shaft.
    saved = []
    for a, b, c, *_ in m.tris:
        z = [a[2], b[2], c[2]]
        if min(z) > 26.43 and 26.68 < max(z) < 31.61:
            saved.append((a, b, c, color(SLATE), 0, False))
        elif min(z) > 2.7 and max(z) < 3.3:
            saved.append((a, b, c, color("#686e6c"), 0, False))
    m.tris[:] = saved
    # The free-standing rectangular canopy by the entrance has no posts
    # in the survey. Add its four corner supports beneath the sloping roof.
    for x, y, z in [
        (-7.35, -2.62, 2.84),
        (-6.96, -8.32, 3.04),
        (-4.67, -8.14, 2.94),
        (-5.18, -2.46, 2.84),
    ]:
        m.box((x, y, z / 2), (0.16, 0.16, z), SLATE)
    turn(
        m,
        [
            (0, 5.15),
            (0.57, 5.15, "#9d8c73"),
            (0.78, 5.02, "#c7b191"),
            (5.72, 4.77, BRICK),
            (5.72, 4.87, "#954e3b"),
            (6.12, 4.87, STONE),
            (6.22, 4.74, "#976040"),
            (12.24, 4.41, BRICK),
            (12.37, 4.52, "#83432e"),
            (12.57, 4.52, "#be6c46"),
            (12.64, 4.38, "#81402b"),
            (17.70, 4.04, "#ad674e"),
            (17.86, 4.22, "#783b2d"),
            (18.71, 4.22, "#874a36"),
            (18.89, 4.42, BRICK),
            (19.16, 4.42, "#874a36"),
            (19.24, 4.02, "#c5b7a5"),
            (19.85, 4.16, "#cfc3b3"),
            (20.36, 4.43, "#dcd0c1"),
            (21.05, 5.02, "#e5dcd0"),
            (21.19, 5.08, "#c7bcac"),
            (25.49, 5.08, "#f5ede4"),
            (25.73, 5.19, "#d4c9ba"),
            (25.91, 5.33, "#fcf4e7"),
            (26.11, 5.31, "#ded1c2"),
            (26.32, 5.62, STONE),
        ],
    )
    # The source contains an annular eave and a hole for the stairwell.
    m.frustum((0, 0), 26.31, 26.56, 5.61, 5.52, 48, STONE)
    m.frustum((0, 0), 26.54, 26.68, 5.54, 5.54, 48, "#665d55")
    # Four small glazed dormers are offset from the cardinal directions.
    for i, radius in enumerate((4.48, 4.42, 4.36, 4.45)):
        a = tau * (i / 4 + 0.026)
        stripe(m, a, 27.56, radius, 28.30, radius, 0.94, "#748b88")
        stripe(m, a, 27.65, radius + 0.035, 28.19, radius + 0.035, 0.68, "#233641")
        stripe(m, a, 27.60, radius + 0.06, 28.25, radius + 0.06, 0.058, "#738f89")
    _entrance(m)
    for i in range(8):
        a = tau * (i / 8 - 1 / 360)
        for z, lo, hi in [(7.89, 4.69, 4.56), (14.04, 4.34, 4.20)]:
            stripe(m, a, z, lo, z + 2.25, hi, 1.24, "#683a30")
            m.glow = i in (0, 4) and z < 10
            stripe(m, a, z + 0.09, lo + 0.033, z + 2.16, hi + 0.033, 1.0, GLASS)
            m.glow = False
            stripe(m, a, z, lo + 0.075, z + 2.25, hi + 0.075, 0.065, "#c4b099")
            for j in range(1, 4):
                t = j / 4
                r = lo + t * (hi - lo) + 0.083
                stripe(m, a, z + t * 2.25, r, z + t * 2.25 + 0.068, r, 1.06, "#bba690")
    m.detail = True
    for i in range(56):
        a = tau * i / 56
        arch(m, a, 4.231, 17.92, 0.31, 18.55, STONE)
        m.box(
            polar(a + tau / 112, 4.24, 18.47), (0.265, 0.17, 0.55), "#a46143", 360 * (i + 0.5) / 56
        )
    m.detail = False
    for i in range(16):
        a = tau * (i / 16 - 1 / 360)
        arch(m, a, 5.11, 22.72, 0.80, 24.47, "#dbcdbb")
        m.glow = i % 5 == 1
        arch(m, a, 5.15, 22.83, 0.56, 24.34, GLASS)
        m.glow = False
        stripe(m, a, 22.70, 5.18, 22.82, 5.18, 0.94, "#b7ada0")
        m.detail = True
        stripe(m, a, 23.5, 5.18, 23.57, 5.18, 0.59, STONE)
        # Shallow scalloped stucco between the tank windows.
        for j in range(8):

            def arc(t):
                return polar(a + (t - 0.5) * tau / 16, 5.106, 24.44 + 0.31 * sin(t * tau / 2))

            p, q = arc(j / 8), arc((j + 1) / 8)
            m.quad(p, q, (*q[:2], q[2] + 0.086), (*p[:2], p[2] + 0.086), "#d7c8b7")
        m.detail = False
    m.frustum((0, 0), 31.53, 31.72, 2.34, 2.38, 40, SLATE)
    rail(m, 31.72, 2.31, 32)
    m.frustum((0, 0), 31.7, 35.85, 1.37, 1.34, 24, STONE)
    for i in range(12):
        a = tau * i / 12
        stripe(m, a, 32, 1.39, 35.87, 1.36, 0.097, "#c1b6a8")
        if i % 4 == 0:
            stripe(m, a, 31.74, 1.4, 33.27, 1.39, 0.57, GLASS)
    m.frustum((0, 0), 35.81, 36.03, 1.61, 1.61, 32, "#40474b")
    m.frustum((0, 0), 36.03, 36.49, 1.61, 0.14, 32, SLATE)
    m.frustum((0, 0), 36.48, 36.99, 0.07, 0.045, 8, "#474951")


def decorate(m, osm):
    if osm == "w52829066":
        # The surveyed roof apex fixes the centre even though the annex
        # shifts the overall footprint centroid slightly northwest.
        x, y, _ = max((p for t in m.tris for p in t[:3]), key=lambda p: p[2])
        m.tris[:] = [
            face
            for face in m.tris
            if all(5 < p[1] and p[2] < 2.6 and p[0] < -1.35 for p in face[:3])
        ]
        # Close the back of the low equipment hut behind the original cylinder.
        for a, b in [((-3.17, 5.76), (-3.12, 5.8)), ((-3.12, 5.8), (-1.37, 6.4))]:
            m.quad((*a, 0), (*b, 0), (*b, 2.5), (*a, 2.5), "#999a94")
        tower = Mesh()
        _railway(tower)
        shift = np.array([x, y, 0.0])
        for a, b, c, *style in tower.tris:
            m.tris.append((a + shift, b + shift, c + shift, *style))
    elif osm == "w241963452":
        _bergedorf(m)
    else:
        raise ValueError(f"Unknown water tower {osm}")

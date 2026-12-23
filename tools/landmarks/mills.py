"""Windmill upper works in the local metre frame of the surveyed mill bases.

The city survey includes the galleries but omits moving parts. It also
represents the Bergedorf smock as a straight prism and merges Reitbrook's
cap and axle into the tower. Rebuild only the parts above the galleries.
The wind and the resting positions of the sails are illustrative.
"""

from math import cos, radians, sin, tau

import numpy as np

UP = np.array([0.0, 0.0, 1.0])
CREAM = "#f4edd9"
WOOD = "#544941"
GREEN = "#27705d"


def _beam(m, a, b, width, material):
    """Square timber between arbitrary 3D points, including inclined stays."""
    direction = b - a
    direction /= np.linalg.norm(direction)
    u = np.cross(direction, UP if abs(direction[2]) < 0.99 else (1, 0, 0))
    u *= 0.5 * width / np.linalg.norm(u)
    v = np.cross(direction, u)
    offsets = (u + v, v - u, -u - v, u - v)
    m.quad(*(b + p for p in offsets), material)
    m.quad(*(a + p for p in reversed(offsets)), material)
    for i, p in enumerate(offsets):
        q = offsets[i - 1]
        m.quad(a + q, a + p, b + p, b + q, material)


def _ring(c, radius, angle, n=8):
    return [
        c + radius * np.array([cos(t), sin(t), 0.0])
        for t in (radians(angle) + i * tau / n for i in range(n))
    ]


def _walkway(m, c, r, angle, rail, steps):
    edge = _ring(c, r, angle)
    m.extrude([p[:2] for p in edge], c[2] - 0.24, c[2], WOOD, "#96816a")
    for i, p in enumerate(edge):
        m.tri(c - 0.24 * UP, p - 0.24 * UP, edge[i - 1] - 0.24 * UP, WOOD)
    if steps:
        # Wooden stair and handrails down to the lower deck in Bergedorf.
        a = (edge[4] + edge[5]) * 0.5
        b = c + 1.52 * (a - c) - UP * 4.13
        length = np.linalg.norm(edge[5] - edge[4])
        w = (edge[5] - edge[4]) / length * 0.96
        for sign in (-1, 1):
            t = w * sign
            _beam(m, a + t, b + t, 0.19, WOOD)
            _beam(m, a + t + UP, b + t + UP, 0.11, WOOD)
            for x in (a, (a + b) * 0.5, b):
                _beam(m, x + t, x + t + UP, 0.10, WOOD)
        m.detail = True
        # The lower terrace follows the separate surveyed annex.
        deck = [
            np.array([x, y, 2.15])
            for x, y in ((-8.46, 1.48), (-8.77, -10.53), (-3.17, -10.70), (-3.05, -6.27))
        ]
        for x, y in zip(deck, deck[1:]):
            n = round(np.linalg.norm(x - y) / 1.46)
            for i in range(n + 1):
                post = x + (y - x) * i / n
                _beam(m, post, post + UP, 0.084, WOOD)
            for z in (0.54, 1.0):
                _beam(m, x + z * UP, y + z * UP, 0.093, WOOD)
        for i in range(18):
            m.box(a + (b - a) * (i + 0.5) / 18, (1.92, 0.23, 0.12), "#aa8466", angle + 112.5)
    m.detail = True
    for i, p in enumerate(edge):
        q = edge[i - 1]
        heel = c + 0.55 * (p - c) - UP * 3.2
        _beam(m, p, heel, 0.17, rail)
        if rail == CREAM:
            for j in (i - 1, (i + 1) % 8):
                _beam(m, (p + edge[j]) * 0.5, (heel * 0.75 + p * 0.25), 0.105, rail)
        for t in (0, 0.33, 0.67):
            foot = p + (q - p) * t
            _beam(m, foot, foot + UP, 0.10, rail)
        for z in (0.48, 1):
            if steps and i == 5:
                _beam(m, p + z * UP, a + w + z * UP, 0.10, rail)
                _beam(m, q + z * UP, a - w + z * UP, 0.10, rail)
            else:
                _beam(m, p + z * UP, q + z * UP, 0.10, rail)
    m.detail = False


def _smock(m, c, angle, profile, wall, plinth):
    """Octagonal tower, with opening frames following the slope of each face."""
    rings = [_ring(c + z * UP, r, angle) for z, r in profile]
    for j, (base, top) in enumerate(zip(rings, rings[1:])):
        for i in range(8):
            a, b, d, e = base[i - 1], base[i], top[i - 1], top[i]
            if j == 0 and plinth > 0:
                t = plinth / (d[2] - a[2])
                u, v = a + t * (d - a), b + t * (e - b)
                m.quad(a, b, v, u, CREAM)
                m.quad(u, v, e, d, wall)
                _beam(m, u, v, 0.12, WOOD)
            else:
                m.quad(a, b, e, d, wall)
            m.detail = True
            _beam(m, a, d, 0.073, "#884f40" if not plinth else WOOD)
            door = j == 0 and i == 5
            window = (j == 0 and i % 2 and plinth < 1 and not door) or (j > 0 and i % 2 == 0)
            if door or window:
                along = b - a
                along /= np.linalg.norm(along)
                outward = 0.048 * np.cross(along, UP)
                midpoint = 0.5 * (a + b) + outward
                slope = 0.5 * (d + e - a - b) / (d[2] - a[2])
                bottom = midpoint + slope * ((d[2] - a[2]) * 0.44 if window else 0.01)
                high = bottom + slope * (0.84 if window else 1.88)
                w = along * (0.32 if window else 0.54)
                m.glow = window
                m.quad(bottom - w, bottom + w, high + w, high - w, "#42566a" if window else GREEN)
                m.glow = False
                for x in (-w, w):
                    _beam(m, bottom + x, high + x, 0.094, CREAM)
                for p in (bottom, high):
                    _beam(m, p - w, p + w, 0.102, CREAM)
                if window:
                    _beam(m, bottom, high, 0.064, CREAM)
                    mid = (bottom + high) * 0.5
                    _beam(m, mid - w, mid + w, 0.054, CREAM)
            m.detail = False


def _cap(m, c, front, right, r, mat, trim):
    # A rounded, overhanging Dutch cap with a gable over the windshaft.
    m.frustum(c[:2], c[2] - 0.24, c[2], r, r, 20, trim)
    stages = [(0.0, 1.0), (0.79, 0.96), (1.72, 0.79), (2.43, 0.47), (2.76, 0.12)]
    for (z, a), (h, b) in zip(stages, stages[1:]):
        m.frustum(c[:2], c[2] + z, c[2] + h, r * a, r * b, 20, mat)
    if trim == "#cadbcf":
        m.detail = True
        for (z, a), (h, b) in zip(stages, stages[1:]):
            for p, q in zip(_ring(c + z * UP, r * a, 0, 10), _ring(c + h * UP, r * b, 0, 10)):
                _beam(m, p, q, 0.068, "#36594e")
        m.detail = False
    eave = c + r * front
    gable = [
        eave + w * right + z * UP
        for w, z in ((-0.98, 0), (0.98, 0), (0.98, 1.48), (0, 2.12), (-0.98, 1.48))
    ]
    m.tri(*gable[2:], trim)
    m.quad(gable[0], gable[1], gable[2], gable[4], trim)
    for i, p in enumerate(gable):
        q = gable[i - 1]
        m.quad(p, q, q - 2.1 * front, p - 2.1 * front, mat)
        _beam(m, p, q, 0.12, CREAM)


def _sails(m, hub, front, right, span, start, shutters, spar, edge, blade):
    # The tilted shaft keeps the lower sails clear of the widening tower.
    axis = front * cos(0.128) + UP * sin(0.128)
    up = UP * cos(0.128) - front * sin(0.128)
    _beam(m, hub - 3.1 * axis, hub + 0.42 * axis, 0.64, WOOD)
    _beam(m, hub - 0.32 * axis, hub + 0.34 * axis, 0.89, GREEN)
    _beam(m, hub + 0.34 * axis, hub + 0.49 * axis, 0.26, "#dfae69")
    for i in range(4):
        t = radians(start + i * 90)
        spoke = up * cos(t) + right * sin(t)
        across = right * cos(t) - up * sin(t)
        centre = hub + ((i % 2) - 0.5) * 0.28 * axis

        def at(r, x=0.0, z=0.0):
            return centre + r * spoke + x * across + z * axis

        w = span * 0.148
        _beam(m, at(0.18), at(span), 0.255, spar)
        _beam(m, at(1.79, w * 0.63), at(span, w), 0.095, edge)
        _beam(m, at(1.79, w * 0.39), at(span, w * 0.67), 0.057, edge)
        # Leading board with a tapered, brightly edged brake strip.
        m.quad(at(1.15), at(span), at(span, -0.41, 0.15), at(1.15, -0.22, 0.09), edge)
        _beam(m, at(1.15, -0.24, 0.09), at(span, -0.41, 0.15), 0.085, spar)
        for k in range(shutters):
            f = k / (shutters - 1)
            r = 1.79 + (span - 1.79) * f
            x = w * (0.63 + 0.37 * f)
            m.detail = k % 4 != 0 and k < shutters - 1
            _beam(m, at(r), at(r, x), 0.082, blade)
            # Open blades have visible daylight between tilted louvres.
            m.quad(
                at(r, 0.08), at(r, x), at(r - 0.095, x, -0.16), at(r - 0.095, 0.08, -0.16), blade
            )
        m.detail = False


def _fantail(m, c, front, right, trim, vane):
    wheel = c - front * 5.25 + 2.22 * UP
    foot = c - front * 5.25
    _beam(m, c, foot, 0.36, trim)
    for sign in (-1, 1):
        p = foot + sign * 0.72 * right
        b = c + sign * 2.26 * right
        m.quad(p, b, b + UP * 1.56, p + UP * 0.25, trim)
        m.quad(p + UP * 0.25, b + UP * 1.56, c + UP * 2.25, foot + UP * 0.44, "#58706a")
    m.quad(
        foot - 0.72 * right,
        foot + 0.72 * right,
        foot + 0.72 * right + UP * 0.25,
        foot - 0.72 * right + UP * 0.25,
        trim,
    )
    m.quad(foot + 0.72 * right, foot - 0.72 * right, c - 2.26 * right, c + 2.26 * right, WOOD)
    m.tri(foot - 0.72 * right + UP * 0.25, foot + 0.72 * right + UP * 0.25, foot + UP * 0.44, trim)
    _beam(m, foot, wheel, 0.16, trim)
    for side in (-1, 1):
        _beam(m, foot + side * 1.37 * front, wheel, 0.11, trim)
        _beam(m, c + 1.9 * side * right, foot, 0.14, trim)
    _beam(m, wheel - 0.36 * right, wheel + 0.36 * right, 0.23, trim)
    for i in range(8):
        t = i * tau / 8
        u = UP * cos(t) + front * sin(t)
        v = (front * cos(t) - UP * sin(t)) * 0.24 + right * 0.13
        m.quad(
            wheel + 0.25 * u - 0.2 * v,
            wheel + 0.25 * u + 0.2 * v,
            wheel + 1.57 * u + v,
            wheel + 1.57 * u - v,
            vane,
        )


def _tailpole(m, c, front, right, foot):
    # In Bergedorf a braced tailpole turns the cap by hand.
    _beam(m, c - front * 2.6, foot, 0.255, GREEN)
    for d, length in ((-2.6, 3.35), (1.48, 4.86)):
        beam = c + front * d
        _beam(m, beam - length * right, beam + length * right, 0.21, GREEN)
        for side in (-1, 1):
            _beam(m, beam + side * length * right, foot, 0.14, WOOD)


def decorate(m, osm):
    # Surveyed gallery origins, deck circumradii and facet orientations.
    # In Reitbrook the mill stands on one corner of a warehouse complex.
    reit = osm == "w289147765"
    berg = osm == "w238952444"
    if reit:
        c, r, angle = np.array([10.16, -8.56, 10.96]), 7.57, 2.5
        profile = [(0, 5.43), (3.3, 4.01), (9.74, 2.82)]
        bearing, rail, wall, roof = 115, CREAM, "#ce7955", "#497b76"
        # https://de.wikipedia.org/wiki/Reitbrooker_M%C3%BChle
        sails = (12.50, 37, 26, CREAM, "#e4e6d9", "#5a666c")
    elif berg:
        c, r, angle = np.array([-0.32, -0.37, 6.28]), 7.17, 21
        profile = [(0, 4.53), (2.9, 3.67), (9.10, 2.48)]
        bearing, rail, wall, roof = 219, WOOD, "#796f66", "#535659"
        # https://bergedorfer-muehle.de/technik/
        sails = (9.75, 43, 24, "#e67e44", "#9d593f", "#e7d6a5")
    elif osm == "w50752231":
        c, r, angle = np.array([0.0, 0.0, 6.40]), 8.67, 15
        profile = [(0, 5.75), (2.5, 5.44), (5.0, 3.97), (9.70, 2.96)]
        bearing, rail, wall, roof = 201, "#466353", "#907a61", "#675b54"
        # https://de.wikipedia.org/wiki/Windm%C3%BChle_Johanna
        sails = (10.4, 33, 24, "#b94c36", "#945e42", "#cfb698")
    else:
        raise ValueError(f"Unknown mill {osm}")

    def keep(face):
        vertices = face[:3]
        if reit:
            # The warehouse beside the gallery has a separate gabled roof
            # rising to 15.58 m. Clip only inside the mill's octagon.
            return all(p[2] < 13.75 or np.linalg.norm(p[:2] - c[:2]) > 5.6 for p in vertices)
        return all(p[2] < c[2] for p in vertices)

    m.tris[:] = [face for face in m.tris if keep(face)]
    m.detail = m.glow = False
    _walkway(m, c, r, angle, rail, berg)
    _smock(m, c, angle, profile, wall, 0 if reit else 0.48 if berg else 1.41)
    crown = c + profile[-1][0] * UP
    radius = profile[-1][1] + 0.42
    front = np.array([sin(radians(bearing)), cos(radians(bearing)), 0.0])
    right = np.cross(UP, front)
    trim = "#235942" if not reit else "#cadbcf"
    _cap(m, crown, front, right, radius, roof, trim)
    hub = crown + (radius + 1.09) * front + 1.27 * UP
    _sails(m, hub, front, right, *sails)
    if berg:
        _tailpole(m, crown, front, right, c - 6.31 * front + 0.37 * UP)
    else:
        _fantail(m, crown, front, right, GREEN, CREAM if not reit else "#92b0bc")

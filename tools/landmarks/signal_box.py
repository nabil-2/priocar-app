"""Signal box at Alte Süderelbe, local metres relative to the LGV tower footprint.

LGV DOP 2026 and OSM way 296780222 confirm the attached two-storey wing.
The survey gives its soffits, the entrance canopy and the entire roof but
uses a solid drum for the control rooms. Glazing, railings and frame proportions
are interpreted from Christoph Bellin's photographs of the signal box:
https://bildarchiv-hamburg.com/photo/gebaeude-stellwerk-europas-groesstem-containerbahnhof-alte-suederelbe-hamburg-71drYn16F7
https://bildarchiv-hamburg.com/photo/gueterzug-containern-containerwagen-containerbahnof-alte-suederelbe-hamburger-rS76qiwGBi
"""

import math

import numpy as np


ALLOY = "#a3afb8"
FRAME = "#516878"
GLASS = "#41596d"
CONCRETE = "#b8b8b4"


def _wing(m, ring, floors):
    # The measured undersides share their boundary with the service wing
    # and its short rear entrance. Close the exposed edges down to grade.
    for i, b in enumerate(ring):
        a = ring[i - 1]
        delta = b[:2] - a[:2]
        length = math.hypot(*delta)
        if length < 0.06:
            continue
        along = delta / length
        # The underside is wound clockwise as seen from above.
        outward = np.array((-along[1], along[0]))

        def at(t, z, offset=0):
            return (*((1 - t) * a[:2] + t * b[:2] + outward * offset), z)

        m.quad(at(0, 0), at(1, 0), b, a, CONCRETE)
        if length < 3.9:
            continue
        bays = round(length / 3.4)
        for floor in range(floors):
            z = floor * a[2] / floors
            m.detail = True
            for j in range(bays):
                l, r = (j + 0.07) / bays, (j + 0.93) / bays
                m.glow = (j + 2 * floor + i) % 7 == 0
                m.quad(
                    at(l, z + 1.03, 0.09),
                    at(r, z + 1.03, 0.09),
                    at(r, z + 3.19, 0.09),
                    at(l, z + 3.19, 0.09),
                    GLASS,
                )
                m.glow = False
            m.detail = False


def complete(m, kind, ring):
    """Return true for the placeholder drum walls replaced by the two decks."""
    lo, hi = ring[:, 2].min(), ring[:, 2].max()
    if kind == "other" and hi - lo < 0.01:
        if 4 < lo < 9:
            _wing(m, ring, 2 if lo > 8 else 1)
        elif 2 < lo < 3:
            # A separate entrance canopy along the west wall.
            for p in ring:
                m.box((*p[:2], lo / 2), (0.17, 0.17, lo), FRAME)
    return kind == "wall" and lo < 0.1 and 24 < hi < 25


def decks(m):
    # Align to the centre of the round mast base. The glazed stair tower
    # west of it retains the survey's sloping roof and outer walls.
    centre = (-0.95, 0.48)

    def drum(z, h, r1, r2, material):
        m.frustum(centre, z, z + h, r1, r2, 44, material)

    def polar(i, radius, z):
        angle = math.tau * i / 44
        return centre[0] + radius * math.cos(angle), centre[1] + radius * math.sin(angle), z

    def ribbon(r0, r1, z, h, paint, glazing=False):
        for i in range(44):
            m.glow = glazing and (i * 13 + int(z)) % 11 < 2
            m.quad(
                polar(i, r0, z),
                polar(i + 1, r0, z),
                polar(i + 1, r1, z + h),
                polar(i, r1, z + h),
                paint,
            )
        m.glow = False

    # Lobby, concrete core and the narrow glazed connector to the lift.
    drum(0, 7.72, 6.38, 6.38, GLASS)
    drum(0, 0.44, 6.51, 6.51, CONCRETE)
    drum(3.76, 0.31, 6.55, 6.55, ALLOY)
    drum(7.64, 0.34, 6.68, 6.68, ALLOY)
    drum(7.8, 6.26, 2.76, 2.76, CONCRETE)
    drum(13.9, 0.87, 2.76, 6.55, FRAME)
    m.box((-6.15, -2.57, 12.02), (4.34, 4.93, 24.04), "#7591a1", 29)
    # The covered link between the round lobby and its two-storey wing.
    m.box((2.89, -9.61, 3.88), (8.58, 14.24, 7.76), GLASS, 13)
    for z in (0.25, 3.87, 7.77):
        m.box((2.89, -9.61, z), (8.81, 14.3, 0.32), ALLOY, 13)
    for i in range(0, 44, 2):
        m.box(polar(i, 6.4, 3.96), (0.12, 0.12, 7.45), ALLOY)
    for i in range(0, 44, 4):
        for side in (-0.18, 0.18):
            m.quad(
                polar(i + side, 2.6, 8),
                polar(i + side, 3.03, 8),
                polar(i + side, 8.86, 14.85),
                polar(i + side, 8.4, 14.85),
                FRAME,
            )

    for z, radius in ((14.7, 9.1), (19.57, 11.85)):
        drum(z, 0.33, radius + 1.32, radius + 1.32, FRAME)
        drum(z + 0.25, 4.48, radius, radius + 0.64, GLASS)
        drum(z + 4.58, 0.28, radius + 0.66, radius + 1.3, ALLOY)
        m.detail = True
        ribbon(radius + 0.05, radius + 0.6, z + 0.47, 3.98, "#526d81", True)
        for i in range(44):
            for r0, r1, h in (
                (radius + 0.1, radius + 0.78, 4.37),
                (radius + 1.22, radius + 1.22, 1.03),
            ):
                m.quad(
                    polar(i, r0, z + 0.28),
                    polar(i + 0.065, r0, z + 0.28),
                    polar(i + 0.065, r1, z + h + 0.28),
                    polar(i, r1, z + h + 0.28),
                    ALLOY,
                )
        for h in (0.78, 1.26):
            ribbon(radius + 1.22, radius + 1.22, z + h, 0.091, ALLOY)
        m.detail = False
    drum(29.79, 0.63, 2.03, 4.97, ALLOY)
    drum(30.42, 4.18, 0.17, 0.09, FRAME)

"""Four separate coachwork studies in metres, measured from the front bumper.

Proportions follow the 8Y Sportback, C8 Avant, C8 Sportback and V223 saloon.
Each window aperture has its own spline, independent of the roof and the hood.
"""

from chassis import *
from audi import audi_fascias, audi_mirror
from cabin import interior, tub, deck


class TouringBody(Body):
    def __init__(self, *args):
        super().__init__(*args)
        self.amg = self.id == "s63"
        self.bow = 0.175 if self.amg else 0.168
        self.gap = 0.026 if self.amg else 0.019
        # The shoulder line under the glass and the peaks of the wheel arches
        # have different heights. The skin rolls back inboard above the crease.
        self.stations += [self.length * t for t in (0.007, 0.019, 0.961, 0.98, 0.994)]
        self.stations += [
            a + step for a, *_ in self.axles for step in (-0.51, -0.47, -0.42, 0.43, 0.48, 0.54)
        ]

    def side(self, s, z, y, dx=0):
        t = span(y, self.sill, self.h(z))
        arch = max(smooth(abs(z - a), r + 0.4, r - 0.07) for a, r, *_ in self.axles)
        # Chamfer above the door handles, hollow over the sill, and pronounced
        # flares over both Audi wheels. Mercedes has a fuller, smooth waist.
        a = sin(pi * t)
        sculpt = 0.025 * a + 0.012 * sin(2 * pi * (t - 0.33)) * a
        if not self.amg:
            sculpt += 0.017 * arch * a - 0.022 * (1 - arch) * a * a
        sculpt -= (0.062 if self.amg else 0.05) * (1 - 0.7 * arch) * (1 - t) ** 3
        sculpt -= 0.022 * smooth(t, 0.84, 1)
        # Integrate the long shoulder crease in the door skin itself so
        # seams, handle recesses and reflections follow the same contour.
        d = self.h(z) - y
        peak = 0.007 if self.amg else 0.011
        sculpt += (
            (peak + 0.003 * arch)
            * smooth(d, 0.17, 0.056)
            * smooth(d, 0, 0.056)
            * smooth(z, 0.38, 0.76)
            * smooth(z, self.length - 0.19, self.length - 0.58)
        )
        return s * (self.w(z) + sculpt + dx), y, self.depth(z, 1)

    def top(self, u, z, dy=0):
        v = abs(u)
        crown = self.c(z)
        flare = self.h(z)
        # Tangent surfaces along the bonnet, its twin domes and the shoulders.
        y = lerp(crown, flare + 0.035, smooth(v, 0.38, 0.84)) - 0.035 * span(v, 0.84, 1) ** 2
        y += (
            (0.012 if self.amg else 0.019)
            * sin(pi * span(v, 0.41, 0.69)) ** 2
            * smooth(z, 1.56, 1.11)
        )
        x = self.w(z) * u - 0.022 * u**9
        return x, y + dy, self.depth(z, v)

    def end(self, d, x, y, lift=0):
        z = self.length if d > 0 else 0
        v = abs(x) / self.side(1, z, y)[0]
        # All inserts seat on the painted bumper, including outboard corners.
        return x, y, self.depth(z, min(1, v)) + d * lift * (0.56 if d > 0 else 0.7)

    def shell(self):
        us = [
            0,
            0.16,
            0.29,
            0.4,
            0.48,
            0.54,
            0.595,
            0.653,
            0.737,
            0.81,
            0.875,
            0.91,
            0.94,
            0.964,
            0.983,
            1,
        ]
        us = [-v for v in us[:0:-1]] + us
        zs = sorted(set(self.stations))
        # The underside rises behind the rear axle. Keep the two wheel wells
        # truly open from both sides, with a folded lip set into the wing.
        axles = []
        for a, r, width, rim in self.axles:
            angles = series(pi, 0, 34)
            rad = r + self.gap
            cut = [a + rad * cos(t) for t in angles]
            zs.extend(cut)
            axles.append((a, r, width, rim, cut[0], cut[-1]))
        zs = sorted(set(zs))
        start, end = {
            "golf6r": (1.51, 3.196),
            "rs3": (1.56, 3.38),
            "rs6": (1.74, 3.68),
            "rs7": (1.74, 3.65),
            "s63": (1.97, 3.99),
        }[self.id]
        tub(self, us, zs, start, end, self.sill + 0.068, 0.924)
        for s in sides:
            for a, r, width, rim, l, h in axles:
                ctr = self.w(a) - width / 2 + 0.009
                wheel((s * ctr, r, a), mul(X, s), r, width, rim, self.id, self.caliper)
                curve = (
                    [(l, self.sill), (l, r)]
                    + [(k, self.floor(k)) for k in zs if l < k < h]
                    + [(h, r), (h, self.sill)]
                )
                inner = [(s * (ctr - width * 0.66), y, z) for z, y in curve]
                lip = [(s * (ctr + width / 2 + 0.022), y, z) for z, y in curve]
                outer = [self.side(s, k, y) for k, y in curve]
                radial = lambda p: (0, r - p[1], a - p[2])
                grid([inner, outer, lip], intake, radial)
                cap(inner, (s, 0, 0), intake)
                flare = []
                for k, y in curve:
                    t = 0.037 / (r + self.gap)
                    flare.append(self.side(s, k + (k - a) * t, y + max(y - r, 0) * t, 0.005))
                grid([lip, flare], self.coat, (s, 0, 0))
                tube(lip, 0.004, shadow(self.coat, 0.65), 5)
            rows, normals = [], []
            for z in zs:
                limits = [self.floor(z)]
                for _, r, _, _, l, h in axles:
                    if z == l:
                        limits.append(r)
                    if z == h:
                        limits.insert(0, r)
                for bottom in limits:
                    top = self.h(z)
                    mid = max(bottom, top - 0.24)
                    ys = series(bottom, mid, 8) + [
                        max(bottom, top - k)
                        for k in [0.182, 0.132, 0.093, 0.069, 0.056, 0.043, 0.023, 0]
                    ]
                    rows.append([self.side(s, z, y) for y in ys])
                    ns = []
                    for y in ys:
                        along = sub(self.side(s, z + 0.001, y), self.side(s, z - 0.001, y))
                        up = sub(self.side(s, z, y + 0.001), self.side(s, z, y - 0.001))
                        ns.append(norm(mul(cross(up, along), s)))
                    normals.append(ns)
            grid(rows, self.coat, ns=normals)
            for p, q in zip(zs, zs[1:]):
                if self.floor(p) != self.sill or self.floor(q) != self.sill:
                    continue
                a, b = [self.side(s, z, self.sill) for z in (p, q)]
                quad(
                    a,
                    b,
                    add(b, (-s * 0.013, -0.024, 0)),
                    add(a, (-s * 0.013, -0.024, 0)),
                    black,
                    (s, 0, 0),
                )
        for d in sides:
            z = 0 if d < 0 else self.length

            def fascia(u, v):
                y = lerp(self.sill, self.top(u, z)[1], v)
                w = self.side(1, z, y)[0]
                x = w * u + 0.022 * (u - u**9) * smooth(v, 0.83, 1)
                return x, y, self.depth(z, u)

            surface(fascia, us, series(0, 1, 18), self.coat, (0, 0, d))
            grid(
                [
                    [fascia(u, 0) for u in us],
                    [add(fascia(u, 0), (0, -0.038, d * 0.028)) for u in us],
                ],
                carbon,
                (0, -0.3, d),
            )
        # Flat centre floor between tyres.
        surface(lambda x, z: (x, self.sill - 0.018, z), [-0.625, 0.625], zs, black, (0, -1, 0))

    def finish(self):
        # Shape the complete bumper, lamps, diffuser and chrome as one piece.
        # Fore/aft rake is a function of height. Use the inverse transpose
        # on normals so specular highlights follow each return, not a flat cap.
        front = curve(
            [
                (0, 0.08),
                (0.175, 0.07),
                (0.28, 0.023),
                (0.42, 0),
                (0.58, 0.018),
                (0.68, 0.06),
                (0.76, 0.114),
                (0.88, 0.235),
                (1.2, 0.26),
            ]
        )
        rear = curve(
            {
                "s63": [
                    (0, 0.15),
                    (0.22, 0.098),
                    (0.35, 0.04),
                    (0.56, 0),
                    (0.72, 0.04),
                    (0.835, 0.093),
                    (0.934, 0.141),
                    (1.22, 0.194),
                ],
                "rs3": [
                    (0, 0.166),
                    (0.18, 0.126),
                    (0.33, 0.041),
                    (0.45, 0),
                    (0.58, 0.055),
                    (0.74, 0.051),
                    (0.85, 0.052),
                    (0.96, 0.11),
                    (1.38, 0.12),
                ],
                "rs6": [
                    (0, 0.196),
                    (0.22, 0.116),
                    (0.4, 0),
                    (0.53, 0.036),
                    (0.69, 0.067),
                    (0.802, 0.052),
                    (0.93, 0.114),
                    (1.31, 0.157),
                ],
                "rs7": [
                    (0, 0.202),
                    (0.232, 0.105),
                    (0.392, 0),
                    (0.524, 0.047),
                    (0.705, 0.092),
                    (0.815, 0.079),
                    (0.937, 0.102),
                    (1.21, 0.17),
                ],
            }[self.id]
        )
        for i in range(0, len(data), 32):
            x, y, z, nx, ny, nz, col = vertex.unpack_from(data, i)
            aft = z > self.length * 0.5
            edge = self.length - z if aft else z
            zone = self.length - self.rear[0] - 0.415 if aft else self.front[0] - 0.407
            if edge >= zone:
                continue
            bend = rear if aft else front
            t = span(edge, zone, 0)
            a = smooth(t)
            v = bend(y)
            b = (bend(y + 0.0005) - bend(y - 0.0005)) * 1000
            sign = -1 if aft else 1
            zz = 1 - v * (6 * t * (1 - t) / zone)
            y0 = 0.116 if aft else 0.062
            rise = y0 * smooth(y, 0.45, 0.08)
            dz = -6 * t * (1 - t) / zone
            # Lift the undertray as it nears each end. This leaves real daylight
            # below the rear valance instead of a uniform low rectangular skirt.
            yy = (
                1
                + a * y0 * (smooth(y + 0.0005, 0.45, 0.08) - smooth(y - 0.0005, 0.45, 0.08)) * 1000
            )
            yz, zy = sign * dz * rise, sign * a * b
            normal = norm((nx * (yy * zz - yz * zy), ny * zz - nz * zy, nz * yy - ny * yz))
            vertex.pack_into(data, i, x, y + a * rise, z + sign * v * a, *normal, col)
        return self

    def greenhouse(self, roof, wind, back, aperture, pillars):
        """Continuous rounded roof and side glass with sloping, unequal pillars."""
        h, w = profiles(roof)
        low, high = profiles(aperture)
        start, end = roof[0][0], roof[-1][0]
        a, b = aperture[0][0], aperture[-1][0]
        front_row, rear_row, belt, ceiling, dash, shelf = {
            "rs3": (2.45, 3.26, 0.94, 1.405, 1.56, 3.38),
            "rs6": (2.65, 3.57, 0.96, 1.42, 1.74, 3.68),
            "rs7": (2.65, 3.54, 0.96, 1.379, 1.74, 3.65),
            "s63": (2.815, 3.845, 0.988, 1.455, 1.97, 3.99),
        }[self.id]
        interior(
            start, wind, front_row, belt, ceiling, rear_row, style="luxury" if self.amg else "sport"
        )
        deck(self, start, dash)
        deck(self, shelf, end - 0.022)

        def rail(z, u):
            bow = 0.142 * (
                smooth(z, back - 0.28, back + 0.44) - smooth(z, wind + 0.23, wind - 0.43)
            )
            rise = 0.041 + 0.021 * smooth(z, start, wind) * smooth(z, end, back)
            return w(z) * u, h(z) - rise * (0.57 * u * u + 0.43 * u**8), z + bow * (1 - u * u)

        def flank(s, z, y, dx=0):
            x0, y0, _ = self.top(0.925, z, -0.006)
            x1, y1, _ = rail(z, 1)
            t = span(y, y0, max(y0 + 0.001, y1))
            x = lerp(x0, x1, t) + 0.024 * sin(t * pi)
            return s * (x + dx), y, z

        def painted(z, t):
            x, y, q = rail(z, s)
            base = self.top(0.925 * s, z, -0.006)
            return add(blend(base, (x, y, q), t), (s * 0.024 * sin(pi * t), 0, 0))

        us = [0, 0.17, 0.33, 0.5, 0.66, 0.76, 0.80, 0.85, 0.882, 0.907, 0.926, 0.953, 0.978, 1]
        us = [-v for v in us[:0:-1]] + us
        for i, (l, r) in enumerate(((start, wind), (wind, back), (back, end))):
            inset = (0.031, 0.14, 0.037)[i]
            front, rear = l + inset, r - inset
            zs = sorted(
                set(series(l, r, 19) + [front, rear] + [v[0] for v in roof if l < v[0] < r])
            )

            def material(j, k):
                outer = min(k, len(us) - 2 - k)
                if outer < (5 if i == 1 else 3) or zs[j] < front or zs[j] >= rear:
                    return self.coat
                if outer == (5 if i == 1 else 3) or zs[j] == front or zs[j + 1] == rear:
                    return black
                return glazing(tint if i else glass)

            surface(lambda u, z: rail(z, u), us, zs, material, Y)
        for z, d in [(start, -1), (end, 1)]:
            edge = [rail(z, u) for u in us]
            grid(
                [edge, [(x, min(self.c(k), self.h(k)) - 0.06, k) for x, y, k in edge]],
                self.coat,
                (0, 0, d),
            )
        # Black panoramic glass split into two separate sliding panes.
        for t in [0.14, (back - wind) * 0.54]:
            tube(
                [add(rail(wind + t, u), (0, 0.006, 0)) for u in series(-0.81, 0.81, 19)],
                0.009,
                black,
            )
        for s in sides:
            for z0, z1 in [(start, wind), (wind, back), (back, end)]:
                tube(
                    [add(rail(z, s * 0.954), (0, 0.004, 0)) for z in series(z0, z1, 16)],
                    0.006,
                    chrome if self.amg else shadow(self.coat, 0.54),
                )
            for first, last in [(start, a), (b, end)]:
                surface(painted, series(first, last, 26), series(0, 1, 7), self.coat, (s, 0, 0))

            # The pillar boundaries are ruled oblique curves, not vertical
            # painted strips. The third pane pinches to a different shape on
            # the hatch, Avant and fastback.
            def window(z, t, lift=0.009):
                return flank(s, z, lerp(low(z), high(z), t), lift)

            positions = sorted(set(series(a, b, 78) + [pt[0] for pt in aperture]))
            for t in (0, 1):
                surface(
                    lambda z, f: blend(painted(z, t), window(z, t), f),
                    positions,
                    [0, 1],
                    self.coat,
                    (s, 0, 0),
                )
            for z in [a, b]:
                grid(
                    [
                        [painted(z, f) for f in series(0, 1, 7)],
                        [window(z, f) for f in series(0, 1, 7)],
                    ],
                    seal,
                    (s, 0, 0),
                )
            gasket = [window(z, 0, 0.014) for z in positions] + [
                window(z, 1, 0.014) for z in reversed(positions)
            ]
            tube(gasket, 0.016, seal, 6, True)
            tube(
                [add(p, (s * 0.012, 0, 0)) for p in gasket],
                0.009,
                chrome if self.amg else carbon,
                6,
                True,
            )
            cuts = [(a, a)]
            for foot, head, r in pillars:
                cuts.extend([(foot - r, head - r), (foot + r, head + r)])
            cuts.append((b, b))
            for i, (left, right) in enumerate(zip(cuts, cuts[1:])):

                def pane(u, t):
                    z = lerp(lerp(*left, t), lerp(*right, t), u)
                    return window(z, t, 0.014 if i % 2 else 0.01)

                mat = seal if i % 2 else glazing(paint("29425c", 124, 36) if i == 0 else tint)
                surface(pane, series(0, 1, 4 if i % 2 else 31), series(0, 1, 9), mat, (s, 0, 0))
                if i % 2:
                    for side in [0, 1]:
                        tube([pane(side, t) for t in series(0, 1, 11)], 0.009, black)
                    tube(
                        [add(pane(0.56, t), (s * 0.004, 0, 0)) for t in series(0, 1, 11)],
                        0.004,
                        steel,
                    )
            if self.id == "rs6":
                # Low-profile longitudinal rails turning back into the roof.
                points = []
                for z in series(wind + 0.005, back + 0.03, 26):
                    y = 0.043 * smooth(z, wind, wind + 0.25) * smooth(z, back + 0.03, back - 0.18)
                    points.append(add(rail(z, s * 0.878), (0, y, 0)))
                tube(points, 0.022, carbon, 8)
                for j in [3, 14, 24]:
                    box(add(points[j], (0, -0.027, 0)), (0.043, 0.047, 0.09), black, 0.015)
        # Screen wipers and a swept antenna.
        for i in [0, 1]:
            tube(
                [
                    add(
                        rail(start + 0.08 + 0.004 * j, -0.768 + 0.786 * i + 0.052 * j),
                        (0, 0.012, -0.005),
                    )
                    for j in range(14)
                ],
                0.009,
                seal,
            )
        z = back - 0.156
        y = h(z) - (0 if self.amg else 0.02)
        fin = [
            (-0.024, y + v, z + u)
            for u, v in [
                (-0.112, 0),
                (0.038, 0.063),
                (0.077, 0.059),
                (0.052, 0.006),
                (-0.035, -0.01),
            ]
        ]
        slab(fin, (-0.048, 0, 0), self.coat)
        if self.box:
            self.spoiler(rail, back, end)

    def spoiler(self, rail, back, end):
        # The Avant has a long body-coloured roof extension, the shorter
        # Sportback has a second carbon airfoil straddling a painted base.
        hatch = self.id == "rs3"
        us = series(-1, 1, 36)
        profile = [
            (0, 0.0, 0.0),
            (0.1, 0.003, 0.026),
            (0.26, 0.003, 0.065),
            (0.49, -0.003, 0.081),
            (0.76, -0.015, 0.066),
            (0.94, -0.028, 0.046),
            (1, -0.037, 0.03),
        ]
        height, thickness = profiles(profile)

        def lid(u, t):
            x, y, z = rail(back - 0.091, u)
            wrap = smooth(abs(u), 0.72, 1)
            return (
                x * (1 + 0.024 * t),
                y + height(t) + (0.007 if hatch else 0) * t - wrap * 0.024 * t,
                z + (0.288 if hatch else 0.419) * t - (0.058 if hatch else 0.083) * t * u * u,
            )

        def lower(u, t):
            return add(
                lid(u, t),
                (0, -thickness(t) - 0.043 * smooth(abs(u), 0.69, 1) * sin(pi * t), -0.007),
            )

        ts = series(0, 1, 13)
        surface(lid, us, ts, self.coat, Y)
        surface(lower, us, ts, carbon, (0, -1, 0))
        grid([[f(u, 1) for u in us] for f in (lid, lower)], black if hatch else self.coat, Z)
        for s in sides:
            grid([[f(s, t) for t in ts] for f in (lid, lower)], self.coat, (s, 0, 0))

            # Flush black aero fences are wider at the top corner.
            def fence(t, v):
                z = lerp(back + 0.022, end - 0.041, t)
                w = (0.094 if hatch else 0.113) * (1 - 0.9 * t)
                return add(
                    rail(z, s * (0.891 + w * v)),
                    (s * (0.004 + 0.008 * v), 0.009 + 0.018 * v, 0.012),
                )

            surface(fence, series(0, 1, 15), [0, 0.13, 0.86, 1], black, (s, 0, 0.7))
            tube([fence(t, 1) for t in series(0, 1, 14)], 0.008, carbon, 6)
            tube([fence(t, 0) for t in series(0, 1, 14)], 0.007, seal, 5)
        if hatch:
            # Centre notch and returns into the painted outer cheeks.
            def blade(u, t):
                x, y, z = lid(u, 0.55 + 0.45 * t)
                seat = smooth(abs(u), 0.75, 0.98)
                notch = smooth(abs(u), 0.11, 0.22)
                return (
                    x * 0.988,
                    y + (0.002 + 0.018 * notch + 0.037 * t) * (1 - seat),
                    z + 0.04 * t - 0.035 * (1 - notch),
                )

            def under(u, t):
                return add(blade(u, t), (0, -0.015 - 0.011 * t, -0.004))

            ts = series(0, 1, 6)
            surface(blade, us, ts, carbon, Y)
            surface(under, us, ts, black, (0, -1, 0))
            for t in [0, 1]:
                grid([[f(u, t) for u in us] for f in (blade, under)], black, (0, 0, 2 * t - 1))
            for s in sides:
                grid([[f(s, t) for t in ts] for f in (blade, under)], carbon, (s, 0, 0))
                grid(
                    [
                        [lower(s * u, 1) for u in (0.7, 0.81, 0.9, 1)],
                        [under(s * u, 1) for u in (0.7, 0.81, 0.9, 1)],
                    ],
                    black,
                    Z,
                )
        tube([add(lid(u, 1), (0, -0.017, 0.004)) for u in series(-0.36, 0.36, 20)], 0.009, red, 6)

        # Motor spindle and articulated wiper follow the curved rear glass.
        def wiper(u, offset):
            return add(rail(end - 0.079 + 0.011 * u, u), (0, 0.012 + offset, 0.011 + offset))

        rod(wiper(0.012, -0.015), wiper(0.012, 0.017), 0.029, carbon, 10)
        tube([wiper(u, 0.014) for u in [0.012, 0.094, 0.27, 0.39]], 0.013, black, 7)
        tube([wiper(u, 0) for u in series(-0.045, 0.705, 16)], 0.009, seal, 6)

    def details(self, cuts, handle, mirror):
        a, b, c = cuts
        for s in sides:
            # Door shuts meet actual arch openings and follow the corner
            # around the bottom of the rear door. The Audi rear shut leans
            # into the C-pillar while the S-Class wraps around the rear wheel.
            base = self.sill + 0.068
            tail = self.rear[0] - self.rear[1] - 0.15
            self.seam(
                s, [(a, self.h(a) + 0.025), (a - 0.043, 0.793), (a - 0.06, 0.511), (a - 0.04, base)]
            )
            self.seam(s, [(b, self.h(b) + 0.03), (b - 0.026, 0.67), (b - 0.023, 0.42), (b, base)])
            self.seam(
                s,
                [
                    (c, self.h(c) + 0.023),
                    (c + 0.036, self.h(c) - 0.068),
                    (c + 0.003, 0.727),
                    (tail + 0.186, 0.485),
                    (tail + 0.104, base + 0.076),
                    (tail + 0.054, base + 0.017),
                    (tail, base),
                    (a - 0.04, base),
                ],
            )
            # A broad swage line reflected by two continuous surface patches.
            # The wedge ends in a point as it meets the rear wheel opening.
            z0, z1 = a - 0.039, tail + 0.104

            def rocker(t, v):
                z = lerp(z0, z1, t)
                upper = 0.186 if self.amg else 0.155
                top = base + upper + 0.026 * t
                tip = smooth(t, 0.72, 1)
                y = lerp(base + 0.012 + 0.094 * tip, top - 0.037 * tip, v)
                fold = lerp(0.54, 0.78, t)
                dx = span(v, 0, fold) * span(v, 1, fold)
                dx *= 0.029 if self.amg else 0.049
                return self.side(s, z, y, (0.002 + dx) * sin(pi * t) ** 0.65)

            surface(
                rocker,
                series(0, 1, 34),
                [0, 0.21, 0.46, 0.56, 0.63, 0.74, 0.85, 1],
                lambda j, i: shadow(self.coat, 0.73) if j < 2 else self.coat,
                (s, 0, 0),
            )
            if not self.amg:
                # Carry the front/rear door joint across the projecting rocker
                # instead of terminating it in the middle of the painted door.
                tube(
                    [
                        add(rocker(span(b - 0.023 * v, z0, z1), v), (s * 0.002, 0, 0))
                        for v in series(0, 1, 16)
                    ],
                    0.0038,
                    seal,
                    5,
                )
            # Straight black insert with a polished chamfer along the sill.
            z0 = self.front[0] + self.front[1] + 0.037
            z1 = self.rear[0] - self.rear[1] - 0.036

            def skirt(t, v):
                z = lerp(z0, z1, t)
                lip = (0.08 if self.amg else 0.059) * smooth(t, 0.0, 0.12) * smooth(t, 1, 0.85)
                y = self.sill - 0.031 + v * (0.028 + lip)
                return self.side(s, z, y, 0.039 + 0.026 * sin(pi * v) + 0.029 * (1 - v))

            surface(
                skirt,
                series(0, 1, 32),
                [0, 0.42, 0.68, 0.94, 1],
                lambda j, i: (
                    (alloy if self.amg else shadow(self.coat, 0.83))
                    if j == 3
                    else carbon if j == 1 else black
                ),
                (s, 0, 0),
            )
            tube([skirt(t, 0.98) for t in series(0, 1, 23)], 0.006, chrome if self.amg else steel)
            for z in [b - 0.212, c - 0.193]:
                y = self.h(z) - handle
                p = self.side(s, z, y, 0.013)
                if self.amg:
                    box(p, (0.019, 0.044, 0.208), black, 0.021, 0)
                    box(add(p, (s * 0.009, 0, 0)), (0.016, 0.03, 0.192), chrome, 0.015, 0)
                else:
                    oval(p, (0.018, 0.041, 0.117), shadow(self.coat, 0.48), 18)
                    tube(
                        [
                            add(p, (s * dx, 0.008, dz))
                            for dz, dx in [
                                (-0.12, 0),
                                (-0.079, 0.024),
                                (0.066, 0.029),
                                (0.11, 0.013),
                            ]
                        ],
                        0.019,
                        self.coat,
                        8,
                    )
            # Compact triangular mirror root, split painted cover, turn signal
            # strip and recessed reflective face.
            p = self.side(s, mirror, self.h(mirror) + 0.036, -0.072)
            if self.amg:
                q = add(p, (s * 0.144, 0.066, -0.052))
                rod(p, q, 0.021, carbon, 8)
                oval(q, (0.119, 0.061, 0.071), black, 18, 8)
                oval(
                    add(q, (0, 0.022, -0.011)),
                    (0.119, 0.053, 0.069),
                    self.coat,
                    18,
                    8,
                )
                oval(add(q, (0, 0.004, 0.046)), (0.099, 0.048, 0.03), clear, 16)
                tube(
                    [
                        add(q, (s * 0.122 * cos(k), -0.003, 0.08 * sin(k)))
                        for k in series(-2.01, 0.26, 10)
                    ],
                    0.005,
                    led,
                )
            else:
                audi_mirror(self, s, p)
            # Fuel filler and subtle shut line in the rear fender.
            if s == 1:
                z = (
                    self.rear[0] + 0.136
                    if self.amg
                    else self.rear[0] + (0.061 if self.id == "rs3" else 0.03)
                )
                tube(
                    [
                        self.side(s, k, y, 0.005)
                        for k, y in rounded(z, self.h(z) - 0.096, 0.216, 0.147, 0.05)
                    ],
                    0.0035,
                    seal,
                    5,
                    True,
                )
            if self.amg:
                p = self.side(s, 1.426, 0.79, 0.011)
                box(p, (0.013, 0.028, 0.174), alloy, 0.01, 0)
                for k in range(7):
                    box(add(p, (s * 0.008, 0, 0.021 * (k - 3))), (0.004, 0.012, 0.007), black)
            elif self.id == "rs3":
                p = self.front[0] + 0.371
                self.aero(
                    s,
                    [
                        (p, 0.627),
                        (p + 0.09, 0.596),
                        (p + 0.115, 0.353),
                        (p + 0.04, 0.312),
                        (p - 0.004, 0.316),
                    ],
                    intake,
                    0.031,
                )
                self.seam(
                    s,
                    [(p + 0.112, 0.327), (p + 0.122, 0.469), (p + 0.093, 0.592)],
                    shadow(self.coat, 0.66),
                    0.009,
                )
        with rolling_wheel():
            self.wheel_faces()

    def wheel_faces(self):
        # Machined faces on the common forged wheel assemblies. The RS 7
        # has five broad turbine blades, RS 6 split Ys, RS 3 crossed spokes.
        for axle, r, _, rim in self.axles:
            for side in sides:
                axis = mul(X, side)
                u, v = basis(axis)
                origin = (side * (self.w(axle) + 0.009), r, axle)

                def point(f, a, d):
                    return add(add(origin, mul(axis, d)), mul(radial(u, v, a), rim * f))

                def blade(coords, face):
                    points = [point(*p) for p in coords]
                    slab(points, mul(axis, 0.012), face, carbon)

                count = 10 if self.amg else 5
                for i in range(count):
                    a = i * tau / count + 0.19
                    if self.id == "rs7":
                        blade(
                            [
                                (0.26, a - 0.126, 0.014),
                                (0.34, a + 0.235, 0.017),
                                (0.94, a + 0.486, 0.02),
                                (0.985, a + 0.341, 0.016),
                                (0.95, a + 0.09, 0.016),
                            ],
                            steel,
                        )
                        blade(
                            [
                                (0.28, a - 0.091, 0.019),
                                (0.326, a + 0.026, 0.021),
                                (0.929, a + 0.458, 0.024),
                                (0.976, a + 0.313, 0.021),
                            ],
                            alloy,
                        )
                        blade(
                            [
                                (0.49, a + 0.02, 0.02),
                                (0.96, a + 0.298, 0.021),
                                (0.96, a + 0.092, 0.02),
                            ],
                            carbon,
                        )
                    elif self.id == "rs3":
                        for k in sides:
                            blade(
                                [
                                    (0.41, a - 0.071, 0.016),
                                    (0.4, a + 0.071, 0.015),
                                    (0.96, a + 0.394 * k + 0.033, 0.012),
                                    (0.96, a + 0.394 * k - 0.033, 0.012),
                                ],
                                steel,
                            )
                            blade(
                                [
                                    (0.67, a + 0.282 * k - 0.041, 0.014),
                                    (0.67, a + 0.282 * k + 0.039, 0.014),
                                    (0.95, a + 0.623 * k + 0.03, 0.016),
                                    (0.95, a + 0.623 * k - 0.03, 0.016),
                                ],
                                alloy,
                            )
                    elif self.id == "rs6":
                        for k in sides:
                            blade(
                                [
                                    (0.22, a - 0.109, 0.012),
                                    (0.29, a + 0.118, 0.016),
                                    (0.948, a + k * 0.263 + 0.064, 0.015),
                                    (0.967, a + k * 0.263 - 0.066, 0.015),
                                ],
                                steel,
                            )
                            blade(
                                [
                                    (0.32, a + 0.021 * k, 0.02),
                                    (0.77, a + 0.14 * k, 0.025),
                                    (0.96, a + 0.203 * k, 0.016),
                                    (0.969, a + 0.316 * k, 0.017),
                                ],
                                alloy,
                            )
                    else:
                        for k in sides:
                            blade(
                                [
                                    (0.2, a - 0.098, 0.011),
                                    (0.2, a + 0.072, 0.013),
                                    (0.96, a + 0.08 + k * 0.114 + 0.038, 0.017),
                                    (0.98, a + 0.08 + k * 0.114 - 0.038, 0.016),
                                ],
                                alloy,
                            )
                lathe(
                    origin,
                    axis,
                    [(0.002, 0.048), (0.021, 0.048), (0.023, 0.039), (0.024, 0)],
                    [steel, chrome, carbon],
                    24,
                )
                if self.amg:
                    for j in range(3):
                        rod(point(0, 0, 0.025), point(0.135, j * tau / 3, 0.026), 0.004, chrome, 5)
                else:
                    for k in [-0.024, -0.008, 0.008, 0.024]:
                        p = add(origin, (side * 0.026, 0, k))
                        lathe(
                            p,
                            axis,
                            [(0, 0.011), (0.002, 0.011), (0.002, 0.008)],
                            [steel, alloy],
                            12,
                        )


def rs3():
    c = TouringBody(
        "rs3",
        [
            (0, 0.777, 0.751, 0.719),
            (0.116, 0.831, 0.804, 0.743),
            (0.316, 0.882, 0.846, 0.778),
            (0.62, 0.896, 0.877, 0.805),
            (0.96, 0.906, 0.898, 0.84),
            (1.36, 0.891, 0.922, 0.866),
            (1.702, 0.875, 0.91, 0.878),
            (2.24, 0.878, 0.921, 0.897),
            (2.87, 0.887, 0.944, 0.924),
            (3.53, 0.893, 0.985, 0.948),
            (3.92, 0.881, 0.995, 0.957),
            (4.20, 0.861, 0.996, 0.956),
            (4.381, 0.815, 0.977, 0.942),
        ],
        (0.942, 0.332, 0.265, 0.247),
        (3.573, 0.331, 0.245, 0.247),
        0.166,
        body_paint("80d62c", 96, 60),
    )
    c.shell()
    c.greenhouse(
        [
            (1.28, 0.9, 0.808),
            (1.49, 1.04, 0.778),
            (1.76, 1.201, 0.735),
            (2.09, 1.356, 0.698),
            (2.345, 1.414, 0.689),
            (2.69, 1.43, 0.689),
            (3.069, 1.425, 0.692),
            (3.477, 1.402, 0.688),
            (3.683, 1.378, 0.683),
            (3.795, 1.345, 0.683),
            (3.93, 1.238, 0.712),
            (4.13, 1.064, 0.761),
            (4.194, 1.004, 0.773),
        ],
        2.14,
        3.737,
        [
            (1.482, 0.927, 0.932),
            (1.559, 0.932, 1.005),
            (1.882, 0.945, 1.217),
            (2.185, 0.952, 1.298),
            (2.506, 0.962, 1.32),
            (2.98, 0.972, 1.306),
            (3.298, 0.986, 1.27),
            (3.411, 0.993, 1.233),
            (3.574, 1.002, 1.077),
            (3.609, 1.009, 1.022),
            (3.614, 1.014, 1.018),
        ],
        [(2.548, 2.638, 0.079), (3.374, 3.216, 0.036)],
    )
    c.details((1.49, 2.557, 3.365), 0.116, 1.811)
    return audi_fascias(c)


def rs6():
    c = TouringBody(
        "rs6",
        [
            (0, 0.804, 0.649, 0.635),
            (0.128, 0.886, 0.721, 0.683),
            (0.379, 0.942, 0.79, 0.762),
            (0.804, 0.942, 0.869, 0.812),
            (0.99, 0.948, 0.887, 0.834),
            (1.392, 0.937, 0.922, 0.876),
            (1.842, 0.914, 0.916, 0.887),
            (2.43, 0.912, 0.923, 0.906),
            (3.19, 0.929, 0.949, 0.937),
            (3.898, 0.944, 0.987, 0.961),
            (4.414, 0.935, 1.03, 0.983),
            (4.779, 0.91, 1.005, 0.965),
            (4.995, 0.856, 0.979, 0.935),
        ],
        (0.974, 0.372, 0.295, 0.286),
        (3.903, 0.372, 0.295, 0.286),
        0.159,
        body_paint("1664b1", 151, 55),
        brake,
    )
    c.shell()
    c.greenhouse(
        [
            (1.404, 0.912, 0.827),
            (1.717, 1.112, 0.77),
            (2.038, 1.285, 0.724),
            (2.379, 1.392, 0.698),
            (2.773, 1.43, 0.696),
            (3.228, 1.432, 0.695),
            (3.704, 1.414, 0.694),
            (4.037, 1.383, 0.688),
            (4.19, 1.352, 0.685),
            (4.35, 1.284, 0.7),
            (4.593, 1.12, 0.744),
            (4.794, 0.994, 0.794),
        ],
        2.245,
        4.173,
        [
            (1.61, 0.934, 0.943),
            (1.756, 0.94, 1.039),
            (2.017, 0.951, 1.183),
            (2.31, 0.963, 1.286),
            (2.6, 0.978, 1.316),
            (3.033, 0.99, 1.326),
            (3.577, 1.005, 1.308),
            (3.926, 1.033, 1.269),
            (4.069, 1.042, 1.235),
            (4.306, 1.055, 1.117),
            (4.393, 1.062, 1.08),
            (4.402, 1.067, 1.071),
        ],
        [(2.724, 2.815, 0.079), (3.664, 3.495, 0.044)],
    )
    c.details((1.604, 2.726, 3.68), 0.113, 1.887)
    return audi_fascias(c)


def rs7():
    c = TouringBody(
        "rs7",
        [
            (0, 0.817, 0.662, 0.611),
            (0.135, 0.883, 0.701, 0.662),
            (0.417, 0.947, 0.792, 0.753),
            (0.905, 0.945, 0.865, 0.837),
            (1.341, 0.933, 0.89, 0.868),
            (1.74, 0.911, 0.906, 0.884),
            (2.26, 0.905, 0.92, 0.903),
            (3.14, 0.919, 0.936, 0.927),
            (3.916, 0.946, 0.981, 0.959),
            (4.333, 0.93, 0.992, 0.963),
            (4.728, 0.898, 0.986, 0.948),
            (5.009, 0.819, 0.969, 0.923),
        ],
        (0.986, 0.366, 0.291, 0.286),
        (3.915, 0.368, 0.296, 0.286),
        0.149,
        body_paint("8741b9", 146, 49),
        brake,
    )
    c.shell()
    c.greenhouse(
        [
            (1.348, 0.889, 0.823),
            (1.599, 1.05, 0.778),
            (1.928, 1.224, 0.725),
            (2.226, 1.341, 0.698),
            (2.543, 1.399, 0.687),
            (2.817, 1.413, 0.682),
            (3.093, 1.404, 0.68),
            (3.535, 1.365, 0.663),
            (3.921, 1.293, 0.657),
            (4.3, 1.181, 0.675),
            (4.67, 1.045, 0.713),
            (4.751, 0.993, 0.716),
        ],
        2.244,
        3.408,
        [
            (1.538, 0.931, 0.938),
            (1.701, 0.938, 1.04),
            (2.102, 0.955, 1.242),
            (2.407, 0.963, 1.298),
            (2.777, 0.971, 1.312),
            (3.175, 0.989, 1.297),
            (3.562, 1.009, 1.249),
            (3.905, 1.026, 1.185),
            (4.101, 1.063, 1.125),
            (4.134, 1.078, 1.098),
            (4.14, 1.085, 1.095),
        ],
        [(2.723, 2.795, 0.071), (3.673, 3.452, 0.026)],
    )
    c.details((1.554, 2.729, 3.684), 0.114, 1.905)
    return audi_fascias(c)


def s63():
    c = TouringBody(
        "s63",
        [
            (0, 0.781, 0.797, 0.732),
            (0.177, 0.885, 0.856, 0.792),
            (0.51, 0.938, 0.91, 0.851),
            (1.045, 0.954, 0.947, 0.893),
            (1.568, 0.941, 0.982, 0.909),
            (2.09, 0.926, 0.968, 0.921),
            (2.897, 0.917, 0.971, 0.947),
            (3.637, 0.929, 0.993, 0.969),
            (4.268, 0.956, 1.012, 0.981),
            (4.763, 0.925, 1.019, 0.961),
            (5.107, 0.883, 0.993, 0.945),
            (5.336, 0.785, 0.952, 0.881),
        ],
        (1.046, 0.367, 0.258, 0.267),
        (4.262, 0.368, 0.295, 0.267),
        0.19,
        body_paint("bbc4d0", 159, 54),
    )
    c.shell()
    c.greenhouse(
        [
            (1.518, 0.95, 0.83),
            (1.871, 1.187, 0.782),
            (2.191, 1.343, 0.728),
            (2.493, 1.447, 0.706),
            (2.777, 1.493, 0.697),
            (3.13, 1.509, 0.702),
            (3.616, 1.49, 0.708),
            (3.954, 1.444, 0.698),
            (4.166, 1.367, 0.699),
            (4.612, 1.105, 0.727),
            (4.829, 1.011, 0.712),
        ],
        2.42,
        3.974,
        [
            (1.824, 0.968, 0.971),
            (1.909, 0.975, 1.064),
            (2.14, 0.987, 1.225),
            (2.485, 1.005, 1.352),
            (2.84, 1.016, 1.394),
            (3.198, 1.024, 1.403),
            (3.564, 1.029, 1.38),
            (3.869, 1.032, 1.329),
            (4.083, 1.032, 1.248),
            (4.24, 1.032, 1.145),
            (4.341, 1.032, 1.037),
        ],
        [(2.98, 2.937, 0.077), (3.978, 3.904, 0.026)],
    )
    c.details((1.813, 2.98, 4.311), 0.133, 2.102)
    return _s63_trim(c)


def _s63_trim(c):
    w = c.w(0)
    y = 0.721
    c.relief(-1, rounded(0, 0.333, w * 1.98, 0.319, 0.051), black, 0.026)
    mouth = [
        (-0.504, 0.665),
        (-0.443, 0.736),
        (0, 0.763),
        (0.443, 0.736),
        (0.504, 0.665),
        (0.424, 0.395),
        (0.378, 0.36),
        (-0.378, 0.36),
        (-0.424, 0.395),
    ]
    c.relief(-1, mouth, intake, 0.039, chrome, 0.016)
    for x in series(-0.427, 0.427, 17):
        c.strip(
            -1,
            [
                (x * 0.92, 0.368 + 0.065 * (abs(x) / 0.43) ** 9),
                (x, 0.603),
                (x, 0.743 - 0.022 * (x / 0.43) ** 4),
            ],
            alloy,
            0.01,
            0.054,
        )
    c.crest(-1, 0, 0.556, 0.111)
    c.relief(1, rounded(0, 0.841, 0.118, 0.121, 0.056), c.coat, 0.069)
    c.crest(1, 0, 0.843, 0.052)
    c.strip(-1, [(-0.476, 0.26), (0.476, 0.26)], alloy, 0.014, 0.042)
    c.strip(1, [(-0.645, 0.762), (0, 0.767), (0.645, 0.762)], chrome, 0.011, 0.043)
    c.plate(1, 0.603)
    for s in sides:
        # Projector and segmented running lights sit inside shaped bezels.
        outer = w * 0.978
        x = 0.476
        xy = [
            (x, y + 0.013),
            (x + 0.065, y - 0.109),
            (outer - 0.105, y - 0.105),
            (outer, y - 0.058),
            (outer + 0.012, y + 0.067),
            (x + 0.182, y + 0.049),
        ]
        c.relief(-1, [(s * a, b) for a, b in xy], tint, 0.033, carbon, 0.011)
        c.strip(
            -1,
            [(s * (x + 0.04), y + 0.008), (s * (outer - 0.08), y + 0.036), (s * outer, y + 0.042)],
            led,
            0.012,
            0.049,
        )
        for k in series(x + 0.094, outer - 0.046, 2):
            p = c.end(-1, s * k, y - 0.043, 0.055)
            rod(add(p, (0, 0, 0.02)), p, 0.034, clear)
            c.strip(
                -1,
                [(s * (k - 0.03), y - 0.062), (s * (k + 0.024), y - 0.062)],
                led,
                0.008,
                0.062,
            )
        # Side intake outline and a body-coloured outer bumper fold.
        shape = [
            (0.509, 0.206),
            (0.563, 0.433),
            (0.66, 0.461),
            (w - 0.038, 0.412),
            (w - 0.008, 0.302),
            (w - 0.058, 0.205),
        ]
        c.relief(-1, [(s * a, b) for a, b in shape], intake, 0.036, carbon, 0.015)
        for k in range(3):
            c.strip(
                -1,
                [(s * 0.556, 0.278 + 0.061 * k), (s * (w - 0.036), 0.29 + 0.065 * k)],
                steel,
                0.011,
                0.051,
            )
        c.strip(
            -1,
            [(s * 0.475, 0.189), (s * (w - 0.008), 0.168), (s * (w - 0.018), 0.374)],
            chrome,
            0.019,
            0.058,
        )
        c.deck(
            s,
            [(0.47, 0.021), (0.545, 0.246), (0.626, 0.63), (0.773, 1.114), (0.86, 1.405)],
            shadow(c.coat, 0.67),
        )
        c.deck(
            s,
            [(0.416, 0.139), (0.464, 0.32), (0.523, 0.647), (0.584, 1.128), (0.641, 1.292)],
            c.coat,
            0.012,
        )

        _s63_corners(c, s, y)
    _s63_stern(c)
    return c.finish()


def _s63_corners(c, s, y):
    # Return the lens and lower intake around the full radius of each bumper.
    # A tapered reflector continues the LED brow onto the front fender.
    w = c.w(0)

    def frame(shape, mat, dx=0.009):
        pts = [c.side(s, z, k, dx) for z, k in shape]
        slab(pts, (s * 0.016, 0, 0), mat, carbon)

    def lamp(d, corner, stations, material, trim):
        rows = []
        for i, (z, top, base) in enumerate(stations):
            if i == 0:
                rows.append([c.end(d, s * corner, h, 0.04) for h in (top, base)])
            k = z if d < 0 else c.length - z
            rows.append([c.side(s, k, h, 0.011) for h in (top, base)])
        grid(rows, material, (s, 0, d * 0.28))
        for index in (0, 1):
            tube([add(p[index], (s * 0.002, 0, 0)) for p in rows], 0.007, black)
        tube([add(p[0], (s * 0.009, -0.017, 0)) for p in rows[:-1]], 0.009, trim)

    reach = 0.423
    lamp(
        -1,
        w * 0.976,
        [
            (0.005, y + 0.055, y - 0.067),
            (0.062, y + 0.062, y - 0.059),
            (0.169, y + 0.083, y - 0.045),
            (reach * 0.78, y + 0.101, y + 0.044),
            (reach, y + 0.101, y + 0.095),
        ],
        glass,
        led,
    )
    tube(
        [c.side(s, z, y - 0.044 + 0.20 * z, 0.018) for z in series(0.026, reach * 0.73, 5)],
        0.008,
        clear,
    )
    # Large triangular duct behind the outer bumper blade.
    limit = 0.259
    shape = [
        (0.008, 0.431),
        (0.076, 0.444),
        (limit * 0.83, 0.402),
        (limit, 0.275),
        (limit * 0.84, 0.202),
        (0.033, 0.196),
        (0.001, 0.236),
    ]
    frame(shape, intake, 0.024)
    tube([c.side(s, z, h, 0.028) for z, h in shape], 0.014, alloy, 6, True)
    for i in [0, 1]:
        tube([c.side(s, z, 0.271 + 0.068 * i, 0.031) for z in series(0, 0.177, 5)], 0.009, steel)
    c.deck(s, [(0.879, 0.33), (0.903, 0.611), (0.955, 1.08), (0.929, 1.33)], seal, 0.003)
    aft = [(0.001, 0.804, 0.718), (0.116, 0.831, 0.769), (0.256, 0.862, 0.851)]
    lamp(1, c.w(c.length) * 0.976, aft, paint("590914", 84, 78), stop)


def _s63_stern(c):
    length = c.length
    w = c.w(length) * 0.981
    c.relief(1, rounded(0, 0.603, 0.519, 0.145, 0.024), shadow(c.coat, 0.64), 0.043)
    width = 0.794
    z0 = length - (0.22)

    def lip(u, t):
        z = lerp(z0, length, t)
        rise = (0.024) * (1 - 0.68 * u * u) * t * t
        return c.top(u * width, z, rise + 0.003)

    us = series(-1, 1, 29)
    surface(lip, us, series(0, 1, 7), c.coat, Y)
    grid([[lip(u, 1) for u in us], [c.top(u * width, length, -0.01) for u in us]], c.coat, Z)
    tube([lip(u, 1) for u in us], 0.009, shadow(c.coat, 0.53))
    for s in sides:

        def xy(points):
            return [(s * x, y) for x, y in points]

        outline = [
            (0.241, 0.745),
            (0.614, 0.819),
            (w, 0.804),
            (w, 0.71),
            (0.634, 0.654),
            (0.494, 0.668),
        ]
        c.relief(1, xy(outline), paint("890c20", 73, 48), 0.04, black, 0.008)
        c.strip(1, xy([(0.257, 0.748), (0.60, 0.798), (w, 0.785)]), stop, 0.014, 0.058)
        c.strip(
            1,
            xy([(0.326, 0.742), (0.549, 0.678), (0.685, 0.693), (w, 0.769)]),
            red,
            0.009,
            0.054,
        )
        for i in range(7):
            x = 0.426 + 0.047 * i
            c.strip(
                1,
                xy([(x, 0.742 + 0.009 * i), (x + 0.023, 0.708 + 0.001 * i)]),
                stop,
                0.01,
                0.054,
            )
        c.strip(
            1,
            xy([(0.383, 0.692), (0.31, 0.544), (0.273, 0.519), (0, 0.511)]),
            seal,
            0.006,
            0.012,
        )
        c.strip(1, xy([(0.612, 0.485), (w, 0.469)]), red, 0.011, 0.028)
    outline = [
        (-w, 0.198),
        (-w, 0.288),
        (-0.683, 0.432),
        (-0.57, 0.456),
        (0.57, 0.456),
        (0.683, 0.432),
        (w, 0.288),
        (w, 0.198),
        (0.474, 0.145),
        (-0.474, 0.145),
    ]
    c.relief(1, outline, carbon, 0.032, black, 0.012)
    c.strip(1, outline[1:7], alloy, 0.011, 0.054)
    for x in series(-0.429, 0.429, 6):
        ys = [(0.188, 0.007), (0.151, 0.055), (0.172, 0.092), (0.253, 0.073), (0.324, 0.048)]
        blade = [c.end(1, x, y, lift) for y, lift in ys]
        slab(blade, (0.014, 0, 0), black)
    for s in sides:
        for x in [0.536, 0.694]:
            c.relief(1, rounded(s * x, 0.288, 0.149, 0.106, 0.022), intake, 0.071, chrome, 0.012)
            c.relief(1, rounded(s * x, 0.287, 0.119, 0.078, 0.013), black, 0.074, steel, 0.006)
    bx = -0.445
    by = 0.624
    c.relief(1, rounded(bx, by, 0.073, 0.032, 0.003), red, 0.028)
    c.relief(1, rounded(bx + 0.068, by, 0.069, 0.024, 0.002), alloy, 0.029)

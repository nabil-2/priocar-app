"""Four separate coachwork studies in metres, measured from the front bumper.

Proportions follow the 8Y Sportback, C8 Avant, C8 Sportback and V223 saloon.
Each window aperture has its own spline, independent of the roof and the hood.
"""

from chassis import *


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
            sculpt += 0.023 * arch * a - 0.028 * (1 - arch) * a * a
        sculpt -= (0.062 if self.amg else 0.05) * (1 - 0.7 * arch) * (1 - t) ** 3
        sculpt -= 0.022 * smooth(t, 0.84, 1)
        # Integrate the long shoulder crease in the door skin itself so
        # seams, handle recesses and reflections follow the same contour.
        d = self.h(z) - y
        peak = 0.007 if self.amg else 0.015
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
        surface(self.top, us, zs, self.coat, Y)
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
                return paint("19222c", 120, 43) if i == 1 else glass if i == 0 else tint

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
            surface(
                painted,
                series(start, end, 68),
                [0, 0.13, 0.31, 0.52, 0.73, 0.91, 1],
                self.coat,
                (s, 0, 0),
            )

            # The pillar boundaries are ruled oblique curves, not vertical
            # painted strips. The third pane pinches to a different shape on
            # the hatch, Avant and fastback.
            def window(z, t, lift=0.009):
                return flank(s, z, lerp(low(z), high(z), t), lift)

            positions = series(a, b, 78)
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

                mat = seal if i % 2 else paint("29425c", 124, 36) if i == 0 else tint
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
        y = h(z)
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
        # Lip, raised central blade and inverse ramp under the rear edge.
        hatch = self.id == "rs3"

        def edge(u, t):
            x, y, z = rail(back, u)
            return (
                x * 1.018,
                y + 0.022 + 0.025 * t * t,
                z - 0.087 + (0.365 if hatch else 0.414) * t - 0.024 * u * u,
            )

        lower = lambda u, t: add(edge(u, t), (0, -0.028 - 0.055 * (1 - t), 0))
        us = series(-1, 1, 22)
        surface(edge, us, series(0, 1, 5), black if hatch else self.coat, Y)
        surface(lower, us, series(0, 1, 5), carbon, (0, -1, 0))
        for t in [0, 1]:
            grid([[fn(u, t) for u in us] for fn in (edge, lower)], carbon, (0, 0, 2 * t - 1))
        for s in sides:
            grid([[fn(s, t) for t in series(0, 1, 6)] for fn in (edge, lower)], black, (s, 0, 0))
            tube(
                [add(rail(z, 0.917 * s), (s * 0.01, 0, 0)) for z in series(back, end, 12)],
                0.022,
                black,
                7,
            )
        tube([add(edge(u, 1), (0, -0.025, 0.004)) for u in series(-0.46, 0.46, 15)], 0.011, red)
        tube(
            [
                add(rail(end - 0.067 + 0.002 * k, u), (0, 0.022, 0.026))
                for k, u in enumerate(series(-0.71, 0.25, 15))
            ],
            0.012,
            black,
        )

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
            q = add(p, (s * 0.144, 0.066, -0.052))
            rod(p, q, 0.021, carbon, 8)
            oval(q, (0.119, 0.061, 0.071), black, 18, 8)
            oval(
                add(q, (0, 0.022, -0.011)),
                (0.119, 0.053, 0.069),
                self.coat if self.amg else carbon,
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
            # Fuel filler and subtle shut line in the rear fender.
            if s == 1:
                z = self.rear[0] + 0.136 if self.amg else self.rear[0] - 0.028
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
            (0, 0.777, 0.733, 0.674),
            (0.116, 0.831, 0.769, 0.698),
            (0.316, 0.882, 0.828, 0.759),
            (0.62, 0.91, 0.872, 0.805),
            (0.96, 0.917, 0.898, 0.84),
            (1.36, 0.891, 0.922, 0.866),
            (1.702, 0.875, 0.91, 0.878),
            (2.24, 0.878, 0.921, 0.897),
            (2.87, 0.887, 0.944, 0.924),
            (3.53, 0.909, 0.963, 0.945),
            (3.92, 0.887, 0.968, 0.939),
            (4.20, 0.868, 0.966, 0.926),
            (4.381, 0.811, 0.935, 0.894),
        ],
        (0.942, 0.332, 0.265, 0.247),
        (3.573, 0.331, 0.245, 0.247),
        0.173,
        body_paint("80d62c", 96, 60),
    )
    c.shell()
    c.greenhouse(
        [
            (1.215, 0.898, 0.817),
            (1.43, 1.052, 0.782),
            (1.72, 1.232, 0.736),
            (2.03, 1.367, 0.693),
            (2.31, 1.428, 0.677),
            (2.68, 1.449, 0.682),
            (3.057, 1.443, 0.686),
            (3.592, 1.412, 0.685),
            (3.815, 1.378, 0.683),
            (3.93, 1.328, 0.696),
            (4.332, 0.968, 0.793),
        ],
        2.084,
        3.825,
        [
            (1.464, 0.934, 0.94),
            (1.576, 0.937, 1.065),
            (1.853, 0.949, 1.222),
            (2.132, 0.955, 1.31),
            (2.482, 0.961, 1.341),
            (2.936, 0.973, 1.328),
            (3.313, 0.989, 1.298),
            (3.511, 0.997, 1.256),
            (3.695, 1.001, 1.08),
            (3.747, 1.002, 1.007),
        ],
        [(2.511, 2.597, 0.076), (3.33, 3.19, 0.052)],
    )
    c.details((1.472, 2.515, 3.469), 0.113, 1.734)
    return touring(c)


def rs6():
    c = TouringBody(
        "rs6",
        [
            (0, 0.804, 0.649, 0.635),
            (0.128, 0.886, 0.721, 0.683),
            (0.379, 0.942, 0.79, 0.762),
            (0.804, 0.957, 0.869, 0.812),
            (0.99, 0.961, 0.887, 0.834),
            (1.392, 0.937, 0.922, 0.876),
            (1.842, 0.914, 0.916, 0.887),
            (2.43, 0.912, 0.923, 0.906),
            (3.19, 0.929, 0.949, 0.937),
            (3.898, 0.958, 0.972, 0.952),
            (4.414, 0.94, 0.989, 0.946),
            (4.779, 0.91, 0.98, 0.939),
            (4.995, 0.852, 0.942, 0.884),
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
            (1.336, 0.904, 0.84),
            (1.665, 1.13, 0.77),
            (2.044, 1.336, 0.718),
            (2.379, 1.423, 0.69),
            (2.773, 1.458, 0.695),
            (3.195, 1.454, 0.696),
            (3.733, 1.429, 0.693),
            (4.064, 1.394, 0.688),
            (4.248, 1.359, 0.682),
            (4.398, 1.296, 0.687),
            (4.946, 0.967, 0.796),
        ],
        2.194,
        4.274,
        [
            (1.561, 0.933, 0.936),
            (1.706, 0.939, 1.043),
            (2.041, 0.957, 1.229),
            (2.268, 0.969, 1.306),
            (2.602, 0.98, 1.348),
            (3.035, 0.989, 1.348),
            (3.633, 1.001, 1.321),
            (3.95, 1.008, 1.28),
            (4.138, 1.01, 1.213),
            (4.411, 1.015, 1.056),
            (4.452, 1.016, 1.025),
        ],
        [(2.873, 2.949, 0.088), (3.792, 3.61, 0.059)],
    )
    c.details((1.559, 2.873, 3.795), 0.121, 1.86)
    return touring(c)


def rs7():
    c = TouringBody(
        "rs7",
        [
            (0, 0.817, 0.662, 0.611),
            (0.135, 0.883, 0.701, 0.662),
            (0.417, 0.947, 0.792, 0.753),
            (0.905, 0.961, 0.865, 0.837),
            (1.341, 0.933, 0.89, 0.868),
            (1.74, 0.911, 0.906, 0.884),
            (2.26, 0.905, 0.92, 0.903),
            (3.14, 0.919, 0.936, 0.927),
            (3.916, 0.96, 0.976, 0.957),
            (4.333, 0.945, 0.979, 0.958),
            (4.728, 0.913, 0.969, 0.937),
            (5.009, 0.832, 0.936, 0.876),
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
            (1.364, 0.89, 0.84),
            (1.594, 1.072, 0.781),
            (1.927, 1.243, 0.736),
            (2.226, 1.358, 0.698),
            (2.548, 1.414, 0.683),
            (2.808, 1.427, 0.68),
            (3.098, 1.418, 0.677),
            (3.47, 1.377, 0.669),
            (3.862, 1.304, 0.666),
            (4.281, 1.181, 0.675),
            (4.739, 0.998, 0.707),
            (4.836, 0.946, 0.696),
        ],
        2.224,
        3.378,
        [
            (1.538, 0.925, 0.931),
            (1.723, 0.933, 1.054),
            (2.102, 0.948, 1.235),
            (2.407, 0.952, 1.305),
            (2.777, 0.961, 1.328),
            (3.203, 0.979, 1.303),
            (3.56, 0.998, 1.256),
            (3.881, 1.028, 1.186),
            (4.111, 1.071, 1.116),
            (4.157, 1.088, 1.091),
        ],
        [(2.779, 2.868, 0.081), (3.682, 3.526, 0.038)],
    )
    c.details((1.54, 2.779, 3.686), 0.115, 1.827)
    return touring(c)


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
    return touring(c)


def rings(c, d, y):
    for x in [-0.101, -0.0337, 0.0337, 0.101]:
        p = c.end(d, x, y, 0.071 if d < 0 else 0.024)
        lathe(
            p,
            (0, 0, d),
            [(-0.009, 0.046), (0.002, 0.047), (0.005, 0.046), (0.005, 0.038), (0.002, 0.037)],
            [carbon, chrome, chrome, steel],
            16,
        )


def touring(c):
    amg = c.id == "s63"
    hatch = c.id == "rs3"
    estate = c.id == "rs6"
    w = c.w(0)
    L = c.length
    y = 0.721 if amg else 0.661 if hatch else 0.614
    c.relief(-1, rounded(0, 0.333, w * 1.98, 0.319, 0.051), black, 0.026)
    if amg:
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
    else:
        r = 0.458 if hatch else 0.512
        mouth = [
            (-r - 0.015, 0.478),
            (-r + 0.091, y + 0.004),
            (r - 0.091, y + 0.004),
            (r + 0.015, 0.478),
            (r - 0.031, 0.246),
            (r - 0.093, 0.202),
            (-r + 0.093, 0.202),
            (-r + 0.031, 0.246),
        ]
        c.relief(-1, mouth, intake, 0.044, carbon, 0.023)
        # Interleaved raised octagonal grille ribs.
        for j in range(7):
            cy = 0.246 + j * 0.049
            for i in range(-7, 8):
                x = 0.061 * i + 0.03 * (j % 2)
                if abs(x) > 0.424 - abs(cy - 0.407) * 0.27:
                    continue
                pts = [
                    c.end(-1, x + 0.032 * cos(a), cy + 0.032 * sin(a), 0.052)
                    for a in series(-pi / 2, pi / 2, 3)
                ]
                for p, q in zip(pts, pts[1:]):
                    quad(
                        p,
                        q,
                        add(q, (0.006, 0, 0.002)),
                        add(p, (0.006, 0, 0.002)),
                        carbon,
                        (0, 0, -1),
                    )
        rings(c, -1, 0.536)
        rings(c, 1, 0.839 if not hatch else 0.865)
        box((-0.277, 0.497, -0.037), (0.067, 0.029, 0.009), red)
        box((-0.216, 0.497, -0.037), (0.056, 0.026, 0.008), alloy)
        c.plate(1, 0.627 if not hatch else 0.717)
    for s in sides:
        # Projector and segmented running lights sit inside shaped bezels.
        outer = w * 0.978
        x = 0.476 if amg else 0.416 if hatch else 0.435
        xy = [
            (x, y + 0.013),
            (x + 0.065, y - 0.109),
            (outer - 0.105, y - 0.105),
            (outer, y - 0.058),
            (outer + 0.012, y + 0.067),
            (x + 0.182, y + 0.049),
        ]
        c.relief(-1, [(s * a, b) for a, b in xy], tint, 0.033, carbon, 0.011)
        if hatch:
            c.relief(
                -1,
                [(s * 0.344, 0.619), (s * 0.469, 0.694), (s * 0.509, 0.561), (s * 0.371, 0.51)],
                black,
                0.027,
            )
            for k in range(3):
                c.strip(
                    -1,
                    [(s * (0.28 + 0.058 * k), 0.699), (s * (0.319 + 0.058 * k), 0.699)],
                    intake,
                    0.015,
                    0.025,
                )
        c.strip(
            -1,
            [(s * (x + 0.04), y + 0.008), (s * (outer - 0.08), y + 0.036), (s * outer, y + 0.042)],
            led,
            0.012,
            0.049,
        )
        count = 3 if amg else 6 if estate else 5
        for i, k in enumerate(series(x + 0.094, outer - 0.046, count - 1)):
            if amg:
                p = c.end(-1, s * k, y - 0.043, 0.055)
                rod(add(p, (0, 0, 0.02)), p, 0.034, clear)
                c.strip(
                    -1,
                    [(s * (k - 0.03), y - 0.062), (s * (k + 0.024), y - 0.062)],
                    led,
                    0.008,
                    0.062,
                )
            else:
                h = 0.015 if estate else 0.05 * (1 - i / count)
                c.strip(-1, [(s * k, y - 0.06), (s * (k + 0.014), y - 0.04 + h)], led, 0.008, 0.057)
        # Side intake outline and a body-coloured outer bumper fold.
        shape = (
            [
                (0.509, 0.206),
                (0.563, 0.433),
                (0.66, 0.461),
                (w - 0.038, 0.412),
                (w - 0.008, 0.302),
                (w - 0.058, 0.205),
            ]
            if amg
            else (
                [
                    (0.493, 0.211),
                    (0.565, 0.451),
                    (0.729, 0.46),
                    (w - 0.009, 0.42),
                    (w - 0.024, 0.201),
                ]
                if hatch
                else [
                    (0.462, 0.21),
                    (0.647, 0.464),
                    (w - 0.021, 0.455),
                    (w - 0.007, 0.392),
                    (w - 0.035, 0.213),
                ]
            )
        )
        c.relief(-1, [(s * a, b) for a, b in shape], intake, 0.036, carbon, 0.015)
        for k in range(3 if amg else 0):
            c.strip(
                -1,
                [(s * 0.556, 0.278 + 0.061 * k), (s * (w - 0.036), 0.29 + 0.065 * k)],
                steel if amg else carbon,
                0.011,
                0.051,
            )
        c.strip(
            -1,
            [(s * 0.475, 0.189), (s * (w - 0.008), 0.168), (s * (w - 0.018), 0.374)],
            chrome if amg else c.coat,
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

        corners(c, s, y)
    stern(c)
    return c.finish()


def corners(c, s, y):
    # Return the lens and lower intake around the full radius of each bumper.
    # A tapered reflector continues the LED brow onto the front fender.
    amg = c.amg
    hatch = c.id == "rs3"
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

    reach = 0.423 if amg else 0.378 if hatch else 0.335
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
    limit = 0.259 if amg else 0.217 if hatch else 0.165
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
    tube([c.side(s, z, h, 0.028) for z, h in shape], 0.014, alloy if amg else carbon, 6, True)
    if amg:
        for i in [0, 1]:
            tube(
                [c.side(s, z, 0.271 + 0.068 * i, 0.031) for z in series(0, 0.177, 5)], 0.009, steel
            )
    c.deck(s, [(0.879, 0.33), (0.903, 0.611), (0.955, 1.08), (0.929, 1.33)], seal, 0.003)
    # The rear lights have very different side silhouettes. The Sportback
    # lens angles back toward the tailgate while the S-Class wraps forward.
    aft = {
        "rs3": [
            (0.001, 0.822, 0.679),
            (0.068, 0.84, 0.686),
            (0.15, 0.834, 0.733),
            (0.225, 0.812, 0.798),
        ],
        "rs6": [
            (0.001, 0.812, 0.671),
            (0.093, 0.833, 0.671),
            (0.232, 0.845, 0.770),
            (0.31, 0.851, 0.839),
        ],
        "rs7": [
            (0.001, 0.829, 0.704),
            (0.072, 0.813, 0.701),
            (0.146, 0.775, 0.717),
            (0.203, 0.738, 0.73),
        ],
        "s63": [(0.001, 0.804, 0.718), (0.116, 0.831, 0.769), (0.256, 0.862, 0.851)],
    }[c.id]
    lamp(1, c.w(c.length) * 0.976, aft, paint("590914", 84, 78), stop)
    if not amg:
        frame(
            [
                (c.length - 0.002, 0.439),
                (c.length - 0.076, 0.415),
                (c.length - 0.201, 0.234),
                (c.length - 0.081, 0.205),
                (c.length, 0.216),
            ],
            carbon,
            0.021,
        )
        tube(
            [c.side(s, c.length - z, 0.443 - 1.11 * z, 0.027) for z in [0.036, 0.073, 0.118]],
            0.009,
            red,
        )


def stern(c):
    amg = c.amg
    hatch = c.id == "rs3"
    estate = c.id == "rs6"
    fast = c.id == "rs7"
    length = c.length
    w = c.w(length) * 0.981
    # Recessed plate plinth, top shut line and connecting light bars.
    py = 0.603 if amg else 0.717 if hatch else 0.627
    c.relief(1, rounded(0, py, 0.519, 0.145, 0.024), shadow(c.coat, 0.64), 0.043)
    if fast:
        c.relief(
            1,
            [
                (-w, 0.841),
                (0, 0.788),
                (w, 0.841),
                (w, 0.705),
                (0.41, 0.718),
                (0, 0.732),
                (-0.41, 0.718),
                (-w, 0.705),
            ],
            black,
            0.027,
        )
        c.strip(
            1,
            [
                (-w, 0.805),
                (-0.618, 0.801),
                (-0.38, 0.766),
                (0, 0.765),
                (0.38, 0.766),
                (0.618, 0.801),
                (w, 0.805),
            ],
            stop,
            0.013,
            0.057,
        )
    elif estate:
        c.strip(
            1,
            [(-w, 0.803), (-0.51, 0.786), (0, 0.78), (0.51, 0.786), (w, 0.803)],
            black,
            0.023,
            0.032,
        )
        c.strip(1, [(-w, 0.82), (0, 0.797), (w, 0.82)], steel, 0.006, 0.048)
    elif hatch:
        c.strip(1, [(-w, 0.82), (0, 0.789), (w, 0.82)], black, 0.011, 0.036)
    if not c.box:
        # Continuous trailing edge rising out of the hatch/deck. The RS7 has
        # an integrated lip, the S-Class a shallower rollover and inset lid.
        width = 0.914 if fast else 0.794
        z0 = length - (0.162 if fast else 0.22)

        def lip(u, t):
            z = lerp(z0, length, t)
            rise = (0.054 if fast else 0.024) * (1 - 0.68 * u * u) * t * t
            return c.top(u * width, z, rise + 0.003)

        us = series(-1, 1, 29)
        surface(lip, us, series(0, 1, 7), c.coat, Y)
        grid([[lip(u, 1) for u in us], [c.top(u * width, length, -0.01) for u in us]], c.coat, Z)
        tube([lip(u, 1) for u in us], 0.009, shadow(c.coat, 0.53))
    for s in sides:

        def xy(points):
            return [(s * x, y) for x, y in points]

        if amg:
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
        elif hatch:
            # Facelift arrowhead pixels and blacked-out upper shoulder.
            c.relief(
                1,
                xy(
                    [
                        (0.266, 0.804),
                        (0.596, 0.829),
                        (w, 0.849),
                        (w, 0.681),
                        (0.621, 0.699),
                        (0.413, 0.738),
                    ]
                ),
                paint("410a16", 48, 37),
                0.042,
                black,
                0.009,
            )
            for i in range(7):
                x = 0.338 + i * 0.065
                y = 0.772 + i * 0.002
                k = 0.016 + 0.002 * i
                c.strip(1, xy([(x + k, y + k), (x, y), (x + k, y - k)]), stop, 0.012, 0.058)
            c.strip(
                1,
                xy([(0.601, 0.736), (0.546, 0.562), (0.478, 0.524), (0, 0.509)]),
                seal,
                0.005,
                0.014,
            )
            c.relief(
                1,
                xy([(0.65, 0.461), (0.743, 0.532), (w, 0.501), (w, 0.269), (0.773, 0.279)]),
                black,
                0.03,
            )
            c.strip(1, xy([(0.744, 0.49), (0.777, 0.295)]), stop, 0.013, 0.043)
        else:
            c.relief(
                1,
                xy(
                    [
                        (0.233, 0.773),
                        (0.549, 0.811),
                        (w, 0.836),
                        (w, 0.697),
                        (0.703, 0.66),
                        (0.551, 0.679),
                        (0.402, 0.724),
                    ]
                ),
                paint("650d20", 57, 47),
                0.043,
                black,
                0.012,
            )
            c.strip(1, xy([(0.251, 0.766), (0.53, 0.79), (w, 0.808)]), stop, 0.012, 0.062)
            for k in range(10):
                u = 0.377 + 0.043 * k
                base = 0.742 - 0.045 * sin(pi * k / 12)
                if estate:
                    path = [(u, 0.773 + 0.002 * k), (u + 0.009, base)]
                else:
                    path = [(u + 0.028, 0.767 + 0.002 * k), (u, base)]
                c.strip(1, xy(path), stop, 0.009, 0.061)
            c.strip(
                1,
                xy([(0.256, 0.761), (0.538, 0.728), (0.656, 0.718), (w, 0.743)]),
                red,
                0.008,
                0.063,
            )
            c.strip(
                1,
                xy([(0.557, 0.713), (0.487, 0.55), (0.41, 0.521), (0, 0.508)]),
                seal,
                0.005,
                0.014,
            )
            c.strip(1, xy([(0.808, 0.42), (0.746, 0.42), (0.681, 0.323)]), red, 0.012, 0.025)
    # Rear diffusers have a continuous rolled edge. Outer vertical reflectors
    # on the Audi bumpers flank recessed oval housings with two inner bores.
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
    c.strip(1, outline[1:7], alloy if amg else steel, 0.011, 0.054)
    for x in series(-0.429, 0.429, 6):
        ys = [(0.188, 0.007), (0.151, 0.055), (0.172, 0.092), (0.253, 0.073), (0.324, 0.048)]
        blade = [c.end(1, x, y, lift) for y, lift in ys]
        slab(blade, (0.014, 0, 0), black)
    if hatch:
        c.strip(1, [(0, 0.287), (0, 0.414)], red, 0.012, 0.047)
    for s in sides:
        if amg:
            for x in [0.536, 0.694]:
                c.relief(
                    1, rounded(s * x, 0.288, 0.149, 0.106, 0.022), intake, 0.071, chrome, 0.012
                )
                c.relief(1, rounded(s * x, 0.287, 0.119, 0.078, 0.013), black, 0.074, steel, 0.006)
        else:
            cx = 0.606
            cy = 0.302

            def ellipse(a, b):
                return [(s * cx + a * cos(t), cy + b * sin(t)) for t in series(0, tau, 28)[:-1]]

            c.relief(1, ellipse(0.164, 0.093), intake, 0.056, black, 0.02)
            c.relief(1, ellipse(0.154, 0.082), black, 0.062, alloy, 0.01)
            for i in sides:
                u = s * cx + i * 0.065
                c.relief(
                    1,
                    [(u + 0.058 * cos(t), cy + 0.056 * sin(t)) for t in series(0, tau, 14)[:-1]],
                    intake,
                    0.069,
                    steel,
                    0.006,
                )
    bx = -0.445
    by = 0.655 if hatch else 0.624
    c.relief(1, rounded(bx, by, 0.073, 0.032, 0.003), red, 0.028)
    c.relief(1, rounded(bx + 0.068, by, 0.069, 0.024, 0.002), alloy, 0.029)

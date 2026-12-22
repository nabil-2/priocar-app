"""Section lofts for the three sports cars. All longitudinal stations in metres."""

from chassis import *
from cabin import deck, interior


class Coupe(Body):
    def top(self, u, z, dy=0):
        v = abs(u)
        crown = self.crown(z)
        peak = self.h(z) + crown
        # The deck rolls outward to a raised shoulder over each axle.
        y = lerp(self.c(z), peak, smooth(v, 0.24, 0.805)) - crown * (
            1 - sqrt(1 - span(v, 0.805, 1) ** 2)
        )
        y -= 0.012 * sin(pi * span(v, 0, 0.81)) ** 2
        return (u * self.w(z), y + dy, self.depth(z, v))

    def end(self, d, x, y, lift=0):
        # Match the local flank width of the curved bumper, including at the chin.
        z = self.length if d > 0 else 0
        return (x, y, self.depth(z, x / self.side(1, z, y)[0]) + d * lift)

    def side(self, s, z, y, dx=0):
        h = self.h(z)
        t = span(y, self.sill, h)
        arch = max(smooth(abs(z - a), r + 0.38, r - 0.02) for a, r, *_ in self.axles)
        cabin = smooth(z, self.front[0] + 0.23, self.front[0] + 0.48) * smooth(
            z, self.rear[0] - 0.135, self.rear[0] - 0.59
        )
        sill = (
            (0.013 + 0.039 * smooth(z, 0, 0.47) * smooth(z, self.length, self.length - 0.47))
            * (1 - arch * 0.72)
            * (1 - t) ** 3
        )
        v = 0.023 * sin(pi * t) - sill
        if self.id == "spider":
            # Rounded convex belt above the undercut in the rocker panel.
            v += cabin * (
                0.023 * sin(pi * t) ** 2 - 0.024 * smooth(t, 0.31, 0.62) * smooth(t, 1, 0.62)
            )
        elif self.id == "gt3rs":
            v -= cabin * 0.036 * sin(pi * t) ** 2
            v += 0.011 * smooth(t, 0.49, 0.87) * smooth(t, 1, 0.87)
        else:
            v -= cabin * (
                0.064 * sin(pi * t) ** 2 + 0.019 * smooth(t, 0.57, 0.79) * smooth(t, 1, 0.79)
            )
        return (s * (self.w(z) + v + dx), y, self.depth(z, 1))

    def contour(self, nose, tail):
        """Apply bumper rake uniformly to bodywork, lips and inlaid details.
        The normals follow the inverse transpose of the local deformation.
        """
        for end, knots in ((-1, nose), (1, tail)):
            offset = curve(knots)
            for i in range(0, len(data), 32):
                if data[i + 31] >= 128:  # Keep the wheels round next to the short overhang.
                    continue
                y, z = struct.unpack_from("<ff", data, i + 4)
                d = z if end < 0 else self.length - z
                if d >= 0.55 or y >= 1.1:
                    continue
                weight = smooth(d, 0.55, 0.13)
                dz = offset(y)
                if not dz:
                    continue
                dy = (offset(y + 0.001) - offset(y - 0.001)) * 500
                slope = (smooth(d + 0.001, 0.55, 0.13) - smooth(d - 0.001, 0.55, 0.13)) * 500
                nx, ny, nz = struct.unpack_from("<fff", data, i + 12)
                nz /= 1 - end * dz * slope
                struct.pack_into(
                    "<ffff", data, i + 8, z + weight * dz, *norm((nx, ny - nz * weight * dy, nz))
                )

    def port(self, d, s, rows, mat, depth=0.03):
        """Continuous bumper fascia following both the plan curvature and the rake."""
        lo, hi = profiles(rows)
        us = series(0, 1, 7)
        xs = sorted(set([r[0] for r in rows] + series(rows[0][0], rows[-1][0], 12)))

        def p(u, x, offset=depth):
            return self.end(d, s * x, lerp(lo(x), hi(x), u), offset)

        surface(p, us, xs, mat, mul(Z, d))
        edge = [(u, x) for u, order in ((0, xs), (1, xs[::-1])) for x in order]
        grid([[p(u, x, v) for u, x in edge] for v in [depth, -0.014]], mat, mul(Z, d), True)
        for x in [xs[0], xs[-1]]:
            grid([[p(u, x, v) for u in us] for v in [depth, -0.014]], mat, mul(X, s))

    def diffuser(self, w, n=6):
        y = self.sill + 0.061
        for s in sides:
            self.port(
                1,
                s,
                [
                    (0, y - 0.095, y + 0.097),
                    (0.67 * w, y - 0.095, y + 0.084),
                    (0.84 * w, y - 0.091, y + 0.076),
                    (w, y - 0.068, y + 0.045),
                ],
                carbon,
                0.044,
            )
        for x in series(-w * 0.75, w * 0.75, n - 1):
            box(self.end(1, x, y, 0.037), (0.018, 0.169, 0.103), black, 0.007, 0)

    def inset(self, s, rows, mat, dx=0.009, lip=None):
        """Conformal detail on concave doors. Each section gives z and both edges."""
        lo, hi = profiles(rows)
        zs = sorted(
            set(
                [r[0] for r in rows]
                + series(rows[0][0], rows[-1][0], max(8, int((rows[-1][0] - rows[0][0]) * 20)))
            )
        )

        def p(t, z):
            return self.side(s, z, lerp(lo(z), hi(z), t), dx)

        surface(p, series(0, 1, 4), zs, mat, mul(X, s))
        if lip:
            tube(
                [p(t, z) for t, order in ((0, zs), (1, zs[::-1])) for z in order],
                0.006,
                lip,
                5,
                True,
            )

    def canopy(self, roof, panes, front, rear, pillar):
        # Independent longitudinal rail width, roof and side-glass curves.
        height, rail = profiles(roof)
        track = self.id == "gt3rs"
        start, end, seat, belt, ceiling = (
            (1.81, 3.032, 2.563, 0.865, 1.243) if track else (2.006, 3.281, 2.814, 0.949, 1.29)
        )
        interior(
            roof[0][0],
            front,
            seat,
            belt,
            ceiling,
            style="track" if track else "luxury",
            width=0.714,
        )
        deck(self, roof[0][0], start, 0.942)
        deck(self, end, roof[-1][0] - 0.073, 0.765)
        if track:
            # Tubular half-cage behind the two light bucket seats.
            for s in sides:
                tube(
                    [
                        (s * 0.55, 0.775, 2.854),
                        (s * 0.508, 1.156, 2.943),
                        (s * 0.428, 1.18, 2.946),
                        (0, 1.189, 2.946),
                    ],
                    0.022,
                    carbon,
                    8,
                )
                rod((s * 0.48, 1.14, 2.95), (-s * 0.486, 0.865, 3.546), 0.019, carbon, 8)
        a, b = roof[0][0], roof[-1][0]
        rs = sorted(set([r[0] for r in roof] + [front, rear] + series(a, b, 47)))

        def panel(u, z):
            y = height(z) - (0.041 * u * u + 0.026 * u**8)
            # Curved transverse glass boundaries.
            bow = 0.115 * smooth(z, front + 0.18, front - 0.9) - 0.055 * smooth(
                z, rear - 0.16, rear + 0.85
            )
            return (rail(z) * u, y, z + u * u * bow)

        def panel_material(j, i):
            if rs[j] < front or rs[j] >= rear:
                return glazing(glass if rs[j] < front else tint)
            return carbon if track else glazing(tint)

        surface(panel, series(-1, 1, 26), rs, panel_material, Y)
        for z in (front, rear):
            tube([panel(u, z) for u in series(-1, 1, 24)], 0.006, seal, 5)
        lo, hi = profiles(panes)
        zs = sorted(set([r[0] for r in panes] + series(panes[0][0], panes[-1][0], 39)))
        for s in sides:
            # Join the upper rail to the shoulder with a continuous tumblehome.
            def point(z, t):
                top = panel(s, z)
                foot = self.top(s * 0.955, top[2], -0.029)
                return add(blend(foot, top, t), (s * 0.039 * sin(pi * t), 0, 0))

            def rail_at(z):
                k = z
                for _ in range(5):
                    k += z - panel(1, k)[2]
                return k

            for l, r in [(a, rail_at(zs[0])), (rail_at(zs[-1]), b)]:
                surface(
                    lambda t, z: point(z, t),
                    series(0, 1, 8),
                    series(l, r, 22),
                    self.coat,
                    mul(X, s),
                )
            tube([point(z, 1) for z in rs], 0.012, self.coat, 7)

            def window(t, z, dx=0.008):
                k = rail_at(z)
                y = lerp(lo(z), hi(z), t)
                bot, top = point(k, 0), point(k, 1)
                x = point(k, span(y, bot[1], top[1]))[0]
                return (x + s * dx, y, z)

            for t in (0, 1):
                surface(
                    lambda z, f: blend(point(rail_at(z), t), window(t, z), f),
                    zs,
                    [0, 1],
                    self.coat,
                    mul(X, s),
                )
            for z in [zs[0], zs[-1]]:
                grid(
                    [
                        [point(rail_at(z), t) for t in series(0, 1, 7)],
                        [window(t, z) for t in series(0, 1, 7)],
                    ],
                    seal,
                    mul(X, s),
                )
            surface(window, series(0, 1, 7), zs, glazing(glass), mul(X, s))
            edge = [window(t, z) for t, order in ((0, zs), (1, zs[::-1])) for z in order]
            tube(edge, 0.011, seal, 6, True)
            if self.id == "bodo":
                tube([add(p, (0.008 * s, 0, 0)) for p in edge], 0.004, steel, 4, True)
            surface(
                lambda u, t: window(t, lerp(*pillar, t) + u, 0.014),
                [-0.038, 0.017],
                series(0, 1, 11),
                black,
                mul(X, s),
            )
            tube(
                [window(t, lerp(*pillar, t) + 0.014, 0.016) for t in series(0, 1, 9)],
                0.005,
                carbon,
                5,
            )
            if self.id == "gt3rs":
                tube(
                    [
                        add(panel(s * 0.273, z), (0, 0.008, 0))
                        for z in series(front + 0.035, rear - 0.055, 14)
                    ],
                    0.015,
                    carbon,
                    7,
                )
            else:
                tube(
                    [
                        add(panel(s * 0.881, z), (0, 0.005, 0))
                        for z in series(front - 0.07, rear + 0.42, 19)
                    ],
                    0.008,
                    black,
                    6,
                )

    def mirror(self, s, z, h, reach, mat):
        """Teardrop mirror with swept base, lower shell, lens and gasket."""
        stem = self.top(s * 0.953, z - 0.114, -0.013)
        rod(stem, (s * (reach - 0.084), h - 0.022, z + 0.027), 0.031, carbon, 9)

        def pod(a, t):
            return (
                s * (reach + 0.137 * cos(a) * t),
                h + 0.073 * sin(a) * t + 0.014 * cos(a) * t,
                z + 0.036 * cos(a) * t,
            )

        grid(
            [
                [add(pod(a, k), (0, 0, dz)) for a in series(0, tau, 20)[:-1]]
                for k, dz in (
                    (0.01, -0.134),
                    (0.49, -0.116),
                    (0.84, -0.077),
                    (1, -0.017),
                    (0.94, 0.014),
                )
            ],
            lambda j, i: mat if i < 10 else carbon,
            lambda p: (p[0] - s * reach, p[1] - h, p[2] - z),
            True,
        )
        edge = [add(pod(a, 0.94), (0, 0, 0.015)) for a in series(0, tau, 20)[:-1]]
        cap(edge, Z, clear)
        tube(edge, 0.007, seal, 5, True)

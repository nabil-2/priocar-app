"""Wheel assemblies, coachwork lofts, glazing and trim for PrioCar."""

from mesh import *


def wheel(p, axis, r, w, rim, design, caliper):
    with rolling_wheel(p):
        _road_wheel(p, axis, r, w, rim, design, caliper)


def _road_wheel(p, axis, r, w, rim, design, caliper):
    n = 40
    tire = paint("1e2024", 4, 189)
    groove = paint("121416", 12, 204)
    track = w * 0.5
    lathe(
        p,
        axis,
        [
            (-track + 0.03, 0),
            (-track + 0.03, 0.92 * r),
            (-track + 0.052, r),
            (-0.11 * w, r),
            (-0.09 * w, r - 0.006),
            (0.09 * w, r - 0.006),
            (0.11 * w, r),
            (track - 0.047, r),
            (track - 0.022, r - 0.009),
            (track - 0.006, r - 0.026),
            (track, rim + 0.019),
            (track - 0.003, rim),
            (track - 0.045, rim),
            (track - 0.045, 0),
        ],
        [
            tire,
            tire,
            rubber,
            groove,
            groove,
            groove,
            rubber,
            tire,
            tire,
            rubber,
            tire,
            tire,
            intake,
        ],
        n,
    )
    c = add(p, mul(axis, track))
    u, v = basis(axis)

    def local(rad, ang, h):
        return add(add(c, mul(axis, h)), mul(radial(u, v, ang), rad))

    # Tread sipes sweep across the shoulder. Keep them inside the rolling
    # radius but slightly proud of the facets between successive tyre rings.
    for i in range(n):
        angle = tau * i / n
        for sign in sides:
            for a, b in [
                ((0.11 * w, r, 0.21), (track - 0.047, r, 0.49)),
                ((track - 0.047, r, 0.49), (track - 0.022, r - 0.009, 0.61)),
                ((track - 0.022, r - 0.009, 0.61), (track - 0.006, r - 0.026, 0.69)),
            ]:
                pts = [
                    local(radius, angle + tau / n * (arc + edge), sign * depth - track)
                    for (depth, radius, arc), edge in ((a, 0), (a, 0.14), (b, 0.14), (b, 0))
                ]
                quad(*pts, groove, radial(u, v, angle))
    if design in ("talladega", "golf6r"):
        _talladega(c, axis, rim, local, front=p[2] < 2.0)
        return
    # A single valve per rim makes rotation readable on symmetric multi-spokes.
    rod(local(rim - 0.015, 0.48, -0.003), local(rim - 0.018, 0.48, 0.012), 0.007, seal, 7)
    rod(local(rim - 0.018, 0.48, 0.012), local(rim - 0.018, 0.48, 0.015), 0.006, steel, 7)
    paintwork = {
        "gt3rs": paint("cd122c", 113, 60),
        "spider": alloy,
        "lc70": carbon,
        "g63": black,
        "s63": steel,
        "bodo": carbon,
        "rs3": carbon,
        "rs6": steel,
        "rs7": carbon,
    }[design]
    edge = paintwork if design in ("gt3rs", "lc70", "g63") else alloy
    lathe(
        c,
        axis,
        [
            (-0.037, rim),
            (-0.004, rim + 0.005),
            (0.002, rim - 0.002),
            (0.002, rim - 0.012),
            (-0.009, rim - 0.02),
            (-0.036, rim - 0.02),
        ],
        [paintwork, edge, paintwork, paintwork, black],
        n,
    )
    disk = rim * 0.74
    lathe(
        c,
        axis,
        [(-0.038, disk), (-0.033, disk), (-0.033, 0.073), (-0.031, 0.071), (-0.031, 0)],
        [steel, paint("757981", 113, 137), steel, carbon],
        28,
    )
    if design != "lc70":
        for j in range(20):
            a = tau * j / 20
            hole = [
                local(disk * 0.86 + 0.005 * cos(t), a + 0.03 * sin(t), -0.032)
                for t in (0, 1.57, 3.14, 4.71)
            ]
            quad(*hole, intake, axis)
        cal = [
            local(disk * x, 2.4 + y, -0.018)
            for x, y in [
                (0.65, -0.42),
                (0.91, -0.44),
                (1.03, -0.28),
                (1.03, 0.22),
                (0.94, 0.39),
                (0.65, 0.39),
            ]
        ]
        # Rotor, drilled holes and hub turn, but the caliper stays on its bracket.
        with rolling_wheel(None):
            slab(cal, mul(axis, 0.03), caliper)
    spokes = {
        "gt3rs": (10, 0.072),
        "spider": (5, 0),
        "lc70": (6, 0),
        "g63": (10, 0.081),
        "s63": (10, 0.095),
        "bodo": (12, 0.069),
        "rs3": (5, 0.19),
        "rs6": (5, 0.21),
        "rs7": (5, 0.18),
    }
    count, fork = spokes[design]
    for j in range(count):
        a = tau * j / count + 0.19
        t = 0.10 if count == 10 else 0.185
        bend = {"rs7": 0.21, "rs3": 0.12, "s63": 0.08, "bodo": -0.11}.get(design, 0)
        base = [
            local(rim * rad, a + offset, d)
            for rad, offset, d in [
                (0.19, -t * 1.25, -0.011),
                (0.19, t * 1.25, -0.011),
                (0.52, t + bend * 0.54, 0.004),
                (0.52, -t + bend * 0.54, 0.004),
            ]
        ]
        slab(base, mul(axis, 0.02), paintwork)
        for side in sides if fork else (0,):
            second = 0.033 if count == 10 else (0.063 if fork else 0.13)
            root = side * t * 0.52 + bend * 0.5
            tip = side * fork + bend
            blade = [
                local(rim * rad, a + off, d)
                for rad, off, d in [
                    (0.46, root - t * 0.64, 0.003),
                    (0.46, root + t * 0.64, 0.003),
                    (0.978, tip + second, -0.001),
                    (0.978, tip - second, -0.001),
                ]
            ]
            slab(blade, mul(axis, 0.019), paintwork)
            if design in ("rs3", "rs6", "rs7", "s63", "bodo", "g63"):
                highlight = [
                    blade[0],
                    blade[-1],
                    blend(blade[2], blade[-1], 0.54),
                    blend(blade[1], blade[0], 0.57),
                ]
                quad(
                    *(add(q, mul(axis, 0.0018)) for q in highlight),
                    alloy if design != "g63" else steel,
                    axis
                )
    lathe(
        c,
        axis,
        [
            (-0.024, 0.059),
            (-0.006, 0.06),
            (0.002, 0.051),
            (0.002, 0.028),
            (0.008, 0.025),
            (0.008, 0),
        ],
        [paintwork, paintwork, paintwork, edge, black],
        16,
    )
    for j in range(5 if design != "lc70" else 6):
        a = tau * j / (5 if design != "lc70" else 6)
        rod(
            local(0.039, a, 0.001),
            local(0.039, a, 0.009),
            0.006,
            steel if design != "gt3rs" else black,
            5,
        )


def _talladega(center, axis, rim, local, front):
    """19-inch Golf VI R wheel, section dimensions in metres.

    The five paired spokes have flat outer faces, beveled edges and a
    recessed centre rib between the two through slots. 19 inches refers
    to the bead seat, so the polished lip projects slightly past it.
    """
    silver = paint("cdd0d4", 158, 53)
    flank = paint("767c83", 151, 68)
    recess = paint("454a52", 124, 86)
    gloss = paint("15171b", 128, 45)
    lathe(
        center,
        axis,
        [
            (-0.039, rim),
            (-0.005, rim + 0.01),
            (0.001, rim + 0.009),
            (0.003, rim + 0.005),
            (0, rim - 0.006),
            (-0.013, rim - 0.013),
            (-0.041, rim - 0.019),
        ],
        [recess, silver, chrome, silver, flank, recess],
        50,
    )
    # Ventilated steel rotors with a machined lip. The front discs are
    # 345 mm in diameter, the rears 310 mm. No cross-drilling on this car.
    rotor = 0.1725 if front else 0.155
    lathe(
        center,
        axis,
        [
            (-0.044, rotor),
            (-0.038, rotor),
            (-0.037, rotor - 0.004),
            (-0.037, 0.091),
            (-0.034, 0.085),
            (-0.03, 0),
        ],
        [recess, steel, paint("777777", 126, 118), steel, carbon],
        36,
    )
    u, v = basis(axis)

    def xy(x, y, depth):
        return add(add(center, mul(axis, depth)), add(mul(u, x), mul(Y, y)))

    # Axle-facing R caliper and its small cast ridge remain fixed while the
    # disc rotates. The slider sits on opposite sides of the two axles.
    with rolling_wheel(None):
        side = axis[0] if front else -axis[0]
        outer = [
            (rotor - 0.048, -0.058),
            (rotor - 0.026, -0.074),
            (rotor + 0.011, -0.059),
            (rotor + 0.024, -0.027),
            (rotor + 0.024, 0.037),
            (rotor + 0.008, 0.069),
            (rotor - 0.028, 0.068),
            (rotor - 0.048, 0.044),
        ]
        slab([xy(side * x, y, -0.021) for x, y in outer], mul(axis, 0.028), gloss, black)
        tube(
            [
                xy(side * (rotor + x), y, -0.019)
                for x, y in [(0.008, -0.055), (0.015, -0.029), (0.015, 0.03), (0.005, 0.057)]
            ],
            0.004,
            carbon,
            5,
        )
        if front:
            for path in [
                [
                    (-0.012, -0.021),
                    (-0.012, 0.02),
                    (0.004, 0.02),
                    (0.011, 0.013),
                    (0.011, 0.004),
                    (0.002, -0.001),
                    (-0.012, -0.001),
                ],
                [(0, -0.001), (0.012, -0.021)],
            ]:
                tube([xy(side * (rotor - 0.009) - x, y, -0.017) for x, y in path], 0.003, white, 5)

    # Concave five-bolt dish and a raised black centre cap.
    lathe(
        center,
        axis,
        [
            (-0.030, 0.076),
            (-0.008, 0.076),
            (-0.002, 0.066),
            (-0.005, 0.044),
            (-0.007, 0.033),
            (-0.003, 0.032),
            (-0.002, 0.029),
            (-0.001, 0),
        ],
        [recess, flank, silver, silver, seal, chrome, gloss],
        30,
    )
    for k in range(5):
        a = -pi / 2 + tau * k / 5
        bolt = local(0.056, a, 0)
        lathe(
            bolt,
            axis,
            [(-0.006, 0.019), (0.001, 0.018), (0.002, 0.016), (0.001, 0.0135), (-0.001, 0)],
            [silver, silver, steel, intake],
            14,
        )
        lathe(bolt, axis, [(0, 0.009), (0.002, 0.009), (0.002, 0)], [carbon, black], 6)
        radial_axis, tangent = radial(u, v, a), radial(u, v, a + pi / 2)

        def section(radius, lateral, depth):
            return add(
                add(center, mul(axis, depth)), add(mul(radial_axis, radius), mul(tangent, lateral))
            )

        for sign in sides:
            # From the fastener outward, the blades narrow, bow outward
            # over the caliper and finally meet the outside edge of the rim.
            cross_sections = []
            for r, inside, outside, h in [
                (0.042, 0.012, 0.029, -0.004),
                (0.052, 0.017, 0.036, 0.000),
                (0.064, 0.017, 0.037, 0.002),
                (0.074, 0.013, 0.037, 0.005),
                (0.099, 0.012, 0.038, 0.007),
                (0.169, 0.014, 0.043, 0.009),
                (0.208, 0.016, 0.047, 0.008),
                (0.224, 0.017, 0.048, 0.006),
                (0.235, 0.011, 0.048, 0.004),
                (0.239, 0.005, 0.046, 0.001),
            ]:
                w = outside - inside
                cross_sections.append(
                    [
                        section(r, sign * t, d)
                        for t, d in [
                            (inside, -0.017),
                            (inside, h - 0.007),
                            (inside + 0.003, h - 0.003),
                            (inside + w * 0.55, h + 0.001),
                            (outside - 0.003, h),
                            (outside, h - 0.004),
                            (outside, -0.017),
                        ]
                    ]
                )
            palette = [recess, flank, silver, silver, alloy, flank]
            grid(cross_sections, lambda j, i: palette[i], axis)
        # Recessed rib and the asymmetric highlights inside the dark channels.
        rows = []
        for r, w, h in [
            (0.068, 0.01, -0.007),
            (0.083, 0.006, -0.005),
            (0.162, 0.006, -0.002),
            (0.216, 0.008, -0.005),
            (0.231, 0.011, -0.003),
            (0.243, 0.022, 0),
        ]:
            rows.append(
                [
                    section(r, t, d)
                    for t, d in [(-w, h - 0.009), (-w * 0.74, h), (w * 0.74, h), (w, h - 0.009)]
                ]
            )
        grid(rows, lambda j, i: flank if i == 1 else recess, axis)

    # Raised metal strokes on the recessed hub badge.
    for path in [
        [(-0.012, 0.023), (0, 0.003), (0.012, 0.023)],
        [(-0.025, 0.009), (-0.011, -0.022), (0, -0.003), (0.011, -0.022), (0.025, 0.009)],
    ]:
        tube([xy(x, y, 0.002) for x, y in path], 0.0029, chrome, 6)
    rod(local(rim - 0.014, pi / 2, -0.018), local(rim - 0.021, pi / 2, 0.006), 0.006, black, 8)
    rod(local(rim - 0.021, pi / 2, 0.006), local(rim - 0.021, pi / 2, 0.011), 0.005, steel, 8)


class Body:
    def __init__(self, id, shape, front, rear, sill, coat, caliper=brake):
        self.id, self.length, self.coat, self.sill = id, shape[-1][0], coat, sill
        self.front, self.rear = front, rear
        self.axles = (front, rear)
        self.w, self.c, self.h = profiles(shape)
        self.truck = id in ("lc70", "g63")
        self.box = id in ("lc70", "g63", "rs3", "rs6")
        self.short = id in ("spider", "gt3rs")
        self.gap = 0.08 if self.truck else 0.025
        self.caliper = caliper
        self.stations = sorted(
            set(
                [v[0] for v in shape]
                + [0.042, 0.087, self.length - 0.045, self.length - 0.09]
                + series(0, self.length, 43)
            )
        )
        self.bow = 0.045 if self.truck else 0.228 if self.short else 0.11

    def depth(self, z, u):
        # Curved bumpers terminate on the same perimeter as the upper panels.
        return z + self.bow * (0.24 * u * u + 0.76 * u**6) * (
            smooth(z, 0.53, 0) - smooth(z, self.length - 0.53, self.length)
        )

    def top(self, u, z, dy=0):
        c, h = self.c(z), self.h(z)
        v = abs(u)
        crown = 0.012 if self.truck else 0.047
        y = lerp(c, h + crown, smooth(v, 0.33, 0.79)) - crown * (
            1 - sqrt(1 - span(v, 0.79, 1) ** 2)
        )
        if self.short:
            y -= 0.017 * sin(pi * span(v, 0, 0.72)) ** 2
        return (u * self.w(z), y + dy, self.depth(z, v))

    def floor(self, z):
        for centre, r, *_ in self.axles:
            rad = r + self.gap
            if abs(centre - z) < rad - 1e-8:
                return r + sqrt(max(0, rad**2 - (z - centre) ** 2))
        return self.sill

    def side(self, s, z, y, dx=0):
        h = self.h(z)
        t = span(y, self.sill, h)
        # Recessed waist, curved shoulder and rocker returns, wider fenders.
        arch = max(smooth(abs(z - a), r + 0.38, r - 0.02) for a, r, *_ in self.axles)
        curve = (0.011 if self.truck else 0.038) * sin(pi * t)
        hollow = (0.011 if self.truck else 0.036) * (1 - arch) * sin(pi * t) ** 2
        base = (0.023 if self.truck else 0.075) * (1 - arch * 0.65) * (1 - t) ** 3
        v = curve - hollow - base
        return (s * (self.w(z) + v + dx), y, self.depth(z, 1))

    def end(self, d, x, y, lift=0):
        z = self.length if d > 0 else 0
        return (x, y, self.depth(z, x / self.w(z)) + d * lift)

    def shell(self):
        us = [-1, -0.996, -0.987, -0.96, -0.91, -0.865, -0.81, -0.73, -0.61, -0.51, -0.39, -0.23, 0]
        us += [-v for v in us[-2::-1]]
        stations = sorted(set(self.stations))
        xs = []
        archPaths = []
        for centre, r, w, rim in self.axles:
            a = r + self.gap
            zs = [centre + a * cos(v) for v in series(pi, 0, 26)]
            xs.extend(zs)
            archPaths.append((centre, r, w, rim, zs))
        allz = sorted(set(stations + xs))
        if self.id == "spider":
            for rows in ([z for z in allz if z <= 1.985], [z for z in allz if z >= 3.044]):
                surface(self.top, us, rows, self.coat, Y)
            for s in sides:
                surface(
                    self.top,
                    [s * u for u in us if u >= 0.81],
                    [z for z in allz if 1.985 <= z <= 3.044],
                    self.coat,
                    Y,
                )
        else:
            from cabin import tub

            start, end = (1.81, 3.032) if self.id == "gt3rs" else (2.006, 3.281)
            tub(self, us, allz, start, end, self.sill + 0.075, 0.946)
        for s in sides:
            for a, r, w, rim, zs in archPaths:
                x = self.w(a) - w / 2 + (0.073 if self.truck else 0.009)
                wheel((s * x, r, a), mul(X, s), r, w, rim, self.id, self.caliper)
                start, end = zs[0], zs[-1]
                arch = (
                    [(start, self.sill), (start, r)]
                    + [(k, self.floor(k)) for k in allz if start < k < end]
                    + [(end, r), (end, self.sill)]
                )
                outer = [self.side(s, k, y) for k, y in arch]
                inner = [(s * (x - w * 0.6), p[1], p[2]) for p in outer]
                grid([outer, inner], intake, lambda p: (0, r - p[1], a - p[2]))
                cap(inner, (s, 0, 0), intake)
                lip = [(s * (x + w * 0.5 + 0.018), p[1] + 0.003, p[2]) for p in outer]
                band = []
                for k, y in arch:
                    rad = r + self.gap
                    g = 0.075 if self.truck else 0.029
                    z = k + (k - a) / rad * g
                    band.append(self.side(s, z, y + max(0, (y - r) / rad) * g, 0.004))
                accent = carbon if self.truck else self.coat
                grid([outer, lip], shadow(accent, 0.63), lambda p: (0, r - p[1], a - p[2]))
                grid([lip, band], accent, (s, 0, 0))
                tube(lip, 0.011 if self.truck else 0.005, accent, 4)
            rows = []
            normals = []
            for z in allz:
                y = self.floor(z)
                f = [y]
                for a, r, *_ in self.axles:
                    if abs(abs(z - a) - r - self.gap) < 1e-8:
                        f = [y, r] if z < a else [r, y]
                for low in f:
                    row = [
                        self.side(s, z, lerp(low, self.h(z), v))
                        for v in [0, 0.08, 0.19, 0.36, 0.56, 0.73, 0.85, 0.94, 1]
                    ]
                    rows.append(row)
                    # Arch samples are unequally spaced. Compute the normal
                    # from the continuous flank to avoid spoke-like highlights.
                    ns = []
                    for x, y, _ in row:
                        tangent = sub(self.side(s, z + 0.001, y), self.side(s, z - 0.001, y))
                        up = sub(self.side(s, z, y + 0.001), self.side(s, z, y - 0.001))
                        ns.append(norm(mul(cross(up, tangent), s)))
                    normals.append(ns)
            grid(rows, self.coat, ns=normals)
            edge = [self.side(s, z, self.sill, 0.004) for z in allz if self.floor(z) == self.sill]
            for p, q in zip(edge, edge[1:]):
                if q[2] - p[2] > 0.5:
                    continue
                quad(
                    p, q, (q[0], q[1] - 0.041, q[2]), (p[0], p[1] - 0.041, p[2]), carbon, (s, 0, 0)
                )
            for z, y in [(self.front[0], self.front[1]), (self.rear[0], self.rear[1])]:
                rod((0, y, z), (s * (self.w(z) - 0.12), y, z), 0.045, black)
        box(
            (0, self.sill + 0.015, self.length / 2),
            (2 * min(self.w(0), self.w(self.length), 0.69), 0.087, self.length - 0.08),
            black,
            0.065,
        )
        for d in sides:
            z = 0 if d < 0 else self.length

            def fascia(u, v):
                p = self.top(u, z)
                y = lerp(self.sill, p[1], v)
                x = u * abs(self.side(1, z, y)[0])
                return (x, y, self.depth(z, u))

            surface(fascia, us, [0, 0.15, 0.4, 0.65, 0.85, 1], self.coat, (0, 0, d))
            surface(
                lambda u, v: (
                    u * self.w(z),
                    self.sill - v * 0.052,
                    self.depth(z, u) + d * v * 0.034,
                ),
                us,
                [0, 0.6, 1],
                carbon,
                (0, -0.1, d),
            )

    def deck(self, s, points, mat=seal, r=0.005):
        tube([self.top(s * u, z, 0.005) for u, z in points], r, mat, 5)

    def seam(self, s, points, mat=seal, r=0.004):
        pts = []
        for p, q in zip(points, points[1:]):
            n = max(1, int(hypot(q[0] - p[0], q[1] - p[1]) / 0.065))
            for f in series(0, 1, n)[:-1]:
                pts.append(self.side(s, *[lerp(a, b, f) for a, b in zip(p, q)], 0.002))
        pts.append(self.side(s, *points[-1], 0.002))
        tube(pts, r, mat, 4)

    def plate(self, d, y):
        p = self.end(d, 0, y, 0.031)
        box(p, (0.48, 0.117, 0.02), black, 0.016, 2)
        box(add(p, (0, 0, d * 0.011)), (0.454, 0.099, 0.009), white, 0.008, 2)
        box(add(p, (-d * 0.207, 0, d * 0.018)), (0.036, 0.096, 0.008), blue)
        for i in range(-2, 3):
            box(add(p, (i * 0.052, 0, d * 0.018)), (0.029, 0.013, 0.004), steel)

    def relief(self, d, xy, mat, lift=0.016, rim=None, r=0.009):
        pts = []
        for p, q in zip(xy, xy[1:] + xy[:1]):
            n = 1 + int(abs(q[0] - p[0]) / 0.075)
            pts.extend(
                self.end(d, lerp(p[0], q[0], v), lerp(p[1], q[1], v), lift)
                for v in series(0, 1, n)[:-1]
            )
        # Follow the horizontal curvature of the fascia, including the
        # centre of a wide grille. Interpolate analytical surface normals.
        x0, y0, _ = mul(tuple(map(sum, zip(*pts))), 1 / len(pts))
        centre = self.end(d, x0, y0, lift)
        width = self.w(0 if d < 0 else self.length)

        def normal(p):
            x = p[0] / width
            return norm((self.bow * (0.48 * x + 4.56 * x**5) / width, 0, d))

        step = (0, 0, d * (lift + 0.03))
        for p, q in zip(pts, pts[1:] + pts[:1]):
            tri(centre, p, q, mat, n=(normal(centre), normal(p), normal(q)))
            quad(p, q, sub(q, step), sub(p, step), carbon, sub(p, centre))
        if rim:
            tube(pts, r, rim, 6, True)

    def strip(self, d, xy, mat, r=0.01, lift=0.031):
        pts = []
        for p, q in zip(xy, xy[1:]):
            n = 1 + int(abs(q[0] - p[0]) / 0.085)
            pts.extend(
                self.end(d, lerp(p[0], q[0], v), lerp(p[1], q[1], v), lift)
                for v in series(0, 1, n)[:-1]
            )
        tube(pts + [self.end(d, *xy[-1], lift)], r, mat, 6)

    def outlet(self, x, y, r):
        p = self.end(1, x, y, 0.026)
        lathe(
            p,
            Z,
            [
                (-0.11, r),
                (0.039, r),
                (0.043, r * 0.95),
                (0.043, r * 0.86),
                (0.005, r * 0.86),
                (0.005, 0),
            ],
            [steel, alloy, chrome, carbon, intake],
            18,
        )

    def cabin(self, shape, front, rear, pillars, roof=None, sun=False):
        # The transverse screen curves around both A-pillars. Front/rear
        # glass, roof and all side windows share the same frame rails.
        height, width = profiles(shape)
        z0, z1 = shape[0][0], shape[-1][0]
        bow = 0.04 if self.truck else 0.135

        def rail(z, u):
            frac = smooth(z, z0, front) * smooth(z, z1, rear)
            dz = (
                bow
                * (1 - u * u)
                * (smooth(z, rear - 0.16, rear + 0.36) - smooth(z, front + 0.18, front - 0.36))
            )
            rise = (0.031 if self.truck else 0.058) * (0.6 + 0.4 * frac)
            y = height(z) - rise * (u * u * 0.62 + u**8 * 0.38)
            return width(z) * u, y, z + dz

        def base(z, s):
            return self.top(0.935 * s, z, -0.012)

        us = [
            -1,
            -0.974,
            -0.945,
            -0.895,
            -0.82,
            -0.67,
            -0.49,
            -0.3,
            0,
            0.3,
            0.49,
            0.67,
            0.82,
            0.895,
            0.945,
            0.974,
            1,
        ]
        zones = [(z0, front, glass), (front, rear, roof or self.coat), (rear, z1, tint)]
        for idx, (a, b, mat) in enumerate(zones):
            m = (
                (0.01 if self.truck and idx == 2 else 0.038)
                if idx != 1
                else min(0.13, (b - a) * 0.16)
            )
            start, end = a + m, b - m
            zs = sorted(
                set([a, b, start, end] + [p[0] for p in shape if a < p[0] < b] + series(a, b, 13))
            )

            def color(j, i):
                edge = min(i, len(us) - 2 - i)
                if edge < 2:
                    return self.coat
                if idx == 1 and not sun:
                    return mat
                if zs[j] < start or zs[j] >= end:
                    return self.coat if idx != 1 else mat
                if edge == 2 or zs[j] == start or zs[j + 1] == end:
                    return black
                return tint if idx == 1 else mat

            surface(lambda u, z: rail(z, u), us, zs, color, Y)
            for s in sides:
                tube([rail(z, s * 0.968) for z in zs], 0.009, roof or self.coat, 5)
        for s in sides:
            glassEnd = z1 - (0.11 if self.truck else 0.32 if self.box else 0.38)

            def flank(z, t):
                if z > rear and not self.truck:
                    # Flow glass topology into the narrowing rear quarter-light.
                    cutoff = 0.19 if self.box else 0.51 if self.id == "gt3rs" else 0.34
                    t -= cutoff * span(z, rear, glassEnd) ** 1.5 * min(t / 0.94, (1 - t) / 0.06)
                x, y, q = blend(base(z, s), rail(z, s), t)
                return x + s * 0.023 * sin(t * pi), y, q

            steps = sorted(
                set(
                    series(z0, z1, 48)
                    + [r[0] for r in shape]
                    + [k for p in pillars for k in (p - 0.035, p + 0.035)]
                )
            )
            ts = [0, 0.075, 0.105, 0.27, 0.54, 0.79, 0.91, 0.94, 1]

            def pane(i, j):
                z = (steps[j] + steps[j + 1]) / 2
                t = (ts[i] + ts[i + 1]) / 2
                h = height(z) - base(z, s)[1]
                glassStart = z0 + (0.04 if self.truck else 0.08)
                if z < glassStart or z > glassEnd or h < 0.14 or t < 0.075 or t > 0.94:
                    return self.coat
                if t < 0.105 or t > 0.91 or any(abs(z - p) < 0.036 for p in pillars):
                    return seal
                return glass if z < pillars[0] else tint

            surface(flank, steps, ts, pane, (s, 0, 0))
            active = [
                z
                for z in steps
                if height(z) - base(z, s)[1] > 0.14 and z < z1 - (0.1 if self.truck else 0.36)
            ]
            if active:
                trim = chrome if self.id == "s63" else seal
                tube([add(flank(z, 0.093), (s * 0.003, 0, 0)) for z in active], 0.009, trim)
                tube([add(flank(z, 0.915), (s * 0.004, 0, 0)) for z in active], 0.012, trim)
            for z in pillars:
                tube([flank(z - 0.031, t) for t in ts], 0.009, seal)
                tube([flank(z + 0.031, t) for t in ts], 0.009, seal)
            if self.id in ("rs6", "lc70", "g63"):
                railZ = series(front + 0.12, rear - 0.12, 22)
                tube(
                    [add(rail(z, s * 0.88), (0, 0.035, 0)) for z in railZ],
                    0.023,
                    carbon if not self.truck else steel,
                    7,
                )
                for k in (0, 10, 22):
                    x, y, z = rail(railZ[k], s * 0.88)
                    box((x, y + 0.016, z), (0.054, 0.06, 0.12), black, 0.015)
        for k in range(2):
            tube(
                [
                    add(
                        rail(z0 + 0.071 + 0.003 * i, -0.78 + 0.81 * k + 0.054 * i),
                        (0, 0.009, -0.006),
                    )
                    for i in range(13)
                ],
                0.009,
                black,
            )
        if self.id == "gt3rs":
            for s in sides:
                tube(
                    [
                        add(rail(z, s * 0.53), (0, 0.013, 0))
                        for z in series(front + 0.04, rear - 0.025, 16)
                    ],
                    0.014,
                    carbon,
                    6,
                )
        if not self.truck and self.id not in ("bodo", "gt3rs"):
            oval(add(rail(rear - 0.2, 0), (0, 0.014, 0)), (0.035, 0.044, 0.097), roof or self.coat)
        if sun and self.id != "bodo":
            for t in (0, 0.5):
                z = lerp(front + 0.16, rear - 0.16, t)
                tube([add(rail(z, u), (0, 0.009, 0)) for u in us], 0.009, black)
        for z in [z0, z1]:
            edge = [rail(z, u) for u in us]
            grid(
                [edge, [(x, min(self.c(k), self.h(k)) - 0.07, k) for x, y, k in edge]],
                self.coat,
                (0, 0, 1 if z == z1 else -1),
            )

    def doors(self, zs):
        for s in sides:
            for i, z in enumerate(zs):
                bottom = self.sill + 0.085
                back = i == len(zs) - 1
                offset = 0.025 if not back else -0.32 if not self.truck else -0.14
                line = [
                    (z, self.h(z) + 0.005),
                    (z - 0.008, self.h(z) * 0.8),
                    (z + offset * 0.75, bottom + 0.115),
                    (z + offset, bottom),
                ]
                self.seam(s, line)
                if i:
                    handle = z - 0.16
                    h = self.h(handle) - (0.148 if self.truck else 0.078)
                    p = self.side(s, handle, h, 0.012)
                    box(
                        p,
                        (0.026, 0.041, 0.166),
                        carbon if self.truck else shadow(self.coat, 0.75),
                        0.017,
                        0,
                    )
                    box(
                        add(p, (s * 0.016, 0.007, 0)),
                        (0.016, 0.022, 0.146),
                        alloy if self.id == "s63" else self.coat,
                        0.01,
                        0,
                    )
            self.seam(s, [(zs[0] + 0.025, self.sill + 0.085), (zs[-1] + offset, self.sill + 0.085)])
            z = zs[0] + (0.2 if not self.short else 0.33)
            p = self.side(s, z, self.h(z), -0.005)
            m = add(p, (0.098 * s, 0.136 if self.truck else 0.079, -0.027))
            rod(p, m, 0.023, carbon)
            if not self.truck:
                # The narrow indicator and reflective rear glass distinguish
                # each mirror from the body at steep viewing angles.
                oval((m[0], m[1] - 0.019, m[2] + 0.021), (0.131, 0.048, 0.077), carbon)
            if self.truck:
                box(m, (0.196, 0.176, 0.105), black, 0.034, 2)
                box(add(m, (0, 0, 0.053)), (0.169, 0.146, 0.008), clear, 0.023, 2)
            else:
                oval(m, (0.132, 0.062, 0.083), self.coat if self.short else carbon)
                oval(add(m, (0, 0, 0.053)), (0.103, 0.045, 0.034), clear)
                tube(
                    [
                        add(m, (s * 0.109, -0.007, 0.029)),
                        add(m, (s * 0.128, -0.007, -0.021)),
                        add(m, (s * 0.073, -0.007, -0.071)),
                    ],
                    0.006,
                    led,
                )

    def aero(self, s, xy, mat, dx=0.009):
        pts = [self.side(s, z, y, dx) for z, y in xy]
        slab(pts, (s * 0.034, 0, 0), mat, carbon)

    def diffuser(self, w, n=6):
        y = self.sill + 0.053
        self.relief(
            1,
            [(-w, y - 0.073), (w, y - 0.073), (w * 0.84, y + 0.119), (-w * 0.84, y + 0.119)],
            carbon,
            0.021,
        )
        for x in series(-w * 0.75, w * 0.75, n - 1):
            box(self.end(1, x, y, 0.007), (0.018, 0.19, 0.132), black, 0.008, 0)

    def crest(self, d, x, y, r=0.074):
        p = self.end(d, x, y, 0.109 if self.truck else 0.082)
        lathe(
            p,
            (0, 0, d),
            [
                (-0.036, r),
                (0.002, r),
                (0.005, r * 0.95),
                (0.005, r * 0.86),
                (0.002, r * 0.84),
                (0.002, 0),
            ],
            [black, chrome, chrome, steel, black],
            24,
        )
        for i in range(3):
            ds = [
                add(p, (a * r * sin(i * tau / 3 + b), a * r * cos(i * tau / 3 + b), d * 0.009))
                for a, b in [(0, 0), (0.15, -pi / 2), (0.93, 0), (0.15, pi / 2)]
            ]
            quad(*ds, chrome, (0, 0, d))

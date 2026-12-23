"""Stepped western crown, rounded terraces and recessed glass of Marco Polo Tower."""

from math import cos, sin, radians, hypot


def terrace(m):
    # The upper floors cantilever over the harbour. The lift core stays put.
    outline = [
        (-15, -12),
        (-7, -12),
        (-6, -9),
        (-2, -8),
        (1, -12),
        (13, -12),
        (14, 0),
        (12, 10),
        (4, 13),
        (-4, 12),
        (-6, 9),
        (-14, 10),
    ]

    def floor(n):
        shift = min(n * 0.16, 2.4) - 1.4
        setback = max(0, n - 12) * 2.65
        yaw = radians(-5 + 1.3 * n + sin(n * 0.64) * 3)
        v = []
        for i, (x, y) in enumerate(outline):
            x = x + (setback if x < -5 else 0) + 1.55 * sin(0.42 * n + i * 0.65)
            y = y * 1.12 + 1.12 * sin(0.54 * n + i * 0.7)
            v.append((shift + cos(yaw) * x - sin(yaw) * y, sin(yaw) * x + cos(yaw) * y))
        # Two corner cuts keep balcony noses rounded without a dense mesh.
        for r in (0.105, 0.17):
            v = [
                (a[0] * (1 - f) + b[0] * f, a[1] * (1 - f) + b[1] * f)
                for a, b in zip(v[-1:] + v[:-1], v)
                for f in (r, 1 - r)
            ]
        return v

    ivory = "#f2eee5"
    for n in range(17):
        z = n * 3.4
        p = floor(n)
        x0 = max(0, n - 12) * 1.3

        def inset(pt, k=0.82):
            return (pt[0] * k + x0 * (1 - k), pt[1] * k)

        m.extrude(p, z if n else 0, z + 0.48 if n else 0.25, ivory, "#a4a8ae")
        for side, (a, b) in enumerate(zip(p[-1:] + p[:-1], p)):
            a1, b1 = inset(a), inset(b)
            c, d = inset(a, 0.99), inset(b, 0.99)

            def band(left, right, low, high, tint):
                m.quad(
                    (*left, z + low), (*right, z + low), (*right, z + high), (*left, z + high), tint
                )

            if n:
                band(c, d, 0.47, 0.97, ivory)
                band(c, d, 0.97, 1.27, "#95a8af")
                band(c, d, 1.27, 1.36, "#eceae4")
            band(a1, b1, 0.25, 3.54, "#46566a")
            r, s = inset(a, 0.83), inset(b, 0.83)
            count = max(1, round(hypot(a[0] - b[0], a[1] - b[1]) / 2.3))

            def along(t):
                return (r[0] + (s[0] - r[0]) * t, r[1] + (s[1] - r[1]) * t)

            for k in range(count):
                seed = side * 17 + n * 7 + k * 19
                m.glow = seed % 23 < 3
                band(
                    along((k + 0.055) / count),
                    along((k + 0.945) / count),
                    0.53,
                    3.33,
                    ("#7895ad", "#85a4ba", "#6e8498", "#68869e")[seed % 4],
                )
                m.glow = False
            m.quad((*a, z + 0.015), (*b, z + 0.015), (*b1, z + 0.015), (*a1, z + 0.015), "#88929c")
        # A concrete blade across each of the two recessed balcony partitions.
        for j in (6, 34):
            x, y = inset(p[j], 0.90)
            m.box((x, y, z + 1.82), (0.22, 1.92, 3.18), ivory, n * 1.25)
    m.extrude(floor(16), 57.8, 58.56, ivory, "#adb9c4")
    m.box((5, 1, 58.94), (7.7, 5.6, 0.79), "#e0e1dc", 16)

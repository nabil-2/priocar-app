"""Generate the nine local garage meshes. Run python3 tools/garage/models.py."""

from chassis import *
import sys
from exotic import spider, bodo
from utility import g63, lc70
from touring import rs3, rs6, rs7, s63


def gt3rs():
    c = Body(
        "gt3rs",
        [
            (0, 0.728, 0.491, 0.472),
            (0.14, 0.835, 0.61, 0.57),
            (0.47, 0.93, 0.675, 0.741),
            (0.84, 0.94, 0.736, 0.798),
            (1.05, 0.936, 0.76, 0.811),
            (1.45, 0.904, 0.806, 0.818),
            (2.12, 0.876, 0.823, 0.835),
            (2.65, 0.914, 0.857, 0.878),
            (3.18, 0.968, 0.887, 0.954),
            (3.51, 0.973, 0.919, 0.966),
            (3.9, 0.946, 0.934, 0.919),
            (4.31, 0.899, 0.91, 0.855),
            (4.57, 0.82, 0.856, 0.808),
        ],
        (0.993, 0.342, 0.276, 0.263),
        (3.45, 0.361, 0.335, 0.277),
        0.144,
        white,
        yellow,
    )
    c.shell()
    c.cabin(
        [
            (1.28, 0.815, 0.8),
            (1.57, 1.022, 0.758),
            (1.96, 1.245, 0.662),
            (2.18, 1.302, 0.646),
            (2.46, 1.323, 0.628),
            (2.78, 1.307, 0.615),
            (3.13, 1.242, 0.611),
            (3.53, 1.104, 0.591),
            (3.87, 0.93, 0.608),
        ],
        2.013,
        2.966,
        [2.663],
        carbon,
    )
    c.doors([1.51, 2.782])
    for s in sides:
        # Projector in an inclined, teardrop-shaped binnacle.
        center = (s * 0.674, 0.718, 0.361)
        axis = norm((s * 0.24, 1.05, -0.65))
        lathe(
            center,
            axis,
            [
                (-0.147, 0.134),
                (0.011, 0.164),
                (0.033, 0.15),
                (0.041, 0.14),
                (0.048, 0.128),
                (0.05, 0),
            ],
            [white, black, carbon, clear, glass],
            28,
        )
        u, v = basis(axis)

        def lamp(x, y, d):
            return add(add(add(center, mul(axis, d)), mul(u, x)), mul(v, y))

        lathe(
            lamp(0, 0, 0.052),
            axis,
            [(0, 0.069), (0.008, 0.066), (0.013, 0.052), (0.015, 0)],
            [steel, chrome, clear],
            16,
        )
        for a in sides:
            for b in sides:
                rod(
                    lamp(0.071 * a, 0.063 * b, 0.038),
                    lamp(0.071 * a, 0.063 * b, 0.068),
                    0.021,
                    led,
                    10,
                )

        # Angled cooling exits and individual brake louvres.
        def vent(x0, x1, z0, z1):
            surface(
                lambda u, z: c.top(s * u, z, 0.008), series(x0, x1, 4), series(z0, z1, 9), intake, Y
            )

        vent(0.13, 0.547, 0.52, 1.15)
        for i in range(4):
            k = 0.615 + i * 0.131
            c.deck(s, [(0.14, k + 0.039), (0.31, k), (0.526, k - 0.075)], carbon, 0.018)
        vent(0.797, 0.967, 0.818, 1.224)
        for k in series(0.854, 1.19, 7):
            c.deck(s, [(u, k + 0.028 * u) for u in series(0.803, 0.965, 4)], carbon, 0.015)
        c.deck(s, [(0.575, 0.21), (0.607, 0.47), (0.623, 0.895), (0.713, 1.26)])
        c.deck(s, [(0.066, 0.35), (0.111, 0.569), (0.07, 0.959), (0.04, 1.29)], carbon, 0.014)
        c.aero(
            s,
            [(2.768, 0.36), (2.69, 0.55), (2.736, 0.713), (3.061, 0.786), (2.982, 0.618)],
            intake,
            0.036,
        )
        c.aero(s, [(1.36, 0.326), (1.427, 0.659), (1.522, 0.687), (1.553, 0.254)], carbon, 0.033)
        c.seam(s, [(1.5, 0.277), (2.72, 0.277)], brake, 0.045)
        for t in [1.587, 1.647, 1.707, 2.505, 2.565]:
            c.seam(s, [(t, 0.235), (t + 0.038, 0.322)], white, 0.012)
        c.seam(s, [(1.412, 0.157), (2.994, 0.157)], carbon, 0.041)
        c.relief(
            -1,
            [
                (s * x, y)
                for x, y in [
                    (0.425, 0.199),
                    (0.713, 0.159),
                    (0.743, 0.423),
                    (0.684, 0.45),
                    (0.499, 0.413),
                ]
            ],
            intake,
            0.034,
            carbon,
            0.018,
        )
        for k in range(3):
            c.strip(
                -1,
                [(s * 0.52, 0.24 + 0.061 * k), (s * 0.712, 0.24 + 0.061 * k)],
                carbon,
                0.013,
                0.046,
            )
        c.strip(-1, [(s * 0.528, 0.455), (s * 0.718, 0.477)], led, 0.012)
        c.relief(
            1,
            [(s * x, y) for x, y in [(0.588, 0.26), (0.81, 0.256), (0.823, 0.48), (0.647, 0.455)]],
            black,
            0.02,
        )
        c.strip(1, [(s * 0.782, 0.708), (s * 0.5, 0.689)], stop, 0.018, 0.036)
        tube(
            [
                c.end(1, s * 0.772, 0.711, 0.048),
                c.end(1, s * 0.821, 0.724, 0.045),
                c.side(s, 4.488, 0.738, 0.008),
                c.side(s, 4.388, 0.747, 0.007),
            ],
            0.013,
            stop,
            7,
        )
        c.aero(
            s,
            [
                (4.063, 0.202),
                (4.196, 0.237),
                (4.245, 0.314),
                (4.386, 0.325),
                (4.411, 0.152),
                (4.168, 0.109),
            ],
            carbon,
            0.021,
        )
        # Two swan-neck struts with cantilevered returns.
        pts = [
            (s * 0.45, y, z)
            for z, y in [
                (3.72, 0.967),
                (3.966, 1.01),
                (4.147, 1.275),
                (4.253, 1.344),
                (4.39, 1.352),
                (4.39, 1.31),
                (4.226, 1.294),
                (4.152, 1.195),
                (4.055, 0.928),
                (3.818, 0.897),
            ]
        ]
        slab(pts, (s * 0.031, 0, 0), carbon)
        slab(
            [
                (s * 0.924, y, z)
                for z, y in [
                    (4.049, 1.344),
                    (4.508, 1.411),
                    (4.547, 1.175),
                    (4.486, 1.126),
                    (4.216, 1.16),
                    (4.052, 1.234),
                ]
            ],
            (s * 0.023, 0, 0),
            carbon,
        )
        box((s * 0.929, 1.25, 4.335), (0.012, 0.036, 0.276), brake)
        for z, y in [(4.202, 1.278), (4.325, 1.296), (4.447, 1.314)]:
            rod((s * 0.928, y, z), (s * 0.938, y, z), 0.008, alloy, 7)
        for y in (0.202, 0.268, 0.334):
            c.strip(1, [(s * 0.65, y + 0.07), (s * 0.793, y + 0.083)], carbon, 0.012, 0.042)
        c.outlet(s * 0.098, 0.296, 0.074)
        for z in series(3.895, 4.215, 7):
            c.deck(s, [(0.04, z), (0.185, z), (0.355, z)], carbon, 0.013)
    for z, y, w in [(4.21, 1.303, 0.192), (4.401, 1.337, 0.148)]:
        surface(
            lambda x, v: (
                x,
                y + 0.022 * x * x + v * 0.035 - 0.018 * sin(pi * v),
                z + w * (v - 0.5) + x * x * 0.039,
            ),
            series(-0.924, 0.924, 18),
            series(0, 1, 6),
            carbon,
            Y,
        )
        box((0, y - 0.012, z), (1.84, 0.022, w), black, 0.009)
    c.relief(
        -1,
        [
            (-0.474, 0.167),
            (0.474, 0.167),
            (0.407, 0.328),
            (0.338, 0.373),
            (-0.338, 0.373),
            (-0.407, 0.328),
        ],
        intake,
        0.042,
        carbon,
        0.02,
    )
    for x in series(-0.356, 0.356, 7):
        box((x, 0.282, -0.051), (0.009, 0.186, 0.018), carbon)
    c.relief(1, rounded(0, 0.697, 1.612, 0.119, 0.047), black, 0.021)
    c.strip(1, [(-0.771, 0.712), (0, 0.704), (0.771, 0.712)], stop, 0.012, 0.048)
    c.diffuser(0.704)
    c.plate(1, 0.51)
    return c


if __name__ == "__main__":
    fleet = {fn.__name__: fn for fn in (gt3rs, spider, lc70, g63, s63, bodo, rs3, rs6, rs7)}
    for name in sys.argv[1:] or fleet:
        body = fleet[name]()
        # The construction plans use distance aft of the front bumper.
        for i in range(0, len(data), 32):
            (z,) = struct.unpack_from("<f", data, i + 8)
            struct.pack_into("<f", data, i + 8, z - body.length / 2)
        file(name)

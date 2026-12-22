"""Upholstery, dash and instruments. Coordinates use the body's front datum."""

from mesh import *

cloth = paint("333944", 13, 177, 0, 183)
bolster = paint("151921", 35, 122, 0, 180)
trim = paint("666e79", 117, 102, 0, 189)
hide = paint("81564a", 19, 146, 0, 187)
stitch = paint("95655a", 36, 110)
liner = paint("11151c", 10, 168, 0, 140)


def cushion(x, y, z, width, height, depth, mat, rake=0.16):
    # A softly squared section and easing at the top and bottom of the pad.
    def pad(t, a):
        def soft(v):
            return (1 if v >= 0 else -1) * abs(v) ** 0.64

        h = height * soft(sin(a))
        return (
            x + width * soft(cos(a) * sin(t)),
            y + h,
            z + depth * soft(cos(a) * cos(t)) + h * rake,
        )

    grid(
        [[pad(t, a) for t in series(0, tau, 16)[:-1]] for a in series(-pi / 2, pi / 2, 10)],
        mat,
        lambda p: sub(p, (x, y, z)),
        True,
    )


def interior(start, wind, front, belt, roof, rear=None, width=0.76, style="sport"):
    """Build the cockpit below the lowest roof rail, leaving headroom."""
    luxury = style == "luxury"
    shell = style in ("sport", "track")
    upholstery = hide if luxury else cloth
    w = width * 0.508
    top = roof - 0.085
    for s in sides:
        x = w * s
        seat = front - 0.236
        cushion(x, belt - 0.295, seat, 0.246, 0.056, 0.247, upholstery, 0)
        if shell:
            # One-piece sport shells narrow at the neck and taper to the headrest.
            sections = [
                (belt - 0.29, 0.207, 0.059),
                (belt - 0.12, 0.227, 0.066),
                (belt + 0.015, 0.253, 0.068),
                (top - 0.185, 0.231, 0.07),
                (top - 0.135, 0.139, 0.069),
                (top - 0.06, 0.121, 0.059),
                (top - 0.013, 0.106, 0.048),
                (top, 0.068, 0.024),
            ]
            sections = sorted(sections)
            rows = [
                [
                    (x + a, y, front + b + (y - top) * 0.28)
                    for a, b in rounded(0, 0, 2 * u, 2 * v, 0.047, 4)
                ]
                for y, u, v in sections
            ]
            grid(rows, bolster, lambda p: sub(p, (x, p[1], front + (p[1] - top) * 0.28)), True)
            cap(rows[-1], Y, bolster)
            cushion(x, belt - 0.035, front - 0.165, 0.143, 0.199, 0.043, upholstery, 0.27)
            for d in sides:
                tube(
                    [
                        (x + d * u * 0.78, y, front + (y - top) * 0.28 - v)
                        for y, u, v in sections[1:-1]
                    ],
                    0.003,
                    stitch if style == "track" else trim,
                    4,
                )
        else:
            shoulder = top - 0.188
            low = belt - 0.265
            cushion(
                x,
                (low + shoulder) / 2,
                front - 0.076,
                0.222,
                (shoulder - low) / 2,
                0.073,
                upholstery,
                0.24,
            )
            for d in sides:
                rod(
                    (x + d * 0.069, shoulder - 0.055, front - 0.029),
                    (x + d * 0.069, top - 0.119, front),
                    0.007,
                    trim,
                )
            cushion(x, top - 0.083, front, 0.135, 0.083, 0.075, upholstery, 0.2)
            if luxury:
                cushion(x, top - 0.105, front - 0.051, 0.133, 0.068, 0.054, hide)
        for d in sides:
            cushion(x + d * 0.176, belt - 0.029, front - 0.16, 0.055, 0.169, 0.069, bolster, 0.255)
            cushion(x + d * 0.208, belt - 0.252, seat, 0.052, 0.054, 0.21, bolster, 0)
        if rear is not None:
            cushion(x, min(top - 0.184, belt + 0.162), rear, 0.121, 0.083, 0.073, upholstery)
            cushion(x, belt - 0.052, rear - 0.056, 0.258, 0.201, 0.081, upholstery, 0.25)
    if rear is not None:
        box((0, belt - 0.27, rear - 0.223), (width * 1.76, 0.126, 0.482), bolster, 0.048)
        box((0, belt - 0.065, rear - 0.04), (0.38, 0.343, 0.128), bolster, 0.054, 2)
    # Centre tunnel, armrest and transmission selector.
    length = max(0.26, front - start - 0.4)
    box((0, belt - 0.263, front - length / 2), (0.235, 0.202, length), bolster, 0.046)
    box((0, belt - 0.148, front - 0.216), (0.221, 0.065, 0.331), upholstery, 0.058)
    box((0, belt - 0.15, front - 0.525), (0.152, 0.028, 0.24), trim, 0.027)
    cushion(0, belt - 0.096, front - 0.508, 0.044, 0.058, 0.043, black)
    # The windshield edge, dash cap, binnacle and display.
    column = front - 0.518
    depth = max(0.251, column - start - 0.065)
    box((0, belt - 0.073, start + depth / 2), (2 * width, 0.19, depth), bolster, 0.064)
    dash = start + depth
    oval((-w, belt + 0.022, dash - 0.091), (0.224, 0.083, 0.159), cloth, 18, 8)
    box(
        (0, belt + 0.01 if shell else belt - 0.028, dash + 0.016),
        (0.292, 0.146, 0.039),
        black,
        0.024,
        2,
    )
    box(
        (0, belt + 0.01 if shell else belt - 0.028, dash + 0.037),
        (0.271, 0.124, 0.006),
        paint("273b52", 102, 44),
        0.014,
        2,
    )
    for s in sides:
        rod(
            (s * 0.19, belt - 0.045, dash + 0.006),
            (s * width * 0.91, belt - 0.045, dash + 0.006),
            0.008,
            trim,
        )

    def steering(a, r):
        v = r * sin(a)
        return (
            -w + r * cos(a),
            belt + 0.008 + max(v, -0.147) if shell else belt + 0.008 + v,
            column - 0.29 * v,
        )

    tube([steering(a, 0.173) for a in series(0, tau, 36)[:-1]], 0.018, bolster, 7, True)
    for a in (0, pi, 1.5 * pi):
        rod(steering(a, 0.03), steering(a, 0.169), 0.019, cloth)
    rod((-w, belt - 0.048, dash - 0.031), steering(0, 0), 0.044, bolster)
    oval(steering(0, 0), (0.07, 0.061, 0.041), bolster)
    rod((0, roof - 0.085, wind + 0.014), (0, roof - 0.142, wind + 0.094), 0.012, black)
    box((0, roof - 0.142, wind + 0.094), (0.242, 0.073, 0.043), black, 0.023, 2)
    box((0, roof - 0.142, wind + 0.117), (0.227, 0.056, 0.006), trim, 0.017, 2)


def tub(body, us, zs, start, end, foot, rim):
    """Cut through the steel below the glazing. Keep a real footwell for open doors."""
    zs = sorted(set(zs + [start, end]))
    edges = sorted(set(us + [-rim, rim]))
    for rows in ([z for z in zs if z <= start], [z for z in zs if z >= end]):
        surface(body.top, edges, rows, body.coat, Y)
    rows = [z for z in zs if start <= z <= end]
    inside = [u for u in edges if abs(u) <= rim]

    def floor(u, z):
        x, _, q = body.top(u, z)
        return x * 0.87, foot, q

    surface(floor, inside, rows, liner, Y)
    for s in sides:
        surface(body.top, [s * u for u in edges if u >= rim], rows, body.coat, Y)
        # Thin door card and inward return. The inner face rotates with the outer panel.
        grid(
            [[body.top(s * rim, z) for z in rows], [floor(s * rim, z) for z in rows]],
            liner,
            mul(X, -s),
        )
        tube([body.top(s * rim, z) for z in rows], 0.014, bolster, 5)
    for z, d in ((start, 1), (end, -1)):
        grid([[body.top(u, z) for u in inside], [floor(u, z) for u in inside]], liner, mul(Z, d))


def deck(body, start, end, rim=0.924):
    # Rear parcel shelf and the dark dash apron behind the windshield.
    us = series(-rim, rim, 28)
    surface(lambda u, z: body.top(u, z, 0.005), us, series(start, end, 21), liner, Y)

"""Verify the baked keys and three interpolated poses per interval against the packaged glass."""

import gzip
from math import degrees, acos
from struct import iter_unpack, unpack_from
import sys

from wipers import (
    ASSETS, FLEET, RIG, NODES, SLICES, STEPS, LEVER, Arm, Screen, generate, topology,
    dist, dot, blend, add, sub, mul, norm,
)


def keys(data):
    raw = gzip.decompress(data)
    assert unpack_from("<4sBBH", raw) == (b"WIP1", STEPS + 1, NODES * 2, 0)
    deltas = iter_unpack("<9h", raw[8:])
    last = [[0] * 9 for _ in range(2 * NODES)]
    frames = []
    for _ in range(STEPS + 1):
        nodes = []
        for values in last:
            for i, d in enumerate(next(deltas)):
                values[i] += d
            p = tuple(v / 10000 for v in values[:3])
            t = tuple(v / 32767 for v in values[3:6])
            n = tuple(v / 32767 for v in values[6:])
            assert abs(dot(t, n)) < .001
            nodes.append((p, n))
        frames.append(nodes)
    assert next(deltas, None) is None
    return frames


def segment_distance(p, a, b):
    d = sub(b, a)
    return dist(p, blend(a, b, max(0, min(1, dot(sub(p, a), d) / dot(d, d)))))


def check(name):
    data = (ASSETS / (name + ".wip")).read_bytes()
    # Deflate output may differ across zlib versions.
    assert len(data) < 24000 and gzip.decompress(data) == gzip.decompress(generate(name)), name
    screen = Screen(ASSETS / (name + ".pcar"))
    frames = keys(data)
    arms = [Arm(screen, config) for config in RIG[name]]
    low, high, length_error, connector_error, stroke = 1, -1, 0, 0, []
    separation = 1
    for step in range(4 * STEPS + 1):
        k = min(step // 4, STEPS - 1)
        f = step / 4 - k
        nodes = [(blend(p, q, f), blend(n, m, f))
                 for (p, n), (q, m) in zip(frames[k], frames[k + 1])]
        paths = []
        for i, config in enumerate(RIG[name]):
            a = arms[i]
            offset = i * NODES
            blade = nodes[offset + 1:offset + 2 + SLICES]
            lever = nodes[offset + 2 + SLICES:offset + NODES]
            assert len(lever) == len(LEVER)
            pivot = lever[0][0]
            assert dist(pivot, a.pin) < .0001
            p, n = blade[SLICES // 2]
            end = lever[-1][0]
            connector_error = max(connector_error, dist(add(p, mul(n, .027)), end))
            length_error = max(length_error, abs(dist(pivot, end) - a.radius))
            if step == 0:
                stroke.append(norm(sub(end, pivot)))
            elif step == 4 * STEPS:
                angle = degrees(acos(dot(stroke[i], norm(sub(end, pivot)))))
                assert 58 < angle < 107, (name, angle)
            length = 0
            lip = [add(q, mul(m, .00036)) for q, m in blade]
            for a0, b0 in zip(lip, lip[1:]):
                length += dist(a0, b0)
                for t in (0, .25, .5, .75, 1):
                    point = blend(a0, b0, t)
                    x, y, _ = screen.project(point)
                    touch, n = screen.sample(x, y)
                    gap = dot(sub(point, touch), n)
                    low = min(low, gap)
                    high = max(high, gap)
            assert abs(length - config[4] / 1000) < .0015, (name, length)
            paths.append(([p for p, _ in blade], [p for p, _ in lever]))
        # Test both wipers, including the space between neighbouring sections.
        for first, second in (paths, paths[::-1]):
            for points in first:
                for p in points:
                    for line in second:
                        for a0, b0 in zip(line, line[1:]):
                            if abs(p[0] - a0[0]) <= abs(a0[0] - b0[0]) + .04:
                                separation = min(separation, segment_distance(p, a0, b0))
    print(f"{name:8} lip {low*1000:+.2f}..{high*1000:.2f} mm, arm Δ {length_error*1000:.2f} mm,"
          f" clip Δ {connector_error*1000:.2f} mm, sampled spacing {separation*1000:.1f} mm", flush=True)
    assert length_error < .0006 and connector_error < .0002
    assert low > -.0004 and high < .0011, (name, low, high)
    assert separation > .025, (name, separation)


if __name__ == "__main__":
    shape = (ASSETS / "wipers.wit").read_bytes()
    assert len(shape) < 20000 and gzip.decompress(shape) == gzip.decompress(topology())
    for model in sys.argv[1:] or FLEET:
        check(model)

"""Linked corridor stress test. Same draws for each policy, independent of the fit.

The microscopic fleet fits queue physics. This separate macroscopic replay
tests whether changing a speed at one light affects later approaches. OSRM
route distance and stop-line offsets come from the app's Dart LaneCatalog.
Unmatched or missing signal intervals are counted, never filled in.
"""

from bisect import bisect_right
from collections import defaultdict
from datetime import datetime
import csv
import json
import math
from pathlib import Path
import random
import sys


def load(root):
    stops = defaultdict(list)
    with (root / "paths/predictions.csv").open() as f:
        for record in csv.DictReader(f):
            t = float(record["onset"])
            if (
                t < datetime.fromisoformat("2026-12-23T04:45:00+00:00").timestamp()
            ):  # hold out everything before 04:45 UTC
                continue
            stops[int(record["stream"])].append(
                (
                    t,
                    int(record["phase"]),
                    float(record["target"]),
                    float(record["received"]),
                    tuple(
                        float(record[k]) if record[k] else 0
                        for k in ("baseBegin", "baseEnd", "begin", "end")
                    ),
                )
            )
    out = {}
    for stream, series in stops.items():
        series.sort()
        out[stream] = ([r[0] for r in series], series)
    return out


def speed(band, now, v, distance, gps):
    # Constant-speed constraints from GreenWindow.band. The driver only
    # accepts a reduction, following the original limit even on green.
    earliest, latest = band[0] - now, band[1] - now
    kmh = v * 3.6
    if not (
        50 <= distance <= 250 and 15 <= kmh <= 50 and earliest <= 60 and latest >= 6
    ):
        return v
    upper = min(
        math.floor(kmh),
        (
            math.floor((distance - gps) * 3.6 / earliest)
            if earliest > 0
            else math.floor(kmh)
        ),
    )
    lower = max(15, math.ceil(kmh * 0.65), math.ceil((distance + gps) * 3.6 / latest))
    return upper / 3.6 if lower <= upper else v


def wait_at_line(series, at, reaction, queue):
    # Truth is read only after the simulated car has chosen its speed.
    starts, events = series
    index = bisect_right(starts, at) - 1
    if index < 0:
        return None
    t, phase, end, *_ = events[index]
    if phase == 1 and at < end:
        release = end + reaction + queue
    elif phase == 3 and at < end:
        if at >= t + queue:
            return 0
        release = t + queue + reaction
    elif (
        phase == 3
        and index + 1 < len(events)
        and events[index + 1][1] == 1
        and (1 <= starts[index + 1] - end <= 6 and end <= at < starts[index + 1])
    ):
        release = events[index + 1][2] + reaction + queue
    else:
        return None
    # Require a green that actually permits departure. A missed window
    # must wait for another cycle or be counted as unobserved.
    for event in events[index : index + 7]:
        if event[1] == 3 and event[0] <= release < event[2]:
            return release - at
        if event[1] == 1 and event[0] <= release < event[2]:
            release = event[2] + reaction
    return None


def travel(route, streams, start, driver, policy):
    now, last = start, 0
    known = stops = responds = 0
    for (offset, stream, _, _), encounter in zip(route["stops"], driver):
        v, reaction, noise, obey, queue, net = encounter
        length = max(0, offset - last)
        last = offset
        d = min(length, 190.0)
        now += (length - d) / v
        timeline = streams.get(stream)
        travel_time = d / v
        if timeline and policy:
            times, events = timeline
            i = bisect_right(times, now - net) - 1
            if i >= 0:
                onset, phase, _, received, bands = events[i]
                if received + net <= now and now - onset < (65 if phase == 3 else 100):
                    band = bands[:2] if policy == 1 else bands[2:]
                    goal = speed(band, now, v, d + noise, abs(noise) + 3)
                    chosen = v + obey * (goal - v)
                    if chosen < v - 0.01 and reaction * v < d:
                        # Reaction, comfortable deceleration, then cruise.
                        ramp = (v - chosen) / 1.5
                        braking = (v + chosen) * ramp / 2
                        if d > v * reaction + braking:
                            travel_time = (
                                reaction + ramp + (d - v * reaction - braking) / chosen
                            )
                            responds += 1
        now += travel_time
        delay = wait_at_line(timeline, now, reaction, queue) if timeline else None
        if delay is None:
            continue
        known += 1
        if delay > 0:
            stops += 1
            now += delay + min(4.0, v / (2 * 1.9))
    return (
        now - start + (route["distance"] - last) / driver[-1][0],
        known,
        stops,
        responds,
    )


def main(root):
    streams = load(root)
    routes = json.loads((root / "streets.json").read_text())
    rng = random.Random(2223)
    end = min(
        json.loads((root / "paths/capture.json").read_text())["start"],
        datetime.fromisoformat("2026-12-23T06:30:00+00:00").timestamp(),
    )
    out = {}
    for name, route in routes.items():
        summaries = [[0] * 4 for _ in range(3)]
        n = 2000
        for _ in range(n):
            start = rng.uniform(
                datetime.fromisoformat("2026-12-23T04:50:00+00:00").timestamp(),
                end - 2200,
            )
            obey = rng.uniform(0.25, 1)
            driver = [
                (
                    rng.uniform(6, 13.8),
                    rng.uniform(0.7, 2.4),
                    rng.gauss(0, 3),
                    obey,
                    min(18.0, rng.expovariate(0.26)),
                    rng.uniform(0.1, 1.3),
                )
                for _ in route["stops"]
            ]
            for policy, summary in enumerate(summaries):
                result = travel(route, streams, start, driver, policy)
                for k, v in enumerate(result):
                    summary[k] += v
        out[name] = dict(
            cars=n,
            km=route["distance"] / 1000,
            signals=len(route["stops"]),
            policies=dict(zip(["unassisted", "base", "seeded"], summaries)),
        )
    (root / "trips.json").write_text(json.dumps(out, indent=2))
    for k in ["unassisted", "base", "seeded"]:
        print(
            k,
            "seconds, observable, stopped, responded",
            [
                round(
                    sum(r["policies"][k][i] for r in out.values()) / (n * len(out)), 4
                )
                for i in range(4)
            ],
        )


if __name__ == "__main__":
    main(Path(sys.argv[1]))

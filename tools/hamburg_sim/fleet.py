#!/usr/bin/env python3
"""Replay Hamburg phase pairs with simulated queues. Requires Python 3.9+.

predictions.csv comes from the app's Dart replay. Forecast times are frozen
at receipt. Only the simulator and scorer see the actual switch timestamps.
The C++ kernel needs a C++17 compiler unless --binary is supplied.
"""

import argparse
from concurrent.futures import ThreadPoolExecutor
import csv
import datetime as dt
import hashlib
import json
import math
import os
import random
import shutil
import statistics
import subprocess
import tempfile
import zlib
from collections import defaultdict, deque
from pathlib import Path
from typing import NamedTuple
from zoneinfo import ZoneInfo

ROOT = Path(__file__).resolve().parents[2]
MISSING = -999


def fold(junction):
    n = zlib.crc32(junction.encode()) % 5
    return "test" if n == 0 else "validation" if n == 1 else "train"


def geometry(lane, lanes):
    """Stop, ingress tangent and usual turn from Hamburg MAP geometry.

    Limit the simulated approach by the nearest possible upstream movement
    on a compatible bearing. Remaining distance extends the ingress tangent.
    """
    x, y = lane[6:8]
    scale = math.cos(math.radians(y)) * 111195

    def offset(a, b):
        return (a - x) * scale, (b - y) * 111195

    def unit(a, b):
        r = math.hypot(a, b)
        return a / r, b / r

    dx, dy = offset(*lane[8:10])
    east, north = unit(-dx, -dy)
    ex, ey = unit(*offset(*lane[12:14]))
    turn = min(1.0, max(0.0, 1 - ex * east - ey * north))
    length = 240.0
    for row in lanes:
        if row[1] == lane[1] or abs(row[13] - y) > 0.003:
            continue
        sx, sy = offset(*row[6:8])
        ux, uy = offset(*row[12:14])
        upstream = -east * ux - north * uy
        lateral = abs(east * uy - north * ux)
        if 35 <= upstream < length and lateral < 8 and (ux - sx) * east + (uy - sy) * north > 10:
            length = upstream
    return east, north, round(length, 2), round(turn, 3)


def columns(row):
    # No model may use a forecast before it was issued. A delayed observation
    # arriving after the phase ended does not enter any driver history.
    onset, receipt, target = map(float, [row["onset"], row["received"], row["target"]])
    if not onset <= receipt < target or not math.isfinite(target):
        return None

    def relative(name):
        return float(row[name]) - onset if row[name] else MISSING

    return (
        onset,
        receipt,
        target,
        *(relative(k) for k in ("base", "baseBegin", "baseEnd", "corrected", "begin", "end")),
    )


def phases(path, limit):
    """Pair only phases with identical green target and green onset."""
    reds = defaultdict(dict)
    greens = defaultdict(dict)
    with path.open(newline="") as source:
        for record in csv.DictReader(source):
            if record["phase"] not in ("1", "3") or not record["target"]:
                continue
            values = columns(record)
            if values is None:
                continue
            stream = int(record["stream"])
            series = reds if record["phase"] == "1" else greens
            series[stream][values[0]] = values
    for stream in sorted(reds):
        valid = deque(maxlen=limit)
        fractions = deque([0.36], maxlen=4)
        for onset, received, target, *prediction in sorted(reds[stream].values()):
            next_phase = greens[stream].get(target)
            if next_phase is None:
                continue
            red = target - onset
            green = next_phase[2] - target
            if 5 <= red <= 120 and 5 <= green <= 300:
                valid.append(
                    (
                        round(onset * 1e6),
                        red,
                        green,
                        received - onset,
                        next_phase[1] - onset,
                        statistics.median(fractions),
                        prediction,
                    )
                )
                fractions.append(green / (red + green))
        if valid:
            yield stream, valid


class Prior(NamedTuple):
    intercept: float
    perMeter: float
    brake: float


class Case(NamedTuple):
    stream: int
    profile: int
    onset: int
    learned_d: float
    learned_r: float
    d: float
    stop_error: float
    moving_d: float
    v: float
    moving_error: float
    true_d: float
    true_r: float
    free_wait: float
    wait: float
    baseline_wait: float
    fits_d: float
    fits_v: float
    fits_margin: float
    uninterrupted: float


def fit(rows):
    # Fit the discharge line with robust, range-stratified Theil-Sen slopes.
    # A heavily sampled first car must not determine the queue tail slope.
    strata = defaultdict(list)
    brake = []
    for r in rows:
        if 2 <= r.d <= 80:
            strata[int(r.d // 7)].append((r.d, r.true_r))
        if r.free_wait != MISSING and r.v > 0:
            lost = r.free_wait + r.true_d / r.v + r.true_r - r.wait
            brake.append(lost / r.v)
    points = [
        (statistics.median(x for x, _ in vals), statistics.median(y for _, y in vals))
        for _, vals in sorted(strata.items())
        if len(vals) >= 20
    ]
    slopes = [(b[1] - a[1]) / (b[0] - a[0]) for a in points for b in points if b[0] - a[0] >= 12]
    if not slopes or len(brake) < 30:
        return None
    slope = statistics.median(slopes)
    intercept = statistics.median(y - slope * x for x, y in points)
    return Prior(
        round(min(4.0, max(0.0, intercept)), 2),
        round(min(0.4, max(0.0, slope)), 3),
        round(min(0.4, max(0.0, statistics.median(brake))), 3),
    )


def estimate(samples, shrink):
    if not samples:
        return 0.0, 0.0
    total = sum(w for _, w in samples)
    half = total / 2
    for value, w in sorted(samples):
        half -= w
        if half <= 0:
            return value, total / (total + shrink)
    raise ValueError("invalid weighted median")


def extra(history, p, meters, speed=0.0, shrink=3.0):
    """Match queue_delay.dart. Each prior eligible observation represents
    one earlier commuter visit in a similar time slot on another model day.
    """
    stopped = not speed
    if stopped and not 2 <= meters <= 80:
        return 0.0
    ranges, errors = [], []
    for day, distance, restart in history:
        weight = 0.5 ** ((history[-1][0] - day) / 30)
        if not stopped:
            ranges.append((distance, weight))
        if 0 <= restart <= 60:
            r = restart - (p.intercept + p.perMeter * distance)
            errors.append((min(4.0, max(-4.0, r)), weight))
    d, strength = estimate(ranges, shrink)
    if stopped:
        d = meters
    elif d <= 0 or d >= meters:
        return 0.0
    bias, confidence = estimate(errors, shrink)
    delay = min(16.0, max(0.0, p.intercept + p.perMeter * d + bias * confidence))
    if stopped:
        return delay
    return min(20.0, max(0.0, d / speed + delay - p.brake * speed)) * strength


class Scores:
    def __init__(self):
        self.before = []
        self.after = []

    def add(self, error, adjustment):
        self.before.append(error)
        self.after.append(error - adjustment)

    def report(self):
        def stats(data):
            x = sorted(abs(v) for v in data)
            return dict(
                mae=round(sum(x) / len(x), 4),
                p90=round(x[math.ceil(0.9 * len(x)) - 1], 4),
                meanError=round(sum(data) / len(data), 4),
            )

        return dict(n=len(self.before), baseline=stats(self.before), adjusted=stats(self.after))


def evaluate(cases, p, shrink=3.0, grouped=None, streams=None):
    scores = defaultdict(Scores)
    histories = defaultdict(lambda: deque(maxlen=18))
    berlin = ZoneInfo("Europe/Berlin")

    def slot(r):
        time = dt.datetime.fromtimestamp(r.onset / 1e6, tz=berlin)
        return (r.stream, r.profile, time.weekday() >= 5, time.hour // 2)

    visits = defaultdict(int)
    fits = dict(predicted=0, interrupted=0, downgraded=0, interruptedDowngraded=0)
    for r in cases:
        key = slot(r)
        hist = histories[key]
        day = visits[key]
        visits[key] += 1
        n = len(hist)
        # Within this stream/profile each earlier sampled phase represents one
        # counterfactual commuter visit, independent of interleaving streams.
        style = ("normal", "busy", "slowReaction", "noisyGps")[r.profile % 4]
        if 2 <= r.d <= 80:
            adj = extra(hist, p, r.d, shrink=shrink)
            scores["stopped"].add(r.stop_error, adj)
            scores["stopped-" + style].add(r.stop_error, adj)
            scores["stoppedPriorOnly"].add(r.stop_error, extra([], p, r.d))
            if grouped is not None:
                grouped["stopped"][streams[r.stream]].add(r.stop_error, adj)
            scores["stoppedReturning" if n else "stoppedFirst"].add(r.stop_error, adj)
        if r.moving_d >= 0:
            adj = extra(hist, p, r.moving_d, r.v, shrink)
            scores["moving"].add(r.moving_error, adj)
            if n:
                scores["movingReturning"].add(r.moving_error, adj)
                scores["movingReturning-" + style].add(r.moving_error, adj)
                if grouped is not None:
                    grouped["movingReturning"][streams[r.stream]].add(r.moving_error, adj)
                    if n == 1:
                        grouped["moving1"][streams[r.stream]].add(r.moving_error, adj)
                # Compare the displayed wait after the integer rounding in
                # ApproachMotion, in addition to the continuous model error.
                raw = math.floor(r.baseline_wait + 0.5)
                new = math.floor(r.baseline_wait + adj + 0.5)
                scores["movingRounded"].add(r.moving_error + r.baseline_wait - raw, new - raw)
                name = "moving1" if n == 1 else "moving2to4" if n <= 4 else "moving5plus"
                scores[name].add(r.moving_error, adj)
        if r.fits_d > 0 and n:
            adj = extra(hist, p, r.fits_d, r.fits_v, shrink)
            fits["predicted"] += 1
            fits["interrupted"] += int(not r.uninterrupted)
            if adj > 0 and adj >= r.fits_margin:
                fits["downgraded"] += 1
                fits["interruptedDowngraded"] += int(not r.uninterrupted)
        if 0.5 <= r.learned_d <= 250:
            hist.append((day, r.learned_d, r.learned_r))
    result = {k: v.report() for k, v in sorted(scores.items())}
    result["greenFit"] = fits
    return result


def intervals(grouped, seed):
    """Paired MAE improvement by resampling whole junctions, not profiles."""
    results = {}
    rng = random.Random(seed)
    for name in sorted(grouped):
        blocks = [
            (len(score.before), sum(map(abs, score.before)) - sum(map(abs, score.after)))
            for score in grouped[name].values()
        ]
        if len(blocks) < 10:
            continue
        means = []
        for _ in range(1000):
            count, gain = zip(*rng.choices(blocks, k=len(blocks)))
            means.append(sum(gain) / sum(count))
        means.sort()
        results[name] = dict(
            junctions=len(blocks), low=round(means[24], 4), high=round(means[974], 4)
        )
    return results


def run(args, work):
    path = args.input / "predictions.csv"
    inputs = work / "phases"
    output = work / "results"
    binary = args.binary
    if binary is None:
        binary = work / "fleet"
        subprocess.run(
            [
                "g++",
                "-O3",
                "-std=c++17",
                str(Path(__file__).with_suffix(".cpp")),
                "-o",
                str(binary),
            ],
            check=True,
        )
    lanes = json.loads(args.catalog.read_text())["lanes"]
    directory = {row[0]: row for row in lanes}
    streams = {}
    count = 0
    with inputs.open("w") as f:
        for stream, series in phases(path, args.cycles):
            lane = directory.get(stream)
            if lane is None:
                continue
            params = geometry(lane, lanes)
            streams[stream] = lane[1]
            for at, red, green, lag, receipt, fraction, forecast in series:
                print(stream, at, red, green, lag, receipt, *params, fraction, *forecast, file=f)
                count += 1
    if not count:
        raise ValueError("No valid Hamburg phase pairs with lane geometry")
    # Partition only independent physical episodes. Concatenation restores
    # their original order before any commuter history is built.
    rows = inputs.read_bytes().splitlines(keepends=True)
    size = math.ceil(len(rows) / args.workers)

    def simulate(i):
        result = work / f"shard-{i}"
        with result.open("wb") as dest:
            subprocess.run(
                [str(binary.resolve()), str(args.seed), str(args.replicas)],
                input=b"".join(rows[i : i + size]),
                stdout=dest,
                check=True,
            )
        return result

    with ThreadPoolExecutor(max_workers=args.workers) as pool, output.open("wb") as out:
        for path in pool.map(simulate, range(0, len(rows), size)):
            with path.open("rb") as shard:
                shutil.copyfileobj(shard, out)
            path.unlink()
    by_fold = defaultdict(list)
    totals = [0.0] * 16
    with output.open() as f:
        for line in f:
            values = line.split()
            stream, profile, onset = map(int, values[:3])
            for i, val in enumerate(values[3:19]):
                totals[i] += float(val)
            by_fold[fold(streams[stream])].append(
                Case(stream, profile, onset, *map(float, values[19:]))
            )
    if (
        len(by_fold["train"]) + len(by_fold["validation"]) + len(by_fold["test"])
        != count * args.replicas
    ):
        raise RuntimeError("Incomplete simulation results")
    if args.records:
        shutil.copyfile(output, args.records)
    # Sort visits per replica, with shared order only within that profile.
    for data in by_fold.values():
        data.sort(key=lambda c: (c.stream, c.profile, c.onset))
    policies = {}
    for i, mode in enumerate(("noAdvice", "baseline", "corrected")):
        cross, halt, reacted, seen, wait = totals[1 + i * 5 : 6 + i * 5]
        policies[mode] = dict(
            crossed=int(cross),
            stopped=int(halt),
            reacted=int(reacted),
            observedRestarts=int(seen),
            averageWaitAmongRestarts=round(wait / seen, 3) if seen else None,
        )
    model = fit(by_fold["train"])
    prior = Prior(*args.prior) if args.prior else model
    results = dict(
        seed=args.seed,
        replicas=args.replicas,
        cyclesPerStream=args.cycles,
        phaseInputSha256=hashlib.sha256(inputs.read_bytes()).hexdigest(),
        streams=len(streams),
        junctions=len(set(streams.values())),
        pairs=count,
        syntheticCars=int(totals[0]),
        policies=policies,
        simulatedSamples=sum(r.learned_d >= 0 for rows in by_fold.values() for r in rows),
        fitted=model._asdict() if model else None,
        scoredPrior=prior._asdict() if prior else None,
    )
    grouped = defaultdict(lambda: defaultdict(Scores))
    for name in ("train", "validation", "test"):
        rows = by_fold[name]
        results[name] = dict(
            junctions=len({streams[r.stream] for r in rows}),
            samples=len(rows),
            scores=(
                evaluate(rows, prior, grouped=grouped if name == "test" else None, streams=streams)
                if prior
                else {}
            ),
        )
    results["test"]["pairedGain95"] = intervals(grouped, args.seed)
    if prior and not args.prior:
        results["compareOnValidation"] = {
            str(weight): evaluate(by_fold["validation"], prior, weight).get("movingReturning")
            for weight in (1.0, 2.0, 3.0, 6.0, 12.0)
        }
    return results


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--input", type=Path, required=True)
    parser.add_argument("--output", type=Path, required=True)
    parser.add_argument("--binary", type=Path)
    parser.add_argument("--catalog", type=Path, default=ROOT / "assets/drive/hamburg.json")
    parser.add_argument("--cycles", type=int, default=24)
    parser.add_argument("--replicas", type=int, default=4)
    parser.add_argument("--workers", type=int, default=1, choices=range(1, 9))
    parser.add_argument("--seed", type=int, default=20261223)
    parser.add_argument("--prior", type=float, nargs=3, metavar=("INTERCEPT", "SLOPE", "BRAKE"))
    parser.add_argument("--records", type=Path, help="optional raw episode records")
    args = parser.parse_args()
    if min(args.cycles, args.replicas) < 1:
        parser.error("cycles and replicas must be positive")
    with tempfile.TemporaryDirectory() as work:
        result = run(args, Path(work))
    args.output.parent.mkdir(exist_ok=True, parents=True)
    tmp = args.output.with_name(args.output.name + ".tmp")
    tmp.write_text(json.dumps(result, indent=2, allow_nan=False) + "\n")
    os.replace(tmp, args.output)
    print(
        f"{result['syntheticCars']} simulated vehicles, {result['junctions']} junctions, "
        f"{result['pairs']} phase pairs. Saved {args.output}"
    )


if __name__ == "__main__":
    main()

"""One shared snapshot per Hamburg signal group, never one fetch per car."""

import argparse
from datetime import datetime, timezone
from pathlib import Path
import collections
import json
import random
import time
import urllib.request
from urllib.error import HTTPError

ROOT = Path(__file__).resolve().parents[2]
BASE = "https://tld.iot.hamburg.de/v1.1/Datastreams"


def select(seed, size):
    lanes = json.loads((ROOT / "assets/drive/hamburg.json").read_text())["lanes"]
    groups = collections.defaultdict(dict)
    demo = next((r[1], r[5]) for r in lanes if r[0] == 2421)
    for stream, junction, _, _, _, group, *_ in lanes:
        if (junction, group) == demo:
            continue
        groups[junction].setdefault(group, stream)
    order = random.Random(seed)
    buckets = [list(v.values()) for v in groups.values()]
    order.shuffle(buckets)
    for ids in buckets:
        order.shuffle(ids)
    selection = [
        ids[i] for i in range(max(map(len, buckets))) for ids in buckets if len(ids) > i
    ]
    # Repeat the demo approach to compare consecutive captures.
    return ([2421] + selection)[:size]


def capture(folder, count, limit, seed, routes=None):
    dest = folder / "raw"
    dest.mkdir(exist_ok=True, parents=True)
    if routes:
        paths = json.loads(routes.read_text())
        ids = sorted(
            {int(row[1]) for path in paths.values() for row in path["stops"] if row[1]}
        )
        if not ids or len(ids) > 250 or not all(0 < s < 10**8 for s in ids):
            raise ValueError("Invalid route selection")
    else:
        ids = select(seed, count)
    log = dict(
        start=time.time(),
        streams=ids,
        requested=limit,
        seed=seed,
        received={},
        failed=[],
    )
    todo = [s for s in ids if not (dest / f"{s}.json").exists()]
    errors = 0
    for i in range(0, len(todo), 5):
        page = todo[i : i + 5]
        url = (
            BASE
            + "?$filter=@iot.id%20in%20("
            + ",".join(map(str, page))
            + ")&$select=@iot.id&$expand=Observations($top="
            + str(limit)
            + ";$orderby=resultTime%20desc;$select=phenomenonTime,resultTime,result)"
        )
        try:
            request = urllib.request.Request(
                url, headers={"User-Agent": "PrioCar-HamburgStudy/1.0"}
            )
            with urllib.request.urlopen(request, timeout=30) as resp:
                batch = json.load(resp)["value"]
            for record in batch:
                rows, source = record["Observations"], record["@iot.id"]
                if source not in page or not rows:
                    continue
                stamp = datetime.fromisoformat(
                    rows[0]["resultTime"].replace("Z", "+00:00")
                )
                if abs((datetime.now(timezone.utc) - stamp).total_seconds()) > 900:
                    continue
                tmp = dest / f"{source}.part"
                tmp.write_text(json.dumps({"value": rows}, separators=(",", ":")))
                tmp.replace(dest / f"{source}.json")
                log["received"][source] = [len(rows), time.time(), stamp.isoformat()]
            errors = 0
        except (OSError, ValueError, KeyError) as ex:
            print(page, str(ex), flush=True)
            errors += 1
            if (isinstance(ex, HTTPError) and ex.code in (403, 429)) or errors >= 3:
                break
            time.sleep(4 * errors)
        if i % 50 == 0:
            print(i, "received", len(log["received"]), flush=True)
        time.sleep(0.35)
    log["failed"] = [s for s in ids if not (dest / f"{s}.json").exists()]
    log["end"] = time.time()
    (folder / "capture.json").write_text(json.dumps(log))
    print("Usable streams", len(ids) - len(log["failed"]), "of", len(ids))
    if len(log["failed"]) > len(ids) * 0.45:
        raise SystemExit("Insufficient signal coverage")


if __name__ == "__main__":
    p = argparse.ArgumentParser(description=__doc__)
    p.add_argument("folder", type=Path)
    p.add_argument("--seed", type=int, default=20261223)
    p.add_argument(
        "--streams", type=int, default=250, choices=range(1, 901), metavar="1..900"
    )
    p.add_argument(
        "--limit", type=int, default=320, choices=range(24, 1801), metavar="24..1800"
    )
    p.add_argument("--routes", type=Path)
    args = p.parse_args()
    capture(args.folder, args.streams, args.limit, args.seed, args.routes)

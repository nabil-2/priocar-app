"""Combine complete winter campaign captures into one local SQLite database."""
import argparse
from contextlib import closing
import csv
from datetime import datetime
import gzip
import json
import os
from pathlib import Path
import shutil
import sqlite3
import tempfile
import zlib

if __package__:
    from . import winter
else:
    import winter


# Keep the raw measured phase separate from the synthetic queue replicas.
# One row per paired policy run, same vehicle population under each policy.
METRICS = [f"{policy}_{metric}" for policy in ("none", "base", "corrected")
           for metric in ("crossed", "stopped", "reacted", "restarted", "wait")]
CASE = ("learned_d learned_r d stop_error moving_d v moving_error true_d "
        "true_r free_wait wait baseline_wait fits_d fits_v fits_margin uninterrupted").split()


def schema(db, campaign, jobs):
    db.executescript(f"""
        PRAGMA cache_size=-98304;
        CREATE TABLE lanes(stream INTEGER PRIMARY KEY, junction TEXT, fold TEXT);
        CREATE TABLE hours(utc INTEGER PRIMARY KEY, day, hour, weekday_iso,
                           school_break, public_holiday, eve, category);
        CREATE TABLE observations(stream, onset_us, slot, phase, received, target,
            base, corrected, PRIMARY KEY(stream,onset_us)) WITHOUT ROWID;
        CREATE TABLE samples(stream, onset_us, replica, source, cars,
            {','.join(METRICS + CASE)}, PRIMARY KEY(stream,onset_us,replica)) WITHOUT ROWID;
        CREATE VIEW timing AS SELECT o.*, lanes.junction, lanes.fold, h.*,
            o.onset_us >= {jobs[0]["epoch"] * 1000000} AS prospective,
            (target-base) * (2-phase) AS error_before,
            (target-corrected) * (2-phase) AS error_after
            FROM observations o JOIN lanes USING(stream)
            JOIN hours h ON h.utc = o.onset_us / 3600000000 WHERE phase IN (1,3);
        CREATE VIEW scores AS SELECT fold,category,phase,count(*) AS observed,
            count(error_after) AS paired, sum(base<>corrected) AS adjusted,
            avg(abs(error_before)) AS mae_before, avg(abs(error_after)) AS mae_after,
            sum(error_before>0) AS optimistic_before, sum(error_after>0) AS optimistic_after
            FROM timing WHERE prospective GROUP BY fold,category,phase;
        CREATE VIEW episodes AS SELECT s.*,t.junction,t.fold,t.day,t.hour,t.weekday_iso,
            t.school_break,t.public_holiday,t.eve,t.category,t.prospective
            FROM samples s JOIN timing t USING(stream,onset_us) WHERE phase=1;
    """)
    lanes = json.loads((campaign / "assets/drive/hamburg.json").read_text())["lanes"]
    for stream, junction, *_ in lanes:
        fold = ("test", "validation", "train", "train", "train")[zlib.crc32(junction.encode()) % 5]
        db.execute("INSERT INTO lanes VALUES(?,?,?)", (stream, junction, fold))
    # Keep historical observations for replay but exclude them from evaluation.
    for hour in range(jobs[0]["epoch"] // 3600 - 8 * 24, jobs[-1]["epoch"] // 3600 + 2):
        t = datetime.fromtimestamp(hour * 3600, winter.BERLIN)
        tags = winter.label(t)
        db.execute("INSERT INTO hours VALUES(?,?,?,?,?,?,?,?)",
                   (hour, t.date().isoformat(), t.hour, tags["weekday_iso"], tags["school_break"],
                    tags["public_holiday"], tags["eve"], tags["category"]))


def transitions(file, slot):
    for row in csv.DictReader(file):
        onset, received, target = map(float, (row["onset"], row["received"], row["target"]))
        if onset <= received < target and row["phase"] in ("1", "3"):
            base = corrected = None
            if row["base"] and row["corrected"]:
                base, corrected = float(row["base"]), float(row["corrected"])
            yield (int(row["stream"]), round(onset * 1e6), slot, int(row["phase"]),
                   received, target, base, corrected)


def simulations(file, slot):
    for line in file:
        fields = line.split()
        stream, replica, onset, cars = map(int, fields[:4])
        yield (stream, onset, replica, slot, cars,
               *(None if x == "-999" else float(x) for x in fields[4:]))


def combine(db, root):
    jobs = list(winter.plan())
    campaign = root / "campaign"
    manifest = (campaign / "SHA256SUMS").read_bytes()
    schema(db, campaign, jobs)
    completed = 0
    for job in jobs:
        slot = job["slot"]
        record = root / "jobs" / (slot + ".json")
        if not record.is_file() or json.loads(record.read_text())["status"] != "complete":
            continue
        folder = root / "results" / slot
        if not (folder / "completed").is_file() or (folder / "campaign.sha256").read_bytes() != manifest:
            raise ValueError(f"{slot} incomplete or from a different model")
        # Earliest capture wins. Reject contradictory truths permanently, never
        # choose between overlapping forecasts according to their accuracy.
        with (folder / "predictions.csv").open(newline="") as file:
            db.executemany("""INSERT INTO observations VALUES(?,?,?,?,?,?,?,?)
                ON CONFLICT(stream,onset_us) DO UPDATE SET phase=0
                WHERE phase<>excluded.phase OR target<>excluded.target""",
                           transitions(file, slot))
        with gzip.open(folder / "episodes.txt.gz", "rt") as file:
            params = ",".join("?" for _ in range(5 + len(METRICS) + len(CASE)))
            db.executemany(f"INSERT INTO samples VALUES({params}) ON CONFLICT DO NOTHING",
                           simulations(file, slot))
        completed += 1
        db.commit()
    if not completed:
        raise ValueError("No complete campaign slots")
    return completed


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("study", type=Path)
    args = parser.parse_args()
    os.umask(0o077)
    final = args.study / "winter.sqlite"
    # Keep millions of random writes on node-local scratch. Publish once.
    with tempfile.TemporaryDirectory() as work:
        path = Path(work) / final.name
        with closing(sqlite3.connect(path)) as db:
            print("Complete slots", combine(db, args.study))
            db.row_factory = sqlite3.Row
            for row in db.execute("SELECT * FROM scores"):
                print(json.dumps(dict(row)))
            print("Simulated cars by prospective flag",
                  dict(db.execute("SELECT prospective,sum(cars) FROM episodes GROUP BY prospective")))
        with tempfile.TemporaryDirectory(dir=args.study) as dest:
            staged = Path(dest) / final.name
            shutil.copyfile(path, staged)
            staged.replace(final)


if __name__ == "__main__":
    main()

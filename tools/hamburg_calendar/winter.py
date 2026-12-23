#!/usr/bin/env python3
"""Schedule a finite Hamburg sample using Slurm. Python 3.9+, Linux."""
import argparse
import collections
from datetime import datetime, timedelta
import fcntl
import json
import os
from pathlib import Path
import pwd
import shlex
import subprocess
import sys
import time
from zoneinfo import ZoneInfo


BERLIN = ZoneInfo("Europe/Berlin")
# First and last school holidays, public holidays and eves are separate.
# https://www.hamburg.de/leben-in-hamburg/ferien-feiertage-termine-378818
HOLIDAYS = {
    "2026-12-25": "1. Weihnachtstag",
    "2026-12-26": "2. Weihnachtstag",
    "2027-01-01": "Neujahr",
}
EVES = {"2026-12-24": "Heiligabend", "2026-12-31": "Silvester"}
# Local civil times. Rotate sampling between early and late commute, daytime
# and overnight, with two ordinary working weeks after the school holidays.
TIMES = """
2026-12-23 12:15 17:15 21:30
2026-12-24 08:15 11:30 17:15 22:30
2026-12-25 02:35 09:45 14:15 19:30
2026-12-26 04:25 10:15 16:00 20:45
2026-12-27 07:25 12:00 16:40 21:30
2026-12-28 06:35 11:40 15:55 20:35
2026-12-29 01:45 08:35 13:30 18:10
2026-12-30 05:40 09:20 13:15 17:20
2026-12-31 09:00 13:15 18:30 23:00
2027-01-01 00:55 03:45 12:45 18:15
2027-01-02 08:25 11:45 16:45 22:30
2027-01-03 02:25 09:30 14:45 19:25
2027-01-04 06:45 10:40 16:15 20:35
2027-01-05 07:30 12:45 17:25 21:15
2027-01-06 05:35 08:40 13:30 18:15
2027-01-07 02:15 07:10 12:25 16:50
2027-01-08 08:05 13:40 15:55 22:15
2027-01-09 07:35 11:25 15:40 21:30
2027-01-10 03:15 10:30 14:30 18:45
2027-01-11 01:45 08:20 12:10 17:45
2027-01-12 06:30 10:30 15:50 20:30
2027-01-13 07:30 12:20 16:45 21:25
2027-01-14 08:35 13:15 18:05 23:10
2027-01-15 05:50 07:15 12:30 16:50
2027-01-16 04:45 10:30 13:40 18:30
2027-01-17 08:40 12:30 16:35 20:30
"""


def label(start):
    day = start.date().isoformat()
    school_break = "2026-12-21" <= day <= "2027-01-01"
    if day in HOLIDAYS:
        category = "holiday"
    elif day in EVES:
        category = "eve"
    elif start.isoweekday() >= 6:
        category = "weekend"
    elif school_break:
        category = "school_break"
    else:
        category = "weekday"
    return dict(weekday_iso=start.isoweekday(), school_break=school_break,
                public_holiday=HOLIDAYS.get(day), eve=EVES.get(day), category=category)


def plan():
    for line in TIMES.strip().splitlines():
        day, *starts = line.split()
        for local in starts:
            start = datetime.fromisoformat(day + "T" + local).replace(tzinfo=BERLIN)
            yield {
                "slot": start.strftime("%Y%m%d-%H%M"),
                "scheduled": start.isoformat(),
                "epoch": int(start.timestamp()),
                "deadline": (start + timedelta(hours=1)).isoformat(),
                **label(start),
            }


def save(path, record):
    temp = path.with_suffix(".tmp")
    temp.write_text(json.dumps(record, indent=2, ensure_ascii=False) + "\n")
    temp.replace(path)


def now():
    return datetime.now(BERLIN)


def worker(root, slot):
    path = root / "jobs" / (slot + ".json")
    job = json.loads(path.read_text())
    if job["id"] != os.environ["SLURM_JOB_ID"] or job["slot"] != slot:
        raise ValueError("job ID or slot mismatch")
    if job["status"] == "complete":
        return 0
    start = now()
    slip = start.timestamp() - job["epoch"]
    job.update(started=start.isoformat(), delay_s=round(slip, 2))
    if not 0 <= slip <= 1800:
        # Never gather fresh measurements under a missed time slot.
        save(path, dict(job, status="missed"))
        return 1
    output = root / "results" / slot
    if output.exists():
        # A requeued worker must not mix partial files with its own results.
        output.rename(root / "interrupted" / f"{slot}-{time.time_ns()}")
    output.mkdir()
    job.update(status="running", restarts=int(os.getenv("SLURM_RESTART_COUNT", 0)))
    save(path, job)
    print(json.dumps(job), flush=True)
    env = dict(os.environ, HOME=pwd.getpwuid(os.getuid()).pw_dir,
               PATH="/usr/local/bin:/usr/bin:/bin", TZ="Europe/Berlin",
               OMP_NUM_THREADS="2", OPENBLAS_NUM_THREADS="2", MKL_NUM_THREADS="2")
    result = subprocess.run(
        ["/bin/bash", root / "campaign" / "run.sh", output,
         str(job["epoch"]), job["category"]], env=env,
    )
    job.update(ended=now().isoformat(), code=result.returncode,
               status="complete" if result.returncode == 0 else "failed")
    save(path, job)
    return result.returncode


def submit(root, jobs, partition):
    runner = root / "campaign" / "run.sh"
    if not runner.is_file():
        raise FileNotFoundError(runner)
    for folder in ("logs", "jobs", "results", "interrupted"):
        (root / folder).mkdir(exist_ok=True)
    with (root / "jobs" / "submit.lock").open("a") as lock:
        fcntl.flock(lock, fcntl.LOCK_EX | fcntl.LOCK_NB)
        # Keep the worker independent of future checkouts of the repository.
        frozen = root / "jobs" / "worker.py"
        source = Path(__file__).read_bytes()
        if not frozen.exists():
            frozen.write_bytes(source)
        elif frozen.read_bytes() != source:
            raise RuntimeError("The study already has a different worker")
        for job in jobs:
            slot = job["slot"]
            record = root / "jobs" / (slot + ".json")
            # Give Slurm and the shared filesystem time to publish the record.
            if record.exists() or job["epoch"] <= time.time() + 60:
                continue
            command = shlex.join(["/usr/bin/python3", "-I", str(frozen),
                                  str(root), "worker", slot])
            args = [
                "sbatch", "--parsable", "--export=NIL", "--mail-type=NONE",
                "--nodes=1", "--ntasks=1", "--cpus-per-task=2", "--mem=4G",
                "--time=00:30:00", "--partition=" + partition,
                "--job-name=prio-" + slot, "--open-mode=append",
                "--output=" + str(root / "logs" / (slot + "-%j.log")),
                "--begin=" + job["scheduled"][:19],
                "--deadline=" + job["deadline"][:19],
                "--chdir=" + str(Path.cwd()), "--wrap=umask 077; exec " + command,
            ]
            raw = subprocess.check_output(args, text=True, env=dict(os.environ, TZ="Europe/Berlin"))
            job_id = str(int(raw.strip().split(";")[0]))
            save(record, dict(job, status="queued", id=job_id, partition=partition))
            print(slot, job_id, flush=True)
            time.sleep(0.35)  # Space scheduler requests.


def summary(root, jobs):
    counts = collections.Counter()
    for scheduled in jobs:
        path = root / "jobs" / (scheduled["slot"] + ".json")
        if not path.exists():
            counts["absent"] += 1
            continue
        job = json.loads(path.read_text())
        state = job["status"]
        if state in ("queued", "running") and now() > datetime.fromisoformat(job["deadline"]):
            state = "overdue"
        counts[state] += 1
        if state in ("overdue", "failed", "missed"):
            print(job["slot"], job["id"], state)
    print(dict(counts))


def main():
    os.umask(0o077)
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("study", type=Path)
    parser.add_argument("action", choices=["plan", "submit", "status", "worker"])
    parser.add_argument("slot", nargs="?")
    parser.add_argument("--partition", default="allcpu")
    args = parser.parse_args()
    root = args.study.resolve()
    if args.action == "worker":
        return worker(root, args.slot)
    jobs = list(plan())
    if args.action == "plan":
        print(json.dumps(jobs, indent=2, ensure_ascii=False))
    elif args.action == "submit":
        submit(root, jobs, args.partition)
    else:
        summary(root, jobs)


if __name__ == "__main__":
    sys.exit(main())

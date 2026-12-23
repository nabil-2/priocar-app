"""Small retrospective panel of six weekday morning windows for sparse learning."""

import json
from pathlib import Path
import sys
import time
from urllib.parse import urlencode
from urllib.request import urlopen
from capture import BASE, select

# The same twenty-five minute interval on each weekday, Hamburg standard time.
DAYS = [16, 17, 18, 21, 22, 23]
expression = " or ".join(
    f"(resultTime ge 2026-12-{day}T05:30:00Z and resultTime lt 2026-12-{day}T05:55:00Z)"
    for day in DAYS
)
query = urlencode(
    {
        "$filter": expression,
        "$select": "phenomenonTime,resultTime,result",
        "$top": 1400,
        "$orderby": "resultTime desc",
    }
)


def panel(folder):
    folder.mkdir(exist_ok=True, parents=True)
    for i, stream in enumerate(select(20261223, 240)):
        dest = folder / f"{stream}.json"
        if dest.exists():
            continue
        with urlopen(f"{BASE}({stream})/Observations?{query}", timeout=24) as response:
            rows = json.load(response)["value"]
        dest.write_text(json.dumps({"value": rows}, separators=(",", ":")))
        if i % 20 == 0:
            print(i, stream, len(rows), flush=True)
        time.sleep(1.0)


if __name__ == "__main__":
    panel(Path(sys.argv[1]) / "raw")

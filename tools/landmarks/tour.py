"""Frame the architectural mass instead of the street address or an entrance."""

import json
import math
import numpy as np

from pathlib import Path


def catalog(models, dest):
    rows = []
    stops = json.loads(Path(__file__).with_name("stops.json").read_text())
    for stop in stops:
        key = stop["key"]
        if key not in models:
            continue
        m = models[key]
        pos = m.arrays()[0].reshape(-1, 3)
        lo = pos.min(0)
        hi = pos.max(0)
        cx, cy, _ = (lo + hi) * 0.5
        width = np.hypot(pos[:, 0] - cx, pos[:, 1] - cy).max() * 2
        rows.append(
            dict(
                name=stop.get("title", key),
                district=stop["district"],
                quarter=stop["quarter"],
                lat=round(m.lat + cy / 111319.49, 7),
                lon=round(m.lon + cx / (111319.49 * math.cos(math.radians(m.lat))), 7),
                width=round(float(width), 1),
                height=round(float(hi[2]), 1),
                bearing=float(stop["bearing"]),
            )
        )
    assert len(models) == len(rows) == len(set(r["name"] for r in rows))
    dest.write_text(
        "[\n  " + ",\n  ".join(json.dumps(a, ensure_ascii=False) for a in rows) + "\n]\n"
    )

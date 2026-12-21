#!/usr/bin/env python3
"""Regenerate assets/drive/hamburg.json with Python 3.9+ (standard library).

Sources: Freie und Hansestadt Hamburg, zuständige Behörde – Landesbetrieb
Straßen, Brücken und Gewässer (LSBG), Traffic Lights Data Hamburg and
Lichtsignalanlagen Hamburg. Datenlizenz Deutschland – Namensnennung – Version 2.0
(https://www.govdata.de/dl-de/by-2-0). Links are also embedded in the asset.

This combines the two datasets, selects recent motor-vehicle connections,
samples lane geometry and rounds it to 7 decimal places. It downloads only
stream metadata and geometry, never observation histories. The result is a
lookup table, not a forecast or a statement that a signal is online.
"""

import datetime as dt
import json
import math
from pathlib import Path
import tempfile
import time
from urllib.parse import urlencode
from urllib.request import urlopen
import xml.etree.ElementTree as ET


OUTPUT = Path(__file__).resolve().parents[1] / "assets/drive/hamburg.json"
STREAMS = "https://tld.iot.hamburg.de/v1.1/Datastreams"
JUNCTIONS = (
    "https://geodienste.hamburg.de/HH_WFS_Lichtsignalanlagen?"
    "SERVICE=WFS&VERSION=2.0.0&REQUEST=GetFeature&"
    "typename=de.hh.up:lsa_knotengrunddaten&count=1000000"
)
QUERY = {
    "$filter": "properties/layerName eq 'primary_signal' and startswith(Thing/properties/laneType,'KFZ')",
    "$top": 2000,
    "$count": "true",
    "$select": "@iot.id,properties/signalGroupID,resultTime,observedArea",
    "$expand": (
        "Thing($select=name,properties/laneType,properties/connectionID,"
        "properties/ingressLaneID,properties/egressLaneID,properties/trafficLightsID;"
        "$expand=Locations($select=location))"
    ),
}
COLUMNS = [
    "streamId", "junctionId", "connectionId", "ingressLaneId", "egressLaneId", "signalGroupId",
    "stopLon", "stopLat", "approachLon", "approachLat", "departureLon", "departureLat",
    "exitLon", "exitLat",
]


def streams():
    """Fetch one public page at a time and fail closed on partial downloads."""
    url = STREAMS + "?" + urlencode(QUERY)
    rows = []
    expected = None
    while url:
        if not url.startswith(STREAMS + "?"):
            raise ValueError("Unexpected pagination endpoint")
        with urlopen(url, timeout=45) as response:
            page = json.load(response)
        if expected is None:
            expected = page["@iot.count"]
        rows.extend(page["value"])
        url = page.get("@iot.nextLink")
        if url:
            if not page["value"] or len(rows) >= expected:
                raise ValueError("Invalid catalogue pagination")
            time.sleep(0.25)
    if not rows or len(rows) != expected or len({r["@iot.id"] for r in rows}) != expected:
        raise ValueError("Incomplete or duplicate stream metadata")
    return rows


def labels(source):
    names = {}
    for entry in ET.parse(source).iterfind(".//{*}lsa_knotengrunddaten"):
        key = entry.findtext("{*}knoten", "").strip()
        name = " ".join(entry.findtext("{*}LSA_Name", "").split())
        if key and name:
            names[key] = name
    if not names:
        raise ValueError("No Hamburg junction names found")
    return names


def metres(a, b):
    """Equirectangular approximation for short lane segments in lon/lat."""
    scale = math.cos(math.radians((a[1] + b[1]) / 2))
    return math.hypot((a[0] - b[0]) * scale, a[1] - b[1]) * 111195


def sample(points, offset=15.0):
    """Interpolate along a lane, taking its endpoint if it is shorter."""
    for a, b in zip(points, points[1:]):
        length = metres(a, b)
        if length >= offset:
            return [x + (y - x) * offset / length for x, y in zip(a, b)]
        offset -= length
    return points[-1]


def lane(row, now):
    # A primary stream row can exist for weeks without a single observation.
    # This day-long window screens inactive streams only when building the asset.
    # On a ride, freshness must be checked for each actual observation.
    times = row.get("resultTime")
    if not times:
        return None
    last = dt.datetime.fromisoformat(times.split("/")[-1].replace("Z", "+00:00"))
    if not dt.timedelta(0) <= now - last < dt.timedelta(days=1):
        return None
    thing = row["Thing"]
    props = thing["properties"]
    group = row["properties"].get("signalGroupID")
    if "KFZ" not in props["laneType"].split("/") or not group:
        return None
    geometry = thing["Locations"][0]["location"]["geometry"]
    if geometry["type"] != "MultiLineString" or len(geometry["coordinates"]) != 3:
        raise ValueError(f"Unexpected lane geometry at {thing['name']}")
    ingress, crossing, egress = geometry["coordinates"]
    if min(map(len, (ingress, crossing, egress))) < 2:
        return None
    # In Hamburg's MAP data ingress is ordered outwards from the stop line.
    # The crossing overlaps the last incoming and first outgoing segments.
    # Discard the upstream vertex and avoid doubling back onto the egress.
    stop = ingress[0]
    observed = row.get("observedArea") or {}
    if observed.get("type") != "Point" or metres(stop, observed["coordinates"]) > 2:
        return None
    approach = sample(ingress)
    departure = sample([stop, *crossing[1:], *egress[2:]])
    end = egress[-1]
    if min(metres(stop, point) for point in (approach, departure, end)) < 3:
        return None  # too little displacement for a meaningful bearing
    return [
        row["@iot.id"], str(props["trafficLightsID"]), str(props["connectionID"]),
        str(props["ingressLaneID"]), str(props["egressLaneID"]), str(group),
        *(round(v, 7) for point in (stop, approach, departure, end) for v in point),
    ]


# Labels describe the adjoining area at these border junctions, not an
# administrative assignment of every stop line to the same municipality.
BORDER_AREAS = {"2256": "Norderstedt", "1738": "Norderstedt", "783": "Schenefeld"}


def catalog(rows, names, now):
    lanes = sorted(v for r in rows if (v := lane(r, now)) is not None)
    if not lanes or len({v[0] for v in lanes}) != len(lanes):
        raise ValueError("No recent or unique signal connections")
    junctions = sorted({v[1] for v in lanes})
    return {
        "version": 1,
        "asOf": now.strftime("%Y-%m-%dT%H:%M:%SZ"),
        "attribution": "Freie und Hansestadt Hamburg, zuständige Behörde – Landesbetrieb Straßen, Brücken und Gewässer",
        "sources": {
            "Traffic Lights Data Hamburg": "https://suche.transparenz.hamburg.de/dataset/traffic-lights-data-hamburg6",
            "Lichtsignalanlagen Hamburg": "https://suche.transparenz.hamburg.de/dataset/lichtsignalanlagen-hamburg46",
        },
        "license": "Datenlizenz Deutschland – Namensnennung – Version 2.0",
        "licenseUrl": "https://www.govdata.de/dl-de/by-2-0",
        "changes": "Kfz-Fahrbeziehungen nach Aktualität gefiltert, Geometrien vereinfacht und mit Knotennamen verknüpft.",
        "columns": COLUMNS,
        "area": "Hamburg",
        "borderAreas": {k: v for k, v in BORDER_AREAS.items() if k in junctions},
        "names": {k: names[k] for k in junctions if k in names},
        "lanes": lanes,
    }


def save(data):
    OUTPUT.parent.mkdir(parents=True, exist_ok=True)
    with tempfile.NamedTemporaryFile(mode="w", encoding="utf-8", dir=OUTPUT.parent, delete=False) as f:
        json.dump(data, f, separators=(",", ":"), ensure_ascii=False, allow_nan=False)
        f.write("\n")
    Path(f.name).replace(OUTPUT)
    print(f"{len(data['lanes'])} connections, {len(data['names'])} named junctions, {OUTPUT.stat().st_size} bytes")


if __name__ == "__main__":
    records = streams()
    with urlopen(JUNCTIONS, timeout=45) as response:
        names = labels(response)
    save(catalog(records, names, dt.datetime.now(dt.timezone.utc)))

"""Frame the architectural mass instead of the street address or an entrance."""

import json
import math
import numpy as np

START = {
    "elphi": ("Elbphilharmonie", 34),
    "rathaus": ("Hamburger Rathaus", 207),
    "michel": ("Michel · St. Michaelis", 63),
    "chilehaus": ("Chilehaus", 303),
    "fernsehturm": ("Heinrich-Hertz-Turm", 14),
    "hauptbahnhof": ("Hamburg Hauptbahnhof", 42),
    "planetarium": ("Planetarium Hamburg", 40),
    "dockland": ("Dockland", 21),
    "wasserschloss": ("Wasserschloss", 246),
    "nikolai": ("Mahnmal St. Nikolai", 118),
    "tanzende": ("Tanzende Türme", 75),
    "Volksparkstadion": ("Volksparkstadion", 40),
    "Millerntor-Stadion": ("Millerntor-Stadion", 75),
    "Marco Polo Tower": ("Marco Polo Tower", 208),
    "elbtunnel": ("Alter Elbtunnel · St. Pauli", 70),
    "mariendom": ("St. Marien-Dom", 25),
    "katharinen": ("St. Katharinen", 11),
    "petri": ("St. Petri", 60),
    "jacobi": ("St. Jacobi", 316),
    "St. Pauli-Landungsbrücken": ("St. Pauli-Landungsbrücken", 344),
    "Fischauktionshalle": ("Fischauktionshalle", 347),
    "Speicherstadtrathaus": ("Speicherstadtrathaus", 111),
}


# The tour uses the map's physical depth. Start on an open side of the
# block, preserving the alphabetical order of the remaining landmarks.
BEARINGS = {
    "Afrikahaus": 324,
    "Alte Post": 324,
    "Budge-Palais": 204,
    "Europa Passage": 144,
    "Finanzbehörde": 204,
    "Handelshof": 264,
    "Haus der Patriotischen Gesellschaft": 264,
    "Helmut-Schmidt-Haus": 144,
    "Laeiszhof": 204,
    "SPIEGEL-Verlag": 144,
    "Thalia Theater": 144,
}


def catalog(models, dest):
    rows = []
    for key in [n for n in START if n in models] + sorted(set(models) - START.keys()):
        m = models[key]
        pos = m.arrays()[0].reshape(-1, 3)
        lo = pos.min(0)
        hi = pos.max(0)
        cx, cy, _ = (lo + hi) * 0.5
        width = np.hypot(pos[:, 0] - cx, pos[:, 1] - cy).max() * 2
        name, bearing = START.get(key, (key, BEARINGS.get(key, 24)))
        rows.append(
            dict(
                name=name,
                lat=round(m.lat + cy / 111319.49, 7),
                lon=round(m.lon + cx / (111319.49 * math.cos(math.radians(m.lat))), 7),
                width=round(float(width), 1),
                height=round(float(hi[2]), 1),
                bearing=float(bearing),
            )
        )
    assert len(rows) == len(set(r["name"] for r in rows))
    dest.write_text(
        "[\n  " + ",\n  ".join(json.dumps(a, ensure_ascii=False) for a in rows) + "\n]\n"
    )

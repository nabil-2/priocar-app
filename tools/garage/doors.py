"""Split coachwork at the door shuts before centring the mesh.

Side doors use the Y axis. The hatch rotates about X. A negative hatch span
identifies a side-hinged spare-wheel carrier on the two utility bodies.
"""

from mesh import *

# Front / centre / rear jamb Z, sill, belt, inner roof, hinge X, upper
# A-pillar Z, bottom of rear arch cut, rear hinge (width, height, Z).
plans = {
    "golf6r": (1.299, 2.573, 0, 0.248, 0.924, 1.395, 0.843, 2.092, 0, (0.677, 1.397, 3.575)),
    "gt3rs": (1.573, 2.79, 0, 0.25, 0.847, 1.194, 0.855, 2.253, 0, None),
    "spider": (1.562, 2.769, 0, 0.259, 0.772, 0.828, 0.868, 1.896, 0, None),
    "bodo": (1.533, 3.102, 0, 0.27, 0.958, 1.236, 0.865, 2.43, 0, None),
    "rs3": (1.49, 2.557, 3.365, 0.244, 0.946, 1.348, 0.852, 2.161, 3.084, (0.663, 1.384, 3.78)),
    "rs6": (1.604, 2.726, 3.68, 0.232, 0.966, 1.354, 0.884, 2.273, 3.44, (0.703, 1.379, 4.192)),
    "rs7": (1.554, 2.729, 3.684, 0.22, 0.961, 1.334, 0.883, 2.342, 3.417, (0.671, 1.352, 3.363)),
    "s63": (1.813, 2.98, 4.311, 0.259, 1.015, 1.408, 0.899, 2.531, 3.805, (0.705, 1.007, 4.774)),
    "lc70": (1.49, 2.462, 3.408, 0.543, 1.279, 1.846, 0.84, 1.842, 2.87, (-0.742, 1.025, 4.531)),
    "g63": (1.578, 2.59, 3.422, 0.556, 1.29, 1.854, 0.857, 1.91, 3.104, (-0.746, 1.001, 4.546)),
}


def divide(poly, distance, signed=False):
    """Split a convex polygon, retaining the shared normal on the cut."""
    ds = [distance(p[0] if signed else abs(p[0]), p[1], p[2]) for p in poly]
    if min(ds) >= 0:
        return poly, []
    if max(ds) <= 0:
        return [], poly
    inside, outside = [], []
    for i, p in enumerate(poly):
        a, b = ds[i - 1], ds[i]
        if (a >= 0) != (b >= 0):
            q = poly[i - 1]
            t = a / (a - b)
            n = blend(q[3:6], p[3:6], t)
            v = blend(q[:3], p[:3], t) + (norm(n) if dot(n, n) > 1e-8 else p[3:6])
            inside.append(v)
            outside.append(v)
        (inside if b >= 0 else outside).append(p)
    return inside, outside


def emit(poly, material, tag):
    mat = material[:-1] + bytes([material[-1] + tag])
    for p, q in zip(poly[1:-1], poly[2:]):
        a = poly[0]
        tri(a[:3], p[:3], q[:3], mat, n=(a[3:6], p[3:6], q[3:6]))


def articulations(model):
    a, b, c, sill, belt, roof, hinge, post, arch, hatch = plans[model.id]
    # The hinge coordinates share the mesh datum. The three leading records
    # are read once on upload, excluded from bounds and every drawing pass.
    original = bytes(data)
    data.clear()
    for p in [(hinge, 0, a), (hinge, 0, b), hatch or (0, 0, model.length / 2)]:
        data.extend(vertex.pack(*p, *Y, bytes(7) + bytes([64])))
    truck = model.id in ("g63", "lc70")
    slope = -0.027 if model.id == "s63" else 0.067
    start = lambda x, y, z: z - a - max(0, (y - belt) / (roof - belt)) * (post - a)
    centre = lambda x, y, z: b + slope * span(y, belt, roof) - z
    last = lambda x, y, z: min(c - 0.17 * span(y, belt, roof), arch + (y - sill) * 1.01) - z
    frame = [
        lambda x, y, z: y - sill,
        lambda x, y, z: roof - y,
        lambda x, y, z: x - ((hinge - 0.22) if y < roof - 0.069 else (hinge - 0.21)),
        start,
        last if c else centre,
    ]
    if hatch:
        w, h, k = hatch
        if truck:
            tail = [
                lambda x, y, z: z - model.tail_plane(y) + 0.048,
                lambda x, y, z: abs(w) - x,
                lambda x, y, z: (y - (0.686 if model.toy else (0.748 if x < 0.446 else 0.868))),
                lambda x, y, z: model.gutter - 0.012 - y,
            ]
        else:
            # Lift the sloped backlight and lid together. The central boot
            # cut leaves the bumper and the outer light clusters fixed.
            lip = model.length - (0.362 if model.id == "s63" else 0.23)
            base = 0.685 if model.id == "s63" else 0.54
            tail = [
                lambda x, y, z: z - k,
                lambda x, y, z: y - base,
                lambda x, y, z: w - 0.043 * smooth(y, 0.95, 0.6) - x,
                lambda x, y, z: (
                    y - (h - 0.098) + (z - k) * (h - 1.026) / max(0.21, lip - k)
                    if y > 1.0
                    else z - lip
                ),
            ]
    for i in range(0, len(original), 96):
        tag = original[i + 31]
        if tag >= 128:
            data.extend(original[i : i + 96])
            continue
        poly = list(vertex.iter_unpack(original[i : i + 96]))
        mat = poly[0][6]
        side = 1 if poly[0][0] < 0 else 2
        # Reject the roof, cockpit and low trim before subdividing the skin.
        zs = [p[2] for p in poly]
        if (
            hatch
            and max(zs) >= (model.peakrear - 0.06 if truck else k)
            and (truck or not c or min(zs) > c or all(abs(p[0]) < hinge - 0.21 for p in poly))
        ):
            planes = tail
            index = 5
        elif (
            max(zs) < a - 0.001
            or min(zs) > (c or b) + 0.075
            or max(abs(p[0]) for p in poly) < hinge - 0.22
            or max(p[1] for p in poly) < sill
            or min(p[1] for p in poly) > roof
        ):
            data.extend(original[i : i + 96])
            continue
        else:
            planes = frame
            index = side
        # Glass on the front screen stays bonded to the fixed A-pillars.
        if index != 5 and tag == 16 and (max(zs) < post + 0.08 and abs(poly[0][5]) > 0.38):
            data.extend(original[i : i + 96])
            continue
        if any(all(fn(abs(p[0]), p[1], p[2]) <= 0 for p in poly) for fn in planes):
            data.extend(original[i : i + 96])
            continue
        for distance in planes:
            poly, rest = divide(poly, distance)
            if rest:
                emit(rest, mat, 0)
            if not poly:
                break
        if poly and c and index != 5:
            poly, rear = divide(poly, centre)
            if rear:
                emit(rear, mat, side + 2)
        if poly and model.id == "lc70" and index == 5:
            # The spare is on the larger, right-hand leaf. The two leaves
            # have separate axes but share the same single hatch switch.
            # divide() uses absolute X for mirror-image side doors. For
            # asymmetric barn doors the split has to use signed X.
            poly, other = divide(poly, lambda x, y, z: -0.115 - x, signed=True)
            if other:
                emit(other, mat, 6)
        if poly:
            emit(poly, mat, index)

    if hatch:
        # Keep the cargo bay and its folded sill inside the stationary shell.
        edge = model.tail - 0.057 if truck else lip - 0.02
        base = (0.698 if model.toy else 0.868) if truck else base + 0.027
        ceiling = 1.208 if truck else 0.956
        width = abs(w) - 0.013
        box((0, base, edge - 0.266), (width * 2, 0.036, 0.54), black, 0.015)
        box(
            (0, (base + ceiling) / 2, edge - 0.518),
            (width * 2, ceiling - base, 0.047),
            black,
            0.012,
        )
        for s in sides:
            box(
                (s * width, (base + ceiling) / 2, edge - 0.264),
                (0.032, ceiling - base, 0.52),
                carbon,
                0.009,
            )
        rod((-width, base + 0.017, edge), (width, base + 0.017, edge), 0.008, steel)

    # Recessed door cards, armrests and grab handles visible as the door swings.
    inner = paint("252b35", 30, 139, 0, 176)
    for s in sides:
        for i, (l, r) in enumerate([(a, b)] + ([(b, arch + 0.065)] if c else [])):
            offset = len(data)
            x = s * (hinge - 0.153)
            top = belt - 0.051
            span_z = r - l - 0.072
            mid = (l + r) / 2
            box((x, (top + sill) / 2, mid), (0.054, top - sill - 0.029, span_z), inner, 0.045, 0)
            box((x - s * 0.048, belt - 0.237, mid), (0.079, 0.063, span_z * 0.69), carbon, 0.025, 0)
            rod(
                (x - s * 0.042, belt - 0.154, mid - 0.08),
                (x - s * 0.043, belt - 0.139, mid + 0.045),
                0.012,
                steel,
            )
            for j in range(offset + 31, len(data), 32):
                data[j] = i * 2 + (1 if s < 0 else 2)

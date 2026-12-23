"""Fit once on train, select correction policy on validation, evaluate frozen rules separately.

Python 3.11, numpy 1.26.3, scikit-learn 1.4.0. No Python dependencies on
phones or in scheduled jobs. No coordinates or junction IDs are predictors.
"""

import argparse
from datetime import datetime
import json
from pathlib import Path
import zlib

import numpy as np
from sklearn.ensemble import HistGradientBoostingClassifier

ROOT = Path(__file__).resolve().parents[2]


def splits(data, cutoff):
    catalog = json.loads((ROOT / "assets/drive/hamburg.json").read_text())
    groups = {r[0]: r[1] for r in catalog["lanes"]}
    junction = np.array([groups[int(s)] for s in data[:, 0]])
    fold = np.array([zlib.crc32(j.encode()) % 5 for j in junction])
    training = (fold >= 2) & (data[:, 2] < cutoff)
    validation = (fold == 1) & (data[:, 2] < cutoff)
    return junction, training, validation, (fold == 0), (data[:, 1] >= cutoff)


def train(x, y, training, cutoff):
    # Timing errors are mostly zero with occasional very long controller holds.
    # Estimate exceedance probabilities directly instead of regressing a mean.
    lines = [
        "// Generated from Hamburg LSBG signal timings. See docs/hamburg-study.md.",
        "// Regenerate with tools/hamburg_study/fit.py. No driver data.",
        f"// Targets before {cutoff}, {training.sum()} forecasts.",
    ]
    scores = []
    for seconds in (1, 3):
        model = HistGradientBoostingClassifier(
            max_iter=48,
            learning_rate=0.13,
            max_leaf_nodes=8,
            l2_regularization=4,
            min_samples_leaf=85,
            random_state=23,
            early_stopping=False,
        )
        model.fit(x[training], y[training] >= seconds)
        score = model.decision_function(x)
        scores.append(score)
        lines.append("double _logit%d(List<double> x) {" % seconds)
        lines.append("  var v = %r;" % float(model._baseline_prediction[0, 0]))
        for tree in model._predictors:
            nodes = tree[0].nodes

            def walk(i):
                node = nodes[i]
                if node["is_leaf"]:
                    return repr(float(node["value"]))
                return "(x[%d] <= %r ? %s : %s)" % (
                    node["feature_idx"],
                    float(node["num_threshold"]),
                    walk(node["left"]),
                    walk(node["right"]),
                )

            lines.append("  v += " + walk(0) + ";")
        lines.extend(["  return v;", "}", ""])
    return lines, scores


def score(y, adjust, junction, mask):
    selected = mask & (adjust > 0)
    old = y[selected]
    new = old - adjust[selected]
    count = int(mask.sum())
    if not len(old):
        return {"observed": count, "changed": 0}
    gains = abs(old) - abs(new)
    # Cluster bootstrap, not i.i.d. per-cycle standard errors.
    group, inv = np.unique(junction[selected], return_inverse=True)
    total = np.bincount(inv, weights=gains)
    n = np.bincount(inv)
    sample = np.random.default_rng(42).integers(len(group), size=(2000, len(group)))
    means = total[sample].sum(axis=1) / n[sample].sum(axis=1)
    return dict(
        observed=count,
        changed=len(old),
        junctions=len(group),
        before=np.mean(abs(old)),
        after=np.mean(abs(new)),
        overallBefore=np.mean(abs(y[mask])),
        overallAfter=np.mean(abs(y[mask] - adjust[mask])),
        gain95=np.quantile(means, [0.025, 0.975]).tolist(),
        improved=int((gains > 0).sum()),
        worse=int((gains < 0).sum()),
        optimisticBefore=int((old > 0).sum()),
        optimisticAfter=int((new > 0).sum()),
    )


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("folder", type=Path)
    parser.add_argument("--cutoff", default="2026-12-23T04:45:00+00:00")
    parser.add_argument("--export", type=Path)
    args = parser.parse_args()
    data = np.loadtxt(args.folder / "features.csv", delimiter=",", ndmin=2)
    x, y = np.ascontiguousarray(data[:, 4:24]), data[:, 3]
    junction, training, validation, spatial, future = splits(
        data, datetime.fromisoformat(args.cutoff).timestamp()
    )
    lines, scores = train(x, y, training, args.cutoff)
    print("training", training.sum(), "validation", validation.sum(), flush=True)
    for sec, logit in zip((1, 3), scores):
        for threshold in (0.15, 0.45, 0.75, 1.1):
            for red in (0, 1):
                stats = score(
                    y,
                    np.where(logit > threshold, sec, 0),
                    junction,
                    validation & (x[:, 0] == red),
                )
                print(
                    sec,
                    threshold,
                    "red" if red else "green",
                    stats["changed"],
                    round(stats.get("before", 0) - stats.get("after", 0), 3),
                    np.round(stats.get("gain95", []), 2),
                )
    if args.export is None:
        return
    lines += [
        "double hamburgSeconds(List<double> x) {",
        "  if (_logit3(x) > 0.45) return 3;",
        "  return _logit1(x) > 0.45 ? 1 : 0;",
        "}",
    ]
    args.export.write_text("\n".join(lines) + "\n")
    adjust = np.where(scores[1] > 0.45, 3, np.where(scores[0] > 0.45, 1, 0))
    results = dict(
        cutoff=args.cutoff,
        training=int(training.sum()),
        validation=int(validation.sum()),
    )
    for name, mask in [
        ("spatial", spatial),
        ("future", future),
        ("both", future & spatial),
    ]:
        results[name] = score(y, adjust, junction, mask)
    print(json.dumps(results, indent=2))
    (args.folder / "validation.json").write_text(json.dumps(results, indent=2))


if __name__ == "__main__":
    main()

"""Summarise the experiment runs into JSON files for the dashboard. Usage: summarize_runs.py <output folder>.

classifier-summary.json: commander-identity classifiers and the majority baseline, dev and test, window and run level,
plus per-commander test F1. experiment-summary.json: decision-predictor learning curve and SC2 pretraining runs.
Each file is {rows, meta}; values are seed means with standard deviations. Reads the *-results.json files beside this script.
"""
import json
import sys
from pathlib import Path

import numpy as np

HERE = Path(__file__).resolve().parent
METRICS = ("exact_set_match", "micro_f1", "macro_f1", "log_loss")


def seeds(report, kind):
    return [v for k, v in report["models"].items() if k.startswith(f"{kind}-seed")]


def summary_row(experiment, arm, report, kind, variant_source="model"):
    runs = seeds(report, kind)
    row = {"experiment": experiment, "arm": arm, "train_groups": report["partitions"]["train"]["groups"],
           "train_windows": report["partitions"]["train"]["windows"], "seeds": len(runs)}
    for variant, prefix in ((variant_source, ""), ("model_tuned", "tuned_")):
        for m in METRICS:
            values = [r["dev"][variant][m] for r in runs]
            row[prefix + m], row[prefix + m + "_sd"] = round(float(np.mean(values)), 4), round(float(np.std(values)), 4)
    return row


CLASSIFIERS = (  # (model name, result file, how to reach a seed's split result)
    ("logistic", "w12-test-logistic-results.json", lambda run, split: run[split]["model"]),
    ("transformer", "w12-test-transformer-results.json", lambda run, split: run[split]["model"]),
    ("structured_attention", "w12-test-structured-attention-results.json", lambda run, split: run[split]),
)


def classifier_rows():
    """Commander-identity classifiers on the 12-step export: dev and the one-time test evaluation."""
    rows = []
    for name, path, get in CLASSIFIERS:
        runs = list(json.loads((HERE / path).read_text())["models"].values())
        for split in ("dev", "test"):
            for level in ("window", "run"):
                results = [get(r, split)[level] for r in runs]
                row = {"experiment": "classifier", "model": name, "split": split, "level": level, "seeds": len(runs), "n": results[0]["n"]}
                for m in ("balanced_accuracy", "accuracy", "macro_f1", "log_loss"):
                    if m in results[0]:
                        values = [x[m] for x in results]
                        row[m], row[m + "_sd"] = round(float(np.mean(values)), 4), round(float(np.std(values)), 4)
                rows.append(row)
            for commander in get(runs[0], split)["window"]["per_class"]:
                rows.append({"experiment": "per_commander", "model": name, "split": split, "commander": commander,
                             "f1": round(float(np.mean([get(r, split)["window"]["per_class"][commander]["f1"] for r in runs])), 4)})
    base = json.loads((HERE / "w12-test-logistic-results.json").read_text())["models"]["logistic"]
    for split in ("dev", "test"):
        for level in ("window", "run"):
            b = base[split]["majority_baseline"][level]
            rows.append({"experiment": "classifier", "model": "majority_baseline", "split": split, "level": level, "seeds": 1, "n": b["n"],
                         **{m: round(b[m], 4) for m in ("balanced_accuracy", "accuracy", "macro_f1", "log_loss") if m in b}})
    assert len([r for r in rows if r["experiment"] == "classifier"]) == 4 * 4
    return rows


def write(path, rows, inputs):
    meta = [{"label": "summarize_runs.py", "value": Path(__file__).read_text(encoding="utf-8"), "type": "code", "lang": "python"},
            {"label": "Input", "value": inputs}]
    path.write_text(json.dumps({"rows": rows, "meta": meta}, indent=1), encoding="utf-8")
    print(f"{path.name}: {len(rows)} rows")


def main():
    out = Path(sys.argv[1])
    write(out / "classifier-summary.json", classifier_rows(), ", ".join(path for _, path, _ in CLASSIFIERS))
    rows = []
    for groups in (5, 10, 15, 20):
        rows.append(summary_row("learning_curve", "scratch", json.loads((HERE / f"w12-curve-g{groups}-results.json").read_text()), "predictor"))
    sc2 = json.loads((HERE / "w12-predictor-sc2-s3-results.json").read_text())
    rows.append(summary_row("sc2_pretraining", "scratch", sc2, "predictor"))
    rows.append(summary_row("sc2_pretraining", "sc2_pretrained", sc2, "pretrained"))
    base = sc2["models"]["predictor-seed0"]["dev"]  # Baselines don't depend on the seed.
    for arm in ("repeat_last", "commander_rate"):
        rows.append({"experiment": "baseline", "arm": arm, "train_groups": 20, "train_windows": sc2["partitions"]["train"]["windows"],
                     "seeds": 1, **{m: round(base[arm][m], 4) for m in METRICS}})
    for arm, kind in (("scratch", "predictor"), ("sc2_pretrained", "pretrained")):
        runs = seeds(sc2, kind)
        for t in sc2["order_types"]:
            rows.append({"experiment": "per_type", "arm": arm, "order_type": t,
                         "tuned_f1": round(float(np.mean([r["dev"]["model_tuned"]["per_type_f1"].get(t, 0.0) for r in runs])), 4)})
    assert len([r for r in rows if r["experiment"] == "per_type"]) == 2 * len(sc2["order_types"])
    write(out / "experiment-summary.json", rows, "w12-curve-g{5,10,15,20}-results.json, w12-predictor-sc2-s3-results.json")


if __name__ == "__main__":
    main()

"""Offline validation for the four commander-identification classifiers (pure numpy + PIL).

Validates exported datasets from prepare_comparison.py:
  1. Logistic regression baseline (baseline.csv)
  2. Structured model with causal self-attention (samples/*.json via windows.jsonl)
  3. Hybrid CNN + order parameters (samples/*-params.png + params.csv -> window aggregation)
  4. Image-only CNN (samples/*.png -> window aggregation)
Plus a majority-class baseline, leakage/schema audits, and group-disjoint CV.
"""
import argparse
from collections import Counter, defaultdict
from functools import lru_cache
import csv
import json
import math
from pathlib import Path
import sys

import numpy as np
from PIL import Image

FORBIDDEN_TOP_KEYS = {"annotation", "evaluation", "provider", "executions", "state_hash", "notes", "reasoning"}
FORBIDDEN_CONTEXT_KEYS = {"match_id", "annotation", "evaluation", "provider", "executions", "state_hash"}
FORBIDDEN_FEATURE_COLS = {"executions_rejected", "rejected_share", "window_id", "run_id", "group", "label", "sample_id"}
BASELINE_ID_COLS = ["window_id", "run_id", "group", "label"]
EXPECTED_SAMPLE_KEYS = {"observation", "available_actions", "context", "options", "orders"}


def _read_jsonl(path: Path):
    return [json.loads(line) for line in path.read_text(encoding="utf-8").splitlines() if line.strip()]


def _read_csv(path: Path):
    with path.open("r", encoding="utf-8", newline="") as stream:
        reader = csv.DictReader(stream)
        return list(reader.fieldnames or []), list(reader)


def _softmax(logits: np.ndarray) -> np.ndarray:
    shifted = logits - np.max(logits, axis=-1, keepdims=True)
    exps = np.exp(shifted)
    return exps / np.maximum(np.sum(exps, axis=-1, keepdims=True), 1e-12)


class StandardScaler:
    """Zero-mean, unit-variance scaler fit strictly on training-group arrays."""

    def __init__(self):
        self.mean_ = None
        self.std_ = None

    def fit(self, X: np.ndarray):
        X = np.asarray(X, dtype=np.float64)
        self.mean_ = np.mean(X, axis=0)
        std = np.std(X, axis=0)
        self.std_ = np.where(std < 1e-8, 1.0, std)
        return self

    def transform(self, X: np.ndarray) -> np.ndarray:
        if self.mean_ is None:
            raise RuntimeError("StandardScaler must be fit before transform")
        return (np.asarray(X, dtype=np.float64) - self.mean_) / self.std_

    def fit_transform(self, X: np.ndarray) -> np.ndarray:
        return self.fit(X).transform(X)


def load_datasets(dataset_dirs, allow_mixed_collections=False, exclude_label_prefixes=()):
    """Load one or more prepare_comparison.py export folders into a unified structure."""
    dirs = [Path(d) for d in dataset_dirs]
    if not dirs:
        raise ValueError("At least one dataset directory is required")
    if len(dirs) > 1 and not allow_mixed_collections:
        raise ValueError(
            "Combining multiple exported datasets requires --allow-mixed-collections (exploratory inspection only)"
        )

    samples = []
    windows = []
    baseline_rows = []
    params_by_sample = {}
    feature_columns = None
    param_columns = None
    image_size = None
    review_only = False
    training_eligible = True
    sources = []

    for ds_idx, root in enumerate(dirs):
        meta_path = root / "dataset.json"
        if not meta_path.exists():
            raise FileNotFoundError(f"Missing dataset.json in {root}")
        meta = json.loads(meta_path.read_text(encoding="utf-8"))
        sources.append({"path": str(root), "version": meta.get("version"), "review_only": bool(meta.get("review_only")),
                        "training_eligible": bool(meta.get("training_eligible")),
                        "samples": meta.get("samples", 0), "windows": meta.get("windows", 0)})
        if meta.get("review_only"):
            review_only = True
        if not meta.get("training_eligible", False):
            training_eligible = False

        ds_features = list(meta.get("feature_columns") or [])
        ds_params = list(meta.get("param_columns") or [])
        ds_img_size = int(meta.get("image_size", 512))
        if feature_columns is None:
            feature_columns = ds_features
            param_columns = ds_params
            image_size = ds_img_size
        else:
            if ds_features != feature_columns:
                raise ValueError(f"Feature columns mismatch between datasets: {root}")
            if ds_params != param_columns:
                raise ValueError(f"Param columns mismatch between datasets: {root}")
            if ds_img_size != image_size:
                raise ValueError(f"Image size mismatch between datasets: {root}")

        prefix = f"ds{ds_idx}:" if len(dirs) > 1 else ""
        index_rows = _read_jsonl(root / "index.jsonl")
        window_rows = _read_jsonl(root / "windows.jsonl") if (root / "windows.jsonl").exists() else []
        baseline_fields, b_rows = _read_csv(root / "baseline.csv") if (root / "baseline.csv").exists() else ([], [])
        param_fields, p_rows = _read_csv(root / "params.csv") if (root / "params.csv").exists() else ([], [])

        for row in index_rows:
            sid = prefix + row["sample_id"]
            samples.append({
                **row,
                "orig_sample_id": row["sample_id"],
                "sample_id": sid,
                "run_id": prefix + row["run_id"],
                "group": prefix + row["group"],
                "dataset_root": root,
                "structured_abs": root / row["structured_path"],
                "image_abs": root / row["image_path"],
                "param_image_abs": root / row["param_image_path"],
            })

        for row in p_rows:
            sid = prefix + row["sample_id"]
            params_by_sample[sid] = {k: float(row[k]) for k in param_columns if k in row}

        for row in window_rows:
            wid = prefix + row["window_id"]
            windows.append({
                **row,
                "window_id": wid,
                "run_id": prefix + row["run_id"],
                "group": prefix + row["group"],
                "sample_ids": [prefix + s for s in row["sample_ids"]],
            })

        for row in b_rows:
            baseline_rows.append({
                **row,
                "window_id": prefix + row["window_id"],
                "run_id": prefix + row["run_id"],
                "group": prefix + row["group"],
                "_fieldnames": baseline_fields,
                "_param_fieldnames": param_fields,
            })

    if exclude_label_prefixes:
        prefixes = tuple(exclude_label_prefixes)
        samples = [s for s in samples if not s["label"].startswith(prefixes)]
        windows = [w for w in windows if not w["label"].startswith(prefixes)]
        baseline_rows = [b for b in baseline_rows if not b["label"].startswith(prefixes)]
        kept_sids = {s["sample_id"] for s in samples}
        params_by_sample = {k: v for k, v in params_by_sample.items() if k in kept_sids}

    if len(dirs) > 1:
        training_eligible = False

    return {
        "sources": sources,
        "mixed_collections": len(dirs) > 1,
        "review_only": review_only,
        "training_eligible": training_eligible,
        "feature_columns": feature_columns or [],
        "param_columns": param_columns or [],
        "image_size": image_size or 512,
        "samples": samples,
        "samples_by_id": {s["sample_id"]: s for s in samples},
        "windows": windows,
        "baseline_rows": baseline_rows,
        "params_by_sample": params_by_sample,
    }


def audit_dataset(dataset, max_image_checks=64):
    """Run leakage, schema, alignment, and image-integrity checks on a loaded dataset."""
    checks = {}

    # 1. Baseline CSV schema & leakage columns
    b_rows = dataset["baseline_rows"]
    feat_cols = dataset["feature_columns"]
    b_fields = b_rows[0]["_fieldnames"] if b_rows else []
    bad_feat_cols = sorted(set(feat_cols) & FORBIDDEN_FEATURE_COLS)
    b_ok = (
        bool(b_rows)
        and b_fields[:4] == BASELINE_ID_COLS
        and b_fields[4:] == feat_cols
        and not bad_feat_cols
    )
    checks["baseline_schema"] = {
        "passed": b_ok,
        "rows": len(b_rows),
        "feature_count": len(feat_cols),
        "forbidden_columns": bad_feat_cols,
    }

    # 2. Params CSV schema & sample coverage
    p_cols = dataset["param_columns"]
    bad_param_cols = sorted(set(p_cols) & FORBIDDEN_FEATURE_COLS)
    missing_params = [s["sample_id"] for s in dataset["samples"] if s["sample_id"] not in dataset["params_by_sample"]]
    checks["params_schema"] = {
        "passed": bool(p_cols) and not bad_param_cols and not missing_params,
        "param_count": len(p_cols),
        "missing_samples": len(missing_params),
        "forbidden_columns": bad_param_cols,
    }

    # 3. Window alignment, chronology, and single-run/single-group consistency
    windows = dataset["windows"]
    by_id = dataset["samples_by_id"]
    b_wids = [r["window_id"] for r in b_rows]
    w_wids = [w["window_id"] for w in windows]
    alignment_errors = []
    if b_wids != w_wids:
        alignment_errors.append("windows.jsonl and baseline.csv window_ids differ")
    run_groups = {}
    for w in windows:
        if w["run_id"] in run_groups and run_groups[w["run_id"]] != w["group"]:
            alignment_errors.append(f"run {w['run_id']} spans multiple groups")
        run_groups[w["run_id"]] = w["group"]
        times = w.get("times_s") or []
        if any(times[i] >= times[i + 1] for i in range(len(times) - 1)):
            alignment_errors.append(f"non-increasing times in {w['window_id']}")
        for sid in w["sample_ids"]:
            s = by_id.get(sid)
            if s is None:
                alignment_errors.append(f"missing sample {sid}")
            elif s["run_id"] != w["run_id"] or s["group"] != w["group"] or s["label"] != w["label"]:
                alignment_errors.append(f"metadata mismatch in {w['window_id']} -> {sid}")
    checks["window_alignment"] = {
        "passed": bool(windows) and not alignment_errors,
        "windows": len(windows),
        "errors": alignment_errors[:10],
    }

    # 4. Structured sample JSON leakage check
    leakage_errors = []
    missing_files = 0
    for s in dataset["samples"]:
        p = s["structured_abs"]
        if not p.exists():
            missing_files += 1
            continue
        obj = json.loads(p.read_text(encoding="utf-8"))
        top_keys = set(obj.keys())
        bad_top = sorted(top_keys & FORBIDDEN_TOP_KEYS)
        if bad_top or not top_keys.issubset(EXPECTED_SAMPLE_KEYS):
            leakage_errors.append(f"{s['sample_id']}: unexpected keys {sorted(top_keys - EXPECTED_SAMPLE_KEYS) + bad_top}")
        ctx_keys = set((obj.get("context") or {}).keys())
        bad_ctx = sorted(ctx_keys & FORBIDDEN_CONTEXT_KEYS)
        if bad_ctx:
            leakage_errors.append(f"{s['sample_id']}: forbidden context keys {bad_ctx}")
        if len(leakage_errors) >= 10:
            break
    checks["sample_json_leakage"] = {
        "passed": missing_files == 0 and not leakage_errors,
        "samples_checked": len(dataset["samples"]),
        "missing_files": missing_files,
        "errors": leakage_errors,
    }

    # 5. Image integrity & Model 3 vs Model 4 visual separation
    expected_size = (dataset["image_size"], dataset["image_size"])
    step = max(1, len(dataset["samples"]) // max(1, max_image_checks))
    checked_imgs = dataset["samples"][::step][:max_image_checks]
    img_errors = []
    param_diff_count = 0
    for s in checked_imgs:
        for key in ("image_abs", "param_image_abs"):
            if not s[key].exists():
                img_errors.append(f"missing {key} for {s['sample_id']}")
        if img_errors:
            break
        with Image.open(s["image_abs"]) as im4, Image.open(s["param_image_abs"]) as im3:
            if im4.size != expected_size or im4.mode != "RGB":
                img_errors.append(f"bad image_path shape/mode for {s['sample_id']}: {im4.size} {im4.mode}")
            if im3.size != expected_size or im3.mode != "RGB":
                img_errors.append(f"bad param_image_path shape/mode for {s['sample_id']}: {im3.size} {im3.mode}")
            if im4.tobytes() != im3.tobytes():
                param_diff_count += 1
    checks["image_integrity"] = {
        "passed": bool(checked_imgs) and not img_errors,
        "checked": len(checked_imgs),
        "expected_size": list(expected_size),
        "param_vs_image_only_differ": param_diff_count,
        "errors": img_errors[:10],
    }

    # 6. Group/run/label summary
    labels_by_sample = Counter(s["label"] for s in dataset["samples"])
    labels_by_window = Counter(w["label"] for w in windows)
    runs_by_label = defaultdict(set)
    groups_by_label = defaultdict(set)
    for w in windows:
        runs_by_label[w["label"]].add(w["run_id"])
        groups_by_label[w["label"]].add(w["group"])
    all_groups = sorted({w["group"] for w in windows})
    all_runs = sorted({w["run_id"] for w in windows})
    checks["group_structure"] = {
        "passed": len(all_groups) >= 2 and len(labels_by_window) >= 2,
        "samples": len(dataset["samples"]),
        "windows": len(windows),
        "runs": len(all_runs),
        "groups": len(all_groups),
        "labels_by_sample": dict(labels_by_sample),
        "labels_by_window": dict(labels_by_window),
        "runs_by_label": {k: len(v) for k, v in sorted(runs_by_label.items())},
        "groups_by_label": {k: len(v) for k, v in sorted(groups_by_label.items())},
    }

    overall = all(c["passed"] for k, c in checks.items() if k != "group_structure")
    return {"passed": overall, "cv_ready": checks["group_structure"]["passed"], "checks": checks}


def make_group_folds(windows, max_folds=5):
    """Build group-disjoint CV folds where every train fold contains all classes whenever possible."""
    group_to_indices = defaultdict(list)
    group_labels = defaultdict(Counter)
    for idx, w in enumerate(windows):
        group_to_indices[w["group"]].append(idx)
        group_labels[w["group"]][w["label"]] += 1

    groups = sorted(group_to_indices.keys())
    all_classes = sorted({w["label"] for w in windows})
    if len(groups) < 2 or len(all_classes) < 2:
        return []

    # Bucket groups by their label signature (sorted tuple of present labels) for stratified assignment.
    buckets = defaultdict(list)
    for g in groups:
        sig = tuple(sorted(group_labels[g].keys()))
        buckets[sig].append(g)

    # Determine number of folds: if groups are single-class, cap by smallest class group count so
    # every train fold keeps at least one group per class.
    single_class_counts = [len(v) for sig, v in buckets.items() if len(sig) == 1]
    if single_class_counts and len(buckets) == len(all_classes):
        n_splits = min(max_folds, min(single_class_counts))
        if n_splits < 2:
            # Fallback: at least 2 folds if total groups >= 2, though some train fold might miss a class.
            n_splits = min(2, len(groups))
    else:
        n_splits = min(max_folds, len(groups))

    fold_groups = [[] for _ in range(n_splits)]
    for sig in sorted(buckets.keys()):
        for i, g in enumerate(sorted(buckets[sig])):
            fold_groups[i % n_splits].append(g)

    folds = []
    for f_idx, test_g in enumerate(fold_groups):
        test_set = set(test_g)
        train_idx = [i for i, w in enumerate(windows) if w["group"] not in test_set]
        test_idx = [i for i, w in enumerate(windows) if w["group"] in test_set]
        if not train_idx or not test_idx:
            continue
        # Strict leakage assertion: groups and runs must be disjoint.
        train_groups = {windows[i]["group"] for i in train_idx}
        test_groups = {windows[i]["group"] for i in test_idx}
        train_runs = {windows[i]["run_id"] for i in train_idx}
        test_runs = {windows[i]["run_id"] for i in test_idx}
        train_samples = {sid for i in train_idx for sid in windows[i]["sample_ids"]}
        test_samples = {sid for i in test_idx for sid in windows[i]["sample_ids"]}
        if not train_groups.isdisjoint(test_groups):
            raise AssertionError("Group leakage detected in CV fold")
        if not train_runs.isdisjoint(test_runs):
            raise AssertionError("Run leakage detected in CV fold")
        if not train_samples.isdisjoint(test_samples):
            raise AssertionError("Sample leakage detected in CV fold")
        folds.append({
            "fold": f_idx,
            "train_groups": sorted(train_groups),
            "test_groups": sorted(test_groups),
            "train_indices": train_idx,
            "test_indices": test_idx,
        })
    return folds


def _inverse_run_weights(run_ids):
    counts = Counter(run_ids)
    w = np.array([1.0 / counts[r] for r in run_ids], dtype=np.float64)
    return w * (len(w) / np.maximum(np.sum(w), 1e-12))


def compute_metrics(y_true, probs, classes):
    """Compute accuracy, balanced accuracy, macro F1, per-class metrics, and confusion matrix."""
    n_classes = len(classes)
    y_true = np.asarray(y_true, dtype=np.int64)
    probs = np.asarray(probs, dtype=np.float64)
    y_pred = np.argmax(probs, axis=1)
    cm = np.zeros((n_classes, n_classes), dtype=np.int64)
    for t, p in zip(y_true, y_pred):
        cm[t, p] += 1

    recalls, f1s = [], []
    per_class = {}
    for c, name in enumerate(classes):
        tp = int(cm[c, c])
        fn = int(np.sum(cm[c, :]) - tp)
        fp = int(np.sum(cm[:, c]) - tp)
        support = tp + fn
        prec = tp / (tp + fp) if (tp + fp) > 0 else 0.0
        rec = tp / support if support > 0 else 0.0
        f1 = (2 * prec * rec / (prec + rec)) if (prec + rec) > 0 else 0.0
        if support > 0:
            recalls.append(rec)
            f1s.append(f1)
        per_class[name] = {
            "support": support,
            "precision": round(prec, 4),
            "recall": round(rec, 4),
            "f1": round(f1, 4),
        }

    acc = float(np.mean(y_true == y_pred)) if len(y_true) else 0.0
    bal_acc = float(np.mean(recalls)) if recalls else 0.0
    macro_f1 = float(np.mean(f1s)) if f1s else 0.0
    return {
        "n": int(len(y_true)),
        "accuracy": round(acc, 4),
        "balanced_accuracy": round(bal_acc, 4),
        "macro_f1": round(macro_f1, 4),
        "per_class": per_class,
        "confusion_matrix": cm.tolist(),
    }


def evaluate_window_and_run(y_true, probs, windows, classes):
    """Evaluate predictions at both shared-window level and whole-run level."""
    window_metrics = compute_metrics(y_true, probs, classes)
    run_probs = defaultdict(list)
    run_true = {}
    for idx, w in enumerate(windows):
        run_probs[w["run_id"]].append(probs[idx])
        run_true[w["run_id"]] = int(y_true[idx])
    run_ids = sorted(run_probs.keys())
    ry_true = np.array([run_true[r] for r in run_ids], dtype=np.int64)
    r_probs = np.array([np.mean(run_probs[r], axis=0) for r in run_ids], dtype=np.float64)
    run_metrics = compute_metrics(ry_true, r_probs, classes)
    run_metrics["n_groups"] = len({w["group"] for w in windows})
    return {"window": window_metrics, "run": run_metrics}


# ---------------------------------------------------------------------------
# Model 1: Multinomial Logistic Regression (L2-regularized, pure numpy Adam)
# ---------------------------------------------------------------------------

def fit_softmax_linear(X, y, sample_weights, n_classes, l2=1e-2, lr=0.05, steps=250):
    X = np.asarray(X, dtype=np.float64)
    y = np.asarray(y, dtype=np.int64)
    w = np.asarray(sample_weights, dtype=np.float64)
    w = w / np.maximum(np.sum(w), 1e-12)
    n, d = X.shape
    W = np.zeros((d, n_classes), dtype=np.float64)
    b = np.zeros((n_classes,), dtype=np.float64)
    mW = np.zeros_like(W)
    vW = np.zeros_like(W)
    mb = np.zeros_like(b)
    vb = np.zeros_like(b)
    Y_onehot = np.zeros((n, n_classes), dtype=np.float64)
    Y_onehot[np.arange(n), y] = 1.0

    beta1, beta2, eps = 0.9, 0.999, 1e-8
    for t in range(1, steps + 1):
        probs = _softmax(X @ W + b)
        diff = (probs - Y_onehot) * w[:, None]
        gW = X.T @ diff + l2 * W
        gb = np.sum(diff, axis=0)
        mW = beta1 * mW + (1 - beta1) * gW
        vW = beta2 * vW + (1 - beta2) * (gW * gW)
        mb = beta1 * mb + (1 - beta1) * gb
        vb = beta2 * vb + (1 - beta2) * (gb * gb)
        mW_hat = mW / (1 - beta1 ** t)
        vW_hat = vW / (1 - beta2 ** t)
        mb_hat = mb / (1 - beta1 ** t)
        vb_hat = vb / (1 - beta2 ** t)
        W -= lr * mW_hat / (np.sqrt(vW_hat) + eps)
        b -= lr * mb_hat / (np.sqrt(vb_hat) + eps)
    return W, b


def predict_softmax_linear(X, W, b):
    return _softmax(np.asarray(X, dtype=np.float64) @ W + b)


# ---------------------------------------------------------------------------
# Model 2: Structured Encoder + Causal Self-Attention (pure numpy)
# ---------------------------------------------------------------------------

def _project_point(pos, home, enemy):
    dx, dy = enemy[0] - home[0], enemy[1] - home[1]
    span2 = dx * dx + dy * dy
    if span2 <= 1e-9:
        return 0.0, 0.0
    px, py = pos[0] - home[0], pos[1] - home[1]
    return (px * dx + py * dy) / span2, (-px * dy + py * dx) / span2


def _target_map(obs):
    targets = {"home": obs["home"]}
    for obj in obs.get("objectives", []):
        if "position" in obj:
            targets[obj["id"]] = obj["position"]
    for field, prefix in (("reports", "contact:"), ("expansions", "expansion:")):
        for item in obs.get(field, []):
            if "position" in item:
                targets[prefix + item["id"]] = item["position"]
    for site in obs.get("own", {}).get("sites", []):
        if "position" in site:
            targets["site:" + site["id"]] = site["position"]
    return targets


class StructuredEncoder:
    """Encodes samples/*.json into per-step numeric vectors with train-only vocabularies.

    Follows the training contract:
    - Normalizes positions into the (home=(0,0), primary_objective=(1,0)) frame.
    - Uses entity IDs ONLY to join orders to friendly units/targets, never as features.
    - Omits faction labels, free text, and post-decision execution outcomes.
    """

    def __init__(self, max_vocab_per_field=16):
        self.max_vocab = max_vocab_per_field
        self.vocabs_ = {}

    def fit(self, sample_records):
        counters = defaultdict(Counter)
        for rec in sample_records:
            obs = rec["observation"]
            for u in obs.get("own", {}).get("units", []):
                counters["unit_product"][str(u.get("product") or u.get("kind") or "unknown")] += 1
                counters["unit_role"][str(u.get("role") or "unknown")] += 1
            for r in obs.get("reports", []):
                counters["report_kind"][str(r.get("kind") or r.get("type") or "unknown")] += 1
            for o in rec.get("orders", []):
                counters["order_type"][str(o.get("type") or "unknown")] += 1
                if o.get("product"):
                    counters["order_product"][str(o["product"])] += 1
                if o.get("route"):
                    counters["order_route"][str(o["route"])] += 1
                if o.get("priority"):
                    counters["order_priority"][str(o["priority"])] += 1
                if o.get("ammo"):
                    counters["order_ammo"][str(o["ammo"])] += 1
        self.vocabs_ = {
            field: [tok for tok, _ in cnt.most_common(self.max_vocab)]
            for field, cnt in sorted(counters.items())
        }
        return self

    def encode_step(self, rec, window_start_time=0.0, prev_time=None):
        obs = rec["observation"]
        ctx = rec.get("context") or {}
        opts = rec.get("options") or {}
        avail = rec.get("available_actions") or {}
        orders = rec.get("orders") or []
        home = obs.get("home", [0.0, 0.0])
        objectives = obs.get("objectives") or []
        enemy = objectives[0]["position"] if objectives else [home[0] + 1.0, home[1]]

        time_s = float(ctx.get("time", obs.get("time", 0.0)))
        dt_start = time_s - float(window_start_time)
        dt_prev = (time_s - float(prev_time)) if prev_time is not None else 0.0

        econ = obs.get("own", {}).get("economy") or {}
        units = obs.get("own", {}).get("units") or []
        reports = obs.get("reports") or []
        contacts = set(obs.get("contacts") or [])

        # Join maps (IDs used ONLY for joins, never stored as features)
        unit_pos = {}
        u_xs, u_ys, u_hps, u_supps, u_moving = [], [], [], [], []
        u_prod_cnt, u_role_cnt = Counter(), Counter()
        for u in units:
            ux, uy = _project_point(u["position"], home, enemy)
            unit_pos[u["id"]] = (ux, uy)
            u_xs.append(ux)
            u_ys.append(uy)
            u_hps.append(float(u.get("hp", 0.0)) / max(float(u.get("max_hp", 1.0)), 1e-3))
            u_supps.append(float(u.get("suppression", 0.0)))
            u_moving.append(1.0 if u.get("moving") else 0.0)
            u_prod_cnt[str(u.get("product") or u.get("kind") or "unknown")] += 1
            u_role_cnt[str(u.get("role") or "unknown")] += 1

        r_xs, r_ys, r_ages, r_hps, r_vis = [], [], [], [], []
        r_kind_cnt = Counter()
        for r in reports:
            rx, ry = _project_point(r["position"], home, enemy)
            r_xs.append(rx)
            r_ys.append(ry)
            r_ages.append(float(r.get("age", 0.0)))
            r_hps.append(float(r.get("hp_fraction", 1.0)))
            r_vis.append(1.0 if r.get("id") in contacts else 0.0)
            r_kind_cnt[str(r.get("kind") or r.get("type") or "unknown")] += 1

        targets = _target_map(obs)
        o_dx, o_dy, o_dist, o_withdraw, o_qty = [], [], [], [], []
        o_type_cnt, o_prod_cnt, o_route_cnt, o_prio_cnt, o_ammo_cnt = Counter(), Counter(), Counter(), Counter(), Counter()
        for o in orders:
            o_type_cnt[str(o.get("type") or "unknown")] += 1
            if o.get("product"):
                o_prod_cnt[str(o["product"])] += 1
            if o.get("route"):
                o_route_cnt[str(o["route"])] += 1
            if o.get("priority"):
                o_prio_cnt[str(o["priority"])] += 1
            if o.get("ammo"):
                o_ammo_cnt[str(o["ammo"])] += 1
            if isinstance(o.get("withdraw_at"), (int, float)):
                o_withdraw.append(float(o["withdraw_at"]))
            if isinstance(o.get("quantity"), (int, float)):
                o_qty.append(float(o["quantity"]))
            tpos = targets.get(o.get("target"))
            if tpos is not None:
                tx, ty = _project_point(tpos, home, enemy)
                for uid in o.get("units") or []:
                    if uid in unit_pos:
                        sx, sy = unit_pos[uid]
                        ddx, ddy = tx - sx, ty - sy
                        o_dx.append(ddx)
                        o_dy.append(ddy)
                        o_dist.append(math.hypot(ddx, ddy))

        def _mean(vals):
            return float(sum(vals) / len(vals)) if vals else 0.0

        def _std(vals):
            if len(vals) < 2:
                return 0.0
            m = sum(vals) / len(vals)
            return float(math.sqrt(sum((v - m) ** 2 for v in vals) / len(vals)))

        vec = [
            time_s,
            dt_start,
            dt_prev,
            float(econ.get("gold", 0.0) or 0.0),
            float(econ.get("baseline_per_second", 0.0) or 0.0),
            float(econ.get("base_income_per_second", 0.0) or 0.0),
            float(len(econ.get("buildings") or [])),
            float(opts.get("total", 0.0) or 0.0),
            float(opts.get("non_move", 0.0) or 0.0),
            float(len(avail.get("orders") or [])),
            float(len(avail.get("unavailable") or [])),
            float(len(ctx.get("events") or [])),
            float(len(units)),
            _mean(u_xs), _std(u_xs), _mean(u_ys), _std(u_ys),
            _mean(u_hps), _mean(u_supps), _mean(u_moving),
            float(len(reports)),
            _mean(r_xs), _std(r_xs), _mean(r_ys), _std(r_ys),
            _mean(r_ages), _mean(r_hps), _mean(r_vis),
            float(len(orders)),
            1.0 if not orders else 0.0,
            _mean(o_dx), _mean(o_dy), _mean(o_dist),
            _mean(o_withdraw), _mean(o_qty),
        ]

        field_counts = {
            "unit_product": u_prod_cnt,
            "unit_role": u_role_cnt,
            "report_kind": r_kind_cnt,
            "order_type": o_type_cnt,
            "order_product": o_prod_cnt,
            "order_route": o_route_cnt,
            "order_priority": o_prio_cnt,
            "order_ammo": o_ammo_cnt,
        }
        for field in sorted(self.vocabs_.keys()):
            cnt = field_counts[field]
            for tok in self.vocabs_[field]:
                vec.append(float(cnt.get(tok, 0)))
        return np.asarray(vec, dtype=np.float64)

    def encode_windows(self, windows, sample_json_by_id):
        """Return (X_seq [N, W, D], mask [N, W]) padded to max window length."""
        max_w = max(len(w["sample_ids"]) for w in windows)
        seqs = []
        masks = []
        for w in windows:
            sids = w["sample_ids"]
            times = w.get("times_s") or [0.0] * len(sids)
            t0 = times[0] if times else 0.0
            steps = []
            prev_t = None
            for idx, sid in enumerate(sids):
                steps.append(self.encode_step(sample_json_by_id[sid], window_start_time=t0, prev_time=prev_t))
                prev_t = times[idx]
            d = len(steps[0])
            arr = np.zeros((max_w, d), dtype=np.float64)
            m = np.zeros((max_w,), dtype=np.float64)
            arr[:len(steps)] = np.stack(steps, axis=0)
            m[:len(steps)] = 1.0
            seqs.append(arr)
            masks.append(m)
        return np.stack(seqs, axis=0), np.stack(masks, axis=0)


class CausalSelfAttentionClassifier:
    """Single-layer causal self-attention sequence classifier trained in pure numpy."""

    def __init__(self, d_in, n_classes, d_model=24, seed=42):
        rng = np.random.default_rng(seed)
        scale_in = 1.0 / math.sqrt(max(d_in, 1))
        scale_m = 1.0 / math.sqrt(max(d_model, 1))
        self.d_model = d_model
        self.n_classes = n_classes
        self.params = {
            "Wp": rng.normal(0.0, scale_in, (d_in, d_model)),
            "bp": np.zeros((d_model,), dtype=np.float64),
            "Wq": rng.normal(0.0, scale_m, (d_model, d_model)),
            "Wk": rng.normal(0.0, scale_m, (d_model, d_model)),
            "Wv": rng.normal(0.0, scale_m, (d_model, d_model)),
            "Wc": rng.normal(0.0, scale_m, (d_model, n_classes)),
            "bc": np.zeros((n_classes,), dtype=np.float64),
        }

    def forward_sequence(self, X, mask):
        """Causal forward pass: step t attends ONLY to steps <= t with mask == 1."""
        # X: (N, W, D_in), mask: (N, W)
        N, W, _ = X.shape
        H = X @ self.params["Wp"] + self.params["bp"]  # (N, W, Dm)
        Q = H @ self.params["Wq"]
        K = H @ self.params["Wk"]
        V = H @ self.params["Wv"]
        scale = 1.0 / math.sqrt(self.d_model)
        scores = np.einsum("nid,njd->nij", Q, K) * scale  # (N, W, W)

        # Strict causal mask: j > i is masked out (-1e9), plus padded key positions mask[n, j] == 0.
        causal = np.triu(np.ones((W, W), dtype=bool), k=1)[None, :, :]
        pad_key = (mask < 0.5)[:, None, :]
        scores = np.where(causal | pad_key, -1e9, scores)
        attn = _softmax(scores)  # (N, W, W)
        ctx = np.einsum("nij,njd->nid", attn, V)  # (N, W, Dm)
        pre_relu = H + ctx
        Z = np.maximum(pre_relu, 0.0)
        # Select last valid step for each sequence
        last_idx = np.clip(np.sum(mask, axis=1).astype(np.int64) - 1, 0, W - 1)
        pooled = Z[np.arange(N), last_idx]  # (N, Dm)
        logits = pooled @ self.params["Wc"] + self.params["bc"]
        cache = (X, mask, H, Q, K, V, attn, pre_relu, Z, last_idx, pooled)
        return logits, Z, cache

    def fit(self, X, mask, y, sample_weights, l2=1e-2, lr=0.02, steps=160):
        N, W, _ = X.shape
        w = np.asarray(sample_weights, dtype=np.float64)
        w = w / np.maximum(np.sum(w), 1e-12)
        Y_oh = np.zeros((N, self.n_classes), dtype=np.float64)
        Y_oh[np.arange(N), y] = 1.0

        m_state = {k: np.zeros_like(v) for k, v in self.params.items()}
        v_state = {k: np.zeros_like(v) for k, v in self.params.items()}
        scale = 1.0 / math.sqrt(self.d_model)
        beta1, beta2, eps = 0.9, 0.999, 1e-8

        for t in range(1, steps + 1):
            logits, _, cache = self.forward_sequence(X, mask)
            _, _, H, Q, K, V, attn, pre_relu, _, last_idx, pooled = cache
            probs = _softmax(logits)
            dlogits = (probs - Y_oh) * w[:, None]  # (N, C)

            grads = {}
            grads["Wc"] = pooled.T @ dlogits + l2 * self.params["Wc"]
            grads["bc"] = np.sum(dlogits, axis=0)

            dpooled = dlogits @ self.params["Wc"].T  # (N, Dm)
            dZ = np.zeros_like(pre_relu)
            dZ[np.arange(N), last_idx] = dpooled
            dpre = dZ * (pre_relu > 0.0)  # (N, W, Dm)

            dH = dpre.copy()
            dctx = dpre

            # ctx = attn @ V
            dattn = np.einsum("nid,njd->nij", dctx, V)
            dV = np.einsum("nij,nid->njd", attn, dctx)

            # softmax backward
            dot = np.sum(dattn * attn, axis=-1, keepdims=True)
            dscores = attn * (dattn - dot) * scale

            dQ = np.einsum("nij,njd->nid", dscores, K)
            dK = np.einsum("nij,nid->njd", dscores, Q)

            grads["Wq"] = np.einsum("nid,nie->de", H, dQ) + l2 * self.params["Wq"]
            grads["Wk"] = np.einsum("nid,nie->de", H, dK) + l2 * self.params["Wk"]
            grads["Wv"] = np.einsum("nid,nie->de", H, dV) + l2 * self.params["Wv"]

            dH += dQ @ self.params["Wq"].T + dK @ self.params["Wk"].T + dV @ self.params["Wv"].T
            grads["Wp"] = np.einsum("nid,nie->de", X, dH) + l2 * self.params["Wp"]
            grads["bp"] = np.sum(dH, axis=(0, 1))

            for k in self.params:
                m_state[k] = beta1 * m_state[k] + (1 - beta1) * grads[k]
                v_state[k] = beta2 * v_state[k] + (1 - beta2) * (grads[k] ** 2)
                m_hat = m_state[k] / (1 - beta1 ** t)
                v_hat = v_state[k] / (1 - beta2 ** t)
                self.params[k] -= lr * m_hat / (np.sqrt(v_hat) + eps)
        return self

    def predict_proba(self, X, mask):
        logits, _, _ = self.forward_sequence(X, mask)
        return _softmax(logits)


# ---------------------------------------------------------------------------
# Models 3 & 4: Pure-NumPy 2D Convolutional Feature Extractor + Classifier Head
# ---------------------------------------------------------------------------

def load_rgb_panels(path: Path, size=64, panel_height=64, panel_width=8):
    """Load 512x512 RGB snapshot as (map_panel, action_panel) without crushing the 32 px action bar."""
    with Image.open(path) as img:
        w, h = img.size
        map_w = max(1, w - 32)
        map_crop = img.crop((0, 0, map_w, h))
        panel_crop = img.crop((map_w, 0, w, h))
        if map_crop.size != (size, size):
            map_crop = map_crop.resize((size, size), Image.Resampling.BOX)
        if panel_crop.size != (panel_width, panel_height):
            panel_crop = panel_crop.resize((panel_width, panel_height), Image.Resampling.BOX)
        return (
            np.asarray(map_crop, dtype=np.float32) / 255.0,
            np.asarray(panel_crop, dtype=np.float32) / 255.0,
        )


def _conv2d_stride2_relu(X, W, b):
    """Fast vectorized 3x3 stride-2 valid 2D convolution + ReLU on (N, H, W, C_in)."""
    # W: (3, 3, C_in, C_out), b: (C_out,)
    N, H, W_in, _ = X.shape
    out_h = (H - 3) // 2 + 1
    out_w = (W_in - 3) // 2 + 1
    out = np.broadcast_to(b, (N, out_h, out_w, W.shape[-1])).copy()
    for dy in range(3):
        ys = slice(dy, dy + out_h * 2, 2)
        for dx in range(3):
            xs = slice(dx, dx + out_w * 2, 2)
            out += np.tensordot(X[:, ys, xs, :], W[dy, dx], axes=([-1], [0]))
    return np.maximum(out, 0.0)


def _maxpool2x2(X):
    N, H, W, C = X.shape
    H2, W2 = (H // 2) * 2, (W // 2) * 2
    return X[:, :H2, :W2, :].reshape(N, H2 // 2, 2, W2 // 2, 2, C).max(axis=(2, 4))


class NumpyCNNExtractor:
    """2-layer 2D Conv + ReLU + MaxPool + Spatial Pyramid Pooling on map & action-bar pixels."""

    def __init__(self, c1=12, c2=16, seed=42):
        rng = np.random.default_rng(seed)
        self.W1 = rng.normal(0.0, math.sqrt(2.0 / (3 * 3 * 3)), (3, 3, 3, c1)).astype(np.float32)
        self.b1 = np.zeros((c1,), dtype=np.float32)
        self.W2 = rng.normal(0.0, math.sqrt(2.0 / (3 * 3 * c1)), (3, 3, c1, c2)).astype(np.float32)
        self.b2 = np.zeros((c2,), dtype=np.float32)
        self.Wp = rng.normal(0.0, math.sqrt(2.0 / (3 * 3 * 3)), (3, 3, 3, c1)).astype(np.float32)
        self.bp = np.zeros((c1,), dtype=np.float32)
        self.mean_ = None
        self.std_ = None
        self.p_mean_ = None
        self.p_std_ = None

    def fit_normalization(self, train_maps: np.ndarray, train_panels: np.ndarray = None):
        self.mean_ = np.mean(train_maps, axis=(0, 1, 2), keepdims=True).astype(np.float32)
        std = np.std(train_maps, axis=(0, 1, 2), keepdims=True).astype(np.float32)
        self.std_ = np.where(std < 1e-6, 1.0, std).astype(np.float32)
        if train_panels is not None:
            self.p_mean_ = np.mean(train_panels, axis=(0, 1, 2), keepdims=True).astype(np.float32)
            p_std = np.std(train_panels, axis=(0, 1, 2), keepdims=True).astype(np.float32)
            self.p_std_ = np.where(p_std < 1e-6, 1.0, p_std).astype(np.float32)
        return self

    def extract(self, maps: np.ndarray, panels: np.ndarray = None, batch_size=256) -> np.ndarray:
        if self.mean_ is None:
            raise RuntimeError("fit_normalization must be called on training images first")
        feats = []
        for start in range(0, len(maps), batch_size):
            batch = (maps[start:start + batch_size] - self.mean_) / self.std_
            h1 = _maxpool2x2(_conv2d_stride2_relu(batch, self.W1, self.b1))
            h2 = _conv2d_stride2_relu(h1, self.W2, self.b2)
            # Spatial pyramid pooling on map panel: global mean/max + 2x2 quadrants
            _, H, W, _ = h2.shape
            mh, mw = max(1, H // 2), max(1, W // 2)
            parts = [
                np.mean(h2, axis=(1, 2)),
                np.max(h2, axis=(1, 2)),
                np.mean(h2[:, :mh, :mw, :], axis=(1, 2)),
                np.mean(h2[:, :mh, mw:, :], axis=(1, 2)),
                np.mean(h2[:, mh:, :mw, :], axis=(1, 2)),
                np.mean(h2[:, mh:, mw:, :], axis=(1, 2)),
            ]
            if panels is not None and self.p_mean_ is not None:
                p_batch = (panels[start:start + batch_size] - self.p_mean_) / self.p_std_
                hp = _conv2d_stride2_relu(p_batch, self.Wp, self.bp)  # (B, 31, 3, c1)
                # Pool vertically in 16 bins (preserving action-row positions) + global max
                p_bins = np.array_split(hp, 16, axis=1)
                for b_chunk in p_bins:
                    parts.append(np.mean(b_chunk, axis=(1, 2)))
                parts.append(np.max(hp, axis=(1, 2)))
            feats.append(np.concatenate(parts, axis=1).astype(np.float64))
        return np.concatenate(feats, axis=0)


def _aggregate_frame_probs(windows, sample_id_to_prob):
    out = []
    for w in windows:
        frame_ps = [sample_id_to_prob[sid] for sid in w["sample_ids"]]
        out.append(np.mean(frame_ps, axis=0))
    return np.asarray(out, dtype=np.float64)


# ---------------------------------------------------------------------------
# End-to-end validation runner across all 4 models + majority baseline
# ---------------------------------------------------------------------------

class _LazySampleJson:
    """Read sample JSON when asked; the small cache covers overlapping windows (stride < window)."""
    def __init__(self, samples_by_id):
        self.samples_by_id = samples_by_id

    @lru_cache(maxsize=64)
    def __getitem__(self, sid):
        return json.loads(self.samples_by_id[sid]["structured_abs"].read_text(encoding="utf-8"))


def run_validation(dataset, max_folds=5, cnn_size=64, seed=42, max_audit_images=64):
    """Run leakage audit + group-disjoint CV for all 4 models + majority baseline."""
    audit = audit_dataset(dataset, max_image_checks=max_audit_images)
    windows = dataset["windows"]
    classes = sorted({w["label"] for w in windows})
    class_to_idx = {c: i for i, c in enumerate(classes)}
    y_all = np.array([class_to_idx[w["label"]] for w in windows], dtype=np.int64)

    result = {
        "sources": dataset["sources"],
        "mixed_collections": dataset["mixed_collections"],
        "review_only": dataset["review_only"],
        "training_eligible": dataset["training_eligible"],
        "classes": classes,
        "audit": audit,
        "folds": [],
        "models": {},
    }

    if not audit["cv_ready"]:
        result["cv_skipped_reason"] = "Need at least 2 groups and 2 classes for group-disjoint CV"
        return result

    folds = make_group_folds(windows, max_folds=max_folds)
    if not folds:
        result["cv_skipped_reason"] = "Unable to form valid group-disjoint CV folds"
        return result
    result["folds"] = [{"fold": f["fold"], "train_groups": f["train_groups"], "test_groups": f["test_groups"],
                        "train_windows": len(f["train_indices"]), "test_windows": len(f["test_indices"])}
                       for f in folds]

    # Preload shared arrays once (no fitting across folds!)
    feat_cols = dataset["feature_columns"]
    X_base_all = np.array(
        [[float(row[c]) for c in feat_cols] for row in dataset["baseline_rows"]],
        dtype=np.float64,
    )

    used_sample_ids = sorted({sid for w in windows for sid in w["sample_ids"]})
    sample_json_by_id = _LazySampleJson(dataset["samples_by_id"])  # ~3.8 GB of JSON on Main; parse on demand
    param_cols = dataset["param_columns"]
    param_vec_by_id = {
        sid: np.array([dataset["params_by_sample"][sid][c] for c in param_cols], dtype=np.float64)
        for sid in used_sample_ids
    }
    img4_by_id = {
        sid: load_rgb_panels(dataset["samples_by_id"][sid]["image_abs"], size=cnn_size)
        for sid in used_sample_ids
    }
    img3_by_id = {
        sid: load_rgb_panels(dataset["samples_by_id"][sid]["param_image_abs"], size=cnn_size)
        for sid in used_sample_ids
    }

    n_windows = len(windows)
    n_classes = len(classes)
    oof = {
        "0_majority_baseline": np.zeros((n_windows, n_classes), dtype=np.float64),
        "1_logistic_regression": np.zeros((n_windows, n_classes), dtype=np.float64),
        "2_structured_attention": np.zeros((n_windows, n_classes), dtype=np.float64),
        "3_cnn_with_order_parameters": np.zeros((n_windows, n_classes), dtype=np.float64),
        "4_cnn_image_only": np.zeros((n_windows, n_classes), dtype=np.float64),
    }

    for fold in folds:
        tr_idx = fold["train_indices"]
        te_idx = fold["test_indices"]
        tr_windows = [windows[i] for i in tr_idx]
        te_windows = [windows[i] for i in te_idx]
        y_tr = y_all[tr_idx]
        w_tr = _inverse_run_weights([w["run_id"] for w in tr_windows])

        # --- Model 0: Majority-class baseline ---
        maj_class = Counter(y_tr.tolist()).most_common(1)[0][0]
        maj_probs = np.zeros((len(te_idx), n_classes), dtype=np.float64)
        maj_probs[:, maj_class] = 1.0
        oof["0_majority_baseline"][te_idx] = maj_probs

        # --- Model 1: Logistic regression on baseline.csv ---
        scaler1 = StandardScaler().fit(X_base_all[tr_idx])
        W1, b1 = fit_softmax_linear(scaler1.transform(X_base_all[tr_idx]), y_tr, w_tr, n_classes)
        oof["1_logistic_regression"][te_idx] = predict_softmax_linear(scaler1.transform(X_base_all[te_idx]), W1, b1)

        # --- Model 2: Structured causal self-attention on samples/*.json ---
        tr_sids = sorted({sid for w in tr_windows for sid in w["sample_ids"]})
        te_sids = sorted({sid for w in te_windows for sid in w["sample_ids"]})
        enc = StructuredEncoder().fit(sample_json_by_id[sid] for sid in tr_sids)
        X2_tr_raw, M2_tr = enc.encode_windows(tr_windows, sample_json_by_id)
        X2_te_raw, M2_te = enc.encode_windows(te_windows, sample_json_by_id)
        # Fit scaler strictly on valid training steps
        valid_tr_steps = X2_tr_raw[M2_tr > 0.5]
        scaler2 = StandardScaler().fit(valid_tr_steps)
        X2_tr = scaler2.transform(X2_tr_raw.reshape(-1, X2_tr_raw.shape[-1])).reshape(X2_tr_raw.shape) * M2_tr[:, :, None]
        X2_te = scaler2.transform(X2_te_raw.reshape(-1, X2_te_raw.shape[-1])).reshape(X2_te_raw.shape) * M2_te[:, :, None]
        attn_model = CausalSelfAttentionClassifier(X2_tr.shape[-1], n_classes, d_model=24, seed=seed + fold["fold"])
        attn_model.fit(X2_tr, M2_tr, y_tr, w_tr)
        oof["2_structured_attention"][te_idx] = attn_model.predict_proba(X2_te, M2_te)

        # Shared frame-level metadata for CNN models (train-group frames only)
        y_frame_tr = np.array([class_to_idx[dataset["samples_by_id"][sid]["label"]] for sid in tr_sids], dtype=np.int64)
        w_frame_tr = _inverse_run_weights([dataset["samples_by_id"][sid]["run_id"] for sid in tr_sids])

        # --- Model 3: Hybrid CNN (*-params.png) + params.csv ---
        maps3_tr = np.stack([img3_by_id[sid][0] for sid in tr_sids], axis=0)
        panels3_tr = np.stack([img3_by_id[sid][1] for sid in tr_sids], axis=0)
        maps3_te = np.stack([img3_by_id[sid][0] for sid in te_sids], axis=0)
        panels3_te = np.stack([img3_by_id[sid][1] for sid in te_sids], axis=0)
        cnn3 = NumpyCNNExtractor(seed=seed + fold["fold"]).fit_normalization(maps3_tr, panels3_tr)
        emb3_tr = cnn3.extract(maps3_tr, panels3_tr)
        emb3_te = cnn3.extract(maps3_te, panels3_te)
        p_tr = np.stack([param_vec_by_id[sid] for sid in tr_sids], axis=0)
        p_te = np.stack([param_vec_by_id[sid] for sid in te_sids], axis=0)
        scaler3 = StandardScaler().fit(np.concatenate([emb3_tr, p_tr], axis=1))
        X3_tr = scaler3.transform(np.concatenate([emb3_tr, p_tr], axis=1))
        X3_te = scaler3.transform(np.concatenate([emb3_te, p_te], axis=1))
        W3, b3 = fit_softmax_linear(X3_tr, y_frame_tr, w_frame_tr, n_classes)
        probs3_te_frames = predict_softmax_linear(X3_te, W3, b3)
        oof["3_cnn_with_order_parameters"][te_idx] = _aggregate_frame_probs(
            te_windows, {sid: probs3_te_frames[i] for i, sid in enumerate(te_sids)}
        )

        # --- Model 4: Image-only CNN (*.png, no params.csv) ---
        maps4_tr = np.stack([img4_by_id[sid][0] for sid in tr_sids], axis=0)
        panels4_tr = np.stack([img4_by_id[sid][1] for sid in tr_sids], axis=0)
        maps4_te = np.stack([img4_by_id[sid][0] for sid in te_sids], axis=0)
        panels4_te = np.stack([img4_by_id[sid][1] for sid in te_sids], axis=0)
        cnn4 = NumpyCNNExtractor(seed=seed + fold["fold"]).fit_normalization(maps4_tr, panels4_tr)
        emb4_tr = cnn4.extract(maps4_tr, panels4_tr)
        emb4_te = cnn4.extract(maps4_te, panels4_te)
        scaler4 = StandardScaler().fit(emb4_tr)
        W4, b4 = fit_softmax_linear(scaler4.transform(emb4_tr), y_frame_tr, w_frame_tr, n_classes)
        probs4_te_frames = predict_softmax_linear(scaler4.transform(emb4_te), W4, b4)
        oof["4_cnn_image_only"][te_idx] = _aggregate_frame_probs(
            te_windows, {sid: probs4_te_frames[i] for i, sid in enumerate(te_sids)}
        )

    for model_name, probs in oof.items():
        result["models"][model_name] = evaluate_window_and_run(y_all, probs, windows, classes)

    return result


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--dataset", type=Path, action="append", required=True,
                        help="Exported dataset directory from prepare_comparison.py (repeat with --allow-mixed-collections)")
    parser.add_argument("--allow-mixed-collections", action="store_true",
                        help="Explicitly allow exploratory inspection across multiple collection exports (marks training_eligible=false)")
    parser.add_argument("--exclude-label-prefix", action="append", default=[],
                        help="Optional label prefix to exclude (e.g. scripted: when inspecting LLM-only classes from --review-only exports)")
    parser.add_argument("--max-folds", type=int, default=5)
    parser.add_argument("--cnn-size", type=int, default=64)
    parser.add_argument("--seed", type=int, default=42)
    parser.add_argument("--out", type=Path, default=None, help="Optional JSON report output path")
    args = parser.parse_args()
    try:
        ds = load_datasets(args.dataset, allow_mixed_collections=args.allow_mixed_collections,
                           exclude_label_prefixes=args.exclude_label_prefix)
        report = run_validation(ds, max_folds=args.max_folds, cnn_size=args.cnn_size, seed=args.seed)
    except (OSError, ValueError, KeyError, AssertionError) as error:
        parser.error(str(error))
    text = json.dumps(report, indent=2) + "\n"
    if args.out is not None:
        args.out.parent.mkdir(parents=True, exist_ok=True)
        args.out.write_text(text, encoding="utf-8")
    print(text)


if __name__ == "__main__":
    main()

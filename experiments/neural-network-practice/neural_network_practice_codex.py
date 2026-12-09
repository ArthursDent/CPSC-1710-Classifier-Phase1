# Model 1: logistic regression on mean features from each decision window.
# Model 2: your small transformer on the ordered decisions in the same windows.
# Use a completed Main export, not raw recordings or the review-only pilot.

import argparse
from collections import Counter
import copy
from functools import lru_cache
import json
from pathlib import Path
import sys

import numpy as np
import torch
from sklearn.linear_model import LogisticRegression
from sklearn.preprocessing import StandardScaler
from torch import nn


RTS_ROOT = Path(r"C:\dev\Modern Drone RTS")
MAIN_PLAN = RTS_ROOT / "outputs/helper-main-final-20261205/retrieved/experiments/commander-comparison-v4-multimap-v12/main-plan-offers-v1.json"
MAIN_EXPORT = RTS_ROOT / "outputs/comparison-v13-offers-v1-20261205"
sys.path.insert(0, str(RTS_ROOT / "tools/classifier_data"))
from validate_classifiers import (
    StructuredEncoder,
    evaluate_window_and_run,
    load_datasets,
)


def load_comparison(dataset_dir, plan_path, inspect_only=False, exclude=("scripted:",)):
    """Use the experiment's planned split, keeping both sides of each group together."""
    dataset = load_datasets([Path(dataset_dir)], exclude_label_prefixes=exclude)
    if not inspect_only and (dataset["review_only"] or not dataset["training_eligible"]):
        raise ValueError("This export is review-only or ineligible for training. Wait for the audited Main export.")
    plan = json.loads(Path(plan_path).read_text(encoding="utf-8-sig"))
    partitions = {}
    for group in plan["groups"]:
        key = f"{group['group']}-seed{group['seed']}"
        split = group["partition"]
        if split not in {"train", "dev", "test"}:
            raise ValueError(f"Unknown partition {split!r} in {key}")
        if key in partitions:
            raise ValueError(f"Duplicate planned group: {key}")
        partitions[key] = split
    splits = {name: [] for name in ("train", "dev", "test")}
    for window in dataset["windows"]:
        if window["group"] not in partitions:
            raise ValueError(f"Group {window['group']!r} is absent from this plan; do not mix collections.")
        splits[partitions[window["group"]]].append(window)

    # Groups, whole runs and overlapping sample IDs must never cross partitions.
    for field in ("group", "run_id", "sample_ids"):
        seen = set()
        for rows in splits.values():
            values = {value for row in rows for value in (row[field] if field == "sample_ids" else [row[field]])}
            if seen & values:
                raise ValueError(f"Leakage across partitions: {field}")
            seen.update(values)
    return dataset, splits


def run_weights(windows):
    """Give each commander-run equal total weight, rather than favoring long runs."""
    counts = Counter(row["run_id"] for row in windows)
    weights = np.array([1.0 / counts[row["run_id"]] for row in windows])
    return weights / weights.mean()


class StructuredRecords:
    """Read JSON on demand; a small cache avoids holding the whole Main collection in RAM."""
    def __init__(self, index):
        self.index = index

    @lru_cache(maxsize=128)
    def __getitem__(self, sample_id):
        return json.loads(self.index[sample_id]["structured_abs"].read_text(encoding="utf-8"))


def prepare_inputs(dataset, splits, include_test=False, structured=True, pretrain=None):
    """pretrain: optional (scripted dataset, its train-group windows); shares the encoder and scaler."""
    selected = {name: rows for name, rows in splits.items() if name != "test" or include_test}
    if any(not rows for rows in selected.values()):
        raise ValueError("Need nonempty train/dev partitions (and test when requested). Do not invent a random window split.")
    classes = sorted({row["label"] for row in selected["train"]})
    if len(classes) < 2:
        raise ValueError("Training requires at least two commander model labels.")
    label_to_id = {label: index for index, label in enumerate(classes)}
    if any(row["label"] not in label_to_id for rows in selected.values() for row in rows):
        raise ValueError("An evaluation label is missing from the training partition.")

    baseline = {row["window_id"]: row for row in dataset["baseline_rows"]}
    if len(baseline) != len(dataset["baseline_rows"]):
        raise ValueError("Duplicate baseline window IDs.")
    columns = dataset["feature_columns"]  # Explicit numeric allowlist; excludes label/group/run/window IDs.
    if not columns or set(columns) & {"label", "group", "run_id", "window_id"}:
        raise ValueError("Missing or unsafe baseline feature columns.")
    raw_baseline = {}
    for name, rows in selected.items():
        for row in rows:
            item = baseline.get(row["window_id"])
            if item is None or any(item[key] != row[key] for key in ("label", "group", "run_id")):
                raise ValueError(f"Baseline/window alignment mismatch: {row['window_id']}")
        raw_baseline[name] = np.array([[float(baseline[row["window_id"]][col]) for col in columns] for row in rows])

    if any(not np.isfinite(array).all() for array in raw_baseline.values()):
        raise ValueError("Non-finite numeric baseline features.")
    baseline_scaler = StandardScaler().fit(raw_baseline["train"])
    data = {name: {"baseline":baseline_scaler.transform(raw_baseline[name]),
                   "y":np.array([label_to_id[row["label"]] for row in rows], dtype=np.int64),
                   "windows":rows} for name, rows in selected.items()}
    if not structured:
        return data, classes, baseline_scaler, None

    # Fit vocabulary and normalization using TRAINING data only.
    # With pretraining, scripted train-group decisions join the fit so both stages see the same features.
    records = StructuredRecords(dataset["samples_by_id"])
    parts = {name: (rows, records) for name, rows in selected.items()}
    if pretrain:
        parts["pretrain"] = (pretrain[1], StructuredRecords(pretrain[0]["samples_by_id"]))
    fit_parts = [parts["train"]] + ([parts["pretrain"]] if pretrain else [])
    encoder = StructuredEncoder().fit(
        source[sid] for rows, source in fit_parts for sid in sorted({sid for row in rows for sid in row["sample_ids"]}))
    sequences, masks = {}, {}
    for name, (rows, source) in parts.items():
        sequences[name], masks[name] = encoder.encode_windows(rows, source)
    if any(not np.isfinite(array).all() for array in sequences.values()):
        raise ValueError("Non-finite structured numeric features.")
    fit_names = ["train"] + (["pretrain"] if pretrain else [])
    sequence_scaler = StandardScaler().fit(np.concatenate([sequences[n][masks[n].astype(bool)] for n in fit_names]))
    if pretrain:
        pretrain_classes = sorted({row["label"] for row in pretrain[1]})
        data["pretrain"] = {"windows": pretrain[1], "classes": pretrain_classes,
                            "y": np.array([pretrain_classes.index(row["label"]) for row in pretrain[1]], dtype=np.int64)}
    for name in parts:
        raw = sequences[name]
        shape = raw.shape
        normalized = sequence_scaler.transform(raw.reshape(-1, shape[-1])).reshape(shape)
        normalized *= masks[name][:, :, None]  # Padding stays zero after standardization.
        data[name].update({
            "sequence": torch.tensor(normalized, dtype=torch.float32),
            "mask": torch.tensor(masks[name], dtype=torch.bool),
        })
    StructuredRecords.__getitem__.cache_clear()
    return data, classes, baseline_scaler, sequence_scaler


class SmallTransformerClassifier(nn.Module):
    def __init__(self, input_dim, num_classes, max_steps=6):
        super().__init__()
        self.max_steps = max_steps
        self.d_model = 32

        self.input_projection = nn.Linear(input_dim, self.d_model)
        self.cls_token = nn.Parameter(torch.zeros(1, 1, self.d_model))
        self.position_embedding = nn.Parameter(
            torch.empty(1, self.max_steps + 1, self.d_model)
        )
        nn.init.normal_(self.position_embedding, std=0.02)

        layer = nn.TransformerEncoderLayer(
            d_model=self.d_model,
            nhead=4,
            dim_feedforward=2 * self.d_model,
            dropout=0.2,
            activation="gelu",
            batch_first=True,
        )
        self.encoder = nn.TransformerEncoder(layer, num_layers=1)
        self.norm = nn.LayerNorm(self.d_model)
        self.classifier = nn.Linear(self.d_model, num_classes)

    def forward(self, sequences, step_mask):
        if sequences.ndim != 3:
            raise ValueError("sequences must have shape [batch, steps, features]")
        if step_mask.shape != sequences.shape[:2]:
            raise ValueError("step_mask must have shape [batch, steps]")

        batch_size, steps, _ = sequences.shape
        if steps > self.max_steps:
            raise ValueError(
                f"steps must be <= {self.max_steps}, got {steps}"
            )

        valid_steps = step_mask.to(
            device=sequences.device,
            dtype=torch.bool,
        )
        if not valid_steps.any(dim=1).all():
            raise ValueError("each sequence must contain at least one valid step")

        hidden = self.input_projection(sequences)
        hidden = hidden + self.position_embedding[:, :steps, :]

        cls = self.cls_token.expand(batch_size, -1, -1)
        cls = cls + self.position_embedding[:, steps : steps + 1, :]
        hidden = torch.cat((hidden, cls), dim=1)

        cls_is_valid = torch.ones(
            (batch_size, 1),
            dtype=torch.bool,
            device=sequences.device,
        )
        valid_tokens = torch.cat((valid_steps, cls_is_valid), dim=1)
        token_count = steps + 1
        causal_mask = torch.triu(
            torch.ones(
                (token_count, token_count),
                dtype=torch.bool,
                device=sequences.device,
            ),
            diagonal=1,
        )

        hidden = self.encoder(
            hidden,
            mask=causal_mask,
            src_key_padding_mask=~valid_tokens,
        )
        hidden = self.norm(hidden[:, -1])
        return self.classifier(hidden)


def train_basic_logistic_regression(data):
    model = LogisticRegression(max_iter=1000, random_state=0)
    train = data["train"]
    model.fit(train["baseline"], train["y"], sample_weight=run_weights(train["windows"]))
    return model


def new_transformer(data, num_classes, seed):
    torch.manual_seed(seed)
    torch.set_num_threads(4)
    train = data["train"]
    return SmallTransformerClassifier(train["sequence"].shape[-1], num_classes, max_steps=train["sequence"].shape[1])


def train_small_transformer(data, classes, epochs=10, batch_size=64, seed=0):
    return train_loop(new_transformer(data, len(classes), seed), data["train"], data["dev"], epochs, batch_size, seed=seed)


def train_pretrained_transformer(data, classes, pretrain_epochs=5, probe_epochs=3, epochs=10, batch_size=64, seed=0):
    """Pretrain on scripted personalities, swap in a fresh head, train the head alone, then fine-tune everything slowly."""
    pre = data["pretrain"]
    model = new_transformer(data, len(pre["classes"]), seed)
    print(f"Pretraining on {len(pre['y'])} scripted windows, {len(pre['classes'])} personalities")
    # shortcut: fixed pretraining epochs, no held-out scripted groups; add one if pretraining overfits.
    train_loop(model, pre, None, pretrain_epochs, batch_size, seed=seed)
    model.classifier = nn.Linear(model.d_model, len(classes))  # Fresh random head for the commander labels.
    print("Head only (body frozen)")
    train_loop(model, data["train"], data["dev"], probe_epochs, batch_size, params=model.classifier.parameters(), seed=seed)
    print("Fine-tuning all layers at lr 1e-4")
    return train_loop(model, data["train"], data["dev"], epochs, batch_size, lr=1e-4, seed=seed)


def train_loop(model, train, dev, epochs, batch_size, lr=0.001, params=None, seed=0):
    """Weighted minibatch training; with dev, keep the epoch with the lowest dev loss."""
    optimizer = torch.optim.AdamW(model.parameters() if params is None else params, lr=lr)
    criterion = nn.CrossEntropyLoss(reduction="none")
    labels = torch.tensor(train["y"], dtype=torch.long)
    weights = torch.tensor(run_weights(train["windows"]), dtype=torch.float32)
    generator = torch.Generator().manual_seed(seed)
    best_loss, best_state = float("inf"), None
    for epoch in range(epochs):
        model.train()
        for indices in torch.randperm(len(labels), generator=generator).split(batch_size):
            optimizer.zero_grad()
            logits = model(train["sequence"][indices], train["mask"][indices])
            losses = criterion(logits, labels[indices])
            loss = (losses * weights[indices]).sum() / weights[indices].sum()
            loss.backward()
            optimizer.step()
        if dev is None:
            print(f"Epoch {epoch + 1}/{epochs}: last batch loss {loss.item():.4f}")
            continue
        model.eval()
        with torch.no_grad():
            dev_loss = criterion(model(dev["sequence"], dev["mask"]), torch.tensor(dev["y"], dtype=torch.long)).mean().item()
        print(f"Epoch {epoch + 1}/{epochs}: development loss {dev_loss:.4f}")
        if dev_loss < best_loss:
            best_loss, best_state = dev_loss, copy.deepcopy(model.state_dict())
    if best_state is not None:
        model.load_state_dict(best_state)  # Choose the epoch on dev; do not select using test results.
    return model


def evaluate(probabilities, part, classes):
    report = evaluate_window_and_run(part["y"], probabilities, part["windows"], classes)
    report["window"]["log_loss"] = float(-np.log(probabilities[np.arange(len(part["y"])), part["y"]].clip(1e-12, 1.0)).mean())
    return report


def print_results(name, scores, classes):
    print(f"\n=== {name} ===")
    for split, result in scores.items():
        for level in ("window", "run"):
            m, b = result["model"][level], result["majority_baseline"][level]
            print(f"{split:4} {level:6} n={m['n']:5}  acc {m['accuracy']:.3f}  balanced acc {m['balanced_accuracy']:.3f}"
                  f"  macro F1 {m['macro_f1']:.3f}  | majority balanced acc {b['balanced_accuracy']:.3f}")
        print(f"{split} window confusion matrix (rows = true, columns = predicted):")
        for label, row in zip(classes, result["model"]["window"]["confusion_matrix"]):
            print(f"  {label:34} {' '.join(f'{v:5}' for v in row)}")


class ObservationOnly:
    """The same records with the chosen orders removed: what the commander knew before deciding."""
    def __init__(self, records):
        self.records = records

    def __getitem__(self, sample_id):
        return {**self.records[sample_id], "orders": []}


def prepare_policy_inputs(dataset, splits, include_test=False, pretrain=None, preprocessing=None):
    """Token t = [full decision t-1, observation t]; target t = order types chosen at t.
    pretrain: optional (scripted dataset, its train-group windows); shares encoder and scaler, and its
    personalities get extra commander-embedding rows after the real commanders."""
    selected = {name: (rows, StructuredRecords(dataset["samples_by_id"])) for name, rows in splits.items() if name != "test" or include_test}
    if pretrain:
        selected["pretrain"] = (pretrain[1], StructuredRecords(pretrain[0]["samples_by_id"]))
    commanders = sorted({row["label"] for row in selected["train"][0]})
    labels = commanders + (sorted({row["label"] for row in pretrain[1]}) if pretrain else [])
    fit = [(records, sorted({sid for row in rows for sid in row["sample_ids"]}))
           for name, (rows, records) in selected.items() if name in ("train", "pretrain")]
    encoder = StructuredEncoder().fit(records[sid] for records, ids in fit for sid in ids)
    # Order types come from real training commanders only; scripted-only types are ignored.
    order_types = sorted({str(o.get("type") or "unknown") for sid in fit[0][1] for o in fit[0][0][sid]["orders"]})
    type_index = {name: i for i, name in enumerate(order_types)}
    data, unseen = {}, Counter()
    for name, (rows, records) in selected.items():
        full, mask = encoder.encode_windows(rows, records)
        observed, _ = encoder.encode_windows(rows, ObservationOnly(records))
        previous = np.zeros_like(full)
        previous[:, 1:] = full[:, :-1]  # Step 0 has no earlier decision in the window.
        targets = np.zeros(mask.shape + (len(order_types),), dtype=np.float32)
        for w, row in enumerate(rows):
            for t, sid in enumerate(row["sample_ids"]):
                for order in records[sid]["orders"]:
                    kind = str(order.get("type") or "unknown")
                    if kind in type_index:
                        targets[w, t, type_index[kind]] = 1.0
                    elif name != "pretrain":
                        unseen[kind] += 1
        data[name] = {"x": np.concatenate([previous, observed], axis=-1), "mask": mask, "y": targets, "windows": rows,
                      "commander": np.array([labels.index(row["label"]) for row in rows], dtype=np.int64)}
    if any(not np.isfinite(part["x"]).all() for part in data.values()):
        raise ValueError("Non-finite structured numeric features.")
    fit_x = [data[name]["x"][data[name]["mask"].astype(bool)] for name in ("train", "pretrain") if name in data]
    scaler = StandardScaler().fit(np.concatenate(fit_x))
    if preprocessing is not None:
        preprocessing.update(vocabulary=encoder.vocabs_, mean=scaler.mean_.tolist(), scale=scaler.scale_.tolist())
    for part in data.values():
        shape = part["x"].shape
        part["x"] = torch.tensor(scaler.transform(part["x"].reshape(-1, shape[-1])).reshape(shape) * part["mask"][:, :, None], dtype=torch.float32)
        part["mask"] = torch.tensor(part["mask"], dtype=torch.bool)
        part["y"] = torch.tensor(part["y"])
        part["commander"] = torch.tensor(part["commander"])
    if unseen:
        print(f"Order types absent from training, ignored in evaluation: {dict(unseen)}")
    StructuredRecords.__getitem__.cache_clear()
    return data, labels, order_types


SC2_CLASSES = ["MOVE", "ATTACK", "HARVEST", "TRAIN", "BUILD", "RESEARCH", "MORPH", "EFFECT", "TRANSPORT"]  # sc2_prepare.CLASSES
ORDER_TO_SC2 = {  # Agreed mapping, planning/M1.md (2026-12-05).
    "scout_area": "MOVE", "withdraw": "MOVE", "return_to_base": "MOVE", "hold": "MOVE",
    "attack_objective": "ATTACK", "breach": "ATTACK", "defend_position": "ATTACK", "trade": "HARVEST",
    "build_unit": "TRAIN", "launch_uav": "TRAIN", "allocate_uav": "TRAIN", "build_structure": "BUILD", "build_work": "BUILD",
    "upgrade_uav_factory": "RESEARCH", "subsidize_birthrate": "RESEARCH", "lay_guns": "MORPH", "recover_guns": "MORPH",
    "fire_mission": "EFFECT", "board": "TRANSPORT", "unload": "TRANSPORT", "land": "TRANSPORT"}


def coarse_previous(y, mask, matrix):
    """[windows, steps, types] decisions -> previous step's decision in the shared 9 classes (step 0 = none)."""
    coarse = (y @ matrix).clamp(max=1.0)
    previous = torch.zeros_like(coarse)
    previous[:, 1:] = coarse[:, :-1]
    return previous * mask[..., None]


def add_coarse_previous(data, order_types):
    """Append the shared-vocabulary previous decision to our inputs, as the last len(SC2_CLASSES) columns."""
    unmapped = [name for name in order_types if name not in ORDER_TO_SC2]
    if unmapped:
        raise ValueError(f"Order types missing from ORDER_TO_SC2: {unmapped}")
    matrix = torch.zeros(len(order_types), len(SC2_CLASSES))
    for i, name in enumerate(order_types):
        matrix[i, SC2_CLASSES.index(ORDER_TO_SC2[name])] = 1.0
    for part in data.values():
        part["x"] = torch.cat([part["x"], coarse_previous(part["y"], part["mask"], matrix)], -1)


def load_sc2(path, holdout=0.05):
    """sc2_prepare.py npz -> train/dev tensors, split by replay; x = [standardised observation, previous coarse decision]."""
    raw = np.load(path)
    if list(raw["classes"]) != SC2_CLASSES:
        raise ValueError(f"{path} classes {list(raw['classes'])} != {SC2_CLASSES}")
    replays = np.unique(raw["replay"])
    held = set(np.random.default_rng(12345).permutation(replays)[:max(1, int(len(replays) * holdout))])
    is_dev = np.array([r in held for r in raw["replay"]])
    scaler = StandardScaler().fit(raw["x"][~is_dev].reshape(-1, raw["x"].shape[-1]))
    out = {}
    for name, rows in (("train", ~is_dev), ("dev", is_dev)):
        x, y = raw["x"][rows], torch.tensor(raw["y"][rows])
        mask = torch.ones(y.shape[:2], dtype=torch.bool)
        x = torch.tensor(scaler.transform(x.reshape(-1, x.shape[-1])).reshape(x.shape), dtype=torch.float32)
        out[name] = {"x": torch.cat([x, coarse_previous(y, mask, torch.eye(len(SC2_CLASSES)))], -1), "y": y, "mask": mask}
    print(f"SC2: {len(out['train']['y'])} train / {len(out['dev']['y'])} dev sequences ({len(held)} held-out replays)")
    return out


class PolicyTransformer(nn.Module):
    """Your transformer block, read out at every step, plus a learned commander embedding.
    coarse_dim > 0: the last coarse_dim input columns are the previous decision in the shared SC2 classes,
    with a projection shared by both domains; sc2_dim > 0 adds a StarCraft input projection and head."""
    def __init__(self, input_dim, num_commanders, num_order_types, max_steps, d_model=32, coarse_dim=0, sc2_dim=0):
        super().__init__()
        self.coarse_dim = coarse_dim
        self.input_projection = nn.Linear(input_dim - coarse_dim, d_model)
        self.coarse_projection = nn.Linear(coarse_dim, d_model) if coarse_dim else None
        self.sc2_projection = nn.Linear(sc2_dim, d_model) if sc2_dim else None
        self.sc2_head = nn.Linear(d_model, coarse_dim) if sc2_dim else None
        self.commander_embedding = nn.Embedding(num_commanders, d_model)
        self.position_embedding = nn.Parameter(torch.empty(1, max_steps, d_model))
        nn.init.normal_(self.position_embedding, std=0.02)
        layer = nn.TransformerEncoderLayer(d_model=d_model, nhead=4, dim_feedforward=2 * d_model, dropout=0.2,
                                           activation="gelu", batch_first=True)
        self.encoder = nn.TransformerEncoder(layer, num_layers=1)
        self.norm = nn.LayerNorm(d_model)
        self.head = nn.Linear(d_model, num_order_types)

    def forward(self, sequences, step_mask, commander=None, sc2=False):
        steps = sequences.shape[1]
        observed = sequences[..., :sequences.shape[-1] - self.coarse_dim]
        hidden = (self.sc2_projection if sc2 else self.input_projection)(observed) + self.position_embedding[:, :steps]
        if self.coarse_dim:
            hidden = hidden + self.coarse_projection(sequences[..., -self.coarse_dim:])
        if not sc2:
            hidden = hidden + self.commander_embedding(commander)[:, None]
        causal = torch.triu(torch.ones((steps, steps), dtype=torch.bool, device=sequences.device), diagonal=1)
        hidden = self.encoder(hidden, mask=causal, src_key_padding_mask=~step_mask)
        return (self.sc2_head if sc2 else self.head)(self.norm(hidden))  # [batch, steps, classes] logits


def policy_loss(logits, part, indices, weights, pos_weight=None):
    losses = nn.functional.binary_cross_entropy_with_logits(logits, part["y"][indices], reduction="none", pos_weight=pos_weight).mean(-1)
    step_weights = part["mask"][indices].float() * weights[:, None]
    return (losses * step_weights).sum() / step_weights.sum()


def rare_type_weights(part, cap=20.0):
    """Per-type negatives/positives over real training steps, capped so the rarest types don't swamp the loss."""
    steps = part["y"][part["mask"]]
    positives = steps.sum(0).clamp(min=1)
    return ((len(steps) - positives) / positives).clamp(1.0, cap)


def train_policy(data, commanders, order_types, epochs=10, batch_size=64, seed=0, use_pos_weight=False, pretrain_epochs=0,
                 sc2=None, sc2_epochs=0):
    """commanders: every embedding label (real, then scripted). pretrain_epochs > 0 first trains on data["pretrain"].
    sc2 (load_sc2 output; data built with add_coarse_previous): same model shape with or without sc2_epochs of pretraining."""
    torch.manual_seed(seed)
    torch.set_num_threads(4)
    train, dev = data["train"], data["dev"]
    if sc2 is not None and sc2["train"]["x"].shape[1] > train["x"].shape[1]:
        raise ValueError("SC2 sequences are longer than our windows; the position embedding would not cover them")
    coarse_dim, sc2_dim = (len(SC2_CLASSES), sc2["train"]["x"].shape[-1] - len(SC2_CLASSES)) if sc2 is not None else (0, 0)
    model = PolicyTransformer(train["x"].shape[-1], len(commanders), len(order_types), train["x"].shape[1],
                              coarse_dim=coarse_dim, sc2_dim=sc2_dim)
    optimizer = torch.optim.AdamW(model.parameters(), lr=0.001)
    generator = torch.Generator().manual_seed(seed)
    pos_weight = rare_type_weights(train) if use_pos_weight else None
    if pos_weight is not None:
        print("pos_weight:", {name: round(float(w), 1) for name, w in zip(order_types, pos_weight)})

    def one_epoch(part):
        weights = torch.tensor(run_weights(part["windows"]), dtype=torch.float32)
        model.train()
        for indices in torch.randperm(len(weights), generator=generator).split(batch_size):
            optimizer.zero_grad()
            loss = policy_loss(model(part["x"][indices], part["mask"][indices], part["commander"][indices]), part, indices, weights[indices], pos_weight)
            loss.backward()
            optimizer.step()
        return loss.item()

    if sc2_epochs:
        bce = nn.functional.binary_cross_entropy_with_logits
        sc2_dev = sc2["dev"]
        base_rate = sc2["train"]["y"].mean((0, 1)).clamp(1e-4, 1 - 1e-4)
        print(f"SC2 dev loss of the base rate: {bce(torch.logit(base_rate).expand_as(sc2_dev['y']), sc2_dev['y']).item():.4f}")
        for epoch in range(sc2_epochs):
            model.train()
            for indices in torch.randperm(len(sc2["train"]["y"]), generator=generator).split(batch_size):
                optimizer.zero_grad()
                part = sc2["train"]
                loss = bce(model(part["x"][indices], part["mask"][indices], sc2=True), part["y"][indices])
                loss.backward()
                optimizer.step()
            model.eval()
            with torch.no_grad():
                logits = model(sc2_dev["x"], sc2_dev["mask"], sc2=True)
            m = policy_metrics(torch.sigmoid(logits).reshape(-1, len(SC2_CLASSES)).numpy(), sc2_dev["y"].reshape(-1, len(SC2_CLASSES)).numpy(), SC2_CLASSES)
            print(f"SC2 pretrain epoch {epoch + 1}/{sc2_epochs}: dev loss {bce(logits, sc2_dev['y']).item():.4f}"
                  f"  micro F1 {m['micro_f1']:.3f}  macro F1 {m['macro_f1']:.3f}")
    if pretrain_epochs:
        # shortcut: fixed pretraining epochs, no held-out scripted groups; add one if pretraining overfits.
        print(f"Pretraining predictor on {len(data['pretrain']['windows'])} scripted windows")
        for epoch in range(pretrain_epochs):
            print(f"Pretrain epoch {epoch + 1}/{pretrain_epochs}: last batch loss {one_epoch(data['pretrain']):.4f}")
    dev_weights = torch.ones(len(dev["windows"]))
    best_loss, best_state = float("inf"), None
    for epoch in range(epochs):
        one_epoch(train)
        model.eval()
        with torch.no_grad():
            everything = torch.arange(len(dev_weights))
            dev_loss = policy_loss(model(dev["x"], dev["mask"], dev["commander"]), dev, everything, dev_weights, pos_weight).item()
        print(f"Epoch {epoch + 1}/{epochs}: development loss {dev_loss:.4f}")
        if dev_loss < best_loss:
            best_loss, best_state = dev_loss, copy.deepcopy(model.state_dict())
    model.load_state_dict(best_state)
    return model


def policy_metrics(probabilities, targets, order_types, thresholds=0.5):
    """Scores each window's LAST step (most context; with stride < window, each decision counts about once)."""
    predicted = probabilities >= thresholds
    actual = targets >= 0.5
    tp = (predicted & actual).sum(0)
    fp = (predicted & ~actual).sum(0)
    fn = (~predicted & actual).sum(0)
    f1 = np.where(tp + fp + fn > 0, 2 * tp / np.maximum(2 * tp + fp + fn, 1), 0.0)
    present = actual.sum(0) > 0
    clipped = probabilities.clip(1e-6, 1 - 1e-6)
    return {
        "n": int(len(targets)),
        "exact_set_match": float((predicted == actual).all(1).mean()),
        "micro_f1": float(2 * tp.sum() / max(2 * tp.sum() + fp.sum() + fn.sum(), 1)),
        "macro_f1": float(f1[present].mean()) if present.any() else 0.0,
        "log_loss": float(-(actual * np.log(clipped) + ~actual * np.log(1 - clipped)).mean()),
        "per_type_f1": {name: round(float(f1[i]), 4) for i, name in enumerate(order_types) if present[i]},
    }


def last_step(model, part):
    last = part["mask"].sum(1) - 1
    rows = torch.arange(len(last))
    model.eval()
    with torch.no_grad():
        probabilities = torch.sigmoid(model(part["x"], part["mask"], part["commander"]))[rows, last].numpy()
    return probabilities, part["y"][rows, last].numpy(), rows, last


def tune_thresholds(probabilities, targets):
    """Per order type, the cut-off with the best F1; 0.5 where the split has no positives."""
    grid = np.arange(0.05, 0.951, 0.05)
    best = np.full(targets.shape[1], 0.5)
    for k in range(targets.shape[1]):
        actual = targets[:, k] >= 0.5
        if actual.any():
            scores = [2 * (p & actual).sum() / max(p.sum() + actual.sum(), 1) for p in (probabilities[:, k][:, None] >= grid).T]
            best[k] = grid[int(np.argmax(scores))]
    return best


def evaluate_policy(model, data, commanders, order_types, split, thresholds=None):
    part, train = data[split], data["train"]
    probabilities, targets, rows, last = last_step(model, part)
    # Baseline 1: each commander's training rate for every order type.
    train_steps = train["mask"].numpy().astype(bool)
    rates = np.stack([train["y"].numpy()[(train["commander"].numpy() == c)[:, None] & train_steps].mean(0) for c in range(int(train["commander"].max()) + 1)])
    # Baseline 2: repeat the previous decision's order types.
    repeat = part["y"][rows, (last - 1).clamp(min=0)].numpy()
    tuned = {} if thresholds is None else {"model_tuned": policy_metrics(probabilities, targets, order_types, thresholds)}
    return {"model": policy_metrics(probabilities, targets, order_types), **tuned,
            "commander_rate": policy_metrics(rates[part["commander"].numpy()], targets, order_types),
            "repeat_last": policy_metrics(repeat, targets, order_types)}


def print_policy_results(scores):
    print("\n=== predictor (last step of each window) ===")
    for split, result in scores.items():
        for name, m in result.items():
            print(f"{split:4} {name:15} n={m['n']:5}  exact set {m['exact_set_match']:.3f}  micro F1 {m['micro_f1']:.3f}"
                  f"  macro F1 {m['macro_f1']:.3f}  log loss {m['log_loss']:.4f}")
        print(f"{split} per-type F1: model at 0.5 / model tuned / repeat-last:")
        for name, value in result["model"]["per_type_f1"].items():
            tuned = result.get("model_tuned", result["model"])["per_type_f1"].get(name, 0.0)
            print(f"  {name:22} {value:.3f}  {tuned:.3f}  {result['repeat_last']['per_type_f1'].get(name, 0.0):.3f}")


def plot_training_features(data, feature_columns, destination):
    import matplotlib
    matplotlib.use("Agg")  # Save PNGs without requiring a desktop/Tk installation.
    import matplotlib.pyplot as plt
    width = min(12, len(feature_columns))
    plt.figure(figsize=(12, 5))
    plt.boxplot(data["train"]["baseline"][:, :width])
    plt.xticks(np.arange(1, width + 1), feature_columns[:width], rotation=65, ha="right")
    plt.title(f"Standardized training features (first {width})")
    plt.ylabel("Standardized value")
    plt.tight_layout()
    plt.savefig(destination)
    plt.close()


def main():
    parser = argparse.ArgumentParser(description="Practice commander identification using the audited export and fixed matched-group split.")
    parser.add_argument("--dataset", type=Path, default=MAIN_EXPORT, help="Export folder containing dataset.json, baseline.csv and windows.jsonl")
    parser.add_argument("--plan", type=Path, default=MAIN_PLAN)
    parser.add_argument("--model", choices=["logistic", "transformer", "both", "predictor"], default="logistic")
    parser.add_argument("--epochs", type=int, default=10)
    parser.add_argument("--batch-size", type=int, default=64)
    parser.add_argument("--inspect", action="store_true", help="Show schema/partition counts without training")
    parser.add_argument("--evaluate-test", action="store_true", help="Use only once choices are fixed on development data")
    parser.add_argument("--plot", action="store_true", help="Save a boxplot of the first 12 standardized training features")
    parser.add_argument("--pretrain", type=Path, help="Scripted-only export (prepare_comparison --scripted-only); only its train groups are used")
    parser.add_argument("--sc2", type=Path, help="Predictor: sc2_prepare.py npz to pretrain on (shared encoder, own input/head)")
    parser.add_argument("--pretrain-epochs", type=int, default=5)
    parser.add_argument("--probe-epochs", type=int, default=3)
    parser.add_argument("--finetune-epochs", type=int, help="Fine-tuning epochs after pretraining (default: --epochs)")
    parser.add_argument("--pretrained-only", action="store_true", help="With --pretrain, skip the from-scratch transformer")
    parser.add_argument("--pos-weight", action="store_true", help="Predictor: up-weight positives of rare order types (neg/pos, capped at 20)")
    parser.add_argument("--save-model", action="store_true", help="Predictor: save weights beside --out")
    parser.add_argument("--train-groups", type=int, help="Learning curve: train on this many of the planned train groups (fixed nested subset)")
    parser.add_argument("--seeds", type=int, default=1, help="Repeat each transformer run with seeds 0..N-1")
    parser.add_argument("--out", type=Path, default=Path(__file__).resolve().parent / "commander-results.json")
    args = parser.parse_args()
    if min(args.epochs, args.batch_size, args.pretrain_epochs, args.probe_epochs, args.seeds) < 1:
        parser.error("epochs, batch-size and seeds must be positive")
    if args.pretrained_only and not (args.pretrain or args.sc2):
        parser.error("--pretrained-only needs --pretrain or --sc2")
    if args.sc2 and (args.pretrain or args.model != "predictor"):
        parser.error("--sc2 is for --model predictor, without --pretrain")
    if args.finetune_epochs is not None and args.finetune_epochs < 1:
        parser.error("finetune-epochs must be positive")
    try:
        dataset, splits = load_comparison(args.dataset, args.plan, inspect_only=args.inspect)
        if args.train_groups:
            # Whole groups only, fixed order, so smaller subsets are nested inside larger ones.
            groups = sorted({row["group"] for row in splits["train"]})
            if not 1 <= args.train_groups <= len(groups):
                parser.error(f"--train-groups must be 1..{len(groups)}")
            keep = set(np.random.default_rng(12345).permutation(groups)[:args.train_groups])
            splits["train"] = [row for row in splits["train"] if row["group"] in keep]
        summary = {name: {"windows": len(rows), "groups": len({row["group"] for row in rows}), "runs": len({row["run_id"] for row in rows}), "labels": dict(Counter(row["label"] for row in rows))} for name, rows in splits.items()}
        print(json.dumps({"training_eligible": dataset["training_eligible"], "partitions": summary}, indent=2))
        if args.inspect:
            return
        if args.model == "predictor":
            pretrain = None
            if args.pretrain:
                scripted, scripted_splits = load_comparison(args.pretrain, args.plan, exclude=())
                if any(not row["label"].startswith("scripted:") for row in scripted["windows"]):
                    raise ValueError("--pretrain needs a scripted-only export")
                pretrain = (scripted, scripted_splits["train"])  # Dev/test groups never enter pretraining.
            data, commanders, order_types = prepare_policy_inputs(dataset, splits, include_test=args.evaluate_test, pretrain=pretrain)
            print(f"Predicting {len(order_types)} order types: {order_types}")
            sc2 = None
            if args.sc2:
                add_coarse_previous(data, order_types)  # Both arms get the shared input, so only pretraining differs.
                sc2 = load_sc2(args.sc2)
            report = {"dataset": str(args.dataset.resolve()), "plan": str(args.plan.resolve()), "commanders": commanders,
                      "order_types": order_types, "partitions": summary, "sc2": str(args.sc2.resolve()) if args.sc2 else None, "models": {}}
            kinds = ["pretrained"] if args.pretrained_only else ["predictor", "pretrained"] if pretrain or sc2 else ["predictor"]
            for seed, kind in ((seed, kind) for seed in range(args.seeds) for kind in kinds):
                print(f"\n--- {kind} seed {seed} ---")
                pretraining = args.pretrain_epochs if kind == "pretrained" else 0
                model = train_policy(data, commanders, order_types, args.finetune_epochs or args.epochs if kind == "pretrained" else args.epochs,
                                     args.batch_size, seed, args.pos_weight, 0 if sc2 else pretraining, sc2, pretraining if sc2 else 0)
                # Thresholds come from dev only, so dev "model_tuned" is optimistic; test is the honest check.
                thresholds = tune_thresholds(*last_step(model, data["dev"])[:2])
                print("Per-type thresholds:", {name: round(float(t), 2) for name, t in zip(order_types, thresholds)})
                scores = {split: evaluate_policy(model, data, commanders, order_types, split, thresholds)
                          for split in (("dev", "test") if args.evaluate_test else ("dev",))}
                report["models"][f"{kind}-seed{seed}"] = scores
                print_policy_results(scores)
                if args.save_model:
                    path = args.out.with_suffix(f".{kind}-seed{seed}.pt")
                    torch.save({"state_dict": model.state_dict(), "commanders": commanders, "order_types": order_types,
                                "thresholds": thresholds.tolist()}, path)
                    print(f"Saved model {path}")
            print("\n=== mean over seeds (dev, last step) ===")
            for kind in kinds:
                for variant in ("model", "model_tuned"):
                    rows = [report["models"][f"{kind}-seed{s}"]["dev"][variant] for s in range(args.seeds)]
                    print(f"{kind:10} {variant:11} " + "  ".join(f"{m} {np.mean([r[m] for r in rows]):.3f}+/-{np.std([r[m] for r in rows]):.3f}"
                                                              for m in ("exact_set_match", "micro_f1", "macro_f1", "log_loss")))
            args.out.write_text(json.dumps(report, indent=2), encoding="utf-8")
            print(f"Saved {args.out}")
            return
        pretrain = None
        if args.pretrain:
            if args.model == "logistic":
                raise ValueError("--pretrain applies to the transformer; use --model transformer or both")
            scripted, scripted_splits = load_comparison(args.pretrain, args.plan, exclude=())
            meta = {path: json.loads((Path(path) / "dataset.json").read_text(encoding="utf-8")) for path in (args.pretrain, args.dataset)}
            if not meta[args.pretrain].get("scripted_only") or any(not row["label"].startswith("scripted:") for row in scripted["windows"]):
                raise ValueError("--pretrain needs a scripted-only export")
            if meta[args.pretrain]["window"] != meta[args.dataset]["window"]:
                raise ValueError("Pretraining and target exports must use the same window length")
            pretrain = (scripted, scripted_splits["train"])  # Dev/test groups never enter pretraining.
        data, classes, _, _ = prepare_inputs(dataset, splits, include_test=args.evaluate_test, structured=args.model != "logistic", pretrain=pretrain)
        args.out.parent.mkdir(parents=True, exist_ok=True)
        if args.plot:
            plot_training_features(data, dataset["feature_columns"], args.out.with_suffix(".normalized.png"))
        majority = np.bincount(data["train"]["y"], weights=run_weights(data["train"]["windows"]), minlength=len(classes)).argmax()
        report = {"dataset": str(args.dataset.resolve()), "plan": str(args.plan.resolve()), "classes": classes, "partitions": summary, "models": {}}
        runs = [("logistic", 0)] if args.model in ("logistic", "both") else []
        if args.model != "logistic":
            runs += [(kind, seed) for seed in range(args.seeds) for kind in (["pretrained"] if pretrain and args.pretrained_only else ["transformer", "pretrained"] if pretrain else ["transformer"])]
        for kind, seed in runs:
            name = kind if kind == "logistic" or (args.seeds == 1 and not pretrain) else f"{kind}-seed{seed}"
            print(f"\n--- training {name} ---")
            if kind == "logistic":
                model = train_basic_logistic_regression(data)
            elif kind == "transformer":
                model = train_small_transformer(data, classes, args.epochs, args.batch_size, seed)
            else:
                model = train_pretrained_transformer(data, classes, args.pretrain_epochs, args.probe_epochs, args.finetune_epochs or args.epochs, args.batch_size, seed)
            scores = {}
            for split in ("dev", "test") if args.evaluate_test else ("dev",):
                part = data[split]
                if kind == "logistic":
                    probabilities = model.predict_proba(part["baseline"])
                else:
                    model.eval()
                    with torch.no_grad():
                        probabilities = torch.softmax(model(part["sequence"], part["mask"]), dim=-1).numpy()
                baseline_probs = np.zeros((len(part["y"]), len(classes)))
                baseline_probs[:, majority] = 1.0
                scores[split] = {"model": evaluate(probabilities, part, classes), "majority_baseline": evaluate(baseline_probs, part, classes)}
            report["models"][name] = scores
            print_results(name, scores, classes)
        families = Counter(kind for kind, _ in runs)
        if any(count > 1 for count in families.values()) or pretrain:
            print("\n=== mean over seeds (dev balanced accuracy) ===")
            for kind in families:
                keys = [k for k in report["models"] if k == kind or k.startswith(kind + "-seed")]
                for level in ("window", "run"):
                    values = [report["models"][k]["dev"]["model"][level]["balanced_accuracy"] for k in keys]
                    print(f"{kind:12} {level:6} {np.mean(values):.3f} +/- {np.std(values):.3f}  (n={len(values)})")
        args.out.parent.mkdir(parents=True, exist_ok=True)
        args.out.write_text(json.dumps(report, indent=2), encoding="utf-8")
        print(f"Saved {args.out}; classes are in confusion-matrix row/column order.")
    except (OSError, ValueError, KeyError) as error:
        parser.error(str(error))


if __name__ == "__main__":
    main()


# Exploratory structured-order trial

December 12, 2026. User requested a trial predicting action types together with
acting units, targets and parameters using existing recordings. The trial is
complete. **The transformer does not beat reply persistence on detailed commands.**
These are checkpoint-selected development results, not held-out test estimates.

## Scope and data

Predict `scout_area`, `attack_objective` and `defend_position` for each current own
unit, or no new command of these types. Select targets from current legal offers,
with a special coordinate-target option and a coordinate regression head. Predict
optional route, priority, stance and withdrawal setting. Withdrawal settings are
categorical values observed in training, not arbitrary numeric regression.

All supervision comes from the original E2 training/development partitions:

| Partition | Groups | Runs | Windows | Unit slots | Positive unit assignments | Coordinate assignments |
|---|---:|---:|---:|---:|---:|---:|
| Training | 20 | 148 | 3,594 | 173,083 | 10,396 | 2,408 |
| Development | 6 | 45 | 1,155 | 55,776 | 3,738 | 249 |

These windows and unit assignments overlap and are not independent observations.
All target units, target candidates and parameter labels in this selected slice
were representable, with no duplicate or missing unit assignments. Multi-unit
orders are expanded into unit assignments; original grouping/order is not learned.
Other action types, such as recruitment and artillery fire missions, are excluded.
The zero action means no new command in this three-type slice, not a `hold` order.

The data loader verifies the original train/dev compressed-record hashes against
the sealed freeze. It never opens original or added test recordings. Target/role
vocabularies for new heads are training-only; context uses frozen E2 vocabulary
and scalers. Inputs use 12 causal policy steps: earlier completed orders plus
current observation, excluding current reply orders. Entity IDs are joins/output
references; their spelling is not learned as an input feature. Model names,
developer countries and post-response outcomes are excluded from inputs.

## Fixed training trial

One scratch seed (0), 20 epochs, batch size 24, AdamW lr=.001, weight decay=.01.
One causal transformer layer, dimension 32, four attention heads, FFN 64, dropout
.2; shared per-unit heads, dynamic target pointer, sigmoid coordinate head.
Equal-run-weighted loss combines unit-action CE, positive target CE, categorical
parameter CE and coordinate smooth L1. Minimum development loss selected epoch
8. No hyperparameter search or extra training run followed the result.

Plan was saved before training in
`outputs/e2-structured-orders-20261212/plan.json`. The source hash in that plan
identifies preparation-time code; `results.json` records the completed training
implementation hash, dataset hash and checkpoint hash. Training ran locally on
CPU; no API calls, new collection or EC2 restart.

## Development results

Assignment micro F1 pools development unit assignments. A correct action requires
the correct friendly unit and command type. Target F1 also requires the named
target or a coordinate within the prespecified 50 map-unit tolerance. Full F1
additionally requires all four optional parameter values, including omitted values.

| Measure | Transformer | Repeat previous reply |
|---|---:|---:|
| Unit + action F1 | 67.81% | 63.76% |
| Unit + action + target F1 | 45.59% | 62.00% |
| Full assignment F1, including parameters | 14.61% | 60.13% |
| Full assignment F1 averaged equally across runs | 3.20% | 25.51% |
| Whole-window complete match, nonempty movement replies | 1.76% | 32.81% |

The persistence baseline repeats the immediately previous successful reply and
filters assignments that no longer match current offered units/type/targets.
Many commanders repeat detailed orders; the baseline preserves these details.
The transformer's small pooled action F1 gain does not persist under equal-run
averaging: action F1 is 20.82% versus persistence 32.16%. Results vary greatly
across the six development groups; do not claim a general improvement.

With the true action supplied to the corresponding detail head, transformer
named-target accuracy is 54.80%. Coordinate mean error is **454.01 map units**;
only **2.41%** of the 249 coordinate assignments fall within 50 map units. These
are conditional component diagnostics, not complete-command success rates.
Conditional parameter accuracy: route 74.29%, priority 75.63%, stance 88.63%,
withdrawal setting 49.87%.

Empty replies inflate complete-window accuracy: issuing no supported orders
matches 55.67% of development windows, versus 54.55% for the transformer and
57.75% for persistence. Positive-command F1 and nonempty-window results are more
informative. No significance test was performed on these development results.

## Verification and artifacts

Acceptance passed: train a model, compare baselines on development data, expose
coverage/failure modes and preserve the held-out test set. The model's weak
detailed-command results are a research finding, not a successful deployment gate.

- Three new focused checks in `tests/test_classifier_comparison.py` pass: current
  reply/provenance blindness and own-ID renaming; legal unit/action/target pairing
  and malformed coordinates; scoring penalties for wrong targets, parameters and
  distant coordinates.
- Training-time checks pass: target-candidate and own-unit permutation
  equivariance, finite training loss and checkpoint state restoration.
- Post-training recheck: all **278** original frozen source/artifact files unchanged.
- `git diff --check` passes for the predictor and focused tests. No game/world UI
  integration, live inference, full regression or reserved-test evaluation performed.

Implementation: `tools/classifier_data/structured_orders.py`.
Run artifacts: `outputs/e2-structured-orders-20261212/`: `coverage.json`,
`dataset.json`, derived `dataset.pt`, `plan.json`, selected `model.pt`,
`results.json`, `development-predictions.jsonl`, `final-verification.json`.
Predicted orders are examples for inspection, not commands submitted to the game.
Target masks enforce offered unit/type/named-target combinations; coordinate
bounds are enforced by the output head. Reachability, parameter applicability,
cross-order constraints and game execution remain unvalidated.

Commands actually run:

```powershell
.venv/Scripts/python.exe tools/classifier_data/structured_orders.py audit
.venv/Scripts/python.exe tools/classifier_data/structured_orders.py prepare
.venv/Scripts/python.exe tools/classifier_data/structured_orders.py train
.venv/Scripts/python.exe tests/test_classifier_comparison.py StructuredOrderTests
```

The audit initially encountered a Counter dictionary-iteration error, corrected
before preparation/training; its successful rerun is the saved coverage report.
The completed experiment refuses to overwrite its plan/results/checkpoint.

## Next action

Resume the frozen E2 evaluation/integration work in
[the research handoff](experiment-2-integration-training.md). If extending detailed
prediction, make a separate development-only persistence-plus-learned-edits trial
and reassess coordinates before spending the reserved test set. Keep this trial
separate from the prespecified country/next-order-type comparisons.

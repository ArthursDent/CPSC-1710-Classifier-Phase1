# Experiment 1 and Experiment 2 Google Colab playground

Prepared December 12, 2026. The combined notebook and E1 export are in
`outputs/commander-colab-playground-20261212/`; the original E2 package remains in
`outputs/e2-colab-playground-20261212/`. **560 recordings total: E1 256; E2 304.**
The user explicitly requested both experiments as separate selectable datasets.

**Later evaluation status:** the subsequent authorized
[E1 → E2 transfer comparison](experiment-2-transfer-learning.md) scored E2 reserved
test data after checkpoint sealing. Statements below about unscored test data
describe the export stage. Future tuning against those scores is exploratory.

Ready-to-upload files:

- [Combined Colab notebook](../outputs/commander-colab-playground-20261212/Commander_Transformer_Playground.ipynb)
- [E1 train/dev tensors — 9.7 MB](../outputs/commander-colab-playground-20261212/e1_playground_train_dev.zip)
- [E2 train/dev tensors — 8.1 MB](../outputs/commander-colab-playground-20261212/e2_playground_train_dev.zip)
- [E1 historical test tensors — 2.6 MB](../outputs/commander-colab-playground-20261212/e1_reserved_test.zip)
- [E2 reserved test tensors — 4.3 MB](../outputs/commander-colab-playground-20261212/e2_reserved_test.zip)
- [All 256 cleaned E1 recordings — 206 MB](../outputs/commander-colab-playground-20261212/e1_all_recordings.zip)
- [All 304 cleaned E2 recordings — 408 MB](../outputs/e2-colab-playground-20261212/e2_all_recordings.zip)

Only the notebook and the two small train/dev ZIPs are needed to start.

## Upload and open

1. In Google Drive, create a folder named `ModernDroneRTS_E2`.
2. Upload `Commander_Transformer_Playground.ipynb`, `e1_playground_train_dev.zip`
   and `e2_playground_train_dev.zip`. Upload `e1_reserved_test.zip`,
   `e2_reserved_test.zip`, `e1_all_recordings.zip` and `e2_all_recordings.zip` too
   if you want all data available. The E2 all-recordings ZIP is in the original E2
   export directory. Keep ZIP names unchanged; no manual extraction is needed for
   tensor packages.
3. Open the notebook in Google Colab (or use Colab's File → Upload notebook).
   Choose Runtime → Change runtime type → a GPU when available. CPU works too.
4. Choose `COHORT = "E1"` or `"E2"`, then run cells in order. The first cell mounts
   Drive and extracts/validates that cohort's package on the runtime's local disk.
   Approve Google's Drive connection prompt. If the folder differs, edit
   `DRIVE_FOLDER`. To switch cohorts, change the selector and rerun from the top.
5. Choose the task and set layers, width, heads, dropout, epochs, batch size, seed
   and learning rate. The layer count must be at least one and width divisible by
   attention heads. Every training call starts with fresh weights and optimizer.
6. Use the reset cell, then the depth-comparison cell (`DEPTHS = [1, 3]`). Edit
   the actual model classes in the notebook for larger architecture changes.
   Configurations, loss curves, best checkpoints, predictions and metrics are saved
   under `ModernDroneRTS_E2/runs/e1/` or `runs/e2/`. With direct upload instead of Drive, download
   the results before the temporary runtime ends.

No Drive upload or hosted Colab execution was performed by the agent. These are
local, ready-to-upload artifacts. There is no usable Google Drive upload connector
in this session. Drive authorization happens interactively in the notebook.

Official setup references: [Colab Drive I/O](https://colab.research.google.com/notebooks/io.ipynb)
and [Colab FAQ](https://research.google.com/colaboratory/faq.html).

## What is exported

- `e1_playground_train_dev.zip` and `e2_playground_train_dev.zip`: safe NumPy arrays (`allow_pickle=False`), JSON
  window metadata and labels, a compact human-readable record, portable training
  helpers, editable notebook and SHA-256 integrity manifest. No game checkout,
  Python environment, paid assets, API credentials or helper logs are needed.
- `e1_reserved_test.zip` and `e2_reserved_test.zip`: separately packaged test windows,
  using exactly the same training-derived features/vocabularies. Loading is off
  by default. Turn on `ENABLE_RESERVED_TEST` only when ready to evaluate a chosen
  model. Its notebook evaluator gives exploratory available-run metrics, not the
  prespecified complete-group country-conditioning comparisons/significance tests.
  E1's historical six-group test was already examined; E2 includes the six original
  plus six added groups and its performance remains unscored during export.
- `e1_all_recordings.zip` and `e2_all_recordings.zip`: cleaned successful decision sequences for **all 560
  runs**, including short/empty sequences that cannot provide a 12-step training
  window. `index.json` records original partition, scenario group, model, developer
  country, side, technical termination and source hashes. Each recording is a
  JSON list compressed with gzip. Failed/provider/schema rows remain excluded by
  the existing audited rule; this archive is not a copy of raw provider logs.

The original E2 assignments remain 160 training runs, 48 development runs,
96 test runs. E1 remains 160 training, 48 development and 48 historical test runs.
Tensor windows exist only where chronology/coverage rules pass.
The train/dev tensor split uses the original 20 training groups. The six original
development groups are divided into validation (`e2-F-07`, `e2-O-08`, `e2-T-08`)
and playground test (`e2-F-08`, `e2-O-09`, `e2-T-09`). Both are exploratory and were
previously inspected. Original reserved groups and all six added groups remain
separate; the raw archive still preserves their original labels.

E2 model roster: GPT-OSS 20B, Gemma 3 27B IT, GLM 5.3 Flash and DeepSeek V4.1 Flash
1017. E1 uses MiniMax M3.1 Flash in place of Gemma. Country labels refer to developers
(US/China). E1 has one US and three Chinese models; E2 has two of each. Kimi/Nemotron suitability
diagnostics are not final evaluation data and are not included.

## Tasks and interpretation

Portable-window counts (not independent sample counts):

| Cohort | Training | Validation | Playground test | Original test |
|---|---:|---:|---:|---:|
| E1 | 4,214 | 578 | 700 | 1,385 |
| E2 | 3,594 | 528 | 627 | 2,379 |

E1 has 154/23/24/48 usable runs in those four subsets. E2 has
148/22/23/92. All 256 + 304 source runs remain in the raw archives even when
there is insufficient consecutive history to construct these windows.

The notebook supports `model_identity`, `country`, `next_order_types` and
`structured_orders`. Classifiers see 12 strictly preceding completed decisions;
predictors see 11 completed decisions plus the current request, without current
reply orders. The structured model predicts per-unit scout/attack/defend actions,
named or coordinate targets, route, priority, stance and withdrawal setting. Full
order grouping, other action types and game execution remain outside that model.

All tasks have a baseline: training majority for classification, previous reply's
type set for next-order types, and previous detailed assignments filtered to
current legal offers for structured orders. Coordinate success uses a fixed
50-map-unit tolerance. Model identity cannot identify an unseen model as a new
class; a country classifier can assign a trained country label to unseen models
when suitable recordings become available.

Repeated architecture comparisons should use the playground data. After fitting
on all available data, no independent E2 holdout remains; new recordings would be
needed for an independent test. Keep scenario/seed groups together when defining
new splits. Windows from a run overlap and are not independent statistical units.

E1 and E2 retain separate vocabularies and scalers. The E1 adapter recovers public
map bounds from `observation.spatial.bounds` when the older format omits
`map_bounds`, and does not invent legal coordinate offers. Missing targets remain
unrepresentable and count as misses in detailed prediction. E1 uses its saved
training-only policy preprocessing and a new training-only classifier normalizer;
no historical model checkpoint is silently reused.

## Reproduction and verification

Export command:

```powershell
.venv/Scripts/python.exe tools/classifier_data/export_colab.py build
.venv/Scripts/python.exe tools/classifier_data/export_e1_colab.py
```

The exporter refuses to overwrite the completed directory, verifies frozen inputs
and derived dataset provenance, and computes labels/features without training or
scoring the reserved test data. A completed export receipt lists sizes, hashes,
split counts and raw-recording count. The three portable datasets use no pickle.

Local notebook checks execute the actual notebook code cells in smoke mode for
each task, two training batches per run, one epoch, with 1-layer/1-layer/3-layer
models. They check new weights/optimizer state, reproducible initialization,
different deeper-model initialization, on-disk checkpoint reload, all export hashes
and all raw recording entries for each checked cohort. They leave reserved evaluation disabled.
CPU execution tests notebook logic; GPU/Drive authentication and hosted Colab
execution require the user's runtime and are not claimed as verified.

Completed verification: **nine notebook smoke executions pass**: all four tasks
on the original E2 notebook, all four on the combined notebook with E1 selected,
and the combined notebook with E2 structured orders selected. Each executes
one-layer, fresh one-layer and three-layer models, reset checks and checkpoint
reloads. All archive hashes and recording counts pass. No reserved-test model
performance was computed; smoke scores are implementation checks only.

Next action: upload the notebook and archives, run one complete Colab trial, then
compare the saved baseline and transformer metrics before changing architecture.

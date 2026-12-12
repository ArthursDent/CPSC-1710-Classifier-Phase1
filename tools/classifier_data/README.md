# Commander classifier data

## Live Commander duel display

Model duels now start one local background Python worker for both sides. The corner
cards hide actual helper names and show **Waiting for identification** until each
side has 12 consecutive successful replies. The latest 12 are classified again as
new decisions arrive; a changed identity discards predictions based on the old one.
The percentage is an uncalibrated score and the guess **can be wrong**. A single
window was chosen by the user on December 8 so identification appears sooner,
replacing a two-window agreement check. Failures or missing decisions clear
identification and restart the 12-reply history. Scripted spectator matches retain
their existing cards.

After identification, the box underneath predicts the next reply's **set of order
types**, using earlier decisions and the same request-time observation the commander
receives. The predictor's commander embedding uses the **inferred identity**.
Actual configured models, annotations, execution outcomes, costs, latency and run
IDs are excluded from network inputs. Entity IDs remain only for spatial joins.
A green flash means the complete order-type set matched (duplicates and order do
not matter; empty sets can match). Parameters and targets are not predicted.
Late, undisplayed and failed predictions are unscored. Saves retain history and
identification but cancel pending inference;
restarting clears both sides. Development saves are version 140 (no migration).

The game uses `assets/commander_networks/` and the existing local PyTorch venv at
`outputs/neural-practice-adaptation-20261205/venv/Scripts/python.exe`. Set
`DRONE_CLASSIFIER_PYTHON` to another Python executable with the same dependencies
if needed. No classifier server, API key or paid calls are required. A missing
runtime/checkpoint produces a visible unavailable message and the duel continues.

`identity.pt` is the frozen scratch seed-0 identity checkpoint from the December 7
experiment; its training-only vocabulary and saved normalizer are in `identity.json`.
`policy.pt` reproduces the earlier scratch seed-0, 30-epoch, batch-size-64 predictor
(no positive weighting). Selection uses lowest dev loss and dev-derived per-type
thresholds, as before. Reproduction was user-approved on December 8; no test rows
were used for fitting, selection or tuning. Settings, hash and dev results are in
`policy-provenance.json`. Both networks were trained on v13; current v16 duels,
new order types and model-versus-model opponents are outside the original validation.
Treat this as a live demonstration, not a new accuracy result. Unknown commanders
are assigned one of the four trained identities; there is no validated unknown class.

To reproduce the bundle locally (training takes several minutes):

```powershell
& './outputs/neural-practice-adaptation-20261205/venv/Scripts/python.exe' tools/classifier_data/prepare_live.py --policy
```

Without `--policy`, only the frozen identity bundle is repackaged. No retraining
occurs when starting a duel. Worker session files live under `outputs/live-classifier/`
and are removed on normal shutdown.

## Does model identity improve prediction? (2026-12-11)

The exploratory Experiment 1 ablation found no clear improvement in next-order-set accuracy from adding model identity. On the same 1,385 eligible test windows (48 runs / six matched groups), exact-set accuracy without / with true / with inferred identity was **15.81% / 16.03% / 16.10% for logistic**, and **27.17% / 27.08% / 26.50% for the transformer** (three paired seeds). Every identity-versus-none exact-set and micro-F1 95% matched-group bootstrap interval included zero. Frozen classifier accuracy on strictly preceding decisions was 91.48%.

Both architectures were fitted with and without identity. The inferred arm substitutes the frozen classifier guess into the true-identity-trained predictor at evaluation, as in deployment; it does not train on in-sample classifier guesses. Classifier history is 12 completed decisions, while predictor history is 11 completed decisions plus the current observation. All arms exclude the same 48 warm-up test windows. Training uses the original full train partition. Logistic retains final-step supervision; transformer retains every-valid-step supervision, 30 epochs, batch size 64, seeds 0/1/2 and lowest-dev-loss selection. Optional per-type F1 cutoffs use eligible dev windows only. The historical test was already examined; six test groups limit inference, and results do not validate current gameplay or unseen models.

Evidence and all fixed-cutoff/development-tuned metrics: [report](../../outputs/identity-ablation-20261211/report.md), `results.json`, `audit.json`, saved probabilities, histories and fitted models in the same directory. Audit recomputed scores and checked target exclusion, identity blindness, paired initialization and classifier provenance. Experiment 2 and live bundles were untouched; no API calls or new collection.

Reproduce into a **fresh** output directory using `outputs/neural-practice-adaptation-20261205/venv/Scripts/python.exe`:

```powershell
$python = './outputs/neural-practice-adaptation-20261205/venv/Scripts/python.exe'
& $python experiments/neural-network-practice/identity_ablation.py --out outputs/identity-ablation-new
& $python experiments/neural-network-practice/audit_identity_ablation.py --out outputs/identity-ablation-new
```

## Logistic next-decision baseline (2026-12-10)

`experiments/neural-network-practice/logistic_predictor.py` fits independent L2 logistic classifiers for the original predictor's 21 order types. It reuses the original 12-step causal policy inputs, training-only encoding/scaling, matched-group partitions and run weights. History is flattened at fixed positions; recorded commander identity is a one-hot input. C=1, liblinear, max_iter=1000, no class weighting or regularization search. A type constant in final-step training targets uses its constant probability. The baseline trains on each window's final target; the transformer trained at every valid step, so this is not a controlled architecture-only ablation.

On 1,433 historical test windows (48 runs / six groups), default 0.5 cutoffs give logistic exact-set 15.77%, micro F1 51.33%, macro F1 24.60%. Development-only F1 cutoffs give 12.35%, 54.32%, 24.85%. Original transformer three-seed means are respectively 27.10% / 58.73% / 21.23% at 0.5 and 15.82% / 58.73% / 32.40% with development cutoffs. Repeat-last gives 19.12% / 55.23% / 32.17%. The test set had already been examined: treat this additional comparison as exploratory. Offline identity conditioning is recorded true identity, not inferred live identity.

Evidence: `outputs/logistic-next-decision-20261210/` contains `protocol.json`, `results.json`, fitted coefficients, training preprocessing, development/test probabilities and targets, and an audit. Checks cover target-order perturbation invariance, original partition/action-label alignment, exact reproduction of repeat-last metrics, and recomputation of scores from saved predictions. No new recordings, API calls, transformer retraining or live-network changes.

## StarCraft pretraining for commander classification

`experiments/neural-network-practice/sc2_classifier.py` runs a paired experiment
on the unchanged `SmallTransformerClassifier`: scratch versus auxiliary
StarCraft action pretraining, followed by commander-identity fine-tuning.
Use the existing PyTorch environment:

```powershell
& './outputs/neural-practice-adaptation-20261205/venv/Scripts/python.exe' -u experiments/neural-network-practice/sc2_classifier.py --out outputs/sc2-classifier-new
```

Defaults are the prepared 20,000-scenario SC2 slice, five pretraining epochs,
ten identity-training epochs, three paired seeds, and the 12-decision Main
export's fixed train/dev split. Test rows are excluded. Source replay splits
and source normalization reuse `load_sc2`; target scaling and feature vocabulary
use training groups only. The auxiliary task has source-specific input/output
layers. Encoder, normalization and the first nine learned positions transfer.
The target projection, identity head and CLS token retain their initial values
until fine-tuning. Both arms share initialization, fine-tuning dropout seeds
and minibatch order, and start fine-tuning with a fresh AdamW optimizer.

The script saves per-seed classifier checkpoints, target scaler statistics,
source hashes, source learning curves, dev metrics, logistic/majority baselines
and three-seed summaries. Lowest dev cross-entropy selects each identity
checkpoint. Results are exploratory because dev has been used before. A gain
here would require fresh held-out runs for confirmation. This experiment is
distinct from the earlier SC2 decision-predictor experiment.

First classifier experiment (2026-12-07), `outputs/sc2-classifier-20261207/`:

| Classifier | Dev window balanced accuracy | Dev whole-run balanced accuracy |
| --- | ---: | ---: |
| Majority baseline | 25.0% | 25.0% |
| Logistic baseline | 88.6% | 95.8% |
| Transformer from scratch, three-seed mean | 86.2% | 96.5% |
| StarCraft pretrained, three-seed mean | 88.5% | 96.5% |

Window balanced accuracy improves by 2.3 percentage points against the paired
scratch arm, with no change in run balanced accuracy. Window results per seed,
scratch / pretrained: 0.8682 / 0.8752, 0.8550 / 0.8877, 0.8629 / 0.8915.
Population SD across seeds: 0.0054 scratch, 0.0070 pretrained. Pretraining does
not beat the logistic baseline on this dev window metric. Source dev BCE falls
to 0.1241-0.1244 versus 0.2046 for base-rate predictions. Source split: 37,964
train and 2,036 dev sequences with 96 replay IDs held out. Target split: 4,373
train windows in 159 runs / 20 groups and 1,326 dev windows in 48 runs / six
groups. No test evaluation, API calls or downloads. The updated single-slide
PowerPoint is `outputs/sc2-classifier-results-slide/deliverable/sc2-classifier-results.pptx`.

At the user's request, the six frozen checkpoints were subsequently evaluated
on the existing test split, without retraining, changing checkpoint selection
or fitting any preprocessing to test data. Reproduce with:

```powershell
& './outputs/neural-practice-adaptation-20261205/venv/Scripts/python.exe' -u experiments/neural-network-practice/evaluate_sc2_classifier.py --out outputs/sc2-classifier-20261207/test-results-new.json
```

The evaluator reconstructs the feature vocabulary from training decisions and
uses saved scaler statistics. It checks training source hashes and verifies
that each checkpoint's bytes remain unchanged. The original dev report is
preserved. Report: `outputs/sc2-classifier-20261207/test-results.json`.

| Classifier | Test window balanced accuracy | Test whole-run balanced accuracy |
| --- | ---: | ---: |
| Majority baseline | 25.0% | 25.0% |
| Logistic baseline, original saved evaluation | 88.1% | 91.7% |
| Transformer from scratch, three-seed mean | 90.8% | 94.4% |
| StarCraft pretrained, three-seed mean | 91.2% | 93.8% |

Test cohort: 1,433 windows / 48 runs / six matched groups. Scratch/pretrained
window balanced accuracy by seed: 0.9022/0.9265, 0.9105/0.9072, 0.9118/0.9037.
The mean window gain is **0.43 percentage points**, but only one of three seeds
improves. Mean run balanced accuracy decreases **0.69 percentage points**.
Window population SD across seeds is 0.0043 scratch / 0.0100 pretrained.
There is no consistent test benefit from pretraining in this comparison. This
test split was already spent in the earlier project, so these are follow-up
results rather than a fresh held-out confirmation. The existing results slide
still displays the original dev comparison.

## Quick China / US developer comparison

`compare_origins.py` fits a binary L2 logistic classifier on the existing
six-decision mean-feature export. This is an exploratory comparison of the
sampled model developers: DeepSeek, GLM (Z.ai) and MiniMax versus OpenAI GPT-OSS.
It groups by model developer, independent of the inference host. It does not
establish a general difference between Chinese and US models: GPT-OSS-20B is
the only US model in this collection, and model families recur in train/dev.

Run with the existing NumPy/Pillow Python environment, using a new output folder:

```powershell
python tools/classifier_data/compare_origins.py --out outputs/origin-comparison-new
```

The script uses the frozen plan's 20 train groups and six dev groups, refuses
cross-partition group/run/sample leakage and mismatched feature rows, fits the
scaler on training data only, and excludes the spent test partition. No API
calls or new data collection occur. Training gives equal weight to each origin,
then each model within an origin, then each run within a model. It reuses the
existing NumPy logistic baseline's fixed settings rather than tuning on dev.

Output: `results.json` with window/run metrics, majority baseline and per-model
breakdowns, plus `classifier.npz` containing `W`, `b`, `mean`, `std`, ordered
`feature_columns` and `classes`. To predict on another compatible baseline row,
select those feature columns in order, compute `(x - mean) / std`, and call
`predict_softmax_linear(x_scaled, W, b)` from `validate_classifiers.py`.
Unknown models require an explicitly reviewed origin mapping before training.

First exploratory run (2026-12-07), `outputs/origin-comparison-20261207/`:
4,693 training windows across 160 runs; 1,422 dev windows across 48 runs in six
matched groups. Dev balanced accuracy: **0.9401 window / 0.9861 run**, versus
**0.5000 / 0.5000** majority. Ordinary run accuracy is **47/48 (0.9792)**.
Dev window accuracy by source model: DeepSeek **0.9923**, MiniMax **1.0000**,
GPT-OSS **0.9215**, GLM **0.8889**. One GLM run was classified US.
Overlapping windows are correlated. These previously used dev groups support
exploration only; confirmation needs fresh held-out runs and more US families.

Prepare matched data for four separate commander-identification classifiers
(`dataset.json:models` numbers them):

| # | Model | Input for a shared decision window |
| --- | --- | --- |
| 1 | Logistic regression baseline | Mean of numeric situation and order features (`baseline.csv`) |
| 2 | Structured model with causal self-attention | Ordered situation, legal choices, and chosen-order records; elapsed times |
| 3 | CNN with order parameters | `samples/*-params.png` (spatial parameters drawn) plus the exact `params.csv` vector, joined before the classifier head; combine frame probabilities over the window |
| 4 | CNN, image only | `samples/*.png`: chosen-order overlays and order-type counts, no parameters; combine frame probabilities over the window |

Model 3 sees the same order numbers as model 1, so it is a hybrid. Model 4 keeps the
image-only question ("does seeing the battlefield help?") clean.

Model 3's image adds, over model 4's: route bends (north/south lane through a point offset
20% of the home-objective span), end markers by strike priority, fire-mission discs sized by
the firing unit's blast radius with ring width = salvos (max 5), UAV launch rings sized by
airframe and coloured by role, and withdraw-threshold rings around ordered units.
`params.csv` holds the build_dataset order columns (`dataset.json:param_columns`) plus
`trade_quantity`, `launch_size_*` and `lay_guns_automatic`. Fit its scaler on training groups only.

`--review-only` also labels scripted commanders (`scripted:<personality>`) so scripted
stand-in recordings can exercise the pipeline; those exports stay `training_eligible: false`.

These compare complete approaches, including representations and access to temporal
structure. They do not isolate architecture as the only experimental difference.
Logistic regression is a classification baseline; ordinary least-squares regression
is not the intended model. Also report the majority-class baseline.

## Export

Requires Python and Pillow (available in the bundled Codex Python runtime).
Select recording folders explicitly, after reviewing collection quality and choosing
the latest recording for each planned match. Do not select archived originals and
their replacements together. No APIs or running game are required.

```
python tools/classifier_data/prepare_comparison.py --matches data/matches --match-id MATCH_A --match-id MATCH_B --window 6 --stride 3 --out outputs/comparison-v2
```

The output folder must be new or empty. Sources must have `manifest.json` and
nonempty `decisions.jsonl`; missing sources fail instead of silently yielding an
apparently complete experiment. Malformed JSON also fails. Mock requests, API
failures, unlabelled/scripted decisions, pilot folders, and replays are excluded
or refused. Real empty-order decisions are retained.

For explicit pilot pipeline inspection, add `--review-only`. This permits pilot
sources while retaining chronology, fingerprint, spatial and prompt checks and
failure/mock exclusions. `dataset.json` then marks `review_only: true` and
`training_eligible: false`. Do not train on these inspection exports. The default
still rejects pilots by folder prefix or manifest flag.

When a source has `recording-status.json`, ordinary exports also require
`recording_status: complete`. The numeric dataset builder skips pilot manifests
and non-complete statuses too. Inspection mode may read a valid interrupted
recording, but it still refuses malformed JSON and marks the result ineligible
for training. Absence of a status file preserves the historical recording contract.

- `index.jsonl`: label, run, matched group, time, source line, and paired file paths.
- `samples/*.json`: request-time observation, legal actions, legal-option counts,
  events, and chosen orders. No current execution outcomes, provider information,
  model annotations, retained prose, privileged evaluation state, or state hash.
- `samples/*.png`: synchronized 512 x 512 overhead diagrams reconstructed from
  that exact observation, with chosen-order overlays. These are not 3D screenshots.
- `windows.jsonl`: ordered sample references and times shared by all three models.
  A failure or missing decision breaks a sequence. When cadence is recorded, a
  time gap greater than 1.5 times that cadence also breaks it.
- `baseline.csv`: means of numeric features for exactly those windows. The first
  four columns are identifiers/labels, never input features. Current execution
  rejection counts are excluded because they occur after the choice.
- `dataset.json`: export version, counts, vocabulary, feature columns, and source/
  exporter hashes. `provenance/` preserves source manifests outside model inputs.

New experiment runs enable `capture_spatial` automatically. Other commander matches
can opt in through the same match configuration flag. Each observation includes a
`spatial-v1` grid captured before requesting orders: public terrain, high ground,
and separate ordinary-infantry/vehicle detection masks from that faction's own
observers. Grid time/tick must match the decision context; the exporter rejects
mismatches and incomplete or invalid layers. The helper also supplies these grids
to the model, encoded as row-major [value,count] runs. Grid width is 32 cells;
height follows map aspect ratio up to 64. Detection is sampled at cell centres,
not a guarantee of detecting every target throughout a cell or every stealth type.

Every successful helper response now includes the exact shared system/user prompt
and response schema plus their combined fingerprint in `provider.usage.prompt`.
The exporter validates that fingerprint and archives the copy in
`provenance/prompts/`; the index references its hash, never as a model input.
Research manifests retain plan, source/workbook hashes, revision, and a collection
fingerprint. Exports refuse mixed collection fingerprints (including mixing a new
fingerprinted recording with an old unversioned one). Future collections must use
a new experiment name/folder so the resumable runner does not skip old match IDs.

If no window is long enough, the index and samples still export, but there is no
`baseline.csv`. A window of six and stride of three are provisional defaults,
not an approved final experimental protocol or sample-size guarantee.

## Image convention and limitations

Friendly home is at normalized (0,0), the primary enemy objective at (1,0).
With spatial capture, the entire recorded public map bounds are rotated into that
frame and fitted into the map panel at a fixed scale per run, preserving aspect
ratio. Terrain colors encode surface type, with high ground brightened slightly.
Cells where ordinary infantry would be detectable are brightest; vehicle-only detection is
intermediate; otherwise public terrain is dimmed. Enemy objects still come only
from recorded reports, never from hidden world state. Without spatial capture,
legacy records use the fixed normalized extent
x from -0.25 to 1.25 and y from -0.75 to 0.75. A changed home/objective within a
run is refused. Friendly objects are blue, current enemy contacts red, remembered
reports amber, objectives neutral, and order paths purple (HE missions amber and
smoke missions pale grey). Artillery has triangular
symbols and buildings square outlines. Health is shown by a small bar.

The right panel has fixed rows from `dataset.json:action_panel_rows`: each row is
an order-type count, capped visually at ten. A bottom white marker indicates an
empty response. Orders targeting a known objective, contact, site, or expansion
get paths from selected friendly units. Unsupported/unresolved named targets and
out-of-bounds position occurrences are counted in the index, not silently treated
as complete visual coverage. IDs, model names, faction names, and prose are not
printed in images. The legacy `set_economy` row remains for historical records;
artillery actions and `breach` have dedicated rows/features. Export format
`commander-comparison-v3` adds the `breach` row and `order_breach` feature for the
shared factual interface v5. Re-export older datasets before comparing numeric
columns or image panels; keep the original collection/prompt provenance.

This image format does not encode all structured attributes: numeric order
parameters, exact report ages, resources, and detailed unit types are not fully
represented. Units/buildings are drawn only where the observation gives positions.
For legacy records without spatial capture, the background remains unknown;
terrain and visibility are never reconstructed from omniscient world evaluation.
Document these representation differences in the report.

## Training contract

Keep every run with the same condition and seed in one partition, including both
models and both sides. For recordings without a condition, the match folder is
the group. Fix one reviewed train/development/test group assignment and reuse it
for all three models; this exporter intentionally does not pick test groups.
Do not combine unrelated prompt/game revisions just because feature shapes agree.

Treat structured JSON as an intermediate format, not a tensor ready for training.
An attention-model loader must select numeric/categorical fields, normalize
positions consistently, use arbitrary entity IDs only to join orders to entities,
omit absolute faction labels and free text, encode variable entity/order sets,
and create padding and causal attention masks. Fit scalers and learned vocabularies
on training groups only. CNN normalization must also use training data only.

Use identical window IDs for evaluation. Train the CNN on frames from training
groups only, then aggregate its frame probabilities over each shared window.
For the structured sequence model, classify using only that window and its past
steps, with no look-ahead. Logistic regression uses `baseline.csv` feature columns.
Select hyperparameters and probability aggregation using development groups.
Report balanced accuracy, macro F1, confusion matrices, and whole-run predictions,
with independent run/group counts alongside correlated frame/window counts.
Account for unequal run lengths so long surviving runs do not dominate training.

## Current collection prerequisites

The user chose fresh collection rather than recovering historical recordings.
Prepare a new named experiment with frozen settings before real training.
Use the synthetic review fixture only to inspect the pipeline, never for accuracy.

`experiments/commander-comparison-v2/plan.json` is the prepared fresh plan: same
iteration models/hosts/caps and 24 matched runs, with `fire_support_start` enabled.
Each faction receives one additional 105 mm battery, one Drone Infantry operator,
and three Small ISR UAVs. This supplies usable choices without forcing their use;
the guns start packed. Plan listing and one 20-second free mock run were verified
(3 decisions per side, no helper errors, synchronized grids and hashes checked).
The mock recording is excluded from training. No paid collection has started.

Standard commander prompt v2 and `fire_mission` are implemented for both factions.
Missions select ready guns, a named target, HE/smoke, and 1-10 salvos per battery.
HE can use a stale contact; aim binds to the report in the original decision
observation and never tracks unseen movement. Safety is rechecked each salvo;
after its quota a battery holds fire. Existing movement, hold, and gun-stance
orders cancel a mission. Mission state persists in unit saves (save version 77).
No new price or ammunition economy was introduced; missions reuse existing HE,
smoke, range, deployment, reload, and damage rules. No paid collection or model
training is started by this exporter.

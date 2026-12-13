# Experiment 2 integration and training handoff

Prepared December 12, 2026. This is a new working handoff; sealed collection plans,
source snapshots, recordings, fitted weights and budget ledgers remain immutable.

**Later execution, December 12:** the user-authorized separate E1 pre-training →
E2 fine-tuning comparison is complete. [Transfer report](experiment-2-transfer-learning.md).
E2 reserved-test performance is now exposed; the statements below about unscored
test data describe the earlier preparation stage. Original frozen E2 models and
protocol remain intact. Their distinct original logistic/transformer
inferred-minus-none analysis remains pending; no further confirmatory tuning may
use the exposed scores.

## Acceptance for this preparation

Verify the frozen training inputs and all 48 added recordings against their sealed
hashes; report usable model-side runs and complete eight-run test groups using
the existing eligibility rule; identify the offline evaluation and live integration
work without fitting or scoring on test data. Evidence:
`outputs/experiment2-integration-prep-20261212/readiness.json`.

Acceptance passed: 278 frozen source/artifact hashes verified; all 48 incremental
recordings authenticated against archives; zero new schema-issue runs. New usable
data: 46 runs / 1,164 windows. Complete primary test groups: four original plus
four added = **N=8 of 12 planned**. Incomplete groups are e2-O-11, e2-T-11,
e2-extra-F-09 and e2-extra-T-10, each with seven eligible runs. No performance
scores were computed and no fitting occurred. The audit ran through
`.venv/Scripts/python.exe tools/experiments/prepare_e2_integration.py` successfully.

## Collection and fitted models

- Original E2: 256 completed matches, 41 technical terminations, API charged/reserved
  $30.054562691250. Additional collection: 48 completed, 10 technical terminations,
  $6.367945557500. Combined: 304 recordings, 51 technical terminations, approximately
  $36.422508248750 API charged/reserved. A technical termination can retain usable
  chronological prefixes; it is not automatically an excluded recording.
- EC2 runner `i-09322998d21928337` was observed stopped. The attached 60 GiB gp3
  volume remains. No runner relaunch or paid retry is needed for this work.
- The E2 freeze was sealed at 13:08:41 UTC, before extra collection began at
  13:13:20 UTC. Train: 20 groups / 148 eligible runs / 3,594 windows. Development:
  six groups / 45 eligible runs / 1,155 windows. Added collection is test-only.
- Frozen models: developer-country logistic baseline plus three scratch transformer
  classifier seeds; next-order-set logistic predictors and three paired transformer
  seeds for both no-country and true-country arms. Inferred-country evaluation feeds
  the frozen seed-0 classifier's argmax into the true-country predictor.
- Country labels are China/US according to model developer, not inference host.
  Four main models are GPT-OSS, GLM, DeepSeek and Gemma. Nemotron/Kimi are uncollected.

## Data integration contract

Use `outputs/increase-n-execution-20261212/audit-v2.json` and `records-v2/` for the
original data. The earlier `audit.json` is rejected. Use incremental receipts under
`outputs/experiment2-extra48-20261212/retrievals/` for the new data; the final
archive alone contains only the last three recordings. Match IDs across receipts
must be unique. Validate extracted manifests and decisions against archive content.

Reuse `pipeline.selected_records` and `window_indices` from the frozen pipeline.
Retain successful decisions, including empty order sets and valid prefixes of
terminated runs. Errors and cadence gaps break histories. Window length 12,
stride 3; omit the first policy window of each segment. The classifier gets 12
strictly preceding completed decisions; policy gets 11 completed decisions plus
the current request observation with current orders excluded.

Keep the original train/dev assignments and six original test groups. Append the
six fresh groups only to test. Require all eight model-side runs to have eligible
windows for a primary group. Report every planned group and a descriptive
available-run sensitivity. Do not select groups by accuracy or match outcome.

## Next work: offline evaluation

1. Build a new derived dataset directory combining the original audited record
   references and the 48 new audited references. Save the manifest, input hashes,
   eligibility counts and unknown target types relative to frozen E2 order types.
2. Load the existing frozen preprocessing and checkpoints; do not fit a scaler,
   vocabulary, threshold or model on the expanded test set. Verify inference input
   parity with `freeze_e2.raw_windows` and strict target exclusion.
3. Evaluate logistic and transformer none/true/inferred-country arms at cutoff 0.5.
   Unknown action types stay in the exact-set target and force a miss when they
   cannot be represented. Report coverage. Use equal-window-within-run,
   equal-side-within-model, equal-model-within-group and equal-group aggregation;
   average the three fixed transformer seeds within groups.
4. Report the two primary inferred-minus-none exact-set contrasts with paired
   whole-group swaps, Holm correction across two contrasts and whole-group
   bootstrap intervals. Report classifier balanced accuracy, macro F1, confusion
   matrix, mean-probability run classification and majority baseline descriptively.
   Record achieved N from readiness, rather than assuming N=12. Preserve the original
   six-group analysis plan and separately record the authorized six-group expansion
   before scoring; report the original cohort and added cohort as well as combined.
5. Frozen E1 external scoring remains a separate cohort/protocol. Do not pool it
   into E2 training or test estimates. `score_e1.py` hard-codes three common models
   in aggregation; it cannot be reused unchanged for four-model E2 groups.

## Training and live game integration

The prespecified E2 training is already complete. Any new architecture, retraining
or tuning belongs in a separately versioned exploratory experiment with explicit
train/dev/test assignments; expanded held-out data cannot become development data
while retaining its confirmatory test role. A reproducibility run can use the
original train/dev inputs and fixed settings in a fresh directory, preserving the
sealed freeze. The current Python environment has PyTorch 2.15.0+cpu and sklearn
1.9.1, with no CUDA device visible; training runtime has not been benchmarked here.

The live application still loads the E1 bundle from `assets/commander_networks/`.
`tools/classifier_data/live_inference.py` constructs an E1 TransferClassifier and
reads per-type thresholds; E2 uses SmallTransformerClassifier, two developer-country
labels, its own vocabulary and separate classifier/policy scalers, cutoff 0.5 and
different checkpoint metadata. Copying E2 weights over that bundle will not work.

Implement a separate versioned E2 bundle and explicit loader, package frozen seed-0
country and inferred-country policy weights without retraining, and label the UI
as inferred developer country. Preserve failure resets, 12-successful-reply warm-up,
strictly causal request-time policy input, stale-response cancellation and local
worker availability behavior. The feature is a demonstration on current gameplay
until separately validated; E2 recordings use the isolated v19 game snapshot.

Integration acceptance: offline and worker probabilities agree on identical held-out
fixture windows; provenance/model/country metadata do not enter features; current
target orders cannot affect predictions; errors reset history; a normal duel shows
country identification and next-order-set predictions. Add focused coverage to
existing classifier/commander suites and inspect a rendered screenshot. Changing
saved classifier state requires a development save version bump, no migration.

## One next action

User-requested structured-order exploratory trial is now complete; see
[development results](experiment-2-structured-orders.md). It trained a separate
unit/action/target/parameter transformer without opening reserved test recordings.
Detailed-command F1 is below reply persistence; no deployment or held-out
generalization claim. Original E2 models and evidence remain unchanged.

Implement the new derived E2 dataset manifest and frozen-checkpoint evaluator,
starting from the readiness report. No training, test performance evaluation,
live bundle replacement or paid collection was performed during preparation.

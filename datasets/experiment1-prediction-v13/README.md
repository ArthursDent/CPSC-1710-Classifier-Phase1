# Experiment 1 structured prediction data

This Git LFS archive is a prediction-only subset of the `commander-comparison-v5` export, collected for the Experiment 1 next-order-set prediction analysis. It is not the complete commander-classification export.

## Contents

- `dataset.json`: original export metadata and source fingerprints.
- `index.jsonl`: sample IDs, model labels, run/group membership, chronology, and structured-record paths.
- `windows.jsonl`: 12-decision windows and their sample IDs.
- `samples/*.json`: structured observations, available actions, context, options, and chosen orders.
- `split-plan.json`: the fixed group-level train/development/test assignment used by the experiment.

Images, `params.csv`, `baseline.csv`, raw recordings, and prompt provenance files are intentionally excluded. The index retains the original image-path metadata for compatibility, but those image files are not included. This subset supports structured next-order prediction; it does not support the image-based or parameter-image classifier experiments.

## Historical partition

The fixed split contains 20 training groups (4,373 windows / 159 runs), six development groups (1,326 windows / 48 runs), and six test groups (1,433 windows / 48 runs). The test set had already been examined in the project; treat the reported results as exploratory, not as a fresh confirmatory evaluation.

The structured export contains 23,957 indexed samples and 7,132 windows across 32 groups and 256 runs. The prediction input uses the preceding decisions plus the current observation; the target is the order-type set chosen at each step.

## Use

Extract the archive, then point the repository's predictor pipeline at the extracted directory and `split-plan.json`. The index and split plan preserve the original IDs and group assignments; do not make a random window-level split, because overlapping windows and runs within a group are dependent.

## Rights

No reuse license is granted. All rights are reserved. Public availability in this repository is not permission to redistribute or reuse the dataset.

# Four-model classification follow-up

> **Scoring defect (2026-12-13):** test scoring ran without `model.eval()`, so dropout was active and the numbers below carry dropout noise. Deterministic rescoring and replacement figures: [rescored results](experiment-2-frozen-primary.md#scoring-defect-found-in-the-december-12-follow-ups).

Authorized December 12, 2026. Classify the recorded GPT-OSS 20B, GLM 5.3 Flash,
DeepSeek V4.1 Flash and Gemma 3 27B IT systems from gameplay history. This is a
separate follow-up after related E2 country/policy results were exposed. No
four-class reserved-test performance guides training or selection.

Implementation: `tools/experiments/e2_model_identity.py`. Fixed plan, input receipts,
checkpoints and results: `outputs/e2-model-identity-20261212/`. Original freezes,
recordings, analysis plans and budget ledgers remain unchanged.

## Fixed design and acceptance

Compare E2 scratch training with E1 identity pre-training followed by E2
fine-tuning. E1 original train only: 154 runs / 4,214 windows. E2 original train:
148 runs / 3,594 windows. E2 development: 45 runs / 1,155 windows. Both variants
use the frozen E2 train-only vocabulary/scalers and the existing classifier:
118 input features, 12 preceding successful decisions, width 32, one causal
transformer layer, four attention heads, FFN 64, dropout 0.2, four-class head.
Model/provider/country metadata, IDs and annotations do not enter the classifier.

Use seeds 0/1/2, AdamW lr 0.001, batch 64 and 10 epochs per stage. E1 uses its
final epoch. E2 selects minimum development cross-entropy. Equal total weight
per model-side training run. At transfer, discard the E1 head and restore the
paired random initial E2 head for all four labels; MiniMax is never relabeled as
Gemma. Reset the E2 optimizer and minibatch/dropout streams. No seed selection.

Primary endpoint: mean window accuracy within run, both sides within model, four
models within group, then complete groups equally. Average the three seed
accuracies within each group. Existing primary eligibility: eight complete
groups of twelve planned. A constant class has 25% balanced accuracy.

Two fixed above-chance tests, one for each variant, with Holm correction across
the two, familywise alpha .05. Use 199,999 seeded within-scenario label
permutations: permute four whole model identities, preserving both sides, all
windows and the same permutation across seeds. Fits remain frozen. This tests
conditional association between identity and held-out predictions; the one-sided
p-value uses the add-one correction. Whole-group bootstrap: 50,000 resamples,
pointwise 95% intervals. Windows and training seeds do not increase independent N.

Report original and added cohorts, every seed, confusion matrices, class recalls,
macro F1, mean-probability run classification and all-available-run sensitivity.
Transfer-minus-scratch is descriptive; classification above chance is the primary
question. Scope is these fixed models and scenario families under v19, not unseen
models/maps/developers. Prior related E2 test exposure makes this a follow-up,
not a newly untouched confirmatory test.

Acceptance: source/input hashes, split disjointness, correct four-class head reset,
strict causal history, exact checkpoint reload, weighting/permutation fixtures,
settings and all six checkpoints sealed before four-class test scoring, and
independent verification of the reported aggregation. No paid calls or deployment.

## Results

Completed December 12, 2026 (local date). Six four-class checkpoints were sealed
before four-class reserved-test scoring. No four-class test-driven tuning occurred.
All results average seeds 0/1/2 rather than selecting a seed.

**These four recorded model systems are distinguishable substantially above the
25% balanced baseline on the existing E2 held-out scenario seeds.**

Primary coverage: **8 complete groups / 64 runs / 1,636 overlapping windows**.
Independent scenario count is eight. Descriptive all-available coverage: 12 groups /
92 runs / 2,379 windows. Both sides and each of the four models have equal weight
inside a primary scenario; the endpoint is therefore balanced across model labels.

| Variant | Equal-group accuracy | Pointwise group-bootstrap 95% CI | Holm-adjusted primary permutation p |
|---|---:|---:|---:|
| E2 scratch | **90.19%** | 86.11–93.72% | **0.00001** |
| E1 pre-training → E2 fine-tuning | **90.84%** | 87.64–94.11% | **0.00001** |

Both primary tests pass familywise alpha .05. Each had zero exceedances among
199,999 Monte Carlo label permutations; add-one raw p=.000005, Holm p=.00001.
These primary reported values are limited by simulation resolution. An independent
exact audit of the same test enumerated all **24^8 = 110,075,314,176** possible
blocked label assignments using sums from two halves. Exactly one assignment
reached the observed statistic for each variant: exact raw p≈9.0847×10^-12.
The prespecified Monte Carlo values remain the reported primary tests.

The transferred model's improvement over scratch is only **+0.65 percentage
points**, with a descriptive pointwise group-bootstrap interval **−0.78 to +2.19
pp**. The strong above-chance result does not establish an E1 pre-training benefit.

| Cohort | Groups | Scratch | E1 → E2 |
|---|---:|---:|---:|
| Original complete test groups | 4 | 88.37% | 90.10% |
| Added complete test groups | 4 | 92.00% | 91.59% |
| All available test runs, descriptive | 12 | 92.04% | 92.50% |

| Seed | Scratch primary accuracy | E1 → E2 primary accuracy |
|---|---:|---:|
| 0 | 90.56% | 90.91% |
| 1 | 89.64% | 91.33% |
| 2 | 90.37% | 90.29% |

Descriptive mean-probability classification of a completed run: **94.79% scratch /
95.31% transfer**, averaging metrics across the three seeds. This aggregates a
run's window probabilities and is different from request-time window accuracy.
Window-pooled macro F1 within primary groups, mean across seeds: **88.52% /
89.43%**. Macro F1 uses pooled confusion counts and is not the equal-group primary
accuracy estimator.

## Class-level behavior

Rows below are actual model; columns are predicted model. Values are percentages,
averaged within runs, sides, groups and seeds for the transferred classifier.

| Actual / predicted | GPT-OSS | GLM | DeepSeek | Gemma |
|---|---:|---:|---:|---:|
| GPT-OSS | **95.14** | 2.24 | 0.22 | 2.40 |
| GLM | 10.36 | **75.79** | 13.58 | 0.27 |
| DeepSeek | 0.56 | 3.48 | **95.88** | 0.08 |
| Gemma | 2.08 | 1.04 | 0.32 | **96.55** |

GLM is the hardest identity, most often confused with DeepSeek or GPT-OSS.
Each of the other three classes has above 95% recall under this weighting.

## Verification and evidence

- Six fresh/fine-tuned four-way heads and six exact checkpoint reload checks pass.
  E1's MiniMax head is discarded before E2 fitting. Original E1 dev/test remains
  excluded from pre-training.
- Frozen encoder target-order perturbation checks run through the normal test
  encoding. Only the preceding twelve completed replies enter classification.
  Source/input hashes, group disjointness, finite arrays, equal-run weighting,
  constant-class chance and perfect-classifier permutation fixtures pass.
- Independent verifier reconstructs all six prediction sets from
  `test-probabilities.npz`, reproduces per-group and combined accuracy/confusions,
  checks the exact blocked permutation distribution, verifies all **278 original
  frozen files**, all **11 new sealed files** and the **22 prior transfer seal
  files**. Result: passed.
- No new API calls, paid collection, game changes or deployment.

Artifacts: [fixed plan](../outputs/e2-model-identity-20261212/plan.json),
[results](../outputs/e2-model-identity-20261212/results.json),
[checkpoint seal](../outputs/e2-model-identity-20261212/seal.json),
[independent verification](../outputs/e2-model-identity-20261212/verification.json),
and `checkpoints/`, `test-probabilities.npz`, `test-windows.json` in the same
directory. Independent verifier: `tools/experiments/verify_e2_model_identity.py`.

The supported claim is identification of these **four recorded model versions on
new scenario seeds within the existing v19 scenario families**. This follow-up
was fixed before four-class scoring but after related country/policy test results
had been exposed. It is not a fresh, untouched confirmatory dataset. There is no
claim about recognizing an unseen model/version, all developers, unseen maps, or
isolating model identity from every provider/prompt/interface effect.

One next action: preserve the six checkpoints and this report for use in the
research write-up. The distinct original frozen E2 country-conditioned policy
analysis remains pending; further classifier tuning on these test scores is
exploratory. Do not collect more paid matches or deploy without a separate request.

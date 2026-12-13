# Experiment 2 — original frozen inferred-minus-none analysis

Completed 2026-12-13 on local CPU. No fitting, search, API calls or paid collection.
Script: `tools/experiments/e2_frozen_primary.py` (it refuses to overwrite its output).
Output: `outputs/e2-frozen-primary-20261213/` (`plan.json`, `pre-score.json`,
`results.json`, `run-scores.json`, `test-predictions.npz`).

## Protocol

Unchanged [original plan](../outputs/increase-n-execution-20261212/e2-analysis-plan.json)
with the authorized expansion: **N = 8 complete groups** (four original, four added)
of 12 planned; 64 runs / 1,636 windows primary, 92 runs / 2,379 windows available.
Frozen E2 preprocessing, logistic weights and scratch transformer seeds 0/1/2; the
seed-0 classifier's argmax feeds the true-country predictor; cutoff 0.5; equal
windows → sides → models → groups; transformer seeds averaged inside groups.
Exact paired whole-group swaps (256 patterns), Holm over the two contrasts,
50,000 whole-group bootstrap pointwise 95% intervals. One target contains an
unknown action type (`land`), which forces an exact-set miss in every arm.

## Primary result: neither contrast passes

| Predictor | No country | Inferred country | Change (pp) | 95% group CI (pp) | Raw p | Holm p |
|---|---:|---:|---:|---:|---:|---:|
| Logistic | 17.05% | 17.49% | +0.44 | +0.02 to +0.94 | .1875 | .375 |
| Transformer | 28.29% | 28.58% | +0.29 | −1.27 to +1.84 | .7266 | .7266 |

Both effects are far below the prespecified practically useful +5 pp. Exact next
order-type-set accuracy, persistence baseline (repeat previous reply): 23.74%.
True-country oracle: logistic 17.41%, transformer 28.80%.

Cohorts (descriptive): original four groups, logistic +0.49 pp / transformer +0.76 pp;
added four groups, +0.38 / −0.18 pp. Transformers are 31.7–32.9% on the original
groups and 24.7–24.8% on the added ones. Available-run sensitivity (12 groups):
transformer 27.97% none / 28.80% inferred; logistic 18.50% / 18.67%.

## Country classification (descriptive)

Majority baseline (China, from the training partition): 50% equal-group accuracy.

| Classifier | Equal-group accuracy | 95% group CI | Window balanced acc. | Run-mean correct |
|---|---:|---:|---:|---:|
| Logistic | 94.1% | 90.5–97.5% | 91.4% | 61/64 |
| Transformer seed 0 (used for inference) | 93.9% | 90.6–97.2% | 91.7% | 61/64 |
| Transformer seed 1 | 95.9% | 92.8–98.6% | 94.5% | 64/64 |
| Transformer seed 2 | 94.9% | 91.9–97.7% | 93.7% | 62/64 |

Country is identified well, but knowing it barely improves next-order prediction.
No country-causal or all-developer claim.

## Scoring defect found in the December 12 follow-ups

`tools/experiments/e1_e2_transfer.py score`, `e2_model_identity.py score` and
`e2_identity_prediction.py score` load checkpoints without `model.eval()`, so dropout
(0.2) was active at test time. Repeated scoring of one checkpoint differs by up to
0.58 in probability; seed-0 country argmax agrees with deterministic scoring on
98.1% of windows. Deterministic frozen transformer accuracy is +1.6 pp (none),
+1.4 pp (true) and +2.0 pp (inferred) above the transfer report's scratch numbers.
The transfer, four-model classification, model-identity prediction and paper-figure
numbers were therefore dropout-noisy, not pure frozen-model outputs. Their sealed
outputs were left unchanged.
This analysis calls `eval()` explicitly. The first
attempt, which asserted equality with the transfer numbers, is kept at
`outputs/e2-frozen-primary-20261213-aborted-crosscheck/` (plan and receipt only).

**Rescored 2026-12-13** with `tools/experiments/rescore_e2_eval.py`. It copies each sealed folder
to `<folder>-eval-20261213/` (sealed files verified byte-for-byte), patches only the
shared scoring helpers to call `eval()`, and reruns the unchanged `score()` and independent
verifiers (all pass). The rescored frozen-scratch transformer arms equal this report
exactly (28.29 / 28.80 / 28.58%).

| Result | Dropout-noisy (Dec 12) | Deterministic |
|---|---:|---:|
| Transfer − scratch, no country | +2.35 pp, Holm p=.156 | +1.20 pp (CI −0.66 to +3.77), Holm p=.484 |
| Transfer − scratch, inferred country | +2.38 pp, Holm p=.094 | +1.35 pp (CI −0.34 to +3.36), Holm p=.484 |
| Four-model classification, scratch / transfer | 90.19% / 90.84% | 91.00% / 91.72% (both Holm p=.00001 vs 25%) |
| Identity prediction: inferred − repeat | +4.73 pp, Holm p=.094 | **+6.11 pp (CI +2.85 to +9.90), Holm p=.031: passes** |
| Identity prediction: inferred − no identity | −0.97 pp, Holm p=.273 | −0.14 pp (CI −2.32 to +2.36), Holm p=.930 |
| Identity prediction exact accuracy, inferred / none / oracle | 28.47 / 29.44 / 29.31% | 29.85 / 29.99 / 30.40% |

One conclusion changes: the transferred four-identity prediction pipeline now beats
reply persistence (23.74%) after Holm correction. Identity still adds nothing over
the matched no-identity predictor, and Gemma persistence still wins (49.52% vs 43.63%
inferred). These follow-ups came after test exposure, so they remain exploratory.

Regenerated figures: `outputs/experiment2-paper-figures-20261213-eval/` (ZIP
`experiment2-paper-figures-eval.zip`, 22 files). Caption numbers and the Holm-decision
wording are now computed from the results instead of hard-coded. A draft with stale
hard-coded captions is kept at `outputs/experiment2-paper-figures-20261213-eval-draft-stale-captions/`.

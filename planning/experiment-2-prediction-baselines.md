# Model-identity prediction versus baselines

> **Scoring defect (2026-12-13):** test scoring ran without `model.eval()`, so dropout was active and the numbers below carry dropout noise. Deterministic rescoring and replacement figures: [rescored results](experiment-2-frozen-primary.md#scoring-defect-found-in-the-december-12-follow-ups).

Authorized December 12, 2026. Separate follow-up after E2 country-policy and
four-model classification test results were already exposed. No new paid calls,
collection, deployment or modifications to the original experiment artifacts.

Implementation: `tools/experiments/e2_identity_prediction.py`. Evidence:
`outputs/e2-identity-prediction-20261212/`.

## Fixed question and acceptance

Predict the next **issued action-type set**, including genuine empty sets. This
does not predict unit IDs, target IDs, coordinates, parameter values or tactical
success. Prior policy models conditioned on developer country; this follow-up
uses the four-class GPT-OSS / GLM / DeepSeek / Gemma classifier.

Train matched no-identity and true-identity policies, then evaluate none / true
identity / inferred identity. Inferred labels come from the already frozen
four-class seed-0 scratch or E1-pretrained classifier for the corresponding
pipeline; never select whichever classifier seed scores best.

Policy architecture: existing one-layer PolicyTransformer, 236 input features,
width 32, four attention heads, FFN 64, dropout .2, four identity embeddings and
the frozen E2 action-type output vocabulary. Both arms have the same seeded
backbone/action-head initialization. The no-identity embedding stays zero/frozen.
Classifier input is 12 preceding successful decisions; policy input is 11 previous
decisions plus the current request with its reply orders excluded. Frozen E2
training-only vocabularies/scalers; window 12 / stride 3; technical gaps break
histories and valid terminated-run prefixes remain eligible.

Use original E2 train/dev splits; E1 original training groups only for transfer.
Scratch: 30 E2 epochs. Transfer: 30 fixed E1 epochs then 30 E2 epochs. AdamW
lr .001, batch 64, seeds 0/1/2; equal total weight per training run in each cohort.
Keep the final E1 epoch and lowest-development-BCE E2 epoch. Reset E2 optimizer,
minibatch/dropout streams and all identity embeddings to the paired fresh E2
initialization at transfer. MiniMax is never relabeled as Gemma. The action-type
head can transfer because its output labels have the same meaning in both stages.
These are newly matched identity-policy fits, not replacements for the previously
sealed country-policy models. Fixed .5 probability cutoff, no threshold search.

Main pipeline: E1-pretrained policy with inferred four-model identity. Two primary
contrasts, both on exact action-type-set accuracy:

1. Inferred identity versus repeating the previous completed reply's actual set.
2. Inferred identity versus the matched E1-pretrained no-identity predictor.

Use eight complete test groups, averaging windows within run, sides within model,
four models within group, then groups equally. Average three policy seed
accuracies inside groups. Two-sided exact paired whole-group swaps (all 256),
Holm across these two comparisons, 50,000 whole-group bootstrap resamples for
pointwise 95% intervals. Prior test exposure makes these follow-up analyses,
not fresh confirmatory tests. No guarantee of significance.

Scratch policies and true-identity oracles are descriptive. Additional descriptive
baselines: always empty; most frequent training exact set with equal-run weights;
training marginal action rates thresholded at .5. Also report original/added
cohorts, per-model results, all-available 12-group sensitivity and mean per-window
set F1 (empty/empty=1). Unknown action types remain in truth and force neural exact
misses. Persistence uses the actual previous full set, including unknown types.

Acceptance: authenticated inputs/classifiers, split separation, matched weights,
fresh identity embeddings, exact checkpoint reloads, causal target exclusion,
all choices and twelve policy checkpoints sealed before new policy test scoring,
every target/previous-reply pair reconciled against raw recordings, independently
reproduced group statistics and preservation of all original frozen hashes.

## Results

Completed December 12, 2026 (local date). Twelve new matched policy checkpoints
were sealed before new identity-policy test scoring. All variants use fixed .5
cutoff and average seeds 0/1/2. Primary coverage: **8 complete groups / 64 runs /
1,636 windows**. All-available descriptive coverage: **12 groups / 92 runs /
2,379 windows**. Windows and training seeds are not independent statistical units.

**The inferred-identity pipeline is numerically better than reply persistence,
but neither primary improvement passes Holm correction. Model identity adds no
demonstrated benefit over the matched no-identity predictor.**

| Predictor / baseline | Exact action-type-set accuracy | Mean per-window set F1 |
|---|---:|---:|
| Repeat previous actual reply set | **23.74%** | **47.63%** |
| Always empty | 11.80% | 11.80% |
| Training most-frequent set (empty) | 11.80% | 11.80% |
| Training marginal-rate set (empty) | 11.80% | 11.80% |
| E2 scratch, no identity | 27.63% | 47.35% |
| E2 scratch, inferred identity | 26.85% | 48.13% |
| E2 scratch, true identity oracle | 26.83% | 48.05% |
| E1 → E2, no identity | **29.44%** | **49.09%** |
| E1 → E2, inferred identity (main pipeline) | **28.47%** | **48.10%** |
| E1 → E2, true identity oracle | 29.31% | 49.14% |

All metrics use the same equal-run/side/model/group weighting. Set F1 gives
partial credit for matching some action types, with empty/empty=1. It is not
unit/target/coordinate F1. Constant baseline sets were selected using E2 training
data only; all three happen to be empty. They were not selected from test scores.

| Primary contrast: transferred inferred identity minus… | Effect | Pointwise group-bootstrap 95% CI | Exact two-sided p | Holm p |
|---|---:|---:|---:|---:|
| Repeat previous set | **+4.73 pp** | +1.40 to +8.30 pp | .046875 | **.09375** |
| Matched transferred no-identity predictor | **−0.97 pp** | −2.47 to +0.52 pp | .2734375 | **.2734375** |

Seven of eight groups improve over persistence, but only three of eight improve
over the matched no-identity predictor. Neither primary comparison passes
familywise .05. The first pointwise interval excludes zero; it is not adjusted
for two tests and does not override the prespecified Holm decision. The no-identity
and oracle comparisons above are descriptive except for the stated primary
inferred-minus-no-identity contrast. No seed/cutoff/architecture was changed after
viewing these results.

The main pipeline's set-F1 improvement over persistence is just **+0.48 pp**.
Exact-set gains therefore coexist with only a small descriptive improvement in
partial set overlap. Even the true-identity oracle does not beat the matched
no-identity model on exact-set accuracy, so this experiment does not establish
that better identity classification would improve the predictor.

## Coverage and model differences

| Cohort | Groups | Repeat previous | Transfer no identity | Transfer inferred identity |
|---|---:|---:|---:|---:|
| Original complete groups | 4 | 24.17% | 32.68% | 31.33% |
| Added complete groups | 4 | 23.32% | 26.20% | 25.62% |
| All available runs, descriptive | 12 | 22.91% | 28.22% | 27.54% |

| Recorded model | Repeat previous | Transfer no identity | Transfer inferred identity |
|---|---:|---:|---:|
| GPT-OSS | 15.49% | 25.45% | 26.66% |
| GLM | 13.45% | 25.30% | 24.10% |
| DeepSeek | 16.50% | 21.06% | 22.87% |
| Gemma | **49.52%** | 45.95% | 40.26% |

These per-model breakdowns are descriptive and use the same complete groups.
Persistence is particularly strong for Gemma and outperforms both learned
predictors there. The aggregate gain is not uniform across model identities.
One available test target contains `land`, outside the frozen output vocabulary;
it remains in truth and forces a neural exact-set miss. The persistence baseline
retains all actual previous types, including any unrepresentable type.

## Verification and artifacts

- Twelve checkpoint reloads give exactly equal fixture logits. Matched backbone /
  action-head initializations and zero/frozen no-identity embeddings pass checks.
  E1 → E2 identity embeddings are reset to fresh E2 values; MiniMax is not relabeled.
- Every **2,379** target and previous-reply pair matches the authenticated raw
  recordings, including chronology and ten-second cadence. Existing normal-encoder
  target perturbation checks pass; current reply orders do not enter input.
- Independent verifier recomputes **18 probability sets**, four baseline sets,
  all **20 grouped metrics**, both exact 256-swap tests and Holm adjustments from
  saved probabilities. Training-only baseline selection is independently reproduced.
- Original **278 frozen files**, prior transfer **22 sealed files**, classifier
  **11 sealed files**, and new prediction **29 sealed files** all verify unchanged.
- Selected E2 epochs (seeds 0/1/2): scratch none 20/20/20, scratch identity 23/25/26,
  transfer none 11/9/9, transfer identity 11/12/14. No best-seed selection.
- No paid calls, collection, live-game changes or deployment.

Evidence: [fixed plan](../outputs/e2-identity-prediction-20261212/plan.json),
[results](../outputs/e2-identity-prediction-20261212/results.json),
[checkpoint seal](../outputs/e2-identity-prediction-20261212/seal.json),
[independent verification](../outputs/e2-identity-prediction-20261212/verification.json),
[run scores](../outputs/e2-identity-prediction-20261212/run-scores.json),
`test-predictions.npz`, `test-windows.json` and `checkpoints/` in that directory.
Independent verifier: `tools/experiments/verify_e2_identity_prediction.py`.

One next action: preserve this completed comparison for the research write-up.
It supports modest estimated action-type prediction gains over persistence,
without corrected significance or demonstrated value from model-identity input.
Further test-driven changes are exploratory; the separate original frozen E2
country-conditioned logistic/transformer policy analysis remains pending.

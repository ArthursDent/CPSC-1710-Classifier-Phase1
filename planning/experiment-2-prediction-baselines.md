# Model-identity prediction versus baselines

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

Training and evaluation in progress. Results will be recorded here after the
sealed comparison and verification complete.

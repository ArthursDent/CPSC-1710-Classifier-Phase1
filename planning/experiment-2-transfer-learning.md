# E1 pre-training and E2 fine-tuning comparison

> **Scoring defect (2026-12-13):** test scoring ran without `model.eval()`, so dropout was active and the numbers below carry dropout noise. See [frozen primary report](experiment-2-frozen-primary.md#scoring-defect-found-in-the-december-12-follow-ups). Deterministic rescoring and replacement figures: [rescored results](experiment-2-frozen-primary.md#scoring-defect-found-in-the-december-12-follow-ups).

Authorized December 12, 2026. Separate follow-up experiment; original collection,
analysis plans, recordings, checkpoints and budget ledgers remain immutable.
Implementation: `tools/experiments/e1_e2_transfer.py`. Evidence directory:
`outputs/e1-e2-transfer-20261212/`.

## Fixed comparison

Compare the frozen E2 scratch transformers with three paired seeds pre-trained
on E1's original training groups, then fine-tuned on E2's original training groups.
Both use the frozen E2 training-only vocabulary and scalers, so input and output
columns have identical meaning across versions. E1 development and historical
test recordings are excluded. E1 pre-training gives equal total weight to China
and US and equal weight to runs within country; E2 keeps its existing run weights.

Use the existing 32-wide, one-layer, four-head architectures, AdamW learning rate
0.001, batch size 64, and seeds 0/1/2. Country classifier: 10 fixed E1 epochs then
10 E2 epochs. Policy: 30 fixed E1 epochs then 30 E2 epochs. Keep the final E1 epoch;
select the E2 checkpoint with lowest development CE/BCE. Reset the optimizer and
E2 minibatch/dropout random streams at the transition. No threshold tuning: 0.5.
The scratch checkpoints are reused, with seed-0 reproduction required for each
network/conditioning architecture before accepting transfer results.

Predict next order **type sets**, not detailed units, targets or coordinates.
Policy conditions: no country, true developer country, inferred developer country.
Each variant's fixed seed-0 classifier supplies its inferred-country labels.
The classifier sees 12 previous completed decisions; policy sees 11 previous
completed decisions plus the current observation without current orders.

## Evaluation and acceptance

Freeze all transfer checkpoints and settings before decoding reserved test records.
Score all three seeds; average accuracies within scenario groups, not probabilities
across seeds. Use the existing complete-group eligibility: eight of twelve test
groups, four original and four added. Average windows within run, sides within
model, four models within group, then groups equally. Unknown order types force
exact-set misses. Report original, added and combined cohorts and the descriptive
available-run sensitivity for all twelve groups.

Two primary transfer contrasts: transfer minus scratch exact-set accuracy for
no-country and inferred-country policy. Use two-sided exact whole-group swaps,
Holm adjustment over those two comparisons, and 50,000 whole-group bootstrap
resamples for pointwise 95% intervals. Country classification and true-country
policy are descriptive. Keep reply-persistence as a policy baseline.

Acceptance: authenticated immutable sources, correct country/run weighting,
strict exclusion of current target orders, scratch seed-0 reproduction, exact
checkpoint reload parity, all choices sealed before test access, and complete
reporting regardless of effect direction. No API calls, paid collection or live
game replacement are part of this comparison.

This comparison has extra E1 optimization and no compute-matched control. Results
apply to these fixed model/scenario families and technically eligible groups.
Once exposed, E2 holdout performance cannot guide further confirmatory tuning.
The original E2 inferred-minus-none logistic/transformer analysis is distinct.

## Results

Completed December 12, 2026, on local CPU. E1 pre-training used 154 eligible runs /
4,214 windows; E2 fine-tuning used 148 runs / 3,594 windows and development selection
used 45 runs / 1,155 windows. E1 development/test records were never decoded.
Five E1 training target windows contained `land`, outside E2's frozen output
vocabulary. Known action labels remain usable for multi-label pre-training.

All nine transfer checkpoints were sealed at **19:42:14 UTC** before test decoding
and performance scoring. No architecture, seed, cutoff or training-setting search
occurred. The original E2 scratch checkpoints were reused unchanged.

Primary evaluation: **8 complete groups / 64 runs / 1,636 windows**. The descriptive
all-available sensitivity includes 12 groups / 92 runs / 2,379 windows. One test
target contains the unrepresentable `land` type and forces an exact-set miss for
the neural predictors. All twelve groups and their eligibility are retained in
`results.json`; no outcome/accuracy exclusions.

| Complete-group metric, mean of seeds 0/1/2 | E2 scratch | E1 → E2 | Change |
|---|---:|---:|---:|
| Exact next-order set, no country | 26.72% | 29.07% | +2.35 pp |
| Exact next-order set, inferred country | 26.62% | 29.00% | +2.38 pp |
| Exact next-order set, true country (descriptive) | 27.43% | 28.48% | +1.06 pp |
| Country window balanced accuracy (descriptive) | 93.04% | 94.29% | +1.25 pp |
| Country window macro F1 (descriptive) | 93.11% | 94.36% | +1.25 pp |
| Country mean-probability run accuracy (descriptive) | 97.40% | 98.96% | +1.56 pp |

Country window metrics pool windows within the eight complete groups, then average
metrics across seeds; they are descriptive and do not use the primary policy
equal-group estimand. The complete groups have equal country run counts, so run
accuracy equals run balanced accuracy. Majority balanced accuracy is 50%.

Reply-persistence exact-set accuracy is **23.74%** using the same primary weighting.
The transfer no-country result exceeds it descriptively by 5.33 pp. Persistence
was not included in the two primary significance comparisons.

| Transfer-minus-scratch contrast | Pointwise bootstrap 95% CI | Exact swap p | Holm p |
|---|---:|---:|---:|
| No country: +2.35 pp | −0.06 to +5.77 pp | 0.15625 | 0.15625 |
| Inferred country: +2.38 pp | +0.40 to +4.79 pp | 0.046875 | 0.09375 |

**Neither primary comparison is significant at familywise 0.05.** The inferred
contrast's pointwise interval does not include zero, but that interval is not
multiplicity-adjusted; the prespecified Holm decision still does not pass.
No-country transfer improves four of eight groups; inferred-country transfer
improves seven of eight. These are encouraging estimates, not established gains.
Country conditioning itself adds essentially no descriptive accuracy: transfer
inferred is 29.00%, versus transfer no-country 29.07%.

| Cohort | Groups | Scratch no country | Transfer no country | Scratch inferred | Transfer inferred |
|---|---:|---:|---:|---:|---:|
| Original complete groups | 4 | 30.07% | 32.71% | 29.99% | 32.78% |
| Added complete groups | 4 | 23.37% | 25.42% | 23.25% | 25.23% |
| All available runs, descriptive | 12 | 26.92% | 27.98% | 26.93% | 27.97% |

The incomplete-group sensitivity reduces gains to about **1.06 pp no-country /
1.05 pp inferred**, reinforcing uncertainty from technical eligibility. It averages
available sides within each model, then the four models and twelve groups equally.

## Verification, artifacts and next action

- Verified original E1 protocol artifacts and all 278 frozen E2 source/artifact
  hashes before execution and again after scoring; both cleaned archive hashes
  match their existing export receipts. Original snapshots/recordings/plans/
  checkpoints/ledgers were not overwritten.
- All three scratch seed-0 reproductions have **maximum parameter error 0.0**:
  classifier, no-country policy and true-country policy. All nine transfer
  checkpoint reloads give exactly equal fixture logits.
- Causal target perturbations and classifier-window parity pass through the normal
  encoder on each eligible run. Country/run weighting, unknown-target misses,
  aggregation and statistical self-checks pass.
- Separate PowerShell recomputation from run scores reproduces combined primary
  accuracy and all 256 exact paired swaps for each contrast; 22 sealed files verify.
- Selected E2 epochs: classifier 2/2/2; no-country policy 10/9/9; true-country policy
  10/10/15. No best-seed selection.
- No API/EC2 collection or deployment. The live game still uses its previous bundle.

Machine evidence: [results](../outputs/e1-e2-transfer-20261212/results.json),
[fixed plan](../outputs/e1-e2-transfer-20261212/plan.json),
[checkpoint seal](../outputs/e1-e2-transfer-20261212/seal.json),
[training logs](../outputs/e1-e2-transfer-20261212/training.json),
[run scores](../outputs/e1-e2-transfer-20261212/run-scores.json), and
`test-predictions.npz` / `test-windows.json` in the same directory.

Reproduction entry points (output creation refuses to overwrite completed files):

```powershell
.venv/Scripts/python.exe tools/experiments/e1_e2_transfer.py prepare
.venv/Scripts/python.exe tools/experiments/e1_e2_transfer.py train
.venv/Scripts/python.exe tools/experiments/e1_e2_transfer.py score
```

One next action: finish the distinct original frozen E2 logistic/transformer
inferred-minus-none analysis using its unchanged protocol. E2 test performance is
now exposed; further transfer tuning must be labeled exploratory or use newly
held-out data. A compute-matched follow-up could distinguish extra optimization
from E1-specific transfer, but was not run here.

Correction to the earlier chat explanation: the existing external protocol tests
**frozen E1 models on E2 recordings for the three shared model identities**. It
does not designate E1 recordings as a new external test of E2 models. That separate
external scoring was not executed as part of this transfer comparison.

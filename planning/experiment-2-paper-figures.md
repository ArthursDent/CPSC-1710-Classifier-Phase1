# Experiment 2 paper figures

> **Scoring defect (2026-12-13):** test scoring ran without `model.eval()`, so dropout was active and the numbers below carry dropout noise. See [frozen primary report](experiment-2-frozen-primary.md#scoring-defect-found-in-the-december-12-follow-ups). Deterministic rescoring and replacement figures: [rescored results](experiment-2-frozen-primary.md#scoring-defect-found-in-the-december-12-follow-ups).

Completed December 12, 2026. Requested graphics summarize the completed four-model
classification and model-identity prediction follow-ups. Source experiments and
all original frozen artifacts remain unchanged; no training, inference, paid calls
or additional hypothesis tests were performed for figure production.

## Delivery

- [Complete ZIP package](../outputs/experiment2-paper-figures-20261212/experiment2-paper-figures.zip)
- [Four-page PDF proof](../outputs/experiment2-paper-figures-20261212/final/all-figures.pdf)
- [Contact-sheet preview](../outputs/experiment2-paper-figures-20261212/final/preview.png)
- [Draft paper captions](../outputs/experiment2-paper-figures-20261212/final/captions.md)
- [Plotted data CSV](../outputs/experiment2-paper-figures-20261212/final/plot-data.csv)
- [Source provenance](../outputs/experiment2-paper-figures-20261212/final/provenance.json)
- [Review record](../outputs/experiment2-paper-figures-20261212/final/review.json)

Use the `final/` directory or ZIP. An initial draft render is retained at the
parent directory; it is excluded from the delivery archive.

Four figures, each available as vector PDF, editable-text SVG and 600-dpi PNG.
Width is 7.2 inches (about 183 mm), consistent with the earlier E1 figure style.
PDF uses embedded TrueType fonts. Graphical color and marker choices remain
distinguishable without relying on color alone.

| Figure | Content | Vector PDF |
|---|---|---|
| Main 1 | Four-model classification accuracy, pointwise group CIs and transferred confusion matrix | [Figure 1](../outputs/experiment2-paper-figures-20261212/final/fig01-model-identification.pdf) |
| Main 2 | Exact next-order-set accuracy and paired contrasts against persistence / no identity | [Figure 2](../outputs/experiment2-paper-figures-20261212/final/fig02-prediction-baselines.pdf) |
| Supplement S1 | Prediction by actual model identity, including Gemma's strong persistence baseline | [Figure S1](../outputs/experiment2-paper-figures-20261212/final/figS01-prediction-by-model.pdf) |
| Supplement S2 | Original / added / complete / available-run cohort sensitivity | [Figure S2](../outputs/experiment2-paper-figures-20261212/final/figS02-cohort-sensitivity.pdf) |

## Interpretation carried into figures and captions

Classification accuracy is 90.19% E2-only / 90.84% E1-pre-trained versus 25% chance;
both above-chance grouped permutation tests have Holm p=.00001 at Monte Carlo
resolution. This does not establish a pre-training benefit or unseen-model
generalization. Figure 1 includes the independent group points and exact model
versions in its caption.

Identity-conditioned prediction is 28.47% versus 23.74% persistence and 29.44%
matched no-identity prediction. The paired contrasts remain +4.73 pp (Holm
p=.09375) and −0.97 pp (p=.2734375). Figure 2 explicitly labels the intervals as
pointwise and states that neither corrected test passes .05. It does not present
the positive pointwise interval as a significant corrected result.

Independent N is eight complete scenario groups, not the 1,636 overlapping
windows or three training seeds. The primary cohort contains 64 runs; all twelve
planned groups appear in descriptive available-run sensitivity (92 runs / 2,379
windows). Captions disclose prior related test exposure and the limited
known-model/new-seed scope. Prediction means action-type sets, not full commands
or tactical improvement.

Classification intervals and paired prediction intervals are copied from verified
reports. Absolute prediction / per-model display intervals are descriptive
whole-group bootstraps with 50,000 resamples and seed 20261212. They do not add
hypothesis tests. The CSV contains 113 plotted numeric records, stored as
proportions; percentage labels and percentage-point differences are display units.

## Verification and reproduction

Acceptance passed: all plotted summary values reconcile to verified source
reports; all 278 original frozen files and result checkpoint seals verify before
and after rendering. All four final figures were visually inspected. Automated
text-bound checks report no clipping; four PNGs are 4,320 pixels wide at 600 dpi;
SVGs retain text elements. The ZIP contains 22 final files and every archived file
hash matches its source. Archive size: 2,222,427 bytes. No manuscript or journal
submission was modified.

Plotting source: `tools/experiments/build_e2_paper_figures.py`, also included in the
ZIP. Rebuild into a fresh output directory; existing completed figures are never
overwritten:

```powershell
.venv/Scripts/python.exe tools/experiments/build_e2_paper_figures.py --output-directory outputs/new-e2-figure-directory
```

One next action: use main Figures 1–2 and their draft captions in the manuscript;
S1–S2 are available for supplementary material. Adapt caption numbering and final
dimensions to the chosen journal.

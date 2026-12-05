# Execution and collection handoff - 2026-11-29

The user authorized tasks 1-4 (helicopter execution, Original's later blocker,
strategy balance across three maps, and collection preparation), then requested
this handover while the long verification runs were active. Leave those runs
running. Do not launch duplicate runs or edit gameplay sources until their
recorded source manifests/results have been reviewed.

## Resume first

1. Inspect the two active runs below. Counts are snapshots, not final results.
2. Review failures through their logs before editing. The full suite was started
   after the final gameplay fixes; the 16-match batch uses the same final sources.
3. When all 16 matches finish, inspect `verification.json`, then run
   `outputs/strategy-followup-20261129/assess.py` with the Python executable below.
   It requires 16 results, zero errors and unchanged sources. It writes the
   before/after assessment using the historical matched cases.
4. Resolve any full-regression failures with focused checks through the normal
   runner. Preserve the initial full report. If a gameplay edit is needed, the
   existing batch belongs to its old fingerprint; never resume it as new-source
   evidence.
5. Update M1, the investigation, strategy follow-up and collection readiness with
   final results. Balance and formal collection are still open; do not claim
   either cleared from isolated transport tests or a selected 16-match sample.

## Active runs at handover

| Run | Python PID | Tool session | Command / evidence |
|---|---:|---:|---|
| Full regression | 28468 | 95735 | `tools/run_regression.py --workers 4 --timeout 1200`; `outputs/regression/full/results.json` and suite logs |
| Exact competitive follow-up | 15232 | 63847 | `outputs/strategy-followup-20261129/run_followup.py`; `outputs/strategy-followup-20261129/post-fix/` |

Verify the command line before acting on a PID; it may have exited or been reused.
The shell/tool sessions may be pollable with `write_stdin`; fresh chats can also
read the persistent output files and inspect processes. Do not kill the editor
Godot process (38168 at handover).

Progress snapshot at **2026-11-29 23:58 UTC**: **2/236 full suites passed**, no completed failure;
**4/16 matches completed**, zero errors/rejected orders. Original helicopter
flank lost to rush in both orientations at 428/431 seconds; Two-site Red
helicopter flank lost to Blue rush at ~378 seconds, and Blue helicopter flank
lost to Red rush at ~347 seconds. These are preliminary
opening-policy results, not a completed balance assessment.

The batch wrapper refuses an existing output folder. Do not rerun it over this
folder. If interrupted, first compare the current fingerprint with its manifest,
then resume only the exact manifest pairs with existing `strategy_batch.run_match`
and `resume=True`, retaining all results/logs. Never substitute a Cartesian batch
or reset/delete evidence. The unused `run_control.py` wrapper never launched;
there is no completed four-match control run.

Python: `C:/Users/Andrew/.cache/codex-runtimes/codex-primary-runtime/dependencies/python/python.exe`.
Godot execution requires environment approval; tests always use
`tools/run_regression.py`. No model helper or paid request was started.

## Implemented gameplay fixes

- `campaign/commander/fronts_strategy.gd`: reserve only infantry fitting an empty,
  landed pickup Chinook's seats. An absent/away carrier reserves none. The first
  ground wave coordinates with the first departure; later waves remain possible
  with empty, returning or destroyed transports. Board only the reserved riders.
- Save transport-chain construction funds while a live builder works, with a
  lost-builder escape so replacement purchases remain possible. Save required
  supplier meeting/import and fuel funds instead of repeatedly buying cheaper
  units. Desired Steel shortages, including `in store`, enable Steel trade.
- `campaign/commander/scripted_commander.gd`: save the upfront supplier/import
  price; materials already on the road leave funds available for other units.
- `campaign/commander/match.gd`: Blue included Mine Miners now receive the mine's
  resource, matching Red. This was the confirmed Original Steel-chain defect.
- `tools/two_site_review/world.gd`: retain the previous construction-worker
  bridge and dispatch Red automatic hauling on the existing one-second boundary.
- `campaign/forces_core.gd`, `campaign/forces.gd`, `campaign/hauling.gd`: explicit
  faction building lookups throughout freight dispatch/endpoints/transfers/bay
  capacity, while default view behavior and Blue's combat/sensor building map
  remain unchanged. `world/two_site_start.gd` tags initial prepared buildings with
  their side during rekeying, fixing missing Red ownership tags.
- Dynamic supply plans are saved in tactics. **Save version 101**, no migration.
  Workbook prices and fallback balance numbers were not changed.

## Focused verification already completed

- `test_commander_miner_resources`: both factions' included Iron/Rare-Earth Mine
  Miners retain resource through the real Match completion callback (1.83 s).
- Miner-resource, `test_fronts_strategies`, `test_fronts_blue_commander` and
  `test_world_save`: 4/4 passed in 76 s before the last freight changes. Strategy
  tests include capacity limits, supplier saving, lost-builder funds, saved
  dynamic trade, active-lift save/load and a fresh later ground wave with no
  surviving carrier. The full run is checking the final combined build.
- Final `test_two_site_review_hauling`: passed in 20.89 s. Real Steel reaches both
  factory stores; opposite-side freight does not alter the combat dictionary;
  both economies advance equally. The hauling fixture supplies controlled Steel.
- Final `test_helicopter_two_site`: passed in 186.64 s after freight fixes.
- Shared helper/classifier/export/resume/batch safeguards passed offline; free
  v5 mock pilot, both-side visibility and action-offer checks also passed.
- Existing shutdown ObjectDB/resource warnings remain; do not confuse these with
  a runtime script failure. Earlier failing/aborted diagnostics predate the final
  fixes or corrected acceptance assertions; their outcomes were not relabelled.

Paid-lift acceptance here means **in-game resource payments**, not API spending.
`tests/helicopter_opening.gd` uses normal map entries and no economic grants, but
holds the initial ground waves until both deliveries to isolate the transport
chain. It requires completed Chinook purchase orders, actual carried passenger
IDs reappearing on the ground at the frozen aim, empty carriers and zero rejects.
It does not establish competitive survival or balance. Ground eligibility is
checked separately in the shared/normal-world strategy tests.

Latest diagnostic delivery files in `outputs/helicopter-acceptance-20261129/`:
Original Red/Blue ~430/430 s; Two-site ~760/700 s; Fronts ~520/801 s. The full run
may overwrite these files; use the final source-labelled pass. An earlier Fronts
Blue ~598 s belongs to an earlier variant, archived under `competitive-saving/`.
`outputs/collection-readiness-20261129/execution-documentation-snapshot.json`
preserves documentation-time delivery IDs/timings and hashes.

## Collection preparation completed; collection not cleared

- Revised `planning/collection-plan-v1-draft.md`: one consistent 16-main-group /
  128-run + 4-pilot-group / 32-run matrix; corrected splits, request counts and
  historical-price arithmetic. Prices remain explicitly unverified assumptions.
- `planning/collection-readiness-20261129.md` lists concrete runner/fixture,
  inference, provenance, budget and quality-pilot gaps. Four per-map scenario
  families and a unified model/side/seed runner remain unimplemented.
- Classifier exports now preserve `breach` in structured orders, numeric features
  and the image action panel; comparison format is `commander-comparison-v3`.
  Eleven Python checks passed. Historical Fronts review export: 31 samples,
  nine six-decision windows, explicitly ineligible for training.
- Historical v5 freeze is untouched. Eight of nine source hashes still match;
  Match's two-line gameplay callback is an intentional delta. Removing just those
  lines restores its frozen bytes/hash. Offline comparison confirms the base
  prompt/schema/history5/notes1500/events20 still equal factual v5. See
  `final-gameplay-variant-verification.json` and `match-gameplay-delta.patch` in
  the readiness evidence folder. A fresh full collection fingerprint is required.
- No paid inference, allowance reset, endpoint probe or network price check.
  `REVIEW-FINDINGS-Updated.md` referenced by older notes is absent.

## Working tree and documents

Nothing was staged or committed in this turn. Preserve earlier interface/helper,
Fronts Blue, Two-site construction and model-variance work already dirty at start,
Version 2 design and generated `.uid`/`.import` files. In particular,
`tools/two_site_review/world.gd` and M1 contain both earlier work and this turn's
additions. Do not bulk-stage, revert or attribute the whole dirty tree to this turn.

New tests: `tests/helicopter_opening.gd`, three `test_helicopter_{original,two_site,fronts}.gd`
entry wrappers, `test_commander_miner_resources.gd`, `test_two_site_review_hauling.gd`.
Updated tests: `test_fronts_strategies.gd`, `test_classifier_comparison.py`.
Exporter changes: `tools/classifier_data/{build_dataset.py,prepare_comparison.py,README.md}`.
Current reports: helicopter investigation, strategy follow-up, collection draft
and readiness. Output-only wrappers/assessment scripts are under
`outputs/strategy-followup-20261129/`; do not add them to the normal test suite.

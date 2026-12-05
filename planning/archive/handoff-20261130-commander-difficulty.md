# Commander difficulty handover

Updated 2026-11-30. The five requested attack-lifecycle improvements and a local-defender correction are implemented and verified; both new four-fixture comparisons are complete. Original batch, diagnosis, fuel fix, four-policy and fieldcraft revisions remain preserved. Prototypes remain isolated; main-game integration and general difficulty ordering remain open.

## Resume here

Latest: **`outputs/commander-lifecycle-defence-20261130/project/`**, save **106**, no migration. [Implementation and checks](../../outputs/commander-lifecycle-defence-20261130/README.md); [four matched results](../../outputs/commander-lifecycle-defence-20261130/comparison/report.md). User explicitly requested all five recommendations: bounded regrouping, armor readiness diagnostics/fix, assault priority over optional missions, useful response to unfavorable odds, and consolidation after capture. Implemented in Medium/Hard, preserving Easy. The first implementation and completed comparison remain at `outputs/commander-lifecycle-20261130/`; it revealed both starting southern infantry defenders being mustered north. The correction retains one local infantry defender at each held point while recalling surplus.

**Checks:** five focused suites passed, exact Easy 180-second parity, local-defender controlled check, normal-world timed capture/scheduled decision/executed order/counterattack check, normal paid ISR and exact tactical save/load. Four final matches completed against frozen fieldcraft controls with unchanged starts/workbook/seed/time limit and zero rejected orders. Infantry max regroup 576/536 to **95/92s**; armor first launch none to **371/373s**. Both existing snapshot manifests remain preserved. Match-time source hashes are retained; a test-only Vector2 annotation was corrected afterward and the standard focused suite passed. All gameplay/workbook bytes match the completed matches.

**Functional acceptance passes; strength does not:** final Hard 0 wins / 2 losses / 2 timeouts, versus four fieldcraft timeouts. Both Red Hard fixtures lose; no enemy outpost capture. Blue infantry naturally recaptures its own north point, leaves two infantry, consolidates and resumes the attack. Outpost-seconds before/after: Red infantry 3600/2040.1, Blue infantry 2176.6/2333.5, Red armor 3600/1496.6, Blue armor 3600/3600. Keep isolated. Main gameplay/helper/workbook untouched, no paid calls, integration, full regression, visual playtest or commits.

**One next action:** inspect the two Red losses in the frozen traces and revise defensive allocation/attack preparation before integration. Do not infer a strength ranking from additional capabilities or clean orders.

## Previous fieldcraft handoff (historical)

Latest implementation: **`outputs/difficulty-hard-fieldcraft-20261130/project/`**, copied from the verified four-policy snapshot. [Implementation/reproduction](../../outputs/difficulty-hard-fieldcraft-20261130/README.md); [acceptance record](../../outputs/difficulty-hard-fieldcraft-20261130/checks-verification.json). Save **105**, no migration. User-approved Hard additions: woodland infantry/raid movement; first two extra hub Miners; discovered multiple Oil Wells with capacity-aware paid pipelines; refined-Fuel surplus exports maintaining fleet/queued-unit/air/raid reserves; real ISR scouting with Technical fallback. Shared structured order/helper support is included in the isolated snapshot. Main-game sources, helper, workbook and paid tests remain untouched by this pass.

**Passed:** 11 focused suites, including 32 helper cases, exact Easy 180s parity, prior 450-file policy manifest preserved and new 455-file freeze. An ungranted workbook Hard-vs-Hard match queues both paid hub Miners at opening and completes actual ISR observation at Red 692.15s / Blue 769.15s with fresh reports, no rejected orders and exact tactical save/load (190.25s wall). Controlled normal-world oil checks reveal real sites and grant funds/workforce explicitly: both sides complete paid second wells and pipelines, preserve mid-pipeline saves, increase refined output, enforce per-component capacity and reject stale/hostile/unsupported orders without payment. Woods exposed travel falls 167.20 to 79.30 map units within the detour bound. Fuel boundary checks protect military reserves and pending imports. Existing shutdown resource warnings remain.

**Matched comparison completed:** [report](../../outputs/difficulty-hard-fieldcraft-20261130/comparison/report.md), `comparison/verification.json`, `comparison/evidence.json`. Four new ungranted workbook Fronts games, seed 1, 1800s: infantry rush Hard/Easy and armor Hard/Medium, reversed tier-side assignments. Four preserved prior-policy summaries/traces reused as hashed controls. All new games passed through the regression runner, zero rejected orders, both 455/450-file manifests unchanged. All four before/after games time out; no revised Hard enemy-outpost capture. Infantry launches earlier (181/186s to 71/70s), Red holds both home points throughout, but Blue's time holding territory decreases. Both end regrouping on one withdrawing survivor for 576/536s. Both armor Hard games never launch a ground wave (controls 1430/1181s). ISR completes 28 observations; armor loses/replaces three operators. Blue armor naturally completes two additional wells and two pipelines and reaches 18 Fuel/min from 6; other fixtures complete no extra wells. Twenty-one unique Fuel export orders establish dispatch, not receipts/profit. This is mixed execution evidence, not stronger difficulty ordering.

**Limits:** no broad new balance sweep, full regression or visual playtest. Thirty-second samples can miss short events. Natural oil expansion is now demonstrated in one fixture; discovery remains a prerequisite. No gameplay/helper/workbook changes or paid calls in this comparison; snapshots remain immutable. **One next action: diagnose and fix the attack lifecycle in a new isolated snapshot: bound the straggler regroup wait and explain the armor readiness gate before tuning thresholds. Repeat these same four fixtures against frozen fieldcraft, requiring renewed infantry pressure, actual armor waves, zero rejected orders and preserved Easy parity.** The comparison acceptance check passes; stop this deliverable here.

Previous four-policy comparison remains preserved under `outputs/difficulty-policy-20261130/`: seven focused checks, ten protected comparison jobs, plus independent firing replay passed. Eight revised selected Hard fixtures ended 0 wins / 0 losses / 8 time limits (previously 0 / 6 / 2), all 2-2; completed scouts 3 to 23 and four missing ground waves launch. No hub arrival/damage or extra/contested mine orders were observed. These results describe that prior revision, not the new fieldcraft snapshot.

Preserve the original `outputs/difficulty-work/` (36 matches and six-loss diagnosis), `outputs/difficulty-fuel-20261130/`, `outputs/difficulty-policy-20261130/`, and current `outputs/difficulty-hard-fieldcraft-20261130/`. Two interrupted comparison attempts are retained under `comparison/attempt-1/` and `attempt-2/` with explicit stopped status; neither contributes completed matches. They exposed construction-saving starvation and scouts driving into defended capture points, both corrected and independently exercised before the final batch.

## User decisions and authorization

- Difficulty is separate from strategy. Easy preserves the existing opponent exactly.
- Medium adds raids against the enemy main economic hub, mines behind held outposts, better equipment, and fortifies held outposts.
- Hard adds reconnaissance-supported ground/air attacks, troops securing contested deposits before mining, surplus exports, and occupied trench stages toward enemy outposts.
- Trenches must be available to all commanders, including model providers. Easy need not choose to build them.
- User authorized free scripted batches concurrently with paid testing. This task authorizes no paid inference calls.
- User explicitly authorized executing all four policy recommendations in the follow-up. Threshold choices are experimental; no combat/price/resource-grant tuning or main integration was authorized by implication.

## Isolation and source ownership

The original prototype lives under `outputs/difficulty-work/project/`; the fuel-only copy under `outputs/difficulty-fuel-20261130/project/`; the four-policy revision under `outputs/difficulty-policy-20261130/project/`; the current revision under `outputs/difficulty-hard-fieldcraft-20261130/project/`. Each copied workbook/source set is preserved separately. Main-game gameplay sources, workbook, paid runners and model interface were not modified by this work. Other sessions have changed the main tree since copying; review and merge individual changes, never copy a whole snapshot back.

`outputs/` is ignored by Git: preserve these local artifacts explicitly before moving work to another computer. Planning files are in the main tree. There are many unrelated dirty/untracked files; do not restore, stash, stage or commit them as part of this handover.

## Fresh-session starting point

Implementation is finished and focused acceptance has passed; no gameplay edits are pending. Read this handoff, then the latest snapshot README and `checks-verification.json`. The machine-readable change inventory is in that verification file; `source-hashes.json` freezes all 455 files. Keep the accepted snapshot immutable when trying further policy changes.

The small fieldcraft comparison is complete under `outputs/difficulty-hard-fieldcraft-20261130/comparison/`. Its README records reproduction, acceptance and sampling limits; `run.py --check` verifies source manifests without launching games. Preserve this evidence and use it as the control for the next isolated attack-lifecycle revision. Do not rerun historical drivers into the same output folders. No comparisons are running.

Use `tools/run_regression.py` inside the selected snapshot for checks. The reproducible focused command is in its README. On this machine Python is `C:/Users/Andrew/.cache/codex-runtimes/codex-primary-runtime/dependencies/python/python.exe`; the regression runner locates Godot. Sandbox child-process denial requires normal tool escalation, not a different test entry point. Prior comparison scripts contain paths to their own snapshots: inspect and adapt a new driver before running; do not accidentally rerun or overwrite historical outputs. No tests or comparisons are running on behalf of this handover.

No paid restart, main integration, staging or commit is requested. Full regression and visual playtest remain outstanding before integration. Preserve the separate current main-tree model-helper work when eventually merging the snapshot's shared Orders/helper changes.

## Completed batch

36 matches: six strategies (`infantry_rush`, `armor`, `air`, `helicopter_flank`, `turtle`, `drone_raid`), each difficulty pair in both side assignments, matching strategies on both sides. Fronts seed 1, 1800 simulated seconds, two below-normal-priority jobs, same starting resources and copied workbook. Driver exited successfully; no rejected orders reported. Godot shutdown resource warnings remain.

| Tier | Wins | Losses | Time-limit appearances |
|---|---:|---:|---:|
| Easy | 6 | 2 | 16 |
| Medium | 3 | 1 | 20 |
| Hard | 0 | 6 | 18 |

27/36 matches timed out. Each timeout appears for both participating tiers. Fixed seed and small samples limit conclusions; the intended ordering is not established.

Evidence paths:

- `outputs/difficulty-work/batch/results.json`: all completed match results.
- `outputs/difficulty-work/batch/<strategy>-<red-tier>-vs-<blue-tier>.json` and `.log`: per-match summaries and logs.
- `outputs/difficulty-work/assessment.md`: generated aggregate report.
- `outputs/difficulty-work/baseline-easy/`: pre-change 180-second balanced mirror.
- `outputs/difficulty-work/baseline-hashes.json` and `implemented-hashes.json`: source manifests. `report.py` rewrites the implemented manifest, so preserve it before editing source.
- `outputs/difficulty-work/README.md`: implementation and verification notes.
- `outputs/difficulty-work/diagnosis/`: external read-only probe, six replay summaries/logs, 30 s observations/order books/trade/mining samples, extracted `evidence.json`, and `verification.json` confirming six exact replays and unchanged manifest.

## Current revision implementation map

- `campaign/commander/difficulty_strategy.gd`: shared two-slot defender/guard allocation with staging/wave core and recalls; preserved native strategy/transport; delayed development/air; bounded construction fund; usable/funded mine projects and temporary guards; queued-input replacement and next-round export reserves; scout lifecycle; wave/air coordination, mission execution counters and saved state.
- `campaign/commander/fronts_commander.gd`: difficulty-only reconnaissance waypoints derived from Technical sight radius and public objective geometry.
- `world/world_save.gd`: isolated v104, no migration.
- New `tests/test_commander_policy.gd`, `test_commander_policy_recon.gd`, `test_commander_policy_lift.gd`; existing `tests/helicopter_opening.gd` gains tier/step parameters with original defaults preserved. Other existing tests reused.
- `outputs/difficulty-policy-20261130/comparison/`: independent read-only normal-world probes/runner, frozen manifests, matched summaries, execution evidence and detailed firing replay. No provider replacement or economic grants.

## Original prototype implementation map (relative to outputs/difficulty-work/project)

- `campaign/commander/difficulty_strategy.gd`: new Medium/Hard Fronts strategy; hub raids, mining, defence, recon/air gating, contested guard, exports, saved tactical state.
- `campaign/commander/fronts_commander.gd`: tier selection per faction, save restoration, shared legal defensive sites, difficulty-only hub/deposit waypoints.
- `campaign/commander/orders.gd`: shared trench catalogue, validation/execution, actual 5 m piece cost.
- `campaign/commander/match.gd`, `tools/two_site_review/commander.gd`: trench sites for Original and Two-site; derived strategy fixture inherits the latter.
- `tools/commander_helper/primer.md`: trench order documentation; existing response schema already accepts a work string.
- `tools/fronts_match.gd`: tier arguments, metadata and exported tactics in summaries.
- `world/world_save.gd`: isolated save version 103; main was 102 at snapshot. No migration.
- `tests/test_commander_difficulty.gd`, `tests/test_commander_trenches.gd`: focused integration checks.

Tier selection currently exists on Fronts only. Shared trench capability covers Original, Two-site and Fronts on both sides and all provider types. It is still isolated: models in the main project do not yet receive this capability from these changes.

Hard uses at most eight forward 5 m trench pieces per held outpost, with construction/occupation gates. Raids withdraw at half strength or 240 s. Air/recon gating has a 180 s fallback. These values are experimental. Hard also changes composition to include Apache and disables Chinook transport; consider this when diagnosing poor performance, without assuming it caused the losses.

## Checks actually passed

- Exact Easy balanced mirror parity over 180 s: every recorded simulation field matches baseline, excluding wall time and added metadata. This does not prove parity for every strategy/map.
- `test_commander_difficulty`: normal Fronts tier selection, both-side paid/completed trenches, provider execution, save/load and Hard tactical state.
- `test_commander_trenches`: both sides on Original and Two-site offer, pay for, complete and track trenches; unknown sites rejected.
- Existing `test_fronts_blue_commander`, `test_commander_parity`, `test_commander_helper`.

Six full observational replays through `tools/run_regression.py::run_suite` also passed: all original fields except wall time match, including final tactics; implemented source/workbook manifest unchanged. The final offline extraction assertions passed. No full regression or visual playtest ran. Feature counters alone remain insufficient; the diagnosis now measures execution from observations/order histories. Behavioral acceptance criteria in `planning/commander-difficulty.md` remain open, with failures recorded in the diagnosis.

## Next action and tools

Four-policy correctness, fieldcraft correctness and the four-fixture fieldcraft comparison are verified. Next diagnose/fix the attack lifecycle in a further isolated snapshot as specified at the top. No numerical combat/price tuning started. Hub raids and additional/contested mineral mining remain open; natural extra oil is demonstrated in Blue armor only. Full regression and visual playtest are required before integration; check current paid-test status before touching shared gameplay/interface changes. Use the current snapshot's README and comparison runner, not the older `difficulty-work/run.py` modes, to reproduce this revision.

Python is not on PATH. Use:

`C:/Users/Andrew/.cache/codex-runtimes/codex-primary-runtime/dependencies/python/python.exe`

Godot:

`C:/Users/Andrew/AppData/Local/Microsoft/WinGet/Packages/GodotEngine.GodotEngine_Microsoft.Winget.Source_8wekyb3d8bbwe/Godot_v4.7.2-stable_win64_console.exe`

`outputs/difficulty-work/run.py` has `batch`, `easy` and `check` modes. Its current `check` selection is only `test_commander_trenches`; earlier passing tests are listed above. `report.py` can regenerate the aggregate. Do not rerun `create_snapshot.py`: it would overwrite the implementation.

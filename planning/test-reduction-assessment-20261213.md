# Test reduction assessment — December 13

Yes: reduce repetition and routine execution cost. Do not delete the suite tree to save disk space; it occupies only **2.51 MiB**. This assessment changes no tests.

## Baseline actually measured

- **249 suites:** 213 normal non-soak, 36 soak.
- **213/213 normal suites pass**, four workers, **1,370.9 s / 22m51s**; C# build has zero warnings/errors.
- Checked source hashes did not change during that run.
- 164 suites directly load the normal world; others inherit a fixture or test rules/tooling without one.
- Six suites reference the development review world. A reference is not proof of redundant coverage: `test_commander_trenches.gd` also tests shared order validation, stale requests and exact charging.
- A simple exact-body scan found no duplicate functions with at least ten noncomment lines. The useful overlap is shared setup and contracts, not whole duplicate files.

Evidence: `outputs/comprehensive-assessment-20261213/test-map.json`, `code-metrics.json` and `regression/results.json`.

## First reductions, in priority order

### 1. Consolidate the generic save-version guard

Examples of repeated guards:

| Suite | Generic assertion |
| --- | --- |
| `test_anti_air.gd:621` | Old development save rejected |
| `test_artillery_deployment.gd:186` | Previous development saves rejected |
| `test_cargo_truck.gd:270` | Prior save version refused |
| `test_faction_artillery.gd:189` | Older development save rejected |
| `test_faction_movement.gd:135` | Previous version rejected |
| `test_ground_ranges.gd:134` | Previous development saves rejected |
| `test_ground_damage.gd:123` | Old development save rejected |
| `test_fuel_rebalance.gd:119` | Old development save rejected |
| `test_health_rebalance.gd:163` | Previous development save rejected |
| `test_miner_orders.gd:45` | Older development save rejected |
| `test_placement_precision.gd:51` | Previous development save rejected |
| `test_oil_pipeline.gd:248` | Prior development save rejected |
| `test_rail.gd:364` | Prior version refused |
| `test_train.gd:497` | Prior save version refused |
| `test_uav_allocation.gd:107` | Previous development saves rejected |

`test_world_save.gd:139` already tests malformed/missing/old/incomplete saves and verifies failed loads leave state unchanged. Extend that existing case table to include `WorldSave.VERSION - 1` and a future version, then remove only the repeated generic guard blocks above. This is at least 30 test lines of repetition, not fifteen removable domain suites.

**Keep** domain-specific payload checks: ammunition/cooldowns, RNG continuation, queues, research progress, site state, formation ownership and UI state. Those detect omissions a generic version check cannot.

Acceptance: central save tests reject current-minus-one, old zero and future versions without mutation; all affected domain suites still pass. This mostly reduces maintenance, not wall-clock time.

### 2. Put full-match progression in soak

`test_two_site_scripted_construction.gd:36` runs up to **21,600 world ticks** to wait for natural Iron Mine completion and Steel Mill ordering. `test_fronts_blue_commander.gd` includes up to five simulated minutes to wait for engagement/capture. These are valuable progression checks, not small unit cases.

Move their long progression parts to the existing `SOAK` selection, keeping short order/observation contracts in their established domain suites. Current measured durations are **50.25 s** and **53.98 s** respectively under four-worker load. Their combined 104.23 suite-seconds are not a promised 104-second wall-clock saving, because suites run in parallel.

This follows AGENTS.md's existing rule for multi-minute play-outs. Moving two whole suites without splitting would change the default count **213 → 211** and soak **36 → 38**, while retaining every assertion for milestone runs. Prefer preserving a short normal-entry contract if it is unique.

Acceptance: the normal commercial job still checks start-up, legal orders and both factions; the soak job continues to prove natural economic progression and combat/capture. Do not remove the long checks entirely.

### 3. Separate the clearly research-only Python checks

Start with `test_classifier_validation.py`, `test_classifier_comparison.py`, and `test_experiment_resume.py`. They validate model/dataset tooling or paid-experiment resume logic, not the exported game's scripted skirmish. Keep them in a research job or the recoverable research checkout, run when those tools change.

Combining this separation with the two soak moves would leave **208 default suites**, with the five suites still available in their explicit jobs. This is a concrete first cut, not a claim that every remaining suite is minimal. It also helps replace the heavy local research environment with a small commercial build/test environment.

Do not automatically discard helper budget, recorder flush, runner termination or shared commander tests: they protect real tooling/data contracts while those tools remain supported.

Acceptance: research-tool changes still trigger the research job; commercial source builds and its selected tests run without loading the classifier datasets/checkpoints. Keep the current runner as the entry point; no new test framework is needed.

### 4. Consolidate historical catch-all assertions into domain suites

Review `test_playtest_batch2.gd`, `test_playtest_slice4.gd`, `test_playtest_nov26.gd`, `test_open_issues_nov26.gd` and `test_review_fixes.gd` assertion by assertion. Their dated names mix unrelated fixes. Some now overlap dedicated training, Chinook, production, orders and HUD suites; other checks remain unique.

For each moved assertion, record its old location, destination and the bug it detects. Remove a catch-all file only when that map accounts for every unique assertion. Use the current shared fixture pattern where appropriate and reset state between cases. Do not merge several large UI suites into one giant slow suite.

Acceptance: one owned domain test catches each original regression through the same public entry point. A smaller file count alone is not acceptance.

## Keep these protections

Workbook parity; C#/GDScript kernel parity; valid save/restore and failed-load nonmutation; both faction/resource charging paths; current world input/selection/production controls; visibility/fog and command validation; isolated commercial pack/startup checks. Rule tests and normal-world entry tests are complementary.

Use focused suites during routine changes, the existing smoke set for shared rules, the complete commercial regression at milestones and soak for long play-outs. The full 22m51s run is a baseline, not a reason to run all 213 suites after every small edit.

No test or assertion was removed in this assessment. The proposed first cut is five default-job moves plus fifteen generic-guard consolidations; wider reductions need the assertion map described above.

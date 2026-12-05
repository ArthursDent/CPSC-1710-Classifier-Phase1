# Helicopter-flank opening investigation — 2026-11-29

The original investigation below identified shared infantry reservation and infrastructure failures. The follow-up fixes now complete first passenger delivery on both sides of all three maps in an isolated, ordinary-economy acceptance fixture. This establishes execution, not competitive balance; the full regression and targeted balance matches are still running at this update.

## Historical observed openings (before fixes)

Fresh helicopter-flank mirrors, workbook loaded, no extra grants, normal batch entry points, 900 simulated seconds per map. Original and Two-site use combat seed 2711; Fronts uses its normal seed 1. Each world tick is 1/60 s. This differs from the existing Fronts batch's 0.05 s stepping, so these are diagnostic runs, not matched balance controls.

| Map | Red first Chinook / load / delivery | Blue first Chinook / load / delivery | Ground wave |
|---|---|---|---|
| Original | None by 900 s | None by 900 s | Both massing throughout; zero formations sent |
| Two-site | None by 900 s | None by 900 s | Both massing throughout; zero formations sent |
| Fronts | ~470 / 480 / 650 s | ~520 / 520 / 700 s | Both attack and regroup; largest sampled wave four formations |

Delivery is established by the same passenger IDs first appearing in the carrier's cargo and then reappearing in the ground roster within 40 units of the frozen landing aim, with the carrier empty at that aim. Both Fronts Chinooks return to pickup and depart with another two companies. The first lift is not stuck in boarding or flight. Instantaneous board/land/unload actions are absent from the retained order book, so order history alone would incorrectly suggest no delivery.

Fuel stock never falls below 100 in these traces. No stuck boarding reservation remains at the final sample. At ~890 s, Fronts has 25 Red and 24 Blue infantry companies on the ground; Original has ten each, Two-site 27 Red and 30 Blue. These are roster counts, not combat strength or proof that all are idle.

## Historical construction diagnosis (before fixes)

A second fresh trace runs Original and Two-site for 300 s with building progress, construction offers and builder observations saved every ten seconds (`infrastructure.json`, same seed 2711).

**Two-site has an integration bug.** Both Iron Mines retain their full 45 s construction time at the last sample (~290 s). Their Bulldozers are stopped only 7.92 units from the sites, within the 30-unit construction reach. Steel Mill offers say `Needs Iron Mine`; Helo Factory offers say `Needs Steel Mill`.

[`Orders._structure`](../campaign/commander/orders.gd) sets the worker's `build_project`. [`Match._builders`](../campaign/commander/match.gd) reads that field, but this fixture deliberately uses normal world production stepping instead of Match's economy loop. [`world.builder_workers`](../world/world.gd) reads `build_queue` or `repair_project`, not `build_project`. The review world's site loop supplies those world workers, so neither scripted builder attends its project. Fronts already has the needed integration pattern in `fronts_commander._blue_builders`, which connects scripted projects to world queues. This explains the unchanged Iron Mine progress without assuming a funding or path failure.

**Original's early bottleneck differs.** At ~290 s both Iron Mines are complete, both builders are idle, each side has ~198g, and the Steel Mill offer says `Needs 250g`. Helo Factory correctly requires the missing Steel Mill. This proves the early delay is funding at that sample; it does not establish why the whole 900 s opening never fields a Chinook. The earlier seed-1 mirror eventually lists a Steel Mill but no Helo Factory. Its later placement, construction and funding state needs a separate targeted checkpoint if the common infantry/gate fixes do not resolve that opening. Do not apply Two-site's diagnosis to Original.

## Historical shared commander behavior (before fixes)

In [`fronts_strategy.gd`](../campaign/commander/fronts_strategy.gd), `_waves` changes **every** infantry company within `HOME_RADIUS` (60 units) of pickup to role `lift`. There is no capacity limit and the reservation applies even before a Chinook exists or while it is away. The superclass builds ground waves only from role `combat`, so the reserved companies also miss its ordinary holding behavior. On Original and Two-site pickup is near home, removing most home infantry from the ground pool. On Fronts pickup is at the rear hub and home is a forward outpost: the initial forward army can fight while new hub infantry accumulate for a two-company shuttle.

The same method temporarily sets `attack_at = INF` while massing unless a currently observed Chinook has cargo. This makes a loaded transport a prerequisite for every new ground wave. It does not remember a successful earlier lift, permit a ground response while the carrier returns, or recover when the transport chain never completes. The superclass tests readiness before `_air`'s board orders execute, adding at least one decision of delay after boarding.

The transport selects riders within pickup radius, excludes active wave/garrison/boarding members, and persists a frozen landing aim. Those mechanisms work in the Fronts trace. A further source-level risk remains: `_boarding` only clears when a rider/carrier disappears or the carrier is airborne; a failed walk with both units still present and the carrier landed could retain a reservation. That failure was **not observed** here.

## Implemented execution follow-up

- **Lift reservation and ground coordination:** the shared strategy reserves only infantry that fit the capacity of an empty, landed Chinook at pickup. An absent/away transport reserves no fresh infantry; excess troops remain eligible for ground waves. The first wave coordinates with the initial lift aim. Once that sortie has begun, returning, empty or lost carriers do not reimpose the old current-cargo gate on later waves. The separate normal-world `test_fronts_strategies` assertion releases fresh ground infantry after a lift even with no surviving carrier.
- **Infrastructure and spending:** the Two-site review world bridges scripted `build_project` workers into normal production with existing completion/interruption handling. Transport personalities save the next infrastructure payment while construction proceeds; a missing builder releases that saving restriction so a replacement can be bought. Fuel supplier meeting/import payments and Steel supplier/import payments save their required funds instead of losing them to recurring unit purchases. The Steel shortage trigger recognizes both `Needs ... Steel` and `Needs ... Steel in store`. Dynamic trade plans survive save/load; development save version **101** rejects old saves without migration.
- **Original Miner root cause:** Blue's included Mine Miner had no resource tag in the shared Match production-completion callback and mined Gold even when created by an Iron Mine. The callback now uses `Mining.resource_of_mine(done.get("kind","gold_mine"))`, matching Red. `test_commander_miner_resources` checks both sides and both Iron/Rare-Earth Mine completions through the normal Match economy callback; passed in 1.83 s.
- **Two-site delivered materials:** normal physics advances both freight rosters but the automatic dispatch originally ran only in the final Blue view. The review world now dispatches Red hauling as well. Side-aware building resolution and initial-building ownership tags let Red freight resolve its own factory, without merging Red buildings into Blue's combat/sensor dictionary. `test_two_site_review_fixes` (hauling case) verifies actual Steel reaches both factories, separate building lookup and equal economy-step counts; passed in 20.89 s. It supplies controlled Steel stock to exercise hauling, unlike the no-extra-grant lift fixture. No second economy tick or combat-building dictionary merge was added.

## Current passenger-delivery acceptance

The shared fixture in [`tests/helicopter_opening.gd`](../tests/helicopter_opening.gd) uses each map's normal batch/world entry, workbook prices and ordinary production/fuel/material payments. Here ?paid? means **in-game resources**, not API spending. It adds no economic grants or free transport. It deliberately holds first ground waves (`push_after = 1800`) until both actual deliveries are observed, preventing an early ground victory from censoring the lift check. It therefore measures the production/transport chain under that isolation, not competitive attack timing. Ground-pool eligibility and later-wave behavior are checked separately.

| Map | Red first confirmed delivery (simulation s) | Blue first confirmed delivery (simulation s) | Evidence |
| --- | --- | --- | --- |
| Original | 430.017 | 430.017 | [original.json](../outputs/helicopter-acceptance-20261129/original.json) |
| Two-site | 760.017 | 700.017 | [two_site.json](../outputs/helicopter-acceptance-20261129/two_site.json) |
| Fronts | 520.017 | 801.017 | [fronts.json](../outputs/helicopter-acceptance-20261129/fronts.json) |

These values were read from the current JSON files at documentation time; acceptance reruns may overwrite those diagnostic files. Delivery requires the same passenger ID to be observed in the carrier's cargo and then back in the ground roster within 40 units of its frozen aim, with the empty carrier within 12 units. The test also requires a completed ordinary Chinook purchase order and zero rejected orders on both sides. It stops after both deliveries; `ground:{}` in these isolated recordings is expected and is not evidence of a failed wave.

Focused validation before the final freight changes: `test_commander_miner_resources`, `test_fronts_strategies`, `test_fronts_blue_commander` and `test_world_save` passed 4/4 in 76 s. Final dedicated hauling passed (~21 s) and final Two-site lift passed (~187 s). Logs reside in `outputs/regression/selected/`; earlier diagnostic logs in the acceptance folder may predate the final fixture. These results are local execution evidence. The **236-suite full run and exactly 16 targeted post-fix balance matches are ongoing**; no final result is claimed here.

Workbook prices remain unchanged. Eight of the nine historical v5 baseline source hashes remain identical; Match's intentional Miner callback fix changes its hash. Shared prompt/schema/memory remain factual v5, verified offline. Preserve the historical freeze and create a fresh full collection fingerprint. Details: [collection readiness](collection-readiness-20261129.md), `outputs/collection-readiness-20261129/final-gameplay-variant-verification.json` and `match-gameplay-delta.patch`. No paid inference or allowance reset occurred.

## Next action

Finish the already-running full regression and 16 targeted matches, assess their actual errors/rejections/outcomes and record the final results. Use competitive, ungated matches to judge timing and balance; the isolated delivery fixture cannot establish strategy win rates. Do not rerun all 108 historical matches automatically or change workbook prices before interpreting that evidence. Formal model collection still requires the separate fixture/runner, provenance, quality-pilot and authorization gates in the [collection draft](collection-plan-v1-draft.md).

## Historical investigation evidence and limits

- [`trace.json`](../outputs/helicopter-openings/trace.json), [`summary.json`](../outputs/helicopter-openings/summary.json), [`analyze.py`](../outputs/helicopter-openings/analyze.py), and the executed [`trace_openings.gd`](../outputs/helicopter-openings/trace_openings.gd).
- Main diagnostic ran through `tools/run_regression.py`: 1/1 completed, 861.41 s wall, no runtime script errors. Existing shutdown resource warnings appeared. This is an observational probe, not a tactical acceptance test.
- Infrastructure diagnostic also completed through the runner: 1/1, 136.50 s wall. [`infrastructure.json`](../outputs/helicopter-openings/infrastructure.json), [`trace_infrastructure.gd`](../outputs/helicopter-openings/trace_infrastructure.gd) and `infrastructure-run.log` preserve it. Both temporary diagnostic scripts were archived under outputs rather than left in the normal regression suite.
- Original/Two-site's earlier seed-1 mirror timelines also show no Chinook or attacking phase through 1800 s. Original adds Iron Mine and Steel Mill but no Helo Factory; Two-site adds Iron Mine but no Steel Mill/Helo Factory. Those timelines count buildings whether finished or unfinished, so they do not identify the construction blocker by themselves.
- One mirror opening per map does not explain every non-mirror loss or establish competitive strength. The initial investigation changed no gameplay, workbook, save version or paid-model configuration and ran no new balance batch. The implementation follow-up above is a later source/save-version change; do not apply this historical statement to it.

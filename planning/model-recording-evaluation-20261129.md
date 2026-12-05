# Completed model recording evaluation — 2026-11-29

Neither model won. Mini demonstrated recovery and longer survival in this pair of games; GPT-OSS demonstrated an enemy-outpost capture. These are different observed strengths, not a statistically supported model ranking.

This is the requested offline evaluation of the [final handover](archive/handoff-20261129-model-tests.md). Acceptance: reconcile every Blue order in both completed recordings, verify purchases against final production, trace captures and sampled movement/assignments, and separate interface limits from tactical interpretation. Passed. No paid calls, runner launches, gameplay edits or allowance resets.

## Comparable setup and results

Normal Fronts, model Blue versus infantry-rush Red, medium effort, 10-second synchronous decisions, 1800-second limit, factual v5 interface and unchanged workbook. No additional grants or coaching. Each model has only one completed game; the initial infrastructure failure and interrupted mini attempt remain separate evidence.

| Measure | GPT-OSS-20B | GPT-5.4-mini |
| --- | ---: | ---: |
| Outcome | Lost at 664.65 s | Time limit at 1800.05 s |
| Decisions | 67 | 181 |
| Accepted / issued orders | 77/80 (96.25%) | 167/169 (98.82%) |
| First accepted purchase | 100 s | 270 s |
| Accepted unit purchases | 18 infantry, 3 anti-armor | 61 infantry, 6 Technicals |
| Completed production at finish | 21 | 66 |
| Enemy outposts captured | red_north once | None |
| Home outposts lost / recovered | 2 / 0 | 3 / 3 |
| Final Blue / Red formations | 24 / 36 | 29 / 63 |
| Final Blue / Red recorded losses | 11 / 13 | 51 / 31 |

Purchases mean accepted queue orders, not completed units: mini's final production count is one below its accepted purchases. Formation totals include support/logistics units; they are not combat-force counts. The two legality percentages exceed the proposed 95% order threshold, but do not clear the other formal collection gates or demonstrate winning play.

## GPT-OSS: early pressure, delayed home defense

- At t=0 it sent both starting infantry and both Technicals on each lane toward the corresponding enemy outpost. It retained engineers/support rather than a dedicated starting infantry garrison at home.
- Production began at 100 s. All 21 accepted purchases completed. This directly rules out the earlier historical pilot's failure to purchase as the explanation for this game.
- At 110 s it tried to breach with `blue_north_T-13` and `T-19`, which are Engineer Technicals. Both orders were correctly rejected: `Select your Breaching Vehicle`. No valid breach order followed.
- It captured red_north at 233.85 s. At 240 s, the two starting northern infantry were physically at the capture point, with their orders completed: capture follow-through was real.
- Reinforcements were still walking from the rear hub. For example, `blue_hub_R-81` moved from about (474, 711) at 240 s to (761, 834) at 340 s; the latter observation still showed its southern movement order active. An issued reinforcement order did not mean immediate presence at the enemy outpost.
- It lost blue_north at 351.15 s and red_north at 395.1 s. At 340–350 s it redirected the captured-outpost infantry toward red_south. The reviewed orders first explicitly targeted blue_north for defense at 530 s, about 179 s after its loss. The final home-outpost capture ended the game at 664.65 s.

Interpretation: it generated credible opening pressure, but reinforcement travel and repeated offensive redirection left its home defense too late in this match. Actual movement and one completed capture argue against a general movement/capture execution failure. They do not establish that every route or tactical choice was effective.

## Mini: recovery succeeded; offensive concentration remained weak

- At t=0 it attacked each enemy outpost with one infantry and one Technical, holding the other infantry/Technical and engineers locally. At 150/160 s it committed the remaining starting infantry/Technical pairs to the respective attacks.
- It bought nothing until 270 s. Immediately before those first two purchases, it had about 1104 gold and only one starting infantry formation left in its observation. Its 240 s annotation still said to continue existing assaults. This is recorded underinvestment during the opening, not evidence of a blocked purchase interface.
- It then bought 61 infantry and six Technicals, completing 66 units. It recovered blue_north at 618.1 s after losing it at 343.7 s, and blue_south at 850.05 s after losing it at 654.35 s. A later southern loss at 1387.95 s was recovered at 1446.8 s.
- At 860 s, fifteen infantry were physically stacked at blue_north. At 950 s thirteen remained exactly at the northern capture point while two others were nearby; the model sent a smaller northern detachment forward and kept most of that garrison.
- Its 860 s southern attack selected twelve infantry spread along the reinforcement route. At 950 s those units were still dispersed from approximately x=426 to x=975, short of red_south at x=1515. The recorded attack was a moving column rather than twelve infantry already concentrated at the objective.
- At 1800 s, seven infantry remained exactly at blue_north and five were within about two map units of blue_south. Other infantry were still on the approach to the enemy outposts; none of its capture events concerned an enemy outpost. It ended with about 398 gold and substantially more recorded losses than Red.

Interpretation: mini reacted to ownership changes and successfully restored home control. Its delayed opening purchases, retained garrisons and dispersed reinforcement stream are plausible contributors to weak offensive pressure. This recording alone cannot assign causality or show that a different force mix would win. A timeout with both home outposts is survival, not a near-win established by the evidence.

## Interface and rejection findings

GPT-OSS's third rejection was a 380 s infantry purchase with less than 50 gold. Mini's 420 s rejection named unavailable `blue_north_R-120`; the actual produced unit later appears as `blue_hub_R-120`. These are model order-selection errors in the record.

Mini's 1460 s rejection deserves separate treatment. Its observation listed `outpost:blue_south` as Blue-owned, but `defend_position` with that ID returned `Unknown target outpost:blue_south`. Source inspection explains the ownership dependency: `FrontsCommander.observation()` places enemy-held points in `objectives` and friendly-held points in `holds` under `hold:<site>` aliases. `Orders.resolve()` resolves objectives and hold aliases, but does not resolve the public `outposts` array. The available targets therefore omitted that `outpost:` ID after recapture, although the same ID had worked while enemy-held.

This is a public-ID/command-target usability inconsistency, not evidence of an accepted order failing to move. The order was outside that decision's advertised legal target set; an existing `hold:blue_south` alias could express the position. Preserve the rejection in the measured result, but do not attribute all rejection counts solely to tactical competence. One rejected defense order after recapture cannot explain the whole absence of enemy captures.

Recommended next technical action, before another paid comparison: make public outpost IDs consistently usable as movement targets across ownership changes, with free normal-entry checks for attack/defend and capture/recapture. This is a proposed interface change, not implemented here; it would require refreshed interface fingerprints and should not be silently pooled with v5 results. Keep these recordings immutable.

## Evidence, checks and handover

- [Offline evidence extractor](../outputs/fronts-winseek-20261129/evaluate_recordings.py) parsed both completed recordings and asserted 1:1 order/execution alignment, expected decision/acceptance/rejection counts, terminal records and enemy-capture totals. It passed using the local Python runtime.
- [Evidence JSON](../outputs/fronts-winseek-20261129/evaluation-evidence.json) includes SHA256 hashes of the four input files per match, capture events, final outcomes, rejections and sampled complete unit observations. [Order timeline](../outputs/fronts-winseek-20261129/evaluation-orders.jsonl) contains all 249 issued Blue orders with feedback and annotations.
- Raw evidence: `data/matches/fronts-winseek-20261129-phase-1-match-2/` and `data/matches/fronts-winseek-20261129-phase-2-match-2/`. Evaluation uses recorded observations/state and source inspection; no visual replay, new simulation, full regression or provider billing reconciliation was performed.
- Existing handover verification remains unchanged: full regression 236/236 predates the narrow malformed-type guard; that guard has separate focused checks. No new gameplay verification is claimed by this review.
- Conservative retained spending remains **$4.212407879 / $5**, including uncertain reservations. No paid continuation is authorized. The initial failed/interrupted attempts remain excluded from competitive outcomes, and all exploratory recordings remain training-ineligible.

One next action: discuss this evaluation with the user and agree whether to address the public-outpost target inconsistency before defining another experiment. No model ranking, balance certification or formal collection approval follows from this pair.

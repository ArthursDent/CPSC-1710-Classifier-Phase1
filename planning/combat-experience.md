# Combat experience and Ridge Pass

Decisions agreed December 15, 2026. Work in this order. Check each phase through the world before moving on.

## 1. Player control and fire superiority

Right-click moves or captures in context. Attack Move engages contacts. Ctrl + right-click or Bound orders alternating movement and overwatch. F suppresses, C seeks cover, Prone holds the current spot and V falls back. Players select and direct separate groups for a flank. No automatic Left Flank or Right Flank formation. Show suppression becoming PINNED, and a black edge on the protected side of a settled unit. Players judge the engagement from its results. Show a suggested maneuver route only in the tutorial.

Use the existing workbook suppression window, momentum ratio, pin threshold and wait limit. Compare weighted outgoing fire across both halves of the window. Pinned opponents can release a drill early. Pinned movers cannot go. A contested drill can proceed at timeout, but sustained opposing superiority or a pinned moving group interrupts it. Check order replacement, save/load and recovery as well as the initial transition. No global damage increase.

## 2. Ridge Pass terrain and cover

First walk the current hills and woods arenas in the playable world. Mark places where visible slopes, tree lines, structures or routes disagree with simulation cover. Preserve the current arenas and record before/after map positions and sight lines.

Proposed cover work, in priority order

1. Test intervening elevation against the actual terrain surface. Let a fold hide a unit even if both endpoints are on open ground. Use the same result for sight and direct engagement, with a stable edge at the crest. Check both directions, moving observers, buildings and the cost at full unit count.
2. Give physical cover a physical direction. A wall or parked vehicle should protect the side it occupies, and the black mark should agree. Check both sides and remove the benefit as the obstruction leaves. Keep the strongest valid cover only. Do not assign an artificial direction to all-around shelter.
3. Improve cover selection on a bound. Compare reachable ground, distance from the ordered route, occupied spaces and protection at the destination. Avoid sending a whole selection to the same spot or back across exposed ground for a tiny improvement.
4. Separate woodland concealment from protection. Compare a settled unit at a wood edge, a moving unit under trees and a unit in open ground. Preserve readable transitions on entry and exit.

Playtest before tuning. A useful route should change where contact happens and how much strength reaches the objective. Open ground should still have a role. Check that the terrain is readable at normal zoom without route highlighting.

### Ridge Pass redesign

The December 15 continuation authorizes large changes to the layout. Use the current map as a baseline. Start with the central objective and its immediate approaches so the first terrain change can be tested with the existing infantry and mixed groups.

- Give the central approach a short, exposed lane with room for vehicles. Compare it with a longer approach hidden by a continuous fold. Break the shelter before the objective so using the route still requires a decision about where to emerge.
- Shape the woodland edge to give infantry several places to pause and fire. Keep a visible clearing between the trees and the objective so reaching the woodline does not settle the fight.
- Keep a connected vehicle bypass and test its travel time against the direct lane. Use larger elevation changes and natural sightlines that a player can read at normal zoom.
- Assess the approaches from both outposts. Measure travel time, first contact, casualties before reaching the capture area, and routes actually taken by infantry and mixed groups. Keep route highlighting for the tutorial.

### Current map baseline

Ground sight and direct fire already share the rendered height ray. It samples every 5 m or less, with both endpoints 1.7 m above the terrain. Keep that rule as the baseline for the redesign.

Ground infantry sight lines sampled east–west inside the existing trial arenas, on a 5-map-unit grid with 13 rows across each arena. The counts below refer to intervening terrain. Woodland concealment is applied separately by the observation rules.

| Arena | 125 m | 187.5 m | 250 m | 375 m |
|---|---:|---:|---:|---:|
| Hills | 34/351 blocked | 53/312 | 66/273 | 77/195 |
| Woods | 0/156 | 0/117 | 0/78 | outside sampled span |

The world test uses the open-ground lane from map position `(975, 690)` to `(1005, 690)`. Both directions are blocked by the intervening fold. Moving the west squad about 104 m south to `(975, 715)` opens a different line, about 163 m long. Keep this fixture as a reference, or deliberately replace it if the redesign alters the site. This is a focused headless check. Visual readability at normal zoom still needs a human playtest.

## 3. Scripted commander choice, after Ridge Pass

Keep aggression independent of decision quality. Pursue the objective promptly when a direct push is working. Compare local numbers, composition, condition, contact confidence, objective urgency and observed enemy movement. Evaluate the strength still available after splitting. Compare both reachable sides using actual terrain, exposure, travel time and useful cover at the endpoint. Choose direct advance, bound, hold or flank. Reconsider when the situation changes and resume the objective after cancellation. Prevent repeated restarts. Use only information in the normal commander observation.

Basic commanders emphasize numbers and direct pressure. Competent commanders also consider composition and cover. Smart commanders compare routes and the cost of splitting. Experts also account for uncertainty, timing and changing conditions. Record decisions and reasons in test traces only. Stronger commanders need no combat-stat bonuses.

The Ridge Pass policy is active for Hard infantry-only attacks on the central capture objective. It samples the direct and authored northern approaches every 25 m or closer. It adds exposure to currently observed ground threats that have a clear terrain ray and are within estimated reach. A covered detour must lower the score by more than 5%. Mixed groups, quiet approaches and waves already close to the objective take the direct route. Enemy reach is estimated at 225 m for infantry and 300 m for other contacts. Each exposed stride adds its length once per full-health contact, scaled by the contact's last observed health. Artillery and airborne reports are excluded from this direct-fire estimate. The skirmish check exercises the actual provider decision, order acceptance and initial movement.

## 4. Evaluation

First run paired doctrine trials on the current map. Repeat on the changed map. Then run actual commander orders from the normal match entry point against frontal and existing scripted controls. Include named difficulty strategies. Do not infer commander judgment from forced doctrine trials.

Use 16–32 paired seeds with balanced colors and ends. Expand from hills and woods to open, mixed and built-up terrain, 1:2, 1:1, 3:2 and 2:1 numbers, infantry, vehicles, mixed and asymmetric groups, and advancing, holding and withdrawing opponents. Record win rate, remaining strength, aggregate HP exchange, time to objective, time to superiority, decisions, completions, cancellations, restarts and stalls. Separate capped runs from decisive wins. Follow with integrated soak and independent playtest at the milestone.

Acceptance is a situational advantage in favorable terrain, credible direct pressure when ahead, fewer wasteful splits and no persistent stalls. Do not require equal-strength meeting flanks to win everywhere. Check that manual orders can reproduce the same advantages. In the tutorial alone, illustrate one useful route and let the player execute it.

### Ridge Pass capture comparison

Opened the normal Ridge Pass skirmish with live workbook values and the original threefold exposure weight. In each fixture a three-squad Red infantry wave retargeted the central objective through the Balanced Hard provider and the normal order book. The control overrode only the route in the resulting order. Each of five defender layouts used eight combat seeds from each mirrored approach, for 80 pairs. Each run started with fresh combat state. The attackers used live attack-move and the world's normal 50 m capture area, with stationary defenders and a 240 s limit. The experiment isolated one issued attack order and omitted follow-up commander decisions, reinforcements and economy ticks. It recorded initial visible defenders, actual waypoints, entry and capture times, ownership and surviving strength.

| Defenders | Hard chose fold | Captures, Hard / direct | Capture time, Hard / direct | Attacker HP, Hard / direct |
|---|---:|---:|---:|---:|
| Clear lane | 0/16 | 16/16 · 16/16 | 62.15 s · 62.15 s | 100% · 100% |
| One road infantry squad | 16/16 | 16/16 · 16/16 | 95.0 s · 74.0 s | 100% · 96.7% |
| Three road infantry squads | 16/16 | 16/16 · 12/16 | 95.0 s · 117.4 s | 100% · 42.8% |
| Three road squads and a Technical on the point | 16/16 | 16/16 · 12/16 | 103.0 s · 129.9 s | 98.1% · 40.7% |
| Two infantry squads and a Technical on the point | 0/16 | 16/16 · 16/16 | 111.8 s · 111.8 s | 78.1% · 78.1% |

Mean capture times cover successful runs. HP is measured at capture or when the wave is wiped out, over all runs. All eight direct failures were wave losses. No run hit the cap. The point-only defense was outside initial observation and took the point at 30 s in every run before Red recaptured it. Hard bypassed the visible three-squad screen and captured while screen defenders were still alive. A single visible squad also triggered the fold, costing 20.9 s to preserve 3.3 percentage points of HP. The 32 pairs where Hard chose the center matched their controls exactly.

[Raw results](../outputs/ridge-pass-orders/results.jsonl) · [Reproduction runner](../outputs/ridge-pass-orders/run.py) · [World check](../outputs/ridge-pass-orders/ridge-case.log)

### Route score calibration

Reduced the exposure weight from three times to one times the sample length per full-health contact. The earlier fixed layouts showed that the original score rewarded avoiding one squad too heavily. The calibrated policy took the direct lane in all 16 original lone-screen runs. It captured in 74.0 s on average versus 95.0 s under the original policy, with 96.7% surviving HP versus 100%. It still took the fold on all 32 original runs with a visible three-squad screen and preserved the 32/32 versus 24/32 direct capture result.

Fresh checks used four offset defender layouts and combat seeds 101–108 from each mirrored approach, for 64 more pairs. Every fresh run captured. Hard went direct on all 32 lone-screen runs and used the fold on all 32 staggered three-squad screen runs. The fold won on surviving HP in every stronger pair.

| Fresh layout | Capture time, Hard / direct | Attacker HP, Hard / direct |
|---|---:|---:|
| Single squad north of the road | 73.2 s · 73.2 s | 96.2% · 96.2% |
| Single squad south of the road | 73.1 s · 73.1 s | 96.0% · 96.0% |
| Staggered three-squad screen | 95.0 s · 101.4 s | 100% · 86.4% |
| Staggered screen with a Technical on the point | 103.0 s · 109.7 s | 98.1% · 83.9% |

None of the 144 calibrated pairs hit the cap. The normal Ridge Pass world check reproduced the lone-squad detour before calibration and passed afterward. It also verified that the defended route was accepted and moved toward the fold. `test_commander_improvements` passed. The paired trials used stationary defenders and one commander order per run. Next, observe live Hard skirmishes with moving defenders and check how the commander responds as contacts change during the approach.

[Original layouts rerun](../outputs/ridge-pass-orders/calibrated-original.jsonl) · [Fresh layouts](../outputs/ridge-pass-orders/calibrated-fresh.jsonl) · [World check](../outputs/ridge-pass-orders/ridge-calibrated-case.log)

### Live skirmish with moving defenders

Started a normal Ridge Pass skirmish with the workbook and Balanced Hard. Each run started with the same three-squad Red wave already on the map and an obsolete target, so the first live decision had to retarget the central point. The normal world physics loop ran observation, decision scheduling, the order book, both economies and capture. Blue's squads took player movement orders as soon as the first attack order was issued. The first three cases used Move. A stronger five-squad interception used Attack Move. These were staged midfield engagements from the eastern approach, with a 240 s observation window.

| Defense | First route | Outcome across seeds 201–203 |
|---|---|---|
| Three visible squads withdraw | Northern fold | 3/3 captures in 95.4 s with full HP. All contacts disappeared at 8 s, and the wave finished its original route. |
| Three squads move into sight | Direct | 3/3 captures in 76.4 s on average with 98.6% mean HP. Each wave used two local bounds and resumed the objective after each. |
| One visible squad joined by two crossing squads | Direct | 0/3 captures by 240 s. All waves withdrew at 50.45 s and were still massing at the cutoff, with 23.5% mean original-wave HP. A replay confirmed that the withdrawal superseded the local bound and completed. |
| Five-squad interception | Direct | 3/3 waves lost in 35.9 s on average. The first bound was marked `held under fire` at 19.25 s in every run. Hard resumed Attack Move at 19.7 s and issued another bound at 20.45 s. Withdrawal began only after the second bound had taken further losses. |

The one-second samples found no whole-wave idle interval outside the capture zone while Hard was attacking and had no visible contacts. The crossing case reached the time limit after a deliberate withdrawal. The interception showed one immediate retry under continued pressure. Next, compare a brief hold or withdrawal after `held under fire` with the current retry. Use the arriving screen as a control for prompt resumption after a completed bound.

[12 live traces](../outputs/ridge-pass-orders/live-moving.jsonl) · [Crossing replay with terminal order statuses](../outputs/ridge-pass-orders/live-cross-check.jsonl) · [Trace checks](../outputs/ridge-pass-orders/summarize_live.py)

## First experiment, December 15

[Full results](../outputs/fm164/summary.md) · [Runner](../outputs/fm164/run.py) · [Replay diagnostics](../outputs/fm164/diag.py)

800 elimination trials on the existing Ridge Pass map. Ten scenarios × five variants × 16 paired seeds, alternating colors and ends. Each group has four companies. Mixed groups replace one infantry company with a Bradley. The shared frontal control never issues a drill. Each other variant uses either the v163 working copy or the new rolling comparison, timeout and nearby-threat rules together. Exchange below is total opponent HP lost divided by total own HP lost, aggregated across seeds. No trial reached 600 seconds. These four-company results should not be compared directly with older five-company figures or averages of individual ratios.

| Terrain | Composition | Numbers | Opponent | Frontal | Bound old → new | Flank order old → new |
|---|---|---|---|---:|---:|---:|
| Woods | Infantry | 1:1 | Advancing | 1.03 | 1.58 → 2.00 | 0.72 → 2.16 |
| Woods | Infantry | 1:1 | Holding | 0.50 | 0.33 → 0.34 | 1.40 → 0.99 |
| Hills | Infantry | 1:1 | Advancing | 0.90 | 0.39 → 0.55 | 0.34 → 0.61 |
| Hills | Infantry | 1:1 | Holding | 0.79 | 0.69 → 0.72 | 0.68 → 0.86 |
| Woods | Mixed | 1:1 | Advancing | 1.01 | 1.00 → 1.04 | 1.00 → 0.99 |
| Hills | Mixed | 1:1 | Advancing | 1.12 | 0.92 → 0.90 | 0.63 → 0.61 |
| Woods | Infantry | 2:1 | Advancing | 4.47 | 3.34 → 3.29 | 4.27 → 4.51 |
| Hills | Infantry | 2:1 | Advancing | 4.02 | 2.64 → 2.69 | 2.21 → 3.60 |
| Woods | Infantry | 1:2 | Advancing | 0.22 | 0.18 → 0.23 | 0.17 → 0.28 |
| Hills | Infantry | 1:2 | Advancing | 0.26 | 0.16 → 0.19 | 0.16 → 0.21 |

64 instrumented woodland replays matched the original exchange and duration for each seed. The harness issues a fresh order whenever no script is active and a target is visible. A new order may reflect target death, disappearance or cancellation. Arc observed means a flanker had a movement leg. Focus means a designated flanker held a focus without an active leg after release, a proxy for engagement that does not establish actual damage.

| Opponent and rules | Wins | Mean orders | Mean first release when observed | Arc observed | Focus observed |
|---|---:|---:|---:|---:|---:|
| Advancing, old | 4/16 | 2.19 | 12.2 s | 16/16 | 6/16 |
| Advancing, new | 16/16 | 6.94 | 49.2 s | 13/16 | 4/16 |
| Holding, old | 13/16 | 3.38 | 24.1 s | 16/16 | 11/16 |
| Holding, new | 8/16 | 8.75 | 29.1 s | 16/16 | 9/16 |

Bounding won 15/16 woodland meetings but 0/16 woodland attacks against hold. The 16/16 meeting wins with flank orders include three games without an arc. Do not credit them all to completed flanking. Repeated orders and the weaker woodland hold result remain open. After the terrain pass, compare a single commitment, a deliberate fallback and the current immediate retry, logging why the order ended. Keep commander selection and the early-start demo separate from this baseline.

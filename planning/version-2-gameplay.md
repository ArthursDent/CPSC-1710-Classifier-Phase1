# Version 2 gameplay design

Agreed in the design interview on 2026-12-04. Suppression, elevation, trench assaults and planned logistics now have verified first local playable implementations (results below). This complements [the infantry research plan](version-2-technology-tree.md), which remains design only. Keep V2 work separate from frozen Test Version 1 collections; do not deploy this workspace to the active EC2 Main v13 run.

## Intent

Reward fire and maneuver: use sustained fire to suppress an enemy, then flank or envelop it. Elevation provides observation and combat advantages while allowing concealed reverse-slope approaches. Trenches support suppress-and-assault combat. Road layout and dedicated hauling routes reward logistics attention while automatic hauling sustains a basic economy.

## Suppression: agreed

- Strengthen suppression through buildup, recovery, and tunnel vision. Keep existing accuracy and movement penalty caps, including lower veteran caps; do not add forced retreat, loss of orders, or a complete movement/firing lock.
- Initial playtest target for inexperienced infantry in the open: approximately 5 seconds of sustained effective fire to maximum suppression, then 15 seconds to recover fully once fire stops. These are behavioral targets, not a settled replacement for every workbook rate. Cover and training still affect suppression.
- Vision narrows gradually as suppression builds, reaching a 60-degree cone at maximum suppression.
- The cone faces the strongest source of suppression. Other active shooters remain visible within normal sight limits. Quiet flankers outside the cone must be personally detected before the suppressed unit can target them.
- Friendly spotting can warn the player, but does not let the suppressed unit target an enemy it cannot personally detect.
- The visibility exception for active shooters does not override physical terrain obstruction or normal sight limits.

### First suppression slice: choices confirmed 2026-12-04

- Tunnel vision affects infantry and unarmored weapon crews (Technical, unarmored car crews, mortar, 105 mm and M777 crews). Cargo trucks retain suppression penalties without tunnel vision; armored crews remain immune.
- Sum effective hit/near-miss suppression contributions by shooter over the last two seconds. The strongest source determines cone direction; equal scores retain the current source. Keep the last direction while recovering after sources expire. In-flight rounds retain their firing position even if the shooter dies or moves.
- Vision interpolates linearly from 360° to 60° as the meter reaches that unit's training-level cap, then widens along the same curve during recovery. Veteran caps remain 37.5/30 points, and recruit cap remains 50.
- Active shooters are exempt from the cone for two seconds after firing. This preserves range, terrain/building/smoke obstruction and woodland rules. Friendly and attached-drone spotting may report a target to the team but cannot bypass a suppressed unit's personal acquisition check for targeted attacks. Explicit area-fire orders still address a point, not a personally acquired enemy.
- No extra recovery delay is added. Existing effective-fire detection retains its 1.25-volley-interval tolerance between volleys (normally up to two seconds after the last event). Once fire becomes ineffective, recruits recover immediately at 50/15 points/s: 15 seconds from a full meter, plus any fire-cessation recognition time.
- Workbook already used 10/5/3 recruit/veteran buildup; built-in defaults now agree. This reduces built-in buildup rather than increasing the loaded player-world rate. Unranked infantry now use 10/s too. Workbook and built-in recruit/unranked recovery now agree at 50/15 points/s. Existing veteran recovery ratios are retained provisionally: 5/s at Level 2, 100/15 per second at Level 3. Cover and effective-fire thresholds still apply.
- Normal world hover reports personal cone width and its source-facing behavior. Commander observations expose only their own units' cone width/direction, and analysis/replay state includes source events and active-fire expiry. Both factions use the same acquisition rule. Save version 113 preserves source events, cone direction and active-fire expiry; older development saves are rejected.

### Suppression tuning still open

- Playtest veteran recovery ratios and intermittent-fire feel. The selected two-second source window and two-second reveal are initial tuning, not final balance.
- World bodies retain the existing gradual turn animation under suppression; vision direction follows the selected source immediately. Consider a selected-unit cone overlay if hover and facing are insufficient during playtests.

## Elevation: agreed

- Combat benefits depend on actual height relative to the opponent, rather than simply occupying a Hills terrain cell. Units at the same height have no relative elevation advantage against one another.
- Benefits scale from zero to their cap at a 15 m height advantage. Initial maximum relative modifiers:

| Benefit against an opponent below | Maximum |
| --- | --- |
| Accuracy | +20% |
| Weapon range | +15% |
| Incoming hit chance from below | -25% |

- Accuracy and range bonuses apply to ground direct-fire weapons: infantry, machine guns, and vehicle guns. Mortars, artillery, missiles, drones, and aircraft retain their existing ranges and receive no new accuracy/range bonus from this rule.
- Ridgelines physically block ground observation and direct fire. A unit must expose itself sufficiently to see or shoot over a crest. Friendly spotting cannot enable direct fire through terrain; indirect fire remains subject to its own rules.
- Reverse-slope approaches must remain concealed where the intervening terrain blocks observation.
- Elevation protection combines multiplicatively with trench or woodland cover. For example, 50% trench cover and the maximum 25% elevation protection leave 0.5 x 0.75 = 37.5% of the otherwise applicable hit chance (62.5% combined protection).

### Elevation details still open

- Playtest the initial linear scaling and 1.7 m ground-observer reference height.
- Observation range benefit, if any, beyond improved physical sightlines; no numerical sight-range bonus was selected.
- Defensive modifier's scope by incoming weapon type and interaction with other existing terrain cover. Explicitly avoid accidentally duplicating the old hill accuracy bonus when replacing it.
- Sightline sampling for squads, weapon positions, trench parapets, and partial exposure.

### First elevation implementation (2026-12-04)

- Two-site and Fronts use `Map.height_at`, matching their rendered terrain. Original retains the legacy hill rules. Relative accuracy/range/protection scales linearly to the selected 15 m cap; the old fixed hill accuracy bonus is replaced on these maps. Existing natural cover remains and combines with the relative protection modifier.
- Ground observation and direct/area fire sample the terrain every 5 m with a 1.7 m eye reference. Ridges obstruct sight and fire without changing movement routing. Airborne spotting can report a target but cannot enable ground direct fire through a crest.
- Ground guns, including vehicle secondary machine guns, gain range; dedicated anti-armor/SAM weapons, artillery and aircraft do not. A rifle unit's missile attachment keeps its existing range and does not receive the new accuracy/protection factor for its share of a combined volley.
- Hover reports ground height and maximum modifiers. The held-range display adds a separately labeled maximum downhill envelope; actual engagement checks use target-relative height. Commander observations expose own-unit height and maximum downhill range. Both factions use the same actual firing rule.
- Global Settings rows 75-78 expose height cap, accuracy, range and protection; C15 labels the retained original-map setting.

## Trench warfare: agreed

- Initial focus is suppress and assault: pin defenders, approach, enter the trench, and fight at close range. Directional trench protection is not part of this first design pass.
- Inside-trench fighting uses normal weapons and requires clear sight along the channel. Bends and junctions interrupt sightlines where geometry obstructs them.
- Trench protection is bypassed only for a clear shot along the channel; entering one section does not remove cover throughout the connected trench network.
- Infantry may enter or leave anywhere along the edge. A brief exposed climb interrupts firing.
- Suppression does not grant extra protection by making defenders duck down. Existing trench protection remains; suppression penalties and tunnel vision make an assault approach safer.

### Trench details still open

- Playtest the initial 2 s climb time; occupancy and movement through narrow sections, and any special handling for non-infantry occupants.
- Interaction of channel sightlines with grenade equipment in the separate infantry research plan.

### First trench implementation (2026-12-04)

- Clear shots through a straight orthogonal module channel bypass trench hit/suppression protection. Bends, gaps and diagonal shortcuts across the soil block sight and direct fire. Network connectivity alone is no longer a firing permission.
- Infantry retain protection while moving within the channel. Crossing any edge pauses them for an exposed 2 s climb and prevents firing. Stop cancels the crossing; a completed climb resumes the route. The normal hover/status reports climbing and exposure. This is a gameplay pause using existing visuals, not a new climbing animation.
- Global Settings row 79 exposes climb time. Pending crossing position and remaining time live on the unit dictionary and survive save/load. Trench protection does not increase under suppression.

## Economy and micro logistics: agreed

- Automatic hauling sustains a basic economy. Player-planned routes and good road layouts give a meaningful throughput advantage; manual routing is optional optimization.
- Planned routes are repeating dedicated shuttles, with a source, destination, cargo, waypoints, and assigned trucks. Multi-stop circuits are outside this first version.
- Each shuttle offers three loading rules: depart with available cargo; wait for a full load; or wait until full with a maximum waiting time.
- Dedicated shuttles can deliver directly from producers to consumers, such as Steel Mill to Vehicle Factory, bypassing the Logistics Center.
- Use lightweight congestion: crowded road sections and loading bays slow trucks. Bypasses, parallel roads, and building spacing should improve throughput. Detailed lane and intersection simulation is outside this first version.
- Trucks respect the planned route, detouring around physical obstacles between waypoints. An unreachable waypoint makes the truck wait and alert the player. Enemy danger does not automatically change the planned route.
- Keep the current resource split: manufactured materials and UAVs require hauling; gold and fuel remain shared balances apart from existing freight/export uses. No new physical fuel distribution or all-local resource system in this first update.
- Earlier [logistics decisions](three-projects.md) remain context: road speed bonus 1.5x; Cargo Trucks 0.8x off-road; Miners and Bulldozers retain 1.0x off-road. This interview did not retune those values or the earlier provisional congestion capacity.

### Logistics details still open

- Playtest loading defaults, queue behavior and throughput in larger economies. Full-load waiting can be indefinite by player choice; timed loading provides an alternative.
- Congestion tuning and more extensive bottleneck displays. Existing road-cell/bay slowdowns and per-building bay upgrades are retained.
- Commander economy parity. Current design notes describe enemy instant-stock exceptions; these remain in the current start and are not an accepted permanent V2 asymmetry.

### First logistics implementation (2026-12-04)

- Reuses the existing repeating Cargo Truck shuttle and congestion systems. Player cargo dropdowns now expose producer/consumer buildings and their actual output inventory. A shuttle can deliver directly to a consumer's local store, without passing through the Logistics Center.
- Plan with Move/Shift+right-click, then select **Use queued path** in the cargo panel before starting **Shuttle**. Assigned trucks repeat those explicit points outbound and reverse them on the return. Physical detours remain possible between points; new obstructions stop/retry the leg. No threat-based rerouting or multi-stop circuit is added.
- Choose **available**, **full**, or **full / timeout** loading. Timeout defaults to 15 s and is editable per issued shuttle. Timing begins after handling. Full means the requested manifest capped by remaining truck capacity (including other cargo already aboard) and destination room when loading starts; partially loaded goods stay on the truck while waiting. Auto cargo uses compatible goods.
- Full consumers retain undelivered cargo on the truck. Missing/unreachable endpoints or waypoints wait and retry, with an alert on a changed waiting reason and persistent status in the cargo panel. Per-leg counters reset on reversal. Route, cargo, loading and retry state survive save/load on truck dictionaries.
- Automatic hauling remains optional and separate; a manual shuttle takes its assigned trucks off automatic hauling. Gold/fuel rules and trains retain the existing resource split and behavior.

## Future playable acceptance checks

These acceptance checks were defined in the interview. Focused implementation checks now exercise the new behavior, as recorded below. Keep campaign rules, normal world input/display, applicable workbook data, commander behavior, and development save versioning together.

- **Suppression:** through normal world combat, sustain effective fire on inexperienced infantry in the open and measure approximately 5 s buildup / 15 s full recovery. Verify existing penalty caps, gradual 60-degree tunnel vision, strongest-source orientation, visible active shooters, and rejection of targets known only through friendly spotting. In a controlled flank scenario, an otherwise detectable quiet flanker outside the cone is not personally acquired until it enters the squad's permitted vision.
- **Elevation:** on real terrain, verify capped relative bonuses at 15 m, no bonus at equal elevation, combined cover protection, blocked ground observation/direct fire across a ridge, and a concealed reverse-slope approach until exposure.
- **Trenches:** suppress and approach a defended trench through normal world orders; climb in with interrupted firing and exposure; fight a visible defender along the channel, while a defender behind a bend remains protected from a shot through terrain.
- **Logistics:** compare the same demand and truck fleet using automatic hauling and a dedicated direct shuttle. Measure delivered goods over simulation time and queue delays. Demonstrate a throughput gain from an appropriate bypass/parallel route; exercise each loading rule and an unreachable-waypoint wait/alert.

## Verification and next action

First slice on 2026-12-04: focused combat_rules, combat_upgrades, combat_accuracy, balance_sheet and world_save checks passed. World-entry regression exercises real volleys, quiet flanking despite friendly/attached-drone spotting, the two-second active-shooter exception, smoke obstruction, faction parity, full recovery and save/load. Rendered world check passed and the hover card was visually inspected; evidence in `outputs/v2-suppression-20261204/`. Full regression: 206/212 in 671 s, then all four corrected selection/profiler failures passed on follow-up (210/212 verified overall). Follow-up combat_rules, balance_sheet, commander_parity and commander_replay also passed. The two remaining failures, aircraft_weapons and strategy_aa, assert the old 100-damage S300 volley despite the earlier approved attack=500 (four launchers = 2,000). Their old expectations were not changed in this slice. No independent human playtest or SOAK run yet. Existing unrelated V1 balance discrepancies remain separate.

Remaining gameplay implementation on 2026-12-04 (local, uncommitted): focused elevation/combat/sight/target-grid/range/workbook and trench/formation suites passed, including actual downhill volleys from both factions, reverse-slope concealment, bend obstruction, exposed climbing and save/load. Planned-hauling rules and normal cargo UI/direct delivery/save checks passed. Elevation hover, trench climbing, logistics controls and final workbook ranges rendered and inspected. Save version 116 rejects old development saves. Full regression **212/212 in 1,010 s** with unchanged source hashes during that run. Final review then fixed secondary machine-gun range and capacity accounting for other cargo already aboard; **9/9 affected follow-up suites** passed. Existing automatic-hauling/Embassy/UAV/station-transfer SOAK suites **logistics_center + logistics_step3: 2/2 passed in 72 s**. Final **339 gameplay/workbook/test hashes** remained unchanged during follow-up/play-out verification. Evidence: `outputs/v2-elevation-20261204/verification.json` and related logs/screenshots. The separate session's approved S300 fixture corrections are already committed on the local branch.

Free integrated play-out: `outputs/v2-integrated-playout-20261204/`, Medium infantry_rush versus turtle, start_1 / seed 1, **600 simulated seconds**, **166.53 s wall time**, no script errors or rejected orders. Time limit, no captures, formation losses Red 3 / Blue 1. One run with no matched V1 baseline does not establish stronger flanking or balanced sides; the existing Blue-hauling/Red-instant-stock asymmetry remains. Godot shutdown ObjectDB/resource warnings remain in logs. No full SOAK sweep, independent human playtest or FPS benchmark was run.

Next action: human playtest the combined Fronts build, especially suppress-and-assault timing and full/timed shuttles on a congested road, then tune from observations. No EC2/SSH/AWS/helper/deployment commands were used for these local changes; the frozen local experiment tree's tracked source remains at `2625bb9`.

# Version 2 gameplay design

Agreed in the design interview on 2026-12-04. The first suppression slice is now implemented locally (verification below). Other sections remain design only. This complements [the infantry research plan](version-2-technology-tree.md). Keep V2 work separate from frozen Test Version 1 collections; do not deploy this workspace to the active EC2 Main v13 run.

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

- Exact scaling curve, small-height tolerances, and shooter/target reference heights.
- Observation range benefit, if any, beyond improved physical sightlines; no numerical sight-range bonus was selected.
- Defensive modifier's scope by incoming weapon type and interaction with other existing terrain cover. Explicitly avoid accidentally duplicating the old hill accuracy bonus when replacing it.
- Sightline sampling for squads, weapon positions, trench parapets, and partial exposure.

## Trench warfare: agreed

- Initial focus is suppress and assault: pin defenders, approach, enter the trench, and fight at close range. Directional trench protection is not part of this first design pass.
- Inside-trench fighting uses normal weapons and requires clear sight along the channel. Bends and junctions interrupt sightlines where geometry obstructs them.
- Trench protection is bypassed only for a clear shot along the channel; entering one section does not remove cover throughout the connected trench network.
- Infantry may enter or leave anywhere along the edge. A brief exposed climb interrupts firing.
- Suppression does not grant extra protection by making defenders duck down. Existing trench protection remains; suppression penalties and tunnel vision make an assault approach safer.

### Trench details still open

- Climb duration, exact exposure/cover transition, occupancy and movement through narrow sections, and any special handling for non-infantry occupants.
- Interaction of channel sightlines with grenade equipment in the separate infantry research plan.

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

- Cargo selection granularity, load quantities and the definition of full when destination storage is smaller than truck capacity; waiting-time defaults and empty-source behavior.
- Congestion capacity, slowdown strength, loading-bay capacity, and how parallel road placement increases capacity.
- Interaction of automatic and dedicated assignments, return loads, full destinations, lost endpoints, route editing, and alert behavior.
- Route and bottleneck displays, throughput measurements, and commander parity. Current design notes describe enemy instant-stock exceptions; do not mistake those for an accepted permanent V2 asymmetry.

## Future playable acceptance checks

These are planned checks, not tests run in this interview. Implement one playable slice at a time, including campaign rules, normal world input/display, applicable workbook data, commander behavior, and development save versioning.

- **Suppression:** through normal world combat, sustain effective fire on inexperienced infantry in the open and measure approximately 5 s buildup / 15 s full recovery. Verify existing penalty caps, gradual 60-degree tunnel vision, strongest-source orientation, visible active shooters, and rejection of targets known only through friendly spotting. In a controlled flank scenario, an otherwise detectable quiet flanker outside the cone is not personally acquired until it enters the squad's permitted vision.
- **Elevation:** on real terrain, verify capped relative bonuses at 15 m, no bonus at equal elevation, combined cover protection, blocked ground observation/direct fire across a ridge, and a concealed reverse-slope approach until exposure.
- **Trenches:** suppress and approach a defended trench through normal world orders; climb in with interrupted firing and exposure; fight a visible defender along the channel, while a defender behind a bend remains protected from a shot through terrain.
- **Logistics:** compare the same demand and truck fleet using automatic hauling and a dedicated direct shuttle. Measure delivered goods over simulation time and queue delays. Demonstrate a throughput gain from an appropriate bypass/parallel route; exercise each loading rule and an unreachable-waypoint wait/alert.

## Verification and next action

First slice on 2026-12-04: focused combat_rules, combat_upgrades, combat_accuracy, balance_sheet and world_save checks passed. World-entry regression exercises real volleys, quiet flanking despite friendly/attached-drone spotting, the two-second active-shooter exception, smoke obstruction, faction parity, full recovery and save/load. Rendered world check passed and the hover card was visually inspected; evidence in `outputs/v2-suppression-20261204/`. Full regression: 206/212 in 671 s, then all four corrected selection/profiler failures passed on follow-up (210/212 verified overall). Follow-up combat_rules, balance_sheet, commander_parity and commander_replay also passed. The two remaining failures, aircraft_weapons and strategy_aa, assert the old 100-damage S300 volley despite the earlier approved attack=500 (four launchers = 2,000). Their old expectations were not changed in this slice. No independent human playtest or SOAK run yet. Existing unrelated V1 balance discrepancies remain separate.

Next action: reconcile the two stale S300 regression fixtures with the approved balance, then playtest suppression flanking and veteran recovery before selecting the next V2 slice. Implementation order beyond that has not been agreed.

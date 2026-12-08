# Production and economy

The balance workbook (`balance/RTS Buildout.xlsx`) supplies live values at normal startup and F6 reload; code defaults are the fallback. Historical decisions and original sheets are preserved in [production history](archive/production-history.md). Start at [the handoff](M1.md) for current save version, verification and pending work.

**Commander and Military Training Complex workbook entries (2026-11-22):** `Infantry!A26:V28` holds the Commander block: 150g, 10s, 100 HP, one officer and one Personnel, recruited at the Barracks and unarmed. `Buildings!H7` lists Commander among Barracks products. `Buildings!A61:N61` holds the Military Training Complex: 350g, 45s, 400 HP, Gold input. Its Level 2 upgrade cost and duration are editable at `Buildings!A62:C63` (350g/30s defaults); normal upgrade affordability, payment, countdown and card text use these settings. A zero-second upgrade completes immediately. Existing workbook values are preserved; no save-version change.

## Starting package

500g, 100 Fuel, one operational Construction Center, one Infantry squad and one Bulldozer. Passive Gold starts at 25/min and grows 5% every two minutes. Gold Mines add 0.25g/s each; Gold Miners load 1.25g/s with capacity 50. Ore loading stays 1.25 units/s. Miner Vehicles cost 100g and need no Vehicle Factory; resource mines include one Miner when finished.

## Construction and recruitment

Select a Bulldozer for the build cards. Place on valid terrain; Ctrl+click adds sites to its queue. Gold is paid on placement. A stopped Bulldozer works only on its assigned project, one at a time. A move order retains the queue; the Repair button replaces the queue with one repair assignment. Repair takes half the original build time and costs half the original building cost for a full repair, pausing without Gold. Cancelled sites refund their cost.

Select an operational building to recruit. Five orders fit in its queue; cancelling refunds Gold and charged materials. Units deploy at the building bay, then follow its rally point. Right-click ground with a building selected sets its rally point.

| Building | Role |
| --- | --- |
| Construction Center | Bulldozers |
| Barracks | Infantry, Engineer Infantry, Drone Infantry, Commander, Infantry + Javelin or SA-7 |
| Military Training Complex | Formation training; one upgrade unlocks Level 3 formations |
| Vehicle Factory | Technical variants, BMP-2, Bradley, Abrams, EW vehicle, S300 |
| Anti-Air Battery | Fixed UAV defense; consumes one Advanced Munition when placed |
| Artillery Facility | 105mm and 155mm artillery; same building stats/inputs as Vehicle Factory |
| UAV Factory | UAV stock production, upgrades, Medium and Long Range teams |
| Gold / Iron / Rare Earth Mine | Included Miner and Miner recruitment; resource collection |
| Steel Mill / Chip Factory | Refine delivered ore into shared Steel / Chips |
| Oil Well / Oil Refinery | Pump crude and refine Fuel |
| Advanced Munitions Foundry | Convert Steel, Chips and Fuel into Advanced Munitions |
| Embassy | Supplier agreements, imports and standing Fuel orders; needs a Gold Mine |

Gold and supported materials are charged per recruitment order. Technical variants, Bulldozers and Miners need no imported materials. Personnel is consumed from the population pool when a unit is queued (refunded on cancel; casualties are lost); see [population.md](population.md). See `Diplomacy.production_inputs` for exact material costs.

## Resource chains

- Iron Mine on a free iron deposit -> Miner hauling -> Steel Mill: 5 Ore -> 1 Steel every 10s.
- Rare Earth Mine on a mountain deposit -> Miner hauling -> Chip Factory: 5 Rare Earth -> 1 Semiconductor Chip every 10s. The mine supplies its road pad; a Bulldozer road on the access cell lets vehicles reach it.
- Oil reservoirs are seeded on accessible open lowlands. Explore to discover them; discovered markers remain known after leaving sight. Oil Wells snap to discovered reservoirs and may be built beyond the outpost radius.
- Select a Bulldozer's Pipeline card. Click a start, then endpoints to lay shortest accessible cardinal routes around water and mountains. Each new 20-map-unit section (about 83m) costs 5g and places instantly; existing sections are free. Shift-click removes a section without refund. Esc/right-click ends placement.
- Operational wells pump 0.5 crude/s through connected pipes into refinery-local 100-crude tanks. Each Refinery converts 5 crude into 1 Fuel every 10s; one connected Well + Refinery supports 6 Fuel/min, matching Steel/Chip refining capacity. Gaps or destroyed wells stop pumping; a disconnected refinery can finish its stored crude, but cannot draw from another component.
- Iron Mine + Steel Mill, Rare Earth Mine + Chip Factory, and Oil Well + Refinery each cost 250g + 250g. Existing ore hauling, included Miners and 100g additional Miners are retained; Fuel uses pipes without a Miner. Pipes/roads cost extra (pipe: 5g per 5 m section, workbook row "Pipeline section cost", 2026-11-26).
- Foundry unlock: operational Iron Mine, Steel Mill, Rare Earth Mine, Chip Factory and a connected Oil Well/Refinery chain. Foundry costs 400g/60s, 400HP. Approved recipe: 1 Steel + 1 Chip + 1 Fuel -> 1 Advanced Munitions every 30s; pauses without stock. Recipe and time are workbook-backed.

Deposits are infinite. Infantry can capture neutral expansion deposits; enemy recapture remains backlog work.

## Imports and exports

An operational Embassy offers separate import and export agreements for each commodity. Import access costs 100g per good, once; export access costs 200g per good, once. Minimum shipment is 10 units. Export price options are player selections for now; they do not yet affect supplier relationships or route risk.

| Commodity | Import per unit | Export per unit |
| --- | --- | --- |
| Fuel | 10g | Choose 6g / 7g / 8g |
| Steel | 10g | Choose 6g / 7g / 8g |
| Chips | 10g | Choose 6g / 7g / 8g |
| Advanced Munitions | 30g | 25g |

Imports charge Gold when ordered and add stock only at the Construction Center. Exports reserve quantities against other export orders, remove stock when a truck collects it at the Construction Center, and pay only when the loaded truck leaves the map. Each shipment locks its chosen price at order time. Production can use stock before pickup; the truck then waits for enough stock. Unloaded canceled pickups release reservations. Destroyed loaded trucks lose their cargo without payment or refund. Unassigned paid imports refund if the whole delivery fleet is destroyed.

Both directions share the existing four-truck fleet. Trucks move at half a Technical's corresponding open/road/woods speed and retain normal terrain/movement scaling; surviving trucks return for reuse. Missing Construction Centers or inaccessible routes hold shipments. Protecting routes and trucks is how trade can be cut off in this version.

Standing Fuel imports change in steps of 10/min, cost 10g per Fuel, and skip unaffordable deliveries. UAV imports retain their separate existing prices, agreements and size gates; UAVs are not exported by this commodity system. Development saves preserve export agreements, selected prices, reservations and loaded shipments; older versions are rejected.

## Fuel and UAVs

Each blue vehicle formation consumes 1 Fuel/min while moving and 0.1/min stationary. Infantry and flying UAVs consume none. At zero Fuel, vehicles move at half speed.

Each operational UAV Factory has **independent ISR and Attack manufacturing pools**, both running simultaneously. Each pool can make **10 Small (Short), 3 Medium, or 1 Large (Long Range) UAV per minute**, or a mix within that capacity. Select the factory and use the **− / +** controls to choose whole UAVs/minute for each size. Capacity use is `Small/10 + Medium/3 + Long/1`; for example, 5 Small + 1 Medium uses 83.3% of one pool. Under-allocation and stopping all sizes are allowed; unused capacity stays idle and is not banked. Each size/role retains its own fractional unit progress when paused or changed, without transferring it to another size. Defaults are 10 Small ISR and 10 Small Attack/minute. Factories have separate allocations and use their own level gates; team recruitment continues alongside manufacturing.

Upgrade Level 1->2 costs 500g/60s; Level 2->3 costs 1000g/90s. Small production continues during upgrades; newly unlocked sizes start at zero allocation. Imports and team recruitment use these level gates. Medium teams cost 150g/40s and require Level 2; Long Range teams cost 275g/50s and require Level 3. Both also require an operational Vehicle Factory and consume one Advanced Munitions per team. The three manufacturing capacities are editable in **Game Placeholders rows 72:74**, loaded at startup/F6 with built-in 10/3/1 fallbacks. If F6 lowers capacity below an existing allocation, effective output scales down to the new limit until adjusted; partial progress is kept. Save version **31** preserves all allocations and fractional progress; older development saves are rejected without migration. Replay fingerprints include both factions' allocations, unlock/upgrade state and per-size progress. Commander allocation orders remain outside this UI feature; both sides use the same default production rules.

Drone Infantry can launch any unlocked size from stock; teams launch their own size. Each may have one ISR and one Attack UAV airborne, and must stay stopped until they land. Intact returns replenish stock; losses consume it. Separate Go to UAV buttons select and centre the active ISR/Attack drone. Teams move like Technicals; their drones use Drone Infantry speeds. Medium leash: 900 map units; Long Range: 810 (half the map length). The EW vehicle intercepts observed Small UAVs only.

Two stopped EW vehicles at least 20 map units apart can estimate the launch area of an observed enemy UAV within both vehicles' existing interception ranges. The purple world/minimap ring reports a 40-unit uncertainty radius; a report lasts 30s after its signal/pair is lost. The estimate uses the original launch location, never the pilot's current position, and grants no sight, pilot contact or attack target. Reports work for all UAV sizes; interception remains Small-only. These three provisional report values are in Game Placeholders. Single EW vehicles still intercept Small UAVs normally. The existing enemy commander does not autonomously launch squad UAVs; the focused test constructs a hostile launch using the normal launch API to exercise reporting.

## Infantry, combat and works

Artillery starts packed on both sides. An explicit **Lay Guns** order deploys it over 8 seconds; stopping, arriving, holding or targeting does not deploy it. **Recover Guns** packs it over 5 seconds; movement orders recover before departing, then leave it packed on arrival. Repeated orders retain progress, and reversing a partial phase takes the proportional time. Workbook Global Settings rows **Lay Guns (seconds)** and **Recover Guns (seconds)** control durations at startup/F6. HE, smoke and Call for Fire require stopped, fully laid guns. Commander actions `lay_guns` / `recover_guns` use the same rules; the scripted commander explicitly lays stopped guns when an observed target is in range. Model barrel elevation and articulated braces reflect deployment progress; the selection status shows the active phase and seconds remaining. Save v40 records progress and action; older saves are rejected.

Artillery on either side prefers its chosen enemy contact when currently observed, alive, in range and safe; otherwise it selects the nearest eligible opposing ground formation or building. Commander attacks on `contact:<id>` set that preference; it persists through temporary range/sight/safety loss and lapses when the target is gone. Friendly ground formations inside the blast block firing; friendly UAVs do not. Airborne targets, neutral trucks and friendly buildings are not eligible artillery targets. Current faction sight is checked when firing, and neither side takes an extra reload delay after finding no target. The danger-close guard protects ground formations; HE still damages everything inside its blast, including buildings.

Recruited formations and UAVs on both sides move before combat resolves. Direct-fire formations fire on the move, except that a formation under a commander attack order halts while it has a target and resumes once it has none (user, 2026-12-07); artillery fires only while stopped. Commander scout/withdraw orders hold fire even after arrival until replaced. Explicit human Move/Attack/Suppress orders clear a previous commander hold-fire state. Both factions' recruited vehicles count actual movement for Fuel use; an operator held by an airborne UAV pays the stationary rate. Legacy garrisons/raiders retain their existing movement behavior.

Recruited blue and red formations both start at Level 1 with zero XP. Surviving attackers gain the same kill XP, including artillery, attack-UAV operator and EW interception credit; experience improves accuracy, cover use and suppression resistance using the existing level rules. Friendly fire and neutral casualties grant no XP. Town garrisons and legacy raiders retain their baseline profiles. The global kill count used to unlock the player's Barracks upgrades counts blue kills only. No new balance settings were added for this parity change.

Standard Infantry may train with a Javelin (100g/50s total), or field-rearm for 50g/30s while stopped within 100 map units of an operational Barracks. Rifle retained; Javelin secondary does 30 DPS with 100% armor penetration. Engineer and Drone Infantry are excluded.

SA-7 is an alternative equipment upgrade for standard Infantry: 50g, one Advanced Munition and 30s, added to normal Infantry recruitment (100g/50s total at baseline training). It may also be fitted to stopped Infantry within 100 map units of an operational Barracks. Rearming pauses while moving, out of reach or while that Barracks is unavailable. It cannot combine with Javelin, including while either rearm is in progress. The rifle remains; SA-7 adds one launcher with 150 damage, 5s reload, 600 sheet range, 700 observation and 0% armor penetration. Quality training remains available, and cannot run concurrently with equipment rearm.

The Vehicle Factory recruits an S300 formation for 100g/30s, using its existing one-Steel vehicle-production input. Four vehicles have 100 total HP, eight listed personnel and no armor. Each launcher deals 500 damage; the formation fires one combined salvo every 4s. Range and observation are 800 sheet units; movement is 200 road / 180 open / 10 woods before the normal theatre movement scaling. It can fire while moving and has no ground weapon.

A Bulldozer builds an Anti-Air Battery for 150g, one Advanced Munition and 40s. It has 250 HP, no armor, four fixed launchers, and the S300's combat range, observation, damage and reload. Canceling an unfinished battery refunds both inputs. It fires only after construction completes.

All three additions engage observed hostile ISR and Attack UAVs of every size. Automatic selection prefers Large, then Medium, then Small; ties prefer the nearest. A mobile unit's explicit UAV attack order overrides that preference while its target is observed and within reach. Unobserved, friendly and ground targets are excluded from missile attacks. Missile reloads use the listed 4s/5s intervals; range/observation follow the existing theatre range scale. Salvo strength scales with remaining formation HP and infantry training. Shootdowns remove the aircraft and operator link without returning UAV stock; the operator survives. Both factions use these rules. Missiles have a short cosmetic flight/trail; damage resolves on launch. The existing EW vehicle remains a separate Small-only interceptor.

SA-7 and S300 use the new workbook blocks; the battery uses its Buildings row and shares the S300 combat block. F6 reloads those values. Development saves preserve equipped/pending SA-7 upgrades, orders and anti-air cooldowns; older development saves are rejected. S300 enters the existing commander recruitment catalogue. Autonomous SA-7 rearming and battery construction are not added to the commander's current action set.

Global player enemy-formation kills unlock Barracks Level 2 at 5 kills (250g/60s), then Level 3 at 15 kills (500g/90s). Choose recruitment duration in the Barracks controls: up to 2x base at Level 2, 3x at Level 3. Each extra 1x grants +10% accuracy, damage and range, proportional to the chosen duration. Queued squads retain the profile chosen when ordered; existing squads retain their earned training. Javelin adds its separate 30s after the multiplied Infantry duration. Training also increases Drone Infantry UAV operating range and explosive damage at launch; UAV speed/endurance remain unchanged.

Infantry, Engineer Infantry and Drone Infantry can retrain while stopped within 100 map units of a suitable operational Barracks. Select the squad, choose the desired duration factor and press Retrain. Only the additional training time is needed; cost is 25g through 2x, 50g above 2x. Progress pauses while moving, outside the radius or while the assigned Barracks is unavailable. Quality training and Javelin field rearm cannot overlap. Ten training settings are workbook-backed; upgrade, queue, unit and paused-training state are saved. Global kills include EW interception, mine kills and projectiles arriving after the shooter dies; individual XP still requires a surviving eligible attacker.

Armor, penetration, target types, terrain movement, direct-fire accuracy, suppression, cover and experience are implemented. Hill shooters gain 15% accuracy against lower ground; Hills provides 20% natural cover, replaced by stronger cover. Unarmored vehicles receive half-weight suppression events; armored vehicles remain immune. Theatre artillery HE/smoke reloads at half the sheet fire rate; UAV flight pacing is unchanged. Fifteen Game Placeholders settings expose combat tuning, applied at startup/F6 with fallback defaults. Direct fire and artillery kills award the surviving attacker the existing kill XP; attack-UAV kills credit the controlling squad/team, including each blast kill. Only enemy kills count, once per victim. Existing hover/status displays show the earned level. Engineer Infantry and Engineer Technicals build walls, trenches, bunkers and minefields in Stonecross; Bulldozers build mountain roads. Dug-in infantry show trenches. Walls, minefields and trenches use thin mesh models; compact work dimensions and wall-line controls are described below.

**5 m pieces (2026-11-22, save v48):** walls, trenches and minefields are built in 5 m pieces on a fine grid (`Battlefield.FINE`, keys offset by `FINE_BASE`), not one 83 m cell each. A line is a chain of adjacent pieces (straight, any length, any 5 m position); one click places one piece. Gold and build time are the old per-cell values times `PIECE_FRACTION` (5 m / 83 m = 0.06; placeholders, so a wall is 1.5g / 0.6s per piece, a trench 1.5g / 0.6s, a minefield 3g / 0.9s). Breaching still takes the old 10 s (wall) / 6 s (minefield) per piece. Pieces cannot sit on a bunker pad. Routing keeps the coarse grid and detours around pieces on a fine 5 m grid (`Battlefield._detour_walls`); trench cover and mines act on the piece underfoot (mines test the whole stride). Roads and bunkers stay on the coarse cell; roads move to 5 m in a later slice. The red commander still orders a single piece per named site.

Wall placement uses two clicks (start/end), snapping to a straight east–west or north–south line. The whole line must be valid and affordable before any sites are created; pending walls count toward the existing rule against sealing the outpost. Each new section costs the existing 25g/10s placeholder, while rejoining unfinished sections is free. The engineer builds the reserved sections in order; a move interrupts the queue but preserves the paid sites. Version 29 saves section directions, active sites and engineer queues. Collision, sight/fire blocking and construction reservations still use existing field cells. No new workbook balance numbers were introduced.

Buildable trenches (2026-11-18): both engineer types offer a single-cell Trench card, using the existing compact 24m model envelope. Provisional built-in cost/time: **25g / 10s**, pending an engineer-works workbook row, like the existing works placeholders. No workbook edits. An engineer must be stopped in reach to advance construction; moving away preserves the paid site and progress, and rejoining costs nothing even with zero Gold. Esc/right-click cancels the unconfirmed preview. Completed trenches persist and protect all stopped infantry in the cell, from either side, with the existing dug-in strength (0.5 built cover for direct-fire hit/suppression rules); no bunker armor/range bonus. Protection ends immediately on movement. Vehicles can cross without trench cover. Rivers/mountains, other works/sites, enemies and building footprints reject new placement. Reservations and cover remain field-cell based, despite the compact visible model. Save version **30** retains active/completed trenches through the existing works/structures state; older development saves are rejected without migration.

Work previews now fit model bounds rather than a full cell square. Finished walls are narrow straight sections, road beds are 8m-wide strips, trench models use a compact 24m envelope, and bunker earth pads are 15m across. Dug-in infantry use the same compact trench model. These are visual dimensions; a separate buildable trench option remains queued.

Placement precision (2026-11-21): ordinary production buildings follow the cursor continuously, with unchanged foundation sizes and spacing. Resource mines and Oil Wells still lock to their deposits/reservoirs. Bunkers use 5m steps within their reserved field cell, keeping the full 15m earth pad inside that cell. Preview, construction, finished rendering and right-click infantry entry use the chosen position. Rejoining an unfinished bunker retains its paid position. Other works keep their existing grids; each field cell still reserves one work, including its cover rules. Save version **36** preserves active and completed bunker positions and rejects earlier development saves without migration.

## Verification and decisions

Current suite status and hand-check requirements live only in [M1.md](M1.md). The latest hand-check decisions are recorded in [the archived decision entry](archive/production-history.md#hand-check-changes-2026-11-15-after-d5bf3ad); earlier interviews there are historical, not outstanding tasks. Development saves reject older versions; there is no migration.

## Armored carriers, aircraft and works (2026-11-18/19)

- **APC** (Vehicle Factory, 250g/45s): BMP-2 hull and movement, heavy armor, the Technical's machine gun, carries 12 infantry members. Infantry board by right-click or order, unload from a button or a card per company, and spill out at half strength if it dies. Both factions.
- **Aircraft** (Helo Factory 600g: Chinook 300g, Apache 450g; Air Factory 800g: F-18 600g; each factory needs a Vehicle Factory, Refinery and Steel Mill): fly over any terrain at 1x / 1.5x / 3x a Technical, burn 3x / 4x / 6x vehicle Fuel while airborne and stop with no Fuel, repair and rearm only on a factory pad. Apache: chain gun and 8 Hellfire (ground only). F-18: 6 bombs (150 damage, 50 m blast) and a cannon that also hits UAVs and aircraft. Chinook: 24 infantry members, boards and unloads only while landed; helicopters may land anywhere. S300 and Anti-Air Battery hit every aircraft, the SA-7 helicopters only. Numbers are in the workbook (Vehicle Information Sheet blocks plus Game Placeholders rows 75:90). Both factions use the same rules and commander orders.
- **Bulldozer** also builds every engineer work (Wall, Trench, Bunker, Minefield); roads stay Bulldozer-only. The build bar has Military / Economy / Defense tabs.
- **Exports**: waiting pickups can be canceled from the Embassy (or by a commander `cancel_export`); stock never left, so nothing is refunded or lost.


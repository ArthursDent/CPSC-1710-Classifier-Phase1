# Version 2 technology tree

Agreed infantry design as of 2026-11-29, with draft vehicle/helicopter/artillery/aircraft additions captured 2026-12-06. The Research Facility, infantry branch and vehicle nodes Woodland Mobility / Active Drone Defense / Bradley/Abrams Scout Drone / Chinook Vehicle Transport / Mobile Radar are integrated (implementation notes below). The other nodes remain draft. A frozen Test Version 1 build or release snapshot has not been created by this work.

## Research and equipment rules

- Research restarts each match. Each player may have one research facility for now, with only one project researched at a time. Selecting the active project is the player's allocation decision; research output cannot be split among projects.
- The research facility generates a separate research resource. Each technology node defines its research cost and unlock gates within the tree.
- The facility applies its research output directly to the selected project. Unused output does not accumulate in a stored research balance.
- Redirecting research pauses the previous project without losing its accumulated progress. Allocating research to it again resumes progress.
- Research unlocks equipment for purchase; it does not automatically equip troops.
- **User correction, 2026-12-06:** equipment adds one item per squad, except grenades (one per living soldier). Prices and slots apply to the squad. Infantry must reach a Barracks or supply center to receive equipment.
- The first time a squad equips a new item, training takes 30 seconds. Training is tracked on the selectable squad.
- Normal infantry can receive improvements from both the Shock Troop and Raider branches; these are not separate unit types.
- Each squad initially has one equipment slot. Body armour occupies the same slot as weapon attachments.
- Expanded Equipment Capacity increases squad capacity to two slots. Any two different items may be combined.
- Grenades, Javelins and Stingers require resupply.

## Infantry research tree

Prerequisites follow the user's diagram and subsequent decisions. Node names are working names.

| Tier | Technology | Prerequisite | Effect |
| --- | --- | --- | --- |
| 1 | Machine-Gun Attachment | Starting infantry | Unlocks purchase of one machine-gun attachment per squad. Adds 50% damage against enemy personnel alongside existing weapons. Deployment takes 3, 2 or 1 seconds according to training level. |
| 2 | Shock Troop Equipment | Machine-Gun Attachment | Unlocks body armour for purchase: 10% less incoming infantry damage; occupies an equipment slot. |
| 2 | Raider Training | Machine-Gun Attachment | Woodland movement and helicopter assault capability; exact movement benefit remains open. |
| 3 | Grenade Training | Shock Troop Equipment | Unlocks grenades. Initial diagram: one grenade per soldier, 50 damage in a small radius; exact radius remains open. Requires resupply. |
| 3 | Specialist Weapons | Shock Troop Equipment | Unlocks purchase of Javelin and Stinger attachments. Both require resupply. |
| 3 | Close-Quarters Battle | Shock Troop Equipment | Adds 25% damage within 25% of the weapon's maximum range. |
| 3 | Fast-Rope Insertion | Raider Training | Infantry can fast-rope into woodland without the helicopter landing. |
| 3 | Airborne Drone Operations | Raider Training | Enables drone operations from helicopters; launch, control and recovery details remain open. |
| 4 | Expanded Equipment Capacity | Specialist Weapons only | Two equipment slots per squad, allowing any two different items. Grenade Training and Close-Quarters Battle are not prerequisites. |
| 4 | Sniper Teams | Airborne Drone Operations | User update 2026-12-06: recruit a separate three-person team, attachable to an infantry squad using one squad equipment slot. The team has twice normal infantry weapon range. Detection distance is 50% of normal while moving and 25% while stationary. Firing reveals the team. Camouflage returns after 5 seconds without firing, provided no enemy is close enough to detect the team under the applicable movement rule. |

## Infantry research costs and times

Agreed research baseline: one operational research facility produces 1 research point per simulation second. Each project completes when its point cost is met; there is no additional completion timer. Times below assume uninterrupted research and satisfied combat gates. Facility construction is separate (provisional 250 Gold / 60 seconds in the local implementation).

| Tier | Technology | Research points | Research time |
| --- | --- | --- | --- |
| 1 | Machine-Gun Attachment | 60 | 1 minute |
| 2 | Shock Troop Equipment | 90 | 1 minute 30 seconds |
| 2 | Raider Training | 90 | 1 minute 30 seconds |
| 3 | Grenade Training | 120 | 2 minutes |
| 3 | Specialist Weapons | 180 | 3 minutes |
| 3 | Close-Quarters Battle | 120 | 2 minutes |
| 3 | Fast-Rope Insertion | 120 | 2 minutes |
| 3 | Airborne Drone Operations | 180 | 3 minutes |
| 4 | Expanded Equipment Capacity | 240 | 4 minutes |
| 4 | Sniper Teams | 240 | 4 minutes |

## Drone research tree (implemented 2026-12-06)

This table is the original diagram. The agreed and implemented rules, which replace the drone items under Open design decisions, are in [drone-research-decisions.md](drone-research-decisions.md).

| Technology | Prerequisite / position | Diagram effect |
| --- | --- | --- |
| Yo-Yo Ops | Drone branch starting node | Unlocks ISR handover between two drone units, maintaining coverage of the same sector with two drones. |
| Eyes Everywhere Drone | Yo-Yo Ops | A drone unit can put two ISR drones up at once. |
| GPS-Hardened Drone | Yo-Yo Ops | Gives a drone a 25% chance to ignore EW jamming. Jamming lasts 5 seconds. |
| Mobile Ground Control Station | Eyes Everywhere Drone | Drone units can move at 50% of normal speed while operating drones. |
| Improved Thermals | Eyes Everywhere Drone | Detect infantry in woodland at 50% of the normal maximum range. |
| Radio Relay ISR Drones | GPS-Hardened Drone | ISR drones can extend the range of FPV drones. |
| Airborne Jammer | Radio Relay ISR Drones | Medium and large ISR drones can mount and deliver a jammer drone. |
| Fiber-FPV | Radio Relay ISR Drones | Adds a fiber-optic FPV drone that cannot be jammed and can only be stopped by anti-air fire. |
| Thermobaric Charges | GPS-Hardened Drone | Replaces the explosive drone with a thermobaric charge that deals 50% increased damage to trenches and bunkers. |
| Marsupial | Thermobaric Charges | Unloads 2 FPV drones launched off a long-range ISR drone. |

## Vehicle and aircraft updates (draft)

Except Woodland Mobility, Active Drone Defense, Bradley/Abrams Scout Drone, Chinook Vehicle Transport and Mobile Radar (implemented below with provisional costs), the following nodes remain draft until names, branches, prerequisites, research costs, combat gates and purchase costs are agreed.

### Vehicles

| Technology / equipment | Unlock or effect | Status |
| --- | --- | --- |
| Woodland Mobility | Vehicles move twice as fast through trees. Apply the multiplier to existing vehicle woodland movement rather than changing normal vehicle speed or road speed. | Implemented first slice, provisional Tier 1 / 60 RP |
| Bradley/Abrams Scout Drone | Bradley/Abrams formations launch one small ISR from stock, remain stopped while operating it, and recover it through the normal return flow. Reuses small ISR flight/range/sight rules. | Implemented, provisional Tier 2 / 90 RP after Woodland Mobility |
| Active Drone Defense | Vehicles automatically engage visible hostile small drones. One attempt per formation every 2 seconds, 50% hit chance. Provisional 100 m range, personal sight required, no ammunition cost; misses consume cooldown. | Implemented, provisional Tier 2 / 90 RP after Woodland Mobility |
| Mobile Radar | Separate unarmed radar vehicle. Detects airborne aircraft/UAVs at 2.5x normal sight through terrain/smoke; enemy artillery/mortar shots within radar range leave a firing-position marker for 30 s. | Implemented, provisional Tier 3 / 120 RP after Active Drone Defense |
| Vehicle Ammunition Cache | Armed ground vehicles carry one spare full reload of ammunition onboard and reload automatically in the field over 3 s when empty; refilled at depots/caches. | Implemented 2026-12-12, provisional Tier 3 / 120 RP after Active Drone Defense |
| Chinook Vehicle Transport | A landed Chinook carries one empty light Technical formation instead of troops. Uses normal boarding and landed unload controls; heavy vehicles and nested cargo excluded. | Implemented, provisional Tier 3 / 120 RP after Vehicle Scout Drone |

### Helicopters

| Technology / equipment | Unlock or effect | Status |
| --- | --- | --- |
| Little Bird | Unlocks a small, fast Blackhawk helicopter that can carry 6 personnel at a time. Split Infantry or Special Forces must be one of the accepted passenger groups; exact rules for selecting, mixing or switching them remain open. | Implemented (Aircraft tab; see campaign/research.gd) |
| Helicopter EW | Adds electronic-warfare capability to a helicopter. It blocks small drones; radius, vulnerable drone types, effect duration and whether the EW aircraft remains detectable remain open. | Implemented (Aircraft tab; see campaign/research.gd) |
| Nap-of-the-Earth Flight | Helicopters can fly low enough to avoid radar detection at 50% of the normal detection distance. It also needs a normal sight or radar threshold, radar types covered, speed penalty and low-altitude terrain restrictions. | Implemented (Aircraft tab; see campaign/research.gd) |

### Artillery

| Technology / equipment | Unlock or effect | Status |
| --- | --- | --- |
| GPS-Guided Munition | A guided munition follows a moving unit 50% better. | Implemented 2026-12-12, provisional Tier 2 / 90 RP after Range Extension: 105/155 mm HE auto-fired at a moving unit (it has a destination) uses half the inner/outer dispersion squares. Ground-point fire missions, smoke and mortars unchanged. |
| Artillery Range Extension | Extends artillery range by 15%. | Implemented 2026-12-12, provisional Tier 1 / 60 RP, no gate: existing and new 105/155 mm guns get fire range x1.15 (mortars unchanged). Research Facility Artillery tab; Global Settings rows 130–131; save v148; armor-focused scripted commander includes both nodes. |

### Aircraft

| Technology / equipment | Unlock or effect | Status |
| --- | --- | --- |
| Airstrip | Engineers and Bulldozers can construct an airstrip. Same width and twice the length of the Military Training Complex; cost 250 Gold, build time 60 seconds, flat ground only. Allows forward landing and refueling. | Built; research-gated 2026-12-12 (see Aircraft research below) |
| C-130 Transport Aircraft | Unlocks a C-130 in the aircraft branch. Cost 300 Gold, production time 45 seconds, and the same health and speed as the F-18. Unarmed. Carries 4 units or 4 railcars of equipment. | Built; research-gated 2026-12-12 (see Aircraft research below) |
| Paratroopers | Unlocks airborne infantry drops. Soldiers must drop out of an aircraft and are detectable by radar. Requires the 3-person Infantry unlock, C-130 transport availability and infantry training. | Built; research-gated 2026-12-12 (see Aircraft research below) |
| Jet Payload | A jet carries 2 more bombs. Confirm whether this is a fixed upgrade or a purchasable munitions choice. | Implemented (Aircraft tab; see campaign/research.gd) |
| Jet Survivability | A jet has a 50% chance to evade or be missed by each surface-to-air shot. Determine whether the roll replaces hit resolution or acts as armor, and whether the probability changes by missile type. | Implemented (Aircraft tab; see campaign/research.gd) |

Timing from the start of research, excluding facility construction, equipment delivery, purchase and first-use training:

- Machine gun: 1 minute.
- Body armour or Raider Training: 2 minutes 30 seconds along its direct path.
- Two equipment slots: 9 minutes 30 seconds via Machine-Gun Attachment, Shock Troop Equipment and Specialist Weapons.
- Sniper Teams: 9 minutes 30 seconds via Machine-Gun Attachment, Raider Training and Airborne Drone Operations. Fast-Rope Insertion is a sibling technology, not a prerequisite.
- All infantry research: 1,440 points, or 24 minutes with no idle time.

The equal Tier 4 path costs allow an early choice between equipment combinations and sniper capability. Researching side branches delays those unlocks. Equipment purchase prices remain separate from research point costs.

## Combat gates

Each tier also requires a minimum amount of damage dealt to encourage skirmishing. Damage dealt by the player's infantry counts double, regardless of enemy target type. The following thresholds are agreed initial balance values; they have not yet been playtested.

| Tier | Cumulative combat score required |
| --- | --- |
| 1 | 0 |
| 2 | 500 |
| 3 | 1,500 |
| 4 | 3,000 |

The attacker determines the multiplier: damage dealt by the player's infantry counts twice; damage dealt by the player's other forces counts once. Proposed remaining counting rules: count actual enemy HP removed after mitigation and cap each hit at remaining HP; exclude friendly damage, overkill and structures. Use a player-wide match total that is not spent when researching. Damage earned before reaching a tier counts toward later gates. Whether infantry-operated drones use the infantry multiplier remains open.

Proposed gate behavior: a project's tier threshold and prerequisite technologies must be satisfied before research starts or resumes. Tier 1 remains available without combat so the initial machine gun can be researched. Research times remain the minimum time investment; combat gates can delay the path.

## Vehicle research nodes (implemented 2026-12-06)

- The Research Facility panel now has Infantry and Vehicles tabs sharing the same one-project allocation. Woodland Mobility starts the vehicle branch: provisional Tier 1, no prerequisite or combat gate, 60 RP (60 seconds at full staffing). Cost lives in Global Settings row 105, with the same built-in fallback.
- Completion automatically doubles the faction's current woodland movement for technicals, armour, trucks, engineering/mining vehicles, vehicle UAS teams and towed 105/155 mm artillery. Existing and newly produced vehicles use the same rule. Infantry, foot mortar crews, aircraft, drones, trains and neutral trucks receive no bonus. Road/open-ground speeds, formation caps, suppression and fuel penalties retain their existing rules.
- Active Drone Defense follows Woodland Mobility: provisional Tier 2, 90 RP and the existing 500 combat-score gate. Each living ground-vehicle formation (same ground classes as Woodland Mobility) automatically attempts to destroy the nearest personally visible hostile small UAV within 100 m. There is one 50% roll per attempt, using the saved combat RNG; both hits and misses start a 2-second cooldown. No ammo cost; disengaged formations hold fire. Medium/large UAVs, manned aircraft, friendly drones and unseen/out-of-range targets are excluded. Smoke and terrain use existing personal sight rules. New and existing vehicles use the faction's unlock.
- Successful interceptions use normal UAV removal, operator-link cleanup, combat score and kill credit; no drone stock is refunded. Shot events use the existing anti-air effect. Vehicle hover text reports ready/cooldown. Global Settings rows 106-109 hold research cost, range, interval and hit chance; range/cost/prerequisite/automatic equipment are provisional.
- Bradley/Abrams Scout Drone is a sibling of Active Drone Defense: provisional Tier 2 / 90 RP after Woodland Mobility, with the existing 500 combat-score gate. Unlocks both existing and newly produced Bradley/Abrams formations, one small ISR per formation. Vehicles remain armed but must stop to launch and hold until the UAV returns or is lost. Other vehicles, FPV and medium/large UAVs are excluded. Each launch spends one Small ISR stock; normal recovery refunds it and losses require replacement stock. The world UI retains the existing operational UAV Factory requirement.
- Vehicle scouts use the live small ISR settings (baseline 90 s endurance, 300 map-unit leash, approximately 1,250 m) and normal sight, waypoint, search, battery-return, interception and operator-loss rules. They share discovered contacts with their faction. Global Settings row 110 holds the provisional 90 RP cost. No extra purchase or training timer was introduced; this and the stationary operator rule need playtesting.
- Vehicle UI exposes ISR launch/recall, go-to and search controls; mixed selections retain infantry FPV controls. Researched vehicles remain in armor selection and also join drone selection. Existing models are reused; art creation and integration remain with the other session. Scripted commanders do not choose research or launch vehicle scouts in this slice; their tank combat classification is unchanged.
- Chinook Vehicle Transport follows Vehicle Scout Drone: provisional Tier 3 / 120 RP, with the existing 1,500 combat-score gate. Both factions can load one entire empty Technical, Anti-Armor Technical, Engineer Technical or EW Vehicle formation into a landed Chinook. It consumes the full 24-person payload, so troops and a second vehicle formation cannot share the flight. Bradley/Abrams, BMP/APC, bulldozers, cargo trucks, artillery and aircraft remain excluded. Recover any UAVs and empty passenger/freight cargo before loading. Research creates no vehicle; the player transports an existing formation.
- Right-click the landed Chinook with the vehicle selected to board. Normal flight carries its complete state; land, then use Unload or the vehicle's cargo card. Raider/Fast-Rope never permit airborne vehicle unloading. Drop positions use the vehicle's passability and avoid walls within about 83 m; an unload with no legal position keeps the vehicle aboard. A crash uses the existing 50% HP spill rule; if no nearby passable vehicle position exists, the cargo is lost. The payload UI reads 1/1 and vehicle cargo never enters infantry rope state. Global Settings row 111 holds the provisional cost. Eligibility, formation-sized payload and this capacity replacement require playtesting.
- Existing Chinook/vehicle models are reused without adding transport art or animations; the other session owns art creation and integration. Scripted commanders do not research or plan vehicle airlifts yet.
- Switching between infantry and vehicle projects retains progress. Both factions' active project, progress and completion use the existing research save state; vehicle payloads, scout/operator links, flight state, defense cooldowns and combat RNG round-trip with the world. Save v129, no migration.
- Mobile Radar follows Active Drone Defense: provisional Tier 3 / 120 RP and 1,500 combat score. Research unlocks a separate vehicle at Vehicle Factory Level 2 (150g, one Steel from the factory store, 30 s, two personnel; one vehicle, 100 HP). It is unarmed and has its own truck model with a turning radar head (2026-12-12, art #16), with a dedicated radar production icon and held-Shift detection-range ring. No new art assets. Both factions use the same rules.
- Radar operates while moving or stopped. Airborne manned aircraft and UAVs are shared faction contacts within 2.5x the radar vehicle's normal sight (baseline about 1,042 m). Radar ignores smoke, terrain and ground sight blockers; parked aircraft and ground units retain ordinary sight rules. Hills do not multiply radar range. Destroyed radars stop sensing.
- Each hostile mortar/105/155 mm HE or smoke salvo within radar range creates or refreshes a 30 s report at the exact firing position. Reports do not reveal a ground-unit contact, follow a moved gun, or automatically target it. The player can use normal ground bombardment on the marked position. Purple world rings and minimap markers show only the player faction's reports; the world label identifies radar and counts down. Reports persist after a radar is lost until expiry. No false reports, detection delay or radar countermeasures in this provisional slice.
- Workbook: Vehicle Information Sheet rows 92–94 hold the new vehicle; Global Settings rows 122–124 hold RP cost, sight multiplier and report lifetime. All existing cells/styles are preserved. World saves are v131, development-only, no migration; research progress, queued/deployed radars and both factions' report positions/lifetimes are saved.
- All other vehicle proposals remain draft; their prerequisites, costs and open mechanics still need decisions. Scripted commanders do not select research yet.

## Aircraft transport research (2026-12-12, user decision: gate for now)

Provisional chain in the Aircraft tab: **Airstrip** (Tier 1, 60 RP) → **C-130 Transport** (Tier 2, 90 RP) → **Paratroopers** (Tier 3, 120 RP). Airstrip research is required to build an Airstrip, C-130 research to queue a C-130, and Paratroopers to order a paradrop: forces rule, commander observation (`paradrop` is false until researched) and the transport button (which unloads a landed C-130 instead). The combined-arms start grants all research, so its pre-loaded C-130s still drop. Global Settings rows 132–134; save v149. Tiers and costs are placeholders.

## Infantry Jammer gating (2026-12-12, user decision)

The infantry Jammer kit belongs under **Specialist Weapons** with no node of its own: recruiting a Jammer squad at a Barracks or fitting one in the field returns "Research Specialist Weapons" until it is researched, the same as Javelin and SA-7. Cost, timers, the one-kit rule and the on/off switch are unchanged. Starts that grant all research are unaffected. Covered by `test_training`.

## Scripted commander research use (2026-12-12)

Scripted commanders already build a Research Facility and pick projects by personality (`campaign/commander/scripted_commander.gd` `_research`). Headless commander matches now wire both factions' Production to research, so research-gated products unlock for commanders as they do in the world (previously stayed "Research X" forever). After Mobile Radar, Little Bird or C-130 research, a commander queues one of that unit and no second while one is owned or queued. Air commanders fly them: the Little Bird shares the Chinook shuttle (board at the helo pad, fly to the launch line, land, unload, return) but seats only companies with 6 or fewer alive members, so full companies wait for the Chinook. Once Paratroopers is researched, a landed C-130 boards idle home companies (up to 48 seats, stopping at 24 loaded), paradrops them on the launch line and returns to base; landed companies within 90 m of the launch line then attack. With Raider Training, the Little Bird stops over the launch line and unloads from the hover; if it is still loaded on the next decision (woodland without Fast-Rope), it lands and unloads as before. The Chinook always lands. The Little Bird also avoids known air defence: it takes the first drop (launch line, then ~250 m either side, then pulled back toward home) whose point and straight flight from the pad stay outside every anti-air report under 240 s old (sheet reach +20%), and holds on its pad if all are covered. Chinook and C-130 ignore air defence (user: not the C-130). Provisional: drops have no timing or air-defence check. When no infantry company is waiting and Chinook Vehicle Transport is researched, the Chinook instead lifts one idle combat light vehicle (Technical/Anti-Armor Technical; airlift-eligible, empty) from home to the launch line, where it joins the attack. Covered in `test_commander_parity`.

## Open design decisions

- Confirm the provisional combat counting, construction costs and equipment rules in the implementation notes below after playtesting. Paused projects retain progress.
- Drone-tree names and tier placement; Yo-Yo coverage handover range and switching behavior.
- Eyes Everywhere drone capacity, whether both ISR drones share one operator stock and whether simultaneous launch consumes separate drone stores.
- GPS-Hardened jamming immunity roll: whether 25% is per jamming pulse or independent resistance, and whether 5-second jamming remains on the protected drone.
- Mobile Ground Control speed percentage, movement restrictions while airborne drones are controlled, and whether the 50% speed applies to the operator or the drone unit.
- Improved Thermals range, woodland-only detection rules and interaction with infantry concealment.
- Radio Relay ISR range bonus, relay duration, FPV link limits and whether relay loss ends the FPV mission.
- Airborne Jammer payload size, medium/large ISR mount cost, jammer radius/duration and whether the jammer is a separate drone.
- Fiber-FPV cost, range, control link, damage, anti-air hit behavior and whether jamming has no effect.
- Thermobaric replacement rules, 50% damage multiplier scope, trench/bunker target set and explosive stock cost.
- Marsupial carrier qualification, long-range ISR relay, two-FPV launch timing and whether the carried FPVs are reusable or consumable.
- Equipment prices, supply stock, ammunition capacities, grenade radius and replacement costs.
- Vehicle and helicopter branch placement, node names, prerequisites, research costs and combat gates for the new vehicle, radar, Chinook, Little Bird, EW and nap-of-the-earth proposals.
- Playtest the provisional Bradley/Abrams scout-drone stationary operator rule, normal small ISR settings and stock recovery. ISR is unarmed and generates no damage-score multiplier.
- Playtest Mobile Radar cost, 2.5x range, exact firing-origin reports and 30 s lifetime. Reporting delay, false reports, radar exposure and countermeasures remain deferred.
- Vehicle ammunition-cache capacity, eligibility, reload time and whether a reload is carried, purchased or resupplied.
- Playtest the provisional Chinook light-vehicle class list and one-formation/full-payload rule before extending it to heavier vehicles.
- Little Bird passenger rules for 6 personnel, Split Infantry/Special Forces selection and mixing.
- Helicopter EW radius, drone types affected, effect duration and radar detectability.
- Nap-of-the-earth coverage, terrain restrictions and movement penalty at 50% normal radar detection distance.
- GPS-guided munition eligibility and how 50% improved following is applied to current target dispersion.
- Jet payload inventory and whether the surface-to-air 50% miss chance applies per shot or per salvo.
- Airstrip width, length orientation and flat-ground tolerance relative to the current 70 x 60 m Military Training Complex; refueling time and whether landing repairs/reattaches the aircraft.
- C-130 production building, Steel and Fuel requirements, whether “4 units” means selectable infantry companies, vehicles or either, and whether 4 railcars use a combined or separate payload slot.
- 3-person Infantry unlock name, contents and Barracks level; paratrooper equipment, drop altitude, landing damage, dispersal and minimum/maximum drop count.
- Paratroopers remain radar-detectable for the full flight/drop or only during the drop; specify radar origin and reveal time.
- Machine-gun deployment restrictions, movement reset and training-level mapping; the draft discussion proposed stationary firing but this has not been explicitly settled.
- Whether equipment training is tracked per soldier or shared by the selectable unit; handling replacements, interruptions and repeat equipping.
- Equipment switching and storage; whether unequipped items are retained, refunded or discarded.
- How machine-gun and close-quarters damage bonuses combine, and which attacks receive the close-quarters bonus.
- Raider movement benefit, helicopter compatibility and drone operation details.
- Sniper reveal duration versus ongoing enemy vision, and interactions with other equipment.
- Other military branches and shared technology prerequisites.

## Next design action

Playtest the local Research Facility and infantry branch before tuning provisional equipment costs and effects. Drone, vehicle and aircraft research integration remains a later slice. Keep Version 2 implementation separate from frozen classifier collections.

## Research Facility and infantry branch (2026-12-06, local)

The user selected this branch first and clarified that equipment is **one item per squad, except grenades**. They then approved **separate attachable three-person Sniper Teams**, using provisional attachment rules. The ten infantry nodes, prerequisites, research costs and tier combat gates above are implemented. Construction, research selection, equipment actions and save/load are integrated into the merged world. Save **v125**, no migration.

- Build **Research Facility** from the Bulldozer's Military tab. Provisional 250 Gold, 60 s, 600 HP, 26 x 20 m, with ordinary staffing and construction rules. One per faction across its sites. Full staffing produces 1 RP/s; partial staffing scales output. Destruction or no staffing pauses output. Progress, completed research and combat score survive rebuilding.
- Select the facility and **Open Infantry Research Tree**. Tier columns show prerequisites, RP progress, completed nodes and combat-score requirements. Select another project to pause the old one, or use Pause. Excess output is discarded and completed projects do not automatically select a successor.
- Combat gates are checked when starting/resuming. Score is cumulative actual enemy unit HP removed, capped before overkill, doubled for infantry attackers. Friendly fire and structures are excluded. Direct-fire projectiles retain faction/infantry provenance after the shooter dies. Provisional: infantry-operated drone strikes use their infantry operator's multiplier; artillery uses 1x. Both factions have separate research state.
- Select standard Infantry, then **Infantry Equipment / Research**. Equipment is purchased and trained while stopped within 100 map units of a staffed operational Barracks or Logistics Center. The squad's home economy pays. Movement or losing depot access pauses training. First-use training is 30 s; removing an item discards it without refund but retains training. Capacity is one squad slot, then two distinct items after Expanded Equipment Capacity. Existing Jammer equipment also occupies a slot and retains its existing availability.
- Provisional equipment prices: Machine gun 50g, body armour 50g, Javelin 50g and Stinger 50g **per squad**; grenades 3g **per living soldier**. A Sniper Team costs 100g and three working-age personnel. Javelin/Stinger carry one round per squad. A depot resupply costs one Advanced Munitions and refills carried consumable equipment; grenades refill to living soldier count. Research does not automatically purchase equipment.
- Machine gun adds 50% personnel damage after stationary deployment; movement resets deployment. Provisional deployment mapping: normal/extra-trained squad at 0/0.1/0.2 training bonus takes 3/2/1 s. Body armour reduces incoming infantry direct-fire damage by 10%. CQB multiplies infantry damage by 1.25 inside a quarter of primary range, including in combination with the machine gun.
- Grenades are thrown automatically at targets within 25 m, one every 2 s while stocked, for 50 damage inside 5 m after armour. The blast can hit friendly units. These range, blast and throw timing values are provisional.
- Javelin uses its existing launcher stats. Stinger uses the existing SA-7 balance but also engages jets. Existing launcher recruitment and field-rearm controls now require Specialist Weapons; the new equipment panel supports both.
- Sniper Teams: after research, recruit at a Barracks (100g, three personnel, 30 s) or use Infantry Equipment / Research to recruit and attach one at a depot. The team is a separately selectable three-member unit with 75 HP, normal infantry movement and baseline per-member damage, double rifle range and detection reduced to 50% moving / 25% stopped. Firing reveals the team for 5 s. An attached team uses one squad equipment slot and follows its host; the host's range/concealment remain unchanged. Select a team and click **Attach to nearest Infantry (within 12)**, or **Detach**. Separate move orders detach the team. Team or host death frees the attachment. If a host boards a transport without its team, the team detaches; it can board separately using ordinary passenger capacity. Attachment, following, health and pending recruitment are saved. A detached team survives and may reattach without paying again. These attachment and balance rules are provisional.
- Provisional Raider benefit: standard Infantry move 25% faster in Woods. Raider Training allows helicopter passengers to unload from a hover over open ground; Fast-Rope additionally allows hovering unloads over Woods. The separate art session supplies the rope animation. Airborne Drone Operations lets an aboard small-Drone Infantry squad launch and recover its existing ISR/FPV drones while the helicopter hovers. Airborne Launch ISR/FPV cards are on the helicopter. The carrier holds position while passenger UAVs are up; recover them before unloading. Stock, range and endurance use existing small-UAV rules.
- Workbook: Buildings row 81; Global Settings rows 84–104 hold research output, ten RP costs, four combat gates and equipment/team prices. Infantry rows 42–44 hold the Sniper Team block; its Gold price links to Global Settings B104. Original workbook values and formulas are preserved. Other provisional effects above remain code constants.
- Art: the other session owns Blender sources, exports, infantry gear and animation wiring. The Research Facility uses its newly supplied `research_facility.glb` with a turning dish. Sniper rules expose `variant == "sniper_team"`, three members and `equipment == ["sniper"]`; attachments use team `sniper_host` and host `sniper_team` IDs.
- Open: scripted commanders do not autonomously construct a research facility or select projects/equipment. No human balance playtest. Other technology branches are not research-gated by this slice.

## Original design verification

Checked against the infantry diagram and subsequent chat decisions on 2026-11-29. Open mechanics are listed separately. Documentation only; no gameplay tests run.

## Art assets: C-130, airstrip and paratroopers (2026-12-06)

Built, exported and import-checked, then wired into the game by the paradrop slice below.

- `assets/models/aircraft/c130.glb`: real-size C-130 (29.8 m long, 40.4 m span), grey baked atlas, 2,600 triangles, six meshes, one material. Pivots `HC_Prop1..4` (one looping one-second `Animation`, zero lead-in, all four turn the same way), `HC_Ramp` (rear-ramp hinge, not animated) and empties `HC_JumpDoorL/R`. Source `art_source/aircraft/c130.blend` / `c130_build.py`; bake with `body_mats=[]`, `panel=(1.4, 0.23, None)`, then `export_glb(..., slide_to_zero=True)` (new opt-in flag in `atlas_pipeline.py`). `aircraft_models.gd` needs a `c130` entry and team-marking position.
- `assets/models/buildings/airstrip.glb`: 70 x 120 m footprint per the proposal above (runway 26 m wide along the long axis, threshold and centreline markings, edge posts, apron with one C-130 stand, control cabin, windsock, fuel bladders, tent). Flat materials, 880 triangles. Empties `AS_ThresholdN/S`, `AS_Parking0`, `AS_TowerTop`. Size and position are constants in `art_source/buildings/airstrip_build.py`, since the open questions above may change them; export with `airstrip_export.py`.
- `assets/models/infantry/paratrooper_parachute.glb`: round canopy (6.8 m), suspension lines, risers to the rest-pose shoulders, chest reserve and front rucksack, 452 triangles. Attach it as an identity child of the rifleman's root, not a bone socket, so the canopy does not swing with the chest bone.
- `assets/models/infantry/paratrooper_stick.glb`: drop formation, empties `PT_Slot00..11` for one 12-member rifle squad leaving both jump doors alternately. Slot 00 jumped first (origin, lowest); each later slot is 12 m further along the -Y track and 3 m higher, alternating 9 m left/right. Spacing is game-compressed, and the world can use the first N slots for smaller drops. Source `art_source/infantry/paratrooper_kit.blend` (rifleman kept as fit reference) / `paratrooper_kit_build.py` / `paratrooper_kit_export.py`.
- Rifleman clips (`art_source/infantry/paratrooper_clips_build.py`, run in `rifleman.blend`, then the normal rifleman export; 55 clips): `para_descent` (2 s loop, hands on the risers, legs together, slow sway) and `para_land` (1.5 s touchdown, crouch, rise ending on `idle_rifle` frame 0). The canopy's reversed underside copy was removed (it z-fought); the kit materials are double-sided in glTF.
- `paratrooper_stick.glb` is not used by the world: the stick spacing comes from the rules (`paradrop_spacing_m`) and the world's formation offsets.

## Art assets: Little Bird, F/A-18 upgrades and Helicopter EW pod (2026-12-06)

Built in Blender 5.3 using `art_source/pipeline/model_kit.py`, exported to `assets/models/aircraft/`, import-checked in Godot 4.7, and visually inspected via Blender workbench previews (`outputs/aircraft-art-20261206/`); not yet wired into gameplay rules.

- `assets/models/aircraft/little_bird.glb`: real-size MH-6 Little Bird (~7.5 m long, 8.3 m 5-blade main rotor, ~2.7 m tall), 1,160 triangles, 3 meshes (`LB_Airframe`, `LB_MainRotorBlades`, `LB_TailRotorBlades`), animated rotor pivots (`LB_MainRotor`, `LB_TailRotor`), twin 3-seat external benches with empties `LB_SeatL0..2` / `LB_SeatR0..2`. Source `art_source/aircraft/little_bird.blend`, `little_bird_build.py`, `little_bird_export.py`.
- `assets/models/aircraft/f18_payload.glb`: **Jet Payload (+2 bombs)** — twin underwing pylons + 2× JDAM/Mk-82 bombs with yellow HE nose bands, 368 triangles, 1 mesh (`FP_Payload`), aligned to `f18.glb` wing stations (`x = ±2.45`, attach as identity child of `F18_Root`).
- `assets/models/aircraft/f18_ecm_pod.glb`: **Jet Survivability** — twin outboard AN/ALQ-184-style ECM jamming pods + aft chaff/flare dispensers, 424 triangles, 1 mesh (`FE_ECMPods`), aligned to `f18.glb` outboard wing stations (`x = ±3.85`, attach as identity child of `F18_Root`).
- `assets/models/aircraft/heli_ew_pod.glb`: **Helicopter EW** — ventral/side-mounted drone jammer pod with radome cones, ventral dish, RF band and angled blade antennas, 336 triangles, 1 mesh (`HE_EWPod`), mount bracket centered at origin.
- Source for the three upgrade kits: `art_source/aircraft/aircraft_upgrades.blend` / `aircraft_upgrades_build.py`.

## C-130 paradrop slice (implemented 2026-12-06, local and uncommitted)

The user chose the full playable feature, with the proposal's numbers and placeholders for every open rule.

- **Catalogue and workbook:** Air Factory makes the C-130 (300 Gold, 45 s, 4 pop, 200 HP, unarmed, 48 members, fuel x10). The Airstrip costs 250 Gold and takes 60 s; it has 800 HP, a 70 x 120 m footprint, and needs flat Open passable ground at its corners and centre. Rows: Vehicle sheet 86-90, Buildings row 80, Global Settings 80-81 (`Paradrop descent time (s)` 15, `Paradrop company spacing (m)` 40).
- **Rules (`forces_core.gd`):**
  - Boarding: troops board only while the C-130 is parked.
  - The paradrop order: the C-130 takes off, flies to the drop point, and every company jumps there. The companies are spread along the track 40 m apart, alternating sides. Then the aircraft returns.
  - Under canopy (15 s), a company:
    - cannot move, fire, board or take cover;
    - can be hit;
    - is visible to the other side anywhere (radar).
  - Orders given during the descent wait until it lands.
  - Landing: jets and the C-130 land on the nearest own operational Airstrip when it is nearer than the home pad. The C-130 parks on the Airstrip's stand.
  - Both factions use these rules.
- **Commander:** `paradrop` order type (targets: contacts, sites, home), with `paradrop` and `descending` observation fields.
- **World:**
  - The C-130 model.
  - The Airstrip in the Bulldozer military tab, with an icon and model.
  - The C-130's transport button reads **Paradrop n/48**; clicking it and then the ground issues the drop.
  - The route overlay labels the leg PARADROP and draws a dashed return leg to the landing site.
  - Jumpers fall from the aircraft's height under parachutes, with weapons stowed and the stick opened out. They close up in the last seconds, then play the touchdown clip.
  - Hover status shows "Under canopy".
- **Save:** v119, with no migration.
- **Placeholders and deviations:**
  - Only Bulldozers build Airstrips, not engineers.
  - There is no 3-person-infantry prerequisite.
  - "4 units" is read as 48 members.
  - No railcar payload.
  - The scripted AI never orders a paradrop.
  - Airstrip orientation is fixed (runway north-south).
  - The aircraft flies at drone height.


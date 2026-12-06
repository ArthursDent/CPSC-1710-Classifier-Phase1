# Version 2 technology tree

Agreed infantry design as of 2026-11-29, with draft vehicle/helicopter/artillery/aircraft additions captured 2026-12-06. The Research Facility, infantry branch and first vehicle node (Woodland Mobility) are integrated (implementation notes below). The other nodes remain draft. A frozen Test Version 1 build or release snapshot has not been created by this work.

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

## Drone research tree (draft from diagram)

This branch is captured from the user's drone diagram. Wording and mechanics below follow the diagram unless marked as open.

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

Except Woodland Mobility (implemented below with a provisional cost), the following nodes remain draft until names, branches, prerequisites, research costs, combat gates and purchase costs are agreed.

### Vehicles

| Technology / equipment | Unlock or effect | Status |
| --- | --- | --- |
| Woodland Mobility | Vehicles move twice as fast through trees. Apply the multiplier to existing vehicle woodland movement rather than changing normal vehicle speed or road speed. | Implemented first slice, provisional Tier 1 / 60 RP |
| Bradley/Abrams Scout Drone | Bradley Fighting Vehicles and Abrams Tanks carry or launch an ISR drone that scouts ahead of the vehicle. Aircraft behavior, launch range, endurance and recovery remain open. | Proposed |
| Active Drone Defense | Vehicles automatically engage small drones. Each attempt occurs every 2 seconds and has a 50% hit chance. Confirm whether tracking, line of sight and ammunition or cooldown consumption are separate. | Proposed |
| Mobile Radar | Purchasable as a separate vehicle. Reports the origin site of artillery and mortar fire. Also detects aircraft beyond 2x normal sight range. Display, false reports and countermeasures remain open. | Proposed |
| Vehicle Ammunition Cache | Allows a vehicle to take a reload of ammunition. The user has not supplied the reload quantity, which vehicles are eligible, storage location or resupply time; these remain open. | Proposed, incomplete |
| Chinook Vehicle Transport | A Chinook can place a vehicle. Define which vehicle classes fit, loading/unloading, transport priority and whether the vehicle is purchased, commanded or rescinded from the Chinook separately. | Proposed |

### Helicopters

| Technology / equipment | Unlock or effect | Status |
| --- | --- | --- |
| Little Bird | Unlocks a small, fast Blackhawk helicopter that can carry 6 personnel at a time. Split Infantry or Special Forces must be one of the accepted passenger groups; exact rules for selecting, mixing or switching them remain open. | Proposed |
| Helicopter EW | Adds electronic-warfare capability to a helicopter. It blocks small drones; radius, vulnerable drone types, effect duration and whether the EW aircraft remains detectable remain open. | Proposed |
| Nap-of-the-Earth Flight | Helicopters can fly low enough to avoid radar detection at 50% of the normal detection distance. It also needs a normal sight or radar threshold, radar types covered, speed penalty and low-altitude terrain restrictions. | Proposed |

### Artillery

| Technology / equipment | Unlock or effect | Status |
| --- | --- | --- |
| GPS-Guided Munition | A guided munition follows a moving unit 50% better. Define the improvement numerically against existing terminal dispersion and the units or ammunition classes eligible. | Proposed |
| Artillery Range Extension | Extends artillery range by 15%. Calibre-specific range should be multiplied by 1.15 without changing the existing base 105 mm/155 mm relationship. | Proposed |

### Aircraft

| Technology / equipment | Unlock or effect | Status |
| --- | --- | --- |
| Airstrip | Engineers and Bulldozers can construct an airstrip. Same width and twice the length of the Military Training Complex; cost 250 Gold, build time 60 seconds, flat ground only. Allows forward landing and refueling. | Proposed |
| C-130 Transport Aircraft | Unlocks a C-130 in the aircraft branch. Cost 300 Gold, production time 45 seconds, and the same health and speed as the F-18. Unarmed. Carries 4 units or 4 railcars of equipment. | Proposed |
| Paratroopers | Unlocks airborne infantry drops. Soldiers must drop out of an aircraft and are detectable by radar. Requires the 3-person Infantry unlock, C-130 transport availability and infantry training. | Proposed |
| Jet Payload | A jet carries 2 more bombs. Confirm whether this is a fixed upgrade or a purchasable munitions choice. | Proposed |
| Jet Survivability | A jet has a 50% chance to evade or be missed by each surface-to-air shot. Determine whether the roll replaces hit resolution or acts as armor, and whether the probability changes by missile type. | Proposed |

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

## Vehicle research first slice (implemented 2026-12-06)

- The Research Facility panel now has Infantry and Vehicles tabs sharing the same one-project allocation. Woodland Mobility starts the vehicle branch: provisional Tier 1, no prerequisite or combat gate, 60 RP (60 seconds at full staffing). Cost lives in Global Settings row 105, with the same built-in fallback.
- Completion automatically doubles the faction's current woodland movement for technicals, armour, trucks, engineering/mining vehicles, vehicle UAS teams and towed 105/155 mm artillery. Existing and newly produced vehicles use the same rule. Infantry, foot mortar crews, aircraft, drones, trains and neutral trucks receive no bonus. Road/open-ground speeds, formation caps, suppression and fuel penalties retain their existing rules.
- Switching between infantry and vehicle projects retains progress. Both factions' active project, progress and completion use the existing research save state. Save v126, no migration.
- All other vehicle proposals remain draft; their prerequisites, costs and open mechanics still need decisions. Scripted commanders do not select research yet.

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
- Bradley/Abrams scout-drone launch, control, endurance and recovery; whether it uses the infantry drone multiplier.
- Mobile radar presentation and rules: originating-site confidence, reporting delay, false reports, EW detection and countermeasures.
- Vehicle ammunition-cache capacity, eligibility, reload time and whether a reload is carried, purchased or resupplied.
- Chinook vehicle capacity and the vehicle classes that can be loaded.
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
- Whether the jammer named in the original diagram receives its own research node or belongs under Specialist Weapons. Only Javelin and Stinger unlocks have been agreed there.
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


# Mortars and artillery dispersion

Design agreed 2026-12-06. Shared HE dispersion/friendly fire and the level-one Barracks 60 mm option are implemented locally. The 81 mm and 120 mm products, transport and delayed impacts remain unimplemented. Blender assets were built in a separate user session.

## 60 mm implementation status (2026-12-06)

`mortar_60` is a level-one Barracks product: 75 Gold, 20 seconds, three personnel, 150 HP. Both factions and the commander catalogue share the option. It uses one shell per six seconds, the live Abrams sheet range times two, and half the live small attack-drone raw damage. Mortar HE falls linearly to zero at the 8 m blast edge; shared HE sampling supplies 30/90 m dispersion and unrestricted friendly fire. Other protection, ammunition and suppression behavior remains the existing artillery path; no new ammunition inventory is introduced.

The crew moves on foot, takes 8 seconds to Lay Guns and 5 seconds to Recover Guns, and stays packed after travel. World controls, selection/range indicators, tooltip, procedural icon and the supplied `mortar_60mm.glb` are integrated. Three rifleman crew surround one deployed mortar; the deployed prop is hidden when packed, without a carried-mortar prop. Existing shell/impact effects are reused. Shells still resolve immediately.

Workbook controls are in `Infantry!A30:AA32`: cost, crew, health, production time, cadence, range/damage multipliers, blast, dispersion and deployment durations. The range/damage display cells reference the Abrams/drone source cells; spawned units also read those live product references. Existing workbook values/formulas, including concurrent aircraft additions, were preserved. Workbook formulas and saved renders checked.

Save version 118 introduced the mortar; the shared tree is now v119 after concurrent aircraft work. Deployment, packing, destinations, mission and RNG use existing save state; older development saves are rejected. Focused verification: nine suites passed (artillery deployment, faction artillery, world armor/artillery, balance, production rules, commander offers/fire missions, Call for Fire and world saves); rendered world suite also passed and deployed/impact screenshots were inspected. Evidence: `outputs/mortar-60-20261206/`. No full regression or balance playtest for this slice. One next action: implement the level-two 81 mm Barracks option through the same integrated paths.

## 81 mm implementation status (2026-12-06)

`mortar_81` is a Barracks product gated on `training_level` 2 (`queue_error` returns "Needs Barracks Level 2", which also hides it from commander offers): 125 Gold, 30 seconds, six personnel, 300 HP, one mortar, both factions. 2.5x live Abrams range, half the live `uas_team_medium` attack per shell (product key `damage_ref`; the 60 mm uses `drone_infantry`), one shell per 8 s, 12 m blast to zero at the edge, 45/135 m dispersion, 8 s Lay / 5 s Recover. Code paths that special-cased `mortar_60` now match any `mortar_` variant (spawn, reload, world model `mortar_81mm.glb`, tooltip, icon). Workbook `Infantry!A34:AA36` (copy of the 60 mm block; F36 = `'Drone Factory'!F6*V36`, I36 = Abrams range x U36); no existing cell changed. Save v121, no migration. **Verified:** faction_artillery, production, world_armor_artillery (also rendered: `outputs/mortar-81-20261206/world-mortar-81.png`, inspected), balance_sheet, world_save, commander_action_offers, commander_fire_mission pass. No full regression or balance playtest.

## 120 mm implementation status (2026-12-06)

`mortar_120` is a Barracks level-3 product: 300 Gold, 50 s, 12 personnel. One finished item emits two production results (`teams` 2), each charged half the price and personnel, so every existing spawn site (player, red, commanders) creates two units unchanged. `add_product("mortar_120")` returns an unarmed `mortar_technical` pickup (converted Technical: live Technical health, one pickup, no weapon, capacity 6) carrying one six-person team (300 HP) as existing APC cargo; red riders get `E-` ids. Teams unload with the existing Unload, then Lay Guns (8 s) and fire like the other mortars: 3x live Abrams range, half live `uas_team_large` attack, 12 s cadence, 18 m blast, 60/180 m dispersion. A carrier becomes `immobile` when it unloads (`_assign_route` refuses), which stands in for "stationary after first deployment"; mortar teams cannot re-board (infantry only). The carrier model `mortar_technical.glb` goes through `TechnicalVisual` (prefix `MT`, weaponless). Workbook `Infantry!A38:AA40`; save v121 covers it (no bump past the 81 mm, same session). **Verified:** faction_artillery, production, world_armor_artillery (rendered `outputs/mortar-120-20261206/world-mortar-120.png`, inspected), balance_sheet, world_save, commander_action_offers, commander_fire_mission, ground_ranges, ground_damage, ui_icons, combat_rules pass; vehicle_pace and fuel_rebalance fail only on `c130` (other session). **Limits:** carrier health is the Technical's whole-unit value (200); a failed second spawn refunds half; the scripted AI never buys or unloads mortars; no balance playtest.

## Delayed impacts (2026-12-06)

Every HE shell (mortars and 105/155 mm, auto fire and fire missions, both factions) now flies. `_he_salvo` still samples the impact point when it fires, records the muzzle shot and `aim`, and appends a shell to the existing `rounds` list. That shell holds the impact, salvo (scaled by battery health at firing), blast, edge falloff, armor penetration, targets, shooter and credit side. Flight time is the distance to the impact divided by the shell speed, at least 1 s. The speeds are workbook Global Settings rows 82-83, `mortar_shell_speed` 200 m/s and `artillery_shell_speed` 400 m/s (placeholders): about 10 s for a full-range 60 mm shot, 16 s for a 120 mm, and 2-3 s for the 105/155. On arrival, `_land_shell` draws the burst and damages whoever is in the blast then, including friendlies and units that moved in after firing. Kills credit the shooter even if it has died since. `rounds` was already saved, so shells in flight persist; save v122, no migration. Smoke is unchanged (instant). **Verified:** faction_artillery (flight time, no damage before landing, a late arrival is hit), world_armor_artillery mortar landing, combat_visuals, explosive_xp, world_targeting, call_fire, commander_fire_mission, artillery_deployment, both bombardment scripts, balance_sheet and world_save pass. **Open, not from this change:** `test_commander_personalities` still asserts red artillery "holds fire when red is inside the blast", which conflicts with the agreed no-proximity-restriction rule; `test_world_armor_artillery` fails its BMP-2/Abrams checks because another session's new Vehicle Factory levels gate them; `test_vehicle_pace` fails on the C-130.

## Agreed rules

Mortars are a dismounted option trained at the Barracks. Use existing Barracks levels for now, rather than the planned technology-tree tiers.

| Barracks level | Mortar | Personnel and transport | Damage equivalent | Range relative to Abrams |
| --- | --- | --- | --- | --- |
| 1 | 60 mm | One 3-person team | Half a small attack drone per shell | 2x |
| 2 | 81 mm | One 6-person team | Half a medium attack drone per shell | 2.5x |
| 3 | 120 mm | Two 6-person mortar teams, carried in two technicals; 12 personnel total | Half a large attack drone per shell | 3x |

The 120 mm teams must unload and deploy before firing, with one mortar per six-person team. All mortar crews take 8 seconds to deploy and 5 seconds to pack up, and can move on foot after packing. The two 120 mm technicals are unarmed and remain stationary after first deployment, for this first version; each uses standard technical health.

Mortars and artillery use the same impact-dispersion model: a central square contains approximately 66% of the impact probability, with the remaining 34% assigned to a larger surrounding square region. Dispersion is fixed across the entire firing range; firing farther away does not widen it.

The impact location and the blast area are separate: choose where the round lands, then apply area damage around that actual impact. Larger mortar rounds have larger blast radii. Artillery uses tighter dispersion and larger blast radii than mortars.

## Agreed first-pass tuning

Square dimensions below are full side lengths; blast dimensions are radii. Suggested sampling is uniform inside each region, with the outer 34% confined to the square band outside the inner square so the centre retains exactly 66% of the probability.

| Weapon | Interval per mortar | Inner square width | Outer square width | Blast radius |
| --- | --- | --- | --- | --- |
| 60 mm | 6 s | 30 m | 90 m | 8 m |
| 81 mm | 8 s | 45 m | 135 m | 12 m |
| 120 mm | 12 s | 60 m | 180 m | 18 m |
| 105 mm artillery | Existing cadence | 20 m | 60 m | 25 m |
| 155 mm artillery | Existing cadence | 30 m | 90 m | 35 m |

The artillery blast values retain its current radii. For every mortar calibre, two shells together equal one corresponding drone's raw damage: each shell has half that damage at the impact centre, falling linearly to zero at the blast edge. This is a raw damage reference, before target protection. Mortars reuse existing artillery suppression, cover and armor interaction rules, and ammunition/resupply rules.

Friendly fire is enabled, with no friendly proximity firing restriction. Resolve damage against units at the actual impact point, including friendlies and units that entered the footprint after firing. Apply this agreed safety behavior to the shared mortar/artillery dispersion system.

| Mortar | Complete option cost | Training time | Crew health |
| --- | --- | --- | --- |
| 60 mm | 75 | 20 s | 150 (3 people) |
| 81 mm | 125 | 30 s | 300 (6 people) |
| 120 mm | 300, including both technicals | 50 s | 300 per team (12 people total) |

Crew health is 50 per person. The 120 mm personnel figure remains the agreed 12 total; transports are included in the complete purchase option.

Range references the live Abrams base main-gun range, before situational terrain modifiers. Read `ProductionData.PRODUCTS.abrams.sheet.range`, using the game's normal sheet-to-world conversion. Drone raw damage references are the live `sheet.attack` values of `drone_infantry`, `uas_team_medium` and `uas_team_large`, respectively, matching `_strike`/operator `strike_damage` in `campaign/forces_core.gd`. Current built-in values are 125/125/200, giving mortar raw damage 62.5/62.5/100 per shell; workbook overrides must carry through.

## Next action

Design decisions are settled. All three mortars and delayed impacts are implemented. These remain first-playtest tuning values. Existing 105/155 mm HE uses the agreed widths and permits danger-close fire. Smoke remains unchanged. HE shells fly before landing (see Delayed impacts). The current shared save version is 122, without migration. The 60 mm workbook controls are integrated; 105/155 mm dispersion widths still use code defaults with a per-battery override.

## Art assets (2026-12-06)

Built, exported and import-checked. The 60 mm mortar is wired into the world; the 81/120 mm mortars and carrier remain unintegrated.

- `assets/models/infantry/mortar_60mm.glb`, `mortar_81mm.glb`, `mortar_120mm.glb`: deployed mortars (baseplate, tube at fixed 60° elevation, bipod, sight, ready-round cases). Root `M60_Root`/`M81_Root`/`M120_Root` at the baseplate centre, one mesh `<P>_Mesh`, muzzle empty `<P>_Muzzle`. Fire toward Godot +Z (same import turn as the vehicles); traverse by rotating the root. Flat palette, 2,604 triangles for all three. Source `art_source/infantry/mortar_kit.blend`; rebuild with `mortar_kit_build.py` after `model_kit.py` in a fresh file, export with `mortar_kit_export.py`.
- `assets/models/vehicles/mortar_technical.glb`: unarmed 120 mm carrier pickup (crew benches, ready-round rack, charge cases, mortar door badge). 3,620 triangles, five meshes, baked 1024 px atlas. Pivots `MT_Hull`, `MT_WheelL0/L1/R0/R1`, one-second `wheel-roll`, no `gun`. Source `art_source/vehicles/mortar_technical.blend`; builder `mortar_technical_build.py`, bake as the base pickup (`MortarTechnical`, prefix `MT`, body `M_MT_Body`), export with `technical_export.py` and `variant='mortar_technical'`. Needs the weaponless adapter noted for the UAS pickups.
- Crews reuse the rifleman. Not built: a carried (packed) mortar prop and impact/muzzle effects, which stay with the world integration.

## Implementation acceptance

- Queue each option from the appropriate Barracks level through the normal world UI; validate personnel, price and production time on both factions.
- Verify the damage references and 2x / 2.5x / 3x Abrams range rules with built-in and live-workbook data.
- Unload and deploy both 120 mm teams, fire only when deployed and keep their technicals stationary afterward.
- Check impact samples stay inside their assigned square regions and converge to the 66% / 34% split. The same configured distribution must apply at short and maximum range.
- Apply explosions at the sampled impact point, with calibre-specific blast radii and the agreed damage, suppression, cover and friendly-fire rules.
- Provide world models, effects, input, range/target indicators, tooltips, commander support and balance-workbook data together. Render and inspect the deployed unit and an impact.
- Persist crews, transport/deployment links, immobilization and in-flight impacts; bump the development save version, without migration.
- Extend existing artillery, production, commander and world/save domain suites. Run focused checks through normal entry points; preserve unrelated local changes.

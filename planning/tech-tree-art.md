# Tech tree: Blender assets and animations (for review)

2026-12-06. Sources: [version-2-technology-tree.md](version-2-technology-tree.md), the other session's uncommitted `campaign/research.gd` and `forces_core.gd`. **#1-9 are built and wired into the game (see below).** **#10-15 (drone branch) are built and wired** ([drone-research-decisions.md](drone-research-decisions.md)). #16 Mobile Radar, #18 Active Drone Defense, #19 Chinook sling load, #21 scout launch box and #22 ammunition-cache crates are built (2026-12-12, below); Little Bird, helicopter EW and F-18 payload files (#17, #20, #23) are another session's work.

## Infantry branch (being implemented now)

| # | Node | Models | Animations (rifleman rig) | Today |
|---|---|---|---|---|
| 1 | Research Facility | Building, 26 x 9 x 20 m | Optional turning dish | Code-built placeholder (box, dish, blue panels) |
| 2 | Machine-Gun Attachment | Machine gun with bipod | Go prone / deploy (1-3 s), prone fire loop, get up | No model, no prone clips |
| 3 | Shock Troop Equipment | Heavy body armour variant of the rifleman | None | No model |
| 4 | Grenade Training | Hand grenade, belt pouches | `throw_rifle` exists | Clip is not baked into the crowd renderer |
| 5 | Specialist: Javelin | Done | `*_heavy` exist | Done |
| 6 | Specialist: Stinger | Stinger launcher | `*_heavy` exist | Shows the SA-7 model |
| 7 | Raider Training (rope from a hover) and Fast-Rope | Rope; rope anchor points on the Chinook | Rope slide, touchdown (`para_land` may do) | None; Chinook only has rotor nodes |
| 8 | Sniper Equipment | Sniper rifle, ghillie variant | Prone aim and fire (shared with #2) | None |
| 9 | Expanded Capacity | Stowed versions of launcher / MG / sniper rifle, so two items fit on one soldier | None | Back props would overlap |

No new art: Close-Quarters Battle, Airborne Drone Operations (passengers are hidden aboard; drones exist).

## Drone branch (draft design)

| # | Node | Models / animations |
|---|---|---|
| 10 | Mobile Ground Control Station | Walk-while-flying clip with the existing controller |
| 11 | Airborne Jammer | Jammer drone; mounts on medium and large ISR; release motion |
| 12 | Fiber-FPV | FPV with fiber spool (the trailing fiber is drawn in Godot) |
| 13 | Thermobaric Charges | Warhead variant on the attack drone |
| 14 | Marsupial | Two FPV mounts on large ISR; drop motion |
| 15 | GPS-Hardened, Radio Relay (optional) | Small antenna / pod add-ons so the upgrade is visible |

No new art: Yo-Yo Ops, Eyes Everywhere, Improved Thermals.

## Vehicles and helicopters (draft design)

| # | Node | Models / animations |
|---|---|---|
| 16 | Mobile Radar | New vehicle with turning radar |
| 17 | Little Bird | New helicopter with side benches and rotor loop |
| 18 | Active Drone Defense | Small roof turret that turns and fires |
| 19 | Chinook Vehicle Transport | Sling lines, or an opening rear ramp |
| 20 | Helicopter EW | EW pod |
| 21 | Bradley/Abrams Scout Drone (optional) | Launch box; the drone itself exists |
| 22 | Vehicle Ammunition Cache (optional) | Stowage crates |

No new art: Woodland Mobility, Nap-of-the-Earth.

## Artillery and aircraft (draft design)

| # | Node | Models / animations |
|---|---|---|
| 23 | Jet Payload | Bombs on F-18 pylons (the F-18 is one mesh today) |

Already built: C-130, Airstrip, parachute, `para_descent`, `para_land`. No new art: GPS munition, range extension, Jet Survivability (flares would be a Godot effect).

## Decisions (user, 2026-12-06)

- One soldier carries the machine gun; one carries the sniper rifle.
- **Sniper teams are 3-man teams that can be attached to an infantry squad.** This replaces "sniper equipment bought for normal infantry" in the design and in `campaign/research.gd`. The rules owner (the tech-tree session) needs this.
- Build #1-9.

## Built assets (#1-9)

Review renders: `outputs/tech-tree-art/`. Files are in `assets/models/infantry/` unless noted.

| # | Files / clips |
|---|---|
| 1 | `buildings/research_facility.glb` (turning dish, looping `Animation`) |
| 2 | `machine_gun.glb`; clips `prone_deploy` (1 s; scale speed for 1-3 s), `prone_aim`, `prone_fire`, `prone_up` |
| 3 | `rifleman_armour.glb` |
| 4 | `grenade.glb`, `grenade_pouches.glb`; existing `throw_rifle` |
| 6 | `stinger_launcher.glb` |
| 7 | `fast_rope.glb` (identity child of the Chinook root, scale rope height); clip `rope_slide`, then `para_land` |
| 8 | `ghillie_sniper.glb` (all 3 team members), `sniper_rifle.glb`, `spotting_scope.glb` (spotter), third member uses `rifle.glb` |
| 9 | `machine_gun_stowed.glb`, `sniper_rifle_stowed.glb`, `javelin_stowed.glb`, `stinger_stowed.glb` |

Rebuild: `rifleman_setup.py` (figures and clips), `tech_gear_build.py`, `buildings/research_facility_build.py`, `tech_preview.py` (renders), all headless.

## Wiring (done 2026-12-06, render only)

`world/world.gd` `_dress` / `_rope_step`, `prototype3d/rifle_visual.gd`, `world/infantry_crowd.gd`.

- Squad items show on set soldiers: launcher on the first (a second launcher on the sixth), machine gun on the second; armour and pouches on everyone. Only the `sniper_team` unit wears ghillie suits.
- The gunner and sniper team lie down whenever their unit is stationary and outside trenches and bunkers.
- An unload from a hovering helicopter plays a fast-rope; the rules still place the squad on the ground instantly. A hidden or off-screen unload shows nothing.
- Not used: `grenade.glb` (too small to see); stowed weapons appear only under a parachute or on the rope.
- `ghillie_sniper` is 5,400 triangles (rifleman 2,000): fine for small teams, check if many.

## Built assets (#10-15, drone branch)

Review renders: `outputs/tech-tree-art/7-` to `13-`. Files are in `assets/models/drones/`. Each add-on is an identity child of its host drone GLB's root. Rebuild with `art_source/drones/tech_addons_build.py`; render with `art_source/drones/tech_preview.py`.

| # | Files / clips |
|---|---|
| 10 | Clip `walk_control` on the infantry figures (hold `drone_controller`) |
| 11 | `jammer_drone.glb` (rotors loop); `jammer_mount_medium.glb`, `jammer_mount_large.glb` (one-shot `Animation` releases it) |
| 12 | `fiber_spool.glb` on `small_attack`; the trailing fiber is still to be drawn in Godot |
| 13 | `thermobaric_charge.glb` on `small_attack` (medium and large attack drones have none) |
| 14 | `marsupial_mount.glb` on `large_isr` (one-shot `Animation` drops two FPVs in turn) |
| 15 | `gps_hardened_{small,medium,large}.glb`, `radio_relay_{small,medium,large}.glb` on the ISR drones |

Wired in `world/world.gd` `_drone_addons`, `prototype3d/drone_visual.gd` (mount release, fiber line) and the crowd renderer (`walk_control`). Add-ons are many small meshes (up to 19): merge them if many drones carry them. The large jammer mount moved outboard of the marsupial mounts.

## Built asset #16 (Mobile Radar, 2026-12-12)

`assets/models/vehicles/mobile_radar.glb` / `_lod1.glb`: the Military_pack truck chassis shared with the cargo/delivery trucks (tent removed), plus a paneled shelter, generator, stowed jacks, mast and a planar-array radar head on `MR_Turret`. Added parts use the truck's own atlas. 3,947 / 1,236 triangles. `world/vehicle_models.gd` spins the head at 1.6 rad/s (`spin_speed`, which stops when destroyed), including in hull+turret batches. Rebuild: `art_source/vehicles/mobile_radar_build.py` (headless). Review renders: `outputs/tech-tree-art/16-mobile-radar-*.png`.

## Built asset #18 (Active Drone Defense turret, 2026-12-12)

`assets/models/vehicles/drone_defense_turret.glb`: a compact remote weapon station (machine gun, EO sensor, ammo box, small search-radar panel) with pivots `DD_Yaw`, `DD_Pitch` and `DD_Muzzle`. 268 triangles in 3 meshes, plain kit colours, shown at 1.25x scale. `world/drone_defense_turret.gd` mounts it on every eligible vehicle once its faction has the research. Tanks and IFVs (Abrams, Bradley, BMP, APC) carry it on their main turret roof, measured from the mesh. Everything else carries it ahead of and beside the roof team mark, lowered onto the hull surface. It slews toward the drone of the vehicle's latest `drone_defense` shot and flashes on each attempt; `_still` keeps the vehicle posing while its cooldown runs. Not fitted: towed artillery (no roof; the rules still let it shoot) and helicopters (they have the EW pod). Far vehicles drop it with the rest of the detailed model. Rebuild: `art_source/vehicles/drone_defense_turret_build.py`. Review renders of every eligible vehicle: `tools/drone_defense_turret_review.gd` writes `outputs/tech-tree-art/18-drone-defense-*.png`.

## Built asset #22 (Vehicle Ammunition Cache crates, 2026-12-12)

`world/ammo_cache_crates.gd`: two strapped olive ammo crates built from Godot boxes (no asset file), on the hull's rear quarter, opposite the drone-defense turret. They sit on the highest hull triangle below them; the gun turret or radar head is left out, so they ride the deck rather than the turret roof. `world/world.gd` `_ammo_cache_crates` shows them while the unit has `spare_reloads > 0` and hides them once the spare is used. Technicals without an AnimationPlayer (e.g. the plain Technical) previously skipped every world decoration; they now receive the crates and the #18 turret too (motion update still needs the player). Checks: `test_vehicle_models` (Bradley rear deck), `test_anti_air` (world: shown with a spare, hidden without). Review renders: `tools/drone_defense_turret_review.gd` now mounts the crates on every model, writing `outputs/tech-tree-art/18-drone-defense-*.png`.

## Built asset #21 (Bradley/Abrams Scout Drone launch box, 2026-12-12)

`world/scout_launch_box.gd`: an armoured box built from Godot boxes (no asset file) on the rear-left of the gun turret roof (the drone-defense turret takes the right), so it traverses with the turret. It sits on the highest turret triangle below it, with the barrel left out. The lid is hinged at the rear and swings open 1.9 rad at 3 rad/s while the vehicle's ISR drone is airborne (`unit.drones.isr`); the stowed quadcopter inside hides while the drone is out. `world/world.gd` `_scout_launch_box` fits it to Bradley/Abrams once `vehicle_scout` is researched; `_still` now includes the drone count in its signature so the lid animates on launch and recovery. Checks: `test_drone_stock_cards` (world: opens on launch, closes after recovery, for both vehicles). Review renders: `tools/drone_defense_turret_review.gd` (Bradley open, Abrams shut, `18-drone-defense-1.png`); close-up `outputs/tech-tree-art/21-scout-launch-box-0.png`.

## Built asset #19 (Chinook Vehicle Transport sling load, 2026-12-12)

User chose the sling load over a rear ramp. `world/aircraft_visual.gd` `set_sling`: while a Chinook carries a vehicle formation (`Forces.is_vehicle_payload` cargo), one model of that vehicle (shortcut: it stands for the whole formation) hangs 5 m below a belly hook on four dark lines that attach to the roof or bed (`AmmoCacheCrates.deck_y`). Landed, the vehicle stands on the ground behind the ramp and the lines are hidden; after unloading it disappears. The rules still treat the vehicle as internal cargo. `world/world.gd` `_sling_variant` feeds it, and `_still` includes the cargo count. No asset file. Checks: `test_chinook` (airborne slung below with four visible lines, landed behind with lines stowed, gone after unload). Renders: `outputs/tech-tree-art/19-chinook-sling.png`, and in-game `outputs/vehicle-airlift/payload.png` (landed) when run with `-- render`.

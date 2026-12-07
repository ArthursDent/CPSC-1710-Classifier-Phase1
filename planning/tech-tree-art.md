# Tech tree: Blender assets and animations (for review)

2026-12-06. Sources: [version-2-technology-tree.md](version-2-technology-tree.md), the other session's uncommitted `campaign/research.gd` and `forces_core.gd`. **#1-9 are built and wired into the game (see below).** **#10-15 (drone branch) are built and wired** ([drone-research-decisions.md](drone-research-decisions.md)). #16, #18, #19, #21 and #22 are not built; Little Bird, helicopter EW and F-18 payload files (#17, #20, #23) are another session's work.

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

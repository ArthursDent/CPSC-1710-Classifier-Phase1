# Single-player map: Ridge Pass

## Central approaches, revision 5

The main road is the shortest route to the central objective and stays visible from the capture area. A mirrored 19 m fold runs along the north shoulder. It screens the route beside the scalloped woodland edge and tapers before the objective. The southern bypass has a graded exit to the capture area. The terrain grid gave both sides the same results in the route comparison.

In a controlled movement trial, one unit followed fixed waypoints to within 60 m of the objective. The defender was a stationary Technical with a 300 m weapon range and 375 m sight. The moving unit held fire to isolate route timing. These times are for the final approach from the same starting point, 465 m west or east of the objective.

| Route | Infantry clear travel | Infantry first contact | Technical clear travel | Technical first contact | Technical HP lost on arrival |
|---|---:|---:|---:|---:|---:|
| Central | 31.2 s | 7.0 s | 13.9 s | 3.1 s | 43% |
| Northern fold | 66.8 s | 45.4 s | 31.4 s | 21.8 s | 55% |
| Southern bypass | 90.6 s | 66.2 s | 64.5 s | 53.6 s | 43% |

All unopposed units arrived, as did all six Technicals facing the defender. The defender destroyed each lone infantry unit before it reached the objective. The alternatives delay detection and change where the unit emerges. This fixture leaves the final approach exposed and measures movement under fire without support. Test coordinated group movement separately.

### Group playtest

Ran 80 headless simulations with live workbook values, eight seeds and both mirrored approaches. Three infantry squads followed manual waypoints, then used Attack Move on the final leg. Two infantry squads and one Technical held the objective. Supported runs added one infantry squad and one Technical on the central lane. They got an eight-second head start once the assault reached the selected waypoint. The standard launch used the last waypoint before the objective. The early launch used the covered waypoint before the fold's exit. Stopped once two assault squads were within 60 m of the objective or the trial reached 125 seconds.

| Approach | First assault contact | Arrival | Assault HP remaining | HP within 60 m on arrival |
|---|---:|---:|---:|---:|
| Direct, unsupported | 14.2 s | 71.0 s | 75.2% | 442 |
| North, unsupported | 48.6 s | 105.2 s | 87.9% | 523 |
| Direct, supported | 14.2 s | 65.9 s | 92.8% | 541 |
| North, supported | 49.0 s | 98.1 s | 99.1% | 598 |
| North, support launched behind the fold | 57.1 s | 97.7 s | 98.5% | 594 |

All 80 groups arrived without rejected orders. In paired comparisons, the north approach took longer in all 32 standard cases. It preserved more assault HP in 14 of 16 unsupported pairs and 16 of 16 supported pairs. Starting support behind the fold delayed detection of the assault group by another 8.1 s. The difference in arrival time and HP was small. HP remaining counts all three assault squads. HP within 60 m counts only squads at the objective when the trial stops. The scenario measures arrival under fixed opposition, without capture scoring or commander route selection. Supported versus unsupported includes the advantage of two extra units.

[Trial data and replay scripts](../outputs/ridge-pass-groups/)

## User brief — 2026-12-12

A new map with a layout similar to Fronts: an economic hub in the rear, an
outpost ahead of it, and a contested neutral objective in the middle. Rolling
hills across the battlefield. A mountain north of the neutral objective with
ridges extending from it.

## Layout

Implemented with one rear hub and one forward outpost for each faction, with the player
in the west and the AI in the east. This replaces Fronts' two forward outposts
per faction for this map only. Keep the existing Fronts scenario available.

```text
                                  NORTH
                                 Mountain
                              /     |     \
                         west ridge | east ridge
                              \     |     /
Blue economic hub — Blue outpost — Neutral objective — Red outpost — Red economic hub
                           rolling southern hills
                         broader vehicle approach
```

- Rear hub clearings have room for the existing economy, recruiting and hauling.
- Forward outposts sit between their hubs and the central objective.
- Rolling terrain offers local folds and changes of elevation; building pads
  and approach roads remain usable.
- The northern mountain is a prominent landmark, with connected ridges rather
  than isolated piles of rocks. Ridges descend toward the central approaches.
- Keep the neutral objective's footprint occupiable and vehicle-accessible.
  Northern ridge approaches and the southern route should both be usable.
- User addition: a hill north of **each** outpost to incentivize hill control.
  Provide an accessible route from its outpost and a crest overlooking the
  forward approaches. Use existing sight/elevation advantages rather than a
  new hill-capture currency or bonus. Keep these hills distinct from the central
  northern mountain and clear of trench channels and construction pads.

Orientation, dimensions, exact ridge geometry and approach widths are implementation
choices. Each outpost hill rises about 30 m, with its crest about 1,170 m north of
the outpost. The central northern mountain rises about 230 m.

2026-12-13 hill reshape (`ridge_pass_v3`): every hill is now 20–30 m (authored
heights ×0.72, clamped; outpost hills 42 → 30 m). Non-outpost footprints shrink
20%. Tops are flat with a slight crown, and 90 m flanks measure 16–25°, giving
reverse-slope dead ground. Outlines are lobed and mirrored about x = 1415. Base
ground mean is raised 3 → 6 m so lanes and pads sit level with the surrounding
ground. The ground shader keeps flanks below ~21° as earth, with bare rock full
by ~37°. The Fronts glance render shows no unwanted rock on its ridges. Renders:
`outputs/hill-readability-20261213/{reshape,fronts}/`. 12 focused terrain, map
and selection suites pass.

## Confirmed gameplay and implementation choices

User confirmed 2026-12-12: the neutral objective provides an economic advantage;
victory requires destroying the enemy base. Expand outpost trenches to 3x their
current amount, extending wider and adding north and south trench connections.

Implementation: each new outpost gets a 100 m front and 25 m return on each end,
150 m total versus Fronts' 50 m (30 unique 5 m trench pieces, connected U shape).
The enemy Construction Center is the base-destruction victory target; losing
the player's Construction Center is defeat. Capture and contesting reuse existing
30 s infantry rules. Initial economic rewards reuse existing capture-area rules
(Gold and Population per eligible operational HUB building per minute), credited
to the controlling faction's rear hub and pending
human balance playtest. These numeric choices were stated in chat as assumptions.

## Implementation and acceptance

Available through **New map → Ridge Pass**, or launch with `--ridge-pass`.
This separate scenario has independent terrain data and identity. Existing Fronts
and immutable experiment sources remain intact. Rendering, movement, sight and
minimap use the shared authoritative terrain kernel. Player control, enemy commander,
neutral capture/contesting and scenario-aware save/load are integrated. Development
save version is **152**; old saves are not migrated.

Acceptance checks:

- Normal launch creates two rear hubs, two forward outposts and one central
  neutral objective; the player controls Blue and the enemy commander controls Red.
- Inspected overview and closer render show rolling hills, the mountain north
  of the objective, and ridges visibly connected to it.
- Ground routes connect each hub to its outpost and to the central objective;
  vehicles avoid impassable slopes and rocks while infantry can use legal ridge approaches.
- Capture, contesting and the agreed objective effect work for both factions.
- Save/load restores this map, its terrain and ownership through the normal entry point.
- Focused existing map/world/commander suites pass, with regression coverage
  retaining the original Fronts behavior.

Verification on 2026-12-12: `test_two_site_rules`, `test_movement`,
`test_two_site_fronts`, `test_world_save`, `test_fronts_outpost_targets`,
`test_mining`, `test_oil_pipeline` and `test_world_ui_layout` pass (8/8). The normal-entry render review ran
12 simulated seconds with three enemy commander decisions and accepted scout,
recruiting and economy orders; its overview, mountain, both hills, trenches and
map-selector images were inspected in `outputs/ridge-pass-20261212/`.
The HUD check exposed stock labels retaining their initial font bounds; these
now refit after entering the tree. Full regression, soak and a fresh Windows
export were not run for this map. Human terrain and economy balance playtest is next.

Terrain can be regenerated with `node tools/generate_ridge_pass.js`. Export filters
include the independent terrain files, and export source hashes include JSON/bin.

2026-12-12 terrain/playability follow-up: both outpost hills moved three times
farther north (390 → 1,170 m from their outposts), with eight additional hills
(17 total) and eight additional woodland polygons (14 total, plus inherited rear
woods). Flat build pads and main approach lanes remain usable. The authored Blue
Export Hub clearing/link now matches the playable building at the far west edge;
the Red equivalent stays mirrored at the east edge. The building already spawned
at that edge; the obsolete forward clearing/link was the part that needed moving.
Terrain grid, map definition and generator agree. Inspected normal-entry renders:
`outputs/ridge-pass-polish-20261212/` (overview, both hills, west Export Hub,
vehicle explosion and lingering smoke).

The same follow-up makes explicit attack targets drive movement into weapon range,
stop on firing, and resume pursuit when an observed target moves away. New Move
and Recover Guns orders override pursuit; active target/route survives save/load.
Destroyed ground vehicles emit an observed-only explosion, flash, scorch and
lasting smoke through the shared batched effects renderer. Cosmetic events expire
and do not replay during repeated view syncs. Infantry and aircraft retain their
existing weapon rules; artillery approaches and lays its guns for the explicit attack.

Focused verification: 14 unique suites pass across the map/combat batches:
`test_two_site_rules`, `test_two_site_fronts`, `test_world_save`,
`test_world_armor_artillery`, `test_anti_air`, `test_movement`,
`test_battlefield_feedback`, `test_combat_rules`, `test_combat_accuracy`,
`test_world_orders`, `test_artillery_deployment`, `test_direct_combat_visuals`,
`test_world_targeting`, `test_projectile_visuals`. Final six-suite combat rerun:
6/6 in 39 s. The approach test uses the world attack control and checks pursuit,
stopping, renewed chase, save/load and manual override; destruction is exercised
through normal damage and verifies visibility, deduplication and expiry. Full
regression, soak and a new export were not run for this follow-up.

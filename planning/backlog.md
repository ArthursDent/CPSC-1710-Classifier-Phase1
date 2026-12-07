# Milestone backlog

Preserved from the 2026-11-25 handoff. Historical status notes and completed items remain for reference; they do not select current work. Later approved decisions supersede older requests (including ranges, buildings and formations). Start with [the active handoff](M1.md); consult the [dated history](archive/M1-history-20261125.md) before reviving an old item. Do not treat an old pending check as a new priority.

## Backlog

### Mortars and artillery dispersion (design, 2026-12-06)

- [Agreed mortar roster and shared dispersion rules](mortars-artillery.md): Barracks levels 1-3, drone-equivalent damage and Abrams-relative ranges; two dismounted 120 mm teams in two technicals that stay stationary after deployment. Mortars and artillery use fixed-range 66% inner-square / 34% outer-region impact probability; artillery is tighter with a larger blast. Numerical tuning and remaining production/deployment/ammunition choices are explicitly provisional. No implementation yet.

### Model economy and combat performance (discussion, 2026-11-29)

- User wants models to build their economy and fight better within existing game rules. Proposed first experiment: one identical shared planning instruction covering investment payoff before the time limit, production use, reinforcement travel/concentration and sustainable defense. Retain a short plan with a reassessment trigger in existing notes; no extra per-tick calls. Keep victory primary; measure economy growth, completed production, arrival at the front and captures as diagnostics, rather than rewarding raw building count or spending. Label this a coached treatment separate from the factual baseline, apply equally to every model, and compare on matched fixtures with fresh memory. An optional later factual dashboard can expose verified income/queue/arrival information without prescribing purchases. Neither proposal is implemented or paid-authorized. Stable public outpost targeting is already fixed; interface v6 records that change.
- **Decisions (user, 2026-11-29), implemented:** factual economy facts in the interface (v7). Gameplay option A: commanders may build Gold/Iron/Rare Earth Mines more than once, one per free deposit anywhere on the map (neutral centre included), chosen by `site`. A Gold Mine built on a free gold deposit claims it, for commanders and the player alike; infantry capture still works. Scripted strategies keep one of each kind. **Option C (user, 2026-11-30), implemented:** 1st/2nd purchased Miner 60/80g, later 100g; Gold Mine 0.5 g/s; tested with a scripted batch, then a coached GPT-OSS and Mistral Nemo game side by side. **Deferred:** richer neutral deposits (option B), enemy recapture of claimed deposits.

### Three projects (user brief, 2026-11-27)

- Multi-player on a modified two-site map, micro-intensive logistics, and fire and maneuver: [brief and starting point](three-projects.md). Order agreed 2026-11-27: fire and maneuver first.

### Fronts playtest (user, 2026-11-28)

- Seven items (wider roads, road auto-routing, old deposits, contact alert, export road, Ctrl+right-click waypoints, infantry in Cargo Trucks): [playtest-2026-11-28.md](playtest-2026-11-28.md).

### Optional commander decision predictor (user direction, 2026-11-27)

- After the identification comparison works, predict order types from the current
  situation, legal choices, and prior decision history using the same recordings.
  Prepare separate inputs/targets so current chosen orders cannot leak into inputs;
  support multi-order and empty responses. Full executable-order prediction is
  deferred. Scope, evaluation and acceptance are in
  [the research plan](school-project.md#optional-decision-predictor-agreed-november-27-2026).
  This does not select new gameplay work or authorize collection/training.

### Tactical formations (user direction, 2026-11-21)

- **Done:** selected-group HUD icons, with individual selection/removal, health and large-group scrolling; see current handoff.
- **Done (audited 2026-11-27):** basic formation set with unlocks (`campaign/formations.gd`).

### Player playtest feedback (2026-11-22, queue; one slice at a time)

- **Done:** Backspace stops selected units immediately (`Forces.submit_stop`, `tests/test_stop_key.gd`).
- **Done:** road placement in 5 m pieces (save 49), with walls, trenches and minefields.
- **Done:** tooltip/hint for linear structures (lines, R rotation).
- **Done:** mining crowding rule (`Mining.crowd_factor`).
- **Done:** oil wells cluster 3 per area, 50 m apart.
- **Done:** mountain roads cut into the slope (`world/road_cut.gd`).
- **Done:** iron, rare earth and oil visuals (`test_resource_visuals`).
- **Done (standing monthly orders):** game clock, 1 minute = 1 month (`test_game_clock`).
- **Checked, no change:** Commander = infantry speed and Miner = Bulldozer speed already match in data; ask the player for a repro if it still feels different.
- **Done:** Commander: right-click a unit to board it; a leave button on any carrying unit (`tests/test_commander_board.gd`).
- **Done:** range-display key is Shift.
- **Done:** Drone Infantry fly small UAVs only; no Medium/Large cards.
- **Done:** choosing a formation forms the selected group up in place (`world.form_up`, `_place_group`), around its centre facing the lead.
- **Done (one group-HUD toggle, not per shape):** Full speed / Formation speed (`world.formation_speed`, `Forces.set_group_speed`, `speed_cap`; applies to player moves; scripted moves keep any earlier cap).
- **Done (audited 2026-11-27):** formation slots respect unit type (role layouts; heavy units in front).
- **Done:** staged artillery laying/recovering animation (`vehicle_visual.gd::set_gun_deployment`).
- **Done:** with all units selected, group commands (launch UAV, recall, order cards, deliver) apply to every unit (`tests/test_group_commands.gd`).
- **Done:** right-click on the minimap sends the selected units there (`world.order_to_point`).
- **Done:** long-range ISR endurance doubled (300 s).
- **Done:** flank groups split as close to half as possible (`Formations.flank_halves`), then run the script.
- **Done:** both Bombardment scripts launch an ISR UAV from each drone squad of their size and keep it ahead of the group.

### Player live-playtest feedback (2026-11-21, implementation queue)

User priorities in reported order; implement one playable change at a time. Miner right-click deposit assignment and gold deposit visuals are complete (see current handoff). Current slice: smaller building/bunker placement steps implemented; focused regression follow-up pending in the current handoff. Keep the active player playtest process untouched.

- **Done:** Miners right-click a deposit to choose the resource site to work; persistent assignment and focused verification in the current handoff.
- **Done:** Improve the visual appearance of gold deposits; shared rock outcrops with exposed gold seams and verified ownership labels.
- **Done:** finer bunker placement (5m), with existing continuous building placement preserved; later full regressions passed.
- **Done:** wall/trench rotation (R key) and trench lengths (Ctrl-click start, click end); save v37.
- **Done:** abandoned wall sections finish for any standing builder; Bulldozer wall lines verified through normal input.
- **Done:** factory requirement messages name the missing buildings.
- **Done (assumed scope, see handoff):** Medium/Large ISR launch cards no longer show stock.
- **Done:** Embassy standing import/export orders (repeat quantity; save v38).
- **Done:** raising Medium/Large UAV output automatically lowers smaller sizes.
- **Done (audited; Chinook test added):** infantry right-click entry into bunkers, APCs and Chinooks.
- **Done:** buildings have no armor (both factions, own target class, save v39); full regression 109/109.
- **Done:** right-drag movement sets orientation and formation (`test_right_drag_formation`).
- EW vehicle: on/off control; active field knocks out drones. An active EW vehicle is detectable by other EW units through fog at twice the normal visible distance. Field radius, knockout behavior and emission-detection presentation need a focused design/acceptance before implementation. (The infantry Jammer is a separate, done item: trained at the Barracks, switched per squad, save 82.)
- **Done:** Air Factory larger airfield with four aircraft slots (save 80).

Reviewed against player feedback on **2026-11-18** after the anti-air additions. Working solo on one playable change at a time. Level 3 UAS timer lock, held-Control range display, straight-line walls, compact work models/placement, buildable trenches and simultaneous adjustable ISR/Attack manufacturing are implemented and verified through normal world input. Three measured performance passes are accepted: batched underlays, visibility range filtering and strategic hidden-detail culling. Next selected player request: UAV imports in groups of 10. Save version **31**, no migration. User reports battery operation; performance comparisons alternate variants within one process. Remaining feedback is recorded below; no paid model run is authorized.

- **Performance (in progress):** player reports lag as buildings and units accumulate. Terrain-disc batching reduced the developed moving-world CPU tick by 31.5% in alternating A/B profiling. Visibility range filtering then reduced the same developed moving-world CPU tick by a further 17.6% in its own paired run, with 24,000 predicate comparisons unchanged. Strategic hidden-detail culling then reduced CPU ticks by 38.6% in its own controlled run while preserving immediate zoom-back and fog. Initial measured passes are accepted; live/close-zoom performance remains a follow-up if needed. Do not add percentages from separate battery-sensitive runs.

- **Trade relationships:** offered prices should influence the relationship sought with a supplier. Current export prices are player-selectable placeholders with no relationship consequences; the relationship rules need a design discussion.
- **Trade controls and commanders:** done 2026-11-19: waiting export pickups can be canceled (Embassy button, commander `cancel_export`) and commanders can negotiate/export. Production may still consume reserved export stock before pickup, so a truck can wait for replenishment.
- **Trade disruption:** any explicit blockade rules beyond existing physical truck interception remain deferred. Vulnerable import/export trucks and loaded-cargo loss already work.
- **Done:** both sides' buildings share their own class with no armor (`test_commander_parity`).
- **Commander feedback:** audit the brief and compact action feedback against saved decisions from the completed real match, then propose a small correction for passive ground forces and rejected UAV strikes. Ground advance toward the known enemy base needs neither current contact nor Gold. Do not force scripted assaults; no new paid run is authorized by this backlog.
- **Done (user, 2026-11-27: fine as is):** side-swapped matches and replays.
- **Done for now (user, 2026-11-27):** anti-air counters to Medium and Large UAVs. Enemy squad-UAV launches in an ordinary game were not confirmed; the current commander can order them.
- **Resources:** enemy recapture of expansion deposits. Finite deposits are done.
- **Superseded:** late-game war/economy allocation, replaced by the [population design](population.md).

### Performance budget (proposal, 2026-11-23; measured on gl_compatibility, 50-unit battle at 420 m altitude)
Baseline: 37 fps, 1743 draw calls, CPU render 5 ms, GPU 7.5 ms, process 22 ms. With view sync off: 99 fps, so **the frame is limited by per-unit/view script work on the CPU, not by foliage or the GPU**. Headless scaling (82 units, 31 buildings): 15-17 ms per tick (world_sync 8, forces_step 7-9, combat 6, pose 3, observations 2.4). Foliage already uses MultiMesh with visibility ranges, so wind/foliage removal is low value.
- **Targets:** 60 fps at 150 units + 60 buildings; draw calls <= 1500 below the model cutoff; per-tick CPU <= 12 ms at 82 units; GPU <= 8 ms.
- **Per-unit art:** infantry <= 1.5k tris, vehicles <= 4k, aircraft <= 3k, buildings <= 8k; <= 2 materials each; shared atlas where possible; second LOD at about half the triangles; textures <= 512 px for units.
- **Candidates, in order:** (1) stagger and cache the forces_step/combat/observations work (spatial grid for target queries); (2) cut world_sync/pose cost (skip off-screen or unchanged units, pool effects; projectiles 1.4 ms and oil_view 1.2 ms per frame); (3) merge unit and building sub-meshes to cut draw calls (1743 down to 1299 above the cutoff, so models are about 450 calls); (4) shadow casting off for small props, shorter directional shadow distance (now 450 m, blur 1.6); (5) LODs for units and buildings; (6) a quality preset with `scaling_3d`.
- **Check:** rerun `outputs/fps-battle.gd` and `outputs/profile_scaling.gd` after each change; keep one change per slice.


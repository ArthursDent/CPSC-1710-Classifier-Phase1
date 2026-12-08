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

### Combined Arms FPS strategy (2026-12-07)

Initial rendered normal-world benchmark: `combined_arms`, Red armor / Blue balanced, workbook loaded (60 overrides), spectator 1x, 1184 x 752, Compatibility / GTX 1650, VSync disabled. Two sequential runs, 10-12 s samples after warmup; other Godot instances were active, so these are current-workstation-load measurements, not isolated hardware scores. Evidence and reproduction drivers: `outputs/combined-arms-fps-20261207/` (`benchmark.gd`, `coarse.gd`, JSON results, logs, environment, end-of-run source hashes, inspected screenshots). Coarse profiling uses copied world/start scripts with only profiler preload substitutions and inherited timing wrappers. First optimization results follow below.

- **Baseline:** opening strategic 6.7 FPS (p95 frame 202 ms); close army 5.7 FPS (p95 226 ms). After advancing 180 simulated seconds, strategic 3.4 FPS (p95 427 ms). The first run's 420 m close camera faced the empty neutral center and is not an army-detail benchmark; the second run corrects that with a camera on the Blue force.
- **Simulation dominates:** opening physics 15.8-16.9 ms/tick, developed 33.3-38.2 ms/tick. Eight catch-up ticks/frame amplify the cost; developed simulation manages only 24-27 physics ticks/wall-second versus the configured 60. Close-army simulation frozen, with normal view updates continuing: 57.3 FPS; freezing world updates too: 60.6 FPS. These frozen diagnostics stop movement/combat and are not attainable gameplay scores.
- **CPU breakdown:** opening forces step about 9.2-10.2 ms/tick, including theatre combat 5.5-6.2 ms and observations 1.2-1.7 ms; the two site passes total about 2.7-2.8 ms/tick. Timers are inclusive: do not add nested figures. About 3.9 ms/tick remains outside forces/site passes, including commander and capture work; measure that remainder before attributing it. Close moving-army sync is 23.7 ms/update, with pose 16.4 ms; strategic sync is 9.5 ms/update. Static frozen views are cheaper and do not predict moving-army cost.
- **Slice 1 — simulation:** split combat into target selection, direct fire, AA/drone defense, suppression and visibility; separately time commander advance, pathfinding and capture. Optimize the largest confirmed repeated query/cache invalidation first. Existing ground target and observation grids already exist; inspect full-roster AA/drone scans and repeated sight/terrain checks rather than adding a second generic grid. Keep 60 Hz rules, targeting/tie order, fog, damage and movement behavior. Initial budget: physics <= 8 ms/tick on the same fixture with no sustained catch-up backlog; then tighten toward 5 ms for 60 FPS headroom.
- **Slice 2 — view:** profile moving infantry animation/terrain draping and vehicle pose separately; skip unchanged/off-screen work and verify current vehicle batching actually engages. Target <= 4 ms per view update at the existing 30 Hz update cadence. Check close/strategic transitions, moving formations, casualty changes, loaded transports, fog and projectile placement with screenshots and existing domain tests.
- **Slice 3 — rendering:** only after CPU work improves, reduce strategic draw calls (about 1,760-1,860 here) and inspect terrain/scenery/material cost. Frozen strategic render is about 17 ms GPU, so stable 60 FPS still needs GPU headroom; use <= 12 ms GPU as a provisional budget. Do not remove terrain detail or change renderer without a paired visual/performance check.
- **Acceptance:** rerun opening and 180 s developed strategic cases plus an army-centered close case, with matched camera, resolution, seed, balance, unit counts and power state; stop other test workloads only when owned/authorized. Compare alternating baseline/change on a frozen state for any claimed gain. First integrated target: >= 30 FPS with no simulation slowdown; final target: >= 60 FPS, p95 <= 25 ms. Each slice gets focused rule/world tests; run full regression and an independent integrated playtest at the performance milestone. Do not lower simulation fidelity or cap catch-up as an unmeasured substitute for fixing CPU cost.
- **Slice 1 completed — AA target filtering:** finer opening profile found AA at 1.7 ms/tick, compared with 0.14 ms for nearest ground-target queries, 2.3 ms commander advance and 2.1 ms site passes (same instrumented run, inclusive timers). Filter eligible air targets once per side/pass, retaining live HP/visibility and roster order. Alternating same-save old/new samples: opening tick 15.33 -> 14.09 ms (-8.1%), developed 180 s tick 28.68 -> 26.77 ms (-6.7%); AA 1.71 -> 0.62 ms and 2.39 -> 0.75 ms. All 16 samples agree on full saved state, combat RNG and transient shots. Focused anti-air/drone/aircraft-weapons/world-combat/replay suites 5/5 pass, including multi-interceptor deaths/ties/cooldowns for both factions. Sources, frozen old AA implementation and drivers are under `outputs/combined-arms-improve-20261207/`; use `paired-fixed.log`/`paired.json`, not the rejected initial save-restoration runs. The fixture explicitly reapplies scripted spectator mode after save restore; the existing restore path otherwise enables hauling. No save version/balance/cadence changes. Remaining tick cost is still above budget; next slice profiles developed combat/visibility and commander work.
- **Slice 1 rendered result:** opening strategic camera, 1184 x 752 Compatibility / GTX 1650, same restored start, old/new/new/old 8 s samples: mean FPS **10.1 -> 15.9**, P95 frames **139-160 -> 102-105 ms**. Simulation time/wall time **0.96-0.99 -> 1.00**. Evidence `rendered.log`/`rendered.json`, inspected `before.png`/`after.png`. These are paired current-load figures; do not compare them directly with the earlier absolute FPS audit. Developed FPS and close-army FPS were not remeasured for this slice; the developed CPU comparison did pass. Frozen fixture copies must be refreshed before benchmarking a later world/forces revision. Exit cleanup warnings remain in the fixture logs.
- **Slice 2 completed — aircraft readiness:** bombs/missiles now check cooldown/ammo before target acquisition, preserving destroyed-focus cleanup; gun damage stays continuous. Developed profile: visibility ~5.1 ms/tick, aircraft combat ~2.9, commander ~4.6 including knowledge ~1.56 / tracking ~0.27, site passes ~3.1 (inclusive figures). Five focused aircraft/weapon/AA/world-combat/replay suites pass. Old/new full-state/RNG/shot parity passes at opening and 180 s and across 16 longer developed samples. Repeat aircraft weapon work **3.984 -> 3.296 ms/tick (-17.3%)**, total tick **29.73 -> 29.27 ms (-1.5%)**; total timings remain noisy, so no robust overall FPS claim. Evidence `outputs/combined-arms-slice2-20261207/paired-repeat.json`, `summary.json`, focused logs and `deeper.json`. Rendered captures revealed a camera change and that comparison is rejected; `rendered-locked.gd` is prepared but unrun. User is starting another session's observed tactical/strategic test: defer more rendered matches during it. Reuse the saved opening/developed checkpoints at their source revision. Next slice measures terrain/building sight costs within visibility refresh. No balance/cadence/save-version changes or paid calls.
- **Slice 3 completed — exact sight-height cache:** profile identified terrain rays at ~3.9 ms/tick (wall segment tests ~0.41 included), versus building intersections ~0.13. `Battlefield.clear_sight` now reuses exact height samples in a 50,000-entry bounded, map-generation-invalidated cache. It still checks walls and every dynamic sight predicate; no quantization. Five final focused suites pass: terrain rules (192 cold/repeated reference-ray comparisons, map transitions, wall edits, eviction), Fronts combat/save-load, visibility, target grid and replay. All 16 alternating opening/developed samples retain identical saved state/RNG/shots. Developed sight time **5.23 -> 4.25 ms/tick (-18.8%)**, whole tick **33.70 -> 32.97 ms (-2.2%)** under concurrent load; opening has no sight-ray work and no claimed gain. Evidence `outputs/combined-arms-slice3-20261207/paired.json`, `summary.json`, `focused-final.json`, source hashes and frozen pre-change ray implementation. No rendered run/full regression/soak. Terrain/Fronts suites remain ~50/~114 s under current load despite trimming added sampling and reusing existing world loads. Next: measure cache misses and uncached terrain sampler cost. Do not add percentages across separate runs or infer a verified FPS gain.

- **Slice 4 completed ? uncached terrain:** developed sight sampling recorded 53,060 cache hits / 84,193 misses over 300 ticks (38.7% hits, one eviction). Mountain helpers ran ten times per uncached point; `Map.height_at` now rejects bounding boxes before calling the helper (one production line). Recorded-point microbenchmarks improve 41.0%; grid-array removal alone improved 16.2% and remains unshipped. Exact parity passes for all 84,193 recorded points and 14,838 additional mountain/box/grid-edge/map-mode comparisons. Five focused suites pass; opening/developed world runs alternating sight samplers preserve full saved state/RNG/shots. Developed uncached sight heights **3.430 -> 2.075 ms/tick**, sight rays **4.495 -> 3.147**; whole tick **34.370 -> 34.508 ms** under noisy concurrent load, so no overall performance gain claimed. Evidence/reference: `outputs/combined-arms-slice4-20261207/`. No rendered/full regression/soak run. Next: remeasure the remaining uncached sampler against this baseline and evaluate grid allocation removal.

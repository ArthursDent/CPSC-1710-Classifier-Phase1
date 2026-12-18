# Unreal Engine 5 Transition Plan

**Proposed · December 18, 2026 · Planning only.** The engine decision remains open. This document authorizes neither implementation nor a change in playtest priority. A production rewrite requires explicit approval after Phase 1.

## Decision to make

Would Unreal improve battlefield presentation and support a sustainable development workflow enough to justify replacing the current Godot client? Separately, can a portable C++ simulation support the [shared-world campaign](backlog.md#shared-world-campaign-design-interview-2026-12-17) across 20–30 regions, 3–6 simultaneous battles and up to 20 players?

Keep the Godot build playable throughout evaluation. Its rules, playtests and tests define the reference behaviour. Compare three options at the decision point — keep Godot, pair Godot with the C++ core, or adopt Unreal with that core. A successful headless benchmark supports the core independently of the client choice.

## What carries over

| Current project | Proposed treatment |
|---|---|
| 178 GLB, 8 glTF, 241 PNG and 51 JPG files in `assets/` | Trial representative imports first. Check scale, axes, materials, animation, collision and distance detail. Preserve source assets and [redistribution restrictions](../THIRD_PARTY_NOTICES.txt), including Mixamo. |
| [RTS Buildout.xlsx](../balance/RTS%20Buildout.xlsx) | Keep the workbook authoritative. Export validated JSON/CSV for the core and derive Unreal data assets from the same export. Compare sample values through both paths. |
| `shared/*_terrain.bin`, terrain metadata and map definitions | Preserve the original float heights, hill/ravine bytes and map features. Generate a 16-bit Landscape heightmap for display. Check coordinates, heights, roads, rivers and a ravine crossing against Godot. |
| Core simulation & scripted AI (`campaign/`, `shared/`, `csharp/CombatKernel.cs`, `csharp/TerrainKernel.cs`) | Reimplement commercial gameplay rules, scripted commanders and the `external_provider` AI-model hook in portable C++. Skip `xlsx_reader.gd`, `csharp/RuntimeCheck.cs`, `shared/sector.gd` and `simulation/model.gd`. |
| Client presentation (`world/*.gd`) | Do not port GDScript line-by-line. Rebuild camera, input, ISM/Mass visuals, UE materials, effects, fog, UMG HUD and C++ save/load (`world_save.gd`). Leave `combat_playtest.gd` and `effects_playtest.gd` behind. |
| Research, experiments & old tooling | **Leave behind** in the current repo: `experiments/`, `outputs/`, `output/`, `data/matches/`, `prototype3d/`, `art_source/` (keep in art archive), `.venv/`, `Play*.cmd`, `tools/` (except a minimal workbook-to-JSON exporter and optional `commander_helper/`), and research commander files (`live_classifier.gd`, `duel_commander.gd`, `recorder.gd`, `replay_provider.gd`, `spatial_capture.gd`). |
| 213 `tests/test_*.gd` files at review | Do not port 1-to-1. Consolidate into ~8–10 table-driven C++ domain suites, one universal replay invariant checker and ~5–8 Unreal boundary automation tests. Document intentional differences and delete temporary parity checks after sign-off. |

## Phase 0 — Fix the comparison conditions

**Estimated effort of 2–5 days.** Record the following before building the experiments.

- **Geography.** Choose trial country dimensions, terrain resolution, region boundaries and the conversion between map distance, travel time and campaign time. Check a convoy journey and an artillery range against the intended six months to a year of war in 15–30 hours of play. Compare a streamed continuous world with linked regions on paper, then select **one** primary topology for 1A and 1C along with a clear failure trigger to fall back to the alternative. Preserve one campaign clock and seamless orders across boundaries. Country-to-soldier zoom is preferred if feasible. Flag any player-visible breaks for design review.
- **Toolchain.** Pin an exact Unreal release, compiler, plugins and build configuration. Verify the source-build and packaging path for the intended dedicated server platforms, development hardware and disk budget. Review applicable commercial terms before committing. Defer engine upgrades until regression checks pass.
- **Baselines.** Record the Godot revision, map seed, camera path, machine specifications, resolution, quality settings, test duration and repeat count. Set acceptable limits for frame-time spikes, load times, memory, bandwidth, reconnect time and edit-to-test time before seeing results. Record the network latency, jitter and packet-loss profiles to test.
- **Scope.** Define what counts as one unit, the mix of squads, vehicles and drones, and the background workload per region. Record which features are simulated, approximated or absent. Agree what visible improvement would justify migration and which trade-offs would rule it out.

**Exit check.** A second run can reproduce the Godot baseline from the recorded settings. The comparison sheet lists each target, measurement method and pass threshold.

## Architecture to test

Keep authoritative state in a standalone C++ library with plain data, stable IDs, explicit inputs and reproducible test seeds. It must build and run without Unreal or Godot headers, reflection, editor or runtime, exposing a clean C or plain C++17 boundary so wrapping it in GDExtension remains mechanical if Godot is retained. The library owns the campaign clock, inventories, orders, movement, combat, logistics, visibility and save state. Preserve current rules for traversal, concealment, cover, construction and building footprints independently of rendered terrain. Keep any change to elevation gameplay separate from the port.

A thin server adapter validates player authority, passes commands to the core and sends each client only permitted state. A client adapter turns snapshots and changes into instanced visuals, effects and UI. Evaluate Mass for presentation if useful. Avoid a character or replicated actor per unit. Use **Iris** as the primary networking path for 1C; only prototype Replication Graph or custom batched updates if Iris misses the Phase 0 bandwidth or CPU targets.

**Asynchronous AI model opponent.** To let a human play against an AI model without carrying over research/ML infrastructure, port `external_provider.gd` as a strictly **asynchronous (non-blocking)** HTTP/JSON decision provider in the C++ adapter. It posts the AI side's fog-filtered observation and legal order list to a local or OpenAI-compatible model endpoint with a hard timeout, never blocks the server simulation tick, and re-validates every returned order against current live state through the shared command validator when the reply arrives.

**One clock governs every region.** Schedule work by activity. The following rates are trial settings. Camera location, player count and region boundaries must never change campaign time or outcomes.

| Activity | Initial scheduling experiment |
|---|---|
| Close combat and projectiles | 30 Hz |
| Tactical movement | 15–30 Hz |
| Reconnaissance and target acquisition | 5–10 Hz |
| Long-distance convoy movement | 1–5 Hz, with exact arrival events |
| Production, trade and workforce changes | Scheduled campaign events or periodic accounting with exact completion times |

Test a rear battery firing across a boundary while a drone crosses it, a supply convoy arrives and an incoming missile threatens the battery. Repeat with cameras elsewhere. Compare event times, damage, intelligence and stocks against the same seeded run with full-rate updates. Investigate discrepancies before accepting reduced rates.

### Testing strategy (reducing the 213-file footprint)

- **Test contracts, not bug-fix history.** Do not port the 213 Godot test files 1-to-1 or assert fragile internals (exact volley timestamps, UI node paths). Verify observable rules: cover/suppression math, LOS occlusion, obstacle/trench avoidance, atomic stock reservations and save→load→tick hash identity.
- **Collapse into ~8–10 table-driven C++ suites.** Organize pure C++ tests (Catch2 or GoogleTest) by subsystem (`combat`, `movement_routing`, `logistics_economy`, `visibility_ew`, `save_determinism`, `ai_commander`, `campaign_continuity`) using parameterized tables. Never add a new test file per feature or bug fix—append a row to the owning domain table.
- **Run one universal invariant checker on replays.** Attach a post-tick checker to deterministic bot-vs-bot replays and fuzz runs: stock conservation (`starting + produced == stored + in_transit + deployed + expended + destroyed`), no negative HP/ammo/fuel/Gold, no moving unit stuck at zero progress beyond a timeout, and zero unauthorized enemy data in fog-filtered client snapshots.
- **Keep ~90% in pure C++, ~5–8 tests in Unreal.** Never test game rules inside Unreal PIE/Editor. Limit Unreal Automation Tests to the engine boundary: DataTable/asset import sanity, terrain height parity, player input→command dispatch, Iris replication/fog culling and one packaged build smoke test.
- **Prune and separate soak.** Delete temporary Godot-vs-C++ parity tests once a subsystem is signed off. Keep multi-minute AI balance and soak runs in a separate milestone runner outside the core test suite.

## Phase 1 — Three independent feasibility checks

### 1A — Battlefield and development workflow · 1–2 weeks

Recreate a Ridge Pass section with matched terrain, vegetation density, buildings, infantry, armour, a truck, a drone, smoke and an explosion. Include selection, movement and continuous zoom (if selected as the primary topology). Compare paired captures at ground level, 1,400 m and 2,600 m, plus rapid jumps between distant fronts. Test first use (including PSO precaching) and warmed runs. Record visible pop-in, readability, frame stalls and load times.

Use the [Godot measurements](M1.md) as historical context. Ridge Pass recorded 5.63 ms GPU time at 2,600 m. Fronts recorded 6.73 ms at 2,600 m and 8.80 ms at 1,400 m. Rerun matched scenes for the decision. A partial Ridge Pass scene cannot establish full Fronts performance.

Time a routine rule edit, a presentation edit and incremental C++ compile/link times (including the dedicated server target). Exercise scripted asset import, build, headless test, repeatable screenshot capture, Windows packaging and log collection. Check that gameplay changes are reviewable in Git.

**Pass when** paired captures show the agreed visual improvement within the Phase 0 budgets, the packaged camera route passes the frame-time checks and the workflow is repeatable within the agreed iteration budget.

### 1B — Portable simulation and scale · 1–2 weeks

Run the workload below without a renderer or network. Replay recorded orders for the listed player counts. Require **real** spatial indexing, terrain-height LOS/spotting and pathfinding/routing at National load so the historically expensive paths are not masked by stubs; keep background industry, personnel, infrastructure and AI lightweight or stubbed in 1B. Exercise simultaneous spotting, routing, combat and resupply bursts. Report synthetic costs separately and rerun with real systems as they replace approximations.

| Proposed workload | Active units total | Battles | Player command streams in 1B / connected clients in 1C |
|---|---:|---:|---:|
| Small | 150 | 1 | 2 |
| Medium | 500 | 2 | 4 |
| Large | 1,500 | 3 | 10 |
| National | 3,000 | 6 | 20 |
| Stress | 6,000 | 6 | 20 |

These are provisional benchmark loads, not final unit caps. At 30 Hz each step has 33.3 ms available. Target under 16 ms at the 99th percentile for **total server processing** through the national row in 1C, and **≤ 8 ms p99** for the C++ core alone in 1B—reserving the remaining ~8 ms for fog-of-war filtering, serialization and Iris networking overhead. Exclude intentional waiting between ticks.

**Pass when** the core builds and tests independently, the cross-boundary replay agrees, and workloads through the national row fit the recorded core budget without accumulating clock lag. Use the stress row to identify the first bottleneck. Report any correctness failure even above target load.

### 1C — Multiplayer continuity · 2–4 weeks

Run the matrix on a dedicated server. At 20 clients use 2–3 human players and 17–18 headless clients that receive updates, issue orders and reconnect. Test dispersed players and everyone concentrating on one front. Repeat with the agreed network impairments.

1. Connect one rear factory to two fronts. Reserve 15 of 20 drones for the north and five for the south. Spend ten in the north. Verify five remain at each front, zero at the factory and ten expended.
2. Race conflicting reservations, retry a previously accepted order and disconnect a commander mid-shipment. Verify no duplicate dispatch, expenditure or lost inventory. Check pending orders and in-transit stock after rejoining and after save/resume.
3. Compare authorized client views with server records. Verify enemy clients never receive hidden unit data, including during snapshot recovery. Repeat with cameras elsewhere and compare arrival times and combat outcomes.
4. Run a multi-hour session with active battles and background production. Record median, p95, p99 and worst processing times, clock lag, client CPU/GPU frame times, per-client bandwidth, reconnect times, memory growth and the longest stall.

**Pass when** the national workload meets the server target and Phase 0 limits, with zero inventory discrepancies, unauthorized disclosures or divergent outcomes. Record whether the run used synthetic battles. Repeat with integrated gameplay before claiming national-scale support.

## Decision after Phase 1

Produce a side-by-side scorecard with captures, timings, test logs, workload gaps and estimated remaining effort. Record each check as passed, failed or untested.

- **Adopt Unreal** only after all three checks pass and the measured client benefits justify the rewrite. Obtain explicit approval before Phase 2.
- **Retain Godot and evaluate the C++ core** if simulation results are promising but Unreal's visual or workflow benefits fall short. Measure integration cost before committing.
- **Keep the current build** if the benefits do not justify either transition. If a test is inconclusive, identify the missing evidence and time-box a focused repeat.

Continue essential Godot playtests during evaluation. Move Godot to maintenance only after migration approval. Archive a reproducible reference build and its tests once core skirmish parity is demonstrated and remaining differences are accepted.

## Phase 2 — Ridge Pass combined-arms slice

Split into two sequential deliverables so ground combat and logistics validate before layering drones, EW and indirect fire.

### 2A — Ground combat, logistics and AI · 4–6 weeks

Deliver one complete ground battle with a small working version of each essential system: camera, selection, orders, tactical HUD, fog, infantry suppression and manoeuvre, armour, ammo, fuel, cargo trucks, one workbook-driven production chain, a basic opposing commander and development-only saves. Bump the save version when formats change. Do not migrate old saves.

**Exit check.** Complete 1v1 and 2v2 ground matches with at least 150 active units at 60+ FPS on the agreed client hardware and within the frame-spike budget. Pass core combat, movement, visibility, logistics, input and save/resume tests.

### 2B — Drones, EW, artillery and air defence · 3–5 weeks

Layer ISR drones, attack drones, jamming and countermeasures, artillery and air defence onto 2A. Have an ISR drone locate an armoured column, test jamming and countermeasures, use artillery to suppress air defence, then launch attack drones. Verify interception, losses, ammunition and replacement production. Repeat with different player roles and compare against Godot playtests.

**Exit check.** Complete 1v1 and 2v2 combined-arms matches at 60+ FPS within the frame-spike budget, pass the added air/EW/artillery rule tests, and rerun the 1B/1C scale matrix with the implemented systems.

## Phase 3 — Three-region campaign · 4–8 weeks

Resolve the relationship to the [competitive front proposal](multiplayer-campaign.md) before starting. Connect a rear industrial region and two fronts. Include Gold, imports and exports, factory tooling, truck and rail deliveries, persistent formations, replacement requests, bounded AI command and disconnect takeover. Select one or two agreed war-ending conditions.

**Exit check.** Complete a compressed 2–3 hour campaign solo and in four-player co-op. Verify save/resume, continuity through command changes, a reachable ending and no economy deadlocks. Record independent playtest findings. The compressed test leaves full campaign pacing open.

## Phase 4 — National scale and remaining systems

Expand toward 20–30 regions and 3–6 simultaneous battles. Deepen air operations, electronic warfare, artillery, fortifications and breaching. Sequence workforce training, mobilization, medical recovery, towing, officer hierarchy and remaining peace or victory rules against the campaign backlog.

**Exit check.** Repeat the 20-client continuity test with integrated systems, run full regression and soak tests, and independently playtest the intended 15–30 hour campaign pace before declaring national scale validated.

All effort ranges are preliminary estimates. They exclude open-ended Phase 4 work and depend on the toolchain, measured workloads and scope of redesign.

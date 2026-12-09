# Milestone backlog

Open items only. Start with [the active handoff](M1.md). Done items, older status notes and the full performance-slice records are in [the 2026-12-09 backlog archive](archive/backlog-20261209.md) and the [dated history](archive/M1-history-20261125.md); check them before reviving an old item. Later approved decisions supersede older requests. An item here does not select current work.

### Playtest list (user, 2026-12-09)

All items addressed 2026-12-09 (see handoff); awaiting the user's replay. Still open: mortars cannot board trucks (not reproduced; need the exact case).

### Design agreed, not implemented

- [Mortars and artillery dispersion](mortars-artillery.md) (2026-12-06): Barracks levels 1-3, two dismounted 120 mm teams in two technicals; fixed-range 66% inner-square / 34% outer impact; artillery tighter with a larger blast. Numbers provisional.
- [Three projects](three-projects.md) (2026-11-27): multi-player two-site map, micro-intensive logistics, fire and maneuver (first).
- Optional commander decision predictor ([plan](school-project.md#optional-decision-predictor-agreed-november-27-2026)): predict order types from situation and history, no leakage of chosen orders. Does not authorize collection or training.

### Needs a design discussion

- EW vehicle: on/off; active field knocks out drones; detectable by other EW units through fog at twice visible distance. Radius, knockout and presentation need acceptance first.
- Trade relationships: offered prices should affect supplier relationships. Explicit blockade rules beyond truck interception are deferred. Production can still consume reserved export stock before pickup.
- Model economy coaching (2026-11-29): one shared planning instruction, labelled as a coached treatment and compared on matched fixtures. Not implemented or paid-authorized. Deferred: richer neutral deposits, enemy recapture of claimed or expansion deposits.
- Commander feedback: audit brief and action feedback against saved decisions; propose a small fix for passive ground forces and rejected UAV strikes. No paid run authorized.

### Performance (open)

- Budget (2026-11-23): 60 FPS at 150 units + 60 buildings; draw calls <= 1500; per-tick CPU <= 12 ms at 82 units; GPU <= 8 ms. Per-unit art: infantry <= 1.5k tris, vehicles <= 4k, aircraft <= 3k, buildings <= 8k; <= 2 materials.
- Combined Arms FPS plan (2026-12-07): slices 1-4 of simulation work done (AA filtering, aircraft readiness, sight-height cache, terrain box rejection). Next: remeasure the uncached sampler and grid-allocation removal; then view (<= 4 ms per update) and rendering (<= 12 ms GPU). Acceptance: paired alternating runs on matched fixtures; final target >= 60 FPS, p95 <= 25 ms. Do not lower simulation fidelity or cap catch-up as a substitute. Evidence under `outputs/combined-arms-*-20261207/`.

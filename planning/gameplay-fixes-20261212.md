# Gameplay fixes — 2026-12-12

Requested batch: camera detail, obstacle movement, construction throughput, attack feedback,
animation, dozer release, UAV recruitment/output, hauling, catalogue portraits and experience.
Work is in the development checkout. Experiment snapshots, paid evidence and ledgers are unchanged.

## Observable acceptance

- Camera height 375 shows all 12 surviving infantry figures; four-figure LOD begins at 400.
- Infantry and vehicles route around rendered rock footprints and buildings. Long vehicle moves
  use legal clearing/road routes through the same `submit_move` entry point used by minimap orders.
- Repeated orders along connected trenches preserve forward progress rather than snapping back
  to a module centre; corners remain inside the channel.
- One stationary builder advances up to three nearby paid road, trench, minefield or pipeline
  sections per tick. Other works remain single-section jobs; costs are unchanged.
- A completed final building releases its dozer to the front bay, for the player and scripted
  commanders. Newly issued pipe/rail/other work takes priority over this automatic exit.
- Selected attack orders draw a red arrow to an observed enemy. Hidden, destroyed and last-seen
  enemies receive no attack arrow.
- Infantry animation follows displacement, including the first tick of a combat halt. Restored
  figures initialize from current volley counters rather than replaying historical shots.
- Direct fire requires a live target; units stop to fire. Artillery requires a healthy nearby
  ground escort and stops advancing if its escort withdraws or disappears.
- UAV output is multiplied by 0.5 without changing integer allocation capacity controls. Labels
  and progress tooltips reflect the reduced rate, including 0.5 UAV/min for a large-drone allocation.
- Eligible same-site completed UAV factories supply held output for launches; other sites,
  unfinished factories and opposing factories cannot supply it. Launch cards show usable stock.
- Automatic hauling accounts for manual loads already reserved or inbound, preventing duplicate
  delivery jobs and overbooking scarce centre stock/destination stores.
- 71 catalogue portraits reuse the reviewed white-paper roster renders. Runtime copies are in
  `assets/ui/catalogue/`; export-excluded source figures remain in `outputs/roster-images/`.
  Cargo Truck portraits have larger recruitment and selection-roster slots; UAV portraits match size/role.
- Gold `C#` marks combat level and cyan `T#` marks completed infantry training tiers. Selected recruits show
  their starting levels; earned levels also show without selection. Enemy badges respect observation.
  Hover text explains the letters and exact training bonus; partial training does not claim the
  next completed tier. Indicators are derived from existing XP/training save data.

## Camera performance and visual review

Evidence: `outputs/gameplay-fixes-20261212/infantry-375-performance.json` and the PNGs beside it.
`tools/infantry_375_bench.gd` compares the old and new LOD at the identical camera height in
alternating four-pass order. Scene: 24 squads, 96 versus 288 displayed figures, 1280×720,
Compatibility/OpenGL renderer, GTX 1650. Tiny identical position changes exercise moving poses
and crowd uploads; the simulation is paused, so this measures view/render cost rather than
full-battle simulation throughput.

| Measure | Four figures | Twelve figures |
| --- | --- | --- |
| Median frame time across the two passes | 9.09–10.41 ms | 12.12–12.38 ms |
| Frame p95 | 11.28–13.34 ms | 14.95–15.74 ms |
| Median view sync | 4.54–5.36 ms | 6.53–6.79 ms |
| Median GPU time | 4.17–4.18 ms | 4.71–4.72 ms |
| Draw calls | 269 | 269 |

This is a measurable cost increase, with unchanged batch draw counts. It is not a whole-battle
60 FPS certification; the prior busy-simulation performance issue remains open. Actual long
Fronts routes with 4,223 rock footprints took approximately 0.3 s warm / 0.6 s cold while the
full regression was running concurrently. Treat that as a latency warning, not an idle-machine
benchmark or an improvement claim.

Inspected renders show all soldiers at 375, a visible attack arrow and C/T badges, and the roster
portraits in the normal Barracks recruitment panel. Final card layout retains compact widths
with a 24px portrait; the Cargo Truck uses 32px.

## Verification

Focused normal-entry suites cover the acceptance cases above, including saved-target recovery,
dozer exit, manual haul reservations, batch construction and same-site factory launches.
Full non-soak regression: **197/213** initially, 1,402.9 seconds. Integration corrections resolve
all 16 failures: legal rock-adjacent endpoints/impassable-start escape, continuous engineering roads,
Fronts versus legacy wall sealing, commander null goals and tactical attack intent, displacement-based
prone transitions, flank approach completion, preserving new dozer orders, plus updated half-rate,
escort-health and portrait-layout fixtures.

The combined **43-suite** final selection covered all 16 initial failures and the affected domains:
**42/43** passed in 249 seconds. The sole remaining fall-back assertion required aimed fire through
its own opaque smoke; the fixture now verifies smoke, clears it, then requires visible covering fire.
The subsequent **3/3** rerun passes fall-back, the latest fractional-training badges and hover legend.
All 43 affected suites therefore have passing checks after their corrections. The final extra world-order
check passes in 23.88 seconds and verifies automatic dozer exit preserves a newer manual move.
The full 213 suite was not repeated after corrections; no soak or fresh commercial export is claimed.

Raw result copies, screenshots and benchmark data: `outputs/gameplay-fixes-20261212/`.

No new serialized unit fields were introduced. Rock obstacles are regenerated from the scenery;
badges, paths/attack overlays and animation bookkeeping are derived view state. Existing
development save version remains in force, with no migration.

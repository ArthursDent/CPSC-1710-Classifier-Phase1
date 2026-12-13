# V2 road logistics specialist

Completed and returned to principal on 2026-12-04. Specialist supplied freight/UI implementation; its test launch was blocked awaiting sandbox approval and produced no verification. Principal finished obstacle/capacity/timing fixes, domain and normal-world tests, render inspection and integration. Final results are in planning/version-2-gameplay.md and outputs/v2-elevation-20261204/verification.json. No further specialist work is pending.

Principal owns shared combat rules, save version, workbook/settings, handoff, and integration. EC2 Main v13 is an active frozen collection: no remote commands, deployments, helper changes, or edits under outputs/helper-main*.

Deliver the remaining agreed road-logistics mechanics from planning/version-2-gameplay.md, using existing shuttle, congestion, freight and UI code. Source is local cleanup branch. Work solo inside this assignment.

Exclusive write scope: campaign/forces.gd, campaign/hauling.gd, world/production_view.gd, existing logistics/cargo domain tests, and outputs/v2-logistics-20261204/. Do not edit forces_core.gd, combat.gd, balance workbook, world/world.gd, world/world_save.gd, commander files or handoff. Tell principal any shared changes needed.

Existing entry points: Forces.order_freight_shuttle / _reverse_shuttle / _step_freight / _send_to_freight_endpoint; ProductionView cargo controls around lines 3700-4000. Lightweight traffic congestion already exists in forces_core.gd and must be reused.

Agreed scope: optional optimization over automatic hauling; repeating source/destination/cargo shuttle, assigned selected trucks, explicit route waypoints; choose available/full/full-with-timeout loading. Direct producer-to-consumer delivery (if missing). Respect waypoints, detour physical obstacles between them, wait and alert when an endpoint/waypoint becomes unreachable, never reroute for enemy danger. Preserve existing automatic hauling and trains. Keep existing gold/fuel resource split.

Routine open details may use simple provisional defaults: timeout 15 seconds; full means manifest demand capped by cargo capacity and destination storage to avoid impossible waits. Validate controls/orders at trust boundary; save state should live on truck dictionaries. Avoid multi-stop circuits, detailed lanes or new dependencies. Do not silently discard undelivered cargo at full destination.

Acceptance: focused existing domain suites through normal world controls, repeated direct delivery and loading modes, planned outbound/return waypoint traversal and blocked-route waiting, normal auto-haul still works, state serializes via existing truck dictionaries. Render and inspect changed cargo UI. Use tools/run_regression.py for Godot suites; request escalation on process denial. Append tests to existing suites, no new per-slice test suite. Report files, actual checks, limitations, provisional tuning and required principal integration. Do not commit.

# Ridge Pass terrain assignment

Implement the new single-player map's independent terrain and map definition.
Read AGENTS.md, planning/ridge-pass-map.md and current handoff. User confirms:
one rear hub and forward outpost per faction, one central neutral economic
objective, victory by destroying enemy base; rolling hills and mountain north
of neutral objective with connected ridges. New outposts have 3x trench length,
wider front plus north/south connections (scenario specialist owns trenches).

Contract: template id `ridge_pass`; add `Map.ridge_pass` flag. Extend
`Map.configure(value, fronts_start=false, variant="")`, where variant="ridge_pass"
selects new map data. Existing calls/default Fronts must be identical. Reuse
existing bounds/metres/translation to minimize risk. `Map.fronts` is true for
this map so existing terrain kernel/rendering uses grid. `Map.definition()` and
`fronts_terrain()` return variant-specific data and grid. Scenario specialist
owns world launch/setup/registry/commander, uses this contract. Keep north-site
ids `blue_north`, `red_north`, hubs `blue_hub`, `red_hub`; remove south sites from
new definition, central capture id `ridge_center`. Communicate exact coordinates.

Exclusive write: shared/two_site_map.gd, new shared/ridge_pass* data/module,
new tools terrain generator if needed, csharp/TerrainKernel.cs only if necessary
(prefer unchanged kernel). Keep original shared two_site_map.json and fronts
terrain files unchanged. Clear hub/outpost/capture pads and roads, retain rear
resources, use same rendered/movement/LOS terrain. Prominent mountain + connected
SW/SE ridges north of centre, rolling hills south; legal vehicle approaches.

Acceptance: correct anchors and single capture, visibly connected mountain/ridges,
route reachability and height/terrain consistency, existing Fronts unchanged.
Work solo; no subagents. Do not run elevated tools/tests: principal runs checks;
report ready paths/commands, any tool blocker promptly. No commits/M1 edits.

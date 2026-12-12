# Movement fixes — 2026-12-12

Own rock avoidance, vehicle autorouting through clearings for long ground/minimap orders, and smoother infantry traversal within trenches. Read AGENTS.md and current handoff. Preserve pre-existing edits and all immutable experiment outputs.

Exclusive write scope: campaign/battlefield.gd; shared pathfinding files / csharp navigation kernels as needed; movement/pathfinding/trench functions in campaign/forces_core.gd ONLY (coordinate combat agent touching that file); tests/test_movement.gd, test_faction_movement.gd, test_terrain_speed.gd, test_trenches.gd. No world/world.gd edits. Principal owns UI.

Acceptance: normal submit_move path routes both factions around rocks, long vehicle moves choose legal open routes, infantry connected trench routing avoids repeated centre snapping/stalls. Add focused cases to existing suites and run them. Report changes, actual checks and limits. Do not commit or edit M1.

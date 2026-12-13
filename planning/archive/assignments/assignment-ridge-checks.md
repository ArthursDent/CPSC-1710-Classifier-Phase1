# Ridge Pass independent terrain checks

Read planning/ridge-pass-map.md and AGENTS.md. Terrain agent ridge_terrain owns
shared map/data, scenario agent ridge_scenario owns launch/world/commander.
Principal runs tests. Do not edit their files or run elevated commands/tests.

Exclusive write: tests/test_two_site_rules.gd. Append a lightweight static map
case using Map.configure(true,true,"ridge_pass"): verify one capture and two
forward sites, equal flank travel distances, northern mountain higher than
rolling terrain, connected ridge elevation, both accessible northern outpost
hills above their flat outpost pads, legal vehicle routes hub→outpost→neutral
and infantry routes to hill crests. Use actual terrain metadata; communicate
missing contracts to terrain agent. Ensure Map.configure(true,true) restores
original Fronts identity/definition/grid and Map.configure(false) legacy.
Avoid another scene instantiation or extending suite beyond45s; sample routes
sparingly. Tests must check desired behavior, not mirror implementation.

No subagents/commits/M1 edits. Report when ready; principal runs suite.

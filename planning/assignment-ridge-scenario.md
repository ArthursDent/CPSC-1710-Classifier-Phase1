# Ridge Pass scenario assignment

Implement playable new single-player template `ridge_pass`. Read AGENTS.md,
planning/ridge-pass-map.md and current handoff. User confirmed neutral objective
is economic advantage, win by destroying enemy base. Assume existing CapturePoints
Gold/Population reward rules initially (no invented new balance). One rear hub
and one forward outpost per faction. Each outpost's trench length exactly 3x
current 50m: use 100m front plus 25m return on each north/south end (U shape),
connected, oriented toward enemy. Preserve vehicle access at rear; bunkers outside
trench channels. Apply expanded trenches to new map only.

Terrain agent owns shared/two_site_map.gd and new data. Contract:
Map.configure(value,fronts_start=false,variant=""), Map.ridge_pass bool;
variant ridge_pass selects independent data, Map.fronts=true. Existing id scheme
blue_north/red_north and blue_hub/red_hub; no south sites; one capture ridge_center.
Coordinate directly with terrain agent for exact anchors and topology needs.

Exclusive write: world/two_site_start.gd, world/site_registry.gd, world/world.gd,
world/world_save.gd, campaign/capture_points.gd, campaign/commander/fronts_commander.gd
and related commander objective adapters only as necessary. Add discoverable launch
option/new-map choice (existing CLI supports templates but user must find new map).
Preserve Fronts default and original behavior. Normal AI should contest neutral
economy objective and attack enemy hub; destroy enemy Construction Center = win,
player base destroyed = lose. New scenario save identity must restore terrain
before records, bump development save version (no migration).

Acceptance: normal world entry spawns 2 hubs/2 outposts/1 neutral, player control,
active enemy commander, 30 trench pieces per outpost across connected front/returns,
capture/reward and base-destruction victory, save/load. Append focused existing
world/map suites as appropriate, no new test per slice. Principal runs all checks;
do not run elevated tools/tests or wait on approvals. Report readiness/blockers.
No subagents/commits/M1 edits. Preserve other working edits.

# Commercial Phase 0 implementation

Started 2026-12-11; verification continued 2026-12-12. Scope is Phase 0 of
[the agreed plan](commercial-transition-plan.md). Acceptance: an isolated Windows
x64 .NET executable starts and advances a Fronts skirmish without Python, the
Godot editor, source/research folders, or the installed .NET runtime on PATH.

## Implementation

- `export_presets.cfg`: Windows x64 release with a `commercial` feature. Excludes
  research, generated output, tools/tests, recordings, authoring files, virtual
  environments, classifier artifacts and the Python classifier script. Includes
  the non-resource workbook and terrain region data. `Modern Drone RTS.sln`
  enables Godot's .NET export; unused Terrain3D C# wrappers are excluded.
- `tools/export_windows.py`: copies a private runtime project snapshot into a new
  timestamped directory under `outputs/commercial-builds/`, refuses existing destinations, checks export logs
  for errors, inspects the actual PCK directory, checks self-contained .NET
  output, copies third-party notices, and writes package hashes and a file list.
  Selected code/scene/config/workbook hashes verify the private snapshot; later
  checkout edits stay outside it. This is not a whole-asset immutability claim.
  `tools/export_notices.gd` collects Godot's compiled-in notices. Matching .NET
  runtime notices are checked against the exported runtime configuration.
- Commercial direct startup selects Fronts against scripted Balanced Red. Model
  duel controls and launch entry points are disabled. The live classifier is
  dynamically loaded only in development; it is absent from the commercial PCK.
  External/duel development saves are rejected before restoring commercial state.
- Development play records on request. Add `--record-match` to a development
  `--commander-test` or single-site `--model-duel` launch, or pass it to
  `tools/commander_helper/launch_duel.py`. Dedicated research runners request
  recording explicitly. Commercial builds disable it. Other development exports
  use `user://replays/`; editor runs use `res://data/matches/`. Manifests declare
  `schema_version = 1`; increment it when recorded unit/order types change.
- Built-in unit movement and observation values now match current workbook play:
  infantry march `[25,25,25]`; Technical `[80,70,10]`; armor mostly `[70,70,10]`
  (Abrams `[70,60,10]`); dozer/miner/truck `[65,65,10]`; artillery `[40,40,10]`.
  Ground sight is 500 for the audited infantry/armor/support products; Drone
  Infantry is 1000. Values here are workbook units before existing scale factors.
  S-300 damage 500/launcher, Drone Infantry strike 125, and suppression 10/5/3
  were already reconciled before this task. Technical's calculated damage bonus
  is preserved. Costs/build times and other drift outside the Phase 0 stat list
  remain separate balance work.
- Local `master` fast-forwarded from `eca5ae8` to `95e971c` (seven existing
  commits), and became the active branch without discarding checkout edits.
  `combined-arms-perf-and-dotnet` remains as an equal-tip reference.
  `econ-v2-minigame` was retired by renaming it to
  `retired/econ-v2-minigame-20261211`, preserving all three prototype commits at
  `37e8ec3` and its registered worktree. No branch deletion or push was performed.
- [License audit](commercial-license-audit.md): corrected user-attested Unity
  invoices are infantry **IN010004044127** (Unity #295824), vehicles
  **IN010004044304** (Unity #226865, confirmed by the user). Commercial game
  incorporation is cleared, with developer seat and distribution terms recorded.
  No additional receipt inspection is required; unknown purchase dates are
  informational. The family inventory and readable notices are retained.

## Build and verify

Developer prerequisites: Godot 4.7.2 .NET, .NET 8 SDK and official Windows x64 mono
export templates installed in `%APPDATA%/Godot/export_templates/4.7.2.stable.mono/`.
Set `GODOT` to override the editor executable. Private staging avoids the open
editor's Terrain3D hot-reload DLL locks. The player needs none of these
developer tools; distribute the entire `windows/` directory together.

```powershell
py tools/export_windows.py
py tools/check_windows_export.py outputs/commercial-builds/<timestamp>/windows --render
```

The second command copies the release into a fresh player directory, restricts
PATH to Windows, disables global .NET lookup, points the classifier environment
at a nonexistent Python, checks normal executable startup, then runs the actual
shipped main scene for 1,800 frames at fixed 30 FPS (60 simulated seconds).
Release templates disable external script overrides, so no external diagnostic
script is used. This check catches script, native and managed-load errors through
the actual player entry point; it is not a full-match or performance benchmark.
With `--render`, it captures the normal executable's startup frames; inspect the
PNG before accepting the rendered check. The smoke command keeps the logs,
images, and `checks.json` and removes the disposable player by default. Pass
`--keep-player` to keep the copy for diagnostics or manual play.

## Verification and remaining gates

**Export exit gate passed on 2026-12-12.** Final player package:
`outputs/commercial-builds/20261212T120531Z/windows/`. Its build report, selected
source hashes and complete PCK file list are in the parent directory. Audit:
1,165 packed entries, no excluded research/source paths, required workbook,
terrain regions and runtime Mixamo resource present. Self-contained .NET 8.0.33,
native Terrain3D, readable Godot/MIT/.NET notices are included.

Final standalone evidence: `outputs/commercial-smoke/20261212T120848Z/`.
Normal startup, 60 simulated seconds through the actual shipped main scene, and
rendered startup all exited 0 with no fatal script/native/managed errors or
shutdown resource errors. Inspected `skirmish00000001.png`: terrain, units,
outpost/minimap and the Skirmish HUD are present; model-duel/commander-test/raid
controls are hidden. No installed developer tools are used from PATH. The Python
checker itself is a developer tool outside the copied player package.

Full default regression initially **207/213** in 1,287.6 seconds. Five failed
fixtures were corrected: wait for slower convoy entry/delivery, use float32
position tolerances for fuel/vehicle ratios, fix flank choreography fixture pace
independently of balance, and verify merged static truck movement rather than a
removed wheel-animation player. Final **11/11 focused suites passed** (balance,
live commander/replay, world save, two-site teardown, HUD, fuel, vehicle pace,
diplomacy, flank script and art integration). Reports/logs preserved in
`outputs/commercial-phase0/validation-20261212/`. The full suite was not repeated
after those fixes; soak was not repeated. Concurrent performance source changes
also caused an intermediate C# source/assembly mismatch, resolved by rebuilding.

Follow-up 2026-12-12: the Fronts regression was a false failure. A local trace
showed both Balanced commanders committing three-formation waves, exchanging
damage, then withdrawing before whole-company losses. The test now requires both
sides to fire and take damage within the unchanged 300-second deadline (or an
outpost capture), with negative checks for idle/one-sided/fire-without-damage
cases. Using normal 30 Hz physics, it passes at 107 simulated seconds with 6.7 HP
damage on each side; production, orders, save/load and spectator assertions also
pass. Wall time 48.71 s; timed loops skip redundant view syncs and restore views
before UI checks. Evidence: `outputs/fronts-five-minute-fix-20261212/`. No AI or
gameplay rules changed. The full suite was not rerun after this test correction;
no full-match balance or FPS claim follows from it.

Export/audits and the package succeeded; Windows held a temporary import-cache
handle during staging cleanup. That non-shipping residue is under this build's
`project/.godot/imported/`; the exporter now records deferred cleanup separately
from a valid build. Distribute only the complete `windows/` directory.

Experiment 2 source/plan/recordings/ledgers/runner were untouched. Its last stored
local monitor snapshot (2026-12-12 01:28 EST) reports 250/256 finished and source
integrity true; 250 recordings were retrieved/hash-verified at 01:27. This task
did not freshly verify remote completion or monitor liveness. Final retrieval and
shutdown verification remain the existing principal handoff action; do not
relaunch collection or reset budgets.

# Project cleanup audit

Audit date: 2026-11-22. **Requested deletions applied and verified.** Removed **11,769 files / 923.18 MiB** and the six unused functions. The inventory below records the original audit; the [deletion record](cleanup-deletions-2026-11-22.json) records the exact applied paths. Godot caches, current acceptance images and staged river/bridge assets remain.

The strongest candidates are redundant conflict copies, Blender save backups, a private dependency installation left in an output folder, and retired art. Together these account for about **444 MiB**. Rebuildable Godot caches add approximately **274 MiB**, for roughly **718 MiB combined**, subject to the conditions below. Removing these files should reduce project clutter and disk usage; it does not establish an in-game FPS improvement.

## File list and evidence

- [Complete candidate manifest](cleanup-candidates-2026-11-22.csv): one row per path, byte size, Git tracking state, category, confidence, evidence and prerequisite. Filter by category before acting; this is a review manifest, not an executable deletion list.
- [Conflict inventory](cleanup-conflicts-2026-11-22.json): all 221 conflict-named paths, canonical paths, existence and SHA-256 equality results.
- Local reproduction/evidence: `outputs/audit_cleanup.py`, `outputs/audit_cleanup_details.py`, `outputs/cleanup-audit.json`, `outputs/cleanup-inventory.json`, `outputs/cleanup-details.txt`, `outputs/cleanup-glb-images.json`, `outputs/cleanup-summary.json`. The two scanner scripts only read project inputs and write audit artifacts. They do not delete files or launch the game.

Sizes are logical bytes, expressed below in MiB (1,048,576 bytes). They are not OneDrive physical disk or download estimates. Rows use mutually exclusive classifications to avoid double counting. The inventory excludes `.git`, does not follow symlinks or junctions, and captured approximately 17,000 files / 1.55 GiB. Files created after the inventory are not included.

## High confidence candidates

| Category | Files | MiB | Reason and condition |
| --- | ---: | ---: | --- |
| `outputs/apc-balance/node_modules/` | 8,826 | 360.9 | Private dependencies for earlier workbook scripts. No game dependency. Reinstall dependencies if those local scripts are needed again. |
| Identical `*-PriCompMML*` copies | 65 | 7.5 | SHA-256 matches the corresponding canonical file. Includes 34 source, documentation and tool copies outside generated/cache/recording directories. Keep the canonical file. |
| `art_source/**/*.blend1` | 41 | 29.9 | Previous-save Blender backups; current `.blend` files exist. Earlier modeling states will be lost if the backups are discarded. |
| Retired Hardpoint sample and Kenney industrial factory package | 30 | 33.8 | No current code references. `world/factory_visual.gd` now loads authored models from `assets/models/buildings/`. The Hardpoint sample's retirement is explicitly recorded in `planning/building-art.md`. |
| Old Ground037 and Rock023 terrain textures and import sidecars | 8 | 11.5 | `assets/third_party/terrain3d/{ground037,rock023}_*.png` no longer have consumers. `world/terrain/surfaces.tres` uses the ambientCG replacement set. Keep the Terrain3D plugin and licensing records. |
| Unused upstream fog shader and UID | 2 | <0.1 | `assets/third_party/open_rts/simple_fog_of_war.gdshader` has no consumers. `prototype3d/fog.gd` uses the adapted `prototype3d/fog_overlay.gdshader`. Keep the upstream license and adaptation provenance. |
| Python bytecode caches | 8 | 0.2 | Generated `.pyc` files. |

Delete asset sidecars with their retired source asset. Do not apply a blanket rule to `.uid` or `.import`: the audit found **no orphan sidecars** outside `.godot`, and live script UIDs are part of resource identity.

## Rebuildable caches

The manifest identifies 2,174 files / **274.2 MiB** under `.godot/imported/`, `.godot/editor/` and `.godot/shader_cache/`. These can be rebuilt, but close the game and editor before clearing them. The next import or launch will take longer.

Do not blanket-delete `.godot/`: this workspace also contains profile directories with `Godot/app_userdata`, including development save/log data. Sixteen very long cache paths could not be statted; all source text was readable in the completed elevated scan. Cache totals exclude those paths.

## Code that can be removed in a focused cleanup

No non-conflict runtime `.gd` file was wholly unreferenced by the scanned code, tests and tools. The following functions have no callers in that code. Locations refer to the audited version.

| Location | Candidate | Evidence / coupled cleanup |
| --- | --- | --- |
| `campaign/forces.gd:382` | `_opposing_of()` | Identifier occurs only at its definition. |
| `campaign/forces.gd:1017` | `attach_drone()` | Identifier occurs only at its definition; earlier convenience API. |
| `campaign/mining.gd:256` | `nearest_gold_mine()` | Unused wrapper around the still-used `nearest_operational()`; keep the latter. |
| `campaign/mining.gd:283` | `trip_estimate()` | Unused estimate helper. |
| `shared/campaign_atlas.gd:66` | `belts()` | Unused accessor. Do not remove the atlas's terrain definitions based on this finding. |
| `world/scenery.gd:48` | `model()` | No `Scenery.model()` or unqualified `model()` calls remain. Its `DIR`, `COLOURS` and `_cache` exist only for this loader. |

The dead `Scenery.model()` loader is the only remaining code reference to `assets/third_party/kenney_nature/`. Remove it, its three dependent declarations, and that 46-file / **0.24 MiB** package together. Preserve `COVER`: current ground-cover setup still iterates its four entries. Its historical model-name strings can be simplified separately while preserving variant count, order and spacing.

These are static findings, not a proof against every possible reflective call. The scan includes callbacks, string references, tests, tools, launchers and class-name references; any code removal still needs focused normal-world checks. Suggested acceptance: `test_authored_scenery`, `test_ridge_outcrops`, `test_world_terrain`, `test_world_selection`, `test_world_orders`, `test_world_save`, `test_drones`, `test_mining`, `test_campaign_atlas` and `test_effect_opacity`; add the relevant visual/model suites if trimming texture copies. No Godot tests or benchmarks were launched during this audit, to avoid competing with the extended playtest.

## Review before deleting

### Conflict copies that differ

Of 221 conflict-named paths, **65 are identical, 146 differ, and 10 have no literal canonical counterpart**. The ten missing counterparts are cache filenames whose embedded hashes differ; they are not missing gameplay source files. Eleven conflict paths fall under the separately classified cache group, leaving 145 `REVIEW_CONFLICT` rows in the manifest.

Differing live-source snapshots include `campaign/forces-PriCompMML.gd`, `world/{scenery,selection_roster,world,world_save}-PriCompMML.gd` and numerous `.uid` files. Inspected source diffs show earlier formations/scenery/save versions; for example, the conflict world-save copy is v43 and the live version is v47. They are deletion candidates after retaining any desired recovery history. Different UID bytes do not imply a different gameplay implementation.

The five conflict-named native-input screenshots also differ from their canonical images. They are historical images, not exact duplicates. Do not silently classify them as identical pictures. Conflict tests also match the regression runner's `tests/test_*.gd` glob, so removing confirmed duplicate test copies prevents duplicate suite execution.

### Exported texture copies

There are **72 PNGs plus 72 import sidecars / 21.1 MiB** named `assets/models/**/*_T_*_{Atlas,ORM}.png`. The corresponding authored aircraft, building, drone and vehicle GLBs contain embedded images, and do not use those files as external texture URIs. The authoring pipeline packs its Blender images with `Image.pack()`.

They are good runtime cleanup candidates, but verify packed images in each saved `.blend` before discarding the separate PNG authoring copies. GLB inspection alone does not prove every current Blender source is self-contained. The CSV marks them `REVIEW_EXPORTED_TEXTURE_COPY` rather than automatically safe.

### Old screenshots, recordings and outputs

| Material | Approximate size | Treatment |
| --- | ---: | --- |
| `planning/media/` | 203.7 MiB overall | Runtime does not need review screenshots. Keep current formation HUD, artillery stance and scenery acceptance images; older galleries can be archived. Many docs link these images and tests deliberately regenerate them. The manifest classifies most remaining media as review/archive candidates, not unused game textures. |
| `data/matches/` | 297.4 MiB overall | Replays and training records. Keep valuable real-model runs, active runs, replay inputs and budget/cost ledgers. Deterministic test recordings can be regenerated, but blanket deletion discards experiment evidence. |
| Remaining `outputs/` | 67.1 MiB in `REVIEW_LOCAL_OUTPUT` | Old logs, one-off editing scripts, frozen baselines and preview files can be pruned selectively. Keep `.gdignore`, the regression runners, current acceptance results and any desired `live-before-merge` / `rollback-backup` recovery snapshot. A blanket wipe loses the current test runners referenced in M1. |
| `experiments/` | 56.6 MiB | Keep configurations, budgets and results together. The current `plan.json` is modified; treat pruning this folder as a separate history-retention decision. |

Historical planning notes and assignments are documentation, not dead executable code. Archive or condense them only with their linked evidence; they record agreed design choices.

## Keep these files

- `balance/RTS Buildout.xlsx`: live balance input and already modified before this audit.
- Current `.blend`, build scripts, atlas pipeline and asset manifests: editable sources, not disposable merely because Godot does not load them.
- River/bridge sources and exports: explicitly staged for a future map by the user.
- `world/tree_builder.gd`, procedural grass/foliage shaders and scanned Poly Haven rock resources/textures: the current `authored_scenery_enabled=false` comparison route still uses them. The near/far `.res` files contain texture dependencies that a plain text search of GDScript would miss.
- Current authored trees, rocks, cliffs, building models and their dependencies: many are loaded through constructed filenames. A missing literal full-path match does not establish that an asset is unused.
- The seven shared ambientCG scenery textures: river/tree/grass/rock GLBs contain external image URIs to them. Kenney suburban houses similarly depend on `Textures/colormap.png`.
- `prototype3d/` and `simulation/model.gd`: still used by the main world or regression suites. Their folder names do not make them obsolete.
- Terrain3D platform binaries and editor tools: referenced by the extension/plugin configuration. Platform-specific packaging can trim a release distribution, but that is a separate portability decision.
- Licenses and `SOURCE.md` for retained third-party content, launchers, tests, tools, configuration and `.git` history.

## Verification and next action

Acceptance for this audit is met: every manifest row has a reason, confidence and condition; conflict equality was hashed; text, constructed loaders, GLB image URIs and uncompressed binary rock-resource references were checked. A full reachability proof for arbitrary GDScript reflection, compressed binary resources and Blender internals is outside this static audit.

The requested deletion categories and six function removals are complete. **16/16 focused suites passed**, with the five directly affected world/model/save suites repeated successfully after the final import adjustment. All **72 model textures** match the previous cached pixels, dimensions, compression and mipmap presence; all **36 editable Blender sources** have packed images. Logs are under `outputs/cleanup-validation/`, `outputs/cleanup-blender-check.log` and `outputs/cleanup-texture-equivalence.log`. Live workbook, experiment plan and save-version source hashes are unchanged; save remains 47. Tests used an isolated save-data profile.

Godot originally extracted embedded GLB images into the deleted PNG files, and its cached scenes referenced those files. The 36 affected imports now use lossless embedded textures, with `art_source/pipeline/embedded_textures_import.gd` generating their original mipmaps. This follows [Godot embedded-image import options](https://docs.godotengine.org/en/4.7/classes/class_gltfstate.html). Initial checks caught both the extracted-file dependency and missing mipmaps; final checks pass. Existing caches were reimported as needed, not purged. Historical Markdown image links were replaced with removal notes. Differing source conflict snapshots, experiment history and unrelated recovery outputs remain. No commit or full regression run was requested.

# Cleanup inventory, 2026-11-26

**Marks only. Nothing was deleted, moved or edited because of this list.** A second session was writing rail slice 6 in the same tree while it was made, so line numbers in code can drift.

What this repo does: a single-player real-time strategy game in Godot 4.7.2, plus its art sources, tests, planning notes and an AI-commander experiment. Assumed load: one developer on one laptop, with the folder synced by OneDrive, so disk size and file count matter.

Method: whole-tree text search for file names and symbol names, hash comparison for duplicates, then a manual check of each group. This cannot prove that nothing builds a name at run time, so re-grep before deleting. The earlier [2026-11-22 audit](cleanup-audit-2026-11-22.md) was applied; this list is what exists now.

Marks: **DELETE** safe once re-checked · **ARCHIVE** move to `planning/archive/` · **FIX** edit, do not delete · **ASK** needs your decision.

## Should fix first

1. **DONE 2026-11-26: one test runner.** `tools/run_regression.py` is the only runner; the handoff and `README.md` point at it, and the untracked `outputs/locality-regression/run.py` was deleted.
2. **FIX: `README.md` is out of date.** It gives save versions 31, 40 and 55 (now 67), describes an "Economy share" slider that no longer exists, and says Bulldozers build only mountain roads. Replace the history bullets with current rules and one save-version sentence, or none.
3. **DONE 2026-11-26 (old text is in `M1-history-20261126.md`):** ~~`planning/M1.md` breaks its own "keep this short" rule.** It stacks old "current" handoffs, calls committed work "uncommitted", has stale "next action" lines and an out-of-date "Sessions" section. After both open sessions commit, keep one current section and move the rest to an archive file.~~
4. **FIX: Godot imports the `planning/` folder.** This made 124 `.import` files and six `.translation` files (4.4 MiB, tracked in Git) from the old cleanup CSV. Add an empty `planning/.gdignore`, then delete the sidecars. Check that screenshot tests still write to `planning/media`.

## Files

| # | Mark | What | Size | Why |
| --- | --- | --- | --- | --- |
| 5 | DELETE | `addons/terrain_3d/bin/~*.TMP` (11 files) | up to 49 MiB | Godot's hot-reload copies of a locked DLL. Ignored by Git. Close Godot first. |
| 6 | DELETE | `art_source/**/*.blend1` (27 files) | 25 MiB | Blender's previous-save backups. Ignored by Git. |
| 7 | DELETE | `planning/cleanup-candidates-2026-11-22.csv` and its `.translation`/`.import` files, `cleanup-conflicts-2026-11-22.json`, `cleanup-deletions-2026-11-22.json` | about 11 MiB | Records of a cleanup that is finished. Git history keeps them. Move `cleanup-audit-2026-11-22.md` to the archive. |
| 8 | ASK | `outputs/` (1,117 top-level entries) | 291 MiB | Logs, renders and one-off scripts. Ignored by Git. Delete after item 1; keep any evidence you still want, for example `rollback-backup/`. |
| 9 | ASK | `assets/third_party/polyhaven_rocks/` with `tools/decimate_rocks.gd` and the non-authored rock path in `world/scenery.gd` | 19 MiB | Used only when authored scenery is switched off, which only a comparison test does. Removing it also removes that comparison. |
| 10 | DELETE | `assets/third_party/technical_pickup/` | 1 MiB | No code, test or art script refers to it; replaced by the authored pickup models. |
| 11 | DELETE | Empty folders `assets/third_party/{hardpoint_ru_cn_sample,kenney_city_industrial,kenney_nature}` | 0 | Left by the last cleanup. |
| 12 | FIX | "Hardpoint sample forbids redistribution" in `planning/M1.md` Preferences | - | The files are gone from the tree. Keep the repository private if Git history still holds them. |
| 13 | ASK | 40 images in `planning/media/` that no text file names (35 tracked) | 40 MiB | Old acceptance screenshots. Some tests build file names in code, so check before deleting. `planning/media/terrain/` also holds identical "baseline" copies. |
| 14 | ASK | `experiments/model-variance/` logs and untracked `reruns/` | 57 MiB | School-project data. Keep until that project is handed in. |
| 15 | ARCHIVE | Finished assignments: `planning/assignment-{combat-balance,factory-art,trade-workbook,training,training-balance,training-integration}.md` and `planning/assignments/two-site-*.md` | small | Work is done. Keep `assignment.md`, which is the template. |
| 16 | ARCHIVE | One-time reports: the six `*-2026-11-23.md` performance notes, `ai-consultation-2026-11-19.md`, `local-service-audit.md`, `terrain-scenery-handoff.md`, `merge.md`, `drafts/training.gd.txt` | small | History, not current rules. Several link to each other and from `README.md`, so fix links when moving. |
| 17 | ASK | One-time performance harnesses: `tools/run-*.ps1`, `tools/theatre_baseline*.gd`, `tools/theatre_physics_profile.gd`, `tools/target_benchmark*.gd`, `tools/theatre-baseline.md` | small | Only the archived reports use them. **Keep `tools/theatre_physics_forces.gd`**: two tests load it. |

Kept on purpose: `quadcopter` and `toolbench_squad` third-party art (art build scripts read them), `data/` (commander recordings, ignored by Git), pending drone and rail models (waiting for their gameplay), the `.png` files beside `.glb` models (Godot extracts and uses them), the `tools/` bake scripts, `balance-data.md` and `balance-report.md` (yours).

## Code

18. **DELETE: functions with no caller** (name appears only at its definition):
    - `campaign/forces.gd` `set_drone_active`
    - `campaign/mining.gd` `operational_mines`
    - `world/aircraft_models.gd` `build_placeholder`
    - `world/vehicle_models.gd` `build_placeholder`
    - `world/defensive_models.gd` `_disc`
    - `world/production_view.gd` `_work_model`: the `"road"` branch of its `match` can never run, because the first line already returns for roads.
19. **DELETE: constants that nothing reads:** `BUNKER_FACTOR` (`campaign/forces.gd`), `OIL_WELL` (`campaign/fuel.gd`), `BELTS` (`shared/campaign_atlas.gd`), `DEPOSIT_COLORS` and `TREE_CULL` (`world/world.gd`), `SLOT` (`world/production_view.gd`). Also `PANEL_EDGE`, `BUTTON_EDGE` (`tools/make_steel_ui.gd`) and `ProfileWorld` (`tools/theatre_baseline.gd`).
20. **FIX: leftovers of the 2026-11-26 playtest batch and a doubled list:**
    - `campaign/battlefield.gd` `is_mountain_cell` and `is_open_cell` are now used only by tests, and so are the `cell` and `access` fields of Rare Earth candidates in `campaign/mining.gd`.
    - The target-priority list exists twice: `Forces.TARGET_PRIORITIES` (never read) and `PRIORITIES` in `campaign/commander/orders.gd`. Keep one and use it from both places.

Run the focused suites for each file touched. For items 18 to 20 that is at least `test_production`, `test_world_save`, `test_rare_earth`, `test_roads` and `test_commander_parity`.

## Not checked

Unused functions inside `addons/` (third party). Unused workbook rows and sheet columns. Duplicate logic between large functions in `forces.gd`, `world.gd` and `production_view.gd`. Whether each of the 178 test suites still tests something current. `.vscode/` and local assistant settings. Unused parameters and local variables.

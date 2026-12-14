What this repo does: Modern Drone RTS is a Godot/.NET strategy game with a 30 Hz simulation, scripted commanders and a separate research/model-duel toolchain. This assessment assumes one normal local commercial skirmish, with the existing 150-unit / 60-building performance target; multiplayer is planned, not implemented or tested here.

The inspected workspace contains **588,334 files / 96.31 GiB**, excluding private configuration/upload credentials and junction targets. Most removable space is generated output or research copies, not game code. No original files were deleted during this assessment and no production source was edited. The full research archive remains on [Drive](https://drive.google.com/drive/folders/1bMLY7bmhvvGqYDuiwMpzs6yJOPWqZVk1).

The requested local research retention is now **paper, figures and final summaries only**. A verified proposed bundle contains **61 files / 5.74 MiB**. It selects corrected December 13 E2 figures and deterministic summaries, plus the final E1 figures with statistical annotations. Recordings, models, environments and training/analysis source are excluded from that bundle.

## Must fix before broad deletion

1. **The old archive does not cover every current file.** (`outputs/comprehensive-assessment-20261213/changed-file-hash-check.json`)
   - **What this is:** The archive is a sealed per-file snapshot, while development and rescoring continued afterward.
   - **Problem:** Of 126 files with changed size/time metadata, 81 actually have different contents; `datasets/experiment1-prediction-v13/structured-data.tar.gz` was outside the archive scope. Blindly deleting all outputs would also delete the corrected paper deliverables and preservation evidence.
   - **Fix:** Keep the verified small paper bundle, preserve archive access receipts, and handle the listed changed/new files separately before deleting their parent directories. The dataset is in Git LFS, but an existing pointer alone is not proof a fresh remote download succeeds.
   - **If we skip it:** The old Drive archive cannot reconstruct all current results or new paths. Most changes in this list are not game dependencies, but they need an explicit retention/discard decision.

## Should fix

2. **Unused original tree imports dominate the shipped pack.** (`export_presets.cfg:11`, `world/scenery_assets.gd:58`)
   - **What this is:** The export includes every resource except named exclusions. Live scenery loads eight reduced `_near.res` / `_far.res` meshes.
   - **Problem:** Four original tree imports occupy **832,778,161 bytes / 794.20 MiB**, about **62.7%** of the inspected older pack. Their authoring files occupy another **1.49 GiB** locally.
   - **Fix:** Exclude the four raw `_1k.gltf` sources and their unnecessary import metadata; keep the reduced meshes, textures and SOURCE records. An isolated candidate export with the source exclusions passed 1,800 frames / 60 simulated seconds with Python and installed .NET disabled, and all eight reduced meshes present.
   - **If we skip it:** Each export, smoke copy, download and retained release repeats hundreds of MiB of unused geometry. The inspected older pack is 1,328,305,212 bytes; the candidate is 509,231,836 bytes, but source revisions differ, so this is not an exact same-build size benchmark.

3. **Successful smoke runs retain a complete duplicate player.** (`tools/check_windows_export.py:21`)
   - **What this is:** The checker copies the release into a fresh player folder to prove independence from developer tools.
   - **Problem:** It writes checks.json but never removes the successful player copy. The four copies already approved and removed totaled 5.67 GiB; other copies remain.
   - **Fix:** After a successful check, remove only its generated player directory and retain logs/images/checks.json. Keep failed copies only when needed for diagnosis; preserve an explicit option when a player copy is requested.
   - **If we skip it:** Commercial verification repeatedly recreates the same disk bloat. Do not remove the .NET DLLs from inside a player package: the self-contained package needs them.

4. **Normal development play can regenerate research recordings.** (`campaign/commander/match.gd:243`, `campaign/commander/recorder.gd:10`)
   - **What this is:** Recording defaults on outside the commercial feature flag; commercial exports correctly disable it.
   - **Problem:** Cleaning `data/matches/` does not stop new editor/development sessions from creating data again.
   - **Fix:** Make recording opt-in for normal commercial development, while explicit research entry points still request it. Preserve the recorder contract used by commanders/replays rather than deleting its preloaded script.
   - **If we skip it:** The workspace grows again after cleanup. This is a development-storage issue, not evidence that the shipped commercial game requires old recordings.

5. **Research deletion needs a development dependency boundary.** (`campaign/commander/live_commander.gd:20`, `campaign/commander/live_classifier.gd:21`)
   - **What this is:** The commercial feature returns no classifier, but ordinary source-tree play still constructs the adapter.
   - **Problem:** Removing the adapter script itself breaks that constructor; removing its environment/models disables development model identification. `match.gd`, recorder and orders also participate in the scripted commercial commander through inheritance/preloads.
   - **Fix:** Offload bulky research output first; keep runtime commander scripts. If the remaining research adapter is retired, change the guarded factory and dependent UI deliberately, then verify normal source-tree play and the commercial export.
   - **If we skip it:** A commercial executable may still work while editing/launching the project fails. Do not equate a research-looking folder or filename with unused code.

6. **The test run can be smaller without discarding gameplay coverage.** (`tools/run_regression.py:399`)
   - **What this is:** There are 249 suites: 213 default non-soak suites and 36 soak suites. Source is about 2.51 MiB; deleting tests is not a useful disk-space measure.
   - **Problem:** 164 suites directly load the normal world; generic save-version guards repeat across domains, and some multi-minute simulations remain in the default selection. Six suites reference the development review world, but some also test shared commander contracts and must not simply be dropped.
   - **Fix:** Consolidate duplicate generic version guards into the existing save suite; retain each domain's state restoration assertions. Separate research-only checks and move long match progression to soak; the exact candidate map and acceptance checks are in [test reduction assessment](test-reduction-assessment-20261213.md).
   - **If we skip it:** Routine work continues to pay for broad startup/simulation coverage even when a focused check suffices. Changing selection is not permission to delete unique assertions.

## Nice to have

7. **Archive verification left local duplicate bundles and indexes.** (`outputs/preservation-drive-20261213*/`)
   - **What this is:** Local archive/validation directories total about 3.25 GiB, including large generated Git-bundle copies and a plain SQLite index.
   - **Problem:** The full archive is already verified online, and current Git history remains in `.git`; keeping every local transport/validation copy wastes space.
   - **Fix:** Retain small routing, completion, checksum, restoration and audit records. Offload generated bundle/index/restored-sample copies only after confirming the corresponding remote recovery path.
   - **If we skip it:** Several GiB stay duplicated locally. Do not remove the private upload credential folder as part of a generic directory sweep.

8. **Git has about 659 MiB of temporary-object garbage.** (`.git/objects/{94,bf}/tmp_obj_*`)
   - **What this is:** `git count-objects -v` reports three old temporary files and many loose objects. `git fsck --full --no-dangling` passed.
   - **Problem:** Temporary object files and loose history increase disk use; deleting `.git` would also destroy local history and branches.
   - **Fix:** With Git idle and a current history backup, remove only verified stale temporary garbage or run normal repository maintenance. Do not rewrite/prune history as part of this assessment.
   - **If we skip it:** The temporary files remain, but they are not game runtime requirements. Any further pack/compression savings are unmeasured.

## Storage decision map

These are logical sizes from the pre-check inventory, not guaranteed physical space recovered. Rows are disjoint except the explicitly marked asset sub-selection. Fresh assessment artifacts and subsequent live changes are additional.

| Scope | Size | Decision and gate |
| --- | ---: | --- |
| Noncommercial output/research candidates, excluding the selected paper files and retained release | **83.25 GiB** | Best bulk-offload opportunity. Includes old builds, copied projects, recordings, research environments, predictions and checkpoints. Check changed/new rows and active helpers before removing anything. |
| Local preservation/validation copies | **3.25 GiB** | Retain small recovery/audit records; offload bulky generated copies. |
| `.godot/` | **1.59 GiB** | Rebuildable cache. Close editor/game first; rebuild C# and reimport before source-tree play. Not a zero-interruption deletion while tools are open. |
| Root `.venv/` | **0.97 GiB** | Replace with a small game-tool environment after research checks are separated. Keep access to the installed base Python needed by build/test tools. |
| `datasets/` | **0.26 GiB** | Git LFS pointer found; verify remote object recovery or archive separately before offload. |
| Raw tree authoring sources, a subset of retained/review assets | **1.49 GiB** | Four `.bin` + raw `.gltf`/import sidecars. Keep the textures, eight reduced meshes and provenance; archive supports recovery. Editor/reimport and authoring rebuild gates apply. |
| `.git/` | **3.43 GiB** | Keep history. Only verified temporary garbage/normal maintenance is a cleanup candidate. |
| Existing verified release | **1.42 GiB** | Keep whole until a new distributable passes packaging/notices/game checks; the trimmed candidate is an assessment artifact. |
| Paper-only proposal | **5.74 MiB** | Keep the 61 hash-verified files in `paper-retention-manifest.json`. No checkpoints, raw data, environments or source required by this local paper-only selection. |
| Tests | **2.51 MiB** | Keep commercial confidence; reduce repetition and routine runtime rather than chasing negligible disk savings. |

Keep commercial source/configuration, balance workbook, runtime models/textures, terrain/map binaries, `.uid` and import settings, required Terrain3D binaries and all notices. In particular, `prototype3d/` supplies live building, aircraft, drone, fog and projectile visuals. `csharp/TerrainKernel.cs` and `CombatKernel.cs` are active kernels; their parity checks are not redundant just because equivalent rules exist in GDScript.

## Small paper retention

The proposed copy is `outputs/comprehensive-assessment-20261213/paper-retention/`; each file preserves its original relative path. Its manifest contains source/copy SHA-256 and size, with a 5 MiB individual-file ceiling. No manuscript DOCX/LaTeX file was identified in the inspected project; the retained paper material consists of existing final figures/captions/reports, not a newly authored manuscript.

The selection deliberately excludes December 12 noisy E2 figures and the December 13 stale-caption draft. The correct deterministic interpretation is recorded in the retained frozen-primary report. It cannot retrain models or regenerate all analyses by itself: restore those sources/data from Drive if needed. Large model/data files are not required to read or use the retained figures and final summaries.

## External review and code findings

Downloaded **gdtoolkit 4.8.0** and **Ruff 0.17.7** were executed locally; no project code was uploaded. gdtoolkit parsed 414 files and flagged two more; **both flagged files passed native Godot `--check-only`**, so those are analyzer limitations, not game parser defects. Ruff returned 49 flags: 20 unused-import warnings, 24 loop-variable closure warnings, and five redefinition/undefined-name/useless-expression flags in the historical original neural practice script. Reviewed closure examples are called synchronously inside their loops, not delayed callbacks; do not blindly apply automated fixes.

The historical teaching script contains undefined `LogisticRegression`, `Y_train` and a trailing `impo`; it is not a commercial entry point. The 471-file source metric pass found no exact function-body duplicates of at least ten noncomment lines. This does not rule out semantic overlap. Large files alone are not evidence their contents can be deleted.

The connected old remote resolves to the **public** `ArthursDent/CPSC-1710-Classifier-Phase1` repository. The user's private-only requirement was respected. A **466-file / 5.21 MiB code-only payload**, manual private workflow and publication checklist are prepared at `outputs/comprehensive-assessment-20261213/private-review-setup/`; nothing has been published or run online. It excludes assets, binaries, recordings, datasets, checkpoints, environments, Git history and credentials. The proposed new private repository is `modern-rts-private-code-audit`, subject to approval.

The prepared hosted job runs GDScript/Python analyzers and a C# build. It cannot run the native game without intentionally omitted assets. CodeQL can cover C#/Python but not GDScript; it is not enabled and private entitlement has not been assumed. This is a prepared static-review setup, not a completed independent hosted AI review.

Online sources used: [Godot export behavior](https://docs.godotengine.org/en/stable/tutorials/export/exporting_projects.html), [Godot cache/version-control guidance](https://docs.godotengine.org/en/stable/tutorials/best_practices/version_control_systems.html), [external GDScript toolkit](https://github.com/Scony/godot-gdscript-toolkit), [CodeQL supported languages](https://codeql.github.com/docs/codeql-overview/supported-languages-and-frameworks/).

## Verification and next action

Evidence is under `outputs/comprehensive-assessment-20261213/`: [compressed per-file deletion review](../outputs/comprehensive-assessment-20261213/deletion-review.csv.gz), [folder decisions](../outputs/comprehensive-assessment-20261213/deletion-policy-summary.json), [paper index](../outputs/comprehensive-assessment-20261213/PAPER-INDEX.md), [private review proposal](../outputs/comprehensive-assessment-20261213/private-review-setup/README.md), resource references, code metrics, changed-file hash checks, parser/linter results, Git health and export verification. **213/213 non-soak suites passed in 1,370.9 s / 22m51s**, with no changes to the checked source files during the run. C# build passed with zero warnings/errors; the trimmed export passed the normal startup/skirmish check. Generated staging, candidate player and test profiles were removed after retaining logs/hashes. The large generated CSV reports were losslessly compressed and checked; original game/build folders were not altered.

Next: approve a concrete first bulk-removal manifest after retaining the small paper bundle and resolving its changed/new-file gates; implement and verify the raw-tree export exclusion as a separate playable change. The private review payload is separately ready for publication approval. No broader deletion, production-code edit or external publication is authorized by this assessment itself.

Verdict: the largest proven reduction is unused export geometry plus archived generated/research copies. Preserve commercial dependencies and target the concrete packaging/test overlaps above.

Lean: at least 30 repeated test-guard lines are candidates for consolidation; zero production dependencies have been proven removable. Storage reductions are much larger than source-code reductions.

Not checked: every function line-by-line, full soak matches, multiplayer, interactive play/visual equivalence, fresh FPS profiling, remote LFS recovery, or an independent hosted AI review. The standalone candidate ran headlessly for 60 simulated seconds; that is not a performance or release-readiness claim.

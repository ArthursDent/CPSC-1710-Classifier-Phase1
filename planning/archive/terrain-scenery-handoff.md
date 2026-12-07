# Terrain scenery integration record

**Historical handoff, 2026-11-22.** This records that scenery integration slice only; its verification and save version **47** are not the current project state. The latest terrain/scenery changes and current review are tracked in [M1.md](../M1.md). River and bridge remain staged for a future map, per the user's instruction. The parallel agent finished the formations deck and committed it through `f5dea97`; this integration preserved those rules and UI. Terrain3D, current river polygons/passability, roads, units, economy, and workbook data were unchanged in that slice.

## Integrated into the normal world

- Twenty-four natural scenery variants: four conifers, four broadleaf trees, two shrubs, two grass clumps, four boulders, four ridge outcrops and four cliff pieces. Source/export files are under `art_source/terrain` and `assets/models/terrain`.
- `world/scenery_assets.gd` caches imported near/far pairs and shared material roles. Both flora LODs use the same near height/root reference. Vertex tints are enabled explicitly; matte scenery uses Lambert diffuse and disabled specular. Foliage uses alpha cutout, no blending or wind. Textures reuse existing ambientCG assets.
- `world/scenery.gd` retains exact seeded positions, count and RNG draw order. Normal scene: **8,118 woods trees, 624,193 cover tufts, 2,235 rocks**. Thirty-three of the 195 existing north-ridge outcrop sites now use cliff variants. Ridge/cliff bounds remain fully inside impassable mountain ground. Ordinary boulders no longer load the heavy scanned-rock meshes in normal play.
- Trees retain 380/3000 m near/outer ranges; rocks retain 700/5000 m. Cover uses imported near geometry to 180 m and its lighter counterpart to the existing 420 m cutoff. Everything remains chunked and instanced; cover and distant rocks retain no shadows.
- `world/world.gd` only gains an inspector art-comparison flag and passes it to the scenery builders. No gameplay flow or UI changes. The original procedural/scanned rendering remains available with `authored_scenery_enabled=false` for controlled comparisons. Transient scatter seed/state metadata supports a single-world benchmark and is not save state.

## Verification actually run

- **14 focused headless suites PASS:** authored_scenery, ridge_outcrops, world_terrain, world_selection, world_orders, world_save, world_minimap, strategic_pose, formation_set, formation_unlocks, formation_level2, flank_script, strategic_bombardment_script, trained_formation. Logs: `outputs/scenery-integration/test_*_final.log`. The earlier full regression was 141/141 on the other agent's pre-integration tree; the full suite was not repeated for this rendering-only slice.
- Rendered ridge test PASS, including all 195 outcrop/cliff placements and every bounds corner on mountain ground. Main-world tests confirm no river/bridge model is loaded or placed and existing rivers still block vehicles. Existing save/load replay and minimap tests pass.
- All **30 authored assets / 60 LOD meshes**, including the staged river kit and bridge, pass structural validation and isolated Godot import: seven shared textures, zero failures. The validator now verifies actual nonwhite vertex values, not merely the existence of a color layer.
- **Export correction:** the Blender exporter's default MATERIAL mode had emitted white COLOR_0 data despite the source's correct tints. All four builders now explicitly export their named color layer; regenerated GLBs and strengthened structural/import/main-world checks confirm the intended green canopy/stone/bridge colors. Earlier pre-correction screenshots/performance are not final evidence.
- Diff whitespace check passes. Inspected final woods, ridge and active-battle views. No native-input manual playtest or commit of unrelated workbook/experiment data.

## Final FPS comparison

GTX 1650, Godot 4.7.2 GL Compatibility, 1184x752, VSync off. One live Terrain3D throughout. Only the active scenery group is in the tree, so differences include active node count/culling. Replayed identical scatter seeds for both datasets; all other scene state stays fixed. Two balanced ABBA blocks per view (four phases per variant), 90 measured frames per phase after 30 warmup frames (360 samples per variant). GPU timing and primitive counts recorded.

| View | Median frame ms, before -> after | Reciprocal median FPS | Median GPU ms |
| --- | ---: | ---: | ---: |
| town | 5.035 -> 4.486 | 198.6 -> 222.9 | 4.328 -> 3.243 |
| woods | 6.153 -> 4.500 | 162.5 -> 222.2 | 6.041 -> 3.674 |
| ridge | 4.243 -> 4.047 | 235.7 -> 247.1 | 3.028 -> 2.269 |
| battle_zoom | 4.516 -> 4.502 | 221.4 -> 222.1 | 3.347 -> 2.970 |
| theatre | 5.024 -> 5.032 | 199.0 -> 198.7 | 2.346 -> 2.355 |
| active_battle | 34.528 -> 31.274 | 29.0 -> 32.0 | 6.583 -> 6.582 |

All six views pass the agreed **no >5% median frame-time regression** gate. Static views have simulation paused/fog off. Active battle has fog on, 16 added friendly and 16 hostile infantry/Technical formations plus the starting force, and advances the normal world physics entry point at fixed 1/60 steps. Each phase restores the same prepared save; resulting HP/position/reload hashes are identical across all eight phases. Active-battle p95 improved from 46.365 to 41.171 ms in this run. Absolute FPS and CPU tick times varied with system/power load; no simulation algorithm was optimized and these are bounded fixtures, not a guarantee for every large battle.

Final evidence: `outputs/scenery-integration/{results.json,performance.json,performance.log,profile.gd,summarize.py}`. Preview pairs: `planning/media/terrain/integrated-{town,woods,ridge,battle_zoom,theatre,active_battle}-{baseline,authored}.png`. Earlier run preserved as `performance-first.*`; it used the uncorrected exported colors and original specular material setup and is superseded.

## River/bridge hold

The user first chose a fixed usable bridge crossing, then explicitly cancelled placing either the river or bridge on this map. No crossing rules, water renderer, deck-height override, minimap marker, save bump or construction feature was added. `shared/bridge_crossing.gd` was briefly prepared but removed before integration; there are no changes to campaign/shared routing or passability.

The five river modules and bridge remain editable/exported assets only. River port checks pass for 22 LOD ports; bridge clearance checks pass in both LODs, including two Abrams at 1.65x fitting on a 14.4 m roadway with 1.86 m total margin. Source notes, manifests and preview renders live in their asset folders and `planning/media/terrain/library`. Future map integration needs separate crossing/routing/height/save decisions; do not place them here on a general continue request.

**Original next action at the time:** player review of that scenery's appearance and FPS in normal play. The current review is tracked in [M1.md](../M1.md). Keep river and bridge held for a future map; the formation playtest/tuning backlog is also tracked there.

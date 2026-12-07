# Staged Blender scenery library

Authored 2026-11-22 for Modern Drone RTS. **Status: trees, cover, boulders and cliffs are integrated into the normal world (2026-11-22). River and bridge assets remain staged for a future map.** The user's scope is scenery models only; Terrain3D remains the ground system.

Twenty assets here plus four earlier ridge outcrops in `../ridge_outcrops/` give 24 variants and 48 near/far meshes. Geometry is original. The six shared textures are existing ambientCG CC0 assets; provenance is in `assets/third_party/ambientcg/SOURCE.md`. No new texture images, downloads, purchases, animation or wind.

| Family | Variants | Near triangles each | Far triangles each | Surfaces per LOD |
| --- | ---: | ---: | ---: | ---: |
| Conifer | 4 | 276 | 64 | 2 |
| Broadleaf | 4 | 298 | 80 | 2 |
| Shrub | 2 | 144 | 40 | 1 |
| Grass clump | 2 | 24 | 8 | 1 |
| Boulder | 4 | 320 | 80 | 1 |
| Modular cliff | 4 | 220 | 76 | 1 |
| Ridge outcrop (separate folder) | 4 | 386 | 134 | 1 |

All GLBs together occupy 853,240 bytes, excluding the existing shared PNGs. Conifers and broadleaf trees use small opaque canopy cores sharing the trunk material, plus alpha-cutout photo cards. This preserves a full distant silhouette with two surfaces per tree. Cliff variants are straight wall, curved wall, buttress and leaning spur.

## Editable sources and previews

- `art_source/terrain/scenery_library.blend`: twenty assets, near meshes in each front row and far meshes behind them, plus a separate preview collection.
- `art_source/terrain/ridge_outcrops.blend`: four earlier ridge variants.
- `art_source/terrain/build_scenery_library.py`: deterministic builder/exporter. Set `__file__` when executing in Blender through MCP. Only its generated collection is rebuilt.
- `art_source/terrain/preview_scenery_library.py`: Blender Eevee family renders, saved to `planning/media/terrain/library/`.
- `manifest.json`: mesh names, source dimensions, materials, texture paths and exact budgets for every variant here.

GLBs reference the six existing PNGs through relative external image URIs. Embedded image payloads are removed to prevent one texture copy per variant. Preserve the repository directory structure when moving the GLBs. Alpha cards explicitly export glTF `MASK`, never alpha blending. Stone materials explicitly use `OPAQUE` because the existing stone PNG's alpha contains height data.

## Validation and integration requirements

`art_source/terrain/validate_scenery_library.py` validates GLB headers, buffers/accessors, finite positions, indices, triangle counts, UV/color attributes, two origin-aligned LOD nodes, external texture paths and foliage cutout settings. It copies only the assets and required PNGs to the ignored `outputs/scenery-review` project. That isolated Godot project imports all 24 variants without loading Terrain3D or modifying the live project's resources.

`art_source/terrain/check_scenery_import.gd` checks imported budgets, dimensions, material types, UV/color data, shared texture resources and alpha scissor. Final result: **24 models, 48 meshes, six shared textures, zero failures.** The initial exporter MATERIAL mode emitted white vertex colors; named-layer export now preserves the actual authored values. Godot leaves the extracted mesh-material vertex-color flag off for 60 surfaces in the combined library. The runtime material cache must explicitly set `vertex_color_use_as_albedo = true` so canopy colors and stone tints render correctly; the isolated test reports this requirement rather than silently changing the assets.

The completed scenery integration preserves the existing seeded instance positions, density, near/far cutoffs, chunking, visibility, shadows and Terrain3D height/picking. Normalize both LODs with the same near-mesh height/extent so switching distance does not rescale the asset. Share material resources by role across variants. Bounds, roads, passability and collision remain simulation-owned. Cliff/ridge placement must keep the entire silhouette within mountain ground.

The normal-world integration passed 14 focused suites and the six-view rendered performance gate. See `planning/archive/terrain-scenery-handoff.md` for measured results and limits. River and bridge placement remain deferred by the user.

**River addition:** five compatible near/far river modules are staged in `../river_kit/`; see its `SOURCE.md`. The combined library now contains 29 models / 58 meshes, totals 1,078,084 GLB bytes and shares seven existing PNGs. Combined isolated import checks pass with zero failures; the runtime material cache must enable vertex tint on 58 imported surfaces. The original twenty scenery assets described above are unchanged.

**Final export/import checkpoint:** all four builders explicitly select their named color layer, and structural/import checks reject white placeholder colors. Combined package: 30 assets / 60 meshes, 1,072,648 GLB bytes, seven shared textures, zero validation failures. Active scenery enables vertex tints and uses matte Lambert materials; rivers/bridge are not loaded into the current map.

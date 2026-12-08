# Visual Realism & Performance Plan (Godot .NET / C# + Art Pass)

Created 2026-12-08. Self-contained handoff plan for multi-session execution. Each slice is sized for one focused session with explicit file scope, prerequisites, and acceptance checks.

## 1. Goals & Constraints

- **Stay on Godot 4.7**, adopting **Godot .NET (C#)** selectively for CPU hot loops (hybrid GDScript + C# project).
- **Target hardware:** GTX 1650 (1184 x 752 baseline), targeting **≥ 60 FPS** (p95 ≤ 25 ms) in developed Combined Arms battles with no simulation slowdown (`1.00x` at 60 Hz).
- **Visual priority areas:**
  1. **Infantry:** realistic appearance (PBR art), smooth mocap animation, organic squad movement.
  2. **Gunfire:** high-impact ballistic tracers, muzzle flashes, and hit feedback.
  3. **Ground, trees, and mountains:** break up tiling/grid facets, fix distant tree geometry cost, add realistic lighting and aerial perspective.
- **External assets:** Prefer community/external assets wherever possible. **Approved paid budget: \$200 total** (supersedes the earlier "Free/CC0 assets only" rule in `planning/M1.md` for this plan). Record licenses and provenance under `assets/third_party/<pack>/SOURCE.md` and `LICENSE.txt`. **User buys/provides paid packs** — do not attempt automated purchases.
- **Working rules:**
  - Preserve gameplay parity (60 Hz rules, targeting/tie order, fog, RNG) on every performance slice.
  - Visual changes require inspected GTX 1650 rendered screenshots (close + strategic).
  - Run focused `python tools/run_regression.py <suites>` per slice; run full regression + soak at phase boundaries.
  - Keep saves development-only; none of these slices require a save-version bump unless noted.

## 2. Baseline Diagnosis (2026-12-08)

From `planning/M1.md` (GTX 1650, `gl_compatibility`, Combined Arms):
- **CPU-bound, not GPU-bound:** With simulation frozen, the scene renders at **100–130 FPS (~4.5 ms GPU)**. Live developed battles drop to **4–8 FPS** because `physics` takes **15.5–27 ms/tick** (triggering 8 catch-up ticks/frame) and `_sync_units` takes **24 ms/frame**.
- **One GPU hotspot:** `ApprovedWoodlandTrees` in `world/two_site_view.gd` renders **9.8M triangles (~11 ms/frame)** using a single tree variant (`Assets.tree(4).far`).
- **Lighting ceiling:** `world/world.gd::_build_environment` uses `TONE_MAPPER_LINEAR`, `AMBIENT_SOURCE_COLOR` (flat ambient), and no HDR Glow/Bloom.

## 3. Slice Tracker (Update In Place After Each Slice)

| Slice | Goal | Status | Owner Files | Key Metric / Check |
| :--- | :--- | :--- | :--- | :--- |
| **1A** | Godot 4.7 .NET setup + build/test parity | `done` 2026-12-08: 213 suites on .NET (212 in the full run, 1 fixed and rerun) | `project.godot`, `*.csproj`, `tools/run_regression.py` | 213/213 regression passes on Godot .NET binary; `addons/terrain_3d` loads cleanly |
| **1B** | C# Terrain height & LOS kernel | `done` 2026-12-08: sight rays ~9-11x faster; single `height_at` calls only 2.3-3.5x (call overhead); state/RNG/shot hashes identical over 200 s; some heights differ by ≤ 3e-14 m (different maths library); no batch API | `shared/two_site_map.gd`, `campaign/battlefield.gd`, `csharp/TerrainKernel.cs` | Zero state/RNG/height diff vs GDScript; `clear_sight` + `height_at` ≥ 5x faster |
| **1C** | C# Combat & observation solver | `partial` 2026-12-08: only the observer shortlist is in C# (~0.3 of ~13.7 ms/tick; identical state hashes over 200 s). The ≤ 6 ms target is **not met** and a combat kernel cannot meet it: target and sight work is only ~2 ms of the tick | `campaign/forces_core.gd`, `csharp/CombatKernel.cs` | Zero state/RNG/shot diff; developed `physics` ≤ 6 ms/tick |
| **1D** | C# MultiMesh buffer packer | `partial` 2026-12-08: underlay discs draped in C# (0.125 -> 0.035 ms per rebuild; `_sync_units` close view 15.6 -> 12.3 ms opening, 7.9 -> 7.2 developed). No MultiMesh packer: the buffer writes are only 0.06-0.10 ms. The ≤ 4 ms target is **not met** | `world/infantry_crowd.gd`, `world/unit_underlay.gd`, `csharp/CrowdPacker.cs` | `_sync_units` ≤ 4 ms/frame; visual parity screenshot |
| **1F** | Unit posing cost (added 2026-12-08, before 1E) | `pending` | `world/world.gd`, `prototype3d/*_visual.gd` | Profile inside `_pose`, drones first; close-view `_sync_units` down from 12.3 ms (opening) / 7.2 ms (developed), same screenshots |
| **1E** | ACES tonemapping, Sky IBL, HDR Bloom & renderer check | `pending` | `world/world.gd`, `project.godot` | A/B benchmark `gl_compatibility` vs `mobile` vs `forward_plus` on GTX 1650; GPU ≤ 10 ms |
| **2A** | MultiMesh HDR ballistic tracers & muzzle flashes | `pending` | `prototype3d/projectile_visuals.gd`, `world/tracer.gdshader`, `csharp/TracerPacker.cs` | ≤ 2 draw calls for gunfire; inspected close + strategic combat screenshots |
| **2B** | Flipbook muzzle/impact VFX & heavy weapon flash lights | `pending` | `prototype3d/projectile_visuals.gd`, `world/shell_visual.gd`, `assets/third_party/` | Inspected close combat + artillery screenshots; no FPS regression |
| **3A** | Smooth VAT infantry shader (blending + 2-bone + PBR atlas) | `pending` | `world/infantry_crowd.gd`, `world/infantry_crowd.gdshader` | Smooth clip cross-fades, zero snapping; GPU cost delta measured |
| **3B** | Mocap animation set + realistic PBR soldier models | `pending` | `assets/models/infantry/`, `prototype3d/rifle_visual.gd`, `world/infantry_crowd.gd` | Retargeted mocap clips (jog/sprint/crouch/prone/fire/death) + PBR soldiers inspected close-up |
| **3C** | Organic squad movement, cover kneel & fallen casualties | `pending` | `prototype3d/rifle_visual.gd`, `world/world.gd` | Speed-matched stride (no foot slide), per-soldier jitter, brief fallen bodies |
| **4A** | Octahedral Impostor tree LODs + multi-species + AO discs | `pending` | `world/two_site_view.gd`, `world/scenery.gd`, `world/foliage.gdshader`, `addons/` | Woodland triangles 9.8M → < 200k at strategic zoom; 3–4 species + hemispherical normals |
| **4B** | Triplanar mountain/ground shader + macro noise + decals | `pending` | `world/two_site_view.gd`, `world/rock.gdshader`, `world/terrain/surfaces.tres` | No slope UV stretching, no strategic tiling, crater decals, aerial haze; inspected screenshots |
| **4C** | *(Optional)* Fronts/Two-Site Terrain3D unification | `pending` | `world/two_site_view.gd`, `world/world.gd`, `tools/bake_world_terrain.gd` | Eliminates 20 m static grid facets; picking/height parity tests pass |

---

## 4. Detailed Slice Specifications

### Phase 1 — Performance Foundation (Godot C# / .NET + Lighting)

#### Slice 1A: Godot 4.7 .NET / C# Toolchain Integration
- **Goal:** Switch the runtime/test toolchain to Godot 4.7 `.NET` (Mono) without porting gameplay scripts yet.
- **Steps:**
  1. Verify `.NET 8/9 SDK` and Godot 4.7 `.NET` binary paths; update `tools/run_regression.py` and `Play*.cmd` if the binary path changes.
  2. Create a minimal `.csproj` + one smoke-test C# node (`csharp/RuntimeCheck.cs`) callable from GDScript.
  3. Confirm `addons/terrain_3d` GDExtension loads without errors in headless and rendered modes.
- **Acceptance:** Full regression (`213/213`) passes under Godot 4.7 `.NET`; rendered Combined Arms launches cleanly.

#### Slice 1B: C# Terrain Height & LOS Kernel
- **Goal:** Eliminate GDScript math overhead in `height_at`, `_grid_sample`, and `clear_sight`.
- **Architecture:** Pass map geometry/height grid arrays into `TerrainKernel.cs` once per `Map.generation`. Expose batch methods (`BatchClearSight(PackedVector2Array pairs, ...)` and `HeightAt`) so GDScript crosses the interop boundary once per pass, not per ray step.
- **Acceptance:** Exact parity on all existing terrain/visibility tests (`test_two_site_rules`, `test_visibility_range`, `test_hills`, `test_terrain_seed`) plus 16 alternating old/new opening & 180 s save samples with identical state/RNG/shot hashes.

#### Slice 1C: C# Combat & Observation Spatial Solver
- **Goal:** Drop developed `physics` from 15.5–27 ms/tick to **≤ 6 ms/tick**.
- **Architecture:** Flatten unit positions, faction, HP, range, weapon cooldowns, and visibility bitmasks into `Packed*Array` buffers once per tick, run spatial target/observation resolution in `CombatKernel.cs`, and apply results back in `campaign/forces_core.gd`. Keep all tie-breaking order and RNG draws identical.
- **Acceptance:** Zero full-state/RNG/shot differences vs GDScript on opening & 180 s saves; focused combat/replay suites pass; developed tick ≤ 6 ms.

#### Slice 1D: C# MultiMesh Buffer Packing
- **Goal:** Drop `_sync_units` from 24 ms/frame to **≤ 4 ms/frame**.
- **Scope:** Move per-frame `PackedFloat32Array` transform/color/custom buffer packing in `world/infantry_crowd.gd` and height-draping in `world/unit_underlay.gd` into C#.
- **Acceptance:** Combined Arms close-army `_sync_units` ≤ 4 ms/frame; inspected screenshots show identical unit placement and terrain draping.

#### Slice 1F: Unit Posing Cost (do before 1E)
- **Goal:** Cut `_pose`, the largest part of `_sync_units` after 1D (6.8 of 12.3 ms in the opening 420 m view: infantry 1.5, ISR drones 1.2, FPV drones 1.2, armored cars 1.0, technicals 0.7).
- **Steps:** time the parts of `_pose` per unit type, then remove the largest repeated work, drones first. About 5.5 ms of `_sync_units` is outside `_pose`, so this alone does not reach 4 ms.
- **Acceptance:** measured before/after on `outputs/slice1d-20261208/views.gd` (opening and developed), matching screenshots, zero simulation changes, focused view tests pass.

#### Slice 1E: Global Lighting, ACES Tonemapping, HDR Glow & Renderer Benchmark
- **Goal:** Unlock realistic contrast, aerial perspective, and HDR bloom needed for Phase 2–4.
- **Steps:**
  1. In `world/world.gd::_build_environment`: change `tonemap_mode` to `TONE_MAPPER_ACES` (or `AgX`), enable `glow_enabled = true` (subtle bloom threshold > 1.0), and switch `ambient_light_source` to `AMBIENT_SOURCE_SKY`.
  2. Rebalance sun energy (`DirectionalLight3D`), sky colors, and fog scatter so whites don't clip and shadows retain cool sky fill.
  3. Benchmark `gl_compatibility` vs `mobile` vs `forward_plus` on GTX 1650 (opening + developed, strategic + close). Pick the renderer that hits ≥ 60 FPS with GPU ≤ 10 ms.
- **Acceptance:** Paired benchmark JSON + inspected before/after screenshots across Theatre and Fronts.

---

### Phase 2 — Gunfire & Tracers

#### Slice 2A: MultiMesh HDR Ballistic Tracers
- **Goal:** Replace up to 900 individual `MeshInstance3D` quad nodes in `prototype3d/projectile_visuals.gd` with a pooled MultiMesh tracer renderer that reads with realistic ballistic punch.
- **Steps:**
  1. Build `world/tracer.gdshader`: tapered needle profile (white-hot HDR core `> 3.0`, colored outer halo, soft trailing fade, minimum screen-space width clamp so tracers stay readable from 200 m to 2,000 m).
  2. Render all active tracers in one `MultiMeshInstance3D` (packed in `TracerPacker.cs`).
  3. Tune visual speed to **220–320 m/s** with velocity-proportional streak length, realistic 3–5 round burst cadence, and slight muzzle dispersion.
- **Acceptance:** Gunfire adds ≤ 2 draw calls during heavy battles; inspected close (400 m) and strategic (1,500 m) combat screenshots show crisp, glowing ballistic streaks.

#### Slice 2B: Flipbook Muzzle Flashes, Impact Dust & Heavy Weapon Lighting
- **Goal:** Replace static Kenney sprites (`muzzle_02.png`, `dirt_02.png`, `smoke_04.png`) with animated flipbook VFX and heavy-weapon light flashes.
- **Assets:** JangaFX EmberGen CC0 flipbooks (free) + paid Military Gunfire/Explosion flipbook pack (see Section 5).
- **Steps:**
  1. Add UV-sheet flipbook shader for muzzle flashes, impact dirt kicks, and artillery/drone smoke plumes in `prototype3d/projectile_visuals.gd` and `world/shell_visual.gd`.
  2. Add a small pool (4–8) of brief `OmniLight3D` flashes for tank/artillery/explosion impacts + ricochet spark streaks on armor/rock hits.
- **Acceptance:** Inspected close combat & artillery barrage screenshots; `test_world_combat` and `test_world_armor_artillery` pass.

---

### Phase 3 — Infantry Visuals (Art, Animation & Movement)

#### Slice 3A: Upgraded VAT Crowd Shader
- **Goal:** Eliminate 24 fps snapping, hard clip cuts, and flat vertex-colored plastic look in `world/infantry_crowd.gd` / `world/infantry_crowd.gdshader`.
- **Steps:**
  1. Pass `curr_row`, `prev_row`, `blend`, and `frame_frac` in `INSTANCE_CUSTOM` to interpolate between frames and cross-fade between clips (`idle` ↔ `run` ↔ `fire` ↔ `prone`).
  2. Upgrade vertex skinning from 1-bone rigid to **2-bone linear blend** (`UV` / `CUSTOM1`).
  3. Replace procedural noise camo + `ROUGHNESS = 0.95` with a **PBR texture atlas** (albedo, normal, ORM) + team-color mask channel.
- **Acceptance:** Smooth transitions verified in close-up video/sequence screenshots; crowd render stays ≤ 1.5 ms GPU for 500+ soldiers.

#### Slice 3B: Mocap Animation Library & Realistic PBR Soldier Models
- **Prerequisites:** User supplies purchased soldier PBR pack and Kubold Rifle Animset Pro (plus Mixamo filler clips).
- **Steps:**
  1. Retarget mocap clips in Blender onto one shared humanoid rig: `idle_rifle`, `walk_tactical`, `run_rifle`, `sprint`, `crouch_idle`, `crouch_fire`, `fire_rifle`, `prone_deploy/aim/fire/up`, `reload`, `throw_rifle`, `death_a`, `death_b`, `para_descent/land`, `rope_slide`.
  2. Normalize soldier loadouts (rifleman, armored, ghillie sniper, SF, heavy launcher, operator) onto the shared PBR atlas (≤ 2.5k tris LOD0, ≤ 1k tris LOD1) and re-bake `InfantryCrowd` pose texture.
- **Acceptance:** All existing infantry roles/equipment render cleanly in close-up roster & combat screenshots; `test_world_combat` and roster render assertions pass.

#### Slice 3C: Organic Squad Movement & Casualties
- **Goal:** Make infantry squads look like living fireteams instead of synchronized chess pieces.
- **Steps:**
  1. In `prototype3d/rifle_visual.gd`: scale run/walk clip playback rate to actual world velocity (no foot sliding).
  2. Add per-soldier deterministic phase offset, slight speed/spacing jitter, and aim-direction torso/facing alignment toward active targets.
  3. Trigger `crouch_idle`/`crouch_fire` when stationary in woods/cover, and play `death_a`/`death_b` leaving fallen bodies for 8–12 s before fading out.
- **Acceptance:** Inspected close-up moving, woodland-cover, and casualty screenshots; zero simulation state changes.

---

### Phase 4 — Ground, Trees & Mountains

#### Slice 4A: Octahedral Impostor Trees, Multi-Species & Grounding
- **Goal:** Cut `ApprovedWoodlandTrees` from **9.8M triangles (~11 ms)** to **< 200k triangles (< 2 ms)** while making forests look denser and more realistic.
- **Steps:**
  1. Install free Godot 4 **Octahedral Impostor LOD** plugin (`hdrsniped/octahedral-impostor-lod-godot`) and bake impostor cards for 4 cohesive tree species (2–3 conifers + 1–2 broadleafs from Poly Haven CC0 / purchased tree pack).
  2. Update `world/two_site_view.gd::_build_trees` to use all 4 species with 3-tier LOD: near mesh (< 350 m), far mesh (350–750 m), octahedral impostor (> 750 m).
  3. Upgrade `world/foliage.gdshader`: replace flat `NORMAL = vec3(0,1,0)` with **hemispherical canopy normals** for 3D sun/shade volume, add subtle vertex wind sway, and add **baked ground-contact AO shadow discs** beneath trunks.
- **Acceptance:** Strategic GPU time drops sharply (measure before/after draw calls & tris); inspected close + strategic woodland screenshots.

#### Slice 4B: Triplanar Mountain/Ground Shader, Macro Variation & Decals
- **Goal:** Remove ground tiling at strategic zoom, fix stretched rock textures on mountain/ravine walls, and ground combat with scorch/crater marks.
- **Steps:**
  1. Upgrade `GROUND_SHADER` in `world/two_site_view.gd` (and `world/terrain/surfaces.tres` for Theatre):
     - Add **low-frequency macro-noise tinting** to break up tiling at 400–2,500 m.
     - Replace manual sun dot-product with real PBR `NORMAL_MAP` + roughness variation (damp ravines, dry roads, scree).
     - Add **triplanar rock projection** on steep slopes (`steep > 0.35`) + elevation-driven scree/alpine lichen blending.
  2. Place high-detail cliff skirt assemblies (Poly Haven / purchased cliff kit) along steep ridge breaks to mask 20 m terrain facets.
  3. Add pooled ground **Decal** projection for artillery/mortar/drone craters and scorch marks.
- **Acceptance:** Inspected Theatre and Fronts close + strategic mountain/hill/crater screenshots; terrain/scenery tests pass.

#### Slice 4C *(Optional)*: Unify Fronts/Two-Site onto Terrain3D
- **Goal:** Replace the 20 m static grid in `world/two_site_view.gd` with `Terrain3D` clipmap LODs (matching Theatre) if ridge silhouettes still look faceted after 4B.
- **Acceptance:** Exact `height_at` / `screen_to_ground` parity (`test_two_site_rules`, `test_two_site_fronts`, `test_world_terrain`).

---

## 5. External Asset & Plugin Budget (\$200 Cap)

**Purchase gate:** Confirm exact marketplace listings with the user before purchasing. Do not commit raw paid source files to public repos; track provenance in `assets/third_party/<name>/SOURCE.md`.

| Category | Recommended Asset / Plugin | Source | Est. Cost | Used In |
| :--- | :--- | :--- | :---: | :--- |
| **Infantry Mocap** | Kubold **Rifle Animset Pro** (FBX → Blender → GLB) + **Mixamo** (free filler clips) | Unity Asset Store / Fab | **\$50** *(~25 on sale)* | Slice 3B |
| **Infantry Models** | PBR Modern Military / Tactical Soldiers Pack (~1.5k–3k tris, rigged humanoid + weapons) | Fab / CGTrader / Sketchfab | **\$45** | Slice 3B |
| **Gunfire / Impact VFX** | **JangaFX EmberGen CC0 Flipbooks** (free) + Military Gunfire & Explosion Flipbook Pack | JangaFX / Fab / itch.io | **\$25** | Slice 2A–2B |
| **Trees & LOD Plugin** | Realistic Conifer & Broadleaf RTS Tree Pack + **Octahedral Impostor LOD** (free MIT) | Fab / Poly Haven / Godot Asset Library | **\$35** | Slice 4A |
| **Cliffs & Ground PBR** | Alpine Cliff / Scree Megapack + **Poly Haven / ambientCG** (free CC0) | Fab / Poly Haven | **\$30** | Slice 4B |
| **Contingency Reserve** | Extra weapon/soldier variants or impact audio/SFX polish | — | **\$15** | Any |
| **Total** | | | **\$200** | |

---

## 6. Session Handoff Protocol

1. Pick the next `pending` slice in Section 3 (respecting phase dependencies: `1A → 1B/1C/1D → 1F → 1E → 2A/4A → 2B/3A–3C/4B`).
2. Mark the slice `in_progress` in Section 3 before editing.
3. Run the slice's acceptance check (tests + paired benchmark or inspected GTX 1650 screenshots saved under `outputs/<slice-name>-<date>/`).
4. Mark the slice `done` in Section 3 with measured numbers, and add a 1-line status update to `planning/M1.md`.

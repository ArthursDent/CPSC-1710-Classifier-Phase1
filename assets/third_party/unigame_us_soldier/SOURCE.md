# US Soldier | Modular Low-Poly Military Character

- **Author:** UNIGAME STUDIO
- **Source:** [Unity Asset Store #295824](https://assetstore.unity.com/packages/3d/characters/us-soldier-modular-low-poly-military-character-295824), UNIGAME STUDIO (`US_Soldier.blend`, `US_Soldier.fbx`). Earlier Superhive reference is historical, not evidence of a separate purchase.
- **License:** Commercial paid asset (Standard Single Entity License). Raw `.blend` / `.fbx` source files are kept outside git (`outputs/us_soldier_staging/`).
- **Order / Invoice #:** IN010004044127 (user supplied in response to the Unity order question; mapping corrected 2026-12-11). This is the infantry purchase, not Military_pack vehicles (IN010004044304).
- **Evidence status:** User-attested Unity purchase and exact listing verified by the principal on 2026-12-12: Standard Unity Asset Store EULA, Single Entity. Commercial embedded-game use cleared on this evidence, subject to those terms. Purchase date remains unknown informational metadata; no additional private receipt inspection is required. See `planning/commercial-license-audit.md`.
- **Build pipeline:** `art_source/infantry/us_soldier_build.py` poses the modular meshes to the CC0 `toolbench_squad/figure.glb` I-pose rig, decimates each variant to ≤ 2,500 tris, remaps top-2 bone weights onto the 21-bone rig, and exports `assets/models/infantry/{rifleman,rifleman_armour,sf_operator,ghillie_sniper}.glb` for `world/infantry_crowd.gd`.

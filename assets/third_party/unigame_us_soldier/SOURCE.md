# US Soldier | Modular Low-Poly Military Character

- **Author:** UNIGAME STUDIO
- **Source:** Unity Asset Store (`#295824`) / Superhive (`US_Soldier.blend`, `US_Soldier.fbx`)
- **License:** Commercial paid asset (Standard Single Entity License). Raw `.blend` / `.fbx` source files are kept outside git (`outputs/us_soldier_staging/`).
- **Build pipeline:** `art_source/infantry/us_soldier_build.py` poses the modular meshes to the CC0 `toolbench_squad/figure.glb` I-pose rig, decimates each variant to ≤ 2,500 tris, remaps top-2 bone weights onto the 21-bone rig, and exports `assets/models/infantry/{rifleman,rifleman_armour,sf_operator,ghillie_sniper}.glb` for `world/infantry_crowd.gd`.

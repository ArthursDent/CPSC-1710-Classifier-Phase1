"""Active Drone Defense roof turret (tech-tree-art.md #18), headless:
    blender -b --python art_source/vehicles/drone_defense_turret_build.py

A compact remote weapon station: base ring, yawing yoke with a small search-radar panel, and an elevating cradle with a
machine gun, EO/IR sensor and ammo box. Model frame: front -Y, base on Z=0. Pivots DD_Yaw (about Z), DD_Pitch (about
X) and DD_Muzzle; world/drone_defense_turret.gd mounts it on vehicle roofs and aims it. Plain kit colours, no texture.
"""
import bpy
from pathlib import Path
B = Path(__file__).resolve().parents[2].as_posix() + "/"
exec(open(B + "art_source/pipeline/model_kit.py").read())

bpy.ops.wm.read_homefile(use_empty=True)
root = kit_begin("DroneDefense", "DD")
mat("Body", (0.085, 0.095, 0.055, 1))   # linear olive drab, matching the pack trucks' darker camo base
mat("Grey", (0.05, 0.055, 0.05, 1))

cyl("DD_Ring", 0.25, 0.06, (0, 0, 0.03), "Z", "Dark", root, segs=14)
cyl("DD_Base", 0.21, 0.07, (0, 0, 0.095), "Z", "Body", root, segs=14)
yaw = empty("DD_Yaw", (0, 0, 0.13), root)
box("DD_Yoke", (0.36, 0.3, 0.08), (0, 0.02, 0.04), "Body", yaw)
for side in (-1, 1):
    box(f"DD_Cheek{'LR'[side > 0]}", (0.05, 0.22, 0.26), (side * 0.17, 0.0, 0.2), "Body", yaw, taper=(1.0, 0.8))
# Small counter-UAS search radar on the rear of the yoke, tipped up.
box("DD_RadarMast", (0.05, 0.05, 0.16), (0, 0.17, 0.14), "Dark", yaw)
box("DD_Radar", (0.3, 0.035, 0.2), (0, 0.19, 0.3), "Grey", yaw, rot=(0.3, 0, 0))

pitch = empty("DD_Pitch", (0, 0, 0.24), yaw)
box("DD_Receiver", (0.12, 0.36, 0.12), (0, -0.04, 0), "Dark", pitch)
cyl("DD_Barrel", 0.018, 0.42, (0, -0.42, 0.01), "Y", "Dark", pitch, segs=8)
cyl("DD_Shroud", 0.03, 0.12, (0, -0.27, 0.01), "Y", "Dark", pitch, segs=8)
box("DD_Ammo", (0.1, 0.18, 0.14), (-0.12, 0.0, -0.01), "Body", pitch)
box("DD_Sensor", (0.1, 0.16, 0.11), (0.115, -0.08, 0.03), "Body", pitch)
box("DD_SensorGlass", (0.08, 0.01, 0.08), (0.115, -0.165, 0.03), "Glass", pitch)
empty("DD_Muzzle", (0, -0.63, 0.01), pitch)

# One mesh per pivot (base, yoke, cradle) so each mounted turret costs few draw calls.
for pivot, name in ((root, "DD_Base"), (yaw, "DD_Yoke"), (pitch, "DD_Receiver")):
    parts = [o for o in pivot.children if o.type == 'MESH']
    bpy.ops.object.select_all(action='DESELECT')
    for o in parts:
        o.select_set(True)
    bpy.context.view_layer.objects.active = bpy.data.objects[name]
    bpy.ops.object.join()

bpy.ops.export_scene.gltf(filepath=B + "assets/models/vehicles/drone_defense_turret.glb", export_format='GLB',
                          export_yup=True, export_apply=True)
print("BUILT drone_defense_turret", stats())

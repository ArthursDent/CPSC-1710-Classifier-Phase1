# Aircraft & Helicopter tech-tree upgrade kits, 2026-12-06.
# Three self-contained GLBs matching model_kit.py conventions (metres, front -Y, ground Z=0):
#   1. f18_payload.glb : Jet Payload (+2 bombs) — twin underwing pylons + 2x JDAM/Mk-82 bombs
#                        aligned to f18.glb wing stations (x = +/-2.45, y = 1.65, z = 1.32).
#   2. f18_ecm_pod.glb : Jet Survivability (50% SAM evasion) — twin outboard AN/ALQ-184-style ECM
#                        pods + aft flare/chaff dispensers (x = +/-3.85, y = 2.15, z = 1.30).
#   3. heli_ew_pod.glb : Helicopter EW (blocks small drones) — ventral EW jammer pod with radome,
#                        cooling fins, and directional blade antennas (origin at mount point).
import os, math, bpy
from mathutils import Vector

ROOT = os.path.abspath(os.path.join(os.path.dirname(__file__), "..", "..")).replace("\\", "/") + "/"
bpy.ops.wm.read_factory_settings(use_empty=True)
exec(open(ROOT + "art_source/pipeline/model_kit.py").read(), globals())

def export_collection(col_name, root_name, merged_name, out_path):
    col = bpy.data.collections[col_name]
    root = bpy.data.objects[root_name]
    meshes = [o for o in col.all_objects if o.type == "MESH"]
    bpy.ops.object.select_all(action="DESELECT")
    for o in meshes:
        o.select_set(True)
    bpy.context.view_layer.objects.active = meshes[0]
    if len(meshes) > 1:
        bpy.ops.object.join()
    active = bpy.context.view_layer.objects.active
    active.name = merged_name
    active.data.name = merged_name
    os.makedirs(os.path.dirname(out_path), exist_ok=True)
    bpy.ops.object.select_all(action="DESELECT")
    for o in col.all_objects:
        o.select_set(True)
    bpy.context.view_layer.objects.active = root
    bpy.ops.export_scene.gltf(
        filepath=out_path,
        export_format="GLB",
        use_selection=True,
        export_yup=True,
        export_animations=False,
        export_apply=True,
    )
    print("EXPORTED:", out_path, os.path.getsize(out_path), "bytes, tris=", sum(len(p.vertices) - 2 for p in active.data.polygons))

# --- 1. F-18 Jet Payload (+2 bombs on inner underwing stations) ---
kit_begin("F18Payload", "FP")
mat("Pylon", (0.16, 0.18, 0.21, 1))    # Matches F18 Body grey
mat("Bomb", (0.20, 0.24, 0.17, 1))     # Olive-drab ordnance body
mat("Band", (0.78, 0.68, 0.14, 1))     # Live HE yellow nose band

for side in (-1, 1):
    s = "LR"[side > 0]
    x = side * 2.45
    y = 1.65
    z = 1.05
    # Underwing pylon reaching up into F-18 wing underside (~z=1.38).
    box(f"FP_Pylon{s}", (0.10, 1.55, 0.36), (x, y + 0.05, 1.24), "Pylon")
    # Mk-82 / JDAM guided bomb body (2.3 m long, 0.16 m radius).
    loft(f"FP_Bomb{s}", [
        (y - 1.25, 0.03, z - 0.03, z + 0.03, 2),
        (y - 0.85, 0.15, z - 0.15, z + 0.15, 2),
        (y + 0.45, 0.16, z - 0.16, z + 0.16, 2),
        (y + 1.05, 0.10, z - 0.10, z + 0.10, 2),
    ], "Bomb", n=12, cx=x)
    cyl(f"FP_Band{s}", 0.158, 0.12, (x, y - 0.72, z), "Y", "Band", segs=12)
    # Tail cruciform fins + mid-body JDAM strakes.
    box(f"FP_FinH{s}", (0.48, 0.36, 0.025), (x, y + 0.88, z), "Dark")
    box(f"FP_FinV{s}", (0.025, 0.36, 0.48), (x, y + 0.88, z), "Dark")
    box(f"FP_Strake{s}", (0.40, 0.65, 0.02), (x, y + 0.05, z), "Dark")
print("F18Payload:", stats())

# --- 2. F-18 Jet Survivability (ECM jammer pods + chaff/flare dispensers) ---
kit_begin("F18ECM", "FE")
mat("Pod", (0.22, 0.24, 0.27, 1))      # Light tactical grey pod
mat("Radome", (0.05, 0.055, 0.06, 1))  # Dark dielectric nose/tail domes
mat("Flare", (0.72, 0.28, 0.14, 1))    # Countermeasure dispenser faceplate

for side in (-1, 1):
    s = "LR"[side > 0]
    x = side * 3.85
    y = 2.25
    z = 1.06
    box(f"FE_Pylon{s}", (0.09, 1.35, 0.34), (x, y, 1.24), "Pod")
    # AN/ALQ-184-style ECM jamming pod (2.6 m long).
    loft(f"FE_Pod{s}", [
        (y - 1.30, 0.12, z - 0.12, z + 0.12, 2.2),
        (y - 1.05, 0.17, z - 0.18, z + 0.16, 2.6),
        (y + 0.95, 0.17, z - 0.18, z + 0.16, 2.6),
        (y + 1.25, 0.11, z - 0.11, z + 0.11, 2.2),
    ], "Pod", n=12, cx=x)
    cyl(f"FE_NoseDome{s}", 0.12, 0.16, (x, y - 1.35, z), "Y", "Radome", segs=10, radius2=0.04)
    cyl(f"FE_TailDome{s}", 0.11, 0.16, (x, y + 1.30, z), "Y", "Radome", segs=10, radius2=0.05)
    # Ventral emitter blades + aft chaff/flare dispenser cassette.
    box(f"FE_BladeF{s}", (0.03, 0.24, 0.16), (x, y - 0.55, z - 0.22), "Radome")
    box(f"FE_BladeA{s}", (0.03, 0.24, 0.16), (x, y + 0.55, z - 0.22), "Radome")
    box(f"FE_Dispenser{s}", (0.20, 0.34, 0.12), (x, y + 0.95, z - 0.16), "Flare")
print("F18ECM:", stats())

# --- 3. Helicopter EW Pod (ventral/side-mounted drone jammer pod, origin at mount point) ---
kit_begin("HeliEWPod", "HE")
mat("Housing", (0.14, 0.16, 0.14, 1))  # Olive-charcoal EW housing
mat("Dome", (0.05, 0.055, 0.06, 1))    # Matte black radome
mat("Accent", (0.68, 0.58, 0.18, 1))   # Hazard/RF stencil band

# Mount bracket at Z=0, pod body hanging at Z=-0.22.
box("HE_Mount", (0.24, 0.72, 0.14), (0, 0, -0.07), "Dark")
loft("HE_Body", [
    (-0.95, 0.14, -0.34, -0.10, 2.4),
    (-0.65, 0.22, -0.40, -0.06, 2.8),
    (0.65,  0.22, -0.40, -0.06, 2.8),
    (0.95,  0.14, -0.34, -0.10, 2.4),
], "Housing", n=14)
cyl("HE_NoseRadome", 0.15, 0.22, (0, -1.04, -0.22), "Y", "Dome", segs=12, radius2=0.05)
cyl("HE_TailRadome", 0.14, 0.18, (0, 1.02, -0.22), "Y", "Dome", segs=12, radius2=0.06)
cyl("HE_VentralDish", 0.20, 0.10, (0, 0.0, -0.43), "Z", "Dome", segs=14, radius2=0.14)
cyl("HE_RFBand", 0.224, 0.10, (0, -0.35, -0.23), "Y", "Accent", segs=14)
for side in (-1, 1):
    s = "LR"[side > 0]
    box(f"HE_Antenna{s}", (0.025, 0.22, 0.28), (side * 0.22, 0.35, -0.34), "Dark",
        rot=(0, side * math.radians(22), 0))
print("HeliEWPod:", stats())

blend_path = ROOT + "art_source/aircraft/aircraft_upgrades.blend"
bpy.ops.wm.save_as_mainfile(filepath=blend_path)

export_collection("F18Payload", "F18Payload_Root", "FP_Payload", ROOT + "assets/models/aircraft/f18_payload.glb")
export_collection("F18ECM", "F18ECM_Root", "FE_ECMPods", ROOT + "assets/models/aircraft/f18_ecm_pod.glb")
export_collection("HeliEWPod", "HeliEWPod_Root", "HE_EWPod", ROOT + "assets/models/aircraft/heli_ew_pod.glb")

# Render combined preview: load F-18 alongside F18Payload + F18ECM so we visually verify exact wing alignment!
preview_dir = ROOT + "outputs/aircraft-art-20261206/"
os.makedirs(preview_dir, exist_ok=True)
bpy.ops.wm.revert_mainfile()
exec(open(ROOT + "art_source/aircraft/f18_build.py").read(), globals())
# Hide HeliEWPod for the F-18 fit check render.
bpy.data.collections["HeliEWPod"].hide_render = True

scene = bpy.context.scene
scene.render.engine = "BLENDER_WORKBENCH"
scene.display.shading.light = "STUDIO"
scene.display.shading.color_type = "MATERIAL"
scene.render.resolution_x = 960
scene.render.resolution_y = 640
world = bpy.data.worlds.new("PreviewWorld")
world.color = (0.28, 0.33, 0.38)
scene.world = world

cam_data = bpy.data.cameras.new("PreviewCam")
cam = bpy.data.objects.new("PreviewCam", cam_data)
scene.collection.objects.link(cam)
scene.camera = cam
# Low front-3/4 angle so underwing bombs + ECM pods are clearly visible under the F-18 wings.
cam.location = Vector((7.2, -7.8, 0.7))
cam.rotation_euler = (Vector((0.0, 1.0, 1.25)) - cam.location).to_track_quat("-Z", "Y").to_euler()
scene.render.filepath = preview_dir + "f18_upgrades_preview.png"
bpy.ops.render.render(write_still=True)
print("PREVIEW:", scene.render.filepath)

# Now render HeliEWPod closeup.
for cname in ("F18", "F18Payload", "F18ECM"):
    bpy.data.collections[cname].hide_render = True
bpy.data.collections["HeliEWPod"].hide_render = False
cam.location = Vector((1.8, -1.9, -0.1))
cam.rotation_euler = (Vector((0.0, 0.0, -0.25)) - cam.location).to_track_quat("-Z", "Y").to_euler()
scene.render.filepath = preview_dir + "heli_ew_pod_preview.png"
bpy.ops.render.render(write_still=True)
print("PREVIEW:", scene.render.filepath)

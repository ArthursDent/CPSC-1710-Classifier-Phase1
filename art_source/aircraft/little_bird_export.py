# Headless Blender 5.3 runner: builds little_bird.blend, exports assets/models/aircraft/little_bird.glb,
# and renders a preview PNG for visual inspection.
#   blender --background --python art_source/aircraft/little_bird_export.py
import os, sys, math, bpy
from mathutils import Vector

ROOT = os.path.abspath(os.path.join(os.path.dirname(__file__), "..", "..")).replace("\\", "/") + "/"
bpy.ops.wm.read_factory_settings(use_empty=True)

exec(open(ROOT + "art_source/pipeline/model_kit.py").read(), globals())
exec(open(ROOT + "art_source/aircraft/little_bird_build.py").read(), globals())
print("LITTLE_BIRD STATS:", result)

blend_path = ROOT + "art_source/aircraft/little_bird.blend"
bpy.ops.wm.save_as_mainfile(filepath=blend_path)

# Join static airframe meshes and rotor meshes cleanly for minimal draw calls while keeping rotor animations.
col = bpy.data.collections["LittleBird"]
root = bpy.data.objects["LittleBird_Root"]
main_piv = bpy.data.objects["LB_MainRotor"]
tail_piv = bpy.data.objects["LB_TailRotor"]

def join_group(objs, new_name):
    if not objs:
        return None
    bpy.ops.object.select_all(action="DESELECT")
    for o in objs:
        o.select_set(True)
    bpy.context.view_layer.objects.active = objs[0]
    if len(objs) > 1:
        bpy.ops.object.join()
    active = bpy.context.view_layer.objects.active
    active.name = new_name
    active.data.name = new_name
    return active

main_meshes = [o for o in col.all_objects if o.type == "MESH" and o.parent == main_piv]
tail_meshes = [o for o in col.all_objects if o.type == "MESH" and o.parent == tail_piv]
body_meshes = [o for o in col.all_objects if o.type == "MESH" and o.parent not in (main_piv, tail_piv)]

join_group(body_meshes, "LB_Airframe")
join_group(main_meshes, "LB_MainRotorBlades")
join_group(tail_meshes, "LB_TailRotorBlades")

out_glb = ROOT + "assets/models/aircraft/little_bird.glb"
os.makedirs(os.path.dirname(out_glb), exist_ok=True)
bpy.context.scene.frame_set(1)
bpy.ops.object.select_all(action="DESELECT")
for o in col.all_objects:
    o.select_set(True)
bpy.context.view_layer.objects.active = root
bpy.ops.export_scene.gltf(
    filepath=out_glb,
    export_format="GLB",
    use_selection=True,
    export_yup=True,
    export_animations=True,
    export_animation_mode="ACTIVE_ACTIONS",
    export_merge_animation="ACTION",
    export_apply=True,
    export_anim_slide_to_zero=True,
)
print("EXPORTED:", out_glb, os.path.getsize(out_glb), "bytes")

# Render a quick workbench/EEVEE preview PNG to outputs/aircraft-art-20261206/.
preview_dir = ROOT + "outputs/aircraft-art-20261206/"
os.makedirs(preview_dir, exist_ok=True)
scene = bpy.context.scene
scene.render.engine = "BLENDER_WORKBENCH"
scene.display.shading.light = "STUDIO"
scene.display.shading.color_type = "MATERIAL"
scene.render.resolution_x = 960
scene.render.resolution_y = 640
scene.render.film_transparent = False
world = bpy.data.worlds.new("PreviewWorld")
world.color = (0.28, 0.33, 0.38)
scene.world = world

cam_data = bpy.data.cameras.new("PreviewCam")
cam = bpy.data.objects.new("PreviewCam", cam_data)
scene.collection.objects.link(cam)
scene.camera = cam
cam.location = Vector((7.5, -7.2, 4.8))
direction = Vector((0.0, 1.0, 1.3)) - cam.location
cam.rotation_euler = direction.to_track_quat("-Z", "Y").to_euler()

scene.render.filepath = preview_dir + "little_bird_preview.png"
bpy.ops.render.render(write_still=True)
print("PREVIEW:", scene.render.filepath)

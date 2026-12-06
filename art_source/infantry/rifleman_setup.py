# Rebuild and export both infantry figures and their rifles, headless (does not touch an open Blender session):
#   "C:/Program Files/Blender Foundation/Blender 5.3/blender.exe" --background --python art_source/infantry/rifleman_setup.py
# Writes assets/models/infantry/{rifleman,rifle,sf_operator,sf_carbine,rifleman_armour,ghillie_sniper}.glb and saves rifleman.blend (regular, unjoined).
import bpy
from pathlib import Path
B = Path(__file__).resolve().parents[2].as_posix() + "/"


def export(root_name, prefix, joined, out, animations):
    root = bpy.data.objects[root_name]
    parts = [o for o in root.children_recursive if o.type == 'MESH' and o.name.startswith(prefix)]
    with bpy.context.temp_override(active_object=parts[0], selected_objects=parts, selected_editable_objects=parts):
        bpy.ops.object.join()
    parts[0].name = parts[0].data.name = joined
    for o in bpy.context.view_layer.objects:
        o.select_set(o == root or o in root.children_recursive)
    bpy.ops.export_scene.gltf(filepath=B + "assets/models/infantry/" + out, export_format='GLB', use_selection=True,
                              export_yup=True, export_apply=True, export_animations=animations,
                              export_animation_mode='ACTIONS', export_merge_animation='ACTION')


for sf, variant, figure, rifle in ((False, "", "rifleman.glb", "rifle.glb"), (True, "", "sf_operator.glb", "sf_carbine.glb"),
                                   (False, "armour", "rifleman_armour.glb", None), (False, "ghillie", "ghillie_sniper.glb", None)):
    bpy.ops.wm.read_homefile(use_empty=True)
    bpy.ops.import_scene.gltf(filepath=B + "assets/third_party/toolbench_squad/figure.glb")
    for n in ("Figure", "Icosphere"):          # keep only the CC0 rig, its sockets and its actions
        o = bpy.data.objects.get(n)
        if o:
            bpy.data.objects.remove(o)
    for data in (bpy.data.meshes, bpy.data.materials):   # meshes first, so their materials lose their users
        for item in list(data):
            if item.users == 0:
                data.remove(item)
    g = {"bpy": bpy, "SF": sf, "VARIANT": variant, "B": B}
    exec(open(B + "art_source/pipeline/model_kit.py").read(), g)
    root = g["kit_begin"]("Rifleman", "IN")
    rig = bpy.data.objects["Rig"]
    for o in [rig] + list(rig.children):
        for c in list(o.users_collection):
            c.objects.unlink(o)
        g["KIT"]["col"].objects.link(o)
    rig.parent = root
    for c in list(bpy.data.collections):
        if c.name != "Rifleman" and len(c.all_objects) == 0:
            bpy.data.collections.remove(c)
    exec(open(B + "art_source/infantry/rifleman_build.py").read(), g)
    rig.animation_data.action = bpy.data.actions["idle_rifle"]
    if not sf and not variant:
        bpy.ops.wm.save_as_mainfile(filepath=B + "art_source/infantry/rifleman.blend")
    else:
        bpy.ops.wm.save_as_mainfile(filepath=bpy.app.tempdir + "variant.blend")
    exec(open(B + "art_source/infantry/paratrooper_clips_build.py").read(), g)   # adds para_*, saves
    exec(open(B + "art_source/infantry/tech_clips_build.py").read(), g)         # adds prone_*, rope_slide, saves
    export("Rifleman_Root", "IN_", "IN_Soldier", figure, True)
    if rifle:
        export("Rifle_Root", "RF_", "RF_Rifle", rifle, False)
    print("BUILT", figure, len(bpy.data.actions), "clips")

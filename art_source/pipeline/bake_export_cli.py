"""Headless atlas bake + export for flat-material buildings/aircraft (one material, merged meshes).
    blender -b <source.blend> --python art_source/pipeline/bake_export_cli.py -- <job>
Jobs: airstrip, research_facility, little_bird, f18_ecm_pod, f18_payload, heli_ew_pod. Overwrites the GLB in assets/models/."""
import os, sys, bpy
ROOT = os.path.abspath(os.path.join(os.path.dirname(__file__), "..", "..")).replace("\\", "/") + "/"
exec(open(ROOT + "art_source/pipeline/atlas_pipeline.py").read(), globals())

# job: (collection, prefix, out, size, {mesh group name: pivot empty or None for the static rest}, animations)
JOBS = {
    "airstrip": ("Airstrip", "AS", "buildings/airstrip", 1024, {"AS_Ground": None}, False),
    "research_facility": ("ResearchFacility", "RS", "buildings/research_facility", 1024,
                          {"RS_Body": None, "RS_DishPivot_Mesh": "RS_DishPivot"}, True),
    "little_bird": ("LittleBird", "LB", "aircraft/little_bird", 1024,
                    {"LB_Airframe": None, "LB_MainRotorBlades": "LB_MainRotor", "LB_TailRotorBlades": "LB_TailRotor"}, True),
    "f18_ecm_pod": ("F18ECM", "FE", "aircraft/f18_ecm_pod", 512, {"FE_ECMPods": None}, False),
    "f18_payload": ("F18Payload", "FP", "aircraft/f18_payload", 512, {"FP_Payload": None}, False),
    "heli_ew_pod": ("HeliEWPod", "HE", "aircraft/heli_ew_pod", 512, {"HE_EWPod": None}, False),
}
col, prefix, out, size, parts, anim = JOBS[sys.argv[sys.argv.index("--") + 1]]
def split_slots():
    # The bake and finalize steps handle slot 0 only, so give every part exactly one material.
    for o in [o for o in bpy.data.collections[col].all_objects if o.type == 'MESH' and len(o.data.materials) > 1]:
        _select_only([o])
        with bpy.context.temp_override(area=_view3d()[0], region=_view3d()[1], active_object=o, selected_objects=[o]):
            bpy.ops.object.mode_set(mode='EDIT')
            bpy.ops.mesh.select_all(action='SELECT')
            bpy.ops.mesh.separate(type='MATERIAL')
            bpy.ops.object.mode_set(mode='OBJECT')
split_slots()
meshes = [o for o in bpy.data.collections[col].all_objects if o.type == 'MESH']
pivots = [p for p in parts.values() if p]
def pivot_of(o):
    while o.parent:
        o = o.parent
        if o.name in pivots:
            return o.name
groups = {}
for name, piv in parts.items():
    names = sorted(o.name for o in meshes if pivot_of(o) == piv)
    if names:
        groups[name] = (names[0], names)
tris = sum(len(o.data.polygons) for o in meshes)
unwrap_atlas(col, body_mats=[])
r = bake_textures(col, col + "_Root", prefix, body_mats=[], panel=None, size=size, samples=16)
assert r["error"] is None, r
finalize(col, prefix)
res = export_glb(col, col + "_Root", groups, ROOT + "assets/models/" + out + ".glb", animations=anim)
print("RESULT", out, tris, "source polys", res)

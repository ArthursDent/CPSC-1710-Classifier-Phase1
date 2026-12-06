"""Research Facility (RS), 26 x 20 x 9 m, headless:  blender --background --python art_source/buildings/research_facility_build.py
Front +Y. Two-storey lab with a glazed front, entrance, rooftop solar array and vents, radome, mast and a turning dish
(pivot RS_DishPivot, looping 'Animation'). Saves research_facility.blend and exports the GLB."""
import bpy, math
from pathlib import Path
B = Path(__file__).resolve().parents[2].as_posix() + "/"
bpy.ops.wm.read_homefile(use_empty=True)
exec(open(B + "art_source/pipeline/model_kit.py").read())
exec(open(B + "art_source/buildings/building_kit.py").read())
root = kit_begin("ResearchFacility", "RS")
building_mats("#597d85")
mat("Solar", hexc("#1f3f66"))
mat("White", hexc("#d3dcda"))
SX, SY, H = 26.0, 20.0, 8.0
top = shell("RS", SX, SY, H)
windows("RS", SX, SY, 7, 2.5, 2.4, 2.0, span=0.92, tag="L")
windows("RS", SX, SY, 7, 5.9, 2.4, 1.7, span=0.92, tag="U")
windows("RS", SX, SY, 5, 4.4, 2.0, 1.6, face=-1, tag="B")
side_windows("RS", SX, SY, 4.4)
box("RS_Entry", (4.6, 1.8, 3.6), (0, SY / 2 + 0.9, 1.8), "Trim")
box("RS_Door", (2.6, 0.2, 2.8), (0, SY / 2 + 1.82, 1.4), "Glass")
box("RS_Canopy", (6.0, 2.8, 0.3), (0, SY / 2 + 1.4, 3.75), "White")
for i, x in enumerate((-9.0, -4.5, 0.0)):
    for j, y in enumerate((2.5, 6.8)):
        box(f"RS_Panel{i}{j}", (3.8, 3.0, 0.16), (x, y, top + 0.9), "Solar", rot=(0.3, 0, 0))
        box(f"RS_PanelLeg{i}{j}", (3.0, 0.2, 0.8), (x, y, top + 0.5), "Steel")
roof_vent("RS", (-9.5, -5.5, top + 0.9))
roof_vent("RS", (-5.0, -5.5, top + 0.9), tag="Vent2")
cyl("RS_RadomeBase", 3.2, 1.0, (7.5, -4.0, top + 0.6), "Z", "Parapet", segs=16)
blob("RS_Radome", (7.5, -4.0, top + 2.6), (2.9, 2.9, 2.9), "White", segs=16, rings=10, zcut=-1.6)
cyl("RS_Mast", 0.18, 7.0, (-11.0, 7.5, top + 3.5), "Z", "Steel", segs=8)
for k, z in enumerate((4.5, 6.0)):
    box(f"RS_MastArm{k}", (1.8, 0.12, 0.12), (-11.0, 7.5, top + z), "Steel")
cyl("RS_Beacon", 0.28, 0.4, (-11.0, 7.5, top + 7.2), "Z", "Hazard", segs=8)
cyl("RS_DishPost", 0.35, 2.0, (7.0, 5.0, top + 1.0), "Z", "Steel", segs=10)
pivot = empty("RS_DishPivot", (7.0, 5.0, top + 2.2))
box("RS_DishYoke", (0.5, 0.5, 1.2), (0, 0, 0.3), "Dark", pivot)
d = cyl("RS_Dish", 0.7, 0.7, (0, 0, 0), "Z", "White", pivot, segs=18, radius2=2.4)
d.data.transform(Matrix.Translation((0, 0.35, 1.2)) @ Matrix.Rotation(1.15, 4, 'X'))
tube("RS_Feed", (0, 0.35, 1.2), (0, -1.45, 1.95), [(0, 0.09), (1, 0.09)], "Dark", pivot, n=6)
spin(pivot, frames=144)   # one turn in 6 s
bpy.context.view_layer.update()
for parent, name in ((root, "RS_Body"), (pivot, "RS_DishPivot_Mesh")):
    parts = [o for o in parent.children if o.type == 'MESH']
    with bpy.context.temp_override(active_object=parts[0], selected_objects=parts, selected_editable_objects=parts):
        bpy.ops.object.join()
    parts[0].name = parts[0].data.name = name
bpy.ops.wm.save_as_mainfile(filepath=B + "art_source/buildings/research_facility.blend")
bpy.ops.export_scene.gltf(filepath=B + "assets/models/buildings/research_facility.glb", export_format='GLB',
                          export_yup=True, export_apply=True, export_animations=True,
                          export_animation_mode='ACTIONS', export_merge_animation='ACTION')
print("BUILT research_facility", stats())

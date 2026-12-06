"""Export assets/models/buildings/airstrip.glb: one joined mesh (flat materials) plus the AS_* empties,
then revert the source. Run in art_source/buildings/airstrip.blend."""
from pathlib import Path
import bpy
project = Path(__file__).resolve().parents[2]
assert Path(bpy.data.filepath) == project / 'art_source/buildings/airstrip.blend'
bpy.ops.wm.save_mainfile()
window = bpy.context.window_manager.windows[0]
area = next(a for a in window.screen.areas if a.type == 'VIEW_3D')
region = next(r for r in area.regions if r.type == 'WINDOW')
root = bpy.data.objects['Airstrip_Root']
parts = [o for o in root.children if o.type == 'MESH']
output = project / 'assets/models/buildings/airstrip.glb'
with bpy.context.temp_override(window=window, area=area, region=region):
    bpy.ops.object.select_all(action='DESELECT')
    for o in parts:
        o.select_set(True)
    bpy.context.view_layer.objects.active = parts[0]
    bpy.ops.object.join()
    parts[0].name = 'AS_Ground'
    bpy.ops.object.select_all(action='DESELECT')
    for o in [root] + list(root.children):
        o.select_set(True)
    bpy.ops.export_scene.gltf(filepath=str(output), export_format='GLB', use_selection=True,
                              export_yup=True, export_apply=True, export_animations=False)
bpy.ops.wm.revert_mainfile()
result = {'file': str(output), 'bytes': output.stat().st_size}

"""Export each deployed mortar as assets/models/infantry/mortar_<calibre>.glb, then restore the source.

Run in art_source/infantry/mortar_kit.blend. Each GLB holds <P>_Root (baseplate at the origin,
firing toward Godot +Z), one joined mesh <P>_Mesh and the <P>_Muzzle empty.
"""
from pathlib import Path
import bpy
project = Path(__file__).resolve().parents[2]
assert Path(bpy.data.filepath) == project / 'art_source/infantry/mortar_kit.blend'
bpy.ops.wm.save_mainfile()
window = bpy.context.window_manager.windows[0]
area = next(a for a in window.screen.areas if a.type == 'VIEW_3D')
region = next(r for r in area.regions if r.type == 'WINDOW')
outputs = []
for prefix, filename in (('M60', 'mortar_60mm'), ('M81', 'mortar_81mm'), ('M120', 'mortar_120mm')):
    root = bpy.data.objects[prefix + '_Root']
    root.location = (0, 0, 0)
    parts = [o for o in root.children if o.type == 'MESH']
    muzzle = bpy.data.objects[prefix + '_Muzzle']
    with bpy.context.temp_override(window=window, area=area, region=region):
        bpy.ops.object.select_all(action='DESELECT')
        for o in parts:
            o.select_set(True)
        bpy.context.view_layer.objects.active = parts[0]
        bpy.ops.object.join()
        parts[0].name = prefix + '_Mesh'
        bpy.ops.object.select_all(action='DESELECT')
        for o in (root, parts[0], muzzle):
            o.select_set(True)
        bpy.context.view_layer.objects.active = root
        output = project / 'assets/models/infantry' / (filename + '.glb')
        bpy.ops.export_scene.gltf(filepath=str(output), export_format='GLB', use_selection=True,
                                  export_yup=True, export_apply=True, export_animations=False)
    outputs.append({'file': str(output), 'bytes': output.stat().st_size})
bpy.ops.wm.revert_mainfile()
result = {'outputs': outputs}

"""Export assets/models/infantry/paratrooper_parachute.glb (PT_Parachute_Root + one joined mesh) and
paratrooper_stick.glb (PT_Stick_Root + PT_Slot00..11 empties), then restore the source.
Run in art_source/infantry/paratrooper_kit.blend."""
from pathlib import Path
import bpy
project = Path(__file__).resolve().parents[2]
assert Path(bpy.data.filepath) == project / 'art_source/infantry/paratrooper_kit.blend'
bpy.ops.wm.save_mainfile()
window = bpy.context.window_manager.windows[0]
area = next(a for a in window.screen.areas if a.type == 'VIEW_3D')
region = next(r for r in area.regions if r.type == 'WINDOW')
outputs = []
for root_name, filename in (('PT_Parachute_Root', 'paratrooper_parachute'), ('PT_Stick_Root', 'paratrooper_stick')):
    root = bpy.data.objects[root_name]
    root.location = (0, 0, 0)
    parts = [o for o in root.children if o.type == 'MESH']
    with bpy.context.temp_override(window=window, area=area, region=region):
        bpy.ops.object.select_all(action='DESELECT')
        if parts:
            for o in parts:
                o.select_set(True)
            bpy.context.view_layer.objects.active = parts[0]
            bpy.ops.object.join()
            parts[0].name = 'PT_Parachute'
        bpy.ops.object.select_all(action='DESELECT')
        for o in [root] + list(root.children):
            o.select_set(True)
        bpy.context.view_layer.objects.active = root
        output = project / 'assets/models/infantry' / (filename + '.glb')
        bpy.ops.export_scene.gltf(filepath=str(output), export_format='GLB', use_selection=True,
                                  export_yup=True, export_apply=True, export_animations=False)
    outputs.append({'file': str(output), 'bytes': output.stat().st_size})
bpy.ops.wm.revert_mainfile()
result = {'outputs': outputs}

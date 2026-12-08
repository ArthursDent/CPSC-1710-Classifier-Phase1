"""Original, deterministic low-poly layered rock outcrops. Run in Blender via MCP.

Metres, Z up, buried base below Z=0. Each GLB contains one near and one far mesh,
both at the origin, sharing a single opaque vertex-colour material. Godot reuses
the terrain's existing stone albedo with these face-projected UVs.
The .blend keeps the four variants arranged for inspection in a separate scene.
"""
import bpy
import math
import random
from pathlib import Path
from mathutils import Vector

ROOT = Path(__file__).resolve().parents[2]
DEST = ROOT / 'assets/models/terrain/ridge_outcrops'
DEST.mkdir(parents=True, exist_ok=True)
scene = bpy.data.scenes.get('RidgeOutcrops') or bpy.data.scenes.new('RidgeOutcrops')
bpy.context.window.scene = scene
collection = bpy.data.collections.get('RidgeOutcrops_Original')
if collection is None:
    collection = bpy.data.collections.new('RidgeOutcrops_Original')
    scene.collection.children.link(collection)
else:
    # Rebuild only this generator's own collection; preserve other open scenes.
    for obj in list(collection.objects):
        mesh = obj.data
        bpy.data.objects.remove(obj, do_unlink=True)
        if mesh is not None and mesh.users == 0:
            bpy.data.meshes.remove(mesh)

material = bpy.data.materials.get('RidgeStone_VertexColour') or bpy.data.materials.new('RidgeStone_VertexColour')
material.use_nodes = True
bsdf = material.node_tree.nodes.get('Principled BSDF')
bsdf.inputs['Roughness'].default_value = 1.0
colour = material.node_tree.nodes.new('ShaderNodeVertexColor')
colour.layer_name = 'RockTint'
material.node_tree.links.new(colour.outputs['Color'], bsdf.inputs['Base Color'])


def make_mesh(variant, detail):
    rng = random.Random(6401 + variant * 97)
    segments = 16 if detail == 'Near' else 8
    # Chunkyfaceted crag ridge block: broad 3D footprint from 45-60 deg RTS camera with multi-tooth jagged spine.
    heights = [-4.0, 0.0, 2.7, 3.2, 5.8, 6.4, 8.9, 9.5, 11.9, 12.4, 14.8]
    widths = [1.14, 1.04, .92, 1.00, .82, .90, .70, .78, .56, .63, .46]
    rings = list(range(len(heights))) if detail == 'Near' else [0, 1, 3, 5, 7, 9, 10]
    aspect = [(11.0, 18.0), (13.0, 15.5), (9.8, 19.5), (13.5, 16.5)][variant]
    angular = [rng.uniform(.80, 1.16) for _ in range(16)]
    roof = [rng.uniform(-1.6, 1.8) for _ in range(16)]
    tilt_x = [1.8, -1.7, 2.1, -1.9][variant]
    verts, faces = [], []
    for ring in rings:
        t = ring / (len(heights) - 1)
        pinch_x = 1.0 - 0.34 * (t ** 1.15)
        for k in range(segments):
            j = k * (16 // segments)
            angle = math.tau * j / 16
            c, s = math.cos(angle), math.sin(angle)
            scarp = 0.80 if (c * tilt_x > 0) else 1.12
            x = math.copysign(abs(c) ** .72, c) * aspect[0] * scarp * pinch_x
            y = math.copysign(abs(s) ** .76, s) * aspect[1] * (1.0 - 0.14 * t)
            rib = 0.10 * (1.0 - 2.0 * abs(math.sin(angle * 3 + variant * 1.1)))
            scale = (widths[ring] + rib) * angular[j]
            z_jag = (1.4 - 2.2 * abs(s)) * (t ** 1.3) + roof[j] * (t ** 0.9)
            verts.append((x * scale + (t ** 1.1) * tilt_x,
                          y * scale + t * (variant - 1.5) * 1.2,
                          heights[ring] + z_jag))
    for r in range(len(rings) - 1):
        for k in range(segments):
            a = r * segments + k
            b = r * segments + (k + 1) % segments
            faces.append((a, b, b + segments, a + segments))
    faces.append(tuple(reversed(range(segments))))
    peak = len(verts)
    verts.append((tilt_x * 1.05, (variant - 1.5) * 1.2, 16.5 + variant * .45))
    for k in range(segments):
        faces.append(((len(rings)-1)*segments+k,(len(rings)-1)*segments+(k+1)%segments,peak))
    # Chunky angular talus blocks fused into the same mesh/draw surface.
    for shard in range(3 if detail == 'Near' else 2):
        angle = (variant * .85 + shard * 2.15)
        cx = math.cos(angle) * aspect[0] * .84
        cy = math.sin(angle) * aspect[1] * .74
        rx = 3.8 + shard * .8
        ry = 4.8 + shard * .7
        base = len(verts)
        verts.extend([(cx-rx,cy-ry,-3.2), (cx+rx,cy-ry*.8,-3.2),
                      (cx+rx*.9,cy+ry,-3.2), (cx-rx*.8,cy+ry*.9,-3.2),
                      (cx-rx*.4,cy-ry*.45,2.5+shard*1.1),
                      (cx+rx*.5,cy-ry*.35,4.4+shard*1.1),
                      (cx+rx*.35,cy+ry*.45,3.6+shard*0.9),
                      (cx-rx*.35,cy+ry*.4,2.0+shard*0.8)])
        faces.extend(tuple(base+i for i in f) for f in
                     [(0,3,2,1),(0,1,5,4),(1,2,6,5),(2,3,7,6),(3,0,4,7),(4,5,6,7)])
    mesh = bpy.data.meshes.new(f'Ridge_{variant+1:02}_{detail}')
    mesh.from_pydata(verts, [], faces)
    mesh.update()
    for poly in mesh.polygons:
        poly.use_smooth = False
    uv = mesh.uv_layers.new(name='StoneUV')
    for poly in mesh.polygons:
        n = poly.normal
        for loop_index in poly.loop_indices:
            p = mesh.vertices[mesh.loops[loop_index].vertex_index].co
            axes = (p.x,p.y) if abs(n.z) > .65 else ((p.y,p.z) if abs(n.x) > abs(n.y) else (p.x,p.z))
            uv.data[loop_index].uv = (axes[0]/7.0,axes[1]/7.0)
    attr = mesh.color_attributes.new(name='RockTint', type='BYTE_COLOR', domain='CORNER')
    for poly in mesh.polygons:
        z = sum(mesh.vertices[i].co.z for i in poly.vertices) / len(poly.vertices)
        n = poly.normal
        sun = max(-0.34, min(0.34, n.x * -0.45 + n.y * -0.35 + n.z * 0.55))
        strata = 0.055 * math.sin(z * 1.85 + variant * 1.3)
        crest_boost = 0.13 * max(0.0, min(1.0, (z - 6.5) / 8.5))
        undercut = -0.14 if n.z < -0.08 else (0.08 if n.z > 0.55 else 0.0)
        tone = max(0.38, min(0.96, 0.70 + sun * 0.40 + strata + crest_boost + undercut))
        if z < -.4:
            tone *= .74
        for loop in poly.loop_indices:
            attr.data[loop].color = (min(0.98, tone * 1.02), tone, tone * .94, 1)
    mesh.materials.append(material)
    mesh.calc_loop_triangles()
    obj = bpy.data.objects.new(mesh.name, mesh)
    collection.objects.link(obj)
    obj['triangle_budget'] = len(mesh.loop_triangles)
    obj['purpose'] = 'Terrain3D visual outcrop; no gameplay collision'
    return obj


objects = []
stats = []
for variant in range(4):
    near, far = [make_mesh(variant, detail) for detail in ['Near', 'Far']]
    for obj in bpy.context.selected_objects:
        obj.select_set(False)
    near.select_set(True)
    far.select_set(True)
    bpy.context.view_layer.objects.active = near
    bpy.ops.export_scene.gltf(filepath=str(DEST / f'ridge_{variant+1:02}.glb'),
                             export_format='GLB', use_selection=True, use_active_scene=True,
                             export_materials='EXPORT', export_vertex_color='NAME',
                             export_vertex_color_name='RockTint', export_all_vertex_colors=False, export_cameras=False,
                             export_lights=False, export_animations=False)
    near.location = ((variant - 1.5) * 48, 0, 0)
    far.location = ((variant - 1.5) * 48, 48, 0)
    objects.extend([near, far])
    stats.append({'variant': variant+1,
                  'near_triangles': near['triangle_budget'],
                  'far_triangles': far['triangle_budget']})

scene.world = bpy.data.worlds.new('RidgePreviewWorld')
scene.world.color = (.25, .25, .25)
for obj in bpy.context.selected_objects:
    obj.select_set(False)
for obj in objects:
    obj.select_set(True)
bpy.context.view_layer.objects.active = objects[0]
if bpy.context.screen:
    for area in bpy.context.screen.areas:
        if area.type == 'VIEW_3D':
            area.spaces.active.shading.type = 'MATERIAL'
            area.spaces.active.region_3d.view_distance = 135
            area.spaces.active.region_3d.view_location = Vector((0,18,5))
bpy.ops.wm.save_as_mainfile(filepath=str(ROOT / 'art_source/terrain/ridge_outcrops.blend'))
result = {'blend': bpy.data.filepath, 'exports': str(DEST), 'variants': stats}

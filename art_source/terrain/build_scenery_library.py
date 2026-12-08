"""Build the pending Blender scenery replacement library, without editing game code.

Run in Blender with __file__ set. One .blend, 20 small GLBs with near/far meshes,
and a machine-readable manifest. Existing CC0 textures stay external/shared.
"""
import bpy
import bmesh
import json
import math
import random
import struct
from pathlib import Path
from mathutils import Vector

ROOT = Path(__file__).resolve().parents[2]
DEST = ROOT / 'assets/models/terrain/scenery_library'
DEST.mkdir(parents=True, exist_ok=True)
TEX = ROOT / 'assets/third_party/ambientcg'
scene = bpy.data.scenes.get('SceneryLibrary') or bpy.data.scenes.new('SceneryLibrary')
bpy.context.window.scene = scene
col = bpy.data.collections.get('SceneryLibrary_Generated')
if col is None:
    col = bpy.data.collections.new('SceneryLibrary_Generated')
    scene.collection.children.link(col)
else:
    for obj in list(col.objects):
        data = obj.data
        bpy.data.objects.remove(obj, do_unlink=True)
        if isinstance(data, bpy.types.Mesh) and data.users == 0:
            bpy.data.meshes.remove(data)

TEXTURES = {'BarkFir':'bark_fir.png', 'BarkOak':'bark_oak.png',
            'Needles':'tree_needles.png', 'Leaves':'tree_leaves.png',
            'Grass':'grass_sprigs.png', 'Stone':'rock051_alb_ht.png'}
MATS = {}
for role, filename in TEXTURES.items():
    mat = bpy.data.materials.get('Scenery_'+role) or bpy.data.materials.new('Scenery_'+role)
    mat.use_nodes = True
    mat.node_tree.nodes.clear()
    nodes = mat.node_tree.nodes
    output = nodes.new('ShaderNodeOutputMaterial')
    bsdf = nodes.new('ShaderNodeBsdfPrincipled')
    bsdf.inputs['Roughness'].default_value = 1
    image = nodes.new('ShaderNodeTexImage')
    image.image = bpy.data.images.load(str(TEX/filename), check_existing=True)
    tint = nodes.new('ShaderNodeVertexColor')
    tint.layer_name = 'SceneryTint'
    multiply = nodes.new('ShaderNodeMixRGB')
    multiply.blend_type = 'MULTIPLY'
    multiply.inputs[0].default_value = 1
    mat.node_tree.links.new(image.outputs['Color'], multiply.inputs[1])
    mat.node_tree.links.new(tint.outputs['Color'], multiply.inputs[2])
    mat.node_tree.links.new(multiply.outputs[0], bsdf.inputs['Base Color'])
    if role in ['Needles','Leaves','Grass']:
        mat.surface_render_method = 'DITHERED'
        threshold = nodes.new('ShaderNodeMath')
        threshold.operation = 'GREATER_THAN'
        threshold.inputs[1].default_value = .3 if role == 'Needles' else .4
        mat.node_tree.links.new(image.outputs['Alpha'], threshold.inputs[0])
        mat.node_tree.links.new(threshold.outputs[0], bsdf.inputs['Alpha'])
    mat.node_tree.links.new(bsdf.outputs[0], output.inputs[0])
    MATS[role] = mat


class Geometry:
    def __init__(self, roles):
        self.roles, self.vertices, self.faces, self.uvs, self.face_materials, self.colours = roles, [], [], [], [], []

    def face(self, points, uv, role, colour=(1,1,1,1)):
        start = len(self.vertices)
        self.vertices.extend(tuple(p) for p in points)
        self.faces.append(tuple(range(start, start+len(points))))
        self.uvs.append(uv)
        self.face_materials.append(self.roles.index(role))
        self.colours.append(colour)

    def card(self, centre, side, up, uvrect, role, shade=1):
        centre, side, up = Vector(centre), Vector(side), Vector(up)
        u0,v0,u1,v1 = uvrect
        self.face([centre-side-up, centre+side-up, centre+side+up, centre-side+up],
                  [(u0,v1),(u1,v1),(u1,v0),(u0,v0)],role,(shade,shade,shade,1))

    def tube(self, bottom, top, r0, r1, sides, role):
        bottom, top = Vector(bottom), Vector(top)
        axis = (top-bottom).normalized()
        x = axis.cross(Vector((0,1,0))).normalized()
        y = axis.cross(x).normalized()
        for k in range(sides):
            a,b = math.tau*k/sides,math.tau*(k+1)/sides
            d0,d1 = x*math.cos(a)+y*math.sin(a), x*math.cos(b)+y*math.sin(b)
            self.face([bottom+d0*r0,bottom+d1*r0,top+d1*r1,top+d0*r1],
                      [(k/sides,0),((k+1)/sides,0),((k+1)/sides,2),(k/sides,2)],role)

    def object(self, name):
        mesh = bpy.data.meshes.new(name)
        mesh.from_pydata(self.vertices, [], self.faces)
        mesh.update()
        uv = mesh.uv_layers.new(name='SceneryUV')
        colours = mesh.color_attributes.new(name='SceneryTint',type='BYTE_COLOR',domain='CORNER')
        for poly,coords,material,colour in zip(mesh.polygons,self.uvs,self.face_materials,self.colours):
            poly.material_index = material
            for loop,value in zip(poly.loop_indices,coords):
                uv.data[loop].uv = value
                colours.data[loop].color = colour
        for role in self.roles:
            mesh.materials.append(MATS[role])
        obj = bpy.data.objects.new(name,mesh)
        col.objects.link(obj)
        return obj


SPRAYS = [(30,35,450,155),(20,235,560,425),(30,505,495,760),(20,835,505,930),
          (520,80,960,160),(600,220,940,320),(595,355,985,445),(575,520,1000,645),
          (560,655,1000,705),(575,815,975,930)]


def pine(seed, height, far=False):
    rng = random.Random(seed)
    geo = Geometry(['BarkFir','Needles'])
    geo.tube((0,0,0),(0,0,height*.99),height*.023,height*.002,4 if far else 7,'BarkFir')
    # Opaque dark canopy cores keep a complete silhouette with very few cards.
    # They share the trunk surface/material, preserving two draws per tree.
    for tier in range(4 if far else 6):
        t=tier/(3 if far else 5)
        z=height*(.10+t*.72)
        radius=height*(.27*(1-t)+.045)
        sides=5 if far else 7
        tip=Vector((0,0,z+height*(.34-.12*t)))
        for k in range(sides):
            a,b=math.tau*k/sides+seed*.3,math.tau*(k+1)/sides+seed*.3
            p0=Vector((math.cos(a)*radius,math.sin(a)*radius,z))
            p1=Vector((math.cos(b)*radius,math.sin(b)*radius,z))
            geo.face([p0,p1,tip],[(k/sides,0),((k+1)/sides,0),((k+.5)/sides,1)],'BarkFir',(.23,.56,.18,1))
    tiers = 5 if far else 10
    for tier in range(tiers):
        t = tier/(tiers-1)
        z = height*(.12+t*.82)
        reach = height*(.28*(1-t)**.85+.025)
        count = (4 if far else 7)-round(t*(1 if far else 3))
        phase = rng.random()*math.tau
        for branch in range(count):
            yaw = phase+math.tau*branch/count
            length = reach*rng.uniform(.92,1.2)
            axis = Vector((math.cos(yaw),math.sin(yaw),-.25+.5*t)).normalized()
            side = axis.cross(Vector((0,0,1))).normalized()
            up = side.cross(axis).normalized()
            rect = SPRAYS[rng.randrange(len(SPRAYS))]
            u0,v0,u1,v1 = [n/1024 for n in rect]
            width = length*(v1-v0)/(u1-u0)*(1.8 if far else 1.4)
            centre = Vector((0,0,z))+axis*length*.5
            for fan in range(1 if far else 2):
                lateral = (side if fan == 0 else up)*width*.5
                geo.face([centre-axis*length*.5-lateral,centre+axis*length*.5-lateral,
                          centre+axis*length*.5+lateral,centre-axis*length*.5+lateral],
                         [(u0,v1),(u1,v1),(u1,v0),(u0,v0)],'Needles',(.78,.88,.72,1))
    return geo


def leaf_cluster(geo, rng, centre, radii, count, size, role='Leaves'):
    centre,radii = Vector(centre),Vector(radii)
    for _ in range(count):
        direction = Vector((rng.gauss(0,1),rng.gauss(0,1),rng.gauss(0,1))).normalized()
        distance = rng.random()**.28
        pos = centre+Vector((direction.x*radii.x,direction.y*radii.y,direction.z*radii.z))*distance
        normal = (direction+Vector((0,0,.6))).normalized()
        side = normal.cross(Vector((0,0,1)) if abs(normal.z)<.95 else Vector((1,0,0))).normalized()
        up = side.cross(normal).normalized()
        cell = rng.randrange(6)
        u,v = (cell%3)/3,(cell//3)/2
        scale = size*rng.uniform(.8,1.2)
        geo.card(pos,side*scale*.5,up*scale*.5,(u,v,u+1/3,v+.5),role,.72+.24*(pos.z-centre.z+radii.z)/(2*radii.z))


def broadleaf(seed, height, far=False):
    rng = random.Random(seed)
    geo = Geometry(['BarkOak','Leaves'])
    lean = height*rng.uniform(-.04,.04)
    geo.tube((0,0,0),(lean,0,height*.65),height*.036,height*.009,4 if far else 7,'BarkOak')
    if not far:
        for k in range(3):
            yaw = k*math.tau/3+seed
            geo.tube((lean*.6,0,height*.43),(math.cos(yaw)*height*.2,math.sin(yaw)*height*.2,height*.72),height*.014,height*.004,4,'BarkOak')
    core=bmesh.new()
    bmesh.ops.create_icosphere(core,subdivisions=1,radius=1)
    for face in core.faces:
        points=[Vector((v.co.x*height*.22+lean,v.co.y*height*.21,v.co.z*height*.22+height*.72)) for v in face.verts]
        geo.face(points,[(p.x/height,p.z/height) for p in points],'BarkOak',(.32,.65,.20,1))
    core.free()
    leaf_cluster(geo,rng,(lean,0,height*.72),(height*.32,height*.29,height*.28),26 if far else 120,height*(.23 if far else .125))
    return geo


def shrub(seed, height, far=False):
    rng = random.Random(seed)
    geo = Geometry(['Leaves'])
    leaf_cluster(geo,rng,(0,0,height*.48),(height*.58,height*.48,height*.45),20 if far else 72,height*(.45 if far else .28))
    return geo


def grass(seed, height, far=False):
    rng = random.Random(seed)
    geo = Geometry(['Grass'])
    roots = [.53,.52,.49,.72,.52,.52,.50,.51,.49]
    for card in range(4 if far else 12):
        cell = rng.randrange(9)
        u,v = (cell%3)/3,(cell//3)/3
        h = height*rng.uniform(.8,1.05)
        width = h*rng.uniform(.9,1.2)
        yaw = card*math.pi/(4 if far else 12)+rng.uniform(-.2,.2)
        direction = Vector((math.cos(yaw),math.sin(yaw),0))
        base = Vector((rng.uniform(-.25,.25)*height,rng.uniform(-.25,.25)*height,0))
        left,right = base-direction*width*roots[cell],base+direction*width*(1-roots[cell])
        geo.face([left,right,right+Vector((0,0,h)),left+Vector((0,0,h))],
                 [(u,v+1/3),(u+1/3,v+1/3),(u+1/3,v),(u,v)],'Grass',(.88,.96,.75,1))
    return geo


def stone(seed, variant, far=False, cliff=False):
    geo = Geometry(['Stone'])
    rng = random.Random(seed * 31 + variant * 17)
    if not cliff:
        # Planar-cleaved angular crag block: slice an icosphere against deterministic fracture planes
        # so every boulder has flat cleavage faces, sharp ridge edges and facet contrast instead of a potato shape.
        planes = []
        for k in range(9):
            yaw = math.tau * k / 9.0 + rng.uniform(-0.28, 0.28)
            pitch = rng.uniform(-0.55, 0.78)
            nx = math.cos(pitch) * math.cos(yaw)
            ny = math.cos(pitch) * math.sin(yaw)
            nz = math.sin(pitch)
            planes.append((Vector((nx, ny, nz)).normalized(), rng.uniform(0.58, 0.80)))
        planes.append((Vector((0.22 * (variant - 1.5), 0.18, 1.0)).normalized(), 0.64))
        bm = bmesh.new()
        bmesh.ops.create_icosphere(bm, subdivisions=2 if far else 3, radius=1.08)
        scales = [(6.5, 4.4, 4.8), (8.2, 3.8, 3.4), (5.4, 6.2, 6.4), (9.6, 4.2, 4.1)][variant]
        def sculpt(co):
            p = Vector((co.x, co.y, co.z))
            for normal, dist in planes:
                over = p.dot(normal) - dist
                if over > 0:
                    p -= normal * (over * 0.92)
            # Pinch upper Z slightly into a sharp ridge spine along X.
            if p.z > 0.1:
                p.y *= max(0.38, 1.0 - 0.48 * p.z)
            return Vector((p.x * scales[0], p.y * scales[1], max(p.z * scales[2], -scales[2] * .62) + scales[2] * .56))
        for face in bm.faces:
            points = [sculpt(v.co) for v in face.verts]
            e1, e2 = points[1] - points[0], points[2] - points[0]
            cross = e1.cross(e2)
            normal = cross.normalized() if cross.length > 1e-6 else Vector((0, 0, 1))
            def coords(p):
                return (p.x/6.5, p.y/6.5) if abs(normal.z) > .65 else ((p.y/6.5, p.z/6.5) if abs(normal.x) > abs(normal.y) else (p.x/6.5, p.z/6.5))
            z_avg = sum(p.z for p in points) / len(points)
            sun = max(-0.32, min(0.34, normal.x * -0.42 + normal.y * -0.35 + normal.z * 0.58))
            tone = max(0.38, min(0.96, 0.72 + sun * 0.44 + (0.08 if normal.z > 0.55 else (-0.14 if normal.z < -0.1 else 0.0))))
            if z_avg < 0.2:
                tone *= 0.78
            geo.face(points, [coords(p) for p in points], 'Stone', (min(0.98, tone * 1.02), tone, tone * 0.94, 1))
        bm.free()
    else:
        segments = 8 if far else 16
        # Chunky stepped cliff buttress (no curved banana thin blades): solid rock depth + angular dogleg facets.
        rings = [(-3.4, 1.08, 0.0), (0.0, 1.05, 0.0), (4.6, 0.94, 0.3), (5.2, 1.02, 0.25),
                 (9.8, 0.86, 0.65), (10.5, 0.94, 0.6), (16.2, 0.66, 1.1)]
        if far:
            rings = [rings[i] for i in [0, 1, 3, 5, 6]]
        buttress = [rng.uniform(0.80, 1.18) for _ in range(16)]
        crest_jag = [rng.uniform(-1.7, 2.0) for _ in range(16)]
        vertices = []
        for ring, (z, scale, lean) in enumerate(rings):
            t = max(0.0, z / 16.2)
            for k in range(segments):
                j = k * (16 // segments)
                angle = math.tau * j / 16
                c, s = math.cos(angle), math.sin(angle)
                rib = buttress[j] * (1.0 + 0.11 * (1.0 - 2.0 * abs(math.sin(angle * 3 + seed))))
                x = math.copysign(abs(c) ** .68, c) * (13.5 + variant * 1.3) * scale * rib
                scarp = 0.78 if s > 0 else 1.15
                y = math.copysign(abs(s) ** .72, s) * (7.2 + variant * .65) * scale * scarp * (1.0 - 0.24 * t) + lean
                if variant == 1:
                    y += (2.2 - 2.6 * abs(x) / 14.0)  # Angular chevron prow instead of a curved banana fin!
                elif variant == 2:
                    y += max(0.0, 1.0 - abs(x - 2.5) / 9.0) * 3.2
                elif variant == 3:
                    x += z * .18
                zf = z + (crest_jag[j] * (t ** 1.15)) + (1.1 - 1.5 * abs(c)) * (t ** 1.4)
                vertices.append(Vector((x, y, zf)))
        polygons = []
        for ring in range(len(rings) - 1):
            for k in range(segments):
                a = ring * segments + k
                b = ring * segments + (k + 1) % segments
                polygons.append([a, b, b + segments, a + segments])
        polygons.append(list(reversed(range(segments))))
        # Triangulate the top cap along the long X ridge spine instead of one curved 16-gon!
        top = (len(rings) - 1) * segments
        for k in range(segments // 2 - 1):
            a, b = top + k, top + k + 1
            c_idx, d_idx = top + (segments - 1 - k), top + (segments - 2 - k)
            if a == d_idx or b == c_idx:
                break
            polygons.append([a, b, d_idx, c_idx] if b != d_idx else [a, b, c_idx])
        polygons.append([top + segments // 2 - 1, top + segments // 2, top + segments // 2 + 1])
        polygons.append([top, top + segments - 1, top + 1])
        for polygon in polygons:
            points = [vertices[i] for i in polygon]
            cross = (points[1] - points[0]).cross(points[2] - points[0])
            n = cross.normalized() if cross.length > 1e-6 else Vector((0, 0, 1))
            coords = [(p.x/7.5, p.y/7.5) if abs(n.z) > .65 else ((p.y/7.5, p.z/7.5) if abs(n.x) > abs(n.y) else (p.x/7.5, p.z/7.5)) for p in points]
            z_avg = sum(p.z for p in points) / len(points)
            sun = max(-0.35, min(0.35, n.x * -0.38 + n.y * -0.45 + n.z * 0.55))
            strata = 0.06 * math.sin(z_avg * 1.7 + variant)
            tone = max(0.34, min(0.95, 0.68 + sun * 0.44 + strata + (0.12 if z_avg > 11.0 else 0.0) + (-0.15 if n.z < -0.08 else 0.0)))
            if z_avg < -0.3:
                tone *= 0.72
            geo.face(points, coords, 'Stone', (min(0.98, tone * 1.03), tone, tone * 0.93, 1))
    return geo


def externalise_textures(path):
    """Keep GLB geometry self-contained, referencing the project's shared PNGs.

    Remove embedded image buffer payloads rather than duplicating texture bytes
    for every variant. This is standard glTF: GLBs may reference external images.
    """
    raw=path.read_bytes()
    json_size=struct.unpack_from('<I',raw,12)[0]
    doc=json.loads(raw[20:20+json_size])
    start=20+json_size
    binary=raw[start+8:] if start<len(raw) else b''
    image_views=set()
    for img in doc.get('images',[]):
        name=Path(img.get('name','')).stem
        filename=next((f for f in TEXTURES.values() if Path(f).stem==name),None)
        if filename is None:
            raise ValueError(f'Unexpected image {img}')
        if 'bufferView' in img:
            image_views.add(img['bufferView'])
        img.clear()
        img['uri']='../../../third_party/ambientcg/'+filename
    views,remap,new_bin=[],{},bytearray()
    for i,view in enumerate(doc.get('bufferViews',[])):
        if i in image_views:
            continue
        remap[i]=len(views)
        offset=view.get('byteOffset',0)
        new_bin.extend(b'\0'*((-len(new_bin))%4))
        new_view=dict(view,byteOffset=len(new_bin))
        new_bin.extend(binary[offset:offset+view['byteLength']])
        views.append(new_view)
    for accessor in doc.get('accessors',[]):
        if 'bufferView' in accessor:
            accessor['bufferView']=remap[accessor['bufferView']]
    for mat in doc.get('materials',[]):
        role=mat.get('name','').split('_')[-1]
        if role in ['Needles','Leaves','Grass']:
            mat['alphaMode']='MASK'
            mat['alphaCutoff']=.3 if role=='Needles' else .4
            mat['doubleSided']=True
        else:
            mat['alphaMode']='OPAQUE'
    doc['bufferViews']=views
    doc['buffers']=[{'byteLength':len(new_bin)}]
    encoded=json.dumps(doc,separators=(',',':')).encode()
    encoded+=b' '*((-len(encoded))%4)
    new_bin+=b'\0'*((-len(new_bin))%4)
    length=12+8+len(encoded)+8+len(new_bin)
    path.write_bytes(struct.pack('<III',0x46546C67,2,length)+struct.pack('<II',len(encoded),0x4E4F534A)+encoded+struct.pack('<II',len(new_bin),0x004E4942)+new_bin)
    return doc


specs=[]
for v,h in enumerate([13,12,15,10.5]):
    specs.append((f'pine_{v+1:02}','conifer',h,lambda far,v=v,h=h:pine(103+v,h,far)))
for v,h in enumerate([10,9,11,8.5]):
    specs.append((f'broadleaf_{v+1:02}','broadleaf',h,lambda far,v=v,h=h:broadleaf(211+v,h,far)))
for v,h in enumerate([2.4,1.6]):
    specs.append((f'shrub_{v+1:02}','shrub',h,lambda far,v=v,h=h:shrub(307+v,h,far)))
for v,h in enumerate([2.6,1.9]):
    specs.append((f'grass_{v+1:02}','grass',h,lambda far,v=v,h=h:grass(401+v,h,far)))
for v in range(4):
    specs.append((f'boulder_{v+1:02}','boulder',None,lambda far,v=v:stone(503+v,v,far)))
for v in range(4):
    specs.append((f'cliff_{v+1:02}','cliff',None,lambda far,v=v:stone(601+v,v,far,True)))

manifest={'status':'authored; pending integration after parallel gameplay task',
          'coordinate_system':'metres; Blender Z up, glTF/Godot Y up',
          'source':'art_source/terrain/scenery_library.blend',
          'textures':'shared existing ambientCG CC0 PNGs; external glTF image URIs',
          'animation':'none; static foliage', 'assets':[]}
all_objects=[]
layout_counts={}
for index,(name,kind,target_height,build) in enumerate(specs):
    objects=[]
    entry={'id':name,'kind':kind,'path':f'assets/models/terrain/scenery_library/{name}.glb',
           'target_height_m':target_height,'lods':{}}
    for far in [False,True]:
        suffix='Far' if far else 'Near'
        obj=build(far).object(name+'_'+suffix)
        obj.data.calc_loop_triangles()
        obj['triangle_count']=len(obj.data.loop_triangles)
        entry['lods'][suffix.lower()]={'node':obj.name,'triangles':obj['triangle_count'],
                                      'surfaces':len(obj.data.materials),
                                      'dimensions_m':list(obj.dimensions)}
        objects.append(obj)
    for selected in bpy.context.selected_objects:
        selected.select_set(False)
    for obj in objects:
        obj.select_set(True)
    bpy.context.view_layer.objects.active=objects[0]
    path=DEST/(name+'.glb')
    bpy.ops.export_scene.gltf(filepath=str(path),export_format='GLB',use_selection=True,
                             use_active_scene=True,export_materials='EXPORT',
                             export_vertex_color='NAME',export_vertex_color_name='SceneryTint',export_all_vertex_colors=False,
                             export_cameras=False,export_lights=False,export_animations=False)
    doc=externalise_textures(path)
    entry['bytes']=path.stat().st_size
    entry['materials']=[m.get('name') for m in doc.get('materials',[])]
    entry['texture_uris']=[i['uri'] for i in doc.get('images',[])]
    manifest['assets'].append(entry)
    group = 'trees' if kind in ['conifer','broadleaf'] else ('understory' if kind in ['shrub','grass'] else kind)
    ordinal=layout_counts.get(group,0)
    layout_counts[group]=ordinal+1
    spacing,y,row_step={'trees':(22,0,28),'understory':(16,70,16),'boulder':(28,112,26),'cliff':(38,168,30)}[group]
    for row,obj in enumerate(objects):
        obj.location=(ordinal*spacing,y+row*row_step,0)
    all_objects.extend(objects)

scene.world=bpy.data.worlds.get('SceneryLibraryWorld') or bpy.data.worlds.new('SceneryLibraryWorld')
scene.world.color=(.3,.3,.3)
for obj in bpy.context.selected_objects:
    obj.select_set(False)
for obj in all_objects:
    obj.select_set(True)
bpy.context.view_layer.objects.active=all_objects[0]
if bpy.context.screen:
    for area in bpy.context.screen.areas:
        if area.type=='VIEW_3D':
            area.spaces.active.shading.type='MATERIAL'
            area.spaces.active.region_3d.view_location=Vector((80,80,7))
            area.spaces.active.region_3d.view_distance=210
(DEST/'manifest.json').write_text(json.dumps(manifest,indent=2),encoding='utf-8')
bpy.ops.wm.save_as_mainfile(filepath=str(ROOT/'art_source/terrain/scenery_library.blend'))
result={'blend':bpy.data.filepath,'assets':len(specs),'triangles':{a['id']:{k:v['triangles'] for k,v in a['lods'].items()} for a in manifest['assets']},
        'glb_total_bytes':sum(a['bytes'] for a in manifest['assets'])}

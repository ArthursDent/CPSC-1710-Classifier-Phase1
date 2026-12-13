# Mobile Radar (MR), 2026-12-12: kitbash of the Military_pack `Truck.fbx` chassis (shared with cargo/delivery
# trucks; tent removed) + equipment shelter, generator, leveling jacks and a turning planar-array radar head.
# Added parts sample the truck's own 2K atlas so they match the pack style. Headless:
#   blender -b --python art_source/vehicles/mobile_radar_build.py
# Needs the gitignored pack source and textures (see assets/third_party/military_pack/SOURCE.md).
# Output: assets/models/vehicles/mobile_radar.glb / _lod1.glb with MR_Hull and MR_Turret (radar head yaws about +Y).
import bpy, bmesh, math, os
from mathutils import Vector, Matrix, Euler

BASE = r"c:\dev\Modern Drone RTS"
SRC = os.path.join(BASE, r"outputs\military_pack_source\Vehicle\Models\Truck.fbx")
TEX = os.path.join(BASE, r"outputs\military_pack_work\textures")
OUT = os.path.join(BASE, r"assets\models\vehicles")
LOD_TRIS = {0: 3950, 1: 1280}
# Atlas windows (u0, v0, u1, v1) in cargo_truck_albedo: paneled camo shelter wall, flat olive, flat dark steel.
PANEL = (0.236, 0.652, 0.314, 0.850)
OLIVE = (0.082, 0.379, 0.105, 0.402)
STEEL = (0.442, 0.505, 0.464, 0.526)
PIVOT = Vector((0.0, 2.25, 3.05))  # radar turntable, over the rear of the bed


def tri_count(o):
    return sum(len(p.vertices) - 2 for p in o.data.polygons)


def decimate(o, target):
    if tri_count(o) <= target:
        return
    m = o.modifiers.new("Decimate", 'DECIMATE')
    m.ratio = max(0.05, min(0.98, target / tri_count(o)))
    m.use_collapse_triangulate = True
    bpy.context.view_layer.objects.active = o
    bpy.ops.object.modifier_apply(modifier=m.name)


def atlas_material():
    mat = bpy.data.materials.new("M_MR_Atlas")
    nt = mat.node_tree
    nt.nodes.clear()
    bsdf = nt.nodes.new("ShaderNodeBsdfPrincipled")
    nt.links.new(bsdf.outputs["BSDF"], nt.nodes.new("ShaderNodeOutputMaterial").inputs["Surface"])

    def img(kind, color):
        n = nt.nodes.new("ShaderNodeTexImage")
        n.image = bpy.data.images.load(os.path.join(TEX, f"cargo_truck_{kind}.png"))
        if not color:
            n.image.colorspace_settings.name = 'Non-Color'
        n.image.pack()
        return n
    nt.links.new(img("albedo", True).outputs["Color"], bsdf.inputs["Base Color"])
    sep = nt.nodes.new("ShaderNodeSeparateColor")
    nt.links.new(img("orm", False).outputs["Color"], sep.inputs["Color"])
    nt.links.new(sep.outputs["Green"], bsdf.inputs["Roughness"])
    nt.links.new(sep.outputs["Blue"], bsdf.inputs["Metallic"])
    nm = nt.nodes.new("ShaderNodeNormalMap")
    nm.inputs["Strength"].default_value = 0.65
    nt.links.new(img("normal", False).outputs["Color"], nm.inputs["Color"])
    nt.links.new(nm.outputs["Normal"], bsdf.inputs["Normal"])
    return mat


class Parts:
    """Boxes/cylinders in one bmesh; each face's UVs are stretched over its atlas window."""
    def __init__(self):
        self.bm = bmesh.new()
        self.uv = self.bm.loops.layers.uv.verify()

    def _place(self, verts, loc, rot, scale, window):
        m = Matrix.Translation(loc) @ Euler(rot).to_matrix().to_4x4() @ Matrix.Diagonal((*scale, 1.0))
        bmesh.ops.transform(self.bm, matrix=m, verts=verts)
        faces = {f for v in verts for f in v.link_faces}
        for f in faces:
            n = f.normal
            axes = [i for i in range(3) if i != max(range(3), key=lambda i: abs(n[i]))]
            co = [l.vert.co for l in f.loops]
            lo = [min(c[a] for c in co) for a in axes]
            hi = [max(c[a] for c in co) for a in axes]
            for l in f.loops:
                s = [(l.vert.co[a] - lo[k]) / max(hi[k] - lo[k], 1e-6) for k, a in enumerate(axes)]
                l[self.uv].uv = (window[0] + s[0] * (window[2] - window[0]), window[1] + s[1] * (window[3] - window[1]))

    def box(self, size, loc, window=OLIVE, rot=(0, 0, 0)):
        self._place(bmesh.ops.create_cube(self.bm, size=1.0)["verts"], Vector(loc), rot, size, window)

    def cyl(self, radius, depth, loc, window=STEEL, rot=(0, 0, 0), segs=10):
        v = bmesh.ops.create_cone(self.bm, cap_ends=True, segments=segs, radius1=radius, radius2=radius, depth=1.0)["verts"]
        self._place(v, Vector(loc), rot, (1.0, 1.0, depth), window)

    def object(self, name, mat):
        bmesh.ops.recalc_face_normals(self.bm, faces=self.bm.faces)
        me = bpy.data.meshes.new(name)
        self.bm.to_mesh(me)
        self.bm.free()
        me.materials.append(mat)
        o = bpy.data.objects.new(name, me)
        bpy.context.scene.collection.objects.link(o)
        return o


def hull_kit(mat, lod):
    p = Parts()
    segs = 10 if lod == 0 else 6
    # Equipment shelter on the front of the bed, with a door, A/C unit and roof whips.
    p.box((2.45, 2.5, 1.15), (0, -0.25, 2.33), PANEL)
    p.box((0.04, 0.8, 0.95), (1.24, -0.1, 2.28), OLIVE)
    p.box((1.2, 0.35, 0.5), (0, -1.55, 2.6), STEEL)
    for x in (0.85, -0.85):
        p.cyl(0.025, 1.3, (x, 0.75, 3.55), STEEL, segs=4)
    # Generator beside the radar platform.
    p.box((0.7, 0.9, 0.6), (-0.8, 1.45, 2.06), OLIVE)
    p.box((0.04, 0.6, 0.35), (-1.16, 1.45, 2.06), STEEL)
    # Leveling platform, four stabiliser jacks with pads, and the mast to the turntable.
    p.box((2.3, 1.55, 0.14), (0, 2.35, 1.83), OLIVE)
    for x in (1.25, -1.25):
        for y in (1.75, 3.0):
            p.box((0.14, 0.14, 1.4), (x, y, 1.05), STEEL)
            p.box((0.4, 0.4, 0.06), (x, y, 0.33), STEEL)
    p.cyl(0.32, 0.5, (PIVOT.x, PIVOT.y, 2.15), OLIVE, segs=segs)
    p.cyl(0.14, 0.7, (PIVOT.x, PIVOT.y, 2.7), STEEL, segs=segs)
    return p.object("MR_Kit_Tmp", mat)


def radar_head(mat, lod):
    """Built around the turntable pivot at the origin; the array faces -Y (the truck's front) at rest."""
    p = Parts()
    segs = 12 if lod == 0 else 6
    tilt = (math.radians(-14), 0, 0)  # face tipped up toward the sky
    p.cyl(0.42, 0.14, (0, 0, 0.07), STEEL, segs=segs)
    p.box((0.5, 0.5, 0.45), (0, 0.05, 0.36), OLIVE)
    p.box((2.7, 0.12, 1.35), (0, -0.1, 1.15), PANEL, tilt)          # planar array
    p.box((2.5, 0.06, 1.15), (0, -0.18, 1.15), STEEL, tilt)          # radome face
    p.box((2.8, 0.25, 0.14), (0, 0.08, 0.55), OLIVE)                 # lower back frame
    p.box((0.14, 0.4, 1.3), (0, 0.22, 1.1), OLIVE, tilt)             # spine
    p.box((2.1, 0.1, 0.16), (0, -0.25, 1.98), STEEL, tilt)           # IFF bar on top
    if lod == 0:
        for x in (1.0, -1.0):
            p.box((0.1, 0.35, 1.1), (x, 0.15, 1.1), OLIVE, tilt)     # side braces
    return p.object("MR_Head_Tmp", mat)


def join(objs, name):
    bpy.ops.object.select_all(action='DESELECT')
    for o in objs:
        world = o.matrix_world.copy()
        o.parent = None  # the FBX root carries a 0.01 scale; never leave its inverse in the joined mesh
        o.data.transform(world)
        o.matrix_world = Matrix.Identity(4)
        o.select_set(True)
    bpy.context.view_layer.objects.active = objs[0]
    if len(objs) > 1:
        bpy.ops.object.join()
    o = bpy.context.view_layer.objects.active
    o.name = o.data.name = name
    for poly in o.data.polygons:
        poly.use_smooth = False
    return o


def build(lod):
    bpy.ops.wm.read_factory_settings(use_empty=True)
    bpy.ops.import_scene.fbx(filepath=SRC)
    bpy.context.view_layer.update()
    for o in list(bpy.data.objects):
        if o.name == "tent":
            bpy.data.objects.remove(o, do_unlink=True)
    meshes = [o for o in bpy.data.objects if o.type == 'MESH']
    ws = [o.matrix_world @ v.co for o in meshes for v in o.data.vertices]
    shift = Matrix.Translation((-0.5 * (min(w.x for w in ws) + max(w.x for w in ws)), 0.0, -min(w.z for w in ws)))
    for r in [o for o in bpy.data.objects if o.parent is None]:
        r.matrix_world = shift @ r.matrix_world  # front is -Y already, like cargo_truck
    bpy.context.view_layer.update()
    wheels = [o for o in meshes if "wheel" in o.name.lower()]
    for w in wheels:
        decimate(w, (900 if lod == 0 else 280) // len(wheels))
    mat = atlas_material() if lod == 0 else bpy.data.materials.new("M_MR_LOD1")
    kit = hull_kit(mat, lod)
    kit.data.uv_layers[0].name = meshes[0].data.uv_layers[0].name  # join merges UV layers by name
    meshes.append(kit)
    hull = join(meshes, "MR_Hull_Mesh")
    hull.data.materials.clear()
    hull.data.materials.append(mat)
    head = radar_head(mat, lod)
    decimate(hull, LOD_TRIS[lod] - tri_count(head))
    for o in list(bpy.data.objects):
        if o not in (hull, head):
            bpy.data.objects.remove(o, do_unlink=True)
    root = bpy.data.objects.new("MobileRadar_Root", None)
    hull_e = bpy.data.objects.new("MR_Hull", None)
    turret_e = bpy.data.objects.new("MR_Turret", None)
    for e in (root, hull_e, turret_e):
        bpy.context.scene.collection.objects.link(e)
    hull_e.parent = root
    hull.parent = hull_e
    turret_e.parent = hull_e
    turret_e.location = PIVOT
    head.parent = turret_e
    bpy.context.view_layer.update()
    path = os.path.join(OUT, "mobile_radar%s.glb" % ("" if lod == 0 else "_lod1"))
    bpy.ops.export_scene.gltf(filepath=path, export_format='GLB', export_yup=True,
                              export_materials='EXPORT' if lod == 0 else 'NONE', export_image_format='AUTO')
    print(f"[mobile_radar LOD{lod}] hull={tri_count(hull)} head={tri_count(head)} -> {os.path.basename(path)}")


build(0)
build(1)

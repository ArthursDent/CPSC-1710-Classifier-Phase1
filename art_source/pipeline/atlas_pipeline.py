"""Shared Blender pipeline for game unit models (first used on the Apache, 2026-11-21).

Run inside Blender through the MCP `execute_blender_code` tool:

    ROOT = "<this repo's folder>/"
    exec(open(ROOT + "art_source/pipeline/atlas_pipeline.py").read())
    result = unwrap_atlas("Abrams", body_mats=["M_AB_Body"])
    result = bake_textures("Abrams", "Abrams_Root", "AB", body_mats=["M_AB_Body"], soot=[(0, 3.5, 2.0)])
    result = finalize("Abrams", "AB")
    save()                                   # Python edits do not mark the file dirty; always save explicitly
    result = export_glb("Abrams", "Abrams_Root", groups, out_path)   # joins, exports, then reverts the .blend

Modelling conventions the functions rely on:
  * One collection per unit, every object parented (directly or not) under an empty `<Unit>_Root` at the origin.
  * Real scale in metres, front toward -Y, ground at Z=0 (glTF export turns this into Godot +Z front).
  * Each part has one material. Materials named in `body_mats` get the woodland camo; every other material keeps its
    Principled Base Color. A material whose name contains "Glass" becomes dark glossy glass. Roughness comes from the
    `rough` dict (material name -> value), else 0.08 for glass and 0.6 otherwise.
"""
import bpy, os, time

GREEN = (0.075, 0.11, 0.045, 1)
BROWN = (0.15, 0.085, 0.035, 1)
BLACK = (0.012, 0.012, 0.010, 1)


def _view3d():
    if bpy.context.screen:
        for a in bpy.context.screen.areas:
            if a.type == 'VIEW_3D':
                return a, next(r for r in a.regions if r.type == 'WINDOW')
    return None, None


def _ctx(area, region, **kw):
    if area is not None:
        kw["area"] = area
        kw["region"] = region
    return bpy.context.temp_override(**kw)


def _select_only(objs, active=None):
    vl = bpy.context.view_layer
    for o in vl.objects:
        try:
            o.select_set(False)
        except Exception:
            pass
    for o in objs:
        o.select_set(True)
    vl.objects.active = active or (objs[0] if objs else None)


def _meshes(col_name):
    return [o for o in bpy.data.collections[col_name].all_objects if o.type == 'MESH']


def _object_mode():
    area, region = _view3d()
    with _ctx(area, region):
        if bpy.context.object and bpy.context.object.mode != 'OBJECT':
            bpy.ops.object.mode_set(mode='OBJECT')


def save():
    bpy.ops.wm.save_mainfile()
    return {"saved": bpy.data.filepath}


def unwrap_atlas(col_name, body_mats, small_scale=0.35, margin=0.006):
    """All parts onto one UV layout "UVAtlas"; camo parts at full texel density, the rest scaled down."""
    _object_mode()
    meshes = _meshes(col_name)
    for o in meshes:
        uvl = o.data.uv_layers
        new = uvl.get("UVAtlas") or uvl.new(name="UVAtlas")
        uvl.active = new
        new.active_render = True
    ts = bpy.context.scene.tool_settings
    prev_sync = ts.use_uv_select_sync
    ts.use_uv_select_sync = True
    area, region = _view3d()
    _select_only(meshes)
    with _ctx(area, region):
        bpy.ops.object.mode_set(mode='EDIT')
        bpy.ops.mesh.select_all(action='SELECT')
        bpy.ops.uv.smart_project(angle_limit=1.15192, island_margin=0.0, scale_to_bounds=False)
        bpy.ops.object.mode_set(mode='OBJECT')
    for o in meshes:
        if o.data.materials[0].name not in body_mats:
            for d in o.data.uv_layers["UVAtlas"].data:
                d.uv = d.uv * small_scale
    with _ctx(area, region):
        bpy.ops.object.mode_set(mode='EDIT')
        bpy.ops.mesh.select_all(action='SELECT')
        bpy.ops.uv.pack_islands(rotate=True, scale=True, margin=margin)
        bpy.ops.object.mode_set(mode='OBJECT')
    ts.use_uv_select_sync = prev_sync
    _select_only([])
    return {"parts": len(meshes)}


def _build_bake_material(src, root, body, rough, target_col, target_orm, camo_scale, soot, panel, pbr_textures=None):
    """Copy of `src` whose emission is the final baked colour (or the ORM constant, switched later)."""
    m = src.copy()
    m.name = "TMP_BAKE_" + src.name
    nt = m.node_tree
    N, L = nt.nodes, nt.links
    base = (0.5, 0.5, 0.5, 1)
    old = src.node_tree.nodes.get("Principled BSDF") if src.node_tree else None
    if old:
        base = tuple(old.inputs["Base Color"].default_value)
    N.clear()
    out = N.new("ShaderNodeOutputMaterial")
    em = N.new("ShaderNodeEmission")
    L.new(em.outputs[0], out.inputs["Surface"])
    geo = N.new("ShaderNodeNewGeometry")

    def put(sock, v):
        if isinstance(v, (int, float)):
            sock.default_value = v
        elif isinstance(v, tuple):
            sock.default_value = v if len(v) == 4 else (*v, 1)
        else:
            L.new(v, sock)

    def math(op, a, b=None):
        n = N.new("ShaderNodeMath")
        n.operation = op
        put(n.inputs[0], a)
        if b is not None:
            put(n.inputs[1], b)
        return n.outputs[0]

    def mrange(v, fmin, fmax, tmin=0.0, tmax=1.0, smooth=False):
        n = N.new("ShaderNodeMapRange")
        n.clamp = True
        if smooth:
            n.interpolation_type = 'SMOOTHSTEP'
        L.new(v, n.inputs["Value"])
        for k, x in (("From Min", fmin), ("From Max", fmax), ("To Min", tmin), ("To Max", tmax)):
            n.inputs[k].default_value = x
        return n.outputs["Result"]

    def mix(a, b, fac, blend='MIX'):
        n = N.new("ShaderNodeMix")
        n.data_type = 'RGBA'
        n.blend_type = blend
        n.clamp_result = True
        put(n.inputs["A"], a)
        put(n.inputs["B"], b)
        put(n.inputs["Factor"], fac)
        return n.outputs["Result"]

    tc = N.new("ShaderNodeTexCoord")
    tc.object = root
    if body:
        def blobs(scale, w, thresh):
            nz = N.new("ShaderNodeTexNoise")
            nz.noise_dimensions = '4D'
            for k, v in (("Scale", scale), ("W", w), ("Detail", 3.0), ("Roughness", 0.55), ("Distortion", 0.6)):
                nz.inputs[k].default_value = v
            L.new(tc.outputs["Object"], nz.inputs["Vector"])
            return math('GREATER_THAN', nz.outputs["Fac"], thresh)
        c = mix(GREEN, BROWN, blobs(camo_scale, 0.0, 0.52))
        c = mix(c, BLACK, blobs(camo_scale * 1.4, 7.3, 0.60))
        if soot:
            s = None
            for p in soot:
                d = N.new("ShaderNodeVectorMath")
                d.operation = 'DISTANCE'
                L.new(tc.outputs["Object"], d.inputs[0])
                d.inputs[1].default_value = p
                v = mrange(d.outputs["Value"], 0.25, 1.5, 1.0, 0.0, smooth=True)
                s = v if s is None else math('MAXIMUM', s, v)
            c = mix(c, (0.015, 0.014, 0.012), math('MULTIPLY', s, 0.8))
        if panel:
            spacing, offset, spine_zmin = panel
            sep = N.new("ShaderNodeSeparateXYZ")
            L.new(tc.outputs["Object"], sep.inputs[0])
            v = math('DIVIDE', math('SUBTRACT', sep.outputs["Y"], offset), spacing)
            dist = math('MULTIPLY', math('ABSOLUTE', math('SUBTRACT', math('FRACT', math('ADD', v, 0.5)), 0.5)), spacing)
            lines = mrange(dist, 0.008, 0.02, 1.0, 0.0, smooth=True)
            if spine_zmin is not None:
                spine = mrange(math('ABSOLUTE', sep.outputs["X"]), 0.008, 0.02, 1.0, 0.0, smooth=True)
                spine = math('MULTIPLY', spine, mrange(sep.outputs["Z"], spine_zmin, spine_zmin + 0.1))
                lines = math('MAXIMUM', lines, spine)
            c = mix(c, (0.01, 0.012, 0.008), math('MULTIPLY', lines, 0.6))
    elif "Glass" in src.name:
        nz = N.new("ShaderNodeSeparateXYZ")
        L.new(geo.outputs["Normal"], nz.inputs[0])
        c = mix((0.012, 0.02, 0.024), (0.11, 0.15, 0.17), mrange(nz.outputs["Z"], 0.2, 1.0, smooth=True))
    else:
        n = N.new("ShaderNodeRGB")
        n.outputs[0].default_value = base
        c = n.outputs[0]
    metal = 0.0
    rough_sock = None
    if pbr_textures and not body and "Glass" not in src.name:
        # Triplanar box-projected CC0 PBR concrete/metal detail + ground-level weathering grime.
        is_metal = any(k in src.name for k in ("Steel", "Roof", "Dark", "Tank", "Metal", "Pipe", "Crane", "Solar"))
        mapping = N.new("ShaderNodeMapping")
        scale = 0.16 if is_metal else 0.11
        mapping.inputs["Scale"].default_value = (scale, scale, scale)
        L.new(tc.outputs["Object"], mapping.inputs["Vector"])
        tex_img = pbr_textures["metal"] if is_metal else pbr_textures["concrete_diff"]
        t = N.new("ShaderNodeTexImage")
        t.image = tex_img
        t.projection = 'BOX'
        t.projection_blend = 0.25
        L.new(mapping.outputs["Vector"], t.inputs["Vector"])
        c = mix(c, t.outputs["Color"], 0.34 if is_metal else 0.42, blend='OVERLAY')
        # Subtle ground-contact grime for the bottom 2.2 m above Z=0.
        sep_z = N.new("ShaderNodeSeparateXYZ")
        L.new(tc.outputs["Object"], sep_z.inputs[0])
        grime = mrange(sep_z.outputs["Z"], 0.0, 2.2, 0.28, 0.0, smooth=True)
        c = mix(c, (0.04, 0.038, 0.032), grime)
        if is_metal:
            metal = 0.55 if ("Steel" in src.name or "Pipe" in src.name or "Tank" in src.name) else 0.25
            rough = 0.44 if ("Steel" in src.name or "Tank" in src.name) else 0.58
        else:
            arm_img = pbr_textures.get("concrete_arm")
            if arm_img is not None:
                ta = N.new("ShaderNodeTexImage")
                ta.image = arm_img
                ta.projection = 'BOX'
                ta.projection_blend = 0.25
                L.new(mapping.outputs["Vector"], ta.inputs["Vector"])
                sep_arm = N.new("ShaderNodeSeparateColor")
                L.new(ta.outputs["Color"], sep_arm.inputs["Color"])
                rough_sock = mrange(sep_arm.outputs["Green"], 0.0, 1.0, 0.72, 0.96)
            else:
                rough = 0.88
    # Edge wear, then ambient occlusion (colour * remap(AO, 0.28..1)).
    bev = N.new("ShaderNodeBevel")
    bev.samples = 4 if pbr_textures else 8
    bev.inputs["Radius"].default_value = 0.025
    dot = N.new("ShaderNodeVectorMath")
    dot.operation = 'DOT_PRODUCT'
    L.new(bev.outputs["Normal"], dot.inputs[0])
    L.new(geo.outputs["Normal"], dot.inputs[1])
    c = mix(c, (0.10, 0.10, 0.085), math('MULTIPLY', mrange(dot.outputs["Value"], 0.995, 0.93, smooth=True), 0.35), blend='ADD')
    ao = N.new("ShaderNodeAmbientOcclusion")
    ao.samples = 6 if pbr_textures else 16
    ao.inputs["Distance"].default_value = 0.8
    grey = N.new("ShaderNodeCombineColor")
    aof = mrange(ao.outputs["AO"], 0.0, 1.0, 0.28, 1.0)
    for i in range(3):
        L.new(aof, grey.inputs[i])
    colour = mix(c, grey.outputs[0], 1.0, blend='MULTIPLY')
    orm = N.new("ShaderNodeCombineColor")
    orm.inputs[0].default_value = 1.0
    if rough_sock is not None:
        L.new(rough_sock, orm.inputs[1])
    else:
        orm.inputs[1].default_value = rough
    orm.inputs[2].default_value = metal
    for name, img in (("target_col", target_col), ("target_orm", target_orm)):
        t = N.new("ShaderNodeTexImage")
        t.name = name
        t.image = img
    return m, em, colour, orm.outputs[0]


def bake_textures(col_name, root_name, prefix, body_mats, soot=(), panel=(1.15, 0.37, None),
                  camo_scale=0.32, rough=None, size=1024, samples=32, pbr_textures=None):
    """Bake T_<prefix>_Atlas (camo/colours + AO + edge wear [+ soot, panel seams]) and T_<prefix>_ORM.

    panel = (spacing_m, offset_m, spine_zmin or None); pass None to skip panel seams. Choose the offset so no flat
    face perpendicular to Y sits within 2 cm of a seam plane (y = offset + k*spacing)."""
    rough = rough or {}
    scene, vl = bpy.context.scene, bpy.context.view_layer
    meshes = _meshes(col_name)
    root = bpy.data.objects[root_name]
    col_img = bpy.data.images.get(f"T_{prefix}_Atlas") or bpy.data.images.new(f"T_{prefix}_Atlas", size, size, alpha=False)
    orm_img = bpy.data.images.get(f"T_{prefix}_ORM") or bpy.data.images.new(f"T_{prefix}_ORM", size, size, alpha=False)
    orm_img.colorspace_settings.name = 'Non-Color'
    originals = {o.name: o.data.materials[0] for o in meshes}
    temps = {}
    for src in set(originals.values()):
        r = rough.get(src.name, 0.08 if "Glass" in src.name else 0.6)
        temps[src.name] = _build_bake_material(src, root, src.name in body_mats, r, col_img, orm_img,
                                               camo_scale, soot, panel, pbr_textures=pbr_textures)
    for o in meshes:
        o.data.materials[0] = temps[originals[o.name].name][0]

    def target(which):
        for m, em, colour, orm in temps.values():
            m.node_tree.links.new(colour if which == "target_col" else orm, em.inputs["Color"])
            N = m.node_tree.nodes
            for n in N:
                n.select = False
            N[which].select = True
            N.active = N[which]

    area, region = _view3d()
    _select_only(meshes)
    prev_engine, prev_samples = scene.render.engine, None
    scene.render.engine = 'CYCLES'
    prev_samples = scene.cycles.samples
    err = None
    t0 = time.time()
    try:
        with _ctx(area, region, active_object=meshes[0],
                  selected_objects=meshes, selected_editable_objects=meshes):
            scene.cycles.samples = samples
            target("target_col")
            bpy.ops.object.bake(type='EMIT', use_clear=True, margin=3)
            scene.cycles.samples = 1
            target("target_orm")
            bpy.ops.object.bake(type='EMIT', use_clear=True, margin=3)
    except Exception as e:
        err = str(e)
    finally:
        scene.render.engine = prev_engine
        scene.cycles.samples = prev_samples
        for o in meshes:
            o.data.materials[0] = originals[o.name]
        for m, *_ in temps.values():
            bpy.data.materials.remove(m)
        _select_only([])
    if not err:
        col_img.pack()
        orm_img.pack()
    return {"error": err, "seconds": round(time.time() - t0, 1), "materials": sorted(temps)}


def finalize(col_name, prefix):
    """Replace every part's material with M_<prefix>_Atlas (both textures) and drop the other UV layers."""
    m = bpy.data.materials.get(f"M_{prefix}_Atlas") or bpy.data.materials.new(f"M_{prefix}_Atlas")
    m.use_nodes = True
    N, L = m.node_tree.nodes, m.node_tree.links
    bsdf = N["Principled BSDF"]
    tex = N.get("Atlas") or N.new("ShaderNodeTexImage")
    tex.name = "Atlas"
    tex.image = bpy.data.images[f"T_{prefix}_Atlas"]
    tex.location = (bsdf.location.x - 350, bsdf.location.y)
    L.new(tex.outputs["Color"], bsdf.inputs["Base Color"])
    orm = N.get("ORM") or N.new("ShaderNodeTexImage")
    orm.name = "ORM"
    orm.image = bpy.data.images[f"T_{prefix}_ORM"]
    orm.location = (bsdf.location.x - 650, bsdf.location.y - 300)
    sep = N.get("ORM_split") or N.new("ShaderNodeSeparateColor")
    sep.name = "ORM_split"
    sep.location = (bsdf.location.x - 300, bsdf.location.y - 300)
    L.new(orm.outputs["Color"], sep.inputs["Color"])
    L.new(sep.outputs["Green"], bsdf.inputs["Roughness"])
    L.new(sep.outputs["Blue"], bsdf.inputs["Metallic"])
    N.active = tex
    meshes = _meshes(col_name)
    for o in meshes:
        o.data.materials[0] = m
        uvl = o.data.uv_layers
        for layer in [l for l in uvl if l.name != "UVAtlas"]:
            uvl.remove(layer)
        uvl["UVAtlas"].active = True
        uvl["UVAtlas"].active_render = True
    return {"parts": len(meshes), "material": m.name}


def export_glb(col_name, root_name, groups, out_path, animations=True, save_first=True, animation_mode='ACTIVE_ACTIONS',
               slide_to_zero=False):
    """Join parts and export, then revert the .blend so the source keeps its separate parts.

    groups: {"NewMeshName": (active_object_name, [object names to merge into it])}. Every mesh in the collection must
    be in exactly one group. Pivot empties (turret, barrel, rotors, wheels) are kept as-is; put each group's active
    object under the pivot that should move it. Saves the file first (save_first=False only for dry runs).
    animation_mode='ACTIONS' exports every action by name (skinned infantry with a clip library).
    slide_to_zero=True removes the 1/24 s leading hold of clips keyed from frame 1 (C-130 props)."""
    if save_first:
        save()
    vl = bpy.context.view_layer
    col = bpy.data.collections[col_name]
    meshes = {o.name for o in _meshes(col_name)}
    listed = [n for _, names in groups.values() for n in names]
    missing = sorted(meshes - set(listed))
    doubled = sorted({n for n in listed if listed.count(n) > 1})
    if missing or doubled:
        return {"error": "group mismatch", "missing": missing, "listed_twice": doubled}
    area, region = _view3d()
    for new_name, (active_name, names) in groups.items():
        objs = [bpy.data.objects[n] for n in names]
        active = bpy.data.objects[active_name]
        if len(objs) > 1:
            _select_only(objs, active)
            with _ctx(area, region, active_object=active,
                      selected_objects=objs, selected_editable_objects=objs):
                bpy.ops.object.join()
        active.name = new_name
        active.data.name = new_name
    bpy.context.scene.frame_set(1)
    _select_only(list(col.all_objects), bpy.data.objects[root_name])
    os.makedirs(os.path.dirname(out_path), exist_ok=True)
    with _ctx(area, region):
        bpy.ops.export_scene.gltf(filepath=out_path, export_format='GLB', use_selection=True, export_yup=True,
                                  export_animations=animations, export_animation_mode=animation_mode,
                                  export_merge_animation='ACTION', export_apply=True,
                                  export_anim_slide_to_zero=slide_to_zero)
    size = os.path.getsize(out_path)
    if save_first:
        bpy.ops.wm.revert_mainfile()
    return {"out": out_path, "bytes": size, "meshes": list(groups)}

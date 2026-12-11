# Re-rig and export US_Soldier modular PBR variants onto the existing Rifleman Rig (preserving all 19 clips & sockets).
# Run headless:
#   "C:/Program Files/Blender Foundation/Blender 5.3/blender.exe" --background --python art_source/infantry/us_soldier_build.py
import bpy
import math
from pathlib import Path
from mathutils import Vector, Quaternion, Matrix

ROOT = Path(__file__).resolve().parents[2]
B = ROOT.as_posix() + "/"
STAGING = ROOT / "outputs" / "us_soldier_staging"
SRC_BLEND = (STAGING / "US_Soldier.blend").as_posix()
OUT_DIR = ROOT / "assets" / "models" / "infantry"

# Map every UE5 bone (83 bones) to the 21-bone Rifleman Rig.
UE_TO_RIG = {
    "root": "Hips",
    "pelvis": "Hips",
    "spine_01": "Spine",
    "spine_02": "Spine",
    "spine_03": "Chest",
    "spine_04": "Chest",
    "neck_01": "Neck",
    "neck_02": "Neck",
    "neck_03": "Neck",
    "head": "Head",
    "clavicle_l": "Shoulder_L",
    "upperarm_l": "UpperArm_L",
    "upperarm_twist_01_l": "UpperArm_L",
    "upperarm_twist_02_l": "UpperArm_L",
    "lowerarm_l": "LowerArm_L",
    "lowerarm_twist_01_l": "LowerArm_L",
    "lowerarm_twist_02_l": "LowerArm_L",
    "hand_l": "Hand_L",
    "clavicle_r": "Shoulder_R",
    "upperarm_r": "UpperArm_R",
    "upperarm_twist_01_r": "UpperArm_R",
    "upperarm_twist_02_r": "UpperArm_R",
    "lowerarm_r": "LowerArm_R",
    "lowerarm_twist_01_r": "LowerArm_R",
    "lowerarm_twist_02_r": "LowerArm_R",
    "hand_r": "Hand_R",
    "thigh_l": "UpperLeg_L",
    "thigh_twist_01_l": "UpperLeg_L",
    "thigh_twist_02_l": "UpperLeg_L",
    "calf_l": "LowerLeg_L",
    "foot_l": "Foot_L",
    "ball_l": "Toe_L",
    "thigh_r": "UpperLeg_R",
    "thigh_twist_01_r": "UpperLeg_R",
    "thigh_twist_02_r": "UpperLeg_R",
    "calf_r": "LowerLeg_R",
    "foot_r": "Foot_R",
    "ball_r": "Toe_R",
}

def map_ue_bone(name: str) -> str:
    if name in UE_TO_RIG:
        return UE_TO_RIG[name]
    low = name.lower()
    if any(k in low for k in ("thumb", "index", "middle", "ring", "pinky")):
        return "Hand_L" if low.endswith("_l") else "Hand_R"
    return "Hips"


# Per-part decimation ratios to stay strictly <= 2,500 tris per variant while keeping silhouettes crisp.
DECIMATE_RATIO = {
    "SK_Body": 0.44,
    "SK_Legs": 0.48,
    "SK_Shoes": 0.45,
    "SK_Gloves": 0.20,
    "SK_Helmet": 0.38,
    "SK_Mask": 0.35,
    "SK_Face": 0.30,
    "SK_Glass": 1.0,
    "SK_Chest_Pouches": 0.75,
    "SK_Belly_Pouches": 0.50,
    "SK_Shoulder_Pouches": 0.50,
    "SK_Belt": 0.25,
    "SK_Elbow_Guard_L": 0.35,
    "SK_Elbow_Guard_R": 0.35,
    "SK_Leg_Guard_L": 0.35,
    "SK_Leg_Guard_R": 0.35,
    "SK_Leg_Holster_L": 0.30,
    "SK_Leg_Holster_R": 0.30,
    "SK_Helmet_Scope": 0.45,
    "SK_Backpack": 0.32,
}

# Material tuning: (base_color_rgb_linear, roughness, metallic, is_team_colour)
# TeamColour material name is recognized by world/infantry_crowd.gd for Blue/Red uniform camo.
MAT_TUNING = {
    "M_Top_Fabric":       ((0.35, 0.36, 0.30), 0.92, 0.0, True),
    "M_Fabric_Bottom":    ((0.35, 0.36, 0.30), 0.92, 0.0, True),
    "M_Body_Armor":       ((0.15, 0.14, 0.11), 0.78, 0.0, False),
    "M_Helmet":           ((0.22, 0.21, 0.17), 0.68, 0.0, False),
    "M_Helmet_Frame":     ((0.08, 0.08, 0.07), 0.55, 0.15, False),
    "M_Helmet_Headphone": ((0.14, 0.14, 0.13), 0.50, 0.10, False),
    "M_Helmet_Scope":     ((0.06, 0.06, 0.06), 0.35, 0.40, False),
    "M_Pouch":            ((0.26, 0.25, 0.18), 0.88, 0.0, False),
    "M_Pouch_Strap":      ((0.16, 0.14, 0.11), 0.85, 0.0, False),
    "M_Hip_Guard":        ((0.18, 0.16, 0.12), 0.75, 0.0, False),
    "M_Belt":             ((0.07, 0.06, 0.05), 0.72, 0.0, False),
    "M_Glove":            ((0.08, 0.08, 0.07), 0.82, 0.0, False),
    "M_Glove_Strap":      ((0.20, 0.18, 0.15), 0.80, 0.0, False),
    "M_Shoe":             ((0.11, 0.09, 0.07), 0.78, 0.0, False),
    "M_Shoe_Sole":        ((0.03, 0.03, 0.03), 0.90, 0.0, False),
    "M_Mask":             ((0.07, 0.07, 0.07), 0.90, 0.0, False),
    "M_Mask_Strap":       ((0.20, 0.18, 0.15), 0.82, 0.0, False),
    "M_Head":             ((0.46, 0.31, 0.23), 0.72, 0.0, False),
    "M_Glass":            ((0.04, 0.05, 0.06), 0.18, 0.25, False),
    "M_Elbow_Pad_Fabric": ((0.12, 0.11, 0.09), 0.88, 0.0, False),
    "M_Elbow_Pad_Metal":  ((0.18, 0.18, 0.17), 0.45, 0.20, False),
    "M_Leg_Guard_Fabric": ((0.10, 0.09, 0.08), 0.88, 0.0, False),
    "M_Leg_Guard_Metal":  ((0.18, 0.18, 0.17), 0.45, 0.20, False),
    "M_Leg_Holster":      ((0.14, 0.12, 0.09), 0.75, 0.0, False),
}

BASE_PARTS = [
    "SK_Body", "SK_Legs", "SK_Shoes", "SK_Gloves",
    "SK_Helmet", "SK_Mask", "SK_Face", "SK_Glass", "SK_Chest_Pouches",
]

VARIANTS = {
    "rifleman": {
        "parts": BASE_PARTS,
        "out": "rifleman.glb",
        "dark_gear": False,
        "ghillie": False,
    },
    "rifleman_armour": {
        "parts": BASE_PARTS + [
            "SK_Belt", "SK_Belly_Pouches", "SK_Shoulder_Pouches",
            "SK_Elbow_Guard_L", "SK_Elbow_Guard_R", "SK_Leg_Guard_L", "SK_Leg_Guard_R",
        ],
        "out": "rifleman_armour.glb",
        "dark_gear": False,
        "ghillie": False,
    },
    "sf_operator": {
        "parts": BASE_PARTS + [
            "SK_Helmet_Scope", "SK_Elbow_Guard_L", "SK_Elbow_Guard_R",
            "SK_Leg_Holster_L", "SK_Leg_Holster_R",
        ],
        "out": "sf_operator.glb",
        "dark_gear": True,
        "ghillie": False,
    },
    "ghillie_sniper": {
        "parts": [
            "SK_Body", "SK_Legs", "SK_Shoes", "SK_Gloves",
            "SK_Helmet", "SK_Mask", "SK_Face", "SK_Glass", "SK_Backpack",
        ],
        "out": "ghillie_sniper.glb",
        "dark_gear": False,
        "ghillie": True,
    },
}


def align_pose_bone_world_dir(arm_obj, pbone_name: str, target_world_dir: Vector, child_name: str):
    """Rotate `pbone_name` in pose mode so vector (head -> child.head) aligns with `target_world_dir`."""
    bpy.context.view_layer.update()
    pb = arm_obj.pose.bones[pbone_name]
    cb = arm_obj.pose.bones[child_name]
    mw = arm_obj.matrix_world
    cur_vec = ((mw @ cb.head) - (mw @ pb.head)).normalized()
    tgt_vec = target_world_dir.normalized()
    delta_w = cur_vec.rotation_difference(tgt_vec)
    # Apply world-space rotation delta via rotation_quaternion so Blender persists it on pose_bone.
    pb.rotation_mode = 'QUATERNION'
    pb_rot_w = (mw @ pb.matrix).to_quaternion()
    new_rot_w = delta_w @ pb_rot_w
    # Convert world rotation back to pose-bone local rotation_quaternion.
    pb_world = mw @ pb.matrix
    new_world = Matrix.Translation(pb_world.translation) @ new_rot_w.to_matrix().to_4x4() @ Matrix.Diagonal(pb_world.to_scale().to_4d())
    pb.matrix = mw.inverted() @ new_world
    bpy.context.view_layer.update()


def pose_us_armature_to_rig(arm_us, rig_target):
    """Pose US_Soldier's UE5 armature into the exact I-pose of Rifleman Rig."""
    arm_us.data.pose_position = 'POSE'
    bpy.context.view_layer.update()
    mw_t = rig_target.matrix_world
    def rig_dir(a, b):
        return ((mw_t @ rig_target.data.bones[b].head_local) - (mw_t @ rig_target.data.bones[a].head_local)).normalized()

    # Arms: align upperarm -> lowerarm -> hand straight down to match Rig's I-pose.
    for s_ue, s_rig in (("l", "L"), ("r", "R")):
        align_pose_bone_world_dir(arm_us, f"upperarm_{s_ue}", rig_dir(f"UpperArm_{s_rig}", f"LowerArm_{s_rig}"), f"lowerarm_{s_ue}")
        align_pose_bone_world_dir(arm_us, f"lowerarm_{s_ue}", rig_dir(f"LowerArm_{s_rig}", f"Hand_{s_rig}"), f"hand_{s_ue}")
        # Also align hand_l/r straight down along middle_01 so fingers follow the forearm cleanly.
        if f"middle_01_{s_ue}" in arm_us.pose.bones:
            align_pose_bone_world_dir(arm_us, f"hand_{s_ue}", rig_dir(f"LowerArm_{s_rig}", f"Hand_{s_rig}"), f"middle_01_{s_ue}")
        # Legs: align thigh -> calf -> foot straight down.
        align_pose_bone_world_dir(arm_us, f"thigh_{s_ue}", rig_dir(f"UpperLeg_{s_rig}", f"LowerLeg_{s_rig}"), f"calf_{s_ue}")
        align_pose_bone_world_dir(arm_us, f"calf_{s_ue}", rig_dir(f"LowerLeg_{s_rig}", f"Foot_{s_rig}"), f"foot_{s_ue}")
    bpy.context.view_layer.update()
    # Verify posed hand_r is near Rig Hand_R before applying modifiers.
    h_r = arm_us.matrix_world @ arm_us.pose.bones["hand_r"].head
    print(f"  POSED arm_us hand_r=({h_r.x:+.3f},{h_r.y:+.3f},{h_r.z:+.3f})")


def build_materials(dark_gear: bool, ghillie: bool):
    """Create clean Principled BSDF materials (including TeamColour for uniform camo)."""
    # Remove any old TeamColour material so the new one gets the exact name "TeamColour".
    for old_m in list(bpy.data.materials):
        if old_m.name.startswith("TeamColour"):
            bpy.data.materials.remove(old_m, do_unlink=True)
    mats = {}
    team_mat = bpy.data.materials.new("TeamColour")
    team_mat.use_nodes = True
    bsdf = team_mat.node_tree.nodes.get("Principled BSDF")
    bsdf.inputs["Base Color"].default_value = (0.35, 0.36, 0.30, 1.0)
    bsdf.inputs["Roughness"].default_value = 0.92
    mats["__TEAM__"] = team_mat

    for name, (rgb, rough, metal, is_team) in MAT_TUNING.items():
        if is_team or (ghillie and name in ("M_Body_Armor", "M_Helmet", "M_Pouch")):
            mats[name] = team_mat
            continue
        m = bpy.data.materials.new(name + ("_SF" if dark_gear else ""))
        m.use_nodes = True
        bsdf = m.node_tree.nodes.get("Principled BSDF")
        c = tuple(v * 0.55 for v in rgb) if (dark_gear and name not in ("M_Head", "M_Glass")) else rgb
        bsdf.inputs["Base Color"].default_value = (c[0], c[1], c[2], 1.0)
        bsdf.inputs["Roughness"].default_value = rough
        bsdf.inputs["Metallic"].default_value = metal
        mats[name] = m
    return mats


def remap_vertex_groups(obj, rig_bones: set):
    """Collapse UE5 83-bone vertex groups into the 21 Rifleman Rig bones, keeping top 2 weights normalized."""
    me = obj.data
    old_names = {g.index: g.name for g in obj.vertex_groups}
    # Accumulate weights per vertex per target rig bone.
    per_vert = []
    for v in me.vertices:
        acc = {}
        for ge in v.groups:
            tgt = map_ue_bone(old_names[ge.group])
            if tgt not in rig_bones:
                tgt = "Hips"
            acc[tgt] = acc.get(tgt, 0.0) + ge.weight
        # Keep top 2 weights and normalize.
        top = sorted(acc.items(), key=lambda kv: kv[1], reverse=True)[:2]
        total = sum(w for _, w in top)
        if total > 1e-6:
            top = [(b, w / total) for b, w in top]
        else:
            top = [("Hips", 1.0)]
        per_vert.append(top)

    obj.vertex_groups.clear()
    groups = {}
    for b in sorted(rig_bones):
        groups[b] = obj.vertex_groups.new(name=b)
    for vi, entries in enumerate(per_vert):
        for b, w in entries:
            groups[b].add([vi], w, 'REPLACE')


def add_ghillie_drape(target_rig, team_mat):
    """Add low-poly hooded ghillie shoulder/back cape + scrim patches over the sniper silhouette."""
    import bmesh
    bm = bmesh.new()
    # Draped poncho/mantle over chest/shoulders/back (~140 tris)
    rings = [
        (1.66, 0.14, 0.14, -0.01),  # hood crown
        (1.56, 0.18, 0.17, 0.01),   # hood base
        (1.44, 0.29, 0.20, 0.02),   # shoulders
        (1.22, 0.31, 0.22, 0.03),   # upper back/chest
        (0.96, 0.28, 0.21, 0.04),   # waist drape
    ]
    segs = 10
    ring_verts = []
    for ri, (z, rx, ry, yoff) in enumerate(rings):
        row = []
        for s in range(segs):
            ang = math.tau * s / segs
            # Leave front face opening on hood rings
            jitter = 1.0 + 0.12 * math.sin(s * 3.7 + ri * 2.1)
            x = math.cos(ang) * rx * jitter
            y = math.sin(ang) * ry * jitter + yoff
            if ri in (0, 1) and y < -0.05:
                y = -0.05
            row.append(bm.verts.new((x, y, z)))
        ring_verts.append(row)
    for ri in range(len(rings) - 1):
        for s in range(segs):
            sn = (s + 1) % segs
            v0, v1 = ring_verts[ri][s], ring_verts[ri][sn]
            v2, v3 = ring_verts[ri + 1][sn], ring_verts[ri + 1][s]
            bm.faces.new((v0, v1, v2, v3))
    me = bpy.data.meshes.new("GhillieDrape")
    bm.to_mesh(me)
    bm.free()
    obj = bpy.data.objects.new("GhillieDrape", me)
    bpy.context.collection.objects.link(obj)
    obj.data.materials.append(team_mat)
    # Skin by height to Head / Chest / Spine
    g_head = obj.vertex_groups.new(name="Head")
    g_chest = obj.vertex_groups.new(name="Chest")
    g_spine = obj.vertex_groups.new(name="Spine")
    for v in me.vertices:
        if v.co.z > 1.52:
            g_head.add([v.index], 1.0, 'REPLACE')
        elif v.co.z > 1.15:
            g_chest.add([v.index], 1.0, 'REPLACE')
        else:
            g_spine.add([v.index], 0.6, 'REPLACE')
            g_chest.add([v.index], 0.4, 'REPLACE')
    return obj


def build_variant(var_name: str, cfg: dict):
    # 1. Start clean with the CC0 Rig + all 19 animations & sockets
    bpy.ops.wm.read_homefile(use_empty=True)
    bpy.ops.import_scene.gltf(filepath=B + "assets/third_party/toolbench_squad/figure.glb")
    for n in ("Figure", "Icosphere"):
        o = bpy.data.objects.get(n)
        if o:
            bpy.data.objects.remove(o)

    rig = bpy.data.objects["Rig"]
    rig_bones = {b.name for b in rig.data.bones}

    # Add paratrooper & tech clips so all 19 clips exist on Rig
    g = {"bpy": bpy, "B": B}
    exec(open(B + "art_source/pipeline/model_kit.py").read(), g)
    root = g["kit_begin"]("Rifleman", "IN")
    for o in [rig] + list(rig.children):
        for c in list(o.users_collection):
            c.objects.unlink(o)
        g["KIT"]["col"].objects.link(o)
    rig.parent = root
    for c in list(bpy.data.collections):
        if c.name != "Rifleman" and len(c.all_objects) == 0:
            bpy.data.collections.remove(c)

    # Save temp blend so paratrooper_clips_build.py & tech_clips_build.py can run cleanly
    tmp_blend = (STAGING / f"{var_name}_tmp.blend").as_posix()
    bpy.ops.wm.save_as_mainfile(filepath=tmp_blend)
    exec(open(B + "art_source/infantry/paratrooper_clips_build.py").read(), g)
    exec(open(B + "art_source/infantry/tech_clips_build.py").read(), g)

    # 2. Append US_Soldier armature & selected mesh parts from US_Soldier.blend
    want = set(cfg["parts"]) | {"Armature"}
    with bpy.data.libraries.load(SRC_BLEND, link=False) as (data_from, data_to):
        data_to.objects = [n for n in data_from.objects if n in want]
    imported = []
    for o in data_to.objects:
        if o is not None:
            g["KIT"]["col"].objects.link(o)
            imported.append(o)

    arm_us = next(o for o in imported if o.type == 'ARMATURE')
    mesh_objs = [o for o in imported if o.type == 'MESH']

    # Pose US_Soldier's armature into Rig's exact I-pose
    pose_us_armature_to_rig(arm_us, rig)

    # Apply the Armature modifier on each mesh to freeze it in Rig's I-pose, then decimate
    mats = build_materials(cfg["dark_gear"], cfg["ghillie"])
    processed = []
    depsgraph = bpy.context.evaluated_depsgraph_get()
    for o in mesh_objs:
        # Ensure every mesh has its Armature modifier pointed at arm_us and bake the evaluated posed mesh directly!
        arm_mods = [m for m in o.modifiers if m.type == 'ARMATURE']
        if not arm_mods:
            m = o.modifiers.new("Armature", 'ARMATURE')
            m.object = arm_us
        else:
            for m in arm_mods:
                m.object = arm_us
        depsgraph.update()
        eval_obj = o.evaluated_get(depsgraph)
        baked_me = bpy.data.meshes.new_from_object(eval_obj, preserve_all_data_layers=True, depsgraph=depsgraph)
        # Replace mesh data with posed baked mesh and remove Armature modifiers
        old_me = o.data
        o.modifiers.clear()
        o.data = baked_me
        bpy.data.meshes.remove(old_me)
        # Bake world transform into mesh (so origin = (0,0,0), scale = (1,1,1), rot = (0,0,0))
        o.parent = None
        mw = o.matrix_world.copy()
        o.matrix_world = Matrix.Identity(4)
        o.data.transform(mw)

        # Remap materials to our tuned PBR / TeamColour materials
        for i, m in enumerate(o.data.materials):
            if m is None:
                continue
            base_name = m.name.split(".")[0]
            o.data.materials[i] = mats.get(base_name, mats["M_Body_Armor"])

        # Decimate per part (must set active object so modifier_apply executes).
        ratio = DECIMATE_RATIO.get(o.name.split(".")[0], 0.5)
        if ratio < 0.99:
            bpy.context.view_layer.objects.active = o
            dec = o.modifiers.new("Decimate", 'DECIMATE')
            dec.ratio = ratio
            dec.use_collapse_triangulate = True
            bpy.ops.object.modifier_apply(modifier=dec.name)

        # Remap vertex weights from UE5 83 bones to Rig's 21 bones
        remap_vertex_groups(o, rig_bones)
        processed.append(o)

    # Remove the temporary US_Soldier armature
    bpy.data.objects.remove(arm_us, do_unlink=True)

    # Join all parts into one single mesh `IN_Soldier`
    with bpy.context.temp_override(active_object=processed[0], selected_objects=processed, selected_editable_objects=processed):
        bpy.ops.object.join()
    soldier = processed[0]
    soldier.name = soldier.data.name = "IN_Soldier"

    # Merge split seam vertices and clear stale custom split normals so limbs/cloth shade smoothly.
    import bmesh
    bm = bmesh.new()
    bm.from_mesh(soldier.data)
    bmesh.ops.remove_doubles(bm, verts=bm.verts, dist=0.0005)
    bm.to_mesh(soldier.data)
    bm.free()
    bpy.context.view_layer.objects.active = soldier
    try:
        bpy.ops.mesh.customdata_custom_splitnormals_clear()
    except Exception:
        pass

    # Align soldier feet Z exactly to 0.0 and center X/Y to match Rig
    zs = [v.co.z for v in soldier.data.vertices]
    min_z, max_z = min(zs), max(zs)
    z_shift = -min_z
    for v in soldier.data.vertices:
        v.co.z += z_shift
    soldier.data.update()

    # Smooth shade
    for p in soldier.data.polygons:
        p.use_smooth = True

    # Parent to Rig with Armature modifier
    soldier.parent = rig
    arm_mod = soldier.modifiers.new("Armature", 'ARMATURE')
    arm_mod.object = rig

    soldier.data.calc_loop_triangles()
    tris = len(soldier.data.loop_triangles)
    mats_used = len(soldier.data.materials)

    # Set idle_rifle as active action and export GLB
    rig.animation_data.action = bpy.data.actions["idle_rifle"]
    if var_name == "rifleman":
        bpy.ops.wm.save_as_mainfile(filepath=(STAGING / "rifleman_us_soldier.blend").as_posix())

    for o in bpy.context.view_layer.objects:
        o.select_set(o == root or o in root.children_recursive)
    out_path = (OUT_DIR / cfg["out"]).as_posix()
    bpy.ops.export_scene.gltf(
        filepath=out_path,
        export_format='GLB',
        use_selection=True,
        export_yup=True,
        export_apply=False,  # Keep Armature modifier live for skinned export!
        export_animations=True,
        export_animation_mode='ACTIONS',
        export_merge_animation='ACTION',
    )
    print(f"EXPORTED {cfg['out']}: tris={tris}, verts={len(soldier.data.vertices)}, mats={mats_used}, clips={len(bpy.data.actions)}")


for name, cfg in VARIANTS.items():
    build_variant(name, cfg)

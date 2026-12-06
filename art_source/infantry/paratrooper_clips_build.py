"""Paratrooper clips for the rifleman rig (2026-12-06): `para_descent` (2 s loop: hanging under canopy, hands on the
risers, legs together with a slow sway) and `para_land` (1.5 s: touchdown, parachute-landing crouch, rise into the
first frame of `idle_rifle`, so the world can blend straight into idle).

Run in art_source/infantry/rifleman.blend after exec'ing art_source/pipeline/model_kit.py; it saves the file. Then
export as rifleman_setup.py describes (export_glb(..., animation_mode='ACTIONS')), which carries all 55 clips.
Poses are written by aiming each bone (armature space, front -Y, up +Z) at a target direction, parent first.
"""
import bpy, math
from mathutils import Vector, Quaternion

rig = bpy.data.objects["Rig"]
ad = rig.animation_data or rig.animation_data_create()
FPS = 24
LEGS = {"L": 1, "R": -1}


def capture(action_name, frame):
    ad.action = bpy.data.actions[action_name]
    if hasattr(ad, "action_slot") and ad.action_slot is None:
        ad.action_slot = ad.action_suitable_slots[0]
    bpy.context.scene.frame_set(frame)
    return {pb.name: (pb.location.copy(), pb.rotation_quaternion.copy()) for pb in rig.pose.bones}


IDLE = capture("idle_rifle", 0)


def rest_pose():
    for pb in rig.pose.bones:
        pb.location = (0, 0, 0)
        pb.rotation_quaternion = Quaternion()
        pb.scale = (1, 1, 1)


def aim(name, direction):
    """Rotate bone `name` so it points along `direction` (armature space), given its parent's current pose."""
    bpy.context.view_layer.update()
    pb = rig.pose.bones[name]
    bone = pb.bone
    basis = (pb.parent.matrix @ bone.parent.matrix_local.inverted() @ bone.matrix_local).to_3x3() if pb.parent else bone.matrix_local.to_3x3()
    want = basis.inverted() @ Vector(direction).normalized()
    pb.rotation_quaternion = Vector((0, 1, 0)).rotation_difference(want)


def leg_ik(side, hip, ankle, knee_forward=-1.0):
    """Thigh and shin directions that put the ankle at `ankle`, knee bending toward -Y (forward)."""
    thigh, shin = 0.435, 0.412
    d = ankle - hip
    dist = min(d.length, thigh + shin - 1e-4)
    a = math.acos(max(-1.0, min(1.0, (thigh * thigh + dist * dist - shin * shin) / (2 * thigh * dist))))
    down = d.normalized()
    bend = Vector((0, knee_forward, 0))
    bend = (bend - down * bend.dot(down)).normalized()
    knee = hip + (down * math.cos(a) + bend * math.sin(a)) * thigh
    return knee - hip, ankle - knee


def pose(drop=0.0, lean=0.0, arm_up=1.0, legs_apart=0.0, leg_swing=0.0, foot_point=0.0, ankle_y=0.0, sway=0.0):
    """One whole-body pose. drop lowers the hips (m); lean tips the torso forward (rad); arm_up 1 = hands on the risers,
    0 = arms forward/down for the landing roll; foot_point 1 = toes down (hanging)."""
    rest_pose()
    rig.pose.bones["Hips"].location = (0, -drop, 0)            # Hips' local Y is world up (bone along +Z)
    aim("Spine", (sway * 0.3, -math.sin(lean) * 0.8, math.cos(lean)))
    aim("Chest", (sway * 0.5, -math.sin(lean * 1.2), math.cos(lean * 1.2)))
    aim("Neck", (0, -math.sin(lean * 0.4), 1))
    aim("Head", (0, -math.sin(lean * 0.2) - 0.05, 1))
    for tag, side in LEGS.items():  # character's left is +X, right -X
        aim(f"Shoulder_{tag}", (side, 0, 0.22 * arm_up))
        up = Vector((side * 0.28, 0.06, 0.96))                   # hands up to the risers
        fwd = Vector((side * 0.25, -0.85, -0.45))                 # arms forward/down to break the fall
        aim(f"UpperArm_{tag}", up.lerp(fwd, 1 - arm_up))
        aim(f"LowerArm_{tag}", Vector((side * 0.02, 0.1, 1.0)).lerp(Vector((side * 0.05, -1, -0.1)), 1 - arm_up))
        aim(f"Hand_{tag}", Vector((0, 0.05, 1)).lerp(Vector((0, -1, 0)), 1 - arm_up))
        bpy.context.view_layer.update()
        hip = rig.pose.bones[f"UpperLeg_{tag}"].head.copy()
        ankle = Vector((side * (0.1 + legs_apart), ankle_y + leg_swing * side, 0.098))
        thigh_dir, shin_dir = leg_ik(tag, hip, ankle)
        aim(f"UpperLeg_{tag}", thigh_dir)
        aim(f"LowerLeg_{tag}", shin_dir)
        aim(f"Foot_{tag}", Vector((0, -1, -0.6)).lerp(Vector((0, -0.35, -1)), foot_point))
        aim(f"Toe_{tag}", Vector((0, -1, 0)).lerp(Vector((0, -0.2, -1)), foot_point))


def key_all(frame):
    for pb in rig.pose.bones:
        pb.keyframe_insert("location", frame=frame, group=pb.name)
        pb.keyframe_insert("rotation_quaternion", frame=frame, group=pb.name)
        pb.keyframe_insert("scale", frame=frame, group=pb.name)


def key_idle(frame):
    for pb in rig.pose.bones:
        pb.location, pb.rotation_quaternion = IDLE[pb.name][0].copy(), IDLE[pb.name][1].copy()
        pb.scale = (1, 1, 1)
    key_all(frame)


def new_action(name):
    old = bpy.data.actions.get(name)
    if old is not None:
        bpy.data.actions.remove(old)
    act = bpy.data.actions.new(name)
    act.use_fake_user = True
    ad.action = act
    return act


# Hanging: legs together, slightly forward, toes down, a slow pendulum sway; first frame == last frame.
new_action("para_descent")
for frame, phase in ((0, 0.0), (12, 1.0), (24, 0.0), (36, -1.0), (48, 0.0)):
    pose(drop=-0.02, lean=-0.05, arm_up=1.0, leg_swing=0.05 * phase, foot_point=1.0, ankle_y=-0.12, sway=0.04 * phase)
    key_all(frame)

# Landing: touchdown, parachute-landing-fall crouch, then up into idle_rifle's first frame.
new_action("para_land")
pose(drop=-0.02, lean=-0.05, arm_up=1.0, foot_point=1.0, ankle_y=-0.12)
key_all(0)
pose(drop=0.14, lean=0.25, arm_up=0.6, legs_apart=0.02, foot_point=0.0, ankle_y=-0.05)
key_all(4)
pose(drop=0.42, lean=0.7, arm_up=0.0, legs_apart=0.06, ankle_y=0.0)
key_all(12)
pose(drop=0.36, lean=0.55, arm_up=0.0, legs_apart=0.06, ankle_y=0.0)
key_all(20)
pose(drop=0.12, lean=0.2, arm_up=0.2, legs_apart=0.03, ankle_y=0.0)
key_all(28)
key_idle(36)

for name in ("para_descent", "para_land"):
    act = bpy.data.actions[name]
    fcs = [fc for layer in act.layers for strip in layer.strips for bag in strip.channelbags for fc in bag.fcurves]
    for fc in fcs:
        for k in fc.keyframe_points:
            k.interpolation = "BEZIER"
ad.action = bpy.data.actions["idle_rifle"]
if hasattr(ad, "action_slot") and ad.action_slot is None:
    ad.action_slot = ad.action_suitable_slots[0]
bpy.context.scene.frame_set(0)
bpy.ops.wm.save_mainfile()
result = {"actions": len(bpy.data.actions), "descent": list(bpy.data.actions["para_descent"].frame_range),
          "land": list(bpy.data.actions["para_land"].frame_range)}

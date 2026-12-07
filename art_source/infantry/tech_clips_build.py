"""Tech-tree clips for the rifleman rig: prone_deploy / prone_aim / prone_fire / prone_up (machine gun and sniper
rifle; grip ends 0.26 m above ground, matching their bipods) rope_slide (fast-rope, rope 0.28 m in front)
and walk_control (walking while flying a drone).

Exec'd by rifleman_setup.py after paratrooper_clips_build.py, in the same namespace: reuses its aim / leg_ik / pose /
key_idle / new_action helpers. Armature space = world: front -Y, up +Z.
"""
from mathutils import Matrix

ad.action = bpy.data.actions["aim_rifle"]
if hasattr(ad, "action_slot") and ad.action_slot is None:
    ad.action_slot = ad.action_suitable_slots[0]
bpy.context.scene.frame_set(0)
bpy.context.view_layer.update()
AIM = {t: rig.pose.bones[f"Hand_{t}"].matrix.copy() for t in "LR"}      # hands holding a level, forward weapon
SUPPORT = AIM["L"].translation - AIM["R"].translation
PREV = {}


def key_pose(frame):
    """key_all, with each quaternion kept on the same hemisphere as the previous key so blends take the short way."""
    for pb in rig.pose.bones:
        if pb.name in PREV:
            q = pb.rotation_quaternion.copy()
            q.make_compatible(PREV[pb.name])
            pb.rotation_quaternion = q
        PREV[pb.name] = pb.rotation_quaternion.copy()
    key_all(frame)


def place(name, position, rotation):
    """Set a bone's armature-space head position and 3x3 rotation, given its parent's current pose."""
    bpy.context.view_layer.update()
    rig.pose.bones[name].matrix = Matrix.Translation(position) @ rotation.to_4x4()
    bpy.context.view_layer.update()


def arm_ik(tag, wrist, rotation, elbow_hint):
    bpy.context.view_layer.update()
    upper, lower, hand = (rig.pose.bones[f"{n}_{tag}"] for n in ("UpperArm", "LowerArm", "Hand"))
    l1 = (lower.bone.head_local - upper.bone.head_local).length
    l2 = (hand.bone.head_local - lower.bone.head_local).length
    shoulder = upper.head.copy()
    d = wrist - shoulder
    dist = min(d.length, l1 + l2 - 1e-4)
    a = math.acos(max(-1.0, min(1.0, (l1 * l1 + dist * dist - l2 * l2) / (2 * l1 * dist))))
    along = d.normalized()
    bend = Vector(elbow_hint)
    bend = (bend - along * bend.dot(along)).normalized()
    elbow = shoulder + (along * math.cos(a) + bend * math.sin(a)) * l1
    aim(upper.name, elbow - shoulder)
    aim(lower.name, wrist - elbow)
    bpy.context.view_layer.update()
    place(hand.name, hand.head.copy(), rotation)


def prone(breath=0.0, recoil=0.0):
    rest_pose()
    hips = rig.pose.bones["Hips"]
    place("Hips", Vector((0, 0.36, 0.16)), Matrix.Rotation(math.pi / 2, 3, 'X') @ hips.bone.matrix_local.to_3x3())
    aim("Spine", (0, -1, 0.16 + breath))
    aim("Chest", (0, -1, 0.42 + breath))
    aim("Neck", (0, -0.7, 0.75))
    aim("Head", (0, -0.1, 1))
    for tag, side in LEGS.items():
        aim(f"UpperLeg_{tag}", (side * 0.2, 1, -0.09))
        aim(f"LowerLeg_{tag}", (side * 0.1, 1, -0.04))
        aim(f"Foot_{tag}", (side * 0.8, 0.5, -0.15))
        aim(f"Toe_{tag}", (side, 0.3, 0))
    grip = Vector((-0.09, -0.37 + recoil, 0.26))
    # The wrist sits where the hand bone is when the weapon socket is at `grip`.
    arm_ik("R", grip - SOCKET_OFFSET, AIM["R"].to_3x3(), (-0.9, 0.2, -1))
    arm_ik("L", grip - SOCKET_OFFSET + SUPPORT, AIM["L"].to_3x3(), (0.9, 0.2, -1))


bpy.context.view_layer.update()
SOCKET_OFFSET = bpy.data.objects["Socket_Hand_R"].matrix_world.translation - AIM["R"].translation


def crouched():
    bpy.context.view_layer.update()   # consume the re-evaluation a fresh keyframe queues, or it undoes the hip drop
    pose(drop=0.45, lean=0.75, arm_up=0.0, legs_apart=0.08, ankle_y=0.05)


for name, steps in (("prone_deploy", ((0, "idle"), (9, "crouch"), (24, "prone"))),
                    ("prone_up", ((0, "prone"), (15, "crouch"), (24, "idle")))):
    new_action(name)
    PREV.clear()
    for frame, what in steps:
        if what == "idle":
            key_idle(frame)
            PREV.update({pb.name: pb.rotation_quaternion.copy() for pb in rig.pose.bones})
        else:
            crouched() if what == "crouch" else prone()
            key_pose(frame)

for name, keys in (("prone_aim", ((0, 0.0, 0.0), (24, 0.025, 0.0), (48, 0.0, 0.0))),
                   ("prone_fire", ((0, 0.0, 0.0), (1, 0.01, 0.035), (3, 0.0, 0.0), (4, 0.01, 0.035), (6, 0.0, 0.0)))):
    new_action(name)
    PREV.clear()
    for frame, breath, recoil in keys:
        prone(breath, recoil)
        key_pose(frame)

new_action("rope_slide")
PREV.clear()
for frame, sway in ((0, 0.0), (12, 1.0), (24, 0.0)):
    rest_pose()
    aim("Spine", (0, -0.05 - 0.03 * sway, 1))
    aim("Chest", (0, -0.08 - 0.03 * sway, 1))
    for tag, side in LEGS.items():
        high = 1.52 if tag == "R" else 1.34
        arm_ik(tag, Vector((side * 0.045, -0.27, high)), AIM[tag].to_3x3(), (side, 0.3, -0.6))
        bpy.context.view_layer.update()
        hip = rig.pose.bones[f"UpperLeg_{tag}"].head.copy()
        thigh, shin = leg_ik(tag, hip, Vector((side * 0.055, -0.22, 0.42 if tag == "R" else 0.34)))
        aim(f"UpperLeg_{tag}", thigh)
        aim(f"LowerLeg_{tag}", shin)
        aim(f"Foot_{tag}", (-side * 0.5, -0.8, -0.3))
    key_pose(frame)

# walk_control (Mobile Ground Control Station): a slow walk, controller held in both hands, eyes on the screen.
new_action("walk_control")
PREV.clear()
for frame in range(0, 33, 4):
    t = 2 * math.pi * frame / 32
    rest_pose()
    rig.pose.bones["Hips"].location = (0, -0.045 + 0.015 * math.cos(2 * t), 0)
    aim("Spine", (0, -0.06, 1))
    aim("Chest", (0, -0.12, 1))
    aim("Neck", (0, -0.45, 1))
    aim("Head", (0, -0.55, 0.85))
    for tag, side in LEGS.items():
        phase = t + (0 if tag == "R" else math.pi)
        bpy.context.view_layer.update()
        hip = rig.pose.bones[f"UpperLeg_{tag}"].head.copy()
        ankle = Vector((side * 0.11, 0.19 * math.cos(phase), 0.09 + 0.09 * max(0.0, -math.sin(phase))))
        thigh, shin = leg_ik(tag, hip, ankle)
        aim(f"UpperLeg_{tag}", thigh)
        aim(f"LowerLeg_{tag}", shin)
        aim(f"Foot_{tag}", (0, -1, -0.45))
    grip = Vector((-0.1, -0.3, 1.16))
    arm_ik("R", grip - SOCKET_OFFSET, AIM["R"].to_3x3(), (-1, 0.5, -0.8))
    arm_ik("L", grip - SOCKET_OFFSET + Vector((0.2, 0, 0)), AIM["L"].to_3x3(), (1, 0.5, -0.8))
    key_pose(frame)

ad.action = bpy.data.actions["idle_rifle"]
if hasattr(ad, "action_slot") and ad.action_slot is None:
    ad.action_slot = ad.action_suitable_slots[0]
bpy.context.scene.frame_set(0)
bpy.ops.wm.save_mainfile()

# Extra rifleman parts for the research variants, exec'd by rifleman_build.py just before skinning (rest pose).
# VARIANT "armour": Shock Troop body armour. VARIANT "ghillie": sniper-team suit. Reuses part() and the kit helpers.
import random
from mathutils import Vector

if VARIANT == "armour":  # chunkier silhouette that reads from the RTS camera: collar, pauldrons, side, groin, thighs
    mat("Plate", (0.09, 0.085, 0.055, 1))
    part(box("IN_ArmFront", (0.33, 0.06, 0.31), (0, -0.165, 1.3), "Plate", rot=(0.08, 0, 0)), "Chest")
    part(box("IN_ArmCollar", (0.25, 0.19, 0.07), (0, 0.0, 1.49), "Plate", taper=(0.9, 0.8)), "Chest")
    part(box("IN_ArmGroin", (0.19, 0.045, 0.17), (0, -0.14, 0.93), "Plate", taper=(1.0, 1.0)), "Hips")
    for side, s in ((1, "L"), (-1, "R")):
        part(box(f"IN_ArmSide{s}", (0.05, 0.2, 0.17), (side * 0.2, 0, 1.2), "Plate"), "Spine")
        part(blob(f"IN_Pauldron{s}", (side * 0.215, 0, 1.4), (0.1, 0.11, 0.1), "Plate", segs=8, rings=5, zcut=-0.02),
             f"UpperArm_{s}")
        part(box(f"IN_ThighGuard{s}", (0.13, 0.05, 0.22), (side * 0.105, -0.1, 0.73), "Plate"), f"UpperLeg_{s}")
else:  # ghillie: hood plus strands of three tones over the upper surfaces; the face and boots stay clear
    for key, color in (("GhOlive", (0.075, 0.095, 0.03, 1)), ("GhTan", (0.24, 0.19, 0.075, 1)),
                       ("GhBrown", (0.095, 0.062, 0.028, 1))):
        mat(key, color)
    part(blob("IN_Hood", (0, 0.045, 1.675), (0.165, 0.16, 0.16), "GhOlive", segs=10, rings=7, zcut=-0.02,
              rot=(-0.35, 0, 0)), "Head")
    rng = random.Random(7)
    count = 0
    bpy.context.view_layer.update()
    for name, bone in list(PARTS.items()):
        if bone.startswith(("Foot", "Toe", "Hand", "Neck")) or (bone == "Head" and name not in ("IN_Hood", "IN_Helmet")):
            continue
        ob = bpy.data.objects[name]
        me = ob.data
        faces = [(p.center.copy(), p.normal.copy(), p.area) for p in me.polygons]
        total = sum(a for _, _, a in faces)
        for _ in range(min(40, int(total * 110) + 1)):
            c, n, _a = rng.choices(faces, weights=[a for _, _, a in faces])[0]
            c, n = ob.matrix_world @ c, (ob.matrix_world.to_3x3() @ n).normalized()
            if n.z < -0.6:
                continue
            tip = c + n * rng.uniform(0.025, 0.06) + Vector((rng.uniform(-.03, .03), rng.uniform(-.03, .03),
                                                              -rng.uniform(0.02, 0.09)))
            part(tube(f"IN_Strand{count}", c, tip, [(0, 0.022), (1, 0.004)],
                      rng.choice(("GhOlive", "GhOlive", "GhTan", "GhBrown")), n=3, smooth=None, caps=False), bone)
            count += 1

# Rifleman (IN) + rifle (RF) build. Reference for regular infantry: current US Army light infantry (multicam, covered
# helmet with NVG mount and headset, plate carrier, assault pack, radio whip, M4 with optic). SF=True builds the Special
# Forces figure instead (reference: operators beside a UH-60): same multicam, tan high-cut helmet with quad NVGs
# flipped up, beard, slim pack, suppressed carbine with tan furniture. Run by
# rifleman_setup.py on the CC0 Toolbench `Rig` (22 bones, Socket_* empties, clips).
# Every part is rigidly skinned to one bone (vertex group, weight 1), so all clips keep working AND the game can bake
# the figure into one MultiMesh (world/infantry_crowd.gd). Materials are flat; `TeamColour` gets the team tint and the
# camo pattern at runtime. Rest pose: arms at the sides, front -Y, character's right = -X, ground Z=0.
import math
SF = globals().get("SF", False)
kit_begin("Rifleman", "IN")
RIG = bpy.data.objects["Rig"]
RIG.data.pose_position = 'REST'
mat("Uniform", (0.18, 0.17, 0.09, 1))    # team tint at runtime
mat("Gear", (0.20, 0.16, 0.085, 1))     # coyote webbing
mat("Tan", (0.30, 0.21, 0.10, 1))        # boots, gloves, assault pack
mat("Skin", (0.55, 0.36, 0.24, 1))
mat("Dark", (0.025, 0.025, 0.022, 1))
mat("Hair", (0.07, 0.04, 0.022, 1))
PARTS = {}


def part(o, bone):
    PARTS[o.name] = bone
    return o


# Hips: pelvis, belt, hip pouches.
part(tube("IN_Pelvis", (0, 0, 0.84), (0, 0, 1.07), [(0, 0.15), (0.6, 0.16), (1, 0.158)], "Uniform", n=10, squash=0.72), "Hips")
part(tube("IN_Belt", (0, 0, 0.97), (0, 0, 1.03), [(0, 0.168), (1, 0.168)], "Dark", n=10, squash=0.74, smooth=None), "Hips")
for side in (-1, 1):
    part(box(f"IN_HipPouch{'RL'[side > 0]}", (0.06, 0.09, 0.09), (side * 0.16, 0.05, 0.96), "Gear"), "Hips")
# Spine + chest: torso, plate carrier, cummerbund, mag pouches, assault pack.
part(tube("IN_Belly", (0, 0, 1.02), (0, 0, 1.21), [(0, 0.168), (1, 0.18)], "Uniform", n=10, squash=0.68), "Spine")
part(tube("IN_Chest", (0, 0, 1.18), (0, 0, 1.47), [(0, 0.182), (0.55, 0.205), (0.85, 0.19), (1, 0.11)], "Uniform",
          n=10, squash=0.66), "Chest")
part(tube("IN_Cummerbund", (0, 0, 1.13), (0, 0, 1.27), [(0, 0.182), (1, 0.19)], "Gear", n=10, squash=0.72, smooth=None),
     "Spine")
part(box("IN_PlateFront", (0.3, 0.05, 0.27), (0, -0.125, 1.3), "Uniform", rot=(0.08, 0, 0)), "Chest")
part(box("IN_PlateBack", (0.3, 0.05, 0.3), (0, 0.125, 1.3), "Uniform", rot=(-0.05, 0, 0)), "Chest")
for k, x in enumerate((-0.085, 0.0, 0.085)):
    part(box(f"IN_MagPouch{k}", (0.075, 0.05, 0.11), (x, -0.165, 1.22), "Gear"), "Chest")
for side in (-1, 1):
    part(box(f"IN_Strap{'RL'[side > 0]}", (0.06, 0.26, 0.04), (side * 0.11, 0, 1.44), "Gear"), "Chest")
if SF:
    part(box("IN_Pack", (0.22, 0.09, 0.26), (0, 0.19, 1.28), "Gear", taper=(0.92, 0.9)), "Chest")
else:  # Assault pack: lid, outer pocket, compression straps. Rear face stays inside y=.29 so role packs sit over it.
    part(box("IN_Pack", (0.27, 0.12, 0.33), (0, 0.205, 1.27), "Tan", taper=(0.92, 0.9)), "Chest")
    part(box("IN_PackLid", (0.25, 0.115, 0.06), (0, 0.21, 1.455), "Tan", taper=(0.9, 0.7)), "Chest")
    part(box("IN_PackPocket", (0.19, 0.03, 0.17), (0, 0.272, 1.21), "Tan"), "Chest")
    for k, z in enumerate((1.17, 1.25)):
        part(box(f"IN_PackWeb{k}", (0.2, 0.008, 0.018), (0, 0.29, z), "Gear"), "Chest")
    for side in (-1, 1):
        part(box(f"IN_PackSide{'RL'[side > 0]}", (0.045, 0.09, 0.16), (side * 0.155, 0.2, 1.2), "Gear"), "Chest")
part(box("IN_Radio", (0.055, 0.045, 0.15), (0.13, -0.16, 1.34), "Dark"), "Chest")
part(tube("IN_Antenna", (0.14, -0.14, 1.41), (0.19, -0.02, 1.88), [(0, 0.008), (1, 0.004)], "Dark", n=4), "Chest")
part(box("IN_AdminPouch", (0.13, 0.035, 0.07), (-0.04, -0.162, 1.37), "Gear"), "Chest")
for side in (-1, 1):
    part(box(f"IN_Molle{'RL'[side > 0]}", (0.025, 0.2, 0.09), (side * 0.178, 0, 1.2), "Gear"), "Spine")
part(box("IN_IFAK", (0.1, 0.06, 0.09), (0.07, 0.14, 0.99), "Gear"), "Hips")
part(box("IN_Canteen", (0.09, 0.06, 0.13), (-0.08, 0.14, 0.97), "Gear"), "Hips")
part(box("IN_Holster", (0.04, 0.07, 0.16), (-0.19, -0.01, 0.76), "Dark"), "UpperLeg_R")
part(box("IN_HolsterStrap", (0.19, 0.19, 0.025), (-0.1, 0, 0.79), "Dark"), "UpperLeg_R")
# Neck + head: face, helmet with cover and band, headset with boom mic, eyewear, NVG mount.
face = "Skin"
part(tube("IN_Collar", (0, 0.005, 1.43), (0, -0.005, 1.54), [(0, 0.12), (1, 0.074)], "Uniform", n=10, squash=0.9), "Chest")
part(tube("IN_Neck", (0, 0, 1.42), (0, -0.01, 1.58), [(0, 0.066), (1, 0.06)], face, n=8), "Neck")
part(blob("IN_Head", (0, -0.015, 1.645), (0.085, 0.1, 0.11), face, segs=10, rings=7), "Head")
part(box("IN_Nose", (0.024, 0.025, 0.035), (0, -0.115, 1.642), face), "Head")
shell = "Tan" if SF else "Uniform"
part(blob("IN_Helmet", (0, 0.008, 1.648 + (0.015 if SF else 0.0)), (0.135, 0.148, 0.135), shell, segs=12, rings=8,
          zcut=0.0, rot=(-0.08, 0, 0)), "Head")
part(tube("IN_HelmetBand", (0, 0.007, 1.665), (0, 0.006, 1.69), [(0, 0.14), (1, 0.135)], "Gear", n=12,
          squash=1.09, smooth=None, caps=False), "Head")
for side in (-1, 1):
    s = 'RL'[side > 0]
    part(blob(f"IN_EarCup{s}", (side * 0.108, 0.0, 1.63), (0.032, 0.045, 0.052), "Dark", segs=8, rings=5), "Head")
    part(box(f"IN_HelmetRail{s}", (0.014, 0.11, 0.022), (side * 0.126, 0.005, 1.675), "Dark"), "Head")
    part(box(f"IN_Lens{s}", (0.062, 0.016, 0.032), (side * 0.039, -0.116, 1.668), "Dark", rot=(-0.05, 0, side * 0.2)), "Head")
part(tube("IN_MicBoom", (0.105, -0.03, 1.615), (0.02, -0.118, 1.595), [(0, 0.006), (1, 0.01)], "Dark", n=4), "Head")
part(box("IN_NVGMount", (0.05, 0.03, 0.045), (0, -0.135, 1.72), "Dark", rot=(-0.3, 0, 0)), "Head")
part(box("IN_HelmetBattery", (0.09, 0.035, 0.055), (0, 0.145, 1.695), "Gear", rot=(0.3, 0, 0)), "Head")
if SF:  # Quad-tube NVGs flipped up: four tubes standing above the brim, the SF silhouette. Plus a short beard.
    part(box("IN_NVGBridge", (0.17, 0.05, 0.04), (0, -0.115, 1.795), "Tan", rot=(-0.3, 0, 0)), "Head")
    for k, x in enumerate((-0.078, -0.029, 0.029, 0.078)):
        z = 1.85 if abs(x) < 0.05 else 1.835
        part(cyl(f"IN_NVGTube{k}", 0.023, 0.085, (x, -0.1, z), "Z", "Tan", segs=8), "Head")
        part(cyl(f"IN_NVGLens{k}", 0.018, 0.012, (x, -0.1, z + 0.047), "Z", "Dark", segs=8), "Head")
    part(blob("IN_Beard", (0, -0.075, 1.575), (0.066, 0.048, 0.048), "Hair", segs=8, rings=5), "Head")
# Arms: shoulder caps, upper/lower sleeves, gloves.
for side, s in ((1, "L"), (-1, "R")):
    part(blob(f"IN_Shoulder{s}", (side * 0.17, 0, 1.4), (0.082, 0.088, 0.08), "Uniform", segs=8, rings=5),
         f"Shoulder_{s}")
    part(tube(f"IN_UpperArm{s}", (side * 0.165, 0, 1.44), (side * 0.19, 0, 1.15), [(0, 0.074), (0.5, 0.07), (1, 0.058)],
              "Uniform", n=8), f"UpperArm_{s}")
    part(box(f"IN_ArmPocket{s}", (0.02, 0.07, 0.08), (side * 0.235, -0.005, 1.33), "Uniform"), f"UpperArm_{s}")
    part(tube(f"IN_Forearm{s}", (side * 0.19, 0, 1.18), (side * 0.2, 0, 0.935), [(0, 0.059), (0.6, 0.054), (1, 0.044)],
              "Uniform", n=8), f"LowerArm_{s}")
    part(blob(f"IN_Glove{s}", (side * 0.204, -0.005, 0.885), (0.034, 0.046, 0.062), "Tan", segs=8, rings=5),
         f"Hand_{s}")
    part(box(f"IN_Thumb{s}", (0.022, 0.025, 0.055), (side * 0.195, -0.05, 0.89), "Tan"), f"Hand_{s}")
    part(box(f"IN_Patch{s}", (0.008, 0.055, 0.06), (side * 0.247, -0.005, 1.335), "Gear"), f"UpperArm_{s}")
    # Legs: thighs with cargo pockets, knee pads, shins, boots.
    part(tube(f"IN_Thigh{s}", (side * 0.095, 0, 0.98), (side * 0.1, 0, 0.5), [(0, 0.103), (0.5, 0.095), (1, 0.075)],
              "Uniform", n=8), f"UpperLeg_{s}")
    part(box(f"IN_CargoPocket{s}", (0.03, 0.11, 0.14), (side * 0.18, 0.0, 0.72), "Uniform"), f"UpperLeg_{s}")
    part(tube(f"IN_Shin{s}", (side * 0.1, 0, 0.53), (side * 0.1, 0, 0.17), [(0, 0.074), (0.35, 0.072), (1, 0.058)],
              "Uniform", n=8), f"LowerLeg_{s}")
    part(box(f"IN_KneePad{s}", (0.1, 0.05, 0.12), (side * 0.1, -0.055, 0.5), "Gear", rot=(0.1, 0, 0)), f"LowerLeg_{s}")
    part(tube(f"IN_BootShaft{s}", (side * 0.1, 0, 0.22), (side * 0.1, 0, 0.06), [(0, 0.055), (1, 0.058)], "Tan", n=8),
         f"LowerLeg_{s}")
    part(box(f"IN_Boot{s}", (0.1, 0.18, 0.09), (side * 0.1, -0.03, 0.056), "Tan", taper=(1.0, 0.85)), f"Foot_{s}")
    part(box(f"IN_BootToe{s}", (0.095, 0.11, 0.062), (side * 0.1, -0.165, 0.045), "Tan", taper=(1.0, 1.0)), f"Toe_{s}")
    part(box(f"IN_Sole{s}", (0.108, 0.19, 0.022), (side * 0.1, -0.03, 0.011), "Dark"), f"Foot_{s}")
    part(box(f"IN_SoleToe{s}", (0.102, 0.12, 0.022), (side * 0.1, -0.165, 0.011), "Dark"), f"Toe_{s}")

if globals().get("VARIANT"):
    exec(open(B + "art_source/infantry/tech_variants_build.py").read())

# Rigid skinning: one vertex group per part, an Armature modifier, parented to the rig (the export joins them).
for name, bone in PARTS.items():
    o = bpy.data.objects[name]
    vg = o.vertex_groups.new(name=bone)
    vg.add(list(range(len(o.data.vertices))), 1.0, 'REPLACE')
    m = o.modifiers.new("Armature", 'ARMATURE')
    m.object = RIG
    mw = o.matrix_world.copy()
    o.parent = RIG
    o.matrix_world = mw
TeamColour = bpy.data.materials["M_IN_Uniform"]
TeamColour.name = "TeamColour"
RIG.data.pose_position = 'POSE'
soldier = stats()

# Rifle in the source rifle's frame: grip at the origin, barrel +X, top +Y, sides +/-Z (Blender axes).
kit_begin("Rifle", "RF")
mat("Dark", (0.022, 0.023, 0.025, 1))
mat("Furniture", (0.055, 0.052, 0.045, 1) if not SF else (0.22, 0.16, 0.08, 1))
box("RF_Receiver", (0.24, 0.075, 0.045), (0.09, 0.062, 0), "Dark")
box("RF_Rail", (0.46, 0.012, 0.028), (0.2, 0.106, 0), "Dark")
cyl("RF_Optic", 0.026, 0.12, (0.1, 0.15, 0), "X", "Dark", segs=8)
box("RF_OpticMount", (0.07, 0.025, 0.02), (0.1, 0.12, 0), "Dark")
box("RF_Grip", (0.038, 0.115, 0.03), (-0.008, -0.03, 0), "Furniture", rot=(0, 0, -0.3))
box("RF_TriggerGuard", (0.07, 0.01, 0.012), (0.045, -0.015, 0), "Dark")
box("RF_Mag", (0.058, 0.17, 0.028), (0.14, -0.055, 0), "Furniture", rot=(0, 0, 0.15))
box("RF_Handguard", (0.25, 0.055, 0.05), (0.335, 0.066, 0), "Furniture")
cyl("RF_Barrel", 0.01, 0.13, (0.52, 0.066, 0), "X", "Dark", segs=6)
cyl("RF_BufferTube", 0.017, 0.13, (-0.095, 0.067, 0), "X", "Dark", segs=6)
box("RF_Stock", (0.14, 0.075, 0.036), (-0.205, 0.045, 0), "Furniture", taper=(1.0, 1.0))
box("RF_Butt", (0.022, 0.12, 0.045), (-0.283, 0.036, 0), "Dark")
if SF:
    cyl("RF_Suppressor", 0.024, 0.17, (0.64, 0.066, 0), "X", "Dark", segs=8)
    box("RF_Laser", (0.08, 0.03, 0.035), (0.4, 0.128, 0), "Furniture")
    box("RF_Foregrip", (0.026, 0.07, 0.026), (0.36, 0.008, 0), "Dark")
else:
    cyl("RF_FlashHider", 0.015, 0.045, (0.605, 0.066, 0), "X", "Dark", segs=6)
    box("RF_FrontSight", (0.016, 0.055, 0.012), (0.445, 0.135, 0), "Dark")

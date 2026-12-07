"""Drone-branch tech art (tech-tree-art.md #11-15), headless:  blender --background --python <this file>

Every add-on is authored in its host drone's model frame (front -Y, ground Z=0): load it as an identity child of the
host GLB's root and it sits in place. Mounts with a payload carry a one-shot "Animation" that releases it.
"""
import bpy, math
from pathlib import Path
B = Path(__file__).resolve().parents[2].as_posix() + "/"
exec(open(B + "art_source/pipeline/model_kit.py").read())
OUT = B + "assets/models/drones/"


def begin(unit):
    bpy.ops.wm.read_homefile(use_empty=True)
    bpy.context.scene.render.fps = 24
    kit_begin(unit, "DT")
    mat("Dark", (0.025, 0.026, 0.028, 1))
    mat("Grey", (0.16, 0.17, 0.18, 1))
    mat("Olive", (0.11, 0.12, 0.06, 1))
    mat("Orange", (0.55, 0.16, 0.02, 1))
    mat("White", (0.6, 0.6, 0.56, 1))


def export(file, animated=False):
    bpy.ops.export_scene.gltf(filepath=OUT + file + ".glb", export_format='GLB', export_yup=True, export_apply=True,
                              export_animations=animated, export_animation_mode='ACTIVE_ACTIONS')
    print("BUILT", file, stats())


def jammer(prefix, parent=None, scale=1.0, at=(0, 0, 0), spinning=False):
    """Small quad carrying a flat radome and four blade antennas. `at` is the underside of its body."""
    hub = empty(prefix, at, parent)
    hub.scale = (scale,) * 3
    box(prefix + "_Body", (0.12, 0.16, 0.05), (0, 0, 0.045), "Olive", hub)
    cyl(prefix + "_Radome", 0.07, 0.025, (0, 0, 0.082), "Z", "White", hub, segs=12)
    for i, (sx, sy) in enumerate(((-1, -1), (1, -1), (1, 1), (-1, 1))):
        c = (sx * 0.17, sy * 0.17, 0.06)
        tube(f"{prefix}_Arm{i}", (sx * 0.05, sy * 0.06, 0.05), c, [(0, 0.011), (1, 0.009)], "Dark", hub, n=6)
        box(f"{prefix}_Antenna{i}", (0.008, 0.024, 0.11), (sx * 0.055, sy * 0.075, -0.005), "Dark", hub)
        pivot = empty(f"{prefix}_Rotor{i}", (c[0], c[1], c[2] + 0.022), hub)
        rotor(f"{prefix}_Rotor{i}", pivot, 2, 0.1, 0.022, root_r=0.01, thick=0.004, tip_chord=0.012, key="Grey")
        if spinning:
            spin(pivot, turns=2.0 * sx * sy)


def fpv(prefix, parent, scale, at):
    """Low-poly stand-in for the carried FPV (the free one is the real small_attack.glb)."""
    hub = empty(prefix, at, parent)
    hub.scale = (scale,) * 3
    for k, a in enumerate((math.pi / 4, -math.pi / 4)):
        box(f"{prefix}_Arm{k}", (0.4, 0.032, 0.01), (0, 0, 0.1), "Dark", hub, rot=(0, 0, a))
    box(prefix + "_Battery", (0.05, 0.13, 0.05), (0, 0.01, 0.13), "Olive", hub)
    tube(prefix + "_Warhead", (0, -0.33, 0.05), (0, 0.15, 0.05),
         [(0, 0.004), (0.18, 0.032), (0.3, 0.045), (0.8, 0.045), (1, 0.018)], "Olive", hub, n=8)
    for i, (sx, sy) in enumerate(((-1, -1), (1, -1), (1, 1), (-1, 1))):
        box(f"{prefix}_Prop{i}", (0.18, 0.022, 0.005), (sx * 0.135, sy * 0.135, 0.132), "Grey", hub, rot=(0, 0, 0.6 * i))


def release(pivot, drop, delay=0):
    """Hold, then fall `drop` metres: keys for the one-shot release."""
    scene = bpy.context.scene
    scene.frame_start, scene.frame_end = 1, 30
    x, y, z = pivot.location
    for frame, down in ((1, 0.0), (6 + delay, 0.0), (12 + delay, 0.2), (24 + delay, 1.0)):
        pivot.location = (x, y, z - drop * down)
        pivot.keyframe_insert("location", frame=frame)
    pivot.location = (x, y, z)


# 11. Airborne jammer: the free-flying jammer drone, then its mounts under a wing of the medium and large ISR.
begin("JammerDrone")
jammer("DT_Jammer", scale=1.0, at=(0, 0, 0.06), spinning=True)
export("jammer_drone", True)

for host, x, wing_z, y, scale in (("medium", 0.6, 0.35, -0.18, 1.0), ("large", 3.7, 1.57, -0.55, 2.6)):
    begin("JammerMount")
    box("DT_Pylon", (0.04 * scale, 0.14 * scale, 0.07 * scale), (x, y, wing_z - 0.04 * scale), "Dark")
    carry = empty("DT_Carry", (x, y, wing_z - 0.18 * scale))
    jammer("DT_Jammer", carry, scale)
    release(carry, 0.9 * scale)
    export(f"jammer_mount_{host}", True)

# 14. Marsupial: two FPVs under the large ISR's wings, released one after the other.
begin("Marsupial")
for k, side in enumerate((-1, 1)):
    box(f"DT_Pylon{k}", (0.1, 0.4, 0.2), (side * 2.4, -0.55, 1.46), "Dark")
    carry = empty(f"DT_Carry{k}", (side * 2.4, -0.5, 0.96))
    fpv(f"DT_FPV{k}", carry, 2.6, (0, 0, 0))
    release(carry, 2.5, delay=k * 5)
export("marsupial_mount", True)

# 12. Fiber-FPV: spool canister behind the small attack drone's warhead tail. The trailing fiber is drawn in Godot.
begin("FiberSpool")
box("DT_Bracket", (0.02, 0.03, 0.05), (0, 0.17, 0.075), "Dark")
cyl("DT_Canister", 0.05, 0.11, (0, 0.235, 0.062), "Y", "White", segs=14)
for k, y in enumerate((0.178, 0.292)):
    cyl(f"DT_Flange{k}", 0.056, 0.008, (0, y, 0.062), "Y", "Dark", segs=14)
tube("DT_Lead", (0, 0.295, 0.062), (0, 0.4, 0.05), [(0, 0.004), (1, 0.003)], "White", n=4)
export("fiber_spool")

# 13. Thermobaric: a fatter canister with orange bands that swallows the small attack drone's warhead.
begin("Thermobaric")
tube("DT_Canister", (0, -0.35, 0.047), (0, 0.075, 0.047),
     [(0, 0.012), (0.07, 0.04), (0.18, 0.054), (0.93, 0.054), (1, 0.044)], "Grey", n=12)
for k, y in enumerate((-0.2, -0.02)):
    cyl(f"DT_Band{k}", 0.057, 0.028, (0, y, 0.047), "Y", "Orange", segs=12)
export("thermobaric_charge")

# 15. Visible upgrades for the ISR drones: GPS-hardened antenna array (disc on a stalk) and radio-relay mast.
# host: (top surface y, z for GPS), (y, z for the relay), size
for host, gps, relay, s in (("small", (0.04, 0.2), (0.14, 0.19), 1.0),
                            ("medium", (-0.45, 0.32), (0.2, 0.31), 2.0),
                            ("large", (-1.7, 1.66), (0.4, 1.5), 7.0)):
    begin("GPSHardened")
    cyl("DT_Stalk", 0.008 * s, 0.03 * s, (0, gps[0], gps[1] + 0.012 * s), "Z", "Dark", segs=8)
    cyl("DT_Disc", 0.045 * s, 0.012 * s, (0, gps[0], gps[1] + 0.032 * s), "Z", "White", segs=14)
    for k in range(4):
        a = math.pi / 4 + k * math.pi / 2
        cyl(f"DT_Element{k}", 0.009 * s, 0.008 * s,
            (math.cos(a) * 0.026 * s, gps[0] + math.sin(a) * 0.026 * s, gps[1] + 0.041 * s), "Z", "Dark", segs=8)
    export(f"gps_hardened_{host}")

    begin("RadioRelay")
    box("DT_RelayBox", (0.05 * s, 0.07 * s, 0.025 * s), (0, relay[0], relay[1] + 0.012 * s), "Olive")
    for k, side in enumerate((-1, 1)):
        tube(f"DT_Whip{k}", (side * 0.018 * s, relay[0], relay[1] + 0.02 * s),
             (side * 0.065 * s, relay[0] + 0.02 * s, relay[1] + 0.15 * s), [(0, 0.005 * s), (1, 0.003 * s)], "Dark", n=5)
        cyl(f"DT_Tip{k}", 0.008 * s, 0.018 * s, (side * 0.065 * s, relay[0] + 0.02 * s, relay[1] + 0.155 * s), "Z",
            "Orange", segs=8)
    export(f"radio_relay_{host}")

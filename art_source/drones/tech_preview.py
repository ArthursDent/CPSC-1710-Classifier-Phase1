"""Review renders from the exported GLBs: blender --background --python art_source/drones/tech_preview.py -- <outdir>"""
import bpy, sys
from pathlib import Path
B = Path(__file__).resolve().parents[2].as_posix() + "/"
DRONES = B + "assets/models/drones/"
exec(open(B + "art_source/infantry/tech_preview.py").read().split("new()   # standing")[0])   # load / soldier / render


def host(drone, addons=(), x=0.0, scale=1.0):
    group = bpy.data.objects.new("group", None)
    bpy.context.scene.collection.objects.link(group)
    group.location.x, group.scale = x, (scale,) * 3
    for name in (drone, *addons):
        for o in load(DRONES + name + ".glb")[0]:
            if o.parent is None:
                o.parent = group


def shot(name, frame, azim, elev, target, dist, res=(1500, 700)):
    bpy.context.scene.frame_set(frame)
    render(name, azim, elev, target, dist, res, "TEXTURE")


new()   # FPV: standard, fiber-optic, thermobaric
host("small_attack", x=-0.6)
host("small_attack", ["fiber_spool"], x=0.0)
host("small_attack", ["thermobaric_charge"], x=0.6)
shot("7-fpv-variants", 1, 60, 12, (0, 0, 0.08), 3.2, (1500, 600))

new()
host("jammer_drone")
shot("8-jammer-drone", 1, 35, 18, (0, 0, 0.08), 1.2, (800, 600))

new()
host("medium_isr", ["jammer_mount_medium", "gps_hardened_medium", "radio_relay_medium"])
shot("9-medium-isr", 1, 30, 4, (0, 0.2, 0.25), 5.0)
shot("9b-medium-release", 24, 15, 2, (0.4, 0, -0.1), 4.5)

new()
host("large_isr", ["marsupial_mount", "gps_hardened_large", "radio_relay_large"])
shot("10-marsupial", 1, 30, 3, (0, 0, 1.2), 19.0)
shot("10b-marsupial-release", 29, 15, 2, (0, 0, 0.0), 17.0)

new()
host("large_isr", ["jammer_mount_large"])
shot("11-large-jammer", 1, 30, 3, (0, 0, 1.2), 19.0)

new()
host("small_isr", ["gps_hardened_small", "radio_relay_small"])
shot("12-small-isr", 1, 40, 18, (0, 0, 0.15), 1.9, (800, 600))

new()   # walk while flying
for i, frame in enumerate((0, 8, 16, 24)):
    soldier("rifleman", 0, "walk_control", frame, "drone_controller", ["operator_pack"], y=i * 1.5)
    ad = [o for o in bpy.data.objects if o.type == 'ARMATURE'][-1].animation_data
    strip = ad.nla_tracks.new().strips.new("hold", 0, ad.action)
    strip.action_frame_start, strip.action_frame_end = frame, frame + 0.001
    strip.frame_end, strip.extrapolation = 100, 'HOLD'
    ad.action = None
shot("13-walk-control", 1, 70, 8, (0, 2.25, 0.9), 10.0, (1500, 700))

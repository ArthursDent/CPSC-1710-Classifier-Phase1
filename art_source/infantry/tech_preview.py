"""Review renders from the exported GLBs: blender --background --python art_source/infantry/tech_preview.py -- <outdir>"""
import bpy, math, sys
from pathlib import Path
from mathutils import Vector, Matrix
B = Path(__file__).resolve().parents[2].as_posix() + "/"
OUT = sys.argv[sys.argv.index("--") + 1]
INF = B + "assets/models/infantry/"


def load(path):
    before = set(bpy.data.objects)
    actions = set(bpy.data.actions)
    bpy.ops.import_scene.gltf(filepath=path)
    new = [o for o in bpy.data.objects if o not in before]
    for o in new:
        if o.name.startswith("Icosphere"):
            o.hide_render = True
    return new, [a for a in bpy.data.actions if a not in actions]


def soldier(figure, x, clip, frame, hand=None, back=(), y=0.0, yaw=0.0):
    new, actions = load(INF + figure + ".glb")
    rig = next(o for o in new if o.type == 'ARMATURE')
    act = next(a for a in actions if a.name.split(".")[0] == clip)
    ad = rig.animation_data or rig.animation_data_create()
    for t in list(ad.nla_tracks):
        ad.nla_tracks.remove(t)
    ad.action = act
    ad.action_slot = act.slots[0]
    top = next(o for o in new if o.parent is None and o.type != 'MESH')
    top.location, top.rotation_mode, top.rotation_euler = (x, y, 0), 'XYZ', (0, 0, yaw)
    sockets = {o.name.split(".")[0]: o for o in new if o.name.startswith("Socket_")}
    for socket, items in (("Socket_Hand_R", [hand] if hand else []), ("Socket_Back", back)):
        for item in items:
            parts, _ = load(INF + item + ".glb")
            r = next(o for o in parts if o.parent is None)
            r.parent = sockets[socket]
            r.matrix_parent_inverse = Matrix.Identity(4)
    return top


def render(name, azim, elev, target, dist, res=(1500, 800), color="MATERIAL"):
    sc = bpy.context.scene
    cam = bpy.data.objects.new("cam", bpy.data.cameras.new("cam"))
    sc.collection.objects.link(cam)
    e, a, t = math.radians(elev), math.radians(azim), Vector(target)
    cam.location = t + Vector((math.sin(a) * math.cos(e), -math.cos(a) * math.cos(e), math.sin(e))) * dist
    cam.rotation_euler = (t - cam.location).to_track_quat('-Z', 'Y').to_euler()
    cam.data.lens = 60
    sc.camera, sc.render.engine = cam, 'BLENDER_WORKBENCH'
    sh = sc.display.shading
    sh.light, sh.color_type, sh.show_shadows, sh.show_cavity = 'STUDIO', color, True, True
    sc.render.resolution_x, sc.render.resolution_y = res
    sc.render.filepath = f"{OUT}/{name}.png"
    bpy.ops.render.render(write_still=True)


def scene(frame=0):
    bpy.context.scene.frame_set(frame)


def new():
    bpy.ops.wm.read_homefile(use_empty=True)
    bpy.context.scene.render.fps = 24


new()   # standing: regular, machine gunner, heavy armour + grenades, stinger gunner, sniper team
soldier("rifleman", -4.0, "idle_rifle", 0, "rifle")
soldier("rifleman", -2.6, "idle_rifle", 0, "machine_gun")
soldier("rifleman_armour", -1.2, "idle_rifle", 0, "rifle", ["grenade_pouches"])
soldier("rifleman", 0.4, "idle_heavy", 0, "stinger_launcher")
soldier("ghillie_sniper", 2.2, "idle_rifle", 0, "sniper_rifle")
soldier("ghillie_sniper", 3.5, "idle", 0, "spotting_scope")
soldier("ghillie_sniper", 4.8, "idle_rifle", 0, "rifle")
scene()
render("1-soldiers", 20, 10, (0.4, 0, 1.0), 17.0)

new()   # stowed weapons, from behind
for i, item in enumerate(("machine_gun_stowed", "sniper_rifle_stowed", "javelin_stowed", "stinger_stowed")):
    soldier("rifleman", -2.4 + 1.6 * i, "idle_rifle", 0, "rifle", [item])
scene()
render("2-stowed", 165, 12, (0, 0, 1.15), 11.5)

new()   # prone with machine gun and sniper rifle
soldier("rifleman", -1.0, "prone_aim", 0, "machine_gun")
soldier("ghillie_sniper", 1.0, "prone_aim", 0, "sniper_rifle")
scene()
render("3-prone", 55, 22, (0, 0, 0.25), 5.5)
render("3b-prone-side", 90, 4, (0, 0, 0.35), 6.0, (1500, 500))

new()
for i, f in enumerate((0, 5, 9, 16, 24)):
    soldier("rifleman", 0, "prone_deploy", f, "machine_gun", y=i * 2.2)
    rigs = [o for o in bpy.data.objects if o.type == 'ARMATURE']
    ad = rigs[-1].animation_data
    track = ad.nla_tracks.new()
    strip = track.strips.new("hold", 0, ad.action)
    strip.action_frame_start, strip.action_frame_end = f, f + 0.001
    strip.frame_end = 100
    strip.extrapolation = 'HOLD'
    ad.action = None
scene(1)
render("4-deploy-sequence", 90, 8, (0, 4.4, 0.7), 17.0, (1700, 450))

new()   # fast rope off the Chinook ramp
load(B + "assets/models/aircraft/chinook.glb")
top = [o for o in bpy.data.objects if o.parent is None]
for o in top:
    o.location.z += 9.0
parts, _ = load(INF + "fast_rope.glb")
r = next(o for o in parts if o.parent is None)
r.location.z = 9.0
for o in parts:
    if o.type == 'MESH':
        o.scale.z = 11.6
for z, x in ((2.0, 0.7), (6.0, -0.7)):
    soldier("rifleman", x, "rope_slide", 0, y=7.78).location.z = z
scene()
render("5-fast-rope", 78, 6, (0, 3, 6.5), 36.0, (1200, 900))
render("5b-rope-close", 65, 8, (0.7, 7.6, 3.0), 5.0, (700, 900))

new()
load(B + "assets/models/buildings/research_facility.glb")
scene()
render("6-research-facility", -30 + 180, 30, (0, 0, 4), 74.0, (1500, 900))

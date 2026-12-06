"""Tech-tree props, headless:  blender --background --python art_source/infantry/tech_gear_build.py

Hand items use the rifle frame (identity child of Socket_Hand_R: grip at origin, barrel +X, top +Y).
*_stowed and grenade_pouches are identity children of Socket_Back. Weapon bipods are separate *_bipod meshes whose
origin is the hinge: shown deployed; rotate about the weapon's side axis to fold. Rope meshes hang 1 m below their
origin at the Chinook's ramp (identity child of Chinook_Root); scale their height to the hover height.
Writes assets/models/infantry/*.glb and tech_gear.blend (all props, side by side at the origin).
"""
import bpy, math
from pathlib import Path
from mathutils import Matrix, Vector
B = Path(__file__).resolve().parents[2].as_posix() + "/"
OUT = B + "assets/models/infantry/"
bpy.ops.wm.open_mainfile(filepath=B + "art_source/infantry/rifleman.blend")
rig = bpy.data.objects["Rig"]
rig.data.pose_position = 'REST'
bpy.context.view_layer.update()
BACK = bpy.data.objects["Socket_Back"].matrix_world.copy()
bpy.ops.wm.read_homefile(use_empty=True)
exec(open(B + "art_source/pipeline/model_kit.py").read())
kit_begin("TechGear", "TG")
bpy.data.objects.remove(bpy.data.objects["TechGear_Root"])
KIT["root"] = None
for key, color in {"Dark": (.022, .023, .025, 1), "Steel": (.16, .16, .16, 1), "Tan": (.30, .21, .10, 1),
                   "Olive": (.10, .12, .05, 1), "Glass": (.03, .09, .13, 1), "Gear": (.20, .16, .085, 1),
                   "Rope": (.28, .22, .11, 1)}.items():
    mat(key, color)


def root(name):
    KIT["root"] = None
    KIT["root"] = empty(name, (0, 0, 0))
    return KIT["root"]


def join(parts, name):
    with bpy.context.temp_override(active_object=parts[0], selected_objects=parts, selected_editable_objects=parts):
        bpy.ops.object.join()
    parts[0].name = parts[0].data.name = name
    return parts[0]


def finish(r, name, hinge=None):
    """Join the root's meshes (bipod kept apart, origin at its hinge) and export root + children."""
    bpy.context.view_layer.update()
    meshes = [o for o in r.children if o.type == 'MESH']
    legs = [o for o in meshes if "Bipod" in o.name]
    body = [o for o in meshes if o not in legs]
    for o in meshes:
        o.data.transform(o.matrix_world)   # bake object transforms so origins are the root's
        o.matrix_world = Matrix.Identity(4)
    if body:
        join(body, "TG_" + name)
    if legs:
        leg = join(legs, "TG_" + name + "_bipod")
        leg.data.transform(Matrix.Translation(-Vector(hinge)))
        leg.location = hinge
    for o in bpy.context.view_layer.objects:
        o.select_set(o == r or o in r.children_recursive)
    bpy.ops.export_scene.gltf(filepath=OUT + name + ".glb", export_format='GLB', use_selection=True,
                              export_yup=True, export_apply=True, export_animations=False)
    print("BUILT", name)


def bipod(x, y_hinge):
    for s in (-1, 1):
        tube(f"TG_Bipod{s}{x}", (x, y_hinge, s * .02), (x + .04, -.255, s * .13), [(0, .011), (1, .009)], "Steel", n=6)
        box(f"TG_BipodFoot{s}{x}", (.045, .012, .035), (x + .04, -.26, s * .13), "Dark")


def machine_gun():  # belt-fed M249/M240 shape: long barrel, carry handle, box magazine
    box("TG_MG_Receiver", (.36, .085, .06), (.08, .065, 0), "Dark")
    box("TG_MG_Cover", (.2, .03, .064), (.07, .12, 0), "Dark")
    box("TG_MG_Handguard", (.2, .06, .066), (.34, .052, 0), "Tan")
    cyl("TG_MG_Barrel", .016, .36, (.62, .07, 0), "X", "Dark", segs=8)
    cyl("TG_MG_Gas", .009, .22, (.52, .038, 0), "X", "Steel", segs=6)
    cyl("TG_MG_Hider", .023, .06, (.82, .07, 0), "X", "Dark", segs=8)
    box("TG_MG_Handle", (.12, .014, .014), (.36, .17, 0), "Dark")
    box("TG_MG_HandlePost", (.014, .07, .014), (.41, .13, 0), "Dark")
    box("TG_MG_Grip", (.04, .115, .032), (-.008, -.028, 0), "Dark", rot=(0, 0, -.3))
    box("TG_MG_Box", (.12, .13, .11), (.13, -.045, -.025), "Olive")
    box("TG_MG_Belt", (.04, .06, .045), (.13, .045, -.05), "Steel")
    box("TG_MG_StockTube", (.17, .035, .035), (-.185, .068, 0), "Dark")
    box("TG_MG_Butt", (.04, .14, .05), (-.285, .035, 0), "Tan")


def sniper_rifle():  # long bolt-action with a big scope and suppressor
    box("TG_SN_Receiver", (.3, .06, .045), (.07, .06, 0), "Dark")
    box("TG_SN_Chassis", (.32, .045, .052), (.36, .052, 0), "Tan")
    cyl("TG_SN_Barrel", .013, .34, (.68, .066, 0), "X", "Dark", segs=8)
    cyl("TG_SN_Suppressor", .027, .22, (.94, .066, 0), "X", "Tan", segs=10)
    cyl("TG_SN_Scope", .027, .26, (.1, .155, 0), "X", "Dark", segs=10)
    cyl("TG_SN_Objective", .041, .08, (.26, .155, 0), "X", "Dark", segs=10)
    cyl("TG_SN_Eyepiece", .034, .06, (-.055, .155, 0), "X", "Dark", segs=10)
    for x in (.03, .17):
        box(f"TG_SN_Ring{x}", (.025, .06, .02), (x, .11, 0), "Dark")
    cyl("TG_SN_Bolt", .008, .07, (.02, .065, -.05), "Z", "Steel", segs=6)
    box("TG_SN_Grip", (.04, .115, .032), (-.008, -.028, 0), "Tan", rot=(0, 0, -.3))
    box("TG_SN_Mag", (.075, .075, .03), (.11, -.005, 0), "Dark")
    box("TG_SN_Stock", (.2, .06, .038), (-.18, .062, 0), "Tan")
    box("TG_SN_Cheek", (.11, .03, .04), (-.17, .103, 0), "Dark")
    box("TG_SN_Butt", (.035, .15, .045), (-.29, .035, 0), "Dark")


for name, build, hinge in (("machine_gun", machine_gun, (.5, .035, 0)), ("sniper_rifle", sniper_rifle, (.48, .035, 0))):
    r = root(name + "_root")
    build()
    bipod(hinge[0], hinge[1])
    finish(r, name, hinge)

r = root("stinger_root")  # fitted like the SA-7 to the *_heavy clips: tube axis 0.2 above the grip
SY = .205
cyl("TG_ST_Tube", .045, 1.45, (-.04, SY, -.025), "X", "Olive", segs=12)
cyl("TG_ST_FrontCap", .056, .1, (.7, SY, -.025), "X", "Tan", segs=12)
cyl("TG_ST_RearCap", .056, .08, (-.76, SY, -.025), "X", "Tan", segs=12)
box("TG_ST_Grip", (.032, .15, .032), (.012, .045, -.01), "Dark")
box("TG_ST_Gripstock", (.3, .06, .045), (.14, .135, -.02), "Dark")
cyl("TG_ST_BCU", .032, .12, (.3, .08, -.02), "Y", "Steel", segs=10)
for z in (-.19, -.09):
    box(f"TG_ST_IFFRail{z}", (.012, .2, .008), (.44, SY - .02, z), "Dark")   # the folding IFF antenna lattice
for y in (SY - .11, SY - .02, SY + .07):
    box(f"TG_ST_IFFBar{y}", (.012, .008, .11), (.44, y, -.14), "Dark")
box("TG_ST_IFFArm", (.02, .02, .09), (.44, SY - .02, -.07), "Dark")
box("TG_ST_Sight", (.02, .09, .05), (.3, SY + .085, -.055), "Dark")
finish(r, "stinger_launcher")

r = root("scope_root")  # the sniper team's spotter
cyl("TG_SC_Body", .042, .22, (.07, .06, 0), "X", "Tan", segs=10)
cyl("TG_SC_Objective", .056, .08, (.2, .06, 0), "X", "Dark", segs=10)
cyl("TG_SC_Eyepiece", .026, .07, (-.07, .06, 0), "X", "Dark", segs=8)
box("TG_SC_Foot", (.08, .045, .03), (.04, .01, 0), "Dark")
finish(r, "spotting_scope")

r = root("grenade_root")
blob("TG_GR_Body", (.02, .01, 0), (.033, .04, .033), "Olive", segs=10, rings=7)
cyl("TG_GR_Fuse", .012, .035, (.02, .06, 0), "Y", "Steel", segs=6)
box("TG_GR_Lever", (.012, .06, .008), (.04, .045, 0), "Steel", rot=(0, 0, .35))
finish(r, "grenade")


def to_back(r):
    """Parts authored in rest-pose world space (front -Y, up +Z) -> Socket_Back's frame."""
    bpy.context.view_layer.update()
    for o in r.children:
        if o.type == 'MESH':
            o.data.transform(BACK.inverted() @ o.matrix_world)
            o.matrix_world = Matrix.Identity(4)


r = root("pouches_root")  # three grenades on the belt line, clear of the magazine pouches
for x in (-.17, .17, .12):
    y = -.12 if abs(x) > .15 else -.17
    box(f"TG_GP_Pouch{x}", (.065, .055, .075), (x, y, 1.11), "Gear")
    blob(f"TG_GP_Grenade{x}", (x, y - .005, 1.165), (.028, .028, .032), "Olive", segs=8, rings=5)
    cyl(f"TG_GP_Fuse{x}", .009, .025, (x, y - .005, 1.2), "Z", "Steel", segs=6)
to_back(r)
finish(r, "grenade_pouches")

# Stowed weapons: slung diagonally behind the pack (pack rear face y=.29). Weapon X -> up-diagonal, Z -> rearward.
for source, stowed, offset in (("machine_gun", "machine_gun_stowed", .36), ("sniper_rifle", "sniper_rifle_stowed", .36),
                               ("javelin_launcher", "javelin_stowed", .44), ("stinger_launcher", "stinger_stowed", .37)):
    before = set(bpy.data.objects)
    bpy.ops.import_scene.gltf(filepath=OUT + source + ".glb")
    new = [o for o in bpy.data.objects if o not in before]
    bpy.context.view_layer.update()
    meshes = [o for o in new if o.type == 'MESH']
    pts = [o.matrix_world @ v.co for o in meshes if "bipod" not in o.name for v in o.data.vertices]
    centre = Vector([(min(p[i] for p in pts) + max(p[i] for p in pts)) / 2 for i in range(3)])
    along = Vector((.5, 0, .87)).normalized()
    out = Vector((0, 1, 0))
    turn = Matrix((along, out.cross(along), out)).transposed().to_4x4()
    place = Matrix.Translation((0, offset, 1.27)) @ turn @ Matrix.Translation(-centre)
    r = root(stowed + "_root")
    for o in meshes:
        world = o.matrix_world.copy()
        if "bipod" in o.name:   # folded back along the barrel
            hinge = world.translation
            world = Matrix.Translation(hinge) @ Matrix.Rotation(-math.pi / 2, 4, 'Z') @ Matrix.Translation(-hinge) @ world
        o.parent = None
        o.data.transform(BACK.inverted() @ place @ world)
        o.matrix_world = Matrix.Identity(4)
        o.parent = r
        o.name = o.name.replace("_bipod", "_legs")
    for o in new:
        if o.type != 'MESH':
            bpy.data.objects.remove(o)
    finish(r, stowed)

r = root("rope_root")  # Chinook ramp, both sides: Blender (±0.7, 7.5, 2.6)
for side, s in ((1, "L"), (-1, "R")):
    o = cyl(f"FR_Rope{s}", .035, 1.0, (0, 0, -.5), "Z", "Rope", segs=8)
    o.data.name = o.name
    o.location = (side * .7, 7.5, 2.6)
for o in bpy.context.view_layer.objects:
    o.select_set(o == r or o in r.children_recursive)
bpy.ops.export_scene.gltf(filepath=OUT + "fast_rope.glb", export_format='GLB', use_selection=True, export_yup=True,
                          export_apply=True, export_animations=False)
print("BUILT fast_rope")
bpy.ops.wm.save_as_mainfile(filepath=B + "art_source/infantry/tech_gear.blend")

"""Build the three editable HUD scenes and render their game textures in Blender."""

import math
from pathlib import Path

import bpy
from mathutils import Vector


HERE = Path(__file__).resolve().parent
OUTPUT = HERE.parents[1] / "assets" / "ui" / "side_tiles"


def material(name, color, metallic=0.0, roughness=0.38):
    mat = bpy.data.materials.new(name)
    mat.diffuse_color = (*color, 1.0)
    mat.use_nodes = True
    shader = mat.node_tree.nodes.get("Principled BSDF")
    shader.inputs["Base Color"].default_value = (*color, 1.0)
    shader.inputs["Metallic"].default_value = metallic
    shader.inputs["Roughness"].default_value = roughness
    return mat


def finish(obj, name, mat, bevel=0.0, smooth=False):
    obj.name = name
    obj.data.materials.append(mat)
    if smooth:
        for face in obj.data.polygons:
            face.use_smooth = True
    if bevel:
        edge = obj.modifiers.new("Rounded edges", "BEVEL")
        edge.width = bevel
        edge.segments = 3
        normals = obj.modifiers.new("Weighted normals", "WEIGHTED_NORMAL")
        normals.keep_sharp = True
    return obj


def block(name, position, dimensions, mat, bevel=0.07):
    bpy.ops.mesh.primitive_cube_add(size=1, location=position)
    obj = bpy.context.object
    obj.scale = dimensions
    bpy.ops.object.transform_apply(location=False, rotation=False, scale=True)
    return finish(obj, name, mat, bevel)


def cylinder(name, start, end, radius, mat, bevel=0.025, end_radius=None):
    a, b = Vector(start), Vector(end)
    direction = b - a
    if end_radius is None:
        bpy.ops.mesh.primitive_cylinder_add(vertices=32, radius=radius, depth=direction.length, location=(a+b)*0.5)
    else:
        bpy.ops.mesh.primitive_cone_add(vertices=32, radius1=radius, radius2=end_radius, depth=direction.length, location=(a+b)*0.5)
    obj = bpy.context.object
    obj.rotation_euler = direction.to_track_quat("Z", "Y").to_euler()
    return finish(obj, name, mat, bevel, True)


def sphere(name, position, dimensions, mat):
    bpy.ops.mesh.primitive_uv_sphere_add(segments=24, ring_count=12, radius=1, location=position)
    obj = bpy.context.object
    obj.scale = dimensions
    return finish(obj, name, mat, smooth=True)


def tube(name, points, width, mat):
    curve = bpy.data.curves.new(name, "CURVE")
    curve.dimensions = "3D"
    curve.resolution_u = 16
    curve.bevel_depth = width
    curve.bevel_resolution = 4
    curve.use_fill_caps = True
    spline = curve.splines.new("BEZIER")
    spline.bezier_points.add(len(points)-1)
    for point, position in zip(spline.bezier_points, points):
        point.co = position
        point.handle_left_type = point.handle_right_type = "AUTO"
    obj = bpy.data.objects.new(name, curve)
    bpy.context.collection.objects.link(obj)
    curve.materials.append(mat)


def aim(obj, target):
    obj.rotation_euler = (Vector(target)-obj.location).to_track_quat("-Z", "Y").to_euler()


def light(name, location, target, power, color, size):
    data = bpy.data.lights.new(name, "AREA")
    data.energy, data.color, data.shape, data.size = power, color, "DISK", size
    obj = bpy.data.objects.new(name, data)
    bpy.context.collection.objects.link(obj)
    obj.location = location
    aim(obj, target)


def studio(name, output, camera, target, width, floor):
    scene = bpy.data.scenes.new(name)
    bpy.context.window.scene = scene
    scene.render.engine = "CYCLES"
    scene.cycles.samples = 32
    scene.cycles.use_denoising = True
    scene.render.resolution_x = 384
    scene.render.resolution_y = 240
    scene.render.resolution_percentage = 100
    scene.render.image_settings.file_format = "PNG"
    scene.render.filepath = str(OUTPUT / output)
    scene.view_settings.view_transform = "AgX"
    scene.world = bpy.data.worlds.new(name + " ambient")
    scene.world.use_nodes = True
    scene.world.node_tree.nodes["Background"].inputs[0].default_value = (0.14, 0.18, 0.23, 1)
    scene.world.node_tree.nodes["Background"].inputs[1].default_value = 0.35
    camera_data = bpy.data.cameras.new(name)
    camera_data.type, camera_data.ortho_scale = "ORTHO", width
    scene.camera = bpy.data.objects.new(name, camera_data)
    bpy.context.collection.objects.link(scene.camera)
    scene.camera.location = camera
    aim(scene.camera, target)
    light("Soft key", (-3, -5, 6), target, 760, (0.78, 0.88, 1.0), 4.0)
    light("Warm rim", (3, 3, 5), target, 1020, (1.0, 0.72, 0.47), 3.0)
    light("Front fill", (5, -4, 3), target, 340, (0.56, 0.70, 1.0), 3.0)
    block("Studio surface", (0, 0, -0.10), (200, 200, 0.18), floor, 0)
    return scene


def microscope(steel, dark, ivory, teal):
    block("Foot", (0, 0, 0.13), (1.72, 1.20, 0.25), dark, 0.17)
    block("Cast base", (0, 0, 0.25), (1.52, 1.04, 0.23), ivory, 0.16)
    tube("C-shaped support", [(0.48, 0, 0.32), (0.67, 0, 0.74), (0.67, 0, 1.46),
        (0.46, 0, 1.96), (0.03, 0, 2.07), (-0.28, 0, 1.98)], 0.16, ivory)
    block("Specimen stage", (-0.26, 0, 0.93), (0.97, 0.74, 0.12), dark, 0.06)
    block("Glass slide", (-0.33, -0.03, 1.008), (0.57, 0.30, 0.032), teal, 0.012)
    cylinder("Lamp condenser", (-0.30, 0, 0.34), (-0.30, 0, 0.60), 0.21, steel)
    cylinder("Condenser lens", (-0.30, 0, 0.59), (-0.30, 0, 0.64), 0.16, teal)
    cylinder("Inclined body", (-0.36, 0, 1.68), (-0.74, 0, 2.36), 0.20, ivory)
    cylinder("Eyepiece base", (-0.65, 0, 2.20), (-0.81, 0, 2.50), 0.14, steel)
    cylinder("Rubber eyecup", (-0.80, 0, 2.46), (-0.89, 0, 2.59), 0.19, dark)
    cylinder("Eyepiece lens", (-0.87, 0, 2.56), (-0.89, 0, 2.60), 0.116, teal)
    cylinder("Turret", (-0.35, 0, 1.56), (-0.35, 0, 1.79), 0.26, dark)
    for x, y, lens_depth in [(-0.50, -0.10, 1.22), (-0.23, 0.15, 1.34), (-0.18, -0.16, 1.31)]:
        cylinder("Objective", (x, y, lens_depth), (x, y, 1.59), 0.091, steel)
        cylinder("Objective index ring", (x, y, lens_depth+0.025), (x, y, lens_depth+0.072), 0.095, teal)
    for side in [-1, 1]:
        cylinder("Focus knob", (0.53, 0, 1.26), (0.53, side*0.33, 1.26), 0.205, dark)
        cylinder("Focus cap", (0.53, side*0.32, 1.26), (0.53, side*0.35, 1.26), 0.135, steel)


def weighing_scale(brass, dark, red):
    block("Iron plinth", (0, 0, 0.13), (1.38, 1.05, 0.25), dark, 0.15)
    cylinder("Column foot", (0, 0, 0.24), (0, 0, 0.40), 0.35, brass)
    cylinder("Column", (0, 0, 0.39), (0, 0, 2.13), 0.105, brass, end_radius=0.075)
    sphere("Finial", (0, 0, 2.24), (0.13, 0.13, 0.13), brass)
    arm_left, arm_right = (-1.23, 0, 1.57), (1.23, 0, 2.15)
    cylinder("Tilted beam", arm_left, arm_right, 0.085, brass)
    cylinder("Pivot", (0, -0.16, 1.87), (0, 0.16, 1.87), 0.15, dark)
    cylinder("Pivot cap", (0, -0.19, 1.87), (0, -0.14, 1.87), 0.09, brass)
    for x, _, top in (arm_left, arm_right):
        pan = top - 1.10
        sphere("Suspension eye", (x, 0, top), (0.10, 0.10, 0.10), brass)
        for angle in (0, 2*math.pi/3, 4*math.pi/3):
            end = (x+0.42*math.cos(angle), 0.42*math.sin(angle), pan+0.085)
            cylinder("Suspension cord", (x, 0, top-0.06), end, 0.025, brass, 0.007)
        cylinder("Pan body", (x, 0, pan-0.06), (x, 0, pan+0.07), 0.32, brass, end_radius=0.46)
        cylinder("Pan rim", (x, 0, pan+0.05), (x, 0, pan+0.105), 0.46, brass)
        cylinder("Pan inset", (x, 0, pan+0.104), (x, 0, pan+0.112), 0.38, dark, 0.005)
    for x, y, h in [(-1.33, -0.07, 0.31), (-1.05, 0.06, 0.22)]:
        cylinder("Weight", (x, y, 0.59), (x, y, 0.59+h), 0.129, red, 0.03, 0.09)
        sphere("Weight knob", (x, y, 0.62+h), (0.055, 0.055, 0.045), brass)


def soldier(name, x, y, facing, scale, team, trim, dark, skin):
    def point(dx, dy, z):
        return (x + facing*dx*scale, y + facing*dy*scale, z*scale)

    for back in [False, True]:
        foot_x, foot_y = (-0.25, 0.17) if back else (0.29, -0.15)
        boot = block(name+" boot", point(foot_x, foot_y, 0.12), (0.33*scale, 0.21*scale, 0.23*scale), dark)
        boot.rotation_euler.z = 0.10 if facing > 0 else math.pi + 0.10
        knee = point(foot_x+0.025, foot_y, 0.53)
        cylinder(name+" shin", point(foot_x, foot_y, 0.16), knee, 0.10*scale, team, 0.035)
        cylinder(name+" thigh", knee, point(0.0, foot_y*0.65, 0.91), 0.13*scale, team, 0.034)
        sphere(name+" knee pad", point(foot_x+0.09, foot_y, 0.53), (0.085*scale, 0.106*scale, 0.12*scale), trim)
    torso = block(name+" vest", point(0.03, 0, 1.15), (0.39*scale, 0.58*scale, 0.58*scale), team, 0.10)
    torso.rotation_euler.y = facing*0.16
    block(name+" webbing", point(0.22, -0.01, 1.11), (0.09*scale, 0.44*scale, 0.29*scale), trim)
    block(name+" pack", point(-0.23, 0.04, 1.17), (0.23*scale, 0.42*scale, 0.40*scale), trim)
    sphere(name+" face", point(0.10, 0, 1.63), (0.18*scale, 0.16*scale, 0.20*scale), skin)
    sphere(name+" helmet", point(0.076, 0, 1.75), (0.23*scale, 0.21*scale, 0.17*scale), team)
    block(name+" visor", point(0.228, 0, 1.68), (0.095*scale, 0.27*scale, 0.10*scale), dark, 0.034)
    for shoulder, elbow, hand in [
        (point(0.04, -0.28, 1.36), point(0.22, -0.33, 1.10), point(0.42, -0.25, 1.25)),
        (point(0.07, 0.27, 1.36), point(0.36, 0.22, 1.14), point(0.65, -0.20, 1.27)),
    ]:
        cylinder(name+" upper sleeve", shoulder, elbow, 0.09*scale, team)
        cylinder(name+" forearm", elbow, hand, 0.075*scale, team)
        sphere(name+" glove", hand, (0.08*scale,)*3, trim)
    block(name+" carbine silhouette", point(0.51, -0.25, 1.32), (0.58*scale, 0.14*scale, 0.12*scale), dark)
    cylinder(name+" barrel", point(0.73, -0.25, 1.34), point(0.98, -0.25, 1.34), 0.033*scale, dark, 0.008)
    block(name+" magazine", point(0.51, -0.25, 1.21), (0.11*scale, 0.11*scale, 0.18*scale), dark, 0.024)


def main():
    bpy.ops.wm.read_factory_settings(use_empty=True)
    OUTPUT.mkdir(parents=True, exist_ok=True)
    floor = material("Slate studio", (0.033, 0.051, 0.069), roughness=0.64)
    steel = material("Brushed steel", (0.40, 0.52, 0.59), metallic=0.65)
    dark = material("Graphite", (0.045, 0.059, 0.073), metallic=0.34)
    ivory = material("Ivory enamel", (0.69, 0.79, 0.79), metallic=0.14)
    teal = material("Turquoise optical glass", (0.022, 0.42, 0.43), metallic=0.30)
    brass = material("Brass", (0.72, 0.41, 0.12), metallic=0.68)
    red = material("Oxide red", (0.56, 0.033, 0.045), metallic=0.17)
    blue = material("Cobalt", (0.025, 0.19, 0.58), metallic=0.12)
    blue_trim = material("Blue webbing", (0.095, 0.34, 0.65), metallic=0.14)
    red_trim = material("Red webbing", (0.68, 0.10, 0.08), metallic=0.10)
    skin = material("Warm resin", (0.61, 0.44, 0.31), roughness=0.5)

    research = studio("Research", "research.png", (3.2, -8, 4.5), (-0.08, 0, 1.29), 4.95, floor)
    microscope(steel, dark, ivory, teal)
    shortage = studio("Shortage", "shortage.png", (2, -8, 4.3), (0, 0, 1.08), 4.45, floor)
    weighing_scale(brass, dark, red)
    contact = studio("Troops in contact", "contact.png", (0, -9, 5), (0, 0, 0.90), 5.05, floor)
    soldier("Blue rear", -1.54, 0.58, 1, 0.86, blue, blue_trim, dark, skin)
    soldier("Red rear", 1.54, 0.58, -1, 0.86, red, red_trim, dark, skin)
    soldier("Blue lead", -1.12, -0.32, 1, 1, blue, blue_trim, dark, skin)
    soldier("Red lead", 1.12, -0.32, -1, 1, red, red_trim, dark, skin)
    bpy.context.window.scene = research
    bpy.context.preferences.filepaths.save_version = 0
    bpy.ops.wm.save_as_mainfile(filepath=str(HERE / "side_tiles.blend"))
    for scene in (research, shortage, contact):
        bpy.context.window.scene = scene
        bpy.ops.render.render(write_still=True)


if __name__ == "__main__":
    main()

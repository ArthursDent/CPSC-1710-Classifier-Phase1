extends Node3D

# Active Drone Defense roof turret (planning/tech-tree-art.md #18). Render only: it slews toward the drone the
# vehicle last shot at and flashes on each intercept attempt; between engagements it holds its last heading.
const SCENE = preload("res://assets/models/vehicles/drone_defense_turret.glb")
const MuzzleFlash = preload("res://prototype3d/muzzle_flash.gd")
const SLEW := 5.0 # Radians per second, yaw and elevation.
const FLASH_SECONDS := 0.08
const MODEL_SCALE := 1.25 # Slightly oversized so it reads from the RTS camera.

var yaw_node: Node3D
var pitch_node: Node3D
var muzzle: MeshInstance3D
var flash := 0.0
var last_shot: Dictionary = {}
static var _roofs := {} # Turret mesh id -> roof mount point, measured once per model.

func _init() -> void:
	name = "DroneDefenseTurret"
	var model: Node3D = SCENE.instantiate()
	add_child(model)
	yaw_node = model.find_child("DD_Yaw",true,false)
	pitch_node = model.find_child("DD_Pitch",true,false)
	muzzle = MuzzleFlash.create(0.06)
	muzzle.visible = false
	muzzle.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	model.find_child("DD_Muzzle",true,false).add_child(muzzle)

# Mounts on a main gun turret's roof when there is one (it traverses with it), else beside the hull's team marking,
# else on top of the hull. `front_minus_z`: the hull frame faces -Z. `barrel` is left out of the roof measurement.
static func mount(hull: Node3D, front_minus_z: bool, gun_turret: Node3D = null, barrel: Node3D = null) -> Node3D:
	var turret := new()
	var mark: Node3D = hull.get_node_or_null("TeamMarking")
	var forward := -1.0 if front_minus_z else 1.0
	if gun_turret != null:
		turret.position = _turret_roof(gun_turret,barrel)
		turret.rotation.y = PI if front_minus_z else 0.0
		turret.scale = Vector3.ONE*MODEL_SCALE
		gun_turret.add_child(turret)
		return turret
	if mark != null: # Marks sit on a roof's rear half: step forward and off-centre so the team colour stays visible.
		turret.position = mark.position+Vector3(0.3,0.015,0.6*forward)
		turret.position.y = _surface_y(hull,turret.position) # Marks can float (mortar buggy); sit on the hull.
	else:
		var top := AABB()
		var first := true
		for part: MeshInstance3D in hull.find_children("*","MeshInstance3D",true,false):
			var bounds: AABB = hull.global_transform.affine_inverse()*part.global_transform*part.get_aabb()
			top = bounds if first else top.merge(bounds)
			first = false
		turret.position = Vector3(top.get_center().x,top.end.y,top.get_center().z)
	turret.rotation.y = PI if front_minus_z else 0.0 # The model's gun points along its +Z.
	turret.scale = Vector3.ONE*MODEL_SCALE
	hull.add_child(turret)
	return turret

# Highest hull vertex at or below `at` within the turret's footprint, or at.y when nothing is under it.
static func _surface_y(hull: Node3D, at: Vector3) -> float:
	var best := -INF
	for part: MeshInstance3D in hull.find_children("*","MeshInstance3D",true,false):
		if part.name == "TeamMarking": continue
		var placement: Transform3D = hull.global_transform.affine_inverse()*part.global_transform
		for point: Vector3 in part.mesh.surface_get_arrays(0)[Mesh.ARRAY_VERTEX]:
			var q: Vector3 = placement*point
			if q.y <= at.y and Vector2(q.x-at.x,q.z-at.z).length_squared() < 0.09: best = maxf(best,q.y) # Only lowers: masts and whips never lift it.
	return at.y if best == -INF else best

# Off-centre, slightly to the rear, at the 90th-percentile height of the turret's middle (ignores antennas and tips).
static func _turret_roof(gun_turret: Node3D, barrel: Node3D) -> Vector3:
	var parts := gun_turret.find_children("*","MeshInstance3D",true,false).filter(func(m): return barrel == null or not barrel.is_ancestor_of(m))
	var key: int = parts[0].mesh.get_instance_id()
	if _roofs.has(key): return _roofs[key]
	var points := PackedVector3Array()
	for part: MeshInstance3D in parts:
		var placement: Transform3D = gun_turret.global_transform.affine_inverse()*part.global_transform
		for point: Vector3 in part.mesh.surface_get_arrays(0)[Mesh.ARRAY_VERTEX]: points.append(placement*point)
	var box := AABB(points[0],Vector3.ZERO)
	for point in points: box = box.expand(point)
	var heights := []
	for point in points:
		if absf(point.x) < box.size.x*0.4 and absf(point.z-box.get_center().z) < box.size.z*0.3: heights.append(point.y)
	heights.sort()
	_roofs[key] = Vector3(box.size.x*0.2,heights[int(heights.size()*0.9)],box.get_center().z+box.size.z*0.12)
	return _roofs[key]

# `shot` is this vehicle's newest drone-defense shot event ({} when none); `target` its world aim point or null.
func update(shot: Dictionary, target: Variant, delta: float) -> void:
	if not shot.is_empty() and not is_same(shot,last_shot): flash = FLASH_SECONDS
	last_shot = shot
	if target is Vector3 and is_inside_tree():
		var local: Vector3 = yaw_node.get_parent().to_local(target)-yaw_node.position
		yaw_node.rotation.y = rotate_toward(yaw_node.rotation.y,atan2(local.x,local.z),SLEW*delta)
		var elevation := clampf(atan2(local.y,Vector2(local.x,local.z).length()),-0.1,1.3)
		pitch_node.rotation.x = rotate_toward(pitch_node.rotation.x,-elevation,SLEW*delta)
	flash = maxf(0.0,flash-delta)
	muzzle.visible = flash > 0.0

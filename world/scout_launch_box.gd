extends Node3D

# Bradley/Abrams Scout Drone launch box (planning/tech-tree-art.md #21). Render only: an armoured box on the gun
# turret's roof whose lid swings open while the vehicle's small ISR drone is airborne. Primitives; no asset file.
const AmmoCacheCrates = preload("res://world/ammo_cache_crates.gd")
const SIZE := Vector3(0.55,0.24,0.75) # Width, height, length (along the turret).
const OPEN_ANGLE := 1.9 # Radians the lid lifts about its rear hinge.
const LID_SPEED := 3.0 # Radians per second.

var lid: Node3D
var stowed: MeshInstance3D # The quadcopter, hidden while it is airborne.
var open := false

func _init() -> void:
	name = "ScoutLaunchBox"
	var body := StandardMaterial3D.new()
	body.albedo_color = Color(0.30,0.32,0.22)
	body.roughness = 0.8
	var dark := StandardMaterial3D.new()
	dark.albedo_color = Color(0.05,0.05,0.045)
	_box(self,Vector3(SIZE.x,SIZE.y-0.04,SIZE.z),Vector3(0,(SIZE.y-0.04)*0.5,0),body)
	_box(self,Vector3(SIZE.x-0.08,0.02,SIZE.z-0.08),Vector3(0,SIZE.y-0.045,0),dark) # Dark well, seen when open.
	stowed = _box(self,Vector3(0.22,0.015,0.22),Vector3(0,SIZE.y-0.03,0),body)
	lid = Node3D.new()
	lid.name = "Lid"
	lid.position = Vector3(0,SIZE.y-0.04,SIZE.z*0.5) # Hinge on the rear edge (+Z).
	add_child(lid)
	_box(lid,Vector3(SIZE.x+0.02,0.04,SIZE.z+0.02),Vector3(0,0.02,-SIZE.z*0.5),body)
	_box(lid,Vector3(SIZE.x*0.6,0.02,0.05),Vector3(0,0.05,-SIZE.z+0.08),dark) # Handle at the front edge.

func _box(parent: Node3D, size: Vector3, at: Vector3, material: Material) -> MeshInstance3D:
	var mesh := MeshInstance3D.new()
	mesh.mesh = BoxMesh.new()
	mesh.mesh.size = size
	mesh.material_override = material
	mesh.position = at
	parent.add_child(mesh)
	return mesh

# Rear-left of the gun turret's roof (the drone-defense turret takes the right), traversing with the turret.
# `front_minus_z`: the turret frame faces -Z. `barrel` is left out of the roof measurement.
static func mount(gun_turret: Node3D, front_minus_z: bool, barrel: Node3D = null) -> Node3D:
	var box := new()
	var parts := gun_turret.find_children("*","MeshInstance3D",true,false).filter(func(m): return barrel == null or not barrel.is_ancestor_of(m))
	var bounds := AABB()
	for i in parts.size():
		var part: AABB = gun_turret.global_transform.affine_inverse()*parts[i].global_transform*parts[i].get_aabb()
		bounds = part if i == 0 else bounds.merge(part)
	var rear := 1.0 if front_minus_z else -1.0
	var at := Vector3(bounds.get_center().x-bounds.size.x*0.22,bounds.end.y,bounds.get_center().z+rear*bounds.size.z*0.15)
	at.y = AmmoCacheCrates.deck_y(gun_turret,at,barrel)
	box.position = at
	box.rotation.y = 0.0 if front_minus_z else PI # Hinge toward the turret's rear.
	gun_turret.add_child(box)
	return box

func update(drone_up: bool, delta: float) -> void:
	open = drone_up
	stowed.visible = not open
	lid.rotation.x = move_toward(lid.rotation.x,OPEN_ANGLE if open else 0.0,LID_SPEED*delta)

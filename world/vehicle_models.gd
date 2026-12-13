extends RefCounted

# Vehicle models, each a VehicleVisual so world.gd can animate it:
# front on -z, resting on y = 0, about the real size. Used for variants that shared the technical
# pickup model, the enemy armored raider and the artillery.
const B = preload("res://world/building_details.gd")
const Visual = preload("res://world/vehicle_visual.gd")
const STEEL := Color("#3d403c")

const VARIANTS := ["bulldozer","breacher","miner","cargo_truck","bmp2","apc","bradley","abrams","ew_vehicle","s300","mobile_radar"]
const SCENES := {
	"bulldozer":preload("res://assets/models/vehicles/bulldozer.glb"),
	"breacher":preload("res://assets/models/vehicles/breacher.glb"),
	"miner":preload("res://assets/models/vehicles/miner.glb"),
	"cargo_truck":preload("res://assets/models/vehicles/cargo_truck.glb"),
	"bmp2":preload("res://assets/models/vehicles/bmp2.glb"),
	"apc":preload("res://assets/models/vehicles/apc.glb"),
	"bradley":preload("res://assets/models/vehicles/bradley.glb"),
	"abrams":preload("res://assets/models/vehicles/abrams.glb"),
	"ew_vehicle":preload("res://assets/models/vehicles/ew_vehicle.glb"),
	"s300":preload("res://assets/models/vehicles/s300.glb"),
	"mobile_radar":preload("res://assets/models/vehicles/mobile_radar.glb"),
	"howitzer":preload("res://assets/models/vehicles/howitzer.glb"),
	"heavy_howitzer":preload("res://assets/models/vehicles/heavy_howitzer.glb"),
}
const PREFIXES := {"bulldozer":"BD","breacher":"BV","miner":"MN","cargo_truck":"CT","bmp2":"BM","apc":"AP","bradley":"BR","abrams":"AB","ew_vehicle":"EW","s300":"S3","mobile_radar":"MR","howitzer":"HW","heavy_howitzer":"HH"}
static var team_paints := {}

# `variant` is a product id, or "howitzer" / "heavy_howitzer" for the artillery guns.
static func build(variant: String, hostile := false) -> Node3D:
	var key := variant if SCENES.has(variant) else "bmp2" # Enemy armored raider fallback.
	var prefix: String = PREFIXES[key]
	var v: Visual = Visual.new()
	var body: Node3D = SCENES[key].instantiate()
	body.name = "VehicleBody"
	_face_forward(body)
	v.add_child(body)
	v.hull = body.find_child(prefix+"_Hull",true,false)
	if key in ["abrams","bmp2","bradley","apc"]:
		v.turret = body.find_child(prefix+"_Turret",true,false)
		v.traverse_speed = {"abrams":1.6,"bmp2":2.6,"bradley":2.6,"apc":3.0}[key]
	if key == "mobile_radar":
		v.turret = body.find_child("MR_Turret",true,false)
		v.spin_speed = 1.6 # Radar head turns continuously (about one revolution per 4 s).
	# S-300's named Turret is an erector hinge, not a yawing gun turret.
	var barrel: Node3D = body.find_child(prefix+"_Barrel",true,false)
	if barrel != null:
		v.add_slide(barrel)
		v.recoil_distance = {"abrams":0.6,"bmp2":0.3,"bradley":0.3,"apc":0.15,"howitzer":0.5,"heavy_howitzer":0.7}[key]
		var tip: Node3D = body.find_child(prefix+"_Muzzle",true,false)
		v.make_muzzle(tip,Vector3.ZERO,{"abrams":0.352,"bmp2":0.198,"bradley":0.198,"apc":0.11,"howitzer":0.33,"heavy_howitzer":0.44}[key])
	if key == "miner" or key == "cargo_truck":
		for side: String in ["L","R"]:
			for i in 3:
				var wheel: Node3D = body.find_child(prefix+"_Wheel"+side+str(i),true,false)
				if wheel != null: v.wheels.append(wheel)
		v.wheel_radius = 0.7 if key == "miner" else 0.55
	if key == "cargo_truck":
		v.cargo_node = body.find_child("CT_Cargo",true,false)
		if v.cargo_node != null:
			v.cargo_node.visible = false
	if key in ["howitzer","heavy_howitzer"]:
		v.gun_elevation = body.find_child(prefix+"_Elevation",true,false)
		v.gun_elevation_rest = v.gun_elevation.rotation.x
		for side in [-1.0,1.0]:
			var suffix := "L" if side < 0.0 else "R"
			var pivot := Node3D.new()
			pivot.name = "DeploymentBrace"+suffix
			pivot.position = Vector3(side*0.8,0.6,1.1)
			v.hull.add_child(pivot)
			# Imported trails share a single hull mesh; add articulated ground braces.
			B._box(pivot,Vector3(0.2,0.2,2.8),Vector3(0,0,1.4),Color("#555d46"))
			B._box(pivot,Vector3(0.65,0.18,0.6),Vector3(0,0,2.7),STEEL)
			v.gun_trails.append(pivot)
	_team_mark(v,key,hostile)
	# Artillery keeps its articulated deployment braces and elevation at every distance.
	if key in VARIANTS:
		v.batch_variant = key
		Visual.Batches.prepare(v,false)
		if v.cargo_node != null: Visual.Batches.prepare(v,true)
	return v

# Change the coordinate frame of pivots, preserving hierarchy and shared mesh/atlas resources.
# Mesh vertices remain in export coordinates, so meshes take the turn without its inverse.
# The result faces -Z with neutral hull/turret rest rotations and +Z barrel recoil, just like primitives.
static func _face_forward(node: Node3D) -> void:
	var turn := Transform3D(Basis(Vector3.UP,PI),Vector3.ZERO)
	node.transform = turn*node.transform if node is MeshInstance3D else turn*node.transform*turn.affine_inverse()
	for child in node.get_children():
		if child is Node3D: _face_forward(child)

static func _team_mark(v: Visual, key: String, hostile: bool) -> void:
	if not team_paints.has(hostile):
		var paint := StandardMaterial3D.new()
		paint.albedo_color = Color("#f07869") if hostile else Color("#76d6db")
		paint.roughness = 0.9
		team_paints[hostile] = paint
	var mark := MeshInstance3D.new()
	mark.name = "TeamMarking"
	var box := BoxMesh.new()
	box.size = Vector3(0.4,0.035,0.8)
	mark.mesh = box
	mark.material_override = team_paints[hostile]
	mark.position = {"bulldozer":Vector3(0,2.28,0.4),"breacher":Vector3(0.0,2.10,0.25),"miner":Vector3(0,3.18,-2.6),"cargo_truck":Vector3(0,2.85,-2.0),"bmp2":Vector3(0,1.81,2.0),"apc":Vector3(0,1.98,-0.35),"bradley":Vector3(0,2.10,2.0),"abrams":Vector3(0,1.48,2.9),"ew_vehicle":Vector3(0,2.48,-2.1),"s300":Vector3(0.8,2.98,-2.7),"mobile_radar":Vector3(0,2.93,-0.25),"howitzer":Vector3(0,1.18,1.0),"heavy_howitzer":Vector3(0,1.18,1.0)}[key]
	v.hull.add_child(mark)

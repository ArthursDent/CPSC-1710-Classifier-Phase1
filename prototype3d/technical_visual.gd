extends Node3D
const MuzzleFlash = preload("res://prototype3d/muzzle_flash.gd")
const Batches = preload("res://world/vehicle_batches.gd")

# Render-only adapter for the Technical pickup family: armed variants traverse their
# authored gun and flash from <P>_Muzzle; UAS control pickups are weaponless and roll only.
const SCENES := {
	"technical":preload("res://assets/models/vehicles/technical.glb"),
	"anti_armor":preload("res://assets/models/vehicles/anti_armor.glb"),
	"engineer_technical":preload("res://assets/models/vehicles/engineer_technical.glb"),
	"uas_team_medium":preload("res://assets/models/vehicles/uas_team_medium.glb"),
	"uas_team_large":preload("res://assets/models/vehicles/uas_team_large.glb"),
	"delivery_truck":preload("res://assets/models/vehicles/delivery_truck.glb"),
	"mortar_technical":preload("res://assets/models/vehicles/mortar_technical.glb"),
}
const PREFIXES := {
	"technical":"TP",
	"anti_armor":"AT",
	"engineer_technical":"ET",
	"uas_team_medium":"MU",
	"uas_team_large":"LU",
	"delivery_truck":"DT",
	"mortar_technical":"MT",
}
const WHEEL_RADII := {
	"delivery_truck":0.6,
}
static var team_paints := {}

var variant := "technical"
var hostile := false
var batch_variant := ""
var batched := false
var body: Node3D
var hull: Node3D
var gun: Node3D
var turret: Node3D
var cargo_node: Node3D
var player: AnimationPlayer
var muzzle: MeshInstance3D
var gun_rest := Vector3.ZERO
var previous_position: Variant = null
var last_shot_count := 0
var fire_remaining := 0.0
var travelled := 0.0
var source_bounds := AABB()

func _init(product := "technical", enemy := false) -> void:
	variant = product if SCENES.has(product) else "technical"
	hostile = enemy

func _ready() -> void:
	name = "TechnicalVisual"
	body = SCENES[variant].instantiate()
	body.name = "VehicleBody"
	body.rotation.y = PI # Source +Z front (Blender -Y) -> formation -Z front.
	add_child(body)
	var first_mesh := true
	for mesh: MeshInstance3D in body.find_children("*","MeshInstance3D",true,false):
		var local := body.global_transform.affine_inverse()*mesh.global_transform
		var bounds: AABB = local*mesh.get_aabb()
		source_bounds = bounds if first_mesh else source_bounds.merge(bounds)
		first_mesh = false
	var prefix: String = PREFIXES[variant]
	hull = body.find_child(prefix+"_Hull",true,false)
	_team_mark()
	player = body.find_child("AnimationPlayer",true,false)
	if player != null:
		player.callback_mode_process = AnimationMixer.ANIMATION_CALLBACK_MODE_PROCESS_MANUAL
		if player.has_animation("wheel-roll"):
			player.get_animation("wheel-roll").loop_mode = Animation.LOOP_LINEAR
	gun = body.find_child("gun",true,false)
	turret = gun
	if gun != null:
		gun_rest = gun.position
		muzzle = MuzzleFlash.create(0.18)
		var tip: Node3D = body.find_child(prefix+"_Muzzle",true,false)
		if tip != null:
			muzzle.position = Vector3.ZERO
			tip.add_child(muzzle)
		else:
			muzzle.position = Vector3(0,0.9,1.43)
			gun.add_child(muzzle)
	batch_variant = variant
	Batches.prepare(self,false)
	call_deferred("_register_batch")

func _register_batch() -> void:
	add_to_group("rigid_vehicles")
	if not get_tree().root.has_node("VehicleBatches"):
		get_tree().root.add_child(Batches.new())

func _team_mark() -> void:
	if hull == null or (variant == "delivery_truck" and not hostile):
		return
	if not team_paints.has(hostile):
		var paint := StandardMaterial3D.new()
		paint.albedo_color = Color("#f07869") if hostile else Color("#76d6db")
		paint.roughness = 0.9
		team_paints[hostile] = paint
	var mark := MeshInstance3D.new()
	mark.name = "TeamMarking"
	var box := BoxMesh.new()
	box.size = Vector3(0.66,0.03,0.67)
	mark.mesh = box
	mark.material_override = team_paints[hostile]
	# Authored roof ID panel sits at Blender (0, -0.02, 2.12) -> glTF (0, 2.12, 0.02); truck cab roof is at (0, 2.84, 2.42).
	mark.position = Vector3(0,2.85,2.42) if variant == "delivery_truck" else Vector3(0,2.13,0.02)
	hull.add_child(mark)

func update_motion(at: Vector2, alive: bool, shot_count: int, aim_world: Variant, delta: float) -> void:
	var distance := 0.0
	if previous_position != null:
		distance = at.distance_to(previous_position)
	previous_position = at
	if alive and distance > 0.00001:
		travelled += distance
	if player != null and not batched:
		if alive and distance > 0.00001:
			if not player.is_playing():
				player.play("wheel-roll")
			# One authored wheel-roll clip is one full revolution for this vehicle's wheel radius.
			var radius := float(WHEEL_RADII.get(variant,0.462))
			player.advance(distance/(TAU*radius)*player.get_animation("wheel-roll").length)
		else:
			player.pause()
	if gun == null:
		last_shot_count = shot_count
		fire_remaining = 0.0
		return
	var desired := 0.0
	if aim_world is Vector3:
		var aim: Vector3 = gun.get_parent().to_local(aim_world)-gun_rest
		desired = atan2(aim.x,aim.z)
	var new_shot := alive and shot_count > last_shot_count
	gun.rotation.y = desired if new_shot else rotate_toward(gun.rotation.y,desired,maxf(delta,0)*7.0)
	if batched:
		fire_remaining = 0.0
		last_shot_count = shot_count
		if muzzle != null: muzzle.visible = false
		return
	fire_remaining = maxf(0,fire_remaining-maxf(delta,0))
	if new_shot:
		fire_remaining = 0.14
	last_shot_count = shot_count
	if muzzle != null:
		muzzle.visible = alive and not batched and fire_remaining > 0
		if muzzle.visible: MuzzleFlash.fade(muzzle,fire_remaining/0.14) # Hidden flashes were the costliest part of a vehicle update.

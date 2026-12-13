extends Node3D

# Aircraft model (world/aircraft_models.gd). Front on -z, resting on y = 0.
# Imported rotor clips are advanced manually, so authored axes remain correct and landing stops them.
var phase := 0.0
var rotor_animation: AnimationPlayer
var variant_key := ""
var _upgrades := {} # key -> Node3D
var hostile := false
var sling: Node3D # Chinook Vehicle Transport sling load (planning/tech-tree-art.md #19); null until first carried.
var sling_variant := ""
var sling_vehicle: Node3D

func set_upgrades(payload: bool, ecm: bool, ew_pod: bool) -> void:
	if variant_key == "f18":
		_toggle_upgrade("f18_payload", payload, Vector3.ZERO)
		_toggle_upgrade("f18_ecm_pod", ecm, Vector3.ZERO)
	elif variant_key in ["apache", "chinook", "little_bird"]:
		var models = load("res://world/aircraft_models.gd")
		_toggle_upgrade("heli_ew_pod", ew_pod, models.ew_mount(variant_key))

func _toggle_upgrade(key: String, active: bool, offset: Vector3) -> void:
	if not active:
		if _upgrades.has(key):
			(_upgrades[key] as Node3D).visible = false
		return
	if not _upgrades.has(key):
		var airframe := get_node_or_null("Airframe")
		if airframe == null:
			return
		var models = load("res://world/aircraft_models.gd")
		var scene: PackedScene = models.upgrade_scene(key)
		if scene == null:
			return
		var node: Node3D = scene.instantiate()
		node.name = "Upgrade_" + key
		node.position = offset
		airframe.add_child(node)
		_upgrades[key] = node
	(_upgrades[key] as Node3D).visible = true

func set_rotor_animation(player: AnimationPlayer) -> void:
	rotor_animation = player
	if player == null or not player.has_animation("Animation"):
		return
	player.callback_mode_process = AnimationMixer.ANIMATION_CALLBACK_MODE_PROCESS_MANUAL
	player.get_animation("Animation").loop_mode = Animation.LOOP_LINEAR
	player.play("Animation")
	player.advance(0.0)

func animate(delta: float, airborne: bool) -> void:
	if not airborne:
		return
	phase += delta
	if rotor_animation != null:
		rotor_animation.advance(maxf(delta,0.0))

# Chinook sling load: the carried light vehicle hangs on four lines in flight and stands behind the landed
# helicopter until it is unloaded. "" hides it. shortcut: one model stands for the whole formation.
const TechnicalVisual = preload("res://prototype3d/technical_visual.gd")
const AmmoCacheCrates = preload("res://world/ammo_cache_crates.gd") # deck_y: highest triangle under a point.
const SLING_HOOK := Vector3(0,1.0,0) # Cargo hook under the fuselage, airframe frame.
const SLING_DROP := 5.0 # Metres from the hook down to the vehicle's roof.

func set_sling(variant: String, airborne: bool) -> void:
	if variant == "":
		if sling != null: sling.visible = false
		return
	if variant != sling_variant:
		if sling != null: sling.free()
		sling_variant = variant
		sling = Node3D.new()
		sling.name = "SlingLoad"
		sling_vehicle = TechnicalVisual.new(variant,hostile)
		sling.add_child(sling_vehicle)
		for corner: Vector2 in [Vector2(-1,-1),Vector2(1,-1),Vector2(-1,1),Vector2(1,1)]:
			var line := MeshInstance3D.new()
			line.name = "Line"
			line.mesh = CylinderMesh.new()
			line.mesh.top_radius = 0.05
			line.mesh.bottom_radius = 0.05
			line.mesh.height = 1.0
			line.mesh.radial_segments = 4
			line.set_meta("corner",corner)
			line.material_override = _line_paint()
			sling.add_child(line)
		add_child(sling)
	sling.visible = true
	var vehicle := sling_vehicle
	if airborne:
		vehicle.position = Vector3(SLING_HOOK.x,SLING_HOOK.y-SLING_DROP-vehicle.source_bounds.end.y,SLING_HOOK.z)
	else:
		var airframe := AABB()
		var first := true
		for part: MeshInstance3D in get_node("Airframe").find_children("*","MeshInstance3D",true,false):
			var bounds: AABB = global_transform.affine_inverse()*part.global_transform*part.get_aabb()
			airframe = bounds if first else airframe.merge(bounds)
			first = false
		vehicle.position = Vector3(0,0,airframe.end.z+vehicle.source_bounds.size.z*0.5+1.5) # Behind the ramp.
	for line: MeshInstance3D in sling.get_children().filter(func(n): return n.has_meta("corner")):
		line.visible = airborne
		if not airborne: continue
		if not line.has_meta("attach"): # Roof or bed point under the corner; the model is only measurable in the tree.
			var box: AABB = vehicle.source_bounds
			var corner: Vector2 = line.get_meta("corner")
			var top := Vector3(corner.x*box.size.x*0.35,box.end.y,corner.y*box.size.z*0.35)
			top.y = AmmoCacheCrates.deck_y(vehicle,top)
			line.set_meta("attach",top)
		var from: Vector3 = vehicle.position+line.get_meta("attach")
		var span: Vector3 = SLING_HOOK-from
		line.transform = Transform3D(Basis(Quaternion(Vector3.UP,span.normalized()))*Basis.from_scale(Vector3(1,span.length(),1)),from+span*0.5)

static var _line_material: StandardMaterial3D
static func _line_paint() -> StandardMaterial3D:
	if _line_material == null:
		_line_material = StandardMaterial3D.new()
		_line_material.albedo_color = Color(0.06,0.06,0.05)
	return _line_material

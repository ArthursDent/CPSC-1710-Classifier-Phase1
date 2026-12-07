extends Node3D

# Aircraft model (world/aircraft_models.gd). Front on -z, resting on y = 0.
# Imported rotor clips are advanced manually, so authored axes remain correct and landing stops them.
var rotors: Array = [] # [{"node": Node3D, "speed": radians per second}]
var phase := 0.0
var rotor_animation: AnimationPlayer
var variant_key := ""
var _upgrades := {} # key -> Node3D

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

func add_rotor(node: Node3D, speed: float) -> void:
	rotors.append({"node":node,"speed":speed})

func animate(delta: float, airborne: bool) -> void:
	if not airborne:
		return
	phase += delta
	if rotor_animation != null:
		rotor_animation.advance(maxf(delta,0.0))
	for rotor: Dictionary in rotors:
		rotor.node.rotation.y += rotor.speed*delta

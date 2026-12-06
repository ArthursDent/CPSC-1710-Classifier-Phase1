extends Node3D

# Render-only adapter for Toolbench's CC0 rig and hand-socket rifle.
# Animation playback never emits combat commands or damage events.
const FIGURE = preload("res://assets/models/infantry/rifleman.glb")
const RIFLE = preload("res://assets/models/infantry/rifle.glb")
const CONTROLLER = preload("res://assets/models/infantry/drone_controller.glb")
const PARACHUTE = preload("res://assets/models/infantry/paratrooper_parachute.glb")
const LAUNCHERS := {
	"javelin":preload("res://assets/models/infantry/javelin_launcher.glb"),
	"sa7":preload("res://assets/models/infantry/sa7_launcher.glb"),
}
const BACK_PROPS := {
	"engineer":preload("res://assets/models/infantry/engineer_pack.glb"),
	"drone_infantry":preload("res://assets/models/infantry/operator_pack.glb"),
	"commander":preload("res://assets/models/infantry/command_radio.glb"),
}
static var team_materials := {}
var uniform := Color("#596748")
var variant := ""
var launcher := ""
var phase_offset := 0.0
var body: Node3D
var weapon: Node3D
var back_gear: Node3D
var hand_socket: Node3D
var back_socket: Node3D
var player: AnimationPlayer
var skeleton: Skeleton3D
var motion := "idle_rifle"
var fire_remaining := 0.0
var last_shot_count := 0
var operator_role := false
var canopy: Node3D # The parachute while the company is under canopy.
var landing_remaining := 0.0 # Seconds left of the para_land clip after touchdown.
# Animation is stepped by hand. Stepping every member every physics tick dominated the frame in a
# battle (48 companies: ~10 ms of script plus skeleton updates per tick), so a member advances its
# clip at a lower rate and catches up by the time that passed. State changes and shots step at once.
const IDLE_STEP := 0.2 # Seconds between updates of a standing member (a slow breathing loop).
const MOVE_STEP := 1.0/24.0
const FIRE_STEP := 1.0/30.0
var pending := 0.0
# World sets this from the camera height: a distant member is a few pixels, so its clip updates less often.
static var lod_scale := 1.0
static var frozen := false # Set by the world when the camera is too high for a clip to be seen: clips only change on a new state or shot.

func _ready() -> void:
	name = "RifleVisual"
	body = FIGURE.instantiate()
	# The source faces +Z; our formation presentation uses -Z forward.
	body.rotation.y = PI
	add_child(body)
	player = body.find_child("AnimationPlayer",true,false)
	skeleton = body.find_child("Skeleton3D",true,false)
	player.callback_mode_process = AnimationMixer.ANIMATION_CALLBACK_MODE_PROCESS_MANUAL
	for clip: String in ["idle_rifle","walk_rifle","run_rifle","aim_rifle","idle_heavy","run_heavy","aim_heavy","idle","run","para_descent"]:
		if player.has_animation(clip):
			player.get_animation(clip).loop_mode = Animation.LOOP_LINEAR
	var key := uniform.to_html()
	for mesh: MeshInstance3D in body.find_children("*","MeshInstance3D",true,false):
		mesh.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		for surface in mesh.mesh.get_surface_count():
			var original: Material = mesh.get_active_material(surface)
			if original.resource_name == "TeamColour":
				if not team_materials.has(key):
					var tinted: StandardMaterial3D = original.duplicate()
					tinted.albedo_color = uniform
					tinted.roughness = 0.95
					team_materials[key] = tinted
				mesh.set_surface_override_material(surface,team_materials[key])
	back_socket = body.find_child("Socket_Back",true,false)
	if back_socket != null and BACK_PROPS.has(variant):
		back_gear = BACK_PROPS[variant].instantiate()
		back_gear.name = "RoleBackGear"
		for mesh: MeshInstance3D in back_gear.find_children("*","MeshInstance3D",true,false):
			mesh.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		back_socket.add_child(back_gear)
	hand_socket = body.find_child("Socket_Hand_R",true,false)
	_equip_hand()
	motion = _clip_name(false,false)
	player.play(motion)
	player.advance(phase_offset)
	pending = fposmod(phase_offset*7.31,IDLE_STEP) # Stagger members so their updates do not land on one tick.

func _clip_name(moving: bool, firing: bool) -> String:
	if canopy != null: return "para_descent"
	if landing_remaining > 0.0: return "para_land"
	if launcher != "":
		if firing: return "fire_heavy"
		return "run_heavy" if moving else "idle_heavy"
	if operator_role:
		return "run" if moving else "idle"
	if firing:
		return "fire_rifle"
	return "run_rifle" if moving else "idle_rifle"

func _equip_hand() -> void:
	if hand_socket == null:
		return
	if weapon != null:
		hand_socket.remove_child(weapon)
		weapon.queue_free()
		weapon = null
	if launcher != "" and LAUNCHERS.has(launcher):
		weapon = LAUNCHERS[launcher].instantiate()
		weapon.name = "IssuedLauncher"
		hand_socket.add_child(weapon)
	elif operator_role:
		weapon = CONTROLLER.instantiate()
		weapon.name = "DroneController"
		hand_socket.add_child(weapon)
	else:
		weapon = RIFLE.instantiate()
		weapon.name = "IssuedRifle"
		hand_socket.add_child(weapon)
	if weapon != null:
		for mesh: MeshInstance3D in weapon.find_children("*","MeshInstance3D",true,false):
			mesh.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF

func set_launcher(kind: String) -> void:
	var target := kind if LAUNCHERS.has(kind) else ""
	if launcher == target and weapon != null:
		return
	launcher = target
	_equip_hand()
	if player == null:
		return
	var next := _clip_name(false,fire_remaining > 0.0)
	if next != motion:
		motion = next
		player.play(motion,0.08)

# Under canopy: parachute on (authored in the figure's frame), weapon stowed, hanging clip. Off: touchdown roll into idle.
func set_canopy(open: bool) -> void:
	if open == (canopy != null) or player == null:
		return
	if open:
		canopy = PARACHUTE.instantiate()
		canopy.name = "Parachute"
		body.add_child(canopy)
	else:
		canopy.queue_free()
		canopy = null
		landing_remaining = player.get_animation("para_land").length
	if weapon != null: weapon.visible = not open
	motion = _clip_name(false,false)
	player.play(motion,0.15)
	player.advance(0.0)

func update_motion(moving: bool, alive: bool, shot_count: int, delta: float) -> void:
	if not alive:
		player.stop()
		last_shot_count = shot_count
		return
	var new_shot := (launcher != "" or not operator_role) and shot_count > last_shot_count
	last_shot_count = shot_count
	fire_remaining = maxf(0,fire_remaining-maxf(delta,0))
	landing_remaining = maxf(0,landing_remaining-maxf(delta,0))
	if frozen and delta > 0.0:
		return # A rifleman a few pixels tall: keep the pose. State catches up when the camera comes down.
	if new_shot:
		var fire_clip := "fire_heavy" if launcher != "" else "fire_rifle"
		fire_remaining = player.get_animation(fire_clip).length
	var desired := _clip_name(moving,fire_remaining > 0.0)
	var changed := desired != motion or new_shot
	if changed:
		motion = desired
		player.play(motion,0.08)
		if new_shot:
			player.seek(0,true)
		elif moving:
			player.seek(fmod(phase_offset,player.get_animation(motion).length),true)
	pending += maxf(delta,0)
	var step := (FIRE_STEP if fire_remaining > 0 or landing_remaining > 0 else (MOVE_STEP if moving or desired in ["run","run_heavy"] else IDLE_STEP))*lod_scale
	if changed or delta <= 0.0 or pending >= step:
		player.advance(pending)
		pending = 0.0

extends Node3D

# Render-only state of one infantry figure: which loadout it wears and which clip frame it shows.
# world/infantry_crowd.gd draws all of them; this node owns no meshes except the parachute.
# Animation never emits combat commands or damage events.
const Crowd = preload("res://world/infantry_crowd.gd")
const PARACHUTE = preload("res://assets/models/infantry/paratrooper_parachute.glb")
const LAUNCHERS := {"javelin":"javelin_launcher","sa7":"sa7_launcher"}
const BACK_PROPS := {"engineer":"engineer_pack","drone_infantry":"operator_pack","commander":"command_radio"}
var uniform := Color("#8b8262")
var variant := "" # "sf" wears the Special Forces figure and carbine; no unit uses it yet.
var launcher := ""
var phase_offset := 0.0
var motion := "idle_rifle"
var clip_time := 0.0
var fire_remaining := 0.0
var last_shot_count := 0
var operator_role := false
var canopy: Node3D # The parachute while the company is under canopy.
var landing_remaining := 0.0 # Seconds left of the para_land clip after touchdown.

func _ready() -> void:
	name = "RifleVisual"
	Crowd.bake(self)
	add_to_group("rifle_figures")
	motion = _clip_name(false,false)
	clip_time = phase_offset

# [figure, hand item, back item] as GLB names.
func loadout() -> Array:
	var hand := "sf_carbine" if variant == "sf" else "rifle"
	if canopy != null: hand = "" # Weapon stowed.
	elif launcher != "": hand = LAUNCHERS[launcher]
	elif operator_role: hand = "drone_controller"
	return ["sf_operator" if variant == "sf" else "rifleman",hand,BACK_PROPS.get(variant,"")]

# Row of the pose texture to draw.
func row() -> int:
	var clip: Array = Crowd.clips[motion]
	var frame := int(clip_time*Crowd.FPS)
	return clip[0]+(frame%int(clip[1]) if motion in Crowd.LOOPS else mini(frame,clip[1]-1))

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

func _play(clip: String, at := 0.0) -> void:
	motion = clip
	clip_time = at

func set_launcher(kind: String) -> void:
	var target := kind if LAUNCHERS.has(kind) else ""
	if launcher == target:
		return
	launcher = target
	var next := _clip_name(false,fire_remaining > 0.0)
	if next != motion: _play(next)

# Under canopy: parachute on (authored in the figure's frame), hanging clip. Off: touchdown roll into idle.
func set_canopy(open: bool) -> void:
	if open == (canopy != null) or not is_inside_tree():
		return
	if open:
		canopy = PARACHUTE.instantiate()
		canopy.name = "Parachute"
		canopy.rotation.y = PI
		add_child(canopy)
	else:
		canopy.queue_free()
		canopy = null
		landing_remaining = Crowd.clips["para_land"][2]
	_play(_clip_name(false,false))

func update_motion(moving: bool, alive: bool, shot_count: int, delta: float) -> void:
	if not alive:
		last_shot_count = shot_count
		return
	var new_shot := (launcher != "" or not operator_role) and shot_count > last_shot_count
	last_shot_count = shot_count
	delta = maxf(delta,0)
	fire_remaining = maxf(0,fire_remaining-delta)
	landing_remaining = maxf(0,landing_remaining-delta)
	if new_shot:
		fire_remaining = Crowd.clips["fire_heavy" if launcher != "" else "fire_rifle"][2]
	var desired := _clip_name(moving,fire_remaining > 0.0)
	if desired != motion or new_shot:
		_play(desired,fmod(phase_offset,Crowd.clips[desired][2]) if moving and not new_shot else 0.0)
	else:
		clip_time += delta

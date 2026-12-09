extends Node3D

# Render-only state of one infantry figure: which loadout it wears and which clip frame it shows.
# world/infantry_crowd.gd draws all of them; this node owns no meshes except the parachute.
# Animation never emits combat commands or damage events.
const Crowd = preload("res://world/infantry_crowd.gd")
const PARACHUTE = preload("res://assets/models/infantry/paratrooper_parachute.glb")
const LAUNCHERS := {"javelin":"javelin_launcher","sa7":"sa7_launcher","stinger":"stinger_launcher"}
const WEAPONS := {"machine_gun":"machine_gun","sniper":"sniper_rifle","spotter":"spotting_scope"}
const FADE := 0.15 # Seconds of cross-fade after a clip change.
const SNIPER_TEAM := ["sniper","spotter","guard"] # Ghillie suits; the guard keeps a rifle.
const STOWED := {"javelin_launcher":"javelin_stowed","stinger_launcher":"stinger_stowed","machine_gun":"machine_gun_stowed","sniper_rifle":"sniper_rifle_stowed"}
const BACK_PROPS := {"engineer":"engineer_pack","drone_infantry":"operator_pack","commander":"command_radio"}
var uniform := Color("#8b8262")
var variant := "" # "sf" wears the Special Forces figure and carbine; no unit uses it yet.
var launcher := ""
var role := "" # A key of LAUNCHERS or WEAPONS, "guard", or "" for a rifleman.
var armour := false
var pouches := false
var roping := false
var prone := false
var deploy_seconds := 1.0
var deploy_remaining := 0.0
var rise_remaining := 0.0
var throw_remaining := 0.0
var phase_offset := 0.0
var cadence := 1.0 # This soldier's own step rate, so a squad does not march in lockstep.
var pace := 1.0 # Ground speed over the speed the run clip was authored for.
var kneeling := false # Standing still in cover.
var motion := "idle_rifle"
var clip_time := 0.0
var fade_row := 0 # The pose left behind by the last clip change.
var fade_remaining := 0.0
var fire_remaining := 0.0
var last_shot_count := 0
var operator_role := false
var controlling := false # An operator with a drone up: walks head-down over the controller.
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
	if launcher != "": hand = LAUNCHERS[launcher]
	elif WEAPONS.has(role): hand = WEAPONS[role]
	elif operator_role: hand = "drone_controller"
	var back: String = "grenade_pouches" if pouches else BACK_PROPS.get(variant,"")
	if canopy != null or roping: # Weapon stowed.
		back = STOWED.get(hand,back)
		hand = ""
	elif hand in ["machine_gun","sniper_rifle"] and not prone: hand += "|folded" # Bipod up while carried.
	var figure := "rifleman_armour" if armour else "rifleman"
	if role in SNIPER_TEAM: figure = "ghillie_sniper"
	if variant == "sf": figure = "sf_operator"
	return [figure,hand,back]

# Row of the pose texture to draw.
func row() -> int:
	var clip: Array = Crowd.clips[motion]
	var frame := int(clip_time*Crowd.FPS)
	return clip[0]+(frame%int(clip[1]) if motion in Crowd.LOOPS else mini(frame,clip[1]-1))

# (from row, to row, weight) for the crowd shader: toward the next 24 fps frame, or out of the pose a clip change left.
# The crowd steps the fade each drawn frame, so it stays smooth while a settled company is only visited at 10 Hz.
func pose(delta: float) -> Vector3:
	fade_remaining = maxf(0.0,fade_remaining-delta)
	var now := row()
	if fade_remaining > 0.0: return Vector3(fade_row,now,1.0-fade_remaining/FADE)
	var clip: Array = Crowd.clips[motion]
	var next: int = now+1
	if next >= clip[0]+clip[1]: next = clip[0] if motion in Crowd.LOOPS else now
	return Vector3(now,next,fmod(clip_time*Crowd.FPS,1.0))

func _clip_name(moving: bool, firing: bool) -> String:
	if canopy != null: return "para_descent"
	if roping: return "rope_slide"
	if landing_remaining > 0.0: return "para_land"
	if prone:
		if deploy_remaining > 0.0: return "prone_deploy"
		return "prone_fire" if firing and role != "spotter" else "prone_aim"
	if rise_remaining > 0.0: return "prone_up"
	if throw_remaining > 0.0: return "throw_rifle"
	if launcher != "":
		if firing: return "fire_heavy"
		return "run_heavy" if moving else "idle_heavy"
	if operator_role:
		return ("walk_control" if controlling else "run") if moving else "idle"
	if kneeling and not moving: return "crouch_rifle" # There is no crouched firing clip.
	if firing:
		return "fire_rifle"
	return "run_rifle" if moving else "idle_rifle"

func _play(clip: String, at := 0.0) -> void:
	if clip != motion and is_inside_tree(): # A repeat shot restarts its clip without a fade.
		if fade_remaining < FADE*0.5: fade_row = row()
		fade_remaining = FADE
	motion = clip
	clip_time = at

func set_gear(kind: String, armoured: bool, grenades: bool) -> void:
	armour = armoured
	pouches = grenades
	if role == kind:
		return
	role = kind
	launcher = kind if LAUNCHERS.has(kind) else ""
	var next := _clip_name(false,fire_remaining > 0.0)
	if next != motion: _play(next)

# The machine gunner and sniper team lie down while their squad is stationary.
func set_prone(down: bool, seconds := 1.0) -> void:
	if down == prone:
		return
	prone = down
	deploy_seconds = maxf(seconds,0.1)
	deploy_remaining = deploy_seconds if down else 0.0
	rise_remaining = 0.0 if down else Crowd.clips["prone_up"][2]

func set_roping(on: bool) -> void:
	if on == roping:
		return
	roping = on
	if not on: landing_remaining = Crowd.clips["para_land"][2]
	_play(_clip_name(false,false))

func throw_grenade() -> void:
	throw_remaining = Crowd.clips["throw_rifle"][2]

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
	deploy_remaining = maxf(0,deploy_remaining-delta)
	rise_remaining = maxf(0,rise_remaining-delta)
	throw_remaining = maxf(0,throw_remaining-delta)
	if new_shot:
		fire_remaining = Crowd.clips["fire_heavy" if launcher != "" else ("prone_fire" if prone else "fire_rifle")][2]
	var desired := _clip_name(moving,fire_remaining > 0.0)
	if desired != motion or (new_shot and desired != "crouch_rifle"):
		_play(desired,fmod(phase_offset,Crowd.clips[desired][2]) if moving and not new_shot else 0.0)
	else: # The 1 s deploy clip stretches to the squad's deploy time.
		var rate := 1.0
		if motion == "prone_deploy": rate = Crowd.clips["prone_deploy"][2]/deploy_seconds
		elif motion.begins_with("run") or motion.begins_with("walk"): rate = pace*cadence
		clip_time += delta*rate

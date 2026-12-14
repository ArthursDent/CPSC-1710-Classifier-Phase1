extends SceneTree

# Visual projectiles in the world: Kenney sprites driven only by simulation shot
# events. Damage, reloads and volley counts must match a run with effects off.
const STONE := Vector2(588,195)
const SMOKE_DRAIN := 2.0
const COMBAT_SECONDS := 24.0 # Accepted doubled HP and reduced ground damage extend the duel.
const World = preload("res://shared/world.gd")
var failures := 0

func check(ok: bool, message: String) -> void:
	if not ok:
		failures += 1
		printerr(message)

func _initialize() -> void:
	call_deferred("_run")

func _open(show: bool) -> Node:
	var game = load(ProjectSettings.get_setting("application/run/main_scene")).instantiate()
	game.show_projectiles = show
	root.add_child(game)
	current_scene = game
	game.set_physics_process(false)
	await process_frame
	game.altitude = 100.0 # Close view: every round of a volley gets its tracer (the world thins them out with height).
	game.focus = World.to_metres(STONE) # Volleys outside the view are not drawn.
	game._update_camera()
	game.forces.add_product("infantry",STONE+Vector2(-20,0))
	return game

var ticks := 0
var fired := {} # id -> most volleys seen (destroyed units drop out of the rosters)

func advance(game, seconds: float) -> void:
	for tick in roundi(seconds*60):
		game._physics_process(1.0/60)
		ticks += 1
		for roster: Dictionary in [game.forces._units,game.forces._enemies]:
			for unit: Dictionary in roster.values():
				fired[unit.id] = maxi(int(fired.get(unit.id,0)),int(unit.get("volleys",0)))

func volleys(_game) -> int:
	var total := 0
	for id: String in fired:
		total += fired[id]
	return total

func outcome(game) -> Dictionary:
	var hp := {}
	for roster: Dictionary in [game.forces._units,game.forces._enemies]:
		for id: String in roster:
			hp[id] = roster[id].hp
	return {"hp":hp,"volleys":volleys(game)}

func _run() -> void:
	# Reference: identical world and clock with the effects switched off.
	var reference = await _open(false)
	advance(reference,COMBAT_SECONDS)
	var expected := outcome(reference)
	check(reference.projectiles.effects.is_empty(),"Disabled effects spawn nothing")
	reference.free()
	fired.clear()
	ticks = 0

	var game = await _open(true)
	var fx = game.projectiles
	check(game._shot_on_screen({"from":STONE,"to":STONE+Vector2(30,0)}),"A volley in view is drawn")
	fx.reset()
	fx.update([{"from":STONE,"to":STONE+Vector2(30,0),"side":"blue","shell":"HE","flight":3.0}],func(_s): return true,func(at: Vector2, lift: float): return Vector3(at.x,lift,at.y),null,0.0)
	var round_fx: Array = fx.effects.filter(func(e): return e.kind == "shell_round")
	check(round_fx.size() == 1 and is_equal_approx(round_fx[0].life,3.0) and fx.count("trail") == 8,"An HE shell event draws one lobbed round for its whole flight, with a smoke track")
	fx.reset()
	fx.update([{"from":STONE,"to":STONE+Vector2(30,0),"side":"blue","airborne":true}],
		func(_s): return true,func(at: Vector2, lift: float): return Vector3(at.x,lift,at.y),null,0.0)
	var air_tracers: Array = fx.effects.filter(func(e): return e.kind == "tracer")
	check(air_tracers.size() == 3 and air_tracers.all(func(e): return is_equal_approx(e.from.y,fx.airborne_lift) and e.to.y < 1.0),
		"Air-to-ground tracers start at flight height and end on the ground")
	fx.reset()
	check(not game._shot_on_screen({"from":STONE+Vector2(900,900),"to":STONE+Vector2(930,900)}),"A volley far outside the view spawns no effects")
	check(game._shot_on_screen({"from":STONE+Vector2(900,900),"to":STONE}),"A volley landing in view is drawn")
	for sheet in [fx.FIRE_SHEET,fx.SMOKE_SHEET]:
		check(sheet.resource_path.begins_with("res://assets/third_party/unity_labs_vfx/"),"CC0 flipbook in use: %s" % sheet.resource_path)
	advance(game,1.0/60)
	var opening := volleys(game)
	check(opening == 2,"Opening tick has one volley per side: %d" % opening)
	check(fx.spawned_volleys == opening,"One visual volley per simulation shot event")
	var fired := 0
	for shot: Dictionary in game.forces.shots:
		fired += shot.rounds.size()
	check(fx.count("flash") == opening and fx.count("tracer") == fired and fired > 0,"Each volley shows a muzzle flash and one visual round per projectile: %d of %d" % [fx.count("tracer"),fired])
	check(fx.count("dirt") == 0,"No impact before the tracer arrives")
	var lead: Dictionary = fx.effects.filter(func(e): return e.kind == "tracer")[0]
	advance(game,1.0/60)
	var start: Vector3 = lead.pos
	advance(game,2.0/60)
	check(lead.pos.distance_to(lead.to) < start.distance_to(lead.to),"Tracer flies toward the target")
	check(lead.along.dot((lead.to-lead.from).normalized()) > 0.99,"Tracer streak is aligned with its flight path")
	var batches: Array = fx.get_children().filter(func(n): return n is MultiMeshInstance3D)
	check(batches.size() == 4 and batches[0].multimesh.visible_instance_count > 0,"Streaks, smoke and fire draw in three batches beside the scorch marks")
	check(fx.get_children().all(func(n): return n is MultiMeshInstance3D or n is OmniLight3D),"Effects add no nodes beyond the batches and the light pool")
	var dirt := 0
	var smoke := 0
	for i in 54: # 0.9 s: every opening round lands within its flight time.
		advance(game,1.0/60)
		dirt = maxi(dirt,fx.count("dirt"))
		smoke = maxi(smoke,fx.count("smoke"))
	check(dirt > 0 and smoke > 0,"Arriving tracers raise dirt and smoke (%d, %d)" % [dirt,smoke])
	check(fx.spawned_volleys == volleys(game),"Frame updates never replay a volley")
	if "render" in OS.get_cmdline_user_args():
		game.fog_enabled = false
		game.fog.set_enabled(false)
		game.focus = World.to_metres(STONE+Vector2(-20,0))
		game.altitude = 90.0
		game._update_camera()
		var shown: int = fx.spawned_volleys
		var guard := 0
		while fx.spawned_volleys == shown and guard < 120:
			guard += 1
			advance(game,1.0/60)
		check(fx.spawned_volleys > shown,"Render setup produced a fresh volley")
		advance(game,2.0/60)
		for i in 8:
			await process_frame
		await RenderingServer.frame_post_draw
		check(root.get_texture().get_image().save_png("res://planning/media/projectiles-combat.png") == OK,"Rendered projectile evidence saved")
	# Finish the same combat clock as the reference (render stepping adds time).
	if not "render" in OS.get_cmdline_user_args():
		advance(game,(roundi(COMBAT_SECONDS*60)-ticks)/60.0)
		var actual := outcome(game)
		check(actual == expected,"Effects leave combat unchanged: %s vs %s" % [actual,expected])
		check(not game.forces._units.values().any(func(u): return u.get("variant","") == "infantry" and u.position.distance_to(STONE) < 200.0),"Exchange ends with the squad destroyed")
		check(fx.spawned_volleys >= volleys(game)-1 and fx.spawned_volleys <= volleys(game),"Each observed volley shown exactly once: %d vs %d" % [fx.spawned_volleys,volleys(game)])
	check(fx.effects.size() <= fx.MAX_EFFECTS,"Effect count stays bounded")
	# A hostile volley from an unobserved shooter stays hidden.
	var before: int = fx.spawned_volleys
	game.forces.shots.append({"id":"Unseen shooter","from":Vector2(900,900),"to":Vector2(910,900),"side":"red","remaining":0.16})
	game._sync_units(0.0)
	check(fx.spawned_volleys == before,"Unobserved hostile fire shows no effects")
	game.forces.shots.clear()
	advance(game,SMOKE_DRAIN+1.0)
	check(fx.effects.is_empty(),"All effects expire once firing stops: %d left" % fx.effects.size())
	# Burn marks: one per new HE burst, none for smoke, and reset clears them.
	var marks: int = fx.scorched
	var bursts: Array = [{"type":"he","position":STONE,"radius":3.0,"remaining":1.0},{"type":"smoke","position":STONE,"radius":3.0,"remaining":1.0}]
	game.forces.shell_effects.assign(bursts)
	game._sync_shells()
	game._sync_shells()
	check(fx.scorched == marks+1,"A shell burst scorches the ground once; smoke does not (%d)" % (fx.scorched-marks))
	game.forces.shell_effects.clear()
	fx.reset()
	check(fx.scorched == 0,"Reset clears burn marks")
	game.free()
	current_scene = null
	await process_frame
	if failures == 0:
		print("PASS: flipbook muzzle flash, tracers and impacts from simulation shot events; combat outcome unchanged")
	quit(1 if failures else 0)

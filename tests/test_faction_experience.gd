extends SceneTree

const Forces = preload("res://campaign/forces.gd")
const Combat = preload("res://campaign/combat.gd")
const Save = preload("res://world/world_save.gd")
const BASE := Vector2(300,262)
var failures := 0

func check(ok: bool, label: String) -> void:
	if not ok:
		failures += 1
		printerr("FAIL: "+label)

func _initialize() -> void:
	call_deferred("run")

func recruit(f: Forces, product: String, at: Vector2, red: bool) -> String:
	return f.add_enemy_product(product,at) if red else f.add_product(product,at)

func battle(f: Forces, product: String, red: bool, step: Callable) -> Dictionary:
	var own: Dictionary = f._enemies if red else f._units
	var opposing: Dictionary = f._units if red else f._enemies
	var shooter := recruit(f,product,BASE,red)
	var unit: Dictionary = own[shooter]
	check(unit.get("xp",-1.0) == 0.0 and Combat.profile(unit) == Combat.PROFILES[0],"Either faction recruits at Level 1: %s / %s" % [product,red])
	unit.xp = 90.0
	var artillery := product == "artillery_105"
	var at := BASE+Vector2(150 if artillery else 21,0)
	var victim := recruit(f,"infantry",at,not red)
	opposing[victim].hp = 1.0
	opposing[victim].unarmed = true
	if artillery:
		unit.gun_deployment = 1.0 # XP fixture starts with guns laid.
		unit.artillery["dispersion_m"] = Vector2.ZERO # Isolate kill credit from dispersion/misses.
		recruit(f,"drone_infantry",at-Vector2(25,0),red)
	elif product == "drone_infantry":
		var drone := f.launch_drone(shooter,"fpv")
		check(drone != "","Either faction launches attack UAV")
		if drone != "": own[drone]["target"] = victim
	for i in 600:
		step.call(1.0/60)
		if not opposing.has(victim): break
	check(not opposing.has(victim) and unit.xp == 100.0,"Normal %s kill awards one infantry kill and Level 2: red=%s" % [product,red])
	check(Combat.unit_level(unit) == 2,"Kill unlocks Level 2 combat profile")
	check(f.player_kills == (0 if red else 1),"Global player kills stay blue-only")
	return {"id":shooter,"xp":unit.xp,"profile":Combat.profile(unit),"accuracy":Combat.hit_chance(unit,false,0.0)}

func rules() -> void:
	for product: String in ["infantry","technical","bradley","artillery_105","drone_infantry"]:
		var results := []
		for red: bool in [false,true]:
			var f := Forces.new()
			f.theatre = true
			f.combat_rng.seed = 734
			results.append(battle(f,product,red,f.step))
		check(results[0].xp == results[1].xp and results[0].profile == results[1].profile and results[0].accuracy == results[1].accuracy,"Faction swap preserves earned combat bonuses for "+product)
	for red: bool in [false,true]:
		var intercept := Forces.new()
		intercept.theatre = true
		var shooter := recruit(intercept,"ew_vehicle",BASE,red)
		var pilot := recruit(intercept,"drone_infantry",BASE+Vector2(35,0),not red)
		var drone := intercept.launch_drone(pilot,"isr")
		check(shooter != "" and drone != "","Mirrored EW encounter deploys")
		intercept.step(0.1)
		var own: Dictionary = intercept._enemies if red else intercept._units
		var opposing: Dictionary = intercept._units if red else intercept._enemies
		check(not opposing.has(drone) and own[shooter].xp == 20.0,"Either faction earns interception XP")
		check(intercept.player_kills == (0 if red else 1),"Interception keeps player kill count blue-only")
	var f := Forces.new()
	f.theatre = true
	var red := f.add_enemy_product("infantry",BASE)
	var blue := f.add_product("infantry",BASE+Vector2(35,0))
	f.add_neutral_truck("N",BASE+Vector2(0,35),1.0)
	f._strike_damage(f._neutrals.N,2.0,red)
	check(f._enemies[red].xp == 0.0,"Red gains no XP from neutral losses")
	var friendly := f.add_enemy_product("infantry",BASE+Vector2(0,10))
	f._strike_damage(f._enemies[friendly],999.0,red)
	check(f._enemies[red].xp == 0.0 and f.player_kills == 0,"Red friendly fire grants no XP or player kills")
	var victim: Dictionary = f._units[blue]
	f._strike_damage(victim,999.0,red)
	f._award_kill_xp(victim,red)
	check(f._enemies[red].xp == 10.0,"Repeated kill credit is ignored")
	f.add_garrison("G",BASE+Vector2(0,20),100.0)
	check(not Combat.has_level(f._enemies.G),"Legacy garrisons retain baseline profile")

func world() -> void:
	var game = load(ProjectSettings.get_setting("application/run/main_scene")).instantiate()
	root.add_child(game)
	current_scene = game
	game.set_physics_process(false)
	await process_frame
	game.start_commander_test({"focus":"infantry","name":"rush"},false)
	check(game.forces._enemies.values().any(func(u): return u.has("xp")),"Normal scripted matchup deploys red formations with experience")
	# Isolate the fight while retaining normal world stepping and save/load.
	game.commander.close()
	game.commander = null
	var f: Forces = game.forces
	f._units.clear()
	f._enemies.clear()
	f.set_world_buildings({})
	f.rounds.clear()
	var earned := battle(f,"infantry",true,game._physics_process)
	check(game.hover_text(f._enemies[earned.id]).contains("LVL 2"),"Existing enemy hover exposes earned level")
	var state := Save.snapshot(game)
	f._enemies[earned.id].xp = 0.0
	check(Save.restore(game,state) == "" and f._enemies[earned.id].xp == 100.0,"Red experience survives normal world save/load")
	state.version = 22
	check(Save.restore(game,state) != "","Pre-parity development saves are rejected")
	game.free()
	await process_frame

func run() -> void:
	rules()
	await world()
	if failures == 0: print("PASS: faction experience parity for direct fire, artillery, UAV operators, levels, suppression profiles, player kill isolation and world save/load")
	quit(0 if failures == 0 else 1)

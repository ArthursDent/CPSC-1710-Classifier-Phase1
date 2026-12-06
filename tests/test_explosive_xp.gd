extends SceneTree

const Forces = preload("res://campaign/forces.gd")
const Combat = preload("res://campaign/combat.gd")
const Save = preload("res://world/world_save.gd")
const World = preload("res://shared/world.gd")
var failures := 0
const BASE := Vector2(300,262)
func check(ok: bool, message: String) -> void:
	if not ok:
		failures += 1
		printerr(message)
func _initialize() -> void:
	call_deferred("run")
# Shells fly before landing; arrive every in-flight shell now and resolve it through the normal step.
func land(f) -> void:
	for flying: Dictionary in f.rounds:
		if flying.has("shell"): flying.remaining = 0.0
	f.step(1.0/60)

func fresh() -> Forces:
	var f := Forces.new()
	f.theatre = true
	return f
func target(f: Forces, id: String, at: Vector2, hp := 1.0) -> void:
	f.add_garrison(id,at,hp)
	f._enemies[id].reload = 999.0
func artillery_rules() -> void:
	var f := fresh()
	var gun := f.add_product("artillery_105",BASE)
	var second := f.add_product("artillery_105",BASE+Vector2(0,10))
	f._units[gun].gun_deployment = 1.0
	f._units[second].gun_deployment = 1.0
	f.add_product("drone_infantry",BASE+Vector2(130,0)) # Unarmed spotter outside blast.
	target(f,"G",BASE+Vector2(150,0))
	target(f,"H",BASE+Vector2(152,0))
	f.step(0.1)
	land(f)
	check(f._enemies.is_empty(),"Artillery kills both enemies through normal combat step")
	check(f._units[gun].xp+f._units[second].xp == 20.0,"Overlapping salvos award exactly one infantry kill credit per enemy")
	f.step(8.0)
	check(f._units[gun].xp+f._units[second].xp == 20.0,"Later ticks cannot repeat kill XP")
	f = fresh()
	gun = f.add_product("artillery_105",BASE)
	f._units[gun].gun_deployment = 1.0
	f.add_product("drone_infantry",BASE+Vector2(130,0))
	var armored := f.add_enemy_product("bmp2",BASE+Vector2(150,0))
	f._enemies[armored].hp = 1.0
	f._enemies[armored].reload = 999.0
	f.step(0.1)
	land(f)
	check(not f._enemies.has(armored) and f._units[gun].xp == 30.0,"Artillery uses armored kill XP")
func drone_rules() -> void:
	for variant: String in ["drone_infantry","uas_team_medium","uas_team_large"]:
		var f := fresh()
		var operator := f.add_product(variant,BASE)
		var size: String = f._units[operator].get("drone_size","small")
		target(f,"G",BASE+Vector2(35,0))
		if size == "large": target(f,"H",BASE+Vector2(37,0))
		var drone := f.launch_drone(operator,"fpv",size)
		check(drone != "" and f.submit_attack(drone,"G") == "","Attack UAV order accepted for %s" % variant)
		for i in 600:
			f.step(1.0/60)
			if not f._units.has(drone): break
		check(f._enemies.is_empty() and not f._units.has(drone),"Attack and blast resolve for %s" % variant)
		check(f._units[operator].xp == (20.0 if size == "large" else 10.0),"XP goes to %s operator, including each blast kill" % variant)
	# A hit, neutral loss or absent operator cannot manufacture kill XP.
	var f := fresh()
	var operator := f.add_product("drone_infantry",BASE)
	target(f,"G",BASE+Vector2(35,0),100.0)
	f._strike_damage(f._enemies.G,1.0,operator)
	check(f._units[operator].xp == 0,"Nonlethal damage awards no XP")
	f.add_neutral_truck("N",BASE+Vector2(40,0),1.0)
	f._strike_damage(f._neutrals.N,2.0,operator)
	check(f._units[operator].xp == 0,"Neutral losses award no XP")
	f._units.erase(operator)
	f._strike_damage(f._enemies.G,1000.0,operator)
	check(not f._enemies.has("G"),"Kill resolves safely when the operator is absent")
func world_case(game, variant: String) -> void:
	var f: Forces = game.forces
	f._units.clear()
	f._enemies.clear()
	f._remembered.clear()
	f.rounds.clear()
	var operator := f.add_product(variant,BASE)
	f._units[operator].xp = 90.0
	var is_artillery := variant == "artillery_105"
	var at := BASE+Vector2(150 if is_artillery else 35,0)
	target(f,"G",at)
	if is_artillery:
		f._units[operator].gun_deployment = 1.0
		f.add_product("drone_infantry",at-Vector2(30,0))
	else:
		game.economy.stockpiles.uas_small_attack = 1
		game.select_unit(operator)
		game.production_view.selected = ""
		game.production_view.refresh()
		game.production_view.drone_buttons.fpv_small.pressed.emit()
		var drone: String = f._units[operator].drones.get("fpv","")
		check(drone != "" and f.submit_attack(drone,"G") == "","World launch card and attack order work")
	var checkpoint := Save.snapshot(game)
	for i in 600:
		game._physics_process(1.0/60)
		if not f._enemies.has("G"): break
	check(not f._enemies.has("G") and f._units[operator].xp == 100.0,"World %s kill crosses Level 2 threshold" % variant)
	check(game.hover_text(f._units[operator]).contains("LVL 2"),"Existing hover UI shows explosive-earned level")
	check(Save.restore(game,checkpoint) == "","Pre-impact world checkpoint restores")
	for i in 600:
		game._physics_process(1.0/60)
		if not f._enemies.has("G"): break
	check(f._units[operator].xp == 100.0,"Loaded %s attack awards identical XP exactly once" % variant)
	checkpoint = Save.snapshot(game)
	f._units[operator].xp = 0.0
	check(Save.restore(game,checkpoint) == "" and f._units[operator].xp == 100.0,"Earned XP saves and restores")
func run() -> void:
	artillery_rules()
	drone_rules()
	var game = load(ProjectSettings.get_setting("application/run/main_scene")).instantiate()
	root.add_child(game)
	current_scene = game
	game.set_physics_process(false)
	await process_frame
	game.production_view.production.add_building("uav_factory",Vector2(360,330),true)
	world_case(game,"artillery_105")
	world_case(game,"drone_infantry")
	game.free()
	if failures == 0: print("PASS: artillery and attack-UAV operator kill XP, blast, single credit, levels, world controls and save replay")
	quit(0 if failures == 0 else 1)

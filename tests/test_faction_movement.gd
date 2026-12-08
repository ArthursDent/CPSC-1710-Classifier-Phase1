extends SceneTree

const Forces = preload("res://campaign/forces.gd")
const Orders = preload("res://campaign/commander/orders.gd")
const Save = preload("res://world/world_save.gd")
const World = preload("res://shared/world.gd")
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

func command(f: Forces, id: String, red: bool, type: String, goal: Vector2) -> void:
	var orders := Orders.new()
	orders.faction = "red" if red else "blue"
	var seen := {"own":{"units":[{"id":id,"role":"combat"}]},"home":goal,
		"objectives":[{"id":"enemy_base","position":goal}],"reports":[]}
	var result := orders.execute({"type":type,"units":[id],"target":"home" if type == "withdraw" else "enemy_base"},seen,f,0)
	check(result.status == "accepted","Structured %s accepted for red=%s" % [type,red])

func fight(f: Forces, product: String, red: bool) -> Dictionary:
	var id := recruit(f,product,BASE,red)
	var opponent := recruit(f,"infantry",BASE+Vector2(21,0),not red)
	var own: Dictionary = f._enemies if red else f._units
	var opposing: Dictionary = f._units if red else f._enemies
	opposing[opponent].unarmed = true
	opposing[opponent].hp = 1000000.0
	opposing[opponent].max_hp = 1000000.0
	return {"id":id,"unit":own[id],"opponent":opponent}

func rules() -> void:
	for product: String in ["infantry","technical","bradley"]:
		var results := []
		for red: bool in [false,true]:
			var f := Forces.new()
			f.theatre = true
			var encounter := fight(f,product,red)
			var unit: Dictionary = encounter.unit
			command(f,encounter.id,red,"attack_objective",BASE+Vector2(20,0))
			f.step(0.1)
			check(unit.position.x > BASE.x and unit.get("volleys",0) == 1,"Moving %s attacks in range for red=%s" % [product,red])
			var shot: Dictionary = f.shots.filter(func(s): return s.id == encounter.id)[0]
			check(shot.from.x > BASE.x,"Volley originates after movement on either faction")
			var first: Vector2 = unit.position
			f.step(0.1)
			check(unit.position.is_equal_approx(first) and unit.volleys == 1,"Attacking formation holds through reload")
			results.append({"position":unit.position,"fuel":f.red_vehicle_fuel_seconds if red else f.vehicle_fuel_seconds})
		check(results[0].position.is_equal_approx(results[1].position) and is_equal_approx(results[0].fuel,results[1].fuel),"Faction swap preserves displacement and fuel for "+product)
	for red: bool in [false,true]:
		for type: String in ["scout_area","withdraw"]:
			var f := Forces.new()
			f.theatre = true
			var encounter := fight(f,"infantry",red)
			command(f,encounter.id,red,type,BASE+Vector2(5,0))
			f.step(3.0)
			check(encounter.unit.destination == null and encounter.unit.get("volleys",0) == 0,"Scout/withdraw arrives without firing, including after arrival")
			command(f,encounter.id,red,"hold",BASE)
			f.step(0.1)
			check(encounter.unit.get("volleys",0) == 1,"A replacement hold order resumes fire")
		var f := Forces.new()
		f.theatre = true
		var pilot := recruit(f,"uas_team_medium",BASE,red)
		var drone := f.launch_drone(pilot,"isr","medium")
		var roster: Dictionary = f._enemies if red else f._units
		check(f._assign_route(roster[drone],BASE+Vector2(20,0)),"ISR route accepted")
		f._assign_route(roster[pilot],BASE+Vector2(10,0))
		var reference: Dictionary = roster[drone].duplicate(true)
		f._advance(reference,0.1)
		f.step(0.1)
		check(roster[drone].position.is_equal_approx(reference.position),"Each UAV advances exactly once per step")
		check(roster[pilot].position == BASE,"Airborne UAV locks its operator on either side")
		var locked_fuel: float = f.red_vehicle_fuel_seconds if red else f.vehicle_fuel_seconds
		check(is_equal_approx(locked_fuel,0.1*Forces.Fuel.FUEL_IDLE_PER_MIN),"Locked vehicle operator pays stationary fuel despite pending route")
		# Artillery also holds fire during disengagement after it reaches home.
		f = Forces.new()
		f.theatre = true
		var gun := recruit(f,"artillery_105",BASE,red)
		(f._enemies if red else f._units)[gun].gun_deployment = 1.0 # Laid firing fixture.
		var target := recruit(f,"infantry",BASE+Vector2(150,0),not red)
		var opponents: Dictionary = f._units if red else f._enemies
		opponents[target].unarmed = true
		recruit(f,"drone_infantry",BASE+Vector2(125,0),red)
		command(f,gun,red,"withdraw",BASE)
		f.step(0.1)
		roster = f._enemies if red else f._units
		check(roster[gun].get("volleys",0) == 0,"Disengaged artillery holds fire")
		command(f,gun,red,"hold",BASE)
		f.step(0.1)
		check(roster[gun].get("volleys",0) == 1,"Stationary artillery resumes after hold")

func world() -> void:
	var game = load(ProjectSettings.get_setting("application/run/main_scene")).instantiate()
	root.add_child(game)
	current_scene = game
	game.set_physics_process(false)
	await process_frame
	game.start_commander_test({"focus":"infantry","name":"rush"},false)
	game.commander.close()
	game.commander = null
	var f: Forces = game.forces
	f._units.clear()
	f._enemies.clear()
	f.rounds.clear()
	game.production_view.production.buildings.clear()
	f.set_world_buildings({})
	var encounter := fight(f,"technical",true)
	command(f,encounter.id,true,"attack_objective",BASE+Vector2(20,0))
	game._physics_process(0.1)
	check(encounter.unit.position.x > BASE.x and encounter.unit.get("volleys",0) == 1,"Normal world advances red while it fires")
	if "render" in OS.get_cmdline_user_args():
		game.set_fog(false)
		game.focus = World.to_metres(BASE+Vector2(15,0))
		game.altitude = 500
		game._update_camera()
		game._sync_units(0)
		await process_frame
		await RenderingServer.frame_post_draw
		root.get_texture().get_image().save_png("res://planning/media/world-faction-movement.png")
	command(f,encounter.id,true,"withdraw",BASE)
	var state := Save.snapshot(game)
	game._physics_process(0.1)
	var expected: Vector2 = encounter.unit.position
	check(Save.restore(game,state) == "","Mid-withdrawal save restores")
	game._physics_process(0.1)
	check(f._enemies[encounter.id].position.is_equal_approx(expected) and f._enemies[encounter.id].disengage,"Loaded withdrawal preserves motion and hold-fire state")
	state.version = 23
	check(Save.restore(game,state) != "","Previous development save version is rejected")
	var blue: String = f._units.keys()[0]
	f._units[blue]["disengage"] = true
	check(f.submit_move(blue,BASE+Vector2(30,0)) and not f._units[blue].get("disengage",false),"Human move clears stale commander disengagement")
	f._units[blue]["disengage"] = true
	f._units[blue].unarmed = false
	f._update_observations()
	check(f.submit_attack(blue,encounter.id) == "" and not f._units[blue].get("disengage",false),"Human attack resumes fire")
	game.free()
	await process_frame

func run() -> void:
	rules()
	await world()
	if failures == 0: print("PASS: faction movement/fire parity, attack halts to fight, scout/withdraw hold fire, fuel, UAV stepping, artillery disengagement and world save/load")
	quit(0 if failures == 0 else 1)

extends SceneTree

const World = preload("res://shared/world.gd")
const Save = preload("res://world/world_save.gd")
const BASE := Vector2(300,270)
var game
var failures := 0

func _initialize() -> void:
	call_deferred("run")

func check(ok: bool, label: String) -> void:
	if not ok:
		failures += 1
		printerr("FAIL: "+label)

func snap(label: String) -> void:
	if "render" not in OS.get_cmdline_user_args(): return
	await process_frame
	await RenderingServer.frame_post_draw
	var suffix := "-updated" if "polish" in OS.get_cmdline_user_args() else ""
	check(root.get_texture().get_image().save_png("res://planning/media/world-direct-%s%s.png" % [label,suffix]) == OK,"Rendered "+label)

func step(seconds: float) -> void:
	for i in roundi(seconds*60): game._physics_process(1.0/60)

func run() -> void:
	game = load(ProjectSettings.get_setting("application/run/main_scene")).instantiate()
	root.add_child(game)
	current_scene = game
	game.set_physics_process(false)
	await process_frame
	var f = game.forces
	f._units.clear()
	f._enemies.clear()
	game.production_view.production.buildings.clear()
	f.set_world_buildings({})
	var rifles: String = f.add_product("infantry",BASE)
	var technical: String = f.add_product("technical",BASE+Vector2(0,12))
	var tank: String = f.add_product("abrams",BASE+Vector2(0,24))
	var observer: String = f.add_unit("scout",BASE+Vector2(10,10))
	f._units[observer].sight = 1000.0
	var enemy: String = f.add_enemy_product("infantry",BASE+Vector2(20,12))
	f._enemies[enemy]["unarmed"] = true
	f._enemies[enemy].hp = 100000.0
	f._enemies[enemy].max_hp = 100000.0
	f._update_observations()
	game.set_fog(false)
	game.focus = World.to_metres(BASE+Vector2(20,10))
	game.altitude = 320.0
	game._update_camera()
	game._physics_process(1.0/60)
	var fx = game.projectiles
	check(fx.count("muzzle_smoke") >= 3 and fx.count("tracer") > 0,"Normal rifle, technical and tank fire creates muzzle smoke and flying projectiles")
	check(fx.count("trail") > 0,"Heavy projectiles emit smoke trails")
	check(fx.count("flash_core") > 0,"Fresh gunfire has a short hot muzzle core")
	await snap("muzzle")
	var shown: int = fx.spawned_volleys
	game._sync_units(0.0)
	check(fx.spawned_volleys == shown,"Repeated sync does not duplicate volleys")
	step(0.10)
	await snap("projectiles")
	for id: String in [rifles,technical,tank]: f._units[id]["unarmed"] = true
	var spark_seen := false
	var spark_frame := -1
	for i in 21:
		game._physics_process(1.0/60)
		if not spark_seen and fx.count("impact_spark") > 0:
			spark_seen = true
			spark_frame = i+1
		if i == spark_frame: await snap("heavy-impact")
	check(spark_seen,"Heavy-round arrivals produce brief impact sparks")
	check(fx.count("dirt") > 0 and fx.count("smoke") > 0,"Projectile arrivals raise impact dust and smoke")
	await snap("impacts")
	var operator: String = f.add_product("drone_infantry",BASE+Vector2(25,-12))
	game.economy.add_stock(f.drone_spec("fpv","small").stock,1)
	var drone: String = f.launch_drone(operator,"fpv")
	check(drone != "" and f.submit_attack(drone,enemy) == "","Drone launches and accepts a normal strike order")
	game.select_unit(drone)
	game._sync_units(0)
	check(game.battlefield_feedback.attacks.any(func(a): return a.id == drone and a.target == enemy),"Attack UAV orders receive the red target line")
	game.select_unit(operator)
	game._sync_units(0)
	check(game.battlefield_feedback.attacks.any(func(a): return a.id == operator and a.target == enemy),"The operator also shows its ordered UAV strike target")
	var hp: float = f._enemies[enemy].hp
	var guard := 0
	while f._units.has(drone) and guard < 1200:
		game._physics_process(1.0/60)
		guard += 1
	check(not f._units.has(drone) and f._enemies[enemy].hp < hp,"Drone strike still damages its target and consumes the aircraft")
	check(fx.count("det_flash") == 1 and fx.count("blast_smoke") == 6,"Drone strike produces one detonation flash and lingering smoke")
	check(fx.count("fireball") == 1 and fx.count("blast_dirt") == 1,"Drone strike layers a fireball and ground dust, with no shockwave ring")
	var lamps: Array = fx.get_children().filter(func(n): return n is OmniLight3D)
	check(lamps.size() == fx.LIGHTS and lamps.any(func(n): return n.visible),"Explosion lights one lamp from the fixed pool")
	game.focus = World.to_metres(f._enemies[enemy].position)
	game.altitude = 160.0
	game._update_camera()
	await snap("drone-explosion")
	game._sync_units(0.0)
	check(fx.count("fireball") == 1,"Consumed drone event is not replayed")
	step(0.65)
	check(fx.count("det_flash") == 0 and fx.count("blast_smoke") > 0,"Smoke remains after the hot explosion fades")
	await snap("drone-smoke")
	step(2.0)
	check(fx.effects.is_empty(),"All new effects expire once combat stops")
	check(not fx.get_children().any(func(n): return n is OmniLight3D and n.visible),"Flash lights go out")
	# A hidden hostile impact must stay hidden even though its source was removed.
	f.shots.append({"id":"hidden-drone","from":Vector2(900,900),"to":Vector2(910,900),"side":"red","remaining":0.35,"impact":"drone","observed":false})
	game._sync_units(0.0)
	check(fx.effects.is_empty(),"Unobserved hostile drone explosion is suppressed")
	# A pending move is not walking while the simulation is holding the squad for combat.
	f._enemies.clear()
	var walker: Dictionary = f._units[rifles]
	walker.position = BASE
	walker.reload = 0.0
	walker.erase("aim")
	check(f.submit_move(rifles,BASE+Vector2(15,0)),"Animation fixture accepts a normal move")
	game._sync_units(0)
	game._physics_process(1.0/30.0)
	var figure = game.unit_nodes[rifles].members[0].get_child(0)
	check(figure.motion.begins_with("run"),"Actual squad displacement plays walking animation")
	walker["halt_s"] = 1.0
	var held_at: Vector2 = walker.position
	game._physics_process(1.0/30.0)
	check(walker.destination != null and walker.position == held_at and not figure.motion.begins_with("run"),"Combat halt retains move order and stops running in place: dest=%s at=%s held=%s motion=%s detail=%s" % [walker.destination,walker.position,held_at,figure.motion,game.unit_nodes[rifles].get("detail_dirty",false)])
	# F5/F9 rebuilds figures without replaying saved shots at an absent last-known target.
	f._units.clear()
	f._enemies.clear()
	f.rounds.clear()
	f.shots.clear()
	fx.reset()
	var doomed: String = f.add_product("abrams",BASE)
	var killer: String = f.add_enemy_product("abrams",BASE+Vector2(20,0))
	f._units[doomed].hp = 1.0
	f._units[doomed].unarmed = true
	f._update_observations()
	game.focus = World.to_metres(BASE)
	game.altitude = 180.0
	game._update_camera()
	for i in 300:
		game._physics_process(1.0/60.0)
		if not f._units.has(doomed): break
	check(not f._units.has(doomed) and fx.count("fireball") == 1,"Destroyed vehicle produces an explosion through normal combat")
	check(fx.scorched == 1 and fx.count("blast_smoke") > 6,"Vehicle destruction leaves a scorch and sustained smoke")
	await snap("vehicle-explosion")
	game._sync_units(0.0)
	check(fx.count("fireball") == 1,"Vehicle explosion displays exactly once")
	f._enemies[killer].unarmed = true
	step(2.0)
	check(fx.count("fireball") == 0 and fx.count("blast_smoke") > 0,"Vehicle smoke outlasts the fireball")
	await snap("vehicle-smoke")
	step(6.0)
	check(fx.effects.is_empty(),"Vehicle death effects expire")
	f.shots.append({"id":"hidden-vehicle","from":BASE,"to":BASE,"side":"red","remaining":0.8,"impact":"vehicle_death","observed":false})
	game._sync_units(0.0)
	check(fx.effects.is_empty(),"Hidden vehicle deaths stay hidden")
	f._units.clear()
	f._enemies.clear()
	var ghost: String = f.add_enemy_product("infantry",BASE)
	f._enemies[ghost]["volleys"] = 20
	f._enemies[ghost]["aim"] = BASE+Vector2(20,0)
	f._enemies[ghost]["focus"] = "absent-target"
	f._enemies[ghost].reload = 1.0
	check(game.save_game("user://test_ghost_target.dat") and game.load_game("user://test_ghost_target.dat"),"Ghost-target fixture round-trips through normal save/load")
	f = game.forces
	var restored_figure = game.enemy_nodes[ghost].members[0].get_child(0)
	check(restored_figure.last_shot_count == 20 and restored_figure.fire_remaining == 0.0,"Restored infantry does not replay a historical firing animation")
	step(2.0)
	check(f.shots.is_empty() and game.projectiles.spawned_volleys == 0,"No rounds are fired at an absent saved target")
	DirAccess.remove_absolute(ProjectSettings.globalize_path("user://test_ghost_target.dat"))
	game.free()
	if failures == 0: print("PASS: direct-fire muzzle smoke, flying rounds, heavy trails, drone strike explosion/smoke, visibility, deduplication and expiry")
	quit(1 if failures else 0)

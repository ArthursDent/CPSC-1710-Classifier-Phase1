extends SceneTree

const World = preload("res://shared/world.gd")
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
	var hp: float = f._enemies[enemy].hp
	var guard := 0
	while f._units.has(drone) and guard < 1200:
		game._physics_process(1.0/60)
		guard += 1
	check(not f._units.has(drone) and f._enemies[enemy].hp < hp,"Drone strike still damages its target and consumes the aircraft")
	check(fx.count("explosion") == 1 and fx.count("blast_smoke") == 6,"Drone strike produces one explosion and lingering smoke")
	check(fx.count("blast_core") == 1 and fx.count("fireball") == 1 and fx.count("blast_wave") == 1,"Drone strike layers a hot core, fireball and ground dust wave")
	var lamps: Array = fx.get_children().filter(func(n): return n is OmniLight3D)
	check(lamps.size() == fx.LIGHTS and lamps.any(func(n): return n.visible),"Explosion lights one lamp from the fixed pool")
	if "polish" in OS.get_cmdline_user_args():
		for effect: Dictionary in fx.effects.filter(func(e): return e.kind in ["blast_core","explosion"]):
			print("BLAST_VISUAL ",effect.kind," age=",effect.age," radius=",effect.radius," scale=",effect.node.scale," opacity=",effect.node.get_meta("effect_opacity",1.0))
	game.focus = World.to_metres(f._enemies[enemy].position)
	game.altitude = 160.0
	game._update_camera()
	await snap("drone-explosion")
	game._sync_units(0.0)
	check(fx.count("explosion") == 1,"Consumed drone event is not replayed")
	step(0.65)
	check(fx.count("explosion") == 0 and fx.count("blast_smoke") > 0,"Smoke remains after the hot explosion fades")
	await snap("drone-smoke")
	step(2.0)
	check(fx.effects.is_empty(),"All new effects expire once combat stops")
	check(not fx.get_children().any(func(n): return n is OmniLight3D and n.visible),"Flash lights go out")
	# A hidden hostile impact must stay hidden even though its source was removed.
	f.shots.append({"id":"hidden-drone","from":Vector2(900,900),"to":Vector2(910,900),"side":"red","remaining":0.35,"impact":"drone","observed":false})
	game._sync_units(0.0)
	check(fx.effects.is_empty(),"Unobserved hostile drone explosion is suppressed")
	game.free()
	if failures == 0: print("PASS: direct-fire muzzle smoke, flying rounds, heavy trails, drone strike explosion/smoke, visibility, deduplication and expiry")
	quit(1 if failures else 0)

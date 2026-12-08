extends SceneTree

const Visuals = preload("res://prototype3d/projectile_visuals.gd")
const Save = preload("res://world/world_save.gd")
const World = preload("res://shared/world.gd")
const AT := Vector2(350,60)
const DT := 1.0/120.0
var failures := 0
var game

func check(ok: bool, message: String) -> void:
	if not ok:
		failures += 1
		printerr("FAIL: "+message)

func _initialize() -> void:
	call_deferred("run")

func ground(at: Vector2, lift: float) -> Vector3:
	return Vector3(at.x,lift,at.y)

func effects() -> void:
	var fast := Visuals.new()
	var slow := Visuals.new()
	root.add_child(fast)
	root.add_child(slow)
	fast.flight_speed_scale = 1.0
	check(slow.flight_speed_scale == 0.5,"Half-speed trial is the default")
	var fixtures := [
		{"id":"heavy","from":Vector2.ZERO,"to":Vector2(80,0),"side":"blue","flight":0.4,"weapon":"heavy","rounds":[{"to":Vector2(80,0),"hit":true},{"to":Vector2(81,0),"hit":false}]},
		{"id":"legacy","from":Vector2.ZERO,"to":Vector2(80,0),"side":"red"},
		{"id":"aa","from":Vector2.ZERO,"to":Vector2(80,0),"side":"red","anti_air":true}]
	for shot: Dictionary in fixtures:
		fast.reset()
		slow.reset()
		var input := shot.duplicate(true)
		for fx in [fast,slow]: fx.update([shot],func(_s): return true,ground,null,0.0)
		check(shot == input,"Visual code never changes the event: "+shot.id)
		var quick: Array = fast.effects.filter(func(e): return e.kind in ["tracer","aa_missile"])
		var delayed: Array = slow.effects.filter(func(e): return e.kind in ["tracer","aa_missile"])
		check(not quick.is_empty() and quick.size() == delayed.size(),"Same projectile count: "+shot.id)
		for i in quick.size():
			check(quick[i].from == delayed[i].from and quick[i].to == delayed[i].to,"Same path and scatter: "+shot.id)
			check(is_equal_approx(delayed[i].life,quick[i].life*2.0) and delayed[i].age == quick[i].age,"Double travel duration, same stagger: "+shot.id)
		for fx in [fast,slow]: fx.update([shot],func(_s): return true,ground,null,0.03)
		check(delayed[0].pos.is_equal_approx(delayed[0].from.lerp(delayed[0].to,0.03/delayed[0].life)),"Half-speed position: "+shot.id)
		check(slow.spawned_volleys == 1,"Repeated event does not duplicate: "+shot.id)
		if shot.id in ["heavy","aa"]:
			var trails: Array = slow.effects.filter(func(e): return e.kind == "trail")
			check(trails.all(func(e): return e.age < 0.0),"Trails wait until the slowed round passes: "+shot.id)
		for fx in [fast,slow]: fx.update([],func(_s): return true,ground,null,5.0)
		for fx in [fast,slow]: fx.update([],func(_s): return true,ground,null,2.0)
		check(slow.effects.is_empty() and fast.effects.is_empty(),"Event removal still permits arrival and cleanup: "+shot.id)
	fast.free()
	slow.free()

func clean() -> void:
	var f = game.forces
	f._units.clear()
	f._enemies.clear()
	f._neutrals.clear()
	f.rounds.clear()
	f.shots.clear()
	f.combat_clock = 0.0
	f.combat_rng.seed = 12345
	f._next_number = 100
	game.production_view.production.buildings.clear()
	f.set_world_buildings({})
	game.projectiles.reset()

func capture(label: String) -> void:
	if "render" not in OS.get_cmdline_user_args(): return
	game._sync_units(0.0)
	await process_frame
	await RenderingServer.frame_post_draw
	DirAccess.make_dir_recursive_absolute("res://outputs/projectile-speed")
	check(root.get_texture().get_image().save_png("res://outputs/projectile-speed/"+label+".png") == OK,"Rendered "+label)

func world_case(red: bool, product: String) -> void:
	clean()
	var f = game.forces
	var distance := 20.0 if product == "infantry" else 50.0
	var own: String = f.add_enemy_product(product,AT) if red else f.add_product(product,AT)
	var target: String = f.add_product("infantry",AT+Vector2(distance,0)) if red else f.add_enemy_product("infantry",AT+Vector2(distance,0))
	var shooter: Dictionary = (f._enemies if red else f._units)[own]
	var victim: Dictionary = (f._units if red else f._enemies)[target]
	victim.unarmed = true
	victim.hp = 1.0
	shooter.accuracy = 100.0
	shooter.watch_direction = Vector2.RIGHT
	f._update_observations()
	if red: shooter.focus = target
	else:
		game.select_unit(own)
		check(f.submit_attack(own,target) == "","World attack accepted")
	var initial := Save.snapshot(game)
	var reference := []
	for scale: float in [1.0,0.5,0.0]:
		check(Save.restore(game,initial) == "","Pre-fire save restores")
		game.show_projectiles = scale > 0.0
		game.projectiles.flight_speed_scale = scale if scale > 0.0 else 0.5
		game._physics_process(DT)
		game._sync_units(0.0)
		var shot: Dictionary = f.shots.filter(func(s): return s.id == own)[0]
		var flight := float(shot.flight)
		(f._enemies if red else f._units)[own].unarmed = true
		var frame := Save.snapshot(game)
		var airborne := frame.duplicate(true)
		if scale == 1.0: reference.append(frame)
		else: check(frame == reference[0],"Identical launch, RNG and round data: %s %s" % [product,red])
		var elapsed := 0.0
		while elapsed < flight+DT:
			game._physics_process(DT)
			elapsed += DT
		game._sync_units(0.0)
		check(f.rounds.is_empty() and not (f._units if red else f._enemies).has(target),"Authoritative impact/kill occurs on original clock")
		frame = Save.snapshot(game)
		if scale == 1.0: reference.append(frame)
		else: check(frame == reference[1],"Identical impact tick, HP, casualty and suppression state")
		if scale == 0.5:
			check(game.projectiles.count("tracer") > 0,"Visual rounds survive event expiry and target destruction")
			check(game.projectiles.count("dirt") == 0,"Impact dust waits for visual arrival")
			if not red and product == "abrams": await capture("damage-before-arrival")
			var mid := Save.snapshot(game)
			# Drain presentation with firing stopped. It must never hit the dead target again.
			var arrival_ticks := ceili(flight/DT)
			for i in arrival_ticks: game._physics_process(DT)
			game._sync_units(0.0)
			check(game.projectiles.count("tracer") == 0 and game.projectiles.count("dirt") > 0,"Slower rounds arrive exactly once")
			if not red and product == "abrams": await capture("visual-arrival")
			var expected := Save.snapshot(game)
			check(Save.restore(game,mid) == "","Post-impact save restores")
			check(game.projectiles.effects.is_empty(),"Loading discards cosmetic rounds from the old timeline")
			for i in arrival_ticks: game._physics_process(DT)
			check(Save.snapshot(game) == expected,"Save replay has identical rules despite discarded cosmetics")
			check(Save.restore(game,airborne) == "","Mid-flight save restores authoritative rounds")
			check(game.projectiles.effects.is_empty(),"Mid-flight load does not invent cosmetic events")
			var replay_elapsed := 0.0
			while replay_elapsed < flight+DT:
				game._physics_process(DT)
				replay_elapsed += DT
			check(Save.snapshot(game) == reference[1],"Saved rounds retain original impact timing and damage after load")

func run() -> void:
	effects()
	game = load(ProjectSettings.get_setting("application/run/main_scene")).instantiate()
	root.add_child(game)
	current_scene = game
	game.set_physics_process(false)
	game.set_process(false)
	await process_frame
	game.set_fog(false)
	game.focus = World.to_metres(AT+Vector2(25,0))
	game.altitude = 200.0
	game._update_camera()
	for red: bool in [false,true]:
		for product: String in ["infantry","abrams"]: await world_case(red,product)
	game.start_commander_test({"name":"rush","focus":"infantry"},false)
	check(game.projectiles.effects.is_empty() and game.projectiles.spawned_volleys == 0,"Restart discards cosmetic rounds")
	game.free()
	current_scene = null
	await process_frame
	if failures == 0: print("PASS: half-speed direct/fallback/AA visuals, paths, stagger, trails, expiry, both-faction world combat parity, post-kill arrivals and save/restart cleanup")
	quit(0 if failures == 0 else 1)

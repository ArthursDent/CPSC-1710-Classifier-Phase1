extends SceneTree

const World = preload("res://shared/world.gd")
const BASE := Vector2(300,262)
var failures := 0
var game

func check(ok: bool, label: String) -> void:
	if not ok:
		failures += 1
		printerr("FAIL: "+label)

func _initialize() -> void:
	call_deferred("run")

func snap(label: String) -> void:
	if "render" not in OS.get_cmdline_user_args(): return
	await process_frame
	await RenderingServer.frame_post_draw
	var suffix := "-updated" if "polish" in OS.get_cmdline_user_args() else ""
	check(root.get_texture().get_image().save_png("res://planning/media/world-combat-%s%s.png" % [label,suffix]) == OK,"Rendered "+label)

func run() -> void:
	game = load(ProjectSettings.get_setting("application/run/main_scene")).instantiate()
	root.add_child(game)
	current_scene = game
	game.set_physics_process(false)
	await process_frame
	var f = game.forces
	f._units.clear()
	f._enemies.clear()
	f.rounds.clear()
	game.production_view.production.buildings.clear()
	f.set_world_buildings({})
	var gun: String = f.add_product("artillery_105",BASE)
	f._units[gun].gun_deployment = 1.0 # Visual firing fixture starts laid.
	var observer: String = f.add_unit("scout",BASE)
	f._units[observer].sight = 1000.0
	f._units[observer]["unarmed"] = true
	var target: String = f.add_enemy_product("infantry",BASE+Vector2(90,0))
	f._enemies[target]["unarmed"] = true
	f._enemies[target].hp = 100000.0
	f._enemies[target].max_hp = 100000.0
	f._update_observations()
	game.set_fog(false)
	game.focus = World.to_metres(BASE+Vector2(85,0))
	game.altitude = 150.0
	game._update_camera()
	game._physics_process(0.02)
	for flying: Dictionary in f.rounds: flying.remaining = 0.0 # Land the in-flight shell on the next world tick.
	game._physics_process(0.02)
	check(f.shell_effects.any(func(e): return e.type == "HE"),"World artillery creates its normal HE event")
	check(game.projectiles.count("tracer") == 0 and game.projectiles.count("flash") == 1,"Artillery has a muzzle blast without invented rifle impacts")
	var fx = game.projectiles
	check(fx.count("det_flash") == 1 and fx.count("geyser") == 2 and fx.count("blast_smoke") == 3,"Impact flash, earth geyser and three smoke billows follow the normal shell event")
	check(fx.get_children().all(func(n): return n is MultiMeshInstance3D or n is OmniLight3D),"The burst adds no nodes: no shockwave ring, no own light")
	check(fx.get_children().filter(func(n): return n is OmniLight3D and n.visible).size() == 1,"The flash borrows one lamp from the pool")
	await snap("flash")
	game._physics_process(0.20)
	check(fx.count("det_flash") == 0 and fx.count("geyser") == 2,"Initial flash gives way to the earth geyser")
	await snap("dust")
	game.focus = World.to_metres(BASE+Vector2(65,0))
	game.altitude = 700.0
	game._update_camera()
	await snap("distant")
	game._physics_process(0.40)
	check(fx.count("det_flash") == 0 and not fx.get_children().any(func(n): return n is OmniLight3D and n.visible),"Expired flash hands its lamp back to the pool")
	f._units[gun].reload = 0.0
	check(f.fire_smoke(gun,BASE+Vector2(75,-25)) == "","Normal smoke mission accepted")
	game._physics_process(1.0)
	game.focus = World.to_metres(BASE+Vector2(75,-25))
	game.altitude = 150.0
	game._update_camera()
	await snap("smoke")
	check(fx._clouds.size() == 1 and fx._smoke.visible_instance_count >= 7 and fx.count("det_flash") == 0,"Smoke screen draws seven plumes in the smoke batch, with no explosion flash")
	game._physics_process(8.0)
	check(fx._clouds.is_empty() and fx._smoke.visible_instance_count == 0,"Smoke disappears when its simulation event expires")
	game.free()
	if failures == 0: print("PASS: normal world artillery flash, dust, pooled smoke and effect expiry")
	quit(1 if failures else 0)

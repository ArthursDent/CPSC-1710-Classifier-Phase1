extends SceneTree

const World = preload("res://shared/world.gd")
const ShellVisual = preload("res://world/shell_visual.gd")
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
	check(game.shell_nodes.size() == 1 and game.shell_nodes[0].get_node("Flash").visible,"Impact flash follows the normal shell event")
	check(game.shell_nodes[0].get_node("Core").visible and game.shell_nodes[0].get_node("Shockwave").visible,"Fresh HE has a hot core and dust wave")
	await snap("flash")
	game._physics_process(0.20)
	check(not game.shell_nodes[0].get_node("Flash").visible,"Initial flash gives way to dust and smoke")
	await snap("dust")
	game.focus = World.to_metres(BASE+Vector2(65,0))
	game.altitude = 700.0
	game._update_camera()
	await snap("distant")
	game._physics_process(0.40)
	check(game.shell_nodes.all(func(n): return not n.visible),"Expired impact returns to the hidden pool")
	f._units[gun].reload = 0.0
	check(f.fire_smoke(gun,BASE+Vector2(75,-25)) == "","Normal smoke mission accepted")
	game._physics_process(1.0)
	game.focus = World.to_metres(BASE+Vector2(75,-25))
	game.altitude = 150.0
	game._update_camera()
	await snap("smoke")
	check(game.shell_nodes.size() == 1 and game.shell_nodes[0].visible and not game.shell_nodes[0].get_node("Flash").visible,"Pooled impact is reused for a smoke screen without stale flash")
	check(not game.shell_nodes[0].get_node("Core").visible and not game.shell_nodes[0].get_node("Shockwave").visible,"Pooled smoke has no stale explosion core or shockwave")
	check(game.shell_nodes[0].material_override.albedo_color.a == 0.0,"Smoke hides the old dust sheet through material alpha on Compatibility")
	var paints: int = ShellVisual.paints.size()
	for i in 8: game._sync_units(0.0)
	check(ShellVisual.paints.size() == paints,"Repeated smoke sync reuses the shared color palette")
	game._physics_process(8.0)
	check(game.shell_nodes.all(func(n): return not n.visible),"Smoke disappears when its simulation event expires")
	game.free()
	if failures == 0: print("PASS: normal world artillery flash, dust, pooled smoke and effect expiry")
	quit(1 if failures else 0)

extends SceneTree

# Inspect the new scenario through its normal world entry point.
const Map = preload("res://shared/two_site_map.gd")
const World = preload("res://shared/world.gd")
const OUT := "res://outputs/ridge-pass-20261212/"
var game

func _initialize() -> void:
	call_deferred("run")

func capture(label: String, at: Vector2, height: float) -> void:
	game.focus = World.to_metres(at)
	game.altitude = height
	game._update_camera()
	game._sync_units(0)
	for frame in 12: await process_frame
	await RenderingServer.frame_post_draw
	assert(root.get_texture().get_image().save_png(OUT+label+".png") == OK)

func run() -> void:
	DirAccess.make_dir_recursive_absolute(ProjectSettings.globalize_path(OUT))
	game = load(ProjectSettings.get_setting("application/run/main_scene")).instantiate()
	game.map_options = {"site":"blue_north","template":"ridge_pass","red":"balanced"}
	root.add_child(game)
	current_scene = game
	game.set_physics_process(false)
	await process_frame
	game.sim_only = true
	for tick in 360: game._physics_process(1.0/30.0)
	game.sim_only = false
	assert(game.commander != null and game.commander.decision > 0,"Ridge Pass enemy commander advances through normal world ticks")
	game.set_fog(false)
	game.hud.visible = false
	var centre: Vector2 = game.capture_points.points[0].position
	await capture("overview",centre,8500)
	await capture("neutral-and-northern-mountain",centre+Vector2(0,-100),2600)
	await capture("blue-outpost-and-hill",Map.site_anchor("blue_north")+Vector2(0,-45),1300)
	await capture("red-outpost-and-hill",Map.site_anchor("red_north")+Vector2(0,-45),1300)
	await capture("blue-trenches",Map.site_anchor("blue_north")+Vector2(25,0),220)
	game.hud.visible = true
	await capture("new-map-controls",Map.site_anchor("blue_north"),850)
	var file := FileAccess.open(OUT+"review.json",FileAccess.WRITE)
	file.store_string(JSON.stringify({"template":game.map_template,"outposts":game.registry.outposts.keys(),"sites":game.registry.records.keys(),"capture_points":game.capture_points.points,"commander_active":game.commander != null,"commander_decisions":game.commander.decision,"commander_orders":game.commander.orders.orders},"  "))
	game.free()
	print("PASS: Ridge Pass normal-entry rendered review captured")
	quit()

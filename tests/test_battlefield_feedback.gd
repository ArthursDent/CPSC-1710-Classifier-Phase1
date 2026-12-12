extends "res://tests/test_world_targeting.gd"
const Save = preload("res://world/world_save.gd")

func capture(file: String) -> void:
	if not "render" in OS.get_cmdline_user_args(): return
	for i in 8: await process_frame
	await RenderingServer.frame_post_draw
	DirAccess.make_dir_recursive_absolute(ProjectSettings.globalize_path("res://outputs/gameplay-fixes-20261212/"))
	check(root.get_texture().get_image().save_png("res://outputs/gameplay-fixes-20261212/"+file) == OK,"Feedback screenshot saved")

func shift_click(at: Vector2) -> void:
	for pressed in [true,false]:
		var event := InputEventMouseButton.new()
		event.position = at
		event.button_index = MOUSE_BUTTON_LEFT
		event.shift_pressed = true
		event.pressed = pressed
		root.push_input(event,true)

func _run() -> void:
	game = load(ProjectSettings.get_setting("application/run/main_scene")).instantiate()
	root.add_child(game)
	current_scene = game
	game.set_physics_process(false)
	await process_frame
	var f: Forces = game.forces
	f._enemies.clear()
	var a: String = f.add_product("infantry",open_point(f,Vector2(330,300)))
	var b: String = f.add_product("technical",open_point(f,Vector2(365,300)))
	game.focus = World.to_metres(Vector2(350,295))
	game.altitude = 650
	game._update_camera()
	game._sync_units(0)
	mouse(game.screen_position(f._units[a].position),MOUSE_BUTTON_LEFT)
	shift_click(game.screen_position(f._units[b].position))
	game._sync_units(0)
	check(game.selected_units().size() == 2,"Normal click and Shift-click select two formations")
	var feedback = game.battlefield_feedback
	check(feedback.mouse_filter == Control.MOUSE_FILTER_IGNORE and feedback.selections.size() == 2,"Planning overlay passes mouse input through and marks both selections")
	await capture("world-feedback-selection.png")
	var goal := open_point(f,Vector2(410,235))
	check(clear_of_hud(game.screen_position(goal)),"Move destination is clear of HUD")
	mouse(game.screen_position(goal),MOUSE_BUTTON_RIGHT)
	check(feedback.movements.size() == 2 and feedback.route_cache.size() == 2,"Normal group move shows both routes and destinations")
	for movement: Dictionary in feedback.movements:
		check(movement.destination.distance_to(game.ground(f._units[movement.id].destination,1.5)) < 0.01,"Marker follows the actual formation slot")
	var before := Save.snapshot(game)
	var rebuilds: int = feedback.route_rebuilds
	for i in 10: feedback.sync()
	check(feedback.route_rebuilds == rebuilds,"Unchanged route waypoints reuse terrain projections")
	check(Save.snapshot(game) == before,"Feedback sync does not alter simulation or save data")
	var old_destination: Vector2 = f._units[a].destination
	check(not f.submit_move(a,World.BOUNDS.end+Vector2(100,100)),"Outside-theatre move is rejected")
	feedback.sync()
	check(f._units[a].destination == old_destination and feedback.movements[0].destination.is_equal_approx(game.ground(old_destination,1.5)),"Rejected orders keep the previous confirmed destination")
	await capture("world-feedback-group-move.png")
	game.altitude = 3000
	game._update_camera()
	await capture("world-feedback-strategic.png")
	game.select_unit("")
	game._sync_units(0)
	check(feedback.selections.is_empty() and feedback.movements.is_empty() and feedback.route_cache.is_empty(),"Deselecting clears route and selection overlays")
	check(Save.restore(game,before) == "","Normal save restore succeeds")
	f = game.forces
	check(feedback.movements.size() == 2,"Restored selected orders rebuild feedback without a save schema change")
	for id: String in game.selected_units():
		f._units[id].position = f._units[id].destination
		f._units[id].destination = null
		f._units[id].route = PackedVector2Array()
	game._sync_units(0)
	check(feedback.movements.is_empty() and feedback.recent.is_empty(),"Arriving removes destination marks and confirmation pulses")
	var tank: String = f.add_product("abrams",open_point(f,Vector2(360,320)))
	var enemy_at := open_point(f,f._units[tank].position+Vector2(30,-20))
	f.add_garrison("FEEDBACK-TARGET",enemy_at,1000000)
	f._update_observations()
	game.select_unit(tank)
	game.focus = World.to_metres(enemy_at)
	game.altitude = 500
	game._update_camera()
	game._sync_units(0)
	mouse(game.screen_position(enemy_at),MOUSE_BUTTON_RIGHT)
	check(f._units[tank].get("focus","") == "FEEDBACK-TARGET" and feedback.targets.size() == 1,"Normal right-click marks an observed attack target")
	check(feedback.attacks.size() == 1 and feedback.attacks[0].id == tank and feedback.attacks[0].target == "FEEDBACK-TARGET","Right-click draws an attack line from the selected unit to its observed target")
	f._units[tank].xp = 100.0
	f._units[a]["training"] = 0.2
	feedback.sync()
	check(feedback.experience.any(func(e): return e.id == tank and e.combat == 2 and e.training == 0),"Combat level has a separate visible indicator")
	check(feedback.experience.any(func(e): return e.id == a and e.training == 3),"Training level is derived from the trained formation")
	f._units[a].training = 0.15
	feedback.sync()
	check(feedback.experience.any(func(e): return e.id == a and e.training == 2),"Partial third-tier training does not claim the completed third level")
	f._units[a].training = 0.2
	feedback.sync()
	await capture("world-feedback-target.png")
	f._enemies["FEEDBACK-TARGET"].position = Vector2(900,1000)
	f._update_observations()
	game._sync_units(0)
	check(not f._visible.has("FEEDBACK-TARGET") and feedback.targets.is_empty() and game.target_marks.is_empty(),"Hidden/last-seen targets get neither reticle nor TARGET tag")
	check(feedback.attacks.is_empty(),"Attack lines disappear with hidden targets")
	await capture("world-feedback-hidden.png")
	var aircraft: String = f.add_product("apache",open_point(f,Vector2(345,285)))
	game.select_unit(aircraft)
	f.submit_move(aircraft,Vector2(420,240))
	game._sync_units(0)
	check(is_equal_approx(feedback.selections[0].at.y,game.ground(f._units[aircraft].position,game.DRONE_HEIGHT).y),"Aircraft selection brackets follow the airborne model")
	game.spectator_mode = true
	feedback.sync()
	check(not feedback.visible and feedback.selections.is_empty() and feedback.movements.is_empty() and feedback.targets.is_empty(),"Spectator mode hides player order overlays")
	game.spectator_mode = false
	# Capture the paper-model recruiting portraits at the normal Barracks entry point.
	var barracks: String = game.production_view.production.add_building("barracks",open_point(f,Vector2(330,350)),true)
	game.production_view.select(barracks)
	game._sync_units(0)
	await capture("world-recruiting-roster.png")
	game.queue_free()
	await process_frame
	if failures == 0: print("PASS: normal group selection/move/target feedback, cached route points, fog safety, arrival, deselection, aircraft and save parity")
	quit(1 if failures else 0)

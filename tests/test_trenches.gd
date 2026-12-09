extends "res://tests/test_world_engineer_works.gd"
const Save = preload("res://world/world_save.gd")

func _run() -> void:
	game = load(ProjectSettings.get_setting("application/run/main_scene")).instantiate()
	root.add_child(game)
	current_scene = game
	game.set_physics_process(false)
	await process_frame
	var f: Forces = game.forces
	var view = game.production_view
	f._enemies.clear()
	var checked_terrain := {}
	for y in range(0,30):
		for x in range(0,50):
			var at := Field.center_of(Vector2i(x,y))
			var terrain := Field.terrain_at(at)
			if terrain in ["River","Mountain"] and not checked_terrain.has(terrain):
				check(f.work_error("trench",at).contains("rivers and mountains"),terrain+" rejects trench construction")
				checked_terrain[terrain] = true
	check(checked_terrain.size() == 2,"Both river and mountain rules exercised")
	var spot := work_spot(f,"trench",Vector2(360,350))
	var cell := Field.fine_key(spot)
	var engineer := f.add_product("engineer_technical",open_point(spot+Vector2(-45,0)))
	game.focus = World.to_metres(spot+Vector2(-10,0))
	game.altitude = 420.0
	game.set_fog(false)
	game._update_camera()
	game._sync_units(0.0)
	mouse(game.screen_position(f._units[engineer].position),MOUSE_BUTTON_LEFT)
	check(game.selected_id == engineer and view.work_buttons.has("trench"),"Normal map selection exposes Trench")
	check(view.work_buttons.trench.icon != null and view.work_buttons.trench.text.begins_with("Trench\n1.5g"),"Trench card has icon and provisional price")
	check(Rect2(Vector2.ZERO,root.get_visible_rect().size).encloses(view.panel.get_global_rect()),"Four engineer cards fit the window")
	var gold: float = game.economy.gold
	view.work_buttons.trench.pressed.emit()
	view.hover(game.screen_position(spot+Vector2(4,2)))
	check(view.ghost.visible and view.ghost_work != null and view.ghost_footprint.mesh.size.x <= 24.1,"Normal placement shows compact trench preview")
	mouse(game.screen_position(spot),MOUSE_BUTTON_RIGHT)
	check(view.placing == "" and f.work_sites.is_empty() and game.economy.gold == gold,"Right-click cancels preview without cost")
	view.work_buttons.trench.pressed.emit()
	var esc := InputEventKey.new()
	esc.keycode = KEY_ESCAPE
	esc.pressed = true
	root.push_input(esc,true)
	check(view.placing == "" and game.economy.gold == gold,"Escape cancels preview")
	view.work_buttons.trench.pressed.emit()
	game.economy.gold = 0
	mouse(game.screen_position(spot),MOUSE_BUTTON_LEFT)
	check(f.work_sites.is_empty(),"Unaffordable trench creates no site")
	game.economy.gold = gold
	var building: String = view.production.add_building("barracks",spot,true)
	mouse(game.screen_position(spot),MOUSE_BUTTON_LEFT)
	check(f.work_sites.is_empty() and game.economy.gold == gold,"Building rejects trench without spending")
	view.production.buildings.erase(building)
	var blocker := f.add_enemy_product("infantry",spot)
	mouse(game.screen_position(spot),MOUSE_BUTTON_LEFT)
	check(f.work_sites.is_empty() and game.economy.gold == gold,"Enemy in cell rejects new trench without spending")
	f._enemies.erase(blocker)
	mouse(game.screen_position(spot),MOUSE_BUTTON_LEFT)
	check(f.work_sites.has(cell) and is_equal_approx(game.economy.gold,gold-1.5) and view.placing == "","Normal map click starts trench and charges once")
	check(view._works_under("barracks",spot) != "" and f.work_error("bunker",spot) != "","Site reserves ground against other works and buildings")
	var occupant := f.add_product("infantry",spot)
	check(f.cover_of(f._units[occupant]) != "Trench","Unfinished trench gives no protection")
	# Movement interrupts attendance, retaining paid progress for later resumption.
	check(f.submit_move(engineer,open_point(spot+Vector2(-70,0))),"Engineer can leave site")
	step(1)
	var remaining: float = f.work_sites[cell].remaining
	check(is_equal_approx(remaining,0.6*preload("res://campaign/production_data.gd").ENGINEER_WORK_TIME_SCALE),"Unattended site does not advance")
	var saved := Save.snapshot(game)
	check(Save.restore(game,saved) == "" and f.work_sites[cell].remaining == remaining,"Active trench restores with remaining construction")
	game.select_unit(engineer)
	game.economy.gold = 0
	view.sync(0.0)
	check(not view.work_buttons.trench.disabled,"Paid trench remains resumable with zero Gold")
	view.work_buttons.trench.pressed.emit()
	mouse(game.screen_position(spot),MOUSE_BUTTON_LEFT)
	check(view.placing == "" and game.economy.gold == 0,"Rejoining paid trench is free")
	var elapsed := 0
	while f.work_sites.has(cell) and elapsed < 120:
		step(1)
		elapsed += 1
	check(f.field.structures.get(cell) == "trench" and not view.work_nodes[cell].site,"Attended trench completes and renders even with friendly infantry in cell")
	check(f._units[occupant].cover == "Trench" and f.cover_of(f._units[occupant]) == "Trench" and not f._units[occupant].dug_in,"Stopped infantry gain trench cover without personal dug-in state")
	check(not f.dig_in(occupant),"Infantry already protected by trench do not dig a second emplacement")
	# Compare actual direct-fire projectile rolls with the existing dug-in rule.
	var shooter: Dictionary = f._units[engineer].duplicate(true)
	var target: Dictionary = f._units[occupant]
	f.combat_rng.seed = 123
	f.rounds.clear()
	f._fire(shooter,target,"blue",4.0)
	var trench_rounds := f.rounds.duplicate(true)
	f.field.structures.erase(cell)
	target.dug_in = true
	f.combat_rng.seed = 123
	f.rounds.clear()
	f._fire(shooter,target,"blue",4.0)
	check(f.rounds == trench_rounds,"Trench uses the same actual hit and suppression protection as dug-in cover")
	target.dug_in = false
	f.field.structures[cell] = "trench"
	f.rounds.clear()
	var vehicle := f.add_product("technical",spot)
	check(vehicle != "" and f.cover_of(f._units[vehicle]) != "Trench","Trench is passable to vehicles but gives them no trench cover")
	check(f.field.clear_segment(spot-Vector2(20,0),spot+Vector2(20,0)),"Trench does not block fire or sight")
	game.select_unit(occupant)
	mouse(game.screen_position(open_point(spot+Vector2(45,0))),MOUSE_BUTTON_RIGHT)
	check(f._units[occupant].destination != null and f.cover_of(f._units[occupant]) == "Trench","A move order retains protection until infantry reach the edge")
	for i in 30:
		f.step(0.05)
		if f._units[occupant].has("trench_climb_remaining"): break
	check(f._units[occupant].has("trench_climb_remaining") and f.cover_of(f._units[occupant]) == "","Edge climbing removes trench protection")
	until_idle(f,occupant)
	check(f.field.structures.get(cell) == "trench","Trench persists after departure")
	check(f.submit_move(occupant,spot),"Infantry can re-enter trench")
	until_idle(f,occupant)
	f._update_cover()
	check(f.cover_of(f._units[occupant]) == "Trench","Returning infantry reuse trench")
	var red := f.add_enemy_product("engineer",spot)
	check(red != "","Enemy infantry fixture created")
	f._update_cover()
	check(f.cover_of(f._enemies[red]) == "Trench","Enemy infantry use the same trench cover rule")
	f._enemies.clear()
	game._sync_units(0)
	saved = Save.snapshot(game)
	f.field.structures.erase(cell)
	check(Save.restore(game,saved) == "" and f.field.structures.get(cell) == "trench" and f.cover_of(f._units[occupant]) == "Trench" and view.work_nodes.has(cell),"Finished trench, occupancy and model restore")
	saved.version -= 1
	check(Save.restore(game,saved) != "","Previous development save version rejected")
	check(f.work_error("trench",Vector2(-20,0)) != "" and f.work_error("trench",spot) != "","Invalid district and occupied work rejected")
	if "render" in OS.get_cmdline_user_args():
		# Park occupants beside the completed trench so large formation meshes
		# do not obscure its compact channel in the visual acceptance image.
		f.submit_move(occupant,open_point(spot+Vector2(0,-25)))
		f.submit_move(vehicle,open_point(spot+Vector2(25,20)))
		until_idle(f,occupant)
		until_idle(f,vehicle)
		game.focus = World.to_metres(spot)
		game.altitude = 150.0
		game.economy.gold = 100
		game._update_camera()
		game.select_unit(engineer)
		game._sync_units(0)
		for i in 8: await process_frame
		await RenderingServer.frame_post_draw
		check(root.get_texture().get_image().save_png("res://planning/media/world-buildable-trench.png") == OK,"Trench render saved")
	if failures == 0: print("PASS: normal trench card/placement/cancellation/cost, attendance/resume, persistent infantry cover/movement, projectile parity, vehicles and saves")
	game.queue_free()
	await process_frame
	quit(0 if failures == 0 else 1)

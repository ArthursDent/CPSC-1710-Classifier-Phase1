extends "res://tests/test_world_engineer_works.gd"

# Hold Ctrl to multi-build (user, 2026-11-22): keep clicking to queue more, or drag a line of 5 m pieces.
func button(at: Vector2, pressed: bool) -> void:
	var event := InputEventMouseButton.new()
	event.position = at
	event.button_index = MOUSE_BUTTON_LEFT
	event.pressed = pressed
	event.ctrl_pressed = true
	root.push_input(event,true)

func ctrl_click(at: Vector2) -> void:
	button(at,true)
	button(at,false)

func ctrl_drag(from: Vector2, to: Vector2) -> void:
	button(from,true)
	var motion := InputEventMouseMotion.new()
	motion.position = to
	root.push_input(motion,true)
	button(to,false)

func screen(key: Vector2i) -> Vector2:
	return game.screen_position(Field.key_center(key))

func fk(x: int, y: int) -> Vector2i:
	return Field.fine_key(Field.center_of(Vector2i(x,y)))

func _run() -> void:
	game = load(ProjectSettings.get_setting("application/run/main_scene")).instantiate()
	root.add_child(game)
	current_scene = game
	game.set_physics_process(false)
	await process_frame
	var f: Forces = game.forces
	var view = game.production_view
	f._enemies.clear()
	game.set_fog(false)
	game.economy.gold = 1000.0
	# A flat open stretch: three rows of pieces, 14 pieces long, well apart.
	var base := Vector2i(-1,-1)
	for x in range(8,16):
		for y in range(6,12):
			var origin := fk(x,y)
			var free := true
			for row in 3:
				for i in 12:
					free = free and f.work_error("wall",Field.key_center(origin+Vector2i(i,row*8)),"blue",false) == ""
			if free and base.x < 0: base = origin
	check(base.x >= 0,"Open ground for the multi-build fixture")
	var eng := f.add_product("engineer",Field.key_center(base)+Vector2(-30,0))
	game.select_unit(eng)
	game.focus = World.to_metres(Field.key_center(base+Vector2i(6,8)))
	game.altitude = 300.0
	game._update_camera()
	game._sync_units(0.0)

	# Ctrl-drag a wall line: it is queued, paid once, and the wall stays in hand for the next one.
	view.begin_placing("wall")
	var gold: float = game.economy.gold
	ctrl_drag(screen(base),screen(base+Vector2i(9,0)))
	check(view.placing == "wall" and not view.drag_line and not view.drag_line,"Ctrl-drag keeps the wall in hand")
	var wall_one := Forces.wall_cells(base,base+Vector2i(9,0))
	check(wall_one.all(func(c): return f.work_sites.get(c,{}).get("kind","") == "wall") and is_equal_approx(game.economy.gold,gold-10.0*1.5),"Ten wall pieces reserved and paid once (%s)" % game.notice)
	# A second drag (a different direction) joins the end of the same builder's queue.
	var wall_two := Forces.wall_cells(base+Vector2i(0,8),base+Vector2i(0,8)+Vector2i(0,0))
	ctrl_drag(screen(base+Vector2i(0,8)),screen(base+Vector2i(9,8)))
	var wall_row2 := Forces.wall_cells(base+Vector2i(0,8),base+Vector2i(9,8))
	check(wall_row2.all(func(c): return f.work_sites.has(c)) and f._units[eng].work_queue.size() >= 18,"The second Ctrl-drag joins the queue (%d queued)" % f._units[eng].work_queue.size())
	# Ctrl-click queues single pieces.
	var single := base+Vector2i(11,0)
	ctrl_click(screen(single))
	check(f.work_sites.has(single) and view.placing == "wall","Ctrl-click queues one wall piece and keeps placing")

	# Minefield by Ctrl-drag, then a Bunker by Ctrl-click, queued behind the walls.
	view.begin_placing("minefield")
	ctrl_drag(screen(base+Vector2i(0,16)),screen(base+Vector2i(5,16)))
	var mines := Forces.wall_cells(base+Vector2i(0,16),base+Vector2i(5,16))
	check(view.placing == "minefield" and mines.all(func(c): return f.work_sites.get(c,{}).get("kind","") == "minefield"),"Ctrl-drag lays a minefield line")
	view.begin_placing("bunker")
	var bunker_at := Field.key_center(base+Vector2i(0,8))+Vector2(45,0)
	var bunker_error: String = f.work_error("bunker",bunker_at)
	if bunker_error == "":
		game.economy.gold = 1000.0
		ctrl_click(game.screen_position(bunker_at))
		var bunker_cells: Array = f.work_sites.keys().filter(func(c): return f.work_sites[c].kind == "bunker")
		var bunker_cell: Vector2i = bunker_cells[0] if not bunker_cells.is_empty() else Vector2i(-1,-1)
		check(f.work_sites.get(bunker_cell,{}).get("kind","") == "bunker" and view.placing == "bunker" and f._units[eng].work_queue.has(bunker_cell),"Ctrl-click queues a bunker behind the lines and keeps placing: %s %s %s %s" % [game.notice,view.placing,bunker_cell,f._units[eng].work_queue.slice(-3)])
	view.cancel_placing()
	check(view.placing == "" and not view.drag_line,"Esc/right-click leaves multi-build")

	# The builder works through the whole queue alone.
	for i in 60*240*int(preload("res://campaign/production_data.gd").ENGINEER_WORK_TIME_SCALE):
		if f.work_sites.is_empty(): break
		f.step(1.0/60)
	check(f.work_sites.is_empty() and not f._units[eng].has("work_queue"),"One engineer finishes the whole queue (%d sites left)" % f.work_sites.size())
	check(wall_one.all(func(c): return f.field.structures.get(c) == "wall") and wall_row2.all(func(c): return f.field.structures.get(c) == "wall") and mines.all(func(c): return f.field.structures.get(c) == "minefield"),"Every queued wall and mine piece stands")
	# A unit inside the same coarse cell as a wall piece is not shut out of the rest of the cell.
	var around := Field.key_center(base+Vector2i(5,0))
	var walker := f.add_product("infantry",around+Vector2(0,-8))
	var there := around+Vector2(0,8)
	check(walker != "" and f.submit_move(walker,there),"Orders across a wall inside one cell are accepted")
	var length := 0.0
	var previous: Vector2 = f._units[walker].position
	for point in f._units[walker].route:
		length += previous.distance_to(point)
		previous = point
	check(length < 16.0+14.0,"The way round stays short, not via the cell centres (%.1f)" % length)
	game.free()
	if failures == 0: print("PASS: Ctrl multi-build: drag lines, click queues, one builder works the whole mixed queue, short detours inside one cell")
	quit(1 if failures else 0)

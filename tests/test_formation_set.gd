extends "res://tests/test_right_drag_formation.gd"

# Starting formation set (user, 2026-11-22): Line and Column, chosen in the selected-group HUD;
# mixed groups put heavy units in the front slots. Doctrine unlocks are a later slice.
func _run() -> void:
	var col := Forces.formation_offsets(4,Vector2.RIGHT,12.0,8,"column")
	check(col.size() == 4 and col.all(func(o): return is_equal_approx(o.y,0.0)) and is_equal_approx(col[0].x,18.0) and is_equal_approx(col[3].x,-18.0),"Column is one file along the facing, front slot first")
	check(Forces.FORMATIONS == ["line","column"],"Starting set is Line and Column")

	game = load(ProjectSettings.get_setting("application/run/main_scene")).instantiate()
	root.add_child(game)
	current_scene = game
	game.set_physics_process(false)
	await process_frame
	var f: Forces = game.forces
	f._enemies.clear()
	game.set_fog(false)
	var base := open_point(Vector2(300,330))
	var ids: Array = []
	for i in 3: ids.append(f.add_product("infantry",open_point(base+Vector2(-60,(i-1)*14.0))))
	var tank := f.add_product("abrams",open_point(base+Vector2(-80,30)))
	ids.append(tank)
	frame_at(base)
	game.select_unit(ids[0])
	for id in ids.slice(1): game.toggle_unit(id)
	await process_frame
	await process_frame
	var roster = game.production_view.selection_roster
	check(roster.visible and roster.formation_buttons.size() == 11 and roster.formation_buttons.wedge.disabled and roster.formation_buttons.armor_front.disabled and roster.formation_buttons.early_balanced.disabled and not roster.formation_buttons.column.disabled,"Selected-group HUD lists eleven formations; the three Level 1 shapes start locked")
	check(roster.formation_buttons["line"].button_pressed and game.formation == "line","Line is the default")
	roster.formation_buttons["column"].pressed.emit()
	check(game.formation == "column","Column button sets the formation")
	# Choosing a formation forms the group up on the spot, without a move order.
	check(ids.any(func(id): return f._units[id].destination != null),"Choosing Column sends units to their slots at once")
	settle(f,ids)
	var lead_facing: Vector2 = f._units[game.selected_id].watch_direction.normalized()
	var cross_axis := Vector2(-lead_facing.y,lead_facing.x)
	var lateral_spread: float = ids.map(func(id): return f._units[id].position.dot(cross_axis)).max()-ids.map(func(id): return f._units[id].position.dot(cross_axis)).min()
	check(lateral_spread < 3.0,"The group stands in one file along its facing (%.1f)" % lateral_spread)
	roster.formation_buttons["line"].pressed.emit()
	settle(f,ids)
	var along_spread: float = ids.map(func(id): return f._units[id].position.dot(lead_facing)).max()-ids.map(func(id): return f._units[id].position.dot(lead_facing)).min()
	check(along_spread < 3.0,"Choosing Line spreads it cross_axis the facing instead (%.1f)" % along_spread)
	# Full Speed / Formation Speed toggle: the group moves at the slowest unit's pace, or each at its own.
	check(roster.speed_button != null and roster.speed_button.text == "Full speed" and not game.formation_speed,"The group HUD starts on Full speed")
	var foot_speed: float = f._units[ids[0]].speed
	var tank_speed: float = f._units[tank].speed*0.8 # Approved vehicle slowdown, before the shared theatre pace.
	var slowest := minf(foot_speed,tank_speed)
	check(not is_equal_approx(foot_speed,tank_speed),"The fixture mixes infantry and a vehicle with different effective speeds")
	roster.speed_button.button_pressed = true
	roster.speed_button.pressed.emit()
	check(game.formation_speed and roster.speed_button.text == "Formation speed","The toggle switches to Formation speed")
	roster.formation_buttons["line"].pressed.emit()
	check(ids.all(func(id): return is_equal_approx(float(f._units[id].get("speed_cap",-1.0)),slowest)),"Every unit is capped at the slowest unit's speed")
	var before: Dictionary = {}
	for id in ids: before[id] = f._units[id].position
	for i in 120: f.step(1.0/60)
	var tank_run: float = f._units[tank].position.distance_to(before[tank])
	var foot_run: float = f._units[ids[0]].position.distance_to(before[ids[0]])
	check(tank_run <= foot_run*1.25+0.5 or tank_run < 1.0,"The vehicle keeps pace with the infantry (%.1f vs %.1f)" % [tank_run,foot_run])
	settle(f,ids)
	roster.speed_button.button_pressed = false
	roster.speed_button.pressed.emit()
	roster.formation_buttons["column"].pressed.emit()
	check(ids.all(func(id): return not f._units[id].has("speed_cap")),"Full speed lifts the cap")
	settle(f,ids)
	game.set_formation("wedge")
	check(game.formation == "column","A locked formation cannot be chosen")

	var target := open_point(base+Vector2(60,0))
	var from: Vector2 = game.screen_position(target)
	var to: Vector2 = from+Vector2(0,-90)
	var direction: Vector2 = (game.screen_to_theatre(to)-game.screen_to_theatre(from)).normalized()
	right_drag(from,to)
	var dests := ids.map(func(id): return f._units[id].destination)
	check(dests.all(func(d): return d != null),"Every unit received a destination")
	var centre: Vector2 = dests.reduce(func(a,b): return a+b)/dests.size()
	var along := ids.map(func(id): return (f._units[id].destination-centre).dot(direction))
	var across := ids.map(func(id): return absf((f._units[id].destination-centre).dot(Vector2(-direction.y,direction.x))))
	check(across.all(func(a): return a < 1.0),"Column: all destinations on one file")
	check(is_equal_approx(along[3],along.max()),"Heavy unit (tank) takes the front slot")
	game.set_formation("line")
	right_drag(from,to)
	dests = ids.map(func(id): return f._units[id].destination)
	centre = dests.reduce(func(a,b): return a+b)/dests.size()
	along = ids.map(func(id): return (f._units[id].destination-centre).dot(direction))
	check(along[3] > along.max()-0.01,"Line: tank is in the front rank") # A line is one rank; only float noise separates them.
	game.free()
	if failures == 0: print("PASS: Line and Column formations selectable in the group HUD; heavy units lead")
	quit(1 if failures else 0)

extends "res://tests/test_world_engineer_works.gd"

# All 12 soldiers through height 375, with the four-figure performance LOD at 400+.
func visible_members(view: Dictionary) -> int:
	return view.members.filter(func(m): return m.visible).size()

func set_altitude(value: float) -> void:
	game.altitude = value
	game._update_camera()
	game._sync_units(0.0)

func _run() -> void:
	game = load(ProjectSettings.get_setting("application/run/main_scene")).instantiate()
	root.add_child(game)
	current_scene = game
	game.set_physics_process(false)
	await process_frame
	var f: Forces = game.forces
	f._enemies.clear()
	game.set_fog(false)
	var base := open_point(Vector2(300,330))
	var squad: String = f.add_product("infantry",base)
	var tank: String = f.add_product("technical",open_point(base+Vector2(30,0)))
	game.focus = World.to_metres(base)
	set_altitude(150.0)
	var view: Dictionary = game.unit_nodes[squad]
	check(view.members.size() == 12 and visible_members(view) == 12,"Close view: all 12 figures (%d)" % visible_members(view))
	set_altitude(375.0)
	check(visible_members(view) == 12,"Camera at 375 retains all 12 soldiers")
	set_altitude(400.0)
	check(visible_members(view) == 4,"Far view: 4 figures stand for the company (%d)" % visible_members(view))
	check(visible_members(game.unit_nodes[tank]) == game.unit_nodes[tank].members.size(),"Vehicles are unaffected by the far view")
	check(f._units[squad].hp == f._units[squad].max_hp and Forces.Combat.alive_members(f._units[squad]) == 12,"Simulated strength is still 12 of 12")
	# The four are spread across the formation, not a corner.
	var shown: Array = []
	for m in view.members:
		if m.visible: shown.append(m.position)
	var xs := shown.map(func(p): return p.x)
	var zs := shown.map(func(p): return p.z)
	check(xs.max()-xs.min() > 2.0 and zs.max()-zs.min() > 2.0,"The far figures span the formation: x %.1f..%.1f, z %.1f..%.1f" % [xs.min(),xs.max(),zs.min(),zs.max()])
	# Hidden figures are not posed: moving the company leaves them where they were while the shown ones follow.
	var hidden_index: int = view.members.find_custom(func(m): return not m.visible)
	var hidden_before: Vector3 = view.members[hidden_index].position
	f.submit_move(squad,base+Vector2(40,0))
	for i in 60*4: f.step(1.0/60)
	game._sync_units(0.0)
	check(view.members[hidden_index].position == hidden_before and visible_members(view) == 4,"Hidden figures are left alone while the company moves")
	# Casualties show on arrival at close range and never show more than are alive.
	f._units[squad].hp = f._units[squad].max_hp*0.5
	set_altitude(150.0)
	check(visible_members(view) == Forces.Combat.alive_members(f._units[squad]),"Back in close view the figures match the survivors (%d of %d)" % [visible_members(view),Forces.Combat.alive_members(f._units[squad])])
	set_altitude(400.0)
	check(visible_members(view) <= 4 and visible_members(view) >= 1,"Far view with casualties draws at most 4: %d" % visible_members(view))
	# Round trip restores everyone.
	f._units[squad].hp = f._units[squad].max_hp
	set_altitude(150.0)
	check(visible_members(view) == 12,"All figures return when the camera comes back down (%d)" % visible_members(view))
	game.free()
	if failures == 0: print("PASS: all 12 soldiers at height 375; four-figure LOD at 400+; casualties and simulation unchanged")
	quit(1 if failures else 0)

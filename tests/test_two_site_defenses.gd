extends "res://tests/test_world_two_site_access.gd"

# The two-site map shows the same sunken trench and bunker models as the ordinary map.
var done := false

func run() -> void:
	await open("blue_north", "prepared_pair")
	var f = game.forces
	var view = game.production_view
	game.set_fog(false)
	var anchor := Map.site_anchor("blue_north")
	var base := Field.fine_key(anchor + Vector2(0, 60))
	var line: Array[Vector2i] = []
	for i in 8:
		line.append(base + Vector2i(i, 0))
		f.field.structures[line[i]] = "trench"
	var bunker_cell := Field.cell_at(anchor + Vector2(60, 60))
	f.field.structures[bunker_cell] = "bunker"
	var squad: String = f.add_controlled_product("infantry", Field.key_center(line[3]))
	var garrison: String = f.add_controlled_product("infantry", f.field.structure_position(bunker_cell))
	f._update_cover()
	view._sync_works()
	game.focus = World.to_metres(Field.key_center(line[6]))
	game.altitude = 70.0
	game._update_camera()
	game._sync_units(0.0)
	check(view.trench_net.distance(World.to_metres(Field.key_center(line[3]))) < 0.1, "Two-site trench is drawn by the network")
	check(view.openings.terrain == game.map_view.ground_material and view.openings.pieces.size() == 10*3 and view.openings.squares.size() == 1,
		"The two-site ground opens over every trench piece and the bunker")
	check(view.trench_slots.has(squad), "Infantry stand inside the trench")
	check(view.bunker_of(f._units[garrison]) != null, "Infantry stand inside the bunker")
	await assault_case(f,line)
	if "render" in OS.get_cmdline_user_args():
		for i in 10:
			await process_frame
		await RenderingServer.frame_post_draw
		check(root.get_texture().get_image().save_png("res://outputs/v2-elevation-20261204/two-site-defenses.png") == OK, "Screenshot saved")
		game.focus = World.to_metres(f.field.structure_position(bunker_cell))
		game.altitude = 45.0
		game._update_camera()
		game._sync_units(0.0)
		for i in 10:
			await process_frame
		await RenderingServer.frame_post_draw
		check(root.get_texture().get_image().save_png("res://outputs/v2-elevation-20261204/two-site-bunker.png") == OK, "Bunker screenshot saved")
	check(game.save_game("user://two_site_defenses.dat") and game.load_game("user://two_site_defenses.dat"), "Save and load with defences")
	view._sync_works()
	check(view.openings.terrain == game.map_view.ground_material and view.openings.pieces.size() == 10*3, "Openings return on the rebuilt ground after load")
	f.field.structures.clear()
	view._sync_works()
	check(view.openings.pieces.is_empty() and view.openings.squares.is_empty(), "Removing the works closes the ground")
	done = true
	game.queue_free()
	await process_frame
	check(done, "Two-site defence suite completed")
	if failures == 0:
		print("PASS: two-site map shows sunken trenches and bunkers")
	quit(1 if failures else 0)

func assault_case(f, line: Array[Vector2i]) -> void:
	var state := Save.snapshot(game)
	f._units.clear()
	f._enemies.clear()
	f.rounds.clear()
	var start := Field.key_center(line[0])
	var end := Field.key_center(line[6])
	var attacker: Dictionary = f._units[f.add_product("infantry",start)]
	var defender: Dictionary = f._enemies[f.add_enemy_product("infantry",end)]
	attacker.sight = 1000.0
	defender.sight = 1000.0
	attacker.unarmed = true
	defender.unarmed = true
	check(f._same_trench(attacker,defender) and f._can_engage(attacker,defender,1000.0),"Clear channel permits ordinary close combat")
	# The same connected network turns a corner. Connection alone does not grant a shot through dirt.
	for i in range(1,5): f.field.structures[line[6]+Vector2i(0,i)] = "trench"
	defender.position = Field.key_center(line[6]+Vector2i(0,4))
	check(not f.trench_path(start,defender.position).is_empty(),"Bend fixture is one connected network")
	check(not f._same_trench(attacker,defender) and not f._can_engage(attacker,defender,1000.0) and not f._can_see(attacker,defender,true),"A trench bend blocks both personal sight and direct fire")
	f._fire(attacker,defender,"blue",1.0)
	check(f.rounds.is_empty(),"Direct volley cannot bypass the trench bend")
	defender.position = end
	attacker.unarmed = false
	f.Combat.MAX_RANGE_ACCURACY = 1.0
	var hits := 0
	for i in 150:
		f._fire(attacker,defender,"blue",1.0)
		hits += f.shots.back().rounds.filter(func(r): return r.hit).size()
		f.shots.clear()
		f.rounds.clear()
	check(absf(float(hits)/1800.0-f.Combat.accuracy(attacker)) < 0.06,"A clear channel shot bypasses trench cover")
	f.Combat.apply_settings(f.ProductionData.SETTINGS)
	attacker.unarmed = true
	var outside := start-Vector2(0,Field.FINE*1.5)
	attacker.position = outside
	check(f.submit_move(attacker.id,start),"Normal movement order can enter anywhere along a trench edge")
	for i in 120:
		game._physics_process(0.05)
		if attacker.has("trench_climb_remaining"): break
	check(attacker.has("trench_climb_remaining") and not f.in_trench(attacker) and f.cover_of(attacker) == "","Entering infantry pause exposed at the edge")
	check(not f._can_engage(attacker,defender,1000.0) and game.unit_status(attacker).contains("Climbing"),"Climbing interrupts firing and appears in normal status")
	if "render" in OS.get_cmdline_user_args():
		game.focus = World.to_metres(attacker.position)
		game.altitude = 65.0
		game._update_camera()
		game._sync_units(0.0)
		game.hover_label.text = game.hover_text(attacker)
		game.hover_panel.visible = true
		game.hover_panel.position = Vector2(20,160)
		for i in 6: await process_frame
		await RenderingServer.frame_post_draw
		check(root.get_texture().get_image().save_png("res://outputs/v2-elevation-20261204/trench-climb.png") == OK,"Rendered exposed trench climb status")
	var climbing := Save.snapshot(game)
	check(Save.restore(game,climbing) == "","A climb saves through the normal world snapshot")
	attacker = f._units[attacker.id]
	check(attacker.has("trench_crossing_to") and float(attacker.trench_climb_remaining) > 0.0,"Save restores pending edge traversal")
	for i in 80: game._physics_process(0.05)
	check(f.in_trench(attacker) and attacker.destination == null,"Climb completes and infantry arrive with trench cover")
	check(f.submit_move(attacker.id,outside),"Normal move can leave at any edge")
	for i in 80: game._physics_process(0.05)
	check(not f.in_trench(attacker) and attacker.destination == null,"Exiting completes after the exposed climb")
	check(Save.restore(game,state) == "","Restore the original visual fixture after assault checks")

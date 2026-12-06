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
	if "render" in OS.get_cmdline_user_args():
		for i in 10:
			await process_frame
		await RenderingServer.frame_post_draw
		check(root.get_texture().get_image().save_png("res://planning/media/two-site-defenses.png") == OK, "Screenshot saved")
		game.focus = World.to_metres(f.field.structure_position(bunker_cell))
		game.altitude = 45.0
		game._update_camera()
		game._sync_units(0.0)
		for i in 10:
			await process_frame
		await RenderingServer.frame_post_draw
		check(root.get_texture().get_image().save_png("res://planning/media/two-site-bunker.png") == OK, "Bunker screenshot saved")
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

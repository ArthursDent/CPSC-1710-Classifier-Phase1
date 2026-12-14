extends "res://tests/world_two_site_base.gd"

# Open-issue fixes (user, 2026-11-26): the woods lane, F6 with a locked workbook, station names,
# a lost shuttle destination and clicks on a bridge deck.
const Data = preload("res://campaign/production_data.gd")
const Field2 = preload("res://campaign/battlefield.gd")

func run() -> void:
	# Lane: no drawn woods anywhere in either friendly corridor, woods still beside it.
	Map.configure(true)
	var wooded := 0
	var beside := 0
	for x0: float in [0.0,2830.0]:
		for y in range(0,3501,25):
			for dx in range(-145,146,29):
				if Map.terrain_at(Map.point([x0+dx,y])) == "Woods": wooded += 1
			if Map.terrain_at(Map.point([x0+(260.0 if x0 == 0.0 else -260.0),y])) == "Woods": beside += 1
	check(wooded == 0,"The 300 m friendly corridors are free of woods (%d wooded samples)" % wooded)
	check(beside > 10,"Woods remain beside the corridors (%d samples)" % beside)

	# F6: an unreadable workbook that was loaded before keeps its values.
	var path := "user://locked_book.xlsx"
	DirAccess.copy_absolute(ProjectSettings.globalize_path(Balance.PATH),ProjectSettings.globalize_path(path))
	check(Balance.load_workbook(path),"Workbook copy loads")
	var bunker: float = Data.WORKS.bunker.cost
	Data.WORKS.bunker.cost = 123.0 # Stands for any loaded value that differs from the built-in one.
	var file := FileAccess.open(path,FileAccess.WRITE)
	file.store_string("not a zip")
	file.close()
	check(not Balance.load_workbook(path) and Balance.loaded and Data.WORKS.bunker.cost == 123.0,"A locked workbook keeps the previous values")
	check(Balance.load_workbook() and Data.WORKS.bunker.cost == bunker,"The real workbook reloads normally")

	await open("blue_north","fronts")
	var f = game.forces
	check(f._endpoint_label("station","blue_north_RAI-07","blue_north") == "North Station 07"
		and f._endpoint_label("station","blue_north_RAI-12","blue_north") == "North Station 12","Two stations at one site read differently")

	# A shuttle whose destination station is gone says so in the train panel.
	f.rail.trains["probe"] = {"id":"probe","side":"blue","position":Map.site_anchor("blue_north"),"hp":1000.0,"max_hp":1000.0,
		"freight":{},"passengers":[],"order":{"phase":"depart","dest":"gone","auto":true},"station_id":"","section_id":""}
	game.production_view.selected_train = "probe"
	game.production_view.selected = ""
	game.select_unit("")
	game.production_view.refresh()
	check(game.production_view.detail.text.contains("Destination station lost"),"Lost destination is named: "+game.production_view.detail.text)
	f.rail.trains.erase("probe")
	game.production_view.selected_train = ""

	# A click on a raised bridge deck lands on the deck (bridges are drawn on the single-site map).
	game.queue_free()
	await process_frame
	Map.configure(false)
	game = load(ProjectSettings.get_setting("application/run/main_scene")).instantiate()
	root.add_child(game)
	current_scene = game
	game.set_physics_process(false)
	await process_frame
	var at := Vector2(300,330)
	var cell := Field2.fine_key(at)
	game.focus = World.to_metres(at)
	game.altitude = 60.0
	game._update_camera()
	for i in range(-2,3): game.forces.field.bridge_cells[cell+Vector2i(i,0)] = 7 # One bridge, five pieces long.
	var metres: Vector2 = World.to_metres(Field2.key_center(cell))
	var deck: Variant = game.production_view.deck_height(metres)
	check(deck != null and deck > game.height_at(metres)+0.5,"Test deck stands above the ground")
	if deck != null:
		var screen: Vector2 = game.camera.unproject_position(Vector3(metres.x,deck,metres.y))
		var hit: Variant = game.screen_to_ground(screen)
		check(hit != null and hit.distance_to(metres) < 0.2,"The click lands on the deck: %s vs %s" % [hit,metres])
	game.forces.field.bridge_cells.clear()

	if failures == 0:
		print("PASS: woods lane, locked workbook, station names, lost shuttle destination and deck clicks")
	else:
		printerr("FAIL COUNT: %d" % failures)
	quit(0 if failures == 0 else 1)

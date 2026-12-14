extends "res://tests/world_two_site_base.gd"

# Loading bars over units and buildings in action (playtest item 17), through the normal two-site world.
const Breaching = preload("res://campaign/breaching.gd")
const Data = preload("res://campaign/production_data.gd")
const Rail = preload("res://campaign/rail.gd")

func bars() -> Dictionary:
	game._sync_units(0.0)
	var found := {}
	for bar: Dictionary in game.battlefield_feedback.bars: found[bar.key] = bar.done
	return found

func snap(file: String) -> void:
	if not "render" in OS.get_cmdline_user_args(): return
	game.set_fog(false)
	for i in 8:
		game._sync_units(0.0)
		await process_frame
	await RenderingServer.frame_post_draw
	DirAccess.make_dir_recursive_absolute("res://outputs/overnight")
	check(root.get_texture().get_image().save_png("res://outputs/overnight/"+file) == OK,"Rendered "+file)

func run() -> void:
	await open("blue_north","fronts")
	var f = game.forces
	var p = game.production_view.production
	game.economy.gold = 5000.0
	var at: Vector2 = Map.site_anchor("blue_north")
	game.focus = World.to_metres(at+Vector2(0,20))
	game.altitude = 300.0
	game._update_camera()
	f._enemies.clear()

	check(bars().keys().all(func(k): return not k.begins_with("build:") and not k.begins_with("queue:")),"Idle buildings have no bar: %s" % bars())

	# Construction: only while a builder is attending.
	var site: String = p.add_building("barracks",at+Vector2(30,40),false)
	var total: float = Data.BUILDINGS.barracks.seconds
	p.buildings[site].build_remaining = total*0.75
	p.buildings[site]["attended"] = false
	check(not bars().has("build:"+site),"A building waiting for its Bulldozer has no bar")
	p.buildings[site]["attended"] = true
	check(is_equal_approx(bars().get("build:"+site,-1.0),0.25),"A building under construction shows its progress")

	# A queued unit and an upgrade.
	var barracks: String = p.add_building("barracks",at+Vector2(-30,40),true)
	p.buildings[barracks].queue.append({"product":"infantry","remaining":5.0,"duration":20.0})
	check(is_equal_approx(bars().get("queue:"+barracks,-1.0),0.75),"A building producing a unit shows the front of its queue")

	# Engineer works.
	var cell: Vector2i = Field.fine_key(at+Vector2(0,60))
	f.work_sites[cell] = f._new_site("wall",cell,Field.key_center(cell))
	f.work_sites[cell].remaining *= 0.4
	check(not bars().has("work:%s" % cell),"An unattended wall piece has no bar")
	f.work_sites[cell].attended = true
	check(is_equal_approx(bars().get("work:%s" % cell,-1.0),0.6),"An attended wall piece shows its progress")

	# Loading, breaching and gun laying.
	var truck: String = f.add_controlled_product("cargo_truck",at+Vector2(10,20))
	var half: float = Rail.cargo_handling_seconds()*0.5
	f.controlled_units()[truck]["freight_order"] = {"action":"pickup","phase":"load","source":"x","dest":"","manifest":[],"timer":half}
	check(is_equal_approx(bars().get("unit:"+truck,-1.0),0.5),"A loading Cargo Truck shows its progress")
	f.controlled_units()[truck].freight_order.phase = "move_load"
	check(not bars().has("unit:"+truck),"A truck still driving to its load has no bar")
	var breacher: String = f.add_controlled_product("breacher",at+Vector2(-10,20))
	check(breacher != "","Development Breaching Vehicle granted")
	if breacher != "":
		f.controlled_units()[breacher]["breach_task"] = {"type":"river","cells":[cell],"stand":at,"heading":Vector2i.RIGHT,"remaining":float(Breaching.SECONDS.river)*0.2}
		check(is_equal_approx(bars().get("unit:"+breacher,-1.0),0.8),"A bridging vehicle shows its progress")

	# Pipeline: built sections beside waiting ones; only a section being worked has a bar.
	for i in 24:
		var piece: Vector2i = p.oil.cell(at+Vector2(-20,52))+Vector2i(i,0)
		if i < 12: p.oil.pipes[piece] = true
		else: p.oil.sites[piece] = {"remaining":p.oil.section_seconds()*0.5,"attended":i == 12}
	p.oil.revision += 1
	game.oil_view.sync()
	var piece_bar: String = "pipe:%s" % (p.oil.cell(at+Vector2(-20,52))+Vector2i(12,0))
	check(is_equal_approx(bars().get(piece_bar,-1.0),0.5) and bars().keys().filter(func(k): return k.begins_with("pipe:")).size() == 1,"Only the pipe section being worked has a bar")

	# Nothing about the enemy, and nothing from strategic height.
	var red: String = f.add_enemy_product("cargo_truck",at+Vector2(20,20))
	f._enemies[red]["freight_order"] = {"action":"pickup","phase":"load","source":"x","dest":"","manifest":[],"timer":half}
	check(not bars().has("unit:"+red),"Enemy actions show no bar")
	check(bars().size() >= 4,"Several actions are shown together: %s" % bars())
	await snap("action-bars.png")
	game.altitude = 2000.0
	game._update_camera()
	check(bars().is_empty(),"Bars are hidden from strategic height")
	if failures == 0: print("PASS: loading bars for construction, queues, works, loading and breaching; own side only")
	game.free()
	quit(1 if failures else 0)

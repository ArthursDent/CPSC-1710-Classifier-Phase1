extends SceneTree

# Armored Personnel Carrier (user, 2026-11-18) through the normal world: Vehicle Factory product, BMP-2 hull with
# heavy armor and the Technical's machine gun, 12 infantry members of capacity, right-click boarding, an Unload
# button, safe passengers, wounded spill-out on destruction, and development save/load.
const World = preload("res://shared/world.gd")
const Data = preload("res://campaign/production_data.gd")
const Save = preload("res://world/world_save.gd")
var failures := 0
var game

func check(ok: bool, message: String) -> void:
	if not ok:
		failures += 1
		printerr(message)

func _initialize() -> void:
	call_deferred("_run")

func mouse(at: Vector2, button: MouseButton) -> void:
	for pressed in [true,false]:
		var event := InputEventMouseButton.new()
		event.position = at
		event.button_index = button
		event.pressed = pressed
		root.push_input(event,true)

func step(seconds: float) -> void:
	for i in roundi(seconds*60):
		game._physics_process(1.0/60)

func look_at(point: Vector2, altitude := 200.0) -> void:
	game.focus = World.to_metres(point)
	game.altitude = altitude
	game._update_camera()
	game._sync_units(0.0)

func snap(file: String) -> void:
	if not "render" in OS.get_cmdline_user_args():
		return
	game.set_fog(false)
	for i in 8:
		await process_frame
	await RenderingServer.frame_post_draw
	check(root.get_texture().get_image().save_png("res://planning/media/"+file) == OK,"Rendered %s" % file)

func open_point(near: Vector2) -> Vector2:
	for ring in 12:
		for k in 12:
			var at: Vector2 = near+Vector2.from_angle(TAU*k/12.0)*ring*6.0
			if World.passable(at,"rifle") and World.passable(at,"technical") and World.terrain_at(at) == "Open":
				return at
	return near

func _run() -> void:
	# Product data: BMP-2 hull and movement, heavy armor, Technical gun, 12 capacity.
	var apc: Dictionary = Data.PRODUCTS.apc
	var bmp: Dictionary = Data.PRODUCTS.bmp2
	var technical: Dictionary = Data.PRODUCTS.technical
	check("apc" in Data.BUILDINGS.vehicle_factory.products and apc.building == "vehicle_factory","Vehicle Factory builds the APC")
	check(apc.health == bmp.health and apc.sheet.movement == bmp.sheet.movement and apc.sheet.observation == bmp.sheet.observation,"APC keeps BMP-2 health, movement and sight")
	check(apc.sheet.armor == "heavy armor" and apc.capacity == 12,"APC has heavy armor and capacity 12")
	for key: String in ["weapon","attack","shots_per_second","range","accuracy","suppression","armor_pen","targets"]:
		check(apc.sheet[key] == technical.sheet[key],"APC gun matches the Technical's: %s" % key)

	game = load(ProjectSettings.get_setting("application/run/main_scene")).instantiate()
	root.add_child(game)
	current_scene = game
	game.set_physics_process(false)
	await process_frame
	var forces = game.forces
	forces._enemies.clear()
	var view = game.production_view
	var base: Vector2 = open_point(Vector2(291,302))
	var carrier: String = forces.add_product("apc",base)
	check(carrier != "","APC spawns")
	var tech_id: String = forces.add_product("technical",open_point(base+Vector2(20,0)))
	check(is_equal_approx(forces._units[carrier].dps,forces._units[tech_id].dps) and is_equal_approx(forces._units[carrier].fire_range,forces._units[tech_id].fire_range),"Live APC fires like a Technical")
	check(forces._units[carrier].armor == forces.ARMOR_BLOCK["heavy armor"],"Live APC has heavy armor")
	var company_a: String = forces.add_product("infantry",open_point(base+Vector2(30,10)))
	var company_b: String = forces.add_product("infantry",open_point(base+Vector2(-30,10)))
	var eng_a: String = forces.add_product("engineer",open_point(base+Vector2(40,-10)))
	var eng_b: String = forces.add_product("engineer",open_point(base+Vector2(-40,-10)))
	var eng_c: String = forces.add_product("engineer",open_point(base+Vector2(0,-40)))
	var drone_squad: String = forces.add_product("drone_infantry",open_point(base+Vector2(0,40)))
	check(forces.boarding_error(tech_id,carrier) == "Only infantry can board" and forces.boarding_error(drone_squad,carrier) == "","Vehicles cannot board; Drone Infantry with its UAVs home can")
	forces._units[drone_squad].drones = {"isr":"x"}
	check(forces.boarding_error(drone_squad,carrier) == "Recover its UAVs before boarding","Not while a UAV is out")
	forces._units[drone_squad].drones = {}
	check(forces.boarding_error(company_a,tech_id) == "Not a transport","A Technical is not a transport")

	# Right-click boarding through the world.
	game._sync_units(0.0)
	look_at(base)
	game.select_unit(company_a)
	mouse(game.screen_position(forces._units[carrier].position),MOUSE_BUTTON_RIGHT)
	check(forces._units[company_a].get("boarding","") == carrier or not forces._units.has(company_a),"Right-clicking the APC orders boarding")
	step(30.0)
	check(not forces._units.has(company_a) and forces.transport_load(forces._units[carrier]) == 12,"Company boards: leaves the roster, 12/12 carried")
	check(forces.boarding_error(company_b,carrier).begins_with("APC full"),"A full APC refuses more infantry")
	var gold_before: float = game.economy.gold
	check(forces.snapshot_for("blue").all(func(u): return u.id != company_a),"Carried company is not on the field")

	# Safe inside: enemy fire cannot kill carried passengers, only the APC.
	forces.add_garrison("POST",forces._units[carrier].position+Vector2(8,0),400.0)
	step(5.0)
	check(forces._units.has(carrier) and forces.transport_load(forces._units[carrier]) == 12 or not forces._units.has(carrier),"Passengers are not individual targets")

	# Unload button.
	forces._enemies.clear()
	game.select_unit(carrier)
	view.refresh()
	check(view.unload_button.visible and not view.unload_button.disabled and view.unload_button.text.contains("12/12"),"Unload button shows 12/12 for a selected APC")
	check(view.cargo_box.visible and view.cargo_box.get_child_count() == 1 and view.cargo_box.get_child(0).text.contains(company_a),"HUD lists the carried company on a card")
	game._refresh()
	check(game.status.text.contains("carrying 12/12") and game.status.text.contains(company_a) and game.status.text.contains("(+1 carried)"),"Status line shows cargo: %s" % game.status.text)
	view.cargo_box.get_child(0).pressed.emit()
	check(forces._units.has(company_a) and forces.transport_load(forces._units[carrier]) == 0 and view.cargo_box.get_child_count() == 0,"Clicking a cargo card unloads just that company")
	check(forces.submit_board(company_a,carrier) == "","Company can board again")
	view.refresh()
	view.unload_button.pressed.emit()
	check(forces._units.has(company_a) and forces.transport_load(forces._units[carrier]) == 0,"Unload returns the company at once")
	check(forces._units[company_a].position.distance_to(forces._units[carrier].position) <= forces.UNLOAD_RADIUS*2.3,"Unloaded company stands beside the APC")
	view.refresh()
	check(view.unload_button.disabled,"Unload disabled when empty")
	# A mixed formation (APC + escort) still offers Unload, and a real click unloads.
	forces.submit_board(company_a,carrier)
	step(30.0)
	game.select_unit(tech_id)
	game.selected_group.assign([tech_id,carrier])
	view.refresh()
	check(view.unload_button.visible and not view.unload_button.disabled,"Unload button shows for an APC inside a mixed selection")
	view.unload_button.pressed.emit()
	check(forces._units.has(company_a) and forces.transport_load(forces._units[carrier]) == 0,"Mixed-selection Unload drops the APC's company")
	game.selected_group.clear()
	view.refresh()

	# Mixed capacity: engineers are 6 members each.
	check(forces.submit_board(eng_a,carrier) == "" and forces.submit_board(eng_b,carrier) == "","Two engineer companies are accepted")
	step(30.0)
	check(forces.transport_load(forces._units[carrier]) == 12 and forces.boarding_error(eng_c,carrier).begins_with("APC full"),"6+6 engineer members fill the APC")
	# A move order cancels boarding.
	forces.unload(carrier)
	forces._units[company_a].position = open_point(forces._units[carrier].position+Vector2(60,0))
	check(forces.submit_board(company_a,carrier) == "" and forces._units[company_a].get("boarding","") == carrier,"Distant company is ordered to walk to the APC")
	check(forces.submit_move(company_a,open_point(forces._units[company_a].position+Vector2(0,30))) and not forces._units[company_a].has("boarding"),"A move order cancels boarding")

	# Save/load keeps cargo.
	check(forces.submit_board(company_a,carrier) == "" ,"Re-board for the save check")
	forces._units[company_a].position = forces._units[carrier].position
	forces._step_boarding()
	check(not forces._units.has(company_a) and forces.transport_load(forces._units[carrier]) == 12,"Boarded again before saving")
	var saved := Save.snapshot(game)
	forces._units[carrier].cargo.clear()
	check(Save.restore(game,saved) == "" and game.forces.transport_load(game.forces._units[carrier]) == 12,"Save/load restores carried companies")
	forces = game.forces

	# Destruction spills wounded passengers at the wreck.
	var wreck_at: Vector2 = forces._units[carrier].position
	var snapshot: Dictionary = forces._transport_snapshot() # What step() records before each slice.
	forces._strike_damage(forces._units[carrier],99999.0)
	check(not forces._units.has(carrier),"APC destroyed")
	forces._eject_from_destroyed(snapshot) # ...and applies after it.
	check(forces._units.has(company_a) and forces._units[company_a].hp < 300.0 and forces._units[company_a].hp >= 140.0 and forces._units[company_a].position.distance_to(wreck_at) < 40.0,"Passengers spill out wounded beside the wreck at the same health fraction")

	# Rendered views: loaded APC with cargo cards, unloaded companies beside it, and a TARGET tag.
	forces = game.forces
	forces._enemies.clear()
	carrier = forces.add_product("apc",open_point(forces._units[company_a].position+Vector2(14,10)))
	var apc_at: Vector2 = forces._units[carrier].position
	forces._units[company_a].position = apc_at+Vector2(5,0)
	forces._units[eng_a].position = apc_at+Vector2(-5,0)
	forces.submit_board(company_a,carrier)
	forces.submit_board(eng_a,carrier) if forces._units.has(eng_a) else ""
	game.select_unit(carrier)
	look_at(apc_at,60.0)
	view.refresh()
	await snap("world-apc-cargo.png")
	forces.unload(carrier)
	look_at(apc_at,45.0)
	view.refresh()
	await snap("world-apc-unloaded.png")
	forces.add_garrison("TGT",open_point(apc_at+Vector2(35,-10)),1000000.0)
	forces._enemies.TGT["damage_scale"] = 0.0
	forces._update_observations()
	game.select_unit(company_b)
	forces.submit_attack(company_b,"TGT")
	look_at(forces._enemies.TGT.position,70.0)
	game._sync_units(0.0)
	check(game.target_marks.has("TGT"),"TARGET tag shows for the rendered check")
	await snap("world-apc-target.png")

	# Version.
	check(Save.VERSION >= 34,"Save version bumped for aircraft")
	look_at(base)
	game.free()
	if failures == 0: print("PASS: APC product, BMP hull/Technical gun/heavy armor, boarding by right-click, 12 capacity, Unload button, safe cargo, wounded spill-out, save/load")
	quit(1 if failures else 0)

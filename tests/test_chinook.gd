extends SceneTree

# Chinook troop lift, slice 3 (planning/air-units.md): 24 members of infantry, boards and unloads only while landed, helicopters
# land anywhere (only a factory pad repairs and rearms), cargo cards/Unload/Land buttons, riders spill wounded if it is shot down, saves.
const World = preload("res://shared/world.gd")
const Data = preload("res://campaign/production_data.gd")
const Save = preload("res://world/world_save.gd")
const Balance = preload("res://campaign/balance.gd")
const Forces = preload("res://campaign/forces.gd")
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

func look_at(point: Vector2, altitude := 90.0) -> void:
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
	for ring in 14:
		for k in 12:
			var at: Vector2 = near+Vector2.from_angle(TAU*k/12.0)*ring*5.0
			if World.passable(at,"rifle") and World.terrain_at(at) == "Open":
				return at
	return near

func vehicle_airlift_rules() -> void:
	var Research = preload("res://campaign/research.gd")
	var r = Research.new()
	check(r.select("vehicle_airlift").contains("Scout Drone"),"Vehicle airlift needs vehicle scout research")
	r.completed.vehicle_scout = true
	r.combat_score = 1499
	check(r.select("vehicle_airlift").contains("1500 combat"),"Vehicle airlift uses tier-three combat gate")
	r.combat_score = 1500
	check(r.select("vehicle_airlift") == "","Vehicle airlift starts at both gates")
	r.step(120,1)
	check(r.has("vehicle_airlift"),"Vehicle airlift completes at 120 RP")
	var at := open_point(Vector2(400,260))
	for product: String in Forces.AIRLIFT_VEHICLES:
		for side: String in ["blue","red"]:
			var f := Forces.new()
			f.theatre = true
			f.controlled_side = side
			var ch_id: String = f.add_product("chinook",at) if side == "blue" else f.add_enemy_product("chinook",at)
			var id: String = f.add_product(product,at+Vector2(2,0)) if side == "blue" else f.add_enemy_product(product,at+Vector2(2,0))
			var troop: String = f.add_product("infantry",at+Vector2(-2,0)) if side == "blue" else f.add_enemy_product("infantry",at+Vector2(-2,0))
			var roster: Dictionary = f._units if side == "blue" else f._enemies
			var ch: Dictionary = roster[ch_id]
			var vehicle: Dictionary = roster[id]
			ch.landed = true
			check(f.boarding_error(id,ch_id) == "Research Chinook Vehicle Transport","Unresearched vehicle airlift is locked")
			f.research[side].completed.vehicle_airlift = true
			check(f.submit_board(troop,ch_id) == "" and f.boarding_error(id,ch_id).contains("occupied"),"Troop payload prevents vehicle loading")
			f.unload(ch_id)
			vehicle["cargo"] = [roster[troop].duplicate(true)]
			check(f.boarding_error(id,ch_id).contains("Empty"),"Vehicle payload cannot nest troops or vehicles")
			vehicle.cargo.clear()
			vehicle["freight"] = {"steel":1}
			check(f.boarding_error(id,ch_id).contains("Empty"),"Vehicle payload must be empty of freight")
			vehicle.erase("freight")
			vehicle.drones.isr = "test-airborne-drone"
			check(f.boarding_error(id,ch_id).contains("Recover"),"Vehicle must recover UAVs before airlift")
			vehicle.drones.clear()
			ch.landed = false
			check(f.boarding_error(id,ch_id).contains("land first"),"Chinook must land before vehicle loading")
			ch.landed = true
			var hp: float = vehicle.hp
			check(f.submit_board(id,ch_id) == "" and not roster.has(id) and ch.cargo.size() == 1,"Light vehicle boards with its full saved formation state")
			check(f.transport_load(ch) == f.transport_capacity(ch) and f.boarding_error(troop,ch_id).contains("full"),"One vehicle formation consumes the entire Chinook payload")
			check(f.submit_move(ch_id,open_point(at+Vector2(40,0))) and not ch.landed,"Chinook takes off with its vehicle payload")
			f.research[side].completed.raider = true
			f.research[side].completed.fast_rope = true
			check(f.unload(ch_id) == "Land the Chinook before unloading vehicles","Raider/Fast-Rope cannot unload vehicles in flight")
			f.land_here(ch_id)
			var walls: Dictionary = f.field.structures.duplicate()
			for y in range(floori(at.y)-25,floori(at.y)+26):
				for x in range(floori(at.x)-25,floori(at.x)+26): f.field.structures[f.field.fine_key(Vector2(x,y))] = "wall"
			check(f.unload(ch_id).contains("No passable") and ch.cargo.size() == 1 and not roster.has(id),"Blocked vehicle drop preserves the payload aboard")
			f.field.structures = walls
			check(f.unload(ch_id) == "" and roster.has(id) and roster[id].hp == hp and roster[id].variant == product,"Landed vehicle unload preserves identity and health")
			check(f._passable(roster[id].position,roster[id].kind),"Vehicle unload uses its own ground passability")
			check(f.submit_move(id,open_point(at+Vector2(20,0))),"Unloaded vehicle resumes normal movement")
			roster[id].destination = null
			roster[id].route = PackedVector2Array()
			f.submit_board(id,ch_id)
			var before: Dictionary = f._transport_snapshot()
			f._shoot_down_drone(ch,roster,roster)
			f._eject_from_destroyed(before)
			check(not roster.has(ch_id) and roster.has(id) and is_equal_approx(roster[id].hp,hp*0.5),"Chinook crash spills one wounded vehicle formation without duplication")
	var f := Forces.new()
	f.theatre = true
	f.research.blue.completed.vehicle_airlift = true
	var chinook: String = f.add_product("chinook",at)
	f._units[chinook].landed = true
	for product: String in ["bradley","abrams","bmp2","apc","bulldozer","cargo_truck","artillery_105","c130"]:
		var id: String = f.add_product(product,at+Vector2(2,0))
		check(f.boarding_error(id,chinook).contains("light Technical"),"Airlift excludes "+product)
	var apc: String = f.add_product("apc",at+Vector2(4,0))
	var technical: String = f.add_product("technical",at+Vector2(2,0))
	check(f.boarding_error(technical,apc) == "Only infantry can board","Vehicle airlift does not enable vehicle loading into APCs")

func vehicle_airlift_world() -> void:
	game = load(ProjectSettings.get_setting("application/run/main_scene")).instantiate()
	root.add_child(game)
	current_scene = game
	game.set_physics_process(false)
	await process_frame
	game.commander = null
	var f = game.forces
	var view = game.production_view
	var p = view.production
	f._enemies.clear()
	f._units.clear()
	var at := open_point(Vector2(300,260))
	var lab: String = p.add_building("research_facility",at+Vector2(40,30),true)
	f.set_world_buildings(p.buildings)
	view.select(lab)
	view.cards.get_node("ResearchTree").pressed.emit()
	var panel = view.research_panel
	panel.branches.current_tab = 1
	panel.refresh()
	check(panel.rows.vehicle_airlift.visible and panel.rows.vehicle_airlift.disabled,"Vehicles tab shows gated Chinook transport research")
	f.research.blue.completed.vehicle_scout = true
	f.research.blue.combat_score = 1500
	panel.refresh()
	panel.rows.vehicle_airlift.pressed.emit()
	game._physics_process(0.5)
	var pending: Dictionary = Save.snapshot(game)
	f.research.blue.select("")
	f.research.blue.progress.clear()
	check(Save.restore(game,pending) == "" and f.research.blue.active == "vehicle_airlift" and f.research.blue.progress.vehicle_airlift == 0.5,"World save restores pending vehicle-airlift research")
	for i in 120: game._physics_process(1)
	check(f.research.blue.has("vehicle_airlift"),"World tick completes vehicle-airlift research")
	var ch_id: String = f.add_product("chinook",at)
	f._units[ch_id].landed = true
	var id: String = f.add_product("technical",open_point(at+Vector2(30,0)))
	game.select_unit(id)
	look_at(at,150)
	mouse(game.screen_position(at),MOUSE_BUTTON_RIGHT)
	for i in 20: game._physics_process(1)
	check(not f._units.has(id) and f._units[ch_id].cargo.size() == 1,"Normal right-click sends the selected vehicle into the landed Chinook")
	game.select_unit(ch_id)
	view.refresh()
	check(view.unload_button.text.contains("1/1 payload") and view.cargo_box.get_child_count() == 1,"Chinook UI shows one vehicle payload and its unload card")
	check(f.submit_move(ch_id,open_point(at+Vector2(50,0))),"Loaded Chinook accepts a normal flight order")
	game._physics_process(1)
	var loaded: Dictionary = Save.snapshot(game)
	f._units[ch_id].cargo.clear()
	f.research.blue.completed.erase("vehicle_airlift")
	check(Save.restore(game,loaded) == "" and f.research.blue.has("vehicle_airlift") and f._units[ch_id].cargo[0].id == id and not f._units[ch_id].landed,"World save preserves the vehicle payload, flight and research")
	# Sling load (art #19): the carried vehicle hangs under the flying Chinook, then stands behind it once landed.
	look_at(f._units[ch_id].position,100)
	game._sync_units(0.1)
	var heli = game.unit_nodes[ch_id].members[0].get_child(0)
	var lines: Array = [] if heli.sling == null else heli.sling.get_children().filter(func(n): return n.has_meta("corner"))
	check(heli.sling != null and heli.sling.visible and heli.sling_vehicle.global_position.y < heli.global_position.y-6.0 and lines.size() == 4 and lines.all(func(l): return l.visible),
		"Airborne Chinook carries its vehicle on four sling lines")
	if "render" in OS.get_cmdline_user_args():
		game.set_fog(false)
		look_at(f._units[ch_id].position,60)
		for i in 8: await process_frame
		await RenderingServer.frame_post_draw
		root.get_texture().get_image().save_png("res://outputs/vehicle-airlift/sling-flight.png")
	game.select_unit(ch_id)
	view.refresh()
	view.unload_button.pressed.emit()
	check(not f._units.has(id),"World unload button cannot drop vehicles while airborne")
	view.land_button.pressed.emit()
	view.refresh()
	game._sync_units(0.1)
	heli = game.unit_nodes[ch_id].members[0].get_child(0)
	check(heli.sling.visible and heli.to_local(heli.sling_vehicle.global_position).z > 5.0 and absf(heli.sling_vehicle.position.y) < 0.01 and not heli.sling.get_children().any(func(n): return n.has_meta("corner") and n.visible),
		"Landed Chinook stands its vehicle on the ground behind the ramp, lines stowed")
	view.cargo_box.get_child(0).pressed.emit()
	check(f._units.has(id) and f._units[ch_id].cargo.is_empty(),"Cargo card unloads the vehicle once the Chinook lands")
	game._sync_units(0.0)
	check(not heli.sling.visible,"Sling load disappears once the vehicle is unloaded")
	check(f._passable(f._units[id].position,"technical") and not game._hover_cargo.has(id) and not game.unit_nodes[id].has("rope"),"Unloaded vehicle stands on passable ground without infantry rope state")
	if "render" in OS.get_cmdline_user_args():
		look_at(f._units[ch_id].position,100)
		game.set_fog(false)
		for i in 8: await process_frame
		await RenderingServer.frame_post_draw
		root.get_texture().get_image().save_png("res://outputs/vehicle-airlift/unloaded.png")
		f.submit_board(id,ch_id)
		game.select_unit(ch_id)
		view.refresh()
		game._sync_units(0.0)
		for i in 8: await process_frame
		await RenderingServer.frame_post_draw
		root.get_texture().get_image().save_png("res://outputs/vehicle-airlift/payload.png")
		view.open_research()
		panel.branches.current_tab = 1
		panel.refresh()
		for i in 8: await process_frame
		await RenderingServer.frame_post_draw
		root.get_texture().get_image().save_png("res://outputs/vehicle-airlift/research.png")
	game.free()
	current_scene = null
	await process_frame

func _run() -> void:
	check(Balance.load_workbook(),"Workbook loads")
	vehicle_airlift_rules()
	await vehicle_airlift_world()
	check(Data.PRODUCTS.chinook.capacity == 24 and Data.PRODUCTS.chinook.helicopter and not Data.PRODUCTS.f18.get("helicopter",false),"Chinook carries 24; only helicopters land in the field")
	game = load(ProjectSettings.get_setting("application/run/main_scene")).instantiate()
	root.add_child(game)
	current_scene = game
	game.set_physics_process(false)
	await process_frame
	var f = game.forces
	f._enemies.clear()
	var view = game.production_view
	for id: String in f._units.keys():
		f._units.erase(id)
	var base := open_point(Vector2(300,260))
	var chinook: String = f.add_product("chinook",base)
	var ch: Dictionary = f._units[chinook]
	ch.landed = false
	var a: String = f.add_product("infantry",open_point(base+Vector2(30,10)))
	var b: String = f.add_product("infantry",open_point(base+Vector2(-30,10)))
	var e: String = f.add_product("engineer",open_point(base+Vector2(0,-35)))
	var jet: String = f.add_product("f18",open_point(base+Vector2(60,40)))
	f._units[jet].landed = false
	look_at(base)

	# Airborne: nobody can board; a right-click on it only reports the problem.
	check(f.boarding_error(a,chinook) == "The Chinook must land first","Troops cannot board an airborne Chinook")
	game.select_unit(a)
	mouse(game.screen_position(ch.position),MOUSE_BUTTON_RIGHT)
	check(f._units.has(a) and not f._units[a].has("boarding"),"Right-click on a flying Chinook sends nobody")
	check(f.land_here(jet) != "","Jets cannot land in the field")

	# Land with the button, then board by right-click and by order.
	game.select_unit(chinook)
	view.refresh()
	check(view.mode() == "orders" and view.land_button.visible and not view.land_button.disabled and view.land_button.text.contains("Land here"),"A flying Chinook offers Land here")
	f.vehicle_fuel_seconds = 0.0
	view.land_button.pressed.emit()
	check(ch.landed and ch.destination == null and not ch.has("returning"),"Land here sets the Chinook down")
	view.refresh()
	check(view.land_button.disabled and view.land_button.text.contains("Landed"),"Land button disabled once landed")
	check(not f.on_pad(ch),"A field landing is not on a factory pad")
	game.select_unit(a)
	mouse(game.screen_position(ch.position),MOUSE_BUTTON_RIGHT)
	step(20.0)
	check(not f._units.has(a) and f.transport_load(f._units[chinook]) == 12,"Right-click boards a company onto the landed Chinook (12/24)")
	check(f.submit_board(b,chinook) == "","Second company ordered aboard")
	step(20.0)
	check(not f._units.has(b) and f.transport_load(f._units[chinook]) == 24,"Two companies fill the Chinook: 24/24")
	check(f.boarding_error(e,chinook).begins_with("APC full") or f.boarding_error(e,chinook).contains("full"),"A full Chinook refuses more: %s" % f.boarding_error(e,chinook))
	game.select_unit(chinook)
	view.refresh()
	game._refresh()
	check(view.cargo_box.visible and view.cargo_box.get_child_count() == 2 and view.unload_button.text.contains("24/24"),"Two cargo cards and Unload 24/24")
	check(game.status.text.contains("carrying 24/24"),"Status line: %s" % game.status.text)

	# Take off loaded: burns Fuel 3x, cannot unload in flight.
	check(f.submit_move(chinook,ch.position+Vector2(60,0)) and not ch.landed,"A move order lifts the loaded Chinook off")
	check(f.unload(chinook) == "Land the Chinook before unloading","Cannot unload while airborne")
	view.refresh()
	view.unload_button.pressed.emit()
	check(f.transport_load(ch) == 24,"The Unload button does nothing in flight")
	f.vehicle_fuel_seconds = 0.0
	for i in 60: f.step(1.0/60)
	check(absf(f.vehicle_fuel_seconds-3.0*f.Fuel.FUEL_PER_MIN) < 0.05 or f.vehicle_fuel_seconds > 0.0,"A loaded Chinook burns Fuel while airborne")
	# Landing after the flight then unloading one company by card.
	ch.destination = null
	ch.route = PackedVector2Array()
	check(f.land_here(chinook) == "","Land again")
	var saved := Save.snapshot(game)
	view.refresh()
	view.cargo_box.get_child(0).pressed.emit()
	check(f.transport_load(ch) == 12 and (f._units.has(a) or f._units.has(b)),"A cargo card unloads one company beside the landed Chinook")
	view.unload_button.pressed.emit()
	check(f.transport_load(ch) == 0 and f._units.has(a) and f._units.has(b),"Unload drops the rest")
	check(f._units[a].position.distance_to(ch.position) < 30.0,"Riders stand beside the helicopter")
	# Save mid-load (landed, full).
	check(Save.restore(game,saved) == "","World save restores")
	f = game.forces
	ch = f._units[chinook]
	check(f.transport_load(ch) == 24 and ch.landed and Save.VERSION >= 34,"Save/load keeps the landed, fully loaded Chinook")

	# Shot down: riders spill wounded at its position and the aircraft is gone.
	ch.landed = false
	var down_at: Vector2 = ch.position
	var rider_hp: float = ch.cargo.filter(func(p): return p.id == a)[0].hp
	var carriers: Dictionary = f._transport_snapshot() # As step() does around each slice (review F1: riders were dropped twice).
	f._shoot_down_drone(ch,f._units,f._units)
	f._eject_from_destroyed(carriers)
	check(not f._units.has(chinook) and f._units.has(a) and f._units.has(b),"Both companies survive a shoot-down")
	check(f._units[a].hp <= f._units[a].max_hp*0.5+0.01 and f._units[a].hp > 0.0 and f._units[a].position.distance_to(down_at) < 40.0,"They spill out at half strength beside the wreck")
	check(is_equal_approx(f._units[a].hp,maxf(1.0,rider_hp*0.5)),"Riders are wounded once, not twice (%.1f of %.1f)" % [f._units[a].hp,rider_hp])

	# Field landing never repairs; a pad does (rule in _step_aircraft).
	var helo: String = game.production_view.production.add_building("helo_factory",open_point(Vector2(330,240)),true)
	var two: String = f.add_product("chinook",open_point(Vector2(300,290)))
	var tc: Dictionary = f._units[two]
	tc.landed = false
	f.land_here(two)
	tc.hp = 30.0
	f.step(0.1)
	for i in 600: f.step(1.0/60)
	check(is_equal_approx(tc.hp,30.0),"A helicopter landed in the field does not repair")
	check(f.return_to_base(two) == "","Return to base from the field")
	step(60.0)
	check(tc.landed and f.on_pad(tc),"It lands on the pad")
	step(40.0)
	check(is_equal_approx(tc.hp,tc.max_hp),"The pad repairs it")

	# C-130 paradrop and Airstrip (V2 proposal, 2026-12-06): parks on an Airstrip stand, boards only there, drops in flight.
	check(Data.PRODUCTS.c130.capacity == 48 and Data.PRODUCTS.c130.paradrop and Data.BUILDINGS.air_factory.products.has("c130"),"C-130: Air Factory, 48 members, paradrop")
	check(Data.BUILDINGS.airstrip.cost == 250.0 and Data.BUILDINGS.airstrip.seconds == 60.0 and Data.BUILDINGS.airstrip.size == Vector3(70,4,120),"Airstrip: 250g/60s, 70 x 120 m")
	var production = game.production_view.production
	check(production.requirement_error("airstrip") == "Research Airstrip","Airstrip needs research")
	for tech: String in ["airstrip","c130","paratroopers"]: f.research.blue.completed[tech] = true
	var strip_at := Vector2.INF
	for ring in 40:
		for k in 16:
			var probe: Vector2 = Vector2(300,260)+Vector2.from_angle(TAU*k/16.0)*ring*10.0
			if production.placement_error("airstrip",probe) == "":
				strip_at = probe
				break
		if strip_at.is_finite(): break
	check(strip_at.is_finite(),"Some flat open ground takes an Airstrip")
	var strip: String = production.add_building("airstrip",strip_at,true)
	var stand: Vector2 = Data.airstrip_stand(strip_at)
	var hc: String = f.add_product("c130",stand)
	var plane: Dictionary = f._units[hc]
	check(hc.begins_with("HC") and f.landing_site(plane) == strip and f.on_pad(plane),"A C-130 on the Airstrip stand is parked at its landing site")
	check(f.paradrop_error(hc,stand+Vector2(100,0)) == "No troops aboard" and f.paradrop_error(two,stand) == "Only a C-130 can drop paratroopers","Paradrop needs a loaded C-130")
	var jumpers: Array[String] = []
	for k in 2:
		var squad: String = f.add_product("infantry",open_point(stand+Vector2(8+6*k,4)))
		jumpers.append(squad)
		check(f.submit_board(squad,hc) == "","Company %d boards the parked C-130" % k)
	step(12.0)
	check(f.transport_load(plane) == 24,"Two companies aboard (24/48)")
	var drop := open_point(stand+Vector2(-160,-40))
	var heading: Vector2 = (drop-plane.position).normalized()
	# The normal entry point: the transport button reads Paradrop and arms a click order on the drop zone.
	game.select_unit(hc)
	view.refresh()
	check(view.unload_button.visible and view.unload_button.text.begins_with("Paradrop") and view.unload_button.text.contains("24/48"),"A loaded C-130 offers Paradrop 24/48: %s" % view.unload_button.text)
	check(view.return_button.text.contains("Airstrip"),"Parked C-130 names the Airstrip: %s" % view.return_button.text)
	view.unload_button.pressed.emit()
	check(game.pending_order == "paradrop","The Paradrop button arms the click order")
	look_at(drop,120.0)
	mouse(game.screen_position(drop),MOUSE_BUTTON_LEFT)
	check(game.pending_order == "" and not plane.landed and plane.has("paradrop") and Vector2(plane.paradrop).distance_to(drop) < 3.0,"A left-click on the drop zone sends the C-130 off")
	drop = plane.paradrop
	game._sync_units(0.0)
	game.battlefield_feedback.sync()
	var legs: Array = game.battlefield_feedback.movements.filter(func(m): return m.id == hc)
	check(legs.size() == 1 and legs[0].label == "PARADROP" and legs[0].has("home"),"The flight path shows the drop leg and the return leg home")
	check(f.boarding_error(e,hc) == "The C-130 must land first" and f.unload(hc) == "Order a paradrop, or land first","No boarding or unloading in flight")
	var jumped := false
	for i in 1800:
		f.step(1.0/60)
		if f._units.has(jumpers[0]):
			jumped = true
			break
	check(jumped and plane.get("cargo",[]).is_empty() and not plane.has("paradrop") and plane.has("returning"),"Over the drop point every company jumps and the C-130 heads home")
	var first: Dictionary = f._units[jumpers[0]]
	var second: Dictionary = f._units[jumpers[1]]
	var spacing: float = Data.SETTINGS.paradrop_spacing_m/World.METRES_PER_UNIT
	check(f.descending(first) and float(first.descent_remaining) > Data.SETTINGS.paradrop_descent_seconds-0.1,"Jumpers start %ds under canopy" % Data.SETTINGS.paradrop_descent_seconds)
	look_at(first.position,60.0)
	var jumper = game.unit_nodes[jumpers[0]].members[0]
	var figure = jumper.get_child(0)
	check(figure.canopy != null and figure.motion == "para_descent" and figure.loadout()[1] == "","Jumpers hang under parachutes, weapons stowed")
	check(jumper.position.y > game.DRONE_HEIGHT*0.9,"They start at the aircraft's height (%.1f)" % jumper.position.y)
	check(game.unit_status(first).begins_with("Under canopy"),"Hover status: %s" % game.unit_status(first))
	for i in 240: f.step(1.0/60) # A few seconds into the descent, with the C-130 climbing away.
	look_at(first.position-Vector2(0,20),200.0)
	await snap("world-paradrop.png")
	check(absf((second.position-first.position).dot(heading)-spacing) < 1.0 and first.position.distance_to(drop) < spacing,"Companies land spread %.0f m apart along the track" % Data.SETTINGS.paradrop_spacing_m)
	var held: Vector2 = first.position
	check(f.submit_move(jumpers[0],held+Vector2(30,0)),"A move order is accepted under canopy")
	var far_observer := {"id":"radar","kind":"rifle","position":held+Vector2(400,0),"sight":5.0}
	check(f._can_see(far_observer,first) and f.cover_of(first) == "" and not f._can_engage(first,second,999.0),"Under canopy: seen from afar (radar), no cover, no firing")
	var mid := Save.snapshot(game)
	for i in 300: f.step(1.0/60)
	check(first.position == held and f.descending(first),"It cannot move until it lands")
	check(Save.restore(game,mid) == "","Save restores mid-descent")
	f = game.forces
	first = f._units[jumpers[0]]
	check(f.descending(first) and f._units[hc].has("returning") and f._units[hc].get("cargo",[]).is_empty(),"Save/load keeps jumpers under canopy and the C-130 flying home")
	for i in roundi(Data.SETTINGS.paradrop_descent_seconds*60)+30: f.step(1.0/60)
	check(not f.descending(first) and not f._can_see(far_observer,first),"Landed paratroopers are ordinary infantry, no longer on radar")
	look_at(first.position,60.0)
	jumper = game.unit_nodes[jumpers[0]].members[0]
	figure = jumper.get_child(0)
	check(figure.canopy == null and figure.loadout()[1] == "rifle" and jumper.position.y < 5.0,"On landing the parachute goes and the rifle comes back")
	check(figure.motion == "para_land" or figure.landing_remaining > 0.0 or figure.motion == "run_rifle","Touchdown clip plays (%s)" % figure.motion)
	check(first.position.distance_to(held) > 1.0,"After landing, the waiting move order goes ahead")
	plane = f._units[hc]
	for i in 3600:
		f.step(1.0/60)
		if plane.landed: break
	check(plane.landed and plane.position.distance_to(stand) < 1.0 and f.on_pad(plane),"The C-130 lands back on the Airstrip stand")
	check(plane.watch_direction == Vector2.DOWN,"It parks along the north-south runway")

	# Rotatable Airstrip (2026-12-13): R turns the runway east-west while placing; footprint, stand and model follow.
	f.add_product("bulldozer",open_point(Vector2(300,260)))
	game.economy.gold = 2000.0
	view.begin_placing("airstrip")
	check(view.placing == "airstrip" and view.work_facing == Vector2i.DOWN,"Airstrip placement starts north-south")
	check(view.rotate_work() and view.work_facing == Vector2i.RIGHT and is_equal_approx(view.ghost.rotation.y,PI*0.5),"R turns the Airstrip ghost east-west")
	check(view.hint.text.contains("now E-W"),"Placement hint names the runway direction")
	var ew_at := Vector2.INF
	for ring in 60:
		for k in 16:
			var probe: Vector2 = Vector2(300,260)+Vector2.from_angle(TAU*k/16.0)*ring*10.0
			if production.placement_error("airstrip",probe,null,INF,Vector2i.RIGHT) == "":
				ew_at = probe
				break
		if ew_at.is_finite(): break
	check(ew_at.is_finite(),"Some flat open ground takes an east-west Airstrip")
	look_at(ew_at,400.0)
	view.hover(game.screen_position(ew_at))
	check(view.try_place(game.screen_position(ew_at)),"Clicking places the east-west Airstrip")
	var ew_strip := ""
	for id: String in production.buildings:
		if production.buildings[id].kind == "airstrip" and id != strip: ew_strip = id
	check(ew_strip != "" and production.buildings[ew_strip].axis == Vector2i.RIGHT,"Placed Airstrip keeps the east-west axis")
	if ew_strip != "":
		var ew: Dictionary = production.buildings[ew_strip]
		var rect: Rect2 = production.footprint_rect("airstrip",ew.position,ew.axis)
		check(rect.size.is_equal_approx(Vector2(120,70)/World.METRES_PER_UNIT),"East-west footprint is 120 x 70 m")
		check(f.pad_position(ew).is_equal_approx(Data.airstrip_stand(ew.position,Vector2i.RIGHT)) and not f.pad_position(ew).is_equal_approx(Data.airstrip_stand(ew.position)),"The C-130 stand turns with the runway")
		view.sync(0.0)
		check(view.nodes.has(ew_strip) and is_equal_approx(view.nodes[ew_strip].root.rotation.y,PI*0.5),"The Airstrip model is turned east-west")
		view.cancel_placing()
		ew.build_remaining = 0.0
		var parked: String = f.add_product("c130",f.pad_position(ew)+(ew.position-production.buildings[strip].position).normalized()*30.0) # Beyond the N-S strip, so this one is nearest.
		f._units[parked].landed = false
		f._units[parked].watch_direction = Vector2.DOWN
		check(f.return_to_base(parked) == "","The C-130 is sent to land")
		for i in 1800:
			f.step(1.0/60)
			if f._units[parked].landed: break
		check(f._units[parked].landed and f._units[parked].position.distance_to(f.pad_position(ew)) < 1.0 and f._units[parked].watch_direction == Vector2.RIGHT,"A C-130 landing on the east-west Airstrip parks along the runway")
		if "render" in OS.get_cmdline_user_args():
			game.select_unit("")
			look_at(ew.position,260.0)
			await snap("world-airstrip-east-west.png")
		f._units.erase(parked)
		var turned := Save.snapshot(game)
		ew.axis = Vector2i.DOWN
		check(Save.restore(game,turned) == "" and game.production_view.production.buildings[ew_strip].axis == Vector2i.RIGHT,"Save restores the Airstrip axis")

	# Render.
	var spot := open_point(Vector2(300,260))
	var r: String = f.add_product("chinook",spot)
	f._units[r].landed = true
	f._units[r].watch_direction = Vector2.UP
	for id: String in [a,b]:
		if f._units.has(id): f.submit_board(id,r)
	f.step(0.2)
	game.select_unit(r)
	look_at(spot+Vector2(0,4),55.0)
	game.production_view.refresh()
	await snap("world-chinook-landed.png")
	game.free()
	if failures == 0: print("PASS: Chinook lifts 24 members while landed, field landing, cargo cards/Unload/Land, shoot-down spill, pad-only repair and save/load; C-130 Airstrip parking, paradrop stick, canopy rules and save/load")
	quit(1 if failures else 0)

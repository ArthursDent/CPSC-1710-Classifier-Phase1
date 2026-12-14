extends SceneTree

# Manned aircraft slice 1 (user, 2026-11-18; planning/air-units.md): Helo Factory and Air Factory, Chinook / Apache / F-18
# products, flight over any terrain, workbook Fuel burn, grounded at zero Fuel, landing to repair and rearm, HUD and saves.
const World = preload("res://shared/world.gd")
const Data = preload("res://campaign/production_data.gd")
const Save = preload("res://world/world_save.gd")
const Balance = preload("res://campaign/balance.gd")
var failures := 0
var game

func check(ok: bool, message: String) -> void:
	if not ok:
		failures += 1
		printerr(message)

func _initialize() -> void:
	call_deferred("_run")

func step(seconds: float) -> void:
	for i in roundi(seconds*60):
		game._physics_process(1.0/60)

func fstep(forces, seconds: float) -> void: # Simulation only, so the world does not collect the Fuel tallies.
	for i in roundi(seconds*60):
		forces.step(1.0/60)

func snap(file: String) -> void:
	if not "render" in OS.get_cmdline_user_args():
		return
	game.set_fog(false)
	for i in 8:
		await process_frame
	await RenderingServer.frame_post_draw
	check(root.get_texture().get_image().save_png("res://planning/media/"+file) == OK,"Rendered %s" % file)

func look_at(point: Vector2, altitude := 120.0) -> void:
	game.focus = World.to_metres(point)
	game.altitude = altitude
	game._update_camera()
	game._sync_units(0.0)

func fly(forces, id: String, to: Vector2) -> void:
	var a: Dictionary = forces._units[id]
	a.destination = null
	a.route = PackedVector2Array()
	forces.submit_move(id,to)

func _run() -> void:
	check(Balance.load_workbook(),"Workbook loads")
	# Data: buildings, products, requirements.
	check(Data.BUILDINGS.helo_factory.cost == 450.0 and Data.BUILDINGS.air_factory.cost == 600.0,"Factory prices")
	check(Data.BUILDINGS.helo_factory.products == ["chinook","apache","little_bird"] and Data.BUILDINGS.air_factory.products == ["f18","c130"],"Factory products")
	var expected := {"chinook":[225.0,35.0,300.0],"apache":[400.0,50.0,300.0],"f18":[600.0,75.0,200.0]}
	for id: String in expected:
		var spec: Dictionary = Data.PRODUCTS[id]
		check(spec.cost == expected[id][0] and spec.seconds == expected[id][1] and spec.health == expected[id][2],"%s cost, time and health" % id)
	check(Data.PRODUCTS.chinook.sheet.armor == "light armor" and Data.PRODUCTS.apache.sheet.armor == "medium armor" and Data.PRODUCTS.f18.sheet.armor == "unarmored","Aircraft armor")
	check(Data.PRODUCTS.chinook.fuel_scale == 3.0 and Data.PRODUCTS.apache.fuel_scale == 5.0 and Data.PRODUCTS.f18.fuel_scale == 15.0,"Fuel multipliers")
	var tech: float = Data.PRODUCTS.technical.sheet.movement[1]
	check(is_equal_approx(Data.PRODUCTS.chinook.sheet.movement[1],tech*1.3) and is_equal_approx(Data.PRODUCTS.apache.sheet.movement[1],tech*1.95) and is_equal_approx(Data.PRODUCTS.f18.sheet.movement[1],tech*3.0),"Speeds are 1.3x / 1.95x / 3x a Technical")
	check(Data.PRODUCTS.apache.ammo.hellfire == 8 and Data.PRODUCTS.f18.ammo.bombs == 2,"Ammo loads")

	game = load(ProjectSettings.get_setting("application/run/main_scene")).instantiate()
	root.add_child(game)
	current_scene = game
	game.set_physics_process(false)
	await process_frame
	var forces = game.forces
	forces._enemies.clear()
	var view = game.production_view
	var production = view.production
	check(production.requirement_error("helo_factory") != "" and production.requirement_error("air_factory") != "","Factories need the Vehicle Factory, Refinery and Steel Mill")
	production.add_building("vehicle_factory",Vector2(300,300),true)
	production.add_building("oil_well",Vector2(200,360),true)
	production.add_building("iron_mine",Vector2(230,380),true)
	production.add_building("refinery",Vector2(262,378),true)
	check(production.requirement_error("helo_factory") != "","Refinery alone is not enough")
	production.add_building("steel_mill",Vector2(300,380),true)
	check(production.requirement_error("helo_factory") == "" and production.requirement_error("air_factory") == "","Requirements met with Vehicle Factory + Refinery + Steel Mill")
	var helo: String = production.add_building("helo_factory",Vector2(270,250),true)
	var air: String = production.add_building("air_factory",Vector2(330,250),true)
	game.economy.gold = 5000
	game.economy.stockpiles.steel = 10
	production.hauled = true # As the first world tick sets it for the player.
	for factory: String in [helo,air]:
		production.buildings[factory]["stores"] = {"steel":10} # The player's factories use their own stores.
	check(production.queue_error(helo,"chinook",game.economy.gold,game.economy.stockpiles) == "" and production.queue_error(helo,"f18",game.economy.gold,game.economy.stockpiles) == "Wrong building","Chinook queues at the Helo Factory, F-18 does not")
	check(production.queue_error(air,"f18",game.economy.gold,game.economy.stockpiles) == "" and production.queue_error(air,"apache",game.economy.gold,game.economy.stockpiles) == "Wrong building","F-18 queues only at the Air Factory")
	check(production.queue(helo,"apache",game.economy) and is_equal_approx(game.economy.gold,4600.0) and production.buildings[helo].stores.steel == 9,"Queueing charges 400g and one Steel")
	var before: int = forces._units.size()
	step(61.0)
	var apache := ""
	for id: String in forces._units:
		if forces._units[id].get("variant","") == "apache": apache = id
	check(apache != "" and forces._units.size() == before+1,"The Apache is produced through world ticks")
	check(apache.begins_with("AH-") and forces._units[apache].kind == "large_drone" and forces._units[apache].landed and forces._units[apache].ammo.hellfire == 8,"Produced Apache is a landed aircraft with 8 Hellfire")
	game.economy.stockpiles.steel = 10
	check(production.queue(air,"f18",game.economy) and production.queue(helo,"chinook",game.economy),"Queue F-18 and Chinook")
	step(76.0)
	var chinook := ""
	var jet := ""
	for id: String in forces._units:
		match forces._units[id].get("variant",""):
			"chinook": chinook = id
			"f18": jet = id
	check(chinook != "" and jet != "","Chinook and F-18 are produced")

	for id: String in forces._units.keys(): # Isolate aircraft Fuel: no other vehicles burning.
		if not forces._units[id].get("aircraft",false): forces._units.erase(id)
	# Landed aircraft burn nothing; airborne burn is 3x/5x/15x a vehicle; speeds 91 : 105 : 210.
	forces.vehicle_fuel_seconds = 0.0
	fstep(forces,5.0)
	check(is_equal_approx(forces.vehicle_fuel_seconds,0.0),"Landed aircraft burn no Fuel")
	var seconds := 10.0
	var rates := {}
	var distances := {}
	var start := Vector2(100,150)
	for id: String in [chinook,apache,jet]:
		for other: String in [chinook,apache,jet]:
			forces._units[other].landed = other != id
			fly(forces,other,forces._units[other].position)
			forces._units[other].landed = other != id
		forces.vehicle_fuel_seconds = 0.0
		var a: Dictionary = forces._units[id]
		a.position = start
		fly(forces,id,start+Vector2(700,0))
		check(not a.landed,"%s takes off on a move order" % id)
		fstep(forces,seconds)
		rates[a.variant] = forces.vehicle_fuel_seconds
		distances[a.variant] = a.position.distance_to(start)
		fly(forces,id,a.position)
	var vehicle_rate: float = forces.Fuel.FUEL_PER_MIN*seconds
	check(absf(rates.chinook/vehicle_rate-3.0) < 0.05 and absf(rates.apache/vehicle_rate-5.0) < 0.05 and absf(rates.f18/vehicle_rate-15.0) < 0.05,"Airborne Fuel burn is 3x / 5x / 15x a vehicle: %s" % rates)
	check(absf(distances.apache/distances.chinook-136.5/91.0) < 0.01 and absf(distances.f18/distances.chinook-210.0/91.0) < 0.01,"Flown distance ratios 91 : 136.5 : 210: %s" % distances)
	var crossing: Dictionary = forces._units[chinook]
	crossing.position = Vector2(100,300)
	crossing.destination = null
	crossing.route = PackedVector2Array()
	forces.submit_move(chinook,Vector2(420,300))
	check(crossing.route.size() == 1,"Aircraft routes are one straight line over any terrain or building")
	fly(forces,chinook,crossing.position)

	# Four jets to an Air Factory, each with its own slot; queued jets count; a lost factory moves them.
	var p4 = production
	p4.homed_aircraft = forces.homed_aircraft
	var jets: Array = [jet]
	for i in 3: jets.append(forces.add_product("f18",Vector2(330+i*3,200)))
	for id: String in jets: check(forces.landing_site(forces._units[id]) == air,"Jet %s is homed at the Air Factory" % id)
	var slots: Array = jets.map(func(id): return forces._units[id].home_slot)
	slots.sort()
	check(slots == [0,1,2,3] and forces.homed_aircraft(air) == 4,"Each of four jets owns a slot: %s" % [slots])
	check(p4.queue_error(air,"f18",100000.0,{"steel":9}).begins_with("Airfield full"),"A fifth jet cannot be queued: "+p4.queue_error(air,"f18",100000.0,{"steel":9}))
	var extra: String = forces.add_product("f18",Vector2(340,200))
	check(forces.landing_site(forces._units[extra]) == "" and forces.return_to_base(extra).contains("free slot"),"A fifth jet has nowhere to land")
	for id: String in jets: check(forces.return_to_base(id) == "","Jet returns")
	fstep(forces,60.0)
	var spots: Array = jets.map(func(id): return forces._units[id].position)
	check(jets.all(func(id): return forces._units[id].landed and forces.on_pad(forces._units[id])),"All four land at once")
	check(range(4).all(func(i): return range(i+1,4).all(func(j): return spots[i].distance_to(spots[j]) > 2.5)),"Parked apart: %s" % [spots])
	var second: String = p4.add_building("air_factory",p4.buildings[air].position+Vector2(0,60),true)
	forces.set_world_buildings(p4.buildings)
	p4.buildings[air].hp = 0.0
	fstep(forces,60.0)
	check(jets.all(func(id): return forces._units[id].home_pad == second or forces._units[id].home_pad == "") and forces.homed_aircraft(second) == 4,
		"Jets move to the other factory when theirs is lost (%d)" % forces.homed_aircraft(second))
	p4.buildings[air].hp = p4.buildings[air].max_hp
	for id: String in jets.slice(1)+[extra]: forces._units.erase(id)
	p4.buildings.erase(second)
	forces.set_world_buildings(p4.buildings)
	forces._units[jet].erase("home_pad")

	# Zero Fuel grounds aircraft.
	var a: Dictionary = forces._units[apache]
	a.position = Vector2(300,150)
	fly(forces,apache,Vector2(400,150))
	forces.fuel_empty = true
	fstep(forces,3.0)
	check(a.position.is_equal_approx(Vector2(300,150)),"Aircraft cannot move with zero Fuel")
	forces.fuel_empty = false
	fstep(forces,0.5)
	check(not a.position.is_equal_approx(Vector2(300,150)),"They fly again when Fuel returns")

	# Return to base: repair and rearm, only at their own factory kind.
	a.position = Vector2(300,200)
	fly(forces,apache,a.position)
	a.hp = 40.0
	a.ammo.hellfire = 1
	check(forces.landing_site(a) == helo,"The Apache's landing site is the Helo Factory")
	check(forces.landing_site(forces._units[jet]) == air,"The F-18's landing site is the Air Factory")
	look_at(Vector2(300,220),240.0)
	game.select_unit(apache)
	view.refresh()
	check(view.mode() == "orders" and view.return_button.visible and not view.return_button.disabled and view.return_button.text.contains("Return to base"),"Selected aircraft shows Return to base")
	game._refresh()
	check(game.status.text.contains("Airborne") and game.status.text.contains("1/8 Hellfire"),"Status line shows flight state and ammo: %s" % game.status.text)
	view.return_button.pressed.emit()
	check(a.has("returning") and a.destination != null,"Return to base sends the aircraft to the factory")
	var saved := Save.snapshot(game)
	step(40.0)
	check(a.landed and a.position.is_equal_approx(forces.pad_position(production.buildings[helo])),"It lands at the Helo Factory")
	step(40.0)
	check(is_equal_approx(a.hp,a.max_hp) and a.ammo.hellfire == 8,"Landed time repairs fully and refills Hellfire")
	game._refresh()
	check(game.status.text.contains("Landed"),"Status shows landed")
	view.refresh()
	check(view.return_button.disabled and view.return_button.text.contains("Parked"),"Return button disabled once landed")
	production.buildings[helo].hp = 0.0
	check(forces.return_to_base(chinook) != "","No landing site once the Helo Factory is destroyed")
	production.buildings[helo].hp = production.buildings[helo].max_hp

	# Save/load keeps flight, ammo, landing and the return order.
	check(Save.restore(game,saved) == "","World save restores")
	forces = game.forces
	var restored: Dictionary = forces._units[apache]
	check(restored.has("returning") and restored.ammo.hellfire == 1 and not restored.landed and is_equal_approx(restored.hp,40.0) and restored.fuel_scale == 5.0,"Save restores the mid-flight return, ammo and damage")
	check(Save.VERSION >= 34,"Save version bumped")
	var sortie := Vector2(315,195)
	restored.position = sortie
	fly(forces,apache,sortie)
	restored.basic_ammo.ammo_bullets = 0
	restored.ammo.hellfire = 0
	production.buildings[helo]["stores"] = {"ammo_bullets":200}
	game.select_unit(apache)
	view.refresh()
	check(view.drone_buttons.auto_resupply.text.contains("On"),"Apache exposes an enabled Auto-Resupply control")
	view.drone_buttons.auto_resupply.pressed.emit()
	fstep(forces,0.5)
	check(not restored.has("ammo_resupply_target"),"Toggling Auto-Resupply off keeps the Apache on station")
	view.drone_buttons.auto_resupply.pressed.emit()
	fstep(forces,0.5)
	check(restored.get("returning","") == helo and restored.get("ammo_return_pos") == sortie,"Dry Apache starts a resupply trip to the Helo Factory")
	fstep(forces,45.0)
	check(not restored.landed and not restored.has("ammo_resupply_target") and restored.position.distance_to(sortie) < 1.0
		and restored.basic_ammo.ammo_bullets == restored.basic_ammo_max.ammo_bullets and restored.ammo.hellfire == restored.ammo_max.hellfire,
		"Apache lands, reloads both weapons and flies back to its station")

	# Bulldozer build tabs: Military / Economy / Defense show their own buildings; clicking a tab switches.
	var dozer: String = forces.add_product("bulldozer",Vector2(250,330))
	game._sync_units(0.0)
	game.select_unit(dozer)
	view.refresh()
	check(view.category_tabs.keys() == ["military","economy","defense"] and view.build_category == "military","Bulldozer bar has Military, Economy and Defense tabs, Military first")
	var shown := func(): return view.build_buttons.keys().filter(func(k): return view.build_buttons[k].visible)
	check(shown.call() == view.BUILD_CATEGORIES.military and view.build_buttons.helo_factory.visible and not view.build_buttons.refinery.visible,"Military tab shows only military buildings: %s" % [shown.call()])
	await process_frame
	await process_frame
	var click := InputEventMouseButton.new()
	click.position = view.category_tabs.economy.get_global_rect().get_center()
	click.button_index = MOUSE_BUTTON_LEFT
	for pressed in [true,false]:
		click.pressed = pressed
		root.push_input(click,true)
	check(view.build_category == "economy" and view.build_buttons.refinery.visible and view.work_buttons.road.visible and not view.build_buttons.helo_factory.visible,"Clicking Economy shows economy buildings and the road/pipeline works")
	view.category_tabs.defense.pressed.emit()
	check(shown.call() == ["antiair_battery","ammo_cache"] and not view.work_buttons.road.visible,"Defense tab shows the Anti-Air Battery and Ammo Cache: %s" % [shown.call()])
	var key := InputEventKey.new() # Keys 1-3 pick the tabs while a Bulldozer is selected (playtest 2026-12-14).
	key.pressed = true
	for pair: Array in [[KEY_1,"military"],[KEY_2,"economy"],[KEY_3,"defense"]]:
		key.keycode = pair[0]
		game._unhandled_input(key)
		check(view.build_category == pair[1] and view.category_tabs[pair[1]].button_pressed,"Key %s shows the %s tab" % [OS.get_keycode_string(pair[0]),pair[1]])
	var listed := []
	for category: String in view.BUILD_CATEGORIES: listed.append_array(view.BUILD_CATEGORIES[category])
	check(view.BUILD_ORDER.all(func(k): return k in listed) and listed.has("road") and listed.has("pipeline"),"Every build card belongs to a category")
	view.category_tabs.military.pressed.emit()
	look_at(Vector2(250,330),150.0)
	await snap("world-build-tabs-military.png")
	view.category_tabs.economy.pressed.emit()
	await snap("world-build-tabs-economy.png")
	view.category_tabs.military.pressed.emit()
	game.select_unit(apache)
	# Rendered views.
	production = game.production_view.production
	for id: String in [chinook,apache,jet]:
		forces._units[id].landed = false
		forces._units[id].destination = null
		forces._units[id].route = PackedVector2Array()
		forces._units[id].watch_direction = Vector2.UP
	forces._units[chinook].position = Vector2(298,205)
	forces._units[apache].position = Vector2(318,205)
	forces._units[jet].position = Vector2(340,208)
	look_at(Vector2(318,198),80.0)
	game.select_unit(apache)
	view.refresh()
	await snap("world-aircraft-flight.png")
	game.select_unit(chinook)
	look_at(forces._units[chinook].position+Vector2(0,-6),80.0)
	await snap("world-aircraft-chinook.png")
	game.select_unit(jet)
	look_at(forces._units[jet].position+Vector2(0,-6),80.0)
	await snap("world-aircraft-f18.png")
	game.select_unit(apache)
	forces._units[apache].landed = true
	forces._units[apache].position = forces.pad_position(production.buildings[helo])
	forces._units[apache].watch_direction = Vector2.UP
	look_at(forces.pad_position(production.buildings[helo]),55.0)
	await snap("world-aircraft-landed.png")
	game.free()
	if failures == 0: print("PASS: Helo/Air Factory, Chinook/Apache/F-18 products, terrain-free flight, speeds, Fuel 3x/5x/15x, zero-Fuel grounding, landing repair/rearm, HUD and save/load")
	quit(1 if failures else 0)

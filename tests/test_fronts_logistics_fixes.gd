extends SceneTree

# Playtest 2026-11-28 third batch: hub roads survive a Red commander, the Export Hub is on the rear edge with the import
# trucks beside it, trucks pick up from a producer by hand, and a Logistics Center finds its Cargo Trucks.

const Production = preload("res://campaign/production.gd")
const Field = preload("res://campaign/battlefield.gd")
const Map = preload("res://shared/two_site_map.gd")
const Save = preload("res://world/world_save.gd")

var failures := 0

func check(ok: bool, label: String) -> void:
	print(("PASS " if ok else "FAIL ")+label)
	if not ok: failures += 1

func _init() -> void:
	call_deferred("_run")

func _run() -> void:
	var world = load(ProjectSettings.get_setting("application/run/main_scene")).instantiate()
	world.map_options = {"site":"blue_north","template":"fronts","red":"balanced"}
	root.add_child(world)
	await process_frame
	await playtest_fixes(world)
	var forces = world.forces
	var paved := Field.paved_cells.size()
	var covered := func() -> bool: return Field.paved_cells.keys().all(func(cell): return Field.road_cells.has(cell))
	check(Field.main_roads.size() == 4 and paved > 0 and covered.call(),"The hub roads are there with a Red commander")
	check(world.save_game("user://test_fronts_logistics.dat") and world.load_game("user://test_fronts_logistics.dat"),"Saved and loaded")
	await process_frame
	forces = world.forces
	check(Field.main_roads.size() == 4 and Field.paved_cells.size() == paved and covered.call(),"And after a load")

	var production = world.registry.records.blue_hub.production
	var yard: Dictionary = production.buildings.values().filter(func(b): return b.get("export_hub",false))[0]
	check(yard.position.x - Map.BOUNDS.position.x < 15.0,"The Export Hub is on the rear edge (x %.1f)" % yard.position.x)
	var imports: Array = forces._neutrals.values().filter(func(t): return t.kind == "delivery_truck" and t.get("home_site_id","") == "blue_hub")
	check(not imports.is_empty() and imports.all(func(t): return t.position.distance_to(yard.position) < 25.0 and t.home_position == t.position),"The import trucks wait beside it")

	var centre: Dictionary = production.buildings.values().filter(func(b): return b.kind == "logistics_center")[0]
	var mill_id: String = production.add_building("steel_mill",centre.position+Vector2(25,25),true)
	var mill: Dictionary = production.buildings[mill_id]
	mill["home_site_id"] = "blue_hub"
	mill["output"] = 5
	world.registry.refresh_buildings()
	forces.set_world_buildings(world.registry.buildings)
	var truck: String = forces.add_product("cargo_truck",mill.position+Vector2(14,0))
	forces._units[truck]["home_site_id"] = "blue_hub"
	forces.hauling = false
	var ep: Dictionary = forces.pickup_building_at(mill.position)
	check(ep.get("building_id","") == mill_id,"A click on the Steel Mill finds it for pickup")
	check(forces.order_freight_pickup(truck,ep.get("id","")) == "","The truck takes the pickup order")
	for i in 900:
		forces.step(0.1)
		if not forces._units[truck].has("freight_order"): break
	check(int(forces._units[truck].get("freight",{}).get("steel",0)) > 0,"And loads the steel")

	var embassy_id: String = production.add_building("embassy",centre.position+Vector2(-25,0),true)
	var embassy: Dictionary = production.buildings[embassy_id]
	embassy["home_site_id"] = "blue_hub"
	world.registry.refresh_buildings()
	forces.set_world_buildings(world.registry.buildings)
	var book = world.registry.records.blue_hub.diplomacy
	var bank = world.registry.records.blue_hub.economy
	bank.gold += 500.0
	book.agreements["steel"] = true
	check(book.order_import("steel",10,bank,forces,"",production) == "","Steel is ordered")
	for i in 1200:
		book.step(0.1,forces,bank,production)
		if book.orders.is_empty(): break
	check(int(embassy.get("held",{}).get("steel",0)) == 10,"An import truck drives from the Export Hub yard to the Embassy")

	world.production_view.selected = centre.id
	world.production_view.refresh()
	var button: Button = world.production_view.find_trucks_button
	check(button.visible and not button.disabled,"The Logistics Center offers Find Cargo Trucks: "+button.text)
	world.production_view.find_cargo_trucks()
	check(truck in world.selected_group,"It selects the site's trucks")
	await planned_route_case(world,truck,mill_id,production)
	print("%d failures" % failures)
	quit(1 if failures else 0)

func planned_route_case(world, truck_id: String, mill_id: String, production) -> void:
	world.set_physics_process(false)
	world.set_process(false)
	var f = world.forces
	var view = world.production_view
	var truck: Dictionary = f._units[truck_id]
	truck.freight = {}
	var mill: Dictionary = production.buildings[mill_id]
	mill.output = 6
	var factory: Dictionary = production.buildings.values().filter(func(b): return b.kind == "vehicle_factory")[0]
	factory.stores = {"steel":0}
	var via: Vector2 = mill.position+Vector2(25,35)
	for i in 12:
		var candidate: Vector2 = mill.position+Vector2.from_angle(TAU*i/12.0)*35.0
		if not f._shuttle_point_blocked(candidate):
			via = candidate
			break
	check(f.submit_move(truck_id,via),"Normal Move plans a shuttle waypoint")
	view.select("")
	world.select_unit(truck_id)
	world._refresh()
	await process_frame
	check(not view.cargo_controls.is_empty(),"Cargo selection exposes planned-route controls")
	for key: String in ["source","dest"]:
		var picker: OptionButton = view.cargo_controls[key]
		var wanted := "building:"+(mill_id if key == "source" else String(factory.id))
		var found := false
		for i in picker.item_count:
			if String(picker.get_item_metadata(i)) == wanted:
				picker.item_selected.emit(i)
				found = true
				break
		check(found,"Normal cargo dropdown offers the "+key+" building")
	view.cargo_controls.path.pressed.emit()
	check(not view.cargo_waypoints.is_empty() and view.cargo_waypoints[-1] == via,"Use queued path captures the player's route")
	view.cargo_controls.loading.item_selected.emit(2)
	view.cargo_controls.timeout.value = 1.0
	var slot: int = view.cargo_priority.find("steel")
	view.cargo_controls.rows[slot].plus.pressed.emit()
	view.cargo_controls.rows[slot].plus.pressed.emit()
	view.cargo_controls.shuttle.pressed.emit()
	check(truck.freight_order.get("loading","") == "timeout" and truck.freight_order.waypoints == view.cargo_waypoints and not truck.haul,"Normal Shuttle button assigns cargo, loading and planned route")
	var state := Save.snapshot(world)
	check(Save.restore(world,state) == "","Normal world save restores a planned shuttle")
	f = world.forces
	truck = f._units[truck_id]
	check(truck.freight_order.timeout == 1.0 and not truck.freight_order.return_waypoints.is_empty(),"Save retains loading deadline and return route")
	for i in 2000:
		world._physics_process(0.1)
		if int(world.registry.records.blue_hub.production.buildings[factory.id].get("stores",{}).get("steel",0)) >= 2: break
	check(int(world.registry.records.blue_hub.production.buildings[factory.id].get("stores",{}).get("steel",0)) >= 2,"Normal world shuttle delivers directly from producer to consumer")
	world.select_unit(truck_id)
	world._refresh()
	await process_frame
	check(Rect2(Vector2.ZERO,root.get_visible_rect().size).encloses(view.panel.get_global_rect()),"Expanded logistics controls fit the viewport")
	if "render" in OS.get_cmdline_user_args():
		world.focus = f.World.to_metres(truck.position)
		world.altitude = 180.0
		world._update_camera()
		world._sync_units(0.0)
		for i in 6: await process_frame
		await RenderingServer.frame_post_draw
		check(root.get_texture().get_image().save_png("res://outputs/v2-elevation-20261204/logistics.png") == OK,"Rendered logistics loading and route controls")

func playtest_fixes(world) -> void:
	var was_running: bool = world.is_physics_processing()
	world.set_physics_process(false)
	var f = world.forces
	var view = world.production_view
	var p = world.registry.records.blue_hub.production
	var original_gold: float = world.economy.gold
	var original_stock: Dictionary = world.economy.stockpiles.duplicate()
	world.economy.stockpiles.merge({"steel":20,"semiconductor_chips":20},true)
	world.economy.gold = 10000.0
	var factory_id: String = p.add_building("vehicle_factory",Map.hub_anchor("blue")+Vector2(25,-30),true)
	world.registry.refresh_buildings()
	world.select_unit("")
	view.selected = factory_id
	world.follow_selection()
	view.refresh()
	var factory: Dictionary = p.buildings[factory_id]
	var offers = world.commander.Orders.available(world.commander.observation("blue"))
	check(offers.orders.any(func(o): return o.type == "upgrade_vehicle_factory"),"Commander offers the vehicle upgrade")

	for product: String in ["bmp2","apc","bradley","ew_vehicle","abrams","s300"]:
		check(p.queue_error(factory_id,product,10000).begins_with("Needs Vehicle Factory Level"),"Level one locks "+product)
	check(view.upgrade_button.visible,"Vehicle upgrade is available through the normal factory panel")
	view.upgrade_button.pressed.emit()
	check(Production.upgrade_remaining(factory,"logistics_level") == 20.0,"Factory button queues the level-two upgrade")
	p.step(20.0)
	check(int(factory.get("logistics_level",1)) == 2,"Factory reaches level two")
	for product: String in ["bmp2","apc","bradley","ew_vehicle"]:
		check(not p.queue_error(factory_id,product,10000).contains("Vehicle Factory Level"),"Level two unlocks "+product)
	check(p.queue_error(factory_id,"abrams",10000).contains("Level 3"),"Abrams stays locked at level two")
	view.refresh()
	var upgrade: Dictionary = world.commander.blue_orders.execute({"type":"upgrade_vehicle_factory","factory":factory_id},world.commander.observation("blue"),f,0.0,{"production":p,"economy":world.economy})
	check(upgrade.status == "accepted","Commander executes the vehicle upgrade")
	p.step(30.0)
	check(int(factory.get("logistics_level",1)) == 3 and not p.queue_error(factory_id,"s300",10000).contains("Vehicle Factory Level"),"Level three unlocks anti-air")
	var state := Save.snapshot(world)
	check(Save.restore(world,state) == "" and world.registry.records.blue_hub.production.buildings[factory_id].logistics_level == 3,"Vehicle level survives world save/load")
	f = world.forces
	p = world.registry.records.blue_hub.production
	var at := Map.hub_anchor("blue")+Vector2(0,-20)
	var truck_id: String = f.add_product("cargo_truck",at)
	f._units[truck_id]["home_site_id"] = "blue_hub"
	check(not world.unit_in_category(f._units[truck_id],"armor"),"Armor selection excludes logistics trucks")
	var observation: Dictionary = world.commander.observation("blue") if world.commander != null else {}
	if not observation.is_empty():
		check(observation.own.units.any(func(u): return u.id == truck_id and u.role == "truck"),"Commander classifies Cargo Trucks outside its combat force")
	var infantry_id: String = f.add_product("infantry",at)
	var infantry: Dictionary = f._units[infantry_id]
	for product: String in ["mortar_60","mortar_81","mortar_120"]:
		var id: String = f.add_product(product,at)
		if product == "mortar_120":
			check(f.unload(id) == "","Unload the heavy mortar crew")
			var carrier_id: String = id
			id = f._units.keys().filter(func(key): return f._units[key].get("variant","") == product and key != carrier_id)[0]
		var crew: Dictionary = f._units[id]
		check(is_equal_approx(crew.speed,infantry.speed) and crew.get("terrain_speed",{}) == infantry.get("terrain_speed",{}),"Mortar uses live infantry pace: "+product)
		crew.position = at+Vector2(4,0)
		world.focus = f.World.to_metres(at)
		world.altitude = 180.0
		world._update_camera()
		world.select_unit(id)
		world._sync_units(0.0)
		check(world.board_at_screen(world.screen_position(at)) and not f._units.has(id),"Normal right-click loads mortar into truck: "+product)
		check(f.unload(truck_id) == "","Mortar unloads from Cargo Truck")
		crew.position = at+Vector2(4,0)
		crew.gun_deployment = 1.0
		check(f.submit_board(id,truck_id) == "" and f._units.has(id) and crew.gun_action == "recover","Deployed mortar recovers before boarding")
		f._advance(crew,f.gun_duration("recover",crew)-0.1)
		f._step_boarding()
		check(f._units.has(id),"Mortar boarding respects the packing time")
		f._advance(crew,0.11)
		f._step_boarding()
		check(not f._units.has(id) and f.unload(truck_id) == "","Mortar boards after packing")
		crew.position = at+Vector2(90,0) # Far away and deployed: pack, walk over, board on arrival.
		crew.gun_deployment = 1.0
		check(f.submit_board(id,truck_id) == "","Distant deployed mortar ordered aboard: "+product)
		for tick in 60*60:
			if not f._units.has(id): break
			f.step(1.0/60)
		check(not f._units.has(id),"Distant mortar walks to the truck and boards: "+product)
		f.unload(truck_id)
		f._units.erase(id)
	f._units.erase(infantry_id)
	f._units.erase(truck_id)
	var objective: Dictionary = world.capture_points.points[0]
	var capturer_id: String = f.add_product("infantry",objective.position+Vector2(4,0))
	f._units[capturer_id]["home_site_id"] = "blue_hub"
	world.select_unit(capturer_id)
	world.focus = f.World.to_metres(objective.position)
	world.altitude = 300.0
	world._update_camera()
	world._sync_units(0.0)
	for pressed in [true,false]:
		var ev := InputEventMouseButton.new()
		ev.position = world.screen_position(objective.position)
		ev.button_index = MOUSE_BUTTON_RIGHT
		ev.pressed = pressed
		root.push_input(ev,true)
	check(f._units[capturer_id].destination != null and world.pending_order == "","Right-click orders Central Capture")
	world.select_unit("")
	f._advance(f._units[capturer_id],20.0)
	world._step_capture_points(40.0)
	check(objective.owner == "blue","Central capture completes after deselection")
	f._units.erase(capturer_id)
	world.economy.stockpiles = original_stock
	world.economy.gold = original_gold
	p.buildings.erase(factory_id)
	world.registry.refresh_buildings()
	world.select_unit("")
	world.set_physics_process(was_running)

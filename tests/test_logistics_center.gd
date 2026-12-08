extends "res://tests/test_world_two_site_access.gd"

# Logistics Center (planning/logistics-center.md): one per site, two free trucks, truck sales, loading point (step 1);
# factory stores, producer output, automatic hauling and priorities (step 2).
const Production = preload("res://campaign/production.gd")
const Rail = preload("res://campaign/rail.gd")
const Data = preload("res://campaign/production_data.gd")
const Hauling = preload("res://campaign/hauling.gd")
var done := false

func _centers() -> Array:
	return game.all_buildings().values().filter(func(b): return b.kind == "logistics_center")

func _trucks(site: String) -> Array:
	return game.forces.controlled_units().values().filter(func(u): return u.get("cargo_truck", false) and u.home_site_id == site)

func _of(kind: String) -> Dictionary:
	var found: Array = game.production_view.production.buildings.values().filter(func(b): return b.kind == kind)
	return found[0] if not found.is_empty() else {}

# Step until `ready` holds or `seconds` pass.
func _until(ready: Callable, seconds: float) -> bool:
	for i in int(seconds / 0.5):
		if ready.call():
			return true
		await step(0.5)
	return ready.call()

func _hauling() -> void:
	var f = game.forces
	var view = game.production_view
	var production = view.production
	var factory := _of("vehicle_factory")
	production.add_building("steel_mill", factory.position + Vector2(40, 40), true) # The prepared base has none.
	game.registry.refresh_buildings()
	f.set_world_buildings(game.all_buildings())
	var mill := _of("steel_mill")
	var center := _of("logistics_center")
	check(not factory.is_empty() and not mill.is_empty() and production.hauled, "The player's prepared site hauls")
	for id: String in f.controlled_units().keys():
		f.set_hauling(id, false)
	factory.erase("stores")
	factory["logistics_level"] = 2 # The BMP-2 needs it.
	mill.erase("output")
	mill["ore"] = 0.0
	game.economy.gold = 3000.0
	game.economy.working_age = 200.0
	game.economy.stockpiles.steel = 40
	check(production.queue_error(factory.id, "bmp2", game.economy.gold, game.economy.stockpiles, 200) == "Needs 1 Steel in store",
		"Site stock cannot fund a factory with an empty store")
	check(not production.queue(factory.id, "bmp2", game.economy) and game.economy.stockpiles.steel == 40, "The refused order costs nothing")

	var truck: Dictionary = _trucks("blue_north")[0]
	truck.freight = {}
	view.select("")
	game.select_unit(truck.id)
	game._sync_units(0.0)
	game._refresh()
	await process_frame
	var button: Button = view.cargo_controls.haul
	check(button.text == "Haul: off", "An ordered truck shows hauling off")
	button.pressed.emit()
	check(truck.get("haul", true) and view.cargo_controls.haul.text == "Haul: on", "The button turns hauling on")
	check(await _until(func(): return Hauling.stored(factory, "steel") == 10, 180.0),
		"A truck fills the factory store to 10 (%d, %s)" % [Hauling.stored(factory, "steel"), str(truck.get("freight_order", {}))])
	check(game.economy.stockpiles.steel == 30, "The load came out of the Center's stock (%d)" % game.economy.stockpiles.steel)
	check(production.queue(factory.id, "bmp2", game.economy) and Hauling.stored(factory, "steel") == 9, "The order takes Steel from the store")
	check(production.cancel(factory.id, 0, game.economy) and Hauling.stored(factory, "steel") == 10, "Cancelling returns it to the store")

	# Producers hold their output until collected, and pause when full.
	factory["haul_priority"] = 0
	mill["haul_priority"] = 0
	mill["ore"] = 500.0
	mill["output"] = Hauling.output_cap() - 1
	var stock: int = game.economy.stockpiles.steel
	await _until(func(): return Hauling.output(mill) >= Hauling.output_cap(), 30.0)
	var ore: float = mill.ore
	await step(25.0)
	check(Hauling.output(mill) == Hauling.output_cap() and is_equal_approx(mill.ore, ore) and game.economy.stockpiles.steel == stock,
		"A full Steel Mill pauses and adds nothing to site stock")
	view.select(mill.id)
	game._refresh()
	await process_frame
	check(view.haul_button.visible and view.haul_button.text == "Hauling: Off" and view.detail.text.contains("Awaiting pickup: 20/20 · paused"),
		"The mill's panel shows its output and priority (%s)" % view.detail.text)
	view.haul_button.pressed.emit()
	check(view.haul_button.text == "Hauling: High" and Hauling.priority(mill) == 3, "The button cycles the priority")
	check(await _until(func(): return game.economy.stockpiles.steel >= stock + 10, 180.0), "A truck takes the output to the Center")

	# One truck serves the High factory before a Normal one.
	mill["haul_priority"] = 0
	mill["ore"] = 0.0
	check(await _until(func(): return not truck.has("freight_order") and truck.freight.is_empty(), 120.0), "The truck finishes its run")
	var other_id: String = production.add_building("artillery_factory", factory.position + Vector2(0, 60), true)
	game.registry.refresh_buildings()
	f.set_world_buildings(game.all_buildings())
	var other: Dictionary = production.buildings[other_id]
	factory.stores.steel = 0
	factory["haul_priority"] = 2
	other["haul_priority"] = 3
	game.economy.stockpiles.steel = 10
	game.economy.stockpiles.advanced_munitions = 0
	check(await _until(func(): return String(truck.get("freight_order", {}).get("haul", "")) != "", 10.0)
		and truck.freight_order.haul == other_id, "The High priority factory is served first (%s)" % str(truck.get("freight_order", {})))

	# A player order takes the truck off hauling; saves keep stores, output, priority and the switch.
	check(f.submit_move(truck.id, truck.position + Vector2(10, 0)) and truck.get("haul", true) == false and not truck.has("freight_order"),
		"A move order stops hauling")
	factory.stores.steel = 4
	mill["output"] = 7
	check(game.save_game("user://hauling.dat") and game.load_game("user://hauling.dat"), "Save and load while hauling")
	factory = _of("vehicle_factory")
	mill = _of("steel_mill")
	center = _of("logistics_center")
	check(Hauling.stored(factory, "steel") == 4 and Hauling.output(mill) == 7 and Hauling.priority(mill) == 0
		and game.forces.controlled_units()[truck.id].get("haul", true) == false, "Loaded state matches")

	view.production.buildings.erase(center.id)
	game.registry.refresh_buildings()
	game.forces.set_world_buildings(game.all_buildings())
	check(game.forces.freight_endpoint("site:blue_north").is_empty(), "Without a Center the site has no loading point")
	game.economy.stockpiles.steel = 30
	game.forces.set_hauling(truck.id, true)
	await step(3.0)
	check(not game.forces.controlled_units()[truck.id].has("freight_order") and game.economy.stockpiles.steel == 30,
		"Without a Center nothing is hauled")

	# A rebuilt Center brings no free trucks, also after a load.
	var trucks := _trucks("blue_north").size()
	view = game.production_view
	view.production.add_building("logistics_center", center.position, true)
	game.registry.refresh_buildings()
	game.forces.set_world_buildings(game.all_buildings())
	await step(1.0)
	check(_trucks("blue_north").size() == trucks, "A rebuilt Center grants no free trucks (%d, %d)" % [trucks, _trucks("blue_north").size()])

func run() -> void:
	await open("blue_north", "prepared_pair")
	var spec: Dictionary = Data.BUILDINGS.logistics_center
	check(spec.cost == 350.0 and spec.seconds == 30.0 and spec.health == 1200.0, "Workbook and built-in Center values agree")
	check(is_equal_approx(Rail.cargo_truck_boxcars(), 5.0), "Cargo Trucks carry 5 boxcars")
	check(Data.PRODUCTS.cargo_truck.building == "logistics_center" and not Data.BUILDINGS.vehicle_factory.products.has("cargo_truck"), "Only the Logistics Center sells Cargo Trucks")
	check(_centers().size() == 2, "Each prepared site starts with a finished Logistics Center (%d)" % _centers().size())
	await step(0.5)
	await step(0.5)
	check(_trucks("blue_north").size() == 2 and _trucks("blue_south").size() == 2, "Each Center arrives with two Cargo Trucks, once (%d, %d)" % [_trucks("blue_north").size(), _trucks("blue_south").size()])
	check((_trucks("blue_north")+_trucks("blue_south")).all(func(t): return t.get("haul",true)),"Free Cargo Trucks start on automatic hauling")

	var f = game.forces
	var view = game.production_view
	# Steps 1's checks drive trucks by hand; hauling is checked below.
	for id: String in f.controlled_units().keys():
		f.set_hauling(id, false)
	var north: Array = f.freight_endpoints().filter(func(e): return e.id == "site:blue_north")
	var center: Dictionary = view.production.buildings.values().filter(func(b): return b.kind == "logistics_center")[0]
	check(north.size() == 1 and north[0].building_id == center.id, "The site's loading point is its Logistics Center")
	check(view.production.placement_error("logistics_center", center.position + Vector2(40, 0)) == "One Logistics Center per site", "A second Center is refused")

	# Buy a truck from the Center's own panel.
	game.economy.gold = 1000.0
	game.economy.stockpiles.steel = 10
	view.select(center.id)
	game._sync_units(0.0)
	game._refresh()
	await process_frame
	check(view.production.queue(center.id, "cargo_truck", game.economy), "The Center sells a Cargo Truck")
	check(is_equal_approx(game.economy.gold, 900.0) and game.economy.stockpiles.steel == 8, "A truck costs 100g and 2 Steel")
	for i in 80:
		await step(0.5)
		if _trucks("blue_north").size() == 3:
			break
	check(_trucks("blue_north").size() == 3, "The bought truck rolls out")
	check(_trucks("blue_north").filter(func(t): return t.get("haul",true)).size() == 1,"The bought truck starts on automatic hauling (the two driven by hand above stay off)")
	for bought: Dictionary in _trucks("blue_north"):
		check(bought.id != "", "Truck has an id")
		f.set_hauling(bought.id, false)

	# A free truck loads Steel at the Center through the normal freight order.
	var truck: Dictionary = _trucks("blue_north")[0]
	game.economy.stockpiles.steel = 12
	check(f.order_freight_pickup(truck.id, "site:blue_north", [{"good": "steel", "amount": 10}]) == "", "Pickup ordered at the Center")
	for i in 120:
		await step(0.5)
		if not truck.has("freight_order"):
			break
	check(int(truck.freight.get("steel", 0)) == 10 and game.economy.stockpiles.steel == 2, "Ten Steel fill five boxcars from the Center's stock (%s)" % str(truck.freight))

	if "render" in OS.get_cmdline_user_args():
		game.focus = World.to_metres(center.position)
		game.altitude = 140.0
		game._update_camera()
		game._sync_units(0.0)
		game._refresh()
		for i in 10:
			await process_frame
		await RenderingServer.frame_post_draw
		check(root.get_texture().get_image().save_png("res://planning/media/logistics-center.png") == OK, "Screenshot saved")

	var count: int = f.controlled_units().size()
	check(game.save_game("user://logistics.dat") and game.load_game("user://logistics.dat"), "Save and load")
	await step(1.0)
	check(f.controlled_units().size() == count, "Loading grants no further free trucks")

	await _hauling()
	done = true
	game.queue_free()
	await process_frame
	check(done, "Logistics suite completed")
	if failures == 0:
		print("PASS: Logistics Center, trucks, factory stores, producer output, hauling and priorities")
	quit(1 if failures else 0)

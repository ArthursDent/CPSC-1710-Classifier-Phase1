extends "res://tests/test_world_two_site_access.gd"

# Logistics Center, step 3 (planning/logistics-center.md): imports and export goods pass through the Embassy, the UAV
# Factory holds ten of a type until collected, and Center trucks ferry goods to and from a Rail Station.
const Production = preload("res://campaign/production.gd")
const Rail = preload("res://campaign/rail.gd")
const Hauling = preload("res://campaign/hauling.gd")
var done := false

func _of(kind: String) -> Dictionary:
	var found: Array = game.production_view.production.buildings.values().filter(func(b): return b.kind == kind)
	return found[0] if not found.is_empty() else {}

func _trucks() -> Array:
	return game.forces.controlled_units().values().filter(func(u): return u.get("cargo_truck", false))

func _haul(on: bool) -> void:
	for truck: Dictionary in _trucks():
		game.forces.set_hauling(truck.id, on)

func _until(ready: Callable, seconds: float) -> bool:
	for i in int(seconds / 0.5):
		if ready.call():
			return true
		await step(0.5)
	return ready.call()

func run() -> void:
	await open("blue_north", "prepared")
	await step(0.5)
	var view = game.production_view
	var production = view.production
	var embassy := _of("embassy")
	var uavs := _of("uav_factory")
	check(production.hauled and not embassy.is_empty() and not uavs.is_empty() and _trucks().size() == 2, "Prepared site with Embassy, UAV Factory and two trucks")
	_haul(false)
	_of("vehicle_factory")["haul_priority"] = 0 # It would otherwise take the Steel this test follows.
	game.economy.gold = 3000.0
	game.economy.stockpiles.steel = 0

	# Imports wait at the Embassy until a Cargo Truck brings them to the Center.
	check(game.diplomacy.negotiate("steel", game.economy) == "" and game.diplomacy.order_import("steel", 10, game.economy, game.forces) == "", "Steel import ordered")
	check(await _until(func(): return game.diplomacy.orders.is_empty(), 400.0), "The delivery truck reaches the Embassy")
	check(Hauling.held(embassy, "steel") == 10 and game.economy.stockpiles.steel == 0, "The import waits at the Embassy (%s)" % str(embassy.get("held", {})))
	view.select(embassy.id)
	game._refresh()
	await process_frame
	check(view.mode() == "embassy" and view.detail.text.contains("Awaiting pickup: 10 Steel") and view.haul_button.visible, "Embassy panel shows the goods and priority: " + view.detail.text)
	_haul(true)
	check(await _until(func(): return game.economy.stockpiles.steel == 10, 200.0) and Hauling.held(embassy, "steel") == 0, "A truck brings the import to the Center")

	# Export goods are taken to the Embassy, and the delivery truck collects them there. That is the rule where the map
	# has no Export Hub (test_export_hub covers the sites that have one).
	for building: Dictionary in production.buildings.values(): building.erase("export_hub")
	check(game.diplomacy.negotiate_export("steel", game.economy) == "" and game.diplomacy.order_export("steel", 10, game.economy, game.forces) == "", "Steel export ordered")
	var export_order: Dictionary = game.diplomacy.orders.back()
	check(not export_order.get("hub",false),"Fixture exports through the Embassy")
	var gold: float = game.economy.gold
	# Pickup may consume the staged goods in the same world step; the order retains that evidence.
	check(await _until(func(): return Hauling.held(embassy, "steel") == 10 or export_order.loaded, 200.0) and game.economy.stockpiles.steel == 0,
		"A truck takes the export goods to the Embassy (held=%s wanted=%s stock=%s gold=%s orders=%s)" % [str(embassy.get("held", {})), str(embassy.get("wanted", {})),game.economy.stockpiles.steel,game.economy.gold,game.diplomacy.orders])
	check(await _until(func(): return game.diplomacy.orders.is_empty(), 500.0) and export_order.loaded and game.economy.gold >= gold+10.0*float(export_order.unit_price) and Hauling.held(embassy, "steel") == 0,
		"The export is collected and paid (gold_before=%s gold_after=%s orders=%s)" % [gold,game.economy.gold,game.diplomacy.orders])

	# The UAV Factory holds ten of a type, pauses, and is emptied by trucks.
	_haul(false)
	var key := "uas_small_isr"
	var stock: int = game.economy.stockpiles[key]
	game.diplomacy.agreements["uas"] = true # Small ISR waits for UAV imports.
	await step(0.1)
	production.set_uav_allocation(uavs.id, "isr", {"small": 10})
	check(await _until(func(): return Hauling.held(uavs, key) == Hauling.uav_cap(), 150.0), "The factory fills to ten")
	await step(15.0)
	check(Hauling.held(uavs, key) == 10 and game.economy.stockpiles[key] == stock, "A full type pauses and adds nothing to stock")
	check(is_equal_approx(Rail.boxcar_capacity(key), 20.0) and is_equal_approx(Rail.boxcar_capacity("uas_medium_isr"), 10.0)
		and is_equal_approx(Rail.boxcar_capacity("uas_large_attack"), 5.0), "UAV boxcar sizes 20 / 10 / 5")
	view.select(uavs.id)
	game._refresh()
	await process_frame
	check(view.uav_stock_cards[key].text.contains("10 here"), "The UAV card shows what waits: " + view.uav_stock_cards[key].text)
	_haul(true)
	check(await _until(func(): return game.economy.stockpiles[key] >= stock + 10, 200.0), "A truck brings the UAVs to the Center")
	uavs["haul_priority"] = 0
	for role: String in ["isr", "attack"]:
		production.set_uav_allocation(uavs.id, role, {"small": 0, "medium": 0, "large": 0})

	# Station ferrying, set per good from the station's panel.
	check(await _until(func(): return _trucks().all(func(t): return not t.has("freight_order") and t.freight.is_empty()), 200.0), "Trucks finish their runs")
	var at := Vector2.INF
	var home: Vector2 = _of("construction_center").position
	for ring in range(44, 160, 8):
		for turn in 16:
			var spot: Vector2 = home + Vector2.from_angle(TAU * turn / 16.0) * ring
			if at == Vector2.INF and production.placement_error("rail_station", spot, null, INF, Vector2i.DOWN, game.height_at) == "":
				at = spot
	var station_id: String = production.add_building("rail_station", at, true)
	game.forces.set_world_buildings(game.all_buildings())
	await step(0.5)
	game.economy.stockpiles.steel = 10
	view.select(station_id)
	game._sync_units(0.0)
	game._refresh()
	await process_frame
	var button: Button = view.ferry_buttons.steel
	check(button.visible and button.text == "Steel\nAuto", "The station offers ferry settings")
	button.pressed.emit()
	check(button.text == "Steel\nTo station", "First click sends to the station")
	var inventory: Dictionary = game.forces.rail.stations[station_id].inventory
	check(await _until(func(): return int(inventory.steel) == 10, 200.0) and game.economy.stockpiles.steel == 0, "Steel is ferried to the station (%s)" % str(inventory))
	view.cycle_ferry("steel")
	check(await _until(func(): return game.economy.stockpiles.steel == 10, 200.0) and int(inventory.steel) == 0, "Set to Center, it is ferried back")
	view.cycle_ferry("steel")
	check(view.ferry_buttons.steel.text == "Steel\nAuto", "A third click returns to Auto")

	# Auto ferrying: trains about to load here set the demand; a train taking "everything" holds stock in place.
	var fake_train := {"side":"blue","order":{"source":station_id,"phase":"move_load","manifest":[{"good":"steel","amount":4}]}}
	game.forces.rail.trains["auto_probe"] = fake_train
	var plan: Dictionary = Hauling.auto_plan(game.forces,"blue",game.production_view.production.buildings[station_id])
	check(plan.demand.get("steel",0) == 4 and not plan.hold_all and not plan.skip,"Auto: a train about to load four Steel here creates that demand")
	fake_train.order.manifest = []
	plan = Hauling.auto_plan(game.forces,"blue",game.production_view.production.buildings[station_id])
	check(plan.hold_all,"Auto: a train loading everything available keeps the station stock")
	game.forces.rail.trains.erase("auto_probe")

	# Saves keep the holds and ferry settings.
	view.cycle_ferry("uav")
	embassy["held"] = {"semiconductor_chips": 3}
	_haul(false)
	check(game.save_game("user://logistics3.dat") and game.load_game("user://logistics3.dat"), "Save and load")
	var station: Dictionary = game.production_view.production.buildings[station_id]
	check(Hauling.held(_of("embassy"), "semiconductor_chips") == 3 and Hauling.ferry(station, "uas_large_isr") == 1, "Holds and ferry settings load")

	# Basic Munitions Facility pickup and hauling >10 bullets into an Ammo Cache (target_cap).
	check(await _until(func(): return _trucks().all(func(t): return not t.has("freight_order") and t.freight.is_empty()), 200.0), "Trucks idle before ammo haul")
	var mun_at := Vector2.INF
	var cache_at := Vector2.INF
	for ring in range(36, 160, 8):
		for turn in 16:
			var spot: Vector2 = home + Vector2.from_angle(TAU * turn / 16.0) * ring
			if mun_at == Vector2.INF and production.placement_error("basic_munitions_facility", spot, null, INF, Vector2i.DOWN, game.height_at) == "":
				mun_at = spot
			elif cache_at == Vector2.INF and spot.distance_to(mun_at) >= Production.SPACING and production.placement_error("ammo_cache", spot, null, INF, Vector2i.DOWN, game.height_at) == "":
				cache_at = spot
	var mun_id: String = production.add_building("basic_munitions_facility", mun_at, true)
	var ammo_cache_id: String = production.add_building("ammo_cache", cache_at, true)
	game.forces.set_world_buildings(game.all_buildings())
	var mun_b: Dictionary = production.buildings[mun_id]
	var cache_b: Dictionary = production.buildings[ammo_cache_id]
	Hauling.add_held(mun_b, "ammo_bullets", 100)
	cache_b["haul_priority"] = 3
	var bullets_before: int = int(game.economy.stockpiles.get("ammo_bullets", 0))
	_haul(true)
	check(await _until(func(): return Hauling.stored(cache_b, "ammo_bullets") > 10, 200.0),
		"Cargo Truck hauls basic ammo (>10 rounds) into Ammo Cache (stored=%d)" % Hauling.stored(cache_b, "ammo_bullets"))
	check(Hauling.held(mun_b, "ammo_bullets") == 0 or int(game.economy.stockpiles.get("ammo_bullets", 0)) != bullets_before,
		"Basic Munitions Facility output collected into hauling network")

	done = true
	game.queue_free()
	await process_frame
	check(done, "Step 3 suite completed")
	if failures == 0:
		print("PASS: Embassy holds, export staging, UAV Factory limit and freight, station ferrying")
	quit(1 if failures else 0)

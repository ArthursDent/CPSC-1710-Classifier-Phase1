extends SceneTree

const Battlefield = preload("res://campaign/battlefield.gd")
const Economy = preload("res://campaign/economy.gd")
const Forces = preload("res://campaign/forces.gd")
const OilNetwork = preload("res://campaign/oil_network.gd")
const Production = preload("res://campaign/production.gd")
const World = preload("res://shared/world.gd")

var failures := 0

func check(ok: bool, label: String) -> void:
	if not ok:
		failures += 1
		printerr("FAIL: " + label)

func _build_road_line(from: Vector2, to: Vector2) -> void:
	var steps := maxi(1, ceili(from.distance_to(to) / (Battlefield.FINE * 0.5)))
	for i in steps + 1:
		Battlefield.road_cells[Battlefield.fine_key(from.lerp(to, float(i) / steps))] = true

func _new_forces() -> Forces:
	var f := Forces.new()
	f.theatre = true
	var e := Economy.new()
	e.gold = 2000.0
	e.working_age = 200.0
	e.stockpiles["fuel"] = 500
	f.set_drone_economy(e)
	return f

func _find_open_origin() -> Vector2:
	for y in range(100, 440, 20):
		for x in range(100, 700, 20):
			var ok := true
			for dy in range(0, 48, 8):
				for dx in range(0, 110, 10):
					if Battlefield.terrain_at(Vector2(x + dx, y + dy)) != "Open":
						ok = false
						break
				if not ok: break
			if ok: return Vector2(x, y)
	return Vector2(300, 200)

func _test_road_and_offroad_speeds() -> void:
	var f := _new_forces()
	var origin := _find_open_origin()
	var ox := origin.x
	var y_off := origin.y
	var y_road := origin.y + 24.0
	check(Battlefield.terrain_at(Vector2(ox, y_off)) == "Open" and Battlefield.terrain_at(Vector2(ox + 80.0, y_off)) == "Open",
		"Off-road test lane is Open ground")
	var truck_off := f.add_product("cargo_truck", Vector2(ox, y_off))
	var miner_off := f.add_product("miner", Vector2(ox, y_off + 6.0))
	var dozer_off := f.add_product("bulldozer", Vector2(ox, y_off + 12.0))
	var truck_base: float = f._units[truck_off].speed * f.move_scale() * f.vehicle_move_scale(f._units[truck_off])
	var miner_base: float = f._units[miner_off].speed * f.move_scale() * f.vehicle_move_scale(f._units[miner_off])
	var dozer_base: float = f._units[dozer_off].speed * f.move_scale() * f.vehicle_move_scale(f._units[dozer_off])

	f.submit_move(truck_off, Vector2(ox + 80.0, y_off))
	f.submit_move(miner_off, Vector2(ox + 80.0, y_off + 6.0))
	f.submit_move(dozer_off, Vector2(ox + 80.0, y_off + 12.0))
	for i in 10:
		f.step(0.2)

	var dt := 2.0
	var dx_truck_off: float = f._units[truck_off].position.x - ox
	var dx_miner_off: float = f._units[miner_off].position.x - ox
	var dx_dozer_off: float = f._units[dozer_off].position.x - ox
	check(is_equal_approx(dx_truck_off, truck_base * 0.8 * dt),
		"Cargo Truck moves at 0.8x off-road (%.3f vs %.3f)" % [dx_truck_off, truck_base * 0.8 * dt])
	check(is_equal_approx(dx_miner_off, miner_base * dt),
		"Miner keeps full speed off-road (user, 2026-11-28) (%.3f vs %.3f)" % [dx_miner_off, miner_base * dt])
	check(is_equal_approx(dx_dozer_off, dozer_base * 1.0 * dt),
		"Bulldozer keeps 1.0x off-road (%.3f vs %.3f)" % [dx_dozer_off, dozer_base * 1.0 * dt])

	_build_road_line(Vector2(ox, y_road), Vector2(ox + 100.0, y_road))
	_build_road_line(Vector2(ox, y_road + 6.0), Vector2(ox + 100.0, y_road + 6.0))
	_build_road_line(Vector2(ox, y_road + 12.0), Vector2(ox + 100.0, y_road + 12.0))
	var truck_road := f.add_product("cargo_truck", Vector2(ox, y_road))
	var miner_road := f.add_product("miner", Vector2(ox, y_road + 6.0))
	var dozer_road := f.add_product("bulldozer", Vector2(ox, y_road + 12.0))
	var truck_road_base: float = f._units[truck_road].get("terrain_speed", {}).get("Road", f._units[truck_road].speed * 1.35) * f.move_scale() * f.vehicle_move_scale(f._units[truck_road])
	var miner_road_base: float = f._units[miner_road].get("terrain_speed", {}).get("Road", f._units[miner_road].speed * 1.35) * f.move_scale() * f.vehicle_move_scale(f._units[miner_road])
	var dozer_road_base: float = f._units[dozer_road].get("terrain_speed", {}).get("Road", f._units[dozer_road].speed * 1.35) * f.move_scale() * f.vehicle_move_scale(f._units[dozer_road])

	f.submit_move(truck_road, Vector2(ox + 80.0, y_road))
	f.submit_move(miner_road, Vector2(ox + 80.0, y_road + 6.0))
	f.submit_move(dozer_road, Vector2(ox + 80.0, y_road + 12.0))
	for i in 10:
		f.step(0.2)

	var dx_truck_road: float = f._units[truck_road].position.x - ox
	var dx_miner_road: float = f._units[miner_road].position.x - ox
	var dx_dozer_road: float = f._units[dozer_road].position.x - ox
	check(is_equal_approx(dx_truck_road, truck_road_base * 1.5 * dt),
		"Cargo Truck moves at 1.5x on built road (%.3f vs %.3f)" % [dx_truck_road, truck_road_base * 1.5 * dt])
	check(is_equal_approx(dx_miner_road, miner_road_base * 1.5 * dt),
		"Miner moves at 1.5x on built road (%.3f vs %.3f)" % [dx_miner_road, miner_road_base * 1.5 * dt])
	check(is_equal_approx(dx_dozer_road, dozer_road_base * 1.5 * dt),
		"Bulldozer moves at 1.5x on built road (%.3f vs %.3f)" % [dx_dozer_road, dozer_road_base * 1.5 * dt])

func _test_road_cell_congestion_and_twin_lanes() -> void:
	var f := _new_forces()
	# Single lane at y = 350, parallel twin lane at y = 356 (separate 5 m cells).
	_build_road_line(Vector2(420, 350), Vector2(560, 350))
	_build_road_line(Vector2(420, 356), Vector2(560, 356))

	# Two trucks sharing the exact same 5 m road cell.
	var c1 := f.add_product("cargo_truck", Vector2(420, 350))
	var c2 := f.add_product("cargo_truck", Vector2(420, 350))
	# One truck on the parallel bypass lane.
	var solo := f.add_product("cargo_truck", Vector2(420, 356))

	f.submit_move(c1, Vector2(540, 350))
	f.submit_move(c2, Vector2(540, 350))
	f.submit_move(solo, Vector2(540, 356))

	# Sample before either truck can leave the shared road cell.
	f.step(0.02)
	var solo_dist: float = f._units[solo].position.x - 420.0
	for id in [c1,c2]:
		var distance: float = f._units[id].position.distance_to(Vector2(420,350))
		check(absf(distance-0.4*solo_dist) < 0.001,"Two trucks sharing a road cell move at 40%% of parallel lane speed (%.3f vs %.3f)" % [distance,solo_dist])
	for i in 15:
		f.step(0.2)
	var gap: float = f._units[c1].position.distance_to(f._units[c2].position)
	check(gap >= 0.9*f.unit_spacing_units() and f._units[c1].position.x > 420.0+solo_dist and f._units[c2].position.x > 420.0+solo_dist,
		"Trucks separate and continue along the road (gap %.2f)" % gap)

func _test_bay_congestion() -> void:
	var f := _new_forces()
	var p := Production.new()
	var e := Economy.new()
	e.gold = 2000.0
	e.working_age = 200.0
	e.stockpiles["steel"] = 100
	e.stockpiles["fuel"] = 500
	var src := p.add_building("steel_mill", Vector2(420, 350), true)
	var dst := p.add_building("vehicle_factory", Vector2(520, 350), true)
	var solo_src := p.add_building("steel_mill", Vector2(420, 410), true)
	f._world_buildings = p.buildings
	f.site_economies = {"": e}

	# Two trucks loading at the same bay vs one truck loading at a dedicated bay.
	var t1 := f.add_product("cargo_truck", Vector2(422, 350))
	var t2 := f.add_product("cargo_truck", Vector2(423, 350))
	var t_solo := f.add_product("cargo_truck", Vector2(422, 410))
	check(f.order_freight_trip(t1, "building:" + src, "building:" + dst, [{"good": "steel", "amount": 2}]) == "", "Crowded truck 1 trip accepted")
	check(f.order_freight_trip(t2, "building:" + src, "building:" + dst, [{"good": "steel", "amount": 2}]) == "", "Crowded truck 2 trip accepted")
	check(f.order_freight_trip(t_solo, "building:" + solo_src, "building:" + dst, [{"good": "steel", "amount": 2}]) == "", "Solo truck trip accepted")

	f.step(0.5)
	var crowded_rem: float = f._units[t1].freight_order.timer
	var solo_rem: float = f._units[t_solo].freight_order.timer
	check(crowded_rem > solo_rem,
		"Two trucks loading at the same bay share throughput and take longer (%.2f vs %.2f)" % [crowded_rem, solo_rem])

func _test_road_preferred_routing() -> void:
	var f := _new_forces()
	# Build an L-shaped road around a small dogleg; a truck should follow the road rather than cutting off-road.
	_build_road_line(Vector2(200, 100), Vector2(240, 100))
	_build_road_line(Vector2(240, 100), Vector2(240, 130))
	var truck := f.add_product("cargo_truck", Vector2(200, 100))
	check(f.submit_move(truck, Vector2(240, 130)), "Cargo Truck move accepted")
	var pts: PackedVector2Array = f._units[truck].route
	check(pts.size() >= 2, "Cargo Truck uses road-preferred waypoints (%d pts)" % pts.size())

func _test_pipes_block_and_roads_cross() -> void:
	var f := _new_forces()
	var oil := OilNetwork.new(42)
	oil.pipes.clear()
	# Build an east-west wall of pipe across x = 220..260 at y = 140.
	for x in range(183, 218):
		oil.pipes[Vector2i(x, 116)] = true
	OilNetwork.Field.sync_pipes(oil.pipes)
	var pipe_y := OilNetwork.centre(Vector2i(200, 116)).y
	var start := Vector2(240, pipe_y - 12.0)
	var goal := Vector2(240, pipe_y + 12.0)

	var blocked := f.field.route(start, goal, "technical")
	# The route must either go around the pipe line (not straight across) or avoid pipe cells.
	var crosses_pipe := false
	var prev := start
	for pt: Vector2 in blocked:
		var steps := maxi(1, ceili(prev.distance_to(pt) / (Battlefield.FINE * 0.4)))
		for i in steps + 1:
			var sample := prev.lerp(pt, float(i) / steps)
			if Battlefield.pipe_cells.has(Battlefield.fine_key(sample)):
				crosses_pipe = true
		prev = pt
	check(not blocked.is_empty() and not crosses_pipe, "Vehicles route around unroaded pipes without crossing them")

	# Build a road over one pipe piece at x = 200, y = 116: vehicles can now cross straight over it.
	Battlefield.road_cells[Vector2i(200 + Battlefield.FINE_BASE, 116)] = true
	var crossing_x := OilNetwork.centre(Vector2i(200, 116)).x
	var direct := f.field.route(Vector2(crossing_x, pipe_y - 12.0), Vector2(crossing_x, pipe_y + 12.0), "technical")
	check(direct.size() == 1 and direct[0].is_equal_approx(Vector2(crossing_x, pipe_y + 12.0)),
		"Vehicles cross straight over a pipe where a road is built over it")

func _test_player_planned_waypoints() -> void:
	var f := _new_forces()
	var truck := f.add_product("cargo_truck", Vector2(200, 100))
	check(f.submit_move(truck, Vector2(230, 100)), "First leg accepted")
	check(f.submit_waypoint(truck, Vector2(230, 130)), "Shift-queued waypoint leg accepted")
	var pts: PackedVector2Array = f._units[truck].route
	check(pts.size() == 2 and pts[0].is_equal_approx(Vector2(230, 100)) and pts[1].is_equal_approx(Vector2(230, 130)),
		"Queued waypoint chains onto the unit's route")

func _test_building_logistics_upgrade() -> void:
	var f := _new_forces()
	var p := Production.new()
	var e := Economy.new()
	e.gold = 1000.0
	e.working_age = 200.0
	e.stockpiles["steel"] = 10
	e.stockpiles["semiconductor_chips"] = 4
	e.stockpiles["fuel"] = 500
	var mill := p.add_building("steel_mill", Vector2(420, 350), true)
	var dst := p.add_building("vehicle_factory", Vector2(520, 350), true)
	var lc := p.add_building("logistics_center", Vector2(420, 410), true)
	f._world_buildings = p.buildings
	f.site_economies = {"": e}

	check(p.upgrade_logistics(mill, e), "Steel Mill upgrades to Level 2 (150g + 2 Steel)")
	check(is_equal_approx(e.gold, 850.0) and int(e.stockpiles["steel"]) == 8, "L2 upgrade deducts 150g and 2 Steel")
	p.step(20.0, null, e)
	check(Production.logistics_level(p.buildings[mill]) == 2 and Production.bay_capacity(p.buildings[mill]) == 2,
		"Steel Mill reaches Level 2 with 2 loading bays")
	check(is_equal_approx(Production.logistics_speed_scale(p.buildings[mill]), 1.25),
		"Level 2 building runs at 1.25x production speed")

	# Two trucks loading at the upgraded L2 Steel Mill do NOT suffer bay congestion vs 1 truck at L1.
	var t1 := f.add_product("cargo_truck", Vector2(422, 350))
	var t2 := f.add_product("cargo_truck", Vector2(423, 350))
	var t_l1 := f.add_product("cargo_truck", Vector2(422, 410))
	check(f.order_freight_trip(t1, "building:" + mill, "building:" + dst, [{"good": "steel", "amount": 2}]) == "", "L2 bay truck 1 accepted")
	check(f.order_freight_trip(t2, "building:" + mill, "building:" + dst, [{"good": "steel", "amount": 2}]) == "", "L2 bay truck 2 accepted")
	check(f.order_freight_trip(t_l1, "building:" + lc, "building:" + dst, [{"good": "steel", "amount": 2}]) == "", "L1 bay solo truck accepted")
	f.step(0.5)
	check(is_equal_approx(float(f._units[t1].freight_order.timer), float(f._units[t_l1].freight_order.timer)),
		"Two trucks at an upgraded L2 bay load at full uncrowded speed")

	# Level 3 upgrade (300g + 3 Steel + 2 Chips) -> 1.50x speed and 3 bays, then capped.
	check(p.upgrade_logistics(mill, e), "Steel Mill upgrades to Level 3 (300g + 3 Steel + 2 Chips)")
	p.step(30.0, null, e)
	check(Production.logistics_level(p.buildings[mill]) == 3 and Production.bay_capacity(p.buildings[mill]) == 3
		and is_equal_approx(Production.logistics_speed_scale(p.buildings[mill]), 1.5),
		"Level 3 building has 1.5x speed and 3 bays")
	check(p.logistics_upgrade_error(mill, e) != "", "Level 3 is maximum logistics level")

	# An upgrade is a queue item: it waits behind earlier units and holds up later ones.
	var vf := p.add_building("barracks", Vector2(380, 450), true)
	e.gold = 1000.0
	check(p.queue(vf, "infantry", e) and p.upgrade_logistics(vf, e) and p.queue(vf, "infantry", e),
		"Unit, upgrade, unit queue in order")
	check(p.logistics_upgrade_error(vf, e) == "Upgrade queued", "A second upgrade waits for the queued one")
	var first_unit: float = p.buildings[vf].queue[0].remaining
	p.step(first_unit, null, e)
	check(Production.logistics_level(p.buildings[vf]) == 1 and p.buildings[vf].queue[0].product == Production.UPGRADE,
		"Upgrade starts only after the unit ahead of it")
	var done := p.step(20.0, null, e)
	check(Production.logistics_level(p.buildings[vf]) == 2 and done.is_empty() and p.buildings[vf].queue.size() == 1,
		"Upgrade completes in its turn and the later unit has not finished")
	var steel_before := int(e.stockpiles["steel"])
	var gold_before := e.gold
	check(p.upgrade_logistics(vf, e) and p.cancel(vf, 1, e) and is_equal_approx(e.gold, gold_before)
		and int(e.stockpiles["steel"]) == steel_before and Production.logistics_level(p.buildings[vf]) == 2,
		"Cancelling a queued upgrade refunds its gold and Steel")

	# Verify +50% production speed on an actual queued item at L3 vs L1.
	var b_l1 := p.add_building("barracks", Vector2(300, 350), true)
	var b_l3 := p.add_building("barracks", Vector2(340, 350), true)
	p.buildings[b_l3]["logistics_level"] = 3
	p.queue(b_l1, "infantry", e)
	p.queue(b_l3, "infantry", e)
	var rem_before: float = p.buildings[b_l1].queue[0].remaining
	p.step(4.0, null, e)
	var worked_l1: float = rem_before - float(p.buildings[b_l1].queue[0].remaining)
	var worked_l3: float = rem_before - float(p.buildings[b_l3].queue[0].remaining)
	check(is_equal_approx(worked_l3, worked_l1 * 1.5),
		"Level 3 building advances its production queue 1.5x faster (%.2f vs %.2f)" % [worked_l3, worked_l1])

	# Verify traffic_status and production export/import state roundtrip.
	var saved := p.export_state()
	var p2 := Production.new()
	p2.import_state(saved)
	check(Production.logistics_level(p2.buildings[mill]) == 3 and Production.bay_capacity(p2.buildings[mill]) == 3,
		"Production export/import preserves per-building logistics_level")
	check(f.traffic_status(f._units[t1]) == "", "Uncrowded L2 bay reports no congestion status")
	var t_l1_b := f.add_product("cargo_truck", Vector2(423, 410))
	f.order_freight_trip(t_l1_b, "building:" + lc, "building:" + dst, [{"good": "steel", "amount": 2}])
	f.step(0.1)
	check(f.traffic_status(f._units[t_l1]).begins_with("bay busy"),
		"Crowded L1 bay reports bay busy traffic status")

func _initialize() -> void:
	_test_three_section_work()
	_test_factory_launch_and_half_output()
	_test_manual_haul_reservations()
	_test_road_and_offroad_speeds()
	_test_road_cell_congestion_and_twin_lanes()
	_test_bay_congestion()
	_test_road_preferred_routing()
	_test_pipes_block_and_roads_cross()
	_test_player_planned_waypoints()
	_test_building_logistics_upgrade()
	_test_planned_shuttles()
	if failures == 0:
		print("PASS: logistics road/offroad speeds, 5m cell & bay congestion, road routing, pipe blocking, waypoints & upgrades")
	quit(0 if failures == 0 else 1)

func _test_planned_shuttles() -> void:
	var f := _new_forces()
	f.hauling = false
	var p := Production.new()
	var at := _find_open_origin()+Vector2(10,10)
	var source := p.add_building("steel_mill",at,true)
	var dest := p.add_building("vehicle_factory",at+Vector2(70,0),true)
	f._world_buildings = p.buildings
	var sid := "building:"+source
	var did := "building:"+dest
	var id := f.add_product("cargo_truck",at)
	var truck: Dictionary = f._units[id]
	var manifest := [{"good":"steel","amount":4}]
	var via := at+Vector2(32,16)
	check(f.cargo_endpoints().any(func(ep): return ep.id == sid) and f.cargo_endpoints().any(func(ep): return ep.id == did),"Producer and consumer are player-selectable shuttle endpoints")
	check(f.order_freight_shuttle(id,sid,did,manifest,null,{"loading":"wrong"}) != "" and f.order_freight_shuttle(id,sid,did,[{"good":"bad","amount":1}]) != "","Malformed loading and cargo orders are rejected")
	p.buildings[source].output = 2
	check(f.order_freight_shuttle(id,sid,did,manifest,null,{"loading":"full","waypoints":[via]}) == "","A dedicated producer-to-consumer route is accepted")
	f._step_freight(Forces.Rail.cargo_handling_seconds())
	check(truck.freight.get("steel",0) == 2 and truck.freight_order.phase == "load" and truck.freight_order.has("waiting"),"Full load waits while retaining partially loaded goods")
	p.buildings[source].output = 2
	f._step_freight(0.1)
	check(truck.freight.steel == 4 and truck.destination == via and not truck.haul,"Full load departs toward its explicit waypoint and leaves automatic hauling")
	var route_state := truck.duplicate(true)
	var blocked := Battlefield.fine_key(via)
	f.field.structures[blocked] = "wall"
	var before: Vector2 = truck.position
	f.step(0.1)
	check(truck.position == before and truck.freight.steel == 4 and truck.freight_order.has("waiting"),"New obstruction stops the cached leg without losing cargo")
	f.field.structures.erase(blocked)
	for i in 25: f.step(0.1)
	check(not truck.freight_order.has("waiting") and truck.position != before,"A cleared route retries the same planned waypoint")
	var order: Dictionary = route_state.freight_order
	Forces._reverse_shuttle(order)
	check(order.waypoints == PackedVector2Array([via]) and order.manifest == null and not order.has("load_wait"),"Return route reverses and clears per-leg loading state")
	f.cancel_freight(id)
	truck.position = at
	truck.freight = {}
	p.buildings[source].output = 1
	f.order_freight_shuttle(id,sid,did,manifest,null,{"loading":"timeout","timeout":1.0})
	f._step_freight(Forces.Rail.cargo_handling_seconds())
	check(truck.freight_order.phase == "load" and is_zero_approx(float(truck.freight_order.load_wait)),"Timed loading starts its deadline after cargo handling")
	f._step_freight(1.01)
	check(truck.freight_order.phase == "move_unload" and truck.freight.steel == 1,"Timed loading departs with available goods at its deadline")
	f.cancel_freight(id)
	truck.position = at
	truck.freight = {}
	p.buildings[source].output = 1
	f.order_freight_shuttle(id,sid,did,manifest,null,{"loading":"available"})
	f._step_freight(Forces.Rail.cargo_handling_seconds())
	check(truck.freight_order.phase == "move_unload" and truck.freight.steel == 1,"Available loading departs with a partial load")
	truck.position = p.buildings[dest].position
	truck.destination = null
	truck.route = PackedVector2Array()
	truck.freight_order.phase = "unload"
	truck.freight_order.timer = 0.0
	p.buildings[dest].stores = {"steel":10}
	f._step_freight(0.1)
	check(truck.freight.steel == 1 and truck.freight_order.phase == "unload","Full consumer retains undelivered cargo on the truck")
	p.buildings[dest].stores.steel = 0
	f._step_freight(1.1)
	check(truck.freight.is_empty() and p.buildings[dest].stores.steel == 1 and truck.freight_order.source == did,"Consumer receives direct delivery and the shuttle repeats")
	f.cancel_freight(id)
	truck.position = at
	p.buildings[source].output = 10
	p.buildings[dest].stores.steel = 8
	f.order_freight_shuttle(id,sid,did,manifest,null,{"loading":"full"})
	f._step_freight(Forces.Rail.cargo_handling_seconds())
	check(truck.freight.get("steel",0) == 2 and truck.freight_order.phase == "move_unload","Full load caps its goal by destination storage to avoid an impossible wait")
	f.cancel_freight(id)
	var chip_source := p.add_building("chip_factory",at+Vector2(0,30),true)
	var foundry := p.add_building("munitions_foundry",at+Vector2(70,30),true)
	p.buildings[chip_source].output = 20
	truck.position = p.buildings[chip_source].position
	truck.freight = {"steel":9}
	f.order_freight_shuttle(id,"building:"+chip_source,"building:"+foundry,[{"good":"semiconductor_chips","amount":10}],null,{"loading":"full"})
	f._step_freight(Forces.Rail.cargo_handling_seconds())
	check(truck.freight.get("semiconductor_chips",0) == 5 and truck.freight_order.phase == "move_unload","Full loading accounts for other cargo already occupying capacity")

func _test_three_section_work() -> void:
	var at := _find_open_origin()
	for kind: String in ["road","trench","minefield"]:
		var f := _new_forces()
		var bank := Economy.new()
		bank.gold = 5000.0
		var start := Battlefield.fine_key(at)
		var builder := f.add_product("bulldozer",Battlefield.key_center(start)+Vector2(0,-8))
		var gold := bank.gold
		check(f.order_line(kind,builder,start,start+Vector2i(5,0),bank) == "","Six %s sections ordered normally" % kind)
		check(f.work_sites.size() == 6 and bank.gold < gold,"All six sections are reserved and paid on order")
		var paid := bank.gold
		f._units[builder].destination = null
		f._units[builder].route = PackedVector2Array()
		var remaining: Dictionary = {}
		for cell: Vector2i in f.work_sites: remaining[cell] = f.work_sites[cell].remaining
		f.step(0.1)
		var worked := 0
		for cell: Vector2i in f.work_sites:
			if f.work_sites[cell].remaining < remaining[cell]: worked += 1
		check(worked == 3,"One stopped builder advances exactly three %s sections per normal tick (%d)" % [kind,worked])
		check(bank.gold == paid,"Construction ticks do not change prepaid gold")
		Battlefield.road_cells.clear()
	var oil := OilNetwork.new(42)
	oil.sites.clear()
	var base := OilNetwork.cell(at)
	for i in 6: oil.sites[base+Vector2i(i,0)] = {"remaining":1.0,"attended":false}
	oil.step_construction(0.5,[OilNetwork.centre(base)] as Array[Vector2],Forces.WORK_REACH)
	check(oil.sites.values().filter(func(s): return s.attended).size() == 3,"Pipeline advances only three nearby sections")
	oil.step_construction(0.5,[OilNetwork.centre(base)] as Array[Vector2],Forces.WORK_REACH)
	check(oil.pipes.size() == 3 and oil.sites.size() == 3,"Only first pipeline batch completes at its normal duration")
	OilNetwork.Field.sync_pipes({})

func _test_factory_launch_and_half_output() -> void:
	var f := _new_forces()
	var e := Economy.new()
	f.set_drone_economy(e)
	var p := Production.new()
	p.hauled = true
	var factory := p.add_building("uav_factory",Vector2(300,300),true)
	p.set_uav_allocation(factory,"isr",{"small":10})
	p.set_uav_allocation(factory,"attack",{})
	p.step(11.9,null,e)
	check(Forces.Hauling.held(p.buildings[factory],"uas_small_isr") == 0,"Halved nominal 10/min output waits twelve seconds")
	p.step(0.1,null,e)
	check(Forces.Hauling.held(p.buildings[factory],"uas_small_isr") == 1,"Halved output manufactures exactly one UAV after twelve seconds")
	f.set_world_buildings(p.buildings)
	var operator := f.add_product("drone_infantry",Vector2(320,300))
	p.buildings[factory].build_remaining = 1.0
	check(f.launch_error(operator,"isr") != "","Incomplete factory cannot supply a UAV")
	p.buildings[factory].build_remaining = 0.0
	p.buildings[factory]["home_site_id"] = "other"
	check(f.launch_error(operator,"isr") != "","Another site's UAV output cannot be consumed")
	p.buildings[factory]["home_site_id"] = ""
	check(f.launch_error(operator,"isr") == "","Completed same-site factory unlocks launch without hauling")
	var drone := f.launch_drone(operator,"isr")
	check(drone != "" and Forces.Hauling.held(p.buildings[factory],"uas_small_isr") == 0 and e.stockpiles.uas_small_isr == 0,"Launch consumes exactly one eligible held UAV")
	if drone != "": f._land(f._units[drone],true)
	check(e.stockpiles.uas_small_isr == 1,"Recovered factory UAV returns to the site's shared stock")

func _test_manual_haul_reservations() -> void:
	var f := _new_forces()
	var e := Economy.new()
	e.stockpiles.steel = 10
	var p := Production.new()
	var dst := p.add_building("vehicle_factory",Vector2(300,300),true)
	var building: Dictionary = p.buildings[dst]
	var center := "site:home"
	var manual := {"freight_order":{"source":center,"dest":"building:"+dst,"phase":"move_load","manifest":[{"good":"steel","amount":10}]},"freight":{}}
	var jobs := Forces.Hauling._jobs(f,[building],[manual],e,Vector2(280,300),center,{})
	check(jobs.is_empty(),"Manual delivery reserves both center stock and factory shortfall against automatic duplicate jobs")
	manual.freight_order.phase = "move_unload"
	manual.freight = {"steel":10}
	jobs = Forces.Hauling._jobs(f,[building],[manual],e,Vector2(280,300),center,{})
	check(jobs.is_empty(),"Manual cargo already in transit still reserves the destination's free storage")
	manual.freight_order.dest = center
	jobs = Forces.Hauling._jobs(f,[building],[manual],e,Vector2(280,300),center,{})
	check(not jobs.is_empty(),"Cargo returning to the center does not reserve unrelated factory storage")

extends "res://tests/world_two_site_base.gd"

const Rail = preload("res://campaign/rail.gd")
const Economy = preload("res://campaign/economy.gd")
const Production = preload("res://campaign/production.gd")
const Forces = preload("res://campaign/forces.gd")
const Fuel = preload("res://campaign/fuel.gd")
const Data = preload("res://campaign/production_data.gd")

var rules_done := false
var world_done := false

func _snap(filename: String) -> void:
	if not "render" in OS.get_cmdline_user_args():
		return
	for i in 8:
		await process_frame
	await RenderingServer.frame_post_draw
	var ok := root.get_texture().get_image().save_png("res://planning/media/" + filename) == OK
	check(ok, "Rendered train screenshot saved: " + filename)

func _find_station_spot(p: Production, around: Vector2, axis: Vector2i, h_fn: Callable) -> Vector2:
	for r_step in range(0, 80, 4):
		for ang_i in 12:
			var ang := TAU * float(ang_i) / 12.0
			var cand := around + Vector2.from_angle(ang) * float(r_step)
			if p.placement_error("rail_station", cand, null, 200.0, axis, h_fn) == "":
				return cand
	return around

func _connect_stations_operational(r: Rail, st_a: String, st_b: String) -> float:
	var n_a: String = r.stations[st_a].node_b
	var n_b: String = r.stations[st_b].node_a
	var p0: Vector2 = r.nodes[n_a].position
	var p1: Vector2 = r.nodes[n_b].position
	var pts := PackedVector2Array([p0, p0.lerp(p1, 0.25), p0.lerp(p1, 0.5), p0.lerp(p1, 0.75), p1])
	var sec_id := r._new_section(n_a, n_b, pts, "operational", "blue", "blue_north", "", 0.0)
	return float(r.sections[sec_id].length_m)

func _rules() -> void:
	Map.configure(true)
	check(is_equal_approx(Rail.train_cost_gold(), 200.0) and Rail.train_cost_steel() == 20
		and is_equal_approx(Rail.train_seconds(), 30.0) and is_equal_approx(Rail.train_health(), 1000.0)
		and is_equal_approx(Rail.train_boxcars(), 20.0) and absf(Rail.train_speed_mps() - 81.6667) < 0.05
		and is_equal_approx(Rail.train_fuel_scale(), 5.0),
		"Workbook and built-in train constants match approved specs")

	var f := Forces.new()
	f.theatre = true
	var e_n := Economy.new()
	var e_s := Economy.new()
	e_n.gold = 1000.0
	e_n.stockpiles["steel"] = 40
	e_n.stockpiles["fuel"] = 100
	e_s.gold = 1000.0
	e_s.stockpiles["steel"] = 40
	f.site_economies = {"blue_north": e_n, "blue_south": e_s}
	f.site_fuel = {"blue_north": {"seconds": 0.0, "empty": false}, "blue_south": {"seconds": 0.0, "empty": false}}

	# Two operational stations ~3,500 m apart on flat synthetic coordinates.
	var buildings := {
		"ST1": {"id": "ST1", "kind": "rail_station", "position": Vector2(100, 100), "axis": Vector2i.DOWN, "side": "blue", "home_site_id": "blue_north", "hp": 800.0, "max_hp": 800.0, "armor": 0.0, "build_remaining": 10.0},
		"ST2": {"id": "ST2", "kind": "rail_station", "position": Vector2(100, 100 + 3500.0 / World.METRES_PER_UNIT), "axis": Vector2i.DOWN, "side": "blue", "home_site_id": "blue_south", "hp": 800.0, "max_hp": 800.0, "armor": 0.0, "build_remaining": 0.0},
	}
	f.set_world_buildings(buildings)
	f.rail.sync_stations(buildings)

	# Unfinished station rejects purchase; completed station debits 200g + 20 Steel once and enforces 1 queue slot.
	check(f.train_purchase_error("ST1", e_n) != "", "Unfinished station rejects train purchase")
	buildings["ST1"].build_remaining = 0.0
	f.rail.sync_stations(buildings)
	check(f.order_buy_train("ST1") == "", "Completed station starts train purchase cleanly")
	check(is_equal_approx(e_n.gold, 800.0) and int(e_n.stockpiles["steel"]) == 20, "Train purchase debits 200g and 20 Steel")
	check(f.order_buy_train("ST1") != "", "Only one train purchase per station at a time")

	# Complete 30s countdown -> spawns TR-01 with 1,000 HP and 20 cars.
	for i in 30:
		f._step_rail(1.0)
	check(f.rail.trains.size() == 1, "Train deploys after 30s when departure track is clear")
	var tid: String = f.rail.trains.keys()[0]
	var tr: Dictionary = f.rail.trains[tid]
	check(is_equal_approx(float(tr.hp), 1000.0) and is_equal_approx(Rail.train_free_boxcars(tr), 20.0), "Spawned train has 1,000 HP and 20 free cars")

	# Second purchase holds at 0s while TR-01 still occupies ST1's departure track.
	check(f.order_buy_train("ST1") == "", "Second train purchase queues after first deploys")
	for i in 32:
		f._step_rail(1.0)
	check(f.rail.trains.size() == 1 and f.rail.stations["ST1"].purchase_remaining >= 0.0, "Second train waits for clear departure track at ST1")

	# Passenger & freight shared capacity: damaged infantry squad (3/12) still occupies 2.0 cars; Chinook rejected.
	f.home_site_id = "blue_north"
	var inf_id := f.add_controlled_product("infantry", Vector2(102, 100))
	f._units[inf_id].hp = f._units[inf_id].max_hp * 0.25 # 3 surviving members -> still 2 boxcars!
	var air_id := f.add_controlled_product("chinook", Vector2(102, 100))
	check(f.train_board_error(air_id, tid) != "", "Aircraft rejected from boarding train")
	check(f.submit_board_train(inf_id, tid) == "" and tr.passengers.size() == 1 and not f._units.has(inf_id), "Infantry boards stopped train immediately at station")
	check(is_equal_approx(Rail.train_used_boxcars(tr), 2.0) and is_equal_approx(Rail.train_free_boxcars(tr), 18.0), "One damaged infantry group uses full 2.0 cars, leaving 18.0")
	check(Rail.train_max_addable(tr, "steel") == 36 and Rail.train_max_addable(tr, "gold") == 900, "Remaining 18 cars hold exact 36 Steel or 900 Gold")

	# Connect ST1 -> ST2 (~3500 m track minus 65 m station halves), load ST1 inventory, check 43s travel & 5x Technical Fuel & out-of-fuel stop/resume!
	_connect_stations_operational(f.rail, "ST1", "ST2")
	f.rail.stations["ST1"].inventory["steel"] = 36 # 18.0 cars -> plus 2.0 car infantry = exact 20.0 cars!
	f.rail.stations["ST1"].inventory["gold"] = 50
	check(f.order_train_trip(tid, "ST1", "ST2", [{"good": "steel", "amount": 40}, {"good": "gold", "amount": 50}]) == "", "Ordered ST1 -> ST2 shipment")

	# Before 10s load finishes, ST1 inventory stays intact.
	f._step_rail(5.0)
	check(int(f.rail.stations["ST1"].inventory.steel) == 36 and tr.freight.is_empty(), "No premature station debit before 10s load completes")
	f._step_rail(5.01)
	check(int(tr.freight.get("steel", 0)) == 36 and int(tr.freight.get("gold", 0)) == 0, "Loaded exact 36 Steel (18 cars) + 2 car infantry = 20.0 full, Gold excluded")
	check(int(f.rail.stations["ST1"].inventory.steel) == 0 and int(f.rail.stations["ST1"].inventory.gold) == 50, "Station ST1 debited once at end of 10s load")

	# Once TR-01 leaves ST1's departure track, the queued second train at ST1 spawns on the next step!
	f._step_rail(1.0)
	f._step_rail(0.1)
	check(f.site_fuel.blue_north.seconds > 5.4 and f.site_fuel.blue_north.seconds < 5.6, "Moving train burns 5x Technical Fuel on departure site (%.2f fuel-sec over 1.1s)" % f.site_fuel.blue_north.seconds)
	f._step_rail(0.6) # The slower train takes a little longer to clear the departure track.
	check(f.rail.trains.size() == 2, "Second train deploys once TR-01 clears ST1")

	# Run out of fuel at departure site -> halts in place retaining cargo/passengers/occupancy -> resumes when fuel returns!
	f.site_fuel["blue_north"].empty = true
	var paused_pos: Vector2 = tr.position
	f._step_rail(2.0)
	check(tr.position.is_equal_approx(paused_pos) and tr.order.get("out_of_fuel", false), "Out-of-fuel train stops in place retaining cargo, passengers and track occupation")
	f.site_fuel["blue_north"].empty = false
	var t_travel := 1.6 # Already moved before the out-of-fuel pause.
	for i in 600:
		f._step_rail(0.1)
		t_travel += 0.1
		if tr.order.get("phase", "") == "unload":
			break
	check(tr.order.get("phase", "") == "unload" and absf(t_travel - 43.0) < 2.0, "Train completes ~3,500 m trip in ~43 s (%.2f s) after Fuel resumes" % t_travel)

	# Complete 10s unload at ST2: credits Steel to ST2 and disembarks infantry with original home_site_id & low HP preserved!
	f._step_rail(5.0)
	check(int(f.rail.stations["ST2"].inventory.steel) == 0, "ST2 inventory stays empty until 10s unload completes")
	f._step_rail(5.01)
	check(int(f.rail.stations["ST2"].inventory.steel) == 36 and tr.freight.is_empty(), "ST2 inventory credited 36 Steel after 10s unload")
	check(tr.passengers.is_empty() and f._units.has(inf_id), "Infantry passenger disembarks beside destination station awaiting orders")
	check(f._units[inf_id].get("home_site_id", "") == "blue_north" and is_equal_approx(f._units[inf_id].hp, f._units[inf_id].max_hp * 0.25),
		"Disembarked infantry retains permanent blue_north home_site_id and previous HP")

	# Broken track derailment vs explicit Stop saving train!
	var sec_mid_id := ""
	for sid: String in f.rail.sections:
		if f.rail.sections[sid].station_id == "":
			sec_mid_id = sid
			break
	var tr2_id: String = f.rail.trains.keys()[1]
	var tr2: Dictionary = f.rail.trains[tr2_id]
	f.rail.stations["ST1"].inventory["gold"] = 50
	check(f.order_train_trip(tr2_id, "ST1", "ST2", []) == "", "TR-02 dispatched on return trip")
	f._step_rail(10.01) # Finish 10s load -> now moving along sec_mid_id
	f.damage_rail_section(sec_mid_id, 500.0)
	check(f.rail.sections[sec_mid_id].state == "destroyed", "Track section ahead/under TR-02 destroyed")
	f.stop_train(tr2_id)
	f._step_rail(1.0)
	check(f.rail.trains.has(tr2_id) and int(tr2.freight.get("gold", 0)) == 50, "Stopped train avoids derailment on broken track and preserves cargo")
	f.resume_train(tr2_id)
	f._step_rail(1.0)
	check(not f.rail.trains.has(tr2_id) and f.derailed_trains.has(tr2_id), "Moving train does not brake automatically and derails cleanly, losing train and cargo")

	# Hostile artillery/blast damage destroys live train and its cargo!
	f.rail.stations["ST2"].inventory["steel"] = 10
	check(f.order_train_pickup(tid, "ST2", []) == "", "TR-01 loads 10 Steel")
	f._step_rail(10.01)
	check(int(tr.freight.get("steel", 0)) == 10, "TR-01 loaded 10 Steel before enemy blast")
	f.damage_rail_in_blast(tr.position, 2.0, 1500.0)
	check(not f.rail.trains.has(tid) and int(f.rail.stations["ST2"].inventory.steel) == 0, "Blast destroying train loses cargo without duplication")
	rules_done = true

# Review regressions: track that splits a station's own rails, orders left on a boarding unit, enemy fire.
func _review_rules() -> void:
	var f := Forces.new()
	f.theatre = true
	var at := Map.site_anchor("blue_north")
	var length := 600.0 / World.METRES_PER_UNIT
	var buildings := {}
	for pair: Array in [["ST1", 0.0], ["ST2", length]]:
		buildings[pair[0]] = {"id": pair[0], "kind": "rail_station", "position": at + Vector2(0, pair[1]), "axis": Vector2i.DOWN, "side": "blue", "hp": 800.0, "max_hp": 800.0, "armor": 0.0, "build_remaining": 0.0}
	f.set_world_buildings(buildings)
	f.rail.sync_stations(buildings)
	_connect_stations_operational(f.rail, "ST1", "ST2")
	# New track joining the middle of either station's rails splits that section.
	for sid: String in ["ST1", "ST2"]:
		var mid: String = f.rail.stations[sid].section_ids[1]
		f.rail.split_section(mid, f.rail.stations[sid].position + Vector2(0, 3.0 / World.METRES_PER_UNIT))
	var tid := f.rail.spawn_train("ST1")
	var tr: Dictionary = f.rail.trains[tid]
	check(Rail.distance_to_section(f.rail.sections[tr.section_id], tr.position) < 0.01, "Train spawns on the section under the station centre after a split")
	var segs := f.rail.plan_train_route(tr, "ST2")
	var joined := not segs.is_empty()
	var end: Vector2 = tr.position
	for seg: Dictionary in segs:
		joined = joined and end.distance_to(seg.points[0]) < 0.01
		end = seg.points[-1]
	check(joined and end.distance_to(f.rail.stations["ST2"].position) < 0.01, "Route across split station rails is continuous and ends at the station centre")

	var id := f.add_product("infantry", tr.position)
	f._units[id].dug_in = true
	f._units[id]["suppress_at"] = tr.position + Vector2(5, 0)
	f._units[id]["work_queue"] = [Vector2i(1, 1)]
	check(f.submit_board_train(id, tid) == "" and f.unload_train_passengers(tid) == "", "Unit boards and unloads at the station")
	var u: Dictionary = f._units[id]
	check(not u.dug_in and not u.has("suppress_at") and not u.has("work_queue"), "Boarding drops dug-in state and old orders")

	f._remove_unit(id)
	var foe := f.add_enemy_product("bmp2", tr.position + Vector2(8, 0))
	check(foe != "", "Enemy BMP placed beside the train")
	for i in 100:
		f.step(0.1)
	# At a station the building itself blocks direct fire, so test the train on open track.
	tr.position = at + Vector2(0, length * 0.5)
	tr.station_id = ""
	f._enemies[foe].position = tr.position + Vector2(8, 0)
	for i in 100:
		f.step(0.1)
	check(not f.rail.trains.has(tid) or float(tr.hp) < float(tr.max_hp), "Enemy armour damages a Blue train on open track")
	f._enemies.erase(foe)

	# A junction laid on the line a train is using must not derail it.
	f.rail.trains.erase(tid)
	var second := f.rail.spawn_train("ST1")
	var runner: Dictionary = f.rail.trains[second]
	f.derailed_trains.clear()
	check(f.order_train_move(second, "ST2") == "", "Train ordered across the line")
	f._step_rail(0.5)
	var line := ""
	for sid: String in f.rail.sections:
		if f.rail.sections[sid].station_id == "":
			line = sid
	f.rail.split_section(runner.section_id, runner.position + Vector2(0, 2.0 / World.METRES_PER_UNIT))
	f.rail.split_section(line, at + Vector2(0, length * 0.5))
	check(f.rail.sections.has(runner.section_id), "Train stays on an existing section after a split")
	for i in 200:
		f._step_rail(0.1)
	check(f.rail.trains.has(second) and runner.order.is_empty() and runner.station_id == "ST2", "Moving train crosses newly split track and arrives")

# Stations at the given offsets (map units) from the blue north anchor, all operational.
func _yard(spots: Array) -> Forces:
	var f := Forces.new()
	f.theatre = true
	var at := Map.site_anchor("blue_north")
	var buildings := {}
	for i in spots.size():
		var id := "ST%d" % (i + 1)
		buildings[id] = {"id": id, "kind": "rail_station", "position": at + spots[i][0], "axis": spots[i][1], "side": "blue", "hp": 800.0, "max_hp": 800.0, "armor": 0.0, "build_remaining": 0.0}
	f.set_world_buildings(buildings)
	f.rail.sync_stations(buildings)
	return f

func _link(f: Forces, from_node: String, to_node: String) -> String:
	var points := PackedVector2Array([f.rail.nodes[from_node].position, f.rail.nodes[to_node].position])
	return f.rail._new_section(from_node, to_node, points, "operational", "blue", "", "", 0.0)

func _overlap(f: Forces) -> bool:
	for tid: String in f.rail.trains:
		var tr: Dictionary = f.rail.trains[tid]
		var keys: Array = [tr.section_id] + tr.reserved + tr.tail.map(func(entry): return entry[0])
		if f.rail.train_claiming(keys, tid) != "":
			return true
	return false

func _slice7_rules() -> void:
	Map.configure(true)
	var span := 600.0 / World.METRES_PER_UNIT
	var f := _yard([[Vector2.ZERO, Vector2i.DOWN], [Vector2(0, span), Vector2i.DOWN]])
	var line := _link(f, f.rail.stations.ST1.node_b, f.rail.stations.ST2.node_a)
	var tid := f.rail.spawn_train("ST1")
	var tr: Dictionary = f.rail.trains[tid]
	var north: Dictionary = f.rail.stations.ST1.inventory
	var south: Dictionary = f.rail.stations.ST2.inventory
	north.steel = 10
	south.gold = 100
	check(f.order_train_shuttle(tid, "ST1", "ST2", [{"good": "steel", "amount": 4}], [{"good": "gold", "amount": 50}]) == "", "Shuttle accepted")
	var visits := []
	for i in 2500:
		f._step_rail(0.1)
		var seen := "%s %d/%d" % [tr.station_id, int(north.gold), int(south.steel)]
		if tr.order.phase == "unload" and (visits.is_empty() or visits[-1] != seen):
			visits.append(seen)
		if int(north.gold) == 100 and int(south.steel) == 10:
			break
	check(int(south.steel) == 10 and int(north.steel) == 0 and int(north.gold) == 100 and int(south.gold) == 0,
		"Shuttle carries each direction's own load until both are moved, partial loads included (%s)" % str(visits))
	check(tr.order.get("auto", false), "Shuttle keeps running after the goods run out")
	f.order_train_shuttle(tid, "ST1", "ST2", [], null)
	south.fuel = 5
	var carried_home := false
	for i in 600:
		f._step_rail(0.1)
		carried_home = carried_home or (tr.order.get("dest", "") == "ST1" and not tr.freight.is_empty())
	check(not carried_home and int(south.fuel) == 5, "A return load of nothing carries nothing back")

	# Broken track: a waiting shuttle holds at the station and resumes when the line is whole.
	f.cancel_train(tid)
	f.order_train_move(tid, "ST1")
	for i in 100:
		f._step_rail(0.1)
	f.damage_rail_section(line, 500.0)
	north.steel = 2
	check(f.order_train_shuttle(tid, "ST1", "ST2", [], null) == "", "Shuttle accepted with the line broken")
	for i in 200:
		f._step_rail(0.1)
	check(f.rail.trains.has(tid) and tr.order.phase == "depart", "Shuttle waits for a connected track")
	f.rail.sections[line].state = "operational"
	f.rail.sections[line].hp = 200.0
	for i in 200:
		f._step_rail(0.1)
	check(int(south.steel) >= 2, "Shuttle resumes when the track is rebuilt")

	# Head-on on one line: neither train overlaps, derails or reverses.
	f.cancel_train(tid)
	f.order_train_move(tid, "ST1")
	for i in 100:
		f._step_rail(0.1)
	var other := f.rail.spawn_train("ST2")
	tr.section_id = line
	tr.station_id = ""
	tr.position = f.rail.sections[line].points[-1]
	var from_end: Array = f.rail.plan_train_route(tr, "ST2")
	check(not from_end.is_empty() and from_end[0].section_id == line, "A route from the end of a section still starts on it")
	tr.section_id = f.rail.station_center_section("ST1")
	tr.station_id = "ST1"
	tr.position = f.rail.stations.ST1.position
	check(f.order_train_move(tid, "ST2") == "" and f.order_train_move(other, "ST1") == "", "Opposing orders accepted")
	var clashed := false
	for i in 200:
		f._step_rail(0.1)
		clashed = clashed or _overlap(f)
	check(not clashed and f.rail.trains.size() == 2, "Opposing trains never claim the same track")
	check(tr.order.get("blocked", false) and tr.order.get("route_blocked", false) and f.rail.trains[other].order.get("route_blocked", false), "A mutual block reports Route blocked")
	# Repeating the order to a blocked train must not let it skip the check for the next section.
	for id: String in [tid, other]:
		f.order_train_move(id, "ST2" if id == tid else "ST1")
	for i in 50:
		f._step_rail(0.1)
		clashed = clashed or _overlap(f)
	check(not clashed and f.rail.trains[tid].section_id != f.rail.trains[other].section_id, "A reissued order still respects held track")
	f.cancel_train(tid)
	check(tr.reserved.is_empty(), "Cancel releases reservations")

	# A crossing: the first request goes through, the other waits clear of it, both arrive.
	var arm := 400.0 / World.METRES_PER_UNIT
	var x := _yard([[Vector2(0, -arm), Vector2i.DOWN], [Vector2(0, arm), Vector2i.DOWN], [Vector2(-arm, 0), Vector2i.RIGHT], [Vector2(arm, 0), Vector2i.RIGHT]])
	var hub := x.rail._new_node(Map.site_anchor("blue_north"), "")
	_link(x, x.rail.stations.ST1.node_b, hub)
	_link(x, hub, x.rail.stations.ST2.node_a)
	_link(x, x.rail.stations.ST3.node_b, hub)
	_link(x, hub, x.rail.stations.ST4.node_a)
	var first := x.rail.spawn_train("ST1")
	var second := x.rail.spawn_train("ST3")
	check(x.order_train_move(first, "ST2") == "" and x.order_train_move(second, "ST4") == "", "Crossing orders accepted")
	var waited := false
	var crossed_clash := false
	for i in 400:
		x._step_rail(0.1)
		crossed_clash = crossed_clash or _overlap(x)
		waited = waited or x.rail.trains[second].order.get("blocked", false) or x.rail.trains[first].order.get("blocked", false)
	check(waited and not crossed_clash, "One train waits at the crossing without overlapping")
	check(x.rail.trains[first].station_id == "ST2" and x.rail.trains[second].station_id == "ST4", "Both trains clear the crossing and arrive")

	# A destroyed station leaves its rails, and the train parked there can drive away.
	var lost := _yard([[Vector2.ZERO, Vector2i.DOWN], [Vector2(0, span), Vector2i.DOWN]])
	_link(lost, lost.rail.stations.ST1.node_b, lost.rail.stations.ST2.node_a)
	var parked := lost.rail.spawn_train("ST1")
	var kept: Dictionary = lost.route_buildings().duplicate()
	kept.erase("ST1")
	lost.set_world_buildings(kept)
	lost.rail.sync_stations(kept)
	check(lost.rail.sections.has(lost.rail.trains[parked].section_id) and lost.rail.trains[parked].station_id == "", "Lost station leaves ordinary track under the train")
	check(lost.unload_train_passengers(parked) != "", "No passengers to unload")
	check(lost.order_train_move(parked, "ST2") == "", "Stranded train can still be ordered away")
	for i in 150:
		lost._step_rail(0.1)
	check(lost.rail.trains[parked].station_id == "ST2", "Train leaves the lost station")

	# Passengers only leave at a station; both factions can shoot the other's train, also in a yard.
	var yard := _yard([[Vector2.ZERO, Vector2i.DOWN], [Vector2(0, span), Vector2i.DOWN]])
	var blue_train := yard.rail.spawn_train("ST1")
	var rider := yard.add_product("infantry", yard.rail.trains[blue_train].position)
	yard.submit_board_train(rider, blue_train)
	yard.rail.trains[blue_train].station_id = ""
	check(yard.unload_train_passengers(blue_train) != "", "Units cannot unload between stations")
	yard.rail.trains[blue_train].station_id = "ST1"
	check(yard._line_of_fire(yard.rail.trains[blue_train].position + Vector2(20, 0), yard.rail.trains[blue_train].position, blue_train), "A train in a station yard can be shot")
	var red_train := yard.rail.spawn_train("ST2")
	yard.rail.trains[red_train].side = "red"
	yard.rail.trains[red_train].station_id = ""
	yard.rail.trains[red_train].position += Vector2(60, 0)
	yard.add_product("bmp2", yard.rail.trains[red_train].position + Vector2(8, 0))
	for i in 100:
		yard.step(0.1)
	check(not yard.rail.trains.has(red_train) or float(yard.rail.trains[red_train].hp) < float(yard.rail.trains[red_train].max_hp), "Blue ground units fire on a Red train")

func _world_slice6() -> void:
	await open("blue_north", "fronts")
	var view = game.production_view
	var f: Forces = game.forces
	var north_econ: Economy = game.registry.records["blue_north"].economy
	var north_prod: Production = game.registry.records["blue_north"].production
	north_econ.gold = 3000.0
	north_econ.stockpiles["steel"] = 60
	north_econ.stockpiles["fuel"] = 50
	north_econ.stockpiles["advanced_munitions"] = 10

	var bn := Map.site_anchor("blue_north")
	var bs := Map.site_anchor("blue_south")
	var st1_pos := _find_station_spot(north_prod, bn + Vector2(-42.0, 48.0), Vector2i.DOWN, game.height_at)
	var st2_pos := _find_station_spot(north_prod, bn + Vector2(68.0, 96.0), Vector2i.RIGHT, game.height_at)
	var st1: String = north_prod.add_building("rail_station", st1_pos, true)
	var st2: String = north_prod.add_building("rail_station", st2_pos, true)
	north_prod.buildings[st2]["axis"] = Vector2i.RIGHT
	await step(0.1)

	# Connect stations cleanly via Rail.plan_route -> operational sections.
	var p_a := st1_pos + Vector2(0.0, Rail.STATION_TRACK_HALF_M / World.METRES_PER_UNIT)
	var p_b := st2_pos + Vector2(-Rail.STATION_TRACK_HALF_M / World.METRES_PER_UNIT, 0.0)
	var plan := f.rail.plan_route(p_a, p_b, game.height_at, game.all_buildings())
	check(plan.error == "", "Curved world track plans cleanly between stations: " + str(plan.error))
	var res := f.rail.build_route(plan, north_econ, "blue", "blue_north", true)
	check(res.error == "" and f.rail.connected_stations(st1, st2), "Stations connected over built curved track: err=%s len=%d" % [str(res.error), res.sections.size()])

	# Buy train via normal station HUD button!
	view.select(st1)
	game._sync_units(0.0)
	game._refresh()
	await process_frame
	check(view.drone_buttons.has("buy_train") and not view.drone_buttons["buy_train"].disabled, "Operational station HUD shows enabled Buy Train card")
	view.buy_train_at_station()
	check(float(f.rail.stations[st1].purchase_remaining) > 25.0, "Pressing Buy Train starts 30s purchase countdown")
	for i in 70:
		await step(0.5)
		if not f.rail.trains.is_empty():
			break
	check(f.rail.trains.size() == 1, "Train spawns cleanly in world after 30s purchase")
	var tid: String = f.rail.trains.keys()[0]
	var tr: Dictionary = f.rail.trains[tid]

	# Seed station inventory + board a ground unit via world click / submit_board_train -> render consist!
	f.rail.stations[st1].inventory["fuel"] = 5
	f.rail.stations[st1].inventory["steel"] = 4
	var bmp_id := f.add_controlled_product("bmp2", st1_pos + Vector2(-8.0, 2.0))
	f._units[bmp_id]["home_site_id"] = "blue_north"
	game.select_unit(bmp_id)
	game._sync_units(0.0)
	check(f.rail.trains.has(tid) and f.submit_board_train(bmp_id, tid) == "", "Ground combat group boards stopped train at st1")
	for i in 40:
		await step(0.2)
		if not tr.passengers.is_empty():
			break
	check(tr.passengers.size() == 1 and not f._units.has(bmp_id), "BMP-2 group finishes walking and boards train")

	# Pick train by normal world screen click and verify Train HUD layout!
	game.focus = World.to_metres(tr.position)
	game.altitude = 120.0
	game._update_camera()
	game._sync_units(0.0)
	var click_pt: Vector2 = game.camera.unproject_position(game.ground(tr.position, 2.2))
	game.select_unit("")
	view.select("")
	game._click_select(click_pt)
	game._sync_units(0.0)
	game._refresh()
	await process_frame
	check(view.train_selected() and view.selected_train == tid and view.mode() == "train", "Clicking 3D train selects train HUD mode")
	var vp := root.get_visible_rect().size
	var panel_rect: Rect2 = view.panel.get_global_rect()
	check(Rect2(Vector2.ZERO, vp).encloses(panel_rect) and panel_rect.end.x < game.hud.get_node("StockPanel").get_global_rect().position.x,
		"Train HUD fits viewport and clears StockPanel (%s vs Stock %s)" % [panel_rect, game.hud.get_node("StockPanel").get_global_rect()])

	# Verify 3D consist contains Loco + Flatcar (carrying BMP-2) + Tank + Boxcars when loaded!
	check(f.order_train_trip(tid, st1, st2, [{"good": "fuel", "amount": 5}, {"good": "steel", "amount": 4}]) == "", "Train trip ordered through world")
	for i in 50:
		await step(0.25)
		if tr.order.get("phase", "") == "move_unload":
			break
	check(tr.order.get("phase", "") == "move_unload", "Train completes 10s load with mixed Fuel + Steel + BMP-2 and moves out")
	await step(1.5) # Advance onto curved track cleanly!
	game.focus = World.to_metres(tr.position)
	game.altitude = 135.0
	game._update_camera()
	game._sync_units(0.0)
	game._refresh()
	check(game.rail_view.train_nodes.has(tid) and game.rail_view.train_nodes[tid].cars.size() == 4,
		"3D consist renders Loco + Flatcar(BMP-2) + TankCar + Boxcar (cars=%d)" % game.rail_view.train_nodes.get(tid, {}).get("cars", []).size())
	await _snap("rail-train-consist.png")

	# Save v67 mid-transit and verify round-trip + v66 refusal!
	var save_path := "user://test_train_save.dat"
	check(game.save_game(save_path), "World save v%d succeeds mid-shipment" % Save.VERSION)
	check(game.load_game(save_path), "World load restores live train, freight and passengers")
	tr = f.rail.trains[tid]
	check(tr.passengers.size() == 1 and int(tr.freight.get("steel", 0)) == 4 and int(tr.freight.get("fuel", 0)) == 5, "Loaded train state preserved identically on reload")
	var old_snap := Save.snapshot(game)
	old_snap["version"] = Save.VERSION - 1
	check(Save.restore(game, old_snap) != "", "Prior save version (%d) refused" % (Save.VERSION - 1))

	# Wait for arrival & 10s unload at st2!
	for i in 120:
		await step(0.5)
		if tr.get("order", {}).is_empty():
			break
	check(tr.get("order", {}).is_empty() and int(f.rail.stations[st2].inventory.fuel) == 5 and int(f.rail.stations[st2].inventory.steel) == 4
		and f._units.has(bmp_id), "Train completes shipment to ST2, credits Fuel + Steel and disembarks BMP-2 awaiting orders")

	# Shuttle from the train HUD, saved and restored mid-run.
	game.select_unit("")
	view.selected_train = tid
	view.train_source_id = "station:" + st2
	view.train_dest_id = "station:" + st1
	game._refresh()
	await process_frame
	view.train_controls["return"].pressed.emit()
	view.train_controls.shuttle.pressed.emit()
	check(tr.order.get("auto", false) and tr.order.get("return") != null, "Shuttle and Return buttons start a repeating route")
	await step(1.0)
	game._refresh()
	await process_frame
	check(view.detail.text.contains("Shuttle"), "Train HUD names the running shuttle: " + view.detail.text)
	var screen := root.get_visible_rect()
	check(screen.encloses(view.panel.get_global_rect()), "Train HUD with shuttle controls fits the viewport (%s)" % view.panel.get_global_rect())
	await _snap("rail-shuttle-hud.png")
	for i in 80:
		await step(0.25)
		if tr.order.phase == "move_unload":
			break
	var before: Dictionary = tr.duplicate(true)
	check(game.save_game(save_path) and game.load_game(save_path), "Save and load mid-shuttle")
	tr = f.rail.trains[tid]
	check(tr.order == before.order and tr.tail == before.tail and tr.reserved == before.reserved and tr.freight == before.freight,
		"Shuttle, held track and cargo restore without duplication")

	# Direct Center -> Train Cargo Truck delivery via world freight_at_screen / order_freight_trip.
	check(f.cancel_train(tid), "Stopped train for truck-to-train transfer")
	await step(0.5)
	var truck_id: String = ""
	for uid: String in f._units:
		if f._units[uid].get("cargo_truck", false) and f._units[uid].get("home_site_id", "") == "blue_north":
			truck_id = uid
			break
	if truck_id != "":
		# blue_north is an outpost holding only its own ammunition: treasury goods load at the rear hub's Center.
		north_econ = game.registry.records["blue_hub"].economy
		for uid: String in f._units:
			if f._units[uid].get("cargo_truck", false):
				f.set_hauling(uid, false)
		f._units[truck_id]["freight"] = {}
		f._units[truck_id].position = f.freight_endpoint("site:blue_hub").position+Vector2(0,-12) # Start at the hub: one leg, not two.
		var steel_before: int = 10
		north_econ.stockpiles["steel"] = steel_before
		tr = f.rail.trains[tid]
		tr["freight"] = {}
		check(f.order_freight_trip(truck_id, "site:blue_hub", "train:" + tid, [{"good": "steel", "amount": 4}]) == "",
			"Truck can be ordered directly from Center to Train")
		for i in 300:
			await step(0.5)
			if not f._units[truck_id].has("freight_order"):
				break
		check(int(tr.freight.get("steel", 0)) == 4 and int(north_econ.stockpiles.get("steel", 0)) == steel_before - 4,
			"Truck loads 4 Steel from the hub Logistics Center straight onto Train (train_freight=%s steel=%s)" % [str(tr.freight), str(north_econ.stockpiles.get("steel", 0))])

	game.queue_free()
	await process_frame
	world_done = true

func run() -> void:
	_rules()
	_review_rules()
	_slice7_rules()
	await _world_slice6()
	check(rules_done and world_done, "Both rule and world train suites completed without abort")
	if failures == 0:
		print("PASS: slice 6 trains, 20-car cargo/passengers, 30s purchase & travel, 5x departure fuel, derailment/stop, 3D consist, HUD and save %d" % Save.VERSION)
	else:
		printerr("FAIL COUNT: %d" % failures)
	quit(0 if failures == 0 else 1)

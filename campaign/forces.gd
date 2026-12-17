extends "res://campaign/forces_maneuver.gd"

# Forces, part 2: logistics. Rail orders and damage, oil pipes, Cargo Truck freight, trains, and trade through the
# Export Hub. The units, combat and step loop it builds on are in forces_core.gd and forces_maneuver.gd.

signal freight_waiting(id: String, message: String)

const SHUTTLE_TIMEOUT := 15.0
const FREIGHT_RETRY := 1.0

func unit_economy(unit: Dictionary, fallback = null):
	return site_economies.get(unit.get("home_site_id",""),fallback)

func _drone_supply_site(unit: Dictionary) -> String:
	var home := String(unit.get("home_site_id",""))
	if unit.get("variant","") != "drone_infantry" or not (Map.fronts or Map.ridge_pass):
		return home
	var side := "red" if _enemies.has(unit.id) else "blue"
	var nearest := INF
	for id: String in site_productions:
		if not Map.in_territory(id,unit.position): continue
		if site_productions[id].side != side and not id.begins_with(side+"_") \
				and not _own_buildings(unit).values().any(func(b): return b.get("home_site_id","") == id):
			continue
		var distance: float = unit.position.distance_squared_to(Map.site_anchor(id))
		if distance < nearest:
			home = id
			nearest = distance
	return home

func _local_drone_only(unit: Dictionary, site: String) -> bool:
	return unit.get("variant","") == "drone_infantry" and site_productions.has(site) and site_productions[site].outpost

func _drone_sources(unit: Dictionary, site: String) -> Array[Dictionary]:
	var sources: Array[Dictionary] = []
	var side := "red" if _enemies.has(unit.id) else "blue"
	for building: Dictionary in _own_buildings(unit).values():
		if building.get("side","blue") == side and building.get("home_site_id","") == site \
				and float(building.get("hp",0.0)) > 0.0 and float(building.get("build_remaining",0.0)) <= 0.000001:
			if building.kind == "uav_factory" or (unit.get("variant","") == "drone_infantry" and building.has("local_freight")):
				sources.append(building)
	return sources

func _drone_stock_source(unit: Dictionary, good: String) -> Dictionary:
	var site := _drone_supply_site(unit)
	if not _local_drone_only(unit,site):
		var bank = _bank(unit,_enemies.has(unit.id))
		if bank != null and int(bank.stockpiles.get(good,0)) > 0: return {}
	for source: Dictionary in _drone_sources(unit,site):
		if _drone_source_stock(source,good) > 0: return source
	return {}

func drone_stock_count(unit: Dictionary, good: String) -> int:
	var site := _drone_supply_site(unit)
	var bank = _bank(unit,_enemies.has(unit.id))
	var total := int(bank.stockpiles.get(good,0)) if bank != null and not _local_drone_only(unit,site) else 0
	for source: Dictionary in _drone_sources(unit,site):
		total += _drone_source_stock(source,good)
	return total

func _drone_stock_available(unit: Dictionary, good: String) -> bool:
	if _bank(unit,_enemies.has(unit.id)) == null and not _local_drone_only(unit,_drone_supply_site(unit)):
		return true
	return drone_stock_count(unit,good) > 0

func _drone_source_stock(source: Dictionary, good: String) -> int:
	return int(source.local_freight.get(good,0)) if source.has("local_freight") else Hauling.held(source,good)

func _take_drone_stock(unit: Dictionary, good: String, source: Dictionary) -> bool:
	if source.is_empty():
		return not _local_drone_only(unit,_drone_supply_site(unit)) and super._take_drone_stock(unit,good,source)
	if _drone_source_stock(source,good) <= 0: return false
	if source.has("local_freight"): source.local_freight[good] -= 1
	else: Hauling.add_held(source,good,-1)
	return true

func _refund_drone_stock(unit: Dictionary, good: String, source: Dictionary) -> void:
	if source.is_empty(): super._refund_drone_stock(unit,good,source)
	elif source.has("local_freight"): source.local_freight[good] = int(source.local_freight.get(good,0))+1
	else: Hauling.add_held(source,good,1)

func _recover_drone_stock(drone: Dictionary, squad: Dictionary) -> void:
	var site := _drone_supply_site(squad)
	if not _local_drone_only(squad,site):
		super._recover_drone_stock(drone,squad)
		return
	var sources := _drone_sources(squad,site)
	var depot: Dictionary = {}
	for source: Dictionary in sources:
		depot = source
		if source.has("local_freight"): break
	if not depot.is_empty(): _refund_drone_stock(squad,String(drone.drone_stock),depot)

func order_rail_route(id: String, plan: Dictionary, fallback_economy = null, queued := false) -> String:
	var unit: Dictionary = controlled_units().get(id,{})
	if unit.is_empty() or not unit.get("builder",false):
		return "Select a Bulldozer to build rail"
	var bank = unit_economy(unit,fallback_economy)
	var res := rail.build_route(plan,bank,controlled_side,unit.get("home_site_id",""))
	if res.error != "":
		return res.error
	var created: Array = res.sections
	if created.is_empty():
		return "No track sections planned"
	var busy: bool = queued and (unit.has("rail_site") or not unit.get("rail_queue",[]).is_empty())
	if not busy:
		unit.erase("pipe_queue")
		_send_to_rail_section(unit,created[0])
		unit["rail_site"] = created[0]
		unit["rail_queue"] = created.slice(1)
	else:
		unit["rail_queue"] = unit.get("rail_queue",[])+created
	return ""

func order_rebuild_rail(id: String, section_id: String, fallback_economy = null) -> String:
	var unit: Dictionary = controlled_units().get(id,{})
	if unit.is_empty() or not unit.get("builder",false):
		return "Select a Bulldozer to rebuild track"
	var bank = site_economies.get(unit.get("home_site_id",""),fallback_economy)
	var err := rail.start_rebuild(section_id,bank,unit.get("home_site_id",""))
	if err != "":
		return err
	unit.erase("pipe_queue")
	_send_to_rail_section(unit,section_id)
	unit["rail_site"] = section_id
	unit["rail_queue"] = []
	return ""

# Pipeline (user, 2026-11-26): the route is paid on placement and a Bulldozer builds it. Clicks that extend a route
# join the end of that Bulldozer's queue; laying over unbuilt sections costs nothing and sends it back to them.
var pipe_network = null # The player's oil network, set by the world each tick.

func order_pipeline(id: String, network, sections: Array, bank, faction := "") -> String:
	var roster: Dictionary = controlled_units() if faction == "" else (_enemies if faction == "red" else _units)
	var unit: Dictionary = roster.get(id,{})
	if unit.is_empty() or not unit.get("builder",false):
		return "Select a Bulldozer to build pipeline"
	if faction != "" and (pipe_network == null or network != pipe_network):
		return "This commander's pipeline network is not active"
	var error: String = network.build(sections,bank)
	if error != "":
		return error
	if faction == "": pipe_network = network
	var wanted: Array = sections.filter(func(at): return network.sites.has(at))
	if wanted.is_empty():
		return ""
	if not unit.has("pipe_queue"):
		if faction == "":
			submit_stop(id)
		else:
			unit.destination = null
			unit.route = PackedVector2Array()
			for key: String in ["build_project","work_queue","work_cell","work_queue_error","rail_site","rail_queue","boarding","freight_order","disengage"]: unit.erase(key)
	var queue: Array = unit.get("pipe_queue",[]).duplicate()
	for at: Vector2i in wanted:
		if not queue.has(at): queue.append(at)
	unit["pipe_queue"] = queue
	return ""

func _step_pipes(delta: float) -> void:
	if pipe_network == null:
		return
	var builders: Array = (_units.values()+_enemies.values()).filter(func(u): return u.get("builder",false) and float(u.get("hp",0.0)) > 0.0)
	var standing: Array[Vector2] = []
	for unit: Dictionary in builders:
		if unit.destination == null and (controlled_units().has(unit.id) or unit.has("pipe_queue")): standing.append(unit.position)
	pipe_network.step_construction(delta,standing,WORK_REACH)
	for unit: Dictionary in builders:
		if not unit.has("pipe_queue"):
			continue
		var queue: Array = unit.pipe_queue.filter(func(at): return pipe_network.sites.has(at))
		if queue.is_empty():
			unit.erase("pipe_queue")
			continue
		unit["pipe_queue"] = queue
		var point: Vector2 = pipe_network.centre(queue[0])
		if unit.destination != null or unit.position.distance_to(point) <= WORK_REACH:
			continue
		var moved := _assign_route(unit,point)
		for k in 8:
			if moved: break
			var spot := point+Vector2.from_angle(TAU*k/8.0)*WORK_REACH*0.6
			moved = _passable(spot,"technical") and _assign_route(unit,spot)
		if not moved:
			queue.pop_front() # No way there; laying the route again retries it.

func damage_rail_section(section_id: String, amount: float) -> bool:
	return rail.damage_section(section_id,amount)

func damage_rail_in_blast(at: Vector2, blast_radius: float, base_damage: float) -> void:
	for sid: String in rail.sections.keys():
		var sec: Dictionary = rail.sections[sid]
		if sec.state != "operational" or sec.station_id != "":
			continue
		var d: float = Rail.distance_to_section(sec,at)
		if d <= blast_radius:
			var falloff := 1.0-(1.0-HE_EDGE)*minf(1.0,d/maxf(blast_radius,0.001))
			rail.damage_section(sid,base_damage*falloff)
	for tid: String in rail.trains.keys():
		var tr: Dictionary = rail.trains[tid]
		var d: float = tr.position.distance_to(at)
		if d <= blast_radius:
			var falloff := 1.0-(1.0-HE_EDGE)*minf(1.0,d/maxf(blast_radius,0.001))
			rail.damage_train(tid,base_damage*falloff)

func _step_rail(delta: float) -> void:
	rail.sync_stations(route_buildings())
	rail.step_construction(delta,_rail_builders())
	for unit: Dictionary in _units.values()+_enemies.values():
		if not unit.get("builder",false):
			continue
		var sid: String = unit.get("rail_site","")
		if sid != "" and (not rail.sections.has(sid) or rail.sections[sid].state != "site"):
			unit.erase("rail_site")
		if not unit.has("rail_site"):
			var q: Array = unit.get("rail_queue",[])
			while not q.is_empty() and (not rail.sections.has(q[0]) or rail.sections[q[0]].state != "site"):
				q.pop_front()
			if q.is_empty():
				unit.erase("rail_queue")
			else:
				var next_id: String = q.pop_front()
				unit["rail_queue"] = q
				if _send_to_rail_section(unit,next_id):
					unit["rail_site"] = next_id
	_step_pipes(delta)
	_step_freight(delta)
	_step_trains(delta)

func _site_economy_ref(site_id: String, side := ""):
	if site_id != "" and site_economies.has(site_id):
		return site_economies[site_id]
	var who := controlled_side if side == "" else side
	return red_drone_economy if who == "red" else drone_economy

func _endpoint_label(kind: String, id: String, site_id: String) -> String:
	if kind == "station" and route_buildings().get(id,{}).get("export_hub",false):
		return "%sExport Hub" % ("North " if site_id.ends_with("north") else ("South " if site_id.ends_with("south") else ""))
	if kind == "station":
		var prefix := "North" if site_id.ends_with("north") else ("South" if site_id.ends_with("south") else "Field")
		return "%s Station %s" % [prefix, id.get_slice("-", id.get_slice_count("-") - 1)]
	if site_id.ends_with("north"):
		return "North Base"
	if site_id.ends_with("south"):
		return "South Base"
	return "Main Base" if site_id == "" else site_id.capitalize()

func freight_endpoints(side := "") -> Array[Dictionary]:
	var who := controlled_side if side == "" else side
	var out: Array[Dictionary] = []
	var buildings := route_buildings(who)
	var site_ids := site_economies.keys()
	site_ids.sort()
	if site_ids.is_empty():
		site_ids.append(home_site_id)
	for site_id: String in site_ids:
		var econ = _site_economy_ref(site_id, who)
		if econ == null:
			continue
		var bid_keys := buildings.keys()
		bid_keys.sort()
		for bid: String in bid_keys:
			var b: Dictionary = buildings[bid]
			if b.get("kind","") == "logistics_center" and b.get("side","blue") == who \
				and float(b.get("hp",0.0)) > 0.0 and float(b.get("build_remaining",0.0)) <= 0.000001 \
				and (site_id == "" or b.get("home_site_id","") == site_id):
				var depot := {"id": "site:" + site_id, "kind": "site", "site_id": site_id, "building_id": bid,
					"label": _endpoint_label("site", site_id, site_id), "position": b.position, "rect": _footprint(b)}
				if b.has("local_freight"):
					depot["local_freight"] = b.local_freight
					depot.label = site_id.replace("_"," ").capitalize()+" Outpost"
				out.append(depot)
				break
	var station_ids := rail.stations.keys()
	station_ids.sort()
	for bid: String in station_ids:
		var st: Dictionary = rail.stations[bid]
		var b: Dictionary = buildings.get(bid, {})
		if b.is_empty() or b.get("side","blue") != who or float(b.get("hp",0.0)) <= 0.0 \
			or float(b.get("build_remaining",0.0)) > 0.000001:
			continue
		var site_id := String(st.get("site_id", b.get("home_site_id", "")))
		out.append({
			"id": "station:" + bid,
			"kind": "station",
			"site_id": site_id,
			"building_id": bid,
			"label": _endpoint_label("station", bid, site_id),
			"position": b.position,
			"rect": _footprint(b),
		})
	var train_ids := rail.trains.keys()
	train_ids.sort()
	for tid: String in train_ids:
		var tr: Dictionary = rail.trains[tid]
		if String(tr.get("side","blue")) != who or train_is_moving(tr):
			continue
		var t_ep := _train_endpoint(tid, who)
		if not t_ep.is_empty():
			out.append(t_ep)
	return out

# The cargo panel also offers producers and consumers; automatic hauling still iterates depots only.
func cargo_endpoints(side := "") -> Array[Dictionary]:
	var out := freight_endpoints(side)
	for bid: String in route_buildings(side):
		var b: Dictionary = route_buildings(side)[bid]
		if Hauling.PRODUCERS.has(b.kind) or b.kind in ["embassy","uav_factory","basic_munitions_facility"] or not Hauling.materials(b.kind).is_empty():
			var ep := _building_endpoint(bid,side)
			if not ep.is_empty(): out.append(ep)
	return out

func _train_endpoint(train_id: String, side := "") -> Dictionary:
	var who := controlled_side if side == "" else side
	var tr: Dictionary = rail.trains.get(train_id,{})
	if tr.is_empty() or String(tr.get("side","blue")) != who:
		return {}
	return {
		"id": "train:" + train_id,
		"kind": "train",
		"site_id": String(tr.get("site_id", "")),
		"train_id": train_id,
		"label": "Train " + train_id,
		"position": tr.position,
		"rect": Rect2(tr.position - Vector2(6.0, 6.0), Vector2(12.0, 12.0)),
	}

# "building:<id>" endpoints are the factories and producers hauling trucks visit.
func _building_endpoint(building_id: String, side := "") -> Dictionary:
	var who := controlled_side if side == "" else side
	var b: Dictionary = route_buildings(who).get(building_id,{})
	if b.is_empty() or b.get("side","blue") != who or float(b.get("hp",0.0)) <= 0.0 or float(b.get("build_remaining",0.0)) > 0.000001:
		return {}
	return {"id":"building:"+building_id,"kind":"building","site_id":b.get("home_site_id",""),"building_id":building_id,
		"label":"%s %s" % [ProductionData.BUILDINGS[b.kind].name,building_id],"position":b.position,"rect":_footprint(b)}

# The producer, Embassy or UAV Factory whose footprint is at `point`, for a hand-ordered pickup; {} for none.
func pickup_building_at(point: Vector2, side := "") -> Dictionary:
	for building: Dictionary in route_buildings(side).values():
		if (Hauling.PRODUCERS.has(building.kind) or building.kind in ["embassy","uav_factory","basic_munitions_facility"]) and _footprint(building).grow(2.0).has_point(point):
			var ep := _building_endpoint(building.id,side)
			if not ep.is_empty(): return ep
	return {}

func ammo_cache_at(point: Vector2) -> Dictionary:
	for building: Dictionary in route_buildings(controlled_side).values():
		if building.kind == "ammo_cache" and _footprint(building).grow(2.0).has_point(point):
			if not _building_endpoint(building.id).is_empty(): return building
	return {}

func freight_endpoint(endpoint_id: String, side := "") -> Dictionary:
	if endpoint_id.begins_with("building:"):
		return _building_endpoint(endpoint_id.trim_prefix("building:"),side)
	if endpoint_id.begins_with("train:"):
		return _train_endpoint(endpoint_id.trim_prefix("train:"),side)
	for ep: Dictionary in freight_endpoints(side):
		if ep.id == endpoint_id:
			return ep
	return {}

static func _rect_distance(rect: Rect2, at: Vector2) -> float:
	if rect.size == Vector2.ZERO:
		return rect.position.distance_to(at)
	var clamped := Vector2(clampf(at.x, rect.position.x, rect.end.x), clampf(at.y, rect.position.y, rect.end.y))
	return clamped.distance_to(at)

func freight_endpoint_at(point: Vector2, radius := 12.0, side := "") -> Dictionary:
	var best := {}
	var best_d := radius
	for ep: Dictionary in freight_endpoints(side):
		var d := _rect_distance(ep.rect, point)
		if d <= best_d:
			best_d = d
			best = ep
	return best

func endpoint_inventory(endpoint_id: String, side := "") -> Dictionary:
	var inv := Rail.default_inventory()
	var ep := freight_endpoint(endpoint_id, side)
	if ep.is_empty():
		return inv
	if ep.kind == "building":
		return Hauling.collectable(route_buildings(side).get(ep.building_id,{}))
	if ep.kind == "station":
		var st: Dictionary = rail.stations.get(ep.building_id, {})
		var stored: Dictionary = st.get("inventory", {})
		for good: String in Rail.CARGO_GOODS:
			inv[good] = maxi(0, int(stored.get(good, 0)))
		return inv
	if ep.kind == "train":
		var tr: Dictionary = rail.trains.get(ep.train_id, {})
		var stored_t: Dictionary = tr.get("freight", {})
		for good: String in Rail.CARGO_GOODS:
			inv[good] = maxi(0, int(stored_t.get(good, 0)))
		return inv
	if ep.has("local_freight"):
		inv.merge(ep.local_freight,true)
		return inv
	var econ = _site_economy_ref(ep.site_id, side)
	if econ == null:
		return inv
	inv["gold"] = maxi(0, floori(econ.gold + 0.00001))
	for good: String in Rail.CARGO_GOODS:
		if good != "gold":
			inv[good] = maxi(0, int(econ.stockpiles.get(good, 0)))
	return inv

func _take_from_endpoint(ep: Dictionary, side: String, good: String, amount: int) -> int:
	if amount <= 0 or ep.is_empty():
		return 0
	if ep.kind == "building": # A producer's output, or goods held at a UAV Factory or Embassy.
		var b: Dictionary = route_buildings(side).get(ep.building_id,{})
		if b.is_empty():
			return 0
		var taken := mini(amount,int(Hauling.collectable(b).get(good,0)))
		if taken <= 0:
			return 0
		if Hauling.PRODUCERS.has(b.kind):
			b["output"] = Hauling.output(b)-taken
		else:
			Hauling.add_held(b,good,-taken)
		return taken
	if ep.kind == "station":
		if not rail.stations.has(ep.building_id):
			return 0
		var st: Dictionary = rail.stations[ep.building_id]
		if not st.has("inventory"):
			st["inventory"] = Rail.default_inventory()
		var have := maxi(0, int(st.inventory.get(good, 0)))
		var take := mini(amount, have)
		if take > 0:
			st.inventory[good] = have - take
			rail.revision += 1
		return take
	if ep.kind == "train":
		if not rail.trains.has(ep.train_id) or train_is_moving(rail.trains[ep.train_id]):
			return 0
		var tr: Dictionary = rail.trains[ep.train_id]
		var tr_f := Rail.clean_freight(tr.get("freight", {}))
		var have_t := maxi(0, int(tr_f.get(good, 0)))
		var take_t := mini(amount, have_t)
		if take_t > 0:
			tr_f[good] = have_t - take_t
			tr["freight"] = Rail.clean_freight(tr_f)
			rail.revision += 1
		return take_t
	if ep.has("local_freight"):
		var have := int(ep.local_freight.get(good,0))
		var take := mini(amount,have)
		if take > 0:
			ep.local_freight[good] = have-take
		return take
	var econ = _site_economy_ref(ep.site_id, side)
	if econ == null:
		return 0
	if good == "gold":
		var have := maxi(0, floori(econ.gold + 0.00001))
		var take := mini(amount, have)
		if take > 0 and econ.spend(float(take)):
			return take
		return 0
	var have_s := maxi(0, int(econ.stockpiles.get(good, 0)))
	var take_s := mini(amount, have_s)
	if take_s > 0 and econ.spend_stockpile({good: take_s}):
		return take_s
	return 0

func _endpoint_room(ep: Dictionary, side: String, good: String) -> int:
	if ep.is_empty(): return 0
	if ep.kind == "building":
		var b: Dictionary = route_buildings(side).get(ep.building_id,{})
		if b.get("kind","") == "embassy": return 1000000
		return maxi(0,Hauling.target_cap(good)-Hauling.stored(b,good)) if good in Hauling.materials(b.get("kind","")) else 0
	if ep.kind == "train":
		return Rail.train_max_addable(rail.trains.get(ep.train_id,{}),good)
	return 1000000

func _give_to_endpoint(ep: Dictionary, side: String, good: String, amount: int) -> int:
	amount = mini(amount,_endpoint_room(ep,side,good))
	if amount <= 0 or ep.is_empty():
		return 0
	if ep.kind == "building": # A factory's own store, or the Embassy's export goods.
		var b: Dictionary = route_buildings(side).get(ep.building_id,{})
		if b.get("kind","") == "embassy":
			Hauling.add_held(b,good,amount)
		elif not b.is_empty():
			Hauling.add_store(b,good,amount)
		return amount
	if ep.kind == "station":
		if not rail.stations.has(ep.building_id):
			return 0
		var st: Dictionary = rail.stations[ep.building_id]
		if not st.has("inventory"):
			st["inventory"] = Rail.default_inventory()
		st.inventory[good] = int(st.inventory.get(good, 0)) + amount
		rail.revision += 1
		return amount
	if ep.has("local_freight"):
		ep.local_freight[good] = int(ep.local_freight.get(good,0))+amount
		return amount
	var econ = _site_economy_ref(ep.site_id, side)
	if econ == null:
		return 0
	if good == "gold":
		econ.gold += float(amount)
	else:
		econ.stockpiles[good] = int(econ.stockpiles.get(good, 0)) + amount
	return amount

func _within_endpoint(unit: Dictionary, ep: Dictionary) -> bool:
	return _rect_distance(ep.rect, unit.position) <= Rail.CARGO_HANDOFF_MARGIN

func _send_to_freight_endpoint(unit: Dictionary, ep: Dictionary) -> bool:
	if _within_endpoint(unit, ep):
		unit.route = PackedVector2Array()
		unit.destination = null
		return true
	var rect: Rect2 = ep.rect
	var target: Vector2 = ep.position
	if rect.size != Vector2.ZERO:
		var pos: Vector2 = unit.position
		var edge := Vector2(clampf(pos.x, rect.position.x, rect.end.x), clampf(pos.y, rect.position.y, rect.end.y))
		var away: Vector2 = pos - edge
		var dir: Vector2 = away.normalized() if away.length_squared() > 0.0001 else (pos - rect.get_center()).normalized()
		if dir == Vector2.ZERO:
			dir = Vector2.RIGHT
		var candidate: Vector2 = edge + dir * 4.5
		if _in_bounds(candidate) and _passable(candidate, "technical"):
			target = candidate
	if _assign_route(unit, target):
		return true
	for k in 12:
		var candidate: Vector2 = ep.position + Vector2.from_angle(TAU * float(k) / 12.0) * (maxf(rect.size.x, rect.size.y) * 0.5 + 4.5)
		if _in_bounds(candidate) and _passable(candidate, "technical") and _assign_route(unit, candidate):
			return true
	return _assign_route(unit, ep.position)

func _begin_freight_order(unit: Dictionary, side: String, action: String, source_id: String, dest_id: String, manifest: Array) -> String:
	var invalid := _freight_manifest_error(manifest)
	if invalid != "": return invalid
	if unit.is_empty() or not unit.get("cargo_truck",false):
		return "Select a Cargo Truck"
	if not unit.get("cargo",[]).is_empty():
		return "Unload the infantry first"
	var first_id := dest_id if action == "deliver" else source_id
	var first_ep := freight_endpoint(first_id, side)
	if first_ep.is_empty():
		return "Target depot is not operational"
	if first_ep.kind == "train" and train_is_moving(rail.trains[first_ep.train_id]):
		return "Train must be stopped to transfer cargo"
	if action == "trip":
		if source_id == dest_id:
			return "Pick two different depots"
		if freight_endpoint(dest_id, side).is_empty():
			return "Destination depot is not operational"
	if action == "deliver" and Rail.clean_freight(unit.get("freight", {})).is_empty():
		return "Truck has no cargo to deliver"
	unit.erase("arrive_facing")
	unit.erase("focus")
	unit.erase("suppress_at")
	if not _send_to_freight_endpoint(unit, first_ep):
		return "No route to %s" % first_ep.label
	var arrived := _within_endpoint(unit, first_ep) and unit.destination == null
	var phase := ("unload" if arrived else "move_unload") if action == "deliver" else ("load" if arrived else "move_load")
	unit["freight_order"] = {
		"action": action,
		"phase": phase,
		"source": source_id,
		"dest": dest_id,
		"manifest": Rail.normalize_manifest(manifest),
		"timer": Rail.cargo_handling_seconds() if (phase == "load" or phase == "unload") else 0.0,
	}
	return ""

# A player's order takes the truck off automatic hauling until it is switched back on.
func _manual_freight(unit: Dictionary, action: String, source_id: String, dest_id: String, manifest: Array) -> String:
	var error := _begin_freight_order(unit, controlled_side, action, source_id, dest_id, manifest)
	if error == "":
		unit["haul"] = false
	return error

func set_hauling(id: String, on: bool) -> bool:
	if not controlled_units().get(id,{}).get("cargo_truck",false):
		return false
	submit_stop(id)
	if on:
		controlled_units()[id].erase("haul")
	return true

func order_freight_pickup(id: String, source_id: String, manifest: Array = []) -> String:
	var unit: Dictionary = controlled_units().get(id, {})
	return _manual_freight(unit, "pickup", source_id, "", manifest)

func order_freight_deliver(id: String, dest_id: String) -> String:
	var unit: Dictionary = controlled_units().get(id, {})
	return _manual_freight(unit, "deliver", "", dest_id, [])

func order_freight_trip(id: String, source_id: String, dest_id: String, manifest: Array = []) -> String:
	var unit: Dictionary = controlled_units().get(id, {})
	return _manual_freight(unit, "trip", source_id, dest_id, manifest)

func cancel_freight(id: String) -> bool:
	return submit_stop(id)

func _abort_freight(unit: Dictionary) -> void:
	unit.erase("freight_order")
	unit.route = PackedVector2Array()
	unit.destination = null

func _load_truck_from_endpoint(unit: Dictionary, ep: Dictionary, side: String, order: Dictionary) -> void:
	if order.get("manifest", []) == null:
		return # This direction of a shuttle carries nothing.
	var freight := Rail.clean_freight(unit.get("freight", {}))
	var manifest := Rail.normalize_manifest(order.get("manifest", []))
	var lines: Array = manifest
	if lines.is_empty():
		lines = []
		for good: String in Rail.CARGO_GOODS:
			lines.append({"good": good, "amount": 999999})
	for item: Dictionary in lines:
		var good: String = item.good
		var want := int(item.amount)
		var fit := Rail.max_addable(freight, good)
		var take := _take_from_endpoint(ep, side, good, mini(want, fit))
		if take > 0:
			freight[good] = int(freight.get(good, 0)) + take
	unit["freight"] = Rail.clean_freight(freight)

func _unload_truck_to_endpoint(unit: Dictionary, ep: Dictionary, side: String) -> void:
	var freight := Rail.clean_freight(unit.get("freight", {}))
	if ep.kind == "train":
		var tr: Dictionary = rail.trains.get(ep.train_id, {})
		if tr.is_empty() or train_is_moving(tr):
			return
		var tr_freight := Rail.clean_freight(tr.get("freight", {}))
		for good: String in Rail.CARGO_GOODS:
			var qty := int(freight.get(good, 0))
			if qty <= 0:
				continue
			tr["freight"] = Rail.clean_freight(tr_freight)
			var fit := Rail.train_max_addable(tr, good)
			var give := mini(qty, fit)
			if give > 0:
				tr_freight[good] = int(tr_freight.get(good, 0)) + give
				freight[good] = qty - give
		tr["freight"] = Rail.clean_freight(tr_freight)
		rail.revision += 1
		unit["freight"] = Rail.clean_freight(freight)
		return
	for good: String in Rail.CARGO_GOODS:
		var qty := int(freight.get(good, 0))
		if qty > 0:
			freight[good] = qty-_give_to_endpoint(ep, side, good, qty)
	unit["freight"] = Rail.clean_freight(freight)

# Export Hubs (playtest item 19). The world supplies each site's trade book so hauling can see its export orders.
var trade_books := {} # site id (or "") -> Diplomacy

func trade_book(site: String):
	return trade_books.get(site,trade_books.get(""))

func export_hub(side: String, site: String) -> Dictionary:
	for building: Dictionary in route_buildings(side).values():
		if building.get("export_hub",false) and building.get("side","blue") == side and (site == "" or building.get("home_site_id","") == site):
			return building
	return {}

# Train trade (playtest item 12): the friendly station of `site` joined by track to its Export Hub, or "".
func rail_link(side: String, site: String) -> String:
	var hub := export_hub(side,site)
	if hub.is_empty() or not rail.stations.has(hub.id): return ""
	var buildings := route_buildings(side)
	var ids := buildings.keys()
	ids.sort()
	for id: String in ids:
		var b: Dictionary = buildings[id]
		if b.kind != "rail_station" or b.get("export_hub",false) or b.get("side","blue") != side or (site != "" and b.get("home_site_id","") != site): continue
		if float(b.get("build_remaining",0.0)) > 0.000001 or float(b.get("hp",0.0)) <= 0.0: continue
		if rail.connected_stations(id,hub.id): return id
	return ""

# Idle trains of each trading site carry Train-mode exports from the station to the hub, bring imports in from the
# hub, and otherwise come back from the hub to the station.
func _dispatch_trade_trains() -> void:
	for site: String in trade_books:
		var book = trade_books[site]
		if book == null or book.side != controlled_side: continue
		var hub := export_hub(book.side,book.home_site_id)
		var link := rail_link(book.side,book.home_site_id)
		if hub.is_empty() or link == "": continue
		var ids := rail.trains.keys()
		ids.sort()
		for tid: String in ids:
			var tr: Dictionary = rail.trains[tid]
			if tr.get("side","blue") != book.side or not tr.get("order",{}).is_empty() or (book.home_site_id != "" and tr.get("site_id","") != book.home_site_id): continue
			if _send_export_train(book,tid,tr,link,hub.id) or _send_import_train(book,tid,link,hub.id): continue
			if tr.get("station_id","") == hub.id: order_train_move(tid,link)

func _send_export_train(book, tid: String, tr: Dictionary, link: String, hub: String) -> bool:
	for order: Dictionary in book.orders:
		if not order.get("train",false): continue
		var claimed := 0 # Already promised to trains still on their way to load.
		for other: Dictionary in rail.trains.values():
			var ord: Dictionary = other.get("order",{})
			if ord.get("export","") == order.id and String(ord.get("phase","")) in ["move_load","load"]:
				claimed += int(ord.manifest[0].amount)
		var amount := mini(int(order.get("staged",0))-claimed,Rail.train_max_addable(tr,order.resource))
		if amount <= 0 or order_train_trip(tid,link,hub,[{"good":order.resource,"amount":amount}]) != "": continue
		tr.order["export"] = order.id
		tr.order["trade_site"] = book.home_site_id
		return true
	return false

func _send_import_train(book, tid: String, link: String, hub: String) -> bool:
	if book.rail_imports.is_empty() or rail.trains.values().any(func(t): return t.get("order",{}).has("import") and String(t.order.get("phase","")) in ["move_load","load"]):
		return false
	var held: Dictionary = rail.stations[hub].inventory
	var manifest := []
	for good: String in book.rail_imports:
		var amount := mini(int(book.rail_imports[good]),int(held.get(good,0)))
		if amount > 0: manifest.append({"good":good,"amount":amount})
	if manifest.is_empty() or order_train_trip(tid,hub,link,manifest) != "": return false
	rail.trains[tid].order["import"] = true
	rail.trains[tid].order["trade_site"] = book.home_site_id
	return true

func aboard_train(unit_id: String) -> bool:
	return rail.trains.values().any(func(t): return t.get("passengers",[]).any(func(p): return p.get("id","") == unit_id))

# What an export truck may still load; 0 once its order is cancelled or filled by others.
func _export_room(unit: Dictionary) -> int:
	var book = trade_book(unit.get("home_site_id",""))
	var entry: Dictionary = {} if book == null else book.hub_order(unit.freight_order.export)
	return 0 if entry.is_empty() else book.hub_waiting(entry)

func _refresh_traffic_counts() -> void:
	super._refresh_traffic_counts()
	for pair: Array in [["blue", _units], ["red", _enemies]]:
		var side: String = pair[0]
		var roster: Dictionary = pair[1]
		for unit: Dictionary in roster.values():
			if float(unit.get("hp", 0.0)) <= 0.0 or not unit.get("cargo_truck", false) or not unit.has("freight_order"):
				continue
			var order: Dictionary = unit.freight_order
			var phase := String(order.get("phase", ""))
			if phase not in ["move_load", "load", "move_unload", "unload"]:
				continue
			var target_id := String(order.get("source", "") if phase in ["move_load", "load"] else order.get("dest", ""))
			if target_id == "":
				continue
			if phase in ["load", "unload"]:
				_bay_busy_counts[target_id] = int(_bay_busy_counts.get(target_id, 0)) + 1
				_bay_queue_counts[target_id] = int(_bay_queue_counts.get(target_id, 0)) + 1
			else:
				var ep := freight_endpoint(target_id, side)
				if not ep.is_empty() and unit.position.distance_to(ep.position) <= BAY_QUEUE_RADIUS:
					_bay_queue_counts[target_id] = int(_bay_queue_counts.get(target_id, 0)) + 1

func _near_bay(unit: Dictionary, target_id: String, point: Vector2) -> bool:
	if target_id == "":
		return false
	var side := "red" if _enemies.has(unit.id) else "blue"
	var ep := freight_endpoint(target_id, side)
	return not ep.is_empty() and point.distance_to(ep.position) <= BAY_QUEUE_RADIUS

func _bay_capacity(target_id: String, side := "") -> int:
	if target_id.begins_with("building:"):
		var b: Dictionary = route_buildings(side).get(target_id.trim_prefix("building:"), {})
		return maxi(1, int(b.get("logistics_level", 1)))
	if target_id.begins_with("site:"):
		var site_id := target_id.trim_prefix("site:")
		for b: Dictionary in route_buildings(side).values():
			if b.get("kind", "") == "logistics_center" and b.get("home_site_id", "") == site_id:
				return maxi(1, int(b.get("logistics_level", 1)))
	return BAY_CAPACITY

func _step_freight(delta: float) -> void:
	if delta <= 0.0:
		return
	for id: String in haul_blocked.keys():
		haul_blocked[id] -= delta
		if haul_blocked[id] <= 0.0:
			haul_blocked.erase(id)
	_haul_wait -= delta
	if hauling and _haul_wait <= 0.0:
		_haul_wait = Hauling.PERIOD
		Hauling.assign(self,controlled_side,controlled_units(),haul_blocked)
		_dispatch_trade_trains()
	for pair: Array in [["blue", _units], ["red", _enemies]]:
		var side: String = pair[0]
		var roster: Dictionary = pair[1]
		for unit: Dictionary in roster.values():
			if not unit.get("cargo_truck", false) or not unit.has("freight_order"):
				continue
			unit["freight"] = Rail.clean_freight(unit.get("freight", {}))
			var order: Dictionary = unit.freight_order
			if float(order.get("route_retry",0.0)) > 0.0:
				order.route_retry = maxf(0.0,float(order.route_retry)-delta)
				continue
			var phase := String(order.get("phase", ""))
			if phase == "move_load" or phase == "load":
				var ep := freight_endpoint(String(order.get("source", "")), side)
				if ep.is_empty():
					_freight_route_failed(unit,"Pickup unavailable")
					continue
				if phase == "move_load":
					if _within_endpoint(unit, ep):
						if unit.destination == null:
							order.phase = "load"
							order.timer = Rail.cargo_handling_seconds()
					elif unit.destination == null:
						if not _send_to_freight_endpoint(unit, ep):
							_freight_route_failed(unit,"Pickup unreachable")
						else: order.erase("waiting")
				else:
					if unit.destination != null or not _within_endpoint(unit, ep):
						order.phase = "move_load"
						order.timer = 0.0
						if unit.destination == null and not _send_to_freight_endpoint(unit, ep):
							_freight_route_failed(unit,"Pickup unreachable")
						continue
					var bay_id := String(order.get("source", ""))
					var bay_scale := minf(1.0, float(_bay_capacity(bay_id,side)) / float(maxi(1, int(_bay_busy_counts.get(bay_id, 1)))))
					var handling_left := float(order.get("timer",0.0))/bay_scale
					order.timer = maxf(0.0, float(order.get("timer", 0.0)) - delta * bay_scale)
					if float(order.timer) <= 0.000001:
						if order.has("export"):
							var room := _export_room(unit)
							if room <= 0:
								_abort_freight(unit)
								continue
							order.manifest = [{"good":order.manifest[0].good,"amount":mini(int(order.manifest[0].amount),room)}]
						if order.get("auto",false):
							if not _load_shuttle(unit,ep,side,order,maxf(0.0,delta-handling_left)): continue
						else: _load_truck_from_endpoint(unit, ep, side, order)
						if order.has("export"):
							var loaded := int(unit.freight.get(order.manifest[0].good,0))
							if loaded <= 0:
								_abort_freight(unit)
								continue
							var book = trade_book(unit.get("home_site_id",""))
							if book != null: book.export_loaded(order.export,unit.id,loaded)
						var dest_id := String(order.get("dest", ""))
						if String(order.get("action", "")) == "trip" and dest_id != "":
							var dest_ep := freight_endpoint(dest_id, side)
							order.phase = "move_unload"
							order.timer = 0.0
							if order.get("auto",false) and _shuttle_waypoint_pending(unit): continue
							if dest_ep.is_empty() or not _send_to_freight_endpoint(unit, dest_ep):
								_freight_route_failed(unit,"Destination unreachable")
						else:
							unit.erase("freight_order")
			elif phase == "move_unload" or phase == "unload":
				var dest_ep := freight_endpoint(String(order.get("dest", "")), side)
				if dest_ep.is_empty():
					_freight_route_failed(unit,"Destination unavailable")
					continue
				if phase == "move_unload":
					if order.get("auto",false) and _shuttle_waypoint_pending(unit): continue
					if _within_endpoint(unit, dest_ep):
						if unit.destination == null:
							if unit.freight.is_empty():
								if order.get("auto", false):
									_reverse_shuttle(order)
								else:
									unit.erase("freight_order")
							else:
								order.phase = "unload"
								order.timer = Rail.cargo_handling_seconds()
					elif unit.destination == null:
						if not _send_to_freight_endpoint(unit, dest_ep):
							_freight_route_failed(unit,"Destination unreachable")
						else: order.erase("waiting")
				else:
					if unit.destination != null or not _within_endpoint(unit, dest_ep):
						order.phase = "move_unload"
						order.timer = 0.0
						if unit.destination == null and not _send_to_freight_endpoint(unit, dest_ep):
							_freight_route_failed(unit,"Destination unreachable")
						continue
					if unit.freight.is_empty():
						if order.get("auto", false):
							_reverse_shuttle(order)
						else:
							unit.erase("freight_order")
						continue
					var bay_id := String(order.get("dest", ""))
					var bay_scale := minf(1.0, float(_bay_capacity(bay_id,side)) / float(maxi(1, int(_bay_busy_counts.get(bay_id, 1)))))
					order.timer = maxf(0.0, float(order.get("timer", 0.0)) - delta * bay_scale)
					if float(order.timer) <= 0.000001:
						var book = trade_book(unit.get("home_site_id","")) if order.has("export") else null
						if book != null and not book.hub_order(order.export).is_empty() and order.get("stage",false):
							_unload_truck_to_endpoint(unit, dest_ep, side) # A Train-mode export waits at the station.
							book.export_staged(order.export,unit.id)
						elif book != null and not book.hub_order(order.export).is_empty():
							book.export_arrived(order.export,unit.id,_site_economy_ref(unit.get("home_site_id",""),side))
							unit["freight"] = {} # Sold.
						else:
							_unload_truck_to_endpoint(unit, dest_ep, side)
						if not unit.freight.is_empty():
							_freight_wait(unit,"Destination full; cargo retained")
							order.timer = FREIGHT_RETRY
							continue
						if order.get("auto", false):
							_reverse_shuttle(order)
						else:
							unit.erase("freight_order")
			else:
				unit.erase("freight_order")

func train_purchase_error(station_id: String, fallback_economy = null) -> String:
	var st: Dictionary = rail.stations.get(station_id, {})
	if st.is_empty():
		return "Select a completed Rail Station"
	var bank = _site_economy_ref(String(st.get("site_id", "")), String(st.get("side", controlled_side)))
	if bank == null:
		bank = fallback_economy
	return rail.purchase_train_error(station_id, bank, route_buildings())

func order_buy_train(station_id: String, fallback_economy = null) -> String:
	var st: Dictionary = rail.stations.get(station_id, {})
	if st.is_empty():
		return "Select a completed Rail Station"
	var bank = _site_economy_ref(String(st.get("site_id", "")), String(st.get("side", controlled_side)))
	if bank == null:
		bank = fallback_economy
	return rail.start_purchase_train(station_id, bank, route_buildings(), String(st.get("site_id", "")))

func train_is_moving(tr: Dictionary) -> bool:
	var ord: Dictionary = tr.get("order", {})
	if ord.is_empty() or ord.get("stopped", false) or ord.get("out_of_fuel", false) or ord.get("blocked", false):
		return false
	return String(ord.get("phase", "")) in ["move", "move_load", "move_unload"]

func train_board_error(unit_id: String, train_id: String) -> String:
	var roster := _roster_of(unit_id)
	var unit: Dictionary = roster.get(unit_id, {})
	var tr: Dictionary = rail.trains.get(train_id, {})
	if unit.is_empty() or tr.is_empty():
		return "No unit or train"
	var side := "red" if roster == _enemies else "blue"
	if String(tr.get("side", "blue")) != side:
		return "Cannot board an enemy train"
	if String(tr.get("station_id", "")) == "" or train_is_moving(tr):
		return "Train must be stopped at a station to board"
	if unit.get("aircraft", false) or unit.get("drone_role", "") != "" or not unit.get("drones", {}).is_empty():
		return "Aircraft and flying drones cannot board a train"
	if unit.get("structure", false):
		return "Structures cannot board a train"
	if Rail.train_free_boxcars(tr) + Rail.CARGO_EPS < Rail.PASSENGER_BOXCARS:
		return "Train full (%.1f/%.0f cars)" % [Rail.train_used_boxcars(tr), Rail.train_boxcars()]
	return ""

func _embed_in_train(unit_id: String, train_id: String) -> void:
	var roster := _roster_of(unit_id)
	if not roster.has(unit_id) or not rail.trains.has(train_id):
		return
	var tr: Dictionary = rail.trains[train_id]
	var unit: Dictionary = roster[unit_id].duplicate(true)
	# Passengers arrive awaiting orders: nothing from before boarding carries over.
	for key in ["focus","suppress_at","work_queue","work_queue_error","work_cell","rail_queue","rail_site","pipe_queue","freight_order","boarding_train","arrive_facing","flank_leg","boarding","returning","breach_task","disengage","attack_move","halt_s"]:
		unit.erase(key)
	unit.breach_cell = null
	unit.sabotage_cell = null
	unit.dug_in = false
	unit.dig_remaining = 0.0
	unit.destination = null
	unit.route = PackedVector2Array()
	tr.passengers.append(unit)
	roster.erase(unit_id)
	rail.revision += 1
	_update_cover()
	_update_observations()

func submit_board_train(unit_id: String, train_id: String) -> String:
	var err := train_board_error(unit_id, train_id)
	if err != "":
		return err
	var roster := _roster_of(unit_id)
	var unit: Dictionary = roster[unit_id]
	var tr: Dictionary = rail.trains[train_id]
	if unit.position.distance_to(tr.position) <= Rail.CARGO_HANDOFF_MARGIN:
		_embed_in_train(unit_id, train_id)
		return ""
	var ok := _assign_route(unit, tr.position) if roster == _enemies else submit_move(unit_id, tr.position)
	if not ok:
		return "No route to train"
	unit["boarding_train"] = train_id
	return ""

func _unload_train_list(passengers: Array, at: Vector2, side: String) -> void:
	if passengers.is_empty():
		return
	var roster: Dictionary = _enemies if side == "red" else _units
	_place_cargo(passengers, at, 1.0, roster)

func unload_train_passengers(train_id: String) -> String:
	var tr: Dictionary = rail.trains.get(train_id, {})
	if tr.is_empty():
		return "No train"
	if tr.get("passengers", []).is_empty():
		return "No passengers aboard"
	if train_is_moving(tr):
		return "Stop the train before unloading units"
	if String(tr.get("station_id", "")) == "":
		return "Units unload at a Rail Station"
	var list: Array = tr.passengers.duplicate(true)
	tr.passengers = []
	_unload_train_list(list, tr.position, String(tr.get("side", "blue")))
	rail.revision += 1
	return ""

func _train_departure_site(tr: Dictionary) -> String:
	var sid := String(tr.get("station_id", ""))
	if sid != "" and rail.stations.has(sid):
		return String(rail.stations[sid].get("site_id", tr.get("site_id", "")))
	return String(tr.get("departure_site_id", tr.get("site_id", "")))

func _begin_train_order(train_id: String, action: String, source_station: String, dest_station: String, manifest: Array) -> String:
	var tr: Dictionary = rail.trains.get(train_id, {})
	if tr.is_empty():
		return "No train"
	var side := String(tr.get("side", "blue"))
	var first_station := dest_station if action in ["deliver", "move"] else source_station
	if not rail.stations.has(first_station):
		return "Destination station missing"
	if String(rail.stations[first_station].get("side", "blue")) != side:
		return "Choose a friendly Rail Station"
	if action == "trip":
		if source_station == dest_station:
			return "Pick two different stations"
		if not rail.stations.has(dest_station) or String(rail.stations[dest_station].get("side", "blue")) != side:
			return "Destination station missing"
	if action == "deliver" and Rail.clean_freight(tr.get("freight", {})).is_empty() and tr.get("passengers", []).is_empty():
		return "Train has no cargo or units to deliver"
	var at_first: bool = String(tr.get("station_id", "")) == first_station and Vector2(tr.position).distance_to(rail.stations[first_station].position) * World.METRES_PER_UNIT < 2.0
	var segs: Array = [] if at_first else rail.plan_train_route(tr, first_station)
	if not at_first and segs.is_empty():
		return "No connected operational track to station"
	tr["departure_site_id"] = _train_departure_site(tr)
	var phase := action
	if action == "move":
		phase = "move"
	elif action == "deliver":
		phase = "unload" if at_first else "move_unload"
	else:
		phase = "load" if at_first else "move_load"
	tr["order"] = {
		"action": action,
		"phase": phase,
		"source": source_station,
		"dest": dest_station,
		"manifest": Rail.normalize_manifest(manifest),
		"timer": Rail.cargo_handling_seconds() if (phase == "load" or phase == "unload") else 0.0,
		"segments": segs,
		"seg_idx": 0,
		"arc_m": 0.0,
		"stopped": false,
		"blocked": false,
		"out_of_fuel": false,
	}
	tr["reserved"] = []
	tr["wait"] = 0
	rail.revision += 1
	return ""

func order_train_move(train_id: String, dest_station_id: String) -> String:
	return _begin_train_order(train_id, "move", "", dest_station_id, [])

func order_train_pickup(train_id: String, station_id: String, manifest: Array = []) -> String:
	return _begin_train_order(train_id, "pickup", station_id, "", manifest)

func order_train_deliver(train_id: String, dest_station_id: String) -> String:
	return _begin_train_order(train_id, "deliver", "", dest_station_id, [])

func order_train_trip(train_id: String, source_station_id: String, dest_station_id: String, manifest: Array = []) -> String:
	return _begin_train_order(train_id, "trip", source_station_id, dest_station_id, manifest)

# A repeating trip: load `outbound` at the source, unload, load `inbound` at the destination, and back.
# An empty list loads everything available; null loads nothing.
func order_train_shuttle(train_id: String, source_station_id: String, dest_station_id: String, outbound: Array = [], inbound: Variant = null) -> String:
	var error := _begin_train_order(train_id, "trip", source_station_id, dest_station_id, outbound)
	if error == "":
		var order: Dictionary = rail.trains[train_id].order
		order["auto"] = true
		order["return"] = null if inbound == null else Rail.normalize_manifest(inbound)
	return error

static func _freight_manifest_error(manifest: Variant) -> String:
	if not manifest is Array: return "Cargo list must be an array"
	var seen := {}
	for line: Variant in manifest:
		if not line is Dictionary: return "Invalid cargo line"
		var good: Variant = line.get("good","")
		var amount: Variant = line.get("amount",line.get("qty",0))
		if not good is String or not Rail.CARGO_GOODS.has(good) or seen.has(good): return "Unknown or duplicate cargo"
		if not (amount is int or amount is float) or not is_finite(float(amount)) or float(amount) != floorf(float(amount)) or float(amount) <= 0.0 or float(amount) > 1000000.0:
			return "Cargo amounts must be positive whole numbers"
		seen[good] = true
	return ""

func order_freight_shuttle(id: String, source_id: String, dest_id: String, outbound: Array = [], inbound: Variant = null, options: Dictionary = {}) -> String:
	for manifest: Variant in [outbound,inbound]:
		if manifest != null:
			var invalid := _freight_manifest_error(manifest)
			if invalid != "": return invalid
	var loading: Variant = options.get("loading","available")
	if loading not in ["available","full","timeout"]: return "Choose Available, Full or Full with timeout"
	var timeout: Variant = options.get("timeout",SHUTTLE_TIMEOUT)
	if not (timeout is float or timeout is int) or not is_finite(float(timeout)) or float(timeout) <= 0.0 or float(timeout) > 3600.0:
		return "Loading timeout must be between 0 and 3600 seconds"
	var raw_points: Variant = options.get("waypoints",PackedVector2Array())
	if not (raw_points is Array or raw_points is PackedVector2Array) or raw_points.size() > 128:
		return "Use at most 128 route waypoints"
	var waypoints := PackedVector2Array()
	for point: Variant in raw_points:
		if not point is Vector2 or not _in_bounds(point): return "Waypoint must be on the map"
		waypoints.append(point)
	var error := order_freight_trip(id, source_id, dest_id, outbound)
	if error == "":
		var order: Dictionary = _roster_of(id)[id].freight_order
		order["auto"] = true
		order["return"] = null if inbound == null else Rail.normalize_manifest(inbound)
		order["loading"] = loading
		order["timeout"] = float(timeout)
		order["waypoints"] = waypoints
		var returning := waypoints.duplicate()
		returning.reverse()
		order["return_waypoints"] = returning
		order["waypoint_index"] = 0
	return error

# A shuttle at the end of a leg turns round: the far end becomes the pickup, with the other load.
static func _reverse_shuttle(order: Dictionary) -> void:
	var source: String = order.source
	order.source = order.dest
	order.dest = source
	var load_list: Variant = order.get("manifest")
	order.manifest = order.get("return")
	order["return"] = load_list
	order.phase = "load"
	order.timer = Rail.cargo_handling_seconds()
	if order.has("waypoints"):
		var points: PackedVector2Array = order.waypoints
		order.waypoints = order.return_waypoints
		order.return_waypoints = points
		order.waypoint_index = 0
	for key: String in ["load_goal","load_wait","waiting","route_retry"]: order.erase(key)

func _freight_wait(unit: Dictionary, message: String, retry := false) -> void:
	var order: Dictionary = unit.freight_order
	if String(order.get("waiting","")) != message:
		order["waiting"] = message
		if controlled_units().has(unit.id): freight_waiting.emit(unit.id,message)
	if retry:
		unit.route = PackedVector2Array()
		unit.destination = null
		order["route_retry"] = FREIGHT_RETRY

func _freight_route_failed(unit: Dictionary, message: String) -> void:
	if unit.freight_order.get("auto",false): _freight_wait(unit,message,true)
	else: _abort_freight(unit)

func _freight_move_clear(unit: Dictionary) -> bool:
	if not unit.get("freight_order",{}).get("auto",false) or unit.get("route",[]).is_empty(): return true
	var order: Dictionary = unit.freight_order
	var points: PackedVector2Array = order.get("waypoints",PackedVector2Array())
	var index := int(order.get("waypoint_index",0))
	if order.get("phase","") == "move_unload" and index < points.size() and _shuttle_point_blocked(points[index]):
		_freight_wait(unit,"Waypoint %d unreachable" % (index+1),true)
		return false
	var next: Vector2 = unit.route[0]
	if field._travel_clear(unit.position,next,true) and not _building_blocks(unit.position,next): return true
	_freight_wait(unit,"Planned leg blocked; retrying",true)
	return false

func _shuttle_point_blocked(target: Vector2) -> bool:
	if not _passable(target,"technical") or field.wall_at(target) or field._vehicle_obstacle_at(Battlefield.fine_key(target)): return true
	for building: Dictionary in route_buildings().values():
		if _footprint(building).grow(BUILDING_STOP).has_point(target): return true
	return false

# Each explicit point is a separate leg, so ordinary obstacle detours cannot skip a planned point.
func _shuttle_waypoint_pending(unit: Dictionary) -> bool:
	var order: Dictionary = unit.freight_order
	var points: PackedVector2Array = order.get("waypoints",PackedVector2Array())
	var index := int(order.get("waypoint_index",0))
	while index < points.size():
		var target: Vector2 = points[index]
		if unit.destination == null and unit.position.distance_to(target) <= 0.1:
			index += 1
			order["waypoint_index"] = index
			continue
		if _shuttle_point_blocked(target):
			_freight_wait(unit,"Waypoint %d unreachable" % (index+1),true)
		elif unit.destination == null:
			if not _assign_route(unit,target): _freight_wait(unit,"Waypoint %d unreachable" % (index+1),true)
			else: order.erase("waiting")
		return true
	return false

# Full means the requested manifest, capped by truck capacity and the room when loading starts.
func _load_shuttle(unit: Dictionary, ep: Dictionary, side: String, order: Dictionary, delta: float) -> bool:
	if order.manifest == null: return true
	var dest := freight_endpoint(String(order.dest),side)
	if dest.is_empty():
		_freight_wait(unit,"Destination unavailable",true)
		return false
	var manifest: Array = order.manifest
	if not order.has("load_goal") and not manifest.is_empty():
		var goal := {}
		var capacity: Dictionary = unit.freight.duplicate()
		for line: Dictionary in manifest:
			var carried := int(capacity.get(line.good,0))
			var amount := mini(int(line.amount),mini(carried+Rail.max_addable(capacity,line.good),_endpoint_room(dest,side,line.good)))
			if amount > 0:
				goal[line.good] = amount
				capacity[line.good] = maxi(carried,amount)
		if goal.is_empty():
			if not unit.freight.is_empty(): return true
			_freight_wait(unit,"Destination has no cargo room")
			return false
		order["load_goal"] = goal
	var lines := []
	if manifest.is_empty():
		for good: String in Rail.CARGO_GOODS:
			var room := maxi(0,_endpoint_room(dest,side,good)-int(unit.freight.get(good,0)))
			if room > 0: lines.append({"good":good,"amount":room})
	else:
		for good: String in order.load_goal:
			var want := maxi(0,int(order.load_goal[good])-int(unit.freight.get(good,0)))
			if want > 0: lines.append({"good":good,"amount":want})
	if not lines.is_empty(): _load_truck_from_endpoint(unit,ep,side,{"manifest":lines})
	var ready := true
	if manifest.is_empty():
		var source_goods: Array = Rail.CARGO_GOODS
		if ep.kind == "building":
			var building: Dictionary = route_buildings(side).get(ep.building_id,{})
			if Hauling.PRODUCERS.has(building.get("kind","")): source_goods = [Hauling.PRODUCERS[building.kind]]
			elif building.get("kind","") == "uav_factory": source_goods = Rail.UAV_GOODS
			elif building.get("kind","") == "basic_munitions_facility": source_goods = ProductionData.AMMO_GOODS
		for good: String in source_goods:
			if Rail.max_addable(unit.freight,good) > 0 and _endpoint_room(dest,side,good) > int(unit.freight.get(good,0)): ready = false
	else:
		for good: String in order.load_goal:
			if int(unit.freight.get(good,0)) < int(order.load_goal[good]): ready = false
	var loading := String(order.get("loading","available"))
	if ready or loading == "available":
		order.erase("waiting")
		return true
	order["load_wait"] = float(order.get("load_wait",0.0))+delta
	if loading == "timeout" and float(order.load_wait) >= float(order.get("timeout",SHUTTLE_TIMEOUT)):
		order.erase("waiting")
		return true
	_freight_wait(unit,"Waiting for full load")
	return false

func stop_train(train_id: String) -> bool:
	var tr: Dictionary = rail.trains.get(train_id, {})
	if tr.is_empty() or tr.get("order", {}).is_empty():
		return false
	tr.order["stopped"] = true
	rail.revision += 1
	return true

func resume_train(train_id: String) -> bool:
	var tr: Dictionary = rail.trains.get(train_id, {})
	if tr.is_empty() or tr.get("order", {}).is_empty():
		return false
	tr.order["stopped"] = false
	rail.revision += 1
	return true

func cancel_train(train_id: String) -> bool:
	var tr: Dictionary = rail.trains.get(train_id, {})
	if tr.is_empty():
		return false
	tr["order"] = {}
	tr["reserved"] = []
	tr["wait"] = 0
	rail.revision += 1
	return true

func _load_train_from_station(tr: Dictionary, st: Dictionary, order: Dictionary) -> void:
	if order.get("manifest", []) == null:
		return # This direction of a shuttle carries nothing.
	var inv: Dictionary = st.get("inventory", {})
	var freight := Rail.clean_freight(tr.get("freight", {}))
	tr["freight"] = freight
	var lines := Rail.normalize_manifest(order.get("manifest", []))
	if lines.is_empty():
		lines = []
		for good: String in Rail.CARGO_GOODS:
			lines.append({"good": good, "amount": 999999})
	for item: Dictionary in lines:
		var good: String = item.good
		var want := int(item.amount)
		var have := maxi(0, int(inv.get(good, 0)))
		var fit := Rail.train_max_addable(tr, good)
		var take := mini(want, mini(have, fit))
		if take > 0:
			inv[good] = have - take
			freight[good] = int(freight.get(good, 0)) + take
	tr["freight"] = Rail.clean_freight(freight)
	rail.revision += 1

func _unload_train_to_station(tr: Dictionary, st: Dictionary) -> void:
	if not st.has("inventory"):
		st["inventory"] = Rail.default_inventory()
	var inv: Dictionary = st.inventory
	var freight := Rail.clean_freight(tr.get("freight", {}))
	for good: String in Rail.CARGO_GOODS:
		var qty := int(freight.get(good, 0))
		if qty > 0:
			inv[good] = int(inv.get(good, 0)) + qty
	tr["freight"] = {}
	var passengers: Array = tr.passengers.duplicate(true)
	tr["passengers"] = []
	_unload_train_list(passengers, st.position, String(tr.get("side", "blue")))
	rail.revision += 1

func _step_boarding_trains() -> void:
	for roster: Dictionary in [_units, _enemies]:
		for id: String in roster.keys():
			var unit: Dictionary = roster.get(id, {})
			if not unit.has("boarding_train"):
				continue
			var tid: String = unit.boarding_train
			if train_board_error(id, tid) != "":
				unit.erase("boarding_train")
			elif unit.position.distance_to(rail.trains[tid].position) <= Rail.CARGO_HANDOFF_MARGIN:
				_embed_in_train(id, tid)

func _advance_train_segments(tid: String, tr: Dictionary, delta: float) -> String:
	var ord: Dictionary = tr.order
	if ord.get("stopped", false):
		return "stopped"
	var dep_site := String(tr.get("departure_site_id", tr.get("site_id", "")))
	if site_out_of_fuel(dep_site, String(tr.get("side", "blue")) == "red"):
		ord["out_of_fuel"] = true
		return "out_of_fuel"
	ord["out_of_fuel"] = false
	ord["blocked"] = false
	ord["route_blocked"] = false
	var segs: Array = ord.get("segments", [])
	var seg_i := int(ord.get("seg_idx", 0))
	if segs.is_empty() or seg_i >= segs.size():
		return "arrived"
	# Broken-track derailment: if the section currently entered/underneath is destroyed while moving, derail cleanly.
	var cur_sec_id := String(segs[seg_i].section_id)
	if not rail.sections.has(cur_sec_id) or rail.sections[cur_sec_id].state != "operational":
		return "derailed"
	var move_m := Rail.train_speed_mps() * delta
	var moved_m := 0.0
	var arc_m := float(ord.get("arc_m", 0.0))
	while move_m > 0.0001 and seg_i < segs.size():
		var seg: Dictionary = segs[seg_i]
		var sid := String(seg.section_id)
		if not rail.sections.has(sid) or rail.sections[sid].state != "operational":
			return "derailed"
		var len_m := float(seg.length_m)
		var rem_m := len_m - arc_m
		if move_m <= rem_m + 0.0001:
			var step_here := minf(move_m, rem_m)
			arc_m += step_here
			moved_m += step_here
			move_m = 0.0
		else:
			moved_m += rem_m
			move_m -= rem_m
			if seg_i + 1 >= segs.size():
				seg_i += 1
				arc_m = 0.0
				break
			var next_sid := String(segs[seg_i + 1].section_id)
			if not rail.sections.has(next_sid) or rail.sections[next_sid].state != "operational":
				return "derailed"
			var blocker := rail.reserve(tid, segs, seg_i + 1)
			if blocker != "":
				arc_m = len_m
				ord["blocked"] = true
				ord["blocker"] = blocker
				ord["route_blocked"] = rail.route_deadlocked(tid, blocker)
				if int(tr.get("wait", 0)) == 0:
					tr["wait"] = rail.wait_ticket()
				break
			rail.advance_head(tr, sid, next_sid, float(tr.travelled_m) + moved_m)
			tr["wait"] = 0
			seg_i += 1
			arc_m = 0.0
	if seg_i < segs.size():
		var active_seg: Dictionary = segs[seg_i]
		var pts: PackedVector2Array = active_seg.points
		var cum: PackedFloat64Array = active_seg.cum_m
		var pos := Rail._point_at_arc_m(pts, cum, arc_m)
		var p_next := Rail._point_at_arc_m(pts, cum, minf(float(active_seg.length_m), arc_m + 0.5))
		var p_prev := Rail._point_at_arc_m(pts, cum, maxf(0.0, arc_m - 0.5))
		var dir := (p_next - p_prev).normalized() if p_prev.distance_squared_to(p_next) > 1e-8 else Vector2(tr.facing)
		tr.position = pos
		tr.facing = dir
		tr.section_id = String(active_seg.section_id)
		var sec_ref: Dictionary = rail.sections.get(tr.section_id, {})
		tr.station_id = String(sec_ref.get("station_id", ""))
		var trail: PackedVector2Array = tr.get("trail", PackedVector2Array())
		if trail.is_empty():
			trail.append(pos)
		elif trail[-1].distance_to(pos) * World.METRES_PER_UNIT >= 2.0:
			trail.append(pos)
		else:
			trail[-1] = pos
		while trail.size() > 200:
			trail.remove_at(0)
		tr["trail"] = trail
		tr.travelled_m = float(tr.get("travelled_m", 0.0)) + moved_m
		tr["tail"] = tr.get("tail", []).filter(func(entry): return entry[1] > tr.travelled_m)
	ord["seg_idx"] = seg_i
	ord["arc_m"] = arc_m
	if moved_m > 0.0:
		var move_time := moved_m / Rail.train_speed_mps()
		_burn_fuel_site(dep_site, String(tr.get("side", "blue")) == "red", move_time * Fuel.FUEL_PER_MIN * Rail.train_fuel_scale())
	if seg_i >= segs.size():
		return "arrived"
	if ord.get("blocked", false):
		return "blocked"
	return "moving"

# Plan the loaded leg. Without a connected track a shuttle waits for one; a single trip ends.
func _depart_train(tr: Dictionary) -> void:
	var order: Dictionary = tr.order
	var segs: Array = rail.plan_train_route(tr, String(order.get("dest", "")))
	if segs.is_empty():
		if not order.get("auto", false):
			tr["order"] = {}
		return
	order["phase"] = "move_unload"
	order["segments"] = segs
	order["seg_idx"] = 0
	order["arc_m"] = 0.0
	order["timer"] = 0.0
	tr["reserved"] = []

func _step_trains(delta: float) -> void:
	for tid: String in rail.step_purchases(delta, route_buildings()):
		launched_trains.append(tid)
	_step_boarding_trains()
	if delta <= 0.0:
		return
	for tid: String in rail.train_step_order():
		var tr: Dictionary = rail.trains.get(tid, {})
		if tr.is_empty() or tr.get("order", {}).is_empty():
			continue
		var ord: Dictionary = tr.order
		var phase := String(ord.get("phase", ""))
		if phase in ["move", "move_load", "move_unload"]:
			var res := _advance_train_segments(tid, tr, delta)
			if res == "derailed":
				rail.damage_train(tid, 9999999.0)
				derailed_trains.append(tid)
				continue
			if res == "arrived":
				var target_st_id := String(ord.dest if phase == "move_unload" or phase == "move" else ord.source)
				var st: Dictionary = rail.stations.get(target_st_id, {})
				if st.is_empty():
					tr["order"] = {}
					continue
				tr.position = st.position
				tr.station_id = target_st_id
				tr.section_id = rail.station_center_section(target_st_id)
				tr["reserved"] = []
				if phase == "move_load":
					ord["phase"] = "load"
					ord["timer"] = Rail.cargo_handling_seconds()
				elif phase == "move_unload":
					if tr.get("freight", {}).is_empty() and tr.get("passengers", []).is_empty():
						if ord.get("auto", false):
							_reverse_shuttle(ord)
						else:
							tr["order"] = {}
					else:
						ord["phase"] = "unload"
						ord["timer"] = Rail.cargo_handling_seconds()
				else:
					tr["order"] = {}
		elif phase == "load":
			if ord.get("stopped", false):
				continue
			var src_id := String(ord.get("source", ""))
			var st: Dictionary = rail.stations.get(src_id, {})
			if st.is_empty():
				tr["order"] = {}
				continue
			ord["timer"] = maxf(0.0, float(ord.get("timer", 0.0)) - delta)
			if float(ord.timer) <= 0.000001:
				_load_train_from_station(tr, st, ord)
				if ord.has("export") or ord.has("import"):
					var book = trade_book(String(ord.get("trade_site", "")))
					if book != null: book.train_loaded(ord, tid, tr.get("freight", {}))
				if String(ord.get("action", "")) == "trip":
					tr["departure_site_id"] = String(st.get("site_id", tr.get("site_id", "")))
					ord["phase"] = "depart"
					_depart_train(tr)
				else:
					tr["order"] = {}
		elif phase == "depart":
			if not ord.get("stopped", false):
				_depart_train(tr)
		elif phase == "unload":
			if ord.get("stopped", false):
				continue
			var dest_id := String(ord.get("dest", ""))
			var st: Dictionary = rail.stations.get(dest_id, {})
			if st.is_empty():
				tr["order"] = {}
				continue
			ord["timer"] = maxf(0.0, float(ord.get("timer", 0.0)) - delta)
			if float(ord.timer) <= 0.000001:
				var book = trade_book(String(ord.get("trade_site", ""))) if ord.has("export") else null
				var sale: Dictionary = {} if book == null else book.hub_order(String(ord.export))
				if not sale.is_empty() and sale.carried.has(tid): # Sold at the hub: paid now, the goods leave.
					book.export_arrived(ord.export, tid, _site_economy_ref(String(ord.trade_site), String(tr.get("side", "blue"))))
					tr.freight.erase(sale.resource)
				_unload_train_to_station(tr, st)
				if ord.get("auto", false):
					_reverse_shuttle(ord)
				else:
					tr["order"] = {}
		else:
			tr["order"] = {}

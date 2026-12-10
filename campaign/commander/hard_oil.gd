extends RefCounted

const Oil = preload("res://campaign/oil_network.gd")
const Production = preload("res://campaign/production.gd")
const Fuel = preload("res://campaign/fuel.gd")
const Data = preload("res://campaign/production_data.gd")
const Map = preload("res://shared/two_site_map.gd")

static func refinery_room(production, refinery: Dictionary) -> int:
	for group: Dictionary in production.oil.components(production):
		if not group.refineries.any(func(r): return r.id == refinery.id): continue
		var supply := 0.0
		for well: Dictionary in group.wells:
			if Oil.remaining(production.oil.site_at(well.position)) > 0.0: supply += Fuel.CRUDE_RATE*Production.staff_speed(well)
		var capacity := 0.0
		for ref: Dictionary in group.refineries: capacity += Fuel.CRUDE_PER_FUEL/Fuel.FUEL_SECONDS*Production.staff_speed(ref)
		return maxi(0,floori((capacity-supply)/Fuel.CRUDE_RATE+0.00001))
	return floori(Fuel.CRUDE_PER_FUEL/Fuel.FUEL_SECONDS/Fuel.CRUDE_RATE*Production.staff_speed(refinery)+0.00001)

static func supported(production, forces) -> bool:
	return forces.pipe_network != null and forces.pipe_network == production.oil

# Count the actual merged component, including networks crossed by the proposed route.
static func route_has_capacity(production, route: Array, proposed := Vector2.INF, hostile: Array = []) -> bool:
	if route.is_empty(): return false
	var pipes: Dictionary = production.oil.pipes
	var planned := {}
	for at: Vector2i in route: planned[at] = true
	var connected := {route[0]:true}
	var queue: Array = [route[0]]
	var cursor := 0
	var bounds := Rect2i(route[0],Vector2i.ONE)
	while cursor < queue.size():
		var at: Vector2i = queue[cursor]
		cursor += 1
		bounds = bounds.expand(at).expand(at+Vector2i.ONE)
		for step: Vector2i in Oil.SIDES:
			var next := at+step
			if (pipes.has(next) or planned.has(next)) and not connected.has(next) and Oil.edge_clear(at,next):
				connected[next] = true
				queue.append(next)
	var supply: float = Fuel.CRUDE_RATE if proposed.is_finite() else 0.0
	var capacity := 0.0
	if hostile.any(func(b): return b.get("kind","") in ["oil_well","refinery"] and Oil.tie_in(b,connected,bounds) != null): return false
	for building: Dictionary in production.buildings.values():
		if Oil.tie_in(building,connected,bounds) == null or not production.operational(building.id): continue
		if building.kind == "oil_well" and Oil.remaining(production.oil.site_at(building.position)) > 0.0: supply += Fuel.CRUDE_RATE*Production.staff_speed(building)
		elif building.kind == "refinery": capacity += Fuel.CRUDE_PER_FUEL/Fuel.FUEL_SECONDS*Production.staff_speed(building)
	return capacity > 0.0 and supply <= capacity+0.00001

# Offers are derived from live buildings, discovered reservoirs and paid construction.
static func observe(production, economy, forces, side: String, held: Dictionary = {}) -> Dictionary:
	if production.buildings.is_empty() or not supported(production,forces): return {"capacity":0,"well_count":0,"fuel_per_minute":0.0,"wells":[],"pipes":[]}
	var home: Vector2 = Map.hub_anchor(side) if Map.enabled else production.buildings.values()[0].position
	var enemy: Vector2 = Map.hub_anchor("blue" if side == "red" else "red") if Map.enabled else home+Vector2(1000,0)
	var refs: Array = production.buildings.values().filter(func(b): return b.kind == "refinery" and production.operational(b.id))
	var wells: Array = production.buildings.values().filter(func(b): return b.kind == "oil_well" and Oil.remaining(production.oil.site_at(b.position)) > 0.0)
	var capacity := floori(refs.size()*Fuel.CRUDE_PER_FUEL/Fuel.FUEL_SECONDS/Fuel.CRUDE_RATE+0.00001)
	var offers := []
	var all: Array = forces.route_buildings("blue").values()+forces.route_buildings("red").values()+forces._enemies.values().filter(func(u): return u.get("structure",false))
	var hostile: Array = forces.route_buildings("blue" if side == "red" else "red").values()
	hostile += forces._world_buildings.values().filter(func(b): return b.get("side","blue") != side)
	if side == "blue": hostile += forces._enemies.values().filter(func(u): return u.get("structure",false))
	var available: Array = refs.filter(func(r): return refinery_room(production,r) > 0)
	var pending: Array = wells.filter(func(w): return not production.operational(w.id) or not production.oil.connected(production,w.id))
	if pending.is_empty() and wells.size() < capacity and not available.is_empty():
		for reservoir: Dictionary in production.oil.reservoirs:
			if not reservoir.known or Oil.remaining(reservoir) <= 0.0: continue
			var site: String = reservoir.get("home_site_id","")
			if site != "" and site != side+"_hub" and (not held.has(site) or held[site].owner != side): continue
			var behind: bool = reservoir.position.distance_to(home) < 250.0
			for post: Dictionary in held.values():
				if post.owner == side and (reservoir.position-post.position).dot(home.direction_to(enemy)) <= 0.0 and reservoir.position.distance_to(post.position) < 250.0: behind = true
			if not behind or all.any(func(u): return u.position.distance_to(reservoir.position) < 14.0): continue
			if production.placement_error("oil_well",reservoir.position,null,economy.working_age_count()) != "": continue
			var useful := false
			for refinery: Dictionary in available:
				var route: Array = production.oil.route(Oil.cell(refinery.position),Oil.cell(reservoir.position))
				if route_has_capacity(production,route,reservoir.position,hostile):
					useful = true
					break
			if not useful: continue
			offers.append({"id":"oil:"+reservoir.id,"position":reservoir.position})
	offers.sort_custom(func(a,b): return a.position.distance_to(home) < b.position.distance_to(home))
	var pipes := []
	for well: Dictionary in wells:
		if not production.operational(well.id) or production.oil.connected(production,well.id): continue
		var best := {}
		for refinery: Dictionary in refs:
			if refinery_room(production,refinery) <= 0: continue
			var route: Array = production.oil.route(Oil.cell(refinery.position),Oil.cell(well.position))
			if not route_has_capacity(production,route,Vector2.INF,hostile): continue
			var cost: float = production.oil.quote(route)
			if best.is_empty() or cost < best.cost:
				best = {"id":"pipe:%s:%s:%d:%s" % [refinery.id,well.id,production.oil.revision,str(cost)],"well":well.id,"refinery":refinery.id,"cost":cost,"position":well.position,"sections":route}
		if not best.is_empty(): pipes.append(best)
	return {"capacity":capacity,"well_count":wells.size(),"fuel_per_minute":Fuel.production_per_minute(production),"wells":offers,"pipes":pipes}

static func goal(seen: Dictionary) -> Dictionary:
	var state: Dictionary = seen.own.economy.get("hard_oil",{})
	if state.is_empty(): return {}
	if not seen.own.units.any(func(u): return u.role == "builder" and u.order.get("status","") != "accepted"): return {}
	for pipe: Dictionary in state.get("pipes",[]):
		return {"key":"oil_pipe:"+pipe.refinery+":"+pipe.well,"cost":float(pipe.cost)}
	for item: Dictionary in seen.own.economy.get("structures",[]):
		if item.kind == "oil_well" and not state.get("wells",[]).is_empty() and (item.error == "" or item.error.begins_with("Needs ") and item.error.ends_with("g")):
			return {"key":"oil_well:"+state.wells[0].id,"cost":float(item.cost)}
	return {}

static func orders(seen: Dictionary, budget: Array, notes: Array) -> Array:
	var state: Dictionary = seen.own.economy.get("hard_oil",{})
	var builders: Array = seen.own.units.filter(func(u): return u.role == "builder" and u.order.get("status","") != "accepted")
	if state.is_empty() or builders.is_empty(): return []
	for pipe: Dictionary in state.pipes:
		if float(pipe.cost) > budget[0]: return []
		budget[0] -= float(pipe.cost)
		notes.append("Connect paid oil expansion")
		return [{"type":"build_pipeline","units":[builders[0].id],"site":pipe.id}]
	for item: Dictionary in seen.own.economy.get("structures",[]):
		if item.kind == "oil_well" and item.error == "" and not state.wells.is_empty() and float(item.cost) <= budget[0]:
			budget[0] -= float(item.cost)
			notes.append("Expand oil within operational refinery capacity")
			return [{"type":"build_structure","units":[builders[0].id],"kind":"oil_well","site":state.wells[0].id}]
	return []

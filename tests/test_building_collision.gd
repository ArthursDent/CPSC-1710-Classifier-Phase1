extends SceneTree

# Buildings are solid to ground movement (user, 2026-11-15: units walked through them). A move order whose
# straight line crosses a building detours around its footprint; units walk the detour, never inside it.
const Forces = preload("res://campaign/forces.gd")
const Production = preload("res://campaign/production.gd")
var failures := 0

func check(ok: bool, reason: String) -> void:
	if not ok:
		failures += 1
		printerr(reason)

func _initialize() -> void:
	var forces := Forces.new()
	forces.theatre = true
	var production := Production.new()
	var factory := production.add_building("vehicle_factory",Vector2(220,300),true)
	var barracks := production.add_building("barracks",Vector2(220,326),true)
	forces.set_world_buildings(production.buildings)
	var rects: Array[Rect2] = [forces._footprint(production.buildings[factory]),forces._footprint(production.buildings[barracks])]
	var squad := forces.add_product("infantry",Vector2(180,300))
	var truck := forces.add_product("technical",Vector2(180,303))
	for id in [squad,truck]:
		check(forces.submit_move(id,Vector2(260,299)),"%s accepts a move behind the factory" % id)
		var route: PackedVector2Array = forces._units[id].route
		check(route.size() > 1,"%s's route detours (%d points)" % [id,route.size()])
	var inside := 0
	for step in 1500:
		forces.step(0.1)
		for id in [squad,truck]:
			var at: Vector2 = forces._units[id].position
			for rect in rects:
				if rect.has_point(at):
					inside += 1
	check(inside == 0,"No unit ever stood inside a building (%d samples)" % inside)
	for id in [squad,truck]:
		var arrived: Dictionary = forces._units[id]
		check(arrived.destination == null and arrived.position.distance_to(Vector2(260,299)) <= forces.unit_spacing_units()+0.01,"%s arrived (at %s)" % [id,arrived.position])
	check(forces._units[truck].position.distance_to(forces._units[squad].position) >= 0.9*forces.unit_spacing_units(),"The two detours finish in distinct spaces")
	# A unit leaving a building's own yard is not trapped, and a clear line stays one straight leg.
	var clear := forces.avoid_buildings(Vector2(180,250),PackedVector2Array([Vector2(260,250)]))
	check(clear.size() == 1,"An unobstructed line is not changed")
	var bay: Vector2 = Production.bay_point("vehicle_factory",Vector2(220,300))
	var out := forces.avoid_buildings(bay,PackedVector2Array([Vector2(220,360)]))
	check(not out.is_empty() and out[out.size()-1] == Vector2(220,360),"A unit in the factory bay can leave")
	# The target building itself may be entered (miners reach their mine).
	var enter := forces.avoid_buildings(Vector2(180,300),PackedVector2Array([Vector2(220,300)]))
	check(enter.size() == 1,"The route into the target building is direct")
	# A building placed across a unit's path after the order: the unit walks around it.
	var walker := forces.add_product("infantry",Vector2(300,420))
	check(forces.submit_move(walker,Vector2(400,420)),"The walker accepts a straight move")
	check(forces._units[walker].route.size() == 1,"Its route is one straight leg before the building exists")
	forces.step(0.5)
	var late := production.add_building("vehicle_factory",Vector2(350,420),true)
	var late_rect: Rect2 = forces._footprint(production.buildings[late])
	var late_inside := 0
	for step in 1500:
		forces.step(0.1)
		if late_rect.has_point(forces._units[walker].position):
			late_inside += 1
	check(late_inside == 0,"The walker never entered the building placed after its order (%d samples)" % late_inside)
	check(forces._units[walker].position.distance_to(Vector2(400,420)) < 1.0,"The walker still arrived (at %s)" % forces._units[walker].position)
	var ew := forces.add_product("ew_vehicle",Vector2(150,250))
	var tech := forces.add_product("technical",Vector2(150,260))
	check(forces._units[ew].speed == forces._units[tech].speed and forces._units[ew].get("terrain_speed",{}) == forces._units[tech].get("terrain_speed",{}),"The EW vehicle moves at Technical speed")
	# A rock beside the factory covers its formerly preferred detour. Search
	# both obstacle sets together, for both factions and both ground classes.
	for side: String in ["blue","red"]:
		for product: String in ["infantry","technical"]:
			var f := Forces.new()
			f.theatre = true
			f.controlled_side = side
			f.set_world_buildings(production.buildings)
			var factory_rect := rects[0]
			var rocks: Array[Rect2] = [Rect2(factory_rect.position-Vector2(4,10),Vector2(factory_rect.size.x+8,9))]
			f.field.set_rock_obstacles(rocks)
			var mover := f.add_controlled_product(product,Vector2(180,300))
			check(f.submit_move(mover,Vector2(260,299)),"Combined building/rock move accepted for %s %s" % [side,product])
			var u: Dictionary = f.controlled_units()[mover]
			var previous: Vector2 = u.position
			for point: Vector2 in u.route:
				check(f.field._rocks_clear(previous,point),"Combined route avoids the rock")
				for rect: Rect2 in rects: check(not f._leg_blocked_by(previous,point,rect),"Combined route avoids each building")
				previous = point
			for i in 2400:
				if u.destination == null: break
				f._advance(u,0.1)
				check(not f.field.rock_at(u.position),"Combined traversal stays outside rocks")
				for rect: Rect2 in rects: check(not rect.has_point(u.position),"Combined traversal stays outside buildings")
			check(u.position.is_equal_approx(Vector2(260,299)),"Combined traversal reaches its goal")
	# A long leg blocked only in its middle is fine-routed across that stretch, not over the whole leg.
	var fld = forces.field
	var a := Vector2(100,500)
	var b := Vector2(800,500)
	var block := Rect2(440,480,20,40)
	var saved = fld.navigation_obstacles
	check(fld._travel_clear(a,b,false),"The long test leg is open before the obstacle")
	var blocks: Array[Rect2] = [block]
	fld.navigation_obstacles = blocks
	var narrow: PackedVector2Array = fld._narrow_detour(a,b,false)
	check(narrow.size() > 2 and narrow[0].x > 300.0 and narrow[narrow.size()-1] == b,"The blocked middle is searched narrowly (%s)" % narrow)
	var routed: PackedVector2Array = fld._detour_walls(a,PackedVector2Array([b]),false)
	var at := a
	for point: Vector2 in routed:
		check(fld._travel_clear(at,point,false) and not Geometry2D.intersect_polyline_with_polygon(PackedVector2Array([at,point]),PackedVector2Array([block.position,Vector2(block.end.x,block.position.y),block.end,Vector2(block.position.x,block.end.y)])),"Each narrow-detour leg is clear (%s -> %s)" % [at,point])
		at = point
	check(not routed.is_empty() and at == b,"The narrow detour reaches the leg's end")
	fld.navigation_obstacles = saved
	# Units sent together share one route; a unit far from them, or a later step, searches its own.
	forces.step(0.1)
	var lead := forces.add_product("infantry",Vector2(150,280))
	var mate := forces.add_product("infantry",Vector2(155,290))
	var far := forces.add_product("infantry",Vector2(150,420))
	for id in [lead,mate,far]: check(forces.submit_move(id,Vector2(300,299)),"%s accepts the shared move" % id)
	var lead_route: PackedVector2Array = forces._units[lead].route
	var mate_route: PackedVector2Array = forces._units[mate].route
	check(forces._shared_routes.size() == 2,"Two routes were searched for three units (%d)" % forces._shared_routes.size())
	check(mate_route.size() >= lead_route.size()-forces.SHARE_JOIN_POINTS and mate_route[mate_route.size()-1] == lead_route[lead_route.size()-1] \
		and mate_route[0] in lead_route,"The nearby unit joins the first unit's route")
	at = forces._units[mate].position
	for point: Vector2 in mate_route.slice(0,1):
		check(fld._travel_clear(at,point,false) and rects.all(func(r): return not forces._leg_blocked_by(at,point,r)),"The joining leg is clear")
	forces.step(0.1)
	check(forces._shared_routes.is_empty(),"A step clears the shared routes")
	if failures == 0:
		print("PASS: buildings are solid; routes detour around footprints")
	quit(failures)


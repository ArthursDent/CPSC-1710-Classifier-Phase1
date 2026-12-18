extends SceneTree

const Model := preload("res://simulation/model.gd")
const Sector := preload("res://shared/sector.gd")
const TICK := 1.0 / 60.0
const Forces := preload("res://campaign/forces.gd")
const Field := preload("res://campaign/battlefield.gd")
const Map := preload("res://shared/two_site_map.gd")

var failures := 0


func _initialize() -> void:
	test_arrival_and_invalid_orders()
	test_redirect()
	test_second_unit_and_snapshot_isolation()
	test_ground_obstacles_and_trench_progress()
	test_group_pacing_both_sides()
	test_unit_spacing_and_bypass()
	for count in [4,8,16]: test_shared_destination(count)
	if failures == 0:
		print("PASS: movement, invalid orders, redirection and faction snapshots")
	quit(1 if failures else 0)


func check(condition: bool, message: String) -> void:
	if not condition:
		failures += 1
		printerr("FAIL: ", message)


func advance(model: Model, ticks: int) -> void:
	for tick in range(ticks):
		model.step(TICK)


func unit(model: Model, id: String) -> Dictionary:
	for state in model.snapshot_for(Sector.PLAYER):
		if state.id == id:
			return state
	return {}


func test_arrival_and_invalid_orders() -> void:
	var model := Model.new()
	check(model.submit_move("A", Sector.POINT_P), "A accepts a valid order")
	advance(model, 1)
	check(not model.submit_move("C", Vector2.ZERO), "unknown unit rejected")
	for target in [Vector2(-1, 320), Sector.WORLD_SIZE, Vector2(NAN, 0), Vector2(0, INF)]:
		check(not model.submit_move("A", target), "invalid target rejected: " + str(target))
	advance(model, 239)
	check(unit(model, "A").position == Sector.POINT_P, "A arrives at P in 240 ticks")
	check(unit(model, "A").destination == null, "arrival clears the order")
	advance(model, 60)
	check(unit(model, "A").position == Sector.POINT_P, "A holds at P")
	check(unit(model, "B").position == Sector.START_B, "B remains at spawn")


func test_redirect() -> void:
	var model := Model.new()
	model.submit_move("A", Sector.POINT_P)
	advance(model, 60)
	var start: Vector2 = unit(model, "A").position
	check(start == Vector2(280, 160), "A travels 120 units in one second")
	model.submit_move("A", Sector.START_A)
	model.submit_move("A", Sector.POINT_Q)
	advance(model, 1)
	var expected := start.move_toward(Sector.POINT_Q, Sector.SPEED * TICK)
	check(unit(model, "A").position.is_equal_approx(expected), "last valid order takes effect on next tick")
	advance(model, 135)
	check(unit(model, "A").position == Sector.POINT_Q, "redirect arrives without overshoot")
	check(unit(model, "A").destination == null, "redirect settles")
	check(unit(model, "B").position == Sector.START_B, "redirect does not disturb B")


func test_second_unit_and_snapshot_isolation() -> void:
	var model := Model.new()
	check(model.snapshot_for("red").is_empty(), "other faction cannot see blue units")
	var copy := model.snapshot_for(Sector.PLAYER)
	copy[0].position = Vector2.ZERO
	copy.clear()
	check(unit(model, "A").position == Sector.START_A, "view cannot mutate simulation")
	check(model.submit_move("B", Sector.POINT_P), "B accepts independent orders")
	advance(model, 261)
	check(unit(model, "B").position == Sector.POINT_P, "B moves to its own destination")
	check(unit(model, "A").position == Sector.START_A, "A stays at spawn")


# A group move paces its nearer members to the farthest one, for whichever side the player controls.
func test_group_pacing_both_sides() -> void:
	for side: String in ["blue","red"]:
		var f := Forces.new()
		f.theatre = true
		f.controlled_side = side
		var near := f.add_controlled_product("infantry",Vector2(300,262))
		var far := f.add_controlled_product("infantry",Vector2(300,282))
		check(f.submit_move(near,Vector2(320,262)) and f.submit_move(far,Vector2(380,282)),"%s group move accepted" % side)
		var units: Dictionary = f.controlled_units()
		units[near]["move_cohort"] = 1
		units[far]["move_cohort"] = 1
		f.step(0.5)
		var near_moved: float = units[near].position.distance_to(Vector2(300,262))
		var far_moved: float = units[far].position.distance_to(Vector2(300,282))
		check(far_moved > 0.0 and near_moved < far_moved*0.6,"%s nearer member waits for the group (%.2f vs %.2f)" % [side,near_moved,far_moved])

func test_ground_obstacles_and_trench_progress() -> void:
	for side: String in ["blue","red"]:
		for product: String in ["infantry","technical"]:
			var f := Forces.new()
			f.theatre = true
			f.controlled_side = side
			var start := Vector2(300,262)
			var goal := start+Vector2(40,0)
			var id := f.add_controlled_product(product,start)
			var rocks: Array[Rect2] = [Rect2(start+Vector2(15,-4),Vector2(8,8))]
			f.field.set_rock_obstacles(rocks)
			check(f.submit_move(id,goal),"Normal move routes %s %s around rock" % [side,product])
			var u: Dictionary = f.controlled_units()[id]
			var previous := start
			for point: Vector2 in u.route:
				check(f.field._rocks_clear(previous,point),"Rock detour has no intersecting leg")
				previous = point
			for i in 1800:
				if u.destination == null: break
				f._advance(u,TICK)
				check(not f.field.rock_at(u.position),"Ground unit stays outside rock footprint")
			check(u.position.is_equal_approx(goal) and u.destination == null,"Ground unit completes rock detour")
			check(not f.submit_move(id,rocks[0].get_center()),"Move onto rock is rejected")
			var rock_road := Field.fine_key(rocks[0].get_center())
			f.field.road_cells[rock_road] = true
			check(not f.submit_move(id,rocks[0].get_center()),"A visible boulder remains solid when a road occupies its piece")
			f.field.road_cells.erase(rock_road)
			u.position = start
			var edge_goal := start+Vector2(23.2,0) # Outside the rock, inside its conservative raster cell.
			check(f.submit_move(id,edge_goal),"Legal endpoint beside a rock connects to a free fine cell")
			previous = start
			for point: Vector2 in u.route:
				check(f.field._rocks_clear(previous,point),"Endpoint connector avoids the actual rock geometry")
				previous = point
	# Repeated orders in a straight channel must keep moving forward from an
	# off-centre position, rather than returning to each piece's centre.
	var f := Forces.new()
	f.theatre = true
	var origin := Field.fine_key(Vector2(300,262))
	for x in 12: f.field.structures[origin+Vector2i(x,0)] = "trench"
	var start := Field.key_center(origin)+Vector2(Field.FINE*0.3,0)
	var goal := Field.key_center(origin+Vector2i(11,0))
	var id := f.add_product("infantry",start)
	var u: Dictionary = f._units[id]
	var previous := start
	for i in 360:
		check(f.submit_move(id,goal),"Repeated trench order accepted")
		f._advance(u,TICK)
		check(u.position.x >= previous.x and not u.has("trench_climb_remaining"),"Connected trench moves forward without climbing or centre snap")
		previous = u.position
		if u.destination == null: break
	check(u.position.is_equal_approx(goal),"Repeated trench orders reach the goal")
	for y in range(1,7): f.field.structures[origin+Vector2i(11,y)] = "trench"
	goal = Field.key_center(origin+Vector2i(11,6))
	check(f.submit_move(id,goal),"Connected trench corner accepts move")
	for i in 600:
		if u.destination == null: break
		f._advance(u,TICK)
		check(f.field.piece_at(u.position) == "trench" and not u.has("trench_climb_remaining"),"Connected corner stays in its trench channel")
	check(u.position.is_equal_approx(goal),"Trench corner traversal completes without stalling")
	# A long order whose coarse endpoint cell is unusable must still connect
	# through the actual open terrain, using the clearing graph.
	Map.configure(true,true)
	f = Forces.new()
	f.theatre = true
	var field := f.field
	var a := Map.site_anchor("blue_north")
	var b := Map.site_anchor("red_north")
	id = f.add_product("technical",a)
	check(f.submit_move(id,b),"Long vehicle order connects the Fronts clearings through submit_move")
	var path: PackedVector2Array = f._units[id].route
	previous = a
	for point: Vector2 in path:
		check(field._travel_clear(previous,point,true),"Long vehicle route contains only drivable legs")
		previous = point
	path = field._clearing_route(a,b)
	check(not path.is_empty(),"Cached clearing graph also connects the long vehicle order")
	previous = a
	for point: Vector2 in path:
		check(field._travel_clear(previous,point,true),"Clearing graph emits only drivable legs")
		previous = point
	Map.configure(false)


func test_shared_destination(count: int) -> void:
	var f := Forces.new()
	f.theatre = true
	var goal := Vector2(324,262)
	for i in count:
		var start := goal+Vector2.from_angle(TAU*i/count)*16.0
		var id := f.add_product("infantry",start)
		check(f.submit_move(id,goal),"Squad accepts shared destination")
	var squads := f._units.values()
	for tick in 400:
		f.step(0.1)
		if squads.all(func(u): return u.destination == null): break
	var gap := INF
	for a in squads:
		for b in squads:
			if a.id != b.id: gap = minf(gap,a.position.distance_to(b.position))
	check(squads.all(func(u): return u.destination == null and u.position.distance_to(goal) <= 4.1*f.unit_spacing_units()) and gap >= 0.9*f.unit_spacing_units(),
		"%d squads settle near one destination, minimum gap %.2f, still moving %d" % [count,gap,squads.filter(func(u): return u.destination != null).size()])

func test_unit_spacing_and_bypass() -> void:
	var f := Forces.new()
	f.theatre = true
	var start := Vector2(300,262)
	var a := f.add_product("infantry",start)
	var b := f.add_product("infantry",start+Vector2(0,4))
	var same_goal := start+Vector2(24,0)
	check(f.submit_move(a,same_goal) and f.submit_move(b,same_goal),"Both squads accept move to same coordinate")
	for i in 900:
		f.step(TICK)
		if f._units[a].destination == null and f._units[b].destination == null: break
	for id in [a,b]:
		check(f._units[id].destination == null and f._units[id].position.distance_to(same_goal) <= f.unit_spacing_units()+0.01,"Each squad finishes within one spacing of the shared goal")
	var settled_gap: float = f._units[a].position.distance_to(f._units[b].position)
	check(settled_gap >= f.unit_spacing_units()*0.8,"Units ordered to same point de-stack instead of occupying same space (gap %.2f)" % settled_gap)
	# A crowd stacked on a route-grid point (its first waypoint) still leaves (Turtle's push sat at home, 2026-12-15).
	var f3 := Forces.new()
	f3.theatre = true
	var stack := []
	for i in 6: stack.append(f3.add_product("infantry",Vector2(290,270)+Vector2(0.03*(i%2),0.02*i)))
	for id in stack:
		f3.submit_move(id,Vector2(170,270))
		f3._units[id].route = PackedVector2Array([Vector2(290,270),Vector2(170,270)]) # Pathfinder routes start on the grid point under the crowd.
	for i in 900: f3.step(TICK)
	check(stack.all(func(id): return f3._units[id].position.x < 250.0),"A stacked crowd walks off its shared first waypoint: %s" % [stack.map(func(id): return roundi(f3._units[id].position.x))])
	# Bypass check: a moving squad steers laterally around a stationary unit standing directly on its line of march.
	var f2 := Forces.new()
	f2.theatre = true
	var mover := f2.add_product("infantry",Vector2(300,262))
	var blocker := f2.add_product("infantry",Vector2(312,262))
	check(f2.submit_move(mover,Vector2(326,262)),"Mover accepts route past stationary blocker")
	var max_lateral := 0.0
	var min_clearance := INF
	for i in 900:
		f2.step(TICK)
		max_lateral = maxf(max_lateral,absf(f2._units[mover].position.y-262.0))
		min_clearance = minf(min_clearance,f2._units[mover].position.distance_to(f2._units[blocker].position))
		if f2._units[mover].destination == null: break
	check(max_lateral > 0.35 and min_clearance > 0.45 and f2._units[mover].position.distance_to(Vector2(326,262)) < 1.0,
		"Moving unit bypasses stationary unit laterally and reaches goal (lat %.2f, clear %.2f)" % [max_lateral,min_clearance])

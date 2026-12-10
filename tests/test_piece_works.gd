extends "res://tests/test_world_engineer_works.gd"

# Walls, trenches and minefields are built and placed in 5 m pieces (user, 2026-11-22), like the bunker's
# 5 m placement, instead of one 83 m grid cell each.
const Save = preload("res://world/world_save.gd")

func _run() -> void:
	# Geometry: a piece is 5 m; keys never collide with the coarse bunker/road cells.
	check(is_equal_approx(Field.FINE*World.METRES_PER_UNIT,5.0),"A piece is 5 m")
	var key := Field.fine_key(Vector2(300.1,250.1))
	check(Field.is_fine(key) and not Field.is_fine(Field.cell_at(Vector2(300,250))) and Field.fine_key(Field.key_center(key)) == key,"Piece keys round-trip and stay apart from coarse cells")
	check(Field.fine_key(Vector2(300.1,250.1)) != Field.fine_key(Vector2(301.4,250.1)),"Neighbouring points 1.3 units apart are different pieces")

	var f := theatre()
	f._enemies.clear()
	var at := open_point(Vector2(330,400))
	var sappers := f.add_product("engineer",at)
	# Costs and times are per piece.
	var line_start := Field.fine_key(at+Vector2(40,0))
	var line_end := line_start+Vector2i(6,0)
	var cells := Forces.wall_cells(line_start,line_end)
	check(cells.size() == 7 and cells.all(func(c): return Field.is_fine(c)),"A line is seven adjacent pieces")
	check(is_equal_approx(f.line_cost("wall",cells),7.0*Data.WORKS.wall.cost*Field.PIECE_FRACTION),"A line costs per piece: %.2f" % f.line_cost("wall",cells))

	# A wall line is built piece by piece by one engineer and blocks passage at piece precision.
	var gold := GoldBank.new(500.0)
	var line_cost := f.line_cost("wall",cells)
	check(f.order_line("wall",sappers,line_start,line_end,gold) == "","The engineer takes the wall line")
	check(f.work_sites.size() == 7 and is_equal_approx(gold.gold,500.0-line_cost),"Seven sites placed, charged once")
	for i in 240*60:
		if f.work_sites.is_empty(): break
		f.step(1.0/60)
	check(f.work_sites.is_empty() and cells.all(func(c): return f.field.structures.get(c) == "wall"),"Every piece of the line is built")
	var left := Field.key_center(cells[0])
	var right := Field.key_center(cells[-1])
	var middle := Field.key_center(cells[3])
	var behind := middle+Vector2(0,-12)
	var ahead := middle+Vector2(0,12)
	check(not f.field.clear_segment(behind,ahead),"The wall blocks sight and fire across its pieces")
	check(f.field.clear_segment(left+Vector2(-4,-12),left+Vector2(-4,12)),"Fire passes just beyond the end of the wall (5 m precision)")
	var walker := f.add_product("infantry",behind)
	check(walker != "" and f.submit_move(walker,ahead),"A unit can order across the wall line")
	var shortest := behind.distance_to(ahead)
	var route: PackedVector2Array = f._units[walker].route
	var path_length := 0.0
	var previous := behind
	for point in route:
		path_length += previous.distance_to(point)
		previous = point
	check(path_length > shortest+1.0 and path_length < shortest+20.0,"It goes round the 35 m wall, not a whole cell (%.1f vs %.1f)" % [path_length,shortest])
	for point in route:
		check(not f.field.wall_at(point),"No waypoint inside a piece")
	# A unit cannot be placed on a piece.
	check(f.add_product("infantry",left) == "","Nobody can be placed on a wall piece")

	# Trench pieces give cover only on the piece itself.
	var dig := Field.fine_key(at+Vector2(-40,30))
	var trench_gold := GoldBank.new(100.0)
	var diggers := f.add_product("engineer",at+Vector2(-60,30))
	check(f.order_line("trench",diggers,dig,dig+Vector2i(3,0),trench_gold) == "","Four trench pieces ordered")
	until_idle(f,diggers)
	var dig_spot: Vector2 = f._units[diggers].position
	var wandered := 0.0
	for i in 240*60:
		if f.work_sites.is_empty(): break
		f.step(1.0/60)
		wandered = maxf(wandered,f._units[diggers].position.distance_to(dig_spot))
	check(wandered < 1.0,"The builder digs the whole short trench from where it stands, not stepping away each piece (%.1f)" % wandered)
	var trench_cells := Forces.wall_cells(dig,dig+Vector2i(3,0))
	check(trench_cells.all(func(c): return f.field.structures.get(c) == "trench"),"Trench pieces dug")
	var in_trench := f.add_product("infantry",Field.key_center(trench_cells[1]))
	var beside := f.add_product("infantry",Field.key_center(trench_cells[1])+Vector2(0,6))
	f.step(1.0/60)
	check(f.cover_of(f._units[in_trench]) == "Trench" and f.cover_of(f._units[beside]) != "Trench","Cover applies only on the 5 m piece")

	# Mines: a fast enemy that steps over a piece in one tick still sets it off.
	var mine_gold := GoldBank.new(100.0)
	var mine_at := at+Vector2(0,-50)
	var layer := f.add_product("engineer",mine_at+Vector2(-20,0))
	check(f.order_work(layer,"minefield",mine_at) == "","Minefield piece ordered")
	for i in 240*60:
		if f.work_sites.is_empty(): break
		f.step(1.0/60)
	var mine_key := Field.fine_key(mine_at)
	check(f.field.structures.get(mine_key) == "minefield","Minefield piece laid")
	f.add_garrison("M",mine_at+Vector2(-9,0),500.0)
	f._enemies.M.mine_prev = mine_at+Vector2(-9,0)
	f._enemies.M.position = mine_at+Vector2(9,0) # An 18-unit stride: far more than one piece.
	f.step(1.0/60)
	check(f._enemies.M.hp <= 500.0-Forces.MINE_DAMAGE and not f.field.structures.has(mine_key),"A stride across the piece still triggers and spends it")

	# A bunker keeps its earth pad: pieces cannot sit on it, but can stand 10 m away.
	var pad_at := open_point(at+Vector2(80,60))
	check(f.order_work(sappers,"bunker",pad_at) == "","Bunker ordered")
	var pad_centre: Vector2 = f.work_position("bunker",pad_at)
	check(f.work_error("wall",pad_centre).contains("bunker"),"A wall piece cannot be placed on the bunker pad")
	check(f.work_error("wall",pad_centre+Vector2(0,7)) == "" or not f.work_error("wall",pad_centre+Vector2(0,7)).contains("bunker"),"A piece 30 m away is not blocked by the pad")
	# An enemy blocks only the piece or cell it stands on, right up to that ground's corner.
	var blocked := []
	for probe: Array in [["trench",Field.FINE],["bunker",float(Field.CELL_SIZE)]]:
		var ground := Field.key_center(Field.work_key(probe[0],open_point(Vector2(420,330))))
		for offset: float in [0.49,0.51]:
			f._enemies["corner"] = {"id":"corner","position":ground+Vector2.ONE*probe[1]*offset}
			blocked.append(f.work_error(probe[0],ground).contains("Enemy"))
	f._enemies.erase("corner")
	check(blocked == [true,false,true,false],"An enemy blocks works only on its own piece or cell: %s" % str(blocked))

	# A bunker may go right beside works: only pieces touching its 15 m pad block it.
	var pad_field := Forces.new()
	pad_field.theatre = true
	var site := open_point(Vector2(420,300))
	var pad_edge := 7.5/World.METRES_PER_UNIT
	var field_pad := pad_field.work_position("bunker",site)
	var near_piece := Field.fine_key(field_pad+Vector2(pad_edge+Field.FINE*0.5+0.7,0))
	pad_field.field.structures[near_piece] = "trench"
	check(pad_field.work_error("bunker",site) == "","A bunker can go right beside a trench piece (%s)" % pad_field.work_error("bunker",site))
	pad_field.field.structures[Field.fine_key(field_pad+Vector2(pad_edge-0.6,0))] = "minefield"
	check(pad_field.work_error("bunker",site).contains("already has"),"A piece on the pad still blocks the bunker")

	# Saves: the pieces and their directions survive (v48).
	game = load(ProjectSettings.get_setting("application/run/main_scene")).instantiate()
	root.add_child(game)
	current_scene = game
	game.set_physics_process(false)
	await process_frame
	var g: Forces = game.forces
	var piece := Field.fine_key(Vector2(300.4,250.4))
	g.field.structures[piece] = "wall"
	g.wall_axes[piece] = Vector2i.DOWN
	var saved := Save.snapshot(game)
	g.field.structures.erase(piece)
	g.wall_axes.erase(piece)
	check(Save.restore(game,saved) == "" and g.field.structures.get(piece) == "wall" and g.wall_axes.get(piece) == Vector2i.DOWN,"Wall pieces round-trip through the save")
	check(Save.VERSION >= 53,"Save version includes the health rebalance")
	game.free()
	if failures == 0: print("PASS: 5 m wall, trench and minefield pieces: keys, line cost/build, blocking and detours, trench cover, mine strides, bunker pad, saves")
	quit(1 if failures else 0)

class GoldBank:
	var gold: float
	func _init(amount: float) -> void: gold = amount
	func spend(amount: float) -> void: gold -= amount

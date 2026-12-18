extends SceneTree

const Field = preload("res://campaign/battlefield.gd")
const Forces = preload("res://campaign/forces.gd")
const Data = preload("res://campaign/production_data.gd")
const Save = preload("res://world/world_save.gd")
const World = preload("res://shared/world.gd")
var failures := 0
var game
var f: Forces

func check(ok: bool, message: String) -> void:
	if not ok:
		failures += 1
		printerr("FAIL: ",message)

func _initialize() -> void:
	call_deferred("_run")

func place(id: String, at: Vector2) -> Dictionary:
	var unit: Dictionary = f._units[id]
	unit.position = at
	unit.destination = null
	unit.route = PackedVector2Array()
	unit.erase("breach_task")
	return unit

# Seconds from arriving at the working position until the job is done.
func work_time(unit: Dictionary) -> float:
	var worked := 0.0
	for i in 3000:
		var there: bool = unit.destination == null
		var left: float = unit.get("breach_task",{}).get("remaining",-1.0)
		f.step(0.1)
		if left < 0.0: return worked
		if there or unit.destination == null: worked += 0.1
		if not unit.has("breach_task") or unit.breach_task.remaining > left: return worked
	return -1.0

func length(from: Vector2, path: PackedVector2Array) -> float:
	var total := 0.0
	for point in path:
		total += from.distance_to(point)
		from = point
	return total

func drives(unit: Dictionary, goal: Vector2) -> bool:
	if not f.submit_move(unit.id,goal): return false
	for i in 3000:
		f.step(0.1)
		if unit.destination == null: break
	return unit.position.distance_to(goal) < 0.5

func _run() -> void:
	game = load(ProjectSettings.get_setting("application/run/main_scene")).instantiate()
	root.add_child(game)
	current_scene = game
	game.set_physics_process(false)
	await process_frame
	f = game.forces
	f._enemies.clear()
	game.set_fog(false)
	f.field.structures.clear()
	f.field.structure_positions.clear()
	for other: Dictionary in f._units.values(): place(other.id,Vector2(60,60))

	# One vehicle with the Bulldozer's stats, built at the Construction Center.
	var spec: Dictionary = Data.PRODUCTS.breacher
	var dozer_spec: Dictionary = Data.PRODUCTS.bulldozer
	check(Data.BUILDINGS.vehicle_factory.products.has("breacher") and not Data.BUILDINGS.construction_center.products.has("breacher"),"The Vehicle Factory builds it")
	check(["cost","seconds","members","health","personnel"].all(func(k): return spec[k] == dozer_spec[k]) and spec.sheet.keys().all(func(k): return k == "targets" or spec.sheet[k] == dozer_spec.sheet[k]),"Same stats as the Bulldozer")
	var health: float = dozer_spec.health # A changed Bulldozer row carries over.
	dozer_spec.health = health+25.0
	Data.apply_shared_stats()
	check(spec.health == health+25.0 and spec.sheet.targets == "None (breaches)","A Bulldozer balance change carries over")
	dozer_spec.health = health
	Data.apply_shared_stats()
	var id := f.add_product("breacher",Vector2(330,330))
	var dozer := f.add_product("bulldozer",Vector2(60,100))
	var unit: Dictionary = f._units[id]
	var twin: Dictionary = f._units[dozer]
	check(unit.get("breacher",false) and unit.unarmed and not unit.get("builder",false),"It breaches and does not construct")
	check(unit.hp == twin.hp and unit.speed == twin.speed and unit.armor == twin.armor and unit.members == 1,"Health, speed, armor and one vehicle match")

	# An open trench stops vehicles but not infantry.
	var base := Field.fine_key(Vector2(330,350))
	var line: Array[Vector2i] = []
	for i in range(-4,5): line.append(base+Vector2i(i,0))
	for cell in line: f.field.structures[cell] = "trench"
	var south := Field.key_center(base+Vector2i(0,5))
	var north := Field.key_center(base+Vector2i(0,-5))
	var detour: PackedVector2Array = f.field.route(north,south,"technical")
	check(detour.size() > 1,"A vehicle goes round the trench (%d legs)" % detour.size())
	check(f.field.route(north,south,"rifle").size() == 1,"Infantry walk straight across")
	check(f.field.route(north,Field.key_center(base),"technical").is_empty(),"A vehicle cannot stop in an open trench")
	place(dozer,north)
	twin.destination = south
	twin.route = PackedVector2Array([south]) # A stale straight leg, as after a route is adjusted in motion.
	var entered := false
	for tick in 100:
		f.step(0.05)
		if f.field.piece_at(twin.position) == "trench":
			entered = true
			break
	check(not entered and twin.position.distance_to(south) < 1.0,"An executing vehicle route detours around a trench")
	place(dozer,Vector2(60,100))

	# Bridge one piece: 10 s of work.
	place(id,north)
	check(Breaching.order(f,id,Field.key_center(base)) == "","The bridging order is accepted")
	var seconds := work_time(unit)
	check(absf(seconds-10.0) < 0.25,"A trench takes 10 s (%.1f)" % seconds)
	check(Field.bridge_cells.has(base) and Field.bridge_cells.size() == 1,"One piece is bridged")
	check(f.field.route(north,south,"technical").size() == 1,"Vehicles now drive straight over the bridge")
	check(drives(unit,south),"The vehicle crosses")
	game.production_view._sync_works()
	var net = game.production_view.trench_net
	var deck := World.to_metres(Field.key_center(base))
	var berm := Vector2(0,net.HALF+0.5) # On the berm, beside the channel.
	var rise := func(at: Vector2) -> float: # Berm height above the ground at a point.
		var column: Array = net._column(Vector2i((at/net.SAMPLE).floor()),func(_p: Vector2) -> float: return 0.0)
		return column[0]-column[1]
	var beside := deck+berm+Vector2(net.DECK_HALF+1.0,0)
	check(net.gaps.size() == 1 and rise.call(deck+berm) < 0.1 and rise.call(beside) > 1.0,"The deck sits in a gap cut through the berm (%.2f m there, %.2f m beside)" % [rise.call(deck+berm),rise.call(beside)])

	# A new order cancels the job.
	place(id,north)
	Breaching.order(f,id,Field.key_center(base+Vector2i(2,0)))
	for i in 30: f.step(0.1)
	f.submit_move(id,north+Vector2(30,-20))
	f.step(0.1)
	check(not unit.has("breach_task") and not Field.bridge_cells.has(base+Vector2i(2,0)),"Sending it elsewhere cancels the job")

	# Clear a lane through a three-deep minefield: 5 s a piece, only along its path.
	for cell in line: f.field.structures.erase(cell)
	Field.bridge_cells.clear()
	var field_base := Field.fine_key(Vector2(330,300))
	for x in range(-1,2):
		for y in 3: f.field.structures[field_base+Vector2i(x,y)] = "minefield"
	place(id,Field.key_center(field_base+Vector2i(0,-4)))
	check(Breaching.order(f,id,Field.key_center(field_base+Vector2i(0,2))) == "","Clearing is ordered on the far piece")
	var times: Array[float] = []
	for i in 3: times.append(work_time(unit))
	check(times.all(func(t: float) -> bool: return absf(t-5.0) < 0.25),"Each piece takes 5 s %s" % str(times))
	for i in 100: f.step(0.1)
	check(range(3).all(func(y: int) -> bool: return not f.field.structures.has(field_base+Vector2i(0,y))),"A lane is cleared right through")
	check(f.field.structures.get(field_base+Vector2i(-1,0)) == "minefield" and f.field.structures.get(field_base+Vector2i(1,2)) == "minefield","The rest of the field stays")

	# A river: 20 s, bank to bank, then anyone can cross.
	var crossing := Vector2(360,460)
	check(Field.terrain_at(crossing) == "River","The click is on the river")
	var near := Vector2(360,425)
	var far := Vector2(360,495)
	var round_trip := length(near,f.field.route(near,far,"technical")) # Round the river's western end.
	check(round_trip > near.distance_to(far)*3.0,"Before the bridge a vehicle has to go round (%.0f)" % round_trip)
	place(id,near)
	check(Breaching.order(f,id,crossing) == "","River bridging is accepted")
	var span: int = unit.get("breach_task",{}).get("cells",[]).size()
	seconds = work_time(unit)
	check(absf(seconds-20.0) < 0.25,"A river takes 20 s (%.1f)" % seconds)
	check(Field.bridge_cells.size() == span and span > 3,"The bridge spans the river (%d pieces)" % span)
	check(Field.terrain_at(crossing) == "Road" and Field.passable(crossing,"technical"),"The bridge is drivable ground")
	var across := length(near,f.field.route(near,far,"technical"))
	check(across < near.distance_to(far)*1.2 and drives(unit,far),"The vehicle drives straight across the river (%.0f)" % across)
	place(dozer,near)
	var second_exit := far+Vector2.RIGHT*f.unit_spacing_units()*2.0
	check(drives(twin,second_exit) and twin.destination == null and twin.position.distance_to(unit.position) >= f.unit_spacing_units(),"Second vehicle crosses and parks beside the first")

	# Drawn as a selectable work; demolish needs a builder and an empty bridge, and takes the whole span.
	var view = game.production_view
	var piece: Vector2i = Field.bridge_cells.keys()[span/2]
	view._sync_works()
	check(view.work_nodes.has(piece) and view.work_nodes[piece].kind == "bridge" and view.work_nodes[piece].root.get_node_or_null("Deck") != null,"The bridge is drawn")
	# The deck runs bank to bank above the bed, and a vehicle on it is drawn on the deck.
	var middle := World.to_metres(Field.key_center(piece))
	check(view.deck_height(middle) > game.height_at(middle)+1.0,"The deck stands above the riverbed")
	place(id,Field.key_center(piece))
	game._sync_units(0.0)
	check(absf(game.unit_nodes[id].group.position.y-float(view.deck_height(middle))) < 0.01,"The vehicle rides on the deck")

	place(id,near)
	place(dozer,Field.key_center(piece))
	check(f.demolish_error(piece) == "Something is on the bridge","An occupied bridge cannot be demolished")
	place(dozer,Field.key_center(piece)+Vector2(40,-40))
	check(f.demolish_error(piece).contains("engineer or Bulldozer"),"Demolishing needs a builder beside it")

	check(Save.restore(game,Save.snapshot(game)) == "" and Field.bridge_cells.size() == span,"Bridges survive save and load")
	f = game.forces
	twin = f._units[dozer]
	place(dozer,Vector2(360,440)) # On the bank, beside the near end; the middle piece is out of its own reach.
	check(f.demolish(piece) == "" and Field.bridge_cells.is_empty(),"A builder demolishes the whole span")

	# The normal right-click order.
	view = game.production_view
	place(id,near)
	place(dozer,Vector2(60,100))
	game.select_unit(id)
	game.focus = World.to_metres(crossing)
	game.altitude = 150.0
	game._update_camera()
	game._sync_units(0.0)
	check(game.breach_at_screen(game.camera.unproject_position(game.ground(crossing))) and f._units[id].has("breach_task"),"Right-clicking the river orders the bridge")
	# The Breach button and its B key, then a left-click.
	f._units[id].erase("breach_task")
	place(id,near)
	game.select_unit(id)
	view = game.production_view
	view.refresh()
	check(view.order_buttons.has("breach"),"The vehicle has a Breach button")
	var key := InputEventKey.new()
	key.keycode = KEY_B
	key.pressed = true
	game._unhandled_input(key)
	check(game.pending_order == "breach","B arms the order")
	var motion := InputEventMouseMotion.new()
	motion.position = game.camera.unproject_position(game.ground(crossing))
	game._unhandled_input(motion)
	var planned: int = Breaching.plan(f,f._units[id],crossing).cells.size()
	check(view.breach_ghost != null and view.breach_ghost.get_child_count() == planned and Field.bridge_cells.is_empty(),"A ghost shows the whole span before the click, and builds nothing")
	game.cancel_order()
	check(view.breach_ghost == null,"Cancelling removes the ghost")
	game._unhandled_input(key)
	game._unhandled_input(motion)
	check(game.carry_out_order(game.camera.unproject_position(game.ground(crossing))) and f._units[id].has("breach_task") and game.pending_order == "","A left-click carries it out")
	check(view.breach_ghost == null,"The ghost goes once the order is given")
	game.select_unit(dozer)
	view.refresh()
	check(not view.order_buttons.has("breach") and not game.begin_order("breach"),"Other vehicles have no Breach order")
	check(not game.breach_at_screen(game.camera.unproject_position(game.ground(crossing))),"A Bulldozer's click stays an ordinary order")
	game.free()
	if failures == 0: print("PASS: Breaching Vehicle bridges rivers and trenches, clears mine lanes; trenches stop vehicles")
	quit(1 if failures else 0)

const Breaching = preload("res://campaign/breaching.gd")

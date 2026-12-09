extends "res://tests/test_world_engineer_works.gd"

# Trench lengths (player feedback 2026-11-21): Ctrl-click a start, click the end.
const Save = preload("res://world/world_save.gd")

func frame_at(at: Vector2) -> void:
	game.focus = World.to_metres(at)
	game.altitude = 420.0
	game._update_camera()
	game._sync_units(0.0)

func click(at: Vector2, ctrl: bool) -> void:
	for pressed in [true,false]:
		var event := InputEventMouseButton.new()
		event.position = at
		event.button_index = MOUSE_BUTTON_LEFT
		event.pressed = pressed
		event.ctrl_pressed = ctrl
		root.push_input(event,true)

func button(at: Vector2, pressed: bool, ctrl: bool) -> void:
	var event := InputEventMouseButton.new()
	event.position = at
	event.button_index = MOUSE_BUTTON_LEFT
	event.pressed = pressed
	event.ctrl_pressed = ctrl
	root.push_input(event,true)

func drag(from: Vector2, to: Vector2) -> void:
	button(from,true,true)
	var motion := InputEventMouseMotion.new()
	motion.position = to
	root.push_input(motion,true)
	button(to,false,true)

func line_from(f: Forces, start: Vector2i, length: int) -> Array[Vector2i]:
	var cells: Array[Vector2i] = []
	for i in length:
		cells.append(start+Vector2i(i,0))
	return cells

func _run() -> void:
	game = load(ProjectSettings.get_setting("application/run/main_scene")).instantiate()
	root.add_child(game)
	current_scene = game
	game.set_physics_process(false)
	await process_frame
	var f: Forces = game.forces
	var view = game.production_view
	f._enemies.clear()
	game.set_fog(false)
	game.economy.gold = 1000.0
	var start := Vector2i(-1,-1)
	for x in range(8,16):
		for y in range(6,14):
			var ok := true
			var base := Field.fine_key(Field.center_of(Vector2i(x,y)))
			for cell in line_from(f,base,3):
				ok = ok and f.work_error("trench",Field.key_center(cell)) == ""
			if ok and start.x < 0: start = base
	check(start.x >= 0,"A three-piece trench line fits near the outpost")
	var cells := line_from(f,start,3)
	var eng := f.add_product("engineer",Field.key_center(start)+Vector2(-60,0))
	game.select_unit(eng)
	frame_at(Field.key_center(cells[1]))
	view.begin_placing("trench")
	var gold: float = game.economy.gold
	var cost := float(Data.WORKS.trench.cost)*Field.PIECE_FRACTION

	# Plain click still digs a single trench; a Ctrl-click starts a length instead.
	button(game.screen_position(Field.key_center(cells[0])),true,true)
	check(view.drag_line and view.wall_anchor == cells[0] and view.placing == "trench" and f.work_sites.is_empty(),"Ctrl-press anchors a trench length without spending")
	view.hover(game.screen_position(Field.key_center(cells[2])))
	check(view.wall_preview == cells and view.ghost_work.get_child_count() == 3 and view.ghost_footprint.material_override.albedo_color.g > 0.8,"Ghost shows three green sections")
	button(game.screen_position(Field.key_center(cells[2])),false,true)
	check(view.placing == "trench" and not view.drag_line and cells.all(func(c): return f.work_sites.get(c,{}).get("kind","") == "trench"),"Dragging places three trench sites and keeps the trench in hand")
	check(is_equal_approx(game.economy.gold,gold-3.0*cost),"Charged once per section")
	check(f._units[eng].get("work_queue",[]).size() == 2,"Engineer queues the remaining sections")
	game._sync_units(0.0)
	check(cells.all(func(c): return view.work_nodes.has(c)),"All three sites are drawn")
	var second_start := Field.fine_key(Field.key_center(cells[0])+Vector2(0,-14))
	var second := Forces.wall_cells(second_start,second_start+Vector2i(7,0))
	if second.all(func(c): return f.work_error("trench",Field.key_center(c),"blue",false) == ""):
		var queued_before: int = f._units[eng].work_queue.size()
		drag(game.screen_position(Field.key_center(second[0])),game.screen_position(Field.key_center(second[-1])))
		check(f._units[eng].work_queue.size() == queued_before+8 and second.all(func(c): return f.work_sites.has(c)),"A second Ctrl-drag joins the end of the queue (%d queued)" % f._units[eng].work_queue.size())
		var extra: Vector2i = second[-1]+Vector2i(0,-4)
		button(game.screen_position(Field.key_center(extra)),true,true)
		button(game.screen_position(Field.key_center(extra)),false,true)
		check(f._units[eng].work_queue.size() == queued_before+9 and view.placing == "trench","Ctrl-click queues one more piece and keeps the trench in hand")
		for c in second+[extra]:
			f.work_sites.erase(c)
		f._units[eng].work_queue = f._units[eng].work_queue.slice(0,queued_before)
	view.cancel_placing()
	view.begin_placing("trench")

	# Sections finish one after another by the same engineer.
	for i in 3:
		until_idle(f,eng)
		ticks(f,float(Data.WORKS.trench.seconds)*Data.ENGINEER_WORK_TIME_SCALE*Field.PIECE_FRACTION+1.0)
	check(cells.all(func(c): return f.field.structures.get(c) == "trench"),"Whole length completes")
	check(not f._units[eng].has("work_queue") and not f._units[eng].has("work_queue_kind"),"Queue clears when done")
	var saved := Save.snapshot(game)
	check(Save.restore(game,saved) == "" and cells.all(func(c): return f.field.structures.get(c) == "trench"),"Length survives save/load")

	# Re-ordering over a finished length is refused without charge; plain click stays single.
	gold = game.economy.gold
	check(f.order_line("trench",eng,cells[0],cells[2],game.economy) == "This trench is already dug" and is_equal_approx(game.economy.gold,gold),"Existing trench is not charged twice")
	var other := Vector2i(-1,-1)
	for dy in [-60,60,-90,90]:
		var candidate := Field.fine_key(Field.key_center(start)+Vector2(0,dy))
		if other.x < 0 and f.work_error("trench",Field.key_center(candidate)) == "": other = candidate
	if other.x >= 0:
		frame_at(Field.key_center(other))
		game.select_unit(eng)
		view.begin_placing("trench")
		click(game.screen_position(Field.key_center(other)),false)
		check(f.work_sites.has(other) and f.work_sites.size() == 1 and view.wall_anchor == null,"Plain click still digs one section")

	game.free()
	if failures == 0:
		print("PASS: trench lengths through Ctrl-click, ghost, cost, queue, completion and save")
	quit(1 if failures else 0)

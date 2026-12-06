extends "res://tests/test_world_engineer_works.gd"
const Save = preload("res://world/world_save.gd")

func motion(at: Vector2) -> void:
	var event := InputEventMouseMotion.new()
	event.position = at
	root.push_input(event,true)

func capture(name: String) -> void:
	if not "render" in OS.get_cmdline_user_args(): return
	for i in 8: await process_frame
	await RenderingServer.frame_post_draw
	check(root.get_texture().get_image().save_png("res://planning/media/world-wall-"+name+".png") == OK,"Wall screenshot saved")

func find_line(f) -> Array[Vector2i]:
	for y in range(11,20):
		for x in range(10,25):
			var base := Field.fine_key(Field.center_of(Vector2i(x,y)))
			var cells: Array[Vector2i] = Forces.wall_cells(base,base+Vector2i(2,0))
			if cells.all(func(c): return World.passable(Field.key_center(c),"technical")) and f.line_error("wall",cells,Vector2i.RIGHT) == "" and World.passable(Field.key_center(cells[0])+Vector2(0,20),"technical"):
				return cells
	return []

func rule_edges() -> void:
	var f := Forces.new()
	f.theatre = true
	var goal := Field.fine_key(Forces.RAID_GOAL)
	var verified := false
	for side in 4:
		f.field.structures.clear()
		for x in range(-6,7):
			for y in range(-6,7):
				if absi(x) == 6 or absi(y) == 6: f.field.structures[goal+Vector2i(x,y)] = "wall"
		var gap := goal+([Vector2i(-1,-6),Vector2i(-1,6),Vector2i(-6,-1),Vector2i(6,-1)][side] as Vector2i)
		var axis := Vector2i.RIGHT if side < 2 else Vector2i.DOWN
		var cells: Array[Vector2i] = [gap,gap+axis]
		for cell in cells: f.field.structures.erase(cell)
		if cells.any(func(c): return f.work_error("wall",Field.key_center(c),"blue",false) != ""): continue
		var before: Dictionary = f.field.structures.duplicate()
		check(f.line_error("wall",cells,axis).contains("seal"),"Whole line cannot close the last two gaps even when each section is valid alone")
		check(f.field.structures == before,"Line validation restores structures after checking combined barrier")
		f.work_sites[cells[1]] = {"kind":"wall","side":"blue","axis":axis}
		check(f.line_error("wall",[cells[0]],axis).contains("seal"),"Pending paid walls count toward the no-seal check")
		verified = true
		break
	check(verified,"Tested a real two-gap outpost barrier")
	f.field.structures.clear()
	f.work_sites.clear()
	check(f.line_error("wall",[Field.fine_key(Vector2(-5,-5))],Vector2i.RIGHT).contains("Stonecross"),"Out-of-district section rejected")

func _run() -> void:
	rule_edges()
	game = load(ProjectSettings.get_setting("application/run/main_scene")).instantiate()
	root.add_child(game)
	current_scene = game
	game.set_physics_process(false)
	await process_frame
	var f = game.forces
	var view = game.production_view
	var cells := find_line(f)
	check(cells.size() == 3,"Found buildable wall fixture")
	if cells.is_empty():
		quit(1)
		return
	var start := Field.key_center(cells[0])
	var end := Field.key_center(cells[-1])
	var id: String = f.add_product("engineer_technical",start+Vector2(0,20))
	game.focus = World.to_metres(start.lerp(end,0.5)+Vector2(0,10))
	game.altitude = 150.0
	game.set_fog(false)
	game._update_camera()
	game._sync_units(0.0)
	mouse(game.screen_position(f._units[id].position),MOUSE_BUTTON_LEFT)
	check(game.selected_id == id,"Map click selects engineer")
	view.work_buttons.wall.pressed.emit()
	var gold: float = game.economy.gold
	mouse(game.screen_position(start),MOUSE_BUTTON_LEFT)
	check(view.wall_anchor == cells[0] and f.work_sites.is_empty() and game.economy.gold == gold,"Start click reserves nothing and charges nothing")
	motion(game.screen_position(end+Vector2(0,0.3)))
	check(view.wall_preview == cells and view.ghost.visible,"Mouse motion previews a straight snapped three-section line")
	check(view.ghost_label.text.contains("5g"),"Preview quotes whole line")
	var size: Vector2 = view.ghost_footprint.mesh.size
	check(size.x > 12.0 and size.x < 20.0 and size.y < 1.0,"Wall footprint is a narrow model-sized strip: %s" % [size])
	await capture("preview")
	mouse(game.screen_position(end),MOUSE_BUTTON_RIGHT)
	check(view.placing == "" and view.wall_anchor == null and not view.ghost.visible and f.work_sites.is_empty() and game.economy.gold == gold,"Right-click cancels unconfirmed line without charge")
	view.begin_placing("wall")
	mouse(game.screen_position(start),MOUSE_BUTTON_LEFT)
	var esc := InputEventKey.new()
	esc.keycode = KEY_ESCAPE
	esc.pressed = true
	root.push_input(esc,true)
	check(view.wall_anchor == null and view.placing == "","Escape clears start anchor")
	view.begin_placing("wall")
	mouse(game.screen_position(start),MOUSE_BUTTON_LEFT)
	game.economy.gold = 1.0
	motion(game.screen_position(end))
	mouse(game.screen_position(end),MOUSE_BUTTON_LEFT)
	check(f.work_sites.is_empty() and game.economy.gold == 1.0 and view.placing == "wall","Unaffordable whole line creates no partial sites or charge")
	game.economy.gold = gold
	f.field.structures[cells[1]] = "bunker"
	mouse(game.screen_position(end),MOUSE_BUTTON_LEFT)
	check(f.work_sites.is_empty() and game.economy.gold == gold,"Occupied interior rejects whole line atomically")
	f.field.structures.erase(cells[1])
	var building: String = view.production.add_building("barracks",Field.key_center(cells[1]),true)
	mouse(game.screen_position(end),MOUSE_BUTTON_LEFT)
	check(f.work_sites.is_empty() and game.economy.gold == gold,"Building inside line prevents placement")
	view.production.buildings.erase(building)
	mouse(game.screen_position(end),MOUSE_BUTTON_LEFT)
	check(f.work_sites.size() == 3 and is_equal_approx(game.economy.gold,gold-4.5) and view.placing == "","Normal end click reserves entire line and charges exactly once")
	check(f._units[id].work_queue == cells.slice(1),"Engineer queues remaining sections in line order")
	var saved: Dictionary = Save.snapshot(game)
	check(Save.restore(game,saved) == "" and f._units[id].work_queue == cells.slice(1),"In-progress wall queue restores")
	var old: Dictionary = saved.duplicate(true)
	old.version -= 1
	check(Save.restore(game,old) != "","Old development saves rejected")
	var elapsed := 0.0
	while not f.work_sites.is_empty() and elapsed < 180.0:
		f.step(0.25)
		elapsed += 0.25
	check(cells.all(func(c): return f.field.structures.get(c) == "wall") and not f._units[id].has("work_queue"),"Engineer travels and completes every queued section: %.1fs, %s" % [elapsed,f._units[id]])
	check(cells.all(func(c): return f.wall_axes.get(c) == Vector2i.RIGHT),"Finished horizontal directions retained")
	check(not f.field.clear_segment(start+Vector2(0,-30),start+Vector2(0,30)),"Completed wall blocks fire through the piece")
	game._sync_units(0.0)
	await capture("finished")
	saved = Save.snapshot(game)
	f.wall_axes.clear()
	check(Save.restore(game,saved) == "" and f.wall_axes.get(cells[1]) == Vector2i.RIGHT,"Finished wall orientation restores")
	var north_south: Array[Vector2i] = Forces.wall_cells(Vector2i(2,3),Vector2i(3,12))
	check(north_south.size() == 10 and north_south.all(func(c): return c.x == 2),"A near north-south drag snaps straight: %s" % [north_south])
	var slant: Array[Vector2i] = Forces.wall_cells(Vector2i(2,3),Vector2i(6,6))
	check(slant.size() == 8 and slant[0] == Vector2i(2,3) and slant[-1] == Vector2i(6,6) and range(1,8).all(func(i): return (slant[i]-slant[i-1]).length_squared() == 1),"An angled drag is an edge-connected chain: %s" % [slant])
	check(Forces.line_poses(slant).size() == 8 and Forces.line_poses(north_south).is_empty(),"Only angled lines are posed")
	var vertical: Array[Vector2i] = Forces.wall_cells(cells[0]+Vector2i(5,0),cells[0]+Vector2i(5,2))
	if f.line_error("wall",vertical,Vector2i.DOWN) == "":
		check(f.order_line("wall",id,vertical[0],vertical[-1],game.economy) == "","Vertical line accepted")
		check(f.work_sites[vertical[1]].axis == Vector2i.DOWN,"Vertical site direction recorded")
		game._sync_units(0.0)
		check(is_equal_approx(view.work_nodes[vertical[1]].root.rotation.y,PI/2.0),"Vertical sites rotate to line direction")
		var cost: float = game.economy.gold
		check(f.order_line("wall",id,vertical[0],vertical[-1],game.economy) == "" and game.economy.gold == cost,"Rejoining unfinished line does not charge again")
		check(f.submit_move(id,open_point(start+Vector2(0,40))) and not f._units[id].has("work_queue"),"Manual movement stops automatic wall queue")
		check(f.work_sites.size() == 3,"Moving away preserves paid unfinished sites")
	else: check(false,"Vertical fixture remains buildable")
	# Finished structures and placement footprints use compact actual model dimensions.
	for kind: String in ["wall","bunker","road","trench"]:
		var model: Node3D = view._work_model(kind)
		var bounds: AABB = view._model_bounds(model)
		check(minf(bounds.size.x,bounds.size.z) < (view.CELL_METRES*0.75 if kind == "bunker" else (16.0 if kind == "trench" else 10.0)),kind+" finished model is compact rather than cell-square")
		model.free()
	for kind: String in ["bunker","road"]:
		if kind == "road":
			var dozer: String = f.add_product("bulldozer",open_point(start+Vector2(0,45)))
			game.select_unit(dozer)
		else: game.select_unit(id)
		view.begin_placing(kind)
		var bounds: AABB = view._model_bounds(view.ghost_work)
		check(view.ghost_footprint.mesh.size.is_equal_approx(Vector2(bounds.size.x,bounds.size.z)),kind+" footprint matches actual model bounds")
		view.cancel_placing()
	# Render the compact works together through the normal world work renderer.
	if "render" in OS.get_cmdline_user_args():
		f.work_sites.clear()
		for index in 3:
			var cell := cells[0]+Vector2i(index,-2)
			if index == 0: f.field.structures[cell] = "bunker"
			elif index == 1: f.field.structures[cell] = "trench"
			else: f.field.road_cells[f.field.fine_key(f.field.center_of(cell))] = true
		game.select_unit(id)
		game.focus = World.to_metres(start+Vector2(20,-35))
		game.altitude = 360.0
		game.set_fog(false)
		game._update_camera()
		game._sync_units(0.0)
		view.begin_placing("bunker")
		view.hover(game.screen_position(start+Vector2(-20,-40)))
		await capture("compact-works")
	game.free()
	current_scene = null
	await process_frame
	if failures == 0: print("PASS: straight wall preview/clicks, atomic validation/cost, cancel, sequential engineer construction, resume/move interruption, directions/saves and compact model-sized work footprints")
	quit(1 if failures else 0)

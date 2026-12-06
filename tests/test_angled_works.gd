extends "res://tests/test_world_engineer_works.gd"

# Angled linear works (playtest item 11, 2026-11-27): a Ctrl-drag at an angle lays pieces turned onto the dragged
# line for walls, trenches, minefields and roads, through the normal world.
const Save = preload("res://world/world_save.gd")
const ActionBars = preload("res://world/action_bars.gd")

func button(at: Vector2, pressed: bool) -> void:
	var event := InputEventMouseButton.new()
	event.position = at
	event.button_index = MOUSE_BUTTON_LEFT
	event.pressed = pressed
	event.ctrl_pressed = true
	root.push_input(event,true)

func drag(from: Vector2, to: Vector2) -> void:
	button(from,true)
	var motion := InputEventMouseMotion.new()
	motion.position = to
	root.push_input(motion,true)
	button(to,false)

func frame_at(at: Vector2) -> void:
	game.focus = World.to_metres(at)
	game.altitude = 420.0
	game._update_camera()
	game._sync_units(0.0)

# A start cell from which a slanted line of this kind fits.
func slant_start(f: Forces, kind: String, skip: Array) -> Vector2i:
	for x in range(8,16):
		for y in range(6,14):
			var base := Field.fine_key(Field.center_of(Vector2i(x,y)))
			if skip.has(base): continue
			if Forces.wall_cells(base,base+Vector2i(5,3)).all(func(c): return f.work_error(kind,Field.key_center(c)) == ""):
				return base
	return Vector2i(-1,-1)

func _run() -> void:
	game = load(ProjectSettings.get_setting("application/run/main_scene")).instantiate()
	root.add_child(game)
	current_scene = game
	game.set_physics_process(false)
	await process_frame
	var f: Forces = game.forces
	var view = game.production_view
	f._units.clear()
	f._enemies.clear()
	game.set_fog(false)
	game.economy.gold = 5000.0
	var used: Array = []
	for kind in ["wall","trench","minefield","road"]:
		var start := slant_start(f,kind,used)
		check(start.x >= 0,"A slanted %s line fits near the outpost" % kind)
		if start.x < 0: continue
		used.append(start)
		var finish := start+Vector2i(5,3)
		var cells := Forces.wall_cells(start,finish)
		var builder := f.add_product("bulldozer",Field.key_center(start)+Vector2(-20,-6))
		game.select_unit(builder)
		frame_at(Field.key_center(cells[4]))
		view.begin_placing(kind)
		check(view.placing == kind,"The Bulldozer holds a %s: %s" % [kind,game.notice])
		button(game.screen_position(Field.key_center(start)),true)
		var motion := InputEventMouseMotion.new()
		motion.position = game.screen_position(Field.key_center(finish))
		root.push_input(motion,true)
		check(view.ghost_work != null and view.ghost_work.get_children().any(func(c): return absf(wrapf(c.rotation.y,-PI,PI)) > 0.2) or kind == "road",
			"The %s ghost is turned along the drag" % kind)
		button(game.screen_position(Field.key_center(finish)),false)
		var placed: Array = cells.filter(func(c): return f.work_sites.get(c,{}).get("kind","") == kind)
		check(placed.size() >= cells.size()-1 and placed.all(func(c): return f.piece_poses.has(c)),
			"The angled %s drag orders turned pieces (%d of %d): %s" % [kind,placed.size(),cells.size(),game.notice])
		view.cancel_placing()
		game._sync_units(0.0)
		var slope := (Field.key_center(finish)-Field.key_center(start)).angle()
		var pose: Dictionary = f.piece_poses.get(cells[2],{})
		check(absf(pose.get("angle",9.0)-slope) < 0.001 and view.work_nodes.has(cells[2]) and view.work_nodes[cells[2]].center == pose.get("at"),
			"The %s piece is drawn on the dragged line" % kind)
		if kind in ["wall","trench"] and view.work_nodes.has(cells[2]):
			check(is_equal_approx(view.work_nodes[cells[2]].root.rotation.y,-slope),"The %s model is turned %.2f" % [kind,-slope])
		# Showing build progress bars must not change the sites (playtest 2026-11-28: built diagonal roads stair-stepped).
		for cell in placed: f.work_sites[cell].attended = true
		var angles := placed.filter(func(c): return f.piece_poses.has(c)).size()
		ActionBars.collect(game)
		check(placed.filter(func(c): return f.piece_poses.has(c)).size() == angles,"Progress bars keep the %s angles" % kind)
		# Finish the line directly, then it keeps its angle without being rebuilt every frame.
		for cell in cells:
			if not f.work_sites.has(cell): continue
			f.work_sites.erase(cell)
			if kind == "road": f.field.road_cells[cell] = true
			else: f.field.structures[cell] = kind
		f._units.erase(builder)
		game._sync_units(0.0)
		var node: Node = view.work_nodes[cells[2]].root
		game._sync_units(0.0)
		check(view.work_nodes[cells[2]].root == node and not view.work_nodes[cells[2]].site,"The finished %s keeps one model" % kind)
		if kind == "wall":
			var middle := Field.key_center(cells[4])
			var across := Vector2.from_angle(slope).orthogonal()*8.0
			check(not f.field.clear_segment(middle-across,middle+across),"The slanted wall blocks fire across it")
		if kind == "trench":
			var run := World.to_metres(f.piece_poses[cells[2]].at if f.piece_poses.has(cells[2]) else Field.key_center(cells[2]))
			check(view.openings != null and view.openings.pieces.has(view.TrenchNetwork.cell_of(run)) and view.trench_net.distance(run) < 1.0,"The network draws and opens the angled run")
	var saved := Save.snapshot(game)
	var poses := f.piece_poses.duplicate(true)
	f.piece_poses.clear()
	check(not poses.is_empty() and Save.restore(game,saved) == "" and f.piece_poses == poses,"The angles survive a save")
	if "render" in OS.get_cmdline_user_args():
		frame_at(Field.key_center(used[1]+Vector2i(3,2)))
		game.altitude = 200.0
		game._update_camera()
		for i in 10:
			game._sync_units(0.0)
			await process_frame
		await RenderingServer.frame_post_draw
		var dir: String = OS.get_cmdline_user_args()[1]
		for i in used.size():
			game.focus = World.to_metres(Field.key_center(used[i]+Vector2i(3,2)))
			game._update_camera()
			for j in 10:
				game._sync_units(0.0)
				await process_frame
			await RenderingServer.frame_post_draw
			root.get_texture().get_image().save_png(dir+"/angled%d.png" % i)
	game.free()
	if failures == 0: print("PASS: angled walls, trenches, minefields and roads by Ctrl-drag, ghost, turned models, blocking, openings and saves")
	quit(1 if failures else 0)

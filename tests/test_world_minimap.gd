extends SceneTree

const World := preload("res://shared/world.gd")
const HIDDEN_ENEMY := "Minimap fog check"
var failures := 0
var game: Node

func check(ok: bool, message: String) -> void:
	if not ok:
		failures += 1
		printerr(message)

func click(at: Vector2) -> void:
	var event := InputEventMouseButton.new()
	event.position = at
	event.button_index = MOUSE_BUTTON_LEFT
	for pressed in [true,false]:
		event.pressed = pressed
		root.push_input(event,true)

func snap_minimap() -> void:
	if not "render" in OS.get_cmdline_user_args():
		return
	for i in 12:
		await process_frame
	await RenderingServer.frame_post_draw
	var image := root.get_texture().get_image()
	check(image.save_png("res://planning/media/world-minimap-updated.png") == OK,"Rendered planning/media/world-minimap-updated.png")
	game.select_unit(game.forces.snapshot_for("blue")[0].id)
	game._sync_units(0.0)
	game._refresh()
	await create_timer(0.25).timeout
	await RenderingServer.frame_post_draw
	check(root.get_texture().get_image().save_png("res://planning/media/world-minimap-selected.png") == OK,"Rendered selected marker alongside the command panel")

func _initialize() -> void:
	call_deferred("_run")

func _run() -> void:
	game = load(ProjectSettings.get_setting("application/run/main_scene")).instantiate()
	root.add_child(game)
	current_scene = game
	game.set_physics_process(false)
	for i in 3:
		await process_frame
	var minimap: Control = game.hud.get_node_or_null("WorldMinimap")
	check(minimap != null,"The HUD contains the world minimap")
	if minimap == null:
		game.free()
		quit(1)
		return
	# Square, in the bottom-right corner of the bottom bar; the command bar and footer stop short of it.
	var box: Rect2 = minimap.get_global_rect()
	var window: Vector2 = root.get_visible_rect().size
	check(is_equal_approx(box.size.x,box.size.y) and box.size.x >= 150.0,"The minimap is a square: %s" % box)
	check(box.end.x <= window.x and box.end.y <= window.y and box.end.x > window.x-20.0 and box.end.y > window.y-20.0,"It sits in the bottom-right corner: %s" % box)
	var map_area: Rect2 = minimap.call("_map_rect")
	check(is_equal_approx(map_area.size.x/map_area.size.y,4.0/6.75),"The theatre keeps its 4:6.75 aspect inside the square")
	game.select_unit(game.forces.snapshot_for("blue")[0].id)
	game.production_view.refresh()
	for i in 2:
		await process_frame
	var bar: Rect2 = game.production_view.panel.get_global_rect()
	check(game.production_view.panel.visible and bar.end.x < box.position.x,"The command bar ends left of the minimap: bar %s, map %s" % [bar,box])
	game.select_unit("")
	game.production_view.refresh()
	var terrain_texture: ImageTexture = minimap.get("terrain_texture")
	check(terrain_texture != null,"The minimap uses the baked terrain maps")
	if terrain_texture != null:
		var terrain_image := terrain_texture.get_image()
		check(terrain_image.get_size() == Vector2i(144,243),"Terrain overview keeps the theatre's 4:6.75 aspect")
		var lowest_luminance := INF
		var highest_luminance := -INF
		for y in terrain_image.get_height():
			for x in terrain_image.get_width():
				var color := terrain_image.get_pixel(x,y)
				var luminance := color.r*0.3+color.g*0.59+color.b*0.11
				lowest_luminance = minf(lowest_luminance,luminance)
				highest_luminance = maxf(highest_luminance,luminance)
		check(highest_luminance-lowest_luminance > 0.08,"Terrain colors vary across the baked map")
	check(minimap.call("friendly_positions").size() == game.forces.snapshot_for("blue").size(),
		"Every friendly unit is shown")
	check(minimap.call("building_positions").size() == game.forces.get("_world_buildings").size(),
		"Operational production buildings are shown")

	game.forces.add_garrison(HIDDEN_ENEMY,Vector2(880,900),100.0)
	game.forces._update_observations()
	var contacts: Array = minimap.call("visible_enemy_positions")
	check(not contacts.any(func(contact): return contact.id == HIDDEN_ENEMY),
		"An unobserved enemy is hidden by fog of war")
	var scout: String = game.forces.add_product("infantry",Vector2(830,900))
	game.forces._units[scout].sight = 100.0
	game.forces._update_observations()
	contacts = minimap.call("visible_enemy_positions")
	check(contacts.any(func(contact): return contact.id == HIDDEN_ENEMY),
		"An enemy appears after a friendly unit observes it")

	game.fit_theatre()
	for i in 15:
		await process_frame
	var outline: PackedVector2Array = minimap.call("camera_outline")
	check(outline.size() >= 3,"The camera's visible theatre footprint is outlined")
	var map_rect: Rect2 = minimap.call("_map_rect")
	check(is_equal_approx(map_rect.size.x/map_rect.size.y,World.BOUNDS.size.x/World.BOUNDS.size.y),
		"The minimap geometry preserves the theatre aspect")

	var old_focus: Vector2 = game.focus
	var click_local := map_rect.position+map_rect.size*Vector2(0.72,0.58)
	var target: Vector2 = minimap.call("local_to_theatre",click_local)
	var click_screen: Vector2 = minimap.get_global_transform_with_canvas()*click_local
	click(click_screen)
	await process_frame
	var camera_focus: Vector2 = World.from_metres(game.focus)
	check(camera_focus.distance_to(target) < 0.1,"Clicking the minimap moves the camera to the chosen point")
	check(not game.focus.is_equal_approx(old_focus),"The minimap click changes camera focus")
	# Right-click on the minimap sends the selected unit there without moving the camera.
	var mover: String = game.forces.snapshot_for("blue").filter(func(u): return u.kind == "rifle")[0].id
	game.select_unit(mover)
	var goal: Vector2 = game.forces._units[mover].position+Vector2(50,0)
	var goal_local: Vector2 = minimap.call("theatre_to_local",goal)
	var focus_before: Vector2 = game.focus
	var right := InputEventMouseButton.new()
	right.position = goal_local
	right.button_index = MOUSE_BUTTON_RIGHT
	right.pressed = true
	minimap.call("_gui_input",right)
	var ordered: Variant = game.forces._units[mover].destination
	check(ordered != null and Vector2(ordered).distance_to(goal) < 8.0,"Right-clicking the minimap orders the selected unit there (%s)" % [ordered])
	check(game.focus.is_equal_approx(focus_before),"A minimap right-click does not move the camera")
	for point: Vector2 in [World.BOUNDS.position,World.BOUNDS.get_center(),World.BOUNDS.end]:
		var local: Vector2 = minimap.call("theatre_to_local",point)
		check(point.distance_to(minimap.call("local_to_theatre",local)) < 0.01,"Map coordinates round-trip at edges and centre")
	var gutter_focus: Vector2 = game.focus
	click(minimap.get_global_transform_with_canvas()*Vector2(10,80))
	await process_frame
	check(game.focus.is_equal_approx(gutter_focus),"Clicking the compass/legend gutter does not pan the world")

	game.focus = World.to_metres(Vector2(480,270))
	game.altitude = 700.0
	game._update_camera()
	await create_timer(0.25).timeout
	var zoomed_outline: PackedVector2Array = minimap.get("_view_outline")
	check(zoomed_outline.size() >= 3,"The view outline refreshes after camera movement")

	# 360-degree camera yaw orbit, Total War-style Unit View, low-angle horizon far clip, minimap cone, and save/load.
	game.rotate_camera(PI*0.5)
	check(is_equal_approx(game.camera_yaw,PI*0.5),"rotate_camera updates camera_yaw")
	check(game.camera.position.x > game.focus.x+100.0,"90-degree yaw orbits camera east of focus")
	game.select_unit(mover)
	game.forces._units[mover].watch_direction = Vector2.RIGHT
	check(game.enter_unit_view(),"enter_unit_view activates on selected friendly unit")
	check(game.unit_view_id == mover and game.unit_view_button.button_pressed,"Unit View tracks selected unit and toggles HUD button")
	check(game.altitude < 10.0 and rad_to_deg(game.pitch()) <= 10.0,"Unit View drops to ground-level oblique battle sightline")
	check(game.camera.far <= 5000.0,"Low-angle Unit View engages dynamic 4.5 km horizon far-plane guard")
	check(game.camera.position.y >= game.height_at(Vector2(game.camera.position.x,game.camera.position.z))+2.4,"Ground clearance clamp keeps camera above terrain")
	var horizon_outline: PackedVector2Array = minimap.call("camera_outline")
	check(horizon_outline.size() >= 3,"Minimap camera outline stays valid when top rays point into the sky")
	var WorldSave = preload("res://world/world_save.gd")
	var snap: Dictionary = WorldSave.snapshot(game)
	game.reset_camera_angles()
	check(game.unit_view_id == "" and is_equal_approx(game.camera_yaw,0.0) and is_equal_approx(game.tilt,0.0),"reset_camera_angles clears Unit View, yaw and tilt")
	check(WorldSave.restore(game,snap) == "","Save/load restores camera yaw and Unit View state")
	check(game.unit_view_id == mover and not is_equal_approx(game.camera_yaw,0.0),"Restored save preserves Unit View target and yaw")
	click(click_screen)
	await process_frame
	check(game.unit_view_id == "","Clicking the minimap exits Unit View")
	game.reset_camera_angles()

	await snap_minimap()
	game.free()
	current_scene = null
	await process_frame
	if failures == 0:
		print("PASS: terrain minimap, friendly units, fog-aware enemies, buildings, view outline and click-to-pan")
	quit(1 if failures else 0)

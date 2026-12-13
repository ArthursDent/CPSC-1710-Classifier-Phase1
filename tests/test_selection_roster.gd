extends "res://tests/test_world_selection.gd"

const Icons = preload("res://world/product_icons.gd")

func settle() -> void:
	await process_frame
	await process_frame

func shot(label: String) -> void:
	if "render" not in OS.get_cmdline_user_args(): return
	for i in 8: await process_frame
	await RenderingServer.frame_post_draw
	check(root.get_texture().get_image().save_png("res://planning/media/world-selection-roster-%s.png" % label) == OK,"Rendered "+label)

func modified_click(at: Vector2, shift: bool) -> void:
	for pressed in [true,false]:
		var event := InputEventMouseButton.new()
		event.position = at
		event.button_index = MOUSE_BUTTON_LEFT
		event.pressed = pressed
		event.shift_pressed = shift
		root.push_input(event,true)

func bounds(roster) -> void:
	check(root.get_visible_rect().encloses(roster.get_global_rect()),"Selected-unit strip fits viewport")
	check(not roster.get_global_rect().intersects(game.production_view.panel.get_global_rect()),"Roster clears command panel")
	check(roster.get_global_rect().end.x <= game.hud.get_node("StockPanel").get_global_rect().position.x,"Roster clears stock/minimap")

func _run() -> void:
	game = load(ProjectSettings.get_setting("application/run/main_scene")).instantiate()
	root.add_child(game)
	current_scene = game
	game.set_physics_process(false)
	await settle()
	var f: Forces = game.forces
	f._units.clear()
	f._enemies.clear()
	game.set_fog(false)
	var base := open_point(Vector2(320,350))
	var ids: Array[String] = []
	var products := ["infantry","abrams","engineer","apache","miner","drone_infantry"]
	for i in products.size(): ids.append(f.add_product(products[i],open_point(base+Vector2(i%3*14,i/3*16))))
	game.focus = World.to_metres(base+Vector2(14,8))
	game.altitude = 440.0
	game._update_camera()
	game._sync_units(0.0)
	var roster = game.production_view.selection_roster
	check(not roster.visible,"Roster hidden without group selection")
	var low: Vector2 = game.screen_position(f._units[ids[0]].position)
	var high := low
	for id in ids:
		low = low.min(game.screen_position(f._units[id].position))
		high = high.max(game.screen_position(f._units[id].position))
	drag(low-Vector2(15,15),high+Vector2(15,15))
	await settle()
	check(game.selected_units().size() == ids.size() and roster.visible,"Normal box select shows mixed group")
	check(roster.entries.size() == ids.size() and roster.heading.text.ends_with("6"),"One card for each selected unit")
	for i in products.size():
		check(roster.entries.has(ids[i]) and roster.entries[ids[i]].button.icon == Icons.icon(products[i]),"Correct product icon: "+products[i])
	click(roster.entries[ids[1]].button.get_global_rect().get_center(),MOUSE_BUTTON_RIGHT)
	check(game.selected_units().size() == 6 and ids.all(func(id): return f._units[id].destination == null),"Right-clicking roster does not move the selected units")
	bounds(roster)
	await shot("mixed")
	check(roster.size.y <= 52 and roster.size.x < 420,"Six units fit a compact single row")
	click(roster.expand.get_global_rect().get_center(),MOUSE_BUTTON_LEFT)
	await settle()
	check(roster.formation_buttons.line.is_visible_in_tree(),"Formation picker expands")
	bounds(roster)
	click(roster.expand.get_global_rect().get_center(),MOUSE_BUTTON_LEFT)
	await settle()
	var saved := WorldSave.snapshot(game)
	roster.sync()
	check(WorldSave.snapshot(game) == saved,"HUD has no simulation/save state")
	var kept: Button = roster.entries[ids[0]].button
	f._units[ids[0]].hp = f._units[ids[0]].max_hp*0.25
	game._sync_units(0.0)
	check(roster.entries[ids[0]].button == kept and is_equal_approx(roster.entries[ids[0]].health.value,25.0),"Health updates without replacing buttons")
	# A real mouse press must survive several refreshes before release.
	var target: Button = roster.entries[ids[1]].button
	button(target.get_global_rect().get_center(),MOUSE_BUTTON_LEFT,true)
	for i in 3:
		game._refresh()
		await process_frame
	check(roster.entries[ids[1]].button == target,"Held card stays stable across refreshes")
	button(target.get_global_rect().get_center(),MOUSE_BUTTON_LEFT,false)
	await settle()
	check(game.selected_units() == [ids[1]] and not roster.visible,"Click icon selects one unit without a map order")
	check(f._units[ids[1]].destination == null,"HUD click does not issue world movement")
	check(WorldSave.restore(game,saved) == "","Group save restores")
	await settle()
	check(roster.visible and roster.entries.size() == 6,"Saved selection rebuilds roster")
	modified_click(roster.entries[ids[1]].button.get_global_rect().get_center(),true)
	await settle()
	check(not game.selected_units().has(ids[1]) and roster.entries.size() == 5,"Shift-click card removes just that unit")
	# Expose an isolated map target above the HUD before exercising map selection.
	f._units[ids[1]].position = base+Vector2(-60,-40)
	game.focus = World.to_metres(f._units[ids[1]].position+Vector2(0,45))
	game.altitude = 300.0
	game._update_camera()
	game._sync_units(0.0)
	await settle()
	check(game.pick_unit(game.screen_position(f._units[ids[1]].position)) == ids[1],"Map add target is isolated and pickable")
	modified_click(game.screen_position(f._units[ids[1]].position),true)
	await settle()
	check(game.selected_units().has(ids[1]) and roster.entries.size() == 6,"Map Shift-click adds icon back")
	game.set_control_group(2)
	game.select_unit(ids[0])
	game._sync_units(0.0)
	check(not roster.visible,"Single selection hides group strip")
	check(game.recall_control_group(2),"Control group recalls")
	await settle()
	check(roster.visible and roster.entries.size() == 6,"Control group rebuilds strip")
	var lost: String = game.selected_id
	f._units.erase(lost)
	game._sync_units(0.0)
	await settle()
	check(not roster.entries.has(lost) and roster.entries.size() == 5,"Lost lead disappears and surviving group remains")
	# Large groups remain one bounded row, with every unit reachable by scrolling.
	for i in 24:
		var id := f.add_product("technical",open_point(base+Vector2(70+i,20)))
		game.selected_group.append(id)
	game._sync_units(0.0)
	await settle()
	bounds(roster)
	check(roster.entries.size() == game.selected_units().size(),"Large group retains every icon")
	roster.scroll.scroll_horizontal = 100000
	await settle()
	var last: String = game.selected_units()[-1]
	check(roster.scroll.get_global_rect().encloses(roster.entries[last].button.get_global_rect()),"Last large-group icon can be scrolled into view")
	await shot("large")
	click(roster.entries[last].button.get_global_rect().get_center(),MOUSE_BUTTON_LEFT)
	await settle()
	check(game.selected_units() == [last],"Scrolled icon remains clickable")
	game.toggle_unit(ids[1])
	await settle()
	game.spectator_mode = true
	roster.sync()
	check(not roster.visible,"Spectator mode hides player roster")
	game.spectator_mode = false
	game.select_unit("")
	game.production_view.select(game.production_view.production.buildings.keys()[0])
	game._sync_units(0.0)
	check(not roster.visible,"Building selection hides unit roster")
	game.free()
	if failures == 0: print("PASS: mixed selected-unit HUD, icon input, stable refresh, health, losses, groups, saves and bounded scrolling")
	quit(1 if failures else 0)

extends "res://tests/test_world_selection.gd"

func chord(code: Key, ctrl := true, echo := false) -> void:
	for pressed in [true,false]:
		var event := InputEventKey.new()
		event.keycode = code
		event.physical_keycode = code
		event.ctrl_pressed = ctrl
		event.pressed = pressed
		event.echo = echo
		root.push_input(event,true)

func expect_ids(ids: Array, message: String) -> void:
	var actual: Array = game.selected_units().duplicate()
	var expected := ids.duplicate()
	actual.sort()
	expected.sort()
	check(actual == expected,message+": "+str(actual))

func _run() -> void:
	game = load(ProjectSettings.get_setting("application/run/main_scene")).instantiate()
	root.add_child(game)
	current_scene = game
	game.set_physics_process(false)
	await process_frame
	var f: Forces = game.forces
	f._units.clear()
	f._enemies.clear()
	var ids := {}
	for product: String in ["infantry","engineer","drone_infantry","technical","anti_armor","bmp2","apc","bradley","abrams","miner","bulldozer","engineer_technical","ew_vehicle","s300","uas_team_medium","uas_team_large","artillery_105","artillery_155","apache","chinook","f18"]:
		ids[product] = f.add_product(product,Vector2(320,350))
	ids["sa7_infantry"] = f.add_product("infantry",Vector2(330,350))
	check(f.equip_sa7(ids.sa7_infantry),"SA-7 infantry fixture equips its launcher")
	var far: String = f.add_product("infantry",Vector2(120,-200))
	f.add_enemy_product("infantry",Vector2(320,350))
	f.add_enemy_product("abrams",Vector2(320,350))
	f.add_enemy_product("apache",Vector2(320,350))
	game.economy.stockpiles["uas_small_isr"] = 1
	var uav: String = f.launch_drone(ids.drone_infantry,"isr")
	check(uav != "","Deployed UAV fixture launches")
	game.focus = World.to_metres(Vector2(320,350))
	game.altitude = 200.0
	game._update_camera()
	game._sync_units(0.0)
	chord(KEY_I)
	expect_ids([ids.infantry,ids.engineer,ids.drone_infantry,ids.sa7_infantry,far],"Ctrl+I includes all foot infantry across districts")
	check(game.pending_order == "" and game.production_view.selection_roster.entries.size() == 5,"Category selection updates icons and does not arm an order")
	var infantry_lead: String = game.selected_id
	chord(KEY_I)
	check(game.selected_id == infantry_lead,"Repeated selection preserves valid lead")
	game.begin_order("move")
	chord(KEY_C)
	expect_ids([ids.anti_armor,ids.bmp2,ids.apc,ids.bradley,ids.abrams],"Ctrl+C selects armored combat vehicles, excluding armored support and aircraft")
	check(game.pending_order == "","Ctrl+C cancels pending orders instead of arming capture")
	chord(KEY_D)
	expect_ids([ids.drone_infantry,ids.uas_team_medium,ids.uas_team_large,uav],"Ctrl+D selects operators and deployed UAVs, excluding crewed aviation")
	chord(KEY_R)
	expect_ids([ids.artillery_105,ids.artillery_155],"Ctrl+R selects all artillery")
	chord(KEY_B)
	expect_ids([ids.bulldozer],"Ctrl+B selects Construction Bulldozers")
	# Active site scoping: when a SiteRegistry is attached, category selection picks only units at the active site.
	var mock_site_a := {"id":ids.infantry,"home_site_id":"blue_north"}
	f._units[ids.infantry]["home_site_id"] = "blue_north"
	f._units[ids.sa7_infantry]["home_site_id"] = "blue_south"
	f._units[ids.engineer]["home_site_id"] = "blue_north"
	f._units[ids.drone_infantry]["home_site_id"] = "blue_south"
	f._units[far]["home_site_id"] = "blue_south"
	var reg = load("res://world/site_registry.gd").new()
	reg.active = "blue_north"
	f.site_fuel["blue_north"] = {"seconds":0.0,"empty":false}
	game.registry = reg
	chord(KEY_I)
	expect_ids([ids.infantry,ids.engineer],"Site-scoped Ctrl+I selects only active site blue_north infantry (%s)" % str(mock_site_a.id))
	f._units[ids.bulldozer]["home_site_id"] = "blue_south"
	chord(KEY_B)
	check(game.selected_units().is_empty(),"Site-scoped Ctrl+B excludes south Bulldozer when north site active")
	check(game.player_bulldozers().is_empty() and game.cycle_bulldozer() == "","Site-scoped Bulldozer shortcut also excludes south Bulldozer when north site active")
	f._units[ids.bulldozer]["home_site_id"] = "blue_north"
	check(game.cycle_bulldozer() == ids.bulldozer,"Bulldozer shortcut cycles active north site Bulldozer cleanly")
	f.site_fuel.clear()
	game.registry = null
	chord(KEY_H)
	expect_ids([ids.apache,ids.chinook,ids.f18],"Ctrl+H selects crewed aviation, including landed aircraft")
	var saved := WorldSave.snapshot(game)
	game.select_unit(ids.infantry)
	check(WorldSave.restore(game,saved) == "","Category selection uses ordinary save state")
	expect_ids([ids.apache,ids.chinook,ids.f18],"Category-selected group restores")
	chord(KEY_I,false)
	expect_ids([ids.apache,ids.chinook,ids.f18],"Plain I does not select infantry")
	chord(KEY_C,false)
	check(game.pending_order == "" and game.notice.contains("infantry"),"Plain C runs Get Cover (refused for aviation)")
	# Mixed group Ctrl+I -> C flow: Ctrl+I filters a mixed selection to its infantry first, then C orders cover.
	game.select_unit(ids.infantry)
	game.selected_group.assign([ids.infantry,ids.engineer,ids.abrams])
	chord(KEY_I)
	expect_ids([ids.infantry,ids.engineer],"Ctrl+I filters a mixed group down to its infantry first")
	chord(KEY_C,false)
	check(game.notice.begins_with("Get Cover:"),"Plain C orders Get Cover on filtered infantry: "+game.notice)
	chord(KEY_I)
	expect_ids([ids.infantry,ids.engineer,ids.drone_infantry,ids.sa7_infantry,far],"Second Ctrl+I on pure infantry expands to all site infantry")
	game.select_unit(ids.apache)
	game.selected_group.assign([ids.apache,ids.chinook,ids.f18])
	chord(KEY_I,true,true)
	expect_ids([ids.apache,ids.chinook,ids.f18],"Key repeat does not retrigger selection")
	game.spectator_mode = true
	chord(KEY_I)
	expect_ids([ids.apache,ids.chinook,ids.f18],"Spectator mode ignores player category shortcuts")
	game.spectator_mode = false
	game.select_unit(ids.bulldozer)
	game._sync_units(0.0)
	game.production_view.begin_placing("trench")
	var facing: Vector2i = game.production_view.work_facing
	chord(KEY_R)
	expect_ids([ids.artillery_105,ids.artillery_155],"Ctrl+R works while placing a work")
	check(game.production_view.placing == "" and game.production_view.work_facing == facing,"Ctrl+R cancels preview and does not rotate it")
	f._units.erase(ids.artillery_105)
	f._units.erase(ids.artillery_155)
	game._sync_units(0.0)
	chord(KEY_R)
	check(game.selected_units().is_empty() and game.notice.contains("No artillery"),"Empty category clears selection with feedback")
	game.free()
	if failures == 0: print("PASS: category Ctrl shortcuts, exact friendly groups, global reach, icons, orders, modifiers, save and spectator behavior")
	quit(1 if failures else 0)

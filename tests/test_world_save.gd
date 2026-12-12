extends SceneTree

# Merge stage 7: one save for the whole world. A save taken mid-game (queues,
# a moving unit, a raid in progress, spent gold) restores exactly, and play
# continues identically to a game that never reloaded.
const Production = preload("res://campaign/production.gd")
const WorldSave = preload("res://world/world_save.gd")
const PATH := "user://test_world_save.dat"
var failures := 0
var game

func check(ok: bool, message: String) -> void:
	if not ok:
		failures += 1
		printerr(message)

func _initialize() -> void:
	call_deferred("_run")

func step(seconds: float) -> void:
	for i in roundi(seconds*60):
		game._physics_process(1.0/60)

func state() -> String:
	var data := WorldSave.snapshot(game)
	data.erase("camera")
	return var_to_str(data)

func _open() -> void:
	game = load(ProjectSettings.get_setting("application/run/main_scene")).instantiate()
	root.add_child(game)
	current_scene = game
	game.set_physics_process(false)
	await process_frame

func _run() -> void:
	await _open()
	await research_world()
	await ammo_world()
	game.forces.research.blue.completed.specialist = true # This fixture exercises already unlocked launcher queues.
	# Build up a busy mid-game state.
	var view = game.production_view
	var barracks_id: String = view.production.add_building("barracks",Vector2(300,333),true)
	var factory_id: String = view.production.add_building("vehicle_factory",Vector2(340,333),true)
	var uav_id: String = view.production.add_building("uav_factory",Vector2(380,333),true)
	view.production.buildings[uav_id].uav_level = 2
	view.production.queue_upgrade(uav_id,"uav_level",3,17.0,1000.0)
	view.production.buildings[uav_id].uas_small_isr_progress = 0.75
	view.sync(0.0)
	var barracks: Dictionary = view.production.buildings[barracks_id]
	var factory: Dictionary = view.production.buildings[factory_id]
	barracks.hp = 277.0
	game.economy.gold = 900.0
	game.economy.stockpiles.steel = 1
	view.select(barracks.id)
	view.queue_product("infantry")
	view.queue_product("engineer")
	view.select(factory.id)
	view.queue_product("technical")
	game.forces.field.place("bunker",Vector2(300,330))
	var tech: String = game.forces.add_product("technical",Vector2(220,280))
	game._sync_units(0.0)
	game.forces.submit_move(tech,Vector2(330,320))
	game.forces.raid()
	step(12.0)
	view.production.buildings[uav_id].queue[0].remaining = 5.0
	game.economy.stockpiles.uas_small_isr = 9
	game.focus = Vector2(1000,2000)
	game.altitude = 640.0
	game.tilt = 20.0
	game.selected_id = tech
	var enemies_alive: int = game.forces._enemies.size()
	check(game.forces.raiding and enemies_alive >= 3,"A raid is in progress when saving")
	check(game.diplomacy.negotiate("steel",game.economy) == "","Supplier agreements use the saved economy")
	game.economy.stockpiles.steel = 7
	check(game.diplomacy.order_import("steel",10,game.economy,game.forces) == "","A pending import is added before saving")
	view.select(barracks.id)
	check(view.production.queue_javelin_infantry(barracks.id,game.economy),
		"A queued Javelin infantry order is present before saving")
	game.selected_id = tech
	var trainee_id: String = game.forces.add_product("infantry",barracks.position+Vector2(30,0))
	check(view.production.start_javelin_training(trainee_id,game.forces,game.economy) == "",
		"An in-progress Javelin rearm is present before saving")
	var equipped_id: String = game.forces.add_product("infantry",barracks.position+Vector2(-30,0))
	check(game.forces.equip_javelin(equipped_id),"A Javelin-equipped unit is present before saving")
	check(game.save_game(PATH),"Saving writes the file")
	# A folder where the temporary file belongs makes the next write fail.
	var kept := FileAccess.get_file_as_bytes(PATH)
	DirAccess.make_dir_absolute(PATH+".tmp")
	check(not WorldSave.write({"version":0},PATH) and FileAccess.get_file_as_bytes(PATH) == kept,"A failed write keeps the previous save")
	DirAccess.remove_absolute(PATH+".tmp")
	check(WorldSave.write({"version":0},PATH) and FileAccess.get_file_as_bytes(PATH) != kept and not FileAccess.file_exists(PATH+".tmp"),"A good write replaces the save and leaves no temporary file")
	game.forces._units[tech]["move_cohort"] = 7
	check(game.save_game(PATH),"Saving over an existing save works")
	var saved := state()
	var roster_ids: Array = game.forces.snapshot_for("blue").map(func(u): return u.id)

	# Reference future: carry on without reloading.
	step(30.0)
	var future := state()
	check(future != saved,"Play changes the state")

	# Rewind to the save and compare, view by view.
	game.forces._next_cohort = 1 # As in a freshly started game.
	check(game.load_game(PATH),"Loading succeeds")
	check(game.forces.alloc_move_cohort() == 8,"A new group move cannot join a saved group")
	check(state() == saved,"Loaded state equals the saved state")
	check(game.focus == Vector2(1000,2000) and is_equal_approx(game.altitude,640.0) and is_equal_approx(game.tilt,20.0) and game.selected_id == tech,"Camera and selection restored")
	check(game.unit_nodes.keys().size() == roster_ids.size() and roster_ids.all(func(id): return game.unit_nodes.has(id)),"Every unit has a rebuilt view")
	check(view.nodes.size() == view.production.buildings.size(),"Every building has a rebuilt view")
	check(view.production.buildings[barracks.id].queue.size() == 3
		and view.production.buildings[barracks.id].queue[2].get("upgrade","") == "javelin"
		and view.production.buildings[factory.id].queue.size() == 1,"Queues and Javelin order restore with their timers")
	check(view.production.buildings[barracks.id].hp == 277.0 and view.production.buildings[barracks.id].armor == 0.0,
		"Building damage and zero armor restore exactly: %s" % view.production.buildings[barracks.id])
	check(view.production.buildings[uav_id].uav_level == 2
		and is_equal_approx(Production.upgrade_remaining(view.production.buildings[uav_id],"uav_level"),5.0)
		and is_equal_approx(game.economy.stockpiles.uas_small_isr,9.0),
		"UAV Factory upgrade progress and drone stock restore exactly: %s, stock %d" % [
			view.production.buildings.get(uav_id,{}),game.economy.stockpiles.uas_small_isr])
	check(is_equal_approx(game.forces._units[trainee_id].javelin_training_remaining,30.0)
		and game.forces._units[trainee_id].javelin_barracks == barracks_id
		and game.forces._units[equipped_id].get("javelin",false)
		and is_equal_approx(game.forces._units[equipped_id].secondary.armor_pen,1.0),
		"Javelin rearm progress, Barracks assignment and equipped weapon restore exactly")
	check(game.forces.field.structures.has(game.forces.field.cell_at(Vector2(300,330))),"Bunker restored")
	check(game.forces.raiding and game.forces._enemies.size() == enemies_alive,"Raid restored")
	check(game.forces._neutrals.size() == 4 and game.economy.stockpiles.steel == 7
		and game.economy.stockpiles.uas_small_isr == 9
		and game.diplomacy.agreements.steel and game.diplomacy.orders.size() == 1,
		"Neutral trucks, stockpiles, supplier agreements and orders are restored: %d / %s / %s" % [
			game.forces._neutrals.size(),game.economy.stockpiles,game.diplomacy.export_state()])
	await process_frame
	step(30.0)
	check(state() == future,"After loading, the next 30 s play out identically to the game that never reloaded")

	# Refusals leave the game untouched.
	var before := state()
	for case in [["missing",null],["garbage text","not a save at all"],["old version",{"version":0}],["incomplete",{"version":WorldSave.VERSION}],["wrong type",[1,2,3]]]:
		var path := "user://test_world_save_bad.dat"
		if case[1] != null:
			var f := FileAccess.open(path,FileAccess.WRITE)
			f.close()
			if case[1] is String:
				var raw := FileAccess.open(path,FileAccess.WRITE)
				raw.store_string(case[1])
			else:
				WorldSave.write(case[1],path)
		else:
			DirAccess.remove_absolute(path)
		check(WorldSave.load_into(game,path) != "","Bad save is refused: %s" % case[0])
	check(state() == before,"Refused loads change nothing")
	check(not game.load_game("user://no_such_save.txt") and game.notice.begins_with("Load failed"),"Missing save is reported to the player")

	# HUD and keys.
	DirAccess.remove_absolute(ProjectSettings.globalize_path(WorldSave.PATH))
	game.save_button.pressed.emit()
	check(FileAccess.file_exists(WorldSave.PATH) and game.notice == "Game saved","Save button writes the default save")
	game.economy.gold = 5.0
	var key := InputEventKey.new()
	key.keycode = KEY_F9
	key.pressed = true
	game._unhandled_input(key)
	check(game.economy.gold != 5.0 and game.notice == "Game loaded","F9 loads the default save")
	DirAccess.remove_absolute(ProjectSettings.globalize_path(WorldSave.PATH))
	DirAccess.remove_absolute(ProjectSettings.globalize_path(PATH))
	game.free()
	current_scene = null
	await process_frame
	if failures == 0:
		print("PASS: world save round-trips units, enemies, neutral trucks, stockpiles, diplomacy, buildings, queues, economy and camera; reload plays on identically; bad saves refused")
	quit(1 if failures else 0)

func research_world() -> void:
	var view = game.production_view
	var f = game.forces
	var p = view.production
	game.economy.gold = 10000
	var spot := Vector2.INF
	for y in range(280,401,20):
		for x in range(200,401,20):
			var at := Vector2(x,y)
			if p.placement_error("research_facility",at,null,1000) == "":
				spot = at
				break
		if spot.is_finite(): break
	check(spot.is_finite(),"Research facility has a legal building site")
	var lab: String = p.place("research_facility",spot,game.economy)
	check(lab != "" and p.buildings[lab].build_remaining == 60,"Facility uses normal paid construction")
	p.buildings[lab].build_remaining = 0
	f.set_world_buildings(p.buildings)
	view.sync(0)
	view.select(lab)
	view.refresh()
	view.cards.get_node("ResearchTree").pressed.emit()
	check(view.research_panel.visible and view.research_panel.rows.size() == preload("res://campaign/research.gd").NODES.size(),"Facility opens every research node")
	var panel = view.research_panel
	panel.branches.current_tab = 1
	panel.refresh()
	check(panel.rows.woodland_mobility.visible and not panel.rows.machine_gun.visible,"Vehicles tab isolates the vehicle branch")
	panel.rows.woodland_mobility.pressed.emit()
	game._physics_process(0.5)
	var vehicle_save: Dictionary = WorldSave.snapshot(game)
	f.research.blue.progress.clear()
	f.research.blue.select("")
	check(WorldSave.restore(game,vehicle_save) == "" and f.research.blue.active == "woodland_mobility" and f.research.blue.progress.woodland_mobility == 0.5,"Vehicle project and fractional progress survive world save/load")
	view.open_research()
	panel.branches.current_tab = 0
	panel.refresh()
	view.research_panel.rows.machine_gun.pressed.emit()
	game._physics_process(0.5)
	check(is_equal_approx(f.research.blue.progress.get("machine_gun",0),0.5),"World tick advances selected research")
	check(f.research.blue.progress.woodland_mobility == 0.5,"Switching to infantry retains vehicle project progress")
	panel.branches.current_tab = 1
	panel.refresh()
	panel.rows.woodland_mobility.pressed.emit()
	game._physics_process(0.5)
	for i in 59: game._physics_process(1.0)
	panel.refresh()
	check(f.research.blue.has("woodland_mobility") and not f.research.red.has("woodland_mobility") and panel.rows.woodland_mobility.disabled,"Vehicle research completes for its faction through world controls")
	var complete_save: Dictionary = WorldSave.snapshot(game)
	f.research.blue.completed.erase("woodland_mobility")
	check(WorldSave.restore(game,complete_save) == "" and f.research.blue.has("woodland_mobility"),"Completed vehicle research survives world save/load")
	var saved: Dictionary = WorldSave.snapshot(game)
	var bad := saved.duplicate(true)
	bad.research.blue.progress.machine_gun = -1
	check(WorldSave.restore(game,bad) == "Invalid research progress" and f.research.blue.progress.machine_gun == 0.5,"Malformed research save rejected before mutation")
	view.research_panel.hide()
	if "render" in OS.get_cmdline_user_args():
		game.focus = preload("res://shared/world.gd").to_metres(spot)
		game.altitude = 220
		game._update_camera()
		game.set_fog(false)
		view.select(lab)
		for i in 8: await process_frame
		await RenderingServer.frame_post_draw
		root.get_texture().get_image().save_png("res://outputs/research-facility.png")
		view.open_research()
		panel.branches.current_tab = 0
		panel.refresh()
		for i in 8: await process_frame
		await RenderingServer.frame_post_draw
		root.get_texture().get_image().save_png("res://outputs/infantry-research.png")
		panel.branches.current_tab = 1
		panel.refresh()
		for i in 8: await process_frame
		await RenderingServer.frame_post_draw
		root.get_texture().get_image().save_png("res://outputs/vehicle-research/research-tree.png")
		panel.branches.current_tab = 0
		view.research_panel.hide()
	var barracks: String = view.production.add_building("barracks",spot+Vector2(25,0),true)
	f.set_world_buildings(view.production.buildings)
	var rifle: String = f.add_product("infantry",spot+Vector2(25,5))
	f.research.blue.completed.machine_gun = true
	f.research.blue.select("")
	game.select_unit(rifle)
	view.open_research(rifle)
	view.research_panel.actions.machine_gun.pressed.emit()
	check(f._units[rifle].equipment_order.item == "machine_gun","Equipment panel purchases a squad machine gun")
	f.research.blue.completed.sniper = true
	var sniper_host: String = f.add_product("infantry",spot+Vector2(22,8))
	var sniper_team: String = f.add_product("sniper_team",spot+Vector2(22,10))
	check(f.attach_sniper(sniper_team,sniper_host) == "","Three-person Sniper Team attaches in the world")
	f.research.blue.combat_score = 500
	f.research.blue.active = "raider"
	f.research.blue.progress.raider = 0.5
	var equipped_save: Dictionary = WorldSave.snapshot(game)
	f._units[rifle].erase("equipment_order")
	f.research.blue.select("")
	f.research.blue.progress.clear()
	check(WorldSave.restore(game,equipped_save) == "" and f._units[rifle].equipment_order.remaining == 30,"Pending equipment training survives world save/load")
	check(f.research.blue.active == "raider" and is_equal_approx(f.research.blue.progress.raider,0.5),"World save restores active project and fractional progress")
	check(not view.research_panel.visible,"Loading closes stale research controls")
	check(f._units[sniper_team].sniper_host == sniper_host and f._units[sniper_host].sniper_team == sniper_team and f._units[sniper_team].members == 3,"Save/load preserves both sides of the Sniper Team attachment")
	if "render" in OS.get_cmdline_user_args():
		view.open_research(rifle)
		for i in 8: await process_frame
		await RenderingServer.frame_post_draw
		root.get_texture().get_image().save_png("res://outputs/infantry-equipment.png")
		view.research_panel.hide()
		game.select_unit(sniper_team)
		game.focus = preload("res://shared/world.gd").to_metres(f._units[sniper_team].position)
		game.altitude = 90
		game._update_camera()
		game._sync_units(0.0)
		for i in 8: await process_frame
		await RenderingServer.frame_post_draw
		root.get_texture().get_image().save_png("res://outputs/sniper-team.png")
	view.research_panel.hide()
	f._units.erase(rifle)
	f._units.erase(sniper_host)
	f._units.erase(sniper_team)
	view.production.buildings.erase(barracks)
	view.production.buildings.erase(lab)
	f.research.blue.import_state({"active":"","progress":{},"completed":{},"combat_score":0.0})
	f.set_world_buildings(view.production.buildings)
	view.reset()

func ammo_world() -> void:
	var view = game.production_view
	var f = game.forces
	var spot := Vector2(228,312)
	var bmf: String = view.production.add_building("basic_munitions_facility",spot,true)
	check(view.production.set_ammo_slider(bmf,"ammo_bullets",60) == "","Basic Munitions Facility slider updates in world")
	var cache_id: String = view.production.add_building("ammo_cache",spot+Vector2(18,0),true)
	f.set_world_buildings(view.production.buildings)
	var squad_id: String = f.add_product("infantry",spot+Vector2(18,6))
	game.select_unit(squad_id)
	view.refresh()
	check(view.drone_buttons.has("build_ammo_cache") and view.drone_buttons.has("auto_resupply") and view.drone_buttons.has("deposit_ammo"),"Selected ground unit exposes ammo cache, auto-resupply and deposit controls")
	var start_bullets := int(f._units[squad_id].basic_ammo.ammo_bullets)
	check(start_bullets > 0,"World infantry spawns with individual bullets")
	view.drone_buttons.deposit_ammo.pressed.emit()
	var cached := int(view.production.buildings[cache_id].get("stores",{}).get("ammo_bullets",0))
	check(cached > 0 and int(f._units[squad_id].basic_ammo.ammo_bullets) == start_bullets-cached,"Deposit button transfers squad bullets into nearby Ammo Cache")
	f._units[squad_id].basic_ammo.ammo_bullets = 10
	game._refresh()
	check(f.low_ammo(f._units[squad_id]) and game.hover_text(f._units[squad_id]).contains("[LOW]"),"Low ammo triggers warning on unit hover card")
	view.drone_buttons.auto_resupply.pressed.emit()
	check(f._units[squad_id].auto_resupply == false,"Auto-resupply button toggles state")
	var saved_ammo := WorldSave.snapshot(game)
	check(int(saved_ammo.version) == WorldSave.VERSION,"Ammunition save uses current development version")
	f._units[squad_id].basic_ammo.ammo_bullets = 0
	f._units[squad_id].auto_resupply = true
	view.production.set_ammo_slider(bmf,"ammo_bullets",20)
	view.production.buildings[cache_id].stores.ammo_bullets = 0
	check(WorldSave.restore(game,saved_ammo) == "","Current world save restores ammunition state")
	check(int(f._units[squad_id].basic_ammo.ammo_bullets) == 10 and f._units[squad_id].auto_resupply == false,"Unit bullet count and auto-resupply toggle survive save/load")
	check(int(view.production.ammo_allocation(bmf).ammo_bullets) == 60 and int(view.production.buildings[cache_id].stores.ammo_bullets) == cached,"Facility slider allocation and Ammo Cache stored rounds survive save/load")
	f._units.erase(squad_id)
	view.production.buildings.erase(bmf)
	view.production.buildings.erase(cache_id)
	f.set_world_buildings(view.production.buildings)
	game.select_unit("")
	view.reset()

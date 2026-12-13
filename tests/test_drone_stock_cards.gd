extends SceneTree

# Drone Infantry panel: every launch card shows its stock and has a short tooltip.
var failures := 0
var game

func check(ok: bool, message: String) -> void:
	if not ok:
		failures += 1
		printerr(message)

func _initialize() -> void:
	call_deferred("_run")

func _run() -> void:
	game = load(ProjectSettings.get_setting("application/run/main_scene")).instantiate()
	root.add_child(game)
	current_scene = game
	game.set_physics_process(false)
	await process_frame
	var view = game.production_view
	var squad: String = game.forces.add_product("drone_infantry",Vector2(222,350))
	for role in ["isr","fpv"]:
		for size in ["small","medium","large"]:
			game.economy.stockpiles[game.forces.drone_spec(role,size).stock] = 3
	game.select_unit(squad)
	await process_frame
	view.refresh()
	check(view.mode() == "drone_squad","Drone Infantry opens the drone panel (mode %s)" % view.mode())
	var texts := {}
	for key in view.drone_buttons:
		texts[key] = view.drone_buttons[key].text
	check(texts.has("isr_small") and texts.has("fpv_small"),"Small cards remain: %s" % [texts.keys()])
	check(["isr_medium","isr_large","fpv_medium","fpv_large"].all(func(k): return not texts.has(k)),"No Medium/Large cards on Drone Infantry: %s" % [texts.keys()])
	check(view.drone_buttons.fpv_small.tooltip_text.length() < 50,"Short tooltip: "+view.drone_buttons.fpv_small.tooltip_text)
	check(texts.isr_small.contains("Stock 3") and texts.fpv_small.contains("Stock 3"),"Small cards show their stock: %s" % [texts])
	game.economy.stockpiles[game.forces.drone_spec("isr","small").stock] = 0
	view.refresh()
	check(view.drone_buttons.isr_small.disabled,"Small ISR disables with no stock")
	var f = game.forces
	var p = view.production
	var factory: String = p.add_building("uav_factory",Vector2(245,350),true)
	p.buildings[factory]["held"] = {"uas_small_isr":2}
	f.set_world_buildings(p.buildings)
	view.refresh()
	check(not view.drone_buttons.isr_small.disabled and view.drone_buttons.isr_small.text.contains("Stock 2"),"Launch card includes same-site factory output before hauling")
	view.drone_buttons.isr_small.pressed.emit()
	var launched: String = f._units[squad].drones.get("isr","")
	check(launched != "" and p.Hauling.held(p.buildings[factory],"uas_small_isr") == 1 and game.economy.stockpiles.uas_small_isr == 0,"Normal launch card consumes exactly one local factory UAV")
	if launched != "": f._units.erase(launched)
	f._units[squad].drones.clear()
	p.buildings.erase(factory)
	f.set_world_buildings(p.buildings)
	await vehicle_scout_world()
	await drone_research_world()
	game.free()
	if failures == 0: print("PASS: every drone card shows its stock")
	quit(1 if failures else 0)

func vehicle_scout_world() -> void:
	var Save = preload("res://world/world_save.gd")
	var World = preload("res://shared/world.gd")
	var f = game.forces
	var view = game.production_view
	var p = view.production
	game.commander = null
	f._enemies.clear()
	var at := Vector2(260,350)
	var lab: String = p.add_building("research_facility",at+Vector2(30,0),true)
	var factory: String = p.add_building("uav_factory",at+Vector2(30,30),true)
	for role: String in ["isr","attack"]: p.set_uav_allocation(factory,role,{"small":0,"medium":0,"large":0})
	f.set_world_buildings(p.buildings)
	var bradley: String = f.add_product("bradley",at)
	var abrams: String = f.add_product("abrams",at+Vector2(15,0))
	game.select_unit(bradley)
	view.refresh()
	check(view.mode() == "orders","Locked vehicle scout leaves normal tank controls intact")
	view.select(lab)
	view.cards.get_node("ResearchTree").pressed.emit()
	var panel = view.research_panel
	panel.branches.current_tab = 1
	panel.refresh()
	check(panel.rows.vehicle_scout.visible and panel.rows.vehicle_scout.disabled,"Vehicles tab shows the gated scout node")
	f.research.blue.completed.woodland_mobility = true
	f.research.blue.combat_score = 500
	panel.refresh()
	panel.rows.vehicle_scout.pressed.emit()
	game._physics_process(0.5)
	var pending: Dictionary = Save.snapshot(game)
	f.research.blue.select("")
	f.research.blue.progress.clear()
	check(Save.restore(game,pending) == "" and f.research.blue.active == "vehicle_scout" and f.research.blue.progress.vehicle_scout == 0.5,"World save restores pending vehicle-scout research")
	for i in 90: game._physics_process(1)
	check(f.research.blue.has("vehicle_scout"),"World tick completes vehicle-scout research")
	check(game.unit_in_category(f._units[bradley],"armor") and game.unit_in_category(f._units[bradley],"drones"),"Researched scout vehicle belongs to armor and drone selections")
	panel.hide()
	for id: String in [bradley,abrams]:
		game.select_unit(id)
		view.refresh()
		check(view.mode() == "drone_squad" and view.drone_buttons.has("isr_small") and not view.drone_buttons.has("fpv_small"),"Researched vehicle exposes only ISR controls")
		game.economy.stockpiles.uas_small_isr = 0
		view.refresh()
		check(view.drone_buttons.isr_small.disabled,"Vehicle scout launch disables without stock")
		game.economy.stockpiles.uas_small_isr = 1
		view.refresh()
		check(not view.drone_buttons.isr_small.disabled,"Stocked vehicle scout launch enables")
		view.drone_buttons.isr_small.pressed.emit()
		var drone: String = f._units[id].drones.get("isr","")
		check(drone != "" and game.economy.stockpiles.uas_small_isr == 0,"Vehicle launch card spends one ISR from stock")
		# Launch box (art #21) on the turret roof: lid open while the drone is up.
		game.focus = World.to_metres(f._units[id].position)
		game.altitude = 100.0
		game._update_camera()
		for i in 10: game._sync_units(0.1)
		var box = game.unit_nodes[id].members[0].get_child(0).turret.get_node_or_null("ScoutLaunchBox")
		check(box != null and box.lid.rotation.x > 1.5 and not box.stowed.visible,"Scout vehicle opens its launch box while the ISR drone is up")
		var saved: Dictionary = Save.snapshot(game)
		f._units[id].drones.clear()
		f._units.erase(drone)
		f.research.blue.completed.erase("vehicle_scout")
		check(Save.restore(game,saved) == "" and f.research.blue.has("vehicle_scout") and f._units[id].drones.isr == drone and f._units[drone].operator == id,"World save restores both vehicle/drone links and scout research")
		game.select_unit(drone)
		check(view.mode() == "drone_unit" and f.submit_move(drone,at+Vector2(20,15)),"Launched vehicle scout selects and flies independently")
		game._physics_process(1)
		game.select_unit(id)
		view.refresh()
		check(view.detail.text.contains("holding"),"Vehicle panel explains the launch movement lock")
		check(view.drone_buttons.isr_small.text.contains("Recall ISR"),"Vehicle scout card clearly labels recall")
		view.drone_buttons.isr_small.pressed.emit()
		check(f._units[drone].mode == "returning","Active vehicle scout card recalls its drone")
		for i in 10: game._physics_process(1)
		check(not f._units.has(drone) and f._units[id].drones.is_empty() and game.economy.stockpiles.uas_small_isr == 1,"World recovery releases the vehicle and returns stock")
		for i in 10: game._sync_units(0.1)
		box = game.unit_nodes[id].members[0].get_child(0).turret.get_node_or_null("ScoutLaunchBox") # The save restore rebuilt the views.
		check(box != null and box.lid.rotation.x < 0.05 and box.stowed.visible,"Launch box closes once the drone is recovered")
		check(f.submit_move(id,f._units[id].position+Vector2(5,0)),"Recovered vehicle accepts movement again")
		f._units[id].destination = null
		f._units[id].route = PackedVector2Array()
	var operator: String = f.add_product("drone_infantry",at+Vector2(0,20))
	game.select_unit(bradley)
	game.toggle_unit(operator)
	game.economy.stockpiles.uas_small_attack = 1
	view.refresh()
	view.drone_buttons.fpv_small.pressed.emit()
	var attack: String = f._units[operator].drones.get("fpv","")
	check(attack != "" and f._units[bradley].drones.is_empty(),"Mixed selection launches FPV from infantry while scout vehicle stays ISR-only")
	check(not view.drone_buttons.gotofpv.disabled,"Mixed scout/infantry group enables Go to FPV")
	view.drone_buttons.fpv_small.pressed.emit()
	check(f._units[attack].mode == "returning","Mixed selection recalls FPV from its infantry operator")
	view.drone_buttons.gotofpv.pressed.emit()
	check(game.selected_id == attack,"Mixed selection Go to FPV selects the actual infantry drone")
	f.lose_drone(attack)
	f._units.erase(operator)
	if "render" in OS.get_cmdline_user_args():
		game.select_unit(bradley)
		view.refresh()
		view.drone_buttons.isr_small.pressed.emit()
		game.focus = World.to_metres(at)
		game.altitude = 120
		game._update_camera()
		game.set_fog(false)
		game._sync_units(0.0)
		for i in 8: await process_frame
		await RenderingServer.frame_post_draw
		root.get_texture().get_image().save_png("res://outputs/vehicle-scout/controls.png")
		view.open_research()
		panel.branches.current_tab = 1
		panel.refresh()
		for i in 8: await process_frame
		await RenderingServer.frame_post_draw
		root.get_texture().get_image().save_png("res://outputs/vehicle-scout/research.png")

# Drone research through the world: tab, launch cards, drop cards, add-on models, save.
func drone_research_world() -> void:
	var Save = preload("res://world/world_save.gd")
	var World = preload("res://shared/world.gd")
	var f = game.forces
	var view = game.production_view
	var shots := "render" in OS.get_cmdline_user_args()
	game.commander = null
	f._enemies.clear()
	for node: String in f.research.blue.completed.keys(): f.research.blue.completed.erase(node)
	var at := Vector2(240,380)
	var squad: String = f.add_product("drone_infantry",at)
	var team: String = f.add_product("uas_team_large",at+Vector2(14,0))
	for key: String in ["uas_small_isr","uas_small_attack","uas_large_isr"]: game.economy.stockpiles[key] = 20
	var panel = view.research_panel
	if panel == null:
		var lab: String = view.production.add_building("research_facility",at+Vector2(60,0),true)
		f.set_world_buildings(view.production.buildings)
		view.select(lab)
		view.cards.get_node("ResearchTree").pressed.emit()
		panel = view.research_panel
	panel.show()
	panel.branches.current_tab = 2
	panel.refresh()
	check(panel.rows.yoyo.visible and panel.rows.marsupial.visible and not panel.rows.machine_gun.visible,"Drones tab lists the drone nodes only")
	if shots:
		await _shot("research")
	panel.hide()
	for id: String in ["yoyo","eyes","gps_hardened","ground_control","thermals","radio_relay","thermobaric","air_jammer","fiber_fpv","marsupial"]:
		f.research.blue.completed[id] = true
	view.selected = ""
	game.select_unit(squad)
	view.refresh()
	check(view.drone_buttons.has("fiber_small") and view.drone_buttons.fiber_small.text.contains("Fiber"),"Fiber launch card appears")
	view.drone_buttons.isr_small.pressed.emit()
	view.refresh()
	check(view.drone_buttons.isr_small.text.contains("1 up"),"The ISR card offers the second drone: "+view.drone_buttons.isr_small.text)
	view.drone_buttons.isr_small.pressed.emit()
	view.drone_buttons.fiber_small.pressed.emit()
	check(f._units[squad].drones.has_all(["isr","isr2","fpv"]),"Cards launch two ISR and a fiber FPV: %s" % [f._units[squad].drones])
	var fiber: String = f._units[squad].drones.get("fpv","")
	var carrier: String = f.launch_drone(team,"isr","large")
	f._units[carrier].position = at+Vector2(8,-14)
	f._units[fiber].position = at+Vector2(-10,-10)
	f._units[f._units[squad].drones.isr].position = at+Vector2(-2,-12)
	f._update_observations()
	game.focus = World.to_metres(at+Vector2(0,-8))
	game.altitude = 60.0
	game._update_camera()
	game._sync_units(0.1)
	var visual = game.unit_nodes[carrier].members[0].get_child(0)
	check(visual.addons.has("marsupial_mount") and visual.addons.has("jammer_mount_large") and visual.mounts.size() == 2,"Large ISR wears its mounts: %s" % [visual.addons])
	var wire = game.unit_nodes[fiber].members[0].get_child(0)
	check(wire.addons.has("fiber_spool") and wire.addons.has("thermobaric_charge") and wire.line != null,"Fiber FPV wears the spool and charge and trails a line")
	if shots:
		await _shot("drones")
		for pair: Array in [["carrier",carrier,75.0],["fiber",fiber,60.0]]:
			game.select_unit(pair[1])
			game.altitude = pair[2]
			game.focus = World.to_metres(f._units[pair[1]].position)-Vector2(0,40.0/tan(game.pitch()))
			game.altitude = pair[2]
			game._update_camera()
			game._sync_units(0.05)
			await _shot(pair[0])
	game.select_unit(carrier)
	view.refresh()
	check(view.drone_buttons.has("drop_jammer") and view.drone_buttons.has("drop_marsupial"),"Carrier offers both drops: %s" % [view.drone_buttons.keys()])
	view.drone_buttons.drop_jammer.pressed.emit()
	view.drone_buttons.drop_marsupial.pressed.emit()
	game._sync_units(0.3)
	check(visual.released.size() == 2,"Mounts play their release")
	var jammers: Array = f._units.values().filter(func(u): return u.drone_role == "jammer")
	check(jammers.size() == 1 and game.unit_nodes[jammers[0].id].members[0].get_child(0).model_key == "small_jammer","The dropped jammer has its own model")
	if shots:
		await _shot("drops")
	game.select_unit(jammers[0].id)
	view.refresh()
	check(view.title.text.begins_with("Jammer drone"),"Selecting the jammer is safe: "+view.title.text)
	var saved: Dictionary = Save.snapshot(game)
	f.research.blue.completed.erase("marsupial")
	check(Save.restore(game,saved) == "" and game.forces.research.blue.has("marsupial") and game.forces._units[carrier].marsupial_dropped,"Drone research and drops survive a save")

func _shot(label: String) -> void:
	for i in 6: await process_frame
	await RenderingServer.frame_post_draw
	DirAccess.make_dir_recursive_absolute("res://outputs/drone-research")
	root.get_texture().get_image().save_png("res://outputs/drone-research/%s.png" % label)

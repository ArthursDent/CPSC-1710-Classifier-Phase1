extends "res://tests/test_production.gd"

const AA = preload("res://campaign/anti_air.gd")
const Save = preload("res://world/world_save.gd")
const Balance = preload("res://campaign/balance.gd")

func mobile_radar_rules() -> void:
	var Research = preload("res://campaign/research.gd")
	var r = Research.new()
	check(r.select("mobile_radar").contains("Active Drone Defense"),"Radar requires drone defense")
	r.completed.drone_defense = true
	check(r.select("mobile_radar").contains("1500 combat"),"Radar has tier-three combat gate")
	r.combat_score = 1500
	check(r.select("mobile_radar") == "","Radar starts after both gates")
	r.step(120,1)
	check(r.has("mobile_radar"),"Radar completes at 120 RP")
	for red: bool in [false,true]:
		var f := Forces.new()
		f.theatre = true
		var at := Vector2(400,260)
		var side := "red" if red else "blue"
		var roster: Dictionary = f._enemies if red else f._units
		var targets: Dictionary = f._units if red else f._enemies
		var radar: String = f.add_enemy_product("mobile_radar",at) if red else f.add_product("mobile_radar",at)
		var sensor: Dictionary = roster[radar]
		var reach := f.radar_range(sensor)
		check(sensor.unarmed and sensor.members == 1 and sensor.dps == 0 and reach > 2.0*sensor.sight,"Radar is a single unarmed vehicle with greater than double sight")
		var plane: String = f.add_product("f18",at+Vector2(reach*0.95,0)) if red else f.add_enemy_product("f18",at+Vector2(reach*0.95,0))
		targets[plane].landed = false
		f.shell_effects.append({"type":"smoke","position":at,"radius":reach,"remaining":10.0})
		check(f._can_see(sensor,targets[plane]),"Radar detects aircraft beyond twice sight through smoke on "+side)
		f._update_observations()
		check(f.red_sees(targets[plane]) if red else f._visible.has(plane),"Radar contributes shared faction aircraft visibility")
		targets[plane].position = at+Vector2(reach,0)
		check(f._can_see(sensor,targets[plane]),"Radar includes exact range boundary")
		targets[plane].position = at+Vector2(reach+0.01,0)
		check(not f._can_see(sensor,targets[plane]),"Radar rejects aircraft beyond range")
		targets[plane].position = at+Vector2(reach*0.95,0)
		targets[plane].landed = true
		check(not f._can_see(sensor,targets[plane]),"Radar cannot reveal parked aircraft through smoke")
		var uav := aircraft(f,at+Vector2(reach*0.95,0),"small",not red)
		check(f._can_see(sensor,targets[uav]),"Radar also detects airborne UAVs")
		sensor.hp = 0
		check(not f._can_see(sensor,targets[uav]),"Destroyed radar stops detecting")
		sensor.hp = sensor.max_hp
		sensor.ew_active = false
		check(f.radar_range(sensor) == 0.0 and not f._can_see(sensor,targets[uav]),"Switched-off radar senses nothing on "+side)
		sensor.ew_active = true
		# Exposure: enemy EW and radar locate an active radar within twice their sight, through smoke.
		var ew: String = f.add_product("ew_vehicle",at) if red else f.add_enemy_product("ew_vehicle",at)
		var listener: Dictionary = targets[ew]
		listener.position = at+Vector2(2.0*float(listener.sight)*0.95,0)
		check(f._can_see(listener,sensor),"Enemy EW locates an active radar on "+side)
		var enemy_radar: String = f.add_product("mobile_radar",listener.position) if red else f.add_enemy_product("mobile_radar",listener.position)
		var rival: Dictionary = targets[enemy_radar]
		rival.position = at+Vector2(2.0*float(rival.sight)*0.95,0)
		check(f._can_see(rival,sensor),"Enemy active radar locates an active radar")
		rival.ew_active = false
		check(not f._can_see(rival,sensor),"Switched-off radar does not receive emissions")
		rival.ew_active = true
		listener.position = at+Vector2(2.0*float(listener.sight)+1.0,0)
		check(not f._can_see(listener,sensor),"Radar emission is hidden beyond twice EW sight")
		listener.position = at+Vector2(2.0*float(listener.sight)*0.95,0)
		sensor.ew_active = false
		check(not f._can_see(listener,sensor) and not f._can_see(rival,sensor),"Switched-off radar cannot be located")
		sensor.ew_active = true
		listener.hp = 0
		rival.hp = 0
		for product: String in ["mortar_60","artillery_105","artillery_155"]:
			var gun: String = f.add_product(product,at+Vector2(reach*0.9,0)) if red else f.add_enemy_product(product,at+Vector2(reach*0.9,0))
			var battery: Dictionary = targets[gun]
			check(not f._can_see(sensor,battery),"Radar does not give ground units extended sight")
			f._shell(battery,at,"smoke",1,1)
			check(f.radar_reports[side].has(gun) and not f.radar_reports["blue" if red else "red"].has(gun),"Shell creates only opposing faction firing report: "+product)
			var origin: Vector2 = battery.position
			battery.position += Vector2(50,0)
			check(f.radar_reports[side][gun].position == origin,"Report retains shot origin when gun moves")
			check(not f._visible.has(gun) and not f._remembered.has(gun),"Firing marker does not reveal the gun as a contact")
			f.step_radar_reports(29.5)
			check(f.radar_reports[side].has(gun),"Report lasts for configured 30 seconds")
			f.step_radar_reports(0.5)
			check(not f.radar_reports[side].has(gun),"Report expires exactly at 30 seconds")
			battery.position = at+Vector2(reach+1,0)
			f._shell(battery,at,"HE",1,1)
			check(not f.radar_reports[side].has(gun),"Distant gun does not generate report")
			battery.position = at
			sensor.hp = 0
			f._shell(battery,at,"HE",1,1)
			check(not f.radar_reports[side].has(gun),"Destroyed radar cannot report fire")
			sensor.hp = sensor.max_hp

func mobile_radar_world() -> void:
	game = load(ProjectSettings.get_setting("application/run/main_scene")).instantiate()
	root.add_child(game)
	current_scene = game
	game.set_physics_process(false)
	await process_frame
	game.commander = null
	var f = game.forces
	f._enemies.clear()
	var view = game.production_view
	var p = view.production
	game.economy.gold = 10000
	game.economy.stockpiles.steel = 10
	var factory: String = p.add_building("vehicle_factory",Vector2(340,262),true)
	p.buildings[factory]["logistics_level"] = 2
	p.buildings[factory]["stores"] = {"steel":10}
	view.select(factory)
	check(view.product_buttons.has("mobile_radar") and view.product_buttons.mobile_radar.disabled,"Normal factory UI exposes research-gated radar")
	check(not p.queue(factory,"mobile_radar",game.economy),"Cannot buy radar before research")
	var lab: String = p.add_building("research_facility",Vector2(360,290),true)
	f.set_world_buildings(p.buildings)
	view.select(lab)
	view.cards.get_node("ResearchTree").pressed.emit()
	var panel = view.research_panel
	panel.branches.current_tab = 1
	panel.refresh()
	check(panel.rows.mobile_radar.visible and panel.rows.mobile_radar.disabled,"Vehicles branch shows gated radar")
	f.research.blue.completed.drone_defense = true
	f.research.blue.completed.woodland_mobility = true
	f.research.blue.combat_score = 1500
	panel.refresh()
	panel.rows.mobile_radar.pressed.emit()
	game._physics_process(0.5)
	var pending: Dictionary = Save.snapshot(game)
	f.research.blue.select("")
	check(Save.restore(game,pending) == "" and f.research.blue.active == "mobile_radar" and f.research.blue.progress.mobile_radar == 0.5,"Save restores pending radar research")
	f.research.blue.progress.mobile_radar = 119.5
	game._physics_process(0.5)
	check(f.research.blue.has("mobile_radar"),"World facility completes radar research")
	panel.refresh()
	if "render" in OS.get_cmdline_user_args():
		panel.open()
		await process_frame
		await process_frame
		root.get_texture().get_image().save_png("res://outputs/mobile-radar/research.png")
	panel.hide()
	view.select(factory)
	check(not view.product_buttons.mobile_radar.disabled,"Research enables factory purchase")
	if "render" in OS.get_cmdline_user_args():
		await process_frame
		await process_frame
		root.get_texture().get_image().save_png("res://outputs/mobile-radar/production.png")
	var gold: float = game.economy.gold
	view.product_buttons.mobile_radar.pressed.emit()
	check(p.buildings[factory].queue.size() == 1 and game.economy.gold == gold-150,"Factory button queues radar for 150g")
	game._physics_process(31)
	var radars: Array = f._units.values().filter(func(u): return u.get("variant","") == "mobile_radar")
	check(radars.size() == 1,"World production deploys exactly one radar vehicle")
	if not radars.is_empty():
		var radar: Dictionary = radars[0]
		var origin: Vector2 = radar.position+Vector2(f.radar_range(radar)*0.9,0)
		var gun: String = f.add_enemy_product("mortar_60",origin)
		f._shell(f._enemies[gun],radar.position,"smoke",1,1)
		game._physics_process(0.25)
		check(f.radar_reports.blue.has(gun),"Normal world tick retains artillery report")
		var red_radar: String = f.add_enemy_product("mobile_radar",origin)
		var own_gun: String = f.add_product("artillery_105",radar.position)
		f._shell(f._units[own_gun],origin,"smoke",1,1)
		check(f.radar_reports.red.has(own_gun),"Opposing radar generates its own private world report")
		view.select("")
		game.select_unit(radar.id)
		check(game.hover_text(radar).contains("Radar range"),"Hover displays radar range")
		game.production_view.refresh()
		var radar_switch: Button = game.production_view.jammer_button
		check(radar_switch.is_visible_in_tree() and radar_switch.text == "Radar ON","Selected radar shows its On/Off switch")
		check(game.production_view.order_buttons.has("move") and not game.production_view.order_buttons.has("attack"),"Unarmed radar offers Move but no Attack card")
		var key := InputEventKey.new()
		key.keycode = KEY_T
		key.pressed = true
		game._unhandled_input(key)
		check(game.pending_order == "","T hotkey gives a lone radar no Attack order")
		radar_switch.pressed.emit()
		check(not radar.ew_active and radar_switch.text == "Radar OFF" and f.radar_range(radar) == 0.0,"HUD switch turns the radar off")
		var off_state: Dictionary = Save.snapshot(game)
		radar_switch.pressed.emit()
		check(radar.ew_active,"HUD switch turns the radar back on")
		check(Save.restore(game,off_state) == "" and not f._units[radar.id].ew_active,"Save restores radar OFF state")
		f._units[radar.id].ew_active = true
		radar = f._units[radar.id]
		var rings: Dictionary = game.range_rings.collect()
		check(rings.has(radar.id+":radar") and is_equal_approx(rings[radar.id+":radar"].radius,f.radar_range(radar)),"Selected radar exposes its actual detection range in the held-Shift overlay")
		var saved: Dictionary = Save.snapshot(game)
		f.radar_reports.blue.clear()
		f.radar_reports.red.clear()
		f.research.blue.completed.erase("mobile_radar")
		check(Save.restore(game,saved) == "" and f.radar_reports.blue.has(gun) and f.research.blue.has("mobile_radar") and f._units[radar.id].variant == "mobile_radar","Save restores radar vehicle, research and timed report")
		check(f.radar_reports.red.has(own_gun) and f._enemies.has(red_radar),"Save restores opposing radar and its private report")
		game._sync_units(0)
		game.ew_view.sync()
		check(game.ew_view.nodes.has("radar:"+gun),"World report overlay renders radar marker")
		check(not game.ew_view.nodes.has("radar:"+own_gun),"Player overlay does not leak opposing radar reports")
		if "render" in OS.get_cmdline_user_args():
			game.focus = World.to_metres(radar.position)
			game.altitude = 1600
			game._update_camera()
			game.range_rings.sync(true)
			await process_frame
			await process_frame
			root.get_texture().get_image().save_png("res://outputs/mobile-radar/range.png")
			game.range_rings.sync(false)
			game.focus = World.to_metres(origin)
			game.altitude = 300
			game._update_camera()
			await process_frame
			await process_frame
			root.get_texture().get_image().save_png("res://outputs/mobile-radar/report.png")
			# Radar On/Off switch on the selected radar's HUD (2026-12-13).
			game.select_unit(radar.id)
			game.focus = World.to_metres(radar.position)
			game.altitude = 120
			game._update_camera()
			for state: String in ["on","off"]:
				game.production_view.refresh()
				await process_frame
				await process_frame
				root.get_texture().get_image().save_png("res://outputs/mobile-radar/button-%s.png" % state)
				if state == "on": game.production_view.jammer_button.pressed.emit()
			game.production_view.jammer_button.pressed.emit()
		game._physics_process(30)
		check(not f.radar_reports.blue.has(gun),"World tick expires radar report after restore")
	game.queue_free()
	await process_frame

func aircraft(f, at: Vector2, size: String, red := true) -> String:
	var product := "drone_infantry" if size == "small" else "uas_team_"+size
	var operator: String = f.add_enemy_product(product,at) if red else f.add_product(product,at)
	return f.launch_drone(operator,"isr",size)

func drone_defense_rules() -> void:
	var Research = preload("res://campaign/research.gd")
	var r = Research.new()
	check(r.select("drone_defense").contains("Woodland"),"Drone defense needs Woodland Mobility")
	r.completed.woodland_mobility = true
	check(r.select("drone_defense").contains("500 combat"),"Drone defense uses tier-two combat gate")
	r.combat_score = 500
	check(r.select("drone_defense") == "","Drone defense starts after both gates")
	r.step(89.5,1)
	r.select("")
	var restored = Research.new()
	restored.import_state(r.export_state())
	restored.select("drone_defense")
	restored.step(0.5,1)
	check(restored.has("drone_defense"),"Paused drone-defense research resumes at its 90 RP cost")
	var at := Vector2(400,260)
	for red: bool in [false,true]:
		var f := Forces.new()
		f.theatre = true
		var side := "red" if red else "blue"
		var id: String = f.add_enemy_product("technical",at) if red else f.add_product("technical",at)
		var roster: Dictionary = f._enemies if red else f._units
		var targets: Dictionary = f._units if red else f._enemies
		var shooter: Dictionary = roster[id]
		var target := aircraft(f,at+Vector2(2,0),"small",not red)
		check(target != "" and f._can_see(shooter,targets[target],true),"Drone-defense fixture has personal sight")
		AA.step(0.01,f)
		check(f.shots.is_empty() and targets.has(target),"Unresearched vehicles cannot intercept")
		f.research[side].completed.drone_defense = true
		shooter["disengage"] = true
		AA.step(0.01,f)
		check(f.shots.is_empty(),"Disengaged vehicle holds drone-defense fire")
		shooter.erase("disengage")
		f.shell_effects.append({"type":"smoke","position":at+Vector2(1,0),"radius":2.0,"remaining":10.0})
		AA.step(0.01,f)
		check(f.shots.is_empty(),"Smoke blocks drone defense even at close range")
		f.shell_effects.clear()
		targets[target].position = at+Vector2(101.0/World.METRES_PER_UNIT,0)
		AA.step(0.01,f)
		check(f.shots.is_empty(),"Drone outside 100 m cannot trigger an attempt")
		targets[target].position = at+Vector2(2,0)
		for size: String in ["medium","large"]:
			targets[target].drone_size = size
			AA.step(0.01,f)
			check(f.shots.is_empty(),"Drone defense excludes "+size+" UAVs")
		targets[target].drone_size = "small"
		for product: String in ["infantry","mortar_60","chinook","c130"]:
			var other: String = f.add_enemy_product(product,at) if red else f.add_product(product,at)
			check(not AA.drone_defense_enabled(roster[other],f),"Drone defense excludes "+product)
			roster.erase(other)
		var hits := 0
		for seed_value in range(1,17):
			if not targets.has(target): target = aircraft(f,at+Vector2(2,0),"small",not red)
			f.combat_rng.seed = seed_value
			var rng_state: int = f.combat_rng.state
			var expected_hit: bool = f.combat_rng.randf() < 0.5
			f.combat_rng.state = rng_state
			shooter["drone_defense_cooldown"] = 0.0
			var before: int = f.shots.size()
			AA.step(0.01,f)
			check(f.shots.size() == before+1 and not targets.has(target) == expected_hit,"Drone defense uses saved combat RNG for its 50 percent roll")
			check(shooter.drone_defense_cooldown == 2.0,"Hit or miss consumes a two-second cooldown")
			if expected_hit: hits += 1
			AA.step(1.99,f)
			check(f.shots.size() == before+1,"Drone defense cannot repeat before two seconds")
		check(hits > 0 and hits < 16,"Deterministic seeds exercise hits and misses on "+side)
		check(f.research["blue" if red else "red"].completed.is_empty(),"Drone-defense unlock stays faction-specific")
		check(f.research[side].combat_score > 0,"Successful interception credits actual enemy HP")
		shooter["drone_defense_cooldown"] = 0.01
		var before: int = f.shots.size()
		if not targets.has(target): target = aircraft(f,at+Vector2(2,0),"small",not red)
		AA.step(0.01,f)
		check(f.shots.size() == before+1,"Drone defense fires at the exact cooldown boundary")

func drone_defense_world() -> void:
	game = load(ProjectSettings.get_setting("application/run/main_scene")).instantiate()
	root.add_child(game)
	current_scene = game
	game.set_physics_process(false)
	await process_frame
	game.commander = null
	game.forces._enemies.clear()
	var f = game.forces
	var view = game.production_view
	var p = view.production
	var research_before: Dictionary = f.research.blue.export_state()
	var lab: String = p.add_building("research_facility",Vector2(360,290),true)
	f.set_world_buildings(p.buildings)
	view.select(lab)
	view.cards.get_node("ResearchTree").pressed.emit()
	var panel = view.research_panel
	panel.branches.current_tab = 1
	panel.refresh()
	check(panel.rows.drone_defense.visible and panel.rows.drone_defense.disabled,"World vehicle tab shows gated drone defense")
	f.research.blue.completed.woodland_mobility = true
	f.research.blue.combat_score = 500
	panel.refresh()
	check(not panel.rows.drone_defense.disabled,"World drone-defense research enables at both gates")
	panel.rows.drone_defense.pressed.emit()
	game._physics_process(0.5)
	var pending: Dictionary = Save.snapshot(game)
	f.research.blue.select("")
	f.research.blue.progress.clear()
	check(Save.restore(game,pending) == "" and f.research.blue.active == "drone_defense" and f.research.blue.progress.drone_defense == 0.5,"World save restores pending drone-defense research")
	for i in 90: game._physics_process(1)
	check(f.research.blue.has("drone_defense"),"Normal world tick completes drone-defense research")
	var at := Vector2(400,260)
	var defender: String = f.add_product("cargo_truck",at)
	var drone_bank := Economy.new()
	drone_bank.stockpiles.uas_small_isr = 1
	f.red_drone_economy = drone_bank
	var target := aircraft(f,at+Vector2(2,0),"small")
	var operator: String = f._enemies[target].operator
	var probe := RandomNumberGenerator.new()
	for seed_value in range(1,50):
		probe.seed = seed_value
		if probe.randf() >= 0.5:
			f.combat_rng.seed = seed_value
			break
	game._physics_process(0.01)
	check(f.shots.any(func(s): return s.get("drone_defense",false) and s.id == defender),"World tick triggers automatic vehicle interception")
	check(f._enemies.has(target),"World miss consumes cooldown while leaving the drone airborne")
	check(game.hover_text(f._units[defender]).contains("Active Drone Defense"),"Vehicle hover exposes defense status")
	# Roof turret (art #18): fitted on researched vehicles, flashes on the attempt and slews toward the drone.
	game.focus = World.to_metres(at)
	game.altitude = 100.0
	game._update_camera()
	game._sync_units(0.0)
	var truck_visual = game.unit_nodes[defender].members[0].get_child(0)
	var turret = truck_visual.hull.find_child("DroneDefenseTurret",true,false)
	check(turret != null and turret.muzzle.visible,"Researched vehicle carries a drone-defense turret that flashes on the attempt")
	if turret != null:
		for i in 30: game._sync_units(0.05)
		var aim: Vector3 = turret.muzzle.global_position-turret.pitch_node.global_position
		var toward: Vector3 = game.ground(f._enemies[target].position,game.DRONE_HEIGHT)-turret.pitch_node.global_position
		check(aim.normalized().dot(toward.normalized()) > 0.95,"Drone-defense turret aims at the engaged drone: %.2f" % aim.normalized().dot(toward.normalized()))
		check(not turret.muzzle.visible,"Turret flash ends after the shot")
	f.research.blue.completed.erase("drone_defense")
	var plain: String = f.add_product("cargo_truck",at+Vector2(0,30))
	game._sync_units(0.0)
	check(game.unit_nodes[plain].members[0].get_child(0).hull.find_child("DroneDefenseTurret",true,false) == null,"Vehicles without the research carry no turret")
	f._units.erase(plain) # Keep the later RNG/replay checks to the single defender.
	f.research.blue.completed.drone_defense = true
	# Ammunition cache crates (art #22): aboard while the spare reload is carried, hidden once it is used.
	var cached: String = f.add_product("technical",at+Vector2(0,30))
	f._units[cached].spare_reloads = 1
	game.focus = World.to_metres(f._units[cached].position)
	game._update_camera()
	game._sync_units(0.0)
	var crates = game.unit_nodes[cached].members[0].get_child(0).hull.get_node_or_null("AmmoCacheCrates")
	check(crates != null and crates.visible,"Vehicle carrying a spare reload shows ammunition cache crates")
	f._units[cached].spare_reloads = 0
	game._sync_units(0.0)
	check(crates != null and not crates.visible,"Crates disappear once the spare reload is used")
	f._units.erase(cached)
	if "render" in OS.get_cmdline_user_args():
		game.focus = World.to_metres(at+Vector2(1,0))
		game.altitude = 100.0
		game._update_camera()
		game.set_fog(false)
		game.projectiles.reset()
		game._sync_units(0.0)
		check(game.projectiles.count("aa_missile") > 0,"World renders the vehicle defense shot")
		await RenderingServer.frame_post_draw
		root.get_texture().get_image().save_png("res://outputs/vehicle-drone-defense/interception.png")
	var saved: Dictionary = Save.snapshot(game)
	var rng_state: int = f.combat_rng.state
	f._units[defender].drone_defense_cooldown = 0.0
	f.research.blue.completed.erase("drone_defense")
	check(Save.restore(game,saved) == "" and f.research.blue.has("drone_defense") and f._units[defender].drone_defense_cooldown == 2.0 and f.combat_rng.state == rng_state,"World save restores defense unlock, cooldown and RNG together")
	game._physics_process(0.5)
	check(absf(f._units[defender].drone_defense_cooldown-1.5) < 0.0001,"Loaded defense cooldown resumes normally")
	Save.restore(game,saved)
	game._physics_process(2.0)
	var replay := {"alive":f._enemies.has(target),"rng":f.combat_rng.state,"cooldown":f._units[defender].drone_defense_cooldown}
	Save.restore(game,saved)
	game._physics_process(2.0)
	check(replay == {"alive":f._enemies.has(target),"rng":f.combat_rng.state,"cooldown":f._units[defender].drone_defense_cooldown},"Saved drone defense repeats the same next attempt and RNG outcome")
	check(drone_bank.stockpiles.uas_small_isr == 0,"Interception never refunds a launched UAV")
	if "render" in OS.get_cmdline_user_args():
		view.open_research()
		panel.branches.current_tab = 1
		panel.refresh()
		for i in 8: await process_frame
		await RenderingServer.frame_post_draw
		root.get_texture().get_image().save_png("res://outputs/vehicle-drone-defense/research.png")
	panel.hide()
	f._units.erase(defender)
	if f._enemies.has(target): f.lose_drone(target)
	f._enemies.erase(operator)
	f.red_drone_economy = null
	f.research.blue.import_state(research_before)
	p.buildings.erase(lab)
	f.set_world_buildings(p.buildings)
	view.reset()
	game.free()
	current_scene = null
	await process_frame

func rules() -> void:
	Data.reset()
	var p := Production.new()
	var bank := Economy.new()
	bank.gold = 500.0
	var barracks := p.add_building("barracks",Vector2(300,262),true)
	check(p.sa7_queue_error(barracks,500.0,{}).contains("Munitions"),"SA-7 recruitment requires Advanced Munitions")
	bank.stockpiles.advanced_munitions = 2
	check(p.queue_sa7_infantry(barracks,bank) and bank.gold == 400.0 and bank.stockpiles.advanced_munitions == 1,"Combined SA-7 order charges 100g and one munition")
	check(p.buildings[barracks].queue[0].remaining == 50.0,"Combined infantry and SA-7 takes 50s")
	p.cancel(barracks,0,bank)
	check(bank.gold == 500.0 and bank.stockpiles.advanced_munitions == 2,"Cancel refunds both SA-7 inputs")
	var f := Forces.new()
	f.theatre = true
	var infantry := f.add_product("infantry",Vector2(300,262))
	check(p.start_sa7_training(infantry,f,bank) == "","Existing infantry can rearm")
	check(p.start_javelin_training(infantry,f,bank).contains("SA-7"),"Javelin blocked during SA-7 rearm")
	f._units[infantry].destination = Vector2(340,262)
	p.step_sa7_training(30.0,f)
	check(f._units[infantry].sa7_training_remaining == 30.0,"Moving infantry pauses rearm")
	f._units[infantry].destination = null
	p.step_sa7_training(29.0,f)
	check(not f._units[infantry].get("sa7",false),"SA-7 cannot finish early")
	p.step_sa7_training(1.0,f)
	check(f._units[infantry].get("sa7",false) and not f.equip_javelin(infantry),"Equipped SA-7 excludes Javelin at rules boundary")
	var javelin := f.add_product("infantry",Vector2(310,262))
	f.equip_javelin(javelin)
	check(not f.equip_sa7(javelin) and p.start_sa7_training(javelin,f,bank) != "","Exclusion works in both directions")
	var eng := f.add_product("engineer",Vector2(320,262))
	check(not f.equip_sa7(eng),"Engineers cannot equip SA-7")
	var at := Vector2(400,260)
	for variant: String in ["infantry","s300","antiair_battery"]:
		for red: bool in [false,true]:
			f = Forces.new()
			f.theatre = true
			var shooter: Dictionary
			if variant == "antiair_battery":
				var prod := Production.new()
				var id := prod.add_building(variant,at,true)
				shooter = prod.buildings[id]
				if red: f.add_enemy_structure(shooter)
				else: f.set_world_buildings(prod.buildings)
			else:
				var id := f.add_product(variant,at)
				if variant == "infantry": f.equip_sa7(id)
				shooter = f._units[id]
				if red:
					f._units.erase(id)
					f._enemies[id] = shooter
			var small := aircraft(f,at+Vector2(10,0),"small",not red)
			var medium := aircraft(f,at+Vector2(20,0),"medium",not red)
			var large := aircraft(f,at+Vector2(30,0),"large",not red)
			var targets: Dictionary = f._units if red else f._enemies
			# Keep all targets alive to check precise damage and reload, not just one-shot kills.
			for id: String in [small,medium,large]:
				check(id != "","UAV launches for anti-air test")
				if id == "": return
				targets[id].hp = 10000.0
				targets[id].max_hp = 10000.0
			f._update_observations()
			AA.step(0.01,f)
			var damage := 150.0 if variant == "infantry" else 2000.0
			check(targets[large].hp == 10000.0-damage and targets[small].hp == 10000.0 and targets[medium].hp == 10000.0,"All three systems on both sides prioritize the largest UAV")
			var reload_time := 5.0 if variant == "infantry" else 4.0
			AA.step(reload_time-0.1,f)
			check(targets[large].hp == 10000.0-damage,"Listed reload prevents early repeat fire")
			AA.step(0.11,f)
			check(targets[large].hp == 10000.0-damage*2.0,"Listed reload fires again on time")
			shooter["focus"] = small
			if not red and variant != "antiair_battery":
				check(f.submit_attack(shooter.id,small) == "","Normal attack order accepts selected UAV")
			shooter.aa_cooldown = 0.0
			AA.step(0.01,f)
			check(targets[small].hp == 10000.0-damage,"Explicit aircraft focus overrides default size priority")
			shooter["focus"] = ""
			if variant == "antiair_battery":
				shooter.build_remaining = 1.0
				shooter.aa_cooldown = 0.0
				var hp_before: float = targets[large].hp
				AA.step(0.01,f)
				check(targets[large].hp == hp_before,"Unfinished battery cannot fire")
				shooter.build_remaining = 0.0
			targets[large].hp = 1.0
			shooter.aa_cooldown = 0.0
			AA.step(0.01,f)
			check(not targets.has(large),"Shootdown removes aircraft")
			shooter.aa_cooldown = 0.0
			AA.step(0.01,f)
			check(targets[medium].hp < 10000.0,"Medium is next after Large")
			shooter.aa_cooldown = 0.0
			targets[medium].position = at+Vector2(500,0)
			AA.step(0.01,f)
			check(targets[small].hp == 10000.0-damage*2.0,"Small is eligible when larger targets are outside range")
			shooter.aa_cooldown = 0.0
			if not red: f._visible.clear()
			else: targets[small].position = at+Vector2(500,0)
			var hp: float = targets[small].hp
			AA.step(0.01,f)
			check(targets[small].hp == hp,"Unobserved or out-of-range aircraft cannot be attacked")
	var site := Vector2(280,240)
	bank.stockpiles.advanced_munitions = 0
	check(p.place("antiair_battery",site,bank) == "","Battery needs a munition")
	bank.stockpiles.advanced_munitions = 1
	var gold: float = bank.gold
	var battery := p.place("antiair_battery",site,bank)
	check(battery != "" and bank.gold == gold-150.0 and bank.stockpiles.advanced_munitions == 0,"Battery construction charges 150g and a munition")
	check(p.buildings[battery].max_hp == 500.0 and p.buildings[battery].build_remaining == 40.0,"Battery has doubled 500 HP and unchanged 40s build time")

func multiple_interceptors() -> void:
	Data.reset()
	Data.SETTINGS.vehicle_drone_defense_hit_pct = 100.0
	for defense: bool in [false,true]:
		for red: bool in [false,true]:
			var f := Forces.new()
			f.theatre = true
			var at := Vector2(400,260)
			var side := "red" if red else "blue"
			f.research[side].completed.drone_defense = defense
			var product := "technical" if defense else "s300"
			var shooters: Array[String] = []
			for i in 2: shooters.append(f.add_enemy_product(product,at) if red else f.add_product(product,at))
			var ground: String = f.add_product("infantry",at) if red else f.add_enemy_product("infantry",at)
			var targets: Dictionary = f._units if red else f._enemies
			var ground_hp: float = targets[ground].hp
			var size := "small" if defense else "large"
			var first := aircraft(f,at+Vector2(2,0),size,not red)
			var second := aircraft(f,at+Vector2(-2,0),size,not red)
			check(first != "" and second != "","Both interception targets launch")
			if first == "" or second == "": return
			targets[first].hp = 1.0
			targets[second].hp = 1.0
			f._update_observations()
			AA.step(0.01,f)
			check(not targets.has(first) and not targets.has(second),"Second interceptor skips target killed earlier in the same pass on "+side)
			check(f.shots.size() == 2 and f.shots[0].to == at+Vector2(2,0) and f.shots[1].to == at+Vector2(-2,0),"Equal-priority targets retain roster order on "+side)
			check(targets[ground].hp == ground_hp,"Ground units remain ineligible for interception")
			AA.step(1.0,f)
			var roster: Dictionary = f._enemies if red else f._units
			var key := "drone_defense_cooldown" if defense else "aa_cooldown"
			var remaining := 1.0 if defense else 3.0
			check(f.shots.size() == 2 and is_equal_approx(float(roster[shooters[0]][key]),remaining),"Cooldown advances even with no eligible targets on "+side)
	Data.reset()

func _run() -> void:
	multiple_interceptors()
	mobile_radar_rules()
	await mobile_radar_world()
	rules()
	drone_defense_rules()
	await drone_defense_world()
	game = load(ProjectSettings.get_setting("application/run/main_scene")).instantiate()
	root.add_child(game)
	game.forces.research.blue.completed.specialist = true # Existing launcher controls after their research unlock.
	current_scene = game
	game.set_physics_process(false)
	await process_frame
	var view = game.production_view
	var p = view.production
	game.economy.gold = 5000.0
	game.economy.stockpiles.advanced_munitions = 10
	game.economy.stockpiles.steel = 10
	var barracks: String = p.add_building("barracks",Vector2(300,262),true)
	var factory: String = p.add_building("vehicle_factory",Vector2(340,262),true)
	p.buildings[factory]["logistics_level"] = 3
	view.select(barracks)
	check(view.product_buttons.has("infantry_sa7"),"Normal Barracks exposes SA-7 recruitment")
	view.product_buttons.infantry_sa7.pressed.emit()
	check(p.buildings[barracks].queue[0].upgrade == "sa7","SA-7 recruitment control queues upgrade")
	view.select(factory)
	check(view.product_buttons.has("s300"),"Vehicle Factory exposes S300")
	view.product_buttons.s300.pressed.emit()
	for i in 50: game._physics_process(1.0)
	var squads: Array = game.forces._units.values().filter(func(u):return u.get("sa7",false))
	check(squads.size() == 1,"World deploys exactly one SA-7 squad")
	check(game.forces._units.values().filter(func(u):return u.get("variant","") == "s300").size() == 1,"World deploys exactly one S300")
	var trainee: String = game.forces.add_product("infantry",Vector2(310,262))
	view.selected = ""
	game.select_unit(trainee)
	view.refresh()
	check(view.sa7_button.visible and not view.sa7_button.disabled,"Selected Infantry exposes SA-7 rearm")
	view.sa7_button.pressed.emit()
	game._physics_process(10.0)
	var battery: String = p.add_building("antiair_battery",Vector2(290,235),true)
	p.buildings[battery].aa_cooldown = 2.25
	var saved: Dictionary = Save.snapshot(game)
	check(Save.restore(game,saved) == "","Anti-air world state restores")
	p = view.production
	check(game.forces._units[trainee].sa7_training_remaining == 20.0 and p.buildings[battery].aa_cooldown == 2.25,"Save preserves field rearm and battery cooldown")
	for i in 20: game._physics_process(1.0)
	check(game.forces._units[trainee].get("sa7",false),"Saved rearm resumes and completes")
	var old: Dictionary = saved.duplicate(true)
	old.version = 27
	check(Save.restore(game,old) != "","Old development save rejected")
	view.sync(0.0)
	var battery_model: Node3D = view.nodes[battery].model
	check(battery_model != null and battery_model.get_meta("building_kind") == "antiair_battery" and not view.nodes[battery].body.visible,"Battery uses imported launcher model")
	var launcher_bounds := preload("res://world/factory_visual.gd")._bounds(battery_model.get_node("BuildingShell"),Transform3D.IDENTITY)
	check(launcher_bounds.size.y > 15.0,"Imported battery includes full-height launcher tubes")
	look_at_outpost(220.0)
	var dozer: Dictionary = game.forces._units.values().filter(func(u):return u.get("builder",false))[0]
	game.select_unit(dozer.id)
	view.selected = ""
	view.refresh()
	check(view.build_buttons.has("antiair_battery"),"Bulldozer exposes battery construction card")
	view.build_buttons.antiair_battery.pressed.emit()
	check(view.placing == "antiair_battery","Battery card enters normal placement")
	var at := Vector2.INF
	for dy in range(-80,81,20):
		for dx in range(-100,101,20):
			var pos := Production.OUTPOST+Vector2(dx,dy)
			if p.placement_error("antiair_battery",pos) == "" and view._works_under("antiair_battery",pos) == "" and not on_hud(game.screen_position(pos)):
				at = pos
				break
		if at.is_finite(): break
	check(at.is_finite(),"Battery has a valid world placement site")
	if at.is_finite():
		mouse(game.screen_position(at),MOUSE_BUTTON_LEFT)
		check(p.buildings.values().filter(func(b):return b.kind == "antiair_battery").size() == 2,"Normal map click places battery")
	var workbook := Balance.PATH
	for arg: String in OS.get_cmdline_user_args():
		if arg.begins_with("aa-workbook="): workbook = arg.trim_prefix("aa-workbook=")
	var report := Balance.load_workbook(workbook)
	check(report,"Balance workbook is readable")
	check(Data.PRODUCTS.s300.sheet.range == 800 and Data.SA7_UPGRADE.sheet.range == 600 and Data.BUILDINGS.antiair_battery.health == 500,"Workbook loads the anti-air design values")
	if workbook != Balance.PATH:
		var book := Balance.Reader.read(workbook)
		check(book.sheets.Infantry.values().any(func(r):return r.get("M","") == "UAVs") and book.sheets["Vehicle Information Sheet"].values().any(func(r):return r.get("F","") == "500"),"Authored workbook contains corrected SA-7 and S300 blocks")
	# Exercise the world combat tick and rendered anti-air event with a stocked launch.
	var fighter: String = game.forces.add_product("s300",Vector2(400,260))
	game.forces._units[fighter].destination = Vector2(430,260)
	game.focus = World.to_metres(Vector2(415,260))
	game.altitude = 170.0
	game._update_camera()
	game.commander = null
	game.forces.red_drone_economy = Economy.new()
	game.forces.red_drone_economy.stockpiles.uas_large_isr = 1
	var target := aircraft(game.forces,Vector2(430,260),"large")
	game.forces._update_observations()
	game._physics_process(0.01)
	check(target != "" and not game.forces._enemies.has(target) and game.forces.red_drone_economy.stockpiles.uas_large_isr == 0,"Moving S300 shoots down stocked Large UAV through world tick without returning stock")
	game._sync_units(0.0)
	check(game.forces.shots.any(func(s):return s.get("anti_air",false)),"World exposes anti-air missile event")
	if "render" in OS.get_cmdline_user_args():
		check(game.projectiles.count("aa_missile") > 0,"Rendered world shows airborne missile trail")
		game.set_fog(false)
		await RenderingServer.frame_post_draw
		check(root.get_texture().get_image().save_png("res://planning/media/world-anti-air-missile.png") == OK,"Captured missile in flight")
	view.placing = ""
	view.selected = ""
	game.select_unit(trainee)
	view.refresh()
	game.focus = World.to_metres(Vector2(320,262))
	game.altitude = 220.0
	game._update_camera()
	await snap("world-anti-air.png")
	game.focus = World.to_metres(Vector2(290,235))
	game.altitude = 85.0
	game._update_camera()
	view.select(battery)
	await snap("world-anti-air-battery.png")
	game.free()
	current_scene = null
	if failures == 0: print("PASS: anti-air targeting, production, exclusion, world controls, workbook and save/load")
	quit(1 if failures else 0)

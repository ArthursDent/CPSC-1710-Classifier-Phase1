extends "res://tests/test_production.gd"

const AA = preload("res://campaign/anti_air.gd")
const Save = preload("res://world/world_save.gd")
const Balance = preload("res://campaign/balance.gd")

func aircraft(f, at: Vector2, size: String, red := true) -> String:
	var product := "drone_infantry" if size == "small" else "uas_team_"+size
	var operator: String = f.add_enemy_product(product,at) if red else f.add_product(product,at)
	return f.launch_drone(operator,"isr",size)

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

func _run() -> void:
	rules()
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

extends "res://tests/test_production.gd"

const Balance = preload("res://campaign/balance.gd")

func held_click(button: Button) -> void:
	await process_frame
	await process_frame
	var event := InputEventMouseButton.new()
	event.button_index = MOUSE_BUTTON_LEFT
	event.position = button.get_global_rect().get_center()
	event.pressed = true
	root.push_input(event,true)
	for i in 3:
		game.production_view.refresh()
		await process_frame
	check(button.is_pressed(),"Refresh preserves pending mouse press on "+str(button.name))
	event.pressed = false
	root.push_input(event,true)
	await process_frame

func _run() -> void:
	check(Balance.load_workbook(),"Workbook loads")
	game = load(ProjectSettings.get_setting("application/run/main_scene")).instantiate()
	root.add_child(game)
	game.forces.research.blue.completed.specialist = true # Mouse-press checks use an unlocked launcher control.
	current_scene = game
	game.set_physics_process(false)
	await process_frame
	var f = game.forces
	var view = game.production_view
	game.economy.gold = 10000
	for key in game.economy.stockpiles: game.economy.stockpiles[key] = 100
	var apache: String = f.add_product("apache",Vector2(300,270))
	f._units[apache].landed = false
	game._sync_units(0.0)
	game.select_unit(apache)
	view.refresh()
	check(view.land_button.visible and not view.land_button.text.contains("load"),"Apache landing text does not promise troop transport")
	await held_click(view.land_button)
	check(f._units[apache].landed,"Landing click survives multiple refresh frames")
	var helo: String = view.production.add_building("helo_factory",Vector2(290,290),true)
	f._units[apache].landed = false
	f._units[apache].position = Vector2(310,290)
	view.refresh()
	await held_click(view.return_button)
	check(f._units[apache].has("returning"),"Return-to-base click survives refresh frames")
	var barracks: String = view.production.add_building("barracks",Vector2(310,270),true)
	var infantry: String = f.add_product("infantry",Vector2(310,270))
	game._sync_units(0.0)
	game.select_unit(infantry)
	view.refresh()
	check(not view.land_button.visible and not view.return_button.visible,"Switching modes hides aircraft controls")
	await held_click(view.javelin_button)
	check(f._units[infantry].get("javelin_training_remaining",0.0) > 0.0,"Rearm click survives refresh frames")
	view.production.buildings[barracks].hp -= 50.0
	view.select(barracks)
	view.sync(0.0)
	await held_click(view.repair_button)
	check(f._units.values().any(func(u): return u.get("repair_project","") == barracks),"Repair click assigns a Bulldozer across refresh frames")
	game.free()
	if failures == 0: print("PASS: contextual mouse presses survive frame refresh; landing, return, rearm and repair")
	quit(1 if failures else 0)

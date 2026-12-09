extends "res://tests/test_production.gd"

# Military Training Complex (user, 2026-11-22): 350g / 45s; one upgrade of 350g / 30s; level feeds the formation unlocks.
const Save = preload("res://world/world_save.gd")

func _run() -> void:
	var spec: Dictionary = Data.BUILDINGS.training_complex
	check(spec.cost == 350.0 and spec.seconds == 45.0 and spec.size.x >= 60.0 and spec.size.z >= 50.0,"Complex: 350g, 45s, a large footprint")
	check("training_complex" in load("res://world/production_view.gd").BUILD_CATEGORIES.military,"The Bulldozer's Military tab offers it")
	game = load(ProjectSettings.get_setting("application/run/main_scene")).instantiate()
	root.add_child(game)
	current_scene = game
	game.set_physics_process(false)
	await process_frame
	game.forces._enemies.clear()
	game.economy.gold = 2000
	var view = game.production_view
	var production = view.production
	var id: String = production.add_building("training_complex",Vector2(300,380),false)
	check(id != "" and production.complex_level() == 0,"Under construction it gives no level")
	production.buildings[id].build_remaining = 0.0
	check(production.complex_level() == 1,"Operational it is level 1")
	view.sync(0)
	view.select(id)
	view.refresh()
	check(view.upgrade_button.visible and not view.upgrade_button.disabled and view.upgrade_button.text.contains("350g · 30s"),"The panel offers the 350g / 30s upgrade")
	var before: float = game.economy.gold
	await press(view.upgrade_button)
	check(absf(game.economy.gold-(before-350.0)) < 0.01 and production.complex_upgrade_error(id,5000.0) == "Upgrade queued" and production.complex_level() == 1,"Upgrade charges 350g and is in progress")
	var saved := Save.snapshot(game)
	check(Save.restore(game,saved) == "","Save mid-upgrade restores")
	production = game.production_view.production
	for i in 31: production.step(1.0,[],game.economy)
	check(production.complex_level() == 2 and production.complex_upgrade_error(id,5000.0) == "Complex is fully upgraded","After 30s it is level 2, and no further upgrade")
	check(Save.restore(game,Save.snapshot(game)) == "" and game.production_view.production.complex_level() == 2,"Level 2 survives save/load")
	# Workbook settings must drive both the normal upgrade card and its transaction.
	Data.SETTINGS.complex_upgrade_cost = 480.0
	Data.SETTINGS.complex_upgrade_seconds = 12.0
	production.buildings[id].complex_level = 1
	view = game.production_view
	view.select(id)
	view.refresh()
	check(view.upgrade_button.text.contains("480g") and view.upgrade_button.text.contains("12s") and production.complex_upgrade_error(id,479.0) == "Needs 480g","Edited upgrade settings reach the card and affordability check")
	before = game.economy.gold
	await press(view.upgrade_button)
	check(is_equal_approx(game.economy.gold,before-480.0) and is_equal_approx(Production.upgrade_remaining(production.buildings[id],"complex_level"),12.0),"Edited upgrade cost and duration are used by the normal button")
	production.step(11.0,[],game.economy)
	check(production.complex_level() == 1,"Edited upgrade waits its full duration")
	production.step(1.0,[],game.economy)
	check(production.complex_level() == 2,"Edited upgrade finishes at 12 seconds")
	Data.SETTINGS.complex_upgrade_cost = 0.0
	Data.SETTINGS.complex_upgrade_seconds = 0.0
	production.buildings[id].complex_level = 1
	before = game.economy.gold
	check(production.upgrade_complex(id,game.economy) and production.complex_level() == 2 and is_equal_approx(game.economy.gold,before),"Zero cost and time produce a free immediate upgrade")
	Data.reset()
	game.free()
	if failures == 0: print("PASS: Military Training Complex cost, build, upgrade, level and save")
	quit(1 if failures else 0)

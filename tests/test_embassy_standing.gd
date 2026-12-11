extends "res://tests/test_production.gd"

# Embassy standing orders: repeat a chosen quantity whenever stock and Gold allow.
const Diplomacy = preload("res://campaign/diplomacy.gd")
const Save = preload("res://world/world_save.gd")
const Balance = preload("res://campaign/balance.gd")

func run_until(condition: Callable, max_ticks: int) -> int:
	var ticks := 0
	while not condition.call() and ticks < max_ticks:
		game._physics_process(1.0/30.0)
		ticks += 1
	return ticks

func _run() -> void:
	check(Balance.load_workbook(),"Workbook loads")
	game = load(ProjectSettings.get_setting("application/run/main_scene")).instantiate()
	game.auto_haul = false # Trade rules only; logistics is covered by test_logistics_step3.
	root.add_child(game)
	current_scene = game
	game.set_physics_process(false)
	await process_frame
	game.forces._enemies.clear()
	game.economy.gold = 5000
	var view = game.production_view
	var production = view.production
	if production.buildings.values().all(func(b): return b.kind != "construction_center"):
		production.add_building("construction_center",Vector2(240,285),true)
	var embassy: String = production.add_building("embassy",Vector2(250,330),true)
	view.sync(0)
	view.select(embassy)
	view.refresh()
	var d = game.diplomacy
	var steel: Dictionary = view.diplomacy_controls.steel
	check(not steel.repeat_import.visible and not view.diplomacy_controls.fuel.repeat_import.visible,"Repeat is hidden until a meeting; Fuel never offers it")
	check(d.set_standing("import","steel",10,"",production) == "Meet with the supplier first","Rules refuse a standing import before the meeting")
	await press(steel.button)
	view.refresh()
	check(steel.repeat_import.visible and steel.repeat_import.text == "Repeat order","Repeat appears once the supplier is met")
	check(d.set_standing("import","fuel",10,"",production) != "" and d.set_standing("import","steel",5,"",production) != "","Fuel and sub-minimum quantities are refused")

	# Repeating import: pay and deliver 10 steel, then again, without pressing Import.
	steel.quantity.value = 10
	game.economy.stockpiles.steel = 0
	var gold_before: float = game.economy.gold
	await press(steel.repeat_import)
	check(d.standing_quantity("import","steel") == 10 and steel.repeat_import.text == "Repeating 10 · stop","Pressing Repeat starts a standing import of 10")
	game._physics_process(1.0/10.0) # One site step: diplomacy runs at SITE_HZ.
	check(d.orders.size() == 1 and absf(game.economy.gold-(gold_before-100.0)) < 1.0,"The first shipment is paid straight away")
	game._physics_process(1.0/30.0*40)
	check(d.orders.size() == 1,"No second shipment while the first is outstanding")
	var ticks := run_until(func(): return game.economy.stockpiles.get("steel",0) >= 20,40000)
	check(game.economy.stockpiles.get("steel",0) >= 20,"Two shipments arrive on their own (%d ticks, steel %d)" % [ticks,game.economy.stockpiles.get("steel",0)])

	# Save/load keeps the standing order; Gold shortage pauses it, then it resumes.
	var saved := Save.snapshot(game)
	d.standing.clear()
	check(Save.restore(game,saved) == "" and d.standing_quantity("import","steel") == 10,"Standing order round-trips save/load")
	view = game.production_view
	production = view.production
	embassy = production.buildings.values().filter(func(b): return b.kind == "embassy")[0].id
	view.select(embassy)
	view.refresh()
	steel = view.diplomacy_controls.steel
	run_until(func(): return d.orders.is_empty(),40000)
	game.economy.gold = 0.0
	for i in 90: d.step(1.0,game.forces,game.economy,production) # Diplomacy alone: no income muddies the Gold check.
	check(d.orders.is_empty() and game.economy.gold == 0.0 and d.standing_quantity("import","steel") == 10,"With no Gold the order waits without error or debt")
	game.economy.gold = 1000.0
	d.step(1.0,game.forces,game.economy,production)
	check(d.orders.size() > 0,"It resumes once Gold allows")
	await press(steel.repeat_import)
	check(d.standing_quantity("import","steel") == 0 and steel.repeat_import.text == "Repeat order","Pressing again stops it")
	run_until(func(): return d.orders.is_empty(),40000)
	var stopped_steel: int = game.economy.stockpiles.get("steel",0)
	for i in 120: game._physics_process(1.0)
	check(d.orders.is_empty() and game.economy.stockpiles.get("steel",0) == stopped_steel,"A stopped order places no more shipments")

	# Repeating export: sells 10 steel each time free stock allows.
	check(d.set_standing("export","steel",10,"",production) == "Open an export agreement first","Rules refuse a standing export before the agreement")
	await press(steel.export_button)
	view.refresh()
	check(steel.repeat_export.visible and steel.repeat_export.text == "Repeat export","Repeat export appears once the agreement is open")
	game.economy.stockpiles.steel = 25
	view.refresh()
	steel.export_quantity.value = 25
	check(steel.export_quantity.value == 20 and steel.export_quantity.max_value == 20,"Export quantity steps by 10 up to free stock")
	check(steel.export_button.tooltip_text.contains("Up to 20 now"),"The export tooltip states the quantity limit")
	steel.export_quantity.value = 10
	await press(steel.repeat_export)
	check(d.standing_quantity("export","steel") == 10,"Standing export started")
	var gold_pre: float = game.economy.gold
	ticks = run_until(func(): return game.economy.stockpiles.get("steel",0) <= 5 and d.orders.is_empty(),60000)
	check(game.economy.stockpiles.steel == 5 and game.economy.gold > gold_pre,"Two exports sold and paid (%d ticks, steel %d)" % [ticks,game.economy.stockpiles.steel])
	game._physics_process(1.0/30.0*120)
	check(d.orders.is_empty() and game.economy.stockpiles.steel == 5,"Export waits when free stock is below the quantity")
	game.economy.stockpiles.steel = 12
	run_until(func(): return d.orders.size() > 0,200)
	check(d.orders.size() == 1 and d.orders[0].get("direction") == "export","It exports again when stock returns")
	game.free()
	if failures == 0: print("PASS: Embassy standing imports and exports repeat while stock and Gold allow, pause, stop and save/load")
	quit(1 if failures else 0)

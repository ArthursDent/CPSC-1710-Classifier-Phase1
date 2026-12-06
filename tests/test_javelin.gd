extends SceneTree

const Data = preload("res://campaign/production_data.gd")
const Economy = preload("res://campaign/economy.gd")
const Forces = preload("res://campaign/forces.gd")
const Production = preload("res://campaign/production.gd")
var failures := 0

func check(ok: bool, message: String) -> void:
	if not ok:
		failures += 1
		printerr(message)

func _initialize() -> void:
	call_deferred("_run")

func _world() -> void:
	var game = load(ProjectSettings.get_setting("application/run/main_scene")).instantiate()
	root.add_child(game)
	game.forces.research.blue.completed.specialist = true # Launcher UI fixture starts after research.
	current_scene = game
	game.set_physics_process(false)
	await process_frame
	var view = game.production_view
	var barracks: String = view.production.add_building("barracks",Vector2(300,333),true)
	var trainee: String = game.forces.add_product("infantry",Vector2(320,333))
	game.economy.gold = 1000.0
	view.select(barracks)
	check(view.product_buttons.has("infantry_javelin")
		and view.product_buttons.infantry_javelin.text == "Infantry + Javelin\n100g · 50s",
		"The normal Barracks menu exposes the combined Javelin training order")
	view.product_buttons.infantry_javelin.pressed.emit()
	check(view.production.buildings[barracks].queue[0].upgrade == "javelin"
		and is_equal_approx(game.economy.gold,900.0),
		"Selecting the Javelin order charges the combined cost and queues the upgrade")
	for i in 50:
		game._physics_process(1.0)
	var new_javelin_squads: Array = game.forces._units.values().filter(func(unit): return unit.get("javelin",false))
	check(new_javelin_squads.size() == 1 and new_javelin_squads[0].variant == "infantry",
		"Basic Barracks production deploys a Javelin-equipped Infantry squad")

	view.selected = ""
	game.select_unit(trainee)
	view.refresh()
	check(view.javelin_button.visible and not view.javelin_button.disabled,
		"The selected Infantry card offers field rearm while it is near the Barracks")
	var gold_before: float = game.economy.gold
	view.javelin_button.pressed.emit()
	check(is_equal_approx(game.economy.gold,gold_before-Data.JAVELIN_UPGRADE.cost),
		"The field-rearm control charges the agreed upgrade cost")
	for i in 30:
		game._physics_process(1.0)
	check(game.forces._units[trainee].get("javelin",false),
		"The world advances field rearm and equips the squad")
	game.free()
	current_scene = null
	await process_frame

func _run() -> void:
	var production := Production.new()
	var economy := Economy.new()
	economy.gold = 200.0
	var barracks := production.add_building("barracks",Vector2(300,300),true)
	check(production.javelin_queue_error(barracks,99.0) == "Needs 100g",
		"Basic Javelin training requires the Infantry and upgrade costs together")
	check(production.queue_javelin_infantry(barracks,economy)
		and economy.gold == 100.0
		and production.buildings[barracks].queue[0].remaining == 50.0
		and production.buildings[barracks].queue[0].gold_cost == 100.0,
		"Basic training queues a 50-second Infantry + Javelin order for 100g total")
	check(production.cancel(barracks,0,economy) and economy.gold == 200.0,
		"Canceling basic Javelin training refunds the complete 100g charge")

	economy.gold = 100.0
	check(production.queue_javelin_infantry(barracks,economy),"Basic Javelin training can be queued")
	var finished: Array = production.step(50.0,null,economy)
	check(finished.size() == 1 and finished[0].upgrade == "javelin",
		"Completed basic training records the Javelin upgrade for deployment")
	var forces := Forces.new()
	forces.theatre = true
	var trained := forces.add_product(finished[0].product,finished[0].at)
	check(forces.equip_javelin(trained),"A newly trained Infantry squad can receive Javelin")

	var unit: Dictionary = forces._units[trained]
	var secondary: Dictionary = unit.secondary
	check(unit.get("javelin",false) and unit.armor_pen == 0.0
		and is_equal_approx(secondary.dps,24.0)
		and is_equal_approx(secondary.range,30.0)
		and is_equal_approx(unit.sight,87.5)
		and secondary.armor_pen == 1.0,
		"Javelin applies its one-launcher DPS, scaled range/observation, and separate 100% penetration")
	check(Forces.type_factor(secondary.targets,{"kind":"armored_car","armor":0.5}) == 1.0
		and Forces.type_factor(secondary.targets,{"kind":"rifle","armor":0.0}) == 0.5
		and Forces.armor_factor(0.5,secondary.armor_pen) == 1.0,
		"Javelin is full damage against armor and half against off-list targets, with full armor penetration")
	var target_id := "JAVELIN-TARGET"
	check(forces.add_garrison(target_id,unit.position+Vector2(25,0),1000.0),"An armored target can be created for combat validation")
	forces._enemies[target_id].kind = "armored_car"
	forces._enemies[target_id].armor = 0.5
	forces._enemies[target_id].unarmed = true
	forces._update_observations()
	forces._theatre_combat(0.01)
	var armor_target: Dictionary = forces._enemies[target_id]
	var primary_rate: float = unit.dps*Forces.type_factor(unit.targets,armor_target)*Forces.armor_factor(0.5,unit.armor_pen)
	var secondary_rate: float = secondary.dps*Forces.type_factor(secondary.targets,armor_target)*Forces.armor_factor(0.5,secondary.armor_pen)
	var expected_per_hit := (primary_rate+secondary_rate)*Forces.FIRE_INTERVAL/(12.0*Forces.Combat.accuracy(unit))
	check(forces.rounds.size() == 12 and forces.rounds.all(func(round: Dictionary): return is_equal_approx(round.per_hit,expected_per_hit)),
		"The rifle remains non-penetrating while Javelin independently delivers its full armor-piercing rate: primary %.2f secondary %.2f interval %.2f accuracy %.2f expected %.2f actual %s" % [
			primary_rate,secondary_rate,forces.fire_interval(),Forces.Combat.accuracy(unit),expected_per_hit,
			forces.rounds.map(func(round: Dictionary): return round.per_hit)])

	var trainee := forces.add_product("infantry",Vector2(320,300))
	economy.gold = 50.0
	check(production.javelin_training_error(trainee,forces,economy.gold) == ""
		and production.start_javelin_training(trainee,forces,economy) == "",
		"Stopped standard Infantry can start field rearm near an operational Barracks")
	check(economy.gold == 0.0 and forces._units[trainee].javelin_training_remaining == 30.0,
		"Field rearm charges 50g and starts a 30-second timer")
	var trainee_unit: Dictionary = forces._units[trainee]
	trainee_unit.position = production.buildings[barracks].position+Vector2(101,0)
	production.step_javelin_training(15.0,forces)
	check(trainee_unit.javelin_training_remaining == 30.0,
		"Field training pauses when Infantry leaves the Barracks radius")
	trainee_unit.position = production.buildings[barracks].position+Vector2(100,0)
	production.step_javelin_training(29.5,forces)
	check(is_equal_approx(trainee_unit.javelin_training_remaining,0.5) and not trainee_unit.get("javelin",false),
		"Rearm completes only after 30 seconds in range")
	production.step_javelin_training(0.5,forces)
	check(trainee_unit.get("javelin",false) and trainee_unit.secondary.armor_pen == 1.0,
		"Field training equips the secondary weapon on completion")

	# A destroyed Barracks must not strand a paid rearm: another one in reach takes it over.
	var moved := forces.add_product("infantry",Vector2(320,300))
	economy.gold = 50.0
	check(production.start_javelin_training(moved,forces,economy) == "","A second squad starts rearming")
	var spare: Dictionary = production.buildings[barracks].duplicate(true)
	production.buildings.erase(barracks)
	production.step_javelin_training(30.0,forces)
	check(forces._units[moved].javelin_training_remaining == 30.0,"Rearm waits while no Barracks is in reach")
	spare.id = "spare-barracks"
	production.buildings[spare.id] = spare
	production.step_javelin_training(30.0,forces)
	check(forces._units[moved].get("javelin",false),"Rearm moves to another Barracks and completes")

	var engineer := forces.add_product("engineer",Vector2(320,320))
	check(production.javelin_training_error(engineer,forces,100.0) == "Only standard Infantry can equip Javelin",
		"Javelin rearm is limited to standard Infantry")

	await _world()
	if failures == 0:
		print("PASS: Javelin production, field rearm, balance stats, targeting, and world controls")
	quit(1 if failures > 0 else 0)

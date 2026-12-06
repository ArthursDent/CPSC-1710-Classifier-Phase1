extends SceneTree

# Trainable infantry Jammer: Barracks recruit and field fit, the on/off switch, what it blinds, and save/load.
const Data = preload("res://campaign/production_data.gd")
const Economy = preload("res://campaign/economy.gd")
const Forces = preload("res://campaign/forces.gd")
const Production = preload("res://campaign/production.gd")
const Save = preload("res://world/world_save.gd")
const Balance = preload("res://campaign/balance.gd")
var failures := 0

func check(ok: bool, message: String) -> void:
	if not ok:
		failures += 1
		printerr(message)

func _initialize() -> void:
	call_deferred("_run")

func _rules() -> void:
	Data.reset()
	var production := Production.new()
	var bank := Economy.new()
	bank.gold = 200.0
	var barracks := production.add_building("barracks",Vector2(300,262),true)
	check(production.queue_kit_infantry("jammer",barracks,bank) and bank.gold == 100.0,"A jammer squad costs 100g")
	check(production.buildings[barracks].queue[0].remaining == 50.0,"A jammer squad takes 50s")
	production.cancel(barracks,0,bank)
	check(bank.gold == 200.0,"Cancel refunds the jammer squad")
	var forces := Forces.new()
	forces.theatre = true
	var squad := forces.add_product("infantry",Vector2(300,262))
	check(not forces.toggle_jammer(squad),"No switch before the jammer is fitted")
	check(production.start_kit_training("jammer",squad,forces,bank) == "" and bank.gold == 150.0,"Field fit costs 50g")
	check(production.javelin_training_error(squad,forces,bank.gold).contains("Jammer"),"One kit per squad while fitting")
	production.step_kit_training("jammer",30.0,forces)
	var unit: Dictionary = forces._units[squad]
	check(unit.ew and not unit.jamming,"The fitted jammer starts switched off")
	check(not forces.equip_javelin(squad) and not forces.equip_sa7(squad),"A jammer squad takes no other kit")
	var javelin := forces.add_product("infantry",Vector2(310,262))
	forces.equip_javelin(javelin)
	check(not forces.equip_jammer(javelin),"A Javelin squad takes no jammer")

func _run() -> void:
	_rules()
	var game = load(ProjectSettings.get_setting("application/run/main_scene")).instantiate()
	root.add_child(game)
	game.forces.research.blue.completed.specialist = true # Checks kit exclusions after launchers are unlocked.
	current_scene = game
	game.set_physics_process(false)
	await process_frame
	check(Balance.load_workbook() and Data.SETTINGS.jammer_cost == 50.0 and Data.SETTINGS.jammer_seconds == 30.0 \
		and Data.SETTINGS.jammer_radius == 95.0,"The workbook supplies the jammer numbers")
	var view = game.production_view
	var barracks: String = view.production.add_building("barracks",Vector2(300,333),true)
	var trainee: String = game.forces.add_product("infantry",Vector2(320,333))
	game.economy.gold = 1000.0
	view.select(barracks)
	check(view.product_buttons.has("infantry_jammer"),"The Barracks offers a jammer squad")
	view.product_buttons.infantry_jammer.pressed.emit()
	check(view.production.buildings[barracks].queue[0].upgrade == "jammer","The card queues a jammer squad")
	for i in 50: game._physics_process(1.0)
	check(game.forces._units.values().filter(func(u): return u.get("ew",false)).size() == 1,"The world deploys one jammer squad")

	view.selected = ""
	game.select_unit(trainee)
	view.refresh()
	check(view.jammer_button.visible and not view.jammer_button.disabled,"Selected Infantry offers the jammer")
	view.jammer_button.pressed.emit()
	for i in 10: game._physics_process(1.0)
	var saved: Dictionary = Save.snapshot(game)
	check(Save.restore(game,saved) == "","A world with a jammer fit in progress restores")
	view = game.production_view
	check(game.forces._units[trainee].jammer_training_remaining == 20.0,"Save keeps the fit progress")
	for i in 20: game._physics_process(1.0)
	game.select_unit(trainee)
	view.refresh()
	check(view.jammer_button.text == "Jammer OFF" and not view.javelin_button.visible and not view.sa7_button.visible,
		"A fitted squad shows only its switch")
	view.jammer_button.pressed.emit()
	check(game.forces._units[trainee].jamming and view.jammer_button.text == "Jammer ON","The button switches it on")
	game._sync_units(0.0)
	check(game.ew_view.nodes.has("jam:"+trainee),"A switched-on jammer draws its ring")

	var drone := {"id":"probe","kind":"large_drone","position":game.forces._units[trainee].position+Vector2(20,0),
		"drone_active":false,"sight":400.0}
	game.forces._enemies["probe"] = drone
	check(not game.forces._can_see(drone,game.forces._units[trainee]),"An enemy drone cannot see a jamming squad")
	game.forces._enemies.erase("probe")
	saved = Save.snapshot(game)
	check(Save.restore(game,saved) == "" and game.forces._units[trainee].jamming,"Save keeps the switch on")
	view = game.production_view
	game.select_unit(trainee)
	view.refresh()
	view.jammer_button.pressed.emit()
	drone = {"id":"probe","kind":"large_drone","position":game.forces._units[trainee].position+Vector2(20,0),
		"drone_active":false,"sight":400.0}
	game.forces._enemies["probe"] = drone
	check(game.forces._can_see(drone,game.forces._units[trainee]),"Switching it off lets the drone see again")
	game.forces._enemies.erase("probe")
	game._sync_units(0.0)
	check(not game.ew_view.nodes.has("jam:"+trainee),"The ring goes when it is off")
	game.free()
	current_scene = null
	await process_frame
	if failures == 0:
		print("PASS: jammer recruit, field fit, switch, drone blinding, ring and save")
	quit(1 if failures > 0 else 0)

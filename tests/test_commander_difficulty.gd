extends SceneTree

const Orders = preload("res://campaign/commander/orders.gd")
const Commander = preload("res://campaign/commander/fronts_commander.gd")
const Save = preload("res://world/world_save.gd")
var failures := 0
var game

func _artillery_escort() -> void:
	var strategy = load("res://campaign/commander/fronts_strategy.gd").new()
	var gun := {"id":"gun","role":"artillery","position":Vector2(0,300),"fire_range":300.0,"moving":true,"order":{"type":"attack_objective"}}
	var escort := {"id":"escort","role":"combat","product":"infantry","position":Vector2(0,180),"hp":100.0,"max_hp":100.0,"order":{}}
	check(strategy._screened(gun,Vector2.ZERO,[gun,escort]),"Healthy ground escort screens the artillery setup point")
	escort.position = Vector2(200,0)
	check(not strategy._screened(gun,Vector2.ZERO,[gun,escort]),"Distant fighter on another approach cannot screen artillery")
	escort.position = Vector2(0,180)
	escort.order = {"type":"withdraw"}
	check(not strategy._screened(gun,Vector2.ZERO,[gun,escort]),"Withdrawing infantry cannot screen artillery")
	var orders := []
	strategy._support({"objectives":[{"id":"outpost:test","position":Vector2.ZERO}],"own":{"units":[gun]}},{},orders)
	check(orders.size() == 1 and orders[0].type == "hold","Travelling artillery stops when its escort is lost")

func check(ok: bool, message: String) -> void:
	if not ok:
		failures += 1
		printerr("FAIL: "+message)

func _initialize() -> void:
	call_deferred("_run")

func _run() -> void:
	_artillery_escort()
	game = load(ProjectSettings.get_setting("application/run/main_scene")).instantiate()
	game.map_options = {"site":"blue_north","template":"fronts","red":"balanced","blue":"balanced","red_difficulty":"medium","blue_difficulty":"hard"}
	root.add_child(game)
	current_scene = game
	game.set_physics_process(false)
	game.set_process(false)
	await process_frame
	game.sim_only = true
	var c = game.commander
	check(c.provider.difficulty == "medium" and c.blue_provider.difficulty == "hard","Normal world chooses independent difficulty tiers")
	check(Commander.provider_for("balanced").get_script().resource_path.ends_with("/fronts_strategy.gd"),"Easy uses unchanged strategy implementation")
	for side: String in ["red","blue"]:
		var seen: Dictionary = c.observation(side,c.knowledge if side == "red" else c.blue_knowledge,c.orders if side == "red" else c.blue_orders)
		var controller = c.provider if side == "red" else c.blue_provider
		var home: Vector2 = c.Map.hub_anchor(side)
		check(controller._behind(home,seen),"Home deposits are behind held outposts for "+side)
		check(not controller._behind(Vector2(1200,720),seen),"Centre deposits are outside Medium territory for "+side)
		var offered: Dictionary = Orders.available(seen)
		var works: Array = offered.orders.filter(func(o): return o.type == "build_work")
		check(not works.is_empty() and works[0].sites.any(func(s): return s.works.has("trench")),"Shared catalogue offers trenches to "+side)
		check(Orders.resolve("enemy_hub",seen) == c.Map.hub_anchor("blue" if side == "red" else "red"),"Raid resolves main economic hub for "+side)
		var sites: Array = seen.own.sites.filter(func(s): return not s.forward and s.state == "empty")
		check(not sites.is_empty(),"Held outpost has a new defensive site for "+side)
		if sites.is_empty(): continue
		var roster: Dictionary = game.forces._enemies if side == "red" else game.forces._units
		var builders: Array = seen.own.units.filter(func(u): return u.role == "builder")
		var builder: Dictionary = roster[builders[0].id]
		var site: Dictionary = sites[0]
		builder.position = site.position
		var bank = c.red_economy if side == "red" else game.economy
		bank.gold = 5000.0
		var book = c.orders if side == "red" else c.blue_orders
		var order := {"type":"build_work","units":[builder.id],"work":"trench","site":site.id}
		var record: Dictionary = book.execute(order,seen,game.forces,0.0,{"economy":bank})
		check(record.status == "accepted","Trench order executes for "+side+": "+str(record))
		for i in 100: game.forces.step(0.05)
		book.track(game.forces,5.0)
		check(game.forces.built_at(site.position) == "trench","Paid trench completes through shared simulation for "+side)
		check(book.orders[record.order].status == "completed","Trench completion reaches order book for "+side)
	# Medium never chooses forward works; Hard requires occupied previous stages.
	var medium = c.provider
	var observed: Dictionary = c.observation()
	var advanced := observed.duplicate(true)
	advanced.own.sites = [{"id":"forward","position":observed.home,"state":"empty","eligible":true,"forward":true,"works":["trench"]}]
	check(medium._works(advanced,[5000.0],[]).is_empty(),"Medium does not extend forward trenches")
	# The full normal entry point executes both providers, budgets, construction and tracking.
	for i in 1200: game._physics_process(0.05)
	check(c.decision > 0 and c.blue_decision > 0,"Both tiers decide through the normal world")
	var before: Dictionary = c.blue_provider.export_tactics()
	var path := "user://difficulty-acceptance.save"
	check(Save.save(game,path),"Difficulty game saves")
	var error: String = Save.load_into(game,path)
	check(error == "","Difficulty game loads: "+error)
	check(game.commander.provider.difficulty == "medium" and game.commander.blue_provider.difficulty == "hard","Both tiers survive save/load")
	check(game.commander.blue_provider.export_tactics() == before,"All Hard tactical state survives save/load")
	game.queue_free()
	await process_frame
	print("PASS test_commander_difficulty" if failures == 0 else "FAILED test_commander_difficulty: %d" % failures)
	quit(0 if failures == 0 else 1)

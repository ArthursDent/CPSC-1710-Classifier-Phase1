extends SceneTree

const Controller = preload("res://tools/two_site_review/commander.gd")
const Scripted = preload("res://campaign/commander/scripted_commander.gd")
const Balance = preload("res://campaign/balance.gd")
var game
var controller
var failures := 0

func check(ok: bool, message: String) -> void:
	if not ok:
		failures += 1
		printerr("FAIL: ",message)

func _initialize() -> void:
	call_deferred("_run")

func advance(seconds: float) -> void:
	for i in roundi(seconds*60.0):
		controller.tick += 1
		game._physics_process(1.0/60.0)

func _run() -> void:
	await fixes_case()
	await hauling_case()
	if failures == 0: print("PASS: both factions capture and receive exact own-site rewards, public capture feedback, normal-world production completion and separate order books; automatic Cargo Trucks haul real Steel for both sides")
	quit(0 if failures == 0 else 1)

func open_review() -> void:
	game = load("res://tools/two_site_review/world.tscn").instantiate()
	game.map_options = {"site":"blue_south","template":"prepared"}
	root.add_child(game)
	current_scene = game
	game.set_physics_process(false)
	game.set_process(false)
	await process_frame
	game.prepare_opponents()
	game.review_quiet = true

func close_review() -> void:
	for book: Dictionary in game.review_sites.values():
		book.production.neighbours.clear()
		book.production.commander_check = Callable()
	game.free()
	game = null
	current_scene = null
	await process_frame

func fixes_case() -> void:
	Balance.load_workbook()
	await open_review()
	controller = Controller.new(game,Scripted.new({}),Scripted.new({}),"test-two-site-review-fixes",120.0)
	check(controller.commander_present("red") and controller.commander_present("blue") and game.forces.controlled_side == "blue","Commander prerequisites use the requested faction and restore the world perspective")
	var blue_flag: Dictionary = game.capture_points.points[0]
	var red_flag: Dictionary = game.capture_points.points[2]
	for pair: Array in [["blue_south",blue_flag],["red_south",red_flag]]:
		game.use_site(pair[0])
		check(game.forces.add_controlled_product("infantry",pair[1].position) != "","Capture fixture creates ordinary Infantry for "+pair[0])
	game.use_site("blue_south")
	advance(31.0)
	check(game.forces.trade_books.get("red_south") == game.review_sites.red_south.diplomacy and game.forces.trade_books.get("blue_south") == game.review_sites.blue_south.diplomacy,"Normal world ticks retain each opposing site's own trade book")
	check(blue_flag.owner == "blue" and blue_flag.credited_site_id == "blue_south","Blue captures for its permanent home")
	check(red_flag.owner == "red" and red_flag.credited_site_id == "red_south","Red captures for its permanent home")
	var before := {}
	for id: String in game.review_sites:
		var bank = game.review_sites[id].economy
		before[id] = {"gold":bank.gold,"population":bank.population,"working_age":bank.working_age}
	game._step_capture_points(1.0)
	for side: String in ["blue","red"]:
		var id := side+"_south"
		var bank = game.review_sites[id].economy
		var rates: Dictionary = game.capture_points.site_rates(id,game.review_sites[id].production)
		check(rates.points == 1 and rates.gold_per_min > 0,"Capture grants a real rate to "+id)
		check(absf(bank.gold-before[id].gold-rates.gold_per_min/60.0) < 0.00001,"Exactly one own-site gold credit for "+id)
		check(absf(bank.population-before[id].population-rates.population_per_min/60.0) < 0.00001,"Exactly one own-site population credit for "+id)
		check(bank.working_age > before[id].working_age,"Capture population also grows working age for "+id)
		var events: Array = controller._blue_events if side == "blue" else controller._pending_events
		check(events.filter(func(e): return e.kind == "capture_point_captured").size() == 2,"Both public capture events reach "+side)
		var observation: Dictionary = controller.observation(side,controller.blue_knowledge if side == "blue" else controller.knowledge,controller.blue_orders if side == "blue" else controller.orders)
		check(observation.capture_income.points == 1 and observation.objectives.any(func(o): return o.id == "capture:"+red_flag.id),"Public capture objectives and own income reach "+side+" observation")
	var queued := {}
	var built_before: Dictionary = controller._built.duplicate()
	for side: String in ["blue","red"]:
		game.use_site(side+"_south")
		var book = controller.blue_orders if side == "blue" else controller.orders
		var observation: Dictionary = controller.observation(side,controller.blue_knowledge if side == "blue" else controller.knowledge,book)
		var result: Dictionary = book.execute({"type":"build_unit","product":"infantry"},observation,game.forces,controller.time(),game.review_sites[side+"_south"])
		check(result.status == "accepted",side+" queues Infantry through the normal commander order entry point: "+str(result))
		queued[side] = result.order
	game.use_site("blue_south")
	advance(float(game.ProductionView.Data.PRODUCTS.infantry.seconds)+1.0)
	for side: String in ["blue","red"]:
		var book = controller.blue_orders if side == "blue" else controller.orders
		var record: Dictionary = book.orders.get(queued[side],{})
		check(record.get("status","") == "completed" and str(record.get("unit","")).begins_with(side+"_south_"),side+" completion closes its own order and identifies its produced unit")
		check(controller._built[side] == built_before[side]+1,side+" production completion counted once")
		var events: Array = controller._blue_events if side == "blue" else controller._pending_events
		check(events.any(func(e): return e.kind == "unit_built" and e.id == record.get("unit","")),side+" receives unit-built feedback")
	controller.finish_review()
	controller = null
	await close_review()

# Opposing freight: each site's automatic Cargo Trucks deliver real Steel through normal world ticks.
func hauling_case() -> void:
	await open_review()
	game.sim_only = true
	var factories := {}
	for site: String in ["blue_south","red_south"]:
		var book: Dictionary = game.review_sites[site]
		book.economy.stockpiles.steel = 10
		var factory: Dictionary = book.production.buildings.values().filter(func(b): return b.kind == "vehicle_factory")[0]
		factory.stores = {"steel":0}
		factories[site] = factory
	var red_factory: String = factories.red_south.id
	check(game.forces.route_buildings("red").has(red_factory) and not game.forces.route_buildings().has(red_factory) and not game.forces._world_buildings.has(red_factory),"opposing freight resolves Red's own buildings without adding them to Blue's combat/sensor building dictionary")
	for tick in 18000:
		game._physics_process(1.0/60.0)
		if factories.values().all(func(b): return int(b.get("stores",{}).get("steel",0)) > 0): break
		if tick % 3600 == 0: await process_frame
	for site: String in factories:
		check(int(factories[site].get("stores",{}).get("steel",0)) > 0,site+" automatic Cargo Trucks deliver real Steel from the site's stock to its factory through normal world ticks")
	check(game.review_steps.blue_south == game.review_steps.red_south,"hauling must not add extra economy steps")
	await close_review()

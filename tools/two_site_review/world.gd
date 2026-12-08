extends "res://world/world.gd"

const ReviewHauling = preload("res://campaign/hauling.gd")

# Isolated review harness: two opposing single-site templates, normal world ticks.
# No changes to the game's ordinary starts or development save format.
var review_sites := {}
var review_quiet := false
var review_steps := {"blue_south":0,"red_south":0}
var review_controller = null

func _sync_units(delta: float) -> void:
	if not review_quiet: super._sync_units(delta)

func _process(delta: float) -> void:
	if not review_quiet: super._process(delta)

func remember_site() -> Dictionary:
	return {"economy":economy,"production":production_view.production,"diplomacy":diplomacy,"fuel":fuel}

func use_site(id: String) -> void:
	var book: Dictionary = review_sites[id]
	map_site_id = id
	economy = book.economy
	production_view.production = book.production
	diplomacy = book.diplomacy
	fuel = book.fuel
	forces.home_site_id = id
	forces.controlled_side = player_side()
	forces.controlled_buildings = book.production.buildings

func prepare_opponents() -> void:
	review_sites["blue_south"] = remember_site()
	var blue_forces = forces
	MapStart._setup_site(self,"red_south","prepared",production_view.production.oil)
	review_sites["red_south"] = remember_site()
	blue_forces._enemies.merge(forces._enemies)
	blue_forces._neutrals.merge(forces._neutrals)
	forces = blue_forces
	for id: String in review_sites:
		var book: Dictionary = review_sites[id]
		book.production.neighbours = review_sites.values().filter(func(other): return other != book).map(func(other): return other.production)
		forces.site_economies[id] = book.economy
		forces.site_fuel[id] = {"seconds":0.0,"empty":false}
		use_site(id)
		# Declared, identical pilot grants; normal constructors and legal restrictions.
		for product: String in ["commander","artillery_105"]:
			forces.add_controlled_product(product,Map.site_anchor(id)+Vector2(-15,25 if product == "commander" else 40))
		book.economy.stockpiles.uas_small_isr = 3
		_apply_player_limits()
	forces.drone_economy = review_sites.blue_south.economy
	forces.red_drone_economy = review_sites.red_south.economy
	forces.linked_buildings = review_sites.values().map(func(book): return book.production.buildings)
	for building: Dictionary in review_sites.red_south.production.buildings.values(): forces.add_enemy_structure(building)
	use_site("blue_south")
	forces.set_world_buildings(review_sites.blue_south.production.buildings)
	forces.combat_rng.seed = 2711

func _each_site(step: Callable, refresh := true) -> void:
	if review_sites.is_empty():
		super._each_site(step,refresh)
		return
	var first := true
	for id: String in review_sites:
		use_site(id)
		step.call(first)
		first = false
	use_site("blue_south")
	forces._world_buildings = review_sites.blue_south.production.buildings

func _step_site(delta: float, first: bool) -> void:
	if review_sites.has(map_site_id): review_steps[map_site_id] += 1
	super._step_site(delta,first)
	# Forces advances both rosters' freight, but its automatic dispatcher runs only for the final (Blue) view.
	if player_side() == "red" and forces.hauling and forces._haul_wait <= delta:
		ReviewHauling.assign(forces,"red",forces._enemies,forces.haul_blocked)

func builder_workers() -> Array:
	var workers := super.builder_workers()
	# Scripted construction uses build_project; the normal world reads build_queue.
	if review_controller != null:
		workers.append_array(review_controller._builders(player_side()))
	return workers

func _commander_unit_built(building: String, id: String) -> void:
	if review_controller != null:
		review_controller.unit_built(player_side(),building,id)

func _trade_books() -> Dictionary:
	var books := {"":diplomacy}
	for id: String in review_sites: books[id] = review_sites[id].diplomacy
	return books

func _step_capture_points(delta: float) -> void:
	if review_sites.is_empty():
		super._step_capture_points(delta)
		return
	var economies := {}
	var productions := {}
	for id: String in review_sites:
		economies[id] = review_sites[id].economy
		productions[id] = review_sites[id].production
	capture_points.step(delta,forces,economies,productions)
	for event: Dictionary in capture_points.captured_events:
		_notify("%s captured %s" % [event.site,event.id])
		if review_controller != null: review_controller.capture_changed(event)

func _settle_site(delta: float) -> void:
	# Site-local tank accounting normally supplied by the same-faction registry.
	var tank: Dictionary = forces.site_fuel[map_site_id]
	tank.empty = not fuel.step(delta,production_view.production,economy,float(tank.seconds))
	tank.seconds = 0.0
	for kit: String in forces.KITS:
		production_view.production.step_kit_training(kit,delta,forces)
	ProductionView.Production.Training.step_field(delta,forces,production_view.production)

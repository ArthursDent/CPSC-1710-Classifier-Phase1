extends SceneTree

# Economy slice (user design, 2026-11-14) through the world entry point: the revised start, an Iron Mine
# placed beside a deposit with the Bulldozer card, its included Miner, a Steel Mill and Steel in the treasury,
# a Bulldozer-built mountain road, and a save that keeps all of it.
const World = preload("res://shared/world.gd")
const Field = preload("res://campaign/battlefield.gd")
const Landforms = preload("res://shared/landforms.gd")
var failures := 0
var game

func check(ok: bool, message: String) -> void:
	if not ok:
		failures += 1
		printerr(message)

func _initialize() -> void:
	call_deferred("_run")

func run_for(seconds: float) -> void:
	for i in roundi(seconds*2):
		game._physics_process(0.5)

func look_at(point: Vector2, altitude := 260.0) -> void:
	game.focus = World.to_metres(point)
	game.altitude = altitude
	game._update_camera()
	game._sync_units(0.0)

func _builder() -> String:
	return game.forces._units.values().filter(func(u): return u.get("builder",false))[0].id

# A mountain cell (centre inside the mountain) that borders open ground.
func _frontier() -> Vector2i:
	for y in range(1,26):
		for x in range(1,47):
			var cell := Vector2i(x,y)
			if not Field.is_mountain_cell(cell) or Field.is_open_cell(cell): continue
			for fy in range(0,4):
				for fx in range(0,4):
					var key := Field.fine_key(Vector2(cell*Field.CELL_SIZE)+Vector2(fx,fy)*Field.FINE*4.0)
					if Landforms.kind_at(Field.key_center(key)) == "Mountain" and Field.road_error(key) == "": return key
	return Vector2i(-1,-1)

func _run() -> void:
	game = load(ProjectSettings.get_setting("application/run/main_scene")).instantiate()
	root.add_child(game)
	current_scene = game
	game.set_physics_process(false)
	await process_frame
	var view = game.production_view
	var production = view.production
	var forces = game.forces

	# The revised start.
	check(production.buildings.size() == 1 and production.has_operational("construction_center"),"Starts with a Construction Center only")
	check(game.economy.gold == 500.0 and forces._units.size() == 2,"500g, one Infantry squad and one Bulldozer")
	game._refresh()
	check(game.treasury.text.contains("Steel 0"),"The treasury shows Steel: %s" % game.treasury.text)
	var dozer := _builder()
	view.selected = ""
	game.select_unit(dozer)
	view.refresh()
	check(view.build_buttons.has("iron_mine") and view.build_buttons.has("steel_mill") and view.work_buttons.has("road"),"The Bulldozer's bar has Iron Mine, Steel Mill and Road cards")
	check(view.build_buttons.steel_mill.disabled,"The Steel Mill card is locked until an Iron Mine stands")

	# An Iron Mine beside a deposit, placed with the card, claims it and costs 250g.
	var deposit: Dictionary = game.mining.deposits.filter(func(d): return d.id == "IRN-B1")[0]
	var mine_at := Vector2.INF
	for radius: float in [12.0,20.0,28.0]:
		for k in 8:
			var candidate: Vector2 = deposit.position+Vector2.from_angle(TAU*k/8.0)*radius
			if mine_at == Vector2.INF and production.placement_error("iron_mine",candidate,game.mining) == "": mine_at = candidate
	check(mine_at.is_finite(),"A clear site exists beside the deposit")
	look_at(deposit.position)
	view.choose_building("iron_mine")
	check(view.placing == "iron_mine","The Iron Mine card starts placement")
	check(view.try_place(game.screen_position(mine_at)),"Clicking beside the deposit places the mine")
	var mine: Dictionary = production.buildings.values().filter(func(b): return b.kind == "iron_mine")[0]
	check(mine.position.distance_to(mine_at) < 0.1 and deposit.owner == "blue" and is_equal_approx(game.economy.gold,250.0),"The mine leaves the ore clear, claims it and costs 250g")
	game._sync_deposits()
	check(game.deposit_labels["IRN-B1"].text.contains("your mine"),"The deposit label shows the claim: %s" % game.deposit_labels["IRN-B1"].text)
	run_for(120.0)
	check(production.operational(mine.id),"The Bulldozer finishes the Iron Mine")
	var iron_miners: Array = forces._units.values().filter(func(u): return u.get("miner",false) and u.get("resource","") == "iron")
	check(iron_miners.size() == 1,"The mine's free Miner appears, working iron: %d" % iron_miners.size())
	check(game.economy.gold > 250.0 - 1.0,"The free Miner cost nothing: %.0f gold" % game.economy.gold)

	# A Steel Mill, then Steel.
	game.economy.gold = 600.0
	view.selected = ""
	game.select_unit(dozer)
	view.refresh()
	check(not view.build_buttons.steel_mill.disabled,"The Steel Mill card unlocks")
	var spot := Vector2(-1,-1)
	for radius in range(30,100,10):
		for k in 12:
			var at: Vector2 = deposit.position+Vector2.from_angle(TAU*k/12.0)*radius
			if spot.x < 0 and production.placement_error("steel_mill",at,game.mining) == "":
				spot = at
	check(spot.x >= 0,"Found a Steel Mill spot")
	look_at(spot)
	view.choose_building("steel_mill")
	check(view.try_place(game.screen_position(spot)),"Placing the Steel Mill")
	run_for(400.0)
	check(game.mining.steel_made >= 1 and game.mining.ore_delivered >= 50.0,"Ore reaches the mill and becomes Steel: %d steel, %.0f ore" % [game.mining.steel_made,game.mining.ore_delivered])
	game._refresh()
	check(game.treasury.text.contains("Steel %d" % game.economy.stockpiles.steel),"The treasury shows the Steel: %s" % game.treasury.text)

	# A Bulldozer road across a mountain cell.
	var cell := _frontier()
	check(cell.x >= 0,"A mountain cell beside open ground exists")
	var center := Field.key_center(cell)
	game.economy.gold = 100.0
	view.selected = ""
	game.select_unit(dozer)
	view.refresh()
	look_at(center,300.0)
	check(not Field.passable(center,"technical"),"The mountain cell blocks vehicles")
	view.begin_placing("road")
	check(view.placing == "road","The Road card starts placement")
	check(view.try_place(game.screen_position(center)),"Clicking the mountain cell orders the road")
	check(is_equal_approx(game.economy.gold,100.0-5.0*Field.PIECE_FRACTION),"A 5 m road piece costs %.1fg: %.2f" % [5.0*Field.PIECE_FRACTION,game.economy.gold])
	run_for(120.0) # The Bulldozer drives from the outpost to the ridge, then builds for 5 s.
	check(Field.road_cells.has(cell) and Field.passable(center,"technical"),"The Bulldozer builds the road cell and it opens to vehicles")
	look_at(center,300.0)
	view.sync(0.0)
	check(view.work_nodes.has(cell),"The finished road cell is drawn")
	view.begin_placing("road")
	check(game.forces.work_error("road",Field.center_of(Vector2i(2,12))) == "","Open ground takes a road too")
	view.cancel_placing()
	view.cancel_placing()
	forces._units[_builder()].erase("work_cell")

	# Saves keep roads, claims and stock.
	var path := "user://test_world_economy.save"
	var steel: int = game.economy.stockpiles.steel
	check(game.save_game(path),"Saving")
	Field.road_cells.clear()
	deposit.owner = ""
	game.economy.stockpiles.steel = 0
	check(game.load_game(path),"Loading")
	var again: Dictionary = game.mining.deposits.filter(func(d): return d.id == "IRN-B1")[0]
	check(Field.road_cells.has(cell) and again.owner == "blue" and game.economy.stockpiles.steel == steel,"The save restores the road, the claim and the Steel")

	# The site economy steps at 10 Hz with the summed time: two 1/30 s ticks wait, the third earns all three.
	game.site_delta = 0.0
	var gold: float = game.economy.gold
	game._physics_process(1.0/30)
	game._physics_process(1.0/30)
	var waited: float = game.economy.gold
	game._physics_process(1.0/30)
	check(waited == gold and game.economy.gold > gold and game.site_delta == 0.0,"The economy steps every third tick (%.3f, %.3f, %.3f)" % [gold,waited,game.economy.gold])
	game.site_delta = 0.05
	check(game.save_game(path),"Saving mid-interval")
	game.site_delta = 0.0
	check(game.load_game(path) and is_equal_approx(game.site_delta,0.05),"The save keeps the economy time not yet stepped")
	DirAccess.remove_absolute(ProjectSettings.globalize_path(path))
	if not failures:
		print("PASS: revised start, Iron Mine beside a deposit, Steel Mill and Steel, Bulldozer mountain road, save")
	quit(1 if failures else 0)

extends SceneTree

# Iron -> Steel (economy design, 2026-11-14): seeded iron deposits close to each side, an Iron Mine built
# on a deposit (anywhere a Bulldozer can reach) that claims it and includes one Miner, Miners that haul
# Iron Ore to a Steel Mill, and the Mill's 5 Ore -> 1 Steel at up to one per 10 s into the shared stockpile.
const Forces = preload("res://campaign/forces.gd")
const Production = preload("res://campaign/production.gd")
const Economy = preload("res://campaign/economy.gd")
const Mining = preload("res://campaign/mining.gd")
const Data = preload("res://campaign/production_data.gd")
const World = preload("res://shared/world.gd")
var failures := 0

func check(ok: bool, reason: String) -> void:
	if not ok:
		failures += 1
		printerr(reason)

func _iron(mining: Mining, side_letter: String) -> Array:
	return mining.deposits.filter(func(d): return d.get("resource","gold") == "iron" and d.id.begins_with("IRN-"+side_letter))

# An open spot for a building near `around` that the placement rules accept.
func _spot(production: Production, kind: String, around: Vector2) -> Vector2:
	for radius in range(0,120,10):
		for angle in 12:
			var at: Vector2 = around+Vector2.RIGHT.rotated(angle*TAU/12.0)*radius
			if production.placement_error(kind,at) == "":
				return at
	return Vector2(-1,-1)

func _initialize() -> void:
	_settings()
	_deposits()
	_placement()
	_loop()
	if not failures:
		print("PASS: seeded iron deposits, remote claimed Iron Mines with an included Miner, ore hauled to a Steel Mill, 5 ore -> 1 Steel at most every 10 s")
	quit(1 if failures else 0)

func _settings() -> void:
	check(Mining.CAPACITY == 50.0 and Mining.LOAD_RATE == 1.25 and Mining.BASELINE == 0.5,"Gold: capacity 50, 1.25 g/s, mine pays 0.5 g/s")
	check(Data.PRODUCTS.miner.cost == 100.0,"Extra Miner Vehicles cost 100g")
	check(Mining.ORE_RATE == 1.25 and Mining.ORE_PER_STEEL == 5.0 and Mining.STEEL_SECONDS == 10.0,"Ore: 1.25 units/s, 5 ore per Steel, 10 s per Steel")
	var mine: Dictionary = Data.BUILDINGS.iron_mine
	check(mine.cost == 250.0 and mine.seconds == 45.0 and mine.health == 600.0 and mine.includes == "miner" and mine.deposit == "iron","Iron Mine: 250g, 45s, 600 HP, one Miner, on a deposit")
	var mill: Dictionary = Data.BUILDINGS.steel_mill
	check(mill.cost == 250.0 and mill.seconds == 45.0 and mill.health == 800.0 and mill.requires == ["iron_mine"],"Steel Mill: 250g, 45s, 800 HP, needs an operational Iron Mine")
	check(Data.BUILDINGS.gold_mine.includes == "miner","A Gold Mine includes one Miner too")
	check(Data.PRODUCTS.miner.requires.is_empty() and Data.PRODUCTS.miner.buildings.has("iron_mine"),"More Miners need no Vehicle Factory and come from either mine")
	check(Data.SETTINGS.starting_gold == 500.0,"Start with 500g")

func _deposits() -> void:
	var seen := {}
	for seed in [0,1,2,3]:
		var mining := Mining.new(seed)
		for letter in ["B","R"]:
			var iron := _iron(mining,letter)
			check(iron.size() == 2,"Two iron deposits per side (seed %d %s)" % [seed,letter])
			for deposit: Dictionary in iron:
				check(World.terrain_at(deposit.position) == "Open" and World.passable(deposit.position,"technical"),"%s is on open ground" % deposit.id)
				check(deposit.owner == "","%s starts unclaimed" % deposit.id)
				seen[str(deposit.position)] = true
		var blue := _iron(mining,"B")
		check(blue.all(func(d): return d.position.distance_to(Vector2(212,321)) < 100.0),"Blue's iron is close to its base (seed %d)" % seed)
		var red := _iron(mining,"R")
		check(red.all(func(d): return d.position.distance_to(Vector2(915,290)) < 120.0),"Red's iron is close to its base (seed %d)" % seed)
	check(seen.size() > 4,"The seed varies which sites are used: %d distinct" % seen.size())
	check(Mining.new(2).export_state().deposits.any(func(d): return d.id == "IRN-B1") and Mining.new(0).nearest_deposit(Vector2(150,335)).get("resource","") == "gold","Gold lookups ignore iron deposits")

func _placement() -> void:
	var mining := Mining.new(0)
	var production := Production.new()
	var economy := Economy.new()
	economy.gold = 1000.0
	var far: Dictionary = _iron(mining,"R")[0]
	check(production.placement_error("iron_mine",Vector2(30,30),mining) != "","An Iron Mine away from a deposit is refused")
	check(production.placement_error("iron_mine",far.position,null) != "","An Iron Mine needs the deposit list")
	check(far.position.distance_to(Production.OUTPOST) > Production.BUILD_RADIUS,"Red's deposit is beyond the outpost build radius")
	check(production.placement_error("iron_mine",far.position+Vector2(20,0),mining) == "","...but a Bulldozer may place a mine there")
	check(production.placement_error("iron_mine",far.position,mining) == "Keep the ore deposit clear","Iron Mine cannot cover the deposit")
	check(production.placement_error("gold_mine",far.position,mining) != "","Gold Mine cannot cover an ore deposit")
	check(production.requirement_error("steel_mill") != "","A Steel Mill needs an Iron Mine first")
	var id := production.place("iron_mine",far.position+Vector2(20,0),economy,mining,"blue")
	check(id != "" and production.buildings[id].position == far.position+Vector2(20,0) and far.owner == "blue" and is_equal_approx(economy.gold,750.0),"The mine stays beside the deposit, claims it and costs 250g")
	check(production.placement_error("iron_mine",far.position,mining) != "","A claimed deposit takes no second mine")
	check(production.requirement_error("steel_mill") != "","An unfinished Iron Mine does not unlock the Steel Mill")
	var finished := production.step(44.0)
	check(finished.is_empty() and not production.operational(id),"Not finished at 44 s")
	finished = production.step(1.1)
	check(production.operational(id) and finished.size() == 1 and finished[0].product == "miner" and finished[0].kind == "iron_mine" and finished[0].get("free",false),"Finished at 45 s: one free Miner from the Iron Mine")
	check(production.requirement_error("steel_mill") == "","A finished Iron Mine unlocks the Steel Mill")
	check(production.step(100.0).is_empty(),"The included Miner comes only once")
	# Losing the mine frees its deposit: decommissioned, cancelled, destroyed.
	economy.gold = 1000.0
	var beside: Vector2 = far.position+Vector2(20,0)
	check(production.decommission(id,economy,mining) and far.owner == "","Decommissioning frees the deposit")
	id = production.place("iron_mine",beside,economy,mining,"blue")
	check(id != "" and production.cancel_site(id,economy,mining) and far.owner == "","Cancelling frees the deposit")
	id = production.place("iron_mine",beside,economy,mining,"blue")
	check(id != "" and far.owner == "blue","The freed deposit takes a new mine")
	var forces := Forces.new()
	forces.set_world_buildings(production.buildings)
	forces._remove_world_building(id)
	mining.step(0.1,forces,production,economy)
	check(far.owner == "","A destroyed mine frees the deposit")
	var gold := Production.new()
	var mine := gold.add_building("gold_mine",Vector2(240,300))
	var gold_done := gold.step(61.0)
	check(gold_done.size() == 1 and gold_done[0].kind == "gold_mine" and gold_done[0].product == "miner","A Gold Mine also includes its Miner")
	check(gold.queue_error(mine,"miner",500.0) == "","Extra Miners need no Vehicle Factory")

# Mine, mill and one iron Miner, run for a while.
func _loop() -> void:
	var forces := Forces.new()
	forces.theatre = true
	var production := Production.new()
	var economy := Economy.new()
	var mining := Mining.new(0)
	var deposit: Dictionary = _iron(mining,"B")[0]
	deposit.owner = "blue"
	var mine := production.add_building("iron_mine",deposit.position,true)
	var around: Vector2 = deposit.position+Vector2(40,10)
	var mill_at := _spot(production,"steel_mill",around)
	check(mill_at.x >= 0,"A spot for the Steel Mill near the deposit")
	var mill := production.add_building("steel_mill",mill_at,true)
	forces.set_world_buildings(production.buildings)
	var miner := forces.add_product("miner",Production.bay_point("iron_mine",deposit.position))
	forces._units[miner]["resource"] = "iron"
	# A gold Miner beside it with no Gold Mine has nothing to do; the iron Miner must not touch gold.
	var gold_miner := forces.add_product("miner",Production.bay_point("iron_mine",deposit.position)+Vector2(10,0))
	var elapsed := 0.0
	var first_delivery := -1.0
	var steel_times: Array[float] = []
	var made := 0
	while elapsed < 600.0:
		mining.step(0.1,forces,production,economy)
		forces.step(0.1)
		elapsed += 0.1
		if first_delivery < 0.0 and mining.ore_delivered > 0.0:
			first_delivery = elapsed
		if mining.steel_made > made:
			made = mining.steel_made
			steel_times.append(elapsed)
	check(first_delivery > 40.0 and first_delivery < 80.0,"The first load (50 ore at 1.25/s = 40 s plus travel) lands at %.0f s" % first_delivery)
	check(mining.ore_delivered >= 150.0 and mining.ore_delivered == 50.0*roundi(mining.ore_delivered/50.0),"Whole 50-ore trips: %.0f ore delivered" % mining.ore_delivered)
	check(mining.steel_made >= 4 and economy.stockpiles.steel == mining.steel_made,"Steel reaches the shared stockpile: %d made, %d stocked" % [mining.steel_made,economy.stockpiles.steel])
	check(is_equal_approx(mining.ore_delivered,5.0*mining.steel_made+production.buildings[mill].get("ore",0.0)),"No ore is lost: %.0f in = 5 x %d + %.0f stored" % [mining.ore_delivered,mining.steel_made,production.buildings[mill].get("ore",0.0)])
	var gaps := true
	for i in range(1,steel_times.size()):
		if steel_times[i]-steel_times[i-1] < 9.9:
			gaps = false
	check(gaps,"A mill makes at most one Steel per 10 s: %s" % [steel_times])
	check(economy.gold == 300.0 and mining.delivered == 0.0,"The iron Miner never touches gold")
	check(not forces._units[gold_miner].has("mining") or forces._units[gold_miner].mining.load == 0.0,"A gold Miner with no Gold Mine stays idle")

	# No Steel Mill: the Miner has nowhere to deliver, so it does not work.
	var bare_forces := Forces.new()
	bare_forces.theatre = true
	var bare := Production.new()
	var bare_mining := Mining.new(0)
	var bare_deposit: Dictionary = _iron(bare_mining,"B")[0]
	bare_deposit.owner = "blue"
	bare.add_building("iron_mine",bare_deposit.position,true)
	bare_forces.set_world_buildings(bare.buildings)
	var idle := bare_forces.add_product("miner",Production.bay_point("iron_mine",bare_deposit.position))
	bare_forces._units[idle]["resource"] = "iron"
	var bare_economy := Economy.new()
	for _i in 300:
		bare_mining.step(0.1,bare_forces,bare,bare_economy)
		bare_forces.step(0.1)
	check(bare_mining.ore_delivered == 0.0 and bare_forces._units[idle].mining.load == 0.0,"An iron Miner with no Steel Mill stays idle")

	# Saves carry the claims and the counters.
	var restored := Mining.new(0)
	restored.import_state(mining.export_state())
	check(restored.deposit_by_id(deposit.id).owner == "blue" and restored.steel_made == mining.steel_made and restored.ore_delivered == mining.ore_delivered,"Mining state round-trips through a save")

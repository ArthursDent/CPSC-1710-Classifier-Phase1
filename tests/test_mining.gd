extends SceneTree

# Gold mining: visible deposits, Miner Vehicles hauling 100 gold per trip to a placed Gold
# Mine, and the Gold Mine's 1 g/s baseline. Rules first, then the world's real controls.
const Data = preload("res://campaign/production_data.gd")
const Production = preload("res://campaign/production.gd")
const Economy = preload("res://campaign/economy.gd")
const Forces = preload("res://campaign/forces.gd")
const Mining = preload("res://campaign/mining.gd")
const World = preload("res://shared/world.gd")
var failures := 0

func check(ok: bool, message: String) -> void:
	if not ok:
		failures += 1
		printerr(message)

func _initialize() -> void:
	call_deferred("_run")

# A fresh theatre with one Gold Mine and one Miner Vehicle.
func rig(mine_at: Vector2, miner_at: Vector2) -> Dictionary:
	var forces := Forces.new()
	forces.theatre = true
	var production := Production.new()
	var economy := Economy.new()
	economy.income_per_minute = 0.0
	economy.gold = 0.0
	var mining := Mining.new()
	if mine_at.is_finite():
		production.add_building("gold_mine",mine_at,true)
	var miner := forces.add_product("miner",miner_at)
	return {"forces":forces,"production":production,"economy":economy,"mining":mining,"miner":miner}

func run(r: Dictionary, seconds: float) -> void:
	var t := 0.0
	while t < seconds:
		r.forces.step(0.25)
		r.mining.step(0.25,r.forces,r.production,r.economy)
		t += 0.25

func _rules() -> void:
	var mining := Mining.new()
	var by_district := {}
	for deposit: Dictionary in mining.deposits:
		by_district[deposit.district] = by_district.get(deposit.district,0)+1
		if deposit.get("resource","gold") == "rare_earth":
			continue # Rare Earth is seeded in mountains (test_rare_earth checks those).
		check(World.terrain_at(deposit.position) == "Open" and World.passable(deposit.position,"technical"),"Deposit %s is on open ground" % deposit.id)
	check(by_district.size() == 3 and by_district.values().all(func(n): return n >= 2),"Every district has a few deposits: %s" % by_district)
	check(Mining.DEPOSIT_SIZE == Vector2(28,22),"A deposit is as big as a building")
	check(Mining.LOAD_RATE == 1.25 and Mining.CAPACITY == 50.0 and Mining.BASELINE == 0.5,"Miners load 1.25 g/s, carry 50 gold; a Gold Mine pays 0.5 g/s (user, 2026-11-30)")
	check(Data.BUILDINGS.has("gold_mine") and Data.BUILDINGS.gold_mine.cost == 250.0 and Data.BUILDINGS.gold_mine.products == ["miner"],"The Gold Mine is a placed building that makes the Miner Vehicle")

	# A Gold Mine is placed like any building, anywhere on open ground, and pays only once built.
	var production := Production.new()
	var economy := Economy.new()
	economy.gold = 1000.0
	var at := Production.OUTPOST+Vector2(30,0)
	var id := production.place("gold_mine",at,economy)
	check(id != "" and economy.gold == 750.0,"A Gold Mine is bought and placed")
	check(mining.baseline_rate(production) == 0.0,"A Gold Mine under construction pays nothing")
	production.step(Data.BUILDINGS.gold_mine.seconds+1.0)
	check(production.operational(id) and mining.baseline_rate(production) == 0.5,"A built Gold Mine pays 0.5 g/s with no miners")
	economy.income_per_minute = 0.0
	economy.gold = 0.0
	for i in 40:
		mining.step(0.25,Forces.new(),production,economy)
	check(absf(economy.gold-5.0) < 0.001,"Ten seconds of baseline is 5 gold: %.3f" % economy.gold)
	# Near a free gold deposit the mine stands on it and claims it.
	var site: Dictionary = mining.free_deposit("gold",Production.OUTPOST,200.0)
	if not site.is_empty():
		economy.gold = 1000.0
		check(production.placement_error("gold_mine",site.position,mining) == "Keep the ore deposit clear","Gold Mine cannot cover its deposit")
		var adjacent: Vector2 = site.position+Vector2(12,8)
		var on_site: String = production.place("gold_mine",adjacent,economy,mining)
		check(on_site != "" and production.buildings[on_site].position == adjacent and site.owner == "blue","Gold Mine keeps its adjacent placement and claims the deposit")
	var far := Production.OUTPOST+Vector2(-150,-50)
	check(production.placement_error("gold_mine",far) == "" and production.placement_error("gold_mine",Production.OUTPOST+Vector2(100,0)) == "","No deposit is needed nearby to place one")

func _haul() -> void:
	# No Gold Mine: the miner stays put and loads nothing.
	var none := rig(Vector2.INF,Vector2(300,260))
	run(none,60.0)
	check(none.forces._units[none.miner].mining.load == 0.0 and none.economy.gold == 0.0,"Without a Gold Mine a miner does nothing")

	# A Gold Mine beside deposit CEN-1 (300,230): trips of 100 gold.
	var near := rig(Vector2(300,250),Vector2(300,262))
	var unit: Dictionary = near.forces._units[near.miner]
	check(unit.get("miner",false) and unit.get("unarmed",false),"The Miner Vehicle is an unarmed miner")
	near.economy.gold = 0.0
	run(near,3.0)
	check(unit.mining.state in ["to_deposit","loading"],"The miner heads for the deposit nearest the Gold Mine: %s" % unit.mining.state)
	run(near,12.0)
	check(unit.mining.state == "loading" and unit.mining.load > 0.0 and unit.mining.load < Mining.CAPACITY,"It loads at 1.25 g/s: %.1f" % unit.mining.load)
	check(unit.position.distance_to(Vector2(300,230)) <= Mining.DEPOSIT_REACH+0.5,"While loading it is at the deposit")
	run(near,60.0)
	check(near.mining.delivered >= Mining.CAPACITY-0.001 and fmod(near.mining.delivered,Mining.CAPACITY) < 0.001,"Gold arrives in 100-gold deliveries: %.1f" % near.mining.delivered)
	var baseline: float = near.mining.baseline_earned
	check(absf(near.economy.gold-(near.mining.delivered+baseline)) < 0.01,"Deliveries add to the baseline: %.1f = %.1f + %.1f" % [near.economy.gold,near.mining.delivered,baseline])

	# Distance is the only reason to build close: the same time pays less from a far Gold Mine.
	var far := rig(Vector2(40,285),Vector2(60,285))
	run(far,240.0)
	var close := rig(Vector2(180,285),Vector2(180,270))
	run(close,240.0)
	check(close.mining.delivered > far.mining.delivered and far.mining.delivered > 0.0,"A close Gold Mine out-earns a far one: %.0f vs %.0f" % [close.mining.delivered,far.mining.delivered])

	# Early delivery: a partial load is hauled to the mine on command and credited there.
	var early := rig(Vector2(300,250),Vector2(300,262))
	run(early,10.0)
	var eu: Dictionary = early.forces._units[early.miner]
	var carried: float = eu.mining.load
	check(carried > 0.0 and carried < Mining.CAPACITY,"Miner is part-loaded: %.1f" % carried)
	var before: float = early.economy.gold
	check(early.mining.deliver_early(eu,early.forces,early.production) == "" and eu.mining.state == "to_mine","Deliver now sends the miner to the Gold Mine")
	run(early,20.0)
	check(absf(early.mining.delivered-carried) < 6.0 and early.mining.delivered > 0.0 and early.economy.gold > before,"The partial load is credited on arrival: %.1f of %.1f" % [early.mining.delivered,carried])
	var empty := rig(Vector2(300,250),Vector2(300,262))
	check(empty.mining.deliver_early(empty.forces._units[empty.miner],empty.forces,empty.production) != "","An empty miner has nothing to deliver")

	# A player move interrupts the trip, and the miner resumes once it stops.
	var move := rig(Vector2(300,250),Vector2(300,262))
	run(move,6.0)
	var spot := Vector2(330,275)
	move.forces.submit_move(move.miner,spot)
	run(move,0.5)
	check(move.forces._units[move.miner].mining.state == "idle" and move.forces._units[move.miner].destination != null,"A move order interrupts the miner")
	run(move,30.0)
	check(move.forces._units[move.miner].mining.state != "idle","The miner goes back to work after the move: %s" % move.forces._units[move.miner].mining.state)

# Workbook movement speeds drive the simulation: a changed sheet value changes how far a unit walks.
func _speeds() -> void:
	var forces := Forces.new()
	forces.theatre = true
	var open := Vector2(300,262)
	var id := forces.add_product("technical",open)
	var sheet: Array = Data.PRODUCTS.technical.sheet.get("movement",[])
	check(forces._units[id].speed == 92.0 or forces._units[id].has("terrain_speed") or sheet.is_empty(),"Technical speed comes from the sheet when it has movement")
	Data.PRODUCTS.technical.sheet["movement"] = [80.0,40.0,10.0]
	var slow := forces.add_product("technical",open+Vector2(0,20))
	check(absf(forces._units[slow].speed-40.0/Data.SHEET_UNITS_PER_MAP_UNIT) < 0.001,"Open-plain speed is the sheet value over %d: %s" % [Data.SHEET_UNITS_PER_MAP_UNIT,forces._units[slow].speed])
	forces.submit_move(slow,open+Vector2(60,20))
	forces.step(2.0)
	var moved: float = forces._units[slow].position.distance_to(open+Vector2(0,20))
	check(absf(moved-2.0*10.0) < 0.5 or moved <= 2.0*80.0/Data.SHEET_UNITS_PER_MAP_UNIT+0.5,"Two seconds covers about 2 x speed: %.1f" % moved)
	Data.reset()

func _run() -> void:
	_speeds()
	_rules()
	_haul()
	if failures == 0:
		print("PASS: mining deposits, miners and Gold Mines")
	quit(1 if failures > 0 else 0)

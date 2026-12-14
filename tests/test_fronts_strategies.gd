extends SceneTree

# Strategy behavior through the real fronts start. Fixtures below isolate execution;
# only natural_start exercises an untouched opening economy.
const Fronts = preload("res://campaign/commander/fronts_commander.gd")
const Orders = preload("res://campaign/commander/orders.gd")
const Save = preload("res://world/world_save.gd")
const Field = preload("res://campaign/battlefield.gd")
const Breaching = preload("res://campaign/breaching.gd")
const Hauling = preload("res://campaign/hauling.gd")
const STEP := 0.05
var failures := 0
var game

func check(ok: bool, message: String) -> void:
	if not ok:
		failures += 1
		printerr("FAIL: "+message)

func _initialize() -> void:
	call_deferred("_run")

func start(red: String, blue: String) -> void:
	if game != null:
		game.free()
		await process_frame
	game = load(ProjectSettings.get_setting("application/run/main_scene")).instantiate()
	game.map_options = {"template":"fronts","site":"blue_north","red":red,"blue":blue}
	game.sim_only = true
	root.add_child(game)
	current_scene = game
	game.set_physics_process(false)
	game.set_process(false)
	await process_frame
	game.auto_haul = false

func run(seconds: float, done: Callable) -> float:
	var elapsed := 0.0
	while elapsed < seconds and not done.call():
		game._physics_process(STEP)
		elapsed += STEP
	return elapsed

func roster(side: String) -> Dictionary:
	return game.forces._enemies if side == "red" else game.forces._units

func producer(side: String):
	return game.commander.red_production if side == "red" else game.commander.production

func provider(side: String):
	return game.commander.provider if side == "red" else game.commander.blue_provider

func bank(side: String):
	return game.commander.red_economy if side == "red" else game.economy

func seen(side: String) -> Dictionary:
	return game.commander.observation() if side == "red" else game.commander.blue_observation()

func book(side: String):
	return game.commander.orders if side == "red" else game.commander.blue_orders

func add(side: String, product: String, at: Vector2) -> String:
	var id: String = game.forces.add_enemy_product(product,at) if side == "red" else game.forces.add_product(product,at)
	if id != "": roster(side)[id]["home_site_id"] = side+"_hub"
	return id

func fund(side: String) -> void:
	bank(side).gold = 10000.0
	bank(side).population = 10000.0
	bank(side).working_age = 10000.0
	for resource: String in bank(side).stockpiles: bank(side).stockpiles[resource] = 100

func production_choices() -> void:
	for name: String in Fronts.names():
		var scripted = Fronts.provider_for(name)
		if name == "infantry_rush": check(not scripted._plan().has("embassy"),"Infantry rush builds no Embassy")
		if name in ["armor","balanced","turtle"]: check(scripted._plan().has("artillery_factory") and scripted.personality.mix.has("artillery_105"),name+" obtains artillery")
		if name == "armor": check(scripted.personality.mix.has("breacher"),"Armor purchases a Breacher")
		if name == "air": check(scripted.personality.mix.has("apache") and scripted.personality.mix.has("f18") and not scripted.personality.mix.has("chinook"),"Air purchases Apache and F18 without Chinook")
		if name == "helicopter_flank":
			check(scripted.personality.mix.has("apache") and scripted.personality.attack_at == 900.0,"Helicopter flank fields Apaches and masses a larger first wave")
			check(scripted._gap({"chinook":1,"infantry":12,"technical":2,"apache":2},{"chinook":225.0},{}) == "chinook","A second Chinook may be bought")
			check(scripted._gap({"chinook":2,"infantry":12,"technical":2,"apache":2},{"chinook":225.0},{}) != "chinook","Two Chinooks suppress further transport purchases")
		# A current air sighting permits a limited AA response; stale or hidden reports do not.
		var view := {"own":{"units":[],"economy":{"buildings":[]}},"reports":[],"contacts":[]}
		var legal := {"orders":[{"type":"build_unit","products":[{"product":"s300","cost":{"gold":100.0}}]}],"unavailable":[]}
		check(scripted._builds(view,legal,[10000.0],[]).is_empty(),name+" does not buy AA without an air threat")
		scripted._air_threat = true
		check(scripted._builds(view,legal,[10000.0],[]).any(func(o): return o.product == "s300"),name+" can answer observed air")
		view.own.units = [{"product":"s300"},{"product":"s300"}]
		check(scripted._builds(view,legal,[10000.0],[]).is_empty(),name+" caps the AA response at two")

func lift_capacity() -> void:
	var scripted = Fronts.provider_for("helicopter_flank")
	var view := {"waypoints":{"pickup":Vector2.ZERO},"own":{"units":[]}}
	for index in 6:
		view.own.units.append({"id":"r%d" % index,"product":"infantry","role":"combat","position":Vector2.ZERO,"hp":300.0,"max_hp":300.0,"order":{}})
	check(scripted._lift_reserve(view).is_empty(),"No infantry is reserved before a transport exists")
	var carrier := {"id":"lift","product":"chinook","position":Vector2.ZERO,"landed":true,"cargo_load":0,"capacity":24}
	view.own.units.append(carrier)
	check(scripted._lift_reserve(view).size() == 2,"Reserve only two full companies for 24 seats, leaving four for ground waves")
	scripted.wave = ["r0"]
	check(not scripted._lift_reserve(view).has("r0"),"Lift does not steal an active ground-wave member")
	carrier.position = Vector2(100,0)
	check(scripted._lift_reserve(view).is_empty(),"An away transport reserves no fresh infantry")

func supplier_saving() -> void:
	var scripted = Fronts.provider_for("turtle")
	var supplier := {"supplier":"steel","resource":"Steel","agreed":true,"meeting_fee":100.0,"in_transit":0,"minimum_order":10,"unit_price":10.0}
	var view := {"own":{"units":[],"economy":{"buildings":[],"structures":[],"stockpiles":{"steel":0},"trade":{"embassy":true,"idle_trucks":1,"suppliers":[supplier]}}}}
	var budget := [75.0]
	check(scripted._trade(view,budget,[]).is_empty() and budget[0] == 0.0,"Save 75g toward a required 100g import instead of spending it on infantry")
	budget[0] = 100.0
	check(scripted._trade(view,budget,[]).any(func(o): return o.action == "import") and budget[0] == 0.0,"The saved fund buys the minimum Steel shipment")
	supplier.in_transit = 10
	budget[0] = 75.0
	check(scripted._trade(view,budget,[]).is_empty() and budget[0] == 75.0,"Materials already on the road leave money for ordinary production")
	supplier.agreed = false
	check(scripted._trade(view,budget,[]).is_empty() and budget[0] == 0.0,"Save for the supplier meeting too")
	scripted = Fronts.provider_for("air")
	scripted._fuel_needed = true
	supplier.supplier = "fuel"
	supplier.agreed = true
	supplier.in_transit = 0
	budget[0] = 150.0
	check(scripted._trade(view,budget,[]).is_empty() and budget[0] == 0.0,"Save for the required 200g fuel batch")
	scripted = Fronts.provider_for("helicopter_flank")
	supplier.supplier = "steel"
	view.own.economy.catalogue = [{"product":"chinook","error":"Needs 1 Steel"}]
	budget[0] = 75.0
	check(scripted._trade(view,budget,[]).is_empty() and budget[0] == 0.0 and scripted.personality.trade.get("supplier","") == "steel","A required Chinook material starts supplier saving without waiting for an enemy aircraft sighting")
	scripted.personality.trade.clear()
	view.own.economy.catalogue[0].error = "Needs 1 Steel in store"
	budget[0] = 75.0
	check(scripted._trade(view,budget,[]).is_empty() and budget[0] == 0.0 and scripted.personality.trade.get("supplier","") == "steel","Hauled factory shortages also start supplier saving")
	var restored = Fronts.provider_for("helicopter_flank")
	restored.restore_tactics(scripted.export_tactics())
	check(restored.personality.trade == scripted.personality.trade,"The dynamically enabled supplier plan survives tactics restore even when a later catalogue masks the shortage")
	view.own.economy.buildings = [{"kind":"iron_mine","build_remaining":30.0}]
	view.own.units = [{"role":"builder"}]
	budget[0] = 150.0
	scripted._structures(view,budget,[])
	check(budget[0] == 0.0,"While the lift chain is under construction, save for its next payment")
	view.own.units.clear()
	budget[0] = 150.0
	scripted._structures(view,budget,[])
	check(budget[0] == 150.0,"A lost builder leaves funds available for its replacement")

func medium_saving() -> void:
	var view := {"time":100.0,"own":{"units":[{"role":"builder","moving":false,"order":{}}],"economy":{"gold":100.0,
		"buildings":["barracks","gold_mine","vehicle_factory"].map(func(k): return {"kind":k,"build_remaining":0.0}),
		"structures":[{"kind":"iron_mine","cost":300.0,"error":""}]}}}
	var budget := [100.0]
	Fronts.provider_for("helicopter_flank","medium")._structures(view,budget,[])
	check(budget[0] == 0.0,"Medium saves for its next planned building instead of recruiting with the gold")

func medium_fronts_economy() -> void:
	var medium = Fronts.provider_for("armor","medium")
	# A missing level the mix needs: hold gold once gold is the only shortfall.
	var factory := {"id":"vf","level":1,"upgrade_error":"Needs 150g","upgrade_cost":150.0,"materials":{"steel":2,"semiconductor_chips":0}}
	var budget := [100.0]
	medium._save_upgrade(factory,{"steel":5},budget)
	check(budget[0] < 100.0,"Medium holds gold for a Vehicle Factory level")
	budget[0] = 100.0
	medium._save_upgrade(factory,{"steel":0},budget)
	check(budget[0] == 100.0,"...but not while its Steel is missing")
	budget[0] = 100.0
	Fronts.provider_for("armor")._save_upgrade(factory,{"steel":5},budget)
	check(budget[0] == 100.0,"Easy does not save for upgrades")
	# An operating Steel Mill replaces Steel imports.
	var supplier := {"supplier":"steel","resource":"Steel","agreed":true,"meeting_fee":100.0,"in_transit":0,"minimum_order":10,"unit_price":10.0}
	var view := {"time":500.0,"own":{"units":[],"economy":{"gold":50.0,"buildings":[{"kind":"steel_mill","build_remaining":0.0}],"structures":[],"catalogue":[],
		"stockpiles":{"steel":0},"trade":{"embassy":true,"idle_trucks":1,"suppliers":[supplier]}}}}
	medium.personality.trade = {"supplier":"steel","batch":4}
	budget[0] = 50.0
	check(medium._trade(view,budget,[]).is_empty() and budget[0] == 50.0 and medium.personality.trade.supplier == "steel","Medium with a Steel Mill neither imports nor saves for Steel")
	view.own.economy.buildings[0].build_remaining = 30.0
	budget[0] = 150.0
	check(medium._trade(view,budget,[]).any(func(o): return o.action == "import"),"...and still imports before the mill operates")

func medium_odds_relax() -> void:
	await start("armor","armor")
	var view := seen("red").duplicate(true)
	var scratch = Fronts.provider_for("armor","medium")
	scratch.phase = "massing"
	scratch.personality.attack_at = 1.0
	scratch.personality.breach = false
	view.time = 400.0
	scratch.attack_wait = 200.0 # A full wave has waited past the bypass time.
	for i in 40: view.reports.append({"id":"odds-%d" % i,"type":"unit","kind":"tank","position":view.objectives[0].position,"age":0.0,"hp_fraction":1.0})
	scratch._waves(view,Orders.available(view),{"events":[]})
	check(scratch.counters.odds_bypassed == 1 and scratch.personality.odds == 2.0,"Medium on Fronts bypasses a long-unmet odds gate for one decision")

func lift_rally() -> void:
	await start("helicopter_flank","helicopter_flank")
	for side: String in ["red","blue"]:
		var barracks: Dictionary = producer(side).buildings.values().filter(func(b): return b.kind == "barracks")[0]
		var pickup: Vector2 = barracks.position+Vector2(0,18)
		for id: String in roster(side).keys():
			if roster(side)[id].get("variant","") in ["infantry","chinook"]: roster(side).erase(id)
		game.commander._set_rallies(side)
		check(barracks.rally == game.commander.staging(side),side+" infantry marches forward while no Chinook exists")
		add(side,"chinook",pickup)
		game.commander._set_rallies(side)
		check(barracks.rally == pickup,side+" infantry gathers at the hub for a Chinook")
		for i in 2: add(side,"infantry",pickup+Vector2(i*8,0))
		game.commander._set_rallies(side)
		check(barracks.rally == game.commander.staging(side),side+" only one Chinook load waits at the hub")

func natural_start() -> void:
	await start("drone_raid","drone_raid")
	var original_red: Array = roster("red").keys()
	check(game.commander.fronts_name == "drone_raid" and game.commander.blue_name == "drone_raid","Normal map options start new strategies on both sides")
	for side: String in ["red","blue"]:
		var view := seen(side)
		check(view.get("waypoints",{}).has_all(["pickup","flank_landing"]),side+" sees pickup and flank waypoints")
		check(Orders.resolve("pickup",view) == view.get("waypoints",{}).get("pickup"),side+" pickup resolves")
		check(Orders.resolve("flank_landing",view) == view.get("waypoints",{}).get("flank_landing"),side+" flank landing resolves")
	run(120.0,func(): return ["red","blue"].all(func(s): return producer(s).buildings.values().any(func(b): return b.kind in ["embassy","uav_factory"])))
	for side: String in ["red","blue"]:
		var made: Array = producer(side).buildings.values().filter(func(b): return b.kind in ["embassy","uav_factory"])
		check(not made.is_empty(),side+" untouched economic start begins raid infrastructure")
		check(book(side).orders.values().any(func(o): return o.type == "build_structure"),side+" infrastructure uses commander construction orders")
	print("Natural raid infrastructure: Red %s, Blue %s" % [producer("red").buildings.values().map(func(b): return b.kind),producer("blue").buildings.values().map(func(b): return b.kind)])
	var produced := func(): return roster("red").values().filter(func(u): return u.id not in original_red and not u.get("structure",false) and u.kind != "delivery_truck")
	run(90.0,func(): return not produced.call().is_empty())
	check(not produced.call().is_empty(),"Normal Red production completes a paid unit")
	check(produced.call().all(func(u): return u.get("home_site_id","") == "red_hub"),"Red-produced units pay their own hub for fuel and UAV stock")
	check(produced.call().all(func(u): return game.forces._bank(u,true) == bank("red")),"New Red units use Red's actual economy")

func lift_and_save() -> void:
	await start("helicopter_flank","helicopter_flank")
	# Remove the starting defensive armies so the lift check isolates transport.
	for side: String in ["red","blue"]:
		for id: String in roster(side).keys():
			var unit: Dictionary = roster(side)[id]
			if unit.kind in ["rifle","technical"] and not (unit.get("builder",false) or unit.get("miner",false)): roster(side).erase(id)
	var lifts := {}
	var riders := {}
	for side: String in ["red","blue"]:
		fund(side)
		var pickup: Vector2 = seen(side).waypoints.pickup
		lifts[side] = add(side,"chinook",pickup+Vector2(0,12))
		roster(side)[lifts[side]].landed = true
		riders[side] = [add(side,"infantry",pickup+Vector2(0,12)),add(side,"infantry",pickup+Vector2(-8,0))]
		for index in 3: add(side,"infantry",seen(side).home+Vector2(0,index*8))
	var loaded := func(): return ["red","blue"].all(func(s): return roster(s).has(lifts[s]) and game.forces.transport_load(roster(s)[lifts[s]]) > 0)
	var used := run(90.0,loaded)
	check(loaded.call(),"Both flank commanders board hub infantry within 90 s (%.1f)" % used)
	if not loaded.call(): return
	for side: String in ["red","blue"]:
		check(not roster(side).has(riders[side][0]),side+" adjacent rider boards immediately without invalidating order execution")
		var view := seen(side).duplicate(true)
		var scratch = Fronts.provider_for("helicopter_flank")
		scratch.restore_tactics(provider(side).export_tactics())
		scratch._boarding.clear()
		scratch._lift_stage[lifts[side]] = "outbound"
		scratch._lift_aim[lifts[side]] = view.waypoints.flank_landing
		view.waypoints.flank_landing += Vector2(0,100)
		var by_id := {}
		for unit: Dictionary in view.own.units: by_id[unit.id] = unit
		var redirected: Array = scratch._air(view,by_id,{},[])
		check(not redirected.any(func(o): return o.type == "defend_position" and o.target == "flank_landing" and lifts[side] in o.units),side+" loaded flight keeps its original landing zone when objectives change")
		check(scratch.export_tactics().lift_aim[lifts[side]] != view.waypoints.flank_landing,side+" original flight aim stays saved")
		by_id[lifts[side]].position = scratch._lift_aim[lifts[side]]
		by_id[lifts[side]].landed = false
		var arrived: Array = scratch._air(view,by_id,{},[])
		check(arrived.any(func(o): return o.type == "land" and lifts[side] in o.units),side+" flight lands at its saved aim despite a new objective")
	var before := Save.snapshot(game)
	var plans: Dictionary = game.commander.export_live()
	check(Save.restore(game,before) == "","An active two-sided lift restores")
	check(game.commander.export_live().tactics == plans.tactics and game.commander.export_live().blue.tactics == plans.blue.tactics,"Both provider plans survive active-lift save/load")
	for side: String in ["red","blue"]:
		check(game.forces.transport_load(roster(side)[lifts[side]]) > 0,side+" cargo survives save/load")
	var delivered_sides := {}
	var carried := {"red":{},"blue":{}}
	var delivered := func():
		for side: String in ["red","blue"]:
			if delivered_sides.has(side): continue
			var carrier: Dictionary = roster(side).get(lifts[side],{})
			if carrier.is_empty(): continue
			for rider: Dictionary in carrier.get("cargo",[]):
				if rider.id in riders[side]: carried[side][rider.id] = true
			var aim: Vector2 = provider(side)._lift_aim.get(lifts[side],Vector2.INF)
			if not carrier.get("landed",false) or carrier.position.distance_to(aim) > 12.0: continue
			if riders[side].any(func(id): return carried[side].has(id) and roster(side).has(id) and roster(side)[id].position.distance_to(aim) < 40.0):
				delivered_sides[side] = aim
		return delivered_sides.size() == 2
	used = run(360.0,delivered)
	delivered.call()
	# The scout walks home at workbook infantry pace before the 900 HP ground wave can form.
	var attacked := func(): return ["red","blue"].all(func(s): return book(s).orders.values().any(func(o): return o.type == "attack_objective" and o.target.begins_with("outpost:")))
	run(150.0,attacked)
	for side: String in ["red","blue"]:
		var carrier: Dictionary = roster(side).get(lifts[side],{})
		var positions: Array = riders[side].map(func(id): return [id,roster(side).get(id,{}).get("position","aboard or absent")])
		check(delivered_sides.has(side),side+" restored lift unloads original carried infantry at its actual flank aim (%.1f s); carrier=%s aim=%s stage=%s fuel=%s empty=%s riders=%s carried=%s" % [used,
			{"position":carrier.get("position"),"destination":carrier.get("destination"),"landed":carrier.get("landed"),"cargo":carrier.get("cargo",[])},
			provider(side)._lift_aim.get(lifts[side]),provider(side)._lift_stage.get(lifts[side]),bank(side).stockpiles.get("fuel"),
			game.forces.red_fuel_empty if side == "red" else game.forces.fuel_empty,positions,carried[side]])
		var history: Array = book(side).orders.values()
		check(history.any(func(o): return o.type == "attack_objective" and o.target.begins_with("outpost:")),side+" also sends a ground attack")
		check(game.commander.rejected[side].is_empty(),side+" lift has no rejected orders: %s" % [game.commander.rejected[side]])
	# A completed first sortie must not require another loaded carrier to release a later ground wave.
	var fresh := add("red","infantry",seen("red").home)
	var view := seen("red").duplicate(true)
	var scratch = Fronts.provider_for("helicopter_flank")
	scratch.restore_tactics(provider("red").export_tactics())
	scratch.phase = "massing"
	scratch.wave.clear()
	scratch.personality.attack_at = 1.0
	scratch.personality.push_after = 0.0
	scratch.personality.odds = 0.0
	view.own.units = view.own.units.filter(func(u): return u.product != "chinook")
	var later: Dictionary = scratch._waves(view,Orders.available(view),{"events":[]})
	check(later.orders.any(func(o): return o.type == "attack_objective" and fresh in o.get("units",[])),"After the first lift, a fresh ground wave leaves even with no surviving carrier")

func armor_breaches() -> void:
	await start("armor","armor")
	var cells := {}
	var issued := {}
	var smoked := {"red":false,"blue":false}
	for side: String in ["red","blue"]:
		fund(side)
		var view := seen(side)
		var entries: Array = view.get("breaches",[])
		check(not entries.is_empty(),side+" knows public breach entries")
		if entries.is_empty(): continue
		var entry: Dictionary = entries[0]
		var at: Vector2 = entry.position
		var id := add(side,"breacher",at+Vector2(0,-12))
		var plan := Breaching.plan(game.forces,roster(side)[id],at)
		check(not plan.is_empty() and not plan.has("error"),side+" named entry has a working position")
		if plan.is_empty() or plan.has("error"): continue
		roster(side)[id].position = plan.stand
		var gun: String = add(side,"artillery_105",plan.stand+Vector2(0,-50))
		var preparation := []
		var view_with_gun := seen(side)
		provider(side)._support(view_with_gun,Orders.available(view_with_gun),preparation)
		check(preparation.any(func(o): return o.type == "lay_guns" and gun in o.units),side+" artillery prepares siege fire while the ground force masses")
	# Starting defenders are removed to isolate the breaching order's movement/work.
	for side: String in ["red","blue"]:
		for id: String in roster(side).keys():
			var unit: Dictionary = roster(side)[id]
			if unit.kind in ["rifle","technical"] and not (unit.get("breacher",false) or unit.get("builder",false) or unit.get("miner",false)): roster(side).erase(id)
	for side: String in ["red","blue"]:
		var infantry := add(side,"infantry",seen(side).home)
		roster(side)[infantry].dps = 0.0
		roster(side)[infantry].fire_range = 0.0
		provider(side).phase = "massing"
		provider(side).personality.push_after = 0.0
		provider(side).personality.attack_at = 1.0
		provider(side).personality.odds = 0.0
	run(240.0,func(): # The escort walks ~600 at workbook infantry pace (~190 s).
		for side: String in ["red","blue"]:
			if not issued.has(side):
				var breaches: Array = book(side).orders.values().filter(func(o): return o.type == "breach")
				if not breaches.is_empty():
					issued[side] = breaches[0].duplicate(true)
					cells[side] = Field.fine_key(issued[side].point)
			var target: Vector2 = seen(side).objectives[0].position
			if game.forces.shell_effects.any(func(e): return e.type == "smoke" and e.position.distance_to(target) < 30.0): smoked[side] = true
		return issued.size() == 2 and smoked.values().all(func(v): return v) and cells.values().all(func(cell): return Field.bridge_cells.has(cell) or game.forces.field.structures.get(cell,"") not in ["minefield","trench"]))
	for side: String in ["red","blue"]:
		check(issued.has(side),side+" armor issues a breach order; rejected=%s" % [game.commander.rejected[side]])
		if issued.has(side):
			var cell: Vector2i = cells[side]
			check(Field.bridge_cells.has(cell) or game.forces.field.structures.get(cell,"") not in ["trench","minefield"],side+" armor breaches its ordered outpost obstacle; order=%s cell=%s obstacle=%s rejected=%s" % [issued[side],cell,game.forces.field.structures.get(cell,""),game.commander.rejected[side]])
		check(smoked[side],side+" armor lays guns and fires smoke on its attack objective")

# A breaching vehicle goes in only with a ground fighter already beside the obstacle.
func breach_escort() -> void:
	var strategy = provider("red")
	strategy.phase = "attacking"
	var target := Vector2(500,500)
	var breacher := {"id":"B","product":"breacher","role":"support","position":Vector2(300,500)}
	var fighter := {"id":"F","product":"infantry","role":"combat","position":target+Vector2(-60,0)}
	var view := {"breaches":[{"id":"breach:enemy_base:1:1","objective":"enemy_base","position":target}],"own":{"units":[breacher]}}
	var orders := []
	strategy._breach(view,orders)
	check(orders.is_empty(),"An unescorted breaching vehicle is held back")
	view.own.units.append(fighter)
	strategy._breach(view,orders)
	check(orders.size() == 1 and orders[0].type == "breach","With a fighter at the obstacle it goes in")

func raid_strikes() -> void:
	await start("drone_raid","drone_raid")
	for side: String in ["red","blue"]:
		for id: String in roster(side).keys():
			var unit: Dictionary = roster(side)[id]
			if unit.kind in ["rifle","technical"] and not (unit.get("builder",false) or unit.get("miner",false)): roster(side).erase(id)
	var operators := {}
	var victims := {}
	for side: String in ["red","blue"]:
		fund(side)
		var at: Vector2 = seen(side).home+Vector2(0,55)
		operators[side] = add(side,"drone_infantry",at)
		var enemy := "blue" if side == "red" else "red"
		victims[side] = add(enemy,"miner",at+Vector2(40,0))
		var decoy := add(enemy,"technical",at+Vector2(20,0))
		for id: String in [victims[side],decoy]:
			roster(enemy)[id].speed = 0.0
			roster(enemy)[id].unarmed = true
			roster(enemy)[id].hp = 10000.0
			roster(enemy)[id].max_hp = 10000.0
		var production = producer(side)
		for kind: String in ["embassy","uav_factory"]:
			var building: String = production.add_building(kind,at+Vector2(0,80 if kind == "embassy" else 120),true)
			if side == "red": game.forces.add_enemy_structure(production.buildings[building])
			if kind == "uav_factory": # Outpost Drone Infantry launch only from local stock.
				var factory: Dictionary = production.buildings[building]
				factory.home_site_id = game.forces._drone_supply_site(roster(side)[operators[side]])
				for good: String in ["uas_small_attack","uas_small_isr"]: Hauling.add_held(factory,good,10)
	# First normal commander decisions see the nearby targets using each faction's sight.
	run(2.0,func(): return ["red","blue"].all(func(s): return roster(s).get(operators[s],{}).get("drones",{}).has("fpv")))
	for side: String in ["red","blue"]:
		var unit: Dictionary = roster(side).get(operators[side],{})
		check(unit.get("drones",{}).has("fpv"),side+" raid launches an attack drone")
		if unit.get("drones",{}).has("fpv"):
			var drone: Dictionary = roster(side).get(unit.drones.fpv,{})
			check(drone.get("target","") == victims[side],side+" prefers observed Miner over nearer Technical")
		check(not provider(side).wave.has(operators[side]),side+" operator stays out of ground waves")
	run(12.0,func(): return false)
	for side: String in ["red","blue"]:
		var enemy := "blue" if side == "red" else "red"
		check(not roster(enemy).has(victims[side]) or roster(enemy)[victims[side]].hp < 10000.0,side+" raid strike damages its target")
		var factories: Array = seen(side).own.economy.uav_factories
		check(factories.any(func(f): return f.allocation.isr.small > 0 and f.allocation.attack.small > 0),side+" allocates both small UAV pools")
		var diplomacy = game.commander.red_diplomacy if side == "red" else game.commander.blue_diplomacy
		check(diplomacy.agreements.get("uas",false),side+" negotiates UAS access")

func _run() -> void:
	check(Fronts.names() == ["balanced","infantry_technical","armor","air","turtle","infantry_rush","helicopter_flank","drone_raid"],"Old and new fronts names stay available")
	check(is_equal_approx(Fronts.Strategy.PARADROP_AFTER,60.0),"C-130 paradrop waits 60 s")
	production_choices()
	lift_capacity()
	supplier_saving()
	medium_saving()
	medium_fronts_economy()
	await medium_odds_relax()
	await lift_rally()
	await natural_start()
	await armor_breaches()
	breach_escort()
	await raid_strikes()
	await lift_and_save()
	if game != null: game.free()
	print("PASS test_fronts_strategies" if failures == 0 else "FAILED test_fronts_strategies (%d)" % failures)
	quit(0 if failures == 0 else 1)

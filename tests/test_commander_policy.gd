extends SceneTree

const Commander = preload("res://campaign/commander/fronts_commander.gd")
var failures := 0

func check(ok: bool, message: String) -> void:
	if not ok:
		failures += 1
		printerr("FAIL: "+message)

func _initialize() -> void:
	call_deferred("_run")

func _run() -> void:
	var game = load(ProjectSettings.get_setting("application/run/main_scene")).instantiate()
	game.map_options = {"site":"blue_north","template":"fronts","red":"infantry_rush","blue":"infantry_rush","red_difficulty":"hard","blue_difficulty":"hard"}
	root.add_child(game)
	current_scene = game
	game.set_physics_process(false)
	game.set_process(false)
	await process_frame
	game.sim_only = true
	for side: String in ["red","blue"]:
		var c = game.commander
		var seen: Dictionary = c.observation() if side == "red" else c.blue_observation()
		seen.own.economy.mining.miners_bought = 2 # Advanced policy cases occur after the protected opening.
		var p = Commander.provider_for("infantry_rush","hard")
		check(not p.personality.get("air",false) and not p.personality.mix.has("apache"),"Rush starts with its original core mix, "+side)
		check(not p._plan().has("helo_factory"),"Rush does not save for opening helicopters, "+side)
		var lift = Commander.provider_for("helicopter_flank","hard")
		check(lift.personality.transport and lift.personality.mix.has("chinook") and lift.personality.mix.has("apache"),"Hard retains transport strategy with attack helicopters, "+side)
		# Arrange a large reserve using the normal world's complete unit schema.
		var rifle: Dictionary = seen.own.units.filter(func(u): return u.product == "infantry")[0]
		var dozer: Dictionary = seen.own.units.filter(func(u): return u.role == "builder")[0].duplicate(true)
		var units := []
		for i in 12:
			var unit := rifle.duplicate(true)
			unit.id = "test-"+str(i)
			unit.position = seen.home
			unit.moving = false
			unit.order = {}
			units.append(unit)
		seen.own.units = units
		seen.reports = []
		seen.contacts = []
		var base := {"id":"hold:test:0","position":seen.home,"state":"built","eligible":true,"forward":false,"works":["bunker"],"work":"bunker"}
		var forward := {"id":"hold:test:1","position":seen.home+Vector2(10,0),"state":"empty","eligible":true,"forward":true,"works":["trench"],"work":""}
		seen.own.sites = [base,forward]
		p._allocate(seen)
		check(p.defenders.size() == 2 and p.defenders.values().has("hold:test:1"),"Distinct defender permits the next correctly named stage, "+side)
		check(p._spares(seen).size() >= 3,"Defence leaves a staging core, "+side)
		check(p.defenders.size()+int(p.expansion_guard != "") <= 2,"Shared side-job cap, "+side)
		seen.reports = [{"type":"unit","position":seen.home,"age":0.0}]
		p._allocate(seen)
		check(p.defenders.values().has("hold:test:0"),"Built defence remains occupied when an enemy approaches, "+side)
		seen.reports = []
		var old: Array = p.defenders.keys()
		seen.own.sites = []
		var recalled: Array = p._allocate(seen)
		check(old.all(func(id): return recalled.any(func(o): return o.type == "withdraw" and o.units.has(id))),"Obsolete defenders return home, "+side)
		# No guard is sent for a deposit without a funded, usable project.
		seen.own.economy.gold = 100.0
		p.developed = true
		check(p._choose_mine(seen).is_empty(),"Unfunded mining does not reserve troops, "+side)
		check(not p._processor("rare_earth_mine",seen),"Rare earth without a Chip Factory is unusable, "+side)
		var chip: Dictionary = seen.own.economy.buildings[0].duplicate(true)
		chip.kind = "chip_factory"
		chip.build_remaining = 0.0
		seen.own.economy.buildings.append(chip)
		check(p._processor("rare_earth_mine",seen),"Completed processor makes rare-earth expansion usable, "+side)
		chip.build_remaining = 30.0
		check(not p._processor("rare_earth_mine",seen),"Unfinished processor does not qualify, "+side)
		p.mine_project = {"kind":"gold_mine","site":"deposit:test","position":seen.home,"cost":250.0,"since":seen.time}
		p._update_mine(seen)
		check(p.mine_project.is_empty(),"Loss of mine funding releases its project, "+side)
		seen.own.economy.gold = 2000.0
		seen.own.economy.buildings = []
		for kind: String in p._plan():
			var built := chip.duplicate(true)
			built.kind = kind
			built.id = "test-"+kind
			built.build_remaining = 0.0
			built.queue = []
			seen.own.economy.buildings.append(built)
		dozer.order = {}
		dozer.moving = false
		seen.own.units.append(dozer)
		var contested := Vector2(1200,720)
		seen.own.economy.structures = [{"kind":"gold_mine","cost":250.0,"error":"","sites":[{"id":"deposit:test","position":contested}]}]
		seen.waypoints["secure:deposit:test"] = contested # Commander view adds this for every structure site not behind the line.
		p.mine_next = 0.0
		p.mine_project = p._choose_mine(seen)
		check(not p.mine_project.is_empty(),"Funded useful contested mine can be selected, "+side)
		p._allocate(seen)
		check(p.expansion_guard != "" and p.defenders.size()+int(p.expansion_guard != "") <= 2,"Funded contested mine gets a bounded guard, "+side)
		check(p._structures(seen,[1000.0],[]).is_empty(),"Mine waits for its guard to arrive, "+side)
		for unit: Dictionary in seen.own.units:
			if unit.id == p.expansion_guard: unit.position = contested
		var mining_orders: Array = p._structures(seen,[1000.0],[])
		check(mining_orders.size() == 1 and mining_orders[0].get("site","") == "deposit:test","Arrived guard permits the funded mine order, "+side)
		var completed: Dictionary = chip.duplicate(true)
		completed.kind = "gold_mine"
		completed.build_remaining = 0.0
		completed.position = contested
		seen.own.economy.buildings.append(completed)
		var guard_id: String = p.expansion_guard
		p._update_mine(seen)
		var released: Array = p._allocate(seen)
		check(p.mine_project.is_empty() and p.expansion_guard == "" and released.any(func(o): return o.units.has(guard_id)),"Completed mine releases its temporary guard, "+side)
		# Saving for an optional Embassy leaves recruitment money available.
		p.developed = false
		p.personality.trade = {"supplier":"steel","batch":4}
		seen.own.economy.buildings = seen.own.economy.buildings.filter(func(b): return b.kind != "embassy")
		seen.own.economy.structures = [{"kind":"embassy","cost":300.0,"error":"Needs 300g"}]
		var reserve_budget := [350.0]
		p._structures(seen,reserve_budget,[])
		check(reserve_budget[0] >= 50.0 and reserve_budget[0] < 350.0 and p.construction_fund > 0.0,"Optional infrastructure saves while leaving recruitment money, "+side)
		# A scout finishes its current assignment instead of replacing it every minute.
		p.developed = false
		p.recon_id = units[0].id
		p.recon_target = p._objective(seen)
		p.recon_at = 0.0
		seen.time = 70.0
		units[0].order = {"type":"scout_area","status":"accepted","target":p.recon_target}
		var orders := []
		p._recon(seen,orders)
		check(orders.is_empty() and p.recon_id == units[0].id,"Active scout is not superseded at 60 s, "+side)
		units[0].order.status = "completed"
		p._recon(seen,orders)
		check(p.recon_id == "" and p.counters.recon_completed == 1 and p._fresh(seen),"Scout completion becomes target-specific intelligence, "+side)
		# Physical firing, not an aircraft existing somewhere, counts combined execution.
		p.phase = "attacking"
		p.wave = [units[1].id]
		var target: String = p._objective(seen)
		var point: Vector2 = seen.objectives[0].position
		units[1].position = point
		units[1].order = {"target":target,"type":"attack_objective","status":"accepted"}
		units[1].reload_s = 1.0
		units[1].fire_range = 100.0
		var aircraft: Dictionary = units[2].duplicate(true)
		aircraft.id = "test-air"
		aircraft.product = "apache"
		aircraft.aircraft = true
		aircraft.position = point
		aircraft.order = {"target":target,"type":"attack_objective","status":"accepted"}
		aircraft.ammo = {"hellfire":8}
		seen.own.units.append(aircraft)
		seen.contacts = ["enemy-test"]
		seen.reports = [{"id":"enemy-test","type":"unit","position":point,"age":0.0}]
		p.operation = {"target":target,"position":point,"recon":seen.time,"ammo":{},"counted":false}
		p._record_operation(seen)
		check(p.counters.combined_attacks == 0,"Aircraft presence alone is not combined combat, "+side)
		aircraft.ammo.hellfire = 7
		p._record_operation(seen)
		p._record_operation(seen)
		check(p.counters.combined_attacks == 1,"Concurrent observed firing counts once per operation, "+side)
		p.personality.air = true
		p._wave_target = "outpost:captured"
		aircraft.order.target = p._wave_target
		var by_id := {}
		for unit: Dictionary in seen.own.units: by_id[unit.id] = unit
		var support: Array = p._air(seen,by_id,{},[])
		check(support.any(func(o): return o.get("target","") == target) and not support.any(func(o): return o.get("target","") == "enemy_base"),"Captured wave target retargets aircraft to a legal current objective, "+side)
		p.personality.air = false
		# Keep queued replacements and the next military round before surplus export.
		var trade: Dictionary = seen.own.economy.trade
		trade.embassy = true
		trade.idle_trucks = 1
		for supplier: Dictionary in trade.suppliers:
			supplier.free_stock = 0
			if supplier.supplier == "steel":
				supplier.free_stock = 40
				supplier.export_agreed = true
				supplier.in_transit = 0
		p.personality.trade = {}
		p.personality.mix = {"abrams":1}
		p._fuel_needed = false
		seen.own.economy.catalogue = [{"product":"abrams","error":"","materials":{"steel":1}}]
		seen.own.economy.buildings[0].queue = [{"product":"abrams","remaining":10.0}]
		seen.own.economy.buildings[0].kind = "vehicle_factory"
		check(p._trade(seen,[1000.0],[]).is_empty(),"Queued inputs and next round are retained before export, "+side)
		for supplier: Dictionary in trade.suppliers:
			if supplier.supplier == "steel": supplier.free_stock = 100
		check(not p._trade(seen,[1000.0],[]).is_empty(),"True surplus can still be exported, "+side)
		p.phase = "massing"
		p.wave = []
		p.recon_complete = -1000.0
		p.attack_wait = -1.0
		seen.reports = []
		seen.contacts = []
		var actions := {"orders":[],"unavailable":[]}
		p._waves(seen,actions,{"events":[]})
		check(p.phase == "massing","Ready wave waits briefly for missing reconnaissance, "+side)
		seen.time += 181.0
		p._waves(seen,actions,{"events":[]})
		# The armed Apache above is a preparation asset (2026-11-30): its bounded preparation wait follows.
		seen.time += p.PREP_LIMIT
		p._waves(seen,actions,{"events":[]})
		check(p.phase == "attacking" and p.wave.size() >= 3,"Missing recon and preparation fire have bounded ground fallbacks, "+side)
		var restored = Commander.provider_for("infantry_rush","hard")
		restored.restore_tactics(p.export_tactics())
		check(restored.export_tactics() == p.export_tactics(),"Operation and assignment state round-trips exactly, "+side)
	game.queue_free()
	await process_frame
	print("PASS test_commander_policy" if failures == 0 else "FAILED test_commander_policy: %d" % failures)
	quit(0 if failures == 0 else 1)

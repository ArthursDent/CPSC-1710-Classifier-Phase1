extends SceneTree

const Balance = preload("res://campaign/balance.gd")
const Commander = preload("res://campaign/commander/fronts_commander.gd")
const Save = preload("res://world/world_save.gd")
const Orders = preload("res://campaign/commander/orders.gd")
var failures := 0

func check(ok: bool, message: String) -> void:
	if not ok:
		failures += 1
		printerr("FAIL: "+message)

func _initialize() -> void:
	call_deferred("_run")

func _run() -> void:
	check(Balance.load_workbook(),"Balance workbook loads")
	var game = load(ProjectSettings.get_setting("application/run/main_scene")).instantiate()
	# Hard no longer adds a UAV branch to every strategy (2026-11-30): natural ISR uses drone raid, whose own plan has it.
	game.map_options = {"site":"blue_north","template":"fronts","red":"drone_raid","blue":"drone_raid","red_difficulty":"hard","blue_difficulty":"hard"}
	root.add_child(game)
	current_scene = game
	game.set_physics_process(false)
	game.set_process(false)
	await process_frame
	game.sim_only = true
	var c = game.commander
	# The world spreads each decision over steps (one part each): run until both opening decisions have applied.
	for tick in 40:
		if c.decision >= 1 and c.blue_decision >= 1 and c._staged.is_empty() and c._blue_staged.is_empty(): break
		game._physics_process(0.05)
	check(game.forces.site_economies.get("red_south") == c.red_economy,"Red site-homed units pay from Red's bank")
	for side: String in ["red","blue"]:
		var seen: Dictionary = c.observation() if side == "red" else c.blue_observation()
		# Use drone_raid (non-rush) so opening-miner price-tier logic is exercised under tempo_economy.
		var provider = Commander.provider_for("drone_raid","hard")
		var book = c.orders if side == "red" else c.blue_orders
		var producer = c.red_production if side == "red" else c.production
		var miners: Array = book.orders.values().filter(func(o): return o.type == "build_unit" and o.target == "miner")
		check(miners.size() == 2 and seen.own.economy.mining.miners_bought == 2,"Two paid hub miners are queued in opening decision for "+side)
		check(miners.all(func(o): return producer.buildings[o.building].kind == "gold_mine"),"Opening miners are built at the hub Gold Mine for "+side)
		check(not book.orders.values().any(func(o): return o.type == "build_structure"),"Optional construction does not preempt first two miners for "+side)
		# A budget between the two price tiers must not queue an unaffordable second Miner.
		var arranged := seen.duplicate(true)
		arranged.own.economy.mining.miners_bought = 0
		arranged.own.economy.production_limits = []
		var budget := [float(arranged.own.economy.mining.miner_prices[0])+float(arranged.own.economy.mining.miner_prices[1])-1.0]
		var actions := {"orders":[{"type":"build_unit","products":[{"product":"miner","cost":{"gold":arranged.own.economy.mining.miner_prices[0]}}]}],"unavailable":[]}
		arranged.own.economy.erase("production_limits")
		check(provider._builds(arranged,actions,budget,[]).size() == 1,"Opening respects second Miner price tier for "+side)
		# Exports use refined-fuel stock after a military and queued-unit reserve.
		arranged = seen.duplicate(true)
		arranged.own.economy.catalogue = []
		provider.personality.trade = {}
		provider._fuel_needed = false
		arranged.own.economy.trade.embassy = true
		arranged.own.economy.trade.idle_trucks = 1
		var supplier := {}
		for item: Dictionary in arranged.own.economy.trade.suppliers:
			item.free_stock = 0
			item.agreed = true
			item.in_transit = 0
			if item.supplier == "fuel": supplier = item
		supplier.export_agreed = true
		var minimum: int = provider._fuel_reserve(arranged)
		supplier.free_stock = minimum+9
		check(provider._trade(arranged,[1000.0],[]).is_empty(),"Military fuel minimum blocks export for "+side)
		supplier.free_stock = minimum+10
		provider.personality.export_next = 0.0
		var exports: Array = provider._trade(arranged,[1000.0],[])
		check(exports.size() == 1 and exports[0].supplier == "fuel" and exports[0].quantity == 10,"Only true refined-fuel surplus can export for "+side)
		provider.personality.export_next = 0.0
		supplier.in_transit = 20
		check(provider._trade(arranged,[1000.0],[]).is_empty(),"Pending fuel replacement blocks export for "+side)
		arranged.own.economy.buildings[0].queue.append({"product":"apache","remaining":30.0})
		check(provider._fuel_reserve(arranged) > minimum,"Queued military aircraft increase fuel reserve for "+side)
	# Continue an ungranted normal game until both paid operators perform actual ISR observation.
	var observed := {}
	var flights := {}
	for tick in 48000: # Operators walk from the hub to the stage; Red, paying only from its own bank, arrives after 1800 s.
		game._physics_process(0.05)
		if tick % 20 != 0: continue
		for side: String in ["red","blue"]:
			var seen: Dictionary = c.observation() if side == "red" else c.blue_observation()
			var provider = c.provider if side == "red" else c.blue_provider
			var book = c.orders if side == "red" else c.blue_orders
			if tick % 2400 == 0:
				print("OPERATOR ",side," units=",seen.own.units.filter(func(u): return u.has_drone).map(func(u): return [u.id,u.position,u.order])," purchases=",book.orders.values().filter(func(o): return o.type == "build_unit" and o.target == "drone_infantry").size())
				print("HARD OPENING ",side," t=",seen.time," gold=",roundi(seen.own.economy.gold)," buildings=",seen.own.economy.buildings.map(func(b): return [b.kind,roundi(b.build_remaining)])," ISR=",seen.own.economy.stockpiles.get("uas_small_isr",0)," flights=",provider.counters.isr_launch_orders," observed=",provider.counters.isr_observed)
			for unit: Dictionary in seen.own.units:
				if unit.drone_role == "isr": flights[side] = true
			if int(provider.counters.isr_observed) > 0 and not observed.has(side):
				check(book.orders.values().any(func(o): return o.type == "build_unit" and o.target == "drone_infantry" and o.status == "completed"),"ISR operator was bought and completed for "+side)
				var target: Vector2 = Orders.resolve(provider.isr_objective,seen)
				check(seen.reports.any(func(r): return float(r.age) <= 5.0 and r.position.distance_to(target) < 150.0),"ISR operation has fresh actual target reports for "+side)
				observed[side] = {"time":seen.time,"operator":provider.isr_operator,"drone":provider.isr_drone,"target":provider.isr_objective}
		if observed.size() == 2: break
	for side: String in ["red","blue"]:
		check(flights.has(side) and observed.has(side),"Hard naturally launches ISR and reaches observation range for "+side)
		# A spread decision applies some steps after it looked; a unit lost in between is the only expected refusal.
		var refused: Array = c.rejected[side].keys().filter(func(reason): return not reason.ends_with("Unit lost before the order"))
		check(refused.is_empty(),"No rejected Hard fieldcraft orders for "+side+": "+str(c.rejected[side]))
		var seen: Dictionary = c.observation() if side == "red" else c.blue_observation()
		var provider = c.provider if side == "red" else c.blue_provider
		print("ISR DETAILS ",side," task=",provider.isr_task," chosen=",provider.isr_operator," units=",seen.own.units.filter(func(u): return u.has_drone or u.drone_role == "isr"))
	var before: Dictionary = c.blue_provider.export_tactics()
	check(Save.save(game,"user://hard-fieldcraft.save"),"ISR and oil state saves")
	check(Save.load_into(game,"user://hard-fieldcraft.save") == "","ISR and oil state loads")
	check(game.forces.site_economies.get("red_north") == game.commander.red_economy,"Red sites still pay from Red's bank after load")
	check(game.commander.blue_provider.export_tactics() == before,"Hard ISR mission state round-trips exactly")
	print("FIELDCRAFT ISR ",observed)
	game.queue_free()
	await process_frame
	print("PASS test_hard_fieldcraft" if failures == 0 else "FAILED test_hard_fieldcraft: %d" % failures)
	quit(0 if failures == 0 else 1)

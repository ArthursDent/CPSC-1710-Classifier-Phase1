extends "res://tests/test_world_two_site_access.gd"

# Two prepared same-team sites run at once in the main scene: independent stock and queues while the
# other site is viewed, builder-home payment and credit, per-site Fuel and exact save replay.

func records() -> Dictionary:
	return game.registry.records

func building(site: String, kind: String) -> Dictionary:
	for b: Dictionary in records()[site].production.buildings.values():
		if b.kind == kind: return b
	check(false,site+" has no "+kind)
	return {}

func press_tab() -> void:
	var event := InputEventKey.new()
	event.keycode = KEY_TAB
	event.pressed = true
	game._input(event)

func state() -> Dictionary:
	var snapshot := Save.snapshot(game)
	snapshot.erase("camera")
	return snapshot

func pair_case(faction: String) -> void:
	var north := faction+"_north"
	var south := faction+"_south"
	await open(north,"prepared_pair")
	game.auto_haul = false # Instant stock; logistics is covered by test_logistics_step3.
	check(game.registry != null and game.registry.active == north,faction+" pair starts at the requested site")
	if game.registry == null: return
	for site: String in [north,south]:
		check(records()[site].production.buildings.size() == 10,site+" has its nine prepared buildings and its Export Hub")
		check(records()[site].economy.gold == 600,site+" has its own 600 gold")
		var p = records()[site].production
		check(p.oil.connected(p,building(site,"refinery").id),site+" prepared oil connection")
	check(records()[north].production.oil == records()[south].production.oil,"One shared pipe network")
	var north_center := building(north,"construction_center")
	var south_center := building(south,"construction_center")

	# Queue at north, Tab, queue at south: each pays alone and both deploy.
	var south_gold: float = records()[south].economy.gold
	game.production_view.select(north_center.id)
	game.production_view.queue_product("bulldozer")
	check(north_center.queue.size() == 1,faction+" north queue accepted")
	check(records()[south].economy.gold == south_gold,"North order leaves south gold alone")
	var north_gold: float = records()[north].economy.gold
	check(north_gold < 600,"North paid")
	press_tab()
	check(game.registry.active == south and game.focus.is_equal_approx(World.to_metres(south_center.position)),"Tab views the other Center")
	check(game.economy == records()[south].economy,"HUD stock follows the viewed site")
	game.production_view.select(south_center.id)
	game.production_view.queue_product("bulldozer")
	check(south_center.queue.size() == 1 and records()[north].economy.gold == north_gold,"South order pays and queues alone")
	var before: Array = game.player_units().keys()

	# Save mid-queue and replay exactly.
	await step(3)
	check(game.save_game("user://two_site_pair.dat"),"Pair save succeeds")
	var saved := Save.snapshot(game)
	await step(5)
	var expected := state()
	check(game.load_game("user://two_site_pair.dat"),"Pair load succeeds")
	await step(5)
	check(state() == expected,faction+" exact mid-queue replay of both sites")
	if state() != expected:
		for key: String in expected:
			if state().get(key) != expected[key]: printerr("DIFF ",key)
	var invalid := saved.duplicate(true)
	invalid.sites = {}
	var held := state()
	check(Save.restore(game,invalid) != "" and state() == held,"Missing site registry rejected atomically")
	invalid = saved.duplicate(true)
	invalid.version = 56
	check(Save.restore(game,invalid) != "" and state() == held,"Save 56 rejected atomically")

	north_center = building(north,"construction_center")
	south_center = building(south,"construction_center")
	await step(90)
	var made: Array = game.player_units().keys().filter(func(id): return not before.has(id) and not game.player_units()[id].get("cargo_truck",false)) # Not the Center's free trucks.
	var homes: Array = made.map(func(id): return game.player_units()[id].home_site_id)
	check(north_center.queue.is_empty() and south_center.queue.is_empty(),"Both queues finished while one site was viewed")
	check(homes.count(north) == 1 and homes.count(south) == 1,faction+" each new unit belongs to its producing site: "+str(homes))

	# A south Bulldozer taken to the north pays from south and credits south.
	game.production_view.select(north_center.id)
	var dozers: Array = game.player_units().values().filter(func(u): return u.get("builder",false) and u.home_site_id == south)
	check(not dozers.is_empty(),"South Bulldozer exists")
	var dozer: Dictionary = dozers[0]
	var spot := Vector2(INF,INF)
	for radius in range(40,200,10):
		for k in 24:
			var at: Vector2 = north_center.position+Vector2.from_angle(k*TAU/24.0)*radius
			if spot.x == INF and records()[south].production.placement_error("barracks",at) == "":
				spot = at
	check(spot.x != INF,"Legal north-area spot")
	dozer.position = spot+Vector2(0,12)
	dozer.destination = null
	dozer.route = PackedVector2Array()
	records()[south].economy.gold = 1000
	records()[north].economy.gold = 1000
	game.select_unit(dozer.id)
	check(game.registry.active == south,"Selecting a south Bulldozer makes south pay")
	game.focus = World.to_metres(spot)
	game.altitude = 300
	game._update_camera()
	var count: int = records()[south].production.buildings.size()
	game.production_view.begin_placing("barracks")
	check(game.production_view.try_place(game.screen_position(spot)),"Normal placement handler accepts the remote build")
	check(records()[south].production.buildings.size() == count+1,"Remote building joins south")
	var cost: float = game.ProductionView.Data.BUILDINGS.barracks.cost
	check(records()[south].economy.gold == 1000-cost and records()[north].economy.gold == 1000,"Builder home paid; north untouched")
	var placed: Dictionary = records()[south].production.buildings.values()[-1]
	check(placed.credited_site_id == south,"Remote building credited to the builder's home")
	check(records()[north].production.placement_error("barracks",placed.position) != "","The other site cannot build on top of it")
	press_tab()
	check(game.registry.active == north,"View back north during construction")
	await step(90)
	check(records()[south].production.operational(placed.id),"South construction finishes while north is viewed")

	# Per-site trade: north orders an import through its Embassy UI while south views and stays untouched.
	var north_embassy := building(north,"embassy")
	records()[north].economy.gold = 1000.0
	records()[south].economy.gold = 1000.0
	records()[north].economy.stockpiles.semiconductor_chips = 0
	records()[south].economy.stockpiles.semiconductor_chips = 0
	game.select_unit("")
	game.production_view.select(north_embassy.id)
	game.production_view.sync(0.0)
	var chips_control: Dictionary = game.production_view.diplomacy_controls.semiconductor_chips
	chips_control.button.emit_signal("pressed")
	chips_control.button.emit_signal("pressed")
	var chip_price: float = records()[north].diplomacy.SUPPLIERS.semiconductor_chips.unit_price
	check(is_equal_approx(records()[north].economy.gold,1000.0-100.0-10.0*chip_price),faction+" north paid supplier and chip import")
	check(records()[south].economy.gold == 1000.0 and records()[south].diplomacy.orders.is_empty(),faction+" south gold and orders untouched by north trade")
	press_tab()
	check(game.registry.active == south,faction+" viewing south during north import delivery")
	var trade_wait := 0
	while not records()[north].diplomacy.orders.is_empty() and trade_wait < 240:
		await step(1.0)
		trade_wait += 1
	check(records()[north].diplomacy.orders.is_empty() and records()[north].economy.stockpiles.semiconductor_chips == 10,faction+" north import delivered")
	check(records()[south].economy.stockpiles.semiconductor_chips == 0 and records()[south].diplomacy.orders.is_empty(),faction+" south stocks untouched by north import")
	for truck: Dictionary in records()[south].diplomacy.trucks(game.forces).values():
		check(truck.delivery_state == "idle" and truck.position.distance_to(truck.home_position) < 1.0,faction+" south trucks stayed home")

	# Per-site drone stock: UAV Factory output, launch spend and landing refund stay per home site.
	var north_uav := building(north,"uav_factory")
	var south_uav := building(south,"uav_factory")
	records()[north].diplomacy.agreements["uas"] = true # Team-wide. Small ISR (5/min) waits for UAV imports.
	await step(0.1)
	check(records()[south].production.set_uav_allocation(south_uav.id,"isr",{}) == "",faction+" south ISR UAV production paused")
	check(records()[south].production.set_uav_allocation(south_uav.id,"attack",{}) == "",faction+" south Attack UAV production paused")
	records()[north].economy.stockpiles.uas_small_isr = 0
	records()[north].economy.stockpiles.uas_small_attack = 0
	records()[south].economy.stockpiles.uas_small_isr = 0
	records()[south].economy.stockpiles.uas_small_attack = 0
	north_uav["uas_small_isr_progress"] = 0.0
	north_uav["uas_small_attack_progress"] = 0.0
	await step(26.0) # 5/min at uav_production_scale 0.5 is one Small UAV per 24 s.
	check(records()[north].economy.stockpiles.uas_small_isr >= 1 and records()[north].economy.stockpiles.uas_small_attack >= 1,faction+" north UAV factory adds to north stock while south is viewed")
	check(records()[south].economy.stockpiles.uas_small_isr == 0 and records()[south].economy.stockpiles.uas_small_attack == 0,faction+" north UAV factory leaves south stock at zero")
	check(records()[north].production.set_uav_allocation(north_uav.id,"isr",{}) == "",faction+" north ISR UAV production paused")
	check(records()[north].production.set_uav_allocation(north_uav.id,"attack",{}) == "",faction+" north Attack UAV production paused")
	records()[north].economy.stockpiles.uas_small_isr = 1
	records()[south].economy.stockpiles.uas_small_isr = 0
	var north_squads: Array = game.player_units().values().filter(func(u): return u.get("has_drone",false) and u.home_site_id == north)
	var south_squads: Array = game.player_units().values().filter(func(u): return u.get("has_drone",false) and u.home_site_id == south)
	check(not north_squads.is_empty() and not south_squads.is_empty(),faction+" both sites have a drone squad")
	var north_squad: Dictionary = north_squads[0]
	var south_squad: Dictionary = south_squads[0]
	north_squad.destination = null
	north_squad.route = PackedVector2Array()
	south_squad.destination = null
	south_squad.route = PackedVector2Array()
	game.select_unit(south_squad.id)
	game.production_view.launch_drone("isr","small")
	check(south_squad.drones.is_empty() and records()[south].economy.stockpiles.uas_small_isr == 0,faction+" south cannot launch with zero stock even when north has stock")
	game.select_unit(north_squad.id)
	game.production_view.launch_drone("isr","small")
	check(north_squad.drones.has("isr") and records()[north].economy.stockpiles.uas_small_isr == 0 and records()[south].economy.stockpiles.uas_small_isr == 0,faction+" north launch spends only north drone stock")
	press_tab()
	check(game.registry.active == south,faction+" viewing south when north drone lands")
	check(game.forces.recall_drone(north_squad.drones.isr),faction+" recall north drone")
	await step(2.0)
	check(north_squad.drones.is_empty() and records()[north].economy.stockpiles.uas_small_isr == 1 and records()[south].economy.stockpiles.uas_small_isr == 0,faction+" intact return refunds north drone stock")

	# Take the pristine pair snapshot before isolating Fuel and Miner checks below.
	var pair := Save.snapshot(game)

	# Per-site Miner delivery: north's Miner assigns through world input and delivers only to north while south is viewed.
	var south_miners: Array = game.player_units().values().filter(func(u): return u.get("miner",false) and u.home_site_id == south)
	for sm: Dictionary in south_miners: game.forces.controlled_units().erase(sm.id)
	var north_miners: Array = game.player_units().values().filter(func(u): return u.get("miner",false) and u.home_site_id == north)
	var north_deposits: Array = game.mining.deposits.filter(func(d): return d.get("resource","gold") == "gold" and d.owner == faction and d.get("home_site_id","") == north)
	check(not north_miners.is_empty() and not north_deposits.is_empty(),faction+" north Miner and owned gold deposit exist")
	var north_miner: Dictionary = north_miners[0]
	var north_deposit: Dictionary = north_deposits[0]
	north_miner.position = north_deposit.position+Vector2(2,0)
	north_miner.destination = null
	north_miner.route = PackedVector2Array()
	game.select_unit(north_miner.id)
	game.focus = World.to_metres(north_deposit.position)
	game.altitude = 400
	game._update_camera()
	check(game.mine_at_screen(game.screen_position(north_deposit.position)),faction+" world input assigns north Miner to north deposit")
	check(north_miner.get("mining",{}).get("deposit","") == north_deposit.id,faction+" north Miner recorded assignment")
	press_tab()
	records()[north].economy.gold = 500.0
	records()[south].economy.gold = 500.0
	var south_factor_0: float = game.Mining.output_factor(records()[south].economy)
	var delivered_before: float = game.mining.delivered
	var mine_elapsed := 0.0
	while game.mining.delivered <= delivered_before and mine_elapsed < 120.0:
		await step(1.0)
		mine_elapsed += 1.0
	var min_baseline: float = mine_elapsed*game.Mining.BASELINE*south_factor_0
	var max_baseline: float = mine_elapsed*game.Mining.BASELINE*game.Mining.output_factor(records()[south].economy)
	var south_gained: float = records()[south].economy.gold-500.0
	check(game.mining.delivered-delivered_before >= game.Mining.CAPACITY-0.01,faction+" north Miner completed full delivery")
	check(records()[north].economy.gold-500.0 >= game.Mining.CAPACITY+min_baseline-1.0,faction+" north received Miner delivery")
	check(south_gained >= min_baseline-0.01 and south_gained <= max_baseline+0.01 and south_gained < game.Mining.CAPACITY*0.5,faction+" south received only its own baseline, not north Miner gold")

	# Per-site Fuel quantity: refining increments and burn decrements only the owning site's Fuel stockpile.
	records()[south].production.buildings.erase(building(south,"refinery").id)
	game.registry.refresh_buildings()
	records()[north].economy.stockpiles.fuel = 50
	records()[south].economy.stockpiles.fuel = 50
	var made_0: int = records()[north].fuel.fuel_made
	var s_made_0: int = records()[south].fuel.fuel_made
	var n_burned_0: int = records()[north].fuel.fuel_burned
	var s_burned_0: int = records()[south].fuel.fuel_burned
	await step(15.0)
	var made_delta: int = records()[north].fuel.fuel_made-made_0
	var n_burn_delta: int = records()[north].fuel.fuel_burned-n_burned_0
	var s_burn_delta: int = records()[south].fuel.fuel_burned-s_burned_0
	check(made_delta >= 1 and records()[north].economy.stockpiles.fuel == 50+made_delta-n_burn_delta,faction+" north refining increments north Fuel quantity")
	check(records()[south].fuel.fuel_made == s_made_0 and records()[south].economy.stockpiles.fuel == 50-s_burn_delta,faction+" north refining adds zero Fuel to south")

	records()[north].production.buildings.erase(building(north,"refinery").id)
	game.registry.refresh_buildings()
	records()[north].economy.stockpiles.fuel = 50
	# South's idle free trucks burn a little Fuel of their own; take them out of this check.
	for id: String in game.player_units().keys():
		var u: Dictionary = game.player_units()[id]
		if u.get("cargo_truck",false) and u.home_site_id == south: game.forces.controlled_units().erase(id)
	records()[south].fuel.burned_debt = 0.0
	records()[south].economy.stockpiles.fuel = 50
	n_burned_0 = records()[north].fuel.fuel_burned
	s_burned_0 = records()[south].fuel.fuel_burned
	var north_techs: Array = game.player_units().values().filter(func(u): return u.kind == "technical" and u.home_site_id == north)
	check(not north_techs.is_empty(),faction+" north Technical exists for Fuel burn check")
	var north_tech: Dictionary = north_techs[0]
	var leg_a: Vector2 = north_center.position+Vector2(20,0)
	var leg_b: Vector2 = north_center.position+Vector2(100,0)
	north_tech.position = leg_a
	for tick in 14:
		var dest: Vector2 = leg_b if tick % 2 == 0 else leg_a
		game.forces.submit_move(north_tech.id,dest)
		await step(5.0)
	n_burn_delta = records()[north].fuel.fuel_burned-n_burned_0
	s_burn_delta = records()[south].fuel.fuel_burned-s_burned_0
	check(n_burn_delta >= 1 and records()[north].economy.stockpiles.fuel == 50-n_burn_delta,faction+" north vehicle burn decrements north Fuel quantity")
	check(s_burn_delta == 0 and records()[south].economy.stockpiles.fuel == 50,faction+" north vehicle burn leaves south Fuel quantity untouched")

	# Fuel exhaustion: driving on zero Fuel slows only that site's vehicles.
	for site: String in [north,south]: records()[site].economy.stockpiles.fuel = 50
	records()[south].economy.stockpiles.fuel = 0
	await step(1)
	var drivers := {}
	for unit: Dictionary in game.player_units().values():
		if game.forces.burns_fuel(unit): drivers[unit.home_site_id] = unit
	check(drivers.has(north) and drivers.has(south),"A vehicle at each site")
	if drivers.size() == 2:
		check(game.forces.out_of_fuel(drivers[south]) and not game.forces.out_of_fuel(drivers[north]),"Only the dry site's vehicles run out")

	game.free()
	current_scene = null
	await process_frame
	# A pair save restores into a single-site launch, and a single-site save into a pair.
	await open(north,"prepared")
	var single := Save.snapshot(game)
	check(Save.restore(game,pair) == "" and game.registry != null and game.registry.records.size() == 2,"Pair save loads into a single-site launch")
	await step(1)
	check(Save.restore(game,single) == "" and game.registry == null and game.forces.site_fuel.is_empty(),"Single-site save clears the pair")
	await step(1)
	check(game.production_view.production.buildings.size() == 10,"Single site restored")
	game.free()
	current_scene = null
	await process_frame

func run() -> void:
	check(Balance.load_workbook(),"Live workbook loads")
	for faction: String in ["blue","red"]:
		await pair_case(faction)
	Map.configure(false)
	if failures == 0: print("PASS: simultaneous prepared pairs keep separate stock, queues, builder-home credit, Fuel and exact save replay")
	quit(0 if failures == 0 else 1)

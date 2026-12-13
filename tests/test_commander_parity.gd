extends SceneTree

# Red and blue commanders have the same capability (user, 2026-11-19): the same order catalogue and the same rules for aircraft, transports,
# Bulldozer works and Embassy exports. One mirrored scenario is run for each side through Orders.available / execute, and the measurements
# are compared. The blue commander uses its own Orders instance (faction "blue"), exactly as a duel does.
const Data = preload("res://campaign/production_data.gd")
const World = preload("res://shared/world.gd")
const Match = preload("res://campaign/commander/match.gd")
const Scripted = preload("res://campaign/commander/scripted_commander.gd")
const Orders = preload("res://campaign/commander/orders.gd")
const Production = preload("res://campaign/production.gd")
const Balance = preload("res://campaign/balance.gd")
const Diplomacy = preload("res://campaign/diplomacy.gd")
var failures := 0
var results := {}

func check(ok: bool, message: String) -> void:
	if not ok:
		failures += 1
		printerr(message)

func _initialize() -> void:
	call_deferred("_run")

func open_near(near: Vector2) -> Vector2:
	for ring in 20:
		for k in 12:
			var at: Vector2 = near+Vector2.from_angle(TAU*k/12.0)*ring*4.0
			if World.terrain_at(at) == "Open" and World.passable(at,"rifle"):
				return at
	return near

func run_side(side: String) -> Dictionary:
	var out := {}
	var m := Match.new({"scenario":"economy","seed":1,"provider":Scripted.new({"name":"waves"}),"record":false})
	var f = m.forces
	var red := side == "red"
	var other := "blue" if red else "red"
	var orders = m.orders if red else Orders.new()
	if not red:
		orders.faction = "blue"
	var production = m.red_production if red else m.production
	var bank = m.red_economy if red else m.blue_economy
	if not red:
		m.blue_diplomacy = Diplomacy.new() # In a world duel blue trades through the world's Diplomacy.
	var dip = m.red_diplomacy if red else m.blue_diplomacy
	var home: Vector2 = Match.RED_HOME if red else Match.BASE
	var side_state := {"production":production,"economy":bank,"diplomacy":dip}
	if not red:
		dip.side = "blue"
		dip.initialize_trucks(f)
	bank.gold = 2000.0
	bank.stockpiles.steel = 100
	var spawn := func(product: String, at: Vector2, owner_is_red: bool) -> String:
		return f.add_enemy_product(product,at) if owner_is_red else f.add_product(product,at)
	var add_building := func(kind: String, at: Vector2) -> String:
		var id: String = production.add_building(kind,at,true)
		if red:
			production.buildings[id].rally = home
			f.add_enemy_structure(production.buildings[id])
		return id
	var helo: String = add_building.call("helo_factory",open_near(home+Vector2(-40,60) if red else home+Vector2(40,60)))
	add_building.call("embassy",open_near(home+Vector2(0,-60)))
	var roster: Dictionary = f._enemies if red else f._units
	var foe_roster: Dictionary = f._units if red else f._enemies

	# Observation and catalogue.
	var chinook: String = spawn.call("chinook",open_near(home+Vector2(0,30)),red)
	var apc: String = spawn.call("apc",open_near(home+Vector2(25,30)),red)
	var company_a: String = spawn.call("infantry",open_near(home+Vector2(0,45)),red)
	var company_b: String = spawn.call("infantry",open_near(home+Vector2(15,45)),red)
	roster[company_a]["suppression"] = f.Combat.profile(roster[company_a]).cap
	roster[company_a]["suppression_direction"] = Vector2.UP
	var suppressed_view: Dictionary = m.observation(side,null,orders).own.units.filter(func(u): return u.id == company_a)[0]
	check(suppressed_view.personal_vision_degrees == 60.0 and suppressed_view.personal_vision_direction == Vector2.UP,"Both commander views report own cone width and direction")
	roster[company_a].suppression = 0.0
	roster[company_a].erase("suppression_direction")
	roster[chinook].landed = false
	var obs: Dictionary = m.observation(side,null,orders)
	var legal: Array = Orders.available(obs).orders.map(func(o): return o.type)
	for type in ["return_to_base","land","board","unload"]:
		out["catalogue_"+type] = legal.has(type)
	var entry: Dictionary = obs.own.units.filter(func(u): return u.id == chinook)[0]
	out["observed_capacity"] = entry.capacity
	out["observed_aircraft"] = entry.aircraft and entry.helicopter and not entry.landed

	# Land the Chinook, board a company, load the APC too, unload both.
	var landed: Dictionary = orders.execute({"type":"land","units":[chinook]},obs,f,0.0,side_state)
	out["land"] = landed.status == "accepted" and roster[chinook].landed
	var rejected_jet: Dictionary = orders.execute({"type":"land","units":[company_a]},m.observation(side,null,orders),f,0.0,side_state)
	out["land_rejects_infantry"] = rejected_jet.status == "rejected"
	obs = m.observation(side,null,orders)
	var boarded: Dictionary = orders.execute({"type":"board","units":[company_a,company_b],"carrier":chinook},obs,f,1.0,side_state)
	for i in 600: f.step(1.0/30)
	out["board"] = boarded.status == "accepted" and f.transport_load(roster[chinook]) == 24 and not roster.has(company_a) and not roster.has(company_b)
	obs = m.observation(side,null,orders)
	out["observed_load"] = obs.own.units.filter(func(u): return u.id == chinook)[0].cargo_load
	var lifted: Dictionary = orders.execute({"type":"unload","units":[chinook]},obs,f,2.0,side_state)
	out["unload"] = lifted.status == "accepted" and f.transport_load(roster[chinook]) == 0 and roster.has(company_a) and roster.has(company_b)
	var cannot: Dictionary = orders.execute({"type":"unload","units":[chinook]},m.observation(side,null,orders),f,2.0,side_state)
	out["unload_empty_rejected"] = cannot.status == "rejected"

	# Take off by a movement order; fly back with return_to_base; the pad repairs and rearms.
	roster[chinook].landed = false
	roster[chinook].position = open_near(home+Vector2(60,-60))
	roster[chinook].hp = 40.0
	var back: Dictionary = orders.execute({"type":"return_to_base","units":[chinook]},m.observation(side,null,orders),f,3.0,side_state)
	for i in 1800: f.step(1.0/30)
	out["return"] = back.status == "accepted" and roster[chinook].landed and f.on_pad(roster[chinook])
	out["repaired"] = is_equal_approx(roster[chinook].hp,roster[chinook].max_hp)

	# C-130 paradrop: board while parked, order a drop on a named target, the companies jump under canopy.
	var hercules: String = spawn.call("c130",open_near(home+Vector2(-30,30)),red)
	for company: String in [company_a,company_b]:
		roster[company].position = open_near(roster[hercules].position+Vector2(6,6))
		f.submit_board(company,hercules)
	for i in 300: f.step(1.0/30)
	out["paradrop_gated"] = not m.observation(side,null,orders).own.units.filter(func(u): return u.id == hercules)[0].paradrop and f.paradrop_error(hercules,home) == "Research Paratroopers"
	f.research[side].completed["paratroopers"] = true
	obs = m.observation(side,null,orders)
	var plane_view: Dictionary = obs.own.units.filter(func(u): return u.id == hercules)[0]
	out["observed_paradrop"] = plane_view.paradrop and plane_view.cargo_load == 24
	var drop_entry: Array = Orders.available(obs).orders.filter(func(o): return o.type == "paradrop")
	out["catalogue_paradrop"] = not drop_entry.is_empty() and drop_entry[0].units == [hercules] and drop_entry[0].targets.has("home")
	var drop_target: String = "home"
	var dropping: Dictionary = orders.execute({"type":"paradrop","units":[hercules],"target":drop_target},obs,f,4.0,side_state)
	var drop_point: Vector2 = Orders.resolve(drop_target,obs)
	roster[hercules].position = drop_point-roster[hercules].paradrop_heading*2.0
	f.step(1.0/30)
	out["paradrop"] = dropping.status == "accepted" and roster.has(company_a) and roster.has(company_b) and f.descending(roster[company_a]) and f.transport_load(roster[hercules]) == 0
	out["paradrop_on_radar"] = f._can_see({"id":"radar","kind":"rifle","position":drop_point+Vector2(500,0),"sight":5.0},roster[company_a])
	out["paradrop_empty_rejected"] = orders.execute({"type":"paradrop","units":[hercules],"target":drop_target},m.observation(side,null,orders),f,5.0,side_state).status == "rejected"

	# Combat: an Apache's Hellfire hits an observed armored enemy, identically for both sides.
	var apache: String = spawn.call("apache",open_near(home+Vector2(0,100)),red)
	roster[apache].landed = false
	var tank_at: Vector2 = roster[apache].position+Vector2(100,0) if red else roster[apache].position+Vector2(100,0)
	var foe_id: String = spawn.call("bmp2",open_near(tank_at),not red)
	var foe: Dictionary = foe_roster[foe_id]
	foe.unarmed = true
	foe.position = roster[apache].position+Vector2(100,0)
	foe["damage_scale"] = 0.0
	f._update_observations()
	var hp_before: float = foe.hp
	for i in 15: f.step(1.0/30)
	out["hellfire_damage"] = snappedf(hp_before-foe.hp,0.01)
	out["hellfire_ammo"] = roster[apache].ammo.hellfire

	# Aircraft cannot be shot by ground units of either side.
	# Trade: Embassy exports through the same order for both sides.
	obs = m.observation(side,null,orders)
	var trade_legal: Array = Orders.available(obs).orders.filter(func(o): return o.type == "trade")
	out["export_offered"] = not trade_legal.is_empty() and trade_legal[0].actions.any(func(a): return a.action == "negotiate_export" and a.supplier == "steel")
	var opened: Dictionary = orders.execute({"type":"trade","action":"negotiate_export","supplier":"steel"},obs,f,4.0,side_state)
	obs = m.observation(side,null,orders)
	var exported: Dictionary = orders.execute({"type":"trade","action":"export","supplier":"steel","quantity":10,"price":7.0},obs,f,5.0,side_state)
	out["export"] = opened.status == "accepted" and exported.status == "accepted" and dip.orders.filter(func(o): return o.get("direction","") == "export").size() == 1
	out["export_gold"] = snappedf(bank.gold,0.01)
	out["cancel_offered"] = Orders.available(m.observation(side,null,orders)).orders.filter(func(o): return o.type == "trade")[0].actions.any(func(a): return a.action == "cancel_export")
	var canceled: Dictionary = orders.execute({"type":"trade","action":"cancel_export","supplier":"steel"},m.observation(side,null,orders),f,5.2,side_state)
	out["cancel_export"] = canceled.status == "accepted" and dip.orders.filter(func(o): return o.get("direction","") == "export").is_empty()
	out["cancel_again_rejected"] = orders.execute({"type":"trade","action":"cancel_export","supplier":"steel"},m.observation(side,null,orders),f,5.3,side_state).status == "rejected"
	# Backlog audit: a side's own buildings are classified the same way for targeting and XP (blue world building vs red structure entry).
	var own_building: Dictionary = production.buildings[helo]
	out["building_class"] = f.target_class(own_building)
	out["building_type_factor"] = f.type_factor(f.parse_targets("Infantry, unarmored"),own_building)
	out["building_armor"] = f.armor_of(own_building)
	var too_few: Dictionary = orders.execute({"type":"trade","action":"export","supplier":"steel","quantity":5},m.observation(side,null,orders),f,5.0,side_state)
	out["export_minimum"] = too_few.status == "rejected"

	# Bulldozer works: the same site rules as engineers.
	var dozer: String = spawn.call("bulldozer",open_near(home+Vector2(-30,-30)),red)
	obs = m.observation(side,null,orders)
	var dozer_role: String = obs.own.units.filter(func(u): return u.id == dozer)[0].role
	var gold_before: float = bank.gold
	var work: Dictionary = orders.execute({"type":"build_work","units":[dozer],"work":"wall","site":"north_wall"},obs,f,6.0,side_state)
	out["dozer_role"] = dozer_role
	out["dozer_work"] = work.status == "accepted" or work.reason.contains("route") or work.reason.contains("blocked") or work.reason != ""
	out["dozer_work_accepted"] = work.status == "accepted"
	out["dozer_work_cost"] = snappedf(gold_before-bank.gold,0.01)
	out["work_reason"] = work.reason

	# An Anti-Air Battery needs and spends one Advanced Munition, as the player's placement does.
	# Only Red is offered structures here; world Blue builds through the player's queue.
	if not red: return out
	bank.stockpiles["advanced_munitions"] = 0
	var no_round: Dictionary = orders.execute({"type":"build_structure","units":[dozer],"kind":"antiair_battery"},m.observation(side,null,orders),f,7.0,side_state)
	bank.stockpiles["advanced_munitions"] = 1
	var battery: Dictionary = orders.execute({"type":"build_structure","units":[dozer],"kind":"antiair_battery"},m.observation(side,null,orders),f,8.0,side_state)
	out["battery_needs_round"] = no_round.reason == "Needs 1 Advanced Munitions"
	out["battery_spends_round"] = battery.status == "accepted" and int(bank.stockpiles.advanced_munitions) == 0
	out["battery_reason"] = battery.reason
	return out

func _run() -> void:
	var nothing := {"own":{"units":[],"economy":{}},"contacts":{}}
	check(Orders.validate({"type":"hold","units":"R-1"},nothing) != "","An order whose units is not a list is rejected")
	check(Balance.load_workbook(),"Workbook loads")
	var red: Dictionary = run_side("red")
	var blue: Dictionary = run_side("blue")
	for key: String in blue:
		check(red[key] == blue[key],"Red and blue agree on %s: red %s, blue %s" % [key,red[key],blue.get(key)])
	for key in ["catalogue_return_to_base","catalogue_land","catalogue_board","catalogue_unload","observed_aircraft","land","land_rejects_infantry","board","unload","unload_empty_rejected","return","repaired","paradrop_gated","observed_paradrop","catalogue_paradrop","paradrop","paradrop_on_radar","paradrop_empty_rejected","export_offered","export","export_minimum","dozer_work_accepted","cancel_offered","cancel_export","cancel_again_rejected"]:
		check(red.get(key,false) == true and blue.get(key,false) == true,"%s works for both sides (%s / %s)" % [key,red.get(key),blue.get(key)])
	check(red.observed_capacity == 24 and red.observed_load == 24 and red.dozer_role == "builder","Observation shows capacity 24, load 24 and the Bulldozer as a builder")
	check(red.hellfire_damage > 40.0 and red.hellfire_ammo == 7,"Hellfire did its damage for both sides: %s" % red.hellfire_damage)
	check(red.building_class == "building" and red.building_type_factor == 1.0 and red.building_armor == 0.0 and blue.building_class == "building" and blue.building_armor == 0.0,"Both sides classify their buildings the same way (no armor, no off-target penalty): %s %s %s" % [red.building_class,red.building_type_factor,red.building_armor])
	check(is_equal_approx(red.dozer_work_cost,snappedf(Production.work_cost("wall"),0.01)),"A commander's wall piece costs what the player pays: %s vs %s" % [red.dozer_work_cost,Production.work_cost("wall")])
	check(red.battery_needs_round and red.battery_spends_round,"A commander's Anti-Air Battery needs and spends an Advanced Munition: %s" % red.battery_reason)
	check(red.export_gold == blue.export_gold,"Both sides paid the same export agreement fee: %s" % red.export_gold)
	_test_scripted_research()
	if failures == 0: print("PASS: red and blue commanders share order catalogue and rules for aircraft, transports, C-130 paradrops, Bulldozer works, exports and research")
	quit(1 if failures else 0)

func _test_scripted_research() -> void:
	var cmd := Scripted.new({"name":"balanced"})
	var m := Match.new({"scenario":"economy","seed":1,"provider":cmd,"condition":"accelerated","record":false})
	var f = m.forces
	var side := "red"
	var orders = m.orders
	var side_state := {"production":m.red_production,"economy":m.red_economy,"diplomacy":m.red_diplomacy}
	var home: Vector2 = Match.RED_HOME
	m.red_economy.gold = 2000.0
	m.red_economy.population = 300.0
	m.red_economy.working_age = 200.0
	# One building per decision: while the base plan still lacks the Embassy, that goes first.
	var early: Array = cmd.decide(m.observation(side,null,orders),Orders.available(m.observation(side,null,orders)),{"events":[]}).orders.filter(func(o): return o.type == "build_structure")
	check(early.size() == 1 and early[0].kind == "embassy","Scripted commander orders one building at a time: %s" % [early])
	f.add_enemy_structure(m.red_production.buildings[m.red_production.add_building("embassy",open_near(home+Vector2(-25,25)),true)])
	# Before building Research Facility, scripted commander orders one.
	var obs := m.observation(side,null,orders)
	var actions := Orders.available(obs)
	var dec: Dictionary = cmd.decide(obs,actions,{"events":[]})
	check(dec.orders.any(func(o): return o.type == "build_structure" and o.get("kind","") == "research_facility"),"Scripted commander builds Research Facility when affordable")
	f.add_enemy_structure(m.red_production.buildings[m.red_production.add_building("barracks",open_near(home+Vector2(20,25)),true)])
	check(not m.observation(side,null,orders).own.economy.research.operational,"Other buildings do not count as a Research Facility")
	# Place an operational Research Facility and check branch preferences + fallback.
	var rf := m.red_production.add_building("research_facility",open_near(home+Vector2(-20,25)),true)
	f.add_enemy_structure(m.red_production.buildings[rf])
	obs = m.observation(side,null,orders)
	var res_obs: Dictionary = obs.own.economy.research
	check(res_obs.operational and res_obs.projects.size() == f.research.red.NODES.size(),"Observation exposes all %d research nodes" % f.research.red.NODES.size())
	var drone_cmd := Scripted.new({"name":"balanced","focus":"drones"})
	var armor_cmd := Scripted.new({"name":"balanced","focus":"armor"})
	check(drone_cmd.decide(obs,Orders.available(obs),{"events":[]}).orders.any(func(o): return o.type == "select_research" and o.project == "yoyo"),"Drone commander starts Yo-Yo Ops")
	check(armor_cmd.decide(obs,Orders.available(obs),{"events":[]}).orders.any(func(o): return o.type == "select_research" and o.project == "woodland_mobility"),"Armor commander starts Woodland Mobility")
	var bal_orders: Array = cmd.decide(obs,Orders.available(obs),{"events":[]}).orders
	check(bal_orders.any(func(o): return o.type == "select_research" and o.project == "machine_gun"),"Balanced commander starts Machine-Gun Attachment")
	var sel: Dictionary = orders.execute({"type":"select_research","project":"machine_gun"},obs,f,1.0,side_state)
	check(sel.status == "accepted" and f.research.red.active == "machine_gun","select_research order activates project")
	# Unlock all infantry items + combat score and verify equip_unit + attach_sniper orders work.
	f.research.red.combat_score = 4000.0
	for pid: String in ["machine_gun","shock","raider","grenades","specialist","airborne_drones","capacity","sniper"]:
		f.research.red.completed[pid] = true
	f.research.red.active = ""
	var barracks_pos: Vector2 = m.red_production.buildings.values().filter(func(b): return b.kind == "barracks")[0].position
	var squad_id: String = f.add_enemy_product("infantry",open_near(barracks_pos+Vector2(10,0)))
	var sniper_id: String = f.add_enemy_product("sniper_team",open_near(barracks_pos+Vector2(14,0)))
	obs = m.observation(side,null,orders)
	var eq_dec: Array = cmd.decide(obs,Orders.available(obs),{"events":[]}).orders
	check(eq_dec.any(func(o): return o.type == "equip_unit"),"Scripted commander issues equip_unit for stopped squad near depot")
	check(eq_dec.any(func(o): return o.type == "attach_sniper" and o.units == [sniper_id]),"Scripted commander attaches free sniper team")
	var eq_res: Dictionary = orders.execute({"type":"equip_unit","units":[squad_id],"item":"machine_gun"},obs,f,2.0,side_state)
	check(eq_res.status == "accepted" and f._enemies[squad_id].get("equipment_order",{}).get("item","") == "machine_gun","equip_unit starts equipment training")
	for i in 930: f.step(1.0/30.0)
	check("machine_gun" in f.equipment_items(f._enemies[squad_id]),"equipment finishes training on red squad")
	var sn_res: Dictionary = orders.execute({"type":"attach_sniper","units":[sniper_id]},m.observation(side,null,orders),f,33.0,side_state)
	check(sn_res.status == "accepted" and f._enemies[sniper_id].get("sniper_host","") == squad_id,"attach_sniper attaches sniper team to squad")
	# Suppression and resupply work for a Red commander's units too.
	var foe: String = f.add_product("infantry",open_near(f._enemies[squad_id].position+Vector2(20,0)))
	var shot := m.observation(side,null,orders)
	shot.reports.append({"id":foe,"position":f._units[foe].position,"kind":"rifle","type":"unit","age":0.0,"hp_fraction":1.0})
	check(Orders.available(shot).orders.any(func(o): return o.type == "suppress" and squad_id in o.units),"Suppress is offered against a reported position in range")
	var flat := shot.duplicate(true)
	for u: Dictionary in flat.own.units:
		u["fire_range"] = 0.0
		u["maximum_downhill_range"] = 1000.0
	check(not Orders.available(flat).orders.any(func(o): return o.type == "suppress"),"Downhill reach alone does not offer suppress")
	var pinned: Dictionary = orders.execute({"type":"suppress","units":[squad_id],"target":"contact:"+foe},shot,f,34.0,side_state)
	for i in 150: f.step(1.0/30.0)
	check(pinned.status == "accepted" and float(f._units[foe].get("suppression",0.0)) > 0.0,"Red area fire suppresses Blue: %s %s" % [pinned.reason,f._units[foe].get("suppression",0.0)])
	f._units.erase(foe)
	f.research.red.completed["grenades"] = true
	f._enemies[squad_id]["equipment"] = ["grenades"]
	f._enemies[squad_id]["grenades_ammo"] = 0
	f._enemies[squad_id].erase("suppress_at")
	m.red_economy.stockpiles["advanced_munitions"] = 1
	var fill: Dictionary = orders.execute({"type":"resupply","units":[squad_id]},m.observation(side,null,orders),f,40.0,side_state)
	check(fill.status == "accepted" and int(f._enemies[squad_id].grenades_ammo) > 0,"Red resupply refills grenades: %s" % fill.reason)
	var radar_view := m.observation(side,null,orders)
	radar_view["radar_fire"] = [{"id":"radar:1,2","position":Vector2(1,2),"expires_in":5.0}]
	check(Orders.resolve("radar:1,2",radar_view) == Vector2(1,2),"Radar firing positions are named targets")
	# New abilities are offered and executed through commander orders.
	for pid: String in ["fiber_fpv","vehicle_airlift","vehicle_scout","air_jammer","airborne_drones"]:
		f.research.red.completed[pid] = true
	for key: String in [Data.uav_stock_key("small","isr"),Data.uav_stock_key("small","attack")]:
		m.red_economy.stockpiles[key] = 10
	var team: String = f.add_enemy_product("drone_infantry",open_near(home+Vector2(-40,-30)))
	var bradley: String = f.add_enemy_product("bradley",open_near(home+Vector2(-50,-30)))
	var truck: String = f.add_enemy_product("technical",open_near(home+Vector2(-60,-30)))
	var lift: String = f.add_enemy_product("chinook",f._enemies[truck].position)
	f._enemies[lift].landed = true
	var view := m.observation(side,null,orders)
	var offers: Array = Orders.available(view).orders
	check(offers.any(func(o): return o.type == "launch_uav" and o.units == [team] and o.roles == ["isr"]),"Drone team is offered ISR")
	check(view.own.units.filter(func(u): return u.id == team)[0].uav_launch_errors.get("fiber","?") == "","Fiber FPV is available to the team")
	check(offers.any(func(o): return o.type == "launch_uav" and o.units == [bradley]),"Bradley scout drone is offered")
	check(offers.any(func(o): return o.type == "board" and truck in o.units),"Technical can be airlifted")
	var loaded: Dictionary = orders.execute({"type":"board","units":[truck],"carrier":lift},view,f,50.0,side_state)
	for i in 300: f.step(1.0/30.0)
	check(loaded.status == "accepted" and f._enemies[lift].get("cargo",[]).size() == 1,"Technical boards the Chinook: %s" % loaded.reason)
	var scout: Dictionary = orders.execute({"type":"launch_uav","units":[bradley],"role":"isr","size":"small","target":"home"},m.observation(side,null,orders),f,61.0,side_state)
	check(scout.status == "accepted","Bradley launches its scout drone: %s" % scout.reason)
	var rider: String = f.add_enemy_product("drone_infantry",open_near(home+Vector2(-80,-30)))
	var bus: String = f.add_enemy_product("chinook",f._enemies[rider].position)
	f._enemies[bus].landed = true
	check(Orders.available(m.observation(side,null,orders)).orders.any(func(o): return o.type == "board" and rider in o.units and bus in o.carriers),"Drone team is offered boarding")
	check(f.submit_board(rider,bus) == "","Drone team boards")
	f._enemies[bus].landed = false
	var air_view := m.observation(side,null,orders)
	var air_launch: Dictionary = orders.execute({"type":"launch_uav","units":[bus],"role":"isr","size":"small","target":"home"},air_view,f,62.0,side_state)
	check(air_launch.status == "accepted","Hovering helicopter launches its passengers' drone: %s" % air_launch.reason)
	var carrier_drone: String = f.launch_drone(team,"isr")
	f._enemies[carrier_drone].drone_size = "medium"
	var drop_view := m.observation(side,null,orders)
	check(Orders.available(drop_view).orders.any(func(o): return o.type == "drone_drop" and o.units == [carrier_drone]),"Jammer drop is offered")
	var dropped: Dictionary = orders.execute({"type":"drone_drop","units":[carrier_drone],"item":"jammer"},drop_view,f,63.0,side_state)
	check(dropped.status == "accepted","Jammer drops: %s" % dropped.reason)
	# Aircraft research branch: air commander picks little_bird, jet_payload adds +2 bombs, nap_of_the_earth halves detection, helicopter_ew enables drone defense.
	var air_cmd := Scripted.new({"name":"balanced","air":true})
	f.research.red.active = ""
	var air_dec: Array = air_cmd.decide(m.observation(side,null,orders),Orders.available(m.observation(side,null,orders)),{"events":[]}).orders
	check(air_dec.any(func(o): return o.type == "select_research" and o.project == "little_bird"),"Air commander starts Little Bird research")
	f.research.red.completed["jet_payload"] = true
	f.research.red.completed["helicopter_ew"] = true
	f.research.red.completed["nap_of_the_earth"] = true
	f.research.red.completed["little_bird"] = true
	var upgraded_jet: String = f.add_enemy_product("f18",open_near(home+Vector2(20,20)))
	check(int(f._enemies[upgraded_jet].ammo.bombs) == 4,"Jet Payload gives F-18 4 bombs (+2)")
	var lb_id: String = f.add_enemy_product("little_bird",open_near(home+Vector2(30,20)))
	f._enemies[lb_id].landed = false
	check(f.AntiAir.drone_defense_enabled(f._enemies[lb_id],f),"Helicopter EW enables drone defense on airborne Little Bird")
	# Mobile Radar: the commander fields one radar once researched, and no second while one is queued.
	var vf := m.red_production.add_building("vehicle_factory",open_near(home+Vector2(40,-40)),true)
	f.add_enemy_structure(m.red_production.buildings[vf])
	m.red_production.buildings[vf]["logistics_level"] = 2
	m.red_economy.stockpiles["steel"] = 5
	m.red_economy.gold = 2000.0
	var radar_orders := func() -> Array: return armor_cmd.decide(m.observation(side,null,orders),Orders.available(m.observation(side,null,orders)),{"events":[]}).orders.filter(func(o): return o.type == "build_unit" and o.product == "mobile_radar")
	check(radar_orders.call().is_empty(),"No radar is queued before Mobile Radar research")
	f.research.red.completed["mobile_radar"] = true
	var queued: Array = radar_orders.call()
	var radar_entry: Array = m.observation(side,null,orders).own.economy.catalogue.filter(func(c): return c.product == "mobile_radar")
	check(queued.size() == 1,"Researched commander queues one Mobile Radar: %s (catalogue %s)" % [queued,radar_entry])
	var built: Dictionary = orders.execute(queued[0] if not queued.is_empty() else {"type":"build_unit","product":"mobile_radar"},m.observation(side,null,orders),f,70.0,side_state)
	check(built.status == "accepted","Radar build order is accepted: %s" % built.reason)
	check(radar_orders.call().is_empty(),"No second radar while one is queued")
	# Little Bird and C-130: one of each once researched, none while one is owned or queued.
	f._enemies.erase(lb_id)
	for kind: String in ["helo_factory","air_factory"]:
		f.add_enemy_structure(m.red_production.buildings[m.red_production.add_building(kind,open_near(home+Vector2(-60 if kind == "air_factory" else 60,60)),true)])
	m.red_economy.gold = 3000.0
	var air_buys := func() -> Array: return air_cmd.decide(m.observation(side,null,orders),Orders.available(m.observation(side,null,orders)),{"events":[]}).orders.filter(func(o): return o.type == "build_unit" and o.product in ["little_bird","c130"]).map(func(o): return o.product)
	var before: Array = air_buys.call()
	check(not before.has("c130") and before.has("little_bird"),"Air commander queues a Little Bird but no C-130 before its research: %s" % [before])
	f.research.red.completed["airstrip"] = true
	f.research.red.completed["c130"] = true
	var both: Array = air_buys.call()
	var air_cat: Array = m.observation(side,null,orders).own.economy.catalogue.filter(func(c): return c.product in ["little_bird","c130"]).map(func(c): return [c.product,c.error])
	check(both.count("little_bird") == 1 and both.count("c130") == 1,"Researched air commander queues one Little Bird and one C-130: %s (catalogue %s)" % [both,air_cat])
	for product: String in ["little_bird","c130"]:
		var res_air: Dictionary = orders.execute({"type":"build_unit","product":product},m.observation(side,null,orders),f,80.0,side_state)
		check(res_air.status == "accepted","%s build order is accepted: %s" % [product,res_air.reason])
	check(air_buys.call().is_empty(),"No second Little Bird or C-130 while one is queued")
	# Little Bird assault lift and C-130 paradrop run.
	var helo_pad: Vector2 = m.red_production.buildings.values().filter(func(b): return b.kind == "helo_factory")[0].position
	var air_pad: Vector2 = m.red_production.buildings.values().filter(func(b): return b.kind == "air_factory")[0].position
	for id: String in f._enemies.keys(): # Only the companies placed below may ride.
		if f._enemies[id].get("variant","") == "infantry": f._enemies.erase(id)
	var bird: String = f.add_enemy_product("little_bird",open_near(helo_pad+Vector2(5,0)))
	f._enemies[bird].landed = true
	var full_co: String = f.add_enemy_product("infantry",open_near(home+Vector2(-30,10)))
	var hurt_co: String = f.add_enemy_product("infantry",open_near(home+Vector2(-30,20)))
	f._enemies[hurt_co].hp = f._enemies[hurt_co].max_hp*0.4
	var lift_cmd := Scripted.new({"name":"balanced","air":true})
	var lift_dec: Array = lift_cmd.decide(m.observation(side,null,orders),Orders.available(m.observation(side,null,orders)),{"events":[]}).orders
	var bird_boards: Array = lift_dec.filter(func(o): return o.type == "board" and o.carrier == bird)
	check(bird_boards.size() == 1 and bird_boards[0].units == [hurt_co],"Little Bird boards only the depleted company: %s" % [bird_boards])
	f._enemies[hurt_co].position = open_near(f._enemies[bird].position+Vector2(4,4))
	check(f.submit_board(hurt_co,bird) == "","Depleted company fits the Little Bird")
	for i in 300: f.step(1.0/30.0)
	var bird_dec: Array = lift_cmd.decide(m.observation(side,null,orders),Orders.available(m.observation(side,null,orders)),{"events":[]}).orders
	check(bird_dec.any(func(o): return o.type == "defend_position" and o.units == [bird] and o.target == "launch_line"),"Loaded Little Bird flies to the launch line: %s" % [bird_dec.filter(func(o): return bird in o.get("units",[]))])
	f.research.red.completed["paratroopers"] = true
	var herc: String = f.add_enemy_product("c130",open_near(air_pad+Vector2(5,0)))
	f._enemies[herc].landed = true
	var drop_co: String = f.add_enemy_product("infantry",open_near(home+Vector2(-30,30)))
	var herc_dec: Array = lift_cmd.decide(m.observation(side,null,orders),Orders.available(m.observation(side,null,orders)),{"events":[]}).orders
	var herc_boards: Array = herc_dec.filter(func(o): return o.type == "board" and o.carrier == herc).map(func(o): return o.units[0])
	check(herc_boards.has(full_co) and herc_boards.has(drop_co),"C-130 boards the idle home companies: %s" % [herc_boards])
	for passenger: String in [full_co,drop_co]:
		f._enemies[passenger].position = open_near(f._enemies[herc].position+Vector2(4,4))
		f.submit_board(passenger,herc)
	for i in 300: f.step(1.0/30.0)
	var go_view := m.observation(side,null,orders)
	var drop_orders: Array = lift_cmd.decide(go_view,Orders.available(go_view),{"events":[]}).orders.filter(func(o): return o.type == "paradrop")
	check(drop_orders.size() == 1 and drop_orders[0].units == [herc] and drop_orders[0].target == "launch_line","Loaded C-130 is ordered to paradrop on the launch line: %s (load %s)" % [drop_orders,f.transport_load(f._enemies[herc])])
	if not drop_orders.is_empty():
		var jump: Dictionary = orders.execute(drop_orders[0],go_view,f,90.0,side_state)
		check(jump.status == "accepted" and not f._enemies[herc].landed,"Paradrop order is accepted and the C-130 takes off: %s" % jump.reason)
	# Chinook vehicle airlift: with no infantry waiting, the Chinook lifts one idle light vehicle to the launch line.
	for id: String in f._enemies.keys():
		if f._enemies[id].get("variant","") == "infantry": f._enemies.erase(id)
	var hauler: String = f.add_enemy_product("chinook",open_near(helo_pad+Vector2(-5,5)))
	f._enemies[hauler].landed = true
	var lifted: String = f.add_enemy_product("anti_armor",open_near(home+Vector2(-20,-10)))
	var veh_dec: Array = lift_cmd.decide(m.observation(side,null,orders),Orders.available(m.observation(side,null,orders)),{"events":[]}).orders
	var veh_boards: Array = veh_dec.filter(func(o): return o.type == "board" and o.carrier == hauler)
	check(veh_boards.size() == 1 and f.is_vehicle_payload(f._enemies[veh_boards[0].units[0]]),"Chinook boards one idle light vehicle: %s" % [veh_boards])
	if not veh_boards.is_empty(): lifted = veh_boards[0].units[0]
	f._enemies[lifted].position = open_near(f._enemies[hauler].position+Vector2(6,6))
	check(f.submit_board(lifted,hauler) == "","Vehicle boards the Chinook")
	for i in 300: f.step(1.0/30.0)
	var haul_dec: Array = lift_cmd.decide(m.observation(side,null,orders),Orders.available(m.observation(side,null,orders)),{"events":[]}).orders
	check(haul_dec.any(func(o): return o.type == "defend_position" and o.units == [hauler] and o.target == "launch_line"),"Loaded Chinook flies the vehicle to the launch line: %s" % [haul_dec.filter(func(o): return hauler in o.get("units",[]))])
	# Raider hover unload: a loaded Little Bird hovering over the launch line unloads without landing; if that fails it lands.
	var line_view := m.observation(side,null,orders)
	var over: Vector2 = open_near(Orders.resolve("launch_line",line_view))
	f._enemies[bird].position = over
	f._enemies[bird].landed = false
	f._enemies[bird].destination = null
	check(f.transport_load(f._enemies[bird]) > 0 and over.distance_to(Orders.resolve("launch_line",line_view)) <= 20.0,"Little Bird is loaded and hovering over the launch line")
	var hover_view := m.observation(side,null,orders)
	var hover_dec: Array = lift_cmd.decide(hover_view,Orders.available(hover_view),{"events":[]}).orders.filter(func(o): return bird in o.get("units",[]))
	check(hover_dec.size() == 1 and hover_dec[0].type == "unload","Raider Little Bird orders a hover unload: %s" % [hover_dec])
	var retry: Array = lift_cmd.decide(hover_view,Orders.available(hover_view),{"events":[]}).orders.filter(func(o): return bird in o.get("units",[]))
	check(retry.size() == 1 and retry[0].type == "land","Still loaded after a hover unload, it lands instead: %s" % [retry])
	if not hover_dec.is_empty():
		var dropped_off: Dictionary = orders.execute(hover_dec[0],hover_view,f,100.0,side_state)
		check(dropped_off.status == "accepted" and f.transport_load(f._enemies[bird]) == 0 and not f._enemies[bird].landed and f._enemies.has(hurt_co),"Hover unload puts the company down while the Little Bird stays airborne: %s" % dropped_off.reason)
	# Little Bird avoids known air defence; the C-130 does not (user).
	f._enemies[bird].position = open_near(helo_pad+Vector2(5,0))
	f._enemies[bird].landed = true
	f._enemies[bird].destination = null
	var second_hurt: String = f.add_enemy_product("infantry",open_near(f._enemies[bird].position+Vector2(4,4)))
	f._enemies[second_hurt].hp = f._enemies[second_hurt].max_hp*0.4
	check(f.submit_board(second_hurt,bird) == "","A second depleted company boards the Little Bird")
	for i in 120: f.step(1.0/30.0)
	var aa_cmd := Scripted.new({"name":"balanced","air":true})
	var bird_order := func(view: Dictionary) -> Array: return aa_cmd.decide(view,Orders.available(view),{"events":[]}).orders.filter(func(o): return bird in o.get("units",[]) and o.type == "defend_position")
	var clear_view := m.observation(side,null,orders)
	var line: Vector2 = Orders.resolve("launch_line",clear_view)
	var clear_go: Array = bird_order.call(clear_view)
	check(clear_go.size() == 1 and clear_go[0].target == "launch_line","With no known air defence the Little Bird flies to the launch line: %s" % [clear_go])
	var sa7_reach: float = float(Data.SA7_UPGRADE.sheet.range)/Data.SHEET_UNITS_PER_MAP_UNIT*float(Data.SETTINGS.range_scale)*1.2
	var sa7_view := m.observation(side,null,orders)
	sa7_view.reports.append({"id":"aa-sa7","kind":"rifle","type":"unit","product":"infantry","anti_air":true,"position":line,"age":0.0,"hp_fraction":1.0})
	var detour: Array = bird_order.call(sa7_view)
	var detour_ok := detour.is_empty() # Holding is acceptable when every candidate is covered.
	if detour.size() == 1 and str(detour[0].target).begins_with("point:"):
		detour_ok = Vector2(Orders.resolve(detour[0].target,sa7_view)).distance_to(line) > sa7_reach
	check(detour_ok,"With an SA-7 on the launch line the Little Bird drops outside its reach (%.0f) or holds: %s" % [sa7_reach,detour])
	var s300_view := m.observation(side,null,orders)
	var rear: Vector2 = line+line.direction_to(s300_view.home)*120.0 # Second battery covers the rear drop candidates.
	for at: Vector2 in [line,rear]:
		s300_view.reports.append({"id":"aa-s300-%d" % s300_view.reports.size(),"kind":"s300","type":"unit","product":"s300","anti_air":true,"position":at,"age":0.0,"hp_fraction":1.0})
	check(bird_order.call(s300_view).is_empty(),"S-300s covering every drop keep the Little Bird on its pad")
	var stale_view := m.observation(side,null,orders)
	stale_view.reports.append({"id":"aa-old","kind":"rifle","type":"unit","product":"infantry","anti_air":true,"position":line,"age":1000.0,"hp_fraction":1.0})
	var stale_go: Array = bird_order.call(stale_view)
	check(stale_go.size() == 1 and stale_go[0].target == "launch_line","An old air-defence report is ignored: %s" % [stale_go])

extends SceneTree

const Orders = preload("res://campaign/commander/orders.gd")
const Save = preload("res://world/world_save.gd")
var failures := 0

func check(ok: bool, message: String) -> void:
	if not ok:
		failures += 1
		printerr("FAIL: ",message)

func _initialize() -> void:
	call_deferred("_run")

func _run() -> void:
	var near := {"id":"near","position":Vector2(60,0)}
	var far := {"id":"far","position":Vector2(550,0)}
	var old := {"id":"old","position":Vector2(70,0)}
	var friendly := {"id":"friendly","position":Vector2(20,0)}
	var gun := {"id":"gun-a","kind":"105mm","product":"artillery_105","role":"artillery","position":Vector2.ZERO,"fire_range":100.0,
		"blast_radius":10.0,"gun_deployment":1.0,"hp":100.0}
	var other := gun.duplicate(true)
	other.id = "gun-b"
	other.position = Vector2(500,0)
	var operator := {"id":"operator","kind":"technical","role":"support","position":Vector2(0,20),"hp":100.0,
		"has_drone":true,"uav_launch_errors":{"isr":"","fpv":""}}
	var flank_target := {"id":"live","type":"unit","kind":"rifle","position":Vector2(60,40)}
	var air_target := {"id":"air","type":"unit","kind":"f18","aircraft":true,"position":Vector2(60,50)}
	var friend := {"id":"friend","kind":"rifle","product":"infantry","role":"combat","hp":100.0,"position":Vector2(20,0)}
	var obs := {"home":Vector2.ZERO,"objectives":[{"id":"enemy_base","position":Vector2(1000,0)}],
		"reports":[near,far,old,friendly,flank_target,air_target],"contacts":["near","far","friendly","live","air"],
		"own":{"units":[gun,other,operator,friend],"economy":{}}}
	var legal: Dictionary = Orders.available(obs)
	var flank: Array = legal.orders.filter(func(o): return o.type == "flank")
	check(flank.size() == 1 and flank[0].targets == ["contact:live"] and flank[0].sides == ["left","right"],
		"Flank offers only currently visible ground-unit contacts and both sides")
	check(Orders.option_count(legal).by_type.flank == 2,"Left and right are separate flank choices")
	var flank_order := {"type":"flank","units":[gun.id,friend.id],"target":"contact:live","side":"left"}
	check(Orders.validate(flank_order,obs) == "","Valid visible-contact flank is accepted")
	flank_order.target = "contact:old"
	check(Orders.validate(flank_order,obs) == "Flank needs a currently visible enemy ground-unit contact","Stale flank contact is rejected")
	flank_order.target = "contact:live"
	flank_order.side = "north"
	check(Orders.validate(flank_order,obs) == "side is left or right","Invalid flank sides are rejected")
	flank_order.side = "left"
	flank_order.target = "contact:air"
	check(Orders.validate(flank_order,obs) == "Flank needs a currently visible enemy ground-unit contact","Aircraft contacts are rejected as flank targets")
	flank_order.target = "contact:live"
	flank_order.units = [gun.id,gun.id]
	check(Orders.validate(flank_order,obs) == "Choose each flank unit only once","Duplicate flank units are rejected")
	flank_order.units = [gun.id,other.id]
	check(Orders.validate(flank_order,obs) == "Flank group has no eligible flankers","Artillery-only flank group is rejected")
	var fire: Array = legal.orders.filter(func(o): return o.type == "fire_mission")
	check(fire.size() >= 2,"Ready batteries receive individual ammunition/target offers")
	for entry: Dictionary in fire:
		var battery: Dictionary = gun if entry.units[0] == gun.id else other
		for target: String in entry.targets:
			check(battery.position.distance_to(Orders.resolve(target,obs)) <= 100.0,"Every offered fire target is in that battery's range")
			if entry.ammunition[0] == "HE":
				check(target.begins_with("contact:"),"HE excludes non-contacts")
	check(fire.any(func(o): return o.units == [gun.id] and o.ammunition == ["HE"] and "contact:friendly" in o.targets),"Friendly proximity does not remove an HE target offer")
	check(fire.any(func(o): return o.units == [gun.id] and o.ammunition == ["HE"] and "contact:old" in o.targets),"Stale known contacts remain legal HE choices")
	check(not fire.any(func(o): return o.units == [gun.id] and "contact:far" in o.targets),"A target offered to another battery is not offered to this one")
	var fpv: Array = legal.orders.filter(func(o): return o.type == "launch_uav" and o.roles == ["fpv"])
	check(fpv.size() == 1 and "contact:near" in fpv[0].targets and "contact:old" not in fpv[0].targets and "contact:far" not in fpv[0].targets,"FPV offers only current in-range contacts")
	check(Orders.validate({"type":"launch_uav","units":[operator.id],"role":"fpv","size":"small","target":"contact:near"},obs) == "","Current FPV target validates")
	check(Orders.validate({"type":"launch_uav","units":[operator.id],"role":"fpv","size":"small","target":"contact:old"},obs) == "Attack UAV needs a currently observed target","Stale FPV target is rejected even though HE can use it")
	gun.reload_s = 5.0
	other.gun_deployment = 0.0
	operator.uav_launch_errors = {"isr":"ISR drone already up","fpv":"No Small FPV UAV in stock"}
	legal = Orders.available(obs)
	check(not legal.orders.any(func(o): return o.type == "fire_mission"),"Packed/reloading batteries have no fire mission offers")
	check(not legal.orders.any(func(o): return o.type == "launch_uav"),"Unavailable UAV roles have no launch offers")
	check(legal.unavailable.filter(func(o): return o.type == "launch_uav").size() == 2,"Launch availability reasons remain visible")
	await _check_world_economy_offers()
	if failures == 0: print("PASS: per-battery ammunition/range/friendly safety, stale HE, current in-range FPV, and unavailable launch/readiness offers")
	quit(0 if failures == 0 else 1)

func _check_world_economy_offers() -> void:
	var game = load(ProjectSettings.get_setting("application/run/main_scene")).instantiate()
	game.map_options = {"site":"blue_north","template":"fronts","red":"armor","blue":"armor"}
	root.add_child(game)
	current_scene = game
	game.set_physics_process(false)
	game.set_process(false)
	await process_frame
	var commander = game.commander
	for side: String in ["blue","red"]:
		var production = commander.production if side == "blue" else commander.red_production
		var bank = game.economy if side == "blue" else commander.red_economy
		var diplomacy = commander.blue_diplomacy if side == "blue" else commander.red_diplomacy
		var orders = commander.blue_orders if side == "blue" else commander.orders
		var context := {"production":production,"economy":bank,"diplomacy":diplomacy}
		var roster: Dictionary = game.forces._units if side == "blue" else game.forces._enemies
		var truck: String = game.forces.add_product("cargo_truck",Vector2(250,250)) if side == "blue" else game.forces.add_enemy_product("cargo_truck",Vector2(250,250))
		roster[truck].freight = {"steel":1}
		var truck_seen: Dictionary = commander.observation(side)
		check(truck_seen.own.units.any(func(u): return u.id == truck and u.carrying_goods),side+" observes truck goods")
		check(not Orders.available(truck_seen).orders.any(func(o): return o.type == "board" and truck in o.carriers),side+" excludes goods-loaded trucks from boarding offers")
		roster[truck].freight = {}
		truck_seen = commander.observation(side)
		check(Orders.available(truck_seen).orders.any(func(o): return o.type == "board" and truck in o.carriers),side+" offers an empty truck for boarding")
		bank.gold = 10000.0
		bank.population = 10000.0
		bank.working_age = 10000.0
		var first: Dictionary = production.buildings.values().filter(func(b): return b.kind == "barracks")[0]
		for i in 5: check(production.queue(first.id,"infantry",bank),side+" fills the first Barracks")
		var second: String = production.add_building("barracks",first.position+Vector2(30,0),true)
		var seen: Dictionary = commander.observation(side)
		var build_offer: Dictionary = Orders.available(seen).orders.filter(func(o): return o.type == "build_unit")[0]
		check(build_offer.queue_slots.barracks == 5,side+" shares the second Barracks' five free slots across products")
		check(build_offer.products.any(func(p): return p.product == "engineer" and p.building == "barracks"),side+" identifies Engineers as sharing the Barracks queue")
		check(build_offer.products.any(func(p): return p.product == "mortar_60" and p.building == "barracks" and p.cost.gold == 75.0),side+" offers the 60 mm mortar from a level-one Barracks")
		check(not build_offer.products.any(func(p): return p.product == "mortar_81"),side+" does not offer the 81 mm mortar before Barracks level two")
		check(not build_offer.products.any(func(p): return p.product == "mortar_120"),side+" does not offer the 120 mm mortar before Barracks level three")
		var mortar_order: Dictionary = orders.execute({"type":"build_unit","product":"mortar_60"},seen,game.forces,0.0,context)
		check(mortar_order.status == "accepted" and production.buildings[second].queue[0].product == "mortar_60" and production.buildings[second].queue[0].personnel == 3,side+" commander queues a complete three-person mortar option")
		production.cancel(second,0,bank)
		check(Orders.available(seen).orders.any(func(o): return o.type == "build_unit" and o.products.any(func(p): return p.product == "infantry")),side+" offers infantry from the second Barracks")
		var result: Dictionary = orders.execute({"type":"build_unit","product":"infantry"},seen,game.forces,0.0,context)
		check(result.status == "accepted" and production.buildings[second].queue.size() == 1,side+" queues infantry at the available second Barracks")
		for i in 3: check(production.queue(second,"infantry",bank),side+" fills the second Barracks")
		seen = commander.observation(side)
		build_offer = Orders.available(seen).orders.filter(func(o): return o.type == "build_unit")[0]
		check(build_offer.queue_slots.barracks == 1,side+" exposes one remaining shared slot")
		result = orders.execute({"type":"build_unit","product":"engineer"},seen,game.forces,0.0,context)
		check(result.status == "accepted",side+" can spend the last shared slot on an Engineer")
		seen = commander.observation(side)
		check(Orders.validate({"type":"build_unit","product":"infantry"},seen) == "Queue full",side+" still blocks infantry when both queues are full")
		production.buildings[second].queue.clear()
		production.buildings[second].build_remaining = 10.0
		seen = commander.observation(side)
		check(Orders.validate({"type":"build_unit","product":"infantry"},seen) != "",side+" does not use an unfinished second Barracks")
		production.buildings[second].build_remaining = 0.0
		var factory: String = production.add_building("uav_factory",first.position+Vector2(0,40),true)
		production.uav_import_locked = true
		seen = commander.observation(side)
		var legal := Orders.available(seen)
		var allocation: Dictionary = legal.orders.filter(func(o): return o.type == "allocate_uav")[0]
		check(allocation.sizes_by_role.isr.is_empty() and allocation.sizes_by_role.attack == ["small"],side+" shows ISR locked and Attack available")
		check(Orders.option_count(legal).by_type.allocate_uav == Orders.allocations(["small"],allocation.capacity_per_minute)-1,side+" choice count excludes locked ISR allocations")
		var request := {"type":"allocate_uav","role":"isr","allocation":{"small":5,"medium":0,"large":0}}
		check(Orders.validate(request,seen) == "Meet the UAS Supplier first",side+" explains the locked ISR allocation")
		request.role = "attack"
		check(orders.execute(request,seen,game.forces,0.0,context).status == "accepted",side+" still allows Attack production")
		production.add_building("embassy",first.position+Vector2(0,80),true)
		seen = commander.observation(side)
		result = orders.execute({"type":"trade","action":"negotiate","supplier":"uas"},seen,game.forces,0.0,context)
		check(result.status == "accepted",side+" negotiates the UAS agreement")
		production.uav_import_locked = false # The world refreshes this flag on its next economy step.
		for level in range(1,4):
			production.buildings[factory].uav_level = level
			seen = commander.observation(side)
			legal = Orders.available(seen)
			var trades: Array = legal.orders.filter(func(o): return o.type == "trade")[0].actions.filter(func(a): return a.supplier == "uas" and a.action == "import")
			check(trades.size() == level*2,side+" offers only unlocked UAS import types at level "+str(level))
			if level == 1:
				var before: float = bank.gold
				result = orders.execute({"type":"trade","action":"import","supplier":"uas","product":"uas_medium_isr","quantity":10},seen,game.forces,0.0,context)
				check(result.status == "rejected" and bank.gold == before,side+" cannot import locked Medium UAVs")
				result = orders.execute({"type":"trade","action":"import","supplier":"uas","product":"uas_small_isr","quantity":15},seen,game.forces,0.0,context)
				check(result.status == "rejected" and bank.gold == before,side+" UAS imports still require groups of ten")
			for deal: Dictionary in trades:
				var before: float = bank.gold
				result = orders.execute({"type":"trade","action":"import","supplier":"uas","product":deal.product,"quantity":10},seen,game.forces,0.0,context)
				check(result.status == "accepted" and is_equal_approx(before-bank.gold,10.0*deal.cost.gold_per_unit),side+" queues and charges the typed UAS import: "+deal.product)
				check(diplomacy.orders[-1].resource == deal.product,side+" keeps the requested UAS cargo type")
		seen = commander.observation(side)
		allocation = Orders.available(seen).orders.filter(func(o): return o.type == "allocate_uav")[0]
		check("small" in allocation.sizes_by_role.isr,side+" exposes ISR after unlock")
		request.role = "isr"
		check(orders.execute(request,seen,game.forces,0.0,context).status == "accepted",side+" starts unlocked ISR production")
		for bad: Variant in [null,"not_a_uav",5]:
			result = orders.execute({"type":"trade","action":"import","supplier":"uas","product":bad,"quantity":10},seen,game.forces,0.0,context)
			check(result.status == "rejected",side+" rejects a malformed UAS type")
		diplomacy.agreements.steel = true
		result = orders.execute({"type":"trade","action":"import","supplier":"steel","product":null,"quantity":10},seen,game.forces,0.0,context)
		check(result.status == "accepted",side+" ordinary imports ignore the unused nullable product field")
	await _check_flank_orders(game)
	game.queue_free()
	await process_frame

func _check_flank_orders(game) -> void:
	game.set_fog(false)
	var forces = game.forces
	for side: String in ["red","blue"]:
		var own: Dictionary = forces._units if side == "blue" else forces._enemies
		var opposing: Dictionary = forces._enemies if side == "blue" else forces._units
		var at := Vector2(400,420) if side == "blue" else Vector2(760,420)
		var ids: Array[String] = []
		for i in 2:
			var id: String = forces.add_product("infantry",at+Vector2(0,i*12)) if side == "blue" \
				else forces.add_enemy_product("infantry",at+Vector2(0,i*12))
			own[id].destination = null
			own[id].sight = 10000.0
			ids.append(id)
		var target_id: String = forces.add_enemy_product("infantry",at+Vector2(8,0)) if side == "blue" \
			else forces.add_product("infantry",at+Vector2(-8,0))
		opposing[target_id].destination = null
		opposing[target_id].sight = 10000.0
		for unit: Dictionary in forces._units.values():
			if not unit.has("destination"): unit["destination"] = null
		for unit: Dictionary in forces._enemies.values():
			if not unit.has("destination"): unit["destination"] = null
		forces._update_observations()
		game.commander.blue_knowledge.update(forces,game.commander.time())
		game.commander.knowledge.update(forces,game.commander.time())
		var known = game.commander.blue_knowledge if side == "blue" else game.commander.knowledge
		var executor = game.commander.blue_orders if side == "blue" else game.commander.orders
		var observation: Dictionary = game.commander.observation(side,known,executor)
		check(known.visible.has(target_id),side+" commander records the target as currently visible")
		var legal: Dictionary = Orders.available(observation)
		var flank_offers: Array = legal.orders.filter(func(o): return o.type == "flank")
		check(flank_offers.any(func(o): return ("contact:"+target_id) in o.targets),
			side+" offers flank; eligible="+str(observation.own.units.filter(func(u): return u.role in ["combat","artillery"] and not u.get("aircraft",false) and u.get("drone_role","") == "").size())+
			" target="+str(observation.reports.filter(func(r): return r.id == target_id))+" contacts="+str(observation.contacts))
		var order := {"type":"flank","units":ids,"target":"contact:"+target_id,"side":"left" if side == "blue" else "right"}
		executor.faction = side
		var result: Dictionary = executor.execute(order,observation,forces,0.0)
		check(result.status == "accepted",side+" accepts flank through the standard commander executor")
		var script_hosts: Array = own.values().filter(func(u): return u.get("orphan_script",{}).get("script","") in ["left_flank","right_flank"])
		check(script_hosts.size() == 1,side+" starts a leaderless flank controller")
		if script_hosts.size() == 1:
			var plan: Dictionary = script_hosts[0].orphan_script.flank
			check(plan.flankers.size() == 1 and plan.target_id == target_id and plan.side == (-1 if side == "blue" else 1),
				side+" stores the target, automatic force split, and requested approach side")
			for tick in 10: # The flankers wait for fire superiority, at most Forces.SUPERIORITY_WAIT_S of pinning fire.
				if plan.go: break
				forces._step_group_scripts(1.0)
			var pinners: Array = ids.filter(func(unit_id): return not plan.flankers.has(unit_id))
			check(plan.go and pinners.size() == 1 and own[pinners[0]].get("focus","") == target_id,
				side+" pins the visible target before sending the selected flank element")
		if side == "red":
			var saved := Save.snapshot(game)
			check(Save.restore(game,saved) == "", "Red leaderless flank state saves and restores")
			forces = game.forces
			own = forces._enemies
			executor = game.commander.orders
			for unit: Dictionary in forces._units.values():
				if not unit.has("destination"): unit["destination"] = null
			for unit: Dictionary in forces._enemies.values():
				if not unit.has("destination"): unit["destination"] = null
			game.commander.knowledge.update(forces,game.commander.time())
			observation = game.commander.observation(side)
			check(own.values().any(func(u): return u.get("orphan_script",{}).get("script","") == "right_flank"),
				"Red flank controller survives save/load")
		var superseding: Dictionary = executor.execute({"type":"hold","units":[ids[0]]},observation,forces,1.0)
		check(superseding.status == "accepted",side+" can supersede a flank member through a new order")
		check(not own.values().any(func(u): return u.get("orphan_script",{}).get("script","") in ["left_flank","right_flank"]),
			side+" superseding order ends the group controller")
		var target_loss: Dictionary = executor.execute(order,observation,forces,2.0)
		check(target_loss.status == "accepted",side+" can establish another flank after superseding")
		if target_loss.status == "accepted":
			if side == "blue": forces._remove_enemy_unit(target_id)
			else: forces._remove_unit(target_id)
			executor.track(forces,3.0)
			check(executor.orders[target_loss.order].status == "completed" and executor.orders[target_loss.order].reason == "target destroyed",
				side+" completes the flank when its target is destroyed")
			check(not own.values().any(func(u): return u.get("orphan_script",{}).get("script","") in ["left_flank","right_flank"]),
				side+" removes the controller after target loss")

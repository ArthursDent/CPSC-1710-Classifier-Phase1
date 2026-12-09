extends SceneTree

# Expanded commander decisions (user, 2026-11-19): subsidize_birthrate, allocate_uav and upgrade_uav_factory orders; scheduled
# raids and expansion sites; the "contested" start; the aggressive scripted opponent; legal-option counts per decision;
# expansion owners hidden by fog.
const Match = preload("res://campaign/commander/match.gd")
const Scripted = preload("res://campaign/commander/scripted_commander.gd")
const Orders = preload("res://campaign/commander/orders.gd")
var failures := 0

class Stub extends RefCounted:
	var plan := {} # decision number -> orders
	var contexts: Array = []
	var options: Array = []
	func describe() -> Dictionary:
		return {"id":"stub"}
	func decide(_observation: Dictionary, actions: Dictionary, context: Dictionary) -> Dictionary:
		contexts.append(context)
		options.append(Orders.option_count(actions))
		return {"orders":plan.get(int(context.decision),[])}

func check(ok: bool, message: String) -> void:
	if not ok:
		failures += 1
		printerr("FAIL: ",message)

func _initialize() -> void:
	call_deferred("_run")

func make(condition: String, red, blue, schedule := true):
	return Match.new({"scenario":"economy","seed":101,"record":false,"time_limit":900.0,"condition":condition,
		"fixed_interval":true,"win":"construction_center","provider":red,"blue_provider":blue,"schedule":schedule})

func run_to(m, seconds: float) -> void:
	while m.time() < seconds and m.result == "":
		m._step()

func blue_view(m) -> Dictionary:
	return m.observation("blue",m.blue_knowledge,m.blue_orders)

func _run() -> void:
	# Contested start: identical, 700 gold, nothing but the Construction Center.
	var m = make("contested",Scripted.new({"name":"aggressive"}),Stub.new())
	check(m.blue_economy.gold == 700.0 and m.red_economy.gold == 700.0,"contested: 700 gold each")
	check(m.production.buildings.size() == 1 and m.red_production.buildings.size() == 1,"contested: only the Construction Center")
	var seen := blue_view(m)
	check(seen.reports.is_empty(),"fog: blue knows nothing of red at the start")
	check(seen.expansions.size() == 4 and seen.expansions.all(func(x): return not x.open and x.owner == "unknown"),"expansions listed, closed, owner unknown")

	# Expansion layout: the poor gold sites lie near one home each; the rich ones in the middle.
	var at := {}
	for site: Dictionary in m.expansions:
		at[site.id] = site.position
	var d := func(id, home): return at[id].distance_to(home)
	check(d.call("gold-west",m.BASE) < d.call("gold-west",m.RED_HOME)*0.5,"gold-west is near blue")
	check(d.call("gold-east",m.RED_HOME) < d.call("gold-east",m.BASE)*0.5,"gold-east is near red")
	for id: String in ["oil-north","rare-earth-south"]:
		check(absf(d.call(id,m.BASE)-d.call(id,m.RED_HOME)) < 80.0,"%s is about equidistant (%d vs %d)" % [id,d.call(id,m.BASE),d.call(id,m.RED_HOME)])
	check(m.EXPANSIONS[2].yield.gold > m.EXPANSIONS[0].yield.gold,"the middle sites are richer")

	# The aggressive scripted opponent queues waves and launches raids at 120 s.
	var stub: Stub = m.blue_provider
	run_to(m,1.0)
	check(m.red_economy.working_age_count() <= 150,"aggressive starts with working-age pool (%d)" % m.red_economy.working_age_count())
	run_to(m,121.0)
	check(m._spawned.red == 2 and m._spawned.blue == 0,"raid at 120 s: two red units, none for the stub side (%s)" % m._spawned)
	var raiders: Array = m._red_units().values().filter(func(u): return m.orders.order_of(u.id).get("type","") == "attack_objective")
	check(raiders.size() >= 2,"raiders attack the enemy base (%d)" % raiders.size())
	check(not stub.contexts.any(func(c): return c.events.any(func(e): return e.kind == "raid_launched")),"the raided side is not told of the raid")
	check(stub.options.all(func(o): return int(o.by_type.get("subsidize_birthrate",0)) == 1 and o.total > o.non_move),"options counted every decision")

	# Expansions open at 300 s, announced to both sides.
	# Buildings have no armor, so the 120 s raid would end the match at ~180 s. This section is about expansion timing.
	for building: Dictionary in m.production.buildings.values():
		building.hp = 1000000.0
		building.max_hp = 1000000.0
	run_to(m,311.0)
	check(m.expansions.all(func(x): return x.open),"expansions open at 300 s")
	check(stub.contexts.any(func(c): return c.events.any(func(e): return e.kind == "expansion_open")),"blue is told the sites opened")
	check(m.Orders.available(blue_view(m)).orders.any(func(o): return o.type == "defend_position" and o.targets.has("expansion:gold-west")),"open sites are move targets")

	# Capture: a blue company standing alone at gold-west takes it in 20 s and earns its yield.
	var m2 = make("accelerated",Stub.new(),Stub.new())
	run_to(m2,301.0)
	var west: Dictionary = m2.expansions.filter(func(x): return x.id == "gold-west")[0]
	var east: Dictionary = m2.expansions.filter(func(x): return x.id == "gold-east")[0]
	var company: Dictionary = m2._red_units("blue").values().filter(func(u): return u.get("variant","") == "infantry")[0]
	company.position = west.position
	company.destination = null
	var red_company: Dictionary = m2._red_units("red").values().filter(func(u): return u.get("variant","") == "infantry")[0]
	red_company.position = east.position
	red_company.destination = null
	for i in 60*21:
		m2._step_expansions(1.0/60.0)
	check(west.owner == "blue" and east.owner == "red","uncontested companies capture (%s, %s)" % [west.owner,east.owner])
	var gold: float = m2.blue_economy.gold
	m2._step_expansions(10.0)
	check(m2.blue_economy.gold > gold+7.0,"the owner earns the site's gold (%.1f)" % (m2.blue_economy.gold-gold))
	var view: Array = blue_view(m2).expansions
	check(view.filter(func(x): return x.id == "gold-west")[0].owner == "you","own site shows as yours")
	check(view.filter(func(x): return x.id == "gold-east")[0].owner == "none","fog: blue has not seen red take gold-east")
	# Contested: an enemy within reach stops the capture.
	var oil: Dictionary = m2.expansions.filter(func(x): return x.id == "oil-north")[0]
	company.position = oil.position
	red_company.position = oil.position+Vector2(20,0)
	for i in 60*25:
		m2._step_expansions(1.0/60.0)
	check(oil.owner == "","a contested site is not captured")

	# Economy policy orders: Subsidize Birthrate (200g, 2x growth for 180 s, one active window).
	var m3 = make("advanced",Stub.new(),Stub.new(),false)
	var obs := blue_view(m3)
	var side := {"production":m3.production,"economy":m3.blue_economy,"diplomacy":m3.blue_diplomacy,"mining":m3.mining}
	var gold_before: float = m3.blue_economy.gold
	var r: Dictionary = m3.blue_orders.execute({"type":"subsidize_birthrate"},obs,m3.forces,0.0,side)
	check(r.status == "accepted" and absf(m3.blue_economy.gold-(gold_before-200.0)) < 0.001 and absf(m3.blue_economy.subsidize_remaining-180.0) < 0.001,"subsidize_birthrate spends 200g for 180s (%s)" % r)
	r = m3.blue_orders.execute({"type":"subsidize_birthrate"},obs,m3.forces,0.0,side)
	check(r.status == "rejected","subsidize_birthrate rejects while already active")
	m3.blue_economy.working_age = 10.0
	var dozer: Array = obs.own.units.filter(func(u): return u.role == "builder")
	if not dozer.is_empty():
		r = m3.blue_orders.execute({"type":"build_structure","units":[dozer[0].id],"kind":"barracks"},obs,m3.forces,0.0,side)
		check(r.status == "rejected","build_structure rejects when fewer than 20 working-age workers remain")
	# Two orders for one building in a single reply, both checked against the same observation: only the first is paid.
	m3.blue_economy.working_age = 500.0
	m3.blue_economy.gold = 5000.0
	for id: String in m3.production.buildings.keys():
		if m3.production.buildings[id].kind == "barracks": m3.production.buildings.erase(id)
	var build := {"type":"build_structure","units":[dozer[0].id],"kind":"barracks"}
	obs = blue_view(m3)
	r = m3.blue_orders.execute(build,obs,m3.forces,0.0,side)
	check(r.status == "accepted","first barracks order is accepted (%s)" % r)
	var paid: float = m3.blue_economy.gold
	r = m3.blue_orders.execute(build,obs,m3.forces,0.0,side)
	check(r.status == "rejected" and m3.blue_economy.gold == paid,"same-site repeated barracks order is refused and not charged (%s)" % r)
	# A second barracks on a fresh observation succeeds, while a third is rejected as Already built.
	obs = blue_view(m3)
	r = m3.blue_orders.execute(build,obs,m3.forces,0.0,side)
	check(r.status == "accepted","second barracks on fresh observation is accepted (%s)" % r)
	obs = blue_view(m3)
	r = m3.blue_orders.execute(build,obs,m3.forces,0.0,side)
	check(r.status == "rejected" and r.reason == "Already built","third barracks is rejected as Already built (%s)" % r)
	var factory: String = obs.own.economy.uav_factories[0].id
	r = m3.blue_orders.execute({"type":"allocate_uav","role":"isr","allocation":{"small":4.0}},obs,m3.forces,0.0,side)
	check(r.status == "accepted" and m3.production.uav_allocation(factory,"isr").small == 4,"allocate 4 small ISR/min (%s)" % r)
	r = m3.blue_orders.execute({"type":"allocate_uav","role":"attack","allocation":{"small":0,"medium":1}},obs,m3.forces,0.0,side)
	check(r.status == "rejected" and r.reason.contains("level 2"),"medium needs level 2 (%s)" % r)
	var counts := Orders.option_count(Orders.available(obs))
	check(counts.by_type.get("allocate_uav",0) == 20 and counts.by_type.get("upgrade_uav_factory",0) == 1,"level 1: 10 other allocations per role, one upgrade (%s)" % counts.by_type)
	var before: float = m3.blue_economy.gold
	r = m3.blue_orders.execute({"type":"upgrade_uav_factory"},obs,m3.forces,0.0,side)
	check(r.status == "accepted" and m3.blue_economy.gold == before-500.0,"upgrade paid (%s)" % r)
	m3.production.buildings[factory].uav_level = 2
	m3.production.buildings[factory].queue.clear()
	obs = blue_view(m3)
	r = m3.blue_orders.execute({"type":"allocate_uav","role":"attack","allocation":{"small":4,"medium":1}},obs,m3.forces,0.0,side)
	check(r.status == "accepted","level 2: 4 small + 1 medium fits (%s)" % r)
	check(Orders.allocations(["small","medium"],{"small":10,"medium":3,"large":1}) == 23,"23 allocations at level 2")

	if failures == 0:
		print("PASS: economy share, UAV allocation and upgrade orders; raids and expansions at fixed times; contested start; aggressive opponent; option counts; fogged expansion owners")
	quit(1 if failures else 0)

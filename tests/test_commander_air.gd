extends SceneTree

# The scripted commander builds a Helo Factory, queues Apache and Chinook, and uses return_to_base / land / board / unload (headless match, no model).
const Match = preload("res://campaign/commander/match.gd")
const Scripted = preload("res://campaign/commander/scripted_commander.gd")
var failures := 0

func check(ok: bool, message: String) -> void:
	if not ok:
		failures += 1
		printerr("FAIL: ",message)

func _initialize() -> void:
	call_deferred("_run")

class Counting extends RefCounted:
	var inner
	var types := {}
	func _init(provider) -> void:
		inner = provider
	func describe() -> Dictionary:
		return inner.describe()
	func decide(observation: Dictionary, actions: Dictionary, context: Dictionary) -> Dictionary:
		var out: Dictionary = inner.decide(observation,actions,context)
		if OS.get_environment("AIR_DEBUG") == "1" and observation.time < 5.0:
			print("CAT ",observation.own.economy.catalogue.filter(func(c): return c.product == "bulldozer"))
		if OS.get_environment("AIR_DEBUG") == "1":
			print("T",observation.time," gold ",roundi(observation.own.economy.gold)," ",out.annotation," | ",out.orders.map(func(o): return o.type))
		for order: Dictionary in out.orders:
			if order.type == "build_structure":
				print("BUILD_STRUCTURE at ",observation.time)
			types[order.type] = int(types.get(order.type,0))+1
		return out

func _run() -> void:
	var counting := Counting.new(Scripted.new({"name":"balanced","air":true}))
	var m := Match.new({"scenario":"economy","seed":1,"air_base":OS.get_environment("AIR_BASE") == "1","record":false,"time_limit":float(OS.get_environment("AIR_SECONDS") if OS.get_environment("AIR_SECONDS") != "" else "1350"),
		"provider":counting})
	# Model replies arrive with unused fields dropped; malformed build_structure orders are refused, not crashed on.
	var first: Dictionary = m.observation("red")
	check(m.orders.validate({"type":"build_structure","units":[],"kind":"iron_mine"},first) == "build_structure needs exactly one Bulldozer in units","Empty units refused")
	check(m.orders.validate({"type":"build_structure","kind":"iron_mine"},first) == "build_structure needs exactly one Bulldozer in units","Missing units refused")
	check(m.orders.validate({"type":"build_structure","units":["E-05"],"kind":"iron_mine"},first) == "A Bulldozer must build it","A non-Bulldozer is refused")
	m.red_economy.population = 100000.0 # Commander behaviour only; population limits are covered by test_population.
	m.red_economy.working_age = 100000.0
	var kinds := {}
	var products := {}
	var seen_types := {}
	while m.result == "":
		m._step()
		if m.tick % 600 == 0:
			for id: String in m.red_production.buildings:
				kinds[m.red_production.buildings[id].kind] = true
			for id: String in m.orders.orders:
				seen_types[m.orders.orders[id].type] = true
			for u: Dictionary in m.forces._enemies.values():
				if u.get("aircraft",false):
					products[u.get("variant","?")] = true
	var summary := m.run() if false else {}
	print("RESULT ",m.result," time ",m.time()," built ",m._built)
	print("BUILDINGS ",kinds.keys()," AIRCRAFT ",products.keys()," ORDERS ",counting.types)
	for kind in ["iron_mine","steel_mill","oil_well","refinery","helo_factory"]:
		check(kinds.has(kind),"red has a "+kind)
	check(counting.types.get("build_structure",0) >= (1 if OS.get_environment("AIR_BASE") == "1" else 5),"red placed its buildings")
	check(products.has("apache") and products.has("chinook"),"red fields an Apache and a Chinook")
	check(counting.types.has("board") and counting.types.has("unload"),"a Chinook company is lifted (board, unload)")
	check(counting.types.has("build_structure") and counting.types.has("return_to_base"),"build_structure and return_to_base were issued")
	print("PASS" if failures == 0 else "FAILED")
	quit(1 if failures else 0)

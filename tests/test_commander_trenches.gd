extends SceneTree

const Match = preload("res://campaign/commander/match.gd")
const Orders = preload("res://campaign/commander/orders.gd")
const Scripted = preload("res://campaign/commander/scripted_commander.gd")
const Controller = preload("res://tools/strategy_maps/two_site.gd")
var failures := 0

func check(ok: bool, message: String) -> void:
	if not ok:
		failures += 1
		printerr("FAIL: "+message)

func exercise(c, side: String) -> void:
	var seen: Dictionary = c.observation(side)
	var sites: Array = seen.own.sites.filter(func(s): return s.state == "empty" and s.works.has("trench") and c.forces.work_error("trench",s.position,side) == "")
	check(not sites.is_empty(),"Trench site offered for "+side)
	if sites.is_empty(): return
	var site: Dictionary = sites[0]
	var id: String = c.forces.add_enemy_product("engineer",site.position) if side == "red" else c.forces.add_product("engineer",site.position)
	seen = c.observation(side)
	var book := Orders.new()
	book.faction = side
	var bank = c.red_economy if side == "red" else c.blue_economy
	bank.gold = 1000.0
	var before: float = bank.gold
	var offers: Array = Orders.available(seen).orders.filter(func(o): return o.type == "build_work")
	check(not offers.is_empty() and offers[0].sites.any(func(s): return s.site == site.id and s.works.has("trench")),"Shared catalogue carries trench for "+side)
	var record := book.execute({"type":"build_work","units":[id],"work":"trench","site":site.id},seen,c.forces,0.0,{"economy":bank})
	check(record.status == "accepted","Trench accepted for "+side+": "+str(record))
	check(is_equal_approx(before-bank.gold,Orders.work_cost("trench")),"Trench pays normal piece cost for "+side)
	for step in 100*int(preload("res://campaign/production_data.gd").ENGINEER_WORK_TIME_SCALE): c.forces.step(0.05)
	book.track(c.forces,5.0)
	check(c.forces.built_at(site.position) == "trench","Trench completes for "+side)
	check(book.orders.has(record.order) and book.orders[record.order].status == "completed","Completion tracked for "+side)
	var paid: float = bank.gold
	var stale := book.execute({"type":"build_work","units":[id],"work":"trench","site":site.id},seen,c.forces,5.5,{"economy":bank})
	check(stale.status == "accepted" and book.orders[stale.order].status == "completed" and bank.gold == paid,"Order from a stale view of a now-finished trench completes unpaid for "+side+": "+str(stale))
	var bad := book.execute({"type":"build_work","units":[id],"work":"trench","site":"unknown"},seen,c.forces,6.0,{"economy":bank})
	check(bad.status == "rejected","Unknown trench site rejected for "+side)

func _initialize() -> void:
	call_deferred("_run")

func _run() -> void:
	var original := Match.new({"scenario":"economy","seed":1,"provider":Scripted.new({"name":"waves"}),"record":false})
	original.blue_diplomacy = preload("res://campaign/diplomacy.gd").new()
	original.blue_diplomacy.side = "blue"
	original.blue_diplomacy.initialize_trucks(original.forces)
	for side: String in ["red","blue"]: exercise(original,side)
	var game = load("res://tools/two_site_review/world.tscn").instantiate()
	game.map_options = {"site":"blue_south","template":"prepared"}
	root.add_child(game)
	current_scene = game
	game.set_physics_process(false)
	game.set_process(false)
	await process_frame
	game.prepare_opponents()
	game.review_quiet = true
	var controller := Controller.new(game,{"red":"infantry_rush","blue":"infantry_rush","seed":2711,"time_limit":120.0,"match_id":"test-shared-trenches"})
	for side: String in ["red","blue"]: exercise(controller,side)
	controller.finish_review()
	game.queue_free()
	await process_frame
	print("PASS test_commander_trenches" if failures == 0 else "FAILED test_commander_trenches: %d" % failures)
	quit(0 if failures == 0 else 1)

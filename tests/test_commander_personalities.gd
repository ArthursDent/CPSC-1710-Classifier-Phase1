extends SceneTree

# Enemy commander slice 2 behaviours (planning/enemy-commander.md).
# Rules: red engineers build works under the player's rules, red infantry occupies its
# bunkers, red artillery fires HE at blue that red sees (not unseen; friendly fire is allowed),
# and red trades through Diplomacy with trucks from the east edge that blue can destroy.
# Personalities: rush sends early infantry waves and keeps extra Miners; turtle builds
# its works, garrisons its bunkers, trades for Steel and holds back for heavy units;
# balanced blends both and replays exactly from its recorded inputs.

const Forces = preload("res://campaign/forces.gd")
const Production = preload("res://campaign/production.gd")
const Economy = preload("res://campaign/economy.gd")
const Diplomacy = preload("res://campaign/diplomacy.gd")
const Match = preload("res://campaign/commander/match.gd")
const Scripted = preload("res://campaign/commander/scripted_commander.gd")
const Replay = preload("res://campaign/commander/replay_provider.gd")
const Recorder = preload("res://campaign/commander/recorder.gd")
const STEP := 1.0/60.0
var failures := 0

func check(ok: bool, message: String) -> void:
	if not ok:
		failures += 1
		printerr(message)

func _initialize() -> void:
	_red_works_and_bunkers()
	_red_artillery()
	_red_trade()
	_personalities()
	if failures == 0:
		print("PASS: red works, bunkers, artillery and trade under the player's rules; rush, turtle and balanced personalities; balanced replays exactly")
	quit(1 if failures else 0)

func _forces() -> Forces:
	var forces := Forces.new()
	forces.theatre = true
	return forces

func _run(forces: Forces, seconds: float, until := Callable()) -> void:
	for i in roundi(seconds/STEP):
		forces.step(STEP)
		if until.is_valid() and until.call():
			return

func _red_works_and_bunkers() -> void:
	var forces := _forces()
	var engineer := forces.add_enemy_product("engineer",Vector2(890,290))
	var site := Vector2(870,270)
	check(forces.order_work(engineer,"bunker",site) == "","A red engineer starts a bunker")
	var cell := forces.field.cell_at(site)
	check(forces.work_sites.get(cell,{}).get("side","") == "red","The site is red's")
	var blue := forces.add_product("engineer",Vector2(800,270))
	check(forces.order_work(blue,"bunker",site) == "The enemy is building here","Blue cannot take over a red site")
	forces._units.erase(blue)
	_run(forces,110.0*preload("res://campaign/production_data.gd").ENGINEER_WORK_TIME_SCALE,func(): return forces.field.structures.has(cell)) # Engineer infantry build at quarter speed, and works take ENGINEER_WORK_TIME_SCALE longer.
	check(forces.field.structures.get(cell,"") == "bunker","The red engineer finished the bunker")
	forces._enemies[engineer].position = Vector2(890,290)
	var first := forces.add_enemy_product("infantry",Vector2(890,270))
	var second := forces.add_enemy_product("infantry",Vector2(890,265))
	forces._assign_route(forces._enemies[first],forces.field.center_of(cell))
	_run(forces,10.0,func(): return forces._enemies[first].destination == null)
	forces._assign_route(forces._enemies[second],forces.field.center_of(cell))
	_run(forces,10.0,func(): return forces._enemies[second].destination == null)
	var holder: Dictionary = forces._enemies[first]
	check(forces.in_bunker(holder) and forces.armor_of(holder) >= Forces.BUNKER_ARMOR and forces.bunker_range_bonus(holder) > 0.0,
		"Red infantry in its bunker gets the bunker's cover, armor and range")
	check(not forces.in_bunker(forces._enemies[second]),"One company per bunker")

func _red_artillery() -> void:
	# Seen by a red observer, in range, not danger close: it fires.
	var forces := _forces()
	var target := forces.add_product("infantry",Vector2(300,333))
	var battery := forces.add_enemy_product("artillery_105",Vector2(450,333))
	forces._enemies[battery].gun_deployment = 1.0
	forces.add_enemy_product("technical",Vector2(350,333))
	var start: float = forces._units[target].hp
	_run(forces,8.0)
	var gun: Dictionary = forces._enemies[battery]
	check(int(gun.get("volleys",0)) >= 1 and gun.get("aim",Vector2.ZERO).distance_to(Vector2(300,333)) < 20.0,"Red artillery fires at blue a red unit sees (%d volleys)" % int(gun.get("volleys",0)))
	check(forces._units.has(target) == false or forces._units[target].hp < start,"Its HE hurts the blue formation")
	# Unseen: no fire.
	forces = _forces()
	forces.add_product("infantry",Vector2(300,333))
	battery = forces.add_enemy_product("artillery_105",Vector2(450,333))
	forces._enemies[battery].gun_deployment = 1.0
	_run(forces,8.0)
	check(int(forces._enemies[battery].get("volleys",0)) == 0,"Red artillery holds fire at blue nobody red sees")

func _red_trade() -> void:
	var forces := _forces()
	var production := Production.new()
	production.add_building("construction_center",Vector2(940,290),true)
	var economy := Economy.new()
	economy.gold = 1000.0
	var trade := Diplomacy.new()
	trade.side = "red"
	trade.initialize_trucks(forces)
	var trucks := trade.trucks(forces)
	check(trucks.size() == Diplomacy.TRUCK_COUNT and trucks.values().all(func(t): return forces._enemies.has(t.id) and t.position.x > 960.0),"Red trucks are red formations waiting off the east edge")
	check(trade.negotiate("steel",economy) == "" and is_equal_approx(economy.gold,900.0),"Red pays the Steel meeting fee")
	check(trade.order_import("steel",10,economy,forces) == "","Red orders Steel")
	var seen_inside := false
	for i in roundi(60.0/STEP):
		trade.step(STEP,forces,economy,production)
		forces.step(STEP)
		seen_inside = seen_inside or trucks.values().any(func(t): return Forces.World.BOUNDS.has_point(t.position) and t.position.x > 900.0)
		if int(economy.stockpiles.steel) >= 10:
			break
	check(int(economy.stockpiles.steel) == 10 and seen_inside,"A red truck drove in from the east and delivered 10 Steel")
	check(trade.order_import("steel",10,economy,forces) == "","Red orders more Steel")
	trade.step(STEP,forces,economy,production)
	var carrier: String = trade.orders[0].truck
	check(carrier != "","A truck is dispatched")
	forces._enemies.erase(carrier) # Blue destroys it.
	var notices := trade.step(STEP,forces,economy,production)
	check(notices.any(func(n): return n.contains("paid cargo lost")) and int(economy.stockpiles.steel) == 10,"Destroying a red truck loses its cargo")

func _orders_of(folder: String) -> Array:
	var out := []
	for row: Dictionary in Recorder.read_lines(folder.path_join("decisions.jsonl")):
		for i in row.decision.orders.size():
			out.append({"time":float(row.context.time),"order":row.decision.orders[i],"status":row.decision.executions[i].status})
	return out

func _play(name: String, limit: float, record := true) -> Dictionary:
	var game := Match.new({"match_id":"test-commander-"+name,"scenario":"economy","seed":1,"provider":Scripted.new({"name":name}),"time_limit":limit,"record":record})
	var summary := game.run()
	summary["game"] = game
	summary["folder"] = game.recorder.folder if game.recorder != null else ""
	return summary

func _personalities() -> void:
	# Rush: early infantry waves, extra Miners, no works, trade or heavy units.
	var rush := _play("rush",300.0) # At workbook infantry pace the first wave reaches the base ~200 s; the second leaves ~240 s.
	var orders := _orders_of(rush.folder)
	var attacks := orders.filter(func(o): return o.order.type == "attack_objective")
	var products := {}
	for o: Dictionary in orders:
		if o.order.type == "build_unit" and o.status == "accepted":
			products[o.order.product] = true
	check(not attacks.is_empty() and attacks[0].time <= 90.0 and attacks.size() >= 2,"Rush attacks early and again (%s)" % [attacks.map(func(o): return o.time)])
	check(products.keys().all(func(p): return p in ["infantry","miner"] or p.begins_with("mortar_")) and products.has("miner"),"Rush buys infantry, Miners and a mortar team only: %s" % [products.keys()])
	check(not orders.any(func(o): return o.order.type in ["trade","build_work"]),"Rush neither trades nor builds works")
	var last: Dictionary = Recorder.read_lines(rush.folder.path_join("decisions.jsonl"))[-1].observation
	check(last.own.units.filter(func(u): return u.role == "miner").size() >= 3,"Rush keeps at least three Miners")

	# Turtle: works, garrisoned bunkers, Steel by trade, heavy units, no attack yet.
	var turtle := _play("turtle",500.0) # Bradleys wait for the Vehicle Factory upgrade.
	orders = _orders_of(turtle.folder)
	last = Recorder.read_lines(turtle.folder.path_join("decisions.jsonl"))[-1].observation
	var by_id := {}
	for unit: Dictionary in last.own.units:
		by_id[unit.id] = unit
	# Engineer works take ENGINEER_WORK_TIME_SCALE longer (331bf58): in 500 s Turtle finishes its first works, not all four.
	check(last.own.sites.any(func(s): return s.state == "built"),"Turtle builds works: %s" % [last.own.sites.map(func(s): return s.id+" "+s.state)])
	var bunkers: Array = last.own.sites.filter(func(s): return s.work == "bunker" and s.state == "built")
	check(not bunkers.is_empty() and bunkers.all(func(s): return by_id.get(s.occupant,{}).get("product","") == "infantry"),"Turtle holds every built bunker with infantry: %s" % [bunkers.map(func(s): return s.occupant)])
	check(orders.any(func(o): return o.order.type == "trade" and o.order.action == "negotiate" and o.status == "accepted") \
		and orders.any(func(o): return o.order.type == "trade" and o.order.action == "import" and o.status == "accepted"),"Turtle meets the Steel supplier and imports")
	check(last.own.units.any(func(u): return u.product in ["abrams","bradley","artillery_105"]),"Turtle fields Steel-built heavy units")
	check(not orders.any(func(o): return o.order.type == "attack_objective" and o.time < 420.0),"Turtle holds back before its push time")

	# Balanced: some of each, and it replays exactly.
	var balanced := _play("balanced",240.0)
	orders = _orders_of(balanced.folder)
	# Its bunker is not finished within 240 s since engineer works slowed (331bf58); Turtle covers garrisoning.
	check(orders.any(func(o): return o.order.type == "build_work") and orders.any(func(o): return o.order.type == "trade"),"Balanced builds works and trades")
	var first_attack: Array = orders.filter(func(o): return o.order.type == "attack_objective")
	check(not first_attack.is_empty() and first_attack[0].time >= 150.0,"Balanced pushes mid-game, after the rush would (%s)" % [first_attack.map(func(o): return o.time)])
	var inputs := Recorder.read_lines(balanced.folder.path_join("inputs.jsonl"))
	var decisions := Recorder.read_lines(balanced.folder.path_join("decisions.jsonl"))
	var replayed := Replay.new(inputs,"test-commander-balanced")
	var copy := Match.new({"match_id":"test-commander-balanced-replay","scenario":"economy","seed":1,"provider":replayed,"blue_replay":replayed,"time_limit":240.0,"record":false})
	var second: Dictionary = copy.run()
	var same: bool = second.hashes.size() == decisions.size()
	for i in mini(second.hashes.size(),decisions.size()):
		same = same and second.hashes[i][1] == decisions[i].state_hash
	check(same and second.result == balanced.result and second.replay_mismatches.is_empty(),"Balanced (trade and works) replays with identical hashes (%d of %d)" % [second.hashes.size(),decisions.size()])

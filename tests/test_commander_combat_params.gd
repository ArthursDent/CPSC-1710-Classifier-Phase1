extends SceneTree

# Optional combat parameters on movement orders (user, 2026-11-19): route, priority, stance, withdraw_at.
const Match = preload("res://campaign/commander/match.gd")
const Orders = preload("res://campaign/commander/orders.gd")
var failures := 0

class Stub extends RefCounted:
	func describe() -> Dictionary:
		return {"id":"stub"}
	func decide(_o: Dictionary, _a: Dictionary, _c: Dictionary) -> Dictionary:
		return {"orders":[]}

func check(ok: bool, message: String) -> void:
	if not ok:
		failures += 1
		printerr("FAIL: ",message)

func _initialize() -> void:
	call_deferred("_run")

func fresh():
	return Match.new({"scenario":"economy","seed":101,"record":false,"time_limit":900.0,"condition":"accelerated",
		"fixed_interval":true,"win":"construction_center","provider":Stub.new(),"blue_provider":Stub.new()})

func blue_infantry(m) -> Dictionary:
	return m._red_units("blue").values().filter(func(u): return u.get("variant","") == "infantry")[0]

func order(m, spec: Dictionary) -> Dictionary:
	var seen: Dictionary = m.observation("blue",m.blue_knowledge,m.blue_orders)
	return m.blue_orders.execute(spec,seen,m.forces,m.time(),{"production":m.production,"economy":m.blue_economy,"diplomacy":m.blue_diplomacy,"mining":m.mining})

func _run() -> void:
	var m = fresh()
	var unit := blue_infantry(m)
	var spot: Vector2 = m._open_ground(Vector2(330,320))
	unit.position = spot

	# Validation and option counts.
	check(order(m,{"type":"attack_objective","units":[unit.id],"target":"enemy_base","route":"west"}).status == "rejected","bad route rejected")
	check(order(m,{"type":"attack_objective","units":[unit.id],"target":"enemy_base","withdraw_at":120}).status == "rejected","withdraw_at above 100 rejected")
	var counts := Orders.option_count(Orders.available(m.observation("blue",m.blue_knowledge,m.blue_orders)))
	check(int(counts.by_type.get("combat_parameters",0)) == 20,"20 combat parameter choices (%s)" % counts.by_type.get("combat_parameters"))

	# Route: a north flank swings well north of the direct path.
	var direct := order(m,{"type":"attack_objective","units":[unit.id],"target":"enemy_base"})
	var direct_north := INF
	for p: Vector2 in unit.route:
		direct_north = minf(direct_north,p.y)
	var flank := order(m,{"type":"attack_objective","units":[unit.id],"target":"enemy_base","route":"north"})
	var flank_north := INF
	for p: Vector2 in unit.route:
		flank_north = minf(flank_north,p.y)
	check(direct.status == "accepted" and flank.status == "accepted","route orders accepted")
	check(flank_north < direct_north-50.0,"north route goes further north (%.0f vs %.0f)" % [flank_north,direct_north])
	check(unit.destination != null and unit.destination.distance_to(m.RED_HOME) < 120.0,"the flank still ends at the target")
	var south := order(m,{"type":"attack_objective","units":[unit.id],"target":"enemy_base","route":"south"})
	var south_most := -INF
	for p: Vector2 in unit.route:
		south_most = maxf(south_most,p.y)
	check(south.status == "accepted" and south_most > spot.y+50.0,"south route goes south (%.0f)" % south_most)

	# Priority: an infantry-first unit shoots the farther rifle company over the nearer technical.
	unit.destination = null
	unit.route = PackedVector2Array()
	var near_id: String = m.forces.add_enemy_product("technical",m._open_ground(spot+Vector2(12,0)))
	var far_id: String = m.forces.add_enemy_product("infantry",m._open_ground(spot+Vector2(-22,0)))
	check(order(m,{"type":"hold","units":[unit.id],"priority":"infantry"}).status == "accepted","hold with priority accepted")
	var picked: Dictionary = m.forces._nearest(unit,m.forces._enemies,60.0)
	check(picked.get("id","") == far_id,"priority infantry picks the rifle company (%s)" % picked.get("id",""))
	order(m,{"type":"hold","units":[unit.id]})
	picked = m.forces._nearest(unit,m.forces._enemies,60.0)
	check(picked.get("id","") == near_id,"no priority: nearest (%s)" % picked.get("id",""))

	# Cautious stance: the order stops and holds once an enemy is in reach.
	var cautious := order(m,{"type":"attack_objective","units":[unit.id],"target":"enemy_base","stance":"cautious"})
	m.blue_orders.track(m.forces,m.time())
	var record: Dictionary = m.blue_orders.orders[cautious.order]
	check(record.status == "completed" and record.reason == "contact: holding" and unit.destination == null,"cautious holds at contact (%s %s)" % [record.status,record.reason])
	var assault := order(m,{"type":"attack_objective","units":[unit.id],"target":"enemy_base","stance":"assault"})
	m.blue_orders.track(m.forces,m.time())
	check(m.blue_orders.orders[assault.order].status == "accepted" and unit.destination != null,"assault pushes on")

	# withdraw_at: a unit below the threshold leaves the order and goes home on its own.
	var m2 = fresh()
	var hurt := blue_infantry(m2)
	var push := order(m2,{"type":"attack_objective","units":[hurt.id],"target":"enemy_base","withdraw_at":50})
	hurt.hp = hurt.max_hp*0.6
	m2.blue_orders.track(m2.forces,m2.time())
	check(m2.blue_orders.order_of(hurt.id).get("order","") == push.order,"60% health stays on the order")
	hurt.hp = hurt.max_hp*0.4
	m2.blue_orders.track(m2.forces,m2.time())
	var now: Dictionary = m2.blue_orders.order_of(hurt.id)
	check(now.get("type","") == "withdraw" and hurt.get("disengage",false),"40%% health withdraws (%s)" % now)
	check(m2.blue_orders.drain_events().any(func(e): return e.status == "auto_withdraw"),"auto withdraw reported as an event")
	check(hurt.destination != null and hurt.destination.distance_to(m2.BASE) < 1.0,"heading home")

	if failures == 0:
		print("PASS: route flanks, target priority, cautious stance and withdraw thresholds on movement orders; 18 parameter choices counted")
	quit(1 if failures else 0)

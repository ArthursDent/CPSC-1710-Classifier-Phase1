extends "res://campaign/commander/match.gd"

# Reuse the recorded decision/validation interface, never Match's economy loop.
const Map = preload("res://shared/two_site_map.gd")
var review_game

func _init(game, red, blue, id: String, seconds: float, collection: Dictionary = {}, record := true) -> void:
	super({"scenario":"probe","provider":red,"record":false,"seed":2711})
	review_game = game
	game.review_controller = self
	forces = game.forces
	production = game.review_sites.blue_south.production
	blue_economy = game.review_sites.blue_south.economy
	blue_diplomacy = game.review_sites.blue_south.diplomacy
	red_production = game.review_sites.red_south.production
	red_economy = game.review_sites.red_south.economy
	red_diplomacy = game.review_sites.red_south.diplomacy
	mining = game.mining
	scenario = "economy"
	condition = "two-site-review"
	match_id = id
	provider = red
	blue_provider = blue
	if "match_id" in provider: provider.match_id = id+"/red"
	if "match_id" in blue_provider: blue_provider.match_id = id+"/blue"
	blue_knowledge.side = "blue"
	blue_orders.faction = "blue"
	capture_spatial = true
	fixed_interval = true
	win_rule = "construction_center"
	time_limit_ticks = roundi(seconds*TICKS_PER_SECOND)
	_red_ids = _red_units().keys()
	_blue_ids = _red_units("blue").keys()
	_start_counts = {"red":_red_ids.size(),"blue":_blue_ids.size(),"red_hp":_hp(_red_units()),"blue_hp":_hp(_red_units("blue"))}
	if not record: return
	recorder = Recorder.new()
	var data := manifest({})
	data.merge({"map":"two-site updated map","map_revision":Map.REVISION,"mode":"world-review-pilot",
		"balance":"loaded workbook","collection":collection,"pilot":true,
		"sites":["blue_south","red_south"],"grants":"one Commander, one packed 105 mm battery, three Small ISR each",
		"timing":"normal world fixed ticks, paused for synchronous provider replies"},true)
	assert(recorder.open(id,data))

func _finish_observation(seen: Dictionary, side: String) -> void:
	seen.home = Map.site_anchor(side+"_south")
	seen.objectives = [{"id":"enemy_base","kind":"base","position":Map.site_anchor(("blue" if side == "red" else "red")+"_south")}]
	# Capture ownership and flag locations are public; do not expose hidden contestants.
	seen["capture_points"] = review_game.capture_points.points.map(func(p): return {"id":p.id,"position":p.position,"owner":p.owner,"credited_site_id":p.credited_site_id})
	seen["capture_income"] = review_game.capture_points.site_rates(side+"_south",red_production if side == "red" else production)
	for point: Dictionary in seen.capture_points:
		seen.objectives.append({"id":"capture:"+point.id,"kind":"capture_point","position":point.position})

func _red_sites(side := "red") -> Array:
	var out := []
	var home: Vector2 = Map.site_anchor(side+"_south")
	for offset: Vector2 in [Vector2(-25,20),Vector2(0,25),Vector2(25,20)]:
		var point: Vector2 = forces.work_position("trench",home+offset)
		var built: String = forces.built_at(point)
		var work: Dictionary = forces.work_site_at(point)
		if built == "" and work.is_empty() and forces.work_error("trench",point,side) != "": continue
		out.append({"id":side+"_trench_"+str(out.size()),"position":point,"works":["trench"],
			"state":"built" if built != "" else ("under_way" if not work.is_empty() else "empty"),
			"work":built if built != "" else work.get("kind",""),"remaining":work.get("remaining",0.0),"attended":work.get("attended",false),"occupant":""})
	return out

func _structure_site(kind: String, side := "red") -> Dictionary:
	var producer = red_production if side == "red" else production
	var home: Vector2 = Map.site_anchor(side+"_south")
	var resource: String = Data.BUILDINGS[kind].get("deposit","")
	if resource != "":
		for deposit: Dictionary in mining.deposits:
			if deposit.get("resource","gold") == resource and deposit.owner == "" and deposit.position.distance_to(home) < 300.0:
				return {"position":deposit.position} if producer.placement_error(kind,deposit.position,mining) == "" else {}
		return {}
	for ring in range(20,150,8):
		for step in 16:
			var at := home+Vector2.from_angle(TAU*step/16.0)*ring
			if producer.placement_error(kind,at,mining) == "": return {"position":at}
	return {}

func advance_review() -> void:
	for side: String in ["blue","red"]:
		var bank = production if side == "blue" else red_production
		bank.commander_check = commander_present.bind(side)
	_red_turn()
	_blue_turn()

func commander_present(side: String) -> bool:
	var previous: String = forces.controlled_side
	forces.controlled_side = side
	var present: bool = forces.commander_in_service(side+"_south")
	forces.controlled_side = previous
	return present

func finish_review() -> void:
	if recorder != null:
		_outcome(true)
		recorder.close()
	review_game.review_controller = null

func unit_built(side: String, building: String, id: String) -> void:
	var book = blue_orders if side == "blue" else orders
	book.unit_built(building,id,time())
	_built[side] += 1
	var event := {"kind":"unit_built","id":id,"building":building,"time":time()}
	if side == "blue": _blue_events.append(event)
	else: _pending_events.append(event)

func capture_changed(event: Dictionary) -> void:
	var public_event := {"kind":"capture_point_captured","id":event.id,"owner":event.owner,"credited_site_id":event.site,"time":time()}
	_blue_events.append(public_event.duplicate())
	_pending_events.append(public_event)

func review_end() -> bool:
	var blue_cc: bool = production.buildings.values().any(func(b): return b.kind == "construction_center" and b.hp > 0)
	var red_cc: bool = red_production.buildings.values().any(func(b): return b.kind == "construction_center" and b.hp > 0)
	if not blue_cc: result = "red_won"
	elif not red_cc: result = "blue_won"
	elif tick >= time_limit_ticks: result = "timeout"
	return result != ""

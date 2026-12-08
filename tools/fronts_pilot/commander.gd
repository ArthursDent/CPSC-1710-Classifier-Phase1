extends "res://campaign/commander/fronts_commander.gd"

# Isolated synchronous model pilot. Keep live save/checkpoint code on scripted providers.
var pilot_recorder = null

func _recording() -> bool:
	return pilot_recorder != null

func advance(delta: float, _world) -> void:
	# Fronts' live Blue decides on events too. This pilot uses one fixed request every 10 s.
	if result != "": return
	_red_turn()
	_step_economy(delta)
	forces.red_fuel_empty = not red_fuel.step(delta,red_production,red_economy,forces.red_vehicle_fuel_seconds)
	forces.red_vehicle_fuel_seconds = 0.0
	if tick-_blue_last_look >= KNOWLEDGE_TICKS:
		_blue_last_look = tick
		for id: String in blue_knowledge.update(forces,time()):
			_blue_events.append({"kind":"first_contact","id":id,"time":time()})
	blue_orders.track(forces,time())
	for event: Dictionary in blue_orders.drain_events():
		_blue_events.append({"kind":"order_"+event.status,"order":event.order,"type":event.type,"time":event.time})
	for id: String in _blue_ids:
		if not forces._units.has(id): _blue_events.append({"kind":"unit_lost","id":id,"time":time()})
	_blue_ids = _red_units("blue").keys()
	for id: String in blue_orders.queued.keys():
		if not production.buildings.has(id): blue_orders.building_lost(id,time())
	_blue_builders()
	if tick % DECISION_TICKS == 0 and not targets("blue").is_empty():
		_set_rallies("blue")
		_decide_blue()
		_outcome(false)
	tick += maxi(1,roundi(delta*TICKS_PER_SECOND))

func _decide(trigger: String) -> void:
	if provider is Scripted:
		super._decide(trigger)
		return
	if targets().is_empty(): return
	_set_rallies()
	for event: Dictionary in _pending_events:
		if str(event.get("kind","")).begins_with("order_"):
			_record("execution",{"side":"red","order":event.order,"type":event.type,"time":event.time,
				"status":str(event.kind).trim_prefix("order_"),"reason":orders.orders.get(event.order,{}).get("reason","")})
	var seen := observation()
	var actions := Orders.available(seen)
	var context := {"match_id":match_id+"/red","side":"red","time":time(),"tick":tick,"decision":decision,"trigger":trigger,"events":_pending_events.duplicate(true)}
	var choice: Dictionary = provider.decide(seen,actions,context)
	var issued: Array = choice.get("orders",[])
	var executions := []
	for order: Dictionary in issued:
		var done: Dictionary = orders.execute(order,seen,forces,time(),{"production":red_production,"economy":red_economy,"diplomacy":red_diplomacy,"mining":mining})
		executions.append(done)
		_record("execution",done.merged({"side":"red"}))
		if done.status == "rejected": _tally("red","%s: %s" % [order.get("type",""),done.reason])
	if provider.has_method("report"):
		provider.report(issued,executions)
	_record("decisions",{"side":"red","context":context,"observation":seen,"available_actions":actions,"options":Orders.option_count(actions),
		"decision":{"orders":issued,"executions":executions},"annotation":choice.get("annotation",""),"provider":choice.get("meta",{})})
	_record("inputs",{"tick":tick,"side":"red","decision":decision,"orders":issued})
	decision += 1
	_last_decision_tick = tick
	_pending_events.clear()

func _decide_blue() -> void:
	for event: Dictionary in _blue_events:
		if str(event.get("kind","")).begins_with("order_"):
			_record("execution",{"side":"blue","order":event.order,"type":event.type,"time":event.time,
				"status":str(event.kind).trim_prefix("order_"),"reason":blue_orders.orders.get(event.order,{}).get("reason","")})
	var seen := blue_observation()
	var actions := Orders.available(seen)
	var context := {"match_id":match_id+"/blue","side":"blue","time":time(),"tick":tick,"decision":blue_decision,"trigger":"tick","events":_blue_events.duplicate(true)}
	var choice: Dictionary = blue_provider.decide(seen,actions,context)
	var issued: Array = choice.get("orders",[])
	var executions := []
	for order: Dictionary in issued:
		var done: Dictionary = blue_orders.execute(order,seen,forces,time(),{"production":production,"economy":game.economy,"diplomacy":blue_diplomacy,"mining":mining})
		executions.append(done)
		_record("execution",done.merged({"side":"blue"}))
		if done.status == "rejected": _tally("blue","%s: %s" % [order.get("type",""),done.reason])
	if blue_provider.has_method("report"):
		blue_provider.report(issued,executions)
	_record("decisions",{"side":"blue","context":context,"observation":seen,"available_actions":actions,"options":Orders.option_count(actions),
		"decision":{"orders":issued,"executions":executions},"annotation":choice.get("annotation",""),"provider":choice.get("meta",{})})
	_record("inputs",{"tick":tick,"side":"blue","decision":blue_decision,"orders":issued})
	blue_decision += 1
	_blue_events.clear()
	_blue_builders()

func _record(key: String, row: Dictionary) -> void:
	super(key,row)
	if pilot_recorder != null: pilot_recorder.write(key,row)

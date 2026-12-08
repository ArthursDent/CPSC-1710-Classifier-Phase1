extends "res://campaign/commander/live_commander.gd"

# Two independent external providers in the normal world. The world still steps
# blue's production/economy and combat exactly once; LiveCommander steps red's.
# blue_provider, blue_knowledge, blue_orders and blue_decision live in Match (headless matches use them too).
var blue_request: Dictionary = {}
var blue_last_decision := -100000
var blue_retry_after := 0
var blue_events: Array = []
var blue_ids: Array = []
var blue_annotation := ""

func _init(config: Dictionary) -> void:
	super(config)
	blue_provider = config.get("blue_provider",External.new({"non_blocking":true,"port":8766}))
	blue_provider.match_id = match_id+"/blue"
	provider.match_id = match_id+"/red"
	blue_knowledge.side = "blue"
	blue_orders.faction = "blue"
	blue_ids = forces._units.keys()

func blue_observation() -> Dictionary:
	return observation("blue",blue_knowledge,blue_orders)

func _record(key: String, row: Dictionary) -> void:
	if key in ["decisions","execution"] and not row.has("side"):
		row = row.merged({"side":"red"})
	super._record(key,row)

func advance(delta: float, game) -> void:
	super.advance(delta,game)
	if result != "": return
	_poll_blue(game)
	if "budget limit:" in provider.last_error or "budget limit:" in blue_provider.last_error:
		game.duel_paused = true
		game.notify("Model budget limit reached. Battle paused; no further model requests.")
		return
	for id: String in blue_knowledge.update(forces,time()):
		blue_events.append({"kind":"first_contact","id":id,"time":time()})
	blue_orders.track(forces,time())
	for event: Dictionary in blue_orders.drain_events():
		_record("execution",event.merged({"side":"blue"}))
		blue_events.append({"kind":"order_"+event.status,"order":event.order,"time":event.time})
	for id: String in blue_ids:
		if not forces._units.has(id): blue_events.append({"kind":"unit_lost","id":id,"time":time()})
	blue_ids = forces._units.keys()
	for id: String in blue_orders.queued.keys():
		if not production.buildings.has(id): blue_orders.building_lost(id,time())
	var scheduled := tick-blue_last_decision >= DECISION_TICKS
	var by_event := not blue_events.is_empty() and tick-blue_last_decision >= EVENT_GAP_TICKS
	if blue_request.is_empty() and Time.get_ticks_msec() >= blue_retry_after and (scheduled or by_event):
		var seen := blue_observation()
		var actions := Orders.available(seen,forces)
		var context := {"match_id":match_id+"/blue","side":"blue","time":time(),"tick":tick,"decision":blue_decision,
			"trigger":"tick" if scheduled else "event","events":blue_events.duplicate(true)}
		blue_request = {"observation":seen,"actions":actions,"context":context}
		blue_provider.begin_decision(seen,actions,context)
		blue_last_decision = tick
		blue_events.clear()

func _poll_blue(game) -> void:
	if blue_request.is_empty(): return
	var choice: Dictionary = blue_provider.poll_decision()
	if choice.is_empty(): return
	blue_knowledge.update(forces,time())
	var current := blue_observation()
	var issued: Array = choice.get("orders",[])
	var executions := []
	for order: Dictionary in issued:
		executions.append(blue_orders.execute(order,current,forces,time(),{"production":production,"economy":blue_economy,"diplomacy":blue_diplomacy,"decision_observation":blue_request.observation}))
	blue_provider.report(issued,executions)
	for execution: Dictionary in executions: _record("execution",execution.merged({"side":"blue"}))
	_record("decisions",{"side":"blue","context":blue_request.context,"applied_tick":tick,"observation":blue_request.observation,
		"available_actions":blue_request.actions,"decision":{"orders":issued,"executions":executions},
		"annotation":choice.get("annotation",""),"provider":choice.get("meta",{})})
	_record("inputs",{"tick":tick,"side":"blue","decision":blue_decision,"orders":issued})
	blue_annotation = choice.get("annotation","")
	if choice.get("meta",{}).has("error"):
		game.notify("BLUE: "+blue_annotation)
		blue_retry_after = Time.get_ticks_msec()+10000
	blue_decision += 1
	blue_request.clear()

func poll_pending(game) -> void:
	_poll_external(game)
	_poll_blue(game)

func blue_unit_built(building: String, id: String) -> void:
	blue_orders.unit_built(building,id,time())
	_built.blue += 1
	blue_events.append({"kind":"unit_built","id":id,"time":time()})

func manifest(config: Dictionary) -> Dictionary:
	var data := super.manifest(config)
	data["mode"] = "spectator"
	data["blue"] = blue_provider.describe() if blue_provider != null else config.get("blue_provider").describe()
	data["timing"] = "Independent asynchronous requests; simulation continues. Wall-clock latency can affect play."
	return data

static func provider_state(p) -> Dictionary:
	return {"host":p.host,"port":p.port,"personality":p.personality,"focus":p.focus,"helper":p.helper.duplicate(true),
		"spent":p.spent,"errors":p.errors,"last_error":p.last_error,"results":p._results.duplicate(true)}

func export_live() -> Dictionary:
	var data := super.export_live()
	data["duel"] = {"match_id":match_id,"provider":provider_state(blue_provider),"decision":blue_decision,
		"knowledge":blue_knowledge.export_state(),"orders":blue_orders.export_state(),"events":blue_orders.events.duplicate(true),
		"pending_events":blue_events.duplicate(true),"ids":blue_ids.duplicate(),"last_decision":blue_last_decision,"annotation":blue_annotation}
	return data

func restore_live(data: Dictionary) -> void:
	super.restore_live(data)
	var saved: Dictionary = data.duel
	match_id = saved.match_id
	provider.match_id = match_id+"/red"
	blue_provider.cancel_pending()
	var p: Dictionary = saved.provider
	blue_provider = External.new(p.merged({"non_blocking":true}))
	blue_provider.helper = p.helper.duplicate(true)
	blue_provider.spent = p.spent
	blue_provider.errors = p.errors
	blue_provider.last_error = p.get("last_error","")
	blue_provider._results = p.results.duplicate(true)
	blue_provider.match_id = match_id+"/blue"
	blue_decision = saved.decision
	blue_knowledge.reports = saved.knowledge.reports.duplicate(true)
	blue_knowledge.visible.clear()
	for id: String in saved.knowledge.visible: blue_knowledge.visible[id] = true
	blue_orders.next_id = saved.orders.next_id
	blue_orders.orders = saved.orders.orders.duplicate(true)
	blue_orders.assigned = saved.orders.assigned.duplicate()
	blue_orders.queued = saved.orders.queued.duplicate(true)
	blue_orders.events.assign(saved.events.duplicate(true))
	blue_events = saved.pending_events.duplicate(true)
	blue_ids = saved.ids.duplicate()
	blue_last_decision = saved.last_decision
	blue_annotation = saved.annotation
	blue_request.clear()

func close() -> void:
	if blue_provider != null: blue_provider.cancel_pending()
	blue_request.clear()
	super.close()

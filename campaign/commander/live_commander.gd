extends "res://campaign/commander/match.gd"

# Runs red, and Blue when it has a Blue provider; the normal world owns blue's economy, combat and rendering.
const Scripted = preload("res://campaign/commander/scripted_commander.gd")
const External = preload("res://campaign/commander/external_provider.gd")
const Fuel = preload("res://campaign/fuel.gd")
const Registry = preload("res://world/site_registry.gd")
var red_fuel := Fuel.new()
var _last_outcome := -600
var _last_checkpoint := -600
var _request: Dictionary = {}
var _retry_after := 0
var annotation := "" # The model's last explanation, for the spectator's commander square.
var blue_request: Dictionary = {}
var blue_annotation := ""
var _blue_last_decision := -100000
var _blue_last_look := -100000
var _blue_retry_after := 0
# Dynamic load keeps the research process adapter outside commercial packs.
static func _create_classifier():
	if OS.has_feature("commercial"): return null
	return load("res://campaign/commander/live_classifier.gd").new()

var live_classifier = _create_classifier()
# The live world spreads a scripted decision over several steps, one part each (the observation's parts, then list,
# choose, apply), so the parts' costs do not stack in one frame; headless runs (match.run) decide at once.
# _staged holds red's decision in progress.
var spread := false
var _staged := {}
# Red's economy, production and Fuel step at the world's SITE_HZ with the summed time, on the tick after the world's
# own site step (its site_delta has just reset), so the two sides' site work never shares a tick.
var _red_site_delta := 0.0

func _recording() -> bool:
	return recorder != null

func _decide(trigger: String) -> void:
	if provider is Scripted:
		if not spread: super._decide(trigger)
		elif _staged.is_empty():
			_staged = _decide_begin(trigger)
			_staged["parts"] = _observation_parts()+["actions","pick","apply"]
		return
	if not _request.is_empty() or Time.get_ticks_msec() < _retry_after:
		return
	var seen := observation()
	var actions := Orders.available(seen,forces)
	var context := {"match_id":match_id,"time":time(),"tick":tick,"decision":decision,"trigger":trigger,"events":_pending_events.duplicate(true)}
	_request = {"observation":seen,"actions":actions,"context":context,"state_hash":state_hash() if _recording() else ""}
	if _recording():
		_record("evaluation",{"tick":tick,"decision":decision,"state_hash":_request.state_hash,"world":full_state()})
	provider.begin_decision(seen,actions,context)
	if blue_provider is External: live_classifier.begin("red",_request)
	_last_decision_tick = tick
	_pending_events.clear()

func _poll_external(game) -> void:
	if provider is Scripted or _request.is_empty():
		return
	var choice: Dictionary = provider.poll_decision()
	if choice.is_empty():
		return
	knowledge.update(forces,time())
	var current := observation() # Replies are validated against the world now, not the stale request.
	var issued: Array = choice.get("orders",[])
	if blue_provider is External: live_classifier.complete("red",_request,issued,choice.get("meta",{}).has("error"))
	var executions := []
	for order: Dictionary in issued:
		executions.append(orders.execute(order,current,forces,time(),{"production":red_production,"economy":red_economy,"diplomacy":red_diplomacy,"mining":mining,"decision_observation":_request.observation}))
	provider.report(issued,executions)
	for execution: Dictionary in executions: _record("execution",execution)
	_record("decisions",{"context":_request.context,"applied_tick":tick,"state_hash":_request.state_hash,
		"observation":_request.observation,"available_actions":_request.actions,"decision":{"orders":issued,"executions":executions},
		"annotation":choice.get("annotation",""),"provider":choice.get("meta",{})})
	_record("inputs",{"tick":tick,"side":"red","decision":decision,"orders":issued})
	annotation = choice.get("annotation","")
	if choice.get("meta",{}).has("error"):
		game.notify(choice.annotation+" — existing orders continue")
		_retry_after = Time.get_ticks_msec()+10000
	decision += 1
	_request.clear()

func advance(delta: float, game) -> void:
	if result != "":
		return
	spread = true
	if live_classifier != null: live_classifier.poll()
	_poll_external(game)
	_step_staged()
	_red_turn()
	_red_site_delta += delta
	if game.site_delta == 0.0:
		var elapsed := _red_site_delta
		_red_site_delta = 0.0
		_step_economy(elapsed)
		forces.red_fuel_empty = not red_fuel.step(elapsed,red_production,red_economy,forces.red_vehicle_fuel_seconds)
		forces.red_vehicle_fuel_seconds = 0.0
	tick += maxi(1,roundi(delta*TICKS_PER_SECOND))
	if tick-_last_outcome >= OUTCOME_TICKS:
		_outcome(false)
		_last_outcome = tick
	# Binary checkpoints retain exact drone/production state for reviewing human games.
	# These are separate from the existing deterministic headless input replays.
	if recorder != null and tick-_last_checkpoint >= OUTCOME_TICKS:
		WorldSave.write(WorldSave.snapshot(game),recorder.folder.path_join("checkpoint-%08d.dat" % tick))
		_last_checkpoint = tick
	var ended := _end_result()
	if ended != "" or tick >= time_limit_ticks:
		result = ended if ended != "" else "Time limit — draw"
		_outcome(true)
		game.notify(result+" — use Restart test to play again")
	if blue_provider != null and result == "": _live_blue(game)

# The next part of a spread decision, one per step.
func _step_staged() -> void:
	_red_part()

func _red_part() -> bool:
	if _staged.is_empty(): return false
	var step := _staged
	var part: String = step.parts.pop_front()
	match part:
		"actions":
			_finish_observation(step.seen,"red")
			_fresh_bank(step.seen,red_economy,red_production)
			_decide_actions(step)
		"pick": _decide_pick(step)
		"apply":
			_staged = {}
			_decide_apply(step)
		_: _observe(part,step.seen,"red")
	return true

# Gold and stockpiles move every step (income, repairs): a spread decision lists its actions with the bank as it is
# then, not as it was when the decision started looking.
# Local stores move too (a factory's steel can leave in that one step), so catalogue errors are rechecked as well.
static func _fresh_bank(seen: Dictionary, bank, producer) -> void:
	var economy: Dictionary = seen.own.economy
	if economy.is_empty(): return
	economy.gold = bank.gold
	economy.stockpiles = bank.stockpiles.duplicate()
	var people: int = producer.available_population(bank)
	for entry: Dictionary in economy.get("catalogue",[]):
		var makers: Array = producer.buildings.values().filter(func(b): return entry.product in Data.BUILDINGS[b.kind].products)
		entry.error = catalogue_error(producer,bank,entry.product,people,makers)

func blue_observation() -> Dictionary:
	return observation("blue",blue_knowledge,blue_orders)

# The world steps Blue's economy, production and combat; this gives a Blue commander its sight, order tracking and
# decisions (match._blue_turn's work on the live clock, which advances several ticks a call).
func _live_blue(game) -> void:
	if blue_provider is External:
		_poll_blue(game)
		if "budget limit:" in provider.last_error or "budget limit:" in blue_provider.last_error:
			game.duel_paused = true
			game.notify("Model budget limit reached. Battle paused; no further model requests.")
			return
	if tick-_blue_last_look >= KNOWLEDGE_TICKS:
		# Phase Blue's looks half a period after Red's (match._red_turn looks on multiples of KNOWLEDGE_TICKS), so the
		# two sides' knowledge refreshes (3-5 ms each) never share a step.
		_blue_last_look = tick-posmod(tick-KNOWLEDGE_TICKS/2,KNOWLEDGE_TICKS)
		for id: String in blue_knowledge.update(forces,time()):
			_blue_events.append({"kind":"first_contact","id":id,"time":time()})
	blue_orders.track(forces,time())
	for event: Dictionary in blue_orders.drain_events():
		_record("execution",event.merged({"side":"blue"}))
		_blue_events.append({"kind":"order_"+event.status,"order":event.order,"type":event.type,"time":event.time})
	for id: String in _blue_ids:
		if not forces._units.has(id): _blue_events.append({"kind":"unit_lost","id":id,"time":time()})
	_blue_ids = _red_units("blue").keys()
	for id: String in blue_orders.queued.keys():
		if not production.buildings.has(id):
			blue_orders.building_lost(id,time())
			_blue_events.append({"kind":"building_lost","id":id,"time":time()})
	_blue_builders()
	var scheduled := tick-_blue_last_decision >= DECISION_TICKS
	var by_event := not _blue_events.is_empty() and tick-_blue_last_decision >= EVENT_GAP_TICKS
	if not (scheduled or by_event): return
	if blue_provider is External:
		if not blue_request.is_empty() or Time.get_ticks_msec() < _blue_retry_after or not _prepare_blue(): return
		var seen := blue_observation()
		var actions := Orders.available(seen,forces)
		var context := {"match_id":match_id+"/blue","side":"blue","time":time(),"tick":tick,"decision":blue_decision,
			"trigger":"tick" if scheduled else "event","events":_blue_events.duplicate(true)}
		blue_request = {"observation":seen,"actions":actions,"context":context}
		blue_provider.begin_decision(seen,actions,context)
		live_classifier.begin("blue",blue_request)
		_blue_events.clear()
	else:
		if not _prepare_blue(): return
		_decide_blue()
	_blue_last_decision = tick

# False when Blue has nothing to decide; the fronts start also moves Blue's rally points here.
func _prepare_blue() -> bool:
	return true

func _poll_blue(game) -> void:
	if blue_request.is_empty(): return
	var choice: Dictionary = blue_provider.poll_decision()
	if choice.is_empty(): return
	blue_knowledge.update(forces,time())
	var current := blue_observation()
	var issued: Array = choice.get("orders",[])
	live_classifier.complete("blue",blue_request,issued,choice.get("meta",{}).has("error"))
	var executions := []
	for order: Dictionary in issued:
		executions.append(blue_orders.execute(order,current,forces,time(),{"production":production,"economy":game.economy,"diplomacy":blue_diplomacy,"mining":mining,"decision_observation":blue_request.observation}))
	blue_provider.report(issued,executions)
	for execution: Dictionary in executions: _record("execution",execution.merged({"side":"blue"}))
	_record("decisions",{"side":"blue","context":blue_request.context,"applied_tick":tick,"observation":blue_request.observation,
		"available_actions":blue_request.actions,"decision":{"orders":issued,"executions":executions},
		"annotation":choice.get("annotation",""),"provider":choice.get("meta",{})})
	_record("inputs",{"tick":tick,"side":"blue","decision":blue_decision,"orders":issued})
	blue_annotation = choice.get("annotation","")
	if choice.get("meta",{}).has("error"):
		game.notify("BLUE: "+blue_annotation)
		_blue_retry_after = Time.get_ticks_msec()+10000
	blue_decision += 1
	blue_request.clear()

# A Blue Bulldozer sent to build by an order works through the world's build queue (world.builder_workers).
func _blue_builders() -> void:
	_builders("blue") # Ends finished or lost projects (clears build_project).
	for unit: Dictionary in forces._units.values():
		var project: String = unit.get("build_project","")
		if project != "" and unit.get("build_queue",[]).is_empty():
			unit["build_queue"] = [project]

func poll_pending(game) -> void:
	if live_classifier != null: live_classifier.poll()
	_poll_external(game)
	if blue_provider is External: _poll_blue(game)

# The world reports units its Blue factories finish (world._commander_unit_built).
func blue_unit_built(building: String, id: String) -> void:
	if blue_provider == null: return
	blue_orders.unit_built(building,id,time())
	_built.blue += 1
	_blue_events.append({"kind":"unit_built","id":id,"time":time()})

# The commander test ends on a Construction Center kill; the fronts start overrides this (the world's outpost rule decides).
func _end_result() -> String:
	var blue_alive: bool = production.buildings.values().any(func(b): return b.kind == "construction_center" and b.hp > 0)
	var red_alive: bool = red_production.buildings.values().any(func(b): return b.kind == "construction_center" and b.hp > 0)
	return "Blue victory" if not red_alive else ("Red victory" if not blue_alive else "")

func record_input(event: InputEvent) -> void:
	if event is InputEventMouseButton or event is InputEventKey:
		_record("inputs",{"tick":tick,"time":time(),"side":"blue","ui_event":var_to_str(event)})

static func provider_state(p) -> Dictionary:
	return {"host":p.host,"port":p.port,"personality":p.personality,"focus":p.focus,"mission":p.mission,"rules":p.rules,
		"helper":p.helper.duplicate(true),"spent":p.spent,"errors":p.errors,"last_error":p.last_error,"results":p._results.duplicate(true)}

static func restore_provider(state: Dictionary):
	var p = External.new(state.merged({"non_blocking":true}))
	p.helper = state.helper.duplicate(true)
	p.spent = state.spent
	p.errors = state.errors
	p.last_error = state.last_error
	p._results = state.results.duplicate(true)
	return p

static func restore_knowledge(target, saved: Dictionary) -> void:
	target.reports = saved.reports.duplicate(true)
	target.visible.clear()
	for id: String in saved.visible: target.visible[id] = true
	target.air_seen_at = float(saved.air_seen_at)

static func restore_orders(target, saved: Dictionary, events: Array) -> void:
	target.next_id = saved.next_id
	target.orders = saved.orders.duplicate(true)
	target.assigned = saved.assigned.duplicate()
	target.queued = saved.queued.duplicate(true)
	target.events.assign(events.duplicate(true))

func export_live() -> Dictionary:
	var external: bool = provider is External
	var settings: Dictionary = {"name":provider.personality,"focus":provider.focus} if external else provider.personality.duplicate(true)
	var state: Dictionary = provider_state(provider) if external else {"phase":provider.phase,"scout":provider.scout,
		"wave":provider.wave.duplicate(),"initial":provider._initial_strength,"wave_strength":provider._wave_strength,"wave_target":provider._wave_target}
	var data := {"settings":settings,"external":external,"provider_state":state,
		"tick":tick,"time_limit_ticks":time_limit_ticks,"decision":decision,"result":result,"knowledge":knowledge.export_state(),"orders":orders.export_state(),
		"order_events":orders.events.duplicate(true),"red_vehicle_seconds":forces.red_vehicle_fuel_seconds,
		"red_production":red_production.export_state(),"red_economy":Registry.economy_state(red_economy),
		"red_diplomacy":red_diplomacy.export_state(),"red_fuel":red_fuel.export_state(),"red_fuel_empty":forces.red_fuel_empty,
		"last_decision":_last_decision_tick,"pending_events":_pending_events.duplicate(true),"red_ids":_red_ids.duplicate(),
		"start_counts":_start_counts.duplicate(),"built":_built.duplicate(),"staged":_staged.duplicate(true),"red_site_delta":_red_site_delta}
	if blue_provider is External:
		data["classifier"] = live_classifier.export_state()
		data["duel"] = {"match_id":match_id,"provider":provider_state(blue_provider),"decision":blue_decision,
			"knowledge":blue_knowledge.export_state(),"orders":blue_orders.export_state(),"events":blue_orders.events.duplicate(true),
			"pending_events":_blue_events.duplicate(true),"ids":_blue_ids.duplicate(),"last_decision":_blue_last_decision,
			"last_look":_blue_last_look,"annotation":blue_annotation}
	return data

func restore_live(data: Dictionary) -> void:
	if data.get("external",false):
		provider = restore_provider(data.provider_state)
		provider.match_id = match_id
	else:
		provider = Scripted.new(data.settings)
		provider.phase = data.provider_state.phase
		provider.scout = data.provider_state.scout
		provider.wave = data.provider_state.wave.duplicate()
		provider._initial_strength = data.provider_state.initial
		provider._wave_strength = data.provider_state.wave_strength
		provider._wave_target = str(data.provider_state.get("wave_target",""))
	tick = data.tick
	time_limit_ticks = data.get("time_limit_ticks",1200*TICKS_PER_SECOND)
	decision = data.decision
	result = data.result
	restore_knowledge(knowledge,data.knowledge)
	restore_orders(orders,data.orders,data.get("order_events",[]))
	red_production.import_state(data.red_production)
	# Damage and production must reference the same restored building dictionaries.
	for id: String in red_production.buildings:
		forces._enemies[id] = red_production.buildings[id]
	Registry.restore_economy(red_economy,data.red_economy)
	red_diplomacy.import_state(data.red_diplomacy)
	red_fuel.import_state(data.red_fuel)
	forces.red_fuel_empty = data.red_fuel_empty
	forces.red_vehicle_fuel_seconds = data.get("red_vehicle_seconds",0.0)
	forces.red_drone_economy = red_economy
	_last_decision_tick = data.last_decision
	_next_scheduled_tick = ceili(float(tick)/DECISION_TICKS)*DECISION_TICKS # The save is taken before this tick's turn.
	_pending_events = data.pending_events.duplicate(true)
	_red_ids = data.red_ids.duplicate()
	_start_counts = data.start_counts.duplicate()
	_built = data.built.duplicate()
	_staged = data.staged.duplicate(true)
	_red_site_delta = float(data.red_site_delta)
	_last_outcome = tick
	_last_checkpoint = tick
	if data.has("duel"): _restore_duel(data.duel)
	if data.has("classifier") and live_classifier != null: live_classifier.restore_state(data.classifier)

func _restore_duel(saved: Dictionary) -> void:
	match_id = saved.match_id
	provider.match_id = match_id+"/red"
	if blue_provider != null: blue_provider.cancel_pending()
	blue_provider = restore_provider(saved.provider)
	blue_provider.match_id = match_id+"/blue"
	blue_orders.faction = "blue"
	blue_knowledge.side = "blue"
	blue_decision = saved.decision
	restore_knowledge(blue_knowledge,saved.knowledge)
	restore_orders(blue_orders,saved.orders,saved.events)
	_blue_events = saved.pending_events.duplicate(true)
	_blue_ids = saved.ids.duplicate()
	_blue_last_decision = saved.last_decision
	_blue_last_look = saved.last_look
	blue_annotation = saved.annotation
	blue_request.clear()

func close() -> void:
	if live_classifier != null: live_classifier.close()
	if provider is External: provider.cancel_pending()
	_request.clear()
	if blue_provider is External: blue_provider.cancel_pending()
	blue_request.clear()
	if recorder != null:
		recorder.close()
		recorder = null

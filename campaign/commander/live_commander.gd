extends "res://campaign/commander/match.gd"

# Runs red only; the normal world owns blue, combat and rendering.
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

func _recording() -> bool:
	return recorder != null

func _decide(trigger: String) -> void:
	if provider is Scripted:
		super._decide(trigger)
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
	var executions := []
	for order: Dictionary in issued:
		executions.append(orders.execute(order,current,forces,time(),{"production":red_production,"economy":red_economy,"diplomacy":red_diplomacy,"decision_observation":_request.observation}))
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
	_poll_external(game)
	_red_turn()
	_step_economy(delta)
	forces.red_fuel_empty = not red_fuel.step(delta,red_production,red_economy,forces.red_vehicle_fuel_seconds)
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

# The commander test ends on a Construction Center kill; the fronts start overrides this (the world's outpost rule decides).
func _end_result() -> String:
	var blue_alive: bool = production.buildings.values().any(func(b): return b.kind == "construction_center" and b.hp > 0)
	var red_alive: bool = red_production.buildings.values().any(func(b): return b.kind == "construction_center" and b.hp > 0)
	return "Blue victory" if not red_alive else ("Red victory" if not blue_alive else "")

func record_input(event: InputEvent) -> void:
	if event is InputEventMouseButton or event is InputEventKey:
		_record("inputs",{"tick":tick,"time":time(),"side":"blue","ui_event":var_to_str(event)})

func export_live() -> Dictionary:
	var external: bool = provider is External
	var settings: Dictionary = {"name":provider.personality,"focus":provider.focus} if external else provider.personality.duplicate(true)
	var provider_state: Dictionary = {"helper":provider.helper.duplicate(true),"spent":provider.spent,"errors":provider.errors,"results":provider._results.duplicate(true),"host":provider.host,"port":provider.port} if external else {"phase":provider.phase,"scout":provider.scout,
		"wave":provider.wave.duplicate(),"initial":provider._initial_strength,"wave_strength":provider._wave_strength,"wave_target":provider._wave_target}
	return {"settings":settings,"external":external,"provider_state":provider_state,
		"tick":tick,"time_limit_ticks":time_limit_ticks,"decision":decision,"result":result,"knowledge":knowledge.export_state(),"orders":orders.export_state(),
		"order_events":orders.events.duplicate(true),"red_vehicle_seconds":forces.red_vehicle_fuel_seconds,
		"red_production":red_production.export_state(),"red_economy":Registry.economy_state(red_economy),
		"red_diplomacy":red_diplomacy.export_state(),"red_fuel":red_fuel.export_state(),"red_fuel_empty":forces.red_fuel_empty,
		"last_decision":_last_decision_tick,"pending_events":_pending_events.duplicate(true),"red_ids":_red_ids.duplicate(),
		"start_counts":_start_counts.duplicate(),"built":_built.duplicate()}

func restore_live(data: Dictionary) -> void:
	if data.get("external",false):
		provider = External.new({"personality":data.settings.name,"focus":data.settings.focus,"non_blocking":true,
			"host":data.provider_state.host,"port":data.provider_state.port})
		provider.helper = data.provider_state.helper.duplicate(true)
		provider.spent = data.provider_state.spent
		provider.errors = data.provider_state.errors
		provider._results = data.provider_state.results.duplicate(true)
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
	knowledge.reports = data.knowledge.reports.duplicate(true)
	knowledge.visible.clear()
	for id: String in data.knowledge.visible: knowledge.visible[id] = true
	orders.next_id = data.orders.next_id
	orders.orders = data.orders.orders.duplicate(true)
	orders.assigned = data.orders.assigned.duplicate()
	orders.queued = data.orders.queued.duplicate(true)
	orders.events.assign(data.get("order_events",[]).duplicate(true))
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
	_last_outcome = tick
	_last_checkpoint = tick

func close() -> void:
	if provider is External: provider.cancel_pending()
	_request.clear()
	if recorder != null:
		recorder.close()
		recorder = null

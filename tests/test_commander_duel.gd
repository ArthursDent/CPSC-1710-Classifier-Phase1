extends SceneTree

const Save = preload("res://world/world_save.gd")
const World = preload("res://shared/world.gd")
var failures := 0
var helpers: Array[int] = []
var game

class ClassifierProbe extends "res://campaign/commander/live_classifier.gd":
	var submitted := []
	func start() -> void:
		ready = true
	func _submit(side: String, kind: String, decision: int, body: Dictionary) -> void:
		submitted.append({"side":side,"kind":kind,"decision":decision,"body":body.duplicate(true)})

func classifier_checks() -> void:
	var probe := ClassifierProbe.new()
	for i in 24:
		var request := {"context":{"time":i*10.0,"decision":i,"match_id":"secret"},"actions":{},"observation":{"home":Vector2.ZERO},"provider":{"model":"secret"}}
		probe.begin("red",request)
		probe.complete("red",request,[],false)
		if i < 23: check(probe.submitted.is_empty(),"No identification before two complete windows")
	check(probe.submitted.size() == 1 and probe.submitted[0].kind == "classify","Identification starts after 24 successful decisions")
	check(probe.sides.blue.history.is_empty(),"Classifier histories are isolated by side")
	check(not "secret" in JSON.stringify(probe.submitted),"Inference receives no provider or match identity")
	var request := {"context":{"time":240.0,"decision":24},"actions":{},"observation":{}}
	probe.apply_response({"side":"red","kind":"classify","decision":23},{"windows":["openai/gpt-oss-20b","z-ai/glm-5.3-flash"],"identity":"openai/gpt-oss-20b","confidence":0.99})
	check(probe.sides.red.identity == "" and probe.sides.red.windows.size() == 2,"Disagreeing windows cannot identify, even with a high averaged score")
	var submitted: int = probe.submitted.size()
	probe.begin("red",request)
	check(probe.submitted.size() == submitted,"Disagreement blocks decision prediction")
	probe.complete("red",request,[],false)
	probe.apply_response({"side":"red","kind":"classify","decision":24},{"windows":["openai/gpt-oss-20b","openai/gpt-oss-20b"],"confidence":0.75})
	check(probe.sides.red.identity == "openai/gpt-oss-20b","Two agreeing windows identify the commander")
	request.context.decision = 25
	request.context.time = 250.0
	probe.begin("red",request)
	check(probe.submitted.back().kind == "predict" and probe.submitted.back().body.identity == probe.sides.red.identity,"Predictor uses inferred identity")
	probe.sides.red.predicted = 25
	probe.sides.red.prediction = ["hold","build_unit"]
	probe.sides.red.displayed = true
	probe.complete("red",request,[{"type":"build_unit"},{"type":"hold"},{"type":"hold"}],false)
	check(probe.sides.red.correct and probe.sides.red.scored == 1,"Exact order-type set scores correctly, independent of order/count")
	request.context.decision = 26
	request.context.time = 260.0
	probe.begin("red",request)
	probe.sides.red.predicted = 26
	probe.sides.red.prediction = []
	probe.complete("red",request,[],false)
	check(probe.sides.red.scored == 1 and not probe.sides.red.correct,"Undisplayed prediction remains unscored")
	# A later disagreement cancels both a displayed prediction and a pending worker reply.
	probe.sides.red.active = 27
	probe.sides.red.predicted = 27
	probe.sides.red.displayed = true
	probe.sides.red.correct = true
	probe.apply_response({"side":"red","kind":"classify","decision":26},{"windows":["openai/gpt-oss-20b","z-ai/glm-5.3-flash"],"confidence":0.9})
	probe.apply_response({"side":"red","kind":"predict","decision":27,"identity":"openai/gpt-oss-20b"},{"orders":["hold"]})
	check(probe.sides.red.identity == "" and probe.sides.red.predicted == -1 and not probe.sides.red.displayed and not probe.sides.red.correct,"Lost agreement invalidates displayed and late predictions")
	var disagreement := probe.export_state()
	probe.restore_state(disagreement)
	check(probe.sides.red.identity == "" and probe.sides.red.windows[0] != probe.sides.red.windows[1],"Save/load preserves disagreement without enabling prediction")
	var gap := ClassifierProbe.new()
	gap.restore_state(disagreement)
	gap.sides.red.identity = "openai/gpt-oss-20b"
	gap.begin("red",{"context":{"time":280.0,"decision":28},"actions":{},"observation":{}})
	check(gap.sides.red.history.is_empty() and gap.sides.red.identity == "" and gap.submitted.is_empty(),"Missing decisions invalidate agreement before predicting")
	request.context.decision = 27
	probe.complete("red",request,[],true)
	check(probe.sides.red.history.is_empty() and probe.sides.red.scored == 1,"Failed request breaks history without a false score")
	probe.sides.red.identity = "openai/gpt-oss-20b"
	probe.sides.red.windows = ["openai/gpt-oss-20b","openai/gpt-oss-20b"]
	var saved := probe.export_state()
	probe.restore_state(saved)
	check(probe.sides.red.identity == "openai/gpt-oss-20b" and probe.sides.red.active == -1 and probe.sides.red.predicted == -1,"Restore retains identification and cancels pending predictions")

func check(ok: bool, label: String) -> void:
	if not ok:
		failures += 1
		printerr("FAIL: "+label)

func _initialize() -> void:
	call_deferred("run")

func run() -> void:
	classifier_checks()
	for port: int in [8811,8812]:
		var pid := OS.create_process("py",[ProjectSettings.globalize_path("res://tools/commander_helper/helper.py"),"--port",str(port),"--backend","mock","--mock-delay","0.2","--mock-name","test-%d" % port])
		helpers.append(pid)
		check(pid > 0,"Mock helper starts")
	await create_timer(1.0).timeout
	game = load(ProjectSettings.get_setting("application/run/main_scene")).instantiate()
	root.add_child(game)
	current_scene = game
	game.set_physics_process(false)
	await process_frame
	game.start_model_duel({"port":8811,"blue_port":8812},false)
	var c = game.commander
	check(game.spectator_mode and c.blue_provider != c.provider,"Normal world starts independent external commanders")
	check(c.provider.match_id != c.blue_provider.match_id,"Separate faction memory identities")
	c.knowledge.update(game.forces,0)
	c.blue_knowledge.update(game.forces,0)
	var red: Dictionary = c.observation()
	var blue: Dictionary = c.blue_observation()
	check(red.side == "red" and blue.side == "blue" and blue.home != red.home,"Faction observations have own home and opposing objective")
	check(red.own.units.all(func(u): return game.forces._enemies.has(u.id)) and blue.own.units.all(func(u): return game.forces._units.has(u.id)),"Each commander owns only its faction's units")
	var hidden: String = game.forces.add_enemy_product("infantry",Vector2(880,800))
	c.blue_knowledge.update(game.forces,0)
	game._sync_units(0)
	check(not c.blue_knowledge.reports.has(hidden) and game.enemy_nodes[hidden].symbol.visible,"Spectator sees hidden enemy without leaking it into blue knowledge")
	var blue_id: String = blue.own.units.filter(func(u): return u.role == "combat")[0].id
	var rejected: Dictionary = c.orders.execute({"type":"hold","units":[blue_id]},red,game.forces,0)
	check(rejected.status == "rejected","Red cannot order a blue unit")
	var move: Dictionary = c.blue_orders.execute({"type":"scout_area","units":[blue_id],"target":"enemy_base"},blue,game.forces,0)
	check(move.status == "accepted" and game.forces._units[blue_id].destination != null,"Blue uses the same structured movement orders")
	var before: Vector2 = game.forces._units[blue_id].position
	var waiting_movement := false
	var deadline := Time.get_ticks_msec()+20000
	while (c.decision < 6 or c.blue_decision < 6 or c._built.blue < 1 or c._built.red < 1) and Time.get_ticks_msec() < deadline:
		game._physics_process(0.5)
		if not c.blue_request.is_empty() and game.forces._units.has(blue_id) and game.forces._units[blue_id].position.distance_to(before) > 1:
			waiting_movement = true
		await process_frame
	check(c.decision >= 6 and c.blue_decision >= 6 and c.provider.errors == 0 and c.blue_provider.errors == 0,"Both delayed helpers complete repeated decisions without errors")
	check(waiting_movement,"Simulation moves units while both models think")
	check(c._built.blue > 0 and c._built.red > 0,"Both economies execute model production through normal world tick")
	check(c.orders.orders.values().any(func(o): return o.type == "attack_objective") and c.blue_orders.orders.values().any(func(o): return o.type == "attack_objective"),"Both external mocks execute attacks")
	check(c.provider.spent == 0 and c.blue_provider.spent == 0,"No paid calls")
	game._refresh()
	for side: String in ["blue","red"]:
		check(game.commander_cards.cards[side].text.text.begins_with("Waiting for identification") and not game.commander_cards.cards[side].prediction.visible,"Normal %s HUD waits for two complete windows" % side)
	if "render" in OS.get_cmdline_user_args():
		await process_frame
		await RenderingServer.frame_post_draw
		root.get_texture().get_image().save_png("res://outputs/live-classifier-waiting.png")
	# Seed prior behaviour to exercise real inference through the next normal world replies,
	# without making this suite play a multi-minute 24-decision match.
	for side: String in ["blue","red"]:
		var next_decision: int = c.decision if side == "red" else c.blue_decision
		var obs: Dictionary = c.observation() if side == "red" else c.blue_observation()
		for i in 23:
			var prior := {"observation":obs,"actions":c.Orders.available(obs,game.forces),
				"context":{"time":c.time()-(23-i)*10.0,"decision":next_decision-23+i}}
			c.live_classifier.sides[side].history.append(c.live_classifier.sample(prior,[]))
	deadline = Time.get_ticks_msec()+12000
	while Time.get_ticks_msec() < deadline and (c.live_classifier.sides.red.scored == 0 or c.live_classifier.sides.blue.scored == 0):
		# Make the next ordinary scheduled turn due; don't spend the suite simulating its wait.
		if c._request.is_empty(): c._last_decision_tick = c.tick-c.DECISION_TICKS
		if c.blue_request.is_empty(): c._blue_last_decision = c.tick-c.DECISION_TICKS
		game._physics_process(0.05)
		game._refresh()
		await process_frame
	for side: String in ["blue","red"]:
		var state: Dictionary = c.live_classifier.sides[side]
		check(state.identity != "" and state.error == "" and c.live_classifier.startup_error == "","Real network classifies %s through the normal world entry point: %s %s" % [side,state.error,c.live_classifier.startup_error])
		check(state.scored > 0,"Real %s prediction is displayed before a normal helper reply" % side)
	# The opening scout may have been killed during the actual attacks.
	blue_id = game.forces._units.keys()[0]
	game._refresh()
	check(not "test-8811" in game.commander_label.text and not "test-8812" in game.commander_label.text,"HUD hides actual helper identities")
	for side: String in ["blue","red"]:
		var card: Dictionary = game.commander_cards.cards[side]
		check(card.panel.size == Vector2(130,130),"The %s commander square is 130x130" % side)
		check(game.commander_cards.visible and side.to_upper() in card.title.text and card.text.text.begins_with("Predicted identity:"),"The %s commander square shows inferred identity" % side)
		check(card.prediction.visible,"Prediction box appears after identification")
	var classifier_state: Dictionary = c.live_classifier.sides.red
	classifier_state.identity = "openai/gpt-oss-20b"
	classifier_state.windows = ["openai/gpt-oss-20b","openai/gpt-oss-20b"]
	classifier_state.confidence = 0.75
	classifier_state.active = 999
	classifier_state.predicted = 999
	classifier_state.prediction = ["hold"]
	classifier_state.message = "Next: hold"
	game._refresh()
	check(classifier_state.displayed and game.commander_cards.cards.red.prediction.visible and "gpt-oss-20b" in game.commander_cards.cards.red.text.text,"Normal HUD publishes inferred identity and marks prediction displayed")
	check("Both may be wrong." in game.commander_cards.cards.red.text.text,"Agreement display acknowledges shared mistakes")
	var disagreed: Dictionary = classifier_state.duplicate(true)
	disagreed.identity = ""
	disagreed.windows = ["openai/gpt-oss-20b","z-ai/glm-5.3-flash"]
	disagreed.predicted = -1
	game.commander_cards.show_classifier("red",disagreed,"")
	check("Windows disagree" in game.commander_cards.cards.red.text.text and not game.commander_cards.cards.red.prediction.visible,"Disagreement HUD pauses and hides prediction")
	if "render" in OS.get_cmdline_user_args():
		await process_frame
		await RenderingServer.frame_post_draw
		root.get_texture().get_image().save_png("res://outputs/live-classifier-disagreement.png")
	classifier_state.scored += 1
	classifier_state.correct = true
	classifier_state.message = "Correct: hold"
	game._refresh()
	check(game.commander_cards.cards.red.flash != null,"Correct prediction starts a green flash through normal HUD")
	if "render" in OS.get_cmdline_user_args():
		await process_frame
		await RenderingServer.frame_post_draw
		root.get_texture().get_image().save_png("res://outputs/live-classifier-correct.png")
	game.duel_pause.pressed.emit()
	var paused_tick: int = c.tick
	var paused_position: Vector2 = game.forces._units[blue_id].position
	game._physics_process(1)
	check(c.tick == paused_tick and game.forces._units[blue_id].position == paused_position,"Pause freezes battle")
	var click := InputEventMouseButton.new()
	click.button_index = MOUSE_BUTTON_RIGHT
	click.pressed = true
	click.position = Vector2(500,400)
	game.selected_id = blue_id
	var destination: Variant = game.forces._units[blue_id].destination
	game._unhandled_input(click)
	check(game.forces._units[blue_id].destination == destination and not game.begin_order("move"),"Spectator input cannot command either army")
	game.selected_id = ""
	game.select_unit(blue_id)
	check(game.selected_id == "" and game.cycle_bulldozer() == "" and game.production_view.mode() == "","Spectator cannot select through army HUD shortcuts")
	game.duel_rate.item_selected.emit(2)
	var state := Save.snapshot(game)
	var red_decisions: int = c.decision
	var blue_decisions: int = c.blue_decision
	check(Save.restore(game,state) == "","Duel saves and restores")
	c = game.commander
	check(game.spectator_mode and game.duel_paused and game.duel_speed == 2 and c.decision == red_decisions and c.blue_decision == blue_decisions,"Save retains both commanders and spectator controls")
	check(c.provider.port == 8811 and c.blue_provider.port == 8812 and c.blue_orders.faction == "blue" and c.blue_knowledge.side == "blue","Save retains endpoints and faction ownership")
	check(c.live_classifier.sides.red.identity == "openai/gpt-oss-20b" and c.live_classifier.sides.red.active == -1 and c.live_classifier.sides.red.predicted == -1,"World save retains classifier history/identity and discards pending inference")
	check(c.production == game.production_view.production and c.blue_economy == game.economy,"Restored blue controller shares world economy")
	game.duel_pause.pressed.emit()
	var tick_before: int = c.tick
	game._physics_process(0.5)
	check(c.tick-tick_before == 60,"2x advances exactly twice the simulation time")
	if "render" in OS.get_cmdline_user_args():
		game.duel_paused = true
		game.focus = World.to_metres(Vector2(550,315))
		game.altitude = 2800
		game._update_camera()
		game._sync_units(0)
		for i in 5: await process_frame
		await RenderingServer.frame_post_draw
		root.get_texture().get_image().save_png("res://outputs/live-classifier-identified.png")
	game.duel_paused = false
	for b: Dictionary in c.red_production.buildings.values():
		if b.kind == "construction_center": b.hp = 0
	game._physics_process(0.5)
	check(c.result == "Blue victory","Construction Center destruction ends duel")
	game.commander_button.pressed.emit()
	check(game.spectator_mode and game.commander.tick == 0 and game.commander.blue_decision == 0 and game.commander.blue_provider.port == 8812,"Restart preserves duel mode and helper endpoints")
	check(game.commander.live_classifier.sides.red.identity == "" and game.commander.live_classifier.sides.red.history.is_empty(),"Restart clears previous match inference")
	print("DUEL: red=",red_decisions," blue=",blue_decisions," gold=",game.economy.gold)
	game.free()
	current_scene = null
	for pid: int in helpers:
		if pid > 0 and OS.is_process_running(pid): OS.kill(pid)
	await process_frame
	if failures == 0: print("PASS: two external mock commanders, isolated knowledge/orders, concurrent decisions, both economies/attacks, spectator controls, save/load, victory and restart; zero paid calls")
	quit(0 if failures == 0 else 1)

extends SceneTree

const Save = preload("res://world/world_save.gd")
const World = preload("res://shared/world.gd")
var failures := 0
var helpers: Array[int] = []
var game

func check(ok: bool, label: String) -> void:
	if not ok:
		failures += 1
		printerr("FAIL: "+label)

func _initialize() -> void:
	call_deferred("run")

func run() -> void:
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
	while (c.decision < 7 or c.blue_decision < 7 or c._built.blue < 1 or c._built.red < 1) and Time.get_ticks_msec() < deadline:
		game._physics_process(0.5)
		if not c.blue_request.is_empty() and game.forces._units.has(blue_id) and game.forces._units[blue_id].position.distance_to(before) > 1:
			waiting_movement = true
		await process_frame
	check(c.decision >= 7 and c.blue_decision >= 7 and c.provider.errors == 0 and c.blue_provider.errors == 0,"Both delayed helpers complete repeated decisions without errors")
	check(waiting_movement,"Simulation moves units while both models think")
	check(c._built.blue > 0 and c._built.red > 0,"Both economies execute model production through normal world tick")
	check(c.orders.orders.values().any(func(o): return o.type == "attack_objective") and c.blue_orders.orders.values().any(func(o): return o.type == "attack_objective"),"Both external mocks execute attacks")
	check(c.provider.spent == 0 and c.blue_provider.spent == 0,"No paid calls")
	# The opening scout may have been killed during the actual attacks.
	blue_id = game.forces._units.keys()[0]
	game._refresh()
	check("test-8811" in game.commander_label.text and "test-8812" in game.commander_label.text,"HUD identifies both actual helper models")
	for side: String in ["blue","red"]:
		var card: Dictionary = game.commander_cards.cards[side]
		check(card.panel.size == Vector2(130,130),"The %s commander square is 130x130" % side)
		check(game.commander_cards.visible and side.to_upper() in card.title.text and card.text.text.begins_with("Decision: mock"),"The %s commander square shows its model's latest decision: %s" % [side,card.text.text])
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
		root.get_texture().get_image().save_png("res://planning/media/world-model-duel.png")
	game.duel_paused = false
	for b: Dictionary in c.red_production.buildings.values():
		if b.kind == "construction_center": b.hp = 0
	game._physics_process(0.5)
	check(c.result == "Blue victory","Construction Center destruction ends duel")
	game.commander_button.pressed.emit()
	check(game.spectator_mode and game.commander.tick == 0 and game.commander.blue_decision == 0 and game.commander.blue_provider.port == 8812,"Restart preserves duel mode and helper endpoints")
	print("DUEL: red=",red_decisions," blue=",blue_decisions," gold=",game.economy.gold)
	game.free()
	current_scene = null
	for pid: int in helpers:
		if pid > 0 and OS.is_process_running(pid): OS.kill(pid)
	await process_frame
	if failures == 0: print("PASS: two external mock commanders, isolated knowledge/orders, concurrent decisions, both economies/attacks, spectator controls, save/load, victory and restart; zero paid calls")
	quit(0 if failures == 0 else 1)

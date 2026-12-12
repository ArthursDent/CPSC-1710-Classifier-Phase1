extends SceneTree

# Version 1 step 1 (planning/M1.md): a scripted Blue commander on the fronts start, the mirror of the Red one, so
# fronts batches run commander against commander. Acceptance: --red=balanced --blue=balanced starts both; Blue aims at
# Red's outposts and stages behind its own; Blue's hub queues units that rally forward; Blue's orders name "outpost:red_"
# targets; within five minutes the two sides fight (both lose units) or an outpost changes hands; a save in mid-game
# reloads with the Blue commander still deciding.
const Save = preload("res://world/world_save.gd")
const STEP := 0.05
var failures := 0
var game

func check(ok: bool, message: String) -> void:
	if not ok:
		failures += 1
		printerr("FAIL: "+message)

func _initialize() -> void:
	call_deferred("_run")

func run(seconds: float, done: Callable) -> float:
	var t := 0.0
	while t < seconds and not done.call():
		game._physics_process(STEP)
		t += STEP
	return t

func combat(roster: Dictionary) -> Array:
	return roster.values().filter(func(u): return not u.get("structure",false) and not (u.get("miner",false) or u.get("builder",false)
		or u.kind in ["delivery_truck","cargo_truck"]) and not u.get("aircraft",false)).map(func(u): return u.id)

func _run() -> void:
	create_timer(900.0).timeout.connect(func(): printerr("FAIL: timed out"); quit(2))
	game = load(ProjectSettings.get_setting("application/run/main_scene")).instantiate()
	game.map_options = {"site":"blue_north","template":"fronts","red":"balanced","blue":"balanced"}
	root.add_child(game)
	current_scene = game
	game.set_physics_process(false)
	game.set_process(false)
	await process_frame
	game.auto_haul = false
	var commander = game.commander
	check(commander != null and commander.fronts_name == "balanced" and commander.blue_name == "balanced","--red=balanced --blue=balanced starts both commanders")
	if commander == null or commander.blue_provider == null:
		print("FAILED test_fronts_blue_commander (%d)" % failures)
		quit(1)
		return
	var seen: Dictionary = commander.blue_observation()
	# Normal observation entry point: public ownership, own timer, no opposing timer.
	game.registry.outposts.red_north.progress = 12.5
	game.registry.outposts.blue_north.progress = 8.0
	for side: String in ["blue","red"]:
		var observed: Dictionary = commander.observation(side)
		check(observed.outposts.size() == 4,"Both sides receive all public outpost owners")
		for point: Dictionary in observed.outposts:
			var raw: Dictionary = game.registry.outposts[point.id.trim_prefix("outpost:")]
			check(point.owner == raw.owner and point.position == raw.position,"Public outpost facts match the world")
			check(point.has("own_capture_seconds") == (point.owner != side),"Enemy capture progress is withheld")
			if point.owner != side:
				check(is_equal_approx(point.own_capture_seconds,raw.progress),"Own capture progress is preserved")
	game.registry.outposts.red_north.progress = 0.0
	game.registry.outposts.blue_north.progress = 0.0
	check(seen.side == "blue" and seen.objectives.size() == 2 and seen.objectives[0].id == "outpost:red_north",
		"Blue aims at Red's outposts, north first: %s" % [seen.objectives.map(func(o): return o.id)])
	check(seen.home.distance_to(game.registry.outposts.blue_north.position) < 60.0,"Blue stages behind its north outpost")
	check(seen.own.economy.buildings.any(func(b): return b.kind == "barracks") and not seen.own.economy.structures.is_empty(),
		"Blue sees its hub factories and the structures its Bulldozer may build")
	check(seen.own.units.all(func(u): return game.forces._units.has(u.id)),"Blue's own units are the world's Blue units")
	var red_start: Array = combat(commander._red_units())
	var blue_start: Array = combat(game.forces._units)
	var used := run(300.0,func(): return ["blue_north","blue_south","red_north","red_south"].any(func(s): return game.registry.outposts[s].owner != s.get_slice("_",0)) \
		or (red_start.any(func(id): return not game.forces._enemies.has(id)) and blue_start.any(func(id): return not game.forces._units.has(id))))
	var red_lost: int = red_start.filter(func(id): return not game.forces._enemies.has(id)).size()
	var blue_lost: int = blue_start.filter(func(id): return not game.forces._units.has(id)).size()
	var flipped: Array = ["blue_north","blue_south","red_north","red_south"].filter(func(s): return game.registry.outposts[s].owner != s.get_slice("_",0))
	print("After %d s: Red lost %d of %d, Blue lost %d of %d, outposts changed: %s; Blue decisions %d, built %d" % [roundi(used),red_lost,red_start.size(),blue_lost,blue_start.size(),flipped,commander.blue_decision,commander._built.blue])
	check((red_lost > 0 and blue_lost > 0) or not flipped.is_empty(),"The two commanders fight within five minutes")
	var targets: Array = commander.blue_orders.orders.values().map(func(o): return str(o.get("target","")))
	check(targets.any(func(t): return t.begins_with("outpost:red_")),"Blue's orders name Red outposts: %s" % [targets])
	var hub = game.registry.records.blue_hub.production
	check(commander._built.blue > 0 or hub.buildings.values().any(func(b): return not b.queue.is_empty()),"Blue's hub produced or queued units")
	check(hub.buildings.values().filter(func(b): return b.kind == "barracks").all(func(b): return b.rally_set and b.rally.distance_to(commander.staging("blue")) < 1.0),
		"Blue's Barracks rallies to its staging point")
	# Save and load in mid-game: the Blue commander, its orders and its plan come back.
	var path := OS.get_user_data_dir().path_join("test_fronts_blue_commander.dat")
	var orders_before: int = commander.blue_orders.orders.size()
	var phase_before: String = commander.blue_provider.phase
	check(Save.save(game,path),"Commander-against-commander game saves")
	var error := Save.load_into(game,path)
	check(error == "","...and loads: %s" % error)
	var loaded = game.commander
	check(loaded != null and loaded != commander and loaded.blue_name == "balanced" and loaded.blue_provider != null,"The Blue commander comes back")
	if loaded != null and loaded.blue_provider != null:
		check(loaded.blue_orders.orders.size() == orders_before and loaded.blue_provider.phase == phase_before and loaded.blue_orders.faction == "blue",
			"...with its orders and plan")
		var decisions: int = loaded.blue_decision
		run(30.0,func(): return false)
		check(loaded.blue_decision > decisions,"The reloaded Blue commander keeps deciding")
	# A model duel on fronts keeps Blue, the mission, the rules and watch mode. No simulation step, so no requests.
	game.start_fronts_duel({"red_port":8821,"blue_port":8822,"brief":"Hold the line"})
	var duel = game.commander
	duel.blue_decision = 3
	duel.blue_annotation = "waiting"
	duel.live_classifier.sides.blue.identity = "openai/gpt-oss-20b"
	duel.live_classifier.sides.blue.confidence = 0.8
	game._refresh()
	check("gpt-oss-20b" in game.commander_cards.cards.blue.text.text and game.commander_cards.cards.blue.prediction.visible,"Fronts duel uses inferred identity and live prediction card")
	check(not game.save_button.visible and not game.fog_button.visible and not game.duel_button.visible and not game.hud.get_node("StockPanel").visible \
		and game.duel_pause.visible and game.title_label.text == "SPECTATOR","Fronts spectator hides player and development controls")
	game.altitude = game.MODEL_CUTOFF+500.0
	game._sync_units(0.0)
	game._update_camera()
	var red_view: Dictionary = game.enemy_nodes.values()[0]
	var blue_view: Dictionary = game.unit_nodes.values()[0]
	check(red_view.symbol.visible and red_view.symbol.text == "▮" and blue_view.symbol.visible and blue_view.symbol.text == "▮",
		"Above the model cutoff each spectated unit keeps a compact marker")
	game.altitude = game.MODEL_CUTOFF-500.0
	game._update_camera()
	var rifle: String = game.unit_nodes.keys().filter(func(id): return game.forces._units.get(id,{}).get("kind","") == "rifle")[0]
	check(red_view.symbol.visible and game.unit_nodes[rifle].symbol.text == "✕","Between GLYPH_MIN and the cutoff each spectated unit shows its role glyph")
	game.altitude = game.GLYPH_MIN-50.0
	game._update_camera()
	check(not red_view.symbol.visible and not blue_view.symbol.visible,"Close in, spectated models carry no labels")
	check(Save.save(game,path),"Fronts model duel saves")
	game.spectator_mode = false
	error = Save.load_into(game,path)
	loaded = game.commander
	check(error == "" and game.spectator_mode and loaded.blue_provider != null,"...and loads in watch mode: %s" % error)
	if error == "" and loaded.blue_provider != null:
		for pair: Array in [[loaded.provider,8821,"/red"],[loaded.blue_provider,8822,"/blue"]]:
			check(pair[0].port == pair[1] and pair[0].mission == "Hold the line" and "outposts" in pair[0].rules and pair[0].match_id == "fronts"+pair[2],
				"Helper %s keeps its port, mission, rules and identity" % pair[2])
		check(loaded.blue_decision == 3 and loaded.blue_annotation == "waiting" and loaded.blue_orders.faction == "blue" and loaded.blue_knowledge.side == "blue",
			"Blue keeps its decision count and side")
		check(loaded.live_classifier.sides.blue.identity == "openai/gpt-oss-20b" and loaded.live_classifier.sides.blue.predicted == -1,
			"Fronts duel restores classifier identity without a pending prediction")
	DirAccess.remove_absolute(path)
	print("PASS test_fronts_blue_commander" if failures == 0 else "FAILED test_fronts_blue_commander (%d)" % failures)
	quit(0 if failures == 0 else 1)

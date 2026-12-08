extends SceneTree

# Project 1 slice 3c (planning/three-projects.md, user 2026-11-28): an iron deposit at each hub, mirrored, so either side
# can build the Iron Mine, Steel Mill and Helo Factory chain; the air Red commander builds it and fields aircraft.
# Acceptance: both hubs have a free iron deposit and Blue's hub may place an Iron Mine on it; with --red=air, Red's
# Bulldozer builds an Iron Mine on Red's hub deposit, a Steel Mill and a Helo Factory, and an Apache leaves the factory.
const Map = preload("res://shared/two_site_map.gd")
const STEP := 0.05
const LIMIT := 900.0 # Simulated seconds for the whole chain and the first Apache.
var failures := 0
var game

func check(ok: bool, message: String) -> void:
	if not ok:
		failures += 1
		printerr("FAIL: "+message)

func _initialize() -> void:
	call_deferred("_run")

func _run() -> void:
	create_timer(900.0).timeout.connect(func(): printerr("FAIL: timed out"); quit(2))
	game = load(ProjectSettings.get_setting("application/run/main_scene")).instantiate()
	game.map_options = {"site":"blue_north","template":"fronts","red":"air"}
	root.add_child(game)
	current_scene = game
	game.set_physics_process(false)
	game.set_process(false)
	await process_frame
	game.auto_haul = false
	# The map: a free iron deposit at each hub, mirrored about the map's middle.
	var blue: Dictionary = game.mining.deposit_by_id("blue_hub:IRON")
	var red: Dictionary = game.mining.deposit_by_id("red_hub:IRON")
	check(not blue.is_empty() and not red.is_empty(),"Each hub has an iron deposit")
	if blue.is_empty() or red.is_empty():
		quit(1)
		return
	check(blue.resource == "iron" and blue.owner == "" and red.owner == "","Both are free iron")
	check(is_equal_approx(blue.position.x+red.position.x,Map.hub_anchor("blue").x+Map.hub_anchor("red").x) and is_equal_approx(blue.position.y,red.position.y),"They mirror each other")
	var hub_production = game.registry.records.blue_hub.production
	var error: String = hub_production.placement_error("iron_mine",blue.position+Vector2(12,0),game.mining) # Beside the ore, not on it.
	check(error == "","Blue's hub may place an Iron Mine on its deposit: %s" % error)
	# Red's air commander builds the chain on its own deposit and fields an Apache.
	check(game.commander != null and game.commander.fronts_name == "air","--red=air starts the air commander")
	if game.commander == null:
		quit(1)
		return
	var commander = game.commander
	commander.red_economy.population = 100000.0 # Commander behaviour only, as test_commander_air.
	commander.red_economy.working_age = 100000.0
	# Against Blue's idle starting armies any pushing Red wins in about three minutes, which ends the game; the chain is
	# what is measured here, so this Red only masses.
	commander.provider.personality.push_after = LIMIT
	var kinds := func() -> Array: return commander.red_production.buildings.values().filter(func(b): return commander.red_production.operational(b.id)).map(func(b): return b.kind)
	var apache := func() -> bool: return game.forces._enemies.values().any(func(u): return u.get("variant",u.kind) == "apache")
	var t := 0.0
	var seen := {}
	while t < LIMIT and not apache.call():
		game._physics_process(STEP)
		t += STEP
		for kind: String in kinds.call():
			if not seen.has(kind): seen[kind] = roundi(t)
		if OS.get_environment("AIR_DEBUG") == "1" and fmod(t,30.0) < STEP:
			print("T%d gold %d steel %d phase %s built %s" % [roundi(t),roundi(commander.red_economy.gold),int(commander.red_economy.stockpiles.get("steel",0)),commander.provider.phase,seen.keys().slice(7)])
	print("Air Red: chain finished at %s, Apache %s after %d s" % [seen,"out" if apache.call() else "not out",roundi(t)])
	for kind in ["iron_mine","steel_mill","helo_factory"]:
		check(seen.has(kind),"Red builds a finished %s at its hub" % kind)
	var mine: Array = commander.red_production.buildings.values().filter(func(b): return b.kind == "iron_mine")
	check(not mine.is_empty() and mine[0].position.distance_to(red.position) <= 30.0,"Red's Iron Mine stands beside Red's hub deposit")
	check(game.mining.steel_made > 0,"Red's Iron Mine Miner hauls ore its Steel Mill refines (%d Steel)" % game.mining.steel_made)
	check(apache.call(),"An Apache leaves Red's Helo Factory within %d s" % roundi(LIMIT))
	print("PASS test_fronts_air" if failures == 0 else "FAILED test_fronts_air (%d)" % failures)
	quit(0 if failures == 0 else 1)

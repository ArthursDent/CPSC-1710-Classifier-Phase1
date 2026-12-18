extends SceneTree

# Both combat playtests through their own scene: equal forces, works only in the defensive test,
# Red attacks in one and holds in the other.

const Balance = preload("res://campaign/balance.gd")
var failures := 0

func check(ok: bool, label: String) -> void:
	if not ok:
		failures += 1
		printerr("FAIL: "+label)

func _initialize() -> void:
	call_deferred("run")

func case(test: String) -> void:
	var playtest = load("res://world/combat_playtest.tscn").instantiate()
	playtest.test = test
	root.add_child(playtest)
	var game = playtest.game
	game.set_physics_process(false)
	game.set_process(false)
	playtest.set_physics_process(false)
	await process_frame
	var forces = game.forces
	for roster: Dictionary in [forces._units,forces._enemies]:
		var counts := {}
		for unit: Dictionary in roster.values():
			counts[unit.get("variant","")] = int(counts.get(unit.get("variant",""),0))+1
		check(roster.size() == 42 and counts.size() == 21 and counts.values().all(func(n): return n == 2),
			"%s: two of each of 21 types (%d units, %d types)" % [test,roster.size(),counts.size()])
	var works := {}
	for kind: String in forces.field.structures.values():
		works[kind] = true
	if test == "defense":
		for kind: String in ["wall","trench","bunker","minefield"]:
			check(works.has(kind),"defense has "+kind)
		for unit: Dictionary in forces._units.values():
			if unit.variant == "infantry": check(forces.in_trench(unit),"infantry starts in the trench")
	else:
		check(works.is_empty(),"offense has no works")
	# The player's own launch path, for every drone a squad can fly.
	for variant: String in ["drone_infantry","uas_team_medium","uas_team_large"]:
		var squad: Dictionary = forces._units.values().filter(func(u): return u.variant == variant)[0]
		var size: String = squad.get("drone_size","small")
		for role: String in ["isr","fpv"]:
			game.select_unit(squad.id)
			game.production_view.launch_drone(role,size)
			check(squad.drones.has(role),"%s: %s launches %s %s: %s" % [test,variant,size,role,game.notice])
			if squad.drones.has(role): forces.lose_drone(squad.drones[role])
	var start := {}
	for id: String in forces._enemies:
		start[id] = forces._enemies[id].position
	var losses_before: float = _health(forces._units)+_health(forces._enemies)
	var seconds := 180 if test == "defense" else 20
	await physics_frame
	for i in seconds*60:
		game._physics_process(1.0/60.0)
		playtest._physics_process(1.0/60.0)
	var moved := 0 # Includes formations already lost on the way in.
	for id: String in start:
		if not forces._enemies.has(id) or forces._enemies[id].position.distance_to(start[id])*(4000.0/960.0) > 100.0:
			moved += 1
	print("CHECK: ",test," red moved ",moved,", health lost ",roundi(losses_before-_health(forces._units)-_health(forces._enemies)),
		", units ",forces._units.size()," v ",forces._enemies.size())
	if test == "defense":
		check(moved >= 6,"Red's first wave advances")
	else:
		check(moved == 0,"Red holds its posts with Blue out of reach")
		# Blue walks into view: Red answers.
		var scout: Dictionary = forces._units.values().filter(func(u): return u.variant == "abrams")[0]
		scout.position = playtest.at(150,0) # Terrain hides the capture point from Red; from here its aircraft see it.
		forces._update_observations()
		await physics_frame
		for i in 20*60:
			game._physics_process(1.0/60.0)
			playtest._physics_process(1.0/60.0)
		check(float(scout.hp) < float(scout.max_hp),"Red engages Blue that comes close") # Rosters gain drones, so totals mislead.
	playtest.free()
	await process_frame

func _health(roster: Dictionary) -> float:
	var total := 0.0
	for unit: Dictionary in roster.values():
		total += float(unit.hp)
	return total

func flank_case() -> void:
	var playtest = load("res://world/combat_playtest.tscn").instantiate()
	playtest.test = "flank"
	root.add_child(playtest)
	var game = playtest.game
	game.set_physics_process(false)
	game.set_process(false)
	playtest.set_physics_process(false)
	await process_frame
	var forces = game.forces
	var ids: Array = forces._units.keys()
	check(ids.size() == 4 and forces._enemies.size() == 4,"flank: four squads a side")
	check(game.formation_level() == 3 and not game.available_formations().has("right_flank"),"flank: player directs the maneuver at Level 3")
	game.selected_group.assign(ids)
	game.selected_id = ids[0]
	check(game.order_to_point(playtest.at(-200,0),Vector2.RIGHT),"flank: the group takes the order")
	check(not ids.any(func(id): return forces._units[id].get("commander",{}).get("script","") == "right_flank"),"flank: no automatic split")
	playtest.free()
	await process_frame

func maneuver_case(in_woods := false) -> void:
	seed(6)
	var playtest = load("res://world/combat_playtest.tscn").instantiate()
	playtest.test = "maneuver"
	playtest.woods = in_woods
	root.add_child(playtest)
	var game = playtest.game
	game.set_physics_process(false)
	game.set_process(false)
	playtest.set_physics_process(false)
	await process_frame
	var forces = game.forces
	if in_woods:
		check((forces._units.values()+forces._enemies.values()).all(func(u): return forces._terrain(u.position) == "Woods"),"woodland maneuver: every squad starts in Woods")
	check(forces._units.size() == 4 and forces._enemies.size() == 4,"maneuver: equal four-squad forces")
	check(playtest.maneuver_flankers.size() == 1,"maneuver: automatic formation order assigns one flanker")
	var red_start := {}
	for id: String in forces._enemies: red_start[id] = forces._enemies[id].position
	var blue_health := _health(forces._units)
	var red_health := _health(forces._enemies)
	var blue_suppression := 0.0
	var woods_cover := false
	for i in 180*30:
		forces.step(1.0/30.0)
		playtest._physics_process(1.0/30.0)
		for unit: Dictionary in forces._units.values():
			blue_suppression = maxf(blue_suppression,float(unit.get("suppression",0.0)))
		for unit: Dictionary in forces._enemies.values():
			woods_cover = woods_cover or forces.cover_of(unit) == "Woods"
	if in_woods: check(woods_cover,"woodland maneuver: defenders receive settled woodland cover")
	check(playtest.maneuver_peak_suppression > 0.0,"maneuver: Blue's aimed fire suppresses Red")
	check(blue_suppression > 0.0,"maneuver: Red's return fire suppresses Blue")
	check(playtest.maneuver_struck,"maneuver: flanker completes the arc and engages")
	check(_health(forces._units) < blue_health and _health(forces._enemies) < red_health,"maneuver: both sides inflict real damage")
	check(forces._enemies.values().all(func(u): return u.position.is_equal_approx(red_start[u.id])),"maneuver: Red holds its posts")
	var clock: float = playtest.elapsed
	game.set_paused(true)
	playtest._physics_process(1.0)
	check(playtest.elapsed == clock,"maneuver: pause stops the demo commander clock")
	print("CHECK: maneuver %s 180s, Blue %d Red %d, peak suppression Blue %.1f Red %.1f, flanker engaged %s, remaining HP Blue %.0f Red %.0f" % ["woods" if in_woods else "open",forces._units.size(),forces._enemies.size(),blue_suppression,playtest.maneuver_peak_suppression,playtest.maneuver_struck,_health(forces._units),_health(forces._enemies)])
	playtest.free()
	await process_frame

func run() -> void:
	Balance.load_workbook() # The scene plays with the live balance; so does this test.
	await case("defense")
	await case("offense")
	await flank_case()
	await maneuver_case()
	await maneuver_case(true)
	if failures == 0: print("PASS: combat playtests deploy equal forces; Red attacks the works and holds in the open")
	quit(1 if failures else 0)

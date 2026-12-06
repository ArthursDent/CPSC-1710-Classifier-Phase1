extends SceneTree

# Targeting (user rule, 2026-11-13): units shoot the nearest enemy, or the enemy
# the player chose by right-clicking it. The choice holds while the unit can
# engage it, falls back to the nearest enemy otherwise, and lapses when the
# target dies or the unit is given a move order.
const Forces = preload("res://campaign/forces.gd")
const Production = preload("res://campaign/production.gd")
const World = preload("res://shared/world.gd")
const VOLLEY_TICKS := 96 # 1.6 s at 60 Hz (attack speed halved, user 2026-11-14)
const P := Vector2(300,600) # Open ground in the south-west of the central district.
var failures := 0
var game

func check(ok: bool, message: String) -> void:
	if not ok:
		failures += 1
		printerr(message)

func _initialize() -> void:
	call_deferred("_run")

# Expected damage of the projectiles in flight at `id` (accuracy model, campaign/combat.gd):
# every round at a building hits; other rounds count at the shooter's base accuracy,
# which a Level 1 company at a stationary target in the open delivers on average.
func volley_at(f, id: String) -> float:
	var total := 0.0
	for r: Dictionary in f.rounds:
		if r.target == id:
			var shooter: Dictionary = f._units.get(r.shooter,f._enemies.get(r.shooter,{}))
			total += r.per_hit*(1.0 if f._world_buildings.has(id) else Forces.Combat.accuracy(shooter))
	return total

# Shells fly before landing; arrive every in-flight shell now and resolve it through the normal step.
func land(f) -> void:
	for flying: Dictionary in f.rounds:
		if flying.has("shell"): flying.remaining = 0.0
	f.step(1.0/60)

func ticks(f: Forces, n: int) -> void:
	for i in n:
		f.step(1.0/60)

func theatre() -> Forces:
	var f := Forces.new()
	f.theatre = true
	return f

func open_point(f: Forces, near: Vector2) -> Vector2:
	for r in range(0,200,4):
		for a in 16:
			var at := near+Vector2.RIGHT.rotated(a*TAU/16)*r
			if World.passable(at,"technical") and World.passable(at,"rifle"):
				return at
	return Vector2.INF

func _rules() -> void:
	var structures := Production.new()
	var building_id := structures.add_building("barracks",P,true)
	var building_forces := theatre()
	building_forces.set_world_buildings(structures.buildings)
	building_forces.add_garrison("near-building",P+Vector2(95,0),10000.0)
	building_forces.add_garrison("outside-building-sight",P+Vector2(101,0),10000.0)
	check(building_forces.contacts().any(func(contact): return contact.id == "near-building")
		and not building_forces._visible.has("outside-building-sight"),
		"A building observes enemies within 100 map units (halved)")
	var shooter := building_forces.add_product("infantry",P+Vector2(-21,0))
	check(building_forces.submit_attack(shooter,building_id) == "","An observed building can be directly targeted")
	building_forces.step(1.0/60)
	check(is_equal_approx(volley_at(building_forces,building_id),38.4),"Every round at a building hits, with no armor or off-target reduction: 38.4 damage in flight (%.2f, %d rounds, hp %.1f)" % [volley_at(building_forces,building_id),building_forces.rounds.size(),structures.buildings[building_id].hp])
	ticks(building_forces,40) # Rounds land after their flight (under 0.7 s); the next volley is due at 0.8 s.
	check(is_equal_approx(structures.buildings[building_id].hp,561.6),
		"Infantry fire damages an unarmored building at full effect: %.2f" % structures.buildings[building_id].hp)
	var enemy_fire := theatre()
	var attacked_buildings := Production.new()
	var attacked_id := attacked_buildings.add_building("barracks",P,true)
	enemy_fire.set_world_buildings(attacked_buildings.buildings)
	enemy_fire.add_garrison("building-attacker",P+Vector2(24,0),10000.0)
	enemy_fire.step(1.0/60)
	ticks(enemy_fire,40)
	check(is_equal_approx(attacked_buildings.buildings[attacked_id].hp,
		600.0-48.0*Forces.FIRE_INTERVAL),
		"Enemy rifle fire damages unarmored buildings at full effect")

	var f := theatre()
	var at := open_point(f,P)
	var tank := f.add_product("abrams",at) # Main gun reaches 75 map units after the agreed range cut.
	f._units[tank].sight = 400.0
	f.add_garrison("N",at+Vector2(54,0),10000.0)
	f.add_garrison("F",at+Vector2(0,69),10000.0)
	f.add_garrison("X",at+Vector2(2500,0),10000.0) # Far beyond sight.
	f._update_observations()
	check(f.contacts().size() == 2,"Two garrisons observed: %d" % f.contacts().size())
	ticks(f,1)
	check(volley_at(f,"N") > 0.0 and volley_at(f,"F") == 0.0,"Without an order the nearest enemy is shot")

	check(f.submit_attack(tank,"X") == "Target not observed","An unobserved enemy cannot be chosen")
	check(f.submit_attack(tank,"F") == "","Chosen target accepted")
	ticks(f,VOLLEY_TICKS*3) # Rounds already fired at N land; then only F is fired at.
	var near_hp: float = f._enemies.N.hp
	check(volley_at(f,"F") > 0.0 and volley_at(f,"N") == 0.0,"The chosen target is fired at instead of the nearest")
	ticks(f,VOLLEY_TICKS)
	check(f._enemies.F.hp < 10000.0 and f._enemies.N.hp == near_hp,"The chosen target is shot instead of the nearest")

	# Out of reach: fall back to the nearest, then resume once it is back in range.
	f._enemies.F.position = at+Vector2(0,90)
	ticks(f,VOLLEY_TICKS*3) # Rounds already fired at F land first.
	check(volley_at(f,"N") > 0.0 and volley_at(f,"F") == 0.0 and f._units[tank].focus == "F","Out of range: fires at the nearest and keeps the order")
	f._enemies.F.position = at+Vector2(0,69)
	ticks(f,VOLLEY_TICKS*3)
	check(volley_at(f,"F") > 0.0 and volley_at(f,"N") == 0.0,"Back in range: the chosen target again")

	f._enemies.erase("F")
	ticks(f,VOLLEY_TICKS)
	check(not f._units[tank].has("focus") and volley_at(f,"N") > 0.0,"The order lapses when the target is gone")
	f.add_garrison("F",at+Vector2(0,69),10000.0)
	f.submit_attack(tank,"F")
	f.submit_move(tank,at+Vector2(-40,0))
	check(not f._units[tank].has("focus"),"A move order cancels the chosen target")

	var dozer := f.add_product("bulldozer",at+Vector2(-20,20))
	check(f.submit_attack(dozer,"N").ends_with("has no weapon"),"Unarmed units cannot be given a target")

	# Artillery shells the chosen observed target instead of the nearest one.
	var a := theatre()
	var gun := a.add_product("artillery_105",at)
	a._units[gun].gun_deployment = 1.0 # Targeting fixture starts laid.
	a._units[gun].sight = 900.0
	var near_at := open_point(a,at+Vector2(100,0))
	var far_at := open_point(a,at+Vector2(0,-180))
	a.add_garrison("N",near_at,10000.0)
	a.add_garrison("F",far_at,10000.0)
	a._update_observations()
	if a.contacts().size() != 2:
		check(false,"Battery observes both garrisons: %d" % a.contacts().size())
		return
	check(a.submit_attack(gun,"F") == "","Battery accepts a chosen target")
	ticks(a,1)
	land(a)
	check(a._enemies.F.hp < 10000.0 and a._enemies.N.hp == 10000.0,"HE falls on the chosen target, not the nearest")

# On screen and not under a HUD control that takes clicks (command bar, minimap).
func clear_of_hud(point: Vector2) -> bool:
	if not root.get_visible_rect().has_point(point):
		return false
	for node in game.hud.find_children("*","Control",true,false):
		var control := node as Control
		if control.is_visible_in_tree() and control.mouse_filter == Control.MOUSE_FILTER_STOP and control.get_global_rect().has_point(point):
			return false
	return true

func mouse(at: Vector2, button: MouseButton) -> void:
	for pressed in [true,false]:
		var event := InputEventMouseButton.new()
		event.position = at
		event.button_index = button
		event.pressed = pressed
		root.push_input(event,true)

func _world() -> void:
	game = load(ProjectSettings.get_setting("application/run/main_scene")).instantiate()
	root.add_child(game)
	current_scene = game
	game.set_physics_process(false)
	await process_frame
	var forces: Forces = game.forces
	# The start has only a Construction Center (economy design 2026-11-14); this suite wants the old outpost.
	for spec: Array in [["barracks",Vector2(202,315)],["vehicle_factory",Vector2(222,315)]]:
		game.production_view.production.add_building(spec[0],spec[1],true)
	forces.add_product("technical",Vector2(291,302))
	var barracks: Dictionary = game.production_view.production.buildings.values().filter(func(b): return b.kind == "barracks")[0]
	var factory: Dictionary = game.production_view.production.buildings.values().filter(func(b): return b.kind == "vehicle_factory")[0]
	var center: Dictionary = game.production_view.production.buildings.values().filter(func(b): return b.kind == "construction_center")[0]
	check(barracks.position.distance_to(factory.position) < 30.0
		and barracks.position.distance_to(center.position) < 30.0
		and factory.position.distance_to(center.position) < 30.0 and Production.SPACING == 14.0,
		"Only starting buildings are clustered; future placement spacing remains 14 units")
	check(is_equal_approx(game.revealers()[barracks.id].sight,forces.building_sight()*World.METRES_PER_UNIT),
		"World buildings reveal 100 map units (halved)")
	var at := open_point(forces,Vector2(240,280))
	var tank: String = forces.add_product("abrams",at)
	var enemy_at := open_point(forces,at+Vector2(35,-20))
	forces.add_garrison("T",enemy_at,1000000.0)
	forces._update_observations()
	check(forces._visible.has("T"),"Test garrison observed in the world")
	game.selected_id = tank
	game.focus = World.to_metres(at+Vector2(35,-20))
	game.altitude = 500.0
	game._update_camera()
	game._sync_units(0.0)
	mouse(game.screen_position(enemy_at),MOUSE_BUTTON_RIGHT)
	check(forces._units[tank].get("focus","") == "T" and forces._units[tank].destination == null,"Right-click on an enemy targets it instead of moving")
	check(game.status.text.contains("target T"),"Status shows the chosen target: %s" % game.status.text)
	check(game.target_marks.keys() == ["T"] and game.target_marks.T.text.contains("TARGET") and game.target_marks.T.visible,"Right-click shows a TARGET tag over the enemy")
	check(game.target_marks.T.position.distance_to(game.ground(enemy_at,game.TARGET_MARK_HEIGHT)) < 0.01,"The TARGET tag sits over the enemy")
	var neutral_at := open_point(forces,at+Vector2(70,50))
	forces.add_neutral_truck("TEST-TRUCK",neutral_at,25.0)
	forces._update_observations()
	game._sync_units(0.0)
	mouse(game.screen_position(neutral_at),MOUSE_BUTTON_RIGHT)
	check(forces._units[tank].get("focus","") == "TEST-TRUCK" and game.status.text.contains("target TEST-TRUCK"),
		"Right-click on an observed neutral truck targets it")
	check(game.target_marks.keys() == ["TEST-TRUCK"],"The tag moves to the newly targeted truck")
	var ground_at := at+Vector2(-30,30)
	for k in 12: # Ground whose screen point is clear of the command bar (shown while a unit is selected).
		var candidate := open_point(forces,at+Vector2.from_angle(TAU*k/12.0)*35.0)
		if clear_of_hud(game.screen_position(candidate)):
			ground_at = candidate
			break
	mouse(game.screen_position(ground_at),MOUSE_BUTTON_RIGHT)
	check(not forces._units[tank].has("focus") and forces._units[tank].destination != null,"Right-click on ground moves and clears the target")
	check(game.target_marks.is_empty(),"The TARGET tag disappears when the order is replaced")
	barracks = game.production_view.production.buildings[barracks.id]
	check(game.pick_enemy(game.screen_position(barracks.position)) == ""
		and not game.attack_at_screen(game.screen_position(barracks.position))
		and not forces._units[tank].has("focus"),
		"The player's own building is not an attack target")
	check(forces.submit_attack(tank,barracks.id) == "","The rules still accept a building target")
	game._sync_units(0.0)
	check(game.target_marks.keys() == [barracks.id],"Targeted buildings get the TARGET tag")
	barracks.hp = 1.0
	for i in 120: # The tank's rounds land after their flight.
		game._physics_process(1.0/60)
		if not game.production_view.production.buildings.has(barracks.id):
			break
	game._physics_process(1.0/60)
	check(not game.production_view.production.buildings.has(barracks.id) and not game.production_view.nodes.has(barracks.id),
		"A destroyed building is removed from simulation and presentation")
	check(game.target_marks.is_empty(),"The TARGET tag clears when the target is destroyed")
	game.free()
	current_scene = null
	await process_frame

func _run() -> void:
	_rules()
	await _world()
	if failures == 0:
		print("PASS: nearest-enemy fire, chosen targets with fallback and lapse, building damage, artillery targets, world picking")
	quit(1 if failures else 0)

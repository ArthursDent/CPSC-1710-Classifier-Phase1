extends "res://tests/test_right_drag_formation.gd"

# Woods cover (user, 2026-11-27): infantry get it only after standing still for 3/2/1 s by level, then on every
# round; vehicles get none. Runs through the world's forces and save/load.
const Ground = preload("res://campaign/battlefield.gd")
const Combat = preload("res://campaign/combat.gd")

func run_for(f: Forces, seconds: float) -> void:
	for i in roundi(seconds*20): f.step(0.05)

func _run() -> void:
	game = load(ProjectSettings.get_setting("application/run/main_scene")).instantiate()
	root.add_child(game)
	current_scene = game
	game.set_physics_process(false)
	await process_frame
	var f: Forces = game.forces
	f._units.clear()
	f._enemies.clear()
	var at := open_point(Vector2(300,333))
	Ground.GROVES.clear()
	Ground.GROVES.append(at)
	var squads: Array = []
	for i in 3:
		squads.append(f.add_product("infantry",at+Vector2(0,(i-1)*8.0)))
		f._units[squads[i]]["xp"] = Combat.XP_LEVELS[i]
	var truck: String = f.add_product("technical",at+Vector2(12,0))
	check(f._terrain(f._units[squads[0]].position) == "Woods","The squads stand in woods")
	check(f.cover_of(f._units[truck]) == "","A vehicle gets no woods cover")
	var covered := func() -> Array: return squads.map(func(id): return f.cover_of(f._units[id]) == "Woods")
	run_for(f,0.5)
	check(covered.call() == [false,false,false],"A squad that has only just stopped has no woods cover")
	run_for(f,0.6)
	check(covered.call() == [false,false,true],"Rank 2 is covered after 1 s")
	run_for(f,1.0)
	check(covered.call() == [false,true,true],"Rank 1 is covered after 2 s")
	run_for(f,1.0)
	check(covered.call() == [true,true,true],"No rank is covered after 3 s")
	check(f.cover_of(f._units[truck]) == "","Standing still gives a vehicle none either")

	var target: Dictionary = f._units[squads[0]]
	var enemy: String = f.add_enemy_product("infantry",at+Vector2(25,0))
	f.rounds.clear()
	for i in 20:
		f.combat_rng.seed = i
		f._fire(f._enemies[enemy],target,"red",1.0)
		f._fire_area(f._enemies[enemy],target.position)
	var felt: Array = f.rounds.filter(func(r): return r.target == target.id and r.suppress > 0.0)
	var settled_rate := 1.0-Combat.cover_strength(target,"Woods",f._enemies[enemy].position) # Woods from the front gets the frontal bonus (Concept 3).
	check(not felt.is_empty() and felt.all(func(r): return is_equal_approx(r.suppress_rate,settled_rate)),"Settled woods cover applies to every round: %s" % [felt.map(func(r): return r.suppress_rate)])
	f.rounds.clear()
	f._enemies.clear()

	var saved := Save.snapshot(game)
	check(Save.restore(game,saved) == "","Save loads")
	f = game.forces
	check(covered.call() == [true,true,true],"Woods cover survives save/load")
	check(f.submit_move(squads[0],at+Vector2(0,-20)),"A covered squad can move")
	run_for(f,0.1)
	check(f.cover_of(f._units[squads[0]]) == "","A moving squad has no woods cover")
	f.submit_stop(squads[0])
	run_for(f,2.5)
	check(f.cover_of(f._units[squads[0]]) == "","Stopping starts the wait again")
	run_for(f,0.6)
	check(f.cover_of(f._units[squads[0]]) == "Woods","And it is covered again after 3 s")
	game.free()
	if failures == 0: print("PASS: Woods cover needs a stationary squad")
	quit(1 if failures else 0)

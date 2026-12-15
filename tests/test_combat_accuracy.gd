extends SceneTree

# Direct-fire accuracy, suppression, cover and experience (campaign/combat.gd).
# The controlled comparison from the combat design handoff: recruit and veteran
# companies against stationary and moving targets in open ground, forest and
# beside a building; building blocking; suppression build-up, cap, slowdown and
# recovery; kill XP and levels; one tracer per projectile; save round trip.
const World = preload("res://shared/world.gd")
const Forces = preload("res://campaign/forces.gd")
const Combat = preload("res://campaign/combat.gd")
const WorldSave = preload("res://world/world_save.gd")
const ProjectileVisuals = preload("res://prototype3d/projectile_visuals.gd")
const TICK := 1.0/60
const VOLLEYS := 250 # 3,000 rounds per measurement: one standard error is about 1 point.
var failures := 0

func check(ok: bool, message: String) -> void:
	if not ok:
		failures += 1
		printerr(message)

func _initialize() -> void:
	call_deferred("_run")

func theatre_forces() -> Forces:
	var forces := Forces.new()
	forces.theatre = true
	return forces

func ticks(forces, count: int) -> void:
	for i in count:
		forces.step(TICK)

# First point on a ring around `center` whose terrain is `wanted`.
func find(center: Vector2, wanted: String) -> Vector2:
	for radius in range(0,400,4):
		for step in 24:
			var point := center+Vector2.from_angle(TAU*step/24.0)*radius
			if World.terrain_at(point) == wanted:
				return point
	return Vector2.INF

# Share of `volleys` volleys from `shooter` that hit `target` (rolled by the game's own dice).
func hit_rate(f: Forces, shooter: Dictionary, target: Dictionary, volleys := VOLLEYS) -> float:
	var fired := 0
	var hits := 0
	for i in volleys:
		f._fire(shooter,target,"blue",1.0)
		var landed: Array = f.shots.back().rounds
		fired += landed.size()
		hits += landed.filter(func(r): return r.hit).size()
	f.shots.clear()
	f.rounds.clear()
	return float(hits)/maxf(fired,1)

func near(value: float, expected: float, label: String, tolerance := 0.035) -> void:
	check(absf(value-expected) <= tolerance,"%s: hit rate %.3f, expected %.3f" % [label,value,expected])

func _accuracy() -> void:
	var f := theatre_forces()
	var woods := find(Vector2(660,302),"Woods")
	var open := find(woods+Vector2(0,150),"Open")
	check(woods.is_finite() and open.is_finite(),"Found woods %s and open ground %s" % [woods,open])
	var recruit: Dictionary = f._units[f.add_product("infantry",open+Vector2(-60,0))]
	check(Combat.unit_level(recruit) == 1 and recruit.xp == 0.0,"Companies start at Level 1 with 0 XP")
	check(is_equal_approx(recruit.accuracy,0.5) and recruit.suppress_weight == 1.0,"Infantry accuracy 50% and suppression 1 come from the sheet")
	f.add_garrison("Open",open,1.0e6)
	f.add_garrison("Wood",woods,1.0e6)
	var target: Dictionary = f._enemies.Open
	var in_wood: Dictionary = f._enemies.Wood
	f._update_cover()
	f.combat_clock += Combat.WOODS_SETTLE_SECONDS[0] # The garrison has been standing in the wood.
	check(f.cover_of(target) == "" and f.cover_of(in_wood) == "Woods","Cover comes from position: open %s, woods %s" % [f.cover_of(target),f.cover_of(in_wood)])
	near(hit_rate(f,recruit,target),0.5,"Recruit, stationary target in the open")
	# Woods cut hit chance by 30%, raised by the frontal cover bonus against this (first, so frontal) shooter; a
	# stationary infantry formation always uses it.
	near(hit_rate(f,recruit,in_wood),0.5*(1.0-0.3*Combat.FRONTAL_COVER_MULT),"Recruit, target in forest")
	target.destination = open+Vector2(10,0)
	near(hit_rate(f,recruit,target),0.5*Combat.MOVING_TARGET,"Recruit, moving target in the open")
	target.destination = null
	var veteran: Dictionary = f._units[f.add_product("infantry",open+Vector2(-60,10))]
	veteran.xp = 300.0
	check(Combat.unit_level(veteran) == 3,"300 XP is Level 3")
	near(hit_rate(f,veteran,target),0.5*1.3,"Veteran (Level 3), stationary target in the open")
	var trained: Dictionary = f._units[f.add_product("infantry",open+Vector2(-60,-10))]
	trained.training = 0.2
	near(hit_rate(f,trained,target),0.5*1.2,"Trained recruit (+20% training bonus)")
	recruit.suppression = 50.0
	near(hit_rate(f,recruit,target),0.25,"Recruit suppressed to 50% fires at half accuracy")
	recruit.suppression = 0.0
	var gunner: Dictionary = f._units[f.add_product("technical",open+Vector2(-60,20))]
	near(hit_rate(f,gunner,target),0.6,"Technical machine gun, 60% accuracy")

	# Beside a building: soft cover for the target, and a hard block for sight and fire through it.
	var barracks := open+Vector2(0,60)
	f.set_world_buildings({"B":{"id":"B","kind":"barracks","position":barracks,"hp":300.0,"max_hp":300.0,"armor":0.5}})
	var half: Vector2 = f._footprint(f._world_buildings.B).size*0.5
	f.add_garrison("Beside",barracks+Vector2(0,half.y+2.0),1.0e6)
	var beside: Dictionary = f._enemies.Beside
	var south: Dictionary = f._units[f.add_product("infantry",beside.position+Vector2(0,60))]
	check(f.cover_of(beside) == "Building","A formation beside a building takes cover from it")
	near(hit_rate(f,south,beside),0.5*(1.0-0.5*0.6),"Recruit, target beside a building")
	var west: Dictionary = f._units[f.add_product("infantry",barracks+Vector2(-45,0))]
	f.add_garrison("Behind",barracks+Vector2(45,0),1.0e6)
	var behind: Dictionary = f._enemies.Behind
	check(not f._can_see(west,behind) and not f._can_engage(west,behind,200.0),"A building blocks sight and fire through it")
	check(f._can_engage(south,beside,200.0),"Fire past a building's edge is not blocked")
	var rounds := 0
	for i in 20:
		f._fire(south,f._world_buildings.B,"blue",1.0)
		rounds += f.shots.back().rounds.size()
		check(f.shots.back().rounds.all(func(r): return r.hit),"Every round hits a building")
	f.shots.clear()
	f.rounds.clear()
	check(rounds == 240,"One projectile per living member at a building: %d" % rounds)

	# Bunker: always used, quarters the hit chance.
	f = theatre_forces()
	f.field.place("bunker",open)
	f.add_garrison("G",open,1.0e6)
	var squad: Dictionary = f._units[f.add_product("infantry",open+Vector2(-60,0))]
	check(f.cover_of(f._enemies.G) == "Bunker","A garrison in a bunker cell uses it")
	near(hit_rate(f,squad,f._enemies.G),0.5*0.25,"Recruit, target in a bunker")

func _suppression() -> void:
	var f := theatre_forces()
	var open := find(Vector2(560,420),"Open")
	var squad: Dictionary = f._units[f.add_product("infantry",open)]
	squad.hp = 1.0e6 # Survives to show the cap.
	squad.max_hp = 1.0e6
	f.add_garrison("G",open+Vector2(24,0),1.0e6) # Inside the reduced 28.5-unit garrison reach.
	var guard: Dictionary = f._enemies.G
	ticks(f,90)
	var meter: float = squad.suppression
	# Level 1: +10 points per second. The first events land after the first projectile flight.
	check(meter > 7.0 and meter <= 15.0,"Level 1 builds 10 points/s under effective fire: %.1f after 1.5 s" % meter)
	check(guard.suppression > 7.0,"A garrison (no experience) uses the general baseline, 10 points/s: %.1f" % guard.suppression)
	ticks(f,60*10)
	check(is_equal_approx(squad.suppression,50.0),"Level 1 caps at 50: %.1f" % squad.suppression)
	check(is_equal_approx(Combat.penalty(squad),0.5) and Combat.is_pinned(squad),"Suppression 50 is a 50% accuracy penalty and Pinned")
	# Pinned movement slows to PINNED_MOVE_SCALE (non-zero crawl/scramble, never halted completely), and fire rate slows too.
	var start: Vector2 = squad.position
	# Measure suppression's movement penalty with return fire disabled.
	squad["unarmed"] = true
	squad.erase("halt_s")
	f._assign_route(squad,start+Vector2(0,-40))
	f.step(1.0)
	var moved: float = squad.position.distance_to(start)
	check(moved > 0.0 and absf(moved-squad.speed*f._speed_factor(start,"rifle")*Combat.PINNED_MOVE_SCALE*f.move_scale()) < 0.6,"Pinned squad still moves at pinned scale (never 0): %.2f" % moved)
	check(Combat.fire_rate_scale(squad) < 0.6 and Combat.fire_rate_scale({"kind":"rifle","suppression":25.0,"xp":0.0}) < 1.0,"Suppressed and Pinned units lose fire rate")
	f._units[squad.id].destination = null
	f._units[squad.id].route = PackedVector2Array()
	f._enemies.erase("G")
	f.rounds.clear()
	f.step(2.5) # Fire counts as stopped after 1.25 volley intervals (2 s at the halved attack speed).
	var after_stop: float = squad.suppression
	f.step(4.0)
	check(after_stop >= Combat.profile(squad).cap*Combat.PINNED_RATIO and not Combat.is_pinned(squad) and absf((after_stop-squad.suppression)-4.0*50.0/15.0) < 0.01,"Recovery crosses the Pinned threshold at 3.33 points/s: %.1f -> %.1f" % [after_stop,squad.suppression])
	ticks(f,60*16)
	check(squad.suppression == 0.0,"Fully recovered")

	# Experience profiles: Level 2 caps at 37.5 and recovers 5/s; Level 3 caps at 30 and recovers 6.67/s.
	var vet := {"kind":"rifle","hp":100.0,"max_hp":100.0,"members":12,"xp":100.0,"suppression":0.0,"fire_events":[]}
	for i in 400:
		Combat.add_event(vet,i*0.1,1.0)
		Combat.step_suppression(vet,i*0.1,0.1)
	check(is_equal_approx(vet.suppression,37.5),"Level 2 caps at 37.5: %.2f" % vet.suppression)
	Combat.step_suppression(vet,41.0,2.0)
	check(is_equal_approx(vet.suppression,27.5),"Level 2 recovers 7.3.33 points/s: %.2f" % vet.suppression)
	vet.xp = 300.0
	vet.fire_events = []
	vet.suppression = 0.0
	for i in 400:
		Combat.add_event(vet,i*0.1,1.0)
		Combat.step_suppression(vet,i*0.1,0.1)
	check(is_equal_approx(vet.suppression,30.0),"Level 3 caps at 30: %.2f" % vet.suppression)
	# Thin fire is not effective: under half the living members in 5 s.
	var thin := {"kind":"rifle","hp":100.0,"max_hp":100.0,"members":12,"xp":0.0,"suppression":0.0,"fire_events":[]}
	for i in 50:
		Combat.add_event(thin,i*1.1,1.0) # One event every 1.1 s: 5 in the window, needs 6.
		Combat.step_suppression(thin,i*1.1,1.1)
	check(thin.suppression == 0.0,"Five events in five seconds do not suppress a 12-member squad")
	thin.hp = 50.0 # Six members left: three events in the window are enough.
	for i in 50:
		Combat.add_event(thin,60.0+i*1.1,1.0)
		Combat.step_suppression(thin,60.0+i*1.1,1.1)
	check(thin.suppression > 0.0,"Half the living members is the threshold")
	# Unarmored vehicle crews can be suppressed; armored crews remain protected.
	check(Combat.suppressible({"kind":"technical","armor":0.0}) and not Combat.suppressible({"kind":"armored_car","armor":0.5}),"Unarmored vehicles are suppressible, armored vehicles are immune")
	check(Combat.level(99.0) == 1 and Combat.level(100.0) == 2 and Combat.level(299.0) == 2 and Combat.level(300.0) == 3,"XP levels at 100 and 300")

func _visuals() -> void:
	var view := ProjectileVisuals.new()
	root.add_child(view)
	var landed := []
	for i in 7:
		landed.append({"to":Vector2(100+i,50),"hit":i % 2 == 0})
	var shot := {"id":"R-01","from":Vector2(0,50),"to":Vector2(100,50),"side":"blue","remaining":0.16,"rounds":landed,"flight":0.5}
	var ground := func(point: Vector2, lift: float): return Vector3(point.x,lift,point.y)
	view.update([shot],func(_s): return true,ground,null,0.0)
	check(view.count("tracer") == 7,"One tracer per projectile: %d" % view.count("tracer"))
	var lands: Array = view.effects.filter(func(e): return e.kind == "tracer").map(func(e): return e.land)
	check(lands == landed.map(func(r): return r.to),"Tracers land where the simulation's projectiles land")
	check(view.effects.filter(func(e): return e.get("lit",false)).size() == 3,"One round in three is drawn lit; the rest fly unseen")
	view.update([shot],func(_s): return true,ground,null,0.49)
	check(view.count("tracer") == 7 and view.count("dirt") == 0,"Still in flight before the flight time")
	view.update([shot],func(_s): return true,ground,null,0.02)
	check(view.count("tracer") == 7 and view.count("dirt") == 0,"Half-speed visuals remain after the simulated flight time")
	view.update([],func(_s): return true,ground,null,0.5)
	check(view.count("tracer") == 0 and view.count("dirt") == 7,"All visual rounds land after their extended travel time")
	view.free()

func _world() -> void:
	var game = load(ProjectSettings.get_setting("application/run/main_scene")).instantiate()
	root.add_child(game)
	current_scene = game
	game.set_physics_process(false)
	await process_frame
	var f: Forces = game.forces
	var stone := Vector2(588,195)
	var rifle: String = f.add_product("infantry",stone+Vector2(-24,0))
	f._units[rifle].hp = 1.0e6
	f._units[rifle].max_hp = 1.0e6
	f._enemies["Stonecross garrison"].hp = 1.0e6 # Both sides keep firing through the save.
	f._enemies["Stonecross garrison"].max_hp = 1.0e6
	for i in 60*6:
		game._physics_process(TICK)
	var squad: Dictionary = f._units[rifle]
	check(squad.suppression > 0.0,"Squad under garrison fire in the world is suppressed: %.1f" % squad.suppression)
	game.selected_id = rifle
	game.selected_group.assign([rifle])
	var status: String = game.combat_status(squad)
	check(status.begins_with("Lv1 0 XP") and status.contains("PINNED 50%"),"Status line shows level, XP and Pinned suppression: %s" % status)
	for i in 60: # Save with projectiles in the air (flights are short at the halved ranges).
		if not f.rounds.is_empty():
			break
		game._physics_process(TICK)
	check(not f.rounds.is_empty(),"Projectiles are in flight at the save")
	var path := "user://test_combat_accuracy.dat"
	check(WorldSave.save(game,path),"Saved")
	var saved_rounds: Array = f.rounds.duplicate(true)
	var saved_meter: float = squad.suppression
	var saved_clock: float = f.combat_clock
	var saved_state: int = f.combat_rng.state
	for i in 60*3:
		game._physics_process(TICK)
	var later: float = f._units[rifle].suppression
	check(WorldSave.load_into(game,path) == "","Loaded")
	check(f.rounds == saved_rounds and f._units[rifle].suppression == saved_meter and f.combat_clock == saved_clock and f.combat_rng.state == saved_state,
		"Projectiles in flight, suppression, clock and dice survive the save")
	for i in 60*3:
		game._physics_process(TICK)
	check(is_equal_approx(f._units[rifle].suppression,later),"The loaded game replays identically: %.3f vs %.3f" % [f._units[rifle].suppression,later])
	DirAccess.remove_absolute(ProjectSettings.globalize_path(path))
	game.free()
	current_scene = null
	await process_frame

func _run() -> void:
	Combat.MAX_RANGE_ACCURACY = 1.0 # These measure the other factors; distance has test_distance_accuracy.
	_stopped_fire_and_stale_targets()
	_accuracy()
	_suppression()
	_visuals()
	await _world()
	if failures == 0:
		print("PASS: accuracy (open, forest, moving, building, bunker, level, training, suppressed), building blocking, suppression build/cap/slowdown/recovery and profiles, one tracer per projectile, save round trip")
	quit(1 if failures else 0)

func _stopped_fire_and_stale_targets() -> void:
	for product: String in ["infantry","technical","abrams"]:
		var f := theatre_forces()
		var shooter: Dictionary = f._units[f.add_product(product,Vector2(300,270))]
		var id := f.add_enemy_product("infantry",Vector2(310,270))
		var target: Dictionary = f._enemies[id]
		target["unarmed"] = true
		f._assign_route(shooter,Vector2(350,270))
		f._update_observations()
		check(f.submit_attack(shooter.id,id) == "","Explicit target selected for %s" % product)
		f.step(1.0/30.0)
		check(int(shooter.get("volleys",0)) > 0,"Normal combat entry fires %s" % product)
		var at: Vector2 = shooter.position
		f.step(1.0/30.0)
		check(shooter.position == at and shooter.destination == null and shooter.get("focus","") == id,"Direct attack stops %s at weapon range and retains its target" % product)
		var fired := int(shooter.get("volleys",0))
		check(f.submit_move(shooter.id,at+Vector2(-20,0)),"Normal Move accepted out of %s combat" % product)
		f.step(0.2)
		check(shooter.position != at and int(shooter.get("volleys",0)) == fired,"Normal Move leaves combat immediately without sliding fire for %s" % product)
		check(f.submit_attack(shooter.id,id) == "","A new attack overrides the moving fire hold for %s" % product)
		for tick in 90:
			if int(shooter.get("volleys",0)) > fired: break
			f.step(1.0/30.0)
		at = shooter.position
		f.step(1.0/30.0)
		check(int(shooter.get("volleys",0)) > fired and shooter.position == at,"Explicit attack resumes stationary fire for %s" % product)
		f.shots.clear()
		f.rounds.clear()
		f._enemies.erase(id)
		f._fire(shooter,target,"blue",1.0)
		check(f.shots.is_empty() and f.rounds.is_empty(),"Removed target cannot generate %s shots" % product)
		target.hp = 0.0
		f._enemies[id] = target
		f._fire(shooter,target,"blue",1.0)
		check(f.shots.is_empty() and f.rounds.is_empty() and not f._can_engage(shooter,target,100.0),"Dead target cannot generate %s shots" % product)

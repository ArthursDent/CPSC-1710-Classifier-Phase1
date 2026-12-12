extends SceneTree

# Hard defend-then-counter (2026-11-30): strategy-specific development, outposts fortified and manned before technology,
# ordinary attacks only from secure quiet outposts, counter-attacks when an attack breaks, and bounded preparation fire.
const Orders = preload("res://campaign/commander/orders.gd")
const Commander = preload("res://campaign/commander/fronts_commander.gd")
var failures := 0

func check(ok: bool, message: String) -> void:
	if not ok:
		failures += 1
		printerr("FAIL: "+message)

func _initialize() -> void:
	call_deferred("_run")

func _rifles(seen: Dictionary, template: Dictionary, at: Vector2, count: int, prefix: String) -> Array:
	var out := []
	for i in count:
		var unit := template.duplicate(true)
		unit.id = prefix+str(i)
		unit.position = at
		unit.order = {}
		unit.moving = false
		out.append(unit)
	return out

func _run() -> void:
	var game = load(ProjectSettings.get_setting("application/run/main_scene")).instantiate()
	game.map_options = {"site":"blue_north","template":"fronts","red":"infantry_rush","blue":"armor","red_difficulty":"hard","blue_difficulty":"hard"}
	root.add_child(game)
	current_scene = game
	game.set_physics_process(false)
	game.set_process(false)
	await process_frame
	game.sim_only = true
	var actions := {"orders":[],"unavailable":[]}
	for side: String in ["red","blue"]:
		var fresh: Dictionary = game.commander.observation() if side == "red" else game.commander.blue_observation()
		fresh.own.economy.mining.miners_bought = 2
		fresh.own.economy.gold = 0.0
		fresh.reports = []
		fresh.contacts = []
		fresh.time = 600.0
		check(fresh.holds.size() == 2,"Both home outposts are held at the start, "+side)
		var rifle: Dictionary = fresh.own.units.filter(func(u): return u.product == "infantry")[0]
		var engineer: Dictionary = fresh.own.units.filter(func(u): return u.role == "engineer")[0].duplicate(true)
		var north: Dictionary = fresh.holds[0]
		var south: Dictionary = fresh.holds[1]

		# 1. A stronger version of each strategy, not one shared technology path.
		var rush = Commander.provider_for("infantry_rush","hard")
		var armor = Commander.provider_for("armor","hard")
		check(rush.personality.builds == int(Commander.provider_for("infantry_rush","medium").personality.get("builds",2))+1,"Hard buys one more unit per decision, "+side)
		var seen: Dictionary = fresh.duplicate(true)
		seen.own.units = _rifles(seen,rifle,seen.home,8,"dev-")
		rush._development(seen)
		armor._development(seen)
		check(rush.developed and not rush._plan().has("iron_mine") and not rush._plan().has("embassy") and not rush._plan().has("uav_factory"),"Rush develops without Steel, Embassy or UAV branch, "+side)
		check(not rush.personality.mix.has("apache") and not rush.personality.mix.has("bradley") and not rush.personality.get("air",false) and rush.personality.trade.is_empty(),"Rush keeps its own mix, "+side)
		check(armor._plan().has("iron_mine") and armor._plan().has("steel_mill") and armor.personality.trade.get("supplier","") == "steel" and not armor.personality.mix.has("apache"),"Armor develops its Steel chain only, "+side)

		# 2. Technology waits until outposts are fortified and manned.
		armor.posture.secure = false
		check(armor._plan().all(func(k): return k in armor.OPENING),"Insecure Hard plans only opening buildings, "+side)
		var budget := [1000.0]
		var built: Array = armor._structures(seen,budget,[])
		check(built.all(func(o): return o.get("kind","") in armor.OPENING) and (armor.construction_kind == "" or armor.construction_kind in armor.OPENING),"Insecure Hard neither builds nor saves for technology, "+side)
		check(armor._trade(seen,[1000.0],[]).all(func(o): return o.get("action","") != "export"),"Insecure Hard does not export, "+side)

		# 3. Fortify: an outpost bunker is ordered without a spare assault core, and garrisoned outside side-job slots.
		var p = Commander.provider_for("infantry_rush","hard")
		seen = fresh.duplicate(true)
		var bunker := {"id":north.id+":0","position":north.position+Vector2(0,20),"state":"empty","eligible":true,"forward":false,"works":["bunker","trench"],"work":""}
		seen.own.sites = [bunker]
		engineer.order = {}
		engineer.moving = false
		seen.own.units = _rifles(seen,rifle,north.position,1,"lone-")+[engineer]
		var works: Array = p._works(seen,[200.0],[])
		check(works.size() == 1 and works[0].type == "build_work" and works[0].site == bunker.id and works[0].work == "bunker","Hard orders the outpost bunker first, "+side)
		bunker.state = "built"
		bunker.work = "bunker"
		p._allocate(seen)
		check(p.defenders.get("lone-0","") == bunker.id,"The only rifle company garrisons the built bunker, "+side)

		# 4. Standing force and secure posture.
		p = Commander.provider_for("infantry_rush","hard")
		seen = fresh.duplicate(true)
		seen.own.sites = []
		seen.own.units = _rifles(seen,rifle,north.position,3,"n-")+_rifles(seen,rifle,south.position,3,"s-")+_rifles(seen,rifle,seen.home,6,"h-")
		var posted: Array = p._post(seen)
		check(p.posts.values().count(north.id) == 2 and p.posts.values().count(south.id) == 2,"Each outpost keeps a standing force from its local troops, "+side)
		check(p._muster(seen,[]).all(func(o): return o.units.all(func(id): return not p.posts.has(id))),"Muster never pulls posted troops, "+side)
		p._watch(seen)
		check(p.posture.secure and p.posture.quiet and not p.posture.threatened,"Manned outposts without unbuilt bunkers are secure, "+side)
		seen.own.sites = [{"id":south.id+":0","position":south.position,"state":"under_way","eligible":true,"forward":false,"works":["bunker"],"work":"bunker"}]
		p._watch(seen)
		check(not p.posture.secure,"An unfinished bunker keeps the outpost insecure, "+side)

		# 5. Defend first: a ready wave holds while an outpost is insecure.
		seen.time = 1000.0
		p.phase = "massing"
		p.attack_wait = 0.0
		p._waves(seen,actions,{"events":[]})
		check(p.phase == "massing" and p.lifecycle.readiness.blockers.has("defend_first"),"Insecure outposts hold the ordinary attack, "+side)
		seen.own.sites = []
		p._watch(seen)
		var result: Dictionary = p._waves(seen,actions,{"events":[]})
		check(p.phase == "attacking" and p.wave.all(func(id): return not p.posts.has(id)),"Secure quiet outposts release only unposted troops, "+side)

		# 6. Counter-attack when an attack on an outpost breaks.
		p = Commander.provider_for("infantry_rush","hard")
		seen = fresh.duplicate(true)
		seen.own.sites = []
		# Three attackers raise the north standing force to 1800 HP: exactly its six local companies.
		seen.own.units = _rifles(seen,rifle,north.position,6,"n-")+_rifles(seen,rifle,south.position,3,"s-")
		seen.time = 700.0
		p.phase = "massing"
		var attackers := []
		for i in 3:
			attackers.append({"id":"enemy-"+str(i),"type":"unit","kind":"rifle","product":"infantry","position":north.position+Vector2(30,0),"hp_fraction":1.0,"age":0.0})
		seen.reports = attackers
		seen.contacts = attackers.map(func(r): return r.id)
		p._watch(seen)
		p._waves(seen,actions,{"events":[]})
		check(p.phase == "massing" and p.threats[north.id].peak >= 3.0,"An attack in progress is defended, not countered, "+side)
		seen.time += 30.0
		seen.reports = []
		seen.contacts = []
		p._watch(seen)
		result = p._waves(seen,actions,{"events":[]})
		var lane: Array = seen.objectives.duplicate()
		lane.sort_custom(func(a,b): return absf(a.position.y-north.position.y) < absf(b.position.y-north.position.y))
		var strike: Array = result.orders.filter(func(o): return o.type == "attack_objective" and o.target == lane[0].id)
		check(p.phase == "attacking" and p.counters.counter_attacks == 1 and not strike.is_empty(),"Broken attack triggers a counter-attack on the same lane, "+side)
		check(not strike.is_empty() and strike[0].units.size() == 5 and strike[0].units.all(func(id): return str(id).begins_with("n-")),"Counter uses that lane's force and leaves a local guard, "+side)
		check(p.posts.values().count(south.id) == 2,"The other outpost keeps its standing force, "+side)
		var saved: Dictionary = p.export_tactics()
		var restored = Commander.provider_for("infantry_rush","hard")
		restored.restore_tactics(saved)
		check(restored.export_tactics() == saved,"Posture state round-trips exactly, "+side)

		# Strong dug-in defenders at the counter target veto the counter-attack.
		p = Commander.provider_for("infantry_rush","hard")
		seen.time = 700.0
		p.phase = "massing"
		seen.reports = attackers
		seen.contacts = attackers.map(func(r): return r.id)
		p._watch(seen)
		seen.time += 30.0
		seen.contacts = []
		var garrison := []
		for i in 12:
			garrison.append({"id":"held-"+str(i),"type":"unit","kind":"rifle","product":"infantry","position":lane[0].position,"hp_fraction":1.0,"age":10.0})
		seen.reports = garrison
		p._watch(seen)
		p._waves(seen,actions,{"events":[]})
		check(p.phase == "massing" and p.counters.counter_skipped == 1,"Unfavorable counter odds are skipped, "+side)

		# 7. Preparation fire with available artillery, bounded and measured.
		p = Commander.provider_for("infantry_rush","hard")
		seen = fresh.duplicate(true)
		seen.own.sites = []
		seen.reports = []
		seen.contacts = []
		seen.time = 1000.0
		seen.own.units = _rifles(seen,rifle,north.position,3,"n-")+_rifles(seen,rifle,south.position,3,"s-")+_rifles(seen,rifle,seen.home,6,"h-")
		var gun := rifle.duplicate(true)
		gun.id = "gun-0"
		gun.role = "artillery"
		gun.product = "artillery_105"
		gun.position = seen.objectives[0].position+Vector2(0,200)
		gun.fire_range = 400.0
		gun.fire_mission = {}
		gun.reload_s = 0.0
		seen.own.units.append(gun)
		p.phase = "massing"
		p.attack_wait = 0.0
		p._post(seen)
		p._watch(seen)
		p._waves(seen,actions,{"events":[]})
		check(p.phase == "massing" and p.lifecycle.readiness.blockers.has("prep") and p.counters.prep_started == 1,"Ready wave waits for preparation fire, "+side)
		gun.fire_mission = {"target":"contact:x"}
		seen.time += 5.0
		p._waves(seen,actions,{"events":[]})
		check(p.phase == "massing" and p.counters.prep_fired == 1,"Observed firing is recorded and lasts its minimum, "+side)
		seen.time += 20.0
		p._waves(seen,actions,{"events":[]})
		check(p.phase == "attacking" and p.prep.is_empty(),"Wave launches after preparation fire, "+side)
		check(p.wave.size() >= 6,"Escort and spotter join the assault, "+side)
		# Guns far from the objective move up behind an escort; the spotter goes forward once they are in range.
		p = Commander.provider_for("armor","hard")
		var party_seen: Dictionary = seen.duplicate(true)
		var far: Dictionary = party_seen.own.units.filter(func(u): return u.id == "gun-0")[0]
		far.position = party_seen.home
		far.order = {}
		far.fire_mission = {}
		var target: Dictionary = party_seen.objectives[0]
		var back: Vector2 = target.position.direction_to(party_seen.home)
		party_seen.waypoints["gunline:"+target.id] = target.position+back*float(far.fire_range)*Orders.ARTILLERY_STANDOFF
		party_seen.waypoints["spot:"+target.id] = target.position+back*50.0
		party_seen.waypoints["station:"+target.id] = far.position.move_toward(target.position,20.0)
		party_seen.time = 1000.0
		p._post(party_seen)
		var moves: Array = p._prepare(party_seen)
		check(p.prep.escort.size() > 2 and p.prep.spotter != "" and not p.prep.escort.has(p.prep.spotter),"Preparation draws the main force and a spotter, "+side)
		check(moves.size() == p.prep.escort.size()+1 and moves.all(func(o): return o.units != ["gun-0"] and o.target == "station:"+target.id and Orders.validate(o,party_seen) == ""),"Escort and spotter go first; the gun waits for a screen, "+side)
		var screened_seen: Dictionary = party_seen.duplicate(true)
		screened_seen.own.units.filter(func(u): return u.id == p.prep.escort[0])[0].position = target.position+back*100.0
		check(p._prepare(screened_seen).all(func(o): return o.units != ["gun-0"]),"A distant fighter near the objective does not screen the gun's setup position, "+side)
		screened_seen.own.units.filter(func(u): return u.id == p.prep.escort[0])[0].position = party_seen.waypoints["gunline:"+target.id].move_toward(target.position,50.0)
		check(p._prepare(screened_seen).any(func(o): return o.units == ["gun-0"] and o.target == "gunline:"+target.id),"Screened gun moves to the gun line, "+side)
		# The station moves with the gun: an escort with an accepted station order is sent on again.
		var follower: Dictionary = party_seen.own.units.filter(func(u): return u.id == p.prep.escort[0])[0]
		follower.order = {"type":"defend_position","target":"station:"+target.id,"status":"accepted"}
		party_seen.waypoints["station:"+target.id] = follower.position+Vector2(60,0)
		check(p._prepare(party_seen).any(func(o): return o.units == [follower.id] and o.target == "station:"+target.id),"Escort follows the moving station, "+side)
		# A drone over the objective keeps the ground spotter back with the main force.
		var watched: Dictionary = party_seen.duplicate(true)
		var watcher = Commander.provider_for("armor","hard")
		watcher.restore_tactics(p.export_tactics())
		var operator: Dictionary = rifle.duplicate(true)
		operator.merge({"id":"op","has_drone":true,"drones":{"isr":"eye"},"position":watched.home},true)
		var eye: Dictionary = rifle.duplicate(true)
		eye.merge({"id":"eye","role":"support","position":target.position,"sight":125.0},true)
		watched.own.units.append_array([operator,eye])
		check(watcher._prepare(watched).all(func(o): return o.target != "spot:"+target.id),"A watching drone keeps the spotter back, "+side)
		# A threat at home calls the operation off: the main force and forward guns come back.
		var recalled = Commander.provider_for("armor","hard")
		recalled.restore_tactics(p.export_tactics())
		recalled.phase = "massing"
		var threatened: Dictionary = party_seen.duplicate(true)
		for unit: Dictionary in threatened.own.units:
			if unit.id == "gun-0": unit.position = target.position+back*160.0
		var group: Array = recalled._party()
		recalled.posture.secure = false
		var home_orders: Array = recalled._waves(threatened,actions,{"events":[]}).orders
		check(recalled.prep.is_empty() and (group+["gun-0"]).all(func(id): return home_orders.any(func(o): return o.type == "withdraw" and o.units == [id])),"A called-off advance recalls force and guns, "+side)
		# Secondary attack: the guns die first, so the party assaults without them.
		var lost: Dictionary = party_seen.duplicate(true)
		lost.own.units = lost.own.units.filter(func(u): return u.id != "gun-0")
		var fallback = Commander.provider_for("armor","hard")
		fallback.restore_tactics(p.export_tactics())
		var party: Array = fallback._party()
		var assault: Array = fallback._prepare(lost)
		check(fallback.prep.is_empty() and fallback.phase == "attacking" and fallback.counters.prep_fallback == 1 and assault.size() == 1 and assault[0].type == "attack_objective" and party.all(func(id): return assault[0].units.has(id)),"Losing the guns launches the secondary attack, "+side)
		# Against a much stronger visible defence the secondary attack is called off and the party returns.
		for i in 40:
			lost.reports.append({"type":"unit","id":"e%d" % i,"kind":"infantry","position":target.position,"hp_fraction":1.0,"age":0.0})
			lost.contacts.append("e%d" % i)
		fallback = Commander.provider_for("armor","hard")
		fallback.restore_tactics(p.export_tactics())
		var recall: Array = fallback._prepare(lost)
		check(fallback.prep.is_empty() and fallback.phase != "attacking" and recall.size() == party.size() and recall.all(func(o): return o.type == "withdraw"),"A hopeless secondary attack is called off, "+side)
		check(p._free(party_seen).all(func(u): return not p._party().has(u.id)) and p._muster(party_seen,[]).all(func(o): return o.units.all(func(id): return not p._party().has(id))),"No other job takes the party, "+side)
		far.position = party_seen.waypoints["gunline:"+target.id]
		party_seen.time += 100.0
		moves = p._prepare(party_seen)
		check(moves.any(func(o): return o.units == [p.prep.spotter] and o.target == "spot:"+target.id),"Spotter goes forward when a gun is in range, "+side)
		far.position = party_seen.home
		p._prepare(party_seen)
		check(float(p.prep.ready) < 0.0,"Firing clock pauses when no gun is in range, "+side)
		far.position = party_seen.waypoints["gunline:"+target.id]
		p._prepare(party_seen)
		var saved_prep: Dictionary = p.export_tactics()
		var again = Commander.provider_for("armor","hard")
		again.restore_tactics(saved_prep)
		check(again.export_tactics() == saved_prep,"Preparation party round-trips exactly, "+side)
		# Without fire, preparation ends at its bound.
		p = Commander.provider_for("infantry_rush","hard")
		gun.fire_mission = {}
		seen.time = 1000.0
		p.phase = "massing"
		p.attack_wait = 0.0
		p._post(seen)
		p._watch(seen)
		p._waves(seen,actions,{"events":[]})
		seen.time += p.PREP_LIMIT
		p._waves(seen,actions,{"events":[]})
		check(p.phase == "attacking" and p.counters.prep_timeouts == 1,"Preparation without observed fire is bounded, "+side)
		# Guns still driving up do not consume the firing window; the travel bound still ends the wait.
		p = Commander.provider_for("infantry_rush","hard")
		var near: Vector2 = gun.position
		gun.position = seen.objectives[0].position+Vector2(0,900)
		seen.time = 1000.0
		p.phase = "massing"
		p.attack_wait = 0.0
		p._post(seen)
		p._watch(seen)
		p._waves(seen,actions,{"events":[]})
		seen.time += p.PREP_LIMIT+10.0
		p._waves(seen,actions,{"events":[]})
		check(p.phase == "massing" and p.prep.ready < 0.0,"Out-of-range guns keep preparation waiting, "+side)
		seen.time = 1000.0+p.PREP_TRAVEL
		p._waves(seen,actions,{"events":[]})
		check(p.phase == "attacking","Preparation travel is bounded, "+side)
		gun.position = near
		# No assets: no preparation wait.
		p = Commander.provider_for("infantry_rush","hard")
		seen.own.units.erase(gun)
		seen.time = 1000.0
		p.phase = "massing"
		p.attack_wait = 0.0
		p._post(seen)
		p._watch(seen)
		p._waves(seen,actions,{"events":[]})
		check(p.phase == "attacking" and p.counters.prep_started == 0,"No preparation wait without guns, aircraft or drones, "+side)
	game.queue_free()
	await process_frame
	print("PASS test_hard_counter" if failures == 0 else "FAILED test_hard_counter: %d" % failures)
	quit(0 if failures == 0 else 1)

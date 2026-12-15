extends SceneTree

# Merged short commander rule checks. Each sub-test builds its own Match/Orders, so no state carries over.
# Add new small commander rule checks here as another `_check_*` call instead of a new tests/ file.
const Orders = preload("res://campaign/commander/orders.gd")
const Match = preload("res://campaign/commander/match.gd")
const Scripted = preload("res://campaign/commander/scripted_commander.gd")
const Recorder = preload("res://campaign/commander/recorder.gd")
const Spatial = preload("res://campaign/commander/spatial_capture.gd")
const Replay = preload("res://campaign/commander/replay_provider.gd")
var failures := 0

class PointProvider extends "res://campaign/commander/external_provider.gd":
	func _init() -> void:
		super({"non_blocking":true})
	func decide(observation: Dictionary, _actions: Dictionary, context: Dictionary) -> Dictionary:
		if context.decision != 0: return _choice({"orders":[]})
		var unit: Dictionary = observation.own.units[0]
		var point: Vector2 = unit.position+Vector2(12.25,0.5)
		return _choice({"orders":[{"type":"scout_area","units":[unit.id],"target":"point:%.3f,%.3f" % [point.x,point.y]}]})

func check(ok: bool, message: String) -> void:
	if not ok:
		failures += 1
		printerr("FAIL: ",message)

func _initialize() -> void:
	_check_invalid_order_type()
	_check_miner_resources()
	_check_builder_exit()
	_check_spatial_capture()
	_check_exact_positions()
	_check_fire_and_maneuver_parity()
	print("PASS: commander rules (invalid order types, miner resources, spatial capture, fire and maneuver parity)" if failures == 0 else "FAILED test_commander_rules")
	quit(0 if failures == 0 else 1)

func _check_exact_positions() -> void:
	var m := Match.new({"scenario":"economy","condition":"accelerated","record":false,
		"provider":Scripted.new(),"blue_provider":Scripted.new()})
	for side: String in ["red","blue"]:
		var issued = m.orders if side == "red" else m.blue_orders
		var obs: Dictionary = m.observation(side,m.knowledge if side == "red" else m.blue_knowledge,issued)
		var unit: Dictionary = m._red_units(side).values().filter(func(u): return u.kind == "rifle")[0]
		var point: Vector2 = unit.position+Vector2(6.25,0.5)
		var target := "point:%.3f,%.3f" % [point.x,point.y]
		point = Orders.resolve(target,obs)
		var spec := {"type":"scout_area","units":[unit.id],"target":target}
		var legal := Orders.available(obs,m.forces)
		check(legal.position_targets.bounds == obs.map_bounds,"Exact movement publishes actual map bounds for "+side)
		check(Orders.option_count(legal).continuous_target_types == Orders.POSITION_TYPES,"Continuous coordinate choices are identified separately from finite option totals")
		for kind: String in Orders.POSITION_TYPES:
			spec.type = kind
			var result: Dictionary = issued.execute(spec,obs,m.forces,0.0)
			check(result.status == "accepted" and unit.destination == point,"Exact %s destination for %s" % [kind,side])
		var params := {"type":"defend_position","units":[unit.id],"target":target,"route":"woods","priority":"armor","stance":"cautious","withdraw_at":40}
		check(issued.execute(params,obs,m.forces,0.0).status == "accepted","Parameterized order accepted")
		var ongoing: Dictionary = issued.order_of(unit.id)
		check(ongoing.route == "woods" and ongoing.priority == "armor" and ongoing.stance == "cautious" and ongoing.withdraw_at == 40 and ongoing.goal == point,"Ongoing order retains route, priority, stance, withdrawal and per-unit goal")
		var updated: Dictionary = m.observation(side,m.knowledge if side == "red" else m.blue_knowledge,issued)
		check(updated.own.units.any(func(u): return u.id == unit.id and u.destination == point and u.order.stance == "cautious"),"Normal faction observation carries full ongoing order and current destination")
		var before: Dictionary = issued.export_state()
		var assigned: String = issued.assigned[unit.id]
		for bad: Variant in ["point:","point:1,2,3","point:one,2","point:nan,2","point:inf,2","point:1e999,2","point:-99999,0",null,7]:
			spec.target = bad
			check(issued.execute(spec,obs,m.forces,0.0).status == "rejected","Malformed/out-of-bounds position rejected: "+str(bad))
		check(issued.assigned[unit.id] == assigned and unit.destination == point,"Invalid position preserves previous movement")
		spec.target = target
		unit["immobile"] = true
		check(issued.execute(spec,obs,m.forces,0.0).status == "rejected","Unreachable exact position rejected")
		check(issued.assigned[unit.id] == assigned and unit.destination == point,"No-route rejection preserves assignment and destination")
		unit.erase("immobile")
		var second: Dictionary = obs.own.units.filter(func(u): return u.id != unit.id and u.role != "truck")[0]
		var roster: Dictionary = m._red_units(side)
		roster[second.id]["immobile"] = true
		spec.units = [unit.id,second.id]
		check(issued.execute(spec,obs,m.forces,0.0).status == "rejected","A group with one unreachable unit is rejected as a whole")
		check(issued.assigned[unit.id] == assigned and unit.destination == point,"Group preflight does not partially move a reachable member")
		roster[second.id].erase("immobile")
		spec.units = [unit.id]
		var wall := m.forces.field.fine_key(point)
		m.forces.field.structures[wall] = "wall"
		check(issued.execute(spec,obs,m.forces,0.0).status == "rejected","Blocked terrain is rejected without a nearby substitute")
		m.forces.field.structures.erase(wall)
		check(before.orders == issued.export_state().orders,"Rejected positions do not supersede active orders")
		for kind: String in ["fire_mission","launch_uav","suppress","flank","paradrop","withdraw"]:
			spec.type = kind
			check(Orders.validate(spec,obs) != "","Coordinate targets cannot bypass "+kind+" restrictions")
		var bounds: Array = obs.map_bounds
		check(Orders.resolve("point:%s,%s" % [bounds[0],bounds[1]],obs) != null,"Minimum map edge accepted")
		check(Orders.resolve("point:%s,%s" % [bounds[0]+bounds[2],bounds[1]],obs) == null,"Maximum map edge rejected")
		var narrow := obs.duplicate()
		narrow.map_bounds = [0,0,10,10]
		check(Orders.resolve("point:10,2",narrow) == null,"Position bounds follow the current map")
		var gun: String = m.forces.add_enemy_product("artillery_105",unit.position) if side == "red" else m.forces.add_product("artillery_105",unit.position)
		obs = m.observation(side,m.knowledge if side == "red" else m.blue_knowledge,issued)
		var gun_order := {"type":"attack_objective","units":[gun],"target":target}
		check(issued.execute(gun_order,obs,m.forces,0.0).status == "accepted" and m._red_units(side)[gun].destination == point,"Artillery moves to exact coordinates without attack standoff")

	# Exercise normal provider -> match -> recorder -> replay with fractional coordinates.
	var source := Match.new({"match_id":"test-exact-position","seed":2,"time_limit":12.0,"provider":PointProvider.new(),"record":true})
	var first: Dictionary = source.run()
	var rows := Recorder.read_lines(source.recorder.folder.path_join("decisions.jsonl"))
	var inputs := Recorder.read_lines(source.recorder.folder.path_join("inputs.jsonl"))
	var opening: Dictionary = rows[0].decision
	check(opening.orders[0].target.begins_with("point:") and opening.executions[0].status == "accepted","External model-format point is accepted and recorded")
	var id: String = opening.orders[0].units[0]
	var goal: Vector2 = Orders.resolve(opening.orders[0].target,source.observation())
	check(source.forces._enemies[id].position.distance_to(goal) < 1.0,"Normal simulation moves to the chosen fractional position")
	var replay := Replay.new(inputs,"test-exact-position")
	var copy := Match.new({"seed":2,"time_limit":12.0,"record":false,"provider":replay,"blue_replay":replay})
	var second: Dictionary = copy.run()
	check(second.hashes == first.hashes and second.result == first.result,"Exact positions replay with identical decision hashes and outcome")

func _check_invalid_order_type() -> void:
	var orders := Orders.new()
	for invalid: Variant in [null, 3, {}, []]:
		var result: Dictionary = orders.execute({"type":invalid},{},null,0.0)
		check(result.status == "rejected" and result.reason != "","malformed order type was not rejected: "+str(invalid))
	check(orders.orders.is_empty() and orders.assigned.is_empty(),"malformed orders changed active assignments")

func _check_miner_resources() -> void:
	var match_game := Match.new({"scenario":"economy","condition":"accelerated","record":false,
		"provider":Scripted.new(),"blue_provider":Scripted.new()})
	for kind: String in ["iron_mine","rare_earth_mine"]:
		var expected := "iron" if kind == "iron_mine" else "rare_earth"
		var before := {}
		for side: String in ["blue","red"]:
			var roster: Dictionary = match_game.forces._units if side == "blue" else match_game.forces._enemies
			var producer = match_game.production if side == "blue" else match_game.red_production
			before[side] = roster.keys()
			var builder: Dictionary = roster.values().filter(func(u): return u.get("builder",false))[0]
			var id: String = producer.add_building(kind,builder.position)
			producer.buildings[id].build_remaining = 0.01
			builder.build_project = id
			builder.destination = null
		match_game._step_economy(0.02)
		for side: String in ["blue","red"]:
			var roster: Dictionary = match_game.forces._units if side == "blue" else match_game.forces._enemies
			var miners: Array = roster.values().filter(func(u): return u.id not in before[side] and u.get("miner",false))
			check(miners.size() == 1 and miners[0].get("resource","") == expected,
				side+" included "+kind+" Miner keeps its resource through the normal Match economy callback: "+str(miners))

func _check_builder_exit() -> void:
	var m := Match.new({"scenario":"economy","condition":"accelerated","record":false,
		"provider":Scripted.new(),"blue_provider":Scripted.new()})
	for side: String in ["blue","red"]:
		var roster: Dictionary = m.forces._units if side == "blue" else m.forces._enemies
		var producer = m.production if side == "blue" else m.red_production
		var builder: Dictionary = roster.values().filter(func(u): return u.get("builder",false))[0]
		var site: String = producer.add_building("barracks",builder.position,true)
		builder.build_project = site
		builder.destination = null
		m._builders(side)
		var front: Vector2 = m.Production.bay_point("barracks",producer.buildings[site].position)
		check(builder.get("build_project","") == "" and builder.destination == front,side+" commander dozer leaves its completed building through the front")
		for i in 600:
			if builder.destination == null: break
			m.forces._advance(builder,0.1)
		check(builder.position.is_equal_approx(front),side+" commander dozer reaches its front exit")
		var next := front+Vector2(20,0)
		m.forces._assign_route(builder,next)
		builder.build_project = site
		m._builders(side)
		check(builder.destination == next,side+" completion preserves a subsequent move order")

func _check_spatial_capture() -> void:
	var m := Match.new({"match_id":"test-commander-capture","provider":Scripted.new({}),"scenario":"economy","condition":"accelerated","capture_spatial":true,"fire_support_start":true,"record":true})
	check(m.forces._units.values().any(func(u): return u.has("artillery")) and m.forces._enemies.values().any(func(u): return u.has("artillery")),"Research start gives both factions artillery")
	check(m.red_economy.stockpiles.uas_small_isr == m.blue_economy.stockpiles.uas_small_isr and m.red_economy.stockpiles.uas_small_isr >= 3,"Research start gives matched ISR stock")
	m._decide("tick")
	m.recorder.close()
	m.recorder = null
	var rows := Recorder.read_lines("res://data/matches/test-commander-capture/decisions.jsonl")
	check(rows.size() == 1,"Normal decision entry point writes a record")
	if rows.size() == 1:
		var row: Dictionary = rows[0]
		var grid: Dictionary = row.observation.spatial
		check(grid.time == row.context.time and grid.tick == row.context.tick,"Capture and decision share time/tick")
		check(grid.side == "red" and grid.columns == 32,"Capture identifies the observing faction and resolution")
		for key in ["terrain","hills","infantry_visible","vehicle_visible"]:
			var count := 0
			for run: Array in grid[key]: count += int(run[1])
			check(count == grid.rows*grid.columns,"RLE layer has every cell: "+key)
		# Moving an unseen ordinary opponent cannot populate the capture with positions.
		var before := Spatial.capture(m.forces,m.knowledge,m.time(),m.tick)
		for unit: Dictionary in m.forces._units.values(): unit.position += Vector2(5,0)
		var after := Spatial.capture(m.forces,m.knowledge,m.time(),m.tick)
		check(before == after,"Detection masks do not depend on hidden ordinary enemy locations")
		var path := "res://outputs/commander-spatial-review/record.json"
		DirAccess.make_dir_recursive_absolute(ProjectSettings.globalize_path("res://outputs/commander-spatial-review"))
		var file := FileAccess.open(path,FileAccess.WRITE)
		file.store_string(JSON.stringify(row))
		file.close()

func _check_fire_and_maneuver_parity() -> void:
	const Diff = preload("res://campaign/commander/difficulty_strategy.gd")
	const Defender = preload("res://campaign/commander/blue_defender.gd")
	var m := Match.new({"scenario":"economy","condition":"accelerated","record":false,
		"provider":Diff.new({"difficulty":"hard"}),"blue_provider":Scripted.new()})
	for side: String in ["red","blue"]:
		var issued = m.orders if side == "red" else m.blue_orders
		var kn = m.knowledge if side == "red" else m.blue_knowledge
		# _red_units returns a snapshot. Read new spawns from the live roster.
		var roster: Dictionary = m.forces._enemies if side == "red" else m.forces._units
		var opp: Dictionary = m._red_units("blue" if side == "red" else "red")
		var rifles: Array = roster.values().filter(func(u): return u.kind == "rifle" and u.get("drone_role","") == "")
		var extra_id: String = m.forces.add_enemy_product("infantry",rifles[0].position+Vector2(3,0)) if side == "red" else m.forces.add_product("infantry",rifles[0].position+Vector2(3,0))
		rifles.append(roster[extra_id])
		var foe: Dictionary = opp.values()[0]
		kn.visible[foe.id] = true
		kn.reports[foe.id] = {"id":foe.id,"type":"unit","kind":foe.kind,"position":rifles[0].position+Vector2(20,0),"last_seen":0.0,"hp_fraction":1.0}
		var obs: Dictionary = m.observation(side,kn,issued)
		var legal := Orders.available(obs,m.forces)
		for otype: String in ["get_cover","prone","bound_advance"]:
			check(legal.orders.any(func(o): return o.type == otype),"%s AI commander is offered %s in combat" % [side,otype])
		var r_prone: Dictionary = issued.execute({"type":"prone","units":[rifles[0].id],"down":true},obs,m.forces,0.0)
		check(r_prone.status == "accepted" and float(rifles[0].get("prone_down_s",0.0)) > 0.0,"%s executes prone order" % side)
		var r_up: Dictionary = issued.execute({"type":"prone","units":[rifles[0].id],"down":false},obs,m.forces,0.0)
		check(r_up.status == "accepted","%s executes stand-up order" % side)
		var r_cov: Dictionary = issued.execute({"type":"get_cover","units":[rifles[0].id]},obs,m.forces,0.0)
		check(r_cov.status == "accepted","%s executes get_cover order" % side)
		var pt: Vector2 = rifles[0].position+Vector2(18,0)
		var r_bnd: Dictionary = issued.execute({"type":"bound_advance","units":[rifles[0].id,rifles[1].id],"target":"point:%.1f,%.1f" % [pt.x,pt.y]},obs,m.forces,0.0)
		check(r_bnd.status == "accepted" and rifles[0].has("bound_drill") and rifles[1].has("bound_drill"),"%s executes bound_advance drill" % side)
		# Scripted / Fronts / Difficulty strategies emit bound_advance and get_cover under contact.
		var hold := issued.execute({"type":"hold","units":[rifles[0].id,rifles[1].id]},obs,m.forces,0.1)
		m.forces._step_retrograde(0.5)
		check(hold.status == "accepted" and m.forces.bound_drills.is_empty() and rifles[0].destination == null and rifles[1].destination == null,"%s Hold replaces the whole bound without a later restart" % side)
		rifles[0].erase("prone_down_s")
		rifles[0].erase("prone")
		rifles[0]["suppression"] = 20.0
		obs = m.observation(side,kn,issued)
		var strat := Diff.new({"difficulty":"medium"})
		var pair := [rifles[0].id,extra_id]
		var local_target := "point:%.1f,%.1f" % [pt.x,pt.y]
		var sample_orders: Array = [{"type":"attack_objective","units":pair,"target":local_target}]
		var lone_id: String = m.forces.add_enemy_product("infantry",rifles[0].position+Vector2(0,8)) if side == "red" else m.forces.add_product("infantry",rifles[0].position+Vector2(0,8))
		roster[lone_id]["suppression"] = 25.0
		obs = m.observation(side,kn,issued)
		strat._apply_fire_and_maneuver(obs,sample_orders)
		check(sample_orders.any(func(o): return o.type == "bound_advance") and sample_orders.any(func(o): return o.type == "get_cover"),
			"%s AI strategy upgrades contact wave to bound_advance and orders suppressed open infantry to get_cover" % side)
		# Armor never bounds; it stays on Attack Move and fires from its own range (trials 2026-12-14).
		var armored_obs: Dictionary = obs.duplicate(true)
		armored_obs.own.units.append({"id":"ARM","kind":"armored_car","product":"bradley","role":"combat","position":rifles[0].position+Vector2(-12,0),"fire_range":60.0,"order":{}})
		var with_armor: Array = [{"type":"attack_objective","units":pair+["ARM"],"target":local_target}]
		strat._apply_fire_and_maneuver(armored_obs,with_armor)
		check(with_armor[0].type == "attack_objective" and with_armor[0].units == ["ARM"] and with_armor.any(func(o): return o.type == "bound_advance" and o.units == pair),"%s AI bounds infantry only; armor stays on Attack Move" % side)
		var far :={"type":"attack_objective","units":pair,"target":"enemy_base","route":"north"}
		var travel := [far.duplicate(true)]
		strat._apply_fire_and_maneuver(obs,travel)
		check(travel[0] == far and not travel.any(func(o): return o.type == "bound_advance"),side+" keeps the original long march and route even with local contact")
		var unseen := obs.duplicate(true)
		unseen.contacts.clear()
		var stale := [{"type":"attack_objective","units":pair,"target":local_target}]
		strat._apply_fire_and_maneuver(unseen,stale)
		check(stale[0].type == "attack_objective",side+" a remembered contact cannot trigger a bound")
		var split := [{"type":"attack_objective","units":pair+[lone_id],"target":local_target}]
		for u in obs.own.units:
			if u.id == lone_id: u.position += Vector2(200,0)
			if u.id in pair: u.order = {"type":"attack_objective","target":"enemy_base","status":"accepted"}
		strat._apply_fire_and_maneuver(obs,split)
		check(split[0].units == [lone_id] and split[1].units == pair,side+" distant members stay on Attack Move")
		strat.phase = "attacking"
		strat.wave = pair.duplicate()
		strat._wave_target = "enemy_base"
		var ongoing := []
		strat._apply_fire_and_maneuver(obs,ongoing)
		var bounds := ongoing.filter(func(o): return o.type == "bound_advance")
		check(bounds.size() == 1,side+" an ongoing march reacts to local contact")
		if bounds.size() == 1:
			var centre: Vector2 = (rifles[0].position+roster[extra_id].position)*0.5
			var endpoint: Vector2 = Orders.resolve(bounds[0].target,obs)
			check(absf(centre.distance_to(endpoint)*Orders.World.METRES_PER_UNIT-150.0) < 0.01,side+" local order ends three legs away")
			var result: Dictionary = issued.execute(bounds[0],obs,m.forces,1.0)
			check(result.status == "accepted",side+" commander accepts the short bound")
			var retreat := [{"type":"withdraw","units":pair,"target":"home"}]
			strat._apply_fire_and_maneuver(obs,retreat)
			check(not retreat.any(func(o): return o.type == "bound_advance"),side+" a fresh withdrawal takes precedence")
			for u in obs.own.units:
				if u.id in pair: u.order = {"type":"bound_advance","target":bounds[0].target,"status":"completed"}
			obs.reports.clear()
			var next := []
			strat._apply_fire_and_maneuver(obs,next)
			check(next.size() == 1 and next[0].type == "attack_objective" and next[0].target == "enemy_base" and next[0].units == pair,side+" resumes the strategic objective when contact ends")
			issued.execute({"type":"hold","units":pair},obs,m.forces,2.0)
			m.forces._step_retrograde(0.5)
		if side == "blue":
			check(Defender.apply({"type":"prone","unit":lone_id,"down":true},m.forces) == "","BlueDefender supports prone on infantry")

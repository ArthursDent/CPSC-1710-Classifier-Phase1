extends "res://campaign/forces_core.gd"

# Forces, part 1b: group maneuvers. Group scripts (flanks, bombardment), the fall-back drill, seek cover, the
# bounding advance and flanking. The unit, combat and step loop they build on are in forces_core.gd; core calls in
# through the _step_group_scripts and _step_retrograde stubs.

# Group scripts run about once a second: player formations attach to a Commander, while model flanks use a leaderless
# `orphan_script` host.
const SCRIPT_PERIOD := 1.0
var _script_clock := 0.0

func set_group_script(group: Array, script: String, plan := {}, side := "blue") -> void:
	var roster: Dictionary = _enemies if side == "red" else _units
	for id in group:
		var record: Dictionary = roster.get(id,{}).get("commander",roster.get(id,{}).get("orphan_script",{}))
		if record.is_empty(): continue
		record.erase("flank")
		if script == "": record.erase("script")
		else:
			record["script"] = script
			if not plan.is_empty(): record["flank"] = plan.duplicate(true)

# A new player or commander order to any member ends the group's flank order, whether or not the host is selected.
func end_flank(ids: Array, side := "blue") -> void:
	var roster: Dictionary = _enemies if side == "red" else _units
	for host: Dictionary in roster.values():
		var record: Dictionary = host.get("commander",host.get("orphan_script",{}))
		if record.get("script","") not in ["left_flank","right_flank"]: continue
		var members: Array = [host.id]+record.group
		if not ids.any(func(id): return members.has(id)): continue
		record.erase("script")
		record.erase("flank")
		for id in members:
			if roster.has(id):
				roster[id].erase("flank_leg")
				roster[id].erase("flank_cover")

# `early`: the flankers set off at once, before the base of fire engages (a flank begun at first sight).
func start_ai_flank(ids: Array, target_id: String, side: String, faction: String, early := false) -> String:
	var roster: Dictionary = _enemies if faction == "red" else _units
	var opponents: Dictionary = _units if faction == "red" else _enemies
	if side not in ["left","right"]: return "Flank side is left or right"
	if ids.size() < 2: return "Flank needs at least two ground combat units"
	var unique := {}
	for id: String in ids:
		if unique.has(id): return "Choose each flank unit only once"
		unique[id] = true
		if not roster.has(id): return "Unit %s is not available" % id
		var unit: Dictionary = roster[id]
		if is_air(unit) or is_building(unit) or unit.get("unarmed",false) or unit.get("drone_role","") != "":
			return "Select only ground combat units"
	var target: Dictionary = opponents.get(target_id,{})
	if target.is_empty() or target.hp <= 0.0: return "Flank target is no longer available"
	if is_air(target) or is_building(target): return "Flank needs a ground-unit target"
	if not (red_sees(target) if faction == "red" else _visible.has(target_id)): return "Flank target is no longer visible"
	var members: Array = ids.map(func(id): return roster[id])
	var roles: Array = members.map(func(unit): return Formations.role_of(unit))
	# A defender is stopped, or still walking to its cover (seek_cover), and not attack-moving.
	# Groups under 5 (e.g. a flank restarted by survivors) keep the quarter: 2 of 4 lost woods seed 6 (trace 2026-12-15).
	var defending: bool = ids.size() >= 5 and (target.destination == null or target.get("seeking_cover",false)) and not target.get("attack_move",false)
	var halves: Array = Formations.flank_halves(roles,Combat.AI_FLANK_DEFENDER_SHARE if defending else Formations.FLANK_SHARE)
	if halves.count(true) == 0: return "Flank group has no eligible flankers"
	var flankers: Array[String] = []
	for i in ids.size():
		if halves[i]: flankers.append(ids[i])
	var centre := Vector2.ZERO
	for unit: Dictionary in members:
		centre += unit.position/float(members.size())
	var approach := centre.direction_to(target.position)
	if approach.length_squared() < 0.0001: approach = Vector2.RIGHT
	var host_id := ""
	for id: String in ids:
		if not roster[id].has("commander"):
			host_id = id
			break
	if host_id == "": return "Flank needs a selected unit without an embarked Commander to host the controller"
	var sign := -1 if side == "left" else 1
	roster[host_id]["orphan_script"] = {
		"script":"left_flank" if side == "left" else "right_flank",
		"group":ids.duplicate(),
		"flank":{
			"side":sign,"flankers":flankers,"point":target.position,"target_id":target_id,
			"approach_angle":approach.angle(),"fixed_side":true,
			"waypoints":{},"go":false,"early":early
		}
	}
	return ""

func _step_group_scripts(delta: float) -> void:
	_script_clock += delta
	if _script_clock < SCRIPT_PERIOD: return
	_script_clock = 0.0
	for host: Dictionary in _units.values():
		var record: Dictionary = host.get("commander",host.get("orphan_script",{}))
		if record.get("script","") == "tactical_bombardment":
			_script_bombard(host,record,["small"],false)
		elif record.get("script","") == "strategic_bombardment":
			_script_bombard(host,record,["medium","large"],true)
		elif record.get("script","") in ["left_flank","right_flank"]:
			_script_flank(host,record,"blue")
	for host: Dictionary in _enemies.values():
		var record: Dictionary = host.get("commander",host.get("orphan_script",{}))
		if record.get("script","") in ["left_flank","right_flank"]:
			_script_flank(host,record,"red")

# Tactical Bombardment: Drone Infantry in the group hunt and kill with attack drones; artillery in the group fires on
# what an ISR drone (else any infantry) of the group can see, when it is in range.
func _script_tactical_bombardment(host: Dictionary, record: Dictionary) -> void:
	_script_bombard(host,record,["small"],false)

# Strategic Bombardment (Level 3) is the same hunt and call for fire with medium/long-range drone teams, plus the
# group's F/A-18s as the alternative: they are sent up and may be called only while no enemy anti-air is visible.
func _script_bombard(host: Dictionary, record: Dictionary, sizes: Array, jets: bool) -> void:
	var members: Array[Dictionary] = []
	for id in [host.id]+record.group:
		if _units.has(id) and _units[id].hp > 0.0 and not members.any(func(m): return m.id == id): members.append(_units[id])
	var ids: Array = members.map(func(m): return m.id)
	# The script launches a spotting ISR UAV from each drone squad of its size and keeps it ahead of the group,
	# so enemies are found before the hunt and the call for fire begin.
	for squad: Dictionary in members:
		if not squad.get("has_drone",false) or not sizes.has(squad.get("drone_size","small")): continue
		var size: String = squad.get("drone_size","small")
		var scout_id: String = squad.drones.get("isr","")
		if scout_id == "" and launch_error(squad.id,"isr",size) == "":
			scout_id = launch_drone(squad.id,"isr",size)
		if scout_id != "" and _units.has(scout_id) and _units[scout_id].destination == null and _units[scout_id].get("mode","") != "returning":
			var ahead: Vector2 = host.get("watch_direction",Vector2.LEFT)
			submit_move(scout_id,squad.position+ahead*drone_spec("isr",size).range*0.6)
	var seen: Array = []
	for enemy: Dictionary in _enemies.values():
		if enemy.hp > 0.0 and _visible.has(enemy.id) and not is_air(enemy) and not is_building(enemy): seen.append(enemy)
	if seen.is_empty(): return
	for squad: Dictionary in members:
		if not squad.get("has_drone",false) or not sizes.has(squad.get("drone_size","small")): continue
		var reach: float = squad.get("fire_range",300.0)
		var prey := {}
		var best := INF
		for enemy: Dictionary in seen:
			var d: float = squad.position.distance_to(enemy.position)
			if d <= reach and d < best:
				best = d
				prey = enemy
		if prey.is_empty(): continue
		var drone_id: String = squad.drones.get("fpv","")
		if drone_id == "":
			drone_id = launch_drone(squad.id,"fpv",squad.get("drone_size","small"))
		if drone_id != "" and not _enemies.has(String(_units.get(drone_id,{}).get("target",""))):
			submit_attack(drone_id,prey.id)
	var anti_air := seen.any(func(e): return e.get("anti_air",false) or e.get("variant","") in ["s300","anti_air"] or e.get("sa7",false))
	var callable: Array = ids
	if jets:
		for jet: Dictionary in members:
			if jet.get("variant","") == "f18" and jet.get("landed",true) and not anti_air and not out_of_fuel(jet) and not jet.has("returning"):
				submit_move(jet.id,host.position)
		if anti_air: callable = ids.filter(func(id): return _units[id].get("variant","") != "f18")
	var guns: Array = members.filter(func(m): return callable.has(m.id) and ((artillery_ready(m) and m.reload <= 0.000001) or m.get("variant","") == "f18") and not _enemies.has(String(m.get("focus",""))))
	if guns.is_empty(): return
	var spotters: Array = []
	for unit: Dictionary in _units.values():
		if unit.get("drone_role","") == "isr" and ids.has(unit.get("operator","")): spotters.append(unit)
	spotters.append_array(members.filter(func(m): return can_call_fire(m)))
	for enemy: Dictionary in seen:
		for spotter: Dictionary in spotters:
			if _can_see(spotter,enemy) and _call_fire(spotter,enemy.id,callable) == "": return

# Fall Back, the retrograde drill (user, 2026-11-27). The group splits into a left and a right half that take
# turns: one stands and covers while the other bounds back toward the rally point, each bound passing the other
# half. All cover aims at the nearest pursuer (aimed fire hits twice as often as area fire and suppresses as well);
# with nothing in sight it area-suppresses where an enemy was last seen. A pursuer is a seen ground enemy within its
# reach or the group's. Each covering unit that carries smoke throws it halfway to a pursuer that can reach that unit;
# smoke blocks sight and fire both ways. Works for whichever side the player controls (`drill.side`). A unit carries a few (workbook, `smoke_used`)
# and refills stopped near the kind of building that makes it, or any Logistics Center. Ends when both are there; any other order takes that unit out (`unit.retro`).
# A drill: {number, halves:[ids,ids], mover, leg, longest, starts:{id}, goals:{id}, threat (once an enemy was seen)}.
const RETRO_PERIOD := 0.5
const SMOKE_REFILL_REACH := 100.0 # Map units; the same reach as a Barracks rearm.
var retro_drills: Array = []
var bound_drills: Array = []
var bound_notice := ""
var _retro_clock := 0.0

func can_fall_back(unit: Dictionary) -> bool:
	return not unit.is_empty() and FIRE_RANGE.has(unit.get("kind","")) and not unit.get("unarmed",false) and not unit.has("artillery") \
		and unit.get("drone_role","") == "" and not unit.get("aircraft",false) and unit.get("drones",{}).is_empty()

func start_fall_back(ids: Array, point: Vector2) -> String:
	if not _in_bounds(point):
		return "Outside the theatre"
	var roster := controlled_units() # Either faction's player (Red in the two-site development mode).
	var members: Array = ids.filter(func(id): return can_fall_back(roster.get(id,{})))
	if members.size() < 2:
		return "Fall Back needs two or more armed ground units"
	var centre := Vector2.ZERO
	for id: String in members:
		centre += roster[id].position/members.size()
	if centre.distance_to(point) < 1.0:
		return "Pick a rally point away from the group"
	var across: Vector2 = centre.direction_to(point).orthogonal()
	members.sort_custom(func(a,b): return roster[a].position.dot(across) < roster[b].position.dot(across))
	var number := 1
	for drill: Dictionary in retro_drills:
		number = maxi(number,int(drill.number)+1)
	var half := ceili(members.size()/2.0)
	var drill := {"number":number,"side":controlled_side,"halves":[members.slice(0,half),members.slice(half)],"mover":1,"leg":0,"longest":0.0,"starts":{},"goals":{}}
	set_group_script(members,"")
	end_flank(members)
	for id: String in members:
		var unit: Dictionary = roster[id]
		submit_stop(id)
		_wake_from_prone(unit,true)
		unit.erase("capture")
		unit.erase("bound_drill")
		var goal: Vector2 = point+(unit.position-centre) # Everyone keeps their place in the group.
		if not _in_bounds(goal): goal = point
		drill.starts[id] = unit.position
		drill.goals[id] = goal
		drill.longest = maxf(drill.longest,unit.position.distance_to(goal))
		unit["retro"] = number
	if _step_drill(drill):
		retro_drills.append(drill)
	return ""

func _step_retrograde(delta: float) -> void:
	_retro_clock += delta
	if _retro_clock < RETRO_PERIOD: return
	var elapsed := _retro_clock
	_retro_clock = 0.0
	retro_drills = retro_drills.filter(_step_drill)
	bound_drills = bound_drills.filter(func(d): return _step_bound_drill(d,elapsed))
	_refill_smoke()

func smoke_left(unit: Dictionary) -> int:
	return maxi(0,int(ProductionData.SETTINGS.get("unit_smoke",1.0))-int(unit.get("smoke_used",0)))

func _refill_smoke() -> void:
	for roster: Dictionary in [_units,_enemies]:
		for unit: Dictionary in roster.values():
			if not unit.has("smoke_used") or unit.destination != null or unit.has("retro"): continue
			var maker: String = ProductionData.PRODUCTS.get(unit.get("variant",""),{}).get("building","")
			for building: Dictionary in _own_buildings(unit).values():
				if building.get("kind","") in [maker,"logistics_center"] and _usable_factory(building) and unit.position.distance_to(building.position) <= SMOKE_REFILL_REACH:
					unit.erase("smoke_used")
					break

# The drill's own roster (saves from before the side was kept are Blue).
func _drill_roster(drill: Dictionary) -> Dictionary:
	return _enemies if drill.get("side","blue") == "red" else _units

# Moves one drill along. False once it is over.
func _step_drill(drill: Dictionary) -> bool:
	var roster := _drill_roster(drill)
	for i in 2:
		drill.halves[i] = drill.halves[i].filter(func(id): return roster.has(id) and roster[id].get("retro",0) == drill.number)
	var members: Array = drill.halves[0]+drill.halves[1]
	if members.is_empty():
		return false
	if drill.halves[0].is_empty() or drill.halves[1].is_empty(): # Nobody left to cover: just get back.
		for id: String in members:
			roster[id].erase("suppress_at")
			roster[id].erase("focus")
			_retro_move(drill,id,drill.goals[id])
			roster[id].erase("retro")
		return false
	var bound: float = ProductionData.SETTINGS.get("retro_bound_m",30.0)/World.METRES_PER_UNIT
	var pursuer := _retro_pursuer(drill,members)
	if drill.leg > 0 and drill.halves[drill.mover].any(func(id): return roster[id].destination != null):
		_retro_cover(drill,drill.halves[1-drill.mover],pursuer)
		return true
	if drill.leg > 0 and (drill.leg-1)*bound >= drill.longest: # Both halves have made their last bound.
		for id: String in members:
			roster[id].erase("suppress_at")
			roster[id].erase("focus")
			roster[id].erase("retro")
		return false
	drill.leg += 1
	drill.mover = 1-int(drill.mover)
	for id: String in drill.halves[drill.mover]:
		_retro_move(drill,id,drill.starts[id].move_toward(drill.goals[id],drill.leg*bound))
	_retro_cover(drill,drill.halves[1-drill.mover],pursuer)
	return true

func _retro_move(drill: Dictionary, id: String, to: Vector2) -> void:
	var unit: Dictionary = _drill_roster(drill)[id]
	if unit.position.distance_to(to) > 0.5 and not _retro_route(drill,unit,to): # An impassable bound: head for the goal.
		_retro_route(drill,unit,drill.goals[id])
	unit["retro"] = drill.number

# submit_move works on the controlled roster only; a drill keeps running if control changes side.
func _retro_route(drill: Dictionary, unit: Dictionary, to: Vector2) -> bool:
	if controlled_units().has(unit.id): return submit_move(unit.id,to)
	if not _assign_route(unit,to): return false
	unit.erase("focus")
	unit.erase("suppress_at")
	return true

func _drill_sees(drill: Dictionary, enemy: Dictionary) -> bool:
	return red_sees(enemy) if drill.get("side","blue") == "red" else _visible.has(enemy.id)

# The seen ground enemy nearest the group that is close enough to matter, or {}: within its own reach or the
# group's of some member (audit 2026-11-27: one spotted far off drew all the smoke). Remembers where it was.
func _retro_pursuer(drill: Dictionary, members: Array) -> Dictionary:
	var roster := _drill_roster(drill)
	var centre := Vector2.ZERO
	var reach := 0.0
	for id: String in members:
		centre += roster[id].position/members.size()
		reach = maxf(reach,direct_reach(roster[id]))
	var pursuer := {}
	var nearest := INF
	for enemy: Dictionary in (_units if is_same(roster,_enemies) else _enemies).values():
		if enemy.hp <= 0.0 or is_air(enemy) or is_building(enemy) or enemy.get("structure",false) or enemy.position.distance_to(centre) >= nearest: continue
		var close := maxf(reach,direct_reach(enemy))
		if members.any(func(id): return roster[id].position.distance_to(enemy.position) <= close) and _drill_sees(drill,enemy):
			nearest = enemy.position.distance_to(centre)
			pursuer = enemy
	if not pursuer.is_empty():
		drill["threat"] = pursuer.position
	return pursuer

# Each unit with smoke left throws it, but only at a pursuer that can reach it.
func _throw_smoke(drill: Dictionary, ids: Array, pursuer: Dictionary) -> bool:
	var thrown := false
	for id: String in ids:
		var unit: Dictionary = _drill_roster(drill)[id]
		if smoke_left(unit) == 0 or unit.position.distance_to(pursuer.position) > direct_reach(pursuer): continue
		unit["smoke_used"] = int(unit.get("smoke_used",0))+1
		# Hand smoke is a quarter of an artillery screen, vehicle launchers half (playtest 2026-12-14).
		var radius := SMOKE_RADIUS*(0.25 if unit.kind == "rifle" else 0.5)
		shell_effects.append({"type":"smoke","position":unit.position.lerp(pursuer.position,0.5),"remaining":SMOKE_SECONDS,"radius":radius})
		thrown = true
	if thrown: _update_observations()
	return thrown

# A commander's withdrawing units throw their smoke as Fall Back's cover half does (playtest 2026-12-14: Red never smoked).
func cover_withdrawal(ids: Array, side: String) -> void:
	var drill := {"side":side}
	var roster := _drill_roster(drill)
	var throwers: Array = ids.filter(func(id): return can_fall_back(roster.get(id,{})) and smoke_left(roster[id]) > 0)
	if throwers.is_empty(): return
	var pursuer := _retro_pursuer(drill,throwers)
	if not pursuer.is_empty(): _throw_smoke(drill,throwers,pursuer)

func _retro_cover(drill: Dictionary, ids: Array, pursuer: Dictionary) -> void:
	if not drill.has("threat"): return
	if not pursuer.is_empty() and _throw_smoke(drill,ids,pursuer) and not _drill_sees(drill,pursuer):
		pursuer = {}
	if drill.get("side","blue") == "red": return # Red formations always fire on the nearest enemy they can engage.
	for id: String in ids:
		var unit: Dictionary = _units[id]
		var reach := direct_reach(unit)
		if not pursuer.is_empty() and _can_engage(unit,pursuer,reach):
			unit["focus"] = pursuer.id # Everyone who can, on the same enemy.
			unit.erase("suppress_at")
			continue
		unit.erase("focus")
		if not _nearest(unit,_enemies,reach).is_empty():
			unit.erase("suppress_at") # Another target it can engage: aimed fire.
			continue
		if unit.has("suppress_at") and unit.suppress_at.distance_to(drill.threat) < 15.0: continue
		if submit_suppress(id,drill.threat) != "":
			unit.erase("suppress_at") # Out of range or blocked: ordinary fire.
		unit["retro"] = drill.number


func seek_cover(ids: Array, side := controlled_side) -> Dictionary:
	var roster := _enemies if side == "red" else _units
	var squads: Array = ids.filter(func(id): return can_go_prone(roster.get(id,{})))
	if squads.is_empty(): return {"moved":0,"prone":0,"held":0,"covers":[],"error":"Get Cover is for infantry"}
	var claimed: Array = []
	var claimed_bunkers := {}
	var moved := 0
	var dropped := 0
	var held := 0
	var covers: Array = []
	set_group_script(squads,"")
	end_flank(squads,side)
	for id: String in squads:
		var unit: Dictionary = roster[id]
		unit["last_order_clock"] = combat_clock
		unit.erase("retro")
		unit.erase("bound_drill")
		unit.erase("capture")
		var plan := _best_cover_for_unit(unit,unit.position,side,claimed,claimed_bunkers)
		if plan.action == "prone":
			submit_prone(id,true,side)
			dropped += 1
			covers.append("Prone")
		elif plan.action == "hold":
			if side == controlled_side: submit_stop(id)
			else:
				unit.destination = null
				unit.route = PackedVector2Array()
			_wake_from_prone(unit)
			held += 1
			covers.append(plan.cover)
		else:
			var ok := false
			if side == controlled_side: ok = submit_move(id,plan.point)
			else:
				_wake_from_prone(unit)
				ok = _assign_route(unit,plan.point)
			if ok:
				unit["seeking_cover"] = true
				unit["attack_move"] = false
				if plan.action == "move_prone": unit["prone_on_arrival"] = true
				moved += 1
				covers.append(plan.cover)
			else:
				submit_prone(id,true,side)
				dropped += 1
				covers.append("Prone")
	return {"moved":moved,"prone":dropped,"held":held,"covers":covers,"error":""}

func can_bound_advance(unit: Dictionary) -> bool:
	return can_fall_back(unit)

func start_bounding_advance(ids: Array, point: Vector2, side := controlled_side) -> String:
	if not _in_bounds(point): return "Outside the theatre"
	var roster := _enemies if side == "red" else _units
	var members: Array = ids.filter(func(id): return can_bound_advance(roster.get(id,{})))
	if members.is_empty(): return "Bounding Advance needs armed ground combat units"
	var centre := Vector2.ZERO
	for id: String in members:
		centre += roster[id].position/members.size()
	if centre.distance_to(point) < 1.0: return "Pick a destination away from the group"
	var across: Vector2 = centre.direction_to(point).orthogonal()
	members.sort_custom(func(a,b): return roster[a].position.dot(across) < roster[b].position.dot(across))
	var number := 1
	for drill: Dictionary in bound_drills:
		number = maxi(number,int(drill.number)+1)
	var solo := members.size() == 1
	var half := ceili(members.size()/2.0)
	var halves := [members.duplicate(),[]] if solo else [members.slice(0,half),members.slice(half)]
	var drill := {"number":number,"side":side,"solo":solo,"halves":halves,"mover":1,"leg":0,"longest":0.0,
		"final_points":{},"previous_distance":{},
		"starts":{},"goals":{},"leg_time":0.0,"pinned_time":0.0,"overwatch_left":0.0,"paused_this_leg":false,"stalled_swaps":0}
	set_group_script(members,"")
	end_flank(members,side)
	var claimed_goals: Array = []
	for id: String in members:
		var unit: Dictionary = roster[id]
		if side == controlled_side: submit_stop(id)
		else:
			unit.route = PackedVector2Array()
			unit.destination = null
			unit.erase("focus")
			unit.erase("suppress_at")
			unit.erase("retro")
			unit.erase("attack_move")
		unit.erase("capture")
		unit["last_order_clock"] = combat_clock
		var goal: Vector2 = point if solo else point+(unit.position-centre)
		if not _in_bounds(goal): goal = point
		goal = _free_ground_slot(unit,goal,claimed_goals)
		claimed_goals.append(goal)
		drill.starts[id] = unit.position
		drill.goals[id] = goal
		drill.longest = maxf(drill.longest,unit.position.distance_to(goal))
		unit.erase("bound_result")
		unit["bound_drill"] = number
	if _step_bound_drill(drill,0.0):
		bound_drills.append(drill)
	return ""


# Armed, visible ground enemies within 1.2x the reach of any member: the ones a bound or a flank must beat first.
func _armed_threats(side: String, members: Array) -> Array:
	var roster := _enemies if side == "red" else _units
	var opponents := _units if side == "red" else _enemies
	var out: Array = []
	for enemy: Dictionary in opponents.values():
		if float(enemy.get("hp",0.0)) <= 0.0 or enemy.get("unarmed",false) or is_air(enemy) or is_building(enemy) or not FIRE_RANGE.has(enemy.get("kind","")): continue
		if not (red_sees(enemy) if side == "red" else _visible.has(enemy.id)): continue
		if members.any(func(id): return roster.has(id) and roster[id].position.distance_to(enemy.position) <= direct_reach(roster[id])*1.2):
			out.append(enemy)
	return out

# Compare actual weighted fire in both halves of the rolling suppression window.
# A single volley or a marginal difference in suppression cannot release a drill.
func _recent_fire(group: Array) -> Vector2:
	var totals := Vector2.ZERO
	for unit: Dictionary in group:
		for event: Array in unit.get("outgoing_fire",[]):
			var age := combat_clock-float(event[0])
			if age < 0.0 or age > Combat.EFFECTIVE_WINDOW: continue
			totals[int(age < Combat.EFFECTIVE_WINDOW*0.5)] += float(event[1])
	return totals

func fire_superiority(movers: Array, threats: Array, support: Array = []) -> bool:
	if movers.any(func(u): return Combat.is_pinned(u)): return false
	if threats.is_empty(): return true
	if threats.all(func(u): return Combat.is_pinned(u)): return true
	var ours := _recent_fire(support if not support.is_empty() else movers)
	var theirs := _recent_fire(threats)*maxf(1.0,Combat.MOMENTUM_RATIO)
	return ours.x > 0 and ours.y > 0 and ours.x >= theirs.x and ours.y >= theirs.y

func _finish_bound_drill(drill: Dictionary, roster: Dictionary, members: Array, blocked := false, result := "arrived") -> void:
	if blocked and drill.side == controlled_side:
		bound_notice = "Bounding Advance blocked. Select another destination."
	for id: String in members:
		if not roster.has(id): continue
		roster[id].erase("suppress_at")
		roster[id].erase("focus")
		roster[id].erase("bound_drill")
		roster[id].erase("seeking_cover")
		roster[id]["bound_result"] = "blocked" if blocked else result

func _bound_move(drill: Dictionary, unit: Dictionary, to: Vector2, prone_on_arrival := false) -> void:
	if unit.position.distance_to(to) <= 0.5:
		unit.destination = null
		unit.route = PackedVector2Array()
		if prone_on_arrival: set_unit_prone(unit,true)
		unit["bound_drill"] = drill.number
		return
	var moved := false
	if drill.get("side","blue") == controlled_side and controlled_units().has(unit.id):
		moved = submit_move(unit.id,to)
	else:
		_wake_from_prone(unit)
		moved = _assign_route(unit,to)
		if moved:
			unit.erase("focus")
			unit.erase("suppress_at")
	if not moved and unit.position.distance_to(drill.goals[unit.id]) > 0.5:
		if drill.get("side","blue") == controlled_side and controlled_units().has(unit.id):
			moved = submit_move(unit.id,drill.goals[unit.id])
		else:
			moved = _assign_route(unit,drill.goals[unit.id])
	unit["bound_drill"] = drill.number
	unit.erase("attack_move") # Dash to cover; overwatch half fires.
	if moved and prone_on_arrival: unit["prone_on_arrival"] = true

# `pin`: while the other half is moving, area fire (suppress) on the nearest armed threat in reach to keep its head down.
func _bound_overwatch(drill: Dictionary, ids: Array, foe: Dictionary, pin := false, threats: Array = []) -> void:
	var roster := _drill_roster(drill)
	var opponents := _units if drill.get("side","blue") == "red" else _enemies
	for id: String in ids:
		var unit: Dictionary = roster[id]
		var reach := direct_reach(unit)
		if pin:
			var mark: Dictionary = {}
			for enemy: Dictionary in threats:
				if unit.position.distance_to(enemy.position) <= direct_reach(unit,enemy.position) and _line_of_fire(unit.position,enemy.position) \
						and (mark.is_empty() or unit.position.distance_to(enemy.position) < unit.position.distance_to(mark.position)):
					mark = enemy
			if not mark.is_empty():
				unit.erase("focus")
				if not (unit.has("suppress_at") and unit.suppress_at.distance_to(mark.position) < 3.0):
					if drill.get("side","blue") == controlled_side and controlled_units().has(id):
						if submit_suppress(id,mark.position) != "": unit.erase("suppress_at")
					else:
						unit["suppress_at"] = mark.position
				unit["bound_drill"] = drill.number
				continue
		if not foe.is_empty() and _can_engage(unit,foe,reach):
			unit["focus"] = foe.id
			unit.erase("suppress_at")
			unit["bound_drill"] = drill.number
			continue
		unit.erase("focus")
		if not _nearest(unit,opponents,reach).is_empty():
			unit.erase("suppress_at")
			unit["bound_drill"] = drill.number
			continue
		if drill.has("threat"):
			if not (unit.has("suppress_at") and unit.suppress_at.distance_to(drill.threat) < 15.0):
				if drill.get("side","blue") == controlled_side and controlled_units().has(id):
					if submit_suppress(id,drill.threat) != "": unit.erase("suppress_at")
				elif unit.position.distance_to(drill.threat) <= direct_reach(unit,drill.threat) and _line_of_fire(unit.position,drill.threat):
					unit["suppress_at"] = drill.threat
		unit["bound_drill"] = drill.number

func _step_bound_drill(drill: Dictionary, elapsed: float) -> bool:
	var roster := _drill_roster(drill)
	for i in 2:
		drill.halves[i] = drill.halves[i].filter(func(id): return roster.has(id) and roster[id].get("bound_drill",0) == drill.number)
	var members: Array = drill.halves[0]+drill.halves[1]
	if members.is_empty(): return false
	if not drill.get("solo",false) and (drill.halves[0].is_empty() or drill.halves[1].is_empty()):
		drill["solo"] = true
		drill.halves = [members,[]]
		drill["mover"] = 0
		drill["overwatch_left"] = 0.0
	var bound: float = maxf(4.0,float(ProductionData.SETTINGS.get("bound_advance_m",50.0))/World.METRES_PER_UNIT)
	var max_leg_s: float = maxf(2.0,float(ProductionData.SETTINGS.get("bound_leg_max_seconds",12.0)))
	var foe := _retro_pursuer(drill,members)
	var threats := _armed_threats(drill.side,members)
	# At assault range (full accuracy) alternating only halves the fire: everyone stops and fights from where it stands.
	if threats.any(func(e): return members.any(func(id): return roster[id].position.distance_to(e.position) <= direct_reach(roster[id])*Combat.BOUND_ASSAULT_SHARE)):
		for id: String in members:
			roster[id].destination = null
			roster[id].route = PackedVector2Array()
			roster[id].erase("prone_on_arrival")
		_finish_bound_drill(drill,roster,members,false,"assault")
		return false
	var active_movers: Array = drill.halves[0] if drill.get("solo",false) else drill.halves[drill.mover]
	var still_moving: bool = drill.leg > 0 and active_movers.any(func(id): return roster[id].destination != null or float(roster[id].get("prone_up_s",0.0)) > 0.0)
	if still_moving:
		drill["leg_time"] = float(drill.get("leg_time",0.0))+elapsed
		var all_pinned := active_movers.all(func(id): return roster[id].destination == null or Combat.is_pinned(roster[id]))
		drill["pinned_time"] = float(drill.get("pinned_time",0.0))+elapsed if all_pinned else 0.0
		if float(drill.leg_time) < max_leg_s and float(drill.pinned_time) < 2.5:
			if not drill.get("solo",false): _bound_overwatch(drill,drill.halves[1-drill.mover],foe,true,threats)
			return true
		for id: String in active_movers:
			roster[id].destination = null
			roster[id].route = PackedVector2Array()
			roster[id].erase("prone_on_arrival")
			if roster[id].get("kind","") == "rifle" and cover_of(roster[id]) == "": set_unit_prone(roster[id],true)
	# Count failed routes as well as timeouts. A solo overwatch pause isn't another attempt.
	if not drill.previous_distance.is_empty():
		var progressed := false
		for id: String in active_movers:
			if not drill.previous_distance.has(id): continue
			var remaining: float = roster[id].position.distance_to(drill.goals[id])
			if remaining < drill.previous_distance[id]-0.05: progressed = true
		drill.stalled_swaps = 0 if progressed else int(drill.stalled_swaps)+1
		drill.previous_distance.clear()
	var arrived := members.all(func(id):
		return drill.final_points.has(id) and roster[id].destination == null and roster[id].position.distance_to(drill.final_points[id]) <= 0.5)
	if arrived or drill.stalled_swaps >= 6 or drill.leg >= ceili(drill.longest/bound)*2+6:
		_finish_bound_drill(drill,roster,members,not arrived)
		return false
	if drill.get("solo",false):
		if drill.leg > 0 and not drill.get("paused_this_leg",false):
			drill["paused_this_leg"] = true
			drill["overwatch_left"] = 1.6
			_bound_overwatch(drill,members,foe)
			return true
		if float(drill.get("overwatch_left",0.0)) > 0.0:
			drill.overwatch_left = float(drill.overwatch_left)-elapsed
			_bound_overwatch(drill,members,foe)
			if float(drill.overwatch_left) > 0.0: return true
	# A timeout releases a contested leg, never a pinned half.
	var next_movers: Array = (drill.halves[0] if drill.get("solo",false) else drill.halves[1-int(drill.mover)]).map(func(id): return roster[id])
	var support := members.map(func(id): return roster[id])
	if not fire_superiority(next_movers,threats,support):
		if float(drill.get("superiority_wait",0.0)) >= Combat.SUPERIORITY_WAIT_S:
			if next_movers.any(func(u): return Combat.is_pinned(u)) or fire_superiority(threats,support):
				_finish_bound_drill(drill,roster,members,false,"held")
				if drill.side == controlled_side: bound_notice = "Bound halted under fire."
				return false
		else:
			drill["superiority_wait"] = float(drill.get("superiority_wait",0.0))+elapsed
			_bound_overwatch(drill,members,foe)
			return true
	drill["superiority_wait"] = 0.0
	drill.leg += 1
	drill["leg_time"] = 0.0
	drill["pinned_time"] = 0.0
	drill["paused_this_leg"] = false
	if not drill.get("solo",false): drill.mover = 1-int(drill.mover)
	var movers: Array = drill.halves[0] if drill.get("solo",false) else drill.halves[drill.mover]
	var claimed: Array = []
	var claimed_bunkers := {}
	var tolerance_m := minf(Combat.COVER_SEARCH_M,float(ProductionData.SETTINGS.get("bound_final_cover_m",10.0)))
	for id: String in movers:
		var u: Dictionary = roster[id]
		var goal: Vector2 = drill.goals[id]
		if drill.final_points.has(id) and u.position.distance_to(drill.final_points[id]) <= 0.5:
			claimed.append(u.position)
			continue
		var dist_left: float = u.position.distance_to(goal)
		drill.previous_distance[id] = dist_left
		var is_final: bool = dist_left <= bound*1.15
		var raw_to: Vector2 = goal if is_final else u.position.move_toward(goal,bound)
		var snap_prone := false
		if u.kind == "rifle":
			var radius := tolerance_m if is_final else Combat.COVER_SEARCH_M
			var plan := _best_cover_for_unit(u,raw_to,drill.side,claimed,claimed_bunkers,radius) if is_final else _leg_cover(u,goal,bound,drill.side,claimed,claimed_bunkers)
			if is_final:
				# Keep the assigned formation slot when no nearby cover is available.
				if plan.point.distance_to(goal) <= tolerance_m/World.METRES_PER_UNIT+0.0001:
					raw_to = plan.point
				snap_prone = plan.cover == "Prone"
			elif plan.cover != "Prone" and plan.point.distance_to(goal) < dist_left-1.0:
				raw_to = plan.point
			else:
				raw_to = _free_ground_slot(u,raw_to,claimed)
				snap_prone = drill.has("threat") or not threats.is_empty()
		if is_final: drill.final_points[id] = raw_to
		if not claimed.has(raw_to): claimed.append(raw_to)
		_bound_move(drill,u,raw_to,snap_prone)
	if not drill.solo:
		_bound_overwatch(drill,drill.halves[1-drill.mover],foe,true,threats)
	return true

# Cover for an intermediate leg, searched along the line of advance (0.6, 1 and 1.4 legs ahead) so a squad ends the leg
# on a crest, a wood edge or behind a vehicle instead of only near one open-ground point. Best cover wins, then progress.
func _leg_cover(unit: Dictionary, goal: Vector2, bound: float, side: String, claimed: Array, claimed_bunkers: Dictionary) -> Dictionary:
	var dist_left: float = unit.position.distance_to(goal)
	var best := {}
	var best_value := -1.0
	var best_left := INF
	for share: float in [1.0,0.6,1.4]:
		var origin: Vector2 = unit.position.move_toward(goal,minf(bound*share,dist_left))
		var plan := _best_cover_for_unit(unit,origin,side,claimed.duplicate(),claimed_bunkers.duplicate())
		var left: float = plan.point.distance_to(goal)
		if plan.cover == "Prone" or left >= dist_left-1.0: continue
		var value := float(Combat.COVER.get(plan.cover,0.0))
		if value > best_value or (value == best_value and left < best_left):
			best = plan
			best_value = value
			best_left = left
	if best.is_empty(): return {"action":"prone","point":unit.position.move_toward(goal,bound),"cover":"Prone"}
	claimed.append(best.point)
	if best.cover == "Bunker": claimed_bunkers[Battlefield.cell_at(best.point)] = true
	return best


# Left/Right Flank (Level 3): the engaging part pins with aimed fire from where it formed up (each unit on the seen enemy
# nearest it; area suppression is only for enemies out of sight, user 2026-11-27); the flanking part then arcs round that enemy at a radius outside its weapons' reach, past the side of the engaging
# line, and attacks. `record.flank` = {side, flankers, point (engage point), waypoints {id: [Vector2]}, go}.
const FLANK_ARC_STEP := 0.45 # radians between arc waypoints
const FLANK_END := 1.05 # radians past the engaging line's bearing: a shallow hook onto the enemy's flank (was 1.75; trials 2026-12-14)
# After the arc a flanker holds near maximum range (user, 2026-11-27): closer than the pinning part it draws every
# defender's fire. It moves in only from beyond FLANK_CLOSE of its range, to FLANK_HOLD of it.
const FLANK_CLOSE := 0.95
const FLANK_HOLD := 0.9
const FLANK_REROUTE := 10.0 # A flank move is re-ordered once its foe has moved this far since the order.
const FLANK_LOST_S := 6.0 # An AI flank whose live target nobody on its side has seen for this long ends (trace 2026-12-15).
func _script_flank(host: Dictionary, record: Dictionary, side := "blue") -> void:
	var plan: Dictionary = record.get("flank",{})
	if plan.is_empty(): return
	var roster: Dictionary = _enemies if side == "red" else _units
	var opponents: Dictionary = _units if side == "red" else _enemies
	var flankers: Array = []
	var engagers: Array = []
	for id in [host.id]+record.group:
		if not roster.has(id) or roster[id].hp <= 0.0 or engagers.has(id) or flankers.has(id): continue
		(flankers if plan.flankers.has(id) else engagers).append(roster[id])
	var foes: Array = []
	var target_id := String(plan.get("target_id",""))
	for enemy: Dictionary in opponents.values():
		var visible := red_sees(enemy) if side == "red" else _visible.has(enemy.id)
		if enemy.hp > 0.0 and visible and not is_air(enemy) and not is_building(enemy) \
				and (target_id == "" or enemy.id == target_id):
			foes.append(enemy)
	# The flank's target is dead: the flank is done. Left active it would idle the whole group (trials 2026-12-14).
	if target_id != "" and float(opponents.get(target_id,{}).get("hp",0.0)) <= 0.0:
		end_flank([host.id],side)
		return
	# A live target lost from sight ends the flank too: left active, the script holds the group idle (woods trace 2026-12-15).
	if target_id != "" and foes.is_empty():
		plan["unseen"] = float(plan.get("unseen",0.0))+SCRIPT_PERIOD
		if plan.unseen >= FLANK_LOST_S: end_flank([host.id],side)
		return
	plan.erase("unseen")
	if foes.is_empty(): return
	var anchor: Vector2 = plan.point
	var foe: Dictionary = foes[0]
	for enemy: Dictionary in foes:
		if enemy.position.distance_squared_to(anchor) < foe.position.distance_squared_to(anchor): foe = enemy
	plan.point = foe.position # Follow the foe as it moves: a meeting enemy keeps advancing (trace 2026-12-14).
	var armed := 0
	var pinning := 0
	for unit: Dictionary in engagers:
		if unit.get("unarmed",false) or unit.has("artillery") or unit.drone_role != "" or unit.get("aircraft",false) or not FIRE_RANGE.has(unit.kind): continue
		armed += 1
		var mark: Dictionary = foe
		for enemy: Dictionary in foes:
			if unit.position.distance_squared_to(enemy.position) < unit.position.distance_squared_to(mark.position): mark = enemy
		var own := direct_reach(unit)
		if unit.position.distance_to(mark.position) > own:
			# Close to firing range; re-ordered only once the mark has moved, so routes that snap to passable ground stick.
			var moved: bool = unit.has("flank_close") and Vector2(unit.flank_close).distance_to(mark.position) > FLANK_REROUTE
			if (unit.destination == null or moved) and _flank_move(unit,mark.position+(unit.position-mark.position).normalized()*own*0.85,side):
				unit["flank_close"] = mark.position
			continue
		unit.erase("flank_close")
		if unit.destination != null and not unit.has("flank_cover"): _flank_stop(unit) # Stop to fire.
		if not unit.has("flank_cover"): _flank_take_cover(unit,mark,side)
		if _flank_focus(unit,mark,side): pinning += 1
	var reach := 0.0
	for enemy: Dictionary in foes:
		if enemy.position.distance_to(foe.position) < 150.0:
			reach = maxf(reach,maxf(direct_reach(enemy),enemy.get("secondary",{}).get("range",0.0)))
	var radius := reach*1.2+15.0
	var waypoints: Dictionary = plan.waypoints
	# The flankers go once the base of fire is winning (or after Combat.SUPERIORITY_WAIT_S of pinning fire).
	var winning := false
	if not plan.go and pinning > 0:
		plan["wait"] = float(plan.get("wait",0.0))+SCRIPT_PERIOD
		var base: Array = engagers.filter(func(u): return not u.get("unarmed",false) and FIRE_RANGE.has(u.kind))
		var nearby := _armed_threats(side,base.map(func(u): return u.id))
		winning = fire_superiority(base,nearby)
		if not winning and float(plan.wait) >= Combat.SUPERIORITY_WAIT_S:
			if base.any(func(u): return Combat.is_pinned(u)) or fire_superiority(nearby,base):
				end_flank([host.id],side)
				return
			winning = true
	if not plan.go and (winning or armed == 0 or plan.get("early",false)):
		plan.go = true
		var bearing: float = float(plan.get("approach_angle",(anchor-foe.position).angle()))
		for unit: Dictionary in flankers:
			var from: Vector2 = unit.position-foe.position
			var offset: float = wrapf(from.angle()-bearing,-PI,PI)
			var turn: float = float(plan.side) if plan.get("fixed_side",false) else (signf(offset) if absf(offset) > 0.05 else float(plan.side))
			var path: Array = []
			var angle: float = from.angle()
			var goal: float = bearing+turn*FLANK_END
			# Starting farther out, first close straight in to just outside the enemy's reach, then circle there.
			# Waypoints are offsets from the foe, so the arc moves with it.
			if from.length() > radius: path.append(Vector2.from_angle(angle)*radius)
			while absf(wrapf(goal-angle,-PI,PI)) > FLANK_ARC_STEP:
				angle += turn*FLANK_ARC_STEP
				path.append(Vector2.from_angle(angle)*radius/cos(FLANK_ARC_STEP*0.5))
			waypoints[unit.id] = path
	if not plan.go: return # The flankers wait until the engaging part is firing.
	for unit: Dictionary in flankers:
		var path: Array = waypoints.get(unit.id,[])
		if not path.is_empty():
			var leg: Vector2 = foe.position+path[0]
			var arrived: bool = unit.destination == null or unit.position.distance_to(leg) < 14.0
			if unit.has("flank_leg") and not arrived:
				if Vector2(unit.flank_leg).distance_to(foe.position) > FLANK_REROUTE: # The foe moved: follow it.
					if _flank_move(unit,leg,side): unit["flank_leg"] = foe.position
					else: path.pop_front()
				continue
			if arrived and unit.has("flank_leg"): path.pop_front()
			if path.is_empty(): unit.erase("flank_leg")
			else:
				unit["flank_leg"] = foe.position # Where the foe stood when this leg was ordered.
				if not _flank_move(unit,foe.position+path[0],side): path.pop_front()
				continue
		unit.erase("flank_leg")
		var focused: Dictionary = opponents.get(String(unit.get("focus","")),{})
		if not focused.is_empty():
			# The first volley stops the approach at firing range. Finish that
			# approach now rather than waiting forever for its closer endpoint.
			if unit.destination != null and unit.position.distance_to(focused.position) <= direct_reach(unit):
				_flank_stop(unit)
			continue
		var strike := foe # Nearest the flanker itself: measured from another, it would stand closer to this one than the pinners do.
		if target_id == "":
			for enemy: Dictionary in foes:
				if unit.position.distance_squared_to(enemy.position) < unit.position.distance_squared_to(strike.position): strike = enemy
		var own := direct_reach(unit) if FIRE_RANGE.has(unit.kind) else 0.0
		if unit.position.distance_to(strike.position) > own*FLANK_CLOSE and own > 0.0:
			_flank_move(unit,strike.position+(unit.position-strike.position).normalized()*own*FLANK_HOLD,side)
		_flank_focus(unit,strike,side)

# The base of fire takes cover once, where it first fires: the best cover within 25 m that still keeps `mark` in reach,
# else prone where it stands. `flank_cover` marks the decision so it is not repeated every script period.
func _flank_take_cover(unit: Dictionary, mark: Dictionary, side: String) -> void:
	unit["flank_cover"] = true
	if unit.get("kind","") != "rifle" or cover_of(unit) not in ["","Prone"]: return
	var plan := _best_cover_for_unit(unit,unit.position,side,[],{})
	if plan.action == "move" and plan.point.distance_to(mark.position) <= direct_reach(unit,mark.position)*0.95 and _flank_move(unit,plan.point,side):
		return
	set_unit_prone(unit,true)

func _flank_move(unit: Dictionary, target: Vector2, side: String) -> bool:
	var previous := controlled_side
	controlled_side = side
	var accepted := submit_move(unit.id,target)
	controlled_side = previous
	return accepted

func _flank_focus(unit: Dictionary, target: Dictionary, side: String) -> bool:
	var seen := red_sees(target) if side == "red" else _visible.has(target.id)
	if not seen: return false
	if side == "blue":
		return submit_attack(unit.id,target.id) == ""
	unit["focus"] = target.id
	unit.erase("suppress_at")
	unit.erase("retro")
	unit.erase("disengage")
	return true


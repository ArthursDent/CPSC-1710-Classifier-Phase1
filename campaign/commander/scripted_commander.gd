extends RefCounted

# A scripted red commander. It reads only the observation it is given.
# Personality and difficulty are recorded with every match.
#
# Without an economy (slice 1, "probe"): scout the enemy base with the technical, then
# attack with the rest, and withdraw everyone once strength falls below `withdraw_at`.
#
# With an economy (slice 2), every personality runs the same loop with its own numbers:
# queue up to `builds` units a decision; keep `miners` Miner Vehicles and `engineers`
# engineer companies; trade for `trade.supplier` through the Embassy (meet once, then keep `trade.batch` units in
# stock or on the road); have the engineers build `works` at the named sites in order;
# put an infantry company into each built bunker listed in `garrison`; spend the rest
# on the `mix`, cheapest gap first (waiting for materials when the gap needs them);
# scout once; mass at home and, from `push_after` seconds, attack the enemy base once
# the formations at home reach `attack_at` total health; withdraw the wave below
# `withdraw_at` of its starting health, regroup and go again. Garrisons, engineers,
# Miners and artillery stay home; artillery fires at what red sees in range.
#
# Personalities (user, 2026-11-14):
# - rush: early infantry waves to gain an advantage, a few extra Miners to keep gold
#   coming, no works, trade or heavy units, so it is outscaled late.
# - turtle: engineer works (bunkers and walls) and occupied bunkers at home, more Miners,
#   Steel through trade, then Abrams, Bradleys and artillery for a late push.
# - balanced: a blend: two bunkers (one held), some trade, a mixed force, a mid push.
# - waves: the slice 2 default (no works or trade, so no Steel: light vehicles only).
# - aggressive (user, 2026-11-19: the matched-experiment opponent): most of the population kept for recruiting
#   (economy share 10%), small early waves from 45 s that press on to 30% strength, and one company sent to hold the
#   richest expansion site once it opens. Eased the same day after a pilot model lost its base at 92 s: two builds a
#   decision and at most `wave_max` (3) formations per wave; the rest stay home. Scheduled raids (Match.RAIDS) add free probing forces on top.
# Economy policy: a personality with "economy_share" sets that percent once; one with "expand" ("near": the open
# expansion site nearest home, "rich": the one with the largest yield) keeps one infantry company holding it.

const ID := "scripted-commander"
const VERSION := "0.6"
const BUILDS_PER_DECISION := 2
const HOME_RADIUS := 60.0
const PAD_RADIUS := 30.0
const CHAIN_AFTER := 30.0 # Seconds before an air personality starts saving for the next link of its air chain.

const PERSONALITIES := {
	"waves": {"miners":2,"attack_at":450.0,"withdraw_at":0.55,"mix":{"infantry":3,"technical":1,"anti_armor":1}},
	"rush": {"builds":4,"miners":3,"attack_at":450.0,"withdraw_at":0.45,"mix":{"infantry":1}},
	"turtle": {"builds":3,"miners":4,"engineers":1,"attack_at":1400.0,"push_after":420.0,"withdraw_at":0.5,
		"works":[["north_bunker","bunker"],["south_bunker","bunker"],["north_wall","wall"],["south_wall","wall"]],
		"garrison":["north_bunker","south_bunker"],"trade":{"supplier":"steel","batch":4},
		"mix":{"infantry":3,"abrams":2,"bradley":1,"artillery_105":1}},
	"aggressive": {"builds":2,"miners":2,"attack_at":250.0,"push_after":45.0,"withdraw_at":0.3,"economy_share":10,"expand":"rich","wave_max":3,
		"mix":{"infantry":3,"technical":2,"anti_armor":1,"bmp2":1}},
	"balanced": {"builds":3,"miners":3,"engineers":1,"attack_at":600.0,"push_after":150.0,"withdraw_at":0.5,"expand":"near",
		"works":[["north_bunker","bunker"],["south_bunker","bunker"]],
		"garrison":["north_bunker"],"trade":{"supplier":"steel","batch":3},
		"mix":{"infantry":3,"technical":1,"bmp2":1,"bradley":1,"artillery_105":1}},
}

var personality := {"name":"probe","withdraw_at":0.55,"miners":2,"engineers":0,"attack_at":450.0,"push_after":0.0,
	"works":[],"garrison":[],"trade":{},"mix":{"infantry":3,"technical":1,"anti_armor":1}}
var difficulty := "normal"
var phase := "start"
var scout := ""
var wave: Array = []
var _initial_strength := 0.0
var _wave_strength := 0.0
var _wave_target := "" # The objective the current wave was sent at.
var _boarding := {} # rider id -> Chinook id while the company walks to it
var _sent_home := {} # aircraft id -> true until it lands
var _drops := {} # Little Bird id -> drop point chosen clear of known air defence, until back on the pad
var _hover_tried := {} # Little Bird id -> true once a hover unload was ordered on this trip
var gold_left := 0.0 # Gold the last decision had not committed to orders.
var _expander := "" # the company sent to hold an expansion site
var _held := {} # hold_works: rifle id -> the home point it was last sent onto

func _init(settings: Dictionary = {}) -> void:
	personality.merge(PERSONALITIES.get(settings.get("name",""),{}).duplicate(true),true)
	var focus: String = settings.get("focus","")
	if focus in ["drones","infantry","armor"]:
		var style: String = settings.get("name","balanced")
		if focus == "drones":
			personality.mix = {"drone_infantry":3,"infantry":3,"technical":1,"anti_armor":1}
			personality.trade = {} # Small UAVs use the factory's normal automatic production.
		elif focus == "infantry":
			personality.mix = {"infantry":6,"anti_armor":1,"technical":1}
			personality.trade = {}
		else:
			personality.mix = {"infantry":2,"bmp2":3,"bradley":1} if style == "rush" else {"infantry":3,"bmp2":1,"bradley":2,"abrams":2}
			personality.trade = {"supplier":"steel","batch":4}
	personality.merge(settings,true)
	if personality.get("air",false):
		personality.mix = personality.mix.duplicate()
		personality.mix.merge({"apache":1,"chinook":1},false)

# hold_works (fronts, user 2026-11-28): rifle companies idle near home or near an outpost the side holds step onto that
# point itself, the middle of the outpost's trench, so they take Trench (one of them Bunker) cover and contest the take
# zone. Each is sent once per point, so one that cannot reach it is not re-sent every decision.
const HOLD_REACH := 1.5
func _hold_works(observation: Dictionary, idle: Array, issued: Array, notes: Array) -> Array:
	if not personality.get("hold_works",false):
		return []
	var points: Array = [{"id":"home","position":observation.home}]+observation.get("holds",[])
	var busy := {}
	for order: Dictionary in issued:
		for id: String in order.get("units",[]): busy[id] = true
	var sent := {} # target -> unit ids
	for unit: Dictionary in idle:
		if unit.kind != "rifle" or unit.moving or busy.has(unit.id): continue
		var best := {}
		for point: Dictionary in points:
			if unit.position.distance_to(point.position) <= HOME_RADIUS and (best.is_empty() or unit.position.distance_to(point.position) < unit.position.distance_to(best.position)):
				best = point
		if best.is_empty() or unit.position.distance_to(best.position) <= HOLD_REACH or _held.get(unit.id,Vector2.INF) == best.position: continue
		_held[unit.id] = best.position
		if not sent.has(best.id): sent[best.id] = []
		sent[best.id].append(unit.id)
	var out := []
	for target: String in sent:
		out.append({"type":"defend_position","units":sent[target],"target":target})
		notes.append("%d compan%s into the works at %s." % [sent[target].size(),"y" if sent[target].size() == 1 else "ies",target])
	return out

# The first objective's id: "enemy_base" on the old map, "outpost:<site>" in the fronts start (the current target).
static func _objective(observation: Dictionary) -> String:
	var objectives: Array = observation.get("objectives",[])
	return "enemy_base" if objectives.is_empty() else str(objectives[0].id)

func describe() -> Dictionary:
	return {"id":ID,"version":VERSION,"personality":personality.duplicate(true),"difficulty":difficulty}

# Returns {"orders": [...], "annotation": "..."}.
func decide(observation: Dictionary, actions: Dictionary, context: Dictionary) -> Dictionary:
	var result := _probe(observation,context) if observation.own.economy.is_empty() else _waves(observation,actions,context)
	for unit: Dictionary in observation.own.units:
		if unit.get("role","") != "artillery" or unit.get("moving",false) or unit.get("gun_action","") != "" or float(unit.get("gun_deployment",0.0)) >= 1.0: continue
		if unit.get("order",{}).get("type","") in ["withdraw","scout_area"]: continue
		if result.orders.any(func(o): return unit.id in o.get("units",[])): continue
		if observation.reports.any(func(r): return r.id in observation.contacts and unit.position.distance_to(r.position) <= float(unit.get("fire_range",0.0))):
			result.orders.append({"type":"lay_guns","units":[unit.id]})
	if not observation.own.economy.is_empty():
		_apply_fire_and_maneuver(observation,result.orders)
	return result

# Keep travel on Attack Move. Only bound locally while the group is in contact.
const AI_BOUND_LEGS := 3

func _contact_bound(ids: Array, target: String, observation: Dictionary, by_id: Dictionary, contacts: Array, en_route: bool) -> Dictionary:
	var goal: Variant = Orders.resolve(target,observation)
	if goal == null or contacts.is_empty(): return {}
	var limit := AI_BOUND_LEGS*float(Data.SETTINGS.get("bound_advance_m",50.0))/Orders.World.METRES_PER_UNIT
	var nearby := []
	var centre := Vector2.ZERO
	for id in ids:
		var u: Dictionary = by_id.get(id,{})
		if u.get("role","") != "combat" or u.get("kind","") != "rifle" or u.get("drone_role","") != "" or not u.get("drones",{}).is_empty(): continue # Infantry only: armor fights better on Attack Move (trials 2026-12-14).
		if u.get("bounding",false) or u.get("descending",false) or _boarding.has(id): continue
		if not en_route and u.position.distance_to(goal) > limit: continue
		# Bound only once a contact is inside the company's own reach, so the overwatch half can fire (trials 2026-12-14).
		var reach := minf(limit,float(u.get("fire_range",limit)))
		if not contacts.any(func(r): return u.position.distance_to(r.position) <= reach): continue
		nearby.append(id)
		centre += u.position
	if nearby.size() < 2: return {}
	centre /= nearby.size()
	if centre.distance_to(goal) <= Orders.ARRIVED: return {}
	if centre.distance_to(goal) > limit:
		# Only an ongoing wave can resume the original objective after a short leg.
		var local := centre.move_toward(goal,limit)
		target = "point:%.4f,%.4f" % [local.x,local.y]
	return {"type":"bound_advance","units":nearby,"target":target}

func _apply_fire_and_maneuver(observation: Dictionary, out: Array) -> void:
	var by_id := {}
	for unit: Dictionary in observation.own.units: by_id[unit.id] = unit
	var enemy_ground: Array = observation.reports.filter(func(r): return r.get("type","") == "unit" and not r.get("aircraft",false) and not r.get("uav",false) and float(r.get("age",INF)) <= 45.0)
	var contacts := enemy_ground.filter(func(r): return r.id in observation.contacts)
	for i in range(out.size()):
		var order: Dictionary = out[i]
		if order.get("type","") != "attack_objective": continue
		var bound := _contact_bound(order.units,order.target,observation,by_id,contacts,false)
		if bound.is_empty(): continue
		var rest: Array = order.units.filter(func(id): return not bound.units.has(id))
		if rest.is_empty():
			out[i] = bound
		else:
			order.units = rest
			out.append(bound)

	# Recheck the march each decision. Fresh orders, especially withdrawal, take precedence.
	if phase == "attacking" and _wave_target != "" and Orders.resolve(_wave_target,observation) != null:
		var marching := []
		var resume := []
		for id in wave:
			if not by_id.has(id) or out.any(func(o): return id in o.get("units",[])): continue
			var current: Dictionary = by_id[id].get("order",{})
			if current.get("type","") == "attack_objective" and current.target == _wave_target and current.status == "accepted":
				# Keep the authored approach until the wave is close enough for a local bound.
				if current.get("route") == "ridge_cover" and by_id[id].position.distance_to(current.point)*Orders.World.METRES_PER_UNIT > 160.0:
					continue
				marching.append(id)
			elif current.get("type","") == "bound_advance" and current.target.begins_with("point:") and current.target != _wave_target and current.status != "accepted":
				resume.append(id)
		var local := _contact_bound(marching,_wave_target,observation,by_id,contacts,true)
		if not local.is_empty(): out.append(local)
		if not resume.is_empty(): out.append({"type":"attack_objective","units":resume,"target":_wave_target})
	if enemy_ground.is_empty(): return
	# 2. Rifle squads under fire or holding in the open in enemy range seek cover within 25 m (or drop prone).
	var busy := {}
	for order: Dictionary in out:
		for id: String in order.get("units",[]): busy[id] = true
	var cover_squads: Array = []
	for unit: Dictionary in observation.own.units:
		if busy.has(unit.id) or unit.get("kind","") != "rifle" or unit.get("role","") != "combat": continue
		if unit.get("drone_role","") != "" or unit.get("aircraft",false) or unit.get("descending",false): continue
		if unit.get("bounding",false) or _boarding.has(unit.id): continue
		var otype: String = unit.get("order",{}).get("type","")
		if otype in ["withdraw","scout_area","bound_advance","get_cover"]: continue
		if unit.get("cover","") not in ["","Open"] or unit.get("prone",false): continue
		var supp := float(unit.get("suppression",0.0))
		var reach := maxf(30.0,float(unit.get("fire_range",40.0))*1.15)
		var threatened: bool = supp >= 8.0 or (not unit.get("moving",false) and enemy_ground.any(func(r): return r.id in observation.contacts and unit.position.distance_to(r.position) <= reach))
		if threatened:
			cover_squads.append(unit.id)
	if not cover_squads.is_empty():
		out.append({"type":"get_cover","units":cover_squads})

# ---------------------------------------------------------------- slice 1

func _probe(observation: Dictionary, context: Dictionary) -> Dictionary:
	var own: Array = observation.own.units
	var strength := 0.0
	for unit: Dictionary in own:
		strength += unit.hp
	if _initial_strength <= 0.0:
		_initial_strength = strength
	var share := strength/maxf(_initial_strength,0.001)
	var fighters := own.filter(func(u): return u.get("role","combat") != "artillery")
	var scouts: Array = [_scout_pick(fighters).id] if phase == "start" and fighters.size() > 1 else fighters.filter(func(u): return u.id == scout).map(func(u): return u.id)
	var assault := fighters.map(func(u): return u.id).filter(func(id): return not scouts.has(id))
	var everyone := own.map(func(u): return u.id)
	var orders := []
	var note := ""
	match phase:
		"start":
			if not scouts.is_empty():
				scout = scouts[0]
				orders.append({"type":"scout_area","units":scouts,"target":_objective(observation)})
				note = "Scout the enemy base before committing."
			phase = "scouting"
		"scouting":
			var scout_done: bool = context.events.any(func(e): return e.get("type","") == "scout_area")
			var contacts: bool = observation.reports.any(func(r): return r.type == "unit")
			if contacts or scout_done or scouts.is_empty():
				if not assault.is_empty():
					orders.append({"type":"attack_objective","units":assault,"target":_objective(observation)})
				if not scouts.is_empty():
					orders.append({"type":"withdraw","units":scouts,"target":"home"})
				phase = "attacking"
				note = "Defenders located (%d reports); attack the base and pull the scout back." % observation.reports.size()
		"attacking":
			if share < float(personality.withdraw_at) and not everyone.is_empty():
				orders.append({"type":"withdraw","units":everyone,"target":"home"})
				phase = "withdrawing"
				note = "Strength %d%% is below %d%%: withdraw." % [roundi(share*100.0),roundi(float(personality.withdraw_at)*100.0)]
	return {"orders":orders,"annotation":note}

# Technicals first, then infantry, then armor; {} when none of these is available. Drones scout through _drones.
const SCOUTS := ["technical","infantry","bradley","bmp2","abrams"]
func _scout_pick(units: Array) -> Dictionary:
	for wanted: String in SCOUTS:
		for unit: Dictionary in units:
			if unit.get("product","") == wanted or unit.get("kind","") == wanted: return unit
	return {}

func _hauls_mortar(unit: Dictionary) -> bool:
	return unit.get("product","") == "mortar_technical" and int(unit.get("cargo_load",0)) > 0

# ---------------------------------------------------------------- slice 2

func _waves(observation: Dictionary, actions: Dictionary, context: Dictionary) -> Dictionary:
	var own: Array = observation.own.units
	var by_id := {}
	for unit: Dictionary in own:
		by_id[unit.id] = unit
	var notes := []
	var budget := [float(observation.own.economy.gold)]
	var orders := _policy(observation,budget,notes)
	orders.append_array(_trade(observation,budget,notes))
	orders.append_array(_structures(observation,budget,notes))
	orders.append_array(_research(observation,budget,notes,orders))
	orders.append_array(_works(observation,budget,notes))
	var vehicle_level := 1
	for product: String in personality.mix:
		vehicle_level = maxi(vehicle_level,int(Data.PRODUCTS.get(product,{}).get("vehicle_level",1)))
	for factory: Dictionary in observation.own.economy.get("vehicle_factories",[]):
		if int(factory.level) >= vehicle_level: continue
		if factory.upgrade_error == "" and budget[0] >= float(factory.upgrade_cost):
			orders.append({"type":"upgrade_vehicle_factory","factory":factory.id})
			budget[0] -= float(factory.upgrade_cost)
			break
		_save_upgrade(factory,observation.own.economy.get("stockpiles",{}),budget)
	orders.append_array(_builds(observation,actions,budget,notes))
	orders.append_array(_active_abilities(observation,budget,notes,orders))
	gold_left = budget[0]
	if observation.own.units.any(func(u): return u.get("has_drone",false)):
		orders.append_array(_drones(observation,notes))
	var garrisoned := {}
	orders.append_array(_garrison(observation,garrisoned,notes))
	var combat := own.filter(func(u): return u.role == "combat" and not u.get("aircraft",false) and not garrisoned.has(u.id) and not _hauls_mortar(u))
	orders.append_array(_air(observation,by_id,garrisoned,notes))
	orders.append_array(_expand(observation,by_id,garrisoned,notes))
	# Scout once before committing, as soon as there is a fighter to send.
	# keep_outposts: no ground scout before the push time, so the outpost armies stay put (Fronts' home is the staging outpost).
	var hold_posts: bool = personality.get("keep_outposts",false) and float(observation.time) < float(personality.get("push_after",0.0))
	var scout_pool := [] if hold_posts else combat
	if phase == "start" and not scout_pool.is_empty():
		var found := _scout_pick(scout_pool)
		if not found.is_empty():
			scout = found.id
			orders.append({"type":"scout_area","units":[scout],"target":_objective(observation)})
			notes.append("Scout the enemy base with %s." % scout)
		phase = "massing"
	elif scout != "" and by_id.has(scout) and by_id[scout].order.get("type","") == "scout_area" \
			and (observation.reports.any(func(r): return r.type == "unit") or context.events.any(func(e): return e.get("order","") == by_id[scout].order.get("order",""))):
		orders.append({"type":"withdraw","units":[scout],"target":"home"})
		notes.append("Scout reported %d contacts: bring it home." % observation.reports.size())
	if scout != "" and by_id.has(scout) and by_id[scout].order.get("type","") == "withdraw" \
			and by_id[scout].order.get("status","") == "completed":
		scout = "" # The returned scout can join subsequent waves.
	var at_home := combat.filter(func(u): return u.id != scout and u.id != _expander and not _boarding.has(u.id) and u.position.distance_to(observation.home) <= HOME_RADIUS \
		and u.order.get("type","") != "attack_objective")
	var home_strength := 0.0
	for unit: Dictionary in at_home:
		home_strength += unit.hp
	wave = wave.filter(func(id): return by_id.has(id))
	var wave_strength := 0.0
	for id: String in wave:
		wave_strength += by_id[id].hp
	match phase:
		"massing":
			var sent: Array = at_home.slice(0,int(personality.get("wave_max",at_home.size())))
			var odds := _odds(observation,sent)
			var ready: bool = home_strength >= float(personality.attack_at) and float(observation.time) >= float(personality.get("push_after",0.0))
			if ready and odds.enemy > 0.0 and odds.own < float(personality.get("odds",0.0))*odds.enemy:
				notes.append("Hold the wave: %.1f formations against %.1f seen at %s." % [odds.own,odds.enemy,_objective(observation)])
			elif ready:
				wave = sent.map(func(u): return u.id)
				_wave_strength = 0.0
				for unit: Dictionary in sent:
					_wave_strength += unit.hp
				_wave_target = _objective(observation)
				orders.append({"type":"attack_objective","units":wave.duplicate(),"target":_wave_target})
				phase = "attacking"
				notes.append("Wave of %d formations (%d HP) ready: attack the enemy base." % [wave.size(),roundi(_wave_strength)])
		"attacking":
			if wave.is_empty():
				phase = "massing"
				notes.append("The wave was lost: mass again.")
			elif _wave_target != "" and not observation.objectives.is_empty() and not observation.objectives.any(func(o): return o.id == _wave_target):
				# Fronts: the wave's outpost is taken (no longer an objective), so it presses on to the next one.
				notes.append("%s is taken: the wave moves on to %s." % [_wave_target,_objective(observation)])
				_wave_target = _objective(observation)
				orders.append({"type":"attack_objective","units":wave.duplicate(),"target":_wave_target})
			elif wave_strength < float(personality.withdraw_at)*_wave_strength:
				orders.append({"type":"withdraw","units":wave.duplicate(),"target":"home"})
				phase = "regrouping"
				notes.append("Wave at %d%% of its strength: withdraw." % roundi(wave_strength/maxf(_wave_strength,0.001)*100.0))
		"regrouping":
			if wave.all(func(id): return by_id[id].order.get("status","") != "accepted"):
				wave.clear()
				phase = "massing"
				notes.append("Wave home: regroup and mass again.")
	orders.append_array(_hold_works(observation,combat.filter(func(u): return not wave.has(u.id) and u.id != scout and u.id != _expander 		and not _boarding.has(u.id) and not (u.order.get("type","") in ["attack_objective","scout_area","withdraw"] and u.order.get("status","") == "accepted")),orders,notes))
	return {"orders":orders,"annotation":" ".join(notes)}

# odds (fronts balance, user 2026-11-29): a wave waits until it outnumbers the enemy seen at the target by this ratio.
# Both sides count formations weighted by health: own by hp/max_hp, enemy by the last-seen health fraction of combat
# units reported within ODDS_RADIUS of the target in the last ODDS_AGE seconds.
const ODDS_RADIUS := 120.0 # About 500 m.
const ODDS_AGE := 240.0
const AA_MARGIN := 1.2 # Reports carry no training level, so pad the sheet reach.
const DROP_STEP := 60.0 # About 250 m between Little Bird drop candidates.
const UNCOUNTED := ["delivery_truck"]
# Works (user 2026-11-29, after turtle won 9/9): attacks into held works lost 3-6 units per kill, so an enemy unit within
# WORKS_REACH of a trench or bunker cell the objective lists ("works", positions) counts WORKS_WEIGHT. Empty works add nothing.
const WORKS_REACH := 15.0 # About 60 m.
const WORKS_WEIGHT := 2.0
func _odds(observation: Dictionary, sent: Array) -> Dictionary:
	var own := 0.0
	for unit: Dictionary in sent:
		own += float(unit.hp)/maxf(float(unit.max_hp),0.001)
	var enemy := 0.0
	var objectives: Array = observation.get("objectives",[])
	if objectives.is_empty() or float(personality.get("odds",0.0)) <= 0.0:
		return {"own":own,"enemy":0.0}
	var target: Vector2 = objectives[0].position
	for report: Dictionary in observation.reports:
		if report.type == "unit" and not report.kind in UNCOUNTED and float(report.get("age",0.0)) <= ODDS_AGE 				and report.position.distance_to(target) <= ODDS_RADIUS:
			var dug_in: bool = objectives[0].get("works",[]).any(func(w): return report.position.distance_to(w) <= WORKS_REACH)
			enemy += float(report.get("hp_fraction",1.0))*(WORKS_WEIGHT if dug_in else 1.0)
	return {"own":own,"enemy":enemy}

# An air personality builds its own supply chain with one Bulldozer, one building at a time: Iron Mine, Steel Mill, Oil Well,
# Refinery, Helo Factory. It saves gold for the next link from CHAIN_AFTER seconds, and sends a free Bulldozer back to an unfinished one.
const CHAIN := ["iron_mine","steel_mill","oil_well","refinery","helo_factory"]
# Every economy personality first (re)builds a working base with its Bulldozer: from a bare Construction Center start
# (matched experiments) this is what lets it play at all. Scenarios that start with these buildings skip it.
const BASE_PLAN := ["barracks","gold_mine","vehicle_factory","embassy"]
func _plan() -> Array:
	return BASE_PLAN+(CHAIN if personality.get("air",false) else [])

func _structures(observation: Dictionary, budget: Array, notes: Array) -> Array:
	if observation.own.economy.get("structures",[]).is_empty():
		return []
	var dozers: Array = observation.own.units.filter(func(u): return u.role == "builder" and not u.moving 		and not (u.order.get("type","") == "build_structure" and u.order.get("status","") == "accepted"))
	var attended := {}
	for unit: Dictionary in observation.own.units:
		if unit.order.get("type","") == "build_structure" and unit.order.get("status","") == "accepted":
			attended[str(unit.order.target).substr(10)] = true
	var unfinished := false
	for building: Dictionary in observation.own.economy.buildings:
		if float(building.get("build_remaining",0.0)) > 0.0:
			unfinished = true
			if not attended.has(building.id) and not dozers.is_empty():
				notes.append("%s goes back to the unfinished %s." % [dozers[0].id,building.kind])
				return [{"type":"build_structure","units":[dozers[0].id],"kind":building.kind,"rejoin":building.id}]
	if unfinished:
		return []
	var offered := {}
	for item: Dictionary in observation.own.economy.structures:
		offered[item.kind] = item
	var owned: Array = observation.own.economy.buildings.map(func(b): return b.kind)
	for kind: String in _plan():
		var item: Dictionary = offered.get(kind,{})
		if item.is_empty() or item.error == "Already built" or owned.has(kind): # Mines repeat now; the plan builds one of each.
			continue
		if item.error == "" and budget[0] >= float(item.cost) and not dozers.is_empty():
			budget[0] -= float(item.cost)
			notes.append("%s builds a %s (%dg)." % [dozers[0].id,item.kind,roundi(item.cost)])
			return [{"type":"build_structure","units":[dozers[0].id],"kind":item.kind}]
		# Without a Bulldozer there is nothing to save for: leave the gold so _builds can buy one.
		if (item.error == "" or (str(item.error).begins_with("Needs ") and str(item.error).ends_with("g"))) and float(observation.time) >= CHAIN_AFTER 				and observation.own.units.any(func(u): return u.role == "builder"):
			budget[0] = 0.0 # Save for the next link before buying more units.
			notes.append("Save for the %s." % item.kind)
		break
	return []

# The air wing. Apaches sortie with a wave and go home to repair and rearm when hurt or empty; a Chinook ferries a company
# from home to the launch line (board, fly, land, unload) and goes back to its pad for the next one.
func _air(observation: Dictionary, by_id: Dictionary, garrisoned: Dictionary, notes: Array) -> Array:
	var out := []
	if not personality.get("air",false):
		return out
	var home: Vector2 = observation.home
	var front: Vector2 = observation.objectives[0].position
	front = front+front.direction_to(home)*220.0
	# return_to_base and board are not followed as orders, so remember them: an aircraft sent home until it lands,
	# a company walking to a Chinook until it is aboard (gone from the roster) or the Chinook leaves.
	for id: String in _sent_home.keys():
		if not by_id.has(id) or by_id[id].landed:
			_sent_home.erase(id)
	for rider: String in _boarding.keys():
		var carrier: Dictionary = by_id.get(_boarding[rider],{})
		if not by_id.has(rider) or carrier.is_empty() or not carrier.landed:
			_boarding.erase(rider)
	for unit: Dictionary in observation.own.units:
		if not unit.get("aircraft",false):
			continue
		var order_type: String = unit.order.get("type","")
		if unit.product == "apache":
			var hurt: bool = unit.hp < 0.4*unit.max_hp or int(unit.ammo.get("hellfire",0)) == 0
			if not unit.landed and (hurt or phase != "attacking"):
				if not _sent_home.has(unit.id):
					_sent_home[unit.id] = true
					out.append({"type":"return_to_base","units":[unit.id]})
					notes.append("%s returns to base (%s)." % [unit.id,"hurt or empty" if hurt else "no wave"])
			elif unit.landed and phase == "attacking" and not hurt and order_type != "attack_objective":
				out.append({"type":"attack_objective","units":[unit.id],"target":_objective(observation)})
				notes.append("%s sorties with the wave." % unit.id)
		elif unit.product == "c130":
			out.append_array(_paradrop_run(unit,observation,garrisoned,notes))
		elif unit.product in ["chinook","little_bird"]: # Little Bird seats 6: only depleted companies fit.
			var load := float(unit.cargo_load)
			var at_pad := false # Within the factory's landing pad.
			for building: Dictionary in observation.own.economy.buildings:
				if building.kind == "helo_factory" and unit.position.distance_to(building.position) <= PAD_RADIUS:
					at_pad = true
			var walking: bool = _boarding.values().has(unit.id)
			if load <= 0.0: _hover_tried.erase(unit.id)
			if load <= 0.0 and at_pad: _drops.erase(unit.id)
			var drop: Vector2 = _drops.get(unit.id,front)
			if load > 0.0 and unit.landed and not at_pad and unit.position.distance_to(drop) <= 40.0:
				out.append({"type":"unload","units":[unit.id]})
				notes.append("%s unloads at the launch line." % unit.id)
			elif load > 0.0 and not unit.landed and unit.position.distance_to(drop) <= 20.0:
				# Raider: hover and unload once stopped; still loaded afterwards (woods without Fast-Rope) means land instead.
				var hover: bool = unit.product == "little_bird" and "raider" in observation.own.economy.get("research",{}).get("completed",[]) and not _hover_tried.has(unit.id)
				if hover and not unit.moving:
					_hover_tried[unit.id] = true
					out.append({"type":"unload","units":[unit.id]})
					notes.append("%s unloads from the hover at the launch line." % unit.id)
				elif not hover:
					out.append({"type":"land","units":[unit.id]})
			elif load > 0.0 and unit.landed and at_pad and not walking:
				var target := "launch_line"
				if unit.product == "little_bird": # Only the Little Bird routes around air defence (user: not the C-130).
					var safe: Variant = _safe_drop(unit.position,observation)
					if safe == null:
						notes.append("%s holds: known air defence covers every drop." % unit.id)
						continue
					_drops[unit.id] = safe
					if safe != front: target = "point:%.1f,%.1f" % [safe.x,safe.y]
				out.append({"type":"defend_position","units":[unit.id],"target":target})
				notes.append("%s lifts a company to %s." % [unit.id,target])
			elif load <= 0.0 and not at_pad and not _sent_home.has(unit.id) and order_type != "defend_position":
				_sent_home[unit.id] = true
				out.append({"type":"return_to_base","units":[unit.id]})
				notes.append("%s returns to base." % unit.id)
			elif load <= 0.0 and unit.landed and at_pad and not walking:
				var riders := _lift_riders(observation,garrisoned,int(unit.capacity)-int(load))
				if riders.is_empty() and unit.product == "chinook": # Infantry first; else one researched light vehicle fills the whole bay.
					riders = observation.own.units.filter(func(u): return u.get("airlift",false) and u.role == "combat" and not garrisoned.has(u.id) \
						and not wave.has(u.id) and not _boarding.has(u.id) and u.id != scout and u.id != _expander and u.get("drones",{}).is_empty() \
						and u.position.distance_to(home) <= HOME_RADIUS)
				if not riders.is_empty():
					_boarding[riders[0].id] = unit.id
					out.append({"type":"board","units":[riders[0].id],"carrier":unit.id})
					notes.append("%s boards %s." % [riders[0].id,unit.id])
	# Companies set down at the launch line join the next push.
	for unit: Dictionary in observation.own.units:
		if (unit.product == "infantry" or unit.get("airlift",false)) and unit.role == "combat" and not garrisoned.has(unit.id) and not wave.has(unit.id) \
				and ([front]+_drops.values()).any(func(p): return unit.position.distance_to(p) <= 90.0) and unit.order.get("type","") not in ["attack_objective","scout_area"] and not unit.moving \
				and not unit.get("descending",false): # 90: paradropped companies land spread out.
			out.append({"type":"attack_objective","units":[unit.id],"target":_objective(observation)})
			notes.append("%s, lifted forward, attacks." % unit.id)
	return out

# Recently reported launchers that can hit a helicopter: [position, padded reach].
func _air_threats(observation: Dictionary) -> Array:
	var out := []
	for report: Dictionary in observation.reports:
		if not report.get("anti_air",false) or float(report.get("age",0.0)) > ODDS_AGE: continue
		var variant: String = report.get("product","") if report.get("product","") != "" else report.get("kind","")
		var spec: Dictionary = AntiAir.sheet({"variant":variant,"sa7":variant not in ["s300","antiair_battery"]})
		out.append([report.position,float(spec.range)/Data.SHEET_UNITS_PER_MAP_UNIT*float(Data.SETTINGS.range_scale)*AA_MARGIN])
	return out

# First drop near the launch line whose point and straight flight from the pad stay outside every known launcher's reach, or null.
func _safe_drop(start: Vector2, observation: Dictionary) -> Variant:
	var front: Vector2 = Orders.resolve("launch_line",observation)
	var back: Vector2 = front.direction_to(observation.home)
	var side := back.orthogonal()*DROP_STEP
	var bounds: Array = Orders.position_bounds(observation)
	var area := Rect2(bounds[0],bounds[1],bounds[2],bounds[3])
	var threats := _air_threats(observation)
	for offset: Vector2 in [Vector2.ZERO,side,-side,back*DROP_STEP,back*DROP_STEP+side,back*DROP_STEP-side,back*DROP_STEP*2.0]:
		var at: Vector2 = front+offset
		if area.has_point(at) and threats.all(func(t): return Geometry2D.get_closest_point_to_segment(t[0],start,at).distance_to(t[0]) > t[1]):
			return at
	return null

# Idle home infantry companies that fit the free seats, in roster order; size is alive members, as boarding counts them.
func _lift_riders(observation: Dictionary, garrisoned: Dictionary, room: int) -> Array:
	var out := []
	var full := int(Data.PRODUCTS.infantry.members)
	for u: Dictionary in observation.own.units:
		if u.product != "infantry" or u.role != "combat" or garrisoned.has(u.id) or wave.has(u.id) or _boarding.has(u.id) \
				or u.position.distance_to(observation.home) > HOME_RADIUS: continue
		var size := clampi(ceili(full*float(u.hp)/maxf(float(u.max_hp),0.001)),0,full)
		if size <= room:
			out.append(u)
			room -= size
	return out

# C-130 (once Paratroopers is researched): fill up at base, drop on the launch line, fly home for the next stick.
func _paradrop_run(unit: Dictionary, observation: Dictionary, garrisoned: Dictionary, notes: Array) -> Array:
	if not unit.get("paradrop",false): return []
	var load := float(unit.cargo_load)
	if not unit.landed:
		if load <= 0.0 and not _sent_home.has(unit.id):
			_sent_home[unit.id] = true
			notes.append("%s returns to base after the drop." % unit.id)
			return [{"type":"return_to_base","units":[unit.id]}]
		return []
	if _boarding.values().has(unit.id): return [] # Companies are still walking aboard.
	var riders: Array = [] if load >= 24.0 else _lift_riders(observation,garrisoned,int(unit.capacity)-int(load))
	if riders.is_empty():
		if load <= 0.0: return []
		notes.append("%s paradrops %d troops on the launch line." % [unit.id,int(load)])
		return [{"type":"paradrop","units":[unit.id],"target":"launch_line"}]
	var out := []
	for rider: Dictionary in riders:
		_boarding[rider.id] = unit.id
		out.append({"type":"board","units":[rider.id],"carrier":unit.id})
		notes.append("%s boards %s for a paradrop." % [rider.id,unit.id])
	return out

# Operators remain behind the infantry screen. Only current faction contacts can
# receive attack UAVs; reconnaissance can search the known objective without one.
func _drones(observation: Dictionary, notes: Array) -> Array:
	var out := []
	# New UAV Factories build no Small ISR by default; turn on a modest pool, as the Fronts commander does.
	for factory: Dictionary in observation.own.economy.get("uav_factories",[]):
		if not factory.operational: continue
		if not factory.small_isr_locked and int(factory.allocation.isr.get("small",0)) == 0:
			out.append({"type":"allocate_uav","role":"isr","allocation":{"small":mini(3,int(factory.capacity.small))}})
		break # allocate_uav applies to the first operational factory.
	var stocks: Dictionary = observation.own.economy.get("stockpiles",{}).duplicate()
	var base: Vector2 = observation.objectives[0].position
	var front: Vector2 = base+base.direction_to(observation.home)*220.0
	for unit: Dictionary in observation.own.units:
		if not unit.get("has_drone",false) or unit.get("drone_role","") != "":
			continue
		var airborne: Dictionary = unit.get("drones",{})
		if personality.name != "turtle" and unit.position.distance_to(front) > 30.0 \
				and float(observation.time) < float(personality.get("push_after",0.0))*0.5:
			continue
		if airborne.is_empty() and not unit.moving and unit.position.distance_to(front) > 30.0 \
				and float(observation.time) >= float(personality.get("push_after",0.0))*0.5 \
				and personality.name != "turtle":
			out.append({"type":"defend_position","units":[unit.id],"target":"launch_line"})
			continue
		if unit.moving:
			continue
		var size: String = unit.get("drone_size","small")
		var target := ""
		var nearest := float(unit.get("drone_range",0.0))
		if nearest <= 0.0: nearest = 270.0
		for report: Dictionary in observation.reports:
			var distance: float = unit.position.distance_to(report.position)
			if observation.contacts.has(report.id) and distance < nearest:
				nearest = distance
				target = "contact:"+report.id
		var fpv_role := "fiber" if "fiber_fpv" in observation.own.economy.get("research",{}).get("completed",[]) and size == "small" and nearest <= 200.0 else "fpv"
		for role: String in ["isr",fpv_role]:
			var key := Data.uav_stock_key(size,"isr" if role == "isr" else "attack")
			if airborne.has("isr" if role == "isr" else "fpv") or int(stocks.get(key,0)) < 1 or (role != "isr" and target == ""):
				continue
			stocks[key] -= 1
			out.append({"type":"launch_uav","units":[unit.id],"role":role,"size":size,
				"target":_objective(observation) if role == "isr" else target})
	if not out.is_empty():
		notes.append("Position drone operators; scout the objective and strike observed targets.")
	return out

# Trigger Subsidize Birthrate when working-age population runs low and surplus Gold allows.
func _research(observation: Dictionary, budget: Array, notes: Array, planned: Array) -> Array:
	var out := []
	var econ: Dictionary = observation.own.economy
	var res: Dictionary = econ.get("research",{})
	if res.is_empty():
		return out
	# 1. Build a Research Facility once basic production is online and budget comfortably covers it.
	var buildings: Array = econ.get("buildings",[])
	var has_facility := buildings.any(func(b): return b.kind == "research_facility")
	var has_prod := buildings.any(func(b): return b.kind in ["barracks","vehicle_factory","uav_factory"] and float(b.get("build_remaining",0.0)) <= 0.0)
	# One building per decision: a second would reuse the Bulldozer or the same open spot.
	if not has_facility and has_prod and not planned.any(func(o): return o.type == "build_structure"):
		var builders: Array = observation.own.units.filter(func(u): return u.role == "builder" and not u.moving and u.order.get("type","") != "build_structure")
		if not builders.is_empty():
			for s: Dictionary in econ.get("structures",[]):
				if s.kind == "research_facility" and s.error == "" and budget[0] >= float(s.cost) + 120.0:
					out.append({"type":"build_structure","units":[builders[0].id],"kind":"research_facility"})
					budget[0] -= float(s.cost)
					notes.append("Build Research Facility.")
					break
	# 2. Keep research active across the whole tree, prioritizing the personality's branch then cheapest open node.
	if res.get("operational",false) and str(res.get("active","")) == "":
		var open_by_id := {}
		for p: Dictionary in res.get("projects",[]):
			if p.error == "" and float(p.cost) <= budget[0]: # Saving for a building (budget 0) pauses research.
				open_by_id[p.id] = p
		if not open_by_id.is_empty():
			var focus: String = str(personality.get("focus",""))
			var pref: Array = []
			if focus == "drones":
				pref = ["yoyo","eyes","gps_hardened","thermals","radio_relay","thermobaric","ground_control","fiber_fpv","air_jammer","marsupial"]
			elif focus == "armor" or personality.name == "turtle":
				pref = ["woodland_mobility","drone_defense","artillery_range","vehicle_scout","mobile_radar","gps_munition","vehicle_airlift","machine_gun","shock","specialist","capacity"]
			elif personality.get("air",false) or personality.get("transport",false):
				pref = ["little_bird","jet_payload","airstrip","helicopter_ew","c130","nap_of_the_earth","jet_survivability","paratroopers","machine_gun","raider","fast_rope","airborne_drones","sniper","woodland_mobility","vehicle_scout","vehicle_airlift"]
			else:
				pref = ["machine_gun","shock","raider","grenades","cqb","specialist","capacity","sniper","woodland_mobility","drone_defense"]
			var pick := ""
			for pid: String in pref:
				if open_by_id.has(pid):
					pick = pid
					break
			if pick == "":
				var best_cost := INF
				for pid: String in open_by_id:
					var c: float = float(open_by_id[pid].cost)
					if c < best_cost:
						best_cost = c
						pick = pid
			if pick != "":
				out.append({"type":"select_research","project":pick})
				budget[0] -= float(open_by_id[pick].cost)
				notes.append("Research %s." % open_by_id[pick].name)
	# 3. Equip eligible stopped infantry squads near a depot with unlocked items (machine gun, armour, grenades, javelin, stinger, sniper).
	var item_order := ["machine_gun","body_armour","grenades","javelin","stinger","sniper"]
	var equipped_count := 0
	for offer: Dictionary in res.get("equipment",[]):
		if equipped_count >= 2: break
		var by_item := {}
		for e: Dictionary in offer.items:
			by_item[e.item] = float(e.price)
		for item: String in item_order:
			if by_item.has(item) and budget[0] >= by_item[item] + 80.0:
				out.append({"type":"equip_unit","units":[offer.unit],"item":item})
				budget[0] -= by_item[item]
				equipped_count += 1
				notes.append("Equip %s with %s." % [offer.unit,item])
				break
	# 4. Attach any unattached sniper teams to nearby infantry squads.
	for tid: String in res.get("free_snipers",[]):
		out.append({"type":"attach_sniper","units":[tid]})
	return out

# Active research abilities + scripted mortar production/deployment.
func _active_abilities(observation: Dictionary, budget: Array, notes: Array, planned: Array) -> Array:
	var out := []
	var econ: Dictionary = observation.own.economy
	var res: Dictionary = econ.get("research",{})
	var done: Array = res.get("completed",[])
	var stocks: Dictionary = econ.get("stockpiles",{}).duplicate()
	var own: Array = observation.own.units
	var obj_pos: Vector2 = observation.objectives[0].position if not observation.objectives.is_empty() else observation.home
	# 1. Buy up to one mortar team (highest unlocked at Barracks) when affordable.
	if not _owns_or_queued(econ,own,func(p): return p.begins_with("mortar_")):
		for mprod: String in ["mortar_120","mortar_81","mortar_60"]:
			if _queue_one(mprod,econ,budget,notes,planned,out): break
	# 1b. Field one of each researched unlock so the research is not wasted (node id == product id).
	for unlock: String in ["mobile_radar","little_bird","c130"]:
		if unlock in done and not _owns_or_queued(econ,own,func(p): return p == unlock):
			_queue_one(unlock,econ,budget,notes,planned,out)
	# 2. Unload loaded 120 mm mortar carriers near the front so teams can lay guns.
	for u: Dictionary in own:
		if u.get("product","") == "mortar_technical" and int(u.get("cargo_load",0)) > 0 and not u.moving:
			if u.position.distance_to(obj_pos) <= 320.0:
				out.append({"type":"unload","units":[u.id]})
				notes.append("Unload 120 mm mortar team from %s." % u.id)
			elif u.order.get("type","") != "defend_position":
				out.append({"type":"defend_position","units":[u.id],"target":"launch_line"})
	# 3. Vehicle Scout Drone: stopped Bradley/Abrams launch small ISR drones when researched.
	var isr_key := Data.uav_stock_key("small","isr")
	if "vehicle_scout" in done and int(stocks.get(isr_key,0)) > 0:
		for u: Dictionary in own:
			if u.get("product","") in ["bradley","abrams"] and not u.moving and u.get("drones",{}).is_empty() and int(stocks.get(isr_key,0)) > 0:
				stocks[isr_key] -= 1
				out.append({"type":"launch_uav","units":[u.id],"role":"isr","size":"small","target":_objective(observation)})
				notes.append("%s launches scout ISR drone." % u.id)
				break
	# 4. Airborne Jammer & Marsupial payload drops from medium/large ISR drones near enemy contacts.
	var atk_key := Data.uav_stock_key("small","attack")
	for u: Dictionary in own:
		var drops: Array = u.get("drops",[])
		if drops.is_empty(): continue
		var near_enemy: bool = observation.reports.any(func(r): return r.id in observation.contacts and u.position.distance_to(r.position) <= 180.0)
		if not near_enemy: continue
		if "jammer" in drops and int(stocks.get(isr_key,0)) >= 1:
			stocks[isr_key] -= 1
			out.append({"type":"drone_drop","units":[u.id],"item":"jammer"})
			notes.append("%s drops Airborne Jammer." % u.id)
		elif "marsupial" in drops and int(stocks.get(atk_key,0)) >= 2:
			stocks[atk_key] -= 2
			out.append({"type":"drone_drop","units":[u.id],"item":"marsupial"})
			notes.append("%s drops Marsupial FPV pair." % u.id)
	return out

func _owns_or_queued(econ: Dictionary, own: Array, match_product: Callable) -> bool:
	return own.any(func(u): return match_product.call(str(u.get("product","")))) \
		or econ.get("buildings",[]).any(func(b): return b.queue.any(func(i): return match_product.call(str(i.product))))

# Queue one product if its catalogue entry is legal, a maker has a free slot and gold remains afterwards.
func _queue_one(product: String, econ: Dictionary, budget: Array, notes: Array, planned: Array, out: Array) -> bool:
	var entry: Array = econ.get("catalogue",[]).filter(func(c): return c.product == product and c.error == "")
	# This turn's earlier purchases may already fill the queue.
	var maker: String = Data.PRODUCTS[product].building
	var free: int = -(planned+out).filter(func(o): return o.type == "build_unit" and Data.PRODUCTS[o.product].building == maker).size()
	for b: Dictionary in econ.get("buildings",[]):
		if b.kind == maker: free += maxi(0,Data.MAX_QUEUE-b.queue.size())
	if free <= 0 or entry.is_empty() or budget[0] < float(entry[0].cost) + 100.0: return false
	out.append({"type":"build_unit","product":product})
	budget[0] -= float(entry[0].cost)
	notes.append("Queue %s." % product)
	return true

func _policy(observation: Dictionary, budget: Array, notes: Array) -> Array:
	var population: Dictionary = observation.own.economy.get("population",{})
	if population.is_empty() or population.get("subsidize_error","") != "":
		return []
	var cost: float = float(population.get("subsidize_cost",200.0))
	if int(population.get("working_age",0)) < 40 and budget[0] >= maxf(300.0,cost):
		budget[0] -= cost
		notes.append("Subsidize Birthrate.")
		return [{"type":"subsidize_birthrate"}]
	return []

# Keep one infantry company holding the chosen open expansion site.
func _expand(observation: Dictionary, by_id: Dictionary, garrisoned: Dictionary, notes: Array) -> Array:
	var style: String = personality.get("expand","")
	var open: Array = observation.get("expansions",[]).filter(func(x): return x.open)
	if style == "" or open.is_empty():
		return []
	var home: Vector2 = observation.home
	var best: Dictionary = {}
	for site: Dictionary in open:
		var value := 0.0
		for resource: String in site.yield_per_second:
			value += float(site.yield_per_second[resource])*(1.0 if resource == "gold" else 5.0)
		var better: bool = best.is_empty() or (home.distance_to(site.position) < home.distance_to(best.position) if style == "near" \
			else value > float(best.get("_value",0.0)))
		if better:
			best = site.duplicate()
			best["_value"] = value
	var target: String = "expansion:"+best.id
	if by_id.has(_expander) and by_id[_expander].order.get("target","") == target:
		return []
	var candidates: Array = observation.own.units.filter(func(u): return u.product == "infantry" and u.role == "combat" \
		and not garrisoned.has(u.id) and not wave.has(u.id) and u.id != scout and u.position.distance_to(home) <= HOME_RADIUS)
	if candidates.is_empty():
		return []
	_expander = candidates[0].id
	notes.append("%s holds the %s site." % [_expander,best.id])
	return [{"type":"defend_position","units":[_expander],"target":target}]

func _save_upgrade(_factory: Dictionary, _stock: Dictionary, _budget: Array) -> void:
	pass # Difficulty strategies may hold gold for a factory level here.

# Meet the supplier once, then keep a batch in stock or on the road.
func _trade(observation: Dictionary, budget: Array, notes: Array) -> Array:
	var plan: Dictionary = personality.get("trade",{})
	var trade: Dictionary = observation.own.economy.get("trade",{})
	if plan.is_empty() or trade.is_empty() or not trade.embassy:
		return []
	for supplier: Dictionary in trade.suppliers:
		if supplier.supplier != plan.supplier:
			continue
		if not supplier.agreed:
			if budget[0] < supplier.meeting_fee:
				budget[0] = 0.0 # Do not spend the supplier fund on cheaper units forever.
				return []
			budget[0] -= supplier.meeting_fee
			notes.append("Meet the %s supplier (%dg)." % [supplier.resource,roundi(supplier.meeting_fee)])
			return [{"type":"trade","action":"negotiate","supplier":supplier.supplier}]
		var have := int(observation.own.economy.stockpiles.get(supplier.supplier,0))+int(supplier.in_transit)
		var batch := maxi(int(plan.batch),int(supplier.get("minimum_order",10)))
		var price: float = batch*float(supplier.unit_price)
		if have < batch and trade.idle_trucks > 0:
			if budget[0] < price:
				budget[0] = 0.0
				return []
			budget[0] -= price
			notes.append("Import %d %s." % [batch,supplier.resource])
			return [{"type":"trade","action":"import","supplier":supplier.supplier,"quantity":batch}]
	return []

# Engineers build the planned works in order: one site at a time each.
func _works(observation: Dictionary, budget: Array, notes: Array) -> Array:
	var plan: Array = personality.get("works",[])
	if plan.is_empty():
		return []
	var sites := {}
	for site: Dictionary in observation.own.get("sites",[]):
		sites[site.id] = site
	var busy := {}
	for unit: Dictionary in observation.own.units:
		if unit.role == "engineer" and unit.order.get("type","") == "build_work" and unit.order.get("status","") == "accepted":
			busy[unit.order.target] = true
	var idle: Array = observation.own.units.filter(func(u): return u.role == "engineer" and not (u.order.get("type","") == "build_work" and u.order.get("status","") == "accepted"))
	var orders := []
	for step: Array in plan:
		if idle.is_empty():
			break
		var site: Dictionary = sites.get(step[0],{})
		if site.is_empty() or site.state == "built" or busy.has("site:"+site.id):
			continue
		var cost := 0.0 if site.state == "under_way" else float(Data.WORKS[step[1]].cost)
		if cost > budget[0]:
			break
		budget[0] -= cost
		var engineer: Dictionary = idle.pop_front()
		orders.append({"type":"build_work","units":[engineer.id],"work":step[1],"site":site.id})
		notes.append("%s builds a %s at %s." % [engineer.id,step[1],site.id])
	# An engineer with nothing left to build steps back home, out of the bunker it may stand in.
	for engineer: Dictionary in idle:
		if engineer.order.get("type","") == "build_work":
			orders.append({"type":"defend_position","units":[engineer.id],"target":"home"})
			notes.append("%s has no work: back home." % engineer.id)
	return orders

# Keep an infantry company in each built bunker listed in `garrison`.
func _garrison(observation: Dictionary, garrisoned: Dictionary, notes: Array) -> Array:
	var plan: Array = personality.get("garrison",[])
	var held := {}
	for unit: Dictionary in observation.own.units:
		var target: String = unit.order.get("target","")
		if unit.order.get("type","") == "defend_position" and target.begins_with("site:"):
			held[target] = unit.id
			garrisoned[unit.id] = true
	var orders := []
	for site: Dictionary in observation.own.get("sites",[]):
		if not plan.has(site.id) or site.work != "bunker" or held.has("site:"+site.id):
			continue
		var candidates: Array = observation.own.units.filter(func(u): return u.product == "infantry" and u.role == "combat" \
			and not garrisoned.has(u.id) and u.position.distance_to(observation.home) <= HOME_RADIUS)
		if candidates.is_empty():
			continue
		# Prefer a company outside the wave; else pull one still at home (a push can claim them all first: Turtle 2026-12-15).
		candidates.sort_custom(func(a,b): return not wave.has(a.id) and wave.has(b.id))
		var unit: Dictionary = candidates[0]
		if site.state != "built": # Under way: keep its company out of the push until it is built.
			if not wave.has(unit.id): garrisoned[unit.id] = true
			continue
		if wave.has(unit.id):
			wave.erase(unit.id)
			_wave_strength -= float(unit.hp) # Leaving the wave is not a loss: keep the withdraw ratio honest.
		garrisoned[unit.id] = true
		orders.append({"type":"defend_position","units":[unit.id],"target":"site:"+site.id})
		notes.append("%s occupies the %s." % [unit.id,site.id])
	return orders

const Data = preload("res://campaign/production_data.gd")
const AntiAir = preload("res://campaign/anti_air.gd")
const Orders = preload("res://campaign/commander/orders.gd")

# Keep the Miners and engineers up, then buy the personality's mix, cheapest gap first.
# A gap that waits for materials (Steel on the road) is saved for, not skipped.
func _builds(observation: Dictionary, actions: Dictionary, budget: Array, notes: Array) -> Array:
	var legal := {}
	for entry: Dictionary in actions.orders:
		if entry.type == "build_unit":
			for item: Dictionary in entry.products:
				legal[item.product] = float(item.cost.gold)
	var waiting := {} # Short of gold or materials ("Needs 350g", "Needs 1 Steel"): save for it.
	for item: Dictionary in actions.unavailable:
		var reason := str(item.get("reason",""))
		if item.type == "build_unit" and reason.begins_with("Needs ") and reason.substr(6,1).is_valid_int() \
				and (reason.ends_with("g") or not personality.get("trade",{}).is_empty()):
			waiting[item.product] = "gold" if reason.ends_with("g") else "materials"
	var counts := {}
	for unit: Dictionary in observation.own.units:
		counts[unit.product] = int(counts.get(unit.product,0))+1
	for building: Dictionary in observation.own.economy.buildings:
		for item: Dictionary in building.queue:
			counts[item.product] = int(counts.get(item.product,0))+1
	var miner_prices: Array = observation.own.economy.get("mining",{}).get("miner_prices",[])
	var miners_bought: int = int(observation.own.economy.get("mining",{}).get("miners_bought",0))
	var orders := []
	for i in int(personality.get("builds",BUILDS_PER_DECISION)):
		var choice := ""
		if int(counts.get("miner",0)) < int(personality.miners) and legal.has("miner"):
			choice = "miner"
		elif int(counts.get("engineer",0)) < int(personality.get("engineers",0)) and legal.has("engineer"):
			choice = "engineer"
		elif int(counts.get("bulldozer",0)) < 1 and (legal.has("bulldozer") or waiting.get("bulldozer","") == "gold") and (personality.get("air",false) or _base_missing(observation)):
			choice = "bulldozer"
		else:
			choice = _gap(counts,legal,waiting)
			# fill_while_waiting (fronts balance, user 2026-11-29): a gap short of materials (Steel on the road) does not
			# stall the factories; buy the next legal item of the mix meanwhile. A gap short of gold is still saved for.
			if waiting.get(choice,"") == "materials" and personality.get("fill_while_waiting",false):
				var short_of_gold := {}
				for product: String in waiting:
					if waiting[product] == "gold": short_of_gold[product] = true
				choice = _gap(counts,legal,short_of_gold)
		if choice == "" or not legal.has(choice):
			break
		var price: float = float(legal[choice])
		if choice == "miner" and not miner_prices.is_empty():
			price = float(miner_prices[mini(miners_bought,miner_prices.size()-1)])
		if price > budget[0]:
			break
		orders.append({"type":"build_unit","product":choice})
		budget[0] -= price
		counts[choice] = int(counts.get(choice,0))+1
		if choice == "miner":
			miners_bought += 1
	if not orders.is_empty():
		notes.append("Build %s." % ", ".join(orders.map(func(o): return o.product)))
	elif waiting.has(_gap(counts,legal,waiting)):
		notes.append("Save for %s." % _gap(counts,legal,waiting))
	return orders

func _base_missing(observation: Dictionary) -> bool:
	var kinds: Array = observation.own.economy.buildings.map(func(b): return b.kind)
	return BASE_PLAN.any(func(k): return not kinds.has(k)) and not observation.own.economy.get("structures",[]).is_empty()

func _gap(counts: Dictionary, legal: Dictionary, waiting: Dictionary) -> String:
	var choice := ""
	var best := INF
	var mix: Dictionary = personality.mix
	for product: String in mix:
		var share := float(counts.get(product,0))/maxf(float(mix[product]),0.001)
		if (legal.has(product) or waiting.has(product)) and share < best:
			best = share
			choice = product
	return choice

extends "res://campaign/commander/scripted_commander.gd"

# Fronts tactics use the same paid production and structured orders as the player.
var _air_threat := false
var _fuel_needed := false # Derived from own stock and aircraft at every decision.
var _smoke_until := 0.0
var _lift_stage := {} # Chinook id -> pickup or outbound; survives a save mid-flight.
var _lift_aim := {} # Freeze a loaded flight's landing zone until unload, even if objectives change.

func _init(settings: Dictionary = {}) -> void:
	super(settings)
	if personality.get("jets",false): personality.mix.erase("chinook")

# Every script fields every arm (user, 2026-12-07): products outside its own mix, bought only when buyable now and the
# mix is already well filled (weight 0.5 means the first one waits for a share of 2). Never saved or waited for.
const EXTRAS := {"technical":0.5,"anti_armor":0.25,"bmp2":0.5,"bradley":0.5,"abrams":0.25,"breacher":0.25,"artillery_105":0.5,
	"drone_infantry":0.5,"apache":0.25,"f18":0.25}
const EXTRA_PLAN := ["basic_munitions_facility","artillery_factory","uav_factory","embassy","iron_mine","steel_mill","helo_factory","air_factory"]
const PARADROP_AFTER := 60.0 # A loaded C-130 drops into the neutral area this far into the match.
const CAPS := {"chinook":2,"breacher":1} # At most this many of each are bought.
const AIR_DEFENCE := {"ew_vehicle":1,"s300":2} # Bought once aircraft or UAVs are seen.
const SPARE := 200.0 # Extra factories and vehicle levels come only from gold left over above this.

func _plan() -> Array:
	var plan := ["barracks","gold_mine","vehicle_factory"]
	if not personality.get("trade",{}).is_empty() or personality.get("raid",false) or _air_threat: plan.append("embassy")
	if personality.get("air",false): plan.append_array(CHAIN)
	if _fuel_needed and not plan.has("embassy"): plan.append("embassy")
	if personality.get("jets",false): plan.append("air_factory")
	if personality.get("siege",false): plan.append("artillery_factory")
	# Balanced builds a UAV Factory too (playtest 2026-12-14): without one it never had attack UAVs or Drone Infantry.
	if personality.get("raid",false) or personality.get("uav",false): plan.append("uav_factory")
	return plan

func _base_missing(observation: Dictionary) -> bool:
	var kinds: Array = observation.own.economy.buildings.map(func(b): return b.kind)
	return _plan().any(func(k): return not kinds.has(k)) and not observation.own.economy.get("structures",[]).is_empty()

func _structures(observation: Dictionary, budget: Array, notes: Array) -> Array:
	# Field the first Apache before saving for the more expensive jet branch.
	var jets: bool = personality.get("jets",false)
	if jets: personality.jets = observation.own.units.any(func(u): return u.product == "apache")
	var out := super(observation,budget,notes)
	if jets: personality.jets = true
	if out.is_empty(): out = _extra_structure(observation,budget,notes)
	var building: bool = observation.own.economy.buildings.any(func(b): return float(b.get("build_remaining",0.0)) > 0.0)
	var builder: bool = observation.own.units.any(func(u): return u.get("role","") == "builder")
	if personality.get("transport",false) and (not out.is_empty() or (building and builder)):
		budget[0] = 0.0 # Save the next lift-chain payment while the builder works.
	return out

func _extra_structure(observation: Dictionary, budget: Array, notes: Array) -> Array:
	var buildings: Array = observation.own.economy.get("buildings",[])
	var owned: Array = buildings.map(func(b): return b.kind)
	if _plan().any(func(k): return not owned.has(k)) or buildings.any(func(b): return float(b.get("build_remaining",0.0)) > 0.0): return []
	var dozers: Array = observation.own.units.filter(func(u): return u.get("role","") == "builder" and not u.moving and not (u.order.get("type","") == "build_structure" and u.order.get("status","") == "accepted"))
	if dozers.is_empty(): return []
	for kind: String in EXTRA_PLAN:
		for item: Dictionary in observation.own.economy.get("structures",[]):
			if item.kind != kind or owned.has(kind) or item.error != "" or budget[0] < float(item.cost)+SPARE: continue
			budget[0] -= float(item.cost)
			notes.append("%s builds a %s with spare gold." % [dozers[0].id,kind])
			return [{"type":"build_structure","units":[dozers[0].id],"kind":kind}]
	return []

func _gap(counts: Dictionary, legal: Dictionary, waiting: Dictionary) -> String:
	var allowed := legal.duplicate()
	var pending := waiting.duplicate()
	for product: String in CAPS:
		if int(counts.get(product,0)) >= CAPS[product]:
			allowed.erase(product)
			pending.erase(product)
	var choice := super(counts,allowed,pending)
	var best := INF if choice == "" else float(counts.get(choice,0))/maxf(float(personality.mix[choice]),0.001)
	for product: String in EXTRAS:
		var share: float = (float(counts.get(product,0))+1.0)/EXTRAS[product]
		if not personality.mix.has(product) and allowed.has(product) and share < best:
			best = share
			choice = product
	return choice

func _trade(observation: Dictionary, budget: Array, notes: Array) -> Array:
	var out := []
	var trade: Dictionary = observation.own.economy.get("trade",{})
	if _fuel_needed and trade.get("embassy",false):
		for supplier: Dictionary in trade.suppliers:
			if supplier.supplier != "fuel": continue
			if not supplier.agreed:
				if budget[0] < supplier.meeting_fee:
					budget[0] = 0.0
					return []
				budget[0] -= supplier.meeting_fee
				return [{"type":"trade","action":"negotiate","supplier":"fuel"}]
			var have: int = int(observation.own.economy.stockpiles.get("fuel",0))+int(supplier.in_transit)
			var price: float = 20.0*supplier.unit_price
			if supplier.agreed and have < 40 and trade.idle_trucks > 0:
				if budget[0] < price:
					budget[0] = 0.0
					return []
				budget[0] -= price
				return [{"type":"trade","action":"import","supplier":"fuel","quantity":20}]
	if personality.get("raid",false) and trade.get("embassy",false):
		for supplier: Dictionary in trade.suppliers:
			if supplier.supplier == "uas" and not supplier.agreed and budget[0] >= supplier.meeting_fee:
				budget[0] -= supplier.meeting_fee
				out.append({"type":"trade","action":"negotiate","supplier":"uas"})
	var steel_short: bool = observation.own.economy.get("catalogue",[]).any(func(item): return personality.mix.has(item.product) and str(item.error).trim_suffix(" in store").ends_with(" Steel"))
	if (_air_threat or steel_short) and personality.get("trade",{}).is_empty():
		personality.trade = {"supplier":"steel","batch":10}
	out.append_array(super(observation,budget,notes))
	return out

func _builds(observation: Dictionary, actions: Dictionary, budget: Array, notes: Array) -> Array:
	var out := []
	if _air_threat: # Two S300s and one EW vehicle against aircraft and UAVs (EW added, playtest 2026-12-14).
		for product: String in AIR_DEFENCE:
			var count: int = observation.own.units.filter(func(u): return u.product == product).size()
			for building: Dictionary in observation.own.economy.buildings:
				count += building.queue.filter(func(q): return q.product == product).size()
			if count >= AIR_DEFENCE[product]: continue
			for entry: Dictionary in actions.orders:
				if entry.type != "build_unit": continue
				for item: Dictionary in entry.products:
					if item.product == product and budget[0] >= item.cost.gold and count < AIR_DEFENCE[product]:
						out.append({"type":"build_unit","product":product})
						budget[0] -= item.cost.gold
						count += 1
	out.append_array(super(observation,actions,budget,notes))
	return _limit_builds(out,observation)

func _limit_builds(planned: Array, observation: Dictionary) -> Array:
	# Several individually legal purchases may share the last queue slot, crew or material.
	if not observation.own.economy.has("production_limits"): return planned
	var factories: Array = observation.own.economy.production_limits.duplicate(true)
	var shared: Dictionary = observation.own.economy.stockpiles.duplicate()
	var people: float = observation.own.economy.get("population",{}).get("available",INF)
	var out := []
	for order: Dictionary in planned:
		var spec: Dictionary = Data.PRODUCTS[order.product]
		var crew: int = int(spec.get("personnel",0))
		if people < crew: continue
		for factory: Dictionary in factories:
			if not factory.operational or factory.slots <= 0 or factory.kind not in spec.get("buildings",[spec.building]): continue
			var held: Dictionary = factory.materials if factory.local else shared
			var cost: Dictionary = Orders.Diplomacy.production_inputs(factory.kind,order.product)
			if cost.keys().any(func(g): return int(held.get(g,0)) < int(cost[g])): continue
			for good: String in cost: held[good] = int(held.get(good,0))-int(cost[good])
			factory.slots -= 1
			people -= crew
			out.append(order)
			break
	return out

func decide(observation: Dictionary, actions: Dictionary, context: Dictionary) -> Dictionary:
	_air_threat = _air_threat or float(observation.get("air_seen_at",-1.0)) >= 0.0 \
		or observation.reports.any(func(r): return r.id in observation.contacts and (r.get("aircraft",false) or r.get("uav",false)))
	_fuel_needed = int(observation.own.economy.stockpiles.get("fuel",0)) < 40 and observation.own.units.any(func(u): return u.get("aircraft",false))
	# Copies only what this strategy changes in place; the rest of the observation is read-only here.
	var seen := observation.duplicate()
	# Choose from sightings, never from the opponent's live roster. Keep an active wave's objective stable.
	if personality.get("weak_lane",false) and phase != "attacking":
		seen.objectives = seen.objectives.duplicate()
		seen.objectives.sort_custom(func(a,b): return _defenders(a.position,seen) < _defenders(b.position,seen))
	var result := super(seen,actions,context)
	for order: Dictionary in result.orders:
		if order.type == "lay_guns": order["automatic"] = false
	if personality.get("rush",false):
		for order: Dictionary in result.orders:
			if order.type == "attack_objective": order["route"] = "north" if seen.objectives[0].position.y < 720.0 else "south"
	_support(seen,actions,result.orders)
	_breach(seen,result.orders)
	_search_woods(seen,result.orders)
	return result

# Drone hunting (playtest 2026-12-14): a fresh sighting of an enemy UAV with no enemy ground unit seen near it sends
# the two nearest free rifle companies to sweep the woodline it most likely flew from: the woods nearest the
# UAV, within a small UAV's reach of it, leaning toward the enemy. One sweep per UAV sighting.
const HUNT_AGE := 15.0 # Seconds: only fresh UAV sightings start a sweep.
const HUNT_REACH := 300.0 # Map units: a small UAV's range from its operator.
const HUNT_SQUADS := 2
var _hunted := {} # UAV report id -> true once a sweep went after it (not saved: a reload may sweep once more).

func _search_woods(observation: Dictionary, out: Array) -> void:
	var busy := {}
	for order: Dictionary in out:
		for id: String in order.get("units",[]): busy[id] = true
	for report: Dictionary in observation.reports:
		if not report.get("uav",false) or _hunted.has(report.id) or float(report.get("age",INF)) > HUNT_AGE: continue
		if observation.reports.any(func(r): return not r.get("uav",false) and not r.get("aircraft",false) and r.get("type","") == "unit" \
				and float(r.get("age",INF)) <= HUNT_AGE and r.position.distance_to(report.position) <= HUNT_REACH): continue
		var point: Variant = _woods_near(report.position,observation.objectives[0].position if not observation.objectives.is_empty() else report.position)
		if point == null: continue
		var squads: Array = observation.own.units.filter(func(u): return u.kind == "rifle" and u.role == "combat" and not busy.has(u.id) \
			and not u.get("has_drone",false) and float(u.hp) > float(u.max_hp)*0.5)
		if squads.is_empty(): return
		squads.sort_custom(func(a,b): return a.position.distance_to(point) < b.position.distance_to(point))
		var ids: Array = squads.slice(0,HUNT_SQUADS).map(func(u): return u.id)
		out.append({"type":"attack_objective","units":ids,"target":"point:%.1f,%.1f" % [point.x,point.y],"route":"woods"})
		_hunted[report.id] = true
		return

# The Woods point nearest `at` within HUNT_REACH, ties going toward `enemy`; null if none.
static func _woods_near(at: Vector2, enemy: Vector2) -> Variant:
	const Field = preload("res://campaign/battlefield.gd")
	var best: Variant = null
	var score := INF
	var toward := at.direction_to(enemy)
	for ring in range(1,7):
		var radius := HUNT_REACH*float(ring)/6.0
		for step in 16:
			var point := at+Vector2.from_angle(TAU*step/16.0)*radius
			if Field.terrain_at(point) != "Woods": continue
			var candidate := radius-0.3*radius*toward.dot(at.direction_to(point))
			if candidate < score:
				score = candidate
				best = point
	return best

func _defenders(at: Vector2, observation: Dictionary) -> float:
	var strength := 0.0
	for report: Dictionary in observation.reports:
		if float(report.get("age",0.0)) <= ODDS_AGE and report.position.distance_to(at) <= ODDS_RADIUS:
			strength += float(report.get("hp_fraction",1.0))
	return strength

func _waves(observation: Dictionary, actions: Dictionary, context: Dictionary) -> Dictionary:
	# Operators and troops reserved for a lift must not be taken by a ground wave.
	var seen := observation.duplicate()
	seen.own = seen.own.duplicate()
	seen.own.units = seen.own.units.map(func(u): return u.duplicate()) # Roles are rewritten below.
	var reserved := _lift_reserve(seen)
	for unit: Dictionary in seen.own.units:
		if unit.get("has_drone",false) or unit.product == "s300": unit.role = "support"
		if reserved.has(unit.id): unit.role = "lift"
	var threshold: float = personality.attack_at
	if personality.get("breach",false) and phase in ["start","massing"]:
		var equipped: bool = seen.own.units.any(func(u): return u.product == "breacher") and seen.own.units.any(func(u): return u.role == "artillery")
		if not equipped: personality.attack_at = INF
	# Coordinate the first ground wave with the first lift; returning/empty transports do not gate later waves.
	if personality.get("transport",false) and _lift_aim.is_empty(): personality.attack_at = INF
	var result := super(seen,actions,context)
	personality.attack_at = threshold
	if not result.orders.any(func(o): return o.type == "upgrade_vehicle_factory"):
		# Under an air threat the factory climbs to the S300's level without the usual spare-gold margin.
		var reserve := 0.0 if _air_threat and not seen.own.units.any(func(u): return u.product == "s300") else 2.0*SPARE
		for factory: Dictionary in seen.own.economy.get("vehicle_factories",[]):
			if factory.upgrade_error != "" or gold_left < float(factory.upgrade_cost)+reserve: continue
			result.orders.append({"type":"upgrade_vehicle_factory","factory":factory.id})
			break
	return result

func _lift_reserve(observation: Dictionary) -> Dictionary:
	var reserved := {}
	for carrier: Dictionary in observation.own.units:
		if carrier.product != "chinook" or not carrier.landed or float(carrier.cargo_load) > 0.0 or carrier.position.distance_to(observation.waypoints.pickup) > 12.0: continue
		var room := int(carrier.capacity)
		for rider: Dictionary in observation.own.units:
			if rider.product != "infantry" or rider.role != "combat" or reserved.has(rider.id) or wave.has(rider.id) or rider.position.distance_to(observation.waypoints.pickup) > HOME_RADIUS: continue
			if rider.order.get("type","") == "attack_objective" or (_boarding.has(rider.id) and _boarding[rider.id] != carrier.id): continue
			var members := ceili(12.0*rider.hp/rider.max_hp)
			if members > room: continue
			room -= members
			reserved[rider.id] = carrier.id
	return reserved

func _air(observation: Dictionary, by_id: Dictionary, garrisoned: Dictionary, notes: Array) -> Array:
	var out := []
	for id: String in _sent_home.keys():
		if not by_id.has(id) or by_id[id].landed: _sent_home.erase(id)
	for id: String in _boarding.keys():
		var carrier: Dictionary = by_id.get(_boarding[id],{})
		if not by_id.has(id) or carrier.is_empty() or not carrier.landed: _boarding.erase(id)
	for unit: Dictionary in observation.own.units:
		if unit.product not in ["apache","f18"]: continue
		var ammo: String = "hellfire" if unit.product == "apache" else "bombs"
		var hurt: bool = unit.hp < 0.4*unit.max_hp or int(unit.ammo.get(ammo,0)) == 0
		if hurt and not unit.landed:
			if not _sent_home.has(unit.id):
				_sent_home[unit.id] = true
				out.append({"type":"return_to_base","units":[unit.id]})
		elif not hurt and not _sent_home.has(unit.id):
			# Strike observed armor, guns or supply even while the ground force masses.
			var target := _raid_target(unit,observation,INF)
			if target == "" and phase == "attacking": target = _objective(observation)
			if target != "" and (unit.order.get("target","") != target or unit.order.get("status","") != "accepted"):
				out.append({"type":"attack_objective","units":[unit.id],"target":target,"priority":"armor"})
	for unit: Dictionary in observation.own.units:
		if unit.get("paradrop",false) and float(unit.get("cargo_load",0.0)) > 0.0 and not unit.moving and float(observation.time) >= PARADROP_AFTER:
			out.append({"type":"paradrop","units":[unit.id],"target":"launch_line"})
		# Paratroopers (and anyone else idle on the launch line) press on to the objective.
		elif unit.product == "infantry" and unit.role == "combat" and not unit.moving and not unit.get("descending",false) and not wave.has(unit.id) 				and unit.order.get("type","") not in ["attack_objective","withdraw"] and unit.position.distance_to(Orders.resolve("launch_line",observation)) <= 60.0:
			out.append({"type":"attack_objective","units":[unit.id],"target":_objective(observation)})
	if not observation.own.units.any(func(u): return u.product == "chinook"): return out
	var landing: Vector2 = observation.waypoints.flank_landing
	var pickup: Vector2 = observation.waypoints.pickup
	for unit: Dictionary in observation.own.units:
		if unit.product != "chinook": continue
		var stage: String = _lift_stage.get(unit.id,"pickup")
		var flight_aim: Vector2 = _lift_aim.get(unit.id,landing)
		var walking: bool = _boarding.values().has(unit.id)
		if float(unit.cargo_load) > 0.0:
			if not walking and stage != "outbound":
				_lift_stage[unit.id] = "outbound"
				_lift_aim[unit.id] = landing
				out.append({"type":"defend_position","units":[unit.id],"target":"flank_landing","route":"north" if landing.y < pickup.y else "south"})
			elif stage == "outbound" and unit.position.distance_to(flight_aim) <= 8.0:
				if not unit.landed: out.append({"type":"land","units":[unit.id]})
				else:
					out.append({"type":"unload","units":[unit.id]})
					_lift_stage[unit.id] = "pickup"
		elif unit.position.distance_to(pickup) > 12.0:
			if unit.order.get("target","") != "pickup" or unit.order.get("status","") != "accepted":
				out.append({"type":"defend_position","units":[unit.id],"target":"pickup"})
		elif not unit.landed:
			out.append({"type":"land","units":[unit.id]})
		elif not walking:
			var riders: Array = observation.own.units.filter(func(u): return u.product == "infantry" and u.role == "lift" and not garrisoned.has(u.id) \
				and not wave.has(u.id) and not _boarding.has(u.id) and u.position.distance_to(pickup) <= HOME_RADIUS)
			var room: int = int(unit.capacity)
			for rider: Dictionary in riders:
				var members: int = ceili(12.0*rider.hp/rider.max_hp)
				if members > room: continue
				room -= members
				_boarding[rider.id] = unit.id
				out.append({"type":"board","units":[rider.id],"carrier":unit.id})
	for unit: Dictionary in observation.own.units:
		if unit.product == "infantry" and _lift_aim.values().any(func(at): return unit.position.distance_to(at) <= 40.0) and not unit.moving and unit.order.get("type","") != "attack_objective":
			out.append({"type":"attack_objective","units":[unit.id],"target":_objective(observation)})
	return out

func _raid_target(unit: Dictionary, observation: Dictionary, reach: float) -> String:
	var best := ""
	var score := -INF
	for report: Dictionary in observation.reports:
		if report.id not in observation.contacts or report.get("aircraft",false) or report.get("uav",false) or unit.position.distance_to(report.position) > reach: continue
		var value := 1.0
		if report.get("miner",false) or report.get("cargo_truck",false) or report.get("kind","") == "delivery_truck": value = 5.0
		elif report.get("artillery",false): value = 4.0
		elif report.get("product","") in ["abrams","bradley","bmp2"]: value = 3.0
		var candidate: float = value*1000.0-unit.position.distance_to(report.position)
		if candidate > score:
			score = candidate
			best = "contact:"+report.id
	return best

func _drones(observation: Dictionary, notes: Array) -> Array:
	var out := []
	for factory: Dictionary in observation.own.economy.get("uav_factories",[]):
		if not factory.operational: continue
		for role: String in ["isr","attack"]:
			var rate := mini(int(factory.capacity.small),3 if role == "isr" else 10)
			if int(factory.allocation[role].get("small",0)) != rate:
				out.append({"type":"allocate_uav","role":role,"allocation":{"small":rate}})
	var stocks: Dictionary = observation.own.economy.get("stockpiles",{}).duplicate()
	for unit: Dictionary in observation.own.units:
		if not unit.get("has_drone",false): continue
		var size: String = unit.get("drone_size","small")
		var reach := float(unit.get("drone_range",0.0))
		var fpv_reach := reach if reach > 0.0 else Orders.FPV_LAUNCH_RANGE
		var target := _raid_target(unit,observation,fpv_reach)
		var launched_isr := false
		if not unit.moving:
			for role: String in ["isr","fpv"]:
				var key := Data.uav_stock_key(size,"isr" if role == "isr" else "attack")
				if unit.drones.has(role) or stocks.get(key,0) < 1 or unit.get("uav_launch_errors",{}).get(role,"") != "": continue
				if role == "fpv" and target == "": continue
				stocks[key] -= 1
				out.append({"type":"launch_uav","units":[unit.id],"role":role,"size":size,"target":_objective(observation) if role == "isr" else target})
				if role == "isr": launched_isr = true
		if target == "" and unit.drones.is_empty() and not launched_isr and not unit.moving and unit.position.distance_to(Orders.resolve("launch_line",observation)) > fpv_reach:
			out.append({"type":"defend_position","units":[unit.id],"target":"launch_line","route":"north"})
	return out

func _support(observation: Dictionary, actions: Dictionary, out: Array) -> void:
	var busy := {}
	for order: Dictionary in out:
		for id: String in order.get("units",[]): busy[id] = true
	for gun: Dictionary in observation.own.units:
		if gun.role != "artillery" or busy.has(gun.id): continue
		var target: Vector2 = observation.objectives[0].position
		if gun.moving:
			# Recheck the escort while travelling: a dead or withdrawn screen cannot
			# leave an accepted artillery attack advancing on its own.
			if gun.order.get("type","") == "attack_objective" and not _screened(gun,target,observation.own.units):
				out.append({"type":"hold","units":[gun.id]})
			continue
		if gun.position.distance_to(target) > gun.fire_range*0.9 and not observation.reports.any(func(r): return r.id in observation.contacts and gun.position.distance_to(r.position) <= gun.fire_range):
			if _screened(gun,target,observation.own.units): out.append({"type":"attack_objective","units":[gun.id],"target":_objective(observation)})
			continue
		if gun.gun_action != "": continue
		if float(gun.gun_deployment) < 1.0:
			out.append({"type":"lay_guns","units":[gun.id],"automatic":false})
			continue
		if not gun.fire_mission.is_empty(): continue
		var wants_smoke: bool = personality.get("breach",false) and phase == "attacking" and observation.time >= _smoke_until
		var obj: String = _objective(observation)
		var can_smoke: bool = wants_smoke and actions.orders.any(func(e): return e.type == "fire_mission" and e.units.has(gun.id) and e.ammunition.has("smoke") and e.targets.has(obj))
		for entry: Dictionary in actions.orders:
			if entry.type != "fire_mission" or not entry.units.has(gun.id): continue
			var ammo: String = "smoke" if can_smoke else "HE"
			if not entry.ammunition.has(ammo) or entry.targets.is_empty(): continue
			var aim: String = obj if ammo == "smoke" else entry.targets[0]
			if not entry.targets.has(aim): continue
			out.append({"type":"fire_mission","units":[gun.id],"target":aim,"ammo":ammo,"quantity":1})
			if ammo == "smoke": _smoke_until = observation.time+25.0
			break

# Guns never lead: they move up only once a ground fighter is already ahead of where they would set up.
const SCREEN_REACH := 110.0 # Hard's main force stations 100 from the objective, which short-ranged mortars still follow.
func _screened(gun: Dictionary, at: Vector2, units: Array) -> bool:
	var line := maxf(float(gun.fire_range)*Orders.ARTILLERY_STANDOFF,SCREEN_REACH)
	var setup: Vector2 = at+at.direction_to(gun.position)*minf(gun.position.distance_to(at),float(gun.fire_range)*Orders.ARTILLERY_STANDOFF)
	for unit: Dictionary in units:
		if unit.role != "combat" or unit.get("aircraft",false) or unit.get("has_drone",false): continue
		if unit.get("product","") in ["breacher","s300"] or float(unit.get("hp",0.0)) <= float(unit.get("max_hp",1.0))*0.25: continue
		if unit.order.get("type","") == "withdraw": continue
		if unit.position.distance_to(at) <= line and unit.position.distance_to(setup) <= SCREEN_REACH: return true
	return false

const BREACH_ESCORT := 140.0 # A breaching vehicle goes in only once a ground fighter already stands this close to the obstacle.
func _breach(observation: Dictionary, out: Array) -> void:
	if phase != "attacking": return
	var targets: Array = observation.get("breaches",[]).filter(func(b): return b.objective == _objective(observation))
	if targets.is_empty(): return
	for unit: Dictionary in observation.own.units:
		if unit.product != "breacher" or unit.get("breaching",false): continue
		targets.sort_custom(func(a,b): return unit.position.distance_to(a.position) < unit.position.distance_to(b.position))
		var escorted: bool = observation.own.units.any(func(u): return u.role == "combat" and not u.get("aircraft",false) and not u.get("has_drone",false) and u.product != "breacher" and u.position.distance_to(targets[0].position) <= BREACH_ESCORT)
		if escorted: out.append({"type":"breach","units":[unit.id],"target":targets[0].id})

func export_tactics() -> Dictionary:
	return {"phase":phase,"scout":scout,"wave":wave.duplicate(),"initial":_initial_strength,"wave_strength":_wave_strength,"wave_target":_wave_target,
		"boarding":_boarding.duplicate(),"sent_home":_sent_home.duplicate(),"expander":_expander,"held":_held.duplicate(),
		"air_threat":_air_threat,"smoke_until":_smoke_until,"lift_stage":_lift_stage.duplicate(),"lift_aim":_lift_aim.duplicate(),"trade":personality.trade.duplicate()}

func restore_tactics(state: Dictionary) -> void:
	phase = state.phase
	scout = state.scout
	wave = state.wave.duplicate()
	_initial_strength = state.initial
	_wave_strength = state.wave_strength
	_wave_target = state.wave_target
	_boarding = state.boarding.duplicate()
	_sent_home = state.sent_home.duplicate()
	_expander = state.expander
	_held = state.held.duplicate()
	_air_threat = state.air_threat
	_smoke_until = state.smoke_until
	_lift_stage = state.lift_stage.duplicate()
	_lift_aim = state.lift_aim.duplicate()
	personality.trade = state.trade.duplicate()

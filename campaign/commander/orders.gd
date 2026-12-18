extends RefCounted

# Structured commander orders (planning/enemy-commander.md). The commander addresses
# its own formations by id and names its targets; this file lists what is legal now,
# validates an order, carries it out on the simulation and follows it until it
# completes or is interrupted.
#
# Movement orders: {"type", "units": [ids], "target": name}
# build_unit (slice 2): {"type":"build_unit", "product": id}; it queues one unit at the
# faction's building that makes it, paying its cost now.
# build_work (slice 2): {"type":"build_work", "units": [engineer ids], "work": "wall"|"bunker",
# "site": id}; the engineers build that work at a named defensive site, paying its cost
# when the site starts. Minefields are left out: a minefield hits the first red unit
# to enter it, so red cannot use one yet.
# trade (slice 2): {"type":"trade", "action": "negotiate"|"import", "supplier": id,
# "quantity": n}; the player's Diplomacy rules (meeting fee, price per unit, trucks
# from red's own map edge).
# aircraft and transports (same for both factions): {"type":"return_to_base"|"land","units":[aircraft ids]}; {"type":"board","units":[infantry ids],
# "carrier": id} walks companies to an APC (or a landed Chinook) and boards them; {"type":"unload","units":[carrier ids]} drops everyone.
# {"type":"paradrop","units":[loaded C-130 ids],"target":target name} flies there, drops every company by parachute and flies home.
# build_structure (red): {"type":"build_structure","units":[one Bulldozer id],"kind":building kind} places and pays for an offered building
# (observation economy.structures); {"rejoin": building id} sends a Bulldozer back to an unfinished one.
# trade also offers "negotiate_export" and {"action":"export","supplier":id,"quantity":n,"price":p} (the Embassy export rules).
# Economy policy (user, 2026-11-19: decisions the simulation supported but commanders could not make):
# {"type":"allocate_uav","role":"isr"|"attack","allocation":{"small":n,"medium":n,"large":n}}
# divides that role's manufacturing pool at the side's UAV Factory (whole UAVs per minute; small/10 + medium/3 + large/1 <= 1 at the
# default capacities; Medium needs factory level 2, Large level 3); {"type":"upgrade_uav_factory"} pays for the next level.
# Combat parameters (user, 2026-11-19), optional on movement orders (null keeps the default behaviour):
# "route": "north"|"centre"|"south" (scout/attack/defend) goes by a waypoint LANE_OFFSET beside the straight line;
# "priority": Forces.TARGET_PRIORITIES (attack/defend/hold) is which enemy in reach each unit shoots first;
# "stance": "assault"|"cautious" (attack/defend): cautious stops the whole order and holds once any of its units has an
# enemy in reach; "withdraw_at": 0-100 (attack/defend/hold/scout): a unit below that percent health leaves the order and
# withdraws home on its own (an "auto" withdraw order, reported as an event).
# Target names: an objective id ("enemy_base"), "home", "contact:<id>" for a dated
# report the faction holds, "site:<id>" for a named defensive site (defend_position
# at a bunker site puts an infantry company into the bunker), or "expansion:<id>" for an open neutral resource site
# (observation "expansions"; units standing there uncontested capture it).

const HardOil = preload("res://campaign/commander/hard_oil.gd")
const ConcealedRoute = preload("res://campaign/commander/concealed_route.gd")
const Data = preload("res://campaign/production_data.gd")
const Diplomacy = preload("res://campaign/diplomacy.gd")
const World = preload("res://shared/world.gd")
const Breaching = preload("res://campaign/breaching.gd")
const Production = preload("res://campaign/production.gd")
const Formations = preload("res://campaign/formations.gd")
const Research = preload("res://campaign/research.gd")
const DroneTech = preload("res://campaign/drone_tech.gd")

const TYPES := ["scout_area","attack_objective","defend_position","withdraw","hold","build_unit","build_work","trade","launch_uav","return_to_base","land","board","unload","build_structure",
	"subsidize_birthrate","allocate_uav","upgrade_uav_factory","upgrade_vehicle_factory","lay_guns","recover_guns","fire_mission","breach","build_pipeline","paradrop","flank",
	"select_research","equip_unit","attach_sniper","suppress","resupply","drone_drop","get_cover","prone","bound_advance"]
const MOVES := ["scout_area","attack_objective","defend_position","withdraw","hold"]
const POSITION_TYPES := ["scout_area","attack_objective","defend_position"]
const UNAVAILABLE := {} # Order types the faction cannot use at all.
const RED_WORKS := ["wall","bunker","trench"]
const BUILDER_ROLES := ["engineer","builder"] # Engineers and Bulldozers build works.
const ARRIVED := 8.0 # Map units: a unit this close to its order's point has arrived.
const ARTILLERY_STANDOFF := 0.8 # Artillery sent at a target stops this share of its range short.
const ROUTES := ["north","centre","south","woods","ridge_cover"]
const RIDGE_OBJECTIVE := "capture:ridge_center"
const STANCES := ["assault","cautious"]
const PRIORITIES := ["nearest","weakest","armor","infantry","buildings","artillery"] # Forces.TARGET_PRIORITIES
const LANE_OFFSET := 110.0 # Map units a flank route's waypoint sits beside the straight line.
const LANE_MIN := 150.0 # Shorter moves ignore the route.
const CAUTIOUS_REACH := 1.2 # A cautious order stops when an enemy is within this share of a unit's fire range.
const FPV_LAUNCH_RANGE := 270.0 # Same launch-target limit for offers and validation.

var outposts_for_oil := {}
var next_id := 1
var faction := "red"

func _roster(forces) -> Dictionary:
	return forces._enemies if faction == "red" else forces._units

var orders := {} # order id -> {"id","type","units","target","point","status","issued","ended","reason"}
var assigned := {} # unit id -> order id
var events: Array[Dictionary] = [] # {"order","status","reason","time"} since the last drain
var queued := {} # building id -> [order ids], in its production queue's order

static func _movable(observation: Dictionary) -> Array:
	return observation.own.units.filter(func(u): return u.role != "truck").map(func(u): return u.id)

# The legal orders now: eligible units, valid targets, costs and constraints.
static func available(observation: Dictionary, forces = null, include_suppress := true) -> Dictionary:
	var units := _movable(observation)
	var targets: Array = observation.objectives.map(func(o): return o.id)+["launch_line"] \
		+observation.get("expansions",[]).filter(func(x): return x.open).map(func(x): return "expansion:"+x.id)
	targets.append_array(observation.get("waypoints",{}).keys())
	for outpost: Dictionary in observation.get("outposts",[]):
		if not targets.has(outpost.id): targets.append(outpost.id)
	var contacts: Array = observation.reports.map(func(r): return "contact:"+r.id)
	var visible_at := {} # Attack-launch targets: each visible contact resolved once, not once per operator.
	for t: String in contacts:
		if observation.contacts.has(t.trim_prefix("contact:")): visible_at[t] = resolve(t,observation)
	var legal := []
	var flank_candidates: Array = observation.own.units.filter(func(u): return u.role in ["combat","artillery"] and not u.get("aircraft",false) and u.get("drone_role","") == "")
	var flank_units: Array = flank_candidates.map(func(u): return u.id)
	var flank_roles: Array = []
	for unit: Dictionary in flank_candidates:
		flank_roles.append(Formations.role_of({"kind":unit.kind,"variant":unit.get("product",""),
			"has_drone":unit.get("has_drone",false),"drone_role":unit.get("drone_role",""),
			"artillery":{} if unit.get("role","") == "artillery" else null}))
	var flank_targets: Array = observation.reports.filter(func(r): return r.id in observation.contacts and r.get("type","") == "unit" and not r.get("aircraft",false) and not r.get("uav",false) and r.get("kind","") not in ["small_drone","medium_drone","large_drone"]).map(func(r): return "contact:"+r.id)
	if flank_units.size() >= 2 and Formations.flank_halves(flank_roles).count(true) > 0 and not flank_targets.is_empty():
		legal.append({"type":"flank","units":flank_units,"targets":flank_targets,"sides":["left","right"],"cost":{},
			"constraints":"Visible ground-unit contact only; select at least two eligible ground combat units. The force automatically splits into pinning and flanking elements."})
	var sites: Array = observation.own.get("sites",[])
	var site_targets: Array = sites.map(func(s): return "site:"+s.id)
	var breachers: Array = observation.own.units.filter(func(u): return u.get("product","") == "breacher").map(func(u): return u.id)
	if not breachers.is_empty() and not observation.get("breaches",[]).is_empty():
		legal.append({"type":"breach","units":breachers,"targets":observation.breaches.map(func(b): return b.id),"cost":{},"constraints":"One Breaching Vehicle opens a lane through a named trench or minefield"})
	if not units.is_empty():
		legal.append({"type":"scout_area","units":units,"targets":targets+contacts,"cost":{},"constraints":"Moves without firing"})
		legal.append({"type":"attack_objective","units":units,"targets":targets+contacts,"cost":{},"constraints":"Moves and fires at enemies in reach; artillery stops in range, prioritizes a named contact if currently observed, otherwise fires at the nearest eligible enemy; HE permits friendly fire"})
		legal.append({"type":"defend_position","units":units,"targets":targets+contacts+["home"]+site_targets,"cost":{},"constraints":"Moves there firing at enemies in reach, then holds; infantry at a built bunker site occupies it (one company)"})
		legal.append({"type":"withdraw","units":units,"targets":["home"],"cost":{},"constraints":"Returns home without firing"})
		legal.append({"type":"hold","units":units,"targets":[],"cost":{},"constraints":"Stops and fires at anything in reach"})
	var radar: Array = observation.get("radar_fire",[]).map(func(r): return r.id)
	if include_suppress:
		var shooters: Array = observation.own.units.filter(func(u): return u.role == "combat" and not u.get("aircraft",false) and u.get("drone_role","") == "")
		var by_shooters := {} # unit list -> targets, so identical offers share one entry
		for target: String in contacts+radar:
			var point: Variant = resolve(target,observation)
			var reaching: Array = shooters.filter(func(u):
				return forces.suppress_error(u.id,point) == "" if forces != null else u.position.distance_to(point) <= float(u.get("fire_range",0.0))
			).map(func(u): return u.id)
			if not reaching.is_empty():
				if not by_shooters.has(reaching): by_shooters[reaching] = []
				by_shooters[reaching].append(target)
		for reaching: Array in by_shooters:
			legal.append({"type":"suppress","units":reaching,"targets":by_shooters[reaching],"cost":{},
				"constraints":"Stop and pour area fire on the reported position to pin whoever is there; needs line of fire; a new move or hold order ends it"})
	var under_threat: bool = not observation.reports.is_empty() or not radar.is_empty() or observation.own.units.any(func(u): return float(u.get("suppression",0.0)) > 0.0 or u.get("prone",false))
	if under_threat:
		var foot_combat: Array = observation.own.units.filter(func(u): return u.kind == "rifle" and u.get("drone_role","") == "" and not u.get("aircraft",false) and not u.get("descending",false)).map(func(u): return u.id)
		if not foot_combat.is_empty():
			legal.append({"type":"get_cover","units":foot_combat,"cost":{},"constraints":"Infantry seek the best cover within 25 m (Bunker > Trench/Building/Wall/Dug-in > Woods > High Ground > Behind Armored Vehicle), or drop prone if none"})
			legal.append({"type":"prone","units":foot_combat,"down":[true,false],"cost":{},"constraints":"Infantry drop prone (1.5 s, +15% cover, 20% harder to spot, stationary) or stand up (1.5 s)"})
		var bounders: Array = observation.own.units.filter(func(u): return u.role == "combat" and u.kind == "rifle" and not u.get("aircraft",false) and u.get("drone_role","") == "" and u.get("drones",{}).is_empty()).map(func(u): return u.id)
		if not bounders.is_empty() and not (targets+contacts).is_empty():
			legal.append({"type":"bound_advance","units":bounders,"targets":targets+contacts,"cost":{},"constraints":"Infantry only. Alternating bounding overwatch to the target: one half fires from cover while the other bounds forward, then swap"})
	var dry: Array = observation.own.units.filter(func(u): return u.get("resupply",false)).map(func(u): return u.id)
	if not dry.is_empty():
		legal.append({"type":"resupply","units":dry,"cost":{"advanced_munitions":1},"constraints":"One squad per order: refills grenades and missiles beside a Barracks or Logistics Center"})
	for unit: Dictionary in observation.own.units:
		if not unit.get("drops",[]).is_empty():
			legal.append({"type":"drone_drop","units":[unit.id],"items":unit.drops,
				"constraints":"jammer: hovers 30 s here and shoots down enemy small drones (uses 1 small ISR); marsupial: releases 2 attack drones here (uses 2)"})
		if unit.get("carried_launch",false):
			for role: String in ["isr","fpv"]:
				var allowed: Array = targets+contacts if role == "isr" else contacts.filter(func(t): return visible_at.has(t) and unit.position.distance_to(visible_at[t]) <= FPV_LAUNCH_RANGE)
				if not allowed.is_empty():
					legal.append({"type":"launch_uav","units":[unit.id],"roles":[role],"sizes":["small"],"targets":allowed,"constraints":"Launched by Drone Infantry aboard this hovering helicopter"})
	var aircraft: Array = observation.own.units.filter(func(u): return u.get("aircraft",false)).map(func(u): return u.id)
	var guns: Array = observation.own.units.filter(func(u): return u.role == "artillery").map(func(u): return u.id)
	var ready_guns: Array = observation.own.units.filter(func(u): return u.role == "artillery" and not u.get("moving",false) and float(u.get("gun_deployment",0.0)) >= 1.0 and u.get("gun_action","") == "" and float(u.get("reload_s",0.0)) <= 0.000001)
	if not guns.is_empty():
		var resolved := {} # target -> point, shared by every battery and ammunition
		for gun: Dictionary in ready_guns:
			for ammo: String in ["HE","smoke"]:
				var in_range := []
				for target: String in (contacts+radar if ammo == "HE" else contacts+radar+targets+["home"]+site_targets):
					if not resolved.has(target): resolved[target] = resolve(target,observation)
					var point: Variant = resolved[target]
					if point == null or gun.position.distance_to(point) > float(gun.get("fire_range",0.0)): continue
					in_range.append(target)
				if not in_range.is_empty():
					legal.append({"type":"fire_mission","units":[gun.id],"targets":in_range,
						"ammunition":[ammo],"salvos_min":1,"salvos_max":10,
						"constraints":"Use this entry's battery, ammunition and target together. Ready and in range at request time; HE uses known reports or radar firing positions. HE scatters and can hit friendly units; friendly proximity does not block firing. Readiness is checked again at each salvo."})
		legal.append({"type":"lay_guns","units":guns,"targets":[],"cost":{},"constraints":"Explicitly deploys stopped guns before firing; stopping alone never deploys"})
		legal.append({"type":"recover_guns","units":guns,"targets":[],"cost":{},"constraints":"Packs artillery for travel; moving also recovers guns before departure"})
	if not aircraft.is_empty():
		legal.append({"type":"return_to_base","units":aircraft,"targets":[],"cost":{},"constraints":"Flies to the nearest operational Helo/Air Factory pad, lands, repairs and rearms; any move order takes off"})
	var helicopters: Array = observation.own.units.filter(func(u): return u.get("helicopter",false)).map(func(u): return u.id)
	if not helicopters.is_empty():
		legal.append({"type":"land","units":helicopters,"targets":[],"cost":{},"constraints":"Sets a helicopter down where it is (needed to load or unload); only a factory pad repairs and rearms"})
	var carriers: Array = observation.own.units.filter(func(u): return int(u.get("capacity",0)) > 0)
	if not carriers.is_empty():
		var boardable: Array = carriers.filter(func(u): return not u.get("carrying_goods",false) and float(u.get("cargo_load",0)) < int(u.capacity) and (not u.get("aircraft",false) or u.get("landed",false)))
		var riders: Array = observation.own.units.filter(func(u): return (u.kind == "rifle" or str(u.get("product","")).begins_with("mortar_") or u.get("airlift",false)) and u.get("drones",{}).is_empty()).map(func(u): return u.id)
		if not riders.is_empty() and not boardable.is_empty():
			legal.append({"type":"board","units":riders,"carriers":boardable.map(func(u): return u.id),"cost":{},"constraints":"Infantry walk to the carrier and board while capacity lasts; a Chinook must be landed; trucks carrying goods cannot board infantry; a vehicle formation fills an empty Chinook on its own"})
		legal.append({"type":"unload","units":carriers.filter(func(u): return float(u.get("cargo_load",0)) > 0.0).map(func(u): return u.id),"cost":{},"constraints":"Drops every rider beside the carrier. Helicopters must be landed, except infantry with Raider Training may leave a hovering one (woodland needs Fast-Rope)"})
	var droppers: Array = observation.own.units.filter(func(u): return u.get("paradrop",false) and float(u.get("cargo_load",0)) > 0.0).map(func(u): return u.id)
	if not droppers.is_empty():
		legal.append({"type":"paradrop","units":droppers,"targets":targets+contacts+["home"]+site_targets,"cost":{},
			"constraints":"A loaded C-130 flies to the target, every company aboard jumps there spread along its track, then it flies home. Paratroopers spend %ds under canopy unable to move or fire, can be hit and are visible to the enemy" % int(Data.SETTINGS.get("paradrop_descent_seconds",15.0))})
	var unavailable := []
	for unit: Dictionary in observation.own.units:
		if unit.get("has_drone",false) or unit.get("can_launch",false):
			var size: String = unit.get("drone_size","small")
			var base_reach: float = float(unit.get("drone_range",FPV_LAUNCH_RANGE))
			if base_reach <= 0.0: base_reach = FPV_LAUNCH_RANGE
			for role: String in ["isr","fpv"]+(["fiber"] if unit.get("uav_launch_errors",{}).has("fiber") else []):
				var error: String = unit.get("uav_launch_errors",{}).get(role,"")
				if error != "":
					unavailable.append({"type":"launch_uav","units":[unit.id],"role":role,"size":size,"reason":error})
					continue
				var allowed: Array = targets+contacts
				if role != "isr":
					var reach: float = base_reach*(DroneTech.FIBER_RANGE if role == "fiber" else 1.0)
					allowed = contacts.filter(func(t): return visible_at.has(t) and unit.position.distance_to(visible_at[t]) <= reach)
				if not allowed.is_empty():
					legal.append({"type":"launch_uav","units":[unit.id],"roles":[role],"sizes":[size],
						"targets":allowed,"constraints":"Use this entry's operator, role, size and target together. ISR waypoints are clamped to flight range; attack targets are current and within launch range."})
	for type: String in UNAVAILABLE:
		unavailable.append({"type":type,"reason":UNAVAILABLE[type]})
	var economy: Dictionary = observation.own.economy
	var catalogue: Array = economy.get("catalogue",[])
	if catalogue.is_empty():
		unavailable.append({"type":"build_unit","reason":"No economy"})
	else:
		var products := []
		for item: Dictionary in catalogue:
			if item.error == "":
				products.append({"product":item.product,"building":item.building,"cost":{"gold":item.cost},"seconds":item.seconds,
					"personnel":int(Data.PRODUCTS[item.product].get("personnel",0)),"materials":item.get("materials",{})})
			else:
				unavailable.append({"type":"build_unit","product":item.product,"reason":item.error})
		if not products.is_empty():
			var queue_slots := {}
			for building: Dictionary in economy.get("buildings",[]):
				if float(building.get("build_remaining",0)) > 0.0 or float(building.get("hp",0)) <= 0.0: continue
				queue_slots[building.kind] = int(queue_slots.get(building.kind,0))+maxi(0,Data.MAX_QUEUE-building.queue.size())
			if economy.has("production_limits"):
				queue_slots.clear()
				for producer: Dictionary in economy.production_limits:
					if producer.get("operational",true): queue_slots[producer.kind] = int(queue_slots.get(producer.kind,0))+int(producer.slots)
			legal.append({"type":"build_unit","products":products,"queue_slots":queue_slots,"constraints":"One unit per order; paid when queued; up to 5 per building queue. queue_slots is shared by all products from that building kind; subtract earlier orders in this response."})
	# Engineer works at named sites.
	var engineers: Array = observation.own.units.filter(func(u): return u.role in BUILDER_ROLES).map(func(u): return u.id)
	if sites.is_empty():
		unavailable.append({"type":"build_work","reason":"No defensive sites"})
	elif engineers.is_empty():
		unavailable.append({"type":"build_work","reason":"No engineers"})
	else:
		var open := []
		for site: Dictionary in sites:
			if site.state == "built":
				continue
			var works: Array = site.works.filter(func(w): return RED_WORKS.has(w) and (site.state == "empty" or site.work == w))
			open.append({"site":site.id,"works":works,"cost":works.map(func(w): return {"work":w,"gold":0.0 if site.state == "under_way" else work_cost(w),"seconds":Production.work_seconds(w)})})
		if open.is_empty():
			unavailable.append({"type":"build_work","reason":"Every site is built"})
		else:
			legal.append({"type":"build_work","units":engineers,"sites":open,"constraints":"Paid when the site starts; builds only while an engineer stands at the site"})
	# Buildings the observation offers; each offer repeats its factual makes/unlocks/effect (interface v7).
	var structures: Array = economy.get("structures",[])
	var buildable := structures.filter(func(s): return s.error == "")
	for blocked: Dictionary in structures.filter(func(s): return s.error != ""):
		unavailable.append({"type":"build_structure","kind":blocked.kind,"reason":blocked.error})
	if not buildable.is_empty():
		legal.append({"type":"build_structure","structures":buildable.map(func(s): return _structure_offer(s)),
			"targets":[],"units":observation.own.units.filter(func(u): return u.role == "builder").map(func(u): return u.id),"constraints":"Paid when placed; one Bulldozer in \"units\" walks to the site and builds while it stands there"})
	var pipes: Array = economy.get("hard_oil",{}).get("pipes",[])
	if not pipes.is_empty():
		legal.append({"type":"build_pipeline","units":observation.own.units.filter(func(u): return u.role == "builder").map(func(u): return u.id),"sites":pipes})
	# Trade.
	var trade: Dictionary = economy.get("trade",{})
	if trade.is_empty():
		unavailable.append({"type":"trade","reason":"No economy"})
	elif not trade.embassy:
		unavailable.append({"type":"trade","reason":"Needs an Embassy"})
	else:
		var deals := []
		for supplier: Dictionary in trade.suppliers:
			if supplier.agreed:
				if supplier.supplier == "uas":
					var level := 0
					for factory: Dictionary in economy.get("uav_factories",[]):
						if factory.operational: level = maxi(level,int(factory.level))
					for product: String in Diplomacy.UAS_IMPORT_PRICES:
						var required := 3 if product.begins_with("uas_large_") else (2 if product.begins_with("uas_medium_") else 1)
						if level >= required:
							deals.append({"action":"import","supplier":"uas","product":product,"cost":{"gold_per_unit":Diplomacy.UAS_IMPORT_PRICES[product]},
								"minimum_order":Diplomacy.MIN_ORDER,"order_multiple":Diplomacy.UAS_IMPORT_GROUP})
				else:
					deals.append({"action":"import","supplier":supplier.supplier,"cost":{"gold_per_unit":supplier.unit_price},"resource":supplier.resource})
			else:
				deals.append({"action":"negotiate","supplier":supplier.supplier,"cost":{"gold":supplier.meeting_fee},"resource":supplier.resource})
			if supplier.get("export_prices",[]).is_empty():
				continue
			if supplier.get("export_agreed",false):
				deals.append({"action":"export","supplier":supplier.supplier,"prices":supplier.export_prices,"free_stock":supplier.get("free_stock",0),"resource":supplier.resource})
				deals.append({"action":"cancel_export","supplier":supplier.supplier,"cost":{},"resource":supplier.resource})
			else:
				deals.append({"action":"negotiate_export","supplier":supplier.supplier,"cost":{"gold":float(supplier.get("export_fee",0.0))},"resource":supplier.resource})
		legal.append({"type":"trade","actions":deals,"constraints":"Import needs an agreement and a delivery truck; paid cargo is lost if blue destroys the truck"})
	# Economy policy: Subsidize Birthrate and UAV manufacturing.
	var research: Dictionary = economy.get("research",{})
	if not research.is_empty():
		if research.get("operational",false):
			var open_projects: Array = research.get("projects",[]).filter(func(p): return p.error == "")
			if not open_projects.is_empty():
				legal.append({"type":"select_research","projects":open_projects})
		var equip_offers: Array = research.get("equipment",[])
		if not equip_offers.is_empty():
			legal.append({"type":"equip_unit","offers":equip_offers})
		var free_snipers: Array = research.get("free_snipers",[])
		if not free_snipers.is_empty():
			legal.append({"type":"attach_sniper","units":free_snipers})
	var population: Dictionary = economy.get("population",{})
	if not population.is_empty():
		var sub_err: String = population.get("subsidize_error","")
		if sub_err == "":
			legal.append({"type":"subsidize_birthrate","cost":{"gold":float(population.get("subsidize_cost",200.0))},"seconds":float(population.get("subsidize_seconds",180.0)),
				"constraints":"Doubles population growth (+40/min total, +20/min working-age) for 3 minutes"})
		else:
			unavailable.append({"type":"subsidize_birthrate","reason":sub_err})
	for factory: Dictionary in economy.get("uav_factories",[]):
		if not factory.operational:
			unavailable.append({"type":"allocate_uav","reason":"UAV Factory under construction"})
			continue
		var sizes_by_role := {"isr":factory.sizes.duplicate(),"attack":factory.sizes.duplicate()}
		if factory.get("small_isr_locked",false): sizes_by_role.isr.erase("small")
		legal.append({"type":"allocate_uav","factory":factory.id,"roles":Data.UAV_ROLES.duplicate(),"sizes":factory.sizes.duplicate(),"sizes_by_role":sizes_by_role,
			"capacity_per_minute":factory.capacity.duplicate(),"current":factory.allocation.duplicate(true),
			"constraints":"Whole UAVs per minute for one role pool; use only sizes_by_role[role], set other sizes to zero; the sum of rate/capacity over sizes is at most 1. Small ISR needs the UAS Supplier agreement"})
		if factory.upgrade_error == "":
			legal.append({"type":"upgrade_uav_factory","factory":factory.id,"cost":{"gold":factory.upgrade_cost},"seconds":factory.upgrade_seconds,
				"constraints":"Level %d -> %d unlocks %s UAVs" % [factory.level,factory.level+1,Data.UAV_SIZES[mini(factory.level,2)]]})
		else:
			unavailable.append({"type":"upgrade_uav_factory","reason":factory.upgrade_error})
	for factory: Dictionary in economy.get("vehicle_factories",[]):
		if factory.upgrade_error == "":
			legal.append({"type":"upgrade_vehicle_factory","factory":factory.id,"cost":{"gold":factory.upgrade_cost},"seconds":factory.upgrade_seconds,
				"materials":factory.materials,"constraints":"Vehicle Factory Level %d -> %d" % [factory.level,factory.level+1]})
		else:
			unavailable.append({"type":"upgrade_vehicle_factory","reason":factory.upgrade_error})
	if economy.has("catalogue") and economy.get("uav_factories",[]).is_empty():
		unavailable.append({"type":"allocate_uav","reason":"No UAV Factory"})
	return {"orders":legal,"unavailable":unavailable,"position_targets":{
		"types":POSITION_TYPES,"format":"point:x,y","bounds":position_bounds(observation),
		"constraints":"Map units; minimum edges included, maximum edges excluded. Exact destination for each unit; unreachable orders are rejected without replacing ongoing orders. Attack-move may stop to fight."}}

# How many distinct choices the legal orders offer (user, 2026-11-19: measure how many choices each decision had).
# A choice is one distinct (order type, parameter) pair; which units carry out a move is not counted (that would be
# combinatorial). Moves: one per target (withdraw and hold one); build_unit/build_structure: one per product/kind;
# build_work: one per site and work; trade: one per deal; launch_uav: one per role per operator; aircraft/transport: one
# per unit or carrier; flank: one per visible target/side; allocate_uav: every other whole-number allocation that fits
# each role pool; upgrade_uav_factory: one. "non_move" leaves out the five movement orders.
static func option_count(actions: Dictionary) -> Dictionary:
	var by_type := {}
	for entry: Dictionary in actions.orders:
		var n := 0
		match entry.type:
			"scout_area","attack_objective","defend_position":
				n = entry.targets.size()
			"withdraw","hold","upgrade_uav_factory","upgrade_vehicle_factory","subsidize_birthrate":
				n = 1
			"build_unit":
				n = entry.products.size()
			"build_structure":
				n = entry.structures.size()
			"build_pipeline":
				n = entry.sites.size()
			"build_work":
				for site: Dictionary in entry.sites:
					n += site.works.size()
			"trade":
				n = entry.actions.size()
			"launch_uav":
				n = entry.roles.size()
			"select_research":
				n = entry.projects.size()
			"equip_unit":
				for offer: Dictionary in entry.offers:
					n += offer.items.size()
			"attach_sniper","resupply":
				n = entry.units.size()
			"suppress":
				n = entry.targets.size()
			"drone_drop":
				n = entry.items.size()
			"board":
				n = entry.carriers.size()
			"return_to_base","land","unload","lay_guns","recover_guns","get_cover":
				n = entry.units.size()
			"prone":
				n = entry.units.size()*entry.get("down",[true,false]).size()
			"bound_advance":
				n = entry.targets.size()
			"paradrop":
				n = entry.units.size()*entry.targets.size()
			"flank":
				n = entry.targets.size()*entry.sides.size()
			"fire_mission":
				n = entry.units.size()*entry.targets.size()*entry.ammunition.size()
			"breach":
				n = entry.targets.size()
			"allocate_uav":
				for role: String in entry.roles:
					n += allocations(entry.get("sizes_by_role",{}).get(role,entry.sizes),entry.capacity_per_minute)-1
		by_type[entry.type] = int(by_type.get(entry.type,0))+n
	if by_type.has("attack_objective") or by_type.has("defend_position"):
		# Combat parameters, counted additively (not multiplied into every target): 2 other routes, 5 other priorities,
		# 1 other stance and 10 withdraw thresholds.
		by_type["combat_parameters"] = (ROUTES.size()-1)+(PRIORITIES.size()-1)+(STANCES.size()-1)+10
	var total := 0
	var non_move := 0
	for type: String in by_type:
		total += by_type[type]
		if not MOVES.has(type):
			non_move += by_type[type] if type != "combat_parameters" else 0
	# Coordinates are continuous; the finite totals above count only named targets and discrete parameters.
	return {"total":total,"non_move":non_move,"by_type":by_type,
		"continuous_target_types":POSITION_TYPES.filter(func(t): return by_type.has(t)) if actions.has("position_targets") else []}

# The number of whole-number allocations {size: UAVs/minute} that fit one role pool's capacity.
static func allocations(sizes: Array, capacity: Dictionary) -> int:
	var cap := {}
	for size: String in Data.UAV_SIZES:
		cap[size] = int(capacity.get(size,0)) if sizes.has(size) else 0
	var count := 0
	for l in cap.large+1:
		for m in cap.medium+1:
			for s in cap.small+1:
				var used := 0.0
				for pair: Array in [["small",s],["medium",m],["large",l]]:
					if cap[pair[0]] > 0:
						used += float(pair[1])/float(cap[pair[0]])
				if used <= 1.000001:
					count += 1
	return count

static func site_of(id: String, observation: Dictionary) -> Dictionary:
	for site: Dictionary in observation.own.get("sites",[]):
		if site.id == id:
			return site
	return {}

static func position_bounds(observation: Dictionary) -> Array:
	return observation.get("map_bounds",[World.BOUNDS.position.x,World.BOUNDS.position.y,World.BOUNDS.size.x,World.BOUNDS.size.y])

# Coordinate targets reuse the string slot so every backend keeps the same compact schema.
static func position_target(target: String, observation: Dictionary) -> Variant:
	if not target.begins_with("point:"): return null
	var parts := target.substr(6).split(",",true)
	if parts.size() != 2 or not parts[0].is_valid_float() or not parts[1].is_valid_float(): return null
	var point := Vector2(float(parts[0]),float(parts[1]))
	var bounds := position_bounds(observation)
	return point if point.is_finite() and Rect2(bounds[0],bounds[1],bounds[2],bounds[3]).has_point(point) else null

# The point a target name or coordinate stands for, or null.
static func resolve(target: String, observation: Dictionary) -> Variant:
	if target.begins_with("point:"): return position_target(target,observation)
	if observation.get("waypoints",{}).has(target): return observation.waypoints[target]
	for breach: Dictionary in observation.get("breaches",[]):
		if breach.id == target: return breach.position
	if target == "home":
		return observation.home
	if target == "launch_line":
		var base: Vector2 = observation.objectives[0].position
		return base+base.direction_to(observation.home)*220.0
	for outpost: Dictionary in observation.get("outposts",[]):
		if outpost.id == target: return outpost.position
	for objective: Dictionary in observation.objectives:
		if objective.id == target:
			return objective.position
	if target.begins_with("contact:"):
		var id := target.substr(8)
		for report: Dictionary in observation.reports:
			if report.id == id:
				return report.position
	if target.begins_with("radar:"):
		for report: Dictionary in observation.get("radar_fire",[]):
			if report.id == target:
				return report.position
	if target.begins_with("site:"):
		var site := site_of(target.substr(5),observation)
		if not site.is_empty():
			return site.position
	if target.begins_with("hold:"): # Fronts: an outpost the side holds (observation.holds).
		for hold: Dictionary in observation.get("holds",[]):
			if hold.id == target:
				return hold.position
	if target.begins_with("expansion:"):
		for expansion: Dictionary in observation.get("expansions",[]):
			if expansion.id == target.substr(10) and expansion.open:
				return expansion.position
	return null

# Empty string when the order is legal against `observation`, otherwise why not.
static func validate(order: Dictionary, observation: Dictionary) -> String:
	if not order.get("type","") is String:
		return "Order type must be a string"
	var type: String = order.get("type","")
	if UNAVAILABLE.has(type):
		return UNAVAILABLE[type]
	if not TYPES.has(type):
		return "Unknown order type %s" % type
	if order.get("target") is String and order.target.begins_with("point:"):
		if type not in POSITION_TYPES+["bound_advance"]: return "Coordinate targets support scout_area, attack_objective, defend_position and bound_advance only"
		if position_target(order.target,observation) == null: return "Use point:x,y with two finite coordinates inside map bounds"
	if type == "breach":
		var given: Variant = order.get("units",[])
		if not given is Array or given.size() != 1: return "Breach needs one Breaching Vehicle"
		if not observation.own.units.any(func(u): return u.id == given[0] and u.get("product","") == "breacher"): return "Select your Breaching Vehicle"
		return "" if observation.get("breaches",[]).any(func(b): return b.id == order.get("target","")) else "Unknown breach target"
	if type == "fire_mission":
		var guns: Variant = order.get("units",[])
		if not guns is Array or guns.is_empty(): return "Select artillery units"
		if guns.any(func(g): return guns.count(g) > 1): return "Choose each battery only once"
		var known: Array = observation.own.units.filter(func(u): return u.get("role","") == "artillery").map(func(u): return u.id)
		for gun in guns:
			if gun not in known: return "Select only your artillery"
		if order.get("ammo","") not in ["HE","smoke"]: return "Ammunition is HE or smoke"
		var count: Variant = order.get("quantity",1)
		if typeof(count) not in [TYPE_INT,TYPE_FLOAT] or not is_finite(float(count)) or float(count) != floorf(float(count)) or count < 1 or count > 10:
			return "Choose 1 to 10 salvos per battery"
		var target: String = order.get("target","")
		if order.ammo == "HE" and not target.begins_with("contact:") and not target.begins_with("radar:"): return "HE needs a known contact or radar report"
		return "" if resolve(target,observation) != null else "Unknown fire mission target"
	if type == "flank":
		var given: Variant = order.get("units",[])
		if not given is Array or given.size() < 2: return "Flank needs at least two ground combat units"
		var unique := {}
		for unit_id in given:
			if not unit_id is String: return "units is a list of unit ids"
			if unique.has(unit_id): return "Choose each flank unit only once"
			unique[unit_id] = true
		if order.get("side","") not in ["left","right"]: return "side is left or right"
		var target_value: Variant = order.get("target","")
		if not target_value is String or not target_value.begins_with("contact:") or not observation.contacts.has(target_value.substr(8)):
			return "Flank needs a currently visible enemy ground-unit contact"
		var target: String = target_value
		var report: Dictionary = {}
		for candidate: Dictionary in observation.reports:
			if candidate.id == target.substr(8): report = candidate
		if report.is_empty() or report.get("type","") != "unit" or report.get("aircraft",false) or report.get("uav",false) \
				or report.get("kind","") in ["small_drone","medium_drone","large_drone"]:
			return "Flank needs a currently visible enemy ground-unit contact"
		var known: Dictionary = {}
		for unit: Dictionary in observation.own.units:
			known[unit.id] = unit
		var selected: Array = []
		for unit_id in given:
			var unit: Dictionary = known.get(unit_id,{})
			if unit.is_empty() or unit.get("role","") not in ["combat","artillery"] or unit.get("aircraft",false) or unit.get("drone_role","") != "":
				return "Select only your ground combat units"
			selected.append(unit)
		var roles: Array = selected.map(func(u): return Formations.role_of({"kind":u.kind,"variant":u.get("product",""),
			"has_drone":u.get("has_drone",false),"drone_role":u.get("drone_role",""),
			"artillery":{} if u.get("role","") == "artillery" else null}))
		if Formations.flank_halves(roles).count(true) == 0:
			return "Flank group has no eligible flankers"
		return ""
	if type == "build_unit":
		for item: Dictionary in observation.own.economy.get("catalogue",[]):
			if item.product == order.get("product",""):
				return item.error
		return "Cannot build %s" % order.get("product","")
	if type == "build_pipeline":
		var given: Variant = order.get("units",[])
		if not given is Array or given.size() != 1: return "build_pipeline needs one Bulldozer"
		if not observation.own.units.any(func(u): return u.id == given[0] and u.role == "builder"): return "A Bulldozer must build pipeline"
		return "" if observation.own.economy.get("hard_oil",{}).get("pipes",[]).any(func(p): return p.id == order.get("site","")) else "Unknown or stale pipeline site"
	if type == "build_structure":
		var given: Array = order.get("units",[]) if order.get("units",[]) is Array else []
		if given.size() != 1:
			return "build_structure needs exactly one Bulldozer in units"
		var builders: Array = observation.own.units.filter(func(u): return u.id == given[0] and u.role == "builder")
		if builders.is_empty():
			return "A Bulldozer must build it"
		if order.get("rejoin","") != "":
			var open: Array = observation.own.economy.buildings.filter(func(b): return b.id == order.rejoin and b.build_remaining > 0.0)
			return "" if not open.is_empty() else "%s is not under construction" % order.rejoin
		for item: Dictionary in observation.own.economy.get("structures",[]):
			if item.kind == order.get("kind",""):
				var site: Variant = order.get("site")
				if site != null and site != "" and not item.has("sites"):
					return "%s takes no site" % item.kind
				if site != null and site != "" and not item.sites.any(func(s): return s.id == site):
					return "%s is not an offered %s site" % [site,item.kind]
				return item.error
		return "Cannot build %s" % order.get("kind","")
	if type == "select_research":
		var res: Dictionary = observation.own.economy.get("research",{})
		if res.is_empty() or not res.get("operational",false):
			return "Needs an operational Research Facility"
		var project: String = str(order.get("project",""))
		if project == "":
			return ""
		for p: Dictionary in res.get("projects",[]):
			if p.id == project:
				return p.error
		return "Unknown technology %s" % project
	if type == "equip_unit":
		var given: Array = order.get("units",[]) if order.get("units",[]) is Array else []
		if given.size() != 1:
			return "equip_unit needs exactly one unit"
		var item: String = str(order.get("item",""))
		if not Research.ITEMS.has(item):
			return "Unknown equipment %s" % item
		for offer: Dictionary in observation.own.economy.get("research",{}).get("equipment",[]):
			if offer.unit == given[0] and offer.items.any(func(e): return e.item == item):
				return ""
		return "Cannot equip %s on %s" % [item,given[0]]
	if type == "attach_sniper":
		var given: Array = order.get("units",[]) if order.get("units",[]) is Array else []
		if given.size() != 1:
			return "attach_sniper needs exactly one sniper team"
		if given[0] in observation.own.economy.get("research",{}).get("free_snipers",[]):
			return ""
		return "%s is not an unattached sniper team" % given[0]
	if type == "subsidize_birthrate":
		var pop: Dictionary = observation.own.economy.get("population",{})
		if pop.is_empty():
			return "No population"
		return pop.get("subsidize_error","")
	if type == "upgrade_vehicle_factory":
		var factories: Array = observation.own.economy.get("vehicle_factories",[]).filter(func(f): return f.operational and (not order.has("factory") or order.factory == f.id))
		if factories.is_empty(): return "No operational Vehicle Factory"
		return factories[0].upgrade_error
	if type in ["allocate_uav","upgrade_uav_factory"]:
		var factories: Array = observation.own.economy.get("uav_factories",[]).filter(func(f): return f.operational)
		if factories.is_empty():
			return "No operational UAV Factory"
		if type == "upgrade_uav_factory":
			return factories[0].upgrade_error
		if order.get("role","") not in Data.UAV_ROLES:
			return "role is isr or attack"
		var allocation: Variant = order.get("allocation")
		if not allocation is Dictionary or allocation.is_empty():
			return "allocation is {small, medium, large} UAVs per minute"
		if factories[0].get("small_isr_locked",false) and order.role == "isr" and float(allocation.get("small",0)) > 0.0:
			return "Meet the UAS Supplier first"
		return ""
	if type == "trade":
		var trade: Dictionary = observation.own.economy.get("trade",{})
		if trade.is_empty():
			return "No economy"
		if not trade.embassy:
			return "Needs an Embassy"
		if not Diplomacy.SUPPLIERS.has(order.get("supplier","")):
			return "Unknown supplier"
		if not order.get("action","") in ["negotiate","import","negotiate_export","export","cancel_export"]:
			return "Trade action is negotiate, import, negotiate_export, export or cancel_export"
		if order.action in ["import","export"] and int(order.get("quantity",0)) < 1:
			return "Quantity must be at least one"
		if order.action == "import" and order.supplier == "uas" and (not order.get("product","") is String or not Diplomacy.UAS_IMPORT_PRICES.has(order.get("product",""))):
			return "Choose a UAS type from the offered products"
		return ""
	if not order.get("units",[]) is Array:
		return "units is a list of unit ids"
	var units: Array = order.get("units",[])
	if units.is_empty():
		return "No units assigned"
	if type in ["get_cover","prone","bound_advance"]:
		var mine := {}
		for unit: Dictionary in observation.own.units:
			mine[unit.id] = unit
		for id in units:
			if not mine.has(id): return "Unit %s is not available" % id
			var u: Dictionary = mine[id]
			if type in ["get_cover","prone"] and (u.kind != "rifle" or u.get("drone_role","") != "" or u.get("aircraft",false)):
				return "Only infantry on foot can use %s" % type
			if type == "bound_advance" and (u.get("role","") != "combat" or u.kind != "rifle" or u.get("aircraft",false) or u.get("drone_role","") != "" or not u.get("drones",{}).is_empty()):
				return "Bounding Advance is for infantry on foot with no active drones"
		if type == "prone" and order.has("down") and not order.down is bool:
			return "down is true or false"
		if type == "bound_advance":
			if not order.get("target","") is String or resolve(order.target,observation) == null:
				return "Unknown target %s" % order.get("target","")
		return ""
	if type in ["suppress","resupply","drone_drop"]:
		var mine := {}
		for unit: Dictionary in observation.own.units:
			mine[unit.id] = unit
		for id in units:
			if not mine.has(id): return "Unit %s is not available" % id
		if type == "suppress":
			var aim: Variant = order.get("target","")
			if not aim is String or not (aim.begins_with("contact:") or aim.begins_with("radar:")) or resolve(aim,observation) == null:
				return "Suppress needs a reported enemy position"
			return ""
		if units.size() != 1: return "%s needs exactly one unit" % type
		if type == "drone_drop" and order.get("item","") not in mine[units[0]].get("drops",[]):
			return "%s cannot drop that now" % units[0]
		return ""
	if type == "paradrop":
		if not order.get("target") is String or resolve(order.target,observation) == null:
			return "Unknown target %s" % order.get("target")
		for id in units:
			var carrier: Array = observation.own.units.filter(func(u): return u.id == id)
			if carrier.is_empty():
				return "Unit %s is not available" % id
			if not carrier[0].get("paradrop",false):
				return "%s cannot drop paratroopers" % id
			if float(carrier[0].get("cargo_load",0)) <= 0.0:
				return "%s has no troops aboard" % id
		return ""
	if type in ["return_to_base","land","board","unload","lay_guns","recover_guns"]:
		if type == "lay_guns" and order.has("automatic") and not order.automatic is bool: return "automatic is true or false"
		var known := {}
		for unit: Dictionary in observation.own.units:
			known[unit.id] = unit
		for id in units:
			if not known.has(id):
				return "Unit %s is not available" % id
			var unit: Dictionary = known[id]
			if type in ["lay_guns","recover_guns"] and unit.get("role","") != "artillery": return "%s is not artillery" % id
			if type in ["return_to_base","land"] and not unit.get("aircraft",false):
				return "%s is not an aircraft" % id
			if type == "land" and not unit.get("helicopter",false):
				return "%s cannot land in the field" % id
			if type == "unload" and int(unit.get("capacity",0)) <= 0:
				return "%s carries nobody" % id
			if type == "board" and unit.kind != "rifle" and not str(unit.get("product","")).begins_with("mortar_") and not unit.get("airlift",false):
				return "Only infantry can board"
		if type == "board":
			var carrier: Dictionary = known.get(order.get("carrier",""),{})
			if carrier.is_empty() or int(carrier.get("capacity",0)) <= 0:
				return "Unknown carrier %s" % order.get("carrier","")
		return ""
	var own := _movable(observation)
	for id in units:
		if not own.has(id):
			return "Unit %s is not available" % id
	if order.get("route") != null and order.route not in ROUTES:
		return "Unknown route"
	if order.get("route") == "ridge_cover" and (not World.Map.ridge_pass or type != "attack_objective" or order.get("target") != RIDGE_OBJECTIVE):
		return "Ridge cover route requires the Ridge Pass capture objective"
	if order.get("priority") != null and order.priority not in PRIORITIES:
		return "priority is one of %s" % ", ".join(PRIORITIES)
	if order.get("stance") != null and order.stance not in STANCES:
		return "stance is assault or cautious"
	if order.get("withdraw_at") != null and (typeof(order.withdraw_at) not in [TYPE_INT,TYPE_FLOAT] or float(order.withdraw_at) < 0.0 or float(order.withdraw_at) > 100.0):
		return "withdraw_at is a percent from 0 to 100"
	if type == "launch_uav":
		var size: String = order.get("size","small")
		if units.size() != 1 or order.get("role","") not in ["isr","fpv","fiber"] or size not in ["small","medium","large"]:
			return "Launch needs one operator, a role and valid size"
		var operators: Array = observation.own.units.filter(func(u): return u.id == units[0] and (u.get("has_drone",false) or u.get("can_launch",false) or u.get("carried_launch",false)))
		if operators.is_empty():
			return "No drone operator"
		if size != operators[0].get("drone_size","small"):
			return "Operator launches %s UAVs" % operators[0].get("drone_size","small")
		if resolve(order.get("target",""),observation) == null:
			return "Unknown UAV target"
		if order.role != "isr":
			var target: String = order.get("target","")
			if not target.begins_with("contact:") or not observation.contacts.has(target.substr(8)):
				return "Attack UAV needs a currently observed target"
			var base_reach: float = float(operators[0].get("drone_range",FPV_LAUNCH_RANGE))
			if base_reach <= 0.0: base_reach = FPV_LAUNCH_RANGE
			if operators[0].position.distance_to(resolve(target,observation)) > base_reach*(DroneTech.FIBER_RANGE if order.role == "fiber" else 1.0):
				return "Target beyond attack mission range"
		return ""
	if type == "build_work":
		var roles := {}
		for unit: Dictionary in observation.own.units:
			roles[unit.id] = unit.role
		if units.any(func(u): return not BUILDER_ROLES.has(roles.get(u,""))):
			return "Only engineers and Bulldozers build works"
		var site := site_of(order.get("site",""),observation)
		if site.is_empty():
			return "Unknown site %s" % order.get("site","")
		var work: String = order.get("work","")
		if not RED_WORKS.has(work) or not site.works.has(work):
			return "A %s cannot go at %s" % [work,site.id]
		if site.state == "built":
			return "%s is already built" % site.id
		if site.state == "under_way" and site.work != work:
			return "A %s is under way at %s" % [site.work,site.id]
		return ""
	if type == "hold":
		return ""
	if type == "withdraw" and order.get("target","home") != "home":
		return "Withdraw goes home"
	if not order.get("target","") is String:
		return "target must be a string"
	if resolve(order.get("target",""),observation) == null:
		return "Unknown target %s" % order.get("target","")
	return ""

# Validate and carry out. Returns the execution record ("accepted" or "rejected").
# `side` {"production","economy","diplomacy"} carries out build_unit, build_work and trade.
func execute(order: Dictionary, observation: Dictionary, forces, time: float, side: Dictionary = {}) -> Dictionary:
	var fire_mission: bool = order.get("type") is String and order.type == "fire_mission"
	var mission_view: Dictionary = side.get("decision_observation",observation) if fire_mission else observation
	var error := validate(order,mission_view)
	# The observation can be a step or two old (live_commander.spread, external replies): a unit may have died since.
	if error == "" and order.get("units") is Array and order.units.any(func(u): return not _roster(forces).has(u)): error = "Unit lost before the order"
	var exact_routes := {}
	if error == "" and order.get("target") is String and order.target.begins_with("point:"):
		var point: Vector2 = position_target(order.target,observation)
		# Preflight the whole group on copies: a rejected point must leave existing assignments intact.
		for unit_id: String in order.units:
			var copy: Dictionary = _roster(forces)[unit_id].duplicate()
			if not _route_to(forces,copy,point,order.get("route")):
				error = "No route to exact position for %s" % unit_id
				break
			exact_routes[unit_id] = copy
	var id := "O-%03d" % next_id
	next_id += 1
	if error == "":
		match order.type:
			"flank":
				forces.end_flank(order.units,faction)
				error = forces.start_ai_flank(order.units,order.target.substr(8),order.side,faction)
				if error == "":
					orders[id] = {"id":id,"type":"flank","units":order.units.duplicate(),"target":order.target,
						"point":resolve(order.target,observation),"side":order.side,"status":"accepted","issued":time,"ended":-1.0,"reason":""}
			"breach":
				var unit_id: String = order.units[0]
				error = Breaching.order(forces,unit_id,resolve(order.target,observation),Vector2i.ZERO,faction)
				if error == "":
					_release(unit_id,time)
					assigned[unit_id] = id
					orders[id] = {"id":id,"type":"breach","units":[unit_id],"target":order.target,"point":resolve(order.target,observation),"status":"accepted","issued":time,"ended":-1.0,"reason":""}
			"fire_mission":
				var point: Vector2 = resolve(order.target,mission_view)
				for gun: String in order.units:
					error = forces.artillery_mission_error(gun,point,order.ammo)
					if error != "": break
				if error == "":
					for gun: String in order.units:
						_release(gun,time)
						forces.submit_artillery_mission(gun,point,order.ammo,int(order.get("quantity",1)))
			"build_unit":
				error = _queue(id,order.product,side,time)
			"trade":
				error = _trade(id,order,side,forces,time)
			"build_pipeline":
				error = _pipeline(id,order,side,forces,time)
			"build_structure":
				error = _structure(id,order,observation,side,forces,time)
			"select_research":
				error = forces.select_research(faction,str(order.get("project","")))
			"equip_unit":
				error = forces.purchase_equipment(order.units[0],str(order.get("item","")))
			"attach_sniper":
				error = forces.attach_nearest_sniper_squad(order.units[0])
			"get_cover":
				for unit_id: String in order.units: _release(unit_id,time)
				var cover_res: Dictionary = forces.seek_cover(order.units,faction)
				error = cover_res.get("error","")
				if error == "":
					orders[id] = {"id":id,"type":"get_cover","units":order.units.duplicate(),"target":"","point":null,"status":"accepted","issued":time,"ended":-1.0,"reason":""}
					if int(cover_res.get("moved",0)) == 0:
						_end(id,"completed","",time)
					else:
						for unit_id: String in order.units: assigned[unit_id] = id
			"prone":
				var down: bool = bool(order.get("down",true))
				var changed := 0
				var first_err := ""
				for unit_id: String in order.units:
					_release(unit_id,time)
					var per_err: String = forces.submit_prone(unit_id,down,faction)
					if per_err == "": changed += 1
					elif first_err == "": first_err = per_err
				if changed == 0: error = first_err if first_err != "" else "Could not change prone posture"
				else:
					orders[id] = {"id":id,"type":"prone","units":order.units.duplicate(),"down":down,"target":"","point":null,"status":"accepted","issued":time,"ended":-1.0,"reason":""}
					_end(id,"completed","",time)
			"bound_advance":
				var point: Vector2 = resolve(order.target,observation)
				for unit_id: String in order.units: _release(unit_id,time)
				error = forces.start_bounding_advance(order.units,point,faction)
				if error == "":
					for unit_id: String in order.units: assigned[unit_id] = id
					orders[id] = {"id":id,"type":"bound_advance","units":order.units.duplicate(),"target":order.target,"point":point,"status":"accepted","issued":time,"ended":-1.0,"reason":"","home":observation.home}
			"suppress":
				var point: Vector2 = resolve(order.target,observation)
				for unit_id: String in order.units:
					error = forces.suppress_error(unit_id,point)
					if error != "": break
				if error == "":
					for unit_id: String in order.units:
						_release(unit_id,time)
						forces.submit_suppress(unit_id,point)
			"resupply":
				error = forces.resupply_equipment(order.units[0])
			"drone_drop":
				error = DroneTech.drop(forces,order.units[0],order.item)
			"subsidize_birthrate":
				if side.get("economy") == null or not side.economy.subsidize_birthrate(side.get("production")):
					error = side.economy.subsidize_error(side.get("production")) if side.get("economy") != null else "No economy"
			"upgrade_vehicle_factory":
				var factories: Array = observation.own.economy.get("vehicle_factories",[]).filter(func(f): return f.operational and (not order.has("factory") or order.factory == f.id))
				var factory_id: String = factories[0].id
				error = "" if side.production.upgrade_logistics(factory_id,side.economy) else side.production.logistics_upgrade_error(factory_id,side.economy)
			"allocate_uav", "upgrade_uav_factory":
				error = _uav_factory(order,observation,side)
			"build_work":
				error = _work(id,order,observation,side,forces,time)
			"return_to_base", "land", "board", "unload", "lay_guns", "recover_guns", "paradrop":
				error = _air_and_transport(order,forces,time,observation)
			"launch_uav":
				var carried: bool = observation.own.units.any(func(u): return u.id == order.units[0] and u.get("carried_launch",false))
				var size: String = order.get("size","small")
				error = "" if carried else forces.launch_error(order.units[0],order.role,size)
				if error == "":
					var aircraft: String = forces.launch_carried_drone(order.units[0],order.role) if carried else forces.launch_drone(order.units[0],order.role,size)
					if aircraft == "":
						error = "Could not launch UAV"
					else:
						var drone: Dictionary = _roster(forces)[aircraft]
						var point: Vector2 = resolve(order.target,observation)
						point = drone.position.move_toward(point,float(drone.get("flight_range",270.0))*0.9)
						forces._assign_route(drone,point)
						if order.role != "isr":
							drone["target"] = order.target.substr(8)
	if error != "":
		return {"order":id,"status":"rejected","reason":error,"time":time}
	if order.type == "flank":
		for unit_id: String in order.units:
			_release(unit_id,time)
			assigned[unit_id] = id
		return {"order":id,"status":"accepted","reason":"","time":time}
	forces.end_flank(order.get("units",[]),faction)
	if not MOVES.has(order.type):
		return {"order":id,"status":"accepted","reason":"","time":time}
	var type: String = order.type
	var target: String = order.get("target","home" if type == "withdraw" else "")
	var point: Variant = null if type == "hold" else resolve(target,observation)
	var goals := {}
	var claimed := {} # Bunker cells already given to a company of this order.
	for unit_id: String in order.units:
		_release(unit_id,time)
		assigned[unit_id] = id
		var unit: Dictionary = _roster(forces)[unit_id]
		if unit.has("sniper_host"): forces.detach_sniper(unit_id) # Its own move order detaches it, as for the player.
		unit.erase("fire_mission")
		unit.erase("focus")
		unit.erase("suppress_at")
		unit.erase("bound_drill")
		unit.erase("bound_result")
		unit.erase("prone_on_arrival")
		unit.erase("seeking_cover")
		unit.erase("priority")
		if order.get("priority") != null and type in ["attack_objective","defend_position","hold"]:
			unit["priority"] = order.priority
		unit["disengage"] = type in ["scout_area","withdraw"]
		unit["attack_move"] = type == "attack_objective" and not unit.get("aircraft",false) # Halts to fight, see Forces._fire.
		unit.erase("halt_s")
		var goal: Variant = point
		if point != null and type == "attack_objective" and unit.has("artillery") and exact_routes.is_empty():
			# A named contact is the preferred target, subject to live sight and safety.
			if target.begins_with("contact:"):
				unit["focus"] = target.substr(8)
			var distance: float = unit.position.distance_to(point)
			goal = point+point.direction_to(unit.position)*minf(distance,float(unit.fire_range)*ARTILLERY_STANDOFF)
		if point != null and type == "defend_position" and unit.kind == "rifle" and not exact_routes.has(unit_id):
			var pad: Variant = _bunker_pad(forces,unit,point,claimed)
			if pad != null: goal = pad
		var lane = order.get("route") if type in ["scout_area","attack_objective","defend_position"] else null
		if exact_routes.has(unit_id):
			for key: String in ["route","destination","gun_action","landed"]:
				if exact_routes[unit_id].has(key): unit[key] = exact_routes[unit_id][key]
		elif goal != null and not _route_to(forces,unit,goal,lane):
			goal = _beside(forces,unit,goal,lane)
		goals[unit_id] = goal
		if goal == null:
			unit.destination = null
			unit.route = PackedVector2Array()
	orders[id] = {"id":id,"type":type,"units":order.units.duplicate(),"target":target,"point":point,"goals":goals,
		"status":"accepted","issued":time,"ended":-1.0,"reason":"","home":observation.home}
	for key: String in ["route","priority","stance","withdraw_at"]:
		if order.get(key) != null:
			orders[id][key] = order[key]
	if type == "hold":
		_end(id,"completed","",time)
	return {"order":id,"status":"accepted","reason":"","time":time}

# An empty own bunker beside a defended point (an outpost's take zone), or null. Only a company on the bunker's pad
# gets Bunker cover (Forces._update_cover), so one company of a defend order takes a pad and the rest hold the trench.
const BUNKER_PAD_REACH := 20.0
func _bunker_pad(forces, unit: Dictionary, point: Vector2, claimed: Dictionary) -> Variant:
	if not claimed.is_empty(): return null
	for cell: Vector2i in forces.field.structures:
		if forces.field.structures[cell] != "bunker" or claimed.has(cell) or forces.field.structure_sides.get(cell,"blue") != faction: continue
		var at: Vector2 = forces.field.structure_position(cell)
		if at.distance_to(point) > BUNKER_PAD_REACH: continue
		if _roster(forces).values().any(func(u): return u.id != unit.id and forces.in_bunker(u) and forces.field.cell_at(u.position) == cell): continue
		claimed[cell] = true
		return at
	return null

# A point next to `goal` that the unit can reach, on its own side, or null: a vehicle cannot drive onto a trench piece,
# so without this a wave's Technicals sent at an outpost's take zone (the trench middle) never moved (fronts, 2026-11-28).
const BESIDE_RINGS := [6.0,12.0,20.0]
const BESIDE_TURNS := [0.0,0.6,-0.6,1.2,-1.2]
func _beside(forces, unit: Dictionary, goal: Vector2, lane):
	var back: Vector2 = goal.direction_to(unit.position)
	if back == Vector2.ZERO: return null
	for ring: float in BESIDE_RINGS:
		for turn: float in BESIDE_TURNS:
			var point: Vector2 = goal+back.rotated(turn)*ring
			if _route_to(forces,unit,point,lane): return point
	unit.destination = null
	unit.route = PackedVector2Array()
	return null

# Route a unit to `goal`, by a flank waypoint when `lane` is north or south and the move is long enough.
func _route_to(forces, unit: Dictionary, goal: Vector2, lane) -> bool:
	if lane == "ridge_cover" and unit.kind == "rifle":
		var from: Vector2 = unit.position
		var covered := PackedVector2Array()
		var marks := ridge_cover_points(from,goal)
		if not marks.is_empty():
			for mark in marks:
				var leg := World.route(from,mark,unit.get("move_kind",unit.kind),forces.field)
				if leg.is_empty():
					return forces._assign_route(unit,goal)
				covered.append_array(forces.avoid_buildings(from,leg))
				from = mark
			unit.route = covered
			unit.destination = goal
			return true
	if lane == "woods" and unit.kind == "rifle":
		var concealed: PackedVector2Array = ConcealedRoute.route(unit.position,goal,forces.field)
		if not concealed.is_empty():
			unit.route = forces.avoid_buildings(unit.position,concealed)
			unit.destination = goal
			return true
	if lane not in ["north","south"] or unit.position.distance_to(goal) < LANE_MIN or not forces.theatre:
		return forces._assign_route(unit,goal)
	var line: Vector2 = unit.position.direction_to(goal)
	var side := Vector2(line.y,-line.x)
	if side.y > 0.0:
		side = -side # Points north (smaller y).
	var via := _open_point(unit.position.lerp(goal,0.5)+side*(LANE_OFFSET if lane == "north" else -LANE_OFFSET),unit)
	if not forces._assign_route(unit,via):
		return forces._assign_route(unit,goal)
	var first: PackedVector2Array = unit.route
	var second: PackedVector2Array = World.route(via,goal,unit.get("move_kind",unit.kind),forces.field)
	if second.is_empty():
		return forces._assign_route(unit,goal)
	unit.route = first+forces.avoid_buildings(via,second)
	unit.destination = goal
	return true

# Authored corridor from the v5 group trials. Both flanks use the same approach.
static func ridge_cover_points(start: Vector2, goal: Vector2) -> PackedVector2Array:
	var west := start.x < goal.x
	var entry := World.Map.point([950 if west else 1880,1480])
	var shoulder := World.Map.point([1225 if west else 1605,1480])
	var exit := World.Map.point([1310 if west else 1520,1510])
	var remaining := absf(start.x-goal.x)
	if remaining < absf(shoulder.x-goal.x) or absf(start.y-goal.y)*World.METRES_PER_UNIT > 340.0:
		return PackedVector2Array()
	if remaining < absf(entry.x-goal.x):
		entry.x = start.x
	return PackedVector2Array([entry,shoulder,exit,goal])

static func _open_point(at: Vector2, unit: Dictionary) -> Vector2:
	for ring in 30:
		for k in 12:
			var point := at+Vector2.from_angle(TAU*k/12.0)*ring*5.0
			if World.passable(point,unit.get("move_kind",unit.kind)):
				return point
	return at

# A unit given a new order leaves its old one; an order left with no units was superseded.
func _release(unit_id: String, time: float) -> void:
	var previous: String = assigned.get(unit_id,"")
	if previous == "" or not orders.has(previous):
		return
	var old: Dictionary = orders[previous]
	old.units.erase(unit_id)
	if old.units.is_empty() and old.status == "accepted":
		_end(previous,"interrupted","superseded",time)

func _end(id: String, status: String, reason: String, time: float) -> void:
	var order: Dictionary = orders[id]
	order.status = status
	order.reason = reason
	order.ended = time
	events.append({"order":id,"type":order.type,"status":status,"reason":reason,"time":time})

# Follow every open order: completed when its surviving units have arrived (a work:
# when it stands), interrupted when they are all lost.
func track(forces, time: float) -> void:
	var falling_back := []
	for id: String in orders:
		var order: Dictionary = orders[id]
		if order.status != "accepted" or order.type in ["build_unit","trade","build_structure"]:
			continue
		var alive: Array = order.units.filter(func(u): return _roster(forces).has(u))
		if order.type == "build_pipeline":
			if alive.is_empty(): _end(id,"interrupted","builder lost",time)
			elif not _roster(forces)[alive[0]].has("pipe_queue"):
				var finished: bool = forces.pipe_network != null and order.get("sections",[]).all(func(at): return forces.pipe_network.pipes.has(at))
				_end(id,"completed" if finished else "interrupted","" if finished else "pipe route unfinished",time)
			continue
		if order.type == "build_work":
			if forces.built_at(order.point) == order.work:
				_end(id,"completed","",time)
			elif alive.is_empty():
				_end(id,"interrupted","units lost",time)
			continue
		if alive.is_empty():
			_end(id,"interrupted","units lost",time)
			continue
		if order.type == "withdraw" and forces.has_method("cover_withdrawal"): forces.cover_withdrawal(alive,faction)
		if order.type == "get_cover":
			if alive.all(func(u): return _roster(forces)[u].destination == null and not _roster(forces)[u].get("seeking_cover",false)):
				_end(id,"completed","",time)
			continue
		if order.type == "bound_advance":
			var roster := _roster(forces)
			if alive.any(func(u): return roster[u].get("bound_result","") == "blocked"):
				_end(id,"interrupted","destination blocked",time)
			elif alive.any(func(u): return roster[u].get("bound_result","") == "held"):
				_end(id,"interrupted","held under fire",time)
			elif alive.any(func(u): return not roster[u].has("bound_drill") and not roster[u].has("bound_result")):
				_end(id,"interrupted","order replaced",time)
			elif alive.all(func(u): return roster[u].get("bound_result","") in ["arrived","assault"]): # Assault: stopped to fight at close range.
				_end(id,"completed","",time)
			continue
		if order.type == "flank":
			var opponents: Dictionary = forces._units if faction == "red" else forces._enemies
			var target_id := String(order.target).substr(8)
			if not opponents.has(target_id) or float(opponents[target_id].hp) <= 0.0:
				forces.end_flank(order.units,faction)
				_end(id,"completed","target destroyed",time)
			continue
		if order.type == "breach":
			if not _roster(forces)[alive[0]].has("breach_task"):
				var cell := Breaching.Field.fine_key(order.point)
				var cleared: bool = Breaching.Field.bridge_cells.has(cell) or forces.field.structures.get(cell,"") not in ["trench","minefield"]
				_end(id,"completed" if cleared else "interrupted","" if cleared else "breach stopped",time)
			continue
		if order.has("withdraw_at"):
			for unit_id: String in alive.duplicate():
				var unit: Dictionary = _roster(forces)[unit_id]
				if float(unit.hp) < float(order.withdraw_at)/100.0*float(unit.max_hp):
					falling_back.append([unit,order]) # Applied after the loop: it adds an order.
					alive.erase(unit_id)
			if alive.is_empty():
				continue
		if order.get("stance","") == "cautious" and order.status == "accepted" and _contact(alive,forces):
			for unit_id: String in alive:
				var unit: Dictionary = _roster(forces)[unit_id]
				unit.destination = null
				unit.route = PackedVector2Array()
			_end(id,"completed","contact: holding",time)
			continue
		if order.point == null:
			continue
		var goals: Dictionary = order.get("goals",{})
		var stopped: bool = alive.all(func(u): return _roster(forces)[u].destination == null)
		var arrived: bool = alive.all(func(u):
			var goal: Variant = goals.get(u,order.point)
			return goal is Vector2 and _roster(forces)[u].position.distance_to(goal) <= ARRIVED)
		if stopped and arrived:
			_end(id,"completed","",time)
		elif stopped and alive.all(func(u):
			var goal: Variant = goals.get(u,order.point)
			return not goal is Vector2 or _roster(forces)[u].position.distance_to(goal) > ARRIVED):
			_end(id,"interrupted","no route",time)
	for pair: Array in falling_back:
		_auto_withdraw(pair[0],pair[1],forces,time)

# A unit of `order` below its withdraw threshold leaves it and goes home without firing, under an automatic order.
func _auto_withdraw(unit: Dictionary, order: Dictionary, forces, time: float) -> void:
	var id := "O-%03d" % next_id
	next_id += 1
	_release(unit.id,time)
	assigned[unit.id] = id
	unit["disengage"] = true
	unit.erase("priority")
	var home: Vector2 = order.get("home",unit.position)
	forces._assign_route(unit,home)
	orders[id] = {"id":id,"type":"withdraw","units":[unit.id],"target":"home","point":home,"goals":{unit.id:home},
		"status":"accepted","issued":time,"ended":-1.0,"reason":"","auto":true,"from":order.id}
	events.append({"order":id,"type":"withdraw","status":"auto_withdraw","reason":"%s below %d%% health" % [unit.id,int(order.withdraw_at)],"time":time,"from":order.id})

# True when any of these units has an enemy within CAUTIOUS_REACH of its fire range (and could engage it).
func _contact(ids: Array, forces) -> bool:
	var opponents: Dictionary = forces._units if faction == "red" else forces._enemies
	for unit_id: String in ids:
		var unit: Dictionary = _roster(forces)[unit_id]
		var reach := float(unit.get("fire_range",40.0))*CAUTIOUS_REACH
		for other: Dictionary in opponents.values():
			if not other.get("structure",false) and other.kind != "large_drone" and float(other.hp) > 0.0 \
					and unit.position.distance_to(other.position) <= reach:
				return true
	return false

static func _structure_offer(item: Dictionary) -> Dictionary:
	var offer := {"kind":item.kind,"cost":{"gold":item.cost},"seconds":item.seconds}
	if item.has("sites"):
		offer["sites"] = item.sites.map(func(s): return s.id) # Optional "site"; null takes the first (nearest home).
	for key: String in ["makes","unlocks","unlocks_products","effect"]:
		if item.has(key) and not (item[key] is Array and item[key].is_empty()):
			offer[key] = item[key]
	return offer

# Queue one unit at the building that makes it. Returns an error text or "".
func _queue(id: String, product: String, side: Dictionary, time: float) -> String:
	var production = side.get("production")
	if production == null:
		return "No economy"
	for building: Dictionary in production.buildings.values():
		if production.queue_error(building.id,product,side.economy.gold,side.economy.stockpiles,production.population_of(side.economy),side.economy) == "":
			if not production.queue(building.id,product,side.economy):
				return "Could not queue %s" % product
			if not queued.has(building.id):
				queued[building.id] = []
			queued[building.id].append(id)
			orders[id] = {"id":id,"type":"build_unit","units":[],"target":product,"point":null,"building":building.id,
				"status":"accepted","issued":time,"ended":-1.0,"reason":""}
			return ""
	return "No building can queue %s now" % product

# Place a building at the site the observation offers, pay for it and send a Bulldozer to build it: construction advances only
# while the Bulldozer stands within reach (Match passes red's stopped builders to the production step).
func _structure(id: String, order: Dictionary, observation: Dictionary, side: Dictionary, forces, time: float) -> String:
	var production = side.get("production")
	if production == null or side.get("economy") == null:
		return "No economy"
	var unit: Dictionary = _roster(forces).get(order.units[0],{})
	var building: Dictionary
	if order.get("rejoin","") != "":
		building = production.buildings.get(order.rejoin,{})
		if building.is_empty():
			return "%s is gone" % order.rejoin
	else:
		var item: Dictionary = {}
		for candidate: Dictionary in observation.own.economy.get("structures",[]):
			if candidate.kind == order.kind:
				item = candidate
		if production.requirement_error(order.kind) != "":
			return production.requirement_error(order.kind)
		var at: Vector2 = item.position
		var chosen: String = ""
		if item.has("sites") and not item.sites.is_empty():
			chosen = str(order.site) if order.get("site") != null and order.get("site") != "" else str(item.sites[0].id)
			for site: Dictionary in item.sites:
				if site.id == chosen: at = site.position
		# The observation predates this reply: an earlier order in it may have built this kind or taken the site.
		var max_count: int = 2 if order.kind in ["barracks","vehicle_factory"] else 1
		if not Production.repeatable(order.kind) and production.buildings.values().filter(func(b): return b.kind == order.kind).size() >= max_count:
			return "Already built"
		if production.buildings.values().any(func(b): return b.position.distance_to(at) < 1.0):
			return "Site taken; order it again at the next decision"
		var claimed: String = Production.claims(order.kind)
		if order.kind == "oil_well":
			if production.buildings.values().any(func(b): return b.kind == "oil_well"):
				var live: Dictionary = HardOil.observe(production,side.economy,forces,faction,outposts_for_oil)
				if not live.wells.any(func(w): return w.id == chosen): return "Oil site taken or no useful refinery capacity"
			else:
				var reservoir: Dictionary = production.oil.site_at(at,true)
				if reservoir.is_empty() or chosen != "oil:"+reservoir.id or Production.OilNetwork.remaining(reservoir) <= 0.0: return "Needs a discovered nondepleted reservoir"
				var infrastructure: Array = forces.route_buildings("blue").values()+forces.route_buildings("red").values()+forces._enemies.values().filter(func(u): return u.get("structure",false))
				if infrastructure.any(func(b): return b.position.distance_to(at) < Production.SPACING): return "Oil site taken"
		if chosen.begins_with("deposit:") and side.get("mining") != null and side.mining.free_deposit(claimed,at,30.0 if order.kind in ["gold_mine","iron_mine"] else 6.0).is_empty():
			return "Deposit taken; order it again at the next decision"
		if order.kind == "antiair_battery" and int(side.economy.stockpiles.get("advanced_munitions",0)) < 1:
			return "Needs 1 Advanced Munitions"
		if side.economy.working_age_count() < production.staff_required():
			return "Needs %d workers" % production.staff_required()
		if not side.economy.spend(Data.BUILDINGS[order.kind].cost):
			return "Needs %dg" % ceili(Data.BUILDINGS[order.kind].cost)
		side.economy.working_age -= float(production.staff_required())
		if order.kind == "antiair_battery": side.economy.spend_stockpile({"advanced_munitions":1})
		building = production.buildings[production.add_building(order.kind,at)]
		building.rally = observation.home
		building.rally_set = true
		var mining = side.get("mining")
		if mining != null and claimed != "":
			var deposit: Dictionary = mining.free_deposit(claimed,at,30.0 if order.kind in ["gold_mine","iron_mine"] else 6.0)
			if not deposit.is_empty():
				deposit.owner = faction
				building["claimed_deposit"] = deposit.id
		if faction == "red":
			forces.add_enemy_structure(building) # Blue buildings are the world's buildings already.
	_release(unit.id,time)
	var stand: Vector2 = building.position+Vector2(0,Data.BUILDINGS[building.kind].size.z*0.5/World.METRES_PER_UNIT+6.0)
	forces._assign_route(unit,stand)
	unit["build_project"] = building.id
	unit["disengage"] = false
	orders[id] = {"id":id,"type":"build_structure","units":[unit.id],"target":"structure:"+building.id,"point":null,"building":building.id,
		"status":"accepted","issued":time,"ended":-1.0,"reason":""}
	assigned[unit.id] = id
	return ""

# Match calls this once a placed building is finished, destroyed or abandoned.
func structure_ended(building: String, status: String, reason: String, time: float) -> void:
	for id: String in orders:
		if orders[id].type == "build_structure" and orders[id].status == "accepted" and orders[id].building == building:
			_end(id,status,reason,time)

# Negotiate with a supplier or order an import, as the player does at the Embassy.
func _trade(id: String, order: Dictionary, side: Dictionary, forces, time: float) -> String:
	var diplomacy = side.get("diplomacy")
	if diplomacy == null:
		return "No economy"
	var error := ""
	match order.action:
		"negotiate":
			error = diplomacy.negotiate(order.supplier,side.economy)
		"negotiate_export":
			error = diplomacy.negotiate_export(order.supplier,side.economy)
		"cancel_export":
			if diplomacy.cancel_export_pickups(order.supplier,forces) == 0:
				error = "No waiting export pickups"
		"export":
			if order.has("price"):
				error = diplomacy.select_export_price(order.supplier,float(order.price))
			if error == "":
				error = diplomacy.order_export(order.supplier,int(order.quantity),side.economy,forces)
		_:
			error = diplomacy.order_import(order.supplier,int(order.quantity),side.economy,forces,order.product if order.supplier == "uas" else "",side.get("production"))
	if error != "":
		return error
	orders[id] = {"id":id,"type":"trade","units":[],"target":order.supplier,"action":order.action,"quantity":int(order.get("quantity",0)),"product":order.get("product",""),
		"point":null,"status":"accepted","issued":time,"ended":-1.0,"reason":""}
	_end(id,"completed","",time)
	return ""

# Set a role pool's allocation or start an upgrade at the side's (first operational) UAV Factory.
func _uav_factory(order: Dictionary, observation: Dictionary, side: Dictionary) -> String:
	var production = side.get("production")
	if production == null or side.get("economy") == null:
		return "No economy"
	var id: String = observation.own.economy.uav_factories.filter(func(f): return f.operational)[0].id
	if order.type == "upgrade_uav_factory":
		return "" if production.upgrade(id,side.economy) else production.upgrade_error(id,side.economy.gold)
	var rates := {}
	for size in order.allocation:
		rates[size] = order.allocation[size]
		if typeof(rates[size]) == TYPE_FLOAT and is_finite(rates[size]) and rates[size] == floorf(rates[size]):
			rates[size] = int(rates[size]) # JSON numbers arrive as floats.
	return production.set_uav_allocation(id,order.role,rates)

# Aircraft and transport orders: carried out unit by unit; accepted when at least one unit obeys.
func _air_and_transport(order: Dictionary, forces, time: float, observation: Dictionary = {}) -> String:
	var done := 0
	var last_error := ""
	for unit_id: String in order.units:
		var error := ""
		var unit: Dictionary = _roster(forces).get(unit_id,{})
		match order.type:
			"lay_guns", "recover_guns":
				error = forces.submit_gun_order(unit_id,"lay" if order.type == "lay_guns" else "recover")
			"return_to_base":
				error = forces.return_to_base(unit_id)
			"land":
				error = forces.land_here(unit_id)
			"board":
				error = forces.submit_board(unit_id,order.carrier)
			"unload":
				error = forces.unload(unit_id)
			"paradrop":
				error = forces.submit_paradrop(unit_id,resolve(order.target,observation))
		if error == "":
			done += 1
			_release(unit_id,time)
			unit["disengage"] = order.type == "lay_guns" and not order.get("automatic",true)
		else:
			last_error = error
	return "" if done > 0 else last_error

# Send engineers to build (or rejoin) a work at a named site, paying when it starts.
static func work_cost(kind: String) -> float:
	return Production.work_cost(kind)

func _work(id: String, order: Dictionary, observation: Dictionary, side: Dictionary, forces, time: float) -> String:
	if side.get("economy") == null:
		return "No economy"
	var site := site_of(order.site,observation)
	var point: Vector2 = site.position
	if forces.built_at(point) == order.work: # Finished after the (staged) observation: nothing left to build.
		orders[id] = {"id":id,"type":"build_work","units":[],"target":"site:"+site.id,"site":site.id,"work":order.work,"point":point,
			"status":"accepted","issued":time,"ended":-1.0,"reason":"","cost":0.0}
		_end(id,"completed","already built",time)
		return ""
	var cost := 0.0
	if site.state == "empty":
		var blocked: String = forces.work_error(order.work,point,faction)
		if blocked != "":
			return blocked
		cost = work_cost(order.work)
		if not side.economy.spend(cost):
			return "Needs %dg" % ceili(cost)
	var started := 0
	var last_error := ""
	for unit_id: String in order.units:
		var error: String = forces.order_work(unit_id,order.work,point)
		if error != "":
			last_error = error
			continue
		_release(unit_id,time)
		assigned[unit_id] = id
		_roster(forces)[unit_id]["disengage"] = false
		started += 1
	if started == 0:
		side.economy.gold += cost
		return last_error
	orders[id] = {"id":id,"type":"build_work","units":order.units.filter(func(u): return assigned.get(u,"") == id),"target":"site:"+site.id,
		"site":site.id,"work":order.work,"point":point,"status":"accepted","issued":time,"ended":-1.0,"reason":"","cost":cost}
	return ""

# A unit came out of `building`: the oldest build order there is completed.
func unit_built(building: String, unit_id: String, time: float) -> void:
	var waiting: Array = queued.get(building,[])
	if waiting.is_empty():
		return
	var id: String = waiting.pop_front()
	orders[id]["unit"] = unit_id
	_end(id,"completed","",time)

# A destroyed building takes its unfinished build orders with it.
func building_lost(building: String, time: float) -> void:
	for id: String in queued.get(building,[]):
		_end(id,"interrupted","building destroyed",time)
	queued.erase(building)

func drain_events() -> Array[Dictionary]:
	var out := events.duplicate()
	events.clear()
	return out

# The current order of each unit, for the observation.
func order_of(unit_id: String) -> Dictionary:
	var id: String = assigned.get(unit_id,"")
	if id == "" or not orders.has(id):
		return {}
	var order: Dictionary = orders[id]
	var view := {"order":id,"type":order.type,"target":order.target,"status":order.status}
	for key: String in ["point","route","priority","stance","withdraw_at","side","work"]:
		if order.has(key): view[key] = order[key].duplicate(true) if order[key] is Dictionary or order[key] is Array else order[key]
	if order.has("goals"): view["goal"] = order.goals.get(unit_id,order.point)
	return view

func export_state() -> Dictionary:
	return {"next_id":next_id,"orders":orders.duplicate(true),"assigned":assigned.duplicate(),"queued":queued.duplicate(true)}

func _pipeline(id: String, order: Dictionary, side: Dictionary, forces, time: float) -> String:
	if side.get("production") == null or side.get("economy") == null: return "No economy"
	var live: Dictionary = HardOil.observe(side.production,side.economy,forces,faction,outposts_for_oil)
	for pipe: Dictionary in live.pipes:
		if pipe.id != order.site: continue
		var error: String = forces.order_pipeline(order.units[0],side.production.oil,pipe.sections,side.economy,faction)
		if error != "": return error
		_release(order.units[0],time)
		assigned[order.units[0]] = id
		orders[id] = {"id":id,"type":"build_pipeline","units":order.units,"target":order.site,"sections":pipe.sections.duplicate(),"point":null,"status":"accepted","issued":time,"ended":-1.0,"reason":""}
		return ""
	return "Unknown or stale pipeline site"

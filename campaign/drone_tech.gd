extends RefCounted

# Drone-branch research rules (planning/drone-research-decisions.md). Numbers are provisional.
const Data = preload("res://campaign/production_data.gd")
const RELAY_REACH := 150.0 # An attack drone this close to a friendly ISR drone is relayed.
const RELAY_RANGE := 1.5
const FIBER_RANGE := 0.75
const GPS_RESIST := 0.25
const THERMOBARIC := 1.5
const THERMAL_SIGHT := 0.5
const MOVING_SPEED := 0.5
const JAMMER_SECONDS := 30.0
const YOYO_SECONDS := 20.0 # Flight time left when another unit is asked to take over.

static func out_of_range(forces, drone: Dictionary, squad: Dictionary, roster: Dictionary) -> bool:
	var reach := float(drone.get("mission_range",squad.get("fire_range",300.0)))
	var distance: float = drone.position.distance_to(drone.get("anchor",squad.position))
	if distance <= reach: return false
	# Only a drone a relay could still save pays for the roster search.
	if distance > reach*RELAY_RANGE or drone.drone_role != "fpv" or drone.get("fiber",false) or not forces.technology(drone,"radio_relay"): return true
	return not roster.values().any(func(u): return u.get("drone_role","") == "isr" and u.position.distance_to(drone.position) <= RELAY_REACH)

# Yo-Yo Ops: a searching ISR drone nearly out of flight time is relieved by the nearest other stopped drone unit.
static func relieve(forces) -> void:
	for drone: Dictionary in forces._units.values()+forces._enemies.values():
		if drone.drone_role != "isr" or drone.mode != "out" or drone.time_left > YOYO_SECONDS or not drone.has("search") \
				or drone.get("relieved",false) or not forces.technology(drone,"yoyo"):
			continue
		var area: Rect2 = drone.search.area
		var squads: Array = forces._roster_of(drone.id).values().filter(func(u): return u.id != drone.operator and u.get("has_drone",false) and not u.drones.has("isr") and u.destination == null)
		squads.sort_custom(func(a,b): return a.position.distance_squared_to(area.get_center()) < b.position.distance_squared_to(area.get_center()))
		for squad: Dictionary in squads:
			var previous: Variant = squad.get("search_area")
			squad["search_area"] = {"area":area,"size":squad.get("drone_size","small")}
			if forces.resume_search(squad.id) == "":
				drone["relieved"] = true
				break
			if previous == null: squad.erase("search_area")
			else: squad["search_area"] = previous

# `what` is "jammer" (medium/large ISR) or "marsupial" (large ISR). One of each per carrier flight.
static func drop_error(forces, id: String, what: String) -> String:
	var roster: Dictionary = forces._roster_of(id)
	var drone: Dictionary = roster.get(id,{})
	var jammer := what == "jammer"
	if drone.get("drone_role","") != "isr" or drone.get("drone_size","small") not in (["medium","large"] if jammer else ["large"]):
		return "Needs a medium or large ISR drone" if jammer else "Needs a large ISR drone"
	if not forces.technology(drone,"air_jammer" if jammer else "marsupial"):
		return "Research Airborne Jammer" if jammer else "Research Marsupial"
	if drone.get(what+"_dropped",false): return "Already dropped this flight"
	if forces.drone_operator(drone.operator,roster).is_empty(): return "The drone has no operator"
	var bank = forces._bank(drone,forces._enemies.has(id))
	var need := 1 if jammer else 2
	if bank != null and int(bank.stockpiles.get(Data.uav_stock_key("small","isr" if jammer else "attack"),0)) < need:
		return "Needs %d small %s in stock" % [need,"ISR drone" if jammer else "attack drones"]
	return ""

static func drop(forces, id: String, what: String) -> String:
	var error := drop_error(forces,id,what)
	if error != "": return error
	var roster: Dictionary = forces._roster_of(id)
	var carrier: Dictionary = roster[id]
	var squad: Dictionary = forces.drone_operator(carrier.operator,roster)
	var jammer := what == "jammer"
	var stock := Data.uav_stock_key("small","isr" if jammer else "attack")
	var bank = forces._bank(carrier,forces._enemies.has(id))
	if bank != null and not bank.spend_stockpile({stock:1 if jammer else 2}): return "Not enough drones in stock"
	for index in 1 if jammer else 2:
		var spawned: String = forces._spawn_drone(squad,"isr" if jammer else "fpv","small",carrier.position,false)
		if spawned == "": continue
		var drone: Dictionary = roster[spawned]
		if jammer:
			# Hovers where it is dropped and fires like an EW Vehicle, without needing sight (radio).
			var sheet: Dictionary = Data.PRODUCTS.ew_vehicle.sheet
			drone.drone_role = "jammer"
			drone.time_left = JAMMER_SECONDS
			drone.sight = 0.0
			drone.speed = 0.0
			drone["fire_range"] = float(sheet.range)/Data.SHEET_UNITS_PER_MAP_UNIT*forces.range_scale()
		else:
			drone["anchor"] = carrier.position # Range is measured from the release point.
			drone["slot"] = "%s:%d" % [id,index]
			squad.drones[drone.slot] = spawned
	carrier[what+"_dropped"] = true
	forces._update_observations()
	return ""

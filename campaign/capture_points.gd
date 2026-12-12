extends RefCounted

# Three continuous-map capture areas (planning/two-site-theatre.md). Each starts neutral, is captured only by
# Infantry standing inside for CAPTURE_SECONDS uninterrupted, and can be contested by opposing infantry or
# ground combat vehicles. Ownership credits the capturing unit's permanent home site and pays ongoing Gold
# and Population proportional to that site's completed, operational non-defensive buildings.
const Map = preload("res://shared/two_site_map.gd")
const World = preload("res://shared/world.gd")

const RADIUS_M := 50.0
const CAPTURE_SECONDS := 30.0
const GOLD_PER_BUILDING_PER_MIN := 10.0
const POPULATION_PER_BUILDING_PER_MIN := 1.0
const EXCLUDED_BUILDINGS := ["antiair_battery"]

var points: Array[Dictionary] = []
var captured_events: Array[Dictionary] = []

func _init(map_enabled := false) -> void:
	reset(map_enabled)

func reset(map_enabled := false) -> void:
	points.clear()
	captured_events.clear()
	if not map_enabled:
		return
	var layout: Dictionary = Map.definition().layout
	var rules: Dictionary = layout.get("capture_rules",{})
	var radius: float = float(rules.get("radius_m",RADIUS_M))/World.METRES_PER_UNIT
	for site: Dictionary in layout.get("capture_sites",[]):
		points.append({
			"id":String(site.id),
			"position":Map.point(site.center),
			"radius":radius,
			"owner":"",
			"credited_site_id":"",
			"capturing_side":"",
			"capturing_site_id":"",
			"progress":0.0,
			"contested":false,
		})

func export_state() -> Array[Dictionary]:
	return points.duplicate(true)

func import_state(saved: Variant) -> void:
	points.clear()
	captured_events.clear()
	if saved is Array:
		points.assign(saved.duplicate(true))

static func is_capturer(unit: Dictionary) -> bool:
	if float(unit.get("hp",0.0)) <= 0.0 or unit.get("structure",false) or unit.get("drone_role","") != "":
		return false
	var variant: String = unit.get("variant","")
	if variant != "":
		return variant == "infantry"
	return unit.get("kind","") == "rifle" and not unit.get("engineer",false) and not unit.get("has_drone",false) and not unit.get("commander_officer",false)

static func is_contester(unit: Dictionary) -> bool:
	if float(unit.get("hp",0.0)) <= 0.0 or unit.get("structure",false) or unit.get("aircraft",false):
		return false
	if unit.get("drone_role","") != "" or unit.get("kind","") == "delivery_truck":
		return false
	if unit.get("builder",false) or unit.get("miner",false) or unit.get("commander_officer",false):
		return false
	if unit.get("kind","") == "rifle":
		return true
	return not unit.get("unarmed",false) or unit.get("electronic_warfare",false) or unit.get("anti_air",false) or unit.get("variant","") == "s300" or unit.has("artillery")

static func eligible_buildings(production) -> int:
	if production == null:
		return 0
	var count := 0
	for building: Dictionary in production.buildings.values():
		if building.kind in EXCLUDED_BUILDINGS:
			continue
		if not production.operational(building.id):
			continue
		if building.get("export_hub",false):
			continue # Fixed map infrastructure, not something the site built.
		if building.kind == "rail_station":
			var site_id: String = String(building.get("credited_site_id",production.home_site_id))
			if site_id == "" or not Map.in_territory(site_id,building.position):
				continue # Remote stations do not count towards capture rewards.
		count += 1
	return count

func site_rates(site_id: String, production) -> Dictionary:
	var owned := 0
	for point: Dictionary in points:
		if point.get("owner","") != "" and point.get("credited_site_id","") == site_id:
			owned += 1
	var buildings := eligible_buildings(production) if owned > 0 else 0
	return {
		"points":owned,
		"buildings":buildings,
		"gold_per_min":GOLD_PER_BUILDING_PER_MIN*float(buildings)*float(owned),
		"population_per_min":POPULATION_PER_BUILDING_PER_MIN*float(buildings)*float(owned),
	}

func _sorted_capturers(roster: Dictionary, centre: Vector2, radius: float) -> Array[Dictionary]:
	var found: Array[Dictionary] = []
	for unit: Dictionary in roster.values():
		if unit.position.distance_to(centre) <= radius and is_capturer(unit): # Distance first: most units are far off.
			found.append(unit)
	found.sort_custom(func(a,b): return String(a.id) < String(b.id))
	return found

func _has_contester(roster: Dictionary, centre: Vector2, radius: float) -> bool:
	for unit: Dictionary in roster.values():
		if unit.position.distance_to(centre) <= radius and is_contester(unit):
			return true
	return false

func step(delta: float, forces, economies: Dictionary, productions: Dictionary, fallback_site_id := "") -> void:
	captured_events.clear()
	if delta <= 0.0 or not is_finite(delta) or points.is_empty():
		return
	for point: Dictionary in points:
		if point.owner != "":
			var site_id: String = point.credited_site_id
			var economy = economies.get(site_id)
			var production = productions.get(site_id)
			if economy != null and production != null:
				var buildings := eligible_buildings(production)
				economy.gold += GOLD_PER_BUILDING_PER_MIN*float(buildings)*delta/60.0
				economy.add_population(POPULATION_PER_BUILDING_PER_MIN*float(buildings)*delta/60.0,production)
		var centre: Vector2 = point.position
		var radius: float = float(point.radius)
		var blue_capturers := _sorted_capturers(forces._units,centre,radius)
		var red_capturers := _sorted_capturers(forces._enemies,centre,radius)
		var blue_present := not blue_capturers.is_empty() or _has_contester(forces._units,centre,radius)
		var red_present := not red_capturers.is_empty() or _has_contester(forces._enemies,centre,radius)
		var active_side := ""
		var active_capturers: Array[Dictionary] = []
		if not blue_capturers.is_empty() and not red_present:
			active_side = "blue"
			active_capturers = blue_capturers
		elif not red_capturers.is_empty() and not blue_present:
			active_side = "red"
			active_capturers = red_capturers
		var owner: String = point.owner
		point.contested = (blue_present and red_present) or (owner == "blue" and red_present and active_side == "") or (owner == "red" and blue_present and active_side == "")
		if active_side == "" or active_side == owner:
			point.capturing_side = ""
			point.capturing_site_id = ""
			point.progress = 0.0
		else:
			var chosen_site: String = point.capturing_site_id if point.capturing_side == active_side else ""
			if chosen_site != "" and not active_capturers.any(func(u): var h: String = u.get("home_site_id",""); return (h if h != "" else fallback_site_id) == chosen_site):
				chosen_site = ""
			if chosen_site == "":
				var first_home: String = active_capturers[0].get("home_site_id","")
				chosen_site = first_home if first_home != "" else fallback_site_id
			if Map.ridge_pass: chosen_site = active_side+"_hub"
			point.capturing_side = active_side
			point.capturing_site_id = chosen_site
			point.progress += delta
			if point.progress >= CAPTURE_SECONDS - 0.000001:
				point.owner = active_side
				point.credited_site_id = chosen_site
				point.capturing_side = ""
				point.capturing_site_id = ""
				point.progress = 0.0
				captured_events.append({"id":point.id,"owner":point.owner,"site":point.credited_site_id})

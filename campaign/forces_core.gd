extends "res://simulation/model.gd"

# Forces, part 1: units, combat, aircraft, drones, defensive works and the step loop. forces.gd adds logistics
# on top; everything else creates and preloads forces.gd.

const Battlefield = preload("res://campaign/battlefield.gd")
# One shared instance: each C# object GDScript drops waits for the .NET GC, which can crash Godot at exit.
static var _combat_kernel = preload("res://csharp/CombatKernel.cs").new()
const Breaching = preload("res://campaign/breaching.gd")
const Rail = preload("res://campaign/rail.gd")
const Landforms = preload("res://shared/landforms.gd")
const Atlas = preload("res://shared/campaign_atlas.gd")
const World = preload("res://shared/world.gd")
const Map = preload("res://shared/two_site_map.gd")
const ProductionData = preload("res://campaign/production_data.gd")
const Production = preload("res://campaign/production.gd")
const Fuel = preload("res://campaign/fuel.gd")
const Combat = preload("res://campaign/combat.gd")
const ElectronicWarfare = preload("res://campaign/electronic_warfare.gd")
const DroneTech = preload("res://campaign/drone_tech.gd")
const AntiAir = preload("res://campaign/anti_air.gd")
const Hauling = preload("res://campaign/hauling.gd")
const Research = preload("res://campaign/research.gd")
var research := {"blue":Research.new(),"red":Research.new()}

func technology(unit: Dictionary, id: String) -> bool:
	return research["red" if _enemies.has(unit.get("id","")) else "blue"].has(id)

const RANGE_EXTENDED_GUNS := ["artillery_105","artillery_155"]
const ARTILLERY_RANGE_FACTOR := 1.15

# Range Extension scales a gun's fire_range once; the flag keeps spawn, faction transfer and completion idempotent.
func _set_range_extension(unit: Dictionary, on: bool) -> void:
	if not RANGE_EXTENDED_GUNS.has(unit.get("variant","")) or bool(unit.get("range_extended",false)) == on: return
	unit.fire_range *= ARTILLERY_RANGE_FACTOR if on else 1.0/ARTILLERY_RANGE_FACTOR
	unit["range_extended"] = on

func research_buildings(side: String) -> Array:
	return _world_buildings.values() if side == "blue" else _enemies.values().filter(func(u): return u.get("structure",false))

func research_operational(side: String) -> bool:
	return research_buildings(side).any(func(b): return b.kind == "research_facility" and b.hp > 0.0 and float(b.build_remaining) <= 0.0)

func select_research(side: String, id: String) -> String:
	if side not in research: return "Unknown faction"
	if id != "" and not research_operational(side):
		return "Needs an operational Research Facility"
	return research[side].select(id)

# Apply each hit separately, so mixed attackers and overkill keep their true provenance.
func credit_research_damage(target: Dictionary, amount: float, source: String, source_side := "", infantry := false) -> void:
	if target.get("structure",false) or target.get("kind","") in ["rail_track","building"] or _world_buildings.has(target.get("id","")): return
	var attacker := _combatant(source)
	if source_side == "":
		if attacker.is_empty(): return
		source_side = "red" if _enemies.has(source) else "blue"
		infantry = attacker.get("kind","") == "rifle" and attacker.get("drone_role","") == ""
	var target_side := "red" if _enemies.has(target.get("id","")) else "blue"
	if source_side == target_side or _neutrals.has(target.get("id","")): return
	research[source_side].combat_score += minf(maxf(0.0,amount),maxf(0.0,float(target.hp)))*(2.0 if infantry else 1.0)

func equipment_items(unit: Dictionary) -> Array:
	var items: Array = unit.get("equipment",[]).duplicate()
	var sniper: String = unit.get("sniper_team","")
	if sniper != "" and not _combatant(sniper).is_empty() and "sniper" not in items: items.append("sniper")
	for pair: Array in [["javelin","javelin"],["sa7","stinger"],["ew","jammer"]]:
		if unit.get(pair[0],false) and pair[1] not in items: items.append(pair[1])
	return items

func equipment_price(unit: Dictionary, item: String) -> float:
	return Research.item_price(item)*(Combat.alive_members(unit) if item == "grenades" else 1)

func equipment_error(id: String, item: String) -> String:
	var unit: Dictionary = _combatant(id)
	if unit.get("variant","") != "infantry" or descending(unit): return "Select landed standard Infantry"
	if item not in Research.ITEMS: return "Unknown equipment"
	if not technology(unit,Research.ITEMS[item].node): return "Research "+Research.NODES[Research.ITEMS[item].node].name
	if unit.has("equipment_order"): return "Equipment training in progress"
	if float(unit.get("training_remaining",0.0)) > 0.0 or KITS.keys().any(func(k): return float(unit.get(k+"_training_remaining",0.0)) > 0.0): return "Squad training in progress"
	var items := equipment_items(unit)
	if item in items: return "Already equipped"
	if items.size() >= (2 if technology(unit,"capacity") else 1): return "All equipment slots occupied"
	if unit.destination != null: return "Stop the squad to equip"
	if not _equipment_depot(unit): return "Needs a staffed Barracks or Logistics Center within 100"
	var bank = _bank(unit,_enemies.has(id))
	if bank == null or bank.gold < equipment_price(unit,item): return "Not enough Gold"
	if item == "sniper" and bank.working_age_count() < 3: return "Needs 3 working-age personnel"
	return ""

func _equipment_depot(unit: Dictionary) -> bool:
	var side := "red" if _enemies.has(unit.id) else "blue"
	return research_buildings(side).any(func(b): return b.kind in ["barracks","logistics_center"] and b.hp > 0.0 and float(b.build_remaining) <= 0.0 and int(b.get("workers",20)) > 0 and unit.position.distance_to(b.position) <= 100.0)

func drone_operator(id: String, roster: Dictionary) -> Dictionary:
	if roster.has(id): return roster[id]
	for carrier: Dictionary in roster.values():
		for passenger: Dictionary in carrier.get("cargo",[]):
			if passenger.id == id:
				passenger.position = carrier.position
				return passenger
	return {}

func launch_carried_drone(carrier_id: String, role: String) -> String:
	var roster := _roster_of(carrier_id)
	var carrier: Dictionary = roster.get(carrier_id,{})
	var faction := "red" if is_same(roster,_enemies) else "blue"
	if not carrier.get("helicopter",false) or carrier.get("landed",false) or carrier.destination != null or not research[faction].has("airborne_drones"): return ""
	for passenger: Dictionary in carrier.get("cargo",[]):
		if not passenger.get("has_drone",false) or passenger.get("drone_size","small") != "small": continue
		passenger.position = carrier.position
		roster[passenger.id] = passenger
		var id := launch_drone(passenger.id,role)
		roster.erase(passenger.id)
		return id
	return ""

func purchase_equipment(id: String, item: String) -> String:
	var error := equipment_error(id,item)
	if error != "": return error
	var unit: Dictionary = _combatant(id)
	_bank(unit,_enemies.has(id)).spend(equipment_price(unit,item))
	if item == "sniper": _bank(unit,_enemies.has(id)).working_age -= 3.0
	unit["equipment_order"] = {"item":item,"remaining":0.0 if item != "sniper" and unit.get("equipment_trained",{}).has(item) else 30.0}
	return ""

func remove_equipment(id: String, item: String) -> String:
	var unit: Dictionary = controlled_units().get(id,{})
	if item == "sniper" and unit.get("sniper_team","") != "": return detach_sniper(unit.sniper_team)
	if unit.is_empty() or unit.destination != null or not _equipment_depot(unit): return "Stop near a Barracks or Logistics Center"
	if unit.has("equipment_order"): return "Finish equipment training first"
	if item == "sniper" and unit.get("sniper_team","") != "": return detach_sniper(unit.sniper_team)
	var items := equipment_items(unit)
	items.erase(item)
	unit["equipment"] = items
	unit.erase(item+"_ammo")
	if item == "javelin":
		unit.erase("javelin")
		unit.erase("secondary")
	if item == "stinger": unit.erase("sa7")
	if item == "jammer":
		unit.erase("ew")
		unit.erase("jamming")
	return "" # Provisional: discarded items have no refund; first-use training is retained.

func resupply_error(id: String) -> String:
	var unit: Dictionary = _roster_of(id).get(id,{})
	if unit.is_empty() or unit.destination != null or not _equipment_depot(unit): return "Stop near a Barracks or Logistics Center"
	var consumables := equipment_items(unit).filter(func(item): return item in ["grenades","javelin","stinger"])
	if consumables.is_empty(): return "No consumable equipment"
	if consumables.all(func(item): return int(unit.get(item+"_ammo",0)) >= (Combat.alive_members(unit) if item == "grenades" else 1)): return "Equipment already supplied"
	var bank = _bank(unit,_enemies.has(id))
	if bank == null or int(bank.stockpiles.get("advanced_munitions",0)) < 1: return "Needs 1 Advanced Munitions"
	return ""

func resupply_equipment(id: String) -> String:
	var error := resupply_error(id)
	if error != "": return error
	var unit: Dictionary = _roster_of(id)[id]
	if not _bank(unit,_enemies.has(id)).spend_stockpile({"advanced_munitions":1}): return "Needs 1 Advanced Munitions"
	for item: String in ["grenades","javelin","stinger"]:
		if item in equipment_items(unit): unit[item+"_ammo"] = Combat.alive_members(unit) if item == "grenades" else 1
	return ""

func attach_sniper(team_id: String, squad_id: String) -> String:
	var roster := _roster_of(team_id)
	var team: Dictionary = roster.get(team_id,{})
	var squad: Dictionary = roster.get(squad_id,{})
	if team.get("variant","") != "sniper_team" or squad.get("variant","") != "infantry": return "Select a Sniper Team and friendly Infantry"
	if team.position.distance_to(squad.position) > BOARD_REACH or descending(team) or descending(squad): return "Move within 12 of the infantry squad"
	if squad.has("equipment_order"): return "Squad equipment training in progress"
	if squad.get("sniper_team","") == team_id: return "Already attached"
	if equipment_items(squad).size() >= (2 if technology(squad,"capacity") else 1): return "All squad equipment slots occupied"
	detach_sniper(team_id)
	team["sniper_host"] = squad_id
	squad["sniper_team"] = team_id
	team.destination = null
	team.route = PackedVector2Array()
	return ""

func detach_sniper(team_id: String) -> String:
	var team := _combatant(team_id)
	if team.get("variant","") != "sniper_team": return "No Sniper Team"
	var host := _combatant(team.get("sniper_host",""))
	if host.get("sniper_team","") == team_id: host.erase("sniper_team")
	team.erase("sniper_host")
	team.destination = null
	team.route = PackedVector2Array()
	return ""

func attach_nearest_sniper_squad(team_id: String) -> String:
	var roster := _roster_of(team_id)
	var team: Dictionary = roster.get(team_id,{})
	if team.is_empty(): return "No Sniper Team"
	var squads: Array = roster.values().filter(func(u): return u.get("variant","") == "infantry" and u.position.distance_to(team.position) <= BOARD_REACH)
	squads.sort_custom(func(a,b): return a.position.distance_squared_to(team.position) < b.position.distance_squared_to(team.position))
	if squads.is_empty(): return "Move within 12 of friendly Infantry"
	return attach_sniper(team_id,squads[0].id)

func _step_sniper_teams() -> void:
	for roster: Dictionary in [_units,_enemies]:
		for team: Dictionary in roster.values():
			if team.get("variant","") != "sniper_team" or not team.has("sniper_host"): continue
			var host: Dictionary = roster.get(team.sniper_host,{})
			if host.is_empty():
				detach_sniper(team.id)
				continue
			if host.destination != null or team.position.distance_to(host.position) > 8.0:
				_assign_route(team,host.position+Vector2(-3,3))
			elif team.destination != null:
				team.destination = null
				team.route = PackedVector2Array()
			if host.has("focus"): team["focus"] = host.focus

func _step_infantry_equipment(delta: float) -> void:
	for roster: Dictionary in [_units,_enemies]:
		for unit: Dictionary in roster.values():
			if unit.get("variant","") != "infantry": continue
			var faction := "red" if is_same(roster,_enemies) else "blue"
			if research[faction].completed.is_empty() and not unit.has("equipment_order"): continue
			if unit.has("sniper_team") and not roster.has(unit.sniper_team): unit.erase("sniper_team")
			unit["equipment_slots"] = 2 if technology(unit,"capacity") else 1
			unit["mg_deployed"] = 0.0 if unit.destination != null else float(unit.get("mg_deployed",0.0))+delta
			if not unit.has("equipment_order") or unit.destination != null or not _equipment_depot(unit): continue
			unit.equipment_order.remaining -= delta
			if unit.equipment_order.remaining > 0.000001: continue
			var item: String = unit.equipment_order.item
			var sniper_id := ""
			if item == "sniper":
				for offset: Vector2 in [Vector2(-3,3),Vector2(3,3),Vector2(-3,-3),Vector2(3,-3)]:
					sniper_id = add_enemy_product("sniper_team",unit.position+offset) if is_same(roster,_enemies) else add_product("sniper_team",unit.position+offset)
					if sniper_id != "": break
				if sniper_id == "": continue # Wait for a passable deployment point.
				if unit.has("home_site_id"): roster[sniper_id]["home_site_id"] = unit.home_site_id
			unit.erase("equipment_order")
			if item == "sniper":
				attach_sniper(sniper_id,unit.id)
				continue
			unit["equipment_trained"] = unit.get("equipment_trained",{})
			unit.equipment_trained[item] = true
			if item == "machine_gun": unit["mg_deployed"] = 0.0
			if item == "javelin":
				equip_javelin(unit.id)
			elif item == "stinger": equip_sa7(unit.id)
			unit["equipment"] = equipment_items(unit)
			if item not in unit.equipment: unit.equipment.append(item)
			if item in ["grenades","javelin","stinger"]: unit[item+"_ammo"] = Combat.alive_members(unit) if item == "grenades" else 1

func infantry_damage_multiplier(shooter: Dictionary, target: Dictionary) -> float:
	var scale := 1.0
	if shooter.get("variant","") == "infantry":
		if technology(shooter,"cqb") and shooter.position.distance_to(target.position) <= direct_reach(shooter)*0.25: scale *= 1.25
		var deploy := maxf(1.0,3.0-float(shooter.get("training",0.0))*10.0)
		if "machine_gun" in shooter.get("equipment",[]) and float(shooter.get("mg_deployed",0.0)) >= deploy and target.get("kind","") == "rifle": scale *= 1.5
	if "body_armour" in target.get("equipment",[]) and shooter.get("kind","") == "rifle" and shooter.get("drone_role","") == "": scale *= 0.9
	return scale

func sniper_detection(unit: Dictionary) -> float:
	var factor := 1.0
	if unit.get("variant","") == "sniper_team" and combat_clock-float(unit.get("sniper_fired",-INF)) >= 5.0:
		factor = 0.5 if unit.get("destination") != null else 0.25
	if is_prone(unit) and float(unit.get("active_fire_until",-INF)) <= combat_clock:
		factor = minf(factor,Combat.PRONE_CONCEALMENT)
	return factor
var hauling := true # Cargo Trucks of the controlled side haul on their own; spectator games turn it off.
var haul_blocked := {} # building id -> seconds before a truck tries it again.
var _haul_wait := 0.0
var _next_cohort := 1
var _cohort_max_rem := {}
var controlled_side := "blue" # Development control perspective; faction rosters remain authoritative.
var home_site_id := ""
var controlled_buildings := {}
var site_economies := {} # site id -> economy, when several sites run at once.
var site_productions := {} # site id -> production, when linked for cache capture transfers.
var site_fuel := {} # site id -> {"seconds","empty"}: each site pays for and runs out of its own Fuel.
var linked_buildings: Array = [] # Site building dictionaries behind a merged world dictionary.

func _bank(unit: Dictionary, red: bool):
	return site_economies.get(unit.get("home_site_id",""),red_drone_economy if red else drone_economy)

func out_of_fuel(unit: Dictionary) -> bool:
	var home: String = unit.get("home_site_id","")
	if site_fuel.has(home): return site_fuel[home].empty
	return red_fuel_empty if _enemies.has(unit.get("id","")) else fuel_empty

func _burn_fuel(unit: Dictionary, used: float, red: bool) -> void:
	var home: String = unit.get("home_site_id","")
	if site_fuel.has(home): site_fuel[home].seconds += used
	elif red: red_vehicle_fuel_seconds += used
	else: vehicle_fuel_seconds += used

var derailed_trains: Array[String] = []
var launched_trains: Array[String] = []

func site_out_of_fuel(site_id: String, red := false) -> bool:
	if site_id != "" and site_fuel.has(site_id):
		return bool(site_fuel[site_id].get("empty", false))
	return red_fuel_empty if red else fuel_empty

func _burn_fuel_site(site_id: String, red: bool, used: float) -> void:
	if used <= 0.0:
		return
	if site_id != "" and site_fuel.has(site_id):
		site_fuel[site_id].seconds += used
	elif red:
		red_vehicle_fuel_seconds += used
	else:
		vehicle_fuel_seconds += used

func controlled_units() -> Dictionary:
	return _enemies if controlled_side == "red" else _units

func add_controlled_product(product: String, at: Vector2) -> String:
	var id := add_enemy_product(product,at) if controlled_side == "red" else add_product(product,at)
	if id == "" or home_site_id == "": return id
	var roster := controlled_units()
	var unit: Dictionary = roster[id]
	roster.erase(id)
	if not id.begins_with(home_site_id+"_"): id = home_site_id+"_"+id
	unit.id = id
	unit["home_site_id"] = home_site_id
	roster[id] = unit
	return id

func route_buildings(side := "") -> Dictionary:
	if side == "" or side == controlled_side:
		return controlled_buildings if controlled_side == "red" else _world_buildings
	# Opposing-site freight keeps running after the active view returns to the other faction.
	var out := {}
	for book: Dictionary in linked_buildings+[_world_buildings,controlled_buildings]:
		for id: String in book:
			if book[id].get("side","blue") == side: out[id] = book[id]
	return out

var ew_reports := {} # Approximate launch areas; never visual contacts or attack targets.
var radar_reports := {"blue":{},"red":{}} # Firing positions at shot time, never tracked contacts.

func emitting(unit: Dictionary) -> bool:
	return (unit.get("electronic_warfare",false) or unit.get("variant","") == "mobile_radar") and unit.get("ew_active",true) and float(unit.get("hp",0.0)) > 0.0

func radar_range(unit: Dictionary) -> float:
	if unit.get("variant","") != "mobile_radar" or not unit.get("ew_active",true) or float(unit.get("hp",0.0)) <= 0.0: return 0.0
	return maxf(0.0,float(unit.sight)*float(ProductionData.SETTINGS.mobile_radar_sight_multiplier))

func report_artillery_origin(battery: Dictionary) -> void:
	var side := "blue" if _enemies.has(battery.id) else "red"
	var observers: Dictionary = _units if side == "blue" else _enemies
	for observer: Dictionary in observers.values():
		var reach := radar_range(observer)
		if reach <= 0.0 or observer.position.distance_to(battery.position) > reach: continue
		radar_reports[side][battery.id] = {"position":battery.position,"radius":5.0/World.METRES_PER_UNIT,"remaining":maxf(0.1,float(ProductionData.SETTINGS.mobile_radar_report_seconds)),"radar":true}
		return

func step_radar_reports(delta: float) -> void:
	for side: String in radar_reports:
		for id: String in radar_reports[side].keys():
			radar_reports[side][id].remaining -= delta
			if radar_reports[side][id].remaining <= 0.0: radar_reports[side].erase(id)
const BATTERIES := {"mortar":190.0,"105mm":300.0,"M777":460.0}
# Trade trucks use half a Technical's live speed on each terrain.
const UNIT_SPEED := {"rifle": 48.0, "technical": 92.0, "armored_car": 65.0, "large_drone":120.0, "mortar":35.0,"105mm":28.0,"M777":24.0}
const UNIT_PREFIX := {"rifle": "R", "technical": "T", "armored_car": "AC", "large_drone":"D","mortar":"MOR","105mm":"105","M777":"777"}
const HILL_SIGHT_BONUS := 1.3 # Ground observers standing on a hill see this much farther.
const SIGHT := {"rifle":125.0, "technical":150.0, "armored_car":160.0, "large_drone":230.0,"mortar":100.0,"105mm":100.0,"M777":100.0}
const BURST_RADIUS := 40.0
# Infantry kits: one per squad. The Jammer's equipped flag is the unit's older "ew" field.
const KITS := {"javelin":"Javelin","sa7":"SA-7","jammer":"Jammer"}

static func has_kit(unit: Dictionary, kit: String) -> bool:
	return unit.get("ew" if kit == "jammer" else kit,false)

# The name of a different kit the squad carries or is training for, or "".
static func other_kit(unit: Dictionary, kit: String) -> String:
	var used := 0
	if unit.get("sniper_team","") != "": used += 1
	var label := "other equipment"
	for item: String in unit.get("equipment",[]):
		if item not in ["javelin","stinger","jammer"]: used += 1
	for other: String in KITS:
		if other != kit and (has_kit(unit,other) or float(unit.get(other+"_training_remaining",0.0)) > 0.0):
			used += 1
			label = KITS[other]
	if used >= int(unit.get("equipment_slots",1)): return label
	return ""

func jam_radius() -> float:
	return float(ProductionData.SETTINGS.get("jammer_radius",95.0))
var shell_effects: Array[Dictionary] = []
const ATTACHED_SIGHT := 180.0
const BUILDING_SIGHT := 200.0
const FIRE_RANGE := {"rifle": 100.0, "technical": 125.0, "armored_car": 136.0}
# Only these products take the ground range/damage cuts; UAV control and EW/AA do not.
const GROUND_WEAPON_PRODUCTS := ["infantry","sniper_team","engineer","technical","anti_armor","engineer_technical","bmp2","apc","bradley","abrams"]
const FIRE_DAMAGE := {"rifle": 12.0, "technical": 19.0, "armored_car": 24.0}
const SQUAD_HP := 200.0
const DIG_SECONDS := 4.0
const BREACH_SECONDS := {"minefield": 6.0, "wall": 10.0}
const MINE_DAMAGE := 75.0
const RAID_GOAL := Vector2(216, 258)
const RAID_SPAWNS := [Vector2(900, 250), Vector2(900, 330)]
const FACILITIES := [Rect2(144, 200, 64, 44), Rect2(228, 278, 64, 44)]
const ASSEMBLY_POINTS := [Vector2(183, 260), Vector2(295, 310)]
const MAX_SLICE := 0.125

var field := Battlefield.new()
var rail := Rail.new()
var terrain_district := "central"
# Theatre mode: positions are in the shared World frame spanning all three
# districts. Encounters keep the default single-district local frame.
var theatre := false
var drone_economy = null
var red_drone_economy = null
# Theatre combat resolves discrete volleys at the same damage per second as the
# continuous encounter model, so each volley is a shot event for presentation.
const FIRE_INTERVAL := 0.8
const ENEMY_DAMAGE := 60.0 # An enemy squad matches an infantry squad: 12 x 4 x 1.25.
const ENEMY_REACH := 95.0 # Before range_scale().
var shots: Array[Dictionary] = []
# Direct-fire projectiles in flight (theatre): damage and suppression land on arrival.
var rounds: Array[Dictionary] = []
var combat_clock := 0.0
var commander_best_kills := 0 # Most kills any Commander has reached; the army-wide formation unlocks read this.
var player_kills := 0 # Global enemy formation kills; independent of individual XP eligibility.
var combat_rng := RandomNumberGenerator.new()
var raiding := false
var raid_status := "Ready"
var _enemies: Dictionary = {}
var _neutrals: Dictionary = {}
var _visible: Dictionary = {}
var _visible_buildings: Dictionary = {}
var _remembered: Dictionary = {}
var _world_buildings: Dictionary = {}
var destroyed_buildings: Array[String] = []
var destroyed_building_events: Array[Dictionary] = []
var lost_claims: Array[Dictionary] = [] # Destroyed mines; Mining.step frees their deposits.
var _next_number := 1
var hostile_buildings := {}
const SABOTAGE_SECONDS := 6.0
# Armor classes from the design sheets: the share of incoming damage each blocks.
# A weapon's armor penetration ignores that share of the armor (50% AP halves it).
const ARMOR_BLOCK := {"unarmored":0.0, "light armor":0.25, "medium armor":0.5, "heavy armor":0.75}
const SMOKE_RADIUS := 14.4 # map units (60 m)
const SMOKE_SECONDS := 8.0
const SHELL_LIFE := 0.55
const HE_EDGE := 0.4 # Share of full damage at the edge of the blast.


static func armor_factor(armor: float, penetration: float) -> float:
	return 1.0 - armor * (1.0 - clampf(penetration, 0.0, 1.0))


# Target types (user rule, 2026-11-13): a weapon is fully effective against its
# listed target types and half as effective against anything else. This
# multiplies with armor. Classes: "infantry", "unarmored" (soft vehicles and
# guns) and "armored" (any vehicle with armor).
const OFF_TARGET := 0.5
const ENEMY_TARGETS := ["infantry","unarmored"] # Enemy rifles, as the infantry sheet.


# Sheet wording, one comma-separated item at a time: "Infantry, unarmored targets,
# armored with upgrades" -> infantry and unarmored (items needing upgrades do not
# count yet); "Armor" or "Armored vehicles" -> armored; "All types" -> all.
# Buildings use their armor value to determine their target class.
static func parse_targets(text: String) -> Array:
	var classes := []
	for item: String in text.to_lower().replace(";",",").replace(" and ",",").split(","):
		if item.contains("with upgrade"):
			continue
		if item.contains("all type") or item.strip_edges() == "all":
			return ["all"]
		var found := []
		if item.contains("infantry"):
			found.append("infantry")
		if item.contains("unarmored") or item.contains("soft"):
			found.append("unarmored")
		elif item.contains("armor"):
			found.append("armored")
		for c in found:
			if not classes.has(c):
				classes.append(c)
	return classes


# Production buildings and enemy structures: no armor, and no weapon is off-target against them.
static func is_building(unit: Dictionary) -> bool:
	return unit.get("structure",false) or ProductionData.BUILDINGS.has(unit.get("kind",""))

static func target_class(unit: Dictionary) -> String:
	if is_building(unit):
		return "building"
	if unit.kind == "rifle":
		return "infantry"
	if unit.get("armor",1.0 if unit.kind == "armored_car" else 0.0) > 0.0:
		return "armored"
	return "unarmored"


# Empty `targets` means a unit without sheet data: no target-type modifier.
static func type_factor(targets: Array, victim: Dictionary) -> float:
	if targets.is_empty() or targets.has("all") or targets.has(target_class(victim)) or is_building(victim):
		return 1.0
	return OFF_TARGET


func _init() -> void:
	Battlefield.road_cells.clear() # Built roads belong to one game.
	Battlefield.main_roads.clear()
	Battlefield.paved_cells.clear()
	Battlefield.bridge_cells.clear()
	Battlefield.pipe_cells.clear()
	Battlefield.road_revision += 1
	Battlefield.pipe_revision += 1
	works_revision += 1
	super(false)
	combat_rng.seed = 20261114


func _unit(id: String, kind: String, at: Vector2) -> Dictionary:
	return {
		"id": id, "kind": kind, "position": at, "destination": null,
		"route": PackedVector2Array(), "speed": UNIT_SPEED[kind],
		"hp": SQUAD_HP, "max_hp": SQUAD_HP, "dug_in": false,
		"dig_remaining": 0.0, "cover": "Open", "has_drone": false, "drone_active": false,
		"engineer":false, "breach_cell":null, "breach_remaining":0.0,
		"ew":false, "jamming":false, "reload":0.0,
		"special_forces":false, "spotted":false, "sabotage_cell":null, "sabotage_left":0.0,
		"watch_direction":Vector2.LEFT, "drones":{}, "drone_role":""
	}

# Engagement and observation scale (user, 2026-11-14: "cut all engagement ranges and
# observation windows in half"). Workbook Game Placeholders "Range and observation scale".
# Applies in the theatre to every direct-fire range and every sight radius, both sides,
# buildings and drone sensors. Artillery range and the drone flight leash are unchanged.
func range_scale() -> float:
	return float(ProductionData.SETTINGS.get("range_scale",0.5)) if theatre else 1.0


func ground_weapon_range_scale() -> float:
	return float(ProductionData.SETTINGS.get("ground_weapon_range_scale",0.6)) if theatre else 1.0


func ground_weapon_damage_scale() -> float:
	return float(ProductionData.SETTINGS.get("ground_weapon_damage_scale",0.8)) if theatre else 1.0


# Theatre pace (user, 2026-11-14: "everything is a little too fast"): movement of
# every formation except ISR/explosive drones, and the direct-fire rate. Per-hit damage is unchanged,
# so halving the attack speed halves damage per second.
func move_scale() -> float:
	return float(ProductionData.SETTINGS.get("move_scale",0.5)) if theatre else 1.0


# Separate from the common pace: foot infantry/mortar crews and UAVs keep their speeds.
# Apply at movement time so terrain speeds, existing units and workbook reloads agree.
func vehicle_move_scale(unit: Dictionary) -> float:
	if not theatre or unit.get("drone_role","") != "":
		return 1.0
	if unit.get("aircraft",false) or unit.get("move_kind",unit.kind) in ["technical","armored_car","105mm","M777"]:
		return float(ProductionData.SETTINGS.get("vehicle_move_scale",0.8))
	return 1.0


func fire_interval() -> float:
	return FIRE_INTERVAL/maxf(float(ProductionData.SETTINGS.get("attack_scale",0.5)),0.01) if theatre else FIRE_INTERVAL

func building_sight() -> float:
	return BUILDING_SIGHT*range_scale()

func attached_sight() -> float:
	return ATTACHED_SIGHT*range_scale()

func base_sight(kind: String) -> float:
	return float(SIGHT.get(kind,100.0))*range_scale()

func set_world_buildings(buildings: Dictionary) -> void:
	controlled_buildings = buildings
	if controlled_side == "red":
		_world_buildings = {}
		for building: Dictionary in buildings.values(): add_enemy_structure(building)
	else:
		_world_buildings = buildings
	rail.sync_stations(buildings)
	_update_observations()

func add_unit(kind: String, at: Vector2, prefix := "", observe := true) -> String:
	var special := kind == "special_forces"
	if special:
		kind = "rifle"
	if kind == "scout":
		kind = "large_drone"
	if not UNIT_SPEED.has(kind) or not _in_bounds(at):
		return ""
	if kind != "large_drone" and (not _passable(at,kind) or field.wall_at(at)):
		return ""
	var id := "%s-%02d" % ["SF" if special else (prefix if prefix != "" else UNIT_PREFIX[kind]), _next_number]
	if home_site_id != "": id = home_site_id+"_"+id
	_next_number += 1
	_units[id] = _unit(id, kind, at)
	if home_site_id != "": _units[id]["home_site_id"] = home_site_id
	_units[id]["xp"] = 0.0 # Player companies start at Level 1 (`campaign/combat.gd`).
	_units[id]["training"] = 0.0 # Domestic training accuracy bonus; 0 until Barracks training exists.
	if special:
		_units[id].special_forces = true
		_units[id].max_hp = 80.0
		_units[id].hp = 80.0
	configure_basic_ammo(_units[id], "blue")
	_update_cover()
	if observe: _update_observations()
	return id


func add_neutral_truck(id: String, at: Vector2, health: float) -> bool:
	var staged_off_map := theatre and at.x >= -70.0 and at.x < 0.0 \
		and absf((at.y-303.0)+0.232*at.x) <= 3.0
	if id == "" or _neutrals.has(id) or _units.has(id) or _enemies.has(id) \
			or (not _in_bounds(at) and not staged_off_map) or health <= 0.0:
		return false
	_neutrals[id] = {"id":id,"kind":"delivery_truck","move_kind":"technical","position":at,
		"destination":null,"route":PackedVector2Array(),"speed":convoy_speed(),
		"home_position":at,"hp":health,"max_hp":health,"armor":0.0,"reload":0.0,"watch_direction":Vector2.LEFT,
		"delivery_state":"idle","order_id":""}
	configure_truck_speed(_neutrals[id])
	_update_observations()
	return true


# A red delivery truck (enemy commander trade, `Diplomacy` with side "red"): a red
# formation that blue can see and shoot. It may wait off the east map edge.
func add_enemy_truck(id: String, at: Vector2, health: float) -> bool:
	if id == "" or _enemies.has(id) or _units.has(id) or health <= 0.0:
		return false
	var truck := _unit(id,"technical",at)
	truck.merge({"kind":"delivery_truck","move_kind":"technical","hp":health,"max_hp":health,"armor":0.0,
		"members":1,"unarmed":true,"home_position":at,"delivery_state":"idle","order_id":"","speed":convoy_speed()},true)
	configure_truck_speed(truck)
	_enemies[id] = truck
	_update_observations()
	return true

static func convoy_speed() -> float:
	var movement: Array = ProductionData.PRODUCTS.technical.sheet.get("movement",[])
	return float(movement[1])/ProductionData.SHEET_UNITS_PER_MAP_UNIT*0.5 if movement.size() >= 3 else UNIT_SPEED.technical*0.5

static func configure_truck_speed(truck: Dictionary) -> void:
	truck.speed = convoy_speed()
	truck.erase("terrain_speed")
	var movement: Array = ProductionData.PRODUCTS.technical.sheet.get("movement",[])
	if movement.size() >= 3:
		truck.terrain_speed = {"Road":float(movement[0])/ProductionData.SHEET_UNITS_PER_MAP_UNIT*0.5,
			"Woods":float(movement[2])/ProductionData.SHEET_UNITS_PER_MAP_UNIT*0.5}


# Spawn a produced unit from the design sheet: simulation kind plus its formation
# size and health, engineer flag or attached drone.
func add_product(product: String, at: Vector2, crew_only := false) -> String:
	var spec: Dictionary = ProductionData.PRODUCTS.get(product,{})
	if spec.is_empty() or spec.get("pending",false):
		return ""
	if spec.has("carrier") and not crew_only:
		return _add_mortar_carrier(product,spec,at)
	var sim: Dictionary = spec.sim
	var id := add_unit(sim.kind,at,String(AIRCRAFT_PREFIX.get(product,"")) if sim.get("aircraft",false) else "")
	if id == "":
		return ""
	var unit: Dictionary = _units[id]
	unit.hp = spec.health
	unit.max_hp = spec.health
	unit["variant"] = product
	if product == "mobile_radar":
		unit["unarmed"] = true
		unit["ew_active"] = true # Radar On/Off shares the EW emission switch.
	if product == "sniper_team": unit["equipment"] = ["sniper"]
	unit["members"] = spec.members
	unit["fuel_scale"] = float(spec.get("fuel_scale",1.0))
	var weapon_range_scale := ground_weapon_range_scale() if GROUND_WEAPON_PRODUCTS.has(product) else 1.0
	var weapon_damage_scale := ground_weapon_damage_scale() if GROUND_WEAPON_PRODUCTS.has(product) else 1.0
	# Sheet range and observation use ~4 sheet units per map unit.
	unit["fire_range"] = float(spec.sheet.range)/ProductionData.SHEET_UNITS_PER_MAP_UNIT 		* (1.0 if sim.get("artillery",false) or sim.get("drone",false) else range_scale()) # Drone squads: range is the flight leash.
	unit.fire_range *= weapon_range_scale
	_set_range_extension(unit,research["blue"].has("artillery_range"))
	# Sheet attack is per member: damage per second = members x attack x shots per second.
	unit["dps"] = spec.members*float(spec.sheet.attack)*float(spec.sheet.shots_per_second)*weapon_damage_scale
	unit["sight"] = float(spec.sheet.observation)/ProductionData.SHEET_UNITS_PER_MAP_UNIT*range_scale()
	unit["armor"] = float(ARMOR_BLOCK.get(spec.sheet.armor,0.0))
	unit["armor_pen"] = float(spec.sheet.armor_pen)/100.0
	unit["targets"] = parse_targets(spec.sheet.targets)
	if spec.sheet.has("accuracy"):
		unit["accuracy"] = float(spec.sheet.accuracy)/100.0
	unit["suppress_weight"] = float(spec.sheet.get("suppression",1.0))
	if sim.get("aircraft",false):
		# Manned aircraft: fly over any ground, burn extra Fuel, rearm and repair on their factory pad. No weapons yet.
		unit["aircraft"] = true
		unit["unarmed"] = true
		unit["landing"] = String(spec.get("landing",""))
		unit["helicopter"] = bool(spec.get("helicopter",false))
		unit["ammo"] = spec.get("ammo",{}).duplicate()
		unit["ammo_max"] = spec.get("ammo",{}).duplicate()
		if product == "f18" and research["blue"].has("jet_payload"):
			unit.ammo_max["bombs"] = int(unit.ammo_max.get("bombs",2))+2
			unit.ammo["bombs"] = unit.ammo_max["bombs"]
		unit["landed"] = true
		unit["rearm"] = 0.0
		unit["weapons"] = _aircraft_weapons(spec)
		unit["weapon_cd"] = {}
	if spec.sheet.has("secondary"):
		var second: Dictionary = spec.sheet.secondary
		unit["secondary"] = {"dps":spec.members*float(second.attack)*float(second.shots_per_second)*weapon_damage_scale,
			"range":float(second.range)/ProductionData.SHEET_UNITS_PER_MAP_UNIT*range_scale()*weapon_range_scale,"targets":parse_targets(second.targets)}
	if sim.get("aircraft",false):
		unit.erase("secondary") # Aircraft fire through their own weapon list, not the ground-unit sheet fields.
		unit.erase("dps")
	if sim.get("artillery",false):
		unit["gun_deployment"] = 0.0 # Packed until an explicit Lay Guns order.
		unit["gun_action"] = ""
		# One HE salvo from every surviving gun per reload; smoke uses the same reload.
		unit["artillery"] = {"salvo":spec.members*float(spec.sheet.attack),"reload":1.0/float(spec.sheet.shots_per_second),
			"blast":float(sim.blast_m)/World.METRES_PER_UNIT}
		if product.begins_with("mortar_"):
			_march_as_infantry(unit)
			unit["move_kind"] = "rifle" # The crew travels on foot, including rough ground.
			unit.fire_range = float(ProductionData.PRODUCTS.abrams.sheet.range)*float(spec.sheet.range_multiplier)/ProductionData.SHEET_UNITS_PER_MAP_UNIT
			unit.artillery.salvo = float(ProductionData.PRODUCTS[spec.damage_ref].sheet.attack)*float(spec.sheet.attack_multiplier)
			unit.artillery.blast = float(spec.sheet.blast_m)/World.METRES_PER_UNIT
			unit.artillery["dispersion_m"] = Vector2(spec.sheet.dispersion_inner_m,spec.sheet.dispersion_outer_m)
			unit.artillery["lay_seconds"] = float(spec.sheet.lay_seconds)
			unit.artillery["recover_seconds"] = float(spec.sheet.recover_seconds)
	# Sheet movement is [road, open plain, forest] in sheet units per second (same ~4 per map unit
	# as range). It replaces the kind's built-in speed; terrain with no sheet column (rivers,
	# mountains) keeps the old terrain factor applied to the open-plain speed.
	if spec.sheet.has("movement"):
		var move: Array = spec.sheet.movement
		unit["terrain_speed"] = {"Road":float(move[0])/ProductionData.SHEET_UNITS_PER_MAP_UNIT,
			"Woods":float(move[2])/ProductionData.SHEET_UNITS_PER_MAP_UNIT}
		unit.speed = float(move[1])/ProductionData.SHEET_UNITS_PER_MAP_UNIT
	if sim.get("builder",false):
		unit["builder"] = true
	if sim.get("miner",false):
		unit["miner"] = true
	if sim.get("breacher",false):
		unit["breacher"] = true
	if sim.get("cargo_truck",false):
		unit["cargo_truck"] = true
		unit["freight"] = {}
	if sim.get("builder",false) or sim.get("miner",false) or sim.get("breacher",false) or sim.get("cargo_truck",false):
		unit["unarmed"] = true
	if sim.get("electronic_warfare",false):
		unit["electronic_warfare"] = true
		unit["ew_active"] = true
		unit["unarmed"] = true
	if sim.get("anti_air",false):
		unit["anti_air"] = true
		unit["unarmed"] = true # Its missile is handled separately from ground gunfire.
	if sim.get("electronic_warfare",false) or sim.has("drone_size"):
		# EW vehicles and UAS Teams match a Technical on every terrain (user, 2026-11-15).
		var technical: Dictionary = ProductionData.PRODUCTS.technical.sheet
		unit.erase("terrain_speed")
		unit.speed = UNIT_SPEED.technical
		if technical.has("movement"):
			unit["terrain_speed"] = {"Road":float(technical.movement[0])/ProductionData.SHEET_UNITS_PER_MAP_UNIT,
				"Woods":float(technical.movement[2])/ProductionData.SHEET_UNITS_PER_MAP_UNIT}
			unit.speed = float(technical.movement[1])/ProductionData.SHEET_UNITS_PER_MAP_UNIT
	if sim.get("anti_armor",false):
		unit["anti_armor"] = true
	if sim.get("commander",false):
		unit["commander_officer"] = true
		unit["unarmed"] = true
	if sim.get("engineer",false):
		specialize_engineer(id)
	if sim.get("drone",false):
		# The squad carries an ISR and an explosive drone and flies them with launch_drone(). It has no
		# weapon of its own (the sheet's FPV drone is the explosive drone). Its own sight equals an infantry
		# squad's (user, 2026-11-14); the ISR drone adds sight while it is up.
		unit.has_drone = true
		unit["unarmed"] = true
		if sim.has("drone_size"):
			# A UAS Team (Medium / Long Range) keeps its sheet sight and flies only its own size of UAV; its
			# attack drone does the team's sheet attack, armor penetration and area of effect.
			unit["drone_size"] = sim.drone_size
			unit["drone_attack"] = float(spec.sheet.attack)
			unit["drone_blast"] = float(spec.sheet.get("aoe",0.0))/ProductionData.SHEET_UNITS_PER_MAP_UNIT
		else:
			unit["sight"] = float(ProductionData.PRODUCTS.infantry.sheet.observation)/ProductionData.SHEET_UNITS_PER_MAP_UNIT*range_scale()
	configure_basic_ammo(unit, "blue")
	_update_observations() # The sheet's sight applies from the first tick.
	return id

func equip_javelin(id: String) -> bool:
	if not _units.has(id) and not _enemies.has(id):
		return false
	var unit: Dictionary = _units.get(id,_enemies.get(id,{}))
	if unit.get("variant","") != "infantry" or other_kit(unit,"javelin") != "":
		return false
	var upgrade: Dictionary = ProductionData.JAVELIN_UPGRADE
	unit["javelin"] = true
	if technology(unit,"specialist"): unit["javelin_ammo"] = 1
	unit["secondary"] = {
		"dps":float(upgrade.attack)*float(upgrade.shots_per_second)*ground_weapon_damage_scale(),
		"range":float(upgrade.range)/ProductionData.SHEET_UNITS_PER_MAP_UNIT*range_scale()*ground_weapon_range_scale()*(1.0+float(unit.get("training",0.0))),
		"targets":parse_targets(upgrade.targets),
		"armor_pen":float(upgrade.armor_pen)/100.0,
	}
	unit["sight"] = maxf(float(unit.get("sight",0.0)),
		float(upgrade.observation)/ProductionData.SHEET_UNITS_PER_MAP_UNIT*range_scale())
	_update_observations()
	return true

# Armored Personnel Carrier (user, 2026-11-18). Infantry companies board by walking within BOARD_REACH of a
# friendly APC and leave the roster until unloaded: carried companies cannot be seen, hit or fire. Capacity is
# counted in living members. Boarding and unloading are instant. If the APC dies its passengers spill out at
# its last position, each company losing half its remaining strength. Both factions use these rules (a red commander
# boards and unloads through the same functions); the Chinook uses them too but only while landed.
const BOARD_REACH := 12.0
const UNLOAD_RADIUS := 9.0

# The roster a unit belongs to, and the one it fights.
func _roster_of(id: String) -> Dictionary:
	return _enemies if _enemies.has(id) else _units

func transport_capacity(apc: Dictionary) -> int:
	return int(apc.get("capacity",ProductionData.PRODUCTS.get(apc.get("variant",""),{}).get("capacity",0)))

const AIRLIFT_VEHICLES := ["technical","anti_armor","engineer_technical","ew_vehicle"]

static func is_vehicle_payload(unit: Dictionary) -> bool:
	return unit.get("variant","") in AIRLIFT_VEHICLES

func transport_load(apc: Dictionary) -> int:
	var used := 0
	for passenger: Dictionary in apc.get("cargo",[]):
		if is_vehicle_payload(passenger): return transport_capacity(apc)
		used += Combat.alive_members(passenger)
	return used

func boarding_error(passenger_id: String, apc_id: String) -> String:
	var roster := _roster_of(passenger_id)
	var passenger: Dictionary = roster.get(passenger_id,{})
	var apc: Dictionary = roster.get(apc_id,{}) # A transport only takes its own side's companies.
	if passenger.is_empty() or apc.is_empty() or passenger_id == apc_id:
		return "Nothing to board"
	var capacity := transport_capacity(apc)
	if capacity <= 0:
		return "Not a transport"
	if apc.get("aircraft",false) and not apc.get("landed",false):
		return "The %s must land first" % _air_name(apc)
	if descending(passenger):
		return "Still under canopy"
	if passenger.kind != "rifle" and not passenger.get("variant","").begins_with("mortar_"):
		if apc.get("variant","") != "chinook": return "Only infantry can board"
		if not technology(apc,"vehicle_airlift"): return "Research Chinook Vehicle Transport"
		if not is_vehicle_payload(passenger): return "Chinook carries only light Technical formations"
		if not passenger.get("cargo",[]).is_empty() or not Rail.clean_freight(passenger.get("freight",{})).is_empty(): return "Empty the vehicle before loading"
		if not apc.get("cargo",[]).is_empty(): return "Chinook payload occupied: unload first"
	# Drone Infantry rides too (user, 2026-11-28), once its UAVs are home.
	if not passenger.drones.is_empty():
		return "Recover its UAVs before boarding"
	if apc.get("cargo_truck",false):
		# A Cargo Truck carries infantry or goods, never both (user, 2026-11-28: squads ride in trucks).
		if is_commander(passenger_id):
			return "A Commander cannot ride in a Cargo Truck"
		if not Rail.clean_freight(apc.get("freight",{})).is_empty():
			return "The truck is carrying goods"
	if transport_load(apc)+Combat.alive_members(passenger) > capacity:
		return "%s full (%d/%d)" % ["Truck" if apc.get("cargo_truck",false) else "APC",transport_load(apc),capacity]
	return ""

# Order a company to board: it walks to the APC and boards on arrival (instantly when already in reach).
func submit_board(passenger_id: String, apc_id: String) -> String:
	var error := boarding_error(passenger_id,apc_id)
	if error != "":
		return error
	var roster := _roster_of(passenger_id)
	var passenger: Dictionary = roster[passenger_id]
	var apc: Dictionary = roster[apc_id]
	if apc.get("cargo_truck",false):
		submit_stop(apc_id) # Wait for the squad: ends automatic hauling and any empty run.
	if passenger.has("artillery"): submit_gun_order(passenger_id,"recover")
	if passenger.position.distance_to(apc.position) <= BOARD_REACH and passenger.get("gun_action","") == "":
		_board(passenger_id,apc_id)
		return ""
	if not (_assign_route(passenger,apc.position) if _enemies.has(passenger_id) else submit_move(passenger_id,apc.position)):
		return "No route to the APC"
	passenger["boarding"] = apc_id
	return ""

func _board(passenger_id: String, apc_id: String) -> void:
	var roster := _roster_of(passenger_id)
	var passenger: Dictionary = roster[passenger_id]
	passenger.erase("boarding")
	if passenger.has("artillery"):
		passenger["gun_deployment"] = 0.0
		passenger["gun_action"] = ""
		passenger.erase("fire_mission")
	passenger.destination = null
	passenger.route = PackedVector2Array()
	passenger.erase("focus")
	passenger.erase("suppress_at")
	passenger.dug_in = false
	passenger.dig_remaining = 0.0
	if not roster[apc_id].has("cargo"):
		roster[apc_id]["cargo"] = []
	roster[apc_id].cargo.append(passenger)
	roster.erase(passenger_id)
	_update_cover()
	_update_observations()

func _step_boarding() -> void:
	for roster: Dictionary in [_units,_enemies]:
		for id: String in roster.keys():
			var passenger: Dictionary = roster.get(id,{})
			if not passenger.has("boarding"):
				continue
			var apc_id: String = passenger.boarding
			if boarding_error(id,apc_id) != "":
				passenger.erase("boarding")
			elif passenger.has("artillery") and (float(passenger.get("gun_deployment",0.0)) > 0.0 or passenger.get("gun_action","") != ""):
				continue # The crew packs its guns before walking or boarding.
			elif passenger.position.distance_to(roster[apc_id].position) <= BOARD_REACH:
				_board(id,apc_id)
			elif passenger.destination == null:
				if not (_assign_route(passenger,roster[apc_id].position) if roster == _enemies else submit_move(id,roster[apc_id].position)):
					passenger.erase("boarding")
				else:
					passenger["boarding"] = apc_id

# Drop every carried company on open ground around the APC.
func unload(apc_id: String, passenger_id := "") -> String:
	var roster := _roster_of(apc_id)
	var apc: Dictionary = roster.get(apc_id,{})
	if apc.is_empty() or apc.get("cargo",[]).is_empty():
		return "Nothing to unload"
	for passenger: Dictionary in apc.cargo:
		if not is_vehicle_payload(passenger): continue
		if not apc.get("landed",false): return "Land the Chinook before unloading vehicles"
		if not vehicle_drop_position(passenger,apc.position).is_finite(): return "No passable vehicle drop point nearby"
	if apc.get("aircraft",false) and not apc.get("landed",false):
		var faction := "red" if is_same(roster,_enemies) else "blue"
		if not research[faction].has("raider"):
			return "Order a paradrop, or land first" if ProductionData.PRODUCTS.get(apc.get("variant",""),{}).get("paradrop",false) else "Land the Chinook before unloading"
		var rope: bool = apc.get("helicopter",false) and apc.destination == null and research[faction].has("raider") and (_terrain(apc.position) != "Woods" or research[faction].has("fast_rope"))
		if not rope: return "Order a paradrop, or land first" if ProductionData.PRODUCTS.get(apc.get("variant",""),{}).get("paradrop",false) else "Hover with Raider Training (Fast-Rope required in woodland), or land"
	if apc.get("cargo",[]).any(func(p): return not p.get("drones",{}).is_empty()): return "Recover passenger UAVs before unloading"
	var cargo: Array = apc.cargo
	if passenger_id != "":
		var picked := cargo.filter(func(p): return p.id == passenger_id)
		if picked.is_empty():
			return "Not aboard"
		cargo = picked
		apc.cargo = apc.cargo.filter(func(p): return p.id != passenger_id)
	else:
		apc.cargo = []
	_place_cargo(cargo,apc.position,1.0,roster)
	if apc.get("variant","") == "mortar_technical":
		apc["immobile"] = true # 120 mm carriers stay where their team dismounted (first version).
	return ""

func vehicle_drop_position(passenger: Dictionary, at: Vector2) -> Vector2:
	var movement_kind: String = passenger.get("move_kind",passenger.kind)
	for ring in [1.0,1.6,2.2,0.0]:
		for spoke in (1 if ring == 0.0 else 8):
			var candidate: Vector2 = at+Vector2.from_angle(TAU*spoke/8.0+0.7)*UNLOAD_RADIUS*ring
			if _in_bounds(candidate) and _passable(candidate,movement_kind) and not field.wall_at(candidate): return candidate
	return Vector2.INF

func _place_cargo(cargo: Array, at: Vector2, remaining_strength: float, roster: Dictionary = _units) -> void:
	var count := cargo.size()
	for index in count:
		var passenger: Dictionary = cargo[index]
		var angle := TAU*float(index)/maxf(count,1)+0.7
		var spot := at
		if is_vehicle_payload(passenger):
			spot = vehicle_drop_position(passenger,at)
			if not spot.is_finite(): continue # A crash with no nearby vehicle-passable ground loses its vehicle cargo.
		else:
			for ring in [1.0,1.6,2.2]:
				var candidate: Vector2 = at+Vector2.from_angle(angle)*UNLOAD_RADIUS*ring
				if _in_bounds(candidate) and _passable(candidate,"rifle") and not field.wall_at(candidate):
					spot = candidate
					break
		passenger.position = spot
		passenger.destination = null
		passenger.route = PackedVector2Array()
		passenger.hp = maxf(1.0,float(passenger.hp)*remaining_strength)
		roster[passenger.id] = passenger
	_update_cover()
	_update_observations()

# Called once per world step: spill the cargo of any transport that was destroyed.
func _eject_from_destroyed(before: Dictionary) -> void:
	for id: String in before:
		var roster: Dictionary = _enemies if before[id].red else _units
		if not roster.has(id): # Review F1: riders a shoot-down or an unload already placed are not dropped again.
			_place_cargo(before[id].cargo.filter(func(p): return not roster.has(p.id)),before[id].position,0.5,roster)

func _transport_snapshot() -> Dictionary:
	var out := {}
	for roster: Dictionary in [_units,_enemies]:
		for unit: Dictionary in roster.values():
			if not unit.get("cargo",[]).is_empty():
				out[unit.id] = {"position":unit.position,"cargo":unit.cargo,"red":is_same(roster,_enemies)}
	return out

# Aircraft (planning/air-units.md). Both factions use the same rules. "Return to base" flies to the nearest operational
# factory of the aircraft's own kind, lands on its pad, and then repairs and rearms. Any move order takes off again.
# Aircraft weapons, ranges scaled like every direct-fire range. Guns fire continuously (damage per
# second x accuracy), missiles and bombs one at a time from stored ammo. "air" weapons may engage UAVs and aircraft.
func _aircraft_weapons(spec: Dictionary) -> Array:
	var weapons := []
	for w: Dictionary in spec.get("weapons",[]):
		weapons.append({"id":w.id,"kind":w.kind,"attack":float(w.attack),"rate":float(w.rate),"interval":1.0/float(w.rate),
			"range":float(w.range)/ProductionData.SHEET_UNITS_PER_MAP_UNIT*range_scale(),"targets":parse_targets(w.targets),
			"pen":float(w.get("pen",0.0))/100.0,"accuracy":float(w.get("accuracy",100.0))/100.0,"ammo":String(w.get("ammo","")),
			"blast":float(w.get("blast_m",0.0))/World.METRES_PER_UNIT,"air":bool(w.get("air",false))})
	return weapons

static func is_air(unit: Dictionary) -> bool:
	return unit.get("kind","") == "large_drone"

# May this weapon engage this target? Helicopter weapons are ground-only; "air" weapons also hit UAVs and aircraft.
func _weapon_can_hit(weapon: Dictionary, target: Dictionary) -> bool:
	if is_air(target):
		return weapon.air
	if weapon.kind == "missile":
		return target_class(target) == "armored" or is_building(target) or _world_buildings.has(target.id)
	return true

# Can this aircraft's side see `target` now? (Blue: the shared observation; red: its own sight.)
func _air_sees(unit: Dictionary, target: Dictionary) -> bool:
	if _enemies.has(unit.id):
		return red_sees(target)
	return _visible.has(target.id) or _visible_buildings.has(target.id)

# Hostile things an aircraft may attack: the opposing formations and, for red aircraft, blue's buildings.
func _air_pool(unit: Dictionary) -> Array:
	var red := _enemies.has(unit.id)
	if _air_pools != null and _air_pools.has(red):
		return _air_pools[red]
	var pool: Array = _units.values()+_world_buildings.values().filter(func(b): return b.get("side","blue") == "blue") if red else _enemies.values()
	if _air_pools != null:
		_air_pools[red] = pool
	return pool

# Side -> _air_pool, shared during one _aircraft_combat pass only. Cleared on any kill: a kill removes drones
# and can spill a transport's passengers into a roster.
var _air_pools: Variant = null

# The pool targets within the aircraft's longest weapon range, in pool order: one C# call per aircraft per pass.
func _air_near(unit: Dictionary) -> Array:
	var pool := _air_pool(unit)
	if _air_pools == null: return pool
	var key := "near:"+String(unit.id)
	if _air_pools.has(key): return _air_pools[key]
	var red := _enemies.has(unit.id)
	if not _air_pools.has([red]): # The pool's positions, listed once per side.
		var listed := PackedVector2Array()
		for target: Dictionary in pool: listed.append(target.position)
		_air_pools[[red]] = listed
	var reach := 0.0
	for weapon: Dictionary in unit.weapons: reach = maxf(reach,float(weapon.range))
	var near := []
	# Slack for squared-distance rounding; _aircraft_target keeps the exact range test.
	for i: int in _combat_kernel.WithinRange(unit.position,_air_pools[[red]],reach+0.001):
		near.append(pool[i])
	_air_pools[key] = near
	return near

func _aircraft_target(unit: Dictionary, weapon: Dictionary) -> Dictionary:
	var focus := _focus(unit)
	if not focus.is_empty() and _air_sees(unit,focus) and _weapon_can_hit(weapon,focus) and unit.position.distance_to(focus.position) <= weapon.range:
		return focus
	if not unit.get("fire_at_will",true): return {}
	var best := {}
	var best_distance := INF
	for target: Dictionary in _air_near(unit):
		var distance: float = unit.position.distance_to(target.position) # Cheapest rejection first.
		if distance > weapon.range or distance >= best_distance or target.hp <= 0.0 or float(target.get("build_remaining",0.0)) > 0.0 				or not _weapon_can_hit(weapon,target) or not _air_sees(unit,target):
			continue
		best = target
		best_distance = distance
	return best

# Damage that can also bring down a UAV or aircraft (removing it and unlinking its operator).
func _aircraft_damage(target: Dictionary, amount: float, shooter: Dictionary) -> void:
	if amount <= 0.0:
		return
	if is_air(target):
		credit_research_damage(target,amount,shooter.id)
		target.hp -= amount
		if target.hp <= 0.0:
			_award_kill_xp(target,shooter.id,_units.has(shooter.id))
			var roster := _roster_of(target.id)
			_shoot_down_drone(target,roster,roster)
	else:
		_strike_damage(target,amount,shooter.id)

func _aircraft_volley(unit: Dictionary, target: Dictionary, extra := {}) -> void:
	unit["active_fire_until"] = combat_clock+Combat.ACTIVE_SHOOTER_SECONDS
	var event := {"id":unit.id,"from":unit.position,"to":target.position,"side":"red" if _enemies.has(unit.id) else "blue","remaining":0.35,"weapon":"heavy" if extra.get("missile",false) else "light","airborne":true,"air_target":is_air(target)}
	event["airframe"] = unit.get("variant","")
	event["target_airframe"] = target.get("variant","")
	event.merge(extra,true)
	shots.append(event)

func _aircraft_combat(delta: float) -> void:
	_air_pools = {}
	for roster: Dictionary in [_units,_enemies]:
		for unit: Dictionary in roster.values():
			if not unit.get("aircraft",false) or unit.get("landed",false) or unit.has("ammo_resupply_target") or unit.get("weapons",[]).is_empty() or unit.hp <= 0.0:
				continue
			_aircraft_fire(unit,delta)
	_air_pools = null

func _fortified_cover(victim: Dictionary) -> String:
	if victim.is_empty() or is_air(victim) or is_building(victim) or _world_buildings.has(victim.get("id","")) or victim.get("structure",false) or victim.get("train",false):
		return ""
	var cover := cover_of(victim)
	return cover if cover in ["Trench","Bunker"] else ""

func _add_air_suppression(target: Dictionary, shooter: Dictionary = {}) -> void:
	if target.is_empty() or is_air(target) or is_building(target) or _world_buildings.has(target.get("id","")) or target.get("structure",false) or target.get("train",false):
		return
	var cover := cover_of(target)
	var rate_scale: float = 1.0 - float(Combat.COVER.get(cover,0.0))
	Combat.add_event(target,combat_clock,Combat.AIR_SUPPRESSION_WEIGHT*rate_scale,rate_scale,shooter.get("id",""),shooter.get("position",Vector2.ZERO))

func _aircraft_fire(unit: Dictionary, delta: float) -> void:
	var red := _enemies.has(unit.id)
	var cooldowns: Dictionary = unit.weapon_cd
	var strength := clampf(float(unit.hp)/maxf(0.001,float(unit.max_hp)),0.0,1.0)
	for weapon: Dictionary in unit.weapons:
		cooldowns[weapon.id] = maxf(0.0,float(cooldowns.get(weapon.id,0.0))-delta)
		if weapon.kind != "gun" and (cooldowns[weapon.id] > 0.0 or int(unit.ammo.get(weapon.ammo,0)) <= 0):
			_focus(unit) # Retire a destroyed focus even while this weapon cannot fire.
			continue
		if weapon.kind == "gun" and unit.get("basic_ammo_max",{}).has("ammo_bullets") and int(unit.get("basic_ammo",{}).get("ammo_bullets",0)) <= 0:
			_focus(unit)
			continue
		var target := _aircraft_target(unit,weapon)
		if target.is_empty():
			continue
		if weapon.kind == "gun":
			unit["active_fire_until"] = combat_clock+Combat.ACTIVE_SHOOTER_SECONDS
			var fort := _fortified_cover(target)
			var acc: float = weapon.accuracy
			var dmg_scale := 1.0
			if fort != "":
				if unit.get("variant","") == "apache":
					acc = Combat.FORTIFIED_APACHE_GUN_HIT
				dmg_scale = Combat.FORTIFIED_AIR_DAMAGE_SCALE
			var amount: float = weapon.attack/weapon.interval*delta*acc*type_factor(weapon.targets,target)*armor_factor(armor_of(target),weapon.pen)*strength*dmg_scale
			_aircraft_damage(target,amount,unit)
			if target.hp <= 0.0 and _air_pools != null: _air_pools.clear()
			if cooldowns[weapon.id] <= 0.0:
				cooldowns[weapon.id] = 0.8 # Tracers every 0.8 s while firing; damage is continuous.
				_aircraft_volley(unit,target)
				_add_air_suppression(target,unit)
				if unit.get("basic_ammo_max",{}).has("ammo_bullets"):
					var rate := float(weapon.rate) if weapon.has("rate") else (1.0/maxf(0.001,float(weapon.get("interval",0.8))))
					unit.basic_ammo["ammo_bullets"] = maxi(0,int(unit.basic_ammo.get("ammo_bullets",0))-maxi(1,roundi(rate*0.8)))
			continue
		unit["active_fire_until"] = combat_clock+Combat.ACTIVE_SHOOTER_SECONDS
		cooldowns[weapon.id] = weapon.interval
		unit.ammo[weapon.ammo] = int(unit.ammo[weapon.ammo])-1
		if weapon.kind == "missile":
			var fort := _fortified_cover(target)
			_aircraft_volley(unit,target,{"missile":true})
			if fort != "" and combat_rng.randf() >= Combat.FORTIFIED_APACHE_MISSILE_HIT:
				continue
			var dmg_scale := Combat.FORTIFIED_AIR_DAMAGE_SCALE if fort != "" else 1.0
			_strike_damage(target,weapon.attack*armor_factor(armor_of(target),weapon.pen)*strength*dmg_scale,unit.id)
			if target.hp <= 0.0 and _air_pools != null: _air_pools.clear()
			_add_air_suppression(target,unit)
		else: # Bomb: area damage to every opposing ground formation near the impact, falling off to the edge.
			shots.append({"id":unit.id,"from":unit.position,"to":target.position,"side":"red" if red else "blue","remaining":0.35,"impact":"drone",
				"observed":not red or _visible.has(unit.id) or _units.has(target.id) or _world_buildings.has(target.id),
				"visual_radius":clampf(weapon.blast*World.METRES_PER_UNIT,10.0,28.0)})
			var at: Vector2 = target.position
			var victims: Array = _air_pool(unit).filter(func(v): return not is_air(v) and v.hp > 0.0 and v.position.distance_to(at) <= weapon.blast)
			if not victims.has(target) and not is_air(target):
				victims.append(target)
			for victim: Dictionary in victims:
				var fort := _fortified_cover(victim)
				var dmg_scale := Combat.FORTIFIED_AIR_DAMAGE_SCALE if fort != "" else 1.0
				var falloff := 1.0-(1.0-HE_EDGE)*minf(1.0,victim.position.distance_to(at)/maxf(weapon.blast,0.001))
				_strike_damage(victim,weapon.attack*falloff*armor_factor(armor_of(victim),weapon.pen)*type_factor(weapon.targets,victim)*strength*dmg_scale,unit.id)
				if victim.hp <= 0.0 and _air_pools != null: _air_pools.clear()
				_add_air_suppression(victim,unit)
			damage_rail_in_blast(at,weapon.blast,weapon.attack*strength)

# The buildings an aircraft may land at: blue's world buildings, or red's own structures.
var _red_structures_memo = null # Red's structures while _step_aircraft runs (it adds and removes none); ~27 us a scan.
func _own_buildings(unit: Dictionary) -> Dictionary:
	if not _enemies.has(unit.id):
		return _world_buildings
	return _red_structures_memo if _red_structures_memo != null else _red_structures()

func _red_structures() -> Dictionary:
	var out := {}
	for id: String in _enemies:
		if _enemies[id].get("structure",false):
			out[id] = _enemies[id]
	return out

func landing_site(unit: Dictionary) -> String:
	if needs_slot(unit):
		# Jets and the C-130 also land on a nearer operational Airstrip (forward landing; any number may park).
		var home := _home_of(unit)
		var strip := ""
		var buildings := _own_buildings(unit)
		for id: String in buildings:
			if buildings[id].kind == "airstrip" and _usable_factory(buildings[id]) and (strip == "" or unit.position.distance_squared_to(buildings[id].position) < unit.position.distance_squared_to(buildings[strip].position)):
				strip = id
		if strip != "" and (home == "" or unit.position.distance_squared_to(pad_position(buildings[strip])) < unit.position.distance_squared_to(unit_pad(unit,buildings[home]))):
			return strip
		return home
	var best := ""
	var best_distance := INF
	var buildings := _own_buildings(unit)
	for id: String in buildings:
		var building: Dictionary = buildings[id]
		if building.kind != unit.get("landing","") or float(building.hp) <= 0.0 or float(building.get("build_remaining",0.0)) > 0.000001:
			continue
		var distance: float = unit.position.distance_to(building.position)
		if distance < best_distance:
			best = id
			best_distance = distance
	return best

# Where aircraft park: the painted pad beside the hangar (a circled H south of a Helo Factory, one of four slots on the
# apron east of an Air Factory). Matches world/building_details.gd `_landing_pad`.
func pad_position(building: Dictionary, slot := 0) -> Vector2:
	if building.kind == "air_factory": return ProductionData.air_slot(building.position,slot)
	if building.kind == "airstrip": return ProductionData.airstrip_stand(building.position,building.get("axis",Vector2i.DOWN))
	var size: Vector3 = ProductionData.BUILDINGS[building.kind].size
	return building.position+Vector2(0,size.z*0.5+6.0)/World.METRES_PER_UNIT

# The spot on `site`'s pad that is this aircraft's own.
func unit_pad(unit: Dictionary, site: Dictionary) -> Vector2:
	return pad_position(site,int(unit.get("home_slot",0)))

# Jets own a parking slot (user, 2026-11-27): {"home_pad": factory id, "home_slot": 0..3}.
static func needs_slot(unit: Dictionary) -> bool:
	return unit.get("aircraft",false) and unit.get("landing","") == "air_factory"

func homed_aircraft(factory: String) -> int:
	return (_units.values()+_enemies.values()).filter(func(u): return u.get("home_pad","") == factory).size()

# Gives the jet a slot at `factory`; false when that apron is full.
func assign_home(id: String, factory: String) -> bool:
	var unit: Dictionary = _roster_of(id).get(id,{})
	if unit.is_empty() or not needs_slot(unit): return false
	var taken := {}
	for other: Dictionary in _units.values()+_enemies.values():
		if other.id != id and other.get("home_pad","") == factory: taken[other.get("home_slot",0)] = true
	for slot in ProductionData.AIR_SLOTS:
		if not taken.has(slot):
			unit["home_pad"] = factory
			unit["home_slot"] = slot
			return true
	return false

func _usable_factory(building: Dictionary) -> bool:
	return not building.is_empty() and float(building.hp) > 0.0 and float(building.get("build_remaining",0.0)) <= 0.000001

# The jet's home factory, moving it to the nearest one with a free slot when its own is lost. "" when all are full.
func _home_of(unit: Dictionary) -> String:
	var buildings := _own_buildings(unit)
	var home: String = unit.get("home_pad","")
	if home != "" and _usable_factory(buildings.get(home,{})): return home
	var others := buildings.keys().filter(func(id): return buildings[id].kind == "air_factory" and _usable_factory(buildings[id]))
	others.sort_custom(func(a,b): return unit.position.distance_squared_to(buildings[a].position) < unit.position.distance_squared_to(buildings[b].position))
	for id: String in others:
		if assign_home(unit.id,id): return id
	unit.erase("home_pad")
	return ""

# Helicopters may set down anywhere: stops flying (and Fuel burn); only a factory pad repairs and rearms. Any move order lifts off.
func land_here(id: String) -> String:
	var unit: Dictionary = _roster_of(id).get(id,{})
	if unit.is_empty() or not unit.get("aircraft",false):
		return "Not an aircraft"
	if not unit.get("helicopter",false):
		return "Jets land only at an Air Factory"
	unit.destination = null
	unit.route = PackedVector2Array()
	unit.erase("returning")
	unit["landed"] = true
	unit["rearm"] = 0.0
	return ""

func on_pad(unit: Dictionary) -> bool:
	var buildings := _own_buildings(unit)
	var site := String(unit.get("ammo_resupply_target",""))
	var pad: Dictionary = buildings.get(site,{}) if site != "" else buildings.get(landing_site(unit),{})
	return _usable_factory(pad) and unit.position.distance_to(unit_pad(unit,pad)) <= LAND_REACH+0.5

func return_to_base(id: String, site := "") -> String:
	var unit: Dictionary = _roster_of(id).get(id,{})
	if unit.is_empty() or not unit.get("aircraft",false):
		return "Not an aircraft"
	if site == "": site = landing_site(unit)
	if site == "":
		return "No %s with a free slot" % ProductionData.BUILDINGS.air_factory.name if needs_slot(unit) else "No operational %s" % ProductionData.BUILDINGS.get(unit.landing,{}).get("name","landing site")
	var pad: Vector2 = unit_pad(unit,_own_buildings(unit)[site])
	if unit.position.distance_to(pad) > LAND_REACH:
		if not _assign_route(unit,pad): return "No route to the landing site"
	else:
		unit.destination = null
		unit.route = PackedVector2Array()
	unit.erase("boarding")
	unit["returning"] = site
	return ""

func _step_aircraft(delta: float) -> void:
	_red_structures_memo = _red_structures()
	_step_aircraft_each(delta)
	_red_structures_memo = null

func _step_aircraft_each(delta: float) -> void:
	for roster: Dictionary in [_units,_enemies]:
		for unit: Dictionary in roster.values():
			if not unit.get("aircraft",false):
				continue
			if unit.has("paradrop"):
				_step_paradrop(unit,roster)
			if needs_slot(unit):
				var home: String = unit.get("home_pad","")
				var moved := home != "" and not _usable_factory(_own_buildings(unit).get(home,{}))
				var next := _home_of(unit)
				# A jet parked at, or heading for, a lost factory flies on to its new slot.
				if moved and next != "" and (unit.get("landed",false) or unit.has("returning")): return_to_base(unit.id)
			if unit.has("returning"):
				var site: Dictionary = _own_buildings(unit).get(unit.returning,{})
				if site.is_empty() or float(site.hp) <= 0.0:
					unit.erase("returning")
				elif unit.position.distance_to(unit_pad(unit,site)) <= LAND_REACH and unit.destination == null:
					unit.erase("returning")
					unit.position = unit_pad(unit,site)
					unit["landed"] = true
					unit["rearm"] = 0.0
					if site.kind == "airstrip": unit["watch_direction"] = Vector2(site.get("axis",Vector2i.DOWN)) # Park along the runway.
			if not unit.get("landed",false) or not on_pad(unit):
				continue
			unit.hp = minf(float(unit.max_hp),float(unit.hp)+float(unit.max_hp)*delta/maxf(0.1,float(ProductionData.SETTINGS.get("aircraft_repair_seconds",AIR_REPAIR_SECONDS))))
			unit.rearm = float(unit.get("rearm",0.0))+delta
			if unit.rearm >= float(ProductionData.SETTINGS.get("aircraft_rearm_seconds",AIR_REARM_SECONDS)):
				unit.ammo = unit.ammo_max.duplicate()
				if unit.get("variant","") == "f18" and technology(unit,"jet_payload"):
					var base_bombs := int(ProductionData.PRODUCTS.f18.ammo.bombs)
					unit.ammo_max["bombs"] = base_bombs+2
					unit.ammo["bombs"] = base_bombs+2

# Paradrop (V2 proposal, user 2026-12-06; placeholders in SETTINGS). A C-130 carrying infantry flies straight to the drop
# point; there every company jumps, spread along the aircraft's track (alternate doors), and the aircraft flies home. Each
# company spends `paradrop_descent_seconds` under canopy: it cannot move, fire, board or take cover, can be hit, and is seen
# by the other side wherever it is (radar). Orders given meanwhile wait until it lands. Both factions use these rules.
const PARADROP_REACH := 4.0 # Map units from the drop point at which the stick jumps.

static func _air_name(unit: Dictionary) -> String:
	return "C-130" if unit.get("variant","") == "c130" else "Chinook"

static func descending(unit: Dictionary) -> bool:
	return float(unit.get("descent_remaining",0.0)) > 0.0

func paradrop_error(id: String, target: Vector2) -> String:
	var unit: Dictionary = _roster_of(id).get(id,{})
	if unit.is_empty() or not ProductionData.PRODUCTS.get(unit.get("variant",""),{}).get("paradrop",false):
		return "Only a C-130 can drop paratroopers"
	if not technology(unit,"paratroopers"):
		return "Research Paratroopers"
	if unit.get("cargo",[]).is_empty():
		return "No troops aboard"
	if not target.is_finite() or not _in_bounds(target):
		return "Outside the theatre"
	return ""

func submit_paradrop(id: String, target: Vector2) -> String:
	var error := paradrop_error(id,target)
	if error != "":
		return error
	var unit: Dictionary = _roster_of(id)[id]
	var start: Vector2 = unit.position
	if start.distance_to(target) > PARADROP_REACH and not _assign_route(unit,target):
		return "No route to the drop zone"
	unit.erase("returning")
	unit.erase("boarding")
	unit["landed"] = false # Take off.
	unit["paradrop"] = target
	unit["paradrop_heading"] = (target-start).normalized() if start.distance_to(target) > 0.001 else Vector2.UP
	return ""

func _step_paradrop(unit: Dictionary, roster: Dictionary) -> void:
	var drop: Vector2 = unit.paradrop
	if unit.destination != null and Vector2(unit.destination).distance_to(drop) > 0.01:
		unit.erase("paradrop") # Another order replaced the drop.
		unit.erase("paradrop_heading")
	elif unit.position.distance_to(drop) <= PARADROP_REACH:
		_jump(unit,roster)

func _jump(unit: Dictionary, roster: Dictionary) -> void:
	var cargo: Array = unit.get("cargo",[])
	var drop: Vector2 = unit.paradrop
	var heading: Vector2 = unit.get("paradrop_heading",Vector2.UP)
	unit.cargo = []
	unit.erase("paradrop")
	unit.erase("paradrop_heading")
	var spacing := float(ProductionData.SETTINGS.get("paradrop_spacing_m",40.0))/World.METRES_PER_UNIT
	var seconds := float(ProductionData.SETTINGS.get("paradrop_descent_seconds",15.0))
	for index in cargo.size():
		var passenger: Dictionary = cargo[index]
		var along := (index-(cargo.size()-1)*0.5)*spacing
		var spot: Vector2 = drop+heading*along+heading.orthogonal()*(0.25 if index%2 == 0 else -0.25)*spacing
		passenger.position = _landing_spot(spot,drop)
		passenger.destination = null
		passenger.route = PackedVector2Array()
		passenger.watch_direction = heading
		passenger["descent_remaining"] = seconds
		roster[passenger.id] = passenger
	_update_cover()
	_update_observations()
	if return_to_base(unit.id) != "":
		unit.destination = null
		unit.route = PackedVector2Array()

# Where a jumper lands: the planned spot, else the nearest open ground around it, else the drop point.
func _landing_spot(spot: Vector2, drop: Vector2) -> Vector2:
	for ring in [0.0,1.0,2.0,3.0]:
		for k in (1 if ring == 0.0 else 8):
			var candidate: Vector2 = spot+Vector2.from_angle(TAU*k/8.0)*UNLOAD_RADIUS*ring
			if _in_bounds(candidate) and _passable(candidate,"rifle") and not field.wall_at(candidate):
				return candidate
	return drop

func _step_descent(delta: float) -> void:
	for roster: Dictionary in [_units,_enemies]:
		for unit: Dictionary in roster.values():
			if descending(unit):
				unit.descent_remaining = maxf(0.0,float(unit.descent_remaining)-delta)
				if unit.descent_remaining <= 0.0:
					unit.erase("descent_remaining")

func equip_sa7(id: String) -> bool:
	var unit: Dictionary = _units.get(id,_enemies.get(id,{}))
	if unit.get("variant","") != "infantry" or other_kit(unit,"sa7") != "":
		return false
	unit["sa7"] = true
	if technology(unit,"specialist"): unit["stinger_ammo"] = 1
	unit["sight"] = maxf(float(unit.get("sight",0.0)),AntiAir.sight(unit))
	_update_observations()
	return true


# 120 mm mortar (planning/mortars-artillery.md): an unarmed pickup with the product's Technical health, carrying one team.
func _add_mortar_carrier(product: String, spec: Dictionary, at: Vector2) -> String:
	var truck := add_product(spec.carrier,at)
	var crew := add_product(product,at,true)
	if truck == "" or crew == "":
		_units.erase(truck)
		_units.erase(crew)
		return ""
	var carrier: Dictionary = _units[truck]
	carrier.variant = "mortar_technical"
	carrier.members = 1
	carrier.fire_range = 0.0
	carrier.dps = 0.0
	carrier.erase("secondary")
	carrier["unarmed"] = true
	carrier["capacity"] = int(spec.members)
	carrier["cargo"] = [_units[crew]]
	_units.erase(crew)
	configure_basic_ammo(carrier, "blue")
	return truck

# Enemy commander (planning/enemy-commander.md, slice 2): a red formation built from the
# same design sheet as the player's, so it has the sheet's members, health, weapons,
# range, sight, armor, movement and Level 1 experience profile.
func add_enemy_product(product: String, at: Vector2) -> String:
	var built := add_product(product,at)
	if built == "":
		return ""
	var unit: Dictionary = _units[built]
	_units.erase(built)
	unit.erase("training")
	var id := "E-%02d" % _next_number
	if home_site_id != "": id = home_site_id+"_"+id
	_next_number += 1
	unit.id = id
	_enemies[id] = unit
	_set_range_extension(unit,research["red"].has("artillery_range"))
	if product == "f18":
		var base_bombs := int(ProductionData.PRODUCTS.f18.ammo.bombs)
		var total_bombs := base_bombs+(2 if research["red"].has("jet_payload") else 0)
		unit.ammo_max["bombs"] = total_bombs
		unit.ammo["bombs"] = total_bombs
	configure_basic_ammo(unit, "red")
	for rider: Dictionary in unit.get("cargo",[]): # A 120 mm team spawns aboard its carrier.
		rider.erase("training")
		rider.id = ("%s_" % home_site_id if home_site_id != "" else "")+"E-%02d" % _next_number
		_next_number += 1
		configure_basic_ammo(rider, "red")
	_update_observations()
	return id


# A red building (shared with the red Production record, so damage shows in both): it
# stands still, has no weapon, and blue can see, target and destroy it like a formation.
func add_enemy_structure(building: Dictionary) -> void:
	building.merge({"destination":null,"route":PackedVector2Array(),"speed":0.0,"reload":0.0,"members":1,
		"dug_in":false,"dig_remaining":0.0,"cover":"Open","has_drone":false,"drone_active":false,"engineer":false,
		"special_forces":false,"spotted":false,"watch_direction":Vector2.LEFT,"drones":{},"drone_role":"",
		"garrison":true,"structure":true,"unarmed":true},false)
	_enemies[building.id] = building
	_update_observations()


# ---------------------------------------------------------------- squad drones
# Drone Infantry (user rule, 2026-11-13): the squad stops to launch, cannot move until every
# drone it launched has landed, and flies at most one ISR and one explosive drone at a time.
# A launched drone is its own unit the player flies; flight time and range from the squad are
# limits; an explosive drone is consumed on impact. Numbers are placeholders to tune.
# ISR and attack (FPV) drone sight is halved on top of the range scale (user, 2026-11-14), at every tier.
const DRONE_SIGHT_SCALE := 0.5
static var DRONE_ROLES := {
	"isr": {"name":"ISR drone", "seconds":90.0, "sight":230.0, "speed":12.0, "cost":30.0},
	"fpv": {"name":"Attack drone", "seconds":45.0, "sight":60.0, "speed":20.0, "cost":50.0},
}
const DRONE_SIZE_SPECS := {
	"small":{"level":1,"range":300.0,"isr_seconds":90.0,"isr_sight":230.0,"isr_speed":12.0,
		"attack_seconds":45.0,"attack_sight":60.0,"attack_speed":20.0,"attack_damage":1.0},
	"medium":{"level":2,"range":400.0,"isr_seconds":120.0,"isr_sight":300.0,"isr_speed":14.0,
		"attack_seconds":60.0,"attack_sight":80.0,"attack_speed":22.0,"attack_damage":1.5},
	"large":{"level":3,"range":500.0,"isr_seconds":300.0,"isr_sight":380.0,"isr_speed":16.0,
		"attack_seconds":75.0,"attack_sight":100.0,"attack_speed":24.0,"attack_damage":2.0},
}
static func apply_settings(settings: Dictionary) -> void:
	for role: String in DRONE_ROLES:
		DRONE_ROLES[role].seconds = settings[role+"_seconds"]
		DRONE_ROLES[role].cost = settings[role+"_cost"]
		DRONE_ROLES[role].speed = settings[role+"_speed"]

func set_drone_economy(economy) -> void:
	drone_economy = economy

static func drone_spec(role: String, size := "small") -> Dictionary:
	if role == "fiber":
		var fiber := drone_spec("fpv",size)
		if not fiber.is_empty():
			fiber.name = "Fiber FPV"
			fiber.range *= DroneTech.FIBER_RANGE
		return fiber
	if not DRONE_ROLES.has(role) or not DRONE_SIZE_SPECS.has(size):
		return {}
	var spec: Dictionary = DRONE_ROLES[role].duplicate(true)
	var tier: Dictionary = DRONE_SIZE_SPECS[size]
	var role_name := "isr" if role == "isr" else "attack"
	spec.name = "%s %s UAV" % [size.capitalize(),role_name.capitalize()]
	spec.seconds = DRONE_ROLES[role].seconds if size == "small" else tier[role_name+"_seconds"]
	spec.sight = tier[role_name+"_sight"]
	spec.speed = DRONE_ROLES[role].speed if size == "small" else tier[role_name+"_speed"]
	spec.range = tier.range
	spec.damage = tier.get("attack_damage",1.0) if role == "fpv" else 1.0
	spec.level = tier.level
	spec.stock = ProductionData.uav_stock_key(size,role_name)
	return spec
const DRONE_LAND_REACH := 3.0
const STRIKE_REACH := 2.0
const FPV_PENETRATION := 0.5 # Sheet: armor-piercing, 50.
const SCOUT_DRONE_VEHICLES := ["bradley","abrams"]

func can_operate_drones(unit: Dictionary) -> bool:
	return unit.get("has_drone",false) or (unit.get("variant","") in SCOUT_DRONE_VEHICLES and technology(unit,"vehicle_scout"))

# Empty string when the squad can launch `role` now, otherwise why not.
func launch_error(id: String, role: String, size := "small") -> String:
	var unit: Dictionary = _units.get(id,_enemies.get(id,{}))
	if unit.get("variant","") in SCOUT_DRONE_VEHICLES:
		if not technology(unit,"vehicle_scout"): return "Research Bradley/Abrams Scout Drone"
		if role != "isr" or size != "small": return "Vehicles launch only small ISR UAVs"
	if unit.is_empty() or not can_operate_drones(unit):
		return "No drones"
	var spec := drone_spec(role,size)
	if spec.is_empty():
		return "Unknown drone"
	if unit.has("drone_size") and unit.drone_size != size:
		return "This team flies %s UAVs" % unit.drone_size.capitalize()
	if not unit.has("drone_size") and size != "small":
		return "Drone Infantry fly only small UAVs" # Medium and Long Range drones need a UAS Team.
	var kind := "fpv" if role == "fiber" else role
	if role == "fiber":
		if size != "small": return "Fiber drones are small only"
		if not technology(unit,"fiber_fpv"): return "Research Fiber-FPV"
	if drone_slot(unit,kind) == "":
		return "%s already up" % DRONE_ROLES[kind].name
	if unit.destination != null:
		return "Stop the squad to launch"
	if not _drone_stock_available(unit,spec.stock):
		return "No %s in stock" % spec.name
	return ""

# Logistics can supply eligible factory output before it is hauled.
func _drone_stock_source(_unit: Dictionary, _good: String) -> Dictionary: return {}
func _drone_stock_available(unit: Dictionary, good: String) -> bool:
	var bank = _bank(unit,_enemies.has(unit.id))
	return bank == null or int(bank.stockpiles.get(good,0)) > 0 or not _drone_stock_source(unit,good).is_empty()
func _take_drone_stock(unit: Dictionary, good: String, _source: Dictionary) -> bool:
	var bank = _bank(unit,_enemies.has(unit.id))
	return bank == null or bank.spend_stockpile({good:1})
func _refund_drone_stock(unit: Dictionary, good: String, _source: Dictionary) -> void:
	var bank = _bank(unit,_enemies.has(unit.id))
	if bank != null: bank.refund_stockpile({good:1})

func _recover_drone_stock(drone: Dictionary, _squad: Dictionary) -> void:
	_refund_drone_stock(drone,String(drone.get("drone_stock","")),{})

# A free Eyes Everywhere slot is "isr2"; every other drone uses its role as the slot.
func drone_slot(unit: Dictionary, role: String) -> String:
	if not unit.drones.has(role): return role
	if role == "isr" and unit.get("has_drone",false) and technology(unit,"eyes") and not unit.drones.has("isr2"): return "isr2"
	return ""

# Launches a drone from the squad; returns the drone's id, or "" (see launch_error). Role "fiber" is a fiber FPV.
func launch_drone(id: String, role: String, size := "small") -> String:
	if launch_error(id,role,size) != "":
		return ""
	var spec := drone_spec(role,size)
	var kind := "fpv" if role == "fiber" else role
	var red := _enemies.has(id)
	var squad: Dictionary = _enemies[id] if red else _units[id]
	var source := _drone_stock_source(squad,spec.stock)
	if not _take_drone_stock(squad,spec.stock,source):
		return ""
	var slot := drone_slot(squad,kind)
	var drone_id := _spawn_drone(squad,kind,size,squad.position,squad.has("drone_size"))
	if drone_id == "":
		_refund_drone_stock(squad,spec.stock,source)
		return ""
	if role == "fiber":
		var drone: Dictionary = _enemies[drone_id] if red else _units[drone_id]
		drone["fiber"] = true
		drone.mission_range *= DroneTech.FIBER_RANGE
	(_enemies if red else _units)[drone_id]["slot"] = slot
	squad.drones[slot] = drone_id
	_observe_new_drone((_enemies if red else _units)[drone_id],red)
	return drone_id

# The launch rule (the drone sees, and is seen, at once) without a full refresh: one new observer or
# subject only adds sightings; everything else is revised by the next spotting refresh as before.
func _observe_new_drone(drone: Dictionary, red: bool) -> void:
	_invalidate_red_sight()
	if red:
		if _observed(drone):
			_remembered[drone.id] = {"id":drone.id, "kind":drone.kind, "position":drone.position}
			_visible[drone.id] = _remembered[drone.id].merged({"hp":drone.hp, "max_hp":drone.max_hp})
		return
	_begin_spot(_enemies)
	for enemy: Dictionary in _enemies.values():
		if not _visible.has(enemy.id) and _can_see(drone,enemy):
			_remembered[enemy.id] = {"id":enemy.id, "kind":enemy.kind, "position":enemy.position}
			_visible[enemy.id] = _remembered[enemy.id].merged({"hp":enemy.hp, "max_hp":enemy.max_hp})
	for neutral: Dictionary in _neutrals.values():
		if not _visible.has(neutral.id) and _in_bounds(neutral.position) and _can_see(drone,neutral):
			_visible[neutral.id] = {"id":neutral.id,"kind":neutral.kind,"position":neutral.position,
				"hp":neutral.hp,"max_hp":neutral.max_hp}
	if drone.kind != "large_drone":
		for id: String in _remembered.keys():
			var report: Dictionary = _remembered[id]
			if not _visible.has(id) and drone.position.distance_to(report.position) <= Sector.PICK_RADIUS and _can_see(drone,report):
				_remembered.erase(id)
	_end_spot()

# Creates the flying unit only: stock, slot and observations belong to the caller.
func _spawn_drone(squad: Dictionary, role: String, size: String, at: Vector2, team_weapon: bool) -> String:
	var id: String = squad.id
	var spec := drone_spec(role,size)
	var drone_id := add_unit("scout",at,"",false) # Its sight is set below; callers observe.
	if drone_id == "":
		return ""
	var drone: Dictionary = _units[drone_id]
	if squad.has("home_site_id"): drone["home_site_id"] = squad.home_site_id
	if _enemies.has(squad.id):
		_units.erase(drone_id)
		_enemies[drone_id] = drone
	drone.drone_role = role
	drone["drone_size"] = size
	drone["drone_stock"] = spec.stock
	drone["operator"] = id
	drone["launch_origin"] = at # Immutable even if the pilot later moves.
	drone["time_left"] = spec.seconds
	drone["mode"] = "out"
	drone["unarmed"] = true
	drone["sight"] = spec.sight*range_scale()*DRONE_SIGHT_SCALE
	drone.speed = spec.speed
	drone["mission_range"] = spec.range
	drone["damage_scale"] = spec.damage
	if team_weapon:
		# A UAS Team's drones use the team's leash and, for the attack drone, the team's sheet weapon.
		drone["mission_range"] = squad.fire_range
		drone.speed = DRONE_ROLES[role].speed # Match Drone Infantry drones of the same role.
		if role == "fpv":
			drone["strike_damage"] = squad.drone_attack
			drone["strike_pen"] = squad.armor_pen
			drone["strike_blast"] = squad.drone_blast
	var quality := 1.0+float(squad.get("training",0.0))
	drone.mission_range *= quality
	drone.damage_scale *= quality
	if role == "fpv" and size == "small" and technology(squad,"thermobaric"):
		drone["thermobaric"] = true
	return drone_id

# ISR area search (user, 2026-11-26): the drone sweeps the dragged rectangle back and forth until recalled or its
# battery runs out. The launching squad remembers the rectangle so the search can be resumed.
const SEARCH_LANE := 1.6 # Lane spacing in sight radii, so neighbouring passes overlap.
const SEARCH_LEASH := 0.97 # Waypoints stay inside this share of the leash, so the drone never boomerangs mid-sweep.

# Corner-to-corner passes along the longer side, held inside the drone's range of its squad.
static func search_points(area: Rect2, sight: float, from: Vector2, reach: float) -> Array[Vector2]:
	var wide := area.size.x >= area.size.y
	var long := area.size.x if wide else area.size.y
	var short := area.size.y if wide else area.size.x
	var spacing := maxf(1.0,sight*SEARCH_LANE)
	var lanes := maxi(1,ceili(short/spacing))
	var inset := minf(sight*0.5,long*0.5)
	var points: Array[Vector2] = []
	for lane in lanes:
		var across := short*(lane+0.5)/lanes
		var ends := [inset,long-inset]
		if lane%2 == 1: ends.reverse()
		for along: float in ends:
			var point := area.position+(Vector2(along,across) if wide else Vector2(across,along))
			point = from+(point-from).limit_length(reach*SEARCH_LEASH)
			point = point.clamp(World.BOUNDS.position,World.BOUNDS.end-Vector2.ONE*0.1)
			if points.is_empty() or points[-1].distance_to(point) > 0.5: points.append(point)
	return points

func start_search(drone_id: String, area: Rect2, remember := true) -> String:
	var drone: Dictionary = _units.get(drone_id,_enemies.get(drone_id,{}))
	if drone.get("drone_role","") != "isr":
		return "Select an ISR drone"
	var squad: Dictionary = (_enemies if _enemies.has(drone_id) else _units).get(drone.operator,{})
	if squad.is_empty():
		return "The drone has no squad"
	if float(drone.time_left) <= 0.0:
		return "Battery out: resume after it lands"
	var reach := float(drone.get("mission_range",squad.get("fire_range",300.0)))
	if squad.position.clamp(area.position,area.end).distance_to(squad.position) > reach:
		return "That area is beyond the drone's range"
	var points := search_points(area,float(drone.sight),squad.position,reach)
	drone.mode = "out"
	drone.erase("target")
	drone["search"] = {"area":area,"points":points,"next":0,"step":1}
	if remember: squad["search_area"] = {"area":area,"size":drone.get("drone_size","small")}
	_assign_route(drone,points[0])
	return ""

# The squad's remembered search: turns its ISR drone back to it, or launches a fresh one if it has landed.
func resume_search(squad_id: String) -> String:
	var squad: Dictionary = _units.get(squad_id,_enemies.get(squad_id,{}))
	if not squad.has("search_area"):
		return "No search area yet"
	var area: Rect2 = squad.search_area.area
	var drone_id: String = squad.get("drones",{}).get("isr","")
	if drone_id == "":
		var size: String = squad.search_area.size
		var error := launch_error(squad_id,"isr",size)
		if error != "":
			return error
		var spec := drone_spec("isr",size)
		if squad.position.clamp(area.position,area.end).distance_to(squad.position) > float(squad.fire_range if squad.has("drone_size") else spec.range):
			return "That area is beyond the drone's range"
		drone_id = launch_drone(squad_id,"isr",size)
		if drone_id == "":
			return "No %s in stock" % spec.name
	return start_search(drone_id,area)

# Auto search (user, 2026-11-27): the squad launches its ISR drone whenever one is ready and sweeps the last
# search rectangle, or its whole operating range if there is none in range. Recalling the drone by hand turns it off.
func set_auto_search(squad_id: String, on: bool) -> String:
	var squad: Dictionary = _units.get(squad_id,_enemies.get(squad_id,{}))
	if not can_operate_drones(squad):
		return "No drones"
	if not on:
		squad.erase("isr_auto")
		return ""
	squad["isr_auto"] = true
	var drone: Dictionary = _units.get(squad.drones.get("isr",""),_enemies.get(squad.drones.get("isr",""),{}))
	if not drone.is_empty() and not drone.has("search") and drone.mode == "out":
		_auto_sweep(squad,drone.id,float(drone.mission_range))
	return ""

func _auto_sweep(squad: Dictionary, drone_id: String, reach: float) -> void:
	if squad.has("search_area") and start_search(drone_id,squad.search_area.area) == "":
		return
	start_search(drone_id,Rect2(squad.position-Vector2.ONE*reach,Vector2.ONE*reach*2.0).intersection(World.BOUNDS),false)

func _step_auto_search() -> void:
	for roster: Dictionary in [_units,_enemies]:
		for squad: Dictionary in roster.values():
			if not squad.get("isr_auto",false) or drone_slot(squad,"isr") == "":
				continue
			var drone_id := launch_drone(squad.id,"isr",squad.get("drone_size","small")) # "" while moving or out of stock.
			if drone_id != "":
				var drone: Dictionary = (_units if _units.has(drone_id) else _enemies)[drone_id]
				_auto_sweep(squad,drone_id,float(drone.mission_range))
				if drone.slot == "isr2" and drone.has("search"):
					drone.search.next = drone.search.points.size()-1
					_assign_route(drone,drone.search.points[drone.search.next])

# Next waypoint once the drone has arrived: to the far end and back again.
func _step_search(drone: Dictionary) -> void:
	var search: Dictionary = drone.search
	var points: Array = search.points
	if drone.destination != null:
		return
	if drone.position.distance_to(points[search.next]) <= 1.0 and points.size() > 1:
		if search.next+search.step < 0 or search.next+search.step >= points.size():
			search.step = -search.step
		search.next += search.step
	if drone.position.distance_to(points[search.next]) > 0.05:
		_assign_route(drone,points[search.next])

# Fly the drone back to its squad and land it.
func recall_drone(id: String) -> bool:
	var drone: Dictionary = _units.get(id,_enemies.get(id,{}))
	if drone.get("drone_role","") in ["","jammer"]: # A dropped jammer stays until it dies.
		return false
	drone.mode = "returning"
	drone.erase("target")
	drone.erase("search")
	return true

func _land(drone: Dictionary, returned := false) -> void:
	var red := _enemies.has(drone.id)
	var roster: Dictionary = _enemies if red else _units
	var squad: Dictionary = drone_operator(drone.get("operator",""),roster)
	if not squad.is_empty():
		squad.drones.erase(drone.get("slot",drone.drone_role))
		if returned: _recover_drone_stock(drone,squad)
	roster.erase(drone.id)
	_update_observations()

func lose_drone(id: String) -> bool:
	var drone: Dictionary = _units.get(id,_enemies.get(id,{}))
	if drone.get("drone_role","") == "":
		return false
	_land(drone)
	return true

func _step_drones(delta: float) -> void:
	for roster: Dictionary in [_units,_enemies]:
		for drone: Dictionary in roster.values():
			if drone.drone_role == "":
				continue
			var red := is_same(roster,_enemies)
			if drone.drone_role == "jammer":
				drone.time_left -= delta
				if drone.time_left <= 0.0:
					roster.erase(drone.id)
					_update_observations()
				continue
			var squad: Dictionary = drone_operator(drone.operator,roster)
			if squad.is_empty():
				_land(drone)
				continue
			drone.time_left -= delta
			if drone.mode == "out" and (drone.time_left <= 0.0 or DroneTech.out_of_range(self,drone,squad,_enemies if red else _units)):
				recall_drone(drone.id)
			if drone.mode == "returning":
				if drone.position.distance_to(squad.position) <= DRONE_LAND_REACH:
					_land(drone,true)
				else:
					_assign_route(drone,squad.position)
				continue
			var target_id: String = drone.get("target","")
			var target: Dictionary = _units.get(target_id,_world_buildings.get(target_id,{})) if red else _enemies.get(target_id,_neutrals.get(target_id,_world_buildings.get(target_id,{})))
			# Pursue only while the owning faction can still see the target.
			if red and not target.is_empty() and not red_sees(target):
				drone.erase("target")
				target = {}
			if target.is_empty() and drone.has("search"):
				_step_search(drone)
			if drone.has("target") and target.is_empty():
				drone.erase("target") # Destroyed by someone else: the drone holds where it is.
				drone.destination = null
				drone.route = PackedVector2Array()
			elif not target.is_empty():
				if drone.position.distance_to(target.position) <= STRIKE_REACH:
					_strike(drone,target)
				else:
					_assign_route(drone,target.position)
	_step_fpv_attacks()
	DroneTech.relieve(self)

# The explosive drone detonates: sheet damage, armor-piercing, and the drone is lost.
# A UAS Team's attack drone carries the team's own damage and penetration, and with a blast radius
# (Long Range) also hits every other enemy formation inside it, falling off to HE_EDGE at the rim.
func _strike(drone: Dictionary, target: Dictionary) -> void:
	var base: float = drone.get("strike_damage",float(ProductionData.PRODUCTS.drone_infantry.sheet.attack)*float(drone.get("damage_scale",1.0)))
	var pen: float = drone.get("strike_pen",FPV_PENETRATION)
	var blast: float = drone.get("strike_blast",0.0)
	var at: Vector2 = target.position
	var operator: String = drone.get("operator","")
	# Transient presentation event, captured before drone/target removal. No damage
	# or observation logic reads it; an unseen hostile strike stays hidden.
	var blue := _units.has(drone.id)
	shots.append({"id":drone.id,"from":drone.position,"to":at,"side":"blue" if blue else "red",
		"remaining":0.35,"impact":"drone","observed":blue or _visible.has(drone.id) or _visible.has(target.id) or _units.has(target.id) or _world_buildings.has(target.id),
		"visual_radius":clampf(blast*World.METRES_PER_UNIT,10.0,22.0)})
	var target_fort := _fortified_cover(target)
	if target_fort != "" and combat_rng.randf() >= Combat.FORTIFIED_DRONE_HIT:
		_land(drone)
		return
	var charge: float = DroneTech.THERMOBARIC if drone.get("thermobaric",false) else 1.0
	var target_scale := Combat.FORTIFIED_AIR_DAMAGE_SCALE*charge if target_fort != "" else 1.0
	_strike_damage(target,base*armor_factor(armor_of(target),pen)*target_scale,operator,true)
	_add_air_suppression(target,drone)
	if blast > 0.0:
		for other: Dictionary in (_units.values() if _enemies.has(drone.id) else _enemies.values()):
			var distance: float = other.position.distance_to(at)
			if other.id == target.id or distance > blast or other.kind == "large_drone":
				continue
			var other_fort := _fortified_cover(other)
			if other_fort != "" and combat_rng.randf() >= Combat.FORTIFIED_DRONE_HIT:
				continue
			var other_scale := Combat.FORTIFIED_AIR_DAMAGE_SCALE*charge if other_fort != "" else 1.0
			_strike_damage(other,base*(1.0-(1.0-HE_EDGE)*distance/blast)*armor_factor(armor_of(other),pen)*other_scale,operator,true)
			_add_air_suppression(other,drone)
		damage_rail_in_blast(at,blast,base)
	_land(drone)

func _strike_damage(target: Dictionary, amount: float, source := "", drone := false) -> void:
	if rail.trains.has(target.get("id","")):
		rail.damage_train(target.id,amount)
		return
	if target.get("kind","") == "bunker":
		var cell: Variant = _bunker_cell(target.get("id",""))
		if cell != null: damage_bunker(cell,amount)
		return
	if target.hp <= 0.0:
		return
	target["under_fire_until"] = combat_clock+Combat.ACTIVE_SHOOTER_SECONDS
	_spill_to_bunker(target,amount)
	# Drone strikes count 1x even from infantry operators (design decision 2026-12-13).
	if drone and not _combatant(source).is_empty(): credit_research_damage(target,amount,source,"red" if _enemies.has(source) else "blue",false)
	elif not drone: credit_research_damage(target,amount,source)
	target.hp = maxf(0.0,target.hp-amount)
	if target.hp <= 0.0:
		_award_kill_xp(target,source)
		if _world_buildings.has(target.id):
			_remove_world_building(target.id)
		elif _neutrals.has(target.id):
			_neutrals.erase(target.id)
		elif _units.has(target.id):
			_remove_unit(target.id)
		else:
			_remove_enemy_unit(target.id)
			_remove_controlled_building(target.id)
			_remembered.erase(target.id)

func _shoot_down_drone(drone: Dictionary, roster: Dictionary, operators: Dictionary) -> void:
	if not drone.get("cargo",[]).is_empty():
		var spilled: Array = drone.cargo
		drone.cargo = []
		roster.erase(drone.id)
		_place_cargo(spilled,drone.position,0.5,roster) # A shot-down transport drops its riders wounded.
	var operator: Dictionary = drone_operator(drone.get("operator",""),operators)
	if not operator.is_empty():
		operator.get("drones",{}).erase(drone.get("slot",drone.drone_role))
	roster.erase(drone.id)
	_update_observations()

func toggle_ew_vehicle(id: String) -> bool:
	var unit: Dictionary = controlled_units().get(id,{})
	if not (unit.get("electronic_warfare",false) or unit.get("variant","") == "mobile_radar") or float(unit.get("hp",0.0)) <= 0.0:
		return false
	unit["ew_active"] = not unit.get("ew_active",true)
	_update_observations()
	return true

func _step_electronic_warfare(delta: float) -> void:
	ElectronicWarfare.step(delta,self) # Capture the signal before Small-UAV interception.
	for side: String in ["blue","red"]:
		var shooters: Dictionary = _units if side == "blue" else _enemies
		var targets: Dictionary = _enemies if side == "blue" else _units
		for shooter: Dictionary in shooters.values():
			var dropped: bool = shooter.get("drone_role","") == "jammer"
			if not shooter.get("electronic_warfare",false) and not dropped:
				continue
			if not dropped and not shooter.get("ew_active",true):
				continue
			var cooldown := maxf(0.0,float(shooter.get("ew_cooldown",0.0))-delta)
			shooter["ew_cooldown"] = cooldown
			if cooldown > 0.0:
				continue
			var best: Dictionary = {}
			var nearest := INF
			for target: Dictionary in targets.values():
				if target.get("drone_role","") == "" or target.get("drone_size","small") != "small" or target.get("fiber",false):
					continue
				var distance: float = shooter.position.distance_to(target.position)
				if distance > shooter.fire_range or distance >= nearest:
					continue
				var observed := _visible.has(target.id) if side == "blue" else red_sees(target)
				if not observed and not dropped:
					continue
				best = target
				nearest = distance
			if best.is_empty():
				continue
			shooter["ew_cooldown"] = 1.0
			if technology(best,"gps_hardened") and combat_rng.randf() < DroneTech.GPS_RESIST:
				continue
			best.hp = 0.0
			_award_kill_xp(best,shooter.id)
			_shoot_down_drone(best,targets,targets)

func visible_targets() -> Array:
	var result: Array = _visible.values().duplicate(true)
	result.append_array(_visible_buildings.values().duplicate(true))
	return result

func contacts() -> Array:
	return _visible.values().duplicate(true)


func contacts_last_seen() -> Array:
	var stale := []
	for id in _remembered:
		if not _visible.has(id):
			stale.append(_remembered[id].duplicate())
	return stale

func equip_kit(kit: String, id: String) -> bool:
	if kit == "javelin": return equip_javelin(id)
	if kit == "sa7": return equip_sa7(id)
	return equip_jammer(id)

# A fitted Jammer starts switched off.
func equip_jammer(id: String) -> bool:
	var unit: Dictionary = controlled_units().get(id,{})
	if unit.get("variant","") != "infantry" or has_kit(unit,"jammer") or other_kit(unit,"jammer") != "":
		return false
	unit["ew"] = true
	return true

func toggle_jammer(id: String) -> bool:
	var unit: Dictionary = controlled_units().get(id,{})
	if not unit.get("ew",false):
		return false
	unit["jamming"] = not unit.get("jamming",false)
	_update_observations()
	return true

func _screened(start: Vector2, end: Vector2) -> bool:
	for effect in shell_effects:
		if effect.type != "smoke":
			continue
		var closest := start if start == end else Geometry2D.get_closest_point_to_segment(effect.position,start,end)
		var radius: float = effect.get("radius",BURST_RADIUS)
		if closest.distance_squared_to(effect.position) <= radius * radius:
			return true
	return false

func fire_shell(id: String, target: Vector2, ammo: String) -> bool:
	var unit: Dictionary = _units.get(id,{})
	if unit.get("kind","") not in BATTERIES or ammo not in ["HE","smoke"]:
		return false
	if not target.is_finite() or not MAP_BOUNDS.has_point(target) or unit.destination != null or unit.reload > 0:
		return false
	if target.distance_to(unit.position) > minf(BATTERIES[unit.kind],unit.get("fire_range",BATTERIES[unit.kind])):
		return false
	if ammo == "HE" and int(unit.get("basic_ammo",{}).get("ammo_shells",1)) <= 0:
		return false
	if ammo == "HE" and unit.get("basic_ammo",{}).has("ammo_shells"):
		unit.basic_ammo["ammo_shells"] = maxi(0,int(unit.basic_ammo.ammo_shells)-1)
	unit.reload = 6.0
	shell_effects.append({"type":ammo,"position":target,"remaining":8.0 if ammo == "smoke" else 0.55})
	if ammo == "HE":
		for roster: Dictionary in [_units,_enemies]:
			for victim: Dictionary in roster.values():
				var distance := target.distance_to(victim.position)
				if distance > BURST_RADIUS or victim.kind == "large_drone":
					continue
				var damage := 54.0 * (1.0 - 0.6 * distance / BURST_RADIUS) * ceilf(4.0*float(unit.hp)/maxf(float(unit.max_hp),0.001))/4.0
				if victim.kind == "armored_car" or (victim.kind == "technical" and victim.engineer):
					damage *= 0.12
				victim.hp = maxf(0,victim.hp-damage)
				if victim.hp == 0:
					roster.erase(victim.id)
	_update_observations()
	return true


func _woods_fire_revealed(subject: Dictionary) -> bool:
	return float(subject.get("woods_reveal_until",-INF)) > combat_clock

func _woods_blocks_ground_sight(observer_pos: Vector2, subject: Dictionary) -> bool:
	if subject.get("kind","") != "rifle" or _terrain(subject.position) != "Woods":
		return false
	if _woods_fire_revealed(subject) or _terrain(observer_pos) == "Woods":
		return false
	var depth := Combat.WOODS_EDGE_SIGHT_M / World.METRES_PER_UNIT
	var subject_pos: Vector2 = subject.position
	var span := observer_pos.distance_to(subject_pos)
	if span <= depth:
		return false
	var dir := (observer_pos - subject_pos) / span
	var near_edge := false
	for angle: float in [0.0, 0.5, -0.5, 1.0, -1.0, 1.3, -1.3]:
		if _terrain(subject_pos + dir.rotated(angle) * depth) != "Woods":
			near_edge = true
			break
	if not near_edge:
		return true
	var probe := depth * 1.5
	while probe < span - 0.5:
		if _terrain(subject_pos + dir * probe) == "Woods":
			return true
		probe += 3.0
	return false

func _can_see(observer: Dictionary, subject: Dictionary, personal := false) -> bool:
	if descending(subject): return true # Paratroopers under canopy show on radar (V2 proposal).
	var point: Vector2 = subject.position
	var distance := point.distance_squared_to(observer.position)
	# Passive EW receivers locate an emitting enemy even through terrain/smoke.
	# Switching off suppresses emission, not passive reception.
	# An active Mobile Radar emits too: enemy EW and active radars locate it (2026-12-13).
	var receiver: bool = observer.get("electronic_warfare",false) or (subject.get("variant","") == "mobile_radar" and radar_range(observer) > 0.0)
	if receiver and emitting(subject) and float(observer.get("hp",0.0)) > 0.0:
		var signal_range := 2.0*float(observer.get("sight",base_sight(observer.kind)))
		if distance <= signal_range*signal_range: return true
	var noe_factor := 0.5 if subject.get("helicopter",false) and not subject.get("landed",false) and technology(subject,"nap_of_the_earth") else 1.0
	var radar := radar_range(observer)*noe_factor
	if radar > 0.0 and (subject.get("drone_role","") != "" or (subject.get("aircraft",false) and not subject.get("landed",false))) and distance <= radar*radar: return true
	var airborne: bool = observer.kind == "large_drone" or observer.get("aircraft",false)
	# Dictionary.get evaluates its fallback eagerly; produced units already carry sight.
	var radius: float = (observer.sight if observer.has("sight") else base_sight(observer.kind))*noe_factor
	radius *= sniper_detection(subject)
	if observer.get("kind","") == "antiair_battery" and float(observer.get("build_remaining",0.0)) <= 0.0:
		radius = maxf(radius,AntiAir.sight(observer))
	# Reject only beyond every possible sensor range before terrain/smoke work.
	# The hill bound is permissive; the exact hill and attached-drone rules below
	# still decide visibility. No observation result is cached or delayed.
	var maximum := absf(radius) if airborne else absf(radius)*maxf(1.0,HILL_SIGHT_BONUS)
	if not airborne and observer.get("drone_active",false):
		maximum = maxf(maximum,absf(attached_sight()))
	if distance > maximum*maximum:
		return false
	if _screened(observer.position,point):
		return false
	if not airborne and World.on_hill(observer.position):
		radius *= HILL_SIGHT_BONUS
	if not airborne and distance <= radius * radius and not _trench_blocks(observer,subject) \
			and not _building_blocks(observer.position,point,subject.get("id","")) \
			and not _woods_blocks_ground_sight(observer.position,subject):
		var firing := float(subject.get("active_fire_until",-INF)) > combat_clock
		if Combat.tunnel_vision(observer) and not firing and not Combat.within_vision(observer,point):
			return false if personal else _attached_sees(observer,subject,distance,airborne,radius)
		var stealth_clear: bool = firing or not subject.get("special_forces",false) or distance <= 12.0*12.0 \
			or (observer.get("watch_direction",Vector2.LEFT) as Vector2).dot(observer.position.direction_to(point)) >= 0.7
		if stealth_clear and field.clear_sight(observer.position,point):
			return true
	if personal: return false
	return _attached_sees(observer,subject,distance,airborne,radius)


func _attached_sees(observer: Dictionary, subject: Dictionary, distance: float, airborne: bool, radius: float) -> bool:
	if not airborne and not observer.get("drone_active",false):
		return false
	var point: Vector2 = subject.position
	var opposing := _units if _enemies.has(observer.get("id","")) else _enemies
	var jam := jam_radius()
	if not _spot_jammers.is_empty() and is_same(opposing,_spot_jammers[0]):
		if not observer.get("fiber",false):
			for at: Vector2 in _spot_jammers[1]:
				if point.distance_to(at) <= jam: return false
	else:
		for jammer: Dictionary in opposing.values():
			if jammer.get("jamming",false) and not observer.get("fiber",false) and point.distance_to(jammer.position) <= jam:
				return false
	var sensor_range := radius if airborne else attached_sight()*sniper_detection(subject)
	return distance <= sensor_range * sensor_range and (
		subject.kind != "rifle" or _terrain(point) != "Woods" or _woods_fire_revealed(subject)
		or (observer.get("drone_role","") == "isr" and technology(observer,"thermals") and distance <= pow(sensor_range*DroneTech.THERMAL_SIGHT,2)))


func _observed(subject: Dictionary) -> bool:
	return _observed_by(subject,_units.values())


# The shortlist changes only which impossible observers are skipped. Every
# candidate still runs the exact sensor/terrain/smoke/jammer/stealth rules.
func _observed_by(subject: Dictionary, observers: Array, building_sensors: Variant = null, sensor_reach: Variant = null) -> bool:
	for observer: Dictionary in observers:
		if _can_see(observer, subject):
			return true
	# A subject outside every building's sight circle cannot be seen by one; non-finite
	# positions keep the full loop so odd input behaves as before.
	if sensor_reach != null and subject.position.is_finite() and not (sensor_reach as Rect2).has_point(subject.position):
		return false
	# Direct queries keep the original fresh/lazy building calculation. Refreshes
	# share only radius setup, never a cached visibility answer.
	var prepared := building_sensors != null
	var buildings: Array = building_sensors if prepared else _world_buildings.values()
	for entry: Dictionary in buildings:
		var building: Dictionary = entry.building if prepared else entry
		if building.hp <= 0.0:
			continue
		var distance: float = building.position.distance_squared_to(subject.position)
		var radius_squared: float
		if prepared:
			radius_squared = entry.radius_squared
		else:
			var radius := maxf(building_sight(),AntiAir.sight(building)) if float(building.get("build_remaining",0.0)) <= 0.0 else building_sight()
			radius_squared = radius*radius
		radius_squared *= pow(sniper_detection(subject),2.0)
		if distance > radius_squared:
			continue
		if _screened(building.position,subject.position):
			continue
		if subject.get("special_forces",false) and distance > 12.0*12.0:
			continue
		if _building_blocks(building.position,subject.position,subject.get("id",""),building.id):
			continue
		if _woods_blocks_ground_sight(building.position,subject):
			continue
		var from := World.locate(building.position)
		var to := World.locate(subject.position)
		if from.district == "central" and to.district == "central" \
				and not field.clear_sight(from.local,to.local):
			continue
		return true
	return false


func _building_sensors() -> Array:
	var sensors := []
	var standard := building_sight()
	for building: Dictionary in _world_buildings.values():
		if building.hp <= 0.0:
			continue
		var radius := maxf(standard,AntiAir.sight(building)) if float(building.get("build_remaining",0.0)) <= 0.0 else standard
		sensors.append({"building":building,"radius_squared":radius*radius})
	return sensors


# Bounding box of every building sight circle for one refresh (unbounded if any input is odd).
func _sensor_reach(sensors: Array) -> Rect2:
	var unbounded := Rect2(Vector2(-1e18,-1e18),Vector2(2e18,2e18))
	var low := Vector2(INF,INF)
	var high := Vector2(-INF,-INF)
	for entry: Dictionary in sensors:
		var at: Vector2 = entry.building.position
		var radius_squared: float = entry.radius_squared
		if not at.is_finite() or not is_finite(radius_squared):
			return unbounded
		var radius := sqrt(radius_squared)*1.000001+0.001
		low = low.min(at-Vector2.ONE*radius)
		high = high.max(at+Vector2.ONE*radius)
	if sensors.is_empty():
		return Rect2()
	return Rect2(low,high-low)


# Local to one synchronous refresh: positions/settings are never retained across ticks.
# {} means "scan everyone". Keep each maximum in sync with _can_see's.
func _observation_grid(observers: Array) -> Dictionary:
	if observers.is_empty(): return {}
	# Airborne and radar sensors first, the rest after them in reverse order.
	var ordered := []
	ordered.resize(observers.size())
	var front := 0
	var back := observers.size()
	for observer: Dictionary in observers:
		if observer.kind == "large_drone" or observer.get("aircraft",false) or radar_range(observer) > 0.0:
			ordered[front] = observer
			front += 1
		else:
			back -= 1
			ordered[back] = observer
	var positions := PackedVector2Array()
	var maxima := PackedFloat64Array()
	for observer: Dictionary in ordered:
		var airborne: bool = observer.kind == "large_drone"
		var radius: float = observer.sight if observer.has("sight") else base_sight(observer.kind)
		if observer.kind == "antiair_battery" and float(observer.get("build_remaining",0.0)) <= 0.0:
			radius = maxf(radius,AntiAir.sight(observer))
		var maximum := absf(radius) if airborne else absf(radius)*maxf(1.0,HILL_SIGHT_BONUS)
		maximum = maxf(maximum,radar_range(observer))
		if observer.get("electronic_warfare",false): maximum = maxf(maximum,absf(radius)*2.0)
		if not airborne and observer.get("drone_active",false):
			maximum = maxf(maximum,absf(attached_sight()))
		positions.append(observer.position)
		maxima.append(maximum)
	return {"observers":ordered,"positions":positions,"maxima":maxima}


# The observers _can_see would not reject at its first (maximum-range) test: skipping the
# others changes no answer and saves most calls in a fight.
func _observation_candidates(subject: Dictionary, observers: Array, grid: Dictionary) -> Array:
	var at: Vector2 = subject.position
	if grid.is_empty() or not at.is_finite():
		return observers
	var ordered: Array = grid.observers
	var result := []
	for i: int in _combat_kernel.Within(at,grid.positions,grid.maxima):
		result.append(ordered[i])
	return result


# _observation_candidates for every subject, in one kernel call instead of one per subject.
func _observation_candidates_each(subjects: Array, observers: Array, grid: Dictionary) -> Array:
	if grid.is_empty(): return subjects.map(func(_subject): return observers)
	var points := PackedVector2Array()
	for subject: Dictionary in subjects: points.append(subject.position)
	var flat: PackedInt32Array = _combat_kernel.WithinEach(points,grid.positions,grid.maxima)
	var ordered: Array = grid.observers
	var lists := []
	var at := 0
	for i in subjects.size():
		var count := flat[at]
		at += 1
		if count < 0:
			lists.append(observers)
			continue
		var list := []
		for k in count: list.append(ordered[flat[at+k]])
		at += count
		lists.append(list)
	return lists


# A spotting refresh moves nothing, so the opposing side's jammers are listed once for it (see _attached_sees).
var _spot_jammers: Array = [] # [roster, positions] while a refresh runs.

func _begin_spot(opposing: Dictionary) -> void:
	var positions: Array[Vector2] = []
	for unit: Dictionary in opposing.values():
		if unit.get("jamming",false): positions.append(unit.position)
	_spot_jammers = [opposing,positions]

func _end_spot() -> void:
	_spot_jammers = []


func _update_observations() -> void:
	_invalidate_red_sight()
	_begin_pass_footprints()
	field.begin_wall_pass()
	_visible.clear()
	_visible_buildings.clear()
	var observers := _units.values()
	var grid := _observation_grid(observers)
	var building_sensors := _building_sensors()
	var reach := _sensor_reach(building_sensors)
	_begin_spot(_enemies)
	var enemies := _enemies.values()
	var neutrals := _neutrals.values()
	var candidates := _observation_candidates_each(enemies+neutrals,observers,grid)
	for i in enemies.size():
		var enemy: Dictionary = enemies[i]
		if descending(enemy) or _observed_by(enemy,candidates[i],building_sensors,reach):
			var report := {"id":enemy.id, "kind":enemy.kind, "position":enemy.position}
			_remembered[enemy.id] = report
			_visible[enemy.id] = report.merged({"hp":enemy.hp, "max_hp":enemy.max_hp})
	for i in neutrals.size():
		var neutral: Dictionary = neutrals[i]
		if _in_bounds(neutral.position) and _observed_by(neutral,candidates[enemies.size()+i],building_sensors,reach):
			_visible[neutral.id] = {"id":neutral.id,"kind":neutral.kind,"position":neutral.position,
				"hp":neutral.hp,"max_hp":neutral.max_hp}
	for id: String in _world_buildings:
		var building: Dictionary = _world_buildings[id]
		if building.hp > 0.0:
			_visible_buildings[id] = {"id":id,"kind":building.kind,"position":building.position,
				"hp":building.hp,"max_hp":building.max_hp,"armor":building.armor,"owner":"blue"}
	# _can_see rejects observers beyond their maximum sensor range, so the same
	# refresh-local shortlist is exact here; it still runs every rule fresh.
	var unseen := _remembered.keys().filter(func(id): return not _visible.has(id))
	var reports := unseen.map(func(id): return _remembered[id])
	candidates = _observation_candidates_each(reports,observers,grid)
	for i in unseen.size():
		var report: Dictionary = reports[i]
		for observer: Dictionary in candidates[i]:
			if observer.kind != "large_drone" and observer.position.distance_to(report.position) <= Sector.PICK_RADIUS and _can_see(observer,report):
				_remembered.erase(unseen[i])
				break
	_end_spot()
	field.end_wall_pass()
	_end_pass_footprints()


const TRENCH_SIDES := [Vector2i.LEFT,Vector2i.RIGHT,Vector2i.UP,Vector2i.DOWN]

# Waypoints through connected trench pieces from `from` to `to`, or empty when they are not one network.
func trench_path(from: Vector2, to: Vector2) -> PackedVector2Array:
	var start := Battlefield.fine_key(from)
	var goal := Battlefield.fine_key(to)
	if field.structures.get(start,"") != "trench" or field.structures.get(goal,"") != "trench":
		return PackedVector2Array()
	var back := {start:start}
	var queue: Array[Vector2i] = [start]
	var head := 0
	while head < queue.size() and not back.has(goal):
		var cell := queue[head]
		head += 1
		for side: Vector2i in TRENCH_SIDES:
			var next := cell+side
			if not back.has(next) and field.structures.get(next,"") == "trench":
				back[next] = cell
				queue.append(next)
	if not back.has(goal): return PackedVector2Array()
	var points := PackedVector2Array([to])
	var step := goal
	while step != start:
		step = back[step]
		points.insert(0,Battlefield.key_center(step))
	# Pull straight runs taut from the actual position. Reissuing a move must not
	# send a squad back to its current piece's centre, and turns must stay inside
	# the connected channel instead of clipping its soil corners.
	var smooth := PackedVector2Array()
	var at := from
	var index := 0
	while index < points.size():
		var reach := points.size()-1
		while reach > index and not _trench_channel_clear(at,points[reach]): reach -= 1
		if not at.is_equal_approx(points[reach]): smooth.append(points[reach])
		at = points[reach]
		index = reach+1
	return smooth if not smooth.is_empty() else PackedVector2Array([to])

func _trench_channel_clear(from: Vector2, to: Vector2) -> bool:
	var steps := maxi(1,ceili(from.distance_to(to)/(Battlefield.FINE*0.1)))
	for i in steps+1:
		if field.piece_at(from.lerp(to,float(i)/steps)) != "trench": return false
	return field._rocks_clear(from,to) and field.clear_segment(from,to)

# Climbing over the edge is exposed; ordinary movement along the channel retains cover.
func in_trench(unit: Dictionary) -> bool:
	return unit.get("kind","") == "rifle" and float(unit.get("trench_climb_remaining",0.0)) <= 0.0 and field.piece_at(unit.position) == "trench"

const ROAD_SEARCH_CELLS := 25000 # Haulers' and builders' road search gives up beyond this (trade trucks have no cap).
func _compute_route(unit: Dictionary, from: Vector2, target: Vector2) -> PackedVector2Array:
	var points := PackedVector2Array([target])
	var movement_kind: String = unit.get("move_kind",unit.kind)
	var along_trench := trench_path(from,target) if movement_kind == "rifle" and theatre else PackedVector2Array()
	var roaded := false
	if not along_trench.is_empty():
		points = along_trench
	elif movement_kind != "large_drone":
		# Outpost and Stonecross share the battlefield router, including built walls.
		if theatre:
			var by_road := _main_road_route(from, target, movement_kind) if movement_kind != "rifle" else PackedVector2Array()
			if not by_road.is_empty():
				points = by_road
				roaded = true
			elif (_is_road_hauler(unit) or unit.get("builder",false)) and not field.road_cells.is_empty():
				points = field.road_preferred_route(from, target, ROAD_SEARCH_CELLS)
				roaded = not points.is_empty()
				if points.is_empty() and from != target:
					points = World.route(from, target, movement_kind, field)
			else:
				points = World.route(from, target, movement_kind, field)
		elif terrain_district == "central":
			points = field.route(from, target, movement_kind)
		else:
			points = Atlas.route(terrain_district, from, target, movement_kind)
	if points.is_empty() and from != target:
		return PackedVector2Array()
	if movement_kind != "large_drone" and along_trench.is_empty():
		var avoided := avoid_buildings(from,points,movement_kind)
		if avoided.is_empty() and roaded and from != target: # The combined building/rock search can reject a road leg; try the ordinary route.
			var plain := World.route(from, target, movement_kind, field)
			if not plain.is_empty(): avoided = avoid_buildings(from,plain,movement_kind)
		points = avoided
	return points

# Vehicles ride the wide roads when that is cheaper than the straight line, off-road distance counting
# OFF_ROAD_COST times as much (user, 2026-11-28). Roads of one side meet at the hub. Empty: take the ordinary route.
const MIN_ROAD_RIDE := 25.0 # Map units; shorter rides are not worth the turn.
func _main_road_route(from: Vector2, target: Vector2, movement_kind: String) -> PackedVector2Array:
	var off := Battlefield.OFF_ROAD_COST
	var best := from.distance_to(target)*off
	var ride: Array = []
	for entry: Array in Battlefield.main_roads:
		var on := Geometry2D.get_closest_point_to_segment(from,entry[0],entry[1])
		for exit: Array in Battlefield.main_roads:
			if entry[2] != exit[2]: continue
			var leave := Geometry2D.get_closest_point_to_segment(target,exit[0],exit[1])
			var same: bool = entry == exit
			var length: float = on.distance_to(leave) if same else on.distance_to(entry[0])+exit[0].distance_to(leave)
			var between: float = 0.0 if same else entry[0].distance_to(exit[0])
			var cost: float = length+off*(from.distance_to(on)+target.distance_to(leave)+between)
			if length >= MIN_ROAD_RIDE and cost < best:
				best = cost
				ride = [on,leave] if same else [on,entry[0],exit[0],leave]
	var points := PackedVector2Array()
	if ride.is_empty(): return points
	var at: Vector2 = from
	if from.distance_to(ride[0]) > 1.0:
		points = World.route(from,ride[0],movement_kind,field)
		if points.is_empty(): return points
	at = ride[0]
	for i in range(1,ride.size()):
		var road_leg := field._detour_walls(at,PackedVector2Array([ride[i]]),true)
		if road_leg.is_empty(): return PackedVector2Array()
		points.append_array(road_leg)
		at = ride[i]
	if at.distance_to(target) > 0.1:
		var leg := World.route(at,target,movement_kind,field)
		if leg.is_empty(): return PackedVector2Array()
		points.append_array(leg)
	return points

func _assign_route(unit: Dictionary, target: Vector2) -> bool:
	if unit.get("immobile",false): return false
	unit.erase("fire_mission")
	var points := _compute_route(unit, unit.position, target)
	if points.is_empty() and unit.position != target:
		return false
	unit.route = points
	unit.destination = target if unit.position != target else null
	if unit.has("artillery") and unit.destination != null and float(unit.get("gun_deployment",0.0)) > 0.0:
		unit["gun_action"] = "recover"
	if unit.get("aircraft",false) and unit.destination != null:
		unit["landed"] = false # Take off.
	return true


# Buildings are solid to ground movement (theatre). Detours a route around every building footprint
# its legs would cross; a building the leg starts at (within a metre or two) or the final target
# stands in does not block, so units leave their bay and miners still enter their mine.
const BUILDING_STOP := 1.0 # Legs may not cross a footprint grown by this much.
const BUILDING_DETOUR := 3.0 # Detour corners sit this far off the footprint.

func avoid_buildings(start: Vector2, points: PackedVector2Array, movement_kind := "rifle") -> PackedVector2Array:
	if not theatre or points.is_empty() or route_buildings().is_empty():
		return points
	var goal := points[points.size()-1]
	var rects: Array[Rect2] = []
	for id: String in route_buildings():
		var rect := _footprint(route_buildings()[id])
		if not rect.grow(BUILDING_STOP).has_point(goal):
			rects.append(rect)
	if rects.is_empty():
		return points
	# Route buildings, rocks and terrain in one search. Sequential detours can
	# send a unit around a factory straight through an adjacent boulder.
	if Battlefield.BOUNDS.has_point(start) and Array(points).all(func(p): return Battlefield.BOUNDS.has_point(p)):
		var previous := field.navigation_obstacles
		field.navigation_obstacles = []
		for rect: Rect2 in rects:
			if not rect.grow(BUILDING_STOP).has_point(start):
				field.navigation_obstacles.append(rect.grow(BUILDING_STOP))
		var combined := field._detour_walls(start,points,movement_kind != "rifle")
		field.navigation_obstacles = previous
		return combined
	var result := PackedVector2Array()
	var from := start
	for point: Vector2 in points:
		_detour_leg(from,point,rects,result,0)
		from = point
	return result


func _leg_blocked_by(a: Vector2, b: Vector2, rect: Rect2) -> bool:
	var stop := rect.grow(BUILDING_STOP)
	if stop.has_point(a):
		return false # Leaving the building's own yard is always allowed.
	if stop.has_point(b):
		return true
	var corners := [stop.position,Vector2(stop.end.x,stop.position.y),stop.end,Vector2(stop.position.x,stop.end.y)]
	for i in 4:
		if Geometry2D.segment_intersects_segment(a,b,corners[i],corners[(i+1)%4]) != null:
			return true
	return false


func _detour_leg(a: Vector2, b: Vector2, rects: Array[Rect2], out: PackedVector2Array, depth: int) -> void:
	var blocker := -1
	var best := INF
	for i in rects.size():
		if _leg_blocked_by(a,b,rects[i]):
			var near := a.distance_squared_to(rects[i].get_center())
			if near < best:
				best = near
				blocker = i
	if blocker < 0 or depth >= 6:
		out.append(b)
		return
	var ring := rects[blocker].grow(BUILDING_DETOUR)
	var c := [ring.position,Vector2(ring.end.x,ring.position.y),ring.end,Vector2(ring.position.x,ring.end.y)]
	var choice: Array = []
	var shortest := INF
	for i in 4:
		for pair: Array in [[c[i]],[c[i],c[(i+1)%4]],[c[i],c[(i+3)%4]]]:
			var length := 0.0
			var prev := a
			var clear := true
			for node: Vector2 in pair+[b]:
				length += prev.distance_to(node)
				if _leg_blocked_by(prev,node,rects[blocker]):
					clear = false
					break
				prev = node
			if clear and length < shortest:
				shortest = length
				choice = pair
	if choice.is_empty():
		out.append(b) # Boxed in: let the unit through rather than stranding it.
		return
	var prev := a
	for node: Vector2 in choice+[b]:
		_detour_leg(prev,node,rects,out,depth+1)
		prev = node


# Right-drag formation (user, 2026-11-21): a line across `facing`, up to `per_rank` wide, further ranks
# behind it. Offsets are centred on the order point and returned in slot order (front rank, left to right).
# Starting formations (user, 2026-11-22): "line" and "column" (single file along `facing`, front first).
const Formations = preload("res://campaign/formations.gd")
const FORMATIONS := ["line","column"]
# Rank sizes front to back. `weights` is in slot order (heavy, 0, first). Wedge: one at the point, then pairs
# spreading back; Armor Front: the heavy units form the front rank, everyone else lines up behind.
static func formation_ranks(count: int, shape: String, weights: Array = [], per_rank := 8) -> Array[int]:
	var sizes: Array[int] = []
	var left := count
	if shape == "column": per_rank = 1
	if shape == "wedge":
		while left > 0:
			var n := 1 if sizes.is_empty() else mini(2,left)
			sizes.append(n)
			left -= n
		return sizes
	if shape == "armor_front" or shape == "early_balanced":
		var heavy := mini(weights.count(0),per_rank)
		if heavy > 0:
			sizes.append(heavy)
			left -= heavy
	while left > 0:
		var n := mini(per_rank,left)
		sizes.append(n)
		left -= n
	return sizes

static func formation_offsets(count: int, facing: Vector2, spacing: float, per_rank := 8, shape := "line", weights: Array = []) -> Array[Vector2]:
	var forward := facing.normalized() if facing.length() > 0.0001 else Vector2.LEFT
	var right := Vector2(-forward.y,forward.x)
	var offsets: Array[Vector2] = []
	var ranks := formation_ranks(count,shape,weights,per_rank)
	for r in ranks.size():
		var n: int = ranks[r]
		for j in n:
			var lateral := j-(n-1)*0.5
			if shape == "wedge" and r > 0: lateral = (-1.0 if j == 0 else 1.0)*r*0.8
			if shape == "early_balanced" and r == 0 and not weights.is_empty() and weights[0] == 0: lateral *= 1.7 # Cavalry screen spread wide.
			offsets.append(right*lateral*spacing-forward*(r-(ranks.size()-1)*0.5)*spacing)
	return offsets

# Heavy-in-front slot rule for mixed groups: lower weight value takes the front slots. Vehicles lead infantry.
static func formation_weight(unit: Dictionary) -> int:
	return {"cavalry":0,"armor":0,"infantry":1}.get(Formations.role_of(unit),2)

# Commanders (user, 2026-11-22). A recruited Commander is an unarmed one-person unit. Binding him to a group
# (Ctrl+G, or Ctrl+1-9) embeds him in the nearest other unit: he leaves the roster and rides inside that host as
# host.commander = {id,hp,max_hp,kills,group}. Kills by the host or any unit in `group` add to his kills. He cannot
# be hit while embedded; when the host dies he steps out where it fell ("dies last"), keeping his kills.
func is_commander(id: String) -> bool:
	return bool(_units.get(id,{}).get("commander_officer",false))

# A Commander on the map for `site`: walking, riding in a unit, or carried in a transport or train.
func commander_in_service(site: String) -> bool:
	var side := controlled_side
	var pending: Array = controlled_units().values()
	for tr: Dictionary in rail.trains.values():
		if String(tr.get("side","blue")) == side: pending.append_array(tr.get("passengers",[]))
	while not pending.is_empty():
		var unit: Dictionary = pending.pop_back()
		if unit.get("commander_officer",false) and unit.get("home_site_id","") == site: return true
		if unit.has("commander") and unit.commander.get("site",unit.get("home_site_id","")) == site: return true
		pending.append_array(unit.get("cargo",[]))
	return false

func bind_commander(group: Array) -> String:
	var members: Array[String] = []
	for id in group:
		if _units.has(id) and not members.has(id): members.append(id)
	var officers: Array[String] = members.filter(func(id): return is_commander(id))
	var troops: Array[String] = members.filter(func(id): return not is_commander(id))
	if troops.is_empty(): return "Select a Commander with the units he will lead"
	if officers.is_empty():
		var led := troops.filter(func(id): return _units[id].has("commander"))
		if led.is_empty(): return "No Commander in the selection"
		for id in led: _units[id].commander.group = troops.duplicate() # Rebind an embedded Commander to this group.
		return ""
	var free := troops.filter(func(id): return not _units[id].has("commander"))
	for officer in officers:
		if free.is_empty(): return "Every unit in the group already has a Commander"
		var unit: Dictionary = _units[officer]
		free.sort_custom(func(a,b): return _units[a].position.distance_squared_to(unit.position) < _units[b].position.distance_squared_to(unit.position))
		_embed_commander(officer,free.pop_front(),troops)
	return ""

func _embed_commander(officer_id: String, host_id: String, group: Array) -> void:
	var unit: Dictionary = _units[officer_id]
	_units[host_id]["commander"] = {"id":officer_id,"hp":unit.hp,"max_hp":unit.max_hp,"kills":int(unit.get("cdr_kills",0)),"group":group.duplicate(),"site":unit.get("home_site_id","")}
	_units.erase(officer_id)

func commander_board_error(officer_id: String, host_id: String) -> String:
	if not is_commander(officer_id): return "Only a Commander can ride in a unit"
	var host: Dictionary = _units.get(host_id,{})
	if host.is_empty() or host_id == officer_id or is_commander(host_id): return "Pick another of your units to board"
	if host.has("commander"): return "%s already has a Commander" % host_id
	if host.get("drone_role","") != "": return "A Commander cannot ride in a UAV"
	if host.get("cargo_truck",false): return "A Commander cannot ride in a Cargo Truck"
	return ""

# Right-click a unit with a Commander selected: he walks to it and embeds on arrival (at once when in reach).
func submit_board_commander(officer_id: String, host_id: String, group: Array = []) -> String:
	var error := commander_board_error(officer_id,host_id)
	if error != "": return error
	var troops: Array = group.filter(func(id): return _units.has(id) and not is_commander(id))
	if not troops.has(host_id): troops.append(host_id)
	var officer: Dictionary = _units[officer_id]
	if officer.position.distance_to(_units[host_id].position) <= BOARD_REACH:
		_embed_commander(officer_id,host_id,troops)
		return ""
	if not submit_move(officer_id,_units[host_id].position): return "No route to %s" % host_id
	officer["embark"] = {"host":host_id,"group":troops}
	return ""

func _step_embark() -> void:
	for id: String in _units.keys():
		var officer: Dictionary = _units.get(id,{})
		var plan: Dictionary = officer.get("embark",{})
		if plan.is_empty(): continue
		if commander_board_error(id,plan.host) != "":
			officer.erase("embark")
		elif officer.position.distance_to(_units[plan.host].position) <= BOARD_REACH:
			_embed_commander(id,plan.host,plan.group)
		elif officer.destination == null:
			if not submit_move(id,_units[plan.host].position): officer.erase("embark")
			else: officer["embark"] = plan

# The host's Commander steps out beside it, keeping his hp and kills.
func leave_commander(host_id: String) -> String:
	var host: Dictionary = _units.get(host_id,{})
	var record: Dictionary = host.get("commander",{})
	if record.is_empty(): return "No Commander aboard"
	var out := add_product("commander",host.position+Vector2(BOARD_REACH*0.5,0))
	if out == "": return "No room to step out"
	_restore_commander(out,record)
	host.erase("commander")
	return ""

# A Commander who steps out keeps his hp, kills and home site (not whichever site is stepping).
func _restore_commander(id: String, record: Dictionary) -> void:
	_units[id].hp = record.hp
	_units[id]["cdr_kills"] = int(record.kills)
	if record.get("site","") != "": _units[id]["home_site_id"] = record.site

func _credit_commanders(source: String) -> void:
	if source == "": return
	for host: Dictionary in _units.values():
		var record: Dictionary = host.get("commander",{})
		if record.is_empty() or not (source == host.id or record.group.has(source)): continue
		record.kills = int(record.kills)+1
		commander_best_kills = maxi(commander_best_kills,int(record.kills))

# Removes a dead unit; an embedded Commander steps out where it fell.
func _remove_unit(id: String) -> void:
	var unit: Dictionary = _units.get(id,{})
	_vehicle_death(unit,"blue")
	_units.erase(id)
	var record: Dictionary = unit.get("commander",{})
	_hand_on_flank(id,record if not record.is_empty() else unit.get("orphan_script",{}))
	if record.is_empty(): return
	var out := add_product("commander",unit.position)
	if out == "": return
	_restore_commander(out,record)

func _remove_enemy_unit(id: String) -> void:
	var unit: Dictionary = _enemies.get(id,{})
	_vehicle_death(unit,"red")
	_enemies.erase(id)
	if unit.has("claimed_deposit"): lost_claims.append(unit)
	if unit.get("structure",false): _detonate_ammo_cache(unit)
	_hand_on_flank(id,unit.get("orphan_script",{}),"red")

func _vehicle_death(unit: Dictionary, side: String) -> void:
	if unit.is_empty() or float(unit.get("hp",1.0)) > 0.0 or unit.get("structure",false): return
	if unit.get("kind","") not in ["technical","armored_car","delivery_truck"] and not unit.get("aircraft",false): return
	shots.append({"id":unit.id,"from":unit.position,"to":unit.position,"side":side,
		"remaining":0.8,"impact":"vehicle_death","visual_radius":9.0 if armor_of(unit) > 0.0 else 6.0,
		"observed":side == "blue" or _observed(unit)})

# A flank order outlives whoever holds it: a surviving member of the group takes it on (`orphan_script`).
func _hand_on_flank(lost: String, record: Dictionary, side := "blue") -> void:
	if record.get("script","") not in ["left_flank","right_flank"]: return
	var roster: Dictionary = _enemies if side == "red" else _units
	for id: String in record.group:
		if id == lost or not roster.has(id) or roster[id].hp <= 0.0 or roster[id].has("commander"): continue
		roster[id]["orphan_script"] = {"script":record.script,"flank":record.flank,"group":record.group}
		return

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
	var halves: Array = Formations.flank_halves(roles)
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


# ---------------------------------------------------------------- fire & maneuver: prone, cover, spacing, bounding advance

func can_go_prone(unit: Dictionary) -> bool:
	return not unit.is_empty() and unit.get("kind","") == "rifle" and unit.get("drone_role","") == "" \
		and not unit.get("aircraft",false) and not descending(unit) and float(unit.get("hp",0.0)) > 0.0

func is_prone(unit: Dictionary) -> bool:
	return unit.get("kind","") == "rifle" and unit.get("prone",false) and unit.get("destination") == null

func _wake_from_prone(unit: Dictionary, fast := false) -> void:
	if unit.get("prone",false):
		unit.erase("prone")
		unit.erase("prone_down_s")
		var stand := minf(0.4,Combat.PRONE_SECONDS) if fast else Combat.PRONE_SECONDS
		if stand > 0.0: unit["prone_up_s"] = stand
		else: unit.erase("prone_up_s")
	elif float(unit.get("prone_down_s",0.0)) > 0.0:
		var spent := maxf(0.0,Combat.PRONE_SECONDS-float(unit.prone_down_s))
		unit.erase("prone_down_s")
		var stand := minf(0.4,spent) if fast else spent
		if stand > 0.05: unit["prone_up_s"] = stand

func set_unit_prone(unit: Dictionary, down: bool) -> bool:
	if not can_go_prone(unit): return false
	if down:
		if in_bunker(unit) or in_trench(unit): return false
		unit.destination = null
		unit.route = PackedVector2Array()
		unit.erase("prone_up_s")
		unit.erase("seeking_cover")
		unit.erase("prone_on_arrival")
		if unit.get("prone",false) or float(unit.get("prone_down_s",0.0)) > 0.0: return true
		if Combat.PRONE_SECONDS <= 0.0: unit["prone"] = true
		else: unit["prone_down_s"] = Combat.PRONE_SECONDS
		return true
	if not unit.get("prone",false) and float(unit.get("prone_down_s",0.0)) <= 0.0: return false
	_wake_from_prone(unit)
	return true

func submit_prone(id: String, down := true, side := controlled_side) -> String:
	var roster := _enemies if side == "red" else _units
	var unit: Dictionary = roster.get(id,{})
	if not can_go_prone(unit): return "Only infantry on foot can go prone"
	if down and (in_bunker(unit) or in_trench(unit)): return "Already in fortified cover"
	unit["last_order_clock"] = combat_clock
	unit.erase("retro")
	unit.erase("bound_drill")
	if down:
		if side == controlled_side: submit_stop(id)
		else:
			unit.destination = null
			unit.route = PackedVector2Array()
			unit.erase("attack_move")
	return "" if set_unit_prone(unit,down) else "Already standing"

func toggle_prone(ids: Array, side := controlled_side) -> Dictionary:
	var roster := _enemies if side == "red" else _units
	var eligible: Array = ids.filter(func(id): return can_go_prone(roster.get(id,{})))
	if eligible.is_empty(): return {"count":0,"down":true,"error":"Only infantry on foot can go prone"}
	var any_not_down := eligible.any(func(id):
		var u: Dictionary = roster[id]
		return not u.get("prone",false) and float(u.get("prone_down_s",0.0)) <= 0.0 and not in_bunker(u) and not in_trench(u))
	var changed := 0
	var last_err := ""
	for id: String in eligible:
		var err := submit_prone(id,any_not_down,side)
		if err == "": changed += 1
		elif last_err == "": last_err = err
	return {"count":changed,"down":any_not_down,"error":"" if changed > 0 else last_err}

func _step_prone_unit(unit: Dictionary, delta: float) -> void:
	if float(unit.get("prone_down_s",0.0)) > 0.0:
		if unit.destination != null or descending(unit) or in_bunker(unit) or in_trench(unit):
			unit.erase("prone_down_s")
			return
		unit.prone_down_s = maxf(0.0,float(unit.prone_down_s)-delta)
		if unit.prone_down_s <= 0.0:
			unit.erase("prone_down_s")
			unit["prone"] = true

func is_armored_cover_vehicle(unit: Dictionary) -> bool:
	return not unit.is_empty() and float(unit.get("hp",0.0)) > 0.0 and float(unit.get("armor",0.0)) > 0.0 \
		and not is_air(unit) and not unit.get("aircraft",false) and unit.get("drone_role","") == "" \
		and unit.get("kind","") != "rifle" and not unit.get("structure",false) and not is_building(unit) \
		and not unit.has("artillery") and not unit.get("train",false)

func unit_spacing_units() -> float:
	return Combat.UNIT_SPACING_M/World.METRES_PER_UNIT

func _unit_needs_spacing(unit: Dictionary) -> bool:
	return not unit.is_empty() and float(unit.get("hp",0.0)) > 0.0 and not is_air(unit) and not unit.get("aircraft",false) \
		and unit.get("drone_role","") == "" and not is_building(unit) and not unit.get("structure",false) \
		and not unit.get("train",false) and unit.get("kind","") != "delivery_truck" \
		and not unit.has("boarding") and not unit.has("boarding_train") and not unit.has("sniper_host") \
		and not descending(unit) and float(unit.get("trench_climb_remaining",0.0)) <= 0.0

func _slot_clear_for(unit: Dictionary, point: Vector2, claimed: Array = [], min_dist := -1.0) -> bool:
	var spacing := unit_spacing_units() if min_dist < 0.0 else min_dist
	if spacing <= 0.0: return true
	var s2 := spacing*spacing*0.85
	for taken: Vector2 in claimed:
		if point.distance_squared_to(taken) < s2: return false
	for roster: Dictionary in [_units,_enemies]:
		for other: Dictionary in roster.values():
			if other.id == unit.id or not _unit_needs_spacing(other): continue
			if other.get("sniper_host","") == unit.id or other.get("boarding","") == unit.id: continue
			if other.get("destination") == null and other.position.distance_squared_to(point) < s2: return false
			if other.get("destination") is Vector2 and (other.destination as Vector2).distance_squared_to(point) < s2: return false
	return true

func _free_ground_slot(unit: Dictionary, goal: Vector2, claimed: Array = []) -> Vector2:
	if not _unit_needs_spacing(unit) or _slot_clear_for(unit,goal,claimed): return goal
	var spacing := maxf(1.0,unit_spacing_units())
	var move_kind: String = unit.get("move_kind",unit.kind)
	var want_trench := move_kind == "rifle" and field.piece_at(goal) == "trench"
	for ring in range(1,5):
		var count := ring*8
		var r := spacing*ring
		for k in count:
			var cand := goal+Vector2.from_angle(TAU*k/count)*r
			if not _in_bounds(cand) or not _passable(cand,move_kind) or field.rock_at(cand): continue
			if want_trench and field.piece_at(cand) != "trench": continue
			if _slot_clear_for(unit,cand,claimed,spacing): return cand
	return goal

func _unit_threat_dir(unit: Dictionary, side: String) -> Vector2:
	if unit.has("suppression_direction") and (unit.suppression_direction as Vector2).length_squared() > 0.01:
		return (unit.suppression_direction as Vector2).normalized()
	if unit.has("threat_from") and combat_clock-float(unit.get("threat_at",-INF)) <= 6.0 and not unit.position.is_equal_approx(unit.threat_from):
		return unit.position.direction_to(unit.threat_from)
	var opponents := _units if side == "red" else _enemies
	var best_d := INF
	var best_pos := Vector2.INF
	for foe: Dictionary in opponents.values():
		if float(foe.get("hp",0.0)) <= 0.0 or is_air(foe) or foe.get("structure",false): continue
		var seen := red_sees(foe) if side == "red" else _visible.has(foe.id)
		if not seen: continue
		var d: float = unit.position.distance_to(foe.position)
		if d < best_d:
			best_d = d
			best_pos = foe.position
	if best_pos.is_finite() and not unit.position.is_equal_approx(best_pos):
		return unit.position.direction_to(best_pos)
	var watch: Vector2 = unit.get("watch_direction",Vector2.RIGHT if side == "blue" else Vector2.LEFT)
	return watch.normalized() if watch.length_squared() > 0.01 else Vector2.RIGHT

func _elevation_m(point: Vector2) -> float:
	if Map.enabled: return Map.height_at(World.to_metres(point))
	var t := _terrain(point)
	return 30.0 if t == "Mountain" else (18.0 if t == "Hills" else 0.0)

func _high_ground(point: Vector2, ground: String) -> bool:
	return ground in ["Hills","Mountain"] or (theatre and World.on_hill(point))

func _route_ok(unit: Dictionary, point: Vector2) -> bool:
	if unit.position.distance_to(point) <= 0.5: return true
	var probe := unit.duplicate()
	return _assign_route(probe,point)

# Best cover within 25 m in strict priority: Bunker > Trench/Building/Wall/Dug-in > Woods > High Ground > Behind Vehicle > Prone.
func _best_cover_for_unit(unit: Dictionary, origin: Vector2, side: String, claimed: Array, claimed_bunkers: Dictionary, radius_m := Combat.COVER_SEARCH_M) -> Dictionary:
	var search_r := radius_m/World.METRES_PER_UNIT
	var spacing := unit_spacing_units()
	var threat := _unit_threat_dir(unit,side)
	var lee := -threat
	var at_origin := origin.distance_to(unit.position) <= 0.75
	var cur_cover := cover_of(unit) if at_origin else ""
	if cur_cover == "Prone": cur_cover = ""
	var cur_val := float(Combat.COVER.get(cur_cover,0.0))

	# 1. Bunker (75%)
	if cur_cover == "Bunker":
		claimed_bunkers[Battlefield.cell_at(unit.position)] = true
		return {"action":"hold","point":unit.position,"cover":"Bunker"}
	var min_c := Battlefield.cell_at(origin-Vector2.ONE*search_r)
	var max_c := Battlefield.cell_at(origin+Vector2.ONE*search_r)
	var best_bunker := Vector2.INF
	var best_bunker_cell := Vector2i.ZERO
	var best_bd := INF
	for cx in range(min_c.x,max_c.x+1):
		for cy in range(min_c.y,max_c.y+1):
			var cell := Vector2i(cx,cy)
			if field.structures.get(cell,"") != "bunker" or claimed_bunkers.has(cell) or bunker_hostile(cell,side): continue
			var pad := field.structure_position(cell)
			var d := origin.distance_to(pad)
			if d > search_r or d >= best_bd: continue
			var taken := (_units.values()+_enemies.values()).any(func(u): return u.id != unit.id and float(u.get("hp",0.0)) > 0.0 and u.get("kind","") == "rifle" and u.position.distance_to(pad) <= 2.0)
			if not taken and _route_ok(unit,pad):
				best_bd = d
				best_bunker = pad
				best_bunker_cell = cell
	if best_bunker.is_finite():
		claimed_bunkers[best_bunker_cell] = true
		claimed.append(best_bunker)
		return {"action":"move","point":best_bunker,"cover":"Bunker"}

	# 2. Trench / Dug in / Wall / Building (50%)
	if cur_val >= 0.5 and _slot_clear_for(unit,unit.position,claimed,spacing):
		claimed.append(unit.position)
		return {"action":"hold","point":unit.position,"cover":cur_cover}
	var f_min := Battlefield.fine_key(origin-Vector2.ONE*search_r)
	var f_max := Battlefield.fine_key(origin+Vector2.ONE*search_r)
	var best_50 := Vector2.INF
	var best_50_name := ""
	var best_50_score := INF
	for fx in range(f_min.x,f_max.x+1):
		for fy in range(f_min.y,f_max.y+1):
			var fkey := Vector2i(fx,fy)
			var kind: String = field.structures.get(fkey,"")
			if kind == "trench":
				var pt := Battlefield.key_center(fkey)
				var d := origin.distance_to(pt)
				if d <= search_r and d < best_50_score and _slot_clear_for(unit,pt,claimed,spacing) and _route_ok(unit,pt):
					best_50_score = d
					best_50 = pt
					best_50_name = "Trench"
			elif kind == "wall":
				var pt := Battlefield.key_center(fkey)+lee*1.3
				var d := origin.distance_to(pt)
				if d <= search_r and d+2.0 < best_50_score and _in_bounds(pt) and _passable(pt,"rifle") and not field.rock_at(pt) and _slot_clear_for(unit,pt,claimed,spacing) and _route_ok(unit,pt):
					best_50_score = d+2.0
					best_50 = pt
					best_50_name = "Wall"
	for bldg: Dictionary in route_buildings().values():
		var rect := _footprint(bldg)
		var near_b := Vector2(clampf(origin.x,rect.position.x,rect.end.x),clampf(origin.y,rect.position.y,rect.end.y))
		if near_b.distance_to(origin) > search_r+Combat.BUILDING_COVER_REACH: continue
		var center := rect.get_center()
		var half := rect.size*0.5+Vector2.ONE*minf(2.2,Combat.BUILDING_COVER_REACH*0.6)
		for side_dir: Vector2 in [lee,Vector2(-lee.y,lee.x),Vector2(lee.y,-lee.x)]:
			var pt := center+Vector2(clampf(side_dir.x*half.x*1.4,-half.x,half.x),clampf(side_dir.y*half.y*1.4,-half.y,half.y))
			if rect.has_point(pt): pt = center+side_dir*(half.length())
			var d := origin.distance_to(pt)
			if d <= search_r and d+2.5 < best_50_score and _in_bounds(pt) and _passable(pt,"rifle") and not field.rock_at(pt) and _slot_clear_for(unit,pt,claimed,spacing):
				var b_near := Vector2(clampf(pt.x,rect.position.x,rect.end.x),clampf(pt.y,rect.position.y,rect.end.y))
				if b_near.distance_to(pt) <= Combat.BUILDING_COVER_REACH and _route_ok(unit,pt):
					best_50_score = d+2.5
					best_50 = pt
					best_50_name = "Building"
	if best_50.is_finite():
		claimed.append(best_50)
		return {"action":"move","point":best_50,"cover":best_50_name}

	# 3. Woodline (30%)
	if cur_cover == "Woods" or (_terrain(unit.position) == "Woods" and at_origin and _slot_clear_for(unit,unit.position,claimed,spacing)):
		claimed.append(unit.position)
		return {"action":"hold","point":unit.position,"cover":"Woods"}
	var best_woods := Vector2.INF
	var best_ws := INF
	for ring_f: float in [0.25,0.5,0.75,1.0]:
		var r := search_r*ring_f
		for k in 12:
			var pt := origin+Vector2.from_angle(TAU*k/12.0)*r
			if not _in_bounds(pt) or _terrain(pt) != "Woods" or not _passable(pt,"rifle") or field.rock_at(pt): continue
			if not _slot_clear_for(unit,pt,claimed,spacing): continue
			var edge_bonus := 0.0 if _terrain(pt+threat*2.5) != "Woods" else 1.5
			var score := origin.distance_to(pt)+edge_bonus
			if score < best_ws and _route_ok(unit,pt):
				best_ws = score
				best_woods = pt
	if best_woods.is_finite():
		claimed.append(best_woods)
		return {"action":"move","point":best_woods,"cover":"Woods"}

	# 4. High Ground (20%, elevation-aware, never walking downhill)
	var base_h := _elevation_m(unit.position)
	var best_hill := Vector2.INF
	var best_hill_score := -INF
	if at_origin and _high_ground(unit.position,_terrain(unit.position)) and _slot_clear_for(unit,unit.position,claimed,spacing):
		best_hill = unit.position
		best_hill_score = base_h
	for ring_f: float in [0.33,0.66,1.0]:
		var r := search_r*ring_f
		for k in 12:
			var pt := origin+Vector2.from_angle(TAU*k/12.0)*r
			if not _in_bounds(pt) or not _passable(pt,"rifle") or field.rock_at(pt): continue
			var h := _elevation_m(pt)
			if h < base_h-0.1: continue # Never walk down a slope for High Ground.
			var is_high := _high_ground(pt,_terrain(pt))
			if not is_high or not _slot_clear_for(unit,pt,claimed,spacing): continue
			var score := h*2.0-origin.distance_to(pt)*0.25
			if score > best_hill_score+0.2 and _route_ok(unit,pt):
				best_hill_score = score
				best_hill = pt
	if best_hill.is_finite():
		claimed.append(best_hill)
		if best_hill.distance_to(unit.position) <= 0.5:
			return {"action":"hold","point":unit.position,"cover":"Hills"}
		return {"action":"move","point":best_hill,"cover":"Hills"}

	# 5. Behind an Armored Vehicle (18%, directional)
	var own_roster := _enemies if side == "red" else _units
	var veh_standoff := minf(2.0,Combat.VEHICLE_COVER_REACH_M/World.METRES_PER_UNIT*0.8)
	var best_veh := Vector2.INF
	var best_vd := INF
	for veh: Dictionary in own_roster.values():
		if not is_armored_cover_vehicle(veh): continue
		if veh.position.distance_to(origin) > search_r+veh_standoff: continue
		var v_lee := lee if threat.length_squared() > 0.01 else -(veh.get("watch_direction",Vector2.LEFT) as Vector2).normalized()
		for turn: float in [0.0,0.5,-0.5]:
			var pt: Vector2 = veh.position+v_lee.rotated(turn)*veh_standoff
			var d := origin.distance_to(pt)
			if d > search_r or d >= best_vd: continue
			if not _in_bounds(pt) or not _passable(pt,"rifle") or field.rock_at(pt): continue
			if _slot_clear_for(unit,pt,claimed,spacing) and _route_ok(unit,pt):
				best_vd = d
				best_veh = pt
	if best_veh.is_finite():
		claimed.append(best_veh)
		if best_veh.distance_to(unit.position) <= 0.5:
			return {"action":"hold","point":unit.position,"cover":"Vehicle"}
		return {"action":"move","point":best_veh,"cover":"Vehicle"}

	# 6. Fallback: Prone (15%)
	if at_origin:
		claimed.append(unit.position)
		return {"action":"prone","point":unit.position,"cover":"Prone"}
	var open_slot := _free_ground_slot(unit,origin,claimed)
	claimed.append(open_slot)
	return {"action":"move_prone","point":open_slot,"cover":"Prone"}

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

# Fire and maneuver rules from the Ridge Pass trials (approved 2026-12-14).
# shortcut: these two are code constants, not balance-workbook rows; move them to the workbook when tuning starts.
const BOUND_ASSAULT_SHARE := 0.25 # Inside this share of a squad's reach (Combat.FULL_ACCURACY_RANGE) a bound ends and all fire.
const SUPERIORITY_WAIT_S := 8.0 # Longest a half, or a flanking element, waits for fire superiority before going anyway.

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

# Fire superiority: none of `movers` is pinned, and our fire has landed so that the threats are on average at least as
# suppressed (as a share of their cap) as the movers. With no armed threat there is nothing to win first.
func fire_superiority(movers: Array, threats: Array) -> bool:
	if movers.any(func(u): return Combat.is_pinned(u)): return false
	if threats.is_empty(): return true
	var theirs := 0.0
	for enemy: Dictionary in threats: theirs += Combat.suppression_ratio(enemy)/threats.size()
	var ours := 0.0
	for unit: Dictionary in movers: ours += Combat.suppression_ratio(unit)/maxf(1.0,movers.size())
	return theirs > 0.0 and theirs >= ours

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
	if threats.any(func(e): return members.any(func(id): return roster[id].position.distance_to(e.position) <= direct_reach(roster[id])*BOUND_ASSAULT_SHARE)):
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
	# Win the firefight before the next half moves: everyone holds and fires until the half that would go is not
	# pinned and the enemy is at least as suppressed, or SUPERIORITY_WAIT_S passes (then it goes anyway).
	var next_movers: Array = (drill.halves[0] if drill.get("solo",false) else drill.halves[1-int(drill.mover)]).map(func(id): return roster[id])
	if not fire_superiority(next_movers,threats) and float(drill.get("superiority_wait",0.0)) < SUPERIORITY_WAIT_S:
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
	if foes.is_empty(): return
	var anchor: Vector2 = plan.point
	var foe: Dictionary = foes[0]
	for enemy: Dictionary in foes:
		if enemy.position.distance_squared_to(anchor) < foe.position.distance_squared_to(anchor): foe = enemy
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
			if unit.destination == null: _flank_move(unit,mark.position+(unit.position-mark.position).normalized()*own*0.85,side) # Close to firing range.
			continue
		if unit.destination != null and not unit.has("flank_cover"): _flank_stop(unit) # Stop to fire.
		if not unit.has("flank_cover"): _flank_take_cover(unit,mark,side)
		if _flank_focus(unit,mark,side): pinning += 1
	var reach := 0.0
	for enemy: Dictionary in foes:
		if enemy.position.distance_to(foe.position) < 150.0:
			reach = maxf(reach,maxf(direct_reach(enemy),enemy.get("secondary",{}).get("range",0.0)))
	var radius := reach*1.2+15.0
	var waypoints: Dictionary = plan.waypoints
	# The flankers go once the base of fire is winning (or after SUPERIORITY_WAIT_S of pinning fire).
	var winning := false
	if not plan.go and pinning > 0:
		plan["wait"] = float(plan.get("wait",0.0))+SCRIPT_PERIOD
		var base: Array = engagers.filter(func(u): return not u.get("unarmed",false) and FIRE_RANGE.has(u.kind))
		winning = fire_superiority(base,foes.filter(func(e): return e.position.distance_to(foe.position) < 150.0)) or float(plan.wait) >= SUPERIORITY_WAIT_S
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
			if from.length() > radius and _in_bounds(foe.position+Vector2.from_angle(angle)*radius): path.append(foe.position+Vector2.from_angle(angle)*radius)
			while absf(wrapf(goal-angle,-PI,PI)) > FLANK_ARC_STEP:
				angle += turn*FLANK_ARC_STEP
				var point: Vector2 = foe.position+Vector2.from_angle(angle)*radius/cos(FLANK_ARC_STEP*0.5)
				if _in_bounds(point): path.append(point)
			waypoints[unit.id] = path
	if not plan.go: return # The flankers wait until the engaging part is firing.
	for unit: Dictionary in flankers:
		var path: Array = waypoints.get(unit.id,[])
		if not path.is_empty():
			var arrived: bool = unit.destination == null or unit.position.distance_to(path[0]) < 14.0
			if unit.has("flank_leg") and not arrived: continue
			if arrived and unit.has("flank_leg"): path.pop_front()
			if path.is_empty(): unit.erase("flank_leg")
			else:
				unit["flank_leg"] = true
				if not _flank_move(unit,path[0],side): path.pop_front()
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

func _flank_stop(unit: Dictionary) -> void:
	unit.destination = null
	unit.route = PackedVector2Array()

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

# Order a move that ends facing `direction` (a unit that cannot move there keeps its old facing).
func submit_move_facing(id: String, target: Vector2, direction: Vector2) -> bool:
	if not submit_move(id,target): return false
	if direction.length() <= 0.0001: return true
	var unit: Dictionary = controlled_units()[id]
	if unit.destination == null: unit.watch_direction = direction.normalized() # Already there: turn now.
	else: unit["arrive_facing"] = direction.normalized()
	return true

func submit_move(id: String, target: Vector2) -> bool:
	if not controlled_units().has(id) or not _in_bounds(target):
		return false
	var unit: Dictionary = controlled_units()[id]
	if unit.get("drone_role","") == "jammer": return false
	var operator: Dictionary = controlled_units().get(unit.get("operator",""),{})
	if unit.get("mode","") == "returning" and operator.get("destination") != null and held_by_drones(operator):
		return false # Its squad was ordered to move and recalled it (a box selection orders both).
	if held_by_drones(unit) and (not unit.get("has_drone",false) or unit.has("drone_size")):
		return false # Scout vehicles and UAS Teams hold until their UAVs land; only Drone Infantry recall on a Move.
	if not _assign_route(unit, target):
		return false
	if held_by_drones(unit): # A move recalls the squad's drones; it sets off once they land (playtest 2026-12-14).
		for drone_id: String in unit.drones.values(): recall_drone(drone_id)
	unit.erase("fpv_attack")
	unit.erase("halt_s") # A new Move takes priority over the preceding firing halt.
	unit.erase("attack_move")
	if unit.has("sniper_host"):
		var host := _combatant(unit.sniper_host)
		if host.get("sniper_team","") == id: host.erase("sniper_team")
		unit.erase("sniper_host")
	if unit.drone_role != "":
		unit.mode = "out" # A move order takes over a returning drone.
		unit.erase("target")
		unit.erase("search")
	unit.breach_cell = null
	unit.sabotage_cell = null
	unit.sabotage_left = 0.0
	unit.breach_remaining = 0.0
	unit.erase("boarding") # Any other move cancels a boarding order.
	unit.erase("boarding_train")
	unit.erase("returning")
	if unit.get("aircraft",false):
		unit["landed"] = false # Take off.
	unit.erase("focus") # A move order cancels the player's chosen target...
	unit.erase("suppress_at") # ...and a suppress order.
	unit.erase("disengage")
	unit.erase("retro")
	unit.erase("bound_drill")
	unit.erase("seeking_cover")
	unit.erase("prone_on_arrival")
	unit["last_order_clock"] = combat_clock
	_wake_from_prone(unit)
	unit.erase("work_queue")
	unit.erase("work_queue_error")
	unit.erase("work_cell")
	unit.erase("rail_queue")
	unit.erase("rail_site")
	unit.erase("pipe_queue")
	unit.erase("freight_order")
	if unit.get("cargo_truck",false):
		unit["haul"] = false
	unit.erase("arrive_facing") # Any new move replaces an earlier right-drag facing.
	unit.erase("move_cohort")
	unit.erase("ammo_resupply_target")
	unit.erase("ammo_redeploy")
	unit.erase("ammo_return_pos")
	if unit.destination != null:
		unit.dug_in = false
		unit.dig_remaining = 0.0
		_update_cover()
	return true

# Appends a player-planned waypoint leg onto the end of a moving unit's route (Shift+right-click).
func submit_waypoint(id: String, target: Vector2) -> bool:
	if not controlled_units().has(id) or not _in_bounds(target):
		return false
	var unit: Dictionary = controlled_units()[id]
	if held_by_drones(unit):
		return false
	if unit.destination == null or unit.route.is_empty():
		return submit_move(id, target)
	var from: Vector2 = unit.route[unit.route.size() - 1]
	if from.distance_to(target) <= 0.01:
		return true
	var leg := _compute_route(unit, from, target)
	if leg.is_empty():
		return false
	var combined := PackedVector2Array(unit.route)
	combined.append_array(leg)
	unit.route = combined
	unit.destination = target
	unit.erase("arrive_facing")
	return true

func alloc_move_cohort() -> int:
	var cid := _next_cohort
	_next_cohort += 1
	return cid

func shift_formation_route(id: String, slot: Vector2, early_point := Vector2.INF) -> void:
	var unit: Dictionary = controlled_units().get(id,{})
	if unit.is_empty() or unit.destination == null:
		return
	var pts: PackedVector2Array = unit.route
	if pts.is_empty():
		return
	var movement_kind: String = unit.get("move_kind",unit.kind)
	if movement_kind == "large_drone":
		return
	if pts.size() == 1 and early_point != Vector2.INF and _in_bounds(early_point) and _passable(early_point,movement_kind):
		if field.clear_segment(unit.position,early_point) and field.clear_segment(early_point,pts[0]):
			if not theatre or (_terrain_clear(unit.position,early_point,movement_kind != "rifle") and _terrain_clear(early_point,pts[0],movement_kind != "rifle")):
				pts.insert(0,early_point)
				unit.route = pts
				return
	if pts.size() > 1:
		var prev: Vector2 = unit.position
		for i in range(pts.size()-1):
			var cand: Vector2 = pts[i]+slot
			if _in_bounds(cand) and _passable(cand,movement_kind) and field.clear_segment(prev,cand) and field.clear_segment(cand,pts[i+1]):
				if not theatre or (_terrain_clear(prev,cand,movement_kind != "rifle") and _terrain_clear(cand,pts[i+1],movement_kind != "rifle")):
					pts[i] = cand
			prev = pts[i]
		unit.route = pts

func _terrain_clear(a: Vector2, b: Vector2, vehicle: bool) -> bool:
	return field._terrain_clear(a,b,vehicle)

# Formation speed: every ground unit of the group moves no faster than its slowest member (`speed_cap`);
# otherwise any cap is lifted and each unit moves at its own speed.
func set_group_speed(ids: Array, capped: bool) -> void:
	var slowest := INF
	for id in ids:
		var unit: Dictionary = controlled_units().get(id,{})
		if not unit.is_empty() and not unit.get("aircraft",false) and unit.drone_role == "":
			slowest = minf(slowest,float(unit.speed)*vehicle_move_scale(unit))
	for id in ids:
		if not controlled_units().has(id): continue
		if capped and ids.size() > 1 and slowest < INF: controlled_units()[id]["speed_cap"] = slowest
		else: controlled_units()[id].erase("speed_cap")

# Stop at once (Backspace): drop the route, queued work, chosen target and pending facing. Never deploys guns.
func submit_stop(id: String) -> bool:
	var unit: Dictionary = controlled_units().get(id,{})
	if unit.is_empty() or unit.get("aircraft",false): return false
	unit.route = PackedVector2Array()
	unit.destination = null
	unit.erase("trench_climb_remaining")
	unit.erase("trench_crossing_to")
	for key in ["focus","suppress_at","work_queue","work_queue_error","work_cell","rail_queue","rail_site","pipe_queue","freight_order","boarding_train","arrive_facing","move_cohort","flank_leg","flank_cover","boarding","returning","breach_task","search","retro","bound_drill","seeking_cover","prone_on_arrival","ammo_resupply_target","ammo_return_pos","ammo_redeploy","fpv_attack","attack_move","halt_s"]:
		unit.erase(key)
	unit.breach_cell = null
	unit.sabotage_cell = null
	if unit.has("fire_mission"): # Review F7: Stop ends a fire mission, as finishing one does (no unlimited fire after).
		unit.erase("fire_mission")
		unit["disengage"] = true
	if unit.get("cargo_truck",false):
		unit["haul"] = false
	return true

func specialize_engineer(id: String) -> bool:
	var unit: Dictionary = _units.get(id,{})
	if unit.is_empty() or unit.kind not in ["rifle","technical"] or unit.engineer:
		return false
	unit.engineer = true
	return true

func ground_order(id: String, point: Vector2) -> bool:
	if not _in_bounds(point):
		return false
	var unit: Dictionary = controlled_units().get(id,{})
	var cell := field.cell_at(point)
	var obstacle: String = field.structures.get(cell,"")
	if obstacle == "" and field.piece_at(point) != "":
		cell = Battlefield.fine_key(point) # A 5 m wall or minefield piece.
		obstacle = field.structures.get(cell,"")
	var sabotage: bool = unit.get("special_forces",false) and hostile_buildings.has(cell) and obstacle == "bunker"
	if not sabotage and (not unit.get("engineer",false) or not BREACH_SECONDS.has(obstacle)):
		return submit_move(id,point)
	if unit.breach_cell == cell or unit.sabotage_cell == cell:
		return true
	var center := Battlefield.key_center(cell)
	var access: Array[Vector2] = []
	var reach := Battlefield.FINE*3.0 if Battlefield.is_fine(cell) else float(Battlefield.CELL_SIZE)
	for direction: Vector2 in [Vector2.LEFT,Vector2.RIGHT,Vector2.UP,Vector2.DOWN]:
		access.append(center + direction * reach)
	access.sort_custom(func(a:Vector2,b:Vector2): return a.distance_squared_to(unit.position) < b.distance_squared_to(unit.position))
	for at in access:
		if field.structures.has(Battlefield.fine_key(at)) or field.structures.has(field.cell_at(at)) or not submit_move(id,at):
			continue
		if sabotage:
			unit.sabotage_cell = cell
			unit.sabotage_left = SABOTAGE_SECONDS
		else:
			unit.breach_cell = cell
			unit.breach_remaining = BREACH_SECONDS[obstacle] # Per piece: opening a gap in a wall stays costly.
		return true
	return false

func _infiltrate(unit: Dictionary, delta: float) -> void:
	unit.spotted = false
	for guard: Dictionary in _enemies.values():
		if _can_see(guard,unit):
			unit.spotted = true
			break
	if unit.sabotage_cell == null:
		return
	var cell: Vector2i = unit.sabotage_cell
	if not hostile_buildings.has(cell) or field.structures.get(cell) != "bunker":
		unit.sabotage_cell = null
		unit.sabotage_left = 0.0
		return
	if unit.spotted or unit.destination != null or unit.position.distance_to(field.center_of(cell)) > Battlefield.CELL_SIZE+0.1:
		return
	unit.sabotage_left = maxf(0.0,unit.sabotage_left-delta)
	if unit.sabotage_left <= 0.000001:
		field.remove_structure(cell)
		hostile_buildings.erase(cell)
		unit.sabotage_cell = null
		unit.sabotage_left = 0.0

func _work_obstacle(unit: Dictionary, delta: float) -> void:
	if unit.breach_cell == null:
		return
	var cell: Vector2i = unit.breach_cell
	if not BREACH_SECONDS.has(field.structures.get(cell,"")):
		unit.breach_cell = null
		unit.breach_remaining = 0.0
		return
	if unit.destination != null or unit.position.distance_to(Battlefield.key_center(cell)) > Battlefield.CELL_SIZE+0.1:
		return
	unit.breach_remaining = maxf(0,unit.breach_remaining-delta)
	if unit.breach_remaining <= 0.000001:
		field.remove_structure(cell)
		wall_axes.erase(cell)
		works_revision += 1
		unit.breach_cell = null
		unit.breach_remaining = 0.0
		_update_observations()


func dig_in(id: String) -> bool:
	if not controlled_units().has(id):
		return false
	var unit: Dictionary = controlled_units()[id]
	if unit.kind != "rifle" or unit.destination != null or unit.cover in ["Bunker","Trench"]:
		return false
	if unit.dug_in or unit.dig_remaining > 0:
		return false
	unit.dig_remaining = DIG_SECONDS
	return true


func construct(kind: String, point: Vector2) -> bool:
	if not _in_bounds(point):
		return false
	var cell := Battlefield.work_key(kind,point)
	var center := Battlefield.key_center(cell)
	if preload("res://shared/trade_route.gd").DEPOT_PICK.intersects(Rect2(center - Vector2(10,10),Vector2(20,20))):
		return false
	for facility: Rect2 in FACILITIES:
		if facility.grow(10.0).has_point(center):
			return false
	for reserved: Vector2 in ASSEMBLY_POINTS + RAID_SPAWNS + [RAID_GOAL]:
		if Battlefield.work_key(kind,reserved) == cell:
			return false
	var units := _units.values() + _enemies.values()
	if kind == "wall":
		for unit: Dictionary in units:
			if unit.kind != "large_drone" and Battlefield.work_key(kind,unit.position) == cell:
				return false
	if not field.place(kind, point):
		return false
	if kind == "wall":
		# Keep an assault lane open and replan orders made before this wall existed.
		for origin: Vector2 in RAID_SPAWNS:
			if field.route(origin, RAID_GOAL).is_empty():
				field.remove_structure(cell)
				return false
		for raider: Dictionary in _enemies.values():
			if field.route(raider.position, RAID_GOAL).is_empty():
				field.remove_structure(cell)
				return false
		for unit: Dictionary in units:
			if unit.destination != null and not _assign_route(unit, unit.destination):
				unit.destination = null
				unit.route = PackedVector2Array()
	_update_cover()
	_update_observations()
	return true


# Armored raider (user backlog, 2026-11-13): an enemy armored vehicle with medium armor, more
# health and a heavier gun that penetrates some armor. Rifles and machine guns deal only a
# fraction of their damage to it (armor, and half again off their target types); anti-armor
# and explosive weapons are the answer.
const ARMORED_RAIDER := {"hp":360.0, "armor":0.5, "speed":38.0, "damage_scale":1.6, "armor_pen":0.3}

# Starts the standard raid; with `armored` an enemy armored vehicle rides in with the riflemen.
func _march_as_infantry(unit: Dictionary) -> void:
	var move: Array = ProductionData.PRODUCTS.infantry.sheet.get("movement",[])
	unit.speed = UNIT_SPEED.rifle
	if move.size() < 3: return
	unit["terrain_speed"] = {"Road":float(move[0])/ProductionData.SHEET_UNITS_PER_MAP_UNIT,
		"Woods":float(move[2])/ProductionData.SHEET_UNITS_PER_MAP_UNIT}
	unit.speed = float(move[1])/ProductionData.SHEET_UNITS_PER_MAP_UNIT

func raid(armored := false) -> bool:
	if raiding:
		return false
	for index in RAID_SPAWNS.size():
		var id := "E-%02d" % (index + 1)
		var enemy := _unit(id, "rifle", RAID_SPAWNS[index])
		enemy["raider"] = true
		enemy.has_drone = index == 0
		enemy.drone_active = enemy.has_drone
		enemy["pursues_reports"] = enemy.has_drone
		enemy.speed = 32.0
		if theatre: _march_as_infantry(enemy) # Raiders were twice the pace of friendly infantry (user, 2026-11-26).
		if not _assign_route(enemy, RAID_GOAL):
			for raider: String in _enemies.keys():
				if _enemies[raider].get("raider",false):
					_remove_enemy_unit(raider)
			return false
		configure_basic_ammo(enemy, "red")
		_enemies[id] = enemy
	if armored:
		var vehicle := _unit("E-%02d" % (RAID_SPAWNS.size() + 1), "armored_car", Vector2(RAID_SPAWNS[0].x, (RAID_SPAWNS[0].y + RAID_SPAWNS[1].y) * 0.5))
		vehicle["raider"] = true
		vehicle.hp = ARMORED_RAIDER.hp
		vehicle.max_hp = ARMORED_RAIDER.hp
		vehicle["armor"] = ARMORED_RAIDER.armor
		vehicle["armor_pen"] = ARMORED_RAIDER.armor_pen
		vehicle["damage_scale"] = ARMORED_RAIDER.damage_scale
		vehicle.speed = ARMORED_RAIDER.speed
		configure_basic_ammo(vehicle, "red")
		if _assign_route(vehicle, RAID_GOAL):
			_enemies[vehicle.id] = vehicle
	raiding = true
	raid_status = "Armored raid inbound" if armored else "Raid inbound"
	_update_observations()
	return true


# ---------------------------------------------------------------- engineer works (theatre)
# An engineer (Engineer Infantry or Engineer Technical) orders a wall, trench,
# bunker or minefield on one field cell of the central district. The site builds only while
# an engineer stands within WORK_REACH of it and is not moving, like a building
# with its Bulldozer. Gold is the caller's business (charged per new site).
const WORK_REACH := Battlefield.CELL_SIZE*0.5+6.0
const ROAD_REACH := WORK_REACH # A stopped Bulldozer this close (map units) to a road piece builds it.
var work_sites := {} # Vector2i cell -> {"kind","remaining","attended","blocked"}
var wall_axes := {} # Finished wall cell -> cardinal line direction; collision remains cell-based.
var works_revision := 0 # Bumped when work_sites, structures, wall_axes, or piece_poses change.

# Preserve the full reservation and 15 m earth pad, with 5 m placement steps.
# Cell-local snapping keeps the pad inside the cell; existing sites never move
# when a different builder rejoins them.
func work_position(kind: String, point: Vector2) -> Vector2:
	var cell := Battlefield.work_key(kind,point)
	var center := Battlefield.key_center(cell)
	var site: Dictionary = work_sites.get(cell,{})
	if not site.is_empty(): return site.get("position",center)
	if field.structures.has(cell): return field.structure_position(cell)
	if kind != "bunker": return center
	var step := 5.0/World.METRES_PER_UNIT
	var limit := floorf((Battlefield.CELL_SIZE*0.5-7.5/World.METRES_PER_UNIT)/step)*step
	var offset := (point-center).snapped(Vector2.ONE*step).clamp(Vector2.ONE*-limit,Vector2.ONE*limit)
	return center+offset

# A line of 5 m cells from start to finish, including both. Within SNAP_DEGREES of a compass axis it snaps straight;
# otherwise it follows the dragged angle (user, 2026-11-27) as an edge-connected chain, so nothing slips through a
# diagonal wall.
const SNAP_DEGREES := 10.0
static func wall_cells(start: Vector2i, finish: Vector2i) -> Array[Vector2i]:
	var offset := finish-start
	var wide := absi(offset.x)
	var tall := absi(offset.y)
	if mini(wide,tall) <= maxi(wide,tall)*tan(deg_to_rad(SNAP_DEGREES)):
		if wide >= tall: tall = 0
		else: wide = 0
	var result: Array[Vector2i] = [start]
	var at := start
	var x := 0
	var y := 0
	while x < wide or y < tall:
		if y >= tall or (x < wide and (x+0.5)*tall < (y+0.5)*wide):
			at.x += signi(offset.x)
			x += 1
		else:
			at.y += signi(offset.y)
			y += 1
		result.append(at)
	return result

# Where the pieces of an angled line are drawn: evenly along the true line, turned to it. Cells keep deciding
# movement and cover. Straight lines have no poses.
var piece_poses := {} # Vector2i cell -> {"at": map point, "angle": radians, "length": metres, "end": bool}
static func line_poses(cells: Array[Vector2i]) -> Dictionary:
	var poses := {}
	if cells.size() < 2 or cells[0].x == cells[-1].x or cells[0].y == cells[-1].y:
		return poses
	var from := Battlefield.key_center(cells[0])
	var to := Battlefield.key_center(cells[-1])
	var along := from.direction_to(to)
	var step := (from.distance_to(to)+Battlefield.FINE)/cells.size()
	var first := from-along*Battlefield.FINE*0.5
	for i in cells.size():
		poses[cells[i]] = {"at":first+along*step*(i+0.5),"angle":along.angle(),"length":step*World.METRES_PER_UNIT,"end":i == cells.size()-1}
	return poses

func _pose_pieces(cells: Array[Vector2i], placed: Array[Vector2i]) -> void:
	var poses := line_poses(cells)
	for cell in placed:
		if poses.has(cell): piece_poses[cell] = poses[cell]
	if not placed.is_empty(): works_revision += 1

# Line works (wall, trench, minefield, road): a chain of 5 m pieces from wall_cells, paid per piece and queued on one
# builder. Pieces already built or pending are joined, not charged twice. A road line must grow from road (road_line_pieces).
const LINE_TEXT := {
	"wall":{"builder":"Select an engineer or Bulldozer to build this wall line","name":"wall line","done":"This wall is already built"},
	"trench":{"builder":"Select an engineer or Bulldozer to dig this trench","name":"trench","done":"This trench is already dug"},
	"minefield":{"builder":"Select an engineer or Bulldozer to lay this minefield","name":"minefield","done":"This minefield is already laid"},
	"road":{"builder":"Only Bulldozers build roads","name":"road","done":"This road is already built"}}

func line_cost(kind: String, cells: Array[Vector2i]) -> float:
	return _line_pieces(kind,cells,true).size()*float(ProductionData.WORKS[kind].cost)*Battlefield.PIECE_FRACTION

# The pieces of `cells` still to build (a road's in build order); `unpaid` also leaves out pieces already pending.
func _line_pieces(kind: String, cells: Array[Vector2i], unpaid := false) -> Array[Vector2i]:
	if kind == "road": return road_line_pieces(cells).pieces
	var out: Array[Vector2i] = []
	for cell in cells:
		if field.structures.get(cell) != kind and not (unpaid and work_sites.has(cell)): out.append(cell)
	return out

# Validate the whole proposed line together, including pending pieces, before reserving anything. Unfinished wall
# pieces keep their facing, and a wall line may not seal the outpost.
func line_error(kind: String, cells: Array[Vector2i], axis := Vector2i.RIGHT) -> String:
	if cells.is_empty(): return "Choose a %s start and end" % kind
	if kind == "road": return road_line_pieces(cells).error
	for cell in cells:
		if field.structures.get(cell) == kind: continue
		var site: Dictionary = work_sites.get(cell,{})
		if site.get("kind","") == kind and (kind != "wall" or site.get("side","blue") == controlled_side):
			if kind == "wall" and site.get("axis",axis) != axis: return "An unfinished wall faces another direction"
			continue
		var error := work_error(kind,Battlefield.key_center(cell),controlled_side,false)
		if error != "": return error
	if kind != "wall" or preload("res://shared/two_site_map.gd").enabled: return ""
	var added: Array[Vector2i] = []
	for cell: Vector2i in cells+work_sites.keys():
		if field.structures.has(cell): continue
		if not cells.has(cell) and work_sites[cell].kind != "wall": continue
		field.structures[cell] = "wall"
		added.append(cell)
	var sealed: bool = RAID_SPAWNS.any(func(origin): return field.route(origin,RAID_GOAL).is_empty())
	for cell in added: field.remove_structure(cell)
	return "This wall line would seal the outpost" if sealed else ""

# Demolishing a defensive work or its unfinished site (user, 2026-11-25) takes a friendly engineer or Bulldozer
# standing within work reach. It is immediate and refunds nothing.
const DEMOLISHABLE := ["wall","trench","bunker","minefield","bridge"]

func demolish_error(cell: Vector2i) -> String:
	var site: Dictionary = work_sites.get(cell,{})
	var kind: String = site.get("kind",field.structures.get(cell,""))
	if Battlefield.bridge_cells.has(cell): kind = "bridge"
	if kind not in DEMOLISHABLE: return "Nothing to demolish here"
	var center: Vector2 = site.get("position",Battlefield.key_center(cell)) if not site.is_empty() else field.structure_position(cell)
	var reachable: Array[Vector2] = [center]
	if kind == "bridge": # A builder at either bank is beside the whole span, whichever piece was clicked.
		for piece: Vector2i in Battlefield.bridge_cells:
			if Battlefield.bridge_cells[piece] == Battlefield.bridge_cells[cell]: reachable.append(Battlefield.key_center(piece))
	# Any infantry may tear down an enemy trench (playtest 2026-12-14).
	var infantry_ok: bool = kind == "trench" and site.is_empty() and field.structure_sides.get(cell,"blue") != controlled_side
	if not controlled_units().values().any(func(u): return (builds_works(u) or (infantry_ok and u.get("kind","") == "rifle" and u.get("drone_role","") == "")) \
			and u.destination == null and reachable.any(func(at: Vector2) -> bool: return u.position.distance_to(at) <= WORK_REACH)):
		return "Needs infantry beside it" if infantry_ok else "Needs an engineer or Bulldozer beside it"
	if kind == "bridge":
		var span: int = Battlefield.bridge_cells[cell]
		if (_units.values()+_enemies.values()).any(func(u): return not u.get("aircraft",false) and u.get("drone_role","") == "" and Battlefield.bridge_cells.get(Battlefield.fine_key(u.position),0) == span):
			return "Something is on the bridge"
	var opposing: Dictionary = _units if controlled_side == "red" else _enemies
	if kind == "bunker" and site.is_empty() and opposing.values().any(func(u): return Battlefield.cell_at(u.position) == cell and cover_of(u) == "Bunker"):
		return "Enemy infantry holds this bunker"
	return ""

func demolish(cell: Vector2i) -> String:
	var error := demolish_error(cell)
	if error != "": return error
	if Battlefield.bridge_cells.has(cell): # The whole span goes; a trench under it stays.
		var span: int = Battlefield.bridge_cells[cell]
		for piece: Vector2i in Battlefield.bridge_cells.keys():
			if Battlefield.bridge_cells[piece] == span: Battlefield.bridge_cells.erase(piece)
		Battlefield.road_revision += 1
		works_revision += 1
		replan_vehicles()
	elif work_sites.erase(cell):
		for unit: Dictionary in _units.values()+_enemies.values():
			if unit.get("work_cell") == cell: unit.erase("work_cell")
			if unit.has("work_queue"): unit.work_queue.erase(cell)
		works_revision += 1
	else:
		field.remove_structure(cell)
		bunker_hp.erase(cell)
		wall_axes.erase(cell)
		hostile_buildings.erase(cell)
		works_revision += 1
	_update_cover()
	_update_observations()
	return ""

# Engineers and Bulldozers (user, 2026-11-18) build every engineer work; only Bulldozers build roads.
static func builds_works(unit: Dictionary) -> bool:
	return unit.get("engineer",false) or unit.get("builder",false)

# True while a builder has a site to work or sites queued behind it.
func _work_busy(id: String) -> bool:
	var unit: Dictionary = controlled_units().get(id,{})
	return unit.has("work_cell") or not unit.get("work_queue",[]).is_empty()

# A new site's record; reading a work's full time uses it too, so it changes nothing. Whoever adds the site to
# work_sites first forgets any earlier angle at that cell (line orders set theirs afterwards).
func _new_site(kind: String, cell: Vector2i, center: Vector2, team := "blue", facing := Vector2i.RIGHT) -> Dictionary:
	var site := {"kind":kind,"remaining":float(ProductionData.WORKS[kind].seconds)*(ProductionData.ENGINEER_WORK_TIME_SCALE if kind in ProductionData.WORK_ORDER else 1.0)*(Battlefield.PIECE_FRACTION if Battlefield.is_fine(cell) else 1.0),"attended":false,"blocked":false,"side":team}
	if kind == "road": site.remaining *= road_time_scale(Battlefield.key_center(cell))
	if kind == "bunker": site["position"] = center
	if kind == "trench" and facing == Vector2i.DOWN: site["facing"] = facing # Trench runs north-south.
	return site

static func road_time_scale(point: Vector2) -> float:
	if Landforms.kind_at(point) == "Mountain": return 3.0
	return 2.0 if Battlefield.terrain_at(point) == "Woods" else 1.0

# `facing` sets a one-piece wall's or trench's direction; a longer line runs along its own row or column.
func order_line(kind: String, id: String, start: Vector2i, finish: Vector2i, bank, facing := Vector2i.RIGHT, queued := false) -> String:
	var text: Dictionary = LINE_TEXT[kind]
	var unit: Dictionary = controlled_units().get(id,{})
	if not (unit.get("builder",false) if kind == "road" else builds_works(unit)): return text.builder
	var cells := wall_cells(start,finish)
	if cells.is_empty(): return line_error(kind,cells)
	var along := (facing if facing == Vector2i.DOWN else Vector2i.RIGHT) if cells.size() == 1 else (Vector2i.RIGHT if cells[0].y == cells[-1].y else Vector2i.DOWN)
	var error := line_error(kind,cells,along)
	if error != "": return error
	var cost := line_cost(kind,cells)
	if bank.gold < cost: return "Needs %dg for this %s" % [ceili(cost),text.name]
	var pending := _line_pieces(kind,cells)
	if pending.is_empty(): return text.done
	along = along if kind in ["wall","trench"] else Vector2i.RIGHT
	var behind := queued and _work_busy(id) # Ctrl: join the end of the builder's queue.
	if not behind:
		error = order_work(id,kind,Battlefield.key_center(pending[0]),along)
		if error != "": return error
	for cell in pending:
		if not work_sites.has(cell):
			piece_poses.erase(cell)
			work_sites[cell] = _new_site(kind,cell,Battlefield.key_center(cell),controlled_side,along)
		if kind == "wall": work_sites[cell]["axis"] = along
		elif along == Vector2i.DOWN: work_sites[cell]["facing"] = along
	works_revision += 1
	_pose_pieces(cells,pending)
	bank.spend(cost)
	if behind: unit["work_queue"] = unit.get("work_queue",[]) + pending
	else: unit["work_queue"] = pending.slice(1)
	return ""

func _advance_wall_queues() -> void:
	for unit: Dictionary in controlled_units().values():
		if not unit.has("work_queue") or unit.has("work_cell") or unit.has("work_queue_error"): continue
		var queue: Array = unit.get("work_queue",[]).duplicate()
		while not queue.is_empty() and not work_sites.has(queue[0]): queue.pop_front()
		if queue.is_empty():
			unit.erase("work_queue")
			unit.erase("work_queue_kind")
			continue
		var cell: Vector2i = queue.pop_front()
		var site: Dictionary = work_sites[cell]
		var error := order_work(unit.id,site.kind,site.get("position",Battlefield.key_center(cell)),site.get("facing",Vector2i.RIGHT))
		if error != "":
			queue.push_front(cell)
			unit["work_queue_error"] = error
		unit["work_queue"] = queue


# A bunker keeps its whole 15 m earth pad: 5 m pieces may not sit on it, nor a bunker on existing pieces.
func _bunker_pad_conflict(kind: String, center: Vector2) -> String:
	var half := 7.5/World.METRES_PER_UNIT
	if Battlefield.is_fine_kind(kind):
		var cell := field.cell_at(center)
		var bunker := Vector2.INF
		if field.structures.get(cell) == "bunker": bunker = field.structure_position(cell)
		elif work_sites.get(cell,{}).get("kind","") == "bunker": bunker = work_sites[cell].get("position",field.center_of(cell))
		if bunker != Vector2.INF and absf(center.x-bunker.x) <= half+Battlefield.FINE*0.5 and absf(center.y-bunker.y) <= half+Battlefield.FINE*0.5:
			return "This ground already has a bunker"
	elif kind == "bunker":
		# Only pieces that actually touch the 15 m pad (they may stand right beside it).
		var origin := Battlefield.fine_key(center)
		for dx in range(-3,4):
			for dy in range(-3,4):
				var key := origin+Vector2i(dx,dy)
				var at := Battlefield.key_center(key)
				if absf(at.x-center.x) >= half+Battlefield.FINE*0.5 or absf(at.y-center.y) >= half+Battlefield.FINE*0.5:
					continue
				if field.structures.has(key) or work_sites.has(key):
					return "This ground already has a %s" % field.structures.get(key,work_sites.get(key,{}).get("kind","work"))
	return ""

# Empty string when a new site of `kind` may go at `point`, otherwise why not.
# `side` "red" is the enemy commander's engineers (the opposing roster is then blue).
func work_error(kind: String, point: Vector2, side := "blue", check_seal := true) -> String:
	if not ProductionData.WORKS.has(kind):
		return "Unknown work"
	if not point.is_finite() or not Battlefield.BOUNDS.has_point(point):
		return "Engineer works are limited to the Stonecross district"
	var cell := Battlefield.work_key(kind,point)
	var center := work_position(kind,point)
	var half_m := 7.5 if kind == "bunker" else 2.5
	var half := Vector2.ONE*half_m/World.METRES_PER_UNIT
	if preload("res://shared/two_site_map.gd").excluded_rect(Rect2(center-half,half*2.0)):
		return "Capture areas must remain clear"
	if kind == "road":
		if work_sites.has(cell):
			return "A road is already under way here"
		if field.structures.has(cell):
			return "This ground already has a %s" % field.structures[cell]
		var pad_conflict := _bunker_pad_conflict(kind,center)
		if pad_conflict != "":
			return pad_conflict
		if route_buildings().values().any(func(b): return _footprint(b).has_point(center)):
			return "A building stands here"
		return Battlefield.road_error(cell,_road_sites())
	if kind == "trench" and Battlefield.terrain_at(center) in ["River","Mountain"]:
		return "Trenches need ground outside rivers and mountains"
	if field.structures.has(cell):
		return "This ground already has a %s" % field.structures[cell]
	var pad := _bunker_pad_conflict(kind,center)
	if pad != "":
		return pad
	if work_sites.has(cell):
		return "A %s is already under way here" % ProductionData.WORKS[work_sites[cell].kind].name.to_lower()
	if not _passable(center,"rifle"):
		return "Needs passable ground"
	var opposing := _units if side == "red" else _enemies
	# A unit keyed to this cell stands within half a cell of its middle; one whole cell is a safe screen.
	var middle := Battlefield.key_center(cell)
	var reach: float = Battlefield.FINE if Battlefield.is_fine_kind(kind) else float(Battlefield.CELL_SIZE)
	for e: Dictionary in opposing.values():
		if absf(e.position.x-middle.x) <= reach and absf(e.position.y-middle.y) <= reach and Battlefield.work_key(kind,e.position) == cell:
			return "Enemy in the way"
	if kind == "wall" and side == "blue" and check_seal and not preload("res://shared/two_site_map.gd").enabled:
		# Keep the raid lane open: the wall may not seal the outpost.
		field.structures[cell] = "wall"
		var sealed: bool = RAID_SPAWNS.any(func(origin): return field.route(origin,RAID_GOAL).is_empty())
		field.remove_structure(cell)
		if sealed:
			return "A wall here would seal the outpost"
	return ""


# The engineer `id` starts (or rejoins) a site. Empty string on success. A red
# engineer (enemy commander) builds the same works under the same rules.
func order_work(id: String, kind: String, point: Vector2, facing := Vector2i.RIGHT, queued := false) -> String:
	var team := "red" if _enemies.has(id) else "blue"
	var unit: Dictionary = _enemies.get(id,_units.get(id,{}))
	if unit.is_empty() or not builds_works(unit):
		return "Only Bulldozers build roads" if kind == "road" else "Only engineers and Bulldozers build works"
	if kind == "road" and not unit.get("builder",false):
		return "Only Bulldozers build roads"
	var cell := Battlefield.work_key(kind,point)
	var site: Dictionary = work_sites.get(cell,{})
	if not site.is_empty() and site.get("side","blue") != team:
		return "The enemy is building here"
	if site.is_empty() or site.kind != kind:
		var error := work_error(kind,point,team)
		if error != "":
			return error
	# Work from just outside the cell, on the engineer's side, so a finished wall
	# never closes over its builder.
	var center := work_position(kind,point)
	if queued and team == "blue" and _work_busy(id):
		# Ctrl: the site is reserved now and the builder reaches it after the sites already queued.
		if site.is_empty():
			piece_poses.erase(cell)
			work_sites[cell] = _new_site(kind,cell,center,team,facing)
			works_revision += 1
		var waiting: Array = unit.get("work_queue",[])
		if not waiting.has(cell) and unit.get("work_cell") != cell: waiting.append(cell)
		unit["work_queue"] = waiting
		return ""
	var side: Vector2 = center.direction_to(unit.position) if unit.position != center else Vector2.LEFT
	# 5 m pieces are worked from a few metres away, and a builder already within reach stays where it is, so a
	# line is built piece after piece without stepping away from it each time.
	var gap := Battlefield.FINE*3.0 if Battlefield.is_fine(cell) else Battlefield.CELL_SIZE*0.5+3.0
	var stay: bool = Battlefield.is_fine(cell) and team == "blue" and unit.destination == null and unit.position.distance_to(center) <= WORK_REACH*0.75 \
		and not (kind == "wall" and Battlefield.fine_key(unit.position) == cell)
	var stand := center+side*gap
	if kind == "road":
		stand = _road_stand(cell,unit.position)
	var candidates: Array[Vector2] = [stand,center]
	if kind == "wall":
		# A preceding wall may occupy the nearest side. Never stand inside the
		# new wall's cell: that would prevent it from completing indefinitely.
		candidates = [stand]
		var sides: Array[Vector2] = []
		for direction: Vector2 in [Vector2.LEFT,Vector2.RIGHT,Vector2.UP,Vector2.DOWN]:
			sides.append(center+direction*gap)
		sides.sort_custom(func(a,b): return unit.position.distance_squared_to(a) < unit.position.distance_squared_to(b))
		candidates.append_array(sides)
	var moved := stay
	for candidate in candidates:
		if moved: break
		if team == "red": moved = _assign_route(unit,candidate)
		else: moved = submit_move(id,candidate)
	if not moved:
		return "No route to the site"
	if site.is_empty():
		piece_poses.erase(cell)
		work_sites[cell] = _new_site(kind,cell,center,team,facing)
		works_revision += 1
	unit.erase("pipe_queue") # Also when it was already in reach and did not have to move.
	unit["work_cell"] = cell
	return ""


# Where a Bulldozer waits to build a road piece: the nearest spot a vehicle can stand (open ground or a finished road
# piece) within a few pieces of the site.
func _road_stand(cell: Vector2i, from: Vector2) -> Vector2:
	var best := Battlefield.key_center(cell)
	var best_distance := INF
	for dy in range(-6,7):
		for dx in range(-6,7):
			var other := cell+Vector2i(dx,dy)
			if other == cell: continue
			var spot := Battlefield.key_center(other)
			if not Battlefield.BOUNDS.has_point(spot) or not Battlefield.passable(spot,"technical") or Battlefield.terrain_at(spot) == "River":
				continue
			if from.distance_to(spot) < best_distance:
				best = spot
				best_distance = from.distance_to(spot)
	return best


# Pending road pieces (unfinished sites), used so a line may grow from its own earlier pieces.
func _road_sites() -> Dictionary:
	var pending := {}
	for key: Vector2i in work_sites:
		if work_sites[key].kind == "road": pending[key] = true
	return pending


# The pieces of a straight line that still need a road, in an order each mountain piece can be built from the last
# (from open ground or the existing road). Empty when no order works. `error` explains why.
func road_line_pieces(cells: Array[Vector2i]) -> Dictionary:
	var pieces: Array[Vector2i] = []
	for cell in cells:
		if Battlefield.road_cells.has(cell) or work_sites.get(cell,{}).get("kind","") == "road": continue
		if Battlefield.terrain_at(Battlefield.key_center(cell)) != "Road": pieces.append(cell)
	if pieces.is_empty():
		return {"pieces":pieces,"error":"No new road needed along this line"}
	for cell in pieces:
		if field.structures.has(cell):
			return {"pieces":[] as Array[Vector2i],"error":"The line crosses a %s" % field.structures[cell]}
		if route_buildings().values().any(func(b): return _footprint(b).has_point(Battlefield.key_center(cell))):
			return {"pieces":[] as Array[Vector2i],"error":"The line crosses a building"}
	var error := ""
	for attempt in 2:
		var ordered: Array[Vector2i] = pieces.duplicate()
		if attempt == 1: ordered.reverse()
		var pending := _road_sites()
		var failure := ""
		for cell in ordered:
			failure = Battlefield.road_error(cell,pending)
			if failure != "": break
			pending[cell] = true
		if failure == "": return {"pieces":ordered,"error":""}
		if attempt == 0: error = failure
	return {"pieces":[] as Array[Vector2i],"error":error}


# What stands at `point`: a coarse structure (bunker) or a 5 m wall/trench/minefield piece, else "".
func built_at(point: Vector2) -> String:
	var kind: String = field.structures.get(field.cell_at(point),"")
	return kind if kind != "" else field.piece_at(point)


func work_site_at(point: Vector2) -> Dictionary:
	var piece: Dictionary = work_sites.get(Battlefield.fine_key(point),{})
	return piece if not piece.is_empty() else work_sites.get(field.cell_at(point),{})


# A wall-line section is built only by the builder assigned to it, so passers-by do not
# build several sections at once. When the builder is redirected or lost, the section is
# unclaimed and any builder standing beside it finishes it.
func _work_claimed(cell: Vector2i, side := "blue") -> bool:
	for unit: Dictionary in (_enemies if side == "red" else _units).values():
		if unit.get("work_cell") == cell or unit.get("work_queue",[]).has(cell):
			return true
	return false


func _engineers_at(cell: Vector2i, side := "blue", kind := "", assigned := false) -> bool:
	var center: Vector2 = work_sites.get(cell,{}).get("position",Battlefield.key_center(cell))
	if kind == "road":
		return (_enemies if side == "red" else _units).values().any(func(u): return u.get("builder",false) and u.destination == null and u.position.distance_to(center) <= ROAD_REACH)
	return (_enemies if side == "red" else _units).values().any(func(u): return builds_works(u) and (not assigned or u.get("work_cell") == cell) and u.destination == null and u.position.distance_to(center) <= WORK_REACH)


static func builder_speed(unit: Dictionary) -> float:
	if unit.get("builder",false): return 1.0
	return 0.25 if unit.get("kind","") == "rifle" else 0.5

# The fastest builder standing at the site sets its pace.
func _work_speed(cell: Vector2i, site: Dictionary) -> float:
	var center: Vector2 = site.get("position",Battlefield.key_center(cell))
	var reach := ROAD_REACH if site.kind == "road" else WORK_REACH
	var best := 0.0
	for unit: Dictionary in (_enemies if site.get("side","blue") == "red" else _units).values():
		if builds_works(unit) and unit.destination == null and unit.position.distance_to(center) <= reach:
			best = maxf(best,builder_speed(unit))
	return best

# Re-route ground formations on the move after something that blocks or opens a way changes. A new trench or bridge only
# matters to vehicles; a new wall to everyone.
func replan_vehicles(everyone := false) -> void:
	for unit: Dictionary in _units.values()+_enemies.values():
		if unit.destination == null or unit.get("aircraft",false) or unit.get("drone_role","") != "" or (unit.kind == "rifle" and not everyone):
			continue
		if not _assign_route(unit, unit.destination):
			unit.destination = null
			unit.route = PackedVector2Array()

# Select attendance once before completing sites, so a single tick cannot cascade
# through an entire line. A builder advances up to three paid nearby sections.
func _work_assignments() -> Dictionary:
	var speeds := {}
	for unit: Dictionary in _units.values()+_enemies.values():
		if not builds_works(unit) or unit.destination != null or float(unit.get("hp",0.0)) <= 0.0: continue
		var side := "red" if _enemies.has(unit.id) else "blue"
		var current: Variant = unit.get("work_cell")
		var candidates: Array = []
		if current != null and work_sites.has(current):
			candidates.append(current)
			if work_sites[current].kind in ["road","trench","minefield"]:
				for cell: Vector2i in unit.get("work_queue",[]):
					if work_sites.has(cell) and work_sites[cell].kind == work_sites[current].kind: candidates.append(cell)
		else:
			for cell: Vector2i in work_sites:
				if not _work_claimed(cell,side): candidates.append(cell)
		var attended := 0
		for cell: Vector2i in candidates:
			var site: Dictionary = work_sites[cell]
			if site.get("side","blue") != side or (site.kind == "road" and not unit.get("builder",false)): continue
			var center: Vector2 = site.get("position",Battlefield.key_center(cell))
			if unit.position.distance_to(center) > WORK_REACH: continue
			if attended > 0 and site.kind not in ["road","trench","minefield"]: continue
			speeds[cell] = maxf(float(speeds.get(cell,0.0)),builder_speed(unit))
			attended += 1
			if attended >= (3 if site.kind in ["road","trench","minefield"] else 1): break
	return speeds

func _step_works(delta: float) -> void:
	_repair_bunkers(delta)
	var speeds := _work_assignments()
	for cell: Vector2i in work_sites.keys():
		var site: Dictionary = work_sites[cell]
		site.attended = speeds.has(cell)
		if site.attended:
			site.remaining = maxf(0.0,site.remaining-delta*float(speeds.get(cell,0.0)))
		if site.remaining > 0.000001:
			continue
		# A wall waits until nobody stands inside its cell.
		site.blocked = site.kind == "wall" and (_units.values()+_enemies.values()).any(func(u): return u.kind != "large_drone" and Battlefield.fine_key(u.position) == cell)
		if site.blocked:
			continue
		work_sites.erase(cell)
		if site.kind == "road":
			Battlefield.road_cells[cell] = true
			Battlefield.road_revision += 1
		else:
			field.structures[cell] = site.kind
			if site.kind == "bunker": field.structure_positions[cell] = site.get("position",field.center_of(cell))
			field.structure_sides[cell] = site.get("side","blue") # Every work keeps its builder's side (enemy bunkers/trenches).
			if site.kind == "wall": wall_axes[cell] = site.get("axis",Vector2i.RIGHT)
			elif site.kind == "trench" and site.get("facing",Vector2i.RIGHT) == Vector2i.DOWN: wall_axes[cell] = Vector2i.DOWN # Only turned trenches are stored.
		works_revision += 1
		for unit: Dictionary in _units.values()+_enemies.values():
			if unit.get("work_cell") == cell:
				unit.erase("work_cell")
		if site.kind in ["wall","trench"]:
			replan_vehicles(site.kind == "wall")
		_update_cover()
		_update_observations()
	_advance_wall_queues()
	_step_rail(delta)

func _rail_builders() -> Array:
	var out := []
	for u: Dictionary in _units.values()+_enemies.values():
		if u.get("builder",false) and float(u.get("hp",0.0)) > 0.0:
			out.append(u)
	return out

func _send_to_rail_section(unit: Dictionary, sec_id: String) -> bool:
	if not rail.sections.has(sec_id):
		return false
	var center := Rail.section_center(rail.sections[sec_id])
	if unit.destination == null and unit.position.distance_to(center) <= Rail.WORK_REACH*0.85:
		return true
	if _assign_route(unit,center):
		unit.erase("work_queue")
		unit.erase("work_queue_error")
		unit.erase("work_cell")
		return true
	for k in 12:
		var spot := center+Vector2.from_angle(TAU*float(k)/12.0)*(Rail.WORK_REACH*0.6)
		if _passable(spot,"technical") and _assign_route(unit,spot):
			unit.erase("work_queue")
			unit.erase("work_queue_error")
			unit.erase("work_cell")
			return true
	return false

# Logistics (rail, pipes, freight, trains and trade) lives in forces.gd, which extends this file and overrides these.
func _step_rail(_delta: float) -> void: pass

func _freight_move_clear(_unit: Dictionary) -> bool: return true
func damage_rail_in_blast(_at: Vector2, _blast_radius: float, _base_damage: float) -> void: pass
func export_hub(_side: String, _site: String) -> Dictionary: return {}


func step(delta: float) -> void:
	if not is_finite(delta) or delta <= 0:
		return
	destroyed_buildings.clear()
	destroyed_building_events.clear()
	derailed_trains.clear()
	launched_trains.clear()
	_replan_for_new_buildings()
	var remaining := delta
	while remaining > 0.0000001:
		var slice := minf(remaining, MAX_SLICE)
		var carriers := _transport_snapshot()
		_step_once(slice)
		_step_boarding()
		_step_embark()
		if not carriers.is_empty():
			_eject_from_destroyed(carriers)
		remaining -= slice


# When the set of buildings changes (one placed or destroyed), every ground formation still on the
# move re-detours the rest of its route, so a building placed across its path is walked around.
# Routes that are already clear come back unchanged, so this is safe to repeat (e.g. after a load).
var _building_keys_hash := 0

# Fuel (campaign/fuel.gd): weighted blue vehicle formation-seconds since the world last collection, and
# whether the shared Fuel stockpile is empty, which slows blue vehicles to `empty_fuel_speed`.
const FUEL_KINDS := ["technical","armored_car","105mm","M777"]
const AIRCRAFT_PREFIX := {"chinook":"CH","apache":"AH","f18":"FA","c130":"HC","little_bird":"LB"}
const LAND_REACH := 3.0 # Map units from its pad at which an aircraft lands.
const AIR_REPAIR_SECONDS := 30.0 # Full repair time on the pad.
const AIR_REARM_SECONDS := 10.0 # Landed time to refill every weapon.
var vehicle_fuel_seconds := 0.0 # Formation time weighted by its moving/stationary Fuel/min rate.
var fuel_empty := false
var red_fuel_empty := false
var red_vehicle_fuel_seconds := 0.0
var empty_fuel_speed := 0.5

func burns_fuel(unit: Dictionary) -> bool:
	if unit.get("aircraft",false):
		return not unit.get("landed",false) # Aircraft burn Fuel only while airborne.
	return unit.get("kind","") in FUEL_KINDS and unit.get("drone_role","") == ""

func _replan_for_new_buildings() -> void:
	if not theatre:
		return
	var keys_hash := route_buildings().keys().hash()
	if keys_hash == _building_keys_hash:
		return
	_building_keys_hash = keys_hash
	for roster: Dictionary in [_units,_enemies,_neutrals]:
		for unit: Dictionary in roster.values():
			if unit.get("destination") == null or unit.get("move_kind",unit.kind) == "large_drone":
				continue
			var route: PackedVector2Array = unit.get("route",PackedVector2Array())
			if not route.is_empty():
				unit.route = avoid_buildings(unit.position,route,unit.get("move_kind",unit.kind))


static func _route_length(unit: Dictionary) -> float:
	var pts: PackedVector2Array = unit.get("route",PackedVector2Array())
	if pts.is_empty():
		return 0.0
	var pos: Vector2 = unit.position
	var total := 0.0
	for p: Vector2 in pts:
		total += pos.distance_to(p)
		pos = p
	return total

func _step_once(delta: float) -> void:
	_drop_red_grid()
	_step_infantry_equipment(delta)
	_step_sniper_teams()
	for faction: String in research:
		if research[faction].active == "": continue
		var output := 0.0
		var buildings: Dictionary = _world_buildings if faction == "blue" else _enemies
		for building: Dictionary in buildings.values():
			if (faction == "blue" or building.get("structure",false)) and building.kind == "research_facility" and building.hp > 0.0 and float(building.build_remaining) <= 0.0:
				output = clampf(float(building.get("workers",20))/20.0,0.0,1.0)*float(ProductionData.SETTINGS.get("research_output",1.0))
				break
		var had_range: bool = research[faction].has("artillery_range")
		var had_spare: bool = research[faction].has("vehicle_ammo_cache")
		research[faction].step(delta,output)
		if not had_range and research[faction].has("artillery_range"):
			for unit: Dictionary in (_units if faction == "blue" else _enemies).values(): _set_range_extension(unit,true)
		if not had_spare and research[faction].has("vehicle_ammo_cache"):
			for unit: Dictionary in (_units if faction == "blue" else _enemies).values():
				if _is_vehicle_for_spare_ammo(unit):
					unit["spare_reloads"] = maxi(1,int(unit.get("spare_reloads",0)))
	for i in range(shell_effects.size()-1,-1,-1):
		shell_effects[i].remaining -= delta
		if shell_effects[i].remaining <= 0:
			shell_effects.remove_at(i)
	_step_drones(delta)
	_step_auto_search()
	_refresh_traffic_counts()
	_cohort_max_rem.clear()
	for u: Dictionary in _units.values()+_enemies.values(): # A red player's groups live in _enemies.
		if u.destination != null and u.has("move_cohort"):
			var cid: int = int(u.move_cohort)
			_cohort_max_rem[cid] = maxf(float(_cohort_max_rem.get(cid,0.0)),_route_length(u))
	for unit: Dictionary in _units.values():
		unit.reload = maxf(0.0,unit.reload-delta)
		_step_prone_unit(unit,delta)
		_work_obstacle(unit,delta)
		_advance_with_fuel(unit,delta,false)
		Breaching.step(self,unit,delta)
		if unit.special_forces:
			_infiltrate(unit,delta)
		if unit.dig_remaining > 0.0:
			unit.dig_remaining = maxf(0, unit.dig_remaining - delta)
			if unit.dig_remaining <= 0.000001:
				unit.dig_remaining = 0.0
				unit.dug_in = true
	if theatre:
		# Recruited formations and UAVs on both sides move before combat resolves.
		# Legacy raiders retain their stop-to-fire movement below.
		for enemy: Dictionary in _enemies.values():
			_step_prone_unit(enemy,delta)
			if controlled_side == "red" and not enemy.get("structure",false): _work_obstacle(enemy,delta)
			if _moves_before_combat(enemy):
				_advance_with_fuel(enemy,delta,true)
			Breaching.step(self,enemy,delta)
	_step_descent(delta)
	_step_aircraft(delta)
	_drop_red_grid()
	_aircraft_combat(delta)
	_update_cover()
	_step_basic_ammo(delta)
	_step_ammo_caches(delta)
	if not theatre:
		return # Encounter fixtures: movement and sight only. All combat is theatre combat.
	_step_works(delta)
	_theatre_combat(delta)
	_step_group_scripts(delta)
	_step_retrograde(delta)


func _moves_before_combat(unit: Dictionary) -> bool:
	return unit.has("dps") or unit.get("drone_role","") != "" or unit.get("aircraft",false)

# Produced ground formations march on a normal Move and stop to fire only when
# the player chooses a target or the commander issues an attack move.
func _march_holds_fire(unit: Dictionary) -> bool:
	return unit.has("dps") and not unit.get("aircraft",false) and unit.get("drone_role","") == "" \
		and unit.destination != null and String(unit.get("focus","")) == "" and not unit.get("attack_move",false)

func can_set_fire_at_will(unit: Dictionary) -> bool:
	return unit.has("artillery") or unit.get("anti_air",false) or not unit.get("weapons",[]).is_empty() \
		or (FIRE_RANGE.has(unit.get("kind","")) and not unit.get("unarmed",false))

func can_attack_move(unit: Dictionary) -> bool:
	return not unit.has("artillery") and not is_air(unit) and FIRE_RANGE.has(unit.get("kind","")) and not unit.get("unarmed",false)

func _allows_auto_fire(unit: Dictionary) -> bool:
	return unit.get("fire_at_will",true) or (unit.get("attack_move",false) and unit.destination != null)

func _advance_with_fuel(unit: Dictionary, delta: float, red: bool) -> void:
	if unit.get("ammo_redeploy",false) and unit.destination == null and not unit.has("ammo_resupply_target"):
		unit.erase("ammo_redeploy")
		unit["gun_action"] = "lay"
	_approach_attack_target(unit)
	var was: Vector2 = unit.position
	if float(unit.get("halt_s",0.0)) > 0.0: unit.halt_s = float(unit.halt_s)-delta
	elif _freight_move_clear(unit): _advance(unit,delta)
	if burns_fuel(unit):
		_burn_fuel(unit,delta*_fuel_rate(unit,not was.is_equal_approx(unit.position)),red)

# Fuel/min: the full rate while it drives or while a Miner loads (its machinery runs; playtest 2026-12-14), else idle.
func _fuel_rate(unit: Dictionary, moving: bool) -> float:
	var working: bool = moving or unit.get("mining",{}).get("state","") == "loading"
	return (Fuel.FUEL_PER_MIN if working else Fuel.FUEL_IDLE_PER_MIN)*float(unit.get("fuel_scale",1.0))

# The explicit target owns movement until another order replaces it. Reuse the
# saved focus and route; refresh only after the target leaves the firing area.
func _approach_attack_target(unit: Dictionary) -> void:
	if not unit.has("focus") or unit.get("immobile",false) or unit.get("structure",false) or unit.get("drone_role","") != "" or unit.get("has_drone",false) or unit.has("ammo_resupply_target"): return
	var target := _focus(unit)
	if target.is_empty():
		_flank_stop(unit)
		return
	if target.get("kind","") != "bunker" and not (red_sees(target) if _enemies.has(unit.id) else _observed(target)): return
	var reach := direct_reach(unit,target.position)
	if unit.get("aircraft",false):
		reach = 0.0
		for weapon: Dictionary in unit.get("weapons",[]):
			if _weapon_can_hit(weapon,target): reach = maxf(reach,float(weapon.range))
	elif not unit.has("artillery"):
		if not _has_primary_ammo(unit) or armor_factor(armor_of(target),unit.get("armor_pen",0.0)) <= 0.0: reach = 0.0
		var second := ground_secondary(unit,target.position)
		if not second.is_empty() and armor_factor(armor_of(target),second.get("armor_pen",unit.get("armor_pen",0.0))) > 0.0:
			reach = maxf(reach,float(second.range))
	if reach <= 0.0: return
	var distance: float = unit.position.distance_to(target.position)
	var clear: bool = unit.has("artillery") or unit.get("aircraft",false) or _line_of_fire(unit.position,target.position,target.id)
	if distance <= reach and clear:
		_flank_stop(unit)
		if unit.has("artillery") and float(unit.get("gun_deployment",0.0)) < 1.0: unit["gun_action"] = "lay"
		return
	var stand_off := reach*0.9 if distance > reach else distance*0.5
	var goal: Vector2 = target.position+target.position.direction_to(unit.position)*stand_off
	if unit.destination == null or unit.destination.distance_to(goal) > maxf(3.0,reach*0.2):
		_assign_route(unit,goal)

const STRANDED_CRAWL := 0.25
const ROAD_HAULER_SCALE := 1.5      # +50% speed on built roads for Cargo Trucks, Miners and Bulldozers.
const OFFROAD_HAULER_SCALE := 0.8   # -20% speed off-road for Cargo Trucks only (user, 2026-11-28: Miners and Bulldozers stay 1.0x).
const ROAD_CELL_CAPACITY := 1       # A 5 m road cell handles 1 hauler cleanly; 2+ slow sharply.
const ROAD_CROWD_FALLOFF := 1.5     # 2 trucks -> 0.40x, 3 trucks -> 0.25x.
const BAY_CAPACITY := 1             # One truck loads/unloads cleanly at a building bay.
const BAY_QUEUE_RADIUS := 15.0      # Map units around a busy bay where approaching trucks queue.
const BAY_CROWD_SCALE := 0.35

var _road_cell_counts := {} # fine Vector2i -> living road haulers on that 5 m road cell
var _bay_busy_counts := {}  # endpoint id -> cargo trucks actively loading/unloading
var _bay_queue_counts := {} # endpoint id -> cargo trucks loading/unloading or queuing nearby

static func _is_road_hauler(unit: Dictionary) -> bool:
	return unit.get("cargo_truck",false) or unit.get("miner",false)

func _refresh_traffic_counts() -> void:
	_road_cell_counts.clear()
	_bay_busy_counts.clear()
	_bay_queue_counts.clear()
	for roster: Dictionary in [_units,_enemies]:
		for unit: Dictionary in roster.values():
			if float(unit.get("hp",0.0)) > 0.0 and _is_road_hauler(unit) and _terrain(unit.position) == "Road":
				var cell := Battlefield.fine_key(unit.position)
				_road_cell_counts[cell] = int(_road_cell_counts.get(cell,0))+1

func _near_bay(_unit: Dictionary, _target_id: String, _point: Vector2) -> bool:
	return false

func _bay_capacity(_target_id: String, _side := "") -> int:
	return BAY_CAPACITY

func traffic_status(unit: Dictionary) -> String:
	if unit.is_empty() or float(unit.get("hp",0.0)) <= 0.0:
		return ""
	if unit.get("cargo_truck",false) and unit.has("freight_order"):
		var order: Dictionary = unit.freight_order
		var phase := String(order.get("phase",""))
		if phase in ["load","unload","move_load","move_unload"]:
			var target_id := String(order.get("source","") if phase in ["load","move_load"] else order.get("dest",""))
			var cap := _bay_capacity(target_id,"red" if _enemies.has(unit.id) else "blue")
			if phase in ["load","unload"] and int(_bay_busy_counts.get(target_id,0)) > cap:
				return "bay busy (%d/%d)" % [int(_bay_busy_counts.get(target_id,0)),cap]
			if phase in ["move_load","move_unload"] and int(_bay_queue_counts.get(target_id,0)) > cap and _near_bay(unit,target_id,unit.position):
				return "bay queue (%d/%d)" % [int(_bay_queue_counts.get(target_id,0)),cap]
	if _is_road_hauler(unit) and _terrain(unit.position) == "Road":
		var crowd := int(_road_cell_counts.get(Battlefield.fine_key(unit.position),0))
		if crowd > ROAD_CELL_CAPACITY:
			return "road congested (%d)" % crowd
	return ""

func _logistics_move_scale(unit: Dictionary, ground: String, point: Vector2) -> float:
	var scale := 1.0
	if _is_road_hauler(unit):
		if ground == "Road":
			scale *= ROAD_HAULER_SCALE
			var crowd := int(_road_cell_counts.get(Battlefield.fine_key(point),1))
			if crowd > ROAD_CELL_CAPACITY:
				scale *= 1.0/(1.0+ROAD_CROWD_FALLOFF*float(crowd-ROAD_CELL_CAPACITY))
		elif ground not in ["Mountain","River",""] and not unit.get("miner",false):
			scale *= OFFROAD_HAULER_SCALE
	elif unit.get("builder",false) and ground == "Road":
		scale *= ROAD_HAULER_SCALE
	if unit.get("cargo_truck",false) and unit.has("freight_order"):
		var order: Dictionary = unit.freight_order
		var phase := String(order.get("phase",""))
		if phase in ["move_load","move_unload"]:
			var target_id := String(order.get("source","") if phase == "move_load" else order.get("dest",""))
			if int(_bay_queue_counts.get(target_id,0)) > _bay_capacity(target_id,"red" if _enemies.has(unit.id) else "blue") and _near_bay(unit,target_id,point):
				scale *= BAY_CROWD_SCALE
	return scale

func held_by_drones(unit: Dictionary) -> bool:
	return not unit.get("drones",{}).is_empty() and not (unit.get("has_drone",false) and technology(unit,"ground_control"))

func _advance(unit: Dictionary, delta: float) -> void:
	if descending(unit): return # Under canopy: a move order waits for the landing.
	if unit.get("cargo",[]).any(func(p): return not p.get("drones",{}).is_empty()): return # Airborne operators need the helicopter to hover.
	if float(unit.get("trench_climb_remaining",0.0)) > 0.0:
		unit.trench_climb_remaining = maxf(0.0,float(unit.trench_climb_remaining)-delta)
		if unit.trench_climb_remaining <= 0.0:
			unit.position = unit.trench_crossing_to
			unit.erase("trench_crossing_to")
			unit.erase("trench_climb_remaining")
		return
	if float(unit.get("prone_up_s",0.0)) > 0.0:
		unit.prone_up_s = maxf(0.0,float(unit.prone_up_s)-delta)
		if unit.prone_up_s <= 0.0:
			unit.erase("prone_up_s")
		return
	if unit.get("prone",false) or float(unit.get("prone_down_s",0.0)) > 0.0:
		if unit.destination != null: _wake_from_prone(unit)
		return
	if unit.has("artillery"):
		delta = _advance_guns(unit,delta)
		if delta <= 0.0: return
	if unit.destination == null:
		return
	if held_by_drones(unit):
		return # Either faction's operator must stay stopped until its UAVs land.
	var points: PackedVector2Array = unit.route
	var remaining := delta
	while remaining > 0.0 and not points.is_empty():
		var point: Vector2 = unit.position
		var speed: float = unit.speed
		var ground := ""
		var movement_kind: String = unit.get("move_kind",unit.kind)
		if movement_kind != "large_drone":
			ground = _terrain(point)
			var factor := 1.0 if unit.kind == "delivery_truck" and not World.BOUNDS.has_point(point) \
				else _terrain_speed_factor(ground,movement_kind)
			var by_terrain: Dictionary = unit.get("terrain_speed",{})
			if factor > 0.0 and by_terrain.has(ground):
				speed = by_terrain[ground]
			elif factor <= 0.0 and ground in ["Mountain","River"]:
				speed *= STRANDED_CRAWL # Inside an impassable edge: crawl out instead of stopping for good.
			else:
				speed *= factor
		speed *= vehicle_move_scale(unit)
		if not unit.get("drones",{}).is_empty(): speed *= DroneTech.MOVING_SPEED # Only reached with Mobile Ground Control.
		if ground == "Woods" and not unit.get("aircraft",false) and unit.get("drone_role","") == "" and not unit.get("train",false) and not _neutrals.has(unit.id) and movement_kind in FUEL_KINDS and technology(unit,"woodland_mobility"):
			speed *= 2.0
		if ground == "Woods" and unit.get("variant","") == "infantry" and technology(unit,"raider"): speed *= 1.25
		if unit.has("speed_cap"):
			speed = minf(speed,float(unit.speed_cap)) # Formation speed: no faster than the slowest in the group.
		speed *= Combat.move_scale(unit) # Suppression slows a formation; pinned slows heavily without halting completely.
		if unit.get("drone_role","") == "": # ISR/explosive drones keep their own workbook speeds.
			speed *= move_scale()
		if unit.has("move_cohort"):
			var cid: int = int(unit.move_cohort)
			var max_rem := float(_cohort_max_rem.get(cid,0.0))
			if max_rem > 2.0:
				var my_rem := _route_length(unit)
				if my_rem < max_rem - 0.5:
					speed *= clampf(my_rem / maxf(max_rem,0.01),0.35,1.0)
		if burns_fuel(unit) and out_of_fuel(unit):
			speed *= 0.0 if unit.get("aircraft",false) else empty_fuel_speed # Out of Fuel: vehicles crawl; aircraft are grounded.
		speed *= _logistics_move_scale(unit,ground,point)
		var distance := point.distance_to(points[0])
		if theatre and _unit_needs_spacing(unit):
			var spacing := unit_spacing_units()
			if spacing > 0.0 and points.size() == 1 and distance <= maxf(spacing*1.35,remaining*speed):
				var end_cell := Battlefield.cell_at(points[0])
				var bunker_goal: bool = unit.kind == "rifle" and field.structures.get(end_cell,"") == "bunker" and points[0].distance_to(field.structure_position(end_cell)) <= 2.0
				if not bunker_goal:
					# Reserve separate endpoints before two approaching units start bypassing each other.
					var free_end := _free_ground_slot(unit,points[0])
					if free_end != points[0]:
						points[0] = free_end
						unit.destination = free_end
						distance = point.distance_to(points[0])
			if spacing > 0.0 and distance > 0.05:
				var forward := point.direction_to(points[0])
				var right := Vector2(-forward.y,forward.x)
				var blocker := {}
				var nearest_d := spacing
				for roster: Dictionary in [_units,_enemies]:
					for other: Dictionary in roster.values():
						if other.id == unit.id or not _unit_needs_spacing(other): continue
						if other.get("sniper_host","") == unit.id or other.get("boarding","") == unit.id: continue
						var rel: Vector2 = other.position-point
						var d := rel.length()
						if d < nearest_d and d > 0.001 and rel.dot(forward) > -0.15*d:
							nearest_d = d
							blocker = other
				if not blocker.is_empty():
					var rel: Vector2 = blocker.position-point
					var lat_dot := rel.dot(right)
					var turn_sign := 1.0 if lat_dot <= 0.05 else -1.0
					var push := clampf((spacing-nearest_d)/maxf(spacing,0.01),0.3,1.1)
					var step_len := minf(remaining*speed,distance)
					var bypassed := false
					for sgn: float in [turn_sign,-turn_sign]:
						var dir := (forward+right*sgn*(0.85+push)).normalized()
						var cand := point+dir*step_len
						if not _in_bounds(cand) or not _passable(cand,movement_kind) or field.rock_at(cand): continue
						if in_trench(unit) and field.piece_at(cand) != "trench": continue
						if unit.kind == "rifle" and Combat.TRENCH_CLIMB_SECONDS > 0.0 and not _trench_transition(point,cand).is_empty(): continue
						unit.position = cand
						unit.watch_direction = dir
						unit["moved"] = true
						bypassed = true
						break
					if bypassed: break
		if unit.kind == "rifle" and Combat.TRENCH_CLIMB_SECONDS > 0.0:
			var crossing := _trench_transition(point,point.move_toward(points[0],remaining*speed))
			if not crossing.is_empty():
				unit.position = crossing.before
				unit["trench_crossing_to"] = crossing.after
				unit["trench_climb_remaining"] = Combat.TRENCH_CLIMB_SECONDS
				break
		if distance > 0:
			unit.watch_direction = point.direction_to(points[0])
			unit["moved"] = true # This step it faces where it is going (`_turn_formations`).
		if distance > remaining * speed:
			unit.position = point.move_toward(points[0], remaining * speed)
			break
		remaining -= distance / speed
		unit.position = points[0]
		points.remove_at(0)
	unit.route = points
	if points.is_empty():
		unit.destination = null
		unit.erase("seeking_cover")
		if unit.get("prone_on_arrival",false):
			unit.erase("prone_on_arrival")
			set_unit_prone(unit,true)
		if unit.has("arrive_facing"): # A right-drag order: turn to the chosen facing on arrival.
			unit.watch_direction = unit.arrive_facing
			unit.erase("arrive_facing")


# The minefield piece a ground unit crossed since its last check (it moves several pieces per tick), or (-1,-1).
func _mine_stepped_on(unit: Dictionary, side: String = "red") -> Vector2i:
	if is_air(unit) or is_building(unit):
		return Vector2i(-1,-1)
	var previous: Variant = unit.get("mine_prev")
	if previous != null and previous == unit.position:
		return Vector2i(-1,-1)
	unit["mine_prev"] = unit.position
	if field.structures.is_empty():
		return Vector2i(-1,-1)
	return field.mine_on_segment(unit.position if previous == null else previous,unit.position,side)

# Both sides, every ground unit (artillery and trucks included), before any rule skips the rest of its pass.
func _step_mine(unit: Dictionary, side: String, damage: Dictionary, blue_credit: Dictionary) -> void:
	var mine := _mine_stepped_on(unit,side)
	if mine == Vector2i(-1,-1):
		return
	field.remove_structure(mine)
	works_revision += 1
	_hit(damage, unit.id, MINE_DAMAGE)
	if side == "red":
		blue_credit[unit.id] = true

# One infantry company per bunker, either side. Red sheet formations (enemy commander)
# occupy bunkers by the same rule; older raiders do not.
func _update_cover() -> void:
	_mark_stationary()
	var bunker_candidates := {}
	var holders := {} # Who held each bunker last pass: the occupant keeps it (was first-listed side on exact ties, so Blue).
	for roster: Dictionary in [_units,_enemies]:
		var red_roster := is_same(roster,_enemies)
		for unit: Dictionary in roster.values():
			if red_roster and not (unit.has("dps") and unit.kind == "rifle"):
				continue
			if unit.get("cover","") == "Bunker": holders[unit.id] = true
			unit.cover = "Dug in" if unit.dug_in else "Open"
			if in_trench(unit) and unit.destination != null:
				unit.cover = "Trench"
			if unit.kind != "rifle" or unit.destination != null:
				continue
			var cell := field.cell_at(unit.position)
			if field.piece_at(unit.position) == "trench":
				unit.cover = "Trench"
				unit.dig_remaining = 0.0
			if field.structures.get(cell, "") == "bunker":
				if not bunker_candidates.has(cell):
					bunker_candidates[cell] = []
				bunker_candidates[cell].append(unit)
	var pad_reach := 7.5 / World.METRES_PER_UNIT
	for cell: Vector2i in bunker_candidates:
		var bunker_at: Vector2 = field.structure_position(cell)
		var best: Dictionary = {}
		var best_score := Vector4(999.0, 999.0, 999.0, 999.0) # [outside_pad, new_occupant, is_engineer, distance_to_bunker]
		for candidate: Dictionary in bunker_candidates[cell]:
			var off: Vector2 = (candidate.position - bunker_at).abs()
			var outside := 0.0 if maxf(off.x, off.y) <= pad_reach else 1.0
			var eng := 1.0 if candidate.get("engineer", false) else 0.0
			var dist: float = candidate.position.distance_to(bunker_at)
			var score := Vector4(outside, 0.0 if holders.has(candidate.id) else 1.0, eng, dist)
			if best.is_empty() or score < best_score:
				best = candidate
				best_score = score
		if not best.is_empty() and best_score.x == 0.0: # Only on the pad: a trench beside it gives no bunker bonus.
			best.cover = "Bunker"
			best.dig_remaining = 0.0


func _can_engage(unit: Dictionary, other: Dictionary, reach: float) -> bool:
	if other.is_empty() or (other.has("hp") and float(other.hp) <= 0.0): return false
	if float(unit.get("trench_climb_remaining",0.0)) > 0.0 or descending(unit) or _trench_blocks(unit,other): return false
	if other.kind == "large_drone":
		return false
	if Combat.tunnel_vision(unit) and not _can_see(unit,other,true):
		return false
	if other.get("special_forces",false) and not _can_see(unit,other):
		return false
	if other.get("kind","") == "rifle" and _terrain(other.position) == "Woods" and not _woods_fire_revealed(other):
		if not _can_see(unit,other):
			var uid := String(unit.get("id",""))
			var spotted := _visible.has(other.id) if _units.has(uid) else (_enemies.has(uid) and red_sees(other))
			if not spotted:
				return false
	if elevation_weapon(unit): reach = maxf(reach,maxf(direct_reach(unit,other.position) if _has_primary_ammo(unit) else 0.0,float(ground_secondary(unit,other.position).get("range",0.0))))
	return unit.position.distance_squared_to(other.position) <= reach * reach \
		and field.clear_sight(unit.position,other.position) and not _screened(unit.position,other.position) \
		and not _building_blocks(unit.position,other.position,other.id)


# Spatial hash of a target roster, built for one combat pass (positions do not change while it is used) so
# _nearest scans only the cells a weapon can reach. Entries keep their roster index, so equal-distance ties
# still go to the earliest candidate exactly as in the full scan. A roster is matched by identity.
const NEAREST_CELL := 128.0 # Map units.
const NEAREST_MAX_REACH := 640.0 # Longer reaches use the full scan.
var _grid_sources: Array[Dictionary] = []
var _grids: Array[Dictionary] = []

func _target_grid(candidates: Dictionary) -> Dictionary:
	var cells := {}
	var index := 0
	for other: Dictionary in candidates.values():
		var at: Vector2 = other.position
		if not at.is_finite() or absf(at.x) > 100000000.0 or absf(at.y) > 100000000.0:
			return {} # Invalid input uses the unchanged full scan.
		var key := Vector2i((at/NEAREST_CELL).floor())
		if not cells.has(key):
			cells[key] = []
		cells[key].append([index,other])
		index += 1
	return cells


func _use_target_grid(candidates: Dictionary) -> void:
	var grid := _target_grid(candidates)
	if not grid.is_empty():
		_grid_sources.append(candidates)
		_grids.append(grid)


func _clear_target_grids() -> void:
	_grid_sources.clear()
	_grids.clear()


func _grid_of(candidates: Dictionary) -> Dictionary:
	for i in _grid_sources.size():
		if is_same(_grid_sources[i],candidates):
			return _grids[i]
	return {}


func _nearest(unit: Dictionary, candidates: Dictionary, reach: float) -> Dictionary:
	var priority: String = unit.get("priority","")
	if priority != "" and priority != "nearest":
		return _preferred(unit,candidates,reach,priority)
	var closest := {}
	var best := INF
	var search_reach := reach*(1.0+Combat.ELEVATION_RANGE) if elevation_weapon(unit) else reach
	var reach_squared := search_reach*search_reach
	var at: Vector2 = unit.position
	var grid := _grid_of(candidates) if not _grids.is_empty() else {}
	if not grid.is_empty() and reach <= NEAREST_MAX_REACH and at.is_finite() and absf(at.x) < 100000000.0 and absf(at.y) < 100000000.0:
		var pad := search_reach+1.0
		var first := Vector2i(((at-Vector2(pad,pad))/NEAREST_CELL).floor())
		var last := Vector2i(((at+Vector2(pad,pad))/NEAREST_CELL).floor())
		# Nearest first (roster order on ties), so the costly line-of-fire check stops at the first target it
		# allows: the same choice as checking every closer candidate, with far fewer checks in a dense fight.
		var reachable: Array = []
		for y in range(first.y,last.y+1):
			for x in range(first.x,last.x+1):
				for entry: Array in grid.get(Vector2i(x,y),[]):
					var squared: float = at.distance_squared_to(entry[1].position)
					if squared <= reach_squared:
						reachable.append([squared,entry[0],entry[1]])
		if reachable.size() > 1:
			reachable.sort_custom(func(a: Array, b: Array) -> bool: return a[0] < b[0] or (a[0] == b[0] and a[1] < b[1]))
		for hit: Array in reachable:
			if _can_engage(unit, hit[2], reach):
				return hit[2]
		return closest
	for other: Dictionary in candidates.values():
		var squared: float = at.distance_squared_to(other.position)
		# Preserve exact engagement checks for nearby candidates; reject distant
		# ones before the function call (and special-forces visibility work).
		if squared <= reach_squared and squared < best and _can_engage(unit, other, reach):
			best = squared
			closest = other
	return closest

# A commander's target priority (orders "priority"): among the enemies this unit can engage now, those of the preferred
# class first (nearest first), otherwise the nearest; "weakest" takes the lowest health share.
const TARGET_PRIORITIES := ["nearest","weakest","armor","infantry","buildings","artillery"]

func _preferred(unit: Dictionary, candidates: Dictionary, reach: float, priority: String) -> Dictionary:
	var chosen := {}
	var best := [INF,INF]
	for other: Dictionary in candidates.values():
		if not _can_engage(unit, other, reach):
			continue
		var building: bool = other.get("structure",false) or _world_buildings.has(other.id)
		var rank := 0.0
		match priority:
			"weakest":
				rank = float(other.hp)/maxf(float(other.get("max_hp",other.hp)),0.001)
			"armor":
				rank = 0.0 if armor_of(other) > 0.0 and not building else 1.0
			"infantry":
				rank = 0.0 if other.kind == "rifle" else 1.0
			"buildings":
				rank = 0.0 if building else 1.0
			"artillery":
				rank = 0.0 if other.has("artillery") else 1.0
		var key := [rank,unit.position.distance_squared_to(other.position)]
		if key[0] < best[0] or (key[0] == best[0] and key[1] < best[1]):
			best = key
			chosen = other
	return chosen


# Targeting (user rule, 2026-11-13): units shoot the enemy the player chose,
# whenever they can, and otherwise the nearest enemy they can engage.
# Empty string on success, otherwise why not.
const FIRE_GROUP_RADIUS_M := 100.0

func can_call_fire(unit: Dictionary) -> bool:
	return unit.get("kind","") == "rifle" and unit.get("drone_role","") == "" and float(unit.get("hp",0.0)) > 0.0

# The observer assigns existing attack orders; the supporting units retain their
# ordinary firing, ammunition, observation and friendly-blast rules.
func submit_call_fire(id: String, enemy_id: String) -> String:
	var observer: Dictionary = _units.get(id,{})
	if not can_call_fire(observer): return "Only infantry can call for fire"
	return _call_fire(observer,enemy_id)

# `only` limits which supporting units may answer (empty = any); an ISR drone may observe (formation script).
func _call_fire(observer: Dictionary, enemy_id: String, only: Array = []) -> String:
	var target: Dictionary = _enemies.get(enemy_id,{})
	if target.is_empty() or target.hp <= 0.0 or is_air(target) or is_building(target): return "Call for Fire needs an enemy ground unit"
	if not _can_see(observer,target): return "Forward observer cannot see target"
	var group: Array = [target]
	for other: Dictionary in _enemies.values():
		if other.id != enemy_id and other.hp > 0.0 and not is_air(other) and not is_building(other) and other.position.distance_to(target.position)*World.METRES_PER_UNIT <= FIRE_GROUP_RADIUS_M and _can_see(observer,other):
			group.append(other)
	var infantry: Array = group.filter(func(u): return u.kind == "rifle")
	var armor: Array = group.filter(func(u): return target_class(u) == "armored")
	var mixed := not infantry.is_empty() and not armor.is_empty()
	var preferred := ["artillery","jet"] if not infantry.is_empty() or armor.is_empty() else ["jet","artillery"]
	var assigned := 0
	for category: String in preferred:
		if assigned > 0 and not mixed: break
		var aims: Array = infantry if category == "artillery" and not infantry.is_empty() else (armor if category == "jet" and not armor.is_empty() else group)
		var best := {}
		var aim := {}
		var distance := INF
		for support: Dictionary in _units.values():
			if support.hp <= 0.0 or support.get("disengage",false): continue
			if not only.is_empty() and not only.has(support.id): continue
			if category == "artillery":
				if not artillery_ready(support) or support.reload > 0.000001: continue
			else:
				if support.get("variant","") != "f18" or support.get("landed",true) or support.has("returning") or out_of_fuel(support): continue
			for candidate: Dictionary in aims:
				var ready := false
				if category == "artillery":
					ready = _artillery_can_hit(support,candidate)
				else:
					for weapon: Dictionary in support.weapons:
						if _weapon_can_hit(weapon,candidate) and support.position.distance_to(candidate.position) <= weapon.range and float(support.weapon_cd.get(weapon.id,0.0)) <= 0.0 and (int(support.get("basic_ammo",{}).get("ammo_bullets",1)) > 0 if weapon.kind == "gun" else int(support.ammo.get(weapon.ammo,0)) > 0): ready = true
				var reach: float = support.position.distance_squared_to(candidate.position)
				if ready and reach < distance:
					best = support
					aim = candidate
					distance = reach
		if not best.is_empty():
			best["focus"] = aim.id
			best.erase("suppress_at")
			assigned += 1
	return "" if assigned > 0 else "No artillery or jet ready in range (or artillery blast unsafe)"

# Drone squads answer an attack order in one motion (user, 2026-12-09): stop, launch an attack drone (or retask the
# one already up) and send it at the target. False when no drone can go (out of range, no stock, scout vehicle):
# the caller then gives the ordinary rifle order. Player orders only; AI callers spend drones their own way.
func drone_strike(id: String, enemy_id: String) -> bool:
	var squad: Dictionary = _units.get(id,{})
	if not squad.get("has_drone",false) or squad.get("aircraft",false) or not (_visible.has(enemy_id) or _visible_buildings.has(enemy_id)): return false
	var target: Dictionary = _enemies.get(enemy_id,_neutrals.get(enemy_id,_world_buildings.get(enemy_id,{})))
	var size: String = squad.get("drone_size","small")
	var reach: float = squad.fire_range if squad.has("drone_size") else drone_spec("fpv",size).range # As in resume_search.
	if target.is_empty() or squad.position.distance_to(target.position) > reach: return false
	var drone_id: String = squad.get("drones",{}).get("fpv","")
	if drone_id == "":
		var moving: Variant = squad.destination
		squad.destination = null # launch_error refuses a moving squad; the stop below is what makes it legal.
		var error := launch_error(squad.id,"fpv",size)
		squad.destination = moving
		if error != "": return false
		submit_stop(squad.id)
		drone_id = launch_drone(squad.id,"fpv",size)
		if drone_id == "": return false
	else:
		submit_stop(squad.id)
	var drone: Dictionary = _units.get(drone_id,_enemies.get(drone_id,{}))
	if drone.is_empty(): return false
	drone.mode = "out"
	drone["target"] = enemy_id
	squad["fpv_attack"] = enemy_id # Keeps striking while its ISR drone sees the target (_step_fpv_attacks).
	return true

# Drone Infantry attack order (playtest 2026-12-14): while the squad's own ISR drone sees the target, it launches
# the next FPV at it as soon as the last one is spent. Ends with the target, or on Stop, Move or another attack.
func _step_fpv_attacks() -> void:
	for squad: Dictionary in _units.values():
		if not squad.has("fpv_attack") or squad.drones.has("fpv"): continue
		var target: Dictionary = _enemies.get(squad.fpv_attack,_neutrals.get(squad.fpv_attack,_world_buildings.get(squad.fpv_attack,{})))
		if target.is_empty() or float(target.get("hp",0.0)) <= 0.0:
			squad.erase("fpv_attack")
			continue
		var watching := false
		for slot: String in ["isr","isr2"]:
			var isr: Dictionary = _units.get(squad.drones.get(slot,""),{})
			if not isr.is_empty() and isr.mode == "out" and _can_see(isr,target): watching = true
		if watching: drone_strike(squad.id,target.id)

func submit_attack(id: String, enemy_id: String) -> String:
	var unit: Dictionary = _units.get(id,{})
	if unit.is_empty():
		return "No unit selected"
	if unit.drone_role != "":
		if not _visible.has(enemy_id) and not _visible_buildings.has(enemy_id):
			return "Target not observed"
		var target: Dictionary = _enemies.get(enemy_id,
			_neutrals.get(enemy_id,_world_buildings.get(enemy_id,{})))
		if target.is_empty():
			return "Target no longer available"
		unit.mode = "out"
		if unit.drone_role == "fpv":
			unit["target"] = enemy_id
		else:
			unit.erase("target")
			unit.erase("search")
			_assign_route(unit,target.position) # An ISR drone goes to watch it.
		return ""
	if unit.get("aircraft",false):
		if unit.get("weapons",[]).is_empty(): return "%s has no weapon" % id
		var chosen := _combatant(enemy_id)
		if is_air(chosen) and not unit.weapons.any(func(w): return w.air): return "%s attacks ground targets only" % unit.get("variant","aircraft").capitalize()
	elif unit.get("variant","") == "s300":
		if not is_air(_combatant(enemy_id)): return "S300 targets UAVs and aircraft only"
	elif unit.get("unarmed",false) or not (FIRE_RANGE.has(unit.kind) or unit.has("artillery")):
		return "%s has no weapon" % id
	var bunker: Variant = _bunker_cell(enemy_id)
	if bunker != null and not bunker_hostile(bunker,"blue"):
		return "Not an enemy bunker"
	if not _visible.has(enemy_id) and not _visible_buildings.has(enemy_id) and bunker == null: # Bunkers are known ground.
		return "Target not observed"
	if unit.has("artillery") and not _artillery_opposes(unit,_combatant(enemy_id)):
		return "Artillery needs an opposing ground unit or building"
	if not unit.get("aircraft",false): submit_stop(id)
	unit["focus"] = enemy_id
	unit.erase("suppress_at")
	unit.erase("retro")
	unit.erase("disengage")
	unit.erase("ammo_resupply_target")
	unit.erase("ammo_return_pos")
	_approach_attack_target(unit)
	return ""


# Suppress order (user, 2026-11-14): fire continuously at a ground point, seen or not,
# until another order. It follows aimed fire's line-of-fire rules (user, 2026-11-14) but
# needs no observed target. Rounds land within SUPPRESS_RADIUS_M of the point; each one
# is a suppression event on a random enemy in that area it has a line of fire to, and
# hits it at AREA_HIT_SHARE of the normal hit chance (light damage). Fires only while
# stopped, in range and with a clear line to the point.
const SUPPRESS_RADIUS_M := 40.0
const AREA_HIT_SHARE := 0.5

func elevation_weapon(unit: Dictionary) -> bool:
	return Map.enabled and not unit.get("aircraft",false) and not unit.has("artillery") \
		and unit.get("kind","") in ["rifle","technical","armored_car"] \
		and not unit.get("anti_armor",false) and not unit.get("anti_air",false) and unit.get("drone_role","") == ""

func elevation_fraction(high: Vector2, low: Vector2) -> float:
	if not Map.enabled: return 0.0
	return clampf((Map.height_at(World.to_metres(high))-Map.height_at(World.to_metres(low)))/Combat.ELEVATION_CAP_M,0.0,1.0)

func direct_reach(unit: Dictionary, point: Variant = null) -> float:
	var base: float = unit.get("fire_range",FIRE_RANGE.get(unit.kind,0.0)*range_scale()*ground_weapon_range_scale())+bunker_range_bonus(unit)
	if unit.get("variant","") == "sniper_team": base *= 2.0
	return base*(1.0+Combat.ELEVATION_RANGE*elevation_fraction(unit.position,point)) if point != null and elevation_weapon(unit) else base

func ground_secondary(unit: Dictionary, point: Vector2) -> Dictionary:
	var second: Dictionary = unit.get("secondary",{})
	if unit.has("javelin_ammo") and int(unit.javelin_ammo) <= 0: return {}
	if unit.has("secondary_ammo") and int(unit.get("basic_ammo",{}).get(unit.secondary_ammo,0)) <= 0: return {}
	if second.is_empty() or not elevation_weapon(unit) or unit.get("javelin",false): return second
	second = second.duplicate()
	second.range *= 1.0+Combat.ELEVATION_RANGE*elevation_fraction(unit.position,point)
	return second


func submit_suppress(id: String, point: Vector2) -> String:
	var error := suppress_error(id,point)
	if error != "":
		return error
	var unit: Dictionary = _roster_of(id)[id]
	if unit.destination != null: # Stop to fire.
		if _units.has(id):
			submit_move(id,unit.position)
		else:
			unit.destination = null
			unit.route = PackedVector2Array()
	unit.erase("focus")
	unit.erase("retro")
	unit["suppress_at"] = point
	unit.erase("disengage")
	return ""


func suppress_error(id: String, point: Vector2) -> String:
	var unit: Dictionary = _roster_of(id).get(id,{})
	if unit.is_empty():
		return "No unit selected"
	if unit.get("unarmed",false) or not FIRE_RANGE.has(unit.kind) or unit.has("artillery") or unit.drone_role != "":
		return "%s cannot fire suppression" % id
	if not _in_bounds(point):
		return "Outside the theatre"
	if unit.position.distance_to(point) > direct_reach(unit,point):
		return "Out of range (%d m)" % roundi(direct_reach(unit,point)*World.METRES_PER_UNIT)
	if not _line_of_fire(unit.position,point):
		return "No line of fire to that point"
	return ""


# The line-of-fire part of `_can_engage`: hills, walls and woods, smoke, and buildings.
func _line_of_fire(from: Vector2, to: Vector2, subject := "") -> bool:
	return field.clear_sight(from,to) and not _screened(from,to) and not _building_blocks(from,to,subject)


func _same_trench(shooter: Dictionary, target: Dictionary) -> bool:
	return in_trench(shooter) and in_trench(target) and _straight_trench(shooter.position,target.position)

func _straight_trench(from: Vector2, to: Vector2) -> bool:
	var a := Battlefield.fine_key(from)
	var b := Battlefield.fine_key(to)
	# Orthogonal module channels do not permit diagonal shots across a corner's soil.
	if a.x != b.x and a.y != b.y: return false
	var steps := maxi(1,ceili(from.distance_to(to)/(Battlefield.FINE*0.25)))
	for i in steps+1:
		if field.piece_at(from.lerp(to,float(i)/steps)) != "trench": return false
	return true

func _trench_blocks(shooter: Dictionary, target: Dictionary) -> bool:
	return in_trench(shooter) and in_trench(target) and not _straight_trench(shooter.position,target.position)

func _trench_transition(from: Vector2, to: Vector2) -> Dictionary:
	var steps := maxi(1,ceili(from.distance_to(to)/(Battlefield.FINE*0.25)))
	var inside := field.piece_at(from) == "trench"
	for i in range(1,steps+1):
		var after := from.lerp(to,float(i)/steps)
		if (field.piece_at(after) == "trench") == inside: continue
		var before := from.lerp(to,float(i-1)/steps)
		for j in 8:
			var middle := before.lerp(after,0.5)
			if (field.piece_at(middle) == "trench") == inside: before = middle
			else: after = middle
		return {"before":before,"after":after}
	return {}

func _mark_woods_fire(shooter: Dictionary) -> void:
	if "sniper" in shooter.get("equipment",[]): shooter["sniper_fired"] = combat_clock
	shooter["active_fire_until"] = combat_clock+Combat.ACTIVE_SHOOTER_SECONDS
	if shooter.get("kind","") == "rifle" and _terrain(shooter.position) == "Woods":
		shooter["woods_reveal_until"] = combat_clock + Combat.WOODS_FIRE_REVEAL_SECONDS

func _fire_area(shooter: Dictionary, point: Vector2) -> void:
	if float(shooter.get("trench_climb_remaining",0.0)) > 0.0 or descending(shooter): return
	if not _has_primary_ammo(shooter): return
	if in_trench(shooter) and field.piece_at(point) == "trench" and not _straight_trench(shooter.position,point): return
	if not _line_of_fire(shooter.position,point):
		return # Something now blocks the aim point (smoke, a new wall): hold fire, keep the order.
	var shots_count := Combat.alive_members(shooter)
	if shooter.has("primary_ammo"):
		shots_count = mini(shots_count,maxi(0,int(shooter.get("basic_ammo",{}).get(shooter.primary_ammo,0))))
		if shots_count <= 0: return
		shooter.basic_ammo[shooter.primary_ammo] = int(shooter.basic_ammo[shooter.primary_ammo])-shots_count
	_mark_woods_fire(shooter)
	var radius := SUPPRESS_RADIUS_M/World.METRES_PER_UNIT
	# Same line-of-fire rules as aimed fire (terrain, walls, smoke, buildings); only seeing the enemy is not needed.
	var red := _enemies.has(shooter.id)
	var inside: Array = (_units if red else _enemies).values().filter(func(e): return e.position.distance_to(point) <= radius and not _trench_blocks(shooter,e) and _line_of_fire(shooter.position,e.position,e.id))
	var base: float = shooter.get("dps",FIRE_DAMAGE.get(shooter.kind,0.0)*ground_weapon_damage_scale())
	var per_hit := Combat.damage_per_hit(shooter,base,FIRE_INTERVAL)
	var ranged := Combat.range_accuracy(shooter.position.distance_to(point),direct_reach(shooter,point))
	var weight: float = shooter.get("suppress_weight",1.0)
	Combat.add_outgoing(shooter,combat_clock,shots_count*weight)
	var flight: float = shooter.position.distance_to(point)*World.METRES_PER_UNIT/Combat.PROJECTILE_SPEED_M
	var landed := []
	for i in shots_count:
		var land: Vector2 = point+Vector2.from_angle(combat_rng.randf()*TAU)*sqrt(combat_rng.randf())*radius
		var hit := false
		if not inside.is_empty():
			var target: Dictionary = inside[combat_rng.randi()%inside.size()]
			var moving_t: bool = target.get("destination") != null
			var cover := cover_of(target,shooter.position)
			var strength: float = 0.0 if cover == "Trench" and _same_trench(shooter,target) else Combat.cover_strength(target,cover,shooter.position)
			var covered := strength if cover in Combat.ALWAYS_USED or combat_rng.randf() < Combat.cover_use(target) else 0.0
			var base_rate := 1.0 if (cover == "Trench" and _same_trench(shooter,target)) else 1.0-covered
			var move_supp := Combat.MOVING_SUPPRESSION_MULT if (target.get("kind","") == "rifle" and moving_t and float(target.get("halt_s",0.0)) <= 0.0) else 1.0
			var flank_supp := Combat.FLANK_SUPPRESSION_MULT if Combat.outside_vision_cone(target,shooter.position) else 1.0
			var suppress_rate := base_rate*move_supp*flank_supp
			hit = combat_rng.randf() < Combat.hit_chance(shooter,moving_t,covered,terrain_accuracy(shooter,target)*ranged)*AREA_HIT_SHARE
			var multiplier: float = armor_factor(armor_of(target),shooter.get("armor_pen",0.0))*type_factor(shooter.get("targets",[]),target) \
				*flank_multiplier(shooter.position,target)
			multiplier *= infantry_damage_multiplier(shooter,target)
			rounds.append({"shooter":shooter.id,"source_position":shooter.position,"blue_credit":not red,"research_infantry":shooter.kind == "rifle","target":target.id,"remaining":flight,"per_hit":per_hit*multiplier,
				"damage":per_hit*multiplier if hit else 0.0,"suppress":weight*suppress_rate,"suppress_rate":suppress_rate})
			if hit:
				land = target.position
		landed.append({"to":land,"hit":hit})
	_volley(shooter,{"position":point},"red" if red else "blue",landed,flight)


# The faction's chosen target, or {} once it is destroyed (the order then lapses).
func _focus(unit: Dictionary) -> Dictionary:
	if not unit.has("focus"):
		return {}
	var opponents := _units if _enemies.has(unit.id) else _enemies
	if opponents.has(unit.focus):
		return opponents[unit.focus]
	if not _enemies.has(unit.id) and _neutrals.has(unit.focus):
		return _neutrals[unit.focus]
	if _world_buildings.has(unit.focus):
		return _world_buildings[unit.focus]
	if String(unit.focus).begins_with("bunker:"):
		var cell: Variant = _bunker_cell(unit.focus)
		if cell != null and bunker_hostile(cell,"red" if _enemies.has(unit.id) else "blue"): return _bunker_target(unit.focus)
	if rail.trains.has(unit.focus) and (rail.trains[unit.focus].get("side","blue") == "red") != _enemies.has(unit.id):
		return _combatant(unit.focus)
	unit.erase("focus")
	return {}


func _artillery_enemies(battery: Dictionary) -> Dictionary:
	var red := _enemies.has(battery.id)
	var targets := _units.duplicate() if red else _enemies.duplicate()
	if red:
		for id: String in _world_buildings:
			if _world_buildings[id].get("side","blue") == "blue":
				targets[id] = _world_buildings[id]
	return targets

func _artillery_opposes(battery: Dictionary, target: Dictionary) -> bool:
	if target.is_empty() or target.get("kind","") == "large_drone":
		return false
	return (_units.has(target.id) or (_world_buildings.has(target.id) and _world_buildings[target.id].get("side","blue") == "blue")) if _enemies.has(battery.id) else _enemies.has(target.id)

func _artillery_can_hit(battery: Dictionary, enemy: Dictionary) -> bool:
	if not artillery_ready(battery) or not _artillery_opposes(battery,enemy) or float(enemy.get("hp",0.0)) <= 0.0 \
			or battery.position.distance_to(enemy.position) > battery.fire_range:
		return false
	if int(battery.get("basic_ammo",{}).get("ammo_shells",1)) <= 0:
		return false
	if Combat.tunnel_vision(battery) and not _can_see(battery,enemy,true):
		return false
	var red := _enemies.has(battery.id)
	if not (red_sees(enemy) if red else _observed(enemy)):
		return false # Current sight, never a stale contact or last-seen marker.
	return true # HE permits friendly fire, including danger-close missions.


# The chosen target if the battery can shell it, else the nearest observed enemy
# in range. Friendly proximity does not prevent fire.
func _artillery_target(battery: Dictionary) -> Dictionary:
	var focus := _focus(battery)
	if not focus.is_empty() and _artillery_can_hit(battery, focus):
		return focus
	if not _allows_auto_fire(battery): return {}
	var best := {}
	var best_distance := INF
	for enemy: Dictionary in _artillery_enemies(battery).values():
		var distance: float = battery.position.distance_to(enemy.position)
		if distance < best_distance and _artillery_can_hit(battery, enemy):
			best = enemy
			best_distance = distance
	return best


var _red_obs_cache := {}
var _red_obs_grid: Variant = null
var _red_obs_list: Array = []

func _invalidate_red_sight() -> void:
	_red_obs_cache.clear()
	_drop_red_grid()

func _drop_red_grid() -> void:
	_red_obs_grid = null
	_red_obs_list.clear()

func red_sees(subject: Dictionary) -> bool:
	if not theatre:
		return _enemies.values().any(func(observer): return _can_see(observer,subject))
	var sid := String(subject.get("id",""))
	if sid != "" and _red_obs_cache.has(sid):
		return _red_obs_cache[sid]
	if _red_obs_grid == null:
		_red_obs_list = _enemies.values()
		_red_obs_grid = _observation_grid(_red_obs_list)
	var seen := false
	for observer: Dictionary in _observation_candidates(subject,_red_obs_list,_red_obs_grid):
		if _can_see(observer,subject):
			seen = true
			break
	if sid != "":
		_red_obs_cache[sid] = seen
	return seen


func _red_artillery_target(battery: Dictionary) -> Dictionary:
	return _artillery_target(battery)


func _shell(battery: Dictionary, target: Vector2, type: String, radius: float, life: float, effect := true) -> void:
	report_artillery_origin(battery)
	battery["active_fire_until"] = combat_clock+Combat.ACTIVE_SHOOTER_SECONDS
	battery.reload = artillery_reload(battery)
	battery["volleys"] = int(battery.get("volleys",0))+1
	battery["aim"] = target
	shots.append({"id":battery.id,"from":battery.position,"to":target,"side":"red" if _enemies.has(battery.id) else "blue","remaining":0.16,"shell":type})
	if effect: shell_effects.append({"type":type,"position":target,"remaining":life,"radius":radius})

func artillery_reload(battery: Dictionary) -> float:
	var rate_mod := Combat.fire_rate_scale(battery)
	if str(battery.get("variant","")).begins_with("mortar_"): return float(battery.artillery.reload)/maxf(0.1,rate_mod)
	var scale: float = ProductionData.SETTINGS.get("artillery_rate_scale",0.5) if theatre else 1.0
	return float(battery.artillery.reload)/maxf(0.01,scale*rate_mod)

# Ground observers on a hill fire more accurately downhill, on both sides.
func terrain_accuracy(shooter: Dictionary, target: Dictionary) -> float:
	if Map.enabled:
		if not elevation_weapon(shooter) or is_air(target): return 1.0
		return (1.0+Combat.ELEVATION_ACCURACY*elevation_fraction(shooter.position,target.position)) \
			*(1.0-Combat.ELEVATION_PROTECTION*elevation_fraction(target.position,shooter.position))
	var high: bool = World.on_hill(shooter.position) if theatre else _terrain(shooter.position) == "Hills"
	var low: bool = not World.on_hill(target.position) if theatre else _terrain(target.position) != "Hills"
	return Combat.HILL_ACCURACY if high and low and shooter.kind != "large_drone" and target.get("kind","") != "large_drone" else 1.0


func artillery_impact(battery: Dictionary, aim: Vector2, guided := false) -> Vector2:
	# Full square widths in metres; the outer draw excludes the inner square.
	var widths := Vector2(30.0,90.0) if battery.kind == "M777" else Vector2(20.0,60.0)
	widths = battery.artillery.get("dispersion_m",widths)
	if guided: widths *= 0.5 # GPS-Guided Munition against a moving unit.
	var inner: float = widths.x*0.5/World.METRES_PER_UNIT
	var outer: float = widths.y*0.5/World.METRES_PER_UNIT
	if outer <= 0.0: return aim
	inner = clampf(inner,0.0,outer*0.999) # Keep the outer band nonempty for overridden widths.
	if combat_rng.randf() < 0.66:
		return aim+Vector2(combat_rng.randf_range(-inner,inner),combat_rng.randf_range(-inner,inner))
	var offset := Vector2.ZERO
	while maxf(absf(offset.x),absf(offset.y)) <= inner:
		offset = Vector2(combat_rng.randf_range(-outer,outer),combat_rng.randf_range(-outer,outer))
	return aim+offset

# Fires one HE shell: the impact point is drawn now, and the shell joins `rounds` until it lands (flight time from the
# distance and the workbook shell speed). Damage then hits whoever is in the blast, friend or foe.
func _he_salvo(battery: Dictionary, target: Vector2, _damage: Dictionary = {}, _credit: Dictionary = {}, _blue_credit: Dictionary = {}, moving := false) -> void:
	if int(battery.get("basic_ammo",{}).get("ammo_shells",1)) <= 0:
		return
	var salvo_scale := 1.0
	if battery.get("basic_ammo",{}).has("ammo_shells"):
		var shells_have := int(battery.basic_ammo.ammo_shells)
		if String(battery.get("variant","")).begins_with("mortar_"):
			battery.basic_ammo["ammo_shells"] = maxi(0,shells_have-1)
		else:
			var guns := maxi(1,Combat.alive_members(battery))
			var used := mini(guns,shells_have)
			battery.basic_ammo["ammo_shells"] = maxi(0,shells_have-used)
			salvo_scale = float(used)/float(guns)
	var aim := target
	target = artillery_impact(battery,aim,moving and RANGE_EXTENDED_GUNS.has(battery.get("variant","")) and technology(battery,"gps_munition"))
	var blast: float = battery.artillery.blast
	_shell(battery, target, "HE", blast, SHELL_LIFE, false)
	battery["aim"] = aim # Orders retain the intended point; effects use the actual impact.
	var mortar: bool = battery.get("kind","") == "mortar"
	var speed := float(ProductionData.SETTINGS.get("mortar_shell_speed" if mortar else "artillery_shell_speed",300.0))
	shots[-1]["flight"] = maxf(1.0,battery.position.distance_to(target)*World.METRES_PER_UNIT/maxf(speed,1.0)) # The round is drawn in the air this long.
	rounds.append({"shell":"HE","shooter":battery.id,"blue_credit":_units.has(battery.id),"impact":target,
		"remaining":maxf(1.0,battery.position.distance_to(target)*World.METRES_PER_UNIT/maxf(speed,1.0)),
		"salvo":battery.artillery.salvo*battery.hp/battery.max_hp*salvo_scale,"blast":blast,"edge":0.0 if mortar else HE_EDGE,
		"armor_pen":battery.get("armor_pen",0.0),"targets":battery.get("targets",[])})

func _land_shell(shell: Dictionary, damage: Dictionary, credit: Dictionary = {}, blue_credit: Dictionary = {}) -> void:
	var target: Vector2 = shell.impact
	var blast: float = shell.blast
	shell_effects.append({"type":"HE","position":target,"remaining":SHELL_LIFE,"radius":blast})
	for roster: Dictionary in [_units,_enemies,_neutrals,_world_buildings]:
		for victim: Dictionary in roster.values():
			var distance: float = victim.position.distance_to(target)
			if distance > blast or victim.kind == "large_drone":
				continue
			var falloff := 1.0 - (1.0-float(shell.edge)) * distance / blast
			var amount: float = shell.salvo * falloff * armor_factor(armor_of(victim),shell.armor_pen) * type_factor(shell.targets,victim)
			credit_research_damage(victim,minf(amount,maxf(0.0,float(victim.hp)-float(damage.get(victim.id,0.0)))),shell.shooter,"blue" if shell.blue_credit else "red",false)
			_hit(damage, victim.id, amount)
			if amount > 0.0:
				credit[victim.id] = shell.shooter
				blue_credit[victim.id] = shell.blue_credit
	damage_rail_in_blast(target, blast, shell.salvo)


# Manual smoke mission (theatre mode). Empty string on success, otherwise why not.
func artillery_ready(unit: Dictionary) -> bool:
	return unit.has("artillery") and float(unit.get("gun_deployment",0.0)) >= 1.0 and unit.get("gun_action","") == "" and unit.destination == null

func gun_duration(action: String, unit: Dictionary = {}) -> float:
	var key := "lay_seconds" if action == "lay" else "recover_seconds"
	if unit.get("artillery",{}).has(key): return maxf(0.01,float(unit.artillery[key]))
	return maxf(0.01,float(ProductionData.SETTINGS.get("artillery_lay_seconds" if action == "lay" else "artillery_recover_seconds",8.0 if action == "lay" else 5.0)))

# Both factions use explicit stance orders. Reversing direction keeps completed progress.
func submit_gun_order(id: String, action: String) -> String:
	var unit: Dictionary = _units.get(id,_enemies.get(id,{}))
	if not unit.has("artillery") or float(unit.get("hp",0.0)) <= 0.0: return "Select living artillery"
	if action not in ["lay","recover"]: return "Unknown gun order"
	if action == "recover": unit.erase("focus")
	unit.erase("fire_mission")
	unit.destination = null
	unit.route = PackedVector2Array()
	unit.erase("arrive_facing")
	unit.erase("disengage")
	var amount := float(unit.get("gun_deployment",0.0))
	unit["gun_action"] = "" if (amount >= 1.0 if action == "lay" else amount <= 0.0) else action
	return ""

func _advance_guns(unit: Dictionary, delta: float) -> float:
	var amount := float(unit.get("gun_deployment",0.0))
	if unit.destination != null and amount > 0.0: unit["gun_action"] = "recover"
	var action: String = unit.get("gun_action","")
	if action == "": return delta
	var duration := gun_duration(action,unit)
	var needed := (1.0-amount if action == "lay" else amount)*duration
	var spent := minf(delta,needed)
	unit["gun_deployment"] = clampf(amount+(spent/duration if action == "lay" else -spent/duration),0.0,1.0)
	if needed <= delta+0.000001:
		unit["gun_deployment"] = 1.0 if action == "lay" else 0.0
		unit["gun_action"] = ""
	return maxf(0.0,delta-spent)

func gun_status(unit: Dictionary) -> String:
	var action: String = unit.get("gun_action","")
	var amount := float(unit.get("gun_deployment",0.0))
	if action != "":
		return "%s %ds" % ["Lay Guns" if action == "lay" else "Recover Guns",ceili((1.0-amount if action == "lay" else amount)*gun_duration(action,unit))]
	if unit.has("fire_mission"):
		return "%s mission: %d salvos left" % [unit.fire_mission.ammo,unit.fire_mission.remaining]
	return "Guns ready" if artillery_ready(unit) else "Guns packed - order Lay Guns to fire"

func fire_smoke(id: String, target: Vector2) -> String:
	var battery: Dictionary = _units.get(id,{})
	if not battery.has("artillery"):
		return "Not an artillery battery"
	if not _in_bounds(target):
		return "Outside the theatre"
	if battery.destination != null:
		return "Battery must be stationary"
	if not artillery_ready(battery): return gun_status(battery)
	if battery.reload > 0.000001:
		return "Reloading (%ds)" % ceili(battery.reload)
	if battery.position.distance_to(target) > battery.fire_range:
		return "Out of range (%d m)" % roundi(battery.fire_range*World.METRES_PER_UNIT)
	_shell(battery, target, "smoke", SMOKE_RADIUS, SMOKE_SECONDS)
	_update_observations()
	return ""


func artillery_mission_error(id: String, target: Vector2, ammo: String) -> String:
	var battery: Dictionary = _units.get(id,_enemies.get(id,{}))
	if not battery.has("artillery") or float(battery.get("hp",0.0)) <= 0.0: return "Select living artillery"
	if ammo not in ["HE","smoke"]: return "Ammunition is HE or smoke"
	if not _in_bounds(target): return "Outside the theatre"
	if not artillery_ready(battery): return gun_status(battery)
	if battery.reload > 0.000001: return "Reloading"
	if battery.position.distance_to(target) > battery.fire_range: return "Out of range"
	if ammo == "HE" and int(battery.get("basic_ammo",{}).get("ammo_shells",1)) <= 0: return "Out of shells"
	return ""

func submit_artillery_mission(id: String, target: Vector2, ammo: String, salvos: int) -> String:
	var error := artillery_mission_error(id,target,ammo)
	if error != "": return error
	if salvos < 1 or salvos > 10: return "Choose 1 to 10 salvos per battery"
	var battery: Dictionary = _units.get(id,_enemies.get(id,{}))
	battery["fire_mission"] = {"point":target,"ammo":ammo,"remaining":salvos}
	battery["disengage"] = false
	battery.erase("focus")
	return ""

func _advance_fire_mission(battery: Dictionary, damage: Dictionary, credit: Dictionary, blue_credit: Dictionary) -> void:
	var mission: Dictionary = battery.fire_mission
	# Recheck readiness at every salvo; keep the frozen aim point.
	if artillery_mission_error(battery.id,mission.point,mission.ammo) != "": return
	if mission.ammo == "HE":
		_he_salvo(battery,mission.point,damage,credit,blue_credit)
	else:
		_shell(battery,mission.point,"smoke",SMOKE_RADIUS,SMOKE_SECONDS)
	mission.remaining -= 1
	if mission.remaining <= 0:
		battery.erase("fire_mission")
		battery["disengage"] = true # Finishing a bounded mission must not resume unlimited automatic fire.


func _hit(damage: Dictionary, id: String, amount: float) -> void:
	damage[id] = float(damage.get(id, 0.0)) + amount

func _remove_world_building(id: String) -> void:
	var building: Dictionary = _world_buildings.get(id,{})
	if building.is_empty():
		return
	if building.get("export_hub",false):
		building.hp = building.max_hp # The Export Hub cannot be destroyed: nobody could build another.
		return
	destroyed_buildings.append(building.get("kind","building"))
	destroyed_building_events.append({"id":id,"kind":building.get("kind","building"),"side":building.get("side","blue"),
		"workers":int(building.get("workers",ProductionData.SETTINGS.get("building_staff",20.0))),"home_site_id":building.get("home_site_id","")})
	_world_buildings.erase(id)
	if _enemies.has(id) and _enemies[id].get("structure",false):
		_enemies.erase(id)
		_remembered.erase(id)
	if building.has("claimed_deposit"): lost_claims.append(building)
	for site: Dictionary in linked_buildings: site.erase(id)
	_visible_buildings.erase(id)
	if building.get("kind","") == "rail_station": rail.sync_stations(route_buildings())
	_detonate_ammo_cache(building)


# A Red player's buildings are enemy structures sharing its production records: remove them there too,
# or the world step re-adds the dead building from production.
func _remove_controlled_building(id: String) -> void:
	if controlled_side != "red" or not controlled_buildings.has(id):
		return
	var building: Dictionary = controlled_buildings[id]
	if building.get("export_hub",false):
		building.hp = building.max_hp
		return
	destroyed_buildings.append(building.get("kind","building"))
	destroyed_building_events.append({"id":id,"kind":building.get("kind","building"),"side":building.get("side","red"),
		"workers":int(building.get("workers",ProductionData.SETTINGS.get("building_staff",20.0))),"home_site_id":building.get("home_site_id","")})
	controlled_buildings.erase(id)
	for site: Dictionary in linked_buildings: site.erase(id)
	if building.get("kind","") == "rail_station": rail.sync_stations(route_buildings())
	_detonate_ammo_cache(building)

static func demobilize_personnel(unit: Dictionary) -> int:
	var spec: Dictionary = ProductionData.PRODUCTS.get(unit.get("variant",""),{})
	var crew := int(spec.get("personnel",0))
	if crew <= 0:
		return 0
	var ratio := clampf(float(unit.get("hp",0.0))/maxf(1.0,float(unit.get("max_hp",1.0))),0.0,1.0)
	return floori(float(crew)*ratio+0.000001)

func demobilize_error(id: String) -> String:
	var unit: Dictionary = controlled_units().get(id,{})
	if unit.is_empty() or float(unit.get("hp",0.0)) <= 0.0:
		return "Unit not available"
	if unit.get("structure",false) or unit.get("kind","") == "delivery_truck" or unit.get("drone_role","") != "":
		return "Cannot demobilize this unit"
	if not unit.get("cargo",[]).is_empty():
		return "Unload passengers before demobilizing"
	return ""

func demobilize(id: String, economy = null, production = null) -> int:
	if demobilize_error(id) != "":
		return -1
	var roster := controlled_units()
	var unit: Dictionary = roster[id]
	if unit.has("commander"):
		leave_commander(id)
	if not unit.get("drones",{}).is_empty():
		for drone_id: String in unit.get("drones",{}).values().duplicate():
			var drone: Dictionary = roster.get(drone_id,{})
			if not drone.is_empty():
				_land(drone,false)
	var refunded := demobilize_personnel(unit)
	roster.erase(id)
	_update_observations()
	if economy != null and economy.has_method("refund_working_age"):
		economy.refund_working_age(refunded,production)
	return refunded


func _in_bounds(point: Vector2) -> bool:
	return point.is_finite() and (World.BOUNDS if theatre else MAP_BOUNDS).has_point(point)


func _terrain(point: Vector2) -> String:
	return World.terrain_at(point) if theatre else Atlas.terrain_at(terrain_district,point)


# The speed factor for a terrain name already looked up: the same table Battlefield/Atlas.speed_factor apply
# after their own terrain lookup, so a step does one lookup instead of two. Off the theatre map (no terrain) it is 0.
func _terrain_speed_factor(ground: String, kind: String) -> float:
	var rifle := kind == "rifle"
	match ground:
		"River": return 0.42 if rifle else 0.0
		"Mountain": return 0.55 if rifle else 0.0
		"Road": return 1.12 if rifle else 1.35
		"Woods": return 0.80 if rifle else 0.55
		"Hills": return 0.85 if rifle else 0.70
		"": return 0.0 if theatre else 1.0
	return 1.0


func _speed_factor(point: Vector2, kind: String) -> float:
	return World.speed_factor(point,kind) if theatre else Atlas.speed_factor(terrain_district,point,kind)


func _passable(point: Vector2, kind: String) -> bool:
	return World.passable(point,kind) if theatre else Atlas.passable(terrain_district,point,kind)


# A stationary enemy formation holding a town or post (theatre mode). Inside a
# bunker cell it takes the same protection as friendly infantry.
func add_garrison(id: String, at: Vector2, health: float) -> bool:
	if _enemies.has(id) or _units.has(id) or not _in_bounds(at):
		return false
	var guard := _unit(id, "rifle", at)
	guard.hp = health
	guard.max_hp = health
	guard["garrison"] = true
	configure_basic_ammo(guard, "red")
	_enemies[id] = guard
	_update_observations()
	return true


# Flank rules (user, 2026-11-27). Direct fire does more damage to the side or rear of ground infantry
# and vehicles, judged by `watch_direction`: front 90 degrees x1, each side, then the rear 90 degrees.
# Aircraft, UAVs, buildings, trains and bunker occupants have no flank.
func _can_be_flanked(unit: Dictionary) -> bool:
	return unit.has("watch_direction") and not is_air(unit) and not unit.get("aircraft",false) \
		and not is_building(unit) and not unit.get("train",false) and not in_bunker(unit)


func flank_multiplier(from: Vector2, target: Dictionary) -> float:
	if not _can_be_flanked(target) or from.is_equal_approx(target.position):
		return 1.0
	var angle := absf(target.watch_direction.angle_to(from-target.position))
	if angle <= PI*0.25+0.001:
		return 1.0
	if angle <= PI*0.75+0.001:
		return ProductionData.SETTINGS.get("flank_side_damage",1.5)
	return ProductionData.SETTINGS.get("flank_rear_damage",2.0)


# A formation that moved this step already faces its travel direction. A stopped one faces what it is
# shooting at; if it is not shooting, whoever last shot at it. Suppressed formations turn gradually.
func _turn_formations(delta: float) -> void:
	var rate := deg_to_rad(ProductionData.SETTINGS.get("flank_turn_rate",45.0))
	for roster: Dictionary in [_units,_enemies,_neutrals]:
		for unit: Dictionary in roster.values():
			var moved: bool = unit.get("moved",false)
			unit.erase("moved")
			if moved or not unit.has("watch_direction") or is_air(unit) or unit.get("aircraft",false):
				continue
			var at: Vector2
			if Combat.tunnel_vision(unit) and unit.has("suppression_direction"):
				at = unit.position+unit.suppression_direction
			elif unit.get("reload",0.0) > 0.000001 and unit.has("aim"):
				at = unit.aim
			elif unit.has("threat_at") and combat_clock-float(unit.threat_at) <= fire_interval()*2.0:
				at = unit.threat_from
			else:
				continue
			if at.is_equal_approx(unit.position):
				continue
			var wanted: Vector2 = unit.position.direction_to(at)
			if Combat.penalty(unit) > 0.0:
				var turn: float = unit.watch_direction.angle_to(wanted)
				wanted = unit.watch_direction.rotated(clampf(turn,-rate*delta,rate*delta))
			unit.watch_direction = wanted.normalized()
			unit["turns"] = true # The world draws this heading instead of the last aim point.


func _volley(shooter: Dictionary, target: Dictionary, side: String, landed: Array = [], flight := 0.0) -> void:
	shooter.reload = fire_interval()/maxf(0.1,Combat.fire_rate_scale(shooter))
	shooter["volleys"] = int(shooter.get("volleys",0))+1
	shooter["aim"] = target.position
	shots.append({"id":shooter.id,"from":shooter.position,"to":target.position,"side":side,"remaining":0.16,
		"rounds":landed,"flight":flight,"weapon":"heavy" if shooter.kind == "armored_car" else "light"})


# Distance accuracy uses the range of whichever weapon does most of this volley's damage: a Javelin's against armor,
# the squad's rifles against infantry.
static func _volley_reach(primary: float, second: Dictionary, primary_rate: float, second_rate: float) -> float:
	return second.range if second_rate > primary_rate else primary


# One direct-fire volley: a projectile per living member, each rolled against the
# shooter's hit chance (`campaign/combat.gd`). Damage and suppression land when the
# projectile arrives. Buildings are big enough that every round hits them. `reach` is the range accuracy falls
# off over (`_volley_reach`); 0 means the shooter's primary weapon range.
func _fire(shooter: Dictionary, target: Dictionary, side: String, per_hit: float, reach := 0.0, elevation_share := 1.0, fire_primary := true, fire_secondary := false, consume_ammo := false) -> void:
	# A stale focus or cached dictionary is not a live combatant (including after reload).
	var live := _combatant(String(target.get("id","")))
	if live.is_empty() or float(live.get("hp",0.0)) <= 0.0 or float(shooter.get("hp",0.0)) <= 0.0: return
	target = live
	if float(shooter.get("trench_climb_remaining",0.0)) > 0.0 or descending(shooter) or _trench_blocks(shooter,target): return
	var alive := Combat.alive_members(shooter)
	var shots_count := alive
	if consume_ammo and ((fire_primary and shooter.has("primary_ammo")) or (fire_secondary and shooter.has("secondary_ammo"))):
		var used_p := 0
		var used_s := 0
		if fire_primary and shooter.has("primary_ammo"):
			var pkey := String(shooter.primary_ammo)
			used_p = mini(alive,maxi(0,int(shooter.get("basic_ammo",{}).get(pkey,0))))
			if used_p > 0:
				shooter.basic_ammo[pkey] = int(shooter.basic_ammo[pkey])-used_p
		if fire_secondary and shooter.has("secondary_ammo"):
			var skey := String(shooter.secondary_ammo)
			used_s = mini(alive,maxi(0,int(shooter.get("basic_ammo",{}).get(skey,0))))
			if used_s > 0:
				shooter.basic_ammo[skey] = int(shooter.basic_ammo[skey])-used_s
		shots_count = maxi(used_p,used_s)
		if shots_count <= 0: return
	if per_hit > 0.0: shooter["halt_s"] = fire_interval()+0.2 # Ground formations stop through the next volley, retaining their route.
	if String(shooter.get("focus","")) == String(target.id): _flank_stop(shooter)
	_mark_woods_fire(shooter)
	if int(shooter.get("grenades_ammo",0)) > 0 and shooter.position.distance_to(target.position)*World.METRES_PER_UNIT <= 25.0 and float(shooter.get("grenade_ready",0.0)) <= combat_clock:
		shooter.grenades_ammo -= 1
		shooter["grenade_ready"] = combat_clock+2.0
		var aim: Vector2 = target.position
		for victim: Dictionary in _units.values()+_enemies.values():
			if victim.get("aircraft",false) or victim.get("drone_role","") != "" or victim.position.distance_to(aim)*World.METRES_PER_UNIT > 5.0: continue
			_strike_damage(victim,50.0*armor_factor(armor_of(victim),0.0),shooter.id)
		shots.append({"id":shooter.id,"from":shooter.position,"to":aim,"side":side,"remaining":0.35,"impact":"drone","visual_radius":5.0})
		if shooter.hp <= 0.0 or target.hp <= 0.0: return
	per_hit *= infantry_damage_multiplier(shooter,target)
	if shooter.has("javelin_ammo") and elevation_share < 1.0: shooter.javelin_ammo = maxi(0,int(shooter.javelin_ammo)-1)
	var building: bool = _world_buildings.has(target.id) or target.get("kind","") == "bunker"
	if building:
		per_hit *= Combat.accuracy(shooter) # Every round hits, so the volley stays the sheet's damage.
	else:
		per_hit *= flank_multiplier(shooter.position,target)
	var moving: bool = target.get("destination") != null
	var cover := "" if building else cover_of(target,shooter.position)
	var strength: float = Combat.cover_strength(target,cover,shooter.position)
	var always: bool = cover in Combat.ALWAYS_USED
	var use := Combat.cover_use(target)
	var same_trench := cover == "Trench" and _same_trench(shooter,target)
	if same_trench: strength = 0.0
	var crossfire := not building and Combat.outside_vision_cone(target,shooter.position)
	var move_supp := Combat.MOVING_SUPPRESSION_MULT if (target.get("kind","") == "rifle" and moving and float(target.get("halt_s",0.0)) <= 0.0) else 1.0
	var flank_supp := Combat.FLANK_SUPPRESSION_MULT if crossfire else 1.0
	var supp_mult := move_supp*flank_supp
	var ranged := Combat.range_accuracy(shooter.position.distance_to(target.position),reach if reach > 0.0 else direct_reach(shooter,target.position))
	var weight: float = shooter.get("suppress_weight",1.0)
	Combat.add_outgoing(shooter,combat_clock,shots_count*weight)
	var flight: float = shooter.position.distance_to(target.position)*World.METRES_PER_UNIT/Combat.PROJECTILE_SPEED_M
	var landed := []
	for i in shots_count:
		var covered := strength if always or combat_rng.randf() < use else 0.0
		var base_rate := 1.0 if same_trench else 1.0-covered
		var suppress_rate := base_rate*supp_mult
		var hit := building or combat_rng.randf() < Combat.hit_chance(shooter,moving,covered,lerpf(1.0,terrain_accuracy(shooter,target),elevation_share)*ranged)
		var miss_m := 0.0 if hit else combat_rng.randf_range(0.0,Combat.MISS_SCATTER_M)
		var spread_m := combat_rng.randf_range(0.0,Combat.HIT_SPREAD_M) if hit else miss_m
		var near := not hit and miss_m <= Combat.NEAR_MISS_M
		var land: Vector2 = target.position+Vector2.from_angle(combat_rng.randf()*TAU)*spread_m/World.METRES_PER_UNIT
		rounds.append({"shooter":shooter.id,"source_position":shooter.position,"blue_credit":side == "blue","research_infantry":shooter.kind == "rifle","target":target.id,"remaining":flight,"per_hit":per_hit,
			"damage":per_hit if hit else 0.0,"suppress":weight*suppress_rate if hit or near else 0.0,"suppress_rate":suppress_rate})
		landed.append({"to":land,"hit":hit})
	_volley(shooter,target,side,landed,flight)


# Bunker occupancy (user, 2026-11-14): one infantry company standing still in a bunker
# cell occupies it (`_update_cover`). Inside it takes Bunker cover (hit chance and
# suppression received cut by Combat.COVER.Bunker), at least the bunker's medium armor,
# and +10% range. A move order leaves.
const BUNKER_ARMOR := 0.5 # Medium armor (buildings themselves have none).
const BUNKER_RANGE_SHARE := 0.1 # +10% of the occupant's range (playtest 2026-12-14; was +100 sheet units).

func in_bunker(unit: Dictionary) -> bool:
	# Match cover_of's bunker rule without calculating unrelated terrain/building
	# cover on every armor/range query. Occupancy is refreshed by _update_cover.
	if unit.get("cover","") == "Bunker":
		return true
	if not unit.get("garrison",false):
		return false
	var cell := Battlefield.cell_at(unit.position)
	return field.structures.get(cell,"") == "bunker" or field.piece_at(unit.position) == "bunker"


func armor_of(unit: Dictionary, default := 0.0) -> float:
	var armor: float = unit.get("armor",default)
	return maxf(armor,BUNKER_ARMOR) if unit.has("kind") and in_bunker(unit) else armor


func bunker_range_bonus(unit: Dictionary) -> float:
	return BUNKER_RANGE_SHARE*float(unit.get("fire_range",FIRE_RANGE.get(unit.get("kind",""),0.0)*range_scale()*ground_weapon_range_scale())) if in_bunker(unit) else 0.0


# Bunker hit points (playtest 2026-12-14): hits on an occupant also cost the bunker BUNKER_SPILL of the damage,
# an enemy bunker can be attacked directly ("bunker:x,y"), and a stopped builder beside a friendly bunker repairs it.
# A cell missing from bunker_hp is at full health.
const BUNKER_HP := 400.0
const BUNKER_SPILL := 0.25
const BUNKER_REPAIR_HP_S := 10.0
var bunker_hp := {}

static func bunker_id(cell: Vector2i) -> String:
	return "bunker:%d,%d" % [cell.x,cell.y]

func _bunker_cell(id: String) -> Variant:
	if not id.begins_with("bunker:"): return null
	var parts := id.trim_prefix("bunker:").split(",")
	if parts.size() != 2: return null
	var cell := Vector2i(int(parts[0]),int(parts[1]))
	return cell if field.structures.get(cell,"") == "bunker" else null

func _bunker_target(id: String) -> Dictionary:
	var cell: Variant = _bunker_cell(id)
	if cell == null: return {}
	return {"id":id,"position":field.structure_position(cell),"hp":float(bunker_hp.get(cell,BUNKER_HP)),"max_hp":BUNKER_HP,
		"structure":true,"kind":"bunker","armor":BUNKER_ARMOR,"side":field.structure_sides.get(cell,"blue")}

# Side `side` may attack the bunker at `cell`: built by the other side, or held by the other side's infantry.
func bunker_hostile(cell: Vector2i, side: String) -> bool:
	if field.structures.get(cell,"") != "bunker": return false
	var mine: Dictionary = _units if side == "blue" else _enemies
	var theirs: Dictionary = _enemies if side == "blue" else _units
	if mine.values().any(func(u): return in_bunker(u) and Battlefield.cell_at(u.position) == cell): return false
	return field.structure_sides.get(cell,"blue") != side or theirs.values().any(func(u): return in_bunker(u) and Battlefield.cell_at(u.position) == cell)

func damage_bunker(cell: Vector2i, amount: float) -> void:
	if field.structures.get(cell,"") != "bunker" or amount <= 0.0: return
	var hp := float(bunker_hp.get(cell,BUNKER_HP))-amount
	if hp > 0.0:
		bunker_hp[cell] = hp
		return
	bunker_hp.erase(cell)
	field.remove_structure(cell)
	hostile_buildings.erase(cell)
	works_revision += 1
	_update_cover()

func _spill_to_bunker(victim: Dictionary, amount: float) -> void:
	if victim.has("kind") and in_bunker(victim): damage_bunker(Battlefield.cell_at(victim.position),amount*BUNKER_SPILL)

func _repair_bunkers(delta: float) -> void:
	if bunker_hp.is_empty(): return
	for unit: Dictionary in _units.values()+_enemies.values():
		if not builds_works(unit) or unit.destination != null or float(unit.get("hp",0.0)) <= 0.0: continue
		var side := "red" if _enemies.has(unit.id) else "blue"
		for cell: Vector2i in bunker_hp.keys():
			if field.structure_sides.get(cell,"blue") != side or unit.position.distance_to(field.structure_position(cell)) > WORK_REACH: continue
			bunker_hp[cell] = float(bunker_hp[cell])+BUNKER_REPAIR_HP_S*delta
			if float(bunker_hp[cell]) >= BUNKER_HP: bunker_hp.erase(cell)
			break


func _has_vehicle_cover(unit: Dictionary, shooter_pos: Variant = null) -> bool:
	if unit.get("kind","") != "rifle": return false
	var own_roster := _enemies if _enemies.has(unit.get("id","")) else _units
	var reach := Combat.VEHICLE_COVER_REACH_M/World.METRES_PER_UNIT
	var threat_dir := Vector2.ZERO
	var shot_dist := INF
	if shooter_pos is Vector2 and not (shooter_pos as Vector2).is_equal_approx(unit.position):
		threat_dir = unit.position.direction_to(shooter_pos)
		shot_dist = unit.position.distance_to(shooter_pos)
	elif unit.has("suppression_direction") and (unit.suppression_direction as Vector2).length_squared() > 0.01:
		threat_dir = (unit.suppression_direction as Vector2).normalized()
	elif unit.has("threat_from") and combat_clock-float(unit.get("threat_at",-INF)) <= 6.0 and not unit.position.is_equal_approx(unit.threat_from):
		threat_dir = unit.position.direction_to(unit.threat_from)
	for veh: Dictionary in own_roster.values():
		if veh.id == unit.get("id","") or not is_armored_cover_vehicle(veh): continue
		var d: float = unit.position.distance_to(veh.position)
		if d <= 0.05 or d > reach or d >= shot_dist: continue
		var to_veh: Vector2 = unit.position.direction_to(veh.position)
		if threat_dir != Vector2.ZERO:
			if to_veh.dot(threat_dir) >= 0.35: return true
		else:
			var v_watch: Vector2 = veh.get("watch_direction",Vector2.LEFT)
			if v_watch.length_squared() > 0.01 and to_veh.dot(v_watch.normalized()) >= 0.25: return true
	return false

# The cover a formation gets from where it stands, by name (Combat.COVER), or "".
func cover_of(unit: Dictionary, shooter_pos: Variant = null) -> String:
	if float(unit.get("trench_climb_remaining",0.0)) > 0.0 or descending(unit): return ""
	var cell := Battlefield.cell_at(unit.position)
	var structure: String = field.structures.get(cell,"")
	var piece: String = field.piece_at(unit.position)
	if structure != "bunker": structure = piece
	if unit.get("cover","") == "Bunker" or (unit.get("garrison",false) and structure == "bunker"):
		return "Bunker"
	var crossfire := shooter_pos is Vector2 and Combat.outside_vision_cone(unit,shooter_pos)
	var best := ""
	var candidates: Array[String] = []
	# The piece, not the coarse cell: a trench piece inside a bunker's cell (an outpost's trench ends) is still trench.
	if piece == "trench" and in_trench(unit):
		candidates.append("Trench")
	if unit.get("dug_in",false):
		candidates.append("Dug in")
	if not crossfire:
		var piece_key := Battlefield.fine_key(unit.position)
		for offset: Vector2i in [Vector2i.ZERO,Vector2i.LEFT,Vector2i.RIGHT,Vector2i.UP,Vector2i.DOWN]:
			if field.structures.get(piece_key+offset,"") == "wall":
				candidates.append("Wall")
				break
	var ground := _terrain(unit.position)
	if _high_ground(unit.position,ground):
		candidates.append("Mountain" if ground == "Mountain" else "Hills")
	if ground == "Woods" and unit.get("kind","") == "rifle" and _woods_settled(unit):
		candidates.append(ground)
	for building: Dictionary in route_buildings().values():
		var rect := _footprint(building)
		var nearest := Vector2(clampf(unit.position.x,rect.position.x,rect.end.x),clampf(unit.position.y,rect.position.y,rect.end.y))
		if nearest.distance_to(unit.position) <= Combat.BUILDING_COVER_REACH:
			candidates.append("Building")
			break
	if not crossfire and _has_vehicle_cover(unit,shooter_pos):
		candidates.append("Vehicle")
	if is_prone(unit):
		candidates.append("Prone")
	for name: String in candidates:
		if best == "" or Combat.COVER[name] > Combat.COVER[best]:
			best = name
	return best


func _woods_settled(unit: Dictionary) -> bool:
	return unit.get("destination") == null and unit.has("still_since") 		and combat_clock-float(unit.still_since) >= Combat.WOODS_SETTLE_SECONDS[Combat.unit_level(unit)-1]-0.001


# How long each infantry formation has stood still (`still_since`, cleared by moving), for woods cover.
func _mark_stationary() -> void:
	for roster: Dictionary in [_units,_enemies,_neutrals]:
		for unit: Dictionary in roster.values():
			if unit.get("kind","") != "rifle": continue
			if unit.get("destination") != null:
				unit.erase("still_since")
			elif not unit.has("still_since") or unit.position.distance_to(unit.still_at) > Combat.SETTLE_DRIFT:
				unit["still_since"] = combat_clock
				unit["still_at"] = unit.position


func _footprint(building: Dictionary) -> Rect2:
	if building.get("kind","") == "rail_station":
		return Rail.station_rect(building.position,building.get("axis",Vector2i.DOWN))
	var half := ProductionData.footprint_m(building.get("kind",""),building.get("axis",Vector2i.DOWN))*0.5/World.METRES_PER_UNIT
	return Rect2(building.position-half,half*2.0)


# Buildings are hard blockers to sight and fire (theatre). A building that either
# end stands on, or that is itself the subject, does not block.
func _building_blocks(from: Vector2, to: Vector2, subject := "", observer := "") -> bool:
	if not theatre:
		return false
	# A footprint clear of the segment's bounding box can neither hold an end nor cross the segment.
	var yard: String = rail.trains[subject].get("station_id","") if rail.trains.has(subject) else ""
	if _pass_footprints_ready:
		return _combat_kernel.Blocked(from,to,_pass_footprints.get(subject,-1),_pass_footprints.get(observer,-1),_pass_footprints.get(yard,-1))
	var span := Rect2(from,Vector2.ZERO).expand(to).grow(0.01)
	for id: String in route_buildings():
		if id == subject or id == observer or id == yard:
			continue
		var rect := _footprint(route_buildings()[id])
		if rect.intersects(span,true) and _rect_blocks(rect,from,to):
			return true
	return false


func _rect_blocks(rect: Rect2, from: Vector2, to: Vector2) -> bool:
	if rect.has_point(from) or rect.has_point(to):
		return false
	var corners := [rect.position,Vector2(rect.end.x,rect.position.y),rect.end,Vector2(rect.position.x,rect.end.y)]
	for i in 4:
		if Geometry2D.segment_intersects_segment(from,to,corners[i],corners[(i+1)%4]) != null:
			return true
	return false


# Building footprints for one synchronous pass (combat targeting, an observation refresh), during which
# no building is placed, moved or removed. Never kept across passes; outside one they are computed fresh.
var _pass_footprints := {} # Building id -> its footprint's index in the kernel (CombatKernel.Blocked).
var _pass_footprints_ready := false

func _begin_pass_footprints() -> void:
	_pass_footprints.clear()
	var pairs := PackedVector2Array()
	for id: String in route_buildings():
		var rect := _footprint(route_buildings()[id])
		_pass_footprints[id] = _pass_footprints.size()
		pairs.append(rect.position)
		pairs.append(rect.size)
	_combat_kernel.SetFootprints(pairs)
	_pass_footprints_ready = true


func _end_pass_footprints() -> void:
	_pass_footprints_ready = false
	_pass_footprints.clear()


func _combatant(id: String) -> Dictionary:
	if _enemies.has(id):
		return _enemies[id]
	if _units.has(id):
		return _units[id]
	if _neutrals.has(id):
		return _neutrals[id]
	if _world_buildings.has(id):
		return _world_buildings[id]
	if rail.sections.has(id) and rail.sections[id].state == "operational" and rail.sections[id].station_id == "":
		var sec: Dictionary = rail.sections[id]
		return {"id":id,"position":Rail.section_center(sec),"hp":sec.hp,"max_hp":sec.max_hp,"structure":true,"kind":"rail_track","armor":0.0}
	if id.begins_with("bunker:"):
		return _bunker_target(id)
	if rail.trains.has(id):
		var tr: Dictionary = rail.trains[id]
		return {"id":id,"position":tr.position,"hp":tr.hp,"max_hp":tr.max_hp,"kind":"armored_car","armor":0.5,"train":true,"side":tr.side}
	return {}

# Either faction's recruited formations earn XP for opposing casualties.
# The player's global kill count remains blue-only, including posthumous hits.
# Attack UAVs pass their operator id before the expendable drone is removed.
func _award_kill_xp(victim: Dictionary, source: String, blue_credit := false) -> void:
	if victim.hp > 0.0 or victim.get("kill_credited",false):
		return
	var killer: Dictionary = {}
	if _enemies.has(victim.id) and (_units.has(source) or blue_credit):
		killer = _units.get(source,{})
		player_kills += 1
	elif (_units.has(victim.id) or _world_buildings.has(victim.id)) and _enemies.has(source):
		killer = _enemies[source]
	else:
		return # Friendly fire and neutral casualties grant neither XP nor player kills.
	victim["kill_credited"] = true
	if _enemies.has(victim.id): _credit_commanders(source)
	if Combat.has_level(killer) and float(killer.get("hp",0.0)) > 0.0:
		killer.xp = float(killer.xp)+Combat.KILL_XP[target_class(victim)]


const SPOT_HZ := 20.0

func _track_observations() -> void:
	for id: String in _visible.keys():
		var subject: Dictionary = _enemies.get(id,_neutrals.get(id,{}))
		if subject.is_empty():
			_visible.erase(id)
			continue
		_visible[id].position = subject.position
		_visible[id].hp = subject.hp
		if _enemies.has(id) and _remembered.has(id): _remembered[id].position = subject.position
	for id: String in _visible_buildings.keys():
		var building: Dictionary = _world_buildings.get(id,{})
		if float(building.get("hp",0.0)) <= 0.0: _visible_buildings.erase(id)
		else: _visible_buildings[id].hp = building.hp

# Fire landing on a unit also pins friendly units sharing its ground (user, 2026-12-13).
func _suppress_neighbours(victim: Dictionary, flying: Dictionary, from: Vector2) -> void:
	if float(flying.suppress) <= 0.0: return
	var roster: Dictionary = _enemies if _enemies.has(victim.id) else (_units if _units.has(victim.id) else (_neutrals if _neutrals.has(victim.id) else {}))
	var reach2 := Combat.SAME_SPACE_RADIUS*Combat.SAME_SPACE_RADIUS
	for other: Dictionary in roster.values():
		if other.id == victim.id or other.id == flying.shooter or float(other.get("hp",0.0)) <= 0.0: continue
		if other.position.distance_squared_to(victim.position) <= reach2:
			Combat.add_event(other,combat_clock,float(flying.suppress)*Combat.SAME_SPACE_SHARE,float(flying.get("suppress_rate",1.0)),String(flying.shooter),from)

func _theatre_combat(delta: float) -> void:
	_step_electronic_warfare(delta)
	AntiAir.step(delta,self)
	for i in range(shots.size()-1,-1,-1):
		shots[i].remaining -= delta
		if shots[i].remaining <= 0:
			shots.remove_at(i)
	combat_clock += delta
	var damage := {}
	var credit := {} # victim id -> last damaging attacker this tick (direct fire or HE)
	var blue_credit := {} # Provenance survives the shooter; global kills do not require surviving XP recipients.
	for i in range(rounds.size()-1,-1,-1):
		var flying: Dictionary = rounds[i]
		flying.remaining -= delta
		if flying.remaining > 0.0:
			continue
		rounds.remove_at(i)
		if flying.has("shell"):
			_land_shell(flying,damage,credit,blue_credit)
			continue
		var victim := _combatant(flying.target)
		if victim.is_empty():
			continue
		if flying.damage > 0.0:
			credit_research_damage(victim,minf(float(flying.damage),maxf(0.0,float(victim.hp)-float(damage.get(flying.target,0.0)))),flying.shooter,"blue" if flying.get("blue_credit",false) else "red",flying.get("research_infantry",false))
			_hit(damage,flying.target,flying.damage)
			credit[flying.target] = flying.shooter
			blue_credit[flying.target] = flying.get("blue_credit",_units.has(flying.shooter))
		var gunner := _combatant(flying.shooter)
		if not gunner.is_empty(): # Hit or near miss: an unengaged formation turns toward the fire.
			victim["threat_from"] = gunner.position
			victim["threat_at"] = combat_clock
		var was_unsuppressed := float(victim.get("suppression",0.0)) <= 0.001
		Combat.add_event(victim,combat_clock,flying.suppress,float(flying.get("suppress_rate",1.0)),String(flying.shooter),flying.get("source_position",gunner.get("position",victim.position)))
		_suppress_neighbours(victim,flying,flying.get("source_position",gunner.get("position",victim.position)))
		if was_unsuppressed and (float(flying.suppress) > 0.0 or float(flying.damage) > 0.0) and can_go_prone(victim) \
				and not victim.get("unarmed",false) and victim.get("destination") == null and not victim.get("prone",false) \
				and float(victim.get("prone_down_s",0.0)) <= 0.0 and float(victim.get("prone_up_s",0.0)) <= 0.0 \
				and victim.has("still_since") and combat_clock-float(victim.still_since) >= Combat.AUTO_PRONE_IDLE_SECONDS \
				and combat_clock-float(victim.get("last_order_clock",-INF)) >= Combat.AUTO_PRONE_IDLE_SECONDS \
				and cover_of(victim) == "":
			set_unit_prone(victim,true)
	for roster: Dictionary in [_units,_enemies,_neutrals]:
		for unit: Dictionary in roster.values():
			Combat.step_suppression(unit,combat_clock,delta,fire_interval()*1.25)
	var blue_targets := _enemies
	for tid: String in rail.trains:
		if String(rail.trains[tid].get("side","blue")) == "red":
			if is_same(blue_targets,_enemies):
				blue_targets = _enemies.duplicate()
			blue_targets[tid] = _combatant(tid)
	if _enemies.is_empty() and _neutrals.is_empty() and _world_buildings.is_empty() and damage.is_empty() and is_same(blue_targets,_enemies) \
			and not _units.values().any(func(u): return String(u.get("focus","")).begins_with("bunker:")):
		return
	var red_targets := _units.duplicate()
	for id: String in _neutrals:
		if _in_bounds(_neutrals[id].position):
			red_targets[id] = _neutrals[id]
	for id: String in _world_buildings:
		if _world_buildings[id].get("side","blue") == "blue":
			red_targets[id] = _world_buildings[id]
	for tid: String in rail.trains:
		if String(rail.trains[tid].get("side","blue")) == "blue":
			red_targets[tid] = _combatant(tid)
	_begin_pass_footprints()
	_use_target_grid(red_targets)
	for enemy: Dictionary in _enemies.values():
		if enemy.hp <= 0.0: continue # Killed earlier in this pass (a grenade); still in the snapshot.
		_step_mine(enemy,"red",damage,blue_credit)
		enemy.reload = maxf(0.0,enemy.reload-delta)
		if burns_fuel(enemy) and not _moves_before_combat(enemy):
			_burn_fuel(enemy,delta*_fuel_rate(enemy,enemy.destination != null),true)
		if enemy.kind == "delivery_truck":
			continue # Diplomacy drives red trucks.
		if enemy.has("artillery"):
			# Red artillery (enemy commander): the player's rules, on what red sees now.
			if enemy.has("fire_mission"):
				_advance_fire_mission(enemy,damage,credit,blue_credit)
			elif artillery_ready(enemy) and enemy.reload <= 0.000001 and not enemy.get("disengage",false):
				var aim := _red_artillery_target(enemy)
				if not aim.is_empty():
					_he_salvo(enemy, aim.position, damage, credit, blue_credit, aim.get("destination") != null)
			continue
		# A commander's scout or withdraw order: keep moving and hold fire.
		# Red sheet formations (enemy commander) use their own range; unarmed ones and red
		# buildings do not fire.
		var holds_fire: bool = enemy.get("disengage",false) or enemy.get("unarmed",false) or _march_holds_fire(enemy) or out_of_ammo(enemy)
		if enemy.has("suppress_at") and not holds_fire:
			if enemy.reload <= 0.000001 and enemy.destination == null and _has_primary_ammo(enemy) and enemy.position.distance_to(enemy.suppress_at) <= direct_reach(enemy,enemy.suppress_at):
				_fire_area(enemy,enemy.suppress_at)
			continue
		var can_primary := _has_primary_ammo(enemy)
		var has_second: bool = not enemy.get("secondary",{}).is_empty() and (not enemy.has("javelin_ammo") or int(enemy.javelin_ammo) > 0) and (not enemy.has("secondary_ammo") or int(enemy.get("basic_ammo",{}).get(enemy.secondary_ammo,0)) > 0)
		var reach: float = ENEMY_REACH*range_scale()*ground_weapon_range_scale() if can_primary else 0.0
		if enemy.has("dps"):
			reach = maxf(direct_reach(enemy) if can_primary else 0.0,float(enemy.get("secondary",{}).get("range",0.0)) if has_second else 0.0)
		var skip_target: bool = holds_fire or reach <= 0.0 or (enemy.reload > 0.000001 and _moves_before_combat(enemy) and not enemy.get("pursues_reports",false))
		var target := {}
		if not skip_target:
			if _allows_auto_fire(enemy):
				target = _nearest(enemy,red_targets,reach)
			else:
				target = _focus(enemy)
				if not target.is_empty() and not _can_engage(enemy,target,reach): target = {}
		if target.is_empty():
			if enemy.get("garrison",false):
				continue
			if enemy.get("pursues_reports",false) and enemy.drone_active:
				for candidate: Dictionary in _units.values():
					if candidate.kind != "large_drone" and _can_see(enemy,candidate):
						_assign_route(enemy,candidate.position)
						break
			if not _moves_before_combat(enemy):
				_advance(enemy, delta)
				_drop_red_grid() # The red shortlist holds copied positions.
			if enemy.get("pursues_reports",false) and enemy.destination == null and enemy.position.distance_to(RAID_GOAL) > 1.0:
				_assign_route(enemy,RAID_GOAL)
		elif enemy.reload <= 0.000001 and enemy.has("dps"):
			# A sheet formation fires like a player formation of the same type.
			var distance: float = enemy.position.distance_to(target.position)
			var second := ground_secondary(enemy,target.position)
			var primary := direct_reach(enemy,target.position)
			var rate: float = enemy.dps*type_factor(enemy.get("targets",[]),target) if can_primary and distance <= primary else 0.0
			rate *= armor_factor(armor_of(target,1.0 if target.kind == "armored_car" and not target.has("armor") else 0.0),enemy.get("armor_pen",0.0))
			var first_rate := rate
			var extra_rate := 0.0
			if not second.is_empty() and distance <= second.range:
				extra_rate = second.dps*type_factor(second.targets,target)*armor_factor(
					armor_of(target,1.0 if target.kind == "armored_car" and not target.has("armor") else 0.0),
					second.get("armor_pen",enemy.get("armor_pen",0.0)))
				rate += extra_rate
			if rate > 0.0:
				_fire(enemy, target, "red", Combat.damage_per_hit(enemy, rate, FIRE_INTERVAL),
					_volley_reach(primary,second,first_rate,extra_rate),first_rate/rate if enemy.get("javelin",false) else 1.0,first_rate > 0.0,extra_rate > 0.0,true)
		elif enemy.reload <= 0.000001 and can_primary:
			# Enemy rifles have no armor penetration. Imported armored cars keep their old immunity.
			var multiplier: float = armor_factor(armor_of(target,1.0 if target.kind == "armored_car" else 0.0),enemy.get("armor_pen",0.0)) * type_factor(ENEMY_TARGETS,target) * enemy.get("damage_scale",1.0)
			if target.kind == "technical" and target.engineer and not target.has("armor"): # Old imported engineer technicals only; sheet units use their armor.
				multiplier = 0.5
			# Bunkers and dug-in positions now act through cover (Combat.COVER) on each round.
			if multiplier > 0.0: # Immune targets draw no fire (the minefield check below still runs).
				_fire(enemy, target, "red", Combat.damage_per_hit(enemy, ENEMY_DAMAGE * multiplier * ground_weapon_damage_scale(), FIRE_INTERVAL), reach, 1.0, true, false, true)
	_clear_target_grids()
	_use_target_grid(blue_targets) # Red formations have finished moving for this pass.
	for unit: Dictionary in _units.values():
		if unit.hp <= 0.0: continue # Killed earlier in this pass (a grenade); still in the snapshot.
		_step_mine(unit,"blue",damage,blue_credit)
		if unit.special_forces and not unit.spotted:
			continue
		if not FIRE_RANGE.has(unit.kind) or unit.reload > 0.000001 or unit.get("unarmed",false) or unit.get("disengage",false) or _march_holds_fire(unit) or out_of_ammo(unit):
			continue
		var primary := direct_reach(unit)
		if unit.has("suppress_at"):
			if unit.destination == null and _has_primary_ammo(unit) and unit.position.distance_to(unit.suppress_at) <= direct_reach(unit,unit.suppress_at):
				_fire_area(unit,unit.suppress_at)
			continue
		var can_primary := _has_primary_ammo(unit)
		var second: Dictionary = unit.get("secondary",{})
		var has_second := not second.is_empty() and (not unit.has("javelin_ammo") or int(unit.javelin_ammo) > 0) and (not unit.has("secondary_ammo") or int(unit.get("basic_ammo",{}).get(unit.secondary_ammo,0)) > 0)
		var sec_reach := float(second.get("range",0.0)) * ((1.0 + Combat.ELEVATION_RANGE) if elevation_weapon(unit) and not unit.get("javelin",false) else 1.0) if has_second else 0.0
		var reach := maxf(primary if can_primary else 0.0, sec_reach)
		if reach <= 0.0:
			continue
		var target := _focus(unit)
		if target.is_empty() or not _can_engage(unit, target, reach):
			target = _nearest(unit,blue_targets,reach) if _allows_auto_fire(unit) else {}
		if target.is_empty():
			continue
		primary = direct_reach(unit,target.position)
		second = ground_secondary(unit,target.position)
		var rate: float = FIRE_DAMAGE[unit.kind]*ground_weapon_damage_scale() if can_primary else 0.0
		var ranged := primary
		var elevation_share := 1.0
		var fire_primary := can_primary
		var fire_secondary := false
		if unit.has("dps"):
			var distance: float = unit.position.distance_to(target.position)
			var first_rate: float = (unit.dps * type_factor(unit.get("targets",[]),target) if can_primary and distance <= primary else 0.0)
			first_rate *= armor_factor(armor_of(target),unit.get("armor_pen",0.0))
			rate = first_rate
			fire_primary = first_rate > 0.0
			if not second.is_empty() and distance <= second.range:
				var extra: float = second.dps*type_factor(second.targets,target)*armor_factor(
					armor_of(target),second.get("armor_pen",unit.get("armor_pen",0.0)))
				if extra > 0.0:
					fire_secondary = true
					ranged = _volley_reach(primary,second,first_rate,extra)
					elevation_share = first_rate/maxf(first_rate+extra,0.000001) if unit.get("javelin",false) else 1.0
					rate += extra
		if rate <= 0.0:
			continue
		# Casualties thin the volley: one round per living member. A garrison bunker is cover.
		_fire(unit, target, "blue", Combat.damage_per_hit(unit, rate, FIRE_INTERVAL), ranged, elevation_share, fire_primary, fire_secondary, true)
	for unit: Dictionary in _units.values():
		if unit.has("artillery") and unit.has("fire_mission"):
			_advance_fire_mission(unit,damage,credit,blue_credit)
		elif artillery_ready(unit) and unit.reload <= 0.000001 and not unit.get("disengage",false):
			var aim := _artillery_target(unit)
			if not aim.is_empty():
				_he_salvo(unit, aim.position, damage, credit, blue_credit, aim.get("destination") != null)
	_clear_target_grids()
	_end_pass_footprints()
	for id: String in damage:
		if rail.sections.has(id):
			rail.damage_section(id,float(damage[id]))
			continue
		if rail.trains.has(id):
			rail.damage_train(id,float(damage[id]))
			continue
		var cell: Variant = _bunker_cell(id)
		if cell != null:
			damage_bunker(cell,float(damage[id]))
			continue
		var victim := _combatant(id)
		if victim.is_empty():
			continue
		victim["under_fire_until"] = combat_clock+Combat.ACTIVE_SHOOTER_SECONDS
		victim.hp = maxf(0, victim.hp - float(damage[id]))
		_spill_to_bunker(victim,float(damage[id]))
		if victim.hp <= 0.0:
			_award_kill_xp(victim,credit.get(id,""),blue_credit.get(id,false))
			if _world_buildings.has(id):
				_remove_world_building(id)
			elif _enemies.has(id):
				if _observed(victim):
					_remembered.erase(id)
				_remove_enemy_unit(id)
				_remove_controlled_building(id)
			elif _units.has(id):
				_remove_unit(id)
			else:
				_neutrals.erase(id)
	if raiding:
		var raiders := _enemies.values().filter(func(e): return e.get("raider",false))
		var breached := raiders.any(func(e): return e.position.distance_to(RAID_GOAL) <= 1.0)
		if breached or raiders.is_empty():
			raiding = false
			raid_status = "Outpost breached" if breached else "Raid repelled"
			for raider: Dictionary in raiders:
				_remove_enemy_unit(raider.id)
				_remembered.erase(raider.id)
	_turn_formations(delta)
	# New contacts are found SPOT_HZ times a second; known ones are tracked every tick.
	if int(combat_clock*SPOT_HZ) != int((combat_clock-delta)*SPOT_HZ): _update_observations()
	else: _track_observations()


const AMMO_RELOAD_REACH := 100.0
const AMMO_CACHE_CAPTURE_REACH := 25.0
const AMMO_CACHE_CAPTURE_SECONDS := 5.0
const FIELD_SPARE_RELOAD_SECONDS := 3.0

func _is_vehicle_for_spare_ammo(unit: Dictionary) -> bool:
	return String(unit.get("kind","")) in ["technical","armored_car"] \
		and not unit.get("basic_ammo_max",{}).is_empty() \
		and not String(unit.get("variant","")).begins_with("mortar_")

func configure_basic_ammo(unit: Dictionary, side := "blue") -> void:
	unit.erase("primary_ammo")
	unit.erase("secondary_ammo")
	var is_s300: bool = bool(unit.get("anti_air",false)) or String(unit.get("variant","")) == "s300"
	var has_gun_weapon := false
	if unit.get("aircraft",false):
		for w: Dictionary in unit.get("weapons",[]):
			if String(w.get("kind","")) == "gun":
				has_gun_weapon = true
				break
	if bool(unit.get("structure",false)) or String(unit.get("drone_role","")) != "" or bool(unit.get("has_drone",false)) \
			or (bool(unit.get("unarmed",false)) and not is_s300 and not has_gun_weapon):
		unit["basic_ammo"] = {}
		unit["basic_ammo_max"] = {}
		unit["spare_reloads"] = 0
		unit["ammo_reloading"] = false
		unit["ammo_reload_done"] = 0.0
		return
	var ammo_max := {}
	if unit.get("aircraft",false):
		for weapon: Dictionary in unit.get("weapons",[]):
			if String(weapon.get("kind","")) == "gun":
				var rate := float(weapon.rate) if weapon.has("rate") else (1.0/maxf(0.001,float(weapon.get("interval",0.8))))
				ammo_max["ammo_bullets"] = int(ammo_max.get("ammo_bullets",0))+maxi(1,roundi(120.0*rate))
		unit["auto_resupply"] = unit.get("variant","") == "apache"
	elif is_s300:
		ammo_max["ammo_rockets"] = maxi(1,roundi(120.0*0.25)*maxi(1,int(unit.get("members",4))))
		unit["auto_resupply"] = true
	elif unit.has("artillery") or String(unit.get("kind","")) in BATTERIES:
		if String(unit.get("variant","")).begins_with("mortar_"):
			var reload_sec := maxf(0.1,float(unit.artillery.get("reload",6.0)))
			ammo_max["ammo_shells"] = maxi(1,roundi(120.0/reload_sec))
		elif unit.has("artillery"):
			var reload_sec := maxf(0.1,float(unit.artillery.get("reload",5.0)))
			ammo_max["ammo_shells"] = maxi(1,roundi(120.0/reload_sec)*maxi(1,int(unit.get("members",4))))
		else:
			ammo_max["ammo_shells"] = 20
		unit["auto_resupply"] = true
	elif String(unit.get("kind","")) in ["rifle","technical","armored_car"] and not bool(unit.get("unarmed",false)):
		var volleys := maxi(1,roundi(120.0/maxf(0.1,fire_interval())))
		var members := maxi(1,int(unit.get("members",Combat.MEMBERS.get(String(unit.get("kind","rifle")),1))))
		var primary_key := "ammo_rockets" if (bool(unit.get("anti_armor",false)) or (String(unit.get("kind","")) == "armored_car" and String(unit.get("variant","")) != "apc")) else "ammo_bullets"
		unit["primary_ammo"] = primary_key
		ammo_max[primary_key] = volleys*members
		if unit.has("secondary") and not bool(unit.get("javelin",false)):
			unit["secondary_ammo"] = "ammo_bullets"
			ammo_max["ammo_bullets"] = int(ammo_max.get("ammo_bullets",0))+volleys*members
		unit["auto_resupply"] = true
	unit["basic_ammo_max"] = ammo_max
	unit["basic_ammo"] = ammo_max.duplicate()
	unit["spare_reloads"] = 1 if (_is_vehicle_for_spare_ammo(unit) and research.get(side,research.blue).has("vehicle_ammo_cache")) else 0
	unit["ammo_reloading"] = false
	unit["ammo_reload_done"] = 0.0

func _has_primary_ammo(unit: Dictionary) -> bool:
	return not unit.has("primary_ammo") or int(unit.get("basic_ammo",{}).get(unit.primary_ammo,0)) > 0

func has_basic_ammo(unit: Dictionary) -> bool:
	return not unit.get("basic_ammo_max",{}).is_empty()

func out_of_ammo(unit: Dictionary) -> bool:
	if not has_basic_ammo(unit):
		return false
	var cur: Dictionary = unit.get("basic_ammo",{})
	for good: String in unit.basic_ammo_max:
		if int(cur.get(good,0)) > 0:
			return false
	return true

func low_ammo(unit: Dictionary) -> bool:
	if not has_basic_ammo(unit):
		return false
	var ratio := float(ProductionData.SETTINGS.get("ammo_low_ratio",0.2))
	var max_dict: Dictionary = unit.basic_ammo_max
	var cur: Dictionary = unit.get("basic_ammo",{})
	for good: String in max_dict:
		if float(cur.get(good,0)) <= float(max_dict[good])*ratio:
			return true
	return false

func ammo_summary(unit: Dictionary) -> String:
	if not has_basic_ammo(unit):
		return ""
	var max_dict: Dictionary = unit.basic_ammo_max
	var cur_dict: Dictionary = unit.get("basic_ammo",{})
	var parts: Array[String] = []
	for good: String in ProductionData.AMMO_GOODS:
		if max_dict.has(good):
			parts.append("%s %d/%d" % [ProductionData.AMMO_NAMES[good],int(cur_dict.get(good,0)),int(max_dict[good])])
	var text := " · ".join(parts)
	var spare := int(unit.get("spare_reloads",0))
	if spare > 0:
		text += " (+%d spare)" % spare
	if bool(unit.get("ammo_reloading",false)):
		text += " [RELOADING]"
	elif out_of_ammo(unit):
		text += " [OUT]"
	elif low_ammo(unit):
		text += " [LOW]"
	return text

func set_auto_resupply(id: String, enabled: bool) -> String:
	var unit: Dictionary = controlled_units().get(id,{})
	if unit.is_empty():
		return "No unit selected"
	unit["auto_resupply"] = enabled
	if not enabled:
		unit.erase("ammo_resupply_target")
		unit.erase("ammo_return_pos")
		unit.erase("ammo_redeploy")
	return ""

func _unit_maker_kind(unit: Dictionary) -> String:
	var variant := String(unit.get("variant",""))
	if variant != "" and ProductionData.PRODUCTS.has(variant):
		return String(ProductionData.PRODUCTS[variant].get("building",""))
	var kind := String(unit.get("kind",""))
	if kind in ["rifle","mortar"]:
		return "barracks"
	if kind in ["technical","armored_car"]:
		return "vehicle_factory"
	if kind in ["105mm","M777"]:
		return "artillery_factory"
	return ""

func _side_buildings(side: String) -> Array:
	var seen := {}
	var out: Array = []
	for b: Dictionary in route_buildings(side).values():
		if b.get("side","blue") == side and not seen.has(b.id):
			seen[b.id] = true
			out.append(b)
	if side == "red":
		for b: Dictionary in _enemies.values():
			if b.get("structure",false) and b.get("side","red") == side and not seen.has(b.id):
				seen[b.id] = true
				out.append(b)
	return out

func _valid_reload_building(unit: Dictionary, b: Dictionary, side: String) -> bool:
	if b.is_empty() or b.get("side","blue") != side or float(b.get("hp",0.0)) <= 0.0 or float(b.get("build_remaining",0.0)) > 0.000001:
		return false
	if not Production.is_unstaffed(b) and int(b.get("workers",20)) <= 0:
		return false
	var kind := String(b.get("kind",""))
	var maker := _unit_maker_kind(unit)
	var is_airstrip := kind == "airstrip" and String(unit.get("variant","")) in ["f18","c130"]
	return kind == "ammo_cache" or kind == "logistics_center" or (maker != "" and kind == maker) or is_airstrip

func _available_reload_ammo(building: Dictionary, unit: Dictionary, side: String, good: String) -> int:
	if building.has("local_freight"):
		return int(building.local_freight.get(good,0))
	var total := maxi(0,Hauling.stored(building,good))
	if String(building.get("kind","")) != "ammo_cache":
		var bank = _bank(unit,side == "red")
		if bank != null:
			total += maxi(0,int(bank.stockpiles.get(good,0)))
	return total

func _take_reload_ammo(building: Dictionary, unit: Dictionary, side: String, good: String, wanted: int) -> int:
	if wanted <= 0:
		return 0
	if building.has("local_freight"):
		var available := int(building.local_freight.get(good,0))
		var taken := mini(wanted,available)
		if taken > 0:
			building.local_freight[good] = available-taken
		return taken
	var from_local := mini(wanted,maxi(0,Hauling.stored(building,good)))
	if from_local > 0:
		Hauling.add_store(building,good,-from_local)
	var rem := wanted-from_local
	if rem > 0 and String(building.get("kind","")) != "ammo_cache":
		var bank = _bank(unit,side == "red")
		if bank != null:
			var from_bank := mini(rem,maxi(0,int(bank.stockpiles.get(good,0))))
			if from_bank > 0 and bank.spend_stockpile({good:from_bank}):
				return from_local+from_bank
	return from_local

func _find_reload_depot(unit: Dictionary, side: String, max_dist := INF, need_spare := false) -> Dictionary:
	var max_dict: Dictionary = unit.get("basic_ammo_max",{})
	var cur_dict: Dictionary = unit.get("basic_ammo",{})
	var best := {}
	var best_d := max_dist
	for b: Dictionary in _side_buildings(side):
		if not _valid_reload_building(unit,b,side):
			continue
		var d: float = unit.position.distance_to(b.position)
		if d > best_d:
			continue
		var usable := false
		if need_spare:
			usable = true
			for good: String in max_dict:
				if _available_reload_ammo(b,unit,side,good) < int(max_dict[good]):
					usable = false
					break
		else:
			for good: String in max_dict:
				if int(cur_dict.get(good,0)) < int(max_dict[good]) and _available_reload_ammo(b,unit,side,good) > 0:
					usable = true
					break
		if usable:
			best_d = d
			best = b
	return best

func _route_to_reach(unit: Dictionary, target: Vector2, reach: float) -> bool:
	var move_kind := String(unit.get("move_kind",unit.kind))
	if _passable(target,move_kind) and _assign_route(unit,target):
		return true
	var from: Vector2 = unit.position
	var points: Array[Vector2] = []
	for k in 16:
		var cand: Vector2 = target+Vector2.from_angle(TAU*k/16.0)*reach
		if _in_bounds(cand) and _passable(cand,move_kind):
			points.append(cand)
	points.sort_custom(func(a,b): return a.distance_squared_to(from) < b.distance_squared_to(from))
	for cand: Vector2 in points:
		if _assign_route(unit,cand):
			return true
	return false

func _clear_reload_fracs(unit: Dictionary) -> void:
	for good: String in ProductionData.AMMO_GOODS:
		unit.erase("ammo_reload_frac_"+good)
	unit.erase("spare_reload_timer")

func _depot_can_reload(unit: Dictionary, depot: Dictionary, side: String) -> bool:
	for good: String in unit.basic_ammo_max:
		if int(unit.basic_ammo.get(good,0)) < int(unit.basic_ammo_max[good]) and _available_reload_ammo(depot,unit,side,good) > 0:
			return true
	return false

func _begin_ground_resupply(unit: Dictionary, depot: Dictionary, return_after := true) -> bool:
	var origin: Vector2 = unit.position
	if origin.distance_to(depot.position) <= AMMO_RELOAD_REACH:
		unit.destination = null
		unit.route = PackedVector2Array()
	elif not _route_to_reach(unit,depot.position,AMMO_RELOAD_REACH*0.7):
		return false
	unit.erase("focus")
	unit.erase("fire_mission")
	unit.erase("suppress_at")
	unit.erase("attack_move")
	unit.erase("halt_s")
	unit.erase("ammo_redeploy")
	unit.erase("ammo_return_pos")
	if return_after:
		unit["ammo_return_pos"] = origin
		if float(unit.get("gun_deployment",0.0)) > 0.0 and unit.destination != null:
			unit["ammo_redeploy"] = true
	unit["ammo_resupply_target"] = depot.id
	return true

func resupply_from_cache(id: String, cache: Dictionary) -> bool:
	var unit: Dictionary = controlled_units().get(id,{})
	return has_basic_ammo(unit) and not is_air(unit) and not descending(unit) \
		and _valid_reload_building(unit,cache,controlled_side) and _depot_can_reload(unit,cache,controlled_side) \
		and _begin_ground_resupply(unit,cache,false)

func _step_air_auto_resupply(unit: Dictionary, side: String) -> void:
	var target := String(unit.get("ammo_resupply_target",""))
	if target != "":
		var depot: Dictionary = _own_buildings(unit).get(target,{})
		if _usable_factory(depot):
			if unit.has("returning"): return
			if unit.get("landed",false) and unit.position.distance_to(unit_pad(unit,depot)) <= LAND_REACH+0.5:
				var rearm_seconds := float(ProductionData.SETTINGS.get("aircraft_rearm_seconds",AIR_REARM_SECONDS))
				if float(unit.rearm) < rearm_seconds or _depot_can_reload(unit,depot,side): return
				_assign_route(unit,unit.ammo_return_pos)
		unit.erase("ammo_resupply_target")
		unit.erase("ammo_return_pos")
		return
	if not unit.get("auto_resupply",false) or unit.get("landed",false) or unit.has("returning") or unit.has("boarding") or unit.has("paradrop"):
		return
	var special_empty: bool = unit.ammo_max.keys().any(func(good): return int(unit.ammo_max[good]) > 0 and int(unit.ammo.get(good,0)) <= 0)
	if not out_of_ammo(unit) and not special_empty: return
	var buildings := _own_buildings(unit)
	var pads: Array = [buildings.get(landing_site(unit),{})] if needs_slot(unit) else buildings.values()
	pads = pads.filter(func(b):
		return _usable_factory(b) and (b.kind == unit.landing or b.kind == "airstrip" and needs_slot(unit)) \
			and (special_empty or _depot_can_reload(unit,b,side)))
	pads.sort_custom(func(a,b): return unit.position.distance_squared_to(unit_pad(unit,a)) < unit.position.distance_squared_to(unit_pad(unit,b)))
	for pad: Dictionary in pads:
		if return_to_base(unit.id,pad.id) == "":
			unit["ammo_resupply_target"] = pad.id
			unit["ammo_return_pos"] = unit.position
			return

func _step_basic_ammo(delta: float) -> void:
	if delta <= 0.0:
		return
	var reload_sec := maxf(0.5,float(ProductionData.SETTINGS.get("ammo_reload_seconds",6.0)))
	for side: String in ["blue","red"]:
		var roster: Dictionary = _units if side == "blue" else _enemies
		for unit: Dictionary in roster.values():
			if not has_basic_ammo(unit) or float(unit.get("hp",0.0)) <= 0.0 or bool(unit.get("structure",false)):
				continue
			var aircraft := bool(unit.get("aircraft",false))
			if aircraft: _step_air_auto_resupply(unit,side)
			var resupply_id := String(unit.get("ammo_resupply_target",""))
			var resupply_depot := {}
			if resupply_id != "" and not aircraft:
				for b: Dictionary in _side_buildings(side):
					if b.id == resupply_id and _valid_reload_building(unit,b,side):
						resupply_depot = b
						break
				if resupply_depot.is_empty():
					unit.erase("ammo_resupply_target")
					unit.erase("ammo_return_pos")
				else:
					var d_depot: float = unit.position.distance_to(resupply_depot.position)
					if d_depot <= AMMO_RELOAD_REACH*0.8 and unit.get("destination") != null:
						unit.destination = null
						unit.route = PackedVector2Array()
					elif d_depot > AMMO_RELOAD_REACH*0.85 and unit.get("destination") == null:
						if not _route_to_reach(unit,resupply_depot.position,AMMO_RELOAD_REACH*0.7):
							unit.erase("ammo_resupply_target")
							unit.erase("ammo_return_pos")
			var can_depot := unit.get("destination") == null and (not aircraft or bool(unit.get("landed",false)))
			var max_dict: Dictionary = unit.basic_ammo_max
			var cur_dict: Dictionary = unit.basic_ammo
			var needs_any := false
			var max_total := 0
			var cur_total := 0
			for good: String in max_dict:
				var mv := int(max_dict[good])
				var cv := int(cur_dict.get(good,0))
				max_total += mv
				cur_total += cv
				if cv < mv:
					needs_any = true
			var want_spare: bool = not needs_any and _is_vehicle_for_spare_ammo(unit) \
				and research.get(side,research.blue).has("vehicle_ammo_cache") and int(unit.get("spare_reloads",0)) < 1
			var depot := {}
			if can_depot and (needs_any or want_spare):
				if aircraft and resupply_id != "":
					depot = _own_buildings(unit).get(resupply_id,{})
				elif not resupply_depot.is_empty() and unit.position.distance_to(resupply_depot.position) <= AMMO_RELOAD_REACH:
					depot = resupply_depot if _depot_can_reload(unit,resupply_depot,side) else {}
				else:
					depot = _find_reload_depot(unit,side,AMMO_RELOAD_REACH,want_spare)
			if not depot.is_empty():
				unit.erase("field_reload_timer")
				if needs_any:
					unit.erase("spare_reload_timer")
					cur_total = 0
					for good: String in max_dict:
						var max_v := int(max_dict[good])
						var cur_v := int(cur_dict.get(good,0))
						if cur_v < max_v and _available_reload_ammo(depot,unit,side,good) > 0:
							var frac_key := "ammo_reload_frac_"+good
							var frac := float(unit.get(frac_key,0.0))+(float(max_v)/reload_sec)*delta
							var want := mini(max_v-cur_v,floori(frac+0.000001))
							if want > 0:
								var taken := _take_reload_ammo(depot,unit,side,good,want)
								cur_dict[good] = cur_v+taken
								frac = maxf(0.0,frac-float(taken))
							unit[frac_key] = frac
						else:
							unit.erase("ammo_reload_frac_"+good)
						cur_total += int(cur_dict.get(good,0))
					unit["ammo_reloading"] = cur_total < max_total
					unit["ammo_reload_done"] = clampf(float(cur_total)/float(maxi(1,max_total)),0.0,1.0)
				else:
					var half_reload := reload_sec*0.5
					var timer := float(unit.get("spare_reload_timer",0.0))+delta
					if timer+0.000001 >= half_reload:
						for good: String in max_dict:
							_take_reload_ammo(depot,unit,side,good,int(max_dict[good]))
						unit["spare_reloads"] = 1
						unit.erase("spare_reload_timer")
						unit["ammo_reloading"] = false
						unit["ammo_reload_done"] = 1.0
					else:
						unit["spare_reload_timer"] = timer
						unit["ammo_reloading"] = true
						unit["ammo_reload_done"] = clampf(timer/half_reload,0.0,1.0)
				if resupply_id != "" and not aircraft:
					var still_needs := false
					for good: String in max_dict:
						if int(cur_dict.get(good,0)) < int(max_dict[good]):
							still_needs = true
							break
					var depot_has_more := false
					if still_needs and not resupply_depot.is_empty():
						for good: String in max_dict:
							if int(cur_dict.get(good,0)) < int(max_dict[good]) and _available_reload_ammo(resupply_depot,unit,side,good) > 0:
								depot_has_more = true
								break
					if not still_needs or not depot_has_more:
						if unit.has("ammo_return_pos"):
							_assign_route(unit,unit.ammo_return_pos)
						unit.erase("ammo_resupply_target")
						unit.erase("ammo_return_pos")
				continue
			_clear_reload_fracs(unit)
			if resupply_id != "" and unit.get("destination") == null and not resupply_depot.is_empty() and unit.position.distance_to(resupply_depot.position) <= AMMO_RELOAD_REACH:
				if unit.has("ammo_return_pos"):
					_assign_route(unit,unit.ammo_return_pos)
				unit.erase("ammo_resupply_target")
				unit.erase("ammo_return_pos")
			var any_zero := false
			for good: String in max_dict:
				if int(cur_dict.get(good,0)) <= 0:
					any_zero = true
					break
			if int(unit.get("spare_reloads",0)) > 0 and any_zero:
				var ftimer := float(unit.get("field_reload_timer",0.0))+delta
				if ftimer+0.000001 >= FIELD_SPARE_RELOAD_SECONDS:
					unit["spare_reloads"] = int(unit.spare_reloads)-1
					unit["basic_ammo"] = max_dict.duplicate()
					unit.erase("field_reload_timer")
					unit["ammo_reloading"] = false
					unit["ammo_reload_done"] = 1.0
				else:
					unit["field_reload_timer"] = ftimer
					unit["ammo_reloading"] = true
					unit["ammo_reload_done"] = clampf(ftimer/FIELD_SPARE_RELOAD_SECONDS,0.0,1.0)
				continue
			unit.erase("field_reload_timer")
			unit["ammo_reloading"] = false
			if bool(unit.get("auto_resupply",false)) and not aircraft and out_of_ammo(unit) \
					and int(unit.get("spare_reloads",0)) <= 0 and not unit.has("ammo_resupply_target"):
				var target_depot := _find_reload_depot(unit,side)
				if not target_depot.is_empty(): _begin_ground_resupply(unit,target_depot)

func can_build_ammo_cache(unit: Dictionary) -> bool:
	return not unit.is_empty() and float(unit.get("hp",0.0)) > 0.0 \
		and not is_air(unit) and not bool(unit.get("aircraft",false)) \
		and String(unit.get("drone_role","")) == "" and not bool(unit.get("structure",false))

func ammo_cache_error(unit_id: String, at: Vector2, production, economy) -> String:
	var unit: Dictionary = controlled_units().get(unit_id,{})
	if not can_build_ammo_cache(unit):
		return "Select a living ground unit"
	if production == null or economy == null:
		return "Production unavailable"
	var err: String = production.placement_error("ammo_cache",at)
	if err != "":
		return err
	var cost := float(ProductionData.BUILDINGS.ammo_cache.cost)
	if float(economy.gold) < cost:
		return "Needs %dg" % ceili(cost)
	return ""

func start_ammo_cache(unit_id: String, at: Vector2, production, economy) -> String:
	if ammo_cache_error(unit_id,at,production,economy) != "":
		return ""
	var unit: Dictionary = controlled_units()[unit_id]
	var cache_id: String = production.place("ammo_cache",at,economy,null,controlled_side)
	if cache_id == "":
		return ""
	var cache: Dictionary = production.buildings[cache_id]
	if not cache.has("side"):
		cache["side"] = controlled_side
	if controlled_side == "red":
		controlled_buildings[cache_id] = cache
		add_enemy_structure(cache)
	else:
		_world_buildings[cache_id] = cache
	if not unit.has("build_queue"):
		unit["build_queue"] = []
	unit.build_queue.append(cache_id)
	var reach := Production.BUILD_REACH*0.8
	if unit.position.distance_to(at) <= reach:
		unit.destination = null
		unit.route = PackedVector2Array()
	else:
		var stand: Vector2 = at+(unit.position-at).normalized()*minf(unit.position.distance_to(at),Production.BUILD_REACH*0.6)
		var move_kind := String(unit.get("move_kind",unit.kind))
		if not (_in_bounds(stand) and _passable(stand,move_kind) and _assign_route(unit,stand)):
			if not _route_to_reach(unit,at,reach):
				_assign_route(unit,at)
	return cache_id

func nearest_friendly_ammo_cache(unit: Dictionary, max_dist := 100.0) -> Dictionary:
	if unit.is_empty():
		return {}
	var side := "red" if _enemies.has(unit.get("id","")) else "blue"
	var best := {}
	var best_d := max_dist
	for b: Dictionary in _side_buildings(side):
		if String(b.get("kind","")) != "ammo_cache" or b.get("side","blue") != side:
			continue
		if float(b.get("hp",0.0)) <= 0.0 or float(b.get("build_remaining",0.0)) > 0.000001:
			continue
		var d: float = unit.position.distance_to(b.position)
		if d <= best_d:
			best_d = d
			best = b
	return best

func deposit_ammo_error(unit_id: String) -> String:
	var unit: Dictionary = controlled_units().get(unit_id,{})
	if unit.is_empty() or float(unit.get("hp",0.0)) <= 0.0:
		return "No unit selected"
	if not has_basic_ammo(unit):
		return "Unit carries no basic ammunition"
	var has_rounds := false
	for good: String in unit.get("basic_ammo",{}):
		if int(unit.basic_ammo[good]) > 0:
			has_rounds = true
			break
	if not has_rounds:
		return "Unit has no ammunition to deposit"
	var cache := nearest_friendly_ammo_cache(unit)
	if cache.is_empty():
		return "Needs an operational friendly Ammo Cache within 100"
	for good: String in unit.get("basic_ammo",{}):
		if int(unit.basic_ammo[good]) > 0 and Hauling.stored(cache,good) < Hauling.ammo_store_cap(good):
			return ""
	return "Ammo Cache is full"

func deposit_ammo_to_cache(unit_id: String, share := 0.5) -> String:
	var err := deposit_ammo_error(unit_id)
	if err != "":
		return err
	var unit: Dictionary = controlled_units()[unit_id]
	var cache := nearest_friendly_ammo_cache(unit)
	var clamped_share := clampf(share,0.01,1.0)
	for good: String in unit.basic_ammo.keys():
		var have := int(unit.basic_ammo[good])
		if have <= 0:
			continue
		var room := maxi(0,Hauling.ammo_store_cap(good)-Hauling.stored(cache,good))
		var give := mini(ceili(float(have)*clamped_share),room)
		if give > 0:
			unit.basic_ammo[good] = have-give
			Hauling.add_store(cache,good,give)
	return ""

func _step_ammo_caches(delta: float) -> void:
	if delta <= 0.0:
		return
	var caches := {}
	for b: Dictionary in _world_buildings.values()+controlled_buildings.values()+research_buildings("blue")+research_buildings("red"):
		if String(b.get("kind","")) == "ammo_cache" and float(b.get("hp",0.0)) > 0.0 and float(b.get("build_remaining",0.0)) <= 0.000001:
			caches[b.id] = b
	for book: Dictionary in linked_buildings:
		for b: Dictionary in book.values():
			if String(b.get("kind","")) == "ammo_cache" and float(b.get("hp",0.0)) > 0.0 and float(b.get("build_remaining",0.0)) <= 0.000001:
				caches[b.id] = b
	if caches.is_empty():
		return
	var is_ground := func(u: Dictionary) -> bool:
		return float(u.get("hp",0.0)) > 0.0 and not is_air(u) and not bool(u.get("aircraft",false)) \
			and String(u.get("drone_role","")) == "" and not bool(u.get("structure",false))
	for cache: Dictionary in caches.values():
		var owner_side := String(cache.get("side","red" if _enemies.has(cache.id) else "blue"))
		var attacker_side := "red" if owner_side == "blue" else "blue"
		var friendly_roster: Dictionary = _units if owner_side == "blue" else _enemies
		var hostile_roster: Dictionary = _enemies if owner_side == "blue" else _units
		var friendly_near := false
		for u: Dictionary in friendly_roster.values():
			if is_ground.call(u) and u.position.distance_to(cache.position) <= AMMO_CACHE_CAPTURE_REACH:
				friendly_near = true
				break
		if friendly_near:
			cache["capture_progress"] = 0.0
			continue
		var hostile_near := false
		for u: Dictionary in hostile_roster.values():
			if is_ground.call(u) and u.position.distance_to(cache.position) <= AMMO_CACHE_CAPTURE_REACH:
				hostile_near = true
				break
		if not hostile_near:
			cache["capture_progress"] = 0.0
			continue
		cache["capture_progress"] = float(cache.get("capture_progress",0.0))+delta
		if float(cache.capture_progress)+0.000001 >= AMMO_CACHE_CAPTURE_SECONDS:
			cache["side"] = attacker_side
			cache["capture_progress"] = 0.0
			if attacker_side == "blue":
				if _enemies.has(cache.id) and _enemies[cache.id].get("structure",false):
					_enemies.erase(cache.id)
					_remembered.erase(cache.id)
				cache.erase("structure")
				cache.erase("garrison")
				if controlled_side == "red":
					controlled_buildings.erase(cache.id)
				_world_buildings[cache.id] = cache
			else:
				if controlled_side == "blue":
					_world_buildings[cache.id] = cache
					add_enemy_structure(cache)
				else:
					controlled_buildings[cache.id] = cache
					_enemies[cache.id] = cache
			if not site_productions.is_empty():
				var target_prod = null
				for prod in site_productions.values():
					if prod.buildings.has(cache.id):
						prod.buildings.erase(cache.id)
					if prod.side == attacker_side and target_prod == null:
						target_prod = prod
				if target_prod != null:
					target_prod.buildings[cache.id] = cache
					cache["home_site_id"] = target_prod.home_site_id

func _detonate_ammo_cache(cache: Dictionary) -> void:
	if String(cache.get("kind","")) != "ammo_cache" or bool(cache.get("exploded",false)):
		return
	cache["exploded"] = true
	var score := float(Hauling.stored(cache,"ammo_bullets"))/50.0 \
		+float(Hauling.stored(cache,"ammo_shells"))*2.0 \
		+float(Hauling.stored(cache,"ammo_rockets"))*2.5
	cache["stores"] = {}
	if score <= 0.0:
		return
	var radius_m := clampf(8.0+score*0.15,8.0,35.0)
	var radius_u := radius_m/World.METRES_PER_UNIT
	var peak_dmg := clampf(25.0+score*1.0,25.0,200.0)
	shell_effects.append({"type":"HE","position":cache.position,"radius":radius_u,"remaining":0.65})
	for victim: Dictionary in _units.values()+_enemies.values():
		if bool(victim.get("aircraft",false)) or is_air(victim) or bool(victim.get("structure",false)) or float(victim.get("hp",0.0)) <= 0.0:
			continue
		var d: float = cache.position.distance_to(victim.position)
		if d <= radius_u:
			var dmg := peak_dmg*(1.0-0.6*(d/maxf(0.001,radius_u)))*armor_factor(armor_of(victim),0.2)
			_strike_damage(victim,dmg,String(cache.get("id","")))

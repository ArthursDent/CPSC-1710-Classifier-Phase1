extends RefCounted

# Production buildings with construction and a per-building unit queue.
# Gold is charged when a building is placed or a unit is queued and refunded in
# full on cancel (provisional). Imported building inputs are charged per order.
const Data = preload("res://campaign/production_data.gd")
const Research = preload("res://campaign/research.gd")
const Training = preload("res://campaign/training.gd")
const World = preload("res://shared/world.gd")
const Diplomacy = preload("res://campaign/diplomacy.gd")
const Battlefield = preload("res://campaign/battlefield.gd")
const OilNetwork = preload("res://campaign/oil_network.gd")
const Rail = preload("res://campaign/rail.gd")
const Map = preload("res://shared/two_site_map.gd")
const Hauling = preload("res://campaign/hauling.gd")
const EPSILON := 0.00000001
const SPACING := 14.0 # Minimum distance between buildings, in map units.
const OUTPOST := Vector2(240,285) # Centre of the build area.
const BUILD_RADIUS := 220.0
const BUILD_REACH := 30.0 # A builder this close (map units) to a site advances its construction.
const UAV_ISR_START := 5 # Small ISR per minute from a new UAV Factory (user, 2026-11-26; no longer waits for imports, 2026-12-09).
const DEFAULT_AMMO_ALLOCATION := {"ammo_bullets": 50, "ammo_shells": 25, "ammo_rockets": 25}
const BAY_GAP_M := 5.0 # Metres between a building's front and its production bay (the bay pad's centre is 4 m further).
const RALLY_DISTANCE := 16.0 # Map units from the bay to the automatic rally point.
const JAVELIN_RADIUS := 100.0 # Infantry can rearm within this distance of an operational Barracks.

var buildings: Dictionary = {} # id -> {"id","kind","position","hp","max_hp","build_remaining","queue"}
var _next_number := 1
var id_prefix := "" # "R" for the enemy commander's base, so its ids never clash with the player's.
var home_site_id := ""
var side := "blue"
var research = null # Shared by every site of this faction; linked by the world.
var oil := OilNetwork.new()
# True for the player's sites (planning/logistics-center.md): factories use only their own stores and producers hold
# their output for Cargo Trucks. False (the enemy commander, spectator games, rule tests) keeps instant site stock.
var hauled := false
var free_trucks_granted := false # Only the site's first Logistics Center brings free Cargo Trucks.
var outpost := false # Forward sites need their own Construction Center for general building.
# Player sites only (the world sets both each step; rule tests and the enemy commander keep the defaults).
var commander_check := Callable() # True while this site has a Commander on the map. Unset: no limit.
var homed_aircraft := Callable() # (factory id) -> aircraft parked there or away from it. Unset: none.
var uav_import_locked := false # Until the UAS Supplier is met, no Small ISR output.

# Whether this building's materials come out of its own store.
func uses_store(building: Dictionary) -> bool:
	return hauled and not Hauling.materials(building.get("kind","")).is_empty()

# The material counts an order at building `id` is checked against.
func materials_for(id: String, stockpiles: Dictionary) -> Dictionary:
	var building: Dictionary = buildings.get(id,{})
	return building.get("stores",{}) if uses_store(building) else stockpiles

func _spend_materials(id: String, inputs: Dictionary, economy) -> bool:
	if not uses_store(buildings[id]):
		return economy.spend_stockpile(inputs)
	for good: String in inputs:
		if Hauling.stored(buildings[id],good) < int(inputs[good]):
			return false
	for good: String in inputs:
		Hauling.add_store(buildings[id],good,-int(inputs[good]))
	return true

# Cancelled or undeployable orders return their materials where they came from.
# Gold and seconds for one placed work: a 5 m piece for walls, trenches, minefields and roads.
static func work_cost(kind: String) -> float:
	return float(Data.WORKS[kind].cost)*(Battlefield.PIECE_FRACTION if Battlefield.is_fine_kind(kind) else 1.0)

static func work_seconds(kind: String) -> float:
	return float(Data.WORKS[kind].seconds)*(Data.ENGINEER_WORK_TIME_SCALE if kind in Data.WORK_ORDER else 1.0)*(Battlefield.PIECE_FRACTION if Battlefield.is_fine_kind(kind) else 1.0)

func refund_materials(id: String, inputs: Dictionary, economy) -> void:
	if not buildings.has(id) or not uses_store(buildings[id]):
		economy.refund_stockpile(inputs)
		return
	for good: String in inputs:
		Hauling.add_store(buildings[id],good,int(inputs[good]))
var neighbours: Array = [] # Other site registries sharing the map; their buildings also block placement.

func export_state() -> Dictionary:
	return {"buildings":buildings.duplicate(true),"next":_next_number,"oil":oil.export_state(),"home_site_id":home_site_id,"side":side,"id_prefix":id_prefix,"free_trucks_granted":free_trucks_granted,"outpost":outpost}

func import_state(state: Dictionary) -> void:
	buildings = state.buildings.duplicate(true)
	_next_number = state.next
	home_site_id = state.get("home_site_id","")
	side = state.get("side","blue")
	id_prefix = state.get("id_prefix",id_prefix)
	free_trucks_granted = state.get("free_trucks_granted",false)
	outpost = state.get("outpost",false)
	oil.import_state(state.oil)

# Mines (the buildings that include a Miner) may be built more than once by a commander, one per deposit (user, 2026-11-29).
static func repeatable(kind: String) -> bool:
	return kind == "oil_well" or Data.BUILDINGS.get(kind,{}).get("includes","") == "miner"

# The deposit resource a building of `kind` claims when placed beside a free one: its own deposit, or gold for a Gold Mine
# (user, 2026-11-29: a Gold Mine built on a free gold deposit claims it; infantry capture still works). "" for none.
static func claims(kind: String) -> String:
	return "gold" if kind == "gold_mine" else str(Data.BUILDINGS.get(kind,{}).get("deposit",""))

# A product's gold price for a side. Miners (user, 2026-11-30): a side's first purchased Miner costs miner_first_cost and
# its second miner_second_cost (workbook settings); later ones cost the normal price. Miners included with a mine are free
# and do not count. Without an economy (or one that does not count Miners) the normal price applies.
static func price(product: String, economy = null) -> float:
	var cost := float(Data.PRODUCTS[product].get("cost",0.0))
	if product != "miner" or economy == null or not ("miners_bought" in economy):
		return cost
	var tiers := [float(Data.SETTINGS.get("miner_first_cost",cost)),float(Data.SETTINGS.get("miner_second_cost",cost))]
	return tiers[economy.miners_bought] if economy.miners_bought < tiers.size() else cost

static func staff_required() -> int:
	return maxi(1,int(Data.SETTINGS.get("building_staff",20.0)))

static func is_unstaffed(building_or_kind) -> bool:
	if building_or_kind is Dictionary:
		if building_or_kind.get("export_hub",false):
			return true
		return bool(Data.BUILDINGS.get(String(building_or_kind.get("kind","")),{}).get("unstaffed",false))
	return bool(Data.BUILDINGS.get(String(building_or_kind),{}).get("unstaffed",false))

static func staff_speed(building: Dictionary) -> float:
	if is_unstaffed(building):
		return 1.0
	return clampf(float(building.get("workers",staff_required()))/float(staff_required()),0.0,1.0)

# The fixed Export Hub (playtest item 19): a Rail Station on the map's marked ground. It needs no staff and cannot
# be decommissioned or destroyed, since nobody could build another.
static func display_name(building: Dictionary) -> String:
	return "Export Hub" if building.get("export_hub",false) else String(Data.BUILDINGS[building.kind].name)

func staffed_workers() -> int:
	var total := 0
	for building: Dictionary in buildings.values():
		if is_unstaffed(building):
			continue
		total += clampi(int(building.get("workers",staff_required())),0,staff_required())
	return total

func available_population(economy) -> int:
	if economy == null:
		return 0
	var pool: int = economy.working_age_count() if economy.has_method("working_age_count") else 0
	return pool+staffed_workers()

# Recruitment shortfall draws evenly from the most-staffed buildings first.
func drain_workers(amount: int) -> int:
	var remaining := maxi(0,amount)
	if remaining <= 0:
		return 0
	var list: Array = buildings.values().filter(func(b): return not is_unstaffed(b))
	list.sort_custom(func(a,b): return String(a.id) < String(b.id))
	var taken := 0
	while remaining > 0:
		var best := {}
		var best_workers := 0
		for building: Dictionary in list:
			var w := int(building.get("workers",staff_required()))
			if w > best_workers:
				best_workers = w
				best = building
		if best.is_empty():
			break
		best["workers"] = best_workers-1
		remaining -= 1
		taken += 1
	return taken

# Surplus Working-Age workers refill the most-understaffed buildings first before accumulating.
func refill_workers(economy) -> int:
	if economy == null or not economy.has_method("working_age_count"):
		return 0
	var req := staff_required()
	var list: Array = buildings.values().filter(func(b): return not is_unstaffed(b))
	list.sort_custom(func(a,b): return String(a.id) < String(b.id))
	var filled := 0
	while economy.working_age_count() >= 1:
		var best := {}
		var lowest := req
		for building: Dictionary in list:
			var w := int(building.get("workers",req))
			if w < lowest:
				lowest = w
				best = building
		if best.is_empty():
			break
		best["workers"] = lowest+1
		economy.working_age -= 1.0
		filled += 1
	return filled

func add_building(kind: String, at: Vector2, built := false, axis := Vector2i.DOWN) -> String:
	if not Data.BUILDINGS.has(kind):
		return ""
	var spec: Dictionary = Data.BUILDINGS[kind]
	var id := "%s%s-%02d" % [id_prefix,kind.substr(0,3).to_upper(),_next_number]
	_next_number += 1
	buildings[id] = {"id":id,"kind":kind,"position":at,"hp":spec.health,"max_hp":spec.health,
		"armor":0.0,"build_remaining":0.0 if built else spec.seconds,"queue":[], # Buildings have no armor (user, 2026-11-21).
		"rally":default_rally(kind,at),"rally_set":false,"workers":0 if Data.BUILDINGS[kind].get("unstaffed",false) else staff_required()}
	if kind == "rail_station":
		buildings[id]["axis"] = axis
		buildings[id]["inventory"] = Rail.default_inventory()
	if kind == "logistics_center" and outpost:
		buildings[id]["local_freight"] = {}
	if kind == "airstrip":
		buildings[id]["axis"] = Vector2i.RIGHT if axis == Vector2i.RIGHT else Vector2i.DOWN
	if Map.enabled:
		buildings[id]["home_site_id"] = home_site_id
		buildings[id]["credited_site_id"] = home_site_id
		buildings[id]["side"] = side
	if kind == "basic_munitions_facility":
		buildings[id]["ammo_allocation"] = DEFAULT_AMMO_ALLOCATION.duplicate()
	if kind == "uav_factory":
		buildings[id]["uav_allocation"] = {}
		for role: String in Data.UAV_ROLES:
			var small := floori(uav_capacity("small"))
			buildings[id].uav_allocation[role] = {"small":mini(UAV_ISR_START,small) if role == "isr" else small,"medium":0,"large":0}
	return id

# Where a finished unit appears: the production bay in front of the door (fronts face +y).
static func bay_point(kind: String, at: Vector2) -> Vector2:
	return at+Vector2(0,(Data.BUILDINGS[kind].size.z*0.5+BAY_GAP_M+4.0)/World.METRES_PER_UNIT)

# The automatic rally point a little beyond the bay, clear of the building.
static func default_rally(kind: String, at: Vector2) -> Vector2:
	return bay_point(kind,at)+Vector2(0,RALLY_DISTANCE)

# Player order: new units from building `id` walk to `at`. Returns an error text or "".
func set_rally(id: String, at: Vector2) -> String:
	if not buildings.has(id) or Data.BUILDINGS[buildings[id].kind].products.is_empty():
		return "This building produces no units"
	if not at.is_finite() or not World.BOUNDS.has_point(at):
		return "Outside the theatre"
	buildings[id].rally = at
	buildings[id].rally_set = true
	return ""

static func footprint_rect(kind: String, at: Vector2, axis := Vector2i.DOWN) -> Rect2:
	if kind == "rail_station":
		return Rail.station_rect(at,axis)
	var half := Data.footprint_m(kind,axis)*0.5/World.METRES_PER_UNIT
	return Rect2(at-half,half*2.0)

# Empty string when `kind` may be placed at `at`, otherwise the reason. A resource mine (a building with
# a "deposit") goes on a free deposit of its resource anywhere a Bulldozer can reach, so it needs `mining`.
func placement_error(kind: String, at: Vector2, mining = null, working_age: float = INF, axis := Vector2i.DOWN, height_fn := Callable()) -> String:
	if not Data.BUILDINGS.has(kind):
		return "Unknown building"
	var requirement: String = requirement_error(kind)
	if requirement != "":
		return requirement
	if kind == "logistics_center" and buildings.values().any(func(b): return b.kind == kind):
		return "One Logistics Center per site"
	if not is_unstaffed(kind) and working_age < float(staff_required()):
		return "Needs %d workers" % staff_required()
	if not at.is_finite() or not World.BOUNDS.has_point(at):
		return "Outside the theatre"
	if outpost and kind == "construction_center" and Map.enabled and not Map.in_territory(home_site_id,at):
		return "Place the Construction Center inside this outpost"
	if kind == "oil_well":
		var site := oil.site_at(at,true)
		if site.is_empty(): return "Needs a discovered oil reservoir"
		at = site.position
	var resource: String = Data.BUILDINGS[kind].get("deposit","")
	if resource != "":
		if mining == null or mining.free_deposit(resource,at,30.0 if kind == "iron_mine" else 6.0).is_empty():
			return "Needs a free %s deposit" % resource
		if kind != "iron_mine": at = mining.free_deposit(resource,at).position
	elif not Map.enabled and not Data.BUILDINGS[kind].get("anywhere",false) and at.distance_to(OUTPOST) > BUILD_RADIUS:
		return "Too far from the outpost"
	var gold_site := {} # A Gold Mine near a free gold deposit stands on it (user, 2026-12-13).
	if kind == "gold_mine" and mining != null:
		gold_site = mining.free_deposit("gold",at,30.0)
		if not gold_site.is_empty(): at = gold_site.position
	if Map.enabled and kind not in ["ammo_cache","antiair_battery","airstrip"]:
		for site in neighbours:
			if site.outpost and Map.in_territory(site.home_site_id,at) and not (outpost and Map.in_territory(home_site_id,at)):
				return "Use that outpost's build menu"
	var rect := footprint_rect(kind,at,axis)
	if kind in ["gold_mine","iron_mine"] and mining != null:
		for deposit: Dictionary in mining.deposits:
			if deposit.get("id","") != gold_site.get("id","-") and deposit.get("resource","gold") in ["gold","iron"] and rect.intersects(Rect2(deposit.position-Vector2(14,11)/World.METRES_PER_UNIT,Vector2(28,22)/World.METRES_PER_UNIT)):
				return "Keep the ore deposit clear"
	if Map.enabled:
		if Map.excluded_rect(rect):
			return "Buildings must remain outside the 50 m capture area"
	# A mountain mine (Rare Earth) stands on its mountain deposit; everything else needs open ground.
	if not Data.BUILDINGS[kind].get("mountain",false) and (World.terrain_at(at) not in ["Open","Hills"] or not World.passable(at,"technical")):
		return "Needs open ground"
	if kind == "rail_station":
		var dir := Rail.station_axis_dir(axis)
		var track_half := dir*(Rail.STATION_TRACK_HALF_M/World.METRES_PER_UNIT)
		var probes := [at-track_half,at+track_half,rect.position,Vector2(rect.end.x,rect.position.y),rect.end,Vector2(rect.position.x,rect.end.y)]
		for probe: Vector2 in probes:
			if not World.BOUNDS.has_point(probe):
				return "Outside the theatre"
			if World.terrain_at(probe) not in ["Open","Hills"] or not World.passable(probe,"technical"):
				return "Needs open ground"
		var start_m := World.to_metres(at-track_half)
		var end_m := World.to_metres(at+track_half)
		var max_s := Rail.max_slope()+0.002
		if Rail.local_slope(World.to_metres(at),height_fn) > max_s or Rail.local_slope(start_m,height_fn) > max_s or Rail.local_slope(end_m,height_fn) > max_s:
			return "Slope exceeds 4% maximum"
	# A building over a pipe would sit on pieces vehicles cannot enter, so Miners and trucks could never reach it.
	# Only pieces under the footprint can have their centre in it.
	var low := OilNetwork.cell(rect.position)
	var high := OilNetwork.cell(rect.end)
	for y in range(low.y,high.y+1):
		for x in range(low.x,high.x+1):
			if oil.pipes.has(Vector2i(x,y)) and rect.has_point(OilNetwork.centre(Vector2i(x,y))):
				return "A pipeline runs here"
	if Data.BUILDINGS[kind].get("flat",false): # Airstrip: the whole runway on level open ground, not hills.
		for probe: Vector2 in [rect.position,Vector2(rect.end.x,rect.position.y),rect.end,Vector2(rect.position.x,rect.end.y),rect.get_center()]:
			if not World.BOUNDS.has_point(probe): return "Outside the theatre"
			if World.terrain_at(probe) != "Open" or not World.passable(probe,"technical"): return "Needs flat open ground"
	var field := Data.airfield_rect(at) if kind == "air_factory" else Rect2()
	if kind == "air_factory":
		for corner: Vector2 in [field.position,Vector2(field.end.x,field.position.y),field.end,Vector2(field.position.x,field.end.y)]:
			if World.terrain_at(corner) not in ["Open","Hills"] or (Map.enabled and Map.excluded_rect(field)):
				return "Needs open ground for the airfield"
	for production in [self]+neighbours:
		for other: Dictionary in production.buildings.values():
			if other.position.distance_to(at) < SPACING:
				return "Too close to another building"
			if kind == "air_factory" and field.intersects(footprint_rect(other.kind,other.position,other.get("axis",Vector2i.DOWN))):
				return "The airfield would cover another building"
			if other.kind == "air_factory" and rect.intersects(Data.airfield_rect(other.position)):
				return "The Air Factory's airfield is there"
			if (kind in ["rail_station","airstrip"] or other.kind in ["rail_station","airstrip"]) and rect.intersects(footprint_rect(other.kind,other.position,other.get("axis",Vector2i.DOWN))):
				return "Too close to another building"
	return ""

# Places a building and charges its cost and 20 Working-Age workers. Iron/Gold Mines leave their claimed deposits clear.
func place(kind: String, at: Vector2, economy, mining = null, side := "blue", axis := Vector2i.DOWN, height_fn := Callable()) -> String:
	if kind == "antiair_battery" and int(economy.stockpiles.get("advanced_munitions",0)) < 1:
		return ""
	var wa: float = float(economy.working_age_count()) if economy != null and economy.has_method("working_age_count") else INF
	if placement_error(kind,at,mining,wa,axis,height_fn) != "" or not economy.spend(Data.BUILDINGS[kind].cost):
		return ""
	if not is_unstaffed(kind) and economy != null and economy.has_method("working_age_count"):
		economy.working_age -= float(staff_required())
	var claimed := "" # The deposit this building took from neutral; freed again if the building goes.
	if Data.BUILDINGS[kind].get("deposit","") != "":
		var deposit: Dictionary = mining.free_deposit(Data.BUILDINGS[kind].deposit,at,30.0 if kind == "iron_mine" else 6.0)
		deposit.owner = side
		claimed = deposit.id
		if Map.enabled: deposit["credited_site_id"] = home_site_id
		if kind != "iron_mine": at = deposit.position
		if Data.BUILDINGS[kind].get("mountain",false):
			Battlefield.pave_pad(at) # The mine's own pad: vehicles may drive onto it.
	elif kind == "gold_mine" and mining != null:
		var gold: Dictionary = mining.free_deposit("gold",at,30.0)
		if not gold.is_empty():
			at = gold.position
			gold.owner = side
			claimed = gold.id
			if Map.enabled: gold["credited_site_id"] = home_site_id
	if kind == "oil_well": at = oil.site_at(at,true).position
	if kind == "antiair_battery": economy.spend_stockpile({"advanced_munitions":1})
	var id := add_building(kind,at,false,axis)
	buildings[id]["gold_cost"] = float(Data.BUILDINGS[kind].cost)
	if claimed != "": buildings[id]["claimed_deposit"] = claimed
	return id

func cancel_site(id: String, economy, mining = null) -> bool:
	if not buildings.has(id) or operational(id):
		return false
	var building: Dictionary = buildings[id]
	var kind: String = building.kind
	if kind == "antiair_battery": economy.refund_stockpile({"advanced_munitions":1})
	var workers := 0 if is_unstaffed(building) else int(building.get("workers",staff_required()))
	buildings.erase(id)
	if mining != null: mining.release(building)
	economy.gold += paid_cost(building)
	if economy.has_method("refund_working_age"):
		economy.refund_working_age(workers,self)
	return true

func decommission_error(id: String) -> String:
	if not buildings.has(id):
		return "Unknown building"
	if not operational(id):
		return "Under construction"
	if buildings[id].get("export_hub",false):
		return "The Export Hub is fixed"
	if buildings[id].kind == "construction_center":
		return "Cannot decommission a Construction Center"
	return ""

func decommission(id: String, economy, mining = null) -> bool:
	if decommission_error(id) != "":
		return false
	while not buildings[id].queue.is_empty():
		cancel(id,0,economy)
	var workers := 0 if is_unstaffed(buildings[id]) else int(buildings[id].get("workers",staff_required()))
	# What it still holds goes back to the site's stock.
	if economy != null and economy.has_method("refund_stockpile"):
		economy.refund_stockpile(buildings[id].get("stores",{}))
		economy.refund_stockpile(buildings[id].get("held",{}))
		if Hauling.output(buildings[id]) > 0:
			economy.refund_stockpile({Hauling.PRODUCERS[buildings[id].kind]:Hauling.output(buildings[id])})
	if mining != null: mining.release(buildings[id])
	buildings.erase(id)
	if economy != null and economy.has_method("refund_working_age"):
		economy.refund_working_age(workers,self)
	return true

func operational(id: String) -> bool:
	return buildings.has(id) and buildings[id].build_remaining <= EPSILON

func has_operational(kind: String) -> bool:
	return buildings.values().any(func(b): return b.kind == kind and b.build_remaining <= EPSILON and b.hp > 0.0)

# The side's best UAV Factory at any of its sites: a Ridge Pass outpost flies the hub's drones (playtest 2026-12-14).
func uav_level() -> int:
	var level := 0
	for site in [self]+neighbours:
		if site != self and site.side != side: continue
		for building: Dictionary in site.buildings.values():
			if building.kind == "uav_factory" and site.operational(building.id):
				level = maxi(level,int(building.get("uav_level",1)))
	return level

static func uav_upgrade_cost(level: int) -> float:
	return 500.0 if level == 1 else 1000.0

static func uav_upgrade_seconds(level: int) -> float:
	return 60.0 if level == 1 else 90.0

func upgrade_error(id: String, gold: float) -> String:
	if not buildings.has(id) or buildings[id].kind != "uav_factory":
		return "Not a UAV Factory"
	var building: Dictionary = buildings[id]
	if not operational(id):
		return "Under construction"
	var level := int(building.get("uav_level",1))
	if level >= 3:
		return "Factory is at maximum level"
	var busy := upgrade_slot_error(building,"uav_level")
	if busy != "":
		return busy
	var cost := uav_upgrade_cost(level)
	if gold < cost:
		return "Needs %dg" % ceili(cost)
	return ""

func upgrade(id: String, economy) -> bool:
	if upgrade_error(id,economy.gold) != "":
		return false
	var level := int(buildings[id].get("uav_level",1))
	var cost := uav_upgrade_cost(level)
	if not economy.spend(cost):
		return false
	queue_upgrade(id,"uav_level",level+1,uav_upgrade_seconds(level),cost)
	return true

# Military Training Complex: level 1 when built, level 2 after its one upgrade (350g, 30s).
func complex_upgrade_cost() -> float:
	return Data.SETTINGS.complex_upgrade_cost

func complex_upgrade_seconds() -> float:
	return Data.SETTINGS.complex_upgrade_seconds

func complex_level() -> int:
	var level := 0
	for building: Dictionary in buildings.values():
		if building.kind == "training_complex" and operational(building.id):
			level = maxi(level,int(building.get("complex_level",1)))
	return level

# Formation unlocks are team-wide (user, 2026-11-25): the best Training Complex of either paired site.
func team_complex_level() -> int:
	var level := complex_level()
	for site in neighbours: level = maxi(level,site.complex_level())
	return level

func complex_upgrade_error(id: String, gold: float) -> String:
	if not buildings.has(id) or buildings[id].kind != "training_complex": return "Not a Military Training Complex"
	var building: Dictionary = buildings[id]
	if not operational(id): return "Under construction"
	if int(building.get("complex_level",1)) >= 2: return "Complex is fully upgraded"
	var busy := upgrade_slot_error(building,"complex_level")
	if busy != "": return busy
	if gold < complex_upgrade_cost(): return "Needs %dg" % ceili(complex_upgrade_cost())
	return ""

func upgrade_complex(id: String, economy) -> bool:
	if complex_upgrade_error(id,economy.gold) != "" or not economy.spend(complex_upgrade_cost()): return false
	queue_upgrade(id,"complex_level",2,complex_upgrade_seconds(),complex_upgrade_cost())
	return true

const LOGISTICS_UPGRADE_KINDS := [
	"logistics_center","barracks","vehicle_factory","helo_factory","air_factory","artillery_factory",
	"steel_mill","chip_factory","munitions_foundry","refinery","gold_mine","iron_mine","rare_earth_mine","oil_well"
]

static func logistics_level(building: Dictionary) -> int:
	return maxi(1,int(building.get("logistics_level",1)))

static func logistics_speed_scale(building: Dictionary) -> float:
	return 1.0+0.25*float(logistics_level(building)-1)

static func bay_capacity(building: Dictionary) -> int:
	return logistics_level(building)

static func logistics_upgrade_spec(level: int) -> Dictionary:
	if level == 1:
		return {"gold":150.0,"steel":2,"semiconductor_chips":0,"seconds":20.0}
	return {"gold":300.0,"steel":3,"semiconductor_chips":2,"seconds":30.0}

func logistics_upgrade_error(id: String, economy) -> String:
	if not buildings.has(id):
		return "Unknown building"
	var building: Dictionary = buildings[id]
	if building.kind not in LOGISTICS_UPGRADE_KINDS or building.get("export_hub",false):
		return "Cannot upgrade this building"
	if not operational(id):
		return "Under construction"
	var level := logistics_level(building)
	if level >= 3:
		return "Building is at maximum logistics level"
	var busy := upgrade_slot_error(building,"logistics_level")
	if busy != "":
		return busy
	var spec := logistics_upgrade_spec(level)
	if economy.gold < float(spec.gold):
		return "Needs %dg" % ceili(float(spec.gold))
	if int(economy.stockpiles.get("steel",0)) < int(spec.steel):
		return "Needs %d Steel" % int(spec.steel)
	if int(economy.stockpiles.get("semiconductor_chips",0)) < int(spec.semiconductor_chips):
		return "Needs %d Chips" % int(spec.semiconductor_chips)
	return ""

func upgrade_logistics(id: String, economy) -> bool:
	if logistics_upgrade_error(id,economy) != "":
		return false
	var building: Dictionary = buildings[id]
	var spec := logistics_upgrade_spec(logistics_level(building))
	if not economy.spend(float(spec.gold)):
		return false
	var stock := {"steel":int(spec.steel),"semiconductor_chips":int(spec.semiconductor_chips)}
	economy.spend_stockpile(stock)
	queue_upgrade(id,"logistics_level",logistics_level(building)+1,float(spec.seconds),float(spec.gold),stock)
	return true

# Building upgrades wait in the production queue like units (user, 2026-12-09):
# paid when ordered, they hold up later items and refund when cancelled.
const UPGRADE := "upgrade"

# The queued item raising `field` (uav_level, complex_level, logistics_level, training_level), or {}.
static func queued_upgrade(building: Dictionary, field: String) -> Dictionary:
	for item: Dictionary in building.get("queue",[]):
		if item.product == UPGRADE and item.field == field:
			return item
	return {}

static func upgrade_remaining(building: Dictionary, field: String) -> float:
	return float(queued_upgrade(building,field).get("remaining",0.0))

static func upgrade_slot_error(building: Dictionary, field: String) -> String:
	if not queued_upgrade(building,field).is_empty():
		return "Upgrade queued"
	if building.get("queue",[]).size() >= Data.MAX_QUEUE:
		return "Queue full"
	return ""

func queue_upgrade(id: String, field: String, level: int, seconds: float, cost: float, stock := {}) -> void:
	if seconds <= EPSILON: # Workbook zero-time upgrades complete at once.
		buildings[id][field] = level
		return
	buildings[id].queue.append({"product":UPGRADE,"field":field,"level":level,"remaining":seconds,"duration":seconds,
		"gold_cost":cost,"stock":stock,"inputs":{},"personnel":0})

# Names of the operational buildings `kind` still needs, in the sheet's order.
func missing_requirements(kind: String) -> Array[String]:
	var missing: Array[String] = []
	for needed: String in Data.BUILDINGS.get(kind,{}).get("requires",[]):
		if not has_operational(needed):
			missing.append(Data.BUILDINGS[needed].name)
	return missing

func requirement_error(kind: String) -> String:
	if not Data.BUILDINGS.has(kind):
		return "Unknown building"
	if outpost:
		if kind == "construction_center" and buildings.values().any(func(b): return b.kind == kind and b.hp > 0.0):
			return "One Construction Center per outpost"
		if kind not in ["construction_center","ammo_cache","antiair_battery","logistics_center","airstrip"] and not has_operational("construction_center"):
			return "Needs an operational Construction Center at this outpost"
	if kind == "research_facility":
		for site in [self]+neighbours:
			if site.side == side and site.buildings.values().any(func(b): return b.kind == kind):
				return "One Research Facility per faction"
	if Data.BUILDINGS[kind].has("research") and (research == null or not research.has(Data.BUILDINGS[kind].research)):
		return "Research "+Research.NODES[Data.BUILDINGS[kind].research].name
	var missing := missing_requirements(kind)
	if not missing.is_empty():
		return "Needs %s" % ", ".join(missing)
	if kind == "munitions_foundry" and not munitions_supply_running():
		return "Needs operational Steel, Chips and Fuel supply chains"
	return ""

func progress(id: String) -> float:
	var building: Dictionary = buildings.get(id,{})
	if building.is_empty():
		return 0.0
	return 1.0-building.build_remaining/Data.BUILDINGS[building.kind].seconds

# Why a product cannot be queued at a building ("" if it can).
func queue_error(id: String, product: String, gold: float, stockpiles: Dictionary = {}, population: float = INF, economy = null) -> String:
	if not buildings.has(id) or not Data.PRODUCTS.has(product):
		return "Unknown"
	var building: Dictionary = buildings[id]
	var spec: Dictionary = Data.PRODUCTS[product]
	if spec.has("research") and (research == null or not research.has(spec.research)):
		return "Research "+Research.NODES[spec.research].name
	if building.build_remaining > EPSILON:
		return "Under construction"
	if building.kind not in spec.get("buildings",[spec.building]):
		return "Wrong building"
	if spec.get("pending",false):
		return "Stats pending"
	for needed: String in spec.requires:
		if not has_operational(needed):
			return "Needs %s" % Data.BUILDINGS[needed].name
	if int(building.get("uav_level",1)) < int(spec.get("uav_level",0)):
		return "Needs Level %d" % spec.uav_level # UAS teams need this UAV Factory upgraded.
	if logistics_level(building) < int(spec.get("vehicle_level",0)):
		return "Needs Vehicle Factory Level %d" % spec.vehicle_level
	if int(building.get("training_level",1)) < int(spec.get("training_level",0)):
		return "Needs Barracks Level %d" % spec.training_level
	if spec.get("sim",{}).get("commander",false) and commander_check.is_valid() \
			and (commander_check.call() or buildings.values().any(func(b): return b.queue.any(func(item): return item.product == product))):
		return "One Commander per site"
	if building.kind == "air_factory" and (homed_aircraft.call(id) if homed_aircraft.is_valid() else 0)+building.queue.filter(func(q): return q.product != UPGRADE).size() >= Data.AIR_SLOTS:
		return "Airfield full: %d aircraft" % Data.AIR_SLOTS
	if building.queue.size() >= Data.MAX_QUEUE:
		return "Queue full"
	var cost := price(product,economy)
	if gold < cost:
		return "Needs %dg" % ceili(cost)
	var crew := int(spec.get("personnel",0))
	if population < crew:
		return "Needs %d population" % crew
	var material_costs := Diplomacy.production_inputs(building.kind,product)
	var held := materials_for(id,stockpiles)
	for resource: String in material_costs:
		var required: int = material_costs[resource]
		if int(held.get(resource,0)) < required:
			return "Needs %d %s%s" % [required,Diplomacy.SUPPLIERS[resource].resource," in store" if uses_store(building) else ""]
	return ""

func queue(id: String, product: String, economy) -> bool:
	var building: Dictionary = buildings.get(id,{})
	var inputs: Dictionary = Diplomacy.production_inputs(building.get("kind",""),product)
	var cost := price(product,economy)
	if queue_error(id,product,economy.gold,economy.stockpiles,population_of(economy),economy) != "" or not _charge(id,cost,inputs,economy):
		return false
	var crew := _take_crew(product,economy,self)
	var profile := training_profile(id,product)
	buildings[id].queue.append({"product":product,"remaining":profile.duration,"duration":profile.duration,
		"training":profile.bonus,"gold_cost":cost,"inputs":inputs,"personnel":crew})
	if product == "miner" and "miners_bought" in economy:
		economy.miners_bought += 1
	return true

# Gold, then materials; the gold comes back if the materials are short.
func _charge(id: String, cost: float, inputs: Dictionary, economy) -> bool:
	if not economy.spend(cost):
		return false
	if not _spend_materials(id,inputs,economy):
		economy.gold += cost
		return false
	return true

# Total Working-Age + staffed building workers available for recruitment; INF for isolated callers without population.
func population_of(economy) -> float:
	if economy == null:
		return INF
	if economy.has_method("working_age_count"):
		return float(available_population(economy))
	return float(economy.war_population()) if economy.has_method("war_population") else INF

static func _take_crew(product: String, economy, production = null) -> int:
	var crew := int(Data.PRODUCTS[product].get("personnel",0))
	if economy.has_method("spend_working_age"):
		return crew if economy.spend_working_age(crew,production) else 0
	if economy.has_method("spend_population") and economy.spend_population(crew):
		return crew
	return 0

# Snapshot duration/quality when ordered; later selector changes never alter queues.
func training_profile(id: String, product: String) -> Dictionary:
	var building: Dictionary = buildings.get(id,{})
	var factor := 1.0
	if building.get("kind","") == "barracks" and product in Training.PRODUCTS:
		factor = clampf(float(building.get("training_factor",1.0)),1.0,Training.maximum_factor(building))
	return {"duration":float(Data.PRODUCTS[product].seconds)*factor,"bonus":Training.bonus(factor)}

func set_training_factor(id: String, factor: float) -> bool:
	var building: Dictionary = buildings.get(id,{})
	if building.get("kind","") != "barracks" or not operational(id) or not is_finite(factor) or factor < 1.0 or factor > Training.maximum_factor(building):
		return false
	building["training_factor"] = factor
	return true

# Infantry kits (Javelin, SA-7, Jammer): one per squad, recruited with it or fitted near a Barracks; all need Specialist Weapons research.
static func kit_cost(kit: String) -> float:
	if kit == "jammer": return float(Data.SETTINGS.jammer_cost)
	return float((Data.JAVELIN_UPGRADE if kit == "javelin" else Data.SA7_UPGRADE).cost)

static func kit_seconds(kit: String) -> float:
	if kit == "jammer": return float(Data.SETTINGS.jammer_seconds)
	return float((Data.JAVELIN_UPGRADE if kit == "javelin" else Data.SA7_UPGRADE).seconds)

static func kit_munitions(kit: String) -> int:
	return 1 if kit == "sa7" else 0

func kit_queue_error(kit: String, id: String, gold: float, stockpiles: Dictionary = {}, population: float = INF) -> String:
	if research != null and kit in ["javelin","sa7","jammer"] and not research.has("specialist"): return "Research Specialist Weapons"
	var building: Dictionary = buildings.get(id,{})
	if building.is_empty() or building.kind != "barracks":
		return "Wrong building"
	var base_cost: float = Data.PRODUCTS.infantry.cost
	var error := queue_error(id,"infantry",maxf(gold,base_cost),stockpiles,population)
	if error != "":
		return error
	if int(materials_for(id,stockpiles).get("advanced_munitions",0)) < kit_munitions(kit):
		return "Needs 1 Advanced Munitions%s" % (" in store" if uses_store(building) else "")
	var total_cost := base_cost+kit_cost(kit)
	if gold < total_cost:
		return "Needs %dg" % ceili(total_cost)
	return ""

func queue_kit_infantry(kit: String, id: String, economy) -> bool:
	if kit_queue_error(kit,id,economy.gold,economy.stockpiles,population_of(economy)) != "":
		return false
	var inputs := Diplomacy.production_inputs("barracks","infantry")
	if kit_munitions(kit) > 0:
		inputs["advanced_munitions"] = kit_munitions(kit)
	var total_cost := float(Data.PRODUCTS.infantry.cost)+kit_cost(kit)
	if not _charge(id,total_cost,inputs,economy):
		return false
	var profile := training_profile(id,"infantry")
	var duration := float(profile.duration)+kit_seconds(kit)
	buildings[id].queue.append({"product":"infantry","upgrade":kit,"remaining":duration,
		"duration":duration,"training":profile.bonus,"gold_cost":total_cost,"inputs":inputs,"personnel":_take_crew("infantry",economy,self)})
	return true

func javelin_queue_error(id: String, gold: float, stockpiles: Dictionary = {}, population: float = INF) -> String:
	return kit_queue_error("javelin",id,gold,stockpiles,population)

func queue_javelin_infantry(id: String, economy) -> bool:
	return queue_kit_infantry("javelin",id,economy)

func sa7_queue_error(id: String, gold: float, stockpiles: Dictionary = {}, population: float = INF) -> String:
	return kit_queue_error("sa7",id,gold,stockpiles,population)

func queue_sa7_infantry(id: String, economy) -> bool:
	return queue_kit_infantry("sa7",id,economy)

# The gold charged when a queue item or building site was ordered (refunds return this, not today's catalogue price).
static func paid_cost(item: Dictionary) -> float:
	if item.has("gold_cost"): return float(item.gold_cost)
	return float(Data.PRODUCTS[item.product].cost) if item.has("product") else float(Data.BUILDINGS[item.kind].cost)

func cancel(id: String, index: int, economy) -> bool:
	if not buildings.has(id) or index < 0 or index >= buildings[id].queue.size():
		return false
	var item: Dictionary = buildings[id].queue[index]
	buildings[id].queue.remove_at(index)
	refund(id,item,economy)
	return true

# Returns everything an ordered unit took: gold, a Miner's price tier, materials and crew.
func refund(id: String, item: Dictionary, economy) -> void:
	if item.get("free",false): # A mine's included Miner was never paid for.
		return
	economy.gold += paid_cost(item)
	if item.get("product","") == "miner" and "miners_bought" in economy:
		economy.miners_bought = maxi(0,economy.miners_bought-1) # A cancelled Miner frees its price tier.
	refund_materials(id,item.get("inputs",{}),economy)
	if not item.get("stock",{}).is_empty():
		economy.refund_stockpile(item.stock) # Upgrade materials came from the treasury stockpile.
	if economy.has_method("refund_working_age"):
		economy.refund_working_age(int(item.get("personnel",0)),self)
	elif economy.has_method("refund_population"):
		economy.refund_population(int(item.get("personnel",0)))

# Advance every building; returns finished units as {"building","product","at" (the bay),"rally","rally_set","inputs"}.
# World callers pass stopped workers with position/project fields. Isolated rule
# callers may pass positions; null bypasses builder requirements.
const REPAIR_TIME_SHARE := 0.5 # A full repair takes this share of the build time...
const REPAIR_COST_SHARE := 0.5 # ...and this share of the build cost.

# Hit points per second and gold per hit point while a Bulldozer repairs `building`.
static func repair_rates(building: Dictionary) -> Vector2:
	var spec: Dictionary = Data.BUILDINGS[building.kind]
	return Vector2(building.max_hp/maxf(0.001,spec.seconds*REPAIR_TIME_SHARE),spec.cost*REPAIR_COST_SHARE/maxf(0.001,building.max_hp))

func _repair(building: Dictionary, delta: float, economy) -> void:
	var rates := repair_rates(building)
	var hp: float = minf(building.max_hp-building.hp,rates.x*delta)
	if rates.y > 0.0:
		hp = minf(hp,maxf(0.0,economy.gold)/rates.y)
	if hp <= 0.0:
		return
	economy.gold -= hp*rates.y
	building.hp = minf(building.max_hp,building.hp+hp)
	building.repairing = true

# With `economy`, an assigned worker within BUILD_REACH repairs an operational
# building: a full repair takes half the build time and costs half
# the build cost, charged as the HP comes back; it pauses while gold runs out.
func step(delta: float, builders: Variant = null, economy = null) -> Array:
	var finished := []
	if delta <= 0.0 or not is_finite(delta):
		return finished
	if economy != null:
		_step_munitions(delta,economy)
	# Each stopped worker may attend exactly one assigned project. Vector positions
	# remain supported for isolated rule callers; each is consumed once per tick.
	var available: Array = [] if builders == null else builders.duplicate()
	for building: Dictionary in buildings.values():
		var work_delta := delta*staff_speed(building)
		if building.kind == "uav_factory" and building.build_remaining <= EPSILON and economy != null:
			_produce_uavs(building,work_delta,economy)
		elif building.kind == "basic_munitions_facility" and building.build_remaining <= EPSILON and economy != null:
			_produce_basic_ammo(building,work_delta*logistics_speed_scale(building),economy)
		var left := work_delta if building.build_remaining > EPSILON else work_delta*logistics_speed_scale(building)
		building["attended"] = builders == null
		var payer = economy # A visiting Bulldozer's home pays for its repair (user, 2026-11-25).
		for worker in available:
			var at: Vector2 = worker if worker is Vector2 else worker.position
			var assigned: bool = worker is Vector2 or worker.get("project","") == building.id
			if assigned and at.distance_to(building.position) <= BUILD_REACH:
				building.attended = true
				if worker is Dictionary and worker.get("economy") != null: payer = worker.economy
				available.erase(worker)
				break
		building["repairing"] = false
		if economy != null and builders != null and building.attended and building.build_remaining <= EPSILON and building.hp < building.max_hp:
			_repair(building,delta,payer)
		if building.build_remaining > EPSILON and not building.attended:
			continue
		if building.build_remaining > EPSILON:
			var built := minf(building.build_remaining,left)
			building.build_remaining -= built
			left -= built
			if building.build_remaining <= EPSILON:
				building.build_remaining = 0.0
				# A resource mine includes one Miner, free, the moment it is finished.
				var included: String = Data.BUILDINGS[building.kind].get("includes","")
				if included != "":
					finished.append({"building":building.id,"kind":building.kind,"product":included,"at":bay_point(building.kind,building.position),
						"rally":building.rally,"rally_set":false,"inputs":{},"free":true})
		while left > EPSILON and building.build_remaining == 0.0 and not building.queue.is_empty():
			var item: Dictionary = building.queue[0]
			var worked := minf(item.remaining,left)
			item.remaining -= worked
			left -= worked
			if item.remaining > EPSILON:
				break
			building.queue.pop_front()
			if item.product == UPGRADE:
				building[item.field] = int(item.level)
				continue
			var teams := int(Data.PRODUCTS[item.product].get("teams",1)) # 120 mm mortars: one item, two spawns sharing its price.
			for team in teams:
				finished.append({"building":building.id,"kind":building.kind,"product":item.product,"at":bay_point(building.kind,building.position),
					"rally":building.rally,"rally_set":building.rally_set,"inputs":item.get("inputs",{}) if team == 0 else {},
					"upgrade":item.get("upgrade",""),"training":item.get("training",0.0),"gold_cost":paid_cost(item)/teams,"personnel":int(item.get("personnel",0))/teams})
	return finished

func munitions_supply_running() -> bool:
	# Every local processor and its source facility must be operational.
	if not has_operational("oil_well") or not has_operational("refinery"):
		return false
	if not oil.components(self).any(func(g): return not g.wells.is_empty() and not g.refineries.is_empty()):
		return false
	for chain: Array in [["iron_mine","steel_mill",5.0],["rare_earth_mine","chip_factory",5.0]]:
		if not has_operational(chain[0]):
			return false
		if not has_operational(chain[1]):
			return false
	return true

func _step_munitions(delta: float, economy) -> void:
	var recipe := {"steel":int(Data.SETTINGS.get("munitions_steel",1)),"semiconductor_chips":int(Data.SETTINGS.get("munitions_chips",1)),"fuel":int(Data.SETTINGS.get("munitions_fuel",1))}
	var seconds: float = Data.SETTINGS.get("munitions_seconds",30.0)
	for building: Dictionary in buildings.values():
		if building.kind != "munitions_foundry" or not operational(building.id):
			continue
		building["munitions_running"] = _foundry_ready(building,recipe,economy)
		if not building.munitions_running:
			continue
		building["munitions_remaining"] = float(building.get("munitions_remaining",seconds))-delta*staff_speed(building)*logistics_speed_scale(building)
		while building.munitions_remaining <= EPSILON and _foundry_ready(building,recipe,economy):
			for good: String in recipe:
				if hauled and good != "fuel": # Fuel stays site-wide.
					Hauling.add_store(building,good,-int(recipe[good]))
				else:
					economy.spend_stockpile({good:recipe[good]})
			if hauled:
				building["output"] = Hauling.output(building)+1
			else:
				economy.add_stock("advanced_munitions",1)
			building.munitions_remaining += seconds
			if not _foundry_ready(building,recipe,economy):
				building.munitions_remaining = seconds
				break

# The player's Embassy that trade goods pass through; empty for instant stock or when there is none.
func trade_embassy() -> Dictionary:
	if not hauled:
		return {}
	var ids := buildings.keys()
	ids.sort()
	for id: String in ids:
		if buildings[id].kind == "embassy" and operational(id):
			return buildings[id]
	return {}

# A hauled foundry draws Steel and Chips from its store and pauses when its output is full.
func _foundry_ready(building: Dictionary, recipe: Dictionary, economy) -> bool:
	if hauled and Hauling.output(building) >= Hauling.output_cap():
		return false
	return recipe.keys().all(func(good):
		return int(Hauling.stored(building,good) if hauled and good != "fuel" else economy.stockpiles.get(good,0)) >= int(recipe[good]))

func kit_training_error(kit: String, unit_id: String, forces, gold: float, stockpiles: Dictionary = {}) -> String:
	if research != null and kit in ["javelin","sa7","jammer"] and not research.has("specialist"): return "Research Specialist Weapons"
	var unit: Dictionary = forces.controlled_units().get(unit_id,{})
	var label: String = forces.KITS[kit]
	if unit.has("equipment_order"): return "Equipment training in progress"
	if float(unit.get("training_remaining",0.0)) > EPSILON:
		return "Squad training in progress"
	if unit.is_empty() or unit.get("variant","") != "infantry":
		return "Only standard Infantry can equip %s" % label
	var other: String = forces.other_kit(unit,kit)
	if other != "":
		return "Cannot combine %s with %s" % [label,other]
	if forces.has_kit(unit,kit):
		return "%s already equipped" % label
	if float(unit.get(kit+"_training_remaining",0.0)) > EPSILON:
		return "%s training in progress" % label
	if unit.get("destination") != null:
		return "Stop the squad to rearm"
	if int(stockpiles.get("advanced_munitions",0)) < kit_munitions(kit):
		return "Needs 1 Advanced Munitions"
	if gold < kit_cost(kit):
		return "Needs %dg" % ceili(kit_cost(kit))
	if _nearest_javelin_barracks(unit.position) == "":
		return "Needs an operational Barracks within %d" % roundi(JAVELIN_RADIUS)
	return ""

func start_kit_training(kit: String, unit_id: String, forces, economy) -> String:
	var error := kit_training_error(kit,unit_id,forces,economy.gold,economy.stockpiles)
	if error != "":
		return error
	if not economy.spend(kit_cost(kit)):
		return "Needs %dg" % ceili(kit_cost(kit))
	if kit_munitions(kit) > 0:
		economy.spend_stockpile({"advanced_munitions":kit_munitions(kit)})
	var unit: Dictionary = forces.controlled_units()[unit_id]
	unit[kit+"_training_remaining"] = kit_seconds(kit)
	unit[kit+"_barracks"] = _nearest_javelin_barracks(unit.position)
	return ""

func step_kit_training(kit: String, delta: float, forces) -> void:
	if delta <= 0.0 or not is_finite(delta):
		return
	for unit: Dictionary in forces.controlled_units().values():
		var remaining := float(unit.get(kit+"_training_remaining",0.0))
		if remaining <= EPSILON:
			continue
		var barracks := _rearm_barracks(unit,kit+"_barracks")
		if barracks.is_empty() or barracks.kind not in REARM_KINDS or not operational(barracks.id):
			continue
		if unit.get("destination") != null or unit.position.distance_to(barracks.position) > JAVELIN_RADIUS:
			continue
		remaining = maxf(0.0,remaining-delta*staff_speed(barracks))
		unit[kit+"_training_remaining"] = remaining
		if remaining <= EPSILON:
			unit[kit+"_training_remaining"] = 0.0
			unit.erase(kit+"_barracks")
			if not forces.equip_kit(kit,unit.id):
				push_error("%s training completed for an ineligible unit: %s" % [forces.KITS[kit],unit.id])

func javelin_training_error(unit_id: String, forces, gold: float) -> String:
	return kit_training_error("javelin",unit_id,forces,gold)

func start_javelin_training(unit_id: String, forces, economy) -> String:
	return start_kit_training("javelin",unit_id,forces,economy)

func step_javelin_training(delta: float, forces) -> void:
	step_kit_training("javelin",delta,forces)

func sa7_training_error(unit_id: String, forces, gold: float, stockpiles: Dictionary = {}) -> String:
	return kit_training_error("sa7",unit_id,forces,gold,stockpiles)

func start_sa7_training(unit_id: String, forces, economy) -> String:
	return start_kit_training("sa7",unit_id,forces,economy)

func step_sa7_training(delta: float, forces) -> void:
	step_kit_training("sa7",delta,forces)

# This site's Barracks that a squad is rearming at, or {} when another site steps it or none is in reach. A squad
# whose Barracks was destroyed or decommissioned moves its paid rearm to another one in reach.
func _rearm_barracks(unit: Dictionary, key: String) -> Dictionary:
	var id: String = unit.get(key,"")
	if not ([self]+neighbours).any(func(site): return site.buildings.has(id)):
		id = _nearest_javelin_barracks(unit.position)
		if id != "":
			unit[key] = id
	return buildings.get(id,{})

# Any friendly Barracks trains kits (user, 2026-11-25; Barracks only again, 2026-11-28); the building's own site
# steps the training.
const REARM_KINDS := ["barracks"]
func _nearest_javelin_barracks(at: Vector2) -> String:
	var best := ""
	var nearest := JAVELIN_RADIUS
	for site in [self]+neighbours:
		for id: String in site.buildings:
			var building: Dictionary = site.buildings[id]
			if building.kind not in REARM_KINDS or not site.operational(id):
				continue
			var distance: float = at.distance_to(building.position)
			if distance <= nearest:
				best = id
				nearest = distance
	return best

static func uav_capacity(size: String) -> float:
	return maxf(1.0,Data.SETTINGS.get("uav_%s_per_min" % size,Data.DEFAULT_SETTINGS.get("uav_%s_per_min" % size,1.0)))

# Rates are desired whole UAVs/minute for one independent role pool at this factory.
func uav_allocation(id: String, role: String) -> Dictionary:
	var rates: Dictionary = buildings.get(id,{}).get("uav_allocation",{}).get(role,{"small":0,"medium":0,"large":0}).duplicate()
	if uav_import_locked and role == "isr": rates["small"] = 0
	return rates

static func uav_capacity_used(allocation: Dictionary) -> float:
	var used := 0.0
	for size: String in Data.UAV_SIZES:
		used += float(allocation.get(size,0))/uav_capacity(size)
	return used

# Allocation after raising `size` by one UAV/min (user, 2026-11-21): if the pool would overflow, take the
# capacity from the smaller sizes first (Small, then Medium for Large) instead of asking the player to lower
# them by hand. Empty when even that cannot make room.
static func raised_uav_allocation(allocation: Dictionary, size: String) -> Dictionary:
	var next := allocation.duplicate()
	next[size] = int(next.get(size,0))+1
	for smaller: String in Data.UAV_SIZES.slice(0,Data.UAV_SIZES.find(size)):
		while uav_capacity_used(next) > 1.0+EPSILON and int(next.get(smaller,0)) > 0:
			next[smaller] = int(next[smaller])-1
	return next if uav_capacity_used(next) <= 1.0+EPSILON else {}

# Raise one size by a UAV/min, shifting output down from smaller sizes if the pool is full. Error or "".
func raise_uav_allocation(id: String, role: String, size: String) -> String:
	var current := uav_allocation(id,role)
	var next := raised_uav_allocation(current,size)
	if next.is_empty(): return "Not enough %s manufacturing capacity" % ("ISR" if role == "isr" else "Attack")
	return set_uav_allocation(id,role,next)

func set_uav_allocation(id: String, role: String, allocation: Dictionary) -> String:
	if not buildings.has(id) or buildings[id].kind != "uav_factory": return "Not a UAV Factory"
	if not operational(id): return "Under construction"
	if role not in Data.UAV_ROLES: return "Unknown UAV role"
	var locked := uav_import_locked and role == "isr"
	if locked and float(allocation.get("small",0)) > 0.0: return "Meet the UAS Supplier first"
	var previous := uav_allocation(id,role)
	var rates := {"small":0,"medium":0,"large":0}
	for size in allocation:
		if size not in Data.UAV_SIZES: return "Unknown UAV size"
		var rate = allocation[size]
		if typeof(rate) not in [TYPE_INT,TYPE_FLOAT]: return "Use whole non-negative UAVs per minute"
		if not is_finite(float(rate)) or rate < 0 or float(rate) != floorf(float(rate)): return "Use whole non-negative UAVs per minute"
		if rate > maxf(uav_capacity(size),float(previous.get(size,0))): return "Not enough manufacturing capacity"
		if rate > 0 and Data.UAV_SIZES.find(size)+1 > int(buildings[id].get("uav_level",1)): return "Needs UAV Factory level %d" % (Data.UAV_SIZES.find(size)+1)
		rates[size] = int(rate)
	var used := uav_capacity_used(rates)
	if used > 1.0+EPSILON and used >= uav_capacity_used(previous)-EPSILON: return "Not enough %s manufacturing capacity" % ("ISR" if role == "isr" else "Attack")
	if locked: # Keep the waiting Small ISR rate for the unlock, as far as capacity still allows.
		var waiting := int(buildings[id].uav_allocation.get(role,{}).get("small",0))
		rates["small"] = mini(waiting,maxi(0,floori((1.0-used)*uav_capacity("small")+EPSILON)))
	buildings[id].uav_allocation[role] = rates
	return ""

# F6 may lower capacity beneath a saved allocation. Scale effective rates together
# until the player adjusts them, so tuning never grants excess manufacturing.
func uav_rates(id: String, role: String) -> Dictionary:
	var rates := uav_allocation(id,role)
	for size: String in Data.UAV_SIZES:
		if Data.UAV_SIZES.find(size)+1 > int(buildings[id].get("uav_level",1)): rates[size] = 0
	var scale := maxf(1.0,uav_capacity_used(rates))
	for size: String in Data.UAV_SIZES: rates[size] = float(rates[size])/scale*float(Data.SETTINGS.get("uav_production_scale",0.5))
	return rates

func _produce_uavs(building: Dictionary, delta: float, economy) -> void:
	for role: String in Data.UAV_ROLES:
		var rates := uav_rates(building.id,role)
		for size: String in Data.UAV_SIZES:
			if rates[size] <= 0.0: continue # Idle capacity earns no credit; partial units stay with their size.
			var key := Data.uav_stock_key(size,role)
			var progress_key := key+"_progress"
			# A hauled UAV Factory holds its output for collection and pauses a type that is full.
			var room := Hauling.uav_cap()-Hauling.held(building,key) if hauled else 1000000
			if room <= 0:
				continue
			var progress := float(building.get(progress_key,0.0))+delta*float(rates[size])/60.0
			var produced := floori(progress+EPSILON)
			if produced > 0:
				if hauled:
					Hauling.add_held(building,key,mini(produced,room))
				else:
					economy.add_stock(key,produced)
				progress -= produced
			building[progress_key] = maxf(0.0,progress)

func ammo_allocation(id: String) -> Dictionary:
	var raw: Variant = buildings.get(id,{}).get("ammo_allocation",DEFAULT_AMMO_ALLOCATION)
	if raw is Dictionary and not raw.is_empty():
		var out := {}
		var total := 0
		for good: String in Data.AMMO_GOODS:
			var v := maxi(0,int(raw.get(good,0)))
			out[good] = v
			total += v
		if total == 100:
			return out
	return DEFAULT_AMMO_ALLOCATION.duplicate()

func set_ammo_allocation(id: String, allocation: Dictionary) -> String:
	if not buildings.has(id) or buildings[id].kind != "basic_munitions_facility":
		return "Not a Basic Munitions Facility"
	for key in allocation:
		if key not in Data.AMMO_GOODS:
			return "Unknown ammo type"
	var out := {}
	var total := 0
	for good: String in Data.AMMO_GOODS:
		if not allocation.has(good):
			return "Ammo allocation must include all ammo types"
		var val = allocation[good]
		if typeof(val) not in [TYPE_INT,TYPE_FLOAT] or not is_finite(float(val)) or float(val) < 0.0 or float(val) != floorf(float(val)):
			return "Ammo shares must be whole non-negative numbers"
		var iv := int(val)
		out[good] = iv
		total += iv
	if total != 100:
		return "Ammo shares must sum to 100"
	buildings[id]["ammo_allocation"] = out
	return ""

func set_ammo_slider(id: String, good: String, share: int) -> String:
	if not buildings.has(id) or buildings[id].kind != "basic_munitions_facility":
		return "Not a Basic Munitions Facility"
	if good not in Data.AMMO_GOODS:
		return "Unknown ammo type"
	var target := clampi(share,0,100)
	var rem := 100-target
	var current := ammo_allocation(id)
	var others: Array[String] = []
	for g: String in Data.AMMO_GOODS:
		if g != good:
			others.append(g)
	var a := others[0]
	var b := others[1]
	var sum_others := int(current[a])+int(current[b])
	var va := rem/2 if sum_others <= 0 else clampi(roundi(float(rem)*float(current[a])/float(sum_others)),0,rem)
	var vb := rem-va
	var out := {}
	for g: String in Data.AMMO_GOODS:
		out[g] = target if g == good else (va if g == a else vb)
	buildings[id]["ammo_allocation"] = out
	return ""

func ammo_rates(id: String) -> Dictionary:
	var rates := {"ammo_bullets":0.0,"ammo_shells":0.0,"ammo_rockets":0.0}
	if not operational(id) or buildings[id].kind != "basic_munitions_facility":
		return rates
	var alloc := ammo_allocation(id)
	var defaults := {"ammo_bullets":3600.0,"ammo_shells":120.0,"ammo_rockets":240.0}
	for good: String in Data.AMMO_GOODS:
		rates[good] = (float(alloc[good])/100.0)*maxf(0.0,float(Data.SETTINGS.get("basic_"+good+"_per_min",defaults[good])))
	return rates

func _produce_basic_ammo(building: Dictionary, delta: float, economy) -> void:
	var rates := ammo_rates(building.id)
	for good: String in Data.AMMO_GOODS:
		var rate := float(rates[good])
		if rate <= 0.0:
			continue
		var room := Hauling.ammo_held_cap(good)-Hauling.held(building,good) if hauled else 100000000
		if room <= 0:
			continue
		var progress_key := good+"_progress"
		var progress := float(building.get(progress_key,0.0))+delta*rate/60.0
		var produced := floori(progress+EPSILON)
		if produced > 0:
			if hauled:
				Hauling.add_held(building,good,mini(produced,room))
			else:
				economy.add_stock(good,produced)
			progress -= produced
		building[progress_key] = maxf(0.0,progress)

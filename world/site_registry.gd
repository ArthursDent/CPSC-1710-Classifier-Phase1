extends RefCounted

# Site-local economies for the gated two-site development start. The world's economy, production,
# diplomacy and fuel references point at one record at a time: `activate` swaps them, so the existing
# rules and panels run unchanged for whichever site is paying. The simulation visits every record each
# tick; viewing a site never advances or suspends another. Deposits and the oil/pipe network are shared.
const Economy = preload("res://campaign/economy.gd")
const Fuel = preload("res://campaign/fuel.gd")
const Diplomacy = preload("res://campaign/diplomacy.gd")
const Production = preload("res://campaign/production.gd")
const OutpostCapture = preload("res://campaign/outpost_capture.gd")
const Map = preload("res://shared/two_site_map.gd")

var records := {} # site id -> {"economy","production","diplomacy","fuel"}, in fixed step order.
var active := ""
var buildings := {} # Every site's building records, for the simulation's sensors, targets and views.
# Project 1 (fronts start): the side's rear hub and both forward sites share one economy object, stepped once
# a tick (gold, income, population, imports); each location keeps its own buildings, trade and Fuel works.
var shared_economy := false
# Fronts start: every forward outpost on the map (both sides') -> OutpostCapture record (zone, owner, take timer).
# The enemy's outposts have records here too, empty and skipped until this side takes them.
var outposts := {}

# The fronts start adds the side's rear hub, first: Tab goes hub, north, south, then any enemy outpost taken.
static func site_ids(faction: String, template := "") -> Array:
	if template == "ridge_pass": return [faction+"_hub",faction+"_north",OutpostCapture.other(faction)+"_north"]
	if template == "" and Map.ridge_pass: return [faction+"_north"]
	if template == "fronts":
		var enemy := OutpostCapture.other(faction)
		return [faction+"_hub",faction+"_north",faction+"_south",enemy+"_north",enemy+"_south"]
	return [faction+"_north",faction+"_south"]

func side() -> String:
	return records.values()[0].diplomacy.side if not records.is_empty() else "blue"

# A location this side can use: every site outside the fronts start, otherwise one it holds (the hub always).
func holds(id: String) -> bool:
	return not outposts.has(id) or outposts[id].owner == side()

func add(id: String, economy, production, diplomacy, fuel) -> void:
	diplomacy.home_site_id = id
	records[id] = {"economy":economy,"production":production,"diplomacy":diplomacy,"fuel":fuel}

# Link the records to each other and to the movement/combat simulation.
func attach(forces) -> void:
	forces.site_economies = {}
	forces.site_productions = {}
	forces.site_fuel = {}
	forces.linked_buildings = []
	var team: Dictionary = records.values()[0].diplomacy.team # Agreements and advisors are team-wide.
	for id: String in records:
		records[id].diplomacy.team = team
		var production = records[id].production
		production.research = forces.research[production.side]
		production.neighbours = records.keys().filter(func(other): return other != id).map(func(other): return records[other].production)
		forces.site_economies[id] = records[id].economy
		forces.site_productions[id] = production
		forces.site_fuel[id] = {"seconds":0.0,"empty":false}
		forces.linked_buildings.append(production.buildings)

func release() -> void:
	# Production neighbours form a reference cycle; break it before scene teardown
	# or replacing a loaded scenario so the shared oil/research objects can free.
	for record: Dictionary in records.values():
		record.production.neighbours.clear()
		record.production.commander_check = Callable()

static func detach(game) -> void:
	if game.registry != null: game.registry.release()
	game.forces.site_economies = {}
	game.forces.site_productions = {}
	game.forces.site_fuel = {}
	game.forces.linked_buildings = []
	game.production_view.production.neighbours = []
	game.diplomacy.home_site_id = ""

func activate(game, id: String) -> void:
	var record: Dictionary = records[id]
	active = id
	game.economy = record.economy
	game.production_view.production = record.production
	record.production.research = game.forces.research[record.diplomacy.side]
	game.diplomacy = record.diplomacy
	game.fuel = record.fuel
	game.forces.home_site_id = id
	if game.player_side() == "red": game.forces.red_drone_economy = record.economy
	else: game.forces.drone_economy = record.economy

# Rebuilt in place: the simulation holds a reference to this dictionary.
func refresh_buildings() -> void:
	buildings.clear()
	for id: String in records:
		buildings.merge(records[id].production.buildings)

# Fronts start: forward outposts this side holds (slice 3a: by taking, not by its buildings standing).
func held_outposts() -> int:
	return OutpostCapture.held(outposts,side())

func owner_of(building_id: String) -> String:
	for id: String in records:
		if records[id].production.buildings.has(building_id): return id
	return ""

static func economy_state(economy) -> Dictionary:
	return {"gold":economy.gold,"income":economy.income_per_minute,"epoch":economy._epoch_remaining,
		"stockpiles":economy.stockpiles.duplicate(true),"population":economy.population,"working_age":economy.working_age,"subsidize_remaining":economy.subsidize_remaining,"miners_bought":economy.miners_bought}

static func restore_economy(economy, saved: Dictionary) -> void:
	economy.gold = saved.gold
	economy.income_per_minute = saved.income
	economy._epoch_remaining = saved.epoch
	economy.stockpiles = saved.stockpiles.duplicate(true)
	economy.population = float(saved.population)
	economy.working_age = float(saved.get("working_age",150.0))
	economy.subsidize_remaining = float(saved.get("subsidize_remaining",0.0))
	economy.miners_bought = int(saved.miners_bought)

# The active site is stored in the save's ordinary top-level fields; this holds the others.
func export_state(fuel_state: Dictionary) -> Dictionary:
	var others := {}
	for id: String in records:
		if id == active: continue
		var record: Dictionary = records[id]
		others[id] = {"economy":economy_state(record.economy),"production":record.production.export_state(),
			"diplomacy":record.diplomacy.export_state(),"fuel":record.fuel.export_state()}
	return {"active":active,"others":others,"fuel":fuel_state.duplicate(true),"shared_economy":shared_economy,"outposts":outposts.duplicate(true)}

static func error(value: Variant, faction: String, template := "") -> String:
	if not value is Dictionary or value.get("active","") not in site_ids(faction,template): return "Save is missing its site registry"
	for id: String in site_ids(faction,template):
		if id == value.active: continue
		var record: Variant = value.get("others",{}).get(id)
		if not record is Dictionary or ["economy","production","diplomacy","fuel"].any(func(key): return not record.has(key)):
			return "Save is missing site %s" % id
	return ""

# Fresh records for a load; `restore_others` fills the inactive ones and the ordinary load fills the active one.
static func blank(game, faction: String, template := ""):
	var registry = load("res://world/site_registry.gd").new()
	var oil := Production.OilNetwork.new()
	registry.shared_economy = template in ["fronts","ridge_pass"]
	var shared := Economy.new()
	for id: String in site_ids(faction,template):
		var production := Production.new()
		production.oil = oil
		var diplomacy := Diplomacy.new()
		diplomacy.side = faction
		registry.add(id,shared if registry.shared_economy else Economy.new(),production,diplomacy,Fuel.new())
	registry.attach(game.forces)
	return registry

func restore_others(state: Dictionary) -> void:
	for id: String in state.others:
		var saved: Dictionary = state.others[id]
		var record: Dictionary = records[id]
		restore_economy(record.economy,saved.economy)
		record.production.import_state(saved.production)
		record.diplomacy.import_state(saved.diplomacy)
		record.fuel.import_state(saved.fuel)
	outposts = state.get("outposts",{}).duplicate(true)
	refresh_buildings()

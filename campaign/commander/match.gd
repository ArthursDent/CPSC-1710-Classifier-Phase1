extends RefCounted

# A headless commander match (planning/enemy-commander.md):
# observation -> commander -> structured order -> simulation -> outcome.
#
# Scenarios:
# - "probe" (slice 1): a fixed red force (a scout technical and two rifle formations)
#   against the blue starting base and force. No economy.
# - "economy" (slice 2): red has a base in the east (Barracks, Vehicle Factory, Gold Mine,
#   Construction Center, UAV Factory), two red deposits, Miners that haul gold, and
#   build_unit over the player's full catalogue. Blue earns income and its scripted
#   defender replaces losses. Ends when either base is destroyed, or at the time limit.
#
# Red is driven by a decision provider (scripted commander or replay); blue by the
# scripted defender or by replayed blue orders. Fixed 1/60 s steps, built-in balance
# values (not the workbook) and one seed make a match reproducible. Every decision is
# recorded with what red knew, what it could do, what it chose and what happened;
# full state goes to the evaluation record only.

const DroneTech = preload("res://campaign/drone_tech.gd")
const Forces = preload("res://campaign/forces.gd")
const Production = preload("res://campaign/production.gd")
const HardOil = preload("res://campaign/commander/hard_oil.gd")
const Economy = preload("res://campaign/economy.gd")
const Mining = preload("res://campaign/mining.gd")
const Diplomacy = preload("res://campaign/diplomacy.gd")
const FuelRules = preload("res://campaign/fuel.gd")
const Data = preload("res://campaign/production_data.gd")
const Knowledge = preload("res://campaign/commander/knowledge.gd")
const Orders = preload("res://campaign/commander/orders.gd")
const ScriptedProvider = preload("res://campaign/commander/scripted_commander.gd")
const Recorder = preload("res://campaign/commander/recorder.gd")
const BlueDefender = preload("res://campaign/commander/blue_defender.gd")
const WorldSave = preload("res://world/world_save.gd")
const World = preload("res://shared/world.gd")
const TerrainSeed = preload("res://shared/terrain_seed.gd")
const SpatialCapture = preload("res://campaign/commander/spatial_capture.gd")
var capture_spatial := false

const TICKS_PER_SECOND := 60
const DECISION_TICKS := 600 # 10 s of simulation time.
const EVENT_GAP_TICKS := 60 # Event decisions at most once per second.
const BLUE_TICKS := 120 # The scripted defender looks every 2 s.
const KNOWLEDGE_TICKS := 30 # Red looks every 0.5 s.
const OUTCOME_TICKS := 600
const TIME_LIMITS := {"probe":60*480,"economy":60*900,"fronts":60*86400}
const HOME_REACH := 15.0
const BASE := Vector2(212,321) # The blue base objective: the centre of the starting buildings.
const RED_HOME := Vector2(890,290)
const BLUE_FORCE := [["infantry",Vector2(196,257)],["technical",Vector2(291,302)]]
const BLUE_BUILDINGS := [["barracks",Vector2(202,315)],["vehicle_factory",Vector2(222,315)],["construction_center",Vector2(212,333)]]
const OBJECTIVES := [{"id":"enemy_base","kind":"base","position":BASE}]
# Slice 1: plain enemy formations.
const PROBE_FORCE := [["technical",Vector2(900,290)],["rifle",Vector2(900,250)],["rifle",Vector2(900,330)]]
# Slice 2: sheet formations, a base and deposits (open ground east of the Stonecross woods).
const RED_FORCE := [["technical",Vector2(895,280)],["infantry",Vector2(895,300)],["miner",Vector2(905,330)]]
const RED_BUILDINGS := [["barracks",Vector2(915,240)],["vehicle_factory",Vector2(915,265)],["gold_mine",Vector2(915,335)],
	["construction_center",Vector2(940,290)],["uav_factory",Vector2(940,320)],["embassy",Vector2(940,255)]]
# Named defensive sites for red engineer works: a line one cell west of red home, with
# the gap at home open (walls at the ends, bunkers either side of the gap).
const RED_SITES := [{"id":"north_wall","position":Vector2(870,250),"works":["wall"]},{"id":"north_bunker","position":Vector2(870,270),"works":["bunker"]},
	{"id":"south_bunker","position":Vector2(870,310),"works":["bunker"]},{"id":"south_wall","position":Vector2(870,330),"works":["wall"]}]
# Chain provided by the "air_base" option (offsets from RED_HOME): Iron Mine -> Steel Mill, Oil Well -> Refinery.
# Every building a commander may construct with a Bulldozer (build_structure); one of each per side.
const STRUCTURE_KINDS := ["barracks","gold_mine","vehicle_factory","basic_munitions_facility","embassy","uav_factory","artillery_factory","iron_mine","steel_mill",
	"rare_earth_mine","chip_factory","oil_well","refinery","munitions_foundry","antiair_battery","helo_factory","air_factory","research_facility"]
# Matched experiment starting conditions (user, 2026-11-19), applied identically to both sides. Every side also has its
# Construction Center; "current" is the normal new-game start (starting_gold setting, one infantry, one Bulldozer).
const CONDITIONS := {
	"current": {"gold":-1.0,"buildings":[],"units":{"infantry":1,"bulldozer":1}},
	"accelerated": {"gold":1000.0,"buildings":["barracks","gold_mine","vehicle_factory"],
		"units":{"miner":1,"bulldozer":2,"technical":2,"infantry":2}},
	"advanced": {"gold":2000.0,"buildings":["barracks","gold_mine","oil_well","refinery","rare_earth_mine","chip_factory","uav_factory"],
		"units":{"miner":2,"bulldozer":2,"drone_infantry":4,"infantry":4,"technical":2,"engineer_technical":2}},
	# Real trade-offs (user, 2026-11-19): 700 gold buys one path, not all of them: economy (Gold Mine 250 + Miners 100 each),
	# military (Barracks 200 + Vehicle Factory 500) or tech (UAV Factory 250 + Barracks 200 + Drone Infantry 75 each).
	"contested": {"gold":700.0,"buildings":[],"units":{"infantry":2,"bulldozer":1}},
}
# Scheduled scenario events (user, 2026-11-19), on with config "schedule": true. Times are simulation seconds.
# Raids: each side commanded by the scripted commander gets a free probing force at its home that attacks the enemy
# base; the other side learns of it only through its own sight. Expansions: neutral resource sites open at
# EXPANSION_OPENS (announced to both sides in advance); units standing at an open site with no enemy within
# EXPANSION_CONTEST capture it in EXPANSION_CAPTURE seconds, and the owner earns its yield (per second, raised by
# economy workers like every resource). Sites are placed along the line between the bases ("axis" 0 = blue home,
# 1 = red home; "offset" sideways, negative = north) and mirrored, so the safe ones near each home are poor and
# the rich ones sit in the contested middle.
# Weakened (user, 2026-11-19) after the first version ended a bare-start mock match by ~180 s, before expansions open.
const RAIDS := [{"at":120.0,"force":{"infantry":1,"technical":1}},{"at":400.0,"force":{"infantry":2,"technical":1,"anti_armor":1}}]
const EXPANSION_OPENS := 300.0
const EXPANSION_CAPTURE := 20.0
const EXPANSION_REACH := 12.0
const EXPANSION_CONTEST := 40.0
const EXPANSIONS := [
	{"id":"gold-west","resource":"gold","axis":0.22,"offset":-95.0,"yield":{"gold":0.75}},
	{"id":"gold-east","resource":"gold","axis":0.78,"offset":-95.0,"yield":{"gold":0.75}},
	{"id":"oil-north","resource":"oil","axis":0.5,"offset":-110.0,"yield":{"gold":1.5,"fuel":0.2}},
	{"id":"rare-earth-south","resource":"rare_earth","axis":0.5,"offset":110.0,"yield":{"gold":1.5,"semiconductor_chips":0.1}},
]
const CC_POSITIONS := {"blue":Vector2(212,333),"red":Vector2(940,290)}
const STRUCTURE_OFFSETS := {"steel_mill":Vector2(75,100),"refinery":Vector2(75,135),"helo_factory":Vector2(-35,-60),"iron_mine":Vector2.ZERO,"oil_well":Vector2.ZERO}
const RED_AIR_CHAIN := [["iron_mine",Vector2(40,100)],["steel_mill",Vector2(75,100)],["oil_well",Vector2(40,135)],["refinery",Vector2(75,135)]]
const AIR_START_FUEL := 200
const AIR_START_STEEL := 4
const RED_DEPOSITS := [["RED-1",Vector2(890,360)],["RED-2",Vector2(830,385)],["RED-3",Vector2(830,195)]] # Three, like blue's central deposits.
# Blue's economy in the economy scenario: a Gold Mine on its central deposits and a Miner.
const BLUE_ECONOMY_BUILDINGS := [["gold_mine",Vector2(262,333)]]
const BLUE_ECONOMY_FORCE := [["miner",Vector2(262,350)]]
const BLUE_MIX := {"miner":2,"infantry":3,"technical":1,"anti_armor":1}
const RED_START_GOLD := 600.0
const BLUE_START_GOLD := 600.0

var air_base := false
var condition := "" # a CONDITIONS key: both sides start identically (experiments)
var fixed_interval := false # true: decisions only every DECISION_TICKS, no event-triggered decisions
var win_rule := "" # "construction_center": a side loses when its Construction Center is destroyed
var blue_provider = null # a decision provider for blue (scripted or external); null keeps the scripted defender
var schedule := false # true: RAIDS and EXPANSIONS happen at their fixed times
var terrain_seed := -1 # >= 0: seeded mirrored woods and hills (shared/terrain_seed.gd); -1: the drawn map
var terrain := {} # the seeded layout, for the manifest
var expansions: Array = [] # {"id","resource","position","yield","open","owner","capture","capture_side","accrued","known"}
var _raids_done := 0
var _spawned := {"red":0,"blue":0} # Free scenario units (raids), for the loss count.
var blue_orders := Orders.new()
var blue_knowledge := Knowledge.new()
var blue_decision := 0
var _blue_events: Array = []
var _blue_ids: Array = []
var scenario := "probe"
var time_limit_ticks := 0
var match_id := ""
var match_seed := 1
var provider # decide(observation, actions, context) -> {"orders","annotation"}
var blue_replay = null # a replay provider for blue, or null for the scripted defender
var forces: Forces # A live commander uses the world's; Forces.new() would clear that world's roads and pipes.
var production := Production.new() # blue
var red_production := Production.new()
var blue_economy := Economy.new()
var red_economy := Economy.new()
var mining := Mining.new()
var red_diplomacy := Diplomacy.new()
var blue_diplomacy = null
var knowledge := Knowledge.new()
var orders := Orders.new()
var defender: BlueDefender
var recorder: Recorder = null
var tick := 0
var decision := 0
var hashes: Array = [] # [tick, hash] at every decision point
var result := ""
var human_mode := false
var replay_mismatches: Array = [] # Replays only: decisions that fell on a different tick than recorded.
var _last_decision_tick := -100000
var _next_scheduled_tick := 0 # Review K1: the next multiple of DECISION_TICKS; the live world steps several ticks a frame.
var _pending_events: Array = []
var _red_ids: Array = []
var _start_counts := {}
var _built := {"red":0,"blue":0}

func _init(config: Dictionary) -> void:
	capture_spatial = bool(config.get("capture_spatial",false))
	scenario = config.get("scenario","probe")
	air_base = bool(config.get("air_base",false))
	condition = str(config.get("condition",""))
	fixed_interval = bool(config.get("fixed_interval",false))
	win_rule = str(config.get("win",""))
	schedule = bool(config.get("schedule",false)) and scenario == "economy"
	blue_provider = config.get("blue_provider",null)
	if blue_provider != null:
		blue_orders.faction = "blue"
		blue_knowledge.side = "blue"
	time_limit_ticks = roundi(float(config.get("time_limit",TIME_LIMITS[scenario]/float(TICKS_PER_SECOND)))*TICKS_PER_SECOND)
	match_id = config.get("match_id","match")
	match_seed = int(config.get("seed",1))
	provider = config.provider
	if "match_id" in provider:
		provider.match_id = match_id if blue_provider == null else match_id+"/red" # The external provider keys the model's memory by match.
	if blue_provider != null and "match_id" in blue_provider:
		blue_provider.match_id = match_id+"/blue"
	blue_replay = config.get("blue_replay",null)
	human_mode = config.has("world")
	if human_mode:
		var game = config.world
		forces = game.forces
		production = game.production_view.production
		blue_economy = game.economy
		mining = game.mining
		blue_diplomacy = game.diplomacy
	else:
		forces = Forces.new()
	# Headless matches need this too, or research-gated products never unlock for commanders.
	production.research = forces.research[forces.controlled_side]
	red_production.research = forces.research.red
	forces.theatre = true
	forces.set_drone_economy(blue_economy)
	forces.combat_rng.seed = match_seed
	if not human_mode: TerrainSeed.reset() # Oil is placed by terrain, so drop the last match's woods first.
	if scenario != "fronts": # The fronts start keeps the world's oil and pipes (fronts_commander.gd).
		production.oil.reseed(match_seed)
		red_production.oil.reseed(match_seed)
	# Woods and hills are global: every match sets them, so a seeded map never carries over.
	terrain_seed = int(config.get("terrain_seed",-1)) if not human_mode else -1
	if terrain_seed >= 0:
		terrain = TerrainSeed.apply(terrain_seed,BASE,RED_HOME,_terrain_keep_out())
		if terrain.is_empty():
			push_error("Commander match: no valid terrain layout for seed %d; using the drawn map" % terrain_seed)
	elif not human_mode:
		TerrainSeed.reset()
	if not human_mode and condition == "":
		for spec: Array in BLUE_FORCE:
			forces.add_product(spec[0],spec[1])
		for spec: Array in BLUE_BUILDINGS:
			production.add_building(spec[0],spec[1],true)
	forces.set_world_buildings(production.buildings)
	if scenario == "economy" and condition != "":
		_set_up_condition()
	elif scenario == "economy":
		_set_up_red_economy()
	elif scenario == "fronts":
		pass # Red's side is already on the map (two_site_start.gd); fronts_commander.gd adopts it.
	else:
		var number := 1
		for spec: Array in PROBE_FORCE:
			var unit: Dictionary = forces._unit("E-%02d" % number,spec[0],spec[1])
			forces._enemies[unit.id] = unit
			number += 1
	if schedule:
		_set_up_expansions()
	if bool(config.get("fire_support_start",false)):
		for side in ["red","blue"]:
			var home: Vector2 = RED_HOME if side == "red" else BASE
			var other: Vector2 = BASE if side == "red" else RED_HOME
			var rear := home+other.direction_to(home)*18.0
			for spec in [["artillery_105",rear+Vector2(0,15)],["drone_infantry",rear-Vector2(0,15)]]:
				if side == "red": forces.add_enemy_product(spec[0],spec[1])
				else: forces.add_product(spec[0],spec[1])
			var economy = red_economy if side == "red" else blue_economy
			economy.stockpiles.uas_small_isr = int(economy.stockpiles.get("uas_small_isr",0))+3
	forces._update_observations()
	defender = BlueDefender.new(BASE,forces,BLUE_MIX if scenario == "economy" else {})
	_red_ids = _red_units().keys()
	_blue_ids = _red_units("blue").keys()
	_start_counts = {"red":_red_ids.size(),"blue":forces._units.size(),"red_hp":_hp(_red_units()),"blue_hp":_hp(forces._units)}
	if config.get("record",false) and not OS.has_feature("commercial"):
		recorder = Recorder.new()
		if not recorder.open(match_id,manifest(config)):
			push_error("Commander match: cannot write %s" % match_id)
			recorder = null

# Places scripted setup relies on: homes and their building/unit ground, every deposit, defensive sites (both
# sides), the nominal expansion sites and the oil reservoirs near each base. [[point, radius], ...]
func _terrain_keep_out() -> Array:
	var out := [[BASE,90.0],[RED_HOME,90.0],[CC_POSITIONS.blue,40.0],[CC_POSITIONS.red,40.0]]
	for deposit: Dictionary in mining.deposits:
		out.append([deposit.position,18.0])
	for spec: Array in RED_DEPOSITS:
		out.append([spec[1],18.0])
	for site: Dictionary in RED_SITES:
		out.append([site.position,15.0])
		out.append([BASE+Vector2(RED_HOME.x-site.position.x,site.position.y-RED_HOME.y),15.0])
	for spec: Dictionary in EXPANSIONS:
		out.append([_expansion_anchor(spec),30.0])
	for reservoir: Dictionary in production.oil.reservoirs+red_production.oil.reservoirs:
		if reservoir.position.distance_to(BASE) < 250.0 or reservoir.position.distance_to(RED_HOME) < 250.0:
			out.append([reservoir.position,18.0])
	return out

func _set_up_red_economy() -> void:
	blue_economy.gold = BLUE_START_GOLD
	for spec: Array in BLUE_ECONOMY_BUILDINGS:
		production.add_building(spec[0],spec[1],true)
	for spec: Array in BLUE_ECONOMY_FORCE:
		forces.add_product(spec[0],spec[1])
	red_economy.gold = RED_START_GOLD
	forces.red_drone_economy = red_economy
	red_economy.income_per_minute = 0.0 # Red earns only from its Gold Mine and Miners.
	# Red imports Steel and the rest through its Embassy under the player's rules.
	red_diplomacy.side = "red"
	red_production.id_prefix = "R"
	for spec: Array in RED_BUILDINGS:
		var id: String = red_production.add_building(spec[0],spec[1],true)
		red_production.buildings[id].rally = RED_HOME
		red_production.buildings[id].rally_set = true
		forces.add_enemy_structure(red_production.buildings[id])
	if air_base:
		# The supply chain an aircraft factory needs. Red has no Bulldozer, Iron/Oil logistics or pipes yet, so the scenario provides it;
		# the commander builds the Helo Factory itself. Fuel for the air wing comes from the shared stock.
		for spec: Array in RED_AIR_CHAIN:
			var at := _open_near(red_production,RED_HOME+spec[1])
			var chain_id: String = red_production.add_building(spec[0],at,true)
			red_production.buildings[chain_id].rally = RED_HOME
			forces.add_enemy_structure(red_production.buildings[chain_id])
		red_economy.stockpiles.fuel = AIR_START_FUEL
		red_economy.stockpiles.steel = maxi(int(red_economy.stockpiles.steel),AIR_START_STEEL)
	elif scenario == "economy":
		for reservoir: Dictionary in red_production.oil.reservoirs:
			if reservoir.position.distance_to(RED_HOME) < 250.0:
				reservoir.known = true # Oil reservoirs near each base are public map features, like deposits.
	for spec: Array in RED_DEPOSITS:
		mining.deposits.append({"id":spec[0],"district":"central","position":spec[1],"owner":"red","capture":0.0})
	for spec: Array in RED_FORCE:
		forces.add_enemy_product(spec[0],spec[1])
	red_diplomacy.initialize_trucks(forces)

func manifest(config: Dictionary) -> Dictionary:
	return {"match_id":match_id,"scenario":scenario,"seed":match_seed,"map":"theatre (Stonecross outpost)","map_seed":match_seed,
		"game_version":str(ProjectSettings.get_setting("application/config/version","dev")),
		"save_version":WorldSave.VERSION,"balance":"built-in defaults",
		"tick_seconds":1.0/TICKS_PER_SECOND,"decision_seconds":DECISION_TICKS/float(TICKS_PER_SECOND),
		"time_limit":time_limit_ticks/float(TICKS_PER_SECOND),
		"commander":provider.describe(),"blue":{"id":"human","input_format":"UI events and world checkpoints"} if human_mode else (blue_provider.describe() if blue_provider != null else (blue_replay.describe() if blue_replay != null else defender.describe())),
		"mode":"live" if human_mode else "headless","air_base":air_base,"condition":condition,"fixed_interval":fixed_interval,"win":win_rule,
		"terrain":{"seed":terrain_seed,"attempt":terrain.get("attempt",-1),"groves":terrain.get("groves",[]),"hills":terrain.get("hills",[])} if not terrain.is_empty() else {"seed":-1,"map":"drawn"},
		"schedule":{"raids":RAIDS,"raiders":_raiders(),"expansion_opens":EXPANSION_OPENS,"expansion_capture":EXPANSION_CAPTURE,
			"expansions":expansions.map(func(x): return {"id":x.id,"resource":x.resource,"position":x.position,"yield":x.yield})} if schedule else {},
		"condition_spec":CONDITIONS.get(condition,{}),
		"red_force":RED_FORCE if scenario == "economy" else PROBE_FORCE,"red_buildings":RED_BUILDINGS if scenario == "economy" else [],
		"red_deposits":RED_DEPOSITS if scenario == "economy" else [],"red_sites":RED_SITES if scenario == "economy" else [],"red_start_gold":RED_START_GOLD if scenario == "economy" else 0.0,
		"blue_force":BLUE_FORCE+(BLUE_ECONOMY_FORCE if scenario == "economy" else []),
		"blue_buildings":BLUE_BUILDINGS+(BLUE_ECONOMY_BUILDINGS if scenario == "economy" else []),"objectives":OBJECTIVES,
		"schema_version":Recorder.SCHEMA_VERSION,"replay_of":config.get("replay_of",""),"recorded_at":Time.get_datetime_string_from_system(true),
		"capture_spatial":capture_spatial,"fire_support_start":bool(config.get("fire_support_start",false)),"collection":config.get("collection",{})}

func time() -> float:
	return tick/float(TICKS_PER_SECOND)

# Play to the end. Returns {"result", "decisions", "hashes", "time", "built", "replay_mismatches"}.
func run() -> Dictionary:
	knowledge.update(forces,time())
	while result == "":
		_step()
	_outcome(true)
	if recorder != null:
		recorder.close()
	return {"result":result,"decisions":decision,"hashes":hashes,"time":time(),"built":_built.duplicate(),"replay_mismatches":replay_mismatches}

func _step() -> void:
	if schedule:
		_scheduled_events()
	_red_turn()
	_blue()
	if tick % OUTCOME_TICKS == 0:
		_outcome(false)
	_check_end()
	if result != "":
		return
	var delta := 1.0/TICKS_PER_SECOND
	if scenario == "economy":
		_step_economy(delta)
	if schedule:
		_step_expansions(delta)
	forces.step(delta)
	tick += 1

func _red_turn() -> void:
	if tick % KNOWLEDGE_TICKS == 0:
		for id: String in knowledge.update(forces,time()):
			_pending_events.append({"kind":"first_contact","id":id,"time":time()})
	orders.track(forces,time())
	for event: Dictionary in orders.drain_events():
		_record("execution",event)
		_pending_events.append({"kind":"order_"+event.status,"order":event.order,"type":event.type,"time":event.time})
	for id: String in _red_ids:
		if not forces._enemies.has(id):
			_pending_events.append({"kind":"unit_lost","id":id,"time":time()})
	_red_ids = _red_units().keys()
	for id: String in red_production.buildings.keys():
		if not forces._enemies.has(id):
			var dead_workers := int(red_production.buildings[id].get("workers",red_production.staff_required()))
			red_economy.population = maxf(float(red_economy.working_age_count()),red_economy.population-float(dead_workers))
			red_production.buildings.erase(id)
			orders.building_lost(id,time())
			_pending_events.append({"kind":"building_lost","id":id,"time":time()})
	var scheduled := tick >= _next_scheduled_tick
	if scheduled: _next_scheduled_tick = (tick/DECISION_TICKS+1)*DECISION_TICKS
	var by_event := not fixed_interval and not _pending_events.is_empty() and tick-_last_decision_tick >= EVENT_GAP_TICKS
	if scheduled or by_event:
		_decide("tick" if scheduled else "event")

# Income, Miners and both sides' production queues.
func _step_economy(delta: float) -> void:
	if not human_mode:
		blue_economy.step(delta,production)
		mining.step(delta,forces,production,blue_economy,"blue")
	if condition != "" or scenario == "fronts":
		red_economy.step(delta,red_production) # Matched start and fronts: red earns the same base income as blue.
	else:
		red_economy.step_population(delta,red_production) # Red earns no base income, but its population grows like blue's.
	mining.step(delta,forces,red_production,red_economy,"red")
	for notice: String in red_diplomacy.step(delta,forces,red_economy,red_production):
		_pending_events.append({"kind":"trade","notice":notice,"time":time()})
	for done: Dictionary in red_production.step(delta,_builders("red"),red_economy):
		var id := forces.add_enemy_product(done.product,done.at)
		if id == "":
			red_production.refund(done.building,done,red_economy) # No room to deploy: refunded, as in the player's world.
			continue
		if red_production.home_site_id != "": forces._enemies[id]["home_site_id"] = red_production.home_site_id
		_built.red += 1
		if done.product == "miner":
			forces._enemies[id]["resource"] = Mining.resource_of_mine(done.get("kind","gold_mine")) # As the world's: mined by its Mine's resource.
		if not (forces._enemies[id].get("miner",false) or forces._enemies[id].get("aircraft",false)): # Aircraft wait on the pad.
			forces._assign_route(forces._enemies[id],_red_rally(done.rally,id))
		orders.unit_built(done.building,id,time())
		_pending_events.append({"kind":"unit_built","id":id,"product":done.product,"time":time()})
	if human_mode:
		return
	if blue_diplomacy != null:
		for notice: String in blue_diplomacy.step(delta,forces,blue_economy,production):
			_blue_events.append({"kind":"trade","notice":notice,"time":time()})
	for done: Dictionary in production.step(delta,_builders("blue") if blue_provider != null else null,blue_economy):
		var id := forces.add_product(done.product,done.at)
		if id == "":
			production.refund(done.building,done,blue_economy)
			continue
		_built.blue += 1
		if done.product == "miner":
			forces._units[id]["resource"] = Mining.resource_of_mine(done.get("kind","gold_mine"))
		if not (forces._units[id].get("aircraft",false) or forces._units[id].get("miner",false) and blue_provider != null):
			forces.submit_move(id,done.rally)
		if blue_provider != null:
			blue_orders.unit_built(done.building,id,time())
			_blue_events.append({"kind":"unit_built","id":id,"product":done.product,"time":time()})
		else:
			defender.posts[id] = done.rally

# A side's Bulldozers standing at the building they were sent to build; the production step advances only those projects.
func _builders(side := "red") -> Array:
	var workers := []
	var producer = red_production if side == "red" else production
	var issued = orders if side == "red" else blue_orders
	for unit: Dictionary in (forces._enemies if side == "red" else forces._units).values():
		var project: String = unit.get("build_project","")
		if project == "":
			continue
		if not producer.buildings.has(project) or producer.operational(project):
			if producer.buildings.has(project) and unit.destination == null:
				var completed: Dictionary = producer.buildings[project]
				forces._assign_route(unit,Production.bay_point(completed.kind,completed.position))
			unit["build_project"] = ""
			issued.structure_ended(project,"completed" if producer.buildings.has(project) else "interrupted","" if producer.buildings.has(project) else "building destroyed",time())
		elif unit.destination == null:
			workers.append({"position":unit.position,"project":project})
	return workers

# Red mobile formations (not its buildings).
# Where a new Red unit goes from its factory's rally point (the fronts commander spreads them as the world does Blue's).
func _red_rally(rally: Vector2, _id: String) -> Vector2:
	return rally

func _red_units(side := "red") -> Dictionary:
	var out := {}
	var roster: Dictionary = forces._enemies if side == "red" else forces._units
	for id: String in roster:
		if not roster[id].get("structure",false):
			out[id] = roster[id]
	return out

# ---------------------------------------------------------------- red decisions

# Whether decisions need replay fingerprints and the full prompt fields; headless matches always do (replays compare hashes).
func _recording() -> bool:
	return true

func observation(side := "red", faction_knowledge = null, faction_orders = null) -> Dictionary:
	var view := {}
	for part: String in _observation_parts(): _observe(part,view,side,faction_knowledge,faction_orders)
	_finish_observation(view,side)
	return view

# Map-specific additions once every part is in: override this, not observation(), so staged decisions get them too.
func _finish_observation(_view: Dictionary, _side: String) -> void:
	pass

# The observation's parts, in order: the live world builds one per step, each reading the world as it is then.
func _observation_parts() -> Array:
	return ["units","economy","oil","structures","research"]

func _observe(part: String, view: Dictionary, side: String, faction_knowledge = null, faction_orders = null) -> void:
	var known = knowledge if faction_knowledge == null else faction_knowledge
	if part == "economy":
		view.own.economy = _economy_part(part,{},side)
		view.own.sites = _red_sites(side)
		view.expansions = _expansion_view(side)
		if capture_spatial:
			view["spatial"] = SpatialCapture.capture(forces,known,time(),tick)
		return
	if part in ECONOMY_PARTS:
		_economy_part(part,view.own.economy,side)
		return
	var issued = orders if faction_orders == null else faction_orders
	var units := []
	# Scripted commanders never read the prompt-only fields added below.
	var prompt := _recording() or not ((provider if side == "red" else blue_provider) is ScriptedProvider)
	for unit: Dictionary in _red_units(side).values():
		var role := "combat"
		if unit.kind == "delivery_truck" or unit.get("cargo_truck",false):
			role = "truck"
		elif unit.get("miner",false):
			role = "miner"
		elif unit.get("builder",false):
			role = "builder"
		elif unit.get("engineer",false):
			role = "engineer"
		elif unit.has("artillery"):
			role = "artillery"
		elif unit.get("unarmed",false):
			role = "support"
		units.append({"id":unit.id,"kind":unit.kind,"product":unit.get("variant",""),"role":role,"position":unit.position,
			"gun_deployment":unit.get("gun_deployment",0.0),"gun_action":unit.get("gun_action",""),"fire_range":unit.get("fire_range",0.0),
			"reload_s":unit.get("reload",0.0),"blast_radius":float(unit.get("artillery",{}).get("blast",0.0)),"fire_mission":unit.get("fire_mission",{}).duplicate(true),
			"uav_launch_errors":_launch_errors(unit),
			"has_drone":unit.get("has_drone",false),"drone_size":unit.get("drone_size","small"),"drone_range":float(forces.drone_spec("fpv",unit.get("drone_size","small")).get("range",270.0)) if forces.can_operate_drones(unit) else 0.0,"drones":unit.get("drones",{}).duplicate(),"drone_role":unit.get("drone_role",""),
			"aircraft":unit.get("aircraft",false),"helicopter":unit.get("helicopter",false),"landed":unit.get("landed",false),
			"capacity":forces.transport_capacity(unit),"cargo_load":forces.transport_load(unit),
			"can_launch":forces.can_operate_drones(unit),"equipment":forces.equipment_items(unit) if unit.kind == "rifle" else [],
			"resupply":unit.kind == "rifle" and forces.resupply_error(unit.id) == "",
			"airlift":forces.is_vehicle_payload(unit) and forces.technology(unit,"vehicle_airlift") and unit.get("cargo",[]).is_empty(),
			"carried_launch":unit.get("helicopter",false) and not unit.get("landed",false) and unit.destination == null and forces.technology(unit,"airborne_drones") \
				and unit.get("cargo",[]).any(func(p): return p.get("has_drone",false) and p.get("drone_size","small") == "small"),
			"drops":["jammer","marsupial"].filter(func(what): return DroneTech.drop_error(forces,unit.id,what) == "") if unit.get("drone_role","") == "isr" else [],
			"paradrop":bool(forces.ProductionData.PRODUCTS.get(unit.get("variant",""),{}).get("paradrop",false)) and forces.technology(unit,"paratroopers"),"descending":forces.descending(unit),"ammo":unit.get("ammo",{}).duplicate(),
			"carrying_goods":unit.get("cargo_truck",false) and not forces.Rail.clean_freight(unit.get("freight",{})).is_empty(),
			"hp":unit.hp,"max_hp":unit.max_hp,"moving":unit.destination != null,"suppression":float(unit.get("suppression",0.0)),
			"pinned":forces.Combat.is_pinned(unit),"prone":forces.is_prone(unit) or float(unit.get("prone_down_s",0.0)) > 0.0,
			"cover":forces.cover_of(unit),"bounding":unit.has("bound_drill"),
			"order":issued.order_of(unit.id),"destination":unit.destination,"load":float(unit.get("mining",{}).get("load",0.0))})
		if prompt:
			units[-1].merge({"ground_height_m":forces.Map.height_at(forces.World.to_metres(unit.position)) if forces.Map.enabled else 0.0,
				"maximum_downhill_range":forces.direct_reach(unit)*(1.0+forces.Combat.ELEVATION_RANGE) if forces.elevation_weapon(unit) else float(unit.get("fire_range",0.0)),
				"personal_vision_degrees":forces.Combat.vision_degrees(unit),"personal_vision_direction":unit.get("suppression_direction",unit.get("watch_direction",Vector2.LEFT)),
				"cover":forces.cover_of(unit)})
	var contacts := []
	var reports := []
	for id: String in known.reports:
		var report: Dictionary = known.reports[id]
		var entry := report.duplicate()
		entry["age"] = time()-float(report.last_seen)
		reports.append(entry)
		if known.visible.has(id):
			contacts.append(id)
	view.merge({"time":time(),"side":side,"own":{"units":units,"economy":{},"sites":[]},"contacts":contacts,"reports":reports,
		"expansions":[],"air_seen_at":known.air_seen_at,
		# Radar-reported enemy firing positions: named by place, never by the gun that fired.
		"radar_fire":forces.radar_reports[side].values().map(func(r): return {"id":"radar:%d,%d" % [roundi(r.position.x),roundi(r.position.y)],"position":r.position,"expires_in":r.remaining}),
		"objectives":OBJECTIVES.duplicate(true) if side == "red" else [{"id":"enemy_base","kind":"base","position":RED_HOME}],"home":RED_HOME if side == "red" else BASE})
	var bounds: Rect2 = World.BOUNDS if forces.theatre else forces.MAP_BOUNDS
	view["map_bounds"] = [bounds.position.x,bounds.position.y,bounds.size.x,bounds.size.y]

func _launch_errors(unit: Dictionary) -> Dictionary:
	if not forces.can_operate_drones(unit): return {}
	var size: String = unit.get("drone_size","small")
	var out := {}
	for role: String in ["isr","fpv"]+(["fiber"] if size == "small" and forces.technology(unit,"fiber_fpv") else []):
		out[role] = forces.launch_error(unit.id,role,size)
	return out

# Red's named defensive sites: what stands or is being built there, and who holds a bunker.
func _red_sites(side := "red") -> Array:
	var out := []
	if scenario != "economy":
		return out
	for original: Dictionary in RED_SITES:
		var spec: Dictionary = original.duplicate(true)
		if not spec.works.has("trench"): spec.works.append("trench")
		if side == "blue": spec.position = BASE+Vector2(RED_HOME.x-spec.position.x,spec.position.y-RED_HOME.y)
		var cell: Vector2i = forces.field.cell_at(spec.position)
		var built: String = forces.built_at(spec.position)
		var site: Dictionary = forces.work_site_at(spec.position)
		var state := "built" if built != "" else ("under_way" if not site.is_empty() else "empty")
		var occupant := ""
		for unit: Dictionary in _red_units(side).values():
			if built == "bunker" and forces.field.cell_at(unit.position) == cell and forces.in_bunker(unit):
				occupant = unit.id
		out.append({"id":spec.id,"position":spec.position,"works":spec.works.duplicate(),"state":state,
			"work":built if built != "" else site.get("kind",""),"remaining":float(site.get("remaining",0.0)),
			"attended":bool(site.get("attended",false)),"occupant":occupant})
	return out

# Red's own economy: gold, buildings and queues, what it can build now, deposits.
func _red_economy_view(side := "red") -> Dictionary:
	var economy := _economy_part("economy",{},side)
	for part: String in ECONOMY_PARTS: _economy_part(part,economy,side)
	return economy

# The economy view's later parts, filled into the "economy" part's placeholders (one step each in the live world).
const ECONOMY_PARTS := ["oil","structures","research"]

func _economy_part(part: String, economy: Dictionary, side: String) -> Dictionary:
	if scenario not in ["economy","fronts"]:
		return {}
	var producer = red_production if side == "red" else production
	var bank = red_economy if side == "red" else blue_economy
	match part:
		"oil":
			var oil_posts: Dictionary = call("outposts") if has_method("outposts") else {}
			(orders if side == "red" else blue_orders).outposts_for_oil = oil_posts
			var oil_state := HardOil.observe(producer,bank,forces,side,oil_posts)
			for pipe: Dictionary in oil_state.pipes: pipe.erase("sections")
			economy.hard_oil = oil_state
		"structures": economy.structures = _structure_offers(side,producer,bank,economy.hard_oil)
		"research": economy.research = _research_view(side)
		_: return _economy_core(side,producer,bank)
	return economy

func _economy_core(side: String, producer, bank) -> Dictionary:
	var trade_office = red_diplomacy if side == "red" else blue_diplomacy
	var buildings := []
	var makers := {}
	for building: Dictionary in producer.buildings.values():
		buildings.append({"id":building.id,"kind":building.kind,"position":building.position,"hp":building.hp,"max_hp":building.max_hp,
			"build_remaining":building.build_remaining,"queue":building.queue.map(func(q): return {"product":q.product,"remaining":q.remaining})})
		for product: String in Data.BUILDINGS[building.kind].products:
			if not makers.has(product):
				makers[product] = []
			makers[product].append(building)
	var catalogue := []
	var people: int = producer.available_population(bank)
	for product: String in Data.PRODUCTS:
		var spec: Dictionary = Data.PRODUCTS[product]
		var entry := {"product":product,"building":spec.get("building",""),"cost":Production.price(product,bank),
			"seconds":float(spec.get("seconds",0.0)),"error":catalogue_error(producer,bank,product,people,makers.get(product,[]))}
		var materials: Dictionary = Diplomacy.production_inputs(spec.get("building",""),product)
		if not materials.is_empty():
			entry["materials"] = materials # Per unit, besides gold: e.g. {"steel":1}.
		catalogue.append(entry)
	var deposits := []
	for deposit: Dictionary in mining.deposits:
		deposits.append({"id":deposit.id,"position":deposit.position,"owner":deposit.owner}) # Map features: public.
	var suppliers := []
	for supplier: String in Diplomacy.SUPPLIERS:
		var terms: Dictionary = Diplomacy.SUPPLIERS[supplier]
		var pending := 0
		for order: Dictionary in trade_office.orders:
			if order.supplier == supplier and order.get("direction","") != "export":
				pending += int(order.quantity)
		suppliers.append({"supplier":supplier,"resource":terms.resource,"meeting_fee":float(terms.meeting_fee),"unit_price":float(terms.unit_price),
			"agreed":bool(trade_office.agreements.get(supplier,false)),"in_transit":pending,"minimum_order":Diplomacy.MIN_ORDER,"order_multiple":Diplomacy.UAS_IMPORT_GROUP if supplier == "uas" else 1,
			"export_prices":Diplomacy.price_options(supplier),"export_agreed":bool(trade_office.export_agreements.get(supplier,false)),"export_fee":Diplomacy.export_fee(),
			"free_stock":trade_office.available_export_stock(supplier,bank) if not Diplomacy.price_options(supplier).is_empty() else 0})
	var embassy: bool = producer.buildings.values().any(func(b): return b.kind == "embassy" and producer.operational(b.id))
	var trucks: Array = trade_office.trucks(forces).values()
	var factories := []
	for building: Dictionary in producer.buildings.values():
		if building.kind != "uav_factory":
			continue
		var level := int(building.get("uav_level",1))
		var capacity := {}
		for size: String in Data.UAV_SIZES:
			capacity[size] = int(Production.uav_capacity(size))
		factories.append({"id":building.id,"operational":producer.operational(building.id),"level":level,
			"upgrade_remaining":Production.upgrade_remaining(building,"uav_level"),"upgrade_error":producer.upgrade_error(building.id,bank.gold),
			"upgrade_cost":Production.uav_upgrade_cost(level),"upgrade_seconds":Production.uav_upgrade_seconds(level),
			"sizes":Data.UAV_SIZES.slice(0,level),"capacity":capacity,"small_isr_locked":producer.uav_import_locked,
			"allocation":{"isr":producer.uav_allocation(building.id,"isr"),"attack":producer.uav_allocation(building.id,"attack")}})
	var vehicle_factories := []
	for building: Dictionary in producer.buildings.values():
		if building.kind != "vehicle_factory": continue
		var level := Production.logistics_level(building)
		vehicle_factories.append({"id":building.id,"level":level,"operational":producer.operational(building.id),
			"upgrade_error":producer.logistics_upgrade_error(building.id,bank),"upgrade_cost":Production.logistics_upgrade_spec(level).gold,"upgrade_seconds":Production.logistics_upgrade_spec(level).seconds,
			"materials":{"steel":Production.logistics_upgrade_spec(level).steel,"semiconductor_chips":Production.logistics_upgrade_spec(level).semiconductor_chips}})
	return {"gold":bank.gold,"baseline_per_second":mining.baseline_rate(producer),"base_income_per_second":bank.income_per_minute/60.0,
		"mining":{"miner_load_per_second":Mining.LOAD_RATE,"miner_ore_per_second":Mining.ORE_RATE,"miner_trip_capacity":Mining.CAPACITY,
			"full_rate_miners_per_deposit":Mining.FULL_MINERS,"extra_miner_loss":Mining.CROWD_LOSS,
			"miner_prices":[float(Data.SETTINGS.get("miner_first_cost",Data.PRODUCTS.miner.cost)),float(Data.SETTINGS.get("miner_second_cost",Data.PRODUCTS.miner.cost)),
				float(Data.PRODUCTS.miner.cost)],"miners_bought":bank.miners_bought,
			"note":"A Miner earns only while loading; trip income depends on deposit-to-mine distance and crowding. Moving it with an order interrupts its trip."},
		"buildings":buildings,"hard_oil":{},
		"population":{"total":floori(bank.population+0.000001),"working_age":bank.working_age_count(),
			"staffed":producer.staffed_workers(),"available":producer.available_population(bank),
			"subsidize_remaining":bank.subsidize_remaining,"subsidize_cost":bank.subsidize_cost(),
			"subsidize_seconds":bank.subsidize_duration(),"subsidize_error":bank.subsidize_error(producer)},
		"uav_factories":factories,"vehicle_factories":vehicle_factories,"research":{},
		"catalogue":catalogue,"structures":[],"deposits":deposits,"stockpiles":bank.stockpiles.duplicate(),
		"trade":{"embassy":embassy,"suppliers":suppliers,"trucks":trucks.size(),
			"idle_trucks":trucks.filter(func(t): return t.delivery_state == "idle").size()}}

func _structure_offers(side: String, producer, bank, oil_state: Dictionary) -> Array:
	var structures := []
	# World blue builds through the player's Bulldozer queue; a scripted fronts Blue is offered structures (fronts_commander.gd).
	if side == "red" or (blue_provider != null and (not human_mode or scenario == "fronts")):
		for kind: String in STRUCTURE_KINDS:
			var spot := _structure_site(kind,side)
			var sites: Array = oil_state.get("wells",[]) if kind == "oil_well" else _deposit_sites(kind,side,spot)
			# The first well unlocks the Refinery; preserve bare-start construction before there is pipe capacity.
			if kind == "oil_well" and not spot.is_empty() and not producer.buildings.values().any(func(b): return b.kind == "oil_well"):
				var reservoir: Dictionary = producer.oil.site_at(spot.position,true)
				if not reservoir.is_empty() and Production.OilNetwork.remaining(reservoir) > 0.0:
					sites = [{"id":"oil:"+reservoir.id,"position":reservoir.position}]
			if Production.repeatable(kind): spot = {} if sites.is_empty() else {"position":sites[0].position}
			var why: String = producer.requirement_error(kind)
			var max_count: int = 2 if kind in ["barracks","vehicle_factory"] else 1
			if why == "" and not Production.repeatable(kind) and producer.buildings.values().filter(func(b): return b.kind == kind).size() >= max_count:
				why = "Already built"
			elif why == "" and spot.is_empty():
				why = "No free site"
			elif why == "" and kind == "antiair_battery" and int(bank.stockpiles.get("advanced_munitions",0)) < 1:
				why = "Needs 1 Advanced Munitions"
			elif why == "" and bank.working_age_count() < producer.staff_required():
				why = "Needs %d workers" % producer.staff_required()
			elif why == "" and bank.gold < Data.BUILDINGS[kind].cost:
				why = "Needs %dg" % ceili(Data.BUILDINGS[kind].cost)
			var offer := {"kind":kind,"cost":float(Data.BUILDINGS[kind].cost),"seconds":float(Data.BUILDINGS[kind].seconds),"error":why,
				"position":spot.get("position",Vector2.ZERO)}
			if Production.repeatable(kind): offer["sites"] = sites
			offer.merge(structure_facts(kind))
			structures.append(offer)
	return structures

func _research_view(side: String) -> Dictionary:
	var res_state = forces.research.get(side)
	var research_info := {}
	if res_state != null:
		var projects := []
		for pid: String in res_state.NODES:
			var node: Dictionary = res_state.NODES[pid]
			projects.append({"id":pid,"name":node.name,"branch":node.get("branch","Infantry"),"tier":int(node.tier),
				"requires":str(node.requires),"cost":res_state.cost(pid),"progress":float(res_state.progress.get(pid,0.0)),
				"completed":res_state.has(pid),"effect":str(node.effect),"error":res_state.project_error(pid)})
		var roster: Dictionary = forces._enemies if side == "red" else forces._units
		var equip_offers := []
		var free_snipers := []
		for uid: String in roster:
			var u: Dictionary = roster[uid]
			if u.get("variant","") == "sniper_team" and str(u.get("sniper_host","")) == "":
				free_snipers.append(uid)
			if u.get("kind","") != "rifle": continue
			var items := []
			for item: String in res_state.ITEMS:
				if forces.equipment_error(uid,item) == "":
					items.append({"item":item,"price":forces.equipment_price(u,item)})
			if not items.is_empty():
				equip_offers.append({"unit":uid,"items":items,"equipped":forces.equipment_items(u)})
		research_info = {"operational":forces.research_operational(side),"active":res_state.active,
			"combat_score":res_state.combat_score,"completed":res_state.completed.keys(),
			"projects":projects,"equipment":equip_offers,"free_snipers":free_snipers}
	return research_info

# Interface v7 (2026-11-29): what a building makes, unlocks and does, from the live rules, so a commander can judge an
# investment. Factual only: no advice. "unlocks" lists buildings that require it; "unlocks_products" products that require it.
# kind -> [unlocks, unlocks_products]. `requires` lists change only when Data.reset or a tool swaps whole tables.
static var _unlocks := {}
static var _unlock_tables := []

static func structure_facts(kind: String) -> Dictionary:
	var spec: Dictionary = Data.BUILDINGS.get(kind,{})
	var facts := {"makes":spec.get("products",[]).duplicate()}
	if _unlock_tables.size() != 2 or not is_same(_unlock_tables[0],Data.BUILDINGS) or not is_same(_unlock_tables[1],Data.PRODUCTS):
		_unlocks = {}
		_unlock_tables = [Data.BUILDINGS,Data.PRODUCTS]
	if not _unlocks.has(kind):
		_unlocks[kind] = [STRUCTURE_KINDS.filter(func(k): return kind in Data.BUILDINGS.get(k,{}).get("requires",[])),
			Data.PRODUCTS.keys().filter(func(p): return kind in Data.PRODUCTS[p].get("requires",[]))]
	facts["unlocks"] = _unlocks[kind][0].duplicate()
	facts["unlocks_products"] = _unlocks[kind][1].duplicate()
	var effect := ""
	match kind:
		"gold_mine": effect = "Pays %.2f gold/s while operational; Miners deliver gold here" % Mining.BASELINE
		"iron_mine": effect = "Claims an iron deposit; its Miners haul Iron Ore to a Steel Mill"
		"steel_mill": effect = "Refines %d Iron Ore into 1 Steel every %d s; materials_per_unit shows which products use Steel" % [Mining.ORE_PER_STEEL,Mining.STEEL_SECONDS]
		"rare_earth_mine": effect = "Claims a rare earth deposit; its Miners haul Rare Earth to a Chip Factory"
		"chip_factory": effect = "Refines %d Rare Earth into 1 Semiconductor Chip every %d s" % [Mining.REE_PER_CHIP,Mining.CHIP_SECONDS]
		"oil_well": effect = "Pumps %.1f crude/s through a pipeline to a Refinery" % FuelRules.CRUDE_RATE
		"refinery": effect = "Refines %d crude into 1 Fuel every %.1f s; vehicles and aircraft burn Fuel" % [FuelRules.CRUDE_PER_FUEL,FuelRules.FUEL_SECONDS]
		"munitions_foundry": effect = "Makes 1 Advanced Munitions from %d Steel, %d Chip and %d Fuel every %d s" % [int(Data.SETTINGS.get("munitions_steel",1)),
			int(Data.SETTINGS.get("munitions_chips",1)),int(Data.SETTINGS.get("munitions_fuel",1)),int(Data.SETTINGS.get("munitions_seconds",30.0))]
		"basic_munitions_facility": effect = "Produces Bullets, Shells and Rockets continuously according to its allocation sliders"
		"antiair_battery": effect = "Fixed anti-air defence; placing it uses 1 Advanced Munitions"
		"embassy": effect = "Enables trade negotiation with suppliers"
		"research_facility": effect = "Generates 1 research point/s while staffed; unlocks technology research"
	if spec.get("includes","") != "":
		effect += ("; " if effect != "" else "")+"includes one %s" % Data.PRODUCTS[spec.includes].name
	if effect != "":
		facts["effect"] = effect
	return facts

# Where a commander may put a mine (user, 2026-11-29): every free deposit of the resource it claims, anywhere on the map,
# as "deposit:<id>", ordered from `default` (the map's own _structure_site choice, so it stays first) or else from the side's
# first building. A Gold Mine is also offered "base" (the open-ground spot) while the side has none, so a start without one
# still builds it at home. Empty for other kinds.
func _deposit_sites(kind: String, side: String, default: Dictionary) -> Array:
	if not Production.repeatable(kind):
		return []
	var producer = red_production if side == "red" else production
	var home: Vector2 = RED_HOME if side == "red" else BASE
	if not default.is_empty():
		home = default.position
	elif not producer.buildings.is_empty():
		home = producer.buildings.values()[0].position
	var free: Array = mining.deposits.filter(func(d): return d.get("resource","gold") == Production.claims(kind) and d.owner == "" 		and Mining.remaining(d) > 0.0)
	free.sort_custom(func(a,b): return a.position.distance_to(home) < b.position.distance_to(home))
	var out: Array = []
	for deposit: Dictionary in free:
		var position := _mine_site(kind,producer,deposit.position)
		if position.is_finite(): out.append({"id":"deposit:"+deposit.id,"position":position})
	if kind == "gold_mine" and not default.is_empty() and not producer.buildings.values().any(func(b): return b.kind == kind):
		out.push_front({"id":"base","position":default.position})
	return out

# Where a side's next building of `kind` goes: a free deposit for a mine, the nearest known reservoir for an Oil Well,
# otherwise open ground behind home (away from the enemy), clear of that side's buildings. {} if none.
func _structure_site(kind: String, side := "red") -> Dictionary:
	var home: Vector2 = RED_HOME if side == "red" else BASE
	var producer = red_production if side == "red" else production
	var resource: String = Data.BUILDINGS[kind].get("deposit","")
	if resource != "":
		var best := {}
		for deposit: Dictionary in mining.deposits:
			if deposit.get("resource","gold") == resource and deposit.owner == "" and deposit.position.distance_to(home) < 300.0 \
					and (best.is_empty() or deposit.position.distance_to(home) < best.position.distance_to(home)):
				best = deposit
		if best.is_empty(): return {}
		var position := _mine_site(kind,producer,best.position)
		return {"position":position} if position.is_finite() else {}
	if kind == "oil_well":
		var best := {}
		for reservoir: Dictionary in producer.oil.reservoirs:
			if reservoir.known and Production.OilNetwork.remaining(reservoir) > 0.0 and reservoir.position.distance_to(home) < 250.0 \
					and producer.buildings.values().all(func(b): return b.position.distance_to(reservoir.position) >= 14.0) \
					and (best.is_empty() or reservoir.position.distance_to(home) < best.position.distance_to(home)):
				best = reservoir
		return {} if best.is_empty() else {"position":best.position}
	if side == "red" and STRUCTURE_OFFSETS.has(kind) and condition == "":
		return {"position":_open_near(producer,RED_HOME+STRUCTURE_OFFSETS[kind])} # Placement used before matched starts existed.
	var enemy: Vector2 = BASE if side == "red" else RED_HOME
	return {"position":_open_near(producer,home+enemy.direction_to(home)*45.0)}

func _mine_site(kind: String, producer, deposit: Vector2) -> Vector2:
	if kind not in ["gold_mine","iron_mine"]: return deposit
	for radius: float in [12.0,20.0,28.0]:
		for k in 8:
			var offset := Vector2.from_angle(TAU*k/8.0)*radius
			if producer == red_production: offset.x = -offset.x
			var at := deposit+offset
			if producer.placement_error(kind,at,mining) == "": return at
	return Vector2.INF

# The catalogue's reason a product cannot be queued now ("" when the first able maker can take it).
static func catalogue_error(producer, bank, product: String, people: int, makers: Array) -> String:
	var error := "No %s" % Data.BUILDINGS.get(Data.PRODUCTS[product].get("building",""),{}).get("name","building")
	for maker: Dictionary in makers:
		error = producer.queue_error(maker.id,product,bank.gold,bank.stockpiles,people,bank)
		if error == "": break
	return error

func _open_near(producer, anchor: Vector2) -> Vector2:
	var buildings: Array = producer.buildings.values()
	for ring in 12:
		for k in 8:
			var at := anchor+Vector2.from_angle(TAU*k/8.0)*ring*6.0
			# Distance first: it is far cheaper than the terrain tests.
			if buildings.all(func(b): return b.position.distance_to(at) >= 30.0) and World.terrain_at(at) == "Open" and World.passable(at,"technical"):
				return at
	return anchor

func _decide(trigger: String) -> void:
	var step := _decide_look(trigger)
	_decide_choose(step)
	_decide_apply(step)
	_pending_events.clear() # As before the split: events raised by executing the orders are not news to the next decision.

# A red decision in parts: look (the observation's parts), list the actions, choose, apply. The live world runs one
# part per step (live_commander._step_staged), so their costs do not stack in one tick; headless runs do them at once.
func _decide_look(trigger: String) -> Dictionary:
	var step := _decide_begin(trigger)
	for part: String in _observation_parts(): _observe(part,step.seen,"red")
	_finish_observation(step.seen,"red")
	return step

# The decision's context, taken when it starts looking; its observation is still empty.
func _decide_begin(trigger: String) -> Dictionary:
	var fingerprint := state_hash() if _recording() else ""
	hashes.append([tick,fingerprint])
	var context := {"match_id":match_id,"time":time(),"tick":tick,"decision":decision,"trigger":trigger,
		"events":_pending_events.duplicate(true)}
	_last_decision_tick = tick
	_pending_events.clear()
	return {"seen":{},"fingerprint":fingerprint,"context":context}

func _decide_choose(step: Dictionary) -> void:
	_decide_actions(step)
	_decide_pick(step)

func _decide_actions(step: Dictionary) -> void:
	step["actions"] = Orders.available(step.seen,forces,not (provider is ScriptedProvider))
	step["options"] = Orders.option_count(step.actions)

func _decide_pick(step: Dictionary) -> void:
	var choice: Dictionary = provider.decide(step.seen,step.actions,step.context)
	if choice.get("missing",false) or (choice.has("recorded_tick") and int(choice.recorded_tick) != int(step.context.tick)):
		replay_mismatches.append({"decision":decision,"tick":step.context.tick,"recorded_tick":choice.get("recorded_tick",-1)})
	step["choice"] = choice

func _decide_apply(step: Dictionary) -> void:
	var choice: Dictionary = step.choice
	var issued: Array = choice.get("orders",[])
	var executions := []
	for order: Dictionary in issued:
		executions.append(orders.execute(order,step.seen,forces,time(),{"production":red_production,"economy":red_economy,"diplomacy":red_diplomacy,"mining":mining}))
	if provider.has_method("report"):
		provider.report(issued,executions)
	for record: Dictionary in executions:
		_record("execution",record)
	var row := {"side":"red","context":step.context,"state_hash":step.fingerprint,"observation":step.seen,"available_actions":step.actions,"options":step.options,
		"decision":{"orders":issued,"executions":executions},"annotation":choice.get("annotation",""),"provider":choice.get("meta",{})}
	if tick != int(step.context.tick): row["applied_tick"] = tick
	_record("decisions",row)
	if _recording():
		_record("evaluation",{"tick":tick,"decision":decision,"state_hash":step.fingerprint,"world":full_state()})
	_record("inputs",{"tick":tick,"side":"red","decision":decision,"orders":issued})
	decision += 1

# ---------------------------------------------------------------- blue

func _blue() -> void:
	if blue_provider != null:
		_blue_turn()
		return
	var issued: Array
	if blue_replay != null:
		issued = blue_replay.blue_orders(tick)
	elif tick % BLUE_TICKS == 0:
		issued = defender.decide(forces,production,blue_economy if scenario == "economy" else null)
	else:
		return
	if issued.is_empty():
		return
	for order: Dictionary in issued:
		BlueDefender.apply(order,forces,production,blue_economy)
	if blue_replay == null:
		_record("inputs",{"tick":tick,"side":"blue","orders":issued})

# Blue under a decision provider: the same knowledge, order tracking and decision cadence as red.
func _blue_turn() -> void:
	if tick % KNOWLEDGE_TICKS == 0:
		for id: String in blue_knowledge.update(forces,time()):
			_blue_events.append({"kind":"first_contact","id":id,"time":time()})
	blue_orders.track(forces,time())
	for event: Dictionary in blue_orders.drain_events():
		_record("execution",event.merged({"side":"blue"}))
		_blue_events.append({"kind":"order_"+event.status,"order":event.order,"type":event.type,"time":event.time})
	for id: String in _blue_ids:
		if not forces._units.has(id):
			_blue_events.append({"kind":"unit_lost","id":id,"time":time()})
	_blue_ids = _red_units("blue").keys()
	for id: String in blue_orders.queued.keys():
		if not production.buildings.has(id):
			blue_orders.building_lost(id,time())
			_blue_events.append({"kind":"building_lost","id":id,"time":time()})
	if tick % DECISION_TICKS == 0:
		_decide_blue()

func _decide_blue() -> void:
	var seen := observation("blue",blue_knowledge,blue_orders)
	var actions := Orders.available(seen,forces,not (blue_provider is ScriptedProvider))
	var context := {"match_id":match_id+"/blue","side":"blue","time":time(),"tick":tick,"decision":blue_decision,"trigger":"tick",
		"events":_blue_events.duplicate(true)}
	var options := Orders.option_count(actions)
	var choice: Dictionary = blue_provider.decide(seen,actions,context)
	var issued: Array = choice.get("orders",[])
	var executions := []
	for order: Dictionary in issued:
		executions.append(blue_orders.execute(order,seen,forces,time(),{"production":production,"economy":blue_economy,"diplomacy":blue_diplomacy,"mining":mining}))
	if blue_provider.has_method("report"):
		blue_provider.report(issued,executions)
	for record: Dictionary in executions:
		_record("execution",record.merged({"side":"blue"}))
	_record("decisions",{"side":"blue","context":context,"observation":seen,"available_actions":actions,"options":options,
		"decision":{"orders":issued,"executions":executions},"annotation":choice.get("annotation",""),"provider":choice.get("meta",{})})
	_record("inputs",{"tick":tick,"side":"blue","decision":blue_decision,"orders":issued})
	blue_decision += 1
	_blue_events.clear()

# ---------------------------------------------------------------- matched starting conditions

func _set_up_condition() -> void:
	var spec: Dictionary = CONDITIONS[condition]
	forces.red_drone_economy = red_economy
	red_diplomacy.side = "red"
	red_production.id_prefix = "R"
	if blue_diplomacy == null:
		blue_diplomacy = Diplomacy.new()
		blue_diplomacy.side = "blue"
	for spec_deposit: Array in RED_DEPOSITS:
		mining.deposits.append({"id":spec_deposit[0],"district":"central","position":spec_deposit[1],"owner":"red","capture":0.0})
	for producer in [production,red_production]:
		for reservoir: Dictionary in producer.oil.reservoirs:
			if reservoir.position.distance_to(BASE) < 250.0 or reservoir.position.distance_to(RED_HOME) < 250.0:
				reservoir.known = true # Reservoirs near each base are public map features, like deposits.
	for side: String in ["blue","red"]:
		_set_up_side(side,spec)
	red_diplomacy.initialize_trucks(forces)
	blue_diplomacy.initialize_trucks(forces)

func _set_up_side(side: String, spec: Dictionary) -> void:
	var red := side == "red"
	var producer = red_production if red else production
	var bank = red_economy if red else blue_economy
	var home: Vector2 = RED_HOME if red else BASE
	bank.gold = float(spec.gold) if float(spec.gold) >= 0.0 else float(Data.SETTINGS.starting_gold)
	bank.income_per_minute = Economy.new().income_per_minute
	bank.stockpiles.fuel = int(Data.SETTINGS.get("starting_fuel",100.0))
	Economy.seed_starting_ammo(bank)
	_place(side,"construction_center",CC_POSITIONS[side])
	for kind: String in spec.buildings:
		var site := _structure_site(kind,side)
		_place(side,kind,site.get("position",_open_near(producer,home)))
	if spec.buildings.has("oil_well") and spec.buildings.has("refinery"):
		producer.oil.prepare_base(producer,home) # Pipe the well to the refinery, as the world's prepared bases do.
	var used: Array = []
	for product: String in spec.units:
		for i in int(spec.units[product]):
			var at := _unit_spot(home,side,used)
			used.append(at)
			if red:
				forces.add_enemy_product(product,at)
			else:
				forces.add_product(product,at)

func _place(side: String, kind: String, at: Vector2) -> String:
	var red := side == "red"
	var producer = red_production if red else production
	var id: String = producer.add_building(kind,at,true)
	var building: Dictionary = producer.buildings[id]
	building.rally = RED_HOME if red else BASE
	building.rally_set = true
	var resource: String = Data.BUILDINGS[kind].get("deposit","")
	if resource != "":
		var deposit: Dictionary = mining.free_deposit(resource,at,30.0 if kind == "iron_mine" else 6.0)
		if not deposit.is_empty():
			deposit.owner = side
			building["claimed_deposit"] = deposit.id
	if red:
		forces.add_enemy_structure(building)
	return id

# Open ground near home on the side away from the enemy, at least 6 map units from units placed so far.
func _unit_spot(home: Vector2, side: String, used: Array) -> Vector2:
	var enemy: Vector2 = BASE if side == "red" else RED_HOME
	var anchor := home+enemy.direction_to(home)*10.0
	for ring in range(1,20):
		for k in 12:
			var at: Vector2 = anchor+Vector2.from_angle(TAU*k/12.0)*ring*7.0
			if World.terrain_at(at) in ["Open","Hills"] and World.passable(at,"technical") and used.all(func(p): return p.distance_to(at) >= 6.0) \
					and production.buildings.values().all(func(b): return b.position.distance_to(at) >= 12.0) \
					and red_production.buildings.values().all(func(b): return b.position.distance_to(at) >= 12.0):
				return at
	return anchor

# ---------------------------------------------------------------- scheduled scenario events

func _set_up_expansions() -> void:
	for spec: Dictionary in EXPANSIONS:
		var at := _expansion_anchor(spec)
		expansions.append({"id":spec.id,"resource":spec.resource,"position":_open_ground(at),"yield":spec.yield.duplicate(),"open":false,
			"owner":"","capture":0.0,"capture_side":"","accrued":{},"known":{"red":{"owner":"","time":-1.0},"blue":{"owner":"","time":-1.0}}})

# A site's nominal point: `axis` along the line between the homes, `offset` sideways (negative = north).
func _expansion_anchor(spec: Dictionary) -> Vector2:
	var axis := BASE.direction_to(RED_HOME)
	var side_step := Vector2(axis.y,-axis.x)
	if side_step.y > 0.0:
		side_step = -side_step
	return BASE.lerp(RED_HOME,float(spec.axis))+side_step*-float(spec.offset)

# The nearest open, passable point to `at` (a spiral search).
func _open_ground(at: Vector2) -> Vector2:
	for ring in 30:
		for k in 12:
			var point := at+Vector2.from_angle(TAU*k/12.0)*ring*5.0
			if World.terrain_at(point) in ["Open","Hills"] and World.passable(point,"technical"):
				return point
	return at

func _is_scripted(commander) -> bool:
	return commander != null and commander.has_method("describe") and str(commander.describe().get("id","")) == "scripted-commander"

# The sides that launch raids: those commanded by the scripted commander.
func _raiders() -> Array:
	var out := []
	if _is_scripted(provider):
		out.append("red")
	if _is_scripted(blue_provider):
		out.append("blue")
	return out

func _scheduled_events() -> void:
	var now := time()
	if _raids_done < RAIDS.size() and now >= float(RAIDS[_raids_done].at):
		for side: String in _raiders():
			_raid(side,RAIDS[_raids_done].force)
		_raids_done += 1
	if not expansions.is_empty() and not expansions[0].open and now >= EXPANSION_OPENS:
		for site: Dictionary in expansions:
			site.open = true
			for side: String in ["red","blue"]:
				site.known[side] = {"owner":"","time":now} # Everyone knows it opened unclaimed.
		var notice := {"kind":"expansion_open","sites":expansions.map(func(x): return x.id),"time":now}
		_pending_events.append(notice.duplicate())
		_blue_events.append(notice.duplicate())
		_record("scenario",{"tick":tick,"time":now,"event":"expansion_open","sites":expansions.map(func(x): return x.id)})

# A free probing force for `side` at its home, sent at the enemy base under that side's own order book.
func _raid(side: String, force: Dictionary) -> void:
	var red := side == "red"
	var home: Vector2 = RED_HOME if red else BASE
	var enemy: Vector2 = BASE if red else RED_HOME
	var used: Array = []
	var ids: Array = []
	for product: String in force:
		for i in int(force[product]):
			var at := _open_ground(home+home.direction_to(enemy)*(45.0+used.size()*7.0))
			used.append(at)
			var id: String = forces.add_enemy_product(product,at) if red else forces.add_product(product,at)
			if id != "":
				ids.append(id)
	_spawned[side] += ids.size()
	if red:
		_red_ids = _red_units().keys()
	else:
		_blue_ids = _red_units("blue").keys()
	var book = orders if red else blue_orders
	var seen := observation(side,knowledge if red else blue_knowledge,book)
	var record: Dictionary = book.execute({"type":"attack_objective","units":ids,"target":"enemy_base"},seen,forces,time())
	var notice := {"kind":"raid_launched","units":ids,"time":time()} # Only the raiding side is told.
	if red:
		_pending_events.append(notice)
	else:
		_blue_events.append(notice)
	_record("scenario",{"tick":tick,"time":time(),"event":"raid","side":side,"units":ids,"force":force,"order":record})

func _holders(site: Dictionary, roster: Dictionary, reach: float, stopped: bool) -> int:
	var n := 0
	for unit: Dictionary in roster.values():
		if unit.get("structure",false) or unit.get("aircraft",false) or unit.get("miner",false) or unit.kind == "delivery_truck" \
				or float(unit.get("hp",0.0)) <= 0.0:
			continue
		if unit.position.distance_to(site.position) <= reach and (not stopped or unit.destination == null):
			n += 1
	return n

func _step_expansions(delta: float) -> void:
	for site: Dictionary in expansions:
		if not site.open:
			continue
		var held := {"blue":_holders(site,forces._units,EXPANSION_REACH,true),"red":_holders(site,forces._enemies,EXPANSION_REACH,true)}
		var near := {"blue":_holders(site,forces._units,EXPANSION_CONTEST,false),"red":_holders(site,forces._enemies,EXPANSION_CONTEST,false)}
		var taker := ""
		for side: String in ["blue","red"]:
			var other := "red" if side == "blue" else "blue"
			if held[side] > 0 and near[other] == 0 and site.owner != side:
				taker = side
		if taker == "":
			site.capture = 0.0
			site.capture_side = ""
		else:
			if site.capture_side != taker:
				site.capture = 0.0
				site.capture_side = taker
			site.capture += delta
			if site.capture >= EXPANSION_CAPTURE:
				var previous: String = site.owner
				site.owner = taker
				site.capture = 0.0
				site.capture_side = ""
				site.known[taker] = {"owner":taker,"time":time()}
				(_pending_events if taker == "red" else _blue_events).append({"kind":"expansion_captured","site":site.id,"time":time()})
				if previous != "":
					site.known[previous] = {"owner":taker,"time":time()}
					(_pending_events if previous == "red" else _blue_events).append({"kind":"expansion_lost","site":site.id,"time":time()})
				_record("scenario",{"tick":tick,"time":time(),"event":"expansion_captured","site":site.id,"side":taker,"from":previous})
		if site.owner == "":
			continue
		var bank = red_economy if site.owner == "red" else blue_economy
		var factor: float = bank.output_factor()
		for resource: String in site.yield:
			var amount: float = float(site.yield[resource])*delta*factor
			if resource == "gold":
				bank.gold += amount
				continue
			site.accrued[resource] = float(site.accrued.get(resource,0.0))+amount
			while site.accrued[resource] >= 1.0-0.000001:
				site.accrued[resource] -= 1.0
				bank.add_stock(resource,1)

# The sites as `side` knows them: map features (position, resource, yield, opening time) are public; the owner is
# current when the side holds the site or can see it now, otherwise the last owner it saw ("unknown" before it opened).
func _expansion_view(side: String) -> Array:
	var out := []
	var observers: Array = (forces._enemies.values() if side == "red" else forces._units.values()+forces._world_buildings.values())
	for site: Dictionary in expansions:
		if site.open:
			var probe := {"id":"expansion-"+site.id,"kind":"rifle","position":site.position}
			if site.owner == side or observers.any(func(o): return not o.get("aircraft",false) and forces._can_see(o,probe)):
				site.known[side] = {"owner":site.owner,"time":time()}
		var known: Dictionary = site.known[side]
		var owner := "unknown" if not site.open else ("you" if known.owner == side else ("none" if known.owner == "" else "enemy"))
		var entry := {"id":site.id,"resource":site.resource,"position":site.position,"yield_per_second":site.yield.duplicate(),
			"open":site.open,"opens_at":EXPANSION_OPENS,"owner":owner,"owner_seen_ago":time()-float(known.time) if known.time >= 0.0 else -1.0}
		if site.capture_side == side:
			entry["capture_progress"] = site.capture/EXPANSION_CAPTURE
		out.append(entry)
	return out

# ---------------------------------------------------------------- outcome

func _check_end() -> void:
	if win_rule == "construction_center":
		var red_cc: bool = red_production.buildings.values().any(func(b): return b.kind == "construction_center")
		var blue_cc: bool = production.buildings.values().any(func(b): return b.kind == "construction_center")
		if not red_cc and not blue_cc:
			result = "both_construction_centers_destroyed"
		elif not red_cc:
			result = "blue_won"
		elif not blue_cc:
			result = "red_won"
		elif tick >= time_limit_ticks:
			result = "timeout"
		return
	if scenario == "economy":
		if red_production.buildings.is_empty():
			result = "red_base_destroyed"
		elif production.buildings.is_empty():
			result = "blue_base_destroyed"
		elif tick >= time_limit_ticks:
			result = "timeout"
		return
	if forces._enemies.is_empty():
		result = "red_destroyed"
	elif production.buildings.is_empty():
		result = "blue_base_destroyed"
	elif forces._enemies.values().all(func(e): return orders.order_of(e.id).get("type","") == "withdraw" and e.position.distance_to(RED_HOME) <= HOME_REACH):
		result = "red_withdrew"
	elif tick >= time_limit_ticks:
		result = "timeout"

func _outcome(final: bool) -> void:
	var red_units := _red_units()
	_record("outcome",{"tick":tick,"time":time(),"final":final,"result":result,
		"red":{"formations":red_units.size(),"built":_built.red,"lost":_start_counts.red+_built.red+_spawned.red-red_units.size(),"hp":_hp(red_units),
			"buildings":red_production.buildings.size(),"building_hp":_hp(red_production.buildings)},
		"blue":{"formations":forces._units.size(),"built":_built.blue,"lost":_start_counts.blue+_built.blue+_spawned.blue-forces._units.size(),"hp":_hp(forces._units),
			"buildings":production.buildings.size(),"building_hp":_hp(production.buildings)},
		"resources":{"red_gold":red_economy.gold,"blue_gold":blue_economy.gold,"red_mined":mining.delivered},
		"territory":{"red_deposits":mining.deposits.filter(func(d): return d.owner == "red").size(),
			"blue_deposits":mining.deposits.filter(func(d): return d.owner == "blue").size(),"red_reports":knowledge.reports.size(),
			"expansions":expansions.map(func(x): return {"id":x.id,"owner":x.owner})}})

static func _hp(roster: Dictionary) -> float:
	var total := 0.0
	for unit: Dictionary in roster.values():
		total += float(unit.hp)
	return total

# ---------------------------------------------------------------- state

# Everything, both sides: for analysis only, never given to a commander.
func full_state() -> Dictionary:
	var red := {}
	for unit: Dictionary in _red_units().values():
		red[unit.id] = {"kind":unit.kind,"product":unit.get("variant",""),"position":unit.position,"hp":unit.hp,"destination":unit.destination,
			"gun_deployment":unit.get("gun_deployment",0.0),"gun_action":unit.get("gun_action",""),
			"suppression":float(unit.get("suppression",0.0)),"mining":unit.get("mining",{}),"focus":unit.get("focus",""),
			"suppression_sources":unit.get("suppression_sources",[]).duplicate(true),"suppression_direction":unit.get("suppression_direction"),"active_fire_until":unit.get("active_fire_until",0.0),
			"prone":unit.get("prone",false),"bound_drill":unit.get("bound_drill",0),
			"sa7":unit.get("sa7",false),"aa_cooldown":unit.get("aa_cooldown",0.0)}
	var blue := {}
	for unit: Dictionary in forces._units.values():
		blue[unit.id] = {"kind":unit.kind,"product":unit.get("variant",""),"position":unit.position,"hp":unit.hp,"destination":unit.destination,
			"gun_deployment":unit.get("gun_deployment",0.0),"gun_action":unit.get("gun_action",""),
			"suppression":float(unit.get("suppression",0.0)),"focus":unit.get("focus",""),
			"suppression_sources":unit.get("suppression_sources",[]).duplicate(true),"suppression_direction":unit.get("suppression_direction"),"active_fire_until":unit.get("active_fire_until",0.0),
			"prone":unit.get("prone",false),"bound_drill":unit.get("bound_drill",0),
			"sa7":unit.get("sa7",false),"aa_cooldown":unit.get("aa_cooldown",0.0),"sa7_training":unit.get("sa7_training_remaining",0.0),
			"work_cell":unit.get("work_cell"),"work_queue":unit.get("work_queue",[]),"work_queue_error":unit.get("work_queue_error","")}
	var buildings := {}
	for building: Dictionary in production.buildings.values():
		buildings[building.id] = {"kind":building.kind,"position":building.position,"hp":building.hp,"queue":building.queue,"aa_cooldown":building.get("aa_cooldown",0.0),"uav":_manufacturing_state(building)}
	var red_buildings := {}
	for building: Dictionary in red_production.buildings.values():
		red_buildings[building.id] = {"kind":building.kind,"position":building.position,"hp":building.hp,"queue":building.queue,"aa_cooldown":building.get("aa_cooldown",0.0),"uav":_manufacturing_state(building)}
	return {"time":time(),"red":red,"blue":blue,"buildings":buildings,"red_buildings":red_buildings,
		"blue_oil":production.oil.export_state(),"red_oil":red_production.oil.export_state(),
		"economy":{"red_gold":red_economy.gold,"blue_gold":blue_economy.gold,"blue_income":blue_economy.income_per_minute,"red_mined":mining.delivered,
			"red_population":red_economy.population,"blue_population":blue_economy.population,
			"red_working_age":red_economy.working_age,"blue_working_age":blue_economy.working_age,
			"red_subsidize":red_economy.subsidize_remaining,"blue_subsidize":blue_economy.subsidize_remaining},
		"deposits":mining.deposits.map(func(d): return {"id":d.id,"owner":d.owner}),
		"rounds_in_flight":forces.rounds.size(),"red_knowledge":knowledge.export_state(),"orders":orders.export_state(),
		"red_stockpiles":red_economy.stockpiles.duplicate(),"red_trade":red_diplomacy.export_state(),
		"blue_stockpiles":blue_economy.stockpiles.duplicate(),"blue_trade":blue_diplomacy.export_state() if blue_diplomacy != null else {},
		"works":forces.work_sites.duplicate(true),"structures":forces.field.structures.duplicate(),"wall_axes":forces.wall_axes.duplicate(),
		"structure_positions":forces.field.structure_positions.duplicate(),
		"expansions":expansions.duplicate(true),"raids_done":_raids_done}

# Include per-factory allocations and partial units in both sides' replay state.
func _manufacturing_state(building: Dictionary) -> Dictionary:
	if building.kind != "uav_factory": return {}
	var state := {"allocation":building.get("uav_allocation",{}).duplicate(true),"level":building.get("uav_level",1),"upgrade":Production.upgrade_remaining(building,"uav_level")}
	for size: String in Data.UAV_SIZES:
		for role: String in Data.UAV_ROLES:
			var key := Data.uav_stock_key(size,role)+"_progress"
			state[key] = building.get(key,0.0)
	return state

# A fingerprint of the whole simulation, for replay checks.
func state_hash() -> String:
	var state := full_state()
	state["rng"] = forces.combat_rng.state
	state["rounds"] = forces.rounds
	state["clock"] = forces.combat_clock
	state["epoch"] = blue_economy._epoch_remaining
	return var_to_str(state).sha256_text()

func _record(key: String, row: Dictionary) -> void:
	if recorder != null:
		recorder.write(key,row)

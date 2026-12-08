extends "res://campaign/commander/live_commander.gd"

# Project 1 slice 3b (planning/three-projects.md; user 2026-11-28): the scripted commander's personalities, ported to
# the fronts start. Red's rear hub (the slice 3a enemy structures) is its production and economy, which mirrors Blue's
# shared one: the same starting gold and stock, base income, and the flat outpost income for each outpost Red holds.
# Its objectives are the outposts Blue holds, whose positions Red knows without sight (user); everything else it learns
# through its own sight. Its home is a staging point just behind the Red-held outpost nearest the current target, and
# the hub's factories rally there, so new units go forward. The world's outpost rules decide the game (fronts_result).
const Map = preload("res://shared/two_site_map.gd")
const OutpostCapture = preload("res://campaign/outpost_capture.gd")
const OilNetwork = preload("res://campaign/oil_network.gd")
const MapStart = preload("res://world/two_site_start.gd")
const Field = preload("res://campaign/battlefield.gd")
const Strategy = preload("res://campaign/commander/fronts_strategy.gd")
const DifficultyStrategy = preload("res://campaign/commander/difficulty_strategy.gd")
const StartingPoints = preload("res://campaign/commander/starting_points.gd")
# Staging is the held outpost's take zone itself, the middle of its trench (user 2026-11-28: defenders hold their works;
# it was 30 map units behind, in the open and out of the zone, so outposts fell uncontested and only attackers had cover).
const STAGING_BACK := 0.0
const ORDER := ["blue_north","blue_south","red_north","red_south"] # Red's tie order for targets.
const BLUE_ORDER := ["red_north","red_south","blue_north","blue_south"]
const RALLY_KINDS := ["barracks","vehicle_factory"] # Blue's hub buildings that send new units forward.
# Fronts tuning over the old personalities (my reading of "skirmish according to the personality"): all but turtle
# push the staging outpost's starting army (about 1000 HP of infantry and Technicals) after a minute; turtle keeps its
# armies at their outposts and pushes only late (attack_at 1400 HP, push_after 420 s). The old map's named works sites
# do not exist here; instead every personality's idle rifle companies at home stand in the held outpost's trench and
# bunker (hold_works, scripted_commander._hold_works). Air (slice 3c, user 2026-11-28: an iron deposit at each hub) is the
# old air commander: its Bulldozer builds Iron Mine, Steel Mill and Helo Factory at the hub (the hub has its Oil Well
# and Refinery), and Apaches and a Chinook join a balanced infantry-and-Technical force.
# Balance (user 2026-11-29): every personality holds a ready wave until it outnumbers the enemy seen at the target 2:1,
# defenders in the target's works counting double ("odds", scripted_commander._odds; batch 1 at 1.5:1 without works: turtle 9/9), and a trade personality short of Steel buys the next legal item of its mix
# meanwhile ("fill_while_waiting") instead of stalling its factories.
const FRONTS := {
	"balanced": {"name":"balanced","hold_works":true,"odds":2.0,"fill_while_waiting":true,"push_after":60.0,"works":[],"garrison":[],"expand":""},
	"infantry_technical": {"name":"infantry_technical","hold_works":true,"odds":2.0,"fill_while_waiting":true,"builds":3,"miners":2,"attack_at":600.0,"push_after":60.0,"withdraw_at":0.4,
		"mix":{"infantry":3,"technical":2}},
	"armor": {"name":"armor","hold_works":true,"odds":2.0,"fill_while_waiting":true,"focus":"armor","siege":true,"breach":true,"builds":3,"miners":2,"attack_at":1100.0,"push_after":120.0,"withdraw_at":0.5,
		"mix":{"infantry":3,"bmp2":1,"bradley":2,"abrams":2,"breacher":0.5,"artillery_105":1}},
	"air": {"name":"air","hold_works":true,"odds":2.0,"fill_while_waiting":true,"air":true,"builds":3,"miners":2,"attack_at":600.0,"push_after":60.0,"withdraw_at":0.5,
		"jets":true,"mix":{"infantry":3,"technical":1,"apache":2,"f18":1}},
	"turtle": {"name":"turtle","hold_works":true,"odds":2.0,"fill_while_waiting":true,"siege":true,"works":[],"garrison":[]},
	"infantry_rush": {"name":"infantry_rush","hold_works":true,"odds":2.0,"fill_while_waiting":true,"rush":true,"weak_lane":true,
		"builds":3,"miners":1,"attack_at":600.0,"push_after":30.0,"withdraw_at":0.35,"mix":{"infantry":6,"technical":1}},
	"helicopter_flank": {"name":"helicopter_flank","hold_works":true,"odds":2.0,"fill_while_waiting":true,"air":true,"transport":true,
		"builds":3,"miners":2,"attack_at":600.0,"push_after":90.0,"withdraw_at":0.4,"mix":{"infantry":6,"technical":1,"chinook":1}},
	"drone_raid": {"name":"drone_raid","hold_works":true,"odds":2.0,"fill_while_waiting":true,"focus":"drones","raid":true,
		"builds":3,"miners":2,"attack_at":900.0,"push_after":120.0,"withdraw_at":0.5,"mix":{"drone_infantry":2,"infantry":3,"technical":1}},
}

var game
var fronts_name := ""
# Version 1 step 1 (planning/M1.md): an optional scripted Blue, the same personalities mirrored, so fronts batches run
# commander against commander. It commands the world's Blue units through blue_orders; the world still steps Blue's
# economy and production. Its factories are the Blue hub's; Blue learns only through its own sight.
var blue_name := ""
var start_preset := ""
var _blue_last_decision := -100000
var _blue_last_look := -100000
var blue_request := {}
var _blue_retry_after := 0
var blue_annotation := ""
var rejected := {"red":{},"blue":{}} # side -> reason -> count, for batches (tools/fronts_match.gd); not saved.

static func names() -> Array:
	return FRONTS.keys()

static func parse_flags(spec) -> Dictionary:
	if spec is Dictionary: return spec.duplicate()
	var out := {}
	for token: String in str(spec).split(",",false):
		var parts := token.strip_edges().split("=",true,1)
		if parts.size() == 2:
			var k := parts[0].strip_edges()
			var v := parts[1].strip_edges().to_lower()
			out[k] = v in ["1","true","yes","on"]
	return out

static func provider_for(personality: String, tier := "easy", flag_spec = {}):
	var settings: Dictionary = FRONTS[personality].duplicate(true)
	if personality == "balanced": settings["siege"] = true
	if tier != "easy":
		assert(tier in ["medium","hard"])
		settings["difficulty"] = tier
		var parsed := parse_flags(flag_spec)
		if not parsed.is_empty(): settings["flags"] = parsed
		return DifficultyStrategy.new(settings)
	return Strategy.new(settings)

# config: {"world", "fronts_name", "loading"}; a load restores the rest through restore_live.
func _init(config: Dictionary) -> void:
	fronts_name = str(config.get("fronts_name","balanced"))
	blue_name = str(config.get("blue_name",""))
	start_preset = str(config.world.map_options.get("start","start_1"))
	var settings := {"scenario":"fronts","record":false,"time_limit":float(config.get("time_limit",86400.0)),
		"provider":config.get("provider",provider_for(fronts_name,str(config.world.map_options.get("red_difficulty","easy")),config.world.map_options.get("red_flags",{}))),"match_id":"fronts"}
	super(config.merged(settings,true))
	_configure_combined_arms(provider)
	game = config.world
	red_production.side = "red"
	red_production.homed_aircraft = forces.homed_aircraft
	red_production.home_site_id = "red_hub"
	red_production.id_prefix = "E_red_hub_R"
	red_production.oil = game.production_view.production.oil # The map's one pipe network; Red's pipes never meet Blue's.
	red_diplomacy.side = "red"
	red_diplomacy.home_site_id = "red_hub"
	forces.red_drone_economy = red_economy
	forces.set_world_buildings(game.registry.buildings) # match.gd pointed it at the viewed site only.
	production = game.registry.records["blue_hub"].production # Blue's factories; match.gd took the viewed site's.
	blue_diplomacy = game.registry.records["blue_hub"].diplomacy
	if config.get("loading",false):
		return
	for unit: Dictionary in forces._enemies.values():
		if unit.get("structure",false) and unit.get("home_site_id","") == "red_hub":
			red_production.buildings[unit.id] = unit # The same dictionaries: damage and production agree.
	red_production._next_number = forces._next_number
	var bank = game.economy # Blue's shared economy at the start.
	red_economy.gold = bank.gold
	red_economy.income_per_minute = bank.income_per_minute
	red_economy._epoch_remaining = bank._epoch_remaining
	red_economy.stockpiles = bank.stockpiles.duplicate(true)
	red_economy.population = bank.population
	red_economy.working_age = bank.working_age
	_pipe_hub()
	# Trade trucks wait on Red's rear map edge level with its hub, as Blue's do (two_site_start._make_outposts).
	for index in Diplomacy.TRUCK_COUNT:
		var id := "red_hub_RTRK-%02d" % (index+1)
		if forces.add_enemy_truck(id,MapStart._hub_truck_home("red",index),Diplomacy.TRUCK_HEALTH):
			forces._enemies[id].home_site_id = "red_hub"
	_set_rallies()
	if config.get("blue_provider",null) != null:
		_start_blue(config.blue_provider)
		blue_provider.match_id = match_id+"/blue"
		provider.match_id = match_id+"/red"
	elif blue_name != "":
		_start_blue(provider_for(blue_name,str(game.map_options.get("blue_difficulty","easy")),game.map_options.get("blue_flags",{})))
	_red_ids = _red_units().keys()
	_start_counts = {"red":_red_ids.size(),"blue":forces._units.size(),"red_hp":_hp(_red_units()),"blue_hp":_hp(forces._units)}
	if start_preset != "" and start_preset != "start_1":
		StartingPoints.apply(self,start_preset,game)

# Red's hub Oil Well on its own reservoir, piped to its Refinery, as Blue's hub is (two_site_start._add_rear_hub).
func _pipe_hub() -> void:
	var well: Dictionary = {}
	for building: Dictionary in red_production.buildings.values():
		if building.kind == "oil_well": well = building
	if well.is_empty(): return
	if not red_production.oil.reservoirs.any(func(r): return r.get("home_site_id","") == "red_hub"):
		red_production.oil.reservoirs.append({"id":"red_hub:OIL","source_id":"HUB-OIL","home_site_id":"red_hub","credited_site_id":"red_hub",
			"position":well.position,"known":true})
	red_production.oil.prepare_base(red_production,Map.hub_anchor("red"))

func outposts() -> Dictionary:
	return game.registry.outposts if game.registry != null else {}

# Outposts the enemy holds (a lost own one included), the current target first: nearest an outpost `side` holds,
# ties in that side's order (ORDER for Red, BLUE_ORDER for Blue).
func targets(side := "red") -> Array:
	var all := outposts()
	var order: Array = ORDER if side == "red" else BLUE_ORDER
	var held := order.filter(func(s): return all.has(s) and all[s].owner == side)
	var out := order.filter(func(s): return all.has(s) and all[s].owner != side)
	var reach := func(site: String) -> float:
		var best := INF
		for own: String in held: best = minf(best,all[own].position.distance_to(all[site].position))
		return best if not held.is_empty() else all[site].position.distance_to(Map.hub_anchor(side))
	out.sort_custom(func(a,b): return reach.call(a) < reach.call(b) or (is_equal_approx(reach.call(a),reach.call(b)) and order.find(a) < order.find(b)))
	return out

# Just behind the outpost `side` holds nearest its current target; its hub when it holds none.
# Combined Arms stages forward in the North open lane so forces engage there instead of pulling back.
func staging(side := "red") -> Vector2:
	var all := outposts()
	var list := targets(side)
	var hub := Map.hub_anchor(side)
	var held := (ORDER if side == "red" else BLUE_ORDER).filter(func(s): return all.has(s) and all[s].owner == side)
	if held.is_empty(): return hub
	if start_preset == "combined_arms" and all.get(side+"_north",{}).get("owner","") == side:
		return Map.point([940.0 if side == "blue" else 1890.0,0.0])
	var aim: Vector2 = all[list[0]].position if not list.is_empty() else hub
	held.sort_custom(func(a,b): return all[a].position.distance_to(aim) < all[b].position.distance_to(aim))
	var zone: Vector2 = all[held[0]].position
	return zone if STAGING_BACK <= 0.0 else _open_ground(zone+aim.direction_to(zone)*STAGING_BACK)

# The trench and bunker cells round an outpost, map units (its works are part of the map both sides know).
func _works_near(at: Vector2) -> Array:
	var out := []
	for cell: Vector2i in forces.field.structures:
		if forces.field.structures[cell] in ["trench","bunker"]:
			var centre: Vector2 = Field.key_center(cell)
			if centre.distance_to(at) <= Scripted.ODDS_RADIUS: out.append(centre)
	return out

func observation(side := "red", faction_knowledge = null, faction_orders = null) -> Dictionary:
	var view := super(side,faction_knowledge,faction_orders)
	var all := outposts()
	view.objectives = targets(side).map(func(s): return {"id":"outpost:"+s,"kind":"outpost","position":all[s].position,"works":_works_near(all[s].position)})
	# Ownership is public; only the observing side's capture timer is exposed.
	view["outposts"] = []
	for id: String in all:
		var point := {"id":"outpost:"+id,"position":all[id].position,"owner":all[id].owner}
		if all[id].owner != side: point["own_capture_seconds"] = float(all[id].progress)
		view.outposts.append(point)
	view.home = staging(side)
	# The outposts this side holds, by take zone (the trench middle): hold_works puts idle rifles there.
	view.holds = (ORDER if side == "red" else BLUE_ORDER).filter(func(s): return all.has(s) and all[s].owner == side) 		.map(func(s): return {"id":"hold:"+s,"position":all[s].position})
	var producer = red_production if side == "red" else production
	var pickup: Vector2 = Map.hub_anchor(side)
	var bank = red_economy if side == "red" else game.economy
	# Interface v7: each held outpost pays the shared bank (Economy.step_outposts), so outposts are part of income.
	view.own.economy["outpost_income"] = {"held":OutpostCapture.held(all,side),"gold_per_second_each":bank.outpost_gold_rate()/60.0,
		"population_per_minute_each":float(Data.SETTINGS.get("outpost_population",10.0))}
	view.own.economy["production_limits"] = []
	for building: Dictionary in producer.buildings.values():
		var slots: int = Data.MAX_QUEUE-building.queue.size()
		if building.kind == "air_factory":
			var homed: int = int(producer.homed_aircraft.call(building.id)) if producer.homed_aircraft.is_valid() else 0
			slots = mini(slots,Data.AIR_SLOTS-homed-building.queue.size())
		view.own.economy.production_limits.append({"kind":building.kind,"slots":maxi(0,slots),"local":producer.uses_store(building),
			"materials":producer.materials_for(building.id,bank.stockpiles).duplicate(),"operational":producer.operational(building.id)})
	for building: Dictionary in producer.buildings.values():
		if building.kind == "barracks": pickup = building.position+Vector2(0,18)
	var aim: Vector2 = view.objectives[0].position if not view.objectives.is_empty() else view.home
	var direction: Vector2 = view.home.direction_to(aim)
	var landing: Vector2 = _open_ground(aim+direction*35.0+Vector2(0,-100.0 if aim.y < 720.0 else 100.0))
	var alternative: Vector2 = _open_ground(aim+direction*35.0-Vector2(0,-100.0 if aim.y < 720.0 else 100.0))
	var danger := func(at): return view.reports.filter(func(r): return r.get("anti_air",false) and float(r.get("age",0.0)) <= Scripted.ODDS_AGE and r.position.distance_to(at) < 150.0).size()
	if danger.call(alternative) < danger.call(landing): landing = alternative
	view["waypoints"] = {"pickup":pickup,"flank_landing":landing}
	view["breaches"] = []
	for objective: Dictionary in view.objectives:
		var mine_cells: Array[Vector2i] = []
		for cell: Vector2i in forces.field.structures:
			var kind: String = forces.field.structures[cell]
			if kind not in ["trench","minefield"] or Field.bridge_cells.has(cell): continue
			if kind == "minefield" and forces.field.structure_sides.get(cell,"blue") == side: continue
			var point: Vector2 = Field.key_center(cell)
			if point.distance_to(objective.position) > 35.0: continue
			if kind == "minefield": mine_cells.append(cell)
			else: view.breaches.append({"id":"breach:%s:%d:%d" % [objective.id,cell.x,cell.y],"objective":objective.id,"position":point})
		if not mine_cells.is_empty():
			# Expose up to 2 representative minefield entry points per objective to keep prompts compact.
			mine_cells.sort_custom(func(a,b): return a.y < b.y)
			var picks: Array = [mine_cells[mine_cells.size()/2]] if mine_cells.size() <= 4 else [mine_cells[mine_cells.size()/4], mine_cells[(3*mine_cells.size())/4]]
			for cell: Vector2i in picks:
				view.breaches.append({"id":"breach:%s:%d:%d" % [objective.id,cell.x,cell.y],"objective":objective.id,"position":Field.key_center(cell)})
	var roster: Dictionary = forces._enemies if side == "red" else forces._units
	for unit: Dictionary in view.own.units:
		unit["breaching"] = roster[unit.id].has("breach_task")
	# Public map geometry and the observer's own works, shared by every provider.
	view.own.sites = _defensive_sites(side,view)
	var controller = provider if side == "red" else blue_provider
	if controller is DifficultyStrategy:
		for unit: Dictionary in view.own.units: unit["sight"] = float(roster[unit.id].get("sight",0.0))
		view.waypoints["enemy_hub"] = Map.hub_anchor("blue" if side == "red" else "red")
		var scout_reach: float = float(Data.PRODUCTS.technical.sheet.observation)/Data.SHEET_UNITS_PER_MAP_UNIT*forces.range_scale()*0.8
		for objective: Dictionary in view.objectives:
			view.waypoints["recon:"+objective.id] = _open_ground(objective.position+objective.position.direction_to(view.home)*scout_reach)
		if controller.difficulty == "hard":
			var guns: Array = view.own.units.filter(func(u): return u.get("role","") == "artillery")
			var gun_range: float = float(guns[0].get("fire_range",200.0)) if not guns.is_empty() else 200.0
			for objective: Dictionary in view.objectives:
				var back: Vector2 = objective.position.direction_to(view.home)
				# Gun line far outside tank range (75). The main force screens it from 100; the spotter at 70 is inside
				# infantry sight (75) and beyond rifle and light armor reach.
				view.waypoints["gunline:"+objective.id] = _open_ground(objective.position+back*gun_range*0.8)
				view.waypoints["spot:"+objective.id] = _open_ground(objective.position+back*70.0)
				# Main force station: ahead of the gun line, outside tank range. The guns follow once it is there.
				view.waypoints["station:"+objective.id] = _open_ground(objective.position+back*100.0)
			for outpost: Dictionary in view.outposts:
				# Small ISR can observe beyond its 270-unit launch target; keep the crew behind the line.
				view.waypoints["isr_stage:"+outpost.id] = _open_ground(outpost.position+outpost.position.direction_to(Map.hub_anchor(side))*300.0)
		for item: Dictionary in view.own.economy.structures:
			for site: Dictionary in item.get("sites",[]):
				if not controller._behind(site.position,view): view.waypoints["secure:"+site.id] = site.position
	return view

func _defensive_sites(side: String, view: Dictionary) -> Array:
	var out := []
	for hold: Dictionary in view.holds:
		var aim: Vector2 = view.objectives[0].position if not view.objectives.is_empty() else hold.position
		var forward: Vector2 = hold.position.direction_to(aim)
		var previous := {}
		for stage in 9:
			var kind := "bunker" if stage == 0 else "trench"
			var point: Vector2 = forces.work_position(kind,hold.position-forward*25.0+Vector2(0,20.0)) if stage == 0 else forces.work_position(kind,hold.position+forward*(25.0+float(stage-1)*Field.FINE))
			var built: String = forces.built_at(point)
			var work: Dictionary = forces.work_site_at(point)
			var eligible: bool = stage == 0 or (not previous.is_empty() and previous.state == "built" and view.own.units.any(func(u): return u.kind == "rifle" and u.position.distance_to(previous.position) <= 8.0))
			if stage == 1: eligible = out.any(func(s): return s.id == hold.id+":0" and s.state == "built" and view.own.units.any(func(u): return u.kind == "rifle" and u.position.distance_to(s.position) <= 8.0))
			if stage > 0 and built == "" and work.is_empty() and forces.work_error(kind,point,side) != "": break
			var site := {"id":hold.id+":"+str(stage),"position":point,"works":[kind] if stage > 0 else ["bunker","trench"],
				"state":"built" if built != "" else ("under_way" if not work.is_empty() else "empty"),"work":built if built != "" else work.get("kind",""),
				"remaining":work.get("remaining",0.0),"attended":work.get("attended",false),"occupant":"","eligible":eligible,"forward":stage > 0}
			if stage == 0 and site.state == "empty" and forces.work_error(kind,point,side) != "": continue
			out.append(site)
			previous = site
	return out

func blue_observation() -> Dictionary:
	return observation("blue",blue_knowledge,blue_orders)

func _set_rallies(side := "red") -> void:
	var point := staging(side)
	var producer = red_production if side == "red" else production
	var name: String = fronts_name if side == "red" else blue_name
	var roster: Array = (forces._enemies if side == "red" else forces._units).values()
	var lifts := name == "helicopter_flank" and roster.any(func(u): return u.get("variant","") == "chinook")
	for building: Dictionary in producer.buildings.values():
		if side == "red" or building.kind in RALLY_KINDS:
			var pickup: Vector2 = building.position+Vector2(0,18)
			# Only one Chinook load (two companies) waits at the hub; everyone else marches forward.
			var waits: bool = lifts and building.kind == "barracks" and roster.filter(func(u): return u.get("variant","") == "infantry" 				and u.position.distance_to(pickup) <= Scripted.HOME_RADIUS).size() < 2
			building.rally = pickup if waits else point
			building.rally_set = true

func _decide(trigger: String) -> void:
	if targets().is_empty(): return # Red holds every outpost: the world has ended the game.
	_set_rallies()
	super(trigger)

func _configure_combined_arms(scripted) -> void:
	if start_preset != "combined_arms" or not (scripted is Scripted): return
	scripted.personality["push_after"] = 0.0
	scripted.personality["hold_works"] = false

func _start_blue(scripted) -> void:
	blue_provider = scripted
	_configure_combined_arms(blue_provider)
	blue_orders.faction = "blue"
	blue_knowledge.side = "blue"
	_blue_ids = _red_units("blue").keys()
	_set_rallies("blue")

# The world steps Blue's economy, production and combat; this gives the scripted Blue its sight, order tracking and
# decisions (match._blue_turn's work on the live clock, which advances several ticks a call).
func advance(delta: float, world) -> void:
	super(delta,world)
	if blue_provider == null or result != "": return
	if blue_provider is External:
		_poll_blue_external(world)
		if "budget limit:" in provider.last_error or "budget limit:" in blue_provider.last_error:
			world.duel_paused = true
			world.notify("Model budget limit reached. Battle paused; no further model requests.")
			return
	if tick-_blue_last_look >= KNOWLEDGE_TICKS:
		_blue_last_look = tick
		for id: String in blue_knowledge.update(forces,time()):
			_blue_events.append({"kind":"first_contact","id":id,"time":time()})
	blue_orders.track(forces,time())
	for event: Dictionary in blue_orders.drain_events():
		_blue_events.append({"kind":"order_"+event.status,"order":event.order,"type":event.type,"time":event.time})
	for id: String in _blue_ids:
		if not forces._units.has(id): _blue_events.append({"kind":"unit_lost","id":id,"time":time()})
	_blue_ids = _red_units("blue").keys()
	for id: String in blue_orders.queued.keys():
		if not production.buildings.has(id):
			blue_orders.building_lost(id,time())
			_blue_events.append({"kind":"building_lost","id":id,"time":time()})
	_blue_builders()
	var scheduled := tick-_blue_last_decision >= DECISION_TICKS
	var by_event := not _blue_events.is_empty() and tick-_blue_last_decision >= EVENT_GAP_TICKS
	if blue_provider is External:
		if blue_request.is_empty() and Time.get_ticks_msec() >= _blue_retry_after and (scheduled or by_event) and not targets("blue").is_empty():
			_set_rallies("blue")
			var seen := blue_observation()
			var actions := Orders.available(seen,forces)
			var context := {"match_id":match_id+"/blue","side":"blue","time":time(),"tick":tick,"decision":blue_decision,
				"trigger":"tick" if scheduled else "event","events":_blue_events.duplicate(true)}
			blue_request = {"observation":seen,"actions":actions,"context":context}
			blue_provider.begin_decision(seen,actions,context)
			_blue_last_decision = tick
			_blue_events.clear()
	elif (scheduled or by_event) and not targets("blue").is_empty():
		_set_rallies("blue")
		_decide_blue()
		_blue_last_decision = tick

func _poll_blue_external(world) -> void:
	if blue_request.is_empty(): return
	var choice: Dictionary = blue_provider.poll_decision()
	if choice.is_empty(): return
	blue_knowledge.update(forces,time())
	var current := blue_observation()
	var issued: Array = choice.get("orders",[])
	var executions := []
	for order: Dictionary in issued:
		var done: Dictionary = blue_orders.execute(order,current,forces,time(),
			{"production":production,"economy":game.economy,"diplomacy":blue_diplomacy,"mining":mining,"decision_observation":blue_request.observation})
		executions.append(done)
		if done.status == "rejected": _tally("blue","%s: %s" % [order.get("type",""),done.reason])
	blue_provider.report(issued,executions)
	blue_annotation = choice.get("annotation","")
	if choice.get("meta",{}).has("error"):
		world.notify("BLUE: "+blue_annotation)
		_blue_retry_after = Time.get_ticks_msec()+10000
	blue_decision += 1
	blue_request.clear()

func poll_pending(world) -> void:
	_poll_external(world)
	if blue_provider is External:
		_poll_blue_external(world)

# A Blue Bulldozer sent to build by an order works through the world's build queue (world.builder_workers).
func _blue_builders() -> void:
	_builders("blue") # Ends finished or lost projects (clears build_project).
	for unit: Dictionary in forces._units.values():
		var project: String = unit.get("build_project","")
		if project != "" and unit.get("build_queue",[]).is_empty():
			unit["build_queue"] = [project]

func _decide_blue() -> void:
	var seen := blue_observation()
	var actions := Orders.available(seen,forces,not (blue_provider is Scripted))
	var context := {"match_id":match_id+"/blue","side":"blue","time":time(),"tick":tick,"decision":blue_decision,"trigger":"tick",
		"events":_blue_events.duplicate(true)}
	var choice: Dictionary = blue_provider.decide(seen,actions,context)
	for order: Dictionary in choice.get("orders",[]):
		var done: Dictionary = blue_orders.execute(order,seen,forces,time(),{"production":production,"economy":game.economy,"diplomacy":blue_diplomacy,"mining":mining})
		if done.status == "rejected": _tally("blue","%s: %s" % [order.get("type",""),done.reason])
	blue_decision += 1
	_blue_events.clear()

# The world reports units its Blue factories finish (world._commander_unit_built).
func blue_unit_built(building: String, id: String) -> void:
	if blue_provider == null: return
	blue_orders.unit_built(building,id,time())
	_built.blue += 1
	_blue_events.append({"kind":"unit_built","id":id,"time":time()})

func _tally(side: String, reason: String) -> void:
	rejected[side][reason] = int(rejected[side].get(reason,0))+1

func _record(key: String, row: Dictionary) -> void:
	if key == "decisions" and row.get("side","red") == "red":
		var issued: Array = row.decision.orders
		for i in issued.size():
			if row.decision.executions[i].status == "rejected": _tally("red","%s: %s" % [issued[i].get("type",""),row.decision.executions[i].reason])
	super(key,row)

func _step_economy(delta: float) -> void:
	super(delta)
	red_economy.step_outposts(delta,OutpostCapture.held(outposts(),"red"),red_production)

# Red's new units take free ring slots round the rally point, as the world gives Blue's (world.rally_slot), so Red's
# reinforcements do not stack on the staging point (which put them in rifle reach of their own outpost's bunker).
func _red_rally(rally: Vector2, id: String) -> Vector2:
	return game.rally_slot(rally,id,forces._enemies,true)

func _end_result() -> String:
	return "" # The world's outpost rule (fronts_result) ends the fronts game.

# Bulldozer sites: a free deposit near the side's hub for a mine, otherwise open ground behind the hub.
func _structure_site(kind: String, side := "red") -> Dictionary:
	var hub := Map.hub_anchor(side)
	var resource: String = Data.BUILDINGS[kind].get("deposit","")
	if resource != "":
		var best := {}
		for deposit: Dictionary in mining.deposits:
			if deposit.get("resource","gold") == resource and deposit.owner == "" and deposit.position.distance_to(hub) < 300.0 \
					and (best.is_empty() or deposit.position.distance_to(hub) < best.position.distance_to(hub)):
				best = deposit
		return {} if best.is_empty() else {"position":best.position}
	if kind == "oil_well": return {}
	return {"position":_open_near(red_production if side == "red" else production,hub+Vector2(60 if side == "red" else -60,0))}

func export_live() -> Dictionary:
	var data := super()
	data["fronts"] = fronts_name
	data["start"] = start_preset
	data["tactics"] = provider.export_tactics() if provider.has_method("export_tactics") else {}
	data.red_production.erase("oil") # The world saves the shared pipe network.
	if blue_provider != null and not (blue_provider is External):
		data["blue"] = {"name":blue_name,"provider_state":{"phase":blue_provider.phase,"scout":blue_provider.scout,"wave":blue_provider.wave.duplicate(),
			"initial":blue_provider._initial_strength,"wave_strength":blue_provider._wave_strength,"wave_target":blue_provider._wave_target},
			"decision":blue_decision,"knowledge":blue_knowledge.export_state(),"orders":blue_orders.export_state(),"events":_blue_events.duplicate(true),
			"ids":_blue_ids.duplicate(),"last_decision":_blue_last_decision,"last_look":_blue_last_look}
		data.blue["tactics"] = blue_provider.export_tactics()
	return data

func restore_live(data: Dictionary) -> void:
	var shared = red_production.oil
	red_production.oil = OilNetwork.new() # A scratch network takes the import; Red keeps the map's.
	data = data.duplicate(true)
	data.red_production["oil"] = red_production.oil.export_state()
	super(data)
	red_production.oil = shared
	Field.sync_pipes(shared.pipes) # The scratch import cleared the shared pipe cells vehicles path round.
	fronts_name = str(data.get("fronts",fronts_name))
	start_preset = str(data.get("start",start_preset))
	if not data.get("external",false): # The base restore already rebuilt an external red helper.
		provider = DifficultyStrategy.new(data.settings) if data.settings.get("difficulty","easy") != "easy" else Strategy.new(data.settings)
		provider.restore_tactics(data.get("tactics",{}))
		_configure_combined_arms(provider)
	if not data.has("blue"): return
	var saved: Dictionary = data.blue
	blue_name = saved.name
	var scripted = provider_for(blue_name,str(saved.tactics.get("difficulty","easy")))
	var state: Dictionary = saved.provider_state
	scripted.phase = state.phase
	scripted.scout = state.scout
	scripted.wave = state.wave.duplicate()
	scripted._initial_strength = state.initial
	scripted._wave_strength = state.wave_strength
	scripted._wave_target = state.wave_target
	scripted.restore_tactics(saved.tactics)
	_start_blue(scripted)
	blue_decision = saved.decision
	blue_knowledge.reports = saved.knowledge.reports.duplicate(true)
	blue_knowledge.visible.clear()
	for id: String in saved.knowledge.visible: blue_knowledge.visible[id] = true
	blue_orders.next_id = saved.orders.next_id
	blue_orders.orders = saved.orders.orders.duplicate(true)
	blue_orders.assigned = saved.orders.assigned.duplicate()
	blue_orders.queued = saved.orders.queued.duplicate(true)
	_blue_events = saved.events.duplicate(true)
	_blue_ids = saved.ids.duplicate()
	_blue_last_decision = saved.last_decision
	_blue_last_look = saved.last_look

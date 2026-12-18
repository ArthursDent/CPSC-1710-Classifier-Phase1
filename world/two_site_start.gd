extends RefCounted

# A development fixture built from the same catalogue constructors and scenario
# constants as the existing starts. It never installs simultaneous economies.
const Map = preload("res://shared/two_site_map.gd")
const World = preload("res://shared/world.gd")
const Forces = preload("res://campaign/forces.gd")
const Economy = preload("res://campaign/economy.gd")
const Mining = preload("res://campaign/mining.gd")
const Fuel = preload("res://campaign/fuel.gd")
const Diplomacy = preload("res://campaign/diplomacy.gd")
const Production = preload("res://campaign/production.gd")
const Data = preload("res://campaign/production_data.gd")
const Registry = preload("res://world/site_registry.gd")
const Field = preload("res://campaign/battlefield.gd")
const REVISION := 1
const OutpostCapture = preload("res://campaign/outpost_capture.gd")
const TRADE_EDGE_M := {"blue":-1585.0,"red":4415.0} # The map's x edges before the rear-hub strips (metres).

static func error(site: String, template: String) -> String:
	if site not in ["blue_north","blue_south","red_north","red_south"]:
		return "Unknown development site: "+site
	if template not in ["normal","fronts","ridge_pass"] or site.begins_with("red"): # "normal" is the combat playtest arena.
		return "Supported starts: the Blue Fronts or Ridge Pass start (or the combat playtest arena)"
	if template == "ridge_pass" and site != "blue_north": return "Ridge Pass starts at blue_north"
	return ""

# Both of a side's sites in one game, switched with Tab.
static func paired(template: String) -> bool:
	return template in ["fronts","ridge_pass"]

static func setup(game, site: String, template: String) -> void:
	if template == "ridge_pass": Map.configure(true,true,"ridge_pass")
	if paired(template): _setup_pair(game,site,template)
	else: _setup_site(game,site,template)
	if template in ["fronts","ridge_pass"]:
		Map.configure(true,true,"ridge_pass" if template == "ridge_pass" else "") # Before roads and works, which read the ground.
		Field.terrain_at(Vector2.ZERO) # Reset the road caches now, or the next read would drop the roads laid below.
	lay_hub_roads(game.forces,template)
	if template in ["fronts","ridge_pass"]:
		game.map_template = template
		_make_outposts(game,site.get_slice("_",0))
		_add_rear_hub(game,site.get_slice("_",0))
		_place_front_armies(game,site.get_slice("_",0))
		_add_enemy_side(game,"red")
		_add_outpost_records(game,"blue")
		_drop_forward_resources(game)
	game.forces.field.warm_vehicle_solids()

# The old forward sites' deposits and wells go; each rear hub keeps its copy of the set.
static func _drop_forward_resources(game) -> void:
	var oil = game.production_view.production.oil
	for list: Array in [game.mining.deposits,oil.reservoirs]:
		for i in range(list.size()-1,-1,-1):
			if Map.forward_resource(str(list[i].id)): list.remove_at(i)
	oil._cache.clear()

# Project 1 slice 2b: each forward base becomes an outpost, a 50 m trench across the front with a bunker at each end and
# a Logistics Center. General construction needs a new Construction Center. The old buildings, units and pipes go; trade trucks
# move to the hub and wait on the map's true rear edge level with it.
const TRENCH_AHEAD := 25.0 # Map units in front of the old Center, towards the enemy.
static func _make_outposts(game, side: String) -> void:
	var forces: Forces = game.forces
	var toward := -1.0 if side == "red" else 1.0
	var hub: String = side+"_hub"
	var trucks: Dictionary = forces._enemies if side == "red" else forces._neutrals
	var roster: Dictionary = forces._enemies if side == "red" else forces._units
	var moved := 0
	for id: String in trucks.keys():
		var truck: Dictionary = trucks[id]
		if truck.kind != "delivery_truck" or truck.get("home_site_id","") != side+"_north": continue
		trucks.erase(id)
		truck.id = hub+"_"+id.trim_prefix(side+"_north_")
		truck.home_site_id = hub
		truck.position = _hub_truck_home(side,moved)
		truck.home_position = truck.position
		trucks[truck.id] = truck
		moved += 1
	for site: String in Registry.site_ids(side):
		for list: Dictionary in [roster,trucks]:
			for id: String in list.keys():
				if list[id].get("home_site_id","") == site: list.erase(id)
		var production: Production = game.registry.records[site].production
		production.buildings.clear()
		var id := _add_logistics_center(game,production,Map.site_anchor(site))
		production.outpost = true
		if id != "": _seed_outpost_freight(production.buildings[id])
		_dig_outpost(forces,outpost_zone(site),side)
	game.registry.records[side+"_north"].production.oil.pipes.clear() # The hub lays its own.
	game.registry.refresh_buildings()
	forces.set_world_buildings(game.registry.buildings)

# On the map's rear edge, just inside, level with the hub; the nearest passable ground along the edge.
static func _hub_truck_home(side: String, index: int) -> Vector2:
	var x: float = Map.BOUNDS.end.x-1.0 if side == "red" else Map.BOUNDS.position.x+1.0
	var y: float = Map.hub_anchor(side).y+16.0*index
	for step in 200:
		for sign in [1.0,-1.0]:
			var at := Vector2(x,y+sign*step*2.0)
			if World.passable(at,"technical"): return at
	push_error("No passable rear edge for the hub's trucks")
	return Vector2(x,y)

# The middle of a forward site's trench, TRENCH_AHEAD in front of its old Center towards the enemy, on a coarse cell
# boundary; also the centre of the zone where the outpost is taken (slice 3a).
static func outpost_zone(site: String) -> Vector2:
	var anchor := Map.site_anchor(site)
	var toward := -1.0 if site.begins_with("red") else 1.0
	return Vector2(anchor.x+toward*TRENCH_AHEAD,roundf(anchor.y/Field.CELL_SIZE)*Field.CELL_SIZE)

# The trench runs north-south, centred on a coarse cell boundary so each end bunker has its own cell.
static func _dig_outpost(forces: Forces, front: Vector2, side: String) -> void:
	if Map.ridge_pass:
		_dig_ridge_outpost(forces,front,side)
		return
	var field = forces.field
	var boundary := front.y
	var half := 25.0/World.METRES_PER_UNIT
	var top := Field.fine_key(Vector2(front.x,boundary-half+Field.FINE*0.5))
	var cells := Forces.wall_cells(top,top+Vector2i(0,9))
	for cell: Vector2i in cells:
		var error := forces.work_error("trench",Field.key_center(cell),side,false)
		if error != "": push_error("Outpost trench: "+error)
		field.structures[cell] = "trench"
		field.structure_sides[cell] = side
		forces.wall_axes[cell] = Vector2i.DOWN
	forces.piece_poses.merge(Forces.line_poses(cells))
	for end in [-1.0,1.0]:
		var at: Vector2 = forces.work_position("bunker",Vector2(front.x,boundary+end*(half+10.0/World.METRES_PER_UNIT)))
		var error := forces.work_error("bunker",at,side,false)
		if error != "": push_error("Outpost bunker: "+error)
		var cell := Field.work_key("bunker",at)
		field.structures[cell] = "bunker"
		field.structure_sides[cell] = side
		field.structure_positions[cell] = at
	forces.replan_vehicles()

# Ridge Pass only: 100 m face plus two connected 25 m returns; open at the rear.
static func _dig_ridge_outpost(forces: Forces, front: Vector2, side: String) -> void:
	var toward := -1 if side == "red" else 1
	var top := Field.fine_key(front-Vector2(0,50.0/World.METRES_PER_UNIT)+Vector2(0,Field.FINE*0.5))
	var bottom := top+Vector2i(0,19)
	var cells: Array[Vector2i] = []
	for i in range(5,0,-1): cells.append(top-Vector2i(toward*i,0))
	cells.append_array(Forces.wall_cells(top,bottom))
	for i in range(1,6): cells.append(bottom-Vector2i(toward*i,0))
	for i in cells.size():
		var cell: Vector2i = cells[i]
		var error := forces.work_error("trench",Field.key_center(cell),side,false)
		if error != "": push_error("Ridge Pass trench: "+error)
		forces.field.structures[cell] = "trench"
		forces.field.structure_sides[cell] = side
		forces.wall_axes[cell] = Vector2i.DOWN if i >= 5 and i < 25 else Vector2i.RIGHT
	forces.piece_poses.merge(Forces.line_poses(cells))
	for end in [-1.0,1.0]:
		var at := forces.work_position("bunker",front+Vector2(0,end*65.0/World.METRES_PER_UNIT))
		var error := forces.work_error("bunker",at,side,false)
		if error != "": push_error("Ridge Pass bunker: "+error)
		var cell := Field.work_key("bunker",at)
		forces.field.structures[cell] = "bunker"
		forces.field.structure_sides[cell] = side
		forces.field.structure_positions[cell] = at
	forces.replan_vehicles()

# Project 1 slice 2 rear base (three-projects.md): Barracks, Logistics Center, Construction Center with 1 Bulldozer,
# Gold Mine with 1 Miner, Vehicle Factory, and 1 Oil Well with its Refinery and pipeline, laid out like the
# prepared Blue base round its Center (mirrored for Red). Offsets are map units from the hub centre.
const HUB_BUILDINGS := [["construction_center",Vector2(0,0)],["barracks",Vector2(-10,-18)],["vehicle_factory",Vector2(10,-18)],
	["gold_mine",Vector2(50,0)],["oil_well",Vector2(-42,-3)],["refinery",Vector2(-42,22)]]
const HUB_UNITS := [["bulldozer",Vector2(23,-3)],["miner",Vector2(50,17)]]
const HUB_GOLD := Vector2(50,10)
# Project 1 slice 3c (user, 2026-11-28): a free iron deposit at each hub, mirrored, so either side can build the Iron Mine,
# Steel Mill and Helo Factory chain (iron otherwise lies only at the outposts, where only works may be built).
const HUB_IRON := Vector2(40,45)
const EXPORT_HUB_INSET := 9.0 # Map units in from the rear edge: the Export Hub stands on the map's edge (user, 2026-11-28).
static func _add_hub_deposits(game, side: String, oil) -> void:
	var hub := side+"_hub"
	# The old base deposit set round the hub (playtest 2026-11-28 #3): more gold, rare earth and undiscovered oil.
	for node: Dictionary in Map.hub_edit().resources:
		if node.side != side: continue
		var entry := {"id":node.id,"source_id":node.id.get_slice(":",1),"home_site_id":hub,"credited_site_id":hub,"position":Map.point(node.position_m)}
		if node.kind == "oil":
			entry["known"] = false
			oil.reservoirs.append(entry)
			continue
		entry.merge({"district":"central","owner":side if node.kind == "gold" else "","capture":0.0,"resource":node.kind})
		if node.has("open_approach_m"): entry["open_approach"] = Map.point(node.open_approach_m)
		game.mining.deposits.append(entry)
	var flip := Vector2(-1,1) if side == "red" else Vector2.ONE
	game.mining.deposits.append({"id":hub+":IRON","source_id":"HUB-IRON","home_site_id":hub,"credited_site_id":hub,"district":"central",
		"position":Map.hub_anchor(side)+HUB_IRON*flip,"owner":"","capture":0.0,"resource":"iron"})
static func _add_rear_hub(game, side: String) -> void:
	var registry = game.registry
	var hub: String = side+"_hub"
	var anchor := Map.hub_anchor(side)
	var flip := Vector2(-1,1) if side == "red" else Vector2.ONE
	var shared = registry.records[side+"_north"].economy
	var production := Production.new()
	production.home_site_id = hub
	production.side = side
	production.id_prefix = hub+"_"
	production.oil = registry.records[side+"_north"].production.oil
	game.mining.deposits.append({"id":hub+":GOLD","source_id":"HUB-GOLD","home_site_id":hub,"credited_site_id":hub,"district":"central",
		"position":anchor+HUB_GOLD*flip,"owner":side,"capture":0.0,"resource":"gold"})
	_add_hub_deposits(game,side,production.oil)
	production.oil.reservoirs.append({"id":hub+":OIL","source_id":"HUB-OIL","home_site_id":hub,"credited_site_id":hub,
		"position":anchor+HUB_BUILDINGS[4][1]*flip,"known":true})
	for spec: Array in HUB_BUILDINGS:
		var id := production.add_building(spec[0],anchor+spec[1]*flip,true)
		production.buildings[id]["home_site_id"] = hub
		production.buildings[id]["credited_site_id"] = hub
	production.oil.prepare_base(production,anchor)
	var diplomacy := Diplomacy.new()
	diplomacy.side = side
	# The hub goes first: it steps the shared economy, and Tab runs hub, north, south.
	var records: Dictionary = registry.records.duplicate()
	registry.records.clear()
	registry.add(hub,shared,production,diplomacy,Fuel.new())
	registry.records.merge(records)
	for id: String in registry.records: registry.records[id].economy = shared
	registry.shared_economy = true
	shared.income_per_minute = float(Production.Data.SETTINGS.get("fronts_base_income",10.0)) # Outposts add theirs each tick.
	registry.attach(game.forces)
	registry.activate(game,hub)
	_add_logistics_center(game,production,anchor)
	# The Export Hub starts built on the rear edge, level with the logistics hub, with no road. The import trucks wait
	# beside it and drive from there to the Embassy.
	var edge: float = Map.BOUNDS.end.x-EXPORT_HUB_INSET if side == "red" else Map.BOUNDS.position.x+EXPORT_HUB_INSET
	_place_export_hub(game,production,Vector2(edge,anchor.y),hub)
	_park_trucks_at_export_hub(game,side,production)
	for spec: Array in HUB_UNITS:
		var at: Vector2 = anchor+spec[1]*flip
		var id: String = game.forces.add_enemy_product(spec[0],at) if side == "red" else game.forces.add_product(spec[0],at)
		(game.forces._enemies if side == "red" else game.forces._units)[id]["home_site_id"] = hub
	registry.activate(game,game.map_site_id)
	registry.refresh_buildings()
	game.forces.set_world_buildings(registry.buildings)

static func _park_trucks_at_export_hub(game, side: String, production: Production) -> void:
	var yards: Array = production.buildings.values().filter(func(b): return b.get("export_hub",false))
	if yards.is_empty(): return
	var trucks: Dictionary = game.forces._enemies if side == "red" else game.forces._neutrals
	var index := 0
	for truck: Dictionary in trucks.values():
		if truck.kind != "delivery_truck" or truck.get("home_site_id","") != side+"_hub": continue
		truck.position = yards[0].position+Vector2(-6.0 if index%2 == 0 else 6.0,10.0+8.0*floorf(index/2.0))
		truck.home_position = truck.position
		index += 1

# Project 1 (2026-11-27): finished roads from each side's hub to both of its forward sites, in a V.
# Drawn turned along the true line, like a dragged road.
static func lay_hub_roads(forces: Forces, template := "") -> void:
	if template in ["fronts","ridge_pass"]:
		register_main_roads()
		for cell: Vector2i in Field.paved_cells: Field.road_cells[cell] = true
		return
	for road: Dictionary in Map.hub_edit().roads_m:
		var cells := Forces.wall_cells(Field.fine_key(Map.point(road.line_m[0])),Field.fine_key(Map.point(road.line_m[1])))
		for cell: Vector2i in cells: Field.road_cells[cell] = true
		forces.piece_poses.merge(Forces.line_poses(cells))

# The fronts roads are 24 m wide (user, 2026-11-28): each hub's V to its forward sites. The Export Hub behind the hub
# gets no road until the player builds one (user, same day). Derived from the map, so a load calls this too.
const MAIN_ROAD_HALF := 12.0/(4000.0/960.0) # Map units.
static func register_main_roads() -> void:
	Field.main_roads.clear()
	Field.paved_cells.clear()
	for road: Dictionary in Map.hub_edit().roads_m:
		Field.main_roads.append([Map.point(road.line_m[0]),Map.point(road.line_m[1]),str(road.side)])
	for road: Array in Field.main_roads:
		var box := Rect2(road[0],Vector2.ZERO).expand(road[1]).grow(MAIN_ROAD_HALF)
		var low := Field.fine_key(box.position)
		var high := Field.fine_key(box.end)
		for y in range(low.y,high.y+1):
			for x in range(low.x,high.x+1):
				var cell := Vector2i(x,y)
				var at := Field.key_center(cell)
				if Map.BOUNDS.has_point(at) and at.distance_to(Geometry2D.get_closest_point_to_segment(at,road[0],road[1])) <= MAIN_ROAD_HALF:
					Field.paved_cells[cell] = true

# The project 1 starting army at each of the player's forward sites, in place of the prepared start's fighting units.
const FRONT_ARMY := ["infantry","infantry","technical","technical","engineer","engineer_technical"]
const FIGHTING := ["infantry","technical","drone_infantry","anti_armor","engineer","engineer_technical","commander"]
static func _place_front_armies(game, side: String) -> void:
	var forces: Forces = game.forces
	var roster: Dictionary = forces._enemies if side == "red" else forces._units
	for id: String in roster.keys():
		if roster[id].get("variant","") in FIGHTING: roster.erase(id)
	var toward := -1.0 if side == "red" else 1.0
	for site: String in Registry.site_ids(side):
		var anchor := Map.site_anchor(site)
		var placed := 0
		for step in 400:
			if placed == FRONT_ARMY.size(): break
			# Rows of three, a little in front of the base towards the enemy.
			var at := anchor+Vector2(toward*(40.0+floorf(step/3.0)*6.0),((step%3)-1)*6.0)
			if not Field.passable(at,"technical") or game.all_buildings().values().any(func(b): return Production.footprint_rect(b.kind,b.position).grow(2.0).has_point(at)):
				continue
			var id := forces.add_enemy_product(FRONT_ARMY[placed],at) if side == "red" else forces.add_product(FRONT_ARMY[placed],at)
			roster[id]["home_site_id"] = site
			placed += 1
		if placed < FRONT_ARMY.size(): push_error("No room for the starting army at "+site)

# Both same-team prepared starts at once, each built by the single-site constructor, then merged into
# one movement simulation with separate site records. `viewed` is the site shown first.
static func _setup_pair(game, viewed: String, template := "prepared_pair") -> void:
	var registry := Registry.new()
	var forces = null
	var oil = null
	for site: String in Registry.site_ids(viewed.get_slice("_",0)):
		_setup_site(game,site,"prepared",oil,"ridge_pass" if template == "ridge_pass" else "")
		oil = game.production_view.production.oil
		registry.add(site,game.economy,game.production_view.production,game.diplomacy,game.fuel)
		if forces == null:
			forces = game.forces
			continue
		forces._units.merge(game.forces._units)
		forces._enemies.merge(game.forces._enemies)
		forces._neutrals.merge(game.forces._neutrals)
		forces._next_number = maxi(forces._next_number,game.forces._next_number)
	game.forces = forces
	game.map_site_id = viewed
	registry.attach(forces)
	registry.activate(game,viewed)
	registry.refresh_buildings()
	game.registry = registry
	game.focus = World.to_metres(Map.site_anchor(viewed))
	forces.set_world_buildings(registry.buildings)

static func _setup_site(game, site: String, template: String, oil = null, variant := "") -> void:
	# First take a pristine source-constructor snapshot in its native frame.
	# No terrain, fog or visual nodes have been initialized at this point.
	Map.configure(false)
	game.map_site_id = site
	game.map_template = template
	game.forces = Forces.new()
	game.forces.theatre = true
	game.economy = Economy.new()
	if template == "prepared": game.economy.income_per_minute = 0.0
	game.economy.stockpiles.fuel = Fuel.STARTING_FUEL
	Economy.seed_starting_ammo(game.economy)
	game.diplomacy = Diplomacy.new()
	var red := site.begins_with("red")
	game.diplomacy.side = "red" if red else "blue"
	var production := Production.new()
	production.id_prefix = "R" if red else ""
	game.production_view.production = production
	var source_anchor := Vector2(940,290) if red else Vector2(212,333)
	var buildings: Array = []
	var products: Array = []
	game.economy.population = float(Data.SETTINGS.get("population_start",300.0))
	game.economy.working_age = float(Data.SETTINGS.get("population_working_start",150.0))
	if template == "normal":
		game.economy.gold = float(Data.SETTINGS.starting_gold)
		buildings = game.STARTING_BUILDINGS.duplicate(true)
		products = [["infantry",Vector2(196,257)],["bulldozer",Vector2(235,330)]]
	elif red:
		game.economy.gold = game.LiveCommander.RED_START_GOLD
		buildings = game.LiveCommander.RED_BUILDINGS.duplicate(true)
		buildings.append_array([["oil_well",Vector2(940,365)],["refinery",Vector2(940,395)]])
		products = game.LiveCommander.RED_FORCE.duplicate(true)
		products.append(["drone_infantry",Vector2(865,290)])
	else:
		game.economy.gold = game.LiveCommander.BLUE_START_GOLD
		buildings = game.LiveCommander.BLUE_BUILDINGS.duplicate(true)
		buildings.append_array(game.LiveCommander.BLUE_ECONOMY_BUILDINGS.duplicate(true))
		buildings.append_array([["uav_factory",Vector2(250,285)],["embassy",Vector2(275,315)],
			["oil_well",Vector2(170,330)],["refinery",Vector2(170,355)]])
		products = [["bulldozer",Vector2(235,330)]]
		products.append_array(game.LiveCommander.BLUE_FORCE.duplicate(true))
		products.append_array(game.LiveCommander.BLUE_ECONOMY_FORCE.duplicate(true))
		products.append(["drone_infantry",Vector2(285,285)])
	for spec: Array in buildings:
		var id := production.add_building(spec[0],spec[1],true)
		if red and spec[0] not in ["oil_well","refinery"]:
			production.buildings[id].rally = game.LiveCommander.RED_HOME
			production.buildings[id].rally_set = true
	for spec: Array in products:
		if red: game.forces.add_enemy_product(spec[0],spec[1])
		else: game.forces.add_product(spec[0],spec[1])
	game.diplomacy.initialize_trucks(game.forces)
	game.map_source_snapshot = {"buildings":production.buildings.duplicate(true),
		"units":(game.forces._enemies if red else game.forces._units).duplicate(true),
		"gold":game.economy.gold,"stocks":game.economy.stockpiles.duplicate(true),
		"population":game.economy.population,"working_age":game.economy.working_age,"anchor":source_anchor}
	Map.configure(true,variant == "ridge_pass",variant)
	var anchor: Vector2 = Map.site_anchor(site)
	var offset := anchor-source_anchor
	production.home_site_id = site
	production.side = "red" if red else "blue"
	production.id_prefix = site+"_"
	var rekeyed := {}
	for old_id: String in production.buildings:
		var building: Dictionary = production.buildings[old_id]
		building.id = site+"_"+old_id
		building.position += offset
		building.rally += offset
		building["credited_site_id"] = site
		building["home_site_id"] = site
		building["side"] = production.side
		if red and building.kind == "refinery":
			building.position = anchor+Vector2(-208.3333333333,125.0)/World.METRES_PER_UNIT
			building.rally = Production.default_rally("refinery",building.position)
		rekeyed[building.id] = building
	production.buildings = rekeyed
	var trucks := 0
	for roster: Dictionary in [game.forces._units,game.forces._enemies,game.forces._neutrals]:
		var translated := {}
		for old_id: String in roster:
			var unit: Dictionary = roster[old_id]
			unit.id = site+"_"+old_id
			unit.position += offset
			if unit.has("home_position"): unit.home_position += offset
			unit["home_site_id"] = site
			if unit.kind == "delivery_truck":
				# Wait on the team's old rear edge (before the hub strips), level with the Center, so trade times are
				# unchanged. Just inside: nothing drives off this map. Slice 2 moves trade to the rear hub.
				var edge: float = Map.point([TRADE_EDGE_M.red if red else TRADE_EDGE_M.blue,0.0]).x
				unit.position = Vector2(edge-1.0 if red else edge+1.0,anchor.y+16.0*trucks)
				unit.home_position = unit.position
				trucks += 1
			translated[unit.id] = unit
		roster.clear()
		roster.merge(translated)
	game.forces.controlled_side = "red" if red else "blue"
	game.forces.home_site_id = site
	game.forces.set_drone_economy(game.economy)
	if red: game.forces.red_drone_economy = game.economy
	game.mining = Mining.new()
	production.oil = oil if oil != null else Production.OilNetwork.new()
	if template == "prepared":
		production.oil.prepare_base(production,anchor)
		_add_logistics_center(game,production,anchor)
	_add_export_hub(game,production,site)
	game.fuel = Fuel.new()
	game.focus = World.to_metres(anchor)
	game.forces.set_world_buildings(production.buildings)

# The site's fixed Export Hub (user, 2026-11-26): a finished Rail Station, track east-west, on the ground the map
# marks for it (`export_hubs`), at the middle or the nearest clear spot to it.
static func _add_export_hub(game, production: Production, site: String) -> void:
	for hub: Dictionary in Map.definition().placement.map_edit_20261126.export_hubs:
		if hub.site != site: continue
		_place_export_hub(game,production,(Map.point([hub.extent_m[0],hub.extent_m[1]])+Map.point([hub.extent_m[2],hub.extent_m[3]]))*0.5,site)

static func _place_export_hub(game, production: Production, middle: Vector2, site: String) -> void:
	for ring in range(0,30,3):
		for step in (1 if ring == 0 else 16):
			var at := middle+Vector2.from_angle(TAU*step/16.0)*ring
			if production.placement_error("rail_station",at,null,INF,Vector2i.RIGHT) != "": continue
			var id := production.add_building("rail_station",at,true,Vector2i.RIGHT)
			production.buildings[id]["export_hub"] = true
			production.buildings[id]["workers"] = 0
			game.forces.set_world_buildings(production.buildings)
			return
	push_error("No room for the Export Hub of "+site)

# Prepared starts include a finished Logistics Center on the nearest clear ground behind the base.
static func _add_logistics_center(game, production: Production, anchor: Vector2) -> String:
	var at := _free_spot(game,production,"logistics_center",anchor)
	if not at.is_finite(): return ""
	var id := production.add_building("logistics_center",at,true)
	game.forces.set_world_buildings(production.buildings)
	return id

static func _seed_outpost_freight(building: Dictionary) -> void:
	building.local_freight = {}
	for good: String in Production.Data.AMMO_GOODS:
		building.local_freight[good] = maxi(0,int(Production.Data.SETTINGS["outpost_"+good]))

# The first ring spot round `anchor` where `kind` fits, clear of `production`'s buildings, enemy structures and units.
static func _free_spot(game, production: Production, kind: String, anchor: Vector2) -> Vector2:
	# Review SH5: the sweep mirrors with the site, starting away from the map's centre line and turning the mirrored way for Red.
	var centre := Map.BOUNDS.get_center()
	var blue_west := Map.hub_anchor("blue").x < centre.x
	var mirror := Vector2(1.0 if (anchor.x < centre.x) == blue_west else -1.0,-1.0 if anchor.y < centre.y else 1.0)
	for ring in range(10,60,4):
		for step in 24:
			var at: Vector2 = anchor+Vector2.from_angle(TAU*step/24.0+PI*0.5)*mirror*ring
			var rect := Production.footprint_rect(kind,at).grow(2.0)
			var crowded: bool = production.buildings.values().any(func(b): return Production.footprint_rect(b.kind,b.position).intersects(rect)) \
				or game.forces._enemies.values().any(func(u): return Production.footprint_rect(u.kind,u.position).intersects(rect) if u.get("structure",false) else rect.has_point(u.position)) \
				or game.forces._units.values().any(func(u): return rect.has_point(u.position))
			if not crowded and production.placement_error(kind,at) == "":
				return at
	push_error("No room for the starting "+kind)
	return Vector2.INF

# Project 1 slice 3a (user, 2026-11-28): Red's side mirrors the player's, held by enemy structures and units: an outpost
# (trench, two bunkers, Logistics Center) and the starting army at each forward site, and the rear hub with its
# buildings, Bulldozer and Miner. Red only defends until slice 3b gives it a commander and an economy.
static func _add_enemy_side(game, side: String) -> void:
	var forces: Forces = game.forces
	for site: String in Registry.site_ids(side):
		_dig_outpost(forces,outpost_zone(site),side)
		var id := _add_enemy_building(game,"logistics_center",_free_spot(game,_scratch(site,side),"logistics_center",Map.site_anchor(site)),site,side,true)
		if id != "": _seed_outpost_freight(forces._enemies[id])
	var hub := side+"_hub"
	var anchor := Map.hub_anchor(side)
	var flip := Vector2(-1,1) if side == "red" else Vector2.ONE
	for spec: Array in HUB_BUILDINGS:
		_add_enemy_building(game,spec[0],anchor+spec[1]*flip,hub,side)
	_add_enemy_building(game,"logistics_center",_free_spot(game,_scratch(hub,side),"logistics_center",anchor),hub,side)
	game.mining.deposits.append({"id":hub+":GOLD","source_id":"HUB-GOLD","home_site_id":hub,"credited_site_id":hub,"district":"central",
		"position":anchor+HUB_GOLD*flip,"owner":side,"capture":0.0,"resource":"gold"})
	_add_hub_deposits(game,side,game.production_view.production.oil)
	for spec: Array in HUB_UNITS:
		var id: String = forces.add_enemy_product(spec[0],anchor+spec[1]*flip)
		forces._enemies[id]["home_site_id"] = hub
	_place_front_armies(game,side)

static func _scratch(site: String, side: String) -> Production:
	var production := Production.new()
	production.home_site_id = site
	production.side = side
	production.id_prefix = "E_"+site+"_"
	return production

# An enemy building, finished, as an enemy structure; ids keep their site so a take can find them.
static func _add_enemy_building(game, kind: String, at: Vector2, site: String, side: String, outpost := false) -> String:
	if not at.is_finite(): return ""
	var production := _scratch(site,side)
	production.outpost = outpost
	production._next_number = game.forces._next_number
	game.forces._next_number += 1
	var id := production.add_building(kind,at,true)
	var building: Dictionary = production.buildings[id]
	building.home_site_id = site
	building.credited_site_id = site
	building.side = side
	game.forces.add_enemy_structure(building)
	return id

# One registry record per forward outpost of both sides, and the take zones. The player's own are already records;
# the enemy's get empty outpost records (sharing the side's economy and pipe network), not held, so Tab and the
# simulation skip them until they are taken.
static func _add_outpost_records(game, side: String) -> void:
	var registry = game.registry
	var hub: Dictionary = registry.records[side+"_hub"]
	for site: String in Registry.site_ids(OutpostCapture.other(side)):
		var production := Production.new()
		production.home_site_id = site
		production.side = side
		production.id_prefix = site+"_"
		production.oil = hub.production.oil
		production.outpost = true
		var diplomacy := Diplomacy.new()
		diplomacy.side = side
		registry.add(site,hub.economy,production,diplomacy,Fuel.new())
	registry.attach(game.forces)
	registry.activate(game,game.map_site_id)
	for site: String in Registry.site_ids("blue")+Registry.site_ids("red"):
		registry.outposts[site] = OutpostCapture.outpost(outpost_zone(site),site.get_slice("_",0))

# A taken outpost changes side with its buildings (Logistics Center; the trench and bunkers are side-less works).
# Taken from the player: its buildings become enemy structures and the view moves to the hub if it was there.
# Taken by the player: the enemy structures of that site become its record's buildings, with their damage.
static func flip_outpost(game, site: String) -> void:
	var registry = game.registry
	var owner: String = registry.outposts[site].owner
	var production: Production = registry.records[site].production
	var forces: Forces = game.forces
	if owner == registry.side():
		for id: String in forces._enemies.keys():
			var structure: Dictionary = forces._enemies[id]
			if not structure.get("structure",false) or structure.get("home_site_id","") != site: continue
			forces._enemies.erase(id)
			var built := production.add_building(structure.kind,structure.position,true)
			production.buildings[built].hp = minf(float(structure.hp),float(production.buildings[built].max_hp))
			if structure.has("local_freight"):
				production.buildings[built].local_freight = structure.local_freight
	else:
		for building: Dictionary in production.buildings.values():
			var id := _add_enemy_building(game,building.kind,building.position,site,owner,true)
			forces._enemies[id].hp = float(building.hp)
			if building.has("local_freight"):
				forces._enemies[id].local_freight = building.local_freight
		production.buildings.clear()
		if registry.active == site: registry.activate(game,registry.side()+"_hub")
	registry.refresh_buildings()
	forces.set_world_buildings(registry.buildings)

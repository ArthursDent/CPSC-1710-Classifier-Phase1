extends "res://campaign/commander/match.gd"

const Setup = preload("res://tools/strategy_maps/setup.gd")
const StartingPoints = preload("res://campaign/commander/starting_points.gd")
const Fuel = preload("res://campaign/fuel.gd")
const Layout = preload("res://tools/strategy_maps/original_layout.gd")
const Trade = preload("res://tools/strategy_maps/original_trade.gd")
var fuel_books := {"red":Fuel.new(),"blue":Fuel.new()}
var rejected := {"red":{},"blue":{}}
var accepted := {"red":0,"blue":0}

func _init(config: Dictionary) -> void:
	var red_tier := str(config.get("red_difficulty","easy"))
	var blue_tier := str(config.get("blue_difficulty","easy"))
	super(config.merged({"scenario":"economy","condition":"accelerated","fixed_interval":true,"win":"construction_center",
		"record":false,"provider":Setup.provider(config.red,red_tier,config.get("red_flags",{})),"blue_provider":Setup.provider(config.blue,blue_tier,config.get("blue_flags",{}))},true))
	Layout.apply()
	_mirror_start()
	# Both sides start with the same connected oil chain; commanders cannot lay pipes.
	for side: String in ["red","blue"]:
		var producer = red_production if side == "red" else production
		var home: Vector2 = Layout.mirror(BASE) if side == "red" else BASE
		for kind: String in ["oil_well","refinery"]:
			var site := _structure_site(kind,side)
			assert(not site.is_empty(),"No original-map "+kind+" site for "+side)
			_place(side,kind,site.position)
		producer.oil.prepare_base(producer,home)
		producer.homed_aircraft = forces.homed_aircraft
		producer.side = side
		for building: Dictionary in producer.buildings.values():
			if building.kind == "barracks":
				building.rally = building.position+Vector2(0,18)
				building.rally_set = true
	var pipes: Dictionary = production.oil.pipes.duplicate()
	pipes.merge(red_production.oil.pipes)
	forces.Battlefield.sync_pipes(pipes)
	_red_ids = _red_units().keys()
	_blue_ids = _red_units("blue").keys()
	_start_counts = {"red":_red_ids.size(),"blue":_blue_ids.size(),"red_hp":_hp(_red_units()),"blue_hp":_hp(_red_units("blue"))}
	StartingPoints.apply(self,str(config.get("start","start_1")))
	forces._update_observations()

func _mirror_start() -> void:
	forces._enemies.clear()
	red_production.buildings.clear()
	for building: Dictionary in production.buildings.values():
		var reflected := building.duplicate(true)
		reflected.id = "MIR-"+building.id
		reflected.position = Layout.mirror(building.position)
		reflected.rally = Layout.mirror(building.rally)
		red_production.buildings[reflected.id] = reflected
		forces.add_enemy_structure(reflected)
	for unit: Dictionary in forces._units.values():
		var reflected := unit.duplicate(true)
		reflected.id = "MIR-"+unit.id
		reflected.position = Layout.mirror(unit.position)
		if unit.has("home_position"): reflected.home_position = Layout.mirror(unit.home_position)
		if unit.has("watch_direction"): reflected.watch_direction = Vector2(-unit.watch_direction.x,unit.watch_direction.y)
		forces._enemies[reflected.id] = reflected
	for truck: Dictionary in forces._neutrals.values():
		forces.add_enemy_truck("MIR-"+truck.id,Layout.mirror(truck.position),truck.max_hp)
	red_diplomacy = Trade.new()
	red_diplomacy.side = "red"
	var west: Array = mining.deposits.filter(func(d): return d.position.x < Layout.WIDTH*0.5)
	mining.deposits.clear()
	for deposit: Dictionary in west:
		mining.deposits.append(deposit)
		var reflected := deposit.duplicate(true)
		reflected.id = "MIR-"+deposit.id
		reflected.position = Layout.mirror(deposit.position)
		if deposit.has("access"): reflected.access = forces.field.cell_at(Layout.mirror(forces.field.center_of(deposit.access)))
		if deposit.owner == "blue": reflected.owner = "red"
		mining.deposits.append(reflected)
	var oil_west: Array = production.oil.reservoirs.filter(func(r): return r.position.x < Layout.WIDTH*0.5)
	for producer in [production,red_production]:
		producer.oil.reservoirs.clear()
		producer.oil.pipes.clear()
		producer.oil._cache.clear()
		producer.oil.revision += 1
		for reservoir: Dictionary in oil_west:
			producer.oil.reservoirs.append(reservoir.duplicate(true))
			var reflected := reservoir.duplicate(true)
			reflected.id = "MIR-"+reservoir.id
			reflected.position = Layout.mirror(reservoir.position)
			producer.oil.reservoirs.append(reflected)

func _structure_site(kind: String, side := "red") -> Dictionary:
	var home: Vector2 = Layout.mirror(BASE) if side == "red" else BASE
	var producer = red_production if side == "red" else production
	var resource: String = Data.BUILDINGS[kind].get("deposit","")
	if resource != "" or kind == "oil_well":
		var nodes: Array = producer.oil.reservoirs if kind == "oil_well" else mining.deposits
		var reach := 250.0 if kind == "oil_well" else 300.0
		var nearby: Array = nodes.filter(func(d): return (d.get("known",false) if kind == "oil_well" else d.get("resource","gold") == resource and d.owner == "") and d.position.distance_to(home) < reach)
		nearby.sort_custom(func(a,b): return a.position.distance_to(home) < b.position.distance_to(home))
		for node: Dictionary in nearby:
			var at := _mine_site(kind,producer,node.position) if kind == "iron_mine" else Vector2(node.position)
			if at.is_finite() and producer.placement_error(kind,at,mining) == "": return {"position":at}
		return {}
	var away: Vector2 = Vector2.LEFT if side == "blue" else Vector2.RIGHT
	for ring in 12:
		for step in 8:
			var offset := Vector2.from_angle(TAU*step/8.0)*ring*6.0
			if side == "red": offset.x = -offset.x
			var at: Vector2 = home+away*45.0+offset
			if World.terrain_at(at) == "Open" and World.passable(at,"technical") and producer.buildings.values().all(func(b): return b.position.distance_to(at) >= 30.0):
				return {"position":at}
	return {}

func _red_sites(_side := "red") -> Array:
	return []

func observation(side := "red", faction_knowledge = null, faction_orders = null) -> Dictionary:
	var view := super(side,faction_knowledge,faction_orders)
	view.home = Layout.mirror(BASE) if side == "red" else BASE
	view.objectives = [{"id":"enemy_base","kind":"base","position":BASE if side == "red" else Layout.mirror(BASE)}]
	return Setup.observation(self,side,view)

func _step_economy(delta: float) -> void:
	super(delta)
	forces.fuel_empty = not fuel_books.blue.step(delta,production,blue_economy,forces.vehicle_fuel_seconds)
	forces.red_fuel_empty = not fuel_books.red.step(delta,red_production,red_economy,forces.red_vehicle_fuel_seconds)
	forces.vehicle_fuel_seconds = 0.0
	forces.red_vehicle_fuel_seconds = 0.0

func _record(key: String, row: Dictionary) -> void:
	if key != "execution" or row.has("type"): return
	var side: String = row.get("side","red")
	if row.get("status","") == "rejected":
		var reason: String = row.get("reason","")
		rejected[side][reason] = int(rejected[side].get(reason,0))+1
	elif row.get("status","") == "accepted": accepted[side] += 1

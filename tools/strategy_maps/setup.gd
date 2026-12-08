extends RefCounted

# Map adapters for free scripted balance batches; the fronts implementation stays unchanged.
const Fronts = preload("res://campaign/commander/fronts_commander.gd")
const DifficultyStrategy = preload("res://campaign/commander/difficulty_strategy.gd")
const Data = preload("res://campaign/production_data.gd")
const Field = preload("res://campaign/battlefield.gd")
const World = preload("res://shared/world.gd")
const NAMES := ["infantry_rush","armor","air","helicopter_flank","turtle","drone_raid","balanced","infantry_technical"]
const DIFFICULTIES := ["easy","medium","hard"]

static func provider(name: String, tier := "easy", flag_spec = {}):
	assert(name in NAMES,"Unknown strategy: "+name)
	assert(tier in DIFFICULTIES,"Unknown difficulty: "+tier)
	return Fronts.provider_for(name,tier,flag_spec)

static func open_ground(at: Vector2) -> Vector2:
	for ring in range(0,60,5):
		for step in 16:
			var point := at+Vector2.from_angle(TAU*step/16.0)*ring
			if World.terrain_at(point) == "Open" and World.passable(point,"technical"): return point
	return at

static func observation(controller, side: String, view: Dictionary) -> Dictionary:
	var producer = controller.red_production if side == "red" else controller.production
	var bank = controller.red_economy if side == "red" else controller.blue_economy
	var pickup: Vector2 = view.home
	view.own.economy["production_limits"] = []
	for building: Dictionary in producer.buildings.values():
		var slots: int = controller.Data.MAX_QUEUE-building.queue.size()
		if building.kind == "air_factory":
			var homed: int = int(producer.homed_aircraft.call(building.id)) if producer.homed_aircraft.is_valid() else 0
			slots = mini(slots,controller.Data.AIR_SLOTS-homed-building.queue.size())
		view.own.economy.production_limits.append({"kind":building.kind,"slots":maxi(0,slots),"local":producer.uses_store(building),
			"materials":producer.materials_for(building.id,bank.stockpiles).duplicate(),"operational":producer.operational(building.id)})
		if building.kind == "barracks": pickup = building.position+Vector2(0,18)
	var aim: Vector2 = view.objectives[0].position
	var forward: Vector2 = view.home.direction_to(aim)
	var flank := Vector2(-forward.y,forward.x)*100.0
	var landing := open_ground(aim+forward*35.0+flank)
	var alternative := open_ground(aim+forward*35.0-flank)
	var danger := func(at): return view.reports.filter(func(r): return r.get("anti_air",false) and float(r.get("age",0.0)) <= 240.0 and r.position.distance_to(at) < 150.0).size()
	if danger.call(alternative) < danger.call(landing): landing = alternative
	view["waypoints"] = {"pickup":pickup,"flank_landing":landing}
	view["holds"] = []
	view["breaches"] = []
	for objective: Dictionary in view.objectives:
		objective["works"] = []
		for cell: Vector2i in controller.forces.field.structures:
			var work: String = controller.forces.field.structures[cell]
			var point: Vector2 = Field.key_center(cell)
			if point.distance_to(objective.position) <= 120.0 and work in ["trench","bunker"]: objective.works.append(point)
			if point.distance_to(objective.position) <= 25.0 and work in ["trench","minefield"] and not Field.bridge_cells.has(cell):
				view.breaches.append({"id":"breach:%s:%d:%d" % [objective.id,cell.x,cell.y],"objective":objective.id,"position":point})
	var roster: Dictionary = controller.forces._enemies if side == "red" else controller.forces._units
	for unit: Dictionary in view.own.units: unit["breaching"] = roster[unit.id].has("breach_task")
	var brain = controller.provider if side == "red" else controller.blue_provider
	if brain is DifficultyStrategy:
		for unit: Dictionary in view.own.units: unit["sight"] = float(roster[unit.id].get("sight",0.0))
		view.waypoints["enemy_hub"] = aim
		var scout_reach: float = float(Data.PRODUCTS.technical.sheet.observation)/Data.SHEET_UNITS_PER_MAP_UNIT*controller.forces.range_scale()*0.8
		for objective: Dictionary in view.objectives:
			view.waypoints["recon:"+objective.id] = open_ground(objective.position+objective.position.direction_to(view.home)*scout_reach)
		if brain.difficulty == "hard":
			var guns: Array = view.own.units.filter(func(u): return u.get("role","") == "artillery")
			var gun_range: float = float(guns[0].get("fire_range",200.0)) if not guns.is_empty() else 200.0
			for objective: Dictionary in view.objectives:
				var back: Vector2 = objective.position.direction_to(view.home)
				view.waypoints["gunline:"+objective.id] = open_ground(objective.position+back*gun_range*0.8)
				view.waypoints["spot:"+objective.id] = open_ground(objective.position+back*70.0)
				view.waypoints["isr_stage:"+objective.id] = open_ground(objective.position+back*300.0)
				if not guns.is_empty():
					var lead: Vector2 = guns.reduce(func(best,u): return u if u.position.distance_to(objective.position) < best.position.distance_to(objective.position) else best).position
					var ahead: Vector2 = lead.move_toward(objective.position,30.0)
					if ahead.distance_to(objective.position) < 100.0: ahead = objective.position+back*100.0
					view.waypoints["station:"+objective.id] = open_ground(ahead)
		for item: Dictionary in view.own.economy.get("structures",[]):
			for site: Dictionary in item.get("sites",[]):
				if not brain._behind(site.position,view): view.waypoints["secure:"+site.id] = site.position
	return view

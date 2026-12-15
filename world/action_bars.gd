extends RefCounted

# Which of the player's units and buildings are working on something timed right now, for the small loading bars
# (playtest item 17). Read-only: [{"key","at": Vector3,"done": 0..1}]. A stalled action (no builder, truck still
# driving, squad away from its Barracks) has no bar, and nothing here shows the enemy.
const Data = preload("res://campaign/production_data.gd")
const Production = preload("res://campaign/production.gd")
const Training = preload("res://campaign/training.gd")
const Rail = preload("res://campaign/rail.gd")
const Breaching = preload("res://campaign/breaching.gd")
const Battlefield = preload("res://campaign/battlefield.gd")

static func collect(world) -> Array[Dictionary]:
	var bars: Array[Dictionary] = []
	_buildings(world,bars)
	_units(world,bars)
	_works(world,bars)
	_rail(world,bars)
	_pipes(world,bars)
	return bars

static func _add(bars: Array[Dictionary], world, key: String, position: Vector2, lift: float, done: float) -> void:
	bars.append({"key":key,"at":world.ground(position,lift),"done":clampf(done,0.0,1.0)})

static func _buildings(world, bars: Array[Dictionary]) -> void:
	var buildings: Dictionary = world.all_buildings()
	for id: String in buildings:
		var building: Dictionary = buildings[id]
		var production = world.production_for(id)
		var lift: float = Data.BUILDINGS[building.kind].size.y+3.0
		if not production.operational(id):
			if building.get("attended",true) and production.progress(id) > 0.0:
				_add(bars,world,"build:"+id,building.position,lift,production.progress(id))
			continue
		var station: Dictionary = world.forces.rail.stations.get(id,{})
		if not building.get("queue",[]).is_empty():
			var item: Dictionary = building.queue[0]
			_add(bars,world,"queue:"+id,building.position,lift,1.0-float(item.remaining)/maxf(0.1,float(item.duration)))
		elif float(station.get("purchase_remaining",-1.0)) > 0.0:
			_add(bars,world,"train_purchase:"+id,building.position,lift,1.0-float(station.purchase_remaining)/Rail.train_seconds())

static func _units(world, bars: Array[Dictionary]) -> void:
	var units: Dictionary = world.player_units()
	for id: String in units:
		var unit: Dictionary = units[id]
		if float(unit.hp) <= 0.0: continue
		var done := -1.0
		var stopped: bool = unit.get("destination") == null
		var order: Dictionary = unit.get("freight_order",{})
		if stopped and order.get("phase","") in ["load","unload"]:
			done = 1.0-float(order.get("timer",0.0))/Rail.cargo_handling_seconds()
		elif stopped and unit.has("breach_task"):
			done = 1.0-float(unit.breach_task.remaining)/float(Breaching.SECONDS[unit.breach_task.type])
		elif unit.get("gun_action","") != "":
			var laid := float(unit.get("gun_deployment",0.0))
			done = laid if unit.gun_action == "lay" else 1.0-laid
		elif stopped and world.forces.KITS.keys().any(func(kit): return float(unit.get(kit+"_training_remaining",0.0)) > 0.0):
			for kit: String in world.forces.KITS:
				var left := float(unit.get(kit+"_training_remaining",0.0))
				if left > 0.0: done = 1.0-left/Production.kit_seconds(kit)
		elif stopped and float(unit.get("training_remaining",0.0)) > 0.0:
			var per_extra := maxf(0.000001,Training.setting("training_bonus_per_extra",0.1))
			var total := float(Data.PRODUCTS[unit.variant].seconds)*(float(unit.get("training_target_bonus",0.0))-float(unit.get("training",0.0)))/per_extra
			done = 1.0-float(unit.training_remaining)/maxf(0.1,total)
		elif unit.get("mining",{}).get("state","") == "loading":
			done = float(unit.mining.load)/world.mining.CAPACITY
		elif unit.get("aircraft",false) and unit.get("landed",false) and unit.has("rearm") and unit.get("ammo") != unit.get("ammo_max"):
			done = float(unit.rearm)/maxf(0.1,float(Data.SETTINGS.get("aircraft_rearm_seconds",10.0)))
		elif unit.get("ammo_reloading",false):
			done = float(unit.get("ammo_reload_done",0.0))
		elif float(unit.get("prone_down_s",0.0)) > 0.0:
			done = 1.0-float(unit.prone_down_s)/maxf(0.1,world.forces.Combat.PRONE_SECONDS)
		elif float(unit.get("prone_up_s",0.0)) > 0.0:
			done = 1.0-float(unit.prone_up_s)/maxf(0.1,world.forces.Combat.PRONE_SECONDS)
		if done >= 0.0:
			_add(bars,world,"unit:"+id,unit.position,5.0,done)

static func _works(world, bars: Array[Dictionary]) -> void:
	var forces = world.forces
	for cell: Vector2i in forces.work_sites:
		var site: Dictionary = forces.work_sites[cell]
		if not site.get("attended",false) or site.get("blocked",false) or site.get("side","blue") != world.player_side(): continue
		var total: float = forces._new_site(site.kind,cell,Vector2.ZERO).remaining
		_add(bars,world,"work:%s" % cell,site.get("position",Battlefield.key_center(cell)),3.0,1.0-float(site.remaining)/maxf(0.1,total))

static func _pipes(world, bars: Array[Dictionary]) -> void:
	var oil = world.production_view.production.oil
	for cell: Vector2i in oil.sites:
		var site: Dictionary = oil.sites[cell]
		if site.attended:
			_add(bars,world,"pipe:%s" % cell,oil.centre(cell),3.0,1.0-float(site.remaining)/oil.section_seconds())

static func _rail(world, bars: Array[Dictionary]) -> void:
	var rail = world.forces.rail
	var side: String = world.player_side()
	for id: String in rail.sections:
		var section: Dictionary = rail.sections[id]
		if section.state != "site" or not section.get("attended",false) or section.get("side","blue") != side: continue
		var points: PackedVector2Array = section.points
		_add(bars,world,"rail:"+id,points[points.size()/2],3.0,1.0-float(section.remaining)/Rail.section_seconds())
	for id: String in rail.trains:
		var train: Dictionary = rail.trains[id]
		var order: Dictionary = train.get("order",{})
		if train.get("side","blue") == side and order.get("phase","") in ["load","unload"] and not order.get("stopped",false):
			_add(bars,world,"train:"+id,train.position,8.0,1.0-float(order.get("timer",0.0))/Rail.cargo_handling_seconds())

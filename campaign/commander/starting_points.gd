extends RefCounted

# Shared 4-start presets for Original, Two-site and Fronts experiment phases.
# Start 1 is the map's normal start (exact parity). Starts 2-4 are cumulative grants
# applied symmetrically to both sides before the first decision.
const Data = preload("res://campaign/production_data.gd")
const Mining = preload("res://campaign/mining.gd")
const World = preload("res://shared/world.gd")
const Research = preload("res://campaign/research.gd")
const Field = preload("res://campaign/battlefield.gd")
const Forces = preload("res://campaign/forces.gd")
const Map = preload("res://shared/two_site_map.gd")
const MapStart = preload("res://world/two_site_start.gd")

const NAMES := ["start_1","start_2","start_3","start_4","combined_arms","air_armor_clash"]

const TIER_GOLD := {2:500.0, 3:500.0, 4:1000.0}
const TIER_BUILDINGS := {
	2:["iron_mine","steel_mill","uav_factory"],
	3:["embassy"],
	4:["rare_earth_mine","chip_factory","munitions_foundry","helo_factory","air_factory","gold_mine"],
}
const TIER_UNITS := {
	2:[["miner",2],["anti_armor",2],["drone_infantry",2],["artillery_105",1]],
	3:[["bmp2",2],["artillery_105",2],["ew_vehicle",1]],
	4:[["abrams",2],["chinook",1],["apache",1],["f18",1],["uas_team_medium",2],["artillery_155",2]],
}
const TIER_STOCKPILES := {
	4:{
		"steel":50,"advanced_munitions":10,
		"uas_small_isr":10,"uas_small_attack":10,
		"uas_medium_isr":10,"uas_medium_attack":10,
		"uas_large_isr":10,"uas_large_attack":10,
	},
}

static func valid(name: String) -> bool:
	return name == "" or name in NAMES

static func tier(name: String) -> int:
	if name == "" or name == "start_1": return 1
	if name in ["combined_arms","air_armor_clash"]: return 5
	assert(name in NAMES,"Unknown starting point: "+name)
	return int(name.trim_prefix("start_"))

static func apply(controller, start_name: String, game = null) -> void:
	if start_name in ["combined_arms","air_armor_clash"]:
		_apply_combined_arms(controller,game,start_name == "air_armor_clash")
		return
	var level := tier(start_name)
	if level <= 1: return
	for side: String in ["blue","red"]:
		_apply_side(controller,side,level,game)
	controller.forces._update_observations()
	if controller.has_method("_red_units"):
		controller._red_ids = controller._red_units().keys()
		controller._blue_ids = controller._red_units("blue").keys() if controller.get("scenario") != "fronts" else controller.forces._units.keys()
		controller._start_counts = {
			"red":controller._red_ids.size(),
			"blue":controller.forces._units.size(),
			"red_hp":controller._hp(controller._red_units()),
			"blue_hp":controller._hp(controller.forces._units),
		}

static func _apply_side(controller, side: String, level: int, game) -> void:
	var red := side == "red"
	var producer = controller.red_production if red else controller.production
	var bank = controller.red_economy if red else controller.blue_economy
	var forces = controller.forces
	var roster: Dictionary = forces._enemies if red else forces._units
	var home := _home_of(controller,side)
	var enemy_home := _home_of(controller,"blue" if red else "red")
	var used: Array = []
	for u: Dictionary in roster.values():
		if not u.get("structure",false): used.append(u.position)

	for step in range(2,level+1):
		bank.gold += float(TIER_GOLD.get(step,0.0))
		for key: String in TIER_STOCKPILES.get(step,{}):
			bank.stockpiles[key] = int(bank.stockpiles.get(key,0))+int(TIER_STOCKPILES[step][key])
		for kind: String in TIER_BUILDINGS.get(step,[]):
			var bid := _place_building(controller,side,kind,home,enemy_home,game)
			if bid != "" and Data.BUILDINGS[kind].get("includes","") == "miner":
				var b: Dictionary = producer.buildings[bid]
				var at := _unit_spot(forces,controller,b.position,enemy_home,used)
				var mid := _spawn_unit(forces,producer,side,"miner",at,used)
				if mid != "":
					roster[mid]["resource"] = Mining.resource_of_mine(kind)
		for spec: Array in TIER_UNITS.get(step,[]):
			var product: String = spec[0]
			var count: int = int(spec[1])
			var pspec: Dictionary = Data.PRODUCTS.get(product,{})
			var landing_kind: String = str(pspec.get("landing",""))
			for _i in count:
				var pad_id := _find_building(producer,landing_kind) if landing_kind != "" else ""
				var at: Vector2 = producer.buildings[pad_id].position if pad_id != "" else _unit_spot(forces,controller,home,enemy_home,used)
				var uid := _spawn_unit(forces,producer,side,product,at,used)
				if uid == "": continue
				if product == "miner":
					roster[uid]["resource"] = "gold"
				if pad_id != "" and forces.needs_slot(roster[uid]):
					forces.assign_home(uid,pad_id)

static func _home_of(controller, side: String) -> Vector2:
	if controller.get("scenario") == "fronts":
		return controller.Map.hub_anchor(side)
	if controller.has_method("get") and controller.get("Layout") != null:
		return controller.Layout.mirror(controller.BASE) if side == "red" else controller.BASE
	var producer = controller.red_production if side == "red" else controller.production
	for b: Dictionary in producer.buildings.values():
		if b.kind == "construction_center": return b.position
	if not producer.buildings.is_empty(): return producer.buildings.values()[0].position
	return controller.RED_HOME if side == "red" else controller.BASE

static func _find_building(producer, kind: String) -> String:
	for id: String in producer.buildings:
		if producer.buildings[id].kind == kind: return id
	return ""

static func _place_building(controller, side: String, kind: String, home: Vector2, enemy_home: Vector2, game) -> String:
	var red := side == "red"
	var producer = controller.red_production if red else controller.production
	var forces = controller.forces
	var at := _building_spot(controller,side,kind,home,enemy_home)
	if at == Vector2.INF:
		return ""
	var id: String = producer.add_building(kind,at,true)
	if id == "":
		return ""
	var building: Dictionary = producer.buildings[id]
	building.rally = home
	building.rally_set = true
	var deposit_res: String = Data.BUILDINGS[kind].get("deposit","")
	if deposit_res == "" and kind == "gold_mine": deposit_res = "gold"
	if deposit_res != "" and controller.mining != null:
		var dep: Dictionary = controller.mining.free_deposit(deposit_res,at)
		if not dep.is_empty() and dep.position.distance_to(at) <= 20.0:
			dep.owner = side
			building["claimed_deposit"] = dep.id
	if red:
		forces.add_enemy_structure(building)
	if game != null and game.get("registry") != null:
		game.registry.buildings[id] = building
	return id

static func _building_spot(controller, side: String, kind: String, home: Vector2, enemy_home: Vector2) -> Vector2:
	var producer = controller.red_production if side == "red" else controller.production
	var deposit_res: String = Data.BUILDINGS[kind].get("deposit","")
	if deposit_res != "" and controller.mining != null:
		var free: Array = controller.mining.deposits.filter(func(d):
			return d.get("resource","gold") == deposit_res and d.owner == "" \
				and d.position.distance_to(home) < d.position.distance_to(enemy_home))
		free.sort_custom(func(a,b): return a.position.distance_to(home) < b.position.distance_to(home))
		for dep: Dictionary in free:
			if producer.buildings.values().all(func(b): return b.position.distance_to(dep.position) >= 14.0):
				return dep.position
	if kind == "gold_mine" and controller.mining != null:
		var free_gold: Array = controller.mining.deposits.filter(func(d):
			return d.get("resource","gold") == "gold" and d.owner == "" \
				and d.position.distance_to(home) < d.position.distance_to(enemy_home))
		free_gold.sort_custom(func(a,b): return a.position.distance_to(home) < b.position.distance_to(home))
		for dep: Dictionary in free_gold:
			if producer.buildings.values().all(func(b): return b.position.distance_to(dep.position) >= 14.0):
				return dep.position
	var spot: Dictionary = controller._structure_site(kind,side) if controller.has_method("_structure_site") else {}
	if not spot.is_empty() and spot.has("position"):
		var p: Vector2 = spot.position
		if producer.buildings.values().all(func(b): return b.position.distance_to(p) >= 24.0):
			return p
	var away: Vector2 = enemy_home.direction_to(home)
	for ring in range(1,24):
		for step in 12:
			var at: Vector2 = home+away*35.0+Vector2.from_angle(TAU*step/12.0)*ring*12.0
			if not _in_bounds(at): continue
			if World.terrain_at(at) != "Open" or not World.passable(at,"technical"): continue
			if controller.production.buildings.values().all(func(b): return b.position.distance_to(at) >= 28.0) \
					and controller.red_production.buildings.values().all(func(b): return b.position.distance_to(at) >= 28.0):
				return at
	return home+away*40.0

static func _unit_spot(forces, controller, anchor: Vector2, enemy_home: Vector2, used: Array) -> Vector2:
	var away: Vector2 = enemy_home.direction_to(anchor)
	var base := anchor+away*10.0
	for ring in range(1,28):
		for step in 16:
			var at: Vector2 = base+Vector2.from_angle(TAU*step/16.0)*ring*7.0
			if not _in_bounds(at): continue
			if World.terrain_at(at) in ["Open","Hills"] and World.passable(at,"technical") \
					and used.all(func(p): return p.distance_to(at) >= 6.0) \
					and controller.production.buildings.values().all(func(b): return b.position.distance_to(at) >= 12.0) \
					and controller.red_production.buildings.values().all(func(b): return b.position.distance_to(at) >= 12.0):
				return at
	return anchor

static func _spawn_unit(forces, producer, side: String, product: String, at: Vector2, used: Array) -> String:
	var red := side == "red"
	var id: String = forces.add_enemy_product(product,at) if red else forces.add_product(product,at)
	if id == "":
		return ""
	used.append(at)
	var roster: Dictionary = forces._enemies if red else forces._units
	if producer.home_site_id != "":
		roster[id]["home_site_id"] = producer.home_site_id
	return id

static func _in_bounds(at: Vector2) -> bool:
	return World.BOUNDS.grow(-20.0).has_point(at)

static func audit(controller, start_name: String, game = null) -> Dictionary:
	var level := tier(start_name)
	var out := {"start":start_name if start_name != "" else "start_1","tier":level,"ok":true,"sides":{},"errors":[]}
	var req_buildings: Array = []
	var req_units := {}
	var req_stockpiles := {}
	for step in range(2,level+1):
		for kind: String in TIER_BUILDINGS.get(step,[]):
			req_buildings.append(kind)
		for spec: Array in TIER_UNITS.get(step,[]):
			req_units[spec[0]] = int(req_units.get(spec[0],0))+int(spec[1])
		for key: String in TIER_STOCKPILES.get(step,{}):
			req_stockpiles[key] = int(req_stockpiles.get(key,0))+int(TIER_STOCKPILES[step][key])
	for side: String in ["blue","red"]:
		var red := side == "red"
		var producer = controller.red_production if red else controller.production
		var bank = controller.red_economy if red else controller.blue_economy
		var forces = controller.forces
		var roster: Dictionary = forces._enemies if red else forces._units
		var buildings := {}
		var operational := {}
		var side_errors: Array = []
		for bid: String in producer.buildings:
			var b: Dictionary = producer.buildings[bid]
			buildings[b.kind] = int(buildings.get(b.kind,0))+1
			if producer.operational(bid):
				operational[b.kind] = int(operational.get(b.kind,0))+1
			if not World.BOUNDS.has_point(b.position):
				side_errors.append("building_out_of_bounds:%s:%s" % [b.kind,bid])
			if not red and game != null and game.get("registry") != null and not game.registry.buildings.has(bid):
				side_errors.append("building_unregistered:%s:%s" % [b.kind,bid])
		var units := {}
		for uid: String in roster:
			var u: Dictionary = roster[uid]
			if u.get("structure",false) or u.get("kind","") == "delivery_truck": continue
			var kind: String = str(u.get("variant","")) if str(u.get("variant","")) != "" else str(u.get("kind","?"))
			units[kind] = int(units.get(kind,0))+1
			if not World.BOUNDS.has_point(u.position):
				side_errors.append("unit_out_of_bounds:%s:%s" % [kind,uid])
			if forces.needs_slot(u):
				var pad: String = str(u.get("home_pad",""))
				if pad == "" or not producer.buildings.has(pad):
					side_errors.append("aircraft_unhomed:%s:%s" % [kind,uid])
		var stockpiles := {}
		for key: String in ["steel","advanced_munitions","uas_small_isr","uas_small_attack","uas_medium_isr","uas_medium_attack","uas_large_isr","uas_large_attack"]:
			stockpiles[key] = int(bank.stockpiles.get(key,0))
		for kind: String in req_buildings:
			if int(buildings.get(kind,0)) < 1:
				side_errors.append("missing_building:"+kind)
			elif int(operational.get(kind,0)) < 1:
				side_errors.append("building_not_operational:"+kind)
		for kind: String in req_units:
			if int(units.get(kind,0)) < int(req_units[kind]):
				side_errors.append("missing_unit:%s:%d<%d" % [kind,int(units.get(kind,0)),int(req_units[kind])])
		for key: String in req_stockpiles:
			if int(stockpiles.get(key,0)) < int(req_stockpiles[key]):
				side_errors.append("missing_stockpile:%s:%d<%d" % [key,int(stockpiles.get(key,0)),int(req_stockpiles[key])])
		out.sides[side] = {"gold":snappedf(float(bank.gold),0.01),"buildings":buildings,"operational":operational,"units":units,"stockpiles":stockpiles,"errors":side_errors}
		for err: String in side_errors:
			out.errors.append(side+":"+err)
	out.ok = out.errors.is_empty()
	return out

const COMBINED_ARMS_BUILDINGS := [
	"iron_mine","steel_mill","rare_earth_mine","chip_factory","munitions_foundry",
	"uav_factory","artillery_factory","helo_factory","air_factory","airstrip",
	"antiair_battery","training_complex","research_facility","embassy","rail_station",
]
const COMBINED_ARMS_STOCK := {
	"steel":100,"advanced_munitions":40,"semiconductor_chips":40,"fuel":500,
	"uas_small_isr":20,"uas_small_attack":20,
	"uas_medium_isr":15,"uas_medium_attack":15,
	"uas_large_isr":10,"uas_large_attack":10,
}

static func _apply_combined_arms(controller, game, clash := false) -> void:
	var forces = controller.forces
	for faction: String in ["blue","red"]:
		var tree = forces.research[faction]
		tree.combat_score = 5000.0
		for tech_id: String in Research.NODES:
			tree.completed[tech_id] = true
		tree.active = ""
	for side: String in ["blue","red"]:
		_apply_combined_arms_side(controller,side,game,clash)
	if game != null and game.get("registry") != null:
		game.registry.refresh_buildings()
		forces.set_world_buildings(game.registry.buildings)
	forces.replan_vehicles()
	forces._update_cover()
	forces._update_observations()
	if controller.has_method("_red_units"):
		controller._red_ids = controller._red_units().keys()
		controller._blue_ids = controller._red_units("blue").keys() if controller.get("scenario") != "fronts" else forces._units.keys()
		controller._start_counts = {
			"red":controller._red_ids.size(),
			"blue":forces._units.size(),
			"red_hp":controller._hp(controller._red_units()),
			"blue_hp":controller._hp(forces._units),
		}

static func _apply_combined_arms_side(controller, side: String, game, clash := false) -> void:
	var red := side == "red"
	var producer = controller.red_production if red else controller.production
	var bank = controller.red_economy if red else controller.blue_economy
	var diplo = controller.red_diplomacy if red else controller.blue_diplomacy
	var forces = controller.forces
	var roster: Dictionary = forces._enemies if red else forces._units
	var home := _home_of(controller,side)
	var enemy_home := _home_of(controller,"blue" if red else "red")

	# Remove default Fronts forward fighting units so each side gets the exact combined-arms roster.
	for id: String in roster.keys():
		var u: Dictionary = roster[id]
		if u.get("structure",false) or u.get("builder",false) or u.get("miner",false) or u.get("cargo_truck",false) or u.kind == "delivery_truck":
			continue
		roster.erase(id)

	bank.gold = 3000.0
	bank.population = 1200.0
	bank.working_age = 900.0
	for key: String in COMBINED_ARMS_STOCK:
		bank.stockpiles[key] = int(COMBINED_ARMS_STOCK[key])

	var used: Array = []
	for u: Dictionary in roster.values():
		if not u.get("structure",false): used.append(u.position)

	for kind: String in COMBINED_ARMS_BUILDINGS:
		if _find_building(producer,kind) != "": continue
		var bid := _place_building(controller,side,kind,home,enemy_home,game)
		if bid != "" and Data.BUILDINGS[kind].get("includes","") == "miner":
			var b: Dictionary = producer.buildings[bid]
			var at := _unit_spot(forces,controller,b.position,enemy_home,used)
			var mid := _spawn_unit(forces,producer,side,"miner",at,used)
			if mid != "":
				roster[mid]["resource"] = Mining.resource_of_mine(kind)
	for b: Dictionary in producer.buildings.values():
		if b.kind == "vehicle_factory": b["level"] = 3
		elif b.kind == "uav_factory": b["uav_level"] = 3
		elif b.kind == "barracks": b["training_level"] = 3
		elif b.kind == "training_complex": b["complex_level"] = 2

	# Spawn 2 Cargo Trucks for hauling & active exports.
	for _i in 2:
		var at := _unit_spot(forces,controller,home,enemy_home,used)
		_spawn_unit(forces,producer,side,"cargo_truck",at,used)

	# Activate trade & export agreements and start an export shipment.
	for sup: String in ["steel","advanced_munitions","semiconductor_chips","fuel","uas"]:
		diplo.agreements[sup] = true
	for res: String in ["steel","advanced_munitions","semiconductor_chips"]:
		diplo.export_agreements[res] = true
	diplo.set_standing("export","steel",10)
	diplo.set_standing("export","semiconductor_chips",10)
	diplo.order_export("steel",10,bank,forces)

	# Fortify each of this side's outposts with extra bunkers and a minefield layer owned by this side.
	var sites: Array = [side+"_north"] if Map.ridge_pass else [side+"_north",side+"_south"]
	var toward := -1.0 if red else 1.0
	for site_id: String in sites:
		var front := MapStart.outpost_zone(site_id)
		# Two extra flanking bunkers behind the trench line.
		for y_off: float in [-18.0,18.0]:
			var at: Vector2 = forces.work_position("bunker",front+Vector2(-toward*10.0,y_off))
			var cell := Field.work_key("bunker",at)
			if not forces.field.structures.has(cell):
				forces.field.structures[cell] = "bunker"
				forces.field.structure_sides[cell] = side
				forces.field.structure_positions[cell] = at
		# Two-row minefield belt in front of the trench, owned by this side.
		for row: int in 2:
			var mx: float = front.x+toward*(6.0+float(row)*Field.FINE*1.5)
			var top := Field.fine_key(Vector2(mx,front.y-18.0))
			var cells := Forces.wall_cells(top,top+Vector2i(0,11))
			for cell: Vector2i in cells:
				if forces.field.structures.has(cell): continue
				forces.field.structures[cell] = "minefield"
				forces.field.structure_sides[cell] = side

	var y_center := 1750.0 if Map.ridge_pass else 0.0
	var north_at := func(xm: float, ym: float) -> Vector2:
		return Map.point([2830.0-xm if red else xm,y_center+ym])
	if clash:
		# Close-quarters air/armor/drone clash: 3 Apaches, 3 F-18s, 6 drone infantry, 4 infantry, 3 Abrams, 3 medium UAS teams.
		var clash_inf := [[1280.0,-70.0],[1280.0,70.0],[1260.0,-25.0],[1260.0,25.0]]
		var clash_kits := [["machine_gun","body_armour"],["javelin","body_armour"],["stinger","body_armour"],["javelin","body_armour"]]
		for i in clash_inf.size():
			var uid := _spawn_unit(forces,producer,side,"infantry",north_at.call(clash_inf[i][0],clash_inf[i][1]),used)
			if uid != "": _pre_equip_infantry(forces,roster[uid],clash_kits[i])
		var clash_ground := {
			"abrams": [[1310.0,0.0],[1295.0,-35.0],[1295.0,35.0]],
			"drone_infantry": [[1245.0,-90.0],[1245.0,-45.0],[1245.0,0.0],[1245.0,45.0],[1245.0,90.0],[1220.0,0.0]],
			"uas_team_medium": [[1200.0,-60.0],[1200.0,0.0],[1200.0,60.0]],
		}
		for product: String in clash_ground:
			for spot: Array in clash_ground[product]:
				_spawn_unit(forces,producer,side,product,north_at.call(spot[0],spot[1]),used)
		for y_off: float in [-75.0,0.0,75.0]:
			_spawn_unit(forces,producer,side,"apache",north_at.call(1150.0,y_off),used)
		var clash_air := _find_building(producer,"air_factory")
		for _i in 3:
			var at: Vector2 = producer.buildings[clash_air].position if clash_air != "" else _unit_spot(forces,controller,home,enemy_home,used)
			var uid := _spawn_unit(forces,producer,side,"f18",at,used)
			if uid != "" and clash_air != "" and forces.needs_slot(roster[uid]):
				forces.assign_home(uid,clash_air)
		return

	# Stage ground combat & support forces in 1 main lane (North lane, y ~ 0 m; Ridge Pass center, y ~ 1750 m):
	# - Armor/IFVs/Breachers in the open lane and in front of the forward woods
	# - Infantry/Mortars/Drone teams in the flanking forward woods
	# - 155 mm Artillery deployed behind the woodline in range of the neutral fight
	var inf_spots := [
		[945.0,-80.0],[805.0,80.0],[890.0,-95.0],
		[760.0,90.0],[835.0,-105.0],[725.0,105.0],
	]
	var inf_kits := [
		["machine_gun","body_armour"],["javelin","body_armour"],
		["stinger","body_armour"],["machine_gun","body_armour"],
		["javelin","body_armour"],["stinger","body_armour"],
	]
	for i in 6:
		var at: Vector2 = north_at.call(inf_spots[i][0],inf_spots[i][1])
		var uid := _spawn_unit(forces,producer,side,"infantry",at,used)
		if uid != "": _pre_equip_infantry(forces,roster[uid],inf_kits[i])

	var ground_spots := {
		"abrams": [[1175.0,0.0],[1145.0,-30.0],[1145.0,30.0]],
		"bmp2": [[1075.0,-28.0],[1075.0,28.0],[1050.0,0.0]],
		"breacher": [[995.0,-28.0],[995.0,28.0],[970.0,0.0]],
		"artillery_155": [[610.0,85.0],[625.0,120.0],[590.0,125.0]],
		"mortar_60": [[915.0,-125.0],[870.0,-135.0]],
		"drone_infantry": [[790.0,-110.0],[790.0,115.0]],
		"uas_team_medium": [[725.0,-115.0],[725.0,135.0]],
		"uas_team_large": [[660.0,-115.0],[520.0,115.0]],
	}
	for product: String in ground_spots:
		for spot: Array in ground_spots[product]:
			var at: Vector2 = north_at.call(spot[0],spot[1])
			var uid := _spawn_unit(forces,producer,side,product,at,used)
			if uid != "" and product in ["artillery_155","mortar_60"]:
				roster[uid]["gun_deployment"] = 1.0

	# 2 Apaches at Helo Factory.
	var helo_pad := _find_building(producer,"helo_factory")
	for _i in 2:
		var at: Vector2 = producer.buildings[helo_pad].position if helo_pad != "" else _unit_spot(forces,controller,home,enemy_home,used)
		var uid := _spawn_unit(forces,producer,side,"apache",at,used)
		if uid != "" and helo_pad != "" and forces.needs_slot(roster[uid]):
			forces.assign_home(uid,helo_pad)

	# 2 C-130s at Air Factory, each pre-loaded with 2 pre-equipped Infantry companies (24 troops each).
	var air_pad := _find_building(producer,"air_factory")
	for _i in 2:
		var at: Vector2 = producer.buildings[air_pad].position if air_pad != "" else _unit_spot(forces,controller,home,enemy_home,used)
		var c130_id := _spawn_unit(forces,producer,side,"c130",at,used)
		if c130_id == "": continue
		if air_pad != "" and forces.needs_slot(roster[c130_id]):
			forces.assign_home(c130_id,air_pad)
		roster[c130_id]["cargo"] = roster[c130_id].get("cargo",[])
		for _j in 2:
			var pid := _spawn_unit(forces,producer,side,"infantry",at,used)
			if pid == "": continue
			_pre_equip_infantry(forces,roster[pid],["machine_gun","body_armour"])
			var passenger: Dictionary = roster[pid]
			passenger.destination = null
			passenger.route = PackedVector2Array()
			roster[c130_id].cargo.append(passenger)
			roster.erase(pid)

static func _pre_equip_infantry(forces, unit: Dictionary, items: Array) -> void:
	unit["equipment_slots"] = 2
	unit["equipment_trained"] = unit.get("equipment_trained",{})
	unit["equipment"] = []
	for item: String in items:
		unit.equipment_trained[item] = true
		if item == "machine_gun": unit["mg_deployed"] = 3.0
		elif item == "javelin":
			forces.equip_javelin(unit.id)
			unit["javelin_ammo"] = 1
		elif item == "stinger":
			forces.equip_sa7(unit.id)
			unit["stinger_ammo"] = 1
		elif item == "grenades":
			unit["grenades_ammo"] = int(unit.get("members",12))
		if item not in unit.equipment:
			unit.equipment.append(item)

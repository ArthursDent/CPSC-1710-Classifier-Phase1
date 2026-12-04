extends RefCounted

# Barracks progression and voluntary extra training. Dictionary metadata follows
# the normal production/forces snapshots, including paused field training.
const Data = preload("res://campaign/production_data.gd")
const EPSILON := 0.00000001
const PRODUCTS := ["infantry","engineer","drone_infantry"]

static func setting(key: String, fallback: float) -> float:
	return float(Data.SETTINGS.get(key,fallback))

static func upgrade_cost(level: int) -> float:
	return setting("barracks_l2_cost",250.0) if level == 1 else setting("barracks_l3_cost",500.0)

static func upgrade_seconds(level: int) -> float:
	return setting("barracks_l2_seconds",60.0) if level == 1 else setting("barracks_l3_seconds",90.0)

static func upgrade_kills(level: int) -> int:
	return roundi(setting("barracks_l2_kills",5.0) if level == 1 else setting("barracks_l3_kills",15.0))

static func _operational(production, id: String) -> bool:
	var building: Dictionary = production.buildings.get(id,{})
	return not building.is_empty() and building.get("kind","") == "barracks" and float(building.get("hp",0.0)) > 0.0 and production.operational(id)

static func upgrade_error(production, id: String, gold: float, kills: int) -> String:
	var building: Dictionary = production.buildings.get(id,{})
	if building.is_empty() or building.get("kind","") != "barracks":
		return "Not a Barracks"
	if not _operational(production,id):
		return "Needs an operational Barracks"
	var level := int(building.get("training_level",1))
	if level >= 3:
		return "Barracks is at maximum level"
	if float(building.get("training_upgrade_remaining",0.0)) > EPSILON:
		return "Training upgrade in progress"
	if kills < upgrade_kills(level):
		return "Needs %d enemy kills (%d earned)" % [upgrade_kills(level),kills]
	if gold < upgrade_cost(level):
		return "Needs %dg" % ceili(upgrade_cost(level))
	return ""

static func upgrade(production, id: String, economy, kills: int) -> bool:
	if upgrade_error(production,id,economy.gold,kills) != "":
		return false
	var level := int(production.buildings[id].get("training_level",1))
	if not economy.spend(upgrade_cost(level)):
		return false
	production.buildings[id]["training_upgrade_remaining"] = upgrade_seconds(level)
	if upgrade_seconds(level) <= EPSILON:
		production.buildings[id]["training_upgrade_remaining"] = 0.0
		production.buildings[id]["training_level"] = level+1
	return true

static func step_buildings(delta: float, production) -> void:
	if not is_finite(delta) or delta <= 0.0:
		return
	var req := maxf(1.0,float(Data.SETTINGS.get("building_staff",20.0)))
	for building: Dictionary in production.buildings.values():
		var remaining := float(building.get("training_upgrade_remaining",0.0))
		if remaining <= EPSILON or not _operational(production,building.id):
			continue
		var speed := clampf(float(building.get("workers",req))/req,0.0,1.0)
		remaining = maxf(0.0,remaining-delta*speed)
		building["training_upgrade_remaining"] = remaining
		if remaining <= EPSILON:
			building["training_upgrade_remaining"] = 0.0
			building["training_level"] = mini(3,int(building.get("training_level",1))+1)

static func maximum_factor(building: Dictionary) -> float:
	return float(clampi(int(building.get("training_level",1)),1,3))

static func bonus(factor: float) -> float:
	return (clampf(factor,1.0,3.0)-1.0)*setting("training_bonus_per_extra",0.1)

static func apply(unit: Dictionary, training_bonus: float) -> void:
	var updated := maxf(0.0,training_bonus)
	var previous := float(unit.get("training",0.0))
	var ratio := (1.0+updated)/(1.0+previous)
	if unit.has("fire_range"):
		unit.fire_range *= ratio
	if unit.has("secondary") and unit.secondary.has("range"):
		unit.secondary.range *= ratio
	unit["training"] = updated

static func field_cost(factor: float) -> float:
	return setting("training_l2_retrain_cost",25.0) if factor <= 2.0+EPSILON else setting("training_l3_retrain_cost",50.0)

# Any friendly Barracks serves (user, 2026-11-25): the paying site's and its pair partner's. The Barracks'
# own site steps the training, so its level applies and nothing advances twice.
static func _nearest(production, at: Vector2, factor: float) -> String:
	var best := ""
	var distance := setting("training_radius",100.0)
	for site in [production]+production.neighbours:
		for id: String in site.buildings:
			var building: Dictionary = site.buildings[id]
			if not _operational(site,id) or factor > maximum_factor(building)+EPSILON:
				continue
			var candidate: float = at.distance_to(building.position)
			if candidate <= distance:
				best = id
				distance = candidate
	return best

static func field_error(unit_id: String, forces, production, factor: float, gold: float) -> String:
	var unit: Dictionary = forces.controlled_units().get(unit_id,{})
	if unit.is_empty() or unit.get("variant","") not in PRODUCTS:
		return "Only Barracks infantry can train"
	if not is_finite(factor) or factor < 1.0 or factor > 3.0:
		return "Training duration must be between 1x and 3x"
	if float(unit.get("training_remaining",0.0)) > EPSILON:
		return "Training in progress"
	for kit: String in forces.KITS:
		if float(unit.get(kit+"_training_remaining",0.0)) > EPSILON:
			return "%s rearm in progress" % forces.KITS[kit]
	if unit.get("destination") != null:
		return "Stop the squad to train"
	if bonus(factor) <= float(unit.get("training",0.0))+EPSILON:
		return "Choose stronger training than the squad already has"
	if _nearest(production,unit.position,factor) == "":
		return "Needs an operational Level %d Barracks within %d" % [ceili(factor),roundi(setting("training_radius",100.0))]
	if gold < field_cost(factor):
		return "Needs %dg" % ceili(field_cost(factor))
	return ""

static func start_field(unit_id: String, forces, production, factor: float, economy) -> String:
	var error := field_error(unit_id,forces,production,factor,economy.gold)
	if error != "":
		return error
	if not economy.spend(field_cost(factor)):
		return "Needs %dg" % ceili(field_cost(factor))
	var unit: Dictionary = forces.controlled_units()[unit_id]
	var old_factor := 1.0+float(unit.get("training",0.0))/maxf(EPSILON,setting("training_bonus_per_extra",0.1))
	unit["training_remaining"] = float(Data.PRODUCTS[unit.variant].seconds)*(factor-old_factor)
	unit["training_target_bonus"] = bonus(factor)
	unit["training_barracks_id"] = _nearest(production,unit.position,factor)
	return ""

static func step_field(delta: float, forces, production) -> void:
	if not is_finite(delta) or delta <= 0.0:
		return
	var req := maxf(1.0,float(Data.SETTINGS.get("building_staff",20.0)))
	for unit: Dictionary in forces.controlled_units().values():
		var remaining := float(unit.get("training_remaining",0.0))
		var id: String = unit.get("training_barracks_id","")
		if remaining <= EPSILON or not _operational(production,id):
			continue
		if unit.get("destination") != null or unit.position.distance_to(production.buildings[id].position) > setting("training_radius",100.0):
			continue
		var speed := clampf(float(production.buildings[id].get("workers",req))/req,0.0,1.0)
		remaining = maxf(0.0,remaining-delta*speed)
		unit["training_remaining"] = remaining
		if remaining <= EPSILON:
			apply(unit,float(unit.training_target_bonus))
			unit["training_remaining"] = 0.0
			unit.erase("training_target_bonus")
			unit.erase("training_barracks_id")

extends RefCounted

# The scripted blue defender used as a fixed opponent in commander matches
# (planning/enemy-commander.md). Every BLUE_SECONDS its armed units hold their posts;
# when blue observes a red formation within ALERT of the base, each armed unit
# targets the nearest one and closes to firing range. It reads only blue's
# observations (`forces._visible`). With an economy (slice 2) it also replaces losses:
# when it has fewer formations of a kind than `target_mix` and that building's queue is
# empty, it queues one.

const ID := "scripted-defender"
const VERSION := "0.2"
const ALERT := 160.0 # Map units from the base centre.
const RETURN := 25.0 # Map units from its post before a unit walks back.
const SPARE_GOLD := 250.0 # With the mix complete and this much gold, add another infantry company.

var base := Vector2.ZERO
var posts := {} # unit id -> starting position
var _last := {} # unit id -> last order key (only changes are issued)
var target_mix := {} # product -> formations to keep (empty: no rebuilding)

func _init(base_centre: Vector2, forces, mix: Dictionary = {}) -> void:
	base = base_centre
	target_mix = mix
	for unit: Dictionary in forces._units.values():
		posts[unit.id] = unit.position

func describe() -> Dictionary:
	return {"id":ID,"version":VERSION,"target_mix":target_mix}

func decide(forces, production = null, economy = null) -> Array:
	var orders := []
	if production != null and economy != null:
		for product: String in target_mix:
			var have: int = forces._units.values().filter(func(u): return u.get("variant","") == product).size()
			for building: Dictionary in production.buildings.values():
				if building.queue.any(func(q): return q.product == product):
					have += 1
			if have < int(target_mix[product]):
				for building: Dictionary in production.buildings.values():
					if building.queue.is_empty() and production.queue_error(building.id,product,economy.gold,economy.stockpiles,production.available_population(economy),economy) == "":
						orders.append({"type":"build","product":product,"building":building.id})
						break
		if orders.is_empty() and economy.gold >= SPARE_GOLD:
			for building: Dictionary in production.buildings.values():
				if building.queue.is_empty() and production.queue_error(building.id,"infantry",economy.gold,economy.stockpiles,production.available_population(economy),economy) == "":
					orders.append({"type":"build","product":"infantry","building":building.id})
					break
	var threats := []
	for id: String in forces._visible:
		if forces._enemies.has(id) and forces._visible[id].position.distance_to(base) <= ALERT:
			threats.append(forces._visible[id])
	for unit: Dictionary in forces._units.values():
		if unit.has("artillery"):
			if unit.destination == null and unit.get("gun_action","") == "" and not forces.artillery_ready(unit) and threats.any(func(t): return forces._artillery_opposes(unit,t) and unit.position.distance_to(t.position) <= unit.fire_range):
				orders.append({"type":"lay_guns","unit":unit.id})
			continue
		if unit.get("unarmed",false) or unit.get("builder",false) or not forces.FIRE_RANGE.has(unit.kind):
			continue
		if threats.is_empty():
			var post: Vector2 = posts.get(unit.id,unit.position)
			if unit.position.distance_to(post) > RETURN and _last.get(unit.id,"") != "post":
				orders.append({"type":"move","unit":unit.id,"point":post})
				_last[unit.id] = "post"
			continue
		var nearest: Dictionary = threats[0]
		for threat: Dictionary in threats:
			if threat.position.distance_to(unit.position) < nearest.position.distance_to(unit.position):
				nearest = threat
		if _last.get(unit.id,"") != "attack:"+nearest.id:
			orders.append({"type":"attack","unit":unit.id,"target":nearest.id})
			_last[unit.id] = "attack:"+nearest.id
		var reach: float = forces.direct_reach(unit)
		if unit.position.distance_to(nearest.position) > reach and unit.destination == null:
			orders.append({"type":"move","unit":unit.id,"point":nearest.position+nearest.position.direction_to(unit.position)*reach*0.8,
				"attack_target":nearest.id})
		elif production != null and unit.kind == "rifle" and unit.destination == null and float(unit.get("suppression",0.0)) >= 8.0 \
				and forces.cover_of(unit) == "" and not forces.is_prone(unit) and _last.get(unit.id,"") != "cover":
			orders.append({"type":"get_cover","unit":unit.id})
			_last[unit.id] = "cover"
	return orders

# Carry out one blue order (live or replayed). Returns an error text or "".
static func apply(order: Dictionary, forces, production = null, economy = null) -> String:
	match order.get("type",""):
		"get_cover":
			var res: Dictionary = forces.seek_cover([order.unit],"blue")
			return res.get("error","")
		"prone":
			return forces.submit_prone(order.unit,bool(order.get("down",true)),"blue")
		"bound_advance":
			var pt: Variant = order.point
			if typeof(pt) == TYPE_ARRAY: pt = Vector2(pt[0],pt[1])
			return forces.start_bounding_advance(order.get("units",[order.get("unit","")]),pt,"blue")
		"lay_guns", "recover_guns":
			return forces.submit_gun_order(order.unit,"lay" if order.type == "lay_guns" else "recover")
		"build":
			if production == null or not production.queue(order.building,order.product,economy):
				return "Cannot queue"
			return ""
		"attack":
			return forces.submit_attack(order.unit,order.target)
		"move":
			var point: Variant = order.point
			if typeof(point) == TYPE_ARRAY:
				point = Vector2(point[0],point[1])
			if not forces.submit_move(order.unit,point): return "No route"
			# Closing to fire is a tactical attack, unlike an ordinary player Move.
			# submit_move clears the previous attack, so restore this recorded intent.
			if order.has("attack_target"):
				var unit: Dictionary = forces._units[order.unit]
				unit["focus"] = order.attack_target
				unit["attack_move"] = true
			return ""
	return "Unknown blue order"

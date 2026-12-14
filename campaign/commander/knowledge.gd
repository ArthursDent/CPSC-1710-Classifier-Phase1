extends RefCounted

# What one faction knows (planning/enemy-commander.md). Built only from that
# faction's own units' sight, using the same rules as the player's fog
# (`Forces._can_see`): contacts seen now, and dated last-seen reports of
# everything seen before. Slice 1: the red faction watching blue.

var side := "red"
var reports := {} # id -> {"id","kind","type" (unit|building),"position","last_seen","hp_fraction"}
var visible := {} # ids seen at the latest update
var air_seen_at := -1.0 # Last time an enemy aircraft or UAV was seen; an FPV's report is dropped a second after impact.

func observers(forces) -> Array:
	return forces._enemies.values() if side == "red" else forces._units.values()+forces._world_buildings.values()

# Look again with every red unit. Returns the ids seen for the first time.
func update(forces, time: float) -> Array[String]:
	var first: Array[String] = []
	visible.clear()
	var subjects: Array = []
	var opposing: Dictionary = forces._units if side == "red" else forces._enemies
	var observers: Array = self.observers(forces)
	var grid: Dictionary = forces._observation_grid(observers)
	for unit: Dictionary in opposing.values():
		if unit.get("hp",0.0) <= 0.0: continue
		subjects.append([unit,"building" if unit.get("structure",false) else "unit"])
	for building: Dictionary in forces._world_buildings.values() if side == "red" else []:
		if building.hp > 0.0:
			subjects.append([building,"building"])
	forces._begin_spot(opposing)
	var candidates: Array = forces._observation_candidates_each(subjects.map(func(entry): return entry[0]),observers,grid)
	for index in subjects.size():
		var entry: Array = subjects[index]
		var subject: Dictionary = entry[0]
		var seen := false
		for observer: Dictionary in candidates[index]:
			if forces._can_see(observer,subject):
				seen = true
				break
		if not seen:
			continue
		if not reports.has(subject.id):
			first.append(subject.id)
		visible[subject.id] = true
		if subject.get("aircraft",false) or subject.get("drone_role","") != "": air_seen_at = time
		reports[subject.id] = {"id":subject.id,"kind":subject.kind,"type":entry[1],"position":subject.position,
			"last_seen":time,"hp_fraction":float(subject.hp)/maxf(float(subject.max_hp),0.001),
			"product":subject.get("variant",""),"aircraft":subject.get("aircraft",false),"uav":subject.get("drone_role","") != "","miner":subject.get("miner",false),
			"cargo_truck":subject.get("cargo_truck",false),"artillery":subject.has("artillery"),
			"anti_air":subject.get("variant","") == "s300" or subject.get("sa7",false) or subject.kind == "antiair_battery"}
	# A report of something now known destroyed (seen gone from a spot a red unit can see) is dropped.
	var unseen: Array = reports.keys().filter(func(id): return not visible.has(id))
	candidates = forces._observation_candidates_each(unseen.map(func(id): return reports[id]),observers,grid)
	for index in unseen.size():
		var id: String = unseen[index]
		var report: Dictionary = reports[id]
		for observer: Dictionary in candidates[index]:
			if observer.position.distance_squared_to(report.position) <= 100.0 and forces._can_see(observer,{"id":id,"kind":report.kind,"position":report.position}):
				reports.erase(id)
				break
	forces._end_spot()
	return first

func export_state() -> Dictionary:
	return {"reports":reports.duplicate(true),"visible":visible.keys(),"air_seen_at":air_seen_at}

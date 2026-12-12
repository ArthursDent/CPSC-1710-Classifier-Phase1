extends RefCounted

# Two separated stationary receivers estimate the launch area of an observed
# enemy UAV. This report never enters sight, remembered contacts or targeting.
const Data = preload("res://campaign/production_data.gd")
const World = preload("res://shared/world.gd")

static func receivers(forces, drone: Dictionary) -> Array:
	var result := []
	for unit: Dictionary in forces._units.values():
		if unit.get("electronic_warfare",false) and unit.get("ew_active",true) and float(unit.get("hp",0)) > 0 and unit.get("destination") == null and unit.position.distance_to(drone.position) <= float(unit.fire_range):
			result.append(unit)
	return result

static func step(delta: float, forces) -> void:
	forces.step_radar_reports(delta)
	for id: String in forces.ew_reports.keys():
		forces.ew_reports[id].remaining -= delta
		if forces.ew_reports[id].remaining <= 0:
			forces.ew_reports.erase(id)
	var baseline := maxf(1,float(Data.SETTINGS.get("ew_pair_baseline",20)))
	for drone: Dictionary in forces._enemies.values():
		if drone.get("drone_role","") == "" or not forces._visible.has(drone.id):
			continue
		var origin: Variant = drone.get("launch_origin")
		if origin == null:
			continue # No fabricated launch location for unrelated/legacy aircraft.
		var stations := receivers(forces,drone)
		var pair := []
		for i in stations.size():
			for j in range(i+1,stations.size()):
				if stations[i].position.distance_to(stations[j].position) >= baseline:
					pair = [stations[i].id,stations[j].id]
					break
			if not pair.is_empty():
				break
		if pair.is_empty():
			continue
		var radius := maxf(1,float(Data.SETTINGS.get("ew_origin_radius",40)))
		var estimate := Vector2(roundf(origin.x/radius)*radius,roundf(origin.y/radius)*radius)
		estimate = estimate.clamp(World.BOUNDS.position,World.BOUNDS.end)
		forces.ew_reports[drone.id] = {"position":estimate,"radius":radius,"remaining":maxf(0.1,float(Data.SETTINGS.get("ew_report_seconds",30))),"receivers":pair}

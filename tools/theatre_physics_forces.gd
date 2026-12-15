extends "res://tools/theatre_baseline_forces.gd"

# Inclusive timers; children overlap parents. Disabled controls use the same subclass.
var profile_level := "off"
var totals_us := {}
var calls := {}
var legacy_bunker_check := false # Paired profiling only; never a production setting.
var legacy_target_search := false
var legacy_sight_lookup := false
var legacy_observer_scan := false
var legacy_building_sight := false

func cover_of(unit: Dictionary, shooter_pos: Variant = null) -> String:
	if profile_level == "off": return super.cover_of(unit,shooter_pos)
	var started := Time.get_ticks_usec()
	var result := super.cover_of(unit,shooter_pos)
	record_stage("cover_of",started)
	return result

func in_bunker(unit: Dictionary) -> bool:
	if profile_level == "off": return cover_of(unit) == "Bunker" if legacy_bunker_check else super.in_bunker(unit)
	var started := Time.get_ticks_usec()
	var result := cover_of(unit) == "Bunker" if legacy_bunker_check else super.in_bunker(unit)
	record_stage("in_bunker",started)
	return result

func record_stage(key: String, started: int) -> void:
	totals_us[key] = int(totals_us.get(key,0))+Time.get_ticks_usec()-started
	calls[key] = int(calls.get(key,0))+1

func step(delta: float) -> void:
	if not (profile_level != "off"):
		super.step(delta)
		return
	var started := Time.get_ticks_usec()
	super.step(delta)
	record_stage("step",started)

func _step_once(delta: float) -> void:
	if not (profile_level != "off"):
		super._step_once(delta)
		return
	var started := Time.get_ticks_usec()
	super._step_once(delta)
	record_stage("_step_once",started)

func _theatre_combat(delta: float) -> void:
	if not (profile_level != "off"):
		super._theatre_combat(delta)
		return
	var started := Time.get_ticks_usec()
	super._theatre_combat(delta)
	record_stage("_theatre_combat",started)

func _update_observations() -> void:
	if not (profile_level != "off"):
		if legacy_observer_scan: _update_observations_before_grid()
		elif legacy_building_sight: _update_observations_before_buildings()
		else: super._update_observations()
		return
	var started := Time.get_ticks_usec()
	if legacy_observer_scan: _update_observations_before_grid()
	elif legacy_building_sight: _update_observations_before_buildings()
	else: super._update_observations()
	record_stage("_update_observations",started)

func _building_sensors() -> Array:
	if profile_level == "off": return super._building_sensors()
	var started := Time.get_ticks_usec()
	var result := super._building_sensors()
	record_stage("_building_sensors",started)
	return result

func _observation_grid(observers: Array) -> Dictionary:
	if profile_level == "off": return super._observation_grid(observers)
	var started := Time.get_ticks_usec()
	var result := super._observation_grid(observers)
	record_stage("_observation_grid",started)
	return result

func _update_cover() -> void:
	if not (profile_level != "off"):
		super._update_cover()
		return
	var started := Time.get_ticks_usec()
	super._update_cover()
	record_stage("_update_cover",started)

func _step_works(delta: float) -> void:
	if not (profile_level != "off"):
		super._step_works(delta)
		return
	var started := Time.get_ticks_usec()
	super._step_works(delta)
	record_stage("_step_works",started)

func _step_drones(delta: float) -> void:
	if not (profile_level != "off"):
		super._step_drones(delta)
		return
	var started := Time.get_ticks_usec()
	super._step_drones(delta)
	record_stage("_step_drones",started)

func _step_aircraft(delta: float) -> void:
	if not (profile_level != "off"):
		super._step_aircraft(delta)
		return
	var started := Time.get_ticks_usec()
	super._step_aircraft(delta)
	record_stage("_step_aircraft",started)

func _aircraft_combat(delta: float) -> void:
	if not (profile_level != "off"):
		super._aircraft_combat(delta)
		return
	var started := Time.get_ticks_usec()
	super._aircraft_combat(delta)
	record_stage("_aircraft_combat",started)

func _step_electronic_warfare(delta: float) -> void:
	if not (profile_level != "off"):
		super._step_electronic_warfare(delta)
		return
	var started := Time.get_ticks_usec()
	super._step_electronic_warfare(delta)
	record_stage("_step_electronic_warfare",started)

func _step_group_scripts(delta: float) -> void:
	if not (profile_level != "off"):
		super._step_group_scripts(delta)
		return
	var started := Time.get_ticks_usec()
	super._step_group_scripts(delta)
	record_stage("_step_group_scripts",started)

func _advance_with_fuel(unit: Dictionary, delta: float, red: bool) -> void:
	if not (profile_level != "off"):
		super._advance_with_fuel(unit,delta,red)
		return
	var started := Time.get_ticks_usec()
	super._advance_with_fuel(unit,delta,red)
	record_stage("_advance_with_fuel",started)

func _nearest(unit: Dictionary, candidates: Dictionary, reach: float) -> Dictionary:
	if not (profile_level != "off"):
		return _nearest_before_range(unit,candidates,reach) if legacy_target_search else super._nearest(unit,candidates,reach)
	var started := Time.get_ticks_usec()
	var result: Dictionary = _nearest_before_range(unit,candidates,reach) if legacy_target_search else super._nearest(unit,candidates,reach)
	record_stage("_nearest",started)
	return result

# Pre-optimization implementation, retained only for paired checks.
func _nearest_before_range(unit: Dictionary, candidates: Dictionary, reach: float) -> Dictionary:
	var priority: String = unit.get("priority","")
	if priority != "" and priority != "nearest":
		return _preferred(unit,candidates,reach,priority)
	var closest := {}
	var best := INF
	for other: Dictionary in candidates.values():
		var squared: float = unit.position.distance_squared_to(other.position)
		if squared < best and _can_engage(unit,other,reach):
			best = squared
			closest = other
	return closest

func _can_see(observer: Dictionary, subject: Dictionary, personal := false) -> bool:
	if not (profile_level == "fine"):
		return _can_see_before_lookup(observer,subject,personal) if legacy_sight_lookup else super._can_see(observer,subject,personal)
	var started := Time.get_ticks_usec()
	var result: bool = _can_see_before_lookup(observer,subject,personal) if legacy_sight_lookup else super._can_see(observer,subject,personal)
	record_stage("_can_see",started)
	return result

# Original pre-optimization visibility routine; profiling/test reference only.
func _can_see_before_lookup(observer: Dictionary, subject: Dictionary, personal := false) -> bool:
	var point: Vector2 = subject.position
	var distance := point.distance_squared_to(observer.position)
	var airborne: bool = observer.kind == "large_drone" or observer.get("aircraft",false)
	var radius: float = observer.get("sight",base_sight(observer.kind))
	if observer.get("kind","") == "antiair_battery" and float(observer.get("build_remaining",0.0)) <= 0.0:
		radius = maxf(radius,AntiAir.sight(observer))
	# Reject only beyond every possible sensor range before terrain/smoke work.
	# The hill bound is permissive; the exact hill and attached-drone rules below
	# still decide visibility. No observation result is cached or delayed.
	var maximum := absf(radius) if airborne else absf(radius)*maxf(1.0,HILL_SIGHT_BONUS)
	if not airborne and observer.get("drone_active",false):
		maximum = maxf(maximum,absf(attached_sight()))
	if distance > maximum*maximum:
		return false
	if _screened(observer.position,point):
		return false
	if not airborne and World.on_hill(observer.position):
		radius *= HILL_SIGHT_BONUS
	if not airborne and distance <= radius * radius and field.clear_sight(observer.position,point) and not _trench_blocks(observer,subject) \
			and not _building_blocks(observer.position,point,subject.get("id","")) \
			and not _woods_blocks_ground_sight(observer.position,subject):
		var firing := float(subject.get("active_fire_until",-INF)) > combat_clock
		if Combat.tunnel_vision(observer) and not firing and not Combat.within_vision(observer,point):
			return false if personal else _attached_sees(observer,subject,distance,airborne,radius)
		if firing or not subject.get("special_forces",false) or distance <= 12.0*12.0:
			return true
		var facing: Vector2 = observer.get("watch_direction",Vector2.LEFT)
		if facing.dot(observer.position.direction_to(point)) >= 0.7:
			return true
	if personal: return false
	return _attached_sees(observer,subject,distance,airborne,radius)

# Original full-scan refresh; comparison only, with current exact sight rules.
func _observed_before_grid(subject: Dictionary) -> bool:
	for observer: Dictionary in _units.values():
		if _can_see(observer, subject):
			return true
	for building: Dictionary in _world_buildings.values():
		if building.hp <= 0.0:
			continue
		var distance: float = building.position.distance_squared_to(subject.position)
		var radius := maxf(building_sight(),AntiAir.sight(building)) if float(building.get("build_remaining",0.0)) <= 0.0 else building_sight()
		if distance > radius*radius:
			continue
		if _screened(building.position,subject.position):
			continue
		if subject.get("special_forces",false) and distance > 12.0*12.0:
			continue
		var from := World.locate(building.position)
		var to := World.locate(subject.position)
		if from.district == "central" and to.district == "central" \
				and not field.clear_sight(from.local,to.local):
			continue
		if _building_blocks(building.position,subject.position,subject.get("id",""),building.id):
			continue
		if _woods_blocks_ground_sight(building.position,subject):
			continue
		return true
	return false


func _update_observations_before_grid() -> void:
	_visible.clear()
	_visible_buildings.clear()
	for enemy: Dictionary in _enemies.values():
		if _observed_before_grid(enemy):
			var report := {"id":enemy.id, "kind":enemy.kind, "position":enemy.position}
			_remembered[enemy.id] = report
			_visible[enemy.id] = report.merged({"hp":enemy.hp, "max_hp":enemy.max_hp})
	for neutral: Dictionary in _neutrals.values():
		if _in_bounds(neutral.position) and _observed_before_grid(neutral):
			_visible[neutral.id] = {"id":neutral.id,"kind":neutral.kind,"position":neutral.position,
				"hp":neutral.hp,"max_hp":neutral.max_hp}
	for id: String in _world_buildings:
		var building: Dictionary = _world_buildings[id]
		if building.hp > 0.0:
			_visible_buildings[id] = {"id":id,"kind":building.kind,"position":building.position,
				"hp":building.hp,"max_hp":building.max_hp,"armor":building.armor,"owner":"blue"}
	for id in _remembered.keys():
		if _visible.has(id):
			continue
		var report: Dictionary = _remembered[id]
		for observer: Dictionary in _units.values():
			if observer.kind != "large_drone" and observer.position.distance_to(report.position) <= Sector.PICK_RADIUS and _can_see(observer,report):
				_remembered.erase(id)
				break

# Original refresh with mobile shortlisting and per-target building setup.
func _observed_by_before_buildings(subject: Dictionary, observers: Array) -> bool:
	for observer: Dictionary in observers:
		if _can_see(observer, subject):
			return true
	for building: Dictionary in _world_buildings.values():
		if building.hp <= 0.0:
			continue
		var distance: float = building.position.distance_squared_to(subject.position)
		var radius := maxf(building_sight(),AntiAir.sight(building)) if float(building.get("build_remaining",0.0)) <= 0.0 else building_sight()
		if distance > radius*radius:
			continue
		if _screened(building.position,subject.position):
			continue
		if subject.get("special_forces",false) and distance > 12.0*12.0:
			continue
		var from := World.locate(building.position)
		var to := World.locate(subject.position)
		if from.district == "central" and to.district == "central" \
				and not field.clear_sight(from.local,to.local):
			continue
		if _building_blocks(building.position,subject.position,subject.get("id",""),building.id):
			continue
		if _woods_blocks_ground_sight(building.position,subject):
			continue
		return true
	return false


func _update_observations_before_buildings() -> void:
	_visible.clear()
	_visible_buildings.clear()
	var observers := _units.values()
	var grid := _observation_grid(observers)
	for enemy: Dictionary in _enemies.values():
		if _observed_by_before_buildings(enemy,_observation_candidates(enemy,observers,grid)):
			var report := {"id":enemy.id, "kind":enemy.kind, "position":enemy.position}
			_remembered[enemy.id] = report
			_visible[enemy.id] = report.merged({"hp":enemy.hp, "max_hp":enemy.max_hp})
	for neutral: Dictionary in _neutrals.values():
		if _in_bounds(neutral.position) and _observed_by_before_buildings(neutral,_observation_candidates(neutral,observers,grid)):
			_visible[neutral.id] = {"id":neutral.id,"kind":neutral.kind,"position":neutral.position,
				"hp":neutral.hp,"max_hp":neutral.max_hp}
	for id: String in _world_buildings:
		var building: Dictionary = _world_buildings[id]
		if building.hp > 0.0:
			_visible_buildings[id] = {"id":id,"kind":building.kind,"position":building.position,
				"hp":building.hp,"max_hp":building.max_hp,"armor":building.armor,"owner":"blue"}
	for id in _remembered.keys():
		if _visible.has(id):
			continue
		var report: Dictionary = _remembered[id]
		for observer: Dictionary in _units.values():
			if observer.kind != "large_drone" and observer.position.distance_to(report.position) <= Sector.PICK_RADIUS and _can_see(observer,report):
				_remembered.erase(id)
				break

func _observed(subject: Dictionary) -> bool:
	if not (profile_level == "fine"):
		return super._observed(subject)
	var started := Time.get_ticks_usec()
	var result: bool = super._observed(subject)
	record_stage("_observed",started)
	return result

func _can_engage(unit: Dictionary, other: Dictionary, reach: float) -> bool:
	if not (profile_level == "fine"):
		return super._can_engage(unit,other,reach)
	var started := Time.get_ticks_usec()
	var result: bool = super._can_engage(unit,other,reach)
	record_stage("_can_engage",started)
	return result

func _building_blocks(from: Vector2, to: Vector2, subject := "", observer := "") -> bool:
	if not (profile_level == "fine"):
		return super._building_blocks(from,to,subject,observer)
	var started := Time.get_ticks_usec()
	var result: bool = super._building_blocks(from,to,subject,observer)
	record_stage("_building_blocks",started)
	return result

func _footprint(building: Dictionary) -> Rect2:
	if not (profile_level == "fine"):
		return super._footprint(building)
	var started := Time.get_ticks_usec()
	var result: Rect2 = super._footprint(building)
	record_stage("_footprint",started)
	return result

extends RefCounted

const Data = preload("res://campaign/production_data.gd")
const World = preload("res://shared/world.gd")

static func drone_defense_enabled(unit: Dictionary, forces) -> bool:
	if unit.get("helicopter",false) and not unit.get("landed",false) and forces.technology(unit,"helicopter_ew"):
		return true
	return unit.get("move_kind",unit.get("kind","")) in forces.FUEL_KINDS and not unit.get("aircraft",false) and unit.get("drone_role","") == "" and not unit.get("train",false) and not forces._neutrals.has(unit.get("id","")) and forces.technology(unit,"drone_defense")

static func step_drone_defense(delta: float, forces) -> void:
	var reach := maxf(0.0,float(Data.SETTINGS.vehicle_drone_defense_range_m))/World.METRES_PER_UNIT
	var heli_reach := 120.0/World.METRES_PER_UNIT
	for side: String in ["blue","red"]:
		if not forces.research[side].has("drone_defense") and not forces.research[side].has("helicopter_ew"): continue
		var shooters: Dictionary = forces._units if side == "blue" else forces._enemies
		var targets: Dictionary = forces._enemies if side == "blue" else forces._units
		var small_drones: Array = targets.values().filter(func(target): return target.get("drone_role","") != "" and target.get("drone_size","small") == "small" and not target.get("aircraft",false))
		var neutrals: Dictionary = forces._neutrals
		var fuel_kinds: Array = forces.FUEL_KINDS
		var enemies: Dictionary = forces._enemies
		var research: Dictionary = forces.research
		for shooter: Dictionary in shooters.values():
			# Inlined drone_defense_enabled and forces.technology (hot: every unit every tick).
			if shooter.get("helicopter",false):
				if shooter.get("landed",false) or not research["red" if enemies.has(shooter.get("id","")) else "blue"].has("helicopter_ew"): continue
			elif not shooter.get("move_kind",shooter.get("kind","")) in fuel_kinds or shooter.get("aircraft",false) or shooter.get("drone_role","") != "" \
					or shooter.get("train",false) or neutrals.has(shooter.get("id","")) or not research["red" if enemies.has(shooter.get("id","")) else "blue"].has("drone_defense"): continue
			if shooter.hp <= 0.0: continue
			var shooter_reach := heli_reach if shooter.get("helicopter",false) else reach
			shooter["drone_defense_cooldown"] = maxf(0.0,float(shooter.get("drone_defense_cooldown",0.0))-delta)
			if shooter.drone_defense_cooldown > 0.0 or shooter.get("disengage",false): continue
			var best: Dictionary = {}
			var nearest := INF
			for target: Dictionary in small_drones:
				if target.hp <= 0.0: continue
				var distance: float = shooter.position.distance_to(target.position)
				if distance > shooter_reach or distance >= nearest or not forces._can_see(shooter,target,true): continue
				best = target
				nearest = distance
			if best.is_empty(): continue
			shooter.drone_defense_cooldown = maxf(0.001,float(Data.SETTINGS.vehicle_drone_defense_seconds))
			var hit: bool = forces.combat_rng.randf() < clampf(float(Data.SETTINGS.vehicle_drone_defense_hit_pct)/100.0,0.0,1.0)
			forces.shots.append({"id":shooter.id,"from":shooter.position,"to":best.position,"side":side,"remaining":0.35,
				"anti_air":true,"drone_defense":true,"hit":hit,"observed":side == "blue" or forces._visible.has(shooter.id)})
			if not hit: continue
			forces.credit_research_damage(best,float(best.hp),shooter.id)
			best.hp = 0.0
			forces._award_kill_xp(best,shooter.id,side == "blue")
			forces._shoot_down_drone(best,targets,targets)

static func sheet(unit: Dictionary) -> Dictionary:
	if unit.get("sa7",false): return Data.SA7_UPGRADE.sheet
	if unit.get("variant",unit.get("kind","")) in ["s300","antiair_battery"]:
		return Data.PRODUCTS.s300.sheet
	return {}

# Manned aircraft (planning/air-units.md): the S300 and Anti-Air Battery engage every aircraft, the SA-7 helicopters only.
static func can_hit(shooter: Dictionary, target: Dictionary) -> bool:
	if target.get("aircraft",false):
		return not shooter.get("sa7",false) or shooter.has("stinger_ammo") or target.get("variant","") in ["chinook","apache","little_bird"]
	return target.get("drone_role","") != ""

static func sight(unit: Dictionary) -> float:
	var spec := sheet(unit)
	return float(spec.get("observation",0.0))/Data.SHEET_UNITS_PER_MAP_UNIT*float(Data.SETTINGS.range_scale)

# One launcher on an infantry squad; four launchers in the vehicle formation or
# battery. Only airborne hostile UAVs are eligible, largest first then nearest.
static func step(delta: float, forces) -> void:
	if delta <= 0.0 or not is_finite(delta): return
	step_drone_defense(delta,forces)
	for side: String in ["blue","red"]:
		var shooters: Array = forces._units.values() if side == "blue" else forces._enemies.values()
		if side == "blue": shooters.append_array(forces._world_buildings.values())
		var targets: Dictionary = forces._enemies if side == "blue" else forces._units
		# Share only eligibility/order, not visibility or health: an earlier launcher may kill a target.
		var aircraft: Array = targets.values().filter(func(target): return target.get("aircraft",false) or target.get("drone_role","") != "")
		for shooter: Dictionary in shooters:
			var spec := sheet(shooter)
			if spec.is_empty() or shooter.hp <= 0.0 or float(shooter.get("build_remaining",0.0)) > 0.0: continue
			if shooter.has("stinger_ammo") and int(shooter.stinger_ammo) <= 0: continue
			if shooter.get("basic_ammo_max",{}).has("ammo_rockets") and int(shooter.get("basic_ammo",{}).get("ammo_rockets",0)) <= 0: continue
			shooter["aa_cooldown"] = maxf(0.0,float(shooter.get("aa_cooldown",0.0))-delta)
			if shooter.aa_cooldown > 0.0 or shooter.get("disengage",false): continue
			var best: Dictionary = {}
			var best_size := -1
			var nearest := INF
			var training := 1.0+float(shooter.get("training",0.0))
			var reach := float(spec.range)/Data.SHEET_UNITS_PER_MAP_UNIT*float(Data.SETTINGS.range_scale)*training
			for target: Dictionary in aircraft:
				if not can_hit(shooter,target) or target.hp <= 0.0: continue
				var distance: float = shooter.position.distance_to(target.position)
				if distance > reach: continue
				if not (forces._visible.has(target.id) if side == "blue" else forces.red_sees(target)): continue
				if shooter.get("focus","") == target.id:
					best = target
					break
				if not shooter.get("fire_at_will",true): continue
				var size := 3 if target.get("aircraft",false) else Data.UAV_SIZES.find(target.get("drone_size","small")) # Manned aircraft rank above Large UAVs.
				if size < best_size or (size == best_size and distance >= nearest): continue
				best = target
				best_size = size
				nearest = distance
			if best.is_empty(): continue
			shooter["aa_cooldown"] = 1.0/maxf(0.001,float(spec.shots_per_second))
			var launchers := 1 if shooter.get("sa7",false) else 4
			var strength := clampf(float(shooter.hp)/maxf(0.001,float(shooter.max_hp)),0.0,1.0)
			var amount := float(spec.attack)*launchers*strength*training
			var evaded: bool = best.get("variant","") == "f18" and forces.technology(best,"jet_survivability") and forces.combat_rng.randf() < 0.5
			if shooter.has("stinger_ammo"): shooter.stinger_ammo = maxi(0,int(shooter.stinger_ammo)-1)
			if shooter.get("basic_ammo_max",{}).has("ammo_rockets"):
				shooter.basic_ammo["ammo_rockets"] = maxi(0,int(shooter.basic_ammo.get("ammo_rockets",0))-1)
			forces.shots.append({"id":shooter.id,"from":shooter.position,"to":best.position,"side":side,"remaining":0.35,
				"anti_air":true,"evaded":evaded,"observed":side == "blue" or forces._visible.has(shooter.id)})
			if evaded: continue
			forces.credit_research_damage(best,amount,shooter.id)
			best.hp -= amount
			if best.hp <= 0.0:
				forces._award_kill_xp(best,shooter.id,side == "blue")
				forces._shoot_down_drone(best,targets,targets)

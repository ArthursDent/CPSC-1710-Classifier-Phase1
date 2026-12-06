extends RefCounted

const Data = preload("res://campaign/production_data.gd")

static func sheet(unit: Dictionary) -> Dictionary:
	if unit.get("sa7",false): return Data.SA7_UPGRADE.sheet
	if unit.get("variant",unit.get("kind","")) in ["s300","antiair_battery"]:
		return Data.PRODUCTS.s300.sheet
	return {}

# Manned aircraft (planning/air-units.md): the S300 and Anti-Air Battery engage every aircraft, the SA-7 helicopters only.
static func can_hit(shooter: Dictionary, target: Dictionary) -> bool:
	if target.get("aircraft",false):
		return not shooter.get("sa7",false) or shooter.has("stinger_ammo") or target.get("variant","") in ["chinook","apache"]
	return target.get("drone_role","") != ""

static func sight(unit: Dictionary) -> float:
	var spec := sheet(unit)
	return float(spec.get("observation",0.0))/Data.SHEET_UNITS_PER_MAP_UNIT*float(Data.SETTINGS.range_scale)

# One launcher on an infantry squad; four launchers in the vehicle formation or
# battery. Only airborne hostile UAVs are eligible, largest first then nearest.
static func step(delta: float, forces) -> void:
	if delta <= 0.0 or not is_finite(delta): return
	for side: String in ["blue","red"]:
		var shooters: Array = forces._units.values() if side == "blue" else forces._enemies.values()
		if side == "blue": shooters.append_array(forces._world_buildings.values())
		var targets: Dictionary = forces._enemies if side == "blue" else forces._units
		for shooter: Dictionary in shooters:
			var spec := sheet(shooter)
			if spec.is_empty() or shooter.hp <= 0.0 or float(shooter.get("build_remaining",0.0)) > 0.0: continue
			if shooter.has("stinger_ammo") and int(shooter.stinger_ammo) <= 0: continue
			shooter["aa_cooldown"] = maxf(0.0,float(shooter.get("aa_cooldown",0.0))-delta)
			if shooter.aa_cooldown > 0.0 or shooter.get("disengage",false): continue
			var best: Dictionary = {}
			var best_size := -1
			var nearest := INF
			var training := 1.0+float(shooter.get("training",0.0))
			var reach := float(spec.range)/Data.SHEET_UNITS_PER_MAP_UNIT*float(Data.SETTINGS.range_scale)*training
			for target: Dictionary in targets.values():
				if not can_hit(shooter,target) or target.hp <= 0.0: continue
				var distance: float = shooter.position.distance_to(target.position)
				if distance > reach: continue
				if not (forces._visible.has(target.id) if side == "blue" else forces.red_sees(target)): continue
				if shooter.get("focus","") == target.id:
					best = target
					break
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
			forces.credit_research_damage(best,amount,shooter.id)
			best.hp -= amount
			if shooter.has("stinger_ammo"): shooter.stinger_ammo = maxi(0,int(shooter.stinger_ammo)-1)
			forces.shots.append({"id":shooter.id,"from":shooter.position,"to":best.position,"side":side,"remaining":0.35,
				"anti_air":true,"observed":side == "blue" or forces._visible.has(shooter.id)})
			if best.hp <= 0.0:
				forces._award_kill_xp(best,shooter.id,side == "blue")
				forces._shoot_down_drone(best,targets,targets)

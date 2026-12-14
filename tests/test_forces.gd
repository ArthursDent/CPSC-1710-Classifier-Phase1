extends SceneTree

const Forces := preload("res://campaign/forces.gd")
const Sector := preload("res://shared/sector.gd")
const Economy := preload("res://campaign/economy.gd")
const Production := preload("res://campaign/production.gd")
const ProductionData := preload("res://campaign/production_data.gd")
const Hauling := preload("res://campaign/hauling.gd")
const AntiAir := preload("res://campaign/anti_air.gd")
const World := preload("res://shared/world.gd")

var failures := 0


func check(passes: bool, description: String) -> void:
	if not passes:
		failures += 1
		printerr("FAIL: ", description)


func _initialize() -> void:
	var forces := Forces.new()
	check(forces.snapshot_for(Sector.PLAYER).is_empty(), "new ground roster is empty")
	for invalid_position in [Vector2(-1, 30), Vector2(NAN, 20), Sector.WORLD_SIZE]:
		check(forces.add_unit("rifle", invalid_position).is_empty(), "invalid spawn rejected")
	check(forces.add_unit("invalid", Vector2.ZERO).is_empty(), "unknown unit rejected")
	var rifle := forces.add_unit("rifle", Vector2(10, 10))
	var truck := forces.add_unit("technical", Vector2(10, 20))
	var reinforcement := forces.add_unit("rifle", Vector2(10, 30))
	check(not rifle.is_empty() and not truck.is_empty() and not reinforcement.is_empty(), "valid spawns")
	check(rifle != reinforcement and rifle != truck and reinforcement != truck, "unique unit IDs")
	check(forces.submit_move(rifle, Vector2(210, 10)), "rifle accepts order")
	check(forces.submit_move(truck, Vector2(160, 20)), "technical accepts order")
	check(not forces.submit_move(truck, Vector2(INF, 0)), "invalid redirect rejected")
	forces.step(1.0)
	var roster := forces.snapshot_for(Sector.PLAYER)
	check(roster.size() == 3, "all successful spawns present")
	if roster.size() == 3:
		check(roster[0].kind == "rifle" and roster[1].kind == "technical", "kind exposed in snapshot")
		check(roster[0].position == Vector2(58, 10), "rifle speed")
		check(roster[1].position == Vector2(102, 20), "technical speed")
		check(roster[2].position == Vector2(10, 30), "reinforcement holds its spawn")
	forces.submit_move(rifle, Vector2(60, 80))
	forces.step(10.0)
	roster = forces.snapshot_for(Sector.PLAYER)
	if roster.size() == 3:
		check(roster[0].position == Vector2(60, 80) and roster[0].destination == null, "rifle redirect arrival")
		check(roster[1].position == Vector2(160, 20) and roster[1].destination == null, "technical arrival")
	check(forces.snapshot_for("red").is_empty(), "other faction cannot access the ground roster")
	_test_basic_ammo_combat()
	_test_basic_ammo_reload_and_resupply()
	_test_ammo_cache_lifecycle()
	if failures == 0:
		print("PASS: ground spawns, stable IDs, rifle and technical movement, visibility, and basic ammo")
	quit(1 if failures else 0)


func _step_theatre(f: Forces, seconds: float) -> void:
	for i in roundi(seconds * 60.0):
		f.step(1.0 / 60.0)


func _open_spot() -> Vector2:
	for y in range(120, 440, 8):
		var ok := true
		for x in range(120, 620, 16):
			var p := Vector2(x, y)
			if World.terrain_at(p) != "Open" or not World.passable(p, "technical"):
				ok = false
				break
		if ok:
			return Vector2(160, float(y))
	return Vector2(240, 285)


func _test_basic_ammo_combat() -> void:
	var f := Forces.new()
	f.theatre = true
	var p := _open_spot()

	# 1. Direct-fire bullet depletion & final partial volley + hold fire at 0.
	var inf_id := f.add_product("infantry", p)
	var inf: Dictionary = f._units[inf_id]
	check(inf.basic_ammo_max.get("ammo_bullets", 0) == 900, "Infantry 2-min bullets pool is 900")
	inf["auto_resupply"] = false
	inf.basic_ammo["ammo_bullets"] = 15
	f.add_garrison("G1", p + Vector2(30, 0), 10000.0)
	_step_theatre(f, 0.2)
	check(inf.basic_ammo.ammo_bullets == 3, "First infantry volley consumes 12 bullets (left=%d)" % inf.basic_ammo.ammo_bullets)
	_step_theatre(f, 1.7)
	check(inf.basic_ammo.ammo_bullets == 0 and f.out_of_ammo(inf), "Second infantry volley fires remaining 3 bullets and hits 0")
	f.shots.clear()
	_step_theatre(f, 2.0)
	check(f.shots.is_empty(), "Infantry holds fire at 0 bullets")

	# 2. Dual-weapon Abrams: rockets empty -> still fires MG at infantry; both empty -> holds fire.
	var f2 := Forces.new()
	f2.theatre = true
	var tank_id := f2.add_product("abrams", p)
	var tank: Dictionary = f2._units[tank_id]
	check(tank.basic_ammo_max.get("ammo_rockets", 0) == 300 and tank.basic_ammo_max.get("ammo_bullets", 0) == 300,
		"Abrams carries separate rocket and bullet pools")
	tank["auto_resupply"] = false
	tank.basic_ammo["ammo_rockets"] = 0
	tank.basic_ammo["ammo_bullets"] = 20
	f2.add_garrison("G2", p + Vector2(30, 0), 10000.0)
	var g2: Dictionary = f2._enemies["G2"]
	_step_theatre(f2, 2.0)
	check(tank.basic_ammo.ammo_bullets < 20 and g2.hp < 10000.0, "Abrams with 0 rockets still fires secondary MG at infantry (bullets=%d hp=%.1f)" % [tank.basic_ammo.ammo_bullets, g2.hp])
	tank.basic_ammo["ammo_bullets"] = 0
	f2.shots.clear()
	var hp_before: float = g2.hp
	_step_theatre(f2, 2.0)
	check(f2.shots.is_empty() and is_equal_approx(g2.hp, hp_before), "Abrams holds fire completely when both pools are 0")

	# 3. Artillery HE shell depletion & hold fire; mortar 1-shell salvo; smoke unaffected.
	var f3 := Forces.new()
	f3.theatre = true
	var arty_id := f3.add_product("artillery_105", p)
	var arty: Dictionary = f3._units[arty_id]
	check(arty.basic_ammo_max.get("ammo_shells", 0) == 72, "105mm starts with 72 HE shells")
	arty["auto_resupply"] = false
	arty["gun_deployment"] = 1.0
	arty.basic_ammo["ammo_shells"] = 4
	f3.add_garrison("G3", p + Vector2(40, 0), 10000.0)
	_step_theatre(f3, 0.2)
	check(arty.basic_ammo.ammo_shells == 0 and int(arty.get("volleys", 0)) == 1, "105mm consumes 4 shells for 1 HE salvo")
	_step_theatre(f3, 15.0)
	check(int(arty.get("volleys", 0)) == 1, "105mm holds HE fire at 0 shells")
	check(f3.fire_smoke(arty_id, p + Vector2(60, 0)) == "", "Smoke still fires when HE shells are 0")

	var mor_id := f3.add_product("mortar_60", p + Vector2(4, 0))
	var mor: Dictionary = f3._units[mor_id]
	check(mor.basic_ammo_max.get("ammo_shells", 0) == 20, "60mm mortar starts with 20 shells")
	mor["auto_resupply"] = false
	mor["gun_deployment"] = 1.0
	mor.basic_ammo["ammo_shells"] = 1
	_step_theatre(f3, 0.2)
	check(mor.basic_ammo.ammo_shells == 0 and int(mor.get("volleys", 0)) == 1, "60mm mortar consumes 1 shell per salvo")
	_step_theatre(f3, 8.0)
	check(int(mor.get("volleys", 0)) == 1, "60mm mortar holds HE fire at 0 shells")

	# 4. S-300 rocket depletion & aircraft gun bullets.
	var s300_id := f3.add_product("s300", p + Vector2(8, 0))
	var s300: Dictionary = f3._units[s300_id]
	check(s300.basic_ammo_max.get("ammo_rockets", 0) == 120, "S-300 starts with 120 rockets")
	s300["auto_resupply"] = false
	s300.basic_ammo["ammo_rockets"] = 1
	var uav := f3._unit("UAV-1", "large_drone", p + Vector2(20, 0))
	uav["drone_role"] = "isr"
	uav.hp = 5000.0
	uav.max_hp = 5000.0
	f3._enemies["UAV-1"] = uav
	f3._update_observations()
	AntiAir.step(0.1, f3)
	check(s300.basic_ammo.ammo_rockets == 0, "S-300 consumes 1 rocket on AA shot")
	var aa_shots_before := f3.shots.size()
	AntiAir.step(4.5, f3)
	AntiAir.step(0.1, f3)
	check(f3.shots.size() == aa_shots_before, "S-300 holds fire at 0 rockets")

	var apache_id := f3.add_product("apache", p + Vector2(12, 0))
	var f18_id := f3.add_product("f18", p + Vector2(16, 0))
	check(f3._units[apache_id].basic_ammo_max.get("ammo_bullets", 0) == 150, "Apache gun starts with 150 bullets")
	check(f3._units[f18_id].basic_ammo_max.get("ammo_bullets", 0) == 480, "F/A-18 cannon starts with 480 bullets")
	check(f3._units[apache_id].ammo.get("hellfire", 0) == 8, "Apache retains Hellfire missile ammo")


func _test_basic_ammo_reload_and_resupply() -> void:
	var f := Forces.new()
	f.theatre = true
	var prod := Production.new()
	var econ := Economy.new()
	econ.stockpiles["ammo_bullets"] = 500
	econ.stockpiles["ammo_rockets"] = 1000
	f.drone_economy = econ
	var p := _open_spot()

	# Barracks with 100 local bullets + Logistics Center + Ammo Cache with 50 local bullets.
	var id_bar := prod.add_building("barracks", p, true)
	var id_log := prod.add_building("logistics_center", p + Vector2(200, 0), true)
	var id_amm := prod.add_building("ammo_cache", p + Vector2(400, 0), true)
	var id_veh := prod.add_building("vehicle_factory", p + Vector2(200, 50), true)
	var id_res := prod.add_building("research_facility", p + Vector2(0, 50), true)
	var b_barracks: Dictionary = prod.buildings[id_bar]
	var b_center: Dictionary = prod.buildings[id_log]
	var b_cache: Dictionary = prod.buildings[id_amm]
	var b_vfac: Dictionary = prod.buildings[id_veh]
	b_barracks["stores"] = {"ammo_bullets": 100}
	b_cache["stores"] = {"ammo_bullets": 50}
	f.set_world_buildings(prod.buildings)

	# Reload at Barracks: draws 100 local first, then 100 from faction stockpile.
	var inf_id := f.add_product("infantry", p + Vector2(20, 0))
	var inf: Dictionary = f._units[inf_id]
	inf.basic_ammo["ammo_bullets"] = 700
	_step_theatre(f, 6.5)
	check(inf.basic_ammo.ammo_bullets == 900 and Hauling.stored(b_barracks, "ammo_bullets") == 0 and econ.stockpiles.ammo_bullets == 400,
		"Barracks reload draws local store first then faction stock (bullets=%d stock=%d)" % [inf.basic_ammo.ammo_bullets, econ.stockpiles.ammo_bullets])

	# Reload at Logistics Center: draws from faction stockpile.
	var inf2_id := f.add_product("infantry", b_center.position + Vector2(20, 0))
	var inf2: Dictionary = f._units[inf2_id]
	inf2.basic_ammo["ammo_bullets"] = 800
	_step_theatre(f, 6.5)
	check(inf2.basic_ammo.ammo_bullets == 900 and econ.stockpiles.ammo_bullets == 300,
		"Logistics Center reload draws faction stock (bullets=%d stock=%d)" % [inf2.basic_ammo.ammo_bullets, econ.stockpiles.ammo_bullets])

	# Reload at Ammo Cache: draws ONLY physical cache store, never faction stockpile.
	var inf3_id := f.add_product("infantry", b_cache.position + Vector2(20, 0))
	var inf3: Dictionary = f._units[inf3_id]
	inf3.basic_ammo["ammo_bullets"] = 800
	_step_theatre(f, 6.5)
	check(inf3.basic_ammo.ammo_bullets == 850 and Hauling.stored(b_cache, "ammo_bullets") == 0 and econ.stockpiles.ammo_bullets == 300,
		"Ammo Cache reload uses only local store (bullets=%d stock=%d)" % [inf3.basic_ammo.ammo_bullets, econ.stockpiles.ammo_bullets])

	# The mortar can refill from a specifically selected cache without using faction shells.
	var mortar_id := f.add_product("mortar_60",b_cache.position+Vector2(24,0))
	var mortar: Dictionary = f._units[mortar_id]
	mortar.basic_ammo.ammo_shells = 0
	b_cache.stores.ammo_shells = 8
	econ.stockpiles.ammo_shells = 20
	check(f.resupply_from_cache(mortar_id,b_cache),"An empty mortar can order a refill at a stocked Ammo Cache")
	_step_theatre(f,6.5)
	check(mortar.basic_ammo.ammo_shells == 8 and b_cache.stores.ammo_shells == 0 and econ.stockpiles.ammo_shells == 20,
		"The mortar reload takes local shells from the selected Ammo Cache")

	# vehicle_ammo_cache research: grants spare_reloads = 1 to existing & new vehicles, refills in the field.
	var brad_id := f.add_product("bradley", p + Vector2(0, 90))
	var brad: Dictionary = f._units[brad_id]
	check(int(brad.get("spare_reloads", 0)) == 0, "Bradley starts with 0 spare reloads before research")
	f.research.blue.completed["drone_defense"] = true
	f.research.blue.combat_score = 2000.0
	check(f.select_research("blue", "vehicle_ammo_cache") == "", "Select vehicle_ammo_cache research")
	_step_theatre(f, 121.0)
	check(f.research.blue.has("vehicle_ammo_cache") and int(brad.get("spare_reloads", 0)) == 1,
		"Researching vehicle_ammo_cache grants +1 spare reload to existing vehicles")
	brad.basic_ammo["ammo_rockets"] = 0
	check(f.low_ammo(brad) and f.out_of_ammo(brad) and f.ammo_summary(brad).contains("[OUT]"), "Low/out ammo helpers report empty Bradley")
	_step_theatre(f, 3.5)
	check(int(brad.get("spare_reloads", 0)) == 0 and brad.basic_ammo.ammo_rockets == brad.basic_ammo_max.ammo_rockets,
		"Vehicle field spare reload refills Bradley in 3s")

	# Auto-resupply: vehicle with 0 spare reloads routes to depot, reloads, and returns.
	var origin: Vector2 = b_vfac.position + Vector2(110, 0)
	var brad2_id := f.add_product("bradley", origin)
	var brad2: Dictionary = f._units[brad2_id]
	brad2["spare_reloads"] = 0
	brad2.basic_ammo["ammo_rockets"] = 0
	_step_theatre(f, 0.5)
	check(brad2.get("ammo_resupply_target", "") == id_veh, "Auto-resupply targets nearest operational depot")
	_step_theatre(f, 30.0)
	check(brad2.basic_ammo.ammo_rockets == brad2.basic_ammo_max.ammo_rockets and brad2.position.distance_to(origin) < 5.0,
		"Auto-resupply reloads at depot and returns to origin (ammo=%d dist=%.1f)" % [brad2.basic_ammo.ammo_rockets, brad2.position.distance_to(origin)])


func _test_ammo_cache_lifecycle() -> void:
	var f := Forces.new()
	f.theatre = true
	var prod := Production.new()
	var econ := Economy.new()
	econ.gold = 100.0
	var p := _open_spot()
	var inf_id := f.add_product("infantry", p)
	var inf: Dictionary = f._units[inf_id]
	check(f.can_build_ammo_cache(inf), "Ground infantry can build ammo cache")
	var cache_pos := p + Vector2(15, 0)
	var cache_id := f.start_ammo_cache(inf_id, cache_pos, prod, econ)
	check(cache_id != "" and is_equal_approx(econ.gold, 75.0) and cache_id in inf.get("build_queue", []),
		"start_ammo_cache places cache for 25g and queues builder")
	prod.step(30.5, [inf.position], econ)
	var cache: Dictionary = prod.buildings[cache_id]
	check(is_zero_approx(float(cache.build_remaining)), "Ammo Cache finishes construction in 30s")

	# Deposit ammo from infantry into nearby cache.
	check(f.deposit_ammo_to_cache(inf_id, 0.5) == "", "deposit_ammo_to_cache succeeds")
	check(inf.basic_ammo.ammo_bullets == 450 and Hauling.stored(cache, "ammo_bullets") == 450,
		"Half of infantry bullets deposited into cache")

	# Enemy captures uncontested cache, keeping its ammo.
	var red_id := f.add_enemy_product("infantry", cache.position + Vector2(5, 0))
	f._enemies[red_id]["disengage"] = true
	f._units.erase(inf_id) # Clear friendly unit so cache is uncontested.
	_step_theatre(f, 5.5)
	check(cache.get("side", "blue") == "red" and Hauling.stored(cache, "ammo_bullets") == 450 and f._enemies.has(cache_id),
		"Uncontested enemy captures Ammo Cache in 5s and preserves stores")

	# Secondary explosion when stocked cache is destroyed vs no blast when empty.
	var victim_id := f.add_product("infantry", cache.position + Vector2(2, 0))
	var victim: Dictionary = f._units[victim_id]
	var hp_before: float = victim.hp
	f._strike_damage(cache, 500.0, victim_id)
	check(bool(cache.get("exploded", false)) and victim.hp < hp_before,
		"Stocked Ammo Cache secondary explosion damages nearby unit (hp %.1f -> %.1f)" % [hp_before, victim.hp])

	var empty_id := prod.add_building("ammo_cache", p + Vector2(40, 0), true)
	var empty_cache: Dictionary = prod.buildings[empty_id]
	f._world_buildings[empty_id] = empty_cache
	var victim2_id := f.add_product("infantry", empty_cache.position + Vector2(2, 0))
	var victim2: Dictionary = f._units[victim2_id]
	var hp2_before: float = victim2.hp
	f._strike_damage(empty_cache, 500.0, victim2_id)
	check(bool(empty_cache.get("exploded", false)) and is_equal_approx(victim2.hp, hp2_before),
		"Empty Ammo Cache causes no secondary explosion damage")

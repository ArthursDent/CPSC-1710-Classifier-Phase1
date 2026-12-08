extends SceneTree

# Aircraft weapons, slice 2 (planning/air-units.md): Apache chain gun + 8 Hellfire (ground only), F-18 bombs + cannon (ground and air),
# S300/Anti-Air Battery hit every aircraft, SA-7 helicopters only, ground weapons cannot hit aircraft, right-click targeting through the world.
const World = preload("res://shared/world.gd")
const Forces = preload("res://campaign/forces.gd")
const AntiAir = preload("res://campaign/anti_air.gd")
const Balance = preload("res://campaign/balance.gd")
const Save = preload("res://world/world_save.gd")
var failures := 0
var game

class TargetProbe:
	extends "res://campaign/forces.gd"
	var queries := 0
	func _aircraft_target(unit: Dictionary, weapon: Dictionary) -> Dictionary:
		queries += 1
		return super._aircraft_target(unit,weapon)

func check(ok: bool, message: String) -> void:
	if not ok:
		failures += 1
		printerr(message)

func _initialize() -> void:
	call_deferred("_run")

func step(f: Forces, seconds: float) -> void:
	for i in roundi(seconds*60):
		f.step(1.0/60)

func fresh() -> Forces:
	var f := Forces.new()
	f.theatre = true
	return f

func airborne(f: Forces, product: String, at: Vector2) -> Dictionary:
	var id := f.add_product(product,at)
	var unit: Dictionary = f._units[id]
	unit.landed = false
	return unit

# A red formation with its guns silenced so only our fire matters.
func enemy(f: Forces, product: String, at: Vector2, hp := -1.0) -> Dictionary:
	var id := f.add_enemy_product(product,at)
	var e: Dictionary = f._enemies[id]
	e["damage_scale"] = 0.0
	e["unarmed"] = true
	if hp > 0.0:
		e.hp = hp
		e.max_hp = hp
	f._update_observations()
	return e

# A red ISR UAV flown by a red Drone Infantry squad, so the drone rules (operator link, return) stay satisfied.
func enemy_uav(f: Forces, at: Vector2, hp: float) -> Dictionary:
	var squad_id := f.add_enemy_product("drone_infantry",at+Vector2(0,60))
	var squad: Dictionary = f._enemies[squad_id]
	var uav := {"id":"EUAV","kind":"large_drone","position":at,"hp":hp,"max_hp":hp,"drone_role":"isr","drone_size":"small","destination":null,"route":PackedVector2Array(),
		"speed":1.0,"armor":0.0,"watch_direction":Vector2.LEFT,"reload":0.0,"drones":{},"sight":10.0,"members":1,"operator":squad_id,"mode":"out","time_left":9999.0,"mission_range":9999.0,"unarmed":true}
	f._enemies["EUAV"] = uav
	squad.drones["isr"] = "EUAV"
	f._update_observations()
	return uav

var row := 150.0 # An open (non-woods, non-hill) strip so riflemen stay visible to aircraft.

func P(x: float, dy := 0.0) -> Vector2:
	return Vector2(x,row+dy)

func find_open_row() -> float:
	for y in range(60,520,4):
		var ok := true
		for x in range(290,440,8):
			for dy in range(0,45,8):
				if World.terrain_at(Vector2(x,y+dy)) != "Open":
					ok = false
					break
			if not ok: break
		if ok: return float(y)
	return -1.0

func weapon_readiness() -> void:
	for red: bool in [false,true]:
		for product: String in ["apache","f18"]:
			var f := TargetProbe.new()
			f.theatre = true
			var id: String = f.add_enemy_product(product,P(300)) if red else f.add_product(product,P(300))
			var unit: Dictionary = f._enemies[id] if red else f._units[id]
			unit.landed = false
			unit.weapons = unit.weapons.filter(func(w): return w.kind != "gun")
			check(unit.weapons.size() == 1,"Aircraft has one expendable weapon")
			var weapon: Dictionary = unit.weapons[0]
			unit["focus"] = "destroyed"
			unit.weapon_cd[weapon.id] = 1.0
			f._aircraft_fire(unit,0.25)
			check(f.queries == 0 and unit.weapon_cd[weapon.id] == 0.75 and not unit.has("focus"),"Reloading weapon skips targeting but advances cooldown and retires destroyed focus")
			unit.ammo[weapon.ammo] = 0
			unit["focus"] = "destroyed"
			f._aircraft_fire(unit,1.0)
			check(f.queries == 0 and unit.weapon_cd[weapon.id] == 0.0 and not unit.has("focus"),"Empty weapon skips targeting after cooldown ends")
			unit.ammo[weapon.ammo] = 1
			f._aircraft_fire(unit,0.01)
			check(f.queries == 1,"Ready weapon resumes fresh target search")
		var f := TargetProbe.new()
		f.theatre = true
		var id: String = f.add_enemy_product("apache",P(300)) if red else f.add_product("apache",P(300))
		var unit: Dictionary = f._enemies[id] if red else f._units[id]
		unit.landed = false
		unit.weapons = unit.weapons.filter(func(w): return w.kind == "gun")
		var target_id: String = f.add_product("technical",P(302)) if red else f.add_enemy_product("technical",P(302))
		var target: Dictionary = f._units[target_id] if red else f._enemies[target_id]
		f._update_observations()
		unit.weapon_cd[unit.weapons[0].id] = 5.0
		var hp: float = target.hp
		f._aircraft_fire(unit,0.1)
		check(f.queries == 1 and target.hp < hp,"Gun still searches and applies continuous damage between tracer volleys")

func _run() -> void:
	row = find_open_row()
	check(row > 0.0,"An open strip exists for the fixtures")
	weapon_readiness()
	check(Balance.load_workbook(),"Workbook loads")
	var Data = Forces.ProductionData
	check(Data.BUILDINGS.helo_factory.cost == 450.0 and Data.BUILDINGS.air_factory.seconds == 60.0 and Data.PRODUCTS.apache.sheet.attack == 10.0 and Data.PRODUCTS.f18.sheet.attack == 150.0 and Data.PRODUCTS.chinook.cost == 225.0,"Workbook rows supply the factories and aircraft")
	check(Data.PRODUCTS.apache.ammo.hellfire == 8 and Data.PRODUCTS.f18.ammo.bombs == 2 and Data.PRODUCTS.chinook.capacity == 24 and Data.PRODUCTS.apc.capacity == 12 and Data.PRODUCTS.apache.fuel_scale == 5.0,"Workbook rows supply ammo, capacity and Fuel multipliers")
	Data.SETTINGS.f18_bomb_ammo = 4.0 # Live tuning: new aircraft pick up changed settings.
	Data.SETTINGS.apache_hellfire_damage = 80.0
	Data.SETTINGS.chinook_capacity = 36.0
	Data.apply_aircraft_settings()
	var tuned := fresh()
	var tuned_jet: Dictionary = tuned._units[tuned.add_product("f18",Vector2(300,150))]
	var tuned_apache: Dictionary = tuned._units[tuned.add_product("apache",Vector2(300,170))]
	check(tuned_jet.ammo.bombs == 4 and is_equal_approx(tuned_apache.weapons[1].attack,80.0) and Data.PRODUCTS.chinook.capacity == 36,"Changed settings reach newly built aircraft")
	check(Balance.load_workbook() and Data.PRODUCTS.f18.ammo.bombs == 2 and Data.PRODUCTS.chinook.capacity == 24,"Reloading the workbook (F6) restores the sheet values")

	# Apache: chain gun and Hellfire ranges, ground only.
	var f := fresh()
	var apache := airborne(f,"apache",P(300,0))
	var gun_range: float = apache.weapons[0].range
	var missile_range: float = apache.weapons[1].range
	check(is_equal_approx(gun_range,75.0) and is_equal_approx(missile_range,125.0),"Apache ranges 600/1000 sheet units at half scale: %s %s" % [gun_range,missile_range])
	var tank := enemy(f,"bmp2",P(300+100,0))
	step(f,0.5)
	check(apache.ammo.hellfire == 7 and tank.hp < tank.max_hp,"Hellfire reaches 100 units; the chain gun does not: %d left, tank %.1f/%.1f" % [apache.ammo.hellfire,tank.hp,tank.max_hp])
	var one_shot: float = tank.max_hp-tank.hp
	check(absf(one_shot-50.0*(1.0-0.25*0.5)) < 0.01,"A Hellfire does 50 x armor-piercing factor (%.2f)" % one_shot)
	step(f,3.0)
	check(apache.ammo.hellfire == 7,"The missile reloads at 0.25/s, not before 4s")
	step(f,1.5)
	check(apache.ammo.hellfire == 6,"Second missile after the 4s reload")
	apache.ammo.hellfire = 0
	var before: float = tank.hp
	step(f,8.0)
	check(is_equal_approx(tank.hp,before),"No missiles and out of gun range: no damage")
	# Closer: the chain gun fires, Hellfire does not (no ammo).
	apache.position = P(300+60,0)
	f._update_observations()
	step(f,4.0)
	var gun_damage: float = before-tank.hp
	var expected_gun := 10.0*1.25*0.6*4.0*(1.0-0.25*1.0)*0.5 # off-target half effect against armored vehicles
	check(gun_damage > 0.0 and absf(gun_damage-expected_gun) < 1.0,"Chain gun does 12.5 x 60%% x target-type x armor per second: %.2f vs %.2f" % [gun_damage,expected_gun])
	check(apache.ammo.hellfire == 0,"Empty Apache fires no Hellfire")
	# Infantry: gun full effect, no missile spent.
	var grunt := enemy(f,"infantry",P(300+60,20))
	f._enemies.erase(tank.id) # Only the infantry remain.
	apache.ammo.hellfire = 8
	var hp0: float = grunt.hp
	step(f,4.0)
	check(grunt.hp < hp0 and apache.ammo.hellfire == 8,"Gun hits infantry and no missile is wasted on them")
	check(absf((hp0-grunt.hp)-10.0*1.25*0.6*4.0) < 1.5,"Gun is fully effective on infantry: %.2f" % (hp0-grunt.hp))

	# Apache cannot engage aircraft; ground weapons cannot hit aircraft.
	f = fresh()
	apache = airborne(f,"apache",P(300,0))
	var uav := enemy_uav(f,P(300+30,0),10.0)
	step(f,3.0)
	check(is_equal_approx(uav.hp,10.0),"The Apache does not shoot UAVs or aircraft")
	check(f.submit_attack(apache.id,"EUAV") != "","Attack order against an aircraft is refused for an Apache")
	# Hostile riflemen, technicals and tanks beside the aircraft cannot hurt it.
	f = fresh()
	apache = airborne(f,"apache",P(300,0))
	var jet := airborne(f,"f18",P(300,20))
	var chinook := airborne(f,"chinook",P(300,40))
	apache.landed = true # Parked armed aircraft hold fire, so the hostile ground units survive to shoot at them.
	jet.landed = true
	for i in 4:
		var product: String = ["infantry","technical","bmp2","abrams"][i]
		var id := f.add_enemy_product(product,P(305,10+i*4))
		check(id != "","Enemy %s spawned" % product)
	f._update_observations()
	step(f,15.0)
	check(is_equal_approx(apache.hp,apache.max_hp) and is_equal_approx(jet.hp,jet.max_hp) and is_equal_approx(chinook.hp,chinook.max_hp),"Ground weapons cannot hit aircraft")
	check(f.submit_attack(chinook.id,f._enemies.keys()[0]) == "%s has no weapon" % chinook.id,"The Chinook has no weapon")

	# F-18: two 150-damage bombs with a 50 m blast, cannon vs air and ground.
	f = fresh()
	jet = airborne(f,"f18",P(300,0))
	check(jet.ammo.bombs == 2 and is_equal_approx(jet.weapons[0].range,125.0) and is_equal_approx(jet.weapons[1].range,75.0),"F-18 loads 2 bombs; ranges 1000/600 half scale")
	var centre := P(300+110,0)
	var a := enemy(f,"infantry",centre,1000.0)
	var b := enemy(f,"infantry",centre+Vector2(3,0),1000.0)
	var far := enemy(f,"infantry",centre+Vector2(40,0),1000.0)
	step(f,0.1)
	check(jet.ammo.bombs == 1,"First bomb dropped")
	var blast: float = jet.weapons[0].blast
	check(is_equal_approx(blast,50.0/World.METRES_PER_UNIT),"Blast radius is 50 m in map units")
	var dealt_a: float = 1000.0-a.hp
	var dealt_b: float = 1000.0-b.hp
	check(dealt_a > 100.0 and dealt_b > 100.0 and dealt_a <= 150.0 and is_equal_approx(far.hp,1000.0),"Bomb hurts both nearby formations (%.1f, %.1f) and spares the distant one" % [dealt_a,dealt_b])
	step(f,2.0)
	check(jet.ammo.bombs == 0,"Bombs drop at 0.5/s")
	step(f,20.0)
	check(jet.ammo.bombs == 0,"Both bombs used")
	var hp_after: float = a.hp
	step(f,3.0)
	check(a.hp <= hp_after,"No bombs left: cannon continues without ammo limits")
	# Cannon vs UAV and an enemy helicopter.
	f = fresh()
	jet = airborne(f,"f18",P(300,0))
	var target_uav := enemy_uav(f,P(300+40,0),30.0)
	check(f._visible.has("EUAV"),"Enemy UAV observed by the F-18")
	step(f,6.0)
	check(not f._enemies.has("EUAV"),"The F-18 cannon shoots down a UAV (bombs go to its ground operators)")
	f = fresh()
	jet = airborne(f,"f18",P(300,0))
	var hostile_helo := airborne(f,"apache",P(300+50,0))
	f._units.erase(hostile_helo.id)
	f._enemies[hostile_helo.id] = hostile_helo
	f._update_observations()
	step(f,40.0) # Twice the former kill window for doubled aircraft HP; cannon damage is unchanged.
	check(not f._enemies.has(hostile_helo.id) and jet.ammo.bombs == 2,"The F-18 cannon can destroy an enemy helicopter, bombs untouched")

	# Anti-air: S300 and Anti-Air Battery hit every aircraft; the SA-7 only helicopters.
	var air_results := {}
	for variant in ["chinook","apache","f18"]:
		f = fresh()
		var s300 := f.add_product("s300",P(300,0))
		var s300_target := airborne(f,variant,P(300+30,0))
		f._units.erase(s300_target.id)
		f._enemies[s300_target.id] = s300_target
		f._update_observations()
		AntiAir.step(0.1,f)
		check(not f._enemies.has(s300_target.id),"First S300 volley (500 x 4 launchers) destroys a fresh %s" % variant)
		AntiAir.step(4.0,f)
		if f._enemies.has(s300_target.id): AntiAir.step(4.0,f)
		air_results["s300_"+variant] = not f._enemies.has(s300_target.id)
		# SA-7 alone.
		f = fresh()
		var rifle := f.add_product("infantry",P(300,20))
		f.equip_sa7(rifle)
		var sa7_target := airborne(f,variant,P(300+30,20))
		f._units.erase(sa7_target.id)
		f._enemies[sa7_target.id] = sa7_target
		f._update_observations()
		AntiAir.step(0.1,f)
		if variant != "f18":
			check(sa7_target.hp == sa7_target.max_hp-150.0,"One SA-7 hit still does 150 damage; doubled-health helicopter survives")
		AntiAir.step(5.0,f) # Second shot after the unchanged reload kills a full-health helicopter.
		air_results["sa7_"+variant] = not f._enemies.has(sa7_target.id)
	check(air_results.s300_chinook and air_results.s300_apache and air_results.s300_f18,"S300 shoots down all three aircraft: %s" % air_results)
	check(air_results.sa7_chinook and air_results.sa7_apache and not air_results.sa7_f18,"SA-7 shoots down helicopters but not the F-18: %s" % air_results)
	check(f.submit_attack(f._units.keys()[0],"nothing") != "" ,"Attack orders still validate targets")

	# Normal world: select the Apache, right-click an enemy: TARGET tag, order accepted, fire when in range, save/load keeps ammo.
	game = load(ProjectSettings.get_setting("application/run/main_scene")).instantiate()
	root.add_child(game)
	current_scene = game
	game.set_physics_process(false)
	await process_frame
	var wf: Forces = game.forces
	wf._enemies.clear()
	for id: String in wf._units.keys():
		wf._units.erase(id)
	var wa := airborne(wf,"apache",P(300,100))
	var foe := enemy(wf,"bmp2",P(300+90,100))
	game.focus = World.to_metres(P(345,100))
	game.altitude = 300.0
	game._update_camera()
	game._sync_units(0.0)
	game.select_unit(wa.id)
	var click := InputEventMouseButton.new()
	click.button_index = MOUSE_BUTTON_RIGHT
	click.position = game.screen_position(foe.position)
	for pressed in [true,false]:
		click.pressed = pressed
		root.push_input(click,true)
	check(wa.get("focus","") == foe.id,"Right-click targets the observed tank")
	check(game.target_marks.has(foe.id),"The TARGET tag shows over the Apache's target")
	game.set_fog(false)
	for i in 600:
		game._physics_process(1.0/60)
	check(wa.ammo.hellfire < 8 and foe.hp < foe.max_hp,"The Apache fires its Hellfire at the chosen target through world ticks")
	game._refresh()
	check(game.status.text.contains("/8 Hellfire"),"Status shows remaining Hellfire: %s" % game.status.text)
	var saved := Save.snapshot(game)
	var ammo_now: int = wa.ammo.hellfire
	wa.ammo.hellfire = 8
	check(Save.restore(game,saved) == "" and game.forces._units[wa.id].ammo.hellfire == ammo_now and game.forces._units[wa.id].weapons.size() == 2,"Save/load keeps ammo and the weapon list")
	game.free()
	if failures == 0: print("PASS: Apache gun + Hellfire, F-18 bombs/cannon, ground-only helicopter, S300/SA-7 aircraft targeting, ground weapons cannot hit aircraft, right-click targeting and save/load")
	quit(1 if failures else 0)

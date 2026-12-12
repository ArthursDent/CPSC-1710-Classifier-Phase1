extends SceneTree

const Forces = preload("res://campaign/forces.gd")
const Data = preload("res://campaign/production_data.gd")
const Balance = preload("res://campaign/balance.gd")
const Save = preload("res://world/world_save.gd")
const World = preload("res://shared/world.gd")
var failures := 0
var game

func check(ok: bool, label: String) -> void:
	if not ok:
		failures += 1
		printerr("FAIL: "+label)

func _initialize() -> void:
	call_deferred("run")

func travel(f: Forces, unit: Dictionary, scale: float, at: Vector2, seconds := 0.02) -> float:
	Data.SETTINGS.vehicle_move_scale = scale
	var probe := unit.duplicate(true)
	probe.position = at
	probe.destination = at+Vector2(50,0)
	probe.route = PackedVector2Array([probe.destination])
	f._advance(probe,seconds)
	return at.distance_to(probe.position)

func rules(use_workbook := false) -> void:
	if use_workbook: check(Balance.load_workbook(),"Rules load the real workbook")
	else: Data.reset()
	var f := Forces.new()
	f.theatre = true
	var terrain_points := {}
	for x in range(30,900,5):
		for y in range(30,500,5):
			var at := Vector2(x,y)
			var terrain := f._terrain(at)
			if terrain in ["Open","Road","Woods"] and not terrain_points.has(terrain):
				terrain_points[terrain] = at
	check(terrain_points.size() == 3,"Rules fixture covers open ground, roads and woods")
	for product: String in Data.PRODUCTS:
		var spec: Dictionary = Data.PRODUCTS[product]
		if spec.get("pending",false): continue
		var ratios := []
		for red: bool in [false,true]:
			var id := f.add_enemy_product(product,Vector2(300,262)) if red else f.add_product(product,Vector2(300,262))
			check(id != "","Product exists: "+product)
			if id == "": continue
			var unit: Dictionary = (f._enemies if red else f._units)[id]
			# Explicit product expectations, independent of the movement classification helper.
			var vehicle := product in ["technical","anti_armor","engineer_technical","cargo_truck","bmp2","apc","bradley","abrams","bulldozer","breacher","miner","ew_vehicle","s300","artillery_105","artillery_155","uas_team_medium","uas_team_large","chinook","apache","little_bird","c130","f18","mobile_radar","mortar_120"] # mortar_120 spawns its carrier pickup.
			for terrain: String in terrain_points:
				var old := travel(f,unit,1.0,terrain_points[terrain])
				var now := travel(f,unit,0.8,terrain_points[terrain])
				check(old > 0.0,"Moves on "+terrain+": "+product)
				check(absf(now-old*(0.8 if vehicle else 1.0)) < 0.00005,"20%% vehicle slowdown / unchanged infantry on %s: %s red=%s workbook=%s" % [terrain,product,red,use_workbook])
				ratios.append(now/old if old > 0.0 else 0.0)
			(f._enemies if red else f._units).erase(id)
		check(ratios.slice(0,3) == ratios.slice(3,6),"Faction parity: "+product)
	# UAVs retain their own pace, including launched drones rather than just a bare simulation kind.
	var at: Vector2 = terrain_points.Open
	for red: bool in [false,true]:
		for role: String in ["isr","fpv"]:
			var operator := f.add_enemy_product("drone_infantry",at) if red else f.add_product("drone_infantry",at)
			var drone := f.launch_drone(operator,role)
			check(drone != "","UAV launches for pace check")
			if drone != "":
				var unit: Dictionary = (f._enemies if red else f._units)[drone]
				check(is_equal_approx(travel(f,unit,1.0,at),travel(f,unit,0.8,at)),"UAV speed unchanged: %s red=%s" % [role,red])
	for red: bool in [false,true]:
		if red: f.add_enemy_truck("PACE-TRUCK",at,25)
		else: f.add_neutral_truck("PACE-TRUCK",at,25)
		var truck: Dictionary = (f._enemies if red else f._neutrals)["PACE-TRUCK"]
		check(is_equal_approx(travel(f,truck,0.8,at),travel(f,truck,1.0,at)*0.8),"Trade trucks slow once, either faction")
		(f._enemies if red else f._neutrals).erase("PACE-TRUCK")
	# Encounter fixtures are not the merged theatre and retain their existing tuning.
	f.theatre = false
	var raw := f._unit("RAW","technical",at)
	check(is_equal_approx(travel(f,raw,1.0,at),travel(f,raw,0.8,at)),"Encounter speed unchanged")
	Data.reset()

func world() -> void:
	game = load(ProjectSettings.get_setting("application/run/main_scene")).instantiate()
	root.add_child(game)
	current_scene = game
	game.set_physics_process(false)
	game.set_process(false)
	await process_frame
	var f: Forces = game.forces
	f._units.clear()
	f._enemies.clear()
	f._neutrals.clear()
	game.production_view.production.buildings.clear()
	f.set_world_buildings({})
	var at := Vector2(300,262)
	check(f._terrain(at) == "Open","World measurement starts on open ground")
	var id := f.add_product("technical",at)
	game.select_unit(id)
	check(game.order_to_point(at+Vector2(40,0)),"Normal world move order accepted")
	var before := Save.snapshot(game)
	Data.SETTINGS.vehicle_move_scale = 1.0
	game._physics_process(0.1)
	var old: float = f._units[id].position.distance_to(at)
	check(Save.restore(game,before) == "","World movement fixture restores")
	Data.SETTINGS.vehicle_move_scale = 0.8
	game._physics_process(0.1)
	var moved: float = f._units[id].position.distance_to(at)
	check(old > 0.0 and absf(moved-old*0.8) < 0.00005,"Normal world physics applies exactly one 20% slowdown (float32 position tolerance)")
	var mid := Save.snapshot(game)
	game._physics_process(0.1)
	var expected: Vector2 = f._units[id].position
	check(Save.restore(game,mid) == "","Mid-move save restores")
	game._physics_process(0.1)
	check(f._units[id].position.is_equal_approx(expected),"Save/load resumes at the same slowed pace")
	mid.version = 50
	check(Save.restore(game,mid) != "","Old development save is rejected")
	# A mixed group caps effective speeds before the shared pace multiplier, not raw vehicle speeds.
	var infantry := f.add_product("infantry",at)
	game.selected_id = id
	game.selected_group.assign([id,infantry])
	game.set_formation_speed(true)
	check(game.order_to_point(at+Vector2(50,0)),"Formation-speed move uses normal world command")
	var expected_cap: float = minf(float(f._units[id].speed)*0.8,float(f._units[infantry].speed))
	check(is_equal_approx(f._units[id].speed_cap,expected_cap),"Mixed group cap uses slowed vehicle speed")
	check(is_equal_approx(travel(f,f._units[id],0.8,at),travel(f,f._units[infantry],0.8,at)),"Infantry and vehicle share formation pace without double slowdown")
	var grouped := Save.snapshot(game)
	check(Save.restore(game,grouped) == "" and is_equal_approx(f._units[id].speed_cap,expected_cap),"Formation cap survives save/load")
	game.set_formation_speed(false)
	game.order_to_point(at+Vector2(50,0))
	check(not f._units[id].has("speed_cap"),"Full speed removes group cap")
	# Exercise the actual F6 entry point on an existing moving unit.
	Data.SETTINGS.vehicle_move_scale = 0.25
	var key := InputEventKey.new()
	key.keycode = KEY_F6
	key.pressed = true
	game._unhandled_input(key)
	check(Balance.loaded and is_equal_approx(Data.SETTINGS.vehicle_move_scale,0.8),"F6 reads vehicle scale from the real workbook")
	check(Balance.setting_rows.get("vehicle_move_scale","") == "Global Settings!A40","Workbook row is mapped")
	var reloaded_scale: float = Data.SETTINGS.vehicle_move_scale
	var reloaded_distance := travel(f,f._units[id],reloaded_scale,at)
	var reference_distance := travel(f,f._units[id],1.0,at)
	check(absf(reloaded_distance-reference_distance*0.8) < 0.00005,"Existing unit uses the reloaded scale (setting=%s, travel=%s, reference=%s)" % [reloaded_scale,reloaded_distance,reference_distance])
	Data.SETTINGS.vehicle_move_scale = 0.8
	var measured := f.add_product("technical",at)
	var distance := travel(f,f._units[measured],0.8,at,1.0)
	print("Technical open-ground pace: %.3f map units/s, %.3f m/s; 120 s drive = %.1f m" % [distance,distance*World.METRES_PER_UNIT,distance*World.METRES_PER_UNIT*120.0])
	game.free()
	current_scene = null
	Data.reset()
	await process_frame

func run() -> void:
	rules()
	rules(true)
	await world()
	if failures == 0: print("PASS: vehicle/aircraft pace, terrain, faction parity, unchanged infantry/UAVs, world commands, formation speed, F6 and save/load")
	quit(0 if failures == 0 else 1)

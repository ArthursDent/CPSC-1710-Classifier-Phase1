extends SceneTree

const Forces = preload("res://campaign/forces.gd")
const Data = preload("res://campaign/production_data.gd")
const Balance = preload("res://campaign/balance.gd")
const Fuel = preload("res://campaign/fuel.gd")
const Production = preload("res://campaign/production.gd")
const Economy = preload("res://campaign/economy.gd")
const Save = preload("res://world/world_save.gd")
const RATES = {"bmp2":1.5,"apc":1.5,"bradley":1.5,"abrams":2.0,"chinook":6.0,"apache":8.0,"f18":15.0,"little_bird":3.0,"c130":10.0}
var failures := 0
var game

func check(ok: bool, message: String) -> void:
	if not ok:
		failures += 1
		printerr("FAIL: "+message)

func _initialize() -> void:
	call_deferred("run")

func rules(workbook: bool) -> void:
	if workbook: check(Balance.load_workbook(),"Live workbook loads")
	else: Data.reset()
	for product: String in Data.PRODUCTS:
		if Data.PRODUCTS[product].get("pending",false): continue
		for red: bool in [false,true]:
			var f := Forces.new()
			f.theatre = true
			var at := Vector2(300,262)
			var id := f.add_enemy_product(product,at) if red else f.add_product(product,at)
			var unit: Dictionary = (f._enemies if red else f._units)[id]
			var rate := float(RATES.get(product,1.0))
			if workbook and product == "chinook": rate = 3.0
			if workbook and product == "apache": rate = 5.0
			check(is_equal_approx(unit.fuel_scale,rate),"Stored multiplier %s red=%s workbook=%s" % [product,red,workbook])
			var aircraft: bool = unit.get("aircraft",false)
			var burns: bool = aircraft or unit.kind in f.FUEL_KINDS
			if aircraft: unit.landed = false
			f._assign_route(unit,at+Vector2(100,0))
			f.step(0.1)
			var used: float = f.red_vehicle_fuel_seconds if red else f.vehicle_fuel_seconds
			check(unit.position.distance_to(at)>0.0,"Moving fixture "+product)
			check(is_equal_approx(used,rate*0.1 if burns else 0.0),"Moving fuel %s red=%s: %s" % [product,red,used])
			var bank := Fuel.new()
			var economy := Economy.new()
			economy.stockpiles.fuel = 100
			bank.step(0.1,Production.new(),economy,used)
			check(is_equal_approx(bank.burned_debt,used/60.0),"Fractional charge "+product)
			unit.destination = null
			unit.route = PackedVector2Array()
			f.vehicle_fuel_seconds = 0.0
			f.red_vehicle_fuel_seconds = 0.0
			f.step(0.1)
			used = f.red_vehicle_fuel_seconds if red else f.vehicle_fuel_seconds
			check(is_equal_approx(used,rate*0.01 if burns else 0.0),"Idle fuel %s red=%s: %s" % [product,red,used])
			if aircraft:
				unit.landed = true
				f.vehicle_fuel_seconds = 0.0
				f.red_vehicle_fuel_seconds = 0.0
				f.step(0.1)
				check(is_zero_approx(f.red_vehicle_fuel_seconds+f.vehicle_fuel_seconds),"Landed aircraft uses zero Fuel: "+product)
			# Empty tanks retain half ground speed and immobilize aircraft.
			if product in ["apc","apache"]:
				unit.position = at
				if aircraft: unit.landed = false
				f._assign_route(unit,at+Vector2(100,0))
				f.step(0.1)
				var full: float = unit.position.distance_to(at)
				unit.position = at
				f._assign_route(unit,at+Vector2(100,0))
				f.fuel_empty = true
				f.red_fuel_empty = true
				f.step(0.1)
				check(is_equal_approx(unit.position.distance_to(at),0.0 if aircraft else full*0.5),"Empty fuel movement %s red=%s" % [product,red])

# A loading Miner runs its machinery: the full rate, not idle (playtest 2026-12-14: miners looked fuel-free).
func miner_loading() -> void:
	for red: bool in [false,true]:
		var f := Forces.new()
		f.theatre = true
		var id := f.add_enemy_product("miner",Vector2(300,262)) if red else f.add_product("miner",Vector2(300,262))
		var miner: Dictionary = (f._enemies if red else f._units)[id]
		miner["mining"] = {"state":"loading","load":0.0,"goal":Vector2.ZERO}
		f.step(0.1)
		var used: float = f.red_vehicle_fuel_seconds if red else f.vehicle_fuel_seconds
		check(is_equal_approx(used,0.1*miner.fuel_scale),"Loading Miner burns the moving rate red=%s: %s" % [red,used])
		miner.mining.state = "idle"
		f.vehicle_fuel_seconds = 0.0
		f.red_vehicle_fuel_seconds = 0.0
		f.step(0.1)
		used = f.red_vehicle_fuel_seconds if red else f.vehicle_fuel_seconds
		check(is_equal_approx(used,0.01*miner.fuel_scale),"Idle Miner burns the idle rate red=%s: %s" % [red,used])

func world() -> void:
	game = load(ProjectSettings.get_setting("application/run/main_scene")).instantiate()
	root.add_child(game)
	current_scene = game
	game.set_physics_process(false)
	game.set_process(false)
	await process_frame
	game.start_commander_test({"name":"rush","focus":"infantry"},false)
	var f: Forces = game.forces
	f._units.clear()
	f._enemies.clear()
	f._neutrals.clear()
	for production in [game.production_view.production,game.commander.red_production]:
		for id in production.buildings.keys():
			if production.buildings[id].kind != "construction_center": production.buildings.erase(id)
	for building: Dictionary in game.commander.red_production.buildings.values():
		f.add_enemy_structure(building)
	game.commander._last_decision_tick = 1000000
	game.commander._pending_events.clear()
	game.economy.stockpiles.fuel = 1
	game.commander.red_economy.stockpiles.fuel = 1
	game.fuel.burned_debt = 0.999
	game.commander.red_fuel.burned_debt = 0.999
	f.vehicle_fuel_seconds = 0.0
	f.red_vehicle_fuel_seconds = 0.0
	var blue := f.add_product("apc",Vector2(300,262))
	var red := f.add_enemy_product("apc",Vector2(650,262))
	game.select_unit(blue)
	check(game.order_to_point(Vector2(350,262)),"Normal world move order")
	f._assign_route(f._enemies[red],Vector2(700,262))
	game._physics_process(0.1)
	check(game.economy.stockpiles.fuel == 0 and game.fuel.fuel_burned == 1,"Blue stockpile spends the weighted fuel")
	game._physics_process(0.1)
	check(game.commander.red_economy.stockpiles.fuel == 0 and game.commander.red_fuel.fuel_burned == 1,"Live red commander spends its weighted fuel: stock=%s debt=%s pending=%s result=%s" % [game.commander.red_economy.stockpiles.fuel,game.commander.red_fuel.burned_debt,f.red_vehicle_fuel_seconds,game.commander.result])
	check(f.fuel_empty and f.red_fuel_empty,"Both fleets become empty normally")
	var mid := Save.snapshot(game)
	game._physics_process(0.1)
	var expected := Save.snapshot(game)
	check(Save.restore(game,mid) == "","Fuel save restores")
	game._physics_process(0.1)
	check(Save.snapshot(game) == expected,"Both fuel banks, fractional debt and pending red consumption replay exactly")
	mid.version = 54
	check(Save.restore(game,mid) != "","Old development save rejected")
	Data.SETTINGS.ground_apc_fuel = 2.75
	Data.apply_ground_fuel_settings()
	var customized := f.add_product("apc",Vector2(300,270))
	var key := InputEventKey.new()
	key.keycode = KEY_F6
	key.pressed = true
	game._unhandled_input(key)
	check(is_equal_approx(Data.PRODUCTS.apc.fuel_scale,1.5),"F6 reloads ground fuel setting")
	check(Balance.setting_rows.get("ground_apc_fuel","") == "Vehicle Information Sheet!A66","Ground fuel setting maps to workbook")
	check(is_equal_approx(f._units[customized].fuel_scale,2.75),"Existing units retain baked consumption after F6")
	var fresh := f.add_product("apc",Vector2(300,280))
	check(is_equal_approx(f._units[fresh].fuel_scale,1.5),"New recruitment uses reloaded fuel setting")
	var factory: String = game.production_view.production.add_building("vehicle_factory",Vector2(250,330),true)
	game.select_unit("")
	game.production_view.select(factory)
	game.production_view.refresh()
	check(game.production_view.product_buttons.apc.tooltip_text.contains("1.50/min moving") and game.production_view.product_buttons.apc.tooltip_text.contains("0.15/min idle"),"Recruitment tooltip shows actual fuel rates")
	game.free()
	current_scene = null
	await process_frame

func run() -> void:
	rules(false)
	rules(true)
	miner_loading()
	await world()
	Data.reset()
	if failures == 0: print("PASS: fuel multipliers, all products and both factions, moving/idle/landed use, empty speed, live stockpiles, tooltips, F6 and save replay")
	quit(0 if failures == 0 else 1)

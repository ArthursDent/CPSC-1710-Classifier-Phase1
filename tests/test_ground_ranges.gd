extends SceneTree

const Forces = preload("res://campaign/forces.gd")
const Data = preload("res://campaign/production_data.gd")
const Balance = preload("res://campaign/balance.gd")
const Training = preload("res://campaign/training.gd")
const Save = preload("res://world/world_save.gd")
const World = preload("res://shared/world.gd")
const Match = preload("res://campaign/commander/match.gd")
const Scripted = preload("res://campaign/commander/scripted_commander.gd")
const Diplomacy = preload("res://campaign/diplomacy.gd")
const Orders = preload("res://campaign/commander/orders.gd")
const AFFECTED := ["infantry","sniper_team","engineer","technical","anti_armor","engineer_technical","bmp2","apc","bradley","abrams"]
const AT := Vector2(350,60)
var failures := 0
var game

func check(ok: bool, label: String) -> void:
	if not ok:
		failures += 1
		printerr("FAIL: "+label)

func _initialize() -> void:
	call_deferred("run")

func spawn(f: Forces, product: String, red: bool, at := AT) -> Dictionary:
	var id := f.add_enemy_product(product,at) if red else f.add_product(product,at)
	return (f._enemies if red else f._units).get(id,{})

func rules(workbook: bool) -> void:
	if workbook: check(Balance.load_workbook(),"Live workbook loads")
	else: Data.reset()
	var f := Forces.new()
	f.theatre = true
	for product: String in Data.PRODUCTS:
		if Data.PRODUCTS[product].get("pending",false): continue
		for red: bool in [false,true]:
			Data.SETTINGS.ground_weapon_range_scale = 1.0
			var old := spawn(f,product,red).duplicate(true)
			Data.SETTINGS.ground_weapon_range_scale = 0.6
			var now := spawn(f,product,red)
			var expected := 0.6 if product in AFFECTED else 1.0
			check(is_equal_approx(now.fire_range,old.fire_range*expected),"Primary/control range scaled exactly once: %s red=%s workbook=%s" % [product,red,workbook])
			check(now.sight == old.sight,"Sight preserved: "+product)
			check(now.dps == old.dps if now.has("dps") else not old.has("dps"),"Damage rate preserved: "+product)
			if now.has("secondary"):
				check(is_equal_approx(now.secondary.range,old.secondary.range*expected),"Secondary range scaled exactly once: "+product)
				check(now.secondary.dps == old.secondary.dps,"Secondary damage unchanged: "+product)
			if now.has("weapons"):
				check(now.weapons == old.weapons,"Aircraft weapon ranges and damage preserved: "+product)
			f._units.clear()
			f._enemies.clear()
	# Javelin keeps its independent weapon, with the range cut applied before or after training once.
	for train_first: bool in [false,true]:
		var infantry := spawn(f,"infantry",false)
		if train_first: Training.apply(infantry,0.2)
		check(f.equip_javelin(infantry.id),"Javelin equips")
		if not train_first: Training.apply(infantry,0.2)
		var expected := float(Data.JAVELIN_UPGRADE.range)/4.0*float(Data.SETTINGS.range_scale)*0.6*1.2
		check(is_equal_approx(infantry.secondary.range,expected),"Training and Javelin apply range cut once in either order")
		check(is_equal_approx(infantry.secondary.dps,24.0),"Range scaling preserves the current Javelin damage balance")
		infantry.cover = "Bunker"
		var bonus := Forces.BUNKER_RANGE_SHEET/4.0*float(Data.SETTINGS.range_scale)*0.6
		check(is_equal_approx(f.bunker_range_bonus(infantry),bonus),"Bunker extension takes the same range cut")
		f._units.clear()
	# Anti-air uses the shared observation scale only, including SA-7 on an affected rifle squad.
	var aa := spawn(f,"infantry",false)
	check(f.equip_sa7(aa.id),"SA-7 equips")
	check(is_equal_approx(float(f.AntiAir.sheet(aa).range)/4.0*f.range_scale(),75.0),"SA-7 air range unchanged")
	var raw := f._unit("RAW","rifle",AT)
	check(is_equal_approx(f.direct_reach(raw),30.0),"Unspecified blue rifles use the reduced fallback reach")
	f.theatre = false
	check(is_equal_approx(spawn(f,"infantry",false).fire_range,float(Data.PRODUCTS.infantry.sheet.range)/4.0),"Encounter range unchanged")
	Data.reset()

func clear_world() -> void:
	var f: Forces = game.forces
	f._units.clear()
	f._enemies.clear()
	f._neutrals.clear()
	f.rounds.clear()
	f.shots.clear()
	f.field.structures.clear()
	game.production_view.production.buildings.clear()
	f.set_world_buildings({})

func held_shift() -> void:
	var key := InputEventKey.new()
	key.keycode = KEY_SHIFT
	key.physical_keycode = KEY_SHIFT
	key.pressed = true
	root.push_input(key,true)

func world_combat(red: bool) -> void:
	clear_world()
	var f: Forces = game.forces
	var own := spawn(f,"infantry",red)
	var other := spawn(f,"infantry",not red,AT+Vector2(40,0))
	other.unarmed = true
	own.watch_direction = Vector2.RIGHT
	f._update_observations()
	check(f.red_sees(other) if red else f._visible.has(other.id),"Target is visible between old and new weapon limits")
	if red:
		check(f._assign_route(own,AT),"Red hold route accepted")
		own["focus"] = other.id
	else:
		game.select_unit(own.id)
		check(f.submit_attack(own.id,other.id) == "","Normal attack order accepted on an observed out-of-range target")
	game._physics_process(1.0/60.0)
	check(own.get("volleys",0) == 0 and f.rounds.is_empty(),"No fire at 40 map units: old reach 50, new reach 30; red=%s" % red)
	other.position = AT+Vector2(25,0)
	f._update_observations()
	game._physics_process(1.0/60.0)
	check(own.get("volleys",0) == 1 and f.rounds.size() == 12,"Actual world combat fires inside the new range; red=%s" % red)
	if not red:
		held_shift()
		var specs: Dictionary = game.range_rings.collect()
		check(game.ranges_held and is_equal_approx(specs[own.id+":ground"].radius,30.0),"Normal Shift input displays the reduced ground reach")
		var vertices: PackedVector3Array = game.range_rings.nodes[own.id+":ground"].ring.mesh.surface_get_arrays(0)[Mesh.ARRAY_VERTEX]
		var radius := (Vector2(vertices[0].x,vertices[0].z).length()+Vector2(vertices[1].x,vertices[1].z).length())/2.0
		check(absf(radius-125.0) < 0.01,"Range geometry converts the 30-map-unit radius to 125 metres once")
		own.reload = 0.0
		f.rounds.clear()
		check(f.submit_suppress(own.id,AT+Vector2(40,0)).begins_with("Out of range"),"Suppression rejects the old-only range")
		check(f.submit_suppress(own.id,AT+Vector2(30,0)) == "","Suppression accepts the exact new boundary")
		own.erase("suppress_at")
	var state := Save.snapshot(game)
	game._physics_process(0.1)
	var expected := Save.snapshot(game)
	check(Save.restore(game,state) == "","Mid-combat save restores")
	game._physics_process(0.1)
	check(Save.snapshot(game) == expected,"Save/load replays reduced-range combat identically")
	state.version = 51
	check(Save.restore(game,state) != "","Previous development saves rejected")

func legacy_garrison() -> void:
	clear_world()
	var f: Forces = game.forces
	var blue := spawn(f,"infantry",false,AT+Vector2(29,0))
	blue.unarmed = true
	check(f.add_garrison("GUARD",AT,1000),"Legacy garrison added")
	var guard: Dictionary = f._enemies.GUARD
	guard.watch_direction = Vector2.RIGHT
	game._physics_process(1.0/60.0)
	check(guard.get("volleys",0) == 0,"Legacy garrison does not fire past its new 28.5 reach")
	blue.position = AT+Vector2(28,0)
	game._physics_process(1.0/60.0)
	check(guard.get("volleys",0) == 1,"Legacy garrison fires within its reduced reach")

func secondary_world(red: bool) -> void:
	clear_world()
	var f: Forces = game.forces
	# The default Bradley sheet models its weapon as one primary. Exercise the supported
	# secondary-sheet path with a temporary balance fixture, without adding a game weapon.
	var prior: Dictionary = Data.PRODUCTS.bradley.sheet.duplicate(true)
	Data.PRODUCTS.bradley.sheet["secondary"] = {"range":float(prior.range)*1.5,"attack":40.0,"shots_per_second":0.25,"targets":"Armored vehicles"}
	Data.PRODUCTS.bradley.sheet.observation = float(prior.range)*2.0
	var own := spawn(f,"bradley",red)
	Data.PRODUCTS.bradley.sheet = prior
	var reach: float = own.secondary.range
	check(reach > own.fire_range,"Configured Bradley fixture has a longer-ranged secondary weapon")
	var other := spawn(f,"infantry",not red,AT+Vector2(reach+1.0,0))
	check(not other.is_empty(),"Secondary fixture target spawns on the selected terrain")
	if other.is_empty(): return
	other.unarmed = true
	own.watch_direction = Vector2.RIGHT
	f._update_observations()
	check(f.red_sees(other) if red else f._visible.has(other.id),"Secondary out-of-range fixture is currently observed")
	game._physics_process(1.0/60.0)
	check(own.get("volleys",0) == 0,"No Bradley fire beyond the reduced secondary range")
	other.position = AT+Vector2((own.fire_range+reach)/2.0,0)
	f._update_observations()
	game._physics_process(1.0/60.0)
	check(own.get("volleys",0) == 1,"Bradley fires its secondary between the new primary and secondary limits, red=%s" % red)
	if not red:
		game.select_unit(own.id)
		held_shift()
		check(is_equal_approx(game.range_rings.collect()[own.id+":ground"].radius,reach),"Range overlay uses the reduced secondary limit")

func commander_reporting() -> void:
	var m := Match.new({"scenario":"economy","seed":1,"provider":Scripted.new({"name":"waves"}),"record":false})
	m.blue_diplomacy = Diplomacy.new()
	for side: String in ["blue","red"]:
		var orders = m.orders if side == "red" else Orders.new()
		orders.faction = side
		var seen: Dictionary = m.observation(side,null,orders)
		var units: Array = seen.own.units.filter(func(u): return u.product == "infantry")
		check(not units.is_empty(),"Commander sees its infantry: "+side)
		for unit: Dictionary in units:
			check(is_equal_approx(unit.fire_range,30.0),"Commander reports reduced infantry range in map units: "+side)

func run() -> void:
	rules(false)
	rules(true)
	game = load(ProjectSettings.get_setting("application/run/main_scene")).instantiate()
	root.add_child(game)
	current_scene = game
	game.set_physics_process(false)
	game.set_process(false)
	await process_frame
	for red: bool in [false,true]: world_combat(red)
	for red: bool in [false,true]: secondary_world(red)
	legacy_garrison()
	clear_world()
	# F6 reads the new setting; existing baked weapon stats are retained, as for other production stats.
	Data.SETTINGS.ground_weapon_range_scale = 0.2
	var key := InputEventKey.new()
	key.keycode = KEY_F6
	key.pressed = true
	game._unhandled_input(key)
	check(is_equal_approx(Data.SETTINGS.ground_weapon_range_scale,0.6) and Balance.setting_rows.get("ground_weapon_range_scale","") == "Global Settings!A41","F6 reads the new workbook setting")
	check(is_equal_approx(spawn(game.forces,"infantry",false).fire_range,30.0),"Recruitment after F6 uses the range cut")
	game.free()
	current_scene = null
	Data.reset()
	commander_reporting()
	await process_frame
	if failures == 0: print("PASS: ground range rebalance, secondaries/Javelin/training/bunkers, exclusions, both factions' world combat, Shift rings, suppression, garrisons, commander reports, F6 and save/load")
	quit(0 if failures == 0 else 1)

extends SceneTree

const Forces = preload("res://campaign/forces.gd")
const Data = preload("res://campaign/production_data.gd")
const Balance = preload("res://campaign/balance.gd")
const Save = preload("res://world/world_save.gd")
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
			Data.SETTINGS.ground_weapon_damage_scale = 1.0
			var old := spawn(f,product,red).duplicate(true)
			Data.SETTINGS.ground_weapon_damage_scale = 0.8
			var now := spawn(f,product,red)
			if now.has("dps"):
				check(is_equal_approx(now.dps,old.dps*(0.8 if product in AFFECTED else 1.0)),"Ground primary damage cut once / excluded damage preserved: %s red=%s workbook=%s" % [product,red,workbook])
			if now.has("secondary"):
				check(is_equal_approx(now.secondary.dps,old.secondary.dps*(0.8 if product in AFFECTED else 1.0)),"Secondary damage cut once: "+product)
			if now.has("artillery"): check(now.artillery == old.artillery,"Artillery salvo/damage unchanged: "+product)
			if now.has("weapons"): check(now.weapons == old.weapons,"Aircraft weapons unchanged: "+product)
			if now.has("drone_attack"): check(now.drone_attack == old.drone_attack,"UAS strike damage unchanged: "+product)
			for field: String in ["hp","max_hp","members","fire_range","sight","armor","armor_pen","accuracy","suppress_weight"]:
				check(now.get(field) == old.get(field),"Non-damage stat preserved: %s %s" % [product,field])
			f._units.clear()
			f._enemies.clear()
	var infantry := spawn(f,"infantry",false)
	check(f.equip_javelin(infantry.id) and is_equal_approx(infantry.secondary.dps,24.0),"Javelin damage is 80% of its prior 30 DPS")
	f._units.clear()
	# Optional ground secondaries are supported even when a default product has only one weapon.
	var prior: Dictionary = Data.PRODUCTS.abrams.sheet.duplicate(true)
	Data.PRODUCTS.abrams.sheet["secondary"] = {"attack":30.0,"shots_per_second":2.0,"range":600.0,"targets":"Infantry"}
	var tank := spawn(f,"abrams",false)
	check(is_equal_approx(tank.secondary.dps,4.0*30.0*2.0*0.8),"Configured secondary damage is scaled exactly once")
	Data.PRODUCTS.abrams.sheet = prior
	# Encounter damage tuning remains independent of the merged theatre rebalance.
	f.theatre = false
	check(is_equal_approx(spawn(f,"infantry",false).dps,60.0),"Encounter unit damage unchanged")
	Data.reset()

func clear_world() -> void:
	var f: Forces = game.forces
	f._units.clear()
	f._enemies.clear()
	f._neutrals.clear()
	f.rounds.clear()
	f.shots.clear()
	f.field.structures.clear()
	f._next_number = 100
	f.combat_clock = 0.0
	f.combat_rng.seed = 12345
	game.production_view.production.buildings.clear()
	f.set_world_buildings({})

func compare_rounds(old: Array, now: Array, label: String) -> void:
	check(not old.is_empty() and old.size() == now.size(),label+": same nonempty volley size")
	if old.size() != now.size(): return
	for i in old.size():
		check(is_equal_approx(now[i].per_hit,old[i].per_hit*0.8) and is_equal_approx(now[i].damage,old[i].damage*0.8),label+": exact 20% damage cut")
		check(now[i].remaining == old[i].remaining and now[i].suppress == old[i].suppress,label+": flight time and suppression unchanged")

func world_pair(red: bool, mode: String) -> void:
	var reference: Array = []
	for scale: float in [1.0,0.8]:
		clear_world()
		var f: Forces = game.forces
		Data.SETTINGS.ground_weapon_damage_scale = scale
		var own: Dictionary
		if mode.begins_with("legacy"):
			if red:
				f.add_garrison("GUARD",AT,300.0)
				own = f._enemies.GUARD
			else: own = f._units[f.add_unit("rifle",AT)]
		else: own = spawn(f,"infantry",red)
		var target := spawn(f,"infantry",not red,AT+Vector2(20,0))
		target.unarmed = true
		target.hp = 10000.0
		target.max_hp = 10000.0
		own.watch_direction = Vector2.RIGHT
		if mode == "javelin":
			check(not red and f.equip_javelin(own.id),"World Javelin equips")
			target.armor = 0.5
		own["training"] = 0.2
		own["suppression"] = 10.0
		f._update_observations()
		if mode in ["suppress","legacy_suppress"]: check(f.submit_suppress(own.id,target.position) == "","Normal suppression order accepted")
		elif red: own["focus"] = target.id
		else: check(f.submit_attack(own.id,target.id) == "","Normal attack order accepted")
		game._physics_process(1.0/60.0)
		if scale == 1.0: reference = f.rounds.duplicate(true)
		else:
			compare_rounds(reference,f.rounds,"%s red=%s" % [mode,red])
			var due := 0.0
			for round: Dictionary in f.rounds: due += float(round.damage)
			var state := Save.snapshot(game)
			game._physics_process(0.25)
			check(absf(target.hp-(10000.0-due)) < 0.001,"Impact applies the stored reduced damage once")
			var expected := Save.snapshot(game)
			check(Save.restore(game,state) == "","In-flight reduced-damage save restores")
			game._physics_process(0.25)
			check(Save.snapshot(game) == expected,"Save/load replays reduced damage without compounding")
			state.version = 53
			check(Save.restore(game,state) != "","Old development save rejected")

func drone_strikes() -> void:
	var f := Forces.new()
	f.theatre = true
	for red: bool in [false,true]:
		for size: String in ["small","medium","large"]:
			var old_damage := 0.0
			for scale: float in [1.0,0.8]:
				f._units.clear()
				f._enemies.clear()
				Data.SETTINGS.ground_weapon_damage_scale = scale
				var product := "drone_infantry" if size == "small" else "uas_team_"+size
				var operator := spawn(f,product,red)
				var target := spawn(f,"infantry",not red,AT+Vector2(10,0))
				target.hp = 10000.0
				target.max_hp = 10000.0
				var id := f.launch_drone(operator.id,"fpv",size)
				check(id != "","Attack UAV launches")
				if id == "": continue
				f._strike((f._enemies if red else f._units)[id],target)
				var dealt: float = 10000.0-target.hp
				if scale == 1.0: old_damage = dealt
				else: check(old_damage > 0.0 and is_equal_approx(old_damage,dealt),"Actual UAV strike damage preserved: %s red=%s" % [size,red])
	Data.reset()

# A formation killed earlier in a combat pass (e.g. by another squad's grenade) is still in that pass's
# roster snapshot; it must not throw a grenade or fire.
func dead_hold_fire() -> void:
	for red: bool in [false,true]:
		var f := Forces.new()
		f.theatre = true
		var dead := spawn(f,"infantry",red)
		spawn(f,"infantry",not red,AT+Vector2(2,0)) # Inside grenade reach.
		dead["grenades_ammo"] = 12
		dead.hp = 0.0
		f.step(0.1)
		check(int(dead.grenades_ammo) == 12 and not f.rounds.any(func(r): return r.shooter == dead.id),"Dead formation neither throws nor fires: red=%s" % red)

func run() -> void:
	rules(false)
	rules(true)
	drone_strikes()
	dead_hold_fire()
	game = load(ProjectSettings.get_setting("application/run/main_scene")).instantiate()
	root.add_child(game)
	current_scene = game
	game.set_physics_process(false)
	game.set_process(false)
	await process_frame
	for red: bool in [false,true]:
		world_pair(red,"aimed")
		world_pair(red,"legacy")
	world_pair(false,"suppress")
	world_pair(false,"legacy_suppress")
	world_pair(false,"javelin")
	Data.SETTINGS.ground_weapon_damage_scale = 0.5
	var key := InputEventKey.new()
	key.keycode = KEY_F6
	key.pressed = true
	game._unhandled_input(key)
	check(is_equal_approx(Data.SETTINGS.ground_weapon_damage_scale,0.8) and Balance.setting_rows.get("ground_weapon_damage_scale","") == "Global Settings!A42","F6 reads the new damage setting")
	clear_world()
	check(is_equal_approx(spawn(game.forces,"infantry",false).dps,48.0),"Normal recruitment after F6 uses 48 rather than 60 DPS")
	game.free()
	current_scene = null
	Data.reset()
	await process_frame
	if failures == 0: print("PASS: 20% ground primary/secondary/Javelin/legacy/suppression damage cut; exclusions, dice/flight/suppression parity, actual world impacts, F6 and save/load")
	quit(0 if failures == 0 else 1)

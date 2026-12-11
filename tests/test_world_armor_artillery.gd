extends SceneTree

# Armored vehicles and artillery from the 2026-11-13 sheets: armor classes with
# penetration, the Abrams' second weapon, artillery that fires HE by itself at
# observed enemies when stationary, manual smoke missions, and the world controls.
const Forces = preload("res://campaign/forces.gd")
const Data = preload("res://campaign/production_data.gd")
const Production = preload("res://campaign/production.gd")
const World = preload("res://shared/world.gd")
const VOLLEY_TICKS := 48 # 0.8 s at 60 Hz
const P := Vector2(300,600) # Open ground in the south-west of the central district.
var failures := 0
var game

func check(ok: bool, message: String) -> void:
	if not ok:
		failures += 1
		printerr(message)

func _initialize() -> void:
	call_deferred("_run")

# Expected damage of the projectiles in flight at `id` (accuracy model, campaign/combat.gd):
# every round at a building hits; other rounds count at the shooter's base accuracy,
# which a Level 1 company at a stationary target in the open delivers on average.
func volley_at(f, id: String) -> float:
	var total := 0.0
	for r: Dictionary in f.rounds:
		if r.target == id:
			var shooter: Dictionary = f._units.get(r.shooter,f._enemies.get(r.shooter,{}))
			total += r.per_hit*(1.0 if f._world_buildings.has(id) else Forces.Combat.accuracy(shooter))
	return total

# Shells fly before landing; arrive every in-flight shell now and resolve it through the normal step.
func land(f) -> void:
	for flying: Dictionary in f.rounds:
		if flying.has("shell"): flying.remaining = 0.0
	f.step(1.0/60)

func ticks(f: Forces, n: int) -> void:
	for i in n:
		f.step(1.0/60)

func theatre() -> Forces:
	var f := Forces.new()
	f.theatre = true
	return f

func open_point(f: Forces, near: Vector2) -> Vector2:
	for r in range(0,200,4):
		for a in 16:
			var at := near+Vector2.RIGHT.rotated(a*TAU/16)*r
			if World.passable(at,"technical") and World.passable(at,"rifle"):
				return at
	return Vector2.INF

func _rules() -> void:
	var sheet := {"bmp2":[200.0,40.0,250.0,"light armor",800,50],"bradley":[225.0,40.0,300.0,"medium armor",800,50],
		"abrams":[350.0,40.0,500.0,"heavy armor",1000,50],"artillery_105":[100.0,30.0,200.0,"unarmored",800,0],"artillery_155":[150.0,45.0,300.0,"unarmored",1000,20]}
	for product: String in sheet:
		var spec: Dictionary = Data.PRODUCTS[product]
		var row: Array = sheet[product]
		check(spec.cost == row[0] and spec.seconds == row[1] and spec.health == row[2] and spec.members == 4 and spec.sheet.armor == row[3] and spec.sheet.range == row[4] and spec.sheet.armor_pen == row[5] and spec.building == ("artillery_factory" if product.begins_with("artillery") else "vehicle_factory"),"%s matches its sheet" % product)
	check(is_equal_approx(Forces.armor_factor(0.75,0.5),0.625) and is_equal_approx(Forces.armor_factor(0.25,0.0),0.75) and is_equal_approx(Forces.armor_factor(0.0,0.5),1.0),"Armor blocks its share; penetration ignores that share of the armor")

	# Target types: full effect on listed types, half on others, then armor.
	check(Forces.parse_targets("Infantry, unarmored") == ["infantry","unarmored"] and Forces.parse_targets("Armored vehicles") == ["armored"] and Forces.parse_targets("All types") == ["all"] and Forces.parse_targets("Infantry, soft") == ["infantry","unarmored"],"Sheet target lists parse into classes")

	# Enemy rifles (Infantry, unarmored; no penetration) against each vehicle: one garrison
	# volley of 48. Armored vehicles are off-target (x0.5) and then armored.
	var at := open_point(theatre(),P)
	var structures := Production.new()
	var building_id := structures.add_building("barracks",at+Vector2(150,0),true)
	var building_forces := theatre()
	building_forces.add_enemy_structure(structures.buildings[building_id])
	var building_gun := building_forces.add_product("artillery_105",at)
	building_forces._units[building_gun].gun_deployment = 1.0
	building_forces._units[building_gun].artillery["dispersion_m"] = Vector2.ZERO # Isolate building damage.
	building_forces.add_product("drone_infantry",at+Vector2(120,20)) # A real observer sees the enemy building.
	check(building_forces.submit_attack(building_gun,building_id) == "","Artillery accepts a building target")
	ticks(building_forces,1)
	land(building_forces)
	check(is_equal_approx(structures.buildings[building_id].hp,400.0),
		"Artillery splash damages an unarmored building at full effect")

	for case: Array in [["abrams",250.0,0.5*0.25],["bradley",150.0,0.5*0.5],["bmp2",125.0,0.5*0.75],["technical",100.0,1.0]]:
		var f := theatre()
		f.add_garrison("G",at+Vector2(21,0),10000.0)
		var id := f.add_product(case[0],at)
		f._units[id].watch_direction = Vector2.RIGHT # Front-on: no flank bonus.
		ticks(f,1)
		check(is_equal_approx(volley_at(f,id),Forces.ENEMY_DAMAGE*0.8*0.8*case[2]),"%s takes %.1f%% of a rebalanced rifle volley: %.2f" % [case[0],case[2]*100,volley_at(f,id)])

	# Friendly fire on an armored target (a friendly Abrams standing in for armored enemies):
	# an infantry squad does 50% x 25% = 12.5%; an Anti-Armor Technical (armored targets, 50% AP)
	# does 100% x 62.5%; against infantry it does only 50%.
	var abrams := {"kind":"armored_car","armor":0.75}
	var squad := {"kind":"rifle"}
	check(is_equal_approx(Forces.type_factor(["infantry","unarmored"],abrams)*Forces.armor_factor(0.75,0.0),0.125),"Infantry against a tank: 50% off-target, then heavy armor")
	check(is_equal_approx(Forces.type_factor(["armored"],abrams)*Forces.armor_factor(0.75,0.5),0.625) and Forces.type_factor(["armored"],squad) == 0.5,"Anti-armor: full effect on armor, half on infantry")
	check(Forces.type_factor(["all"],abrams) == 1.0 and Forces.type_factor([],abrams) == 1.0,"All types, and units without sheet data, are never off-target")
	var af := theatre()
	var aa := af.add_product("anti_armor",at)
	af.add_garrison("G",at+Vector2(40,0),10000.0)
	af._units[aa].sight = 400.0
	ticks(af,1)
	check(is_equal_approx(volley_at(af,"G"),100.0*0.8*0.8*0.5),"Anti-Armor Technical does half damage to an infantry garrison: %.1f" % volley_at(af,"G"))

	# Rebalanced Abrams: main gun to 75 map units, machine gun to 45; both fire inside 45.
	for case: Array in [[60.0,200.0],[35.0,300.0]]:
		var f := theatre()
		var id := f.add_product("abrams",at)
		f.add_garrison("G",at+Vector2(case[0],0),10000.0)
		f._units[id].sight = 400.0
		ticks(f,1)
		check(is_equal_approx(volley_at(f,"G"),case[1]*0.8*0.8),"Abrams at %d units: base %d DPS, 20%% less damage, 0.8-second volley: %.1f" % [case[0],case[1],volley_at(f,"G")])

	# Artillery: auto HE only at observed enemies, only when stationary, never danger close.
	var f := theatre()
	var gun := f.add_product("artillery_105",at)
	f._units[gun].gun_deployment = 1.0
	var target := open_point(f,at+Vector2(150,0))
	f.add_garrison("G",target,1000.0)
	f.add_garrison("H",target+Vector2(4,0),1000.0)
	var battery: Dictionary = f._units[gun]
	battery.artillery["dispersion_m"] = Vector2.ZERO # Isolate blast falloff from dispersion.
	check(is_equal_approx(battery.fire_range,200.0) and is_equal_approx(battery.artillery.reload,1.0/0.15) and is_equal_approx(battery.artillery.salvo,200.0),"105 mm: 200 map unit range, 6.7 s reload, 4 x 50 salvo")
	ticks(f,60)
	check(f._enemies.G.hp == 1000.0 and battery.get("volleys",0) == 0,"No HE at an unobserved enemy")
	var spotter := f.add_product("infantry",open_point(f,target+Vector2(-60,0)))
	ticks(f,1)
	check(battery.get("volleys",0) == 1,"HE fires once the enemy is observed")
	land(f)
	check(is_equal_approx(f._enemies.G.hp,800.0),"Full salvo at the centre: %.1f" % f._enemies.G.hp)
	check(is_equal_approx(f._enemies.H.hp,1000.0-200.0*(1.0-0.6*4.0/6.0)),"Damage falls off across the 25 m blast: %.1f" % f._enemies.H.hp)
	check(f.shell_effects.any(func(e): return e.type == "HE" and e.position == target),"Burst recorded for presentation")
	ticks(f,roundi(12.0*60))
	check(battery.volleys == 1,"No second salvo before the new 13.3 s reload")
	ticks(f,120)
	check(battery.volleys == 2,"Second salvo after the reload")
	var dozer := f.add_product("bulldozer",f._units[spotter].position+Vector2(0,10))
	f._units[dozer].position = target+Vector2(3,0) # Friendly inside the blast radius.
	ticks(f,roundi(16.0*60))
	check(battery.volleys == 3,"Friendly troops do not block artillery fire")
	check(f._units[dozer].hp < f._units[dozer].max_hp,"Danger-close friendly takes blast damage")
	f._units.erase(dozer)
	f.submit_move(gun,at+Vector2(0,40))
	ticks(f,30)
	check(battery.destination != null and battery.volleys == 3,"A moving battery does not fire")

	# Smoke missions.
	f = theatre()
	gun = f.add_product("artillery_155",at)
	f._units[gun].gun_deployment = 1.0
	battery = f._units[gun]
	var rifle := f.add_product("infantry",at+Vector2(0,30))
	check(f.fire_smoke(rifle,at) == "Not an artillery battery","Only artillery fires smoke")
	check(f.fire_smoke(gun,at+Vector2(500,-1100)).begins_with("Out of range"),"Smoke beyond 250 map units is refused")
	var enemy_at := open_point(f,at+Vector2(180,0))
	f.add_garrison("G",enemy_at,500.0)
	f._units[rifle].position = open_point(f,enemy_at+Vector2(-60,0))
	f._update_observations()
	check(f.contacts().size() == 1,"Spotter sees the garrison before smoke")
	var cloud: Vector2 = (f._units[rifle].position+enemy_at)*0.5
	check(f.fire_smoke(gun,cloud) == "","Smoke mission accepted in range")
	check(f.contacts().is_empty(),"Smoke blocks the line of sight")
	check(f.fire_smoke(gun,cloud).begins_with("Reloading"),"Smoke shares the reload")
	ticks(f,roundi(8.2*60))
	check(not f.shell_effects.any(func(e): return e.type == "smoke") and f.contacts().size() == 1,"Smoke clears after 8 s and the garrison is seen again")
	f.submit_move(gun,at+Vector2(0,40))
	ticks(f,1)
	check(f.fire_smoke(gun,cloud) == "Battery must be stationary","Moving batteries cannot fire smoke")

func mouse(at: Vector2, button: MouseButton) -> void:
	for pressed in [true,false]:
		var event := InputEventMouseButton.new()
		event.position = at
		event.button_index = button
		event.pressed = pressed
		root.push_input(event,true)

func step(seconds: float) -> void:
	for i in roundi(seconds*60):
		game._physics_process(1.0/60)

func _world() -> void:
	game = load(ProjectSettings.get_setting("application/run/main_scene")).instantiate()
	root.add_child(game)
	current_scene = game
	game.set_physics_process(false)
	await process_frame
	var view = game.production_view
	view.production.add_building("vehicle_factory",Vector2(222,315),true) # Not in the start package (economy design 2026-11-14).
	view.sync(0.0)
	var factory: Dictionary = view.production.buildings.values().filter(func(b): return b.kind == "vehicle_factory")[0]
	factory["logistics_level"] = 3 # This combat/model fixture recruits every vehicle tier.
	game.economy.gold = 2000.0
	game.economy.add_stock("steel",10)
	view.select(factory.id)
	await process_frame
	await process_frame
	check(["bmp2","bradley","abrams","ew_vehicle"].all(func(p): return view.product_buttons.has(p) and view.product_buttons[p].icon != null and not view.product_buttons[p].disabled),"Vehicle Factory offers vehicles and EW with icons")
	var artillery_factory: String = view.production.add_building("artillery_factory",Vector2(260,315),true)
	view.select(artillery_factory)
	view.queue_product("artillery_105")
	view.select(factory.id)
	view.queue_product("abrams")
	await process_frame
	await process_frame
	check(Rect2(Vector2.ZERO,root.get_visible_rect().size).encloses(view.panel.get_global_rect()),"Seven-product panel with a queue stays inside the window: %s" % view.panel.get_global_rect())
	step(30.5)
	var guns: Array = game.forces.snapshot_for("blue").filter(func(u): return u.get("variant","") == "artillery_105")
	check(guns.size() == 1 and game.unit_nodes[guns[0].id].members.size() == 4,"105 mm battery deployed with four guns")
	var gun_id: String = guns[0].id
	check(game.forces.submit_gun_order(gun_id,"lay") == "","Recruited guns explicitly lay before smoke missions")
	step(game.forces.gun_duration("lay"))
	step(40.5)
	check(game.forces.snapshot_for("blue").any(func(u): return u.get("variant","") == "abrams"),"Abrams deployed after its 40 s")

	# Smoke through the HUD: select, press Fire smoke, right-click ground.
	game.selected_id = gun_id
	game._sync_units(0.0)
	check(game.smoke_button.visible,"Fire smoke appears for a selected battery")
	game.smoke_button.pressed.emit()
	check(game.targeting_smoke,"Fire smoke waits for a target")
	var key := InputEventKey.new()
	key.keycode = KEY_ESCAPE
	key.pressed = true
	game._unhandled_input(key)
	check(not game.targeting_smoke,"Esc cancels smoke targeting")
	var gun_at: Vector2 = game.forces._units[gun_id].position
	var aim: Vector2 = gun_at+Vector2(120,-60)
	game.focus = World.to_metres(gun_at+Vector2(60,-30))
	game.altitude = 700.0
	game._update_camera()
	game.smoke_button.pressed.emit()
	mouse(game.screen_position(aim),MOUSE_BUTTON_RIGHT)
	var clouds: Array = game.forces.shell_effects.filter(func(e): return e.type == "smoke")
	check(clouds.size() == 1 and clouds[0].position.distance_to(aim) < 1.0 and game.forces._units[gun_id].destination == null,"Right-click fires smoke instead of moving the battery")
	game._sync_units(0.0)
	check(game.projectiles._clouds.size() == 1 and game.projectiles._smoke.visible_instance_count >= 7,"Smoke cloud is drawn in the smoke batch")
	if "render" in OS.get_cmdline_user_args():
		game.fog_enabled = false
		game.fog.set_enabled(false)
		view.selected = ""
		game.focus = World.to_metres(gun_at+Vector2(60,-30))
		game.altitude = 420.0
		game._update_camera()
		game._sync_units(0.0)
		for i in 8:
			await process_frame
		await RenderingServer.frame_post_draw
		check(root.get_texture().get_image().save_png("res://planning/media/world-artillery.png") == OK,"Rendered world-artillery.png")
	# The cloud survives a save and load.
	check(game.save_game("user://test_artillery_save.dat") and game.load_game("user://test_artillery_save.dat"),"Save and load with a smoke cloud")
	check(game.forces.shell_effects.any(func(e): return e.type == "smoke"),"Smoke cloud restored from the save")
	DirAccess.remove_absolute(ProjectSettings.globalize_path("user://test_artillery_save.dat"))
	game.free()
	current_scene = null
	await process_frame

func _mortar_world() -> void:
	game = load(ProjectSettings.get_setting("application/run/main_scene")).instantiate()
	root.add_child(game)
	current_scene = game
	game.set_physics_process(false)
	await process_frame
	var view = game.production_view
	var barracks_id: String = view.production.add_building("barracks",Vector2(222,315),true)
	var barracks: Dictionary = view.production.buildings[barracks_id]
	game.economy.gold = 2000.0
	view.select(barracks.id)
	view.refresh()
	await process_frame
	check(view.product_buttons.has("mortar_60") and not view.product_buttons.mortar_60.disabled,"Level-one Barracks offers the 60 mm mortar in the world UI")
	var gold: float = game.economy.gold
	view.product_buttons.mortar_60.pressed.emit()
	check(barracks.queue.size() == 1 and barracks.queue[0].product == "mortar_60" and barracks.queue[0].personnel == 3 and barracks.queue[0].duration == 20.0 and game.economy.gold == gold-75.0,"Barracks button queues a 75-gold, three-person, 20-second mortar")
	check(view.product_buttons.mortar_81.disabled,"Level-one Barracks locks the 81 mm mortar")
	barracks.training_level = 2
	view.refresh()
	await process_frame
	gold = game.economy.gold
	view.product_buttons.mortar_81.pressed.emit()
	check(barracks.queue.size() == 2 and barracks.queue[1].product == "mortar_81" and barracks.queue[1].personnel == 6 and barracks.queue[1].duration == 30.0 and game.economy.gold == gold-125.0,"Level-two Barracks button queues a 125-gold, six-person, 30-second 81 mm mortar")
	barracks.queue[1].remaining = 0.1
	barracks.queue[0].remaining = 0.1 # Price and full duration checked above; exercise completion without 1,200 idle frames.
	step(0.2)
	var guns: Array = game.forces._units.values().filter(func(u): return u.get("variant","") == "mortar_60")
	check(guns.size() == 1,"Barracks queue deploys one 60 mm team through the normal world loop")
	if guns.is_empty():
		game.free()
		return
	step(0.2)
	var heavy: Array = game.forces._units.values().filter(func(u): return u.get("variant","") == "mortar_81")
	game._sync_units(0)
	check(heavy.size() == 1 and game.unit_nodes[heavy[0].id].members.size() == 6 and game.unit_nodes[heavy[0].id].has("mortar"),"Barracks deploys a six-crew 81 mm team drawn with its mortar")
	if "render" in OS.get_cmdline_user_args() and not heavy.is_empty():
		heavy[0].gun_deployment = 1.0
		game.set_fog(false)
		game.focus = World.to_metres(heavy[0].position)
		game.altitude = 80.0
		game._update_camera()
		game._sync_units(0)
		for i in 8: await process_frame
		await RenderingServer.frame_post_draw
		root.get_texture().get_image().save_png("res://outputs/mortar-81-20261206/world-mortar-81.png")
	if not heavy.is_empty(): game.forces._units.erase(heavy[0].id)
	await _mortar_120_world(view,barracks)
	var gun: Dictionary = guns[0]
	var id: String = gun.id
	game.selected_id = id
	view.selected = ""
	game._sync_units(0)
	check(game.unit_nodes[id].members.size() == 3 and game.unit_nodes[id].has("mortar"),"World draws three crew and one mortar")
	check(not game.unit_nodes[id].mortar.visible,"Packed mortar is not drawn deployed")
	check(game.forces.submit_gun_order(id,"lay") == "","Produced mortar accepts Lay Guns")
	step(4.0)
	var save = preload("res://world/world_save.gd")
	var state: Dictionary = save.snapshot(game)
	check(save.restore(game,state) == "","World restores a mortar halfway through deployment")
	gun = game.forces._units[id]
	check(is_equal_approx(gun.gun_deployment,0.5) and gun.gun_action == "lay","Mortar deployment progress survives save/load")
	step(4.0)
	check(game.forces.artillery_ready(gun),"Restored mortar finishes deployment")
	if "render" in OS.get_cmdline_user_args():
		game.set_fog(false)
		game.focus = World.to_metres(gun.position)
		game.altitude = 80.0
		game._update_camera()
		game._sync_units(0)
		for i in 8: await process_frame
		await RenderingServer.frame_post_draw
		root.get_texture().get_image().save_png("res://outputs/mortar-60-20261206/world-mortar-deployed.png")
	var aim: Vector2 = gun.position+Vector2(30,0)
	check(game.forces.submit_artillery_mission(id,aim,"HE",1) == "","World mortar accepts a bounded HE mission")
	step(1.0/60)
	check(gun.get("volleys",0) == 1 and game.forces.rounds.any(func(r): return r.has("shell")),"Normal world loop fires one mortar shell")
	step(1.2) # Short shot: the 1 s minimum flight; the burst lasts 0.55 s.
	check(game.forces.shell_effects.any(func(e): return e.type == "HE"),"The mortar shell lands and draws the impact")
	game._sync_units(0)
	if "render" in OS.get_cmdline_user_args():
		game.set_fog(false)
		game.focus = World.to_metres(gun.position+Vector2(10,0))
		game.altitude = 110.0
		game._update_camera()
		game._sync_units(0)
		for i in 8: await process_frame
		await RenderingServer.frame_post_draw
		root.get_texture().get_image().save_png("res://outputs/mortar-60-20261206/world-mortar.png")
	game.forces.submit_move(id,gun.position+Vector2(20,0))
	step(2.0)
	state = save.snapshot(game)
	check(save.restore(game,state) == "","World restores mortar packing and its travel order")
	gun = game.forces._units[id]
	check(gun.gun_action == "recover" and gun.destination != null,"Packing mortar retains its move destination")
	var at: Vector2 = gun.position
	step(3.2)
	check(gun.position != at and gun.gun_deployment == 0.0,"Loaded mortar completes packing then walks")
	game.free()
	current_scene = null
	await process_frame

func _mortar_120_world(view, barracks: Dictionary) -> void:
	check(view.product_buttons.mortar_120.disabled,"Level-two Barracks locks the 120 mm mortar")
	barracks.training_level = 3
	view.refresh()
	await process_frame
	var gold: float = game.economy.gold
	view.product_buttons.mortar_120.pressed.emit()
	var item: Dictionary = barracks.queue.back()
	check(item.product == "mortar_120" and item.personnel == 12 and item.duration == 50.0 and game.economy.gold == gold-300.0,"Level-three Barracks button queues a 300-gold, 12-person, 50-second 120 mm option")
	for queued: Dictionary in barracks.queue: queued.remaining = 0.05
	step(0.5)
	var trucks: Array = game.forces._units.values().filter(func(u): return u.get("variant","") == "mortar_technical")
	check(trucks.size() == 2 and trucks.all(func(t): return t.cargo.size() == 1 and t.cargo[0].members == 6),"The normal world loop deploys two mortar technicals, each carrying a team")
	if trucks.size() != 2: return
	game._sync_units(0)
	check(game.unit_nodes[trucks[0].id].members.size() == 1,"Each mortar technical is drawn as one pickup")
	var save = preload("res://world/world_save.gd")
	check(save.restore(game,save.snapshot(game)) == "","World restores loaded mortar technicals")
	var truck: Dictionary = game.forces._units[trucks[0].id]
	check(truck.cargo.size() == 1 and truck.capacity == 6,"Carried team and capacity survive save/load")
	var team_id: String = truck.cargo[0].id
	check(game.forces.unload(truck.id) == "" and game.forces.submit_gun_order(team_id,"lay") == "","Team unloads in the world and accepts Lay Guns")
	check(save.restore(game,save.snapshot(game)) == "","World restores an unloaded 120 mm team")
	truck = game.forces._units[trucks[0].id]
	check(truck.immobile and not game.forces.submit_move(truck.id,truck.position+Vector2(20,0)),"Carrier immobilisation survives save/load")
	step(8.2)
	var gun: Dictionary = game.forces._units[team_id]
	check(game.forces.artillery_ready(gun),"Unloaded team deploys through the world loop")
	game._sync_units(0)
	check(game.unit_nodes[team_id].members.size() == 6 and game.unit_nodes[team_id].has("mortar"),"World draws six crew and the 120 mm mortar")
	if "render" in OS.get_cmdline_user_args():
		game.set_fog(false)
		game.focus = World.to_metres(gun.position)
		game.altitude = 80.0
		game._update_camera()
		game._sync_units(0)
		for i in 8: await process_frame
		await RenderingServer.frame_post_draw
		root.get_texture().get_image().save_png("res://outputs/mortar-120-20261206/world-mortar-120.png")
	for t: Dictionary in game.forces._units.values().filter(func(u): return u.get("variant","") == "mortar_technical" or u.get("variant","") == "mortar_120"):
		game.forces._units.erase(t.id)

func _run() -> void:
	_rules()
	await _world()
	await _mortar_world()
	if failures == 0:
		print("PASS: armor classes and penetration, Abrams second weapon, auto HE on observed targets, danger close, smoke missions and world controls")
	quit(1 if failures else 0)

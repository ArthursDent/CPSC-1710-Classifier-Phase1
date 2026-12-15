extends SceneTree

const Forces = preload("res://campaign/forces.gd")
const Combat = preload("res://campaign/combat.gd")
const Data = preload("res://campaign/production_data.gd")
const World = preload("res://shared/world.gd")
const Save = preload("res://world/world_save.gd")
var failures := 0
var game
func check(ok: bool, label: String) -> void:
	if not ok:
		failures += 1
		printerr(label)
func _initialize() -> void:
	call_deferred("run")
func rules() -> void:
	var f := Forces.new()
	f.theatre = true
	var crest := World.to_theatre("central",Vector2(210,170))
	var below := World.to_theatre("central",Vector2(330,170))
	check(World.on_hill(crest) and not World.on_hill(below),"Hill test uses real high and low ground")
	var rifle: Dictionary = f._units[f.add_product("infantry",crest)]
	f.add_garrison("G",below,10000)
	var enemy: Dictionary = f._enemies.G
	check(f.cover_of(rifle) == "Hills" and is_equal_approx(f.terrain_accuracy(rifle,enemy),1.15),"Hill cover and downhill accuracy apply")
	check(f.terrain_accuracy(enemy,rifle) == 1.0,"Uphill shooter receives no downhill bonus")
	var hits := 0
	Forces.Combat.MAX_RANGE_ACCURACY = 1.0 # This measures the hill bonus; distance has test_distance_accuracy.
	for i in 400:
		f._fire(rifle,enemy,"blue",1.0)
		hits += f.shots.back().rounds.filter(func(r): return r.hit).size()
		f.rounds.clear()
		f.shots.clear()
	check(absf(float(hits)/4800.0-0.575) < 0.035,"Normal aimed volleys use downhill hit chance")
	rifle.dug_in = true
	check(f.cover_of(rifle) == "Dug in","Stronger dug-in cover replaces hill cover")
	var truck: Dictionary = f._units[f.add_product("technical",below+Vector2(0,20))]
	var armor: Dictionary = f._units[f.add_product("bradley",below+Vector2(0,40))]
	check(Combat.suppressible(truck) and not Combat.suppressible(armor),"Only unarmored ground vehicles join infantry suppression")
	for i in 4:
		Combat.add_event(truck,1.0,1.0)
		Combat.add_event(armor,1.0,1.0)
	Combat.step_suppression(truck,1.0,1.0)
	Combat.step_suppression(armor,1.0,1.0)
	check(truck.fire_events.size() == 4 and truck.fire_events[0][1] == 0.5 and truck.suppression == 10.0,"Unarmored vehicles receive half-weight suppression events")
	check(armor.get("suppression",0.0) == 0 and Combat.penalty(armor) == 0,"Armored vehicles resist suppression")
	truck.suppression = 50
	check(is_equal_approx(Combat.hit_chance(truck,false,0),Combat.accuracy(truck)*0.5),"Vehicle suppression reduces accuracy")
	f._assign_route(truck,truck.position+Vector2(40,0))
	var fresh_truck: Dictionary = truck.duplicate(true)
	fresh_truck.suppression = 0
	var start: Vector2 = truck.position
	f._advance(truck,0.1)
	f._advance(fresh_truck,0.1)
	# Subtracting nearby theatre coordinates loses precision on a single short step.
	var crawl: float = truck.position.distance_to(start)
	var expected: float = fresh_truck.position.distance_to(start)*Combat.PINNED_MOVE_SCALE
	check(Combat.is_pinned(truck) and crawl > 0.0 and absf(crawl-expected) < 0.001,
		"Pinned vehicle crawls at the configured scale: %.6f expected %.6f" % [crawl,expected])
	Combat.step_suppression(truck,10,1)
	check(is_equal_approx(truck.suppression,50.0-50.0/15.0),"Vehicle suppression recovers")
	var gun: Dictionary = f._units[f.add_product("artillery_105",below+Vector2(30,0))]
	check(is_equal_approx(f.artillery_reload(gun),gun.artillery.reload*2),"Artillery reload doubles in theatre")
	f._shell(gun,below,"smoke",10,8)
	check(is_equal_approx(gun.reload,gun.artillery.reload*2),"Smoke shares the new artillery reload")
	Combat.apply_settings({"hill_accuracy":1.3,"hill_cover":0.25,"moving_target_accuracy":0.6,"max_hit_chance":0.9,"near_miss_m":7,"miss_scatter_m":18,"suppression_window":8,"infantry_suppression_cap":40,"infantry_suppression_build":3,"infantry_suppression_recover":6})
	check(Combat.HILL_ACCURACY == 1.3 and Combat.COVER.Hills == 0.25 and Combat.NEAR_MISS_M == 7 and Combat.MISS_SCATTER_M == 18 and Combat.EFFECTIVE_WINDOW == 8,"Combat settings apply")
	check(Combat.profile(rifle).cap == 40 and Combat.profile(rifle).build == 3 and Combat.profile(rifle).recover == 6,"Infantry profile tuning scales existing experience profiles")
	Combat.apply_settings(Data.DEFAULT_SETTINGS)
func world() -> void:
	game = load(ProjectSettings.get_setting("application/run/main_scene")).instantiate()
	root.add_child(game)
	current_scene = game
	game.set_physics_process(false)
	await process_frame
	var f: Forces = game.forces
	f._enemies.clear()
	var at := Vector2(300,262)
	var truck: String = f.add_product("technical",at)
	var armored: String = f.add_product("bradley",at+Vector2(0,25))
	f.add_neutral_truck("SUPPLY",at+Vector2(0,40),100)
	# Real rounds arriving through world combat cause suppression, without random hit chance.
	for id: String in [truck,armored,"SUPPLY"]:
		for i in 4:
			f.rounds.append({"shooter":"enemy","target":id,"remaining":0.0,"damage":0.0,"suppress":1.0})
	game._physics_process(1.0)
	check(f._units[truck].suppression > 0 and f._units[armored].get("suppression",0.0) == 0,"World projectile arrival suppresses Technical but not Bradley")
	check(f._neutrals.SUPPLY.suppression > 0,"Unarmored supply convoys also receive suppression")
	f._units[truck].suppression = 30
	# Detailed labels are deferred at strategic zoom; check this close-view marker
	# with formation models visible, as the rendered fixture below does.
	game.altitude = 420
	game._update_camera()
	game._sync_units(0)
	check(game.unit_nodes[truck].suppression.visible and game.hover_text(f._units[truck]).contains("30%"),"Vehicle suppression appears in world marker and hover")
	var state := Save.snapshot(game)
	f._units[truck].suppression = 0
	check(Save.restore(game,state) == "" and f._units[truck].suppression == 30,"Vehicle suppression and events save/restore")
	var gun: String = f.add_product("artillery_105",at+Vector2(-40,0))
	f._units[gun].gun_deployment = 1.0
	var enemy_at := at+Vector2(100,0)
	f.add_garrison("G",enemy_at,10000)
	f._enemies.G.reload = 999
	var scout: String = f.add_product("drone_infantry",enemy_at-Vector2(30,0))
	check(scout != "","Spotter deployed")
	game._physics_process(0.1)
	check(f._units[gun].get("volleys",0) == 1 and f._units[gun].reload > 13,"World artillery uses half fire rate")
	for i in 480: game._physics_process(1.0/60)
	check(f._units[gun].volleys == 1,"No second artillery salvo at old reload time")
	for i in 360: game._physics_process(1.0/60)
	check(f._units[gun].volleys == 2,"Second salvo at doubled reload time")
	if "render" in OS.get_cmdline_user_args():
		f._units[truck].suppression = 30
		game.focus = World.to_metres(at)
		game.altitude = 200
		game._update_camera()
		game.select_unit(truck)
		game.set_fog(false)
		game._sync_units(0)
		for i in 8: await process_frame
		await RenderingServer.frame_post_draw
		root.get_texture().get_image().save_png("res://planning/media/world-combat-upgrades.png")
	game.free()
func run() -> void:
	rules()
	await world()
	if failures == 0: print("PASS: hills, unarmored vehicle suppression, artillery pacing, tuning, world HUD and save")
	quit(0 if failures == 0 else 1)

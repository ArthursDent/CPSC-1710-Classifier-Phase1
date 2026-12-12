extends SceneTree

const Forces = preload("res://campaign/forces.gd")
const Data = preload("res://campaign/production_data.gd")
const Balance = preload("res://campaign/balance.gd")
const Orders = preload("res://campaign/commander/orders.gd")
const Scripted = preload("res://campaign/commander/scripted_commander.gd")
const Defender = preload("res://campaign/commander/blue_defender.gd")
const Save = preload("res://world/world_save.gd")
const World = preload("res://shared/world.gd")
const P := Vector2(300,600)
var failures := 0
var game

func check(ok: bool, message: String) -> void:
	if not ok:
		failures += 1
		printerr(message)

func _initialize() -> void:
	call_deferred("run")

func advance(seconds: float) -> void:
	for i in roundi(seconds*60.0): game._physics_process(1.0/60.0)

func click(button: Button) -> void:
	for pressed in [true,false]:
		var event := InputEventMouseButton.new()
		event.position = button.get_global_rect().get_center()
		event.button_index = MOUSE_BUTTON_LEFT
		event.pressed = pressed
		root.push_input(event,true)

func image_state(name: String) -> void:
	if not "render" in OS.get_cmdline_user_args(): return
	game._sync_units(0.0)
	for i in 4: await process_frame
	await RenderingServer.frame_post_draw
	check(root.get_texture().get_image().save_png("res://planning/media/artillery-"+name+".png") == OK,"Saved stance image")

func run() -> void:
	check(Balance.load_workbook(),"Workbook loads")
	check(Data.SETTINGS.artillery_lay_seconds == 8.0 and Data.SETTINGS.artillery_recover_seconds == 5.0,"Workbook exposes 8 s Lay Guns / 5 s Recover Guns")
	# Shortened timing exercises boundaries through the normal simulation entry.
	Data.SETTINGS.artillery_lay_seconds = 0.8
	Data.SETTINGS.artillery_recover_seconds = 0.5
	for red in [false,true]:
		var f := Forces.new()
		f.theatre = true
		var id: String = f.add_enemy_product("artillery_105",P) if red else f.add_product("artillery_155",P)
		var roster: Dictionary = f._enemies if red else f._units
		var gun: Dictionary = roster[id]
		f.step(2.0)
		check(gun.gun_deployment == 0.0 and not f.artillery_ready(gun),"Stopping never deploys either faction")
		var orders := Orders.new()
		orders.faction = "red" if red else "blue"
		var observation := {"own":{"units":[{"id":id,"role":"artillery","kind":gun.kind}]}}
		check(orders.execute({"type":"lay_guns","units":[id]},observation,f,0.0).status == "accepted","Commander explicitly orders Lay Guns")
		f.step(0.4)
		check(is_equal_approx(gun.gun_deployment,0.5) and not f.artillery_ready(gun),"Half-laid guns cannot fire")
		f.submit_gun_order(id,"lay")
		f.step(0.4)
		check(f.artillery_ready(gun),"Repeated Lay Guns retains progress; full duration readies guns")
		check(f._assign_route(gun,P+Vector2(25,0)),"Commander route accepted")
		f.step(0.2)
		check(gun.position == P and gun.gun_action == "recover" and not f.artillery_ready(gun),"Move holds position while guns recover")
		check(f._assign_route(gun,P+Vector2(30,0)),"Retarget while packing")
		f.step(0.2)
		check(gun.position == P and is_equal_approx(gun.gun_deployment,0.2),"Retarget does not restart recovery")
		f.step(0.2)
		check(gun.position != P and gun.gun_deployment == 0.0,"Movement starts only after recovery")
		gun.position = gun.destination
		gun.destination = null
		gun.route = PackedVector2Array()
		f.step(2.0)
		check(gun.gun_deployment == 0.0,"Arrival stays packed")
		f.submit_gun_order(id,"lay")
		f.step(0.4)
		check(orders.execute({"type":"recover_guns","units":[id]},observation,f,1.0).status == "accepted","Commander can reverse partial deployment")
		f.step(0.25)
		check(gun.gun_deployment == 0.0 and gun.gun_action == "","Recovery takes only remaining deployment progress")
	var commander := Scripted.new()
	var report := {"id":"contact","position":P+Vector2(50,0),"type":"unit"}
	var unit := {"id":"battery","role":"artillery","kind":"105mm","position":P,"hp":100.0,"moving":false,"fire_range":200.0,"gun_deployment":0.0,"gun_action":"","order":{}}
	var seen := {"own":{"units":[unit],"economy":{}},"reports":[report],"contacts":["contact"]}
	var decision: Dictionary = commander.decide(seen,{}, {"events":[]})
	check(decision.orders.any(func(o): return o.type == "lay_guns"),"Scripted commander generates explicit deployment for observed targets in range")
	unit.gun_action = "lay"
	commander.phase = "start"
	check(not commander.decide(seen,{}, {"events":[]}).orders.any(func(o): return o.type == "lay_guns"),"Scripted commander leaves an ongoing deployment alone")

	var fronts = load("res://campaign/commander/fronts_strategy.gd").new()
	var lone := {"id":"lone","role":"artillery","position":P,"moving":false,"fire_range":200.0}
	var view := {"objectives":[{"id":"outpost:x","position":P+Vector2(500,0)}],"own":{"units":[lone]},"reports":[],"contacts":[]}
	var support: Array = []
	fronts._support(view,{"orders":[]},support)
	check(support.is_empty(),"A gun with nobody ahead of it stays put")
	view.own.units.append({"id":"screen","role":"combat","position":P+Vector2(400,0),"hp":100.0,"max_hp":100.0,"order":{}})
	fronts._support(view,{"orders":[]},support)
	check(support.any(func(o): return o.type == "attack_objective" and o.units == ["lone"]),"A screened gun moves up")
	check(commander._scout_pick([{"id":"a","product":"abrams"},{"id":"i","product":"infantry"}]).id == "i","Infantry scouts ahead of armor")

	fronts.personality.mix = {"infantry":6}
	var shop := {"infantry":50.0,"abrams":350.0}
	check(fronts._gap({"infantry":6},shop,{}) == "infantry" and fronts._gap({"infantry":30},shop,{}) == "abrams","Every script adds other arms once its own mix is filled")

	game = load(ProjectSettings.get_setting("application/run/main_scene")).instantiate()
	root.add_child(game)
	current_scene = game
	game.set_physics_process(false)
	await process_frame
	Data.SETTINGS.artillery_lay_seconds = 0.8
	Data.SETTINGS.artillery_recover_seconds = 0.5
	var f = game.forces
	f._units.clear()
	f._enemies.clear()
	f.rounds.clear()
	var id: String = f.add_product("artillery_105",P)
	var observer: String = f.add_product("infantry",P+Vector2(0,25))
	f._units[observer].sight = 500.0
	var enemy: String = f.add_enemy_product("infantry",P+Vector2(40,0))
	f._enemies[enemy].unarmed = true
	f._enemies[enemy].hp = 100000.0
	f._enemies[enemy].max_hp = 100000.0
	f._update_observations()
	game.focus = World.to_metres(P)
	game.altitude = 90.0
	game._update_camera()
	game._sync_units(0.0)
	game.select_unit(id)
	game.production_view.refresh()
	await process_frame
	await process_frame
	var gun: Dictionary = f._units[id]
	var visual = game.unit_nodes[id].members[0].get_child(0)
	var packed_angle: float = visual.gun_elevation.rotation.x
	check(visual.gun_trails.size() == 2,"Artillery has animated ground braces")
	advance(1.0)
	check(gun.get("volleys",0) == 0 and f.submit_call_fire(observer,enemy).begins_with("No artillery"),"Packed guns cannot auto-fire or accept Call for Fire")
	check(f.fire_smoke(id,P+Vector2(80,0)).contains("packed"),"Smoke requires laid guns")
	var defender := Defender.new(P,f)
	var commands: Array = defender.decide(f)
	check(commands.any(func(o): return o.type == "lay_guns" and o.unit == id),"Blue defender explicitly generates deployment for a threat")
	await image_state("packed")
	click(game.production_view.order_buttons.lay_guns)
	advance(0.4)
	check(gun.gun_action == "lay" and gun.get("volleys",0) == 0,"Normal HUD click starts Lay Guns without premature fire")
	check(visual.gun_elevation.rotation.x > packed_angle and absf(visual.gun_trails[0].rotation.y) > 0.1,"Barrel elevates and braces spread during deployment")
	await image_state("laying")
	check(game.status.text.contains("Lay Guns"),"HUD shows deployment phase")
	var state := Save.snapshot(game)
	gun.gun_deployment = 0.0
	check(Save.restore(game,state) == "","Mid-deployment save restored")
	gun = f._units[id]
	check(is_equal_approx(gun.gun_deployment,0.5) and gun.gun_action == "lay","Deployment fraction and action survive save")
	advance(0.4)
	check(f.artillery_ready(gun) and gun.get("volleys",0) > 0,"Laid guns fire through normal world combat")
	gun.reload = 0.0
	check(f.submit_call_fire(observer,enemy) == "","Laid guns accept Call for Fire")
	await image_state("ready")
	game.begin_smoke()
	click(game.production_view.order_buttons.recover_guns)
	check(not game.targeting_smoke,"Stance order cancels previous smoke targeting")
	advance(0.25)
	check(gun.gun_action == "recover" and not f.artillery_ready(gun),"Recover Guns button packs and disables fire")
	check(game.status.text.contains("Recover Guns"),"HUD shows recovery phase")
	state = Save.snapshot(game)
	check(Save.restore(game,state) == "","Mid-recovery save restored")
	gun = f._units[id]
	check(gun.gun_action == "recover" and is_equal_approx(gun.gun_deployment,0.5),"Recovery progress survives save")
	advance(0.25)
	check(gun.gun_deployment == 0.0 and gun.gun_action == "","Recovery completes packed")
	var rifle: Dictionary = f._units[observer]
	rifle.position = P
	f._enemies[enemy].position = P+Vector2(20,0)
	rifle["attack_move"] = true
	f._assign_route(rifle,P+Vector2(120,0))
	advance(1.0)
	var halted: Vector2 = rifle.position
	advance(1.0)
	check(rifle.position == halted and rifle.destination != null,"An attacking formation halts while it has a target")
	f._enemies.clear()
	advance(2.0)
	check(rifle.position != halted,"It moves on once the target is gone")
	state.version = 39
	check(Save.restore(game,state).contains("not supported"),"Previous development saves rejected")
	game.free()
	current_scene = null
	for variant in ["howitzer","heavy_howitzer"]:
		var model = load("res://world/vehicle_models.gd").build(variant)
		model.set_gun_deployment(0.0)
		var packed: float = model.gun_elevation.rotation.x
		model.set_gun_deployment(1.0)
		check(model.gun_elevation.rotation.x > packed+0.3 and absf(model.gun_trails[0].rotation.y) > 0.5,"Both artillery models change barrel and brace stance")
		model.set_gun_deployment(0.4)
		var early_brace: float = absf(model.gun_trails[0].rotation.y)
		var early_barrel: float = model.gun_elevation.rotation.x-packed
		model.set_gun_deployment(1.0)
		var full_rest: float = model.gun_elevation.rotation.x
		check(early_brace > 0.5*0.7 and early_barrel < 0.35*(full_rest-packed),"Trails swing out before the barrel lifts (%.2f rad of brace, %.2f of barrel at 40%%)" % [early_brace,early_barrel])
		var peak := 0.0
		for step in 101: # Overshoot stays small and the end pose is exact.
			model.set_gun_deployment(step/100.0)
			peak = maxf(peak,model.gun_elevation.rotation.x-full_rest)
		check(peak < 0.1 and is_equal_approx(model.gun_elevation.rotation.x,full_rest),"Barrel settles exactly at full elevation (overshoot %.3f)" % peak)
		var dropped: float = model.hull.position.y
		model.set_gun_deployment(0.0)
		check(model.hull.position.y > dropped+0.05 and is_equal_approx(model.gun_elevation.rotation.x,packed),"Carriage squats when laid and rises again when recovered")
		model.free()
	Balance.load_workbook()
	if failures == 0: print("PASS: explicit artillery deployment/recovery, both commanders, travel delay, no automatic deployment, stance, world HUD, combat, Call for Fire, smoke and v40 saves")
	quit(1 if failures else 0)

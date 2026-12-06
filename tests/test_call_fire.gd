extends SceneTree

const Forces = preload("res://campaign/forces.gd")
const Save = preload("res://world/world_save.gd")
const World = preload("res://shared/world.gd")
var failures := 0
var game

func check(ok: bool, message: String) -> void:
	if not ok:
		failures += 1
		printerr(message)

func _initialize() -> void:
	call_deferred("_run")

func _run() -> void:
	game = load(ProjectSettings.get_setting("application/run/main_scene")).instantiate()
	root.add_child(game)
	current_scene = game
	game.set_physics_process(false)
	await process_frame
	var f = game.forces
	f._units.clear()
	f._enemies.clear()
	var at := Vector2(300,600)
	var observer: String = f.add_product("infantry",at)
	f._units[observer].sight = 500.0
	var gun: String = f.add_product("artillery_105",at+Vector2(-40,0))
	f._units[gun].gun_deployment = 1.0 # Fixture: support already laid.
	var jet: String = f.add_product("f18",at+Vector2(-30,0))
	f._units[jet].landed = false
	var foot: String = f.add_enemy_product("infantry",at+Vector2(40,0))
	var tank: String = f.add_enemy_product("abrams",at+Vector2(70,0))
	f._update_observations()
	check(f.submit_call_fire(gun,foot) == "Only infantry can call for fire","Vehicles cannot observe for this command")
	check(f.submit_call_fire(observer,foot) == "","Infantry call accepted")
	check(f._units[gun].get("focus","") == foot and not f._units[jet].has("focus"),"Infantry prioritizes artillery")
	f._units[gun].erase("focus")
	check(f.submit_call_fire(observer,tank) == "","Armor call accepted")
	check(f._units[jet].get("focus","") == tank and not f._units[gun].has("focus"),"Armor prioritizes jet")
	f._enemies[tank].position = at+Vector2(41,0)
	f._units[jet].erase("focus")
	check(f.submit_call_fire(observer,foot) == "" and f._units[gun].get("focus","") == foot and f._units[jet].get("focus","") == tank,"Mixed visible group uses both against their preferred classes")
	f._units[gun].reload = 10.0
	f._units[jet].erase("focus")
	check(f.submit_call_fire(observer,foot) == "" and f._units[jet].get("focus","") == tank,"Reloading artillery falls back to a ready jet")
	f._units[jet].landed = true
	check(f.submit_call_fire(observer,foot).begins_with("No artillery"),"Landed jets and reloading artillery unavailable")
	f._units[gun].reload = 0.0
	f._units[gun].position = at+Vector2(-2000,0)
	check(f.submit_call_fire(observer,foot).begins_with("No artillery"),"Out-of-range artillery unavailable")
	f._units[gun].position = at+Vector2(-40,0)
	f._units[gun].reload = 10.0
	f._units[jet].landed = false
	f._units[jet].ammo.bombs = 0
	f._units[jet].weapon_cd.cannon = 10.0
	check(f.submit_call_fire(observer,foot).begins_with("No artillery"),"Empty jet unavailable")
	f._units[gun].reload = 0.0
	f._units[observer].sight = 1.0
	check(f.submit_call_fire(observer,foot) == "Forward observer cannot see target","Shared contacts do not replace observer sight")
	f._units[observer].sight = 500.0
	f._units[gun].position = at+Vector2(40,1)
	check(f.submit_call_fire(observer,foot) == "","Artillery permits danger-close friendly fire")
	f._units[gun].position = at+Vector2(-40,0)
	f._units[jet].ammo.bombs = 2
	f._units[jet].weapon_cd.cannon = 0.0
	game.focus = World.to_metres(at+Vector2(20,0))
	game.altitude = 420.0
	game._update_camera()
	game._sync_units(0.0)
	game.select_unit(observer)
	game.production_view.refresh()
	check(game.production_view.order_buttons.has("call_fire"),"Infantry menu shows Call for Fire")
	for code in [KEY_G,KEY_ESCAPE]:
		var key := InputEventKey.new()
		key.keycode = code
		key.pressed = true
		root.push_input(key,true)
		check(game.pending_order == ("call_fire" if code == KEY_G else ""),"G arms and Escape cancels Call for Fire")
	game.production_view.order_buttons.call_fire.pressed.emit()
	check(game.pending_order == "call_fire","Card arms the command")
	var screen: Vector2 = game.camera.unproject_position(game.ground(f._enemies[foot].position))
	for pressed in [true,false]:
		var event := InputEventMouseButton.new()
		event.position = screen
		event.button_index = MOUSE_BUTTON_LEFT
		event.pressed = pressed
		root.push_input(event,true)
	check(game.pending_order == "" and f._units[gun].get("focus","") == foot,"Normal map click assigns support and completes command")
	var snapshot: Dictionary = Save.snapshot(game)
	f._units[gun].erase("focus")
	check(Save.restore(game,snapshot) == "" and f._units[gun].get("focus","") == foot and f._units[jet].get("focus","") == tank,"Support attacks survive save/load using existing orders")
	var before: float = f._enemies[foot].hp
	f.step(1.0/60.0)
	check(f._enemies.get(foot,{}).get("hp",0.0) < before,"Support resolves through ordinary combat")
	game.free()
	current_scene = null
	if failures == 0: print("PASS: Call for Fire priorities, readiness, sight, blast safety, world command, save and combat")
	quit(1 if failures else 0)

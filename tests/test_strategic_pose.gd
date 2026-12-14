extends SceneTree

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

func wheel_up() -> void:
	var event := InputEventMouseButton.new()
	event.position = Vector2(600,250)
	event.button_index = MOUSE_BUTTON_WHEEL_UP
	event.pressed = true
	root.push_input(event,true)

func click(at: Vector2) -> void:
	for down in [true,false]:
		var event := InputEventMouseButton.new()
		event.position = at
		event.button_index = MOUSE_BUTTON_LEFT
		event.pressed = down
		root.push_input(event,true)

func snap(label: String) -> void:
	if "render" not in OS.get_cmdline_user_args(): return
	for i in 8: await process_frame
	await RenderingServer.frame_post_draw
	check(root.get_texture().get_image().save_png("res://planning/media/world-strategic-"+label+".png") == OK,"Rendered "+label)

func contact(id: String) -> void:
	var unit: Dictionary = game.forces._units[id]
	var view: Dictionary = game.unit_nodes[id]
	check(view.group.visible and not view.get("detail_dirty",true),"Zoom-back refreshes visible formation "+id)
	check(view.underlay.get_meta("at",Vector2.INF) == World.to_metres(unit.position),"Terrain disc catches current position "+id)
	var expected_figures: int = game.alive_members(unit)
	if unit.kind == "rifle" and game.altitude >= game.FAR_ALTITUDE: # Far view draws every third figure of a rifle company.
		expected_figures = range(view.members.size()).filter(func(i): return i%maxi(1,view.members.size()/game.FAR_MEMBERS) == 0 and i < game.alive_members(unit)).size()
	check(view.members.filter(func(m):return m.visible).size() == expected_figures,"Current casualties reflected before models reappear "+id)
	var at := World.to_metres(unit.position)
	for member: Node3D in view.members.filter(func(m: Node3D): return m.visible): # Casualties are not drawn or kept in place.
		var offset := Vector2(member.position.x,member.position.z)
		var expected: float = game.height_at(at+offset)-view.group.position.y+(game.flight_height(unit) if unit.kind == "large_drone" else 0.0)
		check(absf(member.position.y-expected) < 0.001,"Visible member remains on terrain / flight height (%s: %.3f vs %.3f, visible %s)" % [id,member.position.y,expected,member.visible])

func run() -> void:
	game = load(ProjectSettings.get_setting("application/run/main_scene")).instantiate()
	root.add_child(game)
	current_scene = game
	game.set_physics_process(false)
	await process_frame
	var f = game.forces
	var truck: Dictionary = f._neutrals.values()[0].duplicate(true)
	f._units.clear()
	f._enemies.clear()
	f._neutrals.clear()
	game.production_view.production.buildings.clear()
	f.set_world_buildings(game.production_view.production.buildings)
	var at := Vector2(300,270)
	var infantry: String = f.add_product("infantry",at)
	var technical: String = f.add_product("technical",at+Vector2(35,0))
	var tank: String = f.add_product("abrams",at+Vector2(0,35))
	var victim: String = f.add_product("engineer",at+Vector2(-30,-30))
	var operator: String = f.add_product("drone_infantry",at+Vector2(-60,30))
	game.economy.stockpiles.uas_small_isr = 1
	var drone: String = f.launch_drone(operator,"isr")
	check(drone != "","ISR launches through normal stock API")
	var enemy: String = f.add_enemy_product("infantry",at+Vector2(45,15))
	var seen_enemy: String = f.add_enemy_product("technical",at+Vector2(45,40))
	truck.position = at+Vector2(50,35)
	f._neutrals[truck.id] = truck
	for unit: Dictionary in f._units.values()+f._enemies.values(): unit["unarmed"] = true
	f._update_observations()
	game.set_fog(false)
	game.focus = World.to_metres(at+Vector2(10,10))
	game.altitude = 320.0
	game._update_camera()
	game._sync_units(0.0)
	var old_disc: Vector2 = game.unit_nodes[infantry].underlay.get_meta("at")
	var rifle = game.unit_nodes[infantry].members[0].get_child(0)
	var technical_visual = game.unit_nodes[technical].members[0].get_child(0)
	var tank_visual = game.unit_nodes[tank].members[0].get_child(0)
	var animation_time: float = rifle.clip_time
	var wheel_distance: float = technical_visual.travelled
	game.altitude = 1600.0
	game._update_camera()
	for id: String in [infantry,technical,tank]: check(f.submit_move(id,f._units[id].position+Vector2(15,0)),"Normal movement starts while hidden")
	if drone != "": f.submit_move(drone,f._units[drone].position+Vector2(15,0))
	for i in 60: game._physics_process(1.0/60.0)
	check(f._units[infantry].position != at,"Hidden simulation still advances")
	check(not game.unit_nodes[infantry].group.visible,"Models remain hidden at strategic zoom")
	check(game.unit_nodes[infantry].underlay.get_meta("at") == old_disc,"Hidden disc does not resample terrain while moving")
	check(is_equal_approx(rifle.clip_time,animation_time),"Hidden manual animation does not advance")
	var current := World.to_metres(f._units[infantry].position)
	check(Vector2(game.unit_nodes[infantry].symbol.position.x,game.unit_nodes[infantry].symbol.position.z).distance_to(current) < 0.001,"Strategic symbol keeps current position")
	click(game.screen_position(f._units[infantry].position))
	check(game.selected_id == infantry,"Normal click still selects strategic symbol")
	f._units[infantry].hp = f._units[infantry].max_hp*0.5
	f._units[technical].hp = f._units[technical].max_hp*0.5
	f._units[tank].hp = f._units[tank].max_hp*0.5
	f.equip_sa7(infantry)
	f._units[infantry].dug_in = true
	f._units[infantry].suppression = 25.0
	for id: String in [infantry,technical,tank]:
		f._units[id]["volleys"] = 7
		f._units[id]["aim"] = f._units[id].position+Vector2(20,0)
		f._units[id].reload = 1.0
	f._units.erase(victim)
	f._enemies[enemy].position = at+Vector2(500,0)
	f._visible.erase(enemy)
	f._enemies[seen_enemy].position += Vector2(5,0)
	truck.position += Vector2(5,0)
	game._sync_units(0.0)
	check(not game.unit_nodes.has(victim),"Destroyed hidden formation is removed")
	check(rifle.role == "","Hidden equipment model is deferred")
	check(not game.enemy_nodes[enemy].group.visible,"Unobserved enemy remains hidden")
	await snap("hidden")
	# A real wheel event crosses the detail cutoff. Check before any physics tick.
	for i in 5:
		if game.altitude < game.MODEL_CUTOFF: break
		wheel_up()
	check(game.altitude < game.MODEL_CUTOFF,"Normal wheel zoom crosses detail cutoff")
	for id: String in [infantry,technical,tank]: contact(id)
	if drone != "": contact(drone)
	check(rifle.role == "sa7" and game.unit_nodes[infantry].trench.visible,"Equipment and dug-in presentation catch up before showing")
	check(game.unit_nodes[infantry].suppression.visible,"Suppression indicator catches up")
	check(rifle.last_shot_count == 7 and rifle.fire_remaining == 0.0,"Hidden rifle volleys do not replay on zoom-back")
	check(technical_visual.last_shot_count == 7 and not technical_visual.muzzle.visible and technical_visual.fire_remaining == 0.0,"Hidden technical volleys do not replay")
	check(is_equal_approx(technical_visual.travelled,wheel_distance),"Zoom-back does not apply one huge wheel movement")
	check(tank_visual.last_shot_count == 7 and tank_visual.flash == 0.0 and tank_visual.recoil == 0.0,"Hidden tank recoil/flash does not replay")
	check(game.neutral_nodes[truck.id].group.visible and not game.neutral_nodes[truck.id].get("detail_dirty",true),"Observed truck catches up on zoom-back")
	check(not game.enemy_nodes[enemy].group.visible and not game.enemy_nodes[enemy].symbol.visible,"Zooming in does not reveal the unobserved enemy")
	var hostile_view: Dictionary = game.enemy_nodes[seen_enemy]
	check(hostile_view.group.visible and not hostile_view.get("detail_dirty",true) and hostile_view.underlay.get_meta("at",Vector2.INF) == World.to_metres(f._enemies[seen_enemy].position),"Observed hostile catches up before models reappear")
	game.altitude = 320.0
	game.focus = World.to_metres(f._units[infantry].position+Vector2(15,10))
	game._update_camera()
	await snap("resumed")
	# Loading at strategic zoom creates fresh views whose deferred geometry must
	# also be ready before the first close frame.
	game.altitude = 1600.0
	game._update_camera()
	var saved: Dictionary = Save.snapshot(game)
	check(Save.restore(game,saved) == "","Strategic state restores normally")
	game.altitude = 320.0
	game._update_camera()
	contact(infantry)
	contact(tank)
	check(game.unit_nodes[infantry].members[0].get_child(0).role == "sa7","Loaded hidden equipment is ready on first close frame")
	game.free()
	current_scene = null
	await process_frame
	if failures == 0: print("PASS: strategic visual culling, live symbols, immediate zoom-back, casualties/equipment, fog and save restore")
	quit(1 if failures else 0)

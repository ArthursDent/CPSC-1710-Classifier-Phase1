extends SceneTree

# Unit action menu (user, 2026-11-14) through the world entry point: Move / Attack /
# Suppress / Capture cards and hotkeys (M / T / F / C), suppressive area fire, and
# capturing gold deposits (Miners work only owned deposits). Save keeps ownership.
const World = preload("res://shared/world.gd")
const Mining = preload("res://campaign/mining.gd")
var failures := 0
var game

func check(ok: bool, message: String) -> void:
	if not ok:
		failures += 1
		printerr(message)

func _initialize() -> void:
	call_deferred("_run")

func mouse(at: Vector2, button: MouseButton) -> void:
	for pressed in [true,false]:
		var event := InputEventMouseButton.new()
		event.position = at
		event.button_index = button
		event.pressed = pressed
		root.push_input(event,true)

func key(code: Key) -> void:
	var event := InputEventKey.new()
	event.keycode = code
	event.pressed = true
	root.push_input(event,true)

func step(seconds: float) -> void:
	for i in roundi(seconds*60):
		game._physics_process(1.0/60)

func look_at(point: Vector2, altitude := 300.0) -> void:
	game.focus = World.to_metres(point)
	game.altitude = altitude
	game._update_camera()
	game._sync_units(0.0)

# An open point near `near` that infantry can stand on.
func open_point(near: Vector2) -> Vector2:
	for ring in 12:
		for k in 12:
			var at: Vector2 = near+Vector2.from_angle(TAU*k/12.0)*ring*6.0
			if World.passable(at,"rifle") and World.passable(at,"technical") and World.terrain_at(at) == "Open":
				return at
	return near

func _run() -> void:
	game = load(ProjectSettings.get_setting("application/run/main_scene")).instantiate()
	root.add_child(game)
	current_scene = game
	game.set_physics_process(false)
	await process_frame
	var forces = game.forces
	var mining = game.mining
	var view = game.production_view
	game.forces._enemies.clear() # Only the enemies this test places.

	# Deposits: the central ones start owned, the others neutral.
	check(mining.deposits.filter(func(d): return d.resource == "gold").all(func(d): return (d.owner == "blue") == (d.district == "central")),"Central deposits start owned, north and south neutral")
	game._sync_deposits()
	var north: Dictionary = mining.deposits.filter(func(d): return d.district == "north")[0]
	check(game.deposit_labels[north.id].text.contains("· neutral ·"),"A neutral deposit is labelled neutral: %s" % game.deposit_labels[north.id].text)

	# Selecting the rifle squad shows the action cards.
	var rifle: String = forces.snapshot_for("blue").filter(func(u): return u.kind == "rifle")[0].id
	game.select_unit(rifle)
	view.refresh()
	check(view.mode() == "orders" and view.panel.visible and view.order_buttons.keys() == ["move","attack_move","bound_advance","attack","fire_at_will","suppress","get_cover","prone","call_fire"],"Infantry shows fire-and-maneuver orders and Call for Fire: %s" % [view.order_buttons.keys()])
	var technical: String = forces.add_product("technical",Vector2(291,302)) # The start force has none (economy design 2026-11-14).
	game._sync_units(0.0)
	game.select_unit(technical)
	view.refresh()
	check(view.order_buttons.keys() == ["move","attack_move","bound_advance","attack","fire_at_will","suppress"],"A technical has combat and bound orders and no infantry cover/prone cards")
	game.select_unit(rifle)
	view.refresh()

	# Move through the card: pick Move, click the ground.
	var at: Vector2 = forces._units[rifle].position
	look_at(at)
	view.order_buttons.move.pressed.emit()
	check(game.pending_order == "move" and view.order_buttons.move.modulate == view.SELECT,"The Move card arms a move order and lights up")
	var goal := open_point(at+Vector2(30,10))
	mouse(game.screen_position(goal),MOUSE_BUTTON_LEFT)
	check(game.pending_order == "" and forces._units[rifle].destination != null and forces._units[rifle].destination.distance_to(goal) < 2.0,"Left-click carries out the move")
	key(KEY_T)
	check(game.pending_order == "attack","T arms Attack")
	key(KEY_ESCAPE)
	check(game.pending_order == "","Esc cancels a pending order")
	view.order_buttons.bound_advance.pressed.emit()
	check(game.pending_order == "bound_advance","Bound card arms Bounding Advance")
	mouse(game.screen_position(goal),MOUSE_BUTTON_RIGHT)
	check(game.pending_order == "","Right-click cancels a pending order")
	step(30.0)

	# Suppress: fire at a point near an enemy without targeting it.
	at = forces._units[rifle].position
	var post := Vector2.INF
	for k in 16: # A post in range with a clear line of fire, so aimed and area fire compare fairly.
		var candidate := open_point(at+Vector2.from_angle(TAU*k/16.0)*20.0)
		if candidate.distance_to(at) <= 24.0 and forces._can_engage(forces._units[rifle],{"id":"probe","kind":"rifle","position":candidate},30.0):
			post = candidate
			break
	check(post.is_finite() and forces.add_garrison("S",post,400.0),"An enemy post within rifle range with a clear line of fire")
	forces._enemies.S["damage_scale"] = 0.0 # Harmless: this test is about our fire.
	var area: Vector2 = post+Vector2(4,3)
	look_at(at)
	key(KEY_F)
	check(game.pending_order == "suppress","F arms Suppress")
	mouse(game.screen_position(area),MOUSE_BUTTON_LEFT)
	var squad: Dictionary = forces._units[rifle]
	check(squad.has("suppress_at") and squad.suppress_at.distance_to(area) < 1.0 and not squad.has("focus"),"The squad fires on the area, with no target chosen")
	check(forces.submit_suppress(rifle,at+Vector2(400,0)).begins_with("Out of range"),"A point beyond its range is refused")
	# Same line-of-fire rules as aimed fire: a wall between squad and point blocks it.
	var wall_cell: Vector2i = forces.field.cell_at(at.lerp(area,0.5))
	if wall_cell != forces.field.cell_at(at) and wall_cell != forces.field.cell_at(area):
		forces.field.structures[wall_cell] = "wall"
		check(forces.submit_suppress(rifle,area) == "No line of fire to that point","A wall between squad and area blocks suppressing fire")
		forces.field.structures.erase(wall_cell)
		check(forces.submit_suppress(rifle,area) == "","With the wall gone the order is accepted again")
	var guard: Dictionary = forces._enemies.S
	step(12.0)
	check(float(guard.get("suppression",0.0)) > 5.0,"Area fire suppresses the enemy post: %.1f" % float(guard.get("suppression",0.0)))
	var area_loss: float = 400.0-guard.hp
	check(area_loss > 0.0,"Area fire does some damage")
	# The same squad aimed at the post does more damage in the same time.
	guard.hp = 400.0
	squad.erase("suppress_at")
	squad["focus"] = "S"
	step(12.0)
	check(area_loss < (400.0-guard.hp)*0.75,"Area fire does light damage, well under aimed fire: aimed %.1f, area %.1f" % [400.0-guard.hp,area_loss])
	forces._enemies.erase("S")
	forces.submit_move(rifle,squad.position)
	check(not squad.has("suppress_at") and not squad.has("focus"),"A move order ends area fire")

	# Prone & Get Cover (C) & Pinned visual tags, then right-click Capture on a neutral deposit.
	var stand := open_point(north.position+Vector2(25,0))
	squad.position = stand
	squad.route = PackedVector2Array()
	squad.destination = null
	squad.erase("prone")
	squad.erase("prone_down_s")
	squad.erase("prone_up_s")
	look_at(stand,200.0)
	view.order_buttons.prone.pressed.emit()
	game._sync_units(0.0)
	check(float(squad.get("prone_down_s",0.0)) > 0.0 and game.unit_nodes[rifle].tactical_tag.visible and game.unit_nodes[rifle].tactical_tag.text.contains("PRONE"),"Prone button starts 1.5 s transition and shows tactical tag")
	step(1.6)
	game._sync_units(0.0)
	check(forces.is_prone(squad) and game.unit_nodes[rifle].tactical_tag.text == "▬ PRONE","Prone posture finishes with PRONE tag")
	squad.cover_facing = Vector2.RIGHT
	squad.cover_at = squad.position
	squad.suppression = float(forces.Combat.profile(squad).cap)*forces.Combat.PINNED_RATIO
	game._sync_units(0.0)
	check(game.unit_nodes[rifle].suppression.visible and game.unit_nodes[rifle].suppression.text.contains("PINNED"),"High suppression shows PINNED tag: "+game.unit_nodes[rifle].suppression.text)
	var edge: MeshInstance3D = game.unit_nodes[rifle].get("cover_edge")
	check(edge != null and edge.visible and edge.position.x > 0 and is_zero_approx(edge.position.z),"Cover bar sits on the protected edge")
	squad.suppression -= 0.1
	squad.cover_at = squad.position+Vector2(100,0)
	game._sync_units(0.0)
	check(game.unit_nodes[rifle].suppression.text.contains("SUPPRESSED") and edge != null and not edge.visible,"Recovery restores suppression and leaving cover clears the bar")
	# Behind-vehicle tag (its cover lookup is cached at HUD rate; an explicit sync refreshes it).
	for posture: String in ["prone","prone_down_s","prone_up_s"]: squad.erase(posture)
	var hull_id: String = forces.add_product("abrams",squad.position+Vector2(1.8,0))
	forces._units[hull_id].position = squad.position+Vector2(1.8,0)
	squad["suppression_direction"] = Vector2.RIGHT
	game._sync_units(0.0)
	var tac: Label3D = game.unit_nodes[rifle].tactical_tag
	check(tac.visible and tac.text == "⬭ VEHICLE COVER","Infantry behind a hull shows the vehicle cover tag: cover %s, tag '%s'" % [forces.cover_of(squad),tac.text])
	forces._units.erase(hull_id)
	game._sync_units(0.0)
	check(not tac.visible,"The vehicle cover tag clears when the hull is gone")
	squad.erase("suppression_direction")
	squad.suppression = 0.0
	view.order_buttons.prone.pressed.emit()
	step(1.6)
	key(KEY_C)
	check(game.pending_order == "" and game.notice.begins_with("Get Cover:"),"C immediately orders Get Cover without arming capture")
	squad.erase("prone")
	squad.erase("prone_down_s")
	squad.erase("prone_up_s")
	squad.position = stand
	squad.route = PackedVector2Array()
	squad.destination = null
	look_at(north.position)
	game._sync_units(0.0)
	check(mining.nearest_deposit(north.position,"blue").id != north.id,"Miners skip a neutral deposit")
	mouse(game.screen_position(north.position+Vector2(2,1)),MOUSE_BUTTON_RIGHT)
	check(game.pending_order == "" and squad.get("capture","") == north.id,"Right-clicking the deposit orders the capture")
	var enemy_at := open_point(north.position+Vector2(-20,15))
	forces.add_garrison("C",enemy_at,10000.0)
	forces._enemies.C["damage_scale"] = 0.0 # Harmless: it only contests the deposit.
	step(15.0)
	check(north.owner == "" and north.capture == 0.0,"An enemy beside the deposit stops the capture: %.1f s" % north.capture)
	forces._enemies.erase("C")
	step(10.0)
	check(north.owner == "" and north.capture > 5.0,"Unopposed, capture progresses: %.1f s (squad %.1f from it, destination %s, hp %s, capture %s)" % [north.capture,squad.position.distance_to(north.position),squad.destination,squad.hp,squad.get("capture","")])
	game._sync_deposits()
	check(game.deposit_labels[north.id].text.contains("capturing"),"The label shows capture progress: %s" % game.deposit_labels[north.id].text)
	game.select_unit(technical)
	game.cancel_order()
	check(squad.get("capture","") == north.id,"Selecting another unit leaves capture active")
	game.select_unit("")
	step(Mining.CAPTURE_SECONDS)
	game.select_unit(rifle)
	check(north.owner == "blue" and not squad.has("capture") and game.notice.contains("captured"),"After 20 s the deposit is captured: %s" % game.notice)
	check(game.deposit_labels[north.id].text.contains("· yours ·"),"The label shows it is yours")
	check(mining.nearest_deposit(north.position,"blue").id == north.id,"Miners can now work it")
	check(mining.order_capture(squad,north,forces) == "That deposit is already yours","An owned deposit cannot be captured again")
	check(mining.order_capture(forces._units[technical],mining.deposits.filter(func(d): return d.owner == "")[0],forces) == "Only infantry can capture","Vehicles cannot capture")

	# Ownership survives save and load.
	check(game.save_game("user://test_orders_save.dat"),"Saved")
	north.owner = ""
	check(game.load_game("user://test_orders_save.dat") and game.mining.deposit_by_id(north.id).owner == "blue","Deposit ownership survives save and load")
	DirAccess.remove_absolute(ProjectSettings.globalize_path("user://test_orders_save.dat"))
	# The final project releases its Bulldozer to the building's front bay.
	var production = game.production_view.production
	var site_at := open_point(Vector2(350,380))
	var building: String = production.add_building("barracks",site_at,true)
	game.forces.set_world_buildings(game.all_buildings())
	var dozer: String = game.forces.add_product("bulldozer",site_at)
	var builder: Dictionary = game.forces._units[dozer]
	builder["build_queue"] = [building]
	game._advance_build_queues()
	var front: Vector2 = production.bay_point("barracks",site_at)
	check(builder.build_queue.is_empty() and builder.destination == front,"Finished final building gives the Bulldozer a front-bay move order")
	for i in 120: game.forces.step(1.0/30.0)
	check(builder.position.distance_to(front) < 0.1 and not production.footprint_rect("barracks",site_at).has_point(builder.position),"Bulldozer drives outside the completed building")
	builder["build_queue"] = [building]
	var manual_goal := front+Vector2(0,15)
	check(game.forces.submit_move(dozer,manual_goal),"Bulldozer accepts a new manual order")
	game._advance_build_queues()
	check(builder.destination == manual_goal,"Automatic building exit preserves a newer manual move")
	# An attack through the world control approaches a shared observed target.
	forces._units.clear()
	forces._enemies.clear()
	forces.rounds.clear()
	production.buildings.clear()
	forces.set_world_buildings({})
	var start := open_point(Vector2(300,270))
	var attacker: String = forces.add_product("technical",start)
	var hunter: Dictionary = forces._units[attacker]
	var target_id: String = forces.add_enemy_product("technical",start+Vector2(80,0))
	var mark: Dictionary = forces._enemies[target_id]
	mark.unarmed = true
	mark.hp = 100000.0
	mark.max_hp = mark.hp
	hunter.sight = 1000.0
	forces._update_observations()
	game.select_unit(attacker)
	look_at(mark.position,900.0)
	check(game.attack_at_screen(game.screen_position(mark.position)),"World attack control accepts target beyond weapon range")
	check(hunter.destination != null and hunter.focus == target_id,"Attack creates a route while retaining its target")
	for i in 1800:
		forces.step(1.0/30.0)
		if hunter.get("volleys",0) > 0: break
	check(hunter.position.distance_to(start) > 5.0 and hunter.get("volleys",0) > 0 and hunter.destination == null,"Attack advances into range and stops to fire: at=%s target=%s dest=%s volleys=%s reach=%s" % [hunter.position,mark.position,hunter.destination,hunter.get("volleys",0),forces.direct_reach(hunter,mark.position)])
	mark.position += Vector2(40,0)
	forces._update_observations()
	forces.step(1.0/30.0)
	check(hunter.destination != null,"Attack follows a target that leaves weapon range")
	check(game.save_game("user://test_attack_chase.dat") and game.load_game("user://test_attack_chase.dat"),"Active attack approach survives normal save/load")
	forces = game.forces
	hunter = forces._units[attacker]
	check(hunter.get("focus","") == target_id and hunter.destination != null,"Restored attack keeps target and route")
	check(forces.submit_move(attacker,start),"Manual move replaces attack approach")
	forces.step(1.0/30.0)
	check(not hunter.has("focus") and hunter.destination == start,"Attack pursuit does not overwrite a newer move")
	DirAccess.remove_absolute(ProjectSettings.globalize_path("user://test_attack_chase.dat"))
	game.select_unit(attacker)
	view.refresh()
	view.order_buttons.fire_at_will.pressed.emit()
	check(not hunter.fire_at_will,"The Fire at Will card toggles automatic engagement off")
	forces.submit_stop(attacker)
	mark = forces._enemies[target_id]
	mark.position = open_point(hunter.position.lerp(mark.position,0.35))
	forces._update_observations()
	var before_move: int = hunter.get("volleys",0)
	step(1.0)
	check(hunter.get("volleys",0) == before_move,"Holding fire prevents automatic shots at a nearby enemy")
	look_at(hunter.position)
	var advance_to := open_point(hunter.position+Vector2(25,0))
	view.order_buttons.attack_move.pressed.emit()
	mouse(game.screen_position(advance_to),MOUSE_BUTTON_LEFT)
	check(hunter.get("attack_move",false) and hunter.destination != null and hunter.destination.distance_to(advance_to) < 2.0,
		"Attack Move through the HUD sets a route and explicitly enables movement to contact")
	for i in 40:
		forces.step(1.0/30.0)
		if hunter.get("volleys",0) > before_move: break
	check(hunter.get("volleys",0) > before_move and float(hunter.get("halt_s",0.0)) > 0.0 and hunter.destination != null,
		"Attack Move halts to fire with the waypoint intact")
	var halted_position: Vector2 = hunter.position
	forces._enemies.erase(target_id)
	step(4.0)
	check(hunter.position.distance_to(halted_position) > 0.25 and (hunter.destination == null or hunter.destination.distance_to(advance_to) < 2.0),
		"Attack Move resumes its original route when the threat is gone")
	check(forces.submit_move(attacker,start) and not hunter.has("attack_move"),"An ordinary move clears Attack Move")
	view.order_buttons.fire_at_will.pressed.emit()
	check(hunter.fire_at_will,"The Fire at Will card restores automatic engagement")
	hunter["under_fire_until"] = forces.combat_clock+10.0
	game._refresh()
	game.contact_tab.pressed.emit()
	check(game.selected_id == attacker and game.focus.is_equal_approx(World.to_metres(hunter.position)),"Troops in Contact jumps to a friendly unit under fire")
	game.side_tabs.get_node("Research").pressed.emit()
	check(view.research_panel.visible,"The Research tab opens the faction technology tree")
	view.research_panel.hide()
	hunter.basic_ammo[hunter.primary_ammo] = 0
	game._refresh()
	game.shortage_tab.button_pressed = true
	check(game.shortage_panel.visible and game.shortage_text.text.contains("low on ammunition"),"Shortage alerts lists units with low ammunition")
	var cache_at := open_point(hunter.position+Vector2(-30,0))
	var cache_id: String = view.production.add_building("ammo_cache",cache_at,true)
	var cache: Dictionary = view.production.buildings[cache_id]
	cache["stores"] = {"ammo_shells":5}
	var mortar_id: String = forces.add_product("mortar_60",open_point(cache_at+Vector2(20,0)))
	var mortar: Dictionary = forces._units[mortar_id]
	mortar.basic_ammo.ammo_shells = 0
	game.select_unit(mortar_id)
	game._sync_units(0.0)
	look_at(cache_at)
	mouse(game.screen_position(cache_at),MOUSE_BUTTON_RIGHT)
	check(mortar.get("ammo_resupply_target","") == cache_id,"Right-clicking a friendly Ammo Cache orders a mortar to resupply")
	step(6.0)
	check(mortar.basic_ammo.ammo_shells == 5 and cache.stores.ammo_shells == 0,"The world order transfers the cache's shells to the mortar")
	var trench := open_point(hunter.position+Vector2(10,20))
	var trench_cell: Vector2i = forces.field.fine_key(trench)
	forces.field.structures[trench_cell] = "trench"
	forces.works_revision += 1
	view._sync_works()
	var trench_center: Vector2 = forces.field.key_center(trench_cell)
	game.shortage_tab.button_pressed = false
	var occupier: String = forces.add_product("infantry",open_point(trench_center+Vector2(-15,-10)))
	game.select_unit(occupier)
	look_at(trench_center)
	mouse(game.screen_position(trench_center),MOUSE_BUTTON_RIGHT)
	check(is_instance_valid(game.occupy_marker) and game.occupy_marker.visible and game.occupy_marker.text.ends_with("Trench"),
		"Right-clicking a trench with infantry confirms the occupy order on the map")
	var bunker := open_point(trench_center+Vector2(0,55))
	check(forces.construct("bunker",bunker),"Place a bunker for the occupy check")
	view._sync_works()
	var bunker_center: Vector2 = forces.field.structure_position(forces.field.cell_at(bunker))
	look_at(bunker_center)
	mouse(game.screen_position(bunker_center),MOUSE_BUTTON_RIGHT)
	check(is_instance_valid(game.occupy_marker) and game.occupy_marker.visible and game.occupy_marker.text.ends_with("Bunker"),
		"Right-clicking a bunker with infantry refreshes the occupy indicator")

	game.free()
	current_scene = null
	await process_frame
	if failures == 0:
		print("PASS: action menu cards and hotkeys, area suppression with light damage, deposit capture and ownership, save")
	quit(1 if failures else 0)

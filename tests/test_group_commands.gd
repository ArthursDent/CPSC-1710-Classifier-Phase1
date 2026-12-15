extends "res://tests/test_right_drag_formation.gd"

# With a mixed selection, group commands act on every unit that can use them, not only the lead
# (player feedback 2026-11-22): Launch/Recall UAV, order cards, Lay Guns, Deliver.
func _run() -> void:
	game = load(ProjectSettings.get_setting("application/run/main_scene")).instantiate()
	root.add_child(game)
	current_scene = game
	game.set_physics_process(false)
	await process_frame
	var f: Forces = game.forces
	var view = game.production_view
	f._enemies.clear()
	game.set_fog(false)
	game.economy.gold = 5000.0
	game.economy.stockpiles.uas_small_isr = 5
	game.economy.stockpiles.uas_small_attack = 5
	var factory: String = view.production.add_building("uav_factory",open_point(Vector2(260,330)),true)
	view.production.buildings[factory]["uav_level"] = 3
	var base := open_point(Vector2(300,330))
	var rifle := f.add_product("infantry",open_point(base+Vector2(-60,0)))
	var squad_a := f.add_product("drone_infantry",open_point(base+Vector2(-60,20)))
	var squad_b := f.add_product("drone_infantry",open_point(base+Vector2(-60,40)))
	var gun := f.add_product("artillery_155",open_point(base+Vector2(-60,60)))
	frame_at(base)
	game.select_unit(rifle) # A rifle company leads: the old bar showed no drone cards at all.
	for id in [squad_a,squad_b,gun]: game.toggle_unit(id)
	view.refresh()
	check(view.mode() == "group","A mixed selection opens the simple group bar: %s" % view.mode())
	check(view.order_buttons.keys() == ["move","attack_move","bound_advance","attack","fire_at_will","suppress","get_cover","prone","lay_guns","recover_guns"],"Mixed direct-fire and artillery group shows movement, fire stance and gun orders: %s" % [view.order_buttons.keys()])
	check(view.drone_buttons.has("isr_small") and view.drone_buttons.has("fpv_small") and not view.drone_buttons.isr_small.disabled,"A mixed selection keeps the drone launch cards: %s" % [view.drone_buttons.keys()])
	view.launch_drone("isr","small")
	check(f._units[squad_a].drones.has("isr") and f._units[squad_b].drones.has("isr"),"Launch UAV launches from every selected squad")
	check(game.economy.stockpiles.uas_small_isr == 3,"Each launch takes one UAV from stock (%d left)" % game.economy.stockpiles.uas_small_isr)
	view.refresh()
	var returning: Array = []
	view.launch_drone("isr","small") # The card now reads Recall.
	for squad in [squad_a,squad_b]:
		returning.append(f._units[f._units[squad].drones.isr].mode == "returning")
	check(returning == [true,true],"The same card recalls every squad's UAV")
	game.begin_order("lay_guns")
	check(f._units[gun].get("gun_action","") == "lay","Lay Guns still reaches the gun while a rifle company leads")
	game.free()
	if failures == 0: print("PASS: group commands apply to every selected unit")
	quit(1 if failures else 0)

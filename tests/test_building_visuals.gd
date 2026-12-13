extends "res://tests/test_production.gd"

const Save = preload("res://world/world_save.gd")
const BASE := Vector2(280,270)

func snap(label: String) -> void:
	if "render" not in OS.get_cmdline_user_args(): return
	for i in 8: await process_frame
	await RenderingServer.frame_post_draw
	check(root.get_texture().get_image().save_png("res://planning/media/world-buildings-integrated-%s.png" % label) == OK,"Rendered "+label)

func _run() -> void:
	game = load(ProjectSettings.get_setting("application/run/main_scene")).instantiate()
	root.add_child(game)
	current_scene = game
	game.set_physics_process(false)
	await process_frame
	game.forces._units.clear()
	game.forces._enemies.clear()
	var view = game.production_view
	var p: Production = view.production
	p.buildings.clear()
	var ids := {}
	var kinds := ["construction_center","barracks","uav_factory","steel_mill","chip_factory","vehicle_factory"]
	for i in kinds.size():
		ids[kinds[i]] = p.add_building(kinds[i],BASE+Vector2((i%3)*20,(i/3)*24),true)
	# Exercise all other building imports too, outside the gallery frame.
	for kind: String in Data.BUILDINGS:
		if not ids.has(kind): ids[kind] = p.add_building(kind,BASE+Vector2(-150,ids.size()*20),true)
	game.set_fog(false)
	game.focus = World.to_metres(BASE+Vector2(20,12))
	game.altitude = 310.0
	game._update_camera()
	game._sync_units(0.0)
	for kind: String in ids:
		if kind in ["logistics_center","basic_munitions_facility","ammo_cache"]: continue # Placeholder art until a model is authored.
		check(load("res://world/factory_visual.gd").supports(kind),"FactoryVisual supports "+kind)
		var model: Node3D = view.nodes[ids[kind]].model
		check(model != null and model.get_meta("building_kind") == kind,"Imported model for "+kind)
		check(not view.nodes[ids[kind]].body.visible,"Operational placeholder hidden for "+kind)
		var shell: Node3D = model.get_node("BuildingShell")
		var expected_yaw := 0.0 if kind == "rail_station" else PI
		check(shell.scale == Vector3.ONE and is_equal_approx(absf(shell.rotation.y),expected_yaw),"Metre scale and production-facing import for "+kind)
		check(shell.find_children("*","MeshInstance3D",true,false).size() == (2 if kind == "research_facility" else 1),"Expected mesh count (research dish moves separately) for "+kind)
	var complex_id: String = ids.training_complex
	view.select(complex_id)
	view.refresh()
	check(view.upgrade_button.visible,"Selected imported Training Complex exposes upgrade button")
	view.select("")
	await snap("base")
	game.focus = World.to_metres(p.buildings[ids.barracks].position)
	game.altitude = 95.0
	game.tilt = 0.5
	game._update_camera()
	await snap("barracks-close")
	game.focus = World.to_metres(p.buildings[ids.chip_factory].position+Vector2(-10,0))
	game.altitude = 180.0
	game._update_camera()
	await snap("industry-close")
	game.tilt = 0.0
	game.focus = World.to_metres(BASE+Vector2(20,12))
	game.altitude = 600.0
	game._update_camera()
	await snap("battle")
	mouse(game.screen_position(p.buildings[ids.barracks].position),MOUSE_BUTTON_LEFT)
	check(view.selected == ids.barracks and view.nodes[ids.barracks].ring.visible,"Normal mouse selection selects the detailed Barracks")
	var site: String = p.add_building("barracks",BASE+Vector2(70,0),false)
	view.sync(0.0)
	check(view.nodes[site].future and view.nodes[site].body.visible and not view.nodes[site].model.visible,"Future construction ghost hides imported solid model")
	p.buildings[site].build_remaining = Data.BUILDINGS.barracks.seconds*0.5
	view.sync(0.0)
	check(not view.nodes[site].future and not view.nodes[site].body.visible and view.nodes[site].model.visible,"Started site replaces ghost with imported model")
	check(is_equal_approx(view.nodes[site].model.scale.y,0.5),"Imported model rises with construction progress")
	var saved := Save.snapshot(game)
	check(Save.restore(game,saved) == "" and view.nodes[ids.chip_factory].model.get_meta("building_kind") == "chip_factory","Save/load rebuilds imported buildings")
	check(is_equal_approx(view.nodes[site].model.scale.y,0.5),"Save/load restores partial construction pose")
	# Red buildings share the same decoration path and existing observation gate.
	var red := Production.new()
	var red_id: String = red.add_building("steel_mill",BASE+Vector2(80,0),true)
	red.buildings[red_id].id = "RED-MILL"
	game.forces.add_enemy_structure(red.buildings[red_id])
	game.forces._visible["RED-MILL"] = red.buildings[red_id]
	game._sync_units(0.0)
	check(game.enemy_nodes["RED-MILL"].group.find_child("FactoryVisual",true,false).get_meta("building_kind") == "steel_mill","Red buildings receive the same imported model")
	game.forces._visible.erase("RED-MILL")
	game._sync_units(0.0)
	check(not game.enemy_nodes["RED-MILL"].group.visible,"Unobserved enemy building details stay hidden")
	var red_tc_id: String = red.add_building("training_complex",BASE+Vector2(105,0),true)
	red.buildings[red_tc_id].id = "RED-TC"
	game.forces.add_enemy_structure(red.buildings[red_tc_id])
	game.forces._visible["RED-TC"] = red.buildings[red_tc_id]
	game._sync_units(0.0)
	check(game.enemy_nodes["RED-TC"].group.find_child("FactoryVisual",true,false).get_meta("building_kind") == "training_complex","Red Training Complex uses imported model")
	game.forces._visible.erase("RED-TC")
	game._sync_units(0.0)
	check(not game.enemy_nodes["RED-TC"].group.visible,"Unobserved enemy Training Complex stays hidden")
	game.free()
	if failures == 0: print("PASS: detailed production buildings, distinct industry, normal selection, construction ghosts, save/load and red visibility")
	quit(1 if failures else 0)

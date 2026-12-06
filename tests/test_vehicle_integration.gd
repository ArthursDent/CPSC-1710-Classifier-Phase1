extends "res://tests/test_production.gd"

const Models = preload("res://world/vehicle_models.gd")
const Save = preload("res://world/world_save.gd")
const Balance = preload("res://campaign/balance.gd")

func capture(label: String, at: Vector2, height: float) -> void:
	if "render" not in OS.get_cmdline_user_args(): return
	game.focus = World.to_metres(at)
	game.altitude = height
	game._update_camera()
	game._sync_units(0.0)
	for i in 8: await process_frame
	await RenderingServer.frame_post_draw
	check(root.get_texture().get_image().save_png("res://planning/media/world-vehicles-integrated-"+label+".png") == OK,"Rendered "+label)

func _run() -> void:
	check(Balance.load_workbook(),"Workbook loads")
	game = load(ProjectSettings.get_setting("application/run/main_scene")).instantiate()
	root.add_child(game)
	current_scene = game
	game.set_physics_process(false)
	await process_frame
	var f = game.forces
	f._units.clear()
	f._enemies.clear()
	game.production_view.production.buildings.clear()
	game.set_fog(false)
	game.altitude = 160.0
	var ids := {}
	var i := 0
	for kind: String in Models.SCENES:
		var product: String = {"howitzer":"artillery_105","heavy_howitzer":"artillery_155"}.get(kind,kind)
		var id: String = f.add_product(product,Vector2(300+(i%3)*25,265+(i/3)*28))
		ids[kind] = id
		f._units[id]["unarmed"] = true
		i += 1
	game._sync_units(0.0)
	for kind: String in ids:
		for member: Node3D in game.unit_nodes[ids[kind]].members:
			check(member.get_child(0).get_node("VehicleBody").scene_file_path == "res://assets/models/vehicles/"+kind+".glb","World loads imported "+kind)
		await capture(kind,f._units[ids[kind]].position,115.0)
	# Render the ordinary pose's shot-counter/recoil path at both turret and elevated gun mounts.
	for kind: String in ["abrams","heavy_howitzer"]:
		var unit: Dictionary = f._units[ids[kind]]
		unit["aim"] = unit.position+Vector2(20,0)
		unit["reload"] = 1.0
		unit["volleys"] = int(unit.get("volleys",0))+1
		game._sync_units(0.016)
		var visual = game.unit_nodes[ids[kind]].members[0].get_child(0)
		check(visual.muzzle.visible and visual.recoil > 0.0,"World shot counter drives muzzle and recoil: "+kind)
		await capture(kind+"-firing",unit.position,85.0)
	# Normal movement must still reach the visual wheel animation through world._pose.
	game.focus = World.to_metres(f._units[ids.miner].position)
	game.altitude = 140.0
	game._update_camera()
	var miner = game.unit_nodes[ids.miner].members[0].get_child(0)
	var before: float = miner.travelled
	f.submit_move(ids.miner,f._units[ids.miner].position+Vector2(12,0))
	check(f._units[ids.miner].destination != null,"Normal move accepted for miner")
	step(3.0)
	check(miner.travelled > before and absf(miner.wheels[0].rotation.x) > 0.01,"World movement turns imported miner wheels")
	# The same production bay constructor must show imports before deployment.
	var view = game.production_view
	var factory: String = view.production.add_building("vehicle_factory",Vector2(270,270),true)
	view.production.buildings[factory]["logistics_level"] = 3
	game.economy.gold = 10000
	game.economy.stockpiles.steel = 100
	game.economy.stockpiles.chips = 100
	view.production.buildings[factory]["stores"] = {"steel":10} # The player's factories use their own stores.
	check(view.production.queue(factory,"abrams",game.economy),"Tank queues through normal production API")
	view.sync(0.0)
	check(view.nodes[factory].bay.find_child("VehicleBody",true,false) != null,"Production bay uses imported tank")
	var saved := Save.snapshot(game)
	check(Save.restore(game,saved) == "","World restore with all imported vehicle variants")
	for kind: String in ids:
		check(game.unit_nodes[ids[kind]].members[0].get_child(0).has_node("VehicleBody"),"Restore rebuilds "+kind)
	var enemy: String = f.add_enemy_product("bmp2",Vector2(320,280))
	game._sync_units(0.0)
	check(game.enemy_nodes[enemy].members[0].get_child(0).has_node("VehicleBody"),"Hostile armor uses imported BMP")
	game.set_fog(true)
	f._visible.erase(enemy)
	game._sync_units(0.0)
	check(not game.enemy_nodes[enemy].group.visible,"Unobserved imported hostile stays hidden")
	game.altitude = 600.0
	game._update_camera()
	game._sync_units(0.0)
	await process_frame
	await process_frame
	var renderer = root.get_node("VehicleBatches")
	renderer._process(0.0)
	var live_tank = game.unit_nodes[ids.abrams].members[0].get_child(0)
	check(live_tank.batched and not live_tank.get_node("VehicleBody").visible,"Normal world switches distant armor to rigid batches")
	var hidden_enemy = game.enemy_nodes[enemy].members[0].get_child(0)
	check(not hidden_enemy.is_visible_in_tree(),"Batch renderer preserves hostile fog visibility")
	game.free()
	if failures == 0: print("PASS: all ten vehicle imports through world, miner motion, production bay, save/load and hostile visibility")
	quit(1 if failures else 0)

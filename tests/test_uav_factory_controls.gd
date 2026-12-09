extends "res://tests/test_production.gd"

func _run() -> void:
	game = load(ProjectSettings.get_setting("application/run/main_scene")).instantiate()
	root.add_child(game)
	current_scene = game
	game.set_physics_process(false)
	await process_frame
	var view = game.production_view
	var p = view.production
	game.economy.gold = 5000.0
	var id: String = p.add_building("uav_factory",Vector2(260,300),true)
	view.select(id)
	for level in [1,2]:
		await process_frame
		await process_frame
		print("LEVEL ",level," panel ",view.panel.get_global_rect()," button ",view.upgrade_button.get_global_rect()," disabled ",view.upgrade_button.disabled)
		check(view.upgrade_button.visible and not view.upgrade_button.disabled,"Factory upgrade is available")
		check(root.get_visible_rect().encloses(view.upgrade_button.get_global_rect()),"Upgrade control stays on screen")
		await snap("world-uav-level-%d.png" % level)
		await press(view.upgrade_button)
		check(Production.upgrade_remaining(p.buildings[id],"uav_level") > 0.0,"Normal mouse click queues factory upgrade")
		for i in ceili(Production.uav_upgrade_seconds(level)*60.0): game._physics_process(1.0/60.0)
		check(p.uav_level() == level+1,"Factory completes next level through normal world tick")
		check(p.buildings[id].queue.is_empty(),"Completed upgrade leaves the queue")
	check(p.uav_level() == 3,"Level 3 is unlocked")
	game.free()
	current_scene = null
	if failures == 0: print("PASS: normal UAV Factory clicks unlock Level 2 and Level 3")
	quit(1 if failures else 0)

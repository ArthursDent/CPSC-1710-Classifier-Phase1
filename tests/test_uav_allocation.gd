extends "res://tests/test_production.gd"
const Save = preload("res://world/world_save.gd")
const Match = preload("res://campaign/commander/match.gd")

func allocation_rules() -> void:
	var p := Production.new()
	var e := Economy.new()
	var id := p.add_building("uav_factory",Vector2(300,300),true)
	check(p.set_uav_allocation(id,"isr",{"medium":1}) != "","Medium output locked at Level 1")
	p.buildings[id].uav_level = 3
	check(p.set_uav_allocation(id,"isr",{"small":5,"medium":1}) == "","Mixed under-allocation accepted")
	check(p.set_uav_allocation(id,"attack",{"large":1}) == "","Attack uses its own full pool")
	var before := p.export_state()
	for rates: Dictionary in [{"small":11},{"medium":4},{"large":2},{"small":1,"large":1},{"small":-1},{"small":0.5},{"small":NAN},{"unknown":1},{"small":"1"}]:
		check(p.set_uav_allocation(id,"isr",rates) != "" and p.export_state() == before,"Invalid allocation rejected atomically: %s" % [rates])
	check(p.set_uav_allocation(id,"unknown",{}) != "","Unknown role rejected")
	p.step(60.0,null,e)
	check(e.stockpiles.uas_small_isr == 2 and e.stockpiles.uas_medium_isr == 0 and e.stockpiles.uas_large_attack == 0,"Independent mixed output after one minute")
	check(is_equal_approx(p.buildings[id].uas_small_isr_progress,0.5) and is_equal_approx(p.buildings[id].uas_medium_isr_progress,0.5) and is_equal_approx(p.buildings[id].uas_large_attack_progress,0.5),"Each size/role tracks its own fractional unit")
	p.step(60.0,null,e)
	check(e.stockpiles.uas_small_isr == 5 and e.stockpiles.uas_medium_isr == 1 and e.stockpiles.uas_large_attack == 1,"Two minutes yield exactly 5 Small + 1 Medium ISR and 1 Long Attack simultaneously")
	p.step(60.0,null,e)
	check(p.set_uav_allocation(id,"isr",{}) == "","All ISR manufacturing may be paused")
	var partial: float = p.buildings[id].uas_medium_isr_progress
	p.step(120.0,null,e)
	check(p.buildings[id].uas_medium_isr_progress == partial and e.stockpiles.uas_medium_isr == 1,"Idle pool neither advances nor banks capacity")
	check(p.set_uav_allocation(id,"isr",{"medium":1}) == "","Paused size can resume")
	p.step(60.0,null,e)
	check(e.stockpiles.uas_medium_isr == 2 and e.stockpiles.uas_small_isr == 7,"Resuming completes retained partial progress without transferring Small progress")
	var second := p.add_building("uav_factory",Vector2(340,300),true)
	check(p.uav_allocation(second,"isr") == {"small":0,"medium":0,"large":0}
		and is_equal_approx(p.uav_capacity_used(p.uav_allocation(second,"attack")),1.0),
		"Second factory starts with all Attack capacity on FPVs and no ISR output")
	p.set_uav_allocation(second,"isr",{"small":10}) # Full, so the capacity cut below leaves it over.
	p.buildings[second].build_remaining = 30
	var stock: Dictionary = e.stockpiles.duplicate()
	p.step(0.0,null,e)
	p.step(-1.0,null,e)
	p.step(NAN,null,e)
	check(e.stockpiles == stock,"Invalid delta cannot grant production")
	check(p.set_uav_allocation(second,"isr",{}) == "Under construction","Construction site cannot change manufacturing")
	# Live balance reload cannot let an existing allocation exceed its new capacity.
	Data.SETTINGS.uav_medium_per_min = 1.0
	check(p.set_uav_allocation(id,"isr",{"medium":1}) == "","Live capacity setting is used by allocation validation")
	Data.SETTINGS.uav_small_per_min = 5.0
	p.buildings[second].build_remaining = 0
	check(is_equal_approx(p.uav_rates(second,"isr").small,2.5),"Existing excessive allocation scales down after balance reload")
	check(p.set_uav_allocation(second,"isr",{"small":9}) == "" and p.uav_allocation(second,"isr").small == 9,"An allocation above newly reduced capacity can still be decreased toward its new limit")
	Data.SETTINGS.uav_small_per_min = Data.DEFAULT_SETTINGS.uav_small_per_min
	Data.SETTINGS.uav_medium_per_min = Data.DEFAULT_SETTINGS.uav_medium_per_min
	var match_state := Match.new({"record":false,"provider":preload("res://campaign/commander/scripted_commander.gd").new({})})
	for side: Production in [match_state.production,match_state.red_production]:
		var factory := side.add_building("uav_factory",Vector2(280,300),true)
		var fingerprint := match_state.state_hash()
		side.set_uav_allocation(factory,"isr",{"small":4})
		check(match_state.state_hash() != fingerprint,"Replay fingerprint notices changed manufacturing allocation")
		fingerprint = match_state.state_hash()
		side.buildings[factory].uas_small_isr_progress = 0.25
		check(match_state.state_hash() != fingerprint,"Replay fingerprint notices fractional manufacturing progress")

func _run() -> void:
	allocation_rules()
	game = load(ProjectSettings.get_setting("application/run/main_scene")).instantiate()
	game.auto_haul = false # Instant stock; logistics is covered by test_logistics_step3.
	root.add_child(game)
	current_scene = game
	game.set_physics_process(false)
	await process_frame
	var view = game.production_view
	var p: Production = view.production
	var id := p.add_building("uav_factory",Vector2(300,320),true)
	game.diplomacy.agreements["uas"] = true # UAV imports unlocked, with a full Small ISR pool to share out.
	p.set_uav_allocation(id,"isr",{"small":10})
	look_at_outpost(500)
	game._sync_units(0)
	mouse(game.screen_position(p.buildings[id].position),MOUSE_BUTTON_LEFT)
	await process_frame
	view.refresh()
	check(view.selected == id and view.uav_allocation_controls.size() == 6,"Map click opens six manufacturing controls")
	check(view.uav_allocation_controls.uas_medium_isr.plus.disabled and view.uav_allocation_controls.uas_large_attack.plus.disabled,"Locked sizes cannot receive allocation through controls")
	await press(view.uav_allocation_controls.uas_small_isr.minus)
	check(p.uav_allocation(id,"isr").small == 9 and p.uav_allocation(id,"attack").small == 10,"Normal ISR minus click leaves Attack unchanged")
	p.buildings[id].uav_level = 2
	view.refresh()
	for i in 4: await press(view.uav_allocation_controls.uas_small_isr.minus)
	await press(view.uav_allocation_controls.uas_medium_isr.plus)
	check(p.uav_allocation(id,"isr") == {"small":5,"medium":1,"large":0},"Normal clicks select the agreed mixed allocation")
	check(not view.uav_allocation_controls.uas_medium_isr.plus.disabled and view.uav_capacity_labels.isr.text.contains("83%"),"Capacity meter shows unused capacity; Medium plus stays available because it lowers Small automatically")
	p.buildings[id].uav_level = 3
	view.refresh()
	for i in 10: await press(view.uav_allocation_controls.uas_small_attack.minus)
	await press(view.uav_allocation_controls.uas_large_attack.plus)
	check(p.uav_allocation(id,"attack").large == 1 and view.uav_allocation_controls.uas_small_attack.plus.disabled,"Normal controls dedicate Attack pool to Long Range")
	for i in 60: game._physics_process(1.0) # Normal world production/economy entry point.
	var saved := Save.snapshot(game)
	var partial: float = p.buildings[id].uas_medium_isr_progress
	check(is_equal_approx(partial,0.5) and game.economy.stockpiles.uas_small_isr == 2,"Normal world advances the selected mix and its progress")
	for i in 60: game._physics_process(1.0)
	var future: Dictionary = game.economy.stockpiles.duplicate()
	var future_building: Dictionary = p.buildings[id].duplicate(true)
	check(future.uas_small_isr == 5 and future.uas_medium_isr == 1 and future.uas_large_attack == 1,"World produces both roles simultaneously at selected rates")
	check(Save.restore(game,saved) == "" and p.buildings[id].uas_medium_isr_progress == partial,"Save restores allocation and fractional progress")
	view.select(id)
	check(view.uav_allocation_controls.uas_medium_isr.rate.text == "0.5/min" and view.uav_allocation_controls.uas_large_attack.rate.text == "0.5/min","Restored controls match selected rates")
	await snap("world-uav-allocation-progress.png")
	for i in 60: game._physics_process(1.0)
	check(game.economy.stockpiles == future and p.buildings[id] == future_building,"Restored factory continues to identical output and production state")
	saved.version -= 1
	check(Save.restore(game,saved) != "","Previous development saves rejected")
	await process_frame
	await process_frame
	check(root.get_visible_rect().encloses(view.panel.get_global_rect()),"Factory controls, upgrades, team recruitment and queue fit the window")
	for controls: Dictionary in view.uav_allocation_controls.values():
		check(root.get_visible_rect().encloses(controls.plus.get_global_rect()),"Manufacturing buttons stay visible")
	await snap("world-uav-allocation.png")
	game.queue_free()
	await process_frame
	if failures == 0: print("PASS: independent mixed UAV allocations, capacity/unlocks, real factory clicks/world output, retained progress, idle pools, balance reload and deterministic save continuation")
	quit(1 if failures else 0)

extends "res://tests/test_production.gd"

# Raising Medium (or Large) output lowers smaller sizes automatically when the pool is full.
func _run() -> void:
	game = load(ProjectSettings.get_setting("application/run/main_scene")).instantiate()
	root.add_child(game)
	current_scene = game
	game.set_physics_process(false)
	await process_frame
	var view = game.production_view
	var p = view.production
	var id: String = p.add_building("uav_factory",Vector2(300,300),true)
	p.buildings[id].uav_level = 3
	p.set_uav_allocation(id,"isr",{"small":10}) # Start from a full pool.
	view.sync(0)
	view.select(id)
	view.refresh()
	var c: Dictionary = view.uav_allocation_controls
	check(p.uav_allocation(id,"isr") == {"small":10,"medium":0,"large":0},"The Small pool starts full")
	check(not c.uas_medium_isr.plus.disabled,"Medium plus is available on a full Small pool")
	await press(c.uas_medium_isr.plus)
	check(p.uav_allocation(id,"isr") == {"small":6,"medium":1,"large":0},"One Medium click lowers Small just enough: %s" % [p.uav_allocation(id,"isr")])
	check(p.uav_allocation(id,"attack") == {"small":10,"medium":0,"large":0},"The Attack pool is untouched")
	check(c.uas_small_isr.rate.text == "3.0/min" and c.uas_medium_isr.rate.text == "0.5/min","Cards show the new rates: %s / %s" % [c.uas_small_isr.rate.text,c.uas_medium_isr.rate.text])
	await press(c.uas_medium_isr.plus)
	await press(c.uas_medium_isr.plus)
	check(p.uav_allocation(id,"isr") == {"small":0,"medium":3,"large":0},"Medium can take the whole pool: %s" % [p.uav_allocation(id,"isr")])
	check(c.uas_medium_isr.plus.disabled and c.uas_small_isr.plus.disabled,"Full pool: Medium is capped and Small cannot take from a larger size")
	# Large takes from Small, then Medium.
	await press(c.uas_large_isr.plus)
	check(p.uav_allocation(id,"isr") == {"small":0,"medium":0,"large":1},"Large lowers Medium once Small is gone: %s" % [p.uav_allocation(id,"isr")])
	check(c.uas_large_isr.plus.disabled,"Large is capped at one per minute")
	# Raising Small never takes from larger sizes.
	var before: Dictionary = p.uav_allocation(id,"isr")
	check(p.raise_uav_allocation(id,"isr","small") != "" and p.uav_allocation(id,"isr") == before,"Small cannot steal from Large")
	# Explicit setting (commander orders, balance) still validates strictly.
	check(p.set_uav_allocation(id,"attack",{"small":10,"medium":1}) != "","Direct allocation over capacity is still rejected")
	game.free()
	if failures == 0: print("PASS: raising Medium/Large UAV output lowers smaller sizes automatically")
	quit(1 if failures else 0)

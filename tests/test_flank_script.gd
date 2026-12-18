extends "res://tests/test_right_drag_formation.gd"

# Left/Right Flank (Level 3, user's Formations deck, 2026-11-22): the group splits by role; the engaging half
# pins with aimed fire, a flanking quarter arcs outside enemy range and then attacks. Needs a Commander in the group.
const Formations = preload("res://campaign/formations.gd")

func _run() -> void:
	check(Formations.LEVELS.left_flank == 3 and Formations.LEVELS.right_flank == 3 and Formations.needs_commander("left_flank"),"Two Level 3 flank shapes need a Commander")
	var roles := ["infantry","infantry","infantry","infantry","cavalry","cavalry","artillery","apache","isr_drone","commander","armor"]
	var halves := Formations.flank_halves(roles)
	var flank_count := func(role: String) -> int:
		var n := 0
		for i in roles.size():
			if roles[i] == role and halves[i]: n += 1
		return n
	var flankers_total: int = halves.count(true)
	check(flankers_total == 3 and flank_count.call("infantry") == 2 and flank_count.call("cavalry") == 1,"About a quarter flank (%d of %d), by role share" % [flankers_total,roles.size()])
	var odd := Formations.flank_halves(["infantry","infantry","infantry","infantry","infantry","artillery"])
	check(odd.count(true) == 2,"Six units with an engage-only gun: two flank, four engage")
	check(Formations.flank_halves(["infantry","infantry","infantry","infantry"]).count(true) == 1 and Formations.flank_halves(["infantry","infantry"]).count(true) == 1,"Four squads send one; two still send one")
	check(flank_count.call("artillery") == 0 and flank_count.call("apache") == 0 and flank_count.call("isr_drone") == 0 and flank_count.call("commander") == 0,"Artillery, Apache, ISR and the Commander stay with the engaging half")
	var left := Formations.flank_offsets("left_flank",roles,Vector2.RIGHT,10.0)
	var right := Formations.flank_offsets("right_flank",roles,Vector2.RIGHT,10.0)
	var flanker := halves.find(true)
	var engager := halves.find(false)
	check(left[flanker].y < left[engager].y and right[flanker].y > right[engager].y,"Left flank sits to the left of the engaging line, right flank to the right")
	var four := Formations.flank_offsets("right_flank",["infantry","infantry","infantry","infantry"],Vector2.RIGHT)
	check(range(1,4).all(func(i): return four[i].is_equal_approx(four[i-1]+Vector2(0,Formations.FLANK_SPACING))),"Four squads form one close line, the flanker at its end")

	game = load(ProjectSettings.get_setting("application/run/main_scene")).instantiate()
	root.add_child(game)
	current_scene = game
	game.set_physics_process(false)
	await process_frame
	var f: Forces = game.forces
	f._units.clear()
	f._enemies.clear()
	game.set_fog(false)
	game.diplomacy.advisor_level = 2
	f.commander_best_kills = 15
	var complex_id: String = game.production_view.production.add_building("training_complex",Vector2(300,430),true)
	game.production_view.production.buildings[complex_id]["complex_level"] = 2
	check(game.formation_level() == 3 and not game.available_formations().has("left_flank") and not game.available_formations().has("right_flank"),"Even Level 3 keeps player flanking manual")
	var at := Vector2(300,330)
	var ids: Array = []
	for i in 4: ids.append(f.add_product("infantry",open_point(at+Vector2(-60,(i-1.5)*16.0))))
	var cdr: String = f.add_product("commander",open_point(at+Vector2(-70,-30)))
	ids.append(cdr)
	game.select_unit(ids[0])
	for id in ids.slice(1): game.toggle_unit(id)
	game.bind_commander_selection()
	var host := ""
	for id in ids:
		if f._units.has(id) and f._units[id].has("commander"): host = id
	check(host != "","Commander embedded")
	var foe: String = f.add_enemy_product("infantry",open_point(at+Vector2(120,0)))
	f._enemies[foe].hp = 1.0e9
	f._enemies[foe].max_hp = 1.0e9
	game.set_formation("right_flank")
	frame_at(at)
	var target := open_point(at+Vector2(10,0))
	var from: Vector2 = game.screen_position(target)
	right_drag(from,from+Vector2(0,-90))
	var record: Dictionary = f._units[host].commander
	check(game.formation == "line" and not record.has("flank"),"Right-drag cannot start an automated player flank")
	# Any of these orders ends the flank order, even when the squad holding it is not selected.
	var plan := {"side":1,"flankers":[ids[3]],"point":target,"waypoints":{},"go":false}
	var others: Array = ids.filter(func(id): return id != host and f._units.has(id))
	for id: String in others: f._units[id].sight = 400.0 # The attack click needs a seen enemy.
	f._update_observations()
	game._sync_units(0.0)
	for order: String in ["stop","move","attack","suppress","fall_back","form_up"]:
		f.set_group_script(ids,"right_flank",plan)
		game.select_unit(others[0])
		game.toggle_unit(others[1])
		match order:
			"stop":
				var key := InputEventKey.new()
				key.keycode = KEY_BACKSPACE
				key.pressed = true
				root.push_input(key,true)
			"move": game.order_to_point(open_point(at+Vector2(-40,20)))
			"attack": game.attack_at_screen(game.screen_position(f._enemies[foe].position))
			"suppress": game.suppress_at_screen(game.screen_position(f._enemies[foe].position))
			"fall_back": f.start_fall_back(others.slice(0,2),open_point(at+Vector2(-120,0)))
			"form_up": game.set_formation("line")
		check(not f._units[host].commander.has("script"),"%s to other squads ends the flank order" % order)
		f.retro_drills.clear()
		for id: String in ids:
			if f._units.has(id): f.submit_stop(id)
	f.set_group_script(ids,"right_flank",plan)
	game.select_unit(ids.filter(func(id): return f._units.has(id))[0])
	for id: String in ids.filter(func(id): return f._units.has(id)).slice(1): game.toggle_unit(id)
	record = f._units[host].commander
	for id in ids:
		if f._units.has(id):
			f._units[id].destination = null
			f._units[id].route = PackedVector2Array()
	for id in ids:
		if f._units.has(id):
			f._units[id].sight = 400.0
			f._units[id].hp = 1.0e9
			f._units[id].max_hp = 1.0e9
			# Isolate flank choreography from workbook march-speed tuning, just as
			# the sight/HP fixtures above isolate visibility and casualty timing.
			f._units[id].speed = 48.0
			f._units[id].erase("terrain_speed")
	f._update_observations()
	var enemy_reach: float = f.direct_reach(f._enemies[foe])
	var closest := INF
	var pinned := false
	var area := false
	var struck := false
	var stand := INF # Nearest a flanker stands, as a share of its range, while attacking after the arc.
	var radius := enemy_reach*1.2+15.0
	var widest := 0.0
	var flankers: Array = record.flank.flankers.duplicate()
	var lost := false
	for i in 1500:
		f.step(1.0/30)
		for id: String in flankers:
			for point: Vector2 in record.flank.waypoints.get(id,[]):
				widest = maxf(widest,point.length()) # Waypoints are offsets from the foe.
		for id: String in ids: # Before the holders die: with half the group flanking they may be the whole base of fire.
			if f._units.has(id) and not record.flank.flankers.has(id): pinned = pinned or f._units[id].get("focus","") == foe
		if record.flank.go and not lost: # The squad carrying the Commander dies once the flank is under way, then its heir.
			lost = true
			for turn in 2:
				var holder: String = host if turn == 0 else f._units.keys().filter(func(id): return f._units[id].has("orphan_script"))[0]
				f._remove_unit(holder)
				ids.erase(holder)
				flankers.erase(holder)
			var heirs: Array = f._units.keys().filter(func(id): return f._units[id].has("orphan_script"))
			check(heirs.size() == 1 and ids.has(heirs[0]),"A surviving squad of the group holds the flank order")
			record = f._units[heirs[0]].orphan_script
		for id: String in record.flank.flankers:
			if not f._units.has(id): continue
			var u: Dictionary = f._units[id]
			if not record.flank.waypoints.get(id,[]).is_empty() and u.destination != null:
				closest = minf(closest,u.position.distance_to(f._enemies[foe].position))
			if f._units[id].get("focus","") == foe:
				struck = true
				if u.destination == null and record.flank.waypoints.get(id,[]).is_empty():
					stand = minf(stand,u.position.distance_to(f._enemies[foe].position)/f.direct_reach(u))
		for id: String in ids:
			if not f._units.has(id) or record.flank.flankers.has(id): continue
			pinned = pinned or f._units[id].get("focus","") == foe
			area = area or f._units[id].has("suppress_at")
	check(pinned and not area,"The engaging part pins with aimed fire, not area fire")
	check(closest > enemy_reach,"The flankers arc outside the enemy's range (closest %d > %d)" % [closest,enemy_reach])
	check(struck,"After the arc the flankers attack, though two holders died")
	check(stand >= 0.8 and stand <= 1.0,"Flankers hold near maximum range instead of closing in (%.2f of range)" % stand)
	var settled: Array = record.flank.flankers.filter(func(id): return f._units.has(id) and f._units[id].get("focus","") == foe and f._units[id].destination == null)
	check(not settled.is_empty(),"A firing flanker completes its approach instead of retaining a permanently halted route")
	if not settled.is_empty():
		var holding: Dictionary = f._units[settled[0]]
		var held_at: Vector2 = holding.position
		var volleys := int(holding.get("volleys",0))
		for tick in 90: f.step(1.0/30.0)
		check(holding.position == held_at and holding.destination == null and int(holding.get("volleys",0)) > volleys,"The flanker keeps firing from its completed standoff position")
	check(widest > 0.0 and widest <= radius*1.05,"The flankers circle just outside reach (widest %d, radius %d)" % [widest,radius])
	var saved := Save.snapshot(game)
	check(Save.restore(game,saved) == "" and game.forces._units.values().any(func(u): return u.get("orphan_script",{}).get("script","") == "right_flank"),"Flank script survives save/load")
	f = game.forces
	f._units.clear()
	f._enemies.clear()
	var near_point: String = f.add_enemy_product("infantry",at)
	var near_flanker: String = f.add_enemy_product("infantry",at+Vector2(0,12))
	var lone: String = f.add_product("infantry",at+Vector2(0,32))
	f._units[lone].sight = 400.0
	f._update_observations()
	f._script_flank(f._units[lone],{"group":[],"flank":{"side":1,"flankers":[lone],"point":at+Vector2(-30,0),"waypoints":{},"go":true}})
	check(f._units[lone].get("focus","") == near_flanker and near_flanker != near_point,"A flanker takes the enemy nearest itself, not nearest the engage point")
	# An AI flank ends when its target dies, instead of idling the group while other enemies stand in sight.
	var ai_record := {"script":"right_flank","group":[],"flank":{"side":1,"flankers":[lone],"point":at,"target_id":near_point,"waypoints":{lone:[at+Vector2(0,60)]},"go":true}}
	f._units[lone]["orphan_script"] = ai_record
	f._units[lone]["flank_leg"] = true
	f._enemies.erase(near_point)
	f._script_flank(f._units[lone],ai_record)
	check(not ai_record.has("script") and not f._units[lone].has("flank_leg"),"An AI flank ends when its target dies")
	# An AI flank whose live target nobody sees ends after FLANK_LOST_S, instead of idling the group (woods trace 2026-12-15).
	var hidden: String = f.add_enemy_product("infantry",at+Vector2(0,-150))
	f._units[lone].sight = 30.0
	f._update_observations()
	var lost_record := {"script":"right_flank","group":[],"flank":{"side":1,"flankers":[lone],"point":at,"target_id":hidden,"waypoints":{},"go":true}}
	f._units[lone]["orphan_script"] = lost_record
	check(not f._visible.has(hidden),"The flank target is out of sight")
	for i in int(f.FLANK_LOST_S)-1: f._script_flank(f._units[lone],lost_record)
	check(lost_record.has("script"),"A target briefly out of sight keeps the flank")
	f._script_flank(f._units[lone],lost_record)
	check(not lost_record.has("script"),"An AI flank ends once its live target has been unseen for %d s" % int(f.FLANK_LOST_S))
	f._enemies.erase(hidden)
	f._units[lone].sight = 400.0
	# A flank follows a moving target: the arc leg and the anchor move with it (meeting-engagement trace 2026-12-14).
	var walker: String = f.add_enemy_product("infantry",at+Vector2(80,0))
	f._update_observations()
	var follow := {"script":"right_flank","group":[],"flank":{"side":1,"flankers":[lone],"point":at+Vector2(80,0),"target_id":walker,"waypoints":{lone:[Vector2(0,60),Vector2(40,60)]},"go":true}}
	f._units[lone]["orphan_script"] = follow
	f._script_flank(f._units[lone],follow)
	f._enemies[walker].position += Vector2(-40,0)
	f._update_observations()
	f._script_flank(f._units[lone],follow)
	check(f._units[lone].destination != null and Vector2(f._units[lone].destination).distance_to(f._enemies[walker].position+Vector2(0,60)) < 14.0 \
		and Vector2(follow.flank.point) == f._enemies[walker].position,"A flank leg is re-ordered to follow its target as it moves")
	# The AI sends 2 of 5 against a stationary defender, a quarter (1 of 5) against a target on the move (trials 2026-12-15).
	f._units.clear()
	f._enemies.clear()
	var defender: String = f.add_product("infantry",at)
	var five: Array = []
	for i in 5: five.append(f.add_enemy_product("infantry",at+Vector2(60,(i-2)*8)))
	for id: String in five: f._enemies[id].sight = 400.0
	f._update_observations()
	var flankers_of := func() -> int:
		for id: String in five:
			if f._enemies[id].has("orphan_script"): return f._enemies[id].orphan_script.flank.flankers.size()
		return -1
	check(f.start_ai_flank(five,defender,"left","red") == "" and flankers_of.call() == 2,"Against a stationary defender the AI flanks with 2 of 5")
	f.end_flank(five,"red")
	f._units[defender].destination = at+Vector2(-10,0)
	f._units[defender]["seeking_cover"] = true
	check(f.start_ai_flank(five,defender,"left","red") == "" and flankers_of.call() == 2,"A defender still walking to cover counts as stationary")
	f.end_flank(five,"red")
	check(f.start_ai_flank(five.slice(0,4),defender,"left","red") == "" and flankers_of.call() == 1,"A group under 5 (a restarted flank) keeps a quarter: 1 of 4")
	f.end_flank(five,"red")
	f._units[defender].erase("seeking_cover")
	f._units[defender]["attack_move"] = true
	check(f.start_ai_flank(five,defender,"left","red") == "" and flankers_of.call() == 1,"Against a moving target the AI flanks with 1 of 5")
	game.free()
	if failures == 0: print("PASS: Left/Right Flank split, arc and strike")
	quit(1 if failures else 0)

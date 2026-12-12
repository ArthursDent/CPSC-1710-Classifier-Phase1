extends SceneTree

# Project 1 slice 3b (planning/three-projects.md, user 2026-11-28): the scripted Red commander ported to the fronts start.
# Acceptance: a balanced Red, with Blue's armies gone, takes a Blue outpost through the world's normal take rule, aiming
# its orders at "outpost:" targets and queuing units at its hub; a turtle Red keeps its starting armies at their
# outposts; a save in mid-game reloads with the commander still running.
const Map = preload("res://shared/two_site_map.gd")
const Save = preload("res://world/world_save.gd")
const FrontsCommander = preload("res://campaign/commander/fronts_commander.gd")
const STEP := 0.05
var failures := 0
var game

func check(ok: bool, message: String) -> void:
	if not ok:
		failures += 1
		printerr("FAIL: "+message)

func _initialize() -> void:
	call_deferred("_run")

func start(personality: String) -> void:
	if game != null:
		game.queue_free()
		await process_frame
	game = load(ProjectSettings.get_setting("application/run/main_scene")).instantiate()
	game.map_options = {"site":"blue_north","template":"fronts","red":personality}
	root.add_child(game)
	current_scene = game
	game.set_physics_process(false)
	game.set_process(false)
	await process_frame
	game.auto_haul = false

# Blue's fighting units leave the map; its Bulldozer, Miner and trucks stay.
func clear_blue_armies() -> void:
	for id: String in game.forces._units.keys():
		var unit: Dictionary = game.forces._units[id]
		if not (unit.get("miner",false) or unit.get("builder",false) or unit.kind in ["delivery_truck","cargo_truck"]):
			game.forces._units.erase(id)

func near_outpost(unit: Dictionary) -> bool:
	for site: String in ["red_north","red_south"]:
		if unit.position.distance_to(game.registry.outposts[site].position) <= 90.0: return true
	return false

# Runs until `done` returns true or `seconds` of simulation pass; returns the seconds used.
func run(seconds: float, done: Callable) -> float:
	var t := 0.0
	while t < seconds and not done.call():
		game._physics_process(STEP)
		t += STEP
	return t

func balanced() -> void:
	await start("balanced")
	check(game.commander != null and game.commander.fronts_name == "balanced","--red=balanced starts a fronts commander")
	if game.commander == null: return
	var commander = game.commander
	check(commander.red_production.buildings.values().any(func(b): return b.kind == "barracks") \
		and commander.red_production.buildings.values().any(func(b): return b.kind == "vehicle_factory"),"Red's hub factories are its production")
	check(commander.red_economy.gold == game.economy.gold and commander.red_economy.income_per_minute == game.economy.income_per_minute,
		"Red starts with Blue's gold and base income")
	var seen: Dictionary = commander.observation()
	check(seen.objectives.size() == 2 and seen.objectives[0].id == "outpost:blue_north","Red aims at Blue's outposts, north first: %s" % [seen.objectives.map(func(o): return o.id)])
	check(seen.home.distance_to(game.registry.outposts.red_north.position) < 60.0,"Red stages behind its north outpost")
	check(seen.objectives.all(func(o): return o.works.size() >= 3),"Each target lists its trench and bunker cells: %s" % [seen.objectives.map(func(o): return o.works.size())])
	clear_blue_armies()
	var used := run(600.0,func(): return game.registry.outposts.blue_north.owner == "red" or game.registry.outposts.blue_south.owner == "red")
	var taken: Array = ["blue_north","blue_south"].filter(func(s): return game.registry.outposts[s].owner == "red")
	check(not taken.is_empty(),"Balanced Red takes a Blue outpost within 10 minutes (Red at %s)" % [commander._red_units().values().filter(func(u): return u.kind == "rifle").map(func(u): return u.position)])
	print("Balanced Red took %s after %d s" % [taken,roundi(used)])
	var targets: Array = commander.orders.orders.values().map(func(o): return str(o.get("target","")))
	check(targets.any(func(t): return t.begins_with("outpost:blue_")),"Red's orders name outpost targets: %s" % [targets])
	check(commander._built.red > 0 or commander.red_production.buildings.values().any(func(b): return not b.queue.is_empty()),"Red's hub produced or queued units")
	check(game.fronts_result() == "","One outpost is not the game")
	if taken == ["blue_north"]:
		run(30.0,func(): return commander.orders.orders.values().any(func(o): return o.type == "attack_objective" and o.target == "outpost:blue_south"))
		check(commander.orders.orders.values().any(func(o): return o.type == "attack_objective" and o.target == "outpost:blue_south"),"The wave presses on to the other Blue outpost")
	# A save in mid-game reloads with the commander, its orders and its economy.
	var path := OS.get_user_data_dir().path_join("test_fronts_commander.dat")
	var orders_before: int = commander.orders.orders.size()
	var gold_before: float = commander.red_economy.gold
	check(Save.save(game,path),"Fronts game with a commander saves")
	var error := Save.load_into(game,path)
	check(error == "","...and loads: %s" % error)
	var loaded = game.commander
	check(loaded != null and loaded != commander and loaded.fronts_name == "balanced","The commander comes back as balanced")
	if loaded != null:
		check(loaded.orders.orders.size() == orders_before and is_equal_approx(loaded.red_economy.gold,gold_before),"...with its orders and gold")
		check(loaded.red_production.buildings.keys().all(func(id): return game.forces._enemies.get(id) == loaded.red_production.buildings[id]),
			"...and its hub buildings are the map's enemy structures")
		var decisions: int = loaded.decision
		run(30.0,func(): return false)
		check(loaded.decision > decisions,"The reloaded commander keeps deciding")
		var pipe_cell := Vector2i(120,140)
		loaded.red_production.oil.pipes[pipe_cell] = true
		loaded.Field.sync_pipes(loaded.red_production.oil.pipes)
		var pipe_snap: Dictionary = loaded.export_live()
		loaded.restore_live(pipe_snap)
		check(loaded.Field.pipe_cells.has(pipe_cell+Vector2i(loaded.Field.FINE_BASE,0)),"Fronts restore_live keeps shared pipe_cells for vehicle pathing")
		loaded.red_production.oil.pipes.erase(pipe_cell)
		loaded.Field.sync_pipes(loaded.red_production.oil.pipes)
		var ext_snap: Dictionary = loaded.export_live()
		ext_snap["external"] = true
		ext_snap["settings"] = {"name":"free","focus":"drones"}
		ext_snap["provider_state"] = {"helper":{},"spent":0.0,"errors":0,"results":[],"last_error":"","host":"127.0.0.1","port":8765}
		ext_snap["tactics"] = {}
		loaded.restore_live(ext_snap)
		check(loaded.provider is FrontsCommander.External,"Fronts restore_live keeps an External provider")
	DirAccess.remove_absolute(path)

func turtle() -> void:
	await start("turtle")
	if game.commander == null:
		check(false,"--red=turtle starts a fronts commander")
		return
	var army: Array = game.commander._red_units().values().filter(func(u): return near_outpost(u) and u.kind in ["rifle","technical"]).map(func(u): return u.id)
	run(120.0,func(): return false)
	var stayed: Array = army.filter(func(id): return game.forces._enemies.has(id) and near_outpost(game.forces._enemies[id]))
	check(army.size() >= 8 and stayed.size() == army.size(),"Turtle keeps its starting armies at their outposts (%d of %d)" % [stayed.size(),army.size()])
	check(not game.commander.orders.orders.values().any(func(o): return o.type == "scout_area") and game.commander.provider.phase == "start","Turtle sends no ground scout before its push time")
	# hold_works (user 2026-11-28): the rifle companies at home stand in their outpost's trench and bunker.
	for site: String in ["red_north","red_south"]:
		var covers: Array = game.forces._enemies.values().filter(func(u): return u.get("kind","") == "rifle" and u.position.distance_to(game.registry.outposts[site].position) <= 20.0).map(func(u): return game.forces.cover_of(u))
		check(covers.has("Bunker") and covers.count("Trench") >= 1,"Turtle's rifles hold the %s works: %s at %s, zone %s, home %s" % [site,covers,game.forces._enemies.values().filter(func(u): return u.get("kind","") == "rifle" and u.position.distance_to(game.registry.outposts[site].position) <= 20.0).map(func(u): return [u.position,u.destination,u.get("cover")]),game.registry.outposts[site].position,game.commander.staging("red")])

# Version 1 batch fix (2026-11-28): Red's new units take ring slots round its rally point mirrored from Blue's, so the
# two sides' reinforcements stand at mirrored distances from their outposts (Red's used to stack on the point).
func rally_slots() -> void:
	await start("turtle")
	var rally: Vector2 = Vector2(1560.0,300.0) # Open ground behind red_north.
	var mirror := Vector2(2400.0-rally.x,rally.y)
	var first: Vector2 = game.rally_slot(rally,"test",{},true)
	var second: Vector2 = game.rally_slot(rally,"test",{"x":{"id":"x","position":first,"destination":null}},true)
	var blue_first: Vector2 = game.rally_slot(mirror,"test",{})
	var blue_second: Vector2 = game.rally_slot(mirror,"test",{"x":{"id":"x","position":blue_first,"destination":null}})
	check(first.distance_to(second) >= 8.0,"A second Red unit takes another slot (%s, %s)" % [first,second])
	check(is_equal_approx(second.x,2400.0-blue_second.x) and is_equal_approx(second.y,blue_second.y),"Red's slot mirrors Blue's (%s, %s)" % [second,blue_second])
	var built: Vector2 = game.commander._red_rally(rally,"test")
	check(built != rally or game.forces._enemies.values().all(func(u): return u.position.distance_to(rally) >= 8.0),"Red's factories use the ring slots (%s)" % built)

# Fronts balance (user 2026-11-29): a trade personality short of Steel buys the next legal item of its mix instead of
# stalling, but still saves for a gap short of gold; a wave counts the enemy seen at its target before it goes.
func balance_rules() -> void:
	var armor = FrontsCommander.provider_for("armor")
	var units := [{"product":"miner"},{"product":"miner"},{"product":"infantry"},{"product":"infantry"},{"product":"infantry"},{"product":"bmp2"}]
	var seen := {"own":{"units":units,"economy":{"buildings":[],"structures":[]}}}
	var legal := {"orders":[{"type":"build_unit","products":[{"product":"infantry","cost":{"gold":100}},{"product":"bmp2","cost":{"gold":300}}]}]}
	var steel := legal.merged({"unavailable":[{"type":"build_unit","product":"bradley","reason":"Needs 1 Steel"},{"type":"build_unit","product":"abrams","reason":"Needs 1 Steel"}]})
	var built: Array = armor._builds(seen,steel,[1000.0],[])
	check(not built.is_empty() and built.all(func(o): return o.product in ["infantry","bmp2"]),"Short of Steel, armor buys its legal mix: %s" % [built])
	var gold := legal.merged({"unavailable":[{"type":"build_unit","product":"bradley","reason":"Needs 1 Steel"},{"type":"build_unit","product":"abrams","reason":"Needs 900g"}]})
	check(armor._builds(seen,gold,[1000.0],[]).is_empty(),"Armor still saves for a gap short of gold")
	var stalled = FrontsCommander.provider_for("armor")
	stalled.personality.erase("fill_while_waiting")
	check(stalled._builds(seen,steel,[1000.0],[]).is_empty(),"Without fill_while_waiting the old personalities wait for Steel")
	var sent := [{"hp":100.0,"max_hp":100.0},{"hp":50.0,"max_hp":100.0},{"hp":100.0,"max_hp":100.0}]
	var reports := [{"type":"unit","kind":"rifle","position":Vector2(50,0),"age":10.0,"hp_fraction":1.0},
		{"type":"unit","kind":"technical","position":Vector2(0,60),"age":10.0,"hp_fraction":0.5},
		{"type":"unit","kind":"rifle","position":Vector2(500,0),"age":10.0,"hp_fraction":1.0},
		{"type":"unit","kind":"delivery_truck","position":Vector2(10,0),"age":10.0,"hp_fraction":1.0},
		{"type":"unit","kind":"rifle","position":Vector2(10,0),"age":900.0,"hp_fraction":1.0},
		{"type":"building","kind":"bunker","position":Vector2(0,0),"age":10.0,"hp_fraction":1.0}]
	var odds: Dictionary = armor._odds({"objectives":[{"id":"outpost:blue_north","position":Vector2.ZERO}],"reports":reports},sent)
	check(is_equal_approx(odds.own,2.5) and is_equal_approx(odds.enemy,1.5),"Odds count nearby, recent combat units by health: %s" % [odds])
	odds = armor._odds({"objectives":[{"id":"outpost:blue_north","position":Vector2.ZERO,"works":[Vector2(50,5)]}],"reports":reports},sent)
	check(is_equal_approx(odds.enemy,2.5),"A unit in the target's works counts double: %s" % [odds])
	check(armor.personality.odds == 2.0 and FrontsCommander.names().all(func(n): return FrontsCommander.FRONTS[n].odds == 2.0),"Every fronts personality waits for 2:1")
	for name: String in ["air","drone_raid"]:
		var dev = FrontsCommander.provider_for(name,"medium")
		dev.developed = true
		var tactics: Dictionary = dev.export_tactics()
		var restored_dev = FrontsCommander.provider_for(name,"medium")
		restored_dev.restore_tactics(tactics)
		check(not restored_dev.personality.mix.has("bradley"),"Developed %s restore_tactics does not inject bradley" % name)

func combined_arms_preset() -> void:
	var game = load(ProjectSettings.get_setting("application/run/main_scene")).instantiate()
	game.map_options = {"site":"blue_north","template":"fronts","red":"balanced","blue":"balanced","start":"combined_arms"}
	root.add_child(game)
	current_scene = game
	game.set_physics_process(false)
	game.set_process(false)
	await process_frame
	var c = game.commander
	for side: String in ["blue","red"]:
		var red := side == "red"
		var roster: Dictionary = game.forces._enemies if red else game.forces._units
		var counts := {}
		var equipped := 0
		var c130_loads := []
		for u: Dictionary in roster.values():
			if u.get("structure",false) or u.kind == "delivery_truck": continue
			var k: String = u.get("variant",u.kind)
			counts[k] = int(counts.get(k,0))+1
			if k == "infantry" and u.get("equipment",[]).size() >= 2: equipped += 1
			if k == "c130":
				var m := 0
				for p: Dictionary in u.get("cargo",[]): m += int(p.get("members",0))
				c130_loads.append(m)
		for req: Array in [["abrams",3],["bmp2",3],["infantry",6],["apache",2],["artillery_155",3],["mortar_60",2],["c130",2],["breacher",3],["drone_infantry",2],["uas_team_medium",2],["uas_team_large",2]]:
			check(int(counts.get(req[0],0)) == int(req[1]),"%s combined_arms %s count" % [side,req[0]])
		check(equipped == 6,"%s combined_arms infantry pre-equipped" % side)
		check(c130_loads == [24,24],"%s combined_arms C-130 paradrop loads" % side)
		check(game.forces.research[side].completed.size() == preload("res://campaign/research.gd").NODES.size(),"%s combined_arms full research" % side)
		check(not (c.red_diplomacy if red else c.blue_diplomacy).orders.is_empty(),"%s combined_arms active export" % side)
		# Forward North-lane concentration: armor/IFVs/breachers in the open lane ahead of the woods,
		# infantry/mortars/drones in flanking woods, 155 mm deployed behind the woodline within range of neutral pad.
		var north_y: float = Map.site_anchor("blue_north").y
		var neutral_pad := Map.point([1415.0,0.0])
		for u: Dictionary in roster.values():
			if u.get("structure",false) or u.get("builder",false) or u.get("miner",false) or u.get("cargo_truck",false) or u.kind == "delivery_truck" or u.get("aircraft",false): continue
			var p: String = u.get("variant",u.kind)
			check(absf(u.position.y-north_y)*Map.METRES_PER_UNIT <= 160.0,"%s %s concentrated in North lane (y_m=%.1f)" % [side,p,(u.position.y-north_y)*Map.METRES_PER_UNIT])
			var terrain := Map.terrain_at(u.position)
			if p in ["abrams","bmp2","breacher"]:
				check(terrain in ["Open","Hills"],"%s %s in open lane (%s)" % [side,p,terrain])
				var x_m: float = u.position.x*Map.METRES_PER_UNIT-Map.TRANSLATION.x
				check((x_m >= 1640.0 and x_m <= 1870.0) if red else (x_m >= 960.0 and x_m <= 1190.0),"%s %s forward in North lane (x_m=%.1f)" % [side,p,x_m])
			elif p in ["infantry","mortar_60","drone_infantry","uas_team_medium","uas_team_large"]:
				check(terrain == "Woods","%s %s in flanking forward woods (%s)" % [side,p,terrain])
			if p in ["artillery_155","mortar_60"]:
				check(is_equal_approx(float(u.get("gun_deployment",0.0)),1.0),"%s %s starts deployed" % [side,p])
			if p == "artillery_155":
				check(terrain in ["Open","Hills"] and u.position.distance_to(neutral_pad) <= float(u.get("fire_range",0.0)),"%s artillery_155 behind woodline in range of neutral pad" % side)
		check(c.staging(side).distance_to(Map.site_anchor(side+"_north"))*Map.METRES_PER_UNIT > 500.0,"%s combined_arms stages forward" % side)
	check(c.provider.personality.push_after == 0.0 and c.blue_provider.personality.push_after == 0.0,"combined_arms clears push_after delay")
	check(not c.provider.personality.get("hold_works",true) and not c.blue_provider.personality.get("hold_works",true),"combined_arms keeps woods infantry from stacking onto home")
	var b_mine := Vector2.ZERO
	var r_mine := Vector2.ZERO
	for cell: Vector2i in game.forces.field.structures:
		if game.forces.field.structures[cell] != "minefield": continue
		if game.forces.field.structure_sides.get(cell,"blue") == "blue": b_mine = game.forces.field.key_center(cell)
		else: r_mine = game.forces.field.key_center(cell)
	check(game.forces.field.mine_on_segment(b_mine-Vector2(2,0),b_mine+Vector2(2,0),"blue") == Vector2i(-1,-1),"Blue skips own mines")
	check(game.forces.field.mine_on_segment(r_mine-Vector2(2,0),r_mine+Vector2(2,0),"blue") != Vector2i(-1,-1),"Blue triggers Red mines")
	check(game.forces.field.mine_on_segment(r_mine-Vector2(2,0),r_mine+Vector2(2,0),"red") == Vector2i(-1,-1),"Red skips own mines")
	check(game.forces.field.mine_on_segment(b_mine-Vector2(2,0),b_mine+Vector2(2,0),"red") != Vector2i(-1,-1),"Red triggers Blue mines")
	c.blue_knowledge.update(game.forces,0.0)
	var obs: Dictionary = c.blue_observation()
	for sz: String in ["medium","large"]:
		var op: Dictionary = obs.own.units.filter(func(u): return u.get("drone_size","") == sz)[0]
		var res: Dictionary = c.blue_orders.execute({"type":"launch_uav","units":[op.id],"role":"isr","size":sz,"target":obs.objectives[0].id},obs,game.forces,0.0)
		check(res.status == "accepted","AI can launch %s UAV" % sz)
	# Scripted commanders engage immediately from forward staging instead of pulling back to the rear outposts.
	for _tick in 40:
		game._physics_process(0.05)
	check(c.orders.orders.values().any(func(o): return o.type == "attack_objective") and c.blue_orders.orders.values().any(func(o): return o.type == "attack_objective"),"Both scripted commanders launch immediate forward attacks")
	var saved_ca := Save.snapshot(game)
	check(Save.restore(game,saved_ca) == "" and game.commander.start_preset == "combined_arms","Save/restore retains combined_arms preset")
	check(game.commander.staging("blue").distance_to(Map.site_anchor("blue_north"))*Map.METRES_PER_UNIT > 500.0,"Restored combined_arms keeps forward staging")
	c = game.commander
	c.close()
	game.queue_free()
	await process_frame

func _run() -> void:
	create_timer(900.0).timeout.connect(func(): printerr("FAIL: timed out"); quit(2))
	check(FrontsCommander.names() == ["balanced","infantry_technical","armor","air","turtle","infantry_rush","helicopter_flank","drone_raid"],"Fronts personalities: %s" % [FrontsCommander.names()])
	balance_rules()
	await balanced()
	await turtle()
	await rally_slots()
	await combined_arms_preset()
	print("PASS test_fronts_commander" if failures == 0 else "FAILED test_fronts_commander (%d)" % failures)
	quit(0 if failures == 0 else 1)

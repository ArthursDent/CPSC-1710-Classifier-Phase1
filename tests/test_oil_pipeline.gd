extends "res://tests/test_production.gd"

const Oil = preload("res://campaign/oil_network.gd")
const Fuel = preload("res://campaign/fuel.gd")
const Save = preload("res://world/world_save.gd")

func refinery_site(p: Production, from: Vector2) -> Vector2:
	for distance in [60,80,100]:
		for direction: Vector2 in [Vector2.RIGHT,Vector2.UP,Vector2.LEFT,Vector2.DOWN]:
			var at: Vector2 = from+direction*distance
			if p.placement_error("refinery",at) == "" and not p.oil.route(Oil.cell(from),Oil.cell(at)).is_empty(): return at
	return Vector2.INF

# Finishes every waiting section, standing in for the Bulldozer in rule checks.
func lay(oil: Oil) -> void:
	var at: Array[Vector2] = []
	for cell: Vector2i in oil.sites: at.append(Oil.centre(cell))
	oil.step_construction(1000.0,at,0.1)

# Lets the world's own Bulldozer work through its queue.
func dozer_builds(limit := 600.0) -> void:
	var elapsed := 0.0
	while not game.production_view.production.oil.sites.is_empty() and elapsed < limit:
		game._physics_process(0.5)
		elapsed += 0.5

func rules() -> void:
	var a := Oil.new(42)
	var b := Oil.new(42)
	check(a.reservoirs == b.reservoirs and a.reservoirs != Oil.new(43).reservoirs,"Reservoir seed reproduces locations and another seed changes them")
	var spaced := true
	for i in a.reservoirs.size():
		for j in range(i+1,a.reservoirs.size()):
			spaced = spaced and a.reservoirs[i].position.distance_to(a.reservoirs[j].position) >= Oil.MIN_SPACING
	check(a.reservoirs.size() == 5*Oil.WELLS_PER_BASIN and spaced,"Each of five areas holds a cluster of %d wells, all at least 50 m apart (%d wells)" % [Oil.WELLS_PER_BASIN,a.reservoirs.size()])
	check(a.reservoirs.all(func(r): return World.terrain_at(r.position) == "Open" and World.passable(r.position,"technical") and not World.on_hill(r.position) and not r.known),"Five accessible lowland reservoirs start undiscovered")
	var p := Production.new()
	var bank := Economy.new()
	bank.gold = 5000.0
	var site: Dictionary = p.oil.reservoirs[0]
	check(p.placement_error("oil_well",site.position).contains("discovered"),"An unscouted reservoir does not allow a well")
	p.oil.discover({"scout":{"at":World.to_metres(site.position),"sight":10.0}})
	check(site.known and p.placement_error("oil_well",Vector2(700,120)).contains("reservoir"),"Exploration discovers oil; arbitrary open land is refused")
	var well := p.place("oil_well",site.position+Vector2(1,1),bank)
	check(well != "" and p.buildings[well].position == site.position,"Normal well placement snaps to the discovered reservoir")
	p.step(31.0)
	var at := refinery_site(p,site.position)
	check(at.is_finite(),"A reachable refinery site exists")
	if not at.is_finite(): return
	var refinery := p.place("refinery",at,bank)
	p.step(46.0)
	var fuel := Fuel.new()
	for i in 100: fuel.step(0.1,p,bank,0.0)
	check(fuel.crude_pumped == 0 and Fuel.production_per_minute(p) == 0,"Operational well and refinery without pipes produce nothing")
	var path := p.oil.route(Oil.cell(site.position),Oil.cell(at))
	var again := p.oil.route(Oil.cell(site.position),Oil.cell(at))
	again.clear()
	check(p.oil.route(Oil.cell(site.position),Oil.cell(at)) == path and p.oil._route(Oil.cell(site.position),Oil.cell(at)) == path,"A remembered route is the searched route, and a caller's copy cannot change it")
	check(path.size() > 2,"Connection uses multiple paid sections")
	var gap: Vector2i = path[path.size()/2]
	var incomplete := path.duplicate()
	incomplete.erase(gap)
	var gold: float = bank.gold
	check(p.oil.build(incomplete,bank) == "" and absf(bank.gold-(gold-incomplete.size()*Oil.section_cost())) < 0.001 and is_equal_approx(Oil.section_cost(),5.0),"Every new 5 m section costs 5g")
	check(p.oil.pipes.is_empty() and p.oil.sites.size() == incomplete.size() and not p.oil.connected(p,well),"Paid sections wait for a Bulldozer and carry nothing")
	p.oil.step_construction(1000.0,[] as Array[Vector2],0.1)
	check(p.oil.pipes.is_empty(),"No section builds itself")
	lay(p.oil)
	check(p.oil.sites.is_empty() and p.oil.pipes.size() == incomplete.size() and not p.oil.connected(p,well),"A gap disconnects supply")
	gold = bank.gold
	check(p.oil.build(path,bank) == "" and absf(bank.gold-(gold-Oil.section_cost())) < 0.001,"Connecting the gap charges only the missing section")
	check(not p.oil.connected(p,well),"An unbuilt section still breaks the line")
	lay(p.oil)
	gold = bank.gold
	check(p.oil.build(path,bank) == "" and bank.gold == gold,"Existing sections are never charged twice")
	var on_pipe: String = p.placement_error("refinery",Oil.centre(path[path.size()/2]))
	check(on_pipe == "A pipeline runs here","No building over a built pipe, where vehicles could never reach it ("+on_pipe+")")
	for i in 600: fuel.step(0.1,p,bank,0.0)
	check(fuel.fuel_made >= 5 and fuel.fuel_made <= 6 and Fuel.production_per_minute(p) == 6,"Connected supply keeps the existing 6 Fuel/min rate")
	check(is_equal_approx(fuel.crude_pumped,fuel.fuel_made*5.0+fuel.crude),"Refinery-local crude is conserved")
	var isolated := p.add_building("refinery",at+Vector2(40,40),true)
	for i in 40: fuel.step(0.1,p,bank,0.0)
	check(p.buildings[isolated].get("crude",0.0) == 0 and p.buildings[isolated].get("refining",0.0) == 0,"Disconnected refinery cannot siphon another network's crude")
	p.oil.remove(gap)
	var pumped := fuel.crude_pumped
	for i in 100: fuel.step(0.1,p,bank,0.0)
	check(fuel.crude_pumped == pumped and Fuel.production_per_minute(p) == 0,"Removing a section stops replenishment")
	var poor := Economy.new()
	poor.gold = 4.0
	var count: int = p.oil.pipes.size()
	check(p.oil.build([gap],poor) != "" and poor.gold == 4.0 and p.oil.pipes.size() == count,"Unaffordable route is atomic")
	var copy := Production.new()
	copy.import_state(p.export_state())
	check(copy.oil.export_state() == p.oil.export_state() and copy.buildings[refinery].get("crude",0) == p.buildings[refinery].get("crude",0),"Production state preserves seed, discovery, pipes and per-refinery crude")
	# Destruction invalidates the cached network immediately.
	p.oil.build([gap],bank)
	lay(p.oil)
	p.buildings.erase(well)
	check(Fuel.production_per_minute(p) == 0,"Destroyed well no longer supplies a pipe network")
	check(not p.oil.placement_error(Vector2i(-2,-100)).is_empty(),"Off-map pipe sections are rejected")
	# Independent components must neither share tanks nor connect diagonally.
	var separate := Production.new()
	var second: Dictionary = separate.oil.reservoirs[1]
	var w2 := separate.add_building("oil_well",second.position,true)
	var r2 := separate.add_building("refinery",second.position,true)
	separate.oil.build([Oil.cell(second.position)],bank)
	var w1 := separate.add_building("oil_well",site.position,true)
	var r1 := separate.add_building("refinery",site.position,true)
	separate.oil.build([Oil.cell(site.position)],bank)
	lay(separate.oil)
	check(separate.oil.components(separate).size() == 2 and Fuel.production_per_minute(separate) == 12,"Two separate well/refinery components each supply 6 Fuel/min")
	separate.buildings.erase(w2)
	var local := Fuel.new()
	for i in 100: local.step(0.1,separate,bank,0)
	check(separate.buildings[r2].get("crude",0) == 0 and separate.buildings[r1].get("crude",0) > 0 and separate.oil.connected(separate,w1),"One component cannot supply another component's refinery")
	separate.oil.pipes.clear()
	separate.oil.revision += 1
	var origin := Oil.cell(site.position)
	separate.oil.build([origin,origin+Vector2i(1,1)],bank)
	lay(separate.oil)
	check(separate.oil.components(separate).size() == 2,"Diagonal pipe sections do not connect")
	# A pipe has to reach the building: one piece under it or beside it counts, a piece 20 m off does not.
	check(Oil.tie_in(separate.buildings[w1],{origin:true}) == origin and Oil.tie_in(separate.buildings[w1],{origin+Vector2i(5,0):true}) == null,"A building connects to a pipe at its footprint only")
	# Bounds only skip footprints with no piece in them: the same tie-in, or none, as the full scan.
	var agree := true
	for dx in range(-8,9):
		for dy in range(-8,9):
			var piece := origin+Vector2i(dx,dy)
			var box := Rect2i(piece,Vector2i.ONE)
			agree = agree and Oil.tie_in(separate.buildings[w1],{piece:true},box) == Oil.tie_in(separate.buildings[w1],{piece:true})
	check(agree and Oil.tie_in(separate.buildings[w1],{origin:true},Rect2i(origin+Vector2i(40,0),Vector2i.ONE)) == null,"Bounded tie-in matches the full footprint scan")
	check(Oil.SECTION*World.METRES_PER_UNIT > 4.99 and Oil.SECTION*World.METRES_PER_UNIT < 5.01,"A pipe section is 5 m")
	var water := Oil.cell(Vector2(300,440))
	gold = bank.gold
	check(separate.oil.placement_error(water) != "" and separate.oil.build([origin,water],bank) != "" and bank.gold == gold,"Water section invalidates a whole purchase without charge")
	check(not Oil.edge_clear(Oil.cell(Vector2(280,440)),Oil.cell(Vector2(320,440))),"Link samples reject crossing the river")
	for i in range(1,path.size()):
		check(Oil.SIDES.has(path[i]-path[i-1]) and Oil.edge_clear(path[i-1],path[i]),"Routed links remain cardinal and clear of water")

func _run() -> void:
	rules()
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
	# Fresh map for the discovery check (normal starting troops may have explored).
	p.oil.reseed(0)
	var site: Dictionary = p.oil.reservoirs[0]
	var dozer: String = game.forces.add_product("bulldozer",site.position+Vector2(100,0))
	game.forces._units[dozer].sight = 1.0
	game._sync_units(0.0)
	check(not site.known and not game.oil_view.markers[site.id].visible,"Unknown oil marker is hidden in the normal world")
	game.forces._units[dozer].position = site.position+Vector2(0.5,0)
	game._sync_units(0.0)
	check(site.known and game.oil_view.markers[site.id].visible,"Exploring reveals the reservoir marker")
	game.forces._units[dozer].position += Vector2(100,0)
	game._sync_units(0.0)
	check(site.known and game.oil_view.markers[site.id].visible,"Discovered reservoir stays known after the scout leaves sight")
	game.forces._units[dozer].position = site.position+Vector2(1,0)
	game.forces._units[dozer].sight = 60.0
	game.select_unit(dozer)
	view.refresh()
	game.economy.gold = 5000
	game.focus = World.to_metres(site.position+Vector2(30,0))
	game.altitude = 380
	game._update_camera()
	await press(view.category_tabs.economy) # The Oil Well lives on the Economy tab.
	await press(view.build_buttons.oil_well)
	mouse(game.screen_position(site.position),MOUSE_BUTTON_LEFT)
	var wells: Array = p.buildings.values().filter(func(b): return b.kind == "oil_well")
	check(wells.size() == 1,"Oil Well places through the normal build card and mouse input")
	if wells.is_empty():
		game.free()
		quit(1)
		return
	p.step(31.0,[site.position],game.economy)
	var at := refinery_site(p,site.position)
	var refinery := p.add_building("refinery",at,true)
	game._sync_units(0.0)
	view.selected = ""
	game.select_unit(dozer)
	view.refresh()
	await press(view.work_buttons.pipeline)
	var gold: float = game.economy.gold
	mouse(game.screen_position(site.position),MOUSE_BUTTON_LEFT)
	view.hover(game.screen_position(at))
	check(view.placing == "pipeline" and view.pipe_preview.size() > 1,"Pipe card provides a route preview")
	mouse(game.screen_position(at),MOUSE_BUTTON_LEFT)
	var planned: int = p.oil.sites.size()+p.oil.pipes.size()
	check(planned > 2 and absf(game.economy.gold-(gold-planned*Oil.section_cost())) < 0.001,"Normal clicks charge the whole route at once")
	var planned_route: Array = view.pipe_preview
	var snapped_cell: Vector2i = view.pipe_anchor
	var off_pipe := Vector2.INF
	for offset: Vector2 in [Vector2(0,3),Vector2(0,-3),Vector2(3,0),Vector2(-3,0)]:
		var at_offset := Oil.centre(snapped_cell)+offset
		if not p.oil.sites.has(Oil.cell(at_offset)) and p.oil.snap_cell(at_offset,p.buildings) == snapped_cell:
			off_pipe = at_offset
			break
	check(off_pipe.is_finite() and not planned_route.is_empty(),"A nearby cursor snaps to the existing planned pipe")
	check(not p.oil.connected(p,wells[0].id) and not game.forces._units[dozer].get("pipe_queue",[]).is_empty(),"Nothing is connected yet; the selected Bulldozer has the route queued")
	view.cancel_placing()
	game._physics_process(0.1)
	check(game.oil_view.pipe_nodes.size() == planned,"Waiting sections are drawn")
	for i in 60: game._physics_process(0.5)
	var halfway := Save.snapshot(game)
	var waiting: int = p.oil.sites.size()
	if waiting > 0:
		p.oil.sites.clear()
		check(Save.restore(game,halfway) == "" and p.oil.sites.size() == waiting,"A save keeps the unbuilt sections")
	game.select_unit(dozer)
	dozer_builds()
	check(p.oil.sites.is_empty() and p.oil.connected(p,wells[0].id) and p.oil.pipes.size() == planned,"The Bulldozer builds the whole route and connects it")
	check(not game.forces._units[dozer].has("pipe_queue"),"The queue empties when the route is built")
	check(game.oil_view.pipe_nodes.size() == p.oil.pipes.size(),"Built sections render in the world")
	check(game.fuel.crude_pumped > 0,"World fuel entry point uses the player-built network")
	await snap("world-oil-pipeline.png")
	game.select_unit(dozer)
	view.refresh()
	await press(view.work_buttons.pipeline)
	var laid: Array = p.oil.route(Oil.cell(site.position),Oil.cell(at))
	var gap: Vector2i = laid[laid.size()/2]
	gold = game.economy.gold
	for pressed in [true,false]:
		var click := InputEventMouseButton.new()
		click.position = game.screen_position(Oil.centre(gap))
		click.button_index = MOUSE_BUTTON_LEFT
		click.pressed = pressed
		click.shift_pressed = true
		root.push_input(click,true)
	check(not p.oil.pipes.has(gap) and game.economy.gold == gold and not p.oil.connected(p,wells[0].id),"Shift-click removes the pipe without refund through normal input")
	mouse(game.screen_position(Oil.centre(gap)),MOUSE_BUTTON_LEFT)
	check(p.oil.sites.has(gap) and absf(game.economy.gold-(gold-Oil.section_cost())) < 0.001,"Click pays one section's price for the repair")
	view.cancel_placing()
	game.forces.submit_stop(dozer)
	check(not game.forces._units[dozer].has("pipe_queue") and p.oil.sites.has(gap),"Stop clears the Bulldozer's queue and leaves the paid section waiting")
	game.forces._units[dozer].position = site.position+Vector2(200,0)
	gold = game.economy.gold
	game.select_unit(dozer)
	view.refresh()
	await press(view.work_buttons.pipeline)
	mouse(game.screen_position(Oil.centre(gap)),MOUSE_BUTTON_LEFT)
	view.cancel_placing()
	check(game.economy.gold == gold and game.forces._units[dozer].get("pipe_queue",[]) == [gap],"Laying over an unbuilt section is free and sends the Bulldozer back")
	dozer_builds()
	check(p.oil.connected(p,wells[0].id),"The returning Bulldozer completes the repair")
	var saved := Save.snapshot(game)
	p.oil.pipes.clear()
	p.oil.reservoirs[0].known = false
	check(Save.restore(game,saved) == "" and p.oil.connected(p,wells[0].id) and p.oil.reservoirs[0].known,"World save restores the network and discovered oil")
	saved.version = 26
	check(Save.restore(game,saved) != "","Prior development save is rejected")
	game.start_commander_test({"duel":true,"provider":"external","port":18865,"blue_port":18866},false)
	game.spectator_mode = false
	for production in [p,game.commander.red_production]:
		check(Fuel.production_per_minute(production) == 6,"Prepared Commander base has connected fuel supply")
	game._sync_units(0)
	check(not game.oil_view.red_pipe_nodes.is_empty() and game.oil_view.red_pipe_nodes.values().all(func(node): return not node.visible),"Unseen red pipelines stay hidden")
	game.spectator_mode = true
	game._sync_units(0)
	check(game.oil_view.red_pipe_nodes.values().all(func(node): return node.visible),"Spectator sees both factions' prepared pipelines")
	game.focus = World.to_metres(Vector2(880,365))
	game.altitude = 550
	game._update_camera()
	await snap("world-oil-red-pipeline.png")
	game.free()
	if failures == 0: print("PASS: seeded lowland oil, exploration, well placement, paid pipe network, isolated tanks, disconnection, UI and save/load")
	quit(1 if failures else 0)

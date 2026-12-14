extends SceneTree

# Engineer works (2026-11-13): the Engineer Technical from its sheet, and walls,
# bunkers and minefields built by engineers (Engineer Technical or Engineer
# Infantry) on one field cell. A site builds only while an engineer stands by it.
# Costs and times are placeholders until the engineer works sheet arrives.
const Forces = preload("res://campaign/forces.gd")
const Data = preload("res://campaign/production_data.gd")
const Field = preload("res://campaign/battlefield.gd")
const World = preload("res://shared/world.gd")
var failures := 0
var game

func check(ok: bool, message: String) -> void:
	if not ok:
		failures += 1
		printerr(message)

func _initialize() -> void:
	call_deferred("_run")

# Expected damage of the projectiles in flight at `id` (accuracy model, campaign/combat.gd):
# every round at a building hits; other rounds count at the shooter's base accuracy,
# which a Level 1 company at a stationary target in the open delivers on average.
func volley_at(f, id: String) -> float:
	var total := 0.0
	for r: Dictionary in f.rounds:
		if r.target == id:
			var shooter: Dictionary = f._units.get(r.shooter,f._enemies.get(r.shooter,{}))
			total += r.per_hit*(1.0 if f._world_buildings.has(id) else Forces.Combat.accuracy(shooter))
	return total

func ticks(f: Forces, seconds: float) -> void:
	for i in roundi(seconds*60):
		f.step(1.0/60)

func theatre() -> Forces:
	var f := Forces.new()
	f.theatre = true
	return f

func open_point(near: Vector2) -> Vector2:
	for r in range(0,200,4):
		for a in 16:
			var at := near+Vector2.RIGHT.rotated(a*TAU/16)*r
			if World.passable(at,"technical") and World.passable(at,"rifle"):
				return at
	return Vector2.INF

# Centre of a free cell near `near` where `kind` may be built.
func work_spot(f: Forces, kind: String, near: Vector2, skip: Array = []) -> Vector2:
	for r in range(0,160,10):
		for a in 12:
			var center := Field.center_of(Field.cell_at(near+Vector2.RIGHT.rotated(a*TAU/12)*r))
			if f.work_error(kind,center) == "" and not skip.has(Field.cell_at(center)) and World.passable(center,"technical"):
				return center
	return Vector2.INF

func until_idle(f: Forces, id: String) -> void:
	for i in 60*60:
		if f._units[id].destination == null:
			return
		f.step(1.0/60)

func _rules() -> void:
	var spec: Dictionary = Data.PRODUCTS.engineer_technical
	check(spec.cost == 100.0 and spec.seconds == 30.0 and spec.health == 200.0 and spec.members == 4 and spec.sheet.attack == 4 and spec.sheet.shots_per_second == 1.0 and spec.sheet.range == 600 and spec.sheet.observation == 500 and spec.sheet.armor == "unarmored" and spec.sheet.armor_pen == 0 and spec.building == "vehicle_factory","Engineer Technical matches its sheet")
	check(Data.BUILDINGS.vehicle_factory.products.has("engineer_technical"),"The Vehicle Factory makes the Engineer Technical")
	check(Data.WORK_ORDER.all(func(k): return Data.WORKS[k].placeholder),"Work costs are marked as placeholders")

	var f := theatre()
	var at := open_point(Vector2(330,400))
	var et := f.add_product("engineer_technical",at)
	var unit: Dictionary = f._units[et]
	check(unit.engineer and is_equal_approx(unit.dps,12.8) and is_equal_approx(unit.fire_range,45.0) and unit.armor == 0.0,"Engineer Technical: 12.8 DPS, 45 map-unit weapon range, unarmored")
	var rifle_hit := theatre()
	var target := rifle_hit.add_product("engineer_technical",at)
	rifle_hit.add_garrison("G",at+Vector2(21,0),10000.0)
	rifle_hit._units[target].watch_direction = Vector2.RIGHT # Front-on: no flank bonus.
	ticks(rifle_hit,1.0/60)
	check(is_equal_approx(volley_at(rifle_hit,target),Forces.ENEMY_DAMAGE*0.8*0.8),"Unarmored on its sheet: takes a full rebalanced rifle volley (%.1f)" % volley_at(rifle_hit,target))

	check(f.work_error("wall",Vector2(300,-200)).contains("Stonecross"),"Works are limited to the Stonecross district")
	var plain := f.add_product("technical",open_point(at+Vector2(0,40)))
	var spot := work_spot(f,"bunker",at+Vector2(60,0))
	check(spot.is_finite(),"A bunker spot exists near the engineers")
	check(f.order_work(plain,"bunker",spot) == "Only engineers and Bulldozers build works","Ordinary units cannot build works")

	# Bunker by the Engineer Technical: builds only while it stands by.
	check(f.order_work(et,"bunker",spot) == "","Bunker ordered")
	var cell := Field.cell_at(spot)
	check(f.work_sites.has(cell) and unit.destination != null,"Site placed; the engineers drive to it")
	until_idle(f,et)
	check(unit.position.distance_to(spot) <= Forces.WORK_REACH and Field.cell_at(unit.position) != cell,"They work from just outside the cell")
	ticks(f,8.0)
	var left: float = f.work_sites[cell].remaining
	check(f.work_sites[cell].attended and absf(left-76.0) < 0.1, # Engineer Technical: half speed.
		"Building while attended: %.1f s left" % left)
	f.submit_move(et,unit.position+Vector2(-60,0))
	until_idle(f,et)
	ticks(f,5.0)
	check(not f.work_sites[cell].attended and is_equal_approx(f.work_sites[cell].remaining,left),"Paused while no engineer is there")
	check(f.order_work(et,"bunker",spot) == "","Engineers resume the same site without a new site")
	until_idle(f,et)
	ticks(f,152.2)
	check(not f.work_sites.has(cell) and f.field.structures.get(cell) == "bunker" and not unit.has("work_cell"),"Bunker completes")
	var squad := f.add_product("infantry",spot)
	ticks(f,1.0/60)
	check(f._units[squad].cover == "Bunker","An infantry squad in the bunker takes cover")
	check(f.work_error("wall",spot).contains("already has"),"No work on top of another")

	# Bunker hit points (playtest 2026-12-14): hits on the occupant cost the bunker a quarter; a builder beside it repairs.
	check(f.field.structure_sides.get(cell,"") == "blue","A finished bunker keeps its builder's side")
	f._strike_damage(f._units[squad],40.0)
	check(is_equal_approx(float(f.bunker_hp.get(cell,0.0)),Forces.BUNKER_HP-10.0),"The bunker takes 25%% of its occupant's damage (%s)" % f.bunker_hp.get(cell))
	check(not f.bunker_hostile(cell,"blue") and f.bunker_hostile(cell,"red"),"Only the other side may attack it")
	ticks(f,2.0)
	check(not f.bunker_hp.has(cell),"The Engineer Technical beside it repairs it to full")
	_bunker_attack_and_trench()

	# Engineer Infantry build a wall; it waits while someone stands in the cell.
	var sappers := f.add_product("engineer",open_point(at+Vector2(-40,60)))
	var wall_spot := work_spot(f,"wall",f._units[sappers].position+Vector2(-50,30),[cell])
	check(f.order_work(sappers,"wall",wall_spot) == "","Engineer Infantry order a wall")
	var wall_cell := Field.fine_key(wall_spot)
	var squatter := f.add_product("infantry",wall_spot)
	until_idle(f,sappers)
	ticks(f,40.5)
	check(f.work_sites.has(wall_cell) and f.work_sites[wall_cell].blocked,"A finished wall waits while a unit stands inside")
	f._units.erase(squatter)
	ticks(f,0.1)
	check(f.field.structures.get(wall_cell) == "wall" and f.add_product("infantry",wall_spot) == "","Wall completes once clear and blocks the cell")

	# Minefield: spent on the first enemy to enter.
	var mine_spot := work_spot(f,"minefield",f._units[sappers].position+Vector2(40,-40),[cell,wall_cell])
	check(f.order_work(sappers,"minefield",mine_spot) == "","Minefield ordered")
	until_idle(f,sappers)
	ticks(f,60.2)
	var mine_cell := Field.fine_key(mine_spot)
	check(f.field.structures.get(mine_cell) == "minefield","Minefield completes")
	f.add_garrison("M",mine_spot+Vector2(400,0),500.0)
	f._enemies.M.position = mine_spot
	ticks(f,1.0/60)
	check(f._enemies.M.hp <= 500.0-Forces.MINE_DAMAGE and not f.field.structures.has(mine_cell),"The first enemy in the minefield is hit and the mines are spent")

# An enemy bunker can be attacked until destroyed; any infantry tears down an enemy trench, not its own.
func _bunker_attack_and_trench() -> void:
	var g := theatre()
	var post := open_point(Vector2(330,400))
	var rifles := g.add_product("infantry",post)
	var aim := post+Vector2(20,0)
	var bunker_cell := Field.work_key("bunker",aim)
	check(g.field.place("bunker",aim,"red"),"A Red bunker stands near Blue infantry")
	check(g.submit_attack(rifles,Forces.bunker_id(bunker_cell)) == "","Infantry may be ordered to attack an enemy bunker")
	ticks(g,6.0)
	check(float(g.bunker_hp.get(bunker_cell,Forces.BUNKER_HP)) < Forces.BUNKER_HP,"Their fire damages the bunker (%s)" % g.bunker_hp.get(bunker_cell))
	g.bunker_hp[bunker_cell] = 1.0
	ticks(g,6.0)
	check(not g.field.structures.has(bunker_cell) and not g.bunker_hp.has(bunker_cell),"At zero hit points the bunker is destroyed")
	g.submit_stop(rifles)
	var piece := Field.fine_key(g._units[rifles].position+Vector2(4,0))
	g.field.structures[piece] = "trench"
	g.field.structure_sides[piece] = "blue"
	check(g.demolish_error(piece) == "Needs an engineer or Bulldozer beside it","Infantry cannot demolish their own trench")
	g.field.structure_sides[piece] = "red"
	check(g.demolish(piece) == "" and not g.field.structures.has(piece),"Infantry beside an enemy trench tear it down")

func mouse(at: Vector2, button: MouseButton) -> void:
	for pressed in [true,false]:
		var event := InputEventMouseButton.new()
		event.position = at
		event.button_index = button
		event.pressed = pressed
		root.push_input(event,true)

func step(seconds: float) -> void:
	for i in roundi(seconds*60):
		game._physics_process(1.0/60)

func _world() -> void:
	game = load(ProjectSettings.get_setting("application/run/main_scene")).instantiate()
	root.add_child(game)
	current_scene = game
	game.set_physics_process(false)
	await process_frame
	var view = game.production_view
	var forces: Forces = game.forces
	game.economy.gold = 1000.0
	game.economy.add_stock("steel",10)
	view.production.add_building("vehicle_factory",Vector2(222,315),true) # The start has only a Construction Center.

	# Vehicle Factory: eight products still fit beside the queue.
	var factory: Dictionary = view.production.buildings.values().filter(func(b): return b.kind == "vehicle_factory")[0]
	view.select(factory.id)
	view.queue_product("engineer_technical")
	await process_frame
	await process_frame
	check(view.product_buttons.has("engineer_technical") and view.product_buttons.engineer_technical.icon != null,"Engineer Technical card with an icon")
	check(Rect2(Vector2.ZERO,root.get_visible_rect().size).encloses(view.panel.get_global_rect()),"Eight cards and the queue fit the window: %s" % view.panel.get_global_rect())
	step(30.5)
	var engineers: Array = forces.snapshot_for("blue").filter(func(u): return u.get("variant","") == "engineer_technical")
	check(engineers.size() == 1 and game.unit_nodes.has(engineers[0].id),"Engineer Technical deployed after 30 s")
	var et: String = engineers[0].id

	# Selecting it opens the works bar. The open factory panel covers the lower
	# screen, so frame the engineers in the open map above it, as a player would.
	game.focus = World.to_metres(forces._units[et].position)
	game.altitude = 420.0
	game._update_camera()
	var above_panel := Vector2(root.get_visible_rect().size.x*0.5,view.panel.get_global_rect().position.y*0.5)
	game.focus += game.screen_to_ground(game.screen_position(forces._units[et].position))-game.screen_to_ground(above_panel)
	game._update_camera()
	game._sync_units(0.0)
	var et_screen: Vector2 = game.screen_position(forces._units[et].position)
	check(not view.panel.get_global_rect().has_point(et_screen),"Engineers framed clear of the open panel: %s" % et_screen)
	mouse(et_screen,MOUSE_BUTTON_LEFT)
	await process_frame
	await process_frame
	check(game.selected_id == et and view.mode() == "engineer" and view.panel.visible,"Clicking the Engineer Technical opens the works bar (selected '%s', mode %s)" % [game.selected_id,view.mode()])
	if view.work_buttons.keys() != ["wall","trench","bunker","minefield"]:
		check(false,"Works bar: Wall, Trench, Bunker, Minefield (got %s); later world checks skipped" % [view.work_buttons.keys()])
		return
	check(view.work_buttons.values().all(func(b): return b.icon != null),"Works bar cards have icons")
	check(view.work_buttons.wall.text == "Wall\n1.5g · 2.4s\nper 5 m" and view.work_buttons.bunker.text == "Bunker\n100g · 80s" and view.work_buttons.minefield.text == "Minefield\n3g · 3.6s\nper 5 m","Cards show placeholder costs and times")

	# Carry a grey bunker, with fine placement inside its reserved cell.
	view.begin_placing("bunker")
	check(view.placing == "bunker" and view.ghost_work != null and not view.ghost_body.visible,"The engineers pick up a grey bunker")
	var spot := work_spot(forces,"bunker",forces._units[et].position+Vector2(70,0))
	var off_centre := spot+Vector2(6,-4)
	view.hover(game.screen_position(off_centre))
	check(view.ghost.visible and Vector2(view.ghost.position.x,view.ghost.position.z).distance_to(World.to_metres(forces.work_position("bunker",off_centre))) < 0.5,"Ghost uses the fine bunker placement position")
	check(view.ghost_footprint.material_override.albedo_color.g > 0.8,"Footprint is green on a free cell")
	var gold: float = game.economy.gold
	mouse(game.screen_position(off_centre),MOUSE_BUTTON_LEFT)
	var cell := Field.cell_at(spot)
	check(forces.work_sites.has(cell) and is_equal_approx(game.economy.gold,gold-100.0) and view.placing == "" and game.selected_id == et,"Click places the site, charges 100g once, and keeps the engineers selected")
	game._sync_units(0.0)
	check(view.work_nodes.has(cell) and view.work_nodes[cell].site and view.work_nodes[cell].root.scale.y < 0.3,"Site is drawn low and grey")
	check(view._works_under("barracks",spot) != "","Buildings cannot go over engineer works")
	var travel := 0.0
	while forces.work_sites.has(cell) and travel < 240.0:
		step(1.0)
		travel += 1.0
	check(forces.field.structures.get(cell) == "bunker" and view.work_nodes.has(cell) and not view.work_nodes[cell].site,"Bunker built and drawn (%d s)" % travel)

	# Occupy it (user, 2026-11-14): right-click the bunker with an infantry company selected.
	var occupant: String = forces.add_product("infantry",open_point(Field.center_of(cell)+Vector2(-45,25)))
	var plain_range: float = forces._units[occupant].fire_range
	game.select_unit(occupant)
	game.focus = World.to_metres(Field.center_of(cell))
	game.altitude = 300.0
	game._update_camera()
	game._sync_units(0.0)
	mouse(game.screen_position(Field.center_of(cell)+Vector2(6,-5)),MOUSE_BUTTON_RIGHT)
	var walk := 0.0
	while forces._units[occupant].destination != null and walk < 60.0:
		step(0.5)
		walk += 0.5
	step(0.1)
	var inside: Dictionary = forces._units[occupant]
	check(Field.cell_at(inside.position) == cell and forces.in_bunker(inside),"Right-clicking the bunker moves the company into it (%s)" % inside.cover)
	check(forces.armor_of(inside) == Forces.BUNKER_ARMOR and inside.get("armor",0.0) == 0.0,"Inside, the company takes the bunker's medium armor")
	check(is_equal_approx(forces.bunker_range_bonus(inside),0.1*plain_range),"Inside, its bunker range bonus is +10%% of %.1f" % plain_range)
	check(Forces.Combat.COVER.Bunker == 0.75,"Bunker cover cuts the hit chance and the suppression it receives by 75%")
	var out_at := Vector2.INF
	for k in 12: # A spot whose screen point is not under the command bar or minimap.
		var candidate := open_point(Field.center_of(cell)+Vector2.from_angle(TAU*k/12.0)*40.0)
		var screen: Vector2 = game.screen_position(candidate)
		if Field.cell_at(candidate) != cell and get_root().get_visible_rect().has_point(screen) and not game.hud.find_children("*","Control",true,false).any(func(c): return c.is_visible_in_tree() and c.mouse_filter == Control.MOUSE_FILTER_STOP and c.get_global_rect().has_point(screen)):
			out_at = candidate
			break
	mouse(game.screen_position(out_at),MOUSE_BUTTON_RIGHT)
	step(0.1)
	check(not forces.in_bunker(forces._units[occupant]) and forces.armor_of(forces._units[occupant]) == 0.0 and forces.bunker_range_bonus(forces._units[occupant]) == 0.0,"A move order takes it out and the bonuses end")
	forces._units.erase(occupant)
	game.select_unit("")

	# A second site survives save and load.
	var wall_spot := work_spot(forces,"wall",forces._units[et].position+Vector2(-40,50),[cell])
	check(forces.order_work(et,"wall",wall_spot) == "","Wall ordered")
	check(game.save_game("user://test_works_save.dat") and game.load_game("user://test_works_save.dat"),"Save and load with a work site")
	check(game.forces.work_sites.has(Field.fine_key(wall_spot)) and game.forces.field.structures.get(cell) == "bunker","Site and bunker restored")
	game._sync_units(0.0)
	check(game.production_view.work_nodes.has(Field.fine_key(wall_spot)) and game.production_view.work_nodes.has(cell),"Works redrawn after load")
	DirAccess.remove_absolute(ProjectSettings.globalize_path("user://test_works_save.dat"))

	if "render" in OS.get_cmdline_user_args():
		# One of each for the screenshot: the bunker, a wall site, a finished wall and a minefield.
		var finished := work_spot(game.forces,"wall",spot+Vector2(0,-40),[cell,Field.cell_at(wall_spot)])
		game.forces.field.structures[Field.cell_at(finished)] = "wall"
		var mines := work_spot(game.forces,"minefield",spot+Vector2(45,10),[cell,Field.cell_at(wall_spot),Field.cell_at(finished)])
		game.forces.field.structures[Field.cell_at(mines)] = "minefield"
		game.set_fog(false)
		view = game.production_view
		view.selected = ""
		game.select_unit(et)
		view.begin_placing("minefield")
		game.focus = World.to_metres(spot+Vector2(10,25))
		game.altitude = 330.0
		game._update_camera()
		game._sync_units(0.0)
		var carry := work_spot(game.forces,"minefield",spot+Vector2(-45,15),[cell,Field.cell_at(wall_spot),Field.cell_at(finished),Field.cell_at(mines)])
		view.hover(game.screen_position(carry))
		for i in 8:
			await process_frame
		await RenderingServer.frame_post_draw
		check(root.get_texture().get_image().save_png("res://planning/media/world-engineer-works.png") == OK,"Rendered world-engineer-works.png")
	game.free()
	current_scene = null
	await process_frame

func _run() -> void:
	_rules()
	await _world()
	if failures == 0:
		print("PASS: Engineer Technical sheet, works built only while attended, bunker cover, wall blocking, minefield, works bar, grey ghost, save and load")
	quit(1 if failures else 0)

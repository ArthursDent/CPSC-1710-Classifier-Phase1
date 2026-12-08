extends SceneTree

# Playtest batch of 2026-11-26 through the normal world: road times and speed, builder pace, bridge span and turn,
# marching inside a trench, the truck wood, the stranded Bulldozer, raider pace, hover labels, aprons and water.
const Field = preload("res://campaign/battlefield.gd")
const Forces = preload("res://campaign/forces.gd")
const Breaching = preload("res://campaign/breaching.gd")
const Diplomacy = preload("res://campaign/diplomacy.gd")
const Landforms = preload("res://shared/landforms.gd")

var failures := 0
var game
var f

func check(ok: bool, message: String) -> void:
	if not ok:
		failures += 1
		printerr("FAIL: "+message)

func _initialize() -> void:
	call_deferred("_run")

func _run() -> void:
	create_timer(300.0).timeout.connect(func(): quit(2))
	game = load(ProjectSettings.get_setting("application/run/main_scene")).instantiate()
	root.add_child(game)
	current_scene = game
	game.set_physics_process(false)
	await process_frame
	f = game.forces
	f._enemies.clear()
	var view = game.production_view
	var open := Vector2(330,230)

	# Roads go anywhere dry; woods take twice and mountains three times as long; open ground becomes Road.
	var wood := Vector2(62,325)
	check(Field.terrain_at(wood) == "Woods","The western wood covers the trucks' way (%s)" % Field.terrain_at(wood))
	var path_woods := 0
	for i in 213:
		if Field.terrain_at(Diplomacy.ROAD_ENTRY.lerp(Vector2(212,333),i/212.0)) == "Woods": path_woods += 1
	check(path_woods >= 60,"About 300 m of the supply route is forest (%d map units)" % path_woods)
	var base: float = Forces.road_time_scale(open)
	check(base == 1.0 and Forces.road_time_scale(wood) == 2.0 and Forces.road_time_scale(Vector2(500,30)) == 3.0,"Road time scales 1 / 2 / 3")
	check(f.work_error("road",open) == "" and f.work_error("road",wood) == "","Open ground and forest take a road")
	check(f.work_error("road",Vector2(500,480)) != "" or Landforms.kind_at(Vector2(500,480)) != "River","No road on a river")
	Field.road_cells[Field.fine_key(wood)] = true
	check(Field.terrain_at(wood) == "Road","A finished piece in the wood is Road")

	# A truck takes the road laid beside its straight line.
	Field.road_cells.clear()
	for x in range(0,110): Field.road_cells[Field.fine_key(Vector2(x*1.0+15.0,298.0))] = true
	var preferred: PackedVector2Array = f.field.road_preferred_route(Vector2(5,303),Vector2(212,333))
	check(not preferred.is_empty() and Array(preferred).any(func(p: Vector2) -> bool: return absf(p.y-298.0) < 2.0),"The truck route bends onto the road: %s" % [preferred])
	Field.road_cells.clear()

	# Bulldozer full speed, engineer vehicle half, engineer infantry a quarter.
	var done := {}
	for entry: Array in [["bulldozer",1.0],["engineer_technical",0.5],["engineer",0.25]]:
		var id: String = f.add_product(entry[0],open)
		var cell := Field.fine_key(open+Vector2(0,3))
		f.work_sites[cell] = f._new_site("wall",cell,Field.key_center(cell))
		var before: float = f.work_sites[cell].remaining
		f._step_works(0.1)
		done[entry[0]] = before-f.work_sites[cell].remaining
		check(is_equal_approx(done[entry[0]],0.1*entry[1]),"%s builds at %d%% (%f)" % [entry[0],entry[1]*100,done[entry[0]]])
		f.work_sites.erase(cell)
		f._units.erase(id)

	# Bridges: at most 100 m, and the player can turn them.
	check(Breaching.LONGEST == 20,"A bridge spans at most 100 m")
	var breacher: String = f.add_product("breacher",Vector2(330,350))
	var river := Vector2.INF
	for y in range(400,520):
		if Landforms.kind_at(Vector2(330,y)) == "River":
			river = Vector2(330,y+4)
			break
	var north_south: Dictionary = Breaching.plan(f,f._units[breacher],river,Vector2i.DOWN)
	var east_west: Dictionary = Breaching.plan(f,f._units[breacher],river,Vector2i.RIGHT)
	check(north_south.get("type","") == "river" and north_south.heading.x == 0,"North-south span across the river: %s" % [north_south])
	check(east_west.has("error"),"An east-west span along the river is too long: %s" % [east_west])
	game.select_unit(breacher)
	game.begin_order("breach")
	check(view.rotate_work() and view.breach_axis != Vector2i.ZERO,"R turns the bridge while the order is armed")
	game.cancel_order()

	# Infantry march inside a trench network and keep its cover.
	var start := Field.fine_key(Vector2(300,230))
	var pieces: Array[Vector2i] = []
	for i in 8: pieces.append(start+Vector2i(i,0))
	for i in range(1,5): pieces.append(start+Vector2i(7,i))
	for piece in pieces: f.field.structures[piece] = "trench"
	var squad: String = f.add_product("infantry",Field.key_center(pieces[0]))
	var goal := Field.key_center(pieces[-1])
	check(f.submit_move(squad,goal),"Order along the trench")
	var unit: Dictionary = f._units[squad]
	var stayed := true
	var covered := true
	for i in 600:
		f.step(0.1)
		stayed = stayed and f.field.piece_at(unit.position) == "trench"
		covered = covered and f.cover_of(unit) == "Trench"
		if unit.destination == null: break
	check(unit.position.distance_to(goal) < 0.5 and stayed and covered,"The company turns the corner inside the trench in cover (%s, %s, %s)" % [unit.position.distance_to(goal),stayed,covered])
	f._units.erase(squad)
	for piece in pieces: f.field.structures.erase(piece)

	# A Bulldozer left just inside a mountain edge can still be ordered out and drives out.
	var dozer: String = f.add_product("bulldozer",Vector2(430,90))
	var stuck: Dictionary = f._units[dozer]
	stuck.position = Vector2(444.8465,73.9)
	check(not Field.passable(stuck.position,"technical"),"The saved spot is impassable ground")
	check(f.submit_move(dozer,Vector2(430,90)),"It accepts a move order")
	for i in 400:
		f.step(0.1)
		if stuck.destination == null: break
	check(stuck.position.distance_to(Vector2(430,90)) < 1.0,"It drives out (%s)" % stuck.position)

	# Theatre raiders march at friendly infantry pace.
	var friend: String = f.add_product("infantry",open)
	check(f.raid(true),"Armored raid starts")
	var raiders: Array = f._enemies.values().filter(func(e: Dictionary) -> bool: return e.get("raider",false) and e.kind == "rifle")
	check(not raiders.is_empty() and raiders.all(func(e: Dictionary) -> bool: return is_equal_approx(e.speed,f._units[friend].speed)),"Raider riflemen are no faster than ours")

	# Vehicle Factory builds the Breaching Vehicle; it forms up beside EW.
	check(Forces.Formations.role_of({"variant":"breacher","kind":"technical"}) == Forces.Formations.role_of({"variant":"ew_vehicle","kind":"technical"}),"Breaching Vehicle and EW share a formation role")

	# Water, square aprons and hover-only building names.
	check(game.get_node_or_null("Water") != null,"Rivers carry a blue water sheet")
	var building: Dictionary = view.production.buildings.values()[0]
	view.sync(0.0)
	var pad: Rect2 = view.pad_rect_m(building)
	check(is_equal_approx(pad.size.x,pad.size.y) and pad.size.x < 60.0,"A small square apron (%s)" % pad.size)
	var label: Label3D = view.nodes[building.id].label
	game.focus = World.to_metres(building.position)
	game.altitude = 300.0
	game._update_camera()
	game.hover_probe = Vector2(5,400)
	game._update_hover()
	check(not label.visible,"No name without the mouse")
	game.hover_probe = game.camera.unproject_position(game.ground(building.position))
	f._units.clear()
	game._sync_units(0.0)
	game._update_hover()
	check(label.visible,"The name shows under the mouse")

	game.free()
	if failures == 0: print("PASS: roads, builder pace, short turnable bridges, trench march, truck wood, unstuck vehicle, raid pace, water, aprons and hover names")
	quit(1 if failures else 0)

const World = preload("res://shared/world.gd")

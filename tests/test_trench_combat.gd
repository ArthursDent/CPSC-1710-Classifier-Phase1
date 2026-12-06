extends SceneTree

const Field = preload("res://campaign/battlefield.gd")
const World = preload("res://shared/world.gd")
const Models = preload("res://world/defensive_models.gd")
var failures := 0
var game

func check(ok: bool, message: String) -> void:
	if not ok:
		failures += 1
		printerr("FAIL: ",message)

func _initialize() -> void:
	call_deferred("_run")

# Sides of a piece where the drawn channel runs on past the piece's own edge.
func open_sides(cell: Vector2i) -> Array:
	var net = game.production_view.trench_net
	var centre := World.to_metres(Field.key_center(cell))
	return [Vector2i.LEFT,Vector2i.RIGHT,Vector2i.UP,Vector2i.DOWN].filter(func(side: Vector2i) -> bool:
		return net.distance(centre+Vector2(side)*(net.HALF+1.0)) <= net.HALF)

func shown(id: String, roster: Dictionary) -> Array:
	return roster[id].members.filter(func(m: Node3D) -> bool: return m.visible)

func _run() -> void:
	game = load(ProjectSettings.get_setting("application/run/main_scene")).instantiate()
	root.add_child(game)
	current_scene = game
	game.set_physics_process(false)
	await process_frame
	var f = game.forces
	var view = game.production_view
	f._enemies.clear()
	game.set_fog(false)
	f.field.structures.clear()
	f.field.structure_positions.clear()
	f.work_sites.clear()

	# Every connection pattern: the continuous channel runs on toward the connected neighbours only.
	var base := Field.fine_key(Vector2(330,380))
	var sides := [Vector2i.LEFT,Vector2i.RIGHT,Vector2i.UP,Vector2i.DOWN]
	for ports in 16:
		f.field.structures.clear()
		f.field.structures[base] = "trench"
		var wanted := []
		for side in 4:
			if ports & (1 << side):
				f.field.structures[base+sides[side]] = "trench"
				wanted.append(sides[side])
		wanted.sort()
		view._sync_works()
		var opened := open_sides(base)
		opened.sort()
		check(opened == wanted or (ports == 0 and opened == [Vector2i.LEFT,Vector2i.RIGHT]),"Ports %d open toward the neighbours (got %s)" % [ports,opened])
		check(view.work_nodes[base].root.get_child_count() == 0 and view.trench_net.nodes.size() == view.openings.pieces.size(),"Ports %d: the network draws every opened cell" % ports)

	# A six-piece line: openings, levelled floor, soldiers down inside at normal size.
	f.field.structures.clear()
	var line: Array[Vector2i] = []
	for i in 12: line.append(base+Vector2i(i,0))
	for cell in line: f.field.structures[cell] = "trench"
	view._sync_works()
	check(view.openings.pieces.size() == 14*3,"The line and its banks open the ground: %d cells" % view.openings.pieces.size())
	check(open_sides(line[0]) == [Vector2i.RIGHT] and open_sides(line[-1]) == [Vector2i.LEFT] and open_sides(line[5]) == [Vector2i.LEFT,Vector2i.RIGHT],"A line has closed ends and an open middle")
	var near := World.to_metres(Field.key_center(line[5]))
	check(view.trench_net.distance(near+Vector2(0,view.trench_net.HALF-0.1)) <= view.trench_net.HALF and view.trench_net.HALF*2.0 >= 7.0,"The channel is 7 m wide, wider than a 5 m piece")

	var squad: Dictionary = f._units.values().filter(func(u): return u.kind == "rifle")[0]
	for unit: Dictionary in f._units.values():
		if unit != squad: unit.position = Vector2(100,100)
		unit.destination = null
	squad.position = Field.key_center(line[2])
	f.add_garrison("E-TRENCH",Field.key_center(line[9]),300.0)
	var enemy: Dictionary = f._enemies["E-TRENCH"]
	f._update_cover()
	f._update_observations()
	game.focus = World.to_metres(Field.key_center(line[5]))
	game.altitude = 60.0
	game._update_camera()
	game._sync_units(0.0)
	var blue := shown(squad.id,game.unit_nodes)
	var red := shown(enemy.id,game.enemy_nodes)
	check(blue.size() >= 6 and red.size() >= 6,"Both companies stand in the trench (%d, %d)" % [blue.size(),red.size()])
	var floor_y: float = view.work_nodes[line[2]].root.position.y+view.TRENCH_FLOOR
	check(is_equal_approx(view.DefensiveModels.OCCUPANT_SCALE,game.UNIT_VISUAL_SCALE*game.INFANTRY_SCALE),"Works are drawn at the infantry's drawn size")
	check(blue.all(func(m: Node3D) -> bool: return m.scale == Vector3.ONE*game.UNIT_VISUAL_SCALE and absf(m.global_position.y-floor_y-0.02) < 0.7),"Soldiers keep their field size, down in the deepened channel")
	var overlap := blue.any(func(a: Node3D) -> bool: return red.any(func(b: Node3D) -> bool: return a.global_position.distance_to(b.global_position) < 0.5))
	check(not overlap,"Friend and foe do not share a place")

	# Combat between the two companies inside the network.
	check(f.cover_of(squad) == "Trench" and f.cover_of(enemy) == "Trench","Both sides get Trench cover")
	var blue_hp: float = squad.hp
	var red_hp: float = enemy.hp
	for i in 200:
		f.step(0.1)
		if squad.hp < blue_hp and enemy.hp < red_hp: break
	check(squad.hp < blue_hp and enemy.hp < red_hp,"Trench infantry fire on each other (%s/%s, %s/%s)" % [squad.hp,blue_hp,enemy.hp,red_hp])
	game._sync_units(0.1)

	# Infantry can walk into trench pieces, including toward the enemy.
	f._enemies.clear()
	squad.hp = squad.max_hp
	var goal: Vector2 = Field.key_center(line[10])
	check(f.submit_move(squad.id,goal),"A company can be ordered along the trench")
	for i in 600:
		f.step(0.1)
		if squad.destination == null: break
	check(squad.position.distance_to(goal) < 0.5 and f.cover_of(squad) == "Trench","It arrives inside and takes cover")
	squad.destination = squad.position+Vector2(0,8) # A march that leaves the trench.
	squad.route = PackedVector2Array([squad.destination])
	for i in 30:
		f.step(0.05)
		if squad.has("trench_climb_remaining"): break
	game._sync_units(0.0)
	check(squad.has("trench_climb_remaining") and not view.trench_slots.has(squad.id) and shown(squad.id,game.unit_nodes)[0].scale == Vector3.ONE*game.UNIT_VISUAL_SCALE,"A climbing company is exposed and drawn on the field")

	f.field.structures.clear()
	view._sync_works()
	check(view.openings.pieces.is_empty() and not game.terrain.material.shader_override_enabled,"Removing the trench closes the ground")
	game.free()
	if failures == 0: print("PASS: connected trench modules open the ground; infantry of both sides stand and fight inside")
	quit(1 if failures else 0)

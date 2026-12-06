extends SceneTree

const Field = preload("res://campaign/battlefield.gd")
const World = preload("res://shared/world.gd")
const Save = preload("res://world/world_save.gd")
var failures := 0

func check(ok: bool, message: String) -> void:
	if not ok:
		failures += 1
		printerr("FAIL: ",message)

func _initialize() -> void:
	call_deferred("_run")

func _run() -> void:
	var game = load(ProjectSettings.get_setting("application/run/main_scene")).instantiate()
	root.add_child(game)
	current_scene = game
	game.set_physics_process(false)
	await process_frame
	var f = game.forces
	var view = game.production_view
	f.field.structures.clear()
	f.field.structure_positions.clear()
	f.work_sites.clear()
	view._sync_works()
	check(view.openings.squares.is_empty() and not game.terrain.material.shader_override_enabled,"No bunker: no opening and the stock terrain shader")

	var cell := Field.cell_at(Vector2(330,380))
	var centre: Vector2 = f.field.center_of(cell)
	var at := World.to_metres(centre)
	var offsets := [Vector2(-7.4,-7.4),Vector2(7.4,-7.4),Vector2(-7.4,7.4),Vector2(7.4,7.4),Vector2.ZERO]
	var heights := func() -> Array: return offsets.map(func(c: Vector2) -> float: return game.height_at(at+c))
	var before: Array = heights.call()

	f.work_sites[cell] = {"kind":"bunker","position":centre,"remaining":5.0,"attended":false,"side":"blue"}
	view._sync_works()
	check(view.openings.squares.is_empty(),"A bunker under construction opens nothing")
	check(heights.call() == before,"A bunker under construction leaves the ground alone")

	f.work_sites.erase(cell)
	f.field.structures[cell] = "bunker"
	f.field.structure_positions[cell] = centre
	view._sync_works()
	var model: Node3D = view.work_nodes[cell].root
	check(model.find_child("BK_Roof",true,false) != null and model.find_child("BK_Shell",true,false) != null,"Finished bunker uses the dug-in model")
	check(view.openings.squares.size() == 1 and view.openings.squares[0] == Vector4(at.x,at.y,view.BUNKER_HALF,0.0),"One opening the size of the drawn bunker sits on it")
	var shader: Shader = game.terrain.material.shader_override
	check(game.terrain.material.shader_override_enabled and shader != null and shader.code.contains("opening_squares"),"Terrain shader carries the opening test")
	var level: float = game.height_at(at)
	check(heights.call().all(func(h: float) -> bool: return absf(h-level) < 0.02),"Ground is level across the whole opening")
	check(absf(model.position.y-level) < 0.02,"Bunker stands on the levelled ground")

	check(Save.restore(game,Save.snapshot(game)) == "","Save/load with a bunker")
	view = game.production_view
	view._sync_works()
	check(view.openings.squares.size() == 1,"Load restores the opening")

	game.forces.field.structures.erase(cell)
	game.forces.field.structure_positions.erase(cell)
	view._sync_works()
	check(view.openings.squares.is_empty() and not game.terrain.material.shader_override_enabled,"Destroyed bunker closes the ground and drops the override")
	check(heights.call() == before,"Destroyed bunker gives the slope back")
	game.free()
	if failures == 0: print("PASS: finished bunkers use the dug-in model, level and open the terrain, and give it back")
	quit(1 if failures else 0)

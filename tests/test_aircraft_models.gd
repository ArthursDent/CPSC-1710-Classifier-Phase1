extends SceneTree

const Models = preload("res://world/aircraft_models.gd")
const World = preload("res://shared/world.gd")
var failures := 0

func check(ok: bool, message: String) -> void:
	if not ok:
		failures += 1
		printerr(message)

func _initialize() -> void:
	call_deferred("run")

func run() -> void:
	for kind: String in Models.VARIANTS:
		var model = Models.build(kind)
		var second = Models.build(kind)
		var hostile = Models.build(kind,true)
		root.add_child(model)
		root.add_child(second)
		root.add_child(hostile)
		var body: Node3D = model.get_node("Airframe")
		check(body.transform.basis.z.is_equal_approx(Vector3.FORWARD),kind+" export faces world -Z")
		var meshes := body.find_children("*","MeshInstance3D",true,false)
		check(meshes.size() == {"apache":4,"chinook":3,"f18":1,"c130":6}[kind],kind+" uses exported meshes")
		var marking: MeshInstance3D = model.get_node("TeamMarking")
		check(marking.material_override == second.get_node("TeamMarking").material_override,"Team paint shared between units")
		check(marking.material_override != hostile.get_node("TeamMarking").material_override,"Enemy marking differs")
		var mesh: MeshInstance3D = meshes[0]
		var other: MeshInstance3D = hostile.get_node("Airframe").find_child(str(mesh.name),true,false)
		check(mesh.mesh == other.mesh and mesh.material_override == null,"Friendly/hostile atlas remains shared")
		if kind != "f18":
			var player: AnimationPlayer = model.rotor_animation
			check(player != null and player.current_animation == "Animation",kind+" rotor clip ready")
			var pivot_name: String = {"apache":"AH_MainRotor","chinook":"CH_FrontRotor","c130":"HC_Prop1"}[kind]
			var pivot: Node3D = body.find_child(pivot_name,true,false)
			var second_pivot: Node3D = body.find_child({"apache":"AH_TailRotor","chinook":"CH_RearRotor","c130":"HC_Prop4"}[kind],true,false)
			var initial := pivot.transform
			var second_initial := second_pivot.transform
			model.animate(0.1,false)
			check(pivot.transform.is_equal_approx(initial),kind+" landed rotors stop")
			check(second_pivot.transform.is_equal_approx(second_initial),kind+" landed second rotor stops")
			model.animate(0.1,true)
			check(not pivot.transform.is_equal_approx(initial),kind+" airborne rotors turn")
			check(not second_pivot.transform.is_equal_approx(second_initial),kind+" airborne second rotor turns")
			for i in 100: model.animate(0.07,true)
			check(player.is_playing(),kind+" rotor clip loops beyond duration")
			check(second.rotor_animation.current_animation_position == 0.0,kind+" phases independent")
		model.free()
		second.free()
		hostile.free()

	# Exercise the actual world constructor and its landed/airborne pose dispatch.
	var game = load(ProjectSettings.get_setting("application/run/main_scene")).instantiate()
	root.add_child(game)
	current_scene = game
	game.set_physics_process(false)
	await process_frame
	game.forces._enemies.clear()
	game.set_fog(false)
	game.altitude = 100.0
	var ids := []
	for i in Models.VARIANTS.size():
		var id: String = game.forces.add_product(Models.VARIANTS[i],Vector2(300+i*22,240))
		game.forces._units[id].landed = true
		game.forces._units[id].watch_direction = Vector2.UP
		ids.append(id)
	game._sync_units(0.0)
	for id: String in ids:
		var visual = game.unit_nodes[id].members[0].get_child(0)
		check(visual.has_node("Airframe"),"World builds imported "+game.forces._units[id].variant)
		var before: float = visual.phase
		game._sync_units(0.1)
		check(visual.phase == before,"World landed pose pauses rotor animation")
		game.forces._units[id].landed = false
		game._sync_units(0.1)
		check(visual.phase > before,"World airborne pose advances rotor animation")
	if "render" in OS.get_cmdline_user_args():
		for id: String in ids:
			game.focus = World.to_metres(game.forces._units[id].position+Vector2(0,-6))
			game.altitude = 120.0
			game._update_camera()
			game._sync_units(0.0)
			for i in 8: await process_frame
			await RenderingServer.frame_post_draw
			var file: String = "res://planning/media/world-aircraft-integrated-"+game.forces._units[id].variant+".png"
			check(root.get_texture().get_image().save_png(file) == OK,"Aircraft world capture")
	game.free()
	if failures == 0: print("PASS: imported aircraft, shared team paint, rotor loops and world pose")
	quit(1 if failures else 0)

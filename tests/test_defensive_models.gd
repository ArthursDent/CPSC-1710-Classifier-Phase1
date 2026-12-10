extends SceneTree
const Models = preload("res://world/defensive_models.gd")
var failures := 0

func _initialize() -> void:
	call_deferred("_run")

func check(ok: bool, message: String) -> void:
	if not ok:
		failures += 1
		printerr(message)

func _meshes_of(node: Node) -> Array[MeshInstance3D]:
	var out: Array[MeshInstance3D] = []
	for m: MeshInstance3D in node.find_children("*","MeshInstance3D",true,false):
		out.append(m)
	return out

func _world_bounds(root_node: Node3D, mesh: MeshInstance3D) -> AABB:
	var xf := Transform3D.IDENTITY
	var cur: Node = mesh
	while cur != null and cur != root_node:
		if cur is Node3D:
			xf = (cur as Node3D).transform * xf
		cur = cur.get_parent()
	return xf * mesh.get_aabb()

func _run() -> void:
	# Wall (Package 6): authored 5 m straight span + non-duplicating joint post.
	var wall := Models.make("wall", 5.0, {"post_mask": 3})
	check(wall.get_node_or_null("WallSpan_0") != null, "5 m wall uses wall_straight_5m span")
	check(wall.get_node_or_null("WallJointPost_0") != null and wall.get_node_or_null("WallJointPost_1") != null, "Full post_mask places both end posts")
	check(_meshes_of(wall).size() >= 3, "Wall GLBs contain tintable MeshInstance3D nodes")
	var min_z := INF
	var max_z := -INF
	for m in _meshes_of(wall):
		var b := _world_bounds(wall, m)
		min_z = minf(min_z, b.position.z)
		max_z = maxf(max_z, b.end.z)
		check(b.position.x >= -2.9 and b.end.x <= 2.9, "5 m wall span and posts stay within 5 m + joint post footprint")
	check(max_z - min_z <= 0.85, "Concrete wall stays thin (%.2f m)" % (max_z - min_z))
	wall.free()

	var shared_wall := Models.make("wall", 5.0, {"post_mask": 2})
	check(shared_wall.get_node_or_null("WallJointPost_0") == null and shared_wall.get_node_or_null("WallJointPost_1") != null, "Shared-vertex post_mask=2 omits duplicate left post")
	shared_wall.free()

	var wide_wall := Models.make("wall", 83.333)
	check(wide_wall.get_node_or_null("WallSpan_0") != null and wide_wall.get_node_or_null("WallSpan_15") != null, "Fallback wide wall tiles 5 m spans cleanly")
	for m in _meshes_of(wide_wall):
		var b := _world_bounds(wide_wall, m)
		check(absf(b.position.x) <= 41.667 and absf(b.end.x) <= 41.667 and absf(b.position.z) <= 41.667 and absf(b.end.z) <= 41.667, "Wide wall stays inside coarse work cell")
	wide_wall.free()

	# Minefield (Package 6): perimeter-only Markers and GroundDetail layers stay separately toggleable.
	var mine := Models.make("minefield", 5.0, {"open_mask": 15, "cell": Vector2i(0, 0)})
	var markers := mine.get_node_or_null("Markers") as Node3D
	var detail := mine.get_node_or_null("GroundDetail") as Node3D
	check(markers != null and detail != null, "Minefield separates Markers and GroundDetail containers")
	var sign_positions: Array[Vector2] = []
	var stake_positions: Array[Vector2] = []
	for child: Node3D in markers.get_children():
		if child.scene_file_path.ends_with("/minefield_warning_sign.glb"):
			sign_positions.append(Vector2(child.position.x, child.position.z))
		elif child.scene_file_path.ends_with("/minefield_marker_stake.glb"):
			stake_positions.append(Vector2(child.position.x, child.position.z))
	check(sign_positions.size() >= 2 and stake_positions.size() >= 4, "Exposed 5 m minefield renders warning signs and marker stakes")
	for sp in sign_positions:
		for st in stake_positions:
			check(sp.distance_to(st) > 0.45, "Marker stakes avoid overlapping warning sign center")
	check(detail.get_child_count() == 4, "Minefield places four ground-detail patches inside a 5 m tile")
	for m in _meshes_of(detail):
		var b := _world_bounds(mine, m)
		check(absf(b.position.x) <= 2.5 and absf(b.end.x) <= 2.5 and absf(b.position.z) <= 2.5 and absf(b.end.z) <= 2.5, "Minefield ground detail stays inside 5 m cell")
		check(b.end.y <= 0.15, "Minefield ground detail stays low to the ground (%.3f)" % b.end.y)
	var props := mine.find_children("*", "GeometryInstance3D", true, false)
	check(not props.is_empty() and props.all(func(g): return g.visibility_range_end == Models.MINE_DRAW_RANGE), "Every minefield prop stops drawing beyond the strategic camera distance")
	Models.set_minefield_layers(mine, false, true)
	check(not markers.visible and detail.visible, "Minefield Markers layer hides independently of GroundDetail")
	Models.set_minefield_layers(mine, true, false)
	check(markers.visible and not detail.visible, "Minefield GroundDetail layer hides independently of Markers")
	mine.free()

	var interior_mine := Models.make("minefield", 5.0, {"open_mask": 0, "cell": Vector2i(1, 1)})
	check(interior_mine.get_node("Markers").get_child_count() == 0 and interior_mine.get_node("GroundDetail").get_child_count() == 4, "Interior minefield tile drops boundary markers while keeping ground detail")
	interior_mine.free()

	# Trench stays procedural until terrain excavation lands (Package 7).
	var trench := Models.make("trench", 83.333)
	check(trench.get_child_count() > 20, "trench has recognizable mesh details")
	var channels := 0
	for child: MeshInstance3D in trench.get_children():
		check(child.material_override is StandardMaterial3D, "trench supports the construction ghost tint")
		var bounds := child.transform * child.get_aabb()
		check(absf(bounds.position.x) <= 41.667 and absf(bounds.end.x) <= 41.667 and absf(bounds.position.z) <= 41.667 and absf(bounds.end.z) <= 41.667, "trench: mesh stays inside work cell")
		if child.get_meta("detail", "") == "TrenchFloor":
			channels += 1
			check(child.mesh.size.z <= 2.1, "Trench channel stays narrow")
	check(channels == 3, "Trench has three dogleg sections")
	trench.free()
	var bunker := Models.make("bunker", 83.333)
	check(bunker.get_child_count() == 0, "Helper leaves bunker rendering to existing model")
	bunker.free()
	if OS.get_cmdline_user_args().has("render"):
		await _render()
	if failures == 0: print("PASS: authored 5 m wall spans/posts, layered minefield props, and procedural trench checks")
	quit(1 if failures else 0)

func _render() -> void:
	root.size = Vector2i(1500, 750)
	var scene := Node3D.new()
	root.add_child(scene)
	var env := WorldEnvironment.new()
	env.environment = Environment.new()
	env.environment.background_mode = Environment.BG_COLOR
	env.environment.background_color = Color("#667579")
	env.environment.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
	env.environment.ambient_light_color = Color.WHITE
	env.environment.ambient_light_energy = 0.6
	scene.add_child(env)
	var sun := DirectionalLight3D.new()
	sun.rotation_degrees = Vector3(-55, -30, 0)
	sun.shadow_enabled = true
	scene.add_child(sun)
	for i in 3:
		var kind: String = ["trench", "wall", "minefield"][i]
		var model := Models.make(kind, 83.333)
		model.position.x = (i - 1) * 96.0
		scene.add_child(model)
		var ground := MeshInstance3D.new()
		var plane := BoxMesh.new()
		plane.size = Vector3(88, 0.1, 88)
		ground.mesh = plane
		ground.position = Vector3(model.position.x, -0.1, 0)
		var material := StandardMaterial3D.new()
		material.albedo_color = Color("#66734a")
		ground.material_override = material
		scene.add_child(ground)
		var label := Label3D.new()
		label.text = kind.capitalize()
		label.position = Vector3(model.position.x, 0.5, 51)
		label.font_size = 72
		label.pixel_size = 0.13
		label.billboard = BaseMaterial3D.BILLBOARD_ENABLED
		scene.add_child(label)
	var camera := Camera3D.new()
	camera.projection = Camera3D.PROJECTION_ORTHOGONAL
	camera.size = 210
	camera.position = Vector3(0, 150, 150)
	scene.add_child(camera)
	camera.look_at(Vector3.ZERO)
	camera.current = true
	for i in 8: await process_frame
	await RenderingServer.frame_post_draw
	root.get_texture().get_image().save_png("res://planning/media/defensive-models.png")

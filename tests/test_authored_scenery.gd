extends SceneTree

const Assets = preload("res://world/scenery_assets.gd")
const Scenery = preload("res://world/scenery.gd")
const World = preload("res://shared/world.gd")
var failures := 0

func check(ok: bool, message: String) -> void:
	if not ok:
		failures += 1
		printerr(message)

func _initialize() -> void:
	call_deferred("run")

func run() -> void:
	var game = load(ProjectSettings.get_setting("application/run/main_scene")).instantiate()
	root.add_child(game)
	current_scene = game
	game.set_physics_process(false)
	await process_frame
	check(game.authored_scenery_enabled and game.terrain is Terrain3D,"Normal world uses authored scenery and Terrain3D")
	var trees := 0
	var cover := 0
	var rocks := 0
	var cliffs := 0
	var far_cover := 0
	for node in game.get_children():
		if not node is MultiMeshInstance3D: continue
		var parts := str(node.name).split("_")
		var mesh: Mesh = node.multimesh.mesh
		if parts[0] in ["Woods","Edge"]:
			var variant := int(parts[-2])
			var lod: String = parts[-1]
			check(mesh == Assets.tree(variant)[lod],"Trees use imported, cached LOD meshes")
			if parts[0] == "Woods" and lod == "near": trees += node.multimesh.instance_count
		elif parts[0] == "Cover":
			var far: bool = parts[-1] == "far"
			var variant := int(parts[-2] if far else parts[-1])
			check(mesh == Assets.cover(variant)["far" if far else "near"],"Ground cover uses imported LOD meshes")
			if far:
				far_cover += node.multimesh.instance_count
				check(node.visibility_range_begin == Scenery.COVER_NEAR_RANGE and node.visibility_range_end == Scenery.COVER_RANGE,"Ground cover retains the outer cutoff")
			else: cover += node.multimesh.instance_count
		elif parts[0] == "Rocks":
			if parts[-1] == "near": rocks += node.multimesh.instance_count
			check(mesh.surface_get_material(0) is ShaderMaterial,"Boulders use grounded rock shader")
		elif parts[0] == "Ridge":
			if parts[-1] == "near":
				rocks += node.multimesh.instance_count
				if int(parts[-2]) >= 4: cliffs += node.multimesh.instance_count
		else: continue
		for surface in mesh.get_surface_count():
			var material: Material = mesh.surface_get_material(surface)
			check(material != null,"Scenery material present")
			if parts[0] in ["Woods","Edge"]:
				if material is ShaderMaterial:
					check(material.get_shader_parameter("atlas") != null,"Poly Haven foliage shader binds atlas texture")
				else:
					var std := material as StandardMaterial3D
					check(std != null and (std.albedo_texture != null or std.vertex_color_use_as_albedo),"Poly Haven tree surface retains bark texture or core vertex colour")
					check(std == null or std.transparency != BaseMaterial3D.TRANSPARENCY_ALPHA,"No alpha-blended scenery")
			elif parts[0] in ["Rocks","Ridge"]:
				var rock_mat := material as ShaderMaterial
				check(rock_mat != null and rock_mat.get_shader_parameter("albedo_map") != null and rock_mat.get_shader_parameter("normal_map") != null,"Rock/ridge surface uses grounded rock shader with maps")
			else:
				var std := material as StandardMaterial3D
				check(std != null and std.vertex_color_use_as_albedo,"Authored vertex colours enabled")
				check(std != null and std.transparency != BaseMaterial3D.TRANSPARENCY_ALPHA,"No alpha-blended scenery")
	check(trees == game.tree_spots.size(),"All seeded woods trees retained")
	check(cover == game.cover_count and far_cover == cover,"Ground cover density unchanged across LODs")
	check(rocks == game.rock_count and cliffs > 10,"Cliffs replace existing ridge rocks without adding density")
	check(Scenery._rock_meshes.is_empty(),"Normal world does not load original scanned rock meshes")
	for key: String in Assets._pairs:
		check(not key.begins_with("river_") and not key.begins_with("bridge_"),"River and bridge stay out of the current map")
	for v in 8:
		var pair := Assets.tree(v)
		check(pair.near.get_surface_count() >= 1 and pair.far.get_surface_count() >= 1,"Poly Haven tree LODs have surfaces")
		check(is_equal_approx(pair.near.get_aabb().size.y,1.0),"Both tree LODs use the near height reference")
		check(pair.near.get_faces().size() > pair.far.get_faces().size(),"Trees have lighter distant geometry")
		var cards := 0
		for s in pair.distant.get_surface_count():
			if pair.distant.surface_get_material(s) is ShaderMaterial: cards += 1
		check(cards == 0 and pair.distant.get_surface_count() > 0 and pair.distant.get_faces().size() * 3 < pair.far.get_faces().size(),"Beyond-full-range trees drop foliage cards (strategic GPU)")
	check(World.terrain_at(Vector2(430,448)) == "River" and not World.passable(Vector2(430,448),"technical"),"Existing rivers remain closed to vehicles")
	print("SCENERY trees=%d cover=%d rocks=%d cliff_instances=%d" % [trees,cover,rocks,cliffs])
	game.free()
	current_scene = null
	if failures == 0: print("PASS: authored scenery through main world, stable placement/counts, shared materials and LODs; no river/bridge map changes")
	quit(1 if failures else 0)

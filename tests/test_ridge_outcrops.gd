extends SceneTree

const Ridge = preload("res://world/ridge_outcrops.gd")
const Scenery = preload("res://world/scenery.gd")
const World = preload("res://shared/world.gd")
var failures := 0

func _initialize() -> void:
	call_deferred("run")

func check(ok: bool, message: String) -> void:
	if not ok:
		failures += 1
		printerr(message)

func total_rocks(game: Node) -> int:
	var count := 0
	for node in game.get_children():
		if node is MultiMeshInstance3D and str(node.name).ends_with("_near") and (str(node.name).begins_with("Rocks_") or str(node.name).begins_with("Ridge_")):
			count += node.multimesh.instance_count
	return count

func run() -> void:
	for variant in Ridge.VARIANTS:
		var asset := Ridge.meshes(variant)
		check(asset.near.get_surface_count() == 1 and asset.far.get_surface_count() == 1,"One surface/draw per outcrop LOD")
		check(asset.near.get_faces().size()/3 <= 450 and asset.far.get_faces().size()/3 <= 150,"Small near/far triangle budgets")
		var material: StandardMaterial3D = asset.near.surface_get_material(0)
		check(material == asset.far.surface_get_material(0) and material.vertex_color_use_as_albedo and material.transparency == BaseMaterial3D.TRANSPARENCY_DISABLED and material.albedo_texture.resource_path.ends_with("rock051_alb_ht.png"),"Shared opaque stone reuses the existing terrain albedo")
		check(asset.near.surface_get_arrays(0)[Mesh.ARRAY_TEX_UV].size() > 0,"GLB retains face-projected stone UVs")
		check(asset.near.surface_get_arrays(0)[Mesh.ARRAY_COLOR].size() > 0,"GLB retains authored stone colours")
		check(asset.near.get_aabb().position.y < 0 and asset.near.get_aabb().end.y > 10.0,"Buried foot and exposed cliff height survive Blender axis conversion")
		check(asset.near.get_aabb().size.distance_to(asset.far.get_aabb().size) < asset.extent*0.15,"Distant silhouette dimensions stay close")
	check(Ridge.contains(Vector2(500,-480)),"Trial includes the existing north mountain")
	check(not Ridge.contains(Vector2(588,195)) and not Ridge.contains(Vector2(120,-480)),"Towns and western movement corridor excluded")
	# Slope alignment and burial use the same callable as normal terrain placement.
	var slope := func(at: Vector2) -> float: return at.x*0.25+at.y*0.15+30.0
	var at := Vector2(2000,-2000)
	var placed := Ridge.transform(at,30.0,0.7,Ridge.meshes(0).extent,slope)
	check(is_equal_approx(placed.origin.y,slope.call(at)-2.4),"Outcrop foot sunk into terrain")
	check(placed.basis.y.normalized().dot(Vector3(-0.25,1,-0.15).normalized()) > 0.999,"Outcrop follows terrain normal")
	var game = load(ProjectSettings.get_setting("application/run/main_scene")).instantiate()
	root.add_child(game)
	current_scene = game
	game.set_physics_process(false)
	game.set_process(false)
	await process_frame
	check(game.ridge_outcrops_enabled and game.terrain is Terrain3D,"Normal main scene enables the trial and retains Terrain3D")
	check(total_rocks(game) == game.rock_count,"Outcrops replace boulders without adding rock density")
	var outcrops := 0
	var checked_spots := 0
	for node in game.get_children():
		if not node is MultiMeshInstance3D or not str(node.name).begins_with("Ridge_"):
			continue
		check(node.get_child_count() == 0,"Outcrop rendering adds no physics or navigation nodes")
		if str(node.name).ends_with("_near"):
			outcrops += node.multimesh.instance_count
			check(node.visibility_range_end == Scenery.ROCK_NEAR_RANGE,"Near LOD uses existing rock cutoff")
			if DisplayServer.get_name() != "headless":
				for i in node.multimesh.instance_count:
					var transform: Transform3D = node.multimesh.get_instance_transform(i)
					var map_at := World.from_metres(Vector2(transform.origin.x,transform.origin.z))
					check(Ridge.contains(map_at) and not World.passable(map_at,"technical"),"Trial stays within impassable mountain")
					var bounds: AABB = node.multimesh.mesh.get_aabb()
					for corner in 8:
						var point: Vector3 = transform*bounds.get_endpoint(corner)
						check(World.terrain_at(World.from_metres(Vector2(point.x,point.z))) == "Mountain","Full outcrop bounds avoid passable ground")
					checked_spots += 1
		else:
			check(node.visibility_range_begin == Scenery.ROCK_NEAR_RANGE and node.cast_shadow == GeometryInstance3D.SHADOW_CASTING_SETTING_OFF,"Distant LOD switches at the existing range without shadows")
	check(outcrops > 100,"Populated across theatre mountains: %d outcrops" % outcrops)
	var mountain := Vector2(500,-480)
	for altitude in [120.0,400.0,1600.0]:
		game.focus = World.to_metres(mountain)
		game.altitude = altitude
		game._update_camera()
		var screen: Vector2 = game.screen_position(mountain)
		var hit: Variant = game.screen_to_theatre(screen)
		check(hit != null and game.screen_position(hit).distance_to(screen) < 0.5,"Normal terrain picking remains correct through ridge art")
	# Same RNG state and counts with the authoring comparison disabled.
	var baseline = load(ProjectSettings.get_setting("application/run/main_scene")).instantiate()
	baseline.ridge_outcrops_enabled = false
	root.remove_child(game)
	root.add_child(baseline)
	current_scene = baseline
	baseline.set_physics_process(false)
	baseline.set_process(false)
	await process_frame
	check(baseline.rock_count == game.rock_count and baseline.cover_count == game.cover_count and baseline.tree_spots == game.tree_spots,"Seeded scenery count and tree placement unchanged")
	check(baseline.get_children().all(func(n): return not str(n.name).begins_with("Ridge_")),"Comparison disables only custom ridge art")
	print("RIDGE outcrops=%d rendered_placements_checked=%d total_rocks=%d" % [outcrops,checked_spots,game.rock_count])
	baseline.free()
	game.free()
	current_scene = null
	if failures == 0:
		print("PASS: Blender ridge import, budgets, placement, terrain picking and seeded replacement")
	quit(1 if failures else 0)

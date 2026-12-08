extends SceneTree

# Merge stage 2: the Terrain3D theatre. Saved regions cover the whole theatre
# and their roads, rivers and mountains agree with the simulation's atlas.
const World = preload("res://shared/world.gd")
const Atlas = preload("res://shared/campaign_atlas.gd")
var failures := 0
var game

func check(ok: bool, message: String) -> void:
	if not ok:
		failures += 1
		printerr(message)

func _initialize() -> void:
	call_deferred("_run")

func fps(frames: int) -> float:
	var start := Time.get_ticks_usec()
	for i in frames:
		await process_frame
	return frames/((Time.get_ticks_usec()-start)/1000000.0)

func snap(file: String) -> void:
	for i in 8:
		await process_frame
	await RenderingServer.frame_post_draw
	check(root.get_texture().get_image().save_png("res://planning/media/"+file) == OK,"Rendered %s" % file)

# Terrain surface at a theatre point, read back from the saved control map.
func overlay_at(point: Vector2) -> int:
	return Terrain3DUtil.get_overlay(game.terrain.data.get_control(World.to_world3(point)))

func blend_at(point: Vector2) -> int:
	return Terrain3DUtil.get_blend(game.terrain.data.get_control(World.to_world3(point)))

func _run() -> void:
	# Toolchain: GDScript calls the built C# assembly (needs Godot .NET and `dotnet build`).
	var csharp = load("res://csharp/RuntimeCheck.cs")
	check(csharp != null and csharp.can_instantiate() and csharp.new().Add(2,3) == 5,"C# assembly callable from GDScript")
	game = load(ProjectSettings.get_setting("application/run/main_scene")).instantiate()
	root.add_child(game)
	current_scene = game
	game.set_physics_process(false)
	await process_frame
	var terrain: Terrain3D = game.terrain
	check(terrain != null and terrain.data.get_region_count() == 32,"Saved terrain loads 32 regions: %d" % terrain.data.get_region_count())
	check(is_equal_approx(terrain.vertex_spacing,World.METRES_PER_UNIT) and terrain.region_size == 256,"One vertex per map unit")
	check(game.get_node_or_null("Ground") == null,"The flat ground plane is gone")
	# Every theatre corner and every district seam has terrain data.
	for point in [World.BOUNDS.position,World.BOUNDS.end-Vector2.ONE,Vector2(5,-5),Vector2(955,1075),Vector2(480,0),Vector2(480,540),Vector2(120,-270),Vector2(120,810)]:
		check(is_finite(terrain.data.get_height(World.to_world3(point))),"Height is defined at %s" % point)
	# Atlas agreement: sample thousands of points and compare terrain paint and relief with the atlas.
	var rng := RandomNumberGenerator.new()
	rng.seed = 5
	var counts := {"Road":0,"River":0,"Mountain":0,"Open":0,"Woods":0}
	var wrong := {"Road":0,"River":0,"Mountain":0,"Open":0,"Woods":0}
	var open_heights := []
	var river_depth := []
	var mountain_heights := []
	for i in 6000:
		var point := Vector2(rng.randf_range(10,950),rng.randf_range(-530,1070))
		var kind := World.terrain_at(point)
		if not counts.has(kind):
			continue
		counts[kind] += 1
		var h: float = terrain.data.get_height(World.to_world3(point))
		match kind:
			"Road":
				# Road centre pixels are painted gravel; edges blend, so require a strong blend.
				if overlay_at(point) != 1 or blend_at(point) < 120:
					wrong.Road += 1
			"River":
				river_depth.append(h)
				if overlay_at(point) != 4 or blend_at(point) < 120: # Riverbed mud surface.
					wrong.River += 1
			"Mountain":
				mountain_heights.append(h)
				if h < 25.0:
					wrong.Mountain += 1
			"Open":
				open_heights.append(h)
				if h > 25.0:
					wrong.Open += 1
	print("atlas sample counts ",counts," disagreements ",wrong)
	for kind in ["Road","River","Mountain","Open"]:
		check(counts[kind] >= 40,"Enough %s samples: %d" % [kind,counts[kind]])
		# Allow a thin boundary band: bake blur moves the painted edge by a few vertices.
		check(wrong[kind] <= maxi(1,counts[kind]*0.06),"%s terrain agrees with the atlas (%d of %d differ)" % [kind,wrong[kind],counts[kind]])
	var avg := func(values: Array) -> float:
		var total := 0.0
		for v in values:
			total += v
		return total/maxf(1,values.size())
	check(avg.call(mountain_heights) > avg.call(open_heights)+50.0,"Mountains stand well above open ground (%.0f vs %.0f m)" % [avg.call(mountain_heights),avg.call(open_heights)])
	check(avg.call(river_depth) < avg.call(open_heights)-2.0,"Rivers are carved below the banks (%.1f vs %.1f m)" % [avg.call(river_depth),avg.call(open_heights)])
	# Sites units use: outposts, towns and garrisons are on low, open ground (vehicles never start on a slope).
	for point: Vector2 in [Vector2(196,257),Vector2(291,302),Vector2(588,195),Vector2(660,302),World.to_theatre("north",Atlas.CAIRN_PASS)]:
		check(terrain.data.get_height(World.to_world3(point)) < 25.0,"Site %s is on low ground" % point)
	# Units, labels and effects sit on the terrain.
	var unit: Dictionary = game.forces.snapshot_for("blue")[0]
	var view: Dictionary = game.unit_nodes[unit.id]
	check(absf(view.group.position.y-game.height_at(World.to_metres(unit.position))) < 0.01,"Unit group sits on the terrain")
	var mountain := Vector2(500,-480)
	check(absf(game.ground(mountain).y-terrain.data.get_height(World.to_world3(mountain))) < 0.01 and game.ground(mountain).y > 40.0,"Mountain ground height: %.1f m" % game.ground(mountain).y)
	# Picking intersects the real terrain, even on a mountain slope.
	for altitude in [50.0,400.0,3000.0]:
		game.focus = World.to_metres(mountain)
		game.altitude = altitude
		game._update_camera()
		# A rugged slope can hide the target behind nearer ground, so require that the
		# picked point lands on the same pixel (the first visible terrain along the ray).
		var screen: Vector2 = game.screen_position(mountain)
		var hit: Variant = game.screen_to_theatre(screen)
		var pixel_error: float = game.screen_position(hit).distance_to(screen) if hit != null else INF
		check(pixel_error < 0.5,"Mountain picking at %d m altitude: %.3f px error" % [altitude,pixel_error])
		check(game.camera.global_position.y > game.height_at(game.focus)+altitude-0.01,"Camera clears the terrain at %d m" % altitude)
	# Scenery: houses level on the terrain, trees in woods, no house in a river or road.
	check(game.buildings.size() >= 40,"Houses placed beside towns: %d" % game.buildings.size())
	for house in game.buildings:
		var spot := World.from_metres(Vector2(house.position.x,house.position.z))
		check(World.terrain_at(spot) == "Open","House at %s stands on open ground" % spot)
		check(house.floor_height >= game.height_at(Vector2(house.position.x,house.position.z))-0.05,"House floor not buried at %s" % spot)
	var planted := 0
	for layer in game.tree_layers:
		planted += layer.multimesh.instance_count
	check(game.trees != null and game.tree_spots.size() > 3000 and planted == game.tree_spots.size() and game.tree_layers.size() > 4,"Woods hold mixed trees: %d in %d variants" % [planted,game.tree_layers.size()])
	check(game.rock_count > 200 and game.cover_count > 10000,"Rocks and ground cover placed: %d rocks, %d tufts" % [game.rock_count,game.cover_count])
	var misplaced := 0
	for spot: Transform3D in game.tree_spots:
		if World.terrain_at(World.from_metres(Vector2(spot.origin.x,spot.origin.z))) != "Woods" or absf(spot.origin.y-game.height_at(Vector2(spot.origin.x,spot.origin.z))) > 0.01:
			misplaced += 1
	check(misplaced == 0,"Every tree stands in woods on the terrain (%d misplaced)" % misplaced)
	if "render" in OS.get_cmdline_user_args():
		game.set_fog(false)
		game.fit_theatre()
		await snap("world-terrain-theatre.png")
		game.focus = World.to_metres(Vector2(520,60))
		game.altitude = 2500.0
		game._update_camera()
		await snap("world-terrain-mountain.png")
		game.focus = World.to_metres(Vector2(588,195))
		game.altitude = 220.0
		game._update_camera()
		await snap("world-terrain-town.png")
		game.set_fog(true)
		game.fit_theatre()
		var far := await fps(90)
		game.focus = World.to_metres(Vector2(588,195))
		game.altitude = 150.0
		game._update_camera()
		var near := await fps(90)
		print("FPS (terrain, fog): theatre %.0f, town %.0f" % [far,near])
	game.free()
	current_scene = null
	await process_frame
	if failures == 0:
		print("PASS: Terrain3D theatre regions, atlas agreement, terrain-following units, picking and scenery")
	quit(1 if failures else 0)

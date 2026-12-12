extends SceneTree

# Paired rendered frame benchmark: identical scene at 375, old four-figure LOD vs twelve.
const OUT := "res://outputs/gameplay-fixes-20261212/"
const World = preload("res://shared/world.gd")
const Map = preload("res://shared/two_site_map.gd")
var game
var squads: Array[String] = []

func _initialize() -> void:
	call_deferred("run")

func stats(values: Array) -> Dictionary:
	values.sort()
	return {"p50":values[values.size()/2],"p95":values[values.size()*95/100]}

func run() -> void:
	DirAccess.make_dir_recursive_absolute(ProjectSettings.globalize_path(OUT))
	game = load(ProjectSettings.get_setting("application/run/main_scene")).instantiate()
	game.map_options = {"site":"blue_north","template":"fronts"}
	root.add_child(game)
	current_scene = game
	game.set_physics_process(false)
	await process_frame
	game.forces._units.clear()
	game.forces._enemies.clear()
	game.set_fog(false)
	var base := Map.point([985,1700])
	for row in 4:
		for col in 6:
			var at := base+Vector2(col-2.5,row-1.5)*7.0
			for ring in 8:
				if game.forces._passable(at,"rifle"): break
				at += Vector2(0,2)
			var id: String = game.forces.add_product("infantry",at)
			if id != "": squads.append(id)
	game.focus = World.to_metres(base)
	game.altitude = 375.0
	game._update_camera()
	var vp := root.get_viewport_rid()
	RenderingServer.viewport_set_measure_render_time(vp,true)
	var report := {"height":375,"squads":squads.size(),"resolution":root.size,"renderer":RenderingServer.get_current_rendering_method(),"passes":[]}
	# Alternate order to expose warm-up/noise rather than favouring one mode.
	for limit: float in [340.0,400.0,400.0,340.0]:
		game.infantry_lod_altitude = limit
		game._sync_units(0)
		for frame in 45: await process_frame
		var sync_us := []
		var frames_ms := []
		var gpu_ms := []
		var draws := []
		var figures := 0
		for id: String in squads:
			var view: Dictionary = game.unit_nodes[id]
			figures += view.members.filter(func(m): return m.visible).size()
		var previous := Time.get_ticks_usec()
		for frame in 150:
			# Same tiny displacement in both modes exercises moving poses and crowd uploads.
			for id: String in squads: game.forces._units[id].position.x += 0.002 if frame%2 == 0 else -0.002
			var begin := Time.get_ticks_usec()
			game._sync_units(1.0/30.0)
			sync_us.append(Time.get_ticks_usec()-begin)
			await process_frame
			var now := Time.get_ticks_usec()
			frames_ms.append((now-previous)/1000.0)
			previous = now
			gpu_ms.append(RenderingServer.viewport_get_measured_render_time_gpu(vp))
			draws.append(Performance.get_monitor(Performance.RENDER_TOTAL_DRAW_CALLS_IN_FRAME))
		report.passes.append({"members_per_squad":4 if limit == 340 else 12,"visible_figures":figures,"sync_us":stats(sync_us),"frame_ms":stats(frames_ms),"gpu_ms":stats(gpu_ms),"draws":stats(draws)})
		if limit == 400:
			await RenderingServer.frame_post_draw
			root.get_texture().get_image().save_png(OUT+"infantry-375.png")
	var file := FileAccess.open(OUT+"infantry-375-performance.json",FileAccess.WRITE)
	file.store_string(JSON.stringify(report,"  "))
	print("INFANTRY_375 ",JSON.stringify(report))
	game.free()
	quit()

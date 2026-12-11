extends SceneTree
# GPU cost of the Fronts ground at three camera heights. Run without --headless:
# Godot --path . --script res://tools/fronts_ground_gpu_bench.gd -- <label>; writes outputs/micro-relief-20261211/gpu-<label>.json (gitignored).
const Map = preload("res://shared/two_site_map.gd")
const World = preload("res://shared/world.gd")
const OUT := "res://outputs/micro-relief-20261211/"
const SHOTS := [["close",Vector2(985,1700),200.0],["mid",Vector2(950,3300),600.0],["strategic",Vector2(1415,1750),3200.0]]

func _initialize() -> void:
	call_deferred("run")

func run() -> void:
	var args := OS.get_cmdline_user_args()
	var label: String = args[0] if not args.is_empty() else "run"
	var game = load(ProjectSettings.get_setting("application/run/main_scene")).instantiate()
	game.map_options = {"site":"blue_north","template":"fronts"}
	root.add_child(game)
	current_scene = game
	game.set_physics_process(false)
	for i in 6: await process_frame
	game.set_fog(false)
	var vp := root.get_viewport_rid()
	RenderingServer.viewport_set_measure_render_time(vp,true)
	var report := {"label":label}
	for shot: Array in SHOTS:
		game.focus = World.to_metres(Map.point([shot[1].x,shot[1].y]))
		game.altitude = shot[2]
		game._update_camera()
		for i in 90: await process_frame
		var gpu := []
		var draws := []
		for i in 300:
			await process_frame
			gpu.append(RenderingServer.viewport_get_measured_render_time_gpu(vp))
			draws.append(Performance.get_monitor(Performance.RENDER_TOTAL_DRAW_CALLS_IN_FRAME))
		gpu.sort()
		report[shot[0]] = {"gpu_ms_median":gpu[gpu.size()/2],"gpu_ms_p95":gpu[gpu.size()*95/100],"draws":draws[draws.size()/2],
			"vertices":Performance.get_monitor(Performance.RENDER_TOTAL_PRIMITIVES_IN_FRAME)}
	print("GPU_REPORT ",JSON.stringify(report))
	var out := FileAccess.open(OUT+"gpu-%s.json" % label,FileAccess.WRITE)
	out.store_string(JSON.stringify(report,"  "))
	out.close()
	game.free()
	quit()

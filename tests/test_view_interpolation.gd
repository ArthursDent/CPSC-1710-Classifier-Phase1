extends SceneTree

# Between view syncs (one per physics tick), unit groups and symbols ease toward the latest simulated position. Explicit
# syncs (delta 0) and large jumps snap, so tests, teleports and spawns never drift. Each sync eases on from the
# previous target, so a group still advances when every frame syncs (30 fps or slower).
const World = preload("res://shared/world.gd")
var failures := 0
var game

func check(ok: bool, label: String) -> void:
	if not ok:
		failures += 1
		printerr("FAIL: "+label)

func _initialize() -> void:
	call_deferred("run")

func run() -> void:
	game = load(ProjectSettings.get_setting("application/run/main_scene")).instantiate()
	root.add_child(game)
	current_scene = game
	game.set_physics_process(false)
	game.set_process(false)
	await process_frame
	var f = game.forces
	var id: String = f.add_product("technical",Vector2(300,330))
	game._sync_units(0.0)
	var view: Dictionary = game.unit_nodes[id]
	var unit: Dictionary = f._units[id]
	var start: Vector3 = view.group.position
	check(start.is_equal_approx(Vector3(World.to_metres(unit.position).x,game.height_at(World.to_metres(unit.position)),World.to_metres(unit.position).y)),"An explicit sync places the group exactly")
	check(view.symbol.position.is_equal_approx(view.slerp_to),"An explicit sync places the symbol exactly")
	# A normal sync after a small move keeps the shown position until interpolation advances it.
	unit.position += Vector2(8,0)
	var target_x: float = World.to_metres(unit.position).x
	game._sync_units(0.05)
	check(is_equal_approx(view.group.position.x,start.x),"A timed sync does not jump the group")
	game._interpolate_views(0.5)
	var mid: float = view.group.position.x
	check(mid > start.x and mid < target_x and absf(mid-(start.x+target_x)*0.5) < 0.01,"Halfway through the period the group is halfway: %.3f in (%.3f, %.3f)" % [mid,start.x,target_x])
	var symbol_mid: float = view.symbol.position.x
	check(absf(symbol_mid-mid) < 0.001,"The symbol follows the group")
	game._interpolate_views(1.0)
	check(is_equal_approx(view.group.position.x,target_x),"At the end of the period the group is at the target")
	game._interpolate_views(10.0)
	check(is_equal_approx(view.group.position.x,target_x),"Waiting longer never overshoots")
	# A second sync eases on from the previous target (the previous ease is due complete by then), and
	# one period later the group is at the new target.
	unit.position += Vector2(8,0)
	game._sync_units(0.05)
	check(is_equal_approx(view.glerp_from.x,target_x),"The next sync eases on from the previous target")
	game._interpolate_views(1.0)
	check(is_equal_approx(view.group.position.x,World.to_metres(unit.position).x),"One period after the next sync the group is at the new target")
	# Every frame a sync (30 fps or slower): the group must still advance each frame, not stay where it was shown.
	for frame in 5:
		var before: float = view.group.position.x
		unit.position += Vector2(8,0)
		game._sync_units(0.05)
		game._interpolate_views(0.0)
		# The first frame shows the previous target (one sync of lag), which is where the group already is.
		check(frame == 0 or view.group.position.x > before+1.0,"Syncing every frame still moves the group (frame %d: %.2f -> %.2f)" % [frame,before,view.group.position.x])
	# Off-tick spreading (real loop): a short frame after a tick may leave the update to the next frame, holding the
	# last target meanwhile (never easing backwards); the update never waits more than one frame.
	unit.position += Vector2(8,0)
	check(game.defers_view(0.05,0.012,0.004,30),"Just after a tick, a 12 ms physics + 4 ms render frame leaves the update to the next frame")
	check(not game.defers_view(0.05,0.020,0.012,30) and not game.defers_view(0.7,0.005,0.004,30),"A frame that will likely tick again updates at once")
	check(not game.defers_view(0.0,0.0,-1.0,30),"No deferral until the render tail is measured")
	game.view_delta = 1.0/30.0
	game.view_deferred = true # The previous frame already waited.
	game._process(0.001)
	check(game.view_delta == 0.0 and not game.view_deferred,"The update waits at most one frame")
	check(is_equal_approx(view.glerp_to.x,World.to_metres(unit.position).x),"The late update reaches the new position")
	# A jump beyond the interpolation limit snaps, as does an explicit sync.
	unit.position += Vector2(game.INTERPOLATE_MAX,0)*2.0
	game._sync_units(0.05)
	var far_target: float = World.to_metres(unit.position).x
	check(is_equal_approx(view.group.position.x,far_target),"A large jump snaps instead of sliding across the map")
	unit.position += Vector2(8,0)
	game._sync_units(0.0)
	game._interpolate_views(0.0)
	check(is_equal_approx(view.group.position.x,World.to_metres(unit.position).x),"An explicit sync snaps and stays snapped")
	game.free()
	current_scene = null
	await process_frame
	if failures == 0: print("PASS: View interpolation eases groups and symbols, never overshoots, ease on from the previous target (also when every frame syncs), and snap on explicit syncs and large jumps")
	quit(0 if failures == 0 else 1)

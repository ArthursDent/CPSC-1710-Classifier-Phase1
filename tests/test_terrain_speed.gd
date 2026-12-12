extends SceneTree

# A step looks terrain up once and derives the speed factor from the name. That must equal the
# direct speed-factor lookup at every point, for every unit kind, inside and outside the theatre.
const World = preload("res://shared/world.gd")
const Save = preload("res://world/world_save.gd")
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
	game.map_options = {"site":"blue_north","template":"fronts"}
	root.add_child(game)
	current_scene = game
	game.set_physics_process(false)
	game.set_process(false)
	await process_frame
	var f = game.forces
	var footprints: Array[Rect2] = f.field.rock_obstacles.duplicate()
	check(game.map_template == "fronts" and not footprints.is_empty(),"Normal Fronts world registers rendered rock footprints")
	var saved := Save.snapshot(game)
	check(Save.restore(game,saved) == "","Fronts world save restores")
	f = game.forces
	check(f.field.rock_obstacles == footprints,"Fronts rock footprints remain identical after normal save reload")
	var usable := footprints.filter(func(rect): return World.passable(rect.get_center(),"technical"))
	check(not usable.is_empty(),"Rendered hill rocks exist on otherwise drivable ground")
	if not usable.is_empty():
		var id: String = f.controlled_units().keys()[0]
		check(not f.submit_move(id,usable[0].get_center()),"Reloaded normal Fronts movement rejects a rendered rock footprint")
	var mover: String = f.add_product("technical",preload("res://shared/two_site_map.gd").site_anchor("blue_north"))
	var long_goal := preload("res://shared/two_site_map.gd").site_anchor("red_north")
	var route_times := []
	for i in 2:
		var started := Time.get_ticks_usec()
		var accepted: bool = f.submit_move(mover,long_goal)
		route_times.append((Time.get_ticks_usec()-started)/1000.0)
		check(accepted,"Normal long vehicle order with actual Fronts rocks is accepted")
	print("Fronts long vehicle submit_move: cold %.2f ms, warm %.2f ms; %d rendered rock footprints" % [route_times[0],route_times[1],footprints.size()])
	var rng := RandomNumberGenerator.new()
	rng.seed = 90210
	var kinds := ["rifle","technical","armored_car","tank","large_drone","delivery_truck"]
	var seen := {}
	var mismatches := 0
	var points := 0
	for i in 6000:
		var at := Vector2(rng.randf_range(-40,World.BOUNDS.end.x+40),rng.randf_range(World.BOUNDS.position.y-40,World.BOUNDS.end.y+40))
		if i%5 == 0: at = at.snapped(Vector2(8,8)) # Cell edges.
		var ground: String = f._terrain(at)
		seen[ground] = true
		points += 1
		for kind: String in kinds:
			if f._terrain_speed_factor(ground,kind) != f._speed_factor(at,kind):
				mismatches += 1
	check(mismatches == 0,"Terrain-name factor equals the direct lookup at %d points (%d mismatches)" % [points,mismatches])
	check(seen.size() >= 4,"Fixture covered several terrain types: %s" % [seen.keys()])
	check(seen.has(""),"Fixture covered points outside the theatre")
	game.free()
	current_scene = null
	await process_frame
	if failures == 0: print("PASS: terrain-name speed factor matches the direct lookup on %d points, kinds and terrains %s" % [points,seen.keys()])
	quit(0 if failures == 0 else 1)

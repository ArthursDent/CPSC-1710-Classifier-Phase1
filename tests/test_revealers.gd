extends SceneTree

# revealers() reads the live roster and is shared within one view sync. It must equal the former
# deep-snapshot version, and a result must never carry over to the next sync or a direct call.
const World = preload("res://shared/world.gd")
const Forces = preload("res://campaign/forces.gd")
var failures := 0
var game

func check(ok: bool, label: String) -> void:
	if not ok:
		failures += 1
		printerr("FAIL: "+label)

func _initialize() -> void:
	call_deferred("run")

# The implementation before the change, kept here as the reference.
func reference() -> Dictionary:
	var forces = game.forces
	var result := {}
	for unit: Dictionary in forces.snapshot_for("blue"):
		var sight: float = unit.get("sight",forces.base_sight(unit.kind))
		if unit.get("drone_active",false):
			sight = maxf(sight,forces.attached_sight())
		if unit.get("drone_role","") != "":
			sight = unit.sight
		result[unit.id] = {"at":World.to_metres(unit.position),"sight":sight*World.METRES_PER_UNIT}
	var production = game.production_view.production
	for id: String in production.buildings:
		var building: Dictionary = production.buildings[id]
		if building.hp > 0.0:
			result[id] = {"at":World.to_metres(building.position),
				"sight":maxf(forces.building_sight(),Forces.AntiAir.sight(building) if production.operational(id) else 0.0)*World.METRES_PER_UNIT}
	return result

func same(label: String) -> void:
	var got: Dictionary = game.revealers()
	var want := reference()
	check(got.keys() == want.keys(),label+": same revealers in the same order")
	for id in want:
		if not got.has(id): continue
		check(got[id].at == want[id].at and is_equal_approx(got[id].sight,want[id].sight),
			"%s: %s at %s sight %.3f (want %s %.3f)" % [label,id,got[id].at,got[id].sight,want[id].at,want[id].sight])
	# The packed form the per-tick oil discovery reads holds the same points and radii, in the same order.
	var points: Array = game.revealer_points()
	check(points[0] == PackedVector2Array(want.values().map(func(r): return r.at)) and points[1] == PackedFloat64Array(want.values().map(func(r): return float(r.sight))),
		label+": revealer_points equals revealers()")

func run() -> void:
	game = load(ProjectSettings.get_setting("application/run/main_scene")).instantiate()
	root.add_child(game)
	current_scene = game
	game.set_physics_process(false)
	game.set_process(false)
	await process_frame
	var f = game.forces
	same("start")
	# An attached drone, a drone-role unit (its own sight) and a dead building.
	var drone_carrier: String = f.add_product("technical",Vector2(300,330))
	var drone_unit: String = f.add_product("infantry",Vector2(340,350))
	f._units[drone_carrier]["drone_active"] = true
	f._units[drone_unit]["drone_role"] = "isr"
	f._units[drone_unit]["sight"] = 123.0
	var production = game.production_view.production
	production.add_building("barracks",Vector2(200,420),true)
	var first: String = production.buildings.keys()[0]
	production.buildings[first].hp = 0.0
	same("mixed roster")
	# One sync computes once; units moved afterwards show at the next direct call and the next sync.
	game._sync_units(1.0/60.0)
	check(game._sync_revealers == null,"the shared result is dropped at the end of a sync")
	var mover: Dictionary = f._units.values()[0]
	mover.position += Vector2(25,0)
	same("after a move, direct call")
	check(game.revealers()[mover.id].at == World.to_metres(mover.position),"a direct call sees the new position")
	game._sync_units(1.0/60.0)
	if game.fog_enabled:
		var circle = game.fog.circles[mover.id][1]
		var want: Vector2 = (World.to_metres(mover.position)-game.fog.origin_m)*game.fog.pixels_per_meter
		check(circle.position.is_equal_approx(want),"fog uses this sync's revealers")
	# A stale value left by an interrupted sync is cleared by the next sync.
	game._sync_revealers = {"stale":{"at":Vector2.ZERO,"sight":1.0}}
	game._sync_units(1.0/60.0)
	check(game._sync_revealers == null and not game.revealers().has("stale"),"a stale shared result never survives a sync")
	game.free()
	current_scene = null
	await process_frame
	if failures == 0: print("PASS: revealers match the deep-snapshot reference, are shared only within one sync, and never go stale")
	quit(0 if failures == 0 else 1)

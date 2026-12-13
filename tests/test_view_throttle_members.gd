extends SceneTree

# Infantry models follow their company through the throttled view sync. Drives the real loop shape:
# two physics ticks (inside a physics frame, so views are deferred), then _process with a 33 ms step,
# across plain moves, dig-in then move, a bunker order, a formation order, and a camera pan away and back.
const World = preload("res://shared/world.gd")
const Field = preload("res://campaign/battlefield.gd")
var failures := 0
var game
var worst := 0.0

func check(ok: bool, label: String) -> void:
	if not ok:
		failures += 1
		printerr("FAIL: "+label)

func _initialize() -> void:
	call_deferred("run")

func frame() -> void:
	await physics_frame
	game._physics_process(1.0/60.0)
	game._physics_process(1.0/60.0)
	await process_frame
	game._process(1.0/30.0)

# Largest distance (metres) from a rifle company's shown group to its members and to its unit.
func drift(id: String) -> Vector2:
	var view: Dictionary = game.unit_nodes[id]
	var member_far := 0.0
	for member: Node3D in view.members:
		if member.visible:
			member_far = maxf(member_far,Vector2(member.position.x,member.position.z).length())
	var want := World.to_metres(game.forces._units[id].position)
	var group_gap := Vector2(view.group.position.x,view.group.position.z).distance_to(want)
	return Vector2(member_far,group_gap)

func watch(label: String, id: String, frames: int, focus_unit := true) -> void:
	var peak := Vector2.ZERO
	for i in frames:
		if focus_unit and i%20 == 0:
			game.focus = World.to_metres(game.forces._units[id].position)
			game._update_camera()
		await frame()
		var d := drift(id)
		peak = Vector2(maxf(peak.x,d.x),maxf(peak.y,d.y))
	worst = maxf(worst,peak.x)
	print("%s: members up to %.1f m from the group, group up to %.1f m from the unit" % [label,peak.x,peak.y])
	check(peak.x < 12.0,label+": models stay with the company")
	check(peak.y < 12.0,label+": the group stays near the unit")

func run() -> void:
	game = load(ProjectSettings.get_setting("application/run/main_scene")).instantiate()
	root.add_child(game)
	current_scene = game
	game.set_physics_process(false)
	game.set_process(false)
	await process_frame
	var f = game.forces
	var id := "R-01"
	game.altitude = 60.0
	game.focus = World.to_metres(f._units[id].position)
	game._update_camera()
	await process_frame
	game._sync_units(0.0)
	var unit: Dictionary = f._units[id]
	var home: Vector2 = unit.position
	await watch("idle",id,30)
	# Plain move.
	f.submit_move(id,home+Vector2(-120,20))
	await watch("move",id,300)
	# Dig in, then move out.
	unit = f._units[id]
	for i in 3600: # Sheet infantry pace needs ~20 s for this move; dig in only once stopped.
		if unit.destination == null: break
		await frame()
	check(f.dig_in(id),"the company can dig in after stopping")
	await watch("digging",id,200)
	f.submit_move(id,unit.position+Vector2(90,-30))
	await watch("move out of the dig-in",id,300)
	# A bunker order through the player's right-click path.
	var cell: Vector2i = Field.cell_at(unit.position+Vector2(70,0))
	f.field.structures[cell] = "bunker"
	f.field.structure_positions[cell] = f.field.center_of(cell)
	game.selected_id = id
	game.selected_group.clear()
	game.order_to_point(f.field.center_of(cell))
	await watch("into a bunker",id,400)
	game.order_to_point(unit.position+Vector2(-100,0))
	await watch("out of a bunker",id,400)
	# A formation order with a facing.
	game.order_to_point(unit.position+Vector2(60,40),Vector2(1,0))
	await watch("formation move",id,300)
	# Camera away and back while moving.
	f.submit_move(id,unit.position+Vector2(-150,0))
	for i in 60:
		game.focus = World.to_metres(unit.position)+Vector2(900,0)
		game._update_camera()
		await frame()
	await watch("back on screen after a pan",id,200)
	# A still building or vehicle skips pose work once settled, and any change brings it straight back.
	var view := {"members":[]}
	var parked := {"kind":"armored_car","position":Vector2.ZERO,"destination":null,"hp":10.0}
	var skipped := 0
	for i in 180: skipped += int(game._still(view,parked,1.0/30.0)) # 6 s at 30 Hz.
	check(skipped > 45 and skipped < 60,"a still unit settles for 4 s, then is mostly skipped (%d of 180)" % skipped)
	parked.volleys = 1
	check(not game._still(view,parked,1.0/30.0),"a new volley re-poses at once")
	for i in 180: game._still(view,parked,1.0/30.0)
	parked.destination = Vector2.ONE
	check(not game._still(view,parked,1.0/30.0),"a move order re-poses at once")
	check(not game._still(game.unit_nodes[id],f._units[id],1.0/30.0),"infantry keep their own idle rule")
	game.free()
	current_scene = null
	await process_frame
	if failures == 0: print("PASS: infantry models follow their company through 33 ms view syncs (worst member offset %.1f m)" % worst)
	quit(0 if failures == 0 else 1)

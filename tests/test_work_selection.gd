extends SceneTree

const Field = preload("res://campaign/battlefield.gd")
const World = preload("res://shared/world.gd")
var failures := 0
var game

func check(ok: bool, message: String) -> void:
	if not ok:
		failures += 1
		printerr("FAIL: ",message)

func _initialize() -> void:
	call_deferred("_run")

func click(at: Vector3) -> void:
	var screen: Vector2 = game.camera.unproject_position(at)
	for pressed in [true,false]:
		var event := InputEventMouseButton.new()
		event.button_index = MOUSE_BUTTON_LEFT
		event.pressed = pressed
		event.position = screen
		event.global_position = screen
		if pressed: game._unhandled_input(event)
		else: game._input(event)

func shown(view: Dictionary) -> Array:
	return view.members.filter(func(m: Node3D) -> bool: return m.visible)

func _run() -> void:
	root.size = Vector2i(1440,900)
	game = load(ProjectSettings.get_setting("application/run/main_scene")).instantiate()
	root.add_child(game)
	current_scene = game
	game.set_physics_process(false)
	await process_frame
	var f = game.forces
	var view = game.production_view
	f._enemies.clear()
	game.set_fog(false)
	f.field.structures.clear()
	f.field.structure_positions.clear()
	f.work_sites.clear()
	var cell := Field.cell_at(Vector2(330,380))
	var centre: Vector2 = f.field.center_of(cell)
	f.field.structures[cell] = "bunker"
	f.field.structure_positions[cell] = centre
	var pieces := {}
	var offset := 12.0
	for kind in ["wall","trench","minefield"]:
		var piece := Field.fine_key(centre+Vector2(offset,0))
		f.field.structures[piece] = kind
		pieces[kind] = piece
		offset += 4.0
	var squad: Dictionary = f._units.values().filter(func(u): return u.kind == "rifle")[0]
	for unit: Dictionary in f._units.values():
		unit.position = centre+Vector2(-60,-60) if unit != squad else centre
		unit.destination = null
	f._update_cover()
	game.focus = World.to_metres(centre+Vector2(6,0))
	game.altitude = 60.0
	game._update_camera()
	view._sync_works() # Units are drawn before works; in play the next tick catches up.
	game._sync_units(0.0)
	await process_frame

	var squad_view: Dictionary = game.unit_nodes[squad.id]
	var figures := shown(squad_view)
	check(figures.size() == 3,"Three figures stand for the garrison (got %d)" % figures.size())
	check(figures.all(func(m: Node3D) -> bool: return m.scale == Vector3.ONE*game.UNIT_VISUAL_SCALE and m.get_child(0).scale == Vector3.ONE*game.INFANTRY_SCALE),"Garrison figures keep their field size")
	var floor_y: float = view.work_nodes[cell].root.position.y-0.8*view.DefensiveModels.OCCUPANT_SCALE
	check(figures.all(func(m: Node3D) -> bool: return absf(m.global_position.y-floor_y) < 0.05),"Figures stand on the bunker floor")
	var roof: Node3D = view.work_nodes[cell].root.find_child("BK_Roof",true,false)
	check(roof.visible,"Roof shows while the bunker is not selected")
	check(not squad_view.underlay.visible,"No formation disc under the garrison")
	var tag: Label3D = view.work_nodes[cell].label
	check(tag.visible and tag.text == "▮ FRIENDLY IN BUNKER" and tag.modulate == game.BLUE.lightened(0.45),"A tag marks the occupied bunker")
	squad.destination = centre+Vector2(1,0)
	view._sync_works()
	check(not tag.visible,"The tag goes when the company moves out")
	squad.destination = null
	var intruder: Dictionary = squad.duplicate(true)
	intruder.id = "E-TAG"
	intruder.position = centre
	intruder.garrison = true
	squad.position = centre+Vector2(-60,-60)
	f._enemies[intruder.id] = intruder
	view._sync_works()
	check(not tag.visible,"An unobserved enemy is not given away")
	f._visible[intruder.id] = {}
	view._sync_works()
	check(tag.visible and tag.text.contains("ENEMY") and tag.modulate == game.RED.lightened(0.45),"An observed enemy bunker is tagged in red")
	f._visible.erase(intruder.id)
	f._enemies.erase(intruder.id)
	squad.position = centre
	game._sync_units(0.0)

	click(game.ground(centre)+Vector3(5,0,5))
	game._sync_units(0.0)
	check(view.selected_work == cell and game.selected_id == "","Clicking an occupied bunker selects the bunker")
	check(not roof.visible and view.work_ring.visible,"Selected bunker hides its roof and shows a ring")
	check(view.mode() == "work" and view.panel.visible and view.detail.text.contains(squad.id),"Panel names the company inside")
	check(game.status.text.begins_with("Bunker selected"),"Status line names the bunker")

	click(shown(squad_view)[2].global_position+Vector3.UP)
	game._sync_units(0.0)
	check(game.selected_id == squad.id and view.selected_work == null and roof.visible,"Clicking a soldier in the selected bunker selects the company and restores the roof")

	for kind: String in pieces:
		click(game.ground(Field.key_center(pieces[kind])))
		game._sync_units(0.0)
		check(view.selected_work == pieces[kind] and view.mode() == "work","Clicking a %s selects it" % kind)

	# Units standing close by must not steal the click: demolish needs an engineer right there.
	var helper: Dictionary = f._units.values().filter(func(u): return f.builds_works(u))[0]
	for kind in ["wall","minefield"]:
		for unit: Dictionary in [helper,squad]:
			var was: Vector2 = unit.position
			unit.position = Field.key_center(pieces[kind])+Vector2(0,2.5) # About 10 m away.
			unit.destination = null
			game.select_unit("")
			view.selected_work = null
			game._sync_units(0.0)
			click(game.ground(Field.key_center(pieces[kind])))
			game._sync_units(0.0)
			check(view.selected_work == pieces[kind],"A %s is selectable with a %s 10 m away (selected '%s')" % [kind,unit.kind,game.selected_id])
			click(shown(game.unit_nodes[unit.id])[0].global_position+Vector3.UP)
			game._sync_units(0.0)
			check(game.selected_id == unit.id,"Clicking that %s's figure still selects it" % unit.kind)
			unit.position = was
	# A tall wall is also hit by clicking its upper face.
	game.select_unit("")
	game._sync_units(0.0)
	click(game.ground(Field.key_center(pieces.wall),2.4))
	game._sync_units(0.0)
	check(view.selected_work == pieces.wall,"Clicking the top of a wall selects it")

	var site := Field.fine_key(centre+Vector2(24,0))
	f.work_sites[site] = {"kind":"wall","position":Field.key_center(site),"remaining":5.0,"attended":false,"side":"blue","axis":Vector2i.RIGHT}
	game._sync_units(0.0)
	click(game.ground(Field.key_center(site)))
	game._sync_units(0.0)
	check(view.selected_work == site and view.detail.text.begins_with("Under construction"),"A work under construction is selectable")
	f.work_sites.erase(site)
	game._sync_units(0.0)
	check(view.selected_work == null and view.mode() == "" and not view.work_ring.visible,"Removing the selected work clears the selection")

	squad.position = centre+Vector2(0,20)
	squad.destination = squad.position
	f._update_cover()
	game._sync_units(0.0)
	figures = shown(squad_view)
	check(figures.size() > 3 and figures[0].scale == Vector3.ONE*game.UNIT_VISUAL_SCALE and figures[0].get_child(0).scale == Vector3.ONE*game.INFANTRY_SCALE,"Leaving restores the field display")
	# Demolish: needs an engineer or Bulldozer standing beside the structure.
	var builder: Dictionary = f._units.values().filter(func(u): return f.builds_works(u))[0]
	var wall: Vector2i = pieces.wall
	builder.position = Field.key_center(wall)+Vector2(60,0)
	builder.destination = null
	click(game.ground(Field.key_center(wall)))
	game._sync_units(0.0)
	var button: Button = view.drone_buttons["demolish"]
	check(button.disabled and view.detail.text.contains("engineer or Bulldozer"),"No builder nearby: demolish is disabled and says why")
	check(f.demolish(wall) != "" and f.field.structures.get(wall) == "wall","Demolish is refused without a builder")
	builder.position = Field.key_center(wall)+Vector2(6,0)
	builder.destination = builder.position+Vector2(1,0)
	check(f.demolish_error(wall) != "","A builder still driving past does not count")
	builder.destination = null
	game._sync_units(0.0)
	check(not button.disabled,"Builder beside it enables demolish")
	var gold: float = game.economy.gold
	button.pressed.emit()
	check(not f.field.structures.has(wall) and not view.work_nodes.has(wall) and view.selected_work == null,"Demolish removes the wall and clears the selection")
	check(game.economy.gold == gold,"Demolish refunds nothing")

	var pending := Field.fine_key(centre+Vector2(24,0))
	f.work_sites[pending] = {"kind":"wall","position":Field.key_center(pending),"remaining":5.0,"attended":false,"side":"blue","axis":Vector2i.RIGHT}
	builder.position = Field.key_center(pending)+Vector2(6,0)
	builder["work_cell"] = pending
	builder["work_queue"] = [pending]
	check(f.demolish(pending) == "" and not f.work_sites.has(pending),"An unfinished site can be demolished")
	check(not builder.has("work_cell") and builder.work_queue.is_empty(),"Its builder forgets the removed site")

	builder.position = centre+Vector2(6,0)
	var enemy: Dictionary = squad.duplicate(true)
	enemy.id = "E-TEST"
	enemy.position = centre
	enemy.garrison = true
	f._enemies[enemy.id] = enemy
	check(f.demolish_error(cell).begins_with("Enemy"),"A bunker held by enemy infantry cannot be demolished")
	f._enemies.erase(enemy.id)
	squad.position = centre
	squad.destination = null
	f._update_cover()
	check(f.demolish(cell) == "" and not f.field.structures.has(cell) and squad.cover != "Bunker","Demolishing a bunker puts its company back in the open")
	game._sync_units(0.0)
	game._sync_units(0.0)
	check(view.openings.squares.is_empty() and shown(squad_view).size() > 3,"The ground closes and the company returns to the field display")
	game.free()
	if failures == 0: print("PASS: walls, trenches, minefields and bunkers are selectable; garrisons stand inside at normal size")
	quit(1 if failures else 0)

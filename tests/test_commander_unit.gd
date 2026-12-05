extends "res://tests/test_right_drag_formation.gd"

# Commander slice (user, 2026-11-22): recruited at the Barracks, bound with Ctrl+G or Ctrl+1-9, embeds in a unit,
# earns kills as that group kills, steps out when the host dies, survives save/load.
const Prod = preload("res://campaign/production_data.gd")

func key(code: int, ctrl: bool) -> void:
	var event := InputEventKey.new()
	event.keycode = code
	event.pressed = true
	event.ctrl_pressed = ctrl
	root.push_input(event,true)

func _run() -> void:
	var spec: Dictionary = Prod.PRODUCTS.commander
	check(spec.cost == 150.0 and spec.health == 200.0 and spec.members == 1 and spec.building == "barracks" and spec.sheet.attack == 0,"Commander spec: 150g, doubled 200 hp, one person, no attack, from the Barracks")
	check("commander" in Prod.BUILDINGS.barracks.products,"Barracks offers the Commander")

	game = load(ProjectSettings.get_setting("application/run/main_scene")).instantiate()
	root.add_child(game)
	current_scene = game
	game.set_physics_process(false)
	await process_frame
	var f: Forces = game.forces
	f._enemies.clear()
	game.set_fog(false)
	var base := open_point(Vector2(300,330))
	var cdr := f.add_product("commander",open_point(base+Vector2(-20,0)))
	var a := f.add_product("infantry",open_point(base+Vector2(-60,0)))
	var b := f.add_product("infantry",open_point(base+Vector2(60,0)))
	check(f.is_commander(cdr) and f._units[cdr].unarmed and f._units[cdr].hp == 200.0,"A recruited Commander is an unarmed 200 hp unit")
	check(f.submit_attack(cdr,"X") == "%s has no weapon" % cdr,"Commander cannot attack")

	# Ctrl+G with only a Commander is refused; with a group he embeds in the nearest unit (a, not b).
	frame_at(base)
	game.select_unit(cdr)
	key(KEY_G,true)
	check(f.is_commander(cdr),"Commander alone does not embed")
	game.select_unit(a)
	for id in [b,cdr]: game.toggle_unit(id)
	key(KEY_G,true)
	await process_frame
	check(not f._units.has(cdr) and f._units[a].has("commander") and not f._units[b].has("commander"),"Ctrl+G embeds the Commander in the nearest unit")
	check(f._units[a].commander.group.has(a) and f._units[a].commander.group.has(b),"The group is the selection")
	check("CDR" in game.unit_nodes[a].symbol.text,"The host shows a CDR tag")

	# Kills by the host or any group member count; others do not.
	var rival := f.add_product("infantry",open_point(base+Vector2(0,40)))
	var foes: Array = []
	for i in 3:
		f.add_garrison("F%d" % i,open_point(base+Vector2(0,60+i*8)),1.0)
		foes.append("F%d" % i)
	for foe in foes: f._enemies[foe].hp = 0.0
	f._award_kill_xp(f._enemies[foes[0]],a)
	f._award_kill_xp(f._enemies[foes[1]],b)
	f._award_kill_xp(f._enemies[foes[2]],rival)
	check(f._units[a].commander.kills == 2 and f.commander_best_kills == 2,"Host and group kills count for the Commander (2), a stranger's does not")

	# Save/load keeps the embedded Commander and best kills.
	var saved := Save.snapshot(game)
	check(Save.restore(game,saved) == "" and f._units[a].commander.kills == 2 and f.commander_best_kills == 2,"Embedded Commander and kills survive save/load")

	# Ctrl+number stores the control group and binds too.
	var cdr2 := f.add_product("commander",open_point(base+Vector2(-100,10)))
	game.select_unit(b)
	for id in [rival,cdr2]: game.toggle_unit(id)
	key(KEY_2,true)
	check(not f._units.has(cdr2) and game.control_groups[2].size() == 2 and (f._units[b].has("commander") or f._units[rival].has("commander")),"Ctrl+2 stores the group and embeds the Commander")

	# The host dies: the Commander steps out where it fell with his kills and health.
	var spot: Vector2 = f._units[a].position
	f._strike_damage(f._units[a],1.0e9,"")
	var stepped := f._units.values().filter(func(u): return u.get("commander_officer",false) and u.get("cdr_kills",0) == 2)
	check(stepped.size() == 1 and stepped[0].position.distance_to(spot) < 40.0 and stepped[0].hp == 200.0,"The Commander survives his host, keeping 2 kills")
	game.free()
	if failures == 0: print("PASS: Commander recruited, embedded by Ctrl+G / Ctrl+number, earns group kills, survives host and saves")
	quit(1 if failures else 0)

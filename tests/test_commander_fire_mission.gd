extends SceneTree

const Forces = preload("res://campaign/forces.gd")
const Orders = preload("res://campaign/commander/orders.gd")
const Match = preload("res://campaign/commander/match.gd")
const Recorder = preload("res://campaign/commander/recorder.gd")
var failures := 0

class MissionProvider extends RefCounted:
	var gun := ""
	func describe() -> Dictionary: return {"id":"fire-mission-test"}
	func decide(_observation: Dictionary, _actions: Dictionary, _context: Dictionary) -> Dictionary:
		return {"orders":[{"type":"fire_mission","units":[gun],"target":"contact:old","ammo":"HE","quantity":2}]}

func check(ok: bool, message: String) -> void:
	if not ok:
		failures += 1
		printerr("FAIL: ",message)

func view(gun: String) -> Dictionary:
	return {"home":Vector2(450,333),"objectives":[],"contacts":[],"reports":[{"id":"old","position":Vector2(300,333)}],
		"own":{"units":[{"id":gun,"role":"artillery"}],"economy":{}}}

func step(forces) -> void:
	for i in 30: forces.step(1.0/60.0)

func _initialize() -> void:
	for side in ["red","blue"]:
		var f := Forces.new()
		f.theatre = true
		f._units.clear()
		f._enemies.clear()
		var gun: String = f.add_enemy_product("artillery_105",Vector2(450,333)) if side == "red" else f.add_product("artillery_105",Vector2(450,333))
		var roster: Dictionary = f._enemies if side == "red" else f._units
		roster[gun].gun_deployment = 1.0
		var enemy: String = f.add_product("infantry",Vector2(150,333)) if side == "red" else f.add_enemy_product("infantry",Vector2(150,333))
		var foes: Dictionary = f._units if side == "red" else f._enemies
		var hp: float = foes[enemy].hp
		var book := Orders.new()
		book.faction = side
		var old := view(gun)
		var current := old.duplicate(true)
		current.reports[0].position = Vector2(350,333)
		var command := {"type":"fire_mission","units":[gun],"target":"contact:old","ammo":"HE","quantity":2}
		var result := book.execute(command,current,f,0.0,{"decision_observation":old})
		check(result.status == "accepted",side+": stale-contact mission accepted")
		if result.status != "accepted": continue
		check(roster[gun].fire_mission.point == Vector2(300,333),side+": aim binds to request report, not later knowledge")
		var saved: Dictionary = bytes_to_var(var_to_bytes(roster[gun]))
		check(saved.fire_mission == roster[gun].fire_mission,side+": mission state survives binary save round trip")
		step(f)
		roster[gun].reload = 0.0
		step(f)
		roster[gun].reload = 0.0
		step(f)
		check(roster[gun].get("volleys",0) == 2 and not roster[gun].has("fire_mission"),side+": exactly two salvos, then hold fire")
		check(roster[gun].aim == Vector2(300,333) and foes[enemy].hp == hp,side+": unseen enemy movement is not tracked")
		command.ammo = "smoke"
		command.quantity = 1
		check(book.execute(command,old,f,2.0).status == "accepted",side+": smoke mission accepted")
		step(f)
		check(f.shell_effects.any(func(e): return e.type == "smoke" and e.position == Vector2(300,333)),side+": smoke uses existing effects")
		roster[gun].reload = 0.0
		book.execute(command,old,f,3.0)
		book.execute({"type":"hold","units":[gun]},old,f,3.0)
		check(not roster[gun].has("fire_mission"),side+": hold cancels a mission")
		command.quantity = 0
		check(Orders.validate(command,old) != "",side+": zero salvos rejected")
		command.quantity = 1
		command.ammo = "HE"
		var friend: String = f.add_enemy_product("infantry",Vector2(300,333)) if side == "red" else f.add_product("infantry",Vector2(300,333))
		check(book.execute(command,old,f,3.0).status == "accepted",side+": friendly proximity permits HE mission")
	var provider := MissionProvider.new()
	var m := Match.new({"match_id":"test-commander-fire-mission","provider":provider,"capture_spatial":true,"record":true})
	provider.gun = m.forces.add_enemy_product("artillery_105",Vector2(450,333))
	m.forces._enemies[provider.gun].gun_deployment = 1.0
	m.knowledge.reports.old = {"id":"old","kind":"rifle","type":"unit","position":Vector2(300,333),"last_seen":-120.0,"hp_fraction":1.0}
	m._decide("tick")
	m.recorder.close()
	m.recorder = null
	var rows := Recorder.read_lines("res://data/matches/test-commander-fire-mission/decisions.jsonl")
	check(rows.size() == 1 and rows[0].decision.orders[0].type == "fire_mission" and rows[0].decision.executions[0].status == "accepted","Normal decision records legal mission and execution")
	DirAccess.make_dir_recursive_absolute(ProjectSettings.globalize_path("res://outputs/commander-fire-review"))
	var file := FileAccess.open("res://outputs/commander-fire-review/record.json",FileAccess.WRITE)
	file.store_string(JSON.stringify(rows[0]))
	file.close()
	if failures == 0: print("PASS: both factions, frozen last-known aim, bounded HE/smoke, safety, cancellation, save state, normal recording")
	quit(0 if failures == 0 else 1)

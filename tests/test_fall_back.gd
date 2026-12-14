extends SceneTree

# Fall Back (retrograde drill): halves take turns, one suppresses while the other bounds to the rally point;
# other orders, losses, save/load and the world order.
const Data = preload("res://campaign/production_data.gd")
const Forces = preload("res://campaign/forces.gd")
const Balance = preload("res://campaign/balance.gd")
const Save = preload("res://world/world_save.gd")
const AT := Vector2(300,333)
var failures := 0
var game

func check(ok: bool, message: String) -> void:
	if not ok:
		failures += 1
		printerr(message)

func _initialize() -> void:
	call_deferred("_run")

# Four squads in a line across the retreat, an unarmed enemy to the east, rally point to the west.
func setup() -> Array:
	var f: Forces = game.forces
	f._units.clear()
	f._enemies.clear()
	f._neutrals.clear()
	f.rounds.clear()
	f.retro_drills.clear()
	f.field.structures.clear()
	game.production_view.production.buildings.clear()
	f.set_world_buildings({})
	var ids: Array = []
	for i in 4:
		ids.append(f.add_product("infantry",AT+Vector2(0,i*4-6)))
	var foe: Dictionary = f._enemies[f.add_enemy_product("infantry",AT+Vector2(20,0))]
	foe.unarmed = true
	foe.hp = 100000.0
	foe.max_hp = 100000.0
	f._update_observations()
	return ids

func moving(ids: Array) -> Array:
	return ids.filter(func(id): return game.forces._units[id].destination != null)

func _run() -> void:
	game = load(ProjectSettings.get_setting("application/run/main_scene")).instantiate()
	root.add_child(game)
	current_scene = game
	game.set_physics_process(false)
	await process_frame
	check(Balance.load_workbook() and Data.SETTINGS.retro_bound_m == 30.0 and Data.SETTINGS.unit_smoke == 1.0,"The workbook supplies the bound length and smoke per unit")
	Data.SETTINGS.unit_smoke = 0.0 # The drill itself first; smoke has its own check.
	var f: Forces = game.forces
	var ids := setup()
	var rally := AT+Vector2(-60,0)
	check(f.start_fall_back([ids[0]],rally) != "","One squad cannot run the drill")
	check(f.start_fall_back(ids,rally) == "","The drill starts")
	var drill: Dictionary = f.retro_drills[0]
	var first := moving(ids)
	var covering: Array = ids.filter(func(id): return not first.has(id))
	var foe: Dictionary = f._enemies.values()[0]
	check(first.size() == 2 and covering.all(func(id): return f._units[id].get("focus") == foe.id and not f._units[id].has("suppress_at")),"One half moves at once while the other covers with aimed fire")
	var turns := 0
	var mover: int = drill.mover
	var both := false
	for i in 4000:
		f.step(0.05)
		if f.retro_drills.is_empty(): break
		if drill.mover != mover:
			mover = drill.mover
			turns += 1
		var now := moving(ids)
		both = both or drill.halves.all(func(h): return h.any(func(id): return now.has(id)))
	check(f.retro_drills.is_empty() and turns >= 3,"The halves swap and the drill ends (%d swaps)" % turns)
	check(not both,"Only one half moves at a time")
	check(foe.hp < foe.max_hp,"The covering half hits the enemy")
	check(ids.all(func(id): return f._units[id].position.distance_to(drill.goals[id]) < 2.0 and f._units[id].destination == null and not f._units[id].has("retro") and not f._units[id].has("suppress_at") and not f._units[id].has("focus")),"Both halves reach the rally point and stop")

	# Cover concentrates on the nearest of two pursuers.
	ids = setup()
	var close: Dictionary = f._enemies.values()[0]
	var far: String = f.add_enemy_product("infantry",AT+Vector2(24,6))
	f._enemies[far].unarmed = true
	f._update_observations()
	f.start_fall_back(ids,rally)
	check(ids.all(func(id): return moving(ids).has(id) or f._units[id].get("focus") == close.id),"All cover on the nearest pursuer")

	# Every covering unit throws its one smoke; it refills only stopped near the building that makes it.
	Data.SETTINGS.unit_smoke = 1.0
	ids = setup()
	f.shell_effects.clear()
	var hunter: Dictionary = f._enemies.values()[0]
	f.start_fall_back(ids,rally)
	drill = f.retro_drills[0]
	var threw: Array = ids.filter(func(id): return f._units[id].has("smoke_used"))
	check(threw == ids.filter(func(id): return drill.halves[1-drill.mover].has(id)) and f.shell_effects.size() == threw.size() and threw.size() == 2,"Each covering unit throws smoke")
	check(f.shell_effects.all(func(e): return e.type == "smoke" and e.position.x > AT.x and e.position.x < hunter.position.x) and threw.all(func(id): return f._screened(f._units[id].position,hunter.position)),"Each screen hides the pursuer from its thrower")
	check(f.shell_effects.all(func(e): return is_equal_approx(float(e.radius),Forces.SMOKE_RADIUS*0.25)),"Infantry smoke is a quarter of an artillery screen")
	var squad: Dictionary = f._units[threw[0]]
	f.submit_stop(squad.id)
	var barracks: String = game.production_view.production.add_building("barracks",squad.position+Vector2(-150,0),true)
	f.set_world_buildings(game.all_buildings())
	for i in 20: f.step(0.05)
	check(f.smoke_left(squad) == 0,"No refill away from a Barracks")
	game.production_view.production.buildings[barracks].position = squad.position+Vector2(-40,0)
	f.set_world_buildings(game.all_buildings())
	f.submit_move(squad.id,squad.position+Vector2(0,10))
	for i in 12: f.step(0.05)
	check(f.smoke_left(squad) == 0,"No refill on the move")
	f.submit_stop(squad.id)
	for i in 20: f.step(0.05)
	check(f.smoke_left(squad) == 1,"A stopped squad refills at the Barracks")
	game.production_view.production.buildings.clear()
	f.set_world_buildings({})
	f.shell_effects.clear()
	Data.SETTINGS.unit_smoke = 0.0

	# Lost sight: the covering half suppresses where the enemy was last seen.
	ids = setup()
	f.start_fall_back(ids,rally)
	drill = f.retro_drills[0]
	var last: Vector2 = drill.threat
	f._enemies.clear()
	f._update_observations()
	for i in 20: f.step(0.05)
	check(drill.halves[1-drill.mover].any(func(id): return f._units[id].get("suppress_at") == last),"With nothing in sight the cover suppresses the last position")

	ids = setup()
	f.start_fall_back(ids,rally)
	drill = f.retro_drills[0]
	var pulled: String = drill.halves[0][0]
	f.submit_move(pulled,AT+Vector2(0,40))
	for i in 20: f.step(0.05)
	check(not drill.halves[0].has(pulled) and f.retro_drills.size() == 1,"Another order takes just that squad out")
	f.submit_stop(drill.halves[0][0])
	for i in 20: f.step(0.05)
	check(f.retro_drills.is_empty() and drill.halves[1].all(func(id): return f._units[id].destination != null and f._units[id].destination.distance_to(drill.goals[id]) < 2.0),"With one half gone the other goes straight back")

	ids = setup()
	f.start_fall_back(ids,rally)
	for i in 40: f.step(0.05)
	var leg: int = f.retro_drills[0].leg
	var saved: Dictionary = Save.snapshot(game)
	check(Save.restore(game,saved) == "","A world mid-drill restores")
	f = game.forces
	check(f.retro_drills.size() == 1 and f.retro_drills[0].leg == leg,"Save keeps the drill")
	for i in 4000:
		f.step(0.05)
		if f.retro_drills.is_empty(): break
	check(f.retro_drills.is_empty() and ids.all(func(id): return f._units[id].position.x < AT.x-55.0),"The restored drill finishes")

	# The normal entry point: select, order card, left-click.
	ids = setup()
	game.select_unit(ids[0])
	game.selected_group.assign(ids)
	game.production_view.refresh()
	check(game.production_view.order_buttons.has("fall_back"),"The order bar offers Fall Back")
	game.focus = AT
	game._update_camera()
	check(game.begin_order("fall_back") and game.carry_out_order(game.screen_position(AT+Vector2(-20,0))),"Click sets the rally point")
	check(game.forces.retro_drills.size() == 1 and game.pending_order == "","The click starts the drill")
	# A spotted enemy far beyond either side's reach is no pursuer: no smoke, no area fire at it (audit 2026-11-27, item 4).
	Data.SETTINGS.unit_smoke = 1.0
	f = game.forces
	ids = setup()
	f.shell_effects.clear()
	var distant: Dictionary = f._enemies.values()[0]
	distant.position = AT+Vector2(f.direct_reach(distant)*2.5,0)
	for id: String in ids: f._units[id].sight = 400.0
	f._update_observations()
	check(f._visible.has(distant.id),"The distant enemy is seen")
	f.start_fall_back(ids,rally)
	for i in 20: f.step(0.05)
	check(f.shell_effects.is_empty() and ids.all(func(id): return not f._units[id].has("smoke_used") and not f._units[id].has("suppress_at")) and not f.retro_drills[0].has("threat"),"No smoke or area fire at a far-off enemy")
	ids = setup() # The same enemy within its reach of one covering squad still draws smoke.
	f.shell_effects.clear()
	f.start_fall_back(ids,rally)
	check(f.shell_effects.size() == 2,"A close pursuer still draws smoke")

	# Playing Red (two-site development mode): the drill runs on Red's roster against Blue (audit item 2).
	setup()
	f._units.clear() # setup's armed Blue squads would stand on the Red squads and shoot them.
	f._enemies.clear()
	f.shell_effects.clear()
	f.controlled_side = "red"
	var reds: Array = []
	for i in 4: reds.append(f.add_enemy_product("infantry",AT+Vector2(0,i*4-6)))
	var blue: Dictionary = f._units[f.add_product("infantry",AT+Vector2(20,0))]
	blue.unarmed = true
	blue.hp = 100000.0
	blue.max_hp = 100000.0
	f._update_observations()
	check(f.start_fall_back(reds,rally) == "","Red can start the drill")
	var red_drill: Dictionary = f.retro_drills[0] if not f.retro_drills.is_empty() else {}
	check(f.shell_effects.size() == 2 and reds.filter(func(id): return f._enemies[id].has("smoke_used")).size() == 2,"Red's covering half throws smoke at the Blue pursuer")
	# Smoke correctly conceals the pursuer. Test visible covering fire separately
	# after proving smoke was thrown; do not require aimed shots through opaque smoke.
	f.shell_effects.clear()
	f._update_observations()
	var thrower: Array = reds.filter(func(id): return f._enemies[id].has("smoke_used"))
	var red_squad: Dictionary = f._enemies[thrower[0]] if not thrower.is_empty() else {}
	for i in 4000:
		f.step(0.05)
		if f.retro_drills.is_empty(): break
	check(f.retro_drills.is_empty() and red_drill.get("leg",0) >= 3 and reds.all(func(id): return f._enemies[id].position.distance_to(red_drill.goals[id]) < 2.0 and not f._enemies[id].has("retro")),"Red's halves bound back to the rally point")
	check(blue.hp < blue.max_hp,"Red's cover fires on the pursuer")
	f.set_world_buildings({"red_barracks":{"id":"red_barracks","kind":"barracks","position":red_squad.position+Vector2(-40,0),"hp":1000.0,"max_hp":1000.0}})
	for i in 20: f.step(0.05)
	check(f.smoke_left(f._enemies[red_squad.id]) == 1,"A stopped Red squad refills at a Red Barracks")
	# Red through the world's order card and a click.
	var site: String = game.map_site_id
	game.map_site_id = "red_north"
	f.retro_drills.clear()
	reds.clear()
	for i in 4: reds.append(f.add_enemy_product("infantry",AT+Vector2(0,i*4-6)))
	game.select_unit(reds[0])
	game.selected_group.assign(reds)
	game.production_view.refresh()
	check(game.production_view.order_buttons.has("fall_back"),"Playing Red, the order bar offers Fall Back")
	game.focus = AT
	game._update_camera()
	check(game.begin_order("fall_back") and game.carry_out_order(game.screen_position(AT+Vector2(-20,0))),"Playing Red, the click sets the rally point")
	check(f.retro_drills.size() == 1 and f.retro_drills[0].side == "red" and reds.all(func(id): return f._enemies[id].has("retro")),"Playing Red, the click starts a Red drill")
	game.map_site_id = site
	f.controlled_side = "blue"
	# A commander's withdraw order smokes too (playtest 2026-12-14: Red never smoked to flee).
	f.retro_drills.clear()
	f.shell_effects.clear()
	f._enemies.clear()
	var fleeing: Array = []
	for i in 2: fleeing.append(f.add_enemy_product("infantry",AT+Vector2(0,i*4)))
	f._update_observations()
	var red_orders = preload("res://campaign/commander/orders.gd").new()
	red_orders.orders["O-001"] = {"id":"O-001","type":"withdraw","units":fleeing.duplicate(),"target":"home","point":null,"status":"accepted"}
	red_orders.track(f,0.0)
	check(f.shell_effects.size() == 2 and fleeing.all(func(id): return f._enemies[id].has("smoke_used")),"Red withdrawing under a commander's order throws smoke at the pursuer")
	red_orders.track(f,0.1)
	check(f.shell_effects.size() == 2,"Each unit throws its smoke once")
	game.free()
	current_scene = null
	await process_frame
	if failures == 0:
		print("PASS: fall back by halves, other orders, losses, save and the world order")
	quit(1 if failures > 0 else 0)

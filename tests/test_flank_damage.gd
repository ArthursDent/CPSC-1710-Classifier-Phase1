extends SceneTree

# Flank damage: front/side/rear multipliers on direct fire, what has no flank, how a formation turns, and the world.
const Data = preload("res://campaign/production_data.gd")
const Forces = preload("res://campaign/forces.gd")
const Balance = preload("res://campaign/balance.gd")
const Combat = preload("res://campaign/combat.gd")
const AT := Vector2(300,333)
var failures := 0

func check(ok: bool, message: String) -> void:
	if not ok:
		failures += 1
		printerr(message)

func _initialize() -> void:
	call_deferred("_run")

# Total damage of one seeded volley at a target facing right, with the shooter in direction `from`.
func volley(f: Forces, shooter: Dictionary, target: Dictionary, from: Vector2, area := false) -> float:
	shooter.position = target.position+from*20.0
	target.watch_direction = Vector2.RIGHT
	var total := 0.0
	f.rounds.clear()
	for i in 20: # Same dice for every direction.
		f.combat_rng.seed = i
		shooter.basic_ammo = shooter.basic_ammo_max.duplicate() # Measure damage, not the basic load running dry.
		if area: f._fire_area(shooter,target.position)
		else: f._fire(shooter,target,"blue",1.0)
	for flying: Dictionary in f.rounds:
		total += float(flying.damage)
	f.rounds.clear()
	return total

func _rules() -> void:
	Data.reset()
	var f := Forces.new()
	f.theatre = true
	var shooter: Dictionary = f._units[f.add_product("infantry",AT+Vector2(20,0))]
	var target: Dictionary = f._enemies[f.add_enemy_product("infantry",AT)]
	for area: bool in [false,true]:
		var front := volley(f,shooter,target,Vector2.RIGHT,area)
		var label := "Area fire" if area else "Aimed fire"
		check(front > 0.0,label+" lands hits")
		check(is_equal_approx(volley(f,shooter,target,Vector2.DOWN,area),front*1.5),label+" does 1.5x from a side")
		check(is_equal_approx(volley(f,shooter,target,Vector2.UP,area),front*1.5),label+" does 1.5x from the other side")
		check(is_equal_approx(volley(f,shooter,target,Vector2.LEFT,area),front*2.0),label+" does 2x from the rear")
	target.watch_direction = Vector2.RIGHT
	var behind := AT+Vector2(-20,0)
	target["cover"] = "Bunker"
	check(f.flank_multiplier(behind,target) == 1.0,"A bunker has no flank")
	target.erase("cover")
	check(f.flank_multiplier(behind,{"kind":"large_drone","position":AT,"watch_direction":Vector2.RIGHT}) == 1.0,"A UAV has no flank")
	check(f.flank_multiplier(behind,{"kind":"barracks","position":AT,"watch_direction":Vector2.RIGHT}) == 1.0,"A building has no flank")

	# Turning. The shooter is behind an idle target.
	shooter.position = behind
	target.reload = 0.0
	target["threat_from"] = shooter.position
	target["threat_at"] = f.combat_clock
	f._turn_formations(0.1)
	check(target.watch_direction.is_equal_approx(Vector2.LEFT),"An idle formation turns to face fire at once")
	target.watch_direction = Vector2.RIGHT
	target["suppression"] = 20.0
	f._turn_formations(1.0)
	check(is_equal_approx(absf(target.watch_direction.angle_to(Vector2.RIGHT)),PI/4.0*Combat.turn_scale(target)),"A suppressed formation turns up to 45 degrees a second, slower the more suppressed it is")
	target.erase("suppression")
	target.watch_direction = Vector2.RIGHT
	target.reload = 0.5
	target["aim"] = AT+Vector2(0,20)
	f._turn_formations(0.1)
	check(target.watch_direction.is_equal_approx(Vector2.DOWN),"A formation that is shooting keeps facing its target, not the flanker")
	target.watch_direction = Vector2.UP
	target["moved"] = true
	f._turn_formations(0.1)
	check(target.watch_direction == Vector2.UP and not target.has("moved"),"A moving formation faces its travel direction")

func _run() -> void:
	_rules()
	var game = load(ProjectSettings.get_setting("application/run/main_scene")).instantiate()
	root.add_child(game)
	current_scene = game
	game.set_physics_process(false)
	await process_frame
	check(Balance.load_workbook() and Data.SETTINGS.flank_side_damage == 1.5 and Data.SETTINGS.flank_rear_damage == 2.0 \
		and Data.SETTINGS.flank_turn_rate == 45.0,"The workbook supplies the flank numbers")
	var f: Forces = game.forces
	f._units.clear()
	f._enemies.clear()
	f._neutrals.clear()
	f.field.structures.clear()
	game.production_view.production.buildings.clear()
	f.set_world_buildings({})
	var shooter: Dictionary = f._units[f.add_product("infantry",AT+Vector2(-7,0))] # Close enough to pin at full accuracy.
	var target: Dictionary = f._enemies[f.add_enemy_product("infantry",AT)]
	target.unarmed = true
	target.hp = 10000.0
	target.max_hp = 10000.0
	target.watch_direction = Vector2.RIGHT
	f._update_observations()
	f.step(0.05)
	check(not f.rounds.is_empty(),"The squad opens fire in the world")
	var rear: float = f.rounds[0].per_hit
	check(target.watch_direction == Vector2.RIGHT,"The first volley catches the target still facing away")
	for i in 20: f.step(0.05)
	check(target.watch_direction.dot(Vector2.LEFT) < 0.9 and not target.watch_direction.is_equal_approx(Vector2.RIGHT),"Under suppression it is still turning after a second")
	for i in 300: f.step(0.05) # A pinned formation turns at a third of the rate (Concept 1).
	check(target.watch_direction.dot(Vector2.LEFT) > 0.99,"The target turns to face its attacker: %s" % target.watch_direction)
	check(shooter.watch_direction.dot(Vector2.RIGHT) > 0.99,"The shooter faces its target")
	for i in 40:
		if not f.rounds.is_empty(): break
		f.step(0.05)
	check(not f.rounds.is_empty() and is_equal_approx(f.rounds[-1].per_hit*2.0,rear),"Once it has turned, the same attack does half as much")
	game._sync_units(0.1)
	game.free()
	current_scene = null
	await process_frame
	if failures == 0:
		print("PASS: front, side and rear damage, exclusions, turning and the world")
	quit(1 if failures > 0 else 0)

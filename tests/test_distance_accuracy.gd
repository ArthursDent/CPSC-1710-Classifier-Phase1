extends "res://tests/test_right_drag_formation.gd"

# Distance accuracy (user, 2026-11-27): direct fire from infantry and vehicles is full accuracy to a quarter of
# weapon range and falls to half at maximum range; no close-range bonus. Both sides, through the world's forces.
const Combat = preload("res://campaign/combat.gd")

# Share of rounds that hit over many seeded volleys with `shooter` at `share` of `reach` from a still target.
func hit_rate(f: Forces, shooter: Dictionary, target: Dictionary, share: float, reach: float, area := false) -> float:
	shooter.position = target.position+Vector2(reach*share,0)
	var fired := 0
	var hits := 0
	for i in 600:
		f.combat_rng.seed = i
		shooter.basic_ammo = shooter.basic_ammo_max.duplicate() # 600 volleys outlast the basic load.
		if area: f._fire_area(shooter,target.position)
		else: f._fire(shooter,target,"blue",1.0)
		var landed: Array = f.shots.back().rounds
		fired += landed.size()
		hits += landed.filter(func(r): return r.hit).size()
		f.shots.clear()
		f.rounds.clear()
	return float(hits)/maxf(fired,1)

func near(value: float, expected: float, label: String) -> void:
	check(absf(value-expected) <= 0.025,"%s: %.3f, expected %.3f" % [label,value,expected])

func _run() -> void:
	check(Combat.range_accuracy(0.0,100.0) == 1.0 and Combat.range_accuracy(25.0,100.0) == 1.0,"Full accuracy to a quarter of range, with no close-range bonus")
	check(is_equal_approx(Combat.range_accuracy(62.5,100.0),0.75) and is_equal_approx(Combat.range_accuracy(100.0,100.0),0.5),"Then a straight fall to half at maximum range")

	game = load(ProjectSettings.get_setting("application/run/main_scene")).instantiate()
	root.add_child(game)
	current_scene = game
	game.set_physics_process(false)
	await process_frame
	var f: Forces = game.forces
	f._units.clear()
	f._enemies.clear()
	var at := open_point(Vector2(300,333))
	var blue: Dictionary = f._units[f.add_product("infantry",at)]
	var red: Dictionary = f._enemies[f.add_enemy_product("infantry",at+Vector2(10,0))]
	var reach: float = f.direct_reach(blue)
	var base: float = blue.accuracy*Combat.ACCURACY_BY_LEVEL[Combat.unit_level(blue)-1]
	var spots := {"blue":blue.position,"red":red.position}
	for pair: Array in [["Player",blue,red,"red"],["Enemy",red,blue,"blue"]]:
		var shooter: Dictionary = pair[1]
		var target: Dictionary = pair[2]
		target.position = spots[pair[3]]
		var aimed: float = shooter.accuracy*Combat.ACCURACY_BY_LEVEL[Combat.unit_level(shooter)-1]
		near(hit_rate(f,shooter,target,0.2,reach),aimed,"%s infantry inside a quarter of range" % pair[0])
		near(hit_rate(f,shooter,target,1.0,reach),aimed*0.5,"%s infantry at maximum range" % pair[0])
	red.position = spots.red
	var close := hit_rate(f,blue,red,0.2,reach,true)
	near(hit_rate(f,blue,red,1.0,reach,true),close*0.5,"Area fire at maximum range")
	var car: Dictionary = f._units[f.add_product("bmp2",at+Vector2(0,20))]
	near(hit_rate(f,car,red,1.0,f.direct_reach(car)),car.accuracy*0.5,"A vehicle at maximum range")
	var javelin := {"range":reach*2.0}
	check(is_equal_approx(f._volley_reach(reach,javelin,10.0,2.0),reach),"A Javelin squad shooting mostly rifles uses rifle range")
	check(is_equal_approx(f._volley_reach(reach,javelin,1.0,20.0),reach*2.0),"When the Javelin does most of the damage it uses the Javelin's range")

	# The normal combat step: the same squad lands fewer rounds from near maximum range.
	var landed := {}
	for share: float in [0.2,0.95]:
		f._units.clear()
		f._enemies.clear()
		f.rounds.clear()
		var shooter: Dictionary = f._units[f.add_product("infantry",at)]
		var foe: Dictionary = f._enemies[f.add_enemy_product("infantry",at+Vector2(reach*share,0))]
		shooter.sight = 400.0
		foe.disengage = true
		foe.max_hp = 1.0e9
		foe.hp = 1.0e9
		f.combat_rng.seed = 7
		f._update_observations()
		for i in 600: f.step(0.05)
		landed[share] = 1.0e9-foe.hp
	check(landed[0.2] > 0.0 and landed[0.95] < landed[0.2]*0.65,"In play, long-range fire does less (%.0f near, %.0f far)" % [landed[0.2],landed[0.95]])
	game.free()
	if failures == 0: print("PASS: Distance accuracy")
	quit(1 if failures else 0)

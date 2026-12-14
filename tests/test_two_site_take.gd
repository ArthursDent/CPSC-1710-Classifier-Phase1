extends SceneTree

# Project 1 fronts start (planning/three-projects.md): what a forward outpost is worth and how it changes hands,
# through the normal world entry point. Each sub-test opens a fresh fronts game and frees it before the next.
const Map = preload("res://shared/two_site_map.gd")
const World = preload("res://shared/world.gd")
const Field = preload("res://campaign/battlefield.gd")
const Save = preload("res://world/world_save.gd")
const Economy = preload("res://campaign/economy.gd")
const Balance = preload("res://campaign/balance.gd")
const Data = preload("res://campaign/production_data.gd")
const MapStart = preload("res://world/two_site_start.gd")
const OutpostCapture = preload("res://campaign/outpost_capture.gd")
const FRONT_ARMY := ["engineer","engineer_technical","infantry","infantry","technical","technical"]
var failures := 0
var game

func check(ok: bool, message: String) -> void:
	if not ok:
		failures += 1
		printerr("FAIL: "+message)

func _initialize() -> void:
	call_deferred("_run")

func _run() -> void:
	await income_case()
	await take_case()
	if failures == 0:
		print("PASS: fronts income (10 g/min base, +10 gold and +10 population per held outpost), smoke at any Logistics Center, kits at a Barracks; Red's mirrored side, outposts taken by standing 30 s, flips with buildings and Tab, save, win and loss")
	quit(1 if failures > 0 else 0)

func open_fronts() -> void:
	game = load(ProjectSettings.get_setting("application/run/main_scene")).instantiate()
	game.map_options = {"site":"blue_north","template":"fronts"}
	root.add_child(game)
	for faction: String in ["blue","red"]: game.forces.research[faction].completed.specialist = true # Service checks use unlocked launchers.
	current_scene = game
	game.set_physics_process(false)
	game.set_process(false)
	await process_frame

func close_game() -> void:
	game.free()
	game = null
	current_scene = null
	await process_frame

func tick(seconds: float) -> void:
	for i in roundi(seconds/0.05): game._physics_process(0.05)

# --- Slice 2c: the fronts start's shared economy has a 10 gold a minute base income; each held forward outpost (not
# taken by the enemy) adds a flat 10 gold and 10 population a minute. Fall Back smoke refills at any Logistics
# Center; infantry kits are trained at a Barracks only.

# Gold and population gained over one second, less the hub's own baseline (mining, growth) measured the same way.
func gained() -> Vector2:
	var economy = game.economy
	var before := Vector2(economy.gold,economy.population)
	tick(1.0)
	return Vector2(economy.gold,economy.population)-before

func logistics_center(site: String) -> Dictionary:
	return game.registry.records[site].production.buildings.values().filter(func(b): return b.kind == "logistics_center")[0]

func income_case() -> void:
	check(Balance.load_workbook(),"The workbook loads")
	check(Data.SETTINGS.fronts_base_income == 10.0 and Data.SETTINGS.outpost_gold == 10.0 and Data.SETTINGS.outpost_population == 10.0,"The workbook supplies the outpost income settings")
	var rule := Economy.new()
	rule.income_per_minute = 250.0
	check(is_equal_approx(rule.outpost_gold_rate(),10.0),"An outpost adds a flat 10 g/min whatever the base rate")
	var gold := rule.gold
	rule.step_outposts(60.0,2)
	check(is_equal_approx(rule.gold-gold,20.0),"Two outposts add twice that (%.1f)" % (rule.gold-gold))

	await open_fronts()
	game.auto_haul = false
	var economy = game.economy
	check(is_equal_approx(economy.income_per_minute,10.0),"The fronts start's base income is 10 g/min (%.1f)" % economy.income_per_minute)
	check(game.registry.held_outposts() == 2,"Both forward outposts are held at the start")
	var both := gained()
	# Lose the north outpost (slice 3a: held means not taken): it no longer pays.
	game.registry.outposts.blue_north.owner = "red"
	MapStart.flip_outpost(game,"blue_north")
	check(game.registry.held_outposts() == 1,"A lost outpost is not held")
	var one := gained()
	check(absf((both.x-one.x)-10.0/60.0) < 0.02,"Each held outpost adds 10 gold a minute (difference %.3f a second)" % (both.x-one.x))
	check(absf((both.y-one.y)-10.0/60.0) < 0.02,"Each held outpost adds 10 population a minute (difference %.3f a second)" % (both.y-one.y))
	var expected: float = (10.0+10.0)/60.0 # Base income plus one outpost.
	for record: Dictionary in game.registry.records.values(): expected += game.mining.baseline_rate(record.production)
	check(absf(one.x-expected) < 0.05,"With one outpost: base 10 + 10 g/min plus mining (%.3f, expected %.3f)" % [one.x,expected])

	# Rearmament at the south outpost's Logistics Center: a Javelin fitted there and spent smoke refilled.
	var centre: Dictionary = logistics_center("blue_south")
	var squads: Array = game.forces._units.values().filter(func(u): return u.get("home_site_id","") == "blue_south" and u.get("variant","") == "infantry")
	var squad: Dictionary = squads[0]
	squad.position = centre.position+Vector2(0.0,30.0)
	squad.destination = null
	squad["smoke_used"] = 1
	economy.gold = 1000.0
	game.registry.activate(game,"blue_south")
	var production = game.registry.records.blue_south.production
	var error: String = production.start_javelin_training(squad.id,game.forces,economy)
	check(error.begins_with("Needs an operational Barracks within"),"An outpost's Logistics Center does not train Javelins: "+error)
	tick(1.0)
	check(not squad.has("smoke_used"),"Its spent smoke is refilled at the Logistics Center")
	var barracks: Dictionary = game.registry.records.blue_hub.production.buildings.values().filter(func(b): return b.kind == "barracks")[0]
	squad.position = barracks.position+Vector2(0.0,30.0)
	squad.destination = null
	squad.route = PackedVector2Array()
	error = production.start_javelin_training(squad.id,game.forces,economy)
	check(error == "","The squad can be fitted near the hub's Barracks: "+error)
	var saved := Save.snapshot(game)
	check(Save.restore(game,saved) == "","The game restores mid-fit")
	check(is_equal_approx(game.economy.income_per_minute,10.0) and game.registry.held_outposts() == 1,"Base income and the lost outpost survive the save")
	squad = game.forces._units[squad.id]
	for i in 1200:
		game._physics_process(0.05)
		if game.forces.has_kit(squad,"javelin"): break
	check(game.forces.has_kit(squad,"javelin"),"The Javelin fit finishes at the Barracks")
	await close_game()

# --- Slice 3a (user 2026-11-28): Red's side mirrors Blue's in the fronts start (an outpost with trench, two bunkers
# and a Logistics Center plus the starting army at each forward site; the rear hub's buildings, Bulldozer and Miner).
# An outpost is taken by the other side's infantry standing in its zone (50 m round the trench's middle) for 30 s with
# none of the holder's infantry or combat vehicles there. It flips: buildings, income and Tab access. Holding both
# enemy outposts wins; the enemy holding both of yours loses, and play stops.
func near_point(site: String, at: Vector2) -> bool:
	return at.distance_to(Map.site_anchor(site))*World.METRES_PER_UNIT < 400.0

func red_structures(site: String) -> Array:
	return game.forces._enemies.values().filter(func(u): return u.get("structure",false) and u.get("home_site_id","") == site).map(func(u): return u.kind)

# Clears the holder's fighting units from a site and stands two of the taker's infantry squads in its zone.
func assault(site: String, taker: String) -> Array:
	var zone: Vector2 = game.registry.outposts[site].position
	for roster: Dictionary in [game.forces._units,game.forces._enemies]:
		for id: String in roster.keys():
			if not roster[id].get("structure",false) and roster[id].position.distance_to(zone) < 120.0: roster.erase(id)
	var ids := []
	for i in 2:
		var at := zone+Vector2(0.0,4.0*i-2.0)
		ids.append(game.forces.add_product("infantry",at) if taker == "blue" else game.forces.add_enemy_product("infantry",at))
		(game.forces._units if taker == "blue" else game.forces._enemies)[ids[-1]].unarmed = true # Stand only: armed, they would raze the Logistics Center.
	return ids

func rule_checks() -> void:
	var outposts := {}
	for site: String in ["blue_north","blue_south","red_north","red_south"]:
		outposts[site] = OutpostCapture.outpost(Vector2.ZERO,site.get_slice("_",0))
	check(OutpostCapture.result(outposts,"blue") == "","No result at the start")
	outposts.red_north.owner = "blue"
	check(OutpostCapture.result(outposts,"blue") == "" and OutpostCapture.held(outposts,"blue") == 3,"One enemy outpost is not a win")
	outposts.red_south.owner = "blue"
	check(OutpostCapture.result(outposts,"blue") == "victory","Both enemy outposts win")
	outposts.red_north.owner = "red"
	outposts.blue_north.owner = "red"
	outposts.blue_south.owner = "red"
	check(OutpostCapture.result(outposts,"blue") == "defeat","Losing both your outposts loses")

func take_case() -> void:
	rule_checks()
	await open_fronts()
	game.auto_haul = false
	var registry = game.registry
	var field = game.forces.field

	# Red's mirrored side.
	check(registry.outposts.keys() == ["blue_north","blue_south","red_north","red_south"] and registry.outposts.values().all(func(o): return o.owner == "blue" or o.owner == "red"),"Four outposts, each held by its own side")
	check(registry.records.keys() == ["blue_hub","blue_north","blue_south","red_north","red_south"],"A record for every location: %s" % [registry.records.keys()])
	for site: String in ["red_north","red_south"]:
		var trench: Array = field.structures.keys().filter(func(c): return field.structures[c] == "trench" and near_point(site,Field.key_center(c)))
		var bunkers: Array = field.structures.keys().filter(func(c): return field.structures[c] == "bunker" and near_point(site,Field.key_center(c)))
		check(trench.size() == 10 and bunkers.size() == 2,site+": a 50 m trench and two bunkers (%d, %d)" % [trench.size(),bunkers.size()])
		check(trench.all(func(c): return Field.key_center(c).x < Map.site_anchor(site).x),site+": the trench faces Blue, in front of the old Center")
		check(red_structures(site) == ["logistics_center"],site+": a Red Logistics Center: %s" % [red_structures(site)])
		var army: Array = game.forces._enemies.values().filter(func(u): return u.get("home_site_id","") == site and not u.get("structure",false)).map(func(u): return u.get("variant",u.kind))
		army.sort()
		check(army == FRONT_ARMY,site+": Red's starting army: %s" % [army])
		check(registry.records[site].production.buildings.is_empty(),site+": Blue has nothing there yet")
	var hub: Array = red_structures("red_hub")
	hub.sort()
	check(hub == ["barracks","construction_center","gold_mine","logistics_center","oil_well","refinery","vehicle_factory"],"Red's hub buildings: %s" % [hub])
	var hub_units: Array = game.forces._enemies.values().filter(func(u): return u.get("home_site_id","") == "red_hub" and not u.get("structure",false)).map(func(u): return u.get("variant",u.kind))
	hub_units.sort()
	check(hub_units == ["bulldozer","miner"],"Red's hub has a Bulldozer and a Miner: %s" % [hub_units])
	var seen := []
	for i in 4:
		game.switch_site()
		seen.append(registry.active)
	check(seen == ["blue_south","blue_hub","blue_north","blue_south"],"Tab skips the enemy's outposts: %s" % [seen])
	game.switch_site()
	game.switch_site() # Back to Blue North.

	# Red takes Blue North: a defender in the zone stops the timer; once clear, 30 s takes it.
	var reds := assault("blue_north","red")
	var defender: String = game.forces.add_product("infantry",registry.outposts.blue_north.position+Vector2(3,0))
	for id: String in reds: game.forces._enemies[id].hp = 100000.0
	game.forces._units[defender].hp = 100000.0
	tick(10.0)
	check(registry.outposts.blue_north.owner == "blue" and float(registry.outposts.blue_north.progress) == 0.0,"A defender in the zone stops the take")
	game.forces._units.erase(defender)
	tick(29.0)
	check(registry.outposts.blue_north.owner == "blue" and float(registry.outposts.blue_north.progress) > 28.0,"Not taken before 30 s (%.1f)" % float(registry.outposts.blue_north.progress))
	tick(1.5)
	check(registry.outposts.blue_north.owner == "red","Red takes Blue North after 30 s")
	check(registry.active == "blue_hub","Viewing a lost outpost moves the view to the hub")
	check(registry.records.blue_north.production.buildings.is_empty() and red_structures("blue_north") == ["logistics_center"],"Its Logistics Center becomes Red's: %s %s" % [registry.records.blue_north.production.buildings.keys(),red_structures("blue_north")])
	check(registry.held_outposts() == 1,"Blue holds one outpost")
	check(game.notice.contains("Blue North outpost lost"),"The player is told: "+game.notice)
	check(game.notice.contains("lose Blue South too and you are defeated"),"The player is warned which outpost is left: "+game.notice)
	seen.clear()
	for i in 3:
		game.switch_site()
		seen.append(registry.active)
	check(seen == ["blue_south","blue_hub","blue_south"],"Tab no longer visits Blue North: %s" % [seen])
	for id: String in reds: game.forces._enemies.erase(id)

	# Blue takes Red North: the Logistics Center becomes Blue's, with Tab access and its income.
	for building: Dictionary in game.forces._enemies.values():
		if building.get("home_site_id","") == "red_north" and building.has("local_freight"):
			building.local_freight["steel"] = 3
	var blues := assault("red_north","blue")
	for id: String in blues: game.forces._units[id].hp = 100000.0
	tick(30.5)
	check(registry.outposts.red_north.owner == "blue","Blue takes Red North")
	var taken: Array = registry.records.red_north.production.buildings.values().map(func(b): return b.kind)
	check(taken == ["logistics_center"] and red_structures("red_north").is_empty(),"Red North's Logistics Center is Blue's: %s" % [taken])
	check(game.forces.endpoint_inventory("site:red_north").get("steel",0) == 3,
		"The captured center offers its existing local freight to Blue's trucks")
	check(registry.held_outposts() == 2 and registry.holds("red_north"),"Blue holds two outposts, one of them Red's")
	check(game.fronts_result() == "","No result yet")
	game._refresh()
	check(game.commander_label.text.contains("Red North (yours)") and game.commander_label.text.contains("Blue North (enemy)"),"The top line shows who holds each outpost: "+game.commander_label.text)

	var saved := Save.snapshot(game)
	check(Save.restore(game,saved) == "","A fronts game with taken outposts restores")
	registry = game.registry
	check(registry.outposts.blue_north.owner == "red" and registry.outposts.red_north.owner == "blue" and registry.records.red_north.production.buildings.size() == 1,"Ownership and the taken Logistics Center survive the save")
	check(red_structures("blue_north") == ["logistics_center"],"Red's Logistics Center at Blue North survives the save")

	# Red takes Blue South too: defeat, and play stops.
	reds = assault("blue_south","red")
	for id: String in reds: game.forces._enemies[id].hp = 100000.0
	tick(30.5)
	check(registry.outposts.blue_south.owner == "red" and game.fronts_result() == "defeat","Losing both outposts is a defeat")
	check(game.notice.begins_with("DEFEAT"),"The defeat is announced: "+game.notice)
	game._refresh()
	check(game.commander_label.text.contains("Blue North Jan, Year 1") and game.commander_label.text.contains("enemy infantry inside"),"The top line says what fell, when, and how: "+game.commander_label.text)
	var mover: String = game.forces.add_product("infantry",registry.outposts.blue_south.position+Vector2(-30,0))
	var before: Vector2 = game.forces._units[mover].position
	game.forces.submit_move(mover,before+Vector2(-20,0))
	tick(2.0)
	check(game.forces._units[mover].position == before,"Nothing moves after the result")
	await close_game()

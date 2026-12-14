extends SceneTree

# Starting-position parity check: compare Blue and Red starts across three templates
# (original, fronts).
# Compares: buildings by kind, units by kind, starting resources, distance from hub
# to nearest deposits / enemy / map edge, and road access.
# Known asymmetry: on fronts only Blue has an Export Hub.

const Match = preload("res://campaign/commander/match.gd")
const Map = preload("res://shared/two_site_map.gd")
const World = preload("res://shared/world.gd")
const Field = preload("res://campaign/battlefield.gd")
const Mining = preload("res://campaign/mining.gd")
const Data = preload("res://campaign/production_data.gd")
const Fuel = preload("res://campaign/fuel.gd")

var failures := 0
var diffs: Array = []

func check(ok: bool, label: String) -> void:
	print(("PASS " if ok else "FAIL ")+label)
	if not ok: failures += 1

func diff(section: String, field: String, blue_val, red_val) -> void:
	var same: bool = str(blue_val) == str(red_val)
	var tag := "SAME" if same else "DIFF"
	var line := "%s | %s | Blue: %s | Red: %s | %s" % [section, field, str(blue_val), str(red_val), tag]
	print(line)
	if not same:
		diffs.append(line)

func _init() -> void:
	call_deferred("_run")

func _run() -> void:
	print("=== START PARITY CHECK ===")
	print("")
	_check_original()
	print("")
	print("")
	await _check_fronts()
	print("")
	print("=== PARITY SUMMARY ===")
	if diffs.is_empty():
		print("All templates: Blue and Red starts are identical.")
	else:
		print("%d differences found:" % diffs.size())
		for d: String in diffs:
			print("  "+d)
	print("")
	print("%d failures" % failures)
	quit(1 if failures else 0)

# ---------------------------------------------------------------- original map (match.gd economy scenario)
func _check_original() -> void:
	print("--- Original map (economy scenario) ---")
	var blue_buildings := {}
	for spec: Array in Match.BLUE_BUILDINGS+Match.BLUE_ECONOMY_BUILDINGS:
		blue_buildings[spec[0]] = int(blue_buildings.get(spec[0],0))+1
	var blue_units := {}
	for spec: Array in Match.BLUE_FORCE+Match.BLUE_ECONOMY_FORCE:
		blue_units[spec[0]] = int(blue_units.get(spec[0],0))+1

	var red_buildings := {}
	for spec: Array in Match.RED_BUILDINGS:
		red_buildings[spec[0]] = int(red_buildings.get(spec[0],0))+1
	var red_units := {}
	for spec: Array in Match.RED_FORCE:
		red_units[spec[0]] = int(red_units.get(spec[0],0))+1

	diff("Original","buildings",_sorted(blue_buildings),_sorted(red_buildings))
	diff("Original","units",_sorted(blue_units),_sorted(red_units))
	diff("Original","starting_gold",Match.BLUE_START_GOLD,Match.RED_START_GOLD)
	diff("Original","base_income_per_min",float(Data.SETTINGS.get("gold_per_minute",60.0)),0.0)
	diff("Original","starting_fuel",Fuel.STARTING_FUEL,Fuel.STARTING_FUEL)

	var blue_home := Match.BASE
	var red_home := Match.RED_HOME
	var map_bounds := Rect2(0,0,960,576)
	diff("Original","home_position",blue_home,red_home)
	diff("Original","dist_to_enemy","%.1f"%blue_home.distance_to(red_home),"%.1f"%red_home.distance_to(blue_home))
	diff("Original","dist_to_nearest_edge","%.1f"%_edge_dist(blue_home,map_bounds),"%.1f"%_edge_dist(red_home,map_bounds))

	var blue_deposits: Array = Mining.DEPOSIT_SITES.central.duplicate()
	var red_deposit_positions: Array = []
	for spec: Array in Match.RED_DEPOSITS:
		red_deposit_positions.append(spec[1])
	diff("Original","nearest_deposit_dist","%.1f"%_nearest(blue_home,blue_deposits),"%.1f"%_nearest(red_home,red_deposit_positions))
	diff("Original","road_access","none (flat open map)","none (flat open map)")
	check(true,"Original map parity printed")

func _check_fronts() -> void:
	print("--- Fronts map ---")
	var game = load(ProjectSettings.get_setting("application/run/main_scene")).instantiate()
	game.map_options = {"site":"blue_north","template":"fronts","red":"balanced"}
	root.add_child(game)
	await process_frame
	var forces = game.forces
	var blue_units := {}
	for unit: Dictionary in forces._units.values():
		var kind: String = unit.get("variant",unit.kind)
		blue_units[kind] = int(blue_units.get(kind,0))+1
	var blue_trucks := 0
	for t: Dictionary in forces._neutrals.values():
		if t.kind == "delivery_truck" and t.get("home_site_id","").begins_with("blue"):
			blue_trucks += 1
	if blue_trucks > 0:
		blue_units["delivery_truck"] = blue_trucks

	var red_units := {}
	for unit: Dictionary in forces._enemies.values():
		if unit.get("structure",false): continue
		var kind: String = unit.get("variant",unit.kind)
		red_units[kind] = int(red_units.get(kind,0))+1
	diff("Fronts","units",_sorted(blue_units),_sorted(red_units))

	var blue_buildings := {}
	if game.registry:
		for site_id: String in game.registry.records:
			if not site_id.begins_with("blue"): continue
			for building: Dictionary in game.registry.records[site_id].production.buildings.values():
				blue_buildings[building.kind] = int(blue_buildings.get(building.kind,0))+1
	var red_buildings := {}
	for unit: Dictionary in forces._enemies.values():
		if unit.get("structure",false):
			red_buildings[unit.kind] = int(red_buildings.get(unit.kind,0))+1
	diff("Fronts","buildings",_sorted(blue_buildings),_sorted(red_buildings))

	var blue_gold: float = float(game.economy.gold)
	var red_gold: float = blue_gold
	var blue_fuel: int = int(game.economy.stockpiles.get("fuel",0))
	var red_fuel: int = blue_fuel
	var blue_pop: float = float(game.economy.population)
	var red_pop: float = blue_pop
	if game.get("live_commander") != null:
		red_gold = float(game.live_commander.red_economy.gold)
		red_fuel = int(game.live_commander.red_economy.stockpiles.get("fuel",0))
		red_pop = float(game.live_commander.red_economy.population)
	diff("Fronts","starting_gold",blue_gold,red_gold)
	diff("Fronts","starting_fuel",blue_fuel,red_fuel)
	diff("Fronts","starting_population",blue_pop,red_pop)

	var blue_hub := Map.hub_anchor("blue")
	var red_hub := Map.hub_anchor("red")
	diff("Fronts","hub_positions","blue="+str(blue_hub),"red="+str(red_hub))
	diff("Fronts","dist_between_hubs","%.1f"%blue_hub.distance_to(red_hub),"%.1f"%red_hub.distance_to(blue_hub))
	diff("Fronts","hub_to_nearest_edge","%.1f"%_edge_dist(blue_hub,Map.BOUNDS),"%.1f"%_edge_dist(red_hub,Map.BOUNDS))

	var blue_deps: Array = []
	var red_deps: Array = []
	for deposit: Dictionary in game.mining.deposits:
		if deposit.id.begins_with("blue"):
			blue_deps.append(deposit.position)
		elif deposit.id.begins_with("red"):
			red_deps.append(deposit.position)
	diff("Fronts","hub_deposit_count",blue_deps.size(),red_deps.size())
	if not blue_deps.is_empty() and not red_deps.is_empty():
		diff("Fronts","nearest_deposit_to_hub","%.1f"%_nearest(blue_hub,blue_deps),"%.1f"%_nearest(red_hub,red_deps))

	var blue_roads := 0
	var red_roads := 0
	for road: Dictionary in Map.hub_edit().roads_m:
		if str(road.side) == "blue": blue_roads += 1
		elif str(road.side) == "red": red_roads += 1
	diff("Fronts","hub_roads",blue_roads,red_roads)

	var blue_export := 0
	if game.registry:
		for site_id: String in game.registry.records:
			if not site_id.begins_with("blue"): continue
			for building: Dictionary in game.registry.records[site_id].production.buildings.values():
				if building.get("export_hub",false): blue_export += 1
	var red_export := 0
	for unit: Dictionary in forces._enemies.values():
		if unit.get("structure",false) and unit.get("export_hub",false): red_export += 1
	diff("Fronts","export_hubs (known: Blue only)",blue_export,red_export)

	var blue_outpost_works := {"trench":0,"bunker":0}
	var red_outpost_works := {"trench":0,"bunker":0}
	for cell: Vector2i in forces.field.structures:
		var kind: String = forces.field.structures[cell]
		var pos := Field.key_center(cell)
		if pos.x < Map.BOUNDS.size.x * 0.5:
			if blue_outpost_works.has(kind): blue_outpost_works[kind] += 1
		else:
			if red_outpost_works.has(kind): red_outpost_works[kind] += 1
	diff("Fronts","outpost_trenches",blue_outpost_works.trench,red_outpost_works.trench)
	diff("Fronts","outpost_bunkers",blue_outpost_works.bunker,red_outpost_works.bunker)

	root.remove_child(game)
	game.free()
	check(true,"Fronts map parity printed")

# ---------------------------------------------------------------- helpers
func _sorted(d: Dictionary) -> Array:
	var keys := d.keys()
	keys.sort()
	var out := []
	for k in keys:
		out.append([k, d[k]])
	return out

func _edge_dist(point: Vector2, bounds: Rect2) -> float:
	return minf(minf(point.x - bounds.position.x, bounds.end.x - point.x),
		minf(point.y - bounds.position.y, bounds.end.y - point.y))

func _nearest(from: Vector2, points: Array) -> float:
	var best := INF
	for p in points:
		var d: float = from.distance_to(p)
		if d < best: best = d
	return best

extends SceneTree

# Facts for the fronts AI review report (tools/fronts_review.py): the numbers the game is actually using (the balance
# workbook overlaid on production_data.gd), every fronts personality's merged settings, and the fronts map at the start
# (outposts, hubs, deposits, starting buildings, armies and economy, a coarse terrain grid). Opens the normal world
# entry point (--template=fronts) and writes JSON.
#   godot --headless --path . --script res://tools/fronts_review_data.gd -- out=<json> [workbook=0]
const Data = preload("res://campaign/production_data.gd")
const Balance = preload("res://campaign/balance.gd")
const Fronts = preload("res://campaign/commander/fronts_commander.gd")
const Map = preload("res://shared/two_site_map.gd")
const GRID := 50.0 # Map units per terrain grid cell (about 208 m).

func _initialize() -> void:
	create_timer(120.0).timeout.connect(func(): quit(2)) # A script error never quits on its own.
	call_deferred("_run")

func _run() -> void:
	var out := ""
	var workbook := true
	for arg: String in OS.get_cmdline_user_args():
		if arg.begins_with("out="): out = arg.substr(4)
		if arg == "workbook=0": workbook = false
	if workbook: Balance.load_workbook() # The world skips it under a script (tests keep built-in values); the game uses it.
	var game = load(ProjectSettings.get_setting("application/run/main_scene")).instantiate()
	game.map_options = {"site":"blue_north","template":"fronts","red":"balanced","blue":"balanced"}
	root.add_child(game)
	current_scene = game
	game.set_physics_process(false)
	game.set_process(false)
	await process_frame
	var commander = game.commander
	var hub = game.registry.records.blue_hub.production
	var personalities := {}
	for name: String in Fronts.names():
		personalities[name] = Fronts.provider_for(name).personality
	var outposts := {}
	for site: String in game.registry.outposts:
		outposts[site] = {"position":game.registry.outposts[site].position,"owner":game.registry.outposts[site].owner}
	var deposits := []
	for deposit: Dictionary in game.mining.deposits:
		var row := {}
		for key: String in deposit:
			if typeof(deposit[key]) in [TYPE_STRING,TYPE_FLOAT,TYPE_INT,TYPE_BOOL,TYPE_VECTOR2]: row[key] = deposit[key]
		deposits.append(row)
	var grid := []
	var y := GRID*0.5
	while y < Map.BOUNDS.end.y:
		var line := ""
		var x := GRID*0.5
		while x < Map.BOUNDS.end.x:
			line += {"Mountain":"^","Woods":"T","Hills":"h","Open":"."}.get(Map.terrain_at(Vector2(x,y)),"?")
			x += GRID
		grid.append(line)
		y += GRID
	var data := {
		"workbook":workbook, # fronts_review.py regenerates this file when the flag differs
		"balance":{"summary":Balance.summary(),"source":Balance.source,"changes":Balance.changes,"warnings":Balance.warnings,
			"not_in_game":Balance.not_in_game,"setting_cells":Balance.setting_rows},
		"settings":Data.SETTINGS,"products":Data.PRODUCTS,"buildings":Data.BUILDINGS,"works":Data.WORKS,
		"personalities":personalities,"staging_back":Fronts.STAGING_BACK,
		"map":{"revision":Map.REVISION,"bounds":Map.BOUNDS.size,"metres_per_unit":Map.METRES_PER_UNIT,"grid_cell":GRID,"terrain_grid":grid,
			"hubs":{"red":Map.hub_anchor("red"),"blue":Map.hub_anchor("blue")},"outposts":outposts,"deposits":deposits,
			"buildings":{"red":_buildings(commander.red_production),"blue":_buildings(hub)},
			"units":{"red":_units(game.forces._enemies),"blue":_units(game.forces._units)}},
		"economy":{"red":_economy(commander.red_economy),"blue":_economy(game.economy)},
	}
	var text := JSON.stringify(_plain(data),"  ",false)
	if out != "":
		DirAccess.make_dir_recursive_absolute(out.get_base_dir())
		var file := FileAccess.open(out,FileAccess.WRITE)
		file.store_string(text)
		file.close()
	else:
		print(text)
	game.queue_free()
	await process_frame
	quit(0)

static func _buildings(producer) -> Array:
	return producer.buildings.values().map(func(b): return {"kind":b.kind,"position":b.position,"site":b.get("home_site_id","")})

static func _units(roster: Dictionary) -> Array:
	var out := []
	for unit: Dictionary in roster.values():
		if unit.get("structure",false): continue
		out.append({"kind":str(unit.get("variant","")) if str(unit.get("variant","")) != "" else unit.kind,"position":unit.position,
			"hp":unit.get("hp",0.0),"site":unit.get("home_site_id","")})
	return out

static func _economy(bank) -> Dictionary:
	return {"gold":bank.gold,"income_per_minute":bank.income_per_minute,"stockpiles":bank.stockpiles,"population":bank.population,
		"working_age":bank.working_age}

# JSON-safe copy: vectors become [x, y] rounded to 0.1, objects their class name.
static func _plain(value: Variant) -> Variant:
	match typeof(value):
		TYPE_VECTOR2, TYPE_VECTOR2I: return [snappedf(value.x,0.1),snappedf(value.y,0.1)]
		TYPE_DICTIONARY:
			var out := {}
			for key: Variant in value: out[str(key)] = _plain(value[key])
			return out
		TYPE_ARRAY, TYPE_PACKED_STRING_ARRAY, TYPE_PACKED_FLOAT32_ARRAY, TYPE_PACKED_INT32_ARRAY, TYPE_PACKED_VECTOR2_ARRAY:
			return Array(value).map(func(v): return _plain(v))
		TYPE_OBJECT: return "<%s>" % value.get_class() if value != null else null
		TYPE_CALLABLE, TYPE_RID, TYPE_SIGNAL: return null
		TYPE_FLOAT: return snappedf(value,0.001)
	return value

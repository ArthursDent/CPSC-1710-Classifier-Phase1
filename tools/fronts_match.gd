extends SceneTree

# Version 1 step 1 (planning/M1.md): one fronts match, scripted Red against scripted Blue, headless, through the normal
# world entry point (--template=fronts --red= --blue=). Runs to the world's outpost result or the time limit.
#   godot --headless --path . --script res://tools/fronts_match.gd -- red=<personality> blue=<personality> [limit=1800] [out=<json>] [progress=60] [workbook=0]
# The summary (result, outpost changes, losses, units built, finished buildings, decisions) is printed and, with out=,
# written as JSON. tools/fronts_batch.py runs a set of these in parallel.
const STEP := 0.05
const Balance = preload("res://campaign/balance.gd")
const StartingPoints = preload("res://campaign/commander/starting_points.gd")
var game

func _initialize() -> void:
	call_deferred("_run")

func _args() -> Dictionary:
	var args := {}
	for arg: String in OS.get_cmdline_user_args():
		var parts := arg.split("=",true,1)
		args[parts[0]] = parts[1] if parts.size() > 1 else ""
	return args

static func _fighting(roster: Dictionary) -> int:
	return roster.values().filter(func(u): return not u.get("structure",false) and not u.get("unarmed",false) and u.kind != "delivery_truck").size()

static func _army_hp(roster: Dictionary) -> int:
	var total := 0.0
	for u: Dictionary in roster.values():
		if not u.get("structure",false) and not u.get("unarmed",false) and u.kind != "delivery_truck":
			total += float(u.get("hp",0.0))
	return roundi(total)

func _run() -> void:
	var args := _args()
	var red: String = args.get("red","balanced")
	var blue: String = args.get("blue","balanced")
	var template: String = args.get("map","fronts")
	var match_seed := int(args.get("seed","1"))
	if template not in ["fronts","ridge_pass"]:
		printerr("FATAL: Unknown scripted skirmish map: ",template)
		quit(2)
		return
	seed(match_seed)
	var limit := float(args.get("limit","1800"))
	var progress := float(args.get("progress","0"))
	# The world skips the balance workbook under a script so tests keep built-in values; a balance batch wants the
	# numbers the game plays with. workbook=0 keeps the built-in values.
	var workbook: bool = args.get("workbook","1") != "0"
	if workbook and not Balance.load_workbook():
		printerr("FATAL: Cannot load requested balance workbook")
		quit(2)
		return
	game = load(ProjectSettings.get_setting("application/run/main_scene")).instantiate()
	game.map_options = {"site":"blue_north","template":template,"red":red,"blue":blue,"seed":match_seed,
		"red_difficulty":args.get("red_difficulty","easy"),"blue_difficulty":args.get("blue_difficulty","easy"),
		"red_flags":args.get("red_flags",""),"blue_flags":args.get("blue_flags",""),
		"start":args.get("start","start_1")}
	root.add_child(game)
	current_scene = game
	game.set_physics_process(false)
	game.set_process(false)
	await process_frame
	# No views in a headless batch: each step skips the unit, HUD and effect update (sim=0 keeps it, for comparison).
	game.sim_only = args.get("sim","1") != "0"
	var commander = game.commander
	if commander == null or commander.blue_provider == null:
		printerr("fronts_match: could not start %s against %s" % [red,blue])
		quit(2)
		return
	var hub = game.registry.records.blue_hub.production
	var start_audit := StartingPoints.audit(commander,args.get("start","start_1"),game)
	var start_kinds := {"red":_finished(commander.red_production),"blue":_finished(hub)}
	var owners := {}
	for site: String in game.registry.outposts: owners[site] = game.registry.outposts[site].owner
	var changes := []
	var point_changes := []
	var point_owners := {}
	for point: Dictionary in game.capture_points.points: point_owners[point.id] = point.owner
	var point_seconds := {"red":0.0,"blue":0.0}
	var peak := {"red":0,"blue":0}
	var lost := {"red":0,"blue":0}
	var ids := {"red":_ids(game.forces._enemies),"blue":_ids(game.forces._units)}
	var built := {"red":{},"blue":{}}
	var at_start := {"red":_kinds(game.forces._enemies),"blue":_kinds(game.forces._units)}
	var works := {"red":{},"blue":{}} # side -> "own"/"enemy" outposts' works -> Trench/Bunker -> unit-seconds
	var timeline := [] # every SAMPLE seconds: each side's gold, income, army by kind and HP, outposts held, phase
	var phases := [] # commander phase changes: wave sent, withdrawn, regrouped
	var outpost_seconds := {"red":0.0,"blue":0.0}
	var army_hp := {}
	var checkpoints := [300,600,900]
	var lost_kinds := {"red":{},"blue":{}}
	var kinds := {"red":_kind_of(game.forces._enemies),"blue":_kind_of(game.forces._units)}
	var phase := {"red":commander.provider.phase,"blue":commander.blue_provider.phase}
	timeline.append(_sample(0.0,owners))
	var wall := Time.get_ticks_msec()
	var t := 0.0
	var next_report := progress
	while t < limit and game.fronts_result() == "":
		game._physics_process(STEP)
		t += STEP
		for point: Dictionary in game.capture_points.points:
			if point_owners[point.id] != point.owner:
				point_changes.append({"time":snappedf(t,0.1),"point":point.id,"from":point_owners[point.id],"to":point.owner})
				point_owners[point.id] = point.owner
			if point_seconds.has(point.owner): point_seconds[point.owner] += STEP
		for site: String in owners:
			var now: String = game.registry.outposts[site].owner
			if now != owners[site]:
				changes.append({"time":snappedf(t,0.1),"site":site,"from":owners[site],"to":now})
				owners[site] = now
		if fmod(t,1.0) < STEP: # Losses and production once a simulated second.
			for site: String in owners:
				var owner: String = owners[site]
				if outpost_seconds.has(owner): outpost_seconds[owner] += 1.0
			for cp: int in checkpoints:
				var key := str(cp)
				if not army_hp.has(key) and t >= float(cp):
					army_hp[key] = {"red":_army_hp(game.forces._enemies),"blue":_army_hp(game.forces._units)}
			for side: String in ["red","blue"]:
				var roster: Dictionary = game.forces._enemies if side == "red" else game.forces._units
				var current := _ids(roster)
				for id: String in ids[side]:
					if not current.has(id):
						lost[side] += 1
						var gone: String = kinds[side].get(id,"?")
						lost_kinds[side][gone] = int(lost_kinds[side].get(gone,0))+1
				kinds[side] = _kind_of(roster)
				var provider = commander.provider if side == "red" else commander.blue_provider
				if provider.phase != phase[side]:
					phases.append({"time":roundi(t),"side":side,"from":phase[side],"to":provider.phase,"wave":provider.wave.size(),
						"wave_hp":roundi(provider._wave_strength),"target":provider._wave_target})
					phase[side] = provider.phase
				for id: String in current:
					if not ids[side].has(id):
						var kind: String = roster[id].get("variant",roster[id].kind)
						built[side][kind] = int(built[side].get(kind,0))+1
				ids[side] = current
				peak[side] = maxi(peak[side],_fighting(roster))
				_tally_works(works[side],side,roster)
		if fmod(t,SAMPLE) < STEP: timeline.append(_sample(t,owners))
		if fmod(t,SAMPLE) < STEP: await _on_sample(t)
		if progress > 0.0 and t >= next_report:
			next_report += progress
			print("  t=%d red %s/%d fighting, blue %d fighting, gold red %d blue %d, outposts %s" % [roundi(t),red,_fighting(game.forces._enemies),
				_fighting(game.forces._units),roundi(commander.red_economy.gold),roundi(game.economy.gold),owners.values()])
	var result: String = game.fronts_result()
	var summary := {"red":red,"blue":blue,"result":"blue" if result == "victory" else ("red" if result == "defeat" else "time_limit"),
		"time":snappedf(t,0.1),"limit":limit,"wall_seconds":(Time.get_ticks_msec()-wall)/1000.0,"outposts":owners,"changes":changes,
		"at_start":at_start,"lost":lost,"peak_fighting":peak,"fighting_at_end":{"red":_fighting(game.forces._enemies),"blue":_fighting(game.forces._units)},
		"built":built,"decisions":{"red":commander.decision,"blue":commander.blue_decision},
		"gold":{"red":roundi(commander.red_economy.gold),"blue":roundi(game.economy.gold)},
		"new_buildings":{"red":_new(_finished(commander.red_production),start_kinds.red),"blue":_new(_finished(hub),start_kinds.blue)},
		"rejected":commander.rejected,"works":works,"timeline":timeline,"phases":phases,"lost_kinds":lost_kinds,"workbook":Balance.summary() if workbook else "built-in values (workbook=0)"}
	var text := JSON.stringify(summary,"  ",false)
	summary["difficulty"] = {"red":args.get("red_difficulty","easy"),"blue":args.get("blue_difficulty","easy")}
	summary["map"] = template
	summary["seed"] = commander.match_seed
	summary["capture_points"] = point_owners
	summary["capture_changes"] = point_changes
	summary["capture_seconds"] = point_seconds
	summary["start_preset"] = args.get("start","start_1")
	summary["start_audit"] = start_audit
	summary["outpost_seconds"] = {"red":roundi(outpost_seconds.red),"blue":roundi(outpost_seconds.blue)}
	summary["army_hp"] = army_hp
	summary["flags"] = {"red":commander.provider.get("flags") if commander.provider.get("flags") != null else {},
		"blue":commander.blue_provider.get("flags") if commander.blue_provider.get("flags") != null else {}}
	summary["tactics"] = {"red":commander.provider.export_tactics(),"blue":commander.blue_provider.export_tactics()}
	text = JSON.stringify(summary,"  ",false)
	print(text)
	if args.has("out"):
		DirAccess.make_dir_recursive_absolute(str(args.out).get_base_dir())
		var file := FileAccess.open(str(args.out),FileAccess.WRITE)
		file.store_string(text)
		file.close()
	game.queue_free()
	await process_frame
	quit(0)

func _on_sample(_t: float) -> void:
	pass # A rendered driver captures the view here.

const SAMPLE := 30.0
func _sample(t: float, owners: Dictionary) -> Dictionary:
	var commander = game.commander
	var row := {"t":roundi(t)}
	for side: String in ["red","blue"]:
		var roster: Dictionary = game.forces._enemies if side == "red" else game.forces._units
		var bank = commander.red_economy if side == "red" else game.economy
		var hp := 0.0
		for unit: Dictionary in roster.values():
			if _army_member(unit): hp += float(unit.get("hp",0.0))
		row[side] = {"gold":roundi(bank.gold),"income":roundi(bank.income_per_minute),"steel":int(bank.stockpiles.get("steel",0)),
			"army":_kinds(roster,true),"hp":roundi(hp),"outposts":owners.keys().filter(func(s): return owners[s] == side),
			"fuel":int(bank.stockpiles.get("fuel",0)),"fuel_empty":game.forces.site_out_of_fuel(side+"_hub",side == "red"),
			"uav_attack":int(bank.stockpiles.get("uas_small_attack",0)),"uav_isr":int(bank.stockpiles.get("uas_small_isr",0)),
			"phase":(commander.provider if side == "red" else commander.blue_provider).phase}
	return row

# id -> kind for every non-structure unit, so a loss can be counted by kind.
static func _kind_of(roster: Dictionary) -> Dictionary:
	var out := {}
	for id: String in roster:
		var unit: Dictionary = roster[id]
		if unit.get("structure",false): continue
		out[id] = str(unit.get("variant","")) if str(unit.get("variant","")) != "" else str(unit.get("kind","?"))
	return out

static func _ids(roster: Dictionary) -> Dictionary:
	var out := {}
	for id: String in roster:
		if not roster[id].get("structure",false): out[id] = true
	return out

static func _finished(producer) -> Array:
	return producer.buildings.values().filter(func(b): return producer.operational(b.id)).map(func(b): return b.kind)

static func _new(now: Array, before: Array) -> Array:
	var left := before.duplicate()
	var out := []
	for kind: String in now:
		if left.has(kind): left.erase(kind)
		else: out.append(kind)
	return out

# Fighting units by kind (a start-parity check).
static func _army_member(unit: Dictionary) -> bool:
	return not unit.get("structure",false) and (not unit.get("unarmed",false) or unit.get("aircraft",false) or unit.get("variant","") in ["breacher","s300"]) and unit.kind != "delivery_truck"

static func _kinds(roster: Dictionary, support := false) -> Dictionary:
	var out := {}
	for unit: Dictionary in roster.values():
		if not _army_member(unit) or (not support and unit.get("unarmed",false)): continue
		var kind: String = unit.get("variant","") if str(unit.get("variant","")) != "" else unit.kind
		out[kind] = int(out.get(kind,0))+1
	return out

# Unit-seconds a side's fighting units spend in Trench or Bunker cover, by whose outpost works they are (the site's
# original side, whoever holds it now): do the commanders use the works? Units within OUTPOST_REACH of a zone count.
const OUTPOST_REACH := 80.0
func _tally_works(into: Dictionary, side: String, roster: Dictionary) -> void:
	for unit: Dictionary in roster.values():
		if unit.get("structure",false) or unit.get("unarmed",false) or not unit.has("kind"): continue
		var cover: String = game.forces.cover_of(unit)
		if cover not in ["Trench","Bunker"]: continue
		var near := ""
		for site: String in game.registry.outposts:
			if game.registry.outposts[site].position.distance_to(unit.position) <= OUTPOST_REACH: near = site
		var whose := "elsewhere" if near == "" else ("own" if near.begins_with(side) else "enemy")
		if not into.has(whose): into[whose] = {}
		into[whose][cover] = int(into[whose].get(cover,0))+1

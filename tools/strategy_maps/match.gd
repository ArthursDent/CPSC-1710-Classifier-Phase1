extends SceneTree

# Scripted Original/Two-site matches. Fronts keeps tools/fronts_match.gd.
const Setup = preload("res://tools/strategy_maps/setup.gd")
const StartingPoints = preload("res://campaign/commander/starting_points.gd")
const Original = preload("res://tools/strategy_maps/original.gd")
const Balance = preload("res://campaign/balance.gd")
const Recorder = preload("res://campaign/commander/recorder.gd")
var game

func _initialize() -> void:
	call_deferred("_run")

func _run() -> void:
	var args := {"map":"original","red":"infantry_rush","blue":"infantry_rush","red_difficulty":"easy","blue_difficulty":"easy","red_flags":"","blue_flags":"","start":"start_1","seed":"2711","limit":"1800"}
	for arg: String in OS.get_cmdline_user_args():
		var pair := arg.split("=",true,1)
		if pair.size() == 2: args[pair[0]] = pair[1]
	if args.map != "original" or args.red not in Setup.NAMES or args.blue not in Setup.NAMES \
			or args.red_difficulty not in Setup.DIFFICULTIES or args.blue_difficulty not in Setup.DIFFICULTIES \
			or not StartingPoints.valid(args.start) or float(args.limit) <= 0.0:
		printerr("Invalid map, strategy, difficulty, start or time limit")
		quit(2)
		return
	if not Balance.load_workbook():
		printerr("Balance workbook failed: "+Balance.summary())
		quit(3)
		return
	var config := {"red":args.red,"blue":args.blue,"red_difficulty":args.red_difficulty,"blue_difficulty":args.blue_difficulty,
		"red_flags":args.red_flags,"blue_flags":args.blue_flags,
		"start":args.start,"seed":int(args.seed),"time_limit":float(args.limit),
		"match_id":str(args.get("id","strategy-"+args.map+"-"+args.red+"-"+args.blue))}
	var controller = Original.new(config)
	var wall := Time.get_ticks_msec()
	var start_audit := StartingPoints.audit(controller,args.start,game)
	var timeline := [sample(controller)]
	var army_hp := {}
	var checkpoints := [300,600,900]
	while controller.result == "":
		controller._step()
		var now_t: float = controller.time()
		for cp: int in checkpoints:
			var key := str(cp)
			if not army_hp.has(key) and now_t >= float(cp):
				army_hp[key] = {"red":_army_hp(controller.forces._enemies),"blue":_army_hp(controller.forces._units)}
		if controller.tick % 1800 == 0: timeline.append(sample(controller))
		if controller.tick % 7200 == 0:
			print("PROGRESS ",roundi(controller.time())," s")
			await process_frame
	if timeline[-1].t != roundi(controller.time()): timeline.append(sample(controller))
	var summary := {"map":args.map,"red":args.red,"blue":args.blue,"difficulty":{"red":args.red_difficulty,"blue":args.blue_difficulty},
		"flags":{"red":controller.provider.get("flags") if controller.provider.get("flags") != null else {},
			"blue":controller.blue_provider.get("flags") if controller.blue_provider.get("flags") != null else {}},
		"start_preset":args.start,"start_audit":start_audit,"seed":int(args.seed),"limit":float(args.limit),
		"result":{"red_won":"red","blue_won":"blue","timeout":"time_limit","both_construction_centers_destroyed":"draw"}.get(controller.result,controller.result),
		"time":controller.time(),"wall_seconds":(Time.get_ticks_msec()-wall)/1000.0,
		"army_hp":army_hp,
		"decisions":{"red":controller.decision,"blue":controller.blue_decision},"built":controller._built,
		"accepted":controller.accepted,"rejected":controller.rejected,"timeline":timeline,"workbook":Balance.summary(),
		"start":"mirrored Original theatre, matched accelerated + connected Oil Well/Refinery",
		"win":"construction_center"}
	summary["map_revision"] = controller.Layout.REVISION
	var result := JSON.stringify(Recorder.plain(summary),"  ")
	if args.has("out"):
		DirAccess.make_dir_recursive_absolute(str(args.out).get_base_dir())
		var file := FileAccess.open(args.out,FileAccess.WRITE)
		if file == null:
			printerr("Cannot write match result: "+args.out)
			quit(4)
			return
		file.store_string(result)
		file.close()
	print("RESULT_JSON ",JSON.stringify(Recorder.plain(summary)))
	quit(0)

static func _army_hp(roster: Dictionary) -> int:
	var total := 0.0
	for unit: Dictionary in roster.values():
		if not unit.get("structure",false) and not unit.get("unarmed",false) and unit.kind != "delivery_truck":
			total += float(unit.get("hp",0.0))
	return roundi(total)

static func sample(controller) -> Dictionary:
	var row := {"t":roundi(controller.time())}
	for side: String in ["red","blue"]:
		var roster: Dictionary = controller.forces._enemies if side == "red" else controller.forces._units
		var producer = controller.red_production if side == "red" else controller.production
		var bank = controller.red_economy if side == "red" else controller.blue_economy
		var army := {}
		for unit: Dictionary in roster.values():
			if unit.get("structure",false) or unit.kind == "delivery_truck": continue
			var kind: String = unit.get("variant",unit.kind)
			army[kind] = int(army.get(kind,0))+1
		row[side] = {"gold":bank.gold,"fuel":bank.stockpiles.get("fuel",0),"steel":bank.stockpiles.get("steel",0),
			"uav_attack":bank.stockpiles.get("uas_small_attack",0),"uav_isr":bank.stockpiles.get("uas_small_isr",0),
			"army":army,"buildings":producer.buildings.values().map(func(b): return b.kind),
			"phase":(controller.provider if side == "red" else controller.blue_provider).phase}
	return row

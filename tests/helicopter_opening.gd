extends SceneTree

const Original = preload("res://tools/strategy_maps/original.gd")
const Balance = preload("res://campaign/balance.gd")
const Recorder = preload("res://campaign/commander/recorder.gd")
var map := "original"
var tier := "easy"
var simulation_step := 1.0/60.0
var game
var failures := 0

func check(ok: bool, message: String) -> void:
	if not ok:
		failures += 1
		printerr("FAIL: ",message)

func _initialize() -> void:
	call_deferred("_run")

func _run() -> void:
	check(Balance.load_workbook(),"Workbook loads")
	DirAccess.make_dir_recursive_absolute("res://outputs/helicopter-acceptance-20261129")
	var config := {"red":"helicopter_flank","blue":"helicopter_flank","seed":2711,"time_limit":1800.0,"match_id":"helicopter-acceptance-"+map}
	var controller
	if map == "original": controller = Original.new(config)
	else:
		game = load(ProjectSettings.get_setting("application/run/main_scene")).instantiate()
		game.map_options = {"site":"blue_north","template":"fronts","red":"helicopter_flank","blue":"helicopter_flank","red_difficulty":tier,"blue_difficulty":tier}
		root.add_child(game)
		current_scene = game
		game.set_physics_process(false)
		game.set_process(false)
		await process_frame
		game.sim_only = true
		controller = game.commander
	for side: String in ["red","blue"]:
		var roster: Dictionary = controller.forces._enemies if side == "red" else controller.forces._units
		check(not roster.values().any(func(u): return u.get("variant","") == "chinook"),side+" starts with no free transport")
		var provider = controller.provider if side == "red" else controller.blue_provider
		# Isolate paid lift execution from an early ground victory; competitive timing is measured by the batches.
		provider.personality.push_after = 1800.0
	var carried := {"red":{},"blue":{}}
	var delivered := {}
	var ground := {}
	var rows := []
	var rate := roundi(1.0/simulation_step)
	for tick in 1800*rate:
		if map == "original": controller._step()
		else: game._physics_process(simulation_step)
		if map == "original" and controller.result != "": break
		if tick % rate != 0: continue
		var row := {"t":(tick+1)/float(rate)}
		for side: String in ["red","blue"]:
			var provider = controller.provider if side == "red" else controller.blue_provider
			var roster: Dictionary = controller.forces._enemies if side == "red" else controller.forces._units
			if not provider.wave.is_empty(): ground[side] = row.t
			for unit: Dictionary in roster.values():
				if unit.get("variant","") != "chinook": continue
				var aim: Vector2 = provider._lift_aim.get(unit.id,Vector2.INF)
				for rider: Dictionary in unit.get("cargo",[]): carried[side][rider.id] = unit.id
				if unit.get("cargo",[]).is_empty() and unit.position.distance_to(aim) <= 12.0:
					for id: String in carried[side]:
						if carried[side][id] == unit.id and roster.has(id) and roster[id].position.distance_to(aim) <= 40.0 and not delivered.has(side):
							delivered[side] = {"t":row.t,"passenger":id,"carrier":unit.id,"aim":aim}
			if tick % (rate*60) == 0:
				var view: Dictionary = controller.observation(side) if map != "fronts" else (controller.observation() if side == "red" else controller.blue_observation())
				row[side] = {"phase":provider.phase,"wave":provider.wave.duplicate(),"economy":view.own.economy,"builders":view.own.units.filter(func(u): return u.role == "builder"),"lifts":view.own.units.filter(func(u): return u.product == "chinook")}
		if tick % (rate*60) == 0:
			rows.append(row)
			print("OPENING ",map," ",row.t," delivered=",delivered," ground=",ground)
			var checkpoint := FileAccess.open("res://outputs/helicopter-acceptance-20261129/"+map+"-"+tier+"-checkpoint.json",FileAccess.WRITE)
			if checkpoint != null:
				checkpoint.store_string(JSON.stringify(Recorder.plain(row),"  "))
				checkpoint.close()
			await process_frame
		if delivered.size() == 2: break
	for side: String in ["red","blue"]:
		var book = controller.orders if side == "red" else controller.blue_orders
		check(delivered.has(side),map+" "+side+" naturally produces a Chinook and delivers an actual passenger")
		check(book.orders.values().any(func(o): return o.type == "build_unit" and o.target == "chinook" and o.status == "completed"),side+" paid Chinook order completes through normal production")
		# A spread decision applies some steps after it looked; a unit lost in between is the only expected refusal (as test_hard_fieldcraft).
		var refused: Array = controller.rejected[side].keys().filter(func(reason): return not reason.ends_with("Unit lost before the order"))
		check(refused.is_empty(),side+" no rejected orders: "+str(controller.rejected[side]))
	var file := FileAccess.open("res://outputs/helicopter-acceptance-20261129/"+map+"-"+tier+".json",FileAccess.WRITE)
	if file != null:
		file.store_string(JSON.stringify(Recorder.plain({"fixture":"paid economy; first ground waves held until both actual deliveries; no economic grants; ground eligibility checked separately in test_fronts_strategies","delivered":delivered,"ground":ground,"carried":carried,"checkpoints":rows}),"  "))
		file.close()
	if game != null:
		game.free()
		current_scene = null
	print("PASS test_helicopter_"+map if failures == 0 else "FAILED test_helicopter_"+map)
	quit(0 if failures == 0 else 1)

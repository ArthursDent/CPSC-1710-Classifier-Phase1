extends SceneTree

const Orders = preload("res://campaign/commander/orders.gd")
var failures := 0

func check(ok: bool, message: String) -> void:
	if not ok:
		failures += 1
		printerr("FAIL: "+message)

func _initialize() -> void:
	call_deferred("_run")

func _run() -> void:
	var game = load(ProjectSettings.get_setting("application/run/main_scene")).instantiate()
	game.map_options = {"site":"blue_north","template":"fronts","red":"balanced","blue":"balanced"}
	root.add_child(game)
	current_scene = game
	game.set_physics_process(false)
	game.set_process(false)
	await process_frame
	var commander = game.commander
	for site: String in game.registry.outposts:
		var point: Dictionary = game.registry.outposts[site]
		var original: String = point.owner
		for owner: String in [original,"red" if original == "blue" else "blue",original]:
			point.owner = owner
			for side: String in ["blue","red"]:
				var seen: Dictionary = commander.observation(side)
				var target := "outpost:"+site
				check(Orders.resolve(target,seen) == point.position,"Public ID resolves across ownership changes: "+target)
				var unit: String = seen.own.units.filter(func(u): return u.product == "infantry")[0].id
				var orders := Orders.new()
				orders.faction = side
				for type: String in ["attack_objective","defend_position"]:
					var offer: Dictionary = Orders.available(seen).orders.filter(func(o): return o.type == type)[0]
					check(offer.targets.count(target) == 1,"Public ID offered once for "+side+" "+type)
					var result: Dictionary = orders.execute({"type":type,"units":[unit],"target":target},seen,game.forces,0.0)
					check(result.status == "accepted","Normal execution accepts "+side+" "+type+": "+result.reason)
					if result.status == "accepted":
						check(orders.orders[result.order].point == point.position,"Executed destination is the public outpost position")
						check(orders.orders[result.order].goals[unit] != null,"%s infantry receives a reachable %s destination at %s" % [side,type,site])
				if owner == side:
					check(Orders.resolve("hold:"+site,seen) == point.position,"Existing friendly hold alias still resolves")
	var seen: Dictionary = commander.blue_observation()
	check(Orders.resolve("outpost:missing",seen) == null,"Unknown public IDs still fail")
	var orders := Orders.new()
	orders.faction = "blue"
	var unit: String = seen.own.units.filter(func(u): return u.product == "infantry")[0].id
	check(orders.execute({"type":"defend_position","units":[unit],"target":"outpost:missing"},seen,game.forces,0.0).status == "rejected","Unknown target rejected through execution")
	seen.erase("outposts")
	check(Orders.resolve("outpost:red_north",seen) == game.registry.outposts.red_north.position,"Existing objective resolution needs no public outpost array")
	check(not Orders.available(seen).orders.is_empty(),"Other map observations need no public outpost array")
	print("PASS test_fronts_outpost_targets" if failures == 0 else "FAILED test_fronts_outpost_targets (%d)" % failures)
	quit(0 if failures == 0 else 1)

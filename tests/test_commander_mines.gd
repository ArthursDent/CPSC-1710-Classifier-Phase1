extends SceneTree

# Commander mines (user, 2026-11-29, option A): a commander may build more than one mine, one per free deposit anywhere
# on the map, and a Gold Mine placed beside a free gold deposit claims it. Acceptance, in a normal Fronts game: Blue is offered
# a second Gold Mine with the neutral centre gold deposits as `deposit:` sites; an unknown site or a site on a non-mine
# is rejected; ordering the centre-north deposit pays, places the mine beside it and claims the deposit for Blue; once built,
# its included Miner loads at that deposit and delivers gold to Blue's bank. Scripted plans still build one of each kind.
const Orders = preload("res://campaign/commander/orders.gd")
const STEP := 0.05
const DEPOSIT := "neutral_center_north_gold"
var failures := 0

func check(ok: bool, message: String) -> void:
	if not ok:
		failures += 1
		printerr("FAIL: "+message)

func _initialize() -> void:
	call_deferred("_run")

func _run() -> void:
	create_timer(600.0).timeout.connect(func(): printerr("FAIL: timed out"); quit(2))
	var game = load(ProjectSettings.get_setting("application/run/main_scene")).instantiate()
	game.map_options = {"site":"blue_north","template":"fronts","red":"balanced","blue":"balanced"}
	root.add_child(game)
	current_scene = game
	game.set_physics_process(false)
	game.set_process(false)
	await process_frame
	var commander = game.commander
	var seen: Dictionary = commander.blue_observation()
	var gold_mine: Dictionary = seen.own.economy.structures.filter(func(s): return s.kind == "gold_mine")[0]
	var ids: Array = gold_mine.sites.map(func(s): return s.id)
	check(gold_mine.error == "","A second Gold Mine is offered: %s" % gold_mine.error)
	check(ids.has("deposit:"+DEPOSIT) and ids.has("deposit:neutral_center_south_gold") and not ids.has("base"),"Free centre gold deposits are its sites: %s" % [ids])
	var iron: Dictionary = seen.own.economy.structures.filter(func(s): return s.kind == "iron_mine")[0]
	check(iron.sites[0].id == "deposit:blue_hub:IRON" and iron.sites.any(func(s): return s.id == "deposit:neutral_center_north_iron"),
		"Iron Mine sites: home deposit first, centre included: %s" % [iron.sites.map(func(s): return s.id)])
	var offer: Array = Orders.available(seen).orders.filter(func(o): return o.type == "build_structure")
	check(not offer.is_empty() and offer[0].structures.any(func(s): return s.kind == "gold_mine" and s.sites.has("deposit:"+DEPOSIT)),"The legal offer lists the sites")
	var dozer: Dictionary = game.forces._units.values().filter(func(u): return u.get("builder",false))[0]
	var side := {"production":commander.production,"economy":game.economy,"diplomacy":commander.blue_diplomacy,"mining":commander.mining}
	var bad: Dictionary = commander.blue_orders.execute({"type":"build_structure","units":[dozer.id],"kind":"gold_mine","site":"deposit:nowhere"},seen,game.forces,0.0,side)
	check(bad.status == "rejected","An unoffered site is rejected: %s" % [bad])
	bad = commander.blue_orders.execute({"type":"build_structure","units":[dozer.id],"kind":"embassy","site":"deposit:"+DEPOSIT},seen,game.forces,0.0,side)
	check(bad.status == "rejected","A site on a building that takes none is rejected: %s" % [bad])
	var gold0: float = game.economy.gold
	var done: Dictionary = commander.blue_orders.execute({"type":"build_structure","units":[dozer.id],"kind":"gold_mine","site":"deposit:"+DEPOSIT},seen,game.forces,0.0,side)
	var deposit: Dictionary = commander.mining.deposits.filter(func(d): return d.id == DEPOSIT)[0]
	var mines: Array = commander.production.buildings.values().filter(func(b): return b.kind == "gold_mine")
	check(done.status == "accepted","The centre Gold Mine order is accepted: %s" % [done])
	check(is_equal_approx(gold0-game.economy.gold,250.0),"It pays 250g: %.1f" % (gold0-game.economy.gold))
	check(mines.size() == 2 and mines.any(func(b): return b.position.distance_to(deposit.position) > 6.0 and b.position.distance_to(deposit.position) <= 30.0),"The second Gold Mine leaves the deposit clear")
	check(deposit.owner == "blue","Building beside it claims the deposit for Blue")
	var later: Dictionary = commander.blue_observation()
	var again: Dictionary = later.own.economy.structures.filter(func(s): return s.kind == "gold_mine")[0]
	check(not again.sites.any(func(s): return s.id == "deposit:"+DEPOSIT),"A claimed deposit is no longer offered")
	# Skip the drive to the centre: put the Bulldozer at the site, then let the normal world build and mine.
	var mine: Dictionary = mines.filter(func(b): return b.position.distance_to(deposit.position) > 6.0 and b.position.distance_to(deposit.position) <= 30.0)[0]
	dozer.position = dozer.destination if dozer.destination != null else mine.position+Vector2(0,10)
	dozer.destination = null
	dozer.route = PackedVector2Array()
	var t := 0.0
	var forward: Array = []
	var delivered := false
	var mined0: float = deposit.get("amount",commander.mining.remaining(deposit))
	while t < 240.0 and not delivered:
		game._physics_process(STEP)
		t += STEP
		if fmod(t,20.0) < STEP:
			print("t=%.0f dozer at %s dest=%s project=%s order=%s mine remaining=%.1f at %s" % [t,dozer.position,dozer.destination,dozer.get("build_project",""),commander.blue_orders.assigned.get(dozer.id,""),mine.build_remaining,mine.position])
		forward = game.forces._units.values().filter(func(u): return u.get("miner",false) and u.get("mining",{}).get("site","") == DEPOSIT)
		delivered = commander.mining.remaining(deposit) < mined0 - 49.0 and forward.any(func(u): return u.mining.state in ["idle","to_deposit"] and u.mining.load < 1.0)
	print("Centre Gold Mine operational=%s after %.0f s; Miners at the deposit %d; mined %.1f" % [commander.production.operational(mine.id),t,forward.size(),mined0-commander.mining.remaining(deposit)])
	check(commander.production.operational(mine.id),"The centre Gold Mine is finished")
	check(not forward.is_empty(),"Its Miner works the claimed deposit")
	check(delivered,"A full load from the centre deposit is delivered")
	# Scripted plans keep one of each kind: with every planned kind built, the balanced plan orders no structure.
	var plan_orders: Array = commander.blue_provider._structures(commander.blue_observation(),[10000.0],[]) if commander.blue_provider.has_method("_structures") else []
	check(plan_orders.filter(func(o): return o.get("kind","") == "gold_mine").is_empty(),"The scripted plan does not repeat the Gold Mine: %s" % [plan_orders])
	# The player's placement (shared Production.place) follows the same rule.
	var south: Dictionary = commander.mining.deposits.filter(func(d): return d.id == "neutral_center_south_gold")[0]
	game.economy.gold += 250.0
	var placed: String = commander.production.place("gold_mine",south.position+Vector2(20,0),game.economy,commander.mining,"blue")
	check(placed != "" and south.owner == "blue","A player Gold Mine beside a free gold deposit claims it: %s %s" % [placed,south.owner])
	print("PASS test_commander_mines" if failures == 0 else "FAILED test_commander_mines (%d)" % failures)
	quit(0 if failures == 0 else 1)

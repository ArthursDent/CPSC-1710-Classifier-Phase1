extends SceneTree

# Enemy commander slice 2 acceptance (planning/enemy-commander.md): in the economy
# scenario red's Miners haul gold to its Gold Mine, the commander queues units with
# build_unit (paid when queued; refused with a reason when it cannot pay), the units
# it built join a later attack, blue earns and replaces losses, the match ends with a
# result, and the recorded match replays from inputs.jsonl with identical hashes.

const Match = preload("res://campaign/commander/match.gd")
const Scripted = preload("res://campaign/commander/scripted_commander.gd")
const Replay = preload("res://campaign/commander/replay_provider.gd")
const Recorder = preload("res://campaign/commander/recorder.gd")
const Orders = preload("res://campaign/commander/orders.gd")
const SOURCE := "test-commander-economy"
const SEED := 1
const LIMIT := 240.0
var failures := 0

func check(ok: bool, message: String) -> void:
	if not ok:
		failures += 1
		printerr(message)

func _initialize() -> void:
	# Validation on a fresh match: a build red cannot pay for is refused, one it can is queued and paid.
	var probe := Match.new({"scenario":"economy","seed":SEED,"provider":Scripted.new({"name":"waves"}),"record":false})
	var start: Dictionary = probe.observation()
	check(start.own.economy.has_all(["gold","buildings","catalogue","deposits"]) and start.own.economy.buildings.size() == 6,"Red's observation holds its gold, six buildings (with the Embassy), catalogue and deposits")
	check(start.own.units.any(func(u): return u.role == "miner") and start.own.economy.deposits.filter(func(d): return d.owner == "red").size() == 3,"Red starts with a Miner and three deposits")
	var actions := Orders.available(start)
	var buildable: Array = actions.orders.filter(func(o): return o.type == "build_unit")
	check(not buildable.is_empty() and buildable[0].products.any(func(p): return p.product == "infantry" and p.cost.gold == 50.0),"build_unit lists infantry at 50g")
	check(actions.unavailable.any(func(u): return u.get("product","") == "fpv_drone"),"Products with pending stats are listed as unavailable with a reason")
	probe.red_economy.gold = 10.0
	var poor: Dictionary = probe.orders.execute({"type":"build_unit","product":"infantry"},probe.observation(),probe.forces,0.0,{"production":probe.red_production,"economy":probe.red_economy})
	check(poor.status == "rejected" and poor.reason == "Needs 50g","A build red cannot pay for is refused: %s" % [poor])
	probe.red_economy.gold = 100.0
	var paid: Dictionary = probe.orders.execute({"type":"build_unit","product":"infantry"},probe.observation(),probe.forces,0.0,{"production":probe.red_production,"economy":probe.red_economy})
	check(paid.status == "accepted" and is_equal_approx(probe.red_economy.gold,50.0) and probe.red_production.buildings.values().any(func(b): return b.queue.size() == 1),"A build red can pay for is queued and paid: %s" % [paid])

	# A recorded match.
	var source := Match.new({"match_id":SOURCE,"scenario":"economy","seed":SEED,"provider":Scripted.new({"name":"waves"}),"time_limit":LIMIT,"record":true})
	var first: Dictionary = source.run()
	var folder: String = source.recorder.folder
	var decisions := Recorder.read_lines(folder.path_join("decisions.jsonl"))
	var executions := Recorder.read_lines(folder.path_join("execution.jsonl"))
	var outcomes := Recorder.read_lines(folder.path_join("outcome.jsonl"))
	var inputs := Recorder.read_lines(folder.path_join("inputs.jsonl"))
	check(first.result != "","The match ends with a result: %s at %.0f s" % [first.result,first.time])
	check(float(outcomes[-1].resources.red_mined) > 100.0,"Red's Miners delivered gold: %.0f" % float(outcomes[-1].resources.red_mined))
	var builds := executions.filter(func(e): return e.get("type","") == "build_unit" and e.status == "completed")
	check(builds.size() >= 3 and first.built.red == builds.size(),"Units red queued came out of its buildings (%d)" % builds.size())
	var starting: Array = decisions[0].observation.own.units.map(func(u): return u.id)
	var produced := {}
	for row: Dictionary in decisions:
		for unit: Dictionary in row.observation.own.units:
			if not starting.has(unit.id):
				produced[unit.id] = true
	var joined := false
	for row: Dictionary in decisions:
		for order: Dictionary in row.decision.orders:
			if order.type == "attack_objective" and order.units.any(func(u): return produced.has(u)):
				joined = true
	check(joined,"Units red built join a later attack")
	check(first.built.blue >= 1 and float(outcomes[-1].blue.built) >= 1.0,"Blue replaced losses or grew (%d built)" % first.built.blue)
	var gold_seen: Array = decisions.map(func(d): return float(d.observation.own.economy.gold))
	check(gold_seen.any(func(g): return g < 600.0),"Red spends gold on its builds")

	# Replay.
	var replayed := Replay.new(inputs,SOURCE)
	var copy := Match.new({"match_id":SOURCE+"-replay","scenario":"economy","seed":SEED,"provider":replayed,"blue_replay":replayed,"time_limit":LIMIT,"replay_of":SOURCE,"record":false})
	var second: Dictionary = copy.run()
	var same: bool = second.hashes.size() == decisions.size()
	for i in mini(second.hashes.size(),decisions.size()):
		same = same and second.hashes[i][1] == decisions[i].state_hash
	check(same and second.result == first.result and second.replay_mismatches.is_empty() and second.built == first.built,
		"The economy match replays with identical hashes (%d of %d), result and builds" % [second.hashes.size(),decisions.size()])

	if failures == 0:
		print("PASS: red Miners and Gold Mine, build_unit paid or refused with a reason, built units join an attack, blue rebuilds, exact replay")
	quit(1 if failures else 0)

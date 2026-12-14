extends SceneTree

# Enemy commander slice 1 acceptance (planning/enemy-commander.md): a recorded
# scout -> attack -> withdraw match by the scripted commander against the scripted
# blue defender replays from its inputs.jsonl, from the same start and seed, with
# identical state hashes at every decision point and the same outcome. Also checks
# the record format, that red's observation holds only what red has seen, and that
# the hash notices a changed order.

const Match = preload("res://campaign/commander/match.gd")
const Scripted = preload("res://campaign/commander/scripted_commander.gd")
const Replay = preload("res://campaign/commander/replay_provider.gd")
const Recorder = preload("res://campaign/commander/recorder.gd")
const Orders = preload("res://campaign/commander/orders.gd")
const SOURCE := "test-commander-source"
const COPY := "test-commander-replay"
const SEED := 2
var failures := 0

func check(ok: bool, message: String) -> void:
	if not ok:
		failures += 1
		printerr(message)

func _initialize() -> void:
	# 1. Record a match.
	var commander := Scripted.new({"withdraw_at":0.85})
	var source := Match.new({"match_id":SOURCE,"seed":SEED,"provider":commander,"record":true})
	var first: Dictionary = source.run()
	var folder: String = source.recorder.folder
	var decisions := Recorder.read_lines(folder.path_join("decisions.jsonl"))
	var executions := Recorder.read_lines(folder.path_join("execution.jsonl"))
	var outcomes := Recorder.read_lines(folder.path_join("outcome.jsonl"))
	var evaluation := Recorder.read_lines(folder.path_join("evaluation.jsonl"))
	var inputs := Recorder.read_lines(folder.path_join("inputs.jsonl"))
	var manifest: Variant = JSON.parse_string(FileAccess.get_file_as_string(folder.path_join("manifest.json")))
	check(manifest.get("schema_version",0) == Recorder.SCHEMA_VERSION,"Recordings declare the unit/order schema version")
	check(first.result == "red_withdrew","The scripted commander withdraws: %s after %.0f s" % [first.result,first.time])

	# The sequence: scout, then attack, then withdraw, each accepted and followed to an end.
	var sequence := []
	for row: Dictionary in decisions:
		for i in row.decision.orders.size():
			var order: Dictionary = row.decision.orders[i]
			check(row.decision.executions[i].status == "accepted","Order %s was accepted: %s" % [order.type,row.decision.executions[i]])
			sequence.append(order.type)
	var firsts := ["scout_area","attack_objective","withdraw"].map(func(t): return sequence.find(t))
	check(firsts.all(func(i): return i >= 0) and firsts[0] < firsts[1] and firsts[1] < firsts[2],"Scout, then attack, then withdraw: %s" % [sequence])
	check(executions.any(func(e): return e.get("type","") == "scout_area" and e.status in ["completed","interrupted"]),"The scout order ran to an end")
	check(executions.any(func(e): return e.get("type","") == "withdraw" and e.status == "completed"),"A withdraw order completed")

	# Record format.
	check(manifest is Dictionary and manifest.match_id == SOURCE and int(manifest.seed) == SEED and manifest.commander.id == Scripted.ID
		and manifest.commander.personality.withdraw_at == 0.85 and manifest.commander.difficulty == "normal" and int(manifest.save_version) > 0
		and manifest.has("game_version") and manifest.blue.id == "scripted-defender","Manifest holds match, seed, versions, commander and opponent: %s" % [manifest])
	check(decisions.size() == first.decisions and decisions.size() >= 3,"One decision record per decision (%d)" % decisions.size())
	var row: Dictionary = decisions[0]
	check(row.has_all(["context","state_hash","observation","available_actions","decision","annotation"])
		and row.context.has_all(["match_id","time","tick","decision","trigger","events"]),"A decision holds context, observation, available actions, decision and annotation")
	check(row.observation.has_all(["time","own","contacts","reports","objectives","home"]) and row.observation.own.units.size() == 3,"The observation holds own forces, contacts, dated reports, objectives and home")
	check(row.available_actions.orders.map(func(o): return o.type) == Orders.MOVES and ["build_unit","build_work","trade"].all(func(t): return row.available_actions.unavailable.any(func(u): return u.type == t)),"Available actions list the legal orders, and build_unit, build_work and trade as unavailable without an economy")
	check(row.annotation != "","The scripted commander annotates its choice")
	check(decisions.any(func(d): return d.context.trigger == "event") and decisions.any(func(d): return d.context.trigger == "tick"),"Decisions come on the 10 s tick and on events")
	check(evaluation.size() == decisions.size() and evaluation.all(func(e): return e.world.has_all(["red","blue","buildings"])),"An evaluation record of the full world per decision")
	check(outcomes.size() >= 2 and outcomes[-1].final and outcomes[-1].result == first.result and outcomes[-1].has_all(["red","blue","resources","territory"]),"Outcome records, ending with the result")
	check(inputs.any(func(i): return i.side == "blue") and inputs.filter(func(i): return i.side == "red").size() == decisions.size(),"Inputs log both sides' orders")

	# Red knows only what red has seen: at the start the blue base is far out of sight.
	var opening: Dictionary = decisions[0]
	check(opening.observation.reports.is_empty() and opening.observation.contacts.is_empty() and not evaluation[0].world.blue.is_empty(),
		"The first observation has no blue contacts although the evaluation record shows blue forces")
	var leaks := 0
	for d in decisions.size():
		var known: Array = decisions[d].observation.reports.map(func(r): return r.id)
		for id: String in decisions[d].observation.contacts:
			if not known.has(id):
				leaks += 1
		for report: Dictionary in decisions[d].observation.reports:
			if float(report.last_seen) > float(decisions[d].observation.time) or float(report.age) < 0.0:
				leaks += 1
	check(leaks == 0,"Every contact is a dated report seen at or before the decision")

	# 2. Replay from inputs.jsonl alone.
	var replayed := Replay.new(inputs,SOURCE)
	var copy := Match.new({"match_id":COPY,"seed":SEED,"provider":replayed,"blue_replay":replayed,"replay_of":SOURCE,"record":true})
	var second: Dictionary = copy.run()
	var same: bool = second.hashes.size() == decisions.size()
	for i in mini(second.hashes.size(),decisions.size()):
		same = same and second.hashes[i][1] == decisions[i].state_hash and int(second.hashes[i][0]) == int(decisions[i].context.tick)
	check(same,"The replay matches the recorded state hash at every decision (%d of %d decisions)" % [second.hashes.size(),decisions.size()])
	check(second.result == first.result and is_equal_approx(second.time,first.time) and second.replay_mismatches.is_empty(),"The replay ends the same way at the same time: %s %.1f s" % [second.result,second.time])
	var copy_outcomes := Recorder.read_lines(copy.recorder.folder.path_join("outcome.jsonl"))
	check(JSON.stringify(copy_outcomes[-1].red) == JSON.stringify(outcomes[-1].red) and JSON.stringify(copy_outcomes[-1].blue) == JSON.stringify(outcomes[-1].blue),"The replay's final losses and buildings match")

	# 3. The hash notices a different order: replace the attack with a hold.
	var altered := inputs.duplicate(true)
	var changed_at := -1
	for entry: Dictionary in altered:
		if entry.side == "red" and changed_at < 0:
			for order: Dictionary in entry.orders:
				if order.type == "attack_objective":
					order.type = "hold"
					changed_at = int(entry.decision)
	var tampered := Replay.new(altered,"altered")
	var third: Dictionary = Match.new({"match_id":"test-commander-altered","seed":SEED,"provider":tampered,"blue_replay":tampered,"record":false}).run()
	var diverged: bool = third.hashes.size() > changed_at+1 and third.hashes[changed_at+1][1] != decisions[changed_at+1].state_hash
	check(changed_at >= 0 and diverged and third.hashes[changed_at][1] == decisions[changed_at].state_hash,"Changing one order changes the state after it, not before")

	if failures == 0:
		print("PASS: commander match recorded (scout, attack, withdraw), record format, red-only observation, exact replay from inputs, hash detects a changed order")
	quit(1 if failures else 0)

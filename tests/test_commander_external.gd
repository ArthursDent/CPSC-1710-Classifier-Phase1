extends SceneTree

# Enemy commander slice 3 plumbing (planning/enemy-commander.md): the external
# provider talks to the commander helper (tools/commander_helper/helper.py, started
# here in mock mode, so no model and no cost). A match driven through the helper
# records the helper's backend, its orders and their results; the helper sees the
# results of the previous orders; the recorded match replays with identical hashes;
# with the helper down a decision has no orders and says why.

const Match = preload("res://campaign/commander/match.gd")
const External = preload("res://campaign/commander/external_provider.gd")
const Replay = preload("res://campaign/commander/replay_provider.gd")
const Recorder = preload("res://campaign/commander/recorder.gd")
const PORT := 8799
const LIMIT := 90.0
var failures := 0

func check(ok: bool, message: String) -> void:
	if not ok:
		failures += 1
		printerr(message)

func _initialize() -> void:
	var audit := {"version":"offers-v1","proposed_orders":[{"type":"launch_uav"}],"blocked_orders":[{"index":0,"reason":"No current offer"}]}
	var offline := External.new({"non_blocking":true})
	var filtered := offline._choice({"orders":[],"order_filter":audit})
	check(filtered.orders.is_empty() and filtered.meta.order_filter == audit,"Raw and blocked proposals survive provider transport without becoming issued orders")
	# Helper down: no orders, and the reason.
	var absent := External.new({"port":PORT})
	var empty: Dictionary = absent.decide({},{},{})
	check(absent.helper.has("error") and empty.orders.is_empty() and str(empty.annotation).begins_with("helper error"),"Without the helper a decision has no orders and says why")

	var script := ProjectSettings.globalize_path("res://tools/commander_helper/helper.py")
	var pid := OS.create_process("py",[script,"--port",str(PORT),"--backend","mock"])
	check(pid > 0,"The helper starts")
	var provider: External = null
	for i in 100:
		provider = External.new({"port":PORT,"personality":"rush"})
		if not provider.helper.has("error"):
			break
		OS.delay_msec(100)
	check(provider.helper.get("backend","") == "mock","The helper answers /info: %s" % [provider.helper])
	var invalid_hold := provider.request("POST","/validate",{"orders":[{"type":"hold","units":["u"],"target":"point:9,8"}],
		"observation":{"own":{"units":[]}},"actions":{"orders":[{"type":"hold","units":["u"],"targets":[]}]}})
	check(invalid_hold.get("valid",true) == false and invalid_hold.get("issues",[]).any(func(i): return i.get("code","") == "unused_field" and i.get("field","") == "target"),"Godot transport retains raw hold targets for field validation")

	var game := Match.new({"match_id":"test-commander-external","scenario":"economy","seed":1,"provider":provider,"time_limit":LIMIT})
	var first: Dictionary = game.run()
	var folder: String = game.recorder.folder
	var manifest: Dictionary = JSON.parse_string(FileAccess.get_file_as_string(folder.path_join("manifest.json")))
	var decisions := Recorder.read_lines(folder.path_join("decisions.jsonl"))
	check(manifest.commander.id == External.ID and manifest.commander.helper.backend == "mock" and manifest.commander.personality.name == "rush","The manifest records the external commander and its backend")
	var builds := 0
	var attacks := 0
	for row: Dictionary in decisions:
		for i in row.decision.orders.size():
			var order: Dictionary = row.decision.orders[i]
			if order.type == "build_unit" and row.decision.executions[i].status == "accepted":
				builds += 1
			if order.type == "attack_objective" and row.decision.executions[i].status == "accepted":
				attacks += 1
	check(builds >= 3 and attacks >= 1,"The helper's orders were carried out (%d builds, %d attacks)" % [builds,attacks])
	check(decisions.all(func(r): return r.provider.get("order_filter",{}).get("version","") == "offers-v3" and r.provider.has("batch_validation")),"Every recorded decision carries the shared batch preflight policy")
	check(decisions.any(func(r): return str(r.provider.get("usage",{}).get("prompt",{}).get("user","")).contains("position_status")),"Observed own movement progress reaches the recorded model prompt")
	check(decisions.all(func(r): return r.provider.get("backend","") == "mock"),"Each decision records the provider's backend")
	check(decisions.any(func(r): return r.annotation == "mock, results seen"),"The helper is told the results of the previous orders")
	check(provider.errors == 0,"No helper errors (%d)" % provider.errors)
	var region_provider := External.new({"port":PORT})
	region_provider.match_id = "test-commander-region-facts"
	var region_view: Dictionary = decisions.back().observation.duplicate(true)
	region_view["position_regions"] = [{"id":"home-sector","centre":region_view.home,"radius":25.0}]
	var region_choice: Dictionary = region_provider.decide(region_view,decisions.back().available_actions,{"time":region_view.time})
	check(region_provider.errors == 0 and str(region_choice.meta.get("usage",{}).get("prompt",{}).get("user","")).contains("POSITION REGIONS (current own-unit snapshot): "),"Public scenario regions reach the helper through the normal external-provider entry point")

	var inputs := Recorder.read_lines(folder.path_join("inputs.jsonl"))
	var replayed := Replay.new(inputs,"test-commander-external")
	var copy := Match.new({"match_id":"test-commander-external-replay","scenario":"economy","seed":1,"provider":replayed,"blue_replay":replayed,"time_limit":LIMIT,"record":false})
	var second: Dictionary = copy.run()
	var same: bool = second.hashes.size() == decisions.size()
	for i in mini(second.hashes.size(),decisions.size()):
		same = same and second.hashes[i][1] == decisions[i].state_hash
	check(same and second.result == first.result,"The externally commanded match replays with identical hashes (%d of %d)" % [second.hashes.size(),decisions.size()])

	provider.request("POST","/quit",{})
	OS.delay_msec(200)
	if OS.is_process_running(pid):
		OS.kill(pid)
	if failures == 0:
		print("PASS: external commander through the helper (mock): orders carried out and recorded, results fed back, exact replay, helper-down fallback")
	quit(1 if failures else 0)

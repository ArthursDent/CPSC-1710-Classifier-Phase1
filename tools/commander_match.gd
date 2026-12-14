extends SceneTree

# Runs recorded commander matches headless (planning/enemy-commander.md).
#   godot --headless --path . --script res://tools/commander_match.gd -- [scenario=economy|probe] [provider=scripted|external] [port=8765] [personality=free|rush|turtle|balanced|waves] [seeds=1-5] [limit=<s>] [withdraw_at=0.55] [replay=<match id>]
# Each match is written to data/matches/<match id>/ (gitignored). With replay=<id>
# the recorded inputs of that match are played again and the state hashes compared.

const Match = preload("res://campaign/commander/match.gd")
const Scripted = preload("res://campaign/commander/scripted_commander.gd")
const Replay = preload("res://campaign/commander/replay_provider.gd")
const Recorder = preload("res://campaign/commander/recorder.gd")
const External = preload("res://campaign/commander/external_provider.gd")

func _initialize() -> void:
	var args := {}
	for arg: String in OS.get_cmdline_user_args():
		var parts := arg.split("=",true,1)
		args[parts[0]] = parts[1] if parts.size() > 1 else ""
	if args.has("replay"):
		quit(0 if replay(args.replay) else 1)
		return
	var seeds: PackedStringArray = str(args.get("seeds","1-3")).split("-")
	var first := int(seeds[0])
	var last := int(seeds[seeds.size()-1])
	var stamp := Time.get_datetime_string_from_system(true).replace(":","").replace("-","")
	for match_seed in range(first,last+1):
		var scenario: String = args.get("scenario","economy")
		var commander
		var label := ""
		if args.get("provider","scripted") == "external":
			commander = External.new({"personality":args.get("personality","free"),"port":int(args.get("port","8765"))})
			if commander.helper.has("error"):
				printerr("Commander helper: %s" % commander.helper.error)
				quit(1)
				return
			label = "ai-%s" % commander.personality
		else:
			var settings := {"name":args.get("personality","waves" if scenario == "economy" else "probe")}
			if args.has("withdraw_at"):
				settings["withdraw_at"] = float(args.withdraw_at)
			commander = Scripted.new(settings)
			label = commander.personality.name
		var id := "%s-%s-s%d-%s" % [stamp,scenario,match_seed,label]
		var config := {"match_id":id,"scenario":scenario,"seed":match_seed,"provider":commander,"record":true}
		if args.has("limit"):
			config["time_limit"] = float(args.limit)
		var game := Match.new(config)
		var summary: Dictionary = game.run()
		print("%s  %s after %.0f s, %d decisions, built red %d blue %d" % [id,summary.result,summary.time,summary.decisions,summary.built.red,summary.built.blue])
		if args.has("quiet"):
			continue
		if commander is External:
			print("   model %s via %s, spent $%.4f, %d helper errors" % [commander.helper.get("model",""),commander.helper.get("backend",""),commander.spent,commander.errors])
		for row: Dictionary in Recorder.read_lines(game.recorder.folder.path_join("decisions.jsonl")):
			if commander is External and str(row.annotation) != "":
				print("   t=%5.1f  -- %s" % [row.context.time,row.annotation])
			for order: Dictionary in row.decision.orders:
				var execution: Dictionary = row.decision.executions[row.decision.orders.find(order)]
				print("   t=%5.1f  %s %s -> %s  [%s%s]" % [row.context.time,order.type,order.get("units",""),order.get("target",order.get("product",order.get("site",order.get("supplier","")))) + (" "+order.work if order.has("work") else "") + (" "+order.action if order.has("action") else ""),
					execution.status," "+execution.reason if execution.reason != "" else ""])
	quit(0)

func replay(id: String) -> bool:
	var folder := ProjectSettings.globalize_path(Recorder.ROOT).path_join(id)
	var inputs := Recorder.read_lines(folder.path_join("inputs.jsonl"))
	var recorded := Recorder.read_lines(folder.path_join("decisions.jsonl"))
	var manifest: Dictionary = JSON.parse_string(FileAccess.get_file_as_string(folder.path_join("manifest.json")))
	var source := Replay.new(inputs,id)
	var game := Match.new({"match_id":id+"-replay","scenario":manifest.get("scenario","probe"),"seed":int(manifest.seed),"provider":source,"blue_replay":source,"replay_of":id,"record":true,
		"time_limit":float(manifest.get("time_limit",Match.TIME_LIMITS[manifest.get("scenario","probe")]/float(Match.TICKS_PER_SECOND)))})
	var summary: Dictionary = game.run()
	var same: bool = summary.hashes.size() == recorded.size()
	for i in mini(summary.hashes.size(),recorded.size()):
		same = same and summary.hashes[i][1] == recorded[i].state_hash
	print("replay of %s: %s, %d decisions, hashes %s" % [id,summary.result,summary.decisions,"match" if same else "DIFFER"])
	return same

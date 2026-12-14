extends SceneTree

# Gate 2: one model match on Original or Two-site (Fronts stays tools/fronts_pilot). The model commands `model_side`
# through the local helper on `port`; the other side is the scripted strategy at `difficulty`/`start`.
#   godot --headless --path . --script res://tools/model_runner/match.gd -- --config <run.json>
const Setup = preload("res://tools/strategy_maps/setup.gd")
const StartingPoints = preload("res://campaign/commander/starting_points.gd")
const Original = preload("res://tools/model_runner/recorded_original.gd")
const Balance = preload("res://campaign/balance.gd")
const External = preload("res://campaign/commander/external_provider.gd")
const Recorder = preload("res://campaign/commander/recorder.gd")

func _initialize() -> void:
	call_deferred("_run")

func _run() -> void:
	var args := OS.get_cmdline_user_args()
	var at := args.find("--config")
	var c: Variant = JSON.parse_string(FileAccess.get_file_as_string(args[at+1])) if at >= 0 and at+1 < args.size() else null
	if not c is Dictionary: return _finish({"error":"usage: -- --config <run.json>"},2)
	if str(c.map) != "original" or str(c.opponent) not in Setup.NAMES or not StartingPoints.valid(str(c.start)) \
			or str(c.difficulty) not in Setup.DIFFICULTIES or str(c.model_side) not in ["red","blue"]:
		return _finish({"error":"invalid map, opponent, difficulty, start or side"},2)
	if not Balance.load_workbook(): return _finish({"error":"balance workbook not loaded: "+Balance.summary()},4)
	# "scripted:<strategy>" stands a scripted commander in for the model: the same recording path, no helper, no cost.
	var stand_in: bool = str(c.model).begins_with("scripted:")
	var model
	if stand_in:
		var strategy := str(c.model).trim_prefix("scripted:")
		if strategy not in Setup.NAMES: return _finish({"error":"unknown scripted stand-in "+strategy},2)
		model = Setup.provider(strategy,str(c.difficulty),{})
	else:
		model = External.new({"port":int(c.port),"personality":"free","mission":str(c.mission),"rules":str(c.rules),
			"timeout_ms":int(c.get("timeout_ms",External.TIMEOUT_MS))})
		if model.helper.is_empty() or model.helper.has("error"): return _finish({"error":"helper unavailable on port %d" % int(c.port)},3)
	var red: bool = c.model_side == "red"
	var config := {"red":"infantry_rush" if red else str(c.opponent),"blue":str(c.opponent) if red else "infantry_rush",
		"red_difficulty":str(c.difficulty),"blue_difficulty":str(c.difficulty),"start":str(c.start),"seed":int(c.seed),
		"time_limit":float(c.time_limit_s),"match_id":str(c.match_id)}
	var game = null
	var controller
	controller = Original.new(config)
	if red: controller.provider = model
	else: controller.blue_provider = model
	# Same faction-private terrain/detection grid the Two-site and experiment matches record (the Original adapter leaves it off).
	controller.capture_spatial = true
	if not stand_in: model.match_id = str(c.match_id)+"/"+str(c.model_side)
	var recorder := Recorder.new()
	var manifest: Dictionary = controller.manifest({})
	manifest.merge({"map":c.map,"map_revision":controller.Layout.REVISION,
		"balance":Balance.summary(),"mode":"model-runner","collection":c.get("collection",{}),"model_side":c.model_side,
		"opponent":c.opponent,"opponent_difficulty":c.difficulty,"start_preset":c.start,"seed":int(c.seed),
		"condition":str(c.get("group","")),"playbook":bool(c.get("playbook",false)),"capture_spatial":true,
		"pilot":bool(c.get("pilot",true)),"training_eligible":bool(c.get("training_eligible",false)),
		"time_limit":float(c.time_limit_s),"rules":c.rules,
		"grants":"scripted start preset "+str(c.start)+"; none added for the model"},true)
	if not recorder.open(str(c.match_id),manifest): return _finish({"error":"cannot open recording"},4)
	controller.model_recorder = recorder
	while controller.result == "" and _field(model,"errors",0) == 0:
		controller._step()
	if controller.result == "": controller.result = "model_error" if _field(model,"errors",0) > 0 else "timeout"
	controller._outcome(true)
	controller.model_recorder = null
	recorder.close()
	var out := {"match_id":c.match_id,"map":c.map,"result":controller.result,
		"time":controller.time(),"decisions":{"red":controller.decision,"blue":controller.blue_decision},
		"model_errors":_field(model,"errors",0),"last_error":str(_field(model,"last_error","")),"model_spent":float(_field(model,"spent",0.0)),"helper":model.helper if not stand_in else {"backend":"scripted"},
		"rejected":controller.rejected,"workbook":Balance.summary()}
	if game != null:
		controller.finish_review()
		game.free()
		current_scene = null
	_finish(Recorder.plain(out),0)

func _finish(data: Dictionary, code: int) -> void:
	print("RESULT_JSON ",JSON.stringify(data))
	quit(code)

# A scripted stand-in has none of the external provider's error/cost fields.
func _field(model, key: String, fallback):
	var value = model.get(key)
	return fallback if value == null else value

extends RefCounted

# A separate local process receives behaviour only. Helper identities never cross this boundary.
const Recorder = preload("res://campaign/commander/recorder.gd")
const WINDOW := 6
var sides := {"red":fresh_side(),"blue":fresh_side()}
var directory := ""
var pid := -1
var ready := false
var jobs := {}
var serial := 0
var started_at := 0
var startup_error := ""

static func fresh_side() -> Dictionary:
	return {"history":[],"identity":"","confidence":0.0,"classified":-1,"active":-1,
		"prediction":[],"predicted":-1,"displayed":false,"message":"Waiting for identification",
		"correct":false,"scored":0,"correct_count":0,"error":""}

func start() -> void:
	if directory != "" or startup_error != "": return
	var python := OS.get_environment("DRONE_CLASSIFIER_PYTHON")
	if python == "":
		for candidate: String in ["res://.venv/Scripts/python.exe","res://outputs/neural-practice-adaptation-20261205/venv/Scripts/python.exe"]:
			var full := ProjectSettings.globalize_path(candidate)
			if FileAccess.file_exists(full):
				python = full
				break
	if python == "" or not FileAccess.file_exists(python) or not FileAccess.file_exists("res://assets/commander_networks/identity.json"):
		startup_error = "Local classifier runtime unavailable"
		return
	directory = ProjectSettings.globalize_path("res://outputs/live-classifier/%d-%d" % [OS.get_process_id(),Time.get_ticks_usec()])
	DirAccess.make_dir_recursive_absolute(directory)
	pid = OS.create_process(python,[ProjectSettings.globalize_path("res://tools/classifier_data/live_inference.py"),"--directory",directory,"--window",str(WINDOW)],false)
	started_at = Time.get_ticks_msec()
	if pid <= 0: startup_error = "Could not start local classifier"

func sample(request: Dictionary, orders: Array = []) -> Dictionary:
	var ctx: Dictionary = request.context
	return Recorder.plain({"observation":request.observation,"available_actions":request.actions,
		"context":{"time":ctx.time,"decision":ctx.decision,"events":ctx.get("events",[])},"orders":orders})

func begin(side: String, request: Dictionary) -> void:
	start()
	var state: Dictionary = sides[side]
	state.active = int(request.context.decision)
	state.predicted = -1
	state.displayed = false
	if not state.history.is_empty() and int(state.history.back().context.decision)+1 != state.active:
		state.history.clear()
		clear_identification(state)
	if state.identity != "" and ready and state.history.size() >= WINDOW-1:
		if state.scored == 0: state.message = "Predicting next decision..."
		_submit(side,"predict",state.active,{"history":state.history,"current":sample(request),"identity":state.identity})

func complete(side: String, request: Dictionary, orders: Array, failed: bool) -> void:
	var state: Dictionary = sides[side]
	var decision := int(request.context.decision)
	if failed:
		state.history.clear() # A failure breaks the contiguous decision sequence.
		clear_identification(state)
		state.message = "Request failed - unscored"
		state.correct = false
	else:
		if state.predicted == decision and state.displayed:
			var actual: Array = []
			for order: Dictionary in orders:
				var kind := str(order.get("type","unknown"))
				if not actual.has(kind): actual.append(kind)
			actual.sort()
			var predicted: Array = state.prediction.duplicate()
			predicted.sort()
			state.correct = actual == predicted
			state.scored += 1
			if state.correct: state.correct_count = int(state.get("correct_count",0))+1
			state.message = ("Correct: " if state.correct else "Miss: ")+order_text(predicted)
		elif state.identity != "":
			state.correct = false
			state.message = "Prediction late / unavailable - unscored"
		var history: Array = state.history
		if not history.is_empty() and int(history.back().context.decision)+1 != decision:
			history.clear()
			clear_identification(state)
		history.append(sample(request,orders))
		while history.size() > WINDOW: history.pop_front()
		if ready and history.size() == WINDOW: _classify(side)
	state.active = -1
	state.predicted = -1

static func order_text(orders: Array) -> String:
	return "No orders" if orders.is_empty() else ", ".join(orders).replace("_"," ")

func _classify(side: String) -> void:
	if jobs.values().any(func(j): return j.side == side and j.kind == "classify"): return
	var history: Array = sides[side].history
	_submit(side,"classify",int(history.back().context.decision),{"history":history})

func _submit(side: String, kind: String, decision: int, body: Dictionary) -> void:
	serial += 1
	var key := "%08d" % serial
	var path := directory.path_join(key+".request.json")
	var file := FileAccess.open(path+".tmp",FileAccess.WRITE)
	if file == null:
		sides[side].error = "Cannot write inference request"
		return
	file.store_string(JSON.stringify(body.merged({"kind":kind})))
	file.close()
	DirAccess.rename_absolute(path+".tmp",path)
	jobs[key] = {"side":side,"kind":kind,"decision":decision,"identity":body.get("identity","")}

func poll() -> void:
	if directory == "" or startup_error != "": return
	if not ready:
		var path := directory.path_join("ready.json")
		if FileAccess.file_exists(path):
			var info: Variant = JSON.parse_string(FileAccess.get_file_as_string(path))
			if not info is Dictionary or info.has("error"):
				startup_error = str(info.get("error","Invalid classifier startup")) if info is Dictionary else "Invalid classifier startup"
				return
			if int(info.get("window",0)) != WINDOW:
				startup_error = "Classifier window mismatch"
				return
			ready = true
			for side: String in sides:
				if sides[side].history.size() == WINDOW: _classify(side)
		elif Time.get_ticks_msec()-started_at > 30000 or not OS.is_process_running(pid):
			startup_error = "Local classifier failed to start"
		return
	if not OS.is_process_running(pid):
		startup_error = "Local classifier stopped"
		return
	for key: String in jobs.keys():
		var path := directory.path_join(key+".reply.json")
		if not FileAccess.file_exists(path): continue
		var response: Variant = JSON.parse_string(FileAccess.get_file_as_string(path))
		DirAccess.remove_absolute(path)
		var job: Dictionary = jobs[key]
		jobs.erase(key)
		if not response is Dictionary: continue
		apply_response(job,response)

static func clear_identification(state: Dictionary) -> void:
	state.identity = ""
	state.confidence = 0.0
	state.predicted = -1
	state.displayed = false
	state.prediction = []
	state.correct = false
	state.message = "Waiting for next decision"

func apply_response(job: Dictionary, response: Dictionary) -> void:
	var state: Dictionary = sides[job.side]
	if response.has("error"):
		state.error = str(response.error)
		return
	state.error = ""
	if job.kind == "classify" and job.decision > state.classified:
		# Ignore results from a segment broken by a failed request.
		if state.history.size() < WINDOW or int(state.history.front().context.decision) > job.decision-(WINDOW-1): return
		var identity := str(response.get("identity",""))
		if identity != state.identity: clear_identification(state)
		state.identity = identity
		state.confidence = float(response.get("confidence",0.0))
		state.classified = job.decision
	elif job.kind == "predict" and job.decision == state.active and state.identity != "" and job.identity == state.identity:
		state.predicted = job.decision
		state.prediction = response.orders
		state.message = "Next: "+order_text(state.prediction)
		state.correct = false

func export_state() -> Dictionary:
	var saved := sides.duplicate(true)
	for state: Dictionary in saved.values():
		state.active = -1
		state.predicted = -1
		state.displayed = false
	return saved

func restore_state(saved: Dictionary) -> void:
	close()
	sides = saved.duplicate(true)
	for state: Dictionary in sides.values():
		state.active = -1
		state.predicted = -1
		state.displayed = false
		state.correct = false
		state.message = "Waiting for next decision" if state.identity != "" else "Waiting for identification"

func close() -> void:
	# Graceful stop also reaches the child of Windows' venv launcher.
	if pid > 0 and OS.is_process_running(pid):
		var stop := FileAccess.open(directory.path_join("stop"),FileAccess.WRITE)
		if stop != null: stop.close()
	elif directory != "":
		for file: String in DirAccess.get_files_at(directory): DirAccess.remove_absolute(directory.path_join(file))
		DirAccess.remove_absolute(directory)
	pid = -1
	directory = ""
	jobs.clear()
	ready = false
	startup_error = ""

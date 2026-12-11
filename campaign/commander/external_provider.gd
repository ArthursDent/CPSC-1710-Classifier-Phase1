extends RefCounted

# A decision provider backed by an AI model through the local commander helper
# (tools/commander_helper/helper.py; planning/enemy-commander.md, slice 3). Each
# decision posts red's observation, the legal orders, the context and the results
# of its previous orders to the helper and returns the model's orders. The match
# validates and executes them like any other provider's, and replay uses the
# recorded orders, never the model.
#
# Headless matches wait for the reply (a blocking request). If the helper cannot be
# reached or the model fails, the decision has no orders and the annotation says why.

const Recorder = preload("res://campaign/commander/recorder.gd")
const ID := "external-commander"
const VERSION := "0.1"
# Longer than the helper's own limit for one decision (380 s at its default 180 s request timeout; helper.DECIDE_MARGIN).
const TIMEOUT_MS := 395000

# Optional style briefs; "free" leaves the strategy to the model.
const BRIEFS := {
	"free": "",
	"rush": "Play an infantry rush: early infantry waves to gain an advantage, with a few extra Miners to keep the gold coming. Skip trade and heavy units.",
	"turtle": "Play a turtle: build bunkers and walls at the named sites, garrison the bunkers, grow the economy, trade for Steel and build heavy armor and artillery before a late push.",
	"balanced": "Play a balanced game: some defences and trade, a mixed force, and mid-game pushes.",
}

var host := "127.0.0.1"
var port := 8765
var match_id := "match"
var personality := "free"
var mission := "" # Experiment mission text, placed above the rules primer (identical for every model).
var rules := "" # The match's own rules (win condition, time limit, pause, cadence), placed after the mission.
var focus := ""
var non_blocking := false
var timeout_ms := TIMEOUT_MS
var helper := {} # the helper's /info: backend, model, version, effort
var errors := 0
var last_error := ""
var spent := 0.0
var _results: Array = [] # [order, execution] pairs from the last decision
var _client: HTTPClient
var _request_body := ""
var _bytes := PackedByteArray()
var _sent := false
var _received_body := false
var _deadline := 0
var _async_result: Dictionary = {}
var _route := ""

func _init(settings: Dictionary = {}) -> void:
	host = settings.get("host",host)
	port = int(settings.get("port",port))
	personality = settings.get("personality",personality)
	mission = settings.get("mission","")
	rules = settings.get("rules","")
	focus = settings.get("focus","")
	non_blocking = settings.get("non_blocking",false)
	timeout_ms = maxi(100,int(settings.get("timeout_ms",TIMEOUT_MS)))
	if not non_blocking:
		helper = request("GET","/info")

func style_brief() -> String:
	var brief: String = BRIEFS.get(personality,personality)
	if focus != "":
		brief += " Force preference: %s. This is a preference, not an exclusive unit list; retain an economy and supporting forces." % focus
	if focus == "drones":
		brief += " Build Drone Infantry, position stopped operators behind an infantry screen, launch ISR UAVs to scout and FPV UAVs against current contacts. Use launch_line as a forward operator position."
	return brief

func describe() -> Dictionary:
	return {"id":ID,"version":VERSION,"personality":{"name":personality,"focus":focus,"brief":style_brief()},"mission":mission,"rules":rules,
		"helper":{"backend":helper.get("backend",""),"model":helper.get("model",""),"version":helper.get("version",""),
			"effort":helper.get("effort",""),"order_filter_version":helper.get("order_filter_version",""),"error":helper.get("error","")}}

func decide(observation: Dictionary, actions: Dictionary, context: Dictionary) -> Dictionary:
	var reply := request("POST","/decide",{"match_id":match_id,"personality":style_brief(),"mission":mission,"rules":rules,
		"observation":Recorder.plain(observation),"actions":Recorder.plain(actions),"context":Recorder.plain(context),"results":_results})
	_results = []
	return _choice(reply)

func _choice(reply: Dictionary) -> Dictionary:
	var budget: Dictionary = reply.get("budget",{})
	if not budget.is_empty(): spent = maxf(spent,float(budget.get("charged",0.0)))
	if reply.has("error"):
		last_error = str(reply.error)
		errors += 1
		return {"orders":[],"annotation":"helper error: %s" % reply.error,"meta":{"error":reply.error,"budget":budget}}
	last_error = ""
	var orders: Array = reply.get("orders",[]).filter(func(o): return o is Dictionary)
	var usage: Dictionary = reply.get("usage",{})
	if budget.is_empty(): spent += float(usage.get("cost",0.0))
	return {"orders":orders,"annotation":reply.get("annotation",""),
		"meta":{"notes":reply.get("notes",""),"backend":reply.get("backend",""),"model":reply.get("model",""),
			"usage":usage,"seconds":reply.get("seconds",0.0),"budget":budget,"dropped_fields":int(reply.get("dropped_fields",0)),"order_filter":reply.get("order_filter",{}),"batch_validation":reply.get("batch_validation",{})}}

# Live transport: every poll does bounded work and never sleeps or waits for a
# socket. Headless decide() remains blocking for deterministic record/replay.
func begin_decision(observation: Dictionary, actions: Dictionary, context: Dictionary) -> bool:
	if _client != null:
		return false
	_request_body = JSON.stringify({"match_id":match_id,"personality":style_brief(),"mission":mission,"rules":rules,"observation":Recorder.plain(observation),
		"actions":Recorder.plain(actions),"context":Recorder.plain(context),"results":_results})
	_results = []
	_async_result.clear()
	_start_async("/info" if helper.is_empty() else "/decide")
	return true

func _start_async(route: String) -> void:
	_route = route
	_client = HTTPClient.new()
	_bytes.clear()
	_sent = false
	_received_body = false
	_deadline = Time.get_ticks_msec()+timeout_ms
	if _client.connect_to_host(host,port) != OK:
		_finish_async({"error":"cannot connect to commander helper"})

func poll_decision() -> Dictionary:
	if _client != null:
		# A final body read can already transition to CONNECTED. Polling that
		# idle HTTP/1.0 socket again would turn a complete reply into an EOF error.
		if not (_received_body and _client.get_status() == HTTPClient.STATUS_CONNECTED):
			_client.poll()
		var status := _client.get_status()
		if Time.get_ticks_msec() >= _deadline:
			_finish_async({"error":"helper reply timed out"})
		elif _received_body and status in [HTTPClient.STATUS_CONNECTED,HTTPClient.STATUS_DISCONNECTED]:
			# HTTP/1.0 closes after a complete body; that is normal completion,
			# just like returning to CONNECTED on a keep-alive connection.
			var parsed: Variant = JSON.parse_string(_bytes.get_string_from_utf8())
			var reply: Dictionary = parsed if parsed is Dictionary else {"error":"helper reply was not JSON"}
			if _route == "/info" and not reply.has("error"):
				helper = reply
				_client.close()
				_start_async("/decide")
			else:
				_finish_async(reply)
		elif status in [HTTPClient.STATUS_CANT_CONNECT,HTTPClient.STATUS_CANT_RESOLVE,HTTPClient.STATUS_CONNECTION_ERROR,HTTPClient.STATUS_TLS_HANDSHAKE_ERROR,HTTPClient.STATUS_DISCONNECTED]:
			_finish_async({"error":"commander helper unavailable at %s:%d%s (HTTPClient status %d)" % [host,port,_route,status]})
		elif status == HTTPClient.STATUS_CONNECTED and not _sent:
			var verb := HTTPClient.METHOD_GET if _route == "/info" else HTTPClient.METHOD_POST
			var error := _client.request(verb,_route,["Content-Type: application/json"],"" if _route == "/info" else _request_body)
			_sent = true
			if error != OK: _finish_async({"error":"helper request failed"})
		elif status == HTTPClient.STATUS_BODY:
			_received_body = true
			var chunk := _client.read_response_body_chunk()
			_bytes.append_array(chunk)
	if not _async_result.is_empty():
		var result := _async_result
		_async_result = {}
		return result
	return {}

func _finish_async(reply: Dictionary) -> void:
	if _client != null: _client.close()
	_client = null
	_async_result = _choice(reply)

func cancel_pending() -> void:
	if _client != null: _client.close()
	_client = null
	_async_result.clear()

# The match reports what happened to the orders it was given (accepted or rejected
# with a reason); the model sees this at its next decision.
func report(orders: Array, executions: Array) -> void:
	_results = []
	for i in mini(orders.size(),executions.size()):
		_results.append([Recorder.plain(orders[i]),Recorder.plain(executions[i])])

# A blocking JSON request to the helper. Returns the reply, or {"error": text}.
func request(method: String, path: String, body: Variant = null) -> Dictionary:
	var client := HTTPClient.new()
	if client.connect_to_host(host,port) != OK:
		return {"error":"cannot connect to the commander helper at %s:%d" % [host,port]}
	var deadline := Time.get_ticks_msec()+timeout_ms
	while client.get_status() in [HTTPClient.STATUS_CONNECTING,HTTPClient.STATUS_RESOLVING]:
		client.poll()
		OS.delay_msec(2)
		if Time.get_ticks_msec() > deadline:
			return {"error":"helper connection timed out"}
	if client.get_status() != HTTPClient.STATUS_CONNECTED:
		return {"error":"commander helper not running at %s:%d (py tools/commander_helper/helper.py)" % [host,port]}
	var text := "" if body == null else JSON.stringify(body)
	var verb := HTTPClient.METHOD_GET if method == "GET" else HTTPClient.METHOD_POST
	if client.request(verb,path,["Content-Type: application/json"],text) != OK:
		return {"error":"helper request failed"}
	while client.get_status() == HTTPClient.STATUS_REQUESTING:
		client.poll()
		OS.delay_msec(2)
		if Time.get_ticks_msec() > deadline:
			return {"error":"helper timed out"}
	if not client.has_response():
		return {"error":"helper gave no response"}
	var bytes := PackedByteArray()
	while client.get_status() == HTTPClient.STATUS_BODY:
		client.poll()
		var chunk := client.read_response_body_chunk()
		if chunk.is_empty():
			OS.delay_msec(2)
		else:
			bytes.append_array(chunk)
		if Time.get_ticks_msec() > deadline:
			return {"error":"helper reply timed out"}
	client.close()
	var parsed: Variant = JSON.parse_string(bytes.get_string_from_utf8())
	return parsed if parsed is Dictionary else {"error":"helper reply was not JSON"}

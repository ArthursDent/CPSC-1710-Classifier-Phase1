extends "res://campaign/commander/live_commander.gd"

# Two independent external providers in the normal world. The world still steps
# blue's production/economy and combat exactly once; LiveCommander steps red's.
# blue_provider, blue_knowledge, blue_orders and blue_decision live in Match (headless matches use them too).
func _init(config: Dictionary) -> void:
	super(config)
	blue_provider = config.get("blue_provider",External.new({"non_blocking":true,"port":8766}))
	blue_provider.match_id = match_id+"/blue"
	provider.match_id = match_id+"/red"
	blue_knowledge.side = "blue"
	blue_orders.faction = "blue"
	_blue_ids = _red_units("blue").keys()

func _record(key: String, row: Dictionary) -> void:
	if key in ["decisions","execution"] and not row.has("side"):
		row = row.merged({"side":"red"})
	super._record(key,row)

func manifest(config: Dictionary) -> Dictionary:
	var data := super.manifest(config)
	data["mode"] = "spectator"
	data["blue"] = blue_provider.describe() if blue_provider != null else config.get("blue_provider").describe()
	data["timing"] = "Independent asynchronous requests; simulation continues. Wall-clock latency can affect play."
	return data

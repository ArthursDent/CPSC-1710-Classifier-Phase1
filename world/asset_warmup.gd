extends Node

# Autoload. vehicle_models.gd and technical_visual.gd preload these 20 models (~0.25 s each). Requesting them on worker
# threads from _init, before the engine reads world.tscn (_ready comes only after it), lets the main scene's preloads
# wait on loads already running in parallel: about 5 s off a Fronts launch. test_vehicle_models keeps the list in step.
const MODELS := ["bulldozer","breacher","miner","cargo_truck","bmp2","apc","bradley","abrams","ew_vehicle","s300",
	"mobile_radar","howitzer","heavy_howitzer","technical","anti_armor","engineer_technical","uas_team_medium",
	"uas_team_large","delivery_truck","mortar_technical"]
const PATH := "res://assets/models/vehicles/%s.glb"

func _init() -> void:
	if "--script" in OS.get_cmdline_args() or "-s" in OS.get_cmdline_args(): return # Test scripts load only what they use.
	for model: String in MODELS: ResourceLoader.load_threaded_request(PATH % model)

func _ready() -> void:
	for model: String in MODELS: # Claim the finished loads so their tasks are released.
		if ResourceLoader.load_threaded_get_status(PATH % model) != ResourceLoader.THREAD_LOAD_INVALID_RESOURCE: ResourceLoader.load_threaded_get(PATH % model)

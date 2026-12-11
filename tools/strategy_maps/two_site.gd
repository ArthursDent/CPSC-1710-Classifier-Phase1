extends "res://tools/two_site_review/commander.gd"

const Setup = preload("res://tools/strategy_maps/setup.gd")
const StartingPoints = preload("res://campaign/commander/starting_points.gd")
var rejected := {"red":{},"blue":{}}
var accepted := {"red":0,"blue":0}

func _init(game, config: Dictionary) -> void:
	var red_tier := str(config.get("red_difficulty","easy"))
	var blue_tier := str(config.get("blue_difficulty","easy"))
	super(game,Setup.provider(config.red,red_tier,config.get("red_flags",{})),Setup.provider(config.blue,blue_tier,config.get("blue_flags",{})),str(config.match_id),float(config.time_limit),{},false)
	match_seed = int(config.seed)
	forces.combat_rng.seed = match_seed
	for side: String in ["red","blue"]:
		var producer = red_production if side == "red" else production
		producer.homed_aircraft = forces.homed_aircraft
		# The prepared Red fixture has no builder; grant the same one Blue starts with.
		if side == "red":
			game.use_site("red_south")
			forces.add_controlled_product("bulldozer",Setup.open_ground(Map.site_anchor("red_south")+Vector2(-25,0)))
		for building: Dictionary in producer.buildings.values():
			if building.kind == "barracks":
				building.rally = building.position+Vector2(0,18)
				building.rally_set = true
	game.use_site("blue_south")
	StartingPoints.apply(self,str(config.get("start","start_1")),game)

func _finish_observation(view: Dictionary, side: String) -> void:
	super(view,side)
	# These batches attack the opposing base; keep the map's capture points as public information.
	view.objectives = view.objectives.filter(func(o): return o.id == "enemy_base")
	Setup.observation(self,side,view)

func _record(key: String, row: Dictionary) -> void:
	if key != "execution" or row.has("type"): return
	var side: String = row.get("side","red")
	if row.get("status","") == "rejected":
		var reason: String = row.get("reason","")
		rejected[side][reason] = int(rejected[side].get(reason,0))+1
	elif row.get("status","") == "accepted": accepted[side] += 1

extends Node

# Combat playtest against a scripted commander (planning/combat-playtest.md). It wraps the normal
# world scene on the two-site map, replaces its units with two equal forces around the central
# capture area, and drives Red. The player is Blue.

const Map = preload("res://shared/two_site_map.gd")
const World = preload("res://shared/world.gd")
const Field = preload("res://campaign/battlefield.gd")
const Economy = preload("res://campaign/economy.gd")
const Data = preload("res://campaign/production_data.gd")

const CENTRE_M := [1415,1750] # Layout metres of the central capture area.
const COPIES := 2
const THINK_SECONDS := 2.0
const WAVES := [90.0,210.0,330.0] # Defensive test: when each Red wave sets off.
const ALERT_M := 700.0 # Offensive test: Red answers Blue seen this close to a post.
const STOCK := 20 # UAVs of each type per side.

# product -> [metres behind the front line, metres either side of the axis, attack wave].
const FORMATION := {
	"infantry":[0,40,0], "engineer":[0,80,0], "drone_infantry":[40,160,1],
	"technical":[60,230,0], "anti_armor":[60,110,0], "abrams":[110,40,1], "bradley":[120,90,1],
	"bmp2":[130,140,1], "commander":[200,20,1], "apc":[220,70,1], "ew_vehicle":[250,20,1],
	"engineer_technical":[260,120,2], "breacher":[270,180,1], "s300":[340,160,2],
	"uas_team_medium":[310,100,1], "uas_team_large":[380,120,1],
	"artillery_105":[430,45,0], "artillery_155":[460,90,0],
	"apache":[400,220,2], "chinook":[500,100,2], "f18":[520,260,2],
}
# Follow behind the fight; never charge.
const SUPPORT := ["apc","chinook","ew_vehicle","commander","breacher","engineer_technical","s300"]

var test := "defense"
var woods := false
var game
var elapsed := 0.0
var _think := 0.0
var _plan := {} # red unit id -> {"wave","post"}
var _status := Label.new()
var _result := ""
var maneuver_flankers: Array = []
var maneuver_peak_suppression := 0.0
var maneuver_struck := false

func _ready() -> void:
	for arg: String in OS.get_cmdline_user_args():
		if arg.begins_with("--test="): test = arg.get_slice("=",1)
		if arg == "--woods": woods = true
	if test not in ["defense","offense","flank","maneuver"]:
		push_error("Use --test=defense, --test=offense, --test=flank or --test=maneuver")
		get_tree().quit(2)
		return
	if test == "maneuver": seed(6)
	game = load("res://world/world.tscn").instantiate()
	game.map_options = {"site":"blue_north","template":"normal"}
	add_child(game)
	_deploy()
	var layer := CanvasLayer.new()
	add_child(layer)
	_status.position = Vector2(12,150)
	_status.add_theme_font_size_override("font_size",16)
	_status.add_theme_color_override("font_outline_color",Color.BLACK)
	_status.add_theme_constant_override("outline_size",6)
	layer.add_child(_status)
	if test == "maneuver" and "--paused" in OS.get_cmdline_user_args(): game.set_paused(true)
	_report()
	DisplayServer.window_set_title("Modern Drone RTS - %s%s test" % [test.capitalize()," woods" if woods else ""])

# Metres east and south of the central capture point, in map units.
func at(east: float, south: float) -> Vector2:
	return Map.point([1000,2550] if woods else CENTRE_M)+Vector2(east,south)/World.METRES_PER_UNIT

func _deploy() -> void:
	var forces = game.forces
	forces._units.clear()
	forces._enemies.clear()
	forces._neutrals.clear()
	var red_bank := Economy.new()
	forces.red_drone_economy = red_bank
	for bank in [game.economy,red_bank]:
		bank.stockpiles.fuel = 100000
		for size: String in ["small","medium","large"]:
			for role: String in ["isr","attack"]:
				bank.stockpiles[Data.uav_stock_key(size,role)] = STOCK
	if test in ["flank","maneuver"]:
		_deploy_flank()
		if test == "maneuver": _start_maneuver()
		return
	var blue_front := -150.0 if test == "defense" else -750.0
	var red_front := 850.0 if test == "defense" else 220.0
	if test == "defense": _build_works()
	forces.home_site_id = "" # Short unit tags; nobody here belongs to a home site.
	for product: String in FORMATION:
		var row: Array = FORMATION[product]
		for i in COPIES:
			var south: float = row[1]*(-1.0 if i == 0 else 1.0)
			var blue_at := at(blue_front-row[0],south)
			if test == "defense": blue_at = _post_in_works(product,i,blue_at)
			_spawn(product,blue_at,false)
			var id := _spawn(product,at(red_front+row[0],south),true)
			if id != "": _plan[id] = {"wave":row[2],"post":forces._enemies[id].position,"product":product}
	# Launching needs a UAV Factory: level 3 unlocks every drone size.
	var production = game.production_view.production
	var factory: String = production.add_building("uav_factory",at(blue_front-800.0,0),true)
	production.buildings[factory]["uav_level"] = 3
	_show(at(blue_front-150.0,0),700.0)

# Four squads and their Commander against four squads that hold, with Level 3 formations already unlocked and a
# Barracks behind Blue for smoke refills.
func _deploy_flank() -> void:
	var forces = game.forces
	var squads: Array = []
	for south: float in [-60.0,-20.0,20.0,60.0]:
		squads.append(_spawn("infantry",at(-600,south),false))
		_spawn("infantry",at(0,south),true)
	var officer := _spawn("commander",at(-640,0),false)
	forces._embed_commander(officer,squads[1],squads)
	forces.commander_best_kills = 15
	game.diplomacy.advisor_level = 2
	var production = game.production_view.production
	var complex: String = production.add_building("training_complex",at(-900,-120),true)
	production.buildings[complex]["complex_level"] = 2
	production.add_building("barracks",at(-800,60),true)
	_show(at(-350,0),500.0)

# The automatic demo owns its script. The player formation menu stays manual.
func _start_maneuver() -> void:
	var forces = game.forces
	game.set_fog(false)
	game.selected_group.assign(forces._units.keys())
	game.selected_id = game.selected_group[0]
	game.order_to_point(at(-200,0),Vector2.RIGHT)
	# This is a choreographed demonstration against a stationary group. Start
	# on contact so the demo shows the arc even when the opening exchange goes badly.
	forces.set_group_script(game.selected_group,"right_flank",{"side":1,"flankers":[game.selected_group.back()],"point":at(-200,0),"waypoints":{},"go":false,"early":true})
	for unit: Dictionary in forces._units.values():
		var record: Dictionary = unit.get("commander",{})
		if record.get("script","") == "right_flank":
			maneuver_flankers = record.flank.flankers.duplicate()
	game.select_unit("")
	_show(at(-150,0),900.0)
	game.duel_pause.visible = true
	game._notify("Blue: pin and right flank. Red: hold and return aimed fire. Space pauses.")

func _observe_maneuver() -> void:
	var forces = game.forces
	for unit: Dictionary in forces._enemies.values():
		maneuver_peak_suppression = maxf(maneuver_peak_suppression,float(unit.get("suppression",0.0)))
	for id: String in maneuver_flankers:
		var unit: Dictionary = forces._units.get(id,{})
		if not unit.is_empty() and not unit.has("flank_leg") and unit.destination == null and forces._enemies.has(String(unit.get("focus",""))):
			maneuver_struck = true

func _show(focus: Vector2, altitude: float) -> void:
	var forces = game.forces
	forces.set_world_buildings(game.all_buildings())
	forces._update_observations()
	game.focus = World.to_metres(focus)
	game.altitude = altitude
	game._sync_units(0.0)
	game._update_camera()
	game._refresh()

func _spawn(product: String, point: Vector2, red: bool) -> String:
	var forces = game.forces
	var kind: String = Data.PRODUCTS[product].sim.kind
	if not Data.PRODUCTS[product].sim.get("aircraft",false):
		point = _open_ground(point,kind)
	var id: String = forces.add_enemy_product(product,point) if red else forces.add_product(product,point)
	if id == "": push_error("Could not deploy "+product)
	return id

func _open_ground(point: Vector2, kind: String) -> Vector2:
	var field = game.forces.field
	for ring in 12:
		for k in 8:
			var candidate := point+Vector2.from_angle(TAU*k/8.0)*ring*3.0
			if World.passable(candidate,kind) and not field.wall_at(candidate):
				return candidate
	return point

# ---------------------------------------------------------------- Blue's works (defensive test)

const BUNKERS := [[-140,-140],[-140,140]]

func _piece(kind: String, east: float, south: float) -> void:
	game.forces.field.structures[Field.fine_key(at(east,south))] = kind

func _build_works() -> void:
	var field = game.forces.field
	for south in range(-100,101,5):
		_piece("trench",-130,south)
	for south in range(30,171,5):
		for side in [-1,1]:
			for east in [40,50]:
				_piece("minefield",east,south*side) # Two belts with a 60 m lane down the middle.
	for east in range(-125,-14,5):
		_piece("wall",east,-185)
		_piece("wall",east,185)
	for bunker: Array in BUNKERS:
		var point := at(bunker[0],bunker[1])
		field.place("bunker",point)
		field.structure_positions[Field.work_key("bunker",point)] = point

# Infantry start in the trench and Drone Infantry in the bunkers.
func _post_in_works(product: String, copy: int, fallback: Vector2) -> Vector2:
	var side := -1.0 if copy == 0 else 1.0
	match product:
		"infantry": return at(-130,35*side)
		"engineer": return at(-130,80*side)
		"drone_infantry": return at(BUNKERS[copy][0],BUNKERS[copy][1])
	return fallback

# ---------------------------------------------------------------- Red

func _physics_process(delta: float) -> void:
	if game == null: return
	if test == "maneuver":
		if game.duel_paused: return
		_observe_maneuver()
	elapsed += delta
	_think += delta
	if _think < THINK_SECONDS: return
	_think = 0.0
	_command_red()
	_report()

func _seen_by_red() -> Array:
	var forces = game.forces
	var seen := []
	for target: Dictionary in forces._units.values():
		for observer: Dictionary in forces._enemies.values():
			if forces._can_see(observer,target):
				seen.append(target)
				break
	return seen

func _nearest(from: Vector2, units: Array) -> Dictionary:
	var best := {}
	for unit: Dictionary in units:
		if best.is_empty() or from.distance_squared_to(unit.position) < from.distance_squared_to(best.position):
			best = unit
	return best

func _command_red() -> void:
	if test == "flank": return # Red stands and shoots.
	var seen := _seen_by_red()
	if test == "maneuver":
		for unit: Dictionary in game.forces._enemies.values():
			unit["immobile"] = true # Defenders hold their posts; a focus now pursues out-of-range targets.
			var target := _nearest(unit.position,seen.filter(func(t): return game.forces._can_see(unit,t)))
			if target.is_empty(): unit.erase("focus")
			else: unit["focus"] = target.id
		return
	for id: String in _plan:
		var unit: Dictionary = game.forces._enemies.get(id,{})
		if unit.is_empty() or float(unit.hp) <= 0.0: continue
		var plan: Dictionary = _plan[id]
		if test == "defense" and elapsed < WAVES[plan.wave]: continue
		var threats := seen
		if test == "offense":
			threats = seen.filter(func(t): return t.position.distance_to(plan.post)*World.METRES_PER_UNIT <= ALERT_M)
		var target := _nearest(unit.position,threats)
		if unit.get("has_drone",false):
			_command_drones(unit,plan,target)
		elif unit.has("artillery"):
			_command_guns(unit,target)
		elif SUPPORT.has(plan.product):
			if test == "defense": _move(unit,at(220,(unit.position.y-at(0,0).y)*World.METRES_PER_UNIT))
		elif not target.is_empty():
			var reach: float = game.forces.direct_reach(unit)
			if unit.position.distance_to(target.position) > reach*0.9:
				_move(unit,target.position+target.position.direction_to(unit.position)*reach*0.7)
		elif test == "defense":
			_move(unit,at(-60,(plan.post.y-at(0,0).y)*World.METRES_PER_UNIT*0.5))
		else:
			_move(unit,plan.post)

# Only issue a route when the goal has really changed, so units are not stuck re-planning.
func _move(unit: Dictionary, goal: Vector2) -> void:
	if unit.position.distance_to(goal) < 4.0: return
	if unit.destination != null and unit.destination.distance_to(goal) < 12.0: return
	unit.erase("focus")
	if unit.get("aircraft",false): unit["landed"] = false
	game.forces._assign_route(unit,goal)

# Gun and drone teams stop at a stand-off distance and work from there.
func _standoff(unit: Dictionary, reach: float, target: Dictionary) -> bool:
	var goal_east := at(-130,0)
	var aim: Vector2 = target.position if not target.is_empty() else goal_east
	if test == "defense" and unit.position.distance_to(aim) > reach*0.85:
		_move(unit,aim+aim.direction_to(unit.position)*reach*0.75)
		return false
	if unit.destination != null:
		unit.destination = null
		unit.route = PackedVector2Array()
	return true

func _command_guns(unit: Dictionary, target: Dictionary) -> void:
	if unit.get("gun_action","") != "" or game.forces.artillery_ready(unit): return
	if _standoff(unit,float(unit.fire_range),target):
		game.forces.submit_gun_order(unit.id,"lay")

func _command_drones(unit: Dictionary, plan: Dictionary, target: Dictionary) -> void:
	if not unit.drones.is_empty(): return
	var size: String = {"uas_team_medium":"medium","uas_team_large":"large"}.get(plan.product,"small")
	# The reach the drone will really be allowed, in map units.
	var reach: float = unit.fire_range if unit.has("drone_size") else game.forces.drone_spec("fpv","small").range
	if not _standoff(unit,reach,target): return
	if target.is_empty() or unit.position.distance_to(target.position) > reach: return
	var drone_id: String = game.forces.launch_drone(unit.id,"fpv",size)
	if drone_id == "": return
	var drone: Dictionary = game.forces._enemies[drone_id]
	drone["target"] = target.id
	game.forces._assign_route(drone,target.position)

# ---------------------------------------------------------------- status

func _fighting(roster: Dictionary) -> int:
	return roster.values().filter(func(u): return float(u.hp) > 0.0 and u.has("variant") and not SUPPORT.has(u.variant)).size()

func _report() -> void:
	var blue := _fighting(game.forces._units)
	var red := _fighting(game.forces._enemies)
	if _result == "":
		if red == 0: _result = "Blue wins"
		elif blue == 0: _result = "Red wins"
	var line := "%s test  %02d:%02d   Blue %d  Red %d" % [test.capitalize(),int(elapsed)/60,int(elapsed)%60,blue,red]
	if test == "maneuver":
		if woods: line += "   WOODLAND"
		line += "\nBlue: pin + right flank | Red: hold + aimed fire\nPeak Red suppression: %.0f%% | Flank firing position: %s | Space: pause" % [maneuver_peak_suppression,"reached" if maneuver_struck else "pending"]
	if test == "defense":
		var next := WAVES.filter(func(t): return t > elapsed)
		if not next.is_empty(): line += "   next Red wave in %d s" % ceili(next[0]-elapsed)
	_status.text = line if _result == "" else line+"   "+_result

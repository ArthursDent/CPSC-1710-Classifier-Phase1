extends SceneTree

const Forces = preload("res://campaign/forces.gd")
const Data = preload("res://campaign/production_data.gd")
const Balance = preload("res://campaign/balance.gd")
const AA = preload("res://campaign/anti_air.gd")
const FrontsCommander = preload("res://campaign/commander/fronts_commander.gd")
const Knowledge = preload("res://campaign/commander/knowledge.gd")
const Field = preload("res://campaign/battlefield.gd")
var failures := 0

func check(ok: bool, message: String) -> void:
	if not ok:
		failures += 1
		printerr("FAIL: "+message)

# Playtest 2026-12-14: Balanced builds a UAV Factory, Red remembers any UAV it saw (FPV reports vanish a second
# after impact), and a UAV sighting is answered by sweeping the nearest woodline.
func _balanced_air_and_drones() -> void:
	var strategy = FrontsCommander.provider_for("balanced")
	check(strategy._plan().has("uav_factory"),"Balanced plans a UAV Factory")
	check(strategy.AIR_DEFENCE == {"ew_vehicle":1,"s300":2},"Air defence buys one EW vehicle and two S300s")
	var f := Forces.new()
	f.theatre = true
	var at := Vector2(330,400)
	f.add_enemy_product("infantry",at)
	var uav := f.launch_drone(f.add_product("drone_infantry",at+Vector2(150,0)),"isr","small")
	f._units[uav].position = at+Vector2(20,0)
	var known := Knowledge.new()
	known.side = "red"
	known.update(f,42.0)
	check(known.air_seen_at == 42.0 and known.export_state().air_seen_at == 42.0,"Red's knowledge records when it last saw a UAV")
	var woods := Vector2.INF
	for x in range(0,1400,20):
		for y in range(0,1400,20):
			if woods == Vector2.INF and Field.terrain_at(Vector2(x,y)) == "Woods": woods = Vector2(x,y)
	var found: Variant = strategy._woods_near(woods+Vector2(120,0),woods)
	check(woods != Vector2.INF and found != null and Field.terrain_at(found) == "Woods" and found.distance_to(woods+Vector2(120,0)) <= strategy.HUNT_REACH,
		"A UAV sighting points the sweep at woods within its reach (%s)" % [found])

func _initialize() -> void:
	call_deferred("run")

func run() -> void:
	check(Balance.load_workbook(),"Conditional workbook loads")
	for red: bool in [false,true]:
		for helicopter: String in ["chinook","apache"]:
			var f := Forces.new()
			f.theatre = true
			var at := Vector2(400,260)
			var shooter := f.add_enemy_product("s300",at) if red else f.add_product("s300",at)
			var target := f.add_product(helicopter,at+Vector2(20,0)) if red else f.add_enemy_product(helicopter,at+Vector2(20,0))
			var targets: Dictionary = f._units if red else f._enemies
			check(targets[target].hp == 300.0,"Helicopter begins with 300 HP")
			f._update_observations()
			AA.step(0.01,f)
			check(not targets.has(target),"First S300 volley (500 x 4 launchers) shoots down a full-health helicopter, red=%s %s" % [red,helicopter])
			var operator := f.add_product("drone_infantry",at+Vector2(20,0)) if red else f.add_enemy_product("drone_infantry",at+Vector2(20,0))
			var uav := f.launch_drone(operator,"isr","small")
			check(uav != "","Small UAV launches")
			if uav != "":
				var drone_health: float = targets[uav].hp
				f._update_observations()
				AA.step(3.98,f)
				check(targets.has(uav) and is_equal_approx(targets[uav].hp,drone_health),"Four-second reload holds the next volley, red=%s" % red)
				AA.step(0.05,f)
				check(not targets.has(uav),"S300 intercepts a UAV after the helicopter, red=%s" % red)
			var shooters: Dictionary = f._enemies if red else f._units
			check(shooters[shooter].hp == shooters[shooter].max_hp,"S300 stays full health for timing check")
	Data.reset()
	_balanced_air_and_drones()
	if failures == 0: print("PASS: workbook S300 2000-damage volleys, one-volley helicopter kills, four-second reload and UAV interception on both sides")
	quit(0 if failures == 0 else 1)

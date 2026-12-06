extends SceneTree

const Forces = preload("res://campaign/forces.gd")
const Data = preload("res://campaign/production_data.gd")
const Save = preload("res://world/world_save.gd")
const World = preload("res://shared/world.gd")
var failures := 0
var game
func check(ok: bool, label: String) -> void:
	if not ok:
		failures += 1
		printerr("FAIL: "+label)
func _initialize() -> void:
	call_deferred("run")

func hostile_launch(f, size := "medium") -> Dictionary:
	var pilot: String = f.add_product("uas_team_medium" if size == "medium" else ("uas_team_large" if size == "large" else "drone_infantry"),Vector2(523,337))
	var drone: String = f.launch_drone(pilot,"isr",size)
	var squad: Dictionary = f._units[pilot]
	var aircraft: Dictionary = f._units[drone]
	f._units.erase(pilot)
	f._units.erase(drone)
	f._enemies[pilot] = squad
	f._enemies[drone] = aircraft
	aircraft.position = Vector2(315,333)
	f._update_observations()
	return {"pilot":pilot,"drone":drone,"origin":squad.position}

func rules() -> void:
	Data.reset()
	var f := Forces.new()
	f.theatre = true
	var one: String = f.add_product("ew_vehicle",Vector2(300,333))
	var launched := hostile_launch(f)
	f._step_electronic_warfare(0.1)
	check(f.ew_reports.is_empty(),"One receiver cannot estimate origin")
	var two: String = f.add_product("ew_vehicle",Vector2(301,333))
	f._step_electronic_warfare(0.1)
	check(f.ew_reports.is_empty(),"Receivers need a separated baseline")
	f._units[two].position = Vector2(330,333)
	f._units[two].destination = Vector2(340,333)
	f._step_electronic_warfare(0.1)
	check(f.ew_reports.is_empty(),"Moving receiver cannot join the pair")
	f._units[two].destination = null
	f._step_electronic_warfare(0.1)
	check(f.ew_reports.has(launched.drone),"Two stopped receivers report an observed UAV")
	var report: Dictionary = f.ew_reports.get(launched.drone,{})
	if not report.is_empty():
		check(report.position != launched.origin and report.position.distance_to(launched.origin) <= report.radius,"Report approximates and contains launch position")
		check(report.receivers.size() == 2 and not report.has("operator"),"Report contains pair and uncertainty, no target identity")
	check(not f._visible.has(launched.pilot) and not f._remembered.has(launched.pilot),"EW does not reveal hidden pilot")
	check(f._enemies.has(launched.drone),"Medium UAV survives unchanged interception rules")
	var rifle: String = f.add_product("infantry",Vector2(300,333))
	check(f.submit_attack(rifle,launched.pilot) == "Target not observed","Estimate cannot target a hidden pilot")
	f._units[two].position = Vector2(800,333)
	f._step_electronic_warfare(29)
	check(f.ew_reports.has(launched.drone),"Last report persists temporarily after pair loss")
	f._step_electronic_warfare(1.1)
	check(f.ew_reports.is_empty(),"Unrefreshed report expires")
	f._units[two].position = Vector2(330,333)
	var small := hostile_launch(f,"small")
	f._update_observations()
	f._step_electronic_warfare(1.1)
	check(not f._enemies.has(small.drone) and f.ew_reports.has(small.drone),"Pair reports before Small UAV shootdown")
	check(f.player_kills == 1,"EW interception counts one global player kill")
	check(not f._enemies[small.pilot].drones.has("isr"),"Shootdown releases operator slot")

func world() -> void:
	game = load(ProjectSettings.get_setting("application/run/main_scene")).instantiate()
	root.add_child(game)
	current_scene = game
	game.set_physics_process(false)
	await process_frame
	var f = game.forces
	f._enemies.clear()
	f._units.clear()
	f.set_drone_economy(null)
	var p = game.production_view.production
	var factory: String = p.add_building("vehicle_factory",Vector2(270,333),true)
	p.buildings[factory]["logistics_level"] = 2
	game.economy.gold = 5000
	game.economy.stockpiles.steel = 10
	game.economy.stockpiles.semiconductor_chips = 10
	game.production_view.select(factory)
	check(game.production_view.product_buttons.has("ew_vehicle"),"Normal Vehicle Factory offers EW vehicles")
	game.production_view.product_buttons.ew_vehicle.pressed.emit()
	game.production_view.product_buttons.ew_vehicle.pressed.emit()
	for i in 60: game._physics_process(1)
	var vehicles: Array = f._units.values().filter(func(u): return u.get("electronic_warfare",false))
	check(vehicles.size() == 2,"Factory deploys the two ordered receivers")
	if vehicles.size() == 2:
		for i in 2:
			vehicles[i].position = Vector2(300+i*30,333)
			vehicles[i].destination = null
			vehicles[i].route = []
	var launched := hostile_launch(f)
	game._physics_process(0.1)
	check(f.ew_reports.has(launched.drone) and game.ew_view.nodes.has(launched.drone),"Normal world step renders the pair report")
	check(not f._visible.has(launched.pilot),"World reporting does not reveal hidden pilot")
	var state := Save.snapshot(game)
	f.ew_reports.clear()
	check(Save.restore(game,state) == "" and f.ew_reports.has(launched.drone),"Save restores launch report and lifetime")
	check(f._enemies[launched.drone].launch_origin == launched.origin,"Save retains original UAV launch position")
	f._units[vehicles[1].id].position = Vector2(800,333)
	f._units[vehicles[1].id].destination = null
	game._physics_process(31)
	check(f.ew_reports.is_empty() and game.ew_view.nodes.is_empty(),"World removes expired report")
	if "render" in OS.get_cmdline_user_args():
		f._units[vehicles[1].id].position = Vector2(330,333)
		f._units[vehicles[1].id].destination = null
		f._units[vehicles[1].id].route = []
		f._enemies[launched.drone].position = Vector2(315,333)
		f._update_observations()
		f._step_electronic_warfare(0.1)
		game._sync_units(0)
		game.production_view.selected = ""
		game.select_unit(vehicles[0].id)
		game.focus = World.to_metres(Vector2(460,337))
		game.altitude = 650
		game._update_camera()
		game._sync_units(0)
		for i in 8: await process_frame
		await RenderingServer.frame_post_draw
		root.get_texture().get_image().save_png("res://planning/media/world-ew-reports.png")
	game.free()
	current_scene = null
	await process_frame

func run() -> void:
	rules()
	await world()
	if failures == 0: print("PASS: EW receiver pair, approximate reports, fog, expiry, interception, production and save")
	quit(0 if failures == 0 else 1)

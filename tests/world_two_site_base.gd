extends SceneTree

const Map = preload("res://shared/two_site_map.gd")
const World = preload("res://shared/world.gd")
const Balance = preload("res://campaign/balance.gd")
const Save = preload("res://world/world_save.gd")
const Field = preload("res://campaign/battlefield.gd")
var builder := ""
var failures := 0
var game

func check(ok: bool, label: String) -> void:
	if not ok:
		failures += 1
		printerr("FAIL: "+label)

func _initialize() -> void:
	call_deferred("run")

func open(site: String, template: String) -> void:
	print("CHECK: opening ",site," / ",template)
	game = load(ProjectSettings.get_setting("application/run/main_scene")).instantiate()
	game.map_options = {"site":site,"template":template}
	root.add_child(game)
	current_scene = game
	game.set_physics_process(false)
	game.set_process(false)
	await process_frame
	if template == "fronts" and game.registry.records.has("blue_hub"):
		# Fronts keeps the CC, Barracks and factories at the rear hub; give suites that open it a Bulldozer there.
		game.registry.activate(game,"blue_hub")
		if game.player_bulldozers().is_empty():
			var hub: Dictionary = game.production_view.production.buildings.values()[0]
			game.forces.add_controlled_product("bulldozer",hub.position+Vector2(0,30))
	print("CHECK: opened ",site," / ",template)

func step(seconds: float) -> void:
	# Physics-frame batches run the actual normal-world tick. Cosmetic frames are
	# omitted between fixed ticks, as when normal physics catches up with rendering.
	await physics_frame
	for i in roundi(seconds*60): game._physics_process(1.0/60.0)

func normalized_state() -> Dictionary:
	var snapshot := Save.snapshot(game)
	snapshot.erase("camera")
	return snapshot

func state_differences(a: Variant, b: Variant, path := "", result: Array = []) -> Array:
	if result.size() >= 20: return result
	if a is Dictionary and b is Dictionary:
		for key: Variant in a:
			if not b.has(key): result.append(path+" missing "+str(key))
			elif a[key] != b[key]: state_differences(a[key],b[key],path+"/"+str(key),result)
		for key: Variant in b:
			if not a.has(key): result.append(path+" unexpected "+str(key))
	elif a is Array and b is Array and a.size() == b.size():
		for i in a.size():
			if a[i] != b[i]: state_differences(a[i],b[i],path+"/"+str(i),result)
	elif a != b:
		result.append(path+": expected "+var_to_str(a)+" actual "+var_to_str(b))
	return result

func check_replay(expected: Dictionary, label: String) -> void:
	var actual := normalized_state()
	if actual != expected:
		printerr("REPLAY DIFFERENCES: ",state_differences(expected,actual,"",[]))
	check(actual == expected,label)

func grant_builder(at: Vector2) -> String:
	var id: String = game.forces.add_controlled_product("bulldozer",at)
	check(id != "","Logged development Bulldozer grant on Open ground")
	return id

func aim(at: Vector2, height := 850.0) -> Vector2:
	game.focus = World.to_metres(at)
	game.altitude = height
	game._update_camera()
	return game.screen_position(at)

func place(kind: String, at: Vector2, dozer: String) -> Dictionary:
	var p = game.production_view.production
	var previous: Array = p.buildings.keys()
	game.select_unit(dozer)
	game.production_view.begin_placing(kind)
	var accepted: bool = game.production_view.try_place(aim(at))
	check(accepted,"Normal world places "+kind+" at "+str(at)+": "+game.notice)
	if not accepted: return {}
	var added: Array = p.buildings.keys().filter(func(id): return id not in previous)
	check(added.size() == 1,"Exactly one paid building created")
	if added.is_empty(): return {}
	return p.buildings[added[0]]

func wait_built(building: Dictionary, limit: float) -> void:
	var elapsed := 0.0
	while not game.production_view.production.operational(building.id) and elapsed < limit:
		await step(1.0)
		elapsed += 1.0
	check(game.production_view.production.operational(building.id),"Dozer completes "+building.kind+" through world construction")

func replay_interval(seconds: float, label: String) -> void:
	check(game.save_game("user://two_site_access.dat"),label+" save succeeds")
	await step(seconds)
	var expected := normalized_state()
	check(game.load_game("user://two_site_access.dat"),label+" load succeeds")
	await step(seconds)
	check_replay(expected,label+" exact replay")

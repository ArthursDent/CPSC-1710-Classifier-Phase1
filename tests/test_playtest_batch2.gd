extends SceneTree

# Second 2026-11-28 playtest batch, small items, through the normal fronts world: pause, Barracks-only kit training,
# Drone Infantry in the Chinook, a 30% faster Chinook and upgrade tooltips that name the benefit.

const Production = preload("res://campaign/production.gd")
const Data = preload("res://campaign/production_data.gd")

var failures := 0
var game

func check(ok: bool, label: String) -> void:
	print(("PASS " if ok else "FAIL ")+label)
	if not ok: failures += 1

func _init() -> void:
	call_deferred("_run")

func key(code: int) -> void:
	var event := InputEventKey.new()
	event.keycode = code
	event.pressed = true
	root.push_input(event,true)

func _run() -> void:
	game = load(ProjectSettings.get_setting("application/run/main_scene")).instantiate()
	game.map_options = {"site":"blue_north","template":"fronts"}
	root.add_child(game)
	game.forces.research.blue.completed.specialist = true # This fixture checks depot access after research.
	current_scene = game
	game.set_physics_process(false)
	await process_frame
	var forces = game.forces

	var squad: Dictionary = forces._units.values().filter(func(u): return u.get("variant","") == "infantry")[0]
	var goal: Vector2 = squad.position+Vector2(0,60)
	forces.submit_move(squad.id,goal)
	check(game.duel_pause.visible,"The Pause button shows in a single-player game")
	key(KEY_SPACE)
	var at: Vector2 = squad.position
	var gold: float = game.economy.gold
	for i in 20: game._physics_process(0.1)
	check(game.duel_paused and squad.position == at and game.economy.gold == gold,"Space pauses: nothing moves or earns")
	game.duel_pause.pressed.emit()
	for i in 20: game._physics_process(0.1)
	check(not game.duel_paused and squad.position != at,"The button resumes")

	check(Production.REARM_KINDS == ["barracks"],"Kits are trained at a Barracks only")
	forces.submit_stop(squad.id) # It stands at the north outpost, beside its Logistics Center and far from any Barracks.
	var books = game.registry.records["blue_north"].production
	game.economy.stockpiles["advanced_munitions"] = 5
	game.economy.gold = 5000.0
	check(books.javelin_training_error(squad.id,forces,game.economy.gold).begins_with("Needs an operational Barracks within"),"An outpost's Logistics Center no longer trains Javelins")

	var chinook: String = forces.add_product("chinook",squad.position+Vector2(4,0))
	var drones: String = forces.add_product("drone_infantry",squad.position+Vector2(6,0))
	forces._units[chinook].landed = true
	check(forces.boarding_error(drones,chinook) == "","Drone Infantry boards a landed Chinook: "+forces.boarding_error(drones,chinook))
	check(forces.submit_board(drones,chinook) == "" and not forces._units.has(drones),"It is aboard")
	check(is_equal_approx(forces._units[chinook].speed*Data.SHEET_UNITS_PER_MAP_UNIT,91.0),"The Chinook flies at 91, 30%% up from 70 (%.1f)" % (forces._units[chinook].speed*Data.SHEET_UNITS_PER_MAP_UNIT))

	check(game.production_view._logistics_benefit(2) == "Level 2: 25% faster work than Level 1 · 2 loading bays","The upgrade tooltip names the benefit")
	var hub_books = game.registry.records["blue_hub"].production
	for i in 6:
		if game.registry.active != "blue_hub": game.switch_site()
	var barracks: String = hub_books.buildings.values().filter(func(b): return b.kind == "barracks")[0].id
	game.select_unit("")
	game.production_view.selected = barracks
	game.economy.gold = 0.0
	game.production_view.refresh()
	var tip: String = game.production_view.upgrade_button.tooltip_text
	check(tip.contains("faster work") and tip.contains("Needs"),"An unaffordable upgrade still lists its benefit: "+tip)

	print("playtest batch 2: %d failures" % failures)
	game.free()
	quit(1 if failures else 0)

extends Node

# Watch the combat effects: a standing firefight on the normal world scene that never ends. Blue guns fire HE and,
# every SMOKE_SECONDS, a smoke screen; rifles, technicals and tanks trade direct fire. Nobody dies or runs dry.
# Launch with PlayEffectsTest.cmd. `--check` runs CHECK_SECONDS headless-friendly and prints what was drawn.

const World = preload("res://shared/world.gd")
const BASE := Vector2(300,262)
const SMOKE_SECONDS := 20.0
const TOP_UP_SECONDS := 2.0
const CHECK_SECONDS := 30.0

var game
var elapsed := 0.0
var _top_up := 0.0
var _smoke := SMOKE_SECONDS*0.5
var _guns: Array = []
var _seen := {}

func _ready() -> void:
	game = load(ProjectSettings.get_setting("application/run/main_scene")).instantiate()
	add_child(game)
	await get_tree().process_frame
	var f = game.forces
	f._units.clear()
	f._enemies.clear()
	f._neutrals.clear()
	f.rounds.clear()
	game.production_view.production.buildings.clear()
	f.set_world_buildings({})
	for i in 3:
		var gun: String = f.add_product("artillery_155" if i == 2 else "artillery_105",BASE+Vector2(-40,-25+i*25))
		f._units[gun].gun_deployment = 1.0 # Laid and ready from the start.
		_guns.append(gun)
	var observer: String = f.add_unit("scout",BASE+Vector2(10,0))
	f._units[observer].sight = 1000.0
	f._units[observer]["unarmed"] = true
	for row: Array in [["infantry",-20],["technical",0],["abrams",20],["infantry",40]]:
		f.add_product(row[0],BASE+Vector2(20,row[1]))
	for row: Array in [["infantry",-20],["bmp2",0],["technical",20],["infantry",40]]:
		f.add_enemy_product(row[0],BASE+Vector2(80,row[1]))
	_top_up_all()
	f._update_observations()
	game.set_fog(false)
	game.focus = World.to_metres(BASE+Vector2(50,10))
	game.altitude = 220.0
	game._update_camera()
	var layer := CanvasLayer.new()
	add_child(layer)
	var note := Label.new()
	note.text = "Effects test: HE barrage, smoke every %ds, direct fire. WASD pans, wheel zooms. Nobody dies." % SMOKE_SECONDS
	note.position = Vector2(12,150)
	note.add_theme_color_override("font_outline_color",Color.BLACK)
	note.add_theme_constant_override("outline_size",6)
	layer.add_child(note)
	DisplayServer.window_set_title("Modern Drone RTS - Effects test")

func _top_up_all() -> void:
	for roster: Dictionary in [game.forces._units,game.forces._enemies]:
		for unit: Dictionary in roster.values():
			unit.hp = unit.max_hp
			if unit.has("ammo_max"): unit.ammo = unit.ammo_max.duplicate()
			if unit.has("suppression"): unit.suppression = 0.0

func _physics_process(delta: float) -> void:
	if game == null or game.forces == null or _guns.is_empty(): return
	elapsed += delta
	_top_up += delta
	_smoke += delta
	if _top_up >= TOP_UP_SECONDS:
		_top_up = 0.0
		_top_up_all()
	if _smoke >= SMOKE_SECONDS:
		_smoke = 0.0
		var gun: Dictionary = game.forces._units[_guns[0]]
		gun.reload = 0.0
		game.forces.fire_smoke(_guns[0],BASE+Vector2(55,-30))
	for effect: Dictionary in game.projectiles.effects:
		_seen[effect.kind] = int(_seen.get(effect.kind,0))+1
	if not game.projectiles._clouds.is_empty(): _seen["smoke_screen"] = 1
	if "--check" in OS.get_cmdline_user_args() and elapsed >= CHECK_SECONDS:
		var kinds := ["det_flash","geyser","blast_smoke","shell_round","tracer","flash","smoke_screen"]
		var missing := kinds.filter(func(k): return not _seen.has(k))
		print("EFFECTS_SEEN ",JSON.stringify(_seen.keys()))
		get_viewport().get_texture().get_image().save_png("res://outputs/artillery-fx-20261211/effects-test.png")
		print("PASS: effects test shows every layer" if missing.is_empty() else "FAIL: never drew %s" % [missing])
		get_tree().quit(0 if missing.is_empty() else 1)

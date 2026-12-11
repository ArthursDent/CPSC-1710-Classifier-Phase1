extends SceneTree

const ReviewWorld = preload("res://tools/two_site_review/world.gd")
const Controller = preload("res://tools/two_site_review/commander.gd")
const Scripted = preload("res://campaign/commander/scripted_commander.gd")
const External = preload("res://campaign/commander/external_provider.gd")
const Balance = preload("res://campaign/balance.gd")
var failures := 0

func check(ok: bool, message: String) -> void:
	if not ok:
		failures += 1
		printerr("FAIL: ",message)

func _initialize() -> void:
	call_deferred("_run")

func _run() -> void:
	Balance.load_workbook()
	var config := {}
	if OS.has_environment("TWO_SITE_REVIEW_CONFIG"):
		config = JSON.parse_string(FileAccess.get_file_as_string(OS.get_environment("TWO_SITE_REVIEW_CONFIG")))
	for arg: String in OS.get_cmdline_user_args():
		if arg.begins_with("--config="):
			config = JSON.parse_string(FileAccess.get_file_as_string(arg.trim_prefix("--config=")))
	var game = load("res://tools/two_site_review/world.tscn").instantiate()
	game.map_options = {"site":"blue_south","template":"prepared"}
	root.add_child(game)
	current_scene = game
	game.set_physics_process(false)
	game.set_process(false)
	await process_frame
	game.prepare_opponents()
	game.review_quiet = true
	var blue = Scripted.new({"name":"balanced"})
	if config.has("port"):
		blue = External.new({"port":int(config.port),"personality":"free","mission":str(config.mission),"rules":str(config.rules)})
		check(not blue.helper.has("error"),"Pilot helper is reachable")
	var seconds := float(config.get("time_limit_s",300.0))
	var id := str(config.get("match_id","test-two-site-commander-review"))
	var c := Controller.new(game,Scripted.new({"name":"aggressive"}),blue,id,seconds,config.get("collection",{}))
	for side: String in ["blue","red"]:
		var seen := c.observation(side,c.blue_knowledge if side == "blue" else c.knowledge,c.blue_orders if side == "blue" else c.orders)
		check(seen.home == game.Map.site_anchor(side+"_south"),side+" home is the updated map anchor")
		check(seen.objectives[0].position != seen.home,side+" has an opposing target")
		check(seen.own.units.all(func(u): return u.id.begins_with(side+"_south_")),side+" owns only its actual site's units")
	check(c.production != c.red_production and c.blue_economy != c.red_economy,"Independent site production and spending")
	check(c.blue_knowledge.reports.is_empty() and c.knowledge.reports.is_empty(),"No enemy contacts injected at start")
	var before: float = c.red_economy.gold
	c.blue_economy.spend(1.0)
	check(c.red_economy.gold == before,"Spending Blue gold does not spend Red gold")
	c.blue_economy.gold += 1.0
	for step in roundi(seconds*60.0)+1:
		c.tick = step
		if step % 600 == 0: c.advance_review()
		if c.review_end(): break
		game._physics_process(1.0/60.0)
		if step % 600 == 0:
			print("REVIEW_PROGRESS ",step/60," s; decisions ",c.blue_decision,"/",c.decision)
			await process_frame
	c.finish_review()
	check(c.decision > 1 and c.blue_decision > 1,"Both commanders complete repeated decisions")
	var site_steps: int = roundi(c.tick / 6.0) # Site economy steps at SITE_HZ (10 Hz) against 60 Hz world ticks.
	check(absi(game.review_steps.blue_south-site_steps) <= 1 and game.review_steps.blue_south == game.review_steps.red_south,"Each site economy advances exactly once per site step")
	var result := {"match_id":id,"seconds":c.time(),"result":c.result,"blue_decisions":c.blue_decision,"red_decisions":c.decision,
		"blue_gold":c.blue_economy.gold,"red_gold":c.red_economy.gold,"map_revision":game.Map.REVISION,
		"model_errors":blue.errors if blue is External else 0,"spent":blue.spent if blue is External else 0.0}
	print("RESULT_JSON ",JSON.stringify(result))
	if "render" in OS.get_cmdline_user_args():
		game.review_quiet = false
		game.focus = game.World.to_metres((game.Map.site_anchor("blue_south")+game.Map.site_anchor("red_south"))*0.5)
		game.altitude = 6200.0
		game.set_fog(false)
		game._update_camera()
		game._sync_units(0.0)
		for i in 4: await process_frame
		await RenderingServer.frame_post_draw
		DirAccess.make_dir_recursive_absolute("res://outputs/two-site-review-fixes-20261127")
		root.get_texture().get_image().save_png("res://outputs/two-site-review-fixes-20261127/scripted-map.png")
	c = null
	for book: Dictionary in game.review_sites.values():
		book.production.neighbours.clear()
		book.production.commander_check = Callable()
	game.free()
	current_scene = null
	await process_frame
	if failures == 0: print("PASS: updated two-site map, one opposing base each, private faction observations, independent spending, repeated recorded decisions through normal world physics")
	quit(0 if failures == 0 else 1)

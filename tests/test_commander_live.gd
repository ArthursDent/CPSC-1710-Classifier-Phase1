extends SceneTree

const Forces = preload("res://campaign/forces.gd")
const Economy = preload("res://campaign/economy.gd")
const Orders = preload("res://campaign/commander/orders.gd")
const Scripted = preload("res://campaign/commander/scripted_commander.gd")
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

func rules() -> void:
	for focus: String in ["drones","infantry","armor"]:
		var profiles := []
		for style: String in ["rush","balanced","turtle"]:
			var provider := Scripted.new({"name":style,"focus":focus})
			profiles.append(provider.personality)
			check(provider.describe().personality.focus == focus,"Force preference recorded")
		check(profiles[0].attack_at < profiles[1].attack_at and profiles[1].attack_at < profiles[2].attack_at,"Commitment size distinguishes styles")
		check(profiles[0].get("works",[]).size() < profiles[2].works.size(),"Turtle invests more in defence")
	var f := Forces.new()
	f.theatre = true
	var bank := Economy.new()
	f.red_drone_economy = bank
	var pilot := f.add_enemy_product("drone_infantry",Vector2(300,333))
	check(f.launch_drone(pilot,"isr") == "","Red cannot launch without stock")
	bank.add_stock("uas_small_isr",1)
	var aircraft := f.launch_drone(pilot,"isr")
	check(aircraft != "" and f._enemies.has(aircraft) and not f._units.has(aircraft),"Launched red drone belongs only to red")
	check(bank.stockpiles.uas_small_isr == 0,"Red launch consumes red stock")
	check(f.launch_drone(pilot,"isr") == "","One UAV per operator role")
	f._assign_route(f._enemies[pilot],Vector2(350,333))
	f.step(0.5)
	check(f._enemies[pilot].position == Vector2(300,333),"Red operator cannot move while airborne")
	f.recall_drone(aircraft)
	f.step(0.5)
	check(not f._enemies.has(aircraft) and bank.stockpiles.uas_small_isr == 1,"Intact red return replenishes red stock")
	bank.add_stock("uas_small_attack",1)
	f._enemies[pilot].destination = null
	var victim := f.add_product("infantry",Vector2(302,333))
	var drone := f.launch_drone(pilot,"fpv")
	f._enemies[drone]["target"] = victim
	f._enemies[drone].position = Vector2(302,333)
	var hp: float = f._units[victim].hp
	f.step(0.1)
	check(f._units[victim].hp < hp and not f._enemies.has(drone),"Red attack UAV damages blue and is expended")
	check(f.player_kills == 0,"Red strikes never grant player kills")

func run() -> void:
	rules()
	game = load(ProjectSettings.get_setting("application/run/main_scene")).instantiate()
	root.add_child(game)
	current_scene = game
	game.set_physics_process(false)
	await process_frame
	game.commander_button.pressed.emit()
	var c = game.commander
	check(c != null and c.human_mode and c.provider.personality.focus == "drones" and c.provider.personality.name == "balanced","HUD starts scripted Drones / Balanced")
	check(c.forces == game.forces and c.production == game.production_view.production,"Live commander shares normal world simulation")
	var human: String = game.forces._units.values().filter(func(u): return u.get("variant","") == "infantry")[0].id
	game.forces.submit_move(human,Vector2(260,340))
	var destination: Vector2 = game.forces._units[human].destination
	game._physics_process(0.5)
	check(game.forces._units[human].destination == destination,"No scripted blue defender overwrites human movement")
	var barracks: String = c.production.buildings.values().filter(func(b): return b.kind == "barracks")[0].id
	game.production_view.select(barracks)
	game.production_view.queue_product("infantry")
	check(not c.production.buildings[barracks].queue.is_empty(),"Normal human production remains available")
	var reconnaissance := false
	var strike := false
	var last_seen_drone := ""
	for i in 520:
		game._physics_process(0.5)
		for u: Dictionary in game.forces._enemies.values():
			if u.get("drone_role","") == "isr": reconnaissance = true
			if u.get("drone_role","") == "fpv":
				strike = true
				last_seen_drone = u.id
		if reconnaissance and strike: break
	check(reconnaissance,"Commander autonomously launches reconnaissance through normal world tick")
	check(strike,"Commander autonomously launches an attack against observed blue")
	check(int(c._built.red) > 0,"Commander legally produces reinforcements")
	print("LIVE: time=",c.time()," decisions=",c.decision," built=",c._built.red," ISR=",reconnaissance," attack=",strike," result=",c.result)
	var mover: Dictionary = game.forces._enemies.values().filter(func(u): return u.kind == "rifle")[0]
	var exact := "point:%.3f,%.3f" % [mover.position.x+6.25,mover.position.y+0.5]
	var position_order := {"type":"scout_area","units":[mover.id],"target":exact}
	check(c.orders.execute(position_order,c.observation(),game.forces,c.time()).status == "accepted","Live world accepts exact positioning through commander orders")
	var exact_goal: Vector2 = Orders.resolve(exact,c.observation())
	check(mover.destination == exact_goal,"Live world uses the requested fractional coordinates")
	var state := Save.snapshot(game)
	var before := var_to_str(c.export_live())
	var red_gold: float = c.red_economy.gold
	var red_income: float = c.red_economy.income_per_minute
	var red_epoch: float = c.red_economy._epoch_remaining
	game._physics_process(0.5)
	check(Save.restore(game,state) == "","Live save restores")
	c = game.commander
	check(var_to_str(c.export_live()) == before,"Save preserves provider, knowledge, orders, economy and scheduling")
	check(c.orders.order_of(mover.id).target == exact and game.forces._enemies[mover.id].destination == exact_goal,"Save/load preserves exact target and movement destination")
	check(c.red_economy.income_per_minute == red_income and c.red_economy._epoch_remaining == red_epoch,"Restored red economy keeps income and epoch")
	check(c.red_economy.gold == red_gold and c.forces.red_drone_economy == c.red_economy,"Restored drone stock bank is red's economy")
	for id: String in c.red_production.buildings:
		check(is_same(c.red_production.buildings[id],game.forces._enemies[id]),"Restored red building damage remains shared with production")
	if last_seen_drone != "": check(game.forces._enemies.has(last_seen_drone),"Live save preserves airborne attack UAV")
	# Red's economy steps at the world's SITE_HZ with the summed time, on the step after the world's own site step.
	var cadence := Save.snapshot(game) # Restored after, so the staged-decision checks below start as before.
	var red_steps := 0
	var off_phase := 0
	for i in 15:
		var world_stepped_last: bool = game.site_delta == 0.0
		game._physics_process(1.0/30.0)
		if c._red_site_delta == 0.0:
			red_steps += 1
			if not world_stepped_last or game.site_delta == 0.0: off_phase += 1
	check(c.result != "" or (red_steps == 5 and off_phase == 0),"Red's economy steps every third tick, never with the world's site step (%d steps, %d off phase)" % [red_steps,off_phase])
	check(Save.restore(game,cadence) == "","Live save restores after the cadence check")
	c = game.commander
	game._physics_process(0.5)
	# The world spreads a scripted decision over steps, one part each (observation parts, list, choose, apply); a save between them keeps it.
	while not c._staged.is_empty(): c._step_staged() # Drain without scheduling a second decision in the same frame.
	c.fixed_interval = true # Contacts must not schedule a new decision during this isolated staging check.
	c._next_scheduled_tick = c.tick
	var counted: int = c.decision
	game._physics_process(0.5)
	var parts: Array = c._staged.get("parts",[]).duplicate()
	c._next_scheduled_tick = c.tick+100000 # Keep the next periodic slot outside the staged-decision check.
	check(not c._staged.is_empty() and c.decision == counted and parts == c._observation_parts()+["actions","pick","apply"],
		"A world decision starts with no part run (%d, %s)" % [c.decision-counted,parts])
	game._physics_process(0.5)
	check(c._staged.parts.size() == parts.size()-1 and c._staged.seen.has("own"),"Each step runs one part: the first builds the units part")
	var mid := Save.snapshot(game)
	var staged := var_to_str(c._staged)
	for i in parts.size()-2: game._physics_process(0.5)
	check(c.decision == counted and c._staged.parts == ["apply"],"Choosing waits for every observation part (%s)" % [c._staged.get("parts",[])])
	game._physics_process(0.5)
	check(c.decision == counted+1 and c._staged.is_empty(),"The decision applies on its last part")
	check(Save.restore(game,mid) == "","Save taken mid-decision restores")
	c = game.commander
	check(var_to_str(c._staged) == staged,"Save keeps the decision in progress")
	for i in parts.size()-1: game._physics_process(0.5)
	check(c.decision == counted+1,"The restored decision completes after its remaining parts")
	var seen := {"own":{"economy":{"gold":c.red_economy.gold+500.0,"stockpiles":{},"catalogue":[{"product":"apache","error":""}]}}}
	c._fresh_bank(seen,c.red_economy,c.red_production)
	check(seen.own.economy.gold == c.red_economy.gold and seen.own.economy.stockpiles == c.red_economy.stockpiles,"A spread decision chooses with the gold it has now, not the gold it saw")
	check(seen.own.economy.catalogue[0].error != "","A spread decision rechecks the catalogue it saw (no Helo Factory: %s)" % seen.own.economy.catalogue[0].error)
	# Review K1: a frame of 0.35 s is 21 ticks, which never lands on a multiple of DECISION_TICKS in step; every 10 s slot still decides.
	c.fixed_interval = true
	c._next_scheduled_tick = c.tick
	var first: int = c.decision
	for i in 172: game._physics_process(0.35)
	check(c.decision-first >= 6,"Scheduled decisions survive tick jumps (%d in 60 s)" % (c.decision-first))
	c.fixed_interval = false
	if "render" in OS.get_cmdline_user_args():
		game.focus = World.to_metres(Vector2(350,310))
		game.altitude = 1800
		game._update_camera()
		for i in 10: await process_frame
		await RenderingServer.frame_post_draw
		root.get_texture().get_image().save_png("res://planning/media/world-commander-test.png")
	# Winning and restarting use the same controls the human sees.
	for b: Dictionary in c.red_production.buildings.values():
		if b.kind == "construction_center": b.hp = 0
	game._physics_process(0.5)
	check(game.commander.result == "Blue victory","Destroying red Construction Center ends test")
	game.commander_button.pressed.emit()
	check(game.commander.result == "" and game.commander.tick == 0,"Restart button resets commander and world")
	game.free()
	current_scene = null
	await process_frame
	if failures == 0: print("PASS: nine strategy profiles, red UAV rules, human world entry, autonomous drone combat, save/load, victory and restart")
	quit(0 if failures == 0 else 1)

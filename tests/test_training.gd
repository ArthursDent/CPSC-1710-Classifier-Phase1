extends SceneTree

const Training = preload("res://campaign/training.gd")
const Production = preload("res://campaign/production.gd")
const Economy = preload("res://campaign/economy.gd")
const Forces = preload("res://campaign/forces.gd")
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
	var p := Production.new()
	var e := Economy.new()
	e.gold = 2000
	var id := p.add_building("barracks",Vector2(300,300),true)
	check(Training.upgrade_error(p,id,e.gold,4).begins_with("Needs 5"),"Level 2 kill gate")
	check(Training.upgrade(p,id,e,5) and e.gold == 1750,"Level 2 cost")
	p.step(59.5)
	check(int(p.buildings[id].get("training_level",1)) == 1,"Upgrade waits exact duration")
	p.step(0.5)
	check(p.buildings[id].training_level == 2,"Level 2 at 60 seconds")
	check(Training.upgrade_error(p,id,e.gold,14).begins_with("Needs 15"),"Level 3 kill gate")
	check(p.set_training_factor(id,1.5) and p.queue(id,"infantry",e),"Fractional recruitment choice")
	check(p.buildings[id].queue[0].duration == 30 and is_equal_approx(p.buildings[id].queue[0].training,0.05),"Recruitment snapshots proportional time/bonus")
	p.set_training_factor(id,2)
	check(p.buildings[id].queue[0].duration == 30,"Later selection leaves queue unchanged")
	check(p.queue_javelin_infantry(id,e) and p.buildings[id].queue[1].duration == 70,"Javelin adds unscaled 30s to 40s training")
	check(not p.set_training_factor(id,2.1),"Duration cannot exceed level")
	check(Training.upgrade(p,id,e,15),"Level 3 upgrade begins")
	p.step(100)
	check(p.buildings[id].training_level == 2,"Level 3 upgrade waits behind the two queued squads")
	p.step(90)
	check(p.buildings[id].training_level == 3 and e.gold == 1100,"Level 3 time and cost")
	var f := Forces.new()
	f.theatre = true
	var unit: Dictionary = f._units[f.add_product("infantry",Vector2(320,300))]
	var base_range: float = unit.fire_range
	var base_hit: float = f.Combat.damage_per_hit(unit,60,0.8)
	var base_accuracy: float = f.Combat.hit_chance(unit,false,0)
	Training.apply(unit,0.1)
	check(is_equal_approx(unit.fire_range,base_range*1.1) and is_equal_approx(f.Combat.damage_per_hit(unit,60,0.8),base_hit*1.1) and is_equal_approx(f.Combat.hit_chance(unit,false,0),base_accuracy*1.1),"Independent range, damage and accuracy bonuses")
	Training.apply(unit,0.2)
	Training.apply(unit,0.2)
	check(is_equal_approx(unit.fire_range,base_range*1.2),"Replacing training never stacks range")
	f.equip_javelin(unit.id)
	check(is_equal_approx(unit.secondary.range,36),"Later Javelin receives the trained, reduced range")
	Training.apply(unit,0.1)
	check(Training.start_field(unit.id,f,p,3,e) == "" and unit.training_remaining == 20,"Field retraining uses only extra time")
	check(p.javelin_training_error(unit.id,f,e.gold) == "Squad training in progress","Quality training blocks rearm")
	unit.destination = Vector2(350,300)
	Training.step_field(10,f,p)
	check(unit.training_remaining == 20,"Moving pauses training")
	unit.destination = null
	unit.position = Vector2(401,300)
	Training.step_field(10,f,p)
	check(unit.training_remaining == 20,"Outside radius pauses training")
	unit.position = Vector2(320,300)
	p.buildings[id].build_remaining = 1
	Training.step_field(10,f,p)
	check(unit.training_remaining == 20,"Unavailable Barracks pauses training")
	p.buildings[id].build_remaining = 0
	Training.step_field(20,f,p)
	check(is_equal_approx(unit.training,0.2) and is_equal_approx(unit.fire_range,base_range*1.2),"Field training resumes and replaces bonus")
	var fresh: String = f.add_product("infantry",Vector2(320,300))
	check(p.start_javelin_training(fresh,f,e) == "" and Training.field_error(fresh,f,p,2,e.gold) == "Javelin rearm in progress","Rearm blocks quality training")
	f.add_garrison("KILL",Vector2(340,300),1)
	var victim: Dictionary = f._enemies.KILL
	victim.hp = 0
	f._award_kill_xp(victim,unit.id)
	f._award_kill_xp(victim,unit.id)
	check(f.player_kills == 1,"Global kill credit once per enemy")
	f._award_kill_xp(unit,unit.id)
	check(f.player_kills == 1,"Friendly casualties give no global kills")
	var shooter: String = f.add_product("infantry",Vector2(320,300))
	f.add_garrison("POSTHUMOUS",Vector2(340,300),1)
	f._fire(f._units[shooter],f._enemies.POSTHUMOUS,"blue",100)
	check(f.rounds.back().blue_credit,"Projectile records player provenance at launch")
	f._units.erase(shooter)
	for round: Dictionary in f.rounds:
		round.damage = 100
		round.remaining = 0
	f._theatre_combat(0.1)
	check(f.player_kills == 2,"Delayed projectile kill counts after shooter death")
	var operator: String = f.add_product("drone_infantry",Vector2(320,300))
	Training.apply(f._units[operator],0.2)
	var aircraft: Dictionary = f._units[f.launch_drone(operator,"fpv")]
	check(is_equal_approx(aircraft.mission_range,f.drone_spec("fpv").range*1.2) and is_equal_approx(aircraft.damage_scale,1.2),"Drone Infantry training affects UAV range and damage")
	var seconds: float = Production.Data.SETTINGS.barracks_l2_seconds
	Production.Data.SETTINGS.barracks_l2_seconds = 0
	var instant := p.add_building("barracks",Vector2(360,300),true)
	check(Training.upgrade(p,instant,e,5) and p.buildings[instant].training_level == 2,"Zero-duration workbook upgrade completes immediately")
	check(not Training.upgrade(p,instant,e,5),"Instant upgrade cannot be purchased repeatedly at the old gate")
	Production.Data.SETTINGS.barracks_l2_seconds = seconds

func world() -> void:
	game = load(ProjectSettings.get_setting("application/run/main_scene")).instantiate()
	root.add_child(game)
	current_scene = game
	game.set_physics_process(false)
	await process_frame
	game.forces._enemies.clear()
	var view = game.production_view
	var p = view.production
	var f = game.forces
	game.economy.gold = 5000
	f.player_kills = 5
	var id: String = p.add_building("barracks",Vector2(300,333),true)
	view.sync(0)
	view.select(id)
	var controls = view.training_controls
	check(controls.box.visible and not controls.upgrade.disabled,"Normal Barracks upgrade control")
	controls.upgrade.pressed.emit()
	for i in 60: game._physics_process(1)
	check(p.buildings[id].training_level == 2,"World advances Barracks upgrade")
	controls.duration.value = 2
	view.product_buttons.infantry.pressed.emit()
	controls.duration.value = 1
	check(p.buildings[id].queue[0].duration == 40,"World controls snapshot queued duration")
	for i in 40: game._physics_process(1)
	var squads: Array = f._units.values().filter(func(u): return u.get("training",0) > 0)
	check(squads.size() == 1 and is_equal_approx(squads[0].training,0.1),"World deploys one trained squad")
	var trainee: String = f.add_product("infantry",Vector2(320,333))
	view.selected = ""
	game.select_unit(trainee)
	view.refresh()
	check(controls.box.visible and not controls.action.disabled,"Normal squad retraining control")
	var before: float = game.economy.gold
	controls.action.pressed.emit()
	check(game.economy.gold == before-25 and f._units[trainee].training_remaining == 20,"World field order costs 25g / 20s")
	game._physics_process(5)
	var state := Save.snapshot(game)
	f.player_kills = 0
	f._units[trainee].training_remaining = 0
	check(Save.restore(game,state) == "" and f.player_kills == 5 and f._units[trainee].training_remaining == 15,"Save restores kills and in-progress field training")
	for i in 15: game._physics_process(1)
	check(is_equal_approx(f._units[trainee].training,0.1),"Restored world completes training")
	f.player_kills = 15
	view.select(id)
	controls.upgrade.pressed.emit()
	game._physics_process(10)
	p.set_training_factor(id,1.5)
	view.queue_product("engineer")
	state = Save.snapshot(game)
	check(Save.restore(game,state) == "" and Production.upgrade_remaining(p.buildings[id],"training_level") == 80 and p.buildings[id].queue.back().duration == 30,"Save restores upgrade, selector and queued profile")
	if "render" in OS.get_cmdline_user_args():
		game.focus = World.to_metres(Vector2(300,333))
		game.altitude = 240
		game._update_camera()
		game.set_fog(false)
		view.select(id)
		for i in 8: await process_frame
		await RenderingServer.frame_post_draw
		root.get_texture().get_image().save_png("res://planning/media/world-training.png")
	game.free()
	current_scene = null
	await process_frame
func run() -> void:
	research_rules()
	research_effects()
	vehicle_research()
	rules()
	await world()
	if failures == 0: print("PASS: training rules, queue profiles, field retraining, world controls and save")
	quit(0 if failures == 0 else 1)

func vehicle_research() -> void:
	var f := Forces.new()
	f.theatre = true
	var points := {}
	for y in range(180,401,5):
		for x in range(200,751,5):
			var at := Vector2(x,y)
			var ground: String = f._terrain(at)
			if ground in ["Woods","Open","Road"] and not points.has(ground): points[ground] = at
	check(points.size() == 3,"Vehicle research fixture has woodland, road and open ground")
	if points.size() != 3: return
	for product: String in ["technical","bmp2","bradley","abrams","cargo_truck","bulldozer","miner","artillery_105","artillery_155","infantry","mortar_60","chinook","c130"]:
		for side: String in ["blue","red"]:
			var id: String = f.add_product(product,points.Woods) if side == "blue" else f.add_enemy_product(product,points.Woods)
			var u: Dictionary = f._units[id] if side == "blue" else f._enemies[id]
			for ground: String in points:
				var distances := []
				for unlocked: bool in [false,true]:
					f.research[side].completed.woodland_mobility = unlocked
					u.position = points[ground]
					u.destination = u.position+Vector2(5,0)
					u.route = PackedVector2Array([u.destination])
					f._advance(u,0.1)
					distances.append(u.position.distance_to(points[ground]))
				var boosted: bool = ground == "Woods" and product not in ["infantry","mortar_60","chinook","c130"]
				check(distances[0] > 0 and absf(distances[1]-distances[0]*(2 if boosted else 1)) < 0.0001,"Woodland Mobility terrain/class rule: "+side+" "+product+" "+ground)
			f.research[side].completed.erase("woodland_mobility")
	var truck: Dictionary = f._units[f.add_product("cargo_truck",points.Woods)]
	f.research.blue.completed.woodland_mobility = true
	truck["speed_cap"] = 0.1
	truck.destination = points.Woods+Vector2(5,0)
	truck.route = PackedVector2Array([truck.destination])
	f._advance(truck,1)
	var capped: float = truck.position.distance_to(points.Woods)
	check(capped > 0 and capped <= 0.1,"Vehicle research respects formation speed cap")
	truck.position = points.Woods
	truck.route = PackedVector2Array([truck.destination])
	f.fuel_empty = true
	f._advance(truck,1)
	check(absf(truck.position.distance_to(points.Woods)-capped*f.empty_fuel_speed) < 0.0001,"Vehicle research retains out-of-fuel penalty")

func research_rules() -> void:
	var Research = preload("res://campaign/research.gd")
	var r = Research.new()
	check(r.select("shock").begins_with("Needs Machine"),"Research prerequisite enforced")
	check(r.select("machine_gun") == "","Starting research has no combat gate")
	r.step(20,1)
	r.select("")
	r.step(50,1)
	check(r.progress.machine_gun == 20,"Paused research keeps progress and banks no output")
	r.select("machine_gun")
	r.step(40,1)
	check(r.has("machine_gun") and r.active == "","Project completes at its point cost")
	check(r.select("shock").contains("500 combat"),"Tier two combat gate")
	r.combat_score = 500
	r.select("shock")
	r.step(15,1)
	r.select("raider")
	r.step(10,1)
	r.select("shock")
	check(r.progress.shock == 15 and r.progress.raider == 10,"Branch switching retains both projects")
	var restored = Research.new()
	restored.import_state(r.export_state())
	check(restored.active == "shock" and restored.progress == r.progress and restored.combat_score == 500,"Research state round trips")
	r.combat_score = 3000
	r.completed.specialist = true
	check(r.select("capacity") == "","Capacity needs Specialist Weapons, not its tier-three siblings")
	r.completed.airborne_drones = true
	check(r.select("sniper") == "","Sniper needs Airborne Drone Operations, not Fast-Rope")
	var f := Forces.new()
	f.theatre = true
	var p := Production.new()
	var e := Economy.new()
	e.gold = 5000
	f.drone_economy = e
	var barracks := p.add_building("barracks",Vector2(300,300),true)
	var lab := p.add_building("research_facility",Vector2(320,300),true)
	f.set_world_buildings(p.buildings)
	check(p.requirement_error("research_facility") == "One Research Facility per faction","Only one research facility")
	var rifle := f.add_product("infantry",Vector2(300,310))
	var enemy := f.add_enemy_product("infantry",Vector2(700,310))
	check(f.select_research("blue","machine_gun") == "","Operational lab starts research")
	f.step(20)
	p.buildings[lab].workers = 0
	f.step(10)
	check(is_equal_approx(f.research.blue.progress.machine_gun,20),"Unstaffed lab pauses research")
	p.buildings[lab].workers = 20
	f.step(40)
	check(f.research.blue.has("machine_gun") and not f.research.red.has("machine_gun"),"One RP per simulation second, faction isolated")
	var before: float = e.gold
	check(f.purchase_equipment(rifle,"machine_gun") == "" and e.gold == before-50,"One machine gun purchased per squad, not per soldier")
	f._step_infantry_equipment(29.9)
	check(not f._units[rifle].get("equipment",[]).has("machine_gun"),"First equipment training takes 30 seconds")
	f._step_infantry_equipment(0.1)
	check("machine_gun" in f.equipment_items(f._units[rifle]),"Trained equipment fitted")
	f._step_infantry_equipment(3)
	check(is_equal_approx(f.infantry_damage_multiplier(f._units[rifle],f._enemies[enemy]),1.5),"Deployed machine gun adds 50% personnel damage")
	f.research.blue.completed.shock = true
	check(f.equipment_error(rifle,"body_armour") == "All equipment slots occupied","Armour shares squad equipment slot")
	f.research.blue.completed.capacity = true
	check(f.purchase_equipment(rifle,"body_armour") == "","Capacity permits second distinct item")
	f._step_infantry_equipment(30)
	check(f.equipment_items(f._units[rifle]).size() == 2,"Two squad items equipped")
	check(is_equal_approx(f.infantry_damage_multiplier(f._enemies[enemy],f._units[rifle]),0.9),"Body armour reduces incoming infantry fire")
	f.credit_research_damage(f._enemies[enemy],99999,rifle)
	check(f.research.blue.combat_score == float(f._enemies[enemy].hp)*2,"Infantry score caps at remaining enemy HP and doubles")
	var score: float = f.research.blue.combat_score
	f.credit_research_damage(f._units[rifle],100,rifle)
	f.credit_research_damage(p.buildings[lab],100,enemy)
	check(f.research.blue.combat_score == score and f.research.red.combat_score == 0,"Friendly damage and structures give no score")
	f._strike_damage(f._enemies[enemy],10,rifle,true)
	check(f.research.blue.combat_score == score+10,"Infantry-operated drone strike scores 1x")
	score = f.research.blue.combat_score
	f.remove_equipment(rifle,"machine_gun")
	f.remove_equipment(rifle,"body_armour")
	f.research.blue.completed.grenades = true
	before = e.gold
	check(f.purchase_equipment(rifle,"grenades") == "" and e.gold == before-3*Forces.Combat.alive_members(f._units[rifle]),"Grenades bought per living soldier")
	f._step_infantry_equipment(30)
	check(f._units[rifle].grenades_ammo == Forces.Combat.alive_members(f._units[rifle]),"One grenade per soldier")
	p.research = f.research.blue
	check(p.kit_queue_error("jammer",barracks,e.gold) == "Research Specialist Weapons","Jammer squad recruitment needs Specialist Weapons")
	check(p.kit_training_error("jammer",rifle,f,e.gold) == "Research Specialist Weapons","Jammer field fit needs Specialist Weapons")
	f.research.blue.completed.specialist = true
	check(p.kit_queue_error("jammer",barracks,e.gold) == "","Specialist Weapons unlocks Jammer squad recruitment")
	f.research.blue.completed.erase("specialist")
	check(p.queue_error(barracks,"sniper_team",e.gold) == "Research Sniper Teams","Standalone Sniper Team recruitment is research gated")
	f.research.blue.completed.sniper = true
	check(p.queue(barracks,"sniper_team",e),"Unlocked Barracks recruits a standalone Sniper Team")
	var recruits: Array = p.step(30,null,e)
	check(recruits.size() == 1 and recruits[0].product == "sniper_team","Sniper Team finishes its 30-second recruitment queue")
	var red_p := Production.new()
	red_p.side = "red"
	red_p.id_prefix = "RED_"
	red_p.add_building("research_facility",Vector2(740,310),true)
	red_p.add_building("barracks",Vector2(750,310),true)
	for building: Dictionary in red_p.buildings.values(): f.add_enemy_structure(building)
	check(f.select_research("red","machine_gun") == "","Opposing faction can select research at its own facility")
	f.step(60)
	check(f.research.red.has("machine_gun"),"Enemy structures advance the opposing faction's research")
	f.controlled_side = "red"
	f.red_drone_economy = Economy.new()
	f.red_drone_economy.gold = 500
	check(f.purchase_equipment(enemy,"machine_gun") == "","Red infantry buys its own squad equipment")
	f._step_infantry_equipment(30)
	check("machine_gun" in f.equipment_items(f._enemies[enemy]),"Both factions complete equipment training")

func research_effects() -> void:
	var f := Forces.new()
	f.theatre = true
	var p := Production.new()
	p.add_building("barracks",Vector2(300,300),true)
	f.set_world_buildings(p.buildings)
	var e := Economy.new()
	e.gold = 5000
	e.stockpiles["advanced_munitions"] = 5
	e.stockpiles["uas_small_isr"] = 5
	f.drone_economy = e
	var id := f.add_product("infantry",Vector2(300,310))
	var foe := f.add_enemy_product("infantry",Vector2(305,310))
	var u: Dictionary = f._units[id]
	var target: Dictionary = f._enemies[foe]
	f.research.blue.completed.cqb = true
	check(is_equal_approx(f.infantry_damage_multiplier(u,target),1.25),"CQB applies inside quarter range")
	target.position = Vector2(700,310)
	check(f.infantry_damage_multiplier(u,target) == 1.0,"CQB leaves distant fire alone")
	f.research.blue.completed.sniper = true
	var reach: float = f.direct_reach(u)
	var workers: float = e.working_age
	check(f.purchase_equipment(id,"sniper") == "" and e.working_age == workers-3,"Sniper team recruitment takes three personnel")
	f._step_infantry_equipment(30)
	var sniper_id: String = u.get("sniper_team","")
	check(sniper_id != "" and f._units.has(sniper_id),"Recruitment creates a separately selectable attached Sniper Team")
	var sniper: Dictionary = f._units[sniper_id]
	check(sniper.members == 3 and sniper.max_hp == 75,"Sniper Team has three members and its own health")
	check(f.direct_reach(sniper) == reach*2 and f.direct_reach(u) == reach and f.sniper_detection(sniper) == 0.25,"Only the Sniper Team gains doubled range and concealment")
	sniper.destination = sniper.position+Vector2(10,0)
	check(f.sniper_detection(sniper) == 0.5,"Moving Sniper Team halves detection distance")
	sniper.destination = null
	sniper.sniper_fired = 0
	f.combat_clock = 4.99
	check(f.sniper_detection(sniper) == 1.0,"Firing reveals Sniper Team for five seconds")
	f.combat_clock = 5
	check(f.sniper_detection(sniper) == 0.25,"Sniper camouflage returns after five seconds")
	u.destination = u.position+Vector2(30,0)
	u.position += Vector2(15,0)
	f._step_sniper_teams()
	check(sniper.destination != null,"Attached team follows a moving infantry squad")
	u.destination = null
	u.position -= Vector2(15,0)
	f.remove_equipment(id,"sniper")
	check(f._units.has(sniper_id) and not sniper.has("sniper_host") and "sniper" not in f.equipment_items(u),"Detaching preserves the team and frees the squad slot")
	check(f.attach_sniper(sniper_id,id) == "","An existing team reattaches without another purchase")
	f.submit_move(sniper_id,sniper.position+Vector2(5,0))
	check(not sniper.has("sniper_host") and not u.has("sniper_team"),"Independent Sniper Team move order detaches it")
	f.research.blue.completed.specialist = true
	check(f.purchase_equipment(id,"javelin") == "","Specialist unlocks Javelin")
	f._step_infantry_equipment(30)
	check(u.javelin and u.javelin_ammo == 1,"One Javelin launcher and round per squad")
	u.javelin_ammo = 0
	check(f.ground_secondary(u,target.position).is_empty(),"Empty Javelin cannot fire")
	check(f.resupply_equipment(id) == "" and u.javelin_ammo == 1 and e.stockpiles.advanced_munitions == 4,"Depot resupply consumes munitions")
	f.remove_equipment(id,"javelin")
	f.research.blue.completed.grenades = true
	f.purchase_equipment(id,"grenades")
	f._step_infantry_equipment(30)
	target.position = u.position+Vector2(1,0)
	u.hp = 10000 # This blast also hits nearby friendly infantry.
	u.max_hp = 10000
	var hp: float = target.hp
	var ammo: int = u.grenades_ammo
	f._fire(u,target,"blue",0,reach)
	check(target.hp == hp-50 and u.grenades_ammo == ammo-1,"Grenade removes 50 HP inside five metres and consumes a grenade")
	f._enemies.clear()
	var helo := f.add_product("chinook",Vector2(400,300))
	var drone_squad := f.add_product("drone_infantry",Vector2(400,300))
	var carrier: Dictionary = f._units[helo]
	carrier.landed = true
	f._board(drone_squad,helo)
	carrier.landed = false
	check(f.launch_carried_drone(helo,"isr") == "","Airborne drone operations requires research")
	f.research.blue.completed.airborne_drones = true
	var drone := f.launch_carried_drone(helo,"isr")
	check(drone != "" and not f.drone_operator(drone_squad,f._units).is_empty(),"Hovering carrier launches passenger ISR after research")
	if drone != "":
		f._step_drones(0.1)
		check(f._units.has(drone),"Carried operator keeps drone airborne")
		f.recall_drone(drone)
		f._step_drones(0.1)
		check(not f._units.has(drone) and carrier.cargo[0].drones.is_empty(),"Passenger recovers drone at carrier")
	f.research.blue.completed.raider = true
	check(f.unload(helo) == "","Raider helicopter assault unloads from hover on open ground")
	var woods := Vector2.INF
	for y in range(180,401,10):
		for x in range(350,751,10):
			var at := Vector2(x,y)
			if f._terrain(at) == "Woods":
				woods = at
				break
		if woods.is_finite(): break
	check(woods.is_finite(),"Woodland test point exists")
	carrier.landed = true
	f._board(drone_squad,helo)
	carrier.landed = false
	carrier.position = woods
	check(f.unload(helo) != "","Raider alone cannot fast-rope into woodland")
	f.research.blue.completed.fast_rope = true
	check(f.unload(helo) == "","Fast-Rope permits woodland hovering insertion")
	u.position = woods
	u.destination = woods+Vector2(5,0)
	u.route = PackedVector2Array([u.destination])
	f.research.blue.completed.erase("raider")
	f._advance(u,0.01)
	var normal: float = u.position.distance_to(woods)
	u.position = woods
	u.route = PackedVector2Array([u.destination])
	f.research.blue.completed.raider = true
	f._advance(u,0.01)
	check(is_equal_approx(u.position.distance_to(woods),normal*1.25),"Raider increases woodland infantry movement by 25 percent")

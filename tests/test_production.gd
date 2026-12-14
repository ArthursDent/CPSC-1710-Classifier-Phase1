extends SceneTree

# Production buildings and queues: rules from the design sheet, then the Build
# menu, ghost placement, construction, queue panel and deployment through the
# world's real controls.
const Data = preload("res://campaign/production_data.gd")
const Production = preload("res://campaign/production.gd")
const Economy = preload("res://campaign/economy.gd")
const Forces = preload("res://campaign/forces.gd")
const Hauling = preload("res://campaign/hauling.gd")
const Rail = preload("res://campaign/rail.gd")
const World = preload("res://shared/world.gd")
var failures := 0
var game

func check(ok: bool, message: String) -> void:
	if not ok:
		failures += 1
		printerr(message)

func _initialize() -> void:
	call_deferred("_run")

# The skip-th valid Barracks site, nearest the outpost centre first.
func open_spot(production: Production, skip := 0) -> Vector2:
	var spots: Array[Vector2] = []
	for dy in range(-120,121,20):
		for dx in range(-160,161,20):
			var at := Production.OUTPOST+Vector2(dx,dy)
			if production.placement_error("barracks",at) == "":
				spots.append(at)
	spots.sort_custom(func(a: Vector2, b: Vector2): return a.distance_to(Production.OUTPOST) < b.distance_to(Production.OUTPOST))
	return spots[skip] if skip < spots.size() else Vector2.INF

func _rules() -> void:
	# Sheet values for buildings and units.
	var rows := {"barracks":[100.0,30.0,600.0],"vehicle_factory":[400.0,60.0,1000.0],"uav_factory":[250.0,30.0,500.0],"gold_mine":[250.0,60.0,600.0],"embassy":[250.0,30.0,600.0],"construction_center":[500.0,60.0,2000.0]}
	for kind in rows:
		var spec: Dictionary = Data.BUILDINGS[kind]
		check(spec.cost == rows[kind][0] and spec.seconds == rows[kind][1] and spec.health == rows[kind][2],"%s matches the design sheet" % kind)
	var units := {"technical":[100.0,30.0,4,200.0],"anti_armor":[150.0,40.0,4,200.0],"infantry":[50.0,20.0,12,300.0],"drone_infantry":[75.0,40.0,4,160.0],"engineer":[50.0,20.0,6,200.0]}
	for product in units:
		var spec: Dictionary = Data.PRODUCTS[product]
		check(spec.cost == units[product][0] and spec.seconds == units[product][1] and spec.members == units[product][2] and spec.health == units[product][3],"%s matches the design sheet" % product)
	check(Data.BUILDINGS.barracks.products == ["infantry","engineer","drone_infantry","mortar_60","mortar_81","mortar_120","commander","sniper_team"] and Data.BUILDINGS.vehicle_factory.products == ["technical","anti_armor","engineer_technical","bmp2","apc","bradley","abrams","ew_vehicle","mobile_radar","breacher","s300"] and Data.BUILDINGS.artillery_factory.products == ["artillery_105","artillery_155"],"Each building lists its sheet products")
	check(not Data.BUILDINGS.has("mining_facility") and Data.BUILDINGS.gold_mine.inputs == ["Gold"] and Data.BUILDINGS.gold_mine.products == ["miner"] and Data.PRODUCTS.miner.building == "gold_mine" and Data.PRODUCTS.miner.cost == 100.0 and Data.PRODUCTS.miner.health == 300.0 and Data.PRODUCTS.bulldozer.cost == 150.0 and Data.PRODUCTS.bulldozer.health == 500.0 and Data.PRODUCTS.bulldozer.requires.is_empty(),"Bulldozer and Miner Vehicle match the sheet")
	# Placement rules.
	var economy := Economy.new()
	economy.population = 1000.0 # Population limits are covered by test_population.
	var p := Production.new()
	check(p.requirement_error("embassy") == "Needs Gold Mine","Embassy needs an operational Gold Mine")
	p.add_building("gold_mine",Production.OUTPOST+Vector2(20,0),true)
	check(p.requirement_error("embassy") == "","Operational Gold Mine unlocks the Embassy")
	var spot := open_spot(p)
	check(spot.is_finite(),"Open ground exists near the outpost")
	check(p.placement_error("barracks",Vector2(184,260)) == "Needs open ground","Roads are refused")
	check(p.placement_error("barracks",Vector2(300,440)) == "Needs open ground","Rivers are refused")
	check(p.placement_error("barracks",Vector2(820,260)) == "Too far from the outpost","Far ground is refused")
	check(p.placement_error("barracks",Vector2(-50,-900)) == "Outside the theatre","Outside the theatre is refused")
	# Construction: gold charged once, nothing queued until it is built.
	check(economy.gold == 300.0,"Opening gold")
	var id := p.place("barracks",spot,economy)
	check(id != "" and economy.gold == 200.0,"Placing a Barracks charges 100g")
	check(p.placement_error("barracks",spot+Vector2(5,0)) == "Too close to another building","Buildings keep their distance")
	check(p.queue_error(id,"infantry",economy.gold) == "Under construction","Site cannot produce yet")
	check(p.place("vehicle_factory",open_spot(p),economy) == "" and economy.gold == 200.0,"Unaffordable building is refused without charge")
	p.step(29.9)
	check(not p.operational(id) and absf(p.progress(id)-29.9/30.0) < 0.0001,"Construction takes 30 s")
	p.step(0.1)
	check(p.operational(id),"Barracks operational after 30 s")
	# Queue: gold at queue time, sequential 20 s jobs, refund on cancel.
	economy.gold = 100.0 # Exactly two squads, so the third order is unaffordable.
	check(p.queue(id,"infantry",economy) and economy.gold == 50.0,"Queueing infantry charges 50g")
	check(p.queue(id,"engineer",economy) and economy.gold == 0.0,"Second order queues behind the first")
	check(p.queue_error(id,"infantry",economy.gold) == "Needs 50g","No gold, no order")
	check(p.queue_error(id,"drone_infantry",500.0) == "Needs UAV Factory","Drone Infantry needs a UAV Factory")
	check(p.queue_error(id,"fpv_drone",500.0) == "Wrong building","UAVs are generated into stock instead of ordered as unit queues")
	p.add_building("uav_factory",Production.OUTPOST+Vector2(60,0),true)
	check(p.queue_error(id,"technical",500.0) == "Wrong building","A Barracks cannot make technicals")
	var done := p.step(19.9)
	check(done.is_empty(),"Nothing before 20 s")
	done = p.step(0.1)
	check(done.size() == 1 and done[0].product == "infantry" and done[0].building == id,"Infantry finishes at exactly 20 s")
	check(p.buildings[id].queue.size() == 1 and absf(p.buildings[id].queue[0].remaining-20.0) < 0.0001,"The next job starts only now")
	check(p.cancel(id,0,economy) and economy.gold == 50.0 and p.buildings[id].queue.is_empty(),"Cancel refunds the order")
	check(not p.cancel(id,0,economy),"Nothing left to cancel")
	# A price change after ordering (an F6 workbook reload) refunds what was paid, not today's price.
	economy.gold = 50.0
	var price: float = Data.PRODUCTS.infantry.cost
	check(p.queue(id,"infantry",economy),"Ordered at the old price")
	Data.PRODUCTS.infantry.cost = price+30.0
	check(p.cancel(id,0,economy) and economy.gold == 50.0,"Cancel refunds the price paid: %.0f" % economy.gold)
	Data.PRODUCTS.infantry.cost = price
	economy.gold = 100.0
	var site := p.place("barracks",open_spot(p),economy)
	var building_price: float = Data.BUILDINGS.barracks.cost
	Data.BUILDINGS.barracks.cost = building_price+40.0
	check(site != "" and p.cancel_site(site,economy) and economy.gold == 100.0,"Cancelling a site refunds the price paid: %.0f" % economy.gold)
	Data.BUILDINGS.barracks.cost = building_price
	# Large steps finish several jobs in order; the queue holds five.
	economy.gold = 1000.0
	for i in 5:
		check(p.queue(id,"infantry",economy),"Order %d accepted" % (i+1))
	check(p.queue_error(id,"infantry",economy.gold) == "Queue full" and not p.queue(id,"infantry",economy),"Queue is limited to five")
	done = p.step(65.0)
	check(done.size() == 3 and done.all(func(d): return d.product == "infantry"),"65 s finishes three 20 s jobs")
	check(absf(p.buildings[id].queue[0].remaining-15.0) < 0.0001,"Leftover time carries into the fourth job")
	# A finished unit with no room to deploy is refunded like a cancel: its gold and its crew.
	var gold_before: float = economy.gold
	var crew_before: float = economy.working_age
	p.refund(id,done[0],economy)
	check(done[0].personnel == 12 and economy.gold == gold_before+50.0 and economy.working_age == crew_before+12.0,"Undeployable unit refunds 50g and 12 crew: %.0f g, %.0f crew" % [economy.gold-gold_before,economy.working_age-crew_before])
	# Requirement is met by an operational UAV Factory.
	check(p.queue_error(id,"drone_infantry",500.0) == "","UAV Factory unlocks Drone Infantry")
	# Forces: produced units carry the sheet's formation size, health and abilities.
	var f := Forces.new()
	f.theatre = true
	var at := Vector2(200,250)
	var rifle: Dictionary = {}
	var checks := {"infantry":[300.0,12,false,false],"engineer":[200.0,6,true,false],"drone_infantry":[160.0,4,false,true],"technical":[200.0,4,false,false],"anti_armor":[200.0,4,false,false]}
	var offset := 0
	for product in checks:
		var uid := f.add_product(product,at+Vector2(offset*40,0))
		offset += 1
		var unit: Dictionary = f._units[uid]
		check(unit.hp == checks[product][0] and unit.max_hp == checks[product][0] and unit.members == checks[product][1] and unit.engineer == checks[product][2] and unit.has_drone == checks[product][3],"%s spawns with sheet health, members and abilities" % product)
		var sheet: Dictionary = Data.PRODUCTS[product].sheet
		if product == "drone_infantry":
			# The squad is unarmed and sees like rifle infantry; its range and reach belong to its drones.
			check(unit.unarmed and is_equal_approx(unit.sight,Data.PRODUCTS.infantry.sheet.observation/4.0*f.range_scale()),"Drone Infantry sees like infantry and carries no weapon")
			continue
		var scale: float = 1.0 if product.begins_with("artillery") else f.range_scale()*0.6 # Approved ground-weapon reduction; sight remains unchanged.
		check(is_equal_approx(unit.fire_range,sheet.range/4.0*scale) and is_equal_approx(unit.sight,sheet.observation/4.0*f.range_scale()),"%s uses sheet range %d and observation %d, scaled by %.2f" % [product,sheet.range,sheet.observation,f.range_scale()])
	check(f.add_product("fpv_drone",at) == "" and f.add_product("nonsense",at) == "","Pending and unknown products do not spawn")
	check(f._units.values().filter(func(u): return u.get("anti_armor",false)).size() == 1,"Anti-Armor Technical is flagged")
	_ammo_facility_and_cache_rules()
	_outpost_construction_rules()

func _outpost_construction_rules() -> void:
	var p := Production.new()
	p.outpost = true
	check(p.requirement_error("barracks").contains("Construction Center"),"Outpost Barracks require a local Construction Center")
	check(p.requirement_error("construction_center") == "" and p.requirement_error("logistics_center") == ""
		and p.requirement_error("ammo_cache") == "" and p.requirement_error("antiair_battery") == "",
		"Outposts can build their first Construction Center, Logistics Center and defensive buildings")
	p.research = preload("res://campaign/research.gd").new()
	p.research.completed.airstrip = true
	check(p.requirement_error("airstrip") == "","Airstrip unlock needs research but no outpost Construction Center")
	var center := p.add_building("construction_center",Production.OUTPOST,false)
	check(p.requirement_error("barracks") != "" and p.requirement_error("construction_center") != "",
		"An unfinished local center blocks expansion and duplicate center placement")
	p.buildings[center].build_remaining = 0.0
	check(p.requirement_error("barracks") == "","Completing the center opens construction at its own outpost")
	p.buildings[center].hp = 0.0
	check(p.requirement_error("barracks") != "" and p.requirement_error("construction_center") == "",
		"A destroyed center can be replaced and general construction is gated again")

func _ammo_facility_and_cache_rules() -> void:
	check(Data.BUILDINGS.basic_munitions_facility.cost == 150.0 and Data.BUILDINGS.basic_munitions_facility.seconds == 30.0
		and Data.BUILDINGS.basic_munitions_facility.health == 600.0 and Data.BUILDINGS.basic_munitions_facility.inputs == ["Gold","Personnel"],
		"Basic Munitions Facility spec matches agreed interface")
	check(Data.BUILDINGS.ammo_cache.cost == 25.0 and Data.BUILDINGS.ammo_cache.unstaffed and Production.is_unstaffed("ammo_cache"),
		"Ammo Cache spec is 25g and unstaffed")
	var economy := Economy.new()
	economy.gold = 1000.0
	economy.working_age = 20.0
	var p := Production.new()
	var fac_id := p.add_building("basic_munitions_facility",Production.OUTPOST+Vector2(20,20),false)
	check(p.ammo_allocation(fac_id) == {"ammo_bullets":50,"ammo_shells":25,"ammo_rockets":25},
		"Basic Munitions Facility initializes with 50/25/25 sliders")
	check(p.ammo_rates(fac_id) == {"ammo_bullets":0.0,"ammo_shells":0.0,"ammo_rockets":0.0},
		"Under-construction Basic Munitions Facility reports zero rates")
	p.step(30.0,null,economy)
	check(p.operational(fac_id),"Basic Munitions Facility finishes construction in 30s")
	var rates := p.ammo_rates(fac_id)
	check(is_equal_approx(rates.ammo_bullets,1800.0) and is_equal_approx(rates.ammo_shells,30.0) and is_equal_approx(rates.ammo_rockets,60.0),
		"50/25/25 rates yield 1800 bullets, 30 shells, 60 rockets per min")
	check(p.set_ammo_allocation(fac_id,{"ammo_bullets":50,"ammo_shells":25,"ammo_rockets":20}) != "","Allocation not summing to 100 rejected")
	check(p.set_ammo_allocation(fac_id,{"ammo_bullets":-1,"ammo_shells":51,"ammo_rockets":50}) != "","Negative allocation rejected")
	check(p.set_ammo_slider(fac_id,"ammo_shells",50) == "","Slider adjustment succeeds")
	var after_slider := p.ammo_allocation(fac_id)
	check(after_slider.ammo_shells == 50 and after_slider.ammo_bullets == 33 and after_slider.ammo_rockets == 17
		and after_slider.ammo_bullets+after_slider.ammo_shells+after_slider.ammo_rockets == 100,
		"Slider redistributes remaining share proportionally and sums to 100: %s" % after_slider)
	check(p.set_ammo_slider(fac_id,"ammo_bullets",100) == "" and p.ammo_allocation(fac_id) == {"ammo_bullets":100,"ammo_shells":0,"ammo_rockets":0},
		"Slider allows 100% allocation")
	check(p.set_ammo_slider(fac_id,"ammo_bullets",61) == "" and p.ammo_allocation(fac_id) == {"ammo_bullets":61,"ammo_shells":19,"ammo_rockets":20},
		"Slider splits evenly when both other shares are zero and preserves sum 100")
	check(p.set_ammo_allocation(fac_id,{"ammo_bullets":50,"ammo_shells":25,"ammo_rockets":25}) == "","Restore 50/25/25 allocation")
	p.step(10.0,null,economy)
	check(economy.stockpiles.ammo_bullets == 300 and economy.stockpiles.ammo_shells == 5 and economy.stockpiles.ammo_rockets == 10,
		"Direct mode produces 300 bullets, 5 shells, 10 rockets in 10s")
	# Hauled mode writes to building held up to ammo_held_cap and pauses at cap.
	var hp := Production.new()
	hp.hauled = true
	var h_econ := Economy.new()
	var h_fac := hp.add_building("basic_munitions_facility",Production.OUTPOST+Vector2(20,20),true)
	hp.step(10.0,null,h_econ)
	check(Hauling.held(hp.buildings[h_fac],"ammo_bullets") == 300 and Hauling.held(hp.buildings[h_fac],"ammo_shells") == 5
		and Hauling.held(hp.buildings[h_fac],"ammo_rockets") == 10 and h_econ.stockpiles.ammo_bullets == 0,
		"Hauled Basic Munitions Facility outputs to held instead of site stockpile")
	check(Hauling.collectable(hp.buildings[h_fac]) == {"ammo_bullets":300,"ammo_shells":5,"ammo_rockets":10},
		"Hauling.collectable reports held basic ammo")
	hp.buildings[h_fac]["held"]["ammo_shells"] = Hauling.ammo_held_cap("ammo_shells")
	hp.step(120.0,null,h_econ)
	check(Hauling.held(hp.buildings[h_fac],"ammo_shells") == Hauling.ammo_held_cap("ammo_shells"),
		"Hauled Basic Munitions Facility stops producing a full ammo type at ammo_held_cap")
	# Store caps and hauling materials.
	check(Hauling.target_cap("steel") == Hauling.store_cap() and Hauling.target_cap("ammo_bullets") == 3600
		and Hauling.target_cap("ammo_shells") == 150 and Hauling.target_cap("ammo_rockets") == 600,
		"Hauling.target_cap uses ammo_store_cap for basic ammo and store_cap for regular goods")
	check(is_equal_approx(Rail.boxcar_capacity("ammo_bullets"),500.0) and is_equal_approx(Rail.boxcar_capacity("ammo_shells"),20.0)
		and is_equal_approx(Rail.boxcar_capacity("ammo_rockets"),20.0),"Rail boxcar capacities for basic ammo are 500/20/20")
	var barracks_mats := Hauling.materials("barracks")
	check("advanced_munitions" in barracks_mats and "ammo_bullets" in barracks_mats and "ammo_shells" in barracks_mats,
		"Barracks materials include advanced munitions, bullets, and shells")
	var vf_mats := Hauling.materials("vehicle_factory")
	check("steel" in vf_mats and "ammo_bullets" in vf_mats and "ammo_rockets" in vf_mats,
		"Vehicle Factory materials include steel, bullets, and rockets")
	check("ammo_shells" in Hauling.materials("artillery_factory")
		and "ammo_bullets" in Hauling.materials("helo_factory") and "ammo_rockets" in Hauling.materials("helo_factory")
		and "ammo_bullets" in Hauling.materials("air_factory") and "ammo_bullets" in Hauling.materials("airstrip"),
		"Artillery, Helo, Air Factory, and Airstrip materials include expected basic ammo")
	# Unstaffed Ammo Cache: 0 workers required/charged, builds at speed 1.0 even with 0 workers.
	var cache_econ := Economy.new()
	cache_econ.gold = 200.0
	cache_econ.working_age = 0.0
	var cp := Production.new()
	var cache_spot := open_spot(cp)
	check(cp.placement_error("ammo_cache",cache_spot,null,0.0) == "","Ammo Cache can be placed with 0 working-age workers")
	var cache_id := cp.place("ammo_cache",cache_spot,cache_econ)
	check(cache_id != "" and is_equal_approx(cache_econ.gold,175.0) and is_equal_approx(cache_econ.working_age,0.0),
		"Placing Ammo Cache charges 25g and 0 workers")
	check(cp.buildings[cache_id].workers == 0 and Production.staff_speed(cp.buildings[cache_id]) == 1.0
		and cp.staffed_workers() == 0,"Ammo Cache stays at 0 workers with 1.0 staff_speed")
	cp.step(30.0)
	check(cp.operational(cache_id),"Ammo Cache completes construction in 30s with 0 workers")
	var cache_short := Hauling.shortfall(cp.buildings[cache_id])
	check(cache_short.ammo_bullets == [3600,3600] and cache_short.ammo_shells == [150,150] and cache_short.ammo_rockets == [600,600],
		"Ammo Cache shortfall targets full ammo_store_cap for all three ammo types")
	cache_econ.working_age = 5.0
	check(cp.refill_workers(cache_econ) == 0 and is_equal_approx(cache_econ.working_age,5.0),
		"refill_workers skips unstaffed Ammo Cache")
	check(cp.drain_workers(3) == 0,"drain_workers skips unstaffed Ammo Cache")

func mouse(at: Vector2, button: MouseButton, ctrl := false) -> void:
	for pressed in [true,false]:
		var event := InputEventMouseButton.new()
		event.position = at
		event.button_index = button
		event.pressed = pressed
		event.ctrl_pressed = ctrl
		root.push_input(event,true)

# True when a visible HUD control that takes clicks (minimap, bar, buttons) covers `screen`.
func on_hud(screen: Vector2) -> bool:
	for node in game.hud.find_children("*","Control",true,false):
		var control := node as Control
		if control.is_visible_in_tree() and control.mouse_filter == Control.MOUSE_FILTER_STOP and control.get_global_rect().has_point(screen):
			return true
	return false

func press(button: Button) -> void:
	await process_frame # Let a freshly built panel lay out before clicking it.
	await process_frame
	mouse(button.get_global_rect().get_center(),MOUSE_BUTTON_LEFT)

func exposed_build_spot(production: Production) -> Vector2:
	for skip in 64:
		var at := open_spot(production,skip)
		if not at.is_finite(): break
		var screen: Vector2 = game.screen_position(at)
		if root.get_visible_rect().has_point(screen) and not on_hud(screen): return at
	return Vector2.INF

func step(seconds: float) -> void:
	for i in roundi(seconds*60):
		game._physics_process(1.0/60)

func snap(file: String) -> void:
	if not "render" in OS.get_cmdline_user_args():
		return
	game.set_fog(false)
	for i in 8:
		await process_frame
	await RenderingServer.frame_post_draw
	check(root.get_texture().get_image().save_png("res://planning/media/"+file) == OK,"Rendered %s" % file)

func look_at_outpost(altitude: float) -> void:
	game.focus = World.to_metres(Production.OUTPOST+Vector2(0,10))
	game.altitude = altitude
	game._update_camera()

func _world() -> void:
	game = load(ProjectSettings.get_setting("application/run/main_scene")).instantiate()
	root.add_child(game)
	game.forces.research.blue.completed.specialist = true # Production/rearm fixture starts after its research unlock.
	current_scene = game
	game.set_physics_process(false)
	await process_frame
	var view = game.production_view
	var production: Production = view.production
	check(game.get("production_menu") == null,"The old Produce menu is gone")
	check(production.buildings.size() == 1 and production.has_operational("construction_center"),"Outpost starts with only a Construction Center")
	check(view.nodes.size() == 1 and view.nodes.values().all(func(n): return n.body.visible or n.model != null),"Starting buildings are drawn")
	var starters: Array = game.forces._units.values()
	check(starters.size() == 2 and starters.any(func(u): return u.get("kind") == "rifle") and starters.any(func(u): return u.get("builder",false)),"The start force is one Infantry squad and one Bulldozer (no technical)")
	# The rest of this suite starts from the old outpost: a Barracks and a Vehicle Factory too.
	for spec: Array in [["barracks",Vector2(202,315)],["vehicle_factory",Vector2(222,315)]]:
		production.add_building(spec[0],spec[1],true)
	view.sync(0.0)
	check(game.get("build_menu") == null and view.get("build_menu") == null and not view.panel.visible,"No top Build menu; the command bar is hidden with nothing selected")
	# Ghost placement through the viewport. Invalid ground refuses without charge.
	look_at_outpost(260.0)
	check(game.economy.gold == 500.0 and game.forces._units.values().filter(func(u): return u.get("builder",false)).size() == 1,"The game starts with 500g and one Bulldozer")
	# The rest of this suite starts from the old position: no Bulldozer, 300g.
	for uid in game.forces._units.keys():
		if game.forces._units[uid].get("builder",false):
			game.forces._units.erase(uid)
	game._sync_units(0.0)
	game.economy.gold = 300.0
	var gold: float = game.economy.gold
	view.choose_building("barracks")
	check(view.placing == "" and game.notice.contains("Bulldozer"),"Without a Bulldozer a building cannot be placed: %s" % game.notice)
	var spot := open_spot(production)
	var early_dozer: String = game.forces.add_product("bulldozer",spot+Vector2(0,12))
	check(early_dozer != "" and game.forces._units[early_dozer].builder,"A Bulldozer is available")
	# Clicking the Bulldozer opens the build bar along the bottom.
	game._sync_units(0.0)
	mouse(game.screen_position(game.forces._units[early_dozer].position),MOUSE_BUTTON_LEFT)
	await process_frame
	await process_frame
	check(game.selected_id == early_dozer and view.mode() == "dozer" and view.panel.visible,"Clicking a Bulldozer opens the build bar")
	var bar: Rect2 = view.panel.get_global_rect()
	check(bar.end.y <= root.get_visible_rect().size.y and bar.end.y >= root.get_visible_rect().size.y-10.0 and bar.size.y <= root.get_visible_rect().size.y*0.35 and bar.position.x <= 10.0 and bar.end.x <= root.get_visible_rect().size.x-game.MINIMAP_RESERVE+1.0,"Bar sits at the bottom left, on screen and clear of the minimap: %s" % bar)
	var cards: Dictionary = view.build_buttons
	check(cards.keys() == view.BUILD_ORDER and cards.values().all(func(c): return c.icon != null),"Build bar has a card with an icon for every building, including the Embassy")
	check(cards.embassy.disabled and cards.embassy.text.contains("Needs Gold Mine"),"The Embassy card is locked until a Gold Mine is operational")
	check(cards.barracks.text == "Barracks\n100g · 30s" and cards.uav_factory.text == "UAV Factory\n250g · 30s" and cards.gold_mine.text.begins_with("Gold Mine\n250g · 60s"),"Cards show names, costs and build times: %s" % [cards.values().map(func(c): return c.text.replace("\n"," / "))])
	check(not cards.barracks.disabled and cards.vehicle_factory.disabled and cards.vehicle_factory.text.contains("Needs 400g") and not cards.uav_factory.disabled,"With 300g the Vehicle Factory (400g) card is locked and the others are available")
	check(cards.gold_mine.text.begins_with("Gold Mine\n250g · 60s"),"The Gold Mine card shows its cost and build time: %s" % cards.gold_mine.text)
	await press(cards.barracks)
	check(view.placing == "barracks","Clicking the Barracks card starts placement")
	var road := Vector2(184,260)
	view.hover(game.screen_position(road))
	var body: Color = view.ghost_body.material_override.albedo_color
	check(view.ghost_body.mesh.size == Data.BUILDINGS.barracks.size and body.s < 0.1 and body.a < 0.8 and view.ghost_label.text == "Barracks · 100g · 20 workers","The Bulldozer carries a greyed-out Barracks of the real size")
	check(view.ghost.visible and view.ghost_footprint.material_override.albedo_color.r > 0.9 and view.ghost.position.distance_to(game.ground(road)) < 0.5,"Ghost follows the cursor; its footprint is red over a road")
	mouse(game.screen_position(road),MOUSE_BUTTON_LEFT)
	check(view.placing == "barracks" and production.buildings.size() == 3 and game.economy.gold == gold,"Clicking a road places nothing and charges nothing")
	check(game.notice == "Needs open ground","Player is told why: %s" % game.notice)
	view.hover(game.screen_position(spot))
	check(view.ghost.visible and view.ghost_footprint.material_override.albedo_color.g > 0.8 and view.ghost_body.material_override.albedo_color == body,"Footprint turns green over open ground; the building stays grey")
	await snap("world-placement.png")
	mouse(game.screen_position(spot),MOUSE_BUTTON_RIGHT)
	check(view.placing == "" and not view.ghost.visible and production.buildings.size() == 3,"Right-click cancels placement")
	view.choose_building("barracks")
	var escape := InputEventKey.new()
	escape.keycode = KEY_ESCAPE
	escape.pressed = true
	game._unhandled_input(escape)
	check(view.placing == "","Escape cancels placement")
	view.choose_building("barracks")
	mouse(game.screen_position(spot),MOUSE_BUTTON_LEFT)
	var new_id := ""
	for id: String in production.buildings:
		if production.buildings[id].position.distance_to(spot) < 1.0:
			new_id = id
	check(new_id != "" and absf(game.economy.gold-(gold-100.0)) < 0.001,"Clicking open ground places a Barracks and charges 100g once")
	check(view.placing == "" and view.selected == new_id and view.panel.visible,"Site is selected and its panel opens")
	check(not production.operational(new_id) and view.panel_box.find_child("Produce_infantry",true,false) == null,"Site offers no orders until built")
	check(view.title.text.contains("Barracks") and view.detail.text.contains("Under construction"),"Panel shows construction: %s" % view.detail.text.replace("\n"," · "))
	view.sync(0.0)
	check(view.nodes[new_id].future and view.nodes[new_id].body.material_override.albedo_color.a < 0.5,"Until the Bulldozer starts it, the site is a translucent future-building ghost")
	# The assigned Bulldozer must arrive and stop before it works.
	for i in 600:
		step(1.0/60)
		if production.buildings[new_id].get("attended",false):
			break
	view.sync(0.0)
	check(not view.nodes[new_id].future and view.nodes[new_id].body.scale.y < 0.2,"Once started, the site rises from low: %.2f" % view.nodes[new_id].body.scale.y)
	step(14.5)
	check(view.nodes[new_id].body.scale.y > 0.4 and view.nodes[new_id].body.scale.y < 0.7,"Site grows during construction: %.2f" % view.nodes[new_id].body.scale.y)
	step(15.5)
	check(production.operational(new_id) and view.nodes[new_id].body.scale.y == 1.0,"Barracks completes after its 30 s")
	check(view.panel_box.find_child("Produce_infantry",true,false) != null,"Operational Barracks shows its products")
	# Build queue: Ctrl+left-click queues sites for the selected Bulldozer, paid on placement.
	game.economy.gold = 1000.0
	game.select_unit(early_dozer)
	view.selected = ""
	view.choose_building("uav_factory")
	var first := exposed_build_spot(production)
	mouse(game.screen_position(first),MOUSE_BUTTON_LEFT,true)
	check(view.placing == "uav_factory" and game.selected_id == early_dozer,"Ctrl+click keeps placing with the Bulldozer selected")
	await process_frame
	await process_frame
	var second := exposed_build_spot(production)
	check(second.is_finite(),"An exposed second construction site exists")
	if not second.is_finite(): return
	mouse(game.screen_position(second),MOUSE_BUTTON_LEFT,true)
	var queued: Array = game.forces._units[early_dozer].get("build_queue",[]).duplicate()
	check(queued.size() == 2 and absf(game.economy.gold-500.0) < 0.001,"Two UAV Factory sites queued and paid on placement: %s, %dg; first=%s second=%s mapped=%s hud=%s notice=%s" % [queued,game.economy.gold,first,second,game.screen_to_theatre(game.screen_position(second)),on_hud(game.screen_position(second)),game.notice])
	if queued.size() < 2: return
	mouse(game.screen_position(first),MOUSE_BUTTON_RIGHT)
	check(view.placing == "","Right-click ends queued placement")
	view.sync(0.0)
	check(view.nodes[queued[1]].future and view.nodes[queued[1]].label.text.contains("queued #2"),"The second site is a future-building ghost labelled #2: %s" % view.nodes[queued[1]].label.text)
	var second_site: String = queued[1]
	# A move order keeps the queue (user, 2026-11-14): the Bulldozer returns to its sites afterwards.
	var detour := Vector2.INF
	for k in 16:
		var candidate: Vector2 = game.forces._units[early_dozer].position+Vector2.from_angle(TAU*k/16.0)*45.0
		if World.passable(candidate,"technical") and not on_hud(game.screen_position(candidate)) and root.get_visible_rect().has_point(game.screen_position(candidate)):
			detour = candidate
			break
	mouse(game.screen_position(detour),MOUSE_BUTTON_RIGHT)
	check(game.forces._units[early_dozer].destination != null and game.forces._units[early_dozer].destination.distance_to(detour) < 2.0 and game.forces._units[early_dozer].build_queue.size() == 2,"A move order sends the Bulldozer away and keeps its build queue")
	for i in 120:
		step(1.0)
		if production.operational(second_site):
			break
	check(production.operational(queued[0]) and production.operational(second_site),"The Bulldozer builds both sites in order")
	# Cancelling a site refunds it.
	view.choose_building("barracks")
	await process_frame
	await process_frame
	mouse(game.screen_position(exposed_build_spot(production)),MOUSE_BUTTON_LEFT,true)
	var cancelled_site: String = game.forces._units[early_dozer].build_queue[0]
	view.cancel_placing()
	view.select(cancelled_site)
	var refund_from: float = game.economy.gold
	view.refresh()
	check(view.drone_buttons.has("cancel_site"),"A construction site offers a Cancel site card")
	view.drone_buttons.cancel_site.pressed.emit()
	check(not production.buildings.has(cancelled_site) and absf(game.economy.gold-refund_from-100.0) < 0.001,"Cancelling a site refunds its cost")
	step(0.1)
	check(game.forces._units[early_dozer].build_queue.is_empty(),"The cancelled site leaves the Bulldozer's queue")
	for built: String in queued: # Later checks expect no UAV Factory.
		production.buildings.erase(built)
	view.sync(0.0)
	# Repair: a damaged building near a Bulldozer regains HP and costs gold in proportion.
	var damaged: Dictionary = production.buildings[new_id] # The Barracks built above (100g, 30 s, 600 HP).
	game.forces.submit_move(early_dozer,game.forces._units[early_dozer].position) # Stop, then park it away from the Barracks.
	var park := Vector2.INF
	for k in 16:
		var candidate: Vector2 = damaged.position+Vector2.from_angle(TAU*k/16.0)*Production.BUILD_REACH*3.0
		if World.passable(candidate,"technical") and not World.route(candidate,damaged.position+Vector2(0,15),"technical",game.forces.field).is_empty():
			park = candidate
			break
	check(park.is_finite(),"A parking spot with a route back to the Barracks exists")
	game.forces._units[early_dozer].position = park
	damaged.hp = damaged.max_hp-300.0
	view.select(new_id)
	view.refresh()
	check(view.repair_button.visible and not view.repair_button.disabled and view.repair_button.text == "Repair · 25g · 8s","The Repair button shows the cost and time for half the doubled HP missing: %s" % view.repair_button.text)
	step(3.0)
	check(damaged.hp == damaged.max_hp-300.0,"No repair without a Bulldozer nearby")
	view.repair_button.pressed.emit()
	for i in 60:
		step(1.0)
		if damaged.hp >= damaged.max_hp:
			break
	var dozer_now: Dictionary = game.forces._units[early_dozer]
	check(damaged.hp == damaged.max_hp,"The Bulldozer drives over and repairs the Barracks: HP %.0f, dozer at %.0f from it, destination %s, gold %.0f, notice %s" % [damaged.hp,dozer_now.position.distance_to(damaged.position),dozer_now.destination,game.economy.gold,game.notice])
	view.refresh()
	check(not view.repair_button.visible,"The Repair button hides once the building is whole")
	# Repair rules on their own (no income): cost in proportion, pauses without gold.
	var rules := Production.new()
	var shed: Dictionary = rules.buildings[rules.add_building("barracks",Production.OUTPOST,true)]
	shed.hp = shed.max_hp-300.0
	var purse := {"gold":1000.0}
	rules.step(4.0,[shed.position],purse)
	check(is_equal_approx(shed.hp,shed.max_hp-300.0+4.0*shed.max_hp/15.0) and is_equal_approx(purse.gold,1000.0-4.0*shed.max_hp/15.0*50.0/shed.max_hp),"Repair runs at max HP per half the build time and costs half the build cost per full repair: %.1f HP, %.2f g" % [shed.hp,purse.gold])
	rules.step(10.0,[shed.position],purse)
	check(shed.hp == shed.max_hp and is_equal_approx(purse.gold,975.0),"Half the doubled HP costs 25g to repair: %.2f g" % purse.gold)
	shed.hp = shed.max_hp-200.0
	purse.gold = 10.0
	rules.step(10.0,[shed.position],purse)
	check(is_equal_approx(shed.hp,shed.max_hp-80.0) and purse.gold <= 0.0001,"Repair stops when the gold runs out: %.1f HP left" % (shed.max_hp-shed.hp))
	rules.step(10.0,[shed.position+Vector2(Production.BUILD_REACH+1,0)],{"gold":1000.0})
	check(is_equal_approx(shed.hp,shed.max_hp-80.0),"No repair without a Bulldozer within reach")
	# Queue controls on the starting Barracks.
	var barracks: Dictionary = production.buildings.values().filter(func(b): return b.kind == "barracks")[0]
	look_at_outpost(180.0)
	mouse(game.screen_position(barracks.position),MOUSE_BUTTON_LEFT)
	check(view.selected == barracks.id and game.selected_id == "" and view.mode() == "building" and view.build_buttons.is_empty(),"Clicking a building selects it and swaps the bar to recruitment")
	game.economy.gold = 400.0
	game._refresh()
	view.refresh()
	var buttons: Dictionary = view.product_buttons
	check(buttons.keys() == ["infantry","engineer","drone_infantry","mortar_60","mortar_81","mortar_120","commander","sniper_team","infantry_javelin","infantry_sa7","infantry_jammer"],"Bar lists Barracks products, Sniper Team and the three kit options")
	check(buttons.infantry.text == "Infantry\n50g · 20s" and buttons.engineer.text == "Engineer Infantry\n50g · 20s","Cards show costs and times: %s" % buttons.infantry.text.replace("\n"," / "))
	check(buttons.infantry_javelin.text == "Infantry + Javelin\n100g · 50s","Basic training includes the Javelin's additional 50g and 30s")
	check(buttons.mortar_81.disabled and buttons.mortar_81.text.contains("Needs Barracks Level 2"),"81 mm mortar is locked at Barracks level one: %s" % buttons.mortar_81.text)
	check(buttons.mortar_120.disabled and buttons.mortar_120.text.contains("Needs Barracks Level 3"),"120 mm mortar is locked below Barracks level three: %s" % buttons.mortar_120.text)
	check(buttons.drone_infantry.disabled and buttons.drone_infantry.text.contains("Needs UAV Factory"),"Drone Infantry is locked without a UAV Factory: %s" % buttons.drone_infantry.text)
	var before: int = game.forces.snapshot_for("blue").size()
	await press(buttons.infantry)
	check(game.economy.gold == 350.0 and barracks.queue.size() == 1,"Clicking Infantry queues it for 50g")
	await press(view.product_buttons.engineer)
	await press(view.product_buttons.infantry)
	check(game.economy.gold == 250.0 and barracks.queue.map(func(i): return i.product) == ["infantry","engineer","infantry"],"Orders queue in sequence")
	var slots: Array[Button] = view.queue_slots
	check(slots.size() == 5 and slots.slice(0,3).all(func(s): return not s.disabled and s.icon != null) and slots[3].disabled and slots[3].icon == null,"Queue shows three filled slots and two empty ones")
	check(slots[0].icon.get_width() == 40 and slots[1].tooltip_text.begins_with("Engineer Infantry") and view.queue_labels[0].text == "20s","Queue slots show the unit icon, name and time: %s" % view.queue_labels[0].text)
	check(view.queue_title.text == "Queue (3/5)","Queue counter shown")
	check(view.product_buttons.infantry.icon != null,"Recruitment cards show unit icons")
	check(is_equal_approx(view.queue_bars[0].value,0.0) and view.queue_bars[0].modulate.a > 0.9 and view.queue_bars[1].modulate.a < 0.5,"Front queue slot shows a progress bar")
	view.sync(0.0)
	var bay: Node3D = view.nodes[barracks.id].bay
	check(bay.visible and bay.get_children().filter(func(c): return not c is MeshInstance3D).size() == 12,"Barracks bay shows the 12-soldier infantry squad in production")
	await snap("world-production.png")
	var keep_focus = game.focus
	var keep_altitude: float = game.altitude
	game.focus = World.to_metres(barracks.position+Vector2(0,5))
	game.altitude = 45.0
	game._update_camera()
	await snap("world-production-bay.png")
	game.focus = keep_focus
	game.altitude = keep_altitude
	game._update_camera()
	var cancel_button: Button = slots[1]
	await process_frame
	await process_frame
	check(Rect2(Vector2.ZERO,root.get_visible_rect().size).encloses(view.panel.get_global_rect()),"Queue panel stays inside the window: %s" % view.panel.get_global_rect())
	await press(cancel_button)
	check(game.economy.gold == 300.0 and barracks.queue.map(func(i): return i.product) == ["infantry","infantry"],"Cancel button removes the second order and refunds 50g")
	step(10.0)
	check(view.queue_labels[0].text == "10s","Queue timer counts down: %s" % view.queue_labels[0].text)
	check(absf(view.queue_bars[0].value-0.5) < 0.02 and bay.get_child(1).scale.x > 0.6 and bay.get_child(1).scale.x < 0.75,"Progress bar and bay unit advance with production: %.2f" % view.queue_bars[0].value)
	step(10.5)
	var roster: Array = game.forces.snapshot_for("blue")
	check(roster.size() == before+1,"First infantry deployed after 20 s")
	var fresh: Dictionary = roster.filter(func(u): return u.get("variant","") == "infantry" and u.id != "R-01")[-1]
	check(fresh.members == 12 and fresh.hp == 300.0 and fresh.position.distance_to(barracks.position) < 90.0,"Deployed beside the Barracks with sheet health: %s" % fresh.position)
	check(game.unit_nodes.has(fresh.id) and game.unit_nodes[fresh.id].members.size() == 12,"New squad has a 12-soldier view")
	step(20.0)
	check(barracks.queue.is_empty() and game.forces.snapshot_for("blue").size() == before+2,"Second infantry follows the first")
	view.selected = ""
	game.select_unit(fresh.id)
	view.refresh()
	check(view.javelin_button.visible and not view.javelin_button.disabled,
		"A stopped standard Infantry squad near an operational Barracks can rearm with Javelin")
	var gold_before_javelin: float = game.economy.gold
	await press(view.javelin_button)
	check(is_equal_approx(game.economy.gold,gold_before_javelin-50.0)
		and is_equal_approx(game.forces._units[fresh.id].javelin_training_remaining,30.0),
		"Field rearm charges 50g and starts a 30-second Javelin timer")
	step(30.0)
	check(game.forces._units[fresh.id].get("javelin",false)
		and is_equal_approx(game.forces._units[fresh.id].secondary.dps,24.0)
		and is_equal_approx(game.forces._units[fresh.id].secondary.armor_pen,1.0),
		"Rearmed Infantry keeps its rifle and gains one 24-DPS Javelin with full armor penetration")
	# Engineer Infantry: six members, engineer ability.
	view.select(barracks.id)
	await press(view.product_buttons.engineer)
	step(20.5)
	var engineers: Array = game.forces.snapshot_for("blue").filter(func(u): return u.get("variant","") == "engineer")
	check(engineers.size() == 1 and engineers[0].members == 6 and engineers[0].engineer,"Engineer Infantry deploys with six members and the engineer ability")
	# UAV Factory unlocks Drone Infantry.
	var gold_before_uav: float = game.economy.gold
	game.economy.gold = 800.0
	var center: Dictionary = production.buildings.values().filter(func(b): return b.kind == "construction_center")[0]
	view.select(center.id)
	await press(view.product_buttons.bulldozer)
	step(30.5)
	var dozers: Array = game.forces.snapshot_for("blue").filter(func(u): return u.get("builder",false))
	check(dozers.size() == 2 and dozers[0].members == 1 and dozers[0].hp == 500.0 and not game.forces._units[dozers[0].id].has("volleys"),"Construction Center produces a Bulldozer")
	game.economy.gold = 600.0
	view.begin_placing("uav_factory")
	check(view.placing == "uav_factory","With a Bulldozer, placing is allowed")
	var uav_spot := Vector2.INF
	for k in 40:
		var candidate := open_spot(production,k)
		if candidate.is_finite() and game.builder_positions().all(func(p: Vector2): return p.distance_to(candidate) > 60.0) and not on_hud(game.screen_position(candidate)):
			uav_spot = candidate
			break
	check(uav_spot.is_finite(),"A site far from both Bulldozers exists")
	mouse(game.screen_position(uav_spot),MOUSE_BUTTON_LEFT)
	var moving: Array = game.forces._units.values().filter(func(u): return u.get("builder",false) and u.destination != null and u.destination.distance_to(uav_spot) < 1.0)
	check(moving.size() == 1 and production.buildings.values().any(func(b): return b.kind == "uav_factory"),"One Bulldozer is dispatched to the site: %d moving, notice %s, placing %s, spot %s" % [moving.size(),game.notice,view.placing,uav_spot])
	var dozer_unit: Dictionary = moving[0]
	step(0.2)
	var site: Dictionary = production.buildings.values().filter(func(b): return b.kind == "uav_factory")[0]
	check(site.build_remaining > 29.9 and not site.attended,"Site waits while the Bulldozer is away: %.1f %s" % [site.build_remaining,site.attended])
	check(production.buildings.values().any(func(b): return b.kind == "uav_factory") and absf(game.economy.gold-350.0) < 10.0,"UAV Factory placed for 250g")
	var travel := 0.0
	while not production.operational(site.id) and travel < 300.0:
		step(1.0)
		travel += 1.0
	var uav: Dictionary = site
	check(production.operational(uav.id) and dozer_unit.position.distance_to(uav.position) <= 30.0,"UAV Factory operational once the Bulldozer arrived and worked (%d s)" % travel)
	view.select(uav.id)
	check(view.upgrade_button.visible and view.upgrade_button.text.contains("Upgrade to Level 2"),
		"Selecting an operational UAV Factory shows the Medium upgrade")
	game.economy.gold = 1000.0
	view.refresh()
	await press(view.upgrade_button)
	check(is_equal_approx(Production.upgrade_remaining(uav,"uav_level"),60.0) and game.economy.gold == 500.0,
		"UAV Factory upgrade starts and charges its provisional cost")
	view.select(barracks.id)
	check(not view.product_buttons.drone_infantry.disabled,"Drone Infantry unlocked by the UAV Factory")
	await press(view.product_buttons.drone_infantry)
	step(40.5)
	var drones: Array = game.forces.snapshot_for("blue").filter(func(u): return u.get("variant","") == "drone_infantry")
	check(drones.size() == 1 and drones[0].members == 4 and drones[0].hp == 160.0 and drones[0].has_drone,"Drone Infantry deploys after 40 s with an attached drone")
	# A selected Miner Vehicle shows its load out of capacity and a Deliver card.
	var miner_id: String = game.forces.add_product("miner",Production.OUTPOST+Vector2(0,40))
	game.forces._units[miner_id]["mining"] = {"state":"loading","load":42.0,"goal":Vector2.ZERO}
	game._sync_units(0.0)
	var mine_id: String = production.add_building("gold_mine",Production.OUTPOST+Vector2(40,60),true)
	game.select_unit(miner_id)
	view.selected = ""
	view.refresh()
	check(view.mode() == "miner" and view.detail.text.contains("Gold 42 / 50") and view.drone_buttons.deliver.text.contains("42") and not view.drone_buttons.deliver.disabled,"Miner shows 42 / 50 gold and a Deliver now card: %s %s %s" % [view.mode(),view.detail.text,game.forces._units[miner_id].keys()])
	game.forces._units.erase(miner_id)
	production.buildings.erase(mine_id)
	game._sync_units(0.0)
	# A launched drone is picked by clicking its model in the air, not the ground under it.
	var squad_id: String = drones[0].id
	game.forces.submit_move(squad_id,game.forces._units[squad_id].position) # New units walk to the rally point; stop to launch.
	game.economy.stockpiles.uas_small_isr = 1
	var drone_id: String = game.forces.launch_drone(squad_id,"isr")
	check(drone_id != "","The squad launches an ISR drone")
	game._sync_units(0.0)
	var drone_pos: Vector2 = game.forces._units[drone_id].position
	var model_px: Vector2 = game.camera.unproject_position(game.ground(drone_pos,game.DRONE_HEIGHT))
	var ground_px: Vector2 = game.screen_position(drone_pos)
	check(game.pick_unit(model_px) == drone_id,"Clicking the drone model selects the drone")
	check(model_px.distance_to(ground_px) < 60.0 or game.pick_unit(ground_px) != drone_id,"Clicking the ground below it does not")
	# The squad's ISR card turns into a recall card while the drone is up.
	game.select_unit(squad_id)
	view.selected = ""
	view.refresh()
	check(view.mode() == "drone_squad" and view.drone_buttons.isr_small.text.contains("Recall") and not view.drone_buttons.isr_small.disabled,"The squad's ISR card offers a recall while it is up")
	view.drone_buttons.isr_small.pressed.emit()
	check(game.forces._units[drone_id].mode == "returning" and view.drone_buttons.isr_small.disabled,"Pressing it sends the drone home from the squad's bar")
	game.forces._land(game.forces._units[drone_id],true)
	check(game.economy.stockpiles.uas_small_isr == 1,"Returning the drone replenishes stock")
	game._sync_units(0.0)
	# Selecting a unit closes the building panel; empty ground clears everything.
	game.selected_id = drones[0].id
	mouse(game.screen_position(Vector2(120,330)),MOUSE_BUTTON_LEFT)
	check(game.selected_id == "" and view.selected == "" and not view.panel.visible,"Clicking empty ground clears both selections")
	game.free()
	current_scene = null
	await process_frame

func _run() -> void:
	_rules()
	await _world()
	if failures == 0:
		print("PASS: production buildings, construction, queues, requirements and world controls")
	quit(1 if failures else 0)

extends SceneTree

# Fuel: Oil Wells on discovered reservoirs pump crude by paid pipeline to Oil Refineries, which make
# 5 crude -> 1 Fuel per 10 s into the shared Fuel stockpile. Blue vehicle formations burn Fuel by time
# (1/min moving, 0.1/min stationary); at zero they drive at half speed; infantry are unaffected. Imports: a Fuel
# Supplier at the Embassy at 2g per unit (twice the normal price). Rules, then the world entry point.
const Forces = preload("res://campaign/forces.gd")
const Production = preload("res://campaign/production.gd")
const Economy = preload("res://campaign/economy.gd")
const Fuel = preload("res://campaign/fuel.gd")
const Data = preload("res://campaign/production_data.gd")
const Diplomacy = preload("res://campaign/diplomacy.gd")
const World = preload("res://shared/world.gd")
var failures := 0
var game

func check(ok: bool, reason: String) -> void:
	if not ok:
		failures += 1
		printerr(reason)

func _initialize() -> void:
	_rules()
	_driving()
	call_deferred("_world")

func _rules() -> void:
	check(Fuel.CRUDE_RATE == 0.5 and Fuel.CRUDE_PER_FUEL == 5.0 and is_equal_approx(Fuel.FUEL_SECONDS,10.0/3.0) and Fuel.FUEL_PER_MIN == 1.0 and Fuel.FUEL_IDLE_PER_MIN == 0.1 and Fuel.EMPTY_SPEED == 0.5,"Fuel settings: 0.5 crude/s, 5 crude per Fuel, 3.3 s, 1/min moving, half speed when empty")
	check(Data.BUILDINGS.oil_well.get("anywhere",false) and Data.BUILDINGS.refinery.requires == ["oil_well"],"Wells use discovered reservoirs without an outpost radius; a Refinery needs a Well")
	var production := Production.new()
	var economy := Economy.new()
	economy.gold = 5000.0
	var site: Dictionary = production.oil.reservoirs[0]
	site.known = true
	var far: Vector2 = site.position
	check(production.placement_error("oil_well",far) == "","Oil Well may use a discovered reservoir")
	check(production.placement_error("barracks",Vector2(700,120)) == "Too far from the outpost","Other buildings still need the outpost radius")
	check(production.placement_error("refinery",Production.OUTPOST+Vector2(0,40)) == "Needs Oil Well","The Refinery needs an Oil Well")
	var well := production.place("oil_well",far,economy)
	check(well != "","Well placed")
	production.step(31.0)
	var refinery_at := Production.OUTPOST+Vector2(-40,60)
	check(production.placement_error("refinery",refinery_at) == "","A finished Well unlocks the Refinery (%s)" % production.placement_error("refinery",refinery_at))
	var fuel := Fuel.new()
	# A Well without a Refinery pumps nothing (there is nowhere to pipe it).
	for i in 100:
		fuel.step(0.1,production,economy,0.0)
	check(fuel.crude == 0.0 and economy.stockpiles.fuel == 0,"No Refinery: no crude, no Fuel")
	var refinery := production.place("refinery",refinery_at,economy)
	production.step(46.0)
	check(production.operational(refinery),"Refinery built")
	check(production.oil.build(production.oil.route(production.OilNetwork.cell(far),production.OilNetwork.cell(refinery_at)),economy) == "","Well and refinery connected by paid sections")
	for cell: Vector2i in production.oil.sites: production.oil.pipes[cell] = true # Stands in for the Bulldozer.
	production.oil.sites.clear()
	production.oil.revision += 1
	var times: Array[float] = []
	var elapsed := 0.0
	var made := 0
	while elapsed < 300.0:
		fuel.step(0.1,production,economy,0.0)
		elapsed += 0.1
		if fuel.fuel_made > made:
			made = fuel.fuel_made
			times.append(elapsed)
	# One Well (2.5/s) feeds one Refinery exactly: the first 5 crude takes 2 s, then one Fuel per 10 s (6/min).
	check(fuel.fuel_made >= 28 and fuel.fuel_made <= 30 and economy.stockpiles.fuel == fuel.fuel_made,"One Well and one Refinery make 6 Fuel/min: %d in 300 s" % fuel.fuel_made)
	check(is_equal_approx(fuel.crude_pumped,5.0*fuel.fuel_made+fuel.crude),"No crude is lost")
	var gaps := true
	for i in range(1,times.size()):
		if times[i]-times[i-1] < 9.95:
			gaps = false
	check(gaps,"At most one Fuel per 10 s per Refinery")
	check(is_equal_approx(Fuel.production_per_minute(production),6.0),"The HUD rate for one Well and one Refinery is 6/min: %.2f" % Fuel.production_per_minute(production))
	# Burning: 1 Fuel per moving formation-minute, whole units from the stockpile.
	var before: int = economy.stockpiles.fuel
	fuel.step(0.1,Production.new(),economy,150.0)
	check(economy.stockpiles.fuel == before-2 and is_equal_approx(fuel.burned_debt,0.5),"150 moving formation-seconds burn 2.5 Fuel: 2 taken now, 0.5 owed")
	var copy := Fuel.new()
	copy.import_state(fuel.export_state())
	check(is_equal_approx(copy.burned_debt,0.5) and copy.fuel_burned == 2,"Save/load preserves fractional consumption")
	economy.stockpiles.fuel = 0
	var production2 := Production.new()
	check(not fuel.step(0.1,production2,economy,500.0) and fuel.burned_debt <= 1.0,"At zero Fuel the step reports empty and runs no tab")
	# Imports.
	var terms: Dictionary = Diplomacy.SUPPLIERS.fuel
	check(terms.meeting_fee == 100.0 and terms.unit_price == 10.0 and terms.resource == "Fuel" and Diplomacy.supplier_for_resource("Fuel") == "fuel","The Fuel Supplier: 100g to meet, 10g per unit")
	_standing_order()

# Continuous Fuel imports: a standing order per minute in steps of 5 Fuel (10g each), placed as ordinary
# truck deliveries; an unaffordable minute is skipped.
func _standing_order() -> void:
	var forces := Forces.new()
	forces.theatre = true
	var economy := Economy.new()
	var production := Production.new()
	production.add_building("construction_center",Production.OUTPOST,true)
	var diplomacy := Diplomacy.new()
	diplomacy.initialize_trucks(forces)
	economy.gold = 1000.0
	check(diplomacy.change_fuel_subscription(1) != "","No standing order before meeting the Fuel Supplier")
	check(diplomacy.negotiate("fuel",economy) == "","Meet the Fuel Supplier")
	check(diplomacy.change_fuel_subscription(-1) != "" and diplomacy.fuel_subscription == 0,"Cannot go below zero")
	check(diplomacy.change_fuel_subscription(1) == "" and diplomacy.change_fuel_subscription(1) == "","Raise twice")
	check(diplomacy.fuel_subscription == 20 and diplomacy.fuel_subscription_cost() == 200.0,"Two steps: 20 Fuel/min for 200g/min")
	var gold: float = economy.gold
	var delivered := 0
	var notices: Array = []
	for i in 1300: # 130 s: orders at 0 s, 60 s and 120 s.
		notices.append_array(diplomacy.step(0.1,forces,economy,production))
		forces.step(0.1)
	check(is_equal_approx(gold-economy.gold,600.0),"Three minutes' orders paid: %.0fg" % (gold-economy.gold))
	check(notices.filter(func(n): return n.begins_with("Standing Fuel order: 20")).size() == 3,"Three standing orders placed: %s" % [notices])
	# Schedule assertions above cover exactly 130 s. Let the actual slower
	# workbook-paced truck complete its route before checking delivery.
	for i in 3000:
		if economy.stockpiles.fuel >= 20: break
		diplomacy.step(0.1,forces,economy,production)
		forces.step(0.1)
	check(economy.stockpiles.fuel >= 20,"The trucks deliver the Fuel (%d)" % economy.stockpiles.fuel)
	check(diplomacy.change_fuel_subscription(-1) == "" and diplomacy.fuel_subscription == 10,"Lower by one step")
	economy.gold = 0.0
	notices.clear()
	for i in 610:
		notices.append_array(diplomacy.step(0.1,forces,economy,production))
	check(notices.any(func(n): return n.begins_with("Standing Fuel order skipped")),"An unaffordable minute is skipped: %s" % [notices])
	var saved := diplomacy.export_state()
	var copy := Diplomacy.new()
	copy.import_state(saved)
	check(copy.fuel_subscription == 10,"The standing order is saved")

# Vehicles drive at half speed with no Fuel; consumption counts formation time, excluding infantry.
func _driving() -> void:
	var forces := Forces.new()
	forces.theatre = true
	var truck := forces.add_product("technical",Vector2(200,200))
	var squad := forces.add_product("infantry",Vector2(200,230))
	forces.submit_move(truck,Vector2(260,200))
	forces.submit_move(squad,Vector2(260,230))
	forces.step(1.0)
	var truck_full: float = forces._units[truck].position.x-200.0
	var squad_full: float = forces._units[squad].position.x-200.0
	check(is_equal_approx(forces.vehicle_fuel_seconds,1.0),"Only one moving vehicle formation-second is counted")
	# Compare identical starting terrain, not consecutive cells whose road/open
	# speeds now differ with the shared workbook movement values.
	var empty := Forces.new()
	empty.theatre = true
	var empty_truck := empty.add_product("technical",Vector2(200,200))
	var empty_squad := empty.add_product("infantry",Vector2(200,230))
	empty.submit_move(empty_truck,Vector2(260,200))
	empty.submit_move(empty_squad,Vector2(260,230))
	empty.fuel_empty = true
	empty.empty_fuel_speed = 0.5
	empty.step(1.0)
	check(absf((empty._units[empty_truck].position.x-200.0)-truck_full*0.5) < 0.0001,"An empty fleet drives at half speed (float32 position tolerance)")
	check(is_equal_approx(empty._units[empty_squad].position.x-200.0,squad_full),"Infantry walk at full speed without Fuel")
	check(is_equal_approx(empty.vehicle_fuel_seconds,1.0),"Slower driving burns the same Fuel per second")
	forces.submit_move(truck,forces._units[truck].position)
	forces.vehicle_fuel_seconds = 0.0
	for i in 60:
		forces.step(1.0)
	check(is_equal_approx(forces.vehicle_fuel_seconds,6.0),"One stationary vehicle-minute weighs six moving seconds")
	var economy := Economy.new()
	economy.stockpiles.fuel = 10
	var fuel := Fuel.new()
	fuel.step(60.0,Production.new(),economy,forces.vehicle_fuel_seconds)
	check(economy.stockpiles.fuel == 10 and is_equal_approx(fuel.burned_debt,0.1),"One stationary minute burns 0.1 Fuel")
	var second := forces.add_product("technical",Vector2(220,250))
	forces.vehicle_fuel_seconds = 0.0
	forces.step(1.0)
	check(second != "" and is_equal_approx(forces.vehicle_fuel_seconds,0.2),"Two stopped formations each consume independently")

func press(button: Button) -> void:
	await process_frame
	await process_frame
	for pressed in [true,false]:
		var event := InputEventMouseButton.new()
		event.position = button.get_global_rect().get_center()
		event.button_index = MOUSE_BUTTON_LEFT
		event.pressed = pressed
		root.push_input(event,true)

func _world() -> void:
	game = load(ProjectSettings.get_setting("application/run/main_scene")).instantiate()
	root.add_child(game)
	current_scene = game
	game.set_physics_process(false)
	await process_frame
	var view = game.production_view
	var forces = game.forces
	check(game.economy.stockpiles.fuel == Fuel.STARTING_FUEL and Fuel.STARTING_FUEL == 100,"A new game starts with 100 Fuel")
	game._refresh()
	check(game.treasury.text.contains("Fuel 100"),"The top bar shows Fuel: %s" % game.treasury.text)
	var dozer: String = forces._units.values().filter(func(u): return u.get("builder",false))[0].id
	view.selected = ""
	game.select_unit(dozer)
	view.refresh()
	check(view.build_buttons.has("oil_well") and view.build_buttons.has("refinery"),"The Bulldozer offers the Oil Well and Refinery")
	# Driving burns the stockpile; at zero the fleet slows and the bar says so.
	var start_debt: float = game.fuel.burned_debt
	forces.submit_move(dozer,forces._units[dozer].position+Vector2(0,-120))
	game._physics_process(0.5)
	check(is_equal_approx(game.fuel.burned_debt-start_debt,0.5/60.0),"World entry point charges a moving formation at 1 Fuel/min")
	forces.submit_move(dozer,forces._units[dozer].position)
	start_debt = game.fuel.burned_debt
	game._physics_process(0.5)
	check(is_equal_approx(game.fuel.burned_debt-start_debt,0.05/60.0),"World entry point charges a stopped formation at 0.1 Fuel/min")
	game.economy.stockpiles.fuel = 0
	forces.submit_move(dozer,forces._units[dozer].position+Vector2(0,100))
	game._physics_process(0.5)
	game._refresh()
	check(forces.fuel_empty and game.treasury.text.contains("EMPTY"),"With no Fuel the fleet is flagged empty: %s" % game.treasury.text)
	# The Embassy offers the Fuel Supplier.
	var embassy: String = view.production.add_building("embassy",Vector2(250,330),true)
	view.selected = embassy
	game.select_unit("")
	view.refresh()
	check(view.diplomacy_controls.has("fuel"),"The Embassy has a Fuel Supplier column")
	var control: Dictionary = view.diplomacy_controls.fuel
	check(not control.standing.visible and not control.increase.is_visible_in_tree() and not control.decrease.is_visible_in_tree(),"Standing Fuel controls are hidden before the agreement")
	game.economy.gold = 1000.0
	view.refresh()
	await press(control.button)
	check(game.diplomacy.agreements.get("fuel",false) and control.standing.is_visible_in_tree(),"Meeting the supplier through the Embassy reveals the standing order")
	check(control.summary.text == "Standing order: 0 Fuel/min (0g/min)" and control.decrease.disabled,"Zero order is shown and cannot be reduced")
	var gold: float = game.economy.gold
	await press(control.increase)
	await press(control.increase)
	check(game.diplomacy.fuel_subscription == 20 and control.summary.text == "Standing order: 20 Fuel/min (200g/min)","Two +10 clicks set 20 Fuel/min for 200g/min")
	check(game.economy.gold == gold,"Changing the order does not charge until the delivery is ordered")
	await press(control.decrease)
	await press(control.decrease)
	check(game.diplomacy.fuel_subscription == 0 and control.decrease.disabled,"Two minus clicks cancel the standing order at zero")
	await press(control.increase)
	check(game.diplomacy.fuel_subscription == 10 and control.summary.text == "Standing order: 10 Fuel/min (100g/min)","A new +10 click restores 10 Fuel/min")
	game._physics_process(0.1)
	check(game.economy.gold < gold-9.0 and game.notice.contains("Standing Fuel order: 10"),"The world places the scheduled Fuel delivery")
	if "render" in OS.get_cmdline_user_args():
		game.set_fog(false)
		for i in 8:
			await process_frame
		await RenderingServer.frame_post_draw
		check(root.get_texture().get_image().save_png("res://planning/media/world-embassy-fuel.png") == OK,"Rendered Embassy standing Fuel controls")
	# Save keeps the Fuel state.
	game.fuel.crude = 12.5
	game.economy.stockpiles.fuel = 7
	var path := "user://test_fuel.save"
	check(game.save_game(path),"Saved")
	game.fuel.crude = 0.0
	game.economy.stockpiles.fuel = 0
	game.diplomacy.fuel_subscription = 0
	forces.fuel_empty = false
	check(game.load_game(path),"Loaded")
	check(game.fuel.crude == 12.5 and game.economy.stockpiles.fuel == 7,"The save keeps the crude tank and the Fuel stock")
	view.select(embassy)
	check(game.diplomacy.fuel_subscription == 10 and view.diplomacy_controls.fuel.summary.text == "Standing order: 10 Fuel/min (100g/min)","Loading restores the standing order and Embassy display")
	DirAccess.remove_absolute(ProjectSettings.globalize_path(path))
	if failures == 0:
		print("PASS: reservoir wells, paid pipelines, refining, standing Fuel orders, movement/idle consumption, empty speed, imports, HUD and save")
	quit(failures)

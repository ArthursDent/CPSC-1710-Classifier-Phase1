extends SceneTree

const Model = preload("res://tools/economy_minigame/economy_model.gd")
const EconomicMap = preload("res://tools/economy_minigame/economic_map.gd")
const Diplomacy = preload("res://campaign/diplomacy.gd")
const Economy = preload("res://campaign/economy.gd")
const Forces = preload("res://campaign/forces.gd")
const Production = preload("res://campaign/production.gd")
var failures := 0


func check(condition: bool, message: String) -> void:
	if not condition:
		failures += 1
		printerr("FAIL: ",message)


func _initialize() -> void:
	call_deferred("_run")


func _run() -> void:
	test_opening_scenario()
	test_rts_state_snapshot()
	test_rts_diplomacy_dispatch()
	test_namar_permissions_and_events()
	test_export_dispatch()
	test_import_dispatch_and_retry()
	test_monthly_npc_flows()
	test_npc_commander_reserves()
	test_blue_commander_profit()
	await test_scene_instantiates()
	if failures == 0:
		print("PASS: economic minigame model")
	quit(1 if failures else 0)


func test_opening_scenario() -> void:
	var model := Model.new()
	check(model.countries.size() == 6,"six-country opening scenario")
	check(model.countries.kavren.stock.bullets == 50,"Kavren opening bullet stock")
	check(model.countries.ostara.stock.rockets == 25,"Ostara opening rocket stock")
	check(model.countries.demer.relationship == 65,"Demer opening relationship")
	check(model.hub_stock.cargo_truck == 4,"player Hub starting Cargo Truck stock")

func test_rts_state_snapshot() -> void:
	var model := Model.new()
	var economy: Dictionary = {
		"gold":1234.0,
		"stockpiles":{
			"steel":37,
			"fuel":51,
			"semiconductor_chips":12,
			"advanced_munitions":9,
		},
	}
	# The adapter accepts the real Economy object shape. A lightweight dictionary
	# wrapper verifies one-way snapshot mapping through the normal model API.
	var economy_object: RefCounted = RefCounted.new()
	economy_object.set_script(null)
	var script := GDScript.new()
	script.source_code = "extends RefCounted\nvar gold := 1234.0\nvar stockpiles := {\"steel\":37,\"fuel\":51,\"semiconductor_chips\":12,\"advanced_munitions\":9}\n"
	script.reload()
	economy_object = script.new()
	var production: Dictionary = {
		"buildings":{
			"mill":{"side":"blue","kind":"steel_mill","output":4,"stores":{"steel":3},"held":{}},
			"chip":{"side":"blue","kind":"chip_factory","output":2,"stores":{"semiconductor_chips":5},"held":{}},
			"red-mill":{"side":"red","kind":"steel_mill","output":100,"stores":{},"held":{}},
		},
	}
	var production_object: RefCounted = RefCounted.new()
	var production_script := GDScript.new()
	production_script.source_code = "extends RefCounted\nvar buildings := {}\n"
	production_script.reload()
	production_object = production_script.new()
	production_object.buildings = production.buildings
	var forces: Dictionary = {
		"_units":{
			"truck-1":{"cargo_truck":true,"freight":{"steel":6}},
			"truck-2":{"cargo_truck":true,"freight":{}},
			"rifle":{"kind":"rifle"},
		},
		"_enemies":{
			"red-truck":{"cargo_truck":true,"freight":{"steel":99}},
		},
	}
	var forces_object: RefCounted = RefCounted.new()
	var forces_script := GDScript.new()
	forces_script.source_code = "extends RefCounted\nvar _units := {}\nvar _enemies := {}\n"
	forces_script.reload()
	forces_object = forces_script.new()
	forces_object._units = forces._units
	forces_object._enemies = forces._enemies
	var snapshot: Dictionary = model.sync_rts_state(economy_object,production_object,forces_object,"blue")
	check(model.treasury == 1234,"RTS Gold becomes shared treasury")
	check(model.hub_stock.steel == 50,"RTS stockpile, mill output, stores and truck freight are combined")
	check(model.hub_stock.fuel == 51,"RTS Fuel stockpile is copied")
	check(model.hub_stock.chips == 19,"RTS Chips stockpile, factory output and stores are combined")
	check(model.hub_stock.shells == 9,"RTS munitions stockpile is copied")
	check(model.hub_stock.cargo_truck == 2,"RTS Blue Cargo Truck roster is counted")
	check(snapshot.building_count == 2,"only the player's buildings enter the snapshot")
	check(snapshot.cargo_trucks == 2,"snapshot reports live Cargo Truck count")


func test_rts_diplomacy_dispatch() -> void:
	var model := Model.new()
	var economy := Economy.new()
	economy.gold = 5000.0
	economy.stockpiles.steel = 20
	var production := Production.new()
	production.add_building("construction_center",Vector2(214,336),true)
	var diplomacy := Diplomacy.new()
	var forces := Forces.new()
	forces.theatre = true
	diplomacy.initialize_trucks(forces)
	model.sync_rts_state(economy,production,forces,"blue",diplomacy)

	var export_result: Dictionary = model.accept_export("demer","steel",10,true)
	check(export_result.ok,"prototype standing export is accepted")
	if export_result.ok:
		var dispatched: Dictionary = model.dispatch_rts_contract(export_result.contract)
		check(dispatched.ok,"standing export dispatches through RTS Diplomacy")
		check(diplomacy.export_agreements.steel,"standing export negotiates an RTS agreement")
		check(diplomacy.standing_quantity("export","steel") == 10,"standing export reaches RTS standing state")

	var import_result: Dictionary = model.accept_import("demer","fuel",10,18,false)
	check(import_result.ok,"prototype spot import is accepted")
	if import_result.ok:
		var dispatched: Dictionary = model.dispatch_rts_contract(import_result.contract)
		check(dispatched.ok,"spot import dispatches through RTS Diplomacy")
		check(diplomacy.agreements.fuel,"spot import negotiates an RTS agreement")
		check(diplomacy.orders.any(func(order): return order.resource == "fuel"),"spot import creates an RTS delivery order")
	check(economy.gold == 4600.0,"RTS export fee, fuel meeting fee and import cost are charged once")

	var canceled: Dictionary = model.cancel_rts_contract(export_result.contract)
	check(canceled.ok and diplomacy.standing_quantity("export","steel") == 0,"canceling the prototype standing export removes the RTS standing order")


func test_namar_permissions_and_events() -> void:
	var model := Model.new()
	model.hub_stock.steel = 100
	model.hub_stock.uas = 20

	var steel_blocked: Dictionary = model.accept_export("namar","steel",10,false)
	check(not steel_blocked.ok and steel_blocked.error.contains("relationship"),"Namar blocks industrial exports below relationship 40")
	model.countries.namar.relationship = 40.0
	var steel_allowed: Dictionary = model.accept_export("namar","steel",10,false)
	check(steel_allowed.ok,"Namar permits industrial exports at relationship 40")

	model.countries.namar.relationship = 40.0
	var uas_blocked: Dictionary = model.accept_import("namar","uas",10,180,false)
	check(not uas_blocked.ok and uas_blocked.error.contains("relationship"),"Namar blocks military exports below relationship 55")
	model.countries.namar.relationship = 55.0
	var uas_allowed: Dictionary = model.accept_import("namar","uas",10,180,false)
	check(uas_allowed.ok,"Namar permits military exports at relationship 55")

	var before: int = int(model.countries.namar.relationship)
	model.apply_random_event("namar_rearm")
	check(model.countries.namar.relationship == mini(80.0,before+5.0),"Namar rearm event is relationship-bounded")

	model.countries.demer.stock.fuel = 100
	var fuel_event: Dictionary = model.apply_random_event("fuel_shortage")
	check(model.countries.demer.stock.fuel == 80 and fuel_event.id == "fuel_shortage","fuel shortage event changes NPC stock")

	model.random_events_enabled = true
	model.month = 1
	model.rng.seed = model.random_event_seed
	var first_roll: Dictionary = model.roll_monthly_event()
	check(first_roll.is_empty(),"monthly events do not roll before month 2")
	model.month = 2
	var second_roll: Dictionary = model.roll_monthly_event()
	check(second_roll.is_empty() or second_roll.has("text"),"monthly event rolls return a named event or no event")


func test_export_dispatch() -> void:
	var model := Model.new()
	model.hub_stock.steel = 20
	var accepted: Dictionary = model.accept_export("kavren","steel",5,true)
	check(accepted.ok,"standing export can be accepted")
	check(model.hub_stock.steel == 15,"export reserves full Hub quantity")
	var contract: Dictionary = accepted.contract
	var locked: int = contract.unit_price
	model.advance_month()
	check(model.treasury == 5000+5*locked,"export pays once on dispatch")
	check(model.countries.kavren.stock.steel == 5,"export reaches buyer stock")
	check(model.hub_stock.steel == 15,"completed export no longer reserves Hub stock")


func test_import_dispatch_and_retry() -> void:
	var model := Model.new()
	model.treasury = 5000
	model.accept_import("demer","fuel",10,18,false)
	model.countries.demer.stock.fuel = 5
	model.countries.demer.production.fuel = 0
	model.advance_month()
	check(model.countries.demer.stock.fuel == 5,"partial seller stock is not consumed")
	check(model.hub_stock.fuel == 25,"failed import does not enter Hub stock")
	var pending: Dictionary = model.contracts[0]
	check(pending.status == "pending" and pending.unit_price == 18,"import retries with the locked price")
	model.countries.demer.stock.fuel = 100
	model.advance_month()
	check(model.hub_stock.fuel == 35,"full import enters Hub stock")
	check(model.treasury == 4820,"import treasury charge occurs once at acceptance")


func test_monthly_npc_flows() -> void:
	var model := Model.new()
	model.advance_month()
	check(model.countries.demer.stock.iron_ore == 210,"NPC production funds reserve-preserving Iron Ore exports")
	check(model.countries.kavren.stock.bullets == 0,"NPC demand can consume all available bullets")
	check(model.month == 2,"monthly advance increments exactly once")


func test_npc_commander_reserves() -> void:
	var model := Model.new()
	model.advance_month()
	var iron_trade := model.last_npc_trades.filter(func(t): return t.good == "iron_ore" and t.buyer == "selvar")
	var fuel_trade := model.last_npc_trades.filter(func(t): return t.good == "fuel" and t.buyer == "selvar")
	var steel_trade := model.last_npc_trades.filter(func(t): return t.good == "steel" and t.buyer == "namar")
	check(iron_trade.size() == 1 and iron_trade[0].seller == "demer" and iron_trade[0].quantity == 100,"Selvar fills its Iron Ore reserve gap from preferred supplier")
	check(fuel_trade.size() == 1 and fuel_trade[0].seller == "demer" and fuel_trade[0].quantity == 60,"Fuel trade is limited to Demer's surplus above reserve")
	check(steel_trade.size() == 1 and steel_trade[0].seller == "selvar" and steel_trade[0].quantity == 20,"Namar fills its Steel reserve gap from preferred supplier")
	check(model.countries.demer.stock.iron_ore >= model.countries.demer.targets.iron_ore,"NPC commander preserves the seller's reserve")
	check(model.last_npc_trades.all(func(t): return t.buyer != "player" and t.seller != "player"),"NPC commander cannot trade from the player's physical Hub stock")

	var blocked := Model.new()
	blocked.countries.demer.stock.iron_ore = blocked.countries.demer.targets.iron_ore
	blocked.countries.demer.production.iron_ore = 0
	blocked.countries.selvar.supplier_preferences.iron_ore = ["player"]
	blocked.hub_stock.iron_ore = 1000
	blocked.advance_month()
	check(blocked.last_npc_trades.all(func(t): return not (t.good == "iron_ore" and t.seller in ["demer","player"])),"No transfer occurs without NPC surplus or from the player's Hub")


func test_blue_commander_profit() -> void:
	var model := Model.new()
	check(model.coverage_band("kavren","cargo_truck") == "short","durable stock coverage uses target inventory")
	var first_decisions: Array[Dictionary] = model.run_blue_commander_turn()
	check(first_decisions.any(func(d): return d.type == "export"),"Blue sells profitable physical Hub stock")
	check(first_decisions.any(func(d): return d.type == "import" and d.expected_profit > 0),"Blue invests in a profitable import")
	for decision: Dictionary in first_decisions:
		check(decision.quantity > 0 and decision.unit_price > 0,"Blue submits only positive-size priced orders")
	var report: Dictionary = model.blue_commander.simulate(Model.new(),12)
	check(report.months == 12 and report.accepted_orders > 0,"Blue commander completes a twelve-month simulation")
	check(report.ending_treasury > report.starting_treasury,"Blue increases the shared treasury over the simulation")
	print("BLUE_SIMULATION_JSON ",JSON.stringify(report))


func test_scene_instantiates() -> void:
	var scene: PackedScene = load("res://tools/economy_minigame/economy_minigame.tscn")
	var instance: Node = scene.instantiate()
	check(instance != null,"economic Hub prototype scene instantiates")
	if instance != null:
		root.add_child(instance)
		await process_frame
		var map: Control = instance.get_node("Margin/VBox/Body/EconomicMap")
		var selected: Label = instance.get_node("Margin/VBox/Body/Sidebar/SelectedPartner")
		var partners: OptionButton = instance.get_node("Margin/VBox/Body/Sidebar/PartnerChoice")
		var blue_button: Button = instance.get_node("Margin/VBox/Body/Sidebar/Actions/BlueTurn")
		var log: Label = instance.get_node("Margin/VBox/Log")
		check(EconomicMap.SITE_POSITIONS.size() == 8,"local map shows the Hub and seven economic sites")
		check(map.custom_minimum_size.x >= 580,"local economic Hub map is present in the HUD")
		check(partners.item_count == 5,"trade sidebar lists all five NPC partners")
		check(blue_button.text.contains("Blue Commander"),"HUD exposes Blue's scripted turn")
		check(selected.text.contains("Kavren"),"opening partner selection populates the HUD")
		partners.select(2)
		partners.item_selected.emit(2)
		check(selected.text.contains("Demer"),"partner selection updates the HUD")
		blue_button.pressed.emit()
		check(log.text.contains("Blue"),"Blue commander HUD button places scripted trades")
		instance.queue_free()
		await process_frame

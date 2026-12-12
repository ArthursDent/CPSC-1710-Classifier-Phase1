extends SceneTree

const Diplomacy = preload("res://campaign/diplomacy.gd")
const Economy = preload("res://campaign/economy.gd")
const Forces = preload("res://campaign/forces.gd")
const Production = preload("res://campaign/production.gd")
const World = preload("res://shared/world.gd")

var failures := 0

func check(ok: bool, message: String) -> void:
	if not ok:
		failures += 1
		printerr(message)

func _initialize() -> void:
	call_deferred("_run")

func _rules() -> void:
	var economy := Economy.new()
	economy.gold = 5000.0
	var production := Production.new()
	var diplomacy := Diplomacy.new()
	var forces := Forces.new()
	forces.theatre = true
	production.add_building("construction_center",Vector2(214,336),true)
	diplomacy.initialize_trucks(forces)
	var observer := forces.add_product("infantry",Diplomacy.ROAD_ENTRY+Vector2(30,0))
	forces._update_observations()

	check(production.requirement_error("embassy") == "Needs Gold Mine","Embassy remains locked without an operational Gold Mine")
	production.add_building("gold_mine",Vector2(180,270),true)
	check(production.requirement_error("embassy") == "","Gold Mine unlocks the Embassy")
	var trucks_staged_off_map: bool = forces._neutrals.values().all(func(t): return t.hp == 50.0 and t.speed == Forces.convoy_speed() and t.move_kind == "technical" and not World.BOUNDS.has_point(t.position))
	check(forces._neutrals.size() == 4 and trucks_staged_off_map,"Four 50 HP trucks stage off-map along the west-edge road")
	check(World.passable(Diplomacy.ROAD_ENTRY,"technical"),"The west-edge road entry is passable")

	check(diplomacy.negotiate("steel",economy) == "" and economy.gold == 4900.0,"Steel agreement charges its 100g meeting fee")
	check(diplomacy.negotiate("steel",economy) == "Already negotiated" and economy.gold == 4900.0,"Meeting fee is charged only once")
	check(diplomacy.order_import("advanced_munitions",1,economy,forces) == "Meet with the supplier first","Imports require an agreement")
	check(diplomacy.negotiate("advanced_munitions",economy) == "" and economy.gold == 4800.0,"Munitions agreement charges 100g")
	check(diplomacy.negotiate("semiconductor_chips",economy) == "" and economy.gold == 4700.0,"Chip agreement charges 100g")
	check(diplomacy.order_import("steel",0,economy,forces) == "Minimum order is 10 units","Zero-sized orders are refused")
	check(diplomacy.order_import("steel",10,economy,forces) == "" and economy.gold == 4600.0,"Steel imports charge 10g per ton up front")
	for i in 4:
		check(diplomacy.order_import("steel",10,economy,forces) == "","Additional shipment %d is queued" % (i+1))
	check(economy.gold == 4200.0 and diplomacy.orders.size() == 5,"Orders queue while all delivery trucks are busy")

	var notices := diplomacy.step(0.1,forces,economy,production)
	check(notices.is_empty() and forces._neutrals.values().filter(func(t): return t.delivery_state == "outbound").size() == 4,
		"At most four trucks dispatch concurrently")
	var initial_truck: Dictionary = forces._neutrals["TRK-01"]
	check(initial_truck.route.size() > 0 and initial_truck.route[0] == Diplomacy.ROAD_ENTRY,
		"Outbound routes enter the theatre from the west-edge primary road")
	diplomacy.step(1.0,forces,economy,production)
	# Workbook-paced trucks may still be outside the playable edge after 1 s.
	# Wait for the actual entry before exercising normal attack targeting.
	for i in 200:
		if World.BOUNDS.has_point(forces._neutrals[diplomacy.orders[0].truck].position): break
		diplomacy.step(0.1,forces,economy,production)
	forces._update_observations()
	var truck_id: String = diplomacy.orders[0].truck
	check(truck_id != "" and forces._visible.has(truck_id) and forces.submit_attack(observer,truck_id) == "",
		"An observed neutral truck can be targeted")

	diplomacy.step(100.0,forces,economy,production)
	check(economy.stockpiles.steel == 40 and diplomacy.orders.size() == 1,"Four completed deliveries add stock at the Construction Center")
	var returning := forces._neutrals.values().filter(func(t): return t.delivery_state == "returning")
	var all_returning_home := returning.all(func(t): return t.route.size() > 0 and t.route[t.route.size()-1] == t.home_position)
	check(returning.size() == 4 and all_returning_home,
		"Delivered trucks return along the primary road for reuse")
	diplomacy.step(100.0,forces,economy,production)
	check(diplomacy.orders[0].truck != "" and forces._neutrals.values().any(func(t): return t.delivery_state == "outbound"),
		"A returned truck takes the next queued shipment")
	diplomacy.step(100.0,forces,economy,production)
	check(economy.stockpiles.steel == 50 and diplomacy.orders.is_empty(),"The queued shipment is delivered")

	var vehicle_factory := production.add_building("vehicle_factory",Vector2(240,260),true)
	production.buildings[vehicle_factory]["logistics_level"] = 2
	economy.stockpiles.steel = 0
	check(production.queue_error(vehicle_factory,"bmp2",economy.gold,economy.stockpiles) == "Needs 1 Steel",
		"Armored Vehicle Factory orders require one unit of Steel")
	check(not production.queue(vehicle_factory,"bmp2",economy),"Missing material prevents production")
	check(economy.add_stock("steel",1) and production.queue(vehicle_factory,"bmp2",economy),"A stockpiled material permits production")
	check(economy.stockpiles.steel == 0,"Queueing consumes the input")
	check(production.cancel(vehicle_factory,0,economy) and economy.stockpiles.steel == 1,"Canceling production refunds its material")
	# Technicals, the Bulldozer and the Miner Vehicle need no Steel (user, 2026-11-14), even if the workbook lists it.
	economy.stockpiles.steel = 0
	var construction := production.add_building("construction_center",Vector2(200,330),true)
	var gold_mine := production.add_building("gold_mine",Vector2(280,330),true)
	for order: Array in [[vehicle_factory,"technical"],[vehicle_factory,"anti_armor"],[vehicle_factory,"engineer_technical"],[construction,"bulldozer"],[gold_mine,"miner"]]:
		var steel_listed: bool = Diplomacy.production_inputs(production.buildings[order[0]].kind).has("steel")
		check(production.queue_error(order[0],order[1],economy.gold,economy.stockpiles) == "" and Diplomacy.production_inputs(production.buildings[order[0]].kind,order[1]).is_empty(),
			"%s needs no Steel (building lists Steel: %s)" % [order[1],steel_listed])

	var no_trucks := Forces.new()
	check(diplomacy.order_import("steel",10,economy,no_trucks) == "No delivery trucks available" and economy.gold == 4200.0,
		"An import cannot be paid for when no delivery fleet remains")

func _targeting_and_loss() -> void:
	var economy := Economy.new()
	economy.gold = 1000.0
	var production := Production.new()
	production.add_building("construction_center",Vector2(214,336),true)
	var diplomacy := Diplomacy.new()
	var forces := Forces.new()
	forces.theatre = true
	diplomacy.initialize_trucks(forces)
	forces.add_neutral_truck("TEST-TRUCK",Diplomacy.ROAD_ENTRY+Vector2(30,0),25.0)
	var squad := forces.add_product("drone_infantry",Diplomacy.ROAD_ENTRY+Vector2(31,0))
	var drone := forces.launch_drone(squad,"fpv")
	forces._update_observations()
	check(forces._visible.has("TEST-TRUCK"),"The player observes a nearby neutral delivery truck")
	check(forces.submit_attack(drone,"TEST-TRUCK") == "" and forces._units[drone].get("target","") == "TEST-TRUCK",
		"An explosive drone can target a neutral truck")
	forces.step(0.1)
	check(not forces._neutrals.has("TEST-TRUCK"),"The explosive drone can strike and destroy its neutral target")
	check(diplomacy.negotiate("steel",economy) == "" and diplomacy.order_import("steel",10,economy,forces) == "",
		"A paid import is assigned to a delivery truck")
	diplomacy.step(0.1,forces,economy,production)
	var assigned: String = diplomacy.orders[0].truck
	forces._neutrals.erase(assigned)
	var notices := diplomacy.step(0.1,forces,economy,production)
	check(notices.any(func(message): return message.contains("paid cargo lost")) and diplomacy.orders.is_empty(),
		"Destroying an assigned truck loses its paid cargo")
	check(economy.stockpiles.steel == 0,"Destroyed cargo is not credited to the stockpile")

func _basic_ammo() -> void:
	var economy := Economy.new()
	economy.gold = 1000.0
	var production := Production.new()
	production.add_building("construction_center",Vector2(214,336),true)
	var diplomacy := Diplomacy.new()
	var forces := Forces.new()
	forces.theatre = true
	diplomacy.initialize_trucks(forces)

	check(diplomacy.order_import("basic_ammo",100,economy,forces,"ammo_bullets") == "Meet with the supplier first",
		"Basic ammo import requires supplier meeting")
	check(diplomacy.negotiate("basic_ammo",economy) == "" and is_equal_approx(economy.gold,950.0),
		"Basic Ammo Supplier meeting fee is 50g")
	check(diplomacy.order_import("basic_ammo",100,economy,forces,"") == "Choose an ammunition type",
		"Basic ammo import requires choosing an ammunition type")
	check(diplomacy.order_import("basic_ammo",50,economy,forces,"ammo_bullets") == "Bullets imports come in groups of 100",
		"Bullets imports must be multiples of 100")
	check(diplomacy.order_import("basic_ammo",15,economy,forces,"ammo_shells") == "Shells imports come in groups of 10",
		"Shells imports must be multiples of 10")
	check(diplomacy.order_import("basic_ammo",15,economy,forces,"ammo_rockets") == "Rockets imports come in groups of 10",
		"Rockets imports must be multiples of 10")

	check(diplomacy.order_import("basic_ammo",100,economy,forces,"ammo_bullets") == "" and is_equal_approx(economy.gold,945.0),
		"Importing 100 Bullets charges 5g (0.05g each)")
	check(diplomacy.order_import("basic_ammo",10,economy,forces,"ammo_shells") == "" and is_equal_approx(economy.gold,935.0),
		"Importing 10 Shells charges 10g (1.0g each)")
	check(diplomacy.order_import("basic_ammo",10,economy,forces,"ammo_rockets") == "" and is_equal_approx(economy.gold,930.0),
		"Importing 10 Rockets charges 5g (0.5g each)")
	for i in 300:
		diplomacy.step(1.0,forces,economy,production)
		if diplomacy.orders.is_empty():
			break
	check(diplomacy.orders.is_empty() and economy.stockpiles.ammo_bullets == 100 and economy.stockpiles.ammo_shells == 10
		and economy.stockpiles.ammo_rockets == 10,"Trucks deliver imported Bullets, Shells, and Rockets into stockpiles")

	# Standing import via resource name and via supplier+resource.
	check(diplomacy.set_standing("import","ammo_bullets",100) == "" and diplomacy.standing_quantity("import","ammo_bullets") == 100,
		"Standing import accepts ammo_bullets directly")
	check(diplomacy.set_standing("import","basic_ammo",10,"ammo_shells") == "" and diplomacy.standing_quantity("import","ammo_shells") == 10,
		"Standing import accepts basic_ammo + ammo_shells")
	var notices := diplomacy.step(1.0,forces,economy,production)
	check(notices.any(func(n): return n.contains("100 Bullets")) and notices.any(func(n): return n.contains("10 Shells")),
		"Standing basic ammo orders fire and report item names: %s" % [notices])
	check(diplomacy.set_standing("import","ammo_bullets",0) == "" and diplomacy.standing_quantity("import","ammo_bullets") == 0,
		"Standing basic ammo import can be cleared")
	check(diplomacy.set_standing("import","basic_ammo",0,"ammo_shells") == "" and diplomacy.standing_quantity("import","ammo_shells") == 0,
		"Standing shell import can be cleared")
	for i in 400:
		diplomacy.step(1.0,forces,economy,production)
		if diplomacy.orders.is_empty():
			break
	check(diplomacy.orders.is_empty() and economy.stockpiles.ammo_bullets == 200 and economy.stockpiles.ammo_shells == 20,
		"Standing basic ammo deliveries add to stockpiles")

func _run() -> void:
	_rules()
	_targeting_and_loss()
	_basic_ammo()
	if failures == 0:
		print("PASS: Embassy unlock, supplier fees, paid imports, truck deliveries and reuse, material costs, neutral targeting and cargo loss")
	quit(1 if failures else 0)

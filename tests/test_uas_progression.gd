extends SceneTree

const Economy = preload("res://campaign/economy.gd")
const Diplomacy = preload("res://campaign/diplomacy.gd")
const Forces = preload("res://campaign/forces.gd")
const Production = preload("res://campaign/production.gd")
var failures := 0

func check(ok: bool, message: String) -> void:
	if not ok:
		failures += 1
		printerr(message)

func _initialize() -> void:
	call_deferred("_run")

func run(forces: Forces, seconds: float) -> void:
	var elapsed := 0.0
	while elapsed < seconds:
		forces.step(0.25)
		elapsed += 0.25

func _run() -> void:
	var economy := Economy.new()
	economy.gold = 10000.0
	var production := Production.new()
	var factory := production.add_building("uav_factory",Vector2(300,300),true)
	check(production.set_uav_allocation(factory,"isr",{"small":5}) == "","Small ISR pool can be turned on (new factories build none)")
	production.step(60.0,null,economy)
	check(economy.stockpiles.uas_small_isr == 2 and economy.stockpiles.uas_small_attack == 5,
		"Half-rate pools complete 2 Small ISR and 5 Small Attack UAVs in the first minute")
	production.step(60.0,null,economy)
	check(economy.stockpiles.uas_small_isr == 5 and economy.stockpiles.uas_small_attack == 10,
		"Fractional progress is retained: 5 Small ISR and 10 Small Attack UAVs in two minutes")

	check(production.upgrade_error(factory,economy.gold) == "" and production.upgrade(factory,economy),
		"A level-1 factory can start the Medium unlock")
	check(production.uav_level() == 1 and is_equal_approx(Production.upgrade_remaining(production.buildings[factory],"uav_level"),60.0),
		"Upgrades are timed and do not unlock early")
	production.step(60.0,null,economy)
	check(production.uav_level() == 2,"The first upgrade unlocks Medium UAVs")
	check(production.upgrade(factory,economy),"A level-2 factory can start the Large unlock")
	production.step(90.0,null,economy)
	check(production.uav_level() == 3 and production.upgrade_error(factory,economy.gold) == "Factory is at maximum level",
		"The second upgrade unlocks Large UAVs and reaches the maximum level")

	var logistics_economy := Economy.new()
	logistics_economy.gold = 10000.0
	var logistics_production := Production.new()
	logistics_production.add_building("construction_center",Vector2(240,285),true)
	logistics_production.add_building("uav_factory",Vector2(280,285),true)
	var forces := Forces.new()
	forces.theatre = true
	var diplomacy := Diplomacy.new()
	diplomacy.initialize_trucks(forces)
	check(diplomacy.negotiate("uas",logistics_economy) == "","The UAS supplier agreement can be negotiated")
	check(diplomacy.order_import("uas",10,logistics_economy,forces,"uas_medium_isr",logistics_production) == "Needs UAV Factory level 2",
		"Medium UAV imports remain locked before the first factory upgrade")
	for bad: int in [1,3,9,15,0,-10]:
		check(diplomacy.order_import("uas",bad,logistics_economy,forces,"uas_small_isr",logistics_production) != ""
			and logistics_economy.gold == 9900.0 and diplomacy.orders.is_empty(),"UAV import quantity %d is rejected without charge" % bad)
	check(diplomacy.order_import("uas",10,logistics_economy,forces,"uas_small_isr",logistics_production) == "",
		"Small ISR UAVs can be imported in a group of ten")
	check(logistics_economy.gold == 9700.0 and diplomacy.orders[0].resource == "uas_small_isr",
		"Imports charge the provisional unit price and credit the matching UAS stock")
	diplomacy.step(0.1,forces,logistics_economy,logistics_production)
	diplomacy.step(100.0,forces,logistics_economy,logistics_production)
	check(logistics_economy.stockpiles.uas_small_isr == 10 and diplomacy.orders.is_empty(),
		"Imported UAV stock is credited only after the delivery truck arrives")

	var drone_economy := Economy.new()
	drone_economy.stockpiles.uas_small_isr = 1
	drone_economy.stockpiles.uas_small_attack = 1
	var drone_forces := Forces.new()
	drone_forces.theatre = true
	drone_forces.set_drone_economy(drone_economy)
	var at := Vector2(300,262)
	var squad := drone_forces.add_product("drone_infantry",at)
	var isr := drone_forces.launch_drone(squad,"isr")
	check(isr != "" and drone_economy.stockpiles.uas_small_isr == 0,
		"Launching an ISR drone reserves one unit from stock")
	drone_forces.recall_drone(isr)
	drone_forces.step(0.25)
	check(not drone_forces._units.has(isr) and drone_economy.stockpiles.uas_small_isr == 1,
		"An intact ISR drone replenishes stock when it returns")
	isr = drone_forces.launch_drone(squad,"isr")
	check(drone_forces.lose_drone(isr) and drone_economy.stockpiles.uas_small_isr == 0,
		"A shot-down ISR drone is lost from stock")

	drone_forces.add_garrison("TARGET",at+Vector2(12,0),400.0)
	drone_forces._update_observations()
	var attack := drone_forces.launch_drone(squad,"fpv")
	check(attack != "" and drone_economy.stockpiles.uas_small_attack == 0,
		"Launching an Attack drone consumes one stock item")
	check(drone_forces.submit_attack(attack,"TARGET") == "","The Attack drone can strike an observed target")
	run(drone_forces,3.0)
	check(not drone_forces._units.has(attack) and drone_economy.stockpiles.uas_small_attack == 0,
		"An Attack UAV consumed on strike does not replenish stock")
	check(Forces.drone_spec("isr","medium").range > Forces.drone_spec("isr","small").range
		and Forces.drone_spec("fpv","large").damage > Forces.drone_spec("fpv","small").damage,
		"Medium and Large UAVs have larger provisional performance profiles")

	var ew_economy := Economy.new()
	ew_economy.stockpiles.uas_small_isr = 1
	ew_economy.stockpiles.uas_medium_isr = 1
	var ew_forces := Forces.new()
	ew_forces.theatre = true
	ew_forces.set_drone_economy(ew_economy)
	var ew_squad := ew_forces.add_product("drone_infantry",at)
	var small_isr := ew_forces.launch_drone(ew_squad,"isr")
	ew_forces.add_enemy_product("ew_vehicle",at+Vector2(70,0))
	ew_forces.step(0.25)
	check(not ew_forces._units.has(small_isr) and ew_economy.stockpiles.uas_small_isr == 0
		and ew_forces._units[ew_squad].drones.is_empty(),
		"An EW vehicle shoots down a Small ISR drone without replenishing its stock")
	var infantry_squad := ew_forces.add_product("drone_infantry",at+Vector2(30,0))
	check(ew_forces.launch_error(infantry_squad,"isr","medium") != "" and ew_forces.launch_drone(infantry_squad,"isr","large") == "","Drone Infantry cannot launch Medium or Large UAVs")
	var medium_squad := ew_forces.add_product("uas_team_medium",at+Vector2(15,0))
	var medium_isr := ew_forces.launch_drone(medium_squad,"isr","medium")
	for i in 8:
		ew_forces.step(0.25)
	check(ew_forces._units.has(medium_isr),"The initial EW vehicle does not engage Medium UAVs")

	if failures == 0:
		print("PASS: UAS import, default independent Small UAV output, factory upgrades, drone stock/return/loss and Small-only EW interception")
	quit(1 if failures > 0 else 0)

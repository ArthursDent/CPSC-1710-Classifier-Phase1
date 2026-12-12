extends RefCounted

const Data = preload("res://campaign/production_data.gd")
const World = preload("res://shared/world.gd")
const Hauling = preload("res://campaign/hauling.gd")

const ROAD_ENTRY := Vector2(0,303)
const TRUCK_STAGING := [Vector2(-16,306.7),Vector2(-32,310.4),Vector2(-48,314.1),Vector2(-64,317.8)]
const DEFAULT_SUPPLIERS := {
	"steel": {"name":"Steel Supplier","resource":"Steel","unit":"ton","meeting_fee":100.0,"unit_price":10.0},
	"advanced_munitions": {"name":"Munitions Supplier","resource":"Advanced Munitions","unit":"munition","meeting_fee":100.0,"unit_price":30.0},
	"semiconductor_chips": {"name":"Chip Supplier","resource":"Semiconductor Chips","unit":"chip","meeting_fee":100.0,"unit_price":10.0},
	"fuel": {"name":"Fuel Supplier","resource":"Fuel","unit":"unit","meeting_fee":100.0,"unit_price":10.0},
	"uas": {"name":"UAS Supplier","resource":"UAS","unit":"drone","meeting_fee":100.0,"unit_price":1.0},
	"basic_ammo": {"name":"Basic Ammo Supplier","resource":"Basic Ammunition","unit":"round","meeting_fee":50.0,"unit_price":1.0},
}
const BASIC_AMMO_IMPORT_PRICES := {"ammo_bullets":0.05,"ammo_shells":1.0,"ammo_rockets":0.5}
const BASIC_AMMO_IMPORT_NAMES := {"ammo_bullets":"Bullets","ammo_shells":"Shells","ammo_rockets":"Rockets"}
const BASIC_AMMO_IMPORT_GROUP := {"ammo_bullets":100,"ammo_shells":10,"ammo_rockets":10}
const UAS_IMPORT_PRICES := {
	"uas_small_isr":20.0,"uas_small_attack":15.0,
	"uas_medium_isr":40.0,"uas_medium_attack":30.0,
	"uas_large_isr":80.0,"uas_large_attack":60.0,
}
const UAS_IMPORT_NAMES := {
	"uas_small_isr":"Small ISR UAV","uas_small_attack":"Small Attack UAV",
	"uas_medium_isr":"Medium ISR UAV","uas_medium_attack":"Medium Attack UAV",
	"uas_large_isr":"Large ISR UAV","uas_large_attack":"Large Attack UAV",
}
static var SUPPLIERS: Dictionary = DEFAULT_SUPPLIERS.duplicate(true)
static var TRUCK_COUNT := 4
static var TRUCK_HEALTH := 50.0
# The enemy commander trades under the same rules (planning/enemy-commander.md, slice 2):
# its trucks are red formations that wait off the east edge and drive to the red
# Construction Center, where blue can see and shoot them.
const RED_ROAD_ENTRY := Vector2(959,290)
const RED_TRUCK_STAGING := [Vector2(975,290),Vector2(991,290),Vector2(1007,290),Vector2(1023,290)]

var _staged := {} # Export goods already at the player's Embassy; refreshed every step.
var side := "blue"
var home_site_id := "" # Set when several sites trade at once: each uses only its own trucks.
# Continuous Fuel imports (user, 2026-11-15): a standing order of `fuel_subscription` Fuel per minute,
# set in steps of FUEL_STEP (10 Fuel = 100g at the default 10g price). Each minute it places an ordinary
# import order, paid then and delivered by the trucks; a minute it cannot be paid is skipped.
const MIN_ORDER := 10
const FUEL_STEP := MIN_ORDER
const UAS_IMPORT_GROUP := 10 # UAV imports are ordered in whole groups of ten.
const FUEL_PERIOD := 60.0
var fuel_subscription := 0
var _fuel_timer := FUEL_PERIOD
# Supplier and export agreements and advisor training are team-wide (user, 2026-11-25): a pair's sites share one
# `team` record, so meeting or training once serves both. Orders, trucks, stock, prices and payment stay per site.
var team := {"agreements":{},"export_agreements":{},"advisor_level":0}
var agreements: Dictionary:
	get: return team.agreements
	set(value): team.agreements = value
var export_agreements: Dictionary:
	get: return team.export_agreements
	set(value): team.export_agreements = value
var export_prices := {} # Player choice; every shipment snapshots its own price.
var _notices: Array[String] = [] # Hub deliveries since the last step.
# Train trade through the Export Hub (playtest item 12): the Embassy's "Ship by" choice for new orders, and imports
# waiting at the hub for a train to bring them in, good -> amount.
var by_train := false
var rail_imports := {}
var orders: Array[Dictionary] = []
var _next_order := 1
# Standing orders (user, 2026-11-21): repeat a chosen quantity whenever stock/Gold allow, rather than
# holding a target stock level. One per resource and direction: key "import:<stock key>" or
# "export:<resource>" -> {"supplier","resource","quantity"}. A new shipment is ordered only when none of
# that resource and direction is outstanding. Fuel imports keep their per-minute standing order.
const STANDING_PERIOD := 1.0
# Game clock (user, 2026-11-22): one minute is one month (workbook "Seconds per game month"). Standing import and
# export orders place one shipment per month: due in the current month when started, then each month after.
static var MONTH_SECONDS := 60.0
const MONTH_NAMES := ["Jan","Feb","Mar","Apr","May","Jun","Jul","Aug","Sep","Oct","Nov","Dec"]
var clock := 0.0 # Game seconds since the start.

func month_index() -> int:
	return floori(clock/MONTH_SECONDS)

# "Mar, Year 1": the game starts in January of Year 1.
func date_text() -> String:
	var month := month_index()
	return "%s, Year %d" % [MONTH_NAMES[month%12],month/12+1]
# Military advisors (user, 2026-11-22): foreign advisor training, bought at the Embassy. Level 1 costs 100g and
# needs one supplier met; Level 2 costs 250g and needs two. One-time; the Formations unlocks read advisor_level.
const ADVISOR_COSTS := [100.0,250.0]
var advisor_level: int:
	get: return team.advisor_level
	set(value): team.advisor_level = value
var standing := {}
var _standing_timer := STANDING_PERIOD

static func reset_balance() -> void:
	SUPPLIERS = DEFAULT_SUPPLIERS.duplicate(true)
	TRUCK_COUNT = 4
	TRUCK_HEALTH = 50.0

static func apply_settings(settings: Dictionary) -> void:
	TRUCK_COUNT = clampi(int(settings.get("diplomacy_truck_count",4)),0,TRUCK_STAGING.size())
	TRUCK_HEALTH = maxf(1.0,float(settings.get("diplomacy_truck_health",50.0)))
	MONTH_SECONDS = maxf(1.0,float(settings.get("month_seconds",60.0)))

static func resource_id(value: String) -> String:
	var key := ""
	for character in value.to_lower():
		if character >= "a" and character <= "z" or character >= "0" and character <= "9":
			key += character
	return key

static func supplier_for_resource(value: String) -> String:
	match resource_id(value):
		"steel":
			return "steel"
		"advancedmunitions":
			return "advanced_munitions"
		"semiconductorchips":
			return "semiconductor_chips"
		"fuel":
			return "fuel"
	return ""

# Imported materials one order of `product` at building `kind` consumes. Products in
# Data.NO_MATERIALS (light vehicles and support vehicles) consume none.
static func production_inputs(kind: String, product := "") -> Dictionary:
	var result := {}
	if not Data.BUILDINGS.has(kind) or Data.NO_MATERIALS.has(product):
		return result
	for input: String in Data.BUILDINGS[kind].get("inputs",[])+Data.PRODUCTS.get(product,{}).get("inputs",[]):
		var supplier := supplier_for_resource(input)
		if supplier != "":
			result[supplier] = int(Data.PRODUCTS.get(product,{}).get("steel",1)) if supplier == "steel" else 1
	return result

func export_state() -> Dictionary:
	return {"agreements":agreements.duplicate(true),"orders":orders.duplicate(true),"next_order":_next_order,
		"fuel_subscription":fuel_subscription,"fuel_timer":_fuel_timer,"standing":standing.duplicate(true),"standing_timer":_standing_timer,
		"export_agreements":export_agreements.duplicate(),"export_prices":export_prices.duplicate(),"advisor_level":advisor_level,"clock":clock,
		"by_train":by_train,"rail_imports":rail_imports.duplicate()}

func import_state(state: Dictionary) -> void:
	agreements = state.agreements.duplicate(true)
	orders.assign(state.orders.duplicate(true))
	_next_order = state.next_order
	fuel_subscription = state.fuel_subscription
	_fuel_timer = state.fuel_timer
	standing = state.standing.duplicate(true)
	_standing_timer = state.standing_timer
	export_agreements = state.export_agreements.duplicate()
	export_prices = state.export_prices.duplicate()
	advisor_level = int(state.get("advisor_level",0))
	clock = float(state.get("clock",0.0))
	by_train = bool(state.by_train)
	rail_imports = state.rail_imports.duplicate()

static func export_fee() -> float:
	return float(Data.SETTINGS.export_agreement_cost)

static func price_options(resource: String) -> Array:
	if resource == "advanced_munitions": return [float(Data.SETTINGS.munitions_export_price)]
	if resource not in ["fuel","steel","semiconductor_chips"]: return []
	return [float(Data.SETTINGS.export_low_price),float(Data.SETTINGS.export_middle_price),float(Data.SETTINGS.export_high_price)]

func export_price(resource: String) -> float:
	var options := price_options(resource)
	var chosen: float = export_prices.get(resource,options[0] if not options.is_empty() else 0.0)
	return chosen if options.has(chosen) else (options[0] if not options.is_empty() else 0.0)

func select_export_price(resource: String, price: float) -> String:
	if not price_options(resource).has(price): return "Choose an offered export price"
	export_prices[resource] = price
	return ""

func negotiate_export(resource: String, economy) -> String:
	if price_options(resource).is_empty(): return "This resource cannot be exported"
	if export_agreements.get(resource,false): return "Already negotiated"
	if not economy.spend(export_fee()): return "Needs %dg" % ceili(export_fee())
	export_agreements[resource] = true
	return ""

func available_export_stock(resource: String, economy) -> int:
	var reserved := 0
	var hub_reserved := 0
	for order: Dictionary in orders:
		if order.get("direction","") != "export" or order.resource != resource: continue
		if order.get("hub",false): hub_reserved += hub_waiting(order)
		elif not order.loaded: reserved += int(order.quantity)
	return maxi(0,int(economy.stockpiles.get(resource,0))-maxi(0,reserved-int(_staged.get(resource,0)))-hub_reserved)

# ------------------------------------------------------------ Export Hub (user, 2026-11-26)
# Where the map gives a site an Export Hub, its exports are hauled there by the player's own Cargo Trucks instead of
# leaving on delivery trucks. Each load is paid when it arrives; a destroyed truck loses its load. An order's
# "quantity" is what is still unpaid and "carried" is the part of it now on trucks, {truck id: amount}.
static func carried(order: Dictionary) -> int:
	var total := 0
	for amount: int in order.get("carried",{}).values(): total += amount
	return total

# A Train-mode order also has "staged": the part trucks have brought to the station, waiting for a train.
static func hub_waiting(order: Dictionary) -> int:
	return maxi(0,int(order.quantity)-carried(order)-int(order.get("staged",0)))

# A truck has unloaded its part of a Train-mode export at the station.
func export_staged(id: String, truck: String) -> void:
	var order := hub_order(id)
	if order.is_empty() or not order.carried.has(truck): return
	order.staged = int(order.get("staged",0))+int(order.carried[truck])
	order.carried.erase(truck)

# A trade train has loaded: an export moves from the station onto it; imports leave the hub's waiting list.
func train_loaded(train_order: Dictionary, train: String, freight: Dictionary) -> void:
	if train_order.has("import"):
		for good: String in rail_imports.keys():
			rail_imports[good] = int(rail_imports[good])-mini(int(rail_imports[good]),int(freight.get(good,0)))
			if rail_imports[good] <= 0: rail_imports.erase(good)
		return
	var order := hub_order(String(train_order.get("export","")))
	var amount := 0 if order.is_empty() else int(freight.get(order.resource,0))
	if amount <= 0: return
	order.staged = maxi(0,int(order.get("staged",0))-amount)
	order.carried[train] = int(order.carried.get(train,0))+amount

func hub_order(id: String) -> Dictionary:
	for order: Dictionary in orders:
		if order.id == id and order.get("hub",false): return order
	return {}

func export_loaded(id: String, truck: String, amount: int) -> void:
	var order := hub_order(id)
	if not order.is_empty() and amount > 0: order.carried[truck] = int(order.carried.get(truck,0))+amount

func export_arrived(id: String, truck: String, economy) -> void:
	var order := hub_order(id)
	if order.is_empty() or not order.carried.has(truck): return
	var amount: int = order.carried[truck]
	var payment := float(amount)*float(order.unit_price)
	economy.gold += payment
	order.carried.erase(truck)
	order.quantity = int(order.quantity)-amount
	_notices.append("%s: %d %s reached the Export Hub; received %dg" % [id,amount,order.product_name,roundi(payment)])
	if order.quantity <= 0: orders.erase(order)

# Loads whose truck is gone are lost; a truck given other orders keeps its goods and the amount waits again.
func _check_hub_loads(forces) -> void:
	var link = null # The station joined to the hub: a track search, so found at most once per step.
	for index in range(orders.size()-1,-1,-1):
		var order: Dictionary = orders[index]
		if not order.get("hub",false): continue
		if order.get("train",false): # Goods moved off the station no longer wait there for a train.
			if link == null: link = forces.rail_link(side,home_site_id)
			order.staged = mini(int(order.get("staged",0)),int(forces.rail.stations.get(link,{}).get("inventory",{}).get(order.resource,0)) if link != "" else 0)
		for id: String in order.carried.keys():
			if forces.rail.trains.has(id): # A train given other orders keeps the goods; the amount waits again.
				if forces.rail.trains[id].get("order",{}).get("export","") != order.id: order.carried.erase(id)
				continue
			var truck: Dictionary = forces.controlled_units().get(id,{})
			if truck.is_empty() and not forces.aboard_train(id):
				_notices.append("%s: %d %s lost on the way, no payment" % [order.id,order.carried[id],order.product_name])
				order.quantity = int(order.quantity)-int(order.carried[id])
				order.carried.erase(id)
			elif truck.get("freight_order",{}).get("export","") != order.id:
				order.carried.erase(id)
		if order.quantity <= 0: orders.remove_at(index)

func order_export(resource: String, quantity: int, economy, forces) -> String:
	if price_options(resource).is_empty(): return "This resource cannot be exported"
	if not export_agreements.get(resource,false): return "Open an export agreement first"
	if quantity < MIN_ORDER: return "Minimum order is %d units" % MIN_ORDER
	var by_hub: bool = forces.hauling and not forces.export_hub(side,home_site_id).is_empty() # Logistics off: the old way.
	if not by_hub and trucks(forces).is_empty(): return "No delivery trucks available"
	if available_export_stock(resource,economy) < quantity: return "Needs %d unreserved %s" % [quantity,SUPPLIERS[resource].resource]
	orders.append({"id":"EXP-%03d" % _next_order,"direction":"export","supplier":resource,"resource":resource,
		"product_name":SUPPLIERS[resource].resource,"quantity":quantity,"unit_price":export_price(resource),
		"cost":0.0,"truck":"","route_error":false,"loaded":false})
	if by_hub: orders[-1].merge({"hub":true,"carried":{}})
	if by_hub and by_train and resource != "fuel" and forces.rail_link(side,home_site_id) != "": orders[-1].merge({"train":true,"staged":0})
	_next_order += 1
	return ""

# Cancel this resource's export pickups that have not loaded yet (backlog: manual cancellation of waiting exports). The
# stock was never removed, so nothing is refunded or lost; an assigned truck is released and drives home. Returns how many
# shipments were cancelled; loaded cargo already on its way out cannot be recalled.
func cancel_export_pickups(resource: String, forces) -> int:
	var cancelled := 0
	for index in range(orders.size()-1,-1,-1):
		var order: Dictionary = orders[index]
		if order.get("direction","") != "export" or order.resource != resource or order.loaded:
			continue
		if order.get("hub",false):
			if hub_waiting(order) > 0:
				order.quantity = carried(order) # What is already on trucks still goes.
				if order.quantity <= 0: orders.remove_at(index)
				cancelled += 1
			continue
		if order.truck != "" and trucks(forces).has(order.truck):
			var truck: Dictionary = trucks(forces)[order.truck]
			truck.order_id = ""
			if _route_truck(forces,truck,truck.home_position):
				truck.delivery_state = "returning" if truck.destination != null else "idle"
			else:
				truck.delivery_state = "stranded"
		orders.remove_at(index)
		cancelled += 1
	return cancelled

static func standing_key(direction: String, resource: String) -> String:
	return "%s:%s" % [direction,resource]

# Start, change (quantity > 0) or end (quantity 0) a repeating order. `resource` is the UAS stock key
# for UAS imports and the supplier id otherwise. Error text or "".
func set_standing(direction: String, supplier: String, quantity: int, resource := "", production = null) -> String:
	if direction == "import" and resource == "" and (supplier in BASIC_AMMO_IMPORT_PRICES or supplier in UAS_IMPORT_PRICES):
		resource = supplier
		supplier = "basic_ammo" if supplier in BASIC_AMMO_IMPORT_PRICES else "uas"
	var stock_resource := resource if supplier in ["uas","basic_ammo"] else supplier
	var key := standing_key(direction,stock_resource)
	if quantity <= 0:
		standing.erase(key)
		return ""
	if not SUPPLIERS.has(supplier): return "Unknown supplier"
	if direction == "import":
		if supplier == "fuel": return "Fuel repeats through its per-minute standing order"
		if not agreements.get(supplier,false): return "Meet with the supplier first"
		if supplier == "uas":
			if not UAS_IMPORT_PRICES.has(resource): return "Choose a UAS type"
			if quantity % UAS_IMPORT_GROUP != 0: return "UAV imports come in groups of %d" % UAS_IMPORT_GROUP
		elif supplier == "basic_ammo":
			if not BASIC_AMMO_IMPORT_PRICES.has(resource): return "Choose an ammunition type"
			if quantity % BASIC_AMMO_IMPORT_GROUP[resource] != 0: return "%s imports come in groups of %d" % [BASIC_AMMO_IMPORT_NAMES[resource],BASIC_AMMO_IMPORT_GROUP[resource]]
	elif direction == "export":
		if price_options(supplier).is_empty(): return "This resource cannot be exported"
		if not export_agreements.get(supplier,false): return "Open an export agreement first"
	else:
		return "Unknown direction"
	if quantity < MIN_ORDER: return "Minimum order is %d units" % MIN_ORDER
	standing[key] = {"direction":direction,"supplier":supplier,"resource":stock_resource,"quantity":quantity,"due":month_index()}
	_standing_timer = 0.0 # The first shipment is placed straight away, then once a month.
	return ""

func standing_quantity(direction: String, resource: String) -> int:
	return int(standing.get(standing_key(direction,resource),{}).get("quantity",0))

func _outstanding(direction: String, resource: String) -> bool:
	return orders.any(func(o): return o.get("direction","import") == direction and o.resource == resource)

# Place this month's shipment of every standing order that is due, has none outstanding and can be paid or supplied
# now. Silent when it cannot: it keeps trying through the month, then skips to the next (no catching up).
func _run_standing(forces, economy, production, notices: Array[String]) -> void:
	for key: String in standing.keys():
		var entry: Dictionary = standing[key]
		if int(entry.get("due",0)) > month_index() or _outstanding(entry.direction,entry.resource): continue
		var error: String
		if entry.direction == "import":
			error = order_import(entry.supplier,entry.quantity,economy,forces,entry.resource if entry.supplier in ["uas","basic_ammo"] else "",production)
		else:
			error = order_export(entry.supplier,entry.quantity,economy,forces)
		if error == "":
			entry["due"] = month_index()+1
			var label: String = UAS_IMPORT_NAMES[entry.resource] if entry.supplier == "uas" else (BASIC_AMMO_IMPORT_NAMES[entry.resource] if entry.supplier == "basic_ammo" else SUPPLIERS[entry.supplier].resource)
			notices.append("Standing %s: %d %s ordered" % [entry.direction,entry.quantity,label])

# Change the standing Fuel order by `steps` x FUEL_STEP per minute (never below zero). Error text or "".
func change_fuel_subscription(steps: int) -> String:
	if not agreements.get("fuel",false):
		return "Meet with the Fuel Supplier first"
	var amount := maxi(0,fuel_subscription+steps*FUEL_STEP)
	if amount == fuel_subscription:
		return "No standing Fuel order to reduce"
	if fuel_subscription == 0:
		_fuel_timer = 0.0 # A new standing order places its first delivery straight away.
	fuel_subscription = amount
	return ""

# Gold per minute the standing Fuel order costs.
func fuel_subscription_cost() -> float:
	return fuel_subscription*float(SUPPLIERS.fuel.unit_price)

func initialize_trucks(forces) -> void:
	for index in TRUCK_COUNT:
		if side == "red":
			forces.add_enemy_truck("RTRK-%02d" % (index+1),RED_TRUCK_STAGING[index],TRUCK_HEALTH)
		else:
			forces.add_neutral_truck("TRK-%02d" % (index+1),TRUCK_STAGING[index],TRUCK_HEALTH)

# This side's delivery trucks (blue: the neutral trucks; red: red formations).
func trucks(forces) -> Dictionary:
	if side != "red" and home_site_id == "":
		return forces._neutrals
	var roster: Dictionary = forces._enemies if side == "red" else forces._neutrals
	var out := {}
	for id: String in roster:
		if roster[id].kind == "delivery_truck" and (home_site_id == "" or roster[id].get("home_site_id","") == home_site_id):
			out[id] = roster[id]
	return out

func entry() -> Vector2:
	return RED_ROAD_ENTRY if side == "red" else ROAD_ENTRY

func edge() -> String:
	return "east" if side == "red" else "west"

func suppliers_met() -> int:
	return SUPPLIERS.keys().filter(func(s): return agreements.get(s,false)).size()

func advisor_error(gold: float) -> String:
	if advisor_level >= ADVISOR_COSTS.size(): return "Advisor training is complete"
	if suppliers_met() < advisor_level+1:
		return "Meet %d supplier%s first" % [advisor_level+1,"" if advisor_level == 0 else "s"]
	if gold < ADVISOR_COSTS[advisor_level]: return "Needs %dg" % ceili(ADVISOR_COSTS[advisor_level])
	return ""

func hire_advisors(economy) -> String:
	var error := advisor_error(economy.gold)
	if error != "": return error
	if not economy.spend(ADVISOR_COSTS[advisor_level]): return "Needs %dg" % ceili(ADVISOR_COSTS[advisor_level])
	advisor_level += 1
	return ""

func negotiate(supplier: String, economy) -> String:
	if not SUPPLIERS.has(supplier):
		return "Unknown supplier"
	if agreements.get(supplier,false):
		return "Already negotiated"
	var fee: float = SUPPLIERS[supplier].meeting_fee
	if not economy.spend(fee):
		return "Needs %dg" % ceili(fee)
	agreements[supplier] = true
	return ""

# Ship by Train needs no delivery trucks: a linked Export Hub and any supplier but Fuel, which stays piped.
func imports_by_rail(forces, supplier: String) -> bool:
	return by_train and supplier != "fuel" and forces.hauling and not forces.export_hub(side,home_site_id).is_empty() \
		and forces.rail_link(side,home_site_id) != ""

func order_import(supplier: String, quantity: int, economy, forces, resource := "", production = null) -> String:
	if not SUPPLIERS.has(supplier):
		return "Unknown supplier"
	if not agreements.get(supplier,false):
		return "Meet with the supplier first"
	if quantity < MIN_ORDER:
		return "Minimum order is %d units" % MIN_ORDER
	if supplier == "uas":
		if quantity % UAS_IMPORT_GROUP != 0:
			return "UAV imports come in groups of %d" % UAS_IMPORT_GROUP
		if not UAS_IMPORT_PRICES.has(resource):
			return "Choose a UAS type"
		var required_level := 1
		if resource.begins_with("uas_medium_"):
			required_level = 2
		elif resource.begins_with("uas_large_"):
			required_level = 3
		if production == null or production.uav_level() < required_level:
			return "Needs UAV Factory level %d" % required_level
		if not economy.stockpiles.has(resource):
			return "Unknown UAS stock"
	elif supplier == "basic_ammo":
		if not BASIC_AMMO_IMPORT_PRICES.has(resource):
			return "Choose an ammunition type"
		if quantity % BASIC_AMMO_IMPORT_GROUP[resource] != 0:
			return "%s imports come in groups of %d" % [BASIC_AMMO_IMPORT_NAMES[resource],BASIC_AMMO_IMPORT_GROUP[resource]]
		if not economy.stockpiles.has(resource):
			return "Unknown ammunition stock"
	# Ship by Train: the goods arrive at the Export Hub and a train brings them to the station. Fuel stays piped.
	var hub: Dictionary = forces.export_hub(side,home_site_id) if forces.hauling else {}
	var by_rail: bool = imports_by_rail(forces,supplier)
	if not by_rail and trucks(forces).is_empty():
		return "No delivery trucks available"
	var terms: Dictionary = SUPPLIERS[supplier]
	var unit_price: float = UAS_IMPORT_PRICES[resource] if supplier == "uas" else (BASIC_AMMO_IMPORT_PRICES[resource] if supplier == "basic_ammo" else float(terms.unit_price))
	var cost := float(quantity)*float(unit_price)
	if not is_finite(cost) or not economy.spend(cost):
		return "Needs %dg" % ceili(cost)
	var id := "IMP-%03d" % _next_order
	_next_order += 1
	var stock_resource := resource if supplier in ["uas","basic_ammo"] else supplier
	var product_name: String = UAS_IMPORT_NAMES[resource] if supplier == "uas" else (BASIC_AMMO_IMPORT_NAMES[resource] if supplier == "basic_ammo" else terms.resource)
	if by_rail:
		var held: Dictionary = forces.rail.stations[hub.id].inventory
		held[stock_resource] = int(held.get(stock_resource,0))+quantity
		rail_imports[stock_resource] = int(rail_imports.get(stock_resource,0))+quantity
		_notices.append("%s: %d %s reached the Export Hub; a train brings it in" % [id,quantity,product_name])
		return ""
	orders.append({"id":id,"supplier":supplier,"resource":stock_resource,"product_name":product_name,"quantity":quantity,
		"cost":cost,"truck":"","route_error":false})
	return ""

func step(delta: float, forces, economy, production) -> Array[String]:
	var notices: Array[String] = []
	if delta <= 0.0 or not is_finite(delta):
		return notices
	clock += delta
	_check_hub_loads(forces)
	notices.append_array(_notices)
	_notices.clear()
	var fleet := trucks(forces) # Nothing below adds or removes a truck before the dispatch.
	for truck: Dictionary in fleet.values(): forces.configure_truck_speed(truck)
	var embassy := _note_embassy(production)
	var completed_orders := []
	for index in range(orders.size()-1,-1,-1):
		var order: Dictionary = orders[index]
		if order.truck != "" and not fleet.has(order.truck):
			notices.append("%s destroyed; %s" % [order.id,"export cargo lost, no payment" if order.get("direction","") == "export" and order.loaded else ("export pickup canceled" if order.get("direction","") == "export" else "paid cargo lost")])
			completed_orders.append(index)
	for index in completed_orders:
		orders.remove_at(index)
	if fleet.is_empty():
		for index in range(orders.size()-1,-1,-1):
			var order: Dictionary = orders[index]
			if order.truck == "" and not order.get("hub",false):
				economy.gold += float(order.cost)
				notices.append("%s canceled; no delivery trucks remain%s" % [order.id,"" if order.get("direction","") == "export" else ", import payment refunded"])
				orders.remove_at(index)
	for truck: Dictionary in fleet.values():
		match truck.get("delivery_state",""):
			"export_pickup":
				forces._advance(truck,delta)
				if truck.destination != null: continue
				var index := orders.find_custom(func(order): return order.truck == truck.id)
				if index < 0:
					truck.delivery_state = "stranded"
					continue
				var order: Dictionary = orders[index]
				var at_embassy: bool = not embassy.is_empty() and order.resource != "fuel" # Fuel is piped, not hauled.
				var ready: int = Hauling.held(embassy,order.resource) if at_embassy else int(economy.stockpiles.get(order.resource,0))
				if ready < int(order.quantity):
					if not order.get("stock_wait",false): notices.append("%s waiting at the %s for export stock" % [order.id,"Embassy" if at_embassy else "Construction Center"])
					order.stock_wait = true
					continue
				if not _route_truck(forces,truck,truck.home_position):
					if not order.route_error: notices.append("%s waiting; no export route to the %s edge" % [order.id,edge()])
					order.route_error = true
					continue
				if at_embassy:
					Hauling.add_held(embassy,order.resource,-int(order.quantity))
				else:
					economy.stockpiles[order.resource] -= int(order.quantity)
				order.loaded = true
				truck.delivery_state = "export_departure"
				notices.append("%s picked up %d %s for export" % [order.id,order.quantity,order.product_name])
			"export_departure":
				forces._advance(truck,delta)
				# The two-site map has no off-map ground: arriving back at the rear-edge home point is leaving.
				if World.BOUNDS.has_point(truck.position) and not (World.Map.enabled and truck.position.distance_to(truck.home_position) < 1.0): continue
				var index := orders.find_custom(func(order): return order.truck == truck.id)
				if index >= 0:
					var order: Dictionary = orders[index]
					var payment := float(order.quantity)*float(order.unit_price)
					economy.gold += payment
					notices.append("%s exported; received %dg" % [order.id,roundi(payment)])
					orders.remove_at(index)
				truck.order_id = ""
				truck.delivery_state = "returning" if truck.destination != null else "idle"
			"outbound":
				var order_index := orders.find_custom(func(order: Dictionary): return order.truck == truck.id)
				if order_index < 0:
					truck.delivery_state = "stranded"
					truck.order_id = ""
					notices.append("%s has no matching cargo order" % truck.id)
					continue
				forces._advance(truck,delta)
				if truck.destination == null:
					var order: Dictionary = orders[order_index]
					var held_here: bool = not embassy.is_empty() and order.resource != "fuel"
					if held_here:
						Hauling.add_held(embassy,order.resource,int(order.quantity))
					else:
						economy.add_stock(order.resource,order.quantity)
					var terms: Dictionary = SUPPLIERS[order.supplier]
					notices.append("%d %s delivered to the %s" % [order.quantity,order.get("product_name",terms.resource),"Embassy" if held_here else "Construction Center"])
					orders.remove_at(order_index)
					truck.order_id = ""
					if _route_truck(forces,truck,truck.home_position):
						truck.delivery_state = "returning" if truck.destination != null else "idle"
					else:
						truck.delivery_state = "stranded"
						notices.append("%s cannot return to the %s-edge road" % [truck.id,edge()])
			"returning":
				forces._advance(truck,delta)
				if truck.destination == null:
					truck.delivery_state = "idle"
	if fuel_subscription > 0 and agreements.get("fuel",false):
		_fuel_timer -= delta
		if _fuel_timer <= 0.0:
			_fuel_timer += FUEL_PERIOD
			var error := order_import("fuel",fuel_subscription,economy,forces)
			notices.append("Standing Fuel order: %d Fuel ordered" % fuel_subscription if error == "" else "Standing Fuel order skipped: %s" % error)
	_standing_timer -= delta
	if _standing_timer <= 0.0:
		_standing_timer = STANDING_PERIOD
		_run_standing(forces,economy,production,notices)
	_dispatch(forces,production,notices)
	_note_embassy(production)
	return notices

# Tell the Embassy what its unloaded export orders need, so Cargo Trucks bring it.
func _note_embassy(production) -> Dictionary:
	var embassy: Dictionary = production.trade_embassy() if production != null else {}
	_staged = embassy.get("held",{})
	if not embassy.is_empty():
		var wanted := {}
		for order: Dictionary in orders:
			if order.get("direction","") == "export" and not order.loaded and not order.get("hub",false) and order.resource != "fuel":
				wanted[order.resource] = int(wanted.get(order.resource,0))+int(order.quantity)
		embassy["wanted"] = wanted
	return embassy

func _dispatch(forces, production, notices: Array[String]) -> void:
	var centers: Array = production.buildings.values().filter(func(b): return b.kind == "construction_center" and production.operational(b.id))
	var target: Vector2
	var embassy: Dictionary = production.trade_embassy()
	if not embassy.is_empty():
		target = embassy.position
	elif not centers.is_empty():
		target = centers[0].position
	elif home_site_id != "":
		target = World.Map.site_anchor(home_site_id) # Center lost: the saved point until a replacement completes (two-site-theatre.md).
	else:
		return
	for order: Dictionary in orders:
		if order.truck != "" or order.get("hub",false):
			continue
		var available: Dictionary = {}
		for truck: Dictionary in trucks(forces).values():
			if truck.get("delivery_state","") == "idle":
				available = truck
				break
		if available.is_empty():
			break
		if not _route_truck(forces,available,target):
			if not order.route_error:
				notices.append("No route from the %s-edge road to the Construction Center" % edge())
				order.route_error = true
			continue
		order.truck = available.id
		available.delivery_state = "export_pickup" if order.get("direction","") == "export" else "outbound"
		available.order_id = order.id

const TRUCK_ROAD_SEARCH_CELLS := 50000

func _route_truck(forces, truck: Dictionary, target: Vector2) -> bool:
	var start: Vector2 = truck.position if World.BOUNDS.has_point(truck.position) else entry()
	var finish: Vector2 = target if World.BOUNDS.has_point(target) else entry()
	var route: PackedVector2Array = forces.field.road_preferred_route(start,finish,TRUCK_ROAD_SEARCH_CELLS)
	if route.is_empty(): route = World.route(start,finish,"technical",forces.field)
	if route.is_empty() and start != finish:
		return false
	var points := PackedVector2Array()
	if truck.position != start:
		points.append(start)
	points.append_array(route)
	if target != finish:
		points.append(target)
	if points.is_empty() and truck.position != target:
		return false
	truck.route = forces.avoid_buildings(truck.position,points)
	truck.destination = target if truck.position != target else null
	return true

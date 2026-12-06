extends RefCounted

const Commander = preload("res://tools/economy_minigame/economy_commander.gd")
const BlueCommander = preload("res://tools/economy_minigame/blue_commander.gd")
const DURABLE_GOODS := ["cargo_truck","military_vehicle","uas"]
const Goods = {
	"iron_ore":{"name":"Iron Ore","reference":10},
	"steel":{"name":"Steel","reference":30},
	"fuel":{"name":"Fuel","reference":18},
	"chips":{"name":"Chips","reference":45},
	"bullets":{"name":"Bullets","reference":8},
	"shells":{"name":"Shells","reference":16},
	"rockets":{"name":"Rockets","reference":40},
	"cargo_truck":{"name":"Cargo Truck","reference":120},
	"military_vehicle":{"name":"Military Vehicle","reference":220},
	"uas":{"name":"UAV","reference":180},
}

var month := 1
var treasury := 5000
var hub_stock := {}
var countries := {}
var contracts := []
var next_contract_id := 1
var event_log := []
var last_npc_trades: Array[Dictionary] = []
var last_month_events: Array[Dictionary] = []
var rng := RandomNumberGenerator.new()
var random_events_enabled := true
var random_event_seed := 20261201
var commander = Commander.new()
var blue_commander = BlueCommander.new()
var rts_snapshot := {}
var rts_world = null


func _init() -> void:
	rng.seed = random_event_seed
	for good: String in Goods:
		hub_stock[good] = 0
	hub_stock.iron_ore = 30
	hub_stock.steel = 20
	hub_stock.fuel = 25
	hub_stock.cargo_truck = 4

	countries = {
		"player":{"name":"Player","relationship":50,"stock":{},"production":{},"demand":{},"targets":{},"adjustment":1.0},
		"kavren":{"name":"Kavren","relationship":50,"stock":{"bullets":50,"cargo_truck":3},"production":{"bullets":20},"demand":{"bullets":100},"targets":{"bullets":100,"cargo_truck":10},"buy_priorities":["cargo_truck"],"supplier_preferences":{"cargo_truck":["namar"]},"adjustment":1.15},
		"ostara":{"name":"Ostara","relationship":45,"stock":{"shells":75,"rockets":25},"production":{"shells":25,"rockets":10},"demand":{"shells":100,"rockets":100},"targets":{"shells":100,"rockets":100},"adjustment":1.15},
		"demer":{"name":"Demer","relationship":65,"stock":{"iron_ore":250,"fuel":180},"production":{"iron_ore":60,"fuel":40},"demand":{"steel":30},"targets":{"iron_ore":200,"fuel":160,"steel":40},"buy_priorities":["steel"],"supplier_preferences":{"steel":["selvar"]},"adjustment":0.9},
		"selvar":{"name":"Selvar","relationship":55,"stock":{"steel":180,"chips":80},"production":{"steel":35,"chips":20},"demand":{"iron_ore":70,"fuel":40},"targets":{"steel":150,"chips":80,"iron_ore":100,"fuel":80},"buy_priorities":["iron_ore","fuel"],"supplier_preferences":{"iron_ore":["demer"],"fuel":["demer"]},"adjustment":1.0},
		"namar":{"name":"Namar","relationship":35,"stock":{"military_vehicle":12,"uas":8,"steel":60},"production":{"military_vehicle":3,"uas":2},"demand":{"steel":30,"chips":25},"targets":{"military_vehicle":10,"uas":8,"steel":80,"chips":40},"buy_priorities":["steel","chips"],"supplier_preferences":{"steel":["selvar"],"chips":["selvar"]},"adjustment":1.1},
	}
	for country: String in countries:
		var record: Dictionary = countries[country]
		if not record.has("stock"):
			record["stock"] = {}
		for good: String in Goods:
			record.stock[good] = record.stock.get(good,0)
			record.production[good] = record.production.get(good,0)
			record.demand[good] = record.demand.get(good,0)
			record.targets[good] = record.targets.get(good,0)


func coverage(country: String, good: String) -> float:
	if DURABLE_GOODS.has(good):
		var target: float = float(countries[country].targets.get(good,0))
		if target <= 0.0:
			return 99.0
		return float(countries[country].stock.get(good,0))/target
	var demand: float = float(countries[country].demand.get(good,0))
	if demand <= 0:
		return 99.0
	return float(countries[country].stock.get(good,0)) / demand


func coverage_band(country: String, good: String) -> String:
	var months: float = coverage(country,good)
	if months < 0.25:
		return "critical"
	if months < 0.75:
		return "short"
	if months < 1.5:
		return "tight"
	if months <= 3.0:
		return "adequate"
	return "surplus"


func namar_export_permission(good: String) -> Dictionary:
	var relationship: float = float(countries.namar.relationship)
	var category := "military" if good in ["military_vehicle","uas","bullets","shells","rockets"] else "industrial"
	var required: float = 55.0 if category == "military" else 40.0
	return {
		"allowed":relationship >= required,
		"category":category,
		"required_relationship":required,
		"relationship":relationship,
	}


func allow_trade_with_namar(country: String, good: String, direction: String) -> Dictionary:
	if country != "namar":
		return {"allowed":true}
	var permission: Dictionary = namar_export_permission(good)
	if permission.allowed:
		return {"allowed":true}
	return {
		"allowed":false,
		"error":"Namar blocks %s %s; relationship %.0f < %.0f" % [
			direction,
			Goods[good].name,
			permission.relationship,
			permission.required_relationship,
		],
	}


func run_blue_commander_turn() -> Array[Dictionary]:
	return blue_commander.take_turn(self)


func sync_rts_state(economy, production, forces, side := "blue", diplomacy = null) -> Dictionary:
	"""Snapshot the live RTS economy, producer holdings and Cargo Trucks.

	This is intentionally one-way: it updates the economic model's view of the
	world, while RTS trade execution remains in the existing diplomacy and
	hauling systems.
	"""
	if economy == null:
		return rts_snapshot

	rts_world = {"economy":economy,"production":production,"forces":forces,"side":side,"diplomacy":diplomacy}

	treasury = maxi(0,floori(economy.gold))
	for good: String in Goods:
		hub_stock[good] = 0

	var stockpiles: Dictionary = economy.stockpiles if economy != null else {}
	hub_stock.steel = int(stockpiles.get("steel",0))
	hub_stock.fuel = int(stockpiles.get("fuel",0))
	hub_stock.chips = int(stockpiles.get("semiconductor_chips",0))
	hub_stock.bullets = int(stockpiles.get("bullets",0))
	hub_stock.shells = int(stockpiles.get("advanced_munitions",0))
	hub_stock.iron_ore = int(stockpiles.get("iron_ore",0))

	var building_count := 0
	var producer_output := 0
	var held_goods := 0
	if production != null:
		var buildings: Dictionary = production.buildings
		for building_variant: Variant in buildings.values():
			var building: Dictionary = building_variant
			if building.get("side","blue") != side:
				continue
			building_count += 1
			var kind: String = building.get("kind","")
			var output: int = int(building.get("output",0))
			if kind == "steel_mill":
				hub_stock.steel += output
				producer_output += output
			elif kind == "chip_factory":
				hub_stock.chips += output
				producer_output += output
			elif kind == "munitions_foundry":
				hub_stock.shells += output
				producer_output += output
			for store_variant: Variant in building.get("stores",{}):
				var store_good := str(store_variant)
				var amount: int = int(building.stores.get(store_good,0))
				if store_good == "semiconductor_chips":
					hub_stock.chips += amount
				elif store_good == "advanced_munitions":
					hub_stock.shells += amount
				elif hub_stock.has(store_good):
					hub_stock[store_good] += amount
				held_goods += amount
			for held_variant: Variant in building.get("held",{}):
				var held_good := str(held_variant)
				var amount: int = int(building.held.get(held_good,0))
				if held_good in ["uas_small_isr","uas_small_attack","uas_medium_isr","uas_medium_attack","uas_large_isr","uas_large_attack"]:
					hub_stock.uas += amount
				elif held_good == "semiconductor_chips":
					hub_stock.chips += amount
				elif held_good == "advanced_munitions":
					hub_stock.shells += amount
				elif hub_stock.has(held_good):
					hub_stock[held_good] += amount
				held_goods += amount

	var truck_count := 0
	var loaded_boxcars := 0
	if forces != null:
		var roster: Dictionary = {}
		if side == "red":
			roster = forces._enemies
		else:
			roster = forces._units
		for unit_variant: Variant in roster.values():
			var unit: Dictionary = unit_variant
			if not unit.get("cargo_truck",false):
				continue
			truck_count += 1
			for freight_variant: Variant in unit.get("freight",{}):
				var freight_good := str(freight_variant)
				var amount: int = int(unit.freight.get(freight_good,0))
				loaded_boxcars += amount
				if freight_good == "semiconductor_chips":
					hub_stock.chips += amount
				elif freight_good == "advanced_munitions":
					hub_stock.shells += amount
				elif hub_stock.has(freight_good):
					hub_stock[freight_good] += amount

	hub_stock.cargo_truck = truck_count
	rts_snapshot = {
		"side":side,
		"treasury":treasury,
		"stockpile_goods":floori(economy.stockpiles.size()),
		"building_count":building_count,
		"producer_output":producer_output,
		"held_goods":held_goods,
		"cargo_trucks":truck_count,
		"loaded_boxcars":loaded_boxcars,
	}
	return rts_snapshot


func dispatch_rts_contract(contract: Dictionary) -> Dictionary:
	"""Place a prototype contract through the live RTS Diplomacy and hauling APIs."""
	if rts_world == null or (rts_world is Dictionary and rts_world.is_empty()):
		return {"ok":true,"prototype":true,"method":"prototype-only"}
	var diplomacy = rts_world.get("diplomacy")
	if diplomacy == null:
		return {"ok":false,"error":"RTS Diplomacy is unavailable"}
	var economy = rts_world.economy
	var forces = rts_world.forces
	var production = rts_world.production
	var good: String = str(contract.get("good",""))
	var quantity: int = int(contract.get("quantity",0))
	if quantity <= 0:
		return {"ok":false,"error":"Quantity must be positive"}

	if contract.type == "export":
		var supplier: String = "advanced_munitions" if good == "shells" else ("semiconductor_chips" if good == "chips" else good)
		if not diplomacy.price_options(supplier).has(diplomacy.export_price(supplier)):
			return {"ok":false,"error":"This RTS resource cannot be exported"}
		if not diplomacy.export_agreements.get(supplier,false):
			var negotiate_error: String = diplomacy.negotiate_export(supplier,economy)
			if negotiate_error != "":
				return {"ok":false,"error":negotiate_error}
		var error: String
		if bool(contract.get("standing",false)):
			error = diplomacy.set_standing("export",supplier,quantity)
		else:
			error = diplomacy.order_export(supplier,quantity,economy,forces)
		if error != "":
			return {"ok":false,"error":error}
		return {"ok":true,"method":"standing export" if bool(contract.get("standing",false)) else "spot export","good":good}

	var supplier: String = "advanced_munitions" if good == "shells" else ("semiconductor_chips" if good == "chips" else good)
	if supplier not in ["steel","fuel","semiconductor_chips","advanced_munitions"]:
		return {"ok":false,"error":"This prototype good has no RTS import supplier"}
	if not diplomacy.agreements.get(supplier,false):
		var negotiate_error: String = diplomacy.negotiate(supplier,economy)
		if negotiate_error != "":
			return {"ok":false,"error":negotiate_error}
	var error: String
	if bool(contract.get("standing",false)):
		error = diplomacy.set_standing("import",supplier,quantity)
	else:
		error = diplomacy.order_import(supplier,quantity,economy,forces,"",production)
	if error != "":
		return {"ok":false,"error":error}
	return {"ok":true,"method":"standing import" if bool(contract.get("standing",false)) else "spot import","good":good}


func cancel_rts_contract(contract: Dictionary) -> Dictionary:
	if rts_world == null or (rts_world is Dictionary and rts_world.is_empty()):
		return {"ok":true,"prototype":true}
	var diplomacy = rts_world.get("diplomacy")
	if diplomacy == null:
		return {"ok":false,"error":"RTS Diplomacy is unavailable"}
	var good: String = str(contract.get("good",""))
	if contract.type == "export":
		var supplier: String = "advanced_munitions" if good == "shells" else ("semiconductor_chips" if good == "chips" else good)
		var count: int = diplomacy.cancel_export_pickups(supplier,rts_world.forces)
		if bool(contract.get("standing",false)):
			diplomacy.standing.erase(diplomacy.standing_key("export",supplier))
		return {"ok":true,"cancelled":count}
	var supplier: String = "advanced_munitions" if good == "shells" else ("semiconductor_chips" if good == "chips" else good)
	diplomacy.standing.erase(diplomacy.standing_key("import",supplier))
	return {"ok":true,"cancelled":1}


func reference_price(good: String) -> int:
	return int(Goods[good].reference)


func quote(country: String, good: String, direction: String) -> Dictionary:
	var band: String = coverage_band(country,good)
	var multiplier := 1.0
	match band:
		"critical": multiplier = 2.0
		"short": multiplier = 1.5
		"tight": multiplier = 1.2
		"adequate": multiplier = 1.0
		"surplus": multiplier = 0.8
	var relationship: float = float(countries[country].relationship)
	var reservation := (relationship - 50.0) * 0.001
	var country_adjustment: float = float(countries[country].adjustment)
	if direction == "sell":
		multiplier = 2.0 if band == "critical" else multiplier
	else:
		multiplier = 0.8 if band == "surplus" else multiplier
	var price: float = reference_price(good) * country_adjustment * multiplier
	price *= 1.0 - clamp(reservation,-0.1,0.1)
	return {"unit_price":int(round(price)), "band":band}


func accept_export(country: String, good: String, quantity: int, standing := false) -> Dictionary:
	if quantity <= 0 or hub_stock.get(good,0) < quantity:
		return {"ok":false,"error":"Hub stock is insufficient"}
	var permission: Dictionary = allow_trade_with_namar(country,good,"exports")
	if not permission.allowed:
		return {"ok":false,"error":permission.error}
	var quoted: Dictionary = quote(country,good,"sell")
	var contract := {
		"id":next_contract_id,"type":"export","country":country,"good":good,
		"quantity":quantity,"unit_price":quoted.unit_price,"standing":standing,
		"deadline_month":month+1,"status":"staged","reserved":quantity,
		"dispatched_once":false,
	}
	next_contract_id += 1
	hub_stock[good] -= quantity
	contracts.append(contract)
	return {"ok":true,"contract":contract}


func accept_import(country: String, good: String, quantity: int, unit_price: int, standing := false) -> Dictionary:
	if quantity <= 0 or unit_price <= 0:
		return {"ok":false,"error":"Quantity and price must be positive"}
	var permission: Dictionary = allow_trade_with_namar(country,good,"exports")
	if not permission.allowed:
		return {"ok":false,"error":permission.error}
	var total: int = quantity*unit_price
	if treasury < total:
		return {"ok":false,"error":"Treasury is insufficient"}
	treasury -= total
	var contract := {
		"id":next_contract_id,"type":"import","country":country,"good":good,
		"quantity":quantity,"unit_price":unit_price,"standing":standing,
		"deadline_month":month+1,"status":"pending",
	}
	next_contract_id += 1
	contracts.append(contract)
	return {"ok":true,"contract":contract}


func cancel_contract(contract_id: int) -> bool:
	for i in range(contracts.size()):
		var contract: Dictionary = contracts[i]
		if contract.id == contract_id:
			if contract.type == "export":
				hub_stock[contract.good] += int(contract.reserved)
			elif contract.type == "import":
				treasury += int(contract.quantity)*int(contract.unit_price)
			contracts.remove_at(i)
			return true
	return false


func _take_stock(record: Dictionary, good: String, quantity: int) -> int:
	var available: int = int(record.stock.get(good,0))
	var taken: int = mini(available,quantity)
	record.stock[good] = available-taken
	return taken


func apply_random_event(event_id: String) -> Dictionary:
	var event := {"id":event_id,"month":month}
	match event_id:
		"fuel_shortage":
			countries.demer.stock.fuel = maxi(0,int(countries.demer.stock.get("fuel",0))-20)
			event["text"] = "Demer fuel shortage removes 20 Fuel"
		"steel_surge":
			countries.selvar.stock.steel = int(countries.selvar.stock.get("steel",0))+30
			event["text"] = "Selvar steel surge adds 30 Steel"
		"market_boom":
			treasury += 100
			event["text"] = "Market boom pays 100g to the Hub"
		"namar_rearm":
			countries.namar.relationship = minf(80.0,float(countries.namar.relationship)+5.0)
			event["text"] = "Namar rearm mandate raises relationship by 5"
		"diplomatic_tension":
			countries.namar.relationship = maxf(0.0,float(countries.namar.relationship)-5.0)
			event["text"] = "Diplomatic tension lowers Namar relationship by 5"
		_:
			event["text"] = "No special event"
	last_month_events.append(event)
	event_log.append("Month %d event: %s" % [month,event.text])
	return event


func roll_monthly_event() -> Dictionary:
	last_month_events.clear()
	if not random_events_enabled or month < 2:
		return {}
	var roll := rng.randi_range(1,100)
	if roll > 25:
		return {}
	var events := ["fuel_shortage","steel_surge","market_boom","namar_rearm","diplomatic_tension"]
	return apply_random_event(events[rng.randi_range(0,events.size()-1)])


func advance_month() -> void:
	month += 1
	last_npc_trades.clear()
	for country: String in countries:
		if country == "player":
			continue
		var record: Dictionary = countries[country]
		for good: String in record.production:
			record.stock[good] = int(record.stock.get(good,0))+int(record.production.get(good,0))

	var keep := []
	for contract: Dictionary in contracts:
		_dispatch_contract(contract)
		if contract.status == "expired":
			event_log.append("Contract %d canceled at month %d" % [contract.id,month])
		elif contract.status == "pending" and month > int(contract.deadline_month):
			contract.status = "expired"
			event_log.append("Contract %d missed its deadline" % contract.id)
		if contract.status != "expired" and (contract.status == "pending" or contract.standing):
			keep.append(contract)
	contracts = keep
	last_npc_trades = commander.run_month(countries)
	for trade: Dictionary in last_npc_trades:
		event_log.append("%s bought %d %s from %s" % [
			countries[trade.buyer].name,
			trade.quantity,
			Goods[trade.good].name,
			countries[trade.seller].name,
		])
	for country: String in countries:
		if country == "player":
			continue
		var record: Dictionary = countries[country]
		for good: String in record.demand:
			_take_stock(record,good,int(record.demand.get(good,0)))
	var event: Dictionary = roll_monthly_event()
	if not event.is_empty():
		event_log.append("Random event recorded: " + event.id)


func _dispatch_contract(contract: Dictionary) -> void:
	if contract.type == "export":
		if contract.standing and contract.dispatched_once:
			if int(hub_stock.get(contract.good,0)) < int(contract.quantity):
				contract.status = "pending"
				event_log.append("Standing export %d %s waits for staged Hub stock" % [contract.quantity,contract.good])
				return
			hub_stock[contract.good] = int(hub_stock.get(contract.good,0))-int(contract.quantity)
		treasury += int(contract.quantity)*int(contract.unit_price)
		var buyer: Dictionary = countries[contract.country]
		buyer.stock[contract.good] = int(buyer.stock.get(contract.good,0))+int(contract.quantity)
		contract.dispatched_once = true
		contract.status = "pending" if contract.standing else "completed"
		if contract.standing:
			contract.deadline_month = month+1
		var relationship: float = float(buyer.relationship)
		if contract.good in ["bullets","shells","rockets","military_vehicle","uas"]:
			relationship = maxf(0.0,relationship-0.02*float(contract.quantity))
			buyer.relationship = relationship
		elif contract.country == "namar" and contract.good in ["steel","chips","fuel","iron_ore"]:
			buyer.relationship = minf(80.0,relationship+0.05*float(contract.quantity))
		event_log.append("Export %d %s dispatched to %s" % [contract.quantity,contract.good,contract.country])
	elif contract.type == "import":
		var seller: Dictionary = countries[contract.country]
		var available: int = int(seller.stock.get(contract.good,0))
		if available < int(contract.quantity):
			contract.status = "pending"
			event_log.append("Import %d %s waits for full stock" % [contract.quantity,contract.good])
			return
		_take_stock(seller,contract.good,int(contract.quantity))
		hub_stock[contract.good] = int(hub_stock.get(contract.good,0))+int(contract.quantity)
		contract.status = "completed"
		event_log.append("Import %d %s arrived at Hub" % [contract.quantity,contract.good])

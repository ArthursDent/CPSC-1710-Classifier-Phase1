extends RefCounted

const EPOCH_SECONDS := 120.0
const EPOCH_GROWTH := 1.05
const TIMER_EPSILON := 0.00000001
# Treasury: compounding base income and supplier imports. Gold mining is campaign/mining.gd.
# Units are produced by buildings (campaign/production.gd), not here.
const CREW_SECONDS := 8.0
var orders: Array[Dictionary] = []

var gold := 300.0
var income_per_minute := 25.0 # Base Gold income halved again (user, 2026-11-15).
var _epoch_remaining := EPOCH_SECONDS
var stockpiles := {
	"steel":0,"advanced_munitions":0,"semiconductor_chips":0,"fuel":0,
	"ammo_bullets":0,"ammo_shells":0,"ammo_rockets":0,
	"uas_small_isr":0,"uas_small_attack":0,"uas_medium_isr":0,"uas_medium_attack":0,
	"uas_large_isr":0,"uas_large_attack":0,
}

# Population (planning/population.md, 2026-11-24): Total Population and Working-Age pool per site.
# Growth enters Total Population (+20/min baseline, 2x when Subsidize Birthrate is active) and 50% of
# growth enters Working-Age, auto-refilling understaffed buildings before surplus accumulates.
const Data = preload("res://campaign/production_data.gd")
var population := float(Data.SETTINGS.get("population_start",300.0))
var working_age := float(Data.SETTINGS.get("population_working_start",150.0))
var subsidize_remaining := 0.0
var miners_bought := 0 # Miner Vehicles this side has purchased; sets the Miner price tier (Production.price).

func working_age_count() -> int:
	return floori(working_age+0.000001)

func war_population() -> int:
	return working_age_count()

func output_factor() -> float:
	return 1.0

func add_population(total_gain: float, production = null) -> void:
	if total_gain <= 0.0 or not is_finite(total_gain):
		return
	population += total_gain
	working_age += total_gain*0.5
	if production != null:
		production.refill_workers(self)

func spend_working_age(amount: int, production = null) -> bool:
	if amount < 0:
		return false
	var pool := working_age_count()
	var building_pool: int = production.staffed_workers() if production != null else 0
	if pool+building_pool < amount:
		return false
	var take := mini(pool,amount)
	working_age -= float(take)
	var shortfall := amount-take
	if shortfall > 0 and production != null:
		production.drain_workers(shortfall)
	return true

func refund_working_age(amount: int, production = null) -> void:
	working_age += float(maxi(0,amount))
	if production != null:
		production.refill_workers(self)

func spend_population(amount: int) -> bool:
	return spend_working_age(amount,null)

func refund_population(amount: int) -> void:
	refund_working_age(amount,null)

func subsidize_cost() -> float:
	return float(Data.SETTINGS.get("birthrate_subsidy_cost",200.0))

func subsidize_duration() -> float:
	return float(Data.SETTINGS.get("birthrate_subsidy_seconds",180.0))

func subsidize_error(production = null) -> String:
	if production != null and not production.has_operational("construction_center"):
		return "Needs an operational Construction Center"
	if subsidize_remaining > TIMER_EPSILON:
		return "Birthrate already subsidized (%ds)" % ceili(subsidize_remaining)
	if gold < subsidize_cost():
		return "Needs %dg" % ceili(subsidize_cost())
	return ""

func subsidize_birthrate(production = null) -> bool:
	if subsidize_error(production) != "" or not spend(subsidize_cost()):
		return false
	subsidize_remaining = subsidize_duration()
	return true

func step_population(delta: float, production = null) -> void:
	if delta <= 0.0 or not is_finite(delta):
		return
	var base_rate := maxf(0.0,float(Data.SETTINGS.get("population_growth",20.0)))
	var sub_time := minf(delta,subsidize_remaining) if subsidize_remaining > TIMER_EPSILON else 0.0
	if subsidize_remaining > 0.0:
		subsidize_remaining = maxf(0.0,subsidize_remaining-delta)
		if subsidize_remaining <= TIMER_EPSILON:
			subsidize_remaining = 0.0
	add_population(base_rate*(delta+sub_time)/60.0,production)

func spend(amount: float) -> bool:
	if not is_finite(amount) or amount < 0 or gold < amount:
		return false
	gold -= amount
	return true

func spend_stockpile(costs: Dictionary) -> bool:
	for resource: String in costs:
		if int(stockpiles.get(resource,0)) < int(costs[resource]):
			return false
	for resource: String in costs:
		stockpiles[resource] -= int(costs[resource])
	return true

func refund_stockpile(costs: Dictionary) -> void:
	for resource: String in costs:
		if stockpiles.has(resource):
			stockpiles[resource] += int(costs[resource])

func add_stock(resource: String, quantity: int) -> bool:
	if not stockpiles.has(resource) or quantity < 0:
		return false
	stockpiles[resource] += quantity
	return true

static func seed_starting_ammo(economy) -> void:
	if economy == null:
		return
	var defaults := {"ammo_bullets":9000.0,"ammo_shells":300.0,"ammo_rockets":1200.0}
	for good: String in Data.AMMO_GOODS:
		economy.stockpiles[good] = int(Data.SETTINGS.get("starting_" + good, defaults[good]))


func step(delta: float, production = null) -> void:
	if delta <= 0.0 or not is_finite(delta):
		return
	_accrue_income(delta)
	step_population(delta,production)


# Project 1 fronts start (user, 2026-11-28: a flat 10 g/min for now): each held forward outpost adds gold and
# population per minute. Two outposts add twice that.
func outpost_gold_rate() -> float:
	return float(Data.SETTINGS.get("outpost_gold",10.0))

func step_outposts(delta: float, held: int, production = null) -> void:
	if held <= 0 or delta <= 0.0 or not is_finite(delta):
		return
	gold += held*outpost_gold_rate()*delta/60.0
	add_population(held*float(Data.SETTINGS.get("outpost_population",10.0))*delta/60.0,production)

func _accrue_income(delta: float) -> void:
	var elapsed := delta
	while elapsed > 0.0:
		var segment := minf(elapsed, _epoch_remaining)
		gold += segment * income_per_minute / 60.0
		elapsed -= segment
		_epoch_remaining -= segment
		if _epoch_remaining <= TIMER_EPSILON:
			income_per_minute *= EPOCH_GROWTH
			_epoch_remaining = EPOCH_SECONDS

func import_vehicle(supplier) -> bool:
	if supplier.agreement == "":
		return false
	var terms: Dictionary = supplier.OFFERS[supplier.agreement]
	if not spend(terms.price):
		return false
	orders.append({"stage":"Transit", "remaining":float(terms.transit), "travel_time":float(terms.transit),
		"supplier_country":supplier.country})
	return true

func advance_imports(delta: float, road_closed: bool) -> int:
	if delta <= 0 or not is_finite(delta):
		return 0
	var ready := 0
	for i in range(orders.size()-1, -1, -1):
		var order := orders[i]
		var elapsed := delta
		if order.stage == "Transit":
			if road_closed:
				continue
			var travel := minf(order.remaining, elapsed)
			order.remaining -= travel
			elapsed -= travel
			if order.remaining > 0.000001:
				continue
			order.stage = "Crew training"
			order.remaining = CREW_SECONDS
		order.remaining -= elapsed
		if order.remaining <= 0.000001:
			orders.remove_at(i)
			ready += 1
	return ready

extends RefCounted

const Production = preload("res://campaign/production.gd")

# Fuel: discovered reservoirs feed wells through paid pipe networks into refinery-local tanks.
# Refineries turn CRUDE_PER_FUEL crude into one Fuel every
# FUEL_SECONDS into the shared Fuel stockpile (economy.stockpiles.fuel). Wells pump only while a Refinery
# is operational, and the tank holds TANK_PER_REFINERY crude per operational Refinery.
# Each vehicle formation burns a base 1 Fuel/min moving and 0.1 Fuel/min stationary, weighted by its fuel_scale. With no Fuel
# left, vehicles drive at EMPTY_SPEED of their speed (Forces.fuel_empty). Infantry and drones use none.
# Imports: the Embassy's Fuel Supplier at twice the normal unit price (campaign/diplomacy.gd).
# All numbers are first-pass values (Game Placeholders settings, see production_data.gd).
static var CRUDE_RATE := 0.5 # Crude per second per Well; one Well yields 6 Fuel/min.
static var CRUDE_PER_FUEL := 5.0
static var FUEL_SECONDS := 10.0/3.0 # One Refinery keeps up with three Wells (user, 2026-11-26).
static var FUEL_PER_MIN := 1.0
static var FUEL_IDLE_PER_MIN := 0.1
static var EMPTY_SPEED := 0.5
static var STARTING_FUEL := 100
const TANK_PER_REFINERY := 100.0
const OIL_WELL := "oil_well"
const REFINERY := "refinery"
const RATE_WINDOW := 60.0 # Seconds the displayed consumption rate averages over.

var crude := 0.0 # Aggregate of refinery-local tanks for display and diagnostics.
var burned_debt := 0.0 # Fuel burned but not yet taken from the whole-unit stockpile.
var fuel_made := 0
var fuel_burned := 0
var crude_pumped := 0.0
var burn_rate := 0.0 # Fuel per second, smoothed over RATE_WINDOW (for the HUD).

static func apply_settings(settings: Dictionary) -> void:
	CRUDE_RATE = settings.get("crude_rate",0.5)
	CRUDE_PER_FUEL = settings.get("crude_per_fuel",5.0)
	FUEL_SECONDS = settings.get("fuel_seconds",10.0/3.0)
	FUEL_PER_MIN = settings.get("fuel_per_min",1.0)
	FUEL_IDLE_PER_MIN = settings.get("fuel_idle_per_min",0.1)
	EMPTY_SPEED = settings.get("empty_fuel_speed",0.5)
	STARTING_FUEL = int(settings.get("starting_fuel",100.0))

func export_state() -> Dictionary:
	return {"crude":crude,"debt":burned_debt,"made":fuel_made,"burned":fuel_burned,"pumped":crude_pumped,"rate":burn_rate}

func import_state(state: Dictionary) -> void:
	crude = state.crude
	burned_debt = state.debt
	fuel_made = state.made
	fuel_burned = state.burned
	crude_pumped = state.pumped
	burn_rate = state.rate

static func _operational(production, kind: String) -> Array:
	return production.buildings.values().filter(func(b): return b.kind == kind and production.operational(b.id))

# Fuel per minute the operational Wells and Refineries can make (the lower of supply and capacity).
static func production_per_minute(production) -> float:
	var rate := 0.0
	for group: Dictionary in production.oil.components(production):
		var well_rate := 0.0
		for well: Dictionary in group.wells:
			if production.oil.remaining(production.oil.site_at(well.position)) > 0.0: well_rate += CRUDE_RATE*Production.staff_speed(well)
		var ref_rate := 0.0
		for refinery: Dictionary in group.refineries: ref_rate += Production.staff_speed(refinery)/FUEL_SECONDS
		rate += minf(well_rate/CRUDE_PER_FUEL,ref_rate)*60.0
	return rate

# Pump, refine, and burn weighted formation-seconds (time * each formation's Fuel/min rate).
# Returns true while Fuel is left.
func step(delta: float, production, economy, vehicle_seconds: float) -> bool:
	if delta <= 0.0 or not is_finite(delta):
		return int(economy.stockpiles.get("fuel",0)) > 0
	var refineries := _operational(production,REFINERY)
	for group: Dictionary in production.oil.components(production):
		var room := 0.0
		for refinery: Dictionary in group.refineries: room += maxf(0.0,TANK_PER_REFINERY-float(refinery.get("crude",0.0)))
		var well_supply := 0.0
		var draws: Array = [] # [reservoir, crude this Well can lift this tick]
		for well: Dictionary in group.wells:
			var reservoir: Dictionary = production.oil.site_at(well.position)
			var lift := minf(CRUDE_RATE*Production.staff_speed(well)*delta,production.oil.remaining(reservoir))
			draws.append([reservoir,lift])
			well_supply += lift
		var pumped := minf(room,well_supply)
		if room <= 0.0 or well_supply <= 0.0: continue
		for draw: Array in draws:
			var left: float = production.oil.remaining(draw[0])-draw[1]*pumped/well_supply
			draw[0]["amount"] = left if left > 0.000001 else 0.0
		for refinery: Dictionary in group.refineries:
			var share := maxf(0.0,TANK_PER_REFINERY-float(refinery.get("crude",0.0)))/room
			refinery["crude"] = float(refinery.get("crude",0.0))+pumped*share
		crude_pumped += pumped
	crude = 0.0
	for refinery: Dictionary in refineries:
		var stored := float(refinery.get("crude",0.0))
		if stored < CRUDE_PER_FUEL - 0.000001:
			refinery["refining"] = 0.0
			crude += stored
			continue
		refinery["refining"] = refinery.get("refining",0.0)+delta*Production.staff_speed(refinery)
		if refinery.refining >= FUEL_SECONDS - 0.000001:
			refinery.refining = maxf(0.0,refinery.refining-FUEL_SECONDS) # Keep the part-tick so the rate holds.
			stored -= CRUDE_PER_FUEL
			economy.add_stock("fuel",1)
			fuel_made += 1
		refinery["crude"] = stored
		crude += stored
	var burn := maxf(0.0,vehicle_seconds)/60.0
	burned_debt += burn
	burn_rate += (burn/delta-burn_rate)*minf(1.0,delta/RATE_WINDOW)
	while burned_debt >= 1.0 - 0.00000001 and int(economy.stockpiles.get("fuel",0)) > 0:
		burned_debt = maxf(0.0,burned_debt-1.0)
		economy.stockpiles.fuel -= 1
		fuel_burned += 1
	if int(economy.stockpiles.get("fuel",0)) <= 0:
		burned_debt = minf(burned_debt,1.0) # Driving on empty runs no tab.
		return false
	return true

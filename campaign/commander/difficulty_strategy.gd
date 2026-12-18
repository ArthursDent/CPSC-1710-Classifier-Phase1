extends "res://campaign/commander/fronts_strategy.gd"

const HardOil = preload("res://campaign/commander/hard_oil.gd")
const Fuel = preload("res://campaign/fuel.gd")

# Side jobs share a limit and always leave three formations at staging.
const CORE := 3
const SIDE_JOBS := 2
const UNIT_RESERVE := 150.0
const REGROUP_LIMIT := 90.0
const STALL_LIMIT := 120.0
const CONSOLIDATE_TIME := 30.0
# Hard defend-then-counter posture (user 2026-11-30). Experimental thresholds.
const OPENING := ["barracks","gold_mine","vehicle_factory"] # Built before outposts are secure; all other buildings wait.
const POST_HP := 900.0 # Standing force per held outpost (about three formations) before technology or ordinary attacks.
const QUIET_POST_HP := 450.0 # Reduced standing force at a quiet fortified outpost so surplus troops join waves.
const RUSH_POST_HP := 600.0 # Lower standing force for rush personalities on Hard to keep tempo.
const THREAT_HP := 300.0 # Extra standing force per enemy formation currently seen at that outpost.
const POST_CAP := 1800.0
const DEFENCE_RADIUS := 150.0 # A posted unit within this of its outpost counts as present.
const THREAT_RADIUS := 150.0 # Enemy formations within this of a held outpost are an attack on it.
const BREAK_MIN := 2.0 # Health-weighted enemy formations that make an attack (Easy rush waves are three).
const BREAK_FRACTION := 0.34 # The attack has broken when presence falls to this fraction of its peak.
const COUNTER_WINDOW := 120.0 # Counter-attack within this of the attack's peak.
const COUNTER_ODDS := 1.0 # Relaxed from the strategy's 2:1 because the enemy has just spent its wave.
const LANE_RADIUS := 250.0 # Unposted troops this near the broken outpost join its counter-attack.
const QUIET_TIME := 120.0 # Ordinary attacks wait this long after the last real attack on an outpost.
const PREP_MIN := 10.0 # Preparation fire lasts at least this long once it has started.
const PREP_LIMIT := 45.0 # Bounded wait for preparation fire once a gun is in range (or there are no guns).
const STATION_SLACK := 10.0 # A party member this close to its station is not re-ordered.
const PREP_TRAVEL := 480.0 # Outer bound including the guns' drive up.
const ODDS_RELAX_TIME := 120.0 # Relax 2:1 odds gate to 1:1 after waiting this long with a full wave.
const ODDS_BYPASS_TIME := 180.0 # Bypass odds gate after waiting this long with a full wave.
const FLANK_WAIT_LIMIT := 45.0 # Max seconds unloaded flank infantry wait for a preparing ground wave.
const DEFAULT_FLAGS := {
	"active_defense": true,
	"relaxed_gates": true,
	"tempo_economy": true,
	"strategy_boosts": true,
	"multi_map_starts": true,
}
var flags := DEFAULT_FLAGS.duplicate()
var _cc_map := false
var _two_site_map := false
var flank_wait_since := -1.0
var posts := {} # unit -> hold id: the standing force at each held outpost
var threats := {} # hold id -> {peak, peak_at, last_seen}
var prep := {} # A committed preparation: {target, since, ready, fired, ammo, guns, escort, spotter}
var posture := {"secure":true,"threatened":false,"quiet":true} # Recomputed by decide() from each observation.
var lifecycle := {"regroup_since":-1.0,"stall_since":-1.0,"stall_target":"","response_at":-1000.0,"response":"","readiness":{},"capture":{},"garrisons":{}}
var defenders := {} # unit -> site
var raid_ids: Array = []
var raid_until := 0.0
var raid_next := 180.0
var raid_strength := 0.0
var raid_reached := false
var recon_at := -1000.0
var recon_id := ""
var recon_target := ""
var recon_complete := -1000.0
var attack_wait := -1.0
var expansion_guard := ""
var mine_project := {}
var mine_next := 0.0
var developed := false
var construction_fund := 0.0
var construction_kind := ""
# Hard on CC maps whose saves (supplier fee/import, unaffordable mix gap) buy no unit for SAVE_TIMEOUT s spends
# one decision on affordable mix units, so the army still grows (Two-site Gate 1, 2026-12-02).
const SAVE_TIMEOUT := 60.0
var last_mix_buy := 0.0
var _save_now := 0.0
var operation := {}
var isr_operator := ""
var isr_drone := ""
var isr_objective := ""
var isr_task := ""
var isr_flight := ""
var isr_seen_at := -1000.0
var counters := {"hub_raids":0,"hub_arrivals":0,"hub_damage_seen":0,"mine_orders":0,"works_orders":0,"exports":0,"recon":0,"recon_completed":0,"combined_attacks":0,"isr_launch_orders":0,"isr_observed":0,
	"counter_attacks":0,"counter_skipped":0,"prep_started":0,"prep_fired":0,"prep_timeouts":0,"prep_aborted":0,"prep_fallback":0,"insecure_decisions":0,"posts_ordered":0,
	"posts_shifted":0,"posts_released":0,"home_recalls":0,"odds_bypassed":0,"second_producers":0}

func _init(settings: Dictionary = {}) -> void:
	super(settings)
	difficulty = str(settings.get("difficulty","medium"))
	flags.merge(settings.get("flags",{}),true)
	personality.engineers = maxi(int(personality.get("engineers",0)),1)
	if difficulty == "hard":
		if not (_flag("tempo_economy") and personality.get("rush",false)):
			personality.miners = maxi(int(personality.miners),3)
		# A stronger version of the same strategy: one more purchase each decision, same mix.
		personality.builds = int(personality.get("builds",BUILDS_PER_DECISION))+1

func _flag(name: String) -> bool:
	return bool(flags.get(name,false))

# Only strategies whose own mix uses Steel develop the Iron Mine/Steel Mill chain on Hard.
func _needs_steel() -> bool:
	for product: String in personality.mix:
		var spec: Dictionary = Data.PRODUCTS.get(product,{})
		if spec.is_empty() or float(personality.mix[product]) <= 0.0: continue
		for building: String in spec.get("buildings",[spec.get("building","")]):
			if Orders.Diplomacy.production_inputs(building,product).has("steel"): return true
	return false

func _opening_miners(seen: Dictionary) -> bool:
	if difficulty != "hard": return false
	if _flag("tempo_economy") and personality.get("rush",false): return false
	if _flag("multi_map_starts"):
		if _cc_map and float(seen.time) >= 90.0: return false
		var living_miners: int = seen.own.units.filter(func(u): return u.get("kind","") == "miner" or u.get("product","") == "miner").size()
		if living_miners >= (2 if _cc_map else 3): return false
	var target_miners: int = mini(2,int(personality.get("miners",2))) if _flag("tempo_economy") else 2
	return int(seen.own.economy.get("mining",{}).get("miners_bought",2)) < target_miners

func _needs_operator(seen: Dictionary) -> bool:
	return difficulty == "hard" and seen.own.economy.get("uav_factories",[]).any(func(f): return f.operational) and seen.own.economy.buildings.any(func(b): return b.kind == "barracks" and b.build_remaining <= 0.0) and not seen.own.units.any(func(u): return u.get("has_drone",false)) and not seen.own.economy.buildings.any(func(b): return b.queue.any(func(q): return q.product == "drone_infantry"))

func _ground(seen: Dictionary) -> Array:
	return seen.own.units.filter(func(u): return u.role == "combat" and not u.get("aircraft",false) and not u.get("has_drone",false) and u.product != "s300" and not _hauls_mortar(u))

func _spares(seen: Dictionary) -> Array:
	var reserved := _lift_reserve(seen)
	var party := _party()
	return _ground(seen).filter(func(u): return not party.has(u.id) and not defenders.has(u.id) and not posts.has(u.id) and not lifecycle.garrisons.has(u.id) and u.id != expansion_guard and not wave.has(u.id) and not raid_ids.has(u.id) and u.id != recon_id and not reserved.has(u.id) and not _boarding.has(u.id) and u.position.distance_to(seen.home) <= HOME_RADIUS and not (u.order.get("status","") == "accepted" and u.order.get("type","") in ["attack_objective","scout_area","withdraw"]))

func _safe(at: Vector2, seen: Dictionary) -> bool:
	return not seen.reports.any(func(r): return r.type == "unit" and float(r.get("age",0.0)) < 60.0 and r.position.distance_to(at) < 100.0)

func _behind(at: Vector2, seen: Dictionary) -> bool:
	var sign_x := 1.0 if seen.side == "blue" else -1.0
	return seen.holds.any(func(h): return sign_x*(h.position.x-at.x) >= 25.0)

func _processor(kind: String, seen: Dictionary) -> bool:
	var processor: String = {"gold_mine":"gold_mine","iron_mine":"steel_mill","rare_earth_mine":"chip_factory"}[kind]
	return seen.own.economy.buildings.any(func(b): return b.kind == processor and b.build_remaining <= 0.0 and b.hp > 0.0)

func _plan(include_locked := false) -> Array:
	var plan := super()
	# Hard keeps the strategy's own buildings; it adds the Steel chain only where its mix uses Steel.
	# On CC maps, strategies that already import Steel via Embassy skip building a redundant Iron Mine/Steel Mill chain.
	var cc_imports_steel: bool = _cc_map and _flag("multi_map_starts") and not personality.get("trade",{}).is_empty()
	if (developed or include_locked) and (difficulty != "hard" or (_needs_steel() and not cc_imports_steel)):
		for kind: String in ["iron_mine","steel_mill"]:
			if not plan.has(kind): plan.append(kind)
	if not include_locked and difficulty == "hard" and not posture.secure: plan = plan.filter(func(k): return k in OPENING)
	return plan

func _development(seen: Dictionary) -> void:
	if _opening_miners(seen): return
	if difficulty == "hard":
		if not posture.secure or developed or _ground(seen).size() < 6: return
		developed = true
		if _needs_steel() and personality.get("trade",{}).is_empty() and not personality.get("air",false): personality.trade = {"supplier":"steel","batch":4}
		return
	# Medium develops only after the opening fight; earlier, Steel tech starved its army against Easy (Gate 1, 2026-12-01).
	if _ground(seen).size() >= 6 and (not _cc_map or (float(seen.time) >= 300.0 and float(seen.own.economy.gold) >= 600.0)):
		developed = true
		personality.miners = maxi(int(personality.miners),3)
		# Like Hard, air (and drone) strategies skip the Steel trade: saving for it starved their own units on Fronts.
		if not personality.get("air",false) and personality.get("focus","") != "drones":
			personality.trade = {"supplier":"steel","batch":4}
			personality.mix["bradley"] = maxf(float(personality.mix.get("bradley",0)),1.0)

func _choose_mine(seen: Dictionary) -> Dictionary:
	if not developed or seen.time < mine_next or float(seen.own.economy.gold) < 400.0: return {}
	if seen.own.economy.buildings.any(func(b): return b.build_remaining > 0.0): return {}
	if _plan().any(func(k): return not seen.own.economy.buildings.any(func(b): return b.kind == k)): return {}
	if not seen.own.units.any(func(u): return u.role == "builder" and not u.moving and u.order.get("status","") != "accepted"): return {}
	var contested := {}
	for item: Dictionary in seen.own.economy.structures:
		if item.kind not in ["gold_mine","iron_mine","rare_earth_mine"] or item.error != "" or not _processor(item.kind,seen): continue
		if seen.own.economy.buildings.filter(func(b): return b.kind == item.kind).size() >= (3 if difficulty == "hard" else 2): continue
		if float(seen.own.economy.gold) < float(item.cost)+UNIT_RESERVE: continue
		for site: Dictionary in item.get("sites",[]):
			if not _safe(site.position,seen): continue
			var project := {"site":site.id,"kind":item.kind,"position":site.position,"cost":float(item.cost),"since":seen.time}
			if _behind(site.position,seen): return project
			if difficulty == "hard" and contested.is_empty() and _spares(seen).size() > CORE and _ground(seen).size() >= 8: contested = project
	return contested

func _update_mine(seen: Dictionary) -> void:
	if mine_project.is_empty():
		mine_project = _choose_mine(seen)
		return
	var buildings: Array = seen.own.economy.buildings.filter(func(b): return b.kind == mine_project.kind and b.position.distance_to(mine_project.position) < 2.0)
	var finished: bool = not buildings.is_empty() and buildings[0].build_remaining <= 0.0
	var offered: bool = seen.own.economy.structures.any(func(item): return item.kind == mine_project.kind and item.get("sites",[]).any(func(s): return s.id == mine_project.site))
	var invalid: bool = not _safe(mine_project.position,seen) or not _processor(mine_project.kind,seen) or (buildings.is_empty() and (not offered or float(seen.own.economy.gold) < float(mine_project.cost)+UNIT_RESERVE))
	if finished or invalid or float(seen.time)-float(mine_project.since) > 180.0:
		mine_project.clear()
		mine_next = float(seen.time)+60.0

func _structures(seen: Dictionary, budget: Array, notes: Array) -> Array:
	if _opening_miners(seen) and seen.own.economy.buildings.any(func(b): return b.kind == "gold_mine" and b.build_remaining <= 0.0): return []
	if _needs_operator(seen): return []
	# Optional infrastructure cannot spend the last recruitment payment or stop recruitment while saving.
	var opening: bool = ["barracks","gold_mine","vehicle_factory"].any(func(k): return not seen.own.economy.buildings.any(func(b): return b.kind == k))
	var cc_direct: bool = _cc_map and _flag("multi_map_starts")
	# Medium spends like Easy: the reserve and investment ring-fence hoarded gold and starved its army (Gate 1, 2026-12-02).
	var reserve: float = 0.0 if (opening or cc_direct or difficulty != "hard") else UNIT_RESERVE
	var available := [maxf(0.0,float(budget[0])-reserve)]
	var out := super(seen,available,notes)
	# Below Hard the base class's saving for the next planned building stands (Hard ring-fences its own fund below).
	if opening or cc_direct or difficulty != "hard" or not out.is_empty(): budget[0] = available[0]+reserve
	if not out.is_empty():
		construction_fund = 0.0
		construction_kind = ""
		return out
	if opening: return []
	var next := {}
	for kind: String in _plan():
		if seen.own.economy.buildings.any(func(b): return b.kind == kind): continue
		var offered: Array = seen.own.economy.structures.filter(func(item): return item.kind == kind)
		if not offered.is_empty(): next = offered[0]
		break
	if not next.is_empty():
		if not cc_direct and difficulty == "hard":
			_save_investment(str(next.kind),float(next.cost),budget)
		return []
	if difficulty == "hard" and not cc_direct and posture.secure and developed and seen.own.units.any(func(u): return u.get("has_drone",false)):
		var oil_budget := [maxf(0.0,float(budget[0])-UNIT_RESERVE)]
		var oil_orders: Array = HardOil.orders(seen,oil_budget,notes)
		if not oil_orders.is_empty():
			budget[0] = oil_budget[0]+UNIT_RESERVE
			construction_fund = 0.0
			construction_kind = ""
			return oil_orders
		var oil_goal: Dictionary = HardOil.goal(seen)
		if not oil_goal.is_empty():
			_save_investment(str(oil_goal.key),float(oil_goal.cost),budget)
			return []
	construction_fund = 0.0
	construction_kind = ""
	if _flag("tempo_economy") and difficulty == "hard" and posture.secure and float(seen.time) >= QUIET_TIME and float(seen.own.economy.gold) >= 600.0 and float(seen.own.economy.get("population",{}).get("working_age",100.0)) >= 40.0 and not seen.own.economy.buildings.any(func(b): return b.build_remaining > 0.0):
		var free_dozers: Array = seen.own.units.filter(func(u): return u.role == "builder" and not u.moving and u.order.get("status","") != "accepted")
		if not free_dozers.is_empty():
			var limits: Array = seen.own.economy.get("production_limits",[])
			for kind: String in ["barracks","vehicle_factory"]:
				var owned_count: int = seen.own.economy.buildings.filter(func(b): return b.kind == kind).size()
				if owned_count < 1 or owned_count >= 2: continue
				var matching: Array = limits.filter(func(f): return f.kind == kind and f.operational)
				if matching.is_empty() or not matching.all(func(f): return int(f.slots) <= 1): continue
				var offers: Array = seen.own.economy.structures.filter(func(item): return item.kind == kind and item.error == "")
				if offers.is_empty() or budget[0] < float(offers[0].cost)+UNIT_RESERVE+150.0: continue
				budget[0] -= float(offers[0].cost)
				counters.second_producers += 1
				return [{"type":"build_structure","units":[free_dozers[0].id],"kind":kind}]
	if mine_project.is_empty(): return []
	if seen.own.economy.buildings.any(func(b): return b.build_remaining > 0.0): return []
	var dozers: Array = seen.own.units.filter(func(u): return u.role == "builder" and not u.moving and u.order.get("status","") != "accepted")
	if dozers.is_empty() or budget[0] < float(mine_project.cost)+UNIT_RESERVE: return []
	if not _behind(mine_project.position,seen):
		if expansion_guard == "" or not seen.own.units.any(func(u): return u.id == expansion_guard and u.position.distance_to(mine_project.position) < 45.0):
			budget[0] -= float(mine_project.cost)
			return []
	budget[0] -= float(mine_project.cost)
	counters.mine_orders += 1
	return [{"type":"build_structure","units":[dozers[0].id],"kind":mine_project.kind,"site":mine_project.site}]

# Medium ring-fences gold for a Vehicle Factory level its mix needs, once gold is the only thing missing.
func _save_upgrade(factory: Dictionary, stock: Dictionary, budget: Array) -> void:
	if difficulty != "medium" or not str(factory.upgrade_error).begins_with("Needs ") or not str(factory.upgrade_error).ends_with("g"): return
	var materials: Dictionary = factory.get("materials",{})
	if int(stock.get("steel",0)) < int(materials.get("steel",0)) or int(stock.get("semiconductor_chips",0)) < int(materials.get("semiconductor_chips",0)): return
	_save_investment("vehicle_factory_upgrade",float(factory.upgrade_cost),budget)

func _save_investment(key: String, cost: float, budget: Array) -> void:
	if construction_kind != key: construction_fund = 0.0
	construction_kind = key
	# Ring-fence half of unreserved gold so recruitment cannot consume the whole investment fund.
	construction_fund = minf(cost+UNIT_RESERVE,minf(float(budget[0]),construction_fund+0.5*maxf(0.0,float(budget[0])-construction_fund)))
	budget[0] -= construction_fund

func _works(seen: Dictionary, budget: Array, _notes: Array) -> Array:
	if _opening_miners(seen) or _needs_operator(seen): return []
	var engineers: Array = seen.own.units.filter(func(u): return u.role == "engineer" and not (u.order.get("type","") == "build_work" and u.order.get("status","") == "accepted"))
	if engineers.is_empty(): return []
	if difficulty == "hard":
		# Fortify every held outpost's bunker first, without waiting for a spare assault core.
		var busy := {}
		for unit: Dictionary in seen.own.units:
			if unit.role == "engineer" and unit.order.get("type","") == "build_work" and unit.order.get("status","") == "accepted": busy[str(unit.order.get("target",""))] = true
		for site: Dictionary in seen.own.sites:
			if site.get("forward",false) or site.state == "built" or not site.get("eligible",false) or busy.has("site:"+site.id): continue
			if site.state == "empty" and not _safe(site.position,seen): continue
			var cost: float = 0.0 if site.state == "under_way" else float(Data.WORKS[site.works[0]].cost)
			if budget[0] < cost: continue
			engineers.sort_custom(func(a,b): return a.position.distance_to(site.position) < b.position.distance_to(site.position))
			budget[0] -= cost
			counters.works_orders += 1
			return [{"type":"build_work","units":[engineers[0].id],"site":site.id,"work":site.works[0]}]
	if _spares(seen).size() < CORE or budget[0] < UNIT_RESERVE+100.0: return []
	# Only construct the one position allocated to a distinct defender; no empty trench chain.
	for site: Dictionary in seen.own.sites:
		if not defenders.values().has(site.id) or site.state == "built" or not site.get("eligible",false) or not _safe(site.position,seen): continue
		var cost: float = 0.0 if site.state == "under_way" else preload("res://campaign/production.gd").work_cost(site.works[0])
		if budget[0] < cost+UNIT_RESERVE: continue
		budget[0] -= cost
		counters.works_orders += 1
		return [{"type":"build_work","units":[engineers[0].id],"site":site.id,"work":site.works[0]}]
	return []

func _trade(seen: Dictionary, budget: Array, notes: Array) -> Array:
	if _opening_miners(seen) or _needs_operator(seen): return []
	# Factory ISR output needs the same paid supplier meeting as player production.
	if difficulty == "hard" and seen.own.economy.get("trade",{}).get("embassy",false) and seen.own.economy.get("uav_factories",[]).any(func(f): return f.operational):
		for supplier: Dictionary in seen.own.economy.trade.suppliers:
			if supplier.supplier == "uas" and not supplier.agreed and budget[0] >= float(supplier.meeting_fee)+50.0:
				budget[0] -= float(supplier.meeting_fee)
				return [{"type":"trade","action":"negotiate","supplier":"uas"}]
	var before: float = budget[0]
	# Medium: an operating Steel Mill replaces Steel imports, so it neither imports nor saves for them.
	var plan: Dictionary = personality.get("trade",{})
	var milled: bool = difficulty == "medium" and plan.get("supplier","") == "steel" \
		and seen.own.economy.buildings.any(func(b): return b.kind == "steel_mill" and float(b.build_remaining) <= 0.0)
	if milled: personality.trade = {"supplier":"","batch":0} # Hidden for this call; non-empty so no other plan replaces it.
	var out := super(seen,budget,notes)
	if milled: personality.trade = plan
	# The base saves for the next supplier fee/import by zeroing the budget.
	if _stalled(float(seen.time)) and out.is_empty() and budget[0] == 0.0: budget[0] = before
	if difficulty != "hard" or not out.is_empty() or not posture.secure: return out
	var trade: Dictionary = seen.own.economy.trade
	if not trade.embassy or trade.idle_trucks < 1: return out
	var reserve := {}
	# Queues have paid their inputs; retain replacements plus one further production round.
	for building: Dictionary in seen.own.economy.buildings:
		for queued: Dictionary in building.queue:
			if queued.product == "upgrade": continue # Upgrades paid their materials when ordered.
			var inputs := Orders.Diplomacy.production_inputs(building.kind,queued.product)
			for good: String in inputs: reserve[good] = int(reserve.get(good,30))+int(inputs[good])
	for item: Dictionary in seen.own.economy.get("catalogue",[]):
		if not personality.mix.has(item.product): continue
		for good: String in item.get("materials",{}): reserve[good] = int(reserve.get(good,30))+int(item.materials[good])
	for supplier: Dictionary in trade.suppliers:
		var minimum: int = _fuel_reserve(seen) if supplier.supplier == "fuel" else int(reserve.get(supplier.supplier,30))
		if supplier.export_prices.is_empty() or int(supplier.in_transit) > 0 or int(supplier.free_stock) < minimum+10: continue
		if not supplier.export_agreed:
			if budget[0] >= float(supplier.export_fee)+UNIT_RESERVE:
				budget[0] -= float(supplier.export_fee)
				return [{"type":"trade","action":"negotiate_export","supplier":supplier.supplier}]
		elif float(seen.time) >= float(personality.get("export_next",0.0)):
			personality.export_next = float(seen.time)+60.0
			counters.exports += 1
			return [{"type":"trade","action":"export","supplier":supplier.supplier,"quantity":10}]
	return out

func _fuel_weight(product: String) -> float:
	var spec: Dictionary = Data.PRODUCTS.get(product,{})
	if spec.get("sim",{}).get("kind","") not in ["technical","armored_car","105mm","M777","large_drone"]: return 0.0
	return float(spec.get("fuel_scale",1.0))

func _fuel_reserve(seen: Dictionary) -> int:
	var reserve := 0.0
	for unit: Dictionary in seen.own.units:
		var weight := _fuel_weight(unit.product)
		reserve += weight*5.0*Fuel.FUEL_PER_MIN
		# Planned air sorties and dispatched raids get two extra minutes beyond normal operations.
		if unit.get("aircraft",false) or raid_ids.has(unit.id): reserve += weight*2.0*Fuel.FUEL_PER_MIN
	for building: Dictionary in seen.own.economy.buildings:
		for item: Dictionary in building.queue: reserve += _fuel_weight(item.product)*5.0*Fuel.FUEL_PER_MIN
	return maxi(40,ceili(reserve))

func _builds(seen: Dictionary, actions: Dictionary, budget: Array, notes: Array) -> Array:
	if _opening_miners(seen):
		var bought: int = int(seen.own.economy.mining.miners_bought)
		var prices: Array = seen.own.economy.mining.miner_prices
		var out := []
		if not actions.orders.any(func(o): return o.type == "build_unit" and o.products.any(func(p): return p.product == "miner")): return []
		for index in range(bought,2):
			var price: float = prices[index]
			if budget[0] < price: break
			budget[0] -= price
			out.append({"type":"build_unit","product":"miner"})
		return _limit_builds(out,seen)
	var out := []
	if _needs_operator(seen):
		for offer: Dictionary in actions.orders:
			if offer.type != "build_unit": continue
			for product: Dictionary in offer.products:
				if product.product == "drone_infantry" and budget[0] >= float(product.cost.gold):
					budget[0] -= float(product.cost.gold)
					out.append({"type":"build_unit","product":"drone_infantry"})
		# Save the first operator payment instead of spending it on cheaper mix units.
		return _limit_builds(out,seen)
	var prev_engineers: int = int(personality.get("engineers",0))
	if difficulty != "easy" and _flag("multi_map_starts") and seen.own.sites.is_empty():
		personality.engineers = 0
	_save_now = float(seen.time)
	var prev_mix_buy := last_mix_buy
	out.append_array(super(seen,actions,budget,notes))
	personality.engineers = prev_engineers
	out = _limit_builds(out,seen)
	out = _keep_workers(out,seen)
	if out.any(func(o): return personality.mix.has(o.product)): last_mix_buy = float(seen.time)
	else: last_mix_buy = prev_mix_buy
	return out

func _stalled(now: float) -> bool:
	return difficulty == "hard" and _cc_map and _two_site_map and now-last_mix_buy >= SAVE_TIMEOUT

func _keep_workers(out: Array, seen: Dictionary) -> Array:
	# Keep 20 working-age workers in reserve while any planned tech building is still unbuilt.
	if difficulty == "hard" and not (_cc_map and _flag("multi_map_starts") and _ground(seen).size() < 6) and _plan(true).any(func(k): return not seen.own.economy.buildings.any(func(b): return b.kind == k)):
		var reserve_wa: int = int(seen.own.economy.get("population",{}).get("working_age",100))-20
		var kept := []
		for order: Dictionary in out:
			var crew: int = int(Data.PRODUCTS.get(order.product,{}).get("personnel",0))
			if reserve_wa < crew: continue
			reserve_wa -= crew
			kept.append(order)
		return kept
	return out

func _gap(counts: Dictionary, legal: Dictionary, waiting: Dictionary) -> String:
	var choice := super(counts,legal,waiting)
	if choice == "" or legal.has(choice) or not _stalled(_save_now): return choice
	var filler := super(counts,legal,{}) # Only items it can buy now; the other gaps are just as unaffordable.
	if filler == "": return choice
	last_mix_buy = _save_now # Buy at most one filler per stalled decision instead of draining all build slots.
	return filler

func _drones(seen: Dictionary, notes: Array) -> Array:
	var out := super(seen,notes)
	if difficulty != "hard" or (_cc_map and _flag("multi_map_starts")): return out
	return out.filter(func(o): return o.get("role","") != "isr" and not o.get("units",[]).has(isr_operator))

func _research(seen: Dictionary, budget: Array, notes: Array, planned: Array) -> Array:
	return [] if _opening_miners(seen) else super(seen,budget,notes,planned)

func _garrison(_seen: Dictionary, _garrisoned: Dictionary, _notes: Array) -> Array:
	return [] # Allocation below owns all new sites, including recall of obsolete assignments.

# Optional jobs may use only strength above a complete assault, including an active wave.
func _can_spare(pool: Array, taken: Array, seen: Dictionary) -> bool:
	var available: float = pool.filter(func(u): return not taken.has(u.id) and u.position.distance_to(seen.home) <= HOME_RADIUS).reduce(func(hp,u): return hp+u.hp,0.0)
	if phase == "attacking": available += seen.own.units.filter(func(u): return wave.has(u.id)).reduce(func(hp,u): return hp+u.hp,0.0)
	return available >= float(personality.attack_at)

func _core_count(pool: Array, seen: Dictionary) -> int:
	return pool.filter(func(u): return u.position.distance_to(seen.home) <= HOME_RADIUS).size()+seen.own.units.filter(func(u): return phase == "attacking" and wave.has(u.id) and u.hp > 0.0).size()

# Ground combat units with no current assignment (posted units included; callers filter them).
func _free(seen: Dictionary) -> Array:
	var reserved := _lift_reserve(seen)
	var party := _party()
	return _ground(seen).filter(func(u): return not party.has(u.id) and not defenders.has(u.id) and not lifecycle.garrisons.has(u.id) and u.id != expansion_guard and not wave.has(u.id) and not raid_ids.has(u.id) and u.id != recon_id and not reserved.has(u.id) and not _boarding.has(u.id) and not (u.order.get("status","") == "accepted" and u.order.get("type","") in ["attack_objective","scout_area"]))

# The standing force at a held outpost: its posted units, bunker/trench defenders and capture garrisons.
func _hold_strength(hold: Dictionary, seen: Dictionary, present: bool) -> float:
	var total := 0.0
	for unit: Dictionary in seen.own.units:
		var mine: bool = posts.get(unit.id,"") == hold.id or str(defenders.get(unit.id,"")).begins_with(hold.id+":") or lifecycle.garrisons.get(unit.id,"") == hold.id
		if mine and (not present or unit.position.distance_to(hold.position) <= DEFENCE_RADIUS): total += float(unit.hp)
	return total

# Health-weighted enemy formations currently in sight at a point.
func _enemy_near(at: Vector2, seen: Dictionary) -> float:
	var total := 0.0
	for report: Dictionary in seen.reports:
		if report.get("type","") != "unit" or report.get("kind","") in UNCOUNTED or report.get("uav",false) or not seen.contacts.has(report.get("id","")): continue
		if report.position.distance_to(at) <= THREAT_RADIUS: total += float(report.get("hp_fraction",1.0))
	return total

func _effective_holds(seen: Dictionary) -> Array:
	if not seen.get("outposts",[]).is_empty(): return seen.holds
	if _flag("multi_map_starts"): return [{"id":"home","position":seen.home}]
	return []

func _hold_need(hold: Dictionary, seen: Dictionary) -> float:
	var near := _enemy_near(hold.position,seen)
	if hold.id == "home":
		return 0.0 if near < 1.0 else minf(POST_CAP,POST_HP+THREAT_HP*near)
	var base_hp: float = RUSH_POST_HP if difficulty == "hard" and personality.get("rush",false) else POST_HP
	if _flag("relaxed_gates") and near < 0.5 and float(seen.time) >= QUIET_TIME:
		var entry: Dictionary = threats.get(hold.id,{})
		var hold_quiet: bool = entry.is_empty() or float(seen.time)-float(entry.get("last_seen",-1000.0)) >= QUIET_TIME
		var has_bunker_guard: bool = defenders.values().any(func(site): return str(site).begins_with(hold.id+":"))
		if hold_quiet and has_bunker_guard: base_hp = QUIET_POST_HP
	return minf(POST_CAP,base_hp+THREAT_HP*near)

# Track each held outpost's current attack (peak strength and when it was last seen) and the resulting posture.
func _watch(seen: Dictionary) -> void:
	var holds := _effective_holds(seen)
	var now_threat := false
	for hold: Dictionary in holds:
		var near := _enemy_near(hold.position,seen)
		var entry: Dictionary = threats.get(hold.id,{"peak":0.0,"peak_at":-1000.0,"last_seen":-1000.0})
		if near > 0.0: entry.last_seen = float(seen.time)
		if near > float(entry.peak):
			entry.peak = near
			entry.peak_at = float(seen.time)
		elif float(seen.time)-float(entry.last_seen) > COUNTER_WINDOW: entry.peak = 0.0
		threats[hold.id] = entry
		if near >= 1.0: now_threat = true
	for id: String in threats.keys():
		if not holds.any(func(h): return h.id == id): threats.erase(id)
	posture.threatened = now_threat
	posture.quiet = threats.values().all(func(t): return float(t.peak) < BREAK_MIN or float(seen.time)-float(t.last_seen) >= QUIET_TIME)
	posture.secure = _secure(seen)
	if not posture.secure: counters.insecure_decisions += 1

func _uses_outpost_victory(seen: Dictionary) -> bool:
	return seen.get("win_rule","construction_center" if seen.get("outposts",[]).is_empty() else "outposts") == "outposts"

# Secure: both home outposts defended on Fronts, or no active threat on a Construction Center map.
func _secure(seen: Dictionary) -> bool:
	if not _uses_outpost_victory(seen): return not posture.threatened if _flag("multi_map_starts") else true
	if seen.holds.size() < 2: return false
	return _holds_defended(seen)

func _holds_defended(seen: Dictionary) -> bool:
	for hold: Dictionary in seen.holds:
		if seen.own.sites.any(func(s): return s.id == hold.id+":0" and s.state != "built"): return false
		var req: float = _hold_need(hold,seen) if (_flag("relaxed_gates") or _flag("strategy_boosts")) else POST_HP
		if _hold_strength(hold,seen,true) < minf(POST_HP,req): return false
	return true

# Recover a home point without treating the missing point as an unmet garrison requirement.
func _recovery_target(seen: Dictionary) -> String:
	if difficulty != "hard" or not _uses_outpost_victory(seen) or seen.holds.size() != 1: return ""
	for objective: Dictionary in seen.objectives:
		if str(objective.id).begins_with("outpost:"+str(seen.side)+"_"): return str(objective.id)
	return ""

# Keep a standing force at every held outpost, larger while an attack is in sight there.
func _post(seen: Dictionary) -> Array:
	var out := []
	var alive := {}
	for unit: Dictionary in seen.own.units: alive[unit.id] = unit
	var holds := _effective_holds(seen)
	for id: String in posts.keys():
		if not alive.has(id) or not holds.any(func(h): return h.id == posts[id]) or wave.has(id) or defenders.has(id) or raid_ids.has(id) or id == recon_id or lifecycle.garrisons.has(id): posts.erase(id)
	var free: Array = _free(seen).filter(func(u): return not posts.has(u.id))
	# Dynamic quiet-lane garrison release: free surplus posted units from quiet outposts (or quiet CC perimeter).
	if _flag("relaxed_gates") or seen.get("outposts",[]).is_empty():
		for hold: Dictionary in holds:
			if _enemy_near(hold.position,seen) >= 0.5: continue
			var need := _hold_need(hold,seen)
			var posted: Array = _free(seen).filter(func(u): return posts.get(u.id,"") == hold.id)
			var have := _hold_strength(hold,seen,false)
			var has_bunker_guard: bool = defenders.values().any(func(site): return str(site).begins_with(hold.id+":"))
			posted.sort_custom(func(a,b): return (a.product != "infantry" and b.product == "infantry") or ((a.product == "infantry") == (b.product == "infantry") and a.position.distance_to(hold.position) > b.position.distance_to(hold.position)))
			for unit: Dictionary in posted:
				if have - float(unit.hp) < need: continue
				if hold.id != "home" and not has_bunker_guard and unit.product == "infantry" and posted.filter(func(u): return u.product == "infantry" and posts.get(u.id,"") == hold.id).size() <= 1: continue
				posts.erase(unit.id)
				free.append(unit)
				have -= float(unit.hp)
				counters.posts_released += 1
	holds = holds.duplicate()
	holds.sort_custom(func(a,b): return _enemy_near(a.position,seen) > _enemy_near(b.position,seen))
	for hold: Dictionary in holds:
		var need := _hold_need(hold,seen)
		var have := _hold_strength(hold,seen,false)
		free.sort_custom(func(a,b): return a.position.distance_to(hold.position) < b.position.distance_to(hold.position))
		while have < need and not free.is_empty():
			var unit: Dictionary = free.pop_front()
			posts[unit.id] = hold.id
			have += float(unit.hp)
			if unit.order.get("target","") != hold.id:
				out.append({"type":"defend_position","units":[unit.id],"target":hold.id})
				counters.posts_ordered += 1
		# Cross-outpost reinforcement: shift surplus posted troops from quiet holds to a threatened hold.
		if _flag("active_defense") and have < need and _enemy_near(hold.position,seen) >= 1.0:
			for other: Dictionary in holds:
				if have >= need or other.id == hold.id or _enemy_near(other.position,seen) >= 0.5: continue
				var other_have := _hold_strength(other,seen,false)
				var other_bunker: bool = defenders.values().any(func(site): return str(site).begins_with(other.id+":"))
				var keep_hp: float = 0.0 if other_bunker else 300.0
				var donors: Array = _free(seen).filter(func(u): return posts.get(u.id,"") == other.id)
				donors.sort_custom(func(a,b): return a.position.distance_to(hold.position) < b.position.distance_to(hold.position))
				for unit: Dictionary in donors:
					if have >= need: break
					if other_have - float(unit.hp) < keep_hp: continue
					posts[unit.id] = hold.id
					have += float(unit.hp)
					other_have -= float(unit.hp)
					out.append({"type":"defend_position","units":[unit.id],"target":hold.id})
					counters.posts_shifted += 1
	return out

# Defend, then counter-attack: when an attack on a held outpost breaks, that lane's force strikes the enemy outpost opposite.
func _counter(seen: Dictionary) -> Array:
	if difficulty != "hard" or phase != "massing" or seen.objectives.is_empty(): return []
	if _recovery_target(seen) != "": return [] # Recovery keeps the surviving post's guards instead of borrowing them for a lane counter.
	for hold: Dictionary in _effective_holds(seen):
		var entry: Dictionary = threats.get(hold.id,{})
		if entry.is_empty() or float(entry.peak) < BREAK_MIN or float(seen.time)-float(entry.peak_at) > COUNTER_WINDOW: continue
		if _enemy_near(hold.position,seen) > BREAK_FRACTION*float(entry.peak): continue
		entry.peak = 0.0 # One evaluation per broken attack.
		var lane: Array = seen.objectives.duplicate()
		lane.sort_custom(func(a,b): return absf(a.position.y-hold.position.y) < absf(b.position.y-hold.position.y) or (absf(a.position.y-hold.position.y) == absf(b.position.y-hold.position.y) and a.position.distance_to(hold.position) < b.position.distance_to(hold.position)))
		var target: Dictionary = lane[0]
		var force: Array = _free(seen).filter(func(u): return posts.get(u.id,"") == hold.id or (not posts.has(u.id) and (u.position.distance_to(hold.position) <= LANE_RADIUS or (_flag("relaxed_gates") and u.position.distance_to(seen.home) <= HOME_RADIUS))))
		force = force.filter(func(u): return not (u.order.get("status","") == "accepted" and u.order.get("type","") == "withdraw"))
		# Without a bunker garrison, the nearest rifle company stays as the local guard on Fronts outposts.
		if hold.id != "home" and not defenders.values().any(func(site): return str(site).begins_with(hold.id+":")):
			var rifles: Array = force.filter(func(u): return u.product == "infantry")
			rifles.sort_custom(func(a,b): return a.position.distance_to(hold.position) < b.position.distance_to(hold.position))
			if not rifles.is_empty(): force.erase(rifles[0])
		var hp: float = force.reduce(func(total,u): return total+u.hp,0.0)
		var odds := _odds({"objectives":[target],"reports":seen.reports},force)
		if force.is_empty() or hp < 0.5*float(personality.attack_at) or (odds.enemy > 0.0 and odds.own < COUNTER_ODDS*odds.enemy):
			counters.counter_skipped += 1
			lifecycle.response = "counter_skipped"
			continue
		var ids: Array = force.map(func(u): return u.id)
		for id: String in ids: posts.erase(id)
		wave = ids
		_wave_strength = hp
		_wave_target = target.id
		phase = "attacking"
		counters.counter_attacks += 1
		lifecycle.response = "counter_attack"
		return [{"type":"attack_objective","units":ids.duplicate(),"target":target.id}]
	return []

# Preparation fire is available when artillery, an armed aircraft or a drone operator with attack drones exists.
func _prep_assets(seen: Dictionary) -> bool:
	var attack_stock: int = int(seen.own.economy.get("stockpiles",{}).get(Data.uav_stock_key("small","attack"),0))
	return seen.own.units.any(func(u): return float(u.hp) > 0.0 and (u.role == "artillery" or (u.product in ["apache","f18"] and u.hp > 0.4*u.max_hp and int(u.ammo.get("hellfire",u.ammo.get("bombs",0))) > 0) or (u.get("has_drone",false) and attack_stock > 0)))

# Observed firing at the prepared objective: a gun in range with a mission or reloading, aircraft ammunition spent near it, or an attack drone aloft.
func _prep_firing(seen: Dictionary, at: Vector2) -> bool:
	var fired := false
	for unit: Dictionary in seen.own.units:
		if unit.role == "artillery" and unit.position.distance_to(at) <= float(unit.get("fire_range",0.0)) and (not unit.get("fire_mission",{}).is_empty() or float(unit.get("reload_s",0.0)) > 0.0): fired = true
		if unit.get("has_drone",false) and unit.get("drones",{}).has("fpv"): fired = true
		if unit.product in ["apache","f18"]:
			var ammo: int = int(unit.ammo.get("hellfire",unit.ammo.get("bombs",0)))
			if unit.position.distance_to(at) <= 300.0 and ammo < int(prep.ammo.get(unit.id,ammo)): fired = true
			prep.ammo[unit.id] = ammo
	return fired

func _party() -> Array:
	if prep.is_empty(): return []
	return prep.escort+([prep.spotter] if prep.spotter != "" else [])

func _drone_watching(seen: Dictionary, at: Vector2) -> bool:
	var flights: Array = seen.own.units.map(func(u): return str(u.get("drones",{}).get("isr","")))
	return seen.own.units.any(func(u): return flights.has(u.id) and u.position.distance_to(at) <= float(u.get("sight",0.0)))

# Send the main force ahead, bring the guns up behind it, send a spotter within sight of the objective once a gun is in range, then assault.
func _prepare(seen: Dictionary) -> Array:
	var target_id: String = prep.get("target",_objective(seen))
	var targets: Array = seen.objectives.filter(func(o): return o.id == target_id)
	if targets.is_empty() or (_recovery_target(seen) != "" and target_id != _recovery_target(seen)):
		counters.prep_aborted += 1
		prep = {}
		return []
	var at: Vector2 = targets[0].position
	var guns: Array = seen.own.units.filter(func(u): return u.role == "artillery")
	var starting: bool = prep.is_empty()
	if starting:
		prep = {"target":target_id,"since":float(seen.time),"ready":-1.0,"fired":false,"ammo":{},"guns":guns.map(func(u): return u.id),"escort":[],"spotter":""}
		counters.prep_started += 1
	var alive := {}
	for unit: Dictionary in seen.own.units: alive[unit.id] = unit
	prep.escort = prep.escort.filter(func(id): return alive.has(id))
	if not alive.has(prep.spotter): prep.spotter = ""
	var pool: Array = _free(seen).filter(func(u): return not posts.has(u.id) and u.position.distance_to(seen.home) <= HOME_RADIUS)
	if not guns.is_empty():
		if prep.spotter == "" and not pool.is_empty():
			var scouts: Array = pool.filter(func(u): return u.product == "infantry")
			var chosen: Dictionary = (scouts if not scouts.is_empty() else pool)[0]
			prep.spotter = chosen.id
			pool = pool.filter(func(u): return u.id != chosen.id)
		# The main force is drawn once, goes ahead of the guns and is not topped up by trickling troops forward.
		if starting:
			for unit: Dictionary in pool: prep.escort.append(unit.id)
			pool = []
	# Secondary attack: the committed artillery is dead, so assault directly (armed aircraft join as in any attack).
	if not prep.guns.is_empty() and not prep.guns.any(func(id): return alive.has(id)):
		var party: Array = _party()
		var assault: Array = party.map(func(id): return alive[id]) if not party.is_empty() else pool
		prep = {}
		var hp: float = assault.reduce(func(total,u): return total+u.hp,0.0)
		var odds := _odds({"objectives":targets,"reports":seen.reports},assault)
		if assault.is_empty() or (odds.enemy > 0.0 and odds.own < COUNTER_ODDS*odds.enemy):
			counters.prep_aborted += 1
			return party.map(func(id): return {"type":"withdraw","units":[id],"target":"home"})
		counters.prep_fallback += 1
		wave = assault.map(func(u): return u.id)
		_wave_strength = hp
		_wave_target = target_id
		phase = "attacking"
		return [{"type":"attack_objective","units":wave.duplicate(),"target":target_id}]
	if _prep_firing(seen,at) and not prep.fired:
		prep.fired = true
		counters.prep_fired += 1
	# The firing clock runs only while a gun is in range: a forward gun that dies must not time out the ones still driving.
	var in_range: bool = guns.is_empty() or guns.any(func(u): return u.position.distance_to(at) <= float(u.get("fire_range",0.0)))
	if not in_range and not prep.fired: prep.ready = -1.0
	elif in_range and float(prep.ready) < 0.0: prep.ready = float(seen.time)
	var elapsed: float = 0.0 if float(prep.ready) < 0.0 else float(seen.time)-float(prep.ready)
	if (prep.fired and elapsed >= PREP_MIN) or elapsed >= PREP_LIMIT or float(seen.time)-float(prep.since) >= PREP_TRAVEL:
		if not prep.fired: counters.prep_timeouts += 1
		var force: Array = _party().map(func(id): return alive[id]) if not _party().is_empty() else pool
		prep = {}
		if force.is_empty(): return []
		wave = force.map(func(u): return u.id)
		_wave_strength = force.reduce(func(total,u): return total+u.hp,0.0)
		_wave_target = target_id
		phase = "attacking"
		return [{"type":"attack_objective","units":wave.duplicate(),"target":target_id}]
	var out := []
	var line: String = "gunline:"+target_id
	if not seen.waypoints.has(line): return out
	var moves := {}
	for gun: Dictionary in guns:
		if _screened(gun,at,seen.own.units): moves[gun.id] = line
		elif gun.get("moving",false) and gun.order.get("target","") == line:
			out.append({"type":"hold","units":[gun.id]})
	# The escort (and the waiting spotter) go first, to their station ahead of the gun line.
	var station: String = "station:"+target_id
	if not seen.waypoints.has(station): station = line
	for id: String in prep.escort: moves[id] = station
	if prep.spotter != "": moves[prep.spotter] = station if float(prep.ready) < 0.0 or _drone_watching(seen,at) else "spot:"+target_id
	for id: String in moves:
		var unit: Dictionary = alive[id]
		var goal: String = moves[id]
		if unit.position.distance_to(seen.waypoints[goal]) <= STATION_SLACK: continue
		# The station moves, so an accepted order for it goes stale and is re-issued.
		if not goal.begins_with("station:") and unit.order.get("target","") == goal and unit.order.get("status","") == "accepted": continue
		out.append({"type":"defend_position","units":[id],"target":goal})
	return out

# While preparing, guns keep to the gun line; they only lay and fire once in range.
func _support(observation: Dictionary, actions: Dictionary, out: Array) -> void:
	if difficulty != "hard" or prep.is_empty():
		super(observation,actions,out)
		return
	var view := observation.duplicate(false)
	view.own = observation.own.duplicate(false)
	view.own.units = observation.own.units.filter(func(u): return u.role != "artillery" or u.position.distance_to(observation.objectives[0].position) <= float(u.get("fire_range",0.0))*0.9)
	super(view,actions,out)

func _allocate(seen: Dictionary) -> Array:
	var out := []
	var old := defenders.duplicate()
	if expansion_guard != "": old[expansion_guard] = "deposit"
	defenders.clear()
	expansion_guard = ""
	var pool := _spares(seen)
	for unit: Dictionary in _ground(seen):
		if old.has(unit.id) and not pool.has(unit) and not wave.has(unit.id) and not raid_ids.has(unit.id) and unit.id != recon_id and unit.order.get("type","") == "defend_position": pool.append(unit)
	if difficulty == "hard":
		# Each held outpost's bunker is part of its defence, not an optional side job.
		for site: Dictionary in seen.own.sites:
			if site.get("forward",false) or not site.get("eligible",false) or site.state == "empty": continue
			var hold_id: String = str(site.id).rsplit(":",true,1)[0]
			var candidates: Array = _free(seen).filter(func(u): return u.product == "infantry" and not defenders.has(u.id) and (pool.has(u) or old.has(u.id) or posts.get(u.id,hold_id) == hold_id))
			if candidates.is_empty(): continue
			candidates.sort_custom(func(a,b): return (old.get(a.id,"") == site.id and old.get(b.id,"") != site.id) or ((old.get(a.id,"") == site.id) == (old.get(b.id,"") == site.id) and a.position.distance_to(site.position) < b.position.distance_to(site.position)))
			var unit: Dictionary = candidates[0]
			defenders[unit.id] = site.id
			posts.erase(unit.id)
			pool = pool.filter(func(u): return u.id != unit.id)
			if unit.order.get("target","") != "site:"+site.id: out.append({"type":"defend_position","units":[unit.id],"target":"site:"+site.id})
	var slots := mini(SIDE_JOBS,maxi(0,int(_ground(seen).size()/4.0)))
	if not mine_project.is_empty() and not _behind(mine_project.position,seen) and seen.waypoints.has("secure:"+str(mine_project.site)) and slots > 0 and _core_count(pool,seen) >= CORE:
		var guards: Array = pool.filter(func(u): return u.product == "infantry")
		guards = guards.filter(func(u): return _core_count(pool,seen)-int(u.position.distance_to(seen.home) <= HOME_RADIUS) >= CORE and _can_spare(pool,[u.id],seen))
		if not guards.is_empty():
			expansion_guard = guards[0].id
			pool.erase(guards[0])
			slots -= 1
			var target: String = "secure:"+str(mine_project.site)
			if guards[0].order.get("target","") != target: out.append({"type":"defend_position","units":[expansion_guard],"target":target})
	for site: Dictionary in seen.own.sites:
		# Medium leaves its works to the base garrison logic like Easy; side defenders emptied its trenches (Gate 1, 2026-12-02).
		if difficulty == "medium" or slots <= 0 or _core_count(pool,seen) < CORE: break
		if not site.get("eligible",false) or (site.state != "built" and not _safe(site.position,seen)) or (site.get("forward",false) and difficulty != "hard"): continue
		if difficulty == "hard" and not site.get("forward",false): continue # Bunkers were garrisoned above.
		# Every earlier stage needs its own occupied assignment before extending the line.
		if site.get("forward",false):
			var parts: PackedStringArray = str(site.id).rsplit(":",true,1)
			var previous: String = parts[0]+":"+str(int(parts[1])-1)
			if not defenders.values().has(previous): continue
			var prior: Dictionary = seen.own.sites.filter(func(s): return s.id == previous)[0]
			if not seen.own.units.any(func(u): return defenders.get(u.id,"") == previous and u.position.distance_to(prior.position) <= 2.0): continue
		var candidates: Array = pool.filter(func(u): return u.product == "infantry" and _core_count(pool,seen)-int(u.position.distance_to(seen.home) <= HOME_RADIUS) >= CORE and _can_spare(pool,[u.id],seen))
		candidates.sort_custom(func(a,b): return a.position.distance_to(site.position) < b.position.distance_to(site.position))
		if candidates.is_empty(): continue
		var unit: Dictionary = candidates[0]
		defenders[unit.id] = site.id
		pool.erase(unit)
		slots -= 1
		if unit.order.get("target","") != "site:"+site.id: out.append({"type":"defend_position","units":[unit.id],"target":"site:"+site.id})
	for unit: Dictionary in seen.own.units:
		if difficulty != "medium" and old.has(unit.id) and not defenders.has(unit.id) and unit.id != expansion_guard and not wave.has(unit.id):
			out.append({"type":"withdraw","units":[unit.id],"target":"home"})
	return out

func _fresh(seen: Dictionary) -> bool:
	return (isr_objective == _objective(seen) and float(seen.time)-isr_seen_at <= 60.0) or (recon_target == _objective(seen) and float(seen.time)-recon_complete <= 60.0) or seen.reports.any(func(r): return float(r.get("age",0.0)) <= 60.0 and r.position.distance_to(seen.objectives[0].position) < 150.0)

func _air(seen: Dictionary, by_id: Dictionary, garrisoned: Dictionary, notes: Array) -> Array:
	var view := seen.duplicate(true)
	var prev_air: bool = personality.get("air",false)
	var borrowed_air: bool = _flag("multi_map_starts") and not prev_air and seen.own.units.any(func(u): return u.product in ["apache","f18"])
	if borrowed_air: personality.air = true
	if difficulty == "hard" and phase == "attacking":
		var targets: Array = seen.objectives.filter(func(o): return o.id == _wave_target)
		if not targets.is_empty(): view.objectives = targets
		if _flag("strategy_boosts") and not targets.is_empty():
			var at: Vector2 = targets[0].position
			view.reports = seen.reports.filter(func(r): return r.position.distance_to(at) <= 200.0)
			view.contacts = seen.contacts.filter(func(id): return view.reports.any(func(r): return r.get("id","") == id))
		else:
			view.reports = []
			view.contacts = []
	elif difficulty == "hard" and phase == "massing" and not prep.is_empty():
		# Preparation: armed aircraft strike what is seen at the objective, or the objective itself.
		var targets: Array = seen.objectives.filter(func(o): return o.id == prep.target)
		if not targets.is_empty():
			var at: Vector2 = targets[0].position
			view.objectives = targets
			view.reports = seen.reports.filter(func(r): return r.position.distance_to(at) <= 150.0)
			view.contacts = seen.contacts.filter(func(id): return view.reports.any(func(r): return r.get("id","") == id))
			phase = "attacking"
			var strikes := super(view,by_id,garrisoned,notes)
			phase = "massing"
			if borrowed_air: personality.air = prev_air
			return strikes
	var out := super(view,by_id,garrisoned,notes)
	if borrowed_air: personality.air = prev_air
	# Coordinated Chinook timing: hold newly unloaded flank infantry briefly while a ground wave prepares.
	if _flag("strategy_boosts") and difficulty == "hard" and personality.get("transport",false):
		if not prep.is_empty() and not _lift_aim.is_empty():
			var waiting_orders: Array = out.filter(func(o): return o.type == "attack_objective" and o.units.size() == 1 and by_id.has(o.units[0]) and by_id[o.units[0]].product == "infantry")
			if not waiting_orders.is_empty():
				if flank_wait_since < 0.0: flank_wait_since = float(seen.time)
				if float(seen.time)-flank_wait_since < FLANK_WAIT_LIMIT:
					out = out.filter(func(o): return not waiting_orders.has(o))
		else:
			flank_wait_since = -1.0
	return out

func _waves(seen: Dictionary, actions: Dictionary, context: Dictionary) -> Dictionary:
	var party_before: Array = _party().duplicate()
	var extras := _lifecycle(seen)
	extras.append_array(_allocate(seen))
	var counter := []
	if difficulty == "hard":
		extras.append_array(_post(seen))
		counter = _counter(seen)
		# A counter-attacking unit's new order replaces any posting order issued this decision.
		if not counter.is_empty(): extras = extras.filter(func(o): return not o.get("units",[]).any(func(id): return counter[0].units.has(id)))
		extras.append_array(counter)
	# Medium keeps spare troops in its outposts' works like Easy instead of mustering them home (Gate 1, 2026-12-02).
	if difficulty == "hard": extras.append_array(_muster(seen,extras))
	var view := seen.duplicate(true)
	for unit: Dictionary in view.own.units:
		if defenders.has(unit.id) or posts.has(unit.id) or lifecycle.garrisons.has(unit.id) or unit.id == expansion_guard or raid_ids.has(unit.id) or unit.id == recon_id or extras.any(func(o): return o.type == "withdraw" and o.units.has(unit.id)): unit.role = "reserved"
	# Own the scout lifecycle; the base policy otherwise recalls it on any unrelated contact.
	if phase == "start": phase = "massing"
	scout = ""
	var threshold: float = personality.attack_at
	var base_odds: float = float(personality.get("odds",0.0))
	var ready: bool = _spares(view).reduce(func(hp,u): return hp+u.hp,0.0) >= threshold
	if phase == "massing" and ready and attack_wait < 0.0:
		attack_wait = float(seen.time)
	if _flag("relaxed_gates") and phase == "massing" and ready and attack_wait >= 0.0 and base_odds > 0.0:
		var waited: float = float(seen.time)-attack_wait
		# Medium relaxes its odds gate sooner so a full wave does not idle while Easy strikes first.
		# Medium: on CC maps waiting only hands the enemy the first strike. On Fronts it relaxes like Hard: a never-relaxed
		# gate parked Medium Armor's 4.5k HP wave at home all match (observed 2026-12-11).
		if difficulty == "medium" and _cc_map: waited = INF
		if waited >= ODDS_BYPASS_TIME:
			personality.odds = 0.0
			counters.odds_bypassed += 1
		elif waited >= ODDS_RELAX_TIME:
			personality.odds = minf(base_odds,1.0)
	if difficulty == "hard" and phase == "massing" and ready:
		var has_air_factory: bool = seen.own.economy.buildings.any(func(b): return b.kind in ["helo_factory","air_factory"] and b.build_remaining <= 0.0)
		var air_ready: bool = not personality.get("air",false) or personality.get("transport",false) or not has_air_factory or seen.own.units.any(func(u): return u.product in ["apache","f18"] and u.hp > 0.4*u.max_hp and int(u.ammo.get("hellfire",u.ammo.get("bombs",0))) > 0)
		var recon_ready: bool = _fresh(seen) or (_cc_map and _flag("multi_map_starts")) or (personality.get("rush",false) and _flag("tempo_economy"))
		var wait_cap: float = 45.0 if (_cc_map and _flag("multi_map_starts")) else 180.0
		if (not recon_ready or not air_ready) and float(seen.time)-attack_wait < wait_cap: personality.attack_at = INF
	var breach: bool = personality.get("breach",false)
	# A missing support unit is a bounded preparation wait, never a permanent veto.
	if phase == "massing" and ready:
		if difficulty == "hard" and seen.time-attack_wait >= 180.0: personality.breach = false # Medium waits for breach gear like Easy.
	var before := phase
	lifecycle.readiness = _readiness(view,threshold)
	if difficulty == "hard" and phase == "massing":
		var blockers: Array = lifecycle.readiness.blockers
		# Defend first: ordinary attacks wait for secure, quiet outposts. Counter-attacks were decided above.
		var recovering: bool = _recovery_target(seen) != "" and _holds_defended(seen)
		var defending: bool = (not posture.secure and not recovering) or posture.threatened or (not posture.quiet and not (_cc_map and _flag("multi_map_starts")))
		if defending:
			blockers.append("defend_first")
			personality.attack_at = INF
		elif not (_cc_map and _flag("multi_map_starts")) and (not prep.is_empty() or (blockers.is_empty() and _prep_assets(seen))):
			var orders := _prepare(seen)
			var ordered := {}
			for order: Dictionary in orders:
				for id: String in order.units: ordered[id] = true
			extras = extras.filter(func(o): return not o.get("units",[]).any(func(id): return ordered.has(id)))
			extras.append_array(orders)
			# A called-off preparation's returning party is not available to this decision's attack.
			for unit: Dictionary in view.own.units:
				if orders.any(func(o): return o.type == "withdraw" and o.units.has(unit.id)): unit.role = "reserved"
			if not prep.is_empty():
				blockers.append("prep")
				personality.attack_at = INF
				for unit: Dictionary in view.own.units:
					if _party().has(unit.id): unit.role = "reserved"
		if defending and not prep.is_empty():
			counters.prep_aborted += 1
			prep = {}
	var result := super(view,actions,context)
	personality.attack_at = threshold
	personality.odds = base_odds
	personality.breach = breach
	result.orders.append_array(extras)
	if difficulty == "hard" and prep.is_empty():
		# A preparation that ended without these troops (called off, threat at home, counter-attack) recalls them,
		# and guns never wait forward without an advance in progress.
		var recall: Array = seen.own.units.filter(func(u): return party_before.has(u.id) and not wave.has(u.id))
		if phase not in ["attacking","consolidating"]:
			recall.append_array(seen.own.units.filter(func(u): return u.role == "artillery" and u.position.distance_to(seen.home) > HOME_RADIUS and not (u.order.get("type","") == "withdraw" and u.order.get("status","") == "accepted")))
		for unit: Dictionary in recall:
			result.orders = result.orders.filter(func(o): return not o.get("units",[]).has(unit.id))
			result.orders.append({"type":"withdraw","units":[unit.id],"target":"home"})
	if phase == "regrouping" and before != "regrouping": lifecycle.regroup_since = float(seen.time)
	if phase == "massing":
		var why: Dictionary = lifecycle.readiness
		result.annotation += " Readiness: %s; %.0f/%.0f HP; %.1f/%.1f odds." % [why.blockers,why.hp,threshold,why.own,why.required]
		if why.blockers.has("odds"):
			if lifecycle.stall_since < 0.0 or lifecycle.stall_target != _objective(seen):
				lifecycle.stall_since = float(seen.time)
				lifecycle.stall_target = _objective(seen)
		else: lifecycle.stall_since = -1.0
	else: lifecycle.stall_since = -1.0
	if phase == "attacking" and (before != "attacking" or not counter.is_empty() or operation.get("target","") != _wave_target):
		attack_wait = -1.0
		prep = {}
		var aimed: Array = seen.objectives.filter(func(o): return o.id == _wave_target)
		operation = {"target":_wave_target,"position":(aimed[0] if not aimed.is_empty() else seen.objectives[0]).position,"recon":float(seen.time) if _fresh(seen) else -1000.0,"ammo":{},"counted":false}
		var ids := {}
		for unit: Dictionary in seen.own.units: ids[unit.id] = unit
		var support := _air(seen,ids,{},[])
		for order: Dictionary in support:
			result.orders = result.orders.filter(func(o): return not o.get("units",[]).any(func(id): return order.units.has(id)))
		result.orders.append_array(support)
	return result

func _record_operation(seen: Dictionary) -> void:
	if phase != "attacking" or operation.is_empty(): return
	var ground: Array = seen.own.units.filter(func(u): return wave.has(u.id) and u.order.get("target","") == operation.target and u.position.distance_to(operation.position) < 150.0)
	var firing: bool = ground.any(func(u): return float(u.get("reload_s",0.0)) > 0.0 and seen.reports.any(func(r): return r.id in seen.contacts and u.position.distance_to(r.position) <= float(u.get("fire_range",0.0))))
	for unit: Dictionary in seen.own.units:
		if unit.product not in ["apache","f18"]: continue
		var ammo: int = int(unit.ammo.get("hellfire",unit.ammo.get("bombs",0)))
		if firing and unit.order.get("target","") == operation.target and unit.position.distance_to(operation.position) < 150.0 and ammo < int(operation.ammo.get(unit.id,ammo)) and not operation.counted and float(operation.recon) >= 0.0:
			counters.combined_attacks += 1
			operation.counted = true
		operation.ammo[unit.id] = ammo

func _readiness(seen: Dictionary, threshold: float) -> Dictionary:
	var pool: Array = _spares(seen).filter(func(u): return u.role == "combat" and u.order.get("type","") != "attack_objective")
	var hp: float = pool.reduce(func(total,u): return total+u.hp,0.0)
	var odds := _odds(seen,pool.slice(0,int(personality.get("wave_max",pool.size()))))
	var blockers := []
	if hp < threshold: blockers.append("strength")
	if seen.time < float(personality.get("push_after",0.0)): blockers.append("opening_time")
	if odds.own < float(personality.get("odds",0.0))*odds.enemy: blockers.append("odds")
	if personality.get("breach",false) and not (seen.own.units.any(func(u): return u.product == "breacher") and seen.own.units.any(func(u): return u.role == "artillery")): blockers.append("breach_equipment")
	if personality.get("transport",false) and _lift_aim.is_empty(): blockers.append("first_lift")
	var wait_cap: float = 45.0 if (_cc_map and _flag("multi_map_starts")) else 180.0
	if difficulty == "hard" and attack_wait >= 0.0 and seen.time-attack_wait < wait_cap:
		if not _fresh(seen) and not (_cc_map and _flag("multi_map_starts")) and not (personality.get("rush",false) and _flag("tempo_economy")): blockers.append("recon")
		var has_air_factory: bool = seen.own.economy.buildings.any(func(b): return b.kind in ["helo_factory","air_factory"] and b.build_remaining <= 0.0)
		if personality.get("air",false) and not personality.get("transport",false) and has_air_factory and not seen.own.units.any(func(u): return u.product in ["apache","f18"] and u.hp > 0.4*u.max_hp and int(u.ammo.get("hellfire",u.ammo.get("bombs",0))) > 0): blockers.append("air")
	return {"target":_objective(seen),"hp":hp,"threshold":threshold,"own":odds.own,"required":float(personality.get("odds",0.0))*odds.enemy,"reserved":defenders.size()+posts.size()+lifecycle.garrisons.size()+raid_ids.size()+int(recon_id != "")+int(expansion_guard != ""),"blockers":blockers}

func _muster(seen: Dictionary, issued: Array) -> Array:
	var out := []
	var reserved := _lift_reserve(seen)
	# Muster surplus troops without emptying a held point's existing infantry defence.
	var local_guards := {}
	for hold: Dictionary in seen.holds:
		var rifles: Array = _ground(seen).filter(func(u): return u.product == "infantry" and not wave.has(u.id) and not raid_ids.has(u.id) and u.id != recon_id and u.position.distance_to(hold.position) <= HOME_RADIUS)
		rifles.sort_custom(func(a,b): return a.position.distance_to(hold.position) < b.position.distance_to(hold.position))
		if not rifles.is_empty(): local_guards[rifles[0].id] = true
	# Transport: one Chinook load waits at the pickup until the first lift flies, so the first Chinook finds riders.
	if personality.get("transport",false) and _lift_aim.is_empty() and seen.get("waypoints",{}).has("pickup"):
		var room: int = int(Orders.Data.PRODUCTS.chinook.capacity)
		for unit: Dictionary in _ground(seen):
			var walking: bool = unit.order.get("target","") == "pickup" and unit.order.get("status","") == "accepted"
			if unit.product != "infantry" or (unit.position.distance_to(seen.waypoints.pickup) > HOME_RADIUS and not walking): continue
			var members := ceili(12.0*unit.hp/unit.max_hp)
			if members > room: continue
			room -= members
			local_guards[unit.id] = true
		# Once a Chinook exists, idle home companies walk to the pickup: the staging point can be far from the barracks
		# and the barracks may have stopped spawning infantry there (Red on Fronts, 2026-12-15).
		if seen.own.units.any(func(u): return u.product == "chinook"):
			for unit: Dictionary in _ground(seen):
				if unit.product != "infantry" or unit.role != "combat" or local_guards.has(unit.id) or unit.position.distance_to(seen.home) > HOME_RADIUS: continue
				if defenders.has(unit.id) or posts.has(unit.id) or lifecycle.garrisons.has(unit.id) or unit.id == expansion_guard or raid_ids.has(unit.id) or wave.has(unit.id) or unit.id == recon_id or _party().has(unit.id): continue
				if issued.any(func(o): return unit.id in o.get("units",[])): continue
				var members := ceili(12.0*unit.hp/unit.max_hp)
				if members > room: continue
				room -= members
				local_guards[unit.id] = true
				out.append({"type":"defend_position","units":[unit.id],"target":"pickup"})
	for unit: Dictionary in _ground(seen):
		if local_guards.has(unit.id) or _party().has(unit.id): continue
		if defenders.has(unit.id) or posts.has(unit.id) or lifecycle.garrisons.has(unit.id) or unit.id == expansion_guard or raid_ids.has(unit.id) or wave.has(unit.id) or unit.id == recon_id or reserved.has(unit.id) or _boarding.has(unit.id): continue
		if unit.position.distance_to(seen.home) <= HOME_RADIUS or issued.any(func(o): return unit.id in o.get("units",[])): continue
		if unit.order.get("status","") == "accepted" and unit.order.get("type","") in ["withdraw","scout_area","attack_objective"]: continue
		out.append({"type":"withdraw","units":[unit.id],"target":"home"})
	return out

func _lifecycle(seen: Dictionary) -> Array:
	var out := []
	var alive := {}
	for unit: Dictionary in seen.own.units: alive[unit.id] = unit
	for id: String in lifecycle.garrisons.keys():
		if not alive.has(id) or not seen.holds.any(func(h): return h.id == lifecycle.garrisons[id]): lifecycle.garrisons.erase(id)
	if phase == "regrouping":
		if lifecycle.regroup_since < 0.0: lifecycle.regroup_since = float(seen.time)
		if seen.time-lifecycle.regroup_since >= REGROUP_LIMIT:
			wave.clear()
			phase = "massing"
			lifecycle.regroup_since = -1.0
			lifecycle.response = "regroup_timeout"
	# Active defense: recall an active attack wave if home is critically threatened and wave is not about to finish its objective.
	if _flag("active_defense") and difficulty == "hard" and phase == "attacking" and not wave.is_empty():
		var holds := _effective_holds(seen)
		var danger := {}
		var worst := 0.0
		for hold: Dictionary in holds:
			var near := _enemy_near(hold.position,seen)
			if near >= BREAK_MIN and _hold_strength(hold,seen,true) < near*350.0 and near > worst:
				worst = near
				danger = hold
		var lost_outpost: bool = _uses_outpost_victory(seen) and seen.holds.size() < 2 and _wave_target != _recovery_target(seen)
		if not danger.is_empty() or lost_outpost:
			var aimed: Array = seen.objectives.filter(func(o): return o.id == _wave_target)
			var target_pos: Vector2 = aimed[0].position if not aimed.is_empty() else (seen.objectives[0].position if not seen.objectives.is_empty() else Vector2.INF)
			var wave_units: Array = seen.own.units.filter(func(u): return wave.has(u.id))
			var far_from_finish: bool = target_pos == Vector2.INF or wave_units.all(func(u): return u.position.distance_to(target_pos) > 150.0)
			if far_from_finish and not wave_units.is_empty():
				var recall_ids: Array = wave_units.map(func(u): return u.id)
				if not danger.is_empty():
					out.append({"type":"defend_position","units":recall_ids,"target":danger.id})
				else:
					out.append({"type":"withdraw","units":recall_ids,"target":"home"})
				wave.clear()
				phase = "massing"
				lifecycle.response = "home_threat_recall"
				counters.home_recalls += 1
				return out
	if phase == "attacking" and _wave_target != "" and not seen.objectives.any(func(o): return o.id == _wave_target):
		var holds: Array = seen.holds.filter(func(h): return h.id == _wave_target.replace("outpost:","hold:"))
		if not holds.is_empty():
			var point: Dictionary = holds[0]
			var survivors: Array = seen.own.units.filter(func(u): return wave.has(u.id))
			var rifles: Array = survivors.filter(func(u): return u.product == "infantry")
			rifles.sort_custom(func(a,b): return a.position.distance_to(point.position) < b.position.distance_to(point.position))
			var guard_count: int = mini(2,maxi(1,int(survivors.size()/4)))
			for unit: Dictionary in rifles.slice(0,guard_count):
				lifecycle.garrisons[unit.id] = point.id
				wave.erase(unit.id)
			for unit: Dictionary in survivors:
				out.append({"type":"defend_position","units":[unit.id],"target":point.id})
			lifecycle.capture = {"hold":point.id,"since":float(seen.time),"position":point.position}
			phase = "consolidating"
	if phase == "consolidating":
		var capture: Dictionary = lifecycle.capture
		var held: bool = seen.holds.any(func(h): return h.id == capture.hold)
		var arrived: bool = seen.own.units.any(func(u): return lifecycle.garrisons.get(u.id,"") == capture.hold and u.position.distance_to(capture.position) <= 15.0)
		var survivors: Array = seen.own.units.filter(func(u): return wave.has(u.id))
		var hp: float = survivors.reduce(func(total,u): return total+u.hp,0.0)
		if not held or survivors.is_empty() or seen.time-capture.since >= CONSOLIDATE_TIME:
			var odds := _odds(seen,survivors)
			if held and arrived and hp >= maxf(float(personality.attack_at),float(personality.withdraw_at)*_wave_strength) and odds.own >= float(personality.get("odds",0.0))*odds.enemy:
				_wave_target = _objective(seen)
				_wave_strength = hp
				phase = "attacking"
				out.append({"type":"attack_objective","units":wave.duplicate(),"target":_wave_target})
			else:
				if not wave.is_empty(): out.append({"type":"withdraw","units":wave.duplicate(),"target":"home"})
				phase = "regrouping"
				lifecycle.regroup_since = float(seen.time)
	return out

func _stalled_plan(seen: Dictionary) -> void:
	if phase != "massing" or lifecycle.stall_since < 0.0 or seen.time-lifecycle.stall_since < STALL_LIMIT or seen.time-lifecycle.response_at < STALL_LIMIT: return
	lifecycle.response_at = float(seen.time)
	lifecycle.response = "refresh_recon_and_support"
	# Recheck both lanes with the same cover-aware estimate used to approve an assault.
	var old: String = _objective(seen)
	seen.objectives.sort_custom(func(a,b): return _defenders(a.position,seen) < _defenders(b.position,seen))
	if _objective(seen) != old: lifecycle.response = "change_lane"
	recon_at = -1000.0
	isr_seen_at = -1000.0
	lifecycle.stall_since = float(seen.time)

func _defenders(at: Vector2, seen: Dictionary) -> float:
	var objectives: Array = seen.objectives.filter(func(o): return o.position == at)
	if objectives.is_empty(): return super(at,seen)
	var view := seen.duplicate(true)
	view.objectives = objectives
	return _odds(view,[]).enemy

func _isr(seen: Dictionary, out: Array) -> bool:
	if _cc_map and _flag("multi_map_starts"):
		isr_operator = ""
		return false
	var operators: Array = seen.own.units.filter(func(u): return u.get("has_drone",false))
	if operators.is_empty():
		isr_operator = ""
		return false
	var selected: Array = operators.filter(func(u): return u.id == isr_operator)
	var operator: Dictionary = operators[0] if selected.is_empty() else selected[0]
	isr_operator = operator.id
	var flying: String = str(operator.drones.get("isr",""))
	if flying != "":
		isr_flight = flying
		var drones: Array = seen.own.units.filter(func(u): return u.id == flying)
		var objective = Orders.resolve(isr_task,seen)
		if not drones.is_empty() and objective != null and drones[0].position.distance_to(objective) <= float(drones[0].get("sight",0.0)):
			if isr_drone != flying or isr_objective != isr_task:
				counters.isr_observed += 1
			isr_drone = flying
			isr_objective = isr_task
			isr_seen_at = float(seen.time)
		return true
	if isr_flight != "":
		isr_flight = ""
		isr_task = ""
	var stock: String = Data.uav_stock_key("small","isr")
	if int(seen.own.economy.stockpiles.get(stock,0)) < 1: return false
	if isr_task == "" or not seen.objectives.any(func(o): return o.id == isr_task): isr_task = _objective(seen)
	var stage: String = "isr_stage:"+isr_task
	var resolved = Orders.resolve(stage,seen)
	if resolved == null: return false
	var point: Vector2 = resolved
	if operator.position.distance_to(point) > 30.0:
		if operator.order.get("target","") != stage or operator.order.get("status","") != "accepted":
			out.append({"type":"defend_position","units":[operator.id],"target":stage,"route":"woods"})
		return true
	if not operator.moving and operator.get("uav_launch_errors",{}).get("isr","") == "":
		out.append({"type":"launch_uav","units":[operator.id],"role":"isr","size":"small","target":isr_task})
		counters.isr_launch_orders += 1
	return true

func _recon(seen: Dictionary, out: Array) -> void:
	var using_isr := _isr(seen,out)
	if recon_id != "" or not using_isr: _technical_recon(seen,out)

func _technical_recon(seen: Dictionary, out: Array) -> void:
	if _cc_map and _flag("multi_map_starts"): return
	var unit: Array = seen.own.units.filter(func(u): return u.id == recon_id)
	if recon_id != "":
		if not unit.is_empty() and unit[0].order.get("type","") == "scout_area" and unit[0].order.get("status","") == "completed":
			recon_complete = float(seen.time)
			counters.recon_completed += 1
		if unit.is_empty() or unit[0].order.get("status","") != "accepted" or seen.time-recon_at >= 180.0 or recon_target != _objective(seen):
			if not unit.is_empty(): out.append({"type":"withdraw","units":[recon_id],"target":"home"})
			recon_id = ""
		return
	if seen.time-recon_at < 60.0: return
	var pool := _spares(seen)
	var scouts: Array = pool.filter(func(u): return u.product == "technical" and not defenders.has(u.id) and u.id != expansion_guard)
	if pool.size() > CORE and not scouts.is_empty() and _can_spare(pool,[scouts[0].id],seen):
		recon_id = scouts[0].id
		if recon_target != _objective(seen): recon_complete = -1000.0
		recon_target = _objective(seen)
		recon_at = float(seen.time)
		counters.recon += 1
		var waypoint: String = "recon:"+recon_target
		out.append({"type":"scout_area","units":[recon_id],"target":waypoint if seen.waypoints.has(waypoint) else recon_target})

func _raids(seen: Dictionary, out: Array) -> void:
	if _cc_map and _flag("multi_map_starts"): return
	if difficulty == "medium" and raid_ids.is_empty(): return # Medium's raid took its best vehicles out of the wave on Fronts (Gate 1, 2026-12-02).
	var alive: Array = seen.own.units.filter(func(u): return raid_ids.has(u.id))
	var strength: float = alive.reduce(func(hp,u): return hp+u.hp,0.0)
	if not raid_ids.is_empty():
		raid_ids = alive.map(func(u): return u.id)
		if not raid_reached and alive.any(func(u): return u.position.distance_to(seen.waypoints.enemy_hub) < 100.0):
			raid_reached = true
			counters.hub_arrivals += 1
		if raid_reached and seen.reports.any(func(r): return r.type == "building" and r.id in seen.contacts and r.position.distance_to(seen.waypoints.enemy_hub) < 150.0 and r.hp_fraction < 1.0): counters.hub_damage_seen += 1
		if alive.is_empty() or seen.time >= raid_until or strength < raid_strength*0.5:
			if not raid_ids.is_empty(): out.append({"type":"withdraw","units":raid_ids.duplicate(),"target":"home"})
			raid_ids.clear()
			raid_next = float(seen.time)+180.0
		return
	if difficulty == "hard" and not posture.secure: return
	if seen.time < raid_next: return
	var pool: Array = _spares(seen).filter(func(u): return not defenders.has(u.id) and u.id != expansion_guard)
	if pool.size() < CORE+2: return
	pool.sort_custom(func(a,b): return (a.product == "infantry") and b.product != "infantry" if difficulty == "hard" else (a.product != "infantry") and b.product == "infantry")
	if not _can_spare(pool,pool.slice(0,2).map(func(u): return u.id),seen): return
	raid_ids = pool.slice(0,2).map(func(u): return u.id)
	raid_strength = 0.0
	for unit: Dictionary in pool.slice(0,2): raid_strength += unit.hp
	raid_until = float(seen.time)+480.0
	raid_reached = false
	counters.hub_raids += 1
	var north: int = seen.reports.filter(func(r): return r.age < 60.0 and r.position.y < 720.0).size()
	var south: int = seen.reports.filter(func(r): return r.age < 60.0 and r.position.y >= 720.0).size()
	out.append({"type":"attack_objective","units":raid_ids.duplicate(),"target":"enemy_hub","route":"north" if north <= south else "south","priority":"buildings"})

func decide(seen: Dictionary, actions: Dictionary, context: Dictionary) -> Dictionary:
	_cc_map = not _uses_outpost_victory(seen)
	_two_site_map = seen.has("capture_points")
	var view := seen.duplicate(true)
	if difficulty == "hard":
		_watch(view)
		# Keep supporting fire and follow-up targeting on a counter-attack's lane objective.
		if phase in ["attacking","consolidating"] or not prep.is_empty():
			var aimed: Array = view.objectives.filter(func(o): return o.id == (str(prep.target) if not prep.is_empty() else _wave_target))
			if not aimed.is_empty():
				view.objectives.erase(aimed[0])
				view.objectives.push_front(aimed[0])
	_stalled_plan(view)
	if personality.get("weak_lane",false) and phase not in ["attacking","consolidating"]:
		view.objectives.sort_custom(func(a,b): return _defenders(a.position,view) < _defenders(b.position,view))
	var recovery := _recovery_target(view)
	if recovery != "" and phase not in ["attacking","consolidating"]:
		var target: Dictionary = view.objectives.filter(func(o): return o.id == recovery)[0]
		view.objectives.erase(target)
		view.objectives.push_front(target)
	_development(view)
	_update_mine(view)
	_record_operation(view)
	var extra := []
	# Update active side missions before the base policy can allocate their units.
	if difficulty == "hard": _recon(view,extra)
	_raids(view,extra)
	for unit: Dictionary in view.own.units:
		if extra.any(func(o): return o.type == "withdraw" and o.units.has(unit.id)): unit.role = "reserved"
	var result := super(view,actions,context)
	result.orders.append_array(extra)
	if difficulty == "hard":
		var units := {}
		for unit: Dictionary in seen.own.units: units[unit.id] = unit
		var routed := []
		for order: Dictionary in result.orders:
			if Orders.World.Map.ridge_pass and order.type == "attack_objective" and order.get("target") == Orders.RIDGE_OBJECTIVE:
				order.route = _ridge_approach(order.units,units,seen)
				routed.append(order)
				continue
			if order.type not in ["attack_objective","scout_area","defend_position"] or str(order.get("target","")).begins_with("site:"):
				routed.append(order)
				continue
			var foot: Array = order.get("units",[]).filter(func(id): return units.has(id) and ((not (_cc_map and _flag("multi_map_starts")) and units[id].kind == "rifle") or (_flag("strategy_boosts") and units[id].get("has_drone",false))))
			var other: Array = order.get("units",[]).filter(func(id): return not foot.has(id))
			if not foot.is_empty():
				var covered := order.duplicate(true)
				covered.units = foot
				covered.route = "woods"
				routed.append(covered)
			if not other.is_empty() or foot.is_empty():
				order.units = other
				if _flag("strategy_boosts") and not _cc_map and personality.get("rush",false) and order.type == "attack_objective" and not other.is_empty():
					var north_seen: int = seen.reports.filter(func(r): return float(r.get("age",0.0)) < 60.0 and r.position.y < 720.0).size()
					var south_seen: int = seen.reports.filter(func(r): return float(r.get("age",0.0)) < 60.0 and r.position.y >= 720.0).size()
					order.route = "north" if north_seen <= south_seen else "south"
				routed.append(order)
		result.orders = routed
	return result

# Compare approach length plus exposure to current direct-fire contacts, in map units.
# A ground contact has an estimated envelope because enemy weapon ranges are private.
func _ridge_approach(ids: Array, units: Dictionary, seen: Dictionary) -> String:
	if ids.is_empty() or not ids.all(func(id):
		var unit: Dictionary = units.get(id,{})
		return unit.get("kind") == "rifle" and unit.get("role") == "combat" and not unit.get("aircraft",false)):
		return "centre" # Keep mixed waves together.
	var start := Vector2.ZERO
	for id in ids: start += units[id].position/float(ids.size())
	var goal: Variant = Orders.resolve(Orders.RIDGE_OBJECTIVE,seen)
	if goal == null: return "centre"
	var covered := Orders.ridge_cover_points(start,goal)
	if covered.is_empty(): return "centre"
	var threats: Array = seen.reports.filter(func(r):
		return (r.id in seen.contacts and r.get("type") == "unit" and not r.get("aircraft",false)
			and not r.get("uav",false) and not r.get("artillery",false) and not r.get("miner",false)
			and not r.get("cargo_truck",false) and r.position.distance_to(goal)*Orders.World.METRES_PER_UNIT < 450.0))
	if threats.is_empty(): return "centre"
	var direct := _ridge_cost(start,PackedVector2Array([goal]),threats)
	return "ridge_cover" if _ridge_cost(start,covered,threats) < direct*0.95 else "centre"

func _ridge_cost(start: Vector2, marks: PackedVector2Array, threats: Array) -> float:
	var score := 0.0
	var from := start
	for mark in marks:
		var length := from.distance_to(mark)
		var steps := maxi(1,ceili(length*Orders.World.METRES_PER_UNIT/25.0))
		var stride := length/steps
		score += length
		for i in steps:
			var point := from.lerp(mark,(i+0.5)/steps)
			for threat: Dictionary in threats:
				var envelope := 225.0 if threat.kind == "rifle" else 300.0
				if (point.distance_to(threat.position)*Orders.World.METRES_PER_UNIT <= envelope
						and Orders.World.Map.clear_ray(point,threat.position)):
					# One full-health contact doubles the cost of an exposed stride.
					score += stride*clampf(float(threat.get("hp_fraction",1.0)),0.0,1.0)
		from = mark
	return score

func export_tactics() -> Dictionary:
	var state := super()
	state["difficulty"] = difficulty
	state["fieldcraft"] = {"isr_operator":isr_operator,"isr_drone":isr_drone,"isr_objective":isr_objective,"isr_task":isr_task,"isr_flight":isr_flight,"isr_seen_at":isr_seen_at}
	state["lifecycle"] = lifecycle.duplicate(true)
	state["extra"] = {"defenders":defenders.duplicate(),"raid_ids":raid_ids.duplicate(),"raid_until":raid_until,"raid_next":raid_next,"raid_strength":raid_strength,"raid_reached":raid_reached,
		"recon_at":recon_at,"recon_id":recon_id,"recon_target":recon_target,"recon_complete":recon_complete,"attack_wait":attack_wait,"expansion_guard":expansion_guard,
		"mine_project":mine_project.duplicate(true),"mine_next":mine_next,"developed":developed,"construction_fund":construction_fund,"construction_kind":construction_kind,"operation":operation.duplicate(true),"counters":counters.duplicate(),"export_next":personality.get("export_next",0.0),"flags":flags.duplicate(),"flank_wait_since":flank_wait_since,"last_mix_buy":last_mix_buy}
	state["posture"] = {"posts":posts.duplicate(),"threats":threats.duplicate(true),"prep":prep.duplicate(true)}
	return state

func restore_tactics(state: Dictionary) -> void:
	super(state)
	lifecycle = state.lifecycle.duplicate(true)
	var extra: Dictionary = state.extra
	isr_operator = state.fieldcraft.isr_operator
	isr_drone = state.fieldcraft.isr_drone
	isr_objective = state.fieldcraft.isr_objective
	isr_task = state.fieldcraft.isr_task
	isr_flight = state.fieldcraft.isr_flight
	isr_seen_at = state.fieldcraft.isr_seen_at
	defenders = extra.defenders.duplicate()
	raid_ids = extra.raid_ids.duplicate()
	raid_until = extra.raid_until
	raid_next = extra.raid_next
	raid_strength = extra.raid_strength
	raid_reached = extra.raid_reached
	recon_at = extra.recon_at
	recon_id = extra.recon_id
	recon_target = extra.recon_target
	recon_complete = extra.recon_complete
	attack_wait = extra.attack_wait
	expansion_guard = extra.expansion_guard
	mine_project = extra.mine_project.duplicate(true)
	mine_next = extra.mine_next
	developed = extra.developed
	construction_fund = extra.construction_fund
	construction_kind = extra.construction_kind
	operation = extra.operation.duplicate(true)
	counters.merge(extra.counters,true)
	personality.export_next = extra.export_next
	if extra.has("flags"): flags = DEFAULT_FLAGS.merged(extra.flags,true)
	flank_wait_since = float(extra.get("flank_wait_since",-1.0))
	last_mix_buy = float(extra.get("last_mix_buy",0.0))
	posts = state.posture.posts.duplicate()
	threats = state.posture.threats.duplicate(true)
	prep = state.posture.prep.duplicate(true)
	if developed:
		personality.miners = maxi(int(personality.miners),3)
		if difficulty != "hard" and not personality.get("air",false) and personality.get("focus","") != "drones":
			personality.mix["bradley"] = maxf(float(personality.mix.get("bradley",0)),1.0)

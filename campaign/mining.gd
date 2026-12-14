extends RefCounted

# Gold mining: visible deposits, Miner Vehicles that load at a deposit and haul to a
# Gold Mine, and the Gold Mine's slow baseline income. Design agreed 2026-11-13:
# a Gold Mine can go anywhere, so haul distance is the only reason to build it close.
# Deposits are finite (user, 2026-11-26). All numbers are provisional playtest values.
const Hauling = preload("res://campaign/hauling.gd")
const Production = preload("res://campaign/production.gd")
const World = preload("res://shared/world.gd")
const Battlefield = preload("res://campaign/battlefield.gd")
const Landforms = preload("res://shared/landforms.gd")
const Map = preload("res://shared/two_site_map.gd")
static var BASELINE := 0.5 # Gold per second from each operational Gold Mine, with or without miners.
static var LOAD_RATE := 1.25 # Gold per second while a Miner is at a deposit.
static var CAPACITY := 50.0 # Gold per trip.
const DEPOSIT_REACH := 6.0 # Map units from a deposit's centre at which a Miner can load.
const SPOT_RADIUS := 3.5 # Miners load at separate spots on this ring, so they do not stack.
const SPOTS := 8
const MINE_REACH := 8.0 # Map units from a Gold Mine's centre at which a Miner can unload.
const RETRY_SECONDS := 1.0 # An idle Miner whose trip could not start tries again after this long.
const DEPOSIT_SIZE := Vector2(28,22) # Metres: the size of a building.
const GOLD_MINE := "gold_mine"

# District-local positions, a few per district (all on open ground).
const DEPOSIT_SITES := {
	"north": [Vector2(100,200), Vector2(180,160), Vector2(140,400)],
	"central": [Vector2(300,230), Vector2(320,335), Vector2(180,300)],
	"south": [Vector2(100,200), Vector2(140,280), Vector2(180,240)],
}

# Iron (economy design, 2026-11-14). Iron deposits are seeded: each side has three
# candidate sites close to its base and the seed picks two. A deposit is claimed by building an Iron
# Mine beside it. Miners haul Iron Ore from a claimed deposit to a Steel Mill, which refines
# ORE_PER_STEEL ore into one Steel every STEEL_SECONDS and adds it to the shared Steel stockpile.
static var ORE_RATE := 1.25 # Iron Ore per second while a Miner loads at an iron deposit.
static var ORE_PER_STEEL := 5.0
static var STEEL_SECONDS := 10.0
const IRON_MINE := "iron_mine"
const STEEL_MILL := "steel_mill"
const IRON_SITES := {
	"blue": [Vector2(150,335), Vector2(262,295), Vector2(168,362)],
	"red": [Vector2(870,215), Vector2(930,200), Vector2(900,400)],
}

# Rare Earth -> Semiconductor Chips (user, 2026-11-15: "seeded in mountains"; recipe mirrors Steel).
# Rare Earth deposits sit just inside the edge of the Stonecross mountains (user, 2026-11-26): a Rare Earth
# Mine paves its own pad, which reaches open ground, so the Miner (a vehicle) can drive in without a road. Miners load Rare Earth at ORE_RATE and haul it to a Chip
# Factory, which makes one Semiconductor Chip from REE_PER_CHIP Rare Earth every CHIP_SECONDS.
static var REE_PER_CHIP := 5.0
static var CHIP_SECONDS := 10.0
const RARE_EARTH_MINE := "rare_earth_mine"
const CHIP_FACTORY := "chip_factory"
const SIDE_ANCHORS := {"blue":Vector2(240,285),"red":Vector2(900,300)} # Base centres: each side's deposits are seeded near its own.
const REE_CANDIDATES := 4 # Each side's nearest few candidate cells; the seed picks two.
# Raw resource -> the building its Miners deliver to, and what that building makes.
const PROCESSORS := {"iron":{"building":"steel_mill","output":"steel"},"rare_earth":{"building":"chip_factory","output":"semiconductor_chips"}}
const RESOURCE_NAMES := {"gold":"Gold","iron":"Iron Ore","rare_earth":"Rare Earth"}
const SINK_NAMES := {"gold":"Gold Mine","iron":"Steel Mill","rare_earth":"Chip Factory"}
static var _ree_cells_cache: Array = [] # [{"cell","access","position"}] Points along the mountain edges, computed once.
const REE_EDGE_DEPTH := 1.0 # Map units inside the edge: under one 5 m pad piece, so the pad always reaches open ground.

# Apply the live settings (workbook or defaults).
static func apply_settings(settings: Dictionary) -> void:
	BASELINE = settings.gold_mine_income
	LOAD_RATE = settings.miner_load_rate
	CAPACITY = settings.miner_capacity
	ORE_RATE = settings.ore_load_rate
	ORE_PER_STEEL = settings.ore_per_steel
	STEEL_SECONDS = settings.steel_seconds
	REE_PER_CHIP = settings.get("ree_per_chip",5.0)
	CHIP_SECONDS = settings.get("chip_seconds",10.0)
	FULL_MINERS = maxi(0,int(settings.get("miner_full_rate_count",3)))
	CROWD_LOSS = clampf(float(settings.get("miner_crowd_loss_pct",20.0))/100.0,0.0,1.0)
	AMOUNTS = {"gold":float(settings.get("gold_deposit_amount",10000.0)),"iron":float(settings.get("iron_deposit_amount",2500.0)),
		"rare_earth":float(settings.get("rare_earth_deposit_amount",2500.0))}

# What a fresh deposit of each resource holds. A deposit without an "amount" yet has not been mined.
static var AMOUNTS := {"gold":10000.0,"iron":2500.0,"rare_earth":2500.0}
var mined_out: Array[String] = [] # Deposit ids emptied during the last step (for notices).

static func remaining(deposit: Dictionary) -> float:
	return float(deposit.get("amount",AMOUNTS[deposit.get("resource","gold")]))

# Deposit ownership (user, 2026-11-14): Miners load only at deposits the player owns.
# The central deposits start owned; the rest start neutral. Infantry given a Capture
# order take a deposit by standing on it, stopped and unopposed, for CAPTURE_SECONDS.
# Progress resets when no capturer is there. (Enemy recapture: not yet, no enemy does it.)
const CAPTURE_SECONDS := 20.0
const CAPTURE_REACH := 10.0 # Map units from a deposit's centre.
const CONTEST_REACH := 40.0 # An enemy this close stops the capture.
const START_OWNED := ["central"]

var deposits: Array[Dictionary] = [] # {"id","district","position","owner","capture"} in theatre coordinates.
var delivered := 0.0 # Gold hauled by miners so far.
var ore_delivered := 0.0 # Iron Ore hauled to Steel Mills so far.
var steel_made := 0
var ree_delivered := 0.0 # Rare Earth hauled to Chip Factories so far.
var chips_made := 0
var baseline_earned := 0.0
var captured: Array[String] = [] # Deposit ids captured during the last step (for notices).

func _init(map_seed := 0) -> void:
	if Map.enabled:
		_seed_scenario()
		return
	for district: String in DEPOSIT_SITES:
		var number := 1
		for local: Vector2 in DEPOSIT_SITES[district]:
			deposits.append({"id":"%s-%d" % [district.substr(0,3).to_upper(),number],
				"district":district,"position":World.to_theatre(district,local),
				"owner":"blue" if START_OWNED.has(district) else "","capture":0.0,"resource":"gold"})
			number += 1
	# Two of each side's three iron sites, chosen by the seed (seed 0 takes the first two).
	var offset := 0
	for side: String in ["blue","red"]:
		var sites: Array = IRON_SITES[side]
		var first := (map_seed+offset) % sites.size()
		for k in 2:
			deposits.append({"id":"IRN-%s%d" % [side.substr(0,1).to_upper(),k+1],"district":"central",
				"position":sites[(first+k) % sites.size()],"owner":"","capture":0.0,"resource":"iron"})
		offset += 1
	# Rare Earth: two of each side's nearest mountain candidates, chosen by the seed.
	var candidates := rare_earth_cells()
	offset = 0
	for side: String in ["blue","red"]:
		var anchor: Vector2 = SIDE_ANCHORS[side]
		var near := candidates.duplicate()
		near.sort_custom(func(a,b): return a.position.distance_to(anchor) < b.position.distance_to(anchor))
		# Spread the nearest candidates apart (at least 60 units), keep the nearest REE_CANDIDATES of those,
		# and let the seed choose two consecutive ones.
		var spread: Array = []
		for entry: Dictionary in near:
			if spread.all(func(p): return p.position.distance_to(entry.position) >= 60.0):
				spread.append(entry)
			if spread.size() == REE_CANDIDATES:
				break
		var picked: Array = []
		var start := (map_seed+offset) % maxi(1,spread.size())
		for k in spread.size():
			var entry: Dictionary = spread[(start+k) % spread.size()]
			if picked.any(func(p): return p.position.distance_to(entry.position) < 60.0):
				continue
			picked.append(entry)
			if picked.size() == 2:
				break
		for k in picked.size():
			deposits.append({"id":"REE-%s%d" % [side.substr(0,1).to_upper(),k+1],"district":"central",
				"position":picked[k].position,"access":picked[k].access,"owner":"","capture":0.0,"resource":"rare_earth"})
		offset += 1

# Points just inside the central district's mountain edges, each with open ground straight outside it.
static func rare_earth_cells() -> Array:
	if Map.enabled:
		var result: Array = []
		var placement: Dictionary = Map.definition().placement
		var nodes: Array = placement.neutral_nodes.filter(func(n): return n.kind == "rare_earth" and not (Map.fronts and Map.forward_resource(n.id)))
		for pair: Array in ([] if Map.fronts else placement.starting_rare_earth_relocation_option.edge_outcrops_by_site.values()): nodes.append_array(pair)
		for node: Dictionary in nodes:
			var position := Map.point(node.position_m)
			result.append({"cell":Battlefield.cell_at(position),"access":Battlefield.cell_at(Map.point(node.open_approach_m)),"position":position})
		return result
	if not _ree_cells_cache.is_empty():
		return _ree_cells_cache
	for polygon: Array in Landforms.MOUNTAINS:
		for i in polygon.size():
			var from: Vector2 = polygon[i]
			var to: Vector2 = polygon[(i+1)%polygon.size()]
			var normal := (to-from).orthogonal().normalized()
			for k in range(1,floori(from.distance_to(to)/6.0)):
				var edge := from.move_toward(to,k*6.0)
				for outward: Vector2 in [normal,-normal]:
					var inside := edge-outward*REE_EDGE_DEPTH
					var outside := edge+outward*8.0
					if not Battlefield.BOUNDS.grow(-8.0).has_point(inside) or not Battlefield.BOUNDS.grow(-8.0).has_point(outside): continue
					if Landforms.kind_at(inside) != "Mountain" or Landforms.kind_at(outside) != "" or Landforms.kind_at(edge+outward*2.0) != "": continue
					_ree_cells_cache.append({"cell":Battlefield.cell_at(inside),"access":Battlefield.cell_at(outside),"position":inside})
	return _ree_cells_cache

func export_state() -> Dictionary:
	return {"deposits":deposits.duplicate(true),"delivered":delivered,"baseline":baseline_earned,"ore":ore_delivered,"steel":steel_made,
		"ree":ree_delivered,"chips":chips_made}

func import_state(state: Dictionary) -> void:
	if state.has("deposits"):
		deposits.assign(state.deposits.duplicate(true))
	delivered = state.delivered
	baseline_earned = state.baseline
	ore_delivered = state.ore
	steel_made = state.steel
	ree_delivered = state.ree
	chips_made = state.chips

# Canonical resources are copied once into packaged runtime data, never loaded from planning.
# Identity is independent of the active template; inactive anchors retain their resources too.
func _seed_scenario() -> void:
	var definition: Dictionary = Map.definition()
	var placement: Dictionary = definition.placement
	for node: Dictionary in placement.neutral_nodes:
		if node.kind == "oil": continue
		var deposit := {"id":node.id,"bundle_id":node.area,"home_site_id":"","credited_site_id":"","district":"central",
			"position":Map.point(node.position_m),"owner":"","capture":0.0,"resource":node.kind}
		if node.kind == "rare_earth": deposit["open_approach"] = Map.point(node.open_approach_m)
		deposits.append(deposit)
	for location: Dictionary in definition.layout.sites:
		var site: String = location.id
		var side := site.get_slice("_",0)
		var letter := side.substr(0,1).to_upper()
		var rare_index := 0
		for source: Dictionary in definition.source_audit.deposits:
			if source.id in placement.map_edit_20261126.removed_base_resources: continue
			if not ((source.resource == "gold" and source.id.begins_with("CEN-" if side == "blue" else "RED-")) or source.id.begins_with("IRN-"+letter) or source.id.begins_with("REE-"+letter)): continue
			var position := Map.site_anchor(site)+Map.base_relative(source.id,site)/World.METRES_PER_UNIT
			var deposit := {"id":site+":"+source.id,"source_id":source.id,"home_site_id":site,"credited_site_id":site,"district":"central",
				"position":position,"owner":source.owner,"capture":0.0,"resource":source.resource}
			if source.resource == "rare_earth":
				var edges: Array = placement.starting_rare_earth_relocation_option.edge_outcrops_by_site.get(site,[])
				if rare_index >= edges.size(): continue
				var edge: Dictionary = edges[rare_index]
				deposit.position = Map.point(edge.position_m)
				deposit["open_approach"] = Map.point(edge.open_approach_m)
				rare_index += 1
			deposits.append(deposit)

func deposit_by_id(id: String) -> Dictionary:
	for deposit: Dictionary in deposits:
		if deposit.id == id:
			return deposit
	return {}

# The nearest deposit of `resource` to `from`; with `owner`, only deposits that side owns.
func nearest_deposit(from: Vector2, owner := "*", resource := "gold", live := false) -> Dictionary:
	var best := {}
	for deposit: Dictionary in deposits:
		if deposit.get("resource","gold") != resource:
			continue
		if owner != "*" and deposit.owner != owner:
			continue
		if live and remaining(deposit) <= 0.0:
			continue
		if best.is_empty() or deposit.position.distance_to(from) < best.position.distance_to(from):
			best = deposit
	return best

# Player order: infantry `unit` goes to capture `deposit`. Returns an error text or "".
func order_capture(unit: Dictionary, deposit: Dictionary, forces) -> String:
	if unit.get("kind","") != "rifle" or unit.get("drone_role","") != "":
		return "Only infantry can capture"
	if deposit.is_empty():
		return "No gold deposit there"
	if deposit.owner == "blue":
		return "That deposit is already yours"
	if unit.position.distance_to(deposit.position) > CAPTURE_REACH*0.5 and not forces.submit_move(unit.id,deposit.position):
		return "Cannot reach the deposit"
	unit["capture"] = deposit.id
	return ""

# A cancelled, decommissioned or destroyed building gives back the deposit it claimed (Gold Mines too).
func release(building: Dictionary) -> void:
	var deposit := deposit_by_id(str(building.get("claimed_deposit","")))
	if not deposit.is_empty():
		deposit.owner = ""
		deposit.capture = 0.0

# The unclaimed deposit of `resource` within `reach` of `at`, or {}.
func free_deposit(resource: String, at: Vector2, reach := DEPOSIT_REACH) -> Dictionary:
	for deposit: Dictionary in deposits:
		if deposit.get("resource","gold") == resource and deposit.owner == "" and deposit.position.distance_to(at) <= reach:
			return deposit
	return {}

func _step_captures(delta: float, forces) -> void:
	captured.clear()
	for deposit: Dictionary in deposits:
		if deposit.owner == "blue" or deposit.get("resource","gold") != "gold":
			continue
		var holding := false
		for unit: Dictionary in forces._units.values():
			if unit.get("capture","") == deposit.id and unit.destination == null and unit.position.distance_to(deposit.position) <= CAPTURE_REACH:
				holding = true
				break
		if not holding:
			deposit.capture = 0.0
		elif not forces._enemies.values().any(func(e): return e.position.distance_to(deposit.position) <= CONTEST_REACH):
			deposit.capture += delta
			if deposit.capture >= CAPTURE_SECONDS:
				deposit.owner = "blue"
				deposit.capture = 0.0
				captured.append(deposit.id)
				for unit: Dictionary in forces._units.values():
					if unit.get("capture","") == deposit.id:
						unit.erase("capture")

static func _productions(production) -> Array:
	var list := [production]
	if production != null and "neighbours" in production:
		for other in production.neighbours:
			if other != null:
				list.append(other)
	return list

# The operational building of `kind` nearest `from`, or an empty dictionary.
func nearest_operational(production, kind: String, from: Vector2) -> Dictionary:
	var best := {}
	for prod in _productions(production):
		for building: Dictionary in prod.buildings.values():
			if building.kind != kind or not prod.operational(building.id):
				continue
			if best.is_empty() or building.position.distance_to(from) < best.position.distance_to(from):
				best = building
	return best

# Where a Miner of `resource` delivers: a Gold Mine for gold, otherwise its processor (Steel Mill, Chip Factory).
func nearest_sink(production, resource: String, from: Vector2) -> Dictionary:
	return nearest_operational(production,PROCESSORS[resource].building if PROCESSORS.has(resource) else GOLD_MINE,from)

# A Miner's resource is what the mine that built it produces; the mine tags it once.
static func resource_of_mine(kind: String) -> String:
	return {IRON_MINE:"iron",RARE_EARTH_MINE:"rare_earth"}.get(kind,"gold")

# Crowding (user, 2026-11-22): the first FULL_MINERS Miners loading at one deposit work at full rate; each extra one
# adds CROWD_LOSS less than the one before (the 4th at 80%, the 5th at 64%, ...).
static var FULL_MINERS := 3 # Workbook "Full-rate Miners per deposit".
static var CROWD_LOSS := 0.2 # Workbook "Extra Miner output loss (%)" / 100.
var _loaders: Dictionary = {} # deposit id -> Miners already counted this step

static func crowd_factor(rank: int) -> float:
	return pow(1.0-CROWD_LOSS,maxi(0,rank-FULL_MINERS))

# Miners working the same deposit as `unit` (heading there or loading), this one's place in that queue and the
# rate it loads at: for the Miner HUD. Empty `deposit` when it has none yet.
func crowd_info(unit: Dictionary, roster: Dictionary) -> Dictionary:
	var deposit: String = site_of(unit.get("mining",{}))
	var count := 0
	var rank := 0
	if deposit != "":
		for other: Dictionary in roster.values():
			if not other.get("miner",false): continue
			var job: Dictionary = other.get("mining",{})
			if site_of(job) != deposit or job.get("state","") not in ["to_deposit","loading"]: continue
			count += 1
			if other.id == unit.id: rank = count
	return {"deposit":deposit,"count":count,"rank":rank,"factor":crowd_factor(rank) if rank > 0 else 1.0}

# The deposit a Miner is working: the one it was sent to, assigned or automatic.
static func site_of(job: Dictionary) -> String:
	return job.get("site",job.get("deposit",""))

# Iron Ore and Rare Earth load at the same rate (economy design: 1.25 units/s each).
static func load_rate(resource: String) -> float:
	return LOAD_RATE if resource == "gold" else ORE_RATE

# The mine building that works a deposit of `resource`.
static func mine_of(resource: String) -> String:
	return {"iron":IRON_MINE,"rare_earth":RARE_EARTH_MINE}.get(resource,GOLD_MINE)

# Gold per second from baselines alone (the miners' deliveries come in bursts).
func baseline_rate(production) -> float:
	var total := 0.0
	for building: Dictionary in production.buildings.values():
		if building.kind == GOLD_MINE and production.operational(building.id):
			total += BASELINE*Production.staff_speed(building)
	return total

static func output_factor(_economy) -> float:
	return 1.0

# With `home`, only that site's Miners work for `economy`; `first` marks the tick's first site, which also
# advances the map-wide captures and crowding counts.
func step(delta: float, forces, production, economy, side := "blue", home := "", first := true) -> void:
	if delta <= 0.0 or not is_finite(delta):
		return
	for lost: Dictionary in forces.lost_claims: release(lost)
	forces.lost_claims.clear()
	var earned := baseline_rate(production)*delta
	economy.gold += earned
	if side == "blue":
		baseline_earned += earned
		if first: _step_captures(delta,forces)
	var roster: Dictionary = forces._enemies if side == "red" else forces._units
	if first:
		_loaders.clear()
		mined_out.clear()
	for unit: Dictionary in roster.values():
		if unit.get("miner",false) and (home == "" or unit.get("home_site_id","") == home):
			_work(unit,delta,forces,production,economy,side)
	_step_mills(delta,production,economy)

# Each operational processor refines its stored raw material ("ore"): a Steel Mill turns ORE_PER_STEEL
# Iron Ore into 1 Steel every STEEL_SECONDS, a Chip Factory REE_PER_CHIP Rare Earth into 1 Semiconductor
# Chip every CHIP_SECONDS. The output joins the side's shared stockpile.
func _step_mills(delta: float, production, economy) -> void:
	for building: Dictionary in production.buildings.values():
		if building.kind not in [STEEL_MILL,CHIP_FACTORY] or not production.operational(building.id):
			continue
		var chips: bool = building.kind == CHIP_FACTORY
		var per: float = REE_PER_CHIP if chips else ORE_PER_STEEL
		var seconds: float = CHIP_SECONDS if chips else STEEL_SECONDS
		var full: bool = production.hauled and Hauling.output(building) >= Hauling.output_cap()
		if full or building.get("ore",0.0) < per - 0.000001:
			building["refining"] = 0.0
			continue
		building["refining"] = building.get("refining",0.0)+delta*Production.staff_speed(building)
		if building.refining >= seconds - 0.000001:
			building.refining = 0.0
			building.ore -= per
			if production.hauled: # Held at the mill until a Cargo Truck collects it.
				building["output"] = Hauling.output(building)+1
			else:
				economy.add_stock("semiconductor_chips" if chips else "steel",1)
			if chips:
				chips_made += 1
			else:
				steel_made += 1

# Miner state machine: idle -> to_deposit -> loading -> to_mine -> (deliver) -> idle.
# A player move order interrupts a trip; the miner resumes when it stops moving. A Miner works the
# resource of the mine that built it: gold to a Gold Mine, Iron Ore to a Steel Mill.
func _work(unit: Dictionary, delta: float, forces, production, economy, side := "blue") -> void:
	if not unit.has("mining"):
		unit["mining"] = {"state":"idle","load":0.0,"goal":Vector2.ZERO}
	var job: Dictionary = unit.mining
	var resource: String = unit.get("resource","gold")
	match job.state:
		"idle":
			if unit.destination != null:
				return # A manual move is under way.
			# A trip that could not be routed waits before the next try: each try is a road search
			# (about 0.3 s on the two-site map), so retrying every tick stalled the game.
			if float(job.get("retry",0.0)) > 0.0:
				job.retry = maxf(0.0,float(job.retry)-delta)
				return
			if job.load >= CAPACITY - 0.000001:
				_haul(unit,job,forces,production)
			else:
				_go_to_deposit(unit,job,forces,production)
			if job.state == "idle": job["retry"] = RETRY_SECONDS
		"to_deposit":
			# Drive on to the claimed spot; if it cannot be reached exactly, anywhere in reach will do.
			if _arrived(unit,job,forces,0.5 if unit.destination != null else DEPOSIT_REACH):
				job.state = "loading"
		"loading":
			if unit.destination != null:
				job.state = "idle" # Ordered away mid-load; the load so far is kept.
				return
			var rank: int = _loaders.get(site_of(job),0)+1
			_loaders[site_of(job)] = rank
			var source := deposit_by_id(site_of(job))
			var left := INF if source.is_empty() else remaining(source)
			var taken := minf(minf(left,CAPACITY-job.load),load_rate(resource)*crowd_factor(rank)*delta)
			job.load += taken
			if not source.is_empty():
				source["amount"] = left-taken if left-taken > 0.000001 else 0.0
				if source.amount == 0.0 and left > 0.0: mined_out.append(source.id)
			if job.load >= CAPACITY - 0.000001:
				_haul(unit,job,forces,production)
			elif not source.is_empty() and source.amount == 0.0:
				job.erase("deposit")
				job.erase("site")
				if job.load > 0.0: _haul(unit,job,forces,production) # Take home what there was.
				else: job.state = "idle"
		"to_mine":
			if _arrived(unit,job,forces,MINE_REACH):
				_deliver(unit,job,production,economy,resource)
				job.state = "idle"

# Unload at the nearest sink: gold goes straight to the treasury; ore goes into the Steel Mill's store.
func _deliver(unit: Dictionary, job: Dictionary, production, economy, resource: String) -> void:
	if resource != "gold":
		var mill := nearest_sink(production,resource,unit.position)
		if mill.is_empty():
			return # The processor was lost; keep the load.
		mill["ore"] = mill.get("ore",0.0)+job.load
		if resource == "rare_earth":
			ree_delivered += job.load
		else:
			ore_delivered += job.load
	else:
		var paid: float = job.load*output_factor(economy)
		economy.gold += paid
		delivered += paid
	job.load = 0.0

# Player order: haul the current partial load to the nearest sink now. Returns an error text or "".
func deliver_early(unit: Dictionary, forces, production) -> String:
	var resource: String = unit.get("resource","gold")
	if not unit.has("mining") or unit.mining.load < 1.0:
		return "Nothing to deliver"
	if nearest_sink(production,resource,unit.position).is_empty():
		return "No %s to deliver to" % SINK_NAMES.get(resource,"Gold Mine")
	_haul(unit,unit.mining,forces,production)
	return "" if unit.mining.state == "to_mine" else "Cannot reach the delivery point"

static func _has_operational_mine(production, mine_kind: String, at: Vector2) -> bool:
	for prod in _productions(production):
		for b: Dictionary in prod.buildings.values():
			if b.kind == mine_kind and b.position.distance_to(at) <= (30.0 if mine_kind == IRON_MINE else 1.0) and prod.operational(b.id):
				return true
	return false

func assignment_error(unit: Dictionary, deposit: Dictionary, forces, production) -> String:
	if not unit.get("miner",false): return "Select a Miner"
	if deposit.is_empty(): return "Click a deposit"
	var resource: String = unit.get("resource","gold")
	if deposit.get("resource","gold") != resource:
		return "This Miner hauls %s" % RESOURCE_NAMES[resource]
	if resource != "gold" and deposit.owner != _side_of(unit,forces): return "You do not own this deposit" # Gold needs no claim (user, 2026-12-14).
	if remaining(deposit) <= 0.0: return "This deposit is mined out"
	if resource != "gold" and not _has_operational_mine(production,mine_of(resource),deposit.position):
		return "Build a %s %s this deposit" % [{"iron":"Iron Mine","rare_earth":"Rare Earth Mine"}[resource],"beside" if resource == "iron" else "on"]
	if nearest_sink(production,resource,unit.position).is_empty():
		return "No %s to deliver to" % SINK_NAMES[resource]
	return ""

# Explicit resource-site order. Preserve carried material and replace a previous trip only on success.
func assign_deposit(unit: Dictionary, deposit: Dictionary, forces, production) -> String:
	var error := assignment_error(unit,deposit,forces,production)
	if error != "": return error
	var spot := _free_spot(unit,deposit,forces)
	if not _move(unit,spot,forces):
		spot = deposit.position
		if not _move(unit,spot,forces): return "Cannot reach the deposit"
	var load_amount: float = unit.get("mining",{}).get("load",0.0)
	unit["mining"] = {"state":"to_deposit","load":load_amount,"goal":spot,"deposit":deposit.id,"site":deposit.id}
	return ""

# Explicit assignments persist over trips. Automatic gold uses the owned deposit nearest the sink;
# other automatic resources require their operational mine. Missing/invalid assigned sites stay idle.
func _go_to_deposit(unit: Dictionary, job: Dictionary, forces, production) -> void:
	var resource: String = unit.get("resource","gold")
	var mine := nearest_sink(production,resource,unit.position)
	if mine.is_empty():
		return
	var deposit := {}
	if job.has("deposit") and remaining(deposit_by_id(job.deposit)) <= 0.0:
		job.erase("deposit") # Its assigned deposit ran out: back to automatic.
	if job.has("deposit"):
		deposit = deposit_by_id(job.deposit)
		if assignment_error(unit,deposit,forces,production) != "": return
	elif resource != "gold":
		deposit = _worked_deposit(production,resource,mine.position,_side_of(unit,forces))
	else:
		deposit = nearest_deposit(mine.position,"*","gold",true)
	if deposit.is_empty():
		return
	job["site"] = deposit.id
	_dispatch(unit,job,forces,"to_deposit",_free_spot(unit,deposit,forces))
	if job.state == "idle": _dispatch(unit,job,forces,"to_deposit",deposit.position) # Spot unreachable.

# The first spot round the deposit that no other Miner working it has claimed (more than SPOTS Miners share).
func _free_spot(unit: Dictionary, deposit: Dictionary, forces) -> Vector2:
	var claimed: Array = []
	var roster: Dictionary = forces._enemies if _side_of(unit,forces) == "red" else forces._units
	for other: Dictionary in roster.values():
		var job: Dictionary = other.get("mining",{})
		if other.id != unit.id and site_of(job) == deposit.id and job.get("state","") in ["to_deposit","loading"]:
			claimed.append(job.goal)
	for i in SPOTS:
		var spot: Vector2 = deposit.position+Vector2.from_angle(TAU*i/SPOTS)*SPOT_RADIUS
		if claimed.all(func(at): return at.distance_to(spot) > 1.0): return spot
	return deposit.position

# The `resource` deposit nearest `from` that `side` owns and that has its operational mine beside it (on it for Rare Earth).
func _worked_deposit(production, resource: String, from: Vector2, side: String) -> Dictionary:
	var best := {}
	var mine_kind := mine_of(resource)
	for deposit: Dictionary in deposits:
		if deposit.get("resource","gold") != resource or deposit.owner != side or remaining(deposit) <= 0.0:
			continue
		if not _has_operational_mine(production,mine_kind,deposit.position):
			continue
		if best.is_empty() or deposit.position.distance_to(from) < best.position.distance_to(from):
			best = deposit
	return best

func _haul(unit: Dictionary, job: Dictionary, forces, production) -> void:
	var mine := nearest_sink(production,unit.get("resource","gold"),unit.position)
	if mine.is_empty():
		job.state = "idle"
		return
	_dispatch(unit,job,forces,"to_mine",mine.position)

func _dispatch(unit: Dictionary, job: Dictionary, forces, state: String, goal: Vector2) -> void:
	job.state = state
	job.goal = goal
	if unit.position.distance_to(goal) > 0.0 and not _move(unit,goal,forces):
		job.state = "idle"

# True once the miner is within reach. A destination other than the job's goal means the
# player redirected the miner, which drops the trip back to idle (the load is kept).
func _arrived(unit: Dictionary, job: Dictionary, forces, reach: float) -> bool:
	if unit.position.distance_to(job.goal) <= reach:
		_move(unit,unit.position,forces) # Stop here.
		return true
	if unit.destination == null:
		if not _move(unit,job.goal,forces):
			job.state = "idle"
	elif unit.destination != job.goal:
		job.state = "idle"
	return false

static func _side_of(unit: Dictionary, forces) -> String:
	return "red" if forces._enemies.has(unit.id) else "blue"

# Player Miners take a player move order; red Miners are routed directly.
static func _move(unit: Dictionary, goal: Vector2, forces) -> bool:
	if forces._units.has(unit.id):
		return forces.submit_move(unit.id,goal)
	return forces._assign_route(unit,goal)

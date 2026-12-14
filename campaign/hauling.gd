extends RefCounted

# Factory stores, producer output, Embassy and station ferrying and automatic Cargo Truck hauling
# (planning/logistics-center.md, steps 2 and 3).
# Everything lives on the building and truck dictionaries, so saves carry it.
const Data = preload("res://campaign/production_data.gd")
const Diplomacy = preload("res://campaign/diplomacy.gd")
const Rail = preload("res://campaign/rail.gd")

const PRODUCERS := {"steel_mill":"steel","chip_factory":"semiconductor_chips","munitions_foundry":"advanced_munitions"}
# Haul priority per building ("haul_priority", default Normal).
const PRIORITY_NAMES := ["Off","Low","Normal","High"]
const NORMAL := 2
const PERIOD := 1.0 # Seconds between job assignments.
const RETRY := 10.0 # A building no truck can reach is skipped this long.

static func store_cap() -> int:
	return maxi(1,int(Data.SETTINGS.get("factory_store_cap",10.0)))

static func ammo_store_cap(good: String) -> int:
	return maxi(1,int(Data.SETTINGS.get(good + "_store_cap",3600.0 if good == "ammo_bullets" else (150.0 if good == "ammo_shells" else 600.0))))

static func ammo_held_cap(good: String) -> int:
	return ammo_store_cap(good) * 2

static func target_cap(good: String) -> int:
	return ammo_store_cap(good) if good in Data.AMMO_GOODS else store_cap()

static func output_cap() -> int:
	return maxi(1,int(Data.SETTINGS.get("producer_output_cap",20.0)))

# Materials a building holds in its own store. Gold and Fuel stay site-wide; the Logistics Center is the store.
static func materials(kind: String) -> Array[String]:
	var out: Array[String] = []
	if kind == "logistics_center" or not Data.BUILDINGS.has(kind):
		return out
	var found := {}
	match kind:
		"munitions_foundry":
			found = {"steel":true,"semiconductor_chips":true}
		"ammo_cache":
			found = {"ammo_bullets":true,"ammo_shells":true,"ammo_rockets":true}
		"barracks":
			found = {"advanced_munitions":true,"ammo_bullets":true,"ammo_shells":true} # SA-7 + basic ammo.
		"vehicle_factory":
			found = {"ammo_bullets":true,"ammo_rockets":true}
		"artillery_factory":
			found = {"ammo_shells":true}
		"helo_factory":
			found = {"ammo_bullets":true,"ammo_rockets":true}
		"air_factory", "airstrip":
			found = {"ammo_bullets":true}
	for product: String in Data.BUILDINGS[kind].get("products",[]):
		for good: String in Diplomacy.production_inputs(kind,product):
			found[good] = true
	for good: String in Rail.CARGO_GOODS:
		if found.has(good) and good not in ["gold","fuel"]:
			out.append(good)
	return out

static func stored(building: Dictionary, good: String) -> int:
	return int(building.get("stores",{}).get(good,0))

static func add_store(building: Dictionary, good: String, amount: int) -> void:
	if not building.has("stores"):
		building["stores"] = {}
	building.stores[good] = stored(building,good)+amount

static func output(building: Dictionary) -> int:
	return int(building.get("output",0))

static func uav_cap() -> int:
	return maxi(1,int(Data.SETTINGS.get("uav_output_cap",10.0)))

# "held" is the multi-good pool: the UAV Factory's uncollected UAVs, and the Embassy's imports and export goods.
static func held(building: Dictionary, good: String) -> int:
	return int(building.get("held",{}).get(good,0))

static func add_held(building: Dictionary, good: String, amount: int) -> void:
	if not building.has("held"):
		building["held"] = {}
	building.held[good] = held(building,good)+amount

# Goods a truck may collect here: {good: amount}.
static func collectable(building: Dictionary) -> Dictionary:
	var out := {}
	if PRODUCERS.has(building.kind):
		out[PRODUCERS[building.kind]] = output(building)
	else:
		for good: String in building.get("held",{}):
			# The Embassy keeps what unloaded export orders are waiting for.
			out[good] = held(building,good)-int(building.get("wanted",{}).get(good,0))
	for good: String in out.keys():
		if out[good] <= 0:
			out.erase(good)
	return out

# What it is short of: {good: [amount, target]}.
static func shortfall(building: Dictionary) -> Dictionary:
	var out := {}
	if building.kind == "embassy":
		for good: String in building.get("wanted",{}):
			out[good] = [int(building.wanted[good])-held(building,good),int(building.wanted[good])]
	else:
		for good: String in materials(building.kind):
			var cap := target_cap(good)
			out[good] = [cap-stored(building,good),cap]
	return out

# Station ferry setting per good: 1 sends the Center's stock to the station, -1 brings it back, 0 leaves it.
# All six UAV types share the "uav" setting.
const FERRY_GOODS := ["steel","semiconductor_chips","advanced_munitions","fuel","gold","uav"]

static func ferry(station: Dictionary, good: String) -> int:
	return int(station.get("ferry",{}).get("uav" if good in Rail.UAV_GOODS else good,0))

static func set_ferry(station: Dictionary, good: String, mode: int) -> void:
	if not station.has("ferry"):
		station["ferry"] = {}
	station.ferry[good] = mode

# Automatic station ferrying (user, 2026-12-09): `demand` is what trains about to load here are told to take,
# `keep` what an export waiting for its train holds, and `hold_all` is set while a train here loads "everything
# available" (nothing is returned then). Hubs are left to the trade system.
static func auto_plan(forces, side: String, station: Dictionary) -> Dictionary:
	var plan := {"demand":{},"keep":{},"hold_all":false,"skip":bool(station.get("export_hub",false))}
	for train: Dictionary in forces.rail.trains.values():
		var order: Dictionary = train.get("order",{})
		if order.get("source","") != station.id or String(order.get("phase","")) not in ["move_load","load"]:
			continue
		if order.manifest.is_empty():
			plan.hold_all = true
		for line: Dictionary in order.manifest:
			plan.demand[line.good] = int(plan.demand.get(line.good,0))+int(line.amount)
	var site: String = station.get("home_site_id","")
	var book = forces.trade_book(site)
	if book != null and forces.rail_link(side,site) == station.id:
		for entry: Dictionary in book.orders:
			if entry.get("train",false):
				plan.keep[entry.resource] = int(plan.keep.get(entry.resource,0))+int(entry.get("staged",0))
	return plan

static func priority(building: Dictionary) -> int:
	return clampi(int(building.get("haul_priority",NORMAL)),0,PRIORITY_NAMES.size()-1)

# One pass for one side: give every idle hauling truck of each site with a Logistics Center a job.
# `forces` is untyped to avoid a preload cycle; `blocked` is {building id: seconds left}.
static func assign(forces, side: String, roster: Dictionary, blocked: Dictionary) -> void:
	var buildings: Dictionary = forces.route_buildings(side)
	for center: Dictionary in forces.freight_endpoints(side):
		if center.kind != "site":
			continue
		var site: String = center.site_id
		var bank = forces._site_economy_ref(site,side)
		if bank == null:
			continue
		var local: Array = buildings.values().filter(func(b): return b.get("side","blue") == side \
			and (site == "" or b.get("home_site_id","") == site) \
			and float(b.get("hp",0.0)) > 0.0 and float(b.get("build_remaining",0.0)) <= 0.000001)
		var trucks: Array = roster.values().filter(func(u): return u.get("cargo_truck",false) and (site == "" or u.get("home_site_id","") == site))
		for truck: Dictionary in trucks:
			if not truck.get("haul",true) or truck.has("freight_order") or truck.destination != null or not truck.get("cargo",[]).is_empty():
				continue
			if not Rail.clean_freight(truck.get("freight",{})).is_empty():
				# An interrupted run: take the load back to the Center.
				forces._begin_freight_order(truck,side,"deliver","",center.id,[])
				continue
			var jobs := _jobs(forces,local,trucks,bank,truck.position,center.id,blocked)
			_add_export_jobs(jobs,forces,side,site,trucks,bank,truck.position,center.id,blocked)
			for job: Dictionary in jobs:
				if forces._begin_freight_order(truck,side,"trip",job.source,job.dest,job.manifest) == "":
					truck.freight_order["haul"] = job.building
					if job.has("export"): truck.freight_order["export"] = job.export
					if job.get("stage",false): truck.freight_order["stage"] = true
					break
				blocked[job.building] = RETRY
	_restock_outposts(forces,side,roster,blocked)

# Outpost restock (playtest 2026-12-14): once an outpost Logistics Center's own ammunition falls to RESTOCK_AT of its
# starting stock, the idle hauling Cargo Truck nearest the side's rear Logistics Center takes the shortfall there from
# the rear stockpile. One run per outpost at a time; it runs after every site's own jobs.
const RESTOCK_AT := 0.75

static func _restock_outposts(forces, side: String, roster: Dictionary, blocked: Dictionary) -> void:
	var centers: Array = forces.freight_endpoints(side).filter(func(c): return c.kind == "site")
	var hubs: Array = centers.filter(func(c): return not c.has("local_freight"))
	if hubs.is_empty(): return
	var trucks: Array = roster.values().filter(func(u): return u.get("cargo_truck",false))
	for outpost: Dictionary in centers:
		if not outpost.has("local_freight") or blocked.has(outpost.id) \
				or trucks.any(func(t): return t.get("freight_order",{}).get("dest","") == outpost.id): continue
		hubs.sort_custom(func(a,b): return a.position.distance_to(outpost.position) < b.position.distance_to(outpost.position))
		var hub: Dictionary = hubs[0]
		var bank = forces._site_economy_ref(hub.site_id,side)
		if bank == null: continue
		var load := {}
		var manifest := []
		for good: String in Data.AMMO_GOODS:
			var target := int(Data.SETTINGS.get("outpost_"+good,0))
			var have := int(outpost.local_freight.get(good,0))
			if target <= 0 or have > target*RESTOCK_AT: continue
			var amount := mini(mini(target-have,int(bank.stockpiles.get(good,0))),Rail.max_addable(load,good))
			if amount <= 0: continue
			load[good] = amount
			manifest.append({"good":good,"amount":amount})
		if manifest.is_empty(): continue
		var idle: Array = trucks.filter(func(t): return t.get("haul",true) and not t.has("freight_order") and t.destination == null \
			and t.get("cargo",[]).is_empty() and Rail.clean_freight(t.get("freight",{})).is_empty())
		if idle.is_empty(): return
		idle.sort_custom(func(a,b): return a.position.distance_to(hub.position) < b.position.distance_to(hub.position))
		if forces._begin_freight_order(idle[0],side,"trip",hub.id,outpost.id,manifest) == "":
			idle[0].freight_order["haul"] = outpost.building_id
		else:
			blocked[outpost.id] = RETRY

# Waiting exports, taken from the Center to the site's Export Hub. They rank by the Embassy's haul priority and,
# within it, like a half-full producer: urgent factories go first, but a steady trickle of small pickups cannot
# keep an export waiting for ever. Station ferrying still comes last.
const EXPORT_NEED := 0.5
static func _add_export_jobs(jobs: Array, forces, side: String, site: String, trucks: Array, bank, from: Vector2, center_id: String, blocked: Dictionary) -> void:
	var book = forces.trade_book(site)
	var hub: Dictionary = forces.export_hub(side,site)
	if book == null or hub.is_empty() or blocked.has(hub.id):
		return
	var rank := NORMAL
	for building: Dictionary in forces.route_buildings(side).values():
		if building.kind == "embassy" and building.get("side","blue") == side and (site == "" or building.get("home_site_id","") == site):
			rank = priority(building)
			break
	if rank == 0:
		return
	var coming := {} # Order id -> amount trucks are on their way to load.
	var taken := {} # Good -> amount other trucks are about to take from stock.
	for truck: Dictionary in trucks:
		var order: Dictionary = truck.get("freight_order",{})
		if order.get("source","") != center_id or order.get("phase","") not in ["move_load","load"]:
			continue
		for line: Dictionary in order.manifest:
			taken[line.good] = int(taken.get(line.good,0))+int(line.amount)
			if order.has("export"):
				coming[order.export] = int(coming.get(order.export,0))+int(line.amount)
	for entry: Dictionary in book.orders:
		if not entry.get("hub",false):
			continue
		var good: String = entry.resource
		var stock: int = int(bank.stockpiles.get(good,0))-int(taken.get(good,0))
		var amount := mini(mini(book.hub_waiting(entry)-int(coming.get(entry.id,0)),stock),Rail.max_addable({},good))
		if amount <= 0:
			continue
		# Train mode: trucks bring the goods to the station joined to the hub (straight to the hub if the track is cut).
		var link: String = forces.rail_link(side,site) if entry.get("train",false) else ""
		var job := {"building":hub.id,"source":center_id,"dest":"station:"+String(link if link != "" else hub.id),"manifest":[{"good":good,"amount":amount}],
			"rank":rank,"need":EXPORT_NEED,"far":from.distance_to(hub.position),"export":entry.id,"stage":link != ""}
		var at := 0 # Keep the list's order: ahead of anything ranked or needed less.
		while at < jobs.size() and (jobs[at].rank > rank or (jobs[at].rank == rank and jobs[at].need > EXPORT_NEED)):
			at += 1
		jobs.insert(at,job)
		break # One export load is offered per truck; the oldest order first.

# Open jobs, best first: higher priority, then the emptier factory or fuller producer, then the nearer.
# Station ferrying comes after factories and producers of the same priority.
static func _jobs(forces, local: Array, trucks: Array, bank, from: Vector2, center_id: String, blocked: Dictionary) -> Array:
	# What other trucks are already doing: loads still to be taken from the Center or a station, goods on
	# the way to each building, and buildings already being collected from.
	var reserved := {}
	var coming := {}
	var collecting := {}
	for truck: Dictionary in trucks:
		var order: Dictionary = truck.get("freight_order",{})
		if order.is_empty():
			continue
		var loading: bool = order.phase in ["move_load","load"]
		if loading and order.source != center_id:
			collecting[String(order.source).trim_prefix("building:").trim_prefix("station:")] = true
		var lines: Dictionary = {}
		if loading:
			for line: Dictionary in order.manifest:
				lines[line.good] = int(line.amount)
				if order.source == center_id: reserved[line.good] = int(reserved.get(line.good,0))+int(line.amount)
		else:
			lines = truck.get("freight",{})
		var bid: String = String(order.get("dest","")).trim_prefix("building:").trim_prefix("station:")
		for good: String in lines:
			coming[bid+good] = int(coming.get(bid+good,0))+int(lines[good])
	var center: Dictionary = forces.freight_endpoint(center_id)
	var in_stock := func(good: String) -> int:
		var available := floori(bank.gold) if good == "gold" else int(bank.stockpiles.get(good,0))
		if center.has("local_freight"): available = int(center.local_freight.get(good,0))
		return available-int(reserved.get(good,0))
	var jobs := []
	for building: Dictionary in local:
		var rank := priority(building)
		if rank == 0 or blocked.has(building.id):
			continue
		var station: bool = building.kind == "rail_station"
		var endpoint: String = ("station:" if station else "building:")+building.id
		var far := from.distance_to(building.position)
		var job := func(source: String, dest: String, manifest: Array, need: float) -> void:
			if not manifest.is_empty():
				jobs.append({"building":building.id,"source":source,"dest":dest,"manifest":manifest,"rank":rank,"need":need,"far":far})
		var out := {} # Goods to bring to the Center.
		var wanted := {} # Goods to take there: {good: [short, target]}.
		if station:
			var inventory: Dictionary = forces.rail.stations.get(building.id,{}).get("inventory",{})
			var plan := auto_plan(forces,building.get("side","blue"),building)
			for good: String in Rail.CARGO_GOODS:
				var mode := ferry(building,good)
				if mode < 0 and int(inventory.get(good,0)) > 0:
					out[good] = int(inventory[good])
				elif mode > 0:
					wanted[good] = [1000000,0]
				elif mode == 0 and not plan.skip: # Auto: bring what trains here need, return what nobody needs.
					var held := int(inventory.get(good,0))
					var need := int(plan.demand.get(good,0))
					if need > held:
						wanted[good] = [need-held,need]
					elif not plan.hold_all and held-need-int(plan.keep.get(good,0)) > 0:
						out[good] = held-need-int(plan.keep.get(good,0))
		else:
			out = collectable(building)
			wanted = shortfall(building)
		if not collecting.has(building.id):
			var load := {}
			var manifest := []
			var fill := 0.0
			for good: String in Rail.CARGO_GOODS:
				var amount := mini(int(out.get(good,0)),Rail.max_addable(load,good))
				if amount <= 0:
					continue
				load[good] = amount
				manifest.append({"good":good,"amount":amount})
				var cap := output_cap() if PRODUCERS.has(building.kind) else (ammo_held_cap(good) if good in Data.AMMO_GOODS else uav_cap())
				fill = maxf(fill,float(out[good])/cap)
			job.call(endpoint,center_id,manifest,-1.0 if station else fill)
		var load := {}
		var manifest := []
		var need := 0.0
		for good: String in Rail.CARGO_GOODS:
			if not wanted.has(good):
				continue
			var short: int = int(wanted[good][0])-int(coming.get(building.id+good,0))
			var amount := mini(mini(short,in_stock.call(good)),Rail.max_addable(load,good))
			if amount <= 0:
				continue
			load[good] = amount
			manifest.append({"good":good,"amount":amount})
			if not station:
				need = maxf(need,float(short)/maxi(1,int(wanted[good][1])))
		job.call(center_id,endpoint,manifest,-1.0 if station else need)
	jobs.sort_custom(func(a,b):
		if a.rank != b.rank: return a.rank > b.rank
		if not is_equal_approx(a.need,b.need): return a.need > b.need
		return a.far < b.far)
	return jobs

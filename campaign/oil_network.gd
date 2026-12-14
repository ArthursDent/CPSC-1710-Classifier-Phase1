extends RefCounted

const World = preload("res://shared/world.gd")
const Field = preload("res://campaign/battlefield.gd")
const Map = preload("res://shared/two_site_map.gd")
const Data = preload("res://campaign/production_data.gd")
const SECTION := 5.0/(4000.0/960.0) # One pipe piece: 5 m (user, 2026-11-26).
const SEED_GRID := 20.0 # Reservoir positions snap to this grid.
const SNAP := 8.0
const PIPE_SNAP_M := 25.0
const WELLS_PER_BASIN := 3 # Wells cluster in each area (user, 2026-11-22)...
const MIN_SPACING := 50.0/(4000.0/960.0) # ...at least 50 m apart.
const SIDES := [Vector2i.LEFT,Vector2i.RIGHT,Vector2i.UP,Vector2i.DOWN]
# Accessible lowland search areas. The two on the home sides sit about 500 m from their base (user, 2026-11-26).
const BASINS := [Vector2(350,380),Vector2(750,385),Vector2(460,390),Vector2(140,-270),Vector2(160,780)]
var map_seed := 0
var reservoirs: Array[Dictionary] = []
var pipes := {} # Built grid sections, the only ones that carry anything. Buildings do not substitute for pipe.
var sites := {} # Paid sections waiting for a Bulldozer (user, 2026-11-26): cell -> {"remaining","attended"}.
var revision := 0
var _cache := {} # site id -> [signature, groups]; sites sharing one network keep separate groups.

func _init(seed_value := 0) -> void:
	reseed(seed_value)

func reseed(seed_value: int) -> void:
	map_seed = seed_value
	reservoirs.clear()
	pipes.clear()
	sites.clear()
	revision += 1
	Field.sync_pipes(pipes)
	if Map.enabled:
		_seed_scenario()
		_cache.clear()
		Field.sync_pipes(pipes)
		return
	var rng := RandomNumberGenerator.new()
	rng.seed = seed_value
	var basin_candidates: Array = []
	for basin: Vector2 in BASINS:
		var candidates: Array[Vector2] = []
		for y in range(-40,41,10):
			for x in range(-40,41,10):
				var at := (((basin+Vector2(x,y))/SEED_GRID).floor()+Vector2.ONE*0.5)*SEED_GRID
				if World.terrain_at(at) == "Open" and World.passable(at,"technical") and not World.on_hill(at):
					if not candidates.has(at): candidates.append(at)
		if not candidates.is_empty():
			reservoirs.append({"id":"OIL-%d" % (reservoirs.size()+1),"position":candidates[rng.randi_range(0,candidates.size()-1)],"known":false})
		basin_candidates.append(candidates)
	# The rest of each cluster: the first well of every basin is unchanged, so these come after all of them.
	for candidates: Array in basin_candidates:
		for extra in WELLS_PER_BASIN-1:
			var open: Array[Vector2] = []
			for at: Vector2 in candidates:
				if reservoirs.all(func(r): return r.position.distance_to(at) >= MIN_SPACING): open.append(at)
			if open.is_empty(): break
			reservoirs.append({"id":"OIL-%d" % (reservoirs.size()+1),"position":open[rng.randi_range(0,open.size()-1)],"known":false})
	_cache.clear()

func _seed_scenario() -> void:
	var definition: Dictionary = Map.definition()
	for node: Dictionary in definition.placement.neutral_nodes:
		if node.kind == "oil":
			reservoirs.append({"id":node.id,"bundle_id":node.area,"home_site_id":"","credited_site_id":"","position":Map.point(node.position_m),"known":false})
	var edit: Dictionary = definition.placement.map_edit_20261126
	for location: Dictionary in definition.layout.sites:
		var site: String = location.id
		var side := site.get_slice("_",0)
		var ids: Array = ["OIL-1","OIL-6","OIL-7"] if side == "blue" else ["OIL-2","OIL-8","OIL-9"]
		for source: Dictionary in definition.source_audit.oil:
			if not ids.has(source.id) or source.id in edit.removed_base_resources: continue
			reservoirs.append({"id":site+":"+source.id,"source_id":source.id,"home_site_id":site,"credited_site_id":site,
				"position":Map.site_anchor(site)+Map.base_relative(source.id,site)/World.METRES_PER_UNIT,"known":false})
		var number := 0
		for relative: Array in edit.added_base_oil_m.get(site,[]): # The farther wells, when this map defines them.
			number += 1
			reservoirs.append({"id":"%s:OIL-N%d" % [site,number],"source_id":"OIL-N%d" % number,"home_site_id":site,"credited_site_id":site,
				"position":Map.site_anchor(site)+Vector2(relative[0],relative[1])/World.METRES_PER_UNIT,"known":false})

static func cell(at: Vector2) -> Vector2i:
	return Vector2i((at/SECTION).floor())

static func centre(at: Vector2i) -> Vector2:
	return (Vector2(at)+Vector2.ONE*0.5)*SECTION

# Prefer an existing section near the cursor, then an oil terminal's tie-in cell.
func snap_cell(at: Vector2, buildings: Dictionary, anchor: Variant = null) -> Vector2i:
	var hovered := cell(at)
	# A direct click on a one-section break must still repair that cell.
	var adjacent := 0
	for direction: Vector2i in SIDES:
		var neighbor := hovered+direction
		if pipes.has(neighbor) or sites.has(neighbor): adjacent += 1
	if adjacent >= 2 and not pipes.has(hovered) and not sites.has(hovered): return hovered
	var best := hovered
	var reach := PIPE_SNAP_M/World.METRES_PER_UNIT
	var distance := reach*reach
	var cells := ceili(reach/SECTION)
	for y in range(hovered.y-cells,hovered.y+cells+1):
		for x in range(hovered.x-cells,hovered.x+cells+1):
			var candidate := Vector2i(x,y)
			if candidate == anchor and candidate != hovered: continue
			var d := centre(candidate).distance_squared_to(at)
			if d < distance and (pipes.has(candidate) or sites.has(candidate)):
				best = candidate
				distance = d
	if best != hovered or pipes.has(best) or sites.has(best): return best
	for building: Dictionary in buildings.values():
		if building.kind not in ["oil_well","refinery"] or float(building.hp) <= 0.0: continue
		var half := Data.footprint_m(building.kind,building.get("axis",Vector2i.DOWN))*0.5/World.METRES_PER_UNIT
		var offset: Vector2 = at-building.position
		var edge: Vector2 = building.position+offset.clamp(-half,half)
		var d := edge.distance_squared_to(at)
		var candidate := cell(edge)
		if candidate != anchor and d < distance and placement_error(candidate) == "":
			best = candidate
			distance = d
	return best

static func section_cost() -> float:
	return maxf(0.0,float(Data.SETTINGS.get("pipeline_section_cost",5.0))) # One 5 m piece (user, 2026-11-26).

static func section_seconds() -> float:
	return maxf(0.1,float(Data.SETTINGS.get("pipeline_section_seconds",2.0)))

func export_state() -> Dictionary:
	return {"seed":map_seed,"reservoirs":reservoirs.duplicate(true),"pipes":pipes.duplicate(),"sites":sites.duplicate(true)}

func import_state(state: Dictionary) -> void:
	map_seed = state.seed
	reservoirs.assign(state.reservoirs.duplicate(true))
	pipes = state.pipes.duplicate()
	sites = state.sites.duplicate(true)
	revision += 1
	Field.sync_pipes(pipes)
	_cache.clear()
	Field.sync_pipes(pipes)

func discover(revealers: Dictionary) -> void:
	# Read the revealers once; most syncs have no unknown reservoir left, or test ~100 revealers against each.
	if reservoirs.all(func(r): return r.known): return
	var at := PackedVector2Array()
	var sight := PackedFloat64Array()
	for revealer: Dictionary in revealers.values():
		at.append(revealer.at)
		sight.append(float(revealer.sight))
	discover_points(at,sight)

# The same from revealer positions and sight radii in metres (world.revealer_points).
func discover_points(at: PackedVector2Array, sight: PackedFloat64Array) -> void:
	for reservoir: Dictionary in reservoirs:
		if reservoir.known: continue
		var point := World.to_metres(reservoir.position)
		for i in at.size():
			if point.distance_to(at[i]) <= sight[i]:
				reservoir.known = true
				break

# Crude left under a reservoir (user, 2026-11-26: finite). One without an "amount" yet is untouched.
static func remaining(reservoir: Dictionary) -> float:
	return float(reservoir.get("amount",Data.SETTINGS.get("oil_reservoir_amount",2500.0)))

func site_at(at: Vector2, known_only := false) -> Dictionary:
	for reservoir: Dictionary in reservoirs:
		if (not known_only or reservoir.known) and reservoir.position.distance_to(at) <= SNAP:
			return reservoir
	return {}

func placement_error(at: Vector2i) -> String:
	_sync_land()
	var known: Variant = _placement.get(at)
	if known != null: return known
	if _placement.size() >= 200000: _placement.clear() # A wide route search can touch ~400k pieces; bound the memory.
	var point := centre(at)
	var error := ""
	if not World.BOUNDS.has_point(point): error = "Outside the theatre"
	elif World.terrain_at(point) not in ["Open","Hills","Woods","Road"] or not World.passable(point,"technical"):
		error = "Pipes need accessible land; route around water and mountains"
	_placement[at] = error
	return error

# Passability changes only with the map, roads and bridges: the commander's oil view floods the whole
# network several times per decision, so edges and pieces are remembered until one of those changes.
static var _edges := {}
static var _placement := {} # piece -> placement_error
static var _routes := {} # Vector4i(from, to) -> route; routes read only placement_error, so they share its land key.
static var _edges_key := []
static func _sync_land() -> void:
	var key := [Map.enabled,Map.generation,Field.road_revision,Field.road_cells.size(),Field.bridge_cells.size()]
	if key != _edges_key:
		_edges.clear()
		_placement.clear()
		_routes.clear()
		_edges_key = key

static func edge_clear(from: Vector2i, to: Vector2i) -> bool:
	_sync_land()
	var edge := Vector4i(from.x,from.y,to.x,to.y)
	var known: Variant = _edges.get(edge)
	if known != null: return known
	var clear := true
	for fraction in [0.25,0.5,0.75]:
		if not World.passable(centre(from).lerp(centre(to),fraction),"technical"):
			clear = false
			break
	_edges[edge] = clear
	return clear

# Cardinal route of 5 m pieces: a dog-leg when it is clear, else a search in a window grown until a way round is found.
func route(from: Vector2i, to: Vector2i) -> Array[Vector2i]:
	_sync_land()
	var key := Vector4i(from.x,from.y,to.x,to.y)
	if not _routes.has(key):
		if _routes.size() >= 4096: _routes.clear()
		_routes[key] = _route(from,to)
	return _routes[key].duplicate()

func _route(from: Vector2i, to: Vector2i) -> Array[Vector2i]:
	if placement_error(from) != "" or placement_error(to) != "": return []
	for corner: Vector2i in [Vector2i(to.x,from.y),Vector2i(from.x,to.y)]:
		var path := _dog_leg(from,corner,to)
		if not path.is_empty(): return path
	for margin: int in [24,96,320]:
		var window := Rect2i(from,Vector2i.ONE).expand(to).expand(to+Vector2i.ONE).grow(margin)
		var grid := AStarGrid2D.new()
		grid.region = window
		grid.diagonal_mode = AStarGrid2D.DIAGONAL_MODE_NEVER
		grid.update()
		for y in range(window.position.y,window.end.y):
			for x in range(window.position.x,window.end.x):
				if placement_error(Vector2i(x,y)) != "": grid.set_point_solid(Vector2i(x,y))
		var found := grid.get_id_path(from,to)
		if not found.is_empty():
			var result: Array[Vector2i] = []
			result.assign(found)
			return result
	return []

# Straight to `corner`, then straight to `to`; empty when any piece on the way is blocked.
func _dog_leg(from: Vector2i, corner: Vector2i, to: Vector2i) -> Array[Vector2i]:
	var path: Array[Vector2i] = [from]
	for stop: Vector2i in [corner,to]:
		while path.back() != stop:
			var next: Vector2i = path.back()+(stop-path.back()).sign()
			if placement_error(next) != "": return []
			path.append(next)
	return path

func quote(sections: Array) -> float:
	var unique := {}
	for at: Vector2i in sections:
		if not pipes.has(at) and not sites.has(at): unique[at] = true
	return unique.size()*section_cost()

func build(sections: Array, economy) -> String:
	if sections.is_empty(): return "No pipe route across this land"
	for at: Vector2i in sections:
		var error := placement_error(at)
		if error != "": return error
	if not economy.spend(quote(sections)): return "Needs %dg for this pipe route" % ceili(quote(sections))
	for at: Vector2i in sections:
		if not pipes.has(at) and not sites.has(at): sites[at] = {"remaining":section_seconds(),"attended":false}
	revision += 1
	return ""

func remove(at: Vector2i) -> void:
	var built := pipes.erase(at)
	if sites.erase(at) or built:
		revision += 1
		if built: Field.sync_pipes(pipes)

# A standing Bulldozer advances at most three nearby sections at once.
func step_construction(delta: float, builders: Array[Vector2], reach: float) -> void:
	var built := false
	var attending := {}
	for from: Vector2 in builders:
		var nearby: Array = sites.keys().filter(func(at): return from.distance_to(centre(at)) <= reach)
		nearby.sort_custom(func(a,b): return from.distance_squared_to(centre(a)) < from.distance_squared_to(centre(b)))
		for at: Vector2i in nearby.slice(0,3): attending[at] = true
	for at: Vector2i in sites.keys():
		var site: Dictionary = sites[at]
		site.attended = attending.has(at)
		if not site.attended: continue
		site.remaining = maxf(0.0,float(site.remaining)-delta)
		if site.remaining <= 0.000001:
			sites.erase(at)
			pipes[at] = true
			built = true
			revision += 1
	if built: Field.sync_pipes(pipes)

func components(production) -> Array:
	var active: Array = production.buildings.values().filter(func(b): return b.kind in ["oil_well","refinery"] and production.operational(b.id))
	var signature := str(revision)
	for building: Dictionary in active: signature += str([building.id,building.kind,building.position])
	var cached: Array = _cache.get(production.home_site_id,[])
	if not cached.is_empty() and cached[0] == signature: return cached[1]
	var groups: Array = []
	_cache[production.home_site_id] = [signature,groups]
	var seen := {}
	for start: Vector2i in pipes:
		if seen.has(start): continue
		var members := {start:true}
		var queue: Array[Vector2i] = [start]
		seen[start] = true
		var index := 0
		while index < queue.size():
			var current := queue[index]
			index += 1
			for direction: Vector2i in SIDES:
				var next := current+direction
				if pipes.has(next) and not seen.has(next) and edge_clear(current,next):
					seen[next] = true
					members[next] = true
					queue.append(next)
		var group := {"wells":[],"refineries":[]}
		for building: Dictionary in active:
			if tie_in(building,members) == null: continue
			if building.kind == "refinery": group.refineries.append(building)
			elif not site_at(building.position).is_empty(): group.wells.append(building)
		groups.append(group)
	return groups

# The piece in `pieces` that touches a building (under its footprint or beside it), nearest its centre, or null.
# bounds, when given, holds every piece: a footprint outside it ties in nowhere.
static func tie_in(building: Dictionary, pieces: Dictionary, bounds := Rect2i()) -> Variant:
	var half := Data.footprint_m(building.kind,building.get("axis",Vector2i.DOWN))*0.5/World.METRES_PER_UNIT+Vector2.ONE*SECTION
	var low := cell(building.position-half)
	var high := cell(building.position+half)
	if bounds.has_area() and not bounds.intersects(Rect2i(low,high-low+Vector2i.ONE)): return null
	var best: Variant = null
	var best_distance := INF
	for y in range(low.y,high.y+1):
		for x in range(low.x,high.x+1):
			var at := Vector2i(x,y)
			if not pieces.has(at): continue
			var distance: float = centre(at).distance_squared_to(building.position)
			if distance < best_distance:
				best = at
				best_distance = distance
	return best

func connected(production, id: String) -> bool:
	for group: Dictionary in components(production):
		if not group.wells.is_empty() and not group.refineries.is_empty() and (group.wells+group.refineries).any(func(b): return b.id == id): return true
	return false

# The existing Commander test starts with prepared infrastructure for each side.
# A normal new player game starts without wells or pipe; this is scenario setup.
func prepare_base(production, home: Vector2) -> void:
	for well: Dictionary in production.buildings.values():
		if well.kind != "oil_well": continue
		var sites := reservoirs.duplicate()
		if Map.enabled:
			sites = sites.filter(func(s): return s.get("home_site_id","") == production.home_site_id)
		sites.sort_custom(func(a,b): return a.position.distance_squared_to(home) < b.position.distance_squared_to(home))
		for site: Dictionary in sites:
			if production.buildings.values().any(func(b): return b.id != well.id and b.position.distance_to(site.position) < 14.0): continue
			well.position = site.position
			site.known = true
			break
		for refinery: Dictionary in production.buildings.values():
			if refinery.kind == "refinery":
				for at: Vector2i in route(cell(well.position),cell(refinery.position)):
					pipes[at] = true
					if Map.enabled and absf(centre(at).x - home.x) * World.METRES_PER_UNIT <= 150.0:
						Field.road_cells[Vector2i(at.x + Field.FINE_BASE, at.y)] = true
				break
	revision += 1
	Field.sync_pipes(pipes)

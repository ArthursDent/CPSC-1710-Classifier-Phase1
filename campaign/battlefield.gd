extends RefCounted

const Sector := preload("res://shared/sector.gd")
const Landforms := preload("res://shared/landforms.gd")
const Map := preload("res://shared/two_site_map.gd")
const CELL_SIZE := 20
const WOODS_RADIUS := 38.0
const ROAD_HALF_WIDTH := 5.0
const DEFAULT_ROAD := [Vector2(-10, 305), Vector2(184, 260), Vector2(403, 274),
	Vector2(550, 208), Vector2(685, 216), Vector2(980, 90)]
static var ROAD: Array = DEFAULT_ROAD.duplicate()
# The first six are the original groves (tests and the Woodland picket rely on them); the rest chain
# them into connected forests (user request, 2026-11-14). Overlapping circles form one wood.
const DEFAULT_GROVES := [Vector2(35, 82), Vector2(335, 110), Vector2(480, 147),
	Vector2(761, 381), Vector2(90, 470), Vector2(660, 302),
	# North: a long wood from the north-west ridge across to the north mountain's foot.
	Vector2(290, 95), Vector2(245, 85), Vector2(205, 95), Vector2(385, 125), Vector2(430, 132),
	Vector2(525, 160), Vector2(565, 150), Vector2(160, 102), Vector2(105, 85), Vector2(65, 82),
	# Picket wood, running south-east to the south-eastern grove.
	Vector2(700, 320), Vector2(735, 345), Vector2(625, 285), Vector2(595, 300),
	# West: a wood along the edge from the road down to the river.
	Vector2(60, 435), Vector2(45, 395), Vector2(40, 350), Vector2(125, 440),
	# East, below Eastgate.
	Vector2(790, 225), Vector2(830, 255), Vector2(750, 200),
	# West, astride the import/export trucks' path to the Construction Center (user, 2026-11-26).
	Vector2(62, 314)]
# The woods in use: the drawn map, or a seeded layout for one headless match (shared/terrain_seed.gd).
static var GROVES: Array = DEFAULT_GROVES.duplicate()
static var BOUNDS: Rect2:
	get: return Map.BOUNDS if Map.enabled else Rect2(Vector2.ZERO,Sector.WORLD_SIZE)
# Walls, trenches and minefields are built in 5 m pieces on a fine grid (user, 2026-11-22). Their keys live in
# the same `structures` / work-site dictionaries as the coarse bunker/road cells but are offset by FINE_BASE so
# the two key spaces never collide.
const FINE := 5.0/(4000.0/960.0) # One piece: 5 m in map units.
const FINE_BASE := 1 << 20
const FINE_KINDS := ["wall","trench","minefield","road"]
const NEAR_DETOUR := 150.0 # Longest order that detours round wall pieces directly on the fine grid.
const PIECE_FRACTION := FINE/CELL_SIZE # A piece's share of the old whole-cell cost/time.

var structures: Dictionary = {}
var structure_positions: Dictionary = {} # Bunker cell -> chosen position inside its reserved cell.
var structure_sides: Dictionary = {} # Work cell (minefield, bunker, trench...) -> owning side ("blue" or "red"); missing defaults to "blue".
var rock_obstacles: Array[Rect2] = [] # Rendered rock footprints, in map units; shared by both factions.
var navigation_obstacles: Array[Rect2] = [] # Buildings for one synchronous combined route search.
var _rock_cells := {} # Coarse spatial buckets keep local orders independent of scenery count.
var _clearing_grid: AStarGrid2D
var _clearing_grid_key := []

func set_rock_obstacles(footprints: Array[Rect2]) -> void:
	rock_obstacles = footprints.duplicate()
	_rock_cells.clear()
	for index in rock_obstacles.size():
		var rect := rock_obstacles[index]
		var low := cell_at(rect.position)
		var high := cell_at(rect.end)
		for y in range(low.y,high.y+1):
			for x in range(low.x,high.x+1):
				_rock_cells.get_or_add(Vector2i(x,y),[]).append(index)

func rock_at(point: Vector2) -> bool:
	for rect: Rect2 in navigation_obstacles:
		if rect.has_point(point): return true
	for index: int in _rock_cells.get(cell_at(point),[]):
		if rock_obstacles[index].has_point(point): return true
	return false

func _rocks_clear(start: Vector2, target: Vector2) -> bool:
	var low := cell_at(start.min(target))
	var high := cell_at(start.max(target))
	var candidates := {}
	for y in range(low.y,high.y+1):
		for x in range(low.x,high.x+1):
			for index: int in _rock_cells.get(Vector2i(x,y),[]): candidates[index] = true
	var rectangles: Array[Rect2] = navigation_obstacles.duplicate()
	for index: int in candidates: rectangles.append(rock_obstacles[index])
	for rect: Rect2 in rectangles:
		# Units spawned inside a footprint may leave it, like a unit leaving its production bay.
		if rect.has_point(start): continue
		if Geometry2D.segment_intersects_segment(start,target,rect.position,Vector2(rect.end.x,rect.position.y)) != null \
			or Geometry2D.segment_intersects_segment(start,target,Vector2(rect.end.x,rect.position.y),rect.end) != null \
			or Geometry2D.segment_intersects_segment(start,target,rect.end,Vector2(rect.position.x,rect.end.y)) != null \
			or Geometry2D.segment_intersects_segment(start,target,Vector2(rect.position.x,rect.end.y),rect.position) != null:
			return false
	return true

func _rocks_in_window(window: Rect2) -> Array[Rect2]:
	var result: Array[Rect2] = []
	var seen := {}
	var low := cell_at(window.position)
	var high := cell_at(window.end)
	for y in range(low.y,high.y+1):
		for x in range(low.x,high.x+1):
			for index: int in _rock_cells.get(Vector2i(x,y),[]): seen[index] = true
	for index: int in seen:
		if rock_obstacles[index].intersects(window,true): result.append(rock_obstacles[index])
	return result
var _vehicle_solids: Array[Vector2i] = []
var _map_generation := -1
const SIGHT_RAY_CACHE_MAX := 50000
var _sight_rays := {} # Exact terrain-ray results only; walls/smoke/visibility are never cached.
var _pass_has_walls: Variant = null # bool for one synchronous pass that changes no structure (begin_wall_pass), else null.
var _sight_generation := -1
static var _road_generation := 0 # Legacy startup must not discard a fixture's explicitly seeded roads.
# Mountain road pieces built by Bulldozers (economy design, 2026-11-14; 5 m pieces since 2026-11-22). Each finished
# piece (a fine key) is a vehicle-passable Road; a road is a chain of orthogonally touching pieces that starts at
# open ground. Global like the terrain it edits; Forces clears it for a new game.
static var road_cells: Dictionary = {} # fine Vector2i -> true
# The fronts map's wide roads (user, 2026-11-28): [hub end, far end, side] in map units. Their road cells are also in
# `paved_cells`, which the view draws as one ribbon per road instead of a model per piece.
static var main_roads: Array = []
static var paved_cells: Dictionary = {}
# Bridged river and trench pieces: fine key -> bridge number. One river span shares a number. Global like roads.
static var bridge_cells: Dictionary = {}
# Built oil pipeline pieces: fine key -> true (synced from OilNetwork.pipes). Pipes block vehicles unless a road or bridge crosses them.
static var pipe_cells: Dictionary = {}
static var pipe_revision := 0

static func sync_pipes(pipes: Dictionary) -> void:
	pipe_cells.clear()
	for cell: Vector2i in pipes:
		pipe_cells[Vector2i(cell.x + FINE_BASE, cell.y)] = true
	pipe_revision += 1

static func new_bridge_id() -> int:
	var highest := 0
	for id: int in bridge_cells.values(): highest = maxi(highest,id)
	return highest+1

# Roads and bridges: the pieces that let a vehicle cross a landform.
static func _crossing(key: Vector2i) -> bool:
	return road_cells.has(key) or bridge_cells.has(key)

static func _has_crossings() -> bool:
	return not road_cells.is_empty() or not bridge_cells.is_empty()

# An unbridged trench stops vehicles (user, 2026-11-26); infantry walk in and out.
func _trench_at(key: Vector2i) -> bool:
	return structures.get(key,"") == "trench" and not bridge_cells.has(key)

# An unroaded pipe stops vehicles; roads and bridges can cross over it.
func _pipe_at(key: Vector2i) -> bool:
	return pipe_cells.has(key) and not road_cells.has(key) and not bridge_cells.has(key)

func _vehicle_obstacle_at(key: Vector2i) -> bool:
	return _trench_at(key) or _pipe_at(key)

# True when the leg enters an unbridged trench or unroaded pipe piece. The piece it starts on does not count, so a vehicle can drive out.
func _vehicle_obstacle_blocks(start: Vector2, end: Vector2) -> bool:
	var own := fine_key(start)
	var last := own
	var steps := maxi(1,ceili(start.distance_to(end)/(FINE*0.25)))
	for i in steps+1:
		var key := fine_key(start.lerp(end,float(i)/steps))
		if key == last: continue # About four samples land in each piece; test it once.
		last = key
		if key != own and _vehicle_obstacle_at(key): return true
	return false

func _has_vehicle_obstacles() -> bool:
	if not pipe_cells.is_empty():
		for cell: Vector2i in pipe_cells:
			if not road_cells.has(cell) and not bridge_cells.has(cell): return true
	for cell: Vector2i in structures:
		if structures[cell] == "trench" and not bridge_cells.has(cell): return true
	return false
var _coarse_roads: Dictionary = {} # coarse cell -> Array of the road pieces inside it (route helper)
var _coarse_roads_key := [] # [road_revision, road count, bridge count] the cache was built from
var _coarse_grids := {} # vehicle bool -> AStarGrid2D over coarse cells, rebuilt with the map, roads or solids
var _coarse_grids_key := []
# Bumped on every change to road_cells / bridge_cells made through game rules or a save restore. Route caches also
# compare the set sizes, so fixtures that add or remove pieces directly still invalidate them.
static var road_revision := 0


static func terrain_at(point: Vector2) -> String:
	_sync_definition()
	if Map.enabled:
		var terrain := Map.terrain_at(point)
		return "Road" if terrain != "" and road_cells.has(fine_key(point)) else terrain
	var landform := Landforms.kind_at(point)
	if not landform.is_empty():
		if landform == "River" and bridge_cells.has(fine_key(point)): return "Road"
		return "Road" if landform == "Mountain" and road_cells.has(fine_key(point)) else landform
	if not road_cells.is_empty() and road_cells.has(fine_key(point)): return "Road"
	for i in range(1, ROAD.size()):
		var closest := Geometry2D.get_closest_point_to_segment(point, ROAD[i - 1], ROAD[i])
		if point.distance_squared_to(closest) <= ROAD_HALF_WIDTH * ROAD_HALF_WIDTH:
			return "Road"
	for grove: Vector2 in GROVES:
		if point.distance_squared_to(grove) <= WOODS_RADIUS * WOODS_RADIUS:
			return "Woods"
	if Landforms.on_hill(point):
		return "Hills"
	return "Open"


static func speed_factor(point: Vector2, kind: String) -> float:
	if Map.enabled and (not point.is_finite() or not BOUNDS.has_point(point)): return 0.0
	match terrain_at(point):
		"River":
			return 0.42 if kind == "rifle" else 0.0
		"Mountain":
			return 0.55 if kind == "rifle" else 0.0
		"Road":
			return 1.12 if kind == "rifle" else 1.35
		"Woods":
			return 0.80 if kind == "rifle" else 0.55
		"Hills":
			return 0.85 if kind == "rifle" else 0.70
	return 1.0


static func in_woods(point: Vector2) -> bool:
	return terrain_at(point) == "Woods"


static func _landform_at(point: Vector2) -> String:
	# kind_at tests mountains only (the two-site map has no rivers). terrain_at also walks every wood and
	# hill, which made route searches several times slower.
	if Map.enabled:
		return Map.kind_at(point)
	return Landforms.kind_at(point)


# _landform_at for every fine piece of `region` (piece coordinates, no FINE_BASE), row by row, as Map.KINDS indices.
static func _landforms_in(region: Rect2i) -> PackedByteArray:
	if Map.enabled: return Map.kinds_in(region,FINE)
	var kinds := PackedByteArray()
	for y in range(region.position.y,region.end.y):
		for x in range(region.position.x,region.end.x):
			kinds.append(Map.KINDS.find(Landforms.kind_at((Vector2(x,y)+Vector2(0.5,0.5))*FINE)))
	return kinds


static func passable(point: Vector2, kind: String) -> bool:
	_sync_definition()
	if not point.is_finite() or not BOUNDS.has_point(point) or kind == "rifle":
		return point.is_finite() and BOUNDS.has_point(point)
	var landform := _landform_at(point)
	return landform.is_empty() or (landform == "Mountain" and road_cells.has(fine_key(point))) \
		or (landform == "River" and bridge_cells.has(fine_key(point)))


# True when the cell holds mountain (its edge or centre touches a mountain polygon). Rivers do not count.
static func is_mountain_cell(cell: Vector2i) -> bool:
	var rect := Rect2(Vector2(cell*CELL_SIZE),Vector2.ONE*CELL_SIZE)
	return _mountains().any(func(polygon): return _cell_touches_polygon(rect,polygon))


# True when a vehicle can drive across the whole cell: no river or mountain edge touches it.
static func is_open_cell(cell: Vector2i) -> bool:
	if not BOUNDS.has_point(center_of(cell)):
		return false
	var rect := Rect2(Vector2(cell*CELL_SIZE),Vector2.ONE*CELL_SIZE)
	return not _obstacles().any(func(polygon): return _cell_touches_polygon(rect,polygon))


# Empty string when a Bulldozer may build a road piece at fine key `key`. Roads go on any dry ground (user,
# 2026-11-26); a mountain piece must also touch open ground, a built road piece or (`pending`) another piece of the
# same order, so the Bulldozer can reach it.
static func road_error(key: Vector2i, pending: Dictionary = {}) -> String:
	_sync_definition()
	var centre := key_center(key)
	if not BOUNDS.has_point(centre):
		return "Outside the Stonecross district"
	if road_cells.has(key):
		return "Already a road"
	var landform := _landform_at(centre)
	if landform == "River":
		return "Roads cannot cross a river"
	if landform != "Mountain":
		return ""
	for step: Vector2i in [Vector2i.LEFT,Vector2i.RIGHT,Vector2i.UP,Vector2i.DOWN]:
		var other := key+step
		if road_cells.has(other) or pending.has(other):
			return ""
		var other_centre := key_center(other)
		if BOUNDS.has_point(other_centre) and _landform_at(other_centre) == "":
			return ""
	return "A mountain road must start beside open ground or another road"


# A mine's own pad: a 4 x 4 block of mountain pieces (20 m) around its deposit becomes road, so the Bulldozer only
# has to join it to open ground.
static func pave_pad(point: Vector2) -> void:
	_sync_definition()
	var origin := fine_key(point)
	for dx in range(-2,2):
		for dy in range(-2,2):
			var key := origin+Vector2i(dx,dy)
			if _landform_at(key_center(key)) == "Mountain":
				road_cells[key] = true
	road_revision += 1


# True when a vehicle can drive the whole straight leg: every sample (twice per piece) is open ground, a road piece on a
# mountain or a bridge on a river.
static func road_drivable(start: Vector2, end: Vector2) -> bool:
	_sync_definition()
	if Map.enabled: # The same samples, tested in one kernel call; only mountain and ravine ones come back.
		var hits := Map.segment_kinds(start,end,FINE*0.5,FINE,FINE_BASE)
		for i in range(0,hits.size(),3):
			var key := Vector2i(hits[i],hits[i+1])
			if (hits[i+2] == 1 and not road_cells.has(key)) or (hits[i+2] == 2 and not bridge_cells.has(key)):
				return false
		return true
	var steps := maxi(1,ceili(start.distance_to(end)/(FINE*0.5)))
	for i in steps+1:
		var point := start.lerp(end,float(i)/steps)
		var landform := _landform_at(point)
		if (landform == "Mountain" and not road_cells.has(fine_key(point))) or (landform == "River" and not bridge_cells.has(fine_key(point))):
			return false
	return true


# The road pieces inside each coarse cell, rebuilt when the road or bridge set changes.
func _roads_by_cell() -> Dictionary:
	var key := [road_revision,road_cells.size(),bridge_cells.size()]
	if _coarse_roads_key != key:
		_coarse_roads.clear()
		for piece: Vector2i in road_cells.keys()+bridge_cells.keys().filter(func(k): return _landform_at(key_center(k)) == "River"):
			var cell := cell_at(key_center(piece))
			if not _coarse_roads.has(cell): _coarse_roads[cell] = []
			_coarse_roads[cell].append(piece)
		_coarse_roads_key = key
	return _coarse_roads


# One coarse A* grid per unit class, kept until the map, the road set or the landform cells change.
func _coarse_grid(vehicle: bool) -> AStarGrid2D:
	if vehicle and _vehicle_solids.is_empty():
		_cache_landform_cells()
	var roads := _roads_by_cell() if vehicle else {}
	var key := [Map.generation,BOUNDS,_coarse_roads_key,_vehicle_solids.size(),pipe_revision,pipe_cells.size()]
	if _coarse_grids_key != key:
		_coarse_grids.clear()
		_coarse_grids_key = key
	if _coarse_grids.has(vehicle): return _coarse_grids[vehicle]
	var grid := AStarGrid2D.new()
	grid.region = Rect2i(Vector2i.ZERO, Vector2i((BOUNDS.size / CELL_SIZE).ceil()))
	grid.diagonal_mode = AStarGrid2D.DIAGONAL_MODE_ONLY_IF_NO_OBSTACLES
	grid.update()
	if vehicle:
		for cell in _vehicle_solids:
			if not roads.has(cell): # A mountain cell holding road pieces is open; the legs inside it are routed on the 5 m grid.
				grid.set_point_solid(cell)
	_coarse_grids[vehicle] = grid
	return grid


# The road piece of `cell` nearest `to`, as a map point.
func _road_port(cell: Vector2i, to: Vector2) -> Vector2:
	var best := center_of(cell)
	var best_distance := INF
	for key: Vector2i in _roads_by_cell().get(cell,[]):
		var at := key_center(key)
		if at.distance_squared_to(to) < best_distance:
			best_distance = at.distance_squared_to(to)
			best = at
	return best


static func cell_at(point: Vector2) -> Vector2i:
	return Vector2i((point / CELL_SIZE).floor())


static func fine_key(point: Vector2) -> Vector2i:
	return Vector2i(floori(point.x/FINE)+FINE_BASE,floori(point.y/FINE))


static func is_fine(key: Vector2i) -> bool:
	return key.x >= FINE_BASE/2


static func is_fine_kind(kind: String) -> bool:
	return FINE_KINDS.has(kind)


# The work-site/structure key for `kind` at `point`: a 5 m piece or a coarse cell.
static func work_key(kind: String, point: Vector2) -> Vector2i:
	return fine_key(point) if is_fine_kind(kind) else cell_at(point)


static func key_center(key: Vector2i) -> Vector2:
	if is_fine(key): return (Vector2(key.x-FINE_BASE,key.y)+Vector2(0.5,0.5))*FINE
	return center_of(key)


# The wall/trench/minefield piece under `point`, or "".
func piece_at(point: Vector2) -> String:
	var kind: String = structures.get(fine_key(point),"")
	return kind if is_fine_kind(kind) else ""


func wall_at(point: Vector2) -> bool:
	return structures.get(fine_key(point),"") == "wall"


static func center_of(cell: Vector2i) -> Vector2:
	return (Vector2(cell) + Vector2(0.5, 0.5)) * CELL_SIZE


func structure_position(cell: Vector2i) -> Vector2:
	if is_fine(cell): return key_center(cell)
	return structure_positions.get(cell,center_of(cell)) if structures.get(cell) == "bunker" else center_of(cell)


func remove_structure(cell: Vector2i) -> void:
	structures.erase(cell)
	structure_positions.erase(cell)
	structure_sides.erase(cell)


func place(kind: String, point: Vector2, side: String = "blue") -> bool:
	if kind not in ["wall", "bunker", "minefield"] or not point.is_finite() or not BOUNDS.has_point(point):
		return false
	var cell := work_key(kind,point)
	if structures.has(cell):
		return false
	structures[cell] = kind
	structure_positions.erase(cell)
	structure_sides[cell] = side
	return true


func route(start: Vector2, target: Vector2, kind: String = "rifle") -> PackedVector2Array:
	_sync_map_generation()
	if not passable(target, kind):
		return PackedVector2Array()
	if not passable(start, kind):
		var out := _nearest_passable(start, kind)
		if out == Vector2.INF: return PackedVector2Array()
		var onward := route(out, target, kind)
		if onward.is_empty() and out != target: return onward
		onward.insert(0, out)
		return onward
	var start_cell := cell_at(start)
	var target_cell := cell_at(target)
	if wall_at(start) or wall_at(target) or rock_at(target):
		return PackedVector2Array()
	var vehicle := kind != "rifle"
	if vehicle and _vehicle_obstacle_at(fine_key(target)):
		return PackedVector2Array() # Vehicles cannot stop in an open trench or on an unroaded pipe.
	if _travel_clear(start, target, vehicle):
		return PackedVector2Array([target])
	# Only 5 m wall pieces in the way: step round them on the fine grid. Going through coarse cell centres
	# instead would send units round the whole 83 m cell a single piece stands in.
	if start.distance_to(target) <= NEAR_DETOUR and _terrain_clear(start, target, vehicle) and (_has_walls() or not rock_obstacles.is_empty() or not navigation_obstacles.is_empty() or (vehicle and _has_vehicle_obstacles())):
		var near := _fine_route(start, target, vehicle)
		if not near.is_empty():
			return near

	var grid := _coarse_grid(vehicle)
	if vehicle:
		start_cell = _anchor(grid, start)
		target_cell = _anchor(grid, target)
		if start_cell.x < 0 or target_cell.x < 0:
			return _road_only_route(start,target)
	var cells := grid.get_id_path(start_cell, target_cell)
	if cells.is_empty():
		return _road_only_route(start,target) if vehicle else PackedVector2Array()

	# Anchor both off-center endpoints inside their own cells before turning.
	var path := PackedVector2Array()
	var previous := start
	var roads_here := _roads_by_cell() if vehicle else {}
	for cell: Vector2i in cells:
		var center := center_of(cell)
		if roads_here.has(cell): center = _road_port(cell,previous) # Steer through a piece of road, not the cell centre.
		if center != previous:
			path.append(center)
			previous = center
	if previous != target:
		path.append(target)
	var routed := _detour_walls(start,path,vehicle)
	if routed.is_empty() and vehicle and Map.enabled:
		return _clearing_route(start,target)
	return routed


# The closest piece centre a unit may stand on, within three pieces (the edge slivers it can be stranded in).
func _nearest_passable(point: Vector2, kind: String) -> Vector2:
	var best := Vector2.INF
	var origin := fine_key(point)
	for dy in range(-3,4):
		for dx in range(-3,4):
			var at := key_center(origin+Vector2i(dx,dy))
			if passable(at,kind) and not wall_at(at) and not rock_at(at) and (best == Vector2.INF or point.distance_squared_to(at) < point.distance_squared_to(best)):
				best = at
	return best


# Delivery trucks follow a player-built road when it is quicker than ploughing through woods (user, 2026-11-26):
# a weighted search over 5 m cells. Empty when no road helps, and the ordinary route is used.
const WOODS_COST := 12.0
const OFF_ROAD_COST := 1.875
const ROAD_SEARCH_MARGIN := 60.0
# `max_cells` > 0 gives up (empty) on a larger search window: haulers and builders route this way on every order.
static var _search_ground := {} # fine key -> terrain, for road_preferred_route; cleared with the map.
static var _built_roads := [] # road pieces built in play (not paved), for road_preferred_route
static var _built_roads_key := []
func road_preferred_route(a: Vector2, b: Vector2, max_cells := 0) -> PackedVector2Array:
	if road_cells.is_empty() or not passable(a,"technical") or not passable(b,"technical"):
		return PackedVector2Array()
	var window := Rect2(a,Vector2.ZERO).expand(b).grow(ROAD_SEARCH_MARGIN).intersection(BOUNDS)
	# The wide pre-built roads have their own cheap routing (Forces._main_road_route), so only roads built in play are
	# worth this search; counting the wide ones made every Miner order search about 10,000 cells (playtest 2026-11-28).
	# Scanning all ~11,000 road pieces for that cost ~3.5 ms a call, so the built ones are kept apart.
	var built_key := [Map.generation,road_revision,road_cells.size(),paved_cells.size()]
	if _built_roads_key != built_key:
		_built_roads = road_cells.keys().filter(func(k: Vector2i) -> bool: return not paved_cells.has(k))
		_built_roads_key = built_key
	if not _built_roads.any(func(k: Vector2i) -> bool: return window.has_point(key_center(k))):
		return PackedVector2Array()
	var origin := Vector2i((window.position/FINE).floor())
	var grid_size := Vector2i((window.size/FINE).ceil())+Vector2i.ONE
	if max_cells > 0 and grid_size.x * grid_size.y > max_cells:
		return PackedVector2Array()
	var grid := AStarGrid2D.new()
	grid.region = Rect2i(origin,grid_size)
	grid.diagonal_mode = AStarGrid2D.DIAGONAL_MODE_ONLY_IF_NO_OBSTACLES
	grid.update()
	var kinds := _landforms_in(grid.region) # passable(at,"technical"), batched: one terrain call per search, not per piece.
	var index := -1
	for y in range(grid.region.position.y,grid.region.end.y):
		for x in range(grid.region.position.x,grid.region.end.x):
			index += 1
			var cell := Vector2i(x,y)
			var key := cell+Vector2i(FINE_BASE,0)
			var at := key_center(key)
			if road_cells.has(key): continue
			var kind := kinds[index] # Road pieces are skipped above, so a mountain piece here has none.
			if not BOUNDS.has_point(at) or kind == 1 or (kind == 2 and not bridge_cells.has(key)) or structures.get(key,"") == "wall" or _vehicle_obstacle_at(key):
				grid.set_point_solid(cell)
				continue
			# The ground under a cell without a road never changes within a map, and looking it up in the woods is most of
			# the search's time, so each answer is kept (playtest 2026-11-28 lag).
			var ground: String = _search_ground.get(key,"")
			if ground == "":
				ground = terrain_at(at)
				_search_ground[key] = ground
			grid.set_point_weight_scale(cell,WOODS_COST if ground == "Woods" else (1.0 if ground == "Road" else OFF_ROAD_COST))
	var from := Vector2i((a/FINE).floor())
	var to := Vector2i((b/FINE).floor())
	if not grid.region.has_point(from) or not grid.region.has_point(to) or grid.is_point_solid(from) or grid.is_point_solid(to):
		return PackedVector2Array()
	var cells := grid.get_id_path(from,to)
	var points := PackedVector2Array()
	for i in range(1,cells.size()-1): # Keep only the turns, so the truck stays on the pieces it searched.
		if cells[i]-cells[i-1] != cells[i+1]-cells[i]:
			points.append((Vector2(cells[i])+Vector2(0.5,0.5))*FINE)
	if not cells.is_empty(): points.append(b)
	return points


# A mine pad or road end the coarse cells cannot reach may still be joined piece by piece.
func _road_only_route(start: Vector2, target: Vector2) -> PackedVector2Array:
	# A 20-unit cell can be touched by mountains on both sides of a legal clearing.
	# Keep a finer, cached terrain graph for long orders instead of rejecting that lane.
	if Map.enabled:
		var route := _clearing_route(start,target)
		if not route.is_empty(): return route
	return _fine_route(start,target,true)

const CLEARING_STEP := 5.0
func _clearing_route(start: Vector2, target: Vector2) -> PackedVector2Array:
	var cache_key := [Map.generation,road_revision,road_cells.size(),bridge_cells.size()]
	if _clearing_grid == null or _clearing_grid_key != cache_key:
		_clearing_grid = AStarGrid2D.new()
		_clearing_grid.region = Rect2i(Vector2i.ZERO,Vector2i((BOUNDS.size/CLEARING_STEP).ceil()))
		_clearing_grid.diagonal_mode = AStarGrid2D.DIAGONAL_MODE_ONLY_IF_NO_OBSTACLES
		_clearing_grid.update()
		var kinds := Map.kinds_in(_clearing_grid.region,CLEARING_STEP)
		var index := 0
		for y in _clearing_grid.region.size.y:
			for x in _clearing_grid.region.size.x:
				var cell := Vector2i(x,y)
				var at := (Vector2(cell)+Vector2(0.5,0.5))*CLEARING_STEP
				if kinds[index] != 0 and not passable(at,"technical"):
					_clearing_grid.set_point_solid(cell)
				index += 1
		_clearing_grid_key = cache_key
	var a := Vector2i((start/CLEARING_STEP).floor())
	var b := Vector2i((target/CLEARING_STEP).floor())
	if not _clearing_grid.region.has_point(a) or not _clearing_grid.region.has_point(b): return PackedVector2Array()
	if _clearing_grid.is_point_solid(a) or _clearing_grid.is_point_solid(b): return PackedVector2Array()
	var cells := _clearing_grid.get_id_path(a,b)
	if cells.is_empty(): return PackedVector2Array()
	var points := PackedVector2Array()
	for i in range(1,cells.size()-1):
		if cells[i]-cells[i-1] != cells[i+1]-cells[i]:
			points.append((Vector2(cells[i])+Vector2(0.5,0.5))*CLEARING_STEP)
	points.append(target)
	return _detour_walls(start,points,true)


# The coarse route ignores 5 m walls and mountain road pieces; any leg they block is replaced by a fine-grid detour.
func _detour_walls(start: Vector2, path: PackedVector2Array, vehicle: bool) -> PackedVector2Array:
	var obstacles := vehicle and _has_vehicle_obstacles()
	if not _has_walls() and not obstacles and rock_obstacles.is_empty() and navigation_obstacles.is_empty() and not vehicle:
		return path
	var result := PackedVector2Array()
	var from := start
	for i in path.size():
		var point := path[i]
		if i < path.size()-1 and (wall_at(point) or rock_at(point) or (obstacles and _vehicle_obstacle_at(fine_key(point)))):
			continue # A coarse cell centre can fall on a wall, trench or pipe piece; route past it instead.
		var escaping := vehicle and not passable(from,"technical") and point.is_equal_approx(_nearest_passable(from,"technical"))
		if _travel_clear(from,point,vehicle) or (escaping and clear_segment(from,point) and _rocks_clear(from,point) and not _vehicle_obstacle_blocks(from,point)):
			result.append(point)
		else:
			var detour := _narrow_detour(from,point,vehicle)
			if detour.is_empty(): detour = _fine_route(from,point,vehicle)
			if detour.is_empty():
				# An unreachable detour must never silently retain an illegal leg.
				return PackedVector2Array()
			result.append_array(detour)
		from = point
	return result


# A long blocked leg is fine-routed only across its blocked middle: straight runs, verified clear, lead in from
# each end. The 5 m search over a whole 1.4 km leg cost ~16 ms a unit (Red hub attack, 227 ms tick, 2026-12-17).
# Empty when the leg is short, the saving small or the narrow search fails; the caller then searches the whole leg.
const NARROW_MIN_LEG := 200.0 # Map units; shorter legs keep the whole-leg search.
const NARROW_RUN_UP := 40.0 # Kept off the blocked stretch at each end, room to turn.
const NARROW_STEP := 10.0 # Precision of the clear-run search.
func _narrow_detour(a: Vector2, b: Vector2, vehicle: bool) -> PackedVector2Array:
	var length := a.distance_to(b)
	if length < NARROW_MIN_LEG: return PackedVector2Array()
	var enter := maxf(0.0,_clear_run(a,b,vehicle,false)-NARROW_RUN_UP)
	var leave := maxf(0.0,_clear_run(b,a,vehicle,true)-NARROW_RUN_UP)
	if enter+leave < NARROW_MIN_LEG*0.5 or enter+leave >= length: return PackedVector2Array()
	var p := a.move_toward(b,enter)
	var q := b.move_toward(a,leave)
	var middle := _fine_route(p,q,vehicle)
	if middle.is_empty(): return PackedVector2Array()
	var result := PackedVector2Array()
	if enter > 0.0: result.append(p)
	result.append_array(middle) # Ends at q.
	if leave > 0.0: result.append(b)
	return result

# Longest distance from `from` toward `to` whose straight run tests clear (binary search; only tested lengths count).
# `reverse` tests the run as travelled toward `from`, for the run that ends a leg.
func _clear_run(from: Vector2, to: Vector2, vehicle: bool, reverse: bool) -> float:
	var clear := 0.0
	var blocked := from.distance_to(to)
	while blocked-clear > NARROW_STEP:
		var mid := (clear+blocked)*0.5
		var at := from.move_toward(to,mid)
		if (_travel_clear(at,from,vehicle) if reverse else _travel_clear(from,at,vehicle)): clear = mid
		else: blocked = mid
	return clear


func _has_walls() -> bool:
	for cell: Vector2i in structures:
		if is_fine(cell) and structures[cell] == "wall":
			return true
	return false


const FINE_ROUTE_CELLS := 120000 # Bounds the 5 m detour grid so unreachable cross-map calls never stall.

# A* over 5 m cells in a window around the blocked leg (grown until a way round is found).
func _fine_route(a: Vector2, b: Vector2, vehicle: bool) -> PackedVector2Array:
	for margin in [10.0,40.0,160.0,480.0]:
		var window := Rect2(a,Vector2.ZERO).expand(b).grow(margin).intersection(BOUNDS)
		var origin := Vector2i((window.position/FINE).floor())
		var size := Vector2i((window.size/FINE).ceil())+Vector2i.ONE
		if size.x * size.y > FINE_ROUTE_CELLS:
			break
		var grid := AStarGrid2D.new()
		grid.region = Rect2i(origin,size)
		grid.diagonal_mode = AStarGrid2D.DIAGONAL_MODE_ONLY_IF_NO_OBSTACLES
		grid.update()
		for rect: Rect2 in _rocks_in_window(window)+navigation_obstacles:
			if not rect.intersects(window,true): continue
			var low := Vector2i((rect.position/FINE).floor())
			var high := Vector2i((rect.end/FINE).floor())
			for y in range(low.y,high.y+1):
				for x in range(low.x,high.x+1):
					var cell := Vector2i(x,y)
					if grid.region.has_point(cell): grid.set_point_solid(cell)
		for key: Vector2i in structures:
			if is_fine(key) and structures[key] == "wall":
				var cell := key-Vector2i(FINE_BASE,0)
				if grid.region.has_point(cell): grid.set_point_solid(cell)
		var obstacles := vehicle and _has_vehicle_obstacles()
		if obstacles:
			for key: Vector2i in structures:
				if _trench_at(key):
					var cell := key-Vector2i(FINE_BASE,0)
					if grid.region.has_point(cell): grid.set_point_solid(cell)
			for key: Vector2i in pipe_cells:
				if _pipe_at(key):
					var cell := key-Vector2i(FINE_BASE,0)
					if grid.region.has_point(cell): grid.set_point_solid(cell)
		if vehicle: # Mountains and rivers block vehicles even when no roads have been built.
			var kinds := _landforms_in(grid.region)
			var index := -1
			for y in range(origin.y,origin.y+size.y):
				for x in range(origin.x,origin.x+size.x):
					index += 1
					if kinds[index] != 0 and not _crossing(Vector2i(x+FINE_BASE,y)):
						grid.set_point_solid(Vector2i(x,y))
		var from_cell := Vector2i((a/FINE).floor())
		var to_cell := Vector2i((b/FINE).floor())
		if rock_at(a) and grid.region.has_point(from_cell): grid.set_point_solid(from_cell,false)
		if obstacles and grid.region.has_point(from_cell) and _vehicle_obstacle_at(from_cell+Vector2i(FINE_BASE,0)):
			grid.set_point_solid(from_cell,false) # Drive out of the trench or pipe it stands on.
		from_cell = _fine_anchor(grid,a,vehicle)
		to_cell = _fine_anchor(grid,b,vehicle)
		if not grid.region.has_point(from_cell) or not grid.region.has_point(to_cell) or grid.is_point_solid(from_cell) or grid.is_point_solid(to_cell):
			continue
		var cells := grid.get_id_path(from_cell,to_cell)
		if cells.is_empty():
			continue
		# Pull the grid path taut: from each point jump to the farthest later point still in clear sight.
		var centres: Array[Vector2] = [a]
		for i in cells.size():
			centres.append((Vector2(cells[i])+Vector2(0.5,0.5))*FINE)
		centres.append(b)
		var points := PackedVector2Array()
		var at := 0
		var last := centres.size()-1
		while at < last:
			# Gallop out (1, 2, 4... cells) to the first failing sight line, then binary-search back. Testing every later
			# cell farthest first was quadratic: ~6 ms a vehicle route on Ridge Pass (2026-12-17). Every kept leg is tested.
			var reach := at+1
			var step := 1
			var bad := last+1
			while reach < last:
				var next := mini(reach+step,last)
				if _taut_clear(centres[at],centres[next],vehicle,obstacles):
					reach = next
					step *= 2
				else:
					bad = next
					break
			while bad-reach > 1:
				var mid := (reach+bad) >> 1
				if _taut_clear(centres[at],centres[mid],vehicle,obstacles): reach = mid
				else: bad = mid
			points.append(centres[reach])
			at = reach
		return points
	return PackedVector2Array()

# The pipe or trench test first: it is the one that fails across a pipe (hub trucks, ~70 tests a route).
func _taut_clear(a: Vector2, b: Vector2, vehicle: bool, obstacles: bool) -> bool:
	return (not obstacles or not _vehicle_obstacle_blocks(a,b)) and clear_segment(a,b) and _rocks_clear(a,b) and (not vehicle or road_drivable(a,b))

# A conservative footprint raster can cover the cell containing an otherwise
# legal exact endpoint. Connect it to a nearby free centre instead of rejecting
# the whole route; every connector is checked against the actual geometry.
func _fine_anchor(grid: AStarGrid2D, point: Vector2, vehicle: bool) -> Vector2i:
	var origin := Vector2i((point/FINE).floor())
	if grid.region.has_point(origin) and not grid.is_point_solid(origin) \
			and _travel_clear(point,(Vector2(origin)+Vector2(0.5,0.5))*FINE,vehicle): return origin
	var best := Vector2i(-1,-1)
	var distance := INF
	for y in range(origin.y-3,origin.y+4):
		for x in range(origin.x-3,origin.x+4):
			var cell := Vector2i(x,y)
			if not grid.region.has_point(cell) or grid.is_point_solid(cell): continue
			var centre := (Vector2(cell)+Vector2(0.5,0.5))*FINE
			var gap := point.distance_squared_to(centre)
			if gap < distance and _travel_clear(point,centre,vehicle):
				distance = gap
				best = cell
	return best


func _anchor(grid: AStarGrid2D, point: Vector2) -> Vector2i:
	var origin := cell_at(point)
	if not grid.is_point_solid(origin) and (_travel_clear(point, center_of(origin), true) or _roads_by_cell().has(origin)):
		return origin
	# A shoreline cell can contain both land and water. Connect the exact
	# endpoint to a nearby dry center without crossing a bank or wall.
	var nearest := Vector2i(-1,-1)
	var best := INF
	for y in range(origin.y-2,origin.y+3):
		for x in range(origin.x-2,origin.x+3):
			var cell := Vector2i(x,y)
			if not grid.region.has_point(cell) or grid.is_point_solid(cell):
				continue
			var center := center_of(cell)
			var distance := point.distance_squared_to(center)
			if distance < best and _travel_clear(point, center, true):
				best = distance
				nearest = cell
	return nearest


func _sync_map_generation() -> void:
	if _map_generation != Map.generation:
		_vehicle_solids.clear()
		_coarse_roads_key = []
		_map_generation = Map.generation

# Map start and load build the vehicle-solid cells, so the match's first coarse vehicle route does not (88 ms tick, Ridge Pass 2026-12-17).
func warm_vehicle_solids() -> void:
	_sync_map_generation()
	if _vehicle_solids.is_empty(): _cache_landform_cells()

func _cache_landform_cells() -> void:
	for y in range(ceili(BOUNDS.size.y / CELL_SIZE)):
		for x in range(ceili(BOUNDS.size.x / CELL_SIZE)):
			var cell := Vector2i(x,y)
			var corner := Vector2(cell * CELL_SIZE)
			var rect := Rect2(corner, Vector2.ONE * CELL_SIZE)
			for polygon: Array in _obstacles():
				if _cell_touches_polygon(rect, polygon):
					_vehicle_solids.append(cell)
					break


static func _cell_touches_polygon(rect: Rect2, polygon: Array) -> bool:
	var box := Rect2(polygon[0],Vector2.ZERO)
	for vertex: Vector2 in polygon: box = box.expand(vertex)
	if not rect.intersects(box,true): return false
	if Geometry2D.is_point_in_polygon(rect.get_center(), polygon):
		return true
	for i in polygon.size():
		if _segment_touches_cell(polygon[i], polygon[(i+1)%polygon.size()], rect.get_center()):
			return true
	return false


func _travel_clear(start: Vector2, end: Vector2, vehicle: bool) -> bool:
	return _rocks_clear(start,end) and clear_segment(start, end) and _terrain_clear(start, end, vehicle) and (not vehicle or not _has_crossings() or road_drivable(start, end)) \
		and (not vehicle or not _vehicle_obstacle_blocks(start, end))


# Hills and, for vehicles, rivers and mountains only (no engineer works).
func _terrain_clear(start: Vector2, end: Vector2, vehicle: bool) -> bool:
	if Map.enabled: return not vehicle or road_drivable(start,end)
	if not Map.enabled and Landforms.hill_blocks(start, end):
		return false
	if vehicle: return road_drivable(start,end)
	return true


# First minefield piece on the straight path start -> end (sampled twice per piece), or Vector2i(-1,-1) for the
# "no mine" key. Units move up to several pieces per tick, so a position test alone would step over mines.
func mine_on_segment(start: Vector2, end: Vector2, walker_side: String = "red") -> Vector2i:
	var steps := maxi(1,ceili(start.distance_to(end)/(FINE*0.5)))
	for i in steps+1:
		var key := fine_key(start.lerp(end,float(i)/steps))
		if structures.get(key,"") == "minefield" and structure_sides.get(key,"blue") != walker_side:
			return key
	return Vector2i(-1,-1)


# Sight and direct fire use the rendered map height; routing still uses clear_segment.
func clear_sight(start: Vector2, target: Vector2) -> bool:
	if not clear_segment(start,target): return false
	if not Map.enabled: return true
	if _sight_generation != Map.generation:
		_sight_rays.clear()
		_sight_generation = Map.generation
	var ray_key := Vector4(start.x,start.y,target.x,target.y)
	var cached: Variant = _sight_rays.get(ray_key)
	if cached != null: return cached
	if _sight_rays.size() >= SIGHT_RAY_CACHE_MAX: _sight_rays.clear()
	var clear := Map.clear_ray(start,target)
	_sight_rays[ray_key] = clear
	return clear

# A spotting refresh asks hundreds of segments with no wall on the map; both branches below then return true.
func begin_wall_pass() -> void:
	_pass_has_walls = structures.values().has("wall")

func end_wall_pass() -> void:
	_pass_has_walls = null

func clear_segment(start: Vector2, target: Vector2) -> bool:
	if not Map.enabled and Landforms.hill_blocks(start,target):
		return false
	if _pass_has_walls == false:
		return true
	if structures.size() > start.distance_to(target)*1.5:
		# Many pieces and a short segment: look the pieces up along the segment instead.
		var steps := maxi(1,ceili(start.distance_to(target)/(FINE*0.5)))
		for i in steps+1:
			if structures.get(fine_key(start.lerp(target,float(i)/steps)),"") == "wall":
				return false
		return true
	for cell: Vector2i in structures:
		if structures[cell] != "wall":
			continue
		var half := FINE*0.5 if is_fine(cell) else CELL_SIZE*0.5
		if _segment_touches_cell(start,target,key_center(cell),half):
			return false
	return true

static func _mountains() -> Array:
	return Map.mountains() if Map.enabled else Landforms.MOUNTAINS

static func _obstacles() -> Array:
	return Map.mountains() if Map.enabled else Landforms.RIVERS+Landforms.MOUNTAINS

static func _sync_definition() -> void:
	if _road_generation != Map.generation:
		road_cells.clear()
		main_roads.clear()
		paved_cells.clear()
		bridge_cells.clear()
		pipe_cells.clear()
		_search_ground.clear()
		road_revision += 1
		pipe_revision += 1
		_road_generation = Map.generation


static func _segment_touches_cell(start: Vector2, end: Vector2, center: Vector2, half_cell := CELL_SIZE*0.5) -> bool:
	# Separating-axis check includes corner grazes.
	var direction := end - start
	var offset := center - (start + end) * 0.5
	return absf(offset.x) <= half_cell + absf(direction.x) * 0.5 \
		and absf(offset.y) <= half_cell + absf(direction.y) * 0.5 \
		and absf(direction.cross(offset)) <= half_cell * (absf(direction.x) + absf(direction.y))

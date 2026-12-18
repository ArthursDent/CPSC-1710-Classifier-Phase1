extends RefCounted

# This leaf definition deliberately depends on no terrain/World consumer.
const BOUNDS := Rect2(0,0,2400,1440) # 10 x 6 km: a 2 km rear strip with a hub added to each side (2026-11-27).
const METRES_PER_UNIT := 4000.0/960.0
const TRANSLATION := Vector2(3585,1250)
const REVISION := "two_site_fronts_ridgeback_v3" # v3: tactical micro-relief (knolls, ridgelets, berms, sunken draws).
static var enabled := false
static var fronts := false # The fronts start: no deposits or rock outcrops round the forward outposts.
static var ridge_pass := false # Independent single-outpost scenario; shares the authoritative grid kernel.
static var generation := 0
static var _definition: Dictionary = {}
static var _ridge_definition: Dictionary = {}
static var _mountains: Array = []
static var _hills: Array = []
static var _woods: Array = []
static var _mountain_boxes: Array[Rect2] = []
static var _mountain_polys: Array[PackedVector2Array] = []
static var _mountain_meta: Array = []
static var _hill_ellipses: Array = []
static var _wood_ellipses: Array = []
static var _wood_shapes: Array = [] # [bounding box, outline] for the drawn woods.
static var _clear_rects: Array[Rect2] = [] # No drawn woods in build clearings or on Export Hub sites,
static var _clear_points: Array[Vector2] = [] # nor within CLEAR_M of a mineral, well or mine entrance,
static var _clear_lines: Array = [] # nor along the hub roads, rail corridors and Export Hub links: [from, to, radius] in map units.
const CLEAR_M := 100.0
const WOOD_GRID := 40.0 # Map units per _wood_grid cell.
static var _wood_grid: Dictionary = {} # Cell -> [shapes, rects, points, lines] that can touch it: a woods test scanned all 172 outlines (~20 us).
const OUTPOST_LANE_M := 100.0 # Fronts: width of the open ground from each outpost to the neutral area.
static var _terrain_cache: Dictionary = {} # Grid cell -> woods/hill/open: static, and units ask every tick.
const TERRAIN_CELL := 2.0/METRES_PER_UNIT # 2 m; wood and hill edges snap to it.
const TERRAIN_CACHE_MAX := 50000
# The fronts start's ridges, hills, ravines and woods (tools/generate_fronts_variants.py --bake): 10 m cells from the
# map's north-west corner, a float32 height each, then a byte each, 255 a ravine else hill strength x 254.
static var _fronts_terrain: Dictionary = {}
static var _grid_height := PackedFloat32Array()
static var _grid_kind := PackedByteArray()
static var _kernel = preload("res://csharp/TerrainKernel.cs").new() # Heights and sight rays.
const RAVINE := 255

static func configure(value: bool, fronts_start := false, variant := "") -> void:
	enabled = value
	var next_ridge := value and variant == "ridge_pass"
	if next_ridge != ridge_pass:
		_fronts_terrain.clear()
		_grid_height.clear()
		_grid_kind.clear()
	ridge_pass = next_ridge
	fronts = fronts_start or ridge_pass
	generation += 1
	_mountains.clear()
	_hills.clear()
	_woods.clear()
	_mountain_boxes.clear()
	_mountain_polys.clear()
	_mountain_meta.clear()
	_hill_ellipses.clear()
	_wood_ellipses.clear()
	_wood_shapes.clear()
	_clear_rects.clear()
	_clear_points.clear()
	_clear_lines.clear()
	_wood_grid.clear()
	_terrain_cache.clear()

static func definition() -> Dictionary:
	if ridge_pass:
		if _ridge_definition.is_empty():
			_ridge_definition = JSON.parse_string(FileAccess.get_file_as_string("res://shared/ridge_pass_map.json"))
		return _ridge_definition
	if _definition.is_empty():
		_definition = JSON.parse_string(FileAccess.get_file_as_string("res://shared/two_site_map.json"))
	return _definition

static func fronts_terrain() -> Dictionary:
	if _fronts_terrain.is_empty():
		var stem := "ridge_pass_terrain" if ridge_pass else "fronts_terrain"
		_fronts_terrain = JSON.parse_string(FileAccess.get_file_as_string("res://shared/"+stem+".json"))
		var bytes := FileAccess.get_file_as_bytes("res://shared/"+stem+".bin")
		var cells: int = int(_fronts_terrain.size[0])*int(_fronts_terrain.size[1])
		assert(bytes.size() == cells*5,"fronts_terrain.bin does not match its header")
		_grid_height = bytes.slice(0,cells*4).to_float32_array()
		_grid_kind = bytes.slice(cells*4)
	return _fronts_terrain

# Bilinear hill strength of the fronts grid at runtime metres (ravines count as none).
static func _grid_hill(metres: Vector2) -> float:
	var info := fronts_terrain()
	var size := Vector2i(int(info.size[0]),int(info.size[1]))
	var at := metres/float(info.cell_m)-Vector2(0.5,0.5)
	var x0 := clampi(floori(at.x),0,size.x-1)
	var y0 := clampi(floori(at.y),0,size.y-1)
	var x1 := mini(x0+1,size.x-1)
	var y1 := mini(y0+1,size.y-1)
	var t := (at-Vector2(x0,y0)).clamp(Vector2.ZERO,Vector2.ONE)
	var row0 := y0*size.x
	var row1 := y1*size.x
	var a := _grid_kind[row0+x0]
	var b := _grid_kind[row0+x1]
	var c := _grid_kind[row1+x0]
	var d := _grid_kind[row1+x1]
	return lerpf(lerpf(0.0 if a == RAVINE else a/254.0,0.0 if b == RAVINE else b/254.0,t.x),lerpf(0.0 if c == RAVINE else c/254.0,0.0 if d == RAVINE else d/254.0,t.x),t.y)

# The drawn wood outlines in use: the fronts start replaces the old forward woods with its own.
static func wood_outlines() -> Array:
	var front: Array = fronts_terrain().woods_m if fronts else definition().placement.map_edit_20261126.woods_m
	return front+hub_edit().woods_m

static func point(value: Array) -> Vector2:
	return (Vector2(value[0],value[1])+TRANSLATION)/METRES_PER_UNIT

# A deposit of the old map's forward sites (playtest 2026-11-28 second batch #5: the fronts start drops them).
static func forward_resource(id: String) -> bool:
	return id.begins_with("neutral_west_") or id.begins_with("neutral_east_") or (id.get_slice("_",0) in ["blue","red"] and (id.contains("_north:") or id.contains("_south:")))

# Project 1's rear hubs, V roads, rail corridors and rear-strip woods (shared/two_site_map.json).
static func hub_edit() -> Dictionary:
	return definition().placement.map_edit_20261127

# A side's logistics hub centre, map units.
static func hub_anchor(side: String) -> Vector2:
	for hub: Dictionary in hub_edit().hubs:
		if hub.side == side: return point(hub.center)
	return Vector2(INF,INF)

# The road from a side's hub to one forward site, map units: [hub end, site end].
static func hub_road(site_id: String) -> Array:
	for road: Dictionary in hub_edit().roads_m:
		if road.site == site_id: return [point(road.line_m[0]),point(road.line_m[1])]
	return []

static func site_anchor(site_id: String) -> Vector2:
	if site_id.ends_with("_hub"): return hub_anchor(site_id.get_slice("_",0))
	for site: Dictionary in definition().layout.sites:
		if site.id == site_id: return point(site.center)
	return Vector2(INF,INF)

static func _hill_lobe(ax: float, ay: float) -> float:
	return 1.0-0.13*absf(sin((ax*2.3-ay*1.9)*PI))-0.06*absf(sin((ax+ay*2.7)*PI))

static func _ellipse(shape: Dictionary, lobed := false) -> Array:
	var result: Array = []
	var centre := point(shape.center)
	var radii := Vector2(shape.radii[0],shape.radii[1])/METRES_PER_UNIT
	for i in 48:
		var angle := TAU*i/48.0
		var dir := Vector2(cos(angle),sin(angle))
		var scale := _hill_lobe(absf(dir.x),absf(dir.y)) if lobed else 1.0
		result.append(centre+dir*radii*scale)
	return result

# Organic serrated mountain massif inside `proposed_mountain_extent_m`, preserving exact 4-way mirror
# symmetry around (1415, 1750) and keeping Rare-Earth deposit edges flush with their open approach.
static func _mountain_shape(node: Dictionary) -> PackedVector2Array:
	var extent: Array = node.proposed_mountain_extent_m
	var cx := (float(extent[0])+float(extent[2]))*0.5
	var cy := (float(extent[1])+float(extent[3]))*0.5
	var rx := (float(extent[2])-float(extent[0]))*0.5
	var ry := (float(extent[3])-float(extent[1]))*0.5
	var wide := rx > 400.0
	var has_dep := node.has("position_m")
	var dep := Vector2(node.position_m[0],node.position_m[1]) if has_dep else Vector2.ZERO
	var poly := PackedVector2Array()
	for i in 48:
		var angle := TAU*i/48.0
		var dir := Vector2(cos(angle),sin(angle))
		var box_scale := 1.0/maxf(absf(dir.x),absf(dir.y))
		var box_pt := Vector2(cx+rx*dir.x*box_scale,cy+ry*dir.y*box_scale)
		var px := cx+rx*signf(dir.x)*pow(absf(dir.x),0.70 if wide else 0.80)
		var py := cy+ry*signf(dir.y)*pow(absf(dir.y),0.86 if wide else 0.80)
		var sx := absf(box_pt.x-1415.0)
		var sy := absf(box_pt.y-1750.0)
		var jag := 0.5+0.26*sin(sx*0.037+sy*0.023)+0.16*cos(sx*0.079-sy*0.061)+0.10*sin(sx*0.131+sy*0.107)
		var indent := 0.04+0.22*clampf(jag,0.0,1.0)
		if wide: indent *= 1.0-smoothstep(0.91,0.985,absf(dir.x))
		var organic := Vector2(cx,cy).lerp(Vector2(px,py),1.0-indent)
		if has_dep: organic = organic.lerp(box_pt,1.0-smoothstep(22.0,62.0,box_pt.distance_to(dep)))
		poly.append(point([organic.x,organic.y]))
	return poly

static func _prepare() -> void:
	if not _mountains.is_empty(): return
	var placement: Dictionary = definition().placement
	var outcrops: Array = []
	for node: Dictionary in placement.neutral_nodes:
		if node.kind == "rare_earth" and not (fronts and forward_resource(node.id)): outcrops.append(node)
	if not fronts:
		for pair: Array in placement.starting_rare_earth_relocation_option.edge_outcrops_by_site.values():
			outcrops.append_array(pair)
	outcrops.append_array(placement.map_edit_20261126.mountains)
	outcrops.append_array(hub_edit().resources.filter(func(r): return r.kind == "rare_earth"))
	for node: Dictionary in outcrops:
		var extent: Array = node.proposed_mountain_extent_m
		var poly := _mountain_shape(node)
		var box := Rect2(poly[0],Vector2.ZERO)
		for v: Vector2 in poly: box = box.expand(v)
		_mountains.append(Array(poly))
		_mountain_polys.append(poly)
		_mountain_boxes.append(box)
		_mountain_meta.append([(float(extent[0])+float(extent[2]))*0.5,(float(extent[1])+float(extent[3]))*0.5,
			(float(extent[2])-float(extent[0]))*0.5,(float(extent[3])-float(extent[1]))*0.5,
			point([(float(extent[0])+float(extent[2]))*0.5,(float(extent[1])+float(extent[3]))*0.5]),
			Vector2(float(extent[2])-float(extent[0]),float(extent[3])-float(extent[1]))*0.5/METRES_PER_UNIT])
	for area: Dictionary in ([] if fronts else definition().layout.capture_area_terrain): # fronts: the grid's relief
		for hill: Dictionary in area.hilltops:
			_hills.append(_ellipse(hill,true))
			_hill_ellipses.append([point(hill.center),Vector2(hill.radii[0],hill.radii[1])/METRES_PER_UNIT])
		for wood: Dictionary in area.woodland_patches:
			_woods.append(_ellipse(wood))
			_wood_ellipses.append([point(wood.center),Vector2(wood.radii[0],wood.radii[1])/METRES_PER_UNIT])
	_prepare_drawn_woods(placement)
	_load_kernel()

static func _load_kernel() -> void:
	var boxes := PackedVector2Array()
	for box: Rect2 in _mountain_boxes: boxes.append_array([box.position,box.size])
	var polys := PackedVector2Array()
	for poly: PackedVector2Array in _mountain_polys: polys.append_array(poly)
	var centres := PackedVector2Array()
	var radii := PackedVector2Array()
	var extents := PackedFloat64Array()
	for meta: Array in _mountain_meta:
		extents.append_array(meta.slice(0,4))
		centres.append(meta[4])
		radii.append(meta[5])
	var ellipses := PackedVector2Array()
	for ellipse: Array in _hill_ellipses: ellipses.append_array(ellipse)
	var info: Dictionary = fronts_terrain() if fronts else {}
	_kernel.Load(METRES_PER_UNIT,TRANSLATION,boxes,polys,centres,radii,extents,ellipses,
		_grid_height if fronts else PackedFloat32Array(),Vector2i(int(info.size[0]),int(info.size[1])) if fronts else Vector2i.ZERO,
		float(info.get("cell_m",1.0)),_grid_kind if fronts else PackedByteArray())

static func _rect(extent: Array) -> Rect2:
	var from := point([extent[0],extent[1]])
	return Rect2(from,point([extent[2],extent[3]])-from)

static func _prepare_drawn_woods(placement: Dictionary) -> void:
	var edit: Dictionary = placement.map_edit_20261126
	for outline: Array in wood_outlines():
		var polygon := PackedVector2Array()
		for vertex: Array in outline: polygon.append(point(vertex))
		var box := Rect2(polygon[0],Vector2.ZERO)
		for vertex: Vector2 in polygon: box = box.expand(vertex)
		_woods.append(Array(polygon))
		_wood_shapes.append([box,polygon])
	for hub: Dictionary in edit.export_hubs: _clear_rects.append(_rect(hub.extent_m))
	for hub: Dictionary in hub_edit().hubs:
		var side := float(hub.clearing_side)*0.5
		_clear_rects.append(_rect([hub.center[0]-side,hub.center[1]-side,hub.center[0]+side,hub.center[1]+side]))
		# The Export Hub's yard on the rear edge, behind the hub (user, 2026-11-28).
		var yard: Array = [-3585.0,-3200.0] if hub.side == "blue" else [6030.0,6415.0]
		_clear_rects.append(_rect([yard[0],hub.center[1]-150.0,yard[1],hub.center[1]+150.0]))
	for line: Dictionary in hub_edit().clear_lines:
		_clear_lines.append([point(line.line_m[0]),point(line.line_m[1]),float(line.clear_m)/METRES_PER_UNIT])
	var layout: Dictionary = definition().layout
	if fronts: # capture pads stay open
		for centre: Array in layout.capture_points: _clear_points.append(point(centre))
		for site: Dictionary in layout.sites: # Straight east or west to the capture pad level with the outpost.
			_clear_lines.append([site_anchor(site.id),point([layout.capture_points[0][0],site.center[1]]),OUTPOST_LANE_M*0.5/METRES_PER_UNIT+TERRAIN_CELL*0.71]) # Plus the grid snap error.
	var half := float(layout.build_area_side)*0.5
	# The approved friendly corridor between each side's two bases stays drivable (user, 2026-11-26).
	var lane := float(layout.open_corridor_width)*0.5
	var centres := {}
	for site: Dictionary in layout.sites: centres[site.id] = site.center
	for faction: String in ["blue","red"]:
		if not centres.has(faction+"_south"): continue
		var north: Array = centres[faction+"_north"]
		var south: Array = centres[faction+"_south"]
		_clear_rects.append(_rect([north[0]-lane,north[1],south[0]+lane,south[1]]))
	# Narrow open field strips break up the woods between outposts and nearby neutral sites.
	for site: Dictionary in layout.sites:
		var origin := site_anchor(site.id)
		var nearest := {}
		for node: Dictionary in placement.neutral_nodes:
			if node.kind != "gold" or (fronts and forward_resource(node.id)): continue
			var target := point(node.position_m)
			if nearest.is_empty() or origin.distance_to(target) < origin.distance_to(point(nearest.position_m)): nearest = node
		if not nearest.is_empty():
			_clear_lines.append([origin,point(nearest.position_m),20.0/METRES_PER_UNIT])
	var minerals: Array = placement.neutral_nodes.duplicate()
	for pair: Array in placement.starting_rare_earth_relocation_option.edge_outcrops_by_site.values(): minerals.append_array(pair)
	minerals.append_array(hub_edit().resources)
	for node: Dictionary in minerals:
		_clear_points.append(point(node.position_m))
		if node.has("open_approach_m"): _clear_points.append(point(node.open_approach_m))
	for site: Dictionary in layout.sites:
		_clear_rects.append(_rect([site.center[0]-half,site.center[1]-half,site.center[0]+half,site.center[1]+half]))
		var relatives: Array = edit.added_base_oil_m[site.id].map(func(r): return Vector2(r[0],r[1]))
		for id: String in ["CEN-1","CEN-2","CEN-3","IRN-B1","OIL-7"]: relatives.append(base_relative(id,site.id))
		for relative: Vector2 in relatives:
			_clear_points.append(site_anchor(site.id)+relative/METRES_PER_UNIT)
	for shape: Array in _wood_shapes: _grid_add(shape[0],0,shape)
	for rect: Rect2 in _clear_rects: _grid_add(rect.abs(),1,rect)
	for clear: Vector2 in _clear_points: _grid_add(Rect2(clear,Vector2.ZERO).grow(CLEAR_M/METRES_PER_UNIT),2,clear)
	for line: Array in _clear_lines: _grid_add(Rect2(line[0],Vector2.ZERO).expand(line[1]).grow(line[2]),3,line)

static func _grid_add(box: Rect2, slot: int, item) -> void:
	var from := Vector2i((box.position/WOOD_GRID).floor())
	var to := Vector2i((box.end/WOOD_GRID).floor())
	for x in range(from.x,to.x+1):
		for y in range(from.y,to.y+1):
			var cell := Vector2i(x,y)
			if not _wood_grid.has(cell): _wood_grid[cell] = [[],[],[],[]]
			_wood_grid[cell][slot].append(item)

static func _in_drawn_woods(at: Vector2) -> bool:
	var near: Variant = _wood_grid.get(Vector2i((at/WOOD_GRID).floor()))
	if near == null: return false
	for shape: Array in near[0]:
		if not shape[0].has_point(at) or not Geometry2D.is_point_in_polygon(at,shape[1]): continue
		for rect: Rect2 in near[1]:
			if rect.has_point(at): return false
		for clear: Vector2 in near[2]:
			if at.distance_to(clear)*METRES_PER_UNIT < CLEAR_M: return false
		for line: Array in near[3]:
			if at.distance_to(Geometry2D.get_closest_point_to_segment(at,line[0],line[1])) <= line[2]: return false
		return true
	return false

static func mountains() -> Array:
	_prepare()
	return _mountains

static func hills() -> Array:
	_prepare()
	return _hills

static func woods() -> Array:
	_prepare()
	return _woods

# A ravine behaves as the old map's rivers: infantry wade, vehicles need an engineer's bridge.
const KINDS := ["","Mountain","River"]
static func kind_at(at: Vector2) -> String:
	_prepare()
	return KINDS[_kernel.KindAt(at)]

# KINDS indices at each cell centre of a `step` grid over `region`, row by row.
static func kinds_in(region: Rect2i, step: float) -> PackedByteArray:
	_prepare()
	return _kernel.KindGrid(region.position,region.size,step)

# Flat key x, key y, KINDS index for each non-open sample along a segment (see TerrainKernel.SegmentKinds).
static func segment_kinds(start: Vector2, end: Vector2, sample: float, fine: float, fine_base: int) -> PackedInt32Array:
	_prepare()
	return _kernel.SegmentKinds(start,end,sample,fine,fine_base)

static func hill_strength(at: Vector2) -> float:
	_prepare()
	if fronts: return _grid_hill(at*METRES_PER_UNIT)
	var best := 0.0
	for ellipse: Array in _hill_ellipses:
		var offset: Vector2 = (at-ellipse[0])/ellipse[1]
		var ax := absf(offset.x)
		var ay := absf(offset.y)
		var r := offset.length()/_hill_lobe(ax,ay)
		if r < 1.0:
			var spine := Vector2(ax*1.18,maxf(0.0,ay-0.36)/0.64).length()
			var spur := 1.0+0.14*(0.5-absf(sin(ay*9.5)))*smoothstep(0.08,0.35,ax)*(1.0-smoothstep(0.65,0.95,r))
			best = maxf(best,clampf((1.0-minf(spine,1.0)*0.68)*(1.0-pow(r,1.45))*spur,0.0,1.0))
	return best

static func on_hill(at: Vector2) -> bool:
	return hill_strength(at) > 0.12

# Runtime rendered metres, already translated; output height is metres.
static func height_at(metres: Vector2) -> float:
	_prepare()
	return _kernel.HeightAt(metres)

# True when no terrain stands between two map points (walls are the battlefield's job).
static func drape(at: Vector2, points: PackedVector2Array, radius: float, base: float) -> PackedVector3Array:
	_prepare()
	return _kernel.Drape(at,points,radius,base)

static func clear_ray(start: Vector2, target: Vector2) -> bool:
	_prepare()
	return _kernel.ClearRay(start,target)

static func terrain_at(at: Vector2) -> String:
	if not at.is_finite() or not BOUNDS.has_point(at): return ""
	# Mountains and ravines stay exact: the router tests them with kind_at, so snapping them would strand vehicles.
	var kind := kind_at(at)
	if kind != "": return kind
	var cell := Vector2i((at/TERRAIN_CELL).floor())
	var known: Variant = _terrain_cache.get(cell)
	if known != null: return known
	if _terrain_cache.size() >= TERRAIN_CACHE_MAX: _terrain_cache.clear()
	var found := _ground_cover((Vector2(cell)+Vector2(0.5,0.5))*TERRAIN_CELL)
	_terrain_cache[cell] = found
	return found

static func _ground_cover(at: Vector2) -> String:
	for ellipse: Array in _wood_ellipses:
		var offset: Vector2 = (at-ellipse[0])/ellipse[1]
		if offset.length_squared() <= 1.0: return "Woods"
	if _in_drawn_woods(at): return "Woods"
	return "Hills" if on_hill(at) else "Open"

static func excluded(at: Vector2, radius_m := 0.0) -> bool:
	if not enabled: return false
	for centre: Array in definition().layout.capture_points:
		if at.distance_to(point(centre))*METRES_PER_UNIT <= 50.0+radius_m: return true
	return false

static func excluded_rect(footprint: Rect2) -> bool:
	if not enabled: return false
	for centre: Array in definition().layout.capture_points:
		var flag := point(centre)
		var nearest := flag.clamp(footprint.position,footprint.end)
		# Inclusive boundary; 1mm covers float32 coordinate precision over 6km.
		if flag.distance_to(nearest)*METRES_PER_UNIT <= 50.001: return true
	return false

# A base mineral or well, metres from `site_id`'s centre: Blue South's layout, mirrored into each quarter.
static func base_relative(source_id: String, site_id: String) -> Vector2:
	var master: String = definition().placement.map_edit_20261126.base_mirror_pairs.get(source_id,source_id)
	for source: Dictionary in definition().source_audit.deposits+definition().source_audit.oil:
		if source.id != master: continue
		var relative: Array = source.relative_blue_m
		return Vector2(-relative[0] if site_id.begins_with("red") else relative[0],
			-relative[1] if site_id.ends_with("_north") else relative[1])
	push_error("Unknown base resource "+source_id)
	return Vector2.ZERO

# True when `at` (map units) lies inside `site_id`'s fixed 1,000 x 1,000 m home territory.
static func in_territory(site_id: String, at: Vector2) -> bool:
	if site_id == "": return false
	var anchor := site_anchor(site_id)
	if not is_finite(anchor.x): return false
	var half_m := float(definition().layout.get("fixed_territory_side",1000.0))*0.5
	var delta_m := (at-anchor)*METRES_PER_UNIT
	return absf(delta_m.x) <= half_m+0.001 and absf(delta_m.y) <= half_m+0.001

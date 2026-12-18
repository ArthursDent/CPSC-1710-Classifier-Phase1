extends SceneTree

# Two-site map rules without a world: flag exclusion, resource inventories, terrain/routes and the continuous view.
# Each sub-test configures the two-site map itself and restores the legacy map before the next.
const Map = preload("res://shared/two_site_map.gd")
const World = preload("res://shared/world.gd")
const Field = preload("res://campaign/battlefield.gd")
const Forces = preload("res://campaign/forces.gd")
const Production = preload("res://campaign/production.gd")
const Mining = preload("res://campaign/mining.gd")
const Balance = preload("res://campaign/balance.gd")
const Landforms = preload("res://shared/landforms.gd")
const View = preload("res://world/two_site_view.gd")
var failures := 0

class Fixture extends Node:
	var map_site_id := "blue_south"

func check(ok: bool, label: String) -> void:
	if not ok:
		failures += 1
		printerr("FAIL: "+label)

func _initialize() -> void:
	call_deferred("_run")

func _run() -> void:
	exclusion_case()
	resources_case()
	terrain_case()
	ridge_pass_case()
	sight_height_cache_case()
	await view_case()
	if failures == 0: print("PASS: two-site flag exclusion, resource identity and state, Ridge Pass and legacy terrain/routes lifecycle, sight heights, continuous view")
	quit(0 if failures == 0 else 1)

static func uncached_sight(field, start: Vector2, target: Vector2) -> bool:
	if not field.clear_segment(start,target): return false
	if not Map.enabled: return true
	var a := Map.height_at(start*Map.METRES_PER_UNIT)+1.7
	var b := Map.height_at(target*Map.METRES_PER_UNIT)+1.7
	var steps := maxi(1,ceili(start.distance_to(target)*Map.METRES_PER_UNIT/5.0))
	for i in range(1,steps):
		var fraction := float(i)/steps
		if Map.height_at(start.lerp(target,fraction)*Map.METRES_PER_UNIT) > lerpf(a,b,fraction): return false
	return true

# Independent map selection and terrain checks, without constructing another world/view.
func ridge_pass_case() -> void:
	Map.configure(true,true)
	var original_definition: Dictionary = Map.definition().duplicate(true)
	var original_grid: Dictionary = Map.fronts_terrain().duplicate(true)
	var original_height := Map.height_at(Map.point([1415,100])*Map.METRES_PER_UNIT)
	Map.configure(true,true,"ridge_pass")
	var definition: Dictionary = Map.definition()
	var info: Dictionary = Map.fronts_terrain()
	check(Map.enabled and Map.fronts and Map.ridge_pass and info.option == "ridge_pass","Ridge Pass selects its independent terrain")
	check(definition.layout.sites.size() == 2 and definition.layout.capture_points.size() == 1,"Ridge Pass has two outposts and one central objective")
	var neutral := Map.point(definition.layout.capture_points[0])
	var pad_height := Map.height_at(neutral*Map.METRES_PER_UNIT)
	check(World.terrain_at(neutral) == "Open" and World.passable(neutral,"technical"),"Neutral objective is open and vehicle accessible")
	var peak := Map.point(info.mountain_peak_m)
	var rolling_height := pad_height
	for hill: Dictionary in info.hills_m:
		rolling_height = maxf(rolling_height,Map.height_at(Map.point(hill.center_m)*Map.METRES_PER_UNIT))
	check(peak.y < neutral.y and World.terrain_at(peak) == "Mountain" and Map.height_at(peak*Map.METRES_PER_UNIT) > rolling_height+50.0,"Northern mountain rises prominently above rolling terrain")
	check(info.ridges_m.size() >= 2,"Mountain has multiple connected ridge branches")
	for ridge: Array in info.ridges_m:
		check(Map.point(ridge[0]).distance_to(peak)*Map.METRES_PER_UNIT < 1.0,"Each ridge joins the northern mountain")
		var connected := true
		for index in range(1,ridge.size()):
			var a := Map.point(ridge[index-1])
			var b := Map.point(ridge[index])
			for sample in 5:
				connected = connected and Map.height_at(a.lerp(b,float(sample)/4.0)*Map.METRES_PER_UNIT) > pad_height+10.0
		check(connected,"Ridge branch stays elevated from mountain to its outer end")
	var field := Field.new()
	var flank_distances: Array[float] = []
	for side: String in ["blue","red"]:
		var outpost := Map.site_anchor(side+"_north")
		var hub := Map.hub_anchor(side)
		var distance := 0.0
		for leg: Array in [[hub,outpost],[outpost,neutral]]:
			var route := World.route(leg[0],leg[1],"technical",field)
			check(ridge_route_legal(leg[0],leg[1],route,"technical"),"Legal vehicle route on "+side+" hub/outpost/objective chain")
			var previous: Vector2 = leg[0]
			for at: Vector2 in route:
				distance += previous.distance_to(at)*Map.METRES_PER_UNIT
				previous = at
		flank_distances.append(distance)
		var flat := true
		for offset: Vector2 in [Vector2.ZERO,Vector2(200,0),Vector2(-200,0),Vector2(0,200),Vector2(0,-200)]:
			var at := outpost+offset/Map.METRES_PER_UNIT
			flat = flat and absf(Map.height_at(at*Map.METRES_PER_UNIT)-pad_height) < 0.05 and World.terrain_at(at) == "Open"
		check(flat,"Flat usable construction pad at "+side+" outpost")
	check(absf(flank_distances[0]-flank_distances[1]) < 1.0,"Both flanks have equal hub-to-objective travel distances")
	check(info.outpost_hills.size() == 2,"Both outposts have a northern hill")
	check(info.hills_m.size() >= 17 and info.woods_m.size() >= 14,"Ridge Pass has additional rolling hills and woodland patches")
	ridge_pass_cover_case(info,pad_height)
	ridge_pass_approaches_case(neutral,pad_height,field)
	var west_yard: Dictionary = definition.placement.map_edit_20261126.export_hubs[0]
	check(Map.point([west_yard.extent_m[0],1750]).x < 15.0,"Blue Export Hub clearing is at the far west map edge")
	for hill: Dictionary in info.outpost_hills:
		var side: String = str(hill.role).get_slice("_",0)
		var outpost := Map.site_anchor(side+"_north")
		var crest := Map.point(hill.center_m)
		check(is_equal_approx((outpost.y-crest.y)*Map.METRES_PER_UNIT,1170.0),"Outpost hill is three times farther north")
		check(crest.y < outpost.y and Map.height_at(crest*Map.METRES_PER_UNIT) > pad_height+20.0 and World.on_hill(crest),"Northern outpost crest provides usable high ground for "+side)
		check(ridge_route_legal(outpost,crest,World.route(outpost,crest,"rifle",field),"rifle"),"Infantry can reach "+side+" northern hill crest")
	Map.configure(true,true)
	check(not Map.ridge_pass and Map.fronts and Map.definition() == original_definition and Map.fronts_terrain() == original_grid,"Default Fronts selection restores its identity, definition and grid metadata")
	check(is_equal_approx(Map.height_at(Map.point([1415,100])*Map.METRES_PER_UNIT),original_height),"Returning to Fronts restores the original height grid")
	Map.configure(false)
	check(not Map.enabled and not Map.ridge_pass and World.BOUNDS == Rect2(0,-540,960,1620) and Field.BOUNDS.size == Vector2(960,540),"Disabling Ridge Pass restores legacy map bounds and identity")
	check(Landforms.hill_strength(Vector2(210,170)) > 0.9,"Disabling Ridge Pass restores legacy hills")

func ridge_pass_approaches_case(neutral: Vector2, pad_height: float, field: Field) -> void:
	for side in ["west","east"]:
		var point := func(x: float, y: float) -> Vector2:
			return Map.point([x if side == "west" else 2830.0-x,y])
		for x in range(900,1201,50):
			var sheltered: Vector2 = point.call(x,1480)
			var exposed: Vector2 = point.call(x,1750)
			check(World.passable(sheltered,"rifle") and not field.clear_sight(neutral,sheltered)
				and not field.clear_sight(sheltered,neutral),"The north fold screens infantry at %s %d m" % [side,x])
			check(World.terrain_at(exposed) == "Open" and field.clear_sight(neutral,exposed)
				and field.clear_sight(exposed,neutral),"The central lane stays exposed at %s %d m" % [side,x])
		var exit: Vector2 = point.call(1310,1510)
		check(field.clear_sight(exit,neutral),"Infantry emerges from the fold before reaching the objective on "+side)
		var bypass: Array[Vector2] = [point.call(1080,2250),point.call(1270,2030),neutral]
		for index in 2:
			var start := bypass[index]
			var end := bypass[index+1]
			check(ridge_route_legal(start,end,World.route(start,end,"technical",field),"technical"),
				"The southern bypass has a legal vehicle exit on "+side)
			for sample in 11:
				var at := start.lerp(end,sample/10.0)
				check(absf(Map.height_at(World.to_metres(at))-pad_height) < 0.05 and World.passable(at,"technical"),
					"The bypass exit is graded for vehicles on "+side)

func ridge_pass_cover_case(info: Dictionary, pad_height: float) -> void:
	var forces := Forces.new()
	forces.theatre = true
	var crest_point := Map.point([466,2060])
	var squad := forces.add_product("infantry",crest_point)
	var plan := forces.seek_cover([squad])
	for tick in 200:
		if forces._units[squad].destination == null: break
		forces.step(0.1)
	var unit: Dictionary = forces._units[squad]
	check(plan.covers == ["Hills"] and unit.destination == null and forces.cover_of(unit) == "Hills"
		and Map.height_at(unit.position*Map.METRES_PER_UNIT) >= Map.height_at(crest_point*Map.METRES_PER_UNIT)-0.1,
		"Ridge Pass Get Cover grants the selected high ground without moving downhill: %s" % [plan])
	var folds: Array = info.hills_m.filter(func(h): return h.has("flank_m"))
	check(folds.size() == 20,"Ten V2 footprints are mirrored to the other side")
	for i in range(0,folds.size()-1,2):
		var west: Array = folds[i].center_m
		var east: Array = folds[i+1].center_m
		var crest := Map.height_at(Map.point(west)*Map.METRES_PER_UNIT)
		check(east == [2830-west[0],west[1]] and absf(crest-Map.height_at(Map.point(east)*Map.METRES_PER_UNIT)) < 0.01
			and crest > pad_height+6.0,"Both cover crests rise at the marked positions: %s and %s" % [west,east])
	for x in range(58,401,10):
		var at := Map.point([x,1185])*Map.METRES_PER_UNIT
		if Map.height_at(at) <= pad_height+7.0:
			check(false,"Northern approach stays raised up to the original ridge")
			break
	check(absf(Map.height_at(Map.point([466,2060])*Map.METRES_PER_UNIT)-pad_height-10.0) < 0.25,
		"The cover hill over the original grade rises 10 m")
	for at in [[300,2185],[545,2270],[650,2250],[2180,2250],[2285,2270],[2530,2185]]:
		var point := Map.point(at)
		check(absf(Map.height_at(point*Map.METRES_PER_UNIT)-pad_height) < 0.05 and World.passable(point,"technical"),
			"Southern bypass is flat and vehicle accessible at %s" % [at])
	for index in [12,32,34,36,38,40,44,46,48,52]:
		var expected: Array = info.woods_m[index].map(func(p): return [2830-p[0],p[1]])
		expected.reverse()
		check(info.woods_m[index+1] == expected,"Reshaped grove %d is mirrored" % (index+1))

func ridge_route_legal(start: Vector2, target: Vector2, route: PackedVector2Array, kind: String) -> bool:
	if route.is_empty() or route[route.size()-1].distance_to(target)*Map.METRES_PER_UNIT > 0.1: return false
	var previous := start
	for at: Vector2 in route:
		var steps := maxi(1,ceili(previous.distance_to(at)*Map.METRES_PER_UNIT/10.0))
		for sample in steps+1:
			if not World.passable(previous.lerp(at,float(sample)/steps),kind): return false
		previous = at
	return true

func sight_height_cache_case() -> void:
	var field := Field.new()
	var rng := RandomNumberGenerator.new()
	rng.seed = 20261207
	var blocked := 0
	for fronts: bool in [true,false,true]:
		Map.configure(true,fronts)
		for i in 64:
			var start := Vector2(rng.randf_range(400,1900),rng.randf_range(200,1200))
			var target := start+Vector2(rng.randf_range(-100,100),rng.randf_range(-100,100))
			var expected := uncached_sight(field,start,target)
			if not expected: blocked += 1
			check(field.clear_sight(start,target) == expected and field.clear_sight(start,target) == expected,"Cached sight matches exact terrain sampling on cold/repeated rays")
		check(field._sight_generation == Map.generation,"Sight rays follow the current map generation")
		# The C# kernel repeats the map's relief: off the mountains it must equal the GDScript hill/grid values.
		for i in 200:
			var at := Vector2(rng.randf_range(0,2400),rng.randf_range(0,1440))
			if Map.kind_at(at) == "Mountain": continue
			if not fronts: check(is_equal_approx(Map.height_at(at*Map.METRES_PER_UNIT),Map.hill_strength(at)*15.0),"Kernel hill relief matches the map's hills")
		# kind_at runs in the kernel too: mountains on both maps, ravines (River) only on the Fronts grid it was loaded with.
		check(Map.kind_at(Map._mountain_meta[0][4]) == "Mountain","Kernel kind_at finds a mountain centre (fronts=%s)" % fronts)
		var info := Map.fronts_terrain()
		var ravine: int = Map._grid_kind.find(Map.RAVINE)
		var cell_at := (Vector2(ravine%int(info.size[0]),ravine/int(info.size[0]))+Vector2(0.5,0.5))*float(info.cell_m)/Map.METRES_PER_UNIT
		check(Map.kind_at(cell_at) == ("River" if fronts else ""),"Kernel kind_at reads a ravine cell as River only on the Fronts map (fronts=%s)" % fronts)
		# Route searches batch kind_at: a window and a segment across a mountain edge must match it piece by piece.
		var centre: Vector2 = Map._mountain_meta[0][4]
		var region := Rect2i(Vector2i((centre/Field.FINE).floor())-Vector2i(200,4),Vector2i(400,9))
		var kinds := Map.kinds_in(region,Field.FINE)
		var mismatched := 0
		var mixed := {}
		for index in kinds.size():
			var piece := region.position+Vector2i(index%region.size.x,index/region.size.x)
			var expected := Map.KINDS.find(Map.kind_at((Vector2(piece)+Vector2(0.5,0.5))*Field.FINE))
			mixed[expected] = true
			if kinds[index] != expected: mismatched += 1
		check(mismatched == 0 and mixed.size() > 1,"Batched kinds match kind_at over a mountain edge (fronts=%s)" % fronts)
		var from := centre-Vector2(300,7)
		var hits := Map.segment_kinds(from,centre,Field.FINE*0.5,Field.FINE,Field.FINE_BASE)
		var expected_hits := PackedInt32Array()
		var steps := maxi(1,ceili(from.distance_to(centre)/(Field.FINE*0.5)))
		for i in steps+1:
			var point := from.lerp(centre,float(i)/steps)
			var kind := Map.KINDS.find(Map.kind_at(point))
			var key := Field.fine_key(point)
			if kind == 0: continue
			var n := expected_hits.size()
			if n > 0 and expected_hits[n-3] == key.x and expected_hits[n-2] == key.y and expected_hits[n-1] == kind: continue
			expected_hits.append_array([key.x,key.y,kind])
		check(hits == expected_hits and not hits.is_empty(),"Segment kinds match kind_at sample by sample (fronts=%s)" % fronts)
	check(blocked > 0,"Parity rays include blocked terrain")
	# Even a warmed clear ray must still test a newly built wall.
	var a := Vector2(100,100)
	var b := a+Vector2(2,0)
	var expected := field.clear_sight(a,b)
	var key := Field.fine_key(a.lerp(b,0.5))
	field.structures[key] = "wall"
	check(not field.clear_sight(a,b),"Ray cache never caches wall visibility")
	field.structures.erase(key)
	check(field.clear_sight(a,b) == expected,"Removing a wall restores the terrain-only sight result")
	Map.configure(true,true)
	# Seed the capacity boundary directly so this check does not trace 50,000 rays.
	field._sight_rays.clear()
	field._sight_generation = Map.generation
	for i in Field.SIGHT_RAY_CACHE_MAX: field._sight_rays[Vector4(i,-1,0,0)] = true
	field.clear_sight(Vector2.ZERO,Vector2.ZERO)
	check(field._sight_rays.size() <= Field.SIGHT_RAY_CACHE_MAX,"Moving sight rays have a bounded cache")
	Map.configure(false)

# Exact building and snapped defensive-work footprints respect all three 50m flag circles without rejecting clear footprints.
func exclusion_case() -> void:
	Map.configure(true)
	var forces := Forces.new()
	forces.theatre = true
	var production := Production.new()
	for centre: Array in Map.definition().layout.capture_points:
		var flag := Map.point(centre)
		check(production.placement_error("barracks",flag+Vector2(64,0)/Map.METRES_PER_UNIT) == "","Actual building footprint just outside flag remains legal")
		check(production.placement_error("barracks",flag+Vector2(62,0)/Map.METRES_PER_UNIT).contains("capture area"),"Building footprint crossing flag is rejected")
		for kind: String in ["wall","trench","minefield","bunker"]:
			for angle in 72:
				var raw := flag+Vector2.from_angle(angle*TAU/72)*52.4/Map.METRES_PER_UNIT
				var snapped: Vector2 = forces.work_position(kind,raw)
				var half := Vector2.ONE*(7.5 if kind == "bunker" else 2.5)/Map.METRES_PER_UNIT
				var closest := flag.clamp(snapped-half,snapped+half)
				var intersects := closest.distance_to(flag)*Map.METRES_PER_UNIT <= 50.001
				var reason: String = forces.work_error(kind,raw,"blue",false)
				check(reason.contains("Capture areas") == intersects,"Snapped "+kind+" footprint matches 50m exclusion at angle "+str(angle))
	Map.configure(false)

# Explicit scenario resource identity, inventories, local prepared oil and complete state.
func resources_case() -> void:
	check(Balance.load_workbook(),"Live workbook loads")
	Map.configure(true)
	var mining := Mining.new()
	check(mining.deposits.size() == 42,"24 copied starting minerals plus 18 neutral minerals")
	check(Mining.rare_earth_cells().size() == 14,"Explicit fourteen mountain-edge candidates")
	var ids := {}
	for deposit: Dictionary in mining.deposits:
		check(not ids.has(deposit.id),"Unique deposit "+deposit.id)
		ids[deposit.id] = true
	for site: String in ["blue_north","blue_south","red_north","red_south"]:
		var resources: Array = mining.deposits.filter(func(d): return d.home_site_id == site)
		check(resources.size() == 6,"Six minerals at "+site)
		check(resources.filter(func(d): return d.resource == "iron").size() == 1,"One Iron at "+site)
		for deposit: Dictionary in resources:
			if deposit.resource != "rare_earth": check(Map.terrain_at(deposit.position) in ["Open","Hills"],"Base mineral left buildable "+deposit.id)
		check(resources.filter(func(d): return d.resource == "gold").size() == 3,"Three Gold at "+site)
		var production := Production.new()
		production.home_site_id = site
		production.side = site.get_slice("_",0)
		var cluster: Array = production.oil.reservoirs.filter(func(r): return r.home_site_id == site)
		check(cluster.size() == 6 and production.oil.reservoirs.size() == 30,"Six base reservoirs and six neutrals")
		for reservoir: Dictionary in cluster:
			check(Map.terrain_at(reservoir.position) in ["Open","Hills"],"Base well left buildable "+reservoir.id)
		var well := production.add_building("oil_well",Map.site_anchor(site),true)
		var refinery := production.add_building("refinery",Map.site_anchor(site)+Vector2(0,35),true)
		production.oil.prepare_base(production,Map.site_anchor(site))
		check(production.oil.connected(production,well) and production.oil.connected(production,refinery),"Prepared local oil connected "+site)
		check(production.oil.site_at(production.buildings[well].position).home_site_id == site,"Prepared well uses own site")
		var restored := Production.new()
		restored.import_state(production.export_state())
		check(restored.export_state() == production.export_state(),"Complete production/oil state round trip")
	var state := mining.export_state()
	mining.deposits[0].owner = "red"
	mining.import_state(state)
	check(mining.export_state() == state,"Complete mineral definition/state round trip")
	Map.configure(false)
	check(Mining.new().deposits.size() == 17,"Disabled scenario preserves legacy mineral count")

# Two-site provenance, continuous terrain/routes, all REE approaches and legacy lifecycle.
func terrain_case() -> void:
	Map.configure(true)
	var definition: Dictionary = Map.definition()
	for key: String in ["layout","placement"]:
		var source: String = definition.provenance[key].source
		check(definition[key] == JSON.parse_string(FileAccess.get_file_as_string("res://"+source)),"Complete packaged "+key+" equals approved source")
	check(World.BOUNDS == Map.BOUNDS and Field.BOUNDS == Map.BOUNDS,"Both consumers use the continuous map bounds")
	check(Map.hills().size() == 6 and Map.woods().size() == 32+Map.hub_edit().woods_m.size() and Map.mountains().size() == 22,"Six hills, thirty-two woods plus the rear-hub strips' woods, eighteen mountains plus four hub outcrops")
	var field := Field.new()
	for area: Dictionary in definition.layout.capture_area_terrain:
		check(World.terrain_at(Map.point(area.center)) == "Open","Flag area stays Open")
		check(Map.excluded(Map.point(area.center)),"Flag excludes construction")
		check(not Map.excluded(Map.point(area.center)+Vector2(0,51.0/Map.METRES_PER_UNIT)),"Construction allowed beyond 50m")
		for hill: Dictionary in area.hilltops:
			var at := Map.point(hill.center)
			check(is_equal_approx(Map.height_at(at*Map.METRES_PER_UNIT),15.0) and World.on_hill(at),"15m crest uses matching simulation high ground")
			var size := Vector2(hill.radii[0],hill.radii[1])/Map.METRES_PER_UNIT
			check(field.route(at-Vector2(size.x*1.1,0),at+Vector2(size.x*1.1,0),"technical") == PackedVector2Array([at+Vector2(size.x*1.1,0)]),"Vehicles cross hill slopes directly")
	for faction: String in ["blue","red"]:
		var a := Map.site_anchor(faction+"_north")
		var b := Map.site_anchor(faction+"_south")
		check(is_equal_approx(a.distance_to(b)*Map.METRES_PER_UNIT,3500.0),"Friendly spacing 3500m")
		check(not World.route(a,b,"technical",field).is_empty(),"Vehicles route between friendly sites")
		var enemy := Map.site_anchor("red_north" if faction == "blue" else "blue_north")
		check(not World.route(a,enemy,"technical",field).is_empty(),"Vehicles route to the other side")
	for x in [-1500.0,500.0,2300.0,4300.0]:
		var a := Map.point([x,-1000])
		var b := Map.point([x,4500])
		check(not World.route(a,b,"technical",field).is_empty(),"Full-square route through rear reserve/former seams")
	var outcrops: Array = []
	for node: Dictionary in definition.placement.neutral_nodes:
		if node.kind == "rare_earth": outcrops.append(node)
	for pair: Array in definition.placement.starting_rare_earth_relocation_option.edge_outcrops_by_site.values(): outcrops.append_array(pair)
	# The six large mountains are the same reflected left-right and top-bottom.
	var axis := Map.point([1415,1750])
	for y in [-446.0,697.0,1247.0,2253.0,2803.0,3946.0]:
		for x in [925.0,1415.0,1905.0]:
			var at := Map.point([x,y])
			check(World.terrain_at(at) == "Mountain" and World.terrain_at(Vector2(2*axis.x-at.x,at.y)) == "Mountain"
				and World.terrain_at(Vector2(at.x,2*axis.y-at.y)) == "Mountain","Mirrored mountain at %d,%d" % [x,y])
	# Every quarter is a mirror image: ground, minerals and wells.
	var centre := Map.point([1415,1750])
	var reflect := func(at: Vector2): return [Vector2(2*centre.x-at.x,at.y),Vector2(at.x,2*centre.y-at.y)]
	var unlike := 0
	var old_edge := Map.point([-1585,0]).x # The original 6 km square; the rear-hub strips lie outside it.
	for i in 6000:
		var at := Vector2(old_edge+fposmod(i*97.137,centre.x-old_edge),fposmod(i*53.771,centre.y))
		for other: Vector2 in reflect.call(at):
			if World.terrain_at(other) != World.terrain_at(at): unlike += 1
	check(unlike <= 6,"Ground mirrors across both axes (%d of 12000 samples differ)" % unlike)
	# The rear-hub strips are drawn for Blue and mirrored left to right for Red.
	unlike = 0
	for i in 6000:
		var at := Vector2(fposmod(i*97.137,old_edge),fposmod(i*53.771,Map.BOUNDS.size.y))
		if World.terrain_at(Vector2(2*centre.x-at.x,at.y)) != World.terrain_at(at): unlike += 1
	check(unlike <= 6,"The rear-hub strips mirror left to right (%d of 6000 samples differ)" % unlike)
	var things: Array = []
	for deposit: Dictionary in Mining.new().deposits: things.append([deposit.resource,deposit.position])
	for well: Dictionary in preload("res://campaign/oil_network.gd").new().reservoirs: things.append(["oil",well.position])
	var lonely := 0
	for thing: Array in things:
		for other: Vector2 in reflect.call(thing[1]):
			if not things.any(func(t): return t[0] == thing[0] and t[1].distance_to(other) < 0.1):
				lonely += 1
	check(lonely == 0,"Minerals and wells mirror across both axes (%d without a twin)" % lonely)
	for node: Dictionary in definition.placement.neutral_nodes:
		if node.kind != "rare_earth": check(World.terrain_at(Map.point(node.position_m)) in ["Open","Hills"],"Resource left buildable "+node.id)
	for node: Dictionary in outcrops:
		var deposit := Map.point(node.position_m)
		var approach := Map.point(node.open_approach_m)
		check(World.terrain_at(deposit) == "Mountain" and World.terrain_at(approach) == "Open","REE mountain edge / Open approach")
		Field.road_cells.clear()
		Field.pave_pad(deposit)
		var pads := Field.road_cells.duplicate()
		check(not World.route(approach,deposit,"miner",field).is_empty(),"Real Field route enters REE foundation without an approach road")
		check(not World.route(deposit,approach,"miner",field).is_empty(),"Real Field route exits REE foundation")
		check(Field.road_cells == pads,"Routing never adds approach road pieces")
	Field.road_cells[Vector2i(1,1)] = true
	Map.configure(false)
	check(Field.terrain_at(Vector2(40,40)) != "" and Field.road_cells.is_empty(),"Switching definitions drops scenario roads")
	check(World.BOUNDS == Rect2(0,-540,960,1620) and Field.BOUNDS.size == Vector2(960,540),"Legacy bounds restored")
	check(Landforms.hill_strength(Vector2(210,170)) > 0.9,"Legacy hills restored")

# Continuous development-map view, dimensions, heights, markers and deterministic woods.
# Optional scripted visual evidence: --script res://tests/test_two_site_rules.gd -- render
func view_case() -> void:
	Map.configure(true)
	var fixture := Fixture.new()
	root.add_child(fixture)
	var view := View.new()
	fixture.add_child(view)
	view.setup(fixture)
	check(view.name == "TwoSiteView","Named development view")
	var ground: MeshInstance3D = view.get_node("ContinuousGround")
	var bounds := ground.mesh.get_aabb()
	check(bounds.position.x == 0 and bounds.position.z == 0 and bounds.size.x == 10000 and bounds.size.z == 6000,"Visible ground covers the complete 10 x 6 km map")
	var normals: PackedVector3Array = ground.mesh.surface_get_arrays(0)[Mesh.ARRAY_NORMAL]
	check(not normals.is_empty() and normals[0].y > 0.99,"Ground front faces and lighting normals point upward")
	var peak := 0.0
	var height_ok := true
	for vertex in view.terrain_vertices:
		height_ok = height_ok and absf(vertex.y-Map.height_at(Vector2(vertex.x,vertex.z))) < 0.001
		peak = maxf(peak,vertex.y)
	check(height_ok,"All terrain vertices agree with authoritative picking height")
	for area in Map.definition().layout.capture_area_terrain:
		for hill in area.hilltops:
			var at := Map.point(hill.center)*Map.METRES_PER_UNIT
			var found := false
			for vertex in view.terrain_vertices:
				if Vector2(vertex.x,vertex.z).distance_to(at) < 0.001:
					found = absf(vertex.y-15.0) < 0.001
					break
			check(found,"Rendered 15m hill crest "+str(at))
	check(peak > 15,"Mountain outcrops are present in the ground mesh")
	for site in Map.definition().layout.sites:
		check(view.get_node(str(site.id)+"Clearing").get_meta("side_m") == 600,"600m clearing "+str(site.id))
		check(view.get_node(str(site.id)+"Territory").get_meta("side_m") == 1000,"1000m reference territory "+str(site.id))
		var label: Label3D = view.get_node(str(site.id)+"Label")
		check(label.text.contains("ACTIVE") == (site.id == fixture.map_site_id),"Active label agrees with selected anchor")
	for point in Map.definition().layout.capture_sites:
		var ring: MeshInstance3D = view.get_node(str(point.id)+"Exclusion")
		check(ring.get_meta("radius_m") == 50,"50m capture exclusion")
		check(view.has_node(str(point.id)+"Flag"),"Neutral flag marker")
		for vertex in ring.mesh.surface_get_arrays(0)[Mesh.ARRAY_VERTEX]:
			check(absf(vertex.y-Map.height_at(Vector2(vertex.x,vertex.z))-0.7) < 0.001,"Exclusion line follows terrain")
	for hub in Map.definition().placement.map_edit_20261126.export_hubs:
		var link: Node3D = view.get_node(str(hub.site)+"EdgeLink")
		var road: MeshInstance3D = link.get_node("Road")
		var reach := road.mesh.get_aabb()
		var edge: float = link.get_meta("edge_x")
		check(absf((reach.position.x if edge == 0.0 else reach.end.x)-edge) < 0.01 and link.get_child_count() > 20,
			"Road and rail run from the Export Hub to the map edge: "+str(hub.site))
	check(view.find_children("*","CollisionObject3D",true,false).is_empty(),"Reference overlays and scenery never add collisions")
	check(view.tree_positions.size() > 1000,"Repeated woodland patches have visible trees")
	var tree_ok := true
	var patches := {}
	for tree in view.tree_positions:
		tree_ok = tree_ok and Map.terrain_at(tree/Map.METRES_PER_UNIT) == "Woods"
		for area in Map.definition().layout.capture_area_terrain:
			for patch in area.woodland_patches:
				var at := Map.point(patch.center)*Map.METRES_PER_UNIT
				var delta: Vector2 = (tree-at)/Vector2(patch.radii[0],patch.radii[1])
				if delta.length_squared() <= 1: patches[str(patch.center)] = true
	check(tree_ok and patches.size() == 16,"Trees stay inside every wood, all 16 round patches planted")
	var species := {}
	for layer: MultiMeshInstance3D in view.find_children("ApprovedWoodlandTrees*","MultiMeshInstance3D",false,false):
		if not "_distant" in layer.name: species[layer.multimesh.mesh] = true # Distant layers use a card-free copy per species.
	check(species.size() == 4,"Woods mix all four tree species: %d" % species.size())
	# Strategic view: merged far layers hold exactly the per-chunk far instances, in far fewer nodes, and swap in above STRATEGIC_ALTITUDE.
	var instances := func(layers: Array) -> int: return layers.reduce(func(total, l): return total+l.multimesh.instance_count,0)
	check(instances.call(view._strategic_far) == instances.call(view._chunk_far) and view._strategic_far.size()*2 < view._chunk_far.size(),
		"Merged far scenery keeps all %d instances in %d nodes (was %d)" % [instances.call(view._chunk_far),view._strategic_far.size(),view._chunk_far.size()])
	view.set_camera_altitude(view.STRATEGIC_ALTITUDE)
	check(view._strategic_far.all(func(l): return l.visible) and view._chunk_far.all(func(l): return not l.visible),"From the strategic view only the merged far layers draw")
	view.set_camera_altitude(view.STRATEGIC_ALTITUDE-1.0)
	check(view._strategic_far.all(func(l): return not l.visible) and view._chunk_far.all(func(l): return l.visible),"Below it the per-chunk far layers draw again")
	# Ground detail normals fade out with altitude, then the cheaper flat-normal shader takes over (strategic GPU).
	view.set_camera_altitude(view.NORMAL_FADE.y)
	check(view.ground_material.shader == view._ground_shaders[1] and "FLAT_NORMALS" in view._ground_shaders[1].code,"High ground drops detail normals")
	view.set_camera_altitude(view.NORMAL_FADE.x)
	check(view.ground_material.shader == view._ground_shaders[0] and view.ground_material.get_shader_parameter("normal_detail") == 1.0,"Low ground keeps full detail normals")
	var rocks_ok := true
	for rock in view.rock_positions:
		rocks_ok = rocks_ok and Map.terrain_at(rock/Map.METRES_PER_UNIT) == "Mountain"
	check(view.rock_positions.size() > 600 and rocks_ok,"Boulders and cliffs stand on mountain ground: %d" % view.rock_positions.size())
	var hill_rocks_ok := true
	for rock in view.hill_rock_positions:
		hill_rocks_ok = hill_rocks_ok and Map.terrain_at(rock/Map.METRES_PER_UNIT) == "Hills"
	check(view.hill_rock_positions.size() > 40 and hill_rocks_ok,"Passable hills carry rocky spine outcrops: %d" % view.hill_rock_positions.size())
	check(Map.mountains()[0].size() > 16 and Map.height_at(Map.point([1415,1247])*Map.METRES_PER_UNIT) > Map.height_at(Map.point([1415,1135])*Map.METRES_PER_UNIT)+20.0,"Mountains use organic non-rectangular outlines and rise to an arête spine instead of a flat table")
	var first_rocks := view.rock_positions.duplicate()
	var first_trees := view.tree_positions.duplicate()
	var child_count := view.get_child_count()
	fixture.map_site_id = "red_north"
	view.setup(fixture)
	check(first_rocks == view.rock_positions,"Mountain rocks are deterministic")
	check(first_trees == view.tree_positions,"Tree placement is deterministic across scenario setup")
	check(child_count == view.get_child_count(),"Setup replaces old view without duplicated markers")
	check(view.get_node("red_northLabel").text.contains("ACTIVE"),"Setup refreshes selected-site label")
	if "render" in OS.get_cmdline_user_args():
		await _capture(view)
	await process_frame
	fixture.queue_free()
	await process_frame
	Map.configure(false)

func _capture(view: Node3D) -> void:
	var sun := DirectionalLight3D.new()
	sun.rotation_degrees = Vector3(-55,-25,0)
	sun.light_energy = 1.2
	view.add_child(sun)
	var environment := WorldEnvironment.new()
	environment.environment = Environment.new()
	environment.environment.background_mode = Environment.BG_COLOR
	environment.environment.background_color = Color(0.12,0.16,0.19)
	environment.environment.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
	environment.environment.ambient_light_color = Color(0.8,0.85,0.95)
	environment.environment.ambient_light_energy = 0.7
	view.add_child(environment)
	var camera := Camera3D.new()
	view.add_child(camera)
	camera.current = true
	camera.projection = Camera3D.PROJECTION_ORTHOGONAL
	camera.far = 16000
	camera.size = 6800
	camera.position = Vector3(3000,8000,3000)
	camera.look_at(Vector3(3000,0,3000),Vector3(0,0,-1))
	await _save_capture("view-full-map.png")
	camera.size = 1150
	var center := Map.site_anchor("red_north")*Map.METRES_PER_UNIT
	camera.position = Vector3(center.x+450,900,center.y+650)
	camera.look_at(Vector3(center.x,0,center.y))
	await _save_capture("view-active-site.png")
	camera.size = 1500
	center = Map.point([1415,1750])*Map.METRES_PER_UNIT
	camera.position = Vector3(center.x,1200,center.y+950)
	camera.look_at(Vector3(center.x,0,center.y))
	await _save_capture("view-central-terrain.png")

func _save_capture(filename: String) -> void:
	for i in 5: await process_frame
	await RenderingServer.frame_post_draw
	DirAccess.make_dir_recursive_absolute("res://outputs/two-site-map")
	check(root.get_texture().get_image().save_png("res://outputs/two-site-map/"+filename) == OK,"Rendered "+filename)

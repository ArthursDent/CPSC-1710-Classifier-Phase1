extends RefCounted
# Finished trenches drawn as one continuous dug network (user, 2026-12-06): a channel wide enough for infantry at
# their drawn size, a firing ledge along every wall, a sloped sandbag berm and a spoil apron. The rules keep their
# 5 m pieces; here each piece only adds centre lines. The ground is opened over every 5 m cell the network touches
# and the mesh covers those cells exactly, so the opening never shows. Each cell is its own mesh, rebuilt only
# when the centre lines near it change.
const World = preload("res://shared/world.gd")
const Field = preload("res://campaign/battlefield.gd")
const DefensiveModels = preload("res://world/defensive_models.gd")

const PIECE := 5.0 # Metres: one opened ground cell, the rules' piece grid.
const SAMPLE := 0.5 # Metres: mesh columns.
const PER := 10 # Samples along a cell side.
const HALF := 3.5 # Half the channel width.
const LEDGE := 1.5 # Firing ledge width along each wall.
const LEDGE_AT := HALF-LEDGE*0.5 # A firing soldier stands this far from the centre line.
const BERM := 1.5 # Sandbag berm width beyond the wall.
const PARAPET := 1.6 # Berm height above the ground.
const REACH := HALF+BERM # Cells within this of a centre line are opened and drawn.
const FLOOR := -1.2*DefensiveModels.OCCUPANT_SCALE
const STEP := 0.55*DefensiveModels.OCCUPANT_SCALE # Ledge height above the floor.
const DECK_HALF := 2.6 # Half a bridge deck's width: the berm gap it sits in.
const SKIRT := 1.0 # Hides seams where the drawn ground meets the terrain.
const COLORS := {"floor":Color("#3d3426"),"ledge":Color("#5a4630"),"wood":Color("#4a3620"),
	"sand":Color("#9a8a62"),"sand_alt":Color("#857552"),"spoil":Color("#6e6040"),"ground":Color("#4e5c1e")}

var segments: Array[Vector4] = [] # Centre lines (a.x, a.z, b.x, b.z), metres.
var cell_segments := {} # 5 m cell -> Array[Vector4] of centre lines within REACH.
var nodes := {} # 5 m cell -> MeshInstance3D
var signatures := {} # 5 m cell -> centre lines near it when built
var gaps: Array[Rect2] = [] # Metres: berm cut flat where a bridge deck crosses.
var material: StandardMaterial3D
var _heights := {} # Sample -> ground height, for one sync.

static func cell_of(metres: Vector2) -> Vector2i:
	return Vector2i((metres/PIECE).floor())

# Centre lines from the finished pieces: between connected pieces, along each angled piece, and a short stub for a
# lone one. `bridges` holds (x, z, 1 if the deck runs east-west else 0) in metres for each bridge over a trench.
func plan(structures: Dictionary, poses: Dictionary, axes: Dictionary, bridges: Array[Vector3] = []) -> void:
	gaps.clear()
	for bridge: Vector3 in bridges:
		var half := Vector2(REACH+0.5,DECK_HALF) if bridge.z > 0.5 else Vector2(DECK_HALF,REACH+0.5)
		gaps.append(Rect2(Vector2(bridge.x,bridge.y)-half,half*2.0))
	segments.clear()
	cell_segments.clear()
	var point := func(cell: Vector2i) -> Vector2:
		return World.to_metres(poses[cell].at if poses.has(cell) else Field.key_center(cell))
	for cell: Vector2i in structures:
		if structures[cell] != "trench": continue
		var at: Vector2 = point.call(cell)
		var linked := false
		for side: Vector2i in DefensiveModels.SIDE_NORMALS:
			if structures.get(cell+side,"") != "trench": continue
			linked = true
			if side == Vector2i.RIGHT or side == Vector2i.DOWN: _add(at,point.call(cell+side))
		if poses.has(cell):
			var along := Vector2.from_angle(float(poses[cell].angle))*float(poses[cell].length)*0.5
			_add(at-along,at+along)
		elif not linked:
			var axis := Vector2(axes.get(cell,Vector2i.RIGHT))
			_add(at-axis,at+axis)

func _add(a: Vector2, b: Vector2) -> void:
	var line := Vector4(a.x,a.y,b.x,b.y)
	segments.append(line)
	var low := cell_of(Vector2(minf(a.x,b.x),minf(a.y,b.y))-Vector2.ONE*REACH)
	var high := cell_of(Vector2(maxf(a.x,b.x),maxf(a.y,b.y))+Vector2.ONE*REACH)
	for x in range(low.x,high.x+1):
		for y in range(low.y,high.y+1):
			var cell := Vector2i(x,y)
			var box := Rect2(Vector2(cell)*PIECE,Vector2.ONE*PIECE)
			if _box_distance(box,a,b) > REACH: continue
			if not cell_segments.has(cell): cell_segments[cell] = []
			cell_segments[cell].append(line)

# Distance from a centre line to the nearest point of a box, sampled finely enough for a 5 m cell.
static func _box_distance(box: Rect2, a: Vector2, b: Vector2) -> float:
	var best := INF
	for i in 9:
		var p := a.lerp(b,i/8.0)
		best = minf(best,p.distance_to(p.clamp(box.position,box.end)))
	return best

# Opened 5 m cells, as floor(metres / 5).
func cells() -> Array[Vector2i]:
	var found: Array[Vector2i] = []
	found.assign(cell_segments.keys())
	return found

# Distance from a point (metres) to the nearest centre line; INF away from the network.
func distance(metres: Vector2) -> float:
	var best := INF
	for line: Vector4 in cell_segments.get(cell_of(metres),[]):
		best = minf(best,_segment_distance(metres,Vector2(line.x,line.y),Vector2(line.z,line.w)))
	return best

static func _segment_distance(p: Vector2, a: Vector2, b: Vector2) -> float:
	var ab := b-a
	var t := 0.0 if ab.length_squared() < 0.000001 else clampf((p-a).dot(ab)/ab.length_squared(),0.0,1.0)
	return p.distance_to(a+ab*t)

func clear() -> void:
	for node: Node in nodes.values(): node.queue_free()
	nodes.clear()
	signatures.clear()

# Builds or drops cell meshes under `parent` to match the last plan. `height` maps metres to ground height.
func sync(parent: Node3D, height: Callable) -> void:
	_heights.clear()
	for cell: Vector2i in nodes.keys():
		if not cell_segments.has(cell):
			nodes[cell].queue_free()
			nodes.erase(cell)
			signatures.erase(cell)
	for cell: Vector2i in cell_segments:
		var signature := _signature(cell)
		if signatures.get(cell) == signature: continue
		signatures[cell] = signature
		if nodes.has(cell): nodes[cell].queue_free()
		var node := MeshInstance3D.new()
		node.name = "Trench_%d_%d" % [cell.x,cell.y]
		node.mesh = _cell_mesh(cell,height)
		node.material_override = _material()
		parent.add_child(node)
		nodes[cell] = node

# Centre lines that shape this cell or the ground cut around it.
func _signature(cell: Vector2i) -> Array:
	var near := {}
	for x in range(-2,3):
		for y in range(-2,3):
			for line: Vector4 in cell_segments.get(cell+Vector2i(x,y),[]): near[line] = true
	var found := near.keys()
	found.sort()
	var area := Rect2((Vector2(cell)-Vector2.ONE*2.0)*PIECE,Vector2.ONE*PIECE*5.0)
	for gap in gaps:
		if gap.intersects(area): found.append(gap)
	return found

func _material() -> StandardMaterial3D:
	if material == null:
		material = StandardMaterial3D.new()
		material.vertex_color_use_as_albedo = true
		material.roughness = 0.95
	return material

# Sample column: [top height, ground height, kind] or null outside the opened cells.
func _column(sample: Vector2i, height: Callable) -> Variant:
	var centre := (Vector2(sample)+Vector2.ONE*0.5)*SAMPLE
	if not cell_segments.has(cell_of(centre)): return null
	if not _heights.has(sample): _heights[sample] = float(height.call(centre))
	var g: float = _heights[sample]
	var d := distance(centre)
	if d <= HALF-LEDGE: return [g+FLOOR,g,"floor"]
	if d <= HALF: return [g+FLOOR+STEP,g,"ledge"]
	if d <= REACH and gaps.any(func(gap: Rect2) -> bool: return gap.has_point(centre)):
		return [g+0.02,g,"spoil"] # Levelled for the bridge deck.
	if d <= REACH: # Full height against the wall, sloping away outside.
		var rise := clampf((REACH-d)/BERM*2.0,0.0,1.0)
		var bag := "sand" if (sample.x/2+sample.y/2)%2 == 0 else "sand_alt"
		return [g+PARAPET*rise,g,bag if rise >= 1.0 else "spoil"]
	return [g+0.02,g,"ground"]

func _cell_mesh(cell: Vector2i, height: Callable) -> ArrayMesh:
	var verts := PackedVector3Array()
	var normals := PackedVector3Array()
	var colors := PackedColorArray()
	var sides := [Vector2i.LEFT,Vector2i.RIGHT,Vector2i.UP,Vector2i.DOWN]
	for ix in PER:
		for iz in PER:
			var sample := cell*PER+Vector2i(ix,iz)
			var column: Array = _column(sample,height)
			var top: float = column[0]
			var x0 := sample.x*SAMPLE
			var z0 := sample.y*SAMPLE
			_quad(verts,normals,colors,Vector3(x0,top,z0),Vector3(x0+SAMPLE,top,z0),Vector3(x0+SAMPLE,top,z0+SAMPLE),Vector3(x0,top,z0+SAMPLE),Vector3.UP,COLORS[column[2]])
			for side: Vector2i in sides:
				var next: Variant = _column(sample+side,height)
				var bottom: float = top-SKIRT if next == null else float(next[0])
				if bottom >= top-0.001: continue
				# The face on this column's `side` edge, seen from the lower neighbour.
				var mid := Vector2(x0,z0)+Vector2.ONE*SAMPLE*0.5+Vector2(side)*SAMPLE*0.5
				var across := Vector2(-side.y,side.x)*SAMPLE*0.5
				var a := mid-across
				var b := mid+across
				var normal := Vector3(side.x,0,side.y)
				var ground: float = column[1]
				var split := clampf(ground,bottom,top) if column[2] != "ground" else bottom
				if split > bottom+0.001: # Timber revetment below the ground line.
					_quad(verts,normals,colors,Vector3(a.x,bottom,a.y),Vector3(b.x,bottom,b.y),Vector3(b.x,split,b.y),Vector3(a.x,split,a.y),normal,COLORS.wood)
				if top > split+0.001:
					_quad(verts,normals,colors,Vector3(a.x,split,a.y),Vector3(b.x,split,b.y),Vector3(b.x,top,b.y),Vector3(a.x,top,a.y),normal,COLORS[column[2]].darkened(0.12))
	var arrays := []
	arrays.resize(Mesh.ARRAY_MAX)
	arrays[Mesh.ARRAY_VERTEX] = verts
	arrays[Mesh.ARRAY_NORMAL] = normals
	arrays[Mesh.ARRAY_COLOR] = colors
	var mesh := ArrayMesh.new()
	mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES,arrays)
	return mesh

# Two triangles wound to face `normal` (Godot's front faces are clockwise).
static func _quad(verts: PackedVector3Array, normals: PackedVector3Array, colors: PackedColorArray, a: Vector3, b: Vector3, c: Vector3, d: Vector3, normal: Vector3, color: Color) -> void:
	var order := [a,b,c,d] if (b-a).cross(c-a).dot(normal) < 0.0 else [a,d,c,b]
	for i in [0,1,2,0,2,3]:
		verts.append(order[i])
		normals.append(normal)
		colors.append(color)

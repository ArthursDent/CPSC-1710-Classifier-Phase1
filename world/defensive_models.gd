extends RefCounted
# Metre-scale field works: Package 6 uses authored concrete wall spans/posts and
# layered minefield props; trenches and fallback coarse roads stay procedural here.

const WALL_STRAIGHT_SCENE = preload("res://assets/models/defenses/wall_straight_5m.glb")
const WALL_POST_SCENE = preload("res://assets/models/defenses/wall_joint_post.glb")
const MINE_SIGN_SCENE = preload("res://assets/models/defenses/minefield_warning_sign.glb")
const MINE_STAKE_SCENE = preload("res://assets/models/defenses/minefield_marker_stake.glb")
const MINE_GROUND_SCENE = preload("res://assets/models/defenses/minefield_ground_detail.glb")
const SIDE_NORMALS := [Vector2i.LEFT, Vector2i.RIGHT, Vector2i.UP, Vector2i.DOWN]

# Dug trench tiles. Port bits follow SIDE_NORMALS: W=1, E=2, N=4, S=8. Ends and lone pieces are closed with
# sandbags; the four-way crossing is open like a hallway (user, 2026-11-25).
const TRENCH_SCENES := {
	"straight":preload("res://assets/models/defenses/trench_straight_5m.glb"),
	"corner":preload("res://assets/models/defenses/trench_corner_5m.glb"),
	"t_junction":preload("res://assets/models/defenses/trench_t_junction_5m.glb"),
	"cross":preload("res://assets/models/defenses/trench_cross_5m.glb"),
	"end":preload("res://assets/models/defenses/trench_end_5m.glb"),
	"single":preload("res://assets/models/defenses/trench_single_5m.glb"),
}
const TRENCH_PORTS := {"straight":3, "corner":5, "t_junction":7, "cross":15, "end":1}
# Occupied works are drawn at the infantry's drawn size, world.gd UNIT_VISUAL_SCALE*INFANTRY_SCALE, so figures never
# shrink to enter (user, 2026-12-06). Trench pieces only deepen: their width is held by the 5 m piece grid.
const OCCUPANT_SCALE := 3.3

# Module and quarter turns about +Y for the sides that connect to other trench pieces.
static func trench_module(ports: int, axis: Vector2i) -> Array:
	if ports == 0: return ["single",1 if axis == Vector2i.DOWN else 0]
	for kind: String in TRENCH_PORTS:
		var turned: int = TRENCH_PORTS[kind]
		for quarters in 4:
			if turned == ports: return [kind,quarters]
			# One quarter turn takes W to S, E to N, N to W and S to E.
			turned = (8 if turned & 1 else 0) | (4 if turned & 2 else 0) | (1 if turned & 4 else 0) | (2 if turned & 8 else 0)
	return ["single",0]

static func make(kind: String, cell_metres: float, options := {}) -> Node3D:
	var root := Node3D.new()
	root.name = "Defense_" + kind
	match kind:
		"wall": _wall(root, cell_metres, int(options.get("post_mask", 3)))
		"trench", "dug_in":
			var module: String = options.get("module","single")
			if kind == "trench" and cell_metres <= 5.5 and module != "":
				var piece: Node3D = TRENCH_SCENES[module].instantiate()
				piece.scale.y = OCCUPANT_SCALE
				root.add_child(piece)
			else: _trench(root, cell_metres) # A company's own scrape.
		"minefield":
			_minefield(root, cell_metres, int(options.get("open_mask", 15)), options.get("cell", Vector2i.ZERO))
			for prop: GeometryInstance3D in root.find_children("*", "GeometryInstance3D", true, false):
				prop.visibility_range_end = MINE_DRAW_RANGE
		"road": _road(root, cell_metres)
	return root

# Camera distance (m) beyond which minefield props are not drawn: from the strategic view (camera >= 1400 m up, where
# units are symbols) a 5 m piece is about a pixel and each prop is ~10 draw calls (user budget: draws <= 1500).
const MINE_DRAW_RANGE := 2500.0

static func set_minefield_layers(node: Node3D, show_markers: bool, show_detail: bool) -> void:
	if node == null: return
	var markers := node.get_node_or_null("Markers")
	if markers != null: markers.visible = show_markers
	var detail := node.get_node_or_null("GroundDetail")
	if detail != null: detail.visible = show_detail

static func _material(color: String) -> StandardMaterial3D:
	var mat := StandardMaterial3D.new()
	mat.albedo_color = Color(color)
	mat.roughness = 0.94
	return mat

static func _box(root: Node3D, label: String, size: Vector3, at: Vector3, color: String) -> MeshInstance3D:
	var node := MeshInstance3D.new()
	node.name = label
	node.set_meta("detail", label)
	var mesh := BoxMesh.new()
	mesh.size = size
	node.mesh = mesh
	node.position = at
	node.material_override = _material(color)
	root.add_child(node)
	return node

static func _wall(root: Node3D, cell: float, post_mask := 3) -> void:
	var spans := 1 if cell <= 5.5 else maxi(1, int(floor(cell / 5.0)))
	var total := spans * 5.0
	var start_x := -total * 0.5
	for i in spans:
		var span: Node3D = WALL_STRAIGHT_SCENE.instantiate()
		span.name = "WallSpan_%d" % i
		span.position.x = start_x + (i + 0.5) * 5.0
		root.add_child(span)
	for j in spans + 1:
		if j == 0 and (post_mask & 1) == 0: continue
		if j == spans and (post_mask & 2) == 0: continue
		var post: Node3D = WALL_POST_SCENE.instantiate()
		post.name = "WallJointPost_%d" % j
		post.position.x = start_x + j * 5.0
		root.add_child(post)

static func _trench(root: Node3D, cell: float) -> void:
	# Terrain is not excavated: a dark floor and low revetments imply depth.
	# Three traverses break the silhouette of a straight, exposed ditch.
	var length := minf(cell - 8.0, 72.0) / 3.0
	for segment in 3:
		var x := (segment - 1) * length
		var z := 0.0 if segment % 2 == 0 else 2.5
		_box(root, "TrenchFloor", Vector3(length + 0.1, 0.06, 2.1), Vector3(x, 0.045, z), "#24241b")
		for side in [-1.0, 1.0]:
			_box(root, "EarthParapet", Vector3(length, 0.38, 0.85), Vector3(x, 0.19, z + side * 1.65), "#665a3f")
			_box(root, "TimberRevetment", Vector3(length, 0.48, 0.12), Vector3(x, 0.25, z + side * 1.07), "#766548")
			var count := maxi(2, int(length / 1.25))
			for i in count:
				var bx := x - length * 0.5 + (i + 0.5) * length / count
				var bag := _box(root, "Sandbag", Vector3(length / count - 0.08, 0.28, 0.55), Vector3(bx, 0.49, z + side * 1.48), "#9a906d" if i % 3 else "#887e5f")
				bag.rotation.y = sin(i * 2.1) * 0.045
				if i % 3 == 0:
					_box(root, "RevetmentStake", Vector3(0.12, 0.64, 0.13), Vector3(bx, 0.32, z + side * 0.98), "#4e4633")
		for i in maxi(2, int(length / 2.0)):
			_box(root, "Duckboard", Vector3(1.55, 0.06, 1.5), Vector3(x - length * 0.5 + 1.0 + i * 2.0, 0.10, z), "#625a42")
	# Dark connecting passages at the two doglegs.
	for x in [-length * 0.5, length * 0.5]:
		_box(root, "Traverse", Vector3(1.8, 0.07, 4.6), Vector3(x, 0.06, 1.25), "#29281e")

# One 5 m piece of mountain road: a graded gravel bed with a kerb stone at each corner of both edges.
static func _road(root: Node3D, cell: float) -> void:
	_box(root, "RoadBed", Vector3(cell, 0.22, cell), Vector3(0, 0.08, 0), "#8f8672")
	for side in [-1.0, 1.0]:
		_box(root, "RoadKerb", Vector3(0.5, 0.3, cell * 0.7), Vector3(side * (cell * 0.5 - 0.25), 0.2, 0), "#6c675b")

static func _add_mine_prop(parent: Node3D, scene: PackedScene, prop_name: String, at: Vector3, yaw := 0.0) -> void:
	var node: Node3D = scene.instantiate()
	node.name = prop_name
	node.position = at
	node.rotation.y = yaw
	parent.add_child(node)

static func _minefield(root: Node3D, cell: float, open_mask := 15, cell_key := Vector2i.ZERO) -> void:
	var markers := Node3D.new()
	markers.name = "Markers"
	root.add_child(markers)
	var ground_detail := Node3D.new()
	ground_detail.name = "GroundDetail"
	root.add_child(ground_detail)
	var half := cell * 0.5
	var edge_offset := maxf(0.5, half - 0.35)
	var isolated := open_mask == 15
	var segments := 1 if cell <= 5.5 else maxi(2, int(floor(cell / 5.0)))
	for idx in SIDE_NORMALS.size():
		if (open_mask & (1 << idx)) == 0: continue
		var normal := Vector2(SIDE_NORMALS[idx])
		var tangent := Vector2(-normal.y, normal.x)
		var yaw := atan2(-normal.x, -normal.y)
		var axis_coord := cell_key.x if idx >= 2 else cell_key.y
		for seg in segments:
			var seg_center := ((seg + 0.5) / segments - 0.5) * (edge_offset * 2.0) if segments > 1 else 0.0
			var has_sign := (isolated and idx >= 2) or (not isolated and ((axis_coord + seg) & 1) == 0)
			if has_sign:
				var sign_pos := normal * edge_offset + tangent * seg_center
				_add_mine_prop(markers, MINE_SIGN_SCENE, "WarningSign_%d_%d" % [idx, seg], Vector3(sign_pos.x, 0.0, sign_pos.y), yaw)
			else:
				var center_stake := normal * edge_offset + tangent * seg_center
				_add_mine_prop(markers, MINE_STAKE_SCENE, "MarkerStake_%d_%d_c" % [idx, seg], Vector3(center_stake.x, 0.0, center_stake.y), yaw)
			for side_s: float in [-1.45, 1.45]:
				var along: float = seg_center + side_s
				if absf(along) > edge_offset - 0.45: continue
				var stake_pos: Vector2 = normal * edge_offset + tangent * along
				_add_mine_prop(markers, MINE_STAKE_SCENE, "MarkerStake_%d_%d_%s" % [idx, seg, "l" if side_s < 0.0 else "r"], Vector3(stake_pos.x, 0.0, stake_pos.y), yaw)
	var patches_per_axis := 2 if cell <= 5.5 else maxi(3, int(floor(cell / 12.0)))
	var span := maxf(0.8, half - 0.75)
	var seed := absi(cell_key.x * 73 + cell_key.y * 151)
	for row in patches_per_axis:
		for col in patches_per_axis:
			var frac_x := ((col + 0.5) / patches_per_axis - 0.5) * 2.0
			var frac_z := ((row + 0.5) / patches_per_axis - 0.5) * 2.0
			var jx := sin(float(seed + row * 7 + col * 13)) * minf(0.32, span * 0.2)
			var jz := cos(float(seed + row * 11 + col * 5)) * minf(0.32, span * 0.2)
			var px := clampf(frac_x * span + jx, -span, span)
			var pz := clampf(frac_z * span + jz, -span, span)
			var patch_yaw := float((seed + row * 3 + col * 5) % 8) * (PI * 0.25)
			_add_mine_prop(ground_detail, MINE_GROUND_SCENE, "GroundPatch_%d_%d" % [row, col], Vector3(px, 0.0, pz), patch_yaw)

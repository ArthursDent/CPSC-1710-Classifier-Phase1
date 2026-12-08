extends RefCounted

const SHADER = preload("res://world/unit_underlay.gdshader")
const Map = preload("res://shared/two_site_map.gd")
const SEGMENTS := 16 # 49 height samples per rebuild: moving formations rebuild every view sync.
const RINGS := 3
static var _points := PackedVector2Array()
static var _uvs := PackedVector2Array()
static var _indices := PackedInt32Array()

# The disc topology is identical for every formation. Share one vertex per
# ring/segment instead of submitting duplicate triangle corners every tick.
static func _prepare() -> void:
	if not _points.is_empty(): return
	_points.append(Vector2.ZERO)
	_uvs.append(Vector2.ONE*0.5)
	for ring in range(1,RINGS+1):
		for segment in SEGMENTS:
			var point := Vector2.from_angle(TAU*segment/SEGMENTS)*float(ring)/RINGS
			_points.append(point)
			_uvs.append(point*0.5+Vector2.ONE*0.5)
	for ring in RINGS:
		for segment in SEGMENTS:
			var next := (segment+1)%SEGMENTS
			var outer := 1+ring*SEGMENTS+segment
			var outer_next := 1+ring*SEGMENTS+next
			if ring == 0:
				_indices.append_array(PackedInt32Array([0,outer_next,outer]))
			else:
				var inner := outer-SEGMENTS
				var inner_next := outer_next-SEGMENTS
				_indices.append_array(PackedInt32Array([inner,outer_next,outer,inner,inner_next,outer_next]))

static func create(hostile: bool, neutral: bool) -> MeshInstance3D:
	var node := MeshInstance3D.new()
	node.name = "UnitUnderlay"
	node.mesh = ArrayMesh.new()
	node.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	var material := ShaderMaterial.new()
	material.shader = SHADER
	material.set_shader_parameter("tint",Color(1.0,0.72,0.59,0.25) if hostile else (Color(1.0,0.91,0.65,0.25) if neutral else Color(0.74,0.9,1.0,0.28)))
	node.material_override = material
	return node

static func drape(at: Vector2, radius: float, base: float, height: Callable) -> PackedVector3Array:
	_prepare()
	if Map.enabled: return Map.drape(at,_points,radius,base) # Same surface as `height`, in C# without 49 script calls.
	var vertices := PackedVector3Array()
	vertices.resize(_points.size())
	for i in _points.size():
		var offset := _points[i]*radius
		vertices[i] = Vector3(offset.x,float(height.call(at+offset))-base+0.35,offset.y)
	return vertices

# Cache by centre: stationary formations do not rebuild their draped mesh.
static func sync(node: MeshInstance3D, at: Vector2, radius: float, base: float, height: Callable) -> void:
	if node.get_meta("at",Vector2.INF) == at and node.get_meta("radius",-1.0) == radius and node.get_meta("base",INF) == base:
		return
	node.set_meta("at",at)
	node.set_meta("radius",radius)
	node.set_meta("base",base)
	_prepare()
	var mesh: ArrayMesh = node.mesh
	var vertices := drape(at,radius,base,height)
	# An in-place update keeps the old bounds, so give them here: tall enough for any slope under a disc.
	mesh.custom_aabb = AABB(Vector3(-radius,-200,-radius),Vector3(radius*2,400,radius*2))
	if mesh.get_surface_count() > 0: # Same topology every time: overwriting positions is half the cost of a new surface.
		mesh.surface_update_vertex_region(0,0,vertices.to_byte_array())
		return
	var arrays := []
	arrays.resize(Mesh.ARRAY_MAX)
	arrays[Mesh.ARRAY_VERTEX] = vertices
	arrays[Mesh.ARRAY_TEX_UV] = _uvs
	arrays[Mesh.ARRAY_INDEX] = _indices
	mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES,arrays,[],{},Mesh.ARRAY_FLAG_USE_DYNAMIC_UPDATE)

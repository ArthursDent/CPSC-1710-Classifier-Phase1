extends RefCounted

# Authored cliff/ridge outcrops across all theatre mountains. Terrain3D remains the ground;
# these replace existing decorative boulders and never supply collision/navigation.
const World = preload("res://shared/world.gd")
const DIR := "res://assets/models/terrain/ridge_outcrops/"
const VARIANTS := 4
static var _cache := {}
static var _material: StandardMaterial3D

static func contains(spot: Vector2) -> bool:
	if World.terrain_at(spot) != "Mountain":
		return false
	# Keep the entire enlarged silhouette away from passable ground, jagged coves and roads,
	# including future mountain roads built by Bulldozers before scenery is rebuilt.
	for offset in [Vector2(5,0),Vector2(-5,0),Vector2(0,5),Vector2(0,-5),
		Vector2(10,0),Vector2(-10,0),Vector2(0,10),Vector2(0,-10),
		Vector2(7,7),Vector2(-7,7),Vector2(7,-7),Vector2(-7,-7)]:
		if World.terrain_at(spot+offset) != "Mountain":
			return false
	return true

static func meshes(variant: int) -> Dictionary:
	if not _cache.has(variant):
		var scene: Node = load(DIR+"ridge_%02d.glb" % (variant+1)).instantiate()
		var found := {}
		if _material == null:
			_material = StandardMaterial3D.new()
			_material.resource_name = "RidgeStone_VertexColour"
			_material.vertex_color_use_as_albedo = true
			# Reuse Terrain3D's resident stone albedo and normal map; zero extra texture assets.
			_material.albedo_texture = load("res://assets/third_party/ambientcg/rock051_alb_ht.png")
			_material.normal_enabled = true
			_material.normal_texture = load("res://assets/third_party/ambientcg/rock051_nrm_rgh.png")
			_material.normal_scale = 1.15
			_material.diffuse_mode = BaseMaterial3D.DIFFUSE_LAMBERT
			_material.specular_mode = BaseMaterial3D.SPECULAR_DISABLED
			_material.roughness = 1.0
		for node: MeshInstance3D in scene.find_children("*","MeshInstance3D",true,false):
			var key := "near" if str(node.name).ends_with("Near") else "far"
			var mesh: Mesh = node.mesh
			mesh.surface_set_material(0,_material)
			found[key] = mesh
		var size: Vector3 = found.near.get_aabb().size
		found["extent"] = maxf(maxf(size.x,size.y),size.z)
		scene.free()
		_cache[variant] = found
	return _cache[variant]

# Aligns an outcrop's long ridge spine along the terrain contour (or apex ridge line) with its steep scarp facing downslope.
static func strike_yaw(at: Vector2, height_at: Callable, jitter := 0.0, axis_offset := 0.0) -> float:
	var step := 8.0
	var h0: float = height_at.call(at)
	var hpx: float = height_at.call(at+Vector2(step,0))
	var hmx: float = height_at.call(at-Vector2(step,0))
	var hpz: float = height_at.call(at+Vector2(0,step))
	var hmz: float = height_at.call(at-Vector2(0,step))
	var dx := hpx-hmx
	var dz := hpz-hmz
	var yaw := atan2(dz,-dx)
	if dx*dx+dz*dz < 0.08:
		# Right on a ridge crest apex: orient along the less-curved spine axis.
		var cxx := hpx+hmx-2.0*h0
		var czz := hpz+hmz-2.0*h0
		yaw = (PI*0.5 if absf(czz) > absf(cxx) else 0.0)
	return yaw+axis_offset+jitter

static func transform(at: Vector2, size: float, yaw: float, extent: float, height_at: Callable) -> Transform3D:
	# Align the buried foot with the slope rather than hovering a horizontal slab
	# across it. Limit tilt so the layered cliff remains upright and readable.
	var step := 6.0
	var dx: float = height_at.call(at+Vector2(step,0))-height_at.call(at-Vector2(step,0))
	var dz: float = height_at.call(at+Vector2(0,step))-height_at.call(at-Vector2(0,step))
	var normal := Vector3(-dx,step*2.0,-dz).normalized()
	var angle := Vector3.UP.angle_to(normal)
	if angle > deg_to_rad(25.0):
		normal = Vector3.UP.slerp(normal,deg_to_rad(25.0)/angle).normalized()
	var basis := (Basis(Quaternion(Vector3.UP,normal))*Basis(Vector3.UP,yaw)).scaled(Vector3.ONE*size/extent)
	return Transform3D(basis,Vector3(at.x,height_at.call(at)-size*0.08,at.y))

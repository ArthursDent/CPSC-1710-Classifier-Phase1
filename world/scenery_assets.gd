extends RefCounted

# Cached Blender LOD pairs. Flora is normalized with one common near reference;
# rock/river/bridge geometry remains in authored metres. Material roles share maps.
const DIR := "res://assets/models/terrain/"
static var _pairs := {}
static var _materials := {}

static func pair(id: String, flora := false) -> Dictionary:
	var key := id+str(flora)
	if _pairs.has(key): return _pairs[key]
	var folder := "scenery_library/"
	if id.begins_with("river_"): folder = "river_kit/"
	elif id.begins_with("bridge_"): folder = "bridge/"
	var scene: Node = load(DIR+folder+id+".glb").instantiate()
	var source := {}
	for node: MeshInstance3D in scene.find_children("*","MeshInstance3D",true,false):
		if str(node.name).ends_with("Near"): source["near"] = node.mesh
		elif str(node.name).ends_with("Far"): source["far"] = node.mesh
	assert(source.has("near") and source.has("far"),"Missing scenery LOD: "+id)
	var bounds: AABB = source.near.get_aabb()
	var divisor := maxf(bounds.size.y,0.01) if flora else 1.0
	var offset := Vector3(0,bounds.position.y,0) if flora else Vector3.ZERO
	var result := {}
	for lod in ["near","far"]:
		var mesh := ArrayMesh.new()
		var original: Mesh = source[lod]
		for surface in original.get_surface_count():
			var arrays := original.surface_get_arrays(surface)
			var vertices: PackedVector3Array = arrays[Mesh.ARRAY_VERTEX]
			for i in vertices.size(): vertices[i] = (vertices[i]-offset)/divisor
			arrays[Mesh.ARRAY_VERTEX] = vertices
			mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES,arrays)
			var material: StandardMaterial3D = original.surface_get_material(surface)
			var role := material.resource_name
			if not _materials.has(role):
				if role.ends_with("Stone"):
					var rock_mat := ShaderMaterial.new()
					rock_mat.resource_name = role
					rock_mat.shader = load("res://world/rock.gdshader")
					rock_mat.set_shader_parameter("albedo_map",load("res://assets/third_party/ambientcg/rock051_alb_ht.png"))
					rock_mat.set_shader_parameter("normal_map",load("res://assets/third_party/ambientcg/rock051_nrm_rgh.png"))
					rock_mat.set_shader_parameter("triplanar_scale",0.22)
					rock_mat.set_shader_parameter("use_triplanar",1.0)
					_materials[role] = rock_mat
				else:
					var shared: StandardMaterial3D = material.duplicate()
					shared.vertex_color_use_as_albedo = true
					if role != "River_Water":
						shared.diffuse_mode = BaseMaterial3D.DIFFUSE_LAMBERT
						shared.specular_mode = BaseMaterial3D.SPECULAR_DISABLED
					shared.roughness = maxf(shared.roughness,0.78) if role != "River_Water" else 0.28
					_materials[role] = shared
			mesh.surface_set_material(surface,_materials[role])
		result[lod] = mesh
	var size: Vector3 = result.near.get_aabb().size
	result["height"] = size.y
	result["extent"] = maxf(maxf(size.x,size.y),size.z)
	result["source"] = id
	scene.free()
	_pairs[key] = result
	return result

const DISTANT_CORE_GAIN := 3.2
const POLYHAVEN_TREE_DIR := "res://assets/third_party/polyhaven_trees/"
const POLYHAVEN_TREES := ["pine_tree_01","fir_tree_01","fir_sapling_medium","tree_small_02"]

static func tree(variant: int) -> Dictionary:
	var id: String = POLYHAVEN_TREES[variant % POLYHAVEN_TREES.size()]
	var key := "ph_tree_" + id
	if _pairs.has(key): return _pairs[key]
	var near: Mesh = load("%s%s/%s_near.res" % [POLYHAVEN_TREE_DIR, id, id])
	var far: Mesh = load("%s%s/%s_far.res" % [POLYHAVEN_TREE_DIR, id, id])
	assert(near != null and far != null, "Missing Poly Haven tree LOD: " + id)
	# Beyond TREE_FULL_RANGE a tree is a few pixels: keep the opaque crown core and trunk, drop the alpha-tested
	# foliage cards (~75% of the far mesh's triangles; most of the strategic-view GPU time, perf 2026-12-17).
	var distant := ArrayMesh.new()
	for s in far.get_surface_count():
		var material := far.surface_get_material(s)
		if material is ShaderMaterial: continue
		if material.resource_name == "PolyHavenCrownCore":
			# The core is the dark crown interior; alone it must carry the cards' green or woods read black.
			material = material.duplicate()
			var c: Color = material.albedo_color
			material.albedo_color = Color(c.r*DISTANT_CORE_GAIN, c.g*DISTANT_CORE_GAIN, c.b*DISTANT_CORE_GAIN)
		distant.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, far.surface_get_arrays(s))
		distant.surface_set_material(distant.get_surface_count()-1, material)
	var size: Vector3 = near.get_aabb().size
	var result := {"near": near, "far": far, "distant": distant, "height": size.y, "extent": maxf(maxf(size.x, size.y), size.z), "source": id}
	_pairs[key] = result
	return result

static func cover(variant: int) -> Dictionary:
	return pair(("grass_%02d" % (variant+1)) if variant < 2 else ("shrub_%02d" % (variant-1)),true)

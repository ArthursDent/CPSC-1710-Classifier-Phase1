extends Node3D

# Rigid vehicle LOD: one atlas surface for the hull and one for the traversing turret.
const DETAIL_DISTANCE := 150.0
const PAINT = preload("res://world/vehicle_batches.gdshader")
static var meshes := {}
var batches := {}

func _init() -> void:
	name = "VehicleBatches"
	process_priority = 110

static func relative(node: Node3D, ancestor: Node3D) -> Transform3D:
	var result := Transform3D.IDENTITY
	while node != ancestor:
		result = node.transform*result
		node = node.get_parent()
	return result

static func prepare(vehicle, loaded: bool) -> Array:
	var key: String = vehicle.batch_variant+str(loaded)
	if meshes.has(key): return meshes[key]
	var layers := []
	for pivot in [vehicle.hull,vehicle.turret]:
		if pivot == null: continue
		var vertices := PackedVector3Array()
		var normals := PackedVector3Array()
		var uvs := PackedVector2Array()
		var markings := PackedVector2Array()
		var indices := PackedInt32Array()
		var atlas: StandardMaterial3D
		for part: MeshInstance3D in pivot.find_children("*","MeshInstance3D",true,false):
			if part == vehicle.muzzle: continue
			if pivot == vehicle.hull and vehicle.turret != null and vehicle.turret.is_ancestor_of(part): continue
			if not loaded and vehicle.cargo_node != null and (part == vehicle.cargo_node or vehicle.cargo_node.is_ancestor_of(part)): continue
			var placement := relative(part,pivot)
			var normal_basis := placement.basis.inverse().transposed()
			var marking := part.name == "TeamMarking"
			for surface in part.mesh.get_surface_count():
				var data := part.mesh.surface_get_arrays(surface)
				var material = part.get_active_material(surface)
				if not marking: atlas = material
				var offset := vertices.size()
				for i in data[Mesh.ARRAY_VERTEX].size():
					vertices.append(placement*data[Mesh.ARRAY_VERTEX][i])
					normals.append((normal_basis*data[Mesh.ARRAY_NORMAL][i]).normalized())
					uvs.append(data[Mesh.ARRAY_TEX_UV][i] if data[Mesh.ARRAY_TEX_UV] != null else Vector2.ZERO)
					markings.append(Vector2(1 if marking else 0,0))
				if data[Mesh.ARRAY_INDEX] != null and not data[Mesh.ARRAY_INDEX].is_empty():
					for index in data[Mesh.ARRAY_INDEX]: indices.append(offset+index)
				else:
					for index in data[Mesh.ARRAY_VERTEX].size(): indices.append(offset+index)
		var arrays := []
		arrays.resize(Mesh.ARRAY_MAX)
		arrays[Mesh.ARRAY_VERTEX] = vertices
		arrays[Mesh.ARRAY_NORMAL] = normals
		arrays[Mesh.ARRAY_TEX_UV] = uvs
		arrays[Mesh.ARRAY_TEX_UV2] = markings
		arrays[Mesh.ARRAY_INDEX] = indices
		var mesh := ArrayMesh.new()
		mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES,arrays)
		var tool := SurfaceTool.new()
		tool.create_from(mesh,0)
		tool.generate_tangents()
		mesh = tool.commit()
		var paint := ShaderMaterial.new()
		paint.shader = PAINT
		paint.set_shader_parameter("atlas",atlas.albedo_texture)
		paint.set_shader_parameter("base_color",atlas.albedo_color)
		paint.set_shader_parameter("roughness",atlas.roughness)
		paint.set_shader_parameter("orm_map",atlas.roughness_texture)
		paint.set_shader_parameter("use_orm",atlas.roughness_texture != null)
		paint.set_shader_parameter("normal_map",atlas.normal_texture)
		paint.set_shader_parameter("use_normal",atlas.normal_enabled)
		paint.set_shader_parameter("normal_scale",atlas.normal_scale)
		mesh.surface_set_material(0,paint)
		layers.append(mesh)
	meshes[key] = layers
	return layers

func _process(_delta: float) -> void:
	var lists := {}
	for vehicle in get_tree().get_nodes_in_group("rigid_vehicles"):
		var camera: Camera3D = vehicle.get_viewport().get_camera_3d()
		var far: bool = camera != null and camera.global_position.distance_to(vehicle.global_position) > DETAIL_DISTANCE
		vehicle.batched = far
		vehicle.get_node("VehicleBody").visible = not far
		if far and vehicle.muzzle != null: vehicle.muzzle.visible = false
		if not far or not vehicle.is_visible_in_tree(): continue
		var loaded: bool = vehicle.cargo_node != null and vehicle.cargo_node.visible
		var key: String = vehicle.batch_variant+str(loaded)
		if not lists.has(key): lists[key] = []
		lists[key].append(vehicle)
	for key in batches:
		for layer in batches[key]: layer.multimesh.visible_instance_count = 0
	for key in lists:
		var vehicles: Array = lists[key]
		if not batches.has(key):
			batches[key] = []
			for mesh in meshes[key]:
				var layer := MultiMeshInstance3D.new()
				layer.multimesh = MultiMesh.new()
				layer.multimesh.transform_format = MultiMesh.TRANSFORM_3D
				layer.multimesh.use_custom_data = true
				layer.multimesh.mesh = mesh
				add_child(layer)
				batches[key].append(layer)
		for i in batches[key].size():
			var multi: MultiMesh = batches[key][i].multimesh
			if multi.instance_count < vehicles.size(): multi.instance_count = nearest_po2(maxi(16,vehicles.size()))
			for j in vehicles.size():
				var vehicle = vehicles[j]
				var pivot: Node3D = vehicle.hull if i == 0 else vehicle.turret
				multi.set_instance_transform(j,pivot.global_transform)
				multi.set_instance_custom_data(j,vehicle.hull.get_node("TeamMarking").material_override.albedo_color)
			multi.visible_instance_count = vehicles.size()

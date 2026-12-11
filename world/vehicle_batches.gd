extends Node3D

# Rigid vehicle LOD: one atlas surface for the hull and one for the traversing turret.
const DETAIL_DISTANCE := 150.0
const LOD1_DISTANCE := 450.0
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

static func _face_forward(node: Node3D) -> void:
	var turn := Transform3D(Basis(Vector3.UP,PI),Vector3.ZERO)
	node.transform = turn*node.transform if node is MeshInstance3D else turn*node.transform*turn.affine_inverse()
	for child in node.get_children():
		if child is Node3D: _face_forward(child)

static func _bake_layers(hull: Node3D, turret: Node3D, cargo: Node3D, muzzle: Node3D, loaded: bool, shared_materials: Array = []) -> Array:
	var layers := []
	var layer_idx := 0
	for pivot in [hull,turret]:
		if pivot == null: continue
		var vertices := PackedVector3Array()
		var normals := PackedVector3Array()
		var uvs := PackedVector2Array()
		var markings := PackedVector2Array()
		var indices := PackedInt32Array()
		var atlas: StandardMaterial3D
		for part: MeshInstance3D in pivot.find_children("*","MeshInstance3D",true,false):
			if part == muzzle: continue
			if pivot == hull and turret != null and turret.is_ancestor_of(part): continue
			if not loaded and cargo != null and (part == cargo or cargo.is_ancestor_of(part)): continue
			var placement := relative(part,pivot)
			var normal_basis := placement.basis.inverse().transposed()
			var marking := part.name == "TeamMarking"
			for surface in part.mesh.get_surface_count():
				var data := part.mesh.surface_get_arrays(surface)
				var material = part.get_active_material(surface)
				if not marking and material is StandardMaterial3D: atlas = material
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
		var paint: Material
		if layer_idx < shared_materials.size() and shared_materials[layer_idx] != null:
			paint = shared_materials[layer_idx]
		else:
			var sm := ShaderMaterial.new()
			sm.shader = PAINT
			sm.set_shader_parameter("atlas",atlas.albedo_texture)
			sm.set_shader_parameter("base_color",atlas.albedo_color)
			sm.set_shader_parameter("roughness",atlas.roughness)
			sm.set_shader_parameter("orm_map",atlas.roughness_texture)
			sm.set_shader_parameter("use_orm",atlas.roughness_texture != null)
			sm.set_shader_parameter("normal_map",atlas.normal_texture)
			sm.set_shader_parameter("use_normal",atlas.normal_enabled)
			sm.set_shader_parameter("normal_scale",atlas.normal_scale)
			paint = sm
		mesh.surface_set_material(0,paint)
		layers.append(mesh)
		layer_idx += 1
	return layers

static func prepare(vehicle, loaded: bool) -> Array:
	var key: String = vehicle.batch_variant+str(loaded)
	if meshes.has(key): return meshes[key]
	var layers := _bake_layers(vehicle.hull,vehicle.turret,vehicle.cargo_node,vehicle.muzzle,loaded)
	meshes[key] = layers
	var lod1_path := "res://assets/models/vehicles/%s_lod1.glb" % vehicle.batch_variant
	if ResourceLoader.exists(lod1_path):
		var lod1_scene: PackedScene = load(lod1_path)
		if lod1_scene != null:
			var lod1_body: Node3D = lod1_scene.instantiate()
			var body_node: Node3D = vehicle.get_node_or_null("VehicleBody")
			if body_node != null and absf(body_node.rotation.y) > 0.1:
				lod1_body.rotation.y = body_node.rotation.y
			else:
				_face_forward(lod1_body)
			var lod1_hull: Node3D = lod1_body.find_child(vehicle.hull.name,true,false)
			var lod1_turret: Node3D = lod1_body.find_child(vehicle.turret.name,true,false) if vehicle.turret != null else null
			var lod1_cargo: Node3D = lod1_body.find_child(vehicle.cargo_node.name,true,false) if vehicle.cargo_node != null else null
			if lod1_hull != null:
				var mark: Node3D = vehicle.hull.get_node_or_null("TeamMarking")
				if mark != null: lod1_hull.add_child(mark.duplicate())
				var mats := []
				for m: Mesh in layers: mats.append(m.surface_get_material(0))
				meshes[key+"_lod1"] = _bake_layers(lod1_hull,lod1_turret,lod1_cargo,null,loaded,mats)
			lod1_body.free()
	return layers

func _process(_delta: float) -> void:
	var lists := {}
	for vehicle in get_tree().get_nodes_in_group("rigid_vehicles"):
		var camera: Camera3D = vehicle.get_viewport().get_camera_3d()
		var dist: float = camera.global_position.distance_to(vehicle.global_position) if camera != null else 0.0
		var far: bool = camera != null and dist > DETAIL_DISTANCE
		vehicle.batched = far
		vehicle.get_node("VehicleBody").visible = not far
		if far and vehicle.muzzle != null: vehicle.muzzle.visible = false
		if not far or not vehicle.is_visible_in_tree(): continue
		var loaded: bool = vehicle.cargo_node != null and vehicle.cargo_node.visible
		var base_key: String = vehicle.batch_variant+str(loaded)
		var key: String = base_key+"_lod1" if (dist > LOD1_DISTANCE and meshes.has(base_key+"_lod1")) else base_key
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
				var mark: MeshInstance3D = vehicle.hull.get_node_or_null("TeamMarking")
				multi.set_instance_custom_data(j,mark.material_override.albedo_color if mark != null else Color.WHITE)
			multi.visible_instance_count = vehicles.size()

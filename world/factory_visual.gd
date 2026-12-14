extends RefCounted

# Render-only building imports. Production still owns footprint,
# selection, construction progress, health and queues.
const KINDS := ["research_facility","barracks","vehicle_factory","helo_factory","air_factory","antiair_battery","artillery_factory","uav_factory","training_complex","gold_mine","iron_mine","rare_earth_mine","steel_mill","chip_factory","oil_well","refinery","munitions_foundry","basic_munitions_facility","ammo_cache","logistics_center","embassy","construction_center","rail_station","airstrip"]
# Buildings whose GLB includes a baked concrete foundation skirt below Z=0 (saves 1 draw call per building on normal pads).
const SKIRTED_KINDS := ["research_facility","barracks","vehicle_factory","helo_factory","air_factory","artillery_factory","uav_factory","gold_mine","iron_mine","rare_earth_mine","steel_mill","chip_factory","refinery","munitions_foundry","basic_munitions_facility","ammo_cache","logistics_center","embassy","construction_center"]
static var scenes := {}
static var foundation_paint: StandardMaterial3D

static func supports(kind: String) -> bool:
	return kind in KINDS

static func create(parent: Node3D, footprint: Vector3, ground_offset: float, kind := "vehicle_factory") -> Node3D:
	var root := Node3D.new()
	root.name = "FactoryVisual"
	parent.add_child(root)
	if not scenes.has(kind):
		var path := "res://assets/models/rail/rail_station.glb" if kind == "rail_station" else "res://assets/models/buildings/"+kind+".glb"
		scenes[kind] = load(path)
	var shell: Node3D = scenes[kind].instantiate()
	shell.name = "BuildingShell"
	root.add_child(shell)
	if kind == "research_facility":
		for player: AnimationPlayer in shell.find_children("*","AnimationPlayer",true,false):
			if player.has_animation("Animation"): player.play("Animation")
	# Authored in metres about the ground origin; preserve roof equipment and aprons outside the footprint.
	# Rail Station keeps 0 rotation so its X -10..24, Z -32..32 yard aligns with its track centreline along local Z.
	shell.rotation.y = 0.0 if kind == "rail_station" else PI # Blender +Y front becomes the production bay's +Z.
	shell.position.y = ground_offset+0.15
	root.set_meta("building_kind",kind)
	root.set_meta("track_y_local",shell.position.y)
	var skirt_limit := 1.8 if kind == "ammo_cache" else 3.2
	if kind not in SKIRTED_KINDS or ground_offset > skirt_limit:
		var pad := MeshInstance3D.new()
		pad.name = "LevelFoundation"
		var box := BoxMesh.new()
		box.size = Vector3(footprint.x,maxf(0.4,ground_offset+0.15),footprint.z)
		pad.mesh = box
		pad.position = Vector3(7.0 if kind == "rail_station" else 0.0,ground_offset+0.15-box.size.y*0.5,0.0)
		if foundation_paint == null:
			foundation_paint = StandardMaterial3D.new()
			foundation_paint.albedo_color = Color("#686963")
			foundation_paint.roughness = 0.95
		pad.material_override = foundation_paint
		root.add_child(pad)
	return root

static func _bounds(node: Node3D, inherited: Transform3D) -> AABB:
	var local := inherited*node.transform
	var result := AABB()
	if node is MeshInstance3D:
		result = local*(node as MeshInstance3D).get_aabb()
	for child in node.get_children():
		if child is Node3D:
			var next := _bounds(child,local)
			if next.size != Vector3.ZERO:
				result = next if result.size == Vector3.ZERO else result.merge(next)
	return result

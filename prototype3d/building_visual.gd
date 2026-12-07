extends Node3D

# Render-only adapter for unmodified Kenney City Kit Suburban (CC0) houses.
# Buildings are scenery: no collision, cover, passability or picking change.
const SCALE := 6.5 # Kenney kit units -> metres; ~8m frontage beside 1.8m figures.
const SINK := 0.25 # Foundation extends below the lowest ground sample.
const ROOFS = preload("res://assets/third_party/kenney_city_suburban/Textures/variation-b.png")
const MODELS := {
	"c": preload("res://assets/third_party/kenney_city_suburban/building-type-c.glb"),
	"e": preload("res://assets/third_party/kenney_city_suburban/building-type-e.glb"),
	"i": preload("res://assets/third_party/kenney_city_suburban/building-type-i.glb"),
}

var body: Node3D
var source_bounds := AABB()
var footprint: Array[Vector2] = []
var foundation: MeshInstance3D
var floor_height := 0.0
var foundation_bottom := 0.0

func setup(kind: String, at: Vector2, yaw: float, height_at: Callable) -> void:
	name = "Building_" + kind
	body = MODELS[kind].instantiate()
	body.scale = Vector3.ONE*SCALE
	add_child(body)
	var first := true
	for mesh: MeshInstance3D in body.find_children("*","MeshInstance3D",true,false):
		var bounds: AABB = _local(mesh)*mesh.get_aabb()
		source_bounds = bounds if first else source_bounds.merge(bounds)
		first = false
		var original := mesh.get_active_material(0) as StandardMaterial3D
		var tinted := original.duplicate() as StandardMaterial3D
		tinted.albedo_texture = ROOFS
		mesh.material_override = tinted
	rotation.y = yaw
	var half := Vector2(source_bounds.size.x,source_bounds.size.z)*SCALE*0.5
	var center := Vector2(source_bounds.get_center().x,source_bounds.get_center().z)*SCALE
	for corner: Vector2 in [Vector2(-1,-1),Vector2(1,-1),Vector2(1,1),Vector2(-1,1)]:
		footprint.append(at + (center + corner*half).rotated(-yaw))
	position = Vector3(at.x,0,at.y)
	foundation = MeshInstance3D.new()
	foundation.name = "Foundation"
	var block := BoxMesh.new()
	block.size = Vector3(half.x*2+0.3,1.0,half.y*2+0.3)
	foundation.mesh = block
	foundation.position = Vector3(center.x,0,center.y)
	var stone := StandardMaterial3D.new()
	stone.albedo_color = Color("#8b867a")
	stone.roughness = 1.0
	foundation.material_override = stone
	add_child(foundation)
	seat(height_at)

# Level floor at the highest ground under the house; a stone foundation reaches down to the lowest, as on a
# sloping village plot. Called again when road, trench or bunker pads regrade the ground.
func seat(height_at: Callable) -> void:
	floor_height = -INF
	foundation_bottom = INF
	for i in 5:
		for j in 5:
			var h: float = height_at.call(footprint[0].lerp(footprint[1],i/4.0).lerp(footprint[3].lerp(footprint[2],i/4.0),j/4.0))
			floor_height = maxf(floor_height,h)
			foundation_bottom = minf(foundation_bottom,h-SINK)
	position.y = floor_height
	var depth := floor_height-foundation_bottom
	(foundation.mesh as BoxMesh).size.y = depth
	foundation.position.y = -depth*0.5

func _local(mesh: MeshInstance3D) -> Transform3D:
	# Mesh transform relative to the unscaled source root, before setup scaling.
	var result := mesh.transform
	var node := mesh.get_parent()
	while node != body:
		result = (node as Node3D).transform*result
		node = node.get_parent()
	return result

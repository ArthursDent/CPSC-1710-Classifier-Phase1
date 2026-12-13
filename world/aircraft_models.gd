extends RefCounted

# Manned-aircraft models. Imported art keeps the same AircraftVisual interface and metre scale.
const Visual = preload("res://world/aircraft_visual.gd")

const VARIANTS := ["chinook","apache","f18","c130"]
const SCENES := {
	"chinook": preload("res://assets/models/aircraft/chinook.glb"),
	"apache": preload("res://assets/models/aircraft/apache.glb"),
	"f18": preload("res://assets/models/aircraft/f18.glb"),
	"c130": preload("res://assets/models/aircraft/c130.glb"),
	"little_bird": preload("res://assets/models/aircraft/little_bird.glb"),
}
const UPGRADES := {
	"f18_payload": preload("res://assets/models/aircraft/f18_payload.glb"),
	"f18_ecm_pod": preload("res://assets/models/aircraft/f18_ecm_pod.glb"),
	"heli_ew_pod": preload("res://assets/models/aircraft/heli_ew_pod.glb"),
}
const EW_MOUNTS := {
	"apache": Vector3(0.0, 0.95, 0.3),
	"chinook": Vector3(0.0, 0.85, 0.0),
	"little_bird": Vector3(0.0, 0.72, -0.15),
}
static var team_paints := {}

static func build(variant: String, hostile := false) -> Node3D:
	var v: Visual = Visual.new()
	var key := variant if SCENES.has(variant) else "f18"
	v.variant_key = key
	v.hostile = hostile
	var body: Node3D = SCENES[key].instantiate()
	body.name = "Airframe"
	body.rotation.y = PI # Exports face +Z; world movement and aiming face -Z.
	v.add_child(body)
	v.set_rotor_animation(body.find_child("AnimationPlayer",true,false))
	# Shared team markings preserve the atlas and its glass/roughness. No per-unit materials.
	if not team_paints.has(hostile):
		var paint := StandardMaterial3D.new()
		paint.albedo_color = Color("#f07869") if hostile else Color("#76d6db")
		paint.roughness = 0.9
		team_paints[hostile] = paint
	var marking := MeshInstance3D.new()
	marking.name = "TeamMarking"
	var shape := BoxMesh.new()
	shape.size = Vector3(0.65,0.04,1.4)
	marking.mesh = shape
	marking.material_override = team_paints[hostile]
	marking.position = {"apache":Vector3(1.7,1.78,0.2),"chinook":Vector3(0,3.94,0),"f18":Vector3(2.3,1.65,1.0),"c130":Vector3(0,5.36,-2.0),"little_bird":Vector3(0,2.26,0.25)}[key]
	v.add_child(marking)
	return v

static func upgrade_scene(key: String) -> PackedScene:
	return UPGRADES.get(key)

static func ew_mount(variant: String) -> Vector3:
	return EW_MOUNTS.get(variant, Vector3.ZERO)

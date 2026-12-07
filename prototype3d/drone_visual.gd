extends Node3D

const AIRFRAMES := {
	"small_isr":preload("res://assets/models/drones/small_isr.glb"),
	"small_attack":preload("res://assets/models/drones/small_attack.glb"),
	"medium_isr":preload("res://assets/models/drones/medium_isr.glb"),
	"medium_attack":preload("res://assets/models/drones/medium_attack.glb"),
	"large_isr":preload("res://assets/models/drones/large_isr.glb"),
	"large_attack":preload("res://assets/models/drones/large_attack.glb"),
	"small_jammer":preload("res://assets/models/drones/jammer_drone.glb"),
}
# Silhouette spans before the world's common 1.65 visual scale; no simulation sizing.
const DISPLAY_SPANS := {"small":3.0,"medium":6.0,"large":14.0}
var role := "scout"
var size_class := "small"
var model_key := ""
var body: Node3D
var player: AnimationPlayer
var label := Label3D.new()
var addons := [] # Research add-on GLB names, set before the node enters the tree.
var mounts := {} # add-on name -> AnimationPlayer of a mount that releases its payload
var released := {}
var line: MeshInstance3D # Trailing optical fiber.

func _ready() -> void:
	if not DISPLAY_SPANS.has(size_class): size_class = "small"
	model_key = "small_jammer" if role == "jammer" else size_class+("_attack" if role in ["fpv","attack"] else "_isr")
	body = AIRFRAMES[model_key].instantiate()
	body.rotation.y = PI
	add_child(body)
	var bounds := _bounds(body,Transform3D.IDENTITY)
	var span: float = DISPLAY_SPANS[size_class]
	body.scale = Vector3.ONE*span/maxf(bounds.size.x,bounds.size.z)
	for part_name: String in addons: # Authored in the airframe's frame: identity children.
		var part: Node3D = load("res://assets/models/drones/%s.glb" % part_name).instantiate()
		body.add_child(part)
		var release_player: AnimationPlayer = part.find_child("AnimationPlayer",true,false)
		if release_player != null:
			release_player.callback_mode_process = AnimationMixer.ANIMATION_CALLBACK_MODE_PROCESS_MANUAL
			mounts[part_name] = release_player
	player = body.find_child("AnimationPlayer",true,false)
	player.callback_mode_process = AnimationMixer.ANIMATION_CALLBACK_MODE_PROCESS_MANUAL
	player.get_animation("Animation").loop_mode = Animation.LOOP_LINEAR
	player.play("Animation")
	player.advance(0.0)
	var ring := MeshInstance3D.new()
	var torus := TorusMesh.new()
	torus.inner_radius = span*0.55
	torus.outer_radius = torus.inner_radius+0.09
	torus.rings = 20
	torus.ring_segments = 6
	ring.mesh = torus
	var paint := StandardMaterial3D.new()
	paint.albedo_color = Color("#ffc478") if role in ["fpv","attack"] else Color("#76e1e9")
	paint.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	ring.material_override = paint
	add_child(ring)
	label.font_size = 32
	label.pixel_size = 0.018
	label.billboard = BaseMaterial3D.BILLBOARD_ENABLED
	label.modulate = paint.albedo_color
	label.position.y = bounds.end.y*body.scale.y+1.5+span*0.22
	add_child(label)
	animate(0.0,true)

func animate(delta: float, linked: bool) -> void:
	player.advance(maxf(delta,0))
	for part_name: String in released:
		mounts[part_name].advance(maxf(delta,0))
		if not mounts[part_name].is_playing(): mounts[part_name].get_parent().hide()
	var kind := " ATTACK" if role in ["fpv","attack"] else (" JAMMER" if role == "jammer" else " ISR")
	label.text = size_class.to_upper()+kind+("" if linked else " · LINK LOST")

# Plays a mount's one-shot release, once. `prefix` is "jammer_mount" or "marsupial_mount".
func release(prefix: String) -> void:
	for part_name: String in mounts:
		if part_name.begins_with(prefix) and not released.has(part_name):
			released[part_name] = true
			mounts[part_name].play("Animation")

# A thin line from the operator's launch point to the drone.
func trail(from: Vector3) -> void:
	if line == null:
		line = MeshInstance3D.new()
		line.mesh = BoxMesh.new()
		line.mesh.size = Vector3(0.06,0.06,1.0)
		var paint := StandardMaterial3D.new()
		paint.albedo_color = Color("#e8e4d8")
		paint.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
		line.material_override = paint
		line.top_level = true
		add_child(line)
	var span := global_position-from
	var length := span.length()
	line.visible = length > 0.5
	if not line.visible: return
	line.global_transform = Transform3D(Basis.looking_at(span/length,Vector3.RIGHT if absf(span.y) > 0.99*length else Vector3.UP).scaled_local(Vector3(1,1,length)),from+span*0.5)

static func _bounds(node: Node3D, inherited: Transform3D) -> AABB:
	var local := inherited*node.transform
	var result := local*(node as MeshInstance3D).get_aabb() if node is MeshInstance3D else AABB()
	for child in node.get_children():
		if child is Node3D:
			var next := _bounds(child,local)
			if next.size != Vector3.ZERO:
				result = next if result.size == Vector3.ZERO else result.merge(next)
	return result

extends MultiMeshInstance3D
# Floating health bars over every drawn unit (playtest 2026-12-14). One MultiMesh, so all bars are one draw call;
# each frame uploads one buffer of positions and health fractions (the shader sizes them in pixels).
const FLOATS := 16 # 3x4 transform + 4 custom floats per instance.

func _init() -> void:
	name = "HealthBars"
	multimesh = MultiMesh.new()
	multimesh.transform_format = MultiMesh.TRANSFORM_3D
	multimesh.use_custom_data = true
	multimesh.mesh = QuadMesh.new()
	multimesh.custom_aabb = AABB(Vector3(-1e6,-1e4,-1e6),Vector3(2e6,2e4,2e6)) # Never culled; no per-frame AABB rebuild.
	var material := ShaderMaterial.new()
	material.shader = preload("res://world/health_bar.gdshader")
	material_override = material
	cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF

# points[i] is where bar i floats from; health[i] its remaining share (0-1).
func sync(points: PackedVector3Array, health: PackedFloat32Array) -> void:
	var count := points.size()
	if multimesh.instance_count < count or multimesh.instance_count > count*2+64:
		multimesh.instance_count = count+32 # Grow with headroom; shrink only when far too big.
	var buffer := PackedFloat32Array()
	buffer.resize(multimesh.instance_count*FLOATS)
	for i in count:
		var o := i*FLOATS
		buffer[o] = 1.0
		buffer[o+3] = points[i].x
		buffer[o+5] = 1.0
		buffer[o+7] = points[i].y
		buffer[o+10] = 1.0
		buffer[o+11] = points[i].z
		buffer[o+12] = health[i]
	multimesh.buffer = buffer
	multimesh.visible_instance_count = count

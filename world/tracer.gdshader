shader_type spatial;
// One camera-facing streak per MultiMesh instance. The instance basis Y is the streak (tail to head,
// world metres), COLOR its tint, INSTANCE_CUSTOM.x its size.
render_mode unshaded, blend_add, depth_draw_never, cull_disabled, fog_disabled, skip_vertex_transform;

const float WIDTH_M = 0.3;
const float MIN_WIDTH_PX = 2.2; // Keeps streaks readable from high up.
const float MIN_LENGTH_PX = 24.0;

varying float along;
varying float across;

void vertex() {
	vec3 centre = MODEL_MATRIX[3].xyz;
	vec3 streak = MODEL_MATRIX[1].xyz;
	float size = INSTANCE_CUSTOM.x;
	vec3 direction = normalize(streak);
	vec3 head = centre + streak * 0.5;
	float metres_per_pixel = 2.0 * distance(CAMERA_POSITION_WORLD, centre) / (abs(PROJECTION_MATRIX[1][1]) * VIEWPORT_SIZE.y);
	float len = max(length(streak), MIN_LENGTH_PX * size * metres_per_pixel);
	float width = max(WIDTH_M, MIN_WIDTH_PX * metres_per_pixel) * size;
	along = VERTEX.y + 0.5; // 0 at the tail, 1 at the head.
	across = VERTEX.x * 2.0;
	vec3 at = head - direction * len * (1.0 - along);
	vec3 side = cross(direction, CAMERA_POSITION_WORLD - at);
	side = length(side) > 0.001 ? normalize(side) : vec3(1.0, 0.0, 0.0);
	at += side * VERTEX.x * width;
	VERTEX = (VIEW_MATRIX * vec4(at, 1.0)).xyz;
}

void fragment() {
	// Needle: thin at the tail, full near the head, rounded off at the very tip.
	float taper = mix(0.25, 1.0, along) * (1.0 - smoothstep(0.9, 1.0, along) * 0.6);
	float u = abs(across) / taper;
	float core = 1.0 - smoothstep(0.08, 0.28, u);
	float halo = 1.0 - smoothstep(0.3, 1.0, u);
	vec3 tint = pow(COLOR.rgb, vec3(2.2));
	// A burning tracer element, not a beam: a little over 1 so only the core catches a touch of bloom.
	ALBEDO = mix(tint * halo, vec3(1.6, 1.35, 1.0), core);
	ALPHA = COLOR.a * smoothstep(0.0, 0.6, along);
}

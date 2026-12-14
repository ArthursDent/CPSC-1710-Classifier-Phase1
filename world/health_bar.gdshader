// Floating unit health bar: a fixed-pixel billboard drawn over everything. INSTANCE_CUSTOM.r is the health
// fraction; the filled part shades green to red, the missing part stays dark red.
shader_type spatial;
render_mode unshaded, depth_test_disabled, cull_disabled, shadows_disabled, skip_vertex_transform;

uniform vec2 size_px = vec2(30.0, 5.0);
uniform float lift_px = 26.0;
varying float health;

void vertex() {
	health = INSTANCE_CUSTOM.r;
	vec4 clip = PROJECTION_MATRIX * (MODELVIEW_MATRIX * vec4(0.0, 0.0, 0.0, 1.0));
	vec2 px = vec2(UV.x - 0.5, 0.5 - UV.y) * size_px + vec2(0.0, lift_px);
	// The render target can flip projection Y. Keep the lift pointed toward camera up.
	px.y *= sign(PROJECTION_MATRIX[1][1]);
	clip.xy += px * 2.0 / VIEWPORT_SIZE * clip.w;
	POSITION = clip;
}

void fragment() {
	vec2 px = UV * size_px;
	bool edge = px.x < 1.0 || px.y < 1.0 || px.x > size_px.x - 1.0 || px.y > size_px.y - 1.0;
	vec3 fill = health > 0.5 ? mix(vec3(0.95, 0.8, 0.15), vec3(0.25, 0.85, 0.3), health * 2.0 - 1.0)
		: mix(vec3(0.9, 0.2, 0.15), vec3(0.95, 0.8, 0.15), health * 2.0);
	ALBEDO = edge ? vec3(0.02) : (UV.x <= health ? fill : vec3(0.3, 0.04, 0.04));
	ALPHA = 0.92;
}

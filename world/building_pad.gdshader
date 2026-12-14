shader_type spatial;
render_mode cull_disabled;

uniform sampler2D earth : source_color, filter_linear_mipmap_anisotropic, repeat_enable;
varying vec2 ground_position;

void vertex() {
	ground_position = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xz;
}

void fragment() {
	vec4 soil = texture(earth, ground_position / 4.5);
	vec2 edge = min(UV, 1.0 - UV) * UV2;
	float distance_to_edge = min(edge.x, edge.y);
	float wear = texture(earth, ground_position / 13.0).a;
	ALPHA = smoothstep(0.0, 3.5, distance_to_edge - 2.3 * wear);
	ALBEDO = soil.rgb * mix(0.67, 0.95, wear) * vec3(0.85, 0.76, 0.63);
	ROUGHNESS = 1.0;
}

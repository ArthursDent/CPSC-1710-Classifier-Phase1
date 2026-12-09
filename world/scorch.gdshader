shader_type spatial;
render_mode unshaded, depth_draw_never, cull_disabled;

// A burnt patch with a ragged edge; gl_compatibility has no Decal nodes, so this is a quad laid on the ground.
// COLOR.r seeds the shape.
float noise(vec2 p) {
	vec2 i = floor(p);
	vec2 f = fract(p);
	f = f * f * (3.0 - 2.0 * f);
	vec4 h = fract(sin(vec4(dot(i, vec2(127.1, 311.7)), dot(i + vec2(1, 0), vec2(127.1, 311.7)),
		dot(i + vec2(0, 1), vec2(127.1, 311.7)), dot(i + vec2(1, 1), vec2(127.1, 311.7)))) * 43758.5453);
	return mix(mix(h.x, h.y, f.x), mix(h.z, h.w, f.x), f.y);
}

void fragment() {
	vec2 p = UV * 2.0 - 1.0;
	float ragged = length(p) + (noise(p * 4.0 + COLOR.r * 50.0) - 0.5) * 0.55;
	ALBEDO = mix(vec3(0.07, 0.055, 0.04), vec3(0.27, 0.20, 0.12), smoothstep(0.15, 0.75, ragged));
	ALPHA = 0.65 * (1.0 - smoothstep(0.55, 0.95, ragged));
}

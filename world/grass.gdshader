shader_type spatial;
render_mode cull_disabled, specular_disabled, diffuse_lambert;

// Photo grass sprigs (ambientCG Foliage007, CC0) on crossed cards, static (no wind). Vertex colour red is
// height up the card: it darkens the roots. Each tuft gets its own tint from its world position.
uniform sampler2D sprigs : source_color, filter_linear_mipmap, repeat_disable;
uniform float alpha_boost = 2.5; // Keeps thin blades solid in the distant mip levels (no shimmer).
uniform vec3 fresh_tint : source_color = vec3(1.1, 1.25, 0.7);
uniform vec3 dry_tint : source_color = vec3(1.35, 1.2, 0.7);

varying float variation;

void vertex() {
	vec3 origin = MODEL_MATRIX[3].xyz;
	variation = fract(sin(dot(origin.xz, vec2(12.9898, 78.233))) * 43758.5453);
	NORMAL = vec3(0.0, 1.0, 0.0); // Lit like the ground: no dark backs on double-sided cards.
}

void fragment() {
	vec4 tex = texture(sprigs, UV);
	ALPHA = clamp(tex.a * alpha_boost, 0.0, 1.0);
	ALPHA_SCISSOR_THRESHOLD = 0.4;
	vec3 tint = mix(fresh_tint, dry_tint, max(COLOR.g, smoothstep(0.55, 1.0, variation)));
	tint *= mix(vec3(1.0), vec3(0.73, 1.02, 1.3), COLOR.b);
	ALBEDO = tex.rgb * tint * mix(0.72, 1.0, COLOR.r);
	ROUGHNESS = 1.0;
}

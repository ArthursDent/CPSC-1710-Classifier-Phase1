shader_type spatial;
render_mode cull_disabled, specular_disabled, diffuse_lambert;

// Tree foliage cards (ambientCG CC0 atlases). Vertex colour green = crown AO/height shading
// (darker low/interior, brighter sunlit top). Preserves baked spherical crown normals so trees
// shade as 3D volumes instead of flat confetti.
uniform sampler2D atlas : source_color, filter_linear_mipmap, repeat_disable;
uniform vec3 tint : source_color = vec3(0.24, 0.44, 0.18);
uniform vec3 dry_tint : source_color = vec3(0.38, 0.50, 0.20);
uniform float grey = 0.55;
uniform float cutoff = 0.24;
uniform float alpha_boost = 2.6; // Keeps thin needles/leaves full in distant mip levels.

varying float variation;
varying float value_var;

void vertex() {
	vec3 origin = MODEL_MATRIX[3].xyz;
	variation = fract(sin(dot(origin.xz, vec2(12.9898, 78.233))) * 43758.5453);
	value_var = fract(sin(dot(origin.xz, vec2(39.346, 11.135))) * 24634.6345);
	// Blend outward crown normal gently toward up so backs of double-sided cards don't go pitch black.
	NORMAL = normalize(mix(NORMAL, vec3(0.0, 1.0, 0.0), 0.25));
}

void fragment() {
	vec4 tex = texture(atlas, UV);
	ALPHA = clamp(tex.a * alpha_boost, 0.0, 1.0);
	ALPHA_SCISSOR_THRESHOLD = cutoff;
	float luma = dot(tex.rgb, vec3(0.299, 0.587, 0.114));
	vec3 base = mix(tex.rgb, vec3(luma), grey);
	vec3 colour = mix(tint, dry_tint, smoothstep(0.25, 0.88, variation));
	float tree_shade = mix(0.84, 1.12, value_var);
	float crown_ao = mix(0.42, 1.12, clamp(COLOR.g, 0.0, 1.0));
	ALBEDO = base * colour * 1.88 * crown_ao * tree_shade;
	ROUGHNESS = 0.95;
}

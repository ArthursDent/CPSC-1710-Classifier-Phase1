shader_type spatial;

// World-space grounded rock shader for boulders, cliffs, and ridge outcrops.
// Combines triplanar stone grain + normal detail with weathered palette tinting,
// top-facing moss/soil accumulation, base-skirt earth darkening, and per-instance variation.
uniform sampler2D albedo_map : source_color, filter_linear_mipmap, repeat_enable;
uniform sampler2D normal_map : hint_normal, filter_linear_mipmap, repeat_enable;
uniform sampler2D arm_map : hint_default_white, filter_linear_mipmap, repeat_enable;
uniform float grey = 0.45;
uniform vec3 tint : source_color = vec3(0.46, 0.44, 0.40);
uniform vec3 moss_tint : source_color = vec3(0.32, 0.40, 0.23);
uniform vec3 base_earth : source_color = vec3(0.28, 0.25, 0.20);
uniform float triplanar_scale = 0.22;
uniform float use_triplanar = 1.0;

varying vec3 v_world_pos;
varying vec3 v_world_nrm;
varying float v_local_y;
varying float v_inst_var;

float hash21(vec2 p) {
	vec2 i = floor(p);
	vec2 f = fract(p);
	f = f * f * (3.0 - 2.0 * f);
	vec4 h = fract(sin(vec4(dot(i, vec2(127.1, 311.7)), dot(i + vec2(1.0, 0.0), vec2(127.1, 311.7)),
		dot(i + vec2(0.0, 1.0), vec2(127.1, 311.7)), dot(i + vec2(1.0, 1.0), vec2(127.1, 311.7)))) * 43758.5453);
	return mix(mix(h.x, h.y, f.x), mix(h.z, h.w, f.x), f.y);
}

vec4 triplanar_tex(sampler2D map, vec3 p, vec3 n) {
	vec3 w = pow(abs(n), vec3(4.0));
	w /= max(w.x + w.y + w.z, 0.0001);
	return texture(map, p.zy) * w.x + texture(map, p.xz) * w.y + texture(map, p.xy) * w.z;
}

void vertex() {
	v_world_pos = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
	v_world_nrm = normalize((MODEL_MATRIX * vec4(NORMAL, 0.0)).xyz);
	v_local_y = VERTEX.y;
	vec3 origin = MODEL_MATRIX[3].xyz;
	v_inst_var = fract(sin(dot(origin.xz, vec2(27.13, 91.71))) * 43758.5453);
}

void fragment() {
	vec3 wn = normalize(v_world_nrm);
	vec4 uv_alb = texture(albedo_map, UV);
	vec4 tri_alb = triplanar_tex(albedo_map, v_world_pos * triplanar_scale, wn);
	vec3 c = mix(uv_alb.rgb, tri_alb.rgb, use_triplanar);
	float ht = mix(uv_alb.a, tri_alb.a, use_triplanar);

	float luma = dot(c, vec3(0.299, 0.587, 0.114));
	vec3 stone = mix(c, vec3(luma), grey) * tint;
	// Preserve authored vertex-color crevice shading while preventing pale washout.
	stone *= mix(vec3(0.75), COLOR.rgb, 0.55);
	// Subtle per-rock mineral tone & strata variation so clusters read naturally.
	float strata = 0.90 + 0.12 * sin(v_world_pos.y * 1.4 + v_world_pos.x * 0.08 - v_world_pos.z * 0.06);
	stone *= mix(0.84, 1.12, v_inst_var) * strata;
	// Crevice darkening from packed height/AO.
	stone *= mix(0.74, 1.06, ht);

	// Top-facing moss/soil dust blends rock crowns into the surrounding hillside palette.
	float n_patch = hash21(v_world_pos.xz * 0.18) * 0.65 + hash21(v_world_pos.xz * 0.55) * 0.35;
	float top_mask = smoothstep(0.56, 0.88, wn.y) * smoothstep(0.25, 0.72, n_patch + ht * 0.25);
	stone = mix(stone, moss_tint * mix(0.82, 1.15, n_patch), top_mask * 0.62);

	// Ground-contact earth skirt at the base of the rock so it sits *in* the slope, not on top.
	float skirt = 1.0 - smoothstep(-0.08, 0.32, v_local_y);
	stone = mix(stone, base_earth * (0.85 + 0.3 * ht), skirt * 0.55);

	vec4 uv_nrm = texture(normal_map, UV);
	vec4 tri_nrm = triplanar_tex(normal_map, v_world_pos * triplanar_scale, wn);
	vec4 nr = mix(uv_nrm, tri_nrm, use_triplanar);
	ALBEDO = stone;
	NORMAL_MAP = nr.rgb;
	NORMAL_MAP_DEPTH = 1.25;
	vec3 arm = texture(arm_map, UV).rgb;
	AO = mix(arm.r, mix(0.65, 1.0, ht), use_triplanar);
	AO_LIGHT_AFFECT = 0.65;
	ROUGHNESS = clamp(mix(arm.g, nr.a, use_triplanar), 0.72, 0.96);
	METALLIC = 0.0;
}

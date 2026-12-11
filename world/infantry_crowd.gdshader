shader_type spatial;

// Two-bone linear blend skinning: UV = (bone0, weight0), UV2 = (bone1, roughness).
// The pose texture holds three rows of a 3x4 matrix per bone, one texture row per frame
// (INSTANCE_CUSTOM: from row, to row, blend weight). CUSTOM0 = part colour + camo flag; COLOR = team coat.
uniform sampler2D poses : filter_nearest;

varying vec3 rest;
varying vec4 paint;
varying vec3 team;
varying float part_rough;

mat4 fetch_bone(int bone_idx, int from_row, int to_row, float w) {
	int texel = bone_idx * 3;
	return transpose(mat4(
		mix(texelFetch(poses, ivec2(texel, from_row), 0), texelFetch(poses, ivec2(texel, to_row), 0), w),
		mix(texelFetch(poses, ivec2(texel + 1, from_row), 0), texelFetch(poses, ivec2(texel + 1, to_row), 0), w),
		mix(texelFetch(poses, ivec2(texel + 2, from_row), 0), texelFetch(poses, ivec2(texel + 2, to_row), 0), w),
		vec4(0.0, 0.0, 0.0, 1.0)
	));
}

void vertex() {
	int from = int(INSTANCE_CUSTOM.x + 0.5);
	int to = int(INSTANCE_CUSTOM.y + 0.5);
	float w = INSTANCE_CUSTOM.z;
	int b0 = int(UV.x + 0.5);
	float w0 = UV.y;
	mat4 bone = fetch_bone(b0, from, to, w);
	if (w0 < 0.995) {
		int b1 = int(UV2.x + 0.5);
		mat4 bone1 = fetch_bone(b1, from, to, w);
		bone = bone * w0 + bone1 * (1.0 - w0);
	}
	rest = VERTEX;
	paint = CUSTOM0;
	team = COLOR.rgb;
	part_rough = UV2.y;
	VERTEX = (bone * vec4(VERTEX, 1.0)).xyz;
	NORMAL = normalize(mat3(bone) * NORMAL);
}

float hash(vec3 p) {
	return fract(sin(dot(p, vec3(127.1, 311.7, 74.7))) * 43758.5453);
}

float noise(vec3 p) {
	vec3 i = floor(p);
	vec3 f = fract(p);
	f = f * f * (3.0 - 2.0 * f);
	return mix(mix(mix(hash(i), hash(i + vec3(1, 0, 0)), f.x), mix(hash(i + vec3(0, 1, 0)), hash(i + vec3(1, 1, 0)), f.x), f.y),
		mix(mix(hash(i + vec3(0, 0, 1)), hash(i + vec3(1, 0, 1)), f.x), mix(hash(i + vec3(0, 1, 1)), hash(i + vec3(1, 1, 1)), f.x), f.y), f.z);
}

void fragment() {
	vec3 colour = paint.rgb;
	float micro = noise(rest * 52.0);
	if (paint.a > 0.5) {
		// Multicam-style blotches over the team coat, fixed to the rest pose so they move with the cloth.
		colour = team;
		colour = mix(colour, team * vec3(1.26, 1.22, 1.14), step(0.58, noise(rest * 17.0)));
		colour = mix(colour, team * vec3(0.68, 0.80, 0.60), step(0.60, noise(rest * 13.0 + 31.0)));
		colour = mix(colour, team * vec3(0.70, 0.56, 0.46), step(0.68, noise(rest * 27.0 + 7.0)));
		// Subtle cloth weave shading.
		colour *= 0.94 + 0.12 * micro;
	} else {
		// Subtle gear/armor wear variation.
		colour *= 0.95 + 0.10 * micro;
	}
	ALBEDO = colour * vec3(0.66, 0.68, 0.7); // The theatre sun is warm and bright: unscaled tans wash out to orange.
	ROUGHNESS = clamp(part_rough + (micro - 0.5) * 0.08, 0.14, 0.98);
	METALLIC = part_rough < 0.30 ? 0.25 : 0.0;
}

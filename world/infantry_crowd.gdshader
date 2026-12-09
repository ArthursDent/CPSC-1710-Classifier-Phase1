shader_type spatial;

// One bone per vertex (UV.x); the pose texture holds three rows of a 3x4 matrix per bone, one texture row per frame
// (INSTANCE_CUSTOM: from row, to row, blend weight). CUSTOM0 = part colour + camo flag; the instance colour is the team's coat.
uniform sampler2D poses : filter_nearest;

varying vec3 rest;
varying vec4 paint;
varying vec3 team;

void vertex() {
	int from = int(INSTANCE_CUSTOM.x + 0.5);
	int to = int(INSTANCE_CUSTOM.y + 0.5);
	float w = INSTANCE_CUSTOM.z;
	int texel = int(UV.x + 0.5) * 3;
	mat4 bone = transpose(mat4(mix(texelFetch(poses, ivec2(texel, from), 0), texelFetch(poses, ivec2(texel, to), 0), w),
		mix(texelFetch(poses, ivec2(texel + 1, from), 0), texelFetch(poses, ivec2(texel + 1, to), 0), w),
		mix(texelFetch(poses, ivec2(texel + 2, from), 0), texelFetch(poses, ivec2(texel + 2, to), 0), w), vec4(0.0, 0.0, 0.0, 1.0)));
	rest = VERTEX;
	paint = CUSTOM0;
	team = COLOR.rgb;
	VERTEX = (bone * vec4(VERTEX, 1.0)).xyz;
	NORMAL = mat3(bone) * NORMAL;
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
	if (paint.a > 0.5) {
		// Multicam-style blotches over the team coat, fixed to the rest pose so they move with the cloth.
		colour = team;
		colour = mix(colour, team * vec3(1.28, 1.25, 1.18), step(0.58, noise(rest * 17.0)));
		colour = mix(colour, team * vec3(0.7, 0.82, 0.62), step(0.6, noise(rest * 13.0 + 31.0)));
		colour = mix(colour, team * vec3(0.72, 0.58, 0.48), step(0.68, noise(rest * 27.0 + 7.0)));
	}
	ALBEDO = colour * vec3(0.66, 0.68, 0.7); // The theatre sun is warm and bright: unscaled tans wash out to orange.
	ROUGHNESS = 0.95;
}

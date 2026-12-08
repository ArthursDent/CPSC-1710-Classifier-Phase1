shader_type spatial;
// Camera-facing animated sprite from a square flipbook sheet. Used two ways:
// MultiMesh: INSTANCE_CUSTOM.x = progress (0..1), .y = 1 to mirror, COLOR = tint and opacity.
// Single node: set `progress` and `tint`.
render_mode unshaded, blend_mix, depth_draw_never, cull_disabled, skip_vertex_transform;

uniform sampler2D sheet : source_color, filter_linear_mipmap, repeat_disable;
uniform float grid = 5.0;
uniform float progress = 0.0;
uniform vec4 tint : source_color = vec4(1.0);
uniform float glow = 0.0; // Extra brightness for the fiery pixels, so the bloom picks them up.
uniform float brightness = 1.0;

varying float frame;

void vertex() {
	frame = clamp(progress + INSTANCE_CUSTOM.x, 0.0, 1.0) * (grid * grid - 1.0);
	if (INSTANCE_CUSTOM.y > 0.5) {
		UV.x = 1.0 - UV.x;
	}
	vec2 size = vec2(length(MODEL_MATRIX[0].xyz), length(MODEL_MATRIX[1].xyz));
	vec3 centre = (VIEW_MATRIX * vec4(MODEL_MATRIX[3].xyz, 1.0)).xyz;
	// Shrinking toward the camera keeps the picture but lifts it clear of the ground it would cut into.
	float nearer = max(1.0 - size.y * 0.7 / length(centre), 0.5);
	VERTEX = (centre + vec3(VERTEX.xy * size, 0.0)) * nearer;
	NORMAL = vec3(0.0, 0.0, 1.0);
}

vec4 cell(float index, vec2 uv) {
	return texture(sheet, (uv + vec2(mod(index, grid), floor(index / grid))) / grid);
}

void fragment() {
	// Blend neighbouring frames so slow effects do not step.
	vec4 texel = mix(cell(floor(frame), UV), cell(ceil(frame), UV), fract(frame));
	float fire = max(texel.r - texel.b, 0.0);
	ALBEDO = texel.rgb * pow(COLOR.rgb, vec3(2.2)) * tint.rgb * brightness * (1.0 + glow * fire);
	ALPHA = texel.a * COLOR.a * tint.a;
}

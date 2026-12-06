shader_type spatial;
uniform sampler2D atlas : source_color, filter_linear_mipmap, repeat_enable;
uniform vec4 base_color : source_color = vec4(1.0);
uniform float roughness = 0.8;
uniform sampler2D orm_map;
uniform bool use_orm = false;
uniform sampler2D normal_map : hint_normal;
uniform bool use_normal = false;
uniform float normal_scale = 1.0;
varying vec3 team;
void vertex() {
	team = INSTANCE_CUSTOM.rgb;
}
void fragment() {
	float painted = UV2.x;
	ALBEDO = mix(texture(atlas,UV).rgb*base_color.rgb,team,painted);
	vec3 orm = texture(orm_map,UV).rgb;
	ROUGHNESS = mix(use_orm ? orm.g*roughness : roughness,0.9,painted);
	METALLIC = use_orm ? orm.b*(1.0-painted) : 0.0;
	if (use_normal && painted < 0.5) {
		NORMAL_MAP = texture(normal_map,UV).rgb;
		NORMAL_MAP_DEPTH = normal_scale;
	}
}

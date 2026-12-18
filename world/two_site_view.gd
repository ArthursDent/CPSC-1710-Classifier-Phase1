extends Node3D

# Development-map presentation only. Coordinates/height/classification come from
# the same definition as picking and movement; these nodes add no collision.
const Map = preload("res://shared/two_site_map.gd")
const Assets = preload("res://world/scenery_assets.gd")
const Scenery = preload("res://world/scenery.gd")
const Ridge = preload("res://world/ridge_outcrops.gd")
const Rail = preload("res://campaign/rail.gd")
const TRACK_SCENE = preload("res://assets/models/rail/rail_track_5m.glb")
const Openings = preload("res://world/terrain_openings.gd")
# Textured PBR ground (CC0 normal + roughness maps, lit by the scene sun) with slope-exposed rock strata that can be cut open over trenches and bunkers.
const GROUND_SHADER := """shader_type spatial;
varying vec3 v_vertex;
varying vec3 v_normal;
uniform float height_low = 0.0;
uniform float height_span = 1.0;
// Horizontal direction toward the sun (world.gd sun azimuth -28 deg): cartographic hillshade so 15 m hills read.
uniform vec2 shade_dir = vec2(-0.469, 0.883);
// Detail normals are sub-pixel from high up: they fade out, then a variant without their nine texture reads takes over.
uniform float normal_detail = 1.0;
uniform sampler2D tex_meadow : source_color, filter_linear_mipmap, repeat_enable;
uniform sampler2D tex_hill : source_color, filter_linear_mipmap, repeat_enable;
uniform sampler2D tex_rock : source_color, filter_linear_mipmap, repeat_enable;
uniform sampler2D tex_rock_nrm : filter_linear_mipmap, repeat_enable;
uniform sampler2D tex_forest : source_color, filter_linear_mipmap, repeat_enable;
uniform sampler2D tex_mud : source_color, filter_linear_mipmap, repeat_enable;
// Packed NormalGL RGB + roughness A, the same CC0 sets as the albedos.
uniform sampler2D tex_meadow_nrm : filter_linear_mipmap, repeat_enable;
uniform sampler2D tex_hill_nrm : filter_linear_mipmap, repeat_enable;
uniform sampler2D tex_forest_nrm : filter_linear_mipmap, repeat_enable;
uniform sampler2D tex_mud_nrm : filter_linear_mipmap, repeat_enable;
void vertex() {
	v_vertex = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
	v_normal = (MODEL_MATRIX * vec4(NORMAL, 0.0)).xyz;
	// The maps are projected on xz: tangent follows +x, binormal -z (OpenGL green-up for v = +z).
	TANGENT = normalize(vec3(1.0, 0.0, 0.0) - NORMAL * NORMAL.x);
	BINORMAL = cross(NORMAL, TANGENT);
}
float patches(vec2 p) {
	vec2 i = floor(p);
	vec2 f = fract(p);
	f = f * f * (3.0 - 2.0 * f);
	vec4 h = fract(sin(vec4(dot(i, vec2(127.1, 311.7)), dot(i + vec2(1, 0), vec2(127.1, 311.7)),
		dot(i + vec2(0, 1), vec2(127.1, 311.7)), dot(i + vec2(1, 1), vec2(127.1, 311.7)))) * 43758.5453);
	return mix(mix(h.x, h.y, f.x), mix(h.z, h.w, f.x), f.y);
}
float fbm3(vec2 p) {
	return patches(p) * 0.56 + patches(p * 2.13 + vec2(17.3, 9.1)) * 0.29 + patches(p * 4.47 + vec2(5.7, 23.4)) * 0.15;
}
// Rotated dual-scale sample: breaks up repeating tile grids at both tactical (200 m) and operational (1150 m) heights.
vec4 sample_ground(sampler2D map, vec2 pos, float near_scale, float far_scale, float far_mix) {
	vec2 uv0 = pos * near_scale;
	vec2 rot_p = vec2(pos.x * 0.7986 - pos.y * 0.6018, pos.x * 0.6018 + pos.y * 0.7986);
	vec2 uv1 = rot_p * far_scale + vec2(0.37, 0.61);
	return mix(texture(map, uv0), texture(map, uv1), far_mix);
}
// Height-modulated splat weight so material borders break along stones, tufts, and soil cracks instead of airbrush gradients.
float height_blend(float w, float h_base, float h_over, float depth) {
	float a = (1.0 - w) + h_base * 0.55;
	float b = w + h_over * 0.55;
	float m = max(a, b) - depth;
	float wa = max(a - m, 0.0);
	float wb = max(b - m, 0.0);
	return wb / max(wa + wb, 0.0001);
}
// Projected from the three axes by slope, so rock does not smear down steep walls.
vec4 triplanar4(sampler2D map, vec3 p, vec3 n) {
	vec3 w = pow(abs(n), vec3(4.0));
	w /= w.x + w.y + w.z;
	return texture(map, p.zy) * w.x + texture(map, p.xz) * w.y + texture(map, p.xy) * w.z;
}
void fragment() {
	vec3 n = normalize(v_normal);
	float slope_xz = length(n.xz);
	float steep = clamp(slope_xz * 2.6, 0.0, 1.0);
	// Domain-warped organic noise breaks up 10-20 m vertex-grid borders into ragged natural transitions.
	vec2 pos = v_vertex.xz;
	float macro_a = fbm3(pos / 240.0);
	float macro_b = fbm3(pos / 68.0 + vec2(31.4, 14.2));
	float micro_n = fbm3(pos / 18.0 + vec2(9.2, 41.7));
	float edge_n = (macro_b - 0.5) * 0.42 + (micro_n - 0.5) * 0.28;

	float woods_w = clamp(COLOR.r + edge_n * 0.9 * COLOR.r * (1.0 - COLOR.r) * 4.0, 0.0, 1.0);
	float hill_w = clamp(COLOR.g + edge_n * 0.7 * COLOR.g * (1.0 - COLOR.g) * 4.0, 0.0, 1.0);
	float mtn_w = COLOR.b;
	float ravine_w = COLOR.a;

	vec4 meadow_t = sample_ground(tex_meadow, pos, 0.048, 0.0115, 0.44);
	vec4 forest_t = sample_ground(tex_forest, pos, 0.040, 0.0105, 0.38);
	vec4 hill_t = sample_ground(tex_hill, pos, 0.032, 0.0085, 0.42);
	vec4 mud_t = sample_ground(tex_mud, pos, 0.038, 0.011, 0.35);
	vec4 rock_t = mix(triplanar4(tex_rock, v_vertex * 0.058, n), triplanar4(tex_rock, v_vertex * 0.014, n), 0.34);

	// Richer temperate military greens with clear macro meadow/dry-scrub variation (reads cleanly at 200-1150 m).
	vec3 meadow_lush = meadow_t.rgb * vec3(0.56, 0.78, 0.42);
	vec3 meadow_dry = meadow_t.rgb * vec3(0.74, 0.80, 0.48);
	vec3 meadow = mix(meadow_lush, meadow_dry, smoothstep(0.32, 0.74, macro_a * 0.65 + macro_b * 0.35));

	// Darken forest floor with mottled canopy-dapple breakup so tree clusters feel grounded.
	float dapple = smoothstep(0.28, 0.78, micro_n * 0.65 + macro_b * 0.35);
	vec3 forest = forest_t.rgb * mix(vec3(0.28, 0.42, 0.21), vec3(0.44, 0.58, 0.30), dapple);

	vec3 hillside = hill_t.rgb * mix(vec3(0.68, 0.78, 0.50), vec3(0.84, 0.82, 0.56), smoothstep(0.35, 0.75, macro_b));
	vec3 mud = mud_t.rgb * vec3(0.62, 0.58, 0.48);

	// Weathered darker stone with faint strata and lichen/moss patches on flatter ledges.
	float strata = 0.95 + 0.05 * sin(v_vertex.y * 0.68 + pos.x * 0.022 - pos.y * 0.017 + macro_b * 2.4);
	vec3 rock = rock_t.rgb * vec3(0.58, 0.56, 0.50) * strata;
	rock = mix(rock, rock * vec3(0.76, 0.90, 0.60), smoothstep(0.46, 0.78, micro_n) * (1.0 - steep));

	// Height-blended surface transitions.
	float hill_mix_raw = clamp(max(hill_w * 1.12, mtn_w * 0.85), 0.0, 1.0);
	float hill_mix = height_blend(hill_mix_raw, meadow_t.a, hill_t.a, 0.22);
	vec3 base = mix(meadow, hillside, hill_mix);
	float base_h = mix(meadow_t.a, hill_t.a, hill_mix);

	// Expose gritty earth/soil on fold flanks and steeper banks so embankments read as natural earth, not clay.
	float bank_soil = smoothstep(0.14, 0.34, slope_xz) * (1.0 - mtn_w) * (0.45 + 0.55 * smoothstep(0.32, 0.72, micro_n));
	float soil_mix = height_blend(bank_soil * 0.68, base_h, mud_t.a, 0.20);
	base = mix(base, mud, soil_mix);
	base_h = mix(base_h, mud_t.a, soil_mix);

	float forest_mix = height_blend(woods_w, base_h, forest_t.a, 0.18);
	base = mix(base, forest, forest_mix);
	base_h = mix(base_h, forest_t.a, forest_mix);

	float ravine_mix = height_blend(ravine_w * 0.88, base_h, mud_t.a, 0.18);
	base = mix(base, mud, ravine_mix);
	base_h = mix(base_h, mud_t.a, ravine_mix);

	// Expose bedrock on mountains, steep gorge/ridge walls, and rugged high hill spines.
	float crest_rock = smoothstep(0.56, 0.90, hill_w) * (0.36 + 0.64 * steep) * (0.6 + 0.4 * micro_n);
	float slope_rock = mix(smoothstep(0.34, 0.56, slope_xz), smoothstep(0.24, 0.64, steep), mtn_w) * (1.0 - woods_w * 0.55);
	float rock_w_raw = clamp(max(mtn_w, max(crest_rock, slope_rock)), 0.0, 1.0);
	float rock_w = height_blend(rock_w_raw * (1.0 - 0.30 * (1.0 - steep)), base_h, rock_t.a, 0.16);

	// Macro soil/moisture variation across the whole battlefield (prevents flat solid-color patches).
	float macro_var = macro_a * 0.55 + macro_b * 0.30 + micro_n * 0.15;
	base *= mix(vec3(0.79, 0.88, 0.76), vec3(1.16, 1.09, 0.88), smoothstep(0.20, 0.82, macro_var));
	vec3 surface = mix(base, rock, rock_w);

	// Subtle crest warmth and restrained directional relief (replaces the heavy airbrushed dark band on ridge backs).
	float open_hill = hill_mix * (1.0 - woods_w) * (1.0 - mtn_w);
	surface *= mix(vec3(1.0), vec3(1.08, 1.05, 0.86), smoothstep(0.60, 0.95, hill_w) * (1.0 - woods_w));
	surface *= mix(vec3(1.0), vec3(0.90, 0.86, 0.76), smoothstep(0.08, 0.28, slope_xz) * open_hill);
	// Gentle crevice/relief contrast modulated by micro noise so leeward slopes look rugged, not airbrushed.
	float relief = clamp(dot(n.xz, shade_dir) * 1.15, -0.16, 0.14) * (0.75 + 0.5 * micro_n) * (1.0 - 0.55 * mtn_w);
	surface *= 1.0 + relief;

	// Multi-scale PBR detail normals so the scene sun carves crisp micro-relief across ridges and plains.
	vec4 nr = vec4(0.5, 0.5, 1.0, 0.5);
#ifndef FLAT_NORMALS
	{
		nr = sample_ground(tex_meadow_nrm, pos, 0.048, 0.0115, 0.44);
		nr = mix(nr, sample_ground(tex_hill_nrm, pos, 0.032, 0.0085, 0.42), hill_mix);
		nr = mix(nr, sample_ground(tex_mud_nrm, pos, 0.038, 0.011, 0.35), max(soil_mix, ravine_mix));
		nr = mix(nr, sample_ground(tex_forest_nrm, pos, 0.040, 0.0105, 0.38), forest_mix);
		vec2 uv_rock = pos * 0.058 + vec2(v_vertex.y * 0.035, -v_vertex.y * 0.025);
		nr = mix(nr, texture(tex_rock_nrm, uv_rock), rock_w);
	}
#endif
	float high = clamp((v_vertex.y - height_low) / height_span, 0.0, 1.0);
	ALBEDO = surface * (0.92 + 0.18 * high * (1.0 - 0.65 * rock_w));
	NORMAL_MAP = nr.rgb;
	NORMAL_MAP_DEPTH = 1.45 * normal_detail;
	ROUGHNESS = mix(0.76, 0.96, mix(0.5, nr.a, normal_detail));
}
"""
var ground_material: ShaderMaterial
var _ground_shaders: Array[Shader] = [] # Full detail, then FLAT_NORMALS (drivers read textures in both sides of a uniform branch).
const METRES_PER_UNIT := 4000.0/960.0
const SHIFT := Map.TRANSLATION
const GRID_M := 20.0
# The Fronts relief grid's 10 m cells: rows everywhere and columns in the combat band between the two base lines sit on
# cell centres, so 6-12 m ridgelets keep their crests instead of faceting away between 20 m vertices.
const FINE_M := 10.0
const FINE_BAND_M := Vector2(-300.0,3130.0) # Layout metres.
var tree_positions := PackedVector2Array()
var _chunk_far: Array[MultiMeshInstance3D] = [] # Far scenery layers per chunk (see _far_layers).
var _strategic_far: Array[MultiMeshInstance3D] = [] # The same, merged into Scenery.FAR_TILE tiles.
var _strategic := false
var rock_positions := PackedVector2Array() # Mountain rocks in metres, like tree_positions.
var hill_rock_positions := PackedVector2Array() # Hill/ridge crest rocks in metres.
var terrain_vertices := PackedVector3Array()
var active_site := ""
var capture_visuals := {}

func setup(game) -> void:
	name = "TwoSiteView"
	for child in get_children():
		remove_child(child)
		child.queue_free()
	tree_positions.clear()
	rock_positions.clear()
	hill_rock_positions.clear()
	capture_visuals.clear()
	active_site = str(game.map_site_id)
	var definition: Dictionary = Map.definition()
	var layout: Dictionary = definition.layout
	_build_ground(layout,definition.placement)
	_build_references(layout,str(game.get("map_template")) == "fronts")
	_build_trees(layout)
	_build_rocks()
	if Map.fronts:
		game.cover_count = Scenery.theatre_grass(self,Map.height_at)
	if str(game.get("map_template")) != "fronts": _build_hub_links()

func _position(m: Vector2, lift := 0.0) -> Vector3:
	return Vector3(m.x,Map.height_at(m)+lift,m.y)

func _material(color: Color, unshaded := false) -> StandardMaterial3D:
	var material := StandardMaterial3D.new()
	material.albedo_color = color
	material.roughness = 1.0
	material.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED if unshaded else BaseMaterial3D.SHADING_MODE_PER_PIXEL
	return material

# Fast rectilinear grid: 20 m base grid, 10 m in the combat band and along z, augmented with mountain spine lines and exact hilltop centres.
func _axes(layout: Dictionary, placement: Dictionary) -> Array:
	var xs: Array[float] = []
	var zs: Array[float] = []
	var extent := Map.BOUNDS.size*METRES_PER_UNIT
	var band := FINE_BAND_M+Vector2(SHIFT.x,SHIFT.x)
	for i in range(ceili(extent.x/GRID_M)+1):
		var x := minf(i*GRID_M,extent.x)
		if x < band.x or x > band.y: xs.append(x)
	for i in range(floori(band.x/FINE_M),ceili(band.y/FINE_M)): xs.append((i+0.5)*FINE_M)
	zs.append_array([0.0,extent.y])
	for i in range(ceili(extent.y/FINE_M)): zs.append(minf((i+0.5)*FINE_M,extent.y))
	for area in layout.capture_area_terrain:
		for hill in area.hilltops:
			xs.append(float(hill.center[0])+SHIFT.x)
			zs.append(float(hill.center[1])+SHIFT.y)
	_collect_edges(placement,xs,zs)
	xs.sort()
	zs.sort()
	var unique_x: Array[float] = []
	var unique_z: Array[float] = []
	for x in xs:
		if unique_x.is_empty() or absf(x-unique_x[-1]) > 0.001: unique_x.append(x)
	for z in zs:
		if unique_z.is_empty() or absf(z-unique_z[-1]) > 0.001: unique_z.append(z)
	return [unique_x,unique_z]

func _collect_edges(value, xs: Array[float], zs: Array[float]) -> void:
	if value is Dictionary:
		if value.has("proposed_mountain_extent_m"):
			var extent: Array = value.proposed_mountain_extent_m
			var x0 := clampf(float(extent[0])+SHIFT.x,0,Map.BOUNDS.size.x*METRES_PER_UNIT)
			var x1 := clampf(float(extent[2])+SHIFT.x,0,Map.BOUNDS.size.x*METRES_PER_UNIT)
			var z0 := clampf(float(extent[1])+SHIFT.y,0,Map.BOUNDS.size.y*METRES_PER_UNIT)
			var z1 := clampf(float(extent[3])+SHIFT.y,0,Map.BOUNDS.size.y*METRES_PER_UNIT)
			for t: float in [0.0,0.25,0.5,0.75,1.0]:
				xs.append(lerpf(x0,x1,t))
				zs.append(lerpf(z0,z1,t))
		for child in value.values(): _collect_edges(child,xs,zs)
	elif value is Array:
		for child in value: _collect_edges(child,xs,zs)

static func _terrain_weights(at: Vector2, height_m: float) -> Color:
	var kind := Map.terrain_at(at)
	match kind:
		"Woods": return Color(1.0,0.0,0.0,0.0)
		"Hills": return Color(0.0,clampf(0.35+Map.hill_strength(at)*0.65,0.35,1.0),0.0,0.0)
		"Mountain": return Color(0.0,0.0,clampf(0.15+height_m/14.0,0.15,1.0),0.0)
		"River": return Color(0.0,0.0,0.0,1.0)
	var hs := Map.hill_strength(at)
	return Color(0.0,hs*0.35,0.0,0.0)

func _build_ground(layout: Dictionary, placement: Dictionary) -> void:
	var axes := _axes(layout,placement)
	var xs: Array = axes[0]
	var zs: Array = axes[1]
	var vertices := PackedVector3Array()
	var colors := PackedColorArray()
	var indices := PackedInt32Array()
	var cover := {} # 20 m cell -> weights: the woods tests cost ~25 us, so fine vertices share their cell's (the old colour resolution).
	for z in zs:
		for x in xs:
			var m := Vector2(x,z)
			var pos := _position(m)
			vertices.append(pos)
			var key := Vector2i((m/GRID_M).floor())
			var weights: Variant = cover.get(key)
			if weights == null or weights.b > 0.0: # Mountain weight follows each vertex's own height.
				weights = _terrain_weights(m/METRES_PER_UNIT,pos.y)
				cover[key] = weights
			colors.append(weights)
	# Smooth woods (r) and hill (g) vertex weights across the grid so 20 m lookup cells don't stair-step.
	var cols := xs.size()
	var rows := zs.size()
	for _pass in 2:
		var blurred := colors.duplicate()
		for row in range(1,rows-1):
			var base_i := row*cols
			for col in range(1,cols-1):
				var i := base_i+col
				var c := colors[i]
				var r := (c.r*2.0+colors[i-1].r+colors[i+1].r+colors[i-cols].r+colors[i+cols].r)/6.0
				var g := (c.g*2.0+colors[i-1].g+colors[i+1].g+colors[i-cols].g+colors[i+cols].g)/6.0
				blurred[i] = Color(r,g,c.b,c.a)
		colors = blurred
	for row in range(zs.size()-1):
		for col in range(xs.size()-1):
			var a: int = row*xs.size()+col
			var b: int = a+xs.size()
			# Godot's front faces use clockwise winding from above.
			indices.append_array(PackedInt32Array([a,a+1,b,a+1,b+1,b]))
	var arrays := []
	arrays.resize(Mesh.ARRAY_MAX)
	arrays[Mesh.ARRAY_VERTEX] = vertices
	arrays[Mesh.ARRAY_COLOR] = colors
	arrays[Mesh.ARRAY_INDEX] = indices
	var source := ArrayMesh.new()
	source.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES,arrays)
	var surface := SurfaceTool.new()
	surface.create_from(source,0)
	surface.generate_normals()
	var ground := MeshInstance3D.new()
	ground.name = "ContinuousGround"
	ground.mesh = surface.commit()
	var code := GROUND_SHADER.replace(Openings.MARK,Openings.CODE)
	for prefix in ["","#define FLAT_NORMALS\n"]:
		var shader := Shader.new()
		shader.code = code.replace("shader_type spatial;\n","shader_type spatial;\n"+prefix)
		_ground_shaders.append(shader)
	ground_material = ShaderMaterial.new()
	ground_material.shader = _ground_shaders[0]
	var low := INF
	var high := -INF
	for v in vertices:
		low = minf(low,v.y)
		high = maxf(high,v.y)
	ground_material.set_shader_parameter("height_low",low)
	ground_material.set_shader_parameter("height_span",maxf(high-low,1.0))
	ground_material.set_shader_parameter("tex_meadow",load("res://assets/third_party/ambientcg/grass004_alb_ht.png"))
	ground_material.set_shader_parameter("tex_hill",load("res://assets/third_party/polyhaven_terrain/aerial_grass_rock_alb_ht.png"))
	ground_material.set_shader_parameter("tex_rock",load("res://assets/third_party/ambientcg/rock051_alb_ht.png"))
	ground_material.set_shader_parameter("tex_rock_nrm",load("res://assets/third_party/ambientcg/rock051_nrm_rgh.png"))
	ground_material.set_shader_parameter("tex_forest",load("res://assets/third_party/polyhaven_terrain/forest_floor_alb_ht.png"))
	ground_material.set_shader_parameter("tex_mud",load("res://assets/third_party/ambientcg/ground054_alb_ht.png"))
	ground_material.set_shader_parameter("tex_meadow_nrm",load("res://assets/third_party/ambientcg/grass004_nrm_rgh.png"))
	ground_material.set_shader_parameter("tex_hill_nrm",load("res://assets/third_party/polyhaven_terrain/aerial_grass_rock_nrm_rgh.png"))
	ground_material.set_shader_parameter("tex_forest_nrm",load("res://assets/third_party/polyhaven_terrain/forest_floor_nrm_rgh.png"))
	ground_material.set_shader_parameter("tex_mud_nrm",load("res://assets/third_party/ambientcg/ground054_nrm_rgh.png"))
	ground.material_override = ground_material
	ground.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	add_child(ground)
	terrain_vertices = vertices
	set_meta("ground_extent_m",Map.BOUNDS.size*METRES_PER_UNIT)

func _line(id: String, points: PackedVector2Array, color: Color) -> MeshInstance3D:
	var surface := SurfaceTool.new()
	surface.begin(Mesh.PRIMITIVE_LINES)
	for i in range(points.size()-1):
		var steps := maxi(1,ceili(points[i].distance_to(points[i+1])/10.0))
		for j in steps:
			surface.add_vertex(_position(points[i].lerp(points[i+1],float(j)/steps),0.7))
			surface.add_vertex(_position(points[i].lerp(points[i+1],float(j+1)/steps),0.7))
	var line := MeshInstance3D.new()
	line.name = id
	line.mesh = surface.commit()
	line.material_override = _material(color,true)
	line.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	add_child(line)
	return line

func _square(id: String, center: Vector2, side: float, color: Color) -> void:
	var r := side*0.5
	_line(id,PackedVector2Array([center+Vector2(-r,-r),center+Vector2(r,-r),center+Vector2(r,r),center+Vector2(-r,r),center+Vector2(-r,-r)]),color).set_meta("side_m",side)

func _label(id: String, text: String, at: Vector2, color: Color) -> void:
	var label := Label3D.new()
	label.name = id
	label.text = text
	label.position = _position(at,12)
	label.billboard = BaseMaterial3D.BILLBOARD_ENABLED
	label.pixel_size = 0.8
	label.font_size = 32
	label.modulate = color
	label.no_depth_test = true
	add_child(label)

func _build_references(layout: Dictionary, fronts: bool) -> void:
	for site in layout.sites:
		var id := str(site.id)
		var center := Map.site_anchor(id)*METRES_PER_UNIT
		var selected := id == active_site
		var color := Color(0.35,0.65,1.0) if site.faction == "blue" else Color(1.0,0.4,0.35)
		if selected: color = Color(1.0,0.88,0.25)
		_square(id+"Territory",center,float(layout.fixed_territory_side),color.darkened(0.25))
		_square(id+"Clearing",center,float(layout.build_area_side),color)
		_label(id+"Label",id.replace("_"," ").capitalize()+(" • ACTIVE" if selected else ""),center+Vector2(0,-340),color)
	for hub: Dictionary in ([] if fronts else Map.definition().placement.map_edit_20261126.export_hubs):
		var from := Map.point([hub.extent_m[0],hub.extent_m[1]])*METRES_PER_UNIT
		var to := Map.point([hub.extent_m[2],hub.extent_m[3]])*METRES_PER_UNIT
		var hub_color := Color(0.4,0.65,1.0)
		_line(str(hub.site)+"ExportHub",PackedVector2Array([from,Vector2(to.x,from.y),to,Vector2(from.x,to.y),from]),hub_color)
		_label(str(hub.site)+"ExportHubLabel","Export Hub",(from+to)*0.5+Vector2(0,-90),hub_color)
	# Project 1 rear hubs (2026-11-27): the clearing. The rail corridor beside each road arm is kept clear but not drawn:
	# its thin line read as the road (playtest 2026-11-28).
	for hub: Dictionary in Map.hub_edit().hubs:
		var hub_color := Color(0.35,0.65,1.0) if hub.side == "blue" else Color(1.0,0.4,0.35)
		var center := Map.point(hub.center)*METRES_PER_UNIT
		_square(str(hub.id)+"Clearing",center,float(hub.clearing_side),hub_color)
		_label(str(hub.id)+"Label","%s logistics hub" % str(hub.side).capitalize(),center+Vector2(0,-340),hub_color)
	for point in layout.capture_sites:
		var center := Map.point(point.center)*METRES_PER_UNIT
		var circle := PackedVector2Array()
		var radius: float = layout.capture_rules.radius_m
		for i in range(65): circle.append(center+Vector2.from_angle(TAU*i/64.0)*radius)
		_line(str(point.id)+"Exclusion",circle,Color(0.95,0.82,0.35)).set_meta("radius_m",radius)
		var pole := MeshInstance3D.new()
		pole.name = str(point.id)+"Flag"
		var mesh := CylinderMesh.new()
		mesh.height = 15
		mesh.top_radius = 0.45
		mesh.bottom_radius = 0.45
		pole.mesh = mesh
		pole.material_override = _material(Color(0.8,0.8,0.77))
		pole.position = _position(center,7.5)
		add_child(pole)
		var flag := MeshInstance3D.new()
		var cloth := BoxMesh.new()
		cloth.size = Vector3(8,4,0.12)
		flag.mesh = cloth
		flag.material_override = _material(Color(0.93,0.93,0.85))
		flag.position = Vector3(4,4.5,0)
		pole.add_child(flag)
		var label := Label3D.new()
		label.name = str(point.id)+"Label"
		label.text = "Neutral • "+str(point.id).replace("_"," ")
		label.position = _position(center+Vector2(0,65),12)
		label.billboard = BaseMaterial3D.BILLBOARD_ENABLED
		label.pixel_size = 0.8
		label.font_size = 32
		label.modulate = Color(0.95,0.9,0.65)
		label.no_depth_test = true
		add_child(label)
		capture_visuals[str(point.id)] = {"cloth":flag,"label":label}

func sync_capture_points(points: Array) -> void:
	for point: Dictionary in points:
		var id := str(point.id)
		if not capture_visuals.has(id):
			continue
		var visual: Dictionary = capture_visuals[id]
		var cloth: MeshInstance3D = visual.cloth
		var label: Label3D = visual.label
		var owner: String = point.get("owner","")
		var cloth_color := Color(0.93,0.93,0.85)
		var label_color := Color(0.95,0.9,0.65)
		var owner_text := "Neutral"
		if owner == "blue":
			cloth_color = Color(0.28,0.65,0.95)
			label_color = Color(0.55,0.84,1.0)
			var site_id: String = point.get("credited_site_id","")
			owner_text = site_id.replace("_"," ").capitalize() if site_id != "" else "Blue"
		elif owner == "red":
			cloth_color = Color(0.9,0.35,0.3)
			label_color = Color(1.0,0.58,0.52)
			var site_id: String = point.get("credited_site_id","")
			owner_text = site_id.replace("_"," ").capitalize() if site_id != "" else "Red"
		var mat := cloth.material_override as StandardMaterial3D
		if mat != null and mat.albedo_color != cloth_color:
			mat.albedo_color = cloth_color
		var text := "%s • %s" % [owner_text,id.replace("_"," ")]
		if point.get("contested",false):
			text += " · Contested"
		elif point.get("capturing_side","") != "":
			text += " · %s %d%%" % [String(point.capturing_side).capitalize(),roundi(float(point.get("progress",0.0))/30.0*100.0)]
		if label.text != text:
			label.text = text
		if label.modulate != label_color:
			label.modulate = label_color

# Road and rail leading from each Export Hub off the map (user, 2026-11-27). Scenery only: no speed bonus,
# no trains and nothing to damage.
const HUB_ROAD_OFFSET := 16.0 # Metres south of the track, clear of the station.
const HUB_ROAD_WIDTH := 24.0
func _build_hub_links() -> void:
	for hub: Dictionary in Map.definition().placement.map_edit_20261126.export_hubs:
		var middle := (Map.point([hub.extent_m[0],hub.extent_m[1]])+Map.point([hub.extent_m[2],hub.extent_m[3]]))*0.5*METRES_PER_UNIT
		var width := Map.BOUNDS.size.x*METRES_PER_UNIT
		var edge_x := 0.0 if middle.x < width*0.5 else width
		var out := signf(edge_x-middle.x)
		var link := Node3D.new()
		link.name = str(hub.site)+"EdgeLink"
		add_child(link)
		var start := middle.x+out*Rail.STATION_TRACK_HALF_M
		var length := absf(edge_x-start)
		var count := ceili(length/Rail.MODULE_LENGTH_M)
		for i in count:
			var at := Vector2(start+out*length*(i+0.5)/count,middle.y)
			var module: Node3D = TRACK_SCENE.instantiate()
			module.position = _position(at,0.04)
			module.rotation.y = PI*0.5
			module.scale.z = length/count/Rail.MODULE_LENGTH_M
			link.add_child(module)
		# The road starts level with the station's middle, so trucks have somewhere to be heading.
		var road_length := absf(edge_x-middle.x)
		var surface := SurfaceTool.new()
		surface.begin(Mesh.PRIMITIVE_TRIANGLES)
		surface.set_normal(Vector3.UP)
		var steps := ceili(road_length/10.0)
		for i in steps:
			var a := middle.x+out*road_length*i/steps
			var b := middle.x+out*road_length*(i+1)/steps
			var low := minf(a,b)
			var high := maxf(a,b)
			var near := middle.y+HUB_ROAD_OFFSET-HUB_ROAD_WIDTH*0.5
			var far := near+HUB_ROAD_WIDTH
			for corner: Vector2 in [Vector2(low,near),Vector2(high,near),Vector2(low,far),Vector2(high,near),Vector2(high,far),Vector2(low,far)]:
				surface.add_vertex(_position(corner,0.15))
		var road := MeshInstance3D.new()
		road.name = "Road"
		road.mesh = surface.commit()
		road.material_override = _material(Color(0.24,0.22,0.2))
		road.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		link.set_meta("edge_x",edge_x)
		link.set_meta("rail_length_m",length)
		link.add_child(road)

# Strike-aligned hogback ridges, cliff walls and cleaved boulders on all mountains, plus lighter
# rocky crest spines and shoulder boulders on passable hills/ridges. Footprints feed navigation.
const ROCK_SPACING := 24.0 # Metres between mountain outcrop candidates.
const SMALL_ROCK_SPACING := 18.0 # Finer spacing on 250 m Rare-Earth crags.
const HILL_ROCK_SPACING := 18.0 # Rocky spines and shoulder boulders on passable hills and ridges.
const ROCK_CLEAR := 48.0 # Metres kept bare around a mineral deposit or approach.

static func _inside_mountain(m: Vector2, margin_m: float) -> bool:
	if Map.terrain_at(m/METRES_PER_UNIT) != "Mountain": return false
	var d := margin_m*0.7071
	for off: Vector2 in [Vector2(margin_m,0),Vector2(-margin_m,0),Vector2(0,margin_m),Vector2(0,-margin_m),
		Vector2(d,d),Vector2(-d,d),Vector2(d,-d),Vector2(-d,-d)]:
		if Map.terrain_at((m+off)/METRES_PER_UNIT) != "Mountain": return false
	return true

func _build_rocks() -> void:
	set_meta("rock_footprints",[])
	var rng := RandomNumberGenerator.new()
	rng.seed = 8251127
	var placement: Dictionary = Map.definition().placement
	var minerals: Array = placement.neutral_nodes.duplicate()
	for pair: Array in placement.starting_rare_earth_relocation_option.edge_outcrops_by_site.values(): minerals.append_array(pair)
	minerals.append_array(Map.hub_edit().resources)
	var clear: Array = []
	for node: Dictionary in minerals:
		clear.append(Map.point(node.position_m)*METRES_PER_UNIT)
		if node.has("open_approach_m"): clear.append(Map.point(node.open_approach_m)*METRES_PER_UNIT)
	var infos: Array = []
	for i in Scenery.ROCKS.size(): infos.append(Scenery.rock_meshes(Scenery.ROCKS[i]))
	for i in Ridge.VARIANTS: infos.append(Ridge.meshes(i))
	for i in Ridge.VARIANTS: infos.append(Assets.pair("cliff_%02d" % (i+1)))
	var chunks := {} # [chunk, model] -> transforms, so each chunk can swap to the light mesh at distance.
	for outline: Array in Map.mountains():
		var box := Rect2(outline[0]*METRES_PER_UNIT,Vector2.ZERO)
		for vertex: Vector2 in outline: box = box.expand(vertex*METRES_PER_UNIT)
		var large := box.size.x >= 500.0
		var step := ROCK_SPACING if large else SMALL_ROCK_SPACING
		var margin := 16.0 if large else 12.0
		for row in int(box.size.y/step):
			for column in int(box.size.x/step):
				var m := box.position+(Vector2(column,row)+Vector2(rng.randf(),rng.randf()))*step
				var roll := rng.randf()
				var shape := rng.randi()%4
				var jitter := rng.randf_range(-0.24,0.24)
				var size := rng.randf_range(10.0,23.0) if large else rng.randf_range(7.5,15.5)
				if roll > 0.66 or not _inside_mountain(m,margin) or clear.any(func(at): return at.distance_to(m) < ROCK_CLEAR):
					continue
				var h0 := Map.height_at(m)
				var dx := Map.height_at(m+Vector2(8,0))-Map.height_at(m-Vector2(8,0))
				var dz := Map.height_at(m+Vector2(0,8))-Map.height_at(m-Vector2(0,8))
				var slope := Vector2(dx,dz).length()/16.0
				var on_spine := h0 > (58.0 if large else 38.0)
				var index: int = shape
				if on_spine:
					index = Scenery.ROCKS.size()+shape if roll < 0.48 else (Scenery.ROCKS.size()+Ridge.VARIANTS+shape if roll < 0.60 else shape)
				elif slope > 0.36:
					index = Scenery.ROCKS.size()+Ridge.VARIANTS+shape if roll < 0.34 else (Scenery.ROCKS.size()+shape if roll < 0.54 else shape)
				elif roll < 0.20:
					index = Scenery.ROCKS.size()+shape
				var is_cliff := index >= Scenery.ROCKS.size()+Ridge.VARIANTS
				var yaw := Ridge.strike_yaw(m,Map.height_at,jitter,PI*0.5 if (is_cliff or index < Scenery.ROCKS.size()) else 0.0)
				var placed := Ridge.transform(m,size*(1.95 if large else 1.65),yaw,infos[index].extent,Map.height_at)
				if index < Scenery.ROCKS.size():
					placed = Transform3D(Basis(Vector3.UP,yaw).scaled(Vector3.ONE*size/infos[index].extent),_position(m,-size*0.10))
				var key := [Vector2i((m/Scenery.COVER_CHUNK).floor()),index]
				if not chunks.has(key): chunks[key] = []
				chunks[key].append(placed)
				Scenery.register_rock(self,infos[index].near,placed)
				rock_positions.append(m)
	for key: Array in chunks:
		Scenery.layer(self,"MountainRocks_%d_%d_%d_near" % [key[0].x,key[0].y,key[1]],infos[key[1]].near,chunks[key],Scenery.ROCK_NEAR_RANGE)
	_far_layers("MountainRocks","far",func(index: int): return infos[index].far,chunks,Scenery.ROCK_RANGE,Scenery.ROCK_NEAR_RANGE)
	_build_hill_rocks(infos,clear)

func _build_hill_rocks(infos: Array, clear: Array) -> void:
	var rng := RandomNumberGenerator.new()
	rng.seed = 8251128
	var extent := Map.BOUNDS.size*METRES_PER_UNIT
	var bases: Array = []
	for site: Dictionary in Map.definition().layout.sites: bases.append(Map.site_anchor(site.id)*METRES_PER_UNIT)
	for hub: Dictionary in Map.hub_edit().hubs: bases.append(Map.point(hub.center)*METRES_PER_UNIT)
	var chunks := {}
	for row in int(extent.y/HILL_ROCK_SPACING):
		for column in int(extent.x/HILL_ROCK_SPACING):
			var m := (Vector2(column,row)+Vector2(rng.randf(),rng.randf()))*HILL_ROCK_SPACING
			var roll := rng.randf()
			var shape := rng.randi()%4
			var jitter := rng.randf_range(-0.28,0.28)
			var size := rng.randf_range(7.0,14.0)
			var spot := m/METRES_PER_UNIT
			if Map.terrain_at(spot) != "Hills" or Map.excluded(spot,40.0): continue
			var hs := Map.hill_strength(spot)
			if hs < 0.30 or roll > (0.48 if hs > 0.66 else 0.18): continue
			if bases.any(func(b): return b.distance_to(m) < 350.0) or clear.any(func(at): return at.distance_to(m) < ROCK_CLEAR): continue
			var index := (Scenery.ROCKS.size()+shape) if (hs > 0.68 and roll < 0.24) else shape
			var yaw := Ridge.strike_yaw(m,Map.height_at,jitter,0.0 if index >= Scenery.ROCKS.size() else PI*0.5)
			var placed: Transform3D
			if index >= Scenery.ROCKS.size():
				# Bedded crest rib: jagged bedrock spine along the hilltop without blocking visual drivability.
				placed = Ridge.transform(m,size*1.40,yaw,infos[index].extent,Map.height_at)
				placed.origin.y -= size*0.12
			else:
				var basis := Basis(Vector3.UP,yaw).scaled(Vector3(1.25,0.85,0.92)*(size/infos[index].extent))
				placed = Transform3D(basis,_position(m,-size*0.18))
			var key := [Vector2i((m/Scenery.COVER_CHUNK).floor()),index]
			if not chunks.has(key): chunks[key] = []
			chunks[key].append(placed)
			Scenery.register_rock(self,infos[index].near,placed)
			hill_rock_positions.append(m)
			# Geological talus skirt: 2-3 smaller buried rocks tucked beside each anchor outcrop so rocks read as clusters, not stray pebbles.
			var talus_count := 2 + (shape % 2)
			for t_i in talus_count:
				var t_ang := yaw + float(t_i) * (TAU / float(talus_count)) + rng.randf_range(-0.45, 0.45)
				var t_dist := size * rng.randf_range(0.42, 0.85)
				var t_pos := m + Vector2.from_angle(t_ang) * t_dist
				var t_size := size * rng.randf_range(0.32, 0.58)
				var t_var := (shape + t_i + 1) % Scenery.ROCKS.size()
				var t_basis := Basis(Vector3.UP, rng.randf() * TAU).scaled(Vector3(1.18, 0.72, 0.90) * (t_size / infos[t_var].extent))
				var t_placed := Transform3D(t_basis, _position(t_pos, -t_size * 0.24))
				var t_key := [Vector2i((t_pos / Scenery.COVER_CHUNK).floor()), t_var]
				if not chunks.has(t_key): chunks[t_key] = []
				chunks[t_key].append(t_placed)
	for key: Array in chunks:
		Scenery.layer(self,"HillRocks_%d_%d_%d_near" % [key[0].x,key[0].y,key[1]],infos[key[1]].near,chunks[key],Scenery.ROCK_NEAR_RANGE)
	_far_layers("HillRocks","far",func(index: int): return infos[index].far,chunks,Scenery.ROCK_RANGE,Scenery.ROCK_NEAR_RANGE)

const TREE_TILE := 800.0 # Metres.
# Camera height from which no near rock (Scenery.ROCK_NEAR_RANGE) or full tree layer (TREE_FULL_RANGE) is in range:
# every point is at least this far away, so only far layers draw and the merged copies swap in exactly.
const STRATEGIC_ALTITUDE := 2100.0
const NORMAL_FADE := Vector2(900.0,1300.0) # Altitudes (m) over which ground detail normals fade out.

# Far layers twice: per chunk, swapping exactly with that chunk's near layer (same centre for the visibility range),
# and merged into Scenery.FAR_TILE tiles for the strategic view, where ~1100 small chunks cost ~800 draw calls
# (user budget: draws <= 1500). chunks: [chunk, variant] -> transforms; mesh_of(variant) -> Mesh.
func _far_layers(prefix: String, suffix: String, mesh_of: Callable, chunks: Dictionary, range_end: float, range_begin: float) -> void:
	for key: Array in chunks:
		_chunk_far.append(_far_layer("%s_%d_%d_%d_%s" % [prefix,key[0].x,key[0].y,key[1],suffix],mesh_of.call(key[1]),chunks[key],range_end,range_begin))
	var tiles := Scenery.far_tiles(chunks)
	for key: Array in tiles:
		var merged := _far_layer("%s_%d_%d_%d_%s_strategic" % [prefix,key[0].x,key[0].y,key[1],suffix],mesh_of.call(key[1]),tiles[key],range_end,range_begin)
		merged.visible = _strategic
		_strategic_far.append(merged)

func _far_layer(name_: String, mesh: Mesh, transforms: Array, range_end: float, range_begin: float) -> MultiMeshInstance3D:
	var far := Scenery.layer(self,name_,mesh,transforms,range_end)
	far.visibility_range_begin = range_begin
	far.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	return far

# Called with the camera height: the merged far scenery above STRATEGIC_ALTITUDE, the per-chunk layers below.
func set_camera_altitude(altitude: float) -> void:
	if ground_material != null:
		var detail := 1.0-smoothstep(NORMAL_FADE.x,NORMAL_FADE.y,altitude)
		ground_material.set_shader_parameter("normal_detail",detail)
		var shader := _ground_shaders[1 if detail <= 0.0 else 0]
		if ground_material.shader != shader: ground_material.shader = shader
	var strategic := altitude >= STRATEGIC_ALTITUDE
	if strategic == _strategic: return
	_strategic = strategic
	for layer in _chunk_far: layer.visible = not strategic
	for layer in _strategic_far: layer.visible = strategic
const TREE_FULL_RANGE := 2000.0 # Metres from the camera; thinned beyond.

func _build_trees(layout: Dictionary) -> void:
	var rng := RandomNumberGenerator.new()
	rng.seed = 2251126
	var transforms: Array[Transform3D] = []
	for area in ([] if Map.fronts else layout.capture_area_terrain):
		for patch in area.woodland_patches:
			var center := Map.point(patch.center)*METRES_PER_UNIT
			var radii := Vector2(patch.radii[0],patch.radii[1])
			for i in range(128):
				var offset := Vector2.from_angle(rng.randf()*TAU)*sqrt(rng.randf())*0.98
				var m := center+offset*radii
				if Map.terrain_at(m/METRES_PER_UNIT) != "Woods": continue
				tree_positions.append(m)
				var size := rng.randf_range(13,22)
				transforms.append(Transform3D(Basis(Vector3.UP,rng.randf()*TAU).scaled(Vector3.ONE*size),_position(m)))
	# The drawn woods: one tree to about 250 square metres (user, 2026-12-13: too sparse at 400).
	for outline: Array in Map.wood_outlines():
		var box := Rect2(Map.point(outline[0])*METRES_PER_UNIT,Vector2.ZERO)
		for vertex: Array in outline: box = box.expand(Map.point(vertex)*METRES_PER_UNIT)
		for i in int(box.get_area()/250.0):
			var m := box.position+Vector2(rng.randf(),rng.randf())*box.size
			if Map.terrain_at(m/METRES_PER_UNIT) != "Woods": continue
			tree_positions.append(m)
			var size := rng.randf_range(13,22)
			transforms.append(Transform3D(Basis(Vector3.UP,rng.randf()*TAU).scaled(Vector3.ONE*size),_position(m)))
	# Tiles, so off-screen woods are culled; from far off one tree in four is drawn, larger.
	var tiles := {} # [tile, species] -> transforms
	for index in transforms.size():
		var placed := transforms[index]
		var key := [Vector2i((Vector2(placed.origin.x,placed.origin.z)/TREE_TILE).floor()),index%Assets.POLYHAVEN_TREES.size()]
		if not tiles.has(key): tiles[key] = []
		tiles[key].append(placed)
	var distant := {}
	const TREE_NEAR_DIST := 550.0
	for key: Array in tiles:
		distant[key] = []
		for i in range(0,tiles[key].size(),4):
			distant[key].append(Transform3D(tiles[key][i].basis.scaled(Vector3.ONE*1.8),tiles[key][i].origin))
		var near := Scenery.layer(self,"WoodlandTreesNear_%d_%d_%d" % [key[0].x,key[0].y,key[1]],Assets.tree(key[1]).near,tiles[key],TREE_NEAR_DIST)
		near.visibility_range_end_margin = 60.0
		near.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		var full := Scenery.layer(self,"ApprovedWoodlandTrees_%d_%d_%d" % [key[0].x,key[0].y,key[1]],Assets.tree(key[1]).far,tiles[key],TREE_FULL_RANGE)
		full.visibility_range_begin = TREE_NEAR_DIST
		full.visibility_range_begin_margin = 60.0
		# No tree shadows: tens of thousands of them, redrawn per shadow cascade, were most of the frame (playtest 2026-11-28).
		full.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	_far_layers("ApprovedWoodlandTrees","distant",func(index: int): return Assets.tree(index).distant,distant,0.0,TREE_FULL_RANGE)

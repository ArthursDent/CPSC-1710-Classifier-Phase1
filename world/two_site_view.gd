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
# Vertex-coloured ground that can be cut open over trenches and bunkers.
const GROUND_SHADER := """shader_type spatial;
varying vec3 v_vertex;
varying vec3 v_normal;
uniform float height_low = 0.0;
uniform float height_span = 1.0;
void vertex() {
	v_vertex = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
	v_normal = (MODEL_MATRIX * vec4(NORMAL, 0.0)).xyz;
}
void fragment() {
	// Map-style relief so ridges read from the high RTS camera: a fixed low north-west sun plus lighter high ground.
	vec3 n = normalize(v_normal);
	float shade = 1.0 + 2.2 * (dot(n, normalize(vec3(-1.0, 1.0, -1.0))) - 0.57735);
	float high = clamp((v_vertex.y - height_low) / height_span, 0.0, 1.0);
	ALBEDO = COLOR.rgb * clamp(shade, 0.45, 1.5) * (0.9 + 0.3 * high);
	ROUGHNESS = 1.0;
}
"""
var ground_material: ShaderMaterial
const METRES_PER_UNIT := 4000.0/960.0
const SHIFT := Map.TRANSLATION
const GRID_M := 20.0
const GROUND_COLORS := {"Open": Color(0.32,0.39,0.22), "Woods": Color(0.18,0.29,0.14), "Hills": Color(0.43,0.44,0.27), "Mountain": Color(0.43,0.41,0.36), "River": Color(0.27,0.24,0.18)} # River: a fronts ravine
var tree_positions := PackedVector2Array()
var rock_positions := PackedVector2Array() # Metres, like tree_positions.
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
	capture_visuals.clear()
	active_site = str(game.map_site_id)
	var definition: Dictionary = Map.definition()
	var layout: Dictionary = definition.layout
	_build_ground(layout,definition.placement)
	_build_references(layout,str(game.get("map_template")) == "fronts")
	_build_trees(layout)
	_build_rocks()
	if str(game.get("map_template")) != "fronts": _build_hub_links()

func _position(m: Vector2, lift := 0.0) -> Vector3:
	return Vector3(m.x,Map.height_at(m)+lift,m.y)

func _material(color: Color, unshaded := false) -> StandardMaterial3D:
	var material := StandardMaterial3D.new()
	material.albedo_color = color
	material.roughness = 1.0
	material.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED if unshaded else BaseMaterial3D.SHADING_MODE_PER_PIXEL
	return material

# The regular grid is augmented at every hill crest and mountain edge. This
# preserves the exact 15m peaks and prevents triangles spanning an entire outcrop.
func _axes(layout: Dictionary, placement: Dictionary) -> Array:
	var xs: Array[float] = []
	var zs: Array[float] = []
	var extent := Map.BOUNDS.size*METRES_PER_UNIT
	for i in range(roundi(extent.x/GRID_M)+1): xs.append(i*GRID_M)
	for i in range(roundi(extent.y/GRID_M)+1): zs.append(i*GRID_M)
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
			# Canonical extents are [xmin,ymin,xmax,ymax].
			for edge in [float(extent[0])+SHIFT.x,float(extent[2])+SHIFT.x]:
				for offset in [-1.0,0.0,1.0]: xs.append(clampf(edge+offset,0,Map.BOUNDS.size.x*METRES_PER_UNIT))
			for edge in [float(extent[1])+SHIFT.y,float(extent[3])+SHIFT.y]:
				for offset in [-1.0,0.0,1.0]: zs.append(clampf(edge+offset,0,Map.BOUNDS.size.y*METRES_PER_UNIT))
		for child in value.values(): _collect_edges(child,xs,zs)
	elif value is Array:
		for child in value: _collect_edges(child,xs,zs)

func _build_ground(layout: Dictionary, placement: Dictionary) -> void:
	var axes := _axes(layout,placement)
	var xs: Array = axes[0]
	var zs: Array = axes[1]
	var vertices := PackedVector3Array()
	var colors := PackedColorArray()
	var indices := PackedInt32Array()
	for z in zs:
		for x in xs:
			var m := Vector2(x,z)
			vertices.append(_position(m))
			colors.append(GROUND_COLORS.get(Map.terrain_at(m/METRES_PER_UNIT),GROUND_COLORS.Open))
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
	var shader := Shader.new()
	shader.code = GROUND_SHADER.replace(Openings.MARK,Openings.CODE)
	ground_material = ShaderMaterial.new()
	ground_material.shader = shader
	var low := INF
	var high := -INF
	for v in vertices:
		low = minf(low,v.y)
		high = maxf(high,v.y)
	ground_material.set_shader_parameter("height_low",low)
	ground_material.set_shader_parameter("height_span",maxf(high-low,1.0))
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
		_label(id+"Label",id.replace("_"," ").capitalize()+ (" • ACTIVE" if selected else " • reference"),center+Vector2(0,-340),color)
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

# The legacy map's boulders, ridge outcrops and cliffs on the six large central mountains (user, 2026-11-27).
# Render-only: movement, cover and picking still come from the map definition.
const ROCK_SPACING := 30.0 # Metres between candidates.
const ROCK_CLEAR := 45.0 # Metres kept bare around a resource spot.
func _build_rocks() -> void:
	var rng := RandomNumberGenerator.new()
	rng.seed = 8251127
	var placement: Dictionary = Map.definition().placement
	var minerals: Array = placement.neutral_nodes.duplicate()
	for pair: Array in placement.starting_rare_earth_relocation_option.edge_outcrops_by_site.values(): minerals.append_array(pair)
	var clear: Array = minerals.map(func(node): return Map.point(node.position_m)*METRES_PER_UNIT)
	var infos: Array = []
	for i in Scenery.ROCKS.size(): infos.append(Scenery.rock_meshes(Scenery.ROCKS[i]))
	for i in Ridge.VARIANTS: infos.append(Ridge.meshes(i))
	for i in Ridge.VARIANTS: infos.append(Assets.pair("cliff_%02d" % (i+1)))
	var chunks := {} # [chunk, model] -> transforms, so each chunk can swap to the light mesh at distance.
	for outline: Array in Map.mountains():
		var box := Rect2(outline[0]*METRES_PER_UNIT,(outline[2]-outline[0])*METRES_PER_UNIT)
		if box.size.x < 500.0: continue # The small Rare Earth outcrops stay bare.
		var inner := box.grow(-24.0) # No silhouette reaches over drivable ground.
		for row in int(inner.size.y/ROCK_SPACING):
			for column in int(inner.size.x/ROCK_SPACING):
				var m := inner.position+(Vector2(column,row)+Vector2(rng.randf(),rng.randf()))*ROCK_SPACING
				var roll := rng.randf()
				if roll > 0.55 or clear.any(func(at): return at.distance_to(m) < ROCK_CLEAR): continue
				var shape := rng.randi()%4
				var yaw := rng.randf()*TAU
				var size := rng.randf_range(8.0,22.0)
				var index: int = shape # Mostly boulders, some ridge outcrops, a few cliffs.
				if roll < 0.08: index = Scenery.ROCKS.size()+Ridge.VARIANTS+shape
				elif roll < 0.22: index = Scenery.ROCKS.size()+shape
				var placed := Ridge.transform(m,size*1.9,yaw,infos[index].extent,Map.height_at)
				if index < Scenery.ROCKS.size():
					placed = Transform3D(Basis(Vector3.UP,yaw).scaled(Vector3.ONE*size/infos[index].extent),_position(m,-size*0.08))
				var key := [Vector2i((m/Scenery.COVER_CHUNK).floor()),index]
				if not chunks.has(key): chunks[key] = []
				chunks[key].append(placed)
				rock_positions.append(m)
	for key: Array in chunks:
		var name_ := "MountainRocks_%d_%d_%d" % [key[0].x,key[0].y,key[1]]
		var near := Scenery.layer(self,name_+"_near",infos[key[1]].near,chunks[key],Scenery.ROCK_NEAR_RANGE)
		near.visibility_range_end_margin = 60.0
		var far := Scenery.layer(self,name_+"_far",infos[key[1]].far,chunks[key],Scenery.ROCK_RANGE)
		far.visibility_range_begin = Scenery.ROCK_NEAR_RANGE
		far.visibility_range_begin_margin = 60.0
		far.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF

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
	# The drawn woods: one tree to about 400 square metres.
	for outline: Array in Map.wood_outlines():
		var box := Rect2(Map.point(outline[0])*METRES_PER_UNIT,Vector2.ZERO)
		for vertex: Array in outline: box = box.expand(Map.point(vertex)*METRES_PER_UNIT)
		for i in int(box.get_area()/400.0):
			var m := box.position+Vector2(rng.randf(),rng.randf())*box.size
			if Map.terrain_at(m/METRES_PER_UNIT) != "Woods": continue
			tree_positions.append(m)
			var size := rng.randf_range(13,22)
			transforms.append(Transform3D(Basis(Vector3.UP,rng.randf()*TAU).scaled(Vector3.ONE*size),_position(m)))
	var instances := MultiMeshInstance3D.new()
	instances.name = "ApprovedWoodlandTrees"
	var multimesh := MultiMesh.new()
	multimesh.transform_format = MultiMesh.TRANSFORM_3D
	multimesh.mesh = Assets.tree(4).far
	multimesh.instance_count = transforms.size()
	for i in transforms.size(): multimesh.set_instance_transform(i,transforms[i])
	instances.multimesh = multimesh
	# No tree shadows: tens of thousands of them, redrawn per shadow cascade, were most of the frame (playtest 2026-11-28).
	instances.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	add_child(instances)

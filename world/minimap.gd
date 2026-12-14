extends Control

const Map = preload("res://shared/two_site_map.gd")
const World := preload("res://shared/world.gd")
const MAP_PIXELS := Vector2i(144,243)
const SURFACE_COLORS := [
	Color("#465647"), # Meadow: quiet enough for unit markers to stand out.
	Color("#928269"), # Gravel road
	Color("#747d7a"), # Mountain rock
	Color("#263c31"), # Forest floor
	Color("#467a91"), # Riverbed
]
const PANEL_COLOR := Color("#222929")
const FRAME_COLOR := Color("#626c68")
const FRIEND_COLOR := Color("#69dfd0")
const ENEMY_COLOR := Color("#ff8270")
const BUILDING_COLOR := Color("#f0d47a")
const VIEW_COLOR := Color("#f4f2da")
const MARKER_EDGE := Color("#101a19")
const MUTED := Color("#aeb8b0")

var world: Node
var terrain_texture: ImageTexture
var _view_outline := PackedVector2Array()
var _refresh_elapsed := 0.0

# A square in the bottom-right corner of the HUD, at the right end of the bottom bar
# (user, 2026-11-14); the command bar and status footer stop short of it. The theatre
# keeps its true 4:6.75 aspect inside the square.
const SIZE := 168.0
const MARGIN := 8.0 # From the window's right and bottom edges.

func configure(owner: Node) -> Control:
	world = owner
	name = "WorldMinimap"
	set_anchors_preset(Control.PRESET_BOTTOM_RIGHT)
	offset_left = -MARGIN-SIZE
	offset_top = -MARGIN-SIZE
	offset_right = -MARGIN
	offset_bottom = -MARGIN
	mouse_filter = Control.MOUSE_FILTER_STOP
	focus_mode = Control.FOCUS_NONE
	texture_filter = CanvasItem.TEXTURE_FILTER_LINEAR
	tooltip_text = "Theatre map · click to move the camera\nCyan circles: friendly units · white ring: selected\nRed diamonds: visible enemies · gold squares: buildings\nWhite outline: camera view · north is up"
	return self

func _ready() -> void:
	_bake_terrain_texture()

func _process(delta: float) -> void:
	_refresh_elapsed += delta
	if _refresh_elapsed < 0.2:
		return
	_refresh_elapsed = 0.0
	_view_outline = camera_outline()
	queue_redraw()

func _bake_terrain_texture() -> void:
	if Map.enabled:
		var pixels := Vector2i(roundi(192.0*World.BOUNDS.size.x/World.BOUNDS.size.y),192) # The map's own shape.
		var image := Image.create(pixels.x,pixels.y,false,Image.FORMAT_RGBA8)
		var colors := {"Open":SURFACE_COLORS[0],"Hills":Color("#68744f"),"Woods":SURFACE_COLORS[3],"Mountain":SURFACE_COLORS[2],"Road":SURFACE_COLORS[1]}
		for y in pixels.y:
			for x in pixels.x:
				image.set_pixel(x,y,colors.get(World.terrain_at(Vector2(x+0.5,y+0.5)/Vector2(pixels)*World.BOUNDS.size),SURFACE_COLORS[0]))
		terrain_texture = ImageTexture.create_from_image(image)
		queue_redraw()
		return
	var terrain := world.get("terrain") as Terrain3D
	if terrain == null or terrain.data == null:
		push_error("World minimap requires the baked Terrain3D data.")
		return
	var image := Image.create(MAP_PIXELS.x,MAP_PIXELS.y,false,Image.FORMAT_RGBA8)
	for y in MAP_PIXELS.y:
		for x in MAP_PIXELS.x:
			var point := World.BOUNDS.position+Vector2(
				(float(x)+0.5)/MAP_PIXELS.x*World.BOUNDS.size.x,
				(float(y)+0.5)/MAP_PIXELS.y*World.BOUNDS.size.y)
			var sample := World.to_world3(point)
			var layers: Vector3 = terrain.data.get_texture_id(sample)
			if not layers.is_finite():
				push_error("World minimap found a missing baked terrain sample at %s." % point)
				return
			var base_id := clampi(roundi(layers.x),0,SURFACE_COLORS.size()-1)
			var overlay_id := clampi(roundi(layers.y),0,SURFACE_COLORS.size()-1)
			var base_color: Color = SURFACE_COLORS[base_id]
			var overlay_color: Color = SURFACE_COLORS[overlay_id]
			var surface := base_color.lerp(overlay_color,clampf(layers.z,0.0,1.0))
			var tint: Color = terrain.data.get_color(sample)
			image.set_pixel(x,y,Color(surface.r*tint.r,surface.g*tint.g,surface.b*tint.b,1.0))
	terrain_texture = ImageTexture.create_from_image(image)
	queue_redraw()

func _map_rect() -> Rect2:
	var aspect := World.BOUNDS.size.x/World.BOUNDS.size.y
	var available := size-Vector2(12.0,12.0)
	var map_size := Vector2(minf(available.x,available.y*aspect),0.0)
	map_size.y = map_size.x/aspect
	return Rect2((size-map_size)*0.5,map_size)

func theatre_to_local(point: Vector2) -> Vector2:
	var rect := _map_rect()
	var normalized := (point-World.BOUNDS.position)/World.BOUNDS.size
	return rect.position+normalized*rect.size

func local_to_theatre(point: Vector2) -> Vector2:
	var rect := _map_rect()
	var normalized := (point-rect.position)/rect.size
	normalized = Vector2(clampf(normalized.x,0.0,1.0),clampf(normalized.y,0.0,1.0))
	return World.BOUNDS.position+normalized*World.BOUNDS.size

func friendly_positions() -> Array[Dictionary]:
	var result: Array[Dictionary] = []
	var forces: Variant = world.get("forces")
	for unit: Dictionary in world.player_units().values():
		result.append({"id":unit.id,"position":unit.position})
	return result

func visible_enemy_positions() -> Array[Dictionary]:
	if Map.enabled and world.player_side() == "red": return []
	var result: Array[Dictionary] = []
	var forces: Variant = world.get("forces")
	var visible: Dictionary = forces.get("_visible")
	var enemies: Dictionary = forces.get("_enemies")
	if "spectator_mode" in world and world.spectator_mode:
		for enemy: Dictionary in enemies.values(): result.append({"id":enemy.id,"position":enemy.position})
		return result
	for id: String in visible:
		if not enemies.has(id):
			continue
		var contact: Dictionary = visible[id]
		result.append({"id":id,"position":contact.position})
	return result

func building_positions() -> Array[Vector2]:
	var result: Array[Vector2] = []
	var forces: Variant = world.get("forces")
	var buildings: Dictionary = world.all_buildings()
	for id: String in buildings:
		var building: Dictionary = buildings[id]
		if building.hp > 0.0:
			result.append(building.position)
	return result

func camera_outline() -> PackedVector2Array:
	var viewport_size: Vector2 = world.get_viewport().get_visible_rect().size
	var cam: Camera3D = world.get("camera")
	var cam_xz := Vector2(cam.position.x,cam.position.z) if cam != null else Vector2.ZERO
	var max_reach := minf(cam.far*0.85,3200.0) if cam != null else 3200.0
	var outline := PackedVector2Array()
	for screen_point: Vector2 in [
		Vector2.ZERO,Vector2(viewport_size.x,0.0),viewport_size,Vector2(0.0,viewport_size.y)
	]:
		var point: Variant = world.call("screen_to_theatre",screen_point)
		if point == null and cam != null:
			# Low-angle horizon views aim top corners into the sky; project along the horizontal ray to max_reach.
			var dir3 := cam.project_ray_normal(screen_point)
			var dir2 := Vector2(dir3.x,dir3.z)
			if dir2.length_squared() < 0.0001:
				return PackedVector2Array()
			point = World.from_metres(cam_xz+dir2.normalized()*max_reach)
		elif point != null and cam != null:
			var hit_m := World.to_metres(point)
			if cam_xz.distance_to(hit_m) > max_reach:
				point = World.from_metres(cam_xz+(hit_m-cam_xz).normalized()*max_reach)
		if point == null:
			return PackedVector2Array()
		outline.append(point)
	var bounds := PackedVector2Array([
		World.BOUNDS.position,
		Vector2(World.BOUNDS.end.x,World.BOUNDS.position.y),
		World.BOUNDS.end,
		Vector2(World.BOUNDS.position.x,World.BOUNDS.end.y),
	])
	var intersections := Geometry2D.intersect_polygons(outline,bounds)
	return intersections[0] if not intersections.is_empty() else PackedVector2Array()

func _draw() -> void:
	draw_rect(Rect2(Vector2.ZERO,size),PANEL_COLOR,true)
	var rect := _map_rect()
	if terrain_texture != null:
		draw_texture_rect(terrain_texture,rect,false)
	# District seams are geographic guides, independent of fog and ownership.
	for fraction in ([] if Map.enabled else [1.0/3.0,2.0/3.0]):
		var y: float = rect.position.y+rect.size.y*fraction
		draw_line(Vector2(rect.position.x,y),Vector2(rect.end.x,y),Color(0.8,0.85,0.8,0.16),1)
	var converted := PackedVector2Array()
	for point: Vector2 in _view_outline:
		converted.append(theatre_to_local(point))
	if converted.size() >= 3:
		draw_colored_polygon(converted,Color(VIEW_COLOR,0.06))
		converted.append(converted[0])
		draw_polyline(converted,MARKER_EDGE,3.5,true)
		draw_polyline(converted,VIEW_COLOR,1.5,true)
	var oil = world.production_view.production.oil
	for reservoir: Dictionary in oil.reservoirs:
		if reservoir.known or world.spectator_mode: _draw_marker(reservoir.position,Color("#e3b35f"),3.2)
	for cell: Vector2i in oil.pipes:
		for direction: Vector2i in [Vector2i.RIGHT,Vector2i.DOWN]:
			if oil.pipes.has(cell+direction):
				draw_line(theatre_to_local(oil.centre(cell)),theatre_to_local(oil.centre(cell+direction)),Color("#d4af75"),1.5)
	if world.commander != null:
		var red_oil = world.commander.red_production.oil
		var revealers: Dictionary = world.revealers()
		for cell: Vector2i in red_oil.pipes:
			if not world.oil_view.enemy_pipe_visible(cell,revealers): continue
			for direction: Vector2i in [Vector2i.RIGHT,Vector2i.DOWN]:
				if red_oil.pipes.has(cell+direction) and world.oil_view.enemy_pipe_visible(cell+direction,revealers):
					draw_line(theatre_to_local(oil.centre(cell)),theatre_to_local(oil.centre(cell+direction)),ENEMY_COLOR,1.5)
	for unit: Dictionary in friendly_positions():
		_draw_marker(unit.position,FRIEND_COLOR,2.4)
		if unit.id in world.selected_group and World.BOUNDS.has_point(unit.position):
			draw_arc(theatre_to_local(unit.position),4.2,0,TAU,20,VIEW_COLOR,1,true)
	for contact: Dictionary in visible_enemy_positions():
		if World.BOUNDS.has_point(contact.position):
			_draw_enemy(theatre_to_local(contact.position))
	for report: Dictionary in world.forces.ew_reports.values()+world.forces.radar_reports[world.player_side()].values():
		var radius: float = float(report.radius)/World.BOUNDS.size.x*rect.size.x
		draw_arc(theatre_to_local(report.position),maxf(3,radius),0,TAU,32,Color("#dfabed"),1.5)
	if Map.enabled and "capture_points" in world and world.capture_points != null:
		for point: Dictionary in world.capture_points.points:
			var color := Color("#f2e6a7")
			if point.owner == "blue": color = FRIEND_COLOR
			elif point.owner == "red": color = ENEMY_COLOR
			_draw_marker(point.position,color,4.0)
	for position: Vector2 in building_positions():
		if World.BOUNDS.has_point(position):
			var at := theatre_to_local(position)
			draw_rect(Rect2(at-Vector2(3.5,3.5),Vector2(7.0,7.0)),MARKER_EDGE,true)
			draw_rect(Rect2(at-Vector2(2.5,2.5),Vector2(5.0,5.0)),BUILDING_COLOR,true)
	draw_rect(rect,FRAME_COLOR,false,1.2)
	draw_rect(Rect2(Vector2.ZERO,size),FRAME_COLOR,false,1.0)
	_draw_north()

func _draw_enemy(at: Vector2) -> void:
	var diamond := PackedVector2Array([at+Vector2(0,-3.4),at+Vector2(3.4,0),at+Vector2(0,3.4),at+Vector2(-3.4,0)])
	draw_colored_polygon(diamond,ENEMY_COLOR)
	diamond.append(diamond[0])
	draw_polyline(diamond,MARKER_EDGE,1.2,true)

func _draw_north() -> void:
	var font := get_theme_default_font()
	# Use the side gutters; the map itself keeps its full height and true aspect.
	draw_string(font,Vector2(13,19),"N",HORIZONTAL_ALIGNMENT_LEFT,-1,11,VIEW_COLOR)
	draw_line(Vector2(17,26),Vector2(17,40),MUTED,1.5,true)
	draw_colored_polygon(PackedVector2Array([Vector2(17,24),Vector2(13,30),Vector2(21,30)]),VIEW_COLOR)

func _draw_marker(position: Vector2, color: Color, radius: float) -> void:
	if World.BOUNDS.has_point(position):
		draw_circle(theatre_to_local(position),radius+1,MARKER_EDGE)
		draw_circle(theatre_to_local(position),radius,color)

func _gui_input(event: InputEvent) -> void:
	if event is InputEventMouseButton and event.button_index == MOUSE_BUTTON_LEFT and event.pressed:
		if _map_rect().has_point(event.position):
			if world.has_method("exit_unit_view"): world.call("exit_unit_view",false)
			world.set("focus",World.to_metres(local_to_theatre(event.position)))
			world.call("_update_camera")
		accept_event()
	elif event is InputEventMouseButton and event.button_index == MOUSE_BUTTON_RIGHT and event.pressed:
		# Right-click on the minimap sends the selected units there (the camera stays put).
		if _map_rect().has_point(event.position) and not world.get("spectator_mode"):
			world.call("order_to_point",local_to_theatre(event.position))
		accept_event()
	elif event is InputEventMouseButton and event.button_index == MOUSE_BUTTON_RIGHT:
		accept_event()

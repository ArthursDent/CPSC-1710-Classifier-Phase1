extends RefCounted
const Map := preload("res://shared/two_site_map.gd")

# World polygons are shared by rendering, terrain queries and vehicle routing.
const DEFAULT_RIVERS := [
	[Vector2(153,388),Vector2(174,382),Vector2(247,404),Vector2(302,438),
	Vector2(360,451),Vector2(425,437),Vector2(492,447),Vector2(559,472),
	Vector2(626,473),Vector2(701,447),Vector2(768,445),Vector2(849,469),
	Vector2(914,462),Vector2(960,438),Vector2(960,461),Vector2(920,482),
	Vector2(847,490),Vector2(763,466),Vector2(708,467),Vector2(633,496),
	Vector2(552,495),Vector2(488,466),Vector2(429,458),Vector2(358,470),
	Vector2(293,454),Vector2(239,418),Vector2(173,396)],
	[Vector2(490,539.9),Vector2(504,515),Vector2(536,499),Vector2(553,475),
	Vector2(565,483),Vector2(545,508),Vector2(517,527),Vector2(513,539.9)]
]
const DEFAULT_MOUNTAINS := [
	[Vector2(365,0),Vector2(690,0),Vector2(682,19),Vector2(666,24),Vector2(653,36),
	Vector2(644,58),Vector2(628,53),Vector2(618,74),Vector2(599,61),Vector2(587,89),
	Vector2(569,84),Vector2(552,113),Vector2(534,94),Vector2(518,104),Vector2(499,117),
	Vector2(481,96),Vector2(468,102),Vector2(458,72),Vector2(441,75),Vector2(427,61),
	Vector2(414,40),Vector2(398,45),Vector2(382,31),Vector2(371,16)],
	[Vector2(748,539.9),Vector2(762,521),Vector2(779,524),Vector2(796,509),Vector2(813,515),
	Vector2(828,498),Vector2(846,509),Vector2(866,499),Vector2(887,492),Vector2(905,503),
	Vector2(924,497),Vector2(944,479),Vector2(960,476),Vector2(960,539.9)],
	# North-west ridge, east of the x = 120 corridor so the district link stays open.
	[Vector2(170,0),Vector2(318,0),Vector2(310,18),Vector2(296,23),Vector2(283,37),
	Vector2(271,34),Vector2(260,55),Vector2(244,44),Vector2(229,51),Vector2(211,63),
	Vector2(197,46),Vector2(184,42),Vector2(173,21)],
	# North-east ridge, clear of Eastgate and the road's north-east run.
	[Vector2(735,0),Vector2(960,0),Vector2(960,58),Vector2(942,61),Vector2(924,73),
	Vector2(906,57),Vector2(888,60),Vector2(869,71),Vector2(851,79),Vector2(832,61),
	Vector2(812,56),Vector2(795,69),Vector2(777,63),Vector2(761,43),Vector2(746,24)]
]
# Rolling hills (user request, 2026-11-14): passable by every unit, slower to cross, and a
# lookout. Units on a hill see farther; a hill between two units that are both off it blocks
# their line of sight. The 3D terrain raises the same polygons (tools/bake_world_terrain.gd).
const DEFAULT_HILLS := [
	# West, north of the road above Westhaven: multi-spur E-W ridge massif.
	[Vector2(112,130),Vector2(142,119),Vector2(168,104),Vector2(198,113),Vector2(236,108),
	Vector2(266,125),Vector2(298,136),Vector2(304,158),Vector2(314,182),Vector2(294,199),
	Vector2(278,216),Vector2(246,214),Vector2(214,228),Vector2(182,216),Vector2(150,214),
	Vector2(131,196),Vector2(112,176),Vector2(118,154)],
	# Centre-south, between the deposits and Birch Ferry.
	[Vector2(396,302),Vector2(424,294),Vector2(452,280),Vector2(486,289),Vector2(522,288),
	Vector2(544,306),Vector2(562,322),Vector2(552,343),Vector2(548,364),Vector2(521,369),
	Vector2(494,382),Vector2(462,371),Vector2(430,374),Vector2(413,356),Vector2(396,340),
	Vector2(403,321)],
	# North of the road beside the Stonecross garrison.
	[Vector2(610,128),Vector2(639,119),Vector2(668,104),Vector2(699,114),Vector2(732,114),
	Vector2(751,131),Vector2(770,146),Vector2(759,165),Vector2(752,184),Vector2(724,183),
	Vector2(696,192),Vector2(668,182),Vector2(638,180),Vector2(619,156)],
	# South-east, above the south-eastern grove.
	[Vector2(716,304),Vector2(748,297),Vector2(778,284),Vector2(814,294),Vector2(852,296),
	Vector2(871,315),Vector2(888,332),Vector2(876,350),Vector2(868,368),Vector2(834,369),
	Vector2(800,378),Vector2(768,365),Vector2(736,360),Vector2(724,332)]
]
const HILL_HEIGHT := 70.0 # Metres at the crest (visual relief, used by the terrain bake).
const HILL_LOOKOUT := 0.12 # Hill strength above which a unit counts as standing on high ground.
# The hills in use: the drawn map, or a seeded layout for one headless match (shared/terrain_seed.gd).
static var HILLS: Array = DEFAULT_HILLS.duplicate(true)
static var RIVERS: Array = DEFAULT_RIVERS.duplicate(true)
static var MOUNTAINS: Array = DEFAULT_MOUNTAINS.duplicate(true)
static var _hill_boxes: Array[Rect2] = []
static var _hill_radius: Array[float] = [] # Edge distance at each hill's centre: the dome's half-width.

static var _bounds: Array[Rect2] = []

# Bounding boxes reject distant points first. Godot 4.7's is_point_in_polygon
# reports isolated false positives far outside a polygon (e.g. (160.0552,59.41194)
# inside the small southern river), which stalled vehicles at zero speed.
static func _box(polygon: Array) -> Rect2:
	var box := Rect2(polygon[0],Vector2.ZERO)
	for vertex: Vector2 in polygon:
		box = box.expand(vertex)
	return box

static func _inside(point: Vector2, polygon: Array, index: int) -> bool:
	if _bounds.is_empty():
		for shape: Array in RIVERS+MOUNTAINS:
			_bounds.append(_box(shape))
	return _bounds[index].has_point(point) and Geometry2D.is_point_in_polygon(point,polygon)

static func set_hills(shapes: Array) -> void:
	HILLS = shapes
	_hill_boxes.clear() # Rebuilt from the new shapes on the next query.
	_hill_radius.clear()

static func set_obstacles(rivers: Array, mountains: Array) -> void:
	RIVERS = rivers
	MOUNTAINS = mountains
	_bounds.clear()

# 0 off the hills, rising smoothly like a dome to 1 at a hill's centre.
static func hill_strength(point: Vector2) -> float:
	if Map.enabled: return Map.hill_strength(point)
	if _hill_boxes.is_empty():
		for shape: Array in HILLS:
			_hill_boxes.append(_box(shape))
			var centre := Vector2.ZERO
			for vertex: Vector2 in shape:
				centre += vertex
			centre /= shape.size()
			var inner := INF
			for k in shape.size():
				inner = minf(inner,centre.distance_to(Geometry2D.get_closest_point_to_segment(centre,shape[k],shape[(k+1)%shape.size()])))
			_hill_radius.append(inner)
	var best := 0.0
	for i in HILLS.size():
		if not _hill_boxes[i].has_point(point) or not Geometry2D.is_point_in_polygon(point,HILLS[i]):
			continue
		var edge := INF
		var polygon: Array = HILLS[i]
		for k in polygon.size():
			edge = minf(edge,point.distance_to(Geometry2D.get_closest_point_to_segment(point,polygon[k],polygon[(k+1)%polygon.size()])))
		best = maxf(best,smoothstep(0.0,1.0,minf(edge/_hill_radius[i],1.0)))
	return best

static func on_hill(point: Vector2) -> bool:
	return hill_strength(point) > HILL_LOOKOUT

# True when the straight line between two points runs through a hill that neither end stands on.
static func hill_blocks(a: Vector2, b: Vector2) -> bool:
	if on_hill(a) or on_hill(b):
		return false
	var length := a.distance_to(b)
	var steps := ceili(length/6.0)
	for i in range(1,steps):
		if hill_strength(a.lerp(b,float(i)/steps)) > 0.5:
			return true
	return false

static func kind_at(point: Vector2) -> String:
	if Map.enabled: return Map.kind_at(point)
	for i in RIVERS.size():
		if _inside(point,RIVERS[i],i):
			return "River"
	for i in MOUNTAINS.size():
		if _inside(point,MOUNTAINS[i],RIVERS.size()+i):
			return "Mountain"
	return ""

extends RefCounted

const Field := preload("res://campaign/battlefield.gd")
const Landforms := preload("res://shared/landforms.gd")
const CAIRN_PASS := Vector2(498,211)
const DISTRICTS := ["north","central","south"]
const NAMES := {"north":"Cairn Pass","central":"Stonecross","south":"Reedwater"}

# Each sheet spans 40 × 22.5 km. Shared seam vertices are expressed in local coordinates.
const BORDERS := {
	"north":[Vector2(626,0),Vector2(621,81),Vector2(565,140),Vector2(577,185),Vector2(517,248),Vector2(534,301),Vector2(509,345),Vector2(551,420),Vector2(541,475),Vector2(560,540)],
	"central":[Vector2(560,0),Vector2(579,58),Vector2(553,118),Vector2(555,184),Vector2(533,221),Vector2(566,274),Vector2(558,325),Vector2(604,365),Vector2(585,415),Vector2(617,455),Vector2(632,501),Vector2(640,540)],
	"south":[Vector2(640,0),Vector2(656,54),Vector2(623,112),Vector2(592,139),Vector2(604,202),Vector2(572,249),Vector2(601,295),Vector2(576,344),Vector2(514,395),Vector2(516,449),Vector2(478,498),Vector2(492,540)],
}
const DEFAULT_RIDGES := {
	"north":[
		[Vector2(154,0),Vector2(729,0),Vector2(720,34),Vector2(686,44),Vector2(651,65),Vector2(626,56),Vector2(607,61),Vector2(578,94),Vector2(549,121),Vector2(514,114),Vector2(481,124),Vector2(454,158),Vector2(427,182),Vector2(396,181),Vector2(369,194),Vector2(337,160),Vector2(318,159),Vector2(302,149),Vector2(279,118),Vector2(260,105),Vector2(234,94),Vector2(211,94),Vector2(185,44)],
		[Vector2(365,540),Vector2(374,496),Vector2(395,486),Vector2(414,464),Vector2(426,436),Vector2(438,414),Vector2(466,415),Vector2(491,403),Vector2(512,372),Vector2(530,347),Vector2(551,341),Vector2(568,326),Vector2(591,321),Vector2(609,307),Vector2(631,319),Vector2(648,320),Vector2(669,372),Vector2(649,402),Vector2(635,426),Vector2(651,449),Vector2(661,472),Vector2(674,508),Vector2(690,540)]
	],
	"south":[[Vector2(748,0),Vector2(960,0),Vector2(960,75),Vector2(936,79),Vector2(913,94),Vector2(897,76),Vector2(883,69),Vector2(856,88),Vector2(829,98),Vector2(811,78),Vector2(796,64),Vector2(779,63),Vector2(764,52)]]
}
const DEFAULT_WATER := {
	"north":[[Vector2(707,81),Vector2(764,91),Vector2(811,129),Vector2(868,141),Vector2(911,174),Vector2(960,181),Vector2(960,198),Vector2(902,188),Vector2(859,154),Vector2(803,143),Vector2(754,103)]],
	"south":[
		[Vector2(490,0),Vector2(513,0),Vector2(490,48),Vector2(521,94),Vector2(513,137),Vector2(550,180),Vector2(624,191),Vector2(664,230),Vector2(720,250),Vector2(788,237),Vector2(854,254),Vector2(907,233),Vector2(960,243),Vector2(960,268),Vector2(908,259),Vector2(855,281),Vector2(786,266),Vector2(718,281),Vector2(648,254),Vector2(612,215),Vector2(536,204),Vector2(489,145),Vector2(498,100),Vector2(465,49)],
		[Vector2(719,266),Vector2(748,308),Vector2(730,351),Vector2(765,396),Vector2(760,451),Vector2(793,490),Vector2(781,540),Vector2(754,540),Vector2(767,496),Vector2(736,459),Vector2(741,403),Vector2(707,355),Vector2(724,308),Vector2(699,275)]
	]
}
const DEFAULT_ROADS := {
	"north":[[Vector2(0,298),Vector2(184,263),Vector2(348,267),Vector2(497,209),Vector2(661,213),Vector2(822,190),Vector2(960,216)],[Vector2(110,0),Vector2(137,142),Vector2(184,263),Vector2(129,400),Vector2(120,540)]],
	"south":[[Vector2(0,338),Vector2(181,356),Vector2(338,316),Vector2(451,331),Vector2(522,285),Vector2(663,310)],[Vector2(120,0),Vector2(171,109),Vector2(208,207),Vector2(181,356),Vector2(127,436),Vector2(120,540)]]
}
const DEFAULT_WOODS := {
	"north":[Vector2(60,164),Vector2(199,200),Vector2(332,319),Vector2(409,343),Vector2(724,295),Vector2(813,358),Vector2(264,457)],
	"south":[Vector2(251,97),Vector2(351,144),Vector2(67,241),Vector2(321,426),Vector2(437,385),Vector2(596,435),Vector2(854,397)]
}
const DEFAULT_TOWNS := {
	"north":[{"name":"Alder Gate","pos":Vector2(185,262)},{"name":"Cairn Pass","pos":CAIRN_PASS},{"name":"Kestrel","pos":Vector2(824,190)}],
	"south":[{"name":"Fenford","pos":Vector2(173,353)},{"name":"Reedwater","pos":Vector2(443,325)},{"name":"Siltbank","pos":Vector2(660,311)},{"name":"Gannet","pos":Vector2(845,185)}]
}
const BELTS := {
	"north":[[Vector2(589,171),Vector2(578,192),Vector2(583,216),Vector2(570,235)],[Vector2(625,252),Vector2(601,264),Vector2(590,290)]],
	"south":[[Vector2(604,276),Vector2(613,294),Vector2(594,316),Vector2(599,336)],[Vector2(541,378),Vector2(525,400),Vector2(530,422)]]
}
static var _central := Field.new()
static var _graphs: Dictionary = {}
static var RIDGES: Dictionary = DEFAULT_RIDGES.duplicate(true)
static var WATER: Dictionary = DEFAULT_WATER.duplicate(true)
static var ROADS: Dictionary = DEFAULT_ROADS.duplicate(true)
static var WOODS: Dictionary = DEFAULT_WOODS.duplicate(true)
static var TOWNS: Dictionary = DEFAULT_TOWNS.duplicate(true)

static func border(id: String) -> PackedVector2Array:
	return PackedVector2Array(BORDERS.get(id,[]))

static func rivers(id: String) -> Array:
	return Landforms.RIVERS if id == "central" else WATER.get(id,[])

static func mountains(id: String) -> Array:
	return Landforms.MOUNTAINS if id == "central" else RIDGES.get(id,[])

static func roads(id: String) -> Array:
	return [Field.ROAD] if id == "central" else ROADS.get(id,[])

static func woods(id: String) -> Array:
	return Field.GROVES if id == "central" else WOODS.get(id,[])

static func towns(id: String) -> Array:
	return TOWNS.get(id,[])

static func terrain_at(id: String, point: Vector2) -> String:
	if id == "central":
		return Field.terrain_at(point)
	for polygon in rivers(id):
		if _inside(point,polygon):
			return "River"
	for polygon in mountains(id):
		if _inside(point,polygon):
			return "Mountain"
	for road in roads(id):
		for i in range(1,road.size()):
			var nearest := Geometry2D.get_closest_point_to_segment(point,road[i-1],road[i])
			if point.distance_to(nearest) <= Field.ROAD_HALF_WIDTH:
				return "Road"
	for grove:Vector2 in woods(id):
		if point.distance_to(grove) <= Field.WOODS_RADIUS:
			return "Woods"
	return "Open"

# Bounding box first: guards against Godot 4.7 point-in-polygon false positives
# far outside the polygon (see Landforms.kind_at).
static func _inside(point: Vector2, polygon: Array) -> bool:
	var box := Rect2(polygon[0],Vector2.ZERO)
	for vertex: Vector2 in polygon:
		box = box.expand(vertex)
	return box.has_point(point) and Geometry2D.is_point_in_polygon(point,polygon)

static func speed_factor(id: String, point: Vector2, kind: String) -> float:
	if id == "central":
		return Field.speed_factor(point,kind)
	match terrain_at(id,point):
		"River": return 0.42 if kind == "rifle" else 0.0
		"Mountain": return 0.55 if kind == "rifle" else 0.0
		"Woods": return 0.80 if kind == "rifle" else 0.55
		"Road": return 1.12 if kind == "rifle" else 1.35
	return 1.0

static func passable(id: String, point: Vector2, kind: String) -> bool:
	if not NAMES.has(id) or not point.is_finite() or not Field.BOUNDS.has_point(point):
		return false
	if id == "central":
		return Field.passable(point,kind)
	return kind == "rifle" or terrain_at(id,point) not in ["River","Mountain"]

# Use visibility edges between points just outside vehicle barriers. This keeps
# the exact riverbanks passable up to their edges, even inside a narrow pass.
static func _clear(id: String, a: Vector2, b: Vector2) -> bool:
	for polygon in rivers(id) + mountains(id):
		for i in polygon.size():
			if Geometry2D.segment_intersects_segment(a,b,polygon[i],polygon[(i+1)%polygon.size()]) != null:
				return false
	return true

static func _connect_visible(graph: AStar2D, id: String, at: Vector2) -> int:
	var index := graph.get_available_point_id()
	var previous := graph.get_point_ids()
	graph.add_point(index,at)
	for other in previous:
		if _clear(id,at,graph.get_point_position(other)):
			graph.connect_points(index,other)
	return index

static func _build_graph(id: String) -> AStar2D:
	var graph := AStar2D.new()
	for polygon in rivers(id) + mountains(id):
		for margin in Geometry2D.offset_polygon(polygon,2.0,Geometry2D.JOIN_MITER):
			for vertex: Vector2 in margin:
				if passable(id,vertex,"armored_car"):
					_connect_visible(graph,id,vertex)
	return graph

static func route(id: String, start: Vector2, target: Vector2, kind: String) -> PackedVector2Array:
	if not passable(id,start,kind) or not passable(id,target,kind):
		return PackedVector2Array()
	if id == "central":
		return _central.route(start,target,kind)
	if kind == "rifle" or _clear(id,start,target):
		return PackedVector2Array([target])
	if not _graphs.has(id):
		_graphs[id] = _build_graph(id)
	var graph: AStar2D = _graphs[id]
	var first := _connect_visible(graph,id,start)
	var last := _connect_visible(graph,id,target)
	var path := graph.get_point_path(first,last)
	graph.remove_point(last)
	graph.remove_point(first)
	return path.slice(1)

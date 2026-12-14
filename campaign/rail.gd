extends RefCounted

# Global rail graph, route validation/planning, construction sites, damage, and
# connectivity (planning/two-site-theatre.md, slices 4-7).
# Coordinates in node/section records stay in simulation map units (`Vector2`),
# while geometry limits (25 m section, 120 m curve radius, 4% max slope, 5 m
# rendering chords) are evaluated in metres via `World.METRES_PER_UNIT`.

const World = preload("res://shared/world.gd")
const Map = preload("res://shared/two_site_map.gd")
const Landforms = preload("res://shared/landforms.gd")
const Data = preload("res://campaign/production_data.gd")

const SECTION_LENGTH_M := 25.0
const MODULE_LENGTH_M := 5.0
const STATION_TRACK_HALF_M := 32.5 # 13 x 5 m modules covering the 64 m station yard.
const SNAP_RADIUS_M := 25.0
const END_SNAP_M := 9.0
const SLOPE_SAMPLE_M := 5.0
const DUBINS_STEP_M := 5.0
const HYBRID_STEP_M := 25.0
const HYBRID_HEADINGS := 32 # 11.25 deg/step -> 25 m / (TAU/32) = 127.32 m radius >= 120 m.
# A fixed search cap, never a clock: a time limit gave different routes on slower or busier machines.
# 300 covers short hill detours (about 70) and holds a hopeless search to roughly 0.1 s.
const HYBRID_MAX_POPS := 300
const WORK_REACH := 16.0 # Map units (~67 m) for a Bulldozer to build/rebuild a section.

var nodes := {} # id -> {"id", "position": Vector2, "station_id": String}
var sections := {} # id -> {"id", "a", "b", "points": PackedVector2Array, "length_m": float, "hp", "max_hp", "state": "site"|"operational"|"destroyed", "remaining": float, "attended": bool, "side": String, "site_id": String, "station_id": String, "rebuild": bool}
var stations := {} # building_id -> {"id", "position": Vector2, "axis": Vector2i, "side": String, "site_id": String, "node_a": String, "node_b": String, "section_ids": Array[String], "inventory": Dictionary, "purchase_remaining": float, "purchase_site_id": String}
var trains := {} # train_id -> train record Dictionary
var revision := 1
var _next_node := 1
var _next_section := 1
var _next_train := 1
var _next_wait := 1 # Order in which blocked trains first asked for track.

static func section_cost_gold() -> float:
	return float(Data.SETTINGS.get("rail_section_cost", 15.0))

static func section_cost_steel() -> int:
	return int(Data.SETTINGS.get("rail_section_steel", 1.0))

static func section_seconds() -> float:
	return maxf(0.1, float(Data.SETTINGS.get("rail_section_seconds", 5.0)))

static func section_health() -> float:
	return maxf(1.0, float(Data.SETTINGS.get("rail_section_health", 200.0)))

static func max_slope() -> float:
	return maxf(0.001, float(Data.SETTINGS.get("rail_max_slope_pct", 4.0)) * 0.01)

static func min_curve_m() -> float:
	return maxf(10.0, float(Data.SETTINGS.get("rail_min_curve_m", 120.0)))

const PASSENGER_BOXCARS := 2.0

static func train_cost_gold() -> float:
	return float(Data.SETTINGS.get("train_cost_gold", 200.0))

static func train_cost_steel() -> int:
	return int(Data.SETTINGS.get("train_cost_steel", 20.0))

static func train_seconds() -> float:
	return maxf(0.1, float(Data.SETTINGS.get("train_seconds", 30.0)))

static func train_health() -> float:
	return maxf(1.0, float(Data.SETTINGS.get("train_health", 1000.0)))

static func train_boxcars() -> float:
	return maxf(1.0, float(Data.SETTINGS.get("train_boxcars", 20.0)))

static func train_speed_mps() -> float:
	return maxf(1.0, float(Data.SETTINGS.get("train_speed_mps", 81.6667)))

static func train_fuel_scale() -> float:
	return maxf(0.0, float(Data.SETTINGS.get("train_fuel_scale", 5.0)))

# Exact station footprint in map units around its track-centreline origin.
# Unrotated (`axis == Vector2i.DOWN`, N-S track): GLB X -10..+24 m, Z -32..+32 m.
# Rotated (`axis == Vector2i.RIGHT`, E-W track, +90 deg Y): X -32..+32 m, Z -24..+10 m.
static func station_rect(at: Vector2, axis := Vector2i.DOWN) -> Rect2:
	var m := World.METRES_PER_UNIT
	if axis == Vector2i.RIGHT:
		return Rect2(at + Vector2(-32.0, -24.0) / m, Vector2(64.0, 34.0) / m)
	return Rect2(at + Vector2(-10.0, -32.0) / m, Vector2(34.0, 64.0) / m)

static func station_axis_dir(axis: Vector2i) -> Vector2:
	return Vector2(1.0, 0.0) if axis == Vector2i.RIGHT else Vector2(0.0, 1.0)

static func default_inventory() -> Dictionary:
	return {"gold": 0, "steel": 0, "semiconductor_chips": 0, "fuel": 0, "advanced_munitions": 0}

const UAV_GOODS: Array[String] = ["uas_small_isr", "uas_small_attack", "uas_medium_isr", "uas_medium_attack", "uas_large_isr", "uas_large_attack"]
const CARGO_GOODS: Array[String] = ["gold", "fuel", "steel", "semiconductor_chips", "advanced_munitions",
	"ammo_bullets", "ammo_shells", "ammo_rockets",
	"uas_small_isr", "uas_small_attack", "uas_medium_isr", "uas_medium_attack", "uas_large_isr", "uas_large_attack"]
const CARGO_LABELS := {
	"gold": "Gold",
	"fuel": "Fuel",
	"steel": "Steel",
	"semiconductor_chips": "Chips",
	"advanced_munitions": "Munitions",
	"ammo_bullets": "Bullets",
	"ammo_shells": "Shells",
	"ammo_rockets": "Rockets",
	"uas_small_isr": "Small ISR",
	"uas_small_attack": "Small Attack",
	"uas_medium_isr": "Medium ISR",
	"uas_medium_attack": "Medium Attack",
	"uas_large_isr": "Large ISR",
	"uas_large_attack": "Large Attack",
}
const CARGO_EPS := 0.00001
const CARGO_HANDOFF_MARGIN := 12.0 # Map units outside a building footprint for Cargo Truck load/unload.

static func cargo_truck_boxcars() -> float:
	return maxf(0.1, float(Data.SETTINGS.get("cargo_truck_boxcars", 5.0)))

static func cargo_handling_seconds() -> float:
	return maxf(0.1, float(Data.SETTINGS.get("cargo_handling_seconds", 10.0)))

static func boxcar_capacity(good: String) -> float:
	if good in UAV_GOODS: # "uas_<size>_<role>"
		var size := good.get_slice("_", 1)
		return maxf(0.01, float(Data.SETTINGS.get("boxcar_uav_" + size, Data.DEFAULT_SETTINGS["boxcar_uav_" + size])))
	match good:
		"gold": return maxf(0.01, float(Data.SETTINGS.get("boxcar_gold", 50.0)))
		"fuel": return maxf(0.01, float(Data.SETTINGS.get("boxcar_fuel", 5.0)))
		"steel": return maxf(0.01, float(Data.SETTINGS.get("boxcar_steel", 2.0)))
		"semiconductor_chips": return maxf(0.01, float(Data.SETTINGS.get("boxcar_chips", 10.0)))
		"advanced_munitions": return maxf(0.01, float(Data.SETTINGS.get("boxcar_munitions", 5.0)))
		"ammo_bullets": return maxf(0.01, float(Data.SETTINGS.get("boxcar_ammo_bullets", 500.0)))
		"ammo_shells": return maxf(0.01, float(Data.SETTINGS.get("boxcar_ammo_shells", 20.0)))
		"ammo_rockets": return maxf(0.01, float(Data.SETTINGS.get("boxcar_ammo_rockets", 20.0)))
	return 0.0

static func truck_boxcar_capacity(good: String) -> float:
	if good in Data.AMMO_GOODS:
		return maxf(1.0,float(Data.SETTINGS["truck_"+good]))/cargo_truck_boxcars()
	return boxcar_capacity(good)

static func freight_boxcars(freight: Dictionary, truck := false) -> float:
	var total := 0.0
	for good: String in CARGO_GOODS:
		var qty := int(freight.get(good, 0))
		if qty > 0:
			total += float(qty) / (truck_boxcar_capacity(good) if truck else boxcar_capacity(good))
	return total

static func max_addable(freight: Dictionary, good: String, max_boxcars: float = -1.0) -> int:
	var truck := max_boxcars < 0.0
	var cap := truck_boxcar_capacity(good) if truck else boxcar_capacity(good)
	if cap <= 0.0:
		return 0
	var limit := cargo_truck_boxcars() if truck else max_boxcars
	var free := limit - freight_boxcars(freight,truck)
	if free <= -CARGO_EPS:
		return 0
	return maxi(0, floori((free + CARGO_EPS) * cap))

static func clean_freight(raw: Variant) -> Dictionary:
	var out := {}
	if raw is Dictionary:
		for good: String in CARGO_GOODS:
			var qty := int(raw.get(good, 0))
			if qty > 0:
				out[good] = qty
	return out

static func normalize_manifest(raw: Variant) -> Array:
	var out := []
	if raw is Array:
		for item: Variant in raw:
			if item is Dictionary:
				var good := String(item.get("good", ""))
				var qty := int(item.get("amount", item.get("qty", 0)))
				if CARGO_GOODS.has(good) and qty > 0:
					out.append({"good": good, "amount": qty})
	return out

static func freight_summary(freight: Dictionary) -> String:
	var parts: Array[String] = []
	for good: String in CARGO_GOODS:
		var qty := int(freight.get(good, 0))
		if qty > 0:
			parts.append("%d %s" % [qty, CARGO_LABELS.get(good, good)])
	return ", ".join(parts) if not parts.is_empty() else "Empty"

func clear() -> void:
	nodes.clear()
	sections.clear()
	stations.clear()
	trains.clear()
	_next_node = 1
	_next_section = 1
	_next_train = 1
	_next_wait = 1
	revision += 1

func export_state() -> Dictionary:
	return {
		"nodes": nodes.duplicate(true),
		"sections": sections.duplicate(true),
		"stations": stations.duplicate(true),
		"trains": trains.duplicate(true),
		"next_node": _next_node,
		"next_section": _next_section,
		"next_train": _next_train,
		"next_wait": _next_wait,
	}

func import_state(state: Variant) -> void:
	clear()
	if not state is Dictionary:
		return
	nodes = state.get("nodes", {}).duplicate(true)
	sections = state.get("sections", {}).duplicate(true)
	stations = state.get("stations", {}).duplicate(true)
	trains = state.get("trains", {}).duplicate(true)
	_next_node = int(state.get("next_node", 1))
	_next_section = int(state.get("next_section", 1))
	_next_train = int(state.get("next_train", 1))
	_next_wait = int(state.get("next_wait", 1))
	revision += 1

func _new_node(at: Vector2, station_id := "") -> String:
	var id := "RN-%d" % _next_node
	_next_node += 1
	nodes[id] = {"id": id, "position": at, "station_id": station_id}
	return id

func _new_section(a_id: String, b_id: String, pts: PackedVector2Array, state: String, side: String, site_id: String, station_id := "", remaining := -1.0) -> String:
	var id := "RS-%d" % _next_section
	_next_section += 1
	var len_m := polyline_length_m(pts)
	var hp := section_health()
	var rem := 0.0 if state == "operational" else (section_seconds() if remaining < 0.0 else remaining)
	sections[id] = {
		"id": id,
		"a": a_id,
		"b": b_id,
		"points": pts,
		"length_m": len_m,
		"hp": 0.0 if state == "destroyed" else hp,
		"max_hp": hp,
		"state": state,
		"remaining": rem,
		"attended": false,
		"side": side,
		"site_id": site_id,
		"station_id": station_id,
		"rebuild": false,
	}
	return id

static func polyline_length_m(pts: PackedVector2Array) -> float:
	var total := 0.0
	for i in range(1, pts.size()):
		total += pts[i - 1].distance_to(pts[i]) * World.METRES_PER_UNIT
	return total

static func sections_for_length_m(length_m: float) -> int:
	if length_m <= 0.05:
		return 0
	return maxi(1, ceili((length_m - 0.01) / SECTION_LENGTH_M))

static func default_height_m(at_m: Vector2) -> float:
	if Map.enabled:
		return Map.height_at(at_m)
	return Landforms.hill_strength(World.from_metres(at_m)) * Landforms.HILL_HEIGHT

static func _height(at_m: Vector2, height_fn: Callable) -> float:
	return float(height_fn.call(at_m)) if height_fn.is_valid() else default_height_m(at_m)

# ---------------------------------------------------------------- station lifecycle

func register_station(building: Dictionary, operational_now := false) -> void:
	var bid := String(building.id)
	if stations.has(bid):
		if operational_now:
			set_station_operational(bid, true)
		return
	var axis: Vector2i = building.get("axis", Vector2i.DOWN)
	var dir := station_axis_dir(axis)
	var half := dir * (STATION_TRACK_HALF_M / World.METRES_PER_UNIT)
	var p_a: Vector2 = building.position - half
	var p_b: Vector2 = building.position + half
	var node_a := _reuse_or_create_node(p_a, bid)
	var node_b := _reuse_or_create_node(p_b, bid)
	var state := "operational" if operational_now else "site"
	var side := String(building.get("side", "blue"))
	var site_id := String(building.get("credited_site_id", building.get("home_site_id", "")))
	# Three ~21.7 m sections along the 65 m station track line so snapping/splitting works cleanly.
	var sec_ids: Array[String] = []
	var prev_node := node_a
	var parts := 3
	for k in range(1, parts + 1):
		var frac := float(k) / float(parts)
		var next_pt := p_a.lerp(p_b, frac)
		var next_node := node_b if k == parts else _new_node(next_pt, bid)
		var seg_pts := PackedVector2Array([nodes[prev_node].position, next_pt])
		sec_ids.append(_new_section(prev_node, next_node, seg_pts, state, side, site_id, bid, 0.0))
		prev_node = next_node
	_replace_plain_track(p_a, p_b, sec_ids)
	stations[bid] = {
		"id": bid,
		"position": building.position,
		"axis": axis,
		"side": side,
		"site_id": site_id,
		"node_a": node_a,
		"node_b": node_b,
		"section_ids": sec_ids,
		"inventory": default_inventory(),
		"purchase_remaining": -1.0,
		"purchase_site_id": "",
	}
	revision += 1

func _reuse_or_create_node(at: Vector2, station_id := "") -> String:
	var snap_u := 1.0 / World.METRES_PER_UNIT
	for nid: String in nodes:
		if nodes[nid].position.distance_to(at) <= snap_u:
			if station_id != "" and nodes[nid].station_id == "":
				nodes[nid].station_id = station_id
			return nid
	return _new_node(at, station_id)

func set_station_operational(building_id: String, active: bool) -> void:
	if not stations.has(building_id):
		return
	var changed := false
	for sid: String in sections.keys():
		var sec: Dictionary = sections[sid]
		if sec.station_id == building_id:
			var desired := "operational" if active else "destroyed"
			if sec.state != desired:
				sec.state = desired
				sec.hp = sec.max_hp if active else 0.0
				changed = true
	if changed:
		revision += 1

func remove_station(building_id: String) -> void:
	if not stations.has(building_id):
		return
	# Rails of a commissioned station survive its building as ordinary track; unfinished ones go with it.
	for sid: String in sections.keys():
		var sec: Dictionary = sections[sid]
		if sec.station_id != building_id:
			continue
		if sec.state == "operational":
			sec.station_id = ""
		else:
			sections.erase(sid)
	for node: Dictionary in nodes.values():
		if node.station_id == building_id:
			node.station_id = ""
	for tr: Dictionary in trains.values():
		if tr.get("station_id", "") == building_id:
			tr.station_id = ""
	stations.erase(building_id)
	_prune_orphan_nodes()
	revision += 1

# Plain track lying wholly on a new station line is replaced by the station's own sections.
func _replace_plain_track(p_a: Vector2, p_b: Vector2, station_sections: Array[String]) -> void:
	var reach := 1.0 / World.METRES_PER_UNIT
	var removed: Array[String] = []
	for sid: String in sections.keys():
		var sec: Dictionary = sections[sid]
		if sec.station_id != "" or station_sections.has(sid):
			continue
		var on_line := true
		for point: Vector2 in sec.points:
			on_line = on_line and Geometry2D.get_closest_point_to_segment(point, p_a, p_b).distance_to(point) <= reach
		if on_line:
			removed.append(sid)
			sections.erase(sid)
	if removed.is_empty():
		return
	for tr: Dictionary in trains.values():
		if removed.has(tr.get("section_id", "")):
			var best := station_sections[0]
			for sid: String in station_sections:
				best = _nearer_section(best, sid, tr.position)
			tr.section_id = best
			tr.order = {}
		tr["tail"] = tr.get("tail", []).filter(func(entry): return not removed.has(entry[0]))
		tr["reserved"] = []

func _prune_orphan_nodes() -> void:
	var used := {}
	for sec: Dictionary in sections.values():
		used[sec.a] = true
		used[sec.b] = true
	for nid: String in nodes.keys():
		if not used.has(nid):
			nodes.erase(nid)

# Sync with all world buildings: register missing stations, complete newly built ones,
# and mark destroyed/removed ones disconnected.
func sync_stations(buildings: Dictionary) -> void:
	for bid: String in buildings:
		var b: Dictionary = buildings[bid]
		if b.get("kind", "") != "rail_station":
			continue
		var op: bool = float(b.get("build_remaining", 0.0)) <= 0.000001 and float(b.get("hp", 0.0)) > 0.0
		if not stations.has(bid):
			register_station(b, op)
		elif op:
			set_station_operational(bid, true)
	for bid: String in stations.keys():
		if not buildings.has(bid):
			# Station was destroyed, decommissioned, or cancelled: disconnect its track.
			remove_station(bid)

# ---------------------------------------------------------------- snapping

func _incident_sections(node_id: String) -> Array[Dictionary]:
	var out: Array[Dictionary] = []
	for sec: Dictionary in sections.values():
		if sec.a == node_id or sec.b == node_id:
			out.append(sec)
	return out

func _outward_tangent(node_id: String) -> Vector2:
	var inc := _incident_sections(node_id)
	if inc.size() != 1:
		return Vector2.ZERO
	var sec: Dictionary = inc[0]
	var pts: PackedVector2Array = sec.points
	if pts.size() < 2:
		return Vector2.ZERO
	if sec.a == node_id:
		return (pts[0] - pts[1]).normalized()
	return (pts[-1] - pts[-2]).normalized()

func _closest_on_polyline(pts: PackedVector2Array, target: Vector2) -> Dictionary:
	var best_pt := pts[0]
	var best_d2 := INF
	var best_tang := Vector2.RIGHT
	var best_seg := 0
	for i in range(1, pts.size()):
		var p0 := pts[i - 1]
		var p1 := pts[i]
		var c := Geometry2D.get_closest_point_to_segment(target, p0, p1)
		var d2 := c.distance_squared_to(target)
		if d2 < best_d2:
			best_d2 = d2
			best_pt = c
			best_seg = i - 1
			best_tang = (p1 - p0).normalized() if p0.distance_squared_to(p1) > 1e-8 else Vector2.RIGHT
	return {"point": best_pt, "dist_m": sqrt(best_d2) * World.METRES_PER_UNIT, "tangent": best_tang, "seg": best_seg}

func snap_point(at: Vector2) -> Dictionary:
	var best_node := ""
	var best_node_dist := SNAP_RADIUS_M
	for nid: String in nodes:
		var npos: Vector2 = nodes[nid].position
		var d_m: float = npos.distance_to(at) * World.METRES_PER_UNIT
		if d_m < best_node_dist:
			best_node_dist = d_m
			best_node = nid

	var best_sec := ""
	var best_sec_hit := {}
	var best_sec_dist := SNAP_RADIUS_M
	for sid: String in sections:
		var sec: Dictionary = sections[sid]
		var hit := _closest_on_polyline(sec.points, at)
		if float(hit.dist_m) < best_sec_dist:
			best_sec_dist = float(hit.dist_m)
			best_sec = sid
			best_sec_hit = hit

	# Prefer an existing node if within END_SNAP_M of the section snap or closer than section.
	if best_node != "" and (best_sec == "" or best_node_dist <= END_SNAP_M or best_node_dist <= best_sec_dist + 1.0):
		var node: Dictionary = nodes[best_node]
		return {
			"kind": "node",
			"point": node.position,
			"node_id": best_node,
			"section_id": "",
			"tangent": _outward_tangent(best_node),
			"station_id": node.station_id,
		}
	if best_sec != "":
		var sec: Dictionary = sections[best_sec]
		# Check if close to either endpoint of this section.
		var pa: Vector2 = nodes[sec.a].position
		var pb: Vector2 = nodes[sec.b].position
		var hit_pt: Vector2 = best_sec_hit.point
		var da: float = pa.distance_to(hit_pt) * World.METRES_PER_UNIT
		var db: float = pb.distance_to(hit_pt) * World.METRES_PER_UNIT
		if da <= END_SNAP_M or db <= END_SNAP_M:
			var nid: String = sec.a if da <= db else sec.b
			return {
				"kind": "node",
				"point": nodes[nid].position,
				"node_id": nid,
				"section_id": "",
				"tangent": _outward_tangent(nid),
				"station_id": nodes[nid].station_id,
			}
		return {
			"kind": "section",
			"point": best_sec_hit.point,
			"node_id": "",
			"section_id": best_sec,
			"tangent": best_sec_hit.tangent,
			"station_id": sec.station_id,
		}
	return {"kind": "free", "point": at, "node_id": "", "section_id": "", "tangent": Vector2.ZERO, "station_id": ""}

# ---------------------------------------------------------------- validation helpers

static func _terrain_error(at: Vector2) -> String:
	if not at.is_finite() or not World.BOUNDS.has_point(at):
		return "Outside the theatre"
	# Route searches call this thousands of times: off the mountains, nothing on the two-site map blocks track.
	if Map.enabled and Map.kind_at(at) == "":
		return ""
	var terrain := World.terrain_at(at)
	if terrain == "River":
		return "Track cannot cross water"
	if terrain == "Mountain":
		return "Track cannot cross mountains"
	if not World.passable(at, "technical"):
		return "Track cannot cross impassable terrain"
	return ""

static func _building_blocks_track(at: Vector2, buildings: Dictionary) -> bool:
	for b: Dictionary in buildings.values():
		var kind := String(b.get("kind", ""))
		if kind == "rail_station":
			continue
		var size: Vector3 = Data.BUILDINGS.get(kind, {}).get("size", Vector3(20, 8, 16))
		var half := Vector2(size.x, size.z) * 0.5 / World.METRES_PER_UNIT
		if Rect2(b.position - half, half * 2.0).grow(0.4).has_point(at):
			return true
	return false

# Local terrain slope magnitude (rise/run) at a point in metres.
static func local_slope(at_m: Vector2, height_fn: Callable) -> float:
	var d := 5.0
	var gx := (_height(at_m + Vector2(d, 0), height_fn) - _height(at_m - Vector2(d, 0), height_fn)) / (2.0 * d)
	var gy := (_height(at_m + Vector2(0, d), height_fn) - _height(at_m - Vector2(0, d), height_fn)) / (2.0 * d)
	return sqrt(gx * gx + gy * gy)

func _point_error(at: Vector2, height_fn: Callable, buildings: Dictionary, allow_snapped: bool) -> String:
	var terr := _terrain_error(at)
	if terr != "":
		return terr
	if not allow_snapped and _building_blocks_track(at, buildings):
		return "Building in the way"
	if not allow_snapped and local_slope(World.to_metres(at), height_fn) > max_slope() + 0.002:
		return "Slope exceeds 4% maximum"
	return ""

func validate_polyline_m(pts_m: PackedVector2Array, height_fn: Callable, buildings: Dictionary) -> String:
	if pts_m.size() < 2:
		return "Route is too short"
	var prev_h := _height(pts_m[0], height_fn)
	var prev_p := pts_m[0]
	var max_s := max_slope() + 0.0005
	for i in range(1, pts_m.size()):
		var p0 := pts_m[i - 1]
		var p1 := pts_m[i]
		var seg_len := p0.distance_to(p1)
		if seg_len < 0.001:
			continue
		var steps := maxi(1, ceili(seg_len / SLOPE_SAMPLE_M))
		for s in range(1, steps + 1):
			var p := p0.lerp(p1, float(s) / float(steps))
			var at := World.from_metres(p)
			var terr := _terrain_error(at)
			if terr != "":
				return terr
			if i > 1 and i < pts_m.size() - 1 and _building_blocks_track(at, buildings):
				return "Building in the way"
			var h := _height(p, height_fn)
			var run := prev_p.distance_to(p)
			if run > 0.01 and absf(h - prev_h) / run > max_s:
				return "Slope exceeds 4% maximum"
			prev_h = h
			prev_p = p
	# Verify discrete turning curvature against min_curve_m.
	var min_r := min_curve_m() - 2.0
	for i in range(1, pts_m.size() - 1):
		var a := pts_m[i - 1]
		var b := pts_m[i]
		var c := pts_m[i + 1]
		var ab := b - a
		var bc := c - b
		var la := ab.length()
		var lb := bc.length()
		if la < 0.2 or lb < 0.2:
			continue
		var angle := absf(ab.angle_to(bc))
		if angle > 0.001:
			var r_est := (0.5 * (la + lb)) / angle
			if r_est < min_r:
				return "Curve tighter than %dm radius" % roundi(min_curve_m())
	return ""

# ---------------------------------------------------------------- curve geometry (metres)

static func _append_arc(out: PackedVector2Array, centre: Vector2, r: float, a0: float, a1: float, ccw: bool) -> void:
	var delta := a1 - a0
	if ccw:
		while delta < 0.0: delta += TAU
		while delta >= TAU: delta -= TAU
	else:
		while delta > 0.0: delta -= TAU
		while delta <= -TAU: delta += TAU
	var arc_len := absf(delta) * r
	var steps := maxi(1, ceili(arc_len / DUBINS_STEP_M))
	for s in range(1, steps + 1):
		var ang := a0 + delta * (float(s) / float(steps))
		var pt := centre + Vector2(cos(ang), sin(ang)) * r
		if out.is_empty() or out[-1].distance_to(pt) > 0.05:
			out.append(pt)

static func _append_line(out: PackedVector2Array, a: Vector2, b: Vector2) -> void:
	var dist := a.distance_to(b)
	var steps := maxi(1, ceili(dist / DUBINS_STEP_M))
	for s in range(1, steps + 1):
		var pt := a.lerp(b, float(s) / float(steps))
		if out.is_empty() or out[-1].distance_to(pt) > 0.05:
			out.append(pt)

# Shortest Arc-Line from (p0, dir0) to point p1 with radius r.
static func _arc_line_path(p0: Vector2, dir0: Vector2, p1: Vector2, r: float) -> PackedVector2Array:
	var best := PackedVector2Array()
	var best_len := INF
	var d0 := dir0.normalized()
	if p0.distance_to(p1) > 1.0 and d0.dot((p1 - p0).normalized()) > 0.9998:
		best = PackedVector2Array([p0])
		_append_line(best, p0, p1)
		return best
	for sign_turn: float in [-1.0, 1.0]: # -1: CCW, +1: CW
		var perp: Vector2 = Vector2(-d0.y, d0.x) * sign_turn
		var centre: Vector2 = p0 + perp * r
		var to_end: Vector2 = p1 - centre
		var dist: float = to_end.length()
		if dist < r - 0.01:
			continue
		var base_ang: float = (p0 - centre).angle()
		var end_ang: float = to_end.angle()
		var offset: float = acos(clampf(r / maxf(dist, r), -1.0, 1.0))
		# Tangent exit angle such that leaving tangent points toward p1.
		var ccw: bool = sign_turn > 0.0
		var tan_ang: float = end_ang - offset if ccw else end_ang + offset
		var tang_pt: Vector2 = centre + Vector2(cos(tan_ang), sin(tan_ang)) * r
		var candidate := PackedVector2Array([p0])
		_append_arc(candidate, centre, r, base_ang, tan_ang, ccw)
		_append_line(candidate, tang_pt, p1)
		var l := 0.0
		for i in range(1, candidate.size()): l += candidate[i - 1].distance_to(candidate[i])
		if l < best_len:
			best_len = l
			best = candidate
	return best

# Shortest Dubins (LSL, RSR, LSR, RSL) from (p0, dir0) to (p1, dir1) with radius r.
static func _dubins_path(p0: Vector2, dir0: Vector2, p1: Vector2, dir1: Vector2, r: float) -> PackedVector2Array:
	var d0 := dir0.normalized()
	var d1 := dir1.normalized()
	var best := PackedVector2Array()
	var best_len := INF
	for s0: float in [-1.0, 1.0]:
		var c0: Vector2 = p0 + Vector2(-d0.y, d0.x) * s0 * r
		var ccw0: bool = s0 > 0.0
		var a0: float = (p0 - c0).angle()
		for s1: float in [-1.0, 1.0]:
			var c1: Vector2 = p1 + Vector2(-d1.y, d1.x) * s1 * r
			var ccw1: bool = s1 > 0.0
			var a1: float = (p1 - c1).angle()
			var diff: Vector2 = c1 - c0
			var dist: float = diff.length()
			var t0_ang := 0.0
			var t1_ang := 0.0
			if s0 == s1:
				if dist < 0.01:
					continue
				var base: float = diff.angle()
				var side_ang: float = base - PI * 0.5 if ccw0 else base + PI * 0.5
				t0_ang = side_ang
				t1_ang = side_ang
			else:
				if dist < 2.0 * r - 0.01:
					continue
				var base: float = diff.angle()
				var shift: float = acos(clampf(2.0 * r / maxf(dist, 2.0 * r), -1.0, 1.0))
				t0_ang = base - shift if ccw0 else base + shift
				t1_ang = t0_ang + PI
			var tp0: Vector2 = c0 + Vector2(cos(t0_ang), sin(t0_ang)) * r
			var tp1: Vector2 = c1 + Vector2(cos(t1_ang), sin(t1_ang)) * r
			var candidate := PackedVector2Array([p0])
			_append_arc(candidate, c0, r, a0, t0_ang, ccw0)
			_append_line(candidate, tp0, tp1)
			_append_arc(candidate, c1, r, t1_ang, a1, ccw1)
			var l := 0.0
			for i in range(1, candidate.size()): l += candidate[i - 1].distance_to(candidate[i])
			if l < best_len:
				best_len = l
				best = candidate
	return best

func _direct_curve_m(start_m: Vector2, dir_a: Vector2, end_m: Vector2, dir_b: Vector2, r: float) -> PackedVector2Array:
	if dir_a == Vector2.ZERO and dir_b == Vector2.ZERO:
		var line := PackedVector2Array([start_m])
		_append_line(line, start_m, end_m)
		return line
	if dir_a != Vector2.ZERO and dir_b == Vector2.ZERO:
		return _arc_line_path(start_m, dir_a, end_m, r)
	if dir_a == Vector2.ZERO and dir_b != Vector2.ZERO:
		var rev := _arc_line_path(end_m, -dir_b, start_m, r)
		rev.reverse()
		return rev
	return _dubins_path(start_m, dir_a, end_m, dir_b, r)

func _coarse_polyline_blocked(pts_m: PackedVector2Array, buildings: Dictionary) -> bool:
	var n := pts_m.size()
	if n < 2:
		return true
	var step := maxi(1, n / 12)
	var idx := 0
	while idx < n:
		var at := World.from_metres(pts_m[idx])
		if _terrain_error(at) != "":
			return true
		if idx > 0 and idx < n - 1 and _building_blocks_track(at, buildings):
			return true
		idx += step
	return false

static func _heap_push(heap: Array, item: Array) -> void:
	heap.append(item)
	var i := heap.size() - 1
	while i > 0:
		var p := (i - 1) >> 1
		if float(heap[i][0]) >= float(heap[p][0]):
			break
		var tmp = heap[i]
		heap[i] = heap[p]
		heap[p] = tmp
		i = p

static func _heap_pop(heap: Array) -> Array:
	var top: Array = heap[0]
	var last = heap.pop_back()
	if not heap.is_empty():
		heap[0] = last
		var i := 0
		var n := heap.size()
		while true:
			var l := i * 2 + 1
			if l >= n:
				break
			var r := l + 1
			var best := r if (r < n and float(heap[r][0]) < float(heap[l][0])) else l
			if float(heap[best][0]) >= float(heap[i][0]):
				break
			var tmp = heap[i]
			heap[i] = heap[best]
			heap[best] = tmp
			i = best
	return top

# Hybrid A* around hills > 4%, water, mountains, and buildings.
func _hybrid_route_m(start_m: Vector2, dir_a: Vector2, end_m: Vector2, dir_b: Vector2, height_fn: Callable, buildings: Dictionary) -> PackedVector2Array:
	var r := min_curve_m() + 2.0
	var init_headings: Array[int] = []
	if dir_a != Vector2.ZERO:
		init_headings.append(posmod(roundi(dir_a.angle() / TAU * HYBRID_HEADINGS), HYBRID_HEADINGS))
	else:
		var base_h := posmod(roundi((end_m - start_m).angle() / TAU * HYBRID_HEADINGS), HYBRID_HEADINGS)
		for dh: int in [0, -1, 1, -2, 2, -4, 4]:
			init_headings.append(posmod(base_h + dh, HYBRID_HEADINGS))
	var open: Array = [] # min-heap of [f, g, idx]
	var states: Array = [] # {"pos": Vector2, "h": int, "g": float, "parent": int, "pts": PackedVector2Array}
	var visited := {}
	for h_idx in init_headings:
		var idx := states.size()
		states.append({"pos": start_m, "h": h_idx, "g": 0.0, "parent": -1, "pts": PackedVector2Array([start_m])})
		_heap_push(open, [start_m.distance_to(end_m), 0.0, idx])
	var pops := 0
	var step_ang := TAU / float(HYBRID_HEADINGS)
	var arc_r := HYBRID_STEP_M / step_ang # 127.32 m >= 120 m
	while not open.is_empty() and pops < HYBRID_MAX_POPS:
		var current := _heap_pop(open)
		var idx: int = current[2]
		var st: Dictionary = states[idx]
		var pos: Vector2 = st.pos
		var h_idx: int = st.h
		var dir := Vector2.from_angle(float(h_idx) * step_ang)
		var cell_key := Vector3i(floori(pos.x / 25.0), floori(pos.y / 25.0), h_idx)
		if visited.has(cell_key):
			continue
		visited[cell_key] = true
		pops += 1
		# Try direct closure to goal from this heading state (coarse prefilter before full sample).
		var finish := _direct_curve_m(pos, dir, end_m, dir_b, r)
		if not finish.is_empty() and not _coarse_polyline_blocked(finish, buildings) and validate_polyline_m(finish, height_fn, buildings) == "":
			return _assemble_hybrid(states, idx, finish)
		for turn: int in [0, -1, 1]:
			var next_h := posmod(h_idx + turn, HYBRID_HEADINGS)
			var seg := PackedVector2Array([pos])
			var next_pos: Vector2
			if turn == 0:
				next_pos = pos + dir * HYBRID_STEP_M
				_append_line(seg, pos, next_pos)
			else:
				var sign_t := float(turn)
				var c := pos + Vector2(-dir.y, dir.x) * sign_t * arc_r
				var a0 := (pos - c).angle()
				var a1 := a0 + sign_t * step_ang
				_append_arc(seg, c, arc_r, a0, a1, sign_t > 0.0)
				next_pos = seg[-1]
			var next_key := Vector3i(floori(next_pos.x / 25.0), floori(next_pos.y / 25.0), next_h)
			if visited.has(next_key):
				continue
			if validate_polyline_m(seg, height_fn, buildings) != "":
				continue
			var next_g := float(st.g) + HYBRID_STEP_M
			var n_idx := states.size()
			states.append({"pos": next_pos, "h": next_h, "g": next_g, "parent": idx, "pts": seg})
			_heap_push(open, [next_g + next_pos.distance_to(end_m) * 1.05, next_g, n_idx])
	return PackedVector2Array()

static func _assemble_hybrid(states: Array, idx: int, finish: PackedVector2Array) -> PackedVector2Array:
	var chain: Array = []
	var cur := idx
	while cur >= 0:
		chain.append(states[cur].pts)
		cur = int(states[cur].parent)
	chain.reverse()
	var out := PackedVector2Array()
	for seg: PackedVector2Array in chain:
		for p in seg:
			if out.is_empty() or out[-1].distance_to(p) > 0.05:
				out.append(p)
	for p in finish:
		if out.is_empty() or out[-1].distance_to(p) > 0.05:
			out.append(p)
	return out

# Plans a legal rail route between two map points (snapping both ends to stations,
# existing track ends, or existing track sections).
# Returns {"error": String, "points": PackedVector2Array, "points_m": PackedVector2Array,
#   "length_m": float, "sections": int, "gold": float, "steel": int,
#   "start_snap": Dictionary, "end_snap": Dictionary}
func plan_route(start_at: Vector2, end_at: Vector2, height_fn := Callable(), buildings := {}) -> Dictionary:
	var start_snap := snap_point(start_at)
	var end_snap := snap_point(end_at)
	var a: Vector2 = start_snap.point
	var b: Vector2 = end_snap.point
	var result := {
		"error": "",
		"points": PackedVector2Array(),
		"points_m": PackedVector2Array(),
		"length_m": 0.0,
		"sections": 0,
		"gold": 0.0,
		"steel": 0,
		"start_snap": start_snap,
		"end_snap": end_snap,
	}
	if a.distance_to(b) * World.METRES_PER_UNIT < 1.0:
		result.error = "Choose a track route at least 1 m long"
		return result
	var err_a := _point_error(a, height_fn, buildings, start_snap.kind != "free")
	if err_a != "":
		result.error = err_a
		return result
	var err_b := _point_error(b, height_fn, buildings, end_snap.kind != "free")
	if err_b != "":
		result.error = err_b
		return result

	var start_m := World.to_metres(a)
	var end_m := World.to_metres(b)
	var dir_a := _snap_direction(start_snap, end_m - start_m, true)
	var dir_b := _snap_direction(end_snap, end_m - start_m, false)
	var r := min_curve_m() + 2.0
	var pts_m := _direct_curve_m(start_m, dir_a, end_m, dir_b, r)
	var direct_err := "" if not pts_m.is_empty() else "Curve tighter than %dm radius" % roundi(min_curve_m())
	if direct_err == "":
		direct_err = validate_polyline_m(pts_m, height_fn, buildings)
	if direct_err != "":
		var detour := _hybrid_route_m(start_m, dir_a, end_m, dir_b, height_fn, buildings)
		if detour.is_empty():
			result.error = direct_err
			return result
		pts_m = detour

	var pts := PackedVector2Array()
	for p in pts_m:
		pts.append(World.from_metres(p))
	var len_m := polyline_length_m(pts)
	var count := sections_for_length_m(len_m)
	result.points = pts
	result.points_m = pts_m
	result.length_m = len_m
	result.sections = count
	result.gold = float(count) * section_cost_gold()
	result.steel = count * section_cost_steel()
	return result

static func _snap_direction(snap: Dictionary, delta_m: Vector2, is_start: bool) -> Vector2:
	var t: Vector2 = snap.get("tangent", Vector2.ZERO)
	if t == Vector2.ZERO:
		return Vector2.ZERO
	if snap.kind == "node":
		# Outward from node if start; inward into node (-t) if end.
		return t if is_start else -t
	if snap.kind == "section":
		return t if t.dot(delta_m) >= 0.0 else -t
	return Vector2.ZERO

# ---------------------------------------------------------------- splitting, crossings & building

# Splits an existing section at `at` (map units) and returns the junction node id.
func split_section(section_id: String, at: Vector2) -> String:
	if not sections.has(section_id):
		return ""
	var sec: Dictionary = sections[section_id]
	var pts: PackedVector2Array = sec.points
	if nodes[sec.a].position.distance_to(at) * World.METRES_PER_UNIT <= 0.5:
		return sec.a
	if nodes[sec.b].position.distance_to(at) * World.METRES_PER_UNIT <= 0.5:
		return sec.b
	var best_seg := 0
	var best_pt := pts[0]
	var best_d2 := INF
	for i in range(1, pts.size()):
		var c := Geometry2D.get_closest_point_to_segment(at, pts[i - 1], pts[i])
		var d2 := c.distance_squared_to(at)
		if d2 < best_d2:
			best_d2 = d2
			best_pt = c
			best_seg = i - 1
	var jid := _new_node(best_pt, sec.station_id)
	var left_pts := PackedVector2Array()
	for i in range(0, best_seg + 1):
		left_pts.append(pts[i])
	if left_pts[-1].distance_to(best_pt) > 0.001:
		left_pts.append(best_pt)
	var right_pts := PackedVector2Array([best_pt])
	for i in range(best_seg + 1, pts.size()):
		if right_pts[-1].distance_to(pts[i]) > 0.001:
			right_pts.append(pts[i])
	var len_l := polyline_length_m(left_pts)
	var len_r := polyline_length_m(right_pts)
	var ratio_l := clampf(len_l / maxf(0.01, len_l + len_r), 0.05, 0.95)
	var old_a := String(sec.a)
	var old_b := String(sec.b)
	var old_state := String(sec.state)
	var old_hp := float(sec.hp)
	var old_max_hp := float(sec.max_hp)
	var old_rem := float(sec.remaining)
	var old_side := String(sec.side)
	var old_site := String(sec.site_id)
	var old_station := String(sec.station_id)
	sections.erase(section_id)
	var id_l := _new_section(old_a, jid, left_pts, old_state, old_side, old_site, old_station, old_rem * ratio_l)
	var id_r := _new_section(jid, old_b, right_pts, old_state, old_side, old_site, old_station, old_rem * (1.0 - ratio_l))
	sections[id_l].hp = old_hp
	sections[id_l].max_hp = old_max_hp
	sections[id_r].hp = old_hp
	sections[id_r].max_hp = old_max_hp
	if old_station != "" and stations.has(old_station):
		var st_secs: Array = stations[old_station].section_ids
		# Keep the list ordered from node_a to node_b: station routes walk it.
		var index := st_secs.find(section_id)
		st_secs[index] = id_l
		st_secs.insert(index + 1, id_r)
	_retarget_trains(section_id, id_l, id_r, best_pt)
	revision += 1
	return jid

func _nearer_section(first: String, second: String, at: Vector2) -> String:
	return first if distance_to_section(sections[first], at) <= distance_to_section(sections[second], at) else second

# A split replaces one section with two. Move trains and their planned routes onto the halves,
# or the next step reads the missing section as broken track.
func _retarget_trains(old_id: String, id_l: String, id_r: String, junction: Vector2) -> void:
	for tr: Dictionary in trains.values():
		if tr.get("section_id", "") == old_id:
			tr.section_id = _nearer_section(id_l, id_r, tr.position)
			tr.get("tail", []).append([id_r if tr.section_id == id_l else id_l, float(tr.get("travelled_m", 0.0)) + train_length_m(tr)])
		for entry: Array in tr.get("tail", []).duplicate():
			if entry[0] == old_id:
				entry[0] = id_l
				tr.tail.append([id_r, entry[1]])
		var held: Array = tr.get("reserved", [])
		if held.has(old_id):
			held.erase(old_id)
			held.append_array([id_l, id_r])
		var order: Dictionary = tr.get("order", {})
		var segs: Array = order.get("segments", [])
		for i in range(segs.size() - 1, -1, -1):
			if segs[i].section_id != old_id:
				continue
			var pts: PackedVector2Array = segs[i].points
			var length := float(segs[i].length_m)
			var cut := _nearest_frac(pts, junction) * length
			var parts: Array[PackedVector2Array] = [pts]
			if float(_closest_on_polyline(pts, junction).dist_m) < 0.5 and cut > 0.05 and cut < length - 0.05:
				parts = [_subpolyline(pts, 0.0, cut), _subpolyline(pts, cut, length)]
				var current := int(order.get("seg_idx", 0))
				if current > i:
					order["seg_idx"] = current + 1
				elif current == i and float(order.get("arc_m", 0.0)) > cut:
					order["seg_idx"] = current + 1
					order["arc_m"] = float(order.arc_m) - cut
			segs.remove_at(i)
			for k in range(parts.size() - 1, -1, -1):
				var part: PackedVector2Array = parts[k]
				var dists := _polyline_arc_lengths(part)
				var middle := _point_at_arc_m(part, dists, dists[-1] * 0.5)
				segs.insert(i, _make_segment(_nearer_section(id_l, id_r, middle), part))

static func _polyline_arc_lengths(pts: PackedVector2Array) -> PackedFloat64Array:
	var dists := PackedFloat64Array([0.0])
	for i in range(1, pts.size()):
		dists.append(dists[-1] + pts[i - 1].distance_to(pts[i]) * World.METRES_PER_UNIT)
	return dists

static func _subpolyline(pts: PackedVector2Array, d0: float, d1: float) -> PackedVector2Array:
	var dists := _polyline_arc_lengths(pts)
	var out := PackedVector2Array()
	out.append(_point_at_arc_m(pts, dists, d0))
	for i in range(1, pts.size() - 1):
		if dists[i] > d0 + 0.01 and dists[i] < d1 - 0.01:
			out.append(pts[i])
	var p_end := _point_at_arc_m(pts, dists, d1)
	if out[-1].distance_to(p_end) > 0.001:
		out.append(p_end)
	return out

static func _point_at_arc_m(pts: PackedVector2Array, dists: PackedFloat64Array, target_m: float) -> Vector2:
	if target_m <= 0.0:
		return pts[0]
	if target_m >= dists[-1]:
		return pts[-1]
	for i in range(1, pts.size()):
		if dists[i] >= target_m:
			var span := dists[i] - dists[i - 1]
			var t := (target_m - dists[i - 1]) / maxf(0.0001, span)
			return pts[i - 1].lerp(pts[i], t)
	return pts[-1]

# Commits a validated `plan` (charging `economy` gold & steel) and returns created section IDs.
func build_route(plan: Dictionary, economy, side := "blue", site_id := "", instant := false) -> Dictionary:
	if plan.get("error", "") != "" or plan.get("points", PackedVector2Array()).size() < 2:
		return {"error": plan.get("error", "Invalid rail route"), "sections": []}
	var cost_g := float(plan.gold)
	var cost_s := int(plan.steel)
	if economy != null:
		if economy.gold < cost_g:
			return {"error": "Needs %dg for this track" % ceili(cost_g), "sections": []}
		if int(economy.stockpiles.get("steel", 0)) < cost_s:
			return {"error": "Needs %d Steel for this track" % cost_s, "sections": []}
		if not economy.spend(cost_g):
			return {"error": "Needs %dg for this track" % ceili(cost_g), "sections": []}
		if cost_s > 0 and not economy.spend_stockpile({"steel": cost_s}):
			economy.gold += cost_g
			return {"error": "Needs %d Steel for this track" % cost_s, "sections": []}

	var start_snap: Dictionary = plan.start_snap
	var end_snap: Dictionary = plan.end_snap
	var start_nid := _resolve_snap_node(start_snap)
	var end_nid := _resolve_snap_node(end_snap)

	var pts: PackedVector2Array = plan.points
	pts[0] = nodes[start_nid].position
	pts[-1] = nodes[end_nid].position

	# Find interior crossings against existing sections and split both.
	var dists := _polyline_arc_lengths(pts)
	var total_m := dists[-1]
	var breaks := [{"arc_m": 0.0, "node_id": start_nid}, {"arc_m": total_m, "node_id": end_nid}]
	var existing_ids := sections.keys()
	for sid: String in existing_ids:
		if not sections.has(sid):
			continue
		var sec_pts: PackedVector2Array = sections[sid].points
		var hits := _polyline_intersections(pts, dists, sec_pts)
		for hit: Dictionary in hits:
			var arc_m := float(hit.arc_m)
			if arc_m <= 1.0 or arc_m >= total_m - 1.0:
				continue
			# Find whichever current sub-section covers `hit.point` (in case `sid` split earlier).
			var target_sid := _section_near_point(hit.point, sid)
			if target_sid == "":
				continue
			var jid := split_section(target_sid, hit.point)
			if jid != "":
				breaks.append({"arc_m": arc_m, "node_id": jid})
	breaks.sort_custom(func(x, y): return float(x.arc_m) < float(y.arc_m))
	# Deduplicate very close breaks.
	var clean_breaks := [breaks[0]]
	for i in range(1, breaks.size()):
		if float(breaks[i].arc_m) - float(clean_breaks[-1].arc_m) > 0.5 or breaks[i].node_id == end_nid:
			if float(breaks[i].arc_m) - float(clean_breaks[-1].arc_m) <= 0.5 and clean_breaks.size() > 1:
				clean_breaks[-1] = breaks[i]
			else:
				clean_breaks.append(breaks[i])

	var created: Array[String] = []
	var state := "operational" if instant else "site"
	var count := int(plan.sections)
	var per_sec_time := section_seconds() * float(count) / maxf(1.0, float(count))
	for b_idx in range(clean_breaks.size() - 1):
		var a_arc := float(clean_breaks[b_idx].arc_m)
		var b_arc := float(clean_breaks[b_idx + 1].arc_m)
		var span_m := b_arc - a_arc
		if span_m < 0.1:
			continue
		var sub_count := maxi(1, ceili((span_m - 0.01) / SECTION_LENGTH_M))
		var prev_nid := String(clean_breaks[b_idx].node_id)
		for k in range(1, sub_count + 1):
			var d0 := a_arc + span_m * float(k - 1) / float(sub_count)
			var d1 := a_arc + span_m * float(k) / float(sub_count)
			var sub_pts := _subpolyline(pts, d0, d1)
			var next_nid := String(clean_breaks[b_idx + 1].node_id) if k == sub_count else _new_node(sub_pts[-1])
			sub_pts[0] = nodes[prev_nid].position
			sub_pts[-1] = nodes[next_nid].position
			var sec_rem := 0.0 if instant else per_sec_time
			created.append(_new_section(prev_nid, next_nid, sub_pts, state, side, site_id, "", sec_rem))
			prev_nid = next_nid
	revision += 1
	return {"error": "", "sections": created}

func _resolve_snap_node(snap: Dictionary) -> String:
	if snap.kind == "node" and nodes.has(snap.node_id):
		return snap.node_id
	if snap.kind == "section" and sections.has(snap.section_id):
		return split_section(snap.section_id, snap.point)
	return _new_node(snap.point, snap.get("station_id", ""))

func _section_near_point(at: Vector2, hint_id := "") -> String:
	if hint_id != "" and sections.has(hint_id):
		if float(_closest_on_polyline(sections[hint_id].points, at).dist_m) <= 1.0:
			return hint_id
	var best := ""
	var best_d := 1.0
	for sid: String in sections:
		var d := float(_closest_on_polyline(sections[sid].points, at).dist_m)
		if d < best_d:
			best_d = d
			best = sid
	return best

static func _polyline_intersections(a_pts: PackedVector2Array, a_dists: PackedFloat64Array, b_pts: PackedVector2Array) -> Array[Dictionary]:
	var found: Array[Dictionary] = []
	for i in range(1, a_pts.size()):
		var a0 := a_pts[i - 1]
		var a1 := a_pts[i]
		for j in range(1, b_pts.size()):
			var b0 := b_pts[j - 1]
			var b1 := b_pts[j]
			var hit: Variant = Geometry2D.segment_intersects_segment(a0, a1, b0, b1)
			if hit != null:
				var p: Vector2 = hit
				var arc_m := a_dists[i - 1] + a0.distance_to(p) * World.METRES_PER_UNIT
				found.append({"point": p, "arc_m": arc_m})
	return found

# ---------------------------------------------------------------- construction, rebuild, damage & connectivity

static func section_center(sec: Dictionary) -> Vector2:
	var pts: PackedVector2Array = sec.points
	if pts.is_empty():
		return Vector2.ZERO
	var dists := _polyline_arc_lengths(pts)
	return _point_at_arc_m(pts, dists, dists[-1] * 0.5)

static func distance_to_section(sec: Dictionary, at: Vector2) -> float:
	var pts: PackedVector2Array = sec.points
	var best := INF
	for i in range(1, pts.size()):
		var c := Geometry2D.get_closest_point_to_segment(at, pts[i - 1], pts[i])
		best = minf(best, c.distance_to(at))
	return best

func rebuild_error(section_id: String, economy) -> String:
	if not sections.has(section_id):
		return "Unknown track section"
	var sec: Dictionary = sections[section_id]
	if sec.station_id != "":
		return "Rebuild destroyed stations directly"
	if sec.state != "destroyed":
		return "Surviving track cannot be repaired" if float(sec.hp) < float(sec.max_hp) else "Track section is intact"
	if economy != null:
		if economy.gold < section_cost_gold():
			return "Needs %dg to rebuild" % ceili(section_cost_gold())
		if int(economy.stockpiles.get("steel", 0)) < section_cost_steel():
			return "Needs %d Steel to rebuild" % section_cost_steel()
	return ""

func start_rebuild(section_id: String, economy, site_id := "") -> String:
	var err := rebuild_error(section_id, economy)
	if err != "":
		return err
	var cost_g := section_cost_gold()
	var cost_s := section_cost_steel()
	if economy != null:
		if not economy.spend(cost_g):
			return "Needs %dg to rebuild" % ceili(cost_g)
		if cost_s > 0 and not economy.spend_stockpile({"steel": cost_s}):
			economy.gold += cost_g
			return "Needs %d Steel to rebuild" % cost_s
	var sec: Dictionary = sections[section_id]
	sec.state = "site"
	sec.remaining = section_seconds()
	sec.attended = false
	sec.rebuild = true
	if site_id != "":
		sec.site_id = site_id
	revision += 1
	return ""

func step_construction(delta: float, builders: Array) -> void:
	if delta <= 0.0:
		return
	var changed := false
	for sid: String in sections:
		var sec: Dictionary = sections[sid]
		if sec.state != "site" or sec.station_id != "":
			continue
		var attended := false
		for builder: Dictionary in builders:
			if builder.get("destination") != null:
				continue
			var assigned: bool = str(builder.get("rail_site", "")) == sid or str(builder.get("rail_site", "")) == ""
			if assigned and distance_to_section(sec, builder.position) <= WORK_REACH:
				attended = true
				break
		sec.attended = attended
		if not attended:
			continue
		sec.remaining = maxf(0.0, float(sec.remaining) - delta)
		if sec.remaining <= 0.000001:
			sec.remaining = 0.0
			sec.state = "operational"
			sec.hp = sec.max_hp
			sec.rebuild = false
			changed = true
	if changed:
		revision += 1

# Built or destroyed open track can be pulled up at once, with no refund. Station track goes with its station.
func demolish_error(section_id: String, side := "blue") -> String:
	if not sections.has(section_id):
		return "Unknown track section"
	var sec: Dictionary = sections[section_id]
	if sec.station_id != "":
		return "Station track belongs to its station"
	if String(sec.get("side", "blue")) != side:
		return "Enemy track"
	if sec.state == "site":
		return "Track is still under construction"
	if train_claiming([section_id]) != "":
		return "A train is using this track"
	for tr: Dictionary in trains.values():
		var order: Dictionary = tr.get("order", {})
		if not String(order.get("phase", "")).begins_with("move"):
			continue
		var segs: Array = order.get("segments", [])
		for i in range(int(order.get("seg_idx", 0)), segs.size()):
			if segs[i].section_id == section_id:
				return "A train is routed over this track"
	return ""

func demolish(section_id: String, side := "blue") -> String:
	var err := demolish_error(section_id, side)
	if err != "":
		return err
	sections.erase(section_id)
	_prune_orphan_nodes()
	revision += 1
	return ""

func damage_section(section_id: String, amount: float) -> bool:
	if amount <= 0.0 or not sections.has(section_id):
		return false
	var sec: Dictionary = sections[section_id]
	if sec.state != "operational" or sec.station_id != "":
		return false
	sec.hp = maxf(0.0, float(sec.hp) - amount)
	if sec.hp <= 0.000001:
		sec.hp = 0.0
		sec.state = "destroyed"
		revision += 1
		return true
	return false

# Shortest connected path of node IDs over operational sections, or empty if disconnected.
func shortest_path(from_node: String, to_node: String) -> Array[String]:
	if not nodes.has(from_node) or not nodes.has(to_node):
		return []
	if from_node == to_node:
		return [from_node]
	var adj := {}
	for sec: Dictionary in sections.values():
		if sec.state != "operational":
			continue
		if not adj.has(sec.a): adj[sec.a] = []
		if not adj.has(sec.b): adj[sec.b] = []
		adj[sec.a].append([sec.b, float(sec.length_m)])
		adj[sec.b].append([sec.a, float(sec.length_m)])
	var dist := {from_node: 0.0}
	var prev := {}
	var queue: Array[String] = [from_node]
	while not queue.is_empty():
		var best_i := 0
		for i in range(1, queue.size()):
			if float(dist[queue[i]]) < float(dist[queue[best_i]]):
				best_i = i
		var cur: String = queue[best_i]
		queue.remove_at(best_i)
		if cur == to_node:
			var path: Array[String] = [to_node]
			while path[-1] != from_node:
				path.append(prev[path[-1]])
			path.reverse()
			return path
		for edge: Array in adj.get(cur, []):
			var nxt: String = edge[0]
			var cand := float(dist[cur]) + float(edge[1])
			if cand < float(dist.get(nxt, INF)):
				dist[nxt] = cand
				prev[nxt] = cur
				if not queue.has(nxt):
					queue.append(nxt)
	return []

func connected_nodes(a: String, b: String) -> bool:
	return not shortest_path(a, b).is_empty()

# Operational section IDs along `shortest_path(from_node, to_node)`.
func path_sections(from_node: String, to_node: String) -> Array[String]:
	var node_path := shortest_path(from_node, to_node)
	var out: Array[String] = []
	for i in range(1, node_path.size()):
		var u := node_path[i - 1]
		var v := node_path[i]
		var best_sid := ""
		var best_len := INF
		for sid: String in sections:
			var sec: Dictionary = sections[sid]
			if sec.state == "operational" and ((sec.a == u and sec.b == v) or (sec.a == v and sec.b == u)):
				if float(sec.length_m) < best_len:
					best_len = float(sec.length_m)
					best_sid = sid
		if best_sid != "":
			out.append(best_sid)
	return out

func connected_stations(station_a: String, station_b: String) -> bool:
	if not stations.has(station_a) or not stations.has(station_b):
		return false
	return connected_nodes(stations[station_a].node_a, stations[station_b].node_a)

func degree(node_id: String) -> int:
	var count := 0
	for sec: Dictionary in sections.values():
		if sec.state == "operational" and (sec.a == node_id or sec.b == node_id):
			count += 1
	return count

# Returns 5 m module chords [{"center": Vector2 (map), "dir": Vector2, "length_m": float}] for rendering.
static func section_modules(sec: Dictionary) -> Array[Dictionary]:
	var pts: PackedVector2Array = sec.points
	var dists := _polyline_arc_lengths(pts)
	var total := dists[-1]
	var n := maxi(1, ceili((total - 0.01) / MODULE_LENGTH_M))
	var mods: Array[Dictionary] = []
	for i in n:
		var d0 := total * float(i) / float(n)
		var d1 := total * float(i + 1) / float(n)
		var p0 := _point_at_arc_m(pts, dists, d0)
		var p1 := _point_at_arc_m(pts, dists, d1)
		var mid := (p0 + p1) * 0.5
		var dir := (p1 - p0).normalized() if p0.distance_squared_to(p1) > 1e-8 else Vector2.DOWN
		mods.append({"center": mid, "dir": dir, "length_m": d1 - d0})
	return mods

# ---------------------------------------------------------------- trains & rolling stock (slice 6)

static func train_used_boxcars(train: Dictionary) -> float:
	return freight_boxcars(train.get("freight", {})) + float(train.get("passengers", []).size()) * PASSENGER_BOXCARS

static func train_free_boxcars(train: Dictionary) -> float:
	return maxf(0.0, train_boxcars() - train_used_boxcars(train))

static func train_max_addable(train: Dictionary, good: String) -> int:
	var cap := boxcar_capacity(good)
	if cap <= 0.0:
		return 0
	var free := train_boxcars() - train_used_boxcars(train)
	if free <= -CARGO_EPS:
		return 0
	return maxi(0, floori((free + CARGO_EPS) * cap))

func station_clear_for_spawn(station_id: String) -> bool:
	if not stations.has(station_id):
		return false
	var st: Dictionary = stations[station_id]
	var sec_ids: Array = st.get("section_ids", [])
	if train_claiming(sec_ids) != "":
		return false
	for tr: Dictionary in trains.values():
		if tr.get("station_id", "") == station_id or sec_ids.has(tr.get("section_id", "")):
			return false
		if tr.position.distance_to(st.position) * World.METRES_PER_UNIT < 40.0:
			return false
	return true

func purchase_train_error(station_id: String, economy, buildings: Dictionary) -> String:
	if not stations.has(station_id) or not buildings.has(station_id):
		return "Select a completed Rail Station"
	var b: Dictionary = buildings[station_id]
	if float(b.get("build_remaining", 0.0)) > 0.000001 or float(b.get("hp", 0.0)) <= 0.0:
		return "Station must be operational first"
	var st: Dictionary = stations[station_id]
	if float(st.get("purchase_remaining", -1.0)) >= 0.0:
		return "Train purchase already in progress"
	var cost_g := train_cost_gold()
	var cost_s := train_cost_steel()
	if economy != null:
		if economy.gold < cost_g:
			return "Needs %dg" % ceili(cost_g)
		if int(economy.stockpiles.get("steel", 0)) < cost_s:
			return "Needs %d Steel" % cost_s
	return ""

func start_purchase_train(station_id: String, economy, buildings: Dictionary, site_id := "") -> String:
	var err := purchase_train_error(station_id, economy, buildings)
	if err != "":
		return err
	var cost_g := train_cost_gold()
	var cost_s := train_cost_steel()
	if economy != null:
		if not economy.spend(cost_g):
			return "Needs %dg" % ceili(cost_g)
		if cost_s > 0 and not economy.spend_stockpile({"steel": cost_s}):
			economy.gold += cost_g
			return "Needs %d Steel" % cost_s
	var st: Dictionary = stations[station_id]
	st["purchase_remaining"] = train_seconds()
	st["purchase_site_id"] = site_id if site_id != "" else String(st.site_id)
	revision += 1
	return ""

func spawn_train(station_id: String, site_id := "") -> String:
	if not stations.has(station_id):
		return ""
	var st: Dictionary = stations[station_id]
	var id := "TR-%02d" % _next_train
	_next_train += 1
	var dir := station_axis_dir(st.get("axis", Vector2i.DOWN))
	var sec_id := station_center_section(station_id)
	var back_u := 80.0 / World.METRES_PER_UNIT
	var hp := train_health()
	var home := site_id if site_id != "" else String(st.get("site_id", ""))
	trains[id] = {
		"id": id,
		"side": String(st.get("side", "blue")),
		"site_id": home,
		"departure_site_id": home,
		"hp": hp,
		"max_hp": hp,
		"station_id": station_id,
		"section_id": sec_id,
		"position": st.position,
		"facing": dir,
		"trail": PackedVector2Array([st.position - dir * back_u, st.position]),
		"travelled_m": 0.0,
		"freight": {},
		"passengers": [],
		"order": {},
		"tail": [], # [section or junction node id, travelled_m at which the train's end has left it]
		"reserved": [], # Section and junction node ids granted ahead of the train.
	}
	for other: String in st.section_ids:
		if other != sec_id:
			trains[id].tail.append([other, train_length_m(trains[id])])
	revision += 1
	return id

func step_purchases(delta: float, buildings: Dictionary) -> Array[String]:
	var launched: Array[String] = []
	if delta <= 0.0:
		return launched
	for bid: String in stations.keys():
		var st: Dictionary = stations[bid]
		var rem := float(st.get("purchase_remaining", -1.0))
		if rem < 0.0:
			continue
		var b: Dictionary = buildings.get(bid, {})
		if b.is_empty() or float(b.get("hp", 0.0)) <= 0.0 or float(b.get("build_remaining", 0.0)) > 0.000001:
			continue
		rem = maxf(0.0, rem - delta)
		st["purchase_remaining"] = rem
		if rem <= 0.000001 and station_clear_for_spawn(bid):
			var tid := spawn_train(bid, String(st.get("purchase_site_id", st.site_id)))
			st["purchase_remaining"] = -1.0
			st["purchase_site_id"] = ""
			if tid != "":
				launched.append(tid)
			revision += 1
	return launched

func damage_train(train_id: String, amount: float) -> bool:
	if amount <= 0.0 or not trains.has(train_id):
		return false
	var tr: Dictionary = trains[train_id]
	tr.hp = maxf(0.0, float(tr.hp) - amount)
	if float(tr.hp) <= 0.000001:
		trains.erase(train_id)
		revision += 1
		return true
	return false

static func _reverse_points(pts: PackedVector2Array) -> PackedVector2Array:
	var out := PackedVector2Array()
	for i in range(pts.size() - 1, -1, -1):
		out.append(pts[i])
	return out

static func _slice_points(pts: PackedVector2Array, start_frac: float, end_frac: float) -> PackedVector2Array:
	var dists := _polyline_arc_lengths(pts)
	var total := dists[-1]
	var s0 := clampf(start_frac, 0.0, 1.0) * total
	var s1 := clampf(end_frac, 0.0, 1.0) * total
	var out := PackedVector2Array([_point_at_arc_m(pts, dists, s0)])
	if s1 >= s0:
		for i in range(1, pts.size() - 1):
			if dists[i] > s0 + 0.01 and dists[i] < s1 - 0.01:
				out.append(pts[i])
	else:
		for i in range(pts.size() - 2, 0, -1):
			if dists[i] < s0 - 0.01 and dists[i] > s1 + 0.01:
				out.append(pts[i])
	out.append(_point_at_arc_m(pts, dists, s1))
	return out

static func _nearest_frac(pts: PackedVector2Array, at: Vector2) -> float:
	var dists := _polyline_arc_lengths(pts)
	var total := dists[-1]
	if total <= 0.001:
		return 0.5
	var best_d2 := INF
	var best_s := 0.0
	for i in range(1, pts.size()):
		var seg := pts[i] - pts[i - 1]
		var len2 := seg.length_squared()
		var t := clampf((at - pts[i - 1]).dot(seg) / len2, 0.0, 1.0) if len2 > 1e-8 else 0.0
		var proj := pts[i - 1] + seg * t
		var d2 := proj.distance_squared_to(at)
		if d2 < best_d2:
			best_d2 = d2
			best_s = lerpf(dists[i - 1], dists[i], t)
	return best_s / total

static func _make_segment(section_id: String, pts: PackedVector2Array) -> Dictionary:
	var cum := _polyline_arc_lengths(pts)
	return {
		"section_id": section_id,
		"points": pts,
		"cum_m": cum,
		"length_m": float(cum[-1]),
	}

# ---------------------------------------------------------------- shared track (slice 7)
# A train holds the section under its head, what its length has not yet left, and what it has
# reserved ahead. Two trains never claim the same section or junction.

const LOCOMOTIVE_M := 20.0
const CAR_M := 15.2

# Matches the drawn consist: one flatcar per unit, one tank car for Fuel, one boxcar per other good.
static func train_length_m(tr: Dictionary) -> float:
	var cars: int = tr.get("passengers", []).size() + clean_freight(tr.get("freight", {})).size()
	return LOCOMOTIVE_M + CAR_M * maxi(1, cars)

func train_claiming(keys: Array, ignore_train := "") -> String:
	for tid: String in trains:
		if tid == ignore_train:
			continue
		var tr: Dictionary = trains[tid]
		if keys.has(tr.get("section_id", "")) or tr.get("reserved", []).any(func(k): return keys.has(k)) \
				or tr.get("tail", []).any(func(entry): return keys.has(entry[0])):
			return tid
	return ""

func shared_node(first: String, second: String) -> String:
	if not sections.has(first) or not sections.has(second):
		return ""
	var a: Dictionary = sections[first]
	var b: Dictionary = sections[second]
	if a.a == b.a or a.a == b.b:
		return a.a
	return a.b if a.b == b.a or a.b == b.b else ""

func is_junction(node_id: String) -> bool:
	return node_id != "" and degree(node_id) >= 3

# What must be free before the head enters segments[index]: that section, and if a junction is
# involved, everything through it until a stretch long enough to stop in clear of it.
func reservation_stretch(segments: Array, index: int, length_m: float) -> Array:
	var keys: Array = []
	var through := false
	var clear_m := 0.0
	var i := index
	while i < segments.size():
		var node := shared_node(segments[i - 1].section_id, segments[i].section_id)
		if is_junction(node):
			keys.append(node)
			through = true
			clear_m = 0.0
		keys.append(String(segments[i].section_id))
		clear_m += float(segments[i].length_m)
		i += 1
		if i >= segments.size() or is_junction(shared_node(segments[i - 1].section_id, segments[i].section_id)):
			continue
		if not through or clear_m >= length_m:
			break
	return keys

# Grants the stretch to `train_id`, or returns the id of the train in the way.
func reserve(train_id: String, segments: Array, index: int) -> String:
	var tr: Dictionary = trains[train_id]
	if tr.get("reserved", []).has(segments[index].section_id):
		return ""
	var keys := reservation_stretch(segments, index, train_length_m(tr))
	var blocker := train_claiming(keys, train_id)
	if blocker == "":
		if not tr.has("reserved"):
			tr["reserved"] = []
		tr.reserved.append_array(keys)
	return blocker

# The head moves from one section to the next after `travelled_m` metres in total.
func advance_head(tr: Dictionary, from_section: String, to_section: String, travelled_m: float) -> void:
	var until := travelled_m + train_length_m(tr)
	tr["tail"] = tr.get("tail", []).filter(func(entry): return entry[1] > travelled_m)
	tr.tail.append([from_section, until])
	var node := shared_node(from_section, to_section)
	if is_junction(node):
		tr.tail.append([node, until])
	tr.get("reserved", []).erase(to_section)
	tr.get("reserved", []).erase(node)

func wait_ticket() -> int:
	_next_wait += 1
	return _next_wait

# Blocked trains first, in the order they asked: freed track goes to the first request.
func train_step_order() -> Array:
	var ids := trains.keys()
	ids.sort_custom(func(a, b):
		var first := int(trains[a].get("wait", 0))
		var second := int(trains[b].get("wait", 0))
		if (first == 0) != (second == 0):
			return first != 0
		return first < second if first != second else String(a) < String(b))
	return ids

# True when waiting cannot help: the train in the way is parked, paused, or (through others) waiting on this one.
func route_deadlocked(train_id: String, blocker: String) -> bool:
	var seen := {train_id: true}
	var current := blocker
	while trains.has(current):
		var order: Dictionary = trains[current].get("order", {})
		if order.is_empty() or order.get("stopped", false):
			return true
		if not order.get("blocked", false):
			return false
		if seen.has(current):
			return true
		seen[current] = true
		current = String(order.get("blocker", ""))
	return false

# The station section under the yard centre, where trains stop. Splits change how many there are.
func station_center_section(station_id: String) -> String:
	var st: Dictionary = stations.get(station_id, {})
	for sid: String in st.get("section_ids", []):
		if float(_closest_on_polyline(sections[sid].points, st.position).dist_m) < 0.5:
			return sid
	return ""

# Segments along a station's own rails from `from_frac` of its `from_index` section to the yard centre.
func _station_leg(station_id: String, from_index: int, from_frac: float) -> Array:
	var st: Dictionary = stations[station_id]
	var ids: Array = st.section_ids
	var middle := ids.find(station_center_section(station_id))
	if middle < 0:
		return []
	var step := 1 if from_index < middle else -1
	var out: Array = []
	var index := from_index
	var start := from_frac
	while true:
		var sid := String(ids[index])
		var pts: PackedVector2Array = sections[sid].points
		var finish := _nearest_frac(pts, st.position) if index == middle else (1.0 if step > 0 else 0.0)
		var part := _slice_points(pts, start, finish)
		if index == from_index or polyline_length_m(part) > 0.05:
			out.append(_make_segment(sid, part))
		if index == middle:
			break
		index += step
		start = 0.0 if step > 0 else 1.0
	return out

# Builds ordered polyline segments from a train's current position/section to the center of `dest_station_id`,
# or empty Array if no currently operational path exists.
func plan_train_route(train: Dictionary, dest_station_id: String) -> Array:
	if not stations.has(dest_station_id):
		return []
	var st_dest: Dictionary = stations[dest_station_id]
	var dest_secs: Array = st_dest.get("section_ids", [])
	if station_center_section(dest_station_id) == "":
		return []
	var cur_sid := String(train.get("section_id", ""))
	if not sections.has(cur_sid) or sections[cur_sid].state != "operational":
		return []
	var cur_sec: Dictionary = sections[cur_sid]
	var cur_pos: Vector2 = train.position
	if cur_pos.distance_to(st_dest.position) * World.METRES_PER_UNIT < 1.0 and String(train.get("station_id", "")) == dest_station_id:
		return []
	var cur_frac := _nearest_frac(cur_sec.points, cur_pos)
	# Already on this station's rails: just run to the centre.
	if dest_secs.has(cur_sid):
		return _station_leg(dest_station_id, dest_secs.find(cur_sid), cur_frac)
	var best_len := INF
	var best_segs: Array = []
	for exit_end: Array in [[cur_sec.a, 0.0], [cur_sec.b, 1.0]]:
		var exit_node := String(exit_end[0])
		var exit_frac := float(exit_end[1])
		var first_pts := _slice_points(cur_sec.points, cur_frac, exit_frac)
		var first_len := polyline_length_m(first_pts)
		for entry_node: String in [st_dest.node_a, st_dest.node_b]:
			var node_path := shortest_path(exit_node, entry_node)
			if node_path.is_empty():
				continue
			# Never reverse back across the same current section right at start.
			if node_path.size() >= 2 and ((node_path[0] == cur_sec.a and node_path[1] == cur_sec.b) or (node_path[0] == cur_sec.b and node_path[1] == cur_sec.a)):
				continue
			var total_m := first_len
			var mid_secs: Array = []
			var valid := true
			for k in range(1, node_path.size()):
				var u := node_path[k - 1]
				var v := node_path[k]
				var chosen_sid := ""
				var chosen_len := INF
				for sid: String in sections:
					var s: Dictionary = sections[sid]
					if s.state == "operational" and ((s.a == u and s.b == v) or (s.a == v and s.b == u)):
						if float(s.length_m) < chosen_len:
							chosen_len = float(s.length_m)
							chosen_sid = sid
				if chosen_sid == "":
					valid = false
					break
				var s_dict: Dictionary = sections[chosen_sid]
				var s_pts: PackedVector2Array = s_dict.points if s_dict.a == u else _reverse_points(s_dict.points)
				total_m += float(s_dict.length_m)
				mid_secs.append(_make_segment(chosen_sid, s_pts))
			if not valid:
				continue
			# Append destination station lead-in to center of middle section.
			var from_a: bool = entry_node == st_dest.node_a
			var lead_segs := _station_leg(dest_station_id, 0 if from_a else dest_secs.size() - 1, 0.0 if from_a else 1.0)
			for ls: Dictionary in lead_segs:
				total_m += float(ls.length_m)
			if total_m < best_len:
				best_len = total_m
				best_segs = []
				# Kept even at zero length: leaving a section must always pass the track-claim check.
				best_segs.append(_make_segment(cur_sid, first_pts))
				best_segs.append_array(mid_secs)
				best_segs.append_array(lead_segs)
	return best_segs

static func sample_trail(trail: PackedVector2Array, back_m: float) -> Dictionary:
	if trail.is_empty():
		return {"position": Vector2.ZERO, "dir": Vector2.DOWN}
	if trail.size() == 1:
		return {"position": trail[0], "dir": Vector2.DOWN}
	var rem := maxf(0.0, back_m)
	for i in range(trail.size() - 1, 0, -1):
		var a := trail[i - 1]
		var b := trail[i]
		var seg_m := a.distance_to(b) * World.METRES_PER_UNIT
		var dir := (b - a).normalized() if seg_m > 0.0001 else Vector2.DOWN
		if rem <= seg_m or seg_m <= 0.0001:
			var t := clampf(rem / maxf(seg_m, 0.0001), 0.0, 1.0)
			return {"position": b.lerp(a, t), "dir": dir}
		rem -= seg_m
	var tail_dir := (trail[1] - trail[0]).normalized()
	if tail_dir == Vector2.ZERO:
		tail_dir = Vector2.DOWN
	return {"position": trail[0] - tail_dir * (rem / World.METRES_PER_UNIT), "dir": tail_dir}

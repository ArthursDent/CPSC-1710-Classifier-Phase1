extends Control

# Player planning overlay: fixed-pixel marks stay readable at strategic zoom.
# All state is derived from friendly orders and the world's fog-filtered target
# tags. Nothing is written to the simulation or included in saves.
const GOLD := Color("#f2d16b")
const MOVE := Color("#69dfd0")
const ATTACK := Color("#ff8270")
const EDGE := Color("#101719")
const ActionBars = preload("res://world/action_bars.gd")
const Training = preload("res://campaign/training.gd")
const BAR := Vector2(28,4)
var bars: Array[Dictionary] = [] # Loading bars over the player's own timed actions.
var areas: Array[Rect2] = [] # ISR search rectangles: the one being dragged, and those of the selection.
var world
var selections: Array[Dictionary] = []
var movements: Array[Dictionary] = []
var targets: Array[Dictionary] = []
var attacks: Array[Dictionary] = []
var experience: Array[Dictionary] = []
var route_cache := {}
var recent := {}
var route_rebuilds := 0

func _init(owner_world) -> void:
	world = owner_world
	name = "BattlefieldFeedback"
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	focus_mode = Control.FOCUS_NONE
	world.hud.add_child(self)
	world.hud.move_child(self,0) # Below HUD panels, above the battlefield/fog.

func sync() -> void:
	selections.clear()
	movements.clear()
	targets.clear()
	attacks.clear()
	experience.clear()
	bars.clear()
	areas.clear()
	visible = not world.spectator_mode
	var keep := {}
	if visible:
		for id: String in world.selected_units():
			var unit: Dictionary = world.player_units().get(id,{})
			if unit.is_empty() or float(unit.hp) <= 0: continue
			var flying: bool = unit.kind == "large_drone" and not unit.get("landed",false)
			var at: Vector3 = world.ground(unit.position,world.flight_height(unit) if flying else 1.5)
			selections.append({"id":id,"at":at,"radius":world._unit_visual_radius(unit)})
			if unit.get("destination") == null: continue
			var route: PackedVector2Array = unit.route
			var destination: Vector2 = unit.destination
			keep[id] = true
			if not route_cache.has(id) or route_cache[id].route != route or route_cache[id].destination != destination:
				route_rebuilds += 1
				var points: Array[Vector3] = []
				for point: Vector2 in route: points.append(world.ground(point,1.5))
				if route.is_empty() or not route[-1].is_equal_approx(destination): points.append(world.ground(destination,1.5))
				route_cache[id] = {"route":route.duplicate(),"destination":destination,"points":points}
			var key := "move:"+id
			_remember(key,destination)
			var move_label := "MOVE"
			if unit.get("capture","") != "": move_label = "CAPTURE"
			elif unit.has("bound_drill"): move_label = "BOUND"
			elif unit.get("seeking_cover",false): move_label = "COVER"
			elif unit.get("attack_move",false): move_label = "ATTACK MOVE"
			var movement := {"id":id,"start":world.ground(unit.position,1.5),"points":route_cache[id].points,
				"destination":world.ground(destination,1.5),"key":key,"label":move_label}
			if unit.has("paradrop"): # Drop leg, then a faint return leg to where the C-130 will land.
				movement.label = "PARADROP"
				var site: String = world.forces.landing_site(unit)
				var buildings: Dictionary = world.forces._own_buildings(unit)
				if buildings.has(site): movement["home"] = world.ground(world.forces.unit_pad(unit,buildings[site]),1.5)
			movements.append(movement)
		for id: String in world.selected_units():
			var unit: Dictionary = world.player_units().get(id,{})
			var area: Variant = unit.get("search",unit.get("search_area",{})).get("area")
			if area != null and not areas.has(area): areas.append(area)
		if world.search_from != null: areas.append(Rect2(world.search_from,Vector2.ZERO).expand(world.search_to))
		# These tags have already excluded hidden, last-seen and dead targets.
		for id: String in world.target_marks:
			var target: Dictionary = world.forces._combatant(id)
			if target.is_empty(): continue
			var key := "target:"+id
			_remember(key,id)
			var lift: float = world.flight_height(target) if target.get("kind","") == "large_drone" and not target.get("landed",false) else 1.5
			targets.append({"id":id,"at":world.ground(target.position,lift),"key":key})
		# Attack orders connect each selected formation to its observed target.
		for selected: Dictionary in selections:
			var focus_id: String = world.attack_target_of(world.player_units()[selected.id])
			for target: Dictionary in targets:
				if target.id == focus_id:
					attacks.append({"id":selected.id,"target":focus_id,"from":selected.at,"to":target.at})
		if world.altitude < world.MODEL_CUTOFF:
			var rosters := [world.player_units(),world.forces._enemies if world.player_side() == "blue" else world.forces._units]
			for side in rosters.size():
				var roster: Dictionary = rosters[side]
				for unit: Dictionary in roster.values():
					if unit.get("hp",0.0) <= 0.0 or not world.forces.Combat.has_level(unit): continue
					if side == 1 and not world.forces._visible.has(unit.id): continue
					var combat: int = world.forces.Combat.unit_level(unit)
					var training := training_level(unit)
					# Keep unselected recruits quiet; show earned levels and selected units.
					if combat == 1 and training <= 1 and not world.is_selected(unit.id): continue
					experience.append({"id":unit.id,"at":world.ground(unit.position,6.0),"combat":combat,"training":training})
	if visible and world.altitude < world.MODEL_CUTOFF: bars = ActionBars.collect(world)
	for id: String in route_cache.keys():
		if not keep.has(id): route_cache.erase(id)
	var used := {}
	for marker: Dictionary in movements+targets: used[marker.key] = true
	for key: String in recent.keys():
		if not used.has(key): recent.erase(key)
	queue_redraw()

func _remember(key: String, value: Variant) -> void:
	if not recent.has(key) or recent[key].value != value:
		recent[key] = {"value":value,"time":Time.get_ticks_msec()}

func _process(_delta: float) -> void:
	# Projection follows the camera even while the simulation is paused.
	if visible and (not selections.is_empty() or not targets.is_empty() or not bars.is_empty() or not areas.is_empty() or not experience.is_empty()): queue_redraw()

static func training_level(unit: Dictionary) -> int:
	if unit.get("variant","") not in Training.PRODUCTS: return 0
	var per_extra: float = Training.setting("training_bonus_per_extra",0.1)
	return clampi(1+floori(float(unit.get("training",0.0))/maxf(0.000001,per_extra)+0.00001),1,3)

func _screen(at: Vector3) -> Variant:
	if world.camera.is_position_behind(at): return null
	return world.camera.unproject_position(at)

func _line(a: Vector2, b: Vector2, color: Color, width := 1.5) -> void:
	draw_line(a,b,EDGE,width+2,true)
	draw_line(a,b,color,width,true)

func _brackets(at: Vector2, radius: float, color: Color) -> void:
	var arm := minf(9,radius*0.65)
	for x: float in [-1.0,1.0]:
		for y: float in [-1.0,1.0]:
			var corner := at+Vector2(x,y)*radius
			_line(corner,corner-Vector2(x*arm,0),color,2)
			_line(corner,corner-Vector2(0,y*arm),color,2)

func _pulse(key: String) -> float:
	if not recent.has(key): return 0
	return maxf(0,1.0-(Time.get_ticks_msec()-int(recent[key].time))/650.0)

# The rectangle on the ground, each side stepped so it follows the terrain.
func _draw_area(area: Rect2) -> void:
	var corners := [area.position,Vector2(area.end.x,area.position.y),area.end,Vector2(area.position.x,area.end.y)]
	var previous: Variant = _screen(world.ground(corners[0],2.0))
	for side in 4:
		for step in range(1,9):
			var next: Variant = _screen(world.ground(corners[side].lerp(corners[(side+1)%4],step/8.0),2.0))
			if previous != null and next != null: _line(previous,next,Color(MOVE,0.85),1.5)
			previous = next

func _draw() -> void:
	for area: Rect2 in areas: _draw_area(area)
	for attack: Dictionary in attacks:
		var a: Variant = _screen(attack.from)
		var b: Variant = _screen(attack.to)
		if a == null or b == null or a.distance_to(b) < 1.0: continue
		_line(a,b,Color(ATTACK,0.9),2.0)
		var direction: Vector2 = (b-a).normalized()
		for side: float in [-1.0,1.0]:
			_line(b,b-direction.rotated(side*0.5)*10.0,ATTACK,2.0)
	for badge: Dictionary in experience:
		if not world.ranges_held: break
		var at: Variant = _screen(badge.at)
		if at == null: continue
		var font := get_theme_default_font()
		var point: Vector2 = at+Vector2(-18,26)
		var combat_text := "C%d" % badge.combat
		draw_string_outline(font,point,combat_text,HORIZONTAL_ALIGNMENT_LEFT,-1,12,4,EDGE)
		draw_string(font,point,combat_text,HORIZONTAL_ALIGNMENT_LEFT,-1,12,GOLD)
		if badge.training > 0:
			var training_text := "T%d" % badge.training
			point.x += 24
			draw_string_outline(font,point,training_text,HORIZONTAL_ALIGNMENT_LEFT,-1,12,4,EDGE)
			draw_string(font,point,training_text,HORIZONTAL_ALIGNMENT_LEFT,-1,12,MOVE)
	for movement: Dictionary in movements:
		var m_tint := GOLD if movement.label == "BOUND" else MOVE
		var previous: Variant = _screen(movement.start)
		for point: Vector3 in movement.points:
			var next: Variant = _screen(point)
			if previous != null and next != null: _line(previous,next,Color(m_tint,0.75),1.5 if movement.label == "BOUND" else 1.0)
			previous = next
		if movement.has("home"):
			var a: Variant = _screen(movement.destination)
			var b: Variant = _screen(movement.home)
			if a != null and b != null: draw_dashed_line(a,b,Color(MOVE,0.45),1.0,6.0)
	# Keep nearby formation slots separate in the simulation, but cluster their
	# destination labels on screen so a group move doesn't produce stacked text.
	var clusters: Array[Dictionary] = []
	for movement: Dictionary in movements:
		var point: Variant = _screen(movement.destination)
		if point == null: continue
		draw_circle(point,3.5,EDGE)
		draw_circle(point,2,MOVE) # Exact formation slots remain visible beside the group label.
		var match_cluster := -1
		for i in clusters.size():
			if clusters[i].label == movement.label and clusters[i].at.distance_to(point) < 48:
				match_cluster = i
				break
		if match_cluster < 0:
			clusters.append({"at":point,"count":1,"label":movement.label,"pulse":_pulse(movement.key)})
		else:
			var cluster: Dictionary = clusters[match_cluster]
			cluster.at = (cluster.at*cluster.count+point)/(cluster.count+1)
			cluster.count += 1
			cluster.pulse = maxf(cluster.pulse,_pulse(movement.key))
	for cluster: Dictionary in clusters:
		var c_tint := GOLD if cluster.label == "BOUND" else MOVE
		var at: Vector2 = cluster.at
		var radius: float = 6+cluster.pulse*5
		draw_arc(at,radius,0,TAU,24,EDGE,4,true)
		draw_arc(at,radius,0,TAU,24,c_tint,2,true)
		_line(at-Vector2(3,0),at+Vector2(3,0),c_tint,1)
		_line(at-Vector2(0,3),at+Vector2(0,3),c_tint,1)
		var text: String = cluster.label+(" ×%d" % cluster.count if cluster.count > 1 else "")
		var font := get_theme_default_font()
		draw_string_outline(font,at+Vector2(11,-8),text,HORIZONTAL_ALIGNMENT_LEFT,-1,11,4,EDGE)
		draw_string(font,at+Vector2(11,-8),text,HORIZONTAL_ALIGNMENT_LEFT,-1,11,c_tint)
	for selected: Dictionary in selections:
		var at: Variant = _screen(selected.at)
		if at == null: continue
		var edge: Variant = _screen(selected.at+world.camera.global_basis.x*float(selected.radius))
		var radius: float = clampf(at.distance_to(edge) if edge != null else 8,8,40)
		_brackets(at,radius+3,GOLD)
	for target: Dictionary in targets:
		var at: Variant = _screen(target.at)
		if at != null: _brackets(at,14+_pulse(target.key)*4,ATTACK)
	var drawn: Array[Rect2] = [] # One bar where several would pile up (a line of wall pieces seen from far off).
	var footer_y: float = get_viewport_rect().size.y - 38.0
	for bar: Dictionary in bars:
		var at: Variant = _screen(bar.at)
		if at == null or at.y > footer_y: continue
		var rect := Rect2(at-Vector2(BAR.x*0.5,BAR.y+6),BAR)
		if drawn.any(func(other: Rect2) -> bool: return other.intersects(rect)): continue
		drawn.append(rect)
		draw_rect(rect.grow(1),EDGE)
		draw_rect(Rect2(rect.position,Vector2(BAR.x*float(bar.done),BAR.y)),GOLD)

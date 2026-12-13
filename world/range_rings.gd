extends RefCounted

# Player-only, held-Shift overlay. Never changes observation or targeting.
const World = preload("res://shared/world.gd")
const Data = preload("res://campaign/production_data.gd")
const COLORS := {"ground":Color("#f5cf79"),"high":Color("#ffb35c"),"air":Color("#7de5ef"),"control":Color("#9ee899")}
var world
var root := Node3D.new()
var nodes := {}
var materials := {}
var rebuilds := 0

func _init(owner_world) -> void:
	world = owner_world
	root.name = "RangeRings"
	root.visible = false
	world.add_child(root)
	for kind: String in COLORS:
		var material: StandardMaterial3D = world._flat(Color(COLORS[kind],0.95))
		material.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
		material.no_depth_test = true
		material.cull_mode = BaseMaterial3D.CULL_DISABLED
		material.render_priority = 110 # Player planning overlay above the fog.
		materials[kind] = material

func _add(result: Dictionary, id: String, kind: String, center: Vector2, radius: float, label: String) -> void:
	if radius > 0.0 and is_finite(radius):
		result[id] = {"kind":kind,"center":center,"radius":radius,"label":label}

func _control(result: Dictionary, operator: Dictionary, radius: float, maximum := false) -> void:
	_add(result,operator.id+":control:"+str(radius),"control",operator.position,radius,"UAV control (max)" if maximum else "UAV control")

func _unit(result: Dictionary, unit: Dictionary) -> void:
	if unit.is_empty() or float(unit.get("hp",0.0)) <= 0.0: return
	var f = world.forces
	if unit.get("variant","") == "mobile_radar":
		_add(result,unit.id+":radar","air",unit.position,f.radar_range(unit),"Radar")
	if unit.get("drone_role","") != "":
		var operator: Dictionary = world.player_units().get(unit.get("operator",""),{})
		if not operator.is_empty(): _control(result,operator,float(unit.get("mission_range",operator.get("fire_range",300.0))))
		return
	if unit.get("has_drone",false):
		var airborne := false
		for id: String in unit.get("drones",{}).values():
			var drone: Dictionary = world.player_units().get(id,{})
			if drone.is_empty(): continue
			airborne = true
			_control(result,unit,float(drone.get("mission_range",unit.get("fire_range",300.0))))
		if not airborne:
			var quality := 1.0+float(unit.get("training",0.0))
			var radius := float(unit.get("fire_range",0.0))*quality
			if not unit.has("drone_size"):
				var level := clampi(world.production_view.production.uav_level(),1,3)
				radius = float(f.drone_spec("isr",Data.UAV_SIZES[level-1]).range)*quality
			_control(result,unit,radius,true)
		return
	if not unit.get("unarmed",false) and unit.kind != "large_drone":
		var ground: float = unit.get("fire_range",0.0) if unit.has("artillery") else f.direct_reach(unit)
		ground = maxf(ground,float(unit.get("secondary",{}).get("range",0.0)))
		_add(result,unit.id+":ground","ground",unit.position,ground,"Ground")
		if world.on_high_ground(unit):
			_add(result,unit.id+":downhill","high",unit.position,f.direct_reach(unit)*(1.0+f.Combat.ELEVATION_RANGE),"High ground · max downhill")
	var aa: Dictionary = f.AntiAir.sheet(unit)
	if not aa.is_empty():
		var reach := float(aa.range)/Data.SHEET_UNITS_PER_MAP_UNIT*float(Data.SETTINGS.range_scale)*(1.0+float(unit.get("training",0.0)))
		_add(result,unit.id+":air","air",unit.position,reach,"Anti-air")
	elif unit.get("electronic_warfare",false):
		_add(result,unit.id+":air","air",unit.position,float(unit.fire_range),"EW %s · Small UAVs" % ("ON" if unit.get("ew_active",true) else "OFF"))

func collect() -> Dictionary:
	var result := {}
	for id: String in world.selected_units(): _unit(result,world.player_units().get(id,{}))
	if not world.selected_units().is_empty(): return result
	var p = world.production_view.production
	var building: Dictionary = p.buildings.get(world.production_view.selected,{})
	if building.get("kind","") == "antiair_battery" and float(building.get("hp",0.0)) > 0.0 and p.operational(building.id):
		var aa: Dictionary = world.forces.AntiAir.sheet(building)
		_add(result,building.id+":air","air",building.position,float(aa.range)/Data.SHEET_UNITS_PER_MAP_UNIT*float(Data.SETTINGS.range_scale),"Anti-air")
	return result

func sync(held: bool) -> void:
	if world.spectator_mode:
		root.visible = false
		return
	if not held and not world.selected_units().any(func(id): return world.player_units().get(id,{}).get("electronic_warfare",false)):
		root.visible = false
		return
	var specs := collect()
	if not held:
		for id: String in specs.keys():
			var unit: Dictionary = world.player_units().get(id.get_slice(":",0),{})
			if not unit.get("electronic_warfare",false): specs.erase(id)
	root.visible = not specs.is_empty()
	for id: String in nodes.keys():
		if not specs.has(id):
			nodes[id].root.queue_free()
			nodes.erase(id)
	var width := clampf(float(world.altitude)*0.003,0.9,24.0)
	for id: String in specs:
		var spec: Dictionary = specs[id]
		if not nodes.has(id):
			var group := Node3D.new()
			root.add_child(group)
			var ring := MeshInstance3D.new()
			ring.mesh = ArrayMesh.new()
			ring.material_override = materials[spec.kind]
			ring.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
			group.add_child(ring)
			var label: Label3D = world._label("",Vector3.ZERO,22,COLORS[spec.kind])
			world.remove_child(label)
			group.add_child(label)
			nodes[id] = {"root":group,"ring":ring,"label":label,"key":[]}
		var view: Dictionary = nodes[id]
		view["spec"] = spec
		var key := [spec.center,spec.radius,spec.label,width]
		if view.key == key: continue
		view.key = key
		_build(view,spec,width)

func _build(view: Dictionary, spec: Dictionary, width: float) -> void:
	rebuilds += 1
	var center := World.to_metres(spec.center)
	var radius: float = spec.radius*World.METRES_PER_UNIT
	var base: float = world.height_at(center)
	view.root.position = Vector3(center.x,base,center.y)
	var segments := clampi(ceili(TAU*radius/12.0),64,512)
	var vertices := PackedVector3Array()
	var indices := PackedInt32Array()
	for i in segments:
		var direction := Vector2.from_angle(TAU*i/segments)
		for edge: float in [-0.5,0.5]:
			var offset := direction*(radius+width*edge)
			vertices.append(Vector3(offset.x,world.height_at(center+offset)-base+1.5,offset.y))
		var next := (i+1)%segments
		indices.append_array(PackedInt32Array([i*2,next*2+1,i*2+1,i*2,next*2,next*2+1]))
	var arrays := []
	arrays.resize(Mesh.ARRAY_MAX)
	arrays[Mesh.ARRAY_VERTEX] = vertices
	arrays[Mesh.ARRAY_INDEX] = indices
	var mesh: ArrayMesh = view.ring.mesh
	mesh.clear_surfaces()
	mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES,arrays)
	var north := center+Vector2(0,-radius)
	view.label.position = Vector3(0,world.height_at(north)-base+5.0,-radius)
	view.label.text = "%s · %s" % [spec.label,("%.2f km" % (radius/1000.0)) if radius >= 1000.0 else ("%d m" % roundi(radius))]

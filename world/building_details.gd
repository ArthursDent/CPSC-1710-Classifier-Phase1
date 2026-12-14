extends RefCounted

# Architectural finish and Air Factory apron lines for buildings, plus box helpers shared by VehicleModels.
const DARK := Color("#2b2f2c")
static var _concrete: NoiseTexture2D

static func decorate(body: MeshInstance3D, _kind: String, size: Vector3, height: float) -> void:
	_shell(body,size,height*0.5)

# The Air Factory's airfield (playtest item 13): an apron with four marked parking slots, matching
# ProductionData.airfield_rect and air_slot. The concrete is the building pad; these are the painted slot lines.
# `ground` maps a local offset in metres to the local height of the pad there.
static var _airfield_paint: StandardMaterial3D

static func airfield(parent: Node3D, ground: Callable) -> void:
	const Data = preload("res://campaign/production_data.gd")
	var m := 4000.0/960.0
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	var add_strip := func(size: Vector3, at: Vector3) -> void:
		var hx := size.x*0.5
		var hz := size.z*0.5
		var y := at.y+size.y*0.5
		var a := Vector3(at.x-hx,y,at.z-hz)
		var b := Vector3(at.x+hx,y,at.z-hz)
		var c := Vector3(at.x+hx,y,at.z+hz)
		var d := Vector3(at.x-hx,y,at.z+hz)
		st.set_normal(Vector3.UP)
		st.add_vertex(a); st.add_vertex(b); st.add_vertex(c)
		st.add_vertex(a); st.add_vertex(c); st.add_vertex(d)
	for slot in Data.AIR_SLOTS:
		var at := Data.air_slot(Vector2.ZERO,slot)*m
		var half := Data.AIR_SLOT_M*0.5-1.0
		for side in [-half,half]:
			add_strip.call(Vector3(0.4,0.1,Data.AIR_SLOT_M-2.0),Vector3(at.x+side,ground.call(at+Vector2(side,0))+0.1,at.y))
		add_strip.call(Vector3(5.0,0.1,0.4),Vector3(at.x,ground.call(at+Vector2(0,half))+0.1,at.y+half))
	if _airfield_paint == null:
		_airfield_paint = _material(Color("#d8d2c0"))
	var lines := MeshInstance3D.new()
	lines.name = "AirfieldLines"
	lines.mesh = st.commit()
	lines.material_override = _airfield_paint
	lines.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	parent.add_child(lines)

# Shared architectural finish. Both factions use this helper. These details are
# children of the rising body, so the existing construction ghost can hide them.
static func _shell(body: MeshInstance3D, size: Vector3, top: float) -> void:
	if _concrete == null:
		_concrete = NoiseTexture2D.new()
		_concrete.width = 128
		_concrete.height = 128
		_concrete.seamless = true
		var noise := FastNoiseLite.new()
		noise.seed = 714
		noise.frequency = 0.06
		_concrete.noise = noise
		var ramp := Gradient.new()
		ramp.set_color(0,Color(0.82,0.82,0.80))
		ramp.set_color(1,Color(1.0,1.0,0.98))
		_concrete.color_ramp = ramp
	var wall := body.material_override as StandardMaterial3D
	if wall != null:
		wall.albedo_texture = _concrete
		wall.uv1_triplanar = true
		wall.uv1_scale = Vector3.ONE*0.18
		wall.roughness = 0.95
	var trim := Node3D.new()
	trim.name = "ArchitecturalFinish"
	body.add_child(trim)
	# Raised plinth and recessed dark roof give the box a grounded, layered outline.
	_box(trim,Vector3(size.x+0.35,1.0,size.z+0.35),Vector3(0,-top+0.5,0),Color("#555750"))
	_box(trim,Vector3(size.x+0.7,0.55,size.z+0.7),Vector3(0,top-0.12,0),Color("#a4a498"))
	_box(trim,Vector3(size.x-0.8,0.18,size.z-0.8),Vector3(0,top+0.22,0),DARK)
	for side in [-1.0,1.0]:
		_box(trim,Vector3(size.x+0.8,0.65,0.35),Vector3(0,top+0.45,side*(size.z*0.5+0.12)),Color("#757a71"))
		_box(trim,Vector3(0.35,0.65,size.z+0.8),Vector3(side*(size.x*0.5+0.12),top+0.45,0),Color("#757a71"))
		for end in [-1.0,1.0]:
			_box(trim,Vector3(0.55,top*2.0,0.55),Vector3(side*(size.x*0.5-0.15),0,end*(size.z*0.5-0.15)),Color("#a4a498"))
		# Side-wall panels, separated by structural ribs rather than a flat slab.
		for i in 3:
			_box(trim,Vector3(0.22,top*2.0-1.0,0.28),Vector3(side*(size.x*0.5+0.12),0,size.z*(i-1)/3.0),Color("#656d61"))

static func _material(color: Color) -> StandardMaterial3D:
	var material := StandardMaterial3D.new()
	material.albedo_color = color
	material.roughness = 0.85
	return material

static func _add(parent: Node3D, mesh: Mesh, at: Vector3, color: Color, rotation := Vector3.ZERO) -> MeshInstance3D:
	var node := MeshInstance3D.new()
	node.mesh = mesh
	node.position = at
	node.rotation = rotation
	node.material_override = _material(color)
	parent.add_child(node)
	return node

static func _box(parent: Node3D, size: Vector3, at: Vector3, color: Color) -> MeshInstance3D:
	var mesh := BoxMesh.new()
	mesh.size = size
	return _add(parent,mesh,at,color)

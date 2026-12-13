extends Node3D

# Vehicle Ammunition Cache stowage (planning/tech-tree-art.md #22). Render only: two strapped ammo crates on the
# hull's rear deck, shown while the vehicle still carries its spare reload. Built from primitives; no asset file.
const CRATE := Vector3(0.42,0.26,0.62)
static var _paint: StandardMaterial3D
static var _strap: StandardMaterial3D

func _init() -> void:
	name = "AmmoCacheCrates"
	if _paint == null:
		_paint = StandardMaterial3D.new()
		_paint.albedo_color = Color(0.36,0.37,0.24)
		_paint.roughness = 0.85
		_strap = StandardMaterial3D.new()
		_strap.albedo_color = Color(0.08,0.08,0.07)
	for i in 2:
		var x := (i-0.5)*(CRATE.x+0.04)
		_part(CRATE,Vector3(x,CRATE.y*0.5,0),_paint)
		_part(Vector3(CRATE.x*0.5,0.03,0.07),Vector3(x,CRATE.y+0.015,0),_strap) # Lid handle.
	_part(Vector3(CRATE.x*2+0.1,CRATE.y+0.02,0.05),Vector3(0,CRATE.y*0.5,-0.15),_strap) # Tie-down straps.
	_part(Vector3(CRATE.x*2+0.1,CRATE.y+0.02,0.05),Vector3(0,CRATE.y*0.5,0.15),_strap)

func _part(size: Vector3, at: Vector3, material: Material) -> void:
	var mesh := MeshInstance3D.new()
	mesh.mesh = BoxMesh.new()
	mesh.mesh.size = size
	mesh.material_override = material
	mesh.position = at
	add_child(mesh)

# Rear quarter of the hull, on the far side from the drone-defense turret, lowered onto the deck or bed.
# `turret` (gun turret or radar head) is left out so the crates ride the hull, not the turret roof.
static func mount(hull: Node3D, front_minus_z: bool, turret: Node3D = null) -> Node3D:
	var crates := new()
	var box := AABB()
	var first := true
	for part: MeshInstance3D in _hull_parts(hull,turret):
		var bounds: AABB = hull.global_transform.affine_inverse()*part.global_transform*part.get_aabb()
		box = bounds if first else box.merge(bounds)
		first = false
	var rear := 1.0 if front_minus_z else -1.0
	var at := Vector3(box.get_center().x-box.size.x*0.2,box.end.y,box.get_center().z+rear*box.size.z*0.38)
	at.y = deck_y(hull,at,turret)
	crates.position = at
	crates.rotation.y = PI*0.5 # Long side across the hull.
	hull.add_child(crates)
	return crates

# Highest hull triangle under `at` (XZ) at or below at.y; vertex probes miss large flat low-poly decks.
static func deck_y(hull: Node3D, at: Vector3, turret: Node3D = null) -> float:
	var best := -INF
	var p := Vector2(at.x,at.z)
	for part: MeshInstance3D in _hull_parts(hull,turret):
		var placement: Transform3D = hull.global_transform.affine_inverse()*part.global_transform
		var faces := part.mesh.get_faces()
		for i in range(0,faces.size(),3):
			var a: Vector3 = placement*faces[i]
			var b: Vector3 = placement*faces[i+1]
			var c: Vector3 = placement*faces[i+2]
			var area := (b.x-a.x)*(c.z-a.z)-(c.x-a.x)*(b.z-a.z)
			if absf(area) < 1e-9: continue
			var u := ((b.x-p.x)*(c.z-p.y)-(c.x-p.x)*(b.z-p.y))/area
			var v := ((c.x-p.x)*(a.z-p.y)-(a.x-p.x)*(c.z-p.y))/area
			if u < 0.0 or v < 0.0 or u+v > 1.0: continue
			var y := u*a.y+v*b.y+(1.0-u-v)*c.y
			if y <= at.y+0.001: best = maxf(best,y)
	return at.y if best == -INF else best

static func _hull_parts(hull: Node3D, turret: Node3D) -> Array:
	var keep := func(m: MeshInstance3D) -> bool: return m.name != "TeamMarking" and m.mesh != null and (turret == null or not (m == turret or turret.is_ancestor_of(m)))
	return hull.find_children("*","MeshInstance3D",true,false).filter(keep)

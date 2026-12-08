extends SceneTree

const Underlay = preload("res://world/unit_underlay.gd")
const Map = preload("res://shared/two_site_map.gd")
var failures := 0
var samples := 0

func check(ok: bool, label: String) -> void:
	if not ok:
		failures += 1
		printerr(label)

func height(point: Vector2) -> float:
	samples += 1
	return surface_height(point)

func surface_height(point: Vector2) -> float:
	return point.x*0.25-point.y*0.1+sin(point.x*0.05)*2.0

# The headless renderer ignores in-place vertex updates, so there the draping is checked directly.
# Run without --headless to check the uploaded mesh after a move.
func uploaded(node: MeshInstance3D, at: Vector2, radius: float, base: float, surface: Callable) -> PackedVector3Array:
	if DisplayServer.get_name() == "headless": return Underlay.drape(at,radius,base,surface)
	return node.mesh.surface_get_arrays(0)[Mesh.ARRAY_VERTEX]

func geometry(node: MeshInstance3D, at: Vector2, radius: float, base: float) -> void:
	check(node.mesh.get_surface_count() == 1,"One disc surface after every move")
	var arrays: Array = node.mesh.surface_get_arrays(0)
	var vertices := uploaded(node,at,radius,base,surface_height)
	var uv: PackedVector2Array = arrays[Mesh.ARRAY_TEX_UV]
	var indices: PackedInt32Array = arrays[Mesh.ARRAY_INDEX]
	check(vertices.size() == 49 and indices.size() == 240,"Disc shares ring vertices without degenerate centre triangles")
	var valid := true
	for i in vertices.size():
		var offset := Vector2(vertices[i].x,vertices[i].z)
		valid = valid and offset.length() <= radius+0.001
		valid = valid and absf(vertices[i].y-(surface_height(at+offset)-base+0.35)) < 0.001
		valid = valid and uv[i].distance_to(offset/radius*0.5+Vector2.ONE*0.5) < 0.001
	check(valid,"Every vertex follows terrain at its current world position and keeps the disc UV")
	var winding := true
	for i in range(0,indices.size(),3):
		var a := vertices[indices[i]]
		var b := vertices[indices[i+1]]
		var c := vertices[indices[i+2]]
		winding = winding and (b-a).cross(c-a).y > 0.0
	check(winding,"All triangles cover the disc with consistent upward winding")

func _initialize() -> void:
	var node := Underlay.create(false,false)
	var at := Vector2(400,250)
	var base := surface_height(at)
	Underlay.sync(node,at,18.0,base,height)
	geometry(node,at,18.0,base)
	check(node.mesh.surface_get_arrays(0)[Mesh.ARRAY_VERTEX] == Underlay.drape(at,18.0,base,surface_height),"First build uploads the draped vertices")
	var sampled := samples
	Underlay.sync(node,at,18.0,base,height)
	check(samples == sampled,"Stationary disc reuses its terrain mesh without sampling")
	var mesh_id := node.mesh.get_instance_id()
	at += Vector2(7,3)
	base = surface_height(at)
	Underlay.sync(node,at,18.0,base,height)
	geometry(node,at,18.0,base)
	check(samples-sampled == 49 and node.mesh.get_instance_id() == mesh_id,"Moving disc samples each shared vertex once and reuses its mesh resource")
	Underlay.sync(node,at,24.0,base,height)
	geometry(node,at,24.0,base)
	Underlay.sync(node,at,24.0,base+2.0,height)
	geometry(node,at,24.0,base+2.0)
	# On the Fronts map the disc is draped in C#: it must match the per-vertex GDScript result bit for bit.
	Map.configure(true,true)
	for spot: Vector2 in [Vector2(3000,2000),Vector2(5210.5,1333.25),Vector2(800,3100)]:
		var ground := Map.height_at(spot)
		Underlay.sync(node,spot,18.0,ground,Callable())
		var vertices := uploaded(node,spot,18.0,ground,Callable())
		var expected := PackedVector3Array()
		for point: Vector2 in Underlay._points:
			var offset := point*18.0
			expected.append(Vector3(offset.x,Map.height_at(spot+offset)-ground+0.35,offset.y))
		check(vertices == expected,"Fronts disc matches per-vertex draping at %s" % spot)
	Map.configure(false)
	node.free()
	if failures == 0: print("PASS: shared underlay vertices, moving terrain contact, UVs, winding and stationary cache")
	quit(1 if failures else 0)

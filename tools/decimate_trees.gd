extends SceneTree

# Explicit authoring command, never called by gameplay. Takes each Poly Haven tree imported from
# assets/third_party/polyhaven_trees and writes two compact RTS-friendly LOD meshes:
# `<id>_near.res` (~550-700 tris, 2 surfaces) and `<id>_far.res` (~110-160 tris, 2 surfaces),
# normalized to 1 m height with base at y = 0.
# Each species uses its Poly Haven bark texture on a lightweight tapered trunk and anchors
# RTS-scale foliage spray cards directly onto sampled vertices of its real Poly Haven crown volume.
#   godot --headless --path . --script res://tools/decimate_trees.gd
const IDS := ["pine_tree_01", "fir_tree_01", "fir_sapling_medium", "tree_small_02"]
const DIR := "res://assets/third_party/polyhaven_trees/"
const NEEDLES := "res://assets/third_party/ambientcg/tree_needles.png"
const LEAVES := "res://assets/third_party/ambientcg/tree_leaves.png"
const FOLIAGE_SHADER := "res://world/foliage.gdshader"

# Per-species crown & trunk tuning:
# [atlas, tint, dry_tint, core_color, near_cards, far_cards, near_card_size, far_card_size, trunk_r_base, trunk_h, seed, is_conifer]
const SPECIES_CFG := {
	"pine_tree_01": [NEEDLES, Color(0.18, 0.38, 0.16), Color(0.28, 0.44, 0.18), Color(0.10, 0.22, 0.09), 115, 42, 0.28, 0.40, 0.024, 0.85, 101, true],
	"fir_tree_01": [NEEDLES, Color(0.14, 0.33, 0.15), Color(0.22, 0.39, 0.17), Color(0.08, 0.19, 0.09), 125, 46, 0.27, 0.39, 0.026, 0.88, 202, true],
	"fir_sapling_medium": [NEEDLES, Color(0.20, 0.42, 0.17), Color(0.32, 0.48, 0.19), Color(0.11, 0.24, 0.10), 95, 38, 0.29, 0.42, 0.022, 0.82, 303, true],
	"tree_small_02": [LEAVES, Color(0.19, 0.37, 0.13), Color(0.31, 0.42, 0.15), Color(0.11, 0.22, 0.08), 110, 40, 0.30, 0.43, 0.036, 0.62, 404, false],
}

func _initialize() -> void:
	for id: String in IDS:
		var path := "%s%s/%s_1k.gltf" % [DIR, id, id]
		var scene: Node = load(path).instantiate()
		var nodes := scene.find_children("*", "MeshInstance3D", true, false)
		if nodes.is_empty():
			push_error("No MeshInstance3D in " + path)
			scene.free()
			continue
		var bounds := AABB()
		var has_bounds := false
		var crown_verts := PackedVector3Array()
		var bark_mat: StandardMaterial3D = null
		for n in nodes:
			var mi := n as MeshInstance3D
			var xform := _local_xform(mi, scene)
			var mesh := mi.mesh
			if mesh == null:
				continue
			for s in mesh.get_surface_count():
				var arrays := mesh.surface_get_arrays(s)
				var verts: PackedVector3Array = arrays[Mesh.ARRAY_VERTEX]
				for i in verts.size():
					verts[i] = xform * verts[i]
					if has_bounds:
						bounds = bounds.expand(verts[i])
					else:
						bounds = AABB(verts[i], Vector3.ZERO)
						has_bounds = true
				var mat := mi.get_active_material(s)
				if mat == null:
					mat = mesh.surface_get_material(s)
				var mname := mat.resource_name.to_lower() if mat != null else ""
				if "twig" in mname or "leave" in mname or "leaf" in mname or "needle" in mname:
					var step := maxi(1, verts.size() / 4000)
					var i := 0
					while i < verts.size():
						crown_verts.append(verts[i])
						i += step
				elif bark_mat == null and mat is StandardMaterial3D and (mat as StandardMaterial3D).albedo_texture != null:
					bark_mat = _prepare_bark_material(mat)
		if bark_mat == null:
			bark_mat = _prepare_bark_material(null)
		var divisor := maxf(bounds.size.y, 0.01)
		var y_offset := bounds.position.y
		for i in crown_verts.size():
			crown_verts[i] = Vector3(crown_verts[i].x / divisor, (crown_verts[i].y - y_offset) / divisor, crown_verts[i].z / divisor)
		var cfg: Array = SPECIES_CFG[id]
		var foliage_mat := _make_foliage_material(cfg[0], cfg[1], cfg[2])
		var core_mat := _make_core_material(cfg[3])
		var near_mesh := ArrayMesh.new()
		var far_mesh := ArrayMesh.new()
		_add_trunk(near_mesh, bark_mat, cfg[8], cfg[9], 6, 3)
		_add_trunk(far_mesh, bark_mat, cfg[8], cfg[9], 4, 1)
		_add_crown_core(near_mesh, crown_verts, core_mat, cfg[11], 7)
		_add_crown_core(far_mesh, crown_verts, core_mat, cfg[11], 5)
		_add_crown_cards(near_mesh, crown_verts, foliage_mat, cfg[4], cfg[6], cfg[10])
		_add_crown_cards(far_mesh, crown_verts, foliage_mat, cfg[5], cfg[7], cfg[10] + 7)
		var near_aabb := near_mesh.get_aabb()
		near_mesh = _renormalize(near_mesh, near_aabb)
		far_mesh = _renormalize(far_mesh, near_aabb)
		ResourceSaver.save(near_mesh, "%s%s/%s_near.res" % [DIR, id, id])
		ResourceSaver.save(far_mesh, "%s%s/%s_far.res" % [DIR, id, id])
		print("%s: surfaces=%d, near=%d tris (h=%.4f), far=%d tris" % [
			id, near_mesh.get_surface_count(), near_mesh.get_faces().size() / 3,
			near_mesh.get_aabb().size.y, far_mesh.get_faces().size() / 3])
		scene.free()
	quit()

func _local_xform(node: Node3D, root_node: Node) -> Transform3D:
	var t := Transform3D.IDENTITY
	var cur: Node = node
	while cur != null and cur != root_node:
		if cur is Node3D:
			t = (cur as Node3D).transform * t
		cur = cur.get_parent()
	return t

func _prepare_bark_material(source: Material) -> StandardMaterial3D:
	var mat: StandardMaterial3D = source.duplicate() if source is StandardMaterial3D else StandardMaterial3D.new()
	mat.diffuse_mode = BaseMaterial3D.DIFFUSE_LAMBERT
	mat.specular_mode = BaseMaterial3D.SPECULAR_DISABLED
	mat.roughness = 0.95
	mat.transparency = BaseMaterial3D.TRANSPARENCY_DISABLED
	return mat

func _make_foliage_material(atlas_path: String, tint: Color, dry_tint: Color) -> ShaderMaterial:
	var mat := ShaderMaterial.new()
	mat.resource_name = "PolyHavenCrown_" + atlas_path.get_file().get_basename()
	mat.shader = load(FOLIAGE_SHADER)
	mat.set_shader_parameter("atlas", load(atlas_path))
	mat.set_shader_parameter("tint", tint)
	mat.set_shader_parameter("dry_tint", dry_tint)
	mat.set_shader_parameter("grey", 0.55)
	mat.set_shader_parameter("cutoff", 0.24)
	mat.set_shader_parameter("alpha_boost", 2.6)
	return mat

func _make_core_material(color: Color) -> StandardMaterial3D:
	var mat := StandardMaterial3D.new()
	mat.resource_name = "PolyHavenCrownCore"
	mat.albedo_color = color
	mat.vertex_color_use_as_albedo = true
	mat.diffuse_mode = BaseMaterial3D.DIFFUSE_LAMBERT
	mat.specular_mode = BaseMaterial3D.SPECULAR_DISABLED
	mat.roughness = 0.96
	return mat

# Lightweight opaque inner crown volume so conifers/broadleaves keep a solid 3D silhouette from RTS height
# instead of breaking up into sparse alpha-scissored confetti.
func _add_crown_core(mesh: ArrayMesh, crown_verts: PackedVector3Array, mat: StandardMaterial3D, is_conifer: bool, sides: int) -> void:
	if crown_verts.is_empty():
		return
	var min_y := INF
	var max_y := -INF
	var max_r := 0.0
	var cx := 0.0
	var cz := 0.0
	for v in crown_verts:
		min_y = minf(min_y, v.y)
		max_y = maxf(max_y, v.y)
		cx += v.x
		cz += v.z
	cx /= float(crown_verts.size())
	cz /= float(crown_verts.size())
	for v in crown_verts:
		max_r = maxf(max_r, Vector2(v.x - cx, v.z - cz).length())
	var h := maxf(max_y - min_y, 0.1)
	var r_base := max_r * (0.58 if is_conifer else 0.62)
	var rings: Array = (
		[[0.02, 0.35], [0.22, 0.92], [0.52, 0.68], [0.78, 0.38], [0.96, 0.04]] if is_conifer
		else [[0.04, 0.42], [0.30, 0.92], [0.64, 0.88], [0.88, 0.50], [0.98, 0.06]]
	)
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	for ri in range(rings.size() - 1):
		var t0: float = rings[ri][0]
		var t1: float = rings[ri + 1][0]
		var r0: float = r_base * float(rings[ri][1])
		var r1: float = r_base * float(rings[ri + 1][1])
		var y0 := min_y + h * t0
		var y1 := min_y + h * t1
		var c0 := lerpf(0.45, 1.15, t0)
		var c1 := lerpf(0.45, 1.15, t1)
		for side in sides:
			var a0 := TAU * float(side) / float(sides)
			var a1 := TAU * float(side + 1) / float(sides)
			var p := [
				Vector3(cx + cos(a0) * r0, y0, cz + sin(a0) * r0),
				Vector3(cx + cos(a1) * r0, y0, cz + sin(a1) * r0),
				Vector3(cx + cos(a1) * r1, y1, cz + sin(a1) * r1),
				Vector3(cx + cos(a0) * r1, y1, cz + sin(a0) * r1),
			]
			var cols := [Color(c0, c0, c0), Color(c0, c0, c0), Color(c1, c1, c1), Color(c1, c1, c1)]
			var n0 := Vector3(cos(a0), 0.45, sin(a0)).normalized()
			var n1 := Vector3(cos(a1), 0.45, sin(a1)).normalized()
			var nrms := [n0, n1, n1, n0]
			for k in [0, 2, 1, 0, 3, 2]:
				st.set_color(cols[k])
				st.set_normal(nrms[k])
				st.add_vertex(p[k])
	st.index()
	st.commit(mesh)
	mesh.surface_set_material(mesh.get_surface_count() - 1, mat)

func _add_trunk(mesh: ArrayMesh, mat: StandardMaterial3D, base_r: float, height: float, sides: int, rings: int) -> void:
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	var top_r := base_r * 0.18
	for ring in rings:
		var y0 := height * float(ring) / float(rings)
		var y1 := height * float(ring + 1) / float(rings)
		var r0 := lerpf(base_r, top_r, float(ring) / float(rings))
		var r1 := lerpf(base_r, top_r, float(ring + 1) / float(rings))
		for side in sides:
			var a0 := TAU * float(side) / float(sides)
			var a1 := TAU * float(side + 1) / float(sides)
			var p := [
				Vector3(cos(a0) * r0, y0, sin(a0) * r0),
				Vector3(cos(a1) * r0, y0, sin(a1) * r0),
				Vector3(cos(a1) * r1, y1, sin(a1) * r1),
				Vector3(cos(a0) * r1, y1, sin(a0) * r1),
			]
			var uvs := [
				Vector2(float(side) / sides, y0 * 4.0),
				Vector2(float(side + 1) / sides, y0 * 4.0),
				Vector2(float(side + 1) / sides, y1 * 4.0),
				Vector2(float(side) / sides, y1 * 4.0),
			]
			for k in [0, 2, 1, 0, 3, 2]:
				st.set_uv(uvs[k])
				st.set_normal(Vector3(p[k].x, 0.0, p[k].z).normalized())
				st.add_vertex(p[k])
	st.index()
	st.commit(mesh)
	mesh.surface_set_material(mesh.get_surface_count() - 1, mat)

func _add_crown_cards(mesh: ArrayMesh, crown_verts: PackedVector3Array, mat: Material, card_count: int, card_size: float, seed_val: int) -> void:
	if crown_verts.is_empty():
		return
	var center := Vector3.ZERO
	var min_y := INF
	var max_y := -INF
	for v in crown_verts:
		center += v
		min_y = minf(min_y, v.y)
		max_y = maxf(max_y, v.y)
	center /= float(crown_verts.size())
	var rng := RandomNumberGenerator.new()
	rng.seed = seed_val
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	for _c in card_count:
		var pos := crown_verts[rng.randi() % crown_verts.size()]
		var outward := (pos - center)
		outward = Vector3.UP if outward.length_squared() < 0.0001 else outward.normalized()
		var lit_normal := (outward * 0.65 + Vector3.UP * 0.65).normalized()
		var height_t := clampf((pos.y - min_y) / maxf(max_y - min_y, 0.01), 0.0, 1.0)
		var shade := clampf(lerpf(0.28, 1.0, height_t) * rng.randf_range(0.86, 1.10), 0.0, 1.0)
		var col := Color(shade, shade, shade, 1.0)
		var sz := card_size * rng.randf_range(0.78, 1.28)
		var yaw := rng.randf() * TAU
		var pitch := rng.randf_range(-0.55, 0.55)
		for q in 2:
			var b := Basis(Vector3.UP, yaw + q * PI * 0.5) * Basis(Vector3.RIGHT, pitch + (0.35 if q == 1 else -0.25))
			var right := b.x * (sz * 0.5)
			var up := b.y * (sz * 0.5)
			var corners := [pos - right - up, pos + right - up, pos + right + up, pos - right + up]
			var uvs := [Vector2(0, 1), Vector2(1, 1), Vector2(1, 0), Vector2(0, 0)]
			for k in [0, 1, 2, 0, 2, 3]:
				st.set_color(col)
				st.set_normal(lit_normal)
				st.set_uv(uvs[k])
				st.add_vertex(corners[k])
	st.index()
	st.commit(mesh)
	mesh.surface_set_material(mesh.get_surface_count() - 1, mat)

func _renormalize(mesh: ArrayMesh, ref: AABB) -> ArrayMesh:
	var div := maxf(ref.size.y, 0.01)
	var y0 := ref.position.y
	var out := ArrayMesh.new()
	for s in mesh.get_surface_count():
		var arrays := mesh.surface_get_arrays(s)
		var verts: PackedVector3Array = arrays[Mesh.ARRAY_VERTEX]
		for i in verts.size():
			verts[i] = Vector3(verts[i].x / div, (verts[i].y - y0) / div, verts[i].z / div)
		arrays[Mesh.ARRAY_VERTEX] = verts
		out.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arrays)
		out.surface_set_material(s, mesh.surface_get_material(s))
	return out

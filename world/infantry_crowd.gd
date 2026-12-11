extends Node3D

# Draws every RifleVisual with one MultiMesh per loadout (figure + hand item + back item).
# Up to two bones per vertex (UV = (b0, w0), UV2 = (b1, roughness)); the animation texture holds one 3x4 matrix per bone
# per frame: row = frame, three texels per bone. It is baked from the GLB clips on first use.
const FPS := 24.0
const STRIDE := 20 # floats per instance: transform 12, colour 4 (team tint), custom 4 (from row, to row, weight)
const CLIPS := ["idle_rifle","run_rifle","fire_rifle","idle_heavy","run_heavy","fire_heavy","idle","run","para_descent","para_land",
	"throw_rifle","prone_deploy","prone_aim","prone_fire","prone_up","rope_slide","walk_control",
	"crouch_rifle","die"]
const LOOPS := ["idle_rifle","run_rifle","idle_heavy","run_heavy","idle","run","para_descent","prone_aim","rope_slide","walk_control","crouch_rifle"]
const DIR := "res://assets/models/infantry/"
# Clips replaced by motion capture (tools/retarget_mixamo.gd); the rest come from the figure GLB.
const MOCAP := preload("res://assets/third_party/mixamo/rifle_run.res")
const SOCKETS := ["Socket_Hand_R","Socket_Back"]

static var clips := {} # name -> [first row, frame count, length in seconds]
static var poses: ImageTexture
static var sockets := {} # socket name -> [bone index, rest transform in figure space]
static var meshes := {} # loadout -> ArrayMesh
static var material: ShaderMaterial
var batches := {} # loadout -> MultiMeshInstance3D

func _init() -> void:
	name = "InfantryCrowd"
	process_priority = 100 # After the world has posed its members.

# The source faces +Z; formations face -Z.
static func _to_figure(figure: Node3D, skeleton: Skeleton3D) -> Transform3D:
	return Transform3D(Basis(Vector3.UP,PI),Vector3.ZERO)*figure.global_transform.affine_inverse()*skeleton.global_transform

static func bake(host: Node) -> void:
	if poses != null: return
	var figure: Node3D = load(DIR+"rifleman.glb").instantiate()
	host.add_child(figure)
	var player: AnimationPlayer = figure.find_child("AnimationPlayer",true,false)
	var skeleton: Skeleton3D = figure.find_child("Skeleton3D",true,false)
	player.callback_mode_process = AnimationMixer.ANIMATION_CALLBACK_MODE_PROCESS_MANUAL
	var xf := _to_figure(figure,skeleton)
	for socket: String in SOCKETS:
		var node: Node3D = figure.find_child(socket,true,false)
		var local := Transform3D.IDENTITY
		while not node is BoneAttachment3D:
			local = node.transform*local
			node = node.get_parent()
		var bone := skeleton.find_bone(node.bone_name)
		sockets[socket] = [bone,xf*skeleton.get_bone_global_rest(bone)*local]
	var width := skeleton.get_bone_count()*3
	var data := PackedFloat32Array()
	var row := 0
	player.add_animation_library("mocap",MOCAP)
	for clip: String in CLIPS:
		var source := "mocap/"+clip if MOCAP.has_animation(clip) else clip
		var length := player.get_animation(source).length
		var count := maxi(1,roundi(length*FPS)) if clip in LOOPS else floori(length*FPS)+1
		clips[clip] = [row,count,length]
		player.play(source)
		for frame in count:
			player.seek(minf(frame/FPS,length),true)
			for bone in skeleton.get_bone_count():
				var m := xf*skeleton.get_bone_global_pose(bone)*skeleton.get_bone_global_rest(bone).affine_inverse()*xf.affine_inverse()
				for r in 3:
					data.append_array([m.basis.x[r],m.basis.y[r],m.basis.z[r],m.origin[r]])
		row += count
	poses = ImageTexture.create_from_image(Image.create_from_data(width,row,false,Image.FORMAT_RGBAF,data.to_byte_array()))
	host.remove_child(figure)
	figure.free()
	material = ShaderMaterial.new()
	material.shader = preload("res://world/infantry_crowd.gdshader")
	material.set_shader_parameter("poses",poses)

# loadout: [figure, hand item, back item] as GLB names; "" for an empty slot, "|folded" for a weapon with its bipod up.
static func mesh_for(loadout: Array, host: Node) -> ArrayMesh:
	if meshes.has(loadout): return meshes[loadout]
	var out := {"vertex":PackedVector3Array(),"normal":PackedVector3Array(),"uv":PackedVector2Array(),"uv2":PackedVector2Array(),"paint":PackedFloat32Array(),"index":PackedInt32Array()}
	var figure: Node3D = load(DIR+loadout[0]+".glb").instantiate()
	host.add_child(figure)
	var skeleton: Skeleton3D = figure.find_child("Skeleton3D",true,false)
	var xf := _to_figure(figure,skeleton)
	for part: MeshInstance3D in figure.find_children("*","MeshInstance3D",true,false):
		_append(out,part,Transform3D.IDENTITY,-1,skeleton,xf)
	host.remove_child(figure)
	figure.free()
	for i in SOCKETS.size():
		if loadout[i+1] == "": continue
		var item: Node3D = load(DIR+loadout[i+1].trim_suffix("|folded")+".glb").instantiate()
		host.add_child(item)
		for part: MeshInstance3D in item.find_children("*","MeshInstance3D",true,false):
			var local: Transform3D = item.global_transform.affine_inverse()*part.global_transform
			if loadout[i+1].ends_with("|folded") and str(part.name).ends_with("_bipod"):
				local.basis = Basis(Vector3.BACK,PI*0.5)*local.basis # Legs swing forward about the hinge.
			_append(out,part,sockets[SOCKETS[i]][1]*local,sockets[SOCKETS[i]][0],null,xf)
		host.remove_child(item)
		item.free()
	var arrays := []
	arrays.resize(Mesh.ARRAY_MAX)
	arrays[Mesh.ARRAY_VERTEX] = out.vertex
	arrays[Mesh.ARRAY_NORMAL] = out.normal
	arrays[Mesh.ARRAY_TEX_UV] = out.uv
	arrays[Mesh.ARRAY_TEX_UV2] = out.uv2
	arrays[Mesh.ARRAY_CUSTOM0] = out.paint
	arrays[Mesh.ARRAY_INDEX] = out.index
	var mesh := ArrayMesh.new()
	mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES,arrays,[],{},Mesh.ARRAY_CUSTOM_RGBA_FLOAT << Mesh.ARRAY_FORMAT_CUSTOM0_SHIFT)
	meshes[loadout] = mesh
	return mesh

static func _bind_bone(part: MeshInstance3D, skeleton: Skeleton3D, bind: int) -> int:
	var b := part.skin.get_bind_bone(bind)
	return b if b >= 0 else skeleton.find_bone(part.skin.get_bind_name(bind))

# Appends one mesh instance. skeleton != null: 2-bone skinned from vertex weights; else rigid on `bone`.
static func _append(out: Dictionary, part: MeshInstance3D, place: Transform3D, bone: int, skeleton: Skeleton3D, xf: Transform3D) -> void:
	for surface in part.mesh.get_surface_count():
		var arrays := part.mesh.surface_get_arrays(surface)
		var source: StandardMaterial3D = part.get_active_material(surface)
		var colour := source.albedo_color # gl_compatibility shades in sRGB: no conversion.
		var camo := 1.0 if source.resource_name.begins_with("TeamColour") else 0.0
		var rough := clampf(source.roughness,0.12,0.98)
		var base: int = out.vertex.size()
		var vertices: PackedVector3Array = arrays[Mesh.ARRAY_VERTEX]
		var normals: PackedVector3Array = arrays[Mesh.ARRAY_NORMAL]
		for v in vertices.size():
			var b0 := bone
			var b1 := bone
			var w0 := 1.0
			var at := place
			if skeleton != null:
				var per: int = arrays[Mesh.ARRAY_BONES].size()/vertices.size()
				var best_k := 0
				var best_w := -1.0
				var sec_k := 0
				var sec_w := -1.0
				for k in per:
					var w: float = arrays[Mesh.ARRAY_WEIGHTS][v*per+k]
					if w > best_w:
						sec_k = best_k; sec_w = best_w
						best_k = k; best_w = w
					elif w > sec_w:
						sec_k = k; sec_w = w
				var bind0: int = arrays[Mesh.ARRAY_BONES][v*per+best_k]
				b0 = _bind_bone(part,skeleton,bind0)
				if sec_w > 0.01:
					b1 = _bind_bone(part,skeleton,arrays[Mesh.ARRAY_BONES][v*per+sec_k])
					w0 = best_w/(best_w+sec_w)
				else:
					b1 = b0
					w0 = 1.0
				at = xf*skeleton.get_bone_global_rest(b0)*part.skin.get_bind_pose(bind0)
			out.vertex.append(at*vertices[v])
			out.normal.append((at.basis*normals[v]).normalized())
			out.uv.append(Vector2(b0,w0))
			out.uv2.append(Vector2(b1,rough))
			out.paint.append_array([colour.r,colour.g,colour.b,camo])
		for index: int in arrays[Mesh.ARRAY_INDEX]:
			out.index.append(base+index)

func _process(delta: float) -> void:
	var lists := {}
	for figure in get_tree().get_nodes_in_group("rifle_figures"):
		if not figure.is_visible_in_tree(): continue
		var key: Array = figure.loadout()
		if not lists.has(key): lists[key] = []
		lists[key].append(figure)
	for key: Array in batches:
		if not lists.has(key): batches[key].multimesh.visible_instance_count = 0
	for key: Array in lists:
		var multi := _batch(key).multimesh
		var figures: Array = lists[key]
		if multi.instance_count < figures.size():
			multi.instance_count = nearest_po2(maxi(64,figures.size()))
		var buffer := PackedFloat32Array()
		buffer.resize(multi.instance_count*STRIDE)
		var at := 0
		for figure in figures:
			var t: Transform3D = figure.global_transform
			var tint: Color = figure.uniform
			for r in 3:
				buffer[at+r*4] = t.basis.x[r]
				buffer[at+r*4+1] = t.basis.y[r]
				buffer[at+r*4+2] = t.basis.z[r]
				buffer[at+r*4+3] = t.origin[r]
			buffer[at+12] = tint.r
			buffer[at+13] = tint.g
			buffer[at+14] = tint.b
			buffer[at+15] = 1.0
			var pose: Vector3 = figure.pose(delta)
			buffer[at+16] = pose.x
			buffer[at+17] = pose.y
			buffer[at+18] = pose.z
			at += STRIDE
		multi.buffer = buffer
		multi.visible_instance_count = figures.size()

func _batch(key: Array) -> MultiMeshInstance3D:
	if batches.has(key): return batches[key]
	var node := MultiMeshInstance3D.new()
	var multi := MultiMesh.new()
	multi.transform_format = MultiMesh.TRANSFORM_3D
	multi.use_colors = true
	multi.use_custom_data = true
	multi.mesh = mesh_for(key,self)
	node.multimesh = multi
	node.material_override = material
	node.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	node.custom_aabb = AABB(Vector3.ONE*-100000.0,Vector3.ONE*200000.0) # Instances span the map.
	add_child(node)
	batches[key] = node
	return node

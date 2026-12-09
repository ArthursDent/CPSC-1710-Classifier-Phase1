extends SceneTree

# Explicit authoring command, never called by gameplay. Maps a Mixamo clip (FBX, without skin) onto the rifleman
# skeleton and saves it as an animation library for world/infantry_crowd.gd. The raw FBX stays outside the repository.
#   godot --headless --path . --script res://tools/retarget_mixamo.gd -- "<Rifle Run.fbx>"
const OUT := "res://assets/third_party/mixamo/rifle_run.res"
const FRAMES := 48
# ours -> [Mixamo bone, our child, Mixamo child] (children give the bone's rest direction)
var MAP := {"Hips":["Hips","Spine","Spine"],"Spine":["Spine","Chest","Spine2"],"Chest":["Spine2","Neck","Neck"],
	"Neck":["Neck","Head","Head"],"Head":["Head","",""]}

func joint(s: Skeleton3D, bone: int) -> Transform3D:
	return s.global_transform*s.get_bone_global_pose(bone)

func rest(s: Skeleton3D, bone: int) -> Transform3D:
	return s.global_transform*s.get_bone_global_rest(bone)

func find(s: Skeleton3D, suffix: String) -> int:
	for i in s.get_bone_count():
		var n := s.get_bone_name(i)
		if n == suffix or n.ends_with("_"+suffix) or n.ends_with(":"+suffix): return i
	return -1

func _initialize() -> void: run()

func run() -> void:
	for side: Array in [["L","Left"],["R","Right"]]:
		var a: String = side[0]
		var b: String = side[1]
		MAP["Shoulder_"+a] = [b+"Shoulder","UpperArm_"+a,b+"Arm"]
		MAP["UpperArm_"+a] = [b+"Arm","LowerArm_"+a,b+"ForeArm"]
		MAP["LowerArm_"+a] = [b+"ForeArm","Hand_"+a,b+"Hand"]
		MAP["Hand_"+a] = [b+"Hand","",""]
		MAP["UpperLeg_"+a] = [b+"UpLeg","LowerLeg_"+a,b+"Leg"]
		MAP["LowerLeg_"+a] = [b+"Leg","Foot_"+a,b+"Foot"]
		MAP["Foot_"+a] = [b+"Foot","Toe_"+a,b+"ToeBase"]
		MAP["Toe_"+a] = [b+"ToeBase","",""]
	var document := FBXDocument.new()
	var state := FBXState.new()
	if OS.get_cmdline_user_args().is_empty() or document.append_from_file(OS.get_cmdline_user_args()[0],state) != OK:
		push_error("Give the Mixamo FBX path after --")
		quit(1)
		return
	var source: Node = document.generate_scene(state)
	root.add_child(source)
	var from: Skeleton3D = source.find_children("*","Skeleton3D",true,false)[0]
	var player: AnimationPlayer = source.find_children("*","AnimationPlayer",true,false)[0]
	var clip := "mixamo_com" # The FBX also carries an empty "Take 001".
	var length := player.get_animation(clip).length
	player.callback_mode_process = AnimationMixer.ANIMATION_CALLBACK_MODE_PROCESS_MANUAL
	player.play(clip)
	var figure: Node3D = load("res://assets/models/infantry/rifleman.glb").instantiate()
	root.add_child(figure)
	var mine: AnimationPlayer = figure.find_child("AnimationPlayer",true,false)
	var to: Skeleton3D = figure.find_child("Skeleton3D",true,false)
	mine.callback_mode_process = AnimationMixer.ANIMATION_CALLBACK_MODE_PROCESS_MANUAL
	await process_frame
	var toes := [to.find_bone("Toe_L"),to.find_bone("Toe_R")]
	# Where the rifle sits in the right hand. In rifle.glb the muzzle is along +X and the top along +Z.
	var right := to.find_bone("Hand_R")
	var socket: Node3D = figure.find_child("Socket_Hand_R",true,false)
	var grip := joint(to,right).affine_inverse()*socket.global_transform
	var gap := 0.0 # Furthest the supporting hand gets from the barrel line.
	var floor_ours := INF # Lowest toe of the clip being replaced.
	mine.play("run_rifle")
	for step in FRAMES:
		mine.seek(mine.get_animation("run_rifle").length*step/FRAMES,true)
		for toe: int in toes: floor_ours = minf(floor_ours,joint(to,toe).origin.y)
	mine.stop()
	var hip := find(from,"Hips")
	var scale: float = rest(to,to.find_bone("Hips")).origin.y/rest(from,hip).origin.y
	var positions := [] # [frame][bone]
	var rotations := []
	var floor_new := INF
	for step in FRAMES:
		player.seek(length*step/FRAMES,true)
		to.reset_bone_poses()
		for bone in to.get_bone_count(): # Parents come before children.
			var name_ := to.get_bone_name(bone)
			if not MAP.has(name_): continue
			var entry: Array = MAP[name_]
			var s := find(from,entry[0])
			if s < 0:
				print("Missing Mixamo bone ",entry[0])
				continue
			var align := Quaternion.IDENTITY
			if entry[1] != "":
				var ours_dir := rest(to,to.find_bone(entry[1])).origin-rest(to,bone).origin
				var their_dir := rest(from,find(from,entry[2])).origin-rest(from,s).origin
				align = Quaternion(ours_dir.normalized(),their_dir.normalized())
			var turn := joint(from,s).basis.orthonormalized()*rest(from,s).basis.orthonormalized().inverse()
			var world := joint(to,bone) # Position follows the parent already posed.
			world.basis = turn*Basis(align)*rest(to,bone).basis
			if name_ == "Hips":
				var moved := (joint(from,s).origin-rest(from,s).origin)*scale
				world.origin = rest(to,bone).origin+Vector3(0,moved.y,0) # In place: height only.
			to.set_bone_global_pose(bone,to.global_transform.affine_inverse()*world)
		# Mixamo's hands fit its own rifle: point ours from the grip to the left (supporting) hand.
		var left := joint(to,to.find_bone("Hand_L")).origin
		var held := joint(to,right)
		for pass_ in 3: # Turning the hand moves the grip a little: settle it.
			var aim := (left+Vector3(0,0.04,0)-held*grip.origin).normalized()
			var up := (Vector3.UP-aim*aim.y).normalized()
			held.basis = Basis(aim,up.cross(aim),up)*grip.basis.orthonormalized().inverse()
		to.set_bone_global_pose(right,to.global_transform.affine_inverse()*held)
		var barrel: Transform3D = joint(to,right)*grip
		var reach := left-barrel.origin
		gap = maxf(gap,(reach-barrel.basis.x.normalized()*reach.dot(barrel.basis.x.normalized())).length())
		for toe: int in toes: floor_new = minf(floor_new,joint(to,toe).origin.y)
		positions.append(range(to.get_bone_count()).map(func(b: int): return to.get_bone_pose_position(b)))
		rotations.append(range(to.get_bone_count()).map(func(b: int): return to.get_bone_pose_rotation(b)))
	var animation := Animation.new()
	animation.length = length
	animation.loop_mode = Animation.LOOP_LINEAR
	var path := str(mine.get_node(mine.root_node).get_path_to(to))
	var hips := to.find_bone("Hips")
	var lift := (to.global_transform*to.get_bone_global_rest(to.get_bone_parent(hips))).basis.inverse()*Vector3(0,floor_ours-floor_new,0)
	for bone in to.get_bone_count():
		var bone_path := NodePath(path+":"+to.get_bone_name(bone))
		var turned := animation.add_track(Animation.TYPE_ROTATION_3D)
		var moved := animation.add_track(Animation.TYPE_POSITION_3D)
		animation.track_set_path(turned,bone_path)
		animation.track_set_path(moved,bone_path)
		for step in FRAMES:
			animation.rotation_track_insert_key(turned,length*step/FRAMES,rotations[step][bone])
			animation.position_track_insert_key(moved,length*step/FRAMES,positions[step][bone]+(lift if bone == hips else Vector3.ZERO))
	var library := AnimationLibrary.new()
	library.add_animation("run_rifle",animation)
	var error := ResourceSaver.save(library,OUT)
	print("RETARGET saved=",error == OK," length=",length," toes lifted by ",floor_ours-floor_new," m, left hand within ",gap," m of the barrel line")
	quit(0 if error == OK else 1)

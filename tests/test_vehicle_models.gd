extends SceneTree

# Imported vehicle models: every variant builds, turrets traverse toward the aim point, barrels
# recoil and flash on a shot, and wheels roll with distance travelled.
const VehicleModels = preload("res://world/vehicle_models.gd")
const TechnicalVisual = preload("res://prototype3d/technical_visual.gd")
const DroneDefenseTurret = preload("res://world/drone_defense_turret.gd")
const AmmoCacheCrates = preload("res://world/ammo_cache_crates.gd")
var failures := 0

func check(ok: bool, message: String) -> void:
	if not ok:
		failures += 1
		printerr(message)

func _initialize() -> void:
	call_deferred("_run")

func _run() -> void:
	# The load-time warm-up requests exactly the models these two scripts preload.
	var preloaded := []
	var model_path := RegEx.create_from_string("preload\\(\"res://assets/models/vehicles/(\\w+)\\.glb\"\\)")
	for script in ["res://world/vehicle_models.gd","res://prototype3d/technical_visual.gd"]:
		for found in model_path.search_all(FileAccess.get_file_as_string(script)): preloaded.append(found.get_string(1))
	preloaded.sort()
	var warmed: Array = preload("res://world/asset_warmup.gd").MODELS.duplicate()
	warmed.sort()
	check(preloaded.size() == 20 and warmed == preloaded,"AssetWarmup.MODELS matches the vehicle preloads: %s vs %s" % [warmed,preloaded])
	for variant: String in VehicleModels.SCENES:
		var model := VehicleModels.build(variant)
		root.add_child(model)
		var body: Node3D = model.get_node("VehicleBody")
		check(model.find_children("*","Skeleton3D",true,false).is_empty(),"Rigid hierarchy without skeleton for "+variant)
		var reference: Node3D = VehicleModels.SCENES[variant].instantiate()
		reference.rotation.y = PI
		root.add_child(reference)
		# Frame conversion changes pivots without moving any approved mesh in world space.
		for mesh: MeshInstance3D in reference.find_children("*","MeshInstance3D",true,false):
			var actual: MeshInstance3D = body.find_child(str(mesh.name),true,false)
			check(actual != null and actual.mesh == mesh.mesh,"Shared imported mesh for "+variant)
			check(actual.global_transform.is_equal_approx(mesh.global_transform),"Geometry placement preserved for "+variant+" / "+str(mesh.name))
			check(actual.material_override == null,"Shared atlas retained for "+variant)
		var hostile := VehicleModels.build(variant,true)
		root.add_child(hostile)
		check(model.hull.get_node("TeamMarking").material_override != hostile.hull.get_node("TeamMarking").material_override,"Enemy team mark differs for "+variant)
		var same_team := VehicleModels.build(variant)
		check(model.hull.get_node("TeamMarking").material_override == same_team.hull.get_node("TeamMarking").material_override,"Team material cached for "+variant)
		same_team.free()
		if model.turret != null and model.spin_speed == 0.0:
			model.position = Vector3(15,0,-12)
			model.rotation.y = 0.73
			var shot := 0
			for direction: Vector3 in [Vector3.RIGHT,Vector3.LEFT,Vector3.FORWARD,Vector3.BACK]:
				var target_at: Vector3 = model.turret.global_position+direction*100.0
				shot += 1
				model.update_motion(Vector2.ZERO,true,shot,target_at,0.016)
				var forward: Vector3 = -model.slides[0].global_basis.z
				forward.y = 0.0
				check(forward.normalized().dot(direction) > 0.999,"Gun aims in world direction under rotated parent: "+variant)
				check(model.muzzle.get_parent().name == VehicleModels.PREFIXES[variant]+"_Muzzle","Flash attached to authored muzzle: "+variant)
		if variant == "s300":
			var hinge: Node3D = body.find_child("S3_Turret",true,false)
			var rest := hinge.transform
			model.update_motion(Vector2.ZERO,true,1,Vector3(100,0,0),0.1)
			check(model.turret == null and hinge.transform.is_equal_approx(rest),"S-300 erector does not yaw")
		reference.free()
		hostile.free()
		model.free()

	# A tank traverses toward a target on its right (+x) and recoils and flashes on a shot.
	var tank = VehicleModels.build("abrams")
	root.add_child(tank)
	tank.update_motion(Vector2.ZERO,true,0,null,0.0)
	check(tank.turret != null and absf(tank.turret.rotation.y) < 0.001,"Turret starts facing front")
	var target := Vector3(30,0,0)
	for i in 120:
		tank.update_motion(Vector2.ZERO,true,0,target,0.05)
	check(absf(tank.turret.rotation.y+PI*0.5) < 0.05,"Turret traversed to face +x: %.2f" % tank.turret.rotation.y)
	var rest: Vector3 = tank.slide_rest[0]
	tank.update_motion(Vector2.ZERO,true,1,target,0.016)
	check(tank.muzzle.visible and tank.slides[0].position.z > rest.z+0.3,"A shot flashes the muzzle and kicks the barrel back")
	for i in 40:
		tank.update_motion(Vector2.ZERO,true,1,target,0.05)
	check(not tank.muzzle.visible and absf(tank.slides[0].position.z-rest.z) < 0.01,"Flash ends and the barrel returns")

	# Miner uses a merged 1-mesh hull (no per-wheel draw calls) and still tracks distance travelled.
	var miner = VehicleModels.build("miner")
	root.add_child(miner)
	miner.update_motion(Vector2.ZERO,true,0,null,0.0)
	miner.update_motion(Vector2(3,0),true,0,null,0.1)
	check(miner.travelled > 2.9,"Haul truck tracks distance travelled")
	var dist_stopped: float = miner.travelled
	miner.update_motion(Vector2(3,0),true,0,null,0.1)
	check(miner.travelled == dist_stopped,"Distance stops with the truck")

	# Mobile Radar: the head spins continuously without aiming and stops when the vehicle is destroyed.
	var radar = VehicleModels.build("mobile_radar")
	root.add_child(radar)
	check(radar.turret != null and radar.turret.name == "MR_Turret" and radar.muzzle == null,"Mobile Radar has a turning head and no gun")
	radar.update_motion(Vector2.ZERO,true,0,Vector3(30,0,0),0.5)
	var spun: float = radar.turret.rotation.y
	check(absf(spun-0.8) < 0.01,"Radar head spins at its own rate, ignoring the aim point: %.2f" % spun)
	radar.update_motion(Vector2.ZERO,false,0,null,0.5)
	check(radar.turret.rotation.y == spun,"Destroyed radar head stops turning")
	check(radar.turret.global_position.y > 2.5,"Radar head sits above the truck bed")
	radar.free()

	# Active Drone Defense turret (art #18): rides a main gun turret's roof and aims up at a drone.
	var ifv = VehicleModels.build("bradley")
	root.add_child(ifv)
	var dd = DroneDefenseTurret.mount(ifv.hull,true,ifv.turret,ifv.slides[0])
	check(dd.get_parent() == ifv.turret and dd.global_position.y > 2.0,"Drone-defense turret sits on the Bradley's turret roof")
	var drone_at: Vector3 = dd.global_position+Vector3(-30,40,10)
	for i in 40: dd.update({"id":"x"},drone_at,0.05)
	var barrel_dir: Vector3 = (dd.muzzle.global_position-dd.pitch_node.global_position).normalized()
	check(barrel_dir.dot((drone_at-dd.pitch_node.global_position).normalized()) > 0.98,"Drone-defense gun aims at the drone")
	var crates = AmmoCacheCrates.mount(ifv.hull,true,ifv.turret)
	check(crates.position.z > 0.5 and crates.position.y > 0.8 and crates.position.y < 2.0,"Ammo cache crates sit on the Bradley's rear deck: z %.2f y %.2f" % [crates.position.z,crates.position.y])
	ifv.free()

	# A howitzer has no turret but still recoils.
	var gun = VehicleModels.build("heavy_howitzer")
	root.add_child(gun)
	gun.update_motion(Vector2.ZERO,true,0,null,0.0)
	gun.update_motion(Vector2.ZERO,true,1,null,0.016)
	check(gun.turret == null and gun.muzzle.visible and gun.slides[0].position.z > gun.slide_rest[0].z,"Howitzer recoils and flashes")
	var gun_forward: Vector3 = -gun.slides[0].global_basis.z
	check(gun_forward.y > 0.3 and gun_forward.z < -0.9,"Howitzer barrel retains authored upward elevation toward -Z")

	# Technical pickup & delivery truck family: own models, authored muzzles, rolling wheels, weaponless paths.
	for variant: String in TechnicalVisual.SCENES:
		var prefix: String = TechnicalVisual.PREFIXES[variant]
		var radius := float(TechnicalVisual.WHEEL_RADII.get(variant,0.462))
		var pickup := TechnicalVisual.new(variant,false)
		var foe := TechnicalVisual.new(variant,true)
		root.add_child(pickup)
		root.add_child(foe)
		check(pickup.body.scene_file_path == TechnicalVisual.SCENES[variant].resource_path,"Technical variant loads authored GLB: "+variant)
		check(pickup.hull != null and pickup.hull.name == prefix+"_Hull","Authored hull pivot for "+variant)
		if variant != "delivery_truck":
			check(pickup.hull.get_node("TeamMarking").material_override != foe.hull.get_node("TeamMarking").material_override,"Hostile marking differs for "+variant)
		var armed := variant in ["technical","anti_armor","engineer_technical"]
		if armed:
			check(pickup.gun != null and pickup.muzzle != null and pickup.muzzle.get_parent().name == prefix+"_Muzzle","Armed technical attaches flash to "+prefix+"_Muzzle")
		else:
			check(pickup.gun == null and pickup.muzzle == null,"Vehicle is weaponless: "+variant)
		var part_meshes := 0
		for m: MeshInstance3D in pickup.body.find_children("*","MeshInstance3D",true,false):
			if m.name == "TeamMarking" or m == pickup.muzzle or (pickup.muzzle != null and pickup.muzzle.is_ancestor_of(m)): continue
			part_meshes += 1
		check(part_meshes <= (2 if armed else 1),"Close-view technical uses merged hull/gun meshes (%d) for %s" % [part_meshes,variant])
		pickup.update_motion(Vector2.ZERO,true,0,null,0.0)
		pickup.update_motion(Vector2(0.0,-radius*PI*0.5),true,0,null,0.1)
		check(is_equal_approx(pickup.travelled,radius*PI*0.5),"Travelled distance tracked for "+variant)
		pickup.update_motion(Vector2(0.0,-radius*PI*0.5),true,1,Vector3(20.0,0.0,0.0),0.1)
		if armed:
			check(pickup.muzzle.visible and pickup.fire_remaining > 0.0,"Armed technical flashes on shot: "+variant)
			check(absf(pickup.gun.rotation.y+PI*0.5) < 0.25 or absf(pickup.gun.rotation.y-PI*0.5) < 0.25,"Gun traverses toward target: "+variant)
		pickup.free()
		foe.free()

	tank.free()
	miner.free()
	gun.free()
	await test_batches()
	if failures == 0:
		print("PASS: vehicle models and animation")
	quit(1 if failures > 0 else 0)

func test_batches() -> void:
	var camera := Camera3D.new()
	root.add_child(camera)
	camera.position = Vector3(0,300,0)
	camera.make_current()
	var convoy := Node3D.new()
	root.add_child(convoy)
	var vehicles := []
	var kinds := ["abrams","bmp2","bradley","apc","miner"]
	for i in 100:
		var vehicle = VehicleModels.build(kinds[i%5],i%2 == 0)
		convoy.add_child(vehicle)
		vehicle.position = Vector3((i%10)*10,0,(i/10)*10)
		vehicles.append(vehicle)
	await process_frame
	await process_frame
	var renderer = root.get_node("VehicleBatches")
	renderer._process(0.0)
	var layers := 0
	var instances := 0
	for key in renderer.batches:
		for layer in renderer.batches[key]:
			if layer.multimesh.visible_instance_count == 0: continue
			layers += 1
			instances += layer.multimesh.visible_instance_count
			check(layer.multimesh.mesh.get_surface_count() == 1,"One surface per batched hull/turret")
	check(layers == 9 and instances == 180,"100 vehicles of five types use nine hull/turret surfaces")
	camera.position = Vector3(0,600,0)
	renderer._process(0.0)
	var lod1_active := 0
	for key in renderer.batches:
		if not key.ends_with("_lod1"): continue
		for layer in renderer.batches[key]:
			if layer.multimesh.visible_instance_count > 0:
				lod1_active += layer.multimesh.visible_instance_count
				check(layer.multimesh.mesh.get_surface_count() == 1,"One surface per LOD1 hull/turret")
	check(lod1_active > 0,"Vehicles beyond 450 m switch to LOD1 MultiMesh batches")
	var ab0 = VehicleModels.Visual.Batches.meshes["abramsfalse"][0]
	var ab1 = VehicleModels.Visual.Batches.meshes["abramsfalse_lod1"][0]
	check(ab1.surface_get_arrays(0)[Mesh.ARRAY_VERTEX].size() < ab0.surface_get_arrays(0)[Mesh.ARRAY_VERTEX].size(),"LOD1 hull has fewer vertices than LOD0")
	camera.position = Vector3(0,300,0)
	renderer._process(0.0)
	var truck = VehicleModels.build("cargo_truck")
	var empty_mesh = VehicleModels.Visual.Batches.prepare(truck,false)[0]
	var loaded_mesh = VehicleModels.Visual.Batches.prepare(truck,true)[0]
	check(loaded_mesh.surface_get_arrays(0)[Mesh.ARRAY_VERTEX].size() > empty_mesh.surface_get_arrays(0)[Mesh.ARRAY_VERTEX].size(),"Loaded truck batch includes freight; empty truck does not")
	truck.free()
	var radar = VehicleModels.build("mobile_radar")
	check(VehicleModels.Visual.Batches.prepare(radar,false).size() == 2 and VehicleModels.Visual.Batches.meshes.has("mobile_radarfalse_lod1"),"Mobile Radar batches hull + spinning head at LOD0 and LOD1")
	radar.free()
	check(vehicles.all(func(v): return v.batched and not v.get_node("VehicleBody").visible),"Far vehicles hide original part meshes")
	var tank = vehicles[0]
	tank.update_motion(Vector2.ZERO,true,0,null,0.0)
	tank.update_motion(Vector2(3,0),true,1,Vector3(100,0,0),0.1)
	check(tank.recoil == 0.0 and not tank.muzzle.visible,"Far shots skip recoil and muzzle animation")
	check(absf(tank.turret.rotation.y) > 0.1,"Batched turret still traverses")
	var miner = vehicles[4]
	miner.update_motion(Vector2.ZERO,true,0,null,0.0)
	miner.update_motion(Vector2(3,0),true,0,null,0.1)
	check(miner.batched and miner.wheels.is_empty(),"Far trucks stay batched with merged wheels")
	convoy.visible = false
	renderer._process(0.0)
	for key in renderer.batches:
		for layer in renderer.batches[key]:
			check(layer.multimesh.visible_instance_count == 0,"Hidden vehicles leave no batch instances")
	convoy.visible = true
	camera.position = Vector3(0,50,0)
	renderer._process(0.0)
	check(not tank.batched and tank.get_node("VehicleBody").visible,"Near vehicle restores rigid part meshes")
	tank.update_motion(Vector2(3,0),true,2,null,0.016)
	check(tank.recoil > 0.0 and tank.muzzle.visible,"Near vehicle restores recoil and flash")
	convoy.free()
	renderer._process(0.0)
	for key in renderer.batches:
		for layer in renderer.batches[key]:
			check(layer.multimesh.visible_instance_count == 0,"Freed vehicles leave no batch instances")
	camera.free()

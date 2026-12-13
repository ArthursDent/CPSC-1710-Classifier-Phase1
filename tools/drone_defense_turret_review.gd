extends SceneTree

# Review render for the Active Drone Defense roof turret (#18) and ammo cache crates (#22, tech-tree-art.md) on every vehicle model that can carry it.
#   godot --path . --script res://tools/drone_defense_turret_review.gd   (windowed; writes outputs/tech-tree-art/18-*.png)
const VehicleModels = preload("res://world/vehicle_models.gd")
const TechnicalVisual = preload("res://prototype3d/technical_visual.gd")
const Turret = preload("res://world/drone_defense_turret.gd")
const Crates = preload("res://world/ammo_cache_crates.gd") # Ammo cache crates (#22) share the review shots.
const LaunchBox = preload("res://world/scout_launch_box.gd") # As does the scout launch box (#21): Bradley open, Abrams shut.
const PER_SHOT := 4

func _initialize() -> void:
	call_deferred("_run")

func _run() -> void:
	var world := Node3D.new()
	root.add_child(world)
	var env := WorldEnvironment.new()
	env.environment = Environment.new()
	env.environment.background_mode = Environment.BG_COLOR
	env.environment.background_color = Color("#9fb0bf")
	env.environment.ambient_light_color = Color("#b8c0c8")
	env.environment.ambient_light_energy = 0.6
	world.add_child(env)
	var sun := DirectionalLight3D.new()
	sun.rotation_degrees = Vector3(-50,-35,0)
	sun.shadow_enabled = true
	world.add_child(sun)
	var ground := MeshInstance3D.new()
	ground.mesh = PlaneMesh.new()
	ground.mesh.size = Vector2(400,400)
	world.add_child(ground)
	var models := []
	for variant: String in VehicleModels.VARIANTS:
		models.append([variant,VehicleModels.build(variant),true])
	for variant: String in TechnicalVisual.SCENES:
		if variant != "delivery_truck": models.append([variant,TechnicalVisual.new(variant,false),false])
	var camera := Camera3D.new()
	camera.fov = 40
	world.add_child(camera)
	camera.make_current()
	for start in range(0,models.size(),PER_SHOT):
		for i in models.size():
			models[i][1].visible = i >= start and i < start+PER_SHOT
		for k in range(start,mini(start+PER_SHOT,models.size())):
			var model: Node3D = models[k][1]
			if not model.is_inside_tree():
				world.add_child(model)
				model.position = Vector3((k-start)*9.0,0,0)
				await process_frame
				var gun_turret: Node3D = model.turret if models[k][2] and model.spin_speed == 0.0 else null
				var turret = Turret.mount(model.hull,models[k][2],gun_turret,model.slides[0] if models[k][2] and not model.slides.is_empty() else null)
				turret.update({"id":"x"},model.global_position+Vector3(20,25,-20),2.0)
				Crates.mount(model.hull,models[k][2],model.turret)
				if models[k][0] in ["bradley","abrams"]:
					LaunchBox.mount(model.turret,true,model.slides[0]).update(models[k][0] == "bradley",2.0)
		camera.position = Vector3(1.5*9.0,15,24)
		camera.look_at(Vector3(1.5*9.0,1.0,0))
		await process_frame
		await RenderingServer.frame_post_draw
		var names := ",".join(models.slice(start,start+PER_SHOT).map(func(m): return m[0]))
		var path := "res://outputs/tech-tree-art/18-drone-defense-%d.png" % (start/PER_SHOT)
		root.get_texture().get_image().save_png(path)
		print("SAVED ",path," ",names)
	quit()

extends SceneTree

# Render the shipping model factories in isolation, without starting a game.
const Data = preload("res://campaign/production_data.gd")
const Rifle = preload("res://prototype3d/rifle_visual.gd")
const Crowd = preload("res://world/infantry_crowd.gd")
const Technical = preload("res://prototype3d/technical_visual.gd")
const Vehicles = preload("res://world/vehicle_models.gd")
const Aircraft = preload("res://world/aircraft_models.gd")
const Factory = preload("res://world/factory_visual.gd")
const Details = preload("res://world/building_details.gd")
const Defense = preload("res://world/defensive_models.gd")
const OUT := "res://outputs/roster-images/"
var view: SubViewport
var stage: Node3D
var camera: Camera3D
var crowd: Node3D
var content: Node3D
var infantry_bounds := AABB()
var manifest := {"units":[],"buildings":[],"excluded_pending":[],"scale":"Each model individually fitted for readability"}

func _initialize() -> void:
	call_deferred("_run")

func _figure(variant: String, at: Vector3, role := "", launcher := "", armour := false) -> void:
	var fig = Rifle.new()
	fig.variant = variant
	fig.role = role
	fig.launcher = launcher
	fig.armour = armour
	fig.operator_role = variant == "drone_infantry"
	fig.position = at
	content.add_child(fig)
	var bound := AABB(at+Vector3(-1.1,-0.05,-1.25),Vector3(2.2,2.25,2.5))
	infantry_bounds = bound if infantry_bounds.size == Vector3.ZERO else infantry_bounds.merge(bound)

func _unit(id: String) -> void:
	if id.begins_with("kit_"):
		var key := id.trim_prefix("kit_")
		_figure("infantry",Vector3.ZERO,"machine_gun" if key == "machine_gun" else "",key if key in ["javelin","sa7","stinger"] else "",key == "armour")
	elif id == "train":
		content.add_child(load("res://assets/models/rail/locomotive.glb").instantiate())
		var car: Node3D = load("res://assets/models/rail/boxcar.glb").instantiate()
		car.position.z = 16.0
		content.add_child(car)
	elif id == "delivery_truck":
		content.add_child(Technical.new(id,false))
	elif id.begins_with("drone_") and id != "drone_infantry":
		var key := id.trim_prefix("drone_")
		var airframe: Node3D = load("res://assets/models/drones/"+key+".glb").instantiate()
		airframe.rotation.y = PI
		content.add_child(airframe)
	else:
		var spec: Dictionary = Data.PRODUCTS[id]
		var kind: String = spec.sim.kind
		if id == "sniper_team":
			for i in 3: _figure(id,Vector3((i-1)*0.9,0,abs(i-1)*0.65),["sniper","spotter","guard"][i])
		elif kind == "rifle":
			var count := 1 if id == "commander" else 2
			for i in count: _figure(id,Vector3((i-(count-1)*0.5)*1.1,0,0))
		elif kind == "mortar":
			content.add_child(load("res://assets/models/infantry/%smm.glb" % id).instantiate())
			_figure(id,Vector3(1.1,0,0.8))
		elif id == "mobile_radar": content.add_child(Vehicles.build("ew_vehicle"))
		elif id in ["artillery_105","artillery_155"]:
			var gun = Vehicles.build("howitzer" if id == "artillery_105" else "heavy_howitzer")
			content.add_child(gun)
			gun.set_gun_deployment(1.0)
		elif Vehicles.SCENES.has(id): content.add_child(Vehicles.build(id))
		elif Technical.SCENES.has(id): content.add_child(Technical.new(id,false))
		elif Aircraft.SCENES.has(id): content.add_child(Aircraft.build(id))
		else:
			push_error("No visual for "+id)
			quit(2)

func _building(id: String) -> void:
	if id in ["wall","trench","minefield"]:
		content.add_child(Defense.make(id,5.0,{"module":"straight"} if id == "trench" else {}))
	elif id == "bunker":
		var bunker: Node3D = load("res://assets/models/defenses/dug_in_bunker.glb").instantiate()
		bunker.scale = Vector3.ONE*Defense.OCCUPANT_SCALE
		content.add_child(bunker)
	else:
		var spec: Dictionary = Data.BUILDINGS[id]
		if Factory.supports(id): Factory.create(content,spec.size,0.0,id)
		else:
			var body := MeshInstance3D.new()
			var box := BoxMesh.new()
			box.size = spec.size
			body.mesh = box
			body.position.y = spec.size.y*0.5
			var mat := StandardMaterial3D.new()
			mat.albedo_color = spec.color
			body.material_override = mat
			content.add_child(body)
			Details.decorate(body,id,spec.size,spec.size.y)

func _bounds(node: Node3D, inherited := Transform3D.IDENTITY) -> AABB:
	if not node.visible: return AABB()
	var local: Transform3D = inherited*node.transform
	var result := AABB()
	if node is MeshInstance3D:
		result = local*(node as MeshInstance3D).get_aabb()
	for child in node.get_children():
		if child is Node3D:
			var bound := _bounds(child,local)
			if bound.size != Vector3.ZERO: result = bound if result.size == Vector3.ZERO else result.merge(bound)
	return result

func _capture(group: String, id: String, title: String) -> void:
	content = Node3D.new()
	stage.add_child(content)
	infantry_bounds = AABB()
	if group == "units": _unit(id)
	else: _building(id)
	for i in 3: await process_frame
	crowd._process(0.0)
	var bounds := _bounds(content)
	if infantry_bounds.size != Vector3.ZERO: bounds = infantry_bounds if bounds.size == Vector3.ZERO else bounds.merge(infantry_bounds)
	assert(bounds.size != Vector3.ZERO,"Empty model "+id)
	var center := bounds.get_center()
	var span := maxf(bounds.size.x,maxf(bounds.size.y,bounds.size.z))
	var direction := Vector3(1.35,1.05,-1.8 if group == "units" else 1.8)
	# The buried trench walls need an overhead view to expose the fighting channel.
	if id == "trench": direction = Vector3(1.0,4.0,1.2)
	camera.position = center+direction.normalized()*span*3.0
	camera.look_at(center,Vector3.UP)
	var width := 0.0
	var height := 0.0
	for i in 8:
		var point := bounds.get_endpoint(i)-center
		width = maxf(width,absf(camera.global_basis.x.dot(point))*2.0)
		height = maxf(height,absf(camera.global_basis.y.dot(point))*2.0)
	camera.size = maxf(height,width)*1.12
	for i in 3: await process_frame
	await RenderingServer.frame_post_draw
	var image := view.get_texture().get_image()
	var file := "thumbnails/"+group+"-"+id+".png"
	assert(image.save_png(OUT+file) == OK)
	manifest[group].append({"id":id,"name":title,"file":file})
	print("Rendered ",group," / ",id)
	content.free()
	crowd._process(0.0)

func _run() -> void:
	view = SubViewport.new()
	view.size = Vector2i(640,640)
	view.transparent_bg = true
	view.own_world_3d = true
	view.render_target_update_mode = SubViewport.UPDATE_ALWAYS
	root.add_child(view)
	stage = Node3D.new()
	view.add_child(stage)
	var environment := WorldEnvironment.new()
	environment.environment = Environment.new()
	environment.environment.background_mode = Environment.BG_COLOR
	environment.environment.background_color = Color(0,0,0,0)
	environment.environment.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
	environment.environment.ambient_light_color = Color.WHITE
	environment.environment.ambient_light_energy = 0.8
	stage.add_child(environment)
	for setting: Array in [[Vector3(-38,-35,0),1.3],[Vector3(-25,140,0),0.6]]:
		var light := DirectionalLight3D.new()
		light.rotation_degrees = setting[0]
		light.light_energy = setting[1]
		stage.add_child(light)
	camera = Camera3D.new()
	camera.projection = Camera3D.PROJECTION_ORTHOGONAL
	camera.near = 0.01
	camera.far = 20000.0
	stage.add_child(camera)
	crowd = Crowd.new()
	stage.add_child(crowd)
	var order := ["infantry","engineer","commander","drone_infantry","sniper_team","mortar_60","mortar_81","mortar_120",
		"technical","anti_armor","engineer_technical","bmp2","apc","bradley","abrams","ew_vehicle","mobile_radar","s300",
		"breacher","bulldozer","miner","cargo_truck","artillery_105","artillery_155","uas_team_medium","uas_team_large",
		"little_bird","chinook","apache","f18","c130"]
	for id: String in Data.PRODUCTS:
		if Data.PRODUCTS[id].get("pending",false): manifest.excluded_pending.append(id)
		elif not id in order: order.append(id)
	for id: String in order: await _capture("units",id,Data.PRODUCTS[id].name)
	for kit: Array in [["javelin","Javelin Infantry"],["sa7","SA-7 Infantry"],["stinger","Stinger Infantry"],["machine_gun","Machine-Gun Infantry"],["armour","Armoured Infantry"]]:
		await _capture("units","kit_"+kit[0],kit[1])
	for extra: Array in [["delivery_truck","Delivery Truck"],["train","Freight Train"]]: await _capture("units",extra[0],extra[1])
	for size: String in ["small","medium","large"]:
		for role: String in ["isr","attack"]:
			await _capture("units","drone_"+size+"_"+role,size.capitalize()+" "+("ISR UAV" if role == "isr" else "Attack UAV"))
	await _capture("units","drone_jammer_drone","Jammer UAV")
	for id: String in Data.BUILDINGS: await _capture("buildings",id,Data.BUILDINGS[id].name)
	for id: String in ["wall","trench","bunker","minefield"]: await _capture("buildings",id,Data.WORKS[id].name)
	assert(manifest.units.size() == Data.PRODUCTS.size()-manifest.excluded_pending.size()+14)
	assert(manifest.buildings.size() == Data.BUILDINGS.size()+4)
	var file := FileAccess.open(OUT+"manifest.json",FileAccess.WRITE)
	file.store_string(JSON.stringify(manifest,"\t"))
	file.close()
	print("ROSTER RENDER COMPLETE: ",manifest.units.size()," units, ",manifest.buildings.size()," buildings")
	quit()

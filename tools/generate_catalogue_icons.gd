extends SceneTree

# Regenerates all 40x40 2D HUD catalogue icons in res://assets/ui/catalogue/ directly
# from the live 3D shipping models (units, kits, drones, rail, works, and all 24 buildings),
# without touching sealed paper figures in outputs/roster-images/.
const Data = preload("res://campaign/production_data.gd")
const Rifle = preload("res://prototype3d/rifle_visual.gd")
const Crowd = preload("res://world/infantry_crowd.gd")
const Technical = preload("res://prototype3d/technical_visual.gd")
const Vehicles = preload("res://world/vehicle_models.gd")
const Aircraft = preload("res://world/aircraft_models.gd")
const Factory = preload("res://world/factory_visual.gd")
const Details = preload("res://world/building_details.gd")
const Defense = preload("res://world/defensive_models.gd")

const OUT := "res://assets/ui/catalogue/"
const BG := Color("#20292b")
const RESEARCH_MODELS := {
	"tech_grenades": "infantry/grenade",
	"tech_drone_defense": "vehicles/drone_defense_turret",
	"tech_fiber_fpv": "drones/fiber_spool",
	"tech_thermobaric": "drones/thermobaric_charge",
	"tech_paratroopers": "infantry/paratrooper_parachute",
	"tech_helicopter_ew": "aircraft/heli_ew_pod",
	"tech_jet_survivability": "aircraft/f18_ecm_pod",
}

var view: SubViewport
var stage: Node3D
var camera: Camera3D
var crowd: Node3D
var content: Node3D
var infantry_bounds := AABB()
var generated: Array[String] = []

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
	var bound := AABB(at + Vector3(-1.1, -0.05, -1.25), Vector3(2.2, 2.25, 2.5))
	infantry_bounds = bound if infantry_bounds.size == Vector3.ZERO else infantry_bounds.merge(bound)

func _clamp_subterranean_meshes(node: Node) -> void:
	# Skirted buildings include a -3.5m subterranean concrete skirt for sloped hills.
	# Clamp vertices below y=0.0 in a temporary ArrayMesh copy so HUD icons only show above-ground geometry.
	if node is MeshInstance3D:
		var mi := node as MeshInstance3D
		if mi.mesh != null:
			var src := mi.mesh
			var dst := ArrayMesh.new()
			var changed := false
			for s in src.get_surface_count():
				var arr := src.surface_get_arrays(s)
				var verts: PackedVector3Array = arr[Mesh.ARRAY_VERTEX]
				var clamped := PackedVector3Array()
				clamped.resize(verts.size())
				for i in verts.size():
					var v := verts[i]
					# Convert local vertex y through node position inside BuildingShell/FactoryVisual
					if v.y < -0.02:
						v.y = -0.02
						changed = true
					clamped[i] = v
				arr[Mesh.ARRAY_VERTEX] = clamped
				dst.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arr)
				dst.surface_set_material(s, src.surface_get_material(s))
			if changed:
				mi.mesh = dst
	for child in node.get_children():
		_clamp_subterranean_meshes(child)

func _spawn_unit(id: String) -> void:
	if id.begins_with("kit_"):
		var key := id.trim_prefix("kit_")
		_figure("infantry", Vector3.ZERO, "machine_gun" if key == "machine_gun" else "", key if key in ["javelin", "sa7", "stinger"] else "", key == "armour")
	elif id == "train":
		content.add_child(load("res://assets/models/rail/locomotive.glb").instantiate())
		var car: Node3D = load("res://assets/models/rail/boxcar.glb").instantiate()
		car.position.z = 16.0
		content.add_child(car)
	elif id in ["delivery_truck", "mortar_technical"]:
		content.add_child(Technical.new(id, false))
	elif id.begins_with("drone_") and id != "drone_infantry":
		var key := id.trim_prefix("drone_")
		var airframe: Node3D = load("res://assets/models/drones/" + key + ".glb").instantiate()
		airframe.rotation.y = PI
		content.add_child(airframe)
	else:
		var spec: Dictionary = Data.PRODUCTS[id]
		var kind: String = spec.sim.kind
		if id == "sniper_team":
			for i in 3:
				_figure(id, Vector3((i - 1) * 0.9, 0, abs(i - 1) * 0.65), ["sniper", "spotter", "guard"][i])
		elif kind == "rifle":
			var count := 1 if id == "commander" else 2
			for i in count:
				_figure(id, Vector3((i - (count - 1) * 0.5) * 1.1, 0, 0))
		elif kind == "mortar":
			content.add_child(load("res://assets/models/infantry/%smm.glb" % id).instantiate())
			_figure(id, Vector3(1.1, 0, 0.8))
		elif id in ["artillery_105", "artillery_155"]:
			var gun = Vehicles.build("howitzer" if id == "artillery_105" else "heavy_howitzer")
			content.add_child(gun)
			gun.set_gun_deployment(1.0)
		elif Vehicles.SCENES.has(id):
			content.add_child(Vehicles.build(id))
		elif Technical.SCENES.has(id):
			content.add_child(Technical.new(id, false))
		elif Aircraft.SCENES.has(id):
			content.add_child(Aircraft.build(id))
		else:
			push_error("No 3D visual for unit: " + id)
			quit(2)

func _spawn_building(id: String) -> void:
	if id in ["wall", "trench", "minefield"]:
		content.add_child(Defense.make(id, 5.0, {"module": "straight"} if id == "trench" else {}))
	elif id == "bunker":
		var bunker: Node3D = load("res://assets/models/defenses/dug_in_bunker.glb").instantiate()
		bunker.scale = Vector3.ONE * Defense.OCCUPANT_SCALE
		content.add_child(bunker)
	elif id == "rail_track":
		content.add_child(load("res://assets/models/rail/rail_track_5m.glb").instantiate())
	else:
		var spec: Dictionary = Data.BUILDINGS[id]
		if Factory.supports(id):
			var node := Factory.create(content, spec.size, 0.0, id)
			if id in Factory.SKIRTED_KINDS:
				_clamp_subterranean_meshes(node)
		else:
			var body := MeshInstance3D.new()
			var box := BoxMesh.new()
			box.size = spec.size
			body.mesh = box
			body.position.y = spec.size.y * 0.5
			var mat := StandardMaterial3D.new()
			mat.albedo_color = spec.color
			body.material_override = mat
			content.add_child(body)
			Details.decorate(body, id, spec.size, spec.size.y)

func _bounds(node: Node3D, inherited := Transform3D.IDENTITY) -> AABB:
	if not node.visible:
		return AABB()
	var local: Transform3D = inherited * node.transform
	var result := AABB()
	if node is MeshInstance3D:
		result = local * (node as MeshInstance3D).get_aabb()
	for child in node.get_children():
		if child is Node3D:
			var bound := _bounds(child, local)
			if bound.size != Vector3.ZERO:
				result = bound if result.size == Vector3.ZERO else result.merge(bound)
	return result

func _capture_icon(group: String, id: String) -> void:
	content = Node3D.new()
	stage.add_child(content)
	infantry_bounds = AABB()
	if group == "units":
		_spawn_unit(id)
	elif group == "research":
		content.add_child(load("res://assets/models/" + RESEARCH_MODELS[id] + ".glb").instantiate())
	else:
		_spawn_building(id)
	for _i in 3:
		await process_frame
	crowd._process(0.0)
	var bounds := _bounds(content)
	if infantry_bounds.size != Vector3.ZERO:
		bounds = infantry_bounds if bounds.size == Vector3.ZERO else bounds.merge(infantry_bounds)
	if id == "tech_jet_survivability":
		# The aircraft mesh attachment places two pods on opposite wings.
		# Frame the outer edge of the model to show one complete pod at icon size.
		var outer_x := bounds.end.x
		bounds.size.x = 0.4
		bounds.position.x = outer_x - bounds.size.x
	assert(bounds.size != Vector3.ZERO, "Empty 3D bounds for " + id)
	var center := bounds.get_center()
	var span := maxf(bounds.size.x, maxf(bounds.size.y, bounds.size.z))
	var direction := Vector3(1.35, 1.05, -1.8 if group == "units" else 1.8)
	if id == "trench":
		direction = Vector3(1.0, 4.0, 1.2)
	camera.position = center + direction.normalized() * span * 3.0
	camera.look_at(center, Vector3.UP)
	var width := 0.0
	var height := 0.0
	for i in 8:
		var point := bounds.get_endpoint(i) - center
		width = maxf(width, absf(camera.global_basis.x.dot(point)) * 2.0)
		height = maxf(height, absf(camera.global_basis.y.dot(point)) * 2.0)
	camera.size = maxf(height, width) * 1.12
	for _i in 3:
		await process_frame
	await RenderingServer.frame_post_draw
	var raw := view.get_texture().get_image()
	var used := raw.get_used_rect()
	assert(used.size.x > 0 and used.size.y > 0, "Blank render for " + id)
	var cropped := raw.get_region(used)
	var factor := 36.0 / maxf(cropped.get_width(), cropped.get_height())
	cropped.resize(maxi(1, roundi(cropped.get_width() * factor)), maxi(1, roundi(cropped.get_height() * factor)), Image.INTERPOLATE_LANCZOS)
	var icon := Image.create(40, 40, false, Image.FORMAT_RGBA8)
	icon.fill(BG)
	icon.blend_rect(cropped, Rect2i(Vector2i.ZERO, cropped.get_size()), (Vector2i(40, 40) - cropped.get_size()) / 2)
	assert(icon.save_png(OUT + id + ".png") == OK, "Failed saving " + id)
	generated.append(id)
	content.free()
	crowd._process(0.0)

func _save_sheet(sheet_path: String) -> void:
	var cols := 10
	var rows := ceili(float(generated.size()) / cols)
	var cell := 88
	var sheet := Image.create(cols * cell, rows * cell, false, Image.FORMAT_RGBA8)
	sheet.fill(Color("#141a1d"))
	for idx in generated.size():
		var id := generated[idx]
		var img := Image.load_from_file(OUT + id + ".png")
		img.resize(80, 80, Image.INTERPOLATE_NEAREST)
		var gx := (idx % cols) * cell + 4
		var gy := (idx / cols) * cell + 4
		sheet.blit_rect(img, Rect2i(0, 0, 80, 80), Vector2i(gx, gy))
	sheet.save_png(sheet_path)

func _run() -> void:
	DirAccess.make_dir_recursive_absolute(ProjectSettings.globalize_path(OUT))
	view = SubViewport.new()
	view.size = Vector2i(640, 640)
	view.transparent_bg = true
	view.own_world_3d = true
	view.render_target_update_mode = SubViewport.UPDATE_ALWAYS
	root.add_child(view)
	stage = Node3D.new()
	view.add_child(stage)
	var environment := WorldEnvironment.new()
	environment.environment = Environment.new()
	environment.environment.background_mode = Environment.BG_COLOR
	environment.environment.background_color = Color(0, 0, 0, 0)
	environment.environment.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
	environment.environment.ambient_light_color = Color.WHITE
	environment.environment.ambient_light_energy = 0.82
	stage.add_child(environment)
	for setting: Array in [[Vector3(-38, -35, 0), 1.35], [Vector3(-25, 140, 0), 0.65]]:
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

	if "--research" in OS.get_cmdline_user_args():
		for id: String in RESEARCH_MODELS:
			await _capture_icon("research", id)
		print("RESEARCH_ICONS_DONE count=%d" % generated.size())
		quit()
		return

	var order := [
		"infantry", "engineer", "commander", "drone_infantry", "sniper_team",
		"mortar_60", "mortar_81", "mortar_120",
		"technical", "anti_armor", "engineer_technical", "mortar_technical",
		"bmp2", "apc", "bradley", "abrams", "ew_vehicle", "mobile_radar", "s300",
		"breacher", "bulldozer", "miner", "cargo_truck", "delivery_truck",
		"artillery_105", "artillery_155", "uas_team_medium", "uas_team_large",
		"little_bird", "chinook", "apache", "f18", "c130", "train"
	]
	for id: String in Data.PRODUCTS:
		if not Data.PRODUCTS[id].get("pending", false) and not (id in order):
			order.append(id)
	for id: String in order:
		await _capture_icon("units", id)
	for kit: String in ["javelin", "sa7", "stinger", "machine_gun", "armour"]:
		await _capture_icon("units", "kit_" + kit)
	for sz: String in ["small", "medium", "large"]:
		for role: String in ["isr", "attack"]:
			await _capture_icon("units", "drone_" + sz + "_" + role)
	await _capture_icon("units", "drone_jammer_drone")
	for id: String in Data.BUILDINGS:
		await _capture_icon("buildings", id)
	for id: String in ["wall", "trench", "bunker", "minefield", "rail_track"]:
		await _capture_icon("buildings", id)
	for id: String in RESEARCH_MODELS:
		await _capture_icon("research", id)

	for arg: String in OS.get_cmdline_user_args():
		if arg.begins_with("--sheet="):
			_save_sheet(arg.trim_prefix("--sheet="))
	print("CATALOGUE_ICONS_DONE count=%d" % generated.size())
	quit()

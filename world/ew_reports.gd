extends RefCounted

const World = preload("res://shared/world.gd")
const COLOR := Color("#dfabed")
var world
var nodes := {}

func _init(owner_world) -> void:
	world = owner_world

func sync() -> void:
	var reports: Dictionary = world.forces.ew_reports.duplicate()
	for id: String in world.forces.radar_reports[world.player_side()]:
		reports["radar:"+id] = world.forces.radar_reports[world.player_side()][id]
	var own: Dictionary = world.player_units() # Only the player's own jammers are drawn.
	for id: String in own:
		if own[id].get("jamming",false):
			reports["jam:"+id] = {"position":own[id].position,"radius":world.forces.jam_radius()}
	# Compact pulses belong only to known vehicles; hidden emitters never leak.
	for roster: Dictionary in [world.forces._units,world.forces._enemies]:
		for id: String in roster:
			var unit: Dictionary = roster[id]
			var known: bool = own.has(id) or world.spectator_mode or (world.forces._visible.has(id) if world.player_side() == "blue" else world.forces.red_sees(unit))
			if known and unit.get("electronic_warfare",false) and unit.get("ew_active",true) and float(unit.get("hp",0.0)) > 0.0:
				reports["emit:"+id] = {"position":unit.position,"radius":2.5,"emission":true}
	for id: String in nodes.keys():
		if not reports.has(id):
			nodes[id].root.queue_free()
			nodes[id].label.queue_free()
			nodes.erase(id)
	for id: String in reports:
		var report: Dictionary = reports[id]
		if not nodes.has(id):
			var root := Node3D.new()
			root.name = "EWLaunchArea"
			world.add_child(root)
			var ring := MeshInstance3D.new()
			ring.mesh = ImmediateMesh.new()
			ring.material_override = world._flat(COLOR)
			if report.get("emission",false):
				ring.material_override.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
			ring.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
			root.add_child(ring)
			var label: Label3D = world._label("",Vector3.ZERO,24,COLOR)
			nodes[id] = {"root":root,"ring":ring,"label":label}
		var view: Dictionary = nodes[id]
		if report.get("emission",false):
			view.label.visible = false
			view.ring.material_override.albedo_color = Color(COLOR,0.2+0.25*(0.5+0.5*sin(world.forces.combat_clock*TAU/2.0)))
		var shape := [report.position,report.radius]
		if view.get("shape") != shape:
			view.shape = shape
			var mesh: ImmediateMesh = view.ring.mesh
			mesh.clear_surfaces()
			mesh.surface_begin(Mesh.PRIMITIVE_TRIANGLES)
			for i in 64:
				var a := float(i)*TAU/64
				var b := float(i+1)*TAU/64
				for corner: Vector2 in [Vector2(a,-0.6),Vector2(a,0.6),Vector2(b,0.6),Vector2(a,-0.6),Vector2(b,0.6),Vector2(b,-0.6)]:
					var point: Vector2 = report.position+Vector2.from_angle(corner.x)*(float(report.radius)+corner.y)
					mesh.surface_add_vertex(world.ground(point,1.2))
			mesh.surface_end()
		view.label.position = world.ground(report.position,15)
		var next_text := "EW · estimated UAV launch area\n±%d units · %ds" % [report.radius,ceili(report.remaining)] if report.has("remaining") else "Jammer on"
		if report.get("radar",false): next_text = "Radar: artillery firing position\n%d s" % ceili(report.remaining)
		if view.label.text != next_text: view.label.text = next_text

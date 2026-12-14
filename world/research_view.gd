extends PanelContainer

const Research = preload("res://campaign/research.gd")
const SteelTheme = preload("res://world/steel_theme.gd")
const Icons = preload("res://world/product_icons.gd")

const BRANCH_ORDER := ["Infantry","Vehicles","Drones","Aircraft","Artillery"]
const HEADER_H := 26.0
const BAND_H := 128.0
const TREE_H := HEADER_H + 4.0 * BAND_H
const TIER_W := 112.0
const CARD_W := 188.0
const CARD_H := 104.0
const ICON_SIZE := 32.0
const COL_GAP := 10.0
const BRANCH_GAP := 28.0
const PAD_X := 12.0

const ROLES := {
	"unit":{"label":"Unit / Structure","accent":Color("#5da2e6"),"fill":Color("#1a2d40"),"locked":Color("#121c27")},
	"kit":{"label":"Weapons & Kit","accent":Color("#e09f45"),"fill":Color("#382717"),"locked":Color("#221911")},
	"mobility":{"label":"Mobility & Airlift","accent":Color("#65b882"),"fill":Color("#1a3326"),"locked":Color("#122019")},
	"recon":{"label":"Recon & EW","accent":Color("#a582e8"),"fill":Color("#2a213d"),"locked":Color("#1a1625")},
}
const ROLE_ORDER := ["unit","kit","mobility","recon"]
const NODE_ROLE := {
	"sniper":"unit","mobile_radar":"unit","little_bird":"unit","airstrip":"unit","c130":"unit",
	"machine_gun":"kit","shock":"kit","grenades":"kit","specialist":"kit","cqb":"kit","capacity":"kit",
	"vehicle_ammo_cache":"kit","thermobaric":"kit","fiber_fpv":"kit","marsupial":"kit",
	"jet_payload":"kit","artillery_range":"kit","gps_munition":"kit",
	"raider":"mobility","fast_rope":"mobility","woodland_mobility":"mobility","vehicle_airlift":"mobility",
	"ground_control":"mobility","nap_of_the_earth":"mobility","paratroopers":"mobility",
	"airborne_drones":"recon","vehicle_scout":"recon","drone_defense":"recon","yoyo":"recon","eyes":"recon",
	"gps_hardened":"recon","thermals":"recon","radio_relay":"recon","air_jammer":"recon",
	"helicopter_ew":"recon","jet_survivability":"recon",
}
const ART := {
	"machine_gun":"kit_machine_gun","shock":"kit_armour","grenades":"tech_grenades","specialist":"kit_javelin",
	"cqb":"infantry","capacity":"kit_stinger","sniper":"sniper_team","raider":"infantry",
	"fast_rope":"chinook","airborne_drones":"drone_infantry","mobile_radar":"mobile_radar",
	"vehicle_airlift":"chinook","vehicle_scout":"drone_small_isr","vehicle_ammo_cache":"ammo_cache",
	"drone_defense":"tech_drone_defense","woodland_mobility":"apc","yoyo":"drone_small_isr",
	"eyes":"drone_medium_isr","gps_hardened":"ew_vehicle","thermals":"drone_medium_isr",
	"ground_control":"uas_team_medium","radio_relay":"drone_medium_isr","thermobaric":"tech_thermobaric",
	"fiber_fpv":"tech_fiber_fpv","air_jammer":"drone_jammer_drone","marsupial":"drone_large_isr",
	"little_bird":"little_bird","helicopter_ew":"tech_helicopter_ew","nap_of_the_earth":"little_bird",
	"airstrip":"airstrip","c130":"c130","paratroopers":"tech_paratroopers","jet_payload":"f18",
	"jet_survivability":"tech_jet_survivability","artillery_range":"artillery_155","gps_munition":"artillery_105",
}
const CAPABILITY := {
	"machine_gun":"Buy machine guns for stronger deployed fire.",
	"shock":"Buy body armour to reduce infantry damage taken.",
	"grenades":"Buy and resupply one grenade per soldier.",
	"specialist":"Buy Javelins, Stingers and jammers.",
	"cqb":"Infantry deal 25% more damage at close range.",
	"capacity":"Carry two different equipment items per soldier.",
	"sniper":"Recruit attachable sniper teams with double rifle range.",
	"raider":"Move faster in woods and assault from helicopters.",
	"fast_rope":"Unload infantry into woods from a hover.",
	"airborne_drones":"Fly small drones from hovering helicopters.",
	"mobile_radar":"Detect aircraft and locate enemy artillery fire.",
	"vehicle_airlift":"Carry light vehicle formations in Chinooks.",
	"vehicle_scout":"Launch a scout drone from a Bradley or Abrams.",
	"vehicle_ammo_cache":"Armed vehicles carry one spare full reload.",
	"drone_defense":"Vehicles engage nearby small drones automatically.",
	"woodland_mobility":"Double vehicle speed in woods.",
	"yoyo":"Relieve low-endurance ISR drones automatically.",
	"eyes":"Keep two ISR drones airborne per drone unit.",
	"gps_hardened":"Drones have a 25% chance to resist EW shots.",
	"thermals":"ISR drones spot infantry concealed in woodland.",
	"ground_control":"Drone crews move at half speed while flying.",
	"radio_relay":"Nearby ISR drones extend attack drone range.",
	"thermobaric":"Small attack drones hit dug-in infantry harder.",
	"fiber_fpv":"EW-immune small attack drones with shorter range.",
	"air_jammer":"ISR drones drop a short-lived anti-drone jammer.",
	"marsupial":"Large ISR drones release two small attack drones.",
	"little_bird":"Build a light helicopter that carries six troops.",
	"helicopter_ew":"Airborne helicopters jam nearby small drones.",
	"nap_of_the_earth":"Halve radar and visual detection of helicopters.",
	"airstrip":"Build forward landing and refuelling strips.",
	"c130":"Build a transport aircraft that carries 48 troops.",
	"paratroopers":"C-130s can drop troops by parachute.",
	"jet_payload":"F/A-18s carry two extra bombs.",
	"jet_survivability":"F/A-18s can evade surface-to-air shots.",
	"artillery_range":"105 mm and 155 mm guns fire 15% farther.",
	"gps_munition":"Halve artillery spread against moving units.",
}

class _Meter extends Control:
	var value := 0.0:
		set(v):
			value = clampf(v,0.0,100.0)
			queue_redraw()
	var fill_color := Color("#6e9bc5"):
		set(c):
			fill_color = c
			queue_redraw()

	func _draw() -> void:
		draw_rect(Rect2(Vector2.ZERO,size),Color(0,0,0,0.52))
		if value > 0.0:
			draw_rect(Rect2(0,0,roundf(size.x * value / 100.0),size.y),fill_color)

class _TierRail extends Control:
	var combat_score := 0.0

	func _draw() -> void:
		var font := ThemeDB.fallback_font
		draw_rect(Rect2(0,0,size.x,HEADER_H),Color("#10161c"))
		draw_line(Vector2(0,HEADER_H),Vector2(size.x,HEADER_H),Color("#394754"),1.0)
		draw_string(font,Vector2(10,17),"TIER / GATE",HORIZONTAL_ALIGNMENT_LEFT,size.x-14,10,Color("#9fb0bd"))
		for tier in range(1,5):
			var y := HEADER_H + float(tier - 1) * BAND_H
			var gate := Research.gate(tier)
			var unlocked := combat_score + 0.0001 >= gate
			var bg := Color("#151d25") if tier % 2 == 1 else Color("#19232d")
			if not unlocked: bg = bg.darkened(0.2)
			draw_rect(Rect2(0,y,size.x,BAND_H),bg)
			draw_rect(Rect2(0,y+2,4,BAND_H-4),Color("#78ba99") if unlocked else Color("#8c6d3b"))
			draw_line(Vector2(0,y+BAND_H),Vector2(size.x,y+BAND_H),Color("#2d3944"),1.0)
			draw_string(font,Vector2(12,y+44),"TIER %d" % tier,HORIZONTAL_ALIGNMENT_LEFT,size.x-16,13,Color("#eef3ef") if unlocked else Color("#9ba5ad"))
			var gate_label := "No gate" if gate <= 0.0 else "%d score" % ceili(gate)
			draw_string(font,Vector2(12,y+64),gate_label,HORIZONTAL_ALIGNMENT_LEFT,size.x-16,11,Color("#c5d0d8") if unlocked else Color("#8c969e"))
			var state_text := "UNLOCKED" if unlocked else "%d / %d" % [floori(combat_score),ceili(gate)]
			draw_string(font,Vector2(12,y+84),state_text,HORIZONTAL_ALIGNMENT_LEFT,size.x-16,10,Color("#78ba99") if unlocked else Color("#d8b46a"))
		draw_line(Vector2(size.x-1,0),Vector2(size.x-1,size.y),Color("#394754"),1.0)

class _TreeCanvas extends Control:
	var viewport_w := 0.0
	var combat_score := 0.0
	var branch_spans: Array = []
	var dividers: PackedFloat32Array = PackedFloat32Array()
	var root_stems: Array = []
	var connectors: Array = []

	func _draw() -> void:
		var w := maxf(size.x,viewport_w)
		var font := ThemeDB.fallback_font
		draw_rect(Rect2(0,0,w,HEADER_H),Color("#10161c"))
		for tier in range(1,5):
			var y := HEADER_H + float(tier - 1) * BAND_H
			var unlocked := combat_score + 0.0001 >= Research.gate(tier)
			var bg := Color("#141c24") if tier % 2 == 1 else Color("#19232c")
			if not unlocked: bg = bg.darkened(0.18)
			draw_rect(Rect2(0,y,w,BAND_H),bg)
			draw_line(Vector2(0,y),Vector2(w,y),Color("#303d49"),1.0)
		draw_line(Vector2(0,TREE_H-1),Vector2(w,TREE_H-1),Color("#303d49"),1.0)
		for x: float in dividers:
			draw_line(Vector2(x,4),Vector2(x,TREE_H-4),Color(0.32,0.40,0.47,0.5),1.0)
		for span: Dictionary in branch_spans:
			var rect := Rect2(float(span.x0),3.0,maxf(60.0,float(span.x1)-float(span.x0)),HEADER_H-6.0)
			draw_rect(rect,Color("#1d2833"))
			draw_rect(Rect2(rect.position.x,rect.position.y,rect.size.x,2.0),Color("#56697a"))
			draw_string(font,Vector2(rect.position.x,rect.position.y+15.0),String(span.branch).to_upper(),HORIZONTAL_ALIGNMENT_CENTER,rect.size.x,11,Color("#dce4ea"))
		for stem: Vector2 in root_stems:
			draw_line(Vector2(stem.x,HEADER_H),stem,Color(0.03,0.05,0.07,0.8),3.5)
			draw_line(Vector2(stem.x,HEADER_H),stem,Color("#556677"),1.5)
		for edge: Dictionary in connectors:
			var pts: PackedVector2Array = edge.points
			var pipe_color := _pipe_color(String(edge.state))
			var pipe_w := 2.5 if edge.state in ["done","active"] else 1.8
			for i in range(pts.size() - 1):
				draw_line(pts[i],pts[i+1],Color(0.03,0.05,0.07,0.88),pipe_w + 2.2)
			for i in range(pts.size() - 1):
				draw_line(pts[i],pts[i+1],pipe_color,pipe_w)
			var start := pts[0]
			var tip := pts[pts.size() - 1]
			draw_circle(start,2.6,pipe_color)
			var arrow := PackedVector2Array([tip,tip + Vector2(-4.5,-6.0),tip + Vector2(4.5,-6.0)])
			draw_colored_polygon(arrow,pipe_color)

	func _pipe_color(state: String) -> Color:
		match state:
			"done": return Color("#78ba99")
			"active": return Color("#f2d16b")
			"ready": return Color("#9ec4b2")
			"gated": return Color("#7b90a3")
		return Color("#495866")

var world
var unit_id := ""
var heading := Label.new()
var status := Label.new()
var legend_bar := HBoxContainer.new()
var rows := {}
var actions := {}
var meters := {}
var portraits := {}
var stripes := {}
var progress_labels := {}
var body := VBoxContainer.new()
var equipment_grid := GridContainer.new()
var branches := TabBar.new()
var scroll := ScrollContainer.new()
var tier_clip := Control.new()
var tier_rail := _TierRail.new()
var tree_canvas := _TreeCanvas.new()
var _wait := 0.0
var _style_cache := {}

static func role_of(id: String) -> String:
	return NODE_ROLE.get(id,"kit")

func _ready() -> void:
	name = "ResearchTree"
	theme = SteelTheme.build()
	var panel_box := SteelTheme._box("panel.png",12,10)
	panel_box.content_margin_top = 8
	panel_box.content_margin_bottom = 8
	add_theme_stylebox_override("panel",panel_box)
	resized.connect(_center_in_viewport)
	_fit_viewport()
	add_child(body)
	body.add_theme_constant_override("separation",6)

	var top := HBoxContainer.new()
	top.add_theme_constant_override("separation",10)
	body.add_child(top)
	heading.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	heading.add_theme_font_size_override("font_size",18)
	top.add_child(heading)

	legend_bar.name = "RoleLegend"
	legend_bar.add_theme_constant_override("separation",6)
	for role_id: String in ROLE_ORDER:
		var role: Dictionary = ROLES[role_id]
		var badge := PanelContainer.new()
		badge.name = "Legend_" + role_id
		var box := StyleBoxFlat.new()
		box.bg_color = role.fill
		box.border_color = role.accent
		box.set_border_width_all(1)
		box.border_width_left = 4
		box.content_margin_left = 7
		box.content_margin_right = 7
		box.content_margin_top = 3
		box.content_margin_bottom = 3
		badge.add_theme_stylebox_override("panel",box)
		var tag := Label.new()
		tag.text = role.label
		tag.add_theme_font_size_override("font_size",11)
		badge.add_child(tag)
		legend_bar.add_child(badge)
	top.add_child(legend_bar)

	var pause := Button.new()
	pause.text = "Pause research"
	pause.tooltip_text = "Pause active project (accumulated RP progress is kept)"
	pause.pressed.connect(func():
		if world != null: world.forces.select_research(world.player_side(),"")
		refresh())
	top.add_child(pause)

	var close := Button.new()
	close.text = "Close"
	close.pressed.connect(hide)
	top.add_child(close)

	status.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	status.custom_minimum_size.x = 960
	status.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	status.add_theme_font_size_override("font_size",12)
	body.add_child(status)

	for branch_name: String in BRANCH_ORDER:
		branches.add_tab(branch_name)
	branches.add_tab("All")
	branches.current_tab = BRANCH_ORDER.size()
	branches.tab_changed.connect(func(_tab: int):
		scroll.scroll_horizontal = 0
		refresh())
	body.add_child(branches)

	equipment_grid.name = "Equipment"
	equipment_grid.columns = 4
	equipment_grid.add_theme_constant_override("h_separation",8)
	equipment_grid.add_theme_constant_override("v_separation",6)
	body.add_child(equipment_grid)
	for item: String in Research.ITEMS:
		var button := Button.new()
		button.custom_minimum_size = Vector2(256,48)
		button.add_theme_font_size_override("font_size",11)
		button.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		button.pressed.connect(func():
			var unit: Dictionary = world.player_units().get(unit_id,{})
			var error: String = world.forces.remove_equipment(unit_id,item) if item in world.forces.equipment_items(unit) else world.forces.purchase_equipment(unit_id,item)
			world.notify(error if error != "" else "Equipment order accepted")
			refresh())
		equipment_grid.add_child(button)
		actions[item] = button
	var resupply := Button.new()
	resupply.custom_minimum_size = Vector2(256,48)
	resupply.add_theme_font_size_override("font_size",11)
	resupply.text = "Resupply equipment / 1 Advanced Munitions"
	resupply.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	resupply.pressed.connect(func(): world.notify(world.forces.resupply_equipment(unit_id)); refresh())
	equipment_grid.add_child(resupply)

	var tree_row := HBoxContainer.new()
	tree_row.add_theme_constant_override("separation",0)
	tree_row.size_flags_vertical = Control.SIZE_EXPAND_FILL
	body.add_child(tree_row)

	tier_clip.clip_contents = true
	tier_clip.custom_minimum_size = Vector2(TIER_W,0)
	tier_clip.size_flags_vertical = Control.SIZE_EXPAND_FILL
	tree_row.add_child(tier_clip)
	tier_rail.size = Vector2(TIER_W,TREE_H)
	tier_clip.add_child(tier_rail)

	scroll.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
	scroll.get_v_scroll_bar().value_changed.connect(func(v: float): tier_rail.position.y = -v)
	scroll.resized.connect(func():
		tree_canvas.viewport_w = scroll.size.x
		tree_canvas.queue_redraw())
	scroll.gui_input.connect(_on_scroll_input)
	tree_row.add_child(scroll)
	scroll.add_child(tree_canvas)

	for id: String in Research.NODES:
		var node: Dictionary = Research.NODES[id]
		var button := Button.new()
		button.name = "Tech_" + id
		button.accessibility_name = node.name
		button.accessibility_description = CAPABILITY[id]
		button.size = Vector2(CARD_W,CARD_H)
		button.custom_minimum_size = Vector2(CARD_W,CARD_H)

		var stripe := ColorRect.new()
		stripe.position = Vector2(2,2)
		stripe.size = Vector2(4,CARD_H - 4.0)
		stripe.color = ROLES[role_of(id)].accent
		stripe.mouse_filter = Control.MOUSE_FILTER_IGNORE
		button.add_child(stripe)
		stripes[id] = stripe

		var portrait := TextureRect.new()
		portrait.texture = Icons.cutout(Icons.icon(ART[id]))
		portrait.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
		portrait.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
		portrait.mouse_filter = Control.MOUSE_FILTER_IGNORE
		button.add_child(portrait)
		portrait.position = Vector2(9,5)
		portrait.size = Vector2(ICON_SIZE,ICON_SIZE)
		portraits[id] = portrait

		_card_label(button,"Title",node.name,Rect2(46,4,CARD_W-54,35),12,Color("#eef2ee"))
		_card_label(button,"Capability",CAPABILITY[id],Rect2(10,39,CARD_W-18,33),11,Color("#c7d0d8"))
		progress_labels[id] = _card_label(button,"Progress","",Rect2(10,73,CARD_W-18,23),10,Color("#aab9c6"))

		var meter := _Meter.new()
		meter.name = "Meter"
		meter.position = Vector2(8,97)
		meter.size = Vector2(CARD_W - 14.0,4)
		meter.mouse_filter = Control.MOUSE_FILTER_IGNORE
		button.add_child(meter)
		meters[id] = meter

		button.pressed.connect(func():
			world.notify(world.forces.select_research(world.player_side(),id))
			refresh())
		tree_canvas.add_child(button)
		rows[id] = button

	refresh()

func _card_label(button: Button, label_name: String, copy: String, rect: Rect2, font_size: int, ink: Color) -> Label:
	var label := Label.new()
	label.name = label_name
	label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	label.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	label.mouse_filter = Control.MOUSE_FILTER_IGNORE
	label.add_theme_constant_override("line_spacing",1)
	label.add_theme_font_size_override("font_size",font_size)
	label.add_theme_color_override("font_color",ink)
	button.add_child(label)
	label.position = rect.position
	label.size = rect.size
	label.text = copy
	return label

func _viewport_size() -> Vector2:
	var vp := get_viewport_rect().size
	return Vector2(1184,752) if vp.x <= 0.0 or vp.y <= 0.0 else vp

func _fit_viewport() -> void:
	set_anchors_preset(Control.PRESET_TOP_LEFT)
	var vp := _viewport_size()
	custom_minimum_size = Vector2(minf(1140.0,vp.x - 24.0),minf(704.0,vp.y - 28.0))
	size = custom_minimum_size
	_center_in_viewport()

func _center_in_viewport() -> void:
	var vp := _viewport_size()
	position = ((vp - size) * 0.5).floor()

func _on_scroll_input(event: InputEvent) -> void:
	if not (event is InputEventMouseButton and event.pressed): return
	var vbar := scroll.get_v_scroll_bar()
	if vbar.max_value > vbar.page + 1.0: return
	if event.button_index == MOUSE_BUTTON_WHEEL_DOWN:
		scroll.scroll_horizontal += 84
		accept_event()
	elif event.button_index == MOUSE_BUTTON_WHEEL_UP:
		scroll.scroll_horizontal = maxi(0,scroll.scroll_horizontal - 84)
		accept_event()

func _card_style(role_id: String, btn_state: String, res_state: String) -> StyleBoxFlat:
	var key := role_id + ":" + btn_state + ":" + res_state
	if _style_cache.has(key): return _style_cache[key]
	var role: Dictionary = ROLES.get(role_id,ROLES.kit)
	var box := StyleBoxFlat.new()
	var fill: Color = role.locked if res_state == "locked" else role.fill
	if btn_state == "hover" and res_state != "locked": fill = fill.lightened(0.14)
	elif btn_state == "pressed" and res_state != "locked": fill = fill.lightened(0.20)
	box.bg_color = fill
	box.set_border_width_all(2 if res_state in ["active","done"] else 1)
	var frame: Color = role.accent.lerp(Color("#6b7a88"),0.45)
	if res_state == "active": frame = Color("#f2d16b")
	elif res_state == "done": frame = Color("#78ba99")
	elif res_state == "locked": frame = Color("#2a343d")
	elif btn_state == "hover": frame = Color("#d8b46a")
	box.border_color = frame
	_style_cache[key] = box
	return box

func _branch_nodes(branch: String) -> Array:
	var pool: Array = []
	for id: String in Research.NODES:
		if Research.NODES[id].get("branch","Infantry") == branch:
			pool.append(id)
	return pool

func _place_subtree(id: String, pool: Array, cursor: float, cols: Dictionary) -> float:
	var kids := pool.filter(func(k: String): return Research.NODES[k].requires == id)
	if kids.is_empty():
		cols[id] = cursor
		return cursor + 1.0
	var next := cursor
	for kid: String in kids:
		next = _place_subtree(kid,pool,next,cols)
	cols[id] = 0.5 * (float(cols[kids[0]]) + float(cols[kids[kids.size() - 1]]))
	return next

func _layout_tree(research, tab_title: String) -> void:
	var active_branches: Array = BRANCH_ORDER if tab_title == "All" else [tab_title]
	var shown := {}
	var x_cursor := PAD_X
	var spans: Array = []
	var divs := PackedFloat32Array()
	var stems: Array = []
	for b_idx in active_branches.size():
		var branch: String = active_branches[b_idx]
		var pool := _branch_nodes(branch)
		var roots := pool.filter(func(id: String):
			var req: String = Research.NODES[id].requires
			return req == "" or not (req in pool))
		var cols := {}
		var col_count := 0.0
		for root_id: String in roots:
			col_count = _place_subtree(root_id,pool,col_count,cols)
		for id: String in pool:
			if not cols.has(id):
				cols[id] = col_count
				col_count += 1.0
		var branch_w := maxf(1.0,col_count) * CARD_W + maxf(0.0,col_count - 1.0) * COL_GAP
		spans.append({"branch":branch,"x0":x_cursor,"x1":x_cursor + branch_w})
		for id: String in pool:
			var tier: int = int(Research.NODES[id].tier)
			var cx := x_cursor + float(cols[id]) * (CARD_W + COL_GAP)
			var cy := HEADER_H + float(tier - 1) * BAND_H + (BAND_H - CARD_H) * 0.5
			rows[id].position = Vector2(roundf(cx),roundf(cy))
			rows[id].size = Vector2(CARD_W,CARD_H)
			shown[id] = true
			if id in roots:
				stems.append(Vector2(roundf(cx + CARD_W * 0.5),roundf(cy)))
		x_cursor += branch_w
		if b_idx + 1 < active_branches.size():
			divs.append(roundf(x_cursor + BRANCH_GAP * 0.5))
			x_cursor += BRANCH_GAP
	x_cursor += PAD_X

	for id: String in rows:
		rows[id].visible = shown.has(id)

	var edges: Array = []
	for id: String in Research.NODES:
		if not shown.has(id): continue
		var req: String = Research.NODES[id].requires
		if req == "" or not shown.has(req): continue
		var p_rect := Rect2(rows[req].position,rows[req].size)
		var c_rect := Rect2(rows[id].position,rows[id].size)
		var p0 := Vector2(roundf(p_rect.position.x + p_rect.size.x * 0.5),p_rect.end.y)
		var p3 := Vector2(roundf(c_rect.position.x + c_rect.size.x * 0.5),c_rect.position.y)
		var mid_y := roundf(p3.y - (BAND_H - CARD_H) * 0.5)
		var pts := PackedVector2Array([p0,p3]) if is_equal_approx(p0.x,p3.x) else PackedVector2Array([p0,Vector2(p0.x,mid_y),Vector2(p3.x,mid_y),p3])
		var edge_state := "locked"
		if research != null:
			if research.has(req) and research.has(id): edge_state = "done"
			elif research.active == id: edge_state = "active"
			elif research.has(req):
				edge_state = "ready" if research.combat_score + 0.0001 >= Research.gate(int(Research.NODES[id].tier)) else "gated"
		edges.append({"from":req,"to":id,"points":pts,"state":edge_state})

	tree_canvas.custom_minimum_size = Vector2(x_cursor,TREE_H)
	tree_canvas.size = Vector2(maxf(x_cursor,scroll.size.x),TREE_H)
	tree_canvas.viewport_w = scroll.size.x
	tree_canvas.branch_spans = spans
	tree_canvas.dividers = divs
	tree_canvas.root_stems = stems
	tree_canvas.connectors = edges
	tree_canvas.queue_redraw()

func open(id := "") -> void:
	unit_id = id
	_fit_viewport()
	show()
	refresh()

func _process(delta: float) -> void:
	if not visible: return
	_wait -= delta
	if _wait <= 0.0:
		_wait = 0.2
		refresh()

func _unhandled_key_input(event: InputEvent) -> void:
	if visible and event is InputEventKey and event.pressed and event.keycode == KEY_ESCAPE:
		hide()
		get_viewport().set_input_as_handled()

func refresh() -> void:
	var tab_title := branches.get_tab_title(branches.current_tab) if branches.tab_count > 0 else "All"
	if world == null:
		_layout_tree(null,tab_title)
		return
	var research = world.forces.research[world.player_side()]
	var unit: Dictionary = world.player_units().get(unit_id,{})
	heading.text = "Technology Tree" if unit_id == "" else "Infantry equipment / " + unit_id
	var facility: Array = world.forces.research_buildings(world.player_side()).filter(func(b): return b.kind == "research_facility" and float(b.build_remaining) <= 0.0 and b.hp > 0.0)
	status.text = "Combat score %d / %s" % [floori(research.combat_score),"Select a project. Progress is retained when switching." if research.active == "" else "Researching " + Research.NODES[research.active].name]
	if facility.is_empty(): status.text += "  —  Build a Research Facility to advance projects."
	elif int(facility[0].get("workers",20)) == 0: status.text += "  —  Facility has no workers. Research is paused."

	equipment_grid.visible = unit_id != ""
	tier_rail.combat_score = float(research.combat_score)
	tier_rail.position.y = -scroll.scroll_vertical
	tier_rail.queue_redraw()
	tree_canvas.combat_score = float(research.combat_score)
	_layout_tree(research,tab_title)

	for id: String in rows:
		var node: Dictionary = Research.NODES[id]
		var branch: String = node.get("branch","Infantry")
		var role_id := role_of(id)
		var done: bool = research.has(id)
		var is_active: bool = research.active == id
		var error: String = research.project_error(id)
		var prerequisite: String = "" if node.requires == "" else "\nPrerequisite: " + Research.NODES[node.requires].name
		var prog := float(research.progress.get(id,0.0))
		var cost := Research.cost(id)
		progress_labels[id].text = "RESEARCHED" if done else "%d / %d RP%s" % [floori(prog),ceili(cost)," / ACTIVE" if is_active else ""]
		meters[id].value = 100.0 if done else 100.0 * prog / cost
		meters[id].fill_color = Color("#78ba99") if done else (Color("#f2d16b") if is_active else Color("#6e9bc5"))
		rows[id].disabled = error != "" or facility.is_empty()
		var res_state := "active" if is_active else ("done" if done else ("locked" if rows[id].disabled else "ready"))
		for state_name: String in ["normal","hover","pressed","disabled"]:
			rows[id].add_theme_stylebox_override(state_name,_card_style(role_id,state_name,res_state))
		portraits[id].modulate = Color(1,1,1,0.8) if res_state == "locked" else Color.WHITE
		stripes[id].modulate = Color(1,1,1,0.68) if res_state == "locked" else Color.WHITE
		rows[id].tooltip_text = "%s\n[%s — %s Tier %d]\n%s%s%s" % [node.name,ROLES[role_id].label,branch,int(node.tier),node.effect,prerequisite,"\n" + error if error != "" else ""]

	if unit_id == "": return
	if unit.is_empty():
		status.text = "This infantry unit is no longer on the field."
		for button: Button in actions.values(): button.disabled = true
		return
	var items: Array = world.forces.equipment_items(unit)
	status.text += "\n%d soldiers / equipment %d of %d squad slots. One item per squad; one grenade per soldier. Removed items are discarded." % [world.forces.Combat.alive_members(unit),items.size(),2 if research.has("capacity") else 1]
	if unit.has("equipment_order"): status.text += "\nTraining %s / %ds remaining (stopped near a staffed depot)" % [Research.ITEMS[unit.equipment_order.item].name,ceili(unit.equipment_order.remaining)]
	for item: String in actions:
		var equipped: bool = item in items
		var error: String = world.forces.equipment_error(unit_id,item)
		actions[item].text = (("Detach " if item == "sniper" else "Remove ") + Research.ITEMS[item].name) if equipped else "%s / %dg%s" % [Research.ITEMS[item].name,world.forces.equipment_price(unit,item)," (one per soldier)" if item == "grenades" else " per squad"]
		if item == "sniper" and not equipped: actions[item].text += "\nRecruit & attach / 3 personnel / 30s"
		if unit.has(item + "_ammo"): actions[item].text += "\nAmmo %d" % int(unit[item + "_ammo"])
		actions[item].disabled = not equipped and error != ""
		actions[item].tooltip_text = error if not equipped else "Discard at a Barracks or Logistics Center. Training is retained."

extends PanelContainer

const Research = preload("res://campaign/research.gd")
const SteelTheme = preload("res://world/steel_theme.gd")
var world
var unit_id := ""
var heading := Label.new()
var status := Label.new()
var rows := {}
var actions := {}
var body := VBoxContainer.new()
var equipment_grid := GridContainer.new()
var branches := TabBar.new()
var _wait := 0.0
const Icons = preload("res://world/product_icons.gd")
var meters := {}

func _ready() -> void:
	name = "ResearchTree"
	theme = SteelTheme.build()
	set_anchors_and_offsets_preset(Control.PRESET_CENTER)
	custom_minimum_size = Vector2(920,minf(620,get_viewport_rect().size.y-64))
	size = custom_minimum_size
	position = (get_viewport_rect().size-custom_minimum_size)*0.5
	add_child(body)
	body.add_theme_constant_override("separation",12)
	var top := HBoxContainer.new()
	body.add_child(top)
	heading.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	heading.add_theme_font_size_override("font_size",20)
	top.add_child(heading)
	var close := Button.new()
	close.text = "Close"
	close.pressed.connect(hide)
	top.add_child(close)
	status.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	status.custom_minimum_size.x = 880
	body.add_child(status)
	branches.add_tab("Infantry")
	branches.add_tab("Vehicles")
	branches.add_tab("Drones")
	branches.add_tab("Aircraft")
	branches.add_tab("Artillery")
	branches.tab_changed.connect(func(_tab): refresh())
	body.add_child(branches)
	var scroll := ScrollContainer.new()
	scroll.custom_minimum_size = Vector2(0,minf(420,get_viewport_rect().size.y-240))
	scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
	body.add_child(scroll)
	var content := VBoxContainer.new()
	scroll.add_child(content)
	var columns := HBoxContainer.new()
	content.add_child(columns)
	for tier in range(1,5):
		var column := VBoxContainer.new()
		column.custom_minimum_size.x = 220
		columns.add_child(column)
		var label := Label.new()
		label.text = "TIER %d / %d combat score" % [tier,Research.gate(tier)]
		column.add_child(label)
		for id: String in Research.NODES:
			var node: Dictionary = Research.NODES[id]
			if node.tier != tier: continue
			var button := Button.new()
			button.custom_minimum_size = Vector2(220,100)
			var portrait := TextureRect.new()
			var art := {"machine_gun":"kit_machine_gun","shock":"kit_armour","specialist":"kit_javelin","mobile_radar":"mobile_radar","vehicle_airlift":"chinook","vehicle_scout":"bradley","artillery_range":"artillery_155","gps_munition":"artillery_105"}
			portrait.texture = Icons.icon(art.get(id,{"Infantry":"infantry","Vehicles":"abrams","Drones":"drone_small_isr","Aircraft":"little_bird","Artillery":"artillery_105"}.get(node.get("branch","Infantry"),"research_facility")))
			portrait.position = Vector2(6,8)
			portrait.size = Vector2(58,64)
			portrait.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
			portrait.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
			portrait.mouse_filter = Control.MOUSE_FILTER_IGNORE
			button.add_child(portrait)
			var meter := ProgressBar.new()
			meter.position = Vector2(6,88)
			meter.size = Vector2(208,5)
			meter.show_percentage = false
			meter.mouse_filter = Control.MOUSE_FILTER_IGNORE
			button.add_child(meter)
			meters[id] = meter
			for state in ["normal","hover","pressed","disabled"]:
				var surface := SteelTheme._box("button_"+state+".png",4,4)
				surface.content_margin_left = 68
				button.add_theme_stylebox_override(state,surface)
			button.add_theme_font_size_override("font_size",11)
			button.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
			button.pressed.connect(func(): world.notify(world.forces.select_research(world.player_side(),id)); refresh())
			column.add_child(button)
			rows[id] = button
	var pause := Button.new()
	pause.text = "Pause research (keep progress)"
	pause.pressed.connect(func(): world.forces.select_research(world.player_side(),""); refresh())
	body.add_child(pause)
	var equipment := equipment_grid
	equipment.name = "Equipment"
	equipment.columns = 3
	content.add_child(equipment)
	for item: String in Research.ITEMS:
		var button := Button.new()
		button.custom_minimum_size = Vector2(280,55)
		button.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		button.pressed.connect(func():
			var unit: Dictionary = world.player_units().get(unit_id,{})
			var error: String = world.forces.remove_equipment(unit_id,item) if item in world.forces.equipment_items(unit) else world.forces.purchase_equipment(unit_id,item)
			world.notify(error if error != "" else "Equipment order accepted")
			refresh())
		equipment.add_child(button)
		actions[item] = button
	var resupply := Button.new()
	resupply.text = "Resupply equipment / 1 Advanced Munitions"
	resupply.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	resupply.pressed.connect(func(): world.notify(world.forces.resupply_equipment(unit_id)); refresh())
	equipment.add_child(resupply)
	refresh()

func open(id := "") -> void:
	unit_id = id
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
	if world == null: return
	var research = world.forces.research[world.player_side()]
	var unit: Dictionary = world.player_units().get(unit_id,{})
	heading.text = "Research" if unit_id == "" else "Infantry equipment / "+unit_id
	var facility: Array = world.forces.research_buildings(world.player_side()).filter(func(b): return b.kind == "research_facility" and float(b.build_remaining) <= 0.0 and b.hp > 0.0)
	status.text = "Combat score %d / %s" % [floori(research.combat_score),"Select a project. Progress is retained when switching." if research.active == "" else "Researching "+Research.NODES[research.active].name]
	if facility.is_empty(): status.text += "\nBuild a Research Facility to advance projects."
	elif int(facility[0].get("workers",20)) == 0: status.text += "\nFacility has no workers. Research is paused."
	equipment_grid.visible = unit_id != ""
	equipment_grid.get_parent().move_child(equipment_grid,0 if unit_id != "" else 1)
	for id: String in rows:
		var node: Dictionary = Research.NODES[id]
		rows[id].visible = node.get("branch","Infantry") == branches.get_tab_title(branches.current_tab)
		var error: String = research.project_error(id)
		var required: String = "Starting "+node.get("branch","Infantry").to_lower() if node.requires == "" else Research.NODES[node.requires].name
		rows[id].text = "%s\n%s\n%s" % [node.name,"RESEARCHED" if research.has(id) else "%d / %d RP%s" % [floori(research.progress.get(id,0.0)),ceili(Research.cost(id))," / ACTIVE" if research.active == id else ""],"From: "+required]
		meters[id].value = 100.0 if research.has(id) else 100.0*float(research.progress.get(id,0.0))/Research.cost(id)
		rows[id].disabled = error != "" or facility.is_empty()
		rows[id].tooltip_text = node.effect+("\n"+error if error != "" else "")
		rows[id].modulate = Color("#f2d16b") if research.active == id else (Color("#78ba99") if research.has(id) else Color.WHITE)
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
		actions[item].text = (("Detach " if item == "sniper" else "Remove ")+Research.ITEMS[item].name) if equipped else "%s / %dg%s" % [Research.ITEMS[item].name,world.forces.equipment_price(unit,item)," (one per soldier)" if item == "grenades" else " per squad"]
		if item == "sniper" and not equipped: actions[item].text += "\nRecruit & attach / 3 personnel / 30s"
		if unit.has(item+"_ammo"): actions[item].text += "\nAmmo %d" % int(unit[item+"_ammo"])
		actions[item].disabled = not equipped and error != ""
		actions[item].tooltip_text = error if not equipped else "Discard at a Barracks or Logistics Center. Training is retained."

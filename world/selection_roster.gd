extends PanelContainer

# One card per selected simulation unit. This is a view of the selection, not
# a saved squad or a formation definition. Keep buttons stable across refreshes.
const Icons = preload("res://world/product_icons.gd")
const Data = preload("res://campaign/production_data.gd")
const SteelTheme = preload("res://world/steel_theme.gd")
const CARD_SIZE := Vector2(44,44)
var expand := Button.new()
var formation_name := Label.new()

var world
var commands: Control
var heading := Label.new()
var scroll := ScrollContainer.new()
var row := HBoxContainer.new()
var formation_buttons := {} # formation id -> Button (right-drag shape)
var trained_buttons: Array[Button] = [] # Player Trained slots
var speed_button: Button # Full Speed / Formation Speed
var formation_label: Label # "Formation", or the persistent no-Commander warning
var train_name := LineEdit.new()
var train_save := Button.new()
var save_toggle := Button.new()
var entries := {} # unit id -> {button, health, icon_key}
var _signature: Array = []

func _init(theatre, command_panel: Control) -> void:
	world = theatre
	commands = command_panel
	name = "SelectedUnits"
	theme = SteelTheme.build()
	add_theme_stylebox_override("panel",SteelTheme.inset(Color("#171e24f5"),Color("#56616a"),1))
	mouse_filter = Control.MOUSE_FILTER_STOP
	visible = false
	var column := VBoxContainer.new()
	column.add_theme_constant_override("separation",0)
	add_child(column)
	var header := HBoxContainer.new()
	column.add_child(header)
	heading.add_theme_font_size_override("font_size",13)
	heading.add_theme_color_override("font_color",Color("#f2d16b"))
	heading.size_flags_horizontal = Control.SIZE_SHRINK_CENTER
	var strip := HBoxContainer.new()
	strip.add_theme_constant_override("separation",1)
	strip.add_child(heading)
	expand.toggle_mode = true
	expand.focus_mode = Control.FOCUS_NONE
	expand.add_theme_font_size_override("font_size",11)
	var formation_picker := VBoxContainer.new()
	formation_picker.add_theme_constant_override("separation",0)
	strip.add_child(formation_picker)
	expand.icon = _formation_grid_icon()
	expand.icon_alignment = HORIZONTAL_ALIGNMENT_CENTER
	formation_picker.add_child(expand)
	formation_name.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	formation_name.add_theme_font_size_override("font_size",11)
	formation_picker.add_child(formation_name)
	heading.tooltip_text = "Click to select one · Shift-click to remove · Scroll for more"
	heading.mouse_filter = Control.MOUSE_FILTER_PASS
	var shapes := Label.new()
	formation_label = shapes
	shapes.text = "Formation"
	shapes.add_theme_font_size_override("font_size",11)
	shapes.modulate = Color("#aeb8b0")
	strip.add_child(shapes)
	for shape: String in world.Formations.ORDER:
		var pick := Button.new()
		pick.name = "Formation_"+shape
		pick.text = world.Formations.SHORT[shape]
		pick.toggle_mode = true
		pick.focus_mode = Control.FOCUS_NONE
		pick.add_theme_font_size_override("font_size",10)
		pick.pressed.connect(func(): world.set_formation(shape))
		header.add_child(pick)
		formation_buttons[shape] = pick
	var trained := HBoxContainer.new()
	trained.name = "TrainedFormations"
	column.add_child(trained)
	var trained_label := Label.new()
	trained_label.text = "Player Trained"
	trained_label.add_theme_font_size_override("font_size",11)
	trained_label.modulate = Color("#aeb8b0")
	trained.add_child(trained_label)
	speed_button = Button.new()
	speed_button.name = "FormationSpeed"
	speed_button.toggle_mode = true
	speed_button.add_theme_font_size_override("font_size",11)
	speed_button.pressed.connect(func():
		world.set_formation_speed(speed_button.button_pressed)
		speed_button.text = "Formation speed" if world.formation_speed else "Full speed")
	trained.add_child(speed_button)
	save_toggle.name = "SaveToggle"
	save_toggle.text = "Save"
	save_toggle.toggle_mode = true
	save_toggle.focus_mode = Control.FOCUS_NONE
	save_toggle.add_theme_font_size_override("font_size",10)
	save_toggle.tooltip_text = "Name and save the group's current layout"
	save_toggle.toggled.connect(func(on: bool):
		train_name.visible = on
		train_save.visible = on)
	trained.add_child(save_toggle)
	train_name.visible = false
	train_save.visible = false
	train_name.name = "TrainName"
	train_name.placeholder_text = "Name this layout"
	train_name.custom_minimum_size.x = 150
	train_name.max_length = 18
	train_name.add_theme_font_size_override("font_size",11)
	trained.add_child(train_name)
	train_save.name = "TrainSave"
	train_save.text = "Save layout"
	train_save.focus_mode = Control.FOCUS_NONE
	train_save.add_theme_font_size_override("font_size",10)
	train_save.tooltip_text = "Arrange the group at an upgraded Military Training Complex, then save its layout (up to three)"
	train_save.pressed.connect(func():
		var error: String = world.save_trained_formation(train_name.text)
		if error != "": world._notify(error)
		else: train_name.text = "")
	trained.add_child(train_save)
	for i in 3:
		var slot := Button.new()
		slot.name = "Trained_%d" % (i+1)
		slot.toggle_mode = true
		slot.focus_mode = Control.FOCUS_NONE
		slot.add_theme_font_size_override("font_size",10)
		slot.pressed.connect(func(): world.set_formation(world.Formations.TRAINED[i]))
		slot.gui_input.connect(func(event: InputEvent):
			if event is InputEventMouseButton and event.pressed and event.button_index == MOUSE_BUTTON_RIGHT: world.delete_trained_formation(i))
		trained.add_child(slot)
		trained_buttons.append(slot)
	header.hide()
	trained.hide()
	expand.toggled.connect(func(on):
		header.visible = on
		trained.visible = on
		_layout())
	column.add_child(strip)
	scroll.custom_minimum_size.y = 44
	scroll.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_AUTO
	scroll.vertical_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	scroll.mouse_filter = Control.MOUSE_FILTER_STOP
	strip.add_child(scroll)
	row.add_theme_constant_override("separation",0)
	scroll.add_child(row)

static func _formation_grid_icon() -> ImageTexture:
	var grid := Image.create_empty(24,18,false,Image.FORMAT_RGBA8)
	for y in 3:
		for x in 4:
			var dot := Vector2i(x*6+2,y*6+2)
			grid.fill_rect(Rect2i(dot+Vector2i(-1,0),Vector2i(3,1)),Color.WHITE)
			grid.fill_rect(Rect2i(dot+Vector2i(0,-1),Vector2i(1,3)),Color.WHITE)
	return ImageTexture.create_from_image(grid)

func _process(_delta: float) -> void:
	if visible: _layout()

func _layout() -> void:
	# Keep the roster above the current command panel as its mode/height changes.
	var view: Vector2 = world.get_viewport().get_visible_rect().size
	var limit: float = view.x-world.MINIMAP_RESERVE
	var width := minf(limit,get_combined_minimum_size().x+row.get_combined_minimum_size().x+1)
	size = Vector2(limit if expand.button_pressed else width,0)
	var bottom := commands.get_global_rect().position.y if commands.visible else view.y
	position = Vector2(0,bottom-size.y)

static func icon_key(unit: Dictionary) -> String:
	if unit.get("drone_role","") != "":
		if unit.drone_role == "jammer": return "drone_jammer_drone"
		var role: String = "attack" if unit.drone_role in ["attack","fpv"] else "isr"
		return "drone_"+str(unit.get("drone_size","small"))+"_"+role
	var product: String = unit.get("variant","")
	if product == "infantry":
		if unit.get("sa7",false): return "sa7_infantry"
		if unit.get("javelin",false): return "javelin_infantry"
		if unit.get("ew",false): return "jammer_infantry"
	if product != "": return product
	return {"rifle":"infantry","tank":"abrams","technical":"technical","artillery":"artillery_105"}.get(unit.get("kind",""),"infantry")

func sync() -> void:
	var ids: Array[String] = []
	for id: String in world.selected_units():
		if world.player_units().has(id):
			ids.append(id)
	visible = ids.size() > 1 and not world.spectator_mode
	if not visible:
		expand.button_pressed = false
		# Clear the signature so a recalled group starts at its first icon.
		_signature.clear()
		return
	var signature: Array = ids.map(func(id): return [id,icon_key(world.player_units()[id])])
	if signature != _signature:
		_signature = signature
		for child in row.get_children():
			row.remove_child(child)
			child.queue_free()
		entries.clear()
		for id in ids: _add_card(id)
		scroll.scroll_horizontal = 0
	# Level 2-3 shapes only form by role with a Commander riding in the group; say so while they would fall back to a Line.
	var has_commander: bool = ids.any(func(id): return world.player_units()[id].has("commander"))
	var warn := Color("#ff9b57")
	var chosen_needs: bool = (world.Formations.needs_commander(world.formation) or world.Formations.is_trained(world.formation)) and not has_commander
	formation_label.text = "No Commander · Line" if chosen_needs else "Formation"
	formation_label.visible = chosen_needs
	formation_name.text = world.formation_name(world.formation)
	expand.tooltip_text = "Formations and saved layouts"
	formation_label.modulate = warn if chosen_needs else Color("#aeb8b0")
	formation_label.tooltip_text = "This formation needs a Commander riding in the group (select a Commander and press Ctrl+G); until then the group forms a plain Line." if chosen_needs else ""
	for shape: String in formation_buttons:
		var locked: String = world.formation_requirement(shape)
		formation_buttons[shape].disabled = locked != ""
		formation_buttons[shape].set_pressed_no_signal(shape == world.formation)
		var wants: bool = world.Formations.needs_commander(shape) and not has_commander
		formation_buttons[shape].modulate = warn if wants and locked == "" else Color.WHITE
		formation_buttons[shape].tooltip_text = locked if locked != "" else "Right-drag forms the group as a %s%s" % [world.Formations.NAMES[shape],(" (no Commander in this group: forms a Line · Ctrl+G binds one)" if wants else " (Commander in the group)") if world.Formations.needs_commander(shape) else ""]
	speed_button.set_pressed_no_signal(world.formation_speed)
	speed_button.text = "Formation speed" if world.formation_speed else "Full speed"
	speed_button.tooltip_text = "Formation speed: every unit moves at the slowest unit's speed so the group arrives together.\nFull speed: each unit moves at its own speed."
	for i in trained_buttons.size():
		var has_layout: bool = i < world.trained_formations.size()
		trained_buttons[i].text = world.trained_formations[i].name if has_layout else "(empty)"
		trained_buttons[i].disabled = not has_layout or world.formation_requirement(world.Formations.TRAINED[i]) != ""
		trained_buttons[i].set_pressed_no_signal(has_layout and world.formation == world.Formations.TRAINED[i])
		trained_buttons[i].modulate = warn if has_layout and not has_commander and not trained_buttons[i].disabled else Color.WHITE
		trained_buttons[i].tooltip_text = "Right-drag forms the group in this layout (needs a Commander in the group) · right-click to delete" if has_layout else "Save a layout to fill this slot"
	heading.text = " ×%d" % ids.size()
	# No single unit stands out in a mixed group (user, 2026-11-26).
	var mixed: bool = world.production_view.mode() == "group"
	for id in ids:
		var lead_here: bool = id == world.selected_id and not mixed
		var style := SteelTheme.inset(Color("#20292b"),Color("#f2d16b") if lead_here else Color("#56616a"),1)
		if lead_here: style.set_border_width_all(2)
		entries[id].button.add_theme_stylebox_override("normal",style)
	for id in ids:
		var unit: Dictionary = world.player_units()[id]
		var entry: Dictionary = entries[id]
		var ratio := clampf(float(unit.hp)/maxf(0.001,float(unit.max_hp)),0.0,1.0)
		entry.health.value = ratio*100.0
		entry.health.modulate = Color("#ff8270") if ratio < 0.34 else Color("#69dfb0")
		var product: String = unit.get("variant","")
		var unit_name: String = Data.PRODUCTS.get(product,{}).get("name",icon_key(unit).replace("_"," ").capitalize())
		if unit.get("drone_role","") != "": unit_name = "%s %s drone" % [unit.get("drone_size","small").capitalize(),unit.drone_role.to_upper()]
		entry.button.tooltip_text = "%s · %s\nHealth %d / %d%s\nClick to select this unit · Shift-click to remove from selection" % [id,unit_name,ceili(unit.hp),ceili(unit.max_hp)," · lead" if id == world.selected_id else ""]
		if unit.has("commander"): entry.button.tooltip_text += "
Commander %s embedded · %d kills" % [unit.commander.id,int(unit.commander.kills)]
	_layout()

func _add_card(id: String) -> void:
	var unit: Dictionary = world.player_units()[id]
	var key := icon_key(unit)
	var button := Button.new()
	button.name = "Unit_"+id
	button.custom_minimum_size = CARD_SIZE
	button.focus_mode = Control.FOCUS_NONE
	button.text = id # Shown in the tooltip; the card is the icon and a health bar.
	button.clip_text = true
	button.add_theme_font_size_override("font_size",1)
	for state in ["font_color","font_hover_color","font_pressed_color","font_hover_pressed_color","font_focus_color"]:
		button.add_theme_color_override(state,Color.TRANSPARENT)
	button.icon = Icons.icon(key)
	button.expand_icon = true
	button.add_theme_constant_override("icon_max_width",40)
	button.icon_alignment = HORIZONTAL_ALIGNMENT_CENTER
	button.vertical_icon_alignment = VERTICAL_ALIGNMENT_CENTER
	var normal := SteelTheme.inset(Color("#20292b"),Color("#f2d16b") if id == world.selected_id else Color("#56616a"),5)
	if id == world.selected_id: normal.set_border_width_all(2)
	button.add_theme_stylebox_override("normal",normal)
	button.add_theme_stylebox_override("hover",SteelTheme.inset(Color("#303e49"),Color("#f2d16b"),5))
	button.add_theme_stylebox_override("pressed",SteelTheme.inset(Color("#3c382b"),Color("#f2d16b"),5))
	# Read the modifier from the actual mouse event, including synthetic input.
	var modifiers := {"shift":false}
	button.gui_input.connect(func(event: InputEvent):
		if event is InputEventMouseButton and event.button_index == MOUSE_BUTTON_LEFT and event.pressed:
			modifiers.shift = event.shift_pressed)
	button.pressed.connect(func():
		if modifiers.shift: world.toggle_unit(id)
		else:
			world.select_unit(id)
			world.production_view.selected = ""
			world._sync_units(0.0))
	row.add_child(button)
	var health := ProgressBar.new()
	health.mouse_filter = Control.MOUSE_FILTER_IGNORE
	health.show_percentage = false
	health.set_anchors_and_offsets_preset(Control.PRESET_TOP_WIDE)
	health.offset_left = 4
	health.offset_right = -4
	health.offset_top = 38
	health.offset_bottom = 41
	health.add_theme_stylebox_override("background",StyleBoxEmpty.new())
	var fill := StyleBoxFlat.new()
	fill.bg_color = Color.WHITE
	health.add_theme_stylebox_override("fill",fill)
	button.add_child(health)
	entries[id] = {"button":button,"health":health,"icon_key":key}

extends RefCounted

# Compact card presentation (planning/hud-redesign.md). Button text remains the complete control label
# ("name\nprice\nrequirement"); child labels draw it without changing its click handling. The
# requirement line shows as a badge and in the tooltip.
const INK := Color("#e5e8df")
const MUTED := Color("#aeb8b0")
const GOLD := Color("#f2d16b")
const WARN := Color("#ff9b57")
const CARD := Vector2(62,64) # Model portraits, captions and price.
const TILE := Vector2(54,52) # Order tiles: icon and caption only.
const TITLED := Vector2(64,74)
const Icons = preload("res://world/product_icons.gd")

static func surface(color: Color, border: Color) -> StyleBoxFlat:
	var box := StyleBoxFlat.new()
	box.bg_color = color
	box.set_border_width_all(1)
	box.border_color = border
	box.set_content_margin_all(2)
	return box

static func _label(parent: Node, font_size: int) -> Label:
	var label := Label.new()
	label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	label.add_theme_font_size_override("font_size",font_size)
	label.mouse_filter = Control.MOUSE_FILTER_IGNORE
	parent.add_child(label)
	return label

static func prepare(button: Button, card_size := CARD, tile := false) -> void:
	var titled := button.name.begins_with("Build_") or button.name.begins_with("Produce_") or button.name.begins_with("Work_")
	if titled: card_size = TITLED
	button.custom_minimum_size = card_size
	button.autowrap_mode = TextServer.AUTOWRAP_OFF
	button.clip_text = true
	button.add_theme_stylebox_override("normal",surface(Color("#171e24"),Color("#56616a")))
	button.add_theme_stylebox_override("hover",surface(Color("#303e49"),GOLD))
	button.add_theme_stylebox_override("pressed",surface(Color("#3c382b"),GOLD))
	button.add_theme_stylebox_override("disabled",surface(Color("#12181d"),Color("#303b44")))
	# The native label still describes the button; the layout below draws its content.
	for state in ["font_color","font_hover_color","font_pressed_color","font_disabled_color","font_outline_color",
		"icon_normal_color","icon_hover_color","icon_pressed_color","icon_disabled_color"]:
		button.add_theme_color_override(state,Color.TRANSPARENT)
	button.add_theme_font_size_override("font_size",1)
	button.add_theme_constant_override("icon_max_width",1)
	var column := VBoxContainer.new()
	column.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	column.offset_left = 2
	column.offset_right = -2
	column.offset_top = 1 if titled else 12
	column.offset_bottom = -2
	column.alignment = BoxContainer.ALIGNMENT_CENTER
	column.add_theme_constant_override("separation",0)
	column.mouse_filter = Control.MOUSE_FILTER_IGNORE
	button.add_child(column)
	var icon := TextureRect.new()
	icon.texture = Icons.cutout(button.icon)
	icon.custom_minimum_size = Vector2(0,21 if tile else (31 if titled else 34))
	icon.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	icon.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
	icon.mouse_filter = Control.MOUSE_FILTER_IGNORE
	icon.visible = button.icon != null
	column.add_child(icon)
	var name_label := _label(column,9)
	name_label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	name_label.max_lines_visible = 2
	name_label.clip_text = true
	name_label.custom_minimum_size.y = 27 if titled else (14 if tile else 0)
	name_label.visible = titled or tile or button.icon == null
	if titled: column.move_child(name_label,0)
	name_label.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	name_label.add_theme_constant_override("line_spacing",-2)
	var price := _label(column,9)
	price.clip_text = true
	price.visible = not tile
	var badge := Label.new() # Unavailable: the reason is in the tooltip.
	badge.text = "!"
	badge.add_theme_font_size_override("font_size",13)
	badge.add_theme_color_override("font_color",WARN)
	badge.mouse_filter = Control.MOUSE_FILTER_IGNORE
	badge.position = Vector2(card_size.x-9,27 if titled else 0)
	badge.size = Vector2(7,16)
	badge.visible = false
	button.add_child(badge)
	var key := Label.new()
	key.name = "CommandKey"
	key.add_theme_font_size_override("font_size",9)
	key.add_theme_color_override("font_color",GOLD)
	key.position = Vector2(2,28 if titled else 1)
	key.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	if titled: key.add_theme_font_size_override("font_size",8)
	key.mouse_filter = Control.MOUSE_FILTER_IGNORE
	button.add_child(key)
	button.set_meta("construction_content",[name_label,price,badge,icon])
	refresh(button,false)

static func refresh(button: Button, selected: bool) -> void:
	var content: Array = button.get_meta("construction_content")
	var lines := button.text.split("\n")
	content[0].text = button.get_meta("card_caption",lines[0])
	content[0].modulate = MUTED if button.disabled else INK
	content[1].text = lines[1] if lines.size() > 1 else ""
	content[1].modulate = MUTED if button.disabled else GOLD
	content[2].visible = button.disabled and not selected and content[1].visible # Order tiles only dim.
	content[3].modulate = Color(1,1,1,0.45) if button.disabled else Color.WHITE
	button.set_meta("card_selected",selected)
	if selected: button.modulate = Color.WHITE
	# The requirement joins the tooltip. Whoever owns the tooltip may rewrite it at any refresh.
	if button.tooltip_text != button.get_meta("card_tip_shown",""):
		button.set_meta("card_tip",button.tooltip_text)
	var tip: Array[String] = []
	var own: String = button.get_meta("card_tip","")
	if own == "": tip.append(button.text.replace("\n"," · "))
	else:
		if not own.begins_with(lines[0]): tip.append(lines[0])
		tip.append(own)
		if button.disabled and lines.size() > 2 and not own.contains(lines[2]): tip.append(lines[2])
	button.tooltip_text = "\n".join(tip)
	button.set_meta("card_tip_shown",button.tooltip_text)
	if not button.has_meta("construction_selected") or button.get_meta("construction_selected") != selected:
		button.add_theme_stylebox_override("normal",surface(Color("#3c382b") if selected else Color("#171e24"),GOLD if selected else Color("#56616a")))
		button.add_theme_stylebox_override("disabled",surface(Color("#3c382b") if selected else Color("#12181d"),GOLD if selected else Color("#303b44")))
		button.set_meta("construction_selected",selected)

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
	button.custom_minimum_size = card_size
	button.autowrap_mode = TextServer.AUTOWRAP_OFF
	button.clip_text = true
	button.add_theme_stylebox_override("normal",surface(Color("#252c2c"),Color("#626c68")))
	button.add_theme_stylebox_override("hover",surface(Color("#35413e"),GOLD))
	button.add_theme_stylebox_override("pressed",surface(Color("#423e2b"),GOLD))
	button.add_theme_stylebox_override("disabled",surface(Color("#222727"),Color("#424b47")))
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
	column.offset_top = 3
	column.offset_bottom = -2
	column.alignment = BoxContainer.ALIGNMENT_CENTER
	column.add_theme_constant_override("separation",0)
	column.mouse_filter = Control.MOUSE_FILTER_IGNORE
	button.add_child(column)
	var icon := TextureRect.new()
	icon.texture = button.icon
	icon.custom_minimum_size = Vector2(0,32 if button.name == "Produce_cargo_truck" else 24)
	icon.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	icon.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
	icon.mouse_filter = Control.MOUSE_FILTER_IGNORE
	icon.visible = button.icon != null
	column.add_child(icon)
	var name_label := _label(column,9)
	name_label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	name_label.max_lines_visible = 2
	name_label.clip_text = true
	name_label.custom_minimum_size.y = 14 if tile else 22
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
	badge.position = Vector2(card_size.x-9,0)
	badge.size = Vector2(7,16)
	badge.visible = false
	button.add_child(badge)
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
	elif button.disabled and lines.size() > 2 and not own.contains(lines[2]): tip.append(lines[2])
	if own != "": tip.append(own)
	button.tooltip_text = "\n".join(tip)
	button.set_meta("card_tip_shown",button.tooltip_text)
	if not button.has_meta("construction_selected") or button.get_meta("construction_selected") != selected:
		button.add_theme_stylebox_override("normal",surface(Color("#423e2b") if selected else Color("#252c2c"),GOLD if selected else Color("#626c68")))
		button.add_theme_stylebox_override("disabled",surface(Color("#423e2b") if selected else Color("#222727"),GOLD if selected else Color("#424b47")))
		button.set_meta("construction_selected",selected)

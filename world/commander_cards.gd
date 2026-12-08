extends Control

# Spectator commander squares (user, 2026-12-07): Blue top left, Red top right. In model duels each flashes the
# model's own "annotation" sentence when a reply is applied, for presentation video.
const ProductIcons = preload("res://world/product_icons.gd")
const SIDE := 130.0
const FLASH := Color("#ffe27a")

var cards := {} # side -> {"panel", "title", "text", "seen"}

func _init(colours: Dictionary) -> void:
	name = "CommanderCards"
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	for side: String in ["blue","red"]:
		var panel := Panel.new()
		panel.name = side.capitalize()
		panel.mouse_filter = Control.MOUSE_FILTER_IGNORE
		var style := StyleBoxFlat.new()
		style.bg_color = Color("#1b2121ee")
		style.set_border_width_all(2)
		style.border_color = colours[side]
		panel.add_theme_stylebox_override("panel",style)
		var left: bool = side == "blue"
		panel.anchor_left = 0.0 if left else 1.0
		panel.anchor_right = panel.anchor_left
		panel.offset_left = 8.0 if left else -SIDE-8.0
		panel.offset_right = panel.offset_left+SIDE
		panel.offset_top = 124.0
		panel.offset_bottom = 124.0+SIDE
		add_child(panel)
		var portrait := TextureRect.new()
		portrait.texture = ProductIcons.icon("commander")
		portrait.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
		portrait.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
		portrait.texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST
		portrait.position = Vector2(4,4)
		portrait.size = Vector2(24,24)
		panel.add_child(portrait)
		var title := Label.new()
		title.position = Vector2(32,3)
		title.size = Vector2(SIDE-36,30)
		title.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		title.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
		title.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
		title.clip_text = true
		title.add_theme_font_size_override("font_size",9)
		title.add_theme_color_override("font_color",colours[side])
		panel.add_child(title)
		var text := Label.new()
		text.position = Vector2(5,35)
		text.size = Vector2(SIDE-10,SIDE-39)
		text.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		text.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
		text.clip_text = true
		text.add_theme_font_size_override("font_size",10)
		panel.add_child(text)
		cards[side] = {"panel":panel,"title":title,"text":text,"seen":-1}

# decision < 0 means a scripted commander: name only. A failed request keeps the last real decision on screen.
func show_side(side: String, title: String, decision: int, annotation: String, failed: bool) -> void:
	var card: Dictionary = cards[side]
	card.title.text = title
	if decision < 0:
		card.text.text = "Scripted commander"
		card.seen = -1
		return
	if decision == 0:
		card.text.text = "Waiting for the first decision…"
		card.seen = 0
		return
	if decision == card.seen or failed: return
	card.seen = decision
	card.text.text = "Decision: "+(annotation if annotation != "" else "(no explanation given)")
	var tween := create_tween().set_loops(3)
	tween.tween_property(card.text,"modulate",FLASH,0.0)
	tween.parallel().tween_property(card.panel,"self_modulate",Color(2.2,2.2,2.2),0.0)
	tween.tween_interval(0.25)
	tween.tween_property(card.text,"modulate",Color.WHITE,0.0)
	tween.parallel().tween_property(card.panel,"self_modulate",Color.WHITE,0.0)
	tween.tween_interval(0.25)

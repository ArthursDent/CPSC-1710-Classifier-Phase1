extends Control

# Spectator cards: Blue top left, Red top right. Model duels show blinded window agreement and live predictions.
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
		var prediction := Panel.new()
		prediction.mouse_filter = Control.MOUSE_FILTER_IGNORE
		prediction.position = Vector2(0,SIDE+6)
		prediction.size = Vector2(SIDE,104)
		var prediction_style := style.duplicate() as StyleBoxFlat
		prediction.add_theme_stylebox_override("panel",prediction_style)
		prediction.visible = false
		panel.add_child(prediction)
		var predicted := Label.new()
		predicted.position = Vector2(5,5)
		predicted.size = Vector2(SIDE-10,94)
		predicted.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		predicted.add_theme_font_size_override("font_size",11)
		prediction.add_child(predicted)
		cards[side] = {"panel":panel,"title":title,"text":text,"seen":-1,"prediction":prediction,"predicted":predicted,
			"scored":0,"flash":null,"prediction_style":prediction_style,"border":colours[side],"prediction_seen":-1}

func show_classifier(side: String, state: Dictionary, error: String) -> void:
	var card: Dictionary = cards[side]
	card.title.text = side.to_upper()+" CLASSIFIER"
	card.text.tooltip_text = "The percentage is an uncalibrated model score. The same network classifies both windows; both can make the same mistake. Agreement does not establish certainty."
	var identified: bool = state.identity != ""
	if identified:
		var model: String = str(state.identity).get_slice("/",1)
		card.text.text = "Predicted identity:\n%s\n2 windows agree · %.0f%%\nBoth may be wrong." % [model,float(state.confidence)*100.0]
	elif state.windows.size() == 2:
		card.text.text = "Waiting for identification\nWindows disagree\nPrediction paused\nBoth may be wrong."
	else:
		card.text.text = "Waiting for identification\n%d / 24 decisions\nTwo 12-decision windows" % state.history.size()
	if error != "": card.text.text += "\n"+error
	card.prediction.visible = identified
	card.predicted.text = "DECISION PREDICTION\n"+(str(state.error) if state.error != "" else str(state.message))
	if state.predicted == state.active and state.predicted >= 0: state.displayed = true
	if state.predicted >= 0 and card.prediction_seen != state.predicted:
		card.prediction_seen = state.predicted
		if card.flash != null: card.flash.kill()
		card.prediction_style.bg_color = Color("#1b2121ee")
		card.prediction_style.border_color = card.border
	if card.scored != state.scored:
		card.scored = state.scored
		if card.flash != null: card.flash.kill()
		card.prediction_style.bg_color = Color("#1b2121ee")
		card.prediction_style.border_color = card.border
		if state.correct:
			card.flash = create_tween().set_loops(3)
			card.flash.tween_property(card.prediction_style,"bg_color",Color("#296e38"),0.0)
			card.flash.parallel().tween_property(card.prediction_style,"border_color",Color("#48ff74"),0.0)
			card.flash.tween_interval(0.2)
			card.flash.tween_property(card.prediction_style,"bg_color",Color("#1b2121ee"),0.0)
			card.flash.parallel().tween_property(card.prediction_style,"border_color",card.border,0.0)
			card.flash.tween_interval(0.2)

# decision < 0 means a scripted commander: name only. A failed request keeps the last real decision on screen.
func show_side(side: String, title: String, decision: int, annotation: String, failed: bool) -> void:
	var card: Dictionary = cards[side]
	card.prediction.visible = false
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

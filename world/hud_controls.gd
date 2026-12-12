extends RefCounted

# Presentation for existing utility controls. Positions and callbacks stay owned
# by the world, including its development tools and spectator controls.
const SteelTheme = preload("res://world/steel_theme.gd")
const INK := Color("#e5e8df")
const MUTED := Color("#aeb8b0")
const GOLD := Color("#f2d16b")

static func _backing(world, node_name: String, at: Vector2, dimensions: Vector2) -> Panel:
	var panel := Panel.new()
	panel.name = node_name
	panel.position = at
	panel.size = dimensions
	panel.mouse_filter = Control.MOUSE_FILTER_IGNORE
	panel.add_theme_stylebox_override("panel",SteelTheme.inset(Color("#252c2cf5"),Color("#626c68"),4))
	world.hud.add_child(panel)
	world.hud.move_child(panel,0)
	return panel

static func _button(button: Button, dimensions: Vector2, warning := false) -> void:
	var accent := Color("#ff8270") if warning else GOLD
	button.add_theme_font_size_override("font_size",13)
	button.add_theme_color_override("font_color",INK)
	button.add_theme_color_override("font_hover_color",Color.WHITE)
	button.add_theme_color_override("font_pressed_color",GOLD)
	button.add_theme_color_override("font_disabled_color",Color("#7d827f"))
	button.add_theme_stylebox_override("normal",SteelTheme.inset(Color("#252c2c"),Color("#626c68"),6))
	button.add_theme_stylebox_override("hover",SteelTheme.inset(Color("#35413e"),accent,6))
	button.add_theme_stylebox_override("pressed",SteelTheme.inset(Color("#423e2b"),accent,6))
	button.add_theme_stylebox_override("disabled",SteelTheme.inset(Color("#222727"),Color("#424b47"),6))
	var focus := SteelTheme.inset(Color.TRANSPARENT,GOLD,0)
	focus.set_border_width_all(2)
	button.add_theme_stylebox_override("focus",focus)
	# Refit after entering the tree, when the inherited font metrics are known.
	button.size = dimensions

static func install(world, armored_button: Button) -> void:
	_backing(world,"SaveLoadToolbar",Vector2(4,44),Vector2(186,36))
	_backing(world,"CommanderToolbar",Vector2(4,82),Vector2(570,38))
	_backing(world,"CommanderReadout",Vector2(4,120),Vector2(1176,26)).visible = false
	_button(world.fit_button,Vector2(130,34))
	_button(world.raid_button,Vector2(110,34),true)
	_button(armored_button,Vector2(110,34),true)
	_button(world.fog_button,Vector2(100,34))
	_button(world.save_button,Vector2(86,30))
	_button(world.load_button,Vector2(86,30))
	_button(world.hud.get_node("NewMap"),Vector2(110,30))
	_button(world.smoke_button,Vector2(110,30))
	_button(world.commander_focus,Vector2(102,30))
	_button(world.commander_style,Vector2(110,30))
	_button(world.commander_button,Vector2(120,30))
	_button(world.duel_button,Vector2(104,30))
	_button(world.duel_pause,Vector2(90,30))
	_button(world.duel_rate,Vector2(90,30))
	for picker: OptionButton in [world.commander_focus,world.commander_style,world.duel_rate]:
		var popup := picker.get_popup()
		popup.add_theme_font_size_override("font_size",13)
		popup.add_theme_color_override("font_color",INK)
		popup.add_theme_stylebox_override("panel",SteelTheme.inset(Color("#252c2c"),Color("#626c68")))
		popup.add_theme_stylebox_override("hover",SteelTheme.inset(Color("#35413e"),GOLD,4))
	world.fit_button.tooltip_text = "Fit the entire theatre in the camera view."
	world.raid_button.tooltip_text = "Development test: launch an infantry raid."
	armored_button.tooltip_text = "Development test: launch an armored raid outside a commander match."
	world.fog_button.tooltip_text = "Toggle the world fog overlay. Commander observations keep their own sight rules."
	world.save_button.tooltip_text = "Save this development game · F5"
	world.load_button.tooltip_text = "Load the development save · F9"
	world.smoke_button.tooltip_text = "Choose a point for the selected artillery's smoke round."
	world.commander_focus.tooltip_text = "Development focus for the scripted enemy commander."
	world.commander_style.tooltip_text = "Personality for the scripted enemy commander."
	world.commander_button.tooltip_text = "Start or restart a commander test using these settings."
	world.duel_button.tooltip_text = "Start a spectator duel using the configured local commander helpers."
	world.duel_pause.tooltip_text = "Pause or resume the spectator match · Space"
	world.duel_rate.tooltip_text = "Spectator match speed."
	world.commander_label.add_theme_font_size_override("font_size",12)
	world.commander_label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	world.commander_label.size = Vector2(1168,0)

static func refresh(world) -> void:
	# A spectator watches: player and development controls go, except an enabled restart (Original-map duels).
	var watching: bool = world.spectator_mode
	for control: Control in [world.save_button,world.load_button,world.hud.get_node("SaveLoadToolbar"),world.commander_focus,
			world.commander_style,world.duel_button,world.raid_button,world.hud.get_node("ArmoredRaid"),world.fog_button,
			world.hud.get_node("StockPanel")]:
		if control.visible == watching: control.visible = not watching
	world.commander_button.visible = not watching or not world.commander_button.disabled
	if OS.has_feature("commercial"):
		for control: Control in [world.commander_focus,world.commander_style,world.commander_button,
				world.duel_button,world.raid_button,world.hud.get_node("ArmoredRaid")]:
			control.visible = false
	# The visible toolbar controls sit left to right, and the backing fits them.
	var x := 8.0
	for control: Control in [world.commander_focus,world.commander_style,world.commander_button,world.duel_button,world.duel_pause,world.duel_rate]:
		if not control.visible: continue
		control.position.x = x
		x += control.size.x+8.0
	world.hud.get_node("CommanderToolbar").size.x = x-4.0
	var readout: Panel = world.hud.get_node("CommanderReadout")
	readout.visible = world.commander_label.text != ""
	if readout.visible:
		readout.size.y = maxf(26,world.commander_label.get_minimum_size().y+8)

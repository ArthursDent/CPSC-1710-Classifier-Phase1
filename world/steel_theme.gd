extends RefCounted

# Steel HUD skin: 9-slice textures made from ambientCG CC0 metal by tools/make_steel_ui.gd.
# Set the result as `theme` on a HUD container; children inherit it.
const DIR := "res://assets/ui/steel/"
const TEXT := Color("#d9ddd8")
const TEXT_HOVER := Color("#ffffff")
const TEXT_DISABLED := Color("#7d827f")

static func inset(fill: Color, border: Color, padding := 8) -> StyleBoxFlat:
	var box := StyleBoxFlat.new()
	box.bg_color = fill
	box.border_color = border
	box.set_border_width_all(1)
	box.set_content_margin_all(padding)
	return box

static func _box(file: String, edge: int, content: int) -> StyleBoxFlat:
	var fill := Color("#171e24")
	var border := Color("#56616a")
	if file.contains("hover"):
		fill = Color("#303e49")
		border = Color("#d8b46a")
	elif file.contains("pressed"):
		fill = Color("#3c382b")
		border = Color("#e7bd65")
	elif file.contains("disabled"):
		fill = Color("#12181d")
		border = Color("#303b44")
	var box := inset(fill,border,content)
	box.border_width_top = 2
	box.shadow_color = Color(0,0,0,0.45)
	box.shadow_size = 3 if file == "panel.png" else 0
	return box

static func build() -> Theme:
	var theme := Theme.new()
	theme.set_stylebox("panel","PanelContainer",_box("panel.png",12,14))
	theme.set_stylebox("panel","Panel",_box("panel.png",12,14))
	theme.set_stylebox("normal","Button",_box("button_normal.png",6,4))
	theme.set_stylebox("hover","Button",_box("button_hover.png",6,4))
	theme.set_stylebox("pressed","Button",_box("button_pressed.png",6,4))
	theme.set_stylebox("disabled","Button",_box("button_disabled.png",6,4))
	theme.set_stylebox("focus","Button",StyleBoxEmpty.new())
	theme.set_color("font_color","Button",TEXT)
	theme.set_color("font_hover_color","Button",TEXT_HOVER)
	theme.set_color("font_pressed_color","Button",TEXT_HOVER)
	theme.set_color("font_disabled_color","Button",TEXT_DISABLED)
	theme.set_color("icon_disabled_color","Button",Color(1,1,1,0.45))
	theme.set_color("font_color","Label",TEXT)
	return theme

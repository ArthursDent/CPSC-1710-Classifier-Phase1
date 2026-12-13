extends RefCounted

const Training = preload("res://campaign/training.gd")
const Data = preload("res://campaign/production_data.gd")
const SteelTheme = preload("res://world/steel_theme.gd")
var view
var box := VBoxContainer.new()
var frame := PanelContainer.new()
var summary := Label.new()
var upgrade := Button.new()
var duration := SpinBox.new()
var action := Button.new()
var context := ""

func _init(owner_view) -> void:
	view = owner_view
	box.name = "TrainingControls"
	frame.name = "TrainingFrame"
	frame.custom_minimum_size.x = 124
	frame.add_theme_stylebox_override("panel",SteelTheme.inset(Color("#252c2c"),Color("#626c68"),5))
	box.custom_minimum_size.x = 112
	box.add_theme_constant_override("separation",2)
	var heading := Label.new()
	heading.text = "Training"
	heading.add_theme_font_size_override("font_size",11)
	heading.add_theme_color_override("font_color",Color("#f2d16b"))
	box.add_child(heading)
	summary.add_theme_font_size_override("font_size",10)
	summary.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	summary.custom_minimum_size.x = 112
	summary.mouse_filter = Control.MOUSE_FILTER_PASS
	box.add_child(summary)
	upgrade.add_theme_font_size_override("font_size",10)
	upgrade.focus_mode = Control.FOCUS_NONE
	upgrade.pressed.connect(_upgrade)
	box.add_child(upgrade)
	duration.min_value = 1.0
	duration.max_value = 3.0
	duration.step = 0.1
	duration.suffix = "x duration"
	duration.get_line_edit().add_theme_font_size_override("font_size",10)
	duration.get_line_edit().add_theme_constant_override("minimum_character_width",4)
	duration.value_changed.connect(_duration_changed)
	box.add_child(duration)
	action.add_theme_font_size_override("font_size",10)
	action.focus_mode = Control.FOCUS_NONE
	action.custom_minimum_size.y = 22
	action.pressed.connect(_retrain)
	box.add_child(action)
	frame.add_child(box)
	view.panel_box.add_child(frame)
	box.visible = false
	frame.visible = false

func _upgrade() -> void:
	var p = view.production
	var f = view.world.forces
	var e = view.world.economy
	var error := Training.upgrade_error(p,view.selected,e.gold,f.player_kills)
	if error == "" and Training.upgrade(p,view.selected,e,f.player_kills):
		view.world.notify("Barracks upgrade queued")
	else:
		view.world.notify(error)
	view.refresh()

func _duration_changed(value: float) -> void:
	if context.begins_with("building:"):
		view.production.set_training_factor(view.selected,value)
	view.refresh()

func _retrain() -> void:
	var unit: Dictionary = view._lead()
	if unit.is_empty():
		return
	var error := Training.start_field(unit.id,view.world.forces,view.production,duration.value,view.world.economy)
	view.world.notify("Squad retraining started" if error == "" else error)
	view.refresh()

func refresh() -> void:
	var p = view.production
	var f = view.world.forces
	var e = view.world.economy
	var building: Dictionary = p.buildings.get(view.selected,{})
	var unit: Dictionary = view._lead()
	var is_building: bool = building.get("kind","") == "barracks" and p.operational(view.selected)
	var is_unit: bool = view.selected == "" and unit.get("variant","") in Training.PRODUCTS
	if is_unit: is_unit = Training._nearest(p,unit.position,1.0) != ""
	box.visible = (is_building or is_unit) and view.mode() != "group"
	frame.visible = box.visible
	if not box.visible:
		context = ""
		return
	upgrade.visible = is_building
	action.visible = is_unit
	var next_context: String = "building:"+view.selected if is_building else "unit:"+str(unit.id)
	if is_building:
		var level := int(building.get("training_level",1))
		duration.max_value = Training.maximum_factor(building)
		duration.set_value_no_signal(float(building.get("training_factor",1.0)))
		summary.text = "Level %d · %d kills · +%d%%" % [level,f.player_kills,roundi(Training.bonus(duration.value)*100)]
		var remaining: float = p.upgrade_remaining(building,"training_level")
		var error := Training.upgrade_error(p,view.selected,e.gold,f.player_kills)
		upgrade.disabled = error != ""
		upgrade.text = "Level 3 (maximum)" if level == 3 else "Level %d · %dg · %ds" % [level+1,Training.upgrade_cost(level),Training.upgrade_seconds(level)]
		if remaining > 0.0:
			upgrade.text = "Upgrade queued · %ds" % ceili(remaining)
		upgrade.tooltip_text = error if error != "" else "Requires %d global enemy kills." % Training.upgrade_kills(level)
	else:
		duration.max_value = 3.0
		if context != next_context:
			duration.set_value_no_signal(2.0 if float(unit.get("training",0.0)) < Training.bonus(2.0)-Training.EPSILON else 3.0)
		var remaining := float(unit.get("training_remaining",0.0))
		var id: String = unit.get("training_barracks_id","")
		var active: bool = Training._operational(p,id) and unit.get("destination") == null and unit.position.distance_to(p.buildings[id].position) <= Training.setting("training_radius",100)
		summary.text = "Now +%d%%" % roundi(float(unit.get("training",0.0))*100)
		var error := Training.field_error(unit.id,f,p,duration.value,e.gold)
		action.disabled = error != ""
		action.text = "Retrain · %dg" % Training.field_cost(duration.value)
		if remaining > 0.0:
			action.text = "%ds · %s" % [ceili(remaining),"training" if active else "paused"]
		else:
			var old_factor := 1.0+float(unit.get("training",0.0))/maxf(Training.EPSILON,Training.setting("training_bonus_per_extra",0.1))
			action.text += " · %ds" % ceili(maxf(0,duration.value-old_factor)*float(Data.PRODUCTS[unit.variant].seconds))
		action.tooltip_text = error if error != "" else "Stop within %d map units of a suitable Barracks. Only additional training time is needed." % Training.setting("training_radius",100)
		duration.editable = remaining <= 0.0
	if is_building:
		duration.editable = true
	duration.tooltip_text = "Choose duration; each extra 1x grants +%d%% accuracy, damage and range. Existing orders keep their profile." % roundi(Training.setting("training_bonus_per_extra",0.1)*100)
	summary.tooltip_text = "Training bonus to accuracy, damage and range."
	context = next_context

extends Node

# Presentation and controls for production buildings in the world: the command
# bar along the bottom of the screen, ghost placement on the terrain,
# construction sites, and production bays. The bar shows building cards while a
# Bulldozer is selected, and recruitment cards plus the unit queue while a
# building is selected. All rules live in campaign/production.gd; this script
# only draws state and forwards clicks.
const Hauling = preload("res://campaign/hauling.gd")
const DroneTech = preload("res://campaign/drone_tech.gd")
const SteelTheme = preload("res://world/steel_theme.gd")
const ConstructionCard = preload("res://world/construction_card.gd")
const Data = preload("res://campaign/production_data.gd")
const Production = preload("res://campaign/production.gd")
const TrainingControls = preload("res://world/training_controls.gd")
var training_controls
const Economy = preload("res://campaign/economy.gd")
const Diplomacy = preload("res://campaign/diplomacy.gd")
const World = preload("res://shared/world.gd")
const BuildingDetails = preload("res://world/building_details.gd")
const FactoryVisual = preload("res://world/factory_visual.gd")
const Icons = preload("res://world/product_icons.gd")
const Field = preload("res://campaign/battlefield.gd")
const Rail = preload("res://campaign/rail.gd")
const CELL_METRES := Field.CELL_SIZE*World.METRES_PER_UNIT # One engineer work fills one field cell.
# Bulldozer build menu tabs (user, 2026-11-18): pick a category, then its buildings.
const BUILD_CATEGORIES := {
	"military":["research_facility","barracks","vehicle_factory","helo_factory","air_factory","airstrip","artillery_factory","uav_factory","training_complex","construction_center"],
	"economy":["gold_mine","iron_mine","steel_mill","rare_earth_mine","chip_factory","oil_well","refinery","basic_munitions_facility","munitions_foundry","logistics_center","embassy","road","pipeline","rail_station","rail_track"],
	"defense":["antiair_battery","ammo_cache","wall","trench","bunker","minefield"],
}
const CATEGORY_NAMES := {"military":"Military","economy":"Economy","defense":"Defense"}
const TURNABLE := ["rail_station","airstrip"] # R turns these a quarter while placing.
const BUILD_ORDER := ["research_facility","barracks","vehicle_factory","helo_factory","air_factory","airstrip","antiair_battery","ammo_cache","artillery_factory","uav_factory","training_complex","gold_mine","iron_mine","steel_mill","rare_earth_mine","chip_factory","oil_well","refinery","basic_munitions_facility","munitions_foundry","logistics_center","embassy","construction_center","rail_station"]
const SELECT := Color("#f2d16b")
const SLOT := Vector2(40,34) # One queue slot.
const INFO_WIDTH := 150.0

var world # The world scene: camera, ground(), picking, economy and notices.
var selection_roster
var corner := HBoxContainer.new()
var haul_badge := Label.new()
var production := Production.new()
var nodes := {} # building id -> {"root","body","label","ring"}
var selected := ""
var selected_rail := ""
var selected_train := ""
var placing := ""
var pipe_anchor: Variant = null
var pipe_preview: Array[Vector2i] = []
var rail_anchor: Variant = null
var rail_hover_snap := {}
var rail_plan := {}
var _rail_hover_rev := -1
var wall_anchor: Variant = null
var work_facing := Vector2i.RIGHT # R turns a wall or trench between east-west and north-south.
var wall_preview: Array[Vector2i] = []
var _wall_shape: Array = []
var _pipe_target := Vector2i(-99999,-99999)
# The building "picked up" by the Bulldozer while placing: a greyed-out copy of
# the building that follows the cursor, over a footprint that is green on valid
# ground and red where it cannot go.
var ghost := Node3D.new()
var ghost_body := MeshInstance3D.new()
var ghost_footprint := MeshInstance3D.new()
var ghost_label := Label3D.new()
const GHOST_GREY := Color(0.66,0.67,0.64,0.55)
const GHOST_OK := Color(0.3,0.9,0.4,0.5)
const GHOST_BAD := Color(0.95,0.3,0.25,0.5)
var panel := PanelContainer.new() # The command bar.
var panel_box := HBoxContainer.new()
var info := VBoxContainer.new()
var portrait := TextureRect.new()
var portrait_count := Label.new()
var condition := ProgressBar.new()
var title := Label.new()
var detail := Label.new()
var build_category := "military" # Selected Bulldozer build tab; kept across rebuilds.
var category_tabs := {} # category -> tab Button (Bulldozer selected)
var cards := HBoxContainer.new()
var product_buttons := {} # product -> Button (building selected)
var uav_stock_cards := {} # stock key (uas_small_isr ...) -> Button showing that stock (UAV Factory selected)
var uav_allocation_controls := {} # stock key -> minus/rate/plus/progress controls.
var uav_capacity_labels := {} # role -> Label showing its independent capacity use.
var ammo_slider_controls := {} # good -> {slider, share, rate, minus, plus} (Basic Munitions Facility)
var _updating_ammo_sliders := false
var ammo_actions_box: VBoxContainer
var drone_buttons := {} # launch role or "return" -> Button (Drone Infantry or a drone selected)
var build_buttons := {} # building kind -> Button (Bulldozer selected)
var advisor_button: Button # Embassy advisor training (not a supplier column)
var diplomacy_controls := {} # supplier -> {quantity, button}
# Any Embassy places orders for either paired site (user, 2026-11-25): agreements are team-wide, while orders,
# trucks, stock and gold belong to the chosen site. Defaults to the Embassy's own site on each selection.
var trade_site := ""
var trade_embassy := ""
var trade_site_button: Button
var work_buttons := {} # work kind -> Button (engineer selected)
var work_nodes := {} # field cell -> {"root","kind","site","label"}: finished works and sites
var ghost_work: Node3D = null # Grey work model carried while placing a work
var queue_box: VBoxContainer
var queue_title: Label
var queue_status: Label
var queue_names: Array[Label] = []
var queue_slots: Array[Button] = [] # Click a slot to cancel that order.
var queue_labels: Array[Label] = []
var queue_bars: Array[ProgressBar] = []
var hint := Label.new()
var repair_button := Button.new() # Shown while a damaged operational building is selected.
var upgrade_button := Button.new()
var subsidize_button := Button.new() # Construction Center: Subsidize Birthrate (200g, 2x growth for 3 min).
var find_trucks_button := Button.new() # Logistics Center: select its Cargo Trucks and look at them.
var haul_button := Button.new() # Factories, producers, the Embassy and stations: Cargo Truck priority.
var ferry_buttons := {} # good -> Button on the selected Rail Station.
var decommission_button := Button.new() # Operational non-Center buildings: return staffed workers to Working-Age.
var demobilize_button := Button.new() # Surviving unit: disband anywhere to return HP-scaled Personnel to Working-Age.
var equip_box := VBoxContainer.new() # Stacked kit buttons: three do not fit side by side.
var sa7_button := Button.new()
var javelin_button := Button.new()
var jammer_button := Button.new() # Fits the Jammer, then switches it on and off.
var land_button := Button.new() # Helicopters: set down here (needed to load or unload troops).
var return_button := Button.new() # Aircraft: fly to the factory, land, repair and rearm.
var cargo_box := HBoxContainer.new() # One card per carried company.
var cargo_signature := ""
var leave_button := Button.new() # Any unit carrying a Commander: let him step out.
var unload_button := Button.new() # Armored Personnel Carrier: drop all passengers.
var cargo_priority: Array[String] = ["steel","semiconductor_chips","advanced_munitions","ammo_bullets","ammo_rockets","ammo_shells","fuel","gold"]
var cargo_manifest_qty := {"gold":0,"fuel":0,"steel":0,"semiconductor_chips":0,"advanced_munitions":0}
var cargo_source_id := ""
var cargo_dest_id := ""
var cargo_controls := {}
var cargo_return: Variant = null # Shuttle load on the way back; null carries nothing.
var cargo_waypoints := PackedVector2Array()
var cargo_loading := "available"
var cargo_timeout := 15.0
var train_priority: Array[String] = ["steel","semiconductor_chips","advanced_munitions","fuel","gold"]
var train_manifest_qty := {"gold":0,"fuel":0,"steel":0,"semiconductor_chips":0,"advanced_munitions":0}
var train_source_id := ""
var train_dest_id := ""
var train_controls := {}
var train_return: Variant = null
var _shape := ""
var research_panel = null

func open_research(unit_id := "") -> void:
	if research_panel == null:
		research_panel = preload("res://world/research_view.gd").new()
		research_panel.world = world
		world.hud.add_child(research_panel)
	research_panel.open(unit_id)
const BAY_GAP := Production.BAY_GAP_M # Metres between a building front and its production bay.
const RALLY_COLOR := Color("#f2d16b")

func _ready() -> void:
	# Bottom left, just above the status footer: as wide and tall as its contents, growing right and up.
	panel.anchor_left = 0.0
	panel.anchor_right = 0.0
	panel.anchor_top = 1.0
	panel.anchor_bottom = 1.0
	panel.offset_left = 0.0
	panel.offset_right = 0.0
	panel.offset_top = 0.0
	panel.offset_bottom = 0.0
	panel.grow_horizontal = Control.GROW_DIRECTION_END
	panel.grow_vertical = Control.GROW_DIRECTION_BEGIN
	panel.theme = SteelTheme.build()
	panel.add_theme_stylebox_override("panel",SteelTheme._box("panel.png",12,1))
	panel.minimum_size_changed.connect(_fit_panel,CONNECT_DEFERRED)
	panel.visible = false
	panel.add_child(panel_box)
	panel_box.add_theme_constant_override("separation",2)
	info.custom_minimum_size = Vector2(INFO_WIDTH,0)
	info.add_theme_constant_override("separation",1)
	panel_box.add_child(info)
	# Secondary actions are small icons in the panel's top corner.
	corner.name = "CornerActions"
	corner.alignment = BoxContainer.ALIGNMENT_END
	corner.add_theme_constant_override("separation",3)
	info.add_child(corner)
	portrait.name = "SelectionPortrait"
	portrait.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	portrait.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
	portrait.custom_minimum_size = Vector2(58,52)
	portrait.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	portrait.mouse_filter = Control.MOUSE_FILTER_STOP
	corner.add_child(portrait)
	portrait_count.add_theme_font_size_override("font_size",12)
	portrait_count.mouse_filter = Control.MOUSE_FILTER_IGNORE
	corner.add_child(portrait_count)
	condition.show_percentage = false
	condition.custom_minimum_size.y = 5
	condition.add_theme_stylebox_override("background",SteelTheme.inset(Color("#080f13"),Color("#080f13"),0))
	condition.add_theme_stylebox_override("fill",SteelTheme.inset(Color.WHITE,Color.WHITE,0))
	info.add_child(condition)
	title.add_theme_color_override("font_color",SELECT)
	title.add_theme_font_size_override("font_size",13)
	title.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	title.custom_minimum_size = Vector2(INFO_WIDTH,0)
	title.mouse_filter = Control.MOUSE_FILTER_PASS
	info.add_child(title)
	detail.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	detail.custom_minimum_size = Vector2(INFO_WIDTH,0)
	detail.add_theme_font_size_override("font_size",11)
	detail.mouse_filter = Control.MOUSE_FILTER_PASS
	info.add_child(detail)
	# Repair sits under the building's details (not a card) so a full product row still fits.
	repair_button.name = "Repair"
	repair_button.focus_mode = Control.FOCUS_NONE
	repair_button.add_theme_font_size_override("font_size",12)
	repair_button.visible = false
	repair_button.pressed.connect(send_repair)
	info.add_child(repair_button)
	upgrade_button.name = "UpgradeUAVFactory"
	upgrade_button.focus_mode = Control.FOCUS_NONE
	upgrade_button.add_theme_font_size_override("font_size",14)
	upgrade_button.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	upgrade_button.custom_minimum_size = Vector2(INFO_WIDTH,48)
	upgrade_button.visible = false
	upgrade_button.pressed.connect(upgrade_uav_factory)
	info.add_child(upgrade_button)
	subsidize_button.name = "SubsidizeBirthrate"
	subsidize_button.focus_mode = Control.FOCUS_NONE
	subsidize_button.add_theme_font_size_override("font_size",12)
	subsidize_button.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	subsidize_button.visible = false
	subsidize_button.pressed.connect(subsidize_birthrate)
	info.add_child(subsidize_button)
	find_trucks_button.name = "FindCargoTrucks"
	find_trucks_button.icon = Icons.icon("cargo_truck")
	find_trucks_button.add_theme_constant_override("icon_max_width",24)
	find_trucks_button.focus_mode = Control.FOCUS_NONE
	find_trucks_button.add_theme_font_size_override("font_size",12)
	find_trucks_button.visible = false
	find_trucks_button.pressed.connect(find_cargo_trucks)
	info.add_child(find_trucks_button)
	haul_button.name = "HaulPriority"
	haul_button.focus_mode = Control.FOCUS_NONE
	haul_button.add_theme_font_size_override("font_size",12)
	haul_button.visible = false
	haul_button.pressed.connect(cycle_haul_priority)
	corner.add_child(haul_button)
	decommission_button.name = "DecommissionBuilding"
	decommission_button.focus_mode = Control.FOCUS_NONE
	decommission_button.add_theme_font_size_override("font_size",12)
	decommission_button.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	decommission_button.visible = false
	decommission_button.pressed.connect(decommission_selected)
	corner.add_child(decommission_button)
	demobilize_button.name = "DemobilizeUnit"
	demobilize_button.focus_mode = Control.FOCUS_NONE
	demobilize_button.add_theme_font_size_override("font_size",12)
	demobilize_button.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	demobilize_button.visible = false
	demobilize_button.pressed.connect(func(): world.demobilize_selected(); refresh())
	corner.add_child(demobilize_button)
	equip_box.name = "EquipBox"
	equip_box.visible = false
	equip_box.add_theme_constant_override("separation",4)
	info.add_child(equip_box)
	javelin_button.name = "TrainJavelin"
	javelin_button.focus_mode = Control.FOCUS_NONE
	javelin_button.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	javelin_button.add_theme_font_size_override("font_size",11)
	javelin_button.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	sa7_button.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	sa7_button.visible = false
	javelin_button.visible = false
	javelin_button.pressed.connect(begin_javelin_training)
	equip_box.add_child(javelin_button)
	sa7_button.name = "TrainSA7"
	sa7_button.focus_mode = Control.FOCUS_NONE
	sa7_button.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	sa7_button.add_theme_font_size_override("font_size",11)
	sa7_button.visible = false
	sa7_button.pressed.connect(begin_sa7_training)
	equip_box.add_child(sa7_button)
	jammer_button.name = "InfantryJammer"
	jammer_button.focus_mode = Control.FOCUS_NONE
	jammer_button.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	jammer_button.add_theme_font_size_override("font_size",11)
	jammer_button.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	jammer_button.visible = false
	jammer_button.pressed.connect(press_jammer)
	equip_box.add_child(jammer_button)
	unload_button.name = "UnloadAPC"
	unload_button.focus_mode = Control.FOCUS_NONE
	unload_button.add_theme_font_size_override("font_size",12)
	unload_button.visible = false
	unload_button.pressed.connect(press_unload)
	info.add_child(unload_button)
	leave_button.name = "LeaveCommander"
	leave_button.focus_mode = Control.FOCUS_NONE
	leave_button.add_theme_font_size_override("font_size",12)
	leave_button.visible = false
	leave_button.text = "Commander\nleave unit"
	leave_button.tooltip_text = "Commander leave unit\nThe Commander steps out beside the unit that carries him. Right-click a unit with him selected to board it."
	leave_button.pressed.connect(func(): world.leave_commander_selected(); refresh())
	corner.add_child(leave_button)
	land_button.name = "LandHere"
	land_button.focus_mode = Control.FOCUS_NONE
	land_button.add_theme_font_size_override("font_size",12)
	land_button.visible = false
	land_button.pressed.connect(func(): world.land_selected(); refresh())
	info.add_child(land_button)
	return_button.name = "ReturnToBase"
	return_button.focus_mode = Control.FOCUS_NONE
	return_button.add_theme_font_size_override("font_size",12)
	return_button.visible = false
	return_button.pressed.connect(func(): world.return_selected_to_base(); refresh())
	info.add_child(return_button)
	cargo_box.name = "CargoBox"
	cargo_box.visible = false
	info.add_child(cargo_box)
	_corner_icon(haul_button,"ui_haul")
	_corner_icon(decommission_button,"ui_demolish")
	_corner_icon(demobilize_button,"ui_disband")
	_corner_icon(leave_button,"ui_leave")
	haul_badge.add_theme_font_size_override("font_size",10)
	haul_badge.add_theme_color_override("font_color",SELECT)
	haul_badge.mouse_filter = Control.MOUSE_FILTER_IGNORE
	haul_badge.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	haul_badge.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	haul_badge.vertical_alignment = VERTICAL_ALIGNMENT_BOTTOM
	haul_button.add_child(haul_badge)
	cards.add_theme_constant_override("separation",0)
	panel_box.add_child(cards)
	training_controls = TrainingControls.new(self)
	world.hud.add_child(panel)
	selection_roster = preload("res://world/selection_roster.gd").new(world,panel)
	world.hud.add_child(selection_roster)
	hint.position = Vector2(8,124) # Below the resource and commander controls while placing.
	hint.visible = false
	hint.add_theme_color_override("font_color",SELECT)
	world.hud.add_child(hint)
	ghost_body.mesh = BoxMesh.new()
	ghost_body.material_override = _ghost_material(GHOST_GREY)
	ghost_body.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	ghost.add_child(ghost_body)
	ghost_footprint.mesh = PlaneMesh.new()
	ghost_footprint.material_override = _ghost_material(GHOST_OK)
	ghost_footprint.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	ghost_footprint.position.y = 0.3
	ghost.add_child(ghost_footprint)
	# Same style as the building labels (screen-sized, above the fog).
	ghost_label.billboard = BaseMaterial3D.BILLBOARD_ENABLED
	ghost_label.fixed_size = true
	ghost_label.pixel_size = 0.0006
	ghost_label.font_size = 26
	ghost_label.outline_size = 5
	ghost_label.outline_modulate = Color("#16211f")
	ghost_label.no_depth_test = true
	ghost_label.render_priority = 110
	ghost_label.modulate = Color("#d9d7cc")
	ghost.add_child(ghost_label)
	ghost.visible = false
	world.add_child(ghost)
	refresh()

# An icon-only button. Its text stays as the full label and leads the tooltip.
func _corner_icon(button: Button, icon: String) -> void:
	button.custom_minimum_size = Vector2(26,26)
	button.autowrap_mode = TextServer.AUTOWRAP_OFF
	button.clip_text = true
	button.icon = Icons.icon(icon)
	button.expand_icon = true
	button.icon_alignment = HORIZONTAL_ALIGNMENT_CENTER
	button.add_theme_font_size_override("font_size",1)
	for state in ["font_color","font_hover_color","font_pressed_color","font_disabled_color","font_hover_pressed_color","font_focus_color"]:
		button.add_theme_color_override(state,Color.TRANSPARENT)

static func _corner_tip(button: Button, explanation: String) -> void:
	button.tooltip_text = button.text.replace("\n"," ")+"\n"+explanation

func _fit_panel() -> void:
	if panel.size != panel.get_combined_minimum_size():
		panel.offset_right = panel.offset_left
		panel.offset_top = panel.offset_bottom

func subsidize_birthrate() -> void:
	var error: String = world.economy.subsidize_error(production)
	if error == "" and world.economy.subsidize_birthrate(production):
		world.notify("Birthrate subsidized: 2x growth for %ds" % ceili(world.economy.subsidize_duration()))
	else:
		world.notify(error)
	refresh()

func decommission_selected() -> void:
	if selected == "":
		return
	var error := production.decommission_error(selected)
	if error != "":
		world.notify(error)
		return
	var building: Dictionary = production.buildings[selected]
	var kind: String = building.kind
	var workers := int(building.get("workers",Production.staff_required()))
	if not production.decommission(selected,world.economy,world.mining):
		return
	if world.player_side() == "red":
		world.forces._enemies.erase(selected)
		world.forces.controlled_buildings.erase(selected)
	if world.registry != null:
		world.registry.refresh_buildings()
	world.forces.set_world_buildings(world.all_buildings())
	if kind == "rail_station" and "rail_view" in world:
		world.rail_view.sync()
	world.notify("%s decommissioned · +%d workers" % [Data.BUILDINGS[kind].name,workers])
	selected = ""
	sync(0.0)

func upgrade_uav_factory() -> void:
	var kind: String = production.buildings.get(selected,{}).get("kind","")
	if kind == "training_complex":
		world.notify("Training Complex upgrade queued" if production.upgrade_complex(selected,world.economy) else production.complex_upgrade_error(selected,world.economy.gold))
		refresh()
		return
	if kind in Production.LOGISTICS_UPGRADE_KINDS:
		world.notify("Logistics upgrade queued" if production.upgrade_logistics(selected,world.economy) else production.logistics_upgrade_error(selected,world.economy))
		refresh()
		return
	if production.upgrade(selected,world.economy):
		world.notify("UAV Factory upgrade queued")
	else:
		world.notify(production.upgrade_error(selected,world.economy.gold))
	refresh()

func _ghost_material(color: Color) -> StandardMaterial3D:
	var material := StandardMaterial3D.new()
	material.albedo_color = color
	material.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	material.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	return material

# Drop every building view and selection (before a loaded game replaces the buildings).
func reset() -> void:
	if research_panel != null: research_panel.hide()
	for id: String in nodes:
		var view: Dictionary = nodes[id]
		view.root.queue_free()
		view.label.queue_free()
		view.rally.queue_free() # Review P3: the marker hangs off the world, so it leaked on every load.
	nodes.clear()
	for cell: Vector2i in work_nodes:
		work_nodes[cell].root.queue_free()
		work_nodes[cell].label.queue_free()
	work_nodes.clear()
	selected = ""
	selected_work = null
	selected_rail = ""
	selected_train = ""
	placing = ""
	ghost.visible = false
	ghost.rotation.y = 0.0
	wall_anchor = null
	wall_preview.clear()
	_wall_shape.clear()
	_works_stamp = []
	rail_anchor = null
	rail_hover_snap.clear()
	rail_plan.clear()
	if world != null and "rail_view" in world:
		world.rail_view.reset()
	_shape = ""

# ---------------------------------------------------------------- building cards

# A build card was pressed: start placing that building.
func choose_building(kind: String) -> void:
	var requirement: String = production.requirement_error(kind)
	if requirement != "":
		world.notify(requirement)
		return
	if not Production.is_unstaffed(kind) and world.economy.working_age_count() < Production.staff_required():
		world.notify("Needs %d working-age workers for a %s" % [Production.staff_required(),Data.BUILDINGS[kind].name])
		return
	if world.economy.gold < Data.BUILDINGS[kind].cost:
		world.notify("Needs %dg for a %s" % [ceili(Data.BUILDINGS[kind].cost),Data.BUILDINGS[kind].name])
		return
	begin_placing(kind)

func _can_build_ammo_cache(unit: Dictionary) -> bool:
	return not unit.is_empty() and (unit.get("builder",false) or (world != null and world.forces != null and world.forces.has_method("can_build_ammo_cache") and world.forces.can_build_ammo_cache(unit)))

func _has_ammo_cache_builder() -> bool:
	for unit: Dictionary in world.player_units().values():
		if _can_build_ammo_cache(unit):
			return true
	return false

func _lead() -> Dictionary:
	return world.player_units().get(world.selected_id,{})

# Every selected unit (lead first). Group commands act on all of them, not just the lead.
func _group() -> Array[Dictionary]:
	var units: Array[Dictionary] = []
	for id: String in world.selected_units():
		if world.player_units().has(id):
			units.append(world.player_units()[id])
	return units

# The lead when `test` accepts it, else the first selected unit that passes; the lead if none does.
func _first_where(test: Callable) -> Dictionary:
	var lead := _lead()
	if not lead.is_empty() and test.call(lead):
		return lead
	for unit: Dictionary in _group():
		if test.call(unit):
			return unit
	return lead

func _is_squad(unit: Dictionary) -> bool:
	return world.forces.can_operate_drones(unit) and unit.get("drone_role","") == ""

func _drone_lead(role := "") -> Dictionary:
	return _first_where(func(u): return _is_squad(u) and (role != "fpv" or u.get("variant","") not in world.forces.SCOUT_DRONE_VEHICLES))

func _group_signature() -> String:
	var parts := PackedStringArray()
	for unit: Dictionary in _group():
		if _is_squad(unit): parts.append("d")
		if unit.has("artillery"): parts.append("a")
		if unit.get("kind","") == "rifle" and unit.get("drone_role","") == "": parts.append("i")
		if world.forces.FIRE_RANGE.has(unit.get("kind","")) and not unit.get("unarmed",false) and not unit.has("artillery"): parts.append("w")
	parts.sort()
	return "".join(parts)

func _rail_builder(near := Vector2.INF) -> String:
	var lead: Dictionary = world.player_units().get(world.selected_id,{})
	if lead.get("builder",false):
		return lead.id
	var best := ""
	var best_dist := INF
	var origin: Vector2 = near if near.is_finite() else (rail_anchor if rail_anchor is Vector2 else (lead.position if not lead.is_empty() else Vector2.ZERO))
	for unit: Dictionary in world.site_units().values():
		if unit.get("builder",false):
			var d: float = unit.position.distance_to(origin)
			if d < best_dist:
				best = unit.id
				best_dist = d
	if best != "":
		return best
	for unit: Dictionary in world.player_units().values():
		if unit.get("builder",false):
			return unit.id
	return ""

func _rail_anchor_error(point: Vector2) -> String:
	if world == null or world.forces == null:
		return "Rail unavailable"
	var snap: Dictionary = world.forces.rail.snap_point(point)
	return world.forces.rail._point_error(snap.point,world.height_at,world.all_buildings(),snap.kind != "free")

func begin_placing(kind: String) -> void:
	if world != null and world.has_method("clear_box_select"): world.clear_box_select()
	work_facing = Vector2i.DOWN if kind in TURNABLE else Vector2i.RIGHT
	wall_anchor = null
	wall_preview.clear()
	_wall_shape.clear()
	_works_stamp = []
	rail_anchor = null
	rail_hover_snap.clear()
	rail_plan.clear()
	if world != null and "rail_view" in world:
		world.rail_view.sync_preview()
	ghost.rotation.y = 0.0
	ghost_body.position = Vector3.ZERO
	ghost_footprint.position = Vector3(0,0.2,0)
	if ghost_work != null:
		ghost_work.queue_free()
		ghost_work = null
	if kind == "pipeline":
		placing = kind
		selected = ""
		selected_rail = ""
		pipe_anchor = null
		_pipe_target = Vector2i(-99999,-99999)
		ghost_body.visible = false
		(ghost_footprint.mesh as PlaneMesh).size = Vector2.ONE*Production.OilNetwork.SECTION*World.METRES_PER_UNIT
		ghost_label.position.y = 10.0
	elif kind == "rail_track":
		if _rail_builder() == "":
			world.notify("Needs a Bulldozer: produce one at the Construction Center")
			return
		placing = kind
		selected = ""
		selected_rail = ""
		ghost_body.visible = false
		(ghost_footprint.mesh as PlaneMesh).size = Vector2(6.0,6.0)
		ghost_label.position.y = 10.0
	elif Data.WORKS.has(kind):
		if kind == "road" and not _lead().get("builder",false):
			world.notify("Select a Bulldozer to build roads")
			return
		if kind != "road" and not world.forces.builds_works(_lead()):
			world.notify("Select Engineers, an Engineer Technical or a Bulldozer to build works")
			return
		var work: Dictionary = Data.WORKS[kind]
		placing = kind
		selected = ""
		selected_rail = ""
		ghost_body.visible = false
		ghost_work = _work_model(kind)
		_tint(ghost_work,GHOST_GREY)
		ghost.add_child(ghost_work)
		_fit_work_footprint()
		ghost_label.text = "%s · %sg" % [work.name,String.num(work_cost(kind),1)]
		if kind == "bunker": ghost_label.text += " · 5m placement"
		ghost_label.position.y = 10.0
	else:
		var requirement: String = production.requirement_error(kind)
		if kind == "antiair_battery" and world.economy.stockpiles.get("advanced_munitions",0) < 1:
			requirement = "Needs 1 Advanced Munition"
		if requirement != "":
			world.notify(requirement)
			return
		if kind == "ammo_cache":
			if not _has_ammo_cache_builder():
				world.notify("Needs a ground unit to build an Ammo Cache")
				return
		elif _rail_builder() == "":
			world.notify("Needs a Bulldozer: produce one at the Construction Center")
			return
		placing = kind
		selected = ""
		selected_rail = ""
		var spec: Dictionary = Data.BUILDINGS[kind]
		ghost_body.visible = true
		(ghost_body.mesh as BoxMesh).size = spec.size
		var x_shift := 7.0 if kind == "rail_station" else 0.0
		ghost_body.position = Vector3(x_shift,spec.size.y*0.5,0.0)
		ghost_footprint.position = Vector3(x_shift,0.2,0.0)
		(ghost_footprint.mesh as PlaneMesh).size = Vector2(spec.size.x+4.0,spec.size.z+4.0)
		if kind in TURNABLE:
			ghost.rotation.y = PI*0.5 if work_facing == Vector2i.RIGHT else 0.0
		ghost_label.text = "%s · %dg" % [spec.name,spec.cost] if Production.is_unstaffed(kind) else "%s · %dg · %d workers" % [spec.name,spec.cost,Production.staff_required()]
		ghost_label.position.y = spec.size.y+5.0
	ghost.visible = false
	refresh()
	# Picked up: the ghost appears under the cursor at once, not on the next mouse move.
	if world.is_inside_tree():
		hover(world.get_viewport().get_mouse_position())

# R while carrying a wall, trench or rail station: turn it a quarter, redraw the ghost at once.
var breach_axis := Vector2i.ZERO # ZERO: the shorter span; R turns it while the Breach order is armed.

func rotate_work() -> bool:
	if world.pending_order == "breach":
		var shown: Vector2i = breach_axis
		if shown == Vector2i.ZERO and breach_ghost_cells.size() > 1:
			shown = (breach_ghost_cells[1]-breach_ghost_cells[0]).abs()
		breach_axis = Vector2i.DOWN if shown == Vector2i.RIGHT else Vector2i.RIGHT
		preview_breach(world.get_viewport().get_mouse_position())
		world.notify("Bridge turned %s" % ("east-west" if breach_axis == Vector2i.RIGHT else "north-south"))
		return true
	if placing not in ["wall","trench"]+TURNABLE:
		return false
	work_facing = Vector2i.DOWN if work_facing == Vector2i.RIGHT else Vector2i.RIGHT
	_wall_shape.clear()
	if placing in TURNABLE:
		ghost.rotation.y = PI*0.5 if work_facing == Vector2i.RIGHT else 0.0
	hover(world.get_viewport().get_mouse_position())
	if placing == "airstrip": refresh() # The hint names the runway direction.
	return true

func cancel_placing() -> void:
	placing = ""
	drag_line = false
	wall_anchor = null
	wall_preview.clear()
	_wall_shape.clear()
	pipe_anchor = null
	pipe_preview.clear()
	rail_anchor = null
	rail_hover_snap.clear()
	rail_plan.clear()
	if world != null and "rail_view" in world:
		world.rail_view.sync_preview()
	ghost.rotation.y = 0.0
	ghost_body.position.x = 0.0
	ghost_footprint.position = Vector3(0,0.2,0)
	ghost.visible = false
	refresh()

func hover(screen: Vector2) -> void:
	if placing == "":
		return
	var target: Variant = world.screen_to_theatre(screen)
	if target == null:
		ghost.visible = false
		return
	var ok := false
	if placing == "pipeline":
		var cell := production.oil.snap_cell(target,world.all_buildings(),pipe_anchor)
		if _pipe_target != cell:
			_pipe_target = cell
			pipe_preview.assign([cell] if pipe_anchor == null else production.oil.route(pipe_anchor,cell))
		target = Production.OilNetwork.centre(cell)
		ok = not pipe_preview.is_empty() and production.oil.placement_error(cell) == "" and world.economy.gold >= production.oil.quote(pipe_preview)
		ghost_label.text = "Pipe · %.1fg (%d new 5 m sections)\nClick to lay (a Bulldozer builds it) · Shift-click remove · Esc ends" % [production.oil.quote(pipe_preview),roundi(production.oil.quote(pipe_preview)/maxf(0.01,Production.OilNetwork.section_cost()))]
	elif placing in LINE_PROMPT and (placing == "wall" or wall_anchor != null):
		var cell := Field.fine_key(target)
		wall_preview = world.forces.wall_cells(cell if wall_anchor == null else wall_anchor,cell)
		var axis := _line_axis(wall_preview)
		var error := _line_error(placing,wall_preview,axis)
		ok = error == ""
		var pieces: Array[Vector2i] = world.forces.road_line_pieces(wall_preview).pieces if placing == "road" and ok else wall_preview
		_wall_ghost(pieces,axis if placing in ["wall","trench"] else Vector2i.RIGHT,placing)
		target = Field.key_center(wall_preview[0])
		var cost: float = world.forces.line_cost(placing,wall_preview)
		var prompt: String = "Click start" if wall_anchor == null else LINE_PROMPT[placing]
		ghost_label.text = "%s · %d pieces (%d m) · %sg\n%s" % [Data.WORKS[placing].name,pieces.size(),pieces.size()*5,
			String.num(cost,1) if placing == "road" else str(ceili(cost)),prompt if ok else error]
	elif placing == "rail_track":
		var snap: Dictionary = world.forces.rail.snap_point(target)
		var prev_pt: Vector2 = rail_hover_snap.get("point",Vector2.INF)
		rail_hover_snap = snap
		target = snap.point
		if rail_anchor == null:
			rail_plan = {}
			var point_err := _rail_anchor_error(target)
			ok = point_err == ""
			ghost_label.text = "Rail Track · %dg + %d Steel / 25m\n%s" % [int(Rail.section_cost_gold()),int(Rail.section_cost_steel()),("Click start (snapped)" if snap.kind != "free" else "Click start") if ok else point_err]
		else:
			var rev_now: int = world.forces.rail.revision * 1024 + production.buildings.size()
			var same_target: bool = _rail_hover_rev == rev_now and not rail_plan.is_empty() \
				and prev_pt.is_finite() and prev_pt.distance_squared_to(target) < 0.01 \
				and rail_plan.get("start_snap",{}).get("point",Vector2.INF).distance_squared_to(rail_anchor) < 0.0001
			if not same_target:
				rail_plan = world.forces.rail.plan_route(rail_anchor,target,world.height_at,world.all_buildings())
				_rail_hover_rev = rev_now
			var err := str(rail_plan.get("error",""))
			var builder_id := _rail_builder()
			var pay_econ: Variant = world.economy if builder_id == "" or not world.player_units().has(builder_id) else world.forces.unit_economy(world.player_units()[builder_id],world.economy)
			if err == "" and pay_econ.gold < float(rail_plan.get("gold",0.0)):
				err = "Not enough Gold (%dg)" % ceili(float(rail_plan.get("gold",0.0)))
			elif err == "" and int(pay_econ.stockpiles.get("steel",0)) < int(rail_plan.get("steel",0)):
				err = "Needs %d Steel" % int(rail_plan.get("steel",0))
			ok = err == ""
			if ok:
				ghost_label.text = "Rail Track · %d sections · %dg + %d Steel\nClick to build (Ctrl: chain)" % [int(rail_plan.sections),ceili(float(rail_plan.gold)),int(rail_plan.steel)]
			else:
				ghost_label.text = "Rail Track · %s" % (err if err != "" else "No legal route")
		if "rail_view" in world:
			world.rail_view.sync_preview()
	elif Data.WORKS.has(placing):
		target = world.forces.work_position(placing,target)
		ok = _work_error(placing,target) == ""
		if placing == "trench": ghost_work.rotation.y = PI*0.5 if work_facing == Vector2i.DOWN else 0.0
	else:
		ok = production.placement_error(placing,target,world.mining,world.economy.working_age_count(),work_facing,world.height_at) == "" and _works_under(placing,target) == ""
		var site: Dictionary = world.mining.free_deposit(Data.BUILDINGS[placing].get("deposit",""),target) if Data.BUILDINGS[placing].get("deposit","") != "" else {}
		if not site.is_empty() and placing != "iron_mine":
			target = site.position # A resource mine snaps to its deposit.
		if placing == "oil_well":
			var oil_site := production.oil.site_at(target,true)
			if not oil_site.is_empty(): target = oil_site.position
		ghost.rotation.y = (PI*0.5 if work_facing == Vector2i.RIGHT else 0.0) if placing in TURNABLE else 0.0
	ghost.position = world.ground(target)
	(ghost_footprint.material_override as StandardMaterial3D).albedo_color = GHOST_OK if ok else GHOST_BAD
	ghost.visible = true

# Left click while placing. Returns true if a building was placed. With `queued`
# (Ctrl+left-click) the site joins the end of the Bulldozer's build queue and
# placement stays active for the next site.
func try_place(screen: Vector2, queued := false, remove_pipe := false) -> bool:
	var target: Variant = world.screen_to_theatre(screen)
	if target == null:
		return false
	if placing == "rail_track":
		var builder_id := _rail_builder()
		if builder_id == "":
			world.notify("Needs a Bulldozer: produce one at the Construction Center")
			return false
		var snap: Dictionary = world.forces.rail.snap_point(target)
		if rail_anchor == null:
			var point_err := _rail_anchor_error(snap.point)
			if point_err != "":
				world.notify(point_err)
				return false
			rail_anchor = snap.point
			hover(screen)
			refresh()
			return false
		var rev_now: int = world.forces.rail.revision * 1024 + production.buildings.size()
		var can_reuse: bool = _rail_hover_rev == rev_now and not rail_plan.is_empty() \
			and rail_hover_snap.get("point",Vector2.INF).distance_squared_to(snap.point) < 0.0001 \
			and rail_plan.get("start_snap",{}).get("point",Vector2.INF).distance_squared_to(rail_anchor) < 0.0001
		var plan: Dictionary = rail_plan if can_reuse else world.forces.rail.plan_route(rail_anchor,snap.point,world.height_at,world.all_buildings())
		if str(plan.get("error","")) != "":
			world.notify(str(plan.error))
			return false
		var err: String = world.forces.order_rail_route(builder_id,plan,world.economy,queued)
		if err != "":
			world.notify(err)
			return false
		world.notify("Rail route queued (%d sections, %dg + %d Steel)" % [int(plan.sections),ceili(float(plan.gold)),int(plan.steel)])
		if queued:
			rail_anchor = plan.end_snap.point
			hover(screen)
		else:
			cancel_placing()
		world.rail_view.sync()
		world._sync_units(0.0)
		return true
	if placing == "pipeline":
		var cell := Production.OilNetwork.cell(target)
		if remove_pipe:
			production.oil.remove(cell)
			pipe_anchor = null
			_pipe_target = Vector2i(-99999,-99999)
			hover(screen)
			return true
		cell = production.oil.snap_cell(target,world.all_buildings(),pipe_anchor)
		var sections: Array = [cell] if pipe_anchor == null else production.oil.route(pipe_anchor,cell)
		var pipe_builder := _rail_builder(Production.OilNetwork.centre(cell))
		if pipe_builder == "":
			world.notify("Needs a Bulldozer: produce one at the Construction Center")
			return false
		var pipe_error: String = "No pipe route across this land" if sections.is_empty() else world.forces.order_pipeline(pipe_builder,production.oil,sections,world.economy)
		if pipe_error != "":
			world.notify(pipe_error)
			return false
		pipe_anchor = cell
		_pipe_target = Vector2i(-99999,-99999)
		hover(screen)
		world._sync_units(0.0)
		return true
	if placing == "wall":
		var cell := Field.fine_key(target)
		if wall_anchor == null:
			var error := _line_error("wall",[cell],Vector2i.RIGHT)
			if error != "":
				world.notify(error)
				return false
			wall_anchor = cell
			hover(screen)
			refresh()
			return false
		var cells: Array[Vector2i] = world.forces.wall_cells(wall_anchor,cell)
		var error := _line_error("wall",cells,_line_axis(cells))
		if error == "": error = world.forces.order_line("wall",world.selected_id,wall_anchor,cell,world.economy,work_facing)
		if error != "":
			world.notify(error)
			return false
		world.notify("Wall line started · %d pieces · engineer builds in sequence" % cells.size())
		cancel_placing()
		world._sync_units(0.0)
		return true
	if Data.WORKS.has(placing):
		return _try_place_work(target,queued)
	var error := production.placement_error(placing,target,world.mining,world.economy.working_age_count(),work_facing,world.height_at)
	if error == "":
		error = _works_under(placing,target)
	if error != "":
		world.notify(error)
		return false
	var kind := placing
	var axis := work_facing if kind in TURNABLE else Vector2i.DOWN
	var id := production.place(kind,target,world.economy,world.mining,world.player_side(),axis,world.height_at)
	if id != "" and (kind == "oil_well" or Data.BUILDINGS[kind].get("deposit","") != ""):
		target = production.buildings[id].position # Builders drive to the deposit the mine claimed.
	if id == "":
		world.notify("Needs 1 Advanced Munition" if kind == "antiair_battery" and world.economy.stockpiles.get("advanced_munitions",0) < 1 else "Needs %dg" % ceili(Data.BUILDINGS[kind].cost))
		return false
	if kind == "rail_station":
		world.forces.set_world_buildings(world.all_buildings())
		if "rail_view" in world:
			world.rail_view.sync()
	# The selected Bulldozer (or any ground unit for Ammo Cache) drives to the site,
	# else the nearest eligible unit; construction advances only while one is there.
	var builder := ""
	var lead: Dictionary = world.player_units().get(world.selected_id,{})
	var allow_ground := kind == "ammo_cache"
	if lead.get("builder",false) or (allow_ground and _can_build_ammo_cache(lead)):
		builder = lead.id
	elif not allow_ground:
		builder = _rail_builder(target)
	else:
		var nearest_distance := INF
		for unit: Dictionary in world.site_units().values():
			if (unit.get("builder",false) or (allow_ground and _can_build_ammo_cache(unit))) and unit.position.distance_to(target) < nearest_distance:
				builder = unit.id
				nearest_distance = unit.position.distance_to(target)
	if builder != "" and queued:
		var position: int = world.queue_build(builder,id)
		world.notify("%s queued #%d for %s · Ctrl+click for more, right-click or Esc to stop" % [Data.BUILDINGS[kind].name,position,builder])
		sync(0.0)
		hover(screen)
		return true
	if builder != "":
		world.player_units()[builder]["build_queue"] = []
		world.queue_build(builder,id)
	var actor := ("Bulldozer %s" % builder) if world.player_units().get(builder,{}).get("builder",false) else builder
	world.notify("%s construction started: %s on its way" % [Data.BUILDINGS[kind].name,actor])
	placing = ""
	ghost.visible = false
	world.select_unit("")
	selected = id
	sync(0.0)
	return true

# ---------------------------------------------------------------- unit orders

const ORDER_CARDS := [["move","Move","M"],["attack_move","Attack\nMove",""],["bound_advance","Bound",""],["attack","Attack","T"],["fire_at_will","Fire at\nWill",""],["suppress","Suppress","F"],["fall_back","Fall\nBack","V"],["get_cover","Get\nCover","C"],["prone","Prone",""],["call_fire","Call for\nFire","G"],["breach","Breach","B"],["lay_guns","Lay\nGuns",""],["recover_guns","Recover\nGuns",""]]
var order_buttons := {} # order kind -> Button

# Move / Attack / Suppress / Get Cover / Prone / Bound cards for the selected unit.
func _order_cards() -> void:
	order_buttons.clear()
	# A card shows when any selected unit can use it; the order then goes to every unit that can.
	var armed := false
	var attacker := false # Attack hidden when only Mobile Radars are selected: they have no weapon.
	var infantry := false
	var foot_infantry := false
	var artillery := false
	var drillers := 0
	for unit: Dictionary in _group():
		attacker = attacker or unit.get("variant","") != "mobile_radar"
		drillers += 1 if world.forces.can_fall_back(unit) else 0
		armed = armed or (world.forces.FIRE_RANGE.has(unit.get("kind","")) and not unit.get("unarmed",false) and not unit.has("artillery"))
		infantry = infantry or (unit.get("kind","") == "rifle" and unit.get("drone_role","") == "" and not unit.get("engineer",false))
		foot_infantry = foot_infantry or world.forces.can_go_prone(unit)
		artillery = artillery or unit.has("artillery")
	var breacher: bool = not world.Map.enabled and world.player_units().get(world.selected_id,{}).get("breacher",false)
	var simple := _mixed_group()
	for entry: Array in ORDER_CARDS:
		if simple and entry[0] not in GROUP_ORDERS+["lay_guns","recover_guns"]: continue
		if entry[0] == "breach" and not breacher: continue
		if entry[0] in ["lay_guns","recover_guns"] and not artillery: continue
		if entry[0] == "fall_back" and drillers < 2: continue
		if entry[0] == "bound_advance" and drillers < 1: continue
		if entry[0] == "attack" and not attacker: continue
		if entry[0] == "fire_at_will" and not _group().any(world.forces.can_set_fire_at_will): continue
		if entry[0] == "attack_move" and not _group().any(world.forces.can_attack_move): continue
		if entry[0] == "suppress" and not armed or entry[0] == "call_fire" and not infantry or entry[0] in ["get_cover","prone"] and not foot_infantry:
			continue
		var card := _card("Order_"+entry[0],"order_"+entry[0],world.begin_order.bind(entry[0]))
		card.text = "%s\n(%s)" % [entry[1],entry[2]] if entry[2] != "" else entry[1]
		card.size_flags_vertical = Control.SIZE_SHRINK_BEGIN
		card.tooltip_text = "%s%s\n%s" % [entry[1].replace("\n"," ")," (%s)" % entry[2] if entry[2] != "" else "",
			world.ORDER_HINTS.get(entry[0],"Lay Guns: deploy before firing" if entry[0] == "lay_guns" else "Recover Guns: pack for travel")]
		card.set_meta("card_caption",entry[1].replace("\n"," "))
		var tile_size := Vector2(66,ConstructionCard.TILE.y) if entry[0] == "attack_move" else ConstructionCard.TILE
		ConstructionCard.prepare(card,tile_size,true)
		order_buttons[entry[0]] = card
	if not simple and order_buttons.size() > 7:
		_compact_cards("OrderGrid",6)

func _sync_order_cards() -> void:
	for kind: String in order_buttons:
		var card: Button = order_buttons[kind]
		if is_instance_valid(card):
			var active: bool = world.pending_order == kind
			if kind == "fire_at_will":
				active = _group().filter(world.forces.can_set_fire_at_will).all(func(u): return u.get("fire_at_will",true) and not u.get("disengage",false))
				card.tooltip_text = "Fire at Will: %s\nAutomatically engage visible targets in range. Move and Attack Move retain their own movement rules." % ("On" if active else "Off or mixed")
			elif kind == "prone":
				active = _group().filter(world.forces.can_go_prone).any(func(u): return world.forces.is_prone(u) or float(u.get("prone_down_s",0.0)) > 0.0)
			elif kind == "bound_advance" and not active:
				active = _group().any(func(u): return u.has("bound_drill"))
			card.modulate = SELECT if active else Color.WHITE
			if not card.has_meta("order_active") or card.get_meta("order_active") != active:
				card.add_theme_stylebox_override("normal",ConstructionCard.surface(Color("#423e2b") if active else Color("#252c2c"),SELECT if active else Color("#626c68")))
				card.set_meta("order_active",active)

# A squad takes one kit, so the other kits' buttons leave once one is fitted or training.
func _kit_open(lead: Dictionary, kit: String) -> bool:
	return lead.get("variant","") == "infantry" and world.forces.other_kit(lead,kit) == "" and (
		(kit == "jammer" and lead.get("ew",false)) or production._nearest_javelin_barracks(lead.position) != "")

func _update_jammer(lead: Dictionary) -> void:
	if lead.get("electronic_warfare",false):
		jammer_button.visible = true
		jammer_button.disabled = false
		jammer_button.text = "EW ON" if lead.get("ew_active",true) else "EW OFF"
		jammer_button.tooltip_text = "Click to switch emission. While on, intercepts small drones and reveals this vehicle to enemy EW receivers within twice their sight range. GPS resistance and fiber-FPV immunity apply."
		return
	if lead.get("variant","") == "mobile_radar":
		jammer_button.visible = true
		jammer_button.disabled = false
		jammer_button.text = "Radar ON" if lead.get("ew_active",true) else "Radar OFF"
		jammer_button.tooltip_text = "Click to switch the radar. While on, it tracks aircraft and reports enemy firing positions, but enemy EW and radar locate it within twice their sight range. Off, it senses nothing and cannot be located."
		return
	jammer_button.visible = _kit_open(lead,"jammer")
	if not jammer_button.visible: return
	var remaining := float(lead.get("jammer_training_remaining",0.0))
	var fitted: bool = lead.get("ew",false)
	var error := "" if fitted else production.kit_training_error("jammer",lead.id,world.forces,world.economy.gold)
	jammer_button.text = ("Jammer ON" if lead.get("jamming",false) else "Jammer OFF") if fitted else ("Jammer training · %ds" % ceili(remaining) if remaining > 0.0 else "Add Jammer · %dg %ds" % [Production.kit_cost("jammer"),Production.kit_seconds("jammer")])
	jammer_button.disabled = error != "" or remaining > 0.0
	jammer_button.tooltip_text = "Enemy drones cannot see anything within %d map units while it is on. Click to switch." % roundi(world.forces.jam_radius()) if fitted else (error if error != "" else "Rearm while stopped near a Barracks. Exclusive equipment upgrade. Blinds enemy drones nearby.")

func press_jammer() -> void:
	var lead := _lead()
	if lead.is_empty():
		return
	if lead.get("electronic_warfare",false):
		world.forces.toggle_ew_vehicle(lead.id)
		world.notify("EW on" if lead.get("ew_active",true) else "EW off")
		world._sync_units(0.0)
	elif lead.get("variant","") == "mobile_radar":
		world.forces.toggle_ew_vehicle(lead.id)
		world.notify("Radar on" if lead.get("ew_active",true) else "Radar off")
		world._sync_units(0.0)
	elif lead.get("ew",false):
		world.forces.toggle_jammer(lead.id)
		world.notify("Jammer on" if lead.jamming else "Jammer off")
	else:
		var error := production.start_kit_training("jammer",lead.id,world.forces,world.economy)
		world.notify("Jammer rearm started" if error == "" else error)
	refresh()

func _update_sa7(lead: Dictionary) -> void:
	sa7_button.visible = _kit_open(lead,"sa7")
	if not sa7_button.visible: return
	var remaining := float(lead.get("sa7_training_remaining",0.0))
	var error := production.sa7_training_error(lead.id,world.forces,world.economy.gold,world.economy.stockpiles)
	sa7_button.text = "SA-7 equipped" if lead.get("sa7",false) else ("SA-7 rearm · %ds" % ceili(remaining) if remaining > 0.0 else "Add SA-7 · %dg %ds" % [Data.SA7_UPGRADE.cost,Data.SA7_UPGRADE.seconds])
	sa7_button.disabled = error != "" or remaining > 0.0
	sa7_button.tooltip_text = error if error != "" else "Consumes 1 Advanced Munition. Rearm while stopped near a Barracks. Exclusive equipment upgrade. All UAV sizes; largest first."

func _update_transport(lead: Dictionary) -> void:
	var capacity: int = world.forces.transport_capacity(lead)
	unload_button.visible = capacity > 0
	cargo_box.visible = capacity > 0
	if capacity > 0 and cargo_box.get_parent() != cards:
		if cargo_box.get_parent() != null:
			cargo_box.get_parent().remove_child(cargo_box)
		cards.add_child(cargo_box)
	if capacity <= 0: return
	var used: int = world.forces.transport_load(lead)
	var drop: bool = _paradrop(lead)
	unload_button.text = "%s\n%d/%d carried" % ["Paradrop" if drop else "Unload",used,capacity]
	if lead.get("cargo",[]).any(world.forces.is_vehicle_payload): unload_button.text = "Unload vehicle\n1/1 payload"
	unload_button.disabled = used == 0
	_sync_cargo_cards(lead)
	unload_button.tooltip_text = "Right-click the transport with infantry selected to board. Passengers cannot fire or be hit; if it is destroyed they spill out wounded."
	if lead.get("variant","") == "chinook" and world.forces.technology(lead,"vehicle_airlift"):
		unload_button.tooltip_text += " Chinook Vehicle Transport: select an empty light Technical formation and right-click the landed Chinook. One formation replaces the entire troop payload; land to unload."
	if _paradrop(lead):
		unload_button.tooltip_text = "Paradrop: click, then left-click the drop zone. The C-130 takes off and flies there; every company jumps along its track and spends %ds under canopy, exposed and on enemy radar. Troops board only while it is parked." % int(Data.SETTINGS.get("paradrop_descent_seconds",15.0))

# A C-130's transport button arms the paradrop order; any other transport unloads.
func press_unload() -> void:
	var lead := _carrier()
	if _paradrop(lead): world.begin_order("paradrop")
	else: world.unload_selected()
	refresh()

# The selected transport that holds cargo (else any transport, else the lead): a mixed formation can still unload.
func _carrier() -> Dictionary:
	var loaded := _first_where(func(u): return world.forces.transport_load(u) > 0)
	return loaded if world.forces.transport_load(loaded) > 0 else _first_where(func(u): return world.forces.transport_capacity(u) > 0)

func _paradrop(lead: Dictionary) -> bool:
	return Data.PRODUCTS.get(lead.get("variant",""),{}).get("paradrop",false) and world.forces.technology(lead,"paratroopers") # Unresearched: the button unloads a landed C-130.

# A card for every carried company: strength, type and a click to unload just that company.
func _sync_cargo_cards(lead: Dictionary) -> void:
	var cargo: Array = lead.get("cargo",[])
	var signature: String = lead.id
	for passenger: Dictionary in cargo:
		signature += "|%s:%d" % [passenger.id,world.forces.Combat.alive_members(passenger)]
	if signature == cargo_signature: return
	cargo_signature = signature
	for child in cargo_box.get_children():
		cargo_box.remove_child(child)
		child.queue_free()
	for passenger: Dictionary in cargo:
		var card := Button.new()
		card.name = "Cargo_"+passenger.id
		card.icon = Icons.icon(passenger.get("variant","infantry"))
		card.focus_mode = Control.FOCUS_NONE
		card.text = "%s\n%d/%d" % [passenger.id,world.forces.Combat.alive_members(passenger),world.forces.Combat.members(passenger)]
		card.tooltip_text = "%s aboard. Click to unload this company." % Data.PRODUCTS.get(passenger.get("variant",""),{}).get("name","Infantry")
		card.pressed.connect(func(): world.unload_selected(passenger.id); refresh())
		card.set_meta("card_caption",String(passenger.id).replace("blue_north_","").replace("blue_south_",""))
		ConstructionCard.prepare(card)
		cargo_box.add_child(card)

func _update_aircraft(lead: Dictionary) -> void:
	return_button.visible = lead.get("aircraft",false)
	land_button.visible = lead.get("helicopter",false)
	if land_button.visible:
		var carrier: bool = world.forces.transport_capacity(lead) > 0
		land_button.text = "Landed\nmove to take off" if lead.get("landed",false) else ("Land here\nto load or unload" if carrier else "Land here")
		land_button.disabled = lead.get("landed",false)
		land_button.tooltip_text = "Sets the helicopter down on open ground."+(" Troops board and unload only while it is landed." if carrier else "")+" A factory pad repairs and rearms. Any move order takes off."
	if not return_button.visible: return
	var site: String = world.forces.landing_site(lead)
	var name: String = Data.BUILDINGS.get(production.buildings.get(site,{}).get("kind",lead.landing),{}).get("name","factory")
	var parked: bool = lead.get("landed",false) and world.forces.on_pad(lead)
	return_button.text = "Parked at %s\nrepair · rearm" % name if parked else "Return to base\n%s" % (name if site != "" else "none operational")
	return_button.disabled = site == "" or parked
	return_button.tooltip_text = "Flies to the nearest operational %s, lands, repairs and rearms. Any move order takes off again. Aircraft burn extra Fuel while airborne." % name

func _update_orders() -> void:
	var lead := _lead()
	if drone_buttons.has("sniper_attachment"):
		var attached: bool = lead.has("sniper_host")
		drone_buttons.sniper_attachment.text = "Detach from\n"+String(lead.sniper_host) if attached else "Attach to nearest\nInfantry (within 12)"
		drone_buttons.sniper_attachment.tooltip_text = "Consumes one squad equipment slot. The three-person team follows and fires independently. Ordering the team to move detaches it."
	var name: String = Data.PRODUCTS.get(lead.get("variant",""),{}).get("name",lead.get("kind","").replace("_"," "))
	if lead.get("sa7",false):
		name += " + SA-7"
	if lead.get("javelin",false):
		name += " + Javelin"
	if lead.get("ew",false):
		name += " + Jammer"
	title.text = "%s  (%s)" % [name,lead.id]
	var strength: int = world.forces.Combat.alive_members(lead)
	var members: int = world.forces.Combat.members(lead)
	var health := roundi(100.0*float(lead.hp)/maxf(1.0,float(lead.max_hp)))
	var stance: String = world.forces.gun_status(lead) if lead.has("artillery") else ("Moving" if lead.get("destination") != null else "Stopped")
	if lead.has("artillery") and lead.get("gun_action","") == "" and not world.forces.artillery_ready(lead): stance = "Guns packed"
	detail.text = "Strength %d/%d · HP %d%%\n%s" % [strength,members,health,stance]
	if world.forces.has_method("ammo_summary"):
		var ammo_text: String = world.forces.ammo_summary(lead)
		if ammo_text != "":
			detail.text += "\n" + ammo_text
	if lead.get("electronic_warfare",false):
		detail.text += "\nEW %s · Launch reports: %d" % ["ON" if lead.get("ew_active",true) else "OFF",world.forces.ew_reports.size()]
		detail.tooltip_text = "Pair: stopped, %d+ units apart. Both EW vehicles must be in range of the same observed UAV. Purple rings estimate its original launch area and do not reveal its pilot." % Data.SETTINGS.get("ew_pair_baseline",20)
	elif lead.get("variant","") == "mobile_radar":
		detail.text += "\nRadar %s: %d m / %d firing reports" % ["ON" if lead.get("ew_active",true) else "OFF",roundi(world.forces.radar_range(lead)*world.World.METRES_PER_UNIT),world.forces.radar_reports[world.player_side()].size()]
		detail.tooltip_text = "Detects airborne aircraft and UAVs through terrain and smoke. Purple radar markers show artillery/mortar firing positions for %d seconds, even after guns move. Unarmed." % roundi(Data.SETTINGS.mobile_radar_report_seconds)
	else:
		detail.tooltip_text = "Choose an order, then click. Right-click: move / attack."
	_update_sa7(lead)
	_update_transport(lead)
	_update_aircraft(lead)
	javelin_button.visible = _kit_open(lead,"javelin")
	_update_jammer(lead)
	equip_box.visible = sa7_button.visible or javelin_button.visible or jammer_button.visible
	var equipment := cards.get_node_or_null("InfantryEquipment")
	if equipment: equipment.visible = production._nearest_javelin_barracks(lead.position) != ""
	if not javelin_button.visible:
		return
	if lead.get("javelin",false):
		javelin_button.text = "Javelin equipped"
		javelin_button.disabled = true
		javelin_button.tooltip_text = "One Javelin launcher: 30 damage per second, 100% armor penetration."
		return
	var remaining := float(lead.get("javelin_training_remaining",0.0))
	if remaining > 0.0:
		var barracks: Dictionary = production.buildings.get(lead.get("javelin_barracks",""),{})
		var active: bool = not barracks.is_empty() and production.operational(barracks.id) \
			and lead.get("destination") == null and lead.position.distance_to(barracks.position) <= Production.JAVELIN_RADIUS
		javelin_button.text = "Javelin training · %ds%s" % [ceili(remaining),"" if active else " · paused"]
		javelin_button.disabled = true
		javelin_button.tooltip_text = "Training advances while stopped within 100 map units of the operational Barracks."
		return
	var error := production.javelin_training_error(lead.id,world.forces,world.economy.gold)
	javelin_button.text = "Add Javelin · 50g 30s" # Why it is unavailable is in the tooltip.
	javelin_button.disabled = error != ""
	javelin_button.tooltip_text = error if error != "" else "Rearm standard Infantry at an operational Barracks. Training pauses if the squad moves or leaves the 100-unit radius."

# Repair assigns the nearest Bulldozer to this building, replacing its build queue.
func send_repair() -> void:
	var building: Dictionary = production.buildings.get(selected,{})
	if building.is_empty() or production.operational(selected) and building.hp >= building.max_hp:
		return
	var best := ""
	var best_distance := INF
	for unit: Dictionary in world.player_units().values(): # Either site's Bulldozer (user, 2026-11-25).
		if unit.get("builder",false) and unit.position.distance_to(building.position) < best_distance:
			best = unit.id
			best_distance = unit.position.distance_to(building.position)
	if best == "":
		world.notify("Needs a Bulldozer: produce one at the Construction Center")
		return
	if not production.operational(selected): # An unattended construction site: the Bulldozer finishes it.
		world.player_units()[best]["build_queue"] = []
		world.queue_build(best,selected)
		world.notify("Bulldozer %s on its way to build" % best)
		return
	for side: Vector2 in [Vector2.DOWN,Vector2.LEFT,Vector2.RIGHT,Vector2.UP]:
		if world.forces.submit_move(best,building.position+side*Production.BUILD_REACH*0.5):
			world.player_units()[best]["build_queue"] = []
			world.player_units()[best]["repair_project"] = building.id
			world.notify("Bulldozer %s on its way to repair" % best)
			return
	world.notify("Bulldozer %s cannot reach the building" % best)

# Cancel a construction site (selected building not yet operational): full refund of Gold, munitions, and 20 workers.
func cancel_site() -> void:
	if selected == "" or production.operational(selected) or not production.buildings.has(selected):
		return
	var kind: String = production.buildings[selected].kind
	if not production.cancel_site(selected,world.economy,world.mining):
		return
	world.forces.set_world_buildings(world.all_buildings())
	if kind == "rail_station" and "rail_view" in world:
		world.rail_view.sync()
	world.notify("%s site cancelled and refunded" % Data.BUILDINGS[kind].name)
	selected = ""
	sync(0.0)

# ---------------------------------------------------------------- engineer works

# Line works the player draws from a start piece to an end piece, and what the hover asks for once a start is set.
const LINE_PROMPT := {"wall":"Click end to build","trench":"Click end to dig","road":"Release to build","minefield":"Release to lay"}

# A one-piece line faces the player's chosen way; a longer one runs along its row or column.
func _line_axis(cells: Array[Vector2i]) -> Vector2i:
	return work_facing if cells.size() == 1 else (Vector2i.RIGHT if cells[0].y == cells[-1].y else Vector2i.DOWN)

func _line_error(kind: String, cells: Array[Vector2i], axis: Vector2i) -> String:
	if kind == "wall":
		for cell in cells:
			if world.forces.field.structures.get(cell) == "wall": continue
			var error := _work_error("wall",Field.key_center(cell))
			if error != "": return error
	var error: String = world.forces.line_error(kind,cells,axis)
	if error == "" and world.economy.gold < world.forces.line_cost(kind,cells): return "Not enough Gold for this %s" % ("wall line" if kind == "wall" else kind)
	return error

# Fit placement to the actual visible model, including narrow wall/road strips.
func _model_bounds(model: Node3D) -> AABB:
	var bounds := AABB()
	var first := true
	for child in model.get_children():
		if not child is Node3D: continue
		var box: AABB = child.get_aabb() if child is MeshInstance3D else _model_bounds(child)
		if box.size == Vector3.ZERO: continue
		box = child.transform*box
		bounds = box if first else bounds.merge(box)
		first = false
	return bounds

func _fit_work_footprint() -> void:
	var bounds := _model_bounds(ghost_work)
	(ghost_footprint.mesh as PlaneMesh).size = Vector2(maxf(0.5,bounds.size.x),maxf(0.5,bounds.size.z))
	ghost_footprint.position = Vector3(bounds.get_center().x,0.2,bounds.get_center().z)

func _wall_ghost(cells: Array[Vector2i], axis: Vector2i, kind := "wall") -> void:
	if _wall_shape == [cells,axis,kind]: return
	_wall_shape = [cells.duplicate(),axis,kind]
	if ghost_work != null:
		ghost.remove_child(ghost_work)
		ghost_work.queue_free()
	ghost_work = Node3D.new()
	ghost.add_child(ghost_work)
	var planned := {}
	if kind == "road":
		for c: Vector2i in world.forces.field.road_cells:
			planned[c] = true
		for c: Vector2i in cells:
			planned[c] = true
	elif kind == "minefield":
		for c: Vector2i in world.forces.field.structures:
			if world.forces.field.structures[c] == "minefield":
				planned[c] = true
		for c: Vector2i in world.forces.work_sites:
			if world.forces.work_sites[c].kind == "minefield" and work_nodes.has(c): # Hidden enemy sites have no node.
				planned[c] = true
		for c: Vector2i in cells:
			planned[c] = true
	elif kind == "trench":
		for c: Vector2i in world.forces.field.structures:
			if world.forces.field.structures[c] == "trench": planned[c] = true
		for c: Vector2i in world.forces.work_sites:
			if world.forces.work_sites[c].kind == "trench": planned[c] = true
		for c: Vector2i in cells:
			planned[c] = true
	var ghost_wall_masks := {}
	if kind == "wall":
		var existing := {}
		for c: Vector2i in world.forces.field.structures:
			if world.forces.field.structures[c] == "wall":
				existing[c] = world.forces.wall_axes.get(c,Vector2i.RIGHT)
		for c: Vector2i in world.forces.work_sites:
			if world.forces.work_sites[c].kind == "wall":
				existing[c] = world.forces.work_sites[c].get("axis",Vector2i.RIGHT)
		var ghost_walls := {}
		for c: Vector2i in cells:
			ghost_walls[c] = axis
		ghost_wall_masks = _wall_post_masks(ghost_walls,_wall_vertices(existing))
	var poses: Dictionary = world.forces.line_poses(cells)
	var origin: Vector3 = world.ground(Field.key_center(cells[0]))
	for cell in cells:
		var opts := {}
		if kind == "wall": opts = {"post_mask":int(ghost_wall_masks.get(cell,3))}
		elif kind == "minefield": opts = {"open_mask":_road_open_mask(cell,planned),"cell":cell}
		var model := _road_model(Field.key_center(cell),cell,_road_open_mask(cell,planned)) if kind == "road" else _work_model(kind,opts)
		model.position = world.ground(Field.key_center(cell))-origin
		model.rotation.y = 0.0 if kind == "road" else (PI*0.5 if axis == Vector2i.DOWN else 0.0)
		if kind == "trench":
			var module: Array = DefensiveModels.trench_module(15 ^ _road_open_mask(cell,planned),axis)
			model.free()
			model = _work_model(kind,{"module":module[0]})
			model.position = world.ground(Field.key_center(cell))-origin
			model.rotation.y = PI*0.5*module[1]
		_tint(model,GHOST_GREY)
		if poses.has(cell): model = _posed_model(kind,cell,poses[cell],model,origin)
		ghost_work.add_child(model)
	_fit_work_footprint()

func _cell_rect(point: Vector2, kind := "") -> Rect2:
	if Field.is_fine_kind(kind):
		return Rect2(Field.key_center(Field.fine_key(point))-Vector2.ONE*Field.FINE*0.5,Vector2.ONE*Field.FINE)
	return Rect2(Vector2(Field.cell_at(point)*Field.CELL_SIZE),Vector2.ONE*Field.CELL_SIZE)

# Tooltip lines for the linear works: how to draw a line and rotate a single piece.
func _work_tip(kind: String) -> String:
	match kind:
		"wall": return "\nClick a start, then an end (or hold Ctrl and drag): the wall runs straight in 5 m pieces. Hold Ctrl and keep clicking or dragging to queue more. Press R to rotate a single piece (E-W / N-S)."
		"trench": return "\nClick to dig one 5 m piece. Hold Ctrl and drag for a length, or keep Ctrl-clicking to queue more. Press R to rotate a single piece (E-W / N-S)."
		"minefield": return "\nClick to lay one 5 m piece. Hold Ctrl and drag for a line, or keep Ctrl-clicking to queue more."
		"road": return "
Any dry ground takes a road: click one 5 m piece, or hold Ctrl and drag a straight line. Woods take twice and mountains three times as long; a mountain road starts from open ground or another road."
		"bunker": return "\nHold Ctrl and keep clicking to queue more bunkers."
	return ""

# Gold and seconds for one placement: a 5 m piece for walls, trenches and minefields.
func work_cost(kind: String) -> float:
	return Production.work_cost(kind)

func work_seconds(kind: String) -> float:
	return Production.work_seconds(kind)

func _price(kind: String) -> String:
	return "%sg · %ss%s" % [String.num(work_cost(kind),1).trim_suffix(".0"),String.num(work_seconds(kind),1).trim_suffix(".0"),"\nper 5 m" if Field.is_fine_kind(kind) else ""]

func _building_rect(kind: String, at: Vector2, axis := Vector2i.DOWN) -> Rect2:
	return Production.footprint_rect(kind,at,axis)

# Empty when a new work site may go at `point` (simulation rules plus buildings).
func _work_error(kind: String, point: Vector2) -> String:
	var site: Dictionary = world.forces.work_site_at(point)
	if not site.is_empty() and site.kind == kind:
		return "" # Rejoining an unfinished site.
	var error: String = world.forces.work_error(kind,point)
	if error != "":
		return error
	for building: Dictionary in world.all_buildings().values():
		if _building_rect(building.kind,building.position,building.get("axis",Vector2i.DOWN)).intersects(_cell_rect(point,kind)):
			return "Too close to the %s" % Data.BUILDINGS[building.kind].name
	return ""

# Empty when a building at `at` overlaps no engineer work or work site.
func _works_under(kind: String, at: Vector2) -> String:
	var rect := _building_rect(kind,at,work_facing if kind == placing else Vector2i.DOWN)
	for cell: Vector2i in world.forces.field.structures.keys()+world.forces.work_sites.keys():
		var span: float = Field.FINE if Field.is_fine(cell) else float(Field.CELL_SIZE)
		if rect.intersects(Rect2(Field.key_center(cell)-Vector2.ONE*span*0.5,Vector2.ONE*span)):
			return "Engineer works in the way"
	return ""

# Left click while carrying a work: the selected engineer goes to build it.
func _try_place_work(target: Vector2, queued := false) -> bool:
	var kind := placing
	var work: Dictionary = Data.WORKS[kind]
	var site: Dictionary = world.forces.work_site_at(target)
	var joining: bool = not site.is_empty() and site.kind == kind
	var error := _work_error(kind,target)
	if error == "" and not joining and world.economy.gold < work_cost(kind):
		error = "Needs %dg for a %s" % [ceili(work_cost(kind)),work.name.to_lower()]
	if error == "":
		error = world.forces.order_work(world.selected_id,kind,target,work_facing,queued)
	if error != "":
		world.notify(error)
		return false
	if not joining:
		world.economy.spend(work_cost(kind))
	world.notify("%s %s: %s %s" % [work.name,"resumed" if joining else ("queued" if queued else "started"),world.selected_id,"· Ctrl+click for more, right-click or Esc to stop" if queued else "on its way"])
	if queued: # Ctrl keeps the work in hand for the next one.
		sync(0.0)
		hover(world.get_viewport().get_mouse_position())
		return true
	placing = ""
	ghost.visible = false
	sync(0.0)
	return true

# Ctrl + drag lays a straight line of pieces; Ctrl + click (no drag) queues one piece. Either keeps the work in hand.
const DRAG_PIXELS := 8.0
var drag_line := false
var drag_from := Vector2.ZERO

func lines_by_drag() -> bool:
	return placing in ["wall","trench","minefield","road"]

func begin_drag(screen: Vector2) -> void:
	var target: Variant = world.screen_to_theatre(screen)
	if target == null or not lines_by_drag():
		return
	wall_anchor = Field.fine_key(target)
	drag_line = true
	drag_from = screen
	_wall_shape.clear()
	hover(screen)

func finish_drag(screen: Vector2) -> void:
	if not drag_line:
		return
	drag_line = false
	var anchor: Vector2i = wall_anchor
	wall_anchor = null
	_wall_shape.clear()
	var target: Variant = world.screen_to_theatre(screen)
	if target == null or not lines_by_drag():
		hover(screen)
		return
	var finish := Field.fine_key(target) if drag_from.distance_to(screen) > DRAG_PIXELS else anchor
	var cells: Array[Vector2i] = world.forces.wall_cells(anchor,finish)
	var error := _line_error(placing,cells,_line_axis(cells)) if placing in LINE_PROMPT else ""
	if error == "" and placing in LINE_PROMPT: error = world.forces.order_line(placing,world.selected_id,anchor,finish,world.economy,work_facing,true)
	if error != "":
		world.notify(error)
	else:
		world.notify("%s queued · %d pieces · Ctrl+drag or Ctrl+click for more, right-click or Esc to stop" % [Data.WORKS[placing].name,cells.size()])
		world._sync_units(0.0)
	hover(screen)

func _box(parent: Node3D, size: Vector3, at: Vector3, color: Color) -> void:
	var box := MeshInstance3D.new()
	var mesh := BoxMesh.new()
	mesh.size = size
	box.mesh = mesh
	box.position = at
	box.material_override = world._flat(color)
	parent.add_child(box)

const ROAD_BED_TEX = preload("res://assets/models/terrain/road_kit/road_gravel_bed.png")
const ROAD_SHOULDER_TEX = preload("res://assets/models/terrain/road_kit/road_shoulder_dirt.png")
const ROAD_POST_SCENE = preload("res://assets/models/terrain/road_kit/road_marker_post.glb")
const ROAD_KERB_SCENE = preload("res://assets/models/terrain/road_kit/road_kerb_stones.glb")
const ROAD_GABION_SCENE = preload("res://assets/models/terrain/road_kit/road_gabion_2_5m.glb")
const ROAD_SIDES := [Vector2i.LEFT,Vector2i.RIGHT,Vector2i.UP,Vector2i.DOWN]
static var _road_materials := {}

static func _road_material(layer_key: String) -> StandardMaterial3D:
	if not _road_materials.has(layer_key):
		var material := StandardMaterial3D.new()
		material.albedo_texture = ROAD_BED_TEX if layer_key == "bed" else ROAD_SHOULDER_TEX
		material.roughness = 0.97
		material.cull_mode = BaseMaterial3D.CULL_DISABLED
		_road_materials[layer_key] = material
	return _road_materials[layer_key]

static func _road_open_mask(cell: Vector2i, occupied: Dictionary) -> int:
	var mask := 0
	for idx in ROAD_SIDES.size():
		if not occupied.has(cell+ROAD_SIDES[idx]):
			mask |= 1 << idx
	return mask

static func _wall_endpoint(cell: Vector2i, axis: Vector2i, sign_x: int) -> Vector2i:
	var dir := axis if axis == Vector2i.RIGHT else -axis
	return cell*2+dir*sign_x

static func _wall_vertices(wall_axes_map: Dictionary) -> Dictionary:
	var vertices := {}
	for cell: Vector2i in wall_axes_map:
		var axis: Vector2i = wall_axes_map[cell]
		for sign_x: int in [-1,1]:
			vertices[_wall_endpoint(cell,axis,sign_x)] = true
	return vertices

static func _wall_post_masks(wall_axes_map: Dictionary, locked_vertices := {}) -> Dictionary:
	var owners := {}
	var sorted_cells := wall_axes_map.keys()
	sorted_cells.sort_custom(func(a: Vector2i, b: Vector2i) -> bool:
		return a.y < b.y if a.y != b.y else a.x < b.x)
	for cell: Vector2i in sorted_cells:
		var axis: Vector2i = wall_axes_map[cell]
		for sign_x: int in [-1,1]:
			var vertex := _wall_endpoint(cell,axis,sign_x)
			if locked_vertices.has(vertex) or owners.has(vertex): continue
			owners[vertex] = cell
	var masks := {}
	for cell: Vector2i in sorted_cells:
		var axis: Vector2i = wall_axes_map[cell]
		var mask := 0
		if owners.get(_wall_endpoint(cell,axis,-1)) == cell: mask |= 1
		if owners.get(_wall_endpoint(cell,axis,1)) == cell: mask |= 2
		masks[cell] = mask
	return masks

func _road_ground_m(point_m: Vector2) -> float:
	return world.ground(point_m/World.METRES_PER_UNIT).y

func _add_road_prop(scene: PackedScene, at_m: Vector2, outward: Vector2, height_y: float, origin: Vector3, parent: Node3D, prop_kind: String) -> void:
	var node: Node3D = scene.instantiate()
	node.set_meta("road_prop",prop_kind)
	node.position = Vector3(at_m.x-origin.x,height_y-origin.y,at_m.y-origin.z)
	node.rotation.y = atan2(-outward.x,-outward.y)
	parent.add_child(node)

# A mountain road piece that follows the slope: a graded gravel bed over a darker soil shoulder,
# using continuous world-space UVs (5 m period) plus open-edge gabions, kerbs, and alternate posts.
func _road_model(center: Vector2, cell := Vector2i.ZERO, open_mask := 15, heading := Vector2.RIGHT, length := 5.0) -> Node3D:
	var root := Node3D.new()
	root.name = "Defense_road"
	var origin: Vector3 = world.ground(center)
	var origin_xz := Vector2(origin.x,origin.z)
	for layer: Array in [[7.0,0.08,"shoulder"],[5.0,0.16,"bed"]]:
		var size: float = layer[0]
		var tool := SurfaceTool.new()
		tool.begin(Mesh.PRIMITIVE_TRIANGLES)
		var steps := 4
		for iz in steps+1:
			for ix in steps+1:
				# A turned piece overlaps its neighbours a little so the joints stay closed.
				var run := size if heading == Vector2.RIGHT else length+0.4
				var flat := heading*(float(ix)/steps-0.5)*run-heading.orthogonal()*(float(iz)/steps-0.5)*size
				var at := Vector3(flat.x,0.0,flat.y)
				var point := center+Vector2(at.x,at.z)/World.METRES_PER_UNIT
				at.y = world.ground(point).y-origin.y+layer[1]
				tool.set_uv((origin_xz+Vector2(at.x,at.z))/5.0)
				tool.add_vertex(at)
		for iz in steps:
			for ix in steps:
				var a := iz*(steps+1)+ix
				for index: int in [a,a+1,a+steps+1,a+1,a+steps+2,a+steps+1]:
					tool.add_index(index)
		tool.generate_normals()
		var node := MeshInstance3D.new()
		node.name = "RoadShoulder" if layer[2] == "shoulder" else "RoadBed"
		node.mesh = tool.commit()
		node.material_override = _road_material(layer[2])
		node.set_meta("detail","RoadBed")
		root.add_child(node)
	for idx in ROAD_SIDES.size():
		if (open_mask & (1 << idx)) == 0:
			continue
		var n := Vector2(ROAD_SIDES[idx])
		var edge := origin_xz+n*2.5
		var along := Vector2(-n.y,n.x)
		var downhill := _road_ground_m(edge+n*3.0) < _road_ground_m(edge)-0.4
		if downhill:
			for s in [-1.25,1.25]:
				var at: Vector2 = edge+along*s
				_add_road_prop(ROAD_GABION_SCENE,at,n,_road_ground_m(at)+0.16,origin,root,"gabion")
		else:
			for s in [-1.6,1.6]:
				var at: Vector2 = edge+n*0.4+along*s
				_add_road_prop(ROAD_KERB_SCENE,at,n,_road_ground_m(at),origin,root,"kerb")
		if (absi(cell.x)+absi(cell.y)+idx) % 2 == 0:
			var post_at := edge+n*0.9
			_add_road_prop(ROAD_POST_SCENE,post_at,n,_road_ground_m(post_at),origin,root,"post")
	return root

# A piece of an angled line in the placement ghost: `flat` is the model built for the cell, replaced here; the
# result sits relative to `origin`.
func _posed_model(kind: String, cell: Vector2i, pose: Dictionary, flat: Node3D, origin: Vector3) -> Node3D:
	flat.free()
	var model := _pose_work(kind,cell,pose)
	model.position = world.ground(pose.at)-origin
	_tint(model,GHOST_GREY)
	return model

# The straight module turned and stretched onto the dragged line.
func _pose_work(kind: String, cell: Vector2i, pose: Dictionary) -> Node3D:
	if kind == "road": # Draped on the ground, so it is built already turned.
		return _road_model(pose.at,cell,0,Vector2.from_angle(pose.angle),pose.length)
	var options := {}
	if kind == "wall": options = {"post_mask":3 if pose.end else 1}
	elif kind == "minefield": options = {"open_mask":_road_open_mask(Vector2i.ZERO,{Vector2i.LEFT:true,Vector2i.RIGHT:true}),"cell":cell}
	elif kind == "trench": options = {"module":"straight"}
	var model := _work_model(kind,options)
	model.rotation.y = -float(pose.angle)
	model.scale.x = float(pose.length)/5.0
	return model

# Work models use a cell-centred origin; defensive models live in one shared helper.
func _work_model(kind: String, options := {}) -> Node3D:
	if kind in ["wall","minefield","trench","dug_in","road"]:
		return DefensiveModels.make(kind,5.0 if Field.is_fine_kind(kind) else (24.0 if kind == "dug_in" else CELL_METRES),options)
	var root := Node3D.new()
	var half := CELL_METRES*0.5
	match kind:
		"bunker": # Dug-in model: front slits face -Z, no PI turn.
			var bunker: Node3D = BUNKER_SCENE.instantiate()
			bunker.scale = Vector3.ONE*DefensiveModels.OCCUPANT_SCALE
			root.add_child(bunker)
		"road": # A graded gravel bed with a kerb of stones along both sides.
			_box(root,Vector3(8.0,0.3,CELL_METRES),Vector3(0,0.1,0),Color("#8f8672"))
			for side in [-1.0,1.0]:
				for i in 6:
					_box(root,Vector3(0.6,0.3,1.2),Vector3(side*4.0,0.25,-half+CELL_METRES*(i+0.5)/6.0),Color("#6c675b"))
	return root

func _tint(model: Node3D, color: Color) -> void:
	var material := StandardMaterial3D.new()
	material.albedo_color = color
	material.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	material.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	for child in model.find_children("*","MeshInstance3D",true,false):
		child.material_override = material

# Finished works keep their colours; sites are grey and rise with their progress.
const RoadCut = preload("res://world/road_cut.gd")
var road_cut: RoadCut

const TerrainOpenings = preload("res://world/terrain_openings.gd")
const TrenchNetwork = preload("res://world/trench_network.gd")
var trench_net := TrenchNetwork.new()
const DefensiveModels = preload("res://world/defensive_models.gd")
const BUNKER_SCENE = preload("res://assets/models/defenses/dug_in_bunker.glb")
const BUNKER_HALF := 7.5*DefensiveModels.OCCUPANT_SCALE # Metres: the model's scaled 15 m earth apron fills this opening.
var openings: TerrainOpenings

# Defensive works are selectable (user, 2026-11-25). The AA battery is a building and already was.
const SELECTABLE_WORKS := ["wall","trench","bunker","minefield","bridge"]
const GARRISON_MARKERS := ["BK_FireLeft","BK_FireRight","BK_WalkCentre"] # Three figures stand for the company inside.
var selected_work: Variant = null # Field cell of the selected defensive work.
var work_ring: MeshInstance3D

func work_selected() -> bool:
	return selected_work != null and work_nodes.has(selected_work) and selected == "" and world.selected_id == ""

# Field cell of the defensive work whose ground footprint is under the cursor, or null.
func pick_work(screen: Vector2) -> Variant:
	var point: Variant = world.screen_to_theatre(screen)
	if point == null: return null
	var best: Variant = null
	var best_distance := INF
	for cell: Vector2i in work_nodes:
		var kind: String = work_nodes[cell].kind
		if kind not in SELECTABLE_WORKS: continue
		var offset: Vector2 = (World.to_metres(point)-World.to_metres(work_nodes[cell].center)).abs()
		var half := BUNKER_HALF if kind == "bunker" else 2.5
		var distance := maxf(offset.x,offset.y)
		if distance > half:
			# A tall wall's face, or a piece only a few pixels wide: match it on screen, behind any direct hit.
			var top: Vector3 = world.ground(work_nodes[cell].center,2.0 if kind == "wall" else 0.2)
			if world.camera.is_position_behind(top) or world.camera.unproject_position(top).distance_to(screen) > 14.0: continue
			distance = half
		if distance < best_distance:
			best = cell
			best_distance = distance
	return best

# Cell of the finished bunker this company is drawn inside, or null. The rules cover a wider field cell; only a
# company standing on the pad is moved into the model.
func bunker_of(unit: Dictionary) -> Variant:
	if unit.get("kind","") != "rifle" or unit.get("destination") != null: return null
	var cell: Vector2i = Field.cell_at(unit.position)
	if not work_nodes.has(cell) or work_nodes[cell].kind != "bunker" or work_nodes[cell].site: return null
	var offset: Vector2 = (World.to_metres(unit.position)-World.to_metres(work_nodes[cell].center)).abs()
	if maxf(offset.x,offset.y) > BUNKER_HALF or world.forces.cover_of(unit) != "Bunker": return null
	return cell

func demolish_work() -> void:
	if not work_selected(): return
	var kind: String = work_nodes[selected_work].kind
	var error: String = world.forces.demolish(selected_work)
	world.notify(error if error != "" else "%s demolished" % work_name(kind))
	world._sync_units(0.0)

func work_name(kind: String) -> String:
	return "Bridge" if kind == "bridge" else String(Data.WORKS[kind].name)

# Which way a bridge runs: along its own span, or across the trench it covers.
func _bridge_east_west(cell: Vector2i, trenches: Dictionary) -> bool:
	var bridges: Dictionary = world.forces.field.bridge_cells
	if trenches.has(cell): return not (trenches.has(cell+Vector2i.LEFT) or trenches.has(cell+Vector2i.RIGHT))
	return bridges.get(cell+Vector2i.LEFT,0) == bridges[cell] or bridges.get(cell+Vector2i.RIGHT,0) == bridges[cell]

func _bridge_mask(cell: Vector2i, trenches: Dictionary) -> int:
	return (1 if _bridge_east_west(cell,trenches) else 0)+(2*(15 ^ _road_open_mask(cell,trenches)) if trenches.has(cell) else 0)

const BRIDGE_DECK_SCENE = preload("res://assets/models/defenses/bridge_deck_5m.glb")
const BRIDGE_RAMP_SCENE = preload("res://assets/models/defenses/bridge_ramp_5m.glb") # Falls toward its +X end.
const BRIDGE_DECK_TOP := 0.65
const BRIDGE_RAMP_FOOT := 0.07
const BRIDGE_PIECE := 5.0 # Metres.

# A river span runs straight from one bank's height to the other's; the bed below it can be metres lower.
# Returns {} for a bridge over a trench, which sits on its own ground.
func _bridge_span(cell: Vector2i) -> Dictionary:
	var bridges: Dictionary = world.forces.field.bridge_cells
	if world.forces.field.structures.get(cell,"") == "trench": return {}
	var id: int = bridges[cell]
	var step := Vector2i.RIGHT if bridges.get(cell+Vector2i.LEFT,0) == id or bridges.get(cell+Vector2i.RIGHT,0) == id else Vector2i.DOWN
	var first := cell
	var last := cell
	while bridges.get(first-step,0) == id: first -= step
	while bridges.get(last+step,0) == id: last += step
	return _span_between(first,last,step)

func _span_between(first: Vector2i, last: Vector2i, step: Vector2i) -> Dictionary:
	var along := Vector2(step)
	var a := World.to_metres(Field.key_center(first))-along*BRIDGE_PIECE*0.5
	var b := World.to_metres(Field.key_center(last))+along*BRIDGE_PIECE*0.5
	return {"first":first,"last":last,"start":a,"along":along,"length":a.distance_to(b),"from":world.height_at(a),"to":world.height_at(b)}

# Height of the deck surface under a point (metres), or null where there is no bridge.
func deck_height(point: Vector2) -> Variant:
	var cell := Field.fine_key(World.from_metres(point))
	if world.Map.enabled or not world.forces.field.bridge_cells.has(cell): return null
	var span := _bridge_span(cell)
	if span.is_empty(): return world.height_at(point)+BRIDGE_DECK_TOP
	var d: float = clampf((point-span.start).dot(span.along),0.0,span.length)
	var from_end: float = minf(d,span.length-d)
	var top := lerpf(BRIDGE_RAMP_FOOT,BRIDGE_DECK_TOP,clampf(from_end/BRIDGE_PIECE,0.0,1.0))
	return lerpf(span.from,span.to,d/span.length)+top

# A deck module per piece with a ramp at each bank, or one deck across a trench channel.
func _bridge_model(cell: Vector2i, trenches: Dictionary) -> Node3D:
	var root := Node3D.new()
	root.name = "Bridge"
	var deck := _deck_model(cell,_bridge_span(cell),_bridge_east_west(cell,trenches))
	if trenches.has(cell): deck.scale.x = (TrenchNetwork.HALF+1.0)*2.0/BRIDGE_PIECE # Spans the network's wider channel.
	root.add_child(deck)
	return root

# One piece's deck or bank ramp, relative to the ground at its own centre.
func _deck_model(cell: Vector2i, span: Dictionary, east_west: bool) -> Node3D:
	var ramp: bool = not span.is_empty() and (cell == span.first or cell == span.last)
	var deck: Node3D = (BRIDGE_RAMP_SCENE if ramp else BRIDGE_DECK_SCENE).instantiate()
	deck.name = "Deck"
	deck.rotation.y = 0.0 if east_west else -PI*0.5 # Local +X points east or south.
	if not span.is_empty():
		var at := World.to_metres(Field.key_center(cell))
		var level := lerpf(span.from,span.to,(at-span.start).dot(span.along)/span.length)
		deck.position.y = level-world.height_at(at)
		var pitch := atan2(span.to-span.from,span.length)
		if ramp and cell == span.first:
			deck.rotation.y += PI # The ramp falls toward the near bank.
			pitch = -pitch
		deck.rotation.z = pitch
	return deck

# While the Breach order is armed: a grey bridge where a click at this point would build one.
const Breaching = preload("res://campaign/breaching.gd")
var breach_ghost: Node3D
var breach_ghost_cells: Array = []

func preview_breach(screen: Vector2) -> void:
	var unit: Dictionary = world.player_units().get(world.selected_id,{})
	var point: Variant = world.screen_to_theatre(screen)
	var task: Dictionary = {} if point == null or not unit.get("breacher",false) else Breaching.plan(world.forces,unit,point,breach_axis)
	if task.get("type","") not in ["river","trench"]:
		clear_breach_ghost()
		return
	var cells: Array = task.cells
	if cells == breach_ghost_cells: return
	clear_breach_ghost()
	breach_ghost_cells = cells.duplicate()
	breach_ghost = Node3D.new()
	breach_ghost.name = "BreachGhost"
	world.add_child(breach_ghost)
	var span := {}
	var east_west: bool
	if task.type == "river":
		var step: Vector2i = task.heading.abs()
		var forward: bool = task.heading == step
		span = _span_between(cells.front() if forward else cells.back(),cells.back() if forward else cells.front(),step)
		east_west = step == Vector2i.RIGHT
	else:
		var trenches: Dictionary = world.forces.field.structures
		east_west = not (trenches.get(cells[0]+Vector2i.LEFT,"") == "trench" or trenches.get(cells[0]+Vector2i.RIGHT,"") == "trench")
	for cell: Vector2i in cells:
		var piece := Node3D.new()
		piece.position = world.ground(Field.key_center(cell))
		piece.add_child(_deck_model(cell,span,east_west))
		_tint(piece,Color(0.72,0.74,0.72,0.55))
		breach_ghost.add_child(piece)

func clear_breach_ghost() -> void:
	breach_ghost_cells = []
	if breach_ghost != null:
		breach_ghost.queue_free()
		breach_ghost = null

func _trench_axis(cell: Vector2i, site: bool) -> Vector2i:
	if site: return world.forces.work_sites[cell].get("facing",Vector2i.RIGHT)
	return world.forces.wall_axes.get(cell,Vector2i.RIGHT)

# Trench infantry stand down in the deepened channel at their field size: two places to a 5 m piece, spreading along connected
# pieces. Places are claimed company by company, so friend and foe in one network do not overlap.
const TRENCH_FLOOR := -1.2*DefensiveModels.OCCUPANT_SCALE
const TRENCH_STEP := 0.55*DefensiveModels.OCCUPANT_SCALE # Firing ledge above the floor.
const TRENCH_SPREAD := 5 # Pieces walked from the company's own piece.
var trench_slots := {} # unit id -> Array of {"at": metres, "ports": connected sides}

func plan_trenches() -> void:
	trench_slots.clear()
	var forces = world.forces
	var structures: Dictionary = forces.field.structures
	var companies: Array = (forces._units.values()+forces._enemies.values()).filter(func(u: Dictionary) -> bool:
		return forces.in_trench(u))
	companies.sort_custom(func(a: Dictionary, b: Dictionary) -> bool: return a.id < b.id)
	var used := {}
	for unit: Dictionary in companies:
		var need: int = world.alive_members(unit)
		var slots := []
		if unit.get("destination") != null:
			trench_slots[unit.id] = _trench_file(unit,need)
			continue
		var queue: Array = [[Field.fine_key(unit.position),0]]
		var seen := {queue[0][0]:true}
		while not queue.is_empty() and slots.size() < need:
			var entry: Array = queue.pop_front()
			var cell: Vector2i = entry[0]
			var ports := 0
			for side in DefensiveModels.SIDE_NORMALS.size():
				var next: Vector2i = cell+DefensiveModels.SIDE_NORMALS[side]
				if structures.get(next,"") != "trench": continue
				ports |= 1 << side
				if not seen.has(next) and entry[1] < TRENCH_SPREAD:
					seen[next] = true
					queue.append([next,entry[1]+1])
			if used.has(cell): continue
			used[cell] = true
			var places: Array[Vector2] = []
			for side in DefensiveModels.SIDE_NORMALS.size():
				if ports & (1 << side): places.append(Vector2(DefensiveModels.SIDE_NORMALS[side])*1.3)
			if ports == 0:
				var along := Vector2(_trench_axis(cell,false))*0.45
				places.assign([-along,along])
			places.append(Vector2.ZERO)
			var centre := World.to_metres(Field.key_center(cell))
			var pose: Dictionary = forces.piece_poses.get(cell,{})
			if not pose.is_empty():
				centre = World.to_metres(pose.at)
				var along := Vector2.from_angle(pose.angle)*1.3
				places.assign([-along,along,Vector2.ZERO])
			for i in 2:
				if slots.size() < need: slots.append({"at":centre+places[i],"centre":centre,"ports":ports})
		if not slots.is_empty(): trench_slots[unit.id] = slots

# A company on the move in a trench files along the pieces ahead of it.
const TRENCH_FILE_M := 0.9*DefensiveModels.OCCUPANT_SCALE
func _trench_file(unit: Dictionary, need: int) -> Array:
	var path := PackedVector2Array([unit.position])
	path.append_array(unit.route)
	var slots := []
	var leg := 0
	var along := 0.0
	for i in need:
		while leg < path.size()-2 and along > path[leg].distance_to(path[leg+1]):
			along -= path[leg].distance_to(path[leg+1])
			leg += 1
		var spot: Vector2 = path[leg] if path.size() < 2 else path[leg].move_toward(path[leg+1],along)
		slots.append({"at":World.to_metres(spot),"centre":World.to_metres(Field.key_center(Field.fine_key(spot))),"ports":15})
		along += TRENCH_FILE_M/World.METRES_PER_UNIT
	return slots

# Who holds each bunker, by the cover rules: cell -> {"id","hostile"}. An enemy shows only while observed.
func bunker_occupants() -> Dictionary:
	var forces = world.forces
	var found := {}
	var friendly: Dictionary = world.player_units()
	for roster: Dictionary in [friendly,{} if world.player_side() == "red" else forces._enemies]:
		for id: String in roster:
			var unit: Dictionary = roster[id]
			if unit.get("kind","") != "rifle" or unit.get("destination") != null: continue
			var cell: Vector2i = Field.cell_at(unit.position)
			if found.has(cell) or forces.field.structures.get(cell,"") != "bunker" or forces.cover_of(unit) != "Bunker": continue
			var hostile: bool = not friendly.has(id)
			if hostile and not world.spectator_mode and not forces._visible.has(id): continue
			found[cell] = {"id":id,"hostile":hostile}
	return found

func trench_or_bunker_drawn(id: String) -> bool:
	var unit: Dictionary = world.player_units().get(id,{})
	return trench_slots.has(id) or (not unit.is_empty() and bunker_of(unit) != null)

# A tag over every occupied bunker, readable at any zoom.
func _sync_occupancy_tags() -> void:
	var held := bunker_occupants()
	for cell: Vector2i in work_nodes:
		var view: Dictionary = work_nodes[cell]
		if view.kind != "bunker" or view.site: continue
		var label: Label3D = view.label
		label.visible = held.has(cell)
		if not label.visible: continue
		var hostile: bool = held[cell].hostile
		var text: String = ("✕ RED IN BUNKER" if hostile else "▮ BLUE IN BUNKER") if world.spectator_mode \
			else ("✕ ENEMY IN BUNKER" if hostile else "▮ FRIENDLY IN BUNKER")
		var color: Color = (world.RED if hostile or world.player_side() == "red" else world.BLUE).lightened(0.45)
		if label.text != text: label.text = text
		if label.font_size != 32: label.font_size = 32
		if label.modulate != color: label.modulate = color

func _sync_work_selection() -> void:
	if selected_work != null and not work_selected(): selected_work = null
	for cell: Vector2i in work_nodes:
		if work_nodes[cell].kind == "bunker" and not work_nodes[cell].site:
			var roof: Node3D = work_nodes[cell].root.find_child("BK_Roof",true,false)
			if roof != null: roof.visible = cell != selected_work
	if work_ring == null:
		work_ring = MeshInstance3D.new()
		work_ring.mesh = TorusMesh.new()
		work_ring.material_override = world._flat(world.SELECTED)
		world.add_child(work_ring)
	work_ring.visible = selected_work != null
	if selected_work == null: return
	var radius: float = BUNKER_HALF+3.5 if work_nodes[selected_work].kind == "bunker" else TrenchNetwork.HALF+0.5
	var torus: TorusMesh = work_ring.mesh
	if torus.inner_radius != radius:
		torus.outer_radius = radius+0.35
		torus.inner_radius = radius
	work_ring.position = world.ground(work_nodes[selected_work].center,0.2)

func rebuild_selected_rail() -> void:
	if selected_rail == "":
		return
	var sec: Dictionary = world.forces.rail.sections.get(selected_rail,{})
	var builder_id := _rail_builder(Rail.section_center(sec) if not sec.is_empty() else Vector2.INF)
	if builder_id == "":
		world.notify("Needs a Bulldozer to rebuild rail")
		return
	var err: String = world.forces.order_rebuild_rail(builder_id,selected_rail,world.economy)
	if err != "":
		world.notify(err)
		return
	world.notify("Bulldozer %s rebuilding rail section %s" % [builder_id,selected_rail])
	world.rail_view.sync()
	world._sync_units(0.0)

func demolish_selected_rail() -> void:
	var error: String = world.forces.rail.demolish(selected_rail,world.player_side())
	if error != "":
		world.notify(error)
		return
	world.notify("Track section %s demolished" % selected_rail)
	selected_rail = ""
	world.rail_view.sync()
	refresh()

func _update_rail() -> void:
	var sec: Dictionary = world.forces.rail.sections.get(selected_rail,{})
	if sec.is_empty():
		return
	title.text = "Rail Section (%s)" % selected_rail
	var state := str(sec.get("state",""))
	var hp := roundi(float(sec.get("hp",0.0)))
	var max_hp := roundi(float(sec.get("max_hp",Rail.section_health())))
	var len_m := roundi(float(sec.get("length_m",Rail.SECTION_LENGTH_M)))
	match state:
		"site":
			detail.text = "Under construction · %dm\n%ds left" % [len_m,ceili(float(sec.get("remaining",0.0)))]
		"destroyed":
			detail.text = "Destroyed · %dm · 0/%d HP" % [len_m,max_hp]
			detail.tooltip_text = "Send a Bulldozer to rebuild."
		_:
			detail.text = "Operational · %dm\nHP %d / %d" % [len_m,hp,max_hp]
			detail.tooltip_text = "Damaged intact rail cannot be repaired."
	if drone_buttons.has("rebuild"):
		var builder_id := _rail_builder(Rail.section_center(sec))
		var pay_econ: Variant = world.economy if builder_id == "" or not world.player_units().has(builder_id) else world.forces.unit_economy(world.player_units()[builder_id],world.economy)
		var err: String = "Needs a Bulldozer" if builder_id == "" else str(world.forces.rail.rebuild_error(selected_rail,pay_econ))
		var btn: Button = drone_buttons["rebuild"]
		btn.text = "Rebuild\n%dg + %d Steel" % [roundi(Rail.section_cost_gold()),Rail.section_cost_steel()]
		btn.disabled = err != ""
		btn.tooltip_text = err if err != "" else "Send Bulldozer %s to rebuild this destroyed 25 m section (%ds). Surviving damaged sections cannot be repaired." % [builder_id,roundi(Rail.section_seconds())]
	if drone_buttons.has("demolish_track"):
		var error: String = world.forces.rail.demolish_error(selected_rail,world.player_side())
		var button: Button = drone_buttons["demolish_track"]
		button.text = "Demolish\nno refund"
		button.disabled = error != ""
		button.tooltip_text = error if error != "" else "Pull up this track section at once. Nothing is refunded."

func _update_work() -> void:
	var view: Dictionary = work_nodes[selected_work]
	title.text = work_name(view.kind)
	var error: String = world.forces.demolish_error(selected_work)
	var button: Button = drone_buttons["demolish"]
	button.text = "Demolish site\nno refund" if view.site else "Demolish\nno refund"
	button.disabled = error != ""
	button.tooltip_text = error if error != "" else "Remove this at once. Nothing is refunded."
	if view.site:
		var site: Dictionary = world.forces.work_sites.get(selected_work,{})
		detail.text = "Under construction · %ds left%s" % [ceili(site.get("remaining",0.0)),"" if site.get("attended",false) else " - waiting for an engineer"]
		return
	detail.text = "Finished" if error == "" else error
	if view.kind == "bunker" and not error.begins_with("Enemy"):
		var held: Dictionary = bunker_occupants().get(selected_work,{})
		if held.is_empty() or held.hostile:
			detail.text = "No friendly company inside"
		else:
			detail.text = "Occupied by %s" % held.id
			if trench_or_bunker_drawn(held.id): detail.tooltip_text = "Click a soldier to select it."
		if error != "": detail.text += "\n"+error
	if view.kind == "bunker": # A builder standing beside a damaged friendly bunker repairs it.
		detail.text += "\nHealth %d / %d" % [ceili(float(world.forces.bunker_hp.get(selected_work,world.forces.BUNKER_HP))),roundi(world.forces.BUNKER_HP)]


func _exit_tree() -> void:
	if road_cut != null and is_instance_valid(road_cut.terrain): road_cut.restore_all() # The terrain resource outlives this world.
	if openings != null and is_instance_valid(openings.terrain): openings.apply(PackedVector4Array())

# Finished road pieces and bunker pads are cut into the slope; ones that no longer exist give their ground back.
# Finished bunkers also open the surface over their footprint. Returns true when the heights changed, so the road
# surfaces can be rebuilt on them.
func _cut_ground() -> bool:
	# The two-site map opens its ground but never regrades it: its heights are the simulation's own.
	var target = world.map_view.ground_material if world.Map.enabled else world.terrain
	if target == null: return false
	if openings == null or not is_instance_valid(openings.terrain) or openings.terrain != target:
		openings = TerrainOpenings.new(target)
		trench_net.clear() # New ground: redraw the network on it.
	if not world.Map.enabled and road_cut == null:
		road_cut = RoadCut.new(world.terrain)
	var field = world.forces.field
	var wanted := {} # key -> [centre in metres, half side]
	var holes := PackedVector4Array()
	for key: Vector2i in field.road_cells:
		if field.paved_cells.has(key): continue
		var east_west: bool = field.road_cells.has(key+Vector2i.LEFT) or field.road_cells.has(key+Vector2i.RIGHT)
		var north_south: bool = field.road_cells.has(key+Vector2i.UP) or field.road_cells.has(key+Vector2i.DOWN)
		var axis := Vector2i.ZERO if east_west == north_south else (Vector2i.RIGHT if east_west else Vector2i.DOWN)
		wanted[key] = [World.to_metres(Field.key_center(key)),RoadCut.HALF,axis]
	for key: Vector2i in field.structures:
		if field.structures[key] == "trench":
			var piece := World.to_metres(Field.key_center(key))
			wanted[key] = [piece,2.5+world.terrain.vertex_spacing,Vector2i.ZERO]
		if field.structures[key] != "bunker": continue
		var at := World.to_metres(field.structure_position(key))
		# One vertex wider than the pad, so the ground is level right up to the opening's edge.
		wanted[key] = [at,BUNKER_HALF+world.terrain.vertex_spacing,Vector2i.ZERO]
		holes.append(Vector4(at.x,at.y,BUNKER_HALF,0.0))
	var bridges: Array[Vector3] = []
	for key: Vector2i in field.bridge_cells:
		if field.structures.get(key,"") != "trench": continue
		var deck := World.to_metres(Field.key_center(key))
		var trench_runs_east_west: bool = field.structures.get(key+Vector2i.LEFT,"") == "trench" or field.structures.get(key+Vector2i.RIGHT,"") == "trench"
		bridges.append(Vector3(deck.x,deck.y,0.0 if trench_runs_east_west else 1.0)) # The deck crosses the channel.
	trench_net.plan(field.structures,world.forces.piece_poses,world.forces.wall_axes,bridges)
	if world.Map.enabled:
		openings.apply(holes,trench_net.cells())
		trench_net.sync(world,world.height_at)
		return false
	var changed := false
	for key: Vector2i in road_cut.pieces.keys():
		if not wanted.has(key) or road_cut.pieces[key] != wanted[key][0] or road_cut.axes[key] != wanted[key][2]:
			road_cut.remove(key)
			changed = true
	for key: Vector2i in wanted:
		if not road_cut.has_piece(key):
			road_cut.cut(key,wanted[key][0],wanted[key][1],wanted[key][2])
			changed = true
	if changed:
		for house in world.buildings: house.seat(world.height_at)
	openings.apply(holes,trench_net.cells())
	trench_net.sync(world,world.height_at) # After the cuts, so it sits on the levelled ground.
	return changed

# Graded ground around each building.
var pad_nodes := {} # building key -> MeshInstance3D
var pad_material: ShaderMaterial
const PAD_MARGIN_M := 6.0 # Apron beyond the building (user, 2026-11-26: smaller and square; no longer the no-build radius).
const PAD_STEP_M := 4.0

func _sync_pads() -> void:
	var present := {}
	for owner in [production]+production.neighbours:
		for building: Dictionary in owner.buildings.values():
			var key := str([building.id,building.position])
			present[key] = true
			if not pad_nodes.has(key): pad_nodes[key] = _pad(building)
	for key: String in pad_nodes.keys():
		if not present.has(key):
			pad_nodes[key].queue_free()
			pad_nodes.erase(key)

# The apron's ground rectangle in metres: a square round the building, or the station's own long footprint.
func pad_rect_m(building: Dictionary) -> Rect2:
	if building.kind == "rail_station":
		var station := Rail.station_rect(building.position,building.get("axis",Vector2i.DOWN))
		return Rect2(World.to_metres(station.position),World.to_metres(station.size)).grow(PAD_MARGIN_M*0.5)
	var size: Vector3 = Data.BUILDINGS[building.kind].size
	var side := maxf(size.x,size.z)+PAD_MARGIN_M*2.0
	var pad := Rect2(World.to_metres(building.position)-Vector2.ONE*side*0.5,Vector2.ONE*side)
	if building.kind == "air_factory": # The airfield apron is part of the pad.
		var field := Data.airfield_rect(building.position)
		pad = pad.merge(Rect2(World.to_metres(field.position),World.to_metres(field.size)))
	return pad

func _pad(building: Dictionary) -> MeshInstance3D:
	if pad_material == null:
		pad_material = ShaderMaterial.new()
		pad_material.shader = preload("res://world/building_pad.gdshader")
		pad_material.set_shader_parameter("earth",preload("res://assets/third_party/ambientcg/ground054_alb_ht.png"))
	var surface := SurfaceTool.new()
	surface.begin(Mesh.PRIMITIVE_TRIANGLES)
	var rect := pad_rect_m(building)
	var columns := ceili(rect.size.x/PAD_STEP_M)
	var rows := ceili(rect.size.y/PAD_STEP_M)
	var at := func(column: int, row: int) -> Vector3:
		var m := rect.position+Vector2(rect.size.x*column/columns,rect.size.y*row/rows)
		return Vector3(m.x,world.height_at(m)+0.35,m.y)
	for row in rows:
		for column in columns:
			var quad: Array[Vector3] = [at.call(column,row),at.call(column+1,row),at.call(column+1,row+1),at.call(column,row+1)]
			var mid := (quad[0]+quad[2])*0.5
			if World.terrain_at(World.from_metres(Vector2(mid.x,mid.z))) in ["River","Mountain"]: continue
			for i: int in [0,1,2,0,2,3]:
				var vertex := quad[i]
				surface.set_uv((Vector2(vertex.x,vertex.z)-rect.position)/rect.size)
				surface.set_uv2(rect.size)
				surface.add_vertex(vertex)
	surface.generate_normals()
	var node := MeshInstance3D.new()
	node.name = "BuildingPad"
	node.mesh = surface.commit()
	node.material_override = pad_material
	node.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	world.add_child(node)
	return node

# The fronts map's wide roads: one ribbon each, draped on the ground.
var main_road_node: Node3D
var _main_road_stamp := 0
func _sync_main_roads() -> void:
	var roads: Array = world.forces.field.main_roads
	var stamp := roads.hash() if not roads.is_empty() else 0
	if stamp == _main_road_stamp and (stamp == 0 or is_instance_valid(main_road_node)): return
	_main_road_stamp = stamp
	if is_instance_valid(main_road_node): main_road_node.queue_free()
	main_road_node = Node3D.new()
	main_road_node.name = "MainRoads"
	add_child(main_road_node)
	for road: Array in roads:
		var a: Vector2 = World.to_metres(road[0])
		var b: Vector2 = World.to_metres(road[1])
		var across := (b-a).normalized().orthogonal()*12.0
		var steps := ceili(a.distance_to(b)/10.0)
		var tool := SurfaceTool.new()
		tool.begin(Mesh.PRIMITIVE_TRIANGLES)
		for i in steps:
			var near := a.lerp(b,float(i)/steps)
			var far := a.lerp(b,float(i+1)/steps)
			for corner: Vector2 in [near-across,far-across,near+across,far-across,far+across,near+across]:
				tool.set_uv(corner/5.0)
				tool.add_vertex(world.ground(corner/World.METRES_PER_UNIT)+Vector3(0,0.2,0))
		tool.generate_normals()
		var mesh := MeshInstance3D.new()
		mesh.mesh = tool.commit()
		mesh.material_override = _road_material("bed")
		mesh.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		main_road_node.add_child(mesh)

var _works_stamp := []

func _sync_work_site(view: Dictionary, site: Dictionary) -> void:
	var work: Dictionary = Data.WORKS[site.kind]
	var full: float = work_seconds(site.kind)*(world.forces.road_time_scale(World.from_metres(Vector2(view.root.position.x,view.root.position.z))) if site.kind == "road" else 1.0)
	var done: float = clampf(1.0-site.remaining/full,0.0,1.0)
	view.root.scale.y = lerpf(0.15,1.0,done)
	var state := "%d%%" % roundi(done*100) if site.attended else "waiting for an engineer"
	if site.get("blocked",false):
		state = "clear the ground to finish"
	var next_text := "%s · %s" % [work.name,state]
	if view.label.text != next_text: view.label.text = next_text # A Label3D rebuilds its mesh on every write.

func _sync_works(force := true, tags_due := true) -> void:
	var forces = world.forces
	var has_terrain: bool = world.map_view.ground_material != null if world.Map.enabled else world.terrain != null
	var stamp := [forces.works_revision,forces.field.road_revision,forces.field.structures.hash(),forces.field.road_cells.size(),forces.field.bridge_cells.size(),forces.work_sites.size(),forces.piece_poses.size(),forces.field.main_roads.size(),world.spectator_mode,has_terrain]
	for cell: Vector2i in forces.work_sites: # Enemy mine sites show only while observed.
		var site: Dictionary = forces.work_sites[cell]
		if site.kind == "minefield" and site.get("side",forces.controlled_side) != forces.controlled_side:
			stamp.append(forces._observed({"position":site.get("position",Field.key_center(cell)),"kind":"minefield"}))
	var dirty: bool = force or _works_stamp != stamp
	if not dirty:
		for cell: Vector2i in forces.work_sites:
			if not work_nodes.has(cell):
				dirty = true
				break
	if not dirty:
		for cell: Vector2i in forces.work_sites:
			var view: Dictionary = work_nodes[cell]
			if view.site: _sync_work_site(view,forces.work_sites[cell])
		if tags_due: _sync_occupancy_tags() # ~0.3 ms (scans every unit for bunkers): follows the 10 Hz HUD beat.
		_sync_work_selection()
		return
	_works_stamp = stamp
	var present := {}
	var regrade := _cut_ground()
	if regrade: # New cuts change the ground under neighbouring road surfaces: rebuild those.
		for cell: Vector2i in work_nodes.keys():
			if work_nodes[cell].kind == "road":
				work_nodes[cell].root.queue_free()
				work_nodes[cell].label.queue_free()
				work_nodes.erase(cell)
	for cell: Vector2i in forces.field.structures:
		present[cell] = {"kind":forces.field.structures[cell],"site":false}
	_sync_main_roads()
	for cell: Vector2i in forces.field.road_cells:
		if forces.field.paved_cells.has(cell): continue
		present[cell] = {"kind":"road","site":false}
	for cell: Vector2i in forces.field.bridge_cells:
		present[cell] = {"kind":"bridge","site":false}
	for cell: Vector2i in forces.work_sites:
		present[cell] = {"kind":forces.work_sites[cell].kind,"site":true}
	var finished_roads: Dictionary = forces.field.road_cells
	var site_roads: Dictionary = finished_roads.duplicate()
	var finished_walls := {}
	var site_walls := {}
	var visible_mines := {}
	var finished_trenches := {}
	for cell: Vector2i in forces.field.structures:
		var k: String = forces.field.structures[cell]
		if k == "wall":
			finished_walls[cell] = forces.wall_axes.get(cell,Vector2i.RIGHT)
		elif k == "minefield":
			visible_mines[cell] = true
		elif k == "trench":
			finished_trenches[cell] = true
	var site_trenches: Dictionary = finished_trenches.duplicate()
	for cell: Vector2i in forces.work_sites:
		if forces.work_sites[cell].kind == "trench": site_trenches[cell] = true
	for cell: Vector2i in forces.work_sites:
		var site: Dictionary = forces.work_sites[cell]
		if site.kind == "road":
			site_roads[cell] = true
		elif site.kind == "wall":
			site_walls[cell] = site.get("axis",Vector2i.RIGHT)
		elif site.kind == "minefield":
			var site_side: String = site.get("side",forces.controlled_side)
			var site_center: Vector2 = site.get("position",Field.key_center(cell))
			if site_side != forces.controlled_side and not world.spectator_mode and not forces._observed({"position":site_center,"kind":"minefield"}):
				present.erase(cell)
				continue
			visible_mines[cell] = true
	var finished_wall_masks := _wall_post_masks(finished_walls)
	var site_wall_masks := _wall_post_masks(site_walls,_wall_vertices(finished_walls))
	for cell: Vector2i in work_nodes.keys():
		var view: Dictionary = work_nodes[cell]
		var p: Dictionary = present.get(cell,{})
		var desired_axis: Vector2i = Vector2i.RIGHT
		var desired_mask := 0
		if not p.is_empty():
			if p.kind == "road":
				desired_mask = _road_open_mask(cell,site_roads if p.site else finished_roads)
			elif p.kind == "wall":
				desired_axis = site_walls[cell] if p.site else finished_walls[cell]
				desired_mask = int((site_wall_masks if p.site else finished_wall_masks).get(cell,3))
			elif p.kind == "minefield":
				desired_mask = _road_open_mask(cell,visible_mines)
			elif p.kind == "trench":
				desired_axis = _trench_axis(cell,p.site)
				desired_mask = 15 ^ _road_open_mask(cell,site_trenches if p.site else finished_trenches)
		if p.get("kind","") == "bridge": desired_mask = _bridge_mask(cell,finished_trenches)
		var mask_changed: bool = not (forces.piece_poses.has(cell) and p.get("kind","") != "bridge") and p.get("kind","") in ["road","wall","minefield","trench","bridge"] and (int(view.get("work_mask",-1)) != desired_mask or (view.kind in ["wall","trench"] and view.get("work_axis",Vector2i.RIGHT) != desired_axis))
		if p.is_empty() or p.kind != view.kind or p.site != view.site or mask_changed:
			view.root.queue_free()
			view.label.queue_free()
			work_nodes.erase(cell)
	for cell: Vector2i in present:
		if not work_nodes.has(cell):
			var center: Vector2 = forces.work_sites[cell].get("position",Field.key_center(cell)) if present[cell].site else forces.field.structure_position(cell)
			var kind: String = present[cell].kind
			var work_mask := 0
			var work_axis := Vector2i.RIGHT
			var turns := 0
			var root: Node3D
			if kind == "road":
				work_mask = _road_open_mask(cell,site_roads if present[cell].site else finished_roads)
				root = _road_model(center,cell,work_mask)
			elif kind == "wall":
				work_axis = site_walls[cell] if present[cell].site else finished_walls[cell]
				work_mask = int((site_wall_masks if present[cell].site else finished_wall_masks).get(cell,3))
				root = _work_model(kind,{"post_mask":work_mask})
			elif kind == "minefield":
				work_mask = _road_open_mask(cell,visible_mines)
				root = _work_model(kind,{"open_mask":work_mask,"cell":cell})
			elif kind == "trench":
				work_axis = _trench_axis(cell,present[cell].site)
				work_mask = 15 ^ _road_open_mask(cell,site_trenches if present[cell].site else finished_trenches)
				var module: Array = DefensiveModels.trench_module(work_mask,work_axis)
				turns = module[1]
				# A finished piece is drawn by the network; its node keeps selection and labels.
				root = _work_model(kind,{"module":module[0]}) if present[cell].site else Node3D.new()
			elif kind == "bridge":
				work_mask = _bridge_mask(cell,finished_trenches)
				root = _bridge_model(cell,finished_trenches)
			else:
				root = _work_model(kind)
			var pose: Dictionary = forces.piece_poses.get(cell,{})
			if not pose.is_empty() and kind in Field.FINE_KINDS and (kind != "trench" or present[cell].site):
				root.free()
				root = _pose_work(kind,cell,pose)
				center = pose.at
				turns = 0
			root.name = "Work_%d_%d" % [cell.x,cell.y]
			root.position = world.ground(center)
			if present[cell].site:
				_tint(root,Color(0.62,0.63,0.6,0.8))
			world.add_child(root)
			var label: Label3D = world._label("",world.ground(center,12.0),22,Color("#f6eed4"))
			work_nodes[cell] = {"root":root,"kind":kind,"site":present[cell].site,"label":label,"work_mask":work_mask,"work_axis":work_axis,"center":center,"turns":turns}
		var view: Dictionary = work_nodes[cell]
		if view.kind == "wall":
			var axis: Vector2i = forces.work_sites[cell].get("axis",Vector2i.RIGHT) if view.site else forces.wall_axes.get(cell,Vector2i.RIGHT)
			view.root.rotation.y = PI*0.5 if axis == Vector2i.DOWN else 0.0
		elif view.kind == "trench":
			view.root.rotation.y = PI*0.5*view.turns
		if view.kind in ["wall","trench"] and forces.piece_poses.has(cell): view.root.rotation.y = -float(forces.piece_poses[cell].angle)
		view.label.visible = view.site and not Field.is_fine(cell)
		if view.site:
			_sync_work_site(view,forces.work_sites[cell])
	_sync_occupancy_tags()
	_sync_work_selection()

# ---------------------------------------------------------------- selection

func pick(screen: Vector2) -> String:
	var best := ""
	var best_distance := INF
	var buildings: Dictionary = world.all_buildings()
	for id: String in buildings:
		var building: Dictionary = buildings[id]
		var at: Vector3 = world.ground(building.position)
		if world.camera.is_position_behind(at):
			continue
		var centre: Vector2 = world.camera.unproject_position(at)
		var flat: Vector2 = Data.footprint_m(building.kind,building.get("axis",Vector2i.DOWN))*0.5
		var half := Vector3(flat.x,0.0,flat.y)
		var reach: float = world.PICK_PIXELS
		if building.kind == "rail_station":
			var rect := Rail.station_rect(building.position,building.get("axis",Vector2i.DOWN))
			for corner: Vector2 in [rect.position,Vector2(rect.end.x,rect.position.y),Vector2(rect.position.x,rect.end.y),rect.end]:
				var corner_m := World.to_metres(corner)
				reach = maxf(reach,centre.distance_to(world.camera.unproject_position(Vector3(corner_m.x,at.y,corner_m.y))))
		else:
			for x in [-half.x,half.x]:
				for z in [-half.z,half.z]:
					reach = maxf(reach,centre.distance_to(world.camera.unproject_position(at+Vector3(x,0,z))))
		var distance := centre.distance_to(screen)
		if distance <= reach and distance < best_distance:
			best = id
			best_distance = distance
	return best

func select(id: String) -> void:
	if "spectator_mode" in world and world.spectator_mode: return
	selected = id
	if id != "":
		selected_rail = ""
		selected_train = ""
		world.select_unit("")
		world.follow_selection()
	sync(0.0)

# ---------------------------------------------------------------- queue controls

func queue_product(product: String) -> void:
	if selected == "":
		return
	if product == "infantry_sa7":
		queue_sa7_infantry()
		return
	if product == "infantry_javelin":
		queue_javelin_infantry()
		return
	if product == "infantry_jammer":
		world.notify("Infantry with Jammer queued" if production.queue_kit_infantry("jammer",selected,world.economy) else production.kit_queue_error("jammer",selected,world.economy.gold,world.economy.stockpiles,production.available_population(world.economy)))
		refresh()
		return
	if production.queue(selected,product,world.economy):
		world.notify("%s queued" % Data.PRODUCTS[product].name)
	else:
		world.notify(production.queue_error(selected,product,world.economy.gold,world.economy.stockpiles,production.available_population(world.economy),world.economy))
	refresh()

func queue_javelin_infantry() -> void:
	if selected == "":
		return
	if production.queue_javelin_infantry(selected,world.economy):
		world.notify("Infantry with Javelin queued")
	else:
		world.notify(production.javelin_queue_error(selected,world.economy.gold,world.economy.stockpiles,production.available_population(world.economy)))
	refresh()

func begin_javelin_training() -> void:
	var lead := _lead()
	if lead.is_empty():
		return
	var error := production.start_javelin_training(lead.id,world.forces,world.economy)
	world.notify("Javelin rearm started" if error == "" else error)
	refresh()

func queue_sa7_infantry() -> void:
	if selected == "":
		return
	if production.queue_sa7_infantry(selected,world.economy):
		world.notify("Infantry with SA-7 queued")
	else:
		world.notify(production.sa7_queue_error(selected,world.economy.gold,world.economy.stockpiles,production.available_population(world.economy)))
	refresh()

func begin_sa7_training() -> void:
	var lead := _lead()
	if lead.is_empty():
		return
	var error := production.start_sa7_training(lead.id,world.forces,world.economy)
	world.notify("SA-7 rearm started" if error == "" else error)
	refresh()

func cancel_item(index: int) -> void:
	if production.cancel(selected,index,world.economy):
		world.notify("Order cancelled and refunded")
	refresh()

# ---------------------------------------------------------------- views

func sync(_delta: float, refresh_due := true) -> void:
	var buildings: Dictionary = world.all_buildings()
	for id: String in nodes.keys():
		if buildings.has(id):
			continue
		var removed: Dictionary = nodes[id]
		removed.root.queue_free()
		removed.label.queue_free()
		removed.rally.queue_free()
		nodes.erase(id)
		if selected == id:
			selected = ""
	for id: String in buildings:
		if not nodes.has(id):
			_create(buildings[id])
		var building: Dictionary = buildings[id]
		var owner_production = world.production_for(id)
		var view: Dictionary = nodes[id]
		var spec: Dictionary = Data.BUILDINGS[building.kind]
		var done := 1.0 if owner_production.operational(id) else maxf(0.12,owner_production.progress(id))
		# A site not yet started is a future building: a full-height translucent ghost.
		var future: bool = not owner_production.operational(id) and owner_production.progress(id) <= 0.0
		view.body.visible = view.model == null or future
		if view.model != null:
			view.model.visible = not future
		if future:
			done = 1.0
		view.body.scale.y = done
		view.body.position.y = spec.size.y*0.5*done
		var material: StandardMaterial3D = view.body.material_override
		material.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA if future else BaseMaterial3D.TRANSPARENCY_DISABLED
		material.albedo_color = Color(GHOST_OK,0.35) if future else spec.color.darkened(0.35*(1.0-done))
		if view.get("future",false) != future:
			for detail_node in view.body.get_children():
				if detail_node is Node3D:
					detail_node.visible = not future
		view["future"] = future
		view.ring.visible = id == selected
		view.rally.visible = id == selected and not spec.products.is_empty() and owner_production.operational(id)
		if view.rally.visible:
			var rally_m := World.to_metres(building.rally)
			view.rally.position = Vector3(rally_m.x,world.height_at(rally_m),rally_m.y)
		if view.model != null:
			view.model.scale = Vector3(view.model.scale.x,view.model.scale.x*maxf(done,0.05),view.model.scale.z) # Rises with construction.
		var state := ""
		if not owner_production.operational(id):
			var order: int = world.build_order_of(id)
			if order > 1 and owner_production.progress(id) <= 0.0:
				state = " · queued #%d" % order
			else:
				state = " · %d%%" % roundi(owner_production.progress(id)*100) if building.get("attended",true) else " · waiting for Bulldozer"
		elif not building.queue.is_empty():
			state = " · %d queued" % building.queue.size()
		var label_text: String = Production.display_name(building)+state
		if view.label.text != label_text: view.label.text = label_text # A Label3D rebuilds its mesh on every write.
		_sync_bay(view,building,spec)
	_sync_pads()
	_sync_works(false,refresh_due)
	if refresh_due or _queue_second_changed(): refresh() # The panel follows the world's 10 Hz HUD beat; input and whole-second queue ticks refresh at once.

func _queue_second_changed() -> bool:
	if selected == "" or queue_labels.is_empty(): return false
	var building: Dictionary = production.buildings.get(selected,{})
	if building.is_empty(): return false
	if building.queue.is_empty(): return queue_labels[0].text != "" # The last item (or upgrade) just finished.
	return queue_labels[0].text != "%ds" % ceili(float(building.queue[0].remaining))

func _create(building: Dictionary) -> void:
	var spec: Dictionary = Data.BUILDINGS[building.kind]
	var axis: Vector2i = building.get("axis",Vector2i.DOWN)
	var root := Node3D.new()
	root.name = building.id
	# Level pad: the box rests on the lowest ground under its footprint, deep enough to bury slopes.
	var lowest := INF
	var highest := -INF
	if building.kind == "rail_station":
		var rect := Rail.station_rect(building.position,axis)
		for ux in [rect.position.x,rect.get_center().x,rect.end.x]:
			for uz in [rect.position.y,rect.get_center().y,rect.end.y]:
				var h_u: float = world.height_at(World.to_metres(Vector2(ux,uz)))
				lowest = minf(lowest,h_u)
				highest = maxf(highest,h_u)
		root.rotation.y = PI*0.5 if axis == Vector2i.RIGHT else 0.0
	else:
		var half: Vector2 = Data.footprint_m(building.kind,axis)*0.5
		if building.kind == "airstrip": root.rotation.y = PI*0.5 if axis == Vector2i.RIGHT else 0.0
		for dx in [-1,0,1]:
			for dz in [-1,0,1]:
				var sample: Vector2 = World.to_metres(building.position)+Vector2(dx*half.x,dz*half.y)
				lowest = minf(lowest,world.height_at(sample))
				highest = maxf(highest,world.height_at(sample))
	var m := World.to_metres(building.position)
	root.position = Vector3(m.x,lowest-0.3,m.y)
	world.add_child(root)
	var body := MeshInstance3D.new()
	var box := BoxMesh.new()
	box.size = Vector3(spec.size.x,spec.size.y+(world.height_at(m)-lowest)+0.3,spec.size.z)
	body.mesh = box
	if building.kind == "rail_station":
		body.position.x = 7.0
	var material := StandardMaterial3D.new()
	material.albedo_color = spec.color
	material.roughness = 0.9
	body.material_override = material
	root.add_child(body)
	var model: Node3D = null
	if FactoryVisual.supports(building.kind):
		model = FactoryVisual.create(root,spec.size,highest-root.position.y,building.kind)
	else:
		BuildingDetails.decorate(body,building.kind,spec.size,box.size.y)
	if building.kind not in ["rail_station","airstrip","air_factory"]:
		BuildingDetails.dressing(root,spec.size,building.id,func(offset: Vector2) -> float: return world.height_at(m+offset)-root.position.y)
	if building.kind == "air_factory":
		var base: float = root.position.y
		BuildingDetails.airfield(root,func(offset: Vector2) -> float: return world.height_at(m+offset)+0.35-base)
	var ring := MeshInstance3D.new()
	var torus := TorusMesh.new()
	torus.inner_radius = spec.size.x*0.62
	torus.outer_radius = torus.inner_radius+0.35
	torus.rings = 32
	torus.ring_segments = 6
	ring.mesh = torus
	ring.position.y = 0.45
	if building.kind == "rail_station":
		ring.position.x = 7.0
	ring.material_override = world._flat(SELECT)
	root.add_child(ring)
	var label: Label3D = world._label(spec.name,Vector3(m.x,world.height_at(m)+spec.size.y+7.0,m.y),26,Color("#f6eed4"))
	label.visible = false # Hover only (world._sync_hover_labels).
	var bay := Node3D.new()
	bay.position = Vector3(0,0,spec.size.z*0.5+BAY_GAP+4.0)
	# Rest on the terrain at the bay, not on the building's level pad.
	bay.position.y = world.height_at(m+Vector2(0,bay.position.z))-root.position.y+0.25
	bay.visible = false
	root.add_child(bay)
	nodes[building.id] = {"root":root,"body":body,"label":label,"ring":ring,"model":model,"bay":bay,"bay_product":"","bay_pad":null,
		"rally":_rally_marker()}

# Rally flag: a pole, a pennant and a ground ring, shown while its building is selected.
func _rally_marker() -> Node3D:
	var marker := Node3D.new()
	marker.name = "RallyMarker"
	marker.set_meta("rally_marker",true) # Names clash while an old one awaits freeing; tests count this.
	marker.visible = false
	world.add_child(marker)
	_box(marker,Vector3(0.35,9.0,0.35),Vector3(0,4.5,0),Color("#3a3a36"))
	_box(marker,Vector3(0.15,2.6,4.2),Vector3(0,7.6,2.1),RALLY_COLOR)
	var ring := MeshInstance3D.new()
	var torus := TorusMesh.new()
	torus.inner_radius = 6.0
	torus.outer_radius = 6.6
	torus.rings = 24
	torus.ring_segments = 4
	ring.mesh = torus
	ring.position.y = 0.3
	ring.material_override = world._flat(RALLY_COLOR)
	marker.add_child(ring)
	return marker

# Right-click with a building selected: move its rally point. Returns true if it was set.
func set_rally_at_screen(screen: Vector2) -> bool:
	var at: Variant = world.screen_to_theatre(screen)
	var error: String = "No ground there" if at == null else production.set_rally(selected,at)
	if error != "":
		world.notify(error)
		return false
	world.notify("Rally point set")
	sync(0.0)
	return true

# ---------------------------------------------------------------- command bar

func rail_selected() -> bool:
	return selected_rail != "" and world.forces.rail.sections.has(selected_rail) and selected == "" and world.selected_id == ""

func train_selected() -> bool:
	return selected_train != "" and world.forces.rail.trains.has(selected_train) and selected == "" and world.selected_id == ""

# "building" while a building is selected, "dozer" while a Bulldozer leads the
# unit selection, "engineer" while an engineer does, otherwise "" (bar hidden).
# Several units of different kinds: one simple bar instead of one member's own (user, 2026-11-26). Units all of
# one product keep their bar, so a few Bulldozers still build and a few drone squads still launch.
const GROUP_ORDERS := ["move","attack_move","bound_advance","attack","fire_at_will","suppress","fall_back","get_cover","prone"]
func _mixed_group() -> bool:
	var kinds := {}
	for unit: Dictionary in _group():
		kinds[str(unit.get("variant",unit.get("kind","")))] = true
	return kinds.size() > 1

func mode() -> String:
	if "spectator_mode" in world and world.spectator_mode: return ""
	if selected != "" and production.buildings.has(selected):
		if production.buildings[selected].kind == "embassy":
			return "embassy"
		return "building"
	if work_selected():
		return "work"
	if train_selected():
		return "train"
	if rail_selected():
		return "rail"
	var lead := _lead()
	if _mixed_group():
		return "group"
	if lead.get("builder",false):
		return "dozer"
	if lead.get("engineer",false):
		return "engineer"
	if lead.get("miner",false):
		return "miner"
	if lead.get("cargo_truck",false):
		return "cargo_truck"
	if lead.get("drone_role","") != "":
		return "drone_unit"
	if _is_squad(lead) or (not lead.is_empty() and _group().any(_is_squad)):
		return "drone_squad"
	if not lead.is_empty():
		return "orders"
	return ""

func _structure() -> String:
	match mode():
		"building":
			var building: Dictionary = production.buildings[selected]
			return "building|%s|%s|%s" % [selected,production.operational(selected),building.queue.size() > 0]
		"embassy":
			return "embassy|%s|%s" % [selected,production.operational(selected)]
		"work":
			return "work|%s" % selected_work
		"rail":
			var sec: Dictionary = world.forces.rail.sections.get(selected_rail,{})
			return "rail|%s|%s" % [selected_rail,sec.get("state","")]
		"train":
			var tr: Dictionary = world.forces.rail.trains.get(selected_train,{})
			return "train|%s|%s" % [selected_train,tr.get("order",{}).get("phase","")]
		"dozer", "engineer", "drone_squad", "drone_unit", "miner", "cargo_truck", "orders", "group":
			return "%s|%s|%s" % [mode(),world.selected_id,_group_signature()]
	return ""

func refresh() -> void:
	if not world.forces.freight_waiting.is_connected(_cargo_alert):
		world.forces.freight_waiting.connect(_cargo_alert)
	world.follow_selection()
	if world.pending_order != "breach":
		clear_breach_ghost()
		breach_axis = Vector2i.ZERO
	hint.position.y = 124.0 if world.commander_label.text == "" else 132.0+world.commander_label.get_minimum_size().y
	hint.visible = placing != ""
	if placing == "pipeline":
		hint.text = "Pipeline: click start, then endpoints · snaps to pipes, wells and refineries · %.1fg per new 5 m section · Shift-click removes · Esc ends" % Production.OilNetwork.section_cost()
	elif placing == "rail_track":
		hint.text = "Rail Track: click %s · %dg + %d Steel per 25 m · Ctrl+click chains · Esc cancels" % ["start" if rail_anchor == null else "end",int(Rail.section_cost_gold()),int(Rail.section_cost_steel())]
	elif placing == "rail_station":
		hint.text = "Place Rail Station (%dg): R rotates track E-W / N-S · click flat passable ground · Esc cancels" % int(Data.BUILDINGS.rail_station.cost)
	elif placing == "airstrip":
		hint.text = "Place Airstrip (%dg): R turns the runway E-W / N-S (now %s) · click flat open ground · Esc cancels" % [int(Data.BUILDINGS.airstrip.cost),"E-W" if work_facing == Vector2i.RIGHT else "N-S"]
	elif placing == "wall":
		hint.text = "Wall: click %s · Ctrl+drag a line, Ctrl+click to queue more · R rotates a single piece · %sg per 5 m · Esc or right-click cancels" % ["start" if wall_anchor == null else "end",String.num(work_cost("wall"),1)]
	elif placing == "trench":
		hint.text = "Trench (%sg per 5 m): click to dig one piece · Ctrl+drag a length, Ctrl+click to queue more · R rotates a single piece · Esc cancels" % String.num(work_cost("trench"),1)
	elif Data.WORKS.has(placing):
		hint.text = "Place %s (%sg): click ground in the Stonecross district · Ctrl+click queues more%s · right-click or Esc cancels" % [Data.WORKS[placing].name,String.num(work_cost(placing),1)," · Ctrl+drag lays a line" if placing in ["minefield","road"] else ""]
	elif placing != "":
		var anywhere: bool = Data.BUILDINGS[placing].get("anywhere",false)
		hint.text = "Place %s (%dg): click open ground%s · right-click or Esc cancels" % [Data.BUILDINGS[placing].name,Data.BUILDINGS[placing].cost,"" if anywhere else " near the outpost"]
	if selected != "" and not production.buildings.has(selected):
		selected = ""
	if selected_rail != "" and not world.forces.rail.sections.has(selected_rail):
		selected_rail = ""
	if selected_train != "" and not world.forces.rail.trains.has(selected_train):
		selected_train = ""
	var shape := _structure()
	panel.visible = shape != ""
	if shape != _shape:
		_shape = shape
		_rebuild_bar()
		for child: Node in cards.get_children():
			if child is Button and not child.has_meta("construction_content"): ConstructionCard.prepare(child)
	var active_mode := mode()
	# Hiding a button between mouse-down and release cancels its pending press.
	# Each active mode updates visibility directly; only hide controls owned by inactive modes.
	if active_mode not in ["building","embassy"]:
		repair_button.visible = false
		subsidize_button.visible = false
		decommission_button.visible = false
	if active_mode != "building":
		find_trucks_button.visible = false
	if active_mode not in ["building","embassy"]:
		haul_button.visible = false
	if active_mode in ["group","building","embassy","work","rail","train"]:
		demobilize_button.visible = false
	if active_mode != "orders":
		equip_box.visible = false
		sa7_button.visible = false
		javelin_button.visible = false
		jammer_button.visible = false
		return_button.visible = false
		land_button.visible = false
	if active_mode not in ["orders","group"]:
		unload_button.visible = false
		cargo_box.visible = false
	match active_mode:
		"building":
			_update_building()
		"embassy":
			_update_embassy()
		"dozer":
			_update_dozer()
		"engineer":
			_update_engineer()
		"drone_squad":
			_update_drone_squad()
		"drone_unit":
			_update_drone_unit()
		"orders":
			_update_orders()
		"group":
			title.text = "Formation · %d units" % _group().size()
			detail.text = ""
			detail.tooltip_text = "Choose an order, then click. Right-click: move / attack."
			_update_transport(_carrier())
			_update_drone_cards()
		"miner":
			_update_miner()
		"cargo_truck":
			_update_cargo_truck()
		"train":
			_update_train()
		"work":
			_update_work()
		"rail":
			_update_rail()
	leave_button.visible = panel.visible and _group().any(func(u): return u.has("commander"))
	if active_mode in ["dozer","engineer","drone_squad","orders","group","miner","cargo_truck"]:
		_update_ammo_actions()
	if active_mode not in ["","group","building","embassy","work","rail"]:
		_update_demobilize()
	_sync_order_cards()
	if training_controls != null:
		training_controls.refresh()
	if selection_roster != null:
		selection_roster.sync()
	for card: Node in cards.find_children("*","Button",true,false):
		if card.has_meta("construction_content"): ConstructionCard.refresh(card,card.get_meta("card_selected",false))
	detail.visible = detail.text != ""
	title.tooltip_text = detail.tooltip_text
	_sync_portrait(active_mode)
	corner.visible = portrait.visible or corner.get_children().any(func(c): return c is Button and c.visible)
	info.visible = active_mode != "group" or corner.visible
	_fit_panel()
	_refresh_deck_keys()

func _sync_portrait(active_mode: String) -> void:
	var building := active_mode in ["building","embassy"]
	var subject: Dictionary = production.buildings.get(selected,{}) if building else _lead()
	var single := building or (active_mode in ["orders","engineer","miner","dozer","drone_squad","cargo_truck"] and _group().size() == 1)
	portrait.visible = single and subject.has("max_hp")
	portrait_count.visible = building and portrait.visible
	if portrait_count.visible:
		var count := 0
		for other: Dictionary in production.buildings.values():
			if other.kind == subject.kind and other.hp > 0: count += 1
		portrait_count.text = "(%d)" % count
	condition.visible = portrait.visible
	title.visible = not portrait.visible and active_mode != "group"
	if not portrait.visible: return
	var key: String = subject.kind if building else preload("res://world/selection_roster.gd").icon_key(subject)
	portrait.texture = Icons.cutout(Icons.icon(key))
	var caption := "Cargo Truck (%s)" % subject.id if active_mode == "cargo_truck" else title.text
	portrait.tooltip_text = caption+"\n"+detail.text+"\nHealth %d / %d" % [subject.hp,subject.max_hp]
	condition.value = 100.0*float(subject.hp)/maxf(float(subject.max_hp),1.0)
	condition.modulate = Color("#65db9a") if condition.value > 50 else (Color("#edbd50") if condition.value > 25 else Color("#ff7261"))

func _card(node_name: String, icon: String, on_press: Callable) -> Button:
	var card := Button.new()
	card.name = node_name
	card.icon = Icons.icon(icon)
	card.focus_mode = Control.FOCUS_NONE
	card.pressed.connect(on_press)
	cards.add_child(card)
	return card

func _rebuild_bar() -> void:
	detail.tooltip_text = "" # Only some modes explain themselves here (the Miner crowding rule).
	for child in cards.get_children():
		cards.remove_child(child)
		if child != cargo_box: # The cargo cards live beside the order cards and are reused.
			child.queue_free()
	if queue_box != null:
		queue_box.get_parent().remove_child(queue_box)
		queue_box.queue_free()
		queue_box = null
	product_buttons.clear()
	order_buttons.clear()
	build_buttons.clear()
	diplomacy_controls.clear()
	advisor_button = null
	work_buttons.clear()
	drone_buttons.clear()
	cargo_controls.clear()
	train_controls.clear()
	uav_stock_cards.clear()
	uav_allocation_controls.clear()
	uav_capacity_labels.clear()
	ammo_slider_controls.clear()
	ammo_actions_box = null
	queue_slots.clear()
	queue_labels.clear()
	queue_names.clear()
	queue_bars.clear()
	upgrade_button.visible = false
	equip_box.visible = false
	sa7_button.visible = false
	javelin_button.visible = false
	jammer_button.visible = false
	return_button.visible = false
	unload_button.visible = false
	match mode():
		"work":
			drone_buttons["demolish"] = _card("Demolish",work_nodes[selected_work].kind,demolish_work)
		"rail":
			var sec: Dictionary = world.forces.rail.sections.get(selected_rail,{})
			if sec.get("state","") == "destroyed":
				drone_buttons["rebuild"] = _card("RebuildRail","rail_track",rebuild_selected_rail)
			if sec.get("station_id","") == "" and sec.get("state","") != "site":
				drone_buttons["demolish_track"] = _card("DemolishTrack","rail_track",demolish_selected_rail)
		"dozer":
			for kind: String in BUILD_ORDER:
				build_buttons[kind] = _card("Build_"+kind,kind,choose_building.bind(kind))
				if BUILD_CAPTIONS.has(kind): build_buttons[kind].set_meta("card_caption",BUILD_CAPTIONS[kind])
			work_buttons["road"] = _card("Work_road","road",begin_placing.bind("road"))
			work_buttons["pipeline"] = _card("Work_pipeline","pipeline",begin_placing.bind("pipeline"))
			work_buttons["rail_track"] = _card("Work_rail_track","rail_track",begin_placing.bind("rail_track"))
			for kind: String in Data.WORK_ORDER: # Bulldozers build every engineer work too.
				work_buttons[kind] = _card("Work_"+kind,kind,begin_placing.bind(kind))
			work_buttons.pipeline.text = "Pipeline\n%.1fg / 5 m" % Production.OilNetwork.section_cost()
			_compact_cards("BuildGrid",8)
			_add_build_tabs()
			_build_ammo_actions()
		"engineer":
			_order_cards()
			for kind: String in Data.WORK_ORDER:
				work_buttons[kind] = _card("Work_"+kind,kind,begin_placing.bind(kind))
			_compact_cards("EngineerGrid",4)
			_build_ammo_actions()
		"drone_squad":
			_order_cards()
			# Drone Infantry may fly any size in stock; a UAS Team flies only its own.
			_add_drone_cards(_group_drone_sizes())
			_compact_cards("DroneGrid",4)
			_build_ammo_actions()
		"orders":
			_order_cards()
			if _lead().get("variant","") == "sniper_team":
				var attachment := _card("SniperAttachment","infantry",func():
					var team := _lead()
					var error: String = world.forces.detach_sniper(team.id) if team.has("sniper_host") else world.forces.attach_nearest_sniper_squad(team.id)
					world.notify(error if error != "" else "Sniper attachment updated")
					refresh())
				drone_buttons["sniper_attachment"] = attachment
			if _lead().get("helicopter",false):
				for role: String in ["isr","fpv"]:
					var drone := _card("Airborne_"+role,"drone_infantry",func():
						var id: String = world.forces.launch_carried_drone(world.selected_id,role)
						if id != "": world.select_unit(id)
						else: world.notify("Needs Airborne Drone Operations, a Drone Infantry passenger and a hovering helicopter"))
					drone.text = "Airborne\nLaunch "+role.to_upper()
			if _lead().get("variant","") == "infantry":
				var equipment := _card("InfantryEquipment","infantry",func(): open_research(world.selected_id))
				equipment.text = "Infantry\nEquipment / Research"
			_build_ammo_actions()
		"group": # A mixed formation still lays its guns and flies its drones (user, 2026-11-26).
			_order_cards()
			if _group().any(_is_squad):
				_add_drone_cards(_group_drone_sizes())
				_compact_cards("GroupGrid",7)
			_build_ammo_actions()
		"drone_unit":
			drone_buttons["return"] = _card("Return","drone_infantry",recall_drone)
			for what: String in ["jammer","marsupial"]:
				if _lead().get("drone_role","") == "isr" and _lead().get("drone_size","small") in (["medium","large"] if what == "jammer" else ["large"]) and world.forces.technology(_lead(),"air_jammer" if what == "jammer" else "marsupial"):
					drone_buttons["drop_"+what] = _card("Drop_"+what,"drone_infantry",drop_payload.bind(what))
			if _lead().get("drone_role","") == "isr":
				drone_buttons["search"] = _card("SearchArea","order_search",world.begin_order.bind("search"))
				drone_buttons["resume_search"] = _card("ResumeSearch","order_search",resume_search)
				drone_buttons["auto_search"] = _card("AutoSearch","order_search",toggle_auto_search)
		"miner":
			drone_buttons["deliver"] = _card("Deliver","miner",deliver_gold)
			_build_ammo_actions()
		"cargo_truck":
			_build_cargo_truck()
			_build_ammo_actions()
		"train":
			_build_train_panel()
		"building":
			if not production.operational(selected):
				var cancel := _card("CancelSite",production.buildings[selected].kind,cancel_site)
				cancel.text = "Cancel site\nrefund %dg" % Data.BUILDINGS[production.buildings[selected].kind].cost
				drone_buttons["cancel_site"] = cancel
				return
			if production.buildings[selected].kind == "basic_munitions_facility":
				_build_basic_munitions()
				return
			if production.buildings[selected].kind == "research_facility":
				var research := _card("ResearchTree","research_facility",open_research)
				research.text = "Open\nResearch Tree"
				return
			if production.buildings[selected].kind == "rail_station":
				drone_buttons["buy_train"] = _card("BuyTrain","train",buy_train_at_station)
				ConstructionCard.prepare(drone_buttons["buy_train"])
				_build_ferry()
				return
			if production.buildings[selected].kind == "antiair_battery": return
			for product: String in Data.BUILDINGS[production.buildings[selected].kind].products:
				product_buttons[product] = _card("Produce_"+product,product,queue_product.bind(product))
			if production.buildings[selected].kind == "barracks":
				product_buttons["infantry_javelin"] = _card("Produce_infantry_javelin","javelin_infantry",queue_product.bind("infantry_javelin"))
				product_buttons["infantry_sa7"] = _card("Produce_infantry_sa7","sa7_infantry",queue_product.bind("infantry_sa7"))
				product_buttons["infantry_jammer"] = _card("Produce_infantry_jammer","jammer_infantry",queue_product.bind("infantry_jammer"))
			_build_recruitment()
		"embassy":
			# Agreements open only once the Embassy is built; until then the site can be cancelled.
			if not production.operational(selected):
				var site := _card("CancelSite","embassy",cancel_site)
				site.text = "Cancel site\nrefund %dg" % Data.BUILDINGS.embassy.cost
				drone_buttons["cancel_site"] = site
				return
			_build_embassy()

# The UAV Factory lists all six UAV stocks (size x role) as cards with their counts.
func _build_uav_stock(parent: Node) -> void:
	var grid := HBoxContainer.new()
	grid.name = "UAVStock"
	grid.add_theme_constant_override("separation",4)
	parent.add_child(grid)
	for role: String in Data.UAV_ROLES:
		var column := VBoxContainer.new()
		column.add_theme_constant_override("separation",1)
		grid.add_child(column)
		var capacity := Label.new()
		capacity.add_theme_font_size_override("font_size",11)
		column.add_child(capacity)
		uav_capacity_labels[role] = capacity
		for size: String in Data.UAV_SIZES:
			var key := Data.uav_stock_key(size,role)
			var line := HBoxContainer.new()
			line.add_theme_constant_override("separation",1)
			column.add_child(line)
			var card := Button.new()
			card.name = "Stock_"+key
			card.custom_minimum_size = Vector2(108,30)
			card.icon = Icons.cutout(Icons.icon(key))
			card.expand_icon = true
			card.add_theme_constant_override("icon_max_width",24)
			card.add_theme_font_size_override("font_size",9)
			card.clip_text = true
			card.focus_mode = Control.FOCUS_NONE
			line.add_child(card)
			uav_stock_cards[key] = card
			var minus := Button.new()
			minus.text = "−"
			minus.custom_minimum_size = Vector2(20,18)
			minus.add_theme_font_size_override("font_size",11)
			minus.focus_mode = Control.FOCUS_NONE
			minus.pressed.connect(_adjust_uav.bind(size,role,-1))
			line.add_child(minus)
			var rate := Label.new()
			rate.mouse_filter = Control.MOUSE_FILTER_PASS
			rate.custom_minimum_size.x = 36
			rate.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
			rate.add_theme_font_size_override("font_size",9)
			line.add_child(rate)
			var plus := Button.new()
			plus.text = "+"
			plus.custom_minimum_size = Vector2(20,18)
			plus.add_theme_font_size_override("font_size",11)
			plus.focus_mode = Control.FOCUS_NONE
			plus.pressed.connect(_adjust_uav.bind(size,role,1))
			line.add_child(plus)
			var progress := ProgressBar.new()
			progress.custom_minimum_size = Vector2(0,3)
			progress.show_percentage = false
			column.add_child(progress)
			uav_allocation_controls[key] = {"minus":minus,"plus":plus,"rate":rate,"progress":progress}

func _adjust_uav(size: String, role: String, change: int) -> void:
	var rates := production.uav_allocation(selected,role)
	var error: String
	if change > 0:
		var before := rates.duplicate()
		error = production.raise_uav_allocation(selected,role,size)
		if error == "":
			for smaller: String in Data.UAV_SIZES:
				var after: int = production.uav_allocation(selected,role)[smaller]
				if smaller != size and after < int(before[smaller]):
					world.notify("%s %s output lowered to %s/min" % [smaller.capitalize(),"ISR" if role == "isr" else "Attack",String.num(after*float(Data.SETTINGS.get("uav_production_scale",0.5)),2)])
	else:
		rates[size] += change
		error = production.set_uav_allocation(selected,role,rates)
	if error != "": world.notify(error)
	refresh()

# Moves every card into a grid of `columns` compact cards.
func _compact_cards(grid_name: String, columns: int) -> void:
	var grid := GridContainer.new()
	grid.name = grid_name
	grid.columns = columns
	grid.add_theme_constant_override("h_separation",0)
	grid.add_theme_constant_override("v_separation",0)
	for card: Node in cards.get_children():
		cards.remove_child(card)
		grid.add_child(card)
		if card is Button and not card.has_meta("construction_content"): ConstructionCard.prepare(card)
	cards.add_child(grid)

# Wrap the build grid in Military / Economy / Defense tabs. Only the selected tab's cards are shown; every card
# stays in `build_buttons` so its enabled state keeps updating.
func _add_build_tabs() -> void:
	var grid: Node = cards.get_child(0)
	cards.remove_child(grid)
	var box := VBoxContainer.new()
	box.name = "BuildTabs"
	box.add_theme_constant_override("separation",4)
	var tabs := HBoxContainer.new()
	tabs.name = "TabRow"
	category_tabs.clear()
	for category: String in BUILD_CATEGORIES:
		var tab := Button.new()
		tab.name = "Tab_"+category
		tab.text = CATEGORY_NAMES[category]
		tab.focus_mode = Control.FOCUS_NONE
		tab.custom_minimum_size = Vector2(84,24)
		tab.add_theme_font_size_override("font_size",11)
		tab.toggle_mode = true
		tab.pressed.connect(set_build_category.bind(category))
		tabs.add_child(tab)
		category_tabs[category] = tab
	box.add_child(tabs)
	grid.custom_minimum_size = Vector2(524,120) # Two rows of eight; the panel keeps its size on every category.
	box.add_child(grid)
	cards.add_child(box)
	set_build_category(build_category)

func _build_basic_munitions() -> void:
	var box := VBoxContainer.new()
	box.name = "BasicMunitionsSliders"
	box.add_theme_constant_override("separation",4)
	cards.add_child(box)
	for good: String in Data.AMMO_GOODS:
		var row := HBoxContainer.new()
		row.name = "AmmoRow_"+good
		row.add_theme_constant_override("separation",5)
		box.add_child(row)
		var icon := TextureRect.new()
		icon.texture = Icons.resource_icon(good)
		icon.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
		icon.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
		icon.custom_minimum_size = Vector2(20,20)
		row.add_child(icon)
		var name_lbl := Label.new()
		name_lbl.text = Data.AMMO_NAMES.get(good,good)
		name_lbl.custom_minimum_size = Vector2(52,0)
		name_lbl.add_theme_font_size_override("font_size",11)
		row.add_child(name_lbl)
		var minus := Button.new()
		minus.name = "Minus_"+good
		minus.text = "−"
		minus.custom_minimum_size = Vector2(22,22)
		minus.add_theme_font_size_override("font_size",11)
		minus.focus_mode = Control.FOCUS_NONE
		minus.pressed.connect(_adjust_ammo_slider.bind(good,-5))
		row.add_child(minus)
		var slider := HSlider.new()
		slider.name = "Slider_"+good
		slider.min_value = 0
		slider.max_value = 100
		slider.step = 1
		slider.custom_minimum_size = Vector2(110,20)
		slider.size_flags_vertical = Control.SIZE_SHRINK_CENTER
		slider.focus_mode = Control.FOCUS_NONE
		slider.value_changed.connect(_on_ammo_slider_changed.bind(good))
		row.add_child(slider)
		var plus := Button.new()
		plus.name = "Plus_"+good
		plus.text = "+"
		plus.custom_minimum_size = Vector2(22,22)
		plus.add_theme_font_size_override("font_size",11)
		plus.focus_mode = Control.FOCUS_NONE
		plus.pressed.connect(_adjust_ammo_slider.bind(good,5))
		row.add_child(plus)
		var share_lbl := Label.new()
		share_lbl.name = "Share_"+good
		share_lbl.custom_minimum_size = Vector2(36,0)
		share_lbl.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
		share_lbl.add_theme_font_size_override("font_size",11)
		row.add_child(share_lbl)
		var rate_lbl := Label.new()
		rate_lbl.name = "Rate_"+good
		rate_lbl.custom_minimum_size = Vector2(62,0)
		rate_lbl.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
		rate_lbl.add_theme_font_size_override("font_size",11)
		rate_lbl.modulate = Color("#b9c6b8")
		row.add_child(rate_lbl)
		ammo_slider_controls[good] = {"slider":slider,"share":share_lbl,"rate":rate_lbl,"minus":minus,"plus":plus}

func _on_ammo_slider_changed(value: float, good: String) -> void:
	if _updating_ammo_sliders or selected == "":
		return
	var err: String = production.set_ammo_slider(selected,good,roundi(value))
	if err != "":
		world.notify(err)
	refresh()

func _adjust_ammo_slider(good: String, delta: int) -> void:
	if selected == "":
		return
	var current: int = int(production.ammo_allocation(selected).get(good,0))
	var err: String = production.set_ammo_slider(selected,good,clampi(current+delta,0,100))
	if err != "":
		world.notify(err)
	refresh()

func _build_ammo_actions() -> void:
	ammo_actions_box = VBoxContainer.new()
	ammo_actions_box.name = "AmmoActions"
	ammo_actions_box.custom_minimum_size = Vector2(138,0)
	ammo_actions_box.add_theme_constant_override("separation",3)
	cards.add_child(ammo_actions_box)
	var specs := [
		["build_ammo_cache","BuildAmmoCache","Build Ammo Cache (25g)",_begin_ammo_cache_placement],
		["auto_resupply","AutoResupply","Auto-Resupply: On",_toggle_auto_resupply],
		["deposit_ammo","DepositAmmo","Deposit Ammo -> Cache",_deposit_ammo_to_cache],
	]
	for spec: Array in specs:
		var btn := Button.new()
		btn.name = spec[1]
		btn.text = spec[2]
		btn.custom_minimum_size = Vector2(138,24)
		btn.add_theme_font_size_override("font_size",10)
		btn.focus_mode = Control.FOCUS_NONE
		btn.pressed.connect(spec[3])
		ammo_actions_box.add_child(btn)
		drone_buttons[spec[0]] = btn

func _begin_ammo_cache_placement() -> void:
	choose_building("ammo_cache")

func _toggle_auto_resupply() -> void:
	if not world.forces.has_method("has_basic_ammo") or not world.forces.has_method("set_auto_resupply"):
		return
	var ammo_units := _group().filter(func(u): return world.forces.has_basic_ammo(u))
	if ammo_units.is_empty():
		return
	var next_enabled: bool = not ammo_units.all(func(u): return bool(u.get("auto_resupply",true)))
	var err := ""
	for unit: Dictionary in ammo_units:
		var res: String = world.forces.set_auto_resupply(unit.id,next_enabled)
		if res != "" and err == "":
			err = res
	if err != "":
		world.notify(err)
	else:
		world.notify("Auto-Resupply %s" % ("On" if next_enabled else "Off"))
	refresh()

func _deposit_ammo_to_cache() -> void:
	if not world.forces.has_method("has_basic_ammo") or not world.forces.has_method("deposit_ammo_to_cache"):
		return
	var deposited := 0
	var err := ""
	for unit: Dictionary in _group():
		if not world.forces.has_basic_ammo(unit):
			continue
		var res: String = world.forces.deposit_ammo_to_cache(unit.id,0.5)
		if res == "":
			deposited += 1
		elif err == "":
			err = res
	if deposited > 0:
		world.notify("Deposited ammunition to Ammo Cache")
	elif err != "":
		world.notify(err)
	refresh()

func _update_ammo_actions() -> void:
	if ammo_actions_box == null:
		return
	var group := _group()
	var can_cache: bool = world.forces.has_method("can_build_ammo_cache") and group.any(func(u): return world.forces.can_build_ammo_cache(u))
	var has_ammo: bool = world.forces.has_method("has_basic_ammo") and group.any(func(u): return world.forces.has_basic_ammo(u))
	if drone_buttons.has("build_ammo_cache"):
		var btn: Button = drone_buttons["build_ammo_cache"]
		btn.visible = can_cache
		if can_cache:
			var cost := float(Data.BUILDINGS.get("ammo_cache",{}).get("cost",25.0))
			var req: String = production.requirement_error("ammo_cache")
			btn.text = "Build Ammo Cache (%dg)" % roundi(cost)
			btn.disabled = req != "" or world.economy.gold < cost
			btn.modulate = SELECT if placing == "ammo_cache" else Color.WHITE
			btn.tooltip_text = req if req != "" else ("Needs %dg" % ceili(cost) if world.economy.gold < cost else "Place an Ammo Cache (%dg, %ds) anywhere. The unit walks over and builds it." % [roundi(cost),roundi(Data.BUILDINGS.ammo_cache.seconds)])
	if drone_buttons.has("auto_resupply"):
		var btn: Button = drone_buttons["auto_resupply"]
		btn.visible = has_ammo
		if has_ammo:
			var ammo_units := group.filter(func(u): return world.forces.has_basic_ammo(u))
			var on: bool = ammo_units.all(func(u): return bool(u.get("auto_resupply",true)))
			btn.text = "Auto-Resupply: %s" % ("On" if on else "Off")
			btn.modulate = SELECT if on else Color.WHITE
			btn.tooltip_text = "Empty ground units seek a stocked depot. Aircraft fly to a landing site to rearm and then return."
	if drone_buttons.has("deposit_ammo"):
		var btn: Button = drone_buttons["deposit_ammo"]
		btn.visible = has_ammo
		if has_ammo:
			var ammo_units := group.filter(func(u): return world.forces.has_basic_ammo(u))
			var first_err := ""
			var any_ok := false
			for unit: Dictionary in ammo_units:
				var err: String = world.forces.deposit_ammo_error(unit.id) if world.forces.has_method("deposit_ammo_error") else "Unavailable"
				if err == "":
					any_ok = true
					break
				elif first_err == "":
					first_err = err
			btn.text = "Deposit Ammo -> Cache"
			btn.disabled = not any_ok
			btn.tooltip_text = "Transfer half of current ammunition into the nearest friendly Ammo Cache." if any_ok else first_err
	ammo_actions_box.visible = can_cache or has_ammo

func set_build_category(category: String) -> void:
	if not BUILD_CATEGORIES.has(category):
		return
	build_category = category
	for kind: String in build_buttons:
		build_buttons[kind].visible = kind in BUILD_CATEGORIES[category]
	for kind: String in work_buttons:
		if true:
			work_buttons[kind].visible = kind in BUILD_CATEGORIES[category]
	for tab_category: String in category_tabs:
		if is_instance_valid(category_tabs[tab_category]):
			var active: bool = tab_category == category
			category_tabs[tab_category].set_pressed_no_signal(active)
			category_tabs[tab_category].add_theme_stylebox_override("pressed",ConstructionCard.surface(Color("#423e2b"),SELECT))
			category_tabs[tab_category].modulate = SELECT if active else Color.WHITE
	_refresh_deck_keys()

const BUILD_CAPTIONS := {"training_complex":"Training\nComplex","basic_munitions_facility":"Basic\nMunitions",
	"rare_earth_mine":"Rare Earth\nMine","helo_factory":"Helicopter\nFactory","construction_center":"Construction\nCenter"}

const PRODUCT_CAPTIONS := {"apc":"APC","bradley":"Bradley","ew_vehicle":"EW Vehicle","anti_armor":"Anti-Armor\nTechnical","cargo_truck":"",
	"infantry_javelin":"Infantry\n+ Javelin","infantry_sa7":"Infantry\n+ SA-7","infantry_jammer":"Infantry\n+ Jammer","uas_team_medium":"Medium\nUAS Team","uas_team_large":"Long Range\nUAS Team"}

func _build_recruitment() -> void:
	var area := VBoxContainer.new()
	area.name = "Recruitment"
	area.add_theme_constant_override("separation",0)
	var grid := GridContainer.new()
	grid.name = "RecruitmentGrid"
	grid.columns = 7 # Two rows at most.
	grid.add_theme_constant_override("h_separation",0)
	grid.add_theme_constant_override("v_separation",0)
	for product: String in product_buttons:
		var button: Button = product_buttons[product]
		cards.remove_child(button)
		grid.add_child(button)
		if PRODUCT_CAPTIONS.has(product): button.set_meta("card_caption",PRODUCT_CAPTIONS[product])
		ConstructionCard.prepare(button)
	cards.add_child(area)
	if production.buildings[selected].kind == "uav_factory":
		var row := HBoxContainer.new()
		row.add_theme_constant_override("separation",0)
		row.add_child(grid)
		_build_uav_stock(row)
		area.add_child(row)
	else:
		area.add_child(grid)
	if not product_buttons.is_empty(): _build_queue(area) # A building that makes no units has no queue.

func _build_queue(parent: Node) -> void:
	queue_box = VBoxContainer.new()
	queue_box.name = "Queue"
	queue_title = Label.new()
	queue_title.modulate = Color("#b9c6b8")
	queue_title.add_theme_font_size_override("font_size",11)
	queue_title.mouse_filter = Control.MOUSE_FILTER_PASS
	queue_box.add_child(queue_title)
	queue_status = Label.new()
	queue_status.visible = false # Shown as the queue title's tooltip.
	queue_box.add_child(queue_status)
	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation",4)
	queue_box.add_child(row)
	for i in Data.MAX_QUEUE:
		var slot := VBoxContainer.new()
		slot.name = "Queue_%d" % i
		slot.add_theme_constant_override("separation",2)
		var button := Button.new()
		button.name = "Cancel"
		button.custom_minimum_size = SLOT
		button.expand_icon = true
		button.add_theme_constant_override("icon_max_width",26)
		button.add_theme_stylebox_override("normal",SteelTheme.inset(Color("#252c2c"),Color("#626c68"),4))
		button.add_theme_stylebox_override("hover",SteelTheme.inset(Color("#423e2b"),SELECT,4))
		button.add_theme_stylebox_override("disabled",SteelTheme.inset(Color("#222727"),Color("#424b47"),4))
		button.icon_alignment = HORIZONTAL_ALIGNMENT_CENTER
		button.focus_mode = Control.FOCUS_NONE
		button.pressed.connect(cancel_item.bind(i))
		slot.add_child(button)
		var item_name := Label.new()
		item_name.visible = false # The slot's tooltip names the item.
		item_name.clip_text = true
		item_name.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		item_name.add_theme_font_size_override("font_size",10)
		slot.add_child(item_name)
		queue_names.append(item_name)
		var bar := ProgressBar.new()
		bar.custom_minimum_size = Vector2(SLOT.x,4)
		bar.show_percentage = false
		bar.max_value = 1.0
		var fill := StyleBoxFlat.new()
		fill.bg_color = SELECT
		var back := StyleBoxFlat.new()
		back.bg_color = Color("#0f1411")
		bar.add_theme_stylebox_override("fill",fill)
		bar.add_theme_stylebox_override("background",back)
		slot.add_child(bar)
		var label := Label.new()
		label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		label.add_theme_font_size_override("font_size",9)
		slot.add_child(label)
		row.add_child(slot)
		queue_slots.append(button)
		queue_bars.append(bar)
		queue_labels.append(label)
	parent.add_child(queue_box)

func _build_embassy() -> void:
	for supplier: String in Diplomacy.SUPPLIERS:
		var terms: Dictionary = Diplomacy.SUPPLIERS[supplier]
		var column := VBoxContainer.new()
		column.custom_minimum_size = Vector2(86,0)
		column.add_theme_constant_override("separation",3)
		var label := Label.new()
		label.text = terms.name
		label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		label.custom_minimum_size = Vector2(86,34)
		label.add_theme_font_size_override("font_size",10)
		column.add_child(label)
		var type_picker: OptionButton = null
		if supplier in ["uas","basic_ammo"]:
			type_picker = OptionButton.new()
			_embassy_fit(type_picker)
			var names: Dictionary = Diplomacy.UAS_IMPORT_NAMES if supplier == "uas" else Diplomacy.BASIC_AMMO_IMPORT_NAMES
			for resource: String in names:
				type_picker.add_item(names[resource])
				type_picker.set_item_metadata(type_picker.item_count-1,resource)
			if supplier == "basic_ammo":
				type_picker.item_selected.connect(_basic_ammo_type_selected)
			column.add_child(type_picker)
		var quantity := SpinBox.new()
		var initial_step: int = Diplomacy.UAS_IMPORT_GROUP if supplier == "uas" else (Diplomacy.BASIC_AMMO_IMPORT_GROUP[Data.AMMO_GOODS[0]] if supplier == "basic_ammo" else 1)
		quantity.min_value = initial_step if supplier == "basic_ammo" else Diplomacy.MIN_ORDER
		quantity.max_value = 100000
		quantity.step = initial_step
		quantity.value = quantity.min_value
		quantity.prefix = "Qty "
		_embassy_fit(quantity)
		column.add_child(quantity)
		var button := Button.new()
		_embassy_fit(button)
		button.focus_mode = Control.FOCUS_NONE
		button.pressed.connect(_embassy_action.bind(supplier))
		column.add_child(button)
		var repeat_button := Button.new()
		repeat_button.name = "RepeatImport_"+supplier
		_embassy_fit(repeat_button)
		repeat_button.focus_mode = Control.FOCUS_NONE
		repeat_button.visible = false
		repeat_button.pressed.connect(_embassy_repeat.bind("import",supplier))
		column.add_child(repeat_button)
		cards.add_child(column)
		diplomacy_controls[supplier] = {"quantity":quantity,"button":button,"type":type_picker,"repeat_import":repeat_button}
		if not Diplomacy.price_options(supplier).is_empty():
			var stock := Label.new()
			stock.add_theme_font_size_override("font_size",10)
			column.add_child(stock)
			var price := OptionButton.new()
			_embassy_fit(price)
			price.item_selected.connect(_export_price_selected.bind(supplier))
			column.add_child(price)
			var export_quantity := SpinBox.new()
			export_quantity.name = "ExportQty_"+supplier
			export_quantity.min_value = Diplomacy.MIN_ORDER
			export_quantity.step = Diplomacy.MIN_ORDER
			export_quantity.max_value = Diplomacy.MIN_ORDER
			export_quantity.value = Diplomacy.MIN_ORDER
			export_quantity.prefix = "Sell "
			_embassy_fit(export_quantity)
			column.add_child(export_quantity)
			var export_button := Button.new()
			_embassy_fit(export_button)
			export_button.focus_mode = Control.FOCUS_NONE
			export_button.pressed.connect(_embassy_export.bind(supplier))
			column.add_child(export_button)
			var repeat_export := Button.new()
			repeat_export.name = "RepeatExport_"+supplier
			_embassy_fit(repeat_export)
			repeat_export.focus_mode = Control.FOCUS_NONE
			repeat_export.visible = false
			repeat_export.pressed.connect(_embassy_repeat.bind("export",supplier))
			column.add_child(repeat_export)
			var cancel_button := Button.new()
			cancel_button.name = "CancelPickups_"+supplier
			_embassy_fit(cancel_button)
			cancel_button.focus_mode = Control.FOCUS_NONE
			cancel_button.pressed.connect(_embassy_cancel_exports.bind(supplier))
			column.add_child(cancel_button)
			diplomacy_controls[supplier].merge({"export_price":price,"export_quantity":export_quantity,"export_button":export_button,"stock":stock,"cancel_button":cancel_button,"repeat_export":repeat_export})
		if supplier == "fuel":
			var standing := VBoxContainer.new()
			standing.visible = false
			var summary := Label.new()
			summary.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
			summary.custom_minimum_size.x = 86
			summary.add_theme_font_size_override("font_size",10)
			standing.add_child(summary)
			var steps := HBoxContainer.new()
			for amount: int in [1,-1]:
				var step := Button.new()
				step.text = "+%d" % Diplomacy.FUEL_STEP if amount > 0 else "−%d" % Diplomacy.FUEL_STEP
				step.custom_minimum_size = Vector2(41,24)
				step.add_theme_font_size_override("font_size",10)
				step.focus_mode = Control.FOCUS_NONE
				step.pressed.connect(_change_fuel_subscription.bind(amount))
				steps.add_child(step)
				diplomacy_controls[supplier]["increase" if amount > 0 else "decrease"] = step
			standing.add_child(steps)
			column.add_child(standing)
			diplomacy_controls[supplier]["standing"] = standing
			diplomacy_controls[supplier]["summary"] = summary
	var advisors := _build_advisors()
	trade_site_button = Button.new()
	trade_site_button.name = "TradeSite"
	_embassy_fit(trade_site_button)
	trade_site_button.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	trade_site_button.focus_mode = Control.FOCUS_NONE
	trade_site_button.tooltip_text = "Switch which site these orders are for. Agreements serve both sites; orders, trucks, stock and gold are the chosen site's."
	trade_site_button.visible = false
	trade_site_button.pressed.connect(_switch_trade_site)
	advisors.add_child(trade_site_button)
	ship_button = Button.new()
	ship_button.name = "ShipBy"
	_embassy_fit(ship_button)
	ship_button.focus_mode = Control.FOCUS_NONE
	ship_button.pressed.connect(_toggle_ship_by)
	advisors.add_child(ship_button)

# Ship by Truck or Train (playtest item 12): applies to new export and import orders while a Rail Station is joined to
# the Export Hub by track.
var ship_button: Button
func _toggle_ship_by() -> void:
	var trade := _trade()
	var book = trade.diplomacy
	if not book.by_train and world.forces.rail_link(book.side,book.home_site_id) == "":
		world.notify("Join a Rail Station to the Export Hub by track first")
		return
	book.by_train = not book.by_train
	world.notify("New orders ship by %s" % ("Train" if book.by_train else "Cargo Truck"))
	refresh()

# One width and type size for every Embassy control, so seven columns fit left of the stock panel.
func _embassy_fit(control: Control) -> void:
	control.custom_minimum_size = Vector2(86,24)
	control.add_theme_font_size_override("font_size",10)
	if control is OptionButton:
		control.fit_to_longest_item = false
		control.clip_text = true
	if control is SpinBox:
		control.get_line_edit().add_theme_font_size_override("font_size",10)
		control.get_line_edit().add_theme_constant_override("minimum_character_width",4)

func _build_advisors() -> VBoxContainer:
	var column := VBoxContainer.new()
	column.custom_minimum_size = Vector2(86,0)
	column.add_theme_constant_override("separation",3)
	var label := Label.new()
	label.text = "Military Advisors"
	label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	label.custom_minimum_size = Vector2(86,34)
	label.add_theme_font_size_override("font_size",10)
	column.add_child(label)
	advisor_button = Button.new()
	advisor_button.name = "TrainAdvisors"
	_embassy_fit(advisor_button)
	advisor_button.focus_mode = Control.FOCUS_NONE
	advisor_button.pressed.connect(_train_advisors)
	column.add_child(advisor_button)
	cards.add_child(column)
	return column

func _train_advisors() -> void:
	var trade := _trade()
	if selected == "" or not production.operational(selected):
		world.notify("The Embassy is still under construction")
		return
	var error: String = trade.diplomacy.hire_advisors(trade.economy)
	world.notify(error if error != "" else "Foreign military advisors trained: Level %d" % trade.diplomacy.advisor_level)
	refresh()

func _update_advisors() -> void:
	var trade := _trade()
	if advisor_button == null: return
	var level: int = trade.diplomacy.advisor_level
	var error: String = trade.diplomacy.advisor_error(trade.economy.gold)
	if level >= Diplomacy.ADVISOR_COSTS.size():
		advisor_button.text = "Advisors L%d · done" % level
		advisor_button.disabled = true
	else:
		advisor_button.text = "Train L%d · %dg" % [level+1,roundi(Diplomacy.ADVISOR_COSTS[level])]
		advisor_button.disabled = error != ""
	advisor_button.tooltip_text = "Advisor level %d of %d. %s" % [level,Diplomacy.ADVISOR_COSTS.size(),error if error != "" else "Foreign advisors unlock formation levels."]

func _change_fuel_subscription(steps: int) -> void:
	var trade := _trade()
	if selected == "" or not production.operational(selected):
		return
	var error: String = trade.diplomacy.change_fuel_subscription(steps)
	if error != "":
		world.notify(error)
	refresh()

# Repeat toggle: start a standing order at the card's quantity, or end the running one.
func _embassy_repeat(direction: String, supplier: String) -> void:
	var trade := _trade()
	if selected == "" or not production.operational(selected): return
	var control: Dictionary = diplomacy_controls[supplier]
	var resource: String = supplier
	if supplier in ["uas","basic_ammo"] and direction == "import":
		resource = control.type.get_item_metadata(control.type.selected)
	var running: bool = trade.diplomacy.standing_quantity(direction,resource) > 0
	var quantity := 0 if running else roundi((control.export_quantity if direction == "export" else control.quantity).value)
	var error: String = trade.diplomacy.set_standing(direction,supplier,quantity,resource,trade.production)
	if error != "":
		world.notify(error)
	elif running:
		world.notify("Standing %s ended" % direction)
	else:
		world.notify("Standing %s: %d every month (one minute) while stock and Gold allow" % [direction,quantity])
	refresh()

func _export_price_selected(index: int, supplier: String) -> void:
	var trade := _trade()
	var picker: OptionButton = diplomacy_controls[supplier].export_price
	trade.diplomacy.select_export_price(supplier,float(picker.get_item_metadata(index)))
	refresh()

func _embassy_cancel_exports(supplier: String) -> void:
	var trade := _trade()
	if selected == "" or not production.operational(selected): return
	var cancelled: int = trade.diplomacy.cancel_export_pickups(supplier,world.forces)
	world.notify("%d export pickup%s canceled; stock stays in the Construction Center" % [cancelled,"" if cancelled == 1 else "s"] if cancelled > 0 else "No waiting export pickups")
	refresh()

func _embassy_export(supplier: String) -> void:
	var trade := _trade()
	if selected == "" or not production.operational(selected): return
	var error: String
	if trade.diplomacy.export_agreements.get(supplier,false):
		error = trade.diplomacy.order_export(supplier,roundi(diplomacy_controls[supplier].export_quantity.value),trade.economy,world.forces)
		if error == "": world.notify("Export ordered by Train; paid as it reaches the Export Hub" if trade.diplomacy.orders[-1].get("train",false) else "Export ordered; paid as your Cargo Trucks reach the Export Hub" if not world.forces.export_hub(trade.diplomacy.side,trade.diplomacy.home_site_id).is_empty() else "Export ordered; paid when cargo reaches the map edge")
	else:
		error = trade.diplomacy.negotiate_export(supplier,trade.economy)
		if error == "": world.notify("Export agreement opened for %s" % Diplomacy.SUPPLIERS[supplier].resource)
	if error != "": world.notify(error)
	refresh()

func _embassy_action(supplier: String) -> void:
	var trade := _trade()
	if selected == "" or not production.operational(selected):
		world.notify("The Embassy is still under construction")
		return
	var control: Dictionary = diplomacy_controls[supplier]
	var error := ""
	if trade.diplomacy.agreements.get(supplier,false):
		var resource := ""
		if supplier in ["uas","basic_ammo"]:
			var picker: OptionButton = control.type
			resource = picker.get_item_metadata(picker.selected)
		error = trade.diplomacy.order_import(supplier,roundi(control.quantity.value),trade.economy,world.forces,resource,trade.production)
		if error == "":
			var product_name: String = Diplomacy.UAS_IMPORT_NAMES.get(resource,Diplomacy.BASIC_AMMO_IMPORT_NAMES.get(resource,Diplomacy.SUPPLIERS[supplier].resource))
			world.notify("%d %s ordered for delivery" % [roundi(control.quantity.value),product_name])
	else:
		error = trade.diplomacy.negotiate(supplier,trade.economy)
		if error == "":
			world.notify("Trade agreement reached with %s" % Diplomacy.SUPPLIERS[supplier].name)
	if error != "":
		world.notify(error)
	refresh()

# The site the Embassy panel orders for: {"id","diplomacy","economy","production"}.
func _trade() -> Dictionary:
	var registry = world.get("registry")
	if registry == null or not registry.records.has(trade_site):
		return {"id":"","diplomacy":world.diplomacy,"economy":world.economy,"production":production}
	var record: Dictionary = registry.records[trade_site]
	return {"id":trade_site,"diplomacy":record.diplomacy,"economy":record.economy,"production":record.production}

func _basic_ammo_type_selected(_index: int) -> void:
	if diplomacy_controls.has("basic_ammo"):
		var control: Dictionary = diplomacy_controls["basic_ammo"]
		var picker: OptionButton = control.type
		var resource := str(picker.get_item_metadata(picker.selected))
		var group := int(Diplomacy.BASIC_AMMO_IMPORT_GROUP.get(resource,10))
		control.quantity.step = group
		control.quantity.min_value = group
		control.quantity.value = group
	refresh()

func _switch_trade_site() -> void:
	var registry = world.get("registry")
	if registry == null: return
	var ids: Array = registry.records.keys()
	trade_site = ids[(ids.find(trade_site)+1)%ids.size()]
	refresh()

func _update_embassy() -> void:
	var registry = world.get("registry")
	if selected != trade_embassy:
		trade_embassy = selected
		trade_site = registry.active if registry != null else ""
	var trade := _trade()
	var building: Dictionary = production.buildings[selected]
	title.text = "Embassy  (%s)" % selected
	_update_repair(building)
	_update_building_staff_actions(building)
	if not production.operational(selected):
		haul_button.visible = false
		detail.text = "Under construction · %d%% · %ds left%s" % [roundi(production.progress(selected)*100),ceili(building.build_remaining),"" if building.get("attended",true) else " - waiting for Bulldozer"]
		return
	var available_trucks := 0
	for truck: Dictionary in trade.diplomacy.trucks(world.forces).values(): # This site's own trucks.
		if truck.get("delivery_state","") == "idle":
			available_trucks += 1
	var hub: Dictionary = world.forces.export_hub(trade.diplomacy.side,trade.diplomacy.home_site_id)
	detail.text = "%s\nTrucks ready: %d/%d · Shipments: %d" % [_staff_text(building),available_trucks,Diplomacy.TRUCK_COUNT,trade.diplomacy.orders.size()]
	detail.tooltip_text = "Separate import and export agreements. Exports pay at the map edge; cargo can be lost."
	if not hub.is_empty():
		detail.tooltip_text = "Separate import and export agreements. Your Cargo Trucks haul exports from the Logistics Center to the Export Hub; each load is paid on arrival and lost with its truck."
		if trade.diplomacy.orders.any(func(order): return order.get("hub",false) and Diplomacy.hub_waiting(order) > 0):
			var blocker := _export_blocker(trade)
			if blocker != "": detail.text += "\nExport waiting: "+blocker
	if trade_site_button != null:
		trade_site_button.visible = trade.id != ""
		trade_site_button.text = "Orders for: %s" % trade.id.replace("_"," ").capitalize()
		if trade.id != "": detail.text = "Orders for %s · %dg\n%s" % [trade.id.replace("_"," ").capitalize(),floori(trade.economy.gold),detail.text]
	_update_haul(building)
	_update_advisors()
	if ship_button != null:
		var linked: bool = not hub.is_empty() and world.forces.rail_link(trade.diplomacy.side,trade.diplomacy.home_site_id) != ""
		ship_button.visible = not hub.is_empty()
		ship_button.text = "Ship by: %s" % ("Train" if trade.diplomacy.by_train else "Truck")
		ship_button.tooltip_text = ("Train: trucks bring exports to your station and a train takes them to the Export Hub; imports arrive at the hub and a train brings them in. Fuel stays piped." if trade.diplomacy.by_train else "Truck: Cargo Trucks haul exports to the Export Hub; delivery trucks bring imports.") \
			+ ("" if linked else "\nJoin a Rail Station to the Export Hub by track to ship by Train.")
	for supplier: String in diplomacy_controls:
		var terms: Dictionary = Diplomacy.SUPPLIERS[supplier]
		var control: Dictionary = diplomacy_controls[supplier]
		var agreed: bool = trade.diplomacy.agreements.get(supplier,false)
		var quantity := roundi(control.quantity.value)
		var button: Button = control.button
		control.quantity.visible = agreed
		if control.has("export_button"):
			var picker: OptionButton = control.export_price
			var prices := Diplomacy.price_options(supplier)
			var shown: Array = []
			for index in picker.item_count: shown.append(picker.get_item_metadata(index))
			if shown != prices:
				picker.clear()
				for price: float in prices:
					picker.add_item("Sell @ %dg" % roundi(price))
					picker.set_item_metadata(picker.item_count-1,price)
			picker.select(prices.find(trade.diplomacy.export_price(supplier)))
			var export_agreed: bool = trade.diplomacy.export_agreements.get(supplier,false)
			var free_stock: int = trade.diplomacy.available_export_stock(supplier,trade.economy)
			var waiting := 0
			var loaded := 0
			for order: Dictionary in trade.diplomacy.orders:
				if order.get("direction","") == "export" and order.resource == supplier:
					if order.get("hub",false):
						loaded += Diplomacy.carried(order)
						waiting += Diplomacy.hub_waiting(order)
					elif order.loaded: loaded += int(order.quantity)
					else: waiting += int(order.quantity)
			control.stock.text = "Stock %d · Free %d\nPickup %d · Cargo %d" % [trade.economy.stockpiles[supplier],free_stock,waiting,loaded]
			control.cancel_button.visible = waiting > 0
			control.cancel_button.text = "Cancel pickups (%d)" % waiting
			control.cancel_button.tooltip_text = "Cancels shipments whose cargo has not been loaded. Loaded cargo cannot be recalled."
			var most: int = maxi(Diplomacy.MIN_ORDER,free_stock/Diplomacy.MIN_ORDER*Diplomacy.MIN_ORDER)
			control.export_quantity.max_value = most
			control.export_quantity.visible = export_agreed
			var selling := roundi(control.export_quantity.value)
			var unit_gold: float = trade.diplomacy.export_price(supplier)
			control.export_quantity.tooltip_text = "Steps of %d, up to %d (unreserved stock %d)" % [Diplomacy.MIN_ORDER,most,free_stock]
			control.export_button.text = "Export · %dg" % roundi(selling*unit_gold) if export_agreed else "Exports · %dg" % roundi(Diplomacy.export_fee())
			control.export_button.disabled = (free_stock < selling or (hub.is_empty() and trade.diplomacy.trucks(world.forces).is_empty())) if export_agreed else trade.economy.gold < Diplomacy.export_fee()
			control.export_button.tooltip_text = "Export %d at %dg each = %dg. Up to %d now (unreserved stock %d).\n%s If production uses reserved stock first, the rest waits." % [selling,roundi(unit_gold),roundi(selling*unit_gold),free_stock/Diplomacy.MIN_ORDER*Diplomacy.MIN_ORDER,free_stock,"Stock leaves when a Cargo Truck loads it. Paid at the Export Hub; a destroyed truck's load earns nothing." if not hub.is_empty() else "Stock leaves at pickup. Paid at the map edge; destroyed cargo earns nothing."] if export_agreed else "One-time export agreement, separate from imports"
		if supplier == "fuel":
			control.standing.visible = agreed
			control.summary.text = "Standing order: %d Fuel/min (%dg/min)" % [
				trade.diplomacy.fuel_subscription,roundi(trade.diplomacy.fuel_subscription_cost())]
			control.decrease.disabled = trade.diplomacy.fuel_subscription == 0
		var resource := ""
		var unit_price := float(terms.unit_price)
		var level_error := ""
		if supplier == "uas":
			var picker: OptionButton = control.type
			resource = picker.get_item_metadata(picker.selected)
			unit_price = Diplomacy.UAS_IMPORT_PRICES[resource]
			var needed_level := 2 if resource.begins_with("uas_medium_") else (3 if resource.begins_with("uas_large_") else 1)
			if trade.production.uav_level() < needed_level:
				level_error = "Needs UAV Factory level %d" % needed_level
			picker.disabled = not agreed
		elif supplier == "basic_ammo":
			var picker: OptionButton = control.type
			resource = picker.get_item_metadata(picker.selected)
			unit_price = Diplomacy.BASIC_AMMO_IMPORT_PRICES[resource]
			var group: int = Diplomacy.BASIC_AMMO_IMPORT_GROUP[resource]
			control.quantity.step = group
			control.quantity.min_value = group
			if roundi(control.quantity.value) < group or roundi(control.quantity.value) % group != 0:
				control.quantity.value = maxi(group,roundi(control.quantity.value/float(group))*group)
			quantity = roundi(control.quantity.value)
			picker.disabled = not agreed
		if control.type != null:
			control.type.visible = agreed
		if agreed:
			button.text = "Import · %dg" % roundi(quantity*unit_price)
			var no_trucks: bool = trade.diplomacy.trucks(world.forces).is_empty() and not trade.diplomacy.imports_by_rail(world.forces,supplier)
			button.disabled = trade.economy.gold < quantity*unit_price or no_trucks or level_error != ""
			var price_tip := ("%.2fg per %s (groups of %d)" % [unit_price,terms.unit,Diplomacy.BASIC_AMMO_IMPORT_GROUP[resource]]) if supplier == "basic_ammo" else "%dg per %s" % [roundi(unit_price),terms.unit]
			button.tooltip_text = level_error if level_error != "" else ("No delivery trucks available" if no_trucks else price_tip)
		else:
			button.text = "Meet · %dg" % roundi(terms.meeting_fee)
			button.disabled = trade.economy.gold < terms.meeting_fee
			button.tooltip_text = "One-time meeting fee"
		var import_key: String = control.type.get_item_metadata(control.type.selected) if supplier in ["uas","basic_ammo"] else supplier
		var import_repeat: Button = control.repeat_import
		var import_running: int = trade.diplomacy.standing_quantity("import",import_key)
		import_repeat.visible = agreed and supplier != "fuel"
		import_repeat.text = "Repeating %d · stop" % import_running if import_running > 0 else "Repeat order"
		import_repeat.tooltip_text = "Orders %d every month (one minute) when Gold allows." % quantity if import_running == 0 else "Stops the standing import."
		if control.has("repeat_export"):
			var export_repeat: Button = control.repeat_export
			var export_running: int = trade.diplomacy.standing_quantity("export",supplier)
			export_repeat.visible = trade.diplomacy.export_agreements.get(supplier,false)
			export_repeat.text = "Repeating %d · stop" % export_running if export_running > 0 else "Repeat export"
			export_repeat.tooltip_text = "Exports %d every month (one minute) when free stock allows." % quantity if export_running == 0 else "Stops the standing export."

func _update_dozer() -> void:
	var lead: Dictionary = world.player_units()[world.selected_id]
	title.text = "Bulldozer  (%s)" % lead.id
	# The hint at the top of the screen carries the placement instructions.
	if placing == "": detail.text = ""
	elif Data.WORKS.has(placing): detail.text = "Placing %s" % Data.WORKS[placing].name
	elif Data.BUILDINGS.has(placing): detail.text = "Placing %s" % Data.BUILDINGS[placing].name
	else: detail.text = "Placing %s" % placing.replace("_"," ")
	detail.tooltip_text = "Choose a building, then click ground to place it. Ctrl queues more; Esc cancels."
	var gold: float = world.economy.gold
	work_buttons.pipeline.disabled = false
	work_buttons.pipeline.text = "Pipeline\n%.1fg / 5 m" % Production.OilNetwork.section_cost()
	work_buttons.pipeline.modulate = SELECT if placing == "pipeline" else Color.WHITE
	var rail_card: Button = work_buttons["rail_track"]
	var rail_gold: float = Rail.section_cost_gold()
	var rail_steel: int = Rail.section_cost_steel()
	var steel_stock: float = world.economy.stockpiles.get("steel",0.0)
	var short_rail := gold < rail_gold or steel_stock < float(rail_steel)
	rail_card.text = "Rail Track\n%dg · %d Stl%s" % [roundi(rail_gold),rail_steel,"\nNeeds Steel" if steel_stock < float(rail_steel) else ("\nNeeds %dg" % ceili(rail_gold) if gold < rail_gold else "\nper 25 m")]
	rail_card.disabled = short_rail
	rail_card.modulate = SELECT if placing == "rail_track" else Color.WHITE
	rail_card.tooltip_text = "Rail Track: %dg + %d Steel per started 25 m section (%ds build, %d HP).\nClick start then end (Ctrl+click to chain). Max 4%% slope, tightest curve 120 m." % [roundi(rail_gold),rail_steel,roundi(Rail.section_seconds()),roundi(Rail.section_health())]
	var road_card: Button = work_buttons["road"]
	var road: Dictionary = Data.WORKS.road
	road_card.text = "Road\n%s" % _price("road")
	road_card.disabled = gold < work_cost("road")
	road_card.modulate = SELECT if placing == "road" else Color.WHITE
	road_card.tooltip_text = "%s: %s" % [road.name,road.blurb]
	for kind: String in Data.WORK_ORDER:
		var work: Dictionary = Data.WORKS[kind]
		var work_card: Button = work_buttons[kind]
		var resume_work: bool = world.forces.work_sites.values().any(func(s): return s.kind == kind and s.get("side","blue") == "blue")
		var short_work: bool = gold < work_cost(kind) and not resume_work
		work_card.text = "%s\n%s%s" % [work.name,_price(kind),"\nNeeds %dg" % ceili(work_cost(kind)) if short_work else ""]
		work_card.disabled = short_work
		work_card.modulate = SELECT if placing == kind else Color.WHITE
		work_card.tooltip_text = "%s: %s\n%s%s" % [work.name,work.blurb,"Placeholder cost and time: not in the balance workbook yet." if work.get("placeholder",false) else "Cost and time from the balance workbook.",_work_tip(kind)]
	var staff_need := Production.staff_required()
	var workers_available: int = world.economy.working_age_count()
	for kind: String in BUILD_ORDER:
		var spec: Dictionary = Data.BUILDINGS[kind]
		var button: Button = build_buttons[kind]
		var short: bool = gold < spec.cost
		var unstaffed := Production.is_unstaffed(kind)
		var no_workers := not unstaffed and workers_available < staff_need
		var requirement: String = production.requirement_error(kind)
		if kind == "antiair_battery" and world.economy.stockpiles.get("advanced_munitions",0) < 1:
			requirement = "Needs 1 Advanced Munition"
		var short_requirement := "Needs supply" if requirement.length() > 18 else requirement
		if kind == "antiair_battery" and requirement != "": short_requirement = "Needs munition"
		var missing := production.missing_requirements(kind)
		if not missing.is_empty(): # Name the first missing building; the tooltip lists them all.
			short_requirement = "Needs %s" % missing[0] if missing.size() == 1 else "Needs %s +%d" % [missing[0],missing.size()-1]
		var status_line := ""
		if short_requirement != "":
			status_line = "\n"+short_requirement
		elif no_workers:
			status_line = "\nNeeds %d workers" % staff_need
		elif short and not (kind in ["helo_factory","air_factory"] and requirement != ""):
			status_line = "\nNeeds %dg" % ceili(spec.cost)
		button.text = "%s\n%dg · %ds%s" % ["AA Battery" if kind == "antiair_battery" else ("Munitions Foundry" if kind == "munitions_foundry" else spec.name),spec.cost,spec.seconds,status_line]
		button.disabled = short or no_workers or requirement != ""
		button.modulate = SELECT if placing == kind else Color.WHITE
		var makes_tip := "Makes: "+", ".join(spec.products.map(func(p): return Data.PRODUCTS[p].name)) if not spec.products.is_empty() else ("Rail hub and goods transfer (commissions empty)" if kind == "rail_station" else ("Makes: Bullets, Shells and Rockets" if kind == "basic_munitions_facility" else ("Field ammunition store and resupply depot" if kind == "ammo_cache" else "Makes: Diplomacy and imports")))
		button.tooltip_text = "%s · %d HP · %s%s\n%s" % [spec.name,spec.get("health",0),"unstaffed" if unstaffed else "%d workers" % staff_need,
			"\nRequires: "+", ".join(spec.get("requires",[]).map(func(id): return Data.BUILDINGS[id].name)) if not spec.get("requires",[]).is_empty() else "",makes_tip]
		if requirement != "": button.tooltip_text += "\n"+requirement
		elif no_workers: button.tooltip_text += "\nNeeds %d working-age workers" % staff_need
	for kind: String in build_buttons:
		ConstructionCard.refresh(build_buttons[kind],placing == kind)
	for kind: String in work_buttons:
		ConstructionCard.refresh(work_buttons[kind],placing == kind)

# ---------------------------------------------------------------- drones

# Launch a stocked UAS from the selected Drone Infantry. Intact returns replenish stock;
# the active ISR/Attack slot can be recalled from its corresponding card.
func launch_drone(role: String, size := "small") -> void:
	# Group command: every selected squad launches (or, if the card shows the drone up, recalls) its own.
	var slot := "fpv" if role == "fiber" else role
	var lead := _drone_lead(slot)
	var spec: Dictionary = world.forces.drone_spec(role,size)
	var squads: Array[Dictionary] = _group().filter(_is_squad)
	# Eyes Everywhere: the ISR card launches the second drone first, then recalls both.
	if lead.get("drones",{}).has(slot) and not (slot == "isr" and world.forces.launch_error(lead.id,role,size) == ""):
		var recalled: Array[String] = []
		for squad: Dictionary in squads:
			for key: String in ([slot,"isr2"] if slot == "isr" else [slot]):
				if not squad.drones.has(key): continue
				var id: String = squad.drones[key]
				_stop_auto_search(id)
				if world.forces.recall_drone(id): recalled.append(id)
		if not recalled.is_empty():
			world.notify("%s returning" % ", ".join(recalled))
		refresh()
		return
	var required_level: int = spec.get("level",4)
	var launched: Array[String] = []
	var error := ""
	for squad: Dictionary in squads:
		var failure: String = world.forces.launch_error(squad.id,role,size)
		if failure == "" and production.uav_level() < required_level:
			failure = "Needs UAV Factory level %d" % required_level
		var drone := ""
		if failure == "":
			drone = world.forces.launch_drone(squad.id,role,size)
			if drone == "": failure = "No %s in stock" % spec.name
		if drone != "":
			launched.append(drone)
		elif error == "":
			error = failure
	if launched.is_empty():
		world.notify(error)
	elif launched.size() == 1:
		world.notify("%s launched: %s. Select it to fly it." % [spec.name,launched[0]])
	else:
		world.notify("%d %s launched: %s" % [launched.size(),spec.name,", ".join(launched)])
	refresh()

func drop_payload(what: String) -> void:
	var error: String = DroneTech.drop(world.forces,world.selected_id,what)
	world.notify(error if error != "" else ("Jammer dropped" if what == "jammer" else "Two attack drones released"))
	refresh()

func recall_drone() -> void:
	var recalled := 0
	for id: String in world.selected_units():
		_stop_auto_search(id)
		if world.forces.recall_drone(id): recalled += 1
	if recalled > 0:
		world.notify("%s returning" % world.selected_id if recalled == 1 else "%d drones returning" % recalled)
	refresh()

# The UAV sizes the selected squads can fly: Drone Infantry any size, a UAS Team only its own.
func _group_drone_sizes() -> Array:
	var squads := _group().filter(_is_squad)
	return Data.UAV_SIZES.filter(func(size): return squads.any(func(u): return u.get("drone_size","small") == size))

func _add_drone_cards(sizes: Array) -> void:
	var attack: bool = _group().any(func(u): return _is_squad(u) and u.get("variant","") not in world.forces.SCOUT_DRONE_VEHICLES)
	for size: String in sizes:
		for role: String in ["isr","fpv"]:
			if role == "fpv" and not attack: continue
			var key := "%s_%s" % [role,size]
			drone_buttons[key] = _card("Launch_"+key,"drone_"+size+"_"+("isr" if role == "isr" else "attack"),launch_drone.bind(role,size))
		if size == "small" and attack and world.forces.research[world.player_side()].has("fiber_fpv"):
			drone_buttons["fiber_small"] = _card("Launch_fiber_small","drone_small_attack",launch_drone.bind("fiber","small"))
	for role: String in ["isr","fpv"]:
		if role == "fpv" and not attack: continue
		drone_buttons["goto"+role] = _card("GoTo_"+role,"drone_infantry",go_to_drone.bind(role))
	drone_buttons["resume_search"] = _card("ResumeSearch","order_search",resume_search)
	drone_buttons["auto_search"] = _card("AutoSearch","order_search",toggle_auto_search)

func _update_drone_squad() -> void:
	var lead := _drone_lead()
	title.text = "%s  (%s)" % [Data.PRODUCTS.get(lead.get("variant",""),{}).get("name","Drone Infantry"),lead.id]
	var out: bool = not lead.drones.is_empty()
	detail.text = "Drones up · holding" if out else ""
	var mobile: bool = lead.get("has_drone",false) and world.forces.technology(lead,"ground_control")
	if out and mobile: detail.text = "Drones up · half speed"
	detail.tooltip_text = "Select a drone to fly it, or click its active card to recall it." if out \
		else "Stop the squad, then launch from stock. %s up. %s ISR and one Attack drone at a time." % ["It moves at half speed with a drone" if mobile else "It cannot move with a drone","Two" if world.forces.technology(lead,"eyes") else "One"]
	if lead.get("variant","") in world.forces.SCOUT_DRONE_VEHICLES:
		detail.text = "Scout ISR up / holding" if out else "Scout ISR ready / launch from stock"
		detail.tooltip_text = "One small ISR per formation. Stop to launch; the vehicle holds until the drone returns or is lost. Select the drone to scout ahead, or recall it with its active card."
	if world.forces.has_method("ammo_summary"):
		var ammo_text: String = world.forces.ammo_summary(lead)
		if ammo_text != "":
			detail.text = (detail.text + "\n" if detail.text != "" else "") + ammo_text
	_update_drone_cards()

func _update_drone_cards() -> void:
	for key: String in drone_buttons:
		if key in ["build_ammo_cache","auto_resupply","deposit_ammo"]:
			continue
		if key == "auto_search":
			_update_auto_search()
			continue
		if key == "resume_search":
			var squads := _search_squads()
			drone_buttons[key].visible = squads.any(func(u): return not _searching(u))
			drone_buttons[key].text = "Resume search"
			drone_buttons[key].tooltip_text = "Send the ISR drone back to the last search area, launching a fresh one if it has landed."
			continue
		if key.begins_with("goto"):
			var role := key.trim_prefix("goto")
			drone_buttons[key].text = "Go to %s UAV" % ("ISR" if role == "isr" else "Attack")
			drone_buttons[key].disabled = not world.player_units().has(_drone_lead(role).get("drones",{}).get(role,""))
			continue
		var parts := key.split("_")
		if parts.size() != 2:
			continue
		var role: String = parts[0]
		var size: String = parts[1]
		var slot := "fpv" if role == "fiber" else role
		var lead := _first_where(func(u): return _is_squad(u) and u.get("drone_size","small") == size and (role == "isr" or u.get("variant","") not in world.forces.SCOUT_DRONE_VEHICLES))
		if lead.is_empty(): continue
		var spec: Dictionary = world.forces.drone_spec(role,size)
		var button: Button = drone_buttons[key]
		var required_level: int = spec.get("level",4)
		var second: bool = slot == "isr" and lead.drones.has("isr") and world.forces.launch_error(lead.id,role,size) == ""
		if lead.drones.has(slot) and not second:
			var drone: Dictionary = world.player_units().get(lead.drones[slot],{})
			var returning: bool = drone.get("mode","") == "returning"
			var current_size: String = drone.get("drone_size","small")
			button.text = "%s %s\n%ds left" % [spec.name,"returning" if returning else "up · Recall",ceili(drone.get("time_left",0.0))] if current_size == size else "%s up\n%s UAV" % [role.capitalize(),current_size.capitalize()]
			if lead.get("variant","") in world.forces.SCOUT_DRONE_VEHICLES:
				button.text = "%s\n%ds left" % ["ISR returning" if returning else "Recall ISR",ceili(drone.get("time_left",0.0))]
			button.disabled = returning or current_size != size
		else:
			var stock: int = world.forces.drone_stock_count(lead,spec.stock)
			var locked: bool = production.uav_level() < required_level
			button.text = "%s %s\nStock %d%s" % [size.capitalize(),{"isr":"ISR","fpv":"FPV","fiber":"Fiber"}[role],stock," · 1 up" if second else (" · L%d" % required_level if locked else "")]
			button.disabled = locked or world.forces.launch_error(lead.id,role,size) != ""
		button.tooltip_text = "%s · %ds · stock %d" % [spec.name,spec.seconds,world.forces.drone_stock_count(lead,spec.stock)]

# Squads behind the selection (a selected drone stands for its squad).
func _selected_squads() -> Array:
	var units: Dictionary = world.player_units()
	var squads: Array = []
	for id: String in world.selected_units():
		var unit: Dictionary = units.get(id,{})
		if unit.get("drone_role","") != "": unit = units.get(unit.get("operator",""),{})
		if _is_squad(unit) and not squads.has(unit): squads.append(unit)
	return squads

func _update_auto_search() -> void:
	var squads := _selected_squads()
	var on: bool = not squads.is_empty() and squads.all(func(u): return u.get("isr_auto",false))
	var button: Button = drone_buttons.auto_search
	button.text = "Auto search
%s" % ("on" if on else "off")
	button.tooltip_text = "Launch an ISR drone whenever one is ready and sweep the last search area, or the whole operating range. The squad cannot move while its drone is up; recalling the drone turns this off."
	button.modulate = SELECT if on else Color.WHITE

# Turns auto search on for the selected squads, or off when every one already has it.
func toggle_auto_search() -> void:
	var squads := _selected_squads()
	var on: bool = not squads.all(func(u): return u.get("isr_auto",false))
	var count := 0
	var error := "No drones"
	for squad: Dictionary in squads:
		var needed: int = world.forces.drone_spec("isr",squad.get("drone_size","small")).get("level",4)
		if on and production.uav_level() < needed:
			error = "Needs UAV Factory level %d" % needed
			continue
		var failure: String = world.forces.set_auto_search(squad.id,on)
		if failure == "": count += 1
		else: error = failure
	world.notify("Auto search %s" % ("on" if on else "off") if count > 0 else error)
	refresh()

# A recall by hand ends auto search, or the squad would launch again at once.
func _stop_auto_search(drone_id: String) -> void:
	var drone: Dictionary = world.player_units().get(drone_id,{})
	if drone.get("drone_role","") == "isr": world.forces.set_auto_search(drone.get("operator",""),false)

# Squads behind the selection (a selected drone stands for its squad) that remember a search area.
func _search_squads() -> Array:
	var units: Dictionary = world.player_units()
	var squads: Array = []
	for id: String in world.selected_units():
		var unit: Dictionary = units.get(id,{})
		if unit.get("drone_role","") != "": unit = units.get(unit.get("operator",""),{})
		if unit.has("search_area") and not squads.has(unit): squads.append(unit)
	return squads

func _searching(squad: Dictionary) -> bool:
	return world.player_units().get(squad.get("drones",{}).get("isr",""),{}).has("search")

func resume_search() -> void:
	var count := 0
	var error := "No search area yet"
	for squad: Dictionary in _search_squads():
		if _searching(squad): continue
		var needed: int = world.forces.drone_spec("isr",squad.search_area.size).get("level",4)
		if not squad.drones.has("isr") and production.uav_level() < needed:
			error = "Needs UAV Factory level %d" % needed
			continue
		var failure: String = world.forces.resume_search(squad.id)
		if failure == "": count += 1
		else: error = failure
	world.notify("Resuming search" if count > 0 else error)
	refresh()

func go_to_drone(role: String) -> void:
	var drone: String = _drone_lead(role).get("drones",{}).get(role,"")
	if not world.player_units().has(drone):
		return
	world.focus = World.to_metres(world.player_units()[drone].position)
	world._update_camera()
	world.select_unit(drone)
	selected = ""
	refresh()

# Miner Vehicle: gold carried out of capacity, and a card that sends it to the Gold Mine early.
func deliver_gold() -> void:
	var error := ""
	var sent := 0
	for unit: Dictionary in _group():
		if not unit.get("miner",false): continue
		var result: String = world.mining.deliver_early(unit,world.forces,production)
		if result == "": sent += 1
		elif error == "": error = result
	if sent == 0 and error != "":
		world.notify(error)

func _update_miner() -> void:
	var lead := _lead()
	var job: Dictionary = lead.get("mining",{"state":"idle","load":0.0})
	var resource: String = lead.get("resource","gold")
	var sink: String = world.mining.SINK_NAMES.get(resource,"Gold Mine")
	var material: String = world.mining.RESOURCE_NAMES.get(resource,"Gold")
	var states := {"idle":"Idle","to_deposit":"Heading to a deposit","loading":"Loading","to_mine":"Hauling to the %s" % sink}
	title.text = "Miner Vehicle  (%s)" % lead.id
	var mine: Dictionary = world.mining.nearest_sink(production,resource,lead.position)
	detail.text = "%s %d / %d · %s%s" % [material,floori(job.load),int(world.mining.CAPACITY),states.get(job.state,"Idle"),"" if not mine.is_empty() else "\nBuild a %s to start mining." % sink]
	detail.text += "\nDeposit: %s" % job.get("deposit","automatic")
	var crowd: Dictionary = world.mining.crowd_info(lead,world.player_units())
	if crowd.count > 1:
		detail.text += "\nCrowded: %d Miners here" % crowd.count
		if crowd.factor < 1.0:
			detail.text += " · this one loads at %d%%" % roundi(crowd.factor*100.0)
	detail.tooltip_text = "Right-click a deposit to assign it. The first %d Miners at a deposit load at full rate; each extra Miner adds %d%% less than the one before. Send extras to another deposit." % [world.mining.FULL_MINERS,roundi(world.mining.CROWD_LOSS*100.0)]
	var button: Button = drone_buttons["deliver"]
	button.text = "Deliver now\n%d %s" % [floori(job.load),material.to_lower()]
	button.disabled = job.load < 1.0 or mine.is_empty() or job.state == "to_mine"
	button.tooltip_text = "Haul what it carries to the %s now instead of waiting for a full load." % sink

const CARGO_STEPS := {"gold":25,"fuel":1,"steel":1,"semiconductor_chips":5,"advanced_munitions":1,
	"ammo_bullets":100,"ammo_rockets":20,"ammo_shells":10}

func cargo_manifest() -> Array:
	var explicit := []
	for good: String in cargo_priority:
		var qty := int(cargo_manifest_qty.get(good,0))
		if qty > 0:
			explicit.append({"good":good,"amount":qty})
	if not explicit.is_empty():
		return explicit
	return _manifest_from_cfg(cargo_priority+Rail.UAV_GOODS,{})

func _cargo_step(slot: int, direction: int) -> void:
	var good: String = cargo_priority[slot]
	var step: int = int(CARGO_STEPS.get(good,1))*direction
	var next_qty := maxi(0,int(cargo_manifest_qty.get(good,0))+step)
	if direction > 0:
		var without := cargo_manifest_qty.duplicate()
		without[good] = 0
		next_qty = mini(next_qty,Rail.max_addable(without,good))
	cargo_manifest_qty[good] = next_qty
	refresh()

func _cargo_max(slot: int) -> void:
	var good: String = cargo_priority[slot]
	var current := int(cargo_manifest_qty.get(good,0))
	var addable := Rail.max_addable(cargo_manifest_qty,good)
	cargo_manifest_qty[good] = current+addable
	refresh()

func _cargo_promote(slot: int) -> void:
	if slot <= 0 or slot >= cargo_priority.size():
		return
	var g: String = cargo_priority[slot]
	cargo_priority[slot] = cargo_priority[slot-1]
	cargo_priority[slot-1] = g
	refresh()

func _cargo_clear_manifest() -> void:
	for good: String in cargo_manifest_qty.keys():
		cargo_manifest_qty[good] = 0
	refresh()

func _cargo_source_selected(index: int) -> void:
	var picker: OptionButton = cargo_controls.get("source")
	if picker != null and index >= 0 and index < picker.item_count:
		cargo_source_id = String(picker.get_item_metadata(index))
	refresh()

func _cargo_dest_selected(index: int) -> void:
	var picker: OptionButton = cargo_controls.get("dest")
	if picker != null and index >= 0 and index < picker.item_count:
		cargo_dest_id = String(picker.get_item_metadata(index))
	refresh()

func _cargo_dispatch(pickup := false) -> void:
	var trucks: Array = world.selected_units().filter(func(id): return world.player_units().get(id,{}).get("cargo_truck",false))
	if trucks.is_empty():
		return
	var sent := 0
	var error := ""
	var manifest := cargo_manifest()
	for id: String in trucks:
		var err: String
		if pickup:
			err = world.forces.order_freight_pickup(id,cargo_source_id,manifest)
		else:
			err = world.forces.order_freight_trip(id,cargo_source_id,cargo_dest_id,manifest)
		if err == "":
			sent += 1
		elif error == "":
			error = err
	world.notify("Dispatched %d Cargo Truck(s)" % sent if sent > 0 else error)
	refresh()

# "Shuttle" repeats the trip; "Return" sets what it brings back (the list above, or nothing).
func _shuttle_row(box: VBoxContainer, on_shuttle: Callable, on_return: Callable) -> Array:
	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation",3)
	box.add_child(row)
	var buttons := []
	for spec: Array in [["Shuttle",62,on_shuttle,"Repeat: load the list below at From, unload at To, load the return list there and come back. Press again to change a running shuttle."],
			["Return: none",150,on_return,"What the shuttle loads at To for the way back. Click to use the list below; click again for nothing."]]:
		var button := Button.new()
		button.text = spec[0]
		button.custom_minimum_size = Vector2(spec[1],24)
		button.clip_text = true
		button.focus_mode = Control.FOCUS_NONE
		button.add_theme_font_size_override("font_size",11)
		button.tooltip_text = spec[3]
		button.pressed.connect(spec[2])
		row.add_child(button)
		buttons.append(button)
	return buttons

static func _return_text(manifest: Variant) -> String:
	if manifest == null:
		return "Return: none"
	var amounts := {}
	for item: Dictionary in manifest:
		if int(item.amount) < 999999:
			amounts[item.good] = item.amount
	return "Return: %s" % ("all goods" if amounts.is_empty() else Rail.freight_summary(amounts))

func _cargo_toggle_return() -> void:
	cargo_return = cargo_manifest() if cargo_return == null else null
	refresh()

func _train_toggle_return() -> void:
	train_return = train_manifest() if train_return == null else null
	refresh()

func _cargo_send_shuttle() -> void:
	var sent := 0
	var error := ""
	for id: String in world.selected_units():
		if not world.player_units().get(id,{}).get("cargo_truck",false):
			continue
		var err: String = world.forces.order_freight_shuttle(id,cargo_source_id,cargo_dest_id,cargo_manifest(),cargo_return,
			{"loading":cargo_loading,"timeout":cargo_timeout,"waypoints":cargo_waypoints})
		if err == "":
			sent += 1
		elif error == "":
			error = err
	world.notify("%d Cargo Truck(s) running a shuttle" % sent if sent > 0 else error)
	refresh()

func _cargo_alert(id: String, message: String) -> void:
	world.notify("Cargo Truck %s: %s" % [id,message])

func _cargo_capture_path() -> void:
	var points: PackedVector2Array = _lead().get("route",PackedVector2Array())
	if points.size() > 128:
		world.notify("Use a shorter queued path (128 waypoints maximum)")
		return
	cargo_waypoints = points.duplicate()
	# Clicking the destination building is useful when planning; its handoff replaces that final point.
	var dest: Dictionary = world.forces.freight_endpoint(cargo_dest_id)
	if not dest.is_empty() and not cargo_waypoints.is_empty() and world.forces._rect_distance(dest.rect,cargo_waypoints[-1]) <= Rail.CARGO_HANDOFF_MARGIN:
		cargo_waypoints.remove_at(cargo_waypoints.size()-1)
	world.notify("Shuttle path captured: %d waypoints; return follows them in reverse" % cargo_waypoints.size())
	refresh()

func _cargo_clear_path() -> void:
	cargo_waypoints.clear()
	refresh()

func _cargo_loading_selected(index: int) -> void:
	cargo_loading = ["available","full","timeout"][index]
	refresh()

func _train_send_shuttle() -> void:
	if selected_train == "":
		return
	var err: String = world.forces.order_train_shuttle(selected_train,train_source_id.trim_prefix("station:"),train_dest_id.trim_prefix("station:"),train_manifest(),train_return)
	world.notify("Train %s running a shuttle" % selected_train if err == "" else err)
	refresh()

func _cargo_cancel() -> void:
	for id: String in world.selected_units():
		if world.player_units().get(id,{}).get("cargo_truck",false):
			world.forces.cancel_freight(id)
	world.cancel_order()
	refresh()

func _build_cargo_truck() -> void:
	var grid := GridContainer.new()
	grid.name = "CargoOrders"
	grid.columns = 2
	grid.add_theme_constant_override("h_separation",0)
	grid.add_theme_constant_override("v_separation",0)
	cards.add_child(grid)
	var specs := [
		["move","Move","order_move",world.begin_order.bind("move")],
		["freight_pickup","Pick up","cargo_truck",world.begin_order.bind("freight_pickup")],
		["freight_deliver","Deliver","rail_station",world.begin_order.bind("freight_deliver")],
		["cancel_freight","Cancel","",_cargo_cancel],
	]
	for spec: Array in specs:
		var btn := Button.new()
		btn.name = "Cargo_"+spec[0]
		if spec[2] != "":
			btn.icon = Icons.icon(spec[2])
		btn.focus_mode = Control.FOCUS_NONE
		btn.text = spec[1]
		ConstructionCard.prepare(btn,ConstructionCard.TILE,true)
		btn.pressed.connect(spec[3])
		grid.add_child(btn)
		if spec[0] in ["move","freight_pickup","freight_deliver"]:
			order_buttons[spec[0]] = btn
		else:
			drone_buttons[spec[0]] = btn
	var box := VBoxContainer.new()
	box.name = "CargoManifest"
	box.add_theme_constant_override("separation",3)
	cards.add_child(box)
	var trip_row := HBoxContainer.new()
	trip_row.add_theme_constant_override("separation",4)
	box.add_child(trip_row)
	var shuttle_row := _shuttle_row(box,_cargo_send_shuttle,_cargo_toggle_return)
	var haul := Button.new()
	haul.name = "CargoHaul"
	haul.custom_minimum_size = Vector2(76,24)
	haul.focus_mode = Control.FOCUS_NONE
	haul.add_theme_font_size_override("font_size",11)
	haul.pressed.connect(_cargo_toggle_haul)
	haul.tooltip_text = "On: this truck supplies factories and collects from producers. Any order you give turns it off."
	shuttle_row[0].get_parent().add_child(haul)
	var loading_row := HBoxContainer.new()
	box.add_child(loading_row)
	var loading := OptionButton.new()
	loading.custom_minimum_size = Vector2(192,24)
	loading.focus_mode = Control.FOCUS_NONE
	loading.add_theme_font_size_override("font_size",11)
	for label: String in ["Load: available","Load: full","Load: full / timeout"]: loading.add_item(label)
	loading.tooltip_text = "Shuttles only. Full waits for the cargo list, capped by truck capacity and destination room. Empty list: fill with any compatible goods. The timeout starts after handling."
	loading.item_selected.connect(_cargo_loading_selected)
	loading_row.add_child(loading)
	var timeout := SpinBox.new()
	timeout.min_value = 1.0
	timeout.max_value = 3600.0
	timeout.value = cargo_timeout
	timeout.suffix = "s"
	timeout.custom_minimum_size = Vector2(90,24)
	timeout.add_theme_font_size_override("font_size",11)
	timeout.value_changed.connect(func(value: float): cargo_timeout = value)
	loading_row.add_child(timeout)
	var path_row := HBoxContainer.new()
	box.add_child(path_row)
	var use_path := Button.new()
	use_path.text = "Use queued path"
	use_path.focus_mode = Control.FOCUS_NONE
	use_path.add_theme_font_size_override("font_size",11)
	use_path.tooltip_text = "Plan from From toward To: Move, then Shift+right-click each waypoint. Capture the lead truck's remaining path here before pressing Shuttle. The return reverses this path."
	use_path.pressed.connect(_cargo_capture_path)
	path_row.add_child(use_path)
	var clear_path := Button.new()
	clear_path.text = "Clear"
	clear_path.focus_mode = Control.FOCUS_NONE
	clear_path.add_theme_font_size_override("font_size",11)
	clear_path.pressed.connect(_cargo_clear_path)
	path_row.add_child(clear_path)
	var path_label := Label.new()
	path_label.add_theme_font_size_override("font_size",11)
	path_row.add_child(path_label)
	var from_lbl := Label.new()
	from_lbl.text = "From"
	from_lbl.add_theme_font_size_override("font_size",11)
	trip_row.add_child(from_lbl)
	var source := OptionButton.new()
	source.name = "CargoSource"
	source.clip_text = true
	source.fit_to_longest_item = false
	source.custom_minimum_size = Vector2(106,24)
	source.focus_mode = Control.FOCUS_NONE
	source.add_theme_font_size_override("font_size",11)
	source.item_selected.connect(_cargo_source_selected)
	trip_row.add_child(source)
	var to_lbl := Label.new()
	to_lbl.text = "To"
	to_lbl.add_theme_font_size_override("font_size",11)
	trip_row.add_child(to_lbl)
	var dest := OptionButton.new()
	dest.name = "CargoDest"
	dest.clip_text = true
	dest.fit_to_longest_item = false
	dest.custom_minimum_size = Vector2(106,24)
	dest.focus_mode = Control.FOCUS_NONE
	dest.add_theme_font_size_override("font_size",11)
	dest.item_selected.connect(_cargo_dest_selected)
	trip_row.add_child(dest)
	var send_btn := Button.new()
	send_btn.name = "SendCargoTrip"
	send_btn.text = "Send Trip"
	send_btn.custom_minimum_size = Vector2(70,24)
	send_btn.focus_mode = Control.FOCUS_NONE
	send_btn.add_theme_font_size_override("font_size",11)
	send_btn.pressed.connect(_cargo_dispatch)
	trip_row.add_child(send_btn)
	var pickup := Button.new()
	pickup.name = "CargoPickup"
	pickup.text = "Pick up"
	pickup.tooltip_text = "Load the selected goods at From and wait there."
	pickup.focus_mode = Control.FOCUS_NONE
	pickup.add_theme_font_size_override("font_size",11)
	trip_row.add_child(pickup)
	pickup.pressed.connect(_cargo_dispatch.bind(true))
	var auto_btn := Button.new()
	auto_btn.name = "CargoAuto"
	auto_btn.text = "Auto"
	auto_btn.tooltip_text = "Reset amounts to Auto (load available goods in priority order)"
	auto_btn.custom_minimum_size = Vector2(40,24)
	auto_btn.focus_mode = Control.FOCUS_NONE
	auto_btn.add_theme_font_size_override("font_size",11)
	auto_btn.pressed.connect(_cargo_clear_manifest)
	trip_row.add_child(auto_btn)
	var rows := []
	for slot in cargo_priority.size():
		var row := HBoxContainer.new()
		row.add_theme_constant_override("separation",3)
		box.add_child(row)
		var up := Button.new()
		up.text = "↑"
		up.tooltip_text = "Raise loading priority"
		up.custom_minimum_size = Vector2(22,22)
		up.focus_mode = Control.FOCUS_NONE
		up.add_theme_font_size_override("font_size",11)
		up.disabled = slot == 0
		up.pressed.connect(_cargo_promote.bind(slot))
		row.add_child(up)
		var name_lbl := Label.new()
		name_lbl.custom_minimum_size = Vector2(104,22)
		name_lbl.add_theme_font_size_override("font_size",11)
		row.add_child(name_lbl)
		var minus := Button.new()
		minus.text = "−"
		minus.custom_minimum_size = Vector2(24,22)
		minus.focus_mode = Control.FOCUS_NONE
		minus.add_theme_font_size_override("font_size",11)
		minus.pressed.connect(_cargo_step.bind(slot,-1))
		row.add_child(minus)
		var qty_lbl := Label.new()
		qty_lbl.custom_minimum_size = Vector2(78,22)
		qty_lbl.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		qty_lbl.add_theme_font_size_override("font_size",11)
		row.add_child(qty_lbl)
		var plus := Button.new()
		plus.text = "+"
		plus.custom_minimum_size = Vector2(24,22)
		plus.focus_mode = Control.FOCUS_NONE
		plus.add_theme_font_size_override("font_size",11)
		plus.pressed.connect(_cargo_step.bind(slot,1))
		row.add_child(plus)
		var max_btn := Button.new()
		max_btn.text = "Max"
		max_btn.custom_minimum_size = Vector2(36,22)
		max_btn.focus_mode = Control.FOCUS_NONE
		max_btn.add_theme_font_size_override("font_size",11)
		max_btn.pressed.connect(_cargo_max.bind(slot))
		row.add_child(max_btn)
		rows.append({"name":name_lbl,"qty":qty_lbl,"plus":plus,"minus":minus,"max":max_btn})
	cargo_controls = {"source":source,"dest":dest,"send":send_btn,"pickup":pickup,"auto":auto_btn,"rows":rows,"shuttle":shuttle_row[0],"return":shuttle_row[1],"haul":haul,
		"loading":loading,"timeout":timeout,"path":use_path,"clear_path":clear_path,"path_label":path_label}

# Turns hauling on for the selected trucks, or off when the lead truck already hauls.
func _cargo_toggle_haul() -> void:
	var on: bool = not _lead().get("haul",true)
	for id: String in world.selected_units():
		world.forces.set_hauling(id,on)
	refresh()

func _update_cargo_truck() -> void:
	var lead := _lead()
	_update_transport(lead)
	title.text = ""
	var freight: Dictionary = Rail.clean_freight(lead.get("freight",{}))
	var cars: float = Rail.freight_boxcars(freight,true)
	var cap: float = Rail.cargo_truck_boxcars()
	var task := "Idle"
	if lead.has("freight_order"):
		var fo: Dictionary = lead.freight_order
		var ph := String(fo.get("phase",""))
		if ph == "load": task = "Loading %ds" % ceili(float(fo.get("timer",0.0)))
		elif ph == "unload": task = "Unloading %ds" % ceili(float(fo.get("timer",0.0)))
		elif ph == "move_load": task = "Heading to pickup"
		elif ph == "move_unload": task = "Hauling to dropoff"
		if fo.get("auto",false): task = "Shuttle · "+task
		if fo.has("waiting"): task = String(fo.waiting)
		if fo.get("loading","") == "timeout" and fo.has("load_wait") and fo.has("waiting"):
			task += " (%ds)" % ceili(maxf(0.0,float(fo.timeout)-float(fo.load_wait)))
		if fo.get("auto",false):
			task += "\nPath: %d/%d · %s" % [int(fo.get("waypoint_index",0)),fo.get("waypoints",[]).size(),String(fo.get("loading","available"))]
		if fo.has("haul"):
			var target: Dictionary = world.forces.freight_endpoint("building:"+String(fo.haul))
			task = "%s · %s" % [target.get("label","Hauling"),task]
	detail.text = "Load: %.2f / %.0f cars\n%s\nTask: %s" % [cars,cap,Rail.freight_summary(freight),task]
	detail.tooltip_text = "Right-click a Base or Station to %s.\n" % ("deliver" if not freight.is_empty() else "pick up")
	detail.tooltip_text += "1 boxcar = %dg / %d Fuel / %d Stl / %d Chp / %d Mun. Truck holds %.0f cars; %ds load/unload." % [
		int(Rail.boxcar_capacity("gold")),int(Rail.boxcar_capacity("fuel")),int(Rail.boxcar_capacity("steel")),
		int(Rail.boxcar_capacity("semiconductor_chips")),int(Rail.boxcar_capacity("advanced_munitions")),
		cap,roundi(Rail.cargo_handling_seconds())]
	detail.tooltip_text += "\nFull ammunition load: %d bullets, %d rockets or %d shells." % [
		Rail.max_addable({},"ammo_bullets"),Rail.max_addable({},"ammo_rockets"),Rail.max_addable({},"ammo_shells")]
	if cargo_controls.is_empty():
		return
	var endpoints: Array[Dictionary] = world.forces.cargo_endpoints()
	var source: OptionButton = cargo_controls.source
	var dest: OptionButton = cargo_controls.dest
	var sig: String = "|".join(endpoints.map(func(e): return e.id+":"+e.label))
	if String(source.get_meta("sig","")) != sig:
		source.clear()
		dest.clear()
		for i in endpoints.size():
			var ep: Dictionary = endpoints[i]
			source.add_item(ep.label,i)
			source.set_item_metadata(i,ep.id)
			dest.add_item(ep.label,i)
			dest.set_item_metadata(i,ep.id)
		source.set_meta("sig",sig)
	var ids: Array = endpoints.map(func(e): return e.id)
	if cargo_source_id == "" or not ids.has(cargo_source_id):
		cargo_source_id = ids[0] if not ids.is_empty() else ""
	if cargo_dest_id == "" or not ids.has(cargo_dest_id) or (cargo_dest_id == cargo_source_id and ids.size() > 1):
		cargo_dest_id = ids[1] if ids.size() > 1 and ids[0] == cargo_source_id else (ids[0] if not ids.is_empty() else "")
	for i in source.item_count:
		if String(source.get_item_metadata(i)) == cargo_source_id:
			source.select(i)
	for i in dest.item_count:
		if String(dest.get_item_metadata(i)) == cargo_dest_id:
			dest.select(i)
	var src_inv: Dictionary = world.forces.endpoint_inventory(cargo_source_id) if cargo_source_id != "" else {}
	var manifest_cars: float = Rail.freight_boxcars(cargo_manifest_qty,true)
	var auto_mode := manifest_cars <= 0.00001
	var send_btn: Button = cargo_controls.send
	send_btn.disabled = cargo_source_id == "" or cargo_dest_id == "" or cargo_source_id == cargo_dest_id
	cargo_controls.pickup.disabled = cargo_source_id == ""
	send_btn.text = "Trip Auto" if auto_mode else "Trip %.2fc" % manifest_cars
	cargo_controls.auto.disabled = auto_mode
	cargo_controls.shuttle.disabled = send_btn.disabled
	cargo_controls["return"].text = _return_text(cargo_return)
	cargo_controls.haul.text = "Haul: %s" % ("on" if lead.get("haul",true) else "off")
	cargo_controls.loading.select(["available","full","timeout"].find(cargo_loading))
	cargo_controls.timeout.editable = cargo_loading == "timeout"
	cargo_controls.path.disabled = lead.get("route",PackedVector2Array()).is_empty() or lead.has("freight_order")
	cargo_controls.clear_path.disabled = cargo_waypoints.is_empty()
	cargo_controls.path_label.text = "%d points" % cargo_waypoints.size()
	cargo_controls.path_label.tooltip_text = "Outbound: %s\nReturn: reverse order" % str(cargo_waypoints)
	drone_buttons["cancel_freight"].disabled = not lead.has("freight_order") and lead.destination == null
	var rows: Array = cargo_controls.rows
	for slot in mini(rows.size(),cargo_priority.size()):
		var good: String = cargo_priority[slot]
		var r: Dictionary = rows[slot]
		var qty_lbl: Label = r.qty
		var minus_btn: Button = r.minus
		var plus_btn: Button = r.plus
		var max_btn: Button = r.max
		var avail := int(src_inv.get(good,0))
		var qty := int(cargo_manifest_qty.get(good,0))
		r.name.text = "%d. %s (%d)" % [slot+1,Rail.CARGO_LABELS.get(good,good),avail]
		qty_lbl.text = "Auto" if qty == 0 else "%d (%.2fc)" % [qty,float(qty)/Rail.truck_boxcar_capacity(good)]
		minus_btn.disabled = qty <= 0
		var fit := Rail.max_addable(cargo_manifest_qty,good)
		plus_btn.disabled = fit <= 0
		max_btn.disabled = fit <= 0

func buy_train_at_station() -> void:
	if selected == "":
		return
	var err: String = world.forces.order_buy_train(selected,world.economy)
	world.notify("Purchasing train at %s (30s · 200g + 20 Steel)" % selected if err == "" else err)
	refresh()

func train_manifest() -> Array:
	return _manifest_from_cfg(train_priority,train_manifest_qty)

static func _manifest_from_cfg(priority: Array[String], qtys: Dictionary) -> Array:
	var explicit := []
	for good: String in priority:
		var q := int(qtys.get(good,0))
		if q > 0:
			explicit.append({"good":good,"amount":q})
	if not explicit.is_empty():
		return explicit
	var auto := []
	for good: String in priority:
		auto.append({"good":good,"amount":999999})
	return auto

func _train_step(slot: int, direction: int) -> void:
	var tr: Dictionary = world.forces.rail.trains.get(selected_train,{})
	var max_cars := maxf(0.0,Rail.train_boxcars()-float(tr.get("passengers",[]).size())*Rail.PASSENGER_BOXCARS)
	var good: String = train_priority[slot]
	var step_amt: int = int(CARGO_STEPS.get(good,1))*direction
	var next_qty := maxi(0,int(train_manifest_qty.get(good,0))+step_amt)
	if direction > 0:
		var without := train_manifest_qty.duplicate()
		without[good] = 0
		next_qty = mini(next_qty,Rail.max_addable(without,good,max_cars))
	train_manifest_qty[good] = next_qty
	refresh()

func _train_max(slot: int) -> void:
	var tr: Dictionary = world.forces.rail.trains.get(selected_train,{})
	var max_cars := maxf(0.0,Rail.train_boxcars()-float(tr.get("passengers",[]).size())*Rail.PASSENGER_BOXCARS)
	var good: String = train_priority[slot]
	var cur := int(train_manifest_qty.get(good,0))
	train_manifest_qty[good] = cur+Rail.max_addable(train_manifest_qty,good,max_cars)
	refresh()

func _train_promote(slot: int) -> void:
	if slot <= 0 or slot >= train_priority.size():
		return
	var g: String = train_priority[slot]
	train_priority[slot] = train_priority[slot-1]
	train_priority[slot-1] = g
	refresh()

func _train_clear_manifest() -> void:
	for good: String in train_manifest_qty.keys():
		train_manifest_qty[good] = 0
	refresh()

func _train_source_selected(index: int) -> void:
	var picker: OptionButton = train_controls.get("source")
	if picker != null and index >= 0 and index < picker.item_count:
		train_source_id = String(picker.get_item_metadata(index))
	refresh()

func _train_dest_selected(index: int) -> void:
	var picker: OptionButton = train_controls.get("dest")
	if picker != null and index >= 0 and index < picker.item_count:
		train_dest_id = String(picker.get_item_metadata(index))
	refresh()

func _train_send_trip() -> void:
	if selected_train == "":
		return
	var src_st := train_source_id.trim_prefix("station:")
	var dst_st := train_dest_id.trim_prefix("station:")
	var err: String = world.forces.order_train_trip(selected_train,src_st,dst_st,train_manifest())
	world.notify("Dispatched train %s" % selected_train if err == "" else err)
	refresh()

func _train_toggle_stop() -> void:
	var tr: Dictionary = world.forces.rail.trains.get(selected_train,{})
	if tr.is_empty():
		return
	if tr.get("order",{}).get("stopped",false):
		world.forces.resume_train(selected_train)
	else:
		world.forces.stop_train(selected_train)
	refresh()

func _train_unload() -> void:
	if selected_train == "":
		return
	var err: String = world.forces.unload_train_passengers(selected_train)
	world.notify("Units unloaded at station" if err == "" else err)
	world._sync_units(0.0)
	refresh()

func _train_cancel() -> void:
	if selected_train == "":
		return
	world.forces.cancel_train(selected_train)
	world.cancel_order()
	refresh()

func _build_train_panel() -> void:
	var grid := GridContainer.new()
	grid.name = "TrainOrders"
	grid.columns = 3
	grid.add_theme_constant_override("h_separation",0)
	grid.add_theme_constant_override("v_separation",6)
	cards.add_child(grid)
	var specs := [
		["train_move","Move","order_move",world.begin_order.bind("train_move")],
		["train_pickup","Pick up","cargo_truck",world.begin_order.bind("train_pickup")],
		["train_deliver","Deliver","rail_station",world.begin_order.bind("train_deliver")],
		["train_stop","Stop","",_train_toggle_stop],
		["train_unload","Unload","",_train_unload],
		["train_cancel","Cancel","",_train_cancel],
	]
	for spec: Array in specs:
		var btn := Button.new()
		btn.name = "Train_"+spec[0]
		if spec[2] != "":
			btn.icon = Icons.icon(spec[2])
		btn.focus_mode = Control.FOCUS_NONE
		btn.text = spec[1]
		ConstructionCard.prepare(btn,ConstructionCard.TILE if spec[2] != "" else Vector2(54,28),true)
		btn.pressed.connect(spec[3])
		grid.add_child(btn)
		if spec[0] in ["train_move","train_pickup","train_deliver"]:
			order_buttons[spec[0]] = btn
		else:
			drone_buttons[spec[0]] = btn
	var box := VBoxContainer.new()
	box.name = "TrainManifest"
	box.add_theme_constant_override("separation",3)
	cards.add_child(box)
	var trip_row := HBoxContainer.new()
	trip_row.add_theme_constant_override("separation",3)
	box.add_child(trip_row)
	var shuttle_row := _shuttle_row(box,_train_send_shuttle,_train_toggle_return)
	var from_lbl := Label.new()
	from_lbl.text = "From"
	from_lbl.add_theme_font_size_override("font_size",11)
	trip_row.add_child(from_lbl)
	var source := OptionButton.new()
	source.name = "TrainSource"
	source.clip_text = true
	source.fit_to_longest_item = false
	source.custom_minimum_size = Vector2(92,24)
	source.focus_mode = Control.FOCUS_NONE
	source.add_theme_font_size_override("font_size",11)
	source.item_selected.connect(_train_source_selected)
	trip_row.add_child(source)
	var to_lbl := Label.new()
	to_lbl.text = "To"
	to_lbl.add_theme_font_size_override("font_size",11)
	trip_row.add_child(to_lbl)
	var dest := OptionButton.new()
	dest.name = "TrainDest"
	dest.clip_text = true
	dest.fit_to_longest_item = false
	dest.custom_minimum_size = Vector2(92,24)
	dest.focus_mode = Control.FOCUS_NONE
	dest.add_theme_font_size_override("font_size",11)
	dest.item_selected.connect(_train_dest_selected)
	trip_row.add_child(dest)
	var send_btn := Button.new()
	send_btn.name = "SendTrainTrip"
	send_btn.text = "Send Trip"
	send_btn.custom_minimum_size = Vector2(66,24)
	send_btn.focus_mode = Control.FOCUS_NONE
	send_btn.add_theme_font_size_override("font_size",11)
	send_btn.pressed.connect(_train_send_trip)
	trip_row.add_child(send_btn)
	var auto_btn := Button.new()
	auto_btn.name = "TrainAuto"
	auto_btn.text = "Auto"
	auto_btn.custom_minimum_size = Vector2(40,24)
	auto_btn.focus_mode = Control.FOCUS_NONE
	auto_btn.add_theme_font_size_override("font_size",11)
	auto_btn.pressed.connect(_train_clear_manifest)
	trip_row.add_child(auto_btn)
	var rows := []
	for slot in train_priority.size():
		var row := HBoxContainer.new()
		row.add_theme_constant_override("separation",3)
		box.add_child(row)
		var up := Button.new()
		up.text = "↑"
		up.custom_minimum_size = Vector2(22,22)
		up.focus_mode = Control.FOCUS_NONE
		up.add_theme_font_size_override("font_size",11)
		up.disabled = slot == 0
		up.pressed.connect(_train_promote.bind(slot))
		row.add_child(up)
		var name_lbl := Label.new()
		name_lbl.custom_minimum_size = Vector2(104,22)
		name_lbl.add_theme_font_size_override("font_size",11)
		row.add_child(name_lbl)
		var minus := Button.new()
		minus.text = "−"
		minus.custom_minimum_size = Vector2(24,22)
		minus.focus_mode = Control.FOCUS_NONE
		minus.add_theme_font_size_override("font_size",11)
		minus.pressed.connect(_train_step.bind(slot,-1))
		row.add_child(minus)
		var qty_lbl := Label.new()
		qty_lbl.custom_minimum_size = Vector2(78,22)
		qty_lbl.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		qty_lbl.add_theme_font_size_override("font_size",11)
		row.add_child(qty_lbl)
		var plus := Button.new()
		plus.text = "+"
		plus.custom_minimum_size = Vector2(24,22)
		plus.focus_mode = Control.FOCUS_NONE
		plus.add_theme_font_size_override("font_size",11)
		plus.pressed.connect(_train_step.bind(slot,1))
		row.add_child(plus)
		var max_btn := Button.new()
		max_btn.text = "Max"
		max_btn.custom_minimum_size = Vector2(36,22)
		max_btn.focus_mode = Control.FOCUS_NONE
		max_btn.add_theme_font_size_override("font_size",11)
		max_btn.pressed.connect(_train_max.bind(slot))
		row.add_child(max_btn)
		rows.append({"name":name_lbl,"qty":qty_lbl,"plus":plus,"minus":minus,"max":max_btn})
	train_controls = {"source":source,"dest":dest,"send":send_btn,"auto":auto_btn,"rows":rows,"shuttle":shuttle_row[0],"return":shuttle_row[1]}

func _update_train() -> void:
	var tr: Dictionary = world.forces.rail.trains.get(selected_train,{})
	if tr.is_empty():
		return
	title.text = "Train  (%s)" % selected_train
	var freight: Dictionary = Rail.clean_freight(tr.get("freight",{}))
	var used_cars: float = Rail.train_used_boxcars(tr)
	var cap: float = Rail.train_boxcars()
	var p_count: int = tr.get("passengers",[]).size()
	var dep := String(tr.get("departure_site_id","")).replace("blue_","Blue ").replace("red_","Red ")
	var ord: Dictionary = tr.get("order",{})
	var task := "Idle"
	if not ord.is_empty():
		if ord.get("stopped",false): task = "Stopped (paused)"
		elif ord.get("out_of_fuel",false): task = "Out of Fuel (paused)"
		elif ord.get("blocked",false): task = "Route blocked" if ord.get("route_blocked",false) else "Waiting clear track"
		elif ord.phase == "depart": task = "No connected track" if world.forces.rail.stations.has(String(ord.get("dest",""))) else "Destination station lost"
		elif ord.phase == "load": task = "Loading %ds" % ceili(float(ord.get("timer",0.0)))
		elif ord.phase == "unload": task = "Unloading %ds" % ceili(float(ord.get("timer",0.0)))
		elif ord.phase in ["move","move_load","move_unload"]: task = "En route"
		if ord.get("auto",false): task = "Shuttle · "+task
	detail.text = "HP %d/%d · Dep: %s\nLoad: %.2f / %.0f cars (%d unit%s)\n%s\nTask: %s" % [
		roundi(float(tr.hp)),roundi(float(tr.max_hp)),dep if dep != "" else "Local",
		used_cars,cap,p_count,"" if p_count == 1 else "s",Rail.freight_summary(freight),task]
	detail.tooltip_text = "Train: 20 boxcars total, 2 cars per ground element, 5x Technical Fuel while moving (paid by departure site)."
	if train_controls.is_empty():
		return
	var endpoints: Array = world.forces.freight_endpoints().filter(func(e): return e.kind == "station")
	var source: OptionButton = train_controls.source
	var dest: OptionButton = train_controls.dest
	var sig: String = "|".join(endpoints.map(func(e): return e.id+":"+e.label))
	if String(source.get_meta("sig","")) != sig:
		source.clear()
		dest.clear()
		for i in endpoints.size():
			var ep: Dictionary = endpoints[i]
			source.add_item(ep.label,i)
			source.set_item_metadata(i,ep.id)
			dest.add_item(ep.label,i)
			dest.set_item_metadata(i,ep.id)
		source.set_meta("sig",sig)
	var ids: Array = endpoints.map(func(e): return e.id)
	if train_source_id == "" or not ids.has(train_source_id):
		train_source_id = ids[0] if not ids.is_empty() else ""
	if train_dest_id == "" or not ids.has(train_dest_id) or (train_dest_id == train_source_id and ids.size() > 1):
		train_dest_id = ids[1] if ids.size() > 1 and ids[0] == train_source_id else (ids[0] if not ids.is_empty() else "")
	for i in source.item_count:
		if String(source.get_item_metadata(i)) == train_source_id: source.select(i)
	for i in dest.item_count:
		if String(dest.get_item_metadata(i)) == train_dest_id: dest.select(i)
	var src_inv: Dictionary = world.forces.endpoint_inventory(train_source_id) if train_source_id != "" else {}
	var manifest_cars: float = Rail.freight_boxcars(train_manifest_qty)
	var auto_mode := manifest_cars <= 0.00001
	var max_cars := maxf(0.0,cap-float(p_count)*Rail.PASSENGER_BOXCARS)
	train_controls.send.disabled = train_source_id == "" or train_dest_id == "" or train_source_id == train_dest_id
	train_controls.send.text = "Trip Auto" if auto_mode else "Trip %.2fc" % manifest_cars
	train_controls.auto.disabled = auto_mode
	train_controls.shuttle.disabled = train_controls.send.disabled
	train_controls["return"].text = _return_text(train_return)
	drone_buttons["train_stop"].text = "Resume" if ord.get("stopped",false) else "Stop"
	drone_buttons["train_stop"].disabled = ord.is_empty()
	drone_buttons["train_unload"].disabled = p_count == 0 or world.forces.train_is_moving(tr) or String(tr.get("station_id","")) == ""
	drone_buttons["train_cancel"].disabled = ord.is_empty()
	var rows: Array = train_controls.rows
	for slot in mini(rows.size(),train_priority.size()):
		var good: String = train_priority[slot]
		var r: Dictionary = rows[slot]
		var avail := int(src_inv.get(good,0))
		var qty := int(train_manifest_qty.get(good,0))
		r.name.text = "%d. %s (%d)" % [slot+1,Rail.CARGO_LABELS.get(good,good),avail]
		r.qty.text = "Auto" if qty == 0 else "%d (%.2fc)" % [qty,float(qty)/Rail.boxcar_capacity(good)]
		r.minus.disabled = qty <= 0
		var fit := Rail.max_addable(train_manifest_qty,good,max_cars)
		r.plus.disabled = fit <= 0
		r.max.disabled = fit <= 0

func _update_drone_unit() -> void:
	var lead := _lead()
	for what: String in ["jammer","marsupial"]:
		if not drone_buttons.has("drop_"+what): continue
		var error: String = DroneTech.drop_error(world.forces,lead.id,what)
		drone_buttons["drop_"+what].text = "Drop jammer" if what == "jammer" else "Drop 2 FPV"
		drone_buttons["drop_"+what].disabled = error != ""
		drone_buttons["drop_"+what].tooltip_text = error if error != "" else ("Shoots down enemy small drones for 30 s. Uses one small ISR drone." if what == "jammer" else "Releases two small attack drones from stock.")
	if lead.drone_role == "jammer":
		title.text = "Jammer drone  (%s)" % lead.id
		detail.text = "Jamming · %ds left" % ceili(lead.time_left)
		detail.tooltip_text = "Hovers in place and shoots down enemy small drones."
		drone_buttons["return"].text = "Return"
		drone_buttons["return"].disabled = true
		return
	var spec: Dictionary = world.forces.drone_spec(lead.drone_role,lead.get("drone_size","small"))
	title.text = "%s  (%s)" % [spec.name,lead.id]
	detail.text = "%s · %ds flight left" % ["Returning" if lead.mode == "returning" else ("Searching" if lead.has("search") else "Out"),ceili(lead.time_left)]
	if drone_buttons.has("search"):
		var squads := _search_squads()
		drone_buttons.search.text = "Search area\n(P)"
		drone_buttons.search.tooltip_text = "Drag a rectangle on the ground; the drone sweeps it until recalled or its battery runs out."
		drone_buttons.search.disabled = float(lead.time_left) <= 0.0
		drone_buttons.search.modulate = SELECT if world.pending_order == "search" else Color.WHITE
		drone_buttons.resume_search.visible = not squads.is_empty() and not lead.has("search")
		drone_buttons.resume_search.text = "Resume search"
		drone_buttons.resume_search.tooltip_text = "Return to the last search area." if float(lead.time_left) > 0.0 else "Battery out: resume from the squad after it lands."
		drone_buttons.resume_search.disabled = float(lead.time_left) <= 0.0
		_update_auto_search()
	detail.tooltip_text = "Right-click ground to fly, an enemy to %s. Return lands it at its squad." % ("strike it" if lead.drone_role == "fpv" else "watch it")
	drone_buttons["return"].text = "Return"
	drone_buttons["return"].disabled = lead.mode == "returning"

func _update_engineer() -> void:
	var lead := _lead()
	title.text = "%s  (%s)" % [Data.PRODUCTS.get(lead.get("variant",""),{}).get("name","Engineers"),lead.id]
	var site: Dictionary = world.forces.work_sites.get(lead.get("work_cell",Vector2i(-999,-999)),{})
	if placing == "wall":
		detail.text = "Wall line: click %s" % ("start" if wall_anchor == null else "end")
	elif Data.WORKS.has(placing):
		detail.text = "Placing %s" % Data.WORKS[placing].name
	elif not site.is_empty():
		detail.text = "Building a %s · %ds left%s" % [Data.WORKS[site.kind].name.to_lower(),ceili(site.remaining/world.forces.builder_speed(lead)),"" if site.attended else " (on the way)"]
		if not lead.get("work_queue",[]).is_empty(): detail.text += "\n%d wall pieces queued" % lead.work_queue.size()
	elif lead.has("work_queue_error"):
		detail.text = "Wall line paused: %s" % lead.work_queue_error
	else:
		detail.text = ""
	detail.tooltip_text = "Choose a work, then click ground in the Stonecross district. The engineers build while they stay beside it. Select Wall to resume a paused line."
	var gold: float = world.economy.gold
	for kind: String in work_buttons:
		var work: Dictionary = Data.WORKS[kind]
		var button: Button = work_buttons[kind]
		var resume_work: bool = world.forces.work_sites.values().any(func(s): return s.kind == kind and s.get("side","blue") == "blue")
		var short: bool = gold < work_cost(kind) and not resume_work
		button.text = "%s\n%s%s" % [work.name,_price(kind),"\nNeeds %dg" % ceili(work_cost(kind)) if short else ""]
		button.disabled = short
		button.modulate = SELECT if placing == kind else Color.WHITE
		button.tooltip_text = "%s: %s\n%s%s" % [work.name,work.blurb,"Placeholder cost and time: not in the balance workbook yet." if work.get("placeholder",false) else "Cost and time from the balance workbook.",_work_tip(kind)]

# Repair for a damaged operational building; Send Bulldozer for an unattended construction site.
func _update_repair(building: Dictionary) -> void:
	if not production.operational(selected):
		repair_button.visible = world.build_order_of(selected) == 0 # No Bulldozer has it queued.
		repair_button.disabled = false
		repair_button.text = "Send Bulldozer"
		repair_button.tooltip_text = "Sends the nearest Bulldozer from either site to finish this construction. Replaces its construction queue."
		return
	var rates := Production.repair_rates(building)
	var missing: float = building.max_hp-building.hp
	repair_button.visible = missing > 0.0
	repair_button.disabled = building.get("repairing",false)
	repair_button.text = "Repairing…" if building.get("repairing",false) else "Repair · %dg · %ds" % [ceili(missing*rates.y-0.001),ceili(missing/rates.x-0.001)]
	repair_button.tooltip_text = "Assigns the nearest Bulldozer to repair this building while stopped within reach. Replaces its construction queue."

# Why a waiting export is not moving, when the player can do something about it.
func _export_blocker(trade: Dictionary) -> String:
	var site: String = trade.diplomacy.home_site_id
	if world.forces.freight_endpoint("site:"+site).is_empty():
		return "needs a Logistics Center"
	var trucks: Array = world.player_units().values().filter(func(u): return u.get("cargo_truck",false) and (site == "" or u.get("home_site_id","") == site))
	if not trucks.any(func(u): return u.get("haul",true)):
		return "needs a Cargo Truck with hauling on"
	return ""

static func _staff_text(building: Dictionary) -> String:
	if building.get("export_hub",false):
		return "Fixed · Cargo Trucks deliver exports here"
	if Production.is_unstaffed(building):
		return "Unstaffed · field depot"
	var req := Production.staff_required()
	var workers := int(building.get("workers",req))
	return "%d/%d workers · %d%% speed" % [workers,req,roundi(Production.staff_speed(building)*100.0)]

# The Cargo Trucks based at `site` ("" for every one), wherever they are now.
func _site_trucks(site: String) -> Array:
	return world.player_units().values().filter(func(u): return u.get("cargo_truck",false) and (site == "" or u.get("home_site_id","") == site))

func find_cargo_trucks() -> void:
	if not production.buildings.has(selected): return
	var trucks := _site_trucks(String(production.buildings[selected].get("home_site_id","")))
	if trucks.is_empty(): return
	world.selected_group.assign(trucks.map(func(u): return u.id))
	world.selected_id = trucks[0].id
	selected = ""
	var centre := Vector2.ZERO
	for truck: Dictionary in trucks: centre += truck.position
	centre /= trucks.size()
	# Spread out: look at the first one rather than at empty ground between them.
	if trucks.any(func(u): return u.position.distance_to(centre) > 60.0): centre = trucks[0].position
	world.focus = World.to_metres(centre)
	world._update_camera()
	world._sync_units(0.0)
	refresh()

func _update_building_staff_actions(building: Dictionary) -> void:
	var operational_now := production.operational(selected)
	find_trucks_button.visible = operational_now and building.kind == "logistics_center"
	if find_trucks_button.visible:
		var trucks := _site_trucks(String(building.get("home_site_id","")))
		var working := trucks.filter(func(u): return u.get("haul",true)).size()
		find_trucks_button.text = "%d (%d hauling)" % [trucks.size(),working]
		find_trucks_button.disabled = trucks.is_empty()
		find_trucks_button.tooltip_text = "Select this site's Cargo Trucks and look at them. A truck you order by hand stops hauling on its own until its Haul button is on again."
	subsidize_button.visible = operational_now and building.kind == "construction_center"
	if subsidize_button.visible:
		var sub_err: String = world.economy.subsidize_error(production)
		if world.economy.subsidize_remaining > world.economy.TIMER_EPSILON:
			subsidize_button.text = "Birthrate 2x · %ds" % ceili(world.economy.subsidize_remaining)
			subsidize_button.disabled = true
			subsidize_button.tooltip_text = "Population growth doubled (+40/min total, +20/min working-age) for %ds." % ceili(world.economy.subsidize_remaining)
		else:
			subsidize_button.text = "Subsidize Birthrate\n%dg · %ds" % [ceili(world.economy.subsidize_cost()),roundi(world.economy.subsidize_duration())]
			subsidize_button.disabled = sub_err != ""
			subsidize_button.tooltip_text = sub_err if sub_err != "" else "Doubles this site's population growth for 3 minutes."
	decommission_button.visible = operational_now and building.kind != "construction_center" and not building.get("export_hub",false)
	if decommission_button.visible:
		var workers := int(building.get("workers",Production.staff_required()))
		decommission_button.text = "Decommission\n+%d workers" % workers
		decommission_button.disabled = false
		_corner_tip(decommission_button,"Dismantle this building and return %d workers to Working-Age (no Gold refund)." % workers)

func _update_demobilize() -> void:
	var refund := 0
	var eligible := 0
	var error := ""
	for unit: Dictionary in _group():
		var issue: String = world.forces.demobilize_error(unit.id)
		if issue == "":
			eligible += 1
			refund += world.forces.demobilize_personnel(unit)
		elif error == "":
			error = issue
	demobilize_button.visible = eligible > 0 or error != ""
	demobilize_button.disabled = eligible == 0
	demobilize_button.text = "Demobilize\n+%d workers" % refund if eligible > 0 else "Demobilize"
	_corner_tip(demobilize_button,"Disband selected unit%s anywhere and return %d workers (HP-scaled) to Working-Age. No resource refund." % ["" if eligible == 1 else "s",refund] if eligible > 0 else error)

func _update_building() -> void:
	var building: Dictionary = production.buildings[selected]
	var spec: Dictionary = Data.BUILDINGS[building.kind]
	# Final visibility is set once here: hiding then re-showing a button each refresh cancels a press in progress.
	upgrade_button.visible = production.operational(selected) and (building.kind in ["uav_factory","training_complex"] or (building.kind in Production.LOGISTICS_UPGRADE_KINDS and not building.get("export_hub",false)))
	title.text = "%s  (%s)" % [Production.display_name(building),selected]
	if not production.operational(selected) or building.kind == "antiair_battery":
		haul_button.visible = false
	var staff := _staff_text(building)
	detail.tooltip_text = "%s\n%s" % [spec.name,staff]
	_update_building_staff_actions(building)
	if not production.operational(selected):
		detail.text = "Under construction · %d%% · %ds left%s\nHP %d/%d · %s" % [roundi(production.progress(selected)*100),ceili(building.build_remaining),"" if building.get("attended",true) else " - waiting for Bulldozer",building.hp,building.max_hp,staff]
		upgrade_button.visible = false
		_update_repair(building)
		return
	detail.text = "HP %d/%d%s\n%s" % [building.hp,building.max_hp," · repairing" if building.get("repairing",false) else "",staff]
	if building.has("local_freight"):
		detail.text += "\nLocal stock: "+Rail.freight_summary(building.local_freight)
	if building.kind == "antiair_battery":
		detail.text = "HP %d/%d · %s\nRange %d · %ds reload" % [building.hp,building.max_hp,staff,Data.PRODUCTS.s300.sheet.range,1.0/float(Data.PRODUCTS.s300.sheet.shots_per_second)]
		detail.tooltip_text += "\nEngages all UAV sizes, largest first."
	elif building.kind == "research_facility":
		var research = world.forces.research[world.player_side()]
		detail.text += "\nCombat score %d\n%s" % [floori(research.combat_score),"Idle: open the tree to choose research" if research.active == "" else "%s: %d / %d RP" % [research.NODES[research.active].name,floori(research.progress.get(research.active,0.0)),ceili(research.cost(research.active))]]
	elif building.kind == "rail_station":
		var st: Dictionary = world.forces.rail.stations.get(selected,{})
		var inv: Dictionary = st.get("inventory",{})
		var p_rem := float(st.get("purchase_remaining",-1.0))
		var p_note := ""
		if p_rem > 0.000001:
			p_note = "\nBuying train: %ds left" % ceili(p_rem)
		elif p_rem >= 0.0:
			p_note = "\nTrain ready: clear station track to deploy"
		detail.text = "HP %d/%d · %s\nTrack %s · Cargo: %s (%dg, %d Stl, %d Chp, %d Fuel, %d Mun)%s" % [
			building.hp,building.max_hp,staff,"E-W" if building.get("axis",Vector2i.DOWN) == Vector2i.RIGHT else "N-S",
			Rail.freight_summary(inv),int(inv.get("gold",0)),int(inv.get("steel",0)),
			int(inv.get("semiconductor_chips",0)),int(inv.get("fuel",0)),int(inv.get("advanced_munitions",0)),p_note]
		if drone_buttons.has("buy_train"):
			var btn: Button = drone_buttons["buy_train"]
			var err: String = world.forces.train_purchase_error(selected,world.economy)
			btn.disabled = err != ""
			if p_rem > 0.000001:
				btn.text = "Buying Train\n%ds" % ceili(p_rem)
			elif p_rem >= 0.0:
				btn.text = "Train Ready\nTrack Blocked"
			else:
				btn.text = "Buy Train\n%dg · %d Stl" % [int(Rail.train_cost_gold()),Rail.train_cost_steel()]
			btn.tooltip_text = err if err != "" else "Buy a complete train (20 boxcars, 1,000 HP, 30s) at this station."
			ConstructionCard.refresh(btn,false)
	_update_repair(building)
	if building.kind == "rail_station":
		_update_haul(building)
		_update_ferry(building)
	if building.kind in ["antiair_battery","rail_station"]: return
	if building.kind == "training_complex":
		var left := Production.upgrade_remaining(building,"complex_level")
		var tier := int(building.get("complex_level",1))
		var failure := production.complex_upgrade_error(selected,world.economy.gold)
		upgrade_button.visible = true
		if tier >= 2: upgrade_button.text = "Complex · fully upgraded"
		elif left > Production.EPSILON: upgrade_button.text = "Upgrade queued · %ds" % ceili(left)
		else: upgrade_button.text = "Upgrade complex\n%dg · %ds" % [production.complex_upgrade_cost(),production.complex_upgrade_seconds()]
		upgrade_button.disabled = failure != ""
		upgrade_button.tooltip_text = "Upgrades the drill ground; unlocks Level 3 formations." if tier < 2 else "Level 3 formations unlocked."
		if failure != "" and tier < 2: upgrade_button.tooltip_text += "
"+failure
		detail.text = "Level %d · HP %d/%d\n%s" % [tier,building.hp,building.max_hp,staff]
		detail.tooltip_text += "\nDrill ground: ranges, helipad, woods and hills. Formation training happens here."
		return
	if building.kind == "uav_factory":
		var level := int(building.get("uav_level",1))
		var upgrade_left := Production.upgrade_remaining(building,"uav_level")
		if level < 3:
			upgrade_button.visible = true
			upgrade_button.text = "Upgrade to Level %d\n%dg · %ds" % [level+1,Production.uav_upgrade_cost(level),Production.uav_upgrade_seconds(level)]
			if upgrade_left > Production.EPSILON:
				upgrade_button.text = "Level %d queued · %ds" % [level+1,ceili(upgrade_left)]
			var error := production.upgrade_error(selected,world.economy.gold)
			upgrade_button.disabled = upgrade_left > Production.EPSILON or error != ""
			upgrade_button.tooltip_text = "Unlocks %s UAVs. Provisional upgrade balance." % ("Medium" if level == 1 else "Large")
			if error != "":
				upgrade_button.tooltip_text += "
"+error
		else:
			upgrade_button.visible = true
			upgrade_button.text = "UAV Factory · Level 3 (maximum)"
			upgrade_button.disabled = true
		detail.text = "Level %d%s\n%s" % [level," · upgrading" if upgrade_left > Production.EPSILON else "",staff]
		detail.tooltip_text += "\nEach pool per minute: %s Small / %s Medium, or %s Long Range. Unused capacity is idle." % [
			String.num(Production.uav_capacity("small")*float(Data.SETTINGS.get("uav_production_scale",0.5)),2),String.num(Production.uav_capacity("medium")*float(Data.SETTINGS.get("uav_production_scale",0.5)),2),String.num(Production.uav_capacity("large")*float(Data.SETTINGS.get("uav_production_scale",0.5)),2)]
		for role: String in Data.UAV_ROLES:
			var used := minf(1.0,Production.uav_capacity_used(production.uav_allocation(selected,role)))
			uav_capacity_labels[role].text = "%s · %d%% used" % ["ISR" if role == "isr" else "Attack",roundi(used*100)]
		for key: String in uav_stock_cards:
			var parts: PackedStringArray = key.split("_") # uas, size, role
			var needed: int = Data.UAV_SIZES.find(parts[1])+1
			var card: Button = uav_stock_cards[key]
			card.text = "%s %s\n%d %s" % [parts[1].capitalize(),"ISR" if parts[2] == "isr" else "Attack",
				int(world.economy.stockpiles.get(key,0)),"in stock" if needed <= level else "\u00b7 Needs Level %d" % needed]
			if production.hauled and needed <= level: card.text += " \u00b7 %d here" % Hauling.held(building,key)
			card.modulate = Color.WHITE if needed <= level else Color(1,1,1,0.55)
			card.tooltip_text = Diplomacy.UAS_IMPORT_NAMES.get(key,key)+" stockpile"
			var controls: Dictionary = uav_allocation_controls[key]
			var role: String = parts[2]
			var size: String = parts[1]
			var allocation := production.uav_allocation(selected,role)
			controls.minus.disabled = allocation[size] <= 0
			controls.plus.disabled = needed > level or Production.raised_uav_allocation(allocation,size).is_empty()
			var nominal: float = float(allocation[size])*float(Data.SETTINGS.get("uav_production_scale",0.5))
			controls.rate.text = "%s/min" % String.num(nominal,2) if needed <= level else "Locked"
			controls.plus.tooltip_text = "Needs Level %d" % needed if needed > level else "Increase allocation by 1 (%.2f UAV/min). A full pool takes capacity from smaller sizes." % float(Data.SETTINGS.get("uav_production_scale",0.5))
			controls.minus.tooltip_text = "Reduce allocation by 1 (%.2f UAV/min). Partial progress stays with this size." % float(Data.SETTINGS.get("uav_production_scale",0.5))
			if production.uav_import_locked and size == "small" and role == "isr":
				controls.plus.disabled = true
				controls.plus.tooltip_text = "Meet the UAS Supplier at an Embassy to build Small ISR."
			controls.progress.value = float(building.get(key+"_progress",0.0))*100.0
			var effective: float = production.uav_rates(selected,role)[size]
			controls.progress.tooltip_text = "Next UAV: %d%% · %.2f/min%s" % [floori(controls.progress.value),effective," · paused" if effective <= 0.0 else ""]
			controls.rate.tooltip_text = controls.progress.tooltip_text
	elif not (building.kind in Production.LOGISTICS_UPGRADE_KINDS and not building.get("export_hub",false)):
		upgrade_button.visible = false
	if building.kind == "munitions_foundry":
		var seconds: float = Data.SETTINGS.get("munitions_seconds",30.0)
		detail.text = "%s\n%d Steel + %d Chip + %d Fuel\n1 Advanced Munitions / %ds\n%s" % [
			staff,Data.SETTINGS.get("munitions_steel",1),Data.SETTINGS.get("munitions_chips",1),Data.SETTINGS.get("munitions_fuel",1),seconds,
			"Producing · %ds" % ceili(building.get("munitions_remaining",seconds)) if building.get("munitions_running",false) else "Waiting for materials"]
	if building.kind == "basic_munitions_facility":
		var alloc := production.ammo_allocation(selected)
		var rates := production.ammo_rates(selected)
		_updating_ammo_sliders = true
		for good: String in ammo_slider_controls:
			var ctrl: Dictionary = ammo_slider_controls[good]
			var share: int = int(alloc.get(good,0))
			var rate: float = float(rates.get(good,0.0))
			ctrl.slider.set_value_no_signal(float(share))
			ctrl.share.text = "%d%%" % share
			ctrl.rate.text = ("%d/min" % roundi(rate)) if (rate >= 100.0 or is_equal_approx(rate,roundf(rate))) else ("%.1f/min" % rate)
			ctrl.minus.disabled = share <= 0
			ctrl.plus.disabled = share >= 100
		_updating_ammo_sliders = false
		detail.text = "HP %d/%d · %s\nAdjust production split (100%% total)" % [building.hp,building.max_hp,staff]
	if building.kind == "ammo_cache" and not production.hauled:
		detail.text += "\nStore: "+", ".join(Data.AMMO_GOODS.map(func(g): return "%s %d/%d" % [Data.AMMO_NAMES[g],Hauling.stored(building,g),Hauling.target_cap(g)]))
	if building.kind in ["oil_well","refinery"] and production.operational(selected):
		detail.text = "%s\n%s\n%s" % [staff,"Pipeline connected" if production.oil.connected(production,selected) else "No connected oil supply · lay pipeline",
			"Crude tank: %.1f / 100" % float(building.get("crude",0.0)) if building.kind == "refinery" else "Pumps only through pipe to an operational refinery"]
	_update_haul(building)
	if building.kind in Production.LOGISTICS_UPGRADE_KINDS and not building.get("export_hub",false):
		var log_level := Production.logistics_level(building)
		var log_left := Production.upgrade_remaining(building,"logistics_level")
		var log_error := production.logistics_upgrade_error(selected,world.economy)
		upgrade_button.visible = true
		if log_level >= 3:
			upgrade_button.text = "Logistics · Level 3 (max)"
			upgrade_button.disabled = true
			upgrade_button.tooltip_text = _logistics_benefit(3)
		elif log_left > Production.EPSILON:
			upgrade_button.text = "Upgrade queued · %ds" % ceili(log_left)
			upgrade_button.disabled = true
			upgrade_button.tooltip_text = "Queued: "+_logistics_benefit(log_level+1)
		else:
			var log_spec := Production.logistics_upgrade_spec(log_level)
			var parts := ["%dg" % ceili(float(log_spec.gold))]
			if int(log_spec.steel) > 0: parts.append("%d Steel" % int(log_spec.steel))
			if int(log_spec.semiconductor_chips) > 0: parts.append("%d Chips" % int(log_spec.semiconductor_chips))
			upgrade_button.text = "Upgrade L%d\n%s · %ds" % [log_level + 1," + ".join(parts),ceili(float(log_spec.seconds))]
			upgrade_button.disabled = log_error != ""
			upgrade_button.tooltip_text = _logistics_benefit(log_level+1)+("" if log_error == "" else "
"+log_error)
	var avail_pop: int = production.available_population(world.economy)
	for product: String in product_buttons:
		var button: Button = product_buttons[product]
		if product == "infantry_sa7":
			var sa7_error := production.sa7_queue_error(selected,world.economy.gold,world.economy.stockpiles,avail_pop)
			var profile := production.training_profile(selected,"infantry")
			button.text = "Infantry + SA-7\n%dg · %ds%s" % [Data.PRODUCTS.infantry.cost+Data.SA7_UPGRADE.cost,profile.duration+Data.SA7_UPGRADE.seconds,"" if sa7_error == "" else "\n"+sa7_error]
			button.disabled = sa7_error != ""
			button.tooltip_text = "Standard Infantry (%d personnel) plus a SA-7 launcher. Consumes 1 Advanced Munition. Exclusive equipment; all UAV sizes, largest first." % int(Data.PRODUCTS.infantry.personnel)
			continue
		if product == "infantry_jammer":
			var jammer_error := production.kit_queue_error("jammer",selected,world.economy.gold,world.economy.stockpiles,avail_pop)
			var profile := production.training_profile(selected,"infantry")
			button.text = "Infantry + Jammer\n%dg · %ds%s" % [Data.PRODUCTS.infantry.cost+Production.kit_cost("jammer"),profile.duration+Production.kit_seconds("jammer"),"" if jammer_error == "" else "\n"+jammer_error]
			button.disabled = jammer_error != ""
			button.tooltip_text = "Standard Infantry (%d personnel) plus a Jammer, switched off until you turn it on. Exclusive equipment." % int(Data.PRODUCTS.infantry.personnel)
			continue
		if product == "infantry_javelin":
			var javelin_error := production.javelin_queue_error(selected,world.economy.gold,world.economy.stockpiles,avail_pop)
			var profile := production.training_profile(selected,"infantry")
			button.text = "Infantry + Javelin\n%dg · %ds%s" % [Data.PRODUCTS.infantry.cost+Data.JAVELIN_UPGRADE.cost,profile.duration+Data.JAVELIN_UPGRADE.seconds,"" if javelin_error == "" else "\n"+javelin_error]
			button.disabled = javelin_error != ""
			button.tooltip_text = "Standard Infantry (%d personnel) plus a Javelin launcher. Upgrade surcharge: 50g and 30s." % int(Data.PRODUCTS.infantry.personnel)
			continue
		var item: Dictionary = Data.PRODUCTS[product]
		if item.get("pending",false):
			button.text = "%s\nstats pending" % item.name
			button.disabled = true
			continue
		var error := production.queue_error(selected,product,world.economy.gold,world.economy.stockpiles,avail_pop,world.economy)
		button.text = "%s\n%dg · %ds%s" % [item.name,Production.price(product,world.economy),production.training_profile(selected,product).duration,"" if error == "" else "\n"+error]
		button.disabled = error != ""
		var steel_need := int(item.get("steel",1))
		var need_note := " (%d Steel per order)" % steel_need if steel_need > 1 else " (one imported unit per production order)"
		button.tooltip_text = "%s\n%d members · %d personnel · %d HP · range %d · observation %d · armor-pen %d%%\nTargets: %s\nInputs: %s%s" % [
			item.name,item.members,int(item.get("personnel",0)),item.health,item.sheet.range,item.sheet.observation,item.sheet.armor_pen,item.sheet.targets,", ".join(spec.inputs),need_note]
		if item.sim.get("aircraft",false) or item.sim.kind in world.forces.FUEL_KINDS:
			var fuel_scale := float(item.get("fuel_scale",1.0))
			var moving_label := "driving or loading" if item.sim.get("miner",false) else "moving"
			button.tooltip_text += "\nFuel: %.2f/min %s · %.2f/min idle" % [world.forces.Fuel.FUEL_PER_MIN*fuel_scale,moving_label,world.forces.Fuel.FUEL_IDLE_PER_MIN*fuel_scale]
			if item.sim.get("aircraft",false): button.tooltip_text += "\nLanded: no Fuel"
		if product.begins_with("mortar_"):
			var reference: Dictionary = Data.PRODUCTS[item.damage_ref]
			var crew := "Two %d-person teams in unarmed mortar technicals; unload, then Lay Guns. Technicals stay where they unload" % item.members if item.has("carrier") else "%d-person foot crew. One mortar" % item.members
			button.tooltip_text = "%s\n%s.\nRange %.0f m (%.1fx Abrams base). Damage %.1f per shell (%.2fx %s).\nOne shell every %.1fs. Blast radius %.0f m.\nDispersion: 66%% in %.0f m square; 34%% in outer %.0f m band.\nLay Guns %.0fs before firing; Recover Guns %.0fs before moving. Friendly fire enabled." % [
				item.name,crew,float(Data.PRODUCTS.abrams.sheet.range)*float(item.sheet.range_multiplier)/Data.SHEET_UNITS_PER_MAP_UNIT*world.World.METRES_PER_UNIT,
				item.sheet.range_multiplier,float(reference.sheet.attack)*float(item.sheet.attack_multiplier),item.sheet.attack_multiplier,reference.name,
				1.0/float(item.sheet.shots_per_second),item.sheet.blast_m,item.sheet.dispersion_inner_m,item.sheet.dispersion_outer_m,item.sheet.lay_seconds,item.sheet.recover_seconds]
	for product: String in product_buttons:
		ConstructionCard.refresh(product_buttons[product],false)
	if queue_box == null: return
	queue_title.text = "Queue (%d/%d)" % [building.queue.size(),Data.MAX_QUEUE]
	queue_box.visible = not building.queue.is_empty()
	queue_status.text = "Click a queued unit to cancel and refund" if not building.queue.is_empty() else "Idle · choose a unit above to recruit"
	queue_title.tooltip_text = queue_status.text
	for i in queue_slots.size():
		var used: bool = i < building.queue.size()
		var button := queue_slots[i]
		button.disabled = not used
		var is_upgrade: bool = used and building.queue[i].product == Production.UPGRADE
		button.icon = Icons.icon(building.queue[i].upgrade+"_infantry" if used and building.queue[i].get("upgrade","") != "" else building.queue[i].product) if used and not is_upgrade else null
		var item_name := ""
		if is_upgrade:
			item_name = "Upgrade to Level %d" % int(building.queue[i].level)
		elif used:
			item_name = Data.PRODUCTS[building.queue[i].product].name
			if building.queue[i].get("upgrade","") != "": item_name += " + "+String(world.forces.KITS[building.queue[i].upgrade])
			item_name += " · training +%d%%" % roundi(float(building.queue[i].get("training",0.0))*100)
		button.tooltip_text = "%s · click to cancel and refund" % item_name if used else ""
		button.text = "" if used else "—"
		queue_names[i].text = item_name.split(" · ")[0] if used else "Empty"
		queue_names[i].modulate = Color("#e5e8df") if used else Color("#7d827f")
		queue_labels[i].text = ("%ds" % ceili(building.queue[i].remaining)) if used else ""
		var duration: float = (float(building.queue[0].duration) if building.queue[0].has("duration") else float(Data.PRODUCTS[building.queue[0].product].seconds)) if i == 0 and used else 1.0
		queue_bars[i].value = 1.0-building.queue[0].remaining/duration if i == 0 and used else 0.0
		queue_bars[i].modulate.a = 1.0 if i == 0 and used else 0.25

# What the building holds for Cargo Trucks, and the priority button, on the player's hauled sites.
# What a building does better at this logistics level (the upgrade tooltip).
static func _logistics_benefit(level: int) -> String:
	return "Level %d: %d%% faster work than Level 1 · %d loading bays" % [level,25*(level-1),level]

func _update_haul(building: Dictionary) -> void:
	var kind: String = building.kind
	var producer: bool = Hauling.PRODUCERS.has(kind)
	var needs: Array[String] = Hauling.materials(kind)
	haul_button.visible = production.hauled and production.operational(selected) and (producer or not needs.is_empty() or kind in ["embassy","rail_station","basic_munitions_facility"])
	if not haul_button.visible:
		return
	var lines: Array[String] = []
	if not needs.is_empty():
		lines.append("Store: "+", ".join(needs.map(func(g): return "%s %d/%d" % [Rail.CARGO_LABELS[g],Hauling.stored(building,g),Hauling.target_cap(g)])))
	if producer:
		lines.append("Awaiting pickup: %d/%d%s" % [Hauling.output(building),Hauling.output_cap()," · paused" if Hauling.output(building) >= Hauling.output_cap() else ""])
	if kind == "basic_munitions_facility":
		lines.append("Awaiting pickup: "+", ".join(Data.AMMO_GOODS.map(func(g): return "%s %d/%d" % [Data.AMMO_NAMES[g],Hauling.held(building,g),Hauling.ammo_held_cap(g)])))
	if kind == "embassy":
		var waiting: Dictionary = Hauling.collectable(building)
		if not waiting.is_empty(): lines.append("Awaiting pickup: "+Rail.freight_summary(waiting))
		for good: String in building.get("wanted",{}):
			lines.append("For export: %s %d/%d" % [Rail.CARGO_LABELS[good],mini(Hauling.held(building,good),int(building.wanted[good])),building.wanted[good]])
	if world.forces.freight_endpoint("site:"+String(building.get("home_site_id",""))).is_empty():
		lines.append("No Logistics Center")
	elif not Hauling.collectable(building).is_empty() and not _site_trucks(String(building.get("home_site_id",""))).any(func(u): return u.get("haul",true)):
		lines.append("No Cargo Truck with hauling on")
	if producer:
		detail.text = "HP %d/%d · %s\n%s" % [building.hp,building.max_hp,_staff_text(building),"\n".join(lines)]
	elif not lines.is_empty():
		detail.text += "\n"+"\n".join(lines)
	haul_button.text = "Hauling: %s" % Hauling.PRIORITY_NAMES[Hauling.priority(building)]
	_corner_tip(haul_button,"Cargo Trucks serve High buildings first; Off skips this one. Click to change.")
	haul_badge.text = String(Hauling.PRIORITY_NAMES[Hauling.priority(building)]).left(3 if Hauling.priority(building) == 0 else 1)

# Station ferrying by Center trucks: off, send the Center's stock to the station, or bring it back.
func _build_ferry() -> void:
	var grid := GridContainer.new()
	grid.name = "Ferry"
	grid.columns = 3
	cards.add_child(grid)
	ferry_buttons.clear()
	for good: String in Hauling.FERRY_GOODS:
		var button := Button.new()
		button.name = "Ferry_"+good
		button.custom_minimum_size = Vector2(92,32)
		button.focus_mode = Control.FOCUS_NONE
		button.add_theme_font_size_override("font_size",10)
		button.tooltip_text = "Cargo Trucks from the Logistics Center move this between the Center and this station. Click to change."
		button.pressed.connect(cycle_ferry.bind(good))
		grid.add_child(button)
		ferry_buttons[good] = button

func _update_ferry(building: Dictionary) -> void:
	for good: String in ferry_buttons:
		var button: Button = ferry_buttons[good]
		if not is_instance_valid(button): continue
		button.visible = production.hauled
		var mode := int(building.get("ferry",{}).get(good,0))
		button.text = "%s\n%s" % ["UAVs" if good == "uav" else Rail.CARGO_LABELS[good],"To station" if mode > 0 else ("To Center" if mode < 0 else "Auto")]

func cycle_ferry(good: String) -> void:
	if not production.buildings.has(selected):
		return
	var building: Dictionary = production.buildings[selected]
	var mode := int(building.get("ferry",{}).get(good,0))
	Hauling.set_ferry(building,good,1 if mode == 0 else (-1 if mode > 0 else 0))
	refresh()

func cycle_haul_priority() -> void:
	if not production.buildings.has(selected):
		return
	var building: Dictionary = production.buildings[selected]
	building["haul_priority"] = posmod(Hauling.priority(building)-1,Hauling.PRIORITY_NAMES.size()) # High, Normal, Low, Off.
	refresh()

# The unit being produced stands on a pad in front of the building and
# rises with the production progress; it disappears when the queue is empty.
func _sync_bay(view: Dictionary, building: Dictionary, spec: Dictionary) -> void:
	var bay: Node3D = view.bay
	var front: Dictionary = building.queue[0] if production.operational(building.id) and not building.queue.is_empty() and building.queue[0].product != Production.UPGRADE else {}
	bay.visible = not front.is_empty()
	if front.is_empty():
		view.bay_product = ""
		return
	if view.bay_product != front.product:
		view.bay_product = front.product
		for child in bay.get_children():
			bay.remove_child(child)
			child.queue_free()
		var item: Dictionary = Data.PRODUCTS[front.product]
		var pad := MeshInstance3D.new()
		var slab := BoxMesh.new()
		slab.size = Vector3(14.0 if item.sim.kind == "technical" else 9.0,0.4,12.0 if item.sim.kind == "technical" else 6.0)
		pad.mesh = slab
		pad.material_override = world._flat(Color("#c9c19a"))
		bay.add_child(pad)
		for i in item.members:
			var member: Node3D = world._make_member(item.sim.kind,i,false,front.product)
			var offset: Vector2 = world._offset(item.sim.kind,i)
			member.position = Vector3(offset.x,0.15,offset.y)
			bay.add_child(member)
	var duration: float = float(front.get("duration",Data.PRODUCTS[front.product].seconds))
	var done: float = 1.0-front.remaining/duration
	for child in bay.get_children():
		if child is MeshInstance3D:
			continue
		child.scale = Vector3.ONE*lerpf(0.35,1.0,done)

# Contextual command shortcuts; Alt keeps ordinary world orders available.
const DECK_KEYS := [KEY_Q,KEY_W,KEY_E,KEY_R,KEY_A,KEY_S,KEY_D,KEY_F,KEY_Z,KEY_X,KEY_C,KEY_V,KEY_B,KEY_N,KEY_M]
func _deck_buttons() -> Array[Button]:
	var result: Array[Button] = []
	for node in cards.find_children("*","Button",true,false):
		if node.is_visible_in_tree() and node.has_meta("construction_content"): result.append(node)
	return result

func _input(event: InputEvent) -> void:
	if not panel.is_visible_in_tree(): return
	if research_panel != null and research_panel.visible: return
	if not event is InputEventKey or not event.pressed or event.echo or not event.alt_pressed: return
	if event.ctrl_pressed or event.meta_pressed: return
	if world.get_viewport().gui_get_focus_owner() is LineEdit: return
	var index := DECK_KEYS.find(event.physical_keycode if event.physical_keycode != 0 else event.keycode)
	var buttons := _deck_buttons()
	if index < 0 or index >= buttons.size(): return
	world.get_viewport().set_input_as_handled()
	if not buttons[index].disabled: buttons[index].pressed.emit()

func _refresh_deck_keys() -> void:
	var buttons := _deck_buttons()
	for index in buttons.size():
		var badge := buttons[index].get_node_or_null("CommandKey")
		if badge != null:
			var prefix := "Alt+\n" if badge.position.y > 1 else "Alt+"
			badge.text = prefix+OS.get_keycode_string(DECK_KEYS[index]) if index < DECK_KEYS.size() else ""

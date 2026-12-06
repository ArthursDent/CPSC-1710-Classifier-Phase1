extends Control

const Model = preload("res://tools/economy_minigame/economy_model.gd")
var model := Model.new()
var selected_country := "kavren"
var rts_world = null
var close_button := Button.new()

@onready var month_label: Label = $Margin/VBox/Header/Month
@onready var treasury_label: Label = $Margin/VBox/Header/Treasury
@onready var hub_label: Label = $Margin/VBox/Header/Hub
@onready var country_label: Label = $Margin/VBox/Body/Sidebar/Countries
@onready var selected_label: Label = $Margin/VBox/Body/Sidebar/SelectedPartner
@onready var log_label: Label = $Margin/VBox/Log
@onready var partner_choice: OptionButton = $Margin/VBox/Body/Sidebar/PartnerChoice
@onready var map: Control = $Margin/VBox/Body/EconomicMap
@onready var month_button: Button = $Margin/VBox/MonthButton
@onready var export_button: Button = $Margin/VBox/Body/Sidebar/Actions/ExportSteel
@onready var import_button: Button = $Margin/VBox/Body/Sidebar/Actions/ImportFuel
@onready var standing_button: Button = $Margin/VBox/Body/Sidebar/Actions/StandingSteel
@onready var blue_button: Button = $Margin/VBox/Body/Sidebar/Actions/BlueTurn


func _ready() -> void:
	close_button.text = "Close"
	close_button.position = Vector2(1120,8)
	close_button.size = Vector2(64,30)
	close_button.focus_mode = Control.FOCUS_NONE
	close_button.pressed.connect(func(): visible = false)
	add_child(close_button)
	for id: String in ["kavren","ostara","demer","selvar","namar"]:
		partner_choice.add_item(model.countries[id].name)
		partner_choice.set_item_metadata(partner_choice.item_count-1,id)
	partner_choice.item_selected.connect(_on_partner_selected)
	month_button.pressed.connect(model.advance_month)
	month_button.pressed.connect(refresh)
	export_button.pressed.connect(_export_steel)
	import_button.pressed.connect(_import_fuel)
	standing_button.pressed.connect(_standing_steel)
	blue_button.pressed.connect(_run_blue_turn)
	partner_choice.select(0)
	refresh()


func attach_rts_world(world) -> void:
	rts_world = world
	sync_rts_world()


func sync_rts_world() -> void:
	if rts_world == null:
		return
	model.sync_rts_state(
		rts_world.economy,
		rts_world.production_view.production,
		rts_world.forces,
		rts_world.player_side(),
		rts_world.diplomacy)
	refresh()


func _export_steel() -> void:
	var result: Dictionary = model.accept_export(selected_country,"steel",10,true)
	if result.ok:
		var dispatched: Dictionary = model.dispatch_rts_contract(result.contract)
		model.event_log.append(dispatched.error if not dispatched.ok else "RTS standing steel export: " + dispatched.method)
	else:
		model.event_log.append(result.error)
	refresh()


func _import_fuel() -> void:
	var quote: Dictionary = model.quote(selected_country,"fuel","buy")
	var result: Dictionary = model.accept_import(selected_country,"fuel",10,quote.unit_price,false)
	if result.ok:
		var dispatched: Dictionary = model.dispatch_rts_contract(result.contract)
		model.event_log.append(dispatched.error if not dispatched.ok else "RTS spot fuel import: " + dispatched.method)
	else:
		model.event_log.append(result.error)
	refresh()


func _standing_steel() -> void:
	var quote: Dictionary = model.quote(selected_country,"steel","buy")
	var result: Dictionary = model.accept_import(selected_country,"steel",10,quote.unit_price,true)
	if result.ok:
		var dispatched: Dictionary = model.dispatch_rts_contract(result.contract)
		model.event_log.append(dispatched.error if not dispatched.ok else "RTS standing steel import: " + dispatched.method)
	else:
		model.event_log.append(result.error)
	refresh()


func _run_blue_turn() -> void:
	model.run_blue_commander_turn()
	refresh()


func _on_partner_selected(index: int) -> void:
	selected_country = str(partner_choice.get_item_metadata(index))
	refresh()


func refresh() -> void:
	month_label.text = "Month %d" % model.month
	treasury_label.text = "Shared treasury: %dg" % model.treasury
	hub_label.text = "Hub: Steel %d | Fuel %d | Iron Ore %d | Cargo Trucks %d" % [
		model.hub_stock.steel,model.hub_stock.fuel,model.hub_stock.iron_ore,model.hub_stock.cargo_truck]
	var lines: Array[String] = []
	for id: String in ["kavren","ostara","demer","selvar","namar"]:
		var country: Dictionary = model.countries[id]
		lines.append("%s: relationship %.0f" % [country.name,country.relationship])
	country_label.text = "\n".join(lines)
	var partner: Dictionary = model.countries[selected_country]
	selected_label.text = "Selected nation: %s  |  Relationship %.0f" % [partner.name,partner.relationship]
	if selected_country == "namar":
		var military: Dictionary = model.namar_export_permission("uas")
		var industrial: Dictionary = model.namar_export_permission("steel")
		selected_label.text += "  |  Military permission: %s (40/55/Industrial/Military)" % (
			"open" if military.allowed else "blocked")
		selected_label.text += "  |  Steel permission: %s" % ("open" if industrial.allowed else "blocked")
	log_label.text = "\n".join(model.event_log.slice(maxi(0,model.event_log.size()-8)))

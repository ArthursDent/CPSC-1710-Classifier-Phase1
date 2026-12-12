extends "res://tests/test_world_two_site_access.gd"

# Compact selected-item HUD (planning/hud-redesign.md) through the normal two-site world.

func settle() -> void:
	game._sync_units(0.0)
	game._refresh()
	for i in 3:
		await process_frame
	game._refresh()
	await process_frame

# The panel sits bottom left, no wider or taller than its contents, clear of the stock column.
func fits(label: String, max_height := 240.0) -> Rect2:
	var view = game.production_view
	var rect: Rect2 = view.panel.get_global_rect()
	var stock: Rect2 = game.hud.get_node("StockPanel").get_global_rect()
	check(view.panel.visible and rect.size.is_equal_approx(view.panel.get_combined_minimum_size()),label+" panel fits its contents: %s" % rect)
	check(rect.position.x <= 10.0 and rect.end.x < stock.position.x and rect.end.y <= root.get_visible_rect().size.y-30.0 and rect.size.y <= max_height,
		label+" panel is compact and clear of the stock column: %s" % rect)
	for card: Node in view.cards.find_children("*","Button",true,false):
		if card.is_visible_in_tree():
			check(rect.grow(0.5).encloses(card.get_global_rect()),label+" control inside the panel: "+str(card.name))
	return rect

func of(kind: String) -> String:
	var p = game.production_view.production
	for id: String in p.buildings:
		if p.buildings[id].kind == kind: return id
	return p.add_building(kind,Map.site_anchor("blue_north")+Vector2(40+p.buildings.size()*3,55),true)

func run() -> void:
	await open("blue_north","prepared_pair")
	var f = game.forces
	var view = game.production_view
	game.economy.gold = 3000.0
	var at: Vector2 = Map.site_anchor("blue_north")
	game.focus = World.to_metres(at)
	game.altitude = 300.0
	game._update_camera()

	check(not game.controls_help.visible and game.status.tooltip_text.contains("Ctrl+I"),"The control hints moved into the status line's tooltip")

	var rifle: String = f.add_controlled_product("infantry",at+Vector2(0,20))
	game.select_unit(rifle)
	await settle()
	var unit_panel := fits("Infantry")
	check(not view.detail.text.contains("Choose an order") and view.detail.tooltip_text.contains("Right-click"),"Order instructions are a tooltip")
	var move: Button = view.order_buttons.move
	check(move.size.x <= 56.0 and move.size.y <= 56.0 and move.tooltip_text.contains("(M)"),"Order tiles are small and name their key on hover: %s" % move.size)
	check(view.demobilize_button.visible and view.demobilize_button.size.x <= 30.0 and view.demobilize_button.tooltip_text.begins_with("Demobilize"),"Demobilize is a corner icon with a tooltip")

	game.select_unit("")
	view.select(of("steel_mill"))
	await settle()
	var mill := fits("Steel Mill",180.0) # 180: room for the logistics upgrade button (merged 2026-11-28).
	check(mill.size.x < unit_panel.size.x*0.5 and view.queue_box == null,"A building with nothing to make has a narrow panel and no queue")

	var barracks := of("barracks")
	view.select(barracks)
	view.queue_product("infantry")
	await settle()
	fits("Barracks")
	check(not view.detail.text.contains("Click a card") and view.decommission_button.visible and view.decommission_button.size.x <= 30.0,"Recruit instructions are gone and Decommission is a corner icon")
	var card: Button = view.product_buttons.infantry
	check(card.size.x <= 64.0 and card.size.y <= 64.0 and card.tooltip_text.begins_with("Infantry"),"Recruit cards fit a 24px model portrait and are named on hover: %s" % card.size)
	check(view.queue_slots.size() == 5 and view.queue_slots[0].size.x <= 42.0 and view.queue_slots[0].tooltip_text.contains("Infantry"),"The queue is five small squares")
	game.economy.gold = 0.0
	await settle()
	var badge: Label = card.get_meta("construction_content")[2]
	check(card.disabled and badge.visible and card.tooltip_text.contains("Needs"),"An unavailable card shows a badge and says why on hover: "+card.tooltip_text)
	await settle()
	check(card.tooltip_text.count("Needs %d" % int(card.text.split("\n")[2].to_int())) <= 1,"The reason is not repeated by later refreshes: "+card.tooltip_text)
	game.economy.gold = 3000.0

	view.select(of("embassy"))
	await settle()
	fits("Embassy")
	check(view.trade_site_button.is_visible_in_tree(),"The Embassy keeps its trade-site switch")

	view.select(of("uav_factory"))
	await settle()
	fits("UAV Factory")

	view.select("")
	game.select_unit(game.player_bulldozers()[0])
	await settle()
	fits("Bulldozer",180.0)
	for category: String in view.BUILD_CATEGORIES:
		view.category_tabs[category].pressed.emit()
		await settle()
		fits("Bulldozer "+category,180.0)

	var group: Array[String] = [rifle]
	for i in 3:
		group.append(f.add_controlled_product("infantry",at+Vector2(-20+i*9,30)))
	game.select_unit(rifle)
	for id in group.slice(1):
		game.toggle_unit(id)
	await settle()
	var roster = view.selection_roster
	check(roster.visible and roster.entries[rifle].button.size == Vector2(44,44) and roster.entries[rifle].button.tooltip_text.contains(rifle),"Roster cards are small and named on hover")
	check(not roster.get_global_rect().intersects(view.panel.get_global_rect()),"Roster clears the command panel")
	check(not roster.train_name.visible and not roster.train_save.visible,"Layout naming is hidden until asked for")
	roster.save_toggle.button_pressed = true
	check(roster.train_name.visible and roster.train_save.visible,"Save shows the layout name field")

	game.select_unit("")
	await settle()
	f._units[rifle].destination = null
	check(game.hover_text(f._units[rifle]).contains("Stopped"),"The hover flag names the current status")
	f.submit_move(rifle,at+Vector2(60,20))
	check(game.hover_text(f._units[rifle]).contains("Moving"),"A moving unit says so")

	if failures == 0:
		print("PASS: compact panels, cards, queue, corner actions, roster and hover flag")
	else:
		printerr("FAIL COUNT: %d" % failures)
	quit(0 if failures == 0 else 1)

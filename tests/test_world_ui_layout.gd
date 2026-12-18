extends "res://tests/test_world_engineer_works.gd"

# Integrated layout checks through the world scene after the November HUD pass.
# Labels and buttons must fit at the project's normal 1184x752 viewport.
var helper_pids: Array[int] = []

func settle() -> void:
	await process_frame
	await process_frame

func snapshot(file: String) -> void:
	if not "render" in OS.get_cmdline_user_args(): return
	for i in 8: await process_frame
	await RenderingServer.frame_post_draw
	var directory := OS.get_environment("RTS_UI_SNAPSHOT_DIR")
	if directory.is_empty(): directory = "res://planning/media"
	check(root.get_texture().get_image().save_png(directory.path_join(file)) == OK,"Integrated HUD screenshot saved")

func inside(parent: Control, child: Control, message: String) -> void:
	check(parent.get_global_rect().grow(0.1).encloses(child.get_global_rect()),message)

func panel_bounds() -> void:
	var view = game.production_view
	check(Rect2(Vector2.ZERO,root.get_visible_rect().size).encloses(view.panel.get_global_rect()),"Command panel stays in viewport")
	check(view.panel.get_global_rect().end.x < game.hud.get_node("StockPanel").get_global_rect().position.x,"Command panel clears stock and minimap")
	for button: Button in view.product_buttons.values()+view.build_buttons.values()+view.work_buttons.values()+view.order_buttons.values()+view.queue_slots:
		if button.is_visible_in_tree(): inside(view.panel,button,"Visible command button fits: "+str(button.name))
	for button: Button in view.product_buttons.values()+view.build_buttons.values():
		if not button.is_visible_in_tree(): continue
		var content: Array = button.get_meta("construction_content")
		check(content[0].visible and content[0].get_global_rect().end.y <= content[3].global_position.y,"Title above model "+button.name)
		check(content[3].texture.get_image().get_pixel(0,0).a == 0,"Transparent model corner "+button.name)
		for label: Node in button.find_children("*","Label",true,false):
			inside(button,label,"Card label fits: "+button.text)
	if view.training_controls.frame.visible:
		inside(view.panel,view.training_controls.frame,"Training fits command panel")
		check(not view.cards.get_global_rect().intersects(view.training_controls.frame.get_global_rect()),"Cards clear training controls")

func toolbar_bounds() -> void:
	if not game.spectator_mode:
		var menu: MenuButton = game.hud.get_node("NewMap")
		check(not game.hud.has_node("DeveloperTools") and not game.hud.get_node("CommanderToolbar").visible,"No test toolbar during play")
		check(not game.commander_button.visible and not game.raid_button.visible and not game.fog_button.visible,"Testing actions stay off the HUD")
		check(not menu.get_global_rect().intersects(game.duel_pause.get_global_rect()),"Game menu clears pause")
		var popup := menu.get_popup()
		var scenarios := popup.get_item_submenu_node(popup.get_item_index(2))
		scenarios.about_to_popup.emit()
		scenarios.get_item_submenu_node(0).id_pressed.emit(1)
		check(game.commander_focus.selected == 1,"Scenario menu selects commander focus")
		var fog: bool = game.fog_button.button_pressed
		scenarios.id_pressed.emit(14)
		check(game.fog_button.button_pressed != fog,"Scenario menu toggles fog")
		scenarios.id_pressed.emit(14)
		return
	var controls: Array = [game.commander_focus,game.commander_style,game.commander_button,game.duel_button,game.duel_pause,game.duel_rate]
	var backing: Control = game.hud.get_node("CommanderToolbar")
	for i in controls.size():
		var a: Control = controls[i]
		if not a.visible: continue
		inside(backing,a,"Toolbar control fits grouping")
		for j in range(i+1,controls.size()):
			var b: Control = controls[j]
			if b.visible: check(not a.get_global_rect().grow(-0.1).intersects(b.get_global_rect().grow(-0.1)),"Toolbar controls do not overlap")

func _run() -> void:
	game = load(ProjectSettings.get_setting("application/run/main_scene")).instantiate()
	root.add_child(game)
	current_scene = game
	game.set_physics_process(false)
	await settle()
	var view = game.production_view
	var production = view.production
	var f = game.forces
	f._enemies.clear()
	game.economy.gold = 5000
	game._refresh()
	toolbar_bounds()
	check(not game.status.visible and not game.treasury.visible,"Player HUD has no footer or duplicate text counters")
	for counter: Button in game.counters:
		check(counter.visible and counter.icon != null and counter.get_global_rect().end.y <= 40,"Pictorial counter in top row")
		check(counter.get_node("PerMinute").text.ends_with("/min"),"Rate beside "+counter.name)
	var frame: Rect2 = game.hud.get_node("MinimapFrame").get_global_rect()
	check(game.hud.get_node("StockPanel").get_global_rect().end.x == frame.position.x,"Stocks touch minimap")
	check(game.dozer_button.icon != null and game.dozer_button.get_global_rect().end.y == frame.position.y,"Dozer portrait touches minimap")
	inside(game.hud.get_node("ResourceReadout"),game.treasury,"Treasury fits resource backing")
	check(game.treasury.get_global_rect().end.x < game.fit_button.position.x,"Treasury clears camera control")
	for key: String in game.stock_labels:
		inside(game.stock_labels[key].get_parent(),game.stock_labels[key],"Stock value fits row")
		inside(game.stock_labels[key].get_parent(),game.stock_labels[key].get_parent().get_child(1),"Stock icon fits row") # Icons replaced name labels (2026-12-17).
	game.focus = World.to_metres(Vector2(300,330))
	game.altitude = 420
	game._update_camera()
	game._sync_units(0)
	game.shortage_tab.button_pressed = true
	await settle()
	check(Rect2(Vector2.ZERO,root.get_visible_rect().size).encloses(game.side_tabs.get_global_rect())
		and not game.side_tabs.get_global_rect().intersects(frame),"Side tabs and shortage panel fit above the minimap")
	check(is_equal_approx(game.side_tabs.position.y,56.0),"The compact side tiles start near the top toolbar")
	check(Rect2(Vector2.ZERO,root.get_visible_rect().size).encloses(game.shortage_panel.get_global_rect())
		and not game.shortage_panel.get_global_rect().intersects(game.side_tabs.get_global_rect()),"The shortage details fit beside the tiles")
	for tile: Button in game.side_tabs.get_children():
		check(tile.get_node("Art").texture != null and tile.get_node("Title").text == tile.accessibility_name,"Side tile shows artwork under its small title")
		check(tile.size.is_equal_approx(Vector2(96,76)),"Side tiles use the compact size")
		inside(tile,tile.get_node("Art"),"Blender artwork fits its tile")
		inside(tile,tile.get_node("Title"),"The complete tile title fits")
	for tile: Button in [game.contact_tab,game.shortage_tab]:
		var border: Color = tile.get_theme_stylebox("normal").border_color
		check(border.r > border.g*2.0,"Contact and shortage tiles use red outside borders")
	await snapshot("world-hud-side-tabs.png")
	game.commander_label.text = "Ridge Pass · viewing Blue North\nOutpost held\nRed: Balanced"
	game.HUDControls.refresh(game)
	check(not game.hud.get_node("CommanderReadout").get_global_rect().intersects(game.side_tabs.get_global_rect()),"Scenario readout clears the higher side tiles")
	game._refresh()
	game.shortage_tab.button_pressed = false
	await snapshot("world-hud-final-toolbar.png")
	var dozer: String = game.player_bulldozers()[0]
	mouse(game.screen_position(f._units[dozer].position),MOUSE_BUTTON_LEFT)
	await settle()
	check(view.mode() == "dozer","Normal Bulldozer selection opens construction")
	var deck: Array = view._deck_buttons()
	var first_enabled := -1
	for index in mini(deck.size(),view.DECK_KEYS.size()):
		if not deck[index].disabled:
			first_enabled = index
			break
	check(first_enabled >= 0,"Construction deck exposes an available keyboard action")
	if first_enabled >= 0:
		var shortcut := InputEventKey.new()
		shortcut.keycode = view.DECK_KEYS[first_enabled]
		shortcut.alt_pressed = true
		shortcut.pressed = true
		root.push_input(shortcut,true)
		check(view.placing != "","Alt shortcut activates a visible construction card")
		view.placing = ""
	for category: String in view.BUILD_CATEGORIES:
		mouse(view.category_tabs[category].get_global_rect().get_center(),MOUSE_BUTTON_LEFT)
		await settle()
		check(view.build_category == category,"Normal category click switches construction tab")
		check(view.placing == "","Category clicks do not arm building placement")
		panel_bounds()
		await snapshot("world-hud-final-construction-"+category+".png")
	var rifle: String = f._units.values().filter(func(u): return u.get("variant","") == "infantry")[0].id
	game.select_unit(rifle)
	game._sync_units(0)
	game._refresh()
	await settle()
	panel_bounds()
	for order: String in ["move","bound_advance","attack","suppress","call_fire"]:
		mouse(view.order_buttons[order].get_global_rect().get_center(),MOUSE_BUTTON_LEFT)
		check(game.pending_order == order,"Normal order card arms "+order)
		var escape := InputEventKey.new()
		escape.keycode = KEY_ESCAPE
		escape.pressed = true
		root.push_input(escape,true)
		check(game.pending_order == "","Escape cancels targeting")
	game.notice_time = 0 # Fixture physics is paused; expire the previous order hint.
	game._sync_units(0)
	game._refresh()
	await snapshot("world-hud-final-unit.png")
	check(not game.unit_nodes[rifle].symbol.visible,"Selected unit has no floating name")
	check(not view.training_controls.frame.visible and not view.equip_box.visible and not view.cards.get_node("InfantryEquipment").visible,"Field infantry has no Barracks actions")
	for kind: String in ["barracks","vehicle_factory","uav_factory","construction_center","helo_factory","air_factory","artillery_factory"]:
		var id: String = production.add_building(kind,Vector2(380,333),true)
		game.select_unit("")
		view.select(id)
		game._refresh()
		await settle()
		panel_bounds()
		if kind == "uav_factory":
			check(view.portrait.visible and not view.title.visible and not view.detail.text.contains("HP"),"Factory portrait replaces ID and numeric health")
			check(view.condition.visible and view.condition.value == 100.0 and view.upgrade_button.size.y >= 48,"Factory health and larger upgrade action")
		if kind in ["barracks","vehicle_factory","uav_factory"]:
			await snapshot("world-hud-final-"+kind+".png")
	var Research = preload("res://campaign/research.gd")
	var research_saved: Dictionary = f.research.blue.export_state()
	var lab_id: String = production.add_building("research_facility",Vector2(372,325),true)
	f.set_world_buildings(production.buildings)
	game.select_unit("")
	view.select(lab_id)
	game._refresh()
	await settle()
	view.cards.get_node("ResearchTree").pressed.emit()
	await settle()
	var tree = view.research_panel
	check(tree != null and tree.visible,"Research facility opens AoE1 tech tree panel")
	check(Rect2(Vector2.ZERO,root.get_visible_rect().size).grow(0.5).encloses(tree.get_global_rect()),"Tech tree panel fits 1184x752 viewport: %s in %s" % [tree.get_global_rect(),root.get_visible_rect()])
	check(tree.branches.tab_count == 6 and tree.branches.get_tab_title(tree.branches.current_tab) == "All","Tech tree opens on panoramic All tab alongside 5 branch tabs")
	check(tree.legend_bar.get_child_count() == tree.ROLE_ORDER.size(),"Role legend displays every card role swatch")
	for badge: Control in tree.legend_bar.get_children():
		inside(tree,badge,"Legend badge fits tech tree header: "+badge.name)
	for node_id: String in Research.NODES:
		check(tree.NODE_ROLE.has(node_id) and tree.ROLES.has(tree.NODE_ROLE[node_id]),"Explicit role color assigned for "+node_id)
		var card: Button = tree.rows[node_id]
		var title: Label = card.get_node("Title")
		var capability: Label = card.get_node("Capability")
		var progress: Label = card.get_node("Progress")
		var icon: TextureRect = tree.portraits[node_id]
		var art_path := "res://assets/ui/catalogue/" + String(tree.ART[node_id]) + ".png"
		check(ResourceLoader.exists(art_path) and icon.texture != null and icon.size == Vector2(32,32),"Compact model icon loaded for "+node_id)
		check(title.text == Research.NODES[node_id].name and not capability.text.strip_edges().is_empty(),"Title and capability visible for "+node_id)
		check(card.tooltip_text.contains(Research.NODES[node_id].effect),"Full capability details in tooltip for "+node_id)
		for content: Control in [title,capability,progress,icon]:
			inside(card,content,"Card content fits for "+node_id)
			check(content.mouse_filter == Control.MOUSE_FILTER_IGNORE,"Card content passes clicks for "+node_id)
		check(icon.position.x + icon.size.x <= title.position.x and icon.position.y + icon.size.y <= capability.position.y,"Icon clears text for "+node_id)
		var text_rows := [title,capability,progress,tree.meters[node_id]]
		for index in text_rows.size() - 1:
			var upper: Control = text_rows[index]
			var lower: Control = text_rows[index + 1]
			check(upper.position.y + upper.size.y <= lower.position.y,"%s clears %s for %s (%.1f <= %.1f)" % [upper.name,lower.name,node_id,upper.position.y + upper.size.y,lower.position.y])
	var first_project: Button = tree.rows.machine_gun
	check(not first_project.disabled,"Starting research is available")
	first_project.pressed.emit()
	check(f.research.blue.active == "machine_gun","Selecting a research card starts its project")
	var expected_edges := 0
	for node_id: String in Research.NODES:
		if Research.NODES[node_id].requires != "": expected_edges += 1
	check(tree.tree_canvas.branch_spans.size() == 5 and tree.tree_canvas.connectors.size() == expected_edges,"Panoramic All view spans 5 branches and all %d prerequisite connectors" % expected_edges)
	f.research.blue.completed.machine_gun = true
	f.research.blue.completed.shock = true
	f.research.blue.combat_score = 1500.0
	f.research.blue.active = "specialist"
	f.research.blue.progress.specialist = 75.0
	tree.refresh()
	await settle()
	var edge_states := {}
	for edge: Dictionary in tree.tree_canvas.connectors:
		edge_states[edge.from+"->"+edge.to] = edge.state
		var pts: PackedVector2Array = edge.points
		var parent_btn: Button = tree.rows[edge.from]
		var child_btn: Button = tree.rows[edge.to]
		check(pts[0].distance_to(Vector2(roundf(parent_btn.position.x+parent_btn.size.x*0.5),parent_btn.position.y+parent_btn.size.y)) <= 1.0,"Connector starts at parent bottom center: "+edge.from)
		check(pts[pts.size()-1].distance_to(Vector2(roundf(child_btn.position.x+child_btn.size.x*0.5),child_btn.position.y)) <= 1.0,"Connector ends at child top center: "+edge.to)
		for seg in range(pts.size()-1):
			var d: Vector2 = (pts[seg+1]-pts[seg]).abs()
			check(d.x <= 0.01 or d.y <= 0.01,"Connector segment is orthogonal: %s->%s" % [edge.from,edge.to])
	check(edge_states.get("machine_gun->shock","") == "done" and edge_states.get("shock->specialist","") == "active" and edge_states.get("shock->grenades","") == "ready" and edge_states.get("specialist->capacity","") == "locked","Connector pipes reflect done, active, ready and locked prerequisites")
	await snapshot("world-tech-tree-all.png")
	tree.scroll.scroll_horizontal = 1350
	await snapshot("world-tech-tree-all-mid.png")
	tree.scroll.scroll_horizontal = 0
	for tab_idx in tree.branches.tab_count:
		tree.branches.current_tab = tab_idx
		tree.refresh()
		await settle()
		var tab_name: String = tree.branches.get_tab_title(tab_idx)
		var shown_ids: Array = tree.rows.keys().filter(func(k): return tree.rows[k].visible)
		check(shown_ids.size() == (Research.NODES.size() if tab_name == "All" else Research.NODES.keys().filter(func(k): return Research.NODES[k].get("branch","Infantry") == tab_name).size()),"Tab filters expected nodes: "+tab_name)
		for i in shown_ids.size():
			var id_a: String = shown_ids[i]
			var tier_a: int = int(Research.NODES[id_a].tier)
			var rect_a := Rect2(tree.rows[id_a].position,tree.rows[id_a].size)
			var band_top: float = tree.HEADER_H + float(tier_a - 1) * tree.BAND_H
			check(rect_a.position.y >= band_top and rect_a.end.y <= band_top + tree.BAND_H,"Card sits inside horizontal Tier %d band: %s" % [tier_a,id_a])
			for j in range(i+1,shown_ids.size()):
				var id_b: String = shown_ids[j]
				var rect_b := Rect2(tree.rows[id_b].position,tree.rows[id_b].size)
				check(not rect_a.intersects(rect_b),"Cards do not overlap on %s: %s vs %s" % [tab_name,id_a,id_b])
		if tab_name != "All":
			check(tree.tree_canvas.custom_minimum_size.x <= tree.scroll.size.x + 1.0,"Single-branch tab fits horizontally without scrolling: "+tab_name)
		if tab_name in ["Infantry","Drones","Aircraft"]:
			await snapshot("world-tech-tree-"+tab_name.to_lower()+".png")
	tree.hide()
	production.buildings.erase(lab_id)
	f.set_world_buildings(production.buildings)
	f.research.blue.import_state(research_saved)
	# Explicit mock-only helpers ensure the spectator UI check never uses API keys.
	for port in [8841,8842]:
		helper_pids.append(OS.create_process("py",[ProjectSettings.globalize_path("res://tools/commander_helper/helper.py"),"--port",str(port),"--backend","mock"]))
	await create_timer(1).timeout
	game.start_model_duel({"port":8841,"blue_port":8842},false)
	game._refresh()
	await settle()
	toolbar_bounds()
	check(game.hud.get_node("CommanderReadout").visible,"Spectator status backing is visible")
	inside(game.hud.get_node("CommanderReadout"),game.commander_label,"Spectator status fits backing")
	check(game.commander_cards.cards.blue.panel.size == Vector2(130,130) and game.commander_cards.cards.red.panel.size == Vector2(130,130),"Commander squares are 130x130")
	check(not game.hud.get_node("PopulationReadout").visible,"Spectator hides inactive population backing")
	check(not game.save_button.visible and not game.commander_focus.visible and not game.raid_button.visible and not game.hud.get_node("StockPanel").visible \
		and game.commander_button.visible,"Spectator hides player and development controls but keeps restart")
	await snapshot("world-hud-final-spectator.png")
	game.queue_free()
	await process_frame
	for pid: int in helper_pids:
		if pid > 0 and OS.is_process_running(pid): OS.kill(pid)
	if failures == 0: print("PASS: integrated HUD bounds, construction tabs, normal order clicks, recruitment and mock spectator toolbar")
	quit(1 if failures else 0)

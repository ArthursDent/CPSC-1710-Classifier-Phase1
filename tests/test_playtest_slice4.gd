extends "res://tests/test_world_two_site_access.gd"

# Playtest batch slice 4 (planning/playtest-2026-11-26.md, items 9-14) through the normal two-site world.
const Rail = preload("res://campaign/rail.gd")
const Data = preload("res://campaign/production_data.gd")
const Diplomacy = preload("res://campaign/diplomacy.gd")
const Production = preload("res://campaign/production.gd")

func _commander_error() -> String:
	var p = game.production_view.production
	var barracks: String = p.buildings.keys().filter(func(id): return p.buildings[id].kind == "barracks")[0]
	return p.queue_error(barracks,"commander",9999.0,game.economy.stockpiles)

func run() -> void:
	await open("blue_north","prepared_pair")
	var f = game.forces
	var p = game.production_view.production
	await step(0.5)

	# 9, 11, 12: values as the game charges them (workbook applied).
	check(Data.WORKS.bunker.cost == 100.0,"Bunker costs 100g")
	for id: String in ["bulldozer","miner"]:
		check(Data.PRODUCTS.cargo_truck.sheet.movement == Data.PRODUCTS[id].sheet.movement,"Cargo Truck moves like the "+id)
	check(Diplomacy.SUPPLIERS.uas.meeting_fee == 100.0,"UAS Supplier meeting costs 100g")

	# 12: Small ISR waits for the UAS Supplier, then starts at 5/min.
	var factory := ""
	for id: String in p.buildings:
		if p.buildings[id].kind == "uav_factory": factory = id
	if factory == "": factory = p.add_building("uav_factory",Map.site_anchor("blue_north")+Vector2(40,40),true)
	game.diplomacy.agreements.erase("uas")
	await step(0.2)
	# User playtest 2026-12-09: the world drops the UAS Supplier lock, so Small ISR builds from the start.
	check(p.uav_rates(factory,"isr").small == 2.5,"Small ISR runs at half rate, 2.5/min without UAV import: %s" % [p.uav_rates(factory,"isr")])
	check(p.uav_rates(factory,"attack").small == 5.0,"Small Attack runs at half rate, 5/min: %s" % [p.uav_rates(factory,"attack")])

	# 10: one Commander per site, whether queued, walking, embedded or carried.
	check(_commander_error() == "","First Commander can be ordered: "+_commander_error())
	var barracks: String = p.buildings.keys().filter(func(id): return p.buildings[id].kind == "barracks")[0]
	check(p.queue(barracks,"commander",game.economy),"Commander queued")
	check(_commander_error() == "One Commander per site","A queued Commander blocks a second: "+_commander_error())
	p.cancel(barracks,p.buildings[barracks].queue.size()-1,game.economy)
	check(_commander_error() == "","Cancelling frees the slot")
	var officer: String = f.add_controlled_product("commander",Map.site_anchor("blue_north")+Vector2(0,30))
	check(_commander_error() == "One Commander per site","A walking Commander blocks a second")
	var host: String = f.add_controlled_product("infantry",f._units[officer].position+Vector2(3,0))
	check(f.bind_commander([officer,host]) == "" and not f._units.has(officer),"Commander embeds")
	check(_commander_error() == "One Commander per site","An embedded Commander blocks a second")
	check(not f.commander_in_service("blue_south"),"The other site keeps its own slot")
	f.home_site_id = "blue_south" # He steps out while the other site is the one being stepped.
	check(f.leave_commander(host) == "","Commander steps out")
	f.home_site_id = "blue_north"
	check(f.commander_in_service("blue_north") and not f.commander_in_service("blue_south"),"He keeps his home site")
	for id: String in f._units.keys():
		if f.is_commander(id): f._units.erase(id)
	check(_commander_error() == "","A lost Commander can be replaced")

	# 13: the HUD Fuel expenditure includes the standing Fuel export.
	game.fuel.burn_rate = 0.0
	game.diplomacy.standing.erase("export:fuel")
	game._refresh()
	check(game.treasury.text.contains("−0.0 per min"),"No burn, no export: "+game.treasury.text)
	game.diplomacy.standing["export:fuel"] = {"direction":"export","supplier":"fuel","resource":"fuel","quantity":30,"due":999999}
	game._refresh()
	var shown := "−%.1f per min" % (30.0*60.0/Diplomacy.MONTH_SECONDS)
	check(game.treasury.text.contains(shown),"Standing Fuel export counts (%s): %s" % [shown,game.treasury.text])
	game.diplomacy.standing.erase("export:fuel")

	# 14: demolish built track from the section panel.
	var rail: Rail = f.rail
	var from := Map.site_anchor("blue_north")+Vector2(-20.0,125.0)
	var plan := rail.plan_route(from,from+Vector2(30.0,0.0),game.height_at,game.all_buildings())
	check(plan.error == "","Test track plans: "+str(plan.error))
	game.economy.gold = 2000.0
	game.economy.stockpiles["steel"] = 40
	var built := rail.build_route(plan,game.economy,"blue","blue_north",true)
	check(built.error == "" and built.sections.size() > 2,"Test track laid: "+str(built.error))
	var target: String = built.sections[1]
	rail.sections[target].state = "site"
	check(rail.demolish_error(target) != "","Unfinished track cannot be demolished")
	rail.sections[target].state = "operational"
	check(rail.demolish_error(target,"red") != "","Enemy cannot demolish our track")
	rail.trains["probe"] = {"section_id":target,"order":{}}
	check(rail.demolish_error(target) == "A train is using this track","Occupied track stays")
	rail.trains["probe"] = {"section_id":"","order":{"phase":"move","seg_idx":0,"segments":[{"section_id":target}]}}
	check(rail.demolish_error(target) == "A train is routed over this track","Routed track stays")
	rail.trains.erase("probe")
	game.rail_view.sync()
	game._click_select(aim(Rail.section_center(rail.sections[target])))
	game._sync_units(0.0)
	game._refresh()
	var view = game.production_view
	check(view.selected_rail == target and view.drone_buttons.has("demolish_track"),"Section panel offers Demolish")
	if "render" in OS.get_cmdline_user_args():
		for i in 6:
			await process_frame
		await RenderingServer.frame_post_draw
		root.get_texture().get_image().save_png("res://planning/media/rail-demolish.png")
	var gold: float = game.economy.gold
	if view.drone_buttons.has("demolish_track"):
		view.drone_buttons["demolish_track"].pressed.emit()
	check(not rail.sections.has(target) and not game.rail_view.section_nodes.has(target),"Demolish removes the section and its model")
	check(game.economy.gold == gold,"No refund")

	if failures == 0:
		print("PASS: slice 4 balance values, Small ISR unlock, one Commander per site, Fuel expenditure and track demolish")
	else:
		printerr("FAIL COUNT: %d" % failures)
	quit(0 if failures == 0 else 1)

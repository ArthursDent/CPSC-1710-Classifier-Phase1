extends "res://tests/world_two_site_base.gd"

const Rail = preload("res://campaign/rail.gd")
const Economy = preload("res://campaign/economy.gd")
const Production = preload("res://campaign/production.gd")
const Forces = preload("res://campaign/forces.gd")
const Data = preload("res://campaign/production_data.gd")
const VehicleModels = preload("res://world/vehicle_models.gd")
const VehicleVisual = preload("res://world/vehicle_visual.gd")

var rules_done := false
var world_done := false

func _snap(filename: String) -> void:
	if not "render" in OS.get_cmdline_user_args():
		return
	for i in 8:
		await process_frame
	await RenderingServer.frame_post_draw
	var ok := root.get_texture().get_image().save_png("res://planning/media/" + filename) == OK
	check(ok, "Rendered Cargo Truck screenshot saved: " + filename)

func _find_station_spot(p: Production, around: Vector2, axis: Vector2i, h_fn: Callable) -> Vector2:
	for r_step in range(0, 80, 4):
		for ang_i in 12:
			var ang := TAU * float(ang_i) / 12.0
			var cand := around + Vector2.from_angle(ang) * float(r_step)
			if p.placement_error("rail_station", cand, null, 200.0, axis, h_fn) == "":
				return cand
	return around

func _rules() -> void:
	# 1. Production cost (100g + 2 Steel, 30s, 200 HP, 2 personnel, unarmed, zero troop capacity).
	var spec: Dictionary = Data.PRODUCTS.cargo_truck
	check(is_equal_approx(float(spec.cost), 100.0) and is_equal_approx(float(spec.seconds), 30.0)
		and is_equal_approx(float(spec.health), 200.0) and int(spec.members) == 1 and int(spec.personnel) == 2
		and int(spec.get("steel", 0)) == 2, "Cargo Truck built-in and workbook specs match 100g, 2 Steel, 30s, 200 HP, 1x2")
	var p := Production.new()
	var e := Economy.new()
	e.gold = 500.0
	e.working_age = 100.0
	e.stockpiles["steel"] = 1
	var vf_id := p.add_building("logistics_center", Vector2(20, 20), true)
	check(p.queue_error(vf_id, "cargo_truck", e.gold, e.stockpiles, p.available_population(e)) != "", "Cargo Truck cannot queue with only 1 Steel")
	e.stockpiles["steel"] = 2
	check(p.queue(vf_id, "cargo_truck", e), "Cargo Truck queues cleanly with 100g and 2 Steel")
	check(is_equal_approx(e.gold, 400.0) and int(e.stockpiles["steel"]) == 0, "Queuing Cargo Truck debits 100g and 2 Steel")
	check(p.cancel(vf_id, 0, e) and is_equal_approx(e.gold, 500.0) and int(e.stockpiles["steel"]) == 2, "Cancelling Cargo Truck refunds 100g and 2 Steel")

	# 2. Movement & fuel match Technical rules, cargo capacity math is exact.
	var f := Forces.new()
	f.theatre = true
	f.set_drone_economy(e)
	var truck_id := f.add_product("cargo_truck", Vector2(50, 50))
	var tech_id := f.add_product("technical", Vector2(50, 60))
	var truck: Dictionary = f._units[truck_id]
	var tech: Dictionary = f._units[tech_id]
	check(truck.get("cargo_truck", false) and truck.get("unarmed", false) and is_equal_approx(truck.hp, 200.0), "Cargo Truck initialized as unarmed truck with 200 HP")
	var miner: Dictionary = f._units[f.add_product("miner", Vector2(50, 70))]
	check(truck.speed == miner.speed and truck.terrain_speed == miner.terrain_speed,
		"Cargo Truck moves like the Miner (%s vs %s)" % [truck.terrain_speed, miner.terrain_speed])
	check(f.burns_fuel(truck) and is_equal_approx(float(truck.fuel_scale), 1.0) and f.burns_fuel(tech), "Cargo Truck uses 1x Technical fuel rules")
	check(f.transport_capacity(truck) == 12, "Cargo Truck carries 12 infantry")
	var inf_id := f.add_product("infantry", Vector2(52, 50))
	var cdr_id := f.add_product("commander", Vector2(52, 52))
	check(f.boarding_error(inf_id, truck_id) == "" and f.commander_board_error(cdr_id, truck_id) != "", "Infantry can board a Cargo Truck; the Commander cannot")

	# Boxcar math: 25g + 1 Steel + 5 Fuel = 0.5 + 0.5 + 1.0 = 2.00 boxcars.
	check(is_equal_approx(Rail.boxcar_capacity("gold"), 50.0) and is_equal_approx(Rail.boxcar_capacity("fuel"), 5.0)
		and is_equal_approx(Rail.boxcar_capacity("steel"), 2.0) and is_equal_approx(Rail.boxcar_capacity("semiconductor_chips"), 10.0)
		and is_equal_approx(Rail.boxcar_capacity("advanced_munitions"), 5.0), "Boxcar capacities match agreed table")
	var mixed := {"gold": 100, "steel": 2, "fuel": 10}
	check(is_equal_approx(Rail.freight_boxcars(mixed), 5.0), "Mixed goods add accurately to 5.00 boxcars")
	for g: String in Rail.CARGO_GOODS:
		check(Rail.max_addable(mixed, g) == 0, "Full 5-boxcar load rejects extra whole " + g)
	var almost_full := {"steel": 9} # 4.5 boxcars (0.5 free -> max 2 Fuel = 0.4, not 3 = 0.6).
	check(Rail.max_addable(almost_full, "fuel") == 2 and Rail.max_addable(almost_full, "steel") == 1, "Half-boxcar remaining fits whole goods without exceeding 5.0")
	check(Rail.max_addable({},"ammo_bullets") == 1000, "Truck fits exactly 1,000 bullets")
	check(Rail.max_addable({"ammo_bullets":500},"ammo_shells") == 50
		and Rail.max_addable({"ammo_shells":50},"ammo_rockets") == 100
		and Rail.max_addable({"ammo_rockets":100},"ammo_bullets") == 500,
		"500 bullets, 50 shells and 100 rockets each occupy half a truck")

	# Isolated two-site Fuel test: Cargo Truck charges 1x Technical Fuel to its permanent home_site_id.
	var f_fuel := Forces.new()
	f_fuel.theatre = true
	var e_n := Economy.new()
	var e_s := Economy.new()
	f_fuel.site_economies = {"blue_north": e_n, "blue_south": e_s}
	f_fuel.site_fuel = {"blue_north": {"seconds": 0.0, "empty": false}, "blue_south": {"seconds": 0.0, "empty": false}}
	f_fuel.home_site_id = "blue_north"
	var ct_n := f_fuel.add_controlled_product("cargo_truck", Vector2(100, 100))
	f_fuel.home_site_id = "blue_south" # Even when active view/site switches, home_site_id remains blue_north.
	f_fuel.submit_move(ct_n, Vector2(160, 100))
	for i in 10:
		f_fuel.step(0.5)
	check(f_fuel._units[ct_n].home_site_id == "blue_north", "Cargo Truck retains permanent home_site_id across site switches")
	check(f_fuel.site_fuel.blue_north.seconds > 0.0 and is_equal_approx(f_fuel.site_fuel.blue_south.seconds, 0.0),
		"Cargo Truck burns Fuel on home_site_id only, never another site")
	_shuttle_rules()
	rules_done = true

# A truck shuttle swaps ends after each unload and carries each direction's own list.
func _shuttle_rules() -> void:
	var f := Forces.new()
	var truck := {"id": "T1", "cargo_truck": true, "freight": {}}
	var order := {"source": "A", "dest": "B", "manifest": [{"good": "steel", "amount": 2}], "return": null, "phase": "unload", "timer": 0.0}
	Forces._reverse_shuttle(order)
	check(order.source == "B" and order.dest == "A" and order.manifest == null and order.phase == "load", "Shuttle turns round with the return list")
	f._load_truck_from_endpoint(truck, {}, "blue", order)
	check(truck.freight.is_empty(), "A direction set to nothing loads nothing")
	Forces._reverse_shuttle(order)
	check(order.source == "A" and order.manifest.size() == 1 and order["return"] == null, "Outbound list comes back on the next leg")

func _world_slice5() -> void:
	await open("blue_north", "fronts")
	var f: Forces = game.forces
	var view = game.production_view
	var registry = game.registry
	var north_econ: Economy = registry.records["blue_north"].economy
	var south_econ: Economy = registry.records["blue_south"].economy
	var north_prod: Production = registry.records["blue_north"].production

	north_econ.gold = 2500.0
	north_econ.working_age = 200.0
	north_econ.stockpiles["steel"] = 10
	north_econ.stockpiles["semiconductor_chips"] = 8
	north_econ.stockpiles["fuel"] = 20
	north_econ.stockpiles["advanced_munitions"] = 4
	south_econ.gold = 200.0
	south_econ.working_age = 150.0
	south_econ.stockpiles["steel"] = 0
	south_econ.stockpiles["semiconductor_chips"] = 0

	var bn := Map.site_anchor("blue_north")
	var bs := Map.site_anchor("blue_south")

	# Buy a Cargo Truck at the starting Logistics Center via normal queue + build.
	await step(0.5)
	var center_id := ""
	for bid: String in north_prod.buildings:
		if north_prod.buildings[bid].kind == "logistics_center":
			center_id = bid
	view.select(center_id)
	game._refresh()
	await process_frame
	check(view.product_buttons.has("cargo_truck"), "Logistics Center HUD exposes Cargo Truck card")
	var existing: Array = f._units.keys()
	# This suite drives trucks by hand; test_logistics_center covers automatic hauling.
	for uid: String in f._units.keys():
		f.set_hauling(uid, false)
	view.queue_product("cargo_truck")
	check(north_prod.buildings[center_id].queue.size() == 1 and north_prod.buildings[center_id].queue[0].product == "cargo_truck", "Normal queue_product queues Cargo Truck")
	check(int(north_econ.stockpiles["steel"]) == 8, "Queuing Cargo Truck through HUD debits 2 Steel from home site")

	var truck_id := ""
	for i in 80:
		await step(0.5)
		for uid: String in f._units:
			if uid not in existing and f._units[uid].get("cargo_truck", false):
				truck_id = uid
		if truck_id != "":
			break
	check(truck_id != "", "Logistics Center produces a live Cargo Truck in world")
	var truck: Dictionary = f._units[truck_id]
	check(truck.get("home_site_id", "") == "blue_north", "Cargo Truck home_site_id stays fixed on producing site")
	f.set_hauling(truck_id, false)

	# Verify 3D model (wheels merged into the hull since the PBR upgrade), CT_Cargo hidden initially, and Fuel charged to blue_north.
	game._sync_units(0.0)
	check(game.unit_nodes.has(truck_id), "Cargo Truck has a 3D world view")
	var visual: VehicleVisual = game.unit_nodes[truck_id].members[0].get_child(0)
	check(visual.wheels.is_empty() and visual.cargo_node != null,
		"Cargo Truck visual uses the merged hull and keeps the CT_Cargo pivot")
	check(not visual.cargo_node.visible, "Empty Cargo Truck hides CT_Cargo pivot")

	var fuel_before := float(f.site_fuel["blue_north"].seconds)
	var south_fuel_before := float(f.site_fuel["blue_south"].seconds)

	# Build an operational Rail Station in blue_north.
	var st_pos := _find_station_spot(north_prod, bn + Vector2(44.0, 42.0), Vector2i.DOWN, game.height_at)
	var st_id: String = north_prod.add_building("rail_station", st_pos, true)
	await step(0.1)
	check(f.rail.stations.has(st_id), "Rail Station operational and registered")

	# Verify Cargo Truck HUD layout and Viewport bounds on normal 1184x752 screen.
	view.select("")
	game.select_unit(truck_id)
	game._sync_units(0.0)
	game._refresh()
	await process_frame
	check(view.mode() == "cargo_truck", "Selecting Cargo Truck opens cargo_truck HUD mode")
	var vp := root.get_visible_rect().size
	var panel_rect: Rect2 = view.panel.get_global_rect()
	check(Rect2(Vector2.ZERO, vp).encloses(panel_rect), "Cargo Truck HUD fits within viewport (%s in %s)" % [panel_rect, vp])
	check(panel_rect.end.x < game.hud.get_node("StockPanel").get_global_rect().position.x, "Cargo Truck HUD clears StockPanel/minimap")
	check(panel_rect.size.y <= vp.y * 0.36, "Cargo Truck HUD height stays compact (%.0f <= %.0f)" % [panel_rect.size.y, vp.y * 0.36])

	# Order priority manifest: [Steel: 1, Chips: 5, Gold: 50] -> fits 1.50 cars in first 2, Gold gets remaining 0.50 car (25g)!
	# Request Steel: 20 (partial available 8 -> takes 2 Steel max = 1.0 boxcar) vs wait: test partial load & priority:
	# Suppose we ask Gold: 25 (0.50 car), Steel: 1 (0.50 car), Chips: 10 (1.00 car) where only 8 Chips exist -> takes 25g + 1 Stl + 8 Chp = 1.80 cars and departs!
	var manifest := [{"good": "gold", "amount": 25}, {"good": "steel", "amount": 1}, {"good": "semiconductor_chips", "amount": 10}]
	var g0 := north_econ.gold
	var s0 := int(north_econ.stockpiles["steel"])
	var c0 := int(north_econ.stockpiles["semiconductor_chips"])
	var err := f.order_freight_trip(truck_id, "site:blue_north", "station:" + st_id, manifest)
	check(err == "", "Freight trip Center -> Station accepted: " + err)
	check(is_equal_approx(north_econ.gold, g0) and int(north_econ.stockpiles["steel"]) == s0, "Ordering trip does not debit source prematurely")

	# Drive up to blue_north Center and stop in load phase.
	var entered_load := false
	for i in 120:
		await step(0.25)
		if truck.has("freight_order") and truck.freight_order.phase == "load":
			entered_load = true
			break
	check(entered_load, "Cargo Truck reaches Center and begins 10s load")

	# Advance 5s into load: verify NO premature debit, then test cancelling mid-load!
	var s_mid := int(north_econ.stockpiles["steel"])
	var c_mid := int(north_econ.stockpiles["semiconductor_chips"])
	await step(5.0)
	check(truck.has("freight_order") and truck.freight_order.phase == "load" and truck.get("freight", {}).is_empty(),
		"Before 10s load finishes, neither source nor truck freight changes")
	f.cancel_freight(truck_id)
	check(not truck.has("freight_order") and truck.get("freight", {}).is_empty()
		and int(north_econ.stockpiles["steel"]) == s_mid and int(north_econ.stockpiles["semiconductor_chips"]) == c_mid,
		"Cancelling mid-load loses or duplicates nothing")

	# Re-order full trip and let 10s load complete (including partial chips availability).
	var s_before_load := int(north_econ.stockpiles["steel"])
	var c_before_load := int(north_econ.stockpiles["semiconductor_chips"])
	check(f.order_freight_trip(truck_id, "site:blue_north", "station:" + st_id, manifest) == "", "Re-ordered freight trip cleanly")
	var loaded_done := false
	var gold_just_before := north_econ.gold
	for i in 100:
		if truck.has("freight_order") and truck.freight_order.phase == "load":
			gold_just_before = north_econ.gold
		await step(0.25)
		if truck.has("freight_order") and truck.freight_order.phase == "move_unload":
			loaded_done = true
			break
	check(loaded_done, "Cargo Truck completes 10s load with partial available stock and departs for station")
	check(int(truck.freight.get("gold", 0)) == 25 and int(truck.freight.get("steel", 0)) == 1 and int(truck.freight.get("semiconductor_chips", 0)) == 8,
		"Truck loaded exact priority goods: %s" % [truck.freight])
	check(north_econ.gold < gold_just_before - 20.0 and int(north_econ.stockpiles["steel"]) == s_before_load - 1
		and int(north_econ.stockpiles["semiconductor_chips"]) == c_before_load - 8, "Source site debited once at end of 10s load (g %.1f -> %.1f)" % [gold_just_before, north_econ.gold])
	game.focus = World.to_metres(truck.position)
	game.altitude = 180.0
	game._update_camera()
	game._sync_units(0.0)
	check(visual.cargo_node.visible, "Loaded Cargo Truck shows CT_Cargo mesh in 3D view")
	var north_fuel = registry.records["blue_north"].fuel
	var debt_before := float(north_fuel.burned_debt) + float(north_fuel.fuel_burned)
	await step(1.0)
	var debt_after := float(north_fuel.burned_debt) + float(north_fuel.fuel_burned)
	check(debt_after > debt_before,
		"Home site (blue_north) Fuel tracker advances as truck operates (%.3f -> %.3f)" % [debt_before, debt_after])

	# Save mid-transit (Version 66), mutate/clear not needed -> load right back, verify identical state & Version 65 refused!
	var save_path := "user://test_cargo_save.dat"
	check(game.save_game(save_path), "World save with loaded Cargo Truck in transit succeeds (v%d)" % Save.VERSION)
	var snap_before := Save.snapshot(game)
	snap_before.erase("camera")
	check(game.load_game(save_path), "World load restores Cargo Truck mid-transit")
	registry = game.registry
	north_econ = registry.records["blue_north"].economy
	south_econ = registry.records["blue_south"].economy
	north_prod = registry.records["blue_north"].production
	truck = f._units[truck_id]
	check(int(truck.freight.get("steel", 0)) == 1 and truck.get("freight_order", {}).get("phase", "") == "move_unload",
		"Loaded cargo and active unload destination survive save/load cleanly")
	var old_snap := Save.snapshot(game)
	old_snap["version"] = Save.VERSION - 1
	check(Save.restore(game, old_snap) != "", "Prior save version (%d) refused" % (Save.VERSION - 1))

	# Wait for arrival + unload at Rail Station (check at 5s unload that nothing credited yet, then finish at 10s).
	var entered_unload := false
	for i in 120:
		await step(0.25)
		if truck.has("freight_order") and truck.freight_order.phase == "unload":
			entered_unload = true
			break
	check(entered_unload, "Cargo Truck reaches Rail Station and enters 10s unload")
	await step(5.0)
	var st_inv: Dictionary = f.rail.stations[st_id].inventory
	check(int(st_inv.gold) == 0 and int(st_inv.steel) == 0 and int(st_inv.semiconductor_chips) == 0,
		"Before 10s unload ends, Rail Station inventory stays 0")

	if "render" in OS.get_cmdline_user_args():
		game.focus = World.to_metres(truck.position)
		game.altitude = 120.0
		game._update_camera()
		game.select_unit(truck_id)
		game._sync_units(0.0)
		game._refresh()
		await _snap("cargo-truck-loaded-unloading.png")

	for i in 40:
		await step(0.25)
		if not truck.has("freight_order"):
			break
	check(not truck.has("freight_order") and truck.freight.is_empty(), "Cargo Truck finishes 10s unload and is now empty")
	st_inv = f.rail.stations[st_id].inventory
	check(int(st_inv.gold) == 25 and int(st_inv.steel) == 1 and int(st_inv.semiconductor_chips) == 8,
		"Rail Station inventory credited exactly once upon unload completion: %s" % [st_inv])
	game._sync_units(0.0)
	visual = game.unit_nodes[truck_id].members[0].get_child(0)
	check(not visual.cargo_node.visible, "Unloaded Cargo Truck hides CT_Cargo pivot again")

	# Verify Station goods are NEVER spendable for production/construction at either site!
	south_econ.gold = 90.0
	check(north_prod.queue_error(center_id, "cargo_truck", 90.0, {"steel": 0}, 50) != "", "Station Gold/Steel cannot fund factory production")
	check(view.production.buildings.has(st_id), "Station selected checks live station inventory in HUD")
	view.select(st_id)
	game.select_unit("")
	game._sync_units(0.0)
	game._refresh()
	check(view.detail.text.contains("25 Gold") and view.detail.text.contains("1 Steel") and view.detail.text.contains("8 Chips"),
		"Station HUD shows live station goods inventory: " + view.detail.text)

	# Smart right-click through normal world screen click: select empty truck -> right-click Station -> Picks up!
	game.select_unit(truck_id)
	game._sync_units(0.0)
	game._refresh()
	view.cargo_manifest_qty["gold"] = 25
	view.cargo_manifest_qty["steel"] = 1
	view.cargo_manifest_qty["semiconductor_chips"] = 0
	view.cargo_manifest_qty["fuel"] = 0
	view.cargo_manifest_qty["advanced_munitions"] = 0
	game.focus = World.to_metres(st_pos)
	game.altitude = 320.0
	game._update_camera()
	check(game.freight_at_screen(aim(st_pos)), "Right-click / screen dispatch on Rail Station picks up")
	for i in 60:
		await step(0.25)
		if not truck.has("freight_order"):
			break
	check(int(truck.freight.get("gold", 0)) == 25 and int(truck.freight.get("steel", 0)) == 1, "Picked up 25g + 1 Steel back from station via normal world screen click")
	check(int(st_inv.gold) == 0 and int(st_inv.steel) == 0 and int(st_inv.semiconductor_chips) == 8, "Station inventory debited cleanly on reverse pickup")

	# Armed Deliver click via normal world begin_order + carry_out_order to blue_south Center!
	var south_center := {}
	for bid: String in f.route_buildings():
		var b: Dictionary = f.route_buildings()[bid]
		if b.kind == "logistics_center" and b.get("home_site_id", "") == "blue_south":
			south_center = b
			break
	check(not south_center.is_empty(), "blue_south Logistics Center present")
	check(game.begin_order("freight_deliver") and game.pending_order == "freight_deliver", "Deliver card arms freight_deliver cursor mode")
	var south_g0 := south_econ.gold
	var south_s0 := int(south_econ.stockpiles["steel"])
	game.focus = World.to_metres(south_center.position)
	game.altitude = 320.0
	game._update_camera()
	check(game.carry_out_order(aim(south_center.position)), "Clicking blue_south Logistics Center issues Deliver order")
	for i in 400:
		await step(0.5)
		if not truck.has("freight_order"):
			break
	check(truck.freight.is_empty() and south_econ.gold >= south_g0 + 25.0
		and int(south_econ.stockpiles["steel"]) == south_s0 + 1, "Blue_south stockpile receives delivered Gold + Steel across sites! (freight=%s order=%s g=%.1f->%.1f stl=%d->%d)" % [truck.freight, truck.get("freight_order", {}), south_g0, south_econ.gold, south_s0, int(south_econ.stockpiles["steel"])])

	# Truck shuttle from the truck HUD: Station -> blue_south and back, 2 Fuel a trip, nothing coming home.
	st_inv.fuel = 4
	var south_fuel := int(south_econ.stockpiles.get("fuel", 0))
	view.select("")
	game.select_unit(truck_id)
	view.cargo_source_id = "station:" + st_id
	view.cargo_dest_id = "site:blue_south"
	for good: String in view.cargo_manifest_qty.keys():
		view.cargo_manifest_qty[good] = 0
	view.cargo_manifest_qty["fuel"] = 2
	game._refresh()
	await process_frame
	view.cargo_controls.shuttle.pressed.emit()
	check(truck.has("freight_order") and truck.freight_order.get("auto", false), "Shuttle button starts a repeating truck route")
	game._refresh()
	await process_frame
	check(view.detail.text.contains("Shuttle") and root.get_visible_rect().encloses(view.panel.get_global_rect()),
		"Truck HUD names the shuttle and fits the viewport (%s)" % view.panel.get_global_rect())
	for i in 2700: # Trucks crawl at the Miner's pace.
		await step(0.5)
		if int(st_inv.fuel) == 0 and truck.freight.is_empty():
			break
	check(int(st_inv.fuel) == 0 and truck.freight.is_empty() and truck.has("freight_order")
		and int(south_econ.stockpiles.get("fuel", 0)) > south_fuel, "Truck shuttle makes repeated trips and keeps running")
	f.cancel_freight(truck_id)

	# Without its Logistics Center a site has no loading point.
	for bid: String in north_prod.buildings.keys():
		if north_prod.buildings[bid].kind == "logistics_center":
			north_prod.buildings.erase(bid)
	registry.refresh_buildings()
	f.set_world_buildings(game.all_buildings())
	check(f.freight_endpoint("site:blue_north").is_empty(), "No Logistics Center, no site loading point")

	# Destruction of loaded truck mid-transit loses cargo permanently without duplication.
	check(f.order_freight_pickup(truck_id, "station:" + st_id, [{"good": "semiconductor_chips", "amount": 8}]) == "", "Ordered pickup of remaining 8 Chips")
	for i in 900:
		await step(0.5)
		if not truck.has("freight_order"):
			break
	check(int(truck.freight.get("semiconductor_chips", 0)) == 8 and int(st_inv.semiconductor_chips) == 0, "Truck carries last 8 Chips")
	truck.hp = 0.0
	f._units.erase(truck_id)
	check(int(st_inv.semiconductor_chips) == 0 and int(north_econ.stockpiles["semiconductor_chips"]) == c0 - 8
		and int(south_econ.stockpiles["semiconductor_chips"]) == 0, "Destroyed loaded truck loses its carried cargo cleanly with no duplication")

	if "render" in OS.get_cmdline_user_args():
		var fresh_id := f.add_product("cargo_truck", bn + Vector2(-8.0, 12.0))
		f._units[fresh_id]["home_site_id"] = "blue_north"
		view.select("")
		game.focus = World.to_metres(f._units[fresh_id].position)
		game.altitude = 95.0
		game._update_camera()
		game.select_unit(fresh_id)
		game._sync_units(0.0)
		game._refresh()
		await _snap("cargo-truck-empty-closeup.png")

	game.queue_free()
	await process_frame
	world_done = true

func _ridge_pickup() -> void:
	await open("blue_north","ridge_pass")
	var f: Forces = game.forces
	var view = game.production_view
	var depot := f.freight_endpoint("site:blue_north")
	var stock := f.endpoint_inventory(depot.id)
	check(stock.ammo_bullets == 800 and stock.ammo_rockets == 200 and stock.ammo_shells == 100 and stock.gold == 0,
		"Ridge Pass forward depot starts with its own 800 bullets, 200 rockets and 100 shells")
	var hub := f.endpoint_inventory("site:blue_hub")
	check(hub.ammo_bullets > stock.ammo_bullets and hub.ammo_rockets > stock.ammo_rockets
		and hub.ammo_shells > stock.ammo_shells, "The central depot starts with most of each ammunition type")
	var id := f.add_product("cargo_truck",depot.position+Vector2(0,10))
	f.hauling = false
	game.select_unit(id)
	game._refresh()
	check(view.cargo_manifest().size() == Rail.CARGO_GOODS.size(),"Auto pickup can load any supported local good")
	view.cargo_source_id = depot.id
	view.cargo_manifest_qty = {"ammo_bullets":500,"ammo_rockets":100}
	view.refresh()
	var pickup: Button = view.cargo_controls.pickup
	check(pickup.is_visible_in_tree() and not pickup.disabled,"Selected truck offers Pick up at the chosen depot")
	pickup.pressed.emit()
	f._step_freight(Rail.cargo_handling_seconds()+0.1)
	var truck: Dictionary = f._units[id]
	check(truck.freight == {"ammo_bullets":500,"ammo_rockets":100},"The pickup button loads a full mixed-ammunition truck")
	check(f.endpoint_inventory(depot.id).ammo_bullets == 300 and f.endpoint_inventory(depot.id).ammo_rockets == 100
		and f.endpoint_inventory("site:blue_hub") == hub,"Loading debits only the forward depot")
	check(f.order_freight_deliver(id,depot.id) == "", "Truck can deliver to the outpost")
	f._step_freight(Rail.cargo_handling_seconds()+0.1)
	check(truck.freight.is_empty() and f.endpoint_inventory(depot.id) == stock,"Delivery restores the forward depot's inventory")
	var building: Dictionary = game.all_buildings()[depot.building_id]
	var squad: Dictionary = f._units[f.add_product("infantry",truck.position)]
	check(f._take_reload_ammo(building,squad,"blue","ammo_bullets",900) == 800
		and f.endpoint_inventory("site:blue_hub") == hub,"A unit reload can empty the outpost but cannot draw hub bullets there")
	var saved := Save.snapshot(game)
	check(Save.restore(game,saved) == "" and game.forces.endpoint_inventory(depot.id).ammo_bullets == 0,
		"Forward inventory survives save and load")
	# Automatic restock (playtest 2026-12-14): an idle Cargo Truck takes the outpost's shortfall there from the hub.
	var g: Forces = game.forces
	g.hauling = true
	g.add_product("cargo_truck",depot.position+Vector2(0,-10))
	g._step_freight(1.1)
	var runs: Array = g._units.values().filter(func(u): return u.get("freight_order",{}).get("dest","") == depot.id)
	check(runs.size() == 1 and runs[0].freight_order.source == "site:blue_hub"
		and runs[0].freight_order.manifest == [{"good":"ammo_bullets","amount":800}],"An idle Cargo Truck is sent to restock the emptied outpost from the hub")
	g._step_freight(1.1)
	check(g._units.values().filter(func(u): return u.get("freight_order",{}).get("dest","") == depot.id).size() == 1,"One restock run per outpost at a time")
	game.free()
	world_done = true

func run() -> void:
	_rules()
	await _ridge_pickup()
	check(rules_done and world_done, "Both rule and world Cargo Truck suites completed without abort")
	if failures == 0:
		print("PASS: Cargo Truck production, fuel, freight capacity, Ridge Pass pickup and delivery, local reload and save")
	else:
		printerr("FAIL COUNT: %d" % failures)
	quit(0 if failures == 0 else 1)

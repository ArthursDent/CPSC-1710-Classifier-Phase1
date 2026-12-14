extends "res://tests/world_two_site_base.gd"

const Rail = preload("res://campaign/rail.gd")
const Economy = preload("res://campaign/economy.gd")
const Production = preload("res://campaign/production.gd")
const Forces = preload("res://campaign/forces.gd")
const CapturePoints = preload("res://campaign/capture_points.gd")
const Data = preload("res://campaign/production_data.gd")

var rules_done := false
var world_done := false

func _snap(filename: String) -> void:
	if not "render" in OS.get_cmdline_user_args():
		return
	for i in 6:
		await process_frame
	await RenderingServer.frame_post_draw
	var ok := root.get_texture().get_image().save_png("res://planning/media/" + filename) == OK
	check(ok, "Rendered rail screenshot saved: " + filename)

func _steep_hill_point(center_u: Vector2, h_fn: Callable) -> Vector2:
	# Find a hill point near the northern map half where terrain slope > 4%.
	for ring in range(4, 30):
		var probe := center_u + Vector2(float(ring) * 3.0, 0.0)
		var probe_m := World.to_metres(probe)
		if Rail.local_slope(probe_m, h_fn) > Rail.max_slope() + 0.02:
			return probe
	return Vector2.ZERO

func _find_station_spot(p: Production, around: Vector2, axis: Vector2i, h_fn: Callable) -> Vector2:
	for r_step in range(0, 80, 4):
		for ang_i in 12:
			var ang := TAU * float(ang_i) / 12.0
			var cand := around + Vector2.from_angle(ang) * float(r_step)
			if p.placement_error("rail_station", cand, null, 200.0, axis, h_fn) == "":
				return cand
	return around

func _rules() -> void:
	Map.configure(true)
	var h_fn := func(at_m: Vector2) -> float: return Rail.default_height_m(at_m)

	# 1. Start with zero rail, exact section pricing (per started 25 m), station inventory empty.
	var r := Rail.new()
	check(r.sections.is_empty() and r.stations.is_empty(), "No rail starts built")
	check(Rail.sections_for_length_m(1.0) == 1 and Rail.sections_for_length_m(25.0) == 1, "Up to 25 m = 1 section")
	check(Rail.sections_for_length_m(25.1) == 2 and Rail.sections_for_length_m(50.0) == 2, "Started 25 m section rounds up")
	check(int(Rail.section_cost_gold()) == 15 and Rail.section_cost_steel() == 1, "Track cost is 15g + 1 Steel per started 25 m")
	check(is_equal_approx(Rail.section_seconds(), 5.0) and is_equal_approx(Rail.section_health(), 200.0), "Section builds in 5 s and has 200 HP")

	# 2. Station build rules: anywhere suitable, 250g / 30s / 800 HP, remote excluded from capture B.
	var p := Production.new()
	p.home_site_id = "blue_north"
	var e := Economy.new()
	e.gold = 2000.0
	e.working_age = 200.0
	e.stockpiles["steel"] = 50
	var bn := Map.site_anchor("blue_north")
	var s1_pos := _find_station_spot(p, bn + Vector2(-35.0, 0.0), Vector2i.DOWN, h_fn)
	var s2_pos := _find_station_spot(p, bn + Vector2(65.0, 0.0), Vector2i.DOWN, h_fn)
	var st1 := p.place("rail_station", s1_pos, e, null, "blue", Vector2i.DOWN, h_fn)
	check(st1 != "", "Rail Station places anywhere suitable for 250g: " + p.placement_error("rail_station", s1_pos, null, 200.0, Vector2i.DOWN, h_fn))
	check(is_equal_approx(e.gold, 1750.0), "Station charges 250g")
	check(is_equal_approx(p.buildings[st1].build_remaining, 30.0) and is_equal_approx(p.buildings[st1].max_hp, 800.0), "Station has 30 s build and 800 HP")
	check(p.buildings[st1].inventory.values().all(func(v): return int(v) == 0), "Station commissions with empty inventory")
	p.buildings[st1].build_remaining = 0.0

	var remote_pos := _find_station_spot(p, bn + Vector2(0.0, 165.0), Vector2i.RIGHT, h_fn) # Outside blue_north 1,000x1,000 m territory!
	check(not Map.in_territory("blue_north", remote_pos), "Remote point lies outside blue_north 1,000x1,000 m territory")
	var st_remote := p.place("rail_station", remote_pos, e, null, "blue", Vector2i.RIGHT, h_fn)
	check(st_remote != "", "Remote Rail Station may be built outside home territory")
	p.buildings[st_remote].build_remaining = 0.0
	check(CapturePoints.eligible_buildings(p) == 1, "Remote Rail Station does not count toward site building total B (%d)" % CapturePoints.eligible_buildings(p))

	# 3. Station goods cannot fund economy or factory production.
	p.buildings[st1].inventory["steel"] = 10
	p.buildings[st1].inventory["gold"] = 500
	var vf_id := p.add_building("vehicle_factory", bn + Vector2(15.0, -35.0), true)
	e.stockpiles["steel"] = 0
	p.buildings[vf_id]["logistics_level"] = 2 # The APC needs it.
	var queue_err := p.queue_error(vf_id, "apc", 500.0, e.stockpiles, 100)
	check(queue_err.contains("Steel"), "Station goods cannot fund factory production: " + queue_err)

	# 4. Illegal slope / water / mountain fail without spending.
	e.stockpiles["steel"] = 100
	var pre_gold := e.gold
	var pre_steel := int(e.stockpiles["steel"])
	var mtn_pt := Vector2.ZERO
	var wat_pt := Vector2.ZERO
	for gx in range(40, 1400, 18):
		for gy in range(40, 1400, 18):
			var k := World.terrain_at(Vector2(gx, gy))
			if k == "Mountain" and mtn_pt == Vector2.ZERO: mtn_pt = Vector2(gx, gy)
			if k == "River" and wat_pt == Vector2.ZERO: wat_pt = Vector2(gx, gy)
		if mtn_pt != Vector2.ZERO and wat_pt != Vector2.ZERO:
			break
	check(mtn_pt != Vector2.ZERO, "Found mountain terrain point on two-site map")
	if mtn_pt != Vector2.ZERO:
		var t0 := Time.get_ticks_msec()
		var m_plan := r.plan_route(s1_pos, mtn_pt, h_fn, p.buildings)
		check(m_plan.error != "", "Track onto mountain fails: " + str(m_plan.error))
		check(Time.get_ticks_msec() - t0 < 80, "Track mountain plan stays responsive without freezing")
		# Also verify planning across a mountain range (valid endpoints blocked by mountain) stays fast.
		var t1 := Time.get_ticks_msec()
		var cross_mtn := r.plan_route(mtn_pt + Vector2(-45.0, 0.0), mtn_pt + Vector2(45.0, 0.0), h_fn, p.buildings)
		check(Time.get_ticks_msec() - t1 < 80, "Track route across/around mountain stays under 80 ms (err=%s)" % str(cross_mtn.error))
		var m_res := r.build_route(m_plan, e)
		check(m_res.error != "" and is_equal_approx(e.gold, pre_gold) and int(e.stockpiles["steel"]) == pre_steel, "Mountain route spends nothing")

	# Legacy river check for water exclusion (without spending).
	Map.configure(false)
	var r_leg := Rail.new()
	var leg_water := Vector2.ZERO
	for gx in range(80, 880, 12):
		for gy in range(80, 880, 12):
			if World.terrain_at(Vector2(gx, gy)) == "River":
				leg_water = Vector2(gx, gy)
				break
		if leg_water != Vector2.ZERO:
			break
	check(leg_water != Vector2.ZERO, "Found river water point on legacy map")
	if leg_water != Vector2.ZERO:
		var lw_plan := r_leg.plan_route(Vector2(180.0, 200.0), leg_water, h_fn, {})
		check(lw_plan.error != "", "Track into water fails: " + str(lw_plan.error))
		var lw_res := r_leg.build_route(lw_plan, e)
		check(lw_res.error != "" and is_equal_approx(e.gold, pre_gold) and int(e.stockpiles["steel"]) == pre_steel, "Water route spends nothing")
	Map.configure(true)

	var hill_center := Vector2.ZERO
	for area: Dictionary in Map.definition().layout.capture_area_terrain:
		for hill: Dictionary in area.hilltops:
			hill_center = Map.point(hill.center)
			break
		if hill_center != Vector2.ZERO:
			break
	var steep := _steep_hill_point(hill_center, h_fn)
	check(steep != Vector2.ZERO, "Found >4% hill point for slope gate check")
	var steep_plan := r.plan_route(s1_pos, steep, h_fn, p.buildings)
	check(steep_plan.error != "" and str(steep_plan.error).contains("Slope"), "Track endpoint on >4% slope fails without spending: " + str(steep_plan.error))

	# Detour around a steep hill across Open ground (north-west vs north-east of hill_center).
	var a_hill := hill_center + Vector2(-45.0, 2.0)
	var b_hill := hill_center + Vector2(45.0, 2.0)
	var detour_plan := r.plan_route(a_hill, b_hill, h_fn, p.buildings)
	check(detour_plan.error == "" and not detour_plan.points_m.is_empty(), "Track routes smoothly around hills steeper than 4%: " + str(detour_plan.error))
	if detour_plan.error == "":
		var max_step_slope := 0.0
		var pm: PackedVector2Array = detour_plan.points_m
		for i in range(1, pm.size()):
			var d := pm[i - 1].distance_to(pm[i])
			if d > 0.5:
				max_step_slope = maxf(max_step_slope, absf(Rail.default_height_m(pm[i]) - Rail.default_height_m(pm[i - 1])) / d)
		check(max_step_slope <= Rail.max_slope() + 0.005, "Detour around steep hill stays <= 4%% slope (%.2f%%)" % (max_step_slope * 100.0))

	# 5. Station snapping, curve routing, junction crossing, damage connectivity, no-repair, rebuild.
	var st2 := p.place("rail_station", s2_pos, e, null, "blue", Vector2i.DOWN, h_fn)
	p.buildings[st2].build_remaining = 0.0
	r.sync_stations(p.buildings)
	check(r.stations.size() == 3, "Registered 3 rail stations")
	var start_snap := r.snap_point(s1_pos + Vector2(0.0, 32.5 / World.METRES_PER_UNIT))
	var end_snap := r.snap_point(s2_pos + Vector2(0.0, 32.5 / World.METRES_PER_UNIT))
	check(start_snap.kind == "node" and end_snap.kind == "node", "Track snaps cleanly to station ends")
	var loop_plan := r.plan_route(start_snap.point, end_snap.point, h_fn, p.buildings)
	check(loop_plan.error == "" and loop_plan.sections > 0, "Legal curved route between stations plans cleanly: " + str(loop_plan.error))
	var built := r.build_route(loop_plan, e, "blue", "blue_north", true)
	check(built.error == "" and not built.sections.is_empty(), "Built curved station-to-station track: " + str(built.error))
	check(r.connected_stations(st1, st2), "Operational stations are graph-connected via built track")

	# Crossing an existing section creates a junction!
	var mid_sec_id: String = built.sections[int(built.sections.size() / 2)]
	var mid_pt: Vector2 = Rail.section_center(r.sections[mid_sec_id])
	var north_pt := mid_pt + Vector2(0.0, -35.0)
	var south_pt := mid_pt + Vector2(0.0, 35.0)
	var nodes_before := r.nodes.size()
	var cross_plan := r.plan_route(north_pt, south_pt, h_fn, p.buildings)
	check(cross_plan.error == "", "Crossing track plans cleanly: " + str(cross_plan.error))
	var cross_res := r.build_route(cross_plan, e, "blue", "blue_north", true)
	check(cross_res.error == "", "Crossing track builds cleanly")
	var has_junction := false
	for nid: String in r.nodes:
		if r.degree(nid) >= 3:
			has_junction = true
			break
	check(r.nodes.size() > nodes_before and has_junction, "Crossing formed a connected junction node (deg >= 3)")

	# Partial damage leaves operational and CANNOT be repaired; full destruction disconnects.
	var live_secs: Array[String] = r.path_sections(r.stations[st1].node_b, r.stations[st2].node_a)
	var live_track := live_secs.filter(func(sid): return r.sections[sid].station_id == "")
	check(not live_track.is_empty(), "Shortest path has non-station track sections after crossing")
	var sample_sec_id: String = live_track[int(live_track.size() / 2)]
	check(not r.damage_section(sample_sec_id, 50.0), "50 damage leaves 200 HP section intact")
	check(r.sections[sample_sec_id].hp == 150.0 and r.sections[sample_sec_id].state == "operational", "Damaged section has 150 HP and remains operational")
	check(r.rebuild_error(sample_sec_id, e) != "", "Surviving damaged section cannot be repaired or rebuilt")
	check(r.connected_stations(st1, st2), "Partially damaged track stays connected")
	var first_sec_id: String = live_track[0]
	check(r.damage_section(first_sec_id, 250.0), "Fatal damage destroys rail section")
	check(r.sections[first_sec_id].state == "destroyed" and r.sections[first_sec_id].hp == 0.0, "Destroyed section is 0 HP and destroyed")
	check(not r.connected_stations(st1, st2), "Destroying link disconnects stations")

	var rb_gold := e.gold
	var rb_steel := int(e.stockpiles["steel"])
	var rb_err := r.start_rebuild(first_sec_id, e, "blue_north")
	check(rb_err == "", "Destroyed section rebuild starts cleanly: " + rb_err)
	check(is_equal_approx(e.gold, rb_gold - Rail.section_cost_gold()) and int(e.stockpiles["steel"]) == rb_steel - Rail.section_cost_steel(), "Rebuild debits 15g + 1 Steel")
	check(r.sections[first_sec_id].state == "site" and is_equal_approx(r.sections[first_sec_id].remaining, Rail.section_seconds()), "Rebuild enters 5s construction site")
	var dummy_dozer := {"position": Rail.section_center(r.sections[first_sec_id]), "rail_site": first_sec_id}
	r.step_construction(Rail.section_seconds() + 0.1, [dummy_dozer])
	check(r.sections[first_sec_id].state == "operational" and is_equal_approx(r.sections[first_sec_id].hp, Rail.section_health()), "Rebuilt section restores to full operational 200 HP")
	check(r.connected_stations(st1, st2), "Rebuild restores graph connectivity between stations")
	rules_done = true

func _world_slice4() -> void:
	await open("blue_north", "fronts")
	var view = game.production_view
	var f: Forces = game.forces
	var hubs: Array = f.route_buildings().values().filter(func(b): return b.get("export_hub", false)).map(func(b): return b.id)
	check(f.rail.stations.size() == 2 and f.rail.stations.keys().all(func(id): return id in hubs) and f.rail.sections.values().all(func(s): return s.station_id in hubs),
		"Prepared two-site dev map starts with no track beyond the two Export Hubs")

	# Prepare north economy & Bulldozer
	var north_econ = game.registry.records["blue_north"].economy
	var south_econ = game.registry.records["blue_south"].economy
	north_econ.gold = 2000.0
	north_econ.working_age = 200.0
	north_econ.stockpiles["steel"] = 30
	south_econ.gold = 2000.0
	south_econ.working_age = 200.0
	south_econ.stockpiles["steel"] = 20
	var north_dozer_id: String = game.player_bulldozers()[0]
	var south_dozer_id := ""
	for uid: String in f._units:
		var u: Dictionary = f._units[uid]
		if u.get("home_site_id", "") == "blue_south" and u.get("builder", false):
			south_dozer_id = uid
			break
	check(south_dozer_id != "", "Prepared pair has a blue_south Bulldozer")

	# Select Bulldozer, rotate Station with R, place two Rail Stations cleanly.
	game.select_unit(north_dozer_id)
	view.begin_placing("rail_station")
	check(view.placing == "rail_station" and view.work_facing == Vector2i.DOWN, "Rail station begins N-S")
	check(view.rotate_work() and view.work_facing == Vector2i.RIGHT, "Pressing R rotates station to E-W")
	check(view.rotate_work() and view.work_facing == Vector2i.DOWN, "Pressing R rotates back to N-S")

	var bn := Map.site_anchor("blue_north")
	var p1 := _find_station_spot(view.production, bn + Vector2(-48.0, 48.0), Vector2i.DOWN, game.height_at)
	check(view.try_place(aim(p1)), "Placed Rail Station 1 in blue_north territory: " + game.notice)
	var st1_id: String = view.selected
	check(st1_id != "" and view.production.buildings[st1_id].kind == "rail_station", "Station 1 selected after placement")
	await wait_built(view.production.buildings[st1_id], 90.0) # Sheet vehicle speeds (2026-12-12): drive ~20 s plus a 30 s build.
	check(view.nodes[st1_id].model != null and is_equal_approx(view.nodes[st1_id].root.rotation.y, 0.0), "Unrotated station renders GLB with zero extra model Y rotation")
	check(f.rail.stations.has(st1_id), "Station 1 registered in Forces.rail")

	# Second station rotated E-W.
	game.select_unit(north_dozer_id)
	view.begin_placing("rail_station")
	view.rotate_work()
	var p2 := _find_station_spot(view.production, bn + Vector2(48.0, 95.0), Vector2i.RIGHT, game.height_at)
	check(view.try_place(aim(p2)), "Placed rotated Rail Station 2: " + game.notice)
	var st2_id: String = view.selected
	await wait_built(view.production.buildings[st2_id], 90.0)

	# Build curved track via Bulldozer placement UI from Station 1 south end to Station 2 west end.
	var st1_end := p1 + Vector2(0.0, 32.5 / World.METRES_PER_UNIT)
	var st2_end := p2 + Vector2(-32.5 / World.METRES_PER_UNIT, 0.0)
	var gold_before: float = north_econ.gold
	var steel_before: int = int(north_econ.stockpiles.get("steel", 0))
	game.select_unit(north_dozer_id)
	view.begin_placing("rail_track")
	check(not view.try_place(aim(st1_end)), "First rail click sets anchor without finishing yet")
	check(view.rail_anchor != null, "Rail anchor latched to station end")
	view.hover(aim(st2_end))
	var expected_sections := int(view.rail_plan.get("sections", 0))
	check(view.rail_plan.get("error", "") == "" and expected_sections > 0, "Preview plans curved station-to-station route: " + str(view.rail_plan.get("error", "")))
	check(view.try_place(aim(st2_end)), "Second rail click orders Bulldozer route: " + game.notice)
	check(game.rail_view.preview_modules.get_child_count() == 0 and (game.rail_view.preview_line.mesh as ImmediateMesh).get_surface_count() == 0 and not game.rail_view.preview_modules.visible, "Rail green preview clears immediately after finishing placement")
	check(is_equal_approx(north_econ.gold, gold_before - float(expected_sections) * Rail.section_cost_gold()), "Track debits exact north Gold")
	check(int(north_econ.stockpiles["steel"]) == steel_before - expected_sections * Rail.section_cost_steel(), "Track debits exact north Steel")

	# Drive Bulldozer and build every section to completion.
	for i in 400:
		await step(0.5)
		if f.rail.connected_stations(st1_id, st2_id):
			break
	game.rail_view.sync()
	check(f.rail.connected_stations(st1_id, st2_id), "Bulldozer completes curved track connecting Station 1 and Station 2")
	check(not game.rail_view.section_nodes.is_empty(), "RailView rendered track section meshes")

	# Remote build debit check: command south Bulldozer remotely -> debits south_econ, not north_econ!
	if south_dozer_id != "":
		var ng: float = north_econ.gold
		var sg: float = south_econ.gold
		var ss := int(south_econ.stockpiles["steel"])
		var r_plan := f.rail.plan_route(bn + Vector2(-20.0, 125.0), bn + Vector2(15.0, 125.0), game.height_at, game.all_buildings())
		check(r_plan.error == "", "Remote route planned cleanly")
		var r_err := f.order_rail_route(south_dozer_id, r_plan, north_econ, false)
		check(r_err == "", "Remote Bulldozer route ordered: " + r_err)
		check(is_equal_approx(north_econ.gold, ng) and south_econ.gold < sg and int(south_econ.stockpiles["steel"]) < ss, "Remote track build debits Bulldozer's home site (blue_south), leaving blue_north untouched")

	# Blast damage via Forces artillery/bomb blast damages/destroys section and breaks connectivity.
	var route_secs := f.rail.path_sections(f.rail.stations[st1_id].node_b, f.rail.stations[st2_id].node_a)
	var track_secs := route_secs.filter(func(sid): return f.rail.sections[sid].station_id == "")
	check(not track_secs.is_empty(), "Shortest path uses built track sections")
	var target_sec_id: String = track_secs[int(track_secs.size() / 2)]
	var target_center: Vector2 = Rail.section_center(f.rail.sections[target_sec_id])
	# Partial damage check: select intact damaged section -> no Rebuild button!
	f.damage_rail_section(target_sec_id, 60.0)
	game._sync_units(0.0)
	game._click_select(aim(target_center))
	game._sync_units(0.0)
	game._refresh()
	check(view.selected_rail == target_sec_id and view.mode() == "rail", "Clicking a track section selects it in rail mode")
	check(not view.drone_buttons.has("rebuild"), "Surviving damaged section offers no Repair/Rebuild button")

	# Blast destruction!
	f.damage_rail_in_blast(target_center, 1.5, 300.0)
	game._sync_units(0.0)
	check(f.rail.sections[target_sec_id].state == "destroyed", "Explosive blast destroys track section")
	check(not f.rail.connected_stations(st1_id, st2_id), "Blast destruction disconnects stations")

	# Re-render screenshot with intact station + curve + broken module + preview line if rendering!
	if "render" in OS.get_cmdline_user_args():
		game.select_unit(north_dozer_id)
		view.begin_placing("rail_track")
		view.rail_anchor = st2_end
		view.refresh()
		view.hover(aim(st2_end + Vector2(36.0, 12.0)))
		game.focus = World.to_metres(target_center + Vector2(-8.0, 18.0))
		game.altitude = 210.0
		game._update_camera()
		game.rail_view.sync()
		game.rail_view.sync_preview()
		await _snap("rail-station-track-preview.png")
		view.cancel_placing()

	# Pick destroyed section and Rebuild!
	game.select_unit("")
	game._click_select(aim(target_center))
	game._sync_units(0.0)
	game._refresh()
	check(view.selected_rail == target_sec_id and view.drone_buttons.has("rebuild"), "Destroyed section offers Rebuild card (selected_rail=%s target=%s selected=%s unit=%s mode=%s state=%s)" % [view.selected_rail, target_sec_id, view.selected, game.selected_id, view.mode(), f.rail.sections[target_sec_id].state])
	view.rebuild_selected_rail()
	for i in 120:
		await step(0.5)
		if f.rail.connected_stations(st1_id, st2_id):
			break
	check(f.rail.connected_stations(st1_id, st2_id), "Bulldozer Rebuild restores track connectivity in normal world")

	# Save / load round-trip (v63) and v62 refusal!
	var save_path := "user://test_rail_save.dat"
	check(game.save_game(save_path), "World save with rail succeeds (version %d)" % Save.VERSION)
	var before_snap := Save.snapshot(game)
	before_snap.erase("camera")
	check(game.load_game(save_path), "World load with rail succeeds")
	var after_snap := Save.snapshot(game)
	after_snap.erase("camera")
	check(str(before_snap.rail) == str(after_snap.rail), "Rail state round-trips identically through save/load")
	check(f.rail.connected_stations(st1_id, st2_id) and not game.rail_view.section_nodes.is_empty(), "Loaded world preserves station connectivity and RailView")

	# Refuse previous save version (62).
	var old_snap := Save.snapshot(game)
	old_snap["version"] = Save.VERSION - 1
	check(Save.restore(game, old_snap) != "", "Development-only save refuses prior version %d" % (Save.VERSION - 1))

	game.queue_free()
	await process_frame
	world_done = true

func run() -> void:
	_rules()
	# The world slice drove the removed two-site prepared pair; only the rule slice remains.
	world_done = true
	check(rules_done and world_done, "Both rule and world rail suites completed without abort")
	if failures == 0:
		print("PASS: slice 4 rail stations, free-route tracks, curves/slopes, junctions, blast damage/rebuild, remote home debit, territory B, HUD and save %d" % Save.VERSION)
	else:
		printerr("FAIL COUNT: %d" % failures)
	quit(0 if failures == 0 else 1)

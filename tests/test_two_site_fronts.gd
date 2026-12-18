extends SceneTree

# Project 1 fronts start (planning/three-projects.md) through the normal world entry point. Each sub-test opens a
# fresh fronts game and frees it before the next.
const Map = preload("res://shared/two_site_map.gd")
const World = preload("res://shared/world.gd")
const Field = preload("res://campaign/battlefield.gd")
const Forces = preload("res://campaign/forces.gd")
const Save = preload("res://world/world_save.gd")
const Mining = preload("res://campaign/mining.gd")
const SITES := {"blue":["blue_north","blue_south"],"red":["red_north","red_south"]}
const KINDS := ["barracks","construction_center","gold_mine","logistics_center","oil_well","rail_station","refinery","vehicle_factory"]
const FRONT_ARMY := ["engineer","engineer_technical","infantry","infantry","technical","technical"]
var failures := 0
var game

func check(ok: bool, message: String) -> void:
	if not ok:
		failures += 1
		printerr("FAIL: "+message)

func _initialize() -> void:
	call_deferred("_run")

func _run() -> void:
	if "ridge-case" in OS.get_cmdline_user_args():
		await ridge_pass_case()
		if failures == 0: print("PASS: Ridge Pass world and outpost construction")
		quit(1 if failures > 0 else 0)
		return
	await hubs_case()
	await rear_base_case()
	await outposts_case()
	await terrain_case()
	await ridge_pass_case()
	if failures == 0:
		print("PASS: Fronts and Ridge Pass terrain, rear hubs, Tab through sites, shared economy, defensive starts, local Construction Center rules and saves")
	quit(1 if failures > 0 else 0)

func open_fronts() -> void:
	game = load(ProjectSettings.get_setting("application/run/main_scene")).instantiate()
	game.map_options = {"site":"blue_north","template":"fronts"}
	root.add_child(game)
	current_scene = game
	game.set_physics_process(false)
	game.set_process(false)
	await process_frame

func close_game() -> void:
	var producers: Array = game.registry.records.values().map(func(record): return record.production) if game.registry != null else []
	game.free()
	for producer in producers:
		check(producer.neighbours.is_empty() and not producer.commander_check.is_valid(),"Normal scene teardown releases site production reference cycles")
	game = null
	current_scene = null
	await process_frame

# Separate map, normal world constructor, existing capture economy and development save path.
func ridge_pass_case() -> void:
	game = load(ProjectSettings.get_setting("application/run/main_scene")).instantiate()
	game.map_options = {"site":"blue_north","template":"ridge_pass"}
	root.add_child(game)
	current_scene = game
	game.set_physics_process(false)
	game.set_process(false)
	await process_frame
	check(Map.ridge_pass and Map.fronts,"Ridge Pass selects its independent terrain")
	var field = game.forces.field
	check(field._map_generation == Map.generation and not field._vehicle_solids.is_empty(),"Map start builds the vehicle-solid cells, not the first vehicle route")
	check(game.registry.records.keys() == ["blue_hub","blue_north","red_north"],"Ridge Pass has one forward outpost per side and one player hub")
	check(game.registry.outposts.size() == 2 and game.capture_points.points.size() == 1,"Two forward outposts and one central neutral objective")
	check(game.player_side() == "blue" and game.commander != null,"Normal Ridge Pass launch has player control and active enemy commander")
	game._sync_units(0.0)
	for site: String in ["blue_north","blue_hub"]:
		var buildings: Dictionary = game.registry.records[site].production.buildings
		check(not buildings.is_empty() and buildings.keys().all(func(id): return game.fog.circles.has(id)),"Friendly site illuminated before Tab: "+site)
	check(game.hud.get_node("NewMap").get_popup().get_item_text(1) == "Ridge Pass","New map menu exposes Ridge Pass")
	check(not game.hud.get_node("NewMap").get_global_rect().intersects(game.fog_button.get_global_rect()),"New map selector remains clear of Fog controls")
	var outpost_view = game.production_view
	var outpost_anchor := Map.site_anchor("blue_north")
	var dozer: String = game.forces.add_product("bulldozer",outpost_anchor)
	game.forces._units[dozer]["home_site_id"] = "blue_hub"
	game.economy.gold = maxf(game.economy.gold,1500.0)
	game.select_unit(dozer)
	var center_at := Vector2.INF
	for i in 24:
		var candidate := outpost_anchor+Vector2.from_angle(TAU*i/24.0)*30.0
		if outpost_view.production.placement_error("construction_center",candidate) == "" and outpost_view._works_under("construction_center",candidate) == "":
			center_at = candidate
			break
	check(center_at.is_finite(),"Outpost has valid ground for its own Construction Center")
	game._sync_units(0.0)
	check(outpost_view.build_buttons.barracks.disabled,"Outpost build deck gates Barracks before the local Construction Center")
	if center_at.is_finite():
		outpost_view.build_buttons.construction_center.pressed.emit()
		game.focus = World.to_metres(center_at)
		game._update_camera()
		check(outpost_view.try_place(game.screen_position(center_at)),"A hub Bulldozer can place a new Construction Center at the outpost (%s)" % game.notice)
		var centers: Array = outpost_view.production.buildings.values().filter(func(b): return b.kind == "construction_center")
		check(centers.size() == 1 and centers[0].build_remaining > 0.0,"The outpost gets a Construction Center site")
		if not centers.is_empty():
			outpost_view.selected = ""
			game.select_unit(dozer)
			outpost_view.refresh()
			check(outpost_view.build_buttons.barracks.disabled,"The deck still gates Barracks while the Center is under construction")
			centers[0].build_remaining = 0.0
			outpost_view.refresh()
			check(not outpost_view.build_buttons.barracks.disabled,"The deck unlocks Barracks once the local Center completes")
	for side: String in ["blue","red"]:
		var at: Vector2 = game.MapStart.outpost_zone(side+"_north")
		var trench: Array = game.forces.field.structures.keys().filter(func(c): return game.forces.field.structures[c] == "trench" and Field.key_center(c).distance_to(at) < 30.0)
		check(trench.size() == 30,"Each Ridge Pass outpost has exactly 150 m / 30 trench pieces")
		var reached: Array = [trench[0]] if not trench.is_empty() else []
		for _i in 30:
			for cell in trench:
				if not reached.has(cell) and reached.any(func(other): return absi(cell.x-other.x)+absi(cell.y-other.y) == 1): reached.append(cell)
		check(reached.size() == 30,"Ridge Pass trench face and returns form one connected U")
		var seen: Dictionary = game.commander.observation(side)
		check(seen.objectives.size() == 2 and seen.objectives[0].id == "capture:ridge_center" and seen.objectives[1].id == "enemy_hub","Commander contests central economy then attacks enemy base")
	var point: Dictionary = game.capture_points.points[0]
	var blue: String = game.forces.add_product("infantry",point.position)
	game.forces._units[blue].home_site_id = "blue_north"
	game._step_capture_points(30.0)
	check(point.owner == "blue" and point.credited_site_id == "blue_hub","Neutral capture credits Blue's economic hub")
	var view = game.production_view
	var cache_at := Vector2.INF
	for step in 16:
		var near_point: Vector2 = point.position+Vector2.from_angle(TAU*step/16.0)*65.0/World.METRES_PER_UNIT
		if view.production.placement_error("ammo_cache",near_point) == "":
			cache_at = near_point
			break
	check(cache_at.is_finite(),"Open ground beside the captured middle permits an Ammo Cache")
	if cache_at.is_finite():
		game.select_unit(blue)
		game._sync_units(0.0)
		view.refresh()
		view.drone_buttons.build_ammo_cache.pressed.emit()
		game.focus = World.to_metres(cache_at)
		game._update_camera()
		check(view.try_place(game.screen_position(cache_at)) and view.production.buildings.values().any(func(b): return b.kind == "ammo_cache"),
			"Ground squad can place an Ammo Cache through the HUD beside the captured objective")
	var gold: float = game.economy.gold
	game._step_capture_points(1.0)
	check(game.economy.gold > gold,"Holding neutral objective pays existing Gold reward")
	var red: String = game.forces.add_enemy_product("infantry",point.position)
	game.forces._enemies[red].home_site_id = "red_north"
	game._step_capture_points(30.0)
	check(point.owner == "blue" and point.contested,"Opposing infantry contests the central objective")
	game.forces._units.erase(blue)
	game._step_capture_points(30.0)
	check(point.owner == "red" and point.credited_site_id == "red_hub","Red can capture and credit its hub")
	gold = game.commander.red_economy.gold
	game._step_capture_points(1.0)
	check(game.commander.red_economy.gold > gold,"Red receives the same economic objective reward")
	var saved: Dictionary = Save.snapshot(game)
	Map.configure(true,true)
	check(Save.restore(game,saved) == "" and Map.ridge_pass,"Normal save restore reinstalls Ridge Pass terrain before records")
	check(field._map_generation == Map.generation and not field._vehicle_solids.is_empty(),"Load rebuilds the vehicle-solid cells for the reinstalled map")
	check(game.capture_points.points[0].owner == "red" and game.registry.outposts.size() == 2,"Save restores objective ownership and scenario records")
	check(game.fronts_result() == "","Capturing economic objectives does not win Ridge Pass")
	for building: Dictionary in game.registry.records.blue_hub.production.buildings.values():
		if building.kind == "construction_center": building.hp = 0.0
	check(game.fronts_result() == "defeat","Losing player Construction Center ends Ridge Pass")
	check(Save.restore(game,saved) == "","Restore resets victory fixture")
	for unit: Dictionary in game.forces._enemies.values():
		if unit.get("structure",false) and unit.kind == "construction_center": unit.hp = 0.0
	check(game.fronts_result() == "victory","Destroying enemy Construction Center wins Ridge Pass")
	ridge_pass_fold_case()
	ridge_pass_hard_launch_case()
	ridge_pass_commander_approach_case()
	await close_game()

func ridge_pass_hard_launch_case() -> void:
	var forces: Forces = game.forces
	game.capture_points.points[0].owner = ""
	forces._units.clear()
	forces._enemies.clear()
	var home: Vector2 = game.commander.staging()
	for i in 6:
		forces.add_enemy_product("infantry",home+Vector2(15.0,24.0-8.0*i))
	var brain = game.FrontsCommander.provider_for("infantry_rush","hard")
	var seen: Dictionary = game.commander.observation("red")
	seen.time = 200.0
	var context := {"events":[]}
	var actions := {"orders":[],"unavailable":[]}
	var first: Dictionary = brain.decide(seen,actions,context)
	var attacks: Array = first.orders.filter(func(o): return o.type == "attack_objective" and o.target == "capture:ridge_center")
	check(seen.holds.size() == 1 and brain.posture.secure,"Hard treats Ridge Pass's intact start as secure with one outpost")
	check(attacks.size() == 1 and brain.phase == "attacking","Hard can launch an ordinary wave toward Ridge Pass center")
	if attacks.size() != 1: return
	var accepted: Dictionary = game.commander.orders.execute(attacks[0],seen,forces,seen.time)
	check(accepted.status == "accepted","Ridge Pass order book accepts Hard's opening attack (%s)" % accepted.reason)
	var wave: Array = brain.wave.duplicate()
	seen = game.commander.observation("red")
	seen.time = 203.0
	brain.decide(seen,actions,context)
	check(brain.phase == "attacking" and brain.wave == wave and brain.counters.home_recalls == 0,
		"Hard keeps its distant Ridge Pass attack after the next decision")

func ridge_pass_commander_approach_case() -> void:
	var forces: Forces = game.forces
	game.capture_points.points[0].owner = ""
	forces._units.clear()
	forces._enemies.clear()
	var ids := []
	for y: float in [1735,1765]:
		var id := forces.add_enemy_product("infantry",Map.point([1880,y]))
		ids.append(id)
		forces._enemies[id].sight = 95.0
	var lone_screen := forces.add_product("infantry",Map.point([1670,1750]))
	forces._update_observations()
	game.commander.knowledge.update(forces,game.commander.time())
	var weak: Dictionary = game.commander.observation("red")
	check(lone_screen in weak.contacts,"The lone squad is visible when Hard chooses a route")
	var direct := ridge_pass_attack(weak,ids)
	check(direct.size() == 1 and direct[0].get("route") == "centre","A lone screening squad does not justify a covered detour")
	for y: float in [1730,1770]:
		forces.add_product("infantry",Map.point([1670,y]))
	forces._update_observations()
	game.commander.knowledge.update(forces,game.commander.time())
	var seen: Dictionary = game.commander.observation("red")
	var brain = game.FrontsCommander.provider_for("balanced","hard")
	var units := {}
	for unit: Dictionary in seen.own.units: units[unit.id] = unit
	check(seen.contacts.size() >= 3,"The commander sees the defended central lane through normal observation")
	var clear := seen.duplicate(true)
	clear.contacts.clear()
	check(brain._ridge_approach(ids,units,clear) == "centre","Unknown or remembered enemies do not justify a detour")
	var mixed := units.duplicate(true)
	mixed[ids[0]].kind = "technical"
	check(brain._ridge_approach(ids,mixed,seen) == "centre","A mixed wave stays together on the direct approach")
	var attacks := ridge_pass_attack(seen,ids)
	check(attacks.size() == 1 and attacks[0].get("route") == "ridge_cover","A defended direct lane justifies the covered infantry approach")
	if attacks.is_empty(): return
	var order: Dictionary = attacks[0]
	var accepted: Dictionary = game.commander.orders.execute(order,seen,forces,game.commander.time())
	check(accepted.status == "accepted","The normal commander order book accepts the route (%s)" % accepted.reason)
	if accepted.status != "accepted": return
	for id: String in ids:
		var unit: Dictionary = forces._enemies[id]
		check(unit.attack_move and unit.route.size() > 1 and unit.route[0].y < Map.point([1415,1600]).y
			and unit.destination == Map.point([1415,1750]),"The accepted order walks north before attacking the real objective")
	var before: float = forces._enemies[ids[0]].position.y
	for i in 20: forces.step(0.05)
	check(forces._enemies[ids[0]].position.y < before,"The first infantry formation moves toward the fold")

func ridge_pass_attack(seen: Dictionary, ids: Array) -> Array:
	# Retarget a wave whose previous objective is gone, through the normal provider.
	var brain = game.FrontsCommander.provider_for("balanced","hard")
	brain.phase = "attacking"
	brain.wave.assign(ids)
	brain._wave_target = "outpost:former"
	brain._wave_strength = 600.0
	var decision: Dictionary = brain.decide(seen,{"orders":[],"unavailable":[]},{"events":[]})
	return decision.orders.filter(func(o): return o.type == "attack_objective" and o.target == "capture:ridge_center")

func ridge_pass_fold_case() -> void:
	var forces: Forces = game.forces
	forces._units.clear()
	forces._enemies.clear()
	forces._neutrals.clear()
	var sheltered := Vector2(975,690)
	var opponent := Vector2(1005,690)
	var exposed := Vector2(975,715)
	var blue := forces.add_product("infantry",sheltered)
	var red := forces.add_enemy_product("infantry",opponent)
	check(blue != "" and red != "","Both open positions in the Ridge Pass hills arena are deployable")
	if blue == "" or red == "": return
	var squad: Dictionary = forces._units[blue]
	var enemy: Dictionary = forces._enemies[red]
	# Isolate terrain from workbook changes to infantry sensor and weapon range.
	for unit: Dictionary in [squad,enemy]:
		unit.sight = 65.0
		unit.fire_range = 50.0
	game.focus = World.to_metres(sheltered.lerp(opponent,0.5))
	game.altitude = 300.0
	game._update_camera()
	check(Map.terrain_at(sheltered) == "Open" and Map.terrain_at(opponent) == "Open"
		and Map.terrain_at(exposed) == "Open","The two lanes have open endpoints")
	check(is_equal_approx(game.height_at(World.to_metres(sheltered)),Map.height_at(World.to_metres(sheltered))),
		"Ridge Pass world and sight ray use the same terrain height")
	check(not forces.field.clear_sight(sheltered,opponent) and not forces.field.clear_sight(opponent,sheltered),
		"The intervening fold blocks sight in both directions")
	forces._update_observations()
	game._sync_units(0.0)
	check(not forces._visible.has(red) and not forces.red_sees(squad) and not game.enemy_nodes[red].group.visible,
		"Both sides lack contact and the opposing model stays hidden behind the fold")
	check(not forces._can_engage(squad,enemy,forces.direct_reach(squad))
		and not forces._can_engage(enemy,squad,forces.direct_reach(enemy)),
		"Neither squad can fire through the fold")
	game.select_unit(blue)
	check(game.order_to_point(exposed),"The world accepts a move along the fold")
	for i in 240:
		forces.step(0.05)
		if squad.destination == null: break
	forces._update_observations()
	game._sync_units(0.0)
	check(squad.position.distance_to(exposed) < 1.5 and forces.field.clear_sight(squad.position,opponent)
		and forces.field.clear_sight(opponent,squad.position),"The offset route reaches mutually visible open ground")
	check(forces._visible.has(red) and forces.red_sees(squad) and game.enemy_nodes[red].group.visible,
		"Exiting the fold restores contact and shows the opponent")
	check(forces._can_engage(squad,enemy,forces.direct_reach(squad)) or int(squad.get("volleys",0)) > 0,
		"Exiting the fold lets the player squad engage")

func metres(a: Vector2, b: Vector2) -> float:
	return a.distance_to(b)*World.METRES_PER_UNIT

# --- Slice 1: the map widens on both sides; each side's logistics hub is 3.5 km in a straight line from both of its
# forward sites, with finished roads to them in a V and a rail corridor beside each; at least half of each new strip
# is woods; the "fronts" start puts 2 infantry squads, 2 Technicals, 1 Engineer and 1 Engineer Technical at each of
# the player's forward sites.

# Share of a side's new 2 km strip that is woods, leaving out the hub clearing, the roads, rail corridors and links.
func woods_share(side: String) -> float:
	var edit: Dictionary = Map.hub_edit()
	var hub: Dictionary = edit.hubs.filter(func(h): return h.side == side)[0]
	var half := float(hub.clearing_side)*0.5
	var x0 := -3585.0 if side == "blue" else 4415.0
	var woods := 0
	var total := 0
	for i in 50:
		for j in 150:
			var m := Vector2(x0+(i+0.5)*40.0,-1250.0+(j+0.5)*40.0)
			if absf(m.x-hub.center[0]) <= half and absf(m.y-hub.center[1]) <= half: continue
			var at := Map.point([m.x,m.y])
			var lane := false
			for line: Dictionary in edit.clear_lines:
				var a := Map.point(line.line_m[0])
				var b := Map.point(line.line_m[1])
				if metres(at,Geometry2D.get_closest_point_to_segment(at,a,b)) <= float(line.clear_m): lane = true
			if lane: continue
			total += 1
			if Map.terrain_at(at) == "Woods": woods += 1
	return float(woods)/maxf(total,1.0)

func hubs_case() -> void:
	await open_fronts()
	check(Map.BOUNDS.size*World.METRES_PER_UNIT == Vector2(10000,6000),"The map is 10 x 6 km")
	for side: String in SITES:
		var hub := Map.hub_anchor(side)
		check(Map.BOUNDS.grow(-300.0/World.METRES_PER_UNIT).has_point(hub),"The %s hub and its clearing are on the map" % side)
		check(Map.terrain_at(hub) == "Open","The %s hub stands on open ground" % side)
		for site: String in SITES[side]:
			var anchor := Map.site_anchor(site)
			var distance := metres(hub,anchor)
			check(absf(distance-3500.0) <= 175.0,"%s is 3.5 km in a straight line from its hub (%.0f m)" % [site,distance])
			var road := Map.hub_road(site)
			var cells := Forces.wall_cells(Field.fine_key(road[0]),Field.fine_key(road[1]))
			check(cells.all(func(c): return game.forces.field.road_cells.has(c)),"%s's road is built at the start" % site)
			check(metres(road[0],hub) < 450.0 and metres(road[1],anchor) < 450.0,"%s's road runs from the hub clearing to the site clearing" % site)
			var path: PackedVector2Array = game.forces.field.route(road[0],road[1],"technical")
			var length := 0.0
			for k in range(1,path.size()): length += metres(path[k-1],path[k])
			check(not path.is_empty() and length < metres(road[0],road[1])*1.3,"A Technical can drive %s's road (%.0f m)" % [site,length])
			var middle: Vector2 = (road[0]+road[1])*0.5
			check(Map.terrain_at(middle) in ["Open","Road"] and Field.terrain_at(middle) == "Road","%s's road is clear of woods" % site)
		var share := woods_share(side)
		check(share >= 0.5,"Woods cover at least half of the %s strip (%.0f%%)" % [side,share*100.0])
	for site: String in SITES.blue:
		var army: Array = game.forces.controlled_units().values().filter(func(u): return u.get("home_site_id","") == site and u.get("variant","") in ["infantry","technical","engineer","engineer_technical","drone_infantry","anti_armor"])
		var kinds: Array = army.map(func(u): return u.variant)
		kinds.sort()
		check(kinds == ["engineer","engineer_technical","infantry","infantry","technical","technical"],"%s starts with the agreed army: %s" % [site,kinds])
		check(army.all(func(u): return metres(u.position,Map.site_anchor(site)) < 300.0 and Field.passable(u.position,"technical")),"%s's army stands in its clearing" % site)
	check(game.registry != null,"Both forward sites are in play together (Tab moves between them)")
	# A Technical really drives the north road through the normal world, hub to front.
	var road := Map.hub_road("blue_north")
	var driver: String = game.forces.add_product("technical",road[0])
	game.forces.submit_move(driver,road[1])
	for i in 2400:
		game._physics_process(0.05)
		if metres(game.forces._units[driver].position,road[1]) < 15.0: break
	check(metres(game.forces._units[driver].position,road[1]) < 15.0,"A Technical drives from the hub to Blue North")
	# Saves keep the start.
	var saved := Save.snapshot(game)
	var roads: int = game.forces.field.road_cells.size()
	check(Save.restore(game,saved) == "","A fronts game restores")
	check(game.map_template == "fronts" and game.forces.field.road_cells.size() == roads and game.registry != null,"Save keeps the template, the roads and both sites")
	await close_game()

# --- Slice 2a: the fronts start gives each side a rear base at its hub (Barracks, Logistics Center, Construction
# Center with a Bulldozer, Gold Mine with a Miner, Vehicle Factory, an Oil Well piped to its Refinery). Tab runs hub,
# north, south; all three share one economy, which accrues once.
func hub_checks(label: String) -> void:
	var records: Dictionary = game.registry.records
	check(records.keys().slice(0,3) == ["blue_hub","blue_north","blue_south"],label+": the hub is a third location, first (then the enemy outposts, slice 3a): %s" % [records.keys()])
	var hub: Dictionary = records.get("blue_hub",{})
	if hub.is_empty(): return
	var production = hub.production
	var kinds: Array = production.buildings.values().map(func(b): return b.kind)
	kinds.sort()
	check(kinds == KINDS,label+": the rear base has the agreed buildings: %s" % [kinds])
	# The Export Hub stands apart, on the rear edge (2026-11-28).
	check(production.buildings.values().all(func(b): return production.operational(b.id) and (b.get("export_hub",false) or b.position.distance_to(Map.hub_anchor("blue"))*World.METRES_PER_UNIT < 300.0)),label+": every hub building is finished, inside the hub clearing")
	var well: Dictionary = production.buildings.values().filter(func(b): return b.kind == "oil_well")[0]
	check(production.oil.connected(production,well.id),label+": the hub's Oil Well is piped to its Refinery")
	var units: Array = game.forces._units.values().filter(func(u): return u.get("home_site_id","") == "blue_hub").map(func(u): return u.get("variant",u.kind))
	units.sort()
	var trucks := units.count("cargo_truck")
	units = units.filter(func(k): return k != "cargo_truck")
	check(units == ["bulldozer","miner"],label+": the hub starts with one Bulldozer and one Miner: %s" % [units])
	check(trucks == (0 if label == "Start" else 2),label+": the hub's Logistics Center brings its two Cargo Trucks once running (%d)" % trucks)
	check(records.values().all(func(r): return is_same(r.economy,hub.economy)) and game.registry.shared_economy,label+": hub and both fronts share one economy")

func rear_base_case() -> void:
	await open_fronts()
	hub_checks("Start")
	check(game.registry.active == "blue_north","The game opens at the north front")
	# Tab: north, south, hub, north.
	var seen: Array = []
	for i in 3:
		game.switch_site()
		seen.append(game.registry.active)
	check(seen == ["blue_south","blue_hub","blue_north"],"Tab runs north, south, hub, north: %s" % [seen])
	game.switch_site()
	game.switch_site()
	check(game.registry.active == "blue_hub" and game.focus.distance_to(World.to_metres(Map.hub_anchor("blue"))) < 300.0,"Tab brings the camera to the hub")
	# The shared economy accrues once a tick: 60 gold a minute base income gives 1 gold a second, plus each
	# operational Gold Mine's baseline at every location.
	var economy = game.economy
	economy.income_per_minute = 60.0
	var baseline := 0.0
	for record: Dictionary in game.registry.records.values(): baseline += game.mining.baseline_rate(record.production)
	var gold: float = economy.gold
	for i in 20: game._physics_process(0.05)
	var gained_gold: float = economy.gold-gold
	baseline += game.registry.held_outposts()*economy.outpost_gold_rate()/60.0 # Slice 2c: each held outpost pays too.
	check(absf(gained_gold-(1.0+baseline)) < 0.2,"Income accrues once a second, not once per location (gained %.2f, expected %.2f)" % [gained_gold,1.0+baseline])
	# The hub's Miner works the hub's deposit.
	var deposit: Dictionary = game.mining.deposit_by_id("blue_hub:GOLD")
	check(not deposit.is_empty() and deposit.owner == "blue","The hub has its own Blue gold deposit")
	for side: String in ["blue","red"]:
		var hub_deposit: Dictionary = game.mining.deposit_by_id(side+"_hub:GOLD")
		var mine: Vector2 = Map.hub_anchor(side)+Vector2(50.0 if side == "blue" else -50.0,0.0)
		check(not game.production_view.Production.footprint_rect("gold_mine",mine).has_point(hub_deposit.position),
			"The starting %s Gold Mine leaves its deposit clear" % side)
	var full := Mining.remaining(deposit)
	for i in 1800:
		game._physics_process(0.05)
		if Mining.remaining(deposit) < full: break
	check(Mining.remaining(deposit) < full,"The hub's Miner works the hub's deposit")
	var saved := Save.snapshot(game)
	check(Save.restore(game,saved) == "","A fronts game with its hub restores")
	hub_checks("Restored")
	await close_game()

# --- Slice 2b: in the fronts start each forward site is an outpost, not a base: a 50 m trench across the front with
# a bunker at each end, and a Logistics Center. General construction needs a local Construction Center. Trade moves to the rear hub:
# its trucks wait on the map's true rear edge level with the hub.
func near_cell(site: String, cell: Vector2i) -> bool:
	return Field.key_center(cell).distance_to(Map.site_anchor(site))*World.METRES_PER_UNIT < 400.0

func outpost_checks(label: String) -> void:
	var field = game.forces.field
	for site: String in ["blue_north","blue_south"]:
		var production = game.registry.records[site].production
		var kinds: Array = production.buildings.values().map(func(b): return b.kind)
		check(kinds == ["logistics_center"],label+" "+site+": the outpost's only building is a Logistics Center: %s" % [kinds])
		check(production.buildings.values().all(func(b): return production.operational(b.id)),label+" "+site+": its Logistics Center is finished")
		var trench: Array = field.structures.keys().filter(func(c): return field.structures[c] == "trench" and near_cell(site,c))
		var bunkers: Array = field.structures.keys().filter(func(c): return field.structures[c] == "bunker" and near_cell(site,c))
		check(trench.size() == 10,label+" "+site+": a 50 m trench, ten 5 m pieces (%d)" % trench.size())
		check(bunkers.size() == 2,label+" "+site+": two bunkers (%d)" % bunkers.size())
		if trench.size() != 10 or bunkers.size() != 2: continue
		var ys: Array = trench.map(func(c): return c.y)
		check(trench.all(func(c): return c.x == trench[0].x) and ys.max()-ys.min() == 9,label+" "+site+": the trench is one straight north-south line")
		var ends := [Field.key_center(Vector2i(trench[0].x,ys.min())),Field.key_center(Vector2i(trench[0].x,ys.max()))]
		var placed: Array = bunkers.map(func(c): return field.structure_position(c))
		for end: Vector2 in ends:
			check(placed.any(func(p): return p.distance_to(end)*World.METRES_PER_UNIT < 15.0),label+" "+site+": a bunker at each end of the trench")
		var army: Array = game.forces._units.values().filter(func(u): return u.get("home_site_id","") == site and u.get("variant","") != "cargo_truck").map(func(u): return u.get("variant",u.kind))
		army.sort()
		check(army == FRONT_ARMY,label+" "+site+": only the starting army is at the outpost: %s" % [army])
		check(game.forces._neutrals.values().all(func(t): return t.get("home_site_id","") != site),label+" "+site+": no trade trucks at the outpost")
		check(production.oil.pipes.keys().all(func(c): return production.oil.centre(c).distance_to(Map.site_anchor(site))*World.METRES_PER_UNIT > 400.0),label+" "+site+": the old base's pipeline is gone")
	var trucks: Dictionary = game.registry.records.blue_hub.diplomacy.trucks(game.forces)
	check(trucks.size() == 4,label+": the hub has the four trade trucks (%d)" % trucks.size())
	# Since 2026-11-28 they wait beside the Export Hub, which stands on the rear edge.
	for truck: Dictionary in trucks.values():
		check(truck.position.x - Map.BOUNDS.position.x < 20.0 and truck.home_position == truck.position and World.passable(truck.position,"technical"),label+": hub truck waits on the map's rear edge")
		check(absf(truck.position.y-Map.hub_anchor("blue").y)*World.METRES_PER_UNIT < 400.0,label+": hub truck is level with the hub")

func building_rules(label: String) -> void:
	var forward = game.registry.records.blue_north.production
	var hub = game.registry.records.blue_hub.production
	var at: Vector2 = Map.site_anchor("blue_north")+Vector2(-30,30)
	check("Construction Center" in forward.placement_error("barracks",at),label+": ordinary buildings require a local Construction Center")
	check(forward.placement_error("logistics_center",at) == "One Logistics Center per site",label+": the Logistics Center exception keeps the one-per-site limit")
	check(forward.requirement_error("ammo_cache") == "",label+": Ammo Caches can be constructed at an undeveloped outpost")
	check(hub.placement_error("barracks",at) == "Use that outpost's build menu",label+": the rear hub cannot bypass the outpost construction requirement")
	check(hub.requirement_error("barracks") == "",label+": the rear hub retains ordinary construction")
	check(game.forces.work_error("wall",at+Vector2(0,10)) == "",label+": defensive works can still go at an outpost: "+game.forces.work_error("wall",at+Vector2(0,10)))

func outposts_case() -> void:
	await open_fronts()
	game.auto_haul = false
	outpost_checks("Start")
	building_rules("Start")
	# Trade is run from the hub; an outpost has no trucks to send.
	var front = game.registry.records.blue_north.diplomacy
	var hub = game.registry.records.blue_hub.diplomacy
	var economy = game.economy
	economy.gold = 1000.0
	economy.stockpiles.steel = 20
	check(hub.negotiate_export("steel",economy) == "","Export agreement at the hub")
	check(front.order_export("steel",10,economy,game.forces) == "No delivery trucks available","An outpost cannot send trade: "+front.order_export("steel",10,economy,game.forces))
	check(hub.order_export("steel",10,economy,game.forces) == "","The hub orders an export")
	var saved := Save.snapshot(game)
	check(Save.restore(game,saved) == "","A fronts game with outposts restores")
	outpost_checks("Restored")
	building_rules("Restored")
	hub = game.registry.records.blue_hub.diplomacy
	economy = game.economy
	var before: float = economy.gold
	for i in 6000:
		game._physics_process(0.05)
		if hub.orders.is_empty(): break
	check(hub.orders.is_empty() and economy.stockpiles.steel == 10,"The hub's export finished: %s" % [hub.orders])
	check(economy.gold-before >= 10*hub.export_price("steel")-0.01,"The hub's export paid (%.1f)" % (economy.gold-before))
	await close_game()

# --- Ridgeback terrain (tools/generate_fronts_variants.py --bake): forward ridges with three saddles on the capture
# lanes, rear ravines, thick woodlines; bases and capture pads flat; Red's half mirrors Blue's.
func height(x: float, y: float) -> float:
	return Map.height_at(Map.point([x,y])*Map.METRES_PER_UNIT)

func crest(y: float) -> float:
	var best := -INF
	for x in range(450,950,10): best = maxf(best,height(x,y))
	return best

func terrain_case() -> void:
	await open_fronts()
	check(Map.fronts and Map.REVISION == "two_site_fronts_ridgeback_v3","The fronts start uses the ridgeback terrain")
	check(crest(900.0) > 25.0 and crest(2600.0) > 25.0,"A forward ridge stands between the lanes (%.1f, %.1f m)" % [crest(900.0),crest(2600.0)])
	check(crest(1750.0) < crest(900.0)-8.0,"The middle lane crosses at a saddle (%.1f m)" % crest(1750.0))
	check(World.on_hill(Map.point([700,900])) and Field.terrain_at(Map.point([700,900])) in ["Hills","Woods"],"The ridge is high ground in the rules")
	var mirrored := true
	for sample: Vector2 in [Vector2(700,900),Vector2(-1400,4000),Vector2(300,-800),Vector2(1100,2700)]:
		mirrored = mirrored and absf(height(sample.x,sample.y)-height(2830.0-sample.x,sample.y)) < 0.05
	check(mirrored,"Red's ground mirrors Blue's")
	# Tactical micro-relief: each ridgelet stands 8 m over the ground; seen from 80 m in front, its crest is in sight
	# while a unit 30 m behind it is not (the TerrainKernel sight ray).
	var ridgelets: Array = Map.fronts_terrain().micro_blue_m.filter(func(f): return f.kind == "ridgelet")
	var defilade := 0
	var missed := []
	for f: Dictionary in ridgelets:
		var a := Vector2(f.line_m[0][0],f.line_m[0][1])
		var b := Vector2(f.line_m[-1][0],f.line_m[-1][1])
		var across := (b-a).normalized().orthogonal()
		var top := (a+b)*0.5
		for o in range(-20,21,2):
			var at := (a+b)*0.5+across*o
			if height(at.x,at.y) > height(top.x,top.y): top = at
		var rise := height(top.x,top.y)-(height(top.x+across.x*120,top.y+across.y*120)+height(top.x-across.x*120,top.y-across.y*120))*0.5
		var front := Map.point([top.x+across.x*80,top.y+across.y*80])
		var seen := Map.clear_ray(front,Map.point([top.x,top.y]))
		var hidden := not Map.clear_ray(front,Map.point([top.x-across.x*30,top.y-across.y*30]))
		if rise >= 8.0 and seen and hidden: defilade += 1
		else: missed.append([top.round(),snappedf(rise,0.1),seen,hidden])
	check(ridgelets.size() >= 8 and defilade == ridgelets.size(),"Units behind 8 m ridgelets are out of direct sight (%d of %d; misses %s)" % [defilade,ridgelets.size(),missed])
	var berms: Array = Map.fronts_terrain().micro_blue_m.filter(func(f): return f.kind == "berm")
	var draws: Array = Map.fronts_terrain().micro_blue_m.filter(func(f): return f.kind == "draw")
	var lane_relief: Array = Map.fronts_terrain().micro_blue_m.filter(func(f): return f.kind == "spur" or (f.kind == "knoll" and f.height_m < 9.5))
	check(lane_relief.size() >= 30,"Rolling knolls and spurs line the combat routes (%d)" % lane_relief.size())
	check(berms.size() >= 6 and draws.size() >= 4 and Map.fronts_terrain().micro_blue_m.any(func(f): return f.kind == "knoll"),"Knolls, berms and sunken draws cover the approaches")
	for site: Dictionary in Map.definition().layout.sites:
		var at := Map.site_anchor(site.id)
		check(absf(Map.height_at(at*Map.METRES_PER_UNIT)) < 0.5 and Map.terrain_at(at) == "Open","%s's clearing is flat open ground" % site.id)
	for site: Dictionary in Map.definition().layout.sites:
		var origin := Map.site_anchor(site.id)
		var gold: Array = Map.definition().placement.neutral_nodes.filter(func(n): return n.kind == "gold" and not Map.forward_resource(n.id))
		gold.sort_custom(func(a,b): return origin.distance_to(Map.point(a.position_m)) < origin.distance_to(Map.point(b.position_m)))
		var target := Map.point(gold[0].position_m)
		var open := 0
		for i in 20:
			if Map.terrain_at(origin.lerp(target,float(i)/20.0)) != "Woods": open += 1
		check(open >= 18,"Field strip links %s to its nearest neutral site" % site.id)
	for site: Dictionary in Map.definition().layout.sites: # 100 m open lane from each outpost to the neutral area.
		var wooded := 0
		for x in range(int(site.center[0]),1415,10 if site.center[0] < 1415 else -10):
			for dy in [-48.0,-24.0,0.0,24.0,48.0]:
				if Map.terrain_at(Map.point([x,site.center[1]+dy])) != "Open" and Map.terrain_at(Map.point([x,site.center[1]+dy])) != "Hills": wooded += 1
		check(wooded == 0,"%s has an open lane to the neutral area (%d blocked samples)" % [site.id,wooded])
	var pad: float = Map.fronts_terrain().capture_pad_height_m
	for centre: Array in Map.definition().layout.capture_points:
		check(absf(height(centre[0],centre[1])-pad) < 0.5 and Map.terrain_at(Map.point(centre)) != "Woods","Capture point %s is an open pad at %.0f m" % [centre,pad])
	var ravine := Vector2.INF
	var floor_m := INF
	for x in range(-1600,-1100,5):
		for y in range(3300,4700,5):
			if Map.terrain_at(Map.point([x,y])) == "River" and height(x,y) < floor_m:
				ravine = Map.point([x,y])
				floor_m = height(x,y)
	check(floor_m < -8.0,"A rear ravine is cut below the ground (%.1f m)" % floor_m)
	check(ravine != Vector2.INF and not Field.passable(ravine,"technical") and Field.passable(ravine,"rifle") and Field.speed_factor(ravine,"rifle") < 0.5,"Vehicles cannot cross a ravine; infantry wade it slowly")
	var woods := 0
	var total := 0
	for x in range(200,1300,50):
		for y in range(-1200,4700,50):
			total += 1
			if Map.terrain_at(Map.point([x,y])) == "Woods": woods += 1
	check(float(woods)/total > 0.25,"Thick woods cover the forward ground (%.0f%%)" % (100.0*woods/total))
	var front_trees := Array(game.map_view.tree_positions).filter(func(m: Vector2): return m.x > 3785.0 and m.x < 4885.0)
	check(front_trees.size() > 2000,"The forward woods have trees (%d)" % front_trees.size())
	var path: PackedVector2Array = game.forces.field.route(Map.site_anchor("blue_north"),Map.site_anchor("blue_south"),"technical")
	check(not path.is_empty(),"A Technical can still drive between Blue's two fronts")
	await _elevation_case()
	await close_game()

func _elevation_case() -> void:
	var f: Forces = game.forces
	f._units.clear()
	f._enemies.clear()
	var high := Map.point([700,900])
	for x in range(450,950,10):
		var candidate := Map.point([x,900])
		if Map.height_at(World.to_metres(candidate)) > Map.height_at(World.to_metres(high)): high = candidate
	var low := Map.point([200,900])
	var other_side := Map.point([1200,900])
	var gun: Dictionary = f._units[f.add_product("technical",high)]
	var enemy: Dictionary = f._enemies[f.add_enemy_product("technical",low)]
	gun.sight = 1000.0
	enemy.sight = 1000.0
	check(f.elevation_fraction(high,low) == 1.0,"Real ridge reaches the 15 m elevation cap")
	check(is_equal_approx(f.terrain_accuracy(gun,enemy),1.2) and is_equal_approx(f.terrain_accuracy(enemy,gun),0.75),"Both factions receive relative accuracy and multiplicative uphill protection")
	check(is_equal_approx(f.direct_reach(gun,low),f.direct_reach(gun)*1.15),"Actual downhill weapon range gains 15 percent")
	check(is_equal_approx(f.direct_reach(gun,high),f.direct_reach(gun)) and f.terrain_accuracy(gun,gun) == 1.0,"Equal elevation has no combat bonus")
	var missile: Dictionary = f._units[f.add_product("anti_armor",high)]
	check(f.direct_reach(missile,low) == f.direct_reach(missile) and f.terrain_accuracy(missile,enemy) == 1.0,"Missiles receive no elevation accuracy or range bonus")
	var tank: Dictionary = f._units[f.add_product("abrams",high)]
	check(is_equal_approx(float(f.ground_secondary(tank,low).range),float(tank.secondary.range)*1.15),"Secondary vehicle machine guns gain the downhill range bonus")
	tank["javelin"] = true
	check(f.ground_secondary(tank,low).range == tank.secondary.range,"Secondary missiles keep their existing range")
	f._units.erase(tank.id)
	check(f.field.clear_segment(low,other_side) and not f.field.clear_sight(low,other_side),"A passable ridge blocks sight without becoming a movement obstacle")
	gun.position = low
	enemy.position = other_side
	check(not f._can_see(gun,enemy) and not f._can_see(enemy,gun),"Reverse slopes conceal both factions from ground observers")
	f._visible[enemy.id] = true
	check(not f._can_engage(gun,enemy,1000.0) and not f._line_of_fire(low,other_side),"Shared spotting and area fire cannot shoot through a ridge")
	gun.position = high
	check(f.field.clear_sight(high,high+Vector2(0,1)),"A short exposed crest sightline remains clear")
	enemy.position = low
	enemy.unarmed = true
	f._units.erase(missile.id)
	gun.fire_range = high.distance_to(low)/1.1
	check(f._can_engage(gun,enemy,gun.fire_range),"Downhill ground fire acquires an enemy beyond ordinary range")
	f._update_observations()
	game._physics_process(0.05)
	check(f.rounds.any(func(r): return r.shooter == gun.id),"Normal world combat fires in the extended downhill range")
	check(not f._can_engage(enemy,gun,gun.fire_range),"The same uphill separation receives no range extension")
	f.rounds.clear()
	gun.unarmed = true
	gun.position = low
	enemy.position = high
	enemy.unarmed = false
	enemy.fire_range = gun.fire_range
	f._update_observations()
	game._physics_process(0.05)
	check(f.rounds.any(func(r): return r.shooter == enemy.id),"Red's normal world combat also fires in extended downhill range")
	gun.position = high
	enemy.position = low
	check(game.hover_text(gun).contains("Elevation:"),"Normal world hover explains elevation")
	check(not f.field._sight_rays.is_empty() and f.field._sight_generation == Map.generation,"Normal Fronts combat populates current terrain sight rays")
	# High-ground ring and tag: only while standing on a hill, shown through the normal selection and Shift paths.
	gun.unarmed = false
	check(World.on_hill(high) and game.on_high_ground(gun) and not game.on_high_ground(enemy),"High ground follows the hill a direct-fire unit stands on")
	game.select_unit(gun.id)
	game.ranges_held = true
	game.range_rings.sync(true)
	game._sync_units(0.0)
	var high_spec: Dictionary = game.range_rings.collect().get(gun.id+":downhill",{})
	check(high_spec.get("kind","") == "high" and is_equal_approx(high_spec.radius,f.direct_reach(gun)*1.15),"Shift shows the high-ground range ring")
	check(game.unit_nodes[gun.id].high_ground.visible and game.combat_status(gun).contains("High ground"),"Selected unit shows the HIGH GROUND tag and status")
	gun.position = Map.point([200,900])
	game._sync_units(0.0)
	check(not game.range_rings.collect().has(gun.id+":downhill") and not game.unit_nodes[gun.id].high_ground.visible,"Off the hill: no high-ground ring or tag")
	gun.position = high
	game.ranges_held = false
	game.range_rings.sync(false)
	var generation_before := Map.generation
	var saved := Save.snapshot(game)
	check(Save.restore(game,saved) == "" and Save.VERSION >= 115,"Elevation build saves and restores through normal world state")
	check(Map.generation != generation_before and f.field._sight_generation == Map.generation,"World load rebuilds sight samples for the new map generation")
	if "render" in OS.get_cmdline_user_args():
		game.focus = World.to_metres(high)
		game.altitude = 350.0
		game._update_camera()
		game._sync_units(0.0)
		game.set_fog(false)
		game.hover_label.text = game.hover_text(gun)
		game.hover_panel.visible = true
		game.hover_panel.position = Vector2(20,160)
		for i in 6: await process_frame
		await RenderingServer.frame_post_draw
		check(root.get_texture().get_image().save_png("res://outputs/v2-elevation-20261204/world.png") == OK,"Rendered elevation hover and real ridge")

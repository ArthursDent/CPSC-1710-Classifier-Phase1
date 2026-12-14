extends SceneTree

const Forces = preload("res://campaign/forces.gd")
const Orders = preload("res://campaign/commander/orders.gd")
const Production = preload("res://campaign/production.gd")
const Save = preload("res://world/world_save.gd")
const World = preload("res://shared/world.gd")
const BASE := Vector2(300,262)
var failures := 0

func check(ok: bool, label: String) -> void:
	if not ok:
		failures += 1
		printerr("FAIL: "+label)

func _initialize() -> void:
	call_deferred("run")

# Shells fly before landing; arrive every in-flight shell now and resolve it through the normal step.
func land(f) -> void:
	for flying: Dictionary in f.rounds:
		if flying.has("shell"): flying.remaining = 0.0
	f.step(1.0/60)

func recruit(f: Forces, product: String, at: Vector2, red: bool) -> String:
	var id := f.add_enemy_product(product,at) if red else f.add_product(product,at)
	if product.begins_with("artillery"):
		(f._enemies if red else f._units)[id].gun_deployment = 1.0 # Firing fixture starts laid.
	return id

func observer(f: Forces, red: bool, at := BASE) -> String:
	var id := f.add_unit("scout",at)
	var unit: Dictionary = f._units[id]
	unit.sight = 1000.0
	unit["unarmed"] = true
	if red:
		f._units.erase(id)
		f._enemies[id] = unit
	f._update_observations()
	return id

func setup(f: Forces, red: bool) -> Dictionary:
	f.theatre = true
	var gun := recruit(f,"artillery_105",BASE,red)
	var own: Dictionary = f._enemies if red else f._units
	var opposing: Dictionary = f._units if red else f._enemies
	own[gun].sight = 0.0
	own[gun].artillery["dispersion_m"] = Vector2.ZERO # Isolate selection from the sampling check below.
	var near := recruit(f,"infantry",BASE+Vector2(100,0),not red)
	var far := recruit(f,"infantry",BASE+Vector2(150,0),not red)
	for id: String in [near,far]:
		opposing[id].unarmed = true
		opposing[id].hp = 1000000.0
		opposing[id].max_hp = 1000000.0
	return {"gun":gun,"battery":own[gun],"near":near,"far":far,"own":own,"opposing":opposing}

func focus(f: Forces, c: Dictionary, red: bool) -> void:
	var orders := Orders.new()
	orders.faction = "red" if red else "blue"
	var seen := {"own":{"units":[{"id":c.gun,"role":"artillery"}]},"home":BASE,
		"objectives":[{"id":"enemy_base","position":BASE+Vector2(150,0)}],
		"reports":[{"id":c.far,"position":c.opposing[c.far].position}],"contacts":[c.far]}
	var result := orders.execute({"type":"attack_objective","units":[c.gun],"target":"contact:"+c.far},seen,f,0)
	check(result.status == "accepted" and c.battery.get("focus","") == c.far,"Commander contact order sets artillery focus on either side")

func fire(f: Forces, c: Dictionary, expected: Vector2, label: String) -> void:
	c.battery.reload = 0.0
	var before: int = c.battery.get("volleys",0)
	f.step(1.0/60)
	check(c.battery.get("volleys",0) == before+1 and c.battery.get("aim",Vector2.INF).is_equal_approx(expected),label)

func rules() -> void:
	for red: bool in [false,true]:
		var f := Forces.new()
		var c := setup(f,red)
		# No target: neither side incurs an artificial extra reload delay.
		f.step(0.1)
		check(c.battery.get("volleys",0) == 0 and c.battery.reload == 0.0,"Unobserved artillery holds fire without extra reload")
		var spotter := observer(f,red)
		fire(f,c,c.opposing[c.near].position,"Acquired contact fires immediately at nearest enemy")
		focus(f,c,red)
		fire(f,c,c.opposing[c.far].position,"Named contact overrides nearer enemy")
		c.opposing[c.far].position = BASE+Vector2(500,0)
		# An observed explicit target drives the guns into range (ridge-pass follow-up 2026-12-12); an unobserved one falls back to the nearest.
		if f.red_sees(c.opposing[c.far]) if red else f._observed(c.opposing[c.far]):
			f.step(1.0/60)
			check(c.battery.destination != null and c.battery.get("gun_action","") == "recover","Observed out-of-range focus: artillery recovers guns to approach")
			f.submit_gun_order(c.gun,"lay")
			c.battery.gun_deployment = 1.0 # Re-laid in place for the danger-close check.
			c.battery.gun_action = ""
		else:
			fire(f,c,c.opposing[c.near].position,"Unobserved out-of-range focus falls back to nearest")
		check(c.battery.focus == c.far,"Temporary range loss retains focus")
		c.opposing[c.far].position = BASE+Vector2(150,0)
		var friend := recruit(f,"drone_infantry",BASE+Vector2(150,1),red)
		fire(f,c,c.opposing[c.far].position,"Danger-close focus fires with friendly fire enabled")
		c.own.erase(friend)
		var aircraft := observer(f,red,BASE+Vector2(150,1))
		fire(f,c,c.opposing[c.far].position,"Friendly UAV in blast does not block restored focus")
		c.own.erase(aircraft)
		f._update_observations() # Keep a valid cached contact, then remove its only observer.
		c.own.erase(spotter)
		c.battery.reload = 0.0
		var before: int = c.battery.volleys
		f.step(1.0/60)
		check(c.battery.volleys == before,"Loss of current sight prevents fire even with cached contact/focus")
		observer(f,red)
		fire(f,c,c.opposing[c.far].position,"Reacquired safe contact resumes focus")
		c.opposing.erase(c.far)
		fire(f,c,c.opposing[c.near].position,"Destroyed focus lapses and falls back")
		check(not c.battery.has("focus"),"Destroyed contact focus is cleared")
		# An enemy UAV or a dead ground unit cannot steal automatic fire.
		observer(f,not red,BASE+Vector2(10,0))
		var dead := recruit(f,"infantry",BASE+Vector2(30,0),not red)
		c.opposing[dead].hp = 0.0
		fire(f,c,c.opposing[c.near].position,"Automatic artillery ignores UAVs and dead formations")

func buildings() -> void:
	for red: bool in [false,true]:
		var f := Forces.new()
		f.theatre = true
		var gun := recruit(f,"artillery_105",BASE,red)
		var own: Dictionary = f._enemies if red else f._units
		own[gun].artillery["dispersion_m"] = Vector2.ZERO
		var structures := Production.new()
		var target := structures.add_building("barracks",BASE+Vector2(150,0),true)
		structures.buildings[target].hp = 5000.0 # Unarmored buildings fall to a second volley otherwise.
		structures.buildings[target].max_hp = 5000.0
		if red:
			f.set_world_buildings(structures.buildings)
		else:
			f.add_enemy_structure(structures.buildings[target])
		observer(f,red)
		f.step(1.0/60)
		check(own[gun].get("volleys",0) == 1 and structures.buildings[target].hp == structures.buildings[target].max_hp and f.rounds.size() == 1,"The shell is in flight: no damage on the firing tick")
		land(f)
		check(structures.buildings[target].hp < structures.buildings[target].max_hp,"Either faction automatically shells observed enemy buildings")
		# A stale/friendly focus cannot direct automatic artillery at its own building.
		var friendly: Dictionary = structures.buildings[target].duplicate(true)
		friendly.id = "OWN"
		friendly.position = BASE+Vector2(100,0)
		if red:
			f.add_enemy_structure(friendly)
		else:
			f._world_buildings[friendly.id] = friendly
		own[gun]["focus"] = friendly.id
		own[gun].reload = 0.0
		f.step(1.0/60)
		check(own[gun].aim == structures.buildings[target].position,"Friendly building focus is ignored")
		if not red:
			f._update_observations()
			check(f.submit_attack(gun,friendly.id) == "Artillery needs an opposing ground unit or building","Human artillery rejects a friendly building target")

func world() -> void:
	var game = load(ProjectSettings.get_setting("application/run/main_scene")).instantiate()
	root.add_child(game)
	current_scene = game
	game.set_physics_process(false)
	await process_frame
	game.start_commander_test({"focus":"armor","name":"balanced"},false)
	var recorded_gun: String = game.forces.add_enemy_product("artillery_105",BASE)
	var before_focus: String = game.commander.state_hash()
	game.forces._enemies[recorded_gun]["focus"] = "recorded-contact"
	check(game.commander.state_hash() != before_focus and game.commander.full_state().red[recorded_gun].focus == "recorded-contact","Red contact focus is included in recording and replay fingerprint")
	game.commander.close()
	game.commander = null
	var f: Forces = game.forces
	f._units.clear()
	f._enemies.clear()
	f.rounds.clear()
	game.production_view.production.buildings.clear()
	f.set_world_buildings({})
	var c := setup(f,true)
	c.battery.artillery.erase("dispersion_m") # Exercise live dispersion through the world entry point.
	observer(f,true)
	focus(f,c,true)
	var near_hp: float = c.opposing[c.near].hp
	game._physics_process(1.0/60)
	check(c.battery.aim == c.opposing[c.far].position and c.opposing[c.near].hp == near_hp,"Normal world red artillery fires at chosen contact")
	var state := Save.snapshot(game)
	var expected_impact := f.artillery_impact(c.battery,c.opposing[c.far].position)
	c.battery.erase("focus")
	check(Save.restore(game,state) == "" and f._enemies[c.gun].focus == c.far,"World save restores contact focus")
	check(f.artillery_impact(f._enemies[c.gun],f._units[c.far].position) == expected_impact,"Save restores the next dispersed impact through combat RNG")
	f._enemies[c.gun].reload = 0.0
	game._physics_process(1.0/60)
	check(f._enemies[c.gun].aim == f._units[c.far].position,"Restored focus drives normal world fire")
	state.version = 24
	check(Save.restore(game,state) != "","Older development save is rejected")
	if "render" in OS.get_cmdline_user_args():
		game.set_fog(false)
		game.focus = World.to_metres(BASE+Vector2(75,0))
		game.altitude = 600
		game._update_camera()
		game._sync_units(0)
		await process_frame
		await RenderingServer.frame_post_draw
		root.get_texture().get_image().save_png("res://planning/media/world-faction-artillery.png")
	# Artillery research tab (planning/M1.md): both nodes shown with their chain, nothing from other branches.
	var lab: String = game.production_view.production.add_building("research_facility",BASE+Vector2(40,30),true)
	f.set_world_buildings(game.production_view.production.buildings)
	f.research.blue.completed.erase("artillery_range")
	f.research.blue.completed.erase("gps_munition")
	game.production_view.select(lab)
	game.production_view.open_research()
	var panel = game.production_view.research_panel
	panel.branches.current_tab = 4
	panel.refresh()
	var shown: Array = panel.rows.keys().filter(func(id): return panel.rows[id].visible)
	shown.sort()
	check(panel.branches.get_tab_title(4) == "Artillery" and shown == ["artillery_range","gps_munition"],"Artillery tab lists only its two nodes: %s" % [shown])
	check(not panel.rows.artillery_range.disabled and panel.rows.gps_munition.disabled and panel.rows.gps_munition.tooltip_text.contains("Prerequisite: Artillery Range Extension"),"Range Extension is selectable; GPS-Guided waits on it")
	panel.rows.artillery_range.pressed.emit()
	panel.refresh()
	check(f.research.blue.active == "artillery_range" and panel.progress_labels.artillery_range.text.contains("ACTIVE"),"Artillery tab starts Range Extension")
	if "render" in OS.get_cmdline_user_args():
		for i in 4: await process_frame
		await RenderingServer.frame_post_draw
		root.get_texture().get_image().save_png("res://outputs/tech-tree-art/artillery-tab.png")
	game.free()
	await process_frame

func dispersion() -> void:
	var f := Forces.new()
	f.combat_rng.seed = 74621
	for product: String in ["artillery_105","artillery_155","mortar_60","mortar_81"]:
		var id := f.add_product(product,BASE)
		var battery: Dictionary = f._units[id]
		var inner: float = {"artillery_105":10.0,"mortar_81":22.5}.get(product,15.0)/World.METRES_PER_UNIT
		var central := 0
		for sample in 10000:
			var state: int = f.combat_rng.state
			var offset := f.artillery_impact(battery,BASE)-BASE
			var after: int = f.combat_rng.state
			f.combat_rng.state = state
			var far := BASE+Vector2(battery.fire_range,0)
			check((f.artillery_impact(battery,far)-far).distance_to(offset) < 0.0001,"Dispersion fixed at short and maximum range")
			f.combat_rng.state = after
			var extent := maxf(absf(offset.x),absf(offset.y))
			check(extent <= inner*3.0+0.0001,"Impact remains inside outer square")
			if extent <= inner: central += 1
		check(absf(central/10000.0-0.66) < 0.02,"Inner square contains approximately 66 percent of impacts")
	var gun: Dictionary = f._units.values()[0]
	f.combat_rng.seed = 18
	var state: int = f.combat_rng.state
	var aim := BASE+Vector2(80,0)
	var impact := f.artillery_impact(gun,aim)
	f.combat_rng.state = state
	var friend := f.add_product("infantry",impact)
	var damage := {}
	f._he_salvo(gun,aim,damage)
	var shell: Dictionary = f.rounds.back()
	check(damage.is_empty() and shell.impact == impact and is_equal_approx(shell.remaining,maxf(1.0,gun.position.distance_to(impact)*World.METRES_PER_UNIT/400.0)),"HE flies for distance / artillery shell speed before landing")
	# Damage resolves against whoever is at the impact on arrival, not at firing.
	var late := f.add_enemy_product("infantry",impact+Vector2(1,0))
	f._enemies[late]["unarmed"] = true
	f.step(shell.remaining-0.05)
	check(f.rounds.has(shell) and f._units[friend].hp == f._units[friend].max_hp,"No damage before the shell lands")
	f.rounds.erase(shell)
	f._land_shell(shell,damage)
	check(damage.get(friend,0.0) > 0.0 and damage.get(late,0.0) > 0.0,"Friendly at actual impact, and a unit that arrived after firing, take damage")
	check(f.shell_effects.back().position == impact,"Presentation burst uses actual impact")
	check(gun.aim == aim,"Intended aim retained independently of impact")
	gun.gun_deployment = 1.0
	gun.reload = 0.0
	check(f.artillery_mission_error(gun.id,impact,"HE") == "","Manual HE permits friendlies inside blast")

func mortars() -> void:
	var data = preload("res://campaign/production_data.gd")
	var balance = preload("res://campaign/balance.gd")
	for workbook: bool in [false,true]:
		data.reset()
		if workbook: check(balance.load_workbook(),"Mortar workbook loads")
		var spec: Dictionary = data.PRODUCTS.mortar_60
		check(spec.cost == 75.0 and spec.seconds == 20.0 and spec.members == 3 and spec.personnel == 3 and spec.health == 150.0,"60 mm complete option costs 75, 20 seconds, three crew and 150 HP")
		check(data.BUILDINGS.barracks.products.has("mortar_60"),"Level-one Barracks lists mortar")
		# Change the live references to prove the shell does not use a copied constant.
		data.PRODUCTS.abrams.sheet.range = 1200.0
		data.PRODUCTS.drone_infantry.sheet.attack = 180.0
		for red: bool in [false,true]:
			var f := Forces.new()
			f.theatre = true
			var id := f.add_enemy_product("mortar_60",BASE) if red else f.add_product("mortar_60",BASE)
			var gun: Dictionary = (f._enemies if red else f._units)[id]
			check(gun.members == 3 and gun.max_hp == 150.0 and gun.move_kind == "rifle","Both factions receive a three-person foot crew")
			check(is_equal_approx(gun.fire_range,600.0) and is_equal_approx(gun.artillery.salvo,90.0),"Mortar uses live Abrams range and half small-drone raw damage")
			check(is_equal_approx(f.artillery_reload(gun),6.0) and is_equal_approx(gun.artillery.blast*World.METRES_PER_UNIT,8.0),"One mortar fires every six seconds with an eight-metre blast")
			var orders := Orders.new()
			orders.faction = "red" if red else "blue"
			var seen := {"own":{"units":[{"id":id,"role":"artillery"}]}}
			check(orders.execute({"type":"lay_guns","units":[id]},seen,f,0).status == "accepted","Commander can deploy the mortar")
			f.step(7.9)
			check(not f.artillery_ready(gun),"Mortar cannot fire before eight seconds of deployment")
			f.step(0.1)
			check(f.artillery_ready(gun),"Mortar ready at eight seconds")
			gun.artillery.dispersion_m = Vector2.ZERO
			var aim := BASE+Vector2(50,0)
			var centre := f.add_product("infantry",aim)
			var half := f.add_enemy_product("infantry",aim+Vector2(4.0/World.METRES_PER_UNIT,0))
			var edge := f.add_product("infantry",aim+Vector2(8.0/World.METRES_PER_UNIT,0))
			var damage := {}
			f._he_salvo(gun,aim,damage)
			f._land_shell(f.rounds.pop_back(),damage)
			check(is_equal_approx(damage.get(centre,0),90.0) and is_equal_approx(damage.get(half,0),45.0) and absf(damage.get(edge,0)) < 0.00001,"Mortar blast falls linearly to zero and damages either faction")
			f._units.erase(centre)
			f._units.erase(edge)
			f._enemies.erase(half)
			check(f._assign_route(gun,BASE+Vector2(15,0)),"Mortar accepts a foot travel route")
			f.step(4.9)
			check(gun.position == BASE and not f.artillery_ready(gun),"Crew waits five seconds to pack before moving")
			f.step(0.2)
			check(gun.position != BASE and gun.gun_deployment == 0.0,"Packed mortar travels on foot")
		var heavy: Dictionary = data.PRODUCTS.mortar_81
		check(heavy.cost == 125.0 and heavy.seconds == 30.0 and heavy.members == 6 and heavy.personnel == 6 and heavy.health == 300.0 and heavy.training_level == 2,"81 mm option costs 125, 30 seconds, six crew, 300 HP at Barracks level two")
		data.PRODUCTS.uas_team_medium.sheet.attack = 160.0
		for red: bool in [false,true]:
			var f := Forces.new()
			f.theatre = true
			var id := f.add_enemy_product("mortar_81",BASE) if red else f.add_product("mortar_81",BASE)
			var gun: Dictionary = (f._enemies if red else f._units)[id]
			check(gun.members == 6 and gun.max_hp == 300.0 and gun.move_kind == "rifle","Both factions receive a six-person 81 mm foot crew")
			check(is_equal_approx(gun.fire_range,750.0) and is_equal_approx(gun.artillery.salvo,80.0),"81 mm uses 2.5x live Abrams range and half live medium-drone raw damage")
			check(is_equal_approx(f.artillery_reload(gun),8.0) and is_equal_approx(gun.artillery.blast*World.METRES_PER_UNIT,12.0) and gun.artillery.dispersion_m == Vector2(45,135),"81 mm fires every eight seconds, 12 m blast, 45/135 m dispersion")
			gun.gun_deployment = 1.0
			var aim := BASE+Vector2(50,0)
			gun.artillery.dispersion_m = Vector2.ZERO
			var half := f.add_product("infantry",aim+Vector2(6.0/World.METRES_PER_UNIT,0))
			var damage := {}
			f._he_salvo(gun,aim,damage)
			f._land_shell(f.rounds.pop_back(),damage)
			check(is_equal_approx(damage.get(half,0),40.0),"81 mm blast is half strength at six metres")
		mortar_120(data)
	data.reset()
	balance.load_workbook()

func mortar_120(data) -> void:
	var spec: Dictionary = data.PRODUCTS.mortar_120
	check(spec.cost == 300.0 and spec.seconds == 50.0 and spec.members == 6 and spec.personnel == 12 and spec.health == 300.0 and spec.training_level == 3 and spec.teams == 2,"120 mm option costs 300, 50 seconds, two six-person teams (12 personnel), 300 HP each, Barracks level three")
	# One completed item yields two spawns that share its price and personnel.
	var p := Production.new()
	var barracks := p.add_building("barracks",BASE,true)
	p.buildings[barracks].training_level = 3
	p.buildings[barracks].queue.append({"product":"mortar_120","remaining":0.5,"duration":50.0,"gold_cost":300.0,"personnel":12})
	var done: Array = p.step(1.0)
	check(done.size() == 2 and done.all(func(d): return d.product == "mortar_120" and d.gold_cost == 150.0 and d.personnel == 6),"120 mm item finishes as two teams splitting its price and personnel")
	data.PRODUCTS.uas_team_large.sheet.attack = 240.0
	data.PRODUCTS.technical.health = 260.0
	for red: bool in [false,true]:
		var f := Forces.new()
		f.theatre = true
		var truck_id := f.add_enemy_product("mortar_120",BASE) if red else f.add_product("mortar_120",BASE)
		var roster: Dictionary = f._enemies if red else f._units
		var truck: Dictionary = roster[truck_id]
		check(roster.size() == 1 and truck.variant == "mortar_technical" and truck.unarmed and truck.members == 1 and truck.max_hp == 260.0 and truck.fire_range == 0.0,"Both factions receive one unarmed mortar technical with live Technical health")
		check(truck.cargo.size() == 1 and truck.cargo[0].members == 6 and truck.cargo[0].max_hp == 300.0 and truck.cargo[0].variant == "mortar_120","The technical carries one six-person team aboard")
		var team_id: String = truck.cargo[0].id
		check(team_id.begins_with("E-") == red,"Carried team takes its faction's id")
		check(f.submit_gun_order(team_id,"lay") != "","A carried team cannot lay its gun")
		check(f.unload(truck_id) == "" and roster.has(team_id) and truck.immobile,"Unloading places the team; the carrier becomes stationary")
		check(not f._assign_route(truck,BASE+Vector2(30,0)),"Unloaded carrier refuses to move")
		var gun: Dictionary = roster[team_id]
		check(is_equal_approx(gun.fire_range,900.0) and is_equal_approx(gun.artillery.salvo,120.0) and gun.move_kind == "rifle","120 mm uses 3x live Abrams range and half live large-drone raw damage")
		check(is_equal_approx(f.artillery_reload(gun),12.0) and is_equal_approx(gun.artillery.blast*World.METRES_PER_UNIT,18.0) and gun.artillery.dispersion_m == Vector2(60,180),"120 mm fires every 12 seconds, 18 m blast, 60/180 m dispersion")
		var orders := Orders.new()
		orders.faction = "red" if red else "blue"
		var seen := {"own":{"units":[{"id":team_id,"role":"artillery"}]}}
		check(orders.execute({"type":"lay_guns","units":[team_id]},seen,f,0).status == "accepted","Commander can deploy the unloaded team")
		f.step(8.0)
		check(f.artillery_ready(gun),"Unloaded 120 mm team is ready after eight seconds")

func research_branch() -> void:
	var f := Forces.new()
	f.theatre = true
	var p := Production.new()
	var lab := p.add_building("research_facility",BASE+Vector2(20,-40),true)
	f.set_world_buildings(p.buildings)
	var gun: Dictionary = f._units[f.add_product("artillery_105",BASE)]
	var mortar: Dictionary = f._units[f.add_product("mortar_60",BASE)]
	var red_gun: Dictionary = f._enemies[f.add_enemy_product("artillery_155",BASE+Vector2(400,0))]
	var base_105: float = gun.fire_range
	var base_mortar: float = mortar.fire_range
	var base_155: float = red_gun.fire_range
	check(f.select_research("blue","gps_munition") == "Needs Artillery Range Extension","GPS-Guided Munition needs Range Extension")
	check(f.select_research("blue","artillery_range") == "","Range Extension starts at Tier 1 without combat score")
	f.step(61)
	check(f.research.blue.has("artillery_range"),"Range Extension completes in 60 RP")
	check(is_equal_approx(gun.fire_range,base_105*1.15),"Existing 105 mm gun gains 15% range on completion")
	check(is_equal_approx(mortar.fire_range,base_mortar),"Mortars keep their range")
	check(is_equal_approx(red_gun.fire_range,base_155),"Research is faction isolated")
	var fresh: Dictionary = f._units[f.add_product("artillery_155",BASE)]
	check(is_equal_approx(fresh.fire_range,base_155*1.15),"New 155 mm gun spawns extended")
	var red_fresh: Dictionary = f._enemies[f.add_enemy_product("artillery_105",BASE+Vector2(400,0))]
	check(is_equal_approx(red_fresh.fire_range,base_105),"Red gun built through the shared spawn is not extended by blue research")
	f._set_range_extension(gun,true)
	check(is_equal_approx(gun.fire_range,base_105*1.15),"Extension applies once")
	# GPS: half spread only against a moving target, only for 105/155 mm, only after research.
	f.research.blue.completed["gps_munition"] = true
	var widths := []
	for guided: bool in [false,true]:
		var worst := 0.0
		f.combat_rng.seed = 991
		for sample in 2000:
			var offset := f.artillery_impact(gun,BASE,guided)-BASE
			worst = maxf(worst,maxf(absf(offset.x),absf(offset.y)))
		widths.append(worst)
	check(widths[1] < widths[0]*0.51 and widths[1] > widths[0]*0.45,"Guided spread is half the outer square")
	f.combat_rng.seed = 5
	var expect := f.artillery_impact(gun,BASE+Vector2(80,0),true)
	f.combat_rng.seed = 5
	f._he_salvo(gun,BASE+Vector2(80,0),{},{},{},true)
	check(f.rounds.back().impact == expect,"Auto-fire at a moving unit uses guided spread")
	f.combat_rng.seed = 5
	var mortar_expect := f.artillery_impact(mortar,BASE+Vector2(80,0))
	f.combat_rng.seed = 5
	f._he_salvo(mortar,BASE+Vector2(80,0),{},{},{},true)
	check(f.rounds.back().impact == mortar_expect,"Mortars are not guided")
	f.combat_rng.seed = 5
	var red_expect := f.artillery_impact(red_gun,BASE+Vector2(80,0))
	f.combat_rng.seed = 5
	f._he_salvo(red_gun,BASE+Vector2(80,0),{},{},{},true)
	check(f.rounds.back().impact == red_expect,"Unresearched faction is not guided")
	var saved: Dictionary = gun.duplicate(true)
	check(saved.range_extended and f.research.blue.export_state().completed.has("gps_munition"),"Range flag and research round-trip with unit and research state")
	p.buildings.erase(lab)

func run() -> void:
	research_branch()
	mortars()
	dispersion()
	rules()
	buildings()
	await world()
	if failures == 0: print("PASS: faction artillery selection, contact focus/fallback, live sight, buildings, ground danger-close safety, UAV exclusion, immediate reacquisition and world save/load")
	quit(0 if failures == 0 else 1)

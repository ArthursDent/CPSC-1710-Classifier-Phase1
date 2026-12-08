extends "res://tests/test_world_two_site_access.gd"

func legal_spot(kind: String, near: Vector2) -> Vector2:
	for radius in range(20,150,10):
		for k in 24:
			var at := near+Vector2.from_angle(k*TAU/24.0)*radius
			if game.production_view.production.placement_error(kind,at,game.mining) == "": return at
	check(false,"Legal placement exists for "+kind)
	return near

func finish_place(kind: String, at: Vector2) -> Dictionary:
	var dozer := grant_builder(at+Vector2(0,12))
	var building := place(kind,at,dozer)
	if not building.is_empty(): await wait_built(building,180)
	return building

func mineral_chain(resource: String, site: String) -> void:
	var p = game.production_view.production
	var deposits: Array = game.mining.deposits.filter(func(d): return d.resource == resource and d.home_site_id == site)
	var deposit: Dictionary = deposits[0]
	var kind := "gold_mine" if resource == "gold" else "iron_mine"
	var at: Vector2 = legal_spot(kind,deposit.position) # Mines stand beside their ore.
	var mine := await finish_place(kind,at)
	if mine.is_empty(): return
	if resource == "iron":
		var mill := await finish_place("steel_mill",legal_spot("steel_mill",at))
		if mill.is_empty(): return
	var miners: Array = game.player_units().values().filter(func(u): return u.get("miner",false) and u.get("resource","gold") == resource and not u.has("chain_test"))
	check(not miners.is_empty(),"Included normal Miner for "+resource)
	if miners.is_empty(): return
	var miner: Dictionary = miners[-1]
	miner["chain_test"] = true
	game.select_unit(miner.id)
	check(game.mine_at_screen(aim(deposit.position)),"World assignment to "+resource)
	var before: float = game.mining.delivered if resource == "gold" else game.mining.ore_delivered
	var elapsed := 0.0
	while elapsed < 400:
		await step(1)
		elapsed += 1
		var delivered: float = game.mining.delivered if resource == "gold" else game.mining.ore_delivered
		if delivered > before: break
	check((game.mining.delivered if resource == "gold" else game.mining.ore_delivered) > before,"Actual "+resource+" load/return delivery "+site)
	if resource == "iron":
		await step(20)
		check(game.mining.steel_made > 0,"Delivered Iron becomes Steel "+site)

func oil_chain(site: String) -> void:
	var p = game.production_view.production
	var sites: Array = p.oil.reservoirs.filter(func(r): return r.home_site_id == site and p.buildings.values().all(func(b): return b.position.distance_to(r.position) >= 14))
	check(not sites.is_empty(),"Unused local oil reservoir")
	if sites.is_empty(): return
	var reservoir: Dictionary = sites[0]
	var dozer := grant_builder(reservoir.position+Vector2(0,12))
	game._sync_units(0)
	check(reservoir.known,"Reservoir discovered by normal sight")
	var well := place("oil_well",reservoir.position,dozer)
	if well.is_empty(): return
	await wait_built(well,180)
	var refinery := await finish_place("refinery",legal_spot("refinery",reservoir.position))
	if refinery.is_empty(): return
	game.select_unit(dozer)
	game.production_view.begin_placing("pipeline")
	var before: float = game.economy.gold
	var route: Array = p.oil.route(p.oil.cell(well.position),p.oil.cell(refinery.position))
	var cost: float = p.oil.quote(route)
	check(game.production_view.try_place(aim(well.position)),"Normal pipe first click")
	check(game.production_view.try_place(aim(refinery.position)),"Normal pipe second click")
	check(is_equal_approx(before-game.economy.gold,cost),"Paid oil sections charged exactly")
	var waited := 0.0
	while not p.oil.sites.is_empty() and waited < 600.0:
		await step(5.0)
		waited += 5.0
	check(p.oil.connected(p,well.id),"The Bulldozer connects the new local well to the refinery")
	check(p.oil.site_at(well.position).home_site_id == site,"New oil source belongs to active site")
	var made: int = game.fuel.fuel_made
	await step(35)
	check(game.fuel.fuel_made > made,"New connected crude produces Fuel "+site)

func run() -> void:
	check(Balance.load_workbook(),"Live workbook loads")
	for site: String in ["blue_north","blue_south","red_north","red_south"]:
		var templates: Array = ["normal","prepared"] if site.begins_with("blue") else ["prepared"]
		for template: String in templates:
			await open(site,template)
			source_check(site,template)
			print("GRANT: after pristine snapshot, 1000000 Gold, 100000 Fuel and normal construction dozers ",site," / ",template)
			game.economy.gold = 1000000
			game.economy.stockpiles.fuel = 100000
			await mineral_chain("gold",site)
			await mineral_chain("iron",site)
			await oil_chain(site)
			var rare_earth: Array = game.mining.deposits.filter(func(d): return d.resource == "rare_earth" and d.home_site_id == site)
			check(not rare_earth.is_empty(),"Active site's starting Rare Earth exists")
			if not rare_earth.is_empty(): await test_deposit(rare_earth[0],1)
			game.free()
			current_scene = null
			await process_frame
	Map.configure(false)
	DirAccess.make_dir_recursive_absolute("res://outputs/two-site-map")
	var file := FileAccess.open("res://outputs/two-site-map/world-chain-evidence.json",FileAccess.WRITE)
	file.store_string(JSON.stringify({"failures":failures,"case_count":6,"rare_earth":access_evidence},"  "))
	file.close()
	if failures == 0: print("PASS: all six starts use normal paid Gold/Iron/Steel/Rare-Earth/Chip/Oil/Fuel construction and production handlers")
	quit(0 if failures == 0 else 1)

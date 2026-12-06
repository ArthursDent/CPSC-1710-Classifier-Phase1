extends "res://tests/test_world_two_site_pair.gd"

# Decision 3 (user, 2026-11-25): physical services accept either friendly site's facility. A south squad
# retrains and rearms at a north Barracks and a south Bulldozer repairs and finishes north buildings;
# the unit's home pays, the Barracks' level applies, and the north economy is untouched.
const Training = preload("res://campaign/training.gd")

func spot_near(site: String, kind: String, from: Vector2) -> Vector2:
	for radius in range(40,260,10):
		for k in 24:
			var at: Vector2 = from+Vector2.from_angle(k*TAU/24.0)*radius
			if records()[site].production.placement_error(kind,at) == "": return at
	check(false,"No legal %s spot near %s" % [kind,from])
	return from

# A unit of `site`, made through the normal product path so it carries that home.
func make(site: String, product: String, at: Vector2) -> Dictionary:
	var viewed: String = game.registry.active
	game.registry.activate(game,site)
	var id: String = game.forces.add_controlled_product(product,at)
	game.registry.activate(game,viewed)
	check(id != "" and game.player_units()[id].home_site_id == site,"%s %s made" % [site,product])
	var unit: Dictionary = game.player_units()[id]
	unit.destination = null
	unit.route = PackedVector2Array()
	return unit

var rearm := {}

func barracks_checks(faction: String, S: Dictionary, N: Dictionary, squad: Dictionary, barracks: Dictionary) -> void:
	game.forces.research[faction].completed.specialist = true # Physical-service fixture, after research.
	var south: String = faction+"_south"
	var barracks_id: String = barracks.id
	game.select_unit(squad.id)
	check(game.registry.active == south,faction+" selecting the squad makes its home pay")
	check(Training.field_error(squad.id,game.forces,S.production,3.0,S.economy.gold) != "",faction+" Level 3 training refused at a Level 2 Barracks")
	check(Training.start_field(squad.id,game.forces,S.production,2.0,S.economy) == "",faction+" south squad retrains at the north Barracks")
	check(squad.training_barracks_id == barracks_id,faction+" training uses the north Barracks")
	var paid: float = 1000.0-S.economy.gold
	check(paid > 0.0 and N.economy.gold == 1000.0,faction+" south paid %dg; north untouched" % paid)
	# Rearm a second squad with Javelin there as well.
	rearm = make(south,"infantry",barracks.position+Vector2(-20,0))
	var before: float = S.economy.gold
	check(S.production.start_javelin_training(rearm.id,game.forces,S.economy) == "",faction+" south squad rearms at the north Barracks")
	check(S.economy.gold < before and N.economy.gold == 1000.0,faction+" south paid for Javelin")


func services_case(faction: String) -> void:
	var north := faction+"_north"
	var south := faction+"_south"
	await open(north,"prepared_pair")
	var N: Dictionary = records()[north]
	var S: Dictionary = records()[south]
	var center: Dictionary = building(north,"construction_center")
	var barracks_at := spot_near(north,"barracks",center.position)
	var barracks_id: String = N.production.add_building("barracks",barracks_at,true)
	var barracks: Dictionary = N.production.buildings[barracks_id]
	barracks["training_level"] = 2
	game.registry.refresh_buildings()
	N.economy.gold = 1000.0
	S.economy.gold = 1000.0
	S.economy.stockpiles.advanced_munitions = 5

	# Retraining at the other site's Barracks: south pays, the north Barracks' Level 2 applies.
	var squad := make(south,"infantry",barracks.position+Vector2(20,0))
	barracks_checks(faction,S,N,squad,barracks)
	# Repair: a damaged north building takes the nearer south Bulldozer; south pays.
	var dozer := make(south,"bulldozer",center.position+Vector2(0,30))
	center.hp = center.max_hp-100.0
	game.select_unit("")
	game.production_view.select(center.id)
	check(game.registry.active == north,faction+" selecting the Center views north")
	# North's own Bulldozers stand aside so the nearest friendly one is the south visitor.
	var own: Array = game.player_units().values().filter(func(u): return u.get("builder",false) and u.home_site_id == north)
	for u: Dictionary in own: u.builder = false
	game.production_view.send_repair()
	for u: Dictionary in own: u.builder = true
	check(dozer.get("repair_project","") == center.id,faction+" the south Bulldozer is sent to repair the north Center")
	var south_gold: float = S.economy.gold
	var north_gold: float = N.economy.gold
	await step(30)
	check(center.hp >= center.max_hp,faction+" north Center repaired: %d/%d" % [center.hp,center.max_hp])
	# Both sites earn the same income meanwhile (Gold Mines pay 0.5 g/s since 2026-11-30), so the payer gains less.
	check(S.economy.gold-south_gold < N.economy.gold-north_gold-1.0 and N.economy.gold >= north_gold,faction+" repair paid by south; north did not pay: south %.1f->%.1f north %.1f->%.1f" % [south_gold,S.economy.gold,north_gold,N.economy.gold])
	dozer.repair_project = ""

	# Construction help: an unattended north site gets the south Bulldozer and finishes.
	var site_at := spot_near(north,"barracks",center.position+Vector2(60,60))
	var site_id: String = N.production.add_building("barracks",site_at)
	game.registry.refresh_buildings()
	dozer.position = site_at+Vector2(0,20)
	await step(1)
	game.production_view.select(site_id)
	game.production_view.sync(0.0)
	check(game.production_view.repair_button.visible and game.production_view.repair_button.text == "Send Bulldozer",faction+" an unattended site offers Send Bulldozer")
	for u: Dictionary in own: u.builder = false
	game.production_view.send_repair()
	for u: Dictionary in own: u.builder = true
	check(dozer.get("build_queue",[]) == [site_id],faction+" the south Bulldozer queues the north site")
	await step(120)
	check(N.production.operational(site_id),faction+" the south Bulldozer finished the north Barracks")
	check(dozer.get("build_queue",[]).is_empty(),faction+" its queue moved on")

	# Training and rearm finish at the north Barracks while north is viewed.
	await step(60)
	check(float(squad.get("training",0.0)) > 0.0 and float(squad.get("training_remaining",0.0)) == 0.0,faction+" retraining completed")
	check(rearm.get("javelin",false),faction+" Javelin rearm completed")
	game.free()
	current_scene = null
	await process_frame

func run() -> void:
	check(Balance.load_workbook(),"Live workbook loads")
	for faction: String in ["blue","red"]:
		await services_case(faction)
	Map.configure(false)
	if failures == 0: print("PASS: either site's Barracks retrains and rearms, and either site's Bulldozer repairs and builds, paid by the unit's home")
	quit(0 if failures == 0 else 1)

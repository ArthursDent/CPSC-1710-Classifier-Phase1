extends SceneTree

# Drone Infantry: a squad stops to launch, cannot move while its drones are up, flies at most
# one ISR and one explosive drone, and the explosive drone is consumed on impact.
const Forces = preload("res://campaign/forces.gd")
const Production = preload("res://campaign/production.gd")
const Economy = preload("res://campaign/economy.gd")
var failures := 0

func check(ok: bool, message: String) -> void:
	if not ok:
		failures += 1
		printerr(message)

func _initialize() -> void:
	call_deferred("_run")

func run(f: Forces, seconds: float) -> void:
	var t := 0.0
	while t < seconds:
		f.step(0.25)
		t += 0.25

func _run() -> void:
	launch_sight_matches_refresh()
	vehicle_scout_rules()
	drone_research_rules()
	click_attack_strike()
	outpost_drone_stock()
	var f := Forces.new()
	f.theatre = true
	var at := Vector2(300,262)
	var squad := f.add_product("drone_infantry",at)
	var plain := f.add_product("infantry",at+Vector2(10,0))
	check(f._units[squad].has_drone and f._units[squad].drones.is_empty() and not f._units[squad].drone_active,"Drone Infantry carry drones but fly none at first")
	check(f.launch_error(plain,"isr") == "No drones","Other infantry cannot launch drones")

	# The squad has to be stopped to launch.
	f.submit_move(squad,at+Vector2(40,0))
	check(f.launch_error(squad,"isr") == "Stop the squad to launch" and f.launch_drone(squad,"isr") == "","A moving squad cannot launch")
	run(f,30.0)
	check(f._units[squad].destination == null,"The squad reached its position")
	var base: Vector2 = f._units[squad].position

	# One ISR and one explosive drone, never two of a kind.
	var isr := f.launch_drone(squad,"isr")
	var fpv := f.launch_drone(squad,"fpv")
	check(isr != "" and fpv != "" and f._units[isr].drone_role == "isr" and f._units[fpv].drone_role == "fpv","An ISR and an explosive drone launch")
	check(f.launch_drone(squad,"isr") == "" and f.launch_drone(squad,"fpv") == "" and f.launch_error(squad,"isr").contains("already up"),"A second drone of either type is refused")
	check(f.launch_drone(squad,"nonsense") == "","Unknown drone types are refused")

	# The squad holds position while drones are up (a Move recalls them first; checked below).
	check(f.held_by_drones(f._units[squad]),"The squad is held while its drones are up")

	# The drone is controllable: send the ISR drone out, and the sight it carries reveals an enemy.
	var far: Vector2 = base+Vector2(240,0)
	f.add_garrison("G",far+Vector2(10,0),60.0)
	check(f._units[squad].get("unarmed",false),"The squad itself has no weapon")
	check(not f._visible.has("G"),"The enemy is not seen from the squad")
	check(f.submit_move(isr,far),"The ISR drone takes a move order")
	run(f,20.0) # The ISR drone flies 12 units a second; its halved sight needs it close.
	check(f._visible.has("G"),"The ISR drone reveals the enemy")

	# The explosive drone strikes an observed enemy: damage, then it is lost.
	check(f.submit_attack(fpv,"G") == "","The explosive drone takes an attack order")
	var before: float = f._enemies.G.hp
	run(f,20.0)
	check(not f._units.has(fpv) and (not f._enemies.has("G") or f._enemies.G.hp < before),"The explosive drone strikes and is consumed")
	check(not f._units[squad].drones.has("fpv"),"The squad's explosive slot frees after the strike")

	# The squad is still held by the ISR drone; recall it and the squad is free.
	var again: String = f._units[squad].drones.get("fpv","")
	if again != "":
		f.recall_drone(again)
	# A Move recalls the squad's drones (playtest 2026-12-14); it waits for them, then sets off.
	check(f.submit_move(squad,base+Vector2(30,0)) and f._units[isr].mode == "returning","A Move recalls the ISR drone")
	check(not f.submit_move(isr,far) and f._units[isr].mode == "returning","A box-selected drone keeps returning to its moving squad")
	f.step(0.25)
	check(f._units[squad].position == base,"Still held while the ISR drone flies home")
	run(f,30.0)
	check(f._units[squad].drones.is_empty() and not f._units.has(isr),"Drones land back at the squad")
	check(f._units[squad].position.distance_to(base+Vector2(30,0)) < 2.0,"The squad then makes its move")

	# Flight time: a drone left alone returns by itself and lands.
	run(f,5.0)
	var timed := Forces.new()
	timed.theatre = true
	var s2 := timed.add_product("drone_infantry",at)
	var d2 := timed.launch_drone(s2,"fpv")
	run(timed,Forces.DRONE_ROLES.fpv.seconds+40.0)
	check(not timed._units.has(d2) and timed._units[s2].drones.is_empty(),"A drone out of flight time returns and lands")

	# A drone crosses district boundaries, turns back at its range limit and lands at the squad.
	var edge := Forces.new()
	edge.theatre = true
	var s4 := edge.add_product("drone_infantry",Vector2(300,520))
	var d4 := edge.launch_drone(s4,"isr")
	check(edge.submit_move(d4,Vector2(300,1000)),"A drone may be ordered into the next district")
	var farthest := 0.0
	var crossed := false
	for i in 400:
		edge.step(0.25)
		if not edge._units.has(d4):
			break
		var dp: Vector2 = edge._units[d4].position
		crossed = crossed or dp.y > 540.0
		farthest = maxf(farthest,dp.distance_to(Vector2(300,520)))
	check(crossed and farthest <= edge._units[s4].fire_range+15.0,"It crossed the boundary and stopped outbound at its range: %.0f" % farthest)
	run(edge,60.0)
	check(not edge._units.has(d4) and edge._units[s4].drones.is_empty(),"It returned and landed at the squad")

	# Losing the squad lands its drones.
	var s3 := timed.add_product("drone_infantry",at+Vector2(20,0))
	var d3 := timed.launch_drone(s3,"isr")
	timed._units.erase(s3)
	timed.step(0.25)
	check(not timed._units.has(d3),"Drones land when their squad is gone")

	var structures := Production.new()
	var building_id := structures.add_building("barracks",at+Vector2(30,0),true)
	var building_forces := Forces.new()
	building_forces.theatre = true
	building_forces.set_world_buildings(structures.buildings)
	var building_squad := building_forces.add_product("drone_infantry",at)
	var building_fpv := building_forces.launch_drone(building_squad,"fpv")
	check(building_forces.submit_attack(building_fpv,building_id) == "",
		"An explosive drone can target a building")
	run(building_forces,2.0)
	check(not building_forces._units.has(building_fpv) and structures.buildings[building_id].hp < structures.buildings[building_id].max_hp,
		"The explosive drone deals medium-armor-adjusted damage to a building")

	if failures == 0:
		print("PASS: Drone Infantry launch, hold, one ISR and one explosive drone, strike and landing")
	quit(1 if failures > 0 else 0)

func outpost_drone_stock() -> void:
	var f := Forces.new()
	var bank := Economy.new()
	bank.stockpiles.uas_small_attack = 9
	bank.stockpiles.uas_small_isr = 9
	f.drone_economy = bank
	var outpost := Production.new()
	outpost.outpost = true
	f.site_productions["blue_north"] = outpost
	f.site_economies["blue_north"] = bank
	var at := Vector2(300,262)
	var id := f.add_product("drone_infantry",at)
	var squad: Dictionary = f._units[id]
	squad["home_site_id"] = "blue_north"
	var depot: Dictionary = outpost.buildings[outpost.add_building("logistics_center",at+Vector2(20,0),true)]
	depot["home_site_id"] = "blue_north"
	f.set_world_buildings(outpost.buildings)
	check(f.drone_stock_count(squad,"uas_small_attack") == 0 and f.launch_drone(id,"fpv") == "",
		"Forward Drone Infantry cannot launch from shared faction UAV stock")
	depot.local_freight = {"uas_small_attack":1,"uas_small_isr":1}
	check(f.launch_drone(id,"fpv") != "" and f.launch_drone(id,"isr") != "",
		"Forward Drone Infantry launches from the local Logistics Center")
	check(depot.local_freight == {"uas_small_attack":0,"uas_small_isr":0} and bank.stockpiles.uas_small_attack == 9 and bank.stockpiles.uas_small_isr == 9,
		"Launching at the outpost consumes only local UAV inventory")
	f.recall_drone(squad.drones.isr)
	run(f,1.0)
	check(depot.local_freight.uas_small_isr == 1 and bank.stockpiles.uas_small_isr == 9,
		"Recovered UAVs replenish the outpost stock instead of the faction stockpile")

# A player attack order on a Drone Infantry squad stops it, launches its attack drone and sends that at the target.
# A launch updates sight for the new drone only; with nothing moved, that must match a full refresh.
func launch_sight_matches_refresh() -> void:
	var f := Forces.new()
	f.theatre = true
	var at := Vector2(300,262)
	var squad := f.add_product("drone_infantry",at)
	f._units[squad].sight = 1.0 # Only the drone (sight 57.5) can add sightings.
	for i in 20: f.add_garrison("G%d" % i,at+Vector2(20.0*(i+1),5.0),60.0)
	f._update_observations()
	var before := f._visible.size()
	f.launch_drone(squad,"isr")
	var launched := f._visible.keys()
	launched.sort()
	f._update_observations()
	var full := f._visible.keys()
	full.sort()
	check(launched == full and full.size() > before,"A blue launch sees at once, as a full refresh would (%d -> %d)" % [before,full.size()])
	var foe := f.add_product("drone_infantry",at+Vector2(30,0))
	f._enemies[foe] = f._units[foe]
	f._units.erase(foe)
	f._update_observations()
	var red_drone := f.launch_drone(foe,"isr")
	var seen := f._visible.has(red_drone)
	f._update_observations()
	check(red_drone != "" and seen == f._visible.has(red_drone) and seen,"A red launch is seen at once, as a full refresh would")

func click_attack_strike() -> void:
	var f := Forces.new()
	f.theatre = true
	var at := Vector2(300,262)
	var squad := f.add_product("drone_infantry",at)
	f.add_garrison("G",at+Vector2(30,0),60.0)
	f._update_observations()
	check(f._visible.has("G"),"Strike setup: the squad sees the target")
	check(f.submit_attack(squad,"G").ends_with("has no weapon"),"The squad itself still has no rifle order")
	f.submit_move(squad,at+Vector2(0,40))
	f.step(0.25)
	check(f._units[squad].destination != null,"Strike setup: the squad is moving")
	check(f.drone_strike(squad,"G"),"An attack order on a moving drone squad is handled")
	var fpv: String = f._units[squad].drones.get("fpv","")
	check(f._units[squad].destination == null,"The squad stops")
	check(fpv != "" and f._units[fpv].get("target","") == "G","The attack drone launches and goes for the target")
	check(f.drone_strike(squad,"G") and f._units[squad].drones.fpv == fpv,"A second order retasks the drone already up")
	check(not f.drone_strike(squad,"nothing"),"An unseen target is refused")
	# Standing attack (playtest 2026-12-14): while its ISR drone sees the target, the next FPV follows the last.
	f._enemies.G.hp = 1.0e6
	f._enemies.G.max_hp = 1.0e6
	var isr := f.launch_drone(squad,"isr")
	f._units[isr].position = f._enemies.G.position
	var launched := {fpv:true}
	for i in 160:
		f.step(0.25)
		var up: String = f._units[squad].drones.get("fpv","")
		if up != "": launched[up] = true
	check(launched.size() >= 3 and f._units[squad].get("fpv_attack","") == "G","FPVs keep launching at the target while the ISR drone watches it (%d)" % launched.size())
	f.recall_drone(isr)
	for i in 120: f.step(0.25)
	check(not f._units[squad].drones.has("fpv"),"No new FPV once the ISR drone is down")
	f.submit_stop(squad)
	check(not f._units[squad].has("fpv_attack"),"Stop ends the standing attack")

func vehicle_scout_rules() -> void:
	var Research = preload("res://campaign/research.gd")
	var research = Research.new()
	check(research.select("vehicle_scout").contains("Woodland"),"Vehicle scout needs Woodland Mobility")
	research.completed.woodland_mobility = true
	check(research.select("vehicle_scout").contains("500 combat"),"Vehicle scout needs tier-two combat score")
	research.combat_score = 500
	check(research.select("vehicle_scout") == "","Vehicle scout starts after both gates")
	research.step(90,1)
	check(research.has("vehicle_scout"),"Vehicle scout completes at 90 RP")
	for product: String in ["bradley","abrams"]:
		for side: String in ["blue","red"]:
			var f := Forces.new()
			f.theatre = true
			f.controlled_side = side
			var bank := Economy.new()
			bank.stockpiles.uas_small_isr = 1
			if side == "blue": f.drone_economy = bank
			else: f.red_drone_economy = bank
			var at := Vector2(400,260)
			var id: String = f.add_product(product,at) if side == "blue" else f.add_enemy_product(product,at)
			var roster: Dictionary = f._units if side == "blue" else f._enemies
			var vehicle: Dictionary = roster[id]
			check(not f.can_operate_drones(vehicle) and f.launch_error(id,"isr").begins_with("Research"),"Unresearched "+side+" "+product+" cannot launch")
			f.research[side].completed.vehicle_scout = true
			check(f.can_operate_drones(vehicle) and not vehicle.get("unarmed",false),"Research enables existing armed "+product)
			check(f.launch_drone(id,"fpv") == "" and f.launch_drone(id,"isr","medium") == "","Vehicle scout is small ISR only")
			vehicle.destination = at+Vector2(10,0)
			check(f.launch_error(id,"isr") == "Stop the squad to launch","Moving scout vehicle cannot launch")
			vehicle.destination = null
			var drone: String = f.launch_drone(id,"isr")
			check(drone != "" and bank.stockpiles.uas_small_isr == 0 and roster[drone].operator == id,"Vehicle scout launch spends stock and links its operator")
			check(roster[drone].mission_range == f.drone_spec("isr").range and roster[drone].time_left == f.drone_spec("isr").seconds,"Vehicle scout reuses small ISR range/endurance")
			check(f.launch_drone(id,"isr") == "" and not f.submit_move(id,at+Vector2(10,0)),"One scout per formation; operating vehicle holds")
			check(f.submit_move(drone,at+Vector2(20,0)),"Vehicle ISR accepts its own scout movement order")
			f.step(1)
			check(roster[drone].position.distance_to(at) > 0 and vehicle.position == at,"ISR flies ahead while its vehicle holds")
			f.submit_move(drone,at+Vector2(200,0))
			run(f,35)
			var contact: String = f.add_enemy_product("technical",at+Vector2(202,0)) if side == "blue" else f.add_product("technical",at+Vector2(202,0))
			var foes: Dictionary = f._enemies if side == "blue" else f._units
			check(not f._can_see(vehicle,foes[contact]) and (f._visible.has(contact) if side == "blue" else f.red_sees(foes[contact])),"Vehicle scout shares contacts beyond its vehicle's own sight")
			foes.erase(contact)
			check(f.recall_drone(drone),"Vehicle ISR accepts recall")
			run(f,40)
			check(not roster.has(drone) and vehicle.drones.is_empty() and bank.stockpiles.uas_small_isr == 1,"Vehicle scout recovery clears link and returns stock")
			check(f.submit_move(id,at+Vector2(10,0)),"Vehicle resumes movement after recovery")
			vehicle.destination = null
			vehicle.route = PackedVector2Array()
			drone = f.launch_drone(id,"isr")
			f._shoot_down_drone(roster[drone],roster,roster)
			check(vehicle.drones.is_empty() and bank.stockpiles.uas_small_isr == 0,"Lost vehicle ISR clears link without refund")
			check(f.launch_error(id,"isr").begins_with("No Small"),"Lost scout needs replacement stock")
			bank.stockpiles.uas_small_isr = 1
			drone = f.launch_drone(id,"isr")
			roster[drone].time_left = 0
			f._step_drones(0.1)
			f._step_drones(0.1)
			check(not roster.has(drone) and bank.stockpiles.uas_small_isr == 1,"Battery timeout returns the scout at its vehicle")
			var unsupported: String = f.add_product("bmp2",at+Vector2(20,0)) if side == "blue" else f.add_enemy_product("bmp2",at+Vector2(20,0))
			check(not f.can_operate_drones(roster[unsupported]) and f.launch_drone(unsupported,"isr") == "","Scout upgrade excludes other vehicle classes")

# Drone research branch (planning/drone-research-decisions.md).
func drone_research_rules() -> void:
	var f := Forces.new()
	f.theatre = true
	var at := Vector2(300,262)
	var squad := f.add_product("drone_infantry",at)
	var second := f.add_product("drone_infantry",at+Vector2(30,0))
	var done: Dictionary = f.research.blue.completed

	check(f.launch_drone(squad,"fiber") == "","Fiber FPV needs its research")
	for id: String in ["yoyo","eyes","ground_control","fiber_fpv","thermobaric","radio_relay"]: done[id] = true
	var one := f.launch_drone(squad,"isr")
	var two := f.launch_drone(squad,"isr")
	check(one != "" and two != "" and f.launch_drone(squad,"isr") == "","Eyes Everywhere keeps exactly two ISR drones up")
	var fiber := f.launch_drone(squad,"fiber")
	check(fiber != "" and f._units[fiber].fiber and is_equal_approx(f._units[fiber].mission_range,300.0*0.75),"Fiber FPV launches with shorter range")
	check(f._units[fiber].thermobaric,"Small attack drones carry the thermobaric charge")

	check(f.submit_move(squad,at+Vector2(0,60)),"Ground Control lets the operator move with drones up")
	var from: Vector2 = f._units[squad].position
	f._advance(f._units[squad],1.0)
	var slow: float = f._units[squad].position.distance_to(from)
	var drones: Dictionary = f._units[squad].drones
	f._units[squad].drones = {}
	from = f._units[squad].position
	f._advance(f._units[squad],1.0)
	check(slow > 0.0 and absf(slow*2.0-f._units[squad].position.distance_to(from)) < 0.5,"It moves at half speed")
	f._units[squad].drones = drones
	f._units[squad].destination = null

	# Radio relay: past normal range an attack drone stays out only near a friendly ISR drone.
	var fpv := f.launch_drone(second,"fpv")
	f._units[fpv].position = f._units[second].position+Vector2(400,0)
	check(Forces.DroneTech.out_of_range(f,f._units[fpv],f._units[second],f._units),"Beyond range without a relay")
	f._units[one].position = f._units[fpv].position
	check(not Forces.DroneTech.out_of_range(f,f._units[fpv],f._units[second],f._units),"An ISR drone relays it")
	f.lose_drone(fpv)
	f.lose_drone(one)
	check(not f._units[squad].drones.has("isr") and f._units[squad].drones.has("isr2"),"Losing a drone frees only its own slot")

	# Yo-Yo: a searching ISR drone nearly out of time is relieved by the other squad.
	check(f.start_search(two,Rect2(at-Vector2(40,40),Vector2(80,80))) == "","Second ISR searches")
	f._units[two].time_left = 10.0
	Forces.DroneTech.relieve(f)
	var relief: String = f._units[second].drones.get("isr","")
	check(relief != "" and f._units[relief].has("search"),"Another stopped drone unit takes over the area")

	# Airborne jammer and marsupial from a large UAS Team's ISR drone.
	var team := f.add_product("uas_team_large",at+Vector2(60,0))
	var carrier := f.launch_drone(team,"isr","large")
	check(Forces.DroneTech.drop(f,carrier,"jammer") == "Research Airborne Jammer","Jammer needs research")
	done["air_jammer"] = true
	done["marsupial"] = true
	var before: int = f._units.size()
	check(Forces.DroneTech.drop(f,carrier,"marsupial") == "" and f._units.size() == before+2 and f._units[team].drones.size() == 3,"Marsupial releases two attack drones")
	check(Forces.DroneTech.drop(f,carrier,"marsupial") != "","Once per flight")
	check(Forces.DroneTech.drop(f,carrier,"jammer") == "","Jammer drops")
	var jammers: Array = f._units.values().filter(func(u): return u.drone_role == "jammer")
	check(jammers.size() == 1 and not f.submit_move(jammers[0].id,at) and not f.recall_drone(jammers[0].id),"The jammer hovers where dropped")

	# The jammer shoots down hostile small drones, except fiber ones; GPS hardening resists a quarter of shots.
	var jammer: Dictionary = jammers[0]
	var foe := f.add_product("drone_infantry",at+Vector2(70,0))
	f._enemies[foe] = f._units[foe]
	f._units.erase(foe)
	f.research.red.completed["fiber_fpv"] = true
	var wire := f.launch_drone(foe,"fiber")
	f._enemies[wire].position = jammer.position
	f._step_electronic_warfare(2.0)
	check(f._enemies.has(wire),"Fiber drones ignore electronic warfare")
	f.lose_drone(wire)
	f.research.red.completed["gps_hardened"] = true
	var survived := 0
	for i in 200:
		var target := f.launch_drone(foe,"fpv")
		f._enemies[target].position = jammer.position
		f._step_electronic_warfare(2.0)
		if f._enemies.has(target):
			survived += 1
			f.lose_drone(target)
	check(survived > 25 and survived < 75,"GPS hardening resists about a quarter of shots (%d/200)" % survived)
	f._step_drones(31.0)
	check(not f._units.has(jammer.id),"The jammer expires after 30 seconds")

	# Thermals: infantry in woodland, seen by an ISR drone within half its sight.
	var woods := Vector2.INF
	for x in range(0,2000,5):
		for y in range(0,2000,20):
			if f._terrain(Vector2(x,y)) == "Woods":
				woods = Vector2(x,y)
				break
		if woods != Vector2.INF: break
	var eye: Dictionary = f._units[two]
	eye.position = woods+Vector2(eye.sight*0.3,0)
	var hidden := {"id":"T","kind":"rifle","position":woods}
	var far_off: float = pow(eye.sight*0.3,2)
	check(woods != Vector2.INF and not f._attached_sees(eye,hidden,far_off,true,eye.sight),"Woods hide infantry from ISR")
	done["thermals"] = true
	check(f._attached_sees(eye,hidden,far_off,true,eye.sight) and not f._attached_sees(eye,hidden,pow(eye.sight*0.7,2),true,eye.sight),"Thermals see them inside half sight")

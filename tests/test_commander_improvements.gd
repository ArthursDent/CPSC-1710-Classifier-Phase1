extends SceneTree

# Focused tests for scripted commander improvements #1-#6:
# 1. Ablation flags & save/restore
# 2. Active defense (cross-outpost shifting + home-threat wave recall)
# 3. Relaxed attack gates (quiet-lane release, home-core counter-punch, odds bypass on attack_wait)
# 4. Tempo-gated opening miners + second producer on gold float & full queue
# 5. Strategy-amplifying Hard boosts (woods routing for drone operators, air target retention)
# 6. Original/Two-site CC-perimeter posture + immediate use of start_4 air/drone assets
const Fronts = preload("res://campaign/commander/fronts_commander.gd")
const DifficultyStrategy = preload("res://campaign/commander/difficulty_strategy.gd")
const Data = preload("res://campaign/production_data.gd")
var failures := 0

func check(ok: bool, message: String) -> void:
	if not ok:
		failures += 1
		printerr("FAIL: "+message)

func _initialize() -> void:
	call_deferred("_run")

func _unit(id: String, product: String, pos: Vector2, hp := 300.0, extra := {}) -> Dictionary:
	var u := {
		"id":id,"product":product,"kind":"rifle" if product in ["infantry","drone_infantry"] else product,
		"role":"builder" if product == "bulldozer" else ("artillery" if product == "artillery_105" else "combat"),
		"position":pos,"hp":hp,"max_hp":hp,"moving":false,"order":{},
		"aircraft":product in ["apache","f18","chinook"],"has_drone":product in ["drone_infantry","uas_team_medium"],
		"drones":{},"ammo":{"hellfire":8,"bombs":4},"landed":false,"cargo_load":0.0,"capacity":0,
		"fire_range":60.0,"sight":100.0,"uav_launch_errors":{},
	}
	u.merge(extra,true)
	return u

func _base_obs(units: Array, extra := {}) -> Dictionary:
	var obs := {
		"side":"red","time":200.0,"home":Vector2(1500,720),
		"objectives":[{"id":"outpost:blue_north","position":Vector2(900,300),"works":[]},
			{"id":"outpost:blue_south","position":Vector2(900,1140),"works":[]}],
		"outposts":[{"id":"red_north","owner":"red"},{"id":"red_south","owner":"red"},
			{"id":"blue_north","owner":"blue"},{"id":"blue_south","owner":"blue"}],
		"holds":[{"id":"hold:red_north","position":Vector2(1500,300)},
			{"id":"hold:red_south","position":Vector2(1500,1140)}],
		"reports":[],"contacts":[],
		"waypoints":{"pickup":Vector2(1500,720),"flank_landing":Vector2(950,200),"enemy_hub":Vector2(300,720)},
		"own":{
			"units":units,
			"sites":[{"id":"hold:red_north:0","position":Vector2(1500,300),"state":"built","eligible":true,"works":["bunker"]},
				{"id":"hold:red_south:0","position":Vector2(1500,1140),"state":"built","eligible":true,"works":["bunker"]}],
			"economy":{
				"gold":200.0,"stockpiles":{"fuel":100,"steel":50,Data.uav_stock_key("small","attack"):10,Data.uav_stock_key("small","isr"):10},
				"mining":{"miners_bought":2,"miner_prices":[60.0,80.0,150.0]},
				"buildings":[{"id":"B1","kind":"barracks","build_remaining":0.0,"hp":500.0,"queue":[]},
					{"id":"B2","kind":"gold_mine","build_remaining":0.0,"hp":500.0,"queue":[]},
					{"id":"B3","kind":"vehicle_factory","build_remaining":0.0,"hp":500.0,"queue":[]}],
				"structures":[],"production_limits":[],"uav_factories":[],"trade":{"embassy":false,"suppliers":[],"idle_trucks":0},
				"catalogue":[],"population":{"available":100.0},
			},
		},
	}
	obs.merge(extra,true)
	return obs

func _recovery_obs(side := "red") -> Dictionary:
	var held := "hold:"+side+"_north"
	var enemy := "blue" if side == "red" else "red"
	var units := [_unit("G1","infantry",Vector2(1500,300)),_unit("G2","infantry",Vector2(1500,300))]
	for i in range(6): units.append(_unit("I%d" % i,"infantry",Vector2(1500,300)))
	var obs := _base_obs(units,{"side":side,"time":1000.0,"home":Vector2(1500,300),"win_rule":"outposts",
		"holds":[{"id":held,"position":Vector2(1500,300)}],
		"objectives":[{"id":"outpost:"+enemy+"_north","position":Vector2(900,300),"works":[]},
			{"id":"outpost:"+side+"_south","position":Vector2(1500,1140),"works":[]}],
		# Live observations give outposts a position; Orders.resolve reads it (contact bounding, 2026-12-14).
		"outposts":[{"id":"outpost:"+side+"_north","owner":side,"position":Vector2(1500,300)},{"id":"outpost:"+side+"_south","owner":enemy,"position":Vector2(1500,1140)}],
	})
	obs.own.sites = [{"id":held+":0","position":Vector2(1500,300),"state":"built","eligible":true,"works":["bunker"]}]
	return obs

func _recovery_checks() -> void:
	for side: String in ["red","blue"]:
		var brain = Fronts.provider_for("infantry_rush","hard")
		var obs := _recovery_obs(side)
		var held: String = obs.holds[0].id
		brain.defenders = {"G1":held+":0"}
		brain.posts = {"G2":held}
		var decision: Dictionary = brain.decide(obs,{"orders":[],"unavailable":[]},{"events":[]})
		var attacks: Array = decision.orders.filter(func(o): return o.type == "attack_objective")
		check(not attacks.is_empty() and attacks.all(func(o): return o.target == "outpost:"+side+"_south"),"Hard %s launches a ready wave at its lost home outpost" % side)
		check(brain._hold_strength(obs.holds[0],obs,true) >= brain._hold_need(obs.holds[0],obs),"Recovery retains the surviving post's defence")
		check(not brain.wave.has("G1") and not brain.wave.has("G2"),"Recovery does not take the existing bunker and post guards")
		check(obs.objectives[0].id != "outpost:"+side+"_south","Recovery does not mutate the caller's observation")
		var restored = Fronts.provider_for("infantry_rush","hard")
		restored.restore_tactics(brain.export_tactics())
		var recall: Array = restored._lifecycle(obs)
		check(restored.phase == "attacking" and recall.is_empty() and restored.counters.home_recalls == 0,"Restored recovery wave is not recalled just because one outpost is lost")
		obs.reports = []
		for i in range(3): obs.reports.append({"id":"E%d" % i,"type":"unit","kind":"rifle","position":Vector2(1500,300),"hp_fraction":1.0,"age":0.0})
		obs.contacts = obs.reports.map(func(r): return r.id)
		recall = restored._lifecycle(obs)
		check(restored.phase == "massing" and recall.any(func(o): return o.target == held),"Critical threat still recalls a recovery wave to the surviving post")

	# Readiness alone cannot bypass a weak post, an active threat, or a recently broken attack.
	for reason: String in ["weak_post","threat","not_quiet"]:
		var brain = Fronts.provider_for("infantry_rush","hard")
		var obs := _recovery_obs()
		brain.defenders = {"G1":"hold:red_north:0"}
		brain.posts = {"G2":"hold:red_north"}
		if reason == "weak_post":
			obs.home = Vector2(1500,500)
			for unit: Dictionary in obs.own.units:
				if unit.id != "G1": unit.position = obs.home
		elif reason == "threat":
			obs.reports = [{"id":"E1","type":"unit","kind":"rifle","position":Vector2(1500,300),"hp_fraction":1.0,"age":0.0}]
			obs.contacts = ["E1"]
		else:
			brain.threats = {"hold:red_north":{"peak":3.0,"peak_at":990.0,"last_seen":990.0}}
		var decision: Dictionary = brain.decide(obs,{"orders":[],"unavailable":[]},{"events":[]})
		check(not decision.orders.any(func(o): return o.type == "attack_objective") and brain.lifecycle.readiness.blockers.has("defend_first"),"Recovery respects %s instead of bypassing defence through a counter-attack" % reason)

	var ordinary = Fronts.provider_for("infantry_rush","hard")
	var obs := _recovery_obs()
	var preparing = Fronts.provider_for("infantry_rush","hard")
	preparing.defenders = {"G1":"hold:red_north:0"}
	preparing.posts = {"G2":"hold:red_north"}
	preparing.phase = "massing"
	preparing.personality.weak_lane = true
	preparing.prep = {"target":"outpost:blue_north","escort":["I0"],"spotter":""}
	obs.own.units[2].position = Vector2(900,300)
	var recovery_decision: Dictionary = preparing.decide(obs,{"orders":[],"unavailable":[]},{"events":[]})
	check(preparing.prep.is_empty() and preparing.counters.prep_aborted == 1 and preparing._wave_target == "outpost:red_south","Recovery overrides weak-lane sorting and cancels preparation at an enemy outpost")
	check(recovery_decision.orders.any(func(o): return o.type == "withdraw" and o.units.has("I0")),"Cancelled preparation recalls its forward escort")
	obs = _recovery_obs()
	ordinary.phase = "attacking"
	ordinary.wave = ["I0","I1"]
	ordinary._wave_target = obs.objectives[0].id
	check(not ordinary._lifecycle(obs).is_empty() and ordinary.phase == "massing","An ordinary enemy-outpost wave still recalls when a home outpost is lost")
	var medium = Fronts.provider_for("infantry_rush","medium")
	var decision: Dictionary = medium.decide(_recovery_obs(),{"orders":[],"unavailable":[]},{"events":[]})
	check(decision.orders.any(func(o): return o.type == "attack_objective" and o.target == "outpost:blue_north"),"Medium retains its existing target selection")

func _run() -> void:
	_recovery_checks()
	# 1. Ablation flags parsing, overrides, and tactics export/restore round-trip.
	var parsed := Fronts.parse_flags("active_defense=0, tempo_economy=false, relaxed_gates=1")
	check(parsed.get("active_defense") == false and parsed.get("tempo_economy") == false and parsed.get("relaxed_gates") == true,"parse_flags parses booleans")
	var brain = Fronts.provider_for("armor","hard","active_defense=0")
	check(brain is DifficultyStrategy,"provider_for hard returns DifficultyStrategy")
	check(brain.flags.active_defense == false and brain.flags.relaxed_gates == true,"ablation flag override applied")
	var snap: Dictionary = brain.export_tactics()
	var restored = Fronts.provider_for("armor","hard")
	restored.restore_tactics(snap)
	check(restored.flags.active_defense == false,"restore_tactics preserves ablation flags")

	# 2. Active defense: cross-outpost reinforcement + home-threat wave recall.
	var ad = Fronts.provider_for("armor","hard")
	var u1 := _unit("R1","infantry",Vector2(1500,300),300.0)
	var u2 := _unit("R2","infantry",Vector2(1500,1140),300.0)
	var u3 := _unit("R3","infantry",Vector2(1500,1140),300.0)
	var u4 := _unit("R4","technical",Vector2(1500,1140),300.0)
	ad.posts = {"R1":"hold:red_north","R2":"hold:red_south","R3":"hold:red_south","R4":"hold:red_south"}
	var obs_shift := _base_obs([u1,u2,u3,u4],{
		"reports":[{"id":"E1","type":"unit","kind":"rifle","position":Vector2(1480,300),"hp_fraction":1.0,"age":0.0},
			{"id":"E2","type":"unit","kind":"rifle","position":Vector2(1485,305),"hp_fraction":1.0,"age":0.0},
			{"id":"E3","type":"unit","kind":"rifle","position":Vector2(1490,295),"hp_fraction":1.0,"age":0.0}],
		"contacts":["E1","E2","E3"],
	})
	var shift_orders: Array = ad._post(obs_shift)
	check(ad.counters.posts_shifted >= 1 and shift_orders.any(func(o): return o.target == "hold:red_north"),"active_defense shifts surplus troops from quiet south to threatened north")

	# Home-threat wave recall while wave is far from target.
	var ad2 = Fronts.provider_for("armor","hard")
	var w1 := _unit("W1","infantry",Vector2(1250,300),300.0)
	var w2 := _unit("W2","technical",Vector2(1240,300),300.0)
	ad2.phase = "attacking"
	ad2.wave = ["W1","W2"]
	ad2._wave_target = "outpost:blue_north"
	var obs_recall := _base_obs([w1,w2],{
		"reports":[{"id":"E1","type":"unit","kind":"rifle","position":Vector2(1490,300),"hp_fraction":1.0,"age":0.0},
			{"id":"E2","type":"unit","kind":"rifle","position":Vector2(1495,300),"hp_fraction":1.0,"age":0.0},
			{"id":"E3","type":"unit","kind":"rifle","position":Vector2(1505,300),"hp_fraction":1.0,"age":0.0}],
		"contacts":["E1","E2","E3"],
	})
	var recall_orders: Array = ad2._lifecycle(obs_recall)
	check(ad2.counters.home_recalls == 1 and ad2.phase == "massing" and recall_orders.any(func(o): return o.target == "hold:red_north"),"active_defense recalls attacking wave on critical home threat")

	# 3. Relaxed gates: quiet-lane release + home-core counter-punch + odds bypass.
	var rg = Fronts.provider_for("armor","hard")
	rg.defenders = {"D1":"hold:red_north:0"}
	var d1 := _unit("D1","infantry",Vector2(1500,300),300.0)
	var p1 := _unit("P1","infantry",Vector2(1500,300),300.0)
	var p2 := _unit("P2","technical",Vector2(1500,300),300.0)
	var p3 := _unit("P3","technical",Vector2(1500,300),300.0)
	rg.posts = {"P1":"hold:red_north","P2":"hold:red_north","P3":"hold:red_north"}
	rg._post(_base_obs([d1,p1,p2,p3],{"time":300.0}))
	check(rg.counters.posts_released >= 1,"relaxed_gates releases surplus posted units from quiet fortified outpost")

	# Home-core counter-punch joins broken lane attack.
	var cp = Fronts.provider_for("armor","hard")
	cp.phase = "massing"
	cp.threats = {"hold:red_north":{"peak":3.0,"peak_at":180.0,"last_seen":185.0}}
	cp.defenders = {"D1":"hold:red_north:0"}
	var lane_u := _unit("L1","infantry",Vector2(1500,300),300.0)
	var home_u := _unit("H1","abrams",Vector2(1500,720),400.0)
	cp.posts = {"L1":"hold:red_north"}
	var counter_orders: Array = cp._counter(_base_obs([d1,lane_u,home_u],{"time":200.0}))
	check(not counter_orders.is_empty() and counter_orders[0].units.has("H1"),"home-core units join lane counter-punch")

	# 4. Tempo-gated opening miners + second producer on gold float & full queue.
	var rush = Fronts.provider_for("infantry_rush","hard")
	var obs_open := _base_obs([_unit("I1","infantry",Vector2(1500,720),300.0)],{})
	obs_open.own.economy.mining.miners_bought = 0
	check(not rush._opening_miners(obs_open),"tempo_economy skips opening-miner freeze for infantry_rush")
	var rush_ab = Fronts.provider_for("infantry_rush","hard","tempo_economy=0")
	check(rush_ab._opening_miners(obs_open),"disabling tempo_economy restores opening-miner freeze")

	var eco = Fronts.provider_for("infantry_rush","hard")
	eco.posture = {"secure":true,"threatened":false,"quiet":true}
	var dozer := _unit("DZ1","bulldozer",Vector2(1500,720),200.0)
	var obs_prod := _base_obs([dozer],{})
	obs_prod.own.economy.gold = 900.0
	obs_prod.own.economy.production_limits = [{"kind":"barracks","slots":0,"operational":true,"local":false,"materials":{}}]
	obs_prod.own.economy.structures = [{"kind":"barracks","cost":200.0,"error":"","position":Vector2(1540,720)}]
	var prod_orders: Array = eco._structures(obs_prod,[900.0],[])
	check(eco.counters.second_producers == 1 and prod_orders.size() == 1 and prod_orders[0].kind == "barracks","tempo_economy orders second barracks on gold float + full queue")

	# 5. Strategy boosts: drone operator gets route=woods on Hard.
	var dr = Fronts.provider_for("drone_raid","hard")
	var op := _unit("OP1","drone_infantry",Vector2(1500,720),200.0)
	var obs_dr := _base_obs([op],{})
	obs_dr.own.economy.stockpiles[Data.uav_stock_key("small","isr")] = 0 # Force launch_line move via _drones
	var dec: Dictionary = dr.decide(obs_dr,{"orders":[],"unavailable":[]},{"events":[]})
	var move_ops: Array = dec.orders.filter(func(o): return o.get("units",[]).has("OP1") and o.type == "defend_position")
	check(move_ops.is_empty() or move_ops[0].get("route","") == "woods","Hard strategy_boosts routes drone operator via woods")

	# 6. Original / Two-site CC-perimeter posture + immediate start_4 air/drone use.
	var cc = Fronts.provider_for("infantry_rush","hard")
	var obs_cc := _base_obs([_unit("C1","infantry",Vector2(1500,720),300.0),_unit("A1","apache",Vector2(1500,720),250.0)],{
		"outposts":[],"holds":[],
		"objectives":[{"id":"enemy_base","position":Vector2(200,320),"works":[]}],
		"reports":[{"id":"E1","type":"unit","kind":"rifle","position":Vector2(1480,720),"hp_fraction":1.0,"age":0.0},
			{"id":"E2","type":"unit","kind":"rifle","position":Vector2(1490,725),"hp_fraction":1.0,"age":0.0}],
		"contacts":["E1","E2"],
	})
	cc._watch(obs_cc)
	check(cc.posture.threatened and cc.threats.has("home"),"multi_map_starts tracks CC-perimeter threat on non-outpost maps")
	var by_id := {}
	for u: Dictionary in obs_cc.own.units: by_id[u.id] = u
	var air_orders: Array = cc._air(obs_cc,by_id,{},[])
	check(air_orders.any(func(o): return o.get("units",[]).has("A1")),"multi_map_starts commands start_4 Apache on non-air personality")

	# Hard on Two-site stops saving for an unaffordable gap (bmp2) after SAVE_TIMEOUT s without a mix purchase.
	var saver = Fronts.provider_for("armor","hard")
	saver._cc_map = true
	saver._two_site_map = true
	var counts := {"infantry":1}
	var legal := {"infantry":50.0}
	var waiting := {"bmp2":"gold"}
	saver.last_mix_buy = 0.0
	saver._save_now = 30.0
	check(saver._gap(counts,legal,waiting) == "bmp2","Hard keeps saving for bmp2 before the timeout")
	saver._save_now = 60.0
	check(saver._gap(counts,legal,waiting) == "infantry" and saver.last_mix_buy == 60.0,"Hard buys affordable infantry once the save stalls and resets last_mix_buy immediately")
	check(saver._gap(counts,legal,waiting) == "bmp2","Second build slot in the same stalled decision returns to saving")
	saver._two_site_map = false
	saver.last_mix_buy = 0.0
	check(saver._gap(counts,legal,waiting) == "bmp2","Original CC maps without capture_points keep saving")
	saver._two_site_map = true
	saver._cc_map = false
	check(saver._gap(counts,legal,waiting) == "bmp2","Outpost maps (Fronts) keep the old save")
	saver._cc_map = true
	saver.last_mix_buy = 60.0
	check(not saver._stalled(100.0) and saver._stalled(120.0),"Stall resets after a mix purchase")
	# Full _builds() call buys at most 1 filler per stalled decision instead of draining all build slots.
	var stall_obs := _base_obs([_unit("M1","miner",Vector2(1500,720),100.0),_unit("M2","miner",Vector2(1500,720),100.0),_unit("M3","miner",Vector2(1500,720),100.0),_unit("R1","infantry",Vector2(1500,720),300.0)],{"time":120.0})
	stall_obs.own.economy.gold = 300.0
	stall_obs.own.economy.production_limits = [{"kind":"barracks","slots":5,"operational":true,"local":false,"materials":{}}]
	var stall_actions := {"orders":[{"type":"build_unit","products":[{"product":"infantry","cost":{"gold":50.0}}]}],"unavailable":[{"type":"build_unit","product":"bmp2","reason":"Needs 350g"}]}
	saver.last_mix_buy = 0.0
	saver._save_now = 120.0
	var filler_orders: Array = saver._builds(stall_obs,stall_actions,[300.0],[])
	check(filler_orders.size() == 1 and filler_orders[0].product == "infantry","Stalled decision buys at most one filler unit")
	var medium_saver = Fronts.provider_for("armor","medium")
	medium_saver._cc_map = true
	medium_saver._two_site_map = true
	medium_saver._save_now = 600.0
	check(medium_saver._gap(counts,legal,waiting) == "bmp2","Medium is unchanged")
	var snap_save: Dictionary = saver.export_tactics()
	var restored_save = Fronts.provider_for("armor","hard")
	restored_save.restore_tactics(snap_save)
	check(restored_save.last_mix_buy == 120.0,"restore_tactics preserves last_mix_buy")

	print("PASS test_commander_improvements" if failures == 0 else "FAILED test_commander_improvements: %d" % failures)
	quit(0 if failures == 0 else 1)

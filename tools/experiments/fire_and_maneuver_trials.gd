extends SceneTree

# Fire-and-maneuver trials on Ridge Pass terrain: one side attacks frontally (Attack Move), the other uses a
# maneuver doctrine through the same Forces calls the commanders use. Run:
#   godot --headless --path . --script res://tools/experiments/fire_and_maneuver_trials.gd [-- quick]
# Writes outputs/fire-and-maneuver-trials/results.json and summary.md.

const Map = preload("res://shared/two_site_map.gd")
const World = preload("res://shared/world.gd")
const Forces = preload("res://campaign/forces.gd")
const Data = preload("res://campaign/production_data.gd")
const OUT := "res://outputs/fire-and-maneuver-trials/"
const STEP := 0.05
const DECISION := 2.0 # Seconds between doctrine decisions (commander-like cadence).
const LIMIT_S := 600.0
const AI_BOUND_LEGS := 3 # As ScriptedCommander._contact_bound.

# Arenas on Ridge Pass (map units). Hills: open rolling ground with knolls between the blue outpost and the
# neutral objective. Woods: the woodland patch north-west of the objective.
const ARENAS := {
	"hills":{"a":Vector2(950,720),"b":Vector2(1110,720),"spacing":12.0},
	"woods":{"a":Vector2(1098,614),"b":Vector2(1184,614),"spacing":7.0},
}

var seeds := [1,2,3,4]
var tracing := false
var five := false # `five`: 5 infantry companies a side, flanks split by start_ai_flank (2 of 5 vs a defender).

func _initialize() -> void:
	call_deferred("run")

func run() -> void:
	if "quick" in OS.get_cmdline_user_args(): seeds = [1,2]
	if "five" in OS.get_cmdline_user_args():
		five = true
		seeds = [1,2,3,4,5,6,7,8]
	if "trace" in OS.get_cmdline_user_args():
		tracing = true
		Map.configure(true,true,"ridge_pass")
		# trace [doctrine] [arena] [f doctrine] [seed] [five]
		var a := OS.get_cmdline_user_args()
		five = "five" in a
		if "forced" in a: Forces.Combat.AI_FLANK_DEFENDER_SHARE = 0.25 # The earlier run: a quarter, with 2 of 5 forced below.
		print(trial({"test":"infantry","arena":a[2] if a.size() > 2 else "hills","ratio":"even"},{"m":a[1] if a.size() > 1 else "bound","f":a[3] if a.size() > 3 else "frontal",
			"m_size":1,"f_size":1},int(a[4]) if a.size() > 4 else 1))
		quit()
		return
	Map.configure(true,true,"ridge_pass")
	DirAccess.make_dir_recursive_absolute(ProjectSettings.globalize_path(OUT))
	var configs: Array = []
	# Tests 1-4: infantry only.
	for arena: String in ["hills","woods"]:
		for ratio: String in ["even","2:1"]:
			configs.append({"test":"infantry","arena":arena,"ratio":ratio})
	# Separate test: infantry with armored vehicles for cover.
	for arena: String in ["hills","woods"]:
		for ratio: String in ["even","2:1"]:
			configs.append({"test":"armored","arena":arena,"ratio":ratio})
	var results: Array = []
	var started := Time.get_ticks_msec()
	var args := OS.get_cmdline_user_args()
	for config: Dictionary in configs:
		var matchups: Array = []
		if five:
			if config.test != "infantry" or config.ratio != "even": continue
			for doctrine: String in ["flank","frontal"]:
				matchups.append({"m":doctrine,"m_size":1,"f_size":1})
				matchups.append({"m":doctrine,"f":"hold","m_size":1,"f_size":1})
		elif "defender" in args:
			# Side M attacks a side F that holds its ground from cover: Frontal is the control attack.
			for doctrine: String in ["frontal","bound","flank","flank_early"]:
				matchups.append({"m":doctrine,"f":"hold","m_size":1 if config.ratio == "even" else 2,"f_size":1})
		elif "early" in args:
			# Meeting engagement: a flank begun at first sight against the flank that waits for its base of fire.
			for doctrine: String in ["flank","flank_early"]:
				if config.ratio == "even": matchups.append({"m":doctrine,"m_size":1,"f_size":1})
				else:
					matchups.append({"m":doctrine,"m_size":1,"f_size":2})
					matchups.append({"m":doctrine,"m_size":2,"f_size":1})
		else:
			# Even: each maneuver doctrine against Frontal, plus a Frontal mirror as the control.
			# 2:1: the maneuver side outnumbered and outnumbering, plus the mirror.
			for doctrine: String in (["flank"] if "flank_only" in args else ["bound","flank"]):
				if config.ratio == "even": matchups.append({"m":doctrine,"m_size":1,"f_size":1})
				else:
					matchups.append({"m":doctrine,"m_size":1,"f_size":2})
					matchups.append({"m":doctrine,"m_size":2,"f_size":1})
			if config.ratio == "even": matchups.append({"m":"frontal","m_size":1,"f_size":1})
			else: matchups.append({"m":"frontal","m_size":2,"f_size":1})
		for matchup: Dictionary in matchups:
			for s: int in seeds:
				var r := trial(config,matchup,s)
				results.append(r)
				print("%s %s %s %s(x%d) vs %s(x%d) seed %d: %s in %.0fs  M lost %.0f%%  F lost %.0f%%" % [
					config.test,config.arena,config.ratio,matchup.m,matchup.m_size,matchup.get("f","frontal"),matchup.f_size,s,r.winner,r.seconds,
					100.0*r.m.lost_fraction,100.0*r.f.lost_fraction])
	var file := FileAccess.open(OUT+("results_five.json" if five else "results.json"),FileAccess.WRITE)
	file.store_string(JSON.stringify(results,"  "))
	file = FileAccess.open(OUT+("summary_five.md" if five else "summary.md"),FileAccess.WRITE)
	file.store_string(summary(results))
	print(summary(results))
	print("Trials: %d in %.0f s" % [results.size(),(Time.get_ticks_msec()-started)/1000.0])
	quit()

func composition(test: String, multiple: int) -> Array:
	if five:
		var rifles: Array = []
		for i in 5*multiple: rifles.append("infantry")
		return rifles
	var base: Array = ["infantry","infantry","infantry","infantry"] if test == "infantry" else ["infantry","infantry","infantry","bradley"]
	var out: Array = []
	for i in multiple: out.append_array(base)
	return out

# Lines across the axis of advance, two ranks when large, every company on passable ground.
func deploy(f, side: String, at: Vector2, toward: Vector2, products: Array, spacing: float) -> Array:
	var ids: Array = []
	var forward := at.direction_to(toward)
	var across := forward.orthogonal()
	var per_rank := 5 if five else 4
	for i in products.size():
		var rank := i/per_rank
		var file_i := i%per_rank
		var slot: Vector2 = at+across*(file_i-(per_rank-1)/2.0)*spacing-forward*rank*spacing
		var id := ""
		for nudge in 12:
			var p: Vector2 = slot+Vector2(nudge%4-1.5,nudge/4-1.0)*1.5*float(nudge > 0)
			id = f.add_product(products[i],p) if side == "blue" else f.add_enemy_product(products[i],p)
			if id != "": break
		assert(id != "","Could not place %s at %s" % [products[i],slot])
		ids.append(id)
	return ids

func roster(f, side: String) -> Dictionary:
	return f._units if side == "blue" else f._enemies

func sees(f, side: String, enemy: Dictionary) -> bool:
	return f._visible.has(enemy.id) if side == "blue" else f.red_sees(enemy)

func centre(units: Array) -> Vector2:
	var c := Vector2.ZERO
	for u: Dictionary in units: c += u.position/float(units.size())
	return c

func health(f, side: String) -> float:
	var hp := 0.0
	for u: Dictionary in roster(f,side).values(): hp += maxf(float(u.hp),0.0)
	return hp

func trial(config: Dictionary, matchup: Dictionary, s: int) -> Dictionary:
	var f := Forces.new()
	f.theatre = true
	f.combat_rng.seed = 7919*s+int(config.arena == "woods")*31+int(config.test == "armored")*17
	var arena: Dictionary = ARENAS[config.arena]
	# Alternate which end and colour the maneuver side takes, so terrain and side bias cancel across seeds.
	var m_side := "blue" if s%2 == 1 else "red"
	var f_side := "red" if m_side == "blue" else "blue"
	var m_at: Vector2 = arena.a if s%4 in [1,2] else arena.b
	var f_at: Vector2 = arena.b if m_at == arena.a else arena.a
	var sides := {
		m_side:{"doctrine":matchup.m,"start":m_at,"ids":deploy(f,m_side,m_at,f_at,composition(config.test,matchup.m_size),arena.spacing)},
		f_side:{"doctrine":matchup.get("f","frontal"),"start":f_at,"ids":deploy(f,f_side,f_at,m_at,composition(config.test,matchup.f_size),arena.spacing)},
	}
	f._update_observations()
	var start_terrain := {}
	for side: String in sides:
		sides[side]["hp0"] = health(f,side)
		sides[side]["task"] = {}
		sides[side]["lateral"] = {}
		sides[side]["cover_s"] = 0.0
		sides[side]["unit_s"] = 0.0
		sides[side]["supp_sum"] = 0.0
		sides[side]["prone_s"] = 0.0
		sides[side]["bounds"] = 0
		sides[side]["flanks"] = 0
		sides[side]["covers"] = 0
		sides[side]["first_contact"] = -1.0
		var enemy_start: Vector2 = sides[f_side if side == m_side else m_side].start
		var axis: Vector2 = Vector2(sides[side].start).direction_to(enemy_start).orthogonal()
		for id: String in sides[side].ids:
			sides[side].lateral[id] = (roster(f,side)[id].position-sides[side].start).dot(axis)*axis
			var ground: String = World.terrain_at(roster(f,side)[id].position)
			start_terrain[ground] = int(start_terrain.get(ground,0))+1
	var clock := 0.0
	var next_decision := 0.0
	while clock < LIMIT_S:
		if roster(f,m_side).is_empty() or roster(f,f_side).is_empty(): break
		if clock >= next_decision:
			next_decision += DECISION
			for side: String in sides: decide(f,side,sides,clock)
			if tracing and int(clock)%4 == 0:
				for side: String in sides:
					for u: Dictionary in roster(f,side).values():
						print("%5.1f %s %-9s %-14s (%5.0f,%5.0f) hp %3.0f task %-6s drill %s am %s dest %s cover %-8s prone %s supp %4.1f volleys %s tgt %s scr %s sees %s" % [clock,side,sides[side].doctrine,u.id,u.position.x,u.position.y,u.hp,
							sides[side].task.get(u.id,""),u.get("bound_drill","-"),u.get("attack_move",false),u.destination != null,f.cover_of(u),u.get("prone",false),float(u.get("suppression",0.0)),u.get("volleys",0),u.get("target",""),u.get("orphan_script",{}).get("script",""),roster(f,"red" if side == "blue" else "blue").values().filter(func(e): return sees(f,side,e)).map(func(e): return e.id)])
		f.step(STEP)
		clock += STEP
		for side: String in sides:
			var info: Dictionary = sides[side]
			for u: Dictionary in roster(f,side).values():
				info.unit_s += STEP
				if f.cover_of(u) != "": info.cover_s += STEP
				if u.get("prone",false): info.prone_s += STEP
				info.supp_sum += float(u.get("suppression",0.0))*STEP
	var m_hp: float = health(f,m_side)/sides[m_side].hp0
	var f_hp: float = health(f,f_side)/sides[f_side].hp0
	var winner := "draw"
	if roster(f,f_side).is_empty() and not roster(f,m_side).is_empty(): winner = "maneuver"
	elif roster(f,m_side).is_empty() and not roster(f,f_side).is_empty(): winner = "frontal"
	elif m_hp > f_hp+0.1: winner = "maneuver (time)"
	elif f_hp > m_hp+0.1: winner = "frontal (time)"
	var report := func(side: String) -> Dictionary:
		var info: Dictionary = sides[side]
		var unit_s := maxf(float(info.unit_s),0.001)
		return {"side":side,"doctrine":info.doctrine,"companies":info.ids.size(),"left":roster(f,side).size(),
			"lost_fraction":1.0-health(f,side)/info.hp0,"hp_lost":info.hp0-health(f,side),
			"cover_share":info.cover_s/unit_s,"prone_share":info.prone_s/unit_s,"mean_suppression":info.supp_sum/unit_s,
			"bounds":info.bounds,"flanks":info.flanks,"cover_orders":info.covers,"first_contact":info.first_contact}
	var m: Dictionary = report.call(m_side)
	var fr: Dictionary = report.call(f_side)
	return {"test":config.test,"arena":config.arena,"ratio":config.ratio,"doctrine":matchup.m,"f_doctrine":matchup.get("f","frontal"),"m_size":matchup.m_size,
		"f_size":matchup.f_size,"seed":s,"winner":winner,"seconds":snappedf(clock,0.1),"m":m,"f":fr,
		"exchange":(fr.hp_lost/maxf(m.hp_lost,1.0)),"start_terrain":start_terrain}

# One side's decision: the doctrine applied to its living companies.
func decide(f, side: String, sides: Dictionary, clock: float) -> void:
	var info: Dictionary = sides[side]
	var foe := "red" if side == "blue" else "blue"
	var own: Array = roster(f,side).values()
	var enemies: Array = roster(f,foe).values()
	if own.is_empty() or enemies.is_empty(): return
	var visible: Array = enemies.filter(func(e): return sees(f,side,e))
	if not visible.is_empty() and info.first_contact < 0.0: info.first_contact = clock
	# Both sides know where the enemy force is (a meeting engagement); the objective follows its centre.
	var objective: Vector2 = centre(enemies)
	match info.doctrine:
		"frontal":
			for u: Dictionary in own: march(f,info,u,objective)
		"bound":
			bound_doctrine(f,side,info,own,visible,objective)
		"flank","flank_early":
			flank_doctrine(f,side,info,own,visible,objective,info.doctrine == "flank_early",clock)
		"hold":
			# A defender: rifle companies take the best cover within 25 m once, then hold and fire from there.
			if not info.get("dug_in",false):
				info["dug_in"] = true
				var rifles: Array = own.filter(func(u): return u.kind == "rifle").map(func(u): return u.id)
				if not rifles.is_empty(): f.seek_cover(rifles,side)

# Attack Move toward the objective, keeping the company's place in the line; re-routed only when the goal moves.
func march(f, info: Dictionary, u: Dictionary, objective: Vector2) -> void:
	var goal: Vector2 = objective+info.lateral.get(u.id,Vector2.ZERO)
	if not World.passable(goal,u.kind): goal = objective
	if u.get("attack_move",false) and u.destination != null and Vector2(u.destination).distance_to(goal) < 8.0: return
	if u.get("attack_move",false) and u.destination == null and u.position.distance_to(goal) < 8.0: return
	u.erase("bound_result")
	u.erase("seeking_cover")
	u["attack_move"] = true
	u["disengage"] = false
	if not f._assign_route(u,goal): f._assign_route(u,objective)
	info.task[u.id] = "march"

# ScriptedCommander._apply_fire_and_maneuver: bound locally while in contact (3 legs), resume Attack Move after,
# and send threatened rifle companies in the open to cover.
func bound_doctrine(f, side: String, info: Dictionary, own: Array, visible: Array, objective: Vector2) -> void:
	var limit := AI_BOUND_LEGS*float(Data.SETTINGS.get("bound_advance_m",50.0))/World.METRES_PER_UNIT
	var free: Array = []
	for u: Dictionary in own:
		if u.has("bound_drill"): continue # Still bounding.
		if u.get("seeking_cover",false) and u.destination != null: continue # Still moving to cover.
		free.append(u)
	var nearby: Array = free.filter(func(u): return visible.any(func(e): return u.position.distance_to(e.position) <= minf(limit,float(u.fire_range))) and u.kind == "rifle" and not u.get("unarmed",false))
	if nearby.size() >= 2:
		var c := centre(nearby)
		var point: Vector2 = c.move_toward(objective,limit) if c.distance_to(objective) > limit else objective
		if f.start_bounding_advance(nearby.map(func(u): return u.id),point,side) == "":
			info.bounds += 1
			for u: Dictionary in nearby: info.task[u.id] = "bound"
			free = free.filter(func(u): return not nearby.has(u))
	var cover: Array = []
	for u: Dictionary in free:
		var threatened: bool = float(u.get("suppression",0.0)) >= 8.0 or (u.destination == null and visible.any(func(e): return u.position.distance_to(e.position) <= maxf(30.0,float(u.fire_range)*1.15)))
		var exposed: bool = f.cover_of(u) == "" and not u.get("prone",false)
		if u.kind == "rifle" and threatened and exposed and info.task.get(u.id,"") != "cover": cover.append(u.id)
		elif not threatened or not exposed: march(f,info,u,objective)
	if not cover.is_empty():
		f.seek_cover(cover,side)
		info.covers += 1
		for id: String in cover: info.task[id] = "cover"

# Forces.start_ai_flank on first contact: the group splits into a base of fire and a flanking element.
func flank_doctrine(f, side: String, info: Dictionary, own: Array, visible: Array, objective: Vector2, early := false, clock := 0.0) -> void:
	var active := false
	for u: Dictionary in own:
		var record: Dictionary = u.get("commander",u.get("orphan_script",{}))
		if record.get("script","") in ["left_flank","right_flank"]: active = true
	if active: return
	if not visible.is_empty() and own.size() >= 2:
		var c := centre(own)
		var target: Dictionary = visible[0]
		for e: Dictionary in visible:
			if e.position.distance_to(c) < target.position.distance_to(c): target = e
		var dir := "left" if info.flanks%2 == 0 else "right"
		var ids: Array = own.map(func(u): return u.id)
		if f.start_ai_flank(ids,target.id,dir,side,early) == "":
			info.flanks += 1
			if "forced" in OS.get_cmdline_user_args() and ids.size() >= 5: # Trace only: the earlier forced 3/2 split.
				for u: Dictionary in own:
					if u.get("orphan_script",{}).get("script","") in ["left_flank","right_flank"]:
						u.orphan_script.flank.flankers.assign(ids.slice(ids.size()-2))
			if tracing:
				var sent: int = own.map(func(u): return u.get("orphan_script",{}).get("flank",{}).get("flankers",[]).size()).max()
				print("FLANK START t=%.0f group %d flankers %d target %s dest %s seeking %s am %s" % [clock,ids.size(),sent,target.id,
					target.destination != null,target.get("seeking_cover",false),target.get("attack_move",false)])
			return
	for u: Dictionary in own: march(f,info,u,objective)

const LABELS := {"frontal":"Frontal (Attack Move)","bound":"Bounding overwatch + cover","flank":"Flank (flankers wait for the base)",
	"flank_early":"Flank begun at first sight","hold":"Defend in place from cover"}

func summary(results: Array) -> String:
	var lines := ["# Fire and maneuver trials (Ridge Pass)","",
		"Side M vs side F. Each row aggregates %d seeds, with sides and ends alternated. Lost = share of starting HP lost. Exchange = F HP lost / M HP lost." % seeds.size(),"",
		"| Test | Arena | Ratio (M:F) | M doctrine | F doctrine | M wins | F wins | Draw | M lost | F lost | Exchange | M cover share | M mean supp | Mean time |",
		"|---|---|---|---|---|---|---|---|---|---|---|---|---|---|"]
	var groups := {}
	var order: Array = []
	for r: Dictionary in results:
		var key := "%s|%s|%d:%d|%s|%s" % [r.test,r.arena,r.m_size,r.f_size,r.doctrine,r.get("f_doctrine","frontal")]
		if not groups.has(key):
			groups[key] = []
			order.append(key)
		groups[key].append(r)
	for key: String in order:
		var rows: Array = groups[key]
		var n := float(rows.size())
		var mw := rows.filter(func(r): return r.winner.begins_with("maneuver")).size()
		var fw := rows.filter(func(r): return r.winner.begins_with("frontal")).size()
		var avg := func(path: Callable) -> float:
			var t := 0.0
			for r: Dictionary in rows: t += float(path.call(r))
			return t/n
		var parts := key.split("|")
		lines.append("| %s | %s | %s | %s | %s | %d | %d | %d | %.0f%% | %.0f%% | %.2f | %.0f%% | %.1f | %.0f s |" % [parts[0],parts[1],parts[2],
			LABELS.get(parts[3],parts[3]),LABELS.get(parts[4],parts[4]),
			mw,fw,int(n)-mw-fw,100.0*avg.call(func(r): return r.m.lost_fraction),100.0*avg.call(func(r): return r.f.lost_fraction),
			avg.call(func(r): return r.exchange),100.0*avg.call(func(r): return r.m.cover_share),avg.call(func(r): return r.m.mean_suppression),
			avg.call(func(r): return r.seconds)])
	return "\n".join(lines)+"\n"

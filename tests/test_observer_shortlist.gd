extends SceneTree

const Probe = preload("res://tools/theatre_physics_forces.gd")
const Save = preload("res://world/world_save.gd")
const Data = preload("res://campaign/production_data.gd")
var failures := 0
var comparisons := 0
var game

func _initialize() -> void:
	call_deferred("run")

func check(ok: bool, label: String) -> void:
	if not ok:
		failures += 1
		printerr("FAIL: "+label)

func state(f) -> Dictionary:
	return {"visible":f._visible.duplicate(true),"buildings":f._visible_buildings.duplicate(true),"memory":f._remembered.duplicate(true)}

func parity(f, label: String) -> Dictionary:
	var memory: Dictionary = f._remembered.duplicate(true)
	f.legacy_observer_scan = true
	f.profile_level = "fine"
	var before_calls: int = f.calls.get("_can_see",0)
	f._update_observations()
	var old_calls: int = int(f.calls.get("_can_see",0))-before_calls
	var old := state(f)
	f._remembered = memory
	f.legacy_observer_scan = false
	before_calls = f.calls.get("_can_see",0)
	f._update_observations()
	var new_calls: int = int(f.calls.get("_can_see",0))-before_calls
	f.profile_level = "off"
	check(state(f)==old,label+": contacts/buildings/memory match full scan")
	check(new_calls<=old_calls,label+": shortlist does not add sight queries")
	comparisons += 1
	return {"old":old_calls,"new":new_calls}

func subject(id: String, kind: String, at: Vector2) -> Dictionary:
	return {"id":id,"kind":kind,"position":at,"hp":150.0,"max_hp":150.0,"armor":0.0}

func visibility_cases(f) -> void:
	f._units.clear()
	f._enemies.clear()
	f._neutrals.clear()
	f._remembered.clear()
	game.production_view.production.buildings.clear()
	f.set_world_buildings({})
	var at := Vector2(120,250)
	# A practical separated-force fixture must skip the impossible exact queries.
	for i in 12:
		var observer := subject("O%d" % i,"rifle",at+Vector2(i*2,0))
		observer.sight = 40.0
		f._units[observer.id] = observer
	for i in 8:
		var target := subject("E%d" % i,"technical",Vector2(850+i,250))
		f._enemies[target.id] = target
	var counts := parity(f,"Separated formations")
	check(counts.old==96 and counts.new==0 and f._visible.is_empty(),"Far fixture avoids all 96 impossible exact checks")
	f._units.clear()
	f._enemies.clear()
	for at_edge: Vector2 in [Vector2(108,128),Vector2(-148,-128),Vector2(128,108)]:
		var edge_observer := subject("edge_observer","large_drone",at_edge)
		edge_observer.sight = 20.0
		f._units[edge_observer.id] = edge_observer
		var edge_target := subject("edge_target","technical",at_edge+Vector2(20,0))
		if at_edge==Vector2(128,108): edge_target.position = at_edge+Vector2(0,20)
		f._enemies[edge_target.id] = edge_target
		parity(f,"Exact range on a cell edge")
		check(f._visible.has("edge_target"),"Exact boundary remains visible across grid cells")
		edge_target.position += Vector2(0.0001,0.0001)
		parity(f,"Fractionally outside edge range")
		check(not f._visible.has("edge_target"),"Shortlist padding does not extend exact sight")
		f._units.clear()
		f._enemies.clear()
		f._remembered.clear()
	# A refresh skips wall tests only while the map has no wall: one placed mid-line must still hide the target.
	var wall_observer := subject("wall_observer","rifle",Vector2(120,250))
	wall_observer.sight = 40.0
	f._units[wall_observer.id] = wall_observer
	f._enemies["wall_target"] = subject("wall_target","technical",Vector2(140,250))
	f._update_observations()
	check(f._visible.has("wall_target"),"Target in the open is seen")
	var wall_cell: Vector2i = f.field.fine_key(Vector2(130,250))
	f.field.structures[wall_cell] = "wall"
	f._update_observations()
	check(not f._visible.has("wall_target"),"A wall between them hides the target in a refresh")
	f.field.structures.erase(wall_cell)
	f._units.clear()
	f._enemies.clear()
	f._remembered.clear()
	var positions := [Vector2(120,250),Vector2(210,170),Vector2(660,302),Vector2(128,128),Vector2(128,-128),Vector2(0,0)]
	var kinds := ["rifle","technical","large_drone","antiair_battery","unknown_legacy"]
	var saved_scale: float = Data.SETTINGS.range_scale
	var indexed_cases := 0
	for tick in 120:
		# Rebuild/move different sensor classes across positive/negative cell edges.
		f._units.clear()
		for i in kinds.size():
			var observer := subject("O%d" % i,kinds[i],positions[(tick+i)%positions.size()]+Vector2(0.00001*(tick%3-1),0))
			if tick%5 != 0: observer.sight = [0.0,20.0,-20.0,60.0,90.0][(tick+i)%5]
			if tick%17==0 and i==0: observer.sight = 5000.0 # Very wide sensor.
			observer.drone_active = (tick+i)%2==0
			observer.watch_direction = Vector2.RIGHT.rotated(tick*0.15)
			observer.build_remaining = float((tick+i)%2)
			f._units[observer.id] = observer
		Data.SETTINGS.range_scale = [0.0,0.5,1.0][tick%3] # Same live setting used by F6.
		f._enemies.clear()
		for i in 18:
			var origin: Vector2 = positions[(tick+i)%positions.size()]
			var offset: Vector2 = [Vector2.ZERO,Vector2(12,0),Vector2(20,0),Vector2(20.00001,0),Vector2(60,0),Vector2(400,0)][i%6]
			var target := subject("E%d" % i,"rifle" if i%2 else "technical",origin+offset)
			target.special_forces = i%3==0
			f._enemies[target.id] = target
		# Both ground and aerial screen rules still run for retained candidates.
		if tick%3==1:
			var jammer := subject("J","technical",positions[tick%positions.size()])
			jammer.jamming = true
			f._enemies.J = jammer
		f.shell_effects.clear()
		if tick%3==2: f.shell_effects.append({"type":"smoke","position":positions[tick%positions.size()],"radius":20.0})
		f._neutrals.N = subject("N","delivery_truck",Vector2(-1 if tick%2 else 1,250))
		parity(f,"Moving sensors/settings/screens %d" % tick)
		if not f._observation_grid(f._units.values()).is_empty(): indexed_cases += 1
		# The refresh shortlists every subject in one kernel call; it must equal the one-subject query, odd positions included.
		var observers: Array = f._units.values()
		var grid: Dictionary = f._observation_grid(observers)
		var subjects: Array = f._enemies.values()+[subject("NaN","rifle",Vector2(NAN,0)),subject("Inf","rifle",Vector2(INF,0))]
		var lists: Array = f._observation_candidates_each(subjects,observers,grid)
		check(range(subjects.size()).all(func(i): return lists[i] == f._observation_candidates(subjects[i],observers,grid)),"Batched shortlist matches per-subject shortlist %d" % tick)
		for target: Dictionary in f._enemies.values():
			check(f._observed(target)==f._observed_before_grid(target),"Direct queries remain exact outside a refresh")
	Data.SETTINGS.range_scale = saved_scale
	check(indexed_cases>=30,"Moving matrix exercises the actual shortlist")
	f.shell_effects.clear()
	# Building-only reveal, construction/destruction and lost-contact memory.
	f._units.clear()
	f._enemies.clear()
	f._neutrals.clear()
	f._remembered.clear()
	game.production_view.production.add_building("barracks",Vector2(300,330),true)
	f.set_world_buildings(game.production_view.production.buildings)
	f._enemies.B = subject("B","technical",Vector2(300,340))
	parity(f,"Building-only sight")
	check(f._visible.has("B"),"Building-only sight is retained with no mobile observers")
	f._enemies.B.position = Vector2(850,330)
	parity(f,"Contact leaves building range")
	check(not f._visible.has("B") and f._remembered.has("B"),"Lost contact is remembered")
	var observer := subject("fresh","rifle",Vector2(300,340))
	observer.sight = 60.0
	f._units.fresh = observer
	parity(f,"Observer revisits empty last-known position")
	check(not f._remembered.has("B"),"Revisited empty position clears memory")
	# The memory re-check uses the refresh shortlist; a neighbour cell's observer still clears it.
	f._units.clear()
	f._remembered.B = {"id":"B","kind":"technical","position":Vector2(260,340)}
	parity(f,"Stale memory kept with no observer")
	check(f._remembered.has("B"),"Stale memory survives with no observer nearby")
	observer.position = Vector2(250,340)
	f._units.fresh = observer
	parity(f,"Observer across a cell edge revisits memory")
	check(not f._remembered.has("B"),"Observer in the neighbouring grid cell clears memory")
	for building: Dictionary in f._world_buildings.values(): building.hp = 0.0
	f._units.clear()
	f._enemies.B.position = Vector2(300,340)
	parity(f,"Destroyed building loses its sight")
	check(not f._visible.has("B"),"Destroyed building does not reveal target")

func cadence(f) -> void:
	f._units.clear()
	f._enemies.clear()
	f._neutrals.clear()
	f._remembered.clear()
	f.set_world_buildings({})
	var blue: String = f.add_product("infantry",Vector2(350,60))
	var red: String = f.add_enemy_product("technical",Vector2(370,60))
	f._enemies[red].position = Vector2(800,60)
	f._enemies[f.add_enemy_product("technical",Vector2(370,60))].position = Vector2(850,60) # Combat idles with no enemies.
	f.combat_clock = 0.001
	f._update_observations()
	check(not f._visible.has(red),"Distant enemy starts unseen")
	f._enemies[red].position = Vector2(370,60)
	f.step(1.0/60.0)
	check(not f._visible.has(red),"No new contact between spotting passes")
	for i in 2: f.step(1.0/60.0)
	check(f._visible.has(red),"New contact within one 20 Hz pass")
	f.step(1.0/60.0)
	check(f._visible[red].position == f._enemies[red].position and f._visible[red].hp == f._enemies[red].hp,"Known contact tracked between passes")
	f._enemies.erase(red)
	f.step(1.0/60.0)
	check(not f._visible.has(red),"Removed contact drops on the same tick")
	f._units.erase(blue)

func replay(f) -> void:
	f._units.clear()
	f._enemies.clear()
	f._neutrals.clear()
	f._remembered.clear()
	f.field.structures.clear()
	game.production_view.production.buildings.clear()
	f.set_world_buildings({})
	var blue: String = f.add_product("infantry",Vector2(350,60))
	var red: String = f.add_enemy_product("technical",Vector2(370,60))
	for unit: Dictionary in [f._units[blue],f._enemies[red]]:
		unit.hp = 1000000.0
		unit.max_hp = 1000000.0
	game.select_unit(blue)
	check(game.order_to_point(Vector2(380,60)),"Normal world movement accepted")
	f.combat_rng.seed = 123456
	var initial := Save.snapshot(game)
	var reference := []
	for legacy: bool in [true,false]:
		check(Save.restore(game,initial)=="","Moving combat fixture restores")
		f.legacy_observer_scan = legacy
		for i in 180:
			if i==60: f._enemies[red].position = Vector2(800,60)
			if i==90: f._units[blue].sight = 0.0
			if i==100: f._units[blue].sight = 100.0
			if i==120: f._enemies[red].position = Vector2(370,60)
			game._physics_process(1.0/60.0)
			game._process(1.0/60.0)
			var frame := {"save":Save.snapshot(game),"contacts":state(f),"shots":f.shots.duplicate(true)}
			if legacy: reference.append(frame)
			else: check(frame==reference[i],"Every moving combat/save/contact/shot tick matches: %d" % i)
		check(f.combat_rng.state != initial.combat_rng,"Moving fixture exercises actual combat dice")
	f.legacy_observer_scan = false

func run() -> void:
	game = load(ProjectSettings.get_setting("application/run/main_scene")).instantiate()
	game.forces = Probe.new()
	root.add_child(game)
	current_scene = game
	game.set_physics_process(false)
	game.set_process(false)
	await process_frame
	visibility_cases(game.forces)
	cadence(game.forces)
	replay(game.forces)
	game.free()
	current_scene = null
	await process_frame
	if failures==0: print("PASS: %d refresh comparisons, query reduction, sensor/settings changes, boundaries, neutral/building sight, memory and 180-tick world replay" % comparisons)
	quit(0 if failures==0 else 1)

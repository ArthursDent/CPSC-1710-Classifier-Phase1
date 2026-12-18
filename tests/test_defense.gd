extends SceneTree

const Forces := preload("res://campaign/forces.gd")
const POSITION := Vector2(858, 239)
const ROUNDS := 4000 # Seeded volleys: enough that the hit share sits close to the rule.
var failures := 0

func check(ok: bool, message: String) -> void:
	if not ok:
		failures += 1
		printerr("FAIL: ", message)

func theatre() -> Forces:
	var forces := Forces.new()
	forces.theatre = true
	forces.combat_rng.seed = 7
	return forces

func _initialize() -> void:
	# Cover cuts the share of raider rounds that hit (Combat.COVER), through the real volley path.
	var open := hit_share("Open")
	var dug := hit_share("Dug in")
	var bunker := hit_share("Bunker")
	check(open > 0.2, "raid rifles hit exposed infantry (%.3f)" % open)
	check(absf(dug/open-0.5) < 0.05, "digging in halves raider hits (%.3f of open)" % (dug/open))
	check(absf(bunker/open-0.25) < 0.05, "a bunker cuts raider hits by three quarters (%.3f of open)" % (bunker/open))
	check_wall()
	check_mines()
	var forces := theatre()
	var car := forces.add_unit("armored_car", POSITION)
	check(car.begins_with("AC-"), "imported armored car obtains stable ID")
	check(forces.raid() and not forces.raid(), "only one concurrent raid")
	for raider: Dictionary in forces._enemies.values():
		raider.hp = 1.0 # Already worn down: the car's fire decides the outcome.
		raider.position = POSITION+Vector2(15, 0)
		raider.destination = null
	for tick in 300:
		forces.step(0.1)
		if not forces.raiding: break
	check(not forces.raiding and forces.raid_status == "Raid repelled", "armored car repels raid: %s" % forces.raid_status)
	check(forces._units[car].hp == forces._units[car].max_hp, "raid rifles cannot penetrate armored car")
	if failures == 0:
		print("PASS: digging, bunker cover, wall reroute, hostile mines, armored car and raid outcomes")
	quit(1 if failures else 0)

# Share of a raider's rounds that hit a stationary rifle squad in `cover`.
func hit_share(cover: String) -> float:
	var forces := theatre()
	var id := forces.add_unit("rifle", POSITION)
	if cover == "Dug in":
		check(forces.dig_in(id), "stationary rifle can dig")
		forces.step(4)
	elif cover == "Bunker":
		check(forces.construct("bunker", POSITION), "place bunker around infantry")
		# Only a squad on the 15 m pad occupies the bunker; the cell around it is not enough.
		forces._units[id].position = forces.field.structure_position(forces.field.cell_at(POSITION))
	forces._update_cover()
	var target: Dictionary = forces._units[id]
	check(forces.cover_of(target) == ("" if cover == "Open" else cover), "active cover " + cover)
	forces.raid()
	var raider: Dictionary = forces._enemies["E-01"]
	raider.position = target.position+Vector2(20, 0) # Same range in every cover case.
	var hits := 0
	var fired := 0
	while fired < ROUNDS:
		forces.rounds.clear()
		forces._fire(raider, target, "red", 1.0)
		for flying: Dictionary in forces.rounds:
			fired += 1
			if flying.damage > 0.0: hits += 1
	check(target.hp == Forces.SQUAD_HP, "rounds deal damage only when they land")
	if cover != "Open":
		forces.submit_move(id, POSITION - Vector2(50,0))
		forces._update_cover()
		check(forces.cover_of(forces._units[id]) == "", "movement relinquishes " + cover)
	return float(hits)/fired

func check_wall() -> void:
	var forces := Forces.new() # Movement only: no theatre combat needed.
	var id := forces.add_unit("technical", Vector2(410, 410))
	var goal := Vector2(550, 410)
	var wall := Vector2(470, 410)
	forces.submit_move(id, goal)
	check(forces.construct("wall", wall), "place wall across existing order")
	check(not forces.submit_move(id, wall), "reject order inside wall")
	for tick in 300:
		forces.step(1.0 / 60)
		var pos: Vector2 = forces.snapshot_for("blue")[0].position
		if forces.field.fine_key(pos) == forces.field.fine_key(wall):
			check(false, "unit entered blocked cell")
			break
	check(forces.snapshot_for("blue")[0].position == goal, "rerouted unit reaches original destination: %s" % [forces.snapshot_for("blue")[0]])

func check_mines() -> void:
	var forces := theatre()
	var mine := Vector2(890, 250)
	forces.add_unit("large_drone", Vector2(850, 225))
	check(forces.construct("minefield", mine), "mine field placed on inbound approach")
	var key: Variant = forces.field.structures.find_key("minefield")
	check(key != null, "minefield stored")
	forces.raid()
	var hurt := []
	for tick in 200:
		forces.step(0.1)
		if not forces.field.structures.has(key):
			hurt = forces._enemies.values().filter(func(e): return e.hp < Forces.SQUAD_HP).map(func(e): return e.hp)
			break
	check(not forces.field.structures.has(key), "crossed minefield consumed")
	check(hurt == [Forces.SQUAD_HP-Forces.MINE_DAMAGE], "one raider took one unchanged 75-damage mine hit (%s)" % [hurt])
	for tick in 3000:
		forces.step(0.1)
		if not forces.raiding: break
	check(not forces.raiding and forces.raid_status == "Outpost breached", "uncontested road leads to breach: %s" % forces.raid_status)
	# Red artillery skips the rest of the combat pass; it must still trigger Blue mines.
	forces = theatre()
	check(forces.construct("minefield", mine), "second mine field placed")
	key = forces.field.structures.find_key("minefield")
	var mortar: Dictionary = forces._enemies[forces.add_enemy_product("mortar_60", mine-Vector2(40, 0))]
	var hp: float = mortar.hp
	forces._assign_route(mortar, mine+Vector2(40, 0))
	for tick in 300:
		forces.step(0.1)
		if not forces.field.structures.has(key): break
	check(not forces.field.structures.has(key) and mortar.hp == hp-Forces.MINE_DAMAGE, "red mortar crossing a minefield takes one mine hit (%s of %s)" % [mortar.hp, hp])
	forces = theatre()
	check(forces.construct("minefield",mine),"Place a remaining hostile mine after the enemy army is gone")
	key = forces.field.structures.find_key("minefield")
	forces.field.structure_sides[key] = "red"
	var id := forces.add_unit("rifle",mine-Vector2(15,0))
	check(forces.submit_move(id,mine+Vector2(15,0)),"Blue infantry receives a move across the mine")
	for tick in 300:
		forces.step(0.1)
		if not forces.field.structures.has(key): break
	check(not forces.field.structures.has(key) and forces._units[id].hp == Forces.SQUAD_HP-Forces.MINE_DAMAGE,
		"A hostile mine damages a moving Blue squad even without an enemy army")
	check(forces.shell_effects.any(func(effect): return effect.type == "HE" and effect.position == forces.field.key_center(key)),
		"The mine creates a visible explosion at its cell")

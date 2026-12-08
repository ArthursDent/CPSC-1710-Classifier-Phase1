extends SceneTree

# Central-district terrain change (user request, 2026-11-14): gameplay hills (slower, high-ground sight,
# hills block sight between units that are both off them), connected woods and extra mountains, with the
# towns, deposits, starting base, raid points and the x = 120 corridor kept clear.
const Forces := preload("res://campaign/forces.gd")
const Field := preload("res://campaign/battlefield.gd")
const Landforms := preload("res://shared/landforms.gd")
const Mining := preload("res://campaign/mining.gd")
var failures := 0

func check(ok: bool, reason: String) -> void:
	if not ok:
		printerr("FAIL: ",reason)
		failures += 1

func _initialize() -> void:
	# Hill shape: a ramp from the edge to the crest.
	var crest := Vector2(210,170)
	check(Landforms.hill_strength(crest) > 0.9 and Landforms.on_hill(crest),"A hill is full height well inside its edge")
	check(Landforms.hill_strength(Vector2(60,170)) == 0.0 and not Landforms.on_hill(Vector2(60,170)),"Open ground beside a hill is not hill")
	check(Landforms.hill_strength(Vector2(116,170)) < 0.2,"The ground rises gradually from the edge")
	check(Field.terrain_at(crest) == "Hills","The simulation names it Hills")
	# Speed: slower than open ground, passable for vehicles.
	check(Field.speed_factor(crest,"rifle") == 0.85 and Field.speed_factor(crest,"technical") == 0.70,"Hills slow infantry and vehicles")
	check(Field.passable(crest,"technical") and Field.passable(crest,"rifle"),"Hills are passable for every unit")
	var field := Field.new()
	check(not field.route(Vector2(40,170),Vector2(330,170),"technical").is_empty(),"Vehicles route across a hill")
	# High ground sight: a rifle squad on the crest sees 1.3x as far.
	var forces := Forces.new()
	var on_top := {"id":"A","kind":"rifle","position":crest}
	var subject := {"kind":"technical","position":crest+Vector2(150,0)}
	check(forces._can_see(on_top,subject),"A squad on a hill sees past its normal 125 range")
	var below := {"id":"B","kind":"rifle","position":crest+Vector2(300,0)}
	check(not forces._can_see(below,subject),"The same squad off the hill does not")
	# Hills block sight between two units that are both off them.
	var west := {"id":"C","kind":"technical","position":Vector2(600,150),"sight":200.0}
	var east := {"kind":"technical","position":Vector2(772,150)}
	check(not forces._can_see(west,east),"A hill between two ground units blocks their sight")
	var clear_west := {"id":"D","kind":"technical","position":Vector2(600,235),"sight":200.0}
	var clear_east := {"kind":"technical","position":Vector2(772,235)}
	check(forces._can_see(clear_west,clear_east),"The same distance over flat ground is clear")
	var on_hill_unit := {"id":"E","kind":"technical","position":Vector2(690,150),"sight":200.0}
	check(forces._can_see(on_hill_unit,{"kind":"technical","position":Vector2(790,150)}),"A unit standing on the hill sees across it")

	# Connected woods: overlapping groves form at least one forest of ten or more circles.
	var groves: Array = Field.GROVES
	var seen := {}
	var largest := 0
	for start in groves.size():
		if seen.has(start):
			continue
		var stack := [start]
		seen[start] = true
		var size := 0
		while not stack.is_empty():
			var at: int = stack.pop_back()
			size += 1
			for other in groves.size():
				if not seen.has(other) and groves[at].distance_to(groves[other]) < Field.WOODS_RADIUS*1.6:
					seen[other] = true
					stack.append(other)
		largest = maxi(largest,size)
	check(largest >= 10,"The woods now connect into large forests (largest has %d groves)" % largest)
	check(Field.terrain_at(Vector2(660,302)) == "Woods" and Field.terrain_at(Vector2(335,110)) == "Woods","The original groves are unchanged")

	# New mountains stay clear of everything that matters.
	var keep := [Vector2(128,278),Vector2(487,420),Vector2(588,195),Vector2(849,141),Vector2(202,315),Vector2(222,315),Vector2(212,333),
		Vector2(900,250),Vector2(900,330),Vector2(216,258),Vector2(183,260),Vector2(295,310),Vector2(120,2),Vector2(120,539)]
	for site: Vector2 in Mining.DEPOSIT_SITES.central:
		keep.append(site)
	for point: Vector2 in keep:
		check(Landforms.kind_at(point).is_empty(),"%s is not in a river or mountain" % point)
	check(not field.route(Vector2(120,2),Vector2(216,258),"technical").is_empty(),"The x = 120 corridor still reaches the base")
	check(not field.route(Vector2(900,250),Vector2(216,258),"technical").is_empty() and not field.route(Vector2(900,330),Vector2(216,258),"technical").is_empty(),"Raid spawns still route to the base")
	check(Landforms.MOUNTAINS.size() == 4 and Landforms.HILLS.size() == 4,"Four mountain massifs and four hills")
	check(Landforms.HILLS[0].size() >= 14 and Landforms.MOUNTAINS[0].size() >= 20,"Hills and mountains use multi-spur organic outlines")
	if failures == 0:
		print("PASS: hills slow movement, give high-ground sight and block sight; woods connect; towns, deposits, base and corridor stay clear")
	quit(1 if failures else 0)

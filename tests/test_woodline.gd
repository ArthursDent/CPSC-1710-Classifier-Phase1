extends SceneTree

const Forces := preload("res://campaign/forces.gd")
const Field := preload("res://campaign/battlefield.gd")
var failures := 0

func check(ok: bool, reason: String) -> void:
	if not ok:
		printerr("FAIL: ",reason)
		failures += 1

func find_id(roster: Array, id: String) -> Dictionary:
	for unit: Dictionary in roster:
		if unit.id == id:
			return unit
	return {}

func _initialize() -> void:
	var forces := Forces.new()
	forces.theatre = true # Raids move and fight only in the theatre.
	var wood := Vector2(660,302)
	check(Field.terrain_at(wood) == "Woods", "southern raid passes through mapped woods")
	var drone := forces.add_unit("large_drone", wood)
	check(not drone.is_empty() and not forces.dig_in(drone),"scout added and cannot dig")
	forces.raid()
	hold_fire(forces)
	check(forces.contacts().is_empty(),"distant raid location is hidden")
	var spotted := false
	var hidden := false
	var woods_steps := 0
	for tick in 1500:
		forces.step(1.0/Forces.SPOT_HZ) # New sightings are decided SPOT_HZ times a second.
		var contact := find_id(forces.contacts(),"E-02")
		woods_steps = woods_steps+1 if Field.terrain_at(forces._enemies["E-02"].position) == "Woods" else 0
		if not contact.is_empty():
			spotted = true
			# A known contact is tracked between refreshes, so it may be one step into the wood before being lost.
			check(woods_steps <= 1,"scout reveals only open-ground infantry")
			check(not contact.has("destination"),"contact report conceals enemy orders")
		elif spotted:
			hidden = true
			break
	check(spotted and hidden,"enemy visible in open disappears upon entering wood")
	var old := find_id(forces.contacts_last_seen(),"E-02")
	check(not old.is_empty() and not old.has("hp"),"woodline loss preserves last visible point")
	forces.step(0.4)
	check(not old.is_empty() and old == find_id(forces.contacts_last_seen(),"E-02"),"overhead scout cannot update the marker")
	var rifle := forces.add_unit("rifle",forces._enemies["E-02"].position) # Within rifle sight of the concealed raider.
	check(not rifle.is_empty(),"ground observer occupies wood")
	forces._update_observations()
	var revealed := find_id(forces.contacts(),"E-02")
	check(not revealed.is_empty() and Field.terrain_at(revealed.position) == "Woods",
		"ground observer reveals concealed rifle")
	check(find_id(forces.contacts_last_seen(),"E-02").is_empty(),"reacquisition supersedes obsolete point")

	# Observer/subject pair checks isolate detection from fighting or orders.
	var target := {"kind":"rifle","position":wood}
	var aerial := {"kind":"large_drone","position":wood}
	var ground := {"kind":"technical","position":wood+Vector2(40,0)}
	check(not forces._can_see(aerial,target), "overhead scout cannot see woodland infantry")
	check(forces._can_see(ground,target), "ground vehicle can reveal woodland infantry")
	target.kind = "technical"
	check(forces._can_see(aerial,target), "vehicle remains visible to nearby drone in woods")
	target.kind = "rifle"
	ground.position = wood + Vector2(250,0)
	check(not forces._can_see(ground,target), "ground observer still needs sight range")
	ground.position = wood + Vector2(45,0)
	forces.field.place("wall",wood+Vector2(24,0))
	check(not forces._can_see(ground,target), "ground observer needs unobstructed sight")
	var fly := Forces.new() # Movement only.
	var scout := fly.add_unit("large_drone",Vector2(400,50))
	fly.field.place("wall",Vector2(450,50))
	check(fly.submit_move(scout,Vector2(520,50)), "air route ignores terrain and walls")
	fly.step(1)
	check(fly.snapshot_for("blue")[0].position == Vector2(520,50), "air speed stays constant")
	check_stale_contact()
	if failures == 0:
		print("PASS: airborne scout, woodline concealment, ground sight, range and wall occlusion")
	quit(1 if failures else 0)

# Raiders that fire from woods are revealed (Combat.WOODS_FIRE_REVEAL); these checks are about sight alone.
func hold_fire(forces: Forces) -> void:
	for raider: Dictionary in forces._enemies.values():
		raider["unarmed"] = true

func check_stale_contact() -> void:
	var forces := Forces.new()
	forces.theatre = true # Raids move and fight only in the theatre.
	var scout := forces.add_unit("large_drone",Vector2(900,240))
	forces.raid()
	hold_fire(forces)
	check(not find_id(forces.contacts(),"E-01").is_empty(),"initial report at raid entry")
	forces.submit_move(scout,Vector2(900,0))
	forces.step(2.2)
	var old := find_id(forces.contacts_last_seen(),"E-01")
	check(not old.is_empty() and not old.has("hp"),"lost contact exposes only old identity and location")
	forces.step(0.5)
	check(old == find_id(forces.contacts_last_seen(),"E-01"),"moving hidden infantry does not update its marker")
	if not old.is_empty():
		forces.add_unit("rifle",old.position)
		check(find_id(forces.contacts_last_seen(),"E-01").is_empty(),"reinspection clears stale report")

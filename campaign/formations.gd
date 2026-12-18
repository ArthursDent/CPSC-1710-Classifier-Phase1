extends RefCounted

# Formation unlocks (user's Formations deck, 2026-11-22). Line and Column are free. Each level needs, all together:
#   Level 1: Embassy advisors L1 + a Military Training Complex + a Commander with 1 kill
#   Level 2: Embassy advisors L2 + a Commander with 5 kills (and Level 1)
#   Level 3: an upgraded Military Training Complex + a Commander with 15 kills (and Level 2)
# Army-wide once met. Using a Level 2-3 formation also needs a Commander in the group (world.gd checks that).
const LEVELS := {"line":0,"column":0,"wedge":1,"armor_front":1,"early_balanced":1,
	"tactical_bombardment":2,"armor_open":2,"balanced_open":2,"left_flank":3,"right_flank":3,"strategic_bombardment":3,"trained_1":3,"trained_2":3,"trained_3":3}
const ORDER := ["line","column","wedge","armor_front","early_balanced","tactical_bombardment","armor_open","balanced_open","strategic_bombardment"]
const NAMES := {"line":"Line","column":"Column","wedge":"Wedge","armor_front":"Armor Front","early_balanced":"Early Balanced",
	"tactical_bombardment":"Tactical Bombardment","armor_open":"Armor Open Terrain","balanced_open":"Balanced Open Terrain","left_flank":"Left Flank","right_flank":"Right Flank","strategic_bombardment":"Strategic Bombardment"}
const SHORT := {"line":"Line","column":"Column","wedge":"Wedge","armor_front":"Armor Front","early_balanced":"Early Bal.",
	"tactical_bombardment":"Tac. Bomb.","armor_open":"Armor Open","balanced_open":"Balanced","left_flank":"L. Flank","right_flank":"R. Flank","strategic_bombardment":"Strat. Bomb."}

# Level 2 slide layouts (user's deck): slots are [role, forward, lateral] in unit-spacing steps, forward up the slide.
# A role with fewer units than slots spreads over its slots; extra units and roles the layout lacks go to rear rows.
const _ARMOR_OPEN := [
	["isr_drone",5,-4.5],["isr_drone",5,-1.5],["isr_drone",5,1.5],["isr_drone",5,4.5],
	["cavalry",3,-1.1],["cavalry",3,1.1],["cavalry",1.8,-3.4],["cavalry",1.8,3.4],
	["armor",1.2,-1.1],["armor",1.2,1.1],["armor",-1.2,-1.9],["armor",-1.2,1.9],
	["apache",0,-1.1],["apache",0,1.1],
	["support",-2.2,-2.8],["support",-2.2,-0.95],["support",-2.2,0.95],["support",-2.2,2.8],
	["artillery",-2.2,-5.0],["artillery",-2.2,5.0]]
const TEMPLATES := {
	"tactical_bombardment": [["isr_drone",4,-2.5],["isr_drone",4,2.5],["attack_drone",3,-2.0],["attack_drone",3,2.0],
		["infantry",0,-0.6],["infantry",0,0.6],["infantry",-1,-0.6],["infantry",-1,0.6],["artillery",-4,-1.2],["artillery",-4,1.2]],
	"strategic_bombardment": [["isr_drone",6,-3.0],["isr_drone",6,0.0],["isr_drone",6,3.0],["drone_vehicle",3,-3.0],["drone_vehicle",3,-1.0],
		["drone_vehicle",3,1.0],["drone_vehicle",3,3.0],["jet",0,-5.0],["jet",0,5.0],["infantry",-2,-1.0],["infantry",-2,1.0],
		["artillery",-4,-3.0],["artillery",-4,-1.0],["artillery",-4,1.0],["artillery",-4,3.0]],
	"armor_open": _ARMOR_OPEN,
	"balanced_open": _ARMOR_OPEN + [["infantry",-3.3,-2.8],["infantry",-3.3,-0.95],["infantry",-3.3,0.95],["infantry",-3.3,2.8]],
}

static func is_template(shape: String) -> bool:
	return TEMPLATES.has(shape)

# Level 2-3 formations also need a Commander riding in the group.
static func needs_commander(shape: String) -> bool:
	return int(LEVELS.get(shape,0)) >= 2

# One offset per unit (in `roles` order) for a role-slot layout, centred on the order point.
static func template_offsets(shape: String, roles: Array, facing: Vector2, spacing: float) -> Array[Vector2]:
	return layout_offsets(TEMPLATES[shape],roles,facing,spacing)

# Player Trained (Level 3): up to three layouts the player arranged and named at a Training Complex, stored as
# [role, forward, lateral] slots in unit-spacing steps relative to the facing, and placed like any role-slot layout.
const TRAINED := ["trained_1","trained_2","trained_3"]
static func is_trained(shape: String) -> bool:
	return TRAINED.has(shape)

static func snapshot_slots(positions: Array, roles: Array, facing: Vector2, spacing: float) -> Array:
	var forward := facing.normalized() if facing.length() > 0.0001 else Vector2.LEFT
	var right := Vector2(-forward.y,forward.x)
	var centre := Vector2.ZERO
	for point: Vector2 in positions: centre += point
	centre /= maxf(1.0,positions.size())
	var slots: Array = []
	for i in positions.size():
		var d: Vector2 = positions[i]-centre
		slots.append([roles[i],snappedf(d.dot(forward)/spacing,0.01),snappedf(d.dot(right)/spacing,0.01)])
	return slots

static func layout_offsets(slots_list: Array, roles: Array, facing: Vector2, spacing: float) -> Array[Vector2]:
	var forward := facing.normalized() if facing.length() > 0.0001 else Vector2.LEFT
	var right := Vector2(-forward.y,forward.x)
	var cells := {}
	var lowest := 0.0
	for slot: Array in slots_list:
		if not cells.has(slot[0]): cells[slot[0]] = []
		cells[slot[0]].append(Vector2(slot[1],slot[2]))
		lowest = minf(lowest,slot[1])
	var placed := {}
	var spare: Array = []
	var seen := {}
	for role: String in roles:
		if seen.has(role): continue
		seen[role] = true
		var members: Array = []
		for i in roles.size():
			if roles[i] == role: members.append(i)
		var slots: Array = cells.get(role,[])
		slots.sort_custom(func(a,b): return a.y < b.y or (a.y == b.y and a.x > b.x))
		var n := members.size()
		var m := slots.size()
		for k in n:
			if m > 0 and n <= m:
				placed[members[k]] = slots[roundi((m-1)*0.5) if n == 1 else roundi(k*(m-1)/float(n-1))]
			elif k < m:
				placed[members[k]] = slots[k]
			else:
				spare.append(members[k])
	var row := 0
	var column := 0
	for unit in spare:
		placed[unit] = Vector2(lowest-1.0-row,(column-2.5)*1.0)
		column += 1
		if column == 6:
			column = 0
			row += 1
	var centre := Vector2.ZERO
	for unit in placed: centre += placed[unit]
	centre /= maxf(1.0,placed.size())
	var out: Array[Vector2] = []
	for i in roles.size():
		var cell: Vector2 = placed.get(i,centre)-centre
		out.append(forward*cell.x*spacing+right*cell.y*spacing)
	return out

# Unit roles on the deck's slides (user, 2026-11-22): technicals, armored cars, APCs and fighting vehicles are
# cavalry; tanks are armor; Rifle infantry is infantry; everything else keeps its own role.
const CAVALRY := ["technical","anti_armor","engineer_technical","apc","bmp2","bradley"]
static func role_of(unit: Dictionary) -> String:
	if unit.get("commander_officer",false): return "commander"
	var variant: String = unit.get("variant","")
	if unit.get("drone_role","") != "": return "attack_drone" if unit.drone_role == "fpv" else "isr_drone"
	if unit.get("has_drone",false) and variant != "drone_infantry": return "drone_vehicle"
	if variant == "abrams": return "armor"
	if variant == "apache": return "apache"
	if variant == "f18": return "jet"
	if variant in ["ew_vehicle","breacher"]: return "support" # The Breaching Vehicle rides beside EW (user, 2026-11-26).
	if variant in CAVALRY or unit.get("kind","") in ["armored_car","technical"]: return "cavalry"
	if unit.get("artillery") != null or unit.get("kind","") in ["105mm","M777","mortar"]: return "artillery"
	if unit.get("kind","") == "rifle": return "infantry"
	return "support"
const KILLS := [0,1,5,15]
# Shapes that run a scripted behaviour for their group while it holds the formation.
const SCRIPTS := {"tactical_bombardment":"tactical_bombardment","left_flank":"left_flank","right_flank":"right_flank","strategic_bombardment":"strategic_bombardment"}
const TAGS := {"tactical_bombardment":"TB","left_flank":"FL","right_flank":"FR","strategic_bombardment":"SB"}

# Level 3 flanks (user's deck): the group splits by role into an engaging part and a flanking part of about a quarter
# (user, 2026-11-27; was half). Artillery, Apache and ISR drones (and the Commander) always stay with the engaging part.
const ENGAGE_ONLY := ["artillery","apache","isr_drone","commander"]
static func is_flank(shape: String) -> bool:
	return shape == "left_flank" or shape == "right_flank"

# -1 = flankers go left of the facing, +1 = right.
static func flank_side(shape: String) -> int:
	return -1 if shape == "left_flank" else 1

# One bool per unit (in `roles` order): true = flanking. Flankers are a quarter of everyone, rounded, and at least one
# from two units up (half was tried in the fire-and-maneuver trials, 2026-12-14: it left too thin a base of fire); artillery, Apache, ISR drones and the Commander always engage, so the flankers come from the other
# roles, each giving in proportion to its numbers (largest remainders get the spares).
# Against a stationary defender the AI sends a larger share (Combat.AI_FLANK_DEFENDER_SHARE): 2 of 5 traded 1.39/1.72 vs hold, 1 of 4 at most 1.0/1.52
# (fire-and-maneuver trials, user 2026-12-15). In a meeting engagement a larger share lost more, so it stays a quarter.
const FLANK_SHARE := 0.25
static func flank_halves(roles: Array, share := FLANK_SHARE) -> Array:
	var out := []
	out.resize(roles.size())
	out.fill(false)
	var by_role := {}
	var order: Array = []
	var eligible := 0
	for i in roles.size():
		var role: String = roles[i]
		if ENGAGE_ONLY.has(role): continue
		if not by_role.has(role):
			by_role[role] = []
			order.append(role)
		by_role[role].append(i)
		eligible += 1
	var want := mini(eligible,maxi(1,roundi(roles.size()*share))) if roles.size() >= 2 else 0
	if want <= 0: return out
	var give := {}
	var given := 0
	var remainders: Array = []
	for role: String in order:
		var exact: float = by_role[role].size()*float(want)/eligible
		give[role] = int(floor(exact))
		given += give[role]
		remainders.append([role,exact-floor(exact),order.find(role)])
	remainders.sort_custom(func(a,b): return a[1] > b[1] or (a[1] == b[1] and a[2] < b[2]))
	for entry: Array in remainders:
		if given >= want: break
		give[entry[0]] += 1
		given += 1
	for role: String in order:
		var members: Array = by_role[role]
		for k in range(members.size()-give[role],members.size()): out[members[k]] = true
	return out

# Engaging part in a line across the order point; flanking part carries the same line on to `side`. Tighter than the
# other formations: spread out, the defenders all pile onto the middle pinner.
const FLANK_SPACING := 4.0 # Map units.
static func flank_offsets(shape: String, roles: Array, facing: Vector2, spacing := FLANK_SPACING) -> Array[Vector2]:
	var forward := facing.normalized() if facing.length() > 0.0001 else Vector2.LEFT
	var right := Vector2(-forward.y,forward.x)
	var halves := flank_halves(roles)
	var engage: Array = []
	var flank: Array = []
	for i in roles.size():
		(flank if halves[i] else engage).append(i)
	var columns_e := mini(maxi(engage.size(),1),6)
	var columns_f := mini(maxi(flank.size(),1),6)
	var gap := (columns_e-1)*0.5+(columns_f-1)*0.5+1.0
	var out: Array[Vector2] = []
	out.resize(roles.size())
	for half in [[engage,columns_e,0.0],[flank,columns_f,flank_side(shape)*gap]]:
		var list: Array = half[0]
		var columns: int = half[1]
		for k in list.size():
			var row := k/columns
			var in_row := mini(columns,list.size()-row*columns)
			var lateral: float = half[2]+(k%columns-(in_row-1)*0.5)
			out[list[k]] = forward*-row*spacing+right*lateral*spacing
	return out

static func unlocked_level(advisors: int, complex_level: int, best_kills: int) -> int:
	var level := 0
	if advisors >= 1 and complex_level >= 1 and best_kills >= KILLS[1]: level = 1
	else: return 0
	if advisors >= 2 and best_kills >= KILLS[2]: level = 2
	else: return level
	if complex_level >= 2 and best_kills >= KILLS[3]: level = 3
	return level

static func available(level: int) -> Array:
	return ORDER.filter(func(shape): return int(LEVELS[shape]) <= level)

# What is still missing for `shape`, or "" when it is unlocked.
static func requirement(shape: String, advisors: int, complex_level: int, best_kills: int) -> String:
	var need: int = LEVELS.get(shape,0)
	var level := unlocked_level(advisors,complex_level,best_kills)
	if need <= level: return ""
	var missing: Array[String] = []
	if need >= 1:
		if advisors < 1: missing.append("Embassy advisors L1")
		if complex_level < 1: missing.append("Military Training Complex")
	if need >= 2 and advisors < 2: missing.append("Embassy advisors L2")
	if need >= 3 and complex_level < 2: missing.append("upgraded Training Complex")
	if best_kills < KILLS[need]: missing.append("a Commander with %d kill%s (best %d)" % [KILLS[need],"" if KILLS[need] == 1 else "s",best_kills])
	return "Needs " + ", ".join(missing)

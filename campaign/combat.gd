extends RefCounted

# Direct-fire accuracy, suppression, cover and experience (design agreed with the
# user 2026-11-14; tuning answers the same day). Pure rules: the theatre combat in
# `campaign/forces.gd` rolls the dice and keeps the state on each formation.
#
# - One simulated projectile per living member per volley, aimed at the target's
#   current position (no lead). A hit does damage on arrival; a miss scatters up to
#   MISS_SCATTER_M from the aim point and is a near miss within NEAR_MISS_M.
# - Per-hit damage is scaled so a Level 1 company firing at a stationary target in
#   the open keeps the sheet's damage per second (user choice "keep current DPS").
# - Suppression: hits and near misses are events. When the events of the last
#   EFFECTIVE_WINDOW seconds reach half the target's living members, the meter
#   rises at the profile's build rate to its cap; once no event has arrived for
#   FIRE_STOPPED seconds, or fire is too thin, it recovers. The meter
#   maps 1:1 to the accuracy and movement-speed penalty (meter 30 = -30%).
#   Recruited companies on either side use the Level 1/2/3 profiles; formations without experience
#   (town garrisons, raiders) use the sheet's general infantry baseline.
#   Infantry and unarmored ground vehicles can be suppressed; armor protects vehicle crews.
# - Cover cuts both hit chance and suppression received. Engineer works (bunker,
#   dug-in, wall) are always used; mountains, hills and buildings are used with a
#   chance that grows with experience. Buildings also hard-block sight and fire.
#   Woods (user, 2026-11-27): only infantry get woods cover. None while moving; once
#   still for WOODS_SETTLE_SECONDS (by level, workbook) they always use it.

static var NEAR_MISS_M := 5.0
static var MISS_SCATTER_M := 15.0
const HIT_SPREAD_M := 4.0 # Visual only: where a hit lands among the target's members.
static var MOVING_TARGET := 0.7
static var EFFECTIVE_WINDOW := 5.0
const FIRE_STOPPED := 1.0 # No event for this long means the fire has stopped: recovery starts.
# (The theatre passes 1.25 volley intervals instead, so a slower fire rate does not read as stopped.)
const PROJECTILE_SPEED_M := 600.0 # Matches the world's tracer speed, so tracers land when the hit does.
static var MAX_HIT_CHANCE := 0.98
static var HILL_ACCURACY := 1.15
static var ELEVATION_CAP_M := 15.0
static var ELEVATION_ACCURACY := 0.2
static var ELEVATION_RANGE := 0.15
static var ELEVATION_PROTECTION := 0.25
static var TRENCH_CLIMB_SECONDS := 2.0
static var VEHICLE_SUPPRESSION_WEIGHT := 0.5
static var INFANTRY_BUILD := 10.0
static var INFANTRY_L2_BUILD := 5.0
static var INFANTRY_L3_BUILD := 3.0
static var INFANTRY_CAP := 50.0
static var INFANTRY_RECOVER := 50.0/15.0
const SUPPRESSION_SOURCE_SECONDS := 2.0
const SAME_SPACE_RADIUS := 3.0 # Map units (about 12 m): friendly units this close to a unit under fire are suppressed too.
const SAME_SPACE_SHARE := 0.5 # Of the round's suppression weight.
const ACTIVE_SHOOTER_SECONDS := 2.0
static var WOODS_EDGE_SIGHT_M := 25.0
static var WOODS_FIRE_REVEAL_SECONDS := 3.0
static var FULL_ACCURACY_RANGE := 0.25 # Share of weapon range with full accuracy.
static var MAX_RANGE_ACCURACY := 0.5 # Accuracy multiplier at maximum weapon range.
static var FORTIFIED_DRONE_HIT := 0.8
static var FORTIFIED_APACHE_GUN_HIT := 0.4
static var FORTIFIED_APACHE_MISSILE_HIT := 0.8
static var FORTIFIED_AIR_DAMAGE_SCALE := 0.5
static var AIR_SUPPRESSION_WEIGHT := 6.0

const XP_LEVELS := [0.0, 100.0, 300.0] # Total XP to reach Level 1, 2, 3.
const ACCURACY_BY_LEVEL := [1.0, 1.15, 1.3]
const COVER_USE_BY_LEVEL := [0.6, 0.8, 0.95]
static var BASELINE := {"build":10.0, "cap":50.0, "recover":50.0/15.0}
const PROFILES := [
	{"build":10.0, "cap":50.0, "recover":50.0/15.0},
	{"build":5.0, "cap":37.5, "recover":5.0},
	{"build":3.0, "cap":30.0, "recover":100.0/15.0},
]
# Share of hit chance and suppression removed when the cover is used.
static var COVER := {"Hills":0.2, "Woods":0.3, "Mountain":0.4, "Building":0.5, "Wall":0.5, "Dug in":0.5, "Trench":0.5, "Bunker":0.75}
const ALWAYS_USED := ["Wall", "Dug in", "Trench", "Bunker", "Woods"] # No chance roll.
static var WOODS_SETTLE_SECONDS := [3.0, 2.0, 1.0] # Seconds still before infantry get woods cover: Level 1 (no rank), 2, 3.
const SETTLE_DRIFT := 2.0 # Map units a squad may shift and still count as stationary.
const BUILDING_COVER_REACH := 6.0 # map units (25 m) from a building's footprint.
const KILL_XP := {"infantry":10.0, "unarmored":20.0, "armored":30.0, "building":20.0}

# Defaults where a formation has no sheet value.
const DEFAULT_ACCURACY := {"rifle":0.5, "technical":0.6, "armored_car":0.6}
const MEMBERS := {"rifle":12, "technical":4, "armored_car":4, "large_drone":1, "mortar":4, "105mm":4, "M777":4}

static func apply_settings(settings: Dictionary) -> void:
	TRENCH_CLIMB_SECONDS = maxf(0.0,settings.get("trench_climb_seconds",2.0))
	ELEVATION_CAP_M = maxf(0.1,settings.get("elevation_cap_m",15.0))
	ELEVATION_ACCURACY = maxf(0.0,settings.get("elevation_accuracy",0.2))
	ELEVATION_RANGE = maxf(0.0,settings.get("elevation_range",0.15))
	ELEVATION_PROTECTION = clampf(settings.get("elevation_protection",0.25),0.0,1.0)
	HILL_ACCURACY = maxf(0.0,settings.get("hill_accuracy",1.15))
	COVER.Hills = clampf(settings.get("hill_cover",0.2),0.0,1.0)
	VEHICLE_SUPPRESSION_WEIGHT = maxf(0.0,settings.get("vehicle_suppression_weight",0.5))
	MOVING_TARGET = clampf(settings.get("moving_target_accuracy",0.7),0.0,1.0)
	MAX_HIT_CHANCE = clampf(settings.get("max_hit_chance",0.98),0.0,1.0)
	NEAR_MISS_M = maxf(0.0,settings.get("near_miss_m",5.0))
	MISS_SCATTER_M = maxf(0.0,settings.get("miss_scatter_m",15.0))
	EFFECTIVE_WINDOW = maxf(0.01,settings.get("suppression_window",5.0))
	INFANTRY_BUILD = maxf(0.0,settings.get("infantry_suppression_build",10.0))
	INFANTRY_L2_BUILD = maxf(0.0,settings.get("infantry_l2_suppression_build",5.0))
	INFANTRY_L3_BUILD = maxf(0.0,settings.get("infantry_l3_suppression_build",3.0))
	INFANTRY_CAP = clampf(settings.get("infantry_suppression_cap",50.0),0.0,50.0)
	INFANTRY_RECOVER = maxf(0.0,settings.get("infantry_suppression_recover",50.0/15.0))
	BASELINE = {"build":maxf(0.0,settings.get("general_suppression_build",10.0)),
		"cap":clampf(settings.get("general_suppression_cap",50.0),0.0,50.0),
		"recover":maxf(0.0,settings.get("general_suppression_recover",50.0/15.0))}
	WOODS_EDGE_SIGHT_M = maxf(0.0,settings.get("woods_edge_sight_m",25.0))
	WOODS_FIRE_REVEAL_SECONDS = maxf(0.0,settings.get("woods_fire_reveal_seconds",3.0))
	FORTIFIED_DRONE_HIT = clampf(settings.get("fortified_drone_hit",0.8),0.0,1.0)
	FORTIFIED_APACHE_GUN_HIT = clampf(settings.get("fortified_apache_gun_hit",0.4),0.0,1.0)
	FORTIFIED_APACHE_MISSILE_HIT = clampf(settings.get("fortified_apache_missile_hit",0.8),0.0,1.0)
	FORTIFIED_AIR_DAMAGE_SCALE = clampf(settings.get("fortified_air_damage_scale",0.5),0.0,1.0)
	AIR_SUPPRESSION_WEIGHT = maxf(0.0,settings.get("air_suppression_weight",6.0))
	WOODS_SETTLE_SECONDS = [maxf(0.0,settings.get("woods_settle_seconds",3.0)),
		maxf(0.0,settings.get("woods_settle_l2_seconds",2.0)),maxf(0.0,settings.get("woods_settle_l3_seconds",1.0))]
	FULL_ACCURACY_RANGE = clampf(settings.get("full_accuracy_range",0.25),0.0,1.0)
	MAX_RANGE_ACCURACY = clampf(settings.get("max_range_accuracy",0.5),0.0,1.0)


static func level(xp: float) -> int:
	var result := 1
	for i in XP_LEVELS.size():
		if xp >= XP_LEVELS[i]:
			result = i+1
	return result


# Recruited companies carry "xp"; anything without it has no experience level.
static func has_level(unit: Dictionary) -> bool:
	return unit.has("xp")


static func unit_level(unit: Dictionary) -> int:
	return level(float(unit.xp)) if has_level(unit) else 1


static func profile(unit: Dictionary) -> Dictionary:
	if not has_level(unit):
		return BASELINE
	var lvl := unit_level(unit)
	var base: Dictionary = PROFILES[lvl-1]
	var build := INFANTRY_BUILD if lvl == 1 else (INFANTRY_L2_BUILD if lvl == 2 else INFANTRY_L3_BUILD)
	return {"build":build,"cap":base.cap*INFANTRY_CAP/50.0,"recover":base.recover*INFANTRY_RECOVER/(50.0/15.0)}


static func members(unit: Dictionary) -> int:
	return int(unit.get("members",MEMBERS.get(unit.get("kind",""),1)))


static func alive_members(unit: Dictionary) -> int:
	var count := members(unit)
	return clampi(ceili(count*float(unit.hp)/maxf(float(unit.max_hp),0.001)),0,count)


static func accuracy(unit: Dictionary) -> float:
	return clampf(float(unit.get("accuracy",DEFAULT_ACCURACY.get(unit.get("kind",""),0.5))),0.01,1.0)


static func suppressible(unit: Dictionary) -> bool:
	var kind: String = unit.get("kind","")
	return kind == "rifle" or (kind in ["technical","armored_car","mortar","105mm","M777","delivery_truck"] and float(unit.get("armor",1.0 if kind == "armored_car" else 0.0)) <= 0.0)


static func tunnel_vision(unit: Dictionary) -> bool:
	return suppressible(unit) and unit.get("kind","") != "delivery_truck" and float(unit.get("suppression",0.0)) > 0.0


static func vision_degrees(unit: Dictionary) -> float:
	if not tunnel_vision(unit): return 360.0
	return lerpf(360.0,60.0,clampf(float(unit.suppression)/maxf(float(profile(unit).cap),0.001),0.0,1.0))


static func within_vision(unit: Dictionary, point: Vector2) -> bool:
	var direction: Vector2 = unit.get("suppression_direction",unit.get("watch_direction",Vector2.LEFT))
	return absf(direction.angle_to(unit.position.direction_to(point))) <= deg_to_rad(vision_degrees(unit)*0.5)+0.000001


# Keep the last source direction during recovery; ties retain the existing source.
static func step_sources(unit: Dictionary, clock: float) -> void:
	var sources: Array = unit.get("suppression_sources",[])
	var weights := {}
	var positions := {}
	for i in range(sources.size()-1,-1,-1):
		var source: Array = sources[i]
		if clock-float(source[0]) > SUPPRESSION_SOURCE_SECONDS:
			sources.remove_at(i)
		else:
			weights[source[1]] = float(weights.get(source[1],0.0))+float(source[2])
			if not positions.has(source[1]): positions[source[1]] = source[3]
	if sources.is_empty(): unit.erase("suppression_sources")
	else: unit["suppression_sources"] = sources
	var strongest: String = unit.get("suppression_source","")
	var strength := float(weights.get(strongest,0.0))
	for id: String in weights:
		if float(weights[id]) > strength+0.000001:
			strongest = id
			strength = weights[id]
	if strength > 0.0 and not unit.position.is_equal_approx(positions[strongest]):
		unit["suppression_source"] = strongest
		unit["suppression_direction"] = unit.position.direction_to(positions[strongest])


static func penalty(unit: Dictionary) -> float:
	return clampf(float(unit.get("suppression",0.0))/100.0,0.0,0.5) if suppressible(unit) else 0.0


static func cover_use(unit: Dictionary) -> float:
	return COVER_USE_BY_LEVEL[unit_level(unit)-1]


# Direct fire from infantry and vehicles (user, 2026-11-27): full accuracy to FULL_ACCURACY_RANGE of the weapon's
# range, then falling in a straight line to MAX_RANGE_ACCURACY at maximum range.
static func range_accuracy(distance: float, reach: float) -> float:
	var near := reach*FULL_ACCURACY_RANGE
	if distance <= near:
		return 1.0
	return lerpf(1.0,MAX_RANGE_ACCURACY,clampf((distance-near)/maxf(reach-near,0.001),0.0,1.0))


static func hit_chance(shooter: Dictionary, moving_target: bool, cover: float, terrain := 1.0) -> float:
	var chance: float = accuracy(shooter) * ACCURACY_BY_LEVEL[unit_level(shooter)-1] \
		* (1.0+float(shooter.get("training",0.0))) * (1.0-penalty(shooter)) * (1.0-cover) * terrain
	if moving_target:
		chance *= MOVING_TARGET
	return clampf(chance,0.0,MAX_HIT_CHANCE)


# Damage of one hit so that `rate` (damage per second for the whole formation)
# is delivered at the shooter's base accuracy with every member firing.
static func damage_per_hit(shooter: Dictionary, rate: float, interval: float) -> float:
	return rate*(1.0+float(shooter.get("training",0.0)))*interval/(maxf(members(shooter),1)*accuracy(shooter))


# Advance the meter by `delta` seconds; prunes events older than the window.
static func step_suppression(unit: Dictionary, clock: float, delta: float, stopped := FIRE_STOPPED) -> void:
	if not suppressible(unit):
		return
	var events: Array = unit.get("fire_events",[])
	if events.is_empty() and unit.get("suppression_sources",[]).is_empty() and float(unit.get("suppression",0.0)) <= 0.0:
		# Unfired-on and unsuppressed: the same writes as the full pass below, without its lookups.
		unit.erase("suppression_sources")
		unit["fire_events"] = events
		unit["suppression"] = 0.0
		unit.erase("suppression_direction")
		unit.erase("suppression_source")
		return
	step_sources(unit,clock)
	var total := 0.0
	var weighted_rate := 0.0
	var latest := -INF
	for i in range(events.size()-1,-1,-1):
		if clock-float(events[i][0]) > EFFECTIVE_WINDOW:
			events.remove_at(i)
		else:
			var weight := float(events[i][1])
			var rate := float(events[i][2]) if events[i].size() > 2 else 1.0
			total += weight
			weighted_rate += weight*rate
			latest = maxf(latest,float(events[i][0]))
	unit["fire_events"] = events
	var rules: Dictionary = profile(unit)
	var meter := float(unit.get("suppression",0.0))
	if total > 0.0 and total >= alive_members(unit)*0.5 and clock-latest <= stopped:
		var rate_scale := clampf(weighted_rate/total,0.0,1.0)
		meter = minf(meter+rules.build*rate_scale*delta,maxf(rules.cap,meter))
	else:
		meter -= rules.recover*delta
	unit["suppression"] = clampf(meter,0.0,rules.cap)
	if unit.suppression <= 0.0:
		unit.erase("suppression_direction")
		unit.erase("suppression_source")


static func add_event(unit: Dictionary, clock: float, weight: float, rate_scale := 1.0, source := "", from := Vector2.ZERO) -> void:
	if not suppressible(unit) or weight <= 0.0:
		return
	var events: Array = unit.get("fire_events",[])
	events.append([clock,weight*(1.0 if unit.get("kind","") == "rifle" else VEHICLE_SUPPRESSION_WEIGHT),clampf(rate_scale,0.0,1.0)])
	unit["fire_events"] = events
	if source != "":
		var sources: Array = unit.get("suppression_sources",[])
		sources.append([clock,source,weight,from])
		unit["suppression_sources"] = sources

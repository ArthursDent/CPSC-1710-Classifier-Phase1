extends RefCounted

# Match-wide research: output goes straight into one project, never into a bank.
const Data = preload("res://campaign/production_data.gd")
const NODES := {
	"mobile_radar":{"name":"Mobile Radar","branch":"Vehicles","tier":3,"requires":"drone_defense","cost":120,"effect":"Unlocks an unarmed radar vehicle at Vehicle Factory Level 2. Detects airborne aircraft and UAVs at 2.5 times normal sight, through terrain and smoke. Reports enemy artillery and mortar firing positions within radar range for 30 seconds; markers do not track guns."},
	"yoyo":{"name":"Yo-Yo Ops","branch":"Drones","tier":1,"requires":"","cost":60,"effect":"A searching ISR drone nearly out of flight time is relieved by another stopped drone unit in range."},
	"eyes":{"name":"Eyes Everywhere","branch":"Drones","tier":2,"requires":"yoyo","cost":90,"effect":"Drone units can keep two ISR drones up. Each uses one from stock."},
	"gps_hardened":{"name":"GPS-Hardened Drones","branch":"Drones","tier":2,"requires":"yoyo","cost":90,"effect":"Each Electronic Warfare shot at your drone has a 25% chance to do nothing."},
	"ground_control":{"name":"Mobile Ground Control Station","branch":"Drones","tier":3,"requires":"eyes","cost":120,"effect":"Drone units can move at half speed while their drones are up. They still stop to launch."},
	"thermals":{"name":"Improved Thermals","branch":"Drones","tier":3,"requires":"eyes","cost":120,"effect":"ISR drones see infantry in woodland within half their sight radius."},
	"radio_relay":{"name":"Radio Relay ISR","branch":"Drones","tier":3,"requires":"gps_hardened","cost":120,"effect":"An attack drone within 150 of a friendly ISR drone gets 50% more range."},
	"thermobaric":{"name":"Thermobaric Charges","branch":"Drones","tier":3,"requires":"gps_hardened","cost":120,"effect":"Small attack drones deal 50% more damage to troops in trenches and bunkers."},
	"air_jammer":{"name":"Airborne Jammer","branch":"Drones","tier":4,"requires":"radio_relay","cost":180,"effect":"Medium and large ISR drones drop a jammer that shoots down enemy small drones for 30 seconds. Uses one small ISR drone."},
	"fiber_fpv":{"name":"Fiber-FPV","branch":"Drones","tier":4,"requires":"radio_relay","cost":180,"effect":"New small attack launch: immune to Electronic Warfare and Jammers, 25% shorter range."},
	"marsupial":{"name":"Marsupial","branch":"Drones","tier":4,"requires":"thermobaric","cost":180,"effect":"A large ISR drone drops two small attack drones from stock, once per flight."},
	"woodland_mobility":{"name":"Woodland Mobility","branch":"Vehicles","tier":1,"requires":"","cost":60,"effect":"Ground vehicles move twice as fast in woodland. Road and open-ground speeds are unchanged."},
	"vehicle_scout":{"name":"Bradley/Abrams Scout Drone","branch":"Vehicles","tier":2,"requires":"woodland_mobility","cost":90,"effect":"Bradley and Abrams formations can launch one small ISR drone from stock. Stop to launch and remain stopped until it returns. Uses normal small ISR endurance, sight and range."},
	"vehicle_airlift":{"name":"Chinook Vehicle Transport","branch":"Vehicles","tier":3,"requires":"vehicle_scout","cost":120,"effect":"A landed Chinook can carry one empty Technical, Anti-Armor Technical, Engineer Technical or EW Vehicle formation instead of troops. Land to unload; no heavy vehicles or nested cargo."},
	"drone_defense":{"name":"Active Drone Defense","branch":"Vehicles","tier":2,"requires":"woodland_mobility","cost":90,"effect":"Ground vehicles automatically attempt to destroy one visible hostile small drone within 100 m every 2 seconds, with a 50% hit chance. No ammunition cost."},
	"vehicle_ammo_cache":{"name":"Vehicle Ammunition Cache","branch":"Vehicles","tier":3,"requires":"drone_defense","cost":120,"effect":"Armed ground vehicles carry one spare full reload of ammunition onboard and reload automatically in the field when empty."},
	"machine_gun":{"name":"Machine-Gun Attachment","tier":1,"requires":"","cost":60,"effect":"Purchase machine guns: +50% personnel damage after deploying."},
	"shock":{"name":"Shock Troop Equipment","tier":2,"requires":"machine_gun","cost":90,"effect":"Purchase body armour: 10% less incoming infantry damage."},
	"raider":{"name":"Raider Training","tier":2,"requires":"machine_gun","cost":90,"effect":"Infantry move 25% faster in woodland and can assault from helicopters."},
	"grenades":{"name":"Grenade Training","tier":3,"requires":"shock","cost":120,"effect":"Purchase one grenade per soldier: 50 damage, 5 m blast. Resupply required."},
	"specialist":{"name":"Specialist Weapons","tier":3,"requires":"shock","cost":180,"effect":"Purchase Javelin, Stinger and Jammer equipment. Javelin and Stinger need resupply."},
	"cqb":{"name":"Close-Quarters Battle","tier":3,"requires":"shock","cost":120,"effect":"Infantry deal +25% damage inside a quarter of rifle range."},
	"fast_rope":{"name":"Fast-Rope Insertion","tier":3,"requires":"raider","cost":120,"effect":"Unload infantry from a hovering helicopter into woodland."},
	"airborne_drones":{"name":"Airborne Drone Operations","tier":3,"requires":"raider","cost":180,"effect":"Drone Infantry can launch and recover small drones while aboard a hovering helicopter."},
	"capacity":{"name":"Expanded Equipment Capacity","tier":4,"requires":"specialist","cost":240,"effect":"Each soldier can carry two different equipment items."},
	"sniper":{"name":"Sniper Teams","tier":4,"requires":"airborne_drones","cost":240,"effect":"Recruit attachable three-person sniper teams: double rifle range and reduced detection until firing."},
	"little_bird":{"name":"Little Bird","branch":"Aircraft","tier":1,"requires":"","cost":60,"effect":"Unlocks the fast Little Bird light helicopter at Helo Factory: carries 6 personnel."},
	"helicopter_ew":{"name":"Helicopter EW","branch":"Aircraft","tier":2,"requires":"little_bird","cost":90,"effect":"Airborne helicopters automatically jam hostile small drones within 120 m every 2 seconds (50% hit chance)."},
	"nap_of_the_earth":{"name":"Nap-of-the-Earth Flight","branch":"Aircraft","tier":2,"requires":"little_bird","cost":90,"effect":"Airborne helicopters cut enemy radar and sight detection distance in half."},
	"airstrip":{"name":"Airstrip","branch":"Aircraft","tier":1,"requires":"","cost":60,"effect":"Bulldozers can build an Airstrip: forward landing and refuelling for jets and transports."},
	"c130":{"name":"C-130 Transport","branch":"Aircraft","tier":2,"requires":"airstrip","cost":90,"effect":"Unlocks the unarmed C-130 transport at the Air Factory: carries 48 personnel."},
	"paratroopers":{"name":"Paratroopers","branch":"Aircraft","tier":3,"requires":"c130","cost":120,"effect":"A loaded C-130 can paradrop its companies. Jumpers are exposed and on enemy radar under canopy."},
	"jet_payload":{"name":"Jet Payload","branch":"Aircraft","tier":1,"requires":"","cost":60,"effect":"F/A-18 jets carry 2 additional bombs on underwing pylons."},
	"artillery_range":{"name":"Artillery Range Extension","branch":"Artillery","tier":1,"requires":"","cost":60,"effect":"105 mm and 155 mm artillery fire 15% farther. Mortars are unchanged."},
	"gps_munition":{"name":"GPS-Guided Munition","branch":"Artillery","tier":2,"requires":"artillery_range","cost":90,"effect":"105 mm and 155 mm HE fired at a moving unit lands with half the normal spread. Fire missions on a ground point are unchanged."},
	"jet_survivability":{"name":"Jet Survivability","branch":"Aircraft","tier":2,"requires":"jet_payload","cost":90,"effect":"F/A-18 jets carry ECM pods with a 50% chance to evade each surface-to-air shot."},
}
const GATES := [0,0,500,1500,3000]
const ITEMS := {
	"machine_gun":{"name":"Machine gun","node":"machine_gun","price":50},
	"body_armour":{"name":"Body armour","node":"shock","price":50},
	"grenades":{"name":"Grenades","node":"grenades","price":3},
	"javelin":{"name":"Javelin","node":"specialist","price":50},
	"stinger":{"name":"Stinger","node":"specialist","price":50},
	"sniper":{"name":"Sniper team (3 people)","node":"sniper","price":100},
}

var active := ""
var progress := {}
var completed := {}
var combat_score := 0.0

static func cost(id: String) -> float:
	return float(Data.SETTINGS.get("research_"+id+"_cost",NODES[id].cost))

static func gate(tier: int) -> float:
	return float(Data.SETTINGS.get("research_tier_%d_score" % tier,GATES[tier]))

static func item_price(item: String) -> float:
	return float(Data.SETTINGS.get("equipment_"+item+"_cost",ITEMS[item].price))

func has(id: String) -> bool:
	return bool(completed.get(id,false))

func project_error(id: String) -> String:
	if not NODES.has(id): return "Unknown technology"
	if has(id): return "Already researched"
	var required: String = NODES[id].requires
	if required != "" and not has(required): return "Needs "+NODES[required].name
	if combat_score < gate(NODES[id].tier): return "Needs %d combat score (%d earned)" % [ceili(gate(NODES[id].tier)),floori(combat_score)]
	return ""

func select(id: String) -> String:
	if id == "":
		active = ""
		return ""
	var error := project_error(id)
	if error == "": active = id
	return error

func step(delta: float, output: float) -> void:
	if not is_finite(delta) or delta <= 0.0 or active == "" or project_error(active) != "": return
	progress[active] = minf(cost(active),float(progress.get(active,0.0))+delta*maxf(0.0,output))
	if float(progress[active])+0.000001 >= cost(active):
		completed[active] = true
		active = "" # Any excess output is discarded.

func export_state() -> Dictionary:
	return {"active":active,"progress":progress.duplicate(),"completed":completed.duplicate(),"combat_score":combat_score}

static func state_error(state: Variant) -> String:
	if not state is Dictionary or not state.has_all(["active","progress","completed","combat_score"]): return "Missing research state"
	if not state.active is String or (state.active != "" and not NODES.has(state.active)): return "Invalid active research"
	if not state.progress is Dictionary or not state.completed is Dictionary: return "Invalid research projects"
	if typeof(state.combat_score) not in [TYPE_INT,TYPE_FLOAT] or not is_finite(float(state.combat_score)) or float(state.combat_score) < 0.0: return "Invalid combat score"
	for id: Variant in state.progress:
		var value: Variant = state.progress[id]
		if not NODES.has(id) or typeof(value) not in [TYPE_INT,TYPE_FLOAT] or not is_finite(float(value)) or float(value) < 0.0: return "Invalid research progress"
	for id: Variant in state.completed:
		if not NODES.has(id) or not state.completed[id] is bool: return "Invalid completed research"
	return ""

func import_state(state: Dictionary) -> void:
	active = state.active
	progress = state.progress.duplicate()
	completed = state.completed.duplicate()
	combat_score = state.combat_score

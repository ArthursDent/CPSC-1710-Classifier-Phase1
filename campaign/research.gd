extends RefCounted

# Match-wide research: output goes straight into one project, never into a bank.
const Data = preload("res://campaign/production_data.gd")
const NODES := {
	"woodland_mobility":{"name":"Woodland Mobility","branch":"Vehicles","tier":1,"requires":"","cost":60,"effect":"Ground vehicles move twice as fast in woodland. Road and open-ground speeds are unchanged."},
	"machine_gun":{"name":"Machine-Gun Attachment","tier":1,"requires":"","cost":60,"effect":"Purchase machine guns: +50% personnel damage after deploying."},
	"shock":{"name":"Shock Troop Equipment","tier":2,"requires":"machine_gun","cost":90,"effect":"Purchase body armour: 10% less incoming infantry damage."},
	"raider":{"name":"Raider Training","tier":2,"requires":"machine_gun","cost":90,"effect":"Infantry move 25% faster in woodland and can assault from helicopters."},
	"grenades":{"name":"Grenade Training","tier":3,"requires":"shock","cost":120,"effect":"Purchase one grenade per soldier: 50 damage, 5 m blast. Resupply required."},
	"specialist":{"name":"Specialist Weapons","tier":3,"requires":"shock","cost":180,"effect":"Purchase Javelin and Stinger equipment. Resupply required."},
	"cqb":{"name":"Close-Quarters Battle","tier":3,"requires":"shock","cost":120,"effect":"Infantry deal +25% damage inside a quarter of rifle range."},
	"fast_rope":{"name":"Fast-Rope Insertion","tier":3,"requires":"raider","cost":120,"effect":"Unload infantry from a hovering helicopter into woodland."},
	"airborne_drones":{"name":"Airborne Drone Operations","tier":3,"requires":"raider","cost":180,"effect":"Drone Infantry can launch and recover small drones while aboard a hovering helicopter."},
	"capacity":{"name":"Expanded Equipment Capacity","tier":4,"requires":"specialist","cost":240,"effect":"Each soldier can carry two different equipment items."},
	"sniper":{"name":"Sniper Teams","tier":4,"requires":"airborne_drones","cost":240,"effect":"Recruit attachable three-person sniper teams: double rifle range and reduced detection until firing."},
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

extends RefCounted

# Production buildings and the units they make. Transcribed from the user's
# design sheets (2026-11-13). These DEFAULT_ values are the fallback: the game
# overlays the balance workbook (campaign/balance.gd, balance/RTS Buildout.xlsx)
# onto the live BUILDINGS / PRODUCTS / WORKS below at startup and on F6.
# "inputs" lists every resource the sheet names; Diplomacy applies supported
# imported-material costs when a product is queued.
# "sheet" keeps the unmodelled columns (range/observation/armor are in the sheet's
# units, ~4 per map unit) so later rebalancing starts from the source numbers.
const DEFAULT_BUILDINGS := {
	"research_facility": {"name":"Research Facility", "cost":250.0, "seconds":60.0, "health":600.0, "size":Vector3(26,9,20),
		"color":Color("#597d85"), "inputs":["Gold","Personnel"], "products":[], "placeholder":true},
	"artillery_factory": {"name":"Artillery Facility", "cost":500.0, "seconds":60.0, "health":1000.0, "size":Vector3(32,10,20),
		"color":Color("#8a7d5f"), "inputs":["Gold","Personnel","Steel"], "products":["artillery_105","artillery_155"]},
	"munitions_foundry": {"name":"Advanced Munitions Foundry", "cost":400.0, "seconds":60.0, "health":800.0, "size":Vector3(26,12,20),
		"color":Color("#786750"), "inputs":["Gold"], "products":[], "requires":["steel_mill","chip_factory","refinery"]},
	"basic_munitions_facility": {"name":"Basic Munitions Facility", "cost":150.0, "seconds":30.0, "health":600.0, "size":Vector3(24,10,18),
		"color":Color("#7a6f5a"), "inputs":["Gold","Personnel"], "products":[], "placeholder":true},
	"ammo_cache": {"name":"Ammo Cache", "cost":25.0, "seconds":15.0, "health":200.0, "size":Vector3(10,4,10),
		"color":Color("#6c6b53"), "inputs":["Gold"], "products":[], "anywhere":true, "unstaffed":true, "placeholder":true},
	"barracks": {"name":"Barracks", "cost":100.0, "seconds":30.0, "health":600.0, "size":Vector3(26,9,16),
		"color":Color("#7b8a63"), "inputs":["Gold","Personnel"],
		"products":["infantry","engineer","drone_infantry","mortar_60","mortar_81","mortar_120","commander","sniper_team"]},
	"vehicle_factory": {"name":"Vehicle Factory", "cost":400.0, "seconds":60.0, "health":1000.0, "size":Vector3(32,10,20),
		"color":Color("#8a7d5f"), "inputs":["Gold","Personnel","Steel"],
		"products":["technical","anti_armor","engineer_technical","bmp2","apc","bradley","abrams","ew_vehicle","mobile_radar","breacher","s300"]},
	# Manned aircraft (user, 2026-11-18; planning/air-units.md). Costs are placeholders. Each factory needs a Vehicle Factory,
	# Refinery and Steel Mill; its products take one Steel like other heavy vehicles.
	"helo_factory": {"name":"Helo Factory", "cost":600.0, "seconds":60.0, "health":1000.0, "size":Vector3(34,10,26),
		"color":Color("#76806a"), "inputs":["Gold","Personnel","Steel"], "products":["chinook","apache","little_bird"],
		"requires":["vehicle_factory","refinery","steel_mill"], "placeholder":true},
	"air_factory": {"name":"Air Factory", "cost":800.0, "seconds":75.0, "health":1000.0, "size":Vector3(38,10,26),
		"color":Color("#6e7683"), "inputs":["Gold","Personnel","Steel"], "products":["f18","c130"],
		"requires":["vehicle_factory","refinery","steel_mill"], "placeholder":true},
	# Forward airstrip (V2 proposal, user 2026-12-06; planning/version-2-technology-tree.md): a Bulldozer builds it on flat open
	# ground anywhere, with no outpost radius. Jets and the C-130 land, repair and rearm on its stand. 70 x 120 m footprint:
	# the Training Complex's width at twice its length. Health is a placeholder.
	"airstrip": {"name":"Airstrip", "research":"airstrip", "cost":250.0, "seconds":60.0, "health":800.0, "size":Vector3(70,4,120),
		"color":Color("#5a5d55"), "inputs":["Gold"], "products":[], "anywhere":true, "flat":true, "placeholder":true},
	"antiair_battery": {"name":"Anti-Air Battery", "cost":150.0, "seconds":40.0, "health":500.0, "size":Vector3(22,8,22),
		"color":Color("#657165"), "inputs":["Gold","Advanced Munitions"], "products":[]},
	# The ore mine and Miner Vehicle factory (2026-11-13 design; it replaced the Mining Facility): Miners
	# deliver gold here from a deposit, and it pays a slow baseline by itself. A Bulldozer places it
	# anywhere. Cost 250g (user, 2026-11-13); build time, health and size are placeholders until the workbook has a row.
	"gold_mine": {"name":"Gold Mine", "cost":250.0, "seconds":60.0, "health":600.0, "size":Vector3(20,8,16),
		"color":Color("#74705f"), "inputs":["Gold"], "products":["miner"], "includes":"miner"},
	# Resource chain (economy design, 2026-11-14): an Iron Mine is built beside an iron deposit, which it
	# claims, and includes one Miner. Miners haul Iron Ore to a Steel Mill, which refines it into Steel
	# for the shared stockpile. Costs, times and health are the agreed first-pass values.
	"iron_mine": {"name":"Iron Mine", "cost":250.0, "seconds":45.0, "health":600.0, "size":Vector3(20,8,16),
		"color":Color("#6d6a68"), "inputs":["Gold"], "products":["miner"], "includes":"miner", "deposit":"iron"},
	"steel_mill": {"name":"Steel Mill", "cost":250.0, "seconds":45.0, "health":800.0, "size":Vector3(26,12,20),
		"color":Color("#5f6872"), "inputs":["Gold"], "products":[], "requires":["iron_mine"]},
	# Rare Earth -> Semiconductor Chips (user, 2026-11-15; values mirror Iron -> Steel): the mine goes on a
	# mountain Rare Earth deposit ("mountain": it may stand on mountain terrain) and paves its own cell as a
	# road pad; the Chip Factory refines the Rare Earth its Miners haul in.
	"rare_earth_mine": {"name":"Rare Earth Mine", "cost":250.0, "seconds":45.0, "health":600.0, "size":Vector3(20,8,16),
		"color":Color("#6f6478"), "inputs":["Gold"], "products":["miner"], "includes":"miner", "deposit":"rare_earth", "mountain":true},
	"chip_factory": {"name":"Chip Factory", "cost":250.0, "seconds":45.0, "health":800.0, "size":Vector3(26,10,20),
		"color":Color("#5d6f6a"), "inputs":["Gold"], "products":[], "requires":["rare_earth_mine"]},
	# Fuel (user, 2026-11-15): Oil Wells go on any open ground ("anywhere": no outpost radius, no deposit)
	# and require a discovered reservoir plus built pipeline to a Refinery.
	"oil_well": {"name":"Oil Well", "cost":150.0, "seconds":30.0, "health":500.0, "size":Vector3(14,12,14),
		"color":Color("#4d4a44"), "inputs":["Gold"], "products":[], "anywhere":true},
	"refinery": {"name":"Oil Refinery", "cost":350.0, "seconds":45.0, "health":800.0, "size":Vector3(26,12,20),
		"color":Color("#6b6152"), "inputs":["Gold"], "products":[], "requires":["oil_well"]},
	# Military Training Complex (user, 2026-11-22): a large open drill ground. 350g/45s, one upgrade of 350g/30s.
	# Formation unlocks and player-trained formations use it; base stats and upgrade settings are in the workbook.
	"training_complex": {"name":"Military Training Complex", "cost":350.0, "seconds":45.0, "health":800.0, "size":Vector3(70,6,60),
		"color":Color("#6f7a55"), "inputs":["Gold"], "products":[]},
	# The centre point for loading Cargo Trucks and rail goods (planning/logistics-center.md). One per site.
	"logistics_center": {"name":"Logistics Center", "cost":350.0, "seconds":30.0, "health":1200.0, "size":Vector3(50,12,40),
		"color":Color("#7d7a66"), "inputs":["Gold","Steel"], "products":["cargo_truck"]},
	"embassy": {"name":"Embassy", "cost":250.0, "seconds":30.0, "health":600.0, "size":Vector3(20,8,16),
		"color":Color("#827b67"), "inputs":["Gold"], "products":[], "requires":["gold_mine"]},
	"construction_center": {"name":"Construction Center", "cost":500.0, "seconds":60.0, "health":2000.0, "size":Vector3(30,21,30),
		"color":Color("#8a7a4a"), "inputs":["Gold"],
		"products":["bulldozer"]},
	"rail_station": {"name":"Rail Station", "cost":250.0, "seconds":30.0, "health":800.0, "size":Vector3(34,13.2,64),
		"color":Color("#6b685c"), "inputs":["Gold"], "products":[], "anywhere":true},
	"uav_factory": {"name":"UAV Factory", "cost":250.0, "seconds":30.0, "health":500.0, "size":Vector3(20,7,14),
		"color":Color("#5f7f8a"), "inputs":["Gold","Rare Earth","Advanced Munitions"],
		"products":["uas_team_medium","uas_team_large"]},
}

# Products that consume no imported materials even when their building lists some
# (user, 2026-11-14: technicals, the Bulldozer and the Miner Vehicle need no Steel).
const NO_MATERIALS := ["technical","anti_armor","engineer_technical","bulldozer","breacher","miner"]

# "sim" maps a product onto simulation kinds: kind, optional flags.
# members are the sheet's formation size; health the sheet's formation health.
const DEFAULT_PRODUCTS := {
	"s300": {"name":"Anti-Air Vehicle (S300)", "cost":100.0, "seconds":30.0, "building":"vehicle_factory", "vehicle_level":3, "requires":[],
		"sim":{"kind":"technical","anti_air":true}, "members":4, "health":200.0, "personnel":4,
		"sheet":{"weapon":"Surface-to-air missile","damage":"Non-armor-piercing","attack":500,"shots_per_second":0.25,"rate":"0.25 per second",
			"armor":"unarmored","range":800,"observation":800,"targets":"UAVs","armor_pen":0,"movement":[80,70,10],"firing":"Fire while moving"}},
	"technical": {"name":"Technical", "cost":100.0, "seconds":30.0, "building":"vehicle_factory", "requires":[],
		"sim":{"kind":"technical"}, "members":4, "health":200.0, "personnel":4,
		"sheet":{"movement":[80.0,70.0,10.0],"weapon":"Machine gun","damage":"Non-armor-piercing","attack":5,"rate":"1.25 per second","shots_per_second":1.25,"armor":"unarmored","range":600,"observation":500,"targets":"Infantry, unarmored","armor_pen":0,"accuracy":60,"suppression":1}},
	"anti_armor": {"name":"Anti-Armor Technical", "cost":150.0, "seconds":40.0, "building":"vehicle_factory", "requires":[],
		"sim":{"kind":"technical","anti_armor":true}, "members":4, "health":200.0, "personnel":4,
		"sheet":{"movement":[70.0,70.0,10.0],"weapon":"Machine gun","damage":"Armor-piercing","attack":25,"rate":"1 per second","shots_per_second":1.0,"armor":"light armor","range":800,"observation":500,"targets":"Armored vehicles","armor_pen":50,"accuracy":60,"suppression":2}},
	# Engineer Technical Vehicle sheet (2026-11-13): builds engineer works. Cut-off cells:
	# movement units ("200 units p..."), firing condition ("Fire while...") and the
	# "Builds Eng..." column, read as engineer works.
	"engineer_technical": {"name":"Engineer Technical", "cost":100.0, "seconds":30.0, "building":"vehicle_factory", "requires":[],
		"sim":{"kind":"technical","engineer":true}, "members":4, "health":200.0, "personnel":4,
		"sheet":{"weapon":"Machine gun","damage":"Non-armor-piercing","attack":4,"rate":"1 per second","shots_per_second":1.0,"armor":"unarmored","range":600,"observation":500,"targets":"Infantry, unarmored","armor_pen":0,"accuracy":60,"suppression":1,"movement":[80.0,70.0,10.0],"firing":"Fire while moving","builds":"Engineer works"}},
	# Armored vehicles and artillery (sheets of 2026-11-13). Cut-off cells: movement units
	# ("180 units ..."), the BMP-2 target list ("Armored V..."), artillery firing condition
	# ("Must position"/"Must esta...") and area of effect. Target types are recorded, not enforced.
	"bmp2": {"name":"BMP-2", "cost":200.0, "seconds":40.0, "building":"vehicle_factory", "vehicle_level":2, "requires":[], "fuel_scale":1.5,
		"sim":{"kind":"armored_car"}, "members":4, "health":250.0, "personnel":8,
		"sheet":{"weapon":"Machine cannon","damage":"Armor-piercing","attack":20,"rate":"1 per second","shots_per_second":1.0,"armor":"light armor","range":800,"observation":500.0,"targets":"Armored vehicles","armor_pen":50,"accuracy":60,"suppression":2,"movement":[70.0,70.0,10.0],"firing":"Fire while moving"}},
	# Armored Personnel Carrier (user, 2026-11-18): BMP-2 hull, health, movement and sight with heavy armor and
	# the Technical's machine gun; carries 12 infantry members. Cost and time are PLACEHOLDERS (no workbook row yet).
	"apc": {"name":"Armored Personnel Carrier", "cost":250.0, "seconds":45.0, "building":"vehicle_factory", "vehicle_level":2, "requires":[], "placeholder":true, "capacity":12, "fuel_scale":1.5,
		"sim":{"kind":"armored_car"}, "members":4, "health":250.0, "personnel":8,
		"sheet":{"weapon":"Machine gun","damage":"Non-armor-piercing","attack":5,"rate":"1.25 per second","shots_per_second":1.25,"armor":"heavy armor","range":600,"observation":500.0,"targets":"Infantry, unarmored","armor_pen":0,"accuracy":60,"suppression":1,"movement":[70.0,70.0,10.0],"firing":"Fire while moving"}},
	# Aircraft (kind "large_drone" keeps them above ground rules: no terrain, walls or ground fire). Weapons arrive in a
	# later slice, so they are flagged unarmed for now; "ammo" is stored and restored on landing. Speeds are 1x / 1.5x / 3x a
	# Technical (70 open). "fuel_scale" multiplies vehicle Fuel burn; "landing" is the factory kind they rearm and repair at.
	"chinook": {"name":"Chinook Cargo Helicopter", "cost":300.0, "seconds":45.0, "building":"helo_factory", "requires":[], "placeholder":true,
		"capacity":24, "helicopter":true, "landing":"helo_factory", "fuel_scale":6.0, "ammo":{},
		"sim":{"kind":"large_drone","aircraft":true}, "members":1, "health":300.0, "personnel":8,
		"sheet":{"weapon":"None","damage":"None","attack":0,"rate":"none","shots_per_second":0.0,"armor":"light armor","range":0,"observation":1000,"targets":"None","armor_pen":0,"movement":[91,91,91],"firing":"None"}},
	"little_bird": {"name":"MH-6 Little Bird", "cost":160.0, "seconds":30.0, "building":"helo_factory", "requires":[], "research":"little_bird", "placeholder":true,
		"capacity":6, "helicopter":true, "landing":"helo_factory", "fuel_scale":3.0, "ammo":{},
		"sim":{"kind":"large_drone","aircraft":true}, "members":1, "health":150.0, "personnel":2,
		"sheet":{"weapon":"None","damage":"None","attack":0,"rate":"none","shots_per_second":0.0,"armor":"unarmored","range":0,"observation":1000,"targets":"None","armor_pen":0,"movement":[120,120,120],"firing":"None"}},
	"apache": {"name":"Apache Attack Helicopter", "cost":450.0, "seconds":60.0, "building":"helo_factory", "requires":[], "placeholder":true,
		"helicopter":true, "landing":"helo_factory", "fuel_scale":8.0, "ammo":{"hellfire":8},
		"weapons":[{"id":"chain_gun","kind":"gun","attack":10,"rate":1.25,"range":600,"targets":"Infantry, unarmored","pen":0,"accuracy":60},
			{"id":"hellfire","kind":"missile","attack":50,"rate":0.25,"range":1000,"targets":"Armored vehicles","pen":50,"ammo":"hellfire"}],
		"sim":{"kind":"large_drone","aircraft":true}, "members":1, "health":300.0, "personnel":4,
		"sheet":{"weapon":"Chain gun + Hellfire","damage":"Armor-piercing","attack":10,"rate":"1.25 per second","shots_per_second":1.25,"armor":"medium armor","range":600,"observation":1000,"targets":"Infantry, armored","armor_pen":0,"accuracy":60,"suppression":1,"movement":[136.5,136.5,136.5],"firing":"Fire while moving",
			"secondary":{"attack":50,"shots_per_second":0.25,"targets":"Armored vehicles","range":1000}}},
	# C-130 (V2 proposal, user 2026-12-06): unarmed, the F-18's health and speed, 300g/45s at the Air Factory. "4 units" is read
	# as four 12-member infantry companies (48 members). It parks in an Air Factory slot or on an Airstrip stand, boards and
	# unloads only while parked, and drops its riders by parachute in flight ("paradrop"). Fuel burn is a placeholder.
	"c130": {"name":"C-130 Transport Aircraft", "cost":300.0, "seconds":45.0, "building":"air_factory", "requires":[], "research":"c130", "placeholder":true,
		"capacity":48, "paradrop":true, "landing":"air_factory", "fuel_scale":10.0, "ammo":{},
		"sim":{"kind":"large_drone","aircraft":true}, "members":1, "health":200.0, "personnel":4,
		"sheet":{"weapon":"None","damage":"None","attack":0,"rate":"none","shots_per_second":0.0,"armor":"unarmored","range":0,"observation":1000,"targets":"None","armor_pen":0,"movement":[210,210,210],"firing":"None"}},
	"f18": {"name":"F/A-18 Strike Fighter", "cost":600.0, "seconds":75.0, "building":"air_factory", "requires":[], "placeholder":true,
		"landing":"air_factory", "fuel_scale":15.0, "ammo":{"bombs":2},
		"weapons":[{"id":"bomb","kind":"bomb","attack":150,"rate":0.5,"range":1000,"targets":"All types","pen":0,"blast_m":50.0,"ammo":"bombs"},
			{"id":"cannon","kind":"gun","attack":8,"rate":4.0,"range":600,"targets":"All types","pen":0,"accuracy":60,"air":true}],
		"sim":{"kind":"large_drone","aircraft":true}, "members":1, "health":200.0, "personnel":2,
		"sheet":{"weapon":"Bombs + cannon","damage":"Explosive","attack":150,"rate":"0.5 per second","shots_per_second":0.5,"armor":"unarmored","range":1000,"observation":1500,"targets":"All types","armor_pen":0,"accuracy":60,"movement":[210,210,210],"firing":"Fire while moving","blast_m":50.0,
			"secondary":{"attack":8,"shots_per_second":4.0,"targets":"All types","range":600}}},
	"bradley": {"name":"Bradley Fighting Vehicle", "cost":225.0, "seconds":40.0, "building":"vehicle_factory", "vehicle_level":2, "requires":[], "fuel_scale":1.5,
		"sim":{"kind":"armored_car"}, "members":4, "health":300.0, "personnel":8,
		"sheet":{"weapon":"Rocket","damage":"Armor-piercing","attack":25,"rate":"1 per second","shots_per_second":1.0,"armor":"medium armor","range":800,"observation":500.0,"targets":"Infantry, armored","armor_pen":50,"accuracy":60,"suppression":2,"movement":[70.0,70.0,10.0],"firing":"Fire while moving"}},
	"abrams": {"name":"Abrams Tank", "cost":350.0, "seconds":40.0, "building":"vehicle_factory", "vehicle_level":3, "requires":[], "fuel_scale":2.0,
		"sim":{"kind":"armored_car"}, "members":4, "health":500.0, "personnel":8,
		"sheet":{"weapon":"Rocket + machine gun","damage":"Armor-piercing","attack":50,"rate":"1 per second","shots_per_second":1.0,"armor":"heavy armor","range":1000,"observation":500.0,"targets":"Infantry, armored","armor_pen":50,"accuracy":60,"suppression":3,"movement":[70.0,60.0,10.0],"firing":"Fire while moving",
			"secondary":{"attack":25,"shots_per_second":1.0,"targets":"Infantry","range":600}}},
	"artillery_105": {"name":"105 mm Artillery", "cost":100.0, "seconds":30.0, "building":"artillery_factory", "requires":[],
		"sim":{"kind":"105mm","artillery":true,"blast_m":25.0}, "members":4, "health":200.0, "personnel":4,
		"sheet":{"weapon":"105 mm cannon","damage":"Non-armor-piercing","attack":50,"rate":"0.15 per second","shots_per_second":0.15,"armor":"unarmored","range":800,"observation":500,"targets":"Infantry, soft","armor_pen":0,"movement":[40.0,40.0,10.0],"firing":"Must be stationary","second_weapon":"Smoke (terrain), range 800"}},
	"artillery_155": {"name":"155 mm Artillery", "cost":150.0, "seconds":45.0, "building":"artillery_factory", "requires":[],
		"sim":{"kind":"M777","artillery":true,"blast_m":35.0}, "inputs":["Advanced Munitions"], "members":4, "health":300.0, "personnel":8,
		"sheet":{"weapon":"155 mm cannon","damage":"Explosive","attack":75,"rate":"0.2 per second","shots_per_second":0.2,"armor":"unarmored","range":1000,"observation":500,"targets":"Infantry, soft","armor_pen":20,"movement":[40.0,40.0,10.0],"firing":"Must be stationary","second_weapon":"Smoke (terrain), range 1000"}},
	"ew_vehicle": {"name":"Electronic Warfare Vehicle", "cost":100.0, "seconds":30.0, "building":"vehicle_factory", "vehicle_level":2, "requires":[],
		"sim":{"kind":"technical","electronic_warfare":true}, "members":4, "health":200.0, "personnel":4,
		"sheet":{"weapon":"None","damage":"Non-armor-piercing","attack":500,"rate":"Constant Emission","shots_per_second":1.0,
			"armor":"unarmored","range":600,"observation":800,"targets":"UAVs","armor_pen":0,"accuracy":100,
			"movement":[200,180,10],"firing":"Fire while moving"}},
	"mobile_radar": {"name":"Mobile Radar", "cost":150.0, "seconds":30.0, "building":"vehicle_factory", "vehicle_level":2, "requires":[], "research":"mobile_radar",
		"sim":{"kind":"technical"}, "members":1, "health":100.0, "personnel":2,
		"sheet":{"weapon":"None","damage":"None","attack":0,"rate":"None","shots_per_second":0.0,"armor":"unarmored","range":0,"observation":800,"targets":"None","armor_pen":0,
			"movement":[200,180,10],"firing":"Unarmed"}},
	# Mortars (planning/mortars-artillery.md): "training_level" is the Barracks level needed; "damage_ref" is the drone
	# product whose live sheet attack, times attack_multiplier, gives the raw damage of one shell.
	"mortar_60": {"name":"60 mm Mortar Team", "cost":75.0, "seconds":20.0, "building":"barracks", "requires":[], "damage_ref":"drone_infantry",
		"sim":{"kind":"mortar","artillery":true,"blast_m":8.0}, "members":3, "health":150.0, "personnel":3,
		"sheet":{"movement":[25.0,25.0,25.0],"weapon":"60 mm mortar","damage":"Explosive","attack":62.5,"rate":"1 per 6 seconds","shots_per_second":0.16666666666666666,
			"armor":"unarmored","range":2000,"observation":600,"targets":"All types","armor_pen":0,
			"range_multiplier":2.0,"attack_multiplier":0.5,"blast_m":8.0,"dispersion_inner_m":30.0,"dispersion_outer_m":90.0,
			"lay_seconds":8.0,"recover_seconds":5.0,"firing":"Deploy before firing; pack before moving"}},
	"mortar_81": {"name":"81 mm Mortar Team", "cost":125.0, "seconds":30.0, "building":"barracks", "requires":[], "training_level":2, "damage_ref":"uas_team_medium",
		"sim":{"kind":"mortar","artillery":true,"blast_m":12.0}, "members":6, "health":300.0, "personnel":6,
		"sheet":{"movement":[25.0,25.0,25.0],"weapon":"81 mm mortar","damage":"Explosive","attack":62.5,"rate":"1 per 8 seconds","shots_per_second":0.125,
			"armor":"unarmored","range":2500,"observation":600,"targets":"All types","armor_pen":0,
			"range_multiplier":2.5,"attack_multiplier":0.5,"blast_m":12.0,"dispersion_inner_m":45.0,"dispersion_outer_m":135.0,
			"lay_seconds":8.0,"recover_seconds":5.0,"firing":"Deploy before firing; pack before moving"}},
	# 120 mm: one purchase yields "teams" spawns; each is an unarmed "carrier" pickup (live Technical health) carrying one
	# six-person team. Teams unload, then lay guns; a carrier stays where it unloaded. Cost and personnel cover both.
	"mortar_120": {"name":"120 mm Mortar Teams", "cost":300.0, "seconds":50.0, "building":"barracks", "requires":[], "training_level":3, "damage_ref":"uas_team_large",
		"carrier":"technical", "teams":2,
		"sim":{"kind":"mortar","artillery":true,"blast_m":18.0}, "members":6, "health":300.0, "personnel":12,
		"sheet":{"movement":[25.0,25.0,25.0],"weapon":"120 mm mortar","damage":"Explosive","attack":100.0,"rate":"1 per 12 seconds","shots_per_second":0.08333333333333333,
			"armor":"unarmored","range":3000,"observation":600,"targets":"All types","armor_pen":0,
			"range_multiplier":3.0,"attack_multiplier":0.5,"blast_m":18.0,"dispersion_inner_m":60.0,"dispersion_outer_m":180.0,
			"lay_seconds":8.0,"recover_seconds":5.0,"firing":"Unload, then deploy before firing; pack before moving"}},
	"infantry": {"name":"Infantry", "cost":50.0, "seconds":20.0, "building":"barracks", "requires":[],
		"sim":{"kind":"rifle"}, "members":12, "health":300.0, "personnel":12,
		"sheet":{"movement":[25.0,25.0,25.0],"weapon":"Rifle","damage":"Non-armor-piercing","attack":4,"rate":"1.25 per second","shots_per_second":1.25,"armor":"unarmored","range":400,"observation":500.0,"targets":"Infantry, unarmored","armor_pen":0,"accuracy":50,"suppression":1}},
	"sniper_team": {"name":"Sniper Team", "cost":100.0, "seconds":30.0, "building":"barracks", "requires":[], "research":"sniper", "placeholder":true,
		"sim":{"kind":"rifle"}, "members":3, "health":75.0, "personnel":3,
		"sheet":{"movement":[25.0,25.0,25.0],"weapon":"Sniper rifle","damage":"Non-armor-piercing","attack":4,"shots_per_second":1.25,"armor":"unarmored","range":400,"observation":500.0,"targets":"Infantry, unarmored","armor_pen":0,"accuracy":50,"suppression":1}},
	"drone_infantry": {"name":"Drone Infantry", "cost":75.0, "seconds":40.0, "building":"barracks", "requires":["uav_factory"],
		"sim":{"kind":"rifle","drone":true}, "members":4, "health":160.0, "personnel":8,
		"sheet":{"movement":[25.0,25.0,25.0],"weapon":"FPV drone","damage":"Armor-piercing","attack":125,"rate":"1 in air at a time","shots_per_second":1.0,"armor":"unarmored","range":1200,"observation":1000.0,"targets":"All types","armor_pen":50}},
	# Commander (user, 2026-11-22): one unarmed officer, recruited at once from any Barracks. Embeds in a unit
	# (Ctrl+G / Ctrl+1-9) and earns experience as that group kills. Stats are editable in the Infantry workbook tab.
	"commander": {"name":"Commander", "cost":150.0, "seconds":10.0, "building":"barracks", "requires":[],
		"sim":{"kind":"rifle","commander":true}, "members":1, "health":200.0, "personnel":1,
		"sheet":{"movement":[25.0,25.0,25.0],"weapon":"None","damage":"Non-armor-piercing","attack":0,"rate":"None","shots_per_second":1.0,"armor":"unarmored","range":400,"observation":600,"targets":"Infantry, unarmored","armor_pen":0,"accuracy":50}},
	"engineer": {"name":"Engineers", "cost":50.0, "seconds":20.0, "building":"barracks", "requires":[],
		"sim":{"kind":"rifle","engineer":true}, "members":6, "health":200.0, "personnel":12,
		"sheet":{"movement":[25.0,25.0,25.0],"weapon":"Rifle","damage":"Non-armor-piercing","attack":3,"rate":"1.25 per second","shots_per_second":1.25,"armor":"unarmored","range":400,"observation":500.0,"targets":"Infantry, unarmored","armor_pen":0,"accuracy":50,"suppression":1}},
	# Awaiting stats from the design sheet: listed in the UAV Factory menu but not orderable.
	# Unarmed heavy-armor support vehicles. The sheet's "required building" is the Vehicle Factory,
	# so each is made at its own facility but needs an operational Vehicle Factory. Sheet movement
	# Movement and armor feed simulation; Gold/ore loading rates come from SETTINGS.
	"bulldozer": {"name":"Construction Bulldozer", "cost":150.0, "seconds":30.0, "building":"construction_center", "requires":[],
		"sim":{"kind":"technical","builder":true}, "members":1, "health":500.0, "personnel":2,
		"sheet":{"weapon":"None","damage":"None","attack":0,"rate":"none","shots_per_second":0.0,"armor":"heavy armor","range":0,"observation":500.0,"targets":"None (builds)","armor_pen":0,"movement":[65.0,65.0,10.0]}},
	# Breaching Vehicle (user, 2026-11-26): one vehicle with the Bulldozer's stats, price and build time, copied from the
	# Bulldozer after the workbook loads. It bridges rivers and trenches and clears minefields (campaign/breaching.gd).
	"breacher": {"name":"Breaching Vehicle", "cost":150.0, "seconds":30.0, "building":"vehicle_factory", "requires":[], "stats_of":"bulldozer",
		"sim":{"kind":"technical","breacher":true}, "members":1, "health":500.0, "personnel":2,
		"sheet":{"weapon":"None","damage":"None","attack":0,"rate":"none","shots_per_second":0.0,"armor":"heavy armor","range":0,"observation":500.0,"targets":"None (breaches)","armor_pen":0,"movement":[65.0,65.0,10.0]}},
	"cargo_truck": {"name":"Cargo Truck", "cost":100.0, "seconds":30.0, "building":"logistics_center", "requires":[], "steel":2,
		"sim":{"kind":"technical","cargo_truck":true}, "capacity":12, "members":1, "health":200.0, "personnel":2,
		"sheet":{"weapon":"None","damage":"None","attack":0,"rate":"none","shots_per_second":0.0,"armor":"unarmored","range":0,"observation":500,"suppression":0,"targets":"None","armor_pen":0,"movement":[65.0,65.0,10.0],"firing":"None"}},
	"miner": {"name":"Miner Vehicle", "cost":100.0, "seconds":30.0, "building":"gold_mine", "buildings":["gold_mine","iron_mine","rare_earth_mine"], "requires":[],
		"sim":{"kind":"technical","miner":true}, "members":1, "health":300.0, "personnel":2,
		"sheet":{"weapon":"None","damage":"None","attack":0,"rate":"none","shots_per_second":0.0,"armor":"heavy armor","range":0,"observation":500.0,"targets":"None (mines)","armor_pen":0,"movement":[65.0,65.0,10.0],"mining":"2.5 per second"}},
	# Medium and Long Range UAS Teams (user, 2026-11-15; Drone Factory tab). One combined team per size: the
	# sheet's Recon and Attack rows merged (cost = recon + attack in "cost_parts"; health, range, movement,
	# sight and time from Recon; attack, armor penetration and area of effect from Attack). A vehicle team made
	# at the UAV Factory; "uav_level" is the factory level it needs, and it needs a Vehicle Factory. It
	# launches ISR and Attack UAVs of its own size from the shared stock, one of each in the air; "range" is
	# the flight leash; "aoe" is the attack drone's blast radius in sheet units.
	"uas_team_medium": {"name":"Medium UAS Team", "cost":150.0, "cost_parts":{"recon":100.0,"attack":50.0}, "seconds":40.0,
		"building":"uav_factory", "requires":["vehicle_factory"], "uav_level":2,
		"sim":{"kind":"technical","drone":true,"drone_size":"medium"}, "members":4, "health":160.0, "personnel":4,
		"sheet":{"weapon":"Medium UAV","damage":"Explosive","attack":125,"rate":"1 in air at a time","shots_per_second":1.0,"armor":"unarmored","range":3600,"observation":1000,"targets":"All types","armor_pen":50,"movement":[80,70,10],"aoe":0}},
	"uas_team_large": {"name":"Long Range UAS Team", "cost":275.0, "cost_parts":{"recon":200.0,"attack":75.0}, "seconds":50.0,
		"building":"uav_factory", "requires":["vehicle_factory"], "uav_level":3,
		"sim":{"kind":"technical","drone":true,"drone_size":"large"}, "members":4, "health":240.0, "personnel":4,
		"sheet":{"weapon":"Long Range UAV","damage":"Explosive","attack":200,"rate":"1 in air at a time","shots_per_second":1.0,"armor":"unarmored","range":3240,"observation":2000,"targets":"All types","armor_pen":50,"movement":[80,70,10],"aoe":50}},
	"fpv_drone": {"name":"FPV drone", "pending":true, "building":"uav_factory", "requires":[]},
	"short_range_drone": {"name":"Short-range drone", "pending":true, "building":"uav_factory", "requires":[]},
}

# Engineer works, built by Engineer Infantry and the Engineer Technical on one
# battlefield cell (20 map units, about 83 m) of the central district. Rules are
# the existing field rules: walls block movement, fire and sight; one infantry
# squad in a bunker takes a quarter of enemy fire; a minefield hits the first
# enemy to enter it, then is spent. Costs and times are PLACEHOLDERS (user
# agreed 2026-11-13) until the engineer works sheet arrives.
const DEFAULT_WORKS := {
	"wall": {"name":"Wall", "cost":25.0, "seconds":10.0, "placeholder":true,
		"blurb":"Blocks movement, fire and sight through the cell"},
	"trench": {"name":"Trench", "cost":25.0, "seconds":10.0, "placeholder":true,
		"blurb":"Stopped infantry in the cell receive dug-in protection; reusable by either side"},
	"bunker": {"name":"Bunker", "cost":100.0, "seconds":20.0, "placeholder":true,
		"blurb":"One infantry squad inside takes 25% of enemy fire"},
	"minefield": {"name":"Minefield", "cost":50.0, "seconds":15.0, "placeholder":true,
		"blurb":"Hits the first enemy to enter for 75, then is spent"},
	"road": {"name":"Road", "cost":5.0, "seconds":5.0, "placeholder":true,
		"blurb":"A Bulldozer lays 5 m pieces of road anywhere dry; woods take twice and mountains three times as long"},
}
# "road" is a Bulldozer-built mountain road (economy design, 2026-11-14): 5g and 5s per 20-unit
# cell. It is not in WORK_ORDER, so no engineer menu offers it.
const WORK_ORDER := ["wall","trench","bunker","minefield"]
const ENGINEER_WORK_TIME_SCALE := 4.0 # User, 2026-12-09: engineer works take four times as long.
# Live values: the defaults, possibly overlaid by the balance workbook.
static var BUILDINGS: Dictionary = DEFAULT_BUILDINGS.duplicate(true)
static var PRODUCTS: Dictionary = DEFAULT_PRODUCTS.duplicate(true)
static var WORKS: Dictionary = DEFAULT_WORKS.duplicate(true)

# Placeholder game settings, from the workbook's "Game Placeholders" tab when it has them.
const DEFAULT_SETTINGS := {
	"research_output":1.0,
	"research_mobile_radar_cost":120.0, "mobile_radar_sight_multiplier":2.5, "mobile_radar_report_seconds":30.0,
	"research_woodland_mobility_cost":60.0,
	"research_vehicle_scout_cost":90.0,
	"research_vehicle_airlift_cost":120.0,
	"research_drone_defense_cost":90.0,
	"research_yoyo_cost":60.0,"research_eyes_cost":90.0,"research_gps_hardened_cost":90.0,"research_ground_control_cost":120.0,"research_thermals_cost":120.0,"research_radio_relay_cost":120.0,"research_thermobaric_cost":120.0,"research_air_jammer_cost":180.0,"research_fiber_fpv_cost":180.0,"research_marsupial_cost":180.0,
	"vehicle_drone_defense_range_m":100.0,"vehicle_drone_defense_seconds":2.0,"vehicle_drone_defense_hit_pct":50.0,
	"research_machine_gun_cost":60.0,"research_shock_cost":90.0,"research_raider_cost":90.0,
	"research_grenades_cost":120.0,"research_specialist_cost":180.0,"research_cqb_cost":120.0,
	"research_fast_rope_cost":120.0,"research_airborne_drones_cost":180.0,"research_capacity_cost":240.0,"research_sniper_cost":240.0,
	"research_tier_1_score":0.0,"research_tier_2_score":500.0,"research_tier_3_score":1500.0,"research_tier_4_score":3000.0,
	"equipment_machine_gun_cost":50.0,"equipment_body_armour_cost":50.0,"equipment_grenades_cost":3.0,
	"equipment_javelin_cost":50.0,"equipment_stinger_cost":50.0,"equipment_sniper_cost":100.0,
	"complex_upgrade_cost":350.0, "complex_upgrade_seconds":30.0,
	"uav_production_scale":0.5, # Half the nominal allocation output (2026-12-12).
	"uav_small_per_min":10.0, "uav_medium_per_min":3.0, "uav_large_per_min":1.0,
	# Aircraft and transports (planning/air-units.md; applied by apply_aircraft_settings()).
	"air_chinook_fuel":6.0, "air_apache_fuel":8.0, "air_f18_fuel":15.0,
	"ground_bmp2_fuel":1.5, "ground_apc_fuel":1.5, "ground_bradley_fuel":1.5, "ground_abrams_fuel":2.0,
	"apache_hellfire_ammo":8.0, "apache_hellfire_damage":50.0, "apache_hellfire_rate":0.25, "apache_hellfire_range":1000.0,
	"f18_bomb_ammo":2.0, "f18_bomb_blast_m":50.0, "f18_cannon_damage":8.0, "f18_cannon_rate":4.0, "f18_cannon_range":600.0,
	"aircraft_repair_seconds":30.0, "aircraft_rearm_seconds":10.0, "chinook_capacity":24.0, "apc_capacity":12.0,
	"air_c130_fuel":10.0, "c130_capacity":48.0,
	# Paradrop (placeholders, 2026-12-06): seconds under canopy (no moving or firing, seen by the enemy) and metres between
	# companies along the aircraft's track.
	"paradrop_descent_seconds":15.0, "paradrop_spacing_m":40.0,
	"pipeline_section_cost":5.0, "pipeline_section_seconds":2.0, # Per 5 m piece; the Bulldozer's time (2026-11-26).
	# Rail (user, 2026-11-26; planning/two-site-theatre.md slice 4 & 6): 25 m sections, 4% max slope, 120 m curve; trains 200g+20 Steel, 30s, 1000 HP, 20 cars, 81.67 m/s, 5x Technical Fuel.
	"rail_section_cost":15.0, "rail_section_steel":1.0, "rail_section_seconds":5.0, "rail_section_health":200.0,
	"rail_max_slope_pct":4.0, "rail_min_curve_m":120.0,
	"train_cost_gold":200.0, "train_cost_steel":20.0, "train_seconds":30.0, "train_health":1000.0,
	"train_boxcars":20.0, "train_speed_mps":81.6667, "train_fuel_scale":5.0,
	# Cargo logistics (user, 2026-11-25; planning/archive/M1-history-20261125.md): 2 boxcars/truck, 10s handling, boxcar capacities.
	"cargo_truck_boxcars":5.0, "cargo_handling_seconds":10.0, "factory_store_cap":10.0, "producer_output_cap":20.0, "uav_output_cap":10.0,
	"boxcar_uav_small":20.0, "boxcar_uav_medium":10.0, "boxcar_uav_large":5.0,
	"boxcar_gold":50.0, "boxcar_fuel":5.0, "boxcar_steel":2.0, "boxcar_chips":10.0, "boxcar_munitions":5.0,
	# Population (user, 2026-11-24; planning/population.md): Total/Working-Age starting pools, total growth per minute
	# (50% enters Working-Age), building worker commitment and Subsidize Birthrate cost/duration.
	"population_start":300.0, "population_working_start":150.0, "population_growth":20.0,
	"building_staff":20.0, "birthrate_subsidy_cost":200.0, "birthrate_subsidy_seconds":180.0,
	"jammer_cost":50.0, "jammer_seconds":30.0, "jammer_radius":95.0,
	"flank_side_damage":1.5, "flank_rear_damage":2.0, "flank_turn_rate":45.0, "retro_bound_m":30.0, "unit_smoke":1.0,
	"full_accuracy_range":0.25, "max_range_accuracy":0.5,
	"fronts_base_income":10.0, "outpost_gold":10.0, "outpost_population":10.0,
	"ew_pair_baseline":20.0, "ew_origin_radius":40.0, "ew_report_seconds":30.0,
	"barracks_l2_kills":5.0, "barracks_l3_kills":15.0,
	"barracks_l2_cost":250.0, "barracks_l3_cost":500.0,
	"barracks_l2_seconds":60.0, "barracks_l3_seconds":90.0,
	"training_bonus_per_extra":0.1, "training_l2_retrain_cost":25.0,
	"training_l3_retrain_cost":50.0, "training_radius":100.0,
	"hill_accuracy":1.15, "hill_cover":0.2, "vehicle_suppression_weight":0.5, "artillery_rate_scale":0.5,
	"elevation_cap_m":15.0,"elevation_accuracy":0.2,"elevation_range":0.15,"elevation_protection":0.25,
	"trench_climb_seconds":2.0, "mortar_shell_speed":200.0, "artillery_shell_speed":400.0,
	"artillery_lay_seconds":8.0, "artillery_recover_seconds":5.0,
	"moving_target_accuracy":0.7, "max_hit_chance":0.98, "near_miss_m":5.0, "miss_scatter_m":15.0, "suppression_window":5.0,
	"infantry_suppression_cap":50.0, "infantry_suppression_build":10.0, "infantry_l2_suppression_build":5.0, "infantry_l3_suppression_build":3.0, "infantry_suppression_recover":50.0/15.0,
	"general_suppression_cap":50.0, "general_suppression_build":10.0, "general_suppression_recover":50.0/15.0,
	"woods_edge_sight_m":25.0, "woods_fire_reveal_seconds":3.0,
	"woods_settle_seconds":3.0, "woods_settle_l2_seconds":2.0, "woods_settle_l3_seconds":1.0,
	"fortified_drone_hit":0.8, "fortified_apache_gun_hit":0.4, "fortified_apache_missile_hit":0.8,
	"fortified_air_damage_scale":0.5, "air_suppression_weight":6.0,
	"munitions_seconds":30.0, "munitions_steel":1.0, "munitions_chips":1.0, "munitions_fuel":1.0,
	# Gold income halved again (user, 2026-11-15); ore loading stays 1.25 units/s.
	# Miner capacity 50 for every resource; 5 Ore -> 1 Steel at up to 1 per 10 s.
	"gold_deposit_amount":10000.0, "iron_deposit_amount":2500.0, "oil_reservoir_amount":2500.0, "rare_earth_deposit_amount":2500.0, # Finite (user, 2026-11-26).
	"starting_gold":500.0, "gold_mine_income":0.5, "miner_load_rate":1.25, "miner_capacity":50.0, # Gold Mine doubled (user, 2026-11-30).
	"miner_first_cost":60.0, "miner_second_cost":80.0, # A side's 1st and 2nd purchased Miners; later ones cost PRODUCTS.miner.cost (user, 2026-11-30).
	"ore_load_rate":1.25, "ore_per_steel":5.0, "steel_seconds":10.0,
	"ree_per_chip":5.0, "chip_seconds":10.0,
	# Crowding: the first 3 Miners at a deposit work at full rate, each extra one adds 20% less than the one before.
	"miner_full_rate_count":3, "miner_crowd_loss_pct":20.0, "month_seconds":60.0,
	# Fuel matches Steel/Chip output at 6/min: 0.5 crude/s, 5 crude per Fuel, 10 s per Fuel.
	# Vehicles burn 1/min moving or 0.1/min idle; start with 100 Fuel.
	"crude_rate":0.5, "crude_per_fuel":5.0, "fuel_seconds":10.0/3.0, "fuel_per_min":1.0, "fuel_idle_per_min":0.1, "empty_fuel_speed":0.5, "starting_fuel":100.0,
	"export_agreement_cost":200.0, "export_low_price":6.0, "export_middle_price":7.0, "export_high_price":8.0, "munitions_export_price":25.0,
	"isr_seconds":90.0, "isr_cost":30.0, "isr_speed":12.0,
	"fpv_seconds":45.0, "fpv_cost":50.0, "fpv_speed":20.0,
	"diplomacy_truck_count":4.0, "diplomacy_truck_health":50.0,
	"range_scale":0.5, # Theatre engagement ranges and sight radii (user, 2026-11-14: halved).
	"move_scale":0.5, # Theatre movement speed (user, 2026-11-14: halved).
	"vehicle_move_scale":0.8, # Additional theatre ground-vehicle/manned-aircraft slowdown (user, 2026-11-23).
	"ground_weapon_range_scale":0.6, # Additional infantry/Technical/APC/BMP/Bradley/tank weapon range cut; sight unchanged.
	"ground_weapon_damage_scale":0.8, # Theatre ground weapons only; artillery, AA, aircraft and UAV damage unchanged.
	"attack_scale":0.5, # Theatre direct-fire rate: volley every 0.8 s / scale (user, 2026-11-14: halved).
	"starting_ammo_bullets": 9000.0, "starting_ammo_shells": 300.0, "starting_ammo_rockets": 1200.0,
	"outpost_ammo_bullets": 800.0, "outpost_ammo_shells": 100.0, "outpost_ammo_rockets": 200.0,
	"truck_ammo_bullets": 1000.0, "truck_ammo_shells": 100.0, "truck_ammo_rockets": 200.0,
	"basic_ammo_bullets_per_min": 3600.0, "basic_ammo_shells_per_min": 120.0, "basic_ammo_rockets_per_min": 240.0,
	"ammo_bullets_store_cap": 3600.0, "ammo_shells_store_cap": 150.0, "ammo_rockets_store_cap": 600.0,
	"boxcar_ammo_bullets": 500.0, "boxcar_ammo_shells": 20.0, "boxcar_ammo_rockets": 20.0,
	"ammo_reload_seconds": 6.0, "ammo_low_ratio": 0.2, "research_vehicle_ammo_cache_cost": 120.0,
	"prone_cover": 0.15, "prone_seconds": 1.5, "prone_concealment": 0.8, "auto_prone_idle_seconds": 1.5,
	"vehicle_cover": 0.18, "vehicle_cover_reach_m": 10.0, "cover_search_m": 25.0,
	"pinned_suppression_ratio": 0.75, "pinned_move_scale": 0.25, "pinned_fire_rate_scale": 0.45,
	"suppression_fire_rate_penalty": 1.0, "suppression_momentum_ratio": 1.5,
	"suppression_momentum_build": 1.35, "suppression_momentum_recover": 0.25,
	"moving_suppression_mult": 1.35, "flank_suppression_mult": 1.5,
	"bound_advance_m": 50.0, "bound_leg_max_seconds": 12.0, "unit_spacing_m": 8.0,
	"bound_final_cover_m": 10.0,
	"frontal_cover_mult": 1.75, "pinned_turn_scale": 0.33, "bound_assault_share": 0.25, "superiority_wait_s": 8.0,
	"ai_flank_defender_share": 0.4,
}
static var SETTINGS: Dictionary = DEFAULT_SETTINGS.duplicate()

# Back to the values written in this file.
# Copy the aircraft and transport settings (and the Vehicle sheet's Apache chain gun / F-18 bomb rows) into the live
# product data. Called after the workbook overlay; built-in defaults give the same numbers.
# Products that share another's stats follow it, including workbook edits.
static func apply_shared_stats() -> void:
	# User balance pass 2026-12-09, applied over the workbook: the Technical shoots no farther than
	# Infantry and hits infantry 50% harder (engineer works: see ENGINEER_WORK_TIME_SCALE).
	PRODUCTS.technical.sheet.range = PRODUCTS.infantry.sheet.range
	PRODUCTS.technical.sheet.attack = float(DEFAULT_PRODUCTS.technical.sheet.attack)*1.5
	PRODUCTS.sniper_team.cost = float(SETTINGS.equipment_sniper_cost)
	# The Commander marches at infantry pace (user, 2026-11-26).
	var march: Variant = PRODUCTS.infantry.sheet.get("movement")
	for product: String in ["commander","sniper_team","mortar_60","mortar_81","mortar_120"]:
		if march == null: PRODUCTS[product].sheet.erase("movement")
		else: PRODUCTS[product].sheet["movement"] = march.duplicate()
	for id: String in PRODUCTS:
		var source: String = PRODUCTS[id].get("stats_of","")
		if source == "": continue
		for key: String in ["cost","seconds","members","health","personnel"]:
			PRODUCTS[id][key] = PRODUCTS[source][key]
		var targets: String = PRODUCTS[id].sheet.targets # Its own wording; every number is shared.
		PRODUCTS[id].sheet = PRODUCTS[source].sheet.duplicate(true)
		PRODUCTS[id].sheet.targets = targets

static func apply_aircraft_settings() -> void:
	var s := SETTINGS
	apply_ground_fuel_settings()
	PRODUCTS.chinook.fuel_scale = float(s.air_chinook_fuel)
	PRODUCTS.apache.fuel_scale = float(s.air_apache_fuel)
	PRODUCTS.f18.fuel_scale = float(s.air_f18_fuel)
	PRODUCTS.c130.fuel_scale = float(s.air_c130_fuel)
	PRODUCTS.c130.capacity = int(s.c130_capacity)
	PRODUCTS.chinook.capacity = int(s.chinook_capacity)
	PRODUCTS.apc.capacity = int(s.apc_capacity)
	var apache: Dictionary = PRODUCTS.apache
	var gun: Dictionary = apache.weapons[0] # Chain gun: the Apache block on the Vehicle sheet.
	gun.attack = float(apache.sheet.attack)
	gun.rate = maxf(0.01,float(apache.sheet.shots_per_second))
	gun.range = float(apache.sheet.range)
	gun.accuracy = float(apache.sheet.get("accuracy",60.0))
	var hellfire: Dictionary = apache.weapons[1]
	hellfire.attack = float(s.apache_hellfire_damage)
	hellfire.rate = maxf(0.01,float(s.apache_hellfire_rate))
	hellfire.range = float(s.apache_hellfire_range)
	apache.ammo.hellfire = int(s.apache_hellfire_ammo)
	var f18: Dictionary = PRODUCTS.f18
	var bomb: Dictionary = f18.weapons[0] # Bombs: the F-18 block on the Vehicle sheet.
	bomb.attack = float(f18.sheet.attack)
	bomb.rate = maxf(0.01,float(f18.sheet.shots_per_second))
	bomb.range = float(f18.sheet.range)
	bomb.blast_m = float(s.f18_bomb_blast_m)
	var cannon: Dictionary = f18.weapons[1]
	cannon.attack = float(s.f18_cannon_damage)
	cannon.rate = maxf(0.01,float(s.f18_cannon_rate))
	cannon.range = float(s.f18_cannon_range)
	f18.ammo.bombs = int(s.f18_bomb_ammo)

static func apply_ground_fuel_settings() -> void:
	for product: String in ["bmp2","apc","bradley","abrams"]:
		PRODUCTS[product]["fuel_scale"] = float(SETTINGS["ground_"+product+"_fuel"])


static func reset() -> void:
	BUILDINGS = DEFAULT_BUILDINGS.duplicate(true)
	PRODUCTS = DEFAULT_PRODUCTS.duplicate(true)
	WORKS = DEFAULT_WORKS.duplicate(true)
	SETTINGS = DEFAULT_SETTINGS.duplicate()
	SA7_UPGRADE = DEFAULT_SA7_UPGRADE.duplicate(true)
	apply_aircraft_settings()

const AMMO_GOODS: Array[String] = ["ammo_bullets", "ammo_shells", "ammo_rockets"]
const AMMO_NAMES := {"ammo_bullets":"Bullets", "ammo_shells":"Shells", "ammo_rockets":"Rockets"}
const UAV_SIZES := ["small","medium","large"]
const UAV_ROLES := ["isr","attack"]

static func uav_stock_key(size: String, role: String) -> String:
	return "uas_%s_%s" % [size,role]

const MAX_QUEUE := 5

# Four jets to an Air Factory, each with its own slot on the apron east of the hangar (user, 2026-11-27). Map units.
const AIR_SLOTS := 4
const _MPU := 4000.0/960.0
const AIR_SLOT_M := 22.0 # Slot pitch: a parked F/A-18 with room round it.
static func airfield_rect(at: Vector2) -> Rect2:
	var size: Vector3 = BUILDINGS.air_factory.size
	return Rect2(at+Vector2(size.x*0.5,-AIR_SLOT_M-1.0)/_MPU,Vector2(AIR_SLOT_M*2.0+2.0,AIR_SLOT_M*2.0+2.0)/_MPU)

# The C-130 stand on an Airstrip, in metres from its centre (the AS_Parking0 empty of assets/models/buildings/airstrip.glb
# after the building model's 180-degree turn).
const AIRSTRIP_STAND_M := Vector2(-16.0,10.0)
# axis RIGHT: an east-west runway, the model turned a quarter (root rotation.y = PI/2 maps local (x,z) to (z,-x)).
static func airstrip_stand(at: Vector2, axis := Vector2i.DOWN) -> Vector2:
	var offset := AIRSTRIP_STAND_M if axis != Vector2i.RIGHT else Vector2(AIRSTRIP_STAND_M.y,-AIRSTRIP_STAND_M.x)
	return at+offset/_MPU

# Ground footprint in metres (x, z); only the Airstrip turns with its axis.
static func footprint_m(kind: String, axis := Vector2i.DOWN) -> Vector2:
	var size: Vector3 = BUILDINGS.get(kind,{}).get("size",Vector3(20,8,16))
	return Vector2(size.z,size.x) if kind == "airstrip" and axis == Vector2i.RIGHT else Vector2(size.x,size.z)

static func air_slot(at: Vector2, slot: int) -> Vector2:
	var size: Vector3 = BUILDINGS.air_factory.size
	return at+Vector2(size.x*0.5+1.0+AIR_SLOT_M*(0.5+slot%2),AIR_SLOT_M*(slot/2-0.5))/_MPU
# Sheet range/observation figures are ~4x map units (infantry 400 -> 100).
const SHEET_UNITS_PER_MAP_UNIT := 4.0
const JAVELIN_UPGRADE := {
	"name":"Javelin","cost":50.0,"seconds":30.0,"attack":150.0,"shots_per_second":0.2,
	"range":400.0,"observation":700.0,"targets":"Armor, Buildings","armor_pen":100.0,
	"firing":"Fire while moving",
}

const DEFAULT_SA7_UPGRADE := {
	"name":"SA-7", "cost":50.0, "seconds":30.0, "personnel":0,
	"sheet":{"weapon":"Surface-to-air missile","damage":"Armor Piercing","attack":150.0,"shots_per_second":0.2,
		"range":600.0,"observation":700.0,"targets":"UAVs","armor_pen":0.0,"firing":"Fire while moving"},
}
static var SA7_UPGRADE: Dictionary = DEFAULT_SA7_UPGRADE.duplicate(true)

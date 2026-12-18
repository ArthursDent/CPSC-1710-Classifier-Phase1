extends RefCounted

# Balance workbook: overlays the user's Excel design sheets onto the live
# production data (ProductionData.BUILDINGS / PRODUCTS / WORKS). The game loads
# it at startup and again on F6; the values written in production_data.gd stay
# as the fallback for anything missing or unreadable.
#
# Layout it understands (the layout of "RTS Buildout.xlsx"):
# - A tab with a "Build Time" header is a buildings tab: one row per building
#   or engineer work, columns found by header name (Cost, Build Time, Health).
# - Any other tab holds unit blocks: a title row (the unit's name), a header row
#   starting "Health for entire unit", then one row of values. Columns are found
#   by header name, so inserting or reordering columns is safe.
# Cells may carry units or notes ("60s", "500g", "1.25 per second", "400 Units");
# the first number is used. Every change from the built-in values and every
# cell that could not be used is reported, with its tab and cell.
const Reader = preload("res://campaign/xlsx_reader.gd")
const Data = preload("res://campaign/production_data.gd")
const Forces = preload("res://campaign/forces.gd")
const Mining = preload("res://campaign/mining.gd")
const Diplomacy = preload("res://campaign/diplomacy.gd")
const Fuel = preload("res://campaign/fuel.gd")
const PATH := "res://balance/RTS Buildout.xlsx"

# Block titles and row names, normalised by key(), mapped to game ids.
const UNIT_TITLES := {
	"mobileradar":"mobile_radar",
	"sniperteam":"sniper_team",
	"infantry":"infantry", "commander":"commander", "droneinfantry":"drone_infantry", "engineerinfantry":"engineer", "engineers":"engineer",
	"technical":"technical", "technicalvehicle":"technical", "unarmoredtechnical":"technical",
	"engineertechnical":"engineer_technical", "engineertechnicalvehicle":"engineer_technical",
	"antiarmortechnical":"anti_armor", "antiarmortechnicals":"anti_armor",
	"bmp2":"bmp2", "armoredpersonnelcarrier":"apc", "chinookcargohelicopter":"chinook", "chinook":"chinook",
	"c130transportaircraft":"c130", "c130":"c130", "mh6littlebird":"little_bird", "littlebird":"little_bird", "apacheattackhelicopter":"apache", "apache":"apache", "fa18strikefighter":"f18", "fa18hornet":"f18", "f18":"f18", "apc":"apc", "bradley":"bradley", "bradleyfightingvehicle":"bradley",
	"abrams":"abrams", "abramstank":"abrams",
	"bulldozer":"bulldozer", "constructionbulldozer":"bulldozer",
	"miner":"miner", "minervehicle":"miner", "miningunit1":"miner",
	"electronicwarfareewvehicle":"ew_vehicle", "ewvehicle":"ew_vehicle",
	"antiairvehicles300":"s300", "s300":"s300",
	"cargotruck":"cargo_truck",
	"105mmartillery":"artillery_105", "155mmartillery":"artillery_155",
	"60mmmortarteam":"mortar_60", "81mmmortarteam":"mortar_81", "120mmmortarteams":"mortar_120",
}
const TEAM_PARTS := {"mediumreconuavteam":["uas_team_medium","recon"], "mediumattackuavteam":["uas_team_medium","attack"],
	"longrangereconuavteam":["uas_team_large","recon"], "longrangeattackuavteam":["uas_team_large","attack"]}
const BUILDING_NAMES := {"barracks":"barracks", "vehiclefactory":"vehicle_factory", "goldmine":"gold_mine",
	"researchfacility":"research_facility",
	"constructioncenter":"construction_center", "uavfactory":"uav_factory", "embassy":"embassy", "logisticscenter":"logistics_center", "militarytrainingcomplex":"training_complex",
	"ironmine":"iron_mine", "steelmill":"steel_mill", "rareearthmine":"rare_earth_mine", "chipfactory":"chip_factory",
	"oilwell":"oil_well", "refinery":"refinery", "oilrefinery":"refinery",
	"antiairbattery":"antiair_battery", "helofactory":"helo_factory", "airfactory":"air_factory", "airstrip":"airstrip",
	"artilleryfacility":"artillery_factory", "advancedmunitionsfoundry":"munitions_foundry",
	"basicmunitionsfacility":"basic_munitions_facility", "ammocache":"ammo_cache",
	"railstation":"rail_station", "freightstation":"rail_station"}
# Setting rows: label in column A, number in column B. Since 2026-11-19 they may sit on any sheet under the line item they
# belong to (e.g. "Ore per Steel" under the Steel Mill); settings with no single item stay on the general tab
# ("Global Settings", formerly "Game Placeholders"). Row label (normalised) -> setting id; each label may appear once.
const SETTING_TABS := ["gameplaceholders","globalsettings"]
static var setting_rows := {} # setting id -> "Tab!A<row>" where the last load read it
const SETTING_LABELS := {
	"mobileradarresearchrp":"research_mobile_radar_cost", "mobileradarsightmultiplier":"mobile_radar_sight_multiplier", "mobileradarreportdurations":"mobile_radar_report_seconds",
	"littlebirdresearchrp":"research_little_bird_cost","helicopterewresearchrp":"research_helicopter_ew_cost","napoftheearthflightresearchrp":"research_nap_of_the_earth_cost","jetpayloadresearchrp":"research_jet_payload_cost","jetsurvivabilityresearchrp":"research_jet_survivability_cost",
	"artilleryrangeextensionresearchrp":"research_artillery_range_cost","gpsguidedmunitionresearchrp":"research_gps_munition_cost",
	"airstripresearchrp":"research_airstrip_cost","c130transportresearchrp":"research_c130_cost","paratroopersresearchrp":"research_paratroopers_cost",
	"woodlandmobilityresearchrp":"research_woodland_mobility_cost",
	"vehiclescoutdroneresearchrp":"research_vehicle_scout_cost",
	"chinookvehicletransportresearchrp":"research_vehicle_airlift_cost",
	"activedronedefenseresearchrp":"research_drone_defense_cost",
	"yoyoopsresearchrp":"research_yoyo_cost","eyeseverywhereresearchrp":"research_eyes_cost","gpshardeneddronesresearchrp":"research_gps_hardened_cost","mobilegroundcontrolstationresearchrp":"research_ground_control_cost","improvedthermalsresearchrp":"research_thermals_cost","radiorelayisrresearchrp":"research_radio_relay_cost","thermobaricchargesresearchrp":"research_thermobaric_cost","airbornejammerresearchrp":"research_air_jammer_cost","fiberfpvresearchrp":"research_fiber_fpv_cost","marsupialresearchrp":"research_marsupial_cost",
	"vehicledronedefenserangem":"vehicle_drone_defense_range_m","vehicledronedefenseintervals":"vehicle_drone_defense_seconds","vehicledronedefensehitchance":"vehicle_drone_defense_hit_pct",
	"sniperteamcostg":"equipment_sniper_cost",
	"researchoutputrps":"research_output",
	"machinegunresearchrp":"research_machine_gun_cost","shocktroopresearchrp":"research_shock_cost","raiderresearchrp":"research_raider_cost",
	"grenaderesearchrp":"research_grenades_cost","specialistresearchrp":"research_specialist_cost","cqbresearchrp":"research_cqb_cost",
	"fastroperesearchrp":"research_fast_rope_cost","airbornedroneresearchrp":"research_airborne_drones_cost","equipmentcapacityresearchrp":"research_capacity_cost","sniperresearchrp":"research_sniper_cost",
	"researchtier1combatscore":"research_tier_1_score","researchtier2combatscore":"research_tier_2_score","researchtier3combatscore":"research_tier_3_score","researchtier4combatscore":"research_tier_4_score",
	"machinegunequipmentcostg":"equipment_machine_gun_cost","bodyarmourequipmentcostg":"equipment_body_armour_cost","grenadecostgpersoldier":"equipment_grenades_cost",
	"javelinequipmentcostg":"equipment_javelin_cost","stingerequipmentcostg":"equipment_stinger_cost","sniperequipmentcostg":"equipment_sniper_cost",
	"militarytrainingcomplexupgradecostg":"complex_upgrade_cost", "militarytrainingcomplexupgradetimes":"complex_upgrade_seconds",
	"laygunsseconds":"artillery_lay_seconds", "recovergunsseconds":"artillery_recover_seconds",
	"uavsmallcapacitypermin":"uav_small_per_min", "uavmediumcapacitypermin":"uav_medium_per_min",
	"uavlongrangecapacitypermin":"uav_large_per_min",
	"uavproductionscale":"uav_production_scale",
	"exportagreementcostg":"export_agreement_cost", "exportlowpricegunit":"export_low_price",
	"exportmiddlepricegunit":"export_middle_price", "exporthighpricegunit":"export_high_price",
	"munitionsexportpricegunit":"munitions_export_price",
	"pipelinesectioncostg":"pipeline_section_cost", "pipelinesectionbuildtimes":"pipeline_section_seconds",
	"railsectioncostg":"rail_section_cost", "railsectionsteel":"rail_section_steel",
	"railsectionbuildtimes":"rail_section_seconds", "railsectionhealthhp":"rail_section_health",
	"railmaximumslope":"rail_max_slope_pct", "railminimumcurveradiusm":"rail_min_curve_m",
	"trainpurchasecostg":"train_cost_gold", "trainpurchasesteel":"train_cost_steel",
	"trainpurchasetimes":"train_seconds", "trainhealthhp":"train_health",
	"traincapacityboxcars":"train_boxcars", "trainspeedms":"train_speed_mps",
	"trainfuelmultiplier":"train_fuel_scale",
	"cargotruckcapacityboxcars":"cargo_truck_boxcars", "cargohandlingtimes":"cargo_handling_seconds",
	"factorystorepermaterial":"factory_store_cap", "produceruncollectedoutput":"producer_output_cap", "uavfactoryuncollectedpertype":"uav_output_cap",
	"boxcarsmalluavcapacity":"boxcar_uav_small", "boxcarmediumuavcapacity":"boxcar_uav_medium", "boxcarlargeuavcapacity":"boxcar_uav_large",
	"boxcargoldcapacity":"boxcar_gold", "boxcarfuelcapacity":"boxcar_fuel", "boxcarsteelcapacity":"boxcar_steel",
	"boxcarchipscapacity":"boxcar_chips", "boxcarmunitionscapacity":"boxcar_munitions",
	"golddepositamount":"gold_deposit_amount", "ironoredepositamount":"iron_deposit_amount",
	"oilreservoiramount":"oil_reservoir_amount", "rareearthdepositamount":"rare_earth_deposit_amount",
	"startinggold":"starting_gold", "goldminebaselineincomegs":"gold_mine_income",
	"minerloadrategs":"miner_load_rate", "minercapacitygold":"miner_capacity",
	"firstminercostg":"miner_first_cost", "secondminercostg":"miner_second_cost",
	"secondspergamemonth":"month_seconds", "fullrateminersperdeposit":"miner_full_rate_count", "extramineroutputloss":"miner_crowd_loss_pct",
	"orecollectionrateunitss":"ore_load_rate", "orepersteel":"ore_per_steel", "steelmillsecondspersteel":"steel_seconds",
	"rareearthperchip":"ree_per_chip", "chipfactorysecondsperchip":"chip_seconds",
	"oilwellcrudes":"crude_rate", "crudeperfuel":"crude_per_fuel", "refinerysecondsperfuel":"fuel_seconds",
	"fuelperminutemovingformation":"fuel_per_min", "fuelperminutestationaryformation":"fuel_idle_per_min",
	"vehiclespeedwithnofuel":"empty_fuel_speed", "startingfuel":"starting_fuel",
	"foundrysecondsperadvancedmunition":"munitions_seconds", "steelperadvancedmunition":"munitions_steel",
	"chipsperadvancedmunition":"munitions_chips", "fuelperadvancedmunition":"munitions_fuel",
	"isrdroneflighttimes":"isr_seconds", "isrdronelaunchcostg":"isr_cost", "isrdronespeedmapunitss":"isr_speed",
	"explosivedroneflighttimes":"fpv_seconds", "explosivedronelaunchcostg":"fpv_cost", "explosivedronespeedmapunitss":"fpv_speed",
	"diplomacytruckcount":"diplomacy_truck_count", "diplomacytruckhealthhp":"diplomacy_truck_health",
	"rangeandobservationscale":"range_scale", "movementspeedscale":"move_scale", "attackspeedscale":"attack_scale",
	"vehicleandaircraftspeedscale":"vehicle_move_scale",
	"groundweaponrangescale":"ground_weapon_range_scale",
	"groundweapondamagescale":"ground_weapon_damage_scale",
	"hillaccuracymultiplier":"hill_accuracy", "hillcoverfraction":"hill_cover",
	"elevationbonusheightm":"elevation_cap_m","elevationaccuracybonus":"elevation_accuracy",
	"elevationrangebonus":"elevation_range","elevationprotection":"elevation_protection",
	"trenchclimbtimes":"trench_climb_seconds", "mortarshellspeedms":"mortar_shell_speed", "artilleryshellspeedms":"artillery_shell_speed",
	"unarmoredvehiclesuppressionweight":"vehicle_suppression_weight", "artilleryratescale":"artillery_rate_scale",
	"movingtargetaccuracymultiplier":"moving_target_accuracy", "maximumhitchance":"max_hit_chance",
	"nearmissradiusm":"near_miss_m", "missscatterradiusm":"miss_scatter_m", "suppressionwindows":"suppression_window",
	"infantrysuppressioncap":"infantry_suppression_cap", "infantrysuppressionbuilds":"infantry_suppression_build",
	"level2suppressionbuilds":"infantry_l2_suppression_build", "level3suppressionbuilds":"infantry_l3_suppression_build",
	"infantrysuppressionrecoverys":"infantry_suppression_recover", "generalsuppressioncap":"general_suppression_cap",
	"generalsuppressionbuilds":"general_suppression_build", "generalsuppressionrecoverys":"general_suppression_recover",
	"woodsedgesightdepthm":"woods_edge_sight_m", "woodsfirerevealdurations":"woods_fire_reveal_seconds",
	"woodscoversettletimenoranks":"woods_settle_seconds", "woodscoversettletimerank1s":"woods_settle_l2_seconds",
	"woodscoversettletimerank2s":"woods_settle_l3_seconds",
	"fortifieddronehitchance":"fortified_drone_hit", "fortifiedapachegunhitchance":"fortified_apache_gun_hit",
	"fortifiedapachemissilehitchance":"fortified_apache_missile_hit",
	"fortifiedairanddronedamagescale":"fortified_air_damage_scale", "airanddronesuppressionweight":"air_suppression_weight",
	"barrackslevel2kills":"barracks_l2_kills", "barrackslevel3kills":"barracks_l3_kills",
	"barrackslevel2upgradecostg":"barracks_l2_cost", "barrackslevel3upgradecostg":"barracks_l3_cost",
	"barrackslevel2upgradetimes":"barracks_l2_seconds", "barrackslevel3upgradetimes":"barracks_l3_seconds",
	"trainingbonusperextraduration":"training_bonus_per_extra", "level2retrainingcostg":"training_l2_retrain_cost",
	"level3retrainingcostg":"training_l3_retrain_cost", "barracksretrainingradius":"training_radius",
	"chinookfuelmultiplier":"air_chinook_fuel", "apachefuelmultiplier":"air_apache_fuel", "f18fuelmultiplier":"air_f18_fuel",
	"bmp2fuelmultiplier":"ground_bmp2_fuel", "apcfuelmultiplier":"ground_apc_fuel",
	"bradleyfuelmultiplier":"ground_bradley_fuel", "abramsfuelmultiplier":"ground_abrams_fuel",
	"apachehellfiremissiles":"apache_hellfire_ammo", "apachehellfiredamage":"apache_hellfire_damage",
	"apachehellfireshotspersecond":"apache_hellfire_rate", "apachehellfirerangeunits":"apache_hellfire_range",
	"f18bombs":"f18_bomb_ammo", "f18bombblastradiusm":"f18_bomb_blast_m", "f18cannondamage":"f18_cannon_damage",
	"f18cannonshotspersecond":"f18_cannon_rate", "f18cannonrangeunits":"f18_cannon_range",
	"aircraftrepairtimes":"aircraft_repair_seconds", "aircraftrearmtimes":"aircraft_rearm_seconds",
	"chinookinfantrycapacity":"chinook_capacity", "apcinfantrycapacity":"apc_capacity",
	"c130fuelmultiplier":"air_c130_fuel", "c130infantrycapacity":"c130_capacity",
	"littlebirdfuelmultiplier":"air_little_bird_fuel", "littlebirdinfantrycapacity":"little_bird_capacity",
	"paradropdescenttimes":"paradrop_descent_seconds", "paradropcompanyspacingm":"paradrop_spacing_m",
	"startingpopulation":"population_start", "startingworkingagepopulation":"population_working_start",
	"populationgrowthpermin":"population_growth", "buildingstaffrequired":"building_staff",
	"subsidizebirthratecostg":"birthrate_subsidy_cost", "subsidizebirthratedurations":"birthrate_subsidy_seconds",
	"infantryjammercostg":"jammer_cost", "infantryjammertrainingtimes":"jammer_seconds",
	"infantryjammerradiusmapunits":"jammer_radius",
	"flanksidedamagemultiplier":"flank_side_damage", "flankreardamagemultiplier":"flank_rear_damage",
	"suppressedturnratedegs":"flank_turn_rate", "fallbackboundm":"retro_bound_m", "smokeperunit":"unit_smoke",
	"fullaccuracyshareofweaponrange":"full_accuracy_range", "accuracyatmaximumrangemultiplier":"max_range_accuracy",
	"ewpairbaselinedistance":"ew_pair_baseline", "eworiginreportradius":"ew_origin_radius",
	"eworiginreportlifetimes":"ew_report_seconds",
	"frontsstartbaseincomegmin":"fronts_base_income", "outpostincomegmin":"outpost_gold",
	"outpostpopulationpermin":"outpost_population",
	"startingammobullets":"starting_ammo_bullets", "startingammoshells":"starting_ammo_shells", "startingammorockets":"starting_ammo_rockets",
	"outpoststartingbullets":"outpost_ammo_bullets", "outpoststartingshells":"outpost_ammo_shells", "outpoststartingrockets":"outpost_ammo_rockets",
	"truckbulletcapacity":"truck_ammo_bullets", "truckshellcapacity":"truck_ammo_shells", "truckrocketcapacity":"truck_ammo_rockets",
	"basicammobulletspermin":"basic_ammo_bullets_per_min", "basicammoshellspermin":"basic_ammo_shells_per_min", "basicammorocketspermin":"basic_ammo_rockets_per_min",
	"ammobulletsstorecap":"ammo_bullets_store_cap", "ammoshellsstorecap":"ammo_shells_store_cap", "ammorocketsstorecap":"ammo_rockets_store_cap",
	"boxcarammobulletscapacity":"boxcar_ammo_bullets", "boxcarammoshellscapacity":"boxcar_ammo_shells", "boxcarammorocketscapacity":"boxcar_ammo_rockets",
	"ammoreloadtimes":"ammo_reload_seconds", "ammolowwarningratio":"ammo_low_ratio", "vehicleammunitioncacheresearchrp":"research_vehicle_ammo_cache_cost",
	"pronecoverfraction":"prone_cover", "pronetransitiontimes":"prone_seconds", "proneconcealmentmultiplier":"prone_concealment", "autoproneidledelays":"auto_prone_idle_seconds",
	"vehiclecoverfraction":"vehicle_cover", "vehiclecoverreachm":"vehicle_cover_reach_m", "coversearchradiusm":"cover_search_m",
	"pinnedsuppressionratio":"pinned_suppression_ratio", "pinnedmovementscale":"pinned_move_scale", "pinnedfireratescale":"pinned_fire_rate_scale",
	"suppressionfireratepenalty":"suppression_fire_rate_penalty", "suppressionmomentumratio":"suppression_momentum_ratio",
	"suppressionmomentumbuildmultiplier":"suppression_momentum_build", "suppressionmomentumrecoveryscale":"suppression_momentum_recover",
	"movinginfantrysuppressionmultiplier":"moving_suppression_mult", "flankcrossfiresuppressionmultiplier":"flank_suppression_mult",
	"boundingadvancelegm":"bound_advance_m", "boundingadvancemaxlegtimes":"bound_leg_max_seconds", "unitspacingm":"unit_spacing_m",
	"boundingadvancefinalcoverm":"bound_final_cover_m",
	"frontalcovermultiplier":"frontal_cover_mult", "pinnedturnscale":"pinned_turn_scale", "boundingadvanceassaultshare":"bound_assault_share",
	"firesuperioritywaits":"superiority_wait_s", "aiflanksharevsdefender":"ai_flank_defender_share",
}
const WORK_NAMES := {"wall":"wall", "walls":"wall", "bunker":"bunker", "bunkers":"bunker", "duginbunker":"bunker",
	"duginbunkers":"bunker", "minefield":"minefield", "minefields":"minefield"}

static var loaded := false # True when the last load read a workbook.
static var source := "" # Path of the workbook last loaded.
static var changes: Array[String] = [] # "Bunker cost: 75 -> 25"
static var warnings: Array[String] = [] # Cells or rows that could not be used.
static var not_in_game: Array[String] = [] # Workbook rows the game does not have yet.

# Lower-case letters and digits only, without "information sheet".
static func key(text: String) -> String:
	var out := ""
	for c in text.to_lower():
		if (c >= "a" and c <= "z") or (c >= "0" and c <= "9"):
			out += c
	return out.replace("informationsheet","")

# One line for a notice: what loaded and what to look at.
static func summary() -> String:
	if not loaded:
		return "Balance workbook not loaded: built-in values (%s)" % ("; ".join(warnings) if not warnings.is_empty() else "none")
	return "Balance workbook loaded: %d changes from built-in values, %d warnings, %d rows not in the game yet" % [changes.size(),warnings.size(),not_in_game.size()]

# Reset to the built-in values, then overlay the workbook. False if it could not be read.
static func load_workbook(path := PATH) -> bool:
	var book := Reader.read(path)
	# F6 while Excel holds the file: keep what was loaded from it rather than falling back to built-in values.
	if book.error != "" and loaded and path == source:
		warnings.clear()
		warnings.append(book.error)
		return false
	Data.reset()
	Diplomacy.reset_balance()
	Mining.apply_settings(Data.SETTINGS)
	Forces.apply_settings(Data.SETTINGS)
	Forces.Combat.apply_settings(Data.SETTINGS)
	Fuel.apply_settings(Data.SETTINGS)
	loaded = false
	source = ""
	changes.clear()
	warnings.clear()
	not_in_game.clear()
	if book.error != "":
		warnings.append(book.error)
		return false
	var seen := {}
	setting_rows.clear()
	for tab: String in book.order:
		var rows: Dictionary = _read_settings(tab,book.sheets[tab],setting_rows)
		if SETTING_TABS.has(key(tab)):
			continue
		elif key(tab) == "diplomacy":
			_read_diplomacy(tab,rows)
		elif _header_row(rows,"buildtime") > 0:
			_read_buildings(tab,rows,seen)
		else:
			_read_units(tab,rows,seen)
	for id: String in Data.PRODUCTS:
		if not Data.PRODUCTS[id].get("pending",false) and not Data.PRODUCTS[id].has("stats_of") and not seen.has(id):
			warnings.append("%s is not in the workbook: built-in values kept" % Data.PRODUCTS[id].name)
	for id: String in Data.BUILDINGS:
		if not seen.has(id):
			warnings.append("%s is not in the workbook: built-in values kept" % Data.BUILDINGS[id].name)
	for id: String in Data.WORKS:
		if not seen.has(id):
			warnings.append("%s is not in the workbook: built-in values kept" % Data.WORKS[id].name)
	Data.apply_shared_stats()
	Data.apply_aircraft_settings() # After the Vehicle sheet and the Game Placeholders rows.
	Mining.apply_settings(Data.SETTINGS)
	Forces.apply_settings(Data.SETTINGS)
	Forces.Combat.apply_settings(Data.SETTINGS)
	Diplomacy.apply_settings(Data.SETTINGS)
	Fuel.apply_settings(Data.SETTINGS)
	loaded = true
	source = path
	return true

# Reads every setting row (a known label in column A, number in column B) on `tab` and returns the tab's other rows
# for the table readers. Other rows on the general tab (notes, text values) are ignored. A label found a second time
# is reported and the first value kept.
static func _read_settings(tab: String, rows: Dictionary, found: Dictionary) -> Dictionary:
	var rest := {}
	var numbered: Array = rows.keys()
	numbered.sort()
	for r: int in numbered:
		var id: String = SETTING_LABELS.get(key(rows[r].get("A","")),"")
		if id == "":
			rest[r] = rows[r]
			continue
		if found.has(id):
			warnings.append("%s!A%d (%s) repeats the setting already read at %s - ignored" % [tab,r,rows[r].get("A",""),found[id]])
			continue
		found[id] = "%s!A%d" % [tab,r]
		var text: String = rows[r].get("B","")
		var value: Variant = number(text)
		if value == null or float(value) < 0.0:
			warnings.append("%s!B%d (%s): \"%s\" is not usable - kept %s" % [tab,r,rows[r].get("A",""),text,_show(Data.SETTINGS[id])])
			continue
		_assign(Data.SETTINGS,id,float(value),"Setting")
	return rest

static func _read_diplomacy(tab: String, rows: Dictionary) -> void:
	var header_row := _header_row(rows,"resource")
	if header_row == 0:
		warnings.append("%s has no Resource header" % tab)
		return
	var columns := {}
	for pair: Array in _headers(rows[header_row]):
		if not columns.has(pair[1]):
			columns[pair[1]] = pair[0]
	var numbered: Array = rows.keys()
	numbered.sort()
	for row_number: int in numbered:
		if row_number <= header_row:
			continue
		var row: Dictionary = rows[row_number]
		var resource: String = row.get(columns.get("resource",""),"")
		if resource == "":
			continue
		var supplier := Diplomacy.supplier_for_resource(resource)
		if supplier == "":
			warnings.append("%s!%s%d (%s): unknown import resource" % [tab,columns.get("resource",""),row_number,resource])
			continue
		var terms: Dictionary = Diplomacy.SUPPLIERS[supplier]
		for field: Array in [["meetingfeeg","meeting_fee"],["importpricegunit","unit_price"]]:
			if not columns.has(field[0]):
				continue
			var column: String = columns[field[0]]
			var text: String = row.get(column,"")
			if text == "":
				continue
			var value: Variant = number(text)
			if value == null or float(value) < 0.0:
				_warn(tab,column,row_number,field[0],text,terms[field[1]])
			else:
				_assign(terms,field[1],float(value),terms.name)
		var unit: String = row.get(columns.get("unit",""),"")
		if unit != "":
			terms.unit = unit

# ---------------------------------------------------------------- parsing helpers

# Optional exponent: Excel saves small values as "8.3333333333333329E-2" (120 mm rate, 2026-12-15).
static var _number_pattern := RegEx.create_from_string("\\d*\\.?\\d+(?:[eE][-+]?\\d+)?")

# First number in the text ("60s" -> 60, ".15 per second" -> 0.15, "1,200" -> 1200), or null.
static func number(text: String) -> Variant:
	var match := _number_pattern.search(RegEx.create_from_string("(\\d),(\\d{3})").sub(text,"$1$2",true))
	if match == null:
		return null
	return match.get_string().to_float()

static func _is_none(text: String) -> bool:
	return key(text) in ["none","na","no",""]

# Shots per second: a plain number or "N per second"; "1 in air at a time" is not a rate.
static func rate(text: String) -> Variant:
	if _is_none(text):
		return 0.0
	if text.to_lower().contains("constant emission"):
		return 1.0
	var value: Variant = number(text)
	var plain := key(text).is_valid_float() or text.strip_edges().is_valid_float()
	if value == null or not (plain or text.to_lower().contains("per second") or text.to_lower().contains("/s") or text.to_lower().contains("per sec")):
		return null
	return value

static func armor(text: String) -> String:
	var lower := text.to_lower()
	if lower.contains("unarm") or _is_none(text):
		return "unarmored"
	if lower.contains("light"):
		return "light armor"
	if lower.contains("med"):
		return "medium armor"
	if lower.contains("hea") or lower.contains("hev"): # Also "Heayv Armor".
		return "heavy armor"
	return ""

# Armor penetration as a percent: "0.5" and "50%" both mean 50.
static func penetration(text: String) -> Variant:
	var value: Variant = number(text)
	if value == null:
		return 0.0 if _is_none(text) else null
	if text.contains("%") or float(value) > 1.0:
		return value
	return float(value)*100.0

static func _column_order(a: String, b: String) -> bool:
	return a.length() < b.length() or (a.length() == b.length() and a < b)

# [[column, key], ...] for one row, left to right.
static func _headers(row: Dictionary) -> Array:
	var columns: Array = row.keys()
	columns.sort_custom(_column_order)
	return columns.map(func(c): return [c,key(row[c])])

static func _header_row(rows: Dictionary, wanted: String) -> int:
	for r: int in rows:
		for c: String in rows[r]:
			if key(rows[r][c]) == wanted:
				return r
	return 0

static func _assign(target: Dictionary, field: String, value: Variant, label: String) -> void:
	var old: Variant = target.get(field)
	var same: bool = old == value or (typeof(old) in [TYPE_INT,TYPE_FLOAT] and typeof(value) in [TYPE_INT,TYPE_FLOAT] and is_equal_approx(float(old),float(value)))
	if not same:
		changes.append("%s %s: %s -> %s" % [label,field.replace("_"," "),_show(old),_show(value)])
	target[field] = value

# Target wording only counts as a change when it changes the target classes.
static func _assign_targets(target: Dictionary, text: String, label: String) -> void:
	var before: Array = Forces.parse_targets(String(target.get("targets","")))
	var after: Array = Forces.parse_targets(text)
	if before != after:
		changes.append("%s targets: %s -> %s (\"%s\")" % [label,", ".join(before),", ".join(after),text])
	target["targets"] = text

static func _show(value: Variant) -> String:
	if value == null:
		return "-"
	if typeof(value) == TYPE_FLOAT and is_equal_approx(value,roundf(value)):
		return str(int(value))
	return str(value)

static func _warn(tab: String, column: String, row: int, header: String, text: String, kept: Variant) -> void:
	warnings.append("%s!%s%d (%s): \"%s\" is not usable - kept %s" % [tab,column,row,header,text,_show(kept)])

# ---------------------------------------------------------------- buildings tab

static func _read_buildings(tab: String, rows: Dictionary, seen: Dictionary) -> void:
	var header_row := _header_row(rows,"buildtime")
	var columns := {}
	for pair: Array in _headers(rows[header_row]):
		if not columns.has(pair[1]):
			columns[pair[1]] = pair[0]
	var numbered: Array = rows.keys()
	numbered.sort()
	for r: int in numbered:
		if r <= header_row:
			continue
		var row: Dictionary = rows[r]
		var name: String = row.get("A","")
		var cost_text: String = row.get(columns.get("cost","B"),"")
		if name == "" or cost_text == "":
			continue # Section labels such as "Defensive Buildings".
		var id: String = BUILDING_NAMES.get(key(name),"")
		var target: Dictionary = {}
		if id != "":
			target = Data.BUILDINGS[id]
		else:
			id = WORK_NAMES.get(key(name),"")
			if id == "":
				not_in_game.append("%s (%s)" % [name,tab])
				continue
			target = Data.WORKS[id]
			target["placeholder"] = false
		seen[id] = true
		for field: Array in [["cost","cost"],["buildtime","seconds"],["health","health"]]:
			if not columns.has(field[0]):
				continue
			var column: String = columns[field[0]]
			var text: String = row.get(column,"")
			if text == "":
				continue
			var value: Variant = number(text)
			if value == null:
				_warn(tab,column,r,field[0],text,target.get(field[1]))
			else:
				_assign(target,field[1],value,target.name)
		var inputs: Array[String] = []
		for pair: Array in _headers(rows[header_row]):
			if not String(pair[1]).begins_with("input"):
				continue
			var input: String = row.get(pair[0],"").strip_edges()
			if input != "" and not _is_none(input) and not inputs.has(input):
				inputs.append(input)
		if not inputs.is_empty():
			_assign(target,"inputs",inputs,target.name)

# ---------------------------------------------------------------- unit blocks

static func _read_units(tab: String, rows: Dictionary, seen: Dictionary) -> void:
	var numbered: Array = rows.keys()
	numbered.sort()
	var title := ""
	var values_rows := {} # Rows already read as a block's values.
	for r: int in numbered:
		var first: String = rows[r].get("A","")
		if values_rows.has(r) or first == "":
			continue
		if not key(first).begins_with("healthforentireunit"):
			title = first # A block title.
			continue
		values_rows[r+1] = true
		if title == "":
			warnings.append("%s!A%d: headers without a unit name above them" % [tab,r])
			continue
		if TEAM_PARTS.has(key(title)) and rows.has(r+1):
			# A UAS Team is one product built from its Recon and Attack blocks.
			var part: Array = TEAM_PARTS[key(title)]
			seen[part[0]] = true
			_apply_team_part(tab,part[0],part[1],_headers(rows[r]),rows[r+1],r+1)
			title = ""
			continue
		if key(title) == "antiairsa7upgrade" and rows.has(r+1):
			var headers := _headers(rows[r]).filter(func(h): return h[1] not in ["healthforentireunit","numberofunits","hpperunit","armor"] and not String(h[1]).begins_with("movementspeed"))
			_apply_unit(tab,"",headers,rows[r+1],r+1,Data.SA7_UPGRADE)
			title = ""
			continue
		var id: String = UNIT_TITLES.get(key(title),"")
		if id == "" or not Data.PRODUCTS.has(id):
			not_in_game.append("%s (%s)" % [title,tab])
		elif not rows.has(r+1):
			warnings.append("%s!A%d: %s has headers but no values row" % [tab,r+1,title])
		else:
			seen[id] = true
			_apply_unit(tab,id,_headers(rows[r]),rows[r+1],r+1)
		title = ""

# One block of a combined UAS Team. The Recon block gives health, members, armor, range, movement,
# observation, population and time; the Attack block gives attack, damage type, armor penetration and
# area of effect. The team's cost is the two blocks' costs added.
const TEAM_FIELDS := {"recon":["health","members","personnel","seconds"],"attack":[]}
const TEAM_SHEET := {"recon":["armor","range","movement","observation","targets","rate","shots_per_second","firing","required_facility"],
	"attack":["attack","weapon","damage","armor_pen"]}
static func _apply_team_part(tab: String, id: String, part: String, headers: Array, values: Dictionary, r: int) -> void:
	var spec: Dictionary = Data.PRODUCTS[id]
	var before: Dictionary = spec.duplicate(true)
	var logged := changes.size()
	var warned := warnings.size()
	_apply_unit(tab,id,headers,values,r)
	changes.resize(logged) # Re-reported below for the fields this block owns.
	for i in range(warnings.size()-1,warned-1,-1):
		if warnings[i].contains("attack speed"):
			warnings.remove_at(i) # "1 in air at a time" is the drone rule, not a rate.
	var read: Dictionary = spec.duplicate(true)
	for field: String in before:
		spec[field] = before[field].duplicate(true) if before[field] is Dictionary or before[field] is Array else before[field]
	for field: String in TEAM_FIELDS[part]:
		_assign(spec,field,read[field],spec.name)
	for field: String in TEAM_SHEET[part]:
		if read.sheet.has(field):
			_assign(spec.sheet,field,read.sheet[field],spec.name)
	_assign(spec.cost_parts,part,float(read.cost),spec.name+" cost")
	spec.cost = float(spec.cost_parts.recon)+float(spec.cost_parts.attack)
	if part == "attack":
		for header: Array in headers:
			if header[1] == "aoesize":
				var size: Variant = number(values.get(header[0],""))
				_assign(spec.sheet,"aoe",0.0 if size == null else size,spec.name)

static func _apply_unit(tab: String, id: String, headers: Array, values: Dictionary, r: int, override: Dictionary = {}) -> void:
	var spec: Dictionary = Data.PRODUCTS[id] if override.is_empty() else override
	var sheet: Dictionary = spec.sheet
	var label: String = spec.name
	var movement := []
	var second := -1 # Index in headers of a "Second Weapon" column.
	var done := {}
	for i in headers.size():
		var column: String = headers[i][0]
		var header: String = headers[i][1]
		var text: String = values.get(column,"")
		if header.begins_with("secondweapon"):
			second = i
			break
		if header.begins_with("movementspeed"):
			movement.append(number(text))
			continue
		if done.has(header) or text == "":
			continue
		done[header] = true
		var value: Variant = null
		match header:
			"rangemultiplier", "attackmultiplier", "blastradiusm", "innerdispersionm", "outerdispersionm", "deployseconds", "packseconds":
				var mortar_fields := {"rangemultiplier":"range_multiplier","attackmultiplier":"attack_multiplier","blastradiusm":"blast_m",
					"innerdispersionm":"dispersion_inner_m","outerdispersionm":"dispersion_outer_m","deployseconds":"lay_seconds","packseconds":"recover_seconds"}
				value = number(text)
				if value == null or float(value) <= 0.0: _warn(tab,column,r,header,text,sheet.get(mortar_fields[header],0.0))
				else: _assign(sheet,mortar_fields[header],value,label)
			"healthforentireunit":
				value = number(text)
				if value == null: _warn(tab,column,r,header,text,spec.health)
				else: _assign(spec,"health",value,label)
			"numberofunits":
				value = number(text)
				if value == null: _warn(tab,column,r,header,text,spec.members)
				else: _assign(spec,"members",int(value),label)
			"weapontype":
				sheet["weapon"] = text # Descriptive text: recorded, not listed as a change.
			"damagetype":
				sheet["damage"] = text
			"attack":
				value = 0.0 if _is_none(text) else number(text)
				if value == null: _warn(tab,column,r,header,text,sheet.attack)
				else: _assign(sheet,"attack",value,label)
			"attackspeed":
				sheet["rate"] = text
				value = rate(text)
				if value == null: _warn(tab,column,r,"attack speed",text,sheet.shots_per_second)
				else: _assign(sheet,"shots_per_second",value,label)
			"armor":
				value = armor(text)
				if value == "": _warn(tab,column,r,header,text,sheet.armor)
				else: _assign(sheet,"armor",value,label)
			"range":
				value = 0.0 if _is_none(text) else number(text)
				if value == null: _warn(tab,column,r,header,text,sheet.range)
				else: _assign(sheet,"range",value,label)
			"targettype":
				_assign_targets(sheet,text,label)
			"observationrange":
				value = number(text)
				if value == null: _warn(tab,column,r,header,text,sheet.observation)
				else: _assign(sheet,"observation",value,label)
			"firingconditions":
				sheet["firing"] = text
			"productioncost":
				value = number(text)
				if value == null: _warn(tab,column,r,"production cost",text,spec.cost)
				else: _assign(spec,"cost",value,label)
			"productioncostpopulation":
				value = number(text)
				if value == null: _warn(tab,column,r,"population",text,spec.personnel)
				else: _assign(spec,"personnel",int(value),label)
			"productiontime":
				value = number(text)
				if value == null: _warn(tab,column,r,"production time",text,spec.seconds)
				else: _assign(spec,"seconds",value,label)
			"requiredfacility":
				sheet["required_facility"] = text # Recorded only: buildings and requirements stay as in code.
			"armorpenetration":
				value = penetration(text)
				if value == null: _warn(tab,column,r,"armor penetration",text,sheet.armor_pen)
				else: _assign(sheet,"armor_pen",value,label)
			"miningspeed":
				sheet["mining"] = text
			"accuracy", "accuracypercent":
				# Base hit chance of one projectile in percent ("50", "50%" or "0.5"); `campaign/combat.gd`.
				if _is_none(text):
					continue # Unarmed units.
				value = penetration(text)
				if value == null or float(value) <= 0.0 or float(value) > 100.0: _warn(tab,column,r,"accuracy",text,sheet.get("accuracy",50.0))
				else: _assign(sheet,"accuracy",value,label)
			"suppressionperprojectile":
				# Suppression events one hit or near miss counts for (rifle 1).
				value = 0.0 if _is_none(text) else number(text)
				if value == null: _warn(tab,column,r,"suppression per projectile",text,sheet.get("suppression",1.0))
				else: _assign(sheet,"suppression",value,label)
	if movement.size() == 3 and not movement.has(null):
		sheet["movement"] = movement # Recorded only: movement speeds are not modelled yet.
	if second >= 0:
		_apply_second_weapon(tab,spec,headers,values,second,r)

# "Second Weapon: MG" with following "Target" and "Range" columns. Applied to the
# Abrams' machine gun; other second weapons (artillery smoke) are recorded only.
static func _apply_second_weapon(tab: String, spec: Dictionary, headers: Array, values: Dictionary, start: int, r: int) -> void:
	var sheet: Dictionary = spec.sheet
	var text: String = values.get(headers[start][0],"")
	if not sheet.has("secondary"):
		sheet["second_weapon"] = text
		return
	var weapon: Dictionary = sheet.secondary
	var label: String = spec.name+" second weapon"
	var attack: Variant = number(text)
	if attack == null and text != "":
		_warn(tab,headers[start][0],r,"second weapon",text,weapon.attack)
	elif attack != null:
		_assign(weapon,"attack",attack,label)
	for i in range(start+1,headers.size()):
		var column: String = headers[i][0]
		var cell: String = values.get(column,"")
		match headers[i][1]:
			"target", "targets", "targettype":
				if cell != "":
					_assign_targets(weapon,cell,label)
			"range":
				var reach: Variant = number(cell)
				if reach == null and cell != "":
					_warn(tab,column,r,"second weapon range",cell,weapon.range)
				elif reach != null:
					_assign(weapon,"range",reach,label)

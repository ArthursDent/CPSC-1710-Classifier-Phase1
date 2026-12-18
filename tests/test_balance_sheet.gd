extends SceneTree

# Balance workbook (2026-11-13): the game reads the user's Excel workbook
# (balance/RTS Buildout.xlsx) directly and overlays it on the built-in values.
# Part 1 builds a small workbook with Godot's ZIPPacker and checks the parsing
# rules exactly. Part 2 loads the real workbook and checks it is fully usable,
# without pinning its numbers (they are the user's to change). Part 3 checks the
# in-game F6 reload.
const Reader = preload("res://campaign/xlsx_reader.gd")
const Balance = preload("res://campaign/balance.gd")
const Data = preload("res://campaign/production_data.gd")
const Forces = preload("res://campaign/forces.gd")
const Diplomacy = preload("res://campaign/diplomacy.gd")
const FIXTURE := "user://test_balance_fixture.xlsx"
const COMBAT_KEYS := ["hill_accuracy","hill_cover","vehicle_suppression_weight","artillery_rate_scale",
	"elevation_cap_m","elevation_accuracy","elevation_range","elevation_protection",
	"trench_climb_seconds",
	"moving_target_accuracy","max_hit_chance","near_miss_m","miss_scatter_m","suppression_window",
	"infantry_suppression_cap","infantry_suppression_build","infantry_l2_suppression_build","infantry_l3_suppression_build","infantry_suppression_recover",
	"general_suppression_cap","general_suppression_build","general_suppression_recover",
	"woods_edge_sight_m","woods_fire_reveal_seconds","woods_settle_seconds","woods_settle_l2_seconds","woods_settle_l3_seconds","fortified_drone_hit","fortified_apache_gun_hit",
	"fortified_apache_missile_hit","fortified_air_damage_scale","air_suppression_weight",
	"full_accuracy_range","max_range_accuracy",
	"prone_cover","prone_seconds","prone_concealment","auto_prone_idle_seconds",
	"vehicle_cover","vehicle_cover_reach_m","cover_search_m",
	"pinned_suppression_ratio","pinned_move_scale","pinned_fire_rate_scale",
	"suppression_fire_rate_penalty","suppression_momentum_ratio","suppression_momentum_build","suppression_momentum_recover",
	"moving_suppression_mult","flank_suppression_mult","unit_spacing_m",
	"frontal_cover_mult","pinned_turn_scale","bound_assault_share","superiority_wait_s","ai_flank_defender_share"]
var failures := 0

func live_combat_settings() -> Dictionary:
	var combat = Forces.Combat
	var infantry: Dictionary = combat.profile({"xp":0.0})
	var infantry_l2: Dictionary = combat.profile({"xp":100.0})
	var infantry_l3: Dictionary = combat.profile({"xp":300.0})
	var general: Dictionary = combat.profile({})
	return {"hill_accuracy":combat.HILL_ACCURACY,"hill_cover":combat.COVER.Hills,
		"elevation_cap_m":combat.ELEVATION_CAP_M,"elevation_accuracy":combat.ELEVATION_ACCURACY,
		"elevation_range":combat.ELEVATION_RANGE,"elevation_protection":combat.ELEVATION_PROTECTION,
		"trench_climb_seconds":combat.TRENCH_CLIMB_SECONDS,
		"vehicle_suppression_weight":combat.VEHICLE_SUPPRESSION_WEIGHT,"artillery_rate_scale":Data.SETTINGS.artillery_rate_scale,
		"moving_target_accuracy":combat.MOVING_TARGET,"max_hit_chance":combat.MAX_HIT_CHANCE,
		"near_miss_m":combat.NEAR_MISS_M,"miss_scatter_m":combat.MISS_SCATTER_M,"suppression_window":combat.EFFECTIVE_WINDOW,
		"infantry_suppression_cap":infantry.cap,"infantry_suppression_build":infantry.build,
		"infantry_l2_suppression_build":infantry_l2.build,"infantry_l3_suppression_build":infantry_l3.build,
		"infantry_suppression_recover":infantry.recover,
		"general_suppression_cap":general.cap,"general_suppression_build":general.build,"general_suppression_recover":general.recover,
		"woods_edge_sight_m":combat.WOODS_EDGE_SIGHT_M,"woods_fire_reveal_seconds":combat.WOODS_FIRE_REVEAL_SECONDS,
		"woods_settle_seconds":combat.WOODS_SETTLE_SECONDS[0],"woods_settle_l2_seconds":combat.WOODS_SETTLE_SECONDS[1],
		"woods_settle_l3_seconds":combat.WOODS_SETTLE_SECONDS[2],
		"fortified_drone_hit":combat.FORTIFIED_DRONE_HIT,"fortified_apache_gun_hit":combat.FORTIFIED_APACHE_GUN_HIT,
		"fortified_apache_missile_hit":combat.FORTIFIED_APACHE_MISSILE_HIT,"fortified_air_damage_scale":combat.FORTIFIED_AIR_DAMAGE_SCALE,
		"air_suppression_weight":combat.AIR_SUPPRESSION_WEIGHT,
		"full_accuracy_range":combat.FULL_ACCURACY_RANGE,"max_range_accuracy":combat.MAX_RANGE_ACCURACY,
		"prone_cover":combat.COVER.Prone,"prone_seconds":combat.PRONE_SECONDS,"prone_concealment":combat.PRONE_CONCEALMENT,
		"auto_prone_idle_seconds":combat.AUTO_PRONE_IDLE_SECONDS,"vehicle_cover":combat.COVER.Vehicle,
		"vehicle_cover_reach_m":combat.VEHICLE_COVER_REACH_M,"cover_search_m":combat.COVER_SEARCH_M,
		"pinned_suppression_ratio":combat.PINNED_RATIO,"pinned_move_scale":combat.PINNED_MOVE_SCALE,
		"pinned_fire_rate_scale":combat.PINNED_FIRE_RATE_SCALE,"suppression_fire_rate_penalty":combat.SUPPRESSION_FIRE_RATE_PENALTY,
		"suppression_momentum_ratio":combat.MOMENTUM_RATIO,"suppression_momentum_build":combat.MOMENTUM_BUILD,
		"suppression_momentum_recover":combat.MOMENTUM_RECOVER,"moving_suppression_mult":combat.MOVING_SUPPRESSION_MULT,
		"flank_suppression_mult":combat.FLANK_SUPPRESSION_MULT,"unit_spacing_m":combat.UNIT_SPACING_M,
		"frontal_cover_mult":combat.FRONTAL_COVER_MULT,"pinned_turn_scale":combat.PINNED_TURN_SCALE,"bound_assault_share":combat.BOUND_ASSAULT_SHARE,
		"superiority_wait_s":combat.SUPERIORITY_WAIT_S,"ai_flank_defender_share":combat.AI_FLANK_DEFENDER_SHARE}

func check_combat_settings(expected: Dictionary, context: String) -> void:
	var live := live_combat_settings()
	for id: String in COMBAT_KEYS:
		check(is_equal_approx(float(live[id]),float(expected[id])),"%s applies %s: %s expected %s" % [context,id,live[id],expected[id]])

func check(ok: bool, message: String) -> void:
	if not ok:
		failures += 1
		printerr(message)

func _initialize() -> void:
	call_deferred("_run")

# One worksheet part from {row: {column: text}}: numbers as numbers, text inline.
func sheet_xml(rows: Dictionary) -> String:
	var xml := '<?xml version="1.0" encoding="UTF-8" standalone="yes"?><worksheet xmlns="http://schemas.openxmlformats.org/spreadsheetml/2006/main"><sheetData>'
	for r: int in rows:
		xml += '<row r="%d">' % r
		for c: String in rows[r]:
			var text: String = rows[r][c]
			if text.is_valid_float():
				xml += '<c r="%s%d"><v>%s</v></c>' % [c,r,text]
			elif text.begins_with("s:"):
				xml += '<c r="%s%d" t="s"><v>%s</v></c>' % [c,r,text.substr(2)]
			else:
				xml += '<c r="%s%d" t="inlineStr"><is><t>%s</t></is></c>' % [c,r,text.xml_escape()]
		xml += '</row>'
	return xml+'</sheetData></worksheet>'

func write_fixture() -> void:
	var header := {"A":"Health for entire unit","B":"Number of Units","D":"Weapon Type","F":"Attack ","G":"Attack Speed","H":"Armor","I":"Range ",
		"J":"Movement Speed-Road","K":"Movement Speed Open Plain","L":"Movement Speed Forest","M":"Target Type","N":"Observation Range",
		"P":"Production Cost","Q":"Production Cost (Population)","R":"Production Time","T":"Armor Penetration %","U":"Second Weapon: MG","V":"Target","W":"Range"}
	var units := {
		1:{"A":"Infantry"},
		2:header,
		3:{"A":"160","B":"10","D":"Rifle","F":"5","G":"1.5 per second","H":"unarmored","I":"420 Units","J":"66 units per second","K":"60","L":"40","M":"Infantry, unarmored targets, armored with upgrades","N":"640","P":"55g","Q":"20","R":"25s","T":"0"},
		4:{"A":"Abrams Tank"},
		5:header,
		6:{"A":"300","B":"4","F":"55","G":".5 per second","H":"Heayv Armor","I":"1,100","M":"Infantry, Armor, Buildings","N":"1000","P":"360","R":"45s","T":"0.6","U":"Attack 30","V":"Infantry","W":"640"},
		7:{"A":"Drone Infantry"},
		8:header,
		9:{"A":"80","B":"4","F":"25","G":"1 in air at a time","H":"plywood","I":"1200 units","N":"1500 with observer drone","P":"75","R":"40s","T":"50%"},
		10:{"A":"Laser Tank"},
		11:header,
		12:{"A":"999","P":"1"},
		13:{"A":"Commander"},
		14:header,
		15:{"A":"120","B":"1","D":"None","F":"0","G":"1","H":"unarmored","I":"400","N":"600","P":"175","Q":"1","R":"12","T":"0"},
	}
	var buildings := {
		1:{"B":"Cost","C":"Build Time","D":"Health"},
		2:{"A":"s:0","B":"220g","C":"35s","D":"320"},
		3:{"A":"Vehicle Factory Upgrade 1","B":"300g","C":"60s","D":"500"},
		4:{"A":"Defensive Buildings"},
		5:{"A":"Dug in Bunkers","B":"30g","C":"twelve","D":"500"},
		6:{"A":"Mine field","B":"12g","C":"9s","D":"100"},
		7:{"A":"Military Training Complex","B":"500","C":"21","D":"600"},
		8:{"A":"Military Training Complex upgrade cost (g)","B":"480"},
		9:{"A":"Military Training Complex upgrade time (s)","B":"12"},
	}
	var parts := {
		"xl/workbook.xml":'<?xml version="1.0"?><workbook xmlns="http://schemas.openxmlformats.org/spreadsheetml/2006/main" xmlns:r="http://schemas.openxmlformats.org/officeDocument/2006/relationships"><sheets><sheet name="Buildings" sheetId="1" r:id="rId1"/><sheet name="Units &amp; Vehicles" sheetId="2" r:id="rId2"/></sheets></workbook>',
		"xl/_rels/workbook.xml.rels":'<?xml version="1.0"?><Relationships xmlns="http://schemas.openxmlformats.org/package/2006/relationships"><Relationship Id="rId1" Target="worksheets/sheet1.xml"/><Relationship Id="rId2" Target="/xl/worksheets/sheet2.xml"/></Relationships>',
		"xl/sharedStrings.xml":'<?xml version="1.0"?><sst xmlns="http://schemas.openxmlformats.org/spreadsheetml/2006/main"><si><r><t>Barr</t></r><r><t>acks</t></r><rPh><t>ignored</t></rPh></si></sst>',
		"xl/worksheets/sheet1.xml":sheet_xml(buildings),
		"xl/worksheets/sheet2.xml":sheet_xml(units),
	}
	var settings := {}
	for i in COMBAT_KEYS.size():
		var id: String = COMBAT_KEYS[i]
		var label: String = Balance.SETTING_LABELS.find_key(id)
		settings[i+1] = {"A":label,"B":str(float(Data.DEFAULT_SETTINGS[id])*0.8)}
	parts["xl/worksheets/sheet3.xml"] = sheet_xml(settings)
	parts["xl/workbook.xml"] = parts["xl/workbook.xml"].replace('</sheets>','<sheet name="Game Placeholders" sheetId="3" r:id="rId3"/></sheets>')
	parts["xl/_rels/workbook.xml.rels"] = parts["xl/_rels/workbook.xml.rels"].replace('</Relationships>','<Relationship Id="rId3" Target="worksheets/sheet3.xml"/></Relationships>')
	var zip := ZIPPacker.new()
	zip.open(ProjectSettings.globalize_path(FIXTURE))
	for part: String in parts:
		zip.start_file(part)
		zip.write_file((parts[part] as String).to_utf8_buffer())
		zip.close_file()
	zip.close()

func _fixture() -> void:
	write_fixture()
	var book := Reader.read(FIXTURE)
	check(book.error == "" and book.order == ["Buildings","Units & Vehicles","Game Placeholders"],"Reader lists the tabs: %s %s" % [book.error,book.order])
	check(book.sheets.Buildings[2].A == "Barracks","Shared rich-text strings are joined, phonetic runs skipped: %s" % book.sheets.Buildings[2].A)
	check(Reader.read("user://missing.xlsx").error.contains("not found"),"A missing workbook is reported")

	check(Balance.number("60s") == 60.0 and is_equal_approx(Balance.number(".15 per second"),0.15) and Balance.number("1,200 units") == 1200.0 and Balance.number("None") == null,"Numbers are taken from text with units")
	check(is_equal_approx(Balance.number("8.3333333333333329E-2"),1.0/12.0) and Balance.number("3 engineers") == 3.0,"Excel's scientific notation is read with its exponent")
	check(Balance.rate("1.25 per second") == 1.25 and Balance.rate("1") == 1.0 and Balance.rate("None") == 0.0 and Balance.rate("1 in air at a time") == null,"Rates need a plain number or 'per second'")
	check(Balance.armor("Heayv Armor") == "heavy armor" and Balance.armor("Light armor") == "light armor" and Balance.armor("Medium Armor") == "medium armor" and Balance.armor("unarmored") == "unarmored","Armor classes, typos included")
	check(Balance.penetration("0.5") == 50.0 and Balance.penetration("50%") == 50.0 and Balance.penetration("20") == 20.0 and Balance.penetration("0") == 0.0,"Armor penetration as a fraction or a percent")
	check(Forces.parse_targets("Infantry, unarmored targets, armored with upgrades") == ["infantry","unarmored"] and Forces.parse_targets("Infantry, Armor, Buildings") == ["infantry","armored"] and Forces.parse_targets("Armored Vehicles, buildings") == ["armored"] and Forces.parse_targets("Infantry, Stationary Targets") == ["infantry"] and Forces.parse_targets("All Types") == ["all"],"Workbook target wording parses into classes")

	check(Balance.load_workbook(FIXTURE) and Balance.loaded,"Fixture workbook loads")
	var expected := {}
	for id: String in COMBAT_KEYS:
		expected[id] = float(Data.DEFAULT_SETTINGS[id])*0.8
	check_combat_settings(expected,"Fixture workbook")
	var infantry: Dictionary = Data.PRODUCTS.infantry
	check(infantry.health == 160.0 and infantry.members == 10 and infantry.sheet.attack == 5.0 and infantry.sheet.shots_per_second == 1.5 and infantry.sheet.range == 420.0 and infantry.sheet.observation == 640.0 and infantry.cost == 55.0 and infantry.personnel == 20 and infantry.seconds == 25.0,"Infantry block applied: %s" % infantry)
	check(infantry.sheet.movement == [66.0,60.0,40.0],"Movement recorded (not modelled yet)")
	var abrams: Dictionary = Data.PRODUCTS.abrams
	check(abrams.health == 300.0 and abrams.sheet.armor == "heavy armor" and is_equal_approx(abrams.sheet.shots_per_second,0.5) and abrams.sheet.range == 1100.0 and abrams.sheet.armor_pen == 60.0 and abrams.seconds == 45.0,"Abrams block applied, 'Heayv Armor' and '1,100' included")
	check(abrams.sheet.secondary.attack == 30.0 and abrams.sheet.secondary.range == 640.0 and abrams.sheet.secondary.targets == "Infantry","Abrams second weapon applied")
	var drones: Dictionary = Data.PRODUCTS.drone_infantry
	check(drones.sheet.shots_per_second == 1.0 and drones.sheet.armor == "unarmored" and drones.sheet.observation == 1500.0 and drones.sheet.armor_pen == 50.0,"Unusable cells keep their built-in values")
	check(Balance.warnings.any(func(w): return w.begins_with("Units & Vehicles!G9") and w.contains("1 in air at a time")) and Balance.warnings.any(func(w): return w.begins_with("Units & Vehicles!H9") and w.contains("plywood")),"Unusable cells are reported by tab and cell: %s" % [Balance.warnings])
	check(Data.BUILDINGS.barracks.cost == 220.0 and Data.BUILDINGS.barracks.seconds == 35.0 and Data.BUILDINGS.barracks.health == 320.0,"Barracks row applied")
	check(Data.PRODUCTS.commander.cost == 175.0 and Data.PRODUCTS.commander.seconds == 12.0 and Data.PRODUCTS.commander.health == 120.0 and Data.PRODUCTS.commander.personnel == 1,"Commander block applies edited recruitment values")
	check(Data.BUILDINGS.training_complex.cost == 500.0 and Data.BUILDINGS.training_complex.seconds == 21.0 and Data.BUILDINGS.training_complex.health == 600.0 and Data.SETTINGS.complex_upgrade_cost == 480.0 and Data.SETTINGS.complex_upgrade_seconds == 12.0,"Complex row and upgrade settings apply edited values")
	check(Data.WORKS.bunker.cost == 30.0 and Data.WORKS.bunker.seconds == Data.DEFAULT_WORKS.bunker.seconds and not Data.WORKS.bunker.placeholder and Data.WORKS.minefield.cost == 12.0 and Data.WORKS.minefield.seconds == 9.0,"'Dug in Bunkers' and 'Mine field' rows applied to the works")
	check(Balance.warnings.any(func(w): return w.begins_with("Buildings!C5") and w.contains("twelve")),"Unusable building cells are reported")
	check(Balance.warnings.any(func(w): return w.contains("Technical is not in the workbook")) and Balance.warnings.any(func(w): return w.contains("Wall is not in the workbook")),"Missing units and works are reported and keep built-in values")
	check(Balance.not_in_game.has("Laser Tank (Units & Vehicles)") and Balance.not_in_game.has("Vehicle Factory Upgrade 1 (Buildings)") and not Balance.not_in_game.any(func(n): return n.begins_with("Defensive")),"Rows the game lacks are listed; section labels are not")
	check(Balance.changes.has("Infantry cost: 50 -> 55") and Balance.changes.has("Bunker cost: 100 -> 30"),"Changes are listed old -> new: %s" % [Balance.changes.slice(0,4)])
	var f := Forces.new()
	f.theatre = true
	var id := f.add_product("infantry",Vector2(300,600))
	check(f._units[id].hp == 160.0 and f._units[id].members == 10 and is_equal_approx(f._units[id].dps,10*5*1.5*0.8),"New units spawn with workbook values and the ground damage scale")
	Data.reset()
	check(Data.PRODUCTS.infantry.cost == 50.0 and Data.WORKS.bunker.cost == 100.0,"Reset restores the built-in values")
	check(not Balance.load_workbook("user://missing.xlsx") and not Balance.loaded and Data.PRODUCTS.infantry.cost == 50.0,"A missing workbook leaves built-in values in place")
	check_combat_settings(Data.DEFAULT_SETTINGS,"Missing workbook reset")
	DirAccess.remove_absolute(ProjectSettings.globalize_path(FIXTURE))

# Where each item setting lives after the 2026-11-19 cleanup; every other setting is on Global Settings.
const SETTING_HOME := {
	"ground_bmp2_fuel":"Vehicle Information Sheet", "ground_apc_fuel":"Vehicle Information Sheet",
	"ground_bradley_fuel":"Vehicle Information Sheet", "ground_abrams_fuel":"Vehicle Information Sheet",
	"complex_upgrade_cost":"Buildings", "complex_upgrade_seconds":"Buildings",
	"gold_mine_income":"Buildings","ore_per_steel":"Buildings","steel_seconds":"Buildings","ree_per_chip":"Buildings","chip_seconds":"Buildings",
	"crude_rate":"Buildings","pipeline_section_cost":"Buildings","pipeline_section_seconds":"Buildings","crude_per_fuel":"Buildings","fuel_seconds":"Buildings",
	"rail_section_cost":"Buildings","rail_section_steel":"Buildings","rail_section_seconds":"Buildings",
	"rail_section_health":"Buildings","rail_max_slope_pct":"Buildings","rail_min_curve_m":"Buildings",
	"train_cost_gold":"Buildings","train_cost_steel":"Buildings","train_seconds":"Buildings",
	"train_health":"Buildings","train_boxcars":"Buildings","train_speed_mps":"Buildings","train_fuel_scale":"Buildings",
	"munitions_seconds":"Buildings","munitions_steel":"Buildings","munitions_chips":"Buildings","munitions_fuel":"Buildings",
	"barracks_l2_kills":"Buildings","barracks_l3_kills":"Buildings","barracks_l2_cost":"Buildings","barracks_l3_cost":"Buildings",
	"barracks_l2_seconds":"Buildings","barracks_l3_seconds":"Buildings","training_bonus_per_extra":"Buildings",
	"training_l2_retrain_cost":"Buildings","training_l3_retrain_cost":"Buildings","training_radius":"Buildings",
	"uav_small_per_min":"Buildings","uav_medium_per_min":"Buildings","uav_large_per_min":"Buildings",
	"aircraft_repair_seconds":"Buildings","aircraft_rearm_seconds":"Buildings",
	"miner_load_rate":"Vehicle Information Sheet","miner_capacity":"Vehicle Information Sheet","ore_load_rate":"Vehicle Information Sheet",
	"ew_pair_baseline":"Vehicle Information Sheet","ew_origin_radius":"Vehicle Information Sheet","ew_report_seconds":"Vehicle Information Sheet",
	"apc_capacity":"Vehicle Information Sheet","air_chinook_fuel":"Vehicle Information Sheet","chinook_capacity":"Vehicle Information Sheet",
	"air_c130_fuel":"Vehicle Information Sheet","c130_capacity":"Vehicle Information Sheet",
	"uav_output_cap":"Vehicle Information Sheet","boxcar_uav_small":"Vehicle Information Sheet","boxcar_uav_medium":"Vehicle Information Sheet","boxcar_uav_large":"Vehicle Information Sheet",
	"factory_store_cap":"Vehicle Information Sheet","producer_output_cap":"Vehicle Information Sheet",
	"cargo_truck_boxcars":"Vehicle Information Sheet","cargo_handling_seconds":"Vehicle Information Sheet",
	"boxcar_gold":"Vehicle Information Sheet","boxcar_fuel":"Vehicle Information Sheet","boxcar_steel":"Vehicle Information Sheet",
	"boxcar_chips":"Vehicle Information Sheet","boxcar_munitions":"Vehicle Information Sheet",
	"air_apache_fuel":"Vehicle Information Sheet","apache_hellfire_ammo":"Vehicle Information Sheet","apache_hellfire_damage":"Vehicle Information Sheet",
	"apache_hellfire_rate":"Vehicle Information Sheet","apache_hellfire_range":"Vehicle Information Sheet",
	"air_f18_fuel":"Vehicle Information Sheet","f18_bomb_ammo":"Vehicle Information Sheet","f18_bomb_blast_m":"Vehicle Information Sheet",
	"f18_cannon_damage":"Vehicle Information Sheet","f18_cannon_rate":"Vehicle Information Sheet","f18_cannon_range":"Vehicle Information Sheet",
	"isr_seconds":"Infantry","isr_cost":"Infantry","isr_speed":"Infantry","fpv_seconds":"Infantry","fpv_cost":"Infantry","fpv_speed":"Infantry",
	"export_agreement_cost":"Diplomacy","export_low_price":"Diplomacy","export_middle_price":"Diplomacy","export_high_price":"Diplomacy",
	"munitions_export_price":"Diplomacy","diplomacy_truck_count":"Diplomacy","diplomacy_truck_health":"Diplomacy",
}

func check_strategy_balance(context: String) -> void:
	check(Forces.Combat.profile({"xp":0.0}).build == 10.0 and Forces.Combat.profile({"xp":100.0}).build == 5.0
		and Forces.Combat.profile({"xp":300.0}).build == 3.0,context+": infantry suppression is 10/5/3 per second")
	check(Data.BUILDINGS.artillery_factory.cost == 300.0 and Data.BUILDINGS.artillery_factory.seconds == 45.0,
		context+": Artillery Facility is 300g/45s")
	check(Data.BUILDINGS.helo_factory.cost == 450.0 and Data.BUILDINGS.helo_factory.seconds == 45.0,
		context+": Helo Factory is 450g/45s")
	check(Data.PRODUCTS.chinook.cost == 225.0 and Data.PRODUCTS.chinook.seconds == 35.0 and Data.PRODUCTS.chinook.fuel_scale == 3.0,
		context+": Chinook is 225g/35s and burns 3x fuel")
	check(Data.PRODUCTS.infantry.seconds == 16.0 and Data.PRODUCTS.drone_infantry.seconds == 30.0
		and Data.PRODUCTS.drone_infantry.sheet.attack == 125.0,context+": Infantry takes 16s; Drone Infantry takes 30s and deals 125")
	check(Data.PRODUCTS.apache.cost == 400.0 and Data.PRODUCTS.apache.seconds == 50.0 and Data.PRODUCTS.apache.fuel_scale == 5.0,
		context+": Apache is 400g/50s and burns 5x fuel")
	check(Data.PRODUCTS.s300.sheet.attack == 500.0,context+": S300 deals 500 per launcher")
	check(Data.BUILDINGS.air_factory.cost == 600.0 and Data.BUILDINGS.air_factory.seconds == 60.0,
		context+": Air Factory is 600g/60s")
	check(Data.BUILDINGS.uav_factory.cost == 200.0,context+": UAV Factory is 200g")

func _real_workbook() -> void:
	check(FileAccess.file_exists(Balance.PATH),"Balance workbook is in the project: %s" % Balance.PATH)
	check(Balance.load_workbook(),"Real workbook loads: %s" % [Balance.warnings])
	check(Data.BUILDINGS.ammo_cache.seconds == 15.0 and Data.PRODUCTS.engineer.name == "Engineers",
		"Playtest build time and Engineers name agree with the shipped workbook")
	check_combat_settings(Data.SETTINGS,"Real workbook")
	check_strategy_balance("Real workbook")
	for id: String in ["research_output","research_machine_gun_cost","research_shock_cost","research_raider_cost","research_grenades_cost","research_specialist_cost","research_cqb_cost","research_fast_rope_cost","research_airborne_drones_cost","research_capacity_cost","research_sniper_cost","research_tier_1_score","research_tier_2_score","research_tier_3_score","research_tier_4_score","equipment_machine_gun_cost","equipment_body_armour_cost","equipment_grenades_cost","equipment_javelin_cost","equipment_stinger_cost","equipment_sniper_cost"]:
		check(Balance.setting_rows.has(id),"Real workbook contains research setting "+id)
	check(Data.SETTINGS.get("research_artillery_range_cost") == 60 and Data.SETTINGS.get("research_gps_munition_cost") == 90 and Balance.setting_rows.has("research_gps_munition_cost"),"Artillery research costs load from the workbook")
	check(Balance.setting_rows.has("research_woodland_mobility_cost") and Data.SETTINGS.research_woodland_mobility_cost == 60,"Vehicle research workbook cost loads")
	check(Balance.setting_rows.has("research_vehicle_scout_cost") and Data.SETTINGS.research_vehicle_scout_cost == 90,"Vehicle scout research workbook cost loads")
	check(Balance.setting_rows.has("research_vehicle_airlift_cost") and Data.SETTINGS.research_vehicle_airlift_cost == 120,"Chinook vehicle transport workbook cost loads")
	for id: String in ["research_mobile_radar_cost","mobile_radar_sight_multiplier","mobile_radar_report_seconds"]:
		check(Balance.setting_rows.has(id),"Workbook contains mobile radar setting "+id)
	check(Data.SETTINGS.research_mobile_radar_cost == 120 and Data.SETTINGS.mobile_radar_sight_multiplier == 2.5 and Data.SETTINGS.mobile_radar_report_seconds == 30,"Radar settings load from workbook")
	check(Data.PRODUCTS.mobile_radar.cost == 150 and Data.PRODUCTS.mobile_radar.members == 1 and Data.PRODUCTS.mobile_radar.personnel == 2 and Data.PRODUCTS.mobile_radar.health == 100,"Radar vehicle block loads from workbook")
	for id: String in ["research_drone_defense_cost","vehicle_drone_defense_range_m","vehicle_drone_defense_seconds","vehicle_drone_defense_hit_pct"]:
		check(Balance.setting_rows.has(id),"Workbook contains vehicle drone defense setting "+id)
	check(Data.SETTINGS.research_drone_defense_cost == 90 and Data.SETTINGS.vehicle_drone_defense_range_m == 100 and Data.SETTINGS.vehicle_drone_defense_seconds == 2 and Data.SETTINGS.vehicle_drone_defense_hit_pct == 50,"Vehicle drone defense workbook values load")
	for id: String in ["yoyo","eyes","gps_hardened","ground_control","thermals","radio_relay","thermobaric","air_jammer","fiber_fpv","marsupial"]:
		check(Balance.setting_rows.has("research_%s_cost" % id),"Drone research cost loads from the workbook: "+id)
	check(Data.BUILDINGS.research_facility.cost == 250 and Data.BUILDINGS.research_facility.seconds == 60,"Research Facility workbook row loads")
	for id: String in COMBAT_KEYS:
		check(Balance.setting_rows.has(id),"Real workbook contains numeric combat setting %s" % id)
	check(Data.BUILDINGS.embassy.cost == 250.0 and Data.BUILDINGS.embassy.seconds == 30.0 and Data.BUILDINGS.embassy.health == 600.0,
		"Embassy balance is loaded from the Buildings tab")
	# Current commodity agreements are 100g; imports 10g except Munitions at 30g.
	check(Diplomacy.SUPPLIERS.steel.meeting_fee == 100.0 and Diplomacy.SUPPLIERS.advanced_munitions.meeting_fee == 100.0
		and Diplomacy.SUPPLIERS.semiconductor_chips.meeting_fee == 100.0 and Diplomacy.SUPPLIERS.steel.unit_price == 10.0
		and Diplomacy.SUPPLIERS.fuel.meeting_fee == 100.0 and Diplomacy.SUPPLIERS.fuel.unit_price == 10.0 and Diplomacy.SUPPLIERS.advanced_munitions.unit_price == 30.0,
		"Supplier fees and import prices are loaded from the Diplomacy tab")
	var ew: Dictionary = Data.PRODUCTS.ew_vehicle
	check(ew.health == 200.0 and ew.members == 4 and ew.cost == 100.0 and ew.seconds == 30.0
		and ew.sheet.range == 600.0 and ew.sheet.observation == 800.0 and ew.sheet.targets == "UAVs"
		and ew.sheet.movement == [200.0,180.0,10.0],
		"EW vehicle values are loaded from its workbook block: %s" % ew)
	print(Balance.summary())
	for line in Balance.changes:
		print("  changed: ",line)
	for line in Balance.warnings:
		print("  warning: ",line)
	for line in Balance.not_in_game:
		print("  not in the game yet: ",line)
	# Every unit and building the game has should be found, with numbers that make sense.
	for id: String in Data.PRODUCTS:
		var spec: Dictionary = Data.PRODUCTS[id]
		if spec.get("pending",false):
			continue
		check(not Balance.warnings.any(func(w): return w.begins_with(spec.name+" is not in the workbook")) or id == "engineer_technical","%s is in the workbook" % spec.name)
		check(spec.cost > 0 and spec.seconds > 0 and spec.health > 0 and spec.members > 0 and spec.sheet.range >= 0 and spec.sheet.observation > 0 and spec.sheet.armor in Forces.ARMOR_BLOCK,"%s has usable numbers" % spec.name)
	for id: String in Data.BUILDINGS:
		var building: Dictionary = Data.BUILDINGS[id]
		if id == "training_complex": check(not Balance.warnings.any(func(w): return w.begins_with(building.name+" is not in the workbook")),"Military Training Complex is in the workbook")
		check(building.cost > 0 and building.seconds > 0 and building.health > 0,"%s has usable numbers" % building.name)
	# Every setting row is read, none was unusable or repeated, and each sits on its planned sheet (2026-11-19 cleanup:
	# item settings under their line item, the rest on Global Settings).
	var setting_warnings: Array = Balance.warnings.filter(func(w): return w.contains("repeats the setting") 		or (w.contains(" is not usable") and Balance.SETTING_LABELS.has(Balance.key(w.get_slice("(",1).get_slice(")",0)))))
	check(setting_warnings.is_empty(),"Setting rows have no unusable or repeated cells: %s" % [setting_warnings])
	for id: String in Data.DEFAULT_SETTINGS:
		var where: String = Balance.setting_rows.get(id,"")
		check(where != "","Setting %s is in the workbook" % id)
		var tab: String = SETTING_HOME.get(id,"Global Settings")
		check(where.begins_with(tab+"!"),"Setting %s sits on %s (found at %s)" % [id,tab,where])
	check(Data.SETTINGS.uav_small_per_min == 10.0 and Data.SETTINGS.uav_medium_per_min == 3.0 and Data.SETTINGS.uav_large_per_min == 1.0,"Workbook carries independent UAV pool capacities: 10 Small / 3 Medium / 1 Long per minute")
	check(is_equal_approx(float(Data.SETTINGS.uav_production_scale),0.5),"Workbook applies the half-rate UAV production scale")
	for setting: String in Data.DEFAULT_SETTINGS:
		check(Data.SETTINGS.get(setting,-1.0) >= 0.0 and Balance.SETTING_LABELS.values().has(setting),"Setting %s is readable from the workbook" % setting)
	for setting: String in ["infantry_suppression_build","infantry_l2_suppression_build","infantry_l3_suppression_build","infantry_suppression_recover","general_suppression_build","general_suppression_recover"]:
		check(is_equal_approx(float(Data.SETTINGS[setting]),float(Data.DEFAULT_SETTINGS[setting])),"V2 suppression rate agrees between workbook and built-in matches: "+setting)
	Data.reset()

func _commercial_stat_parity() -> void:
	# Exercise actual unit spawning on both entry paths, not only the cells.
	Data.reset()
	var fallback := Forces.new()
	var baseline := {}
	for product: String in ["infantry","drone_infantry","engineer","commander","sniper_team","technical","anti_armor",
		"engineer_technical","abrams","bmp2","apc","bradley","bulldozer","breacher","miner","cargo_truck","artillery_105","artillery_155","s300"]:
		var id := fallback.add_product(product,Vector2(235,330))
		check(id != "","Fallback spawns "+product)
		if id == "": continue
		baseline[product] = fallback._units[id].duplicate(true)
	check(Balance.load_workbook(),"Commercial parity reads the shipped balance workbook")
	var workbook := Forces.new()
	for product: String in baseline:
		var id := workbook.add_product(product,Vector2(235,330))
		check(id != "","Workbook spawns "+product)
		if id == "": continue
		var unit: Dictionary = workbook._units[id]
		for field: String in ["speed","sight"]:
			check(is_equal_approx(float(unit[field]),float(baseline[product][field])),
				"Workbook and built-in %s agree on spawned %s" % [product,field])
		for terrain: String in unit.get("terrain_speed",{}):
			check(is_equal_approx(float(unit.terrain_speed[terrain]),float(baseline[product].get("terrain_speed",{}).get(terrain,-1))),
				"Workbook and built-in %s agree on %s speed" % [product,terrain])
	for product: String in ["s300","drone_infantry"]:
		check(is_equal_approx(float(Data.PRODUCTS[product].sheet.attack),float(Data.DEFAULT_PRODUCTS[product].sheet.attack)),
			"Workbook and built-in %s strike damage agree" % product)
	Data.reset()

func _world_reload() -> void:
	var game = load(ProjectSettings.get_setting("application/run/main_scene")).instantiate()
	root.add_child(game)
	current_scene = game
	game.set_physics_process(false)
	await process_frame
	check(Data.PRODUCTS.infantry.cost == Data.DEFAULT_PRODUCTS.infantry.cost,"Test runs keep built-in values")
	var key := InputEventKey.new()
	key.keycode = KEY_F6
	key.pressed = true
	Forces.Combat.apply_settings({"hill_accuracy":2.0,"hill_cover":0.8})
	game._unhandled_input(key)
	check(Balance.loaded and game.notice.begins_with("Balance workbook loaded"),"F6 reloads the workbook in game: %s" % game.notice)
	check_combat_settings(Data.SETTINGS,"World F6 reload")
	check_strategy_balance("World F6 reload")
	game.free()
	current_scene = null
	Data.reset()
	await process_frame

func _run() -> void:
	_fixture()
	_commercial_stat_parity()
	_real_workbook()
	await _world_reload()
	if failures == 0:
		print("PASS: xlsx reader, workbook parsing rules, change and warning reports, fallback, the real workbook, F6 reload")
	quit(1 if failures else 0)

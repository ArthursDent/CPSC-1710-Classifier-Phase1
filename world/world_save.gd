extends RefCounted

# The single save for the merged world: produced units, enemies, structures,
# production buildings with their queues, the treasury and the camera. Stored as
# Godot's binary variant format so vectors, packed arrays and every digit of a
# float round-trip exactly (the text format loses the last digit of some doubles).
# Saves from older versions are rejected, never migrated (development build).
const PATH := "user://world_save.dat"
const Registry = preload("res://world/site_registry.gd")
const MapStart = preload("res://world/two_site_start.gd")
const VERSION := 161 # Fixed cover facing (cover_facing, cover_at) for frontal cover.

static func snapshot(game) -> Dictionary:
	var forces = game.forces
	var economy = game.economy
	return {
		"version": VERSION,
		"research":{"blue":forces.research.blue.export_state(),"red":forces.research.red.export_state()},
		"scenario":game.scenario_state(),
		"sites":game.registry.export_state(forces.site_fuel) if "registry" in game and game.registry != null else {},
		"capture_points":game.capture_points.export_state() if "capture_points" in game and game.capture_points != null else [],
		"pending_fuel":{"blue":forces.vehicle_fuel_seconds,"red":forces.red_vehicle_fuel_seconds,"red_empty":forces.red_fuel_empty},
		"spectator": {"paused":game.duel_paused,"speed":game.duel_speed} if "spectator_mode" in game and game.spectator_mode else {},
		"commander":game.commander.export_live() if "commander" in game and game.commander != null else {},
		"units": forces._units.duplicate(true),
		"enemies": forces._enemies.duplicate(true),
		"neutrals": forces._neutrals.duplicate(true),
		"remembered": forces._remembered.duplicate(true),
		"structures": forces.field.structures.duplicate(true),
		"structure_positions": forces.field.structure_positions.duplicate(true),
		"structure_sides": forces.field.structure_sides.duplicate(true),
		"wall_axes": forces.wall_axes.duplicate(true),
		"piece_poses": forces.piece_poses.duplicate(true),
		"shell_effects": forces.shell_effects.duplicate(true),
		"rounds": forces.rounds.duplicate(true),
		"combat_clock": forces.combat_clock,
		"site_delta": game.site_delta,
		"player_kills": forces.player_kills,
		"commander_best_kills": forces.commander_best_kills,
		"trained_formations": game.trained_formations.duplicate(true),
		"ew_reports": forces.ew_reports.duplicate(true),
		"radar_reports": forces.radar_reports.duplicate(true),
		"combat_rng": forces.combat_rng.state,
		"work_sites": forces.work_sites.duplicate(true),
		"retro_drills": forces.retro_drills.duplicate(true),
		"bound_drills": forces.bound_drills.duplicate(true),
		"road_cells": forces.field.road_cells.duplicate(true),
		"bridge_cells": forces.field.bridge_cells.duplicate(true),
		"rail": forces.rail.export_state(),
		"hostile_buildings": forces.hostile_buildings.duplicate(true),
		"bunker_hp": forces.bunker_hp.duplicate(true),
		"next_number": forces._next_number,
		"raiding": forces.raiding,
		"raid_status": forces.raid_status,
		"economy": Registry.economy_state(economy),
		"production": game.production_view.production.export_state(),
		"diplomacy": game.diplomacy.export_state(),
		"mining": game.mining.export_state(),
		"fuel": game.fuel.export_state().merged({"empty":forces.fuel_empty}),
		"camera": {"focus":game.focus,"altitude":game.altitude,"tilt":game.tilt,"yaw":game.camera_yaw,"unit_view":game.unit_view_id},
		"selected": game.selected_id,
		"group": game.selected_group.duplicate(),
		"control_groups": game.control_groups.duplicate(true),
	}

# Empty string on success, otherwise why the data was refused. Nothing changes on failure.
static func restore(game, data: Variant) -> String:
	if typeof(data) != TYPE_DICTIONARY:
		return "Not a world save"
	if data.get("version",-1) != VERSION:
		return "Save version %s is not supported" % data.get("version","?")
	var saved_commander: Variant = data.get("commander",{})
	if not saved_commander is Dictionary: return "Save has invalid commander state"
	if OS.has_feature("commercial") and (saved_commander.get("external",false) or saved_commander.has("duel")):
		return "Research commander saves require a development build"
	if not data.get("research") is Dictionary or not data.research.has_all(["blue","red"]):
		return "Save is missing faction research"
	for faction: String in ["blue","red"]:
		var research_error: String = preload("res://campaign/research.gd").state_error(data.research[faction])
		if research_error != "": return research_error
	var scenario_error: String = game.scenario_error(data.get("scenario"))
	if scenario_error != "": return scenario_error
	for key: String in ["units","enemies","neutrals","remembered","structures","structure_positions","structure_sides","wall_axes","piece_poses","shell_effects","rounds","combat_clock","combat_rng","work_sites","road_cells","bridge_cells","rail","hostile_buildings","bunker_hp","next_number","economy","production","diplomacy","mining","fuel","camera","player_kills","capture_points"]:
		if not data.has(key):
			return "Save is missing %s" % key
	if not data.capture_points is Array:
		return "Save has invalid capture_points"
	# Nested values read below, checked here so a bad save is refused before anything changes.
	if not data.camera is Dictionary or not data.camera.has_all(["focus","altitude"]):
		return "Save has invalid camera"
	if not data.fuel is Dictionary or not data.fuel.has("empty"):
		return "Save has invalid fuel"
	if not saved_commander.is_empty() and not saved_commander.has("settings"):
		return "Save has invalid commander state"
	if saved_commander.has("duel") and not (saved_commander.get("provider_state") is Dictionary and saved_commander.provider_state.has("port") \
			and saved_commander.duel is Dictionary and saved_commander.duel.get("provider") is Dictionary and saved_commander.duel.provider.has("port")):
		return "Save has invalid duel state"
	var paired: bool = MapStart.paired(str(data.scenario.get("template","")))
	if paired:
		var sites_error: String = Registry.error(data.get("sites"),str(data.scenario.site).get_slice("_",0),str(data.scenario.get("template","")))
		if sites_error != "": return sites_error
		if not data.sites.get("fuel") is Dictionary: return "Save is missing site fuel"
	game.restore_scenario(data.scenario)
	if paired: game.registry.activate(game,data.sites.active)
	if "commander" in game:
		if game.commander != null:
			game.commander.close()
		game.commander = null
		if not data.get("commander",{}).is_empty():
			var live = load("res://campaign/commander/live_commander.gd")
			var controller = load("res://campaign/commander/duel_commander.gd") if data.commander.has("duel") else live
			var initial_provider = live.External.new({"non_blocking":true}) if data.commander.has("duel") else live.Scripted.new(data.commander.settings)
			if data.commander.has("fronts"):
				game.commander = load("res://campaign/commander/fronts_commander.gd").new({"world":game,"fronts_name":data.commander.fronts,"provider":initial_provider,"loading":true})
			else:
				game.commander = controller.new({"scenario":"economy","world":game,"provider":initial_provider,"record":false})
	var forces = game.forces
	forces.research.blue.import_state(data.research.blue)
	forces.research.red.import_state(data.research.red)
	forces._shared_routes.clear() # Routes shared before the load belong to the old state.
	forces._units = data.units.duplicate(true)
	forces._enemies = data.enemies.duplicate(true)
	forces._neutrals = data.neutrals.duplicate(true)
	forces._remembered = data.remembered.duplicate(true)
	# New group moves must not reuse a saved group's number, or the two would keep pace with each other.
	forces._next_cohort = 1
	for unit: Dictionary in forces._units.values()+forces._enemies.values():
		forces._next_cohort = maxi(forces._next_cohort,int(unit.get("move_cohort",0))+1)
	forces.field.structures = data.structures.duplicate(true)
	forces.field.structure_positions = data.structure_positions.duplicate(true)
	forces.field.structure_sides = data.structure_sides.duplicate(true)
	forces.shell_effects.assign(data.shell_effects.duplicate(true))
	forces.rounds.assign(data.rounds.duplicate(true))
	forces.combat_clock = data.combat_clock
	game.site_delta = float(data.get("site_delta",0.0))
	forces.player_kills = data.player_kills
	forces.commander_best_kills = int(data.get("commander_best_kills",0))
	game.trained_formations = data.get("trained_formations",[]).duplicate(true)
	forces.ew_reports = data.get("ew_reports",{}).duplicate(true)
	forces.radar_reports = data.get("radar_reports",{"blue":{},"red":{}}).duplicate(true)
	forces.combat_rng.state = data.combat_rng
	forces.work_sites = data.work_sites.duplicate(true)
	forces.retro_drills = data.get("retro_drills",[]).duplicate(true)
	forces.bound_drills = data.get("bound_drills",[]).duplicate(true)
	forces.wall_axes = data.wall_axes.duplicate(true)
	forces.piece_poses = data.piece_poses.duplicate(true)
	forces.field.road_cells.clear()
	forces.field.road_cells.merge(data.road_cells)
	forces.field.bridge_cells.clear()
	forces.field.bridge_cells.merge(data.bridge_cells)
	forces.Battlefield.road_revision += 1
	forces.works_revision += 1
	forces.rail.import_state(data.rail)
	forces.hostile_buildings = data.hostile_buildings.duplicate(true)
	forces.bunker_hp = data.bunker_hp.duplicate(true)
	forces._next_number = data.next_number
	forces.raiding = data.get("raiding",false)
	forces.raid_status = data.get("raid_status","Ready")
	forces.shots.clear()
	var economy = game.economy
	Registry.restore_economy(economy,data.economy)
	game.production_view.reset()
	game.production_view.production.import_state(data.production)
	game.diplomacy.import_state(data.diplomacy)
	game.mining.import_state(data.mining)
	game.fuel.import_state(data.fuel)
	if "capture_points" in game and game.capture_points != null:
		game.capture_points.import_state(data.capture_points)
	forces.fuel_empty = data.fuel.empty
	if paired:
		game.registry.restore_others(data.sites)
		forces.site_fuel = data.sites.fuel.duplicate(true)
	game.focus = data.camera.focus
	game.altitude = data.camera.altitude
	game.tilt = data.camera.get("tilt",0.0)
	if "camera_yaw" in game: game.camera_yaw = float(data.camera.get("yaw",0.0))
	if "unit_view_id" in game:
		game.unit_view_id = str(data.camera.get("unit_view",""))
		if "unit_view_button" in game and game.unit_view_button != null:
			game.unit_view_button.set_pressed_no_signal(game.unit_view_id != "")
	game.selected_id = data.get("selected","")
	game.selected_group.assign(data.get("group",[]))
	game.control_groups = data.get("control_groups",{}).duplicate(true)
	if "commander" in game:
		forces.red_drone_economy = null
		forces.red_fuel_empty = false
		forces.red_vehicle_fuel_seconds = 0.0
		if game.commander != null:
			game.commander.restore_live(data.commander)
		if "spectator_mode" in game:
			game.spectator_mode = data.get("commander",{}).has("duel")
			game.duel_paused = data.get("spectator",{}).get("paused",false)
			game.duel_speed = data.get("spectator",{}).get("speed",1.0)
			game.duel_pause.visible = true
			game.duel_rate.visible = game.spectator_mode
			game.duel_pause.text = "Resume" if game.duel_paused else "Pause"
			game.duel_rate.select([0.5,1.0,2.0,4.0].find(game.duel_speed))
			if game.spectator_mode:
				game.duel_settings = data.commander.settings.merged({"port":data.commander.provider_state.port,"blue_port":data.commander.duel.provider.port})
			game.set_fog(not game.spectator_mode)
		game.raid_button.disabled = game.commander != null or game.map_site_id != ""
		game.commander_button.disabled = game.map_site_id != ""
		game.duel_button.disabled = game.map_site_id != ""
		game.commander_button.text = "Restart test" if game.commander != null else "Commander test"
	forces._update_cover()
	var pending: Dictionary = data.get("pending_fuel",{})
	forces.vehicle_fuel_seconds = float(pending.get("blue",0.0))
	forces.red_vehicle_fuel_seconds = float(pending.get("red",0.0))
	forces.red_fuel_empty = bool(pending.get("red_empty",false))
	if game.player_side() == "red": forces.red_drone_economy = game.economy
	if paired: forces.set_world_buildings(game.registry.buildings)
	forces._update_observations()
	game.refresh_after_load()
	return ""

const MAGIC := "DRONERTS-WORLD"

# Written beside the target and renamed over it, so a failed write keeps the previous save.
static func write(data: Variant, path: String) -> bool:
	var pending := path+".tmp"
	var file := FileAccess.open(pending,FileAccess.WRITE)
	if file == null:
		return false
	var ok := file.store_buffer(MAGIC.to_ascii_buffer()) and file.store_var(data)
	file.flush()
	ok = ok and file.get_error() == OK
	file.close()
	if ok and DirAccess.rename_absolute(pending,path) == OK:
		return true
	DirAccess.remove_absolute(pending)
	return false

static func save(game, path := PATH) -> bool:
	return write(snapshot(game),path)

static func load_into(game, path := PATH) -> String:
	if not FileAccess.file_exists(path):
		return "No saved game"
	var file := FileAccess.open(path,FileAccess.READ)
	if file == null or file.get_length() <= MAGIC.length() or file.get_buffer(MAGIC.length()) != MAGIC.to_ascii_buffer():
		return "Not a world save"
	return restore(game,file.get_var(false))

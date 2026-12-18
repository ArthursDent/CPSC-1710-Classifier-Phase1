extends Node3D

# Merged campaign world (stages 1, 3, 4 and 5 of planning/merge.md). One theatre,
# one continuous camera from soldiers to the whole map, produced units as the
# only player forces, and town garrisons and raids as forces enemies. Ground is
# a Terrain3D theatre baked from the simulation's own terrain (tools/bake_world_terrain.gd).
# Heights are visual only: movement, sight and damage stay horizontal.
const SteelTheme = preload("res://world/steel_theme.gd")
const HUDControls = preload("res://world/hud_controls.gd")
const BattlefieldFeedback = preload("res://world/battlefield_feedback.gd")
const ProductIcons = preload("res://world/product_icons.gd")
const Fuel = preload("res://campaign/fuel.gd")
const World = preload("res://shared/world.gd")
const Map = preload("res://shared/two_site_map.gd")
const MapStart = preload("res://world/two_site_start.gd")
const Registry = preload("res://world/site_registry.gd")
const Atlas = preload("res://shared/campaign_atlas.gd")
const Economy = preload("res://campaign/economy.gd")
const Mining = preload("res://campaign/mining.gd")
const CapturePoints = preload("res://campaign/capture_points.gd")
const Diplomacy = preload("res://campaign/diplomacy.gd")
const Forces = preload("res://campaign/forces.gd")
const WorldSave = preload("res://world/world_save.gd")
const Breaching = preload("res://campaign/breaching.gd")
const ProductionView = preload("res://world/production_view.gd")
const RifleVisual = preload("res://prototype3d/rifle_visual.gd")
const InfantryCrowd = preload("res://world/infantry_crowd.gd")
const TechnicalVisual = preload("res://prototype3d/technical_visual.gd")
const VehicleModels = preload("res://world/vehicle_models.gd")
const AircraftModels = preload("res://world/aircraft_models.gd")
const AircraftVisual = preload("res://world/aircraft_visual.gd")
const VehicleVisual = preload("res://world/vehicle_visual.gd")
const DroneDefenseTurret = preload("res://world/drone_defense_turret.gd")
const AmmoCacheCrates = preload("res://world/ammo_cache_crates.gd")
const ScoutLaunchBox = preload("res://world/scout_launch_box.gd")
const Scenery = preload("res://world/scenery.gd")
const DroneVisual = preload("res://prototype3d/drone_visual.gd")
const BuildingVisual = preload("res://prototype3d/building_visual.gd")
const Field = preload("res://campaign/battlefield.gd")
const Fog = preload("res://prototype3d/fog.gd")
const Balance = preload("res://campaign/balance.gd")
const ProjectileVisuals = preload("res://prototype3d/projectile_visuals.gd")
const UnitUnderlay = preload("res://world/unit_underlay.gd")
const RangeRings = preload("res://world/range_rings.gd")
var range_rings
var ranges_held := false
const OilView = preload("res://world/oil_view.gd")
var oil_view := OilView.new()
const RailView = preload("res://world/rail_view.gd")
var rail_view := RailView.new()

const MIN_ALTITUDE := 5.0
const MAX_ALTITUDE := 9000.0
const ZOOM_STEP := 1.18
const YAW_RATE := 1.6 # rad/s for Q/E camera orbit.
# Unit models fade out and map symbols fade in across this altitude band.
const SYMBOL_FADE := Vector2(450.0,1100.0)
const MODEL_CUTOFF := 1400.0
const GLYPH_MIN := 250.0 # Fronts spectator: role glyphs from here up to MODEL_CUTOFF; plain models below.
const FAR_MEMBERS := 4 # Figures drawn per rifle company from FAR_ALTITUDE up; the rest are hidden and not posed.
const FAR_ALTITUDE := 400.0 # All 12 soldiers remain visible at camera height 375.
var infantry_lod_altitude := FAR_ALTITUDE # Benchmark override; normal play uses FAR_ALTITUDE.
const HUD_PERIOD := 0.1 # Seconds between refreshes of the treasury/oil/HUD text while the game runs.
const IDLE_VISIT := 0.1 # Seconds between animation visits to a settled, idle, non-firing company.
const STILL_SETTLE := 4.0 # Seconds unchanged before a still vehicle is done traversing, recoiling and easing.
const STILL_VISIT := 0.5 # It is then re-posed this often, which picks up anything _still leaves out.
const PICK_PIXELS := 28.0
const UNIT_VISUAL_SCALE := 1.65 # Models and formation spacing; simulation sizes stay authoritative.
# Infantry models are drawn at twice their original size (user, 2026-11-15).
const INFANTRY_SCALE := 2.0
const DEPOSIT_LABEL_COLORS := {"gold":Color("#f2d16b"),"iron":Color("#d49a7a"),"rare_earth":Color("#c3b2e8")}
# The suppression tag shows from this meter value (percent) and floats this many metres above the squad.
const SUPPRESSION_MARKER_MIN := 1.0
const SUPPRESSION_MARKER_HEIGHT := 9.0
const SUPPRESSION_COLOR := Color("#ff9a3c")
const DRONE_HEIGHT := 40.0 # Metres a drone model flies above the ground.
const FIXED_WING_HEIGHT := 150.0 # C-130 and F/A-18 fly well above helicopters and drones (playtest 2026-12-14).

func flight_height(unit: Dictionary) -> float:
	return FIXED_WING_HEIGHT if unit.get("variant","") in ["c130","f18"] else DRONE_HEIGHT
const MEMBERS := {"rifle":12, "technical":4, "armored_car":4, "large_drone":1, "105mm":4, "M777":4}
# Buildings the outpost starts with, already operational.
# Economy design (user, 2026-11-14): the game starts with a Construction Center, a Bulldozer, one Infantry squad and 500g.
const STARTING_BUILDINGS := [["construction_center",Vector2(212,333)]]
const VARIANT_COATS := {"commander":Color("#a99a55"),"engineer":Color("#8a7436"),"drone_infantry":Color("#46707c")}
const BLUE := Color("#3f8f84")
const SELECTED := Color("#f2d16b")
const RED := Color("#d0705c")
const STALE := Color("#b9b2a2")
const TARGET_COLOR := Color("#ff5a4a")
const TARGET_MARK_HEIGHT := 14.0
const HOSTILE_COAT := Color("#6f4a3b")
# Garrisons hold towns and posts. Values follow the Stonecross encounter's guards.
const GARRISONS := [
	{"id":"Stonecross garrison","district":"central","pos":Vector2(588,195),"hp":300.0,"bunker":true},
	{"id":"Woodland picket","district":"central","pos":Vector2(660,302),"hp":300.0,"bunker":false},
	{"id":"Cairn Pass garrison","district":"north","pos":Vector2(498,211),"hp":300.0,"bunker":false},
]
const FOG_PIXELS_PER_METRE := 0.25
const CENTRAL_TOWNS := [
	{"name":"Westhaven","pos":Vector2(128,278)}, {"name":"Birch Ferry","pos":Vector2(487,420)},
	{"name":"Stonecross","pos":Vector2(588,195)}, {"name":"Eastgate","pos":Vector2(849,141)},
]

var map_site_id := ""
var map_template := ""
var registry = null # world/site_registry.gd while several sites run at once.
var map_source_snapshot := {}
var map_options := {} # Tests may supply explicit launch options before adding the main scene.
var map_view: Node3D
var geography_nodes: Array[Node] = []
var geography_scenario := {}

var economy := Economy.new()
var mining := Mining.new()
var capture_points := CapturePoints.new()
var fuel := Fuel.new()
var diplomacy := Diplomacy.new()
var forces := Forces.new()
var camera := Camera3D.new()
var scene_environment: Environment
const FOG_DENSITY := 0.00014 # Per metre at ground level; thins to zero by FOG_CLEAR_ALTITUDE.
const FOG_CLEAR_ALTITUDE := 2500.0
var terrain: Terrain3D
var buildings: Array[Node3D] = []
var trees: MultiMeshInstance3D # First tree layer (one per Kenney tree variant in tree_layers).
var tree_layers: Array[MultiMeshInstance3D] = []
var rock_count := 0
@export var authored_scenery_enabled := true # Artist/performance comparison; not save state.
@export var ridge_outcrops_enabled := true # Authoring comparison; render-only, not save state.
var cover_count := 0
var tree_spots: Array[Transform3D] = [] # Ground transforms; headless renderers keep no multimesh data.
const TREE_SPACING := 8.0 # Metres; 11.3 / sqrt(2), twice the trees again (user, 2026-11-26).
const EDGE_REACH := 0.3 # Fraction of a wood's radius that lone trees may stray beyond it.
const TOWN_HOUSES := 5
const DRAPE_STEP := 3.0 # map units between samples when draping lines on terrain
var focus := Vector2.ZERO # metres on the ground plane (x, z)
var altitude := 1600.0
var selected_id := "" # Lead unit: status line, route and smoke button.
var selected_group: Array[String] = [] # Every selected unit (box select); includes the lead.
var control_groups := {} # 1-9 -> Array[String] of unit ids (Ctrl+n sets, n recalls, n twice centres)
var _group_tap := {0:0} # last recall: {group, msec}
var box_from: Variant = null # Screen point where a left press started, until release.
var search_from: Variant = null # Theatre point where an ISR search rectangle drag started.
var search_to := Vector2.ZERO
var hud_wait := 0.0
# Site economy, settling, outposts and capture points step at SITE_HZ with the summed time (user, 2026-12-11):
# all of them integrate delta, so totals match; HUD bars move in 0.1 s steps.
const SITE_HZ := 10.0
var site_delta := 0.0 # Simulated time since their last step.
var view_delta := 0.0 # Simulated time not yet shown: views update once per rendered frame.
var view_deferred := false # This frame's view update moved to the next frame (see _process).
var frame_start_usec := 0 # First world physics tick of this rendered frame; 0 until one runs (see _process).
var tail_from_usec := 0 # _process start of the last frame that ran no view sync; 0 if it synced.
var render_tail := -1.0 # Smoothed seconds from a no-sync _process to the next frame's start; < 0 until measured.
var drag_preview: MeshInstance3D = null # Right-drag formation preview, built on first use.
var trained_formations: Array = [] # Player Trained layouts: {name, slots} (max 3, saved)
var formation_speed := false # Group moves at the slowest unit's speed (true) or every unit at its own (false).
var formation := "line" # Shape a right-drag forms (selected-group HUD); a plain click is always the grid.
var occupy_marker: Label3D
var occupy_marker_tween: Tween
var right_from: Variant = null # Screen point where a right press on open ground started: a click moves, a drag forms up and faces.
var right_ctrl := false # Ctrl+Right-click orders Bounding Advance on release.
var select_box := ColorRect.new()
const BOX_PIXELS := 6.0 # A left drag farther than this selects by box instead of clicking.
const Formations = preload("res://campaign/formations.gd")
const GROUP_SPACING := 12.0 # Map units between units in a group move.
var unit_nodes := {} # id -> {"group","members","symbol","ring"}
var enemy_nodes := {} # same shape; shown only while observed
var neutral_nodes := {} # delivery trucks, visible and targetable while observed
var target_marks := {} # enemy id -> Label3D "TARGET" over an observed enemy a selected unit was ordered to attack
var stale_symbols := {} # id -> Label3D at the last observed position
const EWReports = preload("res://world/ew_reports.gd")
const ContactAlert = preload("res://world/contact_alert.gd")
var contact_alert := ContactAlert.new()
var side_tabs := VBoxContainer.new()
var contact_tab := Button.new()
var shortage_tab := Button.new()
var shortage_panel := PanelContainer.new()
var shortage_text := Label.new()
var last_contact_unit := ""
const SIDE_TILE_SIZE := Vector2(96,76)
const SIDE_TILE_TOP := 56.0
const SIDE_TILE_GAP := 4
var ew_view
var projectiles := ProjectileVisuals.new()
var show_projectiles := true # Off only to compare combat with and without effects.
var fog := Fog.new()
var fog_enabled := true
var raid_button := Button.new()
var fog_button := CheckButton.new()
var symbol_alpha := 0.0
var map_symbols: Array[Label3D] = []
var battlefield_feedback
var dragging := false
var tilt := 0.0 # Degrees the view is lowered toward the horizon (Ctrl+middle-drag; Home resets).
var camera_yaw := 0.0 # Radians around focus (0 = north-up; Q/E or Ctrl+middle-drag rotates; Home resets).
var unit_view_id := "" # Unit ID tracked in Total War-style ground Unit View (U / Insert / HUD button).
var unit_view_button := Button.new()
const MAX_TILT := 49.0
const MIN_PITCH_DEGREES := 3.0
var notice := ""
var notice_time := 0.0

var hud := CanvasLayer.new()
var treasury := RichTextLabel.new()
var counters := []
var rate_labels: Array[Label] = []
# Population (planning/population.md): Total and Working-Age pool readout under the top bar.
var population_label := Label.new()
var title_label := Label.new() # Top-left: the theatre and the game date (one minute is one month).
var dozer_button := Button.new()
var hover_panel := PanelContainer.new()
var hover_label := Label.new()
var hover_id := "" # The unit under the mouse, shown in the hover card.
var hover_probe: Variant = null # Tests set a screen point here in place of the real mouse.
var stock_labels := {} # resource -> count Label in the stockpile squares (bottom right)
var production_view := ProductionView.new()
var fit_button := Button.new()
var save_button := Button.new()
var smoke_button := Button.new()
var targeting_smoke := false # Next right-click fires the selected battery's smoke.
const STOCK_PANEL_WIDTH := 124.0 # The stockpile squares sit between the command bar and the minimap.
const MINIMAP_RESERVE := 168.0+8.0+14.0+STOCK_PANEL_WIDTH # Minimap square + window margin + frame and gap, kept clear at the bottom right.
var pending_order := "" # "move", "attack", "suppress" or "capture": the next left-click on the map carries it out.
var deposit_labels := {} # deposit id -> Label3D
const ORDER_KEYS := {KEY_M:"move", KEY_T:"attack", KEY_F:"suppress", KEY_C:"get_cover", KEY_G:"call_fire", KEY_B:"breach", KEY_P:"search", KEY_V:"fall_back"} # A and S pan the camera; Capture is right-click only.
const ORDER_HINTS := {"move":"Move: left-click ground","fall_back":"Fall Back: left-click a rally point; half the group covers while the other half moves","attack":"Attack: left-click an observed enemy",
	"attack_move":"Attack Move: left-click ground. Direct-fire units stop to fight, then resume moving.",
	"bound_advance":"Bounding Advance (or Ctrl+Right-click): alternating bounds from cover to cover while the other half overwatches.",
	"get_cover":"Get Cover (C): seek best cover within 25 m (Bunker > Trench/Building/Wall > Woods > High Ground > Behind Vehicle > Prone).",
	"prone":"Prone: toggle prone posture (+15% cover and concealment after 1.5 s; stationary, 1.5 s to stand).",
	"fire_at_will":"Toggle automatic engagement of visible targets in range.",
	"suppress":"Suppress: left-click a point to fire on, seen or not","breach":"Breach: left-click a river, trench or minefield · R turns the bridge",
	"call_fire":"Call for Fire: left-click an enemy your infantry can see; artillery must finish Lay Guns; artillery for infantry, jets for armor, both for mixed groups within 100 m",
	"freight_pickup":"Pick up: left-click a friendly Logistics Center, Rail Station, producer or Embassy",
	"freight_deliver":"Deliver: left-click a friendly Logistics Center or Rail Station",
	"train_move":"Move Train: left-click a connected friendly Rail Station",
	"train_pickup":"Train Pick up: left-click a connected friendly Rail Station",
	"train_deliver":"Train Deliver: left-click a connected friendly Rail Station",
	"search":"Search area: drag a rectangle on the ground with the left button",
	"paradrop":"Paradrop: left-click the drop zone; the C-130 flies there, the troops jump along its track and it flies home"}
var load_button := Button.new()
var status := Label.new()
var controls_help := Label.new()
const OutpostCapture = preload("res://campaign/outpost_capture.gd")
const LiveCommander = preload("res://campaign/commander/live_commander.gd")
const DuelCommander = preload("res://campaign/commander/duel_commander.gd")
const FrontsCommander = preload("res://campaign/commander/fronts_commander.gd")
var commander = null
var spectator_mode := false
var auto_haul := true: # Tests of other systems turn logistics off: materials and trade then move instantly.
	set(value):
		auto_haul = value
		if forces != null: forces.hauling = value and not spectator_mode
var duel_paused := false
var duel_speed := 1.0
var duel_settings := {}
var duel_button := Button.new()
var duel_pause := Button.new()
var duel_rate := OptionButton.new()
var commander_focus := OptionButton.new()
var commander_style := OptionButton.new()
var commander_button := Button.new()
var commander_label := Label.new()
const CommanderCards = preload("res://world/commander_cards.gd")
var commander_cards: CommanderCards
var capture_dir := ""
var capture_interval := 0.2
var capture_frames := true
var auto_quit := false
var _capture_accum := 0.0
var _capture_frame := 0
var _capture_end_frames := 0
var _capture_done := false
var _capture_ended_reason := ""
var _cam_focus_lock := Vector2.ZERO
var _cam_lock_time := 0.0

func player_side() -> String:
	return "red" if map_site_id.begins_with("red") else "blue"

func player_units() -> Dictionary:
	if player_side() == "blue": return forces._units
	var units := {}
	for id: String in forces._enemies:
		if not forces._enemies[id].get("structure",false) and forces._enemies[id].kind != "delivery_truck": units[id] = forces._enemies[id]
	return units

func player_snapshot() -> Array:
	return player_units().values().duplicate(true)

# At an outpost, a visiting Bulldozer can use its build deck without changing its permanent home.
func _build_site_of(unit: Dictionary) -> String:
	var site := String(unit.get("home_site_id",""))
	if registry == null or not unit.get("builder",false): return site
	var nearest := INF
	for outpost: String in registry.outposts:
		if not registry.records.has(outpost) or not registry.holds(outpost) or not Map.in_territory(outpost,unit.position): continue
		var distance: float = unit.position.distance_squared_to(Map.site_anchor(outpost))
		if distance < nearest:
			site = outpost
			nearest = distance
	return site

# The active site's units include Bulldozers working at a held forward outpost.
func site_units() -> Dictionary:
	var units := player_units()
	if registry == null: return units
	var own := {}
	for id: String in units:
		if _build_site_of(units[id]) == registry.active: own[id] = units[id]
	return own

func all_buildings() -> Dictionary:
	if registry == null: return production_view.production.buildings
	registry.refresh_buildings()
	return registry.buildings

func production_for(building_id: String):
	if registry != null:
		var site: String = registry.owner_of(building_id)
		if site != "": return registry.records[site].production
	return production_view.production

# Selection opens the owning site's economy. Visiting Bulldozers use the held outpost's build deck.
func follow_selection() -> void:
	if registry == null: return
	var site := _build_site_of(player_units().get(selected_id,{}))
	if selected_id == "": site = registry.owner_of(production_view.selected)
	if registry.records.has(site) and registry.holds(site) and site != registry.active:
		registry.activate(self,site) # First: cancelling a placement refreshes, which comes back here.
		production_view.cancel_placing()

# Tab: view the other site, at its Construction Center (its anchor if the Center is gone).
func switch_site() -> void:
	if registry == null: return
	var ids: Array = registry.records.keys().filter(func(id): return registry.holds(id) or id == registry.active)
	var next: String = ids[(ids.find(registry.active)+1)%ids.size()]
	production_view.cancel_placing()
	cancel_order()
	targeting_smoke = false
	selected_id = ""
	selected_group.clear()
	production_view.selected = ""
	registry.activate(self,next)
	var at: Vector2 = Map.site_anchor(next)
	for building: Dictionary in production_view.production.buildings.values():
		if building.kind == "construction_center": at = building.position
	focus = World.to_metres(at)
	_update_camera()
	_notify("Viewing %s" % next.replace("_"," ").capitalize())
	_sync_units(0.0)

func _map_launch() -> Dictionary:
	if not map_options.is_empty(): return map_options.duplicate()
	var args := OS.get_cmdline_user_args()
	if "--ridge-pass" in args: return {"site":"blue_north","template":"ridge_pass","red":"balanced"}
	if "--two-site-map-dev" not in args:
		return {"site":"blue_north","template":"fronts","red":"balanced"} if OS.has_feature("commercial") else {}
	var options := {"site":"","template":""}
	for arg: String in args:
		if arg.begins_with("--site="): options.site = arg.get_slice("=",1)
		if arg.begins_with("--template="): options.template = arg.get_slice("=",1)
		if arg.begins_with("--red="): options["red"] = arg.get_slice("=",1)
		if arg.begins_with("--blue="): options["blue"] = arg.get_slice("=",1)
		if arg.begins_with("--start="): options["start"] = arg.get_slice("=",1)
		if arg == "--model-duel": options["duel"] = true
		if arg == "--spectate": options["spectate"] = true
		if arg.begins_with("--blue-port="): options["blue_port"] = int(arg.get_slice("=",1))
		if arg.begins_with("--red-port="): options["red_port"] = int(arg.get_slice("=",1))
		if arg.begins_with("--brief="): options["brief"] = arg.get_slice("=",1)
		if arg.begins_with("--time-limit="): options["time_limit"] = float(arg.get_slice("=",1))
		if arg.begins_with("--capture-dir="): options["capture_dir"] = arg.get_slice("=",1)
		if arg.begins_with("--capture-interval="): options["capture_interval"] = float(arg.get_slice("=",1))
		if arg == "--no-jpg-frames": options["capture_frames"] = false
		if arg.begins_with("--speed="): options["speed"] = float(arg.get_slice("=",1))
		if arg == "--auto-quit": options["auto_quit"] = true
	return options

func _ready() -> void:
	name = "World"
	terrain = $Terrain3D
	add_child(InfantryCrowd.new())
	# The balance workbook applies in normal play. Test scripts (a scripted
	# SceneTree) keep the built-in values so their checks do not move with every
	# balance edit; test_balance_sheet covers the workbook itself.
	if get_tree().get_script() == null:
		Balance.load_workbook()
		_print_balance()
		_notify(Balance.summary())
	var options := _map_launch()
	var previous_map := Map.enabled
	Map.configure(false)
	if not options.is_empty():
		var error := MapStart.error(str(options.get("site","")),str(options.get("template","")))
		if error != "":
			push_error(error)
			get_tree().quit(2)
			return
		map_options = options
		MapStart.setup(self,options.site,options.template)
		if not options.get("duel",false) and (options.template == "ridge_pass" or str(options.get("red","")) != "" or str(options.get("blue","")) != ""):
			start_fronts_commander(str(options.get("red","balanced")),str(options.get("blue","")))
	else:
		if previous_map:
			forces = Forces.new()
			mining = Mining.new()
			production_view.production = ProductionView.Production.new()
		forces.theatre = true
		forces.set_drone_economy(economy)
		# Starting force: one rifle squad, one bulldozer and the starting gold (500).
		forces.add_product("infantry",Vector2(196,257))
		forces.add_product("bulldozer",Vector2(235,330))
		economy.gold = ProductionView.Data.SETTINGS.starting_gold
		economy.population = float(ProductionView.Data.SETTINGS.population_start)
		economy.working_age = float(ProductionView.Data.SETTINGS.population_working_start)
		economy.stockpiles.fuel = Fuel.STARTING_FUEL
		Economy.seed_starting_ammo(economy)
		for post: Dictionary in GARRISONS:
			var at := World.to_theatre(post.district,post.pos)
			if post.bunker:
				forces.field.place("bunker",at)
			forces.add_garrison(post.id,at,post.hp)
		diplomacy.initialize_trucks(forces)
	capture_points.reset(Map.enabled)
	_build_environment()
	_build_geography()
	_build_hud()
	production_view.world = self
	production_view.production.research = forces.research[player_side()]
	add_child(production_view)
	if map_site_id == "" and get_tree().get_script() == null:
		production_view.production.oil.reseed(randi())
	oil_view.world = self
	add_child(oil_view)
	rail_view.world = self
	add_child(rail_view)
	if map_site_id == "":
		for spec: Array in STARTING_BUILDINGS:
			production_view.production.add_building(spec[0],spec[1],true)
	forces.set_world_buildings(all_buildings())
	add_child(camera)
	range_rings = RangeRings.new(self)
	camera.near = 0.5
	camera.far = 40000.0
	camera.fov = 50.0
	camera.current = true
	terrain.set_camera(camera)
	battlefield_feedback = BattlefieldFeedback.new(self)
	projectiles.spread = 1.0/World.METRES_PER_UNIT
	projectiles.tracer_speed = 600.0 # Theatre ranges are ~500 m; keep flights under a second.
	add_child(projectiles)
	fog.pixels_per_meter = FOG_PIXELS_PER_METRE
	fog.origin_m = World.to_metres(World.BOUNDS.position)
	fog.size_px = Vector2i((World.to_metres(World.BOUNDS.size)*FOG_PIXELS_PER_METRE).ceil())
	fog.max_alpha = 0.45 # ACES darkens shadows; keep known ground readable.
	fog.fog_outside = false
	add_child(fog)
	if map_site_id == "": focus = World.to_metres(Vector2(240,280))
	_sync_units(0.0)
	_update_camera()
	_refresh()
	if map_site_id != "":
		DisplayServer.window_set_title("Modern Drone RTS - Fronts Model Duel" if options.get("duel",false) else "Modern Drone RTS - Map development")
		if OS.has_feature("commercial"): DisplayServer.window_set_title("Modern Drone RTS - Skirmish")
		raid_button.disabled = true
		commander_button.disabled = true
		duel_button.disabled = true
		if options.get("duel",false):
			start_fronts_duel(options)
		elif options.get("spectate",false) and commander != null:
			spectator_mode = true
			duel_paused = false
			duel_speed = 1.0
			forces.hauling = auto_haul
			focus = World.to_metres((Map.hub_anchor("blue")+Map.hub_anchor("red"))*0.5)
			altitude = 3800.0
			set_fog(false)
			duel_pause.visible = true
			duel_rate.visible = true
			duel_pause.text = "Pause"
			duel_rate.select(1)
			_sync_units(0.0)
			_update_camera()
			_refresh()
	elif "--model-duel" in OS.get_cmdline_user_args():
		var settings := {}
		for arg: String in OS.get_cmdline_user_args():
			if arg.begins_with("--blue-port="): settings["blue_port"] = int(arg.get_slice("=",1))
			if arg.begins_with("--red-port="): settings["port"] = int(arg.get_slice("=",1))
		start_model_duel(settings,"--record-match" in OS.get_cmdline_user_args())
	elif "--commander-test" in OS.get_cmdline_user_args():
		start_commander_test({"provider":"external"} if "--external-commander" in OS.get_cmdline_user_args() else {},
			"--record-match" in OS.get_cmdline_user_args())

func start_commander_test(settings: Dictionary = {}, record := false) -> void:
	if OS.has_feature("commercial") and settings.get("provider","") == "external": return
	if map_site_id != "":
		_notify("Restart the normal scene to use Commander test")
		return
	projectiles.reset()
	if commander != null:
		commander.close()
	spectator_mode = false
	duel_paused = false
	duel_speed = 1.0
	production_view.reset()
	production_view.production = ProductionView.Production.new()
	forces = Forces.new()
	forces.theatre = true
	economy = Economy.new()
	economy.income_per_minute = 0.0
	fuel = Fuel.new()
	mining = Mining.new()
	diplomacy = Diplomacy.new()
	forces.set_drone_economy(economy)
	diplomacy.initialize_trucks(forces)
	selected_id = ""
	selected_group.clear()
	control_groups.clear()
	box_from = null
	pending_order = ""
	forces.add_product("bulldozer",Vector2(235,330))
	# Prepared test bases use the normal catalogue, queues, gold and stock rules.
	var p = production_view.production
	for spec: Array in LiveCommander.BLUE_BUILDINGS:
		p.add_building(spec[0],spec[1],true)
	for spec: Array in LiveCommander.BLUE_FORCE:
		forces.add_product(spec[0],spec[1])
	p.add_building("uav_factory",Vector2(250,285),true)
	p.add_building("embassy",Vector2(275,315),true)
	p.add_building("oil_well",Vector2(170,330),true)
	p.add_building("refinery",Vector2(170,355),true)
	forces.add_product("drone_infantry",Vector2(285,285))
	var chosen := {"focus":commander_focus.get_item_text(commander_focus.selected).to_lower(),
		"name":commander_style.get_item_text(commander_style.selected).to_lower()}
	chosen.merge(settings,true)
	for i in commander_focus.item_count:
		if commander_focus.get_item_text(i).to_lower() == chosen.focus: commander_focus.select(i)
	for i in commander_style.item_count:
		if commander_style.get_item_text(i).to_lower() == chosen.name: commander_style.select(i)
	var provider = LiveCommander.External.new({"non_blocking":true,"focus":chosen.focus,"personality":chosen.name,
		"port":int(chosen.get("port",8765))}) if chosen.get("provider","") == "external" else LiveCommander.Scripted.new(chosen)
	var config := {"scenario":"economy","world":self,"provider":provider,
		"match_id":"live-%d-%d" % [Time.get_unix_time_from_system(),Time.get_ticks_msec()],"seed":1,"time_limit":1200,"record":record}
	if chosen.get("duel",false):
		config["blue_provider"] = LiveCommander.External.new({"non_blocking":true,"focus":chosen.focus,"personality":chosen.name,"port":int(chosen.get("blue_port",8766))})
		commander = DuelCommander.new(config)
		spectator_mode = true
		duel_settings = chosen.duplicate(true)
	else:
		commander = LiveCommander.new(config)
	for kind: String in ["oil_well","refinery"]:
		var at := Vector2(940,365 if kind == "oil_well" else 395)
		var id: String = commander.red_production.add_building(kind,at,true)
		forces.add_enemy_structure(commander.red_production.buildings[id])
	forces.add_enemy_product("drone_infantry",Vector2(865,290))
	p.oil.prepare_base(p,ProductionView.Production.OUTPOST)
	commander.red_production.oil.prepare_base(commander.red_production,Vector2(900,300))
	economy.stockpiles.fuel = Fuel.STARTING_FUEL
	Economy.seed_starting_ammo(economy)
	commander.red_economy.stockpiles.fuel = Fuel.STARTING_FUEL
	Economy.seed_starting_ammo(commander.red_economy)
	forces.set_world_buildings(p.buildings)
	commander._red_ids = commander._red_units().keys()
	commander._start_counts = {"red":commander._red_ids.size(),"blue":player_units().size(),
		"red_hp":commander._hp(commander._red_units()),"blue_hp":commander._hp(player_units())}
	commander_button.text = "Restart test"
	raid_button.disabled = true
	focus = World.to_metres(Vector2(250,300))
	altitude = 1300.0
	if spectator_mode:
		focus = World.to_metres((LiveCommander.BASE+LiveCommander.RED_HOME)*0.5)
		altitude = 3800.0
		set_fog(false)
	else:
		set_fog(true)
	refresh_after_load()
	_notify("%s %s / %s — destroy the enemy Construction Center; 20 minute limit" % ["External" if provider is LiveCommander.External else "Scripted",chosen.focus,chosen.name])
	if commander.recorder != null:
		# Rewrite the initial manifest after the complete prepared scenario exists.
		var manifest: Dictionary = commander.manifest({})
		manifest["balance"] = "current live settings"
		manifest["balance_values"] = {"settings":ProductionView.Data.SETTINGS,"buildings":ProductionView.Data.BUILDINGS,"products":ProductionView.Data.PRODUCTS,"works":ProductionView.Data.WORKS}
		manifest["victory"] = "enemy Construction Center destroyed; 1200 second draw"
		manifest["initial_snapshot"] = "initial.dat"
		manifest["live_replay"] = "UI events and binary checkpoints; not the deterministic headless replay format"
		var file := FileAccess.open(commander.recorder.folder.path_join("manifest.json"),FileAccess.WRITE)
		if file != null: # Keeps the first manifest if the rewrite cannot open.
			file.store_string(JSON.stringify(LiveCommander.Recorder.plain(manifest),"  ",false,true))
			file.close()
		WorldSave.save(self,commander.recorder.folder.path_join("initial.dat"))
	duel_pause.visible = true
	duel_rate.visible = spectator_mode
	duel_pause.text = "Pause"
	duel_rate.select(1)
	if spectator_mode: _notify("Spectating two external commanders. Camera: WASD / middle drag / wheel. Space pauses. Helpers must be running.")

# Project 1 slice 3b: a scripted Red commander for the fronts start (FrontsCommander.names()); without one Red stands.
# A `blue` personality (version 1 step 1, --blue=) also hands Blue to a scripted commander: commander against commander.
func start_fronts_commander(personality: String, blue := "") -> void:
	if map_template not in ["fronts","ridge_pass"] or registry == null or personality not in FrontsCommander.names() or (blue != "" and blue not in FrontsCommander.names()):
		push_error("Unknown fronts commander %s (choose %s)" % [personality if blue == "" or blue in FrontsCommander.names() else blue,", ".join(FrontsCommander.names())])
		return
	if commander != null: commander.close()
	commander = FrontsCommander.new({"world":self,"fronts_name":personality,"blue_name":blue,"seed":int(map_options.get("seed",1))})
	_notify("Red commander: %s" % personality.replace("_"," + ").capitalize()+("; Blue commander: %s" % blue.replace("_"," + ").capitalize() if blue != "" else ""))

func start_model_duel(settings: Dictionary = {}, record := false) -> void:
	if OS.has_feature("commercial"): return
	start_commander_test(settings.merged({"duel":true,"provider":"external"},true),record)

func start_fronts_duel(options: Dictionary = {}) -> void:
	if OS.has_feature("commercial"): return
	if map_template not in ["fronts","ridge_pass"] or registry == null: return
	if commander != null: commander.close()
	var brief := str(options.get("brief",""))
	var preset := str(options.get("start",""))
	if brief == "" and preset == "air_armor_clash":
		brief = "Close-quarters air, armor, infantry, and drone clash: seize air and fire superiority immediately using Apaches, F-18s, Abrams, infantry, and drone teams."
	elif brief == "" and preset == "combined_arms" and map_template == "ridge_pass":
		brief = "Fight for the central Ridge Pass objective and high ground using combined arms, then push through to destroy the enemy base."
	elif brief == "" and preset == "combined_arms":
		brief = "Fight in the neutral area to destroy the enemy army using combined arms"
	var mission := "Attack aggressively and use combined arms warfare (drones for ISR and strikes, artillery/mortars, armor, infantry, breachers, attack helicopters, and C-130 paradrops) to capture both enemy outposts and defeat the enemy." if brief == "" else brief
	var rules := "Ridge Pass duel: hold the central objective for income and destroy the enemy Construction Center to win. Live match: time continues while models think." if map_template == "ridge_pass" \
		else "Fronts late-stage duel: take and hold both enemy outposts to win. Live match: time continues while models think."
	var red_ext = LiveCommander.External.new({"non_blocking":true,"port":int(options.get("red_port",8765)),"mission":mission,"rules":rules,"personality":"free"})
	var blue_ext = LiveCommander.External.new({"non_blocking":true,"port":int(options.get("blue_port",8766)),"mission":mission,"rules":rules,"personality":"free"})
	commander = FrontsCommander.new({"world":self,"fronts_name":"balanced","provider":red_ext,"blue_provider":blue_ext,"record":false,
		"time_limit":float(options.get("time_limit",86400.0))})
	spectator_mode = true
	duel_paused = false
	duel_speed = float(options.get("speed",1.0))
	capture_dir = str(options.get("capture_dir",""))
	capture_interval = maxf(0.05,float(options.get("capture_interval",0.2)))
	capture_frames = bool(options.get("capture_frames",true))
	auto_quit = bool(options.get("auto_quit",false))
	_capture_accum = 0.0
	_capture_frame = 0
	_capture_end_frames = 0
	_capture_done = false
	_capture_ended_reason = ""
	_cam_focus_lock = Vector2.ZERO
	_cam_lock_time = 0.0
	if capture_dir != "": DirAccess.make_dir_recursive_absolute(capture_dir)
	forces.hauling = auto_haul # Keep logistics and exports running on Fronts.
	if map_template == "ridge_pass":
		focus = World.to_metres(Map.point([1415.0,1750.0]))
		altitude = 280.0
	elif preset == "air_armor_clash":
		focus = World.to_metres(Map.point([1415.0,0.0]))
		altitude = 240.0
	elif preset == "combined_arms":
		focus = World.to_metres(Map.point([1415.0,0.0]))
		altitude = 280.0
	else:
		focus = World.to_metres((Map.hub_anchor("blue")+Map.hub_anchor("red"))*0.5)
		altitude = 3800.0
	set_fog(false)
	duel_pause.visible = true
	duel_rate.visible = true
	duel_pause.text = "Pause"
	duel_rate.select(1)
	_sync_units(0.0)
	_update_camera()
	_refresh()
	_notify("Spectating Fronts model duel. Camera: WASD / middle drag / wheel. Space pauses.")

func _exit_tree() -> void:
	if commander != null:
		commander.close()
	if registry != null: registry.release()

# Select a new single-player game through the same entry point as normal launch.
func new_skirmish(template: String) -> void:
	if template not in ["fronts","ridge_pass"]: return
	var next = load(ProjectSettings.get_setting("application/run/main_scene")).instantiate()
	next.map_options = {"site":"blue_north","template":template,"red":"balanced"}
	get_tree().root.add_child(next)
	get_tree().current_scene = next
	queue_free()

# ---------------------------------------------------------------- scene

func _flat(color: Color) -> StandardMaterial3D:
	var material := StandardMaterial3D.new()
	material.albedo_color = color
	material.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	return material

func _build_environment() -> void:
	var world := WorldEnvironment.new()
	var environment := Environment.new()
	# Procedural sky with a pale haze at the horizon; distance fog shares its colour so far ground
	# fades into the sky. Fog thins out with altitude (see _update_atmosphere) so the whole-theatre
	# view stays clear.
	var sky_material := ProceduralSkyMaterial.new()
	sky_material.sky_top_color = Color("#4f7fb5")
	sky_material.sky_horizon_color = Color("#b7c9d3")
	sky_material.ground_horizon_color = Color("#b7c9d3")
	sky_material.ground_bottom_color = Color("#8a9aa0")
	sky_material.sun_angle_max = 30.0
	var sky := Sky.new()
	sky.sky_material = sky_material
	environment.background_mode = Environment.BG_SKY
	environment.sky = sky
	environment.ambient_light_source = Environment.AMBIENT_SOURCE_SKY # Cool sky fill in the shadows.
	environment.ambient_light_energy = 0.6 # Low fill so sun-facing and shaded hillsides separate (hill readability).
	environment.fog_enabled = true
	environment.fog_light_color = Color("#b7c9d3")
	environment.fog_sun_scatter = 0.25
	environment.fog_density = FOG_DENSITY
	environment.fog_sky_affect = 0.0
	environment.tonemap_mode = Environment.TONE_MAPPER_ACES
	environment.tonemap_exposure = 0.9
	environment.tonemap_white = 6.0
	environment.glow_enabled = true
	environment.glow_hdr_threshold = 1.0 # Only flashes, fire and sun glints bloom.
	environment.glow_intensity = 0.5
	environment.glow_bloom = 0.0
	environment.adjustment_enabled = true
	environment.adjustment_saturation = 0.9 # ACES already deepens colour.
	scene_environment = environment
	world.environment = environment
	add_child(world)
	var sun := DirectionalLight3D.new()
	sun.rotation_degrees = Vector3(-36,-28,0) # Azimuth -28 is mirrored in two_site_view's hillshade direction.
	sun.light_color = Color("#ffe9c4")
	sun.light_energy = 1.35
	sun.shadow_enabled = true
	sun.directional_shadow_mode = DirectionalLight3D.SHADOW_PARALLEL_2_SPLITS
	sun.shadow_blur = 1.6
	sun.directional_shadow_max_distance = 450
	add_child(sun)

# Haze belongs to ground-level views: it fades out as the camera climbs to the theatre overview,
# and thickens slightly near horizontal pitch so the dynamic 4.5 km horizon clip blends into the sky.
func _update_atmosphere() -> void:
	if scene_environment != null:
		var horizon_boost := lerpf(2.2,1.0,smoothstep(6.0,26.0,rad_to_deg(pitch())))
		scene_environment.fog_density = FOG_DENSITY*horizon_boost*clampf(1.0-altitude/FOG_CLEAR_ALTITUDE,0.0,1.0)

# Terrain height in metres at a ground position (x, z metres); 0 outside the baked regions.
func height_at(metres: Vector2) -> float:
	if Map.enabled: return Map.height_at(metres)
	var h := terrain.data.get_height(Vector3(metres.x,0,metres.y))
	return h if is_finite(h) else 0.0

# Point on the terrain above a theatre (map unit) position.
func ground(point: Vector2, lift := 0.0) -> Vector3:
	var m := World.to_metres(point)
	return Vector3(m.x,height_at(m)+lift,m.y)

# Where a unit at a theatre point is drawn: on a bridge deck when there is one, else the ground.
func _unit_ground(point: Vector2, lift := 0.0) -> Vector3:
	var at := ground(point,lift)
	var deck: Variant = production_view.deck_height(Vector2(at.x,at.z))
	if deck != null: at.y = float(deck)+lift
	return at

# Terrain-following polyline through theatre points, one sample every few map units.
func drape(points: Array, lift: float) -> PackedVector3Array:
	var result := PackedVector3Array()
	for i in points.size():
		if i == 0:
			result.append(ground(points[0],lift))
			continue
		var from: Vector2 = points[i-1]
		var to: Vector2 = points[i]
		var steps := maxi(1,ceili(from.distance_to(to)/DRAPE_STEP))
		for k in range(1,steps+1):
			result.append(ground(from.lerp(to,float(k)/steps),lift))
	return result

# Town houses and authored natural scenery, with atlas-seeded placement.
func _build_scenery() -> void:
	if Map.enabled: return
	var rng := RandomNumberGenerator.new()
	rng.seed = 1996
	var towns: Array = []
	for district: String in Atlas.DISTRICTS:
		var list: Array = CENTRAL_TOWNS if district == "central" else Atlas.towns(district)
		for town: Dictionary in list:
			towns.append(World.to_theatre(district,town.pos))
	for centre: Vector2 in towns:
		var placed := 0
		var tries := 0
		while placed < TOWN_HOUSES and tries < 60:
			tries += 1
			var spot := centre+Vector2.from_angle(rng.randf()*TAU)*rng.randf_range(14.0,30.0)
			var yaw := snappedf(rng.randf()*TAU,PI/2)
			if not World.terrain_at(spot) in ["Open","Hills"] or buildings.any(func(b): return b.position.distance_to(Vector3(World.to_metres(spot).x,b.position.y,World.to_metres(spot).y)) < 22.0):
				continue
			var house := BuildingVisual.new()
			var kind: String = ["c","e","i"][rng.randi()%3]
			house.setup(kind,World.to_metres(spot),yaw,height_at)
			add_child(house)
			buildings.append(house)
			placed += 1
	var spots: Array[Transform3D] = []
	var edge_spots: Array[Transform3D] = [] # Render-only stragglers beyond the wood; not simulation woods.
	for district: String in Atlas.DISTRICTS:
		var groves: Array = Atlas.woods(district)
		var radius := Field.WOODS_RADIUS*World.METRES_PER_UNIT
		var reach := radius*(1.0+EDGE_REACH)
		for owner in groves.size():
			# Overlapping groves form one wood: a spot belongs to the grove it is deepest inside, so
			# it is planted once and thinned only toward the outer rim of the whole wood.
			var middle := World.to_metres(World.to_theatre(district,groves[owner]))
			var steps := int(reach*2.0/TREE_SPACING)
			for gx in steps:
				for gz in steps:
					var m := middle+Vector2(-reach+(gx+rng.randf())*TREE_SPACING,-reach+(gz+rng.randf())*TREE_SPACING)
					var depth := INF
					var deepest := -1
					for g in groves.size():
						var d := m.distance_to(World.to_metres(World.to_theatre(district,groves[g])))/radius
						if d < depth:
							depth = d
							deepest = g
					if deepest != owner or depth > 1.0+EDGE_REACH:
						continue
					if depth <= 1.0 and World.terrain_at(World.from_metres(m)) == "Woods":
						var size := rng.randf_range(0.8,1.35)
						spots.append(Transform3D(Basis.from_euler(Vector3(0,rng.randf()*TAU,0)).scaled(Vector3.ONE*size),Vector3(m.x,height_at(m),m.y)))
					elif depth > 1.0 and World.terrain_at(World.from_metres(m)) in ["Open","Hills"]:
						# A few lone trees fading out beyond the rim.
						if rng.randf() > 0.3*(1.0-smoothstep(1.0,1.0+EDGE_REACH,depth)):
							continue
						var size := rng.randf_range(0.7,1.1)
						edge_spots.append(Transform3D(Basis.from_euler(Vector3(0,rng.randf()*TAU,0)).scaled(Vector3.ONE*size),Vector3(m.x,height_at(m),m.y)))
	tree_spots = spots.duplicate()
	# Authored trees, rocks, cliffs and ground cover (world/scenery.gd).
	tree_layers = Scenery.trees(self,spots,"Woods",authored_scenery_enabled)
	trees = tree_layers[0]
	Scenery.trees(self,edge_spots,"Edge",authored_scenery_enabled)
	rock_count = Scenery.rocks(self,height_at,rng,ridge_outcrops_enabled,authored_scenery_enabled)
	cover_count = Scenery.ground_cover(self,height_at,rng,authored_scenery_enabled)

func _label(text: String, at: Vector3, font_size: int, color: Color) -> Label3D:
	var label := Label3D.new()
	label.text = text
	label.position = at
	label.font_size = font_size
	label.outline_size = maxi(4,font_size/5)
	label.modulate = color
	label.outline_modulate = Color("#16211f")
	label.billboard = BaseMaterial3D.BILLBOARD_ENABLED
	label.fixed_size = true
	label.pixel_size = 0.0006
	label.no_depth_test = true
	label.render_priority = 110 # Above the fog overlay (100).
	add_child(label)
	return label

# Paper-map layer: district seams, borders, district and town names.
func _build_map_symbols() -> void:
	if Map.enabled:
		terrain.visible = false
		map_view = preload("res://world/two_site_view.gd").new()
		add_child(map_view)
		map_view.setup(self)
		return
	var lines := ImmediateMesh.new()
	var strips: Array = []
	for district: String in Atlas.DISTRICTS:
		var border: Array = []
		for vertex: Vector2 in Atlas.border(district):
			border.append(World.to_theatre(district,vertex))
		strips.append(border)
	for y in [0.0,540.0]:
		strips.append([Vector2(0,y),Vector2(960,y)])
	for strip: Array in strips:
		lines.surface_begin(Mesh.PRIMITIVE_LINE_STRIP)
		for vertex: Vector3 in drape(strip,1.5):
			lines.surface_add_vertex(vertex)
		lines.surface_end()
	var overlay := MeshInstance3D.new()
	overlay.name = "MapLines"
	overlay.mesh = lines
	overlay.material_override = _flat(Color("#5a2f2a"))
	add_child(overlay)
	_build_water()
	for district: String in Atlas.DISTRICTS:
		var name_label := _label(Atlas.NAMES[district].to_upper()+" DISTRICT",ground(World.to_theatre(district,Vector2(780,40)),12),40,Color("#f1ead2"))
		map_symbols.append(name_label)
		var towns: Array = CENTRAL_TOWNS if district == "central" else Atlas.towns(district)
		for town: Dictionary in towns:
			map_symbols.append(_label("◆ "+town.name,ground(World.to_theatre(district,town.pos),12),30,Color("#f6eed4")))

# The baked riverbed texture reads as grey mud, so a blue sheet is draped over every river (user, 2026-11-26).
const WATER_STEP := 4.0 # Map units: longest water triangle edge, so the sheet follows the carved bed.
const WATER_COLOR := Color(0.05,0.22,0.5) # Opaque, so overlapping river polygons leave no darker patch.
func _build_water() -> void:
	var surface := SurfaceTool.new()
	surface.begin(Mesh.PRIMITIVE_TRIANGLES)
	for district: String in Atlas.DISTRICTS:
		for polygon: Array in Atlas.rivers(district):
			var shape := PackedVector2Array()
			for vertex: Vector2 in polygon: shape.append(World.to_theatre(district,vertex))
			var indices := Geometry2D.triangulate_polygon(shape)
			for i in range(0,indices.size(),3):
				_water_triangle(surface,shape[indices[i]],shape[indices[i+1]],shape[indices[i+2]])
	var node := MeshInstance3D.new()
	node.name = "Water"
	node.mesh = surface.commit()
	var material := StandardMaterial3D.new()
	material.albedo_color = WATER_COLOR
	material.cull_mode = BaseMaterial3D.CULL_DISABLED
	material.roughness = 0.6
	node.material_override = material
	node.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	add_child(node)

# Split the longest edge until every piece is small.
func _water_triangle(surface: SurfaceTool, a: Vector2, b: Vector2, c: Vector2) -> void:
	var ab := a.distance_to(b)
	var bc := b.distance_to(c)
	var ca := c.distance_to(a)
	var longest := maxf(ab,maxf(bc,ca))
	if longest > WATER_STEP:
		if longest == ab:
			_water_triangle(surface,a,(a+b)*0.5,c)
			_water_triangle(surface,(a+b)*0.5,b,c)
		elif longest == bc:
			_water_triangle(surface,a,b,(b+c)*0.5)
			_water_triangle(surface,a,(b+c)*0.5,c)
		else:
			_water_triangle(surface,a,b,(c+a)*0.5)
			_water_triangle(surface,(c+a)*0.5,b,c)
		return
	for point: Vector2 in [a,b,c]:
		surface.set_normal(Vector3.UP)
		surface.add_vertex(ground(point,0.6))

# Resource markers retain their existing interaction footprint and map labels.
func _build_deposits() -> void:
	for deposit: Dictionary in mining.deposits:
		var resource: String = deposit.get("resource","gold")
		var visual: MeshInstance3D
		visual = preload("res://world/gold_deposit_visual.gd").build(resource)
		visual.position = ground(deposit.position)
		visual.name = "Deposit_"+deposit.id
		add_child(visual)
		var label: Label3D = _label("◆ %s deposit" % Mining.RESOURCE_NAMES[resource].replace(" Ore",""),ground(deposit.position,12),26,DEPOSIT_LABEL_COLORS[resource])
		label.visible = false # Shown only under the mouse (user, 2026-11-26).
		deposit_labels[deposit.id] = label

# Deposit labels show ownership and capture progress (shown at map altitude with the other symbols).
func _sync_deposits() -> void:
	for deposit: Dictionary in mining.deposits:
		var label: Label3D = deposit_labels.get(deposit.id)
		if label == null:
			continue
		var resource: String = deposit.get("resource","gold")
		if Map.enabled and altitude >= 3000.0:
			var short_text: String = "◆ "+{"gold":"G","iron":"I","rare_earth":"RE"}[resource]
			if label.text != short_text: label.text = short_text
			if label.font_size != 20: label.font_size = 20
			continue
		if label.font_size != 26: label.font_size = 26
		if resource != "gold":
			# Legacy deep mines need an approach road; development-map edge pads meet Open ground.
			var mine_name: String = ProductionView.Data.BUILDINGS[Mining.mine_of(resource)].name
			var free := "free: build a %s%s" % [mine_name,""]
			var ownership := "your mine" if deposit.owner == player_side() else ("enemy mine" if deposit.owner != "" else free)
			var next_text := "◆ %s deposit · %s · %s" % [Mining.RESOURCE_NAMES[resource].replace(" Ore",""),ownership,_left_text(deposit)]
			if label.text != next_text: label.text = next_text
			var next_color: Color = DEPOSIT_LABEL_COLORS[resource] if deposit.owner in ["",player_side()] else Color("#c9c4b4")
			if label.modulate != next_color: label.modulate = next_color
			continue
		var state := "yours" if deposit.owner == player_side() else ("enemy" if deposit.owner != "" else ("capturing %d%%" % roundi(deposit.capture/Mining.CAPTURE_SECONDS*100.0) if deposit.capture > 0.0 else "neutral"))
		var gold_text := "◆ Gold deposit · %s · %s" % [state,_left_text(deposit)]
		if label.text != gold_text: label.text = gold_text
		var gold_color := Color("#f2d16b") if deposit.owner == player_side() else Color("#c9c4b4")
		if label.modulate != gold_color: label.modulate = gold_color

func _left_text(deposit: Dictionary) -> String:
	var left := Mining.remaining(deposit)
	return "mined out" if left <= 0.0 else "%d left" % ceili(left)

func _build_hud() -> void:
	add_child(hud)
	hud.add_child(contact_alert)
	_build_side_tabs()
	var bar := Panel.new()
	bar.theme = SteelTheme.build()
	bar.position = Vector2.ZERO
	bar.size = Vector2(1184,40)
	hud.add_child(bar)
	title_label.text = "THEATRE  ·  produced units"
	title_label.name = "TheatreTitle"
	title_label.position = Vector2(10,8)
	title_label.add_theme_font_size_override("font_size",14)
	hud.add_child(title_label)
	var resource_back := Panel.new()
	resource_back.name = "ResourceReadout"
	resource_back.position = Vector2(192,2)
	resource_back.size = Vector2(560,36)
	resource_back.mouse_filter = Control.MOUSE_FILTER_IGNORE
	var resource_style := StyleBoxFlat.new()
	resource_style.bg_color = Color("#252c2c")
	resource_style.set_border_width_all(1)
	resource_style.border_color = Color("#626c68")
	resource_back.add_theme_stylebox_override("panel",resource_style)
	hud.add_child(resource_back)
	treasury.position = Vector2(260,2)
	treasury.size = Vector2(486,36)
	treasury.bbcode_enabled = true
	treasury.scroll_active = false
	treasury.mouse_filter = Control.MOUSE_FILTER_IGNORE
	treasury.add_theme_font_size_override("normal_font_size",14)
	treasury.add_theme_color_override("default_color",Color("#e5e8df"))
	hud.add_child(treasury)
	var population_back := Panel.new()
	population_back.name = "PopulationReadout"
	population_back.position = Vector2(584,2)
	population_back.size = Vector2(168,36)
	population_back.mouse_filter = Control.MOUSE_FILTER_IGNORE
	var population_style := StyleBoxFlat.new()
	population_style.bg_color = Color("#252c2cf5")
	population_style.set_border_width_all(1)
	population_style.border_color = Color("#626c68")
	population_back.add_theme_stylebox_override("panel",population_style)
	hud.add_child(population_back)
	population_label.hide()
	for i in 4:
		var key: String = ["gold","steel","fuel","people"][i]
		var counter := Button.new()
		counter.name = key.capitalize()+"Counter"
		counter.position = Vector2([192,326,450,584][i],2)
		counter.size = Vector2([134,124,134,168][i],36)
		counter.alignment = HORIZONTAL_ALIGNMENT_LEFT
		counter.focus_mode = Control.FOCUS_NONE
		counter.icon = ProductIcons.resource_icon(key)
		counter.add_theme_constant_override("icon_max_width",24)
		counter.add_theme_font_size_override("font_size",13)
		counter.add_theme_color_override("font_color",Color("#f2d16b") if i == 0 else Color("#e5e8df"))
		counter.flat = true
		counter.mouse_default_cursor_shape = Control.CURSOR_ARROW
		hud.add_child(counter)
		counters.append(counter)
		var rate := Label.new()
		rate.name = "PerMinute"
		rate.mouse_filter = Control.MOUSE_FILTER_IGNORE
		rate.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
		rate.offset_right = -5
		rate.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
		rate.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
		rate.add_theme_font_size_override("font_size",10)
		counter.add_child(rate)
		rate_labels.append(rate)
	population_label.clip_text = true
	population_label.add_theme_font_size_override("font_size",12)
	population_label.add_theme_color_override("font_color",Color("#e5e8df"))
	hud.add_child(population_label)
	fit_button.text = "Whole theatre"
	fit_button.position = Vector2(760,3)
	fit_button.size = Vector2(130,34)
	fit_button.pressed.connect(fit_theatre)
	hud.add_child(fit_button)
	raid_button.text = "Test raid"
	raid_button.position = Vector2(900,3)
	raid_button.size = Vector2(110,34)
	raid_button.pressed.connect(func():
		_notify("Raid inbound from the east" if forces.raid() else "A raid is already under way"))
	hud.add_child(raid_button)
	var armored_button := Button.new()
	armored_button.name = "ArmoredRaid"
	armored_button.text = "Armored raid"
	armored_button.position = Vector2(1020,44)
	armored_button.size = Vector2(110,34)
	armored_button.focus_mode = Control.FOCUS_NONE
	armored_button.pressed.connect(func():
		if commander == null:
			_notify("Armored raid inbound from the east" if forces.raid(true) else "A raid is already under way")
		else:
			_notify("Use Restart test for a fresh commander game"))
	hud.add_child(armored_button)
	commander_focus.position = Vector2(8,86)
	for item: String in ["Drones","Infantry","Armor"]: commander_focus.add_item(item)
	hud.add_child(commander_focus)
	commander_style.position = Vector2(118,86)
	for item: String in ["Balanced","Rush","Turtle"]: commander_style.add_item(item)
	hud.add_child(commander_style)
	commander_button.position = Vector2(236,86)
	commander_button.text = "Commander test"
	commander_button.pressed.connect(func():
		if spectator_mode: start_model_duel(duel_settings)
		else: start_commander_test())
	hud.add_child(commander_button)
	duel_button.position = Vector2(365,86)
	duel_button.text = "Model duel"
	duel_button.visible = not OS.has_feature("commercial")
	duel_button.pressed.connect(func(): start_model_duel())
	hud.add_child(duel_button)
	duel_pause.position = Vector2(480,86)
	duel_pause.text = "Pause"
	duel_pause.focus_mode = Control.FOCUS_NONE # Space toggles it once, through the input handlers.
	duel_pause.tooltip_text = "Pause or resume (Space). Orders can still be given while paused."
	duel_pause.pressed.connect(func(): set_paused(not duel_paused))
	hud.add_child(duel_pause)
	duel_rate.position = Vector2(580,86)
	for item: String in ["0.5x","1x","2x","4x"]: duel_rate.add_item(item)
	duel_rate.select(1)
	duel_rate.visible = false
	duel_rate.item_selected.connect(func(index): duel_speed = [0.5,1.0,2.0,4.0][index])
	hud.add_child(duel_rate)
	commander_label.position = Vector2(8,124)
	commander_label.add_theme_color_override("font_color",Color("#f2d16b"))
	hud.add_child(commander_label)
	commander_cards = CommanderCards.new({"blue":BLUE,"red":RED})
	commander_cards.visible = false
	hud.add_child(commander_cards)
	save_button.text = "Save (F5)"
	save_button.position = Vector2(8,48)
	save_button.size = Vector2(86,30)
	save_button.pressed.connect(save_game)
	hud.add_child(save_button)
	load_button.text = "Load (F9)"
	load_button.position = Vector2(100,48)
	load_button.size = Vector2(86,30)
	load_button.pressed.connect(load_game)
	hud.add_child(load_button)
	var new_map := MenuButton.new()
	new_map.name = "NewMap"
	new_map.text = "Game"
	new_map.flat = false
	new_map.tooltip_text = "Start a new single-player game: Fronts or Ridge Pass"
	new_map.position = Vector2(908,5)
	new_map.custom_minimum_size = Vector2(110,30)
	new_map.get_popup().add_item("Fronts",0)
	new_map.get_popup().add_item("Ridge Pass",1)
	new_map.get_popup().id_pressed.connect(func(id):
		if id in [0,1]: new_skirmish.call_deferred("fronts" if id == 0 else "ridge_pass"))
	hud.add_child(new_map)
	smoke_button.text = "Fire smoke"
	smoke_button.position = Vector2(308,48)
	smoke_button.size = Vector2(110,30)
	smoke_button.visible = false
	smoke_button.pressed.connect(begin_smoke)
	hud.add_child(smoke_button)
	unit_view_button.name = "UnitView"
	unit_view_button.text = "Unit view (U)"
	unit_view_button.toggle_mode = true
	unit_view_button.focus_mode = Control.FOCUS_NONE
	unit_view_button.position = Vector2(192,48)
	unit_view_button.size = Vector2(108,30)
	unit_view_button.pressed.connect(func(): toggle_unit_view())
	hud.add_child(unit_view_button)
	select_box.color = Color(SELECTED,0.15)
	select_box.mouse_filter = Control.MOUSE_FILTER_IGNORE
	select_box.visible = false
	var outline := ReferenceRect.new()
	outline.border_color = SELECTED
	outline.editor_only = false
	outline.mouse_filter = Control.MOUSE_FILTER_IGNORE
	outline.set_anchors_preset(Control.PRESET_FULL_RECT)
	select_box.add_child(outline)
	hud.add_child(select_box)
	fog_button.text = "Fog"
	fog_button.button_pressed = true
	fog_button.position = Vector2(1020,3)
	fog_button.size = Vector2(100,34)
	fog_button.toggled.connect(set_fog)
	hud.add_child(fog_button)
	HUDControls.install(self,armored_button)
	# Keep the detailed readout available on hover without reserving a footer.
	status.hide()
	hud.add_child(status)
	var help := controls_help
	help.tooltip_text = "Select all at this site (Ctrl+I filters a mixed group first):\nCtrl+I Infantry · Ctrl+C Armor · Ctrl+D Drones\nCtrl+R Artillery · Ctrl+H Aviation · Ctrl+B Dozers\nCtrl+Right-click: Bounding Advance · Right-click deposit/objective: Capture"
	help.text = "Click or drag to select · Right-click move/target/capture · Ctrl+Right-click bound · M T F C orders · Wheel zoom · WASD/middle-drag pan · Q/E or Ctrl+middle-drag rotate/tilt · U unit view · F6 balance"
	help.clip_text = true
	help.visible = false # The control hints are the status line's tooltip.
	status.mouse_filter = Control.MOUSE_FILTER_PASS
	hud.add_child(help)
	var Minimap = load("res://world/minimap.gd")
	var frame := Panel.new() # Steel surround, part of the bottom bar.
	frame.name = "MinimapFrame"
	frame.theme = SteelTheme.build()
	frame.mouse_filter = Control.MOUSE_FILTER_IGNORE
	frame.set_anchors_preset(Control.PRESET_BOTTOM_RIGHT)
	frame.offset_left = -Minimap.MARGIN-Minimap.SIZE-6.0
	frame.offset_top = -Minimap.MARGIN-Minimap.SIZE-6.0
	frame.offset_right = -Minimap.MARGIN+6.0
	frame.offset_bottom = -Minimap.MARGIN+6.0
	hud.add_child(frame)
	hud.add_child(Minimap.new().configure(self))
	_build_stock_panel(Minimap)

# Four small squares with an icon and a count: Steel, Semiconductor Chips, Advanced Munitions and drones in stock.
func _build_stock_panel(Minimap) -> void:
	var panel := Panel.new()
	panel.name = "StockPanel"
	panel.theme = SteelTheme.build()
	panel.mouse_filter = Control.MOUSE_FILTER_PASS
	panel.set_anchors_preset(Control.PRESET_BOTTOM_RIGHT)
	panel.offset_right = -(Minimap.MARGIN+Minimap.SIZE+6.0)
	panel.offset_left = panel.offset_right-(STOCK_PANEL_WIDTH-8.0)
	panel.offset_bottom = -Minimap.MARGIN+6.0
	panel.offset_top = -Minimap.MARGIN-Minimap.SIZE-6.0 # Same height as the minimap frame.
	hud.add_child(panel)
	var items := [["steel","Steel"],["chips","Semiconductor Chips"],["munitions","Advanced Munitions"],
		["drones","UAVs in stock (all six size/role stocks)"],
		["ammo_bullets","Bullets (basic small-arms & gun ammunition)"],
		["ammo_shells","Shells (mortar & artillery ammunition)"],
		["ammo_rockets","Rockets (anti-armor & vehicle rocket ammunition)"]]
	for i in items.size():
		var cell := Control.new()
		cell.position = Vector2(8,3+i*25)
		cell.size = Vector2(STOCK_PANEL_WIDTH-24.0,23)
		cell.tooltip_text = items[i][1]
		panel.add_child(cell)
		var row := Panel.new()
		row.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
		row.mouse_filter = Control.MOUSE_FILTER_IGNORE
		var row_style := StyleBoxFlat.new()
		row_style.bg_color = Color("#252c2c")
		row_style.border_width_bottom = 1
		row_style.border_color = Color("#626c68")
		row.add_theme_stylebox_override("panel",row_style)
		cell.add_child(row)
		var icon := TextureRect.new()
		icon.texture = ProductIcons.resource_icon(items[i][0])
		icon.expand_mode = TextureRect.EXPAND_IGNORE_SIZE # Before the size, or the 40 px texture keeps its own size.
		icon.stretch_mode = TextureRect.STRETCH_SCALE
		icon.position = Vector2(2,2)
		icon.size = Vector2(19,19)
		icon.mouse_filter = Control.MOUSE_FILTER_IGNORE
		cell.add_child(icon)
		var count := Label.new()
		count.position = Vector2(24,2)
		count.size = Vector2(cell.size.x-26,19)
		count.add_theme_font_size_override("font_size",13)
		count.add_theme_color_override("font_color",Color("#e5e8df"))
		count.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
		count.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
		count.text = "0"
		count.mouse_filter = Control.MOUSE_FILTER_IGNORE
		cell.add_child(count)
		count.size = Vector2(cell.size.x-26,19) # Refit after the inherited font resolves.
		stock_labels[items[i][0]] = count
	# Above the minimap: one button that cycles the selection through the player's Bulldozers.
	dozer_button.name = "BulldozerCycle"
	dozer_button.theme = SteelTheme.build()
	dozer_button.icon = ProductIcons.icon("bulldozer")
	dozer_button.add_theme_constant_override("icon_max_width",30)
	dozer_button.add_theme_font_size_override("font_size",13)
	dozer_button.focus_mode = Control.FOCUS_NONE
	dozer_button.set_anchors_preset(Control.PRESET_BOTTOM_RIGHT)
	dozer_button.offset_left = -Minimap.MARGIN-Minimap.SIZE-6.0
	dozer_button.offset_right = -Minimap.MARGIN+6.0
	dozer_button.offset_bottom = -Minimap.MARGIN-Minimap.SIZE-6.0
	dozer_button.offset_top = dozer_button.offset_bottom-40.0
	dozer_button.tooltip_text = "Select the next Bulldozer and centre the camera on it"
	dozer_button.pressed.connect(cycle_bulldozer)
	hud.add_child(dozer_button)
	# Hover card: a unit's strength, experience, suppression and cover under the mouse.
	hover_panel.name = "HoverCard"
	hover_panel.mouse_filter = Control.MOUSE_FILTER_IGNORE
	var card_style := StyleBoxFlat.new()
	card_style.bg_color = Color("#20292be8")
	card_style.border_color = Color("#8d9791")
	card_style.set_border_width_all(1)
	card_style.set_content_margin_all(4)
	hover_panel.add_theme_stylebox_override("panel",card_style)
	hover_label.mouse_filter = Control.MOUSE_FILTER_IGNORE
	hover_label.add_theme_color_override("font_color",Color.WHITE)
	hover_label.add_theme_font_size_override("font_size",11)
	hover_panel.add_child(hover_label)
	hover_panel.visible = false
	hud.add_child(hover_panel)

func player_bulldozers() -> Array[String]:
	var ids: Array[String] = []
	for unit: Dictionary in site_units().values():
		if unit.get("builder",false):
			ids.append(unit.id)
	ids.sort()
	return ids

# Selects the Bulldozer after the current one (wrapping) and centres the camera on it.
func cycle_bulldozer() -> String:
	if spectator_mode: return ""
	var ids := player_bulldozers()
	if ids.is_empty():
		_notify("No Bulldozers")
		return ""
	var next: String = ids[(ids.find(selected_id)+1)%ids.size()]
	select_unit(next)
	production_view.selected = ""
	focus = World.to_metres(player_units()[next].position)
	_update_camera()
	_sync_units(0.0)
	return next

# The hover card's text for one unit (friendly or observed enemy).
func hover_text(unit: Dictionary) -> String:
	var Combat = Forces.Combat
	var name: String = ProductionView.Data.PRODUCTS.get(unit.get("variant",""),{}).get("name",unit.kind.replace("_"," ").capitalize())
	var lines: Array[String] = ["%s: %d/%d · %s" % [name,alive_members(unit),unit.get("members",MEMBERS.get(unit.kind,1)),unit_status(unit)]]
	var facts: Array[String] = []
	if Combat.has_level(unit):
		facts.append("XP: LVL %d" % Combat.unit_level(unit))
	if Combat.suppressible(unit):
		var supp_label := "PINNED" if Combat.is_pinned(unit) else "Suppression"
		facts.append("%s: %d%%" % [supp_label,roundi(float(unit.get("suppression",0.0)))])
	if unit.kind != "large_drone":
		var cover: String = forces.cover_of(unit)
		facts.append("Cover: %s" % ("Open" if cover in ["","Open"] else ("Behind Vehicle" if cover == "Vehicle" else cover)))
	if forces.is_prone(unit):
		facts.append("Posture: Prone")
	elif float(unit.get("prone_down_s",0.0)) > 0.0:
		facts.append("Going prone: %.1f s" % float(unit.prone_down_s))
	elif float(unit.get("prone_up_s",0.0)) > 0.0:
		facts.append("Standing up: %.1f s" % float(unit.prone_up_s))
	if Combat.has_level(unit): facts.append("C%d combat level" % Combat.unit_level(unit))
	var trained: int = BattlefieldFeedback.training_level(unit)
	if trained > 0: facts.append("T%d training level (+%d%%)" % [trained,roundi(float(unit.get("training",0.0))*100.0)])
	if forces.has_method("ammo_summary"):
		var ammo_text: String = forces.ammo_summary(unit)
		if ammo_text != "":
			facts.append(ammo_text)
	if not facts.is_empty(): lines.append(" · ".join(facts))
	if Combat.tunnel_vision(unit):
		lines.append("Personal vision: %d° toward strongest fire; active shooters visible" % roundi(Combat.vision_degrees(unit)))
	if forces.elevation_weapon(unit):
		lines.append("Elevation: %.1f m · downhill up to +%d%% accuracy / +%d%% range" % [Map.height_at(World.to_metres(unit.position)),roundi(Combat.ELEVATION_ACCURACY*100),roundi(Combat.ELEVATION_RANGE*100)])
		lines.append("Uphill ground fire: up to -%d%% hit chance" % roundi(Combat.ELEVATION_PROTECTION*100))
	if unit.get("aircraft",false):
		lines.append(aircraft_status(unit))
	if Forces.AntiAir.drone_defense_enabled(unit,forces):
		var cooldown: float = unit.get("drone_defense_cooldown",0.0)
		lines.append("Active Drone Defense: "+("ready" if cooldown <= 0.0 else "%.1f s" % cooldown))
	if unit.get("variant","") == "mobile_radar": lines.append("Radar range: %d m" % roundi(forces.radar_range(unit)*World.METRES_PER_UNIT))
	return "\n".join(lines)

# What a unit is doing, for the hover flag. An enemy shows only what can be seen: moving or not.
func unit_status(unit: Dictionary) -> String:
	if float(unit.get("trench_climb_remaining",0.0)) > 0.0: return "Climbing trench edge: %.1f s (exposed)" % float(unit.trench_climb_remaining)
	if Forces.descending(unit): return "Under canopy: %.0f s (exposed, on radar)" % ceilf(float(unit.descent_remaining))
	if float(unit.get("prone_down_s",0.0)) > 0.0: return "Going prone: %.1f s" % float(unit.prone_down_s)
	if float(unit.get("prone_up_s",0.0)) > 0.0: return "Standing up: %.1f s" % float(unit.prone_up_s)
	if unit.has("bound_drill"): return "Bounding" if unit.get("destination") != null else "Overwatch"
	if unit.get("destination") != null: return "Seeking cover" if unit.get("seeking_cover",false) else "Moving"
	if not player_units().has(unit.get("id","")): return "Prone" if forces.is_prone(unit) else "Stopped"
	if unit.get("focus") not in [null,""]: return "Attacking (prone)" if forces.is_prone(unit) else "Attacking"
	if unit.get("suppress_at") != null: return "Suppressing"
	if unit.has("work_cell"): return "Building"
	if unit.get("dug_in",false): return "Dug in"
	if forces.is_prone(unit): return "Prone"
	return "Stopped"

# "Landed · ready" / "Airborne · 6/8 Hellfire" for an aircraft's status line and hover card.
func aircraft_status(unit: Dictionary) -> String:
	var parts: Array[String] = ["Landed" if unit.get("landed",false) else ("Returning to base" if unit.has("returning") else "Airborne")]
	for weapon: String in unit.get("ammo_max",{}):
		parts.append("%d/%d %s" % [unit.ammo.get(weapon,0),unit.ammo_max[weapon],weapon.capitalize()])
	if fuel_stalled(unit):
		parts.append("OUT OF FUEL")
	return " · ".join(parts)

func fuel_stalled(unit: Dictionary) -> bool:
	return unit.get("aircraft",false) and not unit.get("landed",false) and int(economy.stockpiles.get("fuel",0)) <= 0

func _update_hover() -> void:
	var mouse: Vector2 = hover_probe if hover_probe != null else get_viewport().get_mouse_position()
	var id := ""
	var unit: Dictionary = {}
	if get_viewport().gui_get_hovered_control() == null and box_from == null:
		id = pick_unit(mouse)
		if id != "":
			unit = player_units().get(id,{})
		else:
			id = pick_enemy(mouse)
			unit = forces._enemies.get(id,{})
	hover_id = id if not unit.is_empty() else ""
	_sync_hover_labels(mouse,hover_id == "" and box_from == null and get_viewport().gui_get_hovered_control() == null)
	hover_panel.visible = hover_id != ""
	if hover_id == "":
		return
	hover_label.text = hover_text(unit)
	if unit.get("miner",false) and player_units().has(hover_id):
		var crowd: Dictionary = mining.crowd_info(unit,player_units())
		if crowd.factor < 1.0:
			hover_label.text += "\nEarning less: %d Miners at this deposit · loads at %d%% (-%d%%)" % [crowd.count,roundi(crowd.factor*100.0),roundi((1.0-crowd.factor)*100.0)]
	hover_panel.reset_size()
	var screen := get_viewport().get_visible_rect().size
	var at := mouse+Vector2(18,18)
	at.x = minf(at.x,screen.x-hover_panel.size.x-4.0)
	at.y = minf(at.y,screen.y-hover_panel.size.y-4.0)
	hover_panel.position = at

# Names over buildings, deposits and reservoirs show only for the one under the mouse.
const SITE_HOVER_PIXELS := 28.0
func _near_screen(point: Vector2, mouse: Vector2) -> bool:
	var at := ground(point)
	return not camera.is_position_behind(at) and camera.unproject_position(at).distance_to(mouse) <= SITE_HOVER_PIXELS

var _site_hover_key := []
func _sync_hover_labels(mouse: Vector2, enabled: bool) -> void:
	var building: String = production_view.pick(mouse) if enabled else ""
	for id: String in production_view.nodes:
		var label: Label3D = production_view.nodes[id].label
		if label.visible != (id == building): label.visible = id == building
	# Deposits and reservoirs stay put: re-project them only when the mouse, camera or hovered building changes.
	var key := [mouse,camera.global_transform,enabled,building,mining.deposits.size(),production_view.production.oil.reservoirs.size(),oil_view.markers.size()]
	if key == _site_hover_key: return
	_site_hover_key = key
	for deposit: Dictionary in mining.deposits:
		var label: Label3D = deposit_labels.get(deposit.id)
		if label != null: label.visible = enabled and building == "" and _near_screen(deposit.position,mouse)
	for reservoir: Dictionary in production_view.production.oil.reservoirs:
		if oil_view.markers.has(reservoir.id):
			oil_view.markers[reservoir.id].get_node("Amount").visible = enabled and building == "" and _near_screen(reservoir.position,mouse)

# ---------------------------------------------------------------- camera

func pitch() -> float:
	# Lower, more oblique view near the ground; nearly top-down at theatre scale.
	var base := lerpf(52.0,82.0,smoothstep(1000.0,6000.0,altitude)) # Oblique to ~1 km so hills keep their sides.
	# The tilt fades out toward the theatre overview, where a low angle would only show a sliver.
	return deg_to_rad(maxf(MIN_PITCH_DEGREES,base-tilt*(1.0-smoothstep(1500.0,5000.0,altitude))))

func tilt_camera(degrees: float) -> void:
	tilt = clampf(tilt+degrees,0.0,MAX_TILT)
	_update_camera()

func rotate_camera(radians: float) -> void:
	camera_yaw = wrapf(camera_yaw+radians,-PI,PI)
	_update_camera()

func reset_camera_angles() -> void:
	exit_unit_view(false)
	camera_yaw = 0.0
	tilt = 0.0
	_update_camera()

func _unit_for_camera(id: String) -> Dictionary:
	if id == "": return {}
	if spectator_mode:
		if forces._units.has(id): return forces._units[id]
		if forces._enemies.has(id): return forces._enemies[id]
		return {}
	return player_units().get(id,{})

func enter_unit_view(id := "") -> bool:
	var target_id := id
	if target_id == "":
		target_id = selected_id
		if target_id == "" and not selected_units().is_empty():
			target_id = selected_units()[0]
	var unit := _unit_for_camera(target_id)
	if unit.is_empty() or float(unit.get("hp",0.0)) <= 0.0:
		unit_view_button.set_pressed_no_signal(false)
		_notify("Select a friendly unit first for Unit View")
		return false
	unit_view_id = target_id
	focus = World.to_metres(unit.position)
	var facing: Vector2 = unit.get("watch_direction",Vector2.LEFT)
	if facing.length_squared() < 0.0001: facing = Vector2.LEFT
	camera_yaw = atan2(-facing.x,-facing.y)
	var airborne := bool(unit.get("aircraft",false)) and not bool(unit.get("landed",false))
	altitude = 18.0 if airborne else 6.5
	tilt = 40.0 if airborne else 46.0
	unit_view_button.set_pressed_no_signal(true)
	_update_camera()
	_notify("Unit View: %s · Q/E or Ctrl+middle-drag orbit · Wheel zoom · U / Home / WASD exit" % target_id)
	return true

func exit_unit_view(announce := true) -> void:
	if unit_view_id == "":
		unit_view_button.set_pressed_no_signal(false)
		return
	unit_view_id = ""
	unit_view_button.set_pressed_no_signal(false)
	if altitude < 35.0:
		altitude = 45.0
		if tilt > 28.0: tilt = 22.0
		_update_camera()
	if announce:
		_notify("Exited Unit View")

func toggle_unit_view() -> bool:
	if unit_view_id != "":
		exit_unit_view(true)
		return false
	return enter_unit_view()

func _sync_unit_view() -> void:
	if unit_view_id == "": return
	var unit := _unit_for_camera(unit_view_id)
	if unit.is_empty() or float(unit.get("hp",0.0)) <= 0.0:
		exit_unit_view(false)
		return
	var target_m := World.to_metres(unit.position)
	if unit_nodes.has(unit_view_id):
		var gpos: Vector3 = unit_nodes[unit_view_id].group.position
		target_m = Vector2(gpos.x,gpos.z)
	elif enemy_nodes.has(unit_view_id):
		var epos: Vector3 = enemy_nodes[unit_view_id].group.position
		target_m = Vector2(epos.x,epos.z)
	if focus.distance_squared_to(target_m) > 0.0004:
		focus = target_m
		_update_camera()

func _effective_lod_altitude(world_pos: Vector3) -> float:
	if altitude < 35.0 or rad_to_deg(pitch()) < 35.0:
		return maxf(altitude,camera.position.distance_to(world_pos)*0.65)
	return altitude

func _update_camera() -> void:
	altitude = clampf(altitude,MIN_ALTITUDE,MAX_ALTITUDE)
	var extent := World.to_metres(World.BOUNDS.size)
	var start := World.to_metres(World.BOUNDS.position)
	focus = focus.clamp(start,start+extent)
	var p := pitch()
	var back := altitude/tan(p)
	var offset := Vector2(sin(camera_yaw),cos(camera_yaw))*back
	var base := height_at(focus)
	var cam_xz := focus+offset
	var cam_y := maxf(base+altitude,height_at(cam_xz)+2.5)
	var horizon_t := clampf(maxf(smoothstep(8.0,32.0,rad_to_deg(p)),smoothstep(60.0,900.0,altitude)),0.0,1.0)
	camera.far = lerpf(4500.0,40000.0,horizon_t)
	camera.near = clampf(altitude*0.02,0.4,20.0) # Depth precision at height: roads and ground decals z-fought.
	camera.position = Vector3(cam_xz.x,cam_y,cam_xz.y)
	var look_lift := lerpf(2.4,0.0,smoothstep(7.0,35.0,altitude))
	camera.look_at(Vector3(focus.x,base+look_lift,focus.y),Vector3.UP)
	_apply_detail()
	_update_atmosphere()
	if battlefield_feedback != null: battlefield_feedback.queue_redraw()
	if is_node_ready():
		_refresh()
		if range_rings != null: range_rings.sync(ranges_held)

func set_fog(enabled: bool) -> void:
	fog_enabled = enabled
	fog.set_enabled(enabled)
	fog_button.set_pressed_no_signal(enabled)

func fit_theatre() -> void:
	exit_unit_view(false)
	focus = World.to_metres(World.BOUNDS.get_center())
	altitude = MAX_ALTITUDE
	_update_camera()

# Terrain point (metres x/z) under a screen position, or null if the ray misses.
func screen_to_ground(screen: Vector2) -> Variant:
	var origin := camera.project_ray_origin(screen)
	var direction := camera.project_ray_normal(screen)
	if direction.y > -0.0001:
		return null
	var t := 0.0
	var previous := 0.0
	var limit := 40000.0
	while t < limit:
		var p := origin+direction*t
		var clearance := p.y-_surface_at(Vector2(p.x,p.z))
		if clearance <= 0.0:
			# Bisect between the last clear sample and this one.
			var low := previous
			var high := t
			for i in 24:
				var mid := (low+high)*0.5
				var q := origin+direction*mid
				if q.y-_surface_at(Vector2(q.x,q.z)) > 0.0:
					low = mid
				else:
					high = mid
			var a := origin+direction*low
			var b := origin+direction*high
			var hit := a if absf(a.y-_surface_at(Vector2(a.x,a.z))) < absf(b.y-_surface_at(Vector2(b.x,b.z))) else b
			return Vector2(hit.x,hit.z)
		previous = t
		t += clampf(clearance*0.3,1.5,250.0)
	return null

# What a click lands on: a bridge deck where there is one, else the ground.
func _surface_at(point_m: Vector2) -> float:
	var deck: Variant = production_view.deck_height(point_m)
	return height_at(point_m) if deck == null else maxf(deck,height_at(point_m))

func screen_to_theatre(screen: Vector2) -> Variant:
	var ground: Variant = screen_to_ground(screen)
	return null if ground == null else World.from_metres(ground)

func zoom_at(screen: Vector2, factor: float) -> void:
	if unit_view_id != "":
		altitude *= factor
		if altitude > 250.0:
			exit_unit_view(false)
		_update_camera()
		return
	var before: Variant = screen_to_ground(screen)
	altitude *= factor
	_update_camera()
	# Camera height follows the terrain under the focus (hills make that matter), so converge in a few passes.
	for pass_index in 12:
		var after: Variant = screen_to_ground(screen)
		if before == null or after == null or (after as Vector2).distance_to(before) < 0.05:
			break
		focus += before-after
		_update_camera()

func _apply_detail() -> void:
	if map_view != null and map_view.has_method("set_camera_altitude"): map_view.set_camera_altitude(altitude)
	symbol_alpha = smoothstep(SYMBOL_FADE.x,SYMBOL_FADE.y,altitude)
	for label in map_symbols:
		var map_visible := not spectator_mode or not "DISTRICT" in label.text
		if label.visible != map_visible: label.visible = map_visible
		_set_label_alpha(label,lerpf(0.35,1.0,symbol_alpha))
	var show_models := altitude < MODEL_CUTOFF
	# Fronts spectator: plain models below GLYPH_MIN, a role glyph over each model up to the cutoff, and a compact
	# side-coloured marker above it.
	var compact: bool = spectator_mode and map_template in ["fronts","ridge_pass"]
	var glyphs: bool = compact and show_models and altitude >= GLYPH_MIN
	var hide_unit_labels: bool = show_models and (not spectator_mode or (compact and not glyphs))
	var mine := player_units()
	var picked := _selected_set()
	for id: String in unit_nodes:
		var view: Dictionary = unit_nodes[id]
		var chosen: bool = id != "" and (id == selected_id or picked.has(id))
		var unit: Dictionary = mine.get(id,{})
		var unit_show := show_models and _effective_lod_altitude(view.group.position) < MODEL_CUTOFF
		if unit_show and view.get("detail_dirty",false) and not unit.is_empty() and not _off_screen(view.group.position):
			_pose(view,unit,0.0)
		if view.group.visible != unit_show: view.group.visible = unit_show
		if view.symbol.visible != (not hide_unit_labels or not unit_show): view.symbol.visible = not hide_unit_labels or not unit_show
		if not unit.is_empty():
			var tag := _player_symbol_text(unit,chosen,unit_show)
			if view.symbol.text != tag: view.symbol.text = tag
		var size := 44 if glyphs else (30 if unit_show or chosen else 22)
		if view.symbol.font_size != size: view.symbol.font_size = size
		var u_alpha := smoothstep(SYMBOL_FADE.x,SYMBOL_FADE.y,_effective_lod_altitude(view.group.position))
		_set_label_alpha(view.symbol,0.9 if compact else (lerpf(0.0,1.0,u_alpha) if not chosen else maxf(0.8,u_alpha)))
	for id: String in enemy_nodes:
		var view: Dictionary = enemy_nodes[id]
		var seen: bool = spectator_mode or forces._visible.has(id)
		var unit_show := show_models and _effective_lod_altitude(view.group.position) < MODEL_CUTOFF
		if unit_show and seen and view.get("detail_dirty",false) and not _off_screen(view.group.position):
			var unit: Dictionary = forces._enemies.get(id,{})
			if not unit.is_empty(): _pose(view,unit,0.0)
		if view.group.visible != (unit_show and seen): view.group.visible = unit_show and seen
		if view.symbol.visible != (seen and (not hide_unit_labels or not unit_show)): view.symbol.visible = seen and (not hide_unit_labels or not unit_show)
		var tag := (_role_glyph(forces._enemies.get(id,{})) if glyphs else "▮") if compact else ("✕ "+id if spectator_mode else "✕")
		if forces._enemies.get(id,{}).get("cargo_truck",false): tag = ""
		if view.symbol.text != tag: view.symbol.text = tag
		var size := 44 if glyphs else (30 if unit_show else 22)
		if view.symbol.font_size != size: view.symbol.font_size = size
		var e_alpha := smoothstep(SYMBOL_FADE.x,SYMBOL_FADE.y,_effective_lod_altitude(view.group.position))
		_set_label_alpha(view.symbol,0.9 if compact else lerpf(0.25,1.0,e_alpha))
	for id: String in neutral_nodes:
		var view: Dictionary = neutral_nodes[id]
		var seen: bool = spectator_mode or forces._visible.has(id)
		if show_models and seen and view.get("detail_dirty",false) and not _off_screen(view.group.position):
			var unit: Dictionary = forces._neutrals.get(id,{})
			if not unit.is_empty(): _pose(view,unit,0.0)
		if view.group.visible != (show_models and seen): view.group.visible = show_models and seen
		if view.symbol.visible != (seen and not hide_unit_labels): view.symbol.visible = seen and not hide_unit_labels
		var tag := "◇ "+id if spectator_mode else "◇"
		if view.symbol.text != tag: view.symbol.text = tag
		var size := 30 if show_models else 22
		if view.symbol.font_size != size: view.symbol.font_size = size
		_set_label_alpha(view.symbol,lerpf(0.25,1.0,symbol_alpha))
	for id: String in stale_symbols:
		var label: Label3D = stale_symbols[id]
		label.visible = true
		var tag := "? "+id if spectator_mode else "?"
		if label.text != tag: label.text = tag
		var size := 26 if show_models else 20
		if label.font_size != size: label.font_size = size

func _update_commander_cards() -> void:
	commander_cards.visible = spectator_mode and commander != null
	# The match status lines move between the two squares.
	var inset := CommanderCards.SIDE+20.0
	commander_label.position = Vector2(inset,124) if commander_cards.visible else Vector2(8,124)
	commander_label.size.x = 1184.0-inset*2.0 if commander_cards.visible else 1168.0
	if not commander_cards.visible: return
	for side: String in ["blue","red"]:
		var red := side == "red"
		var provider = commander.provider if red else commander.blue_provider
		var external: bool = provider is LiveCommander.External
		if external and commander.blue_provider is LiveCommander.External:
			var state: Dictionary = commander.live_classifier.sides[side]
			commander_cards.show_classifier(side,state,commander.live_classifier.startup_error)
			continue
		commander_cards.show_side(side,_commander_banner_text(side),(commander.decision if red else commander.blue_decision) if external else -1,
			(commander.annotation if red else commander.blue_annotation) if external else "",external and provider.last_error != "")

func _commander_banner_text(side: String) -> String:
	if commander == null: return side.to_upper()
	var prov = commander.provider if side == "red" else commander.blue_provider
	if prov is LiveCommander.External:
		var model: String = str(commander.live_classifier.sides[side].identity) if commander.blue_provider is LiveCommander.External else str(prov.helper.get("model",""))
		if "/" in model: model = model.get_slice("/",1)
		return "%s · %s" % [side.to_upper(), model.to_upper() if model != "" else "Waiting for identification"]
	var name: String = str(commander.fronts_name if side == "red" else commander.blue_name)
	return "%s · %s" % [side.to_upper(), name.replace("_"," ").to_upper() if name != "" else "SCRIPTED"]

static func _symbol_id(id: String) -> String:
	var s := id.trim_prefix("E_")
	for prefix: String in ["blue_north_","blue_south_","blue_hub_","red_north_","red_south_","red_hub_"]:
		if s.begins_with(prefix): return s.trim_prefix(prefix)
	return s

func _player_symbol_text(unit: Dictionary, chosen: bool, show_models: bool) -> String:
	if unit.get("cargo_truck",false): return ""
	if not spectator_mode and not show_models: return _role_glyph(unit)
	if spectator_mode and map_template == "fronts": return _role_glyph(unit) if show_models and altitude >= GLYPH_MIN else "▮"
	var led: bool = unit.has("commander") # A Commander rides inside: gold-shifted symbol and a CDR tag.
	var label_id: String = unit.id if (show_models or chosen) else _symbol_id(unit.id)
	var cdr := ""
	if led:
		cdr = " ◆CDR %d%s" % [int(unit.commander.kills)," ▸"+Formations.TAGS[unit.commander.script] if Formations.TAGS.has(unit.commander.get("script","")) else ""] if (show_models or chosen) else " ◆CDR"
	var ammo_tag := ""
	if forces.has_method("out_of_ammo") and forces.out_of_ammo(unit):
		ammo_tag = " · NO AMMO"
	elif forces.has_method("low_ammo") and forces.low_ammo(unit):
		ammo_tag = " · LOW AMMO"
	return "▮ %s%s%s" % [label_id,cdr,ammo_tag]

# A unit's role as one glyph, from the selection categories (first match). Cached: a unit never changes role.
const ROLE_GLYPHS := [["aviation","✈"],["artillery","●"],["drones","◆"],["infantry","✕"],["armor","⬭"],["dozers","▬"]]
var role_glyphs := {}
func _role_glyph(unit: Dictionary) -> String:
	if unit.is_empty(): return "▮"
	if not role_glyphs.has(unit.id):
		role_glyphs[unit.id] = "■"
		for pair: Array in ROLE_GLYPHS:
			if unit_in_category(unit,pair[0]):
				role_glyphs[unit.id] = pair[1]
				break
	return role_glyphs[unit.id]

# Label3D rebuilds its mesh on any property write, so alpha changes are written only when they differ.
func _set_label_alpha(label: Label3D, alpha: float) -> void:
	if absf(label.modulate.a-alpha) > 0.002:
		label.modulate.a = alpha
		label.outline_modulate.a = alpha

# ---------------------------------------------------------------- units

func _make_member(kind: String, index: int, hostile := false, variant := "") -> Node3D:
	var member := Node3D.new()
	match kind:
		"delivery_truck":
			member.add_child(TechnicalVisual.new("delivery_truck",hostile))
		"rifle", "mortar":
			var visual := RifleVisual.new()
			visual.scale = Vector3.ONE*INFANTRY_SCALE
			visual.variant = variant
			visual.operator_role = variant == "drone_infantry"
			visual.uniform = HOSTILE_COAT if hostile else VARIANT_COATS.get(variant,Color("#8b8262"))
			visual.phase_offset = index*0.073+view_rng.randf()*0.7
			visual.cadence = view_rng.randf_range(0.93,1.07)
			member.add_child(visual)
		"technical", "armored_car":
			if VehicleModels.VARIANTS.has(variant) or (hostile and kind == "armored_car"):
				member.add_child(VehicleModels.build(variant,hostile))
			else:
				member.add_child(TechnicalVisual.new(variant if variant != "" else "technical",hostile))
		"105mm", "M777":
			member.add_child(VehicleModels.build("heavy_howitzer" if kind == "M777" else "howitzer"))
		"large_drone":
			if AircraftModels.VARIANTS.has(variant):
				member.add_child(AircraftModels.build(variant,hostile))
				member.scale = Vector3.ONE*UNIT_VISUAL_SCALE
				return member
			var drone := DroneVisual.new()
			drone.role = "scout"
			member.add_child(drone)
		_:
			var box := MeshInstance3D.new()
			var mesh := BoxMesh.new()
			mesh.size = Vector3(3,1.6,4)
			box.mesh = mesh
			box.material_override = _flat(Color("#6b6f5a"))
			box.position.y = 0.8
			member.add_child(box)
	member.scale = Vector3.ONE*UNIT_VISUAL_SCALE
	return member

# Depends only on kind and member count, so each pair is worked out once (hover picking asks every refresh).
var _visual_radius_cache := {}

func _unit_visual_radius(unit: Dictionary) -> float:
	if unit.get("structure",false):
		return 9.0
	var count: int = unit.get("members",MEMBERS.get(unit.kind,1))
	var key := "%s|%d" % [unit.kind,count]
	var cached: Variant = _visual_radius_cache.get(key)
	if cached != null:
		return cached
	var radius := 7.0
	var kind: String = "heavy" if unit.kind == "armored_car" else unit.kind
	for i in count:
		var offset := Vector2.ZERO if count == 1 else _offset(kind,i)
		radius = maxf(radius,offset.length()+6.0)
	_visual_radius_cache[key] = radius*UNIT_VISUAL_SCALE
	return radius*UNIT_VISUAL_SCALE

func _offset(kind: String, index: int) -> Vector2:
	match kind:
		"mortar":
			return Vector2(2.2,0).rotated(index*TAU/3.0)*INFANTRY_SCALE
		"105mm", "M777":
			return Vector2((index%2-0.5)*9.0,(floori(index/2.0)-0.5)*9.0)
		"rifle":
			return Vector2((index%4-1.5)*1.7,(floori(index/4.0)-1)*1.9)*INFANTRY_SCALE
		"technical", "armored_car":
			return Vector2((index%2-0.5)*6.8,(floori(index/2.0)-0.5)*7.4)
		"heavy":
			return Vector2((index%2-0.5)*8.2,(floori(index/2.0)-0.5)*10.0)
	return Vector2.ZERO

func _create_view(unit: Dictionary, hostile := false, neutral := false) -> Dictionary:
	var group := Node3D.new()
	group.name = unit.id
	add_child(group)
	var members: Array[Node3D] = []
	for i in (0 if unit.get("structure",false) else unit.get("members",MEMBERS.get(unit.kind,1))):
		var member := _make_member(unit.kind,i,hostile or (not neutral and player_side() == "red"),unit.get("variant",""))
		if member.get_child_count() > 0 and member.get_child(0) is DroneVisual:
			var drone = member.get_child(0)
			drone.size_class = unit.get("drone_size","small")
			drone.role = unit.get("drone_role","isr")
			drone.addons = _drone_addons(unit)
		group.add_child(member)
		members.append(member)
		# Restored/spawned models start at the current shot count; old volleys are not new fire.
		_resume_member(member.get_child(0),World.to_metres(unit.position),int(unit.get("volleys",0)),null)
	var ring := MeshInstance3D.new()
	var torus := TorusMesh.new()
	torus.inner_radius = _unit_visual_radius(unit)
	torus.outer_radius = torus.inner_radius+0.45
	torus.rings = 32
	torus.ring_segments = 6
	ring.mesh = torus
	ring.material_override = _flat(SELECTED)
	group.add_child(ring)
	var symbol := _label(("◇ " if neutral else ("✕ " if hostile else "▮ "))+unit.id,Vector3.ZERO,30,
		Color("#d8aa55") if neutral else (RED if hostile else BLUE))
	if unit.get("cargo_truck",false):
		symbol.text = ""
		var icon := Sprite3D.new()
		icon.name = "CargoTruckIcon"
		icon.texture = ProductIcons.cutout(ProductIcons.icon("cargo_truck"))
		icon.billboard = BaseMaterial3D.BILLBOARD_ENABLED
		icon.fixed_size = true
		icon.no_depth_test = true
		icon.render_priority = symbol.render_priority
		icon.pixel_size = 0.00056
		icon.modulate = (RED if hostile else BLUE).lightened(0.45)
		symbol.add_child(icon)
	# Suppression marker: an orange tag over a suppressed infantry formation (hidden when not suppressed).
	var marker := _label("",Vector3(0,SUPPRESSION_MARKER_HEIGHT,0),34,SUPPRESSION_COLOR)
	marker.name = "SuppressionMarker"
	remove_child(marker)
	group.add_child(marker)
	marker.visible = false
	var ammo_badge: Label3D = null
	var high_tag: Label3D = null
	var tactical_tag: Label3D = null
	if not hostile and not neutral and not unit.get("structure",false):
		ammo_badge = _label("",Vector3(0,SUPPRESSION_MARKER_HEIGHT+2.5,0),32,Color("#f2d16b"))
		ammo_badge.name = "AmmoBadge"
		remove_child(ammo_badge)
		group.add_child(ammo_badge)
		ammo_badge.visible = false
		tactical_tag = _label("",Vector3(0,SUPPRESSION_MARKER_HEIGHT+3.8,0),28,Color("#9be0b0"))
		tactical_tag.name = "TacticalTag"
		remove_child(tactical_tag)
		group.add_child(tactical_tag)
		tactical_tag.visible = false
		high_tag = _label("▲ HIGH GROUND",Vector3(0,SUPPRESSION_MARKER_HEIGHT+5.2,0),30,Color("#ffb35c"))
		high_tag.name = "HighGroundTag"
		remove_child(high_tag)
		group.add_child(high_tag)
		high_tag.visible = false
	var view := {"group":group,"members":members,"symbol":symbol,"ring":ring,"suppression":marker,"ammo_badge":ammo_badge,"high_ground":high_tag,"tactical_tag":tactical_tag}
	if unit.has("artillery") and str(unit.get("variant","")).begins_with("mortar_"):
		var mortar: Node3D = load("res://assets/models/infantry/%smm.glb" % unit.variant).instantiate()
		mortar.name = "Mortar"
		mortar.scale = Vector3.ONE*UNIT_VISUAL_SCALE*INFANTRY_SCALE
		group.add_child(mortar)
		view["mortar"] = mortar
	if not unit.get("structure",false):
		var underlay := UnitUnderlay.create(hostile,neutral)
		group.add_child(underlay)
		view["underlay"] = underlay
	if unit.get("structure",false):
		var spec: Dictionary = ProductionView.Data.BUILDINGS[unit.kind]
		var body := MeshInstance3D.new()
		var box := BoxMesh.new()
		box.size = spec.size
		body.mesh = box
		body.position.y = spec.size.y*0.5
		body.material_override = _flat(spec.color.darkened(0.15))
		group.add_child(body)
		if preload("res://world/factory_visual.gd").supports(unit.kind):
			preload("res://world/factory_visual.gd").create(group,spec.size,0.0,unit.kind)
			body.visible = false
		else:
			preload("res://world/building_details.gd").decorate(body,unit.kind,spec.size,spec.size.y)
		view["structure"] = true
	if unit.kind == "rifle":
		var trench := preload("res://world/defensive_models.gd").make("trench",24.0)
		trench.name = "Trench"
		trench.visible = false
		group.add_child(trench)
		view["trench"] = trench
	if hostile or neutral:
		ring.visible = false
	if neutral:
		neutral_nodes[unit.id] = view
	elif hostile:
		enemy_nodes[unit.id] = view
	else:
		unit_nodes[unit.id] = view
	return view

# A gold star above the Commander, on foot or riding in a unit, at a fixed screen size (user, 2026-11-26).
const COMMANDER_BADGE_HEIGHT := 9.0
var _badge_texture: ImageTexture

func _sync_commander_badge(view: Dictionary, wanted: bool) -> void:
	var badge: Sprite3D = view.get("badge")
	if badge == null:
		if not wanted: return
		if _badge_texture == null: _badge_texture = ProductIcons.commander_badge()
		badge = Sprite3D.new()
		badge.name = "CommanderBadge"
		badge.texture = _badge_texture
		badge.billboard = BaseMaterial3D.BILLBOARD_ENABLED
		badge.fixed_size = true
		badge.no_depth_test = true
		badge.pixel_size = 0.0009
		badge.offset = Vector2(0,40) # Above the unit's name tag.
		badge.position.y = COMMANDER_BADGE_HEIGHT
		view.symbol.add_sibling(badge)
		view["badge"] = badge
	badge.visible = wanted
	if wanted: badge.position = view.symbol.position

func _sync_ammo_badge(view: Dictionary, unit: Dictionary) -> void:
	var badge: Label3D = view.get("ammo_badge")
	if badge == null:
		return
	var out: bool = forces.has_method("out_of_ammo") and forces.out_of_ammo(unit)
	var low: bool = not out and forces.has_method("low_ammo") and forces.low_ammo(unit)
	badge.visible = out or low
	if badge.visible:
		var text := "NO AMMO" if out else "LOW AMMO"
		var tint := Color("#ff6b5a") if out else Color("#f2d16b")
		if badge.text != text: badge.text = text
		if badge.modulate != tint: badge.modulate = tint

const BODY_SECONDS := 10.0 # A fallen soldier lies this long, then sinks into the ground.
const BODY_SINK := 1.5
const BODY_LIMIT := 120
const RUN_METRES_PER_SECOND := 5.6 # Ground speed of the run clips at INFANTRY_SCALE.
var bodies: Array = [] # [RifleVisual, age]
var view_rng := RandomNumberGenerator.new() # Not the global generator, which seeds the oil layout.

func _fall(soldier: RifleVisual) -> void:
	if bodies.size() >= BODY_LIMIT: return
	var body := RifleVisual.new()
	for property: String in ["variant","uniform","launcher","role","armour","pouches","operator_role"]:
		body.set(property,soldier.get(property))
	add_child(body)
	body.global_transform = soldier.global_transform.rotated_local(Vector3.UP,view_rng.randf_range(-0.6,0.6))
	body._play("die")
	bodies.append([body,0.0])

func _sync_bodies(delta: float) -> void:
	for i in range(bodies.size()-1,-1,-1):
		var body: RifleVisual = bodies[i][0]
		bodies[i][1] += delta
		body.clip_time += delta
		var sinking: float = bodies[i][1]-BODY_SECONDS
		if sinking > 0.0: body.position.y -= delta*0.5
		if sinking >= BODY_SINK:
			body.queue_free()
			bodies.remove_at(i)

func _free_view(view: Dictionary) -> void:
	if view.has("unit") and float(view.unit.get("hp",1.0)) <= 0.0 and view.group.is_visible_in_tree(): # Wiped out, not boarded.
		for member: Node3D in view.members:
			if member.visible and member.get_child(0) is RifleVisual: _fall(member.get_child(0))
	if view.has("badge"): view.badge.queue_free()
	view.group.queue_free()
	view.symbol.queue_free()

const OFF_SCREEN_MARGIN := 0.3 # Fraction of the viewport kept posed beyond each edge (shadows, flying units, fast pans).

# True when a point is well outside the camera's view. Detailed member poses and animation are skipped
# for such units; the group and symbol positions stay live.
func _off_screen(at: Vector3) -> bool:
	if camera == null or not camera.is_inside_tree():
		return false
	if camera.is_position_behind(at):
		return true
	var size := get_viewport().get_visible_rect().size
	var margin := size*OFF_SCREEN_MARGIN
	return not Rect2(-margin,size+margin*2.0).has_point(camera.unproject_position(at))

# Group and symbol positions move toward their latest simulated position between view syncs, so motion stays
# smooth when the sync runs at 30 Hz. Explicit syncs (delta 0) and jumps over INTERPOLATE_MAX snap.
const INTERPOLATE_MAX := 60.0 # Metres.
var view_snap := false # Set while a direct (non-frame) update runs: place views exactly instead of easing.
var sim_only := false # Headless batch drivers (tools/fronts_match.gd): direct calls skip the view update entirely.

func _place(view: Dictionary, group_to: Vector3, symbol_to: Vector3, delta: float) -> void:
	var group: Node3D = view.group
	var symbol: Node3D = view.symbol
	# Ease from the previous target, not the shown position: a sync runs once per new physics tick, when the
	# previous ease is due complete. Starting from the shown position froze units whenever every frame synced
	# (30 fps or slower): t restarted at 0 each frame and the group never moved until it snapped 60 m on.
	if delta > 0.0 and not view_snap and view.has("glerp_to") and (view.glerp_to as Vector3).distance_to(group_to) <= INTERPOLATE_MAX:
		view["glerp_from"] = view.glerp_to
		view["slerp_from"] = view.slerp_to
	else:
		group.position = group_to
		symbol.position = symbol_to
		view["glerp_from"] = group_to
		view["slerp_from"] = symbol_to
	view["glerp_to"] = group_to
	view["slerp_to"] = symbol_to

# Each rendered frame: ease every view from the previous tick's position to the latest, by how far the clock
# is towards the next tick (one tick of display lag). Frame time used to drive this: frames that summed to just
# under a tick held t at 1, then the late sync restarted at 0 on the same spot, so units stood still a frame.
func _interpolate_views(t := Engine.get_physics_interpolation_fraction()) -> void:
	t = clampf(t,0.0,1.0)
	for roster: Dictionary in [unit_nodes,enemy_nodes,neutral_nodes]:
		for view: Dictionary in roster.values():
			if not view.has("glerp_to"):
				continue
			var group_from: Vector3 = view.glerp_from
			var group_to: Vector3 = view.glerp_to
			if group_from != group_to or view.group.position != group_to:
				view.group.position = group_from.lerp(group_to,t)
				view.symbol.position = view.slerp_from.lerp(view.slerp_to,t)
	_sync_health_bars()

# A bar over each drawn unit (not buildings), at its tag's eased position; drawn units only, so the map view stays clean.
var health_bars: MultiMeshInstance3D
func _sync_health_bars() -> void:
	if health_bars == null:
		health_bars = preload("res://world/health_bars.gd").new()
		add_child(health_bars)
	var points := PackedVector3Array()
	var health := PackedFloat32Array()
	for roster: Dictionary in [unit_nodes,enemy_nodes,neutral_nodes]:
		for view: Dictionary in roster.values():
			var unit: Dictionary = view.get("unit",{})
			if view.has("structure") or unit.is_empty() or not view.group.visible: continue
			points.append(view.symbol.position)
			health.append(clampf(float(unit.get("hp",0.0))/maxf(float(unit.get("max_hp",1.0)),0.001),0.0,1.0))
	health_bars.sync(points,health)

# True while a settled building, still vehicle or landed aircraft needs no pose work this sync.
func _still(view: Dictionary, unit: Dictionary, delta: float) -> bool:
	if not view.has("inert"): # Only models that do not animate while standing (no soldiers, no UAV rotors).
		view["inert"] = view.members.all(func(m): var v: Node = m.get_child(0); return v is VehicleVisual or v is TechnicalVisual or v is AircraftVisual)
	if not view.inert or delta <= 0.0 or view_snap or view.get("detail_dirty",false) or view.has("rope") or unit.get("destination") != null 			or (unit.kind == "large_drone" and not unit.get("landed",false)) or Forces.descending(unit):
		view.erase("still")
		return false
	var signature := [unit.position,unit.get("watch_direction"),unit.get("aim"),unit.get("volleys",0),unit.get("hp"),
		float(unit.get("reload",0.0)) > 0.000001,unit.get("gun_deployment",0.0),unit.get("landed",false),altitude < MODEL_CUTOFF,unit.get("drones",{}).size(),unit.get("cargo",[]).size()]
	if float(unit.get("drone_defense_cooldown",0.0)) > 0.0: # Keep the drone-defense turret slewing and flashing.
		view.erase("still")
		return false
	if view.get("still") != signature:
		view["still"] = signature
		view["still_for"] = 0.0
		view["still_wait"] = 0.0
		return false
	view.still_for += delta
	if view.still_for < STILL_SETTLE: return false
	view.still_wait += delta
	if view.still_wait < STILL_VISIT: return true
	view.still_wait = 0.0
	return false

func _pose(view: Dictionary, unit: Dictionary, delta: float) -> void:
	view["unit"] = unit
	if _still(view,unit,delta): return
	# Symbols and formation origins remain live at every zoom. Detailed meshes,
	# terrain draping and manual animation only update while models can be seen.
	var at := World.to_metres(unit.position)
	# A destination survives a combat halt. Animate only actual ground displacement.
	var previous_at: Vector2 = view.get("motion_at",at)
	var moving: bool = delta > 0.0 and not view.get("detail_dirty",false) and at.distance_squared_to(previous_at) > 0.000001
	var motion_changed: bool = moving != bool(view.get("moving",false))
	view["motion_at"] = at
	view["moving"] = moving
	if unit.get("helicopter",false):
		for passenger: Dictionary in unit.get("cargo",[]):
			if Forces.is_vehicle_payload(passenger): continue
			if unit.get("landed",false): _hover_cargo.erase(passenger.id)
			else: _hover_cargo[passenger.id] = unit.id
	var flying: bool = unit.kind == "large_drone" and not unit.get("landed",false)
	var deck: Variant = null if flying else production_view.deck_height(at)
	var base: float = height_at(at) if deck == null else float(deck)
	var group_to := Vector3(at.x,base,at.y)
	_place(view,group_to,Vector3(at.x,base+(DRONE_HEIGHT if flying else 6.0),at.y),delta)
	if view.has("mortar"):
		view.mortar.visible = altitude < MODEL_CUTOFF and float(unit.get("gun_deployment",0.0)) > 0.0
		var direction: Vector2 = unit.get("aim",unit.position+unit.get("watch_direction",Vector2.LEFT))-unit.position
		view.mortar.rotation.y = atan2(direction.x,direction.y)
	if altitude >= MODEL_CUTOFF or (delta > 0.0 and _off_screen(group_to)):
		view["detail_dirty"] = true # Resumes (and re-poses every member) when the unit is next on screen.
		_hover_cargo.erase(unit.id) # A fast-rope nobody saw is not replayed later.
		if view.has("rope"): view.rope.time += maxf(delta,0.0)
		return
	var resuming: bool = view.get("detail_dirty",false)
	view["detail_dirty"] = false
	# Paratroopers: members hang below their canopies, falling from the aircraft's height; then a touchdown clip.
	var under_canopy := Forces.descending(unit)
	var lift := 0.0
	var spread := 1.0 # Canopies are ~4 formation slots wide: the stick opens out in the air and closes up in the last seconds.
	if under_canopy:
		lift = FIXED_WING_HEIGHT*clampf(float(unit.descent_remaining)/float(ProductionView.Data.SETTINGS.get("paradrop_descent_seconds",15.0)),0.0,1.0)
		spread = 1.0+3.5*clampf((float(unit.descent_remaining)-0.5)/3.0,0.0,1.0)
		view["landing"] = 1.6
	elif float(view.get("landing",0.0)) > 0.0:
		view.landing = float(view.landing)-maxf(delta,0.0)
	var para: bool = under_canopy or float(view.get("landing",0.0)) > 0.0
	var rope: Dictionary = _rope_step(view,unit,delta)
	var bunker: Variant = production_view.bunker_of(unit)
	var slots: Array = production_view.trench_slots.get(unit.id,[])
	var inside: bool = bunker != null or not slots.is_empty()
	# Entering, leaving or a changed place or shot: re-pose everyone.
	var post: Array = [bunker,slots,unit.reload > 0.000001 and not slots.is_empty()]
	if post != view.get("post",[null,[],false]):
		view["post"] = post
		view.erase("pose_at")
		view.erase("far_signature")
	_sync_cover_edge(view,unit)
	var lod_alt := _effective_lod_altitude(view.group.position)
	# Far view: a rifle company whose visible state is unchanged needs no pose work at all.
	if unit.kind == "rifle" and lod_alt >= infantry_lod_altitude and not resuming and delta > 0.0 and not para and rope.is_empty():
		var signature := [unit.position,unit.get("watch_direction",Vector2.LEFT),alive_members(unit),unit.get("volleys",0),unit.get("dug_in",false),
			unit.get("prone",false),float(unit.get("prone_down_s",0.0)) > 0.0,float(unit.get("prone_up_s",0.0)) > 0.0,
			floori(float(unit.get("suppression",0.0))/4.0),Forces.Combat.is_pinned(unit),moving,unit.get("aim"),unit.reload > 0.000001,unit.get("sa7",false),unit.get("javelin",false),unit.get("equipment",[]).duplicate(),unit.get("grenades_ammo",0)]
		if view.get("far_signature") == signature:
			return
		view["far_signature"] = signature
	else:
		view.erase("far_signature") # Anything else (close view, resume, explicit sync) takes the full path.
	if unit.kind == "rifle": _dress(view,unit)
	if view.has("trench"):
		view.trench.visible = unit.get("dug_in",false) and not inside
	var facing: Vector2 = unit.get("watch_direction",Vector2.LEFT)
	var firing: bool = unit.has("aim") and unit.reload > 0.000001 and unit.aim != unit.position
	if unit.has("artillery") and not forces.artillery_ready(unit): firing = false
	# Combat turns formations itself (flank rules), so a suppressed one is drawn where it really faces.
	if firing and unit.kind != "armored_car" and not unit.get("turns",false): # Turreted vehicles keep the hull heading; the turret turns.
		facing = (unit.aim-unit.position).normalized()
	var yaw := atan2(facing.x,facing.y)+PI
	if view.has("underlay"):
		# No disc under a unit in or on a bunker or trench: the works read clean under a garrison.
		var on_works: bool = inside or forces.field.structures.get(Field.cell_at(unit.position),"") in ["bunker","trench"]
		if view.underlay.visible == on_works: view.underlay.visible = not on_works
		var ul_rad := _unit_visual_radius(unit)
		if view.get("ul_at") != at or view.get("ul_rad") != ul_rad:
			UnitUnderlay.sync(view.underlay,at,ul_rad,base,func(point: Vector2): return height_at(point))
			view["ul_at"] = at
			view["ul_rad"] = ul_rad
	var alive := alive_members(unit)
	var strength: int = unit.get("members",MEMBERS.get(unit.kind,1))
	# Fewer standing out of the same strength is a casualty; a detached team changes the strength instead.
	var losses: bool = delta > 0.0 and not resuming and view.get("strength") == strength and alive < int(view.get("standing",0)) and view.group.is_visible_in_tree()
	view["strength"] = strength
	view["standing"] = alive
	var volleys: int = unit.get("volleys",0)
	var aim: Variant = ground(unit.aim,1.8) if firing else null
	# A stationary rifle company (position, facing and survivors unchanged) keeps its member transforms;
	# only the animation is stepped. This skips ~12 terrain lookups and transform writes per company per tick.
	var far: bool = unit.kind == "rifle" and not inside and lod_alt >= infantry_lod_altitude and view.members.size() > FAR_MEMBERS
	var stride := maxi(1,view.members.size()/FAR_MEMBERS)
	var settled: bool = unit.kind == "rifle" and not resuming and not para and rope.is_empty() and view.get("pose_at") == at and view.get("pose_yaw") == yaw and view.get("pose_alive") == alive and view.get("pose_far") == far
	if unit.kind == "rifle":
		view["pose_at"] = at
		view["pose_yaw"] = yaw
		view["pose_alive"] = alive
		view["pose_far"] = far
	# A settled company that is neither moving nor firing only breathes: visit its members at the idle rate.
	var prone_anim: bool = unit.kind == "rifle" and (unit.get("prone",false) or float(unit.get("prone_down_s",0.0)) > 0.0 or float(unit.get("prone_up_s",0.0)) > 0.0)
	var prone_changed: bool = prone_anim != bool(view.get("pose_prone",false))
	view["pose_prone"] = prone_anim
	var members_idle: bool = settled and not moving and not motion_changed and not prone_anim and not prone_changed and not firing and delta > 0.0 and volleys == view.get("pose_volleys",-1)
	view["pose_volleys"] = volleys
	if members_idle:
		view["idle_wait"] = view.get("idle_wait",0.0)+delta
		if view.idle_wait < IDLE_VISIT:
			members_idle = true
		else:
			delta = view.idle_wait
			view["idle_wait"] = 0.0
			members_idle = false
	else:
		view["idle_wait"] = 0.0
	var pace := 1.0
	var kneeling := false
	if unit.kind == "rifle":
		if delta > 0.0 and moving and view.has("walked_at"):
			view["walked"] = float(view.get("walked",0.0))+at.distance_to(view.walked_at)
			view["walk_time"] = float(view.get("walk_time",0.0))+delta
			if view.walk_time >= 0.25:
				view["pace"] = clampf(view.walked/view.walk_time/RUN_METRES_PER_SECOND,0.6,1.2) # Higher looks frantic; some foot slide instead.
				view["walked"] = 0.0
				view["walk_time"] = 0.0
		view["walked_at"] = at
		pace = view.get("pace",1.0)
		if not moving and not inside and not para and rope.is_empty() and not members_idle:
			view["cover_wait"] = float(view.get("cover_wait",0.0))-delta
			if delta <= 0.0 or view.cover_wait <= 0.0:
				view["cover_wait"] = 0.5
				view["covered"] = forces.cover_of(unit) != ""
			kneeling = view.get("covered",false)
		else:
			view["cover_wait"] = 0.0
	for i in range(0 if not members_idle else view.members.size(),view.members.size()):
		var member: Node3D = view.members[i]
		if losses and i >= alive and member.visible and member.get_child(0) is RifleVisual: _fall(member.get_child(0))
		if far and i%stride != 0: # Far view: a few figures stand for the company; the rest are not drawn or posed.
			if member.visible: member.visible = false
			continue
		var offset := Vector2.ZERO
		if not settled:
			offset = Vector2.ZERO if view.members.size() == 1 else _offset("heavy" if unit.kind == "armored_car" else unit.kind,i).rotated(-yaw)*UNIT_VISUAL_SCALE*spread
			member.visible = i < alive
			var loose: bool = unit.kind == "rifle" and not inside and not para # A loose fireteam, not a parade square.
			var seed_: float = i*2.4+float(unit.id.hash()%100)
			if loose: offset += Vector2.from_angle(seed_)*0.8 # Before the height lookup below.
			member.position = Vector3(offset.x,(height_at(at+offset)-base if deck == null else 0.0)+lift,offset.y) # On a bridge the whole group rides the deck.
			var hull_yaw := yaw
			if delta > 0.0 and not resuming and not view_snap and view.get("yawed",false) and (member.get_child(0) is VehicleVisual or member.get_child(0) is TechnicalVisual):
				# The simulation turns a vehicle's heading at once; draw it turning at a hull's pace so corners do not skid.
				hull_yaw = member.rotation.y+clampf(angle_difference(member.rotation.y,yaw),-VEHICLE_TURN_RATE*delta,VEHICLE_TURN_RATE*delta)
			member.rotation.y = hull_yaw
			if loose: member.rotation.y += sin(seed_)*0.2
			if bunker != null: # Figures on the model's foot markers, facing the front slits.
				var markers: Array = production_view.GARRISON_MARKERS
				member.visible = i < mini(alive,markers.size())
				if i < markers.size():
					var marker: Node3D = production_view.work_nodes[bunker].root.find_child(markers[i],true,false)
					member.position = marker.global_position+Vector3(0,0.02,0)-group_to # Clips dip 2 cm below the root.
					member.rotation.y = 0.0
			elif not slots.is_empty():
				member.visible = i < mini(alive,slots.size())
				if i < slots.size():
					var slot: Dictionary = slots[i]
					var spot: Vector2 = slot.at
					var height := height_at(slot.centre)+ProductionView.TRENCH_FLOOR
					if firing: # Step up onto the firing ledge on the side facing the target, where there is a wall.
						var toward: Vector2 = unit.aim-unit.position
						var side := (1 if toward.x > 0 else 0) if absf(toward.x) >= absf(toward.y) else (3 if toward.y > 0 else 2)
						if not int(slot.ports) & (1 << side):
							var normal := Vector2(ProductionView.DefensiveModels.SIDE_NORMALS[side])
							spot += normal*(ProductionView.TrenchNetwork.LEDGE_AT-(spot-slot.centre).dot(normal))
							height += ProductionView.TRENCH_STEP
					member.position = Vector3(spot.x,height+0.02,spot.y)-group_to
		var visual := member.get_child(0)
		if resuming: _resume_member(visual,at+offset,volleys,aim)
		if visual is RifleVisual:
			visual.set_canopy(under_canopy)
			var walking := moving
			if not rope.is_empty(): walking = _rope_member(member,visual,rope,i,group_to,yaw) or moving
			var squad_prone: bool = unit.get("prone",false) or float(unit.get("prone_down_s",0.0)) > 0.0
			visual.set_prone((squad_prone or visual.role in PRONE_ROLES) and not walking and not inside and not para and rope.is_empty(),
				Forces.Combat.PRONE_SECONDS if squad_prone else maxf(1.0,3.0-float(unit.get("training",0.0))*10.0))
			visual.controlling = not unit.get("drones",{}).is_empty()
			visual.pace = pace
			visual.kneeling = kneeling
			visual.update_motion(walking,member.visible,0 if unit.kind == "mortar" else volleys,delta)
		elif visual is TechnicalVisual:
			if visual.player != null: visual.update_motion(at+offset,member.visible,volleys,aim,delta)
			_drone_defense_turret(visual,unit,false,delta)
			_ammo_cache_crates(visual,unit,false)
		elif visual is VehicleVisual:
			if unit.has("artillery"): visual.set_gun_deployment(float(unit.get("gun_deployment",0.0)))
			if unit.get("cargo_truck",false): visual.set_cargo_visible(not unit.get("freight",{}).is_empty())
			visual.update_motion(at+offset,member.visible,volleys,aim,delta)
			_drone_defense_turret(visual,unit,true,delta)
			_ammo_cache_crates(visual,unit,true)
			_scout_launch_box(visual,unit,delta)
		elif visual is DroneVisual:
			member.position.y += DRONE_HEIGHT
			if unit.get("jammer_dropped",false): visual.release("jammer_mount")
			if unit.get("marsupial_dropped",false): visual.release("marsupial_mount")
			visual.animate(delta,true)
			if unit.get("fiber",false): visual.trail(ground(unit.launch_origin,1.5))
		elif visual is AircraftVisual:
			if flying: member.position.y += flight_height(unit)
			visual.set_upgrades(forces.technology(unit,"jet_payload"),forces.technology(unit,"jet_survivability"),forces.technology(unit,"helicopter_ew"))
			if unit.get("variant","") == "chinook": visual.set_sling(_sling_variant(unit),flying)
			visual.animate(delta,flying)
	view["yawed"] = true
	view.ring.position.y = flight_height(unit) if flying else 0.15
	var meter := float(unit.get("suppression",0.0))
	var marker: Label3D = view.get("suppression")
	if marker != null:
		marker.visible = Forces.Combat.suppressible(unit) and meter >= SUPPRESSION_MARKER_MIN
		if marker.visible:
			var pinned := Forces.Combat.is_pinned(unit)
			var next_text := "✖ PINNED" if pinned else "▼ SUPPRESSED %d%%" % maxi(1,roundi(meter/5.0)*5)
			marker.font_size = 40 if pinned else 34
			var next_tint := Color("#ff5242") if pinned else SUPPRESSION_COLOR
			if marker.text != next_text: marker.text = next_text
			if marker.modulate != next_tint: marker.modulate = next_tint

# A stationary unit's settled protection stays fixed when its model turns.
func _sync_cover_edge(view: Dictionary, unit: Dictionary) -> void:
	var edge: MeshInstance3D = view.get("cover_edge")
	var normal: Vector2 = unit.get("cover_facing",Vector2.ZERO)
	if normal == Vector2.ZERO or unit.get("destination") != null or unit.position.distance_to(unit.get("cover_at",unit.position)) > Forces.Combat.SETTLE_DRIFT or forces.cover_of(unit) not in Forces.Combat.FRONTAL_COVER:
		if edge != null: edge.visible = false
		return
	var radius := _unit_visual_radius(unit)
	if edge == null:
		edge = MeshInstance3D.new()
		edge.name = "CoverEdge"
		var bar := BoxMesh.new()
		bar.size = Vector3(radius*0.85,0.18,0.55)
		edge.mesh = bar
		edge.material_override = _flat(Color.BLACK)
		edge.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		view.group.add_child(edge)
		view["cover_edge"] = edge
	edge.visible = true
	edge.position = Vector3(normal.x*radius,0.48,normal.y*radius)
	edge.rotation.y = atan2(normal.x,normal.y)

# Active Drone Defense roof turret (planning/tech-tree-art.md #18), fitted once the faction has the research.
# Towed artillery also shoots drones under the rules but has no roof to carry it.
func _drone_defense_turret(visual: Node3D, unit: Dictionary, front_minus_z: bool, delta: float) -> void:
	if visual.hull == null or unit.has("artillery") or unit.get("helicopter",false) or not Forces.AntiAir.drone_defense_enabled(unit,forces): return
	var turret: Node3D = visual.hull.find_child("DroneDefenseTurret",true,false)
	if turret == null:
		var gun_turret: Node3D = visual.turret if visual is VehicleVisual and visual.spin_speed == 0.0 else null
		turret = DroneDefenseTurret.mount(visual.hull,front_minus_z,gun_turret,visual.slides[0] if visual is VehicleVisual and not visual.slides.is_empty() else null)
	var shot := {}
	if float(unit.get("drone_defense_cooldown",0.0)) > 0.0:
		for candidate: Dictionary in forces.shots:
			if candidate.get("drone_defense",false) and candidate.id == unit.id: shot = candidate
	turret.update(shot,null if shot.is_empty() else ground(shot.to,DRONE_HEIGHT),delta)

# Vehicle Ammunition Cache crates (planning/tech-tree-art.md #22): shown while the spare reload is still aboard.
func _ammo_cache_crates(visual: Node3D, unit: Dictionary, front_minus_z: bool) -> void:
	if visual.hull == null: return
	var crates: Node3D = visual.hull.get_node_or_null("AmmoCacheCrates")
	var carried := int(unit.get("spare_reloads",0)) > 0
	if crates == null and carried: crates = AmmoCacheCrates.mount(visual.hull,front_minus_z,visual.turret)
	if crates != null: crates.visible = carried

# Bradley/Abrams Scout Drone launch box (planning/tech-tree-art.md #21): lid open while the ISR drone is up.
func _scout_launch_box(visual: Node3D, unit: Dictionary, delta: float) -> void:
	if visual.turret == null or unit.get("variant","") not in forces.SCOUT_DRONE_VEHICLES or not forces.technology(unit,"vehicle_scout"): return
	var box: Node3D = visual.turret.get_node_or_null("ScoutLaunchBox")
	if box == null: box = ScoutLaunchBox.mount(visual.turret,true,visual.slides[0] if not visual.slides.is_empty() else null)
	box.update(unit.get("drones",{}).has("isr"),delta)

# Chinook Vehicle Transport (planning/tech-tree-art.md #19): variant of the carried vehicle formation, or "".
func _sling_variant(unit: Dictionary) -> String:
	for passenger: Dictionary in unit.get("cargo",[]):
		if Forces.is_vehicle_payload(passenger): return passenger.variant
	return ""

# Drone research shown on the airframe (planning/tech-tree-art.md #11-15).
func _drone_addons(unit: Dictionary) -> Array:
	var size: String = unit.get("drone_size","small")
	var result := []
	if unit.get("drone_role","") == "isr":
		if forces.technology(unit,"gps_hardened"): result.append("gps_hardened_"+size)
		if forces.technology(unit,"radio_relay"): result.append("radio_relay_"+size)
		if size != "small" and forces.technology(unit,"air_jammer") and not unit.get("jammer_dropped",false): result.append("jammer_mount_"+size)
		if size == "large" and forces.technology(unit,"marsupial") and not unit.get("marsupial_dropped",false): result.append("marsupial_mount")
	elif unit.get("drone_role","") == "fpv" and size == "small":
		if unit.get("fiber",false): result.append("fiber_spool")
		if unit.get("thermobaric",false): result.append("thermobaric_charge")
	return result

# Infantry equipment, shown on particular soldiers. Rules treat each item as squad-wide.
const PRONE_ROLES := ["machine_gun","sniper","spotter","guard"]
const ROPE_STAGGER := 0.35 # Seconds between soldiers leaving the helicopter.
const ROPE_SLIDE := 2.0
const ROPE_WALK := 2.0 # From the foot of the rope to the formation slot.
var _hover_cargo := {} # passenger id -> hovering helicopter id, so an unload can be shown as a fast-rope.

func _dress(view: Dictionary, unit: Dictionary) -> void:
	var items: Array = unit.get("equipment",[])
	var gear: Array = [unit.get("javelin",false),unit.get("sa7",false),unit.has("stinger_ammo"),items.duplicate()]
	var grenades := int(unit.get("grenades_ammo",0))
	if grenades < int(view.get("grenades",0)):
		for i in range(view.members.size()-1,-1,-1):
			var thrower: Node = view.members[i].get_child(0)
			if view.members[i].visible and thrower is RifleVisual and thrower.role == "":
				thrower.throw_grenade()
				break
	view["grenades"] = grenades
	if view.get("gear") == gear: return
	view["gear"] = gear
	var roles := {}
	var launchers: Array[String] = []
	if gear[1]: launchers.append("stinger" if gear[2] else "sa7")
	if gear[0]: launchers.append("javelin")
	if launchers.size() > 0: roles[0] = launchers[0]
	if launchers.size() > 1: roles[5] = launchers[1]
	if "machine_gun" in items: roles[1] = "machine_gun"
	if unit.get("variant","") == "sniper_team": # A squad with a team attached also lists "sniper"; only the team dresses.
		for k in RifleVisual.SNIPER_TEAM.size(): roles[k] = RifleVisual.SNIPER_TEAM[k]
	for i in view.members.size():
		var figure: Node = view.members[i].get_child(0)
		if figure is RifleVisual: figure.set_gear(roles.get(i,""),"body_armour" in items,"grenades" in items)

# {"time","carrier"} while a squad is coming down a hovering helicopter's ropes, else empty.
func _rope_step(view: Dictionary, unit: Dictionary, delta: float) -> Dictionary:
	if _hover_cargo.has(unit.id):
		view["rope"] = {"time":0.0,"carrier":_hover_cargo[unit.id]}
		_hover_cargo.erase(unit.id)
	if not view.has("rope"): return {}
	var rope: Dictionary = view.rope
	rope.time += maxf(delta,0.0)
	var carrier: Dictionary = unit_nodes.get(rope.carrier,enemy_nodes.get(rope.carrier,{}))
	var airframe: Node3D = null if carrier.is_empty() or carrier.members.is_empty() else carrier.members[0].find_child("Airframe",true,false)
	var line: Node3D = null if airframe == null else airframe.get_node_or_null("FastRope")
	var sliding: bool = rope.time < ROPE_SLIDE+ROPE_STAGGER*view.members.size()
	if airframe != null and sliding and line == null:
		line = load("res://assets/models/infantry/fast_rope.glb").instantiate()
		line.name = "FastRope"
		airframe.add_child(line)
	if line != null:
		var ends: Array = []
		for mesh: Node3D in line.find_children("FR_Rope*","MeshInstance3D",true,false):
			var top := mesh.global_position
			var drop := top.y-height_at(Vector2(top.x,top.z))
			mesh.scale.y = drop/mesh.get_parent_node_3d().global_basis.get_scale().y
			ends.append(top)
		rope["ends"] = ends
		if not sliding: line.queue_free()
	if rope.time >= ROPE_SLIDE+ROPE_WALK+ROPE_STAGGER*view.members.size() or not rope.has("ends"):
		view.erase("rope")
		view.erase("pose_at") # Everyone back to their slots.
		for member: Node3D in view.members:
			var figure: Node = member.get_child(0)
			if figure is RifleVisual: figure.set_roping(false)
		return {}
	return rope

# Moves one soldier from its formation slot onto the rope or the walk from it. True while walking.
func _rope_member(member: Node3D, visual: Node3D, rope: Dictionary, index: int, origin: Vector3, yaw: float) -> bool:
	var time: float = rope.time-ROPE_STAGGER*index
	var slot := member.position
	var top: Vector3 = rope.ends[index%rope.ends.size()]
	var behind := Vector3(0,0,0.28*UNIT_VISUAL_SCALE*INFANTRY_SCALE).rotated(Vector3.UP,yaw) # rope_slide grips 0.28 m ahead.
	var foot := Vector3(top.x,height_at(Vector2(top.x,top.z)),top.z)+behind-origin
	visual.set_roping(time >= 0.0 and time < ROPE_SLIDE)
	if time < 0.0:
		member.visible = false # Still aboard.
	elif time < ROPE_SLIDE:
		member.position = Vector3(foot.x,lerpf(top.y-origin.y-3.0,foot.y,time/ROPE_SLIDE),foot.z)
	elif time < ROPE_SLIDE+ROPE_WALK:
		member.position = foot.lerp(slot,(time-ROPE_SLIDE)/ROPE_WALK)
		return true
	return false

# Resume from current state, without replaying hidden volleys or accumulating
# a single huge wheel movement. Cosmetic animation phase is paused while hidden.
func _resume_member(visual: Node3D, at: Vector2, volleys: int, aim: Variant) -> void:
	if visual is RifleVisual:
		visual.last_shot_count = volleys
		visual.fire_remaining = 0.0
	elif visual is TechnicalVisual:
		visual.previous_position = at
		visual.last_shot_count = volleys
		visual.fire_remaining = 0.0
		if visual.muzzle != null: visual.muzzle.visible = false
		if visual.gun != null:
			var target := 0.0
			if aim is Vector3:
				var local_aim: Vector3 = visual.gun.get_parent().to_local(aim)-visual.gun_rest
				target = atan2(local_aim.x,local_aim.z)
			visual.gun.rotation.y = target
	elif visual is VehicleVisual:
		visual.previous_position = at
		visual.last_shot_count = volleys
		visual.recoil = 0.0
		visual.flash = 0.0
		if visual.hull != null:
			visual.hull.rotation.x = 0.0
			visual.hull.rotation.z = 0.0
		if visual.turret != null:
			var target := 0.0
			if aim is Vector3:
				var local_aim: Vector3 = visual.turret.get_parent().to_local(aim)-visual.turret.position
				target = atan2(-local_aim.x,-local_aim.z)
			visual.turret.rotation.y = target

# Enemies are drawn only from observed contacts; unobserved ones leave a
# last-seen marker at the frozen report position.
func _sync_enemies(delta: float) -> void:
	if player_side() == "red": return # The gated fixture has no opposing active economy.
	for id: String in forces._enemies:
		var enemy: Dictionary = forces._enemies[id]
		if not enemy_nodes.has(id):
			_create_view(enemy,true)
		if spectator_mode or forces._visible.has(id):
			_pose(enemy_nodes[id],enemy,delta)
	for id: String in enemy_nodes.keys():
		if not forces._enemies.has(id):
			_free_view(enemy_nodes[id])
			enemy_nodes.erase(id)
	_sync_target_marks()
	var stale := {}
	for report: Dictionary in [] if spectator_mode else forces.contacts_last_seen():
		stale[report.id] = report
		if not stale_symbols.has(report.id):
			stale_symbols[report.id] = _label("? "+(_symbol_id(report.id) if altitude >= MODEL_CUTOFF else report.id),Vector3.ZERO,20 if altitude >= MODEL_CUTOFF else 26,STALE)
		stale_symbols[report.id].position = ground(report.position,6.0)
	for id: String in stale_symbols.keys():
		if not stale.has(id):
			stale_symbols[id].queue_free()
			stale_symbols.erase(id)

func attack_target_of(unit: Dictionary) -> String:
	var target: String = unit.get("focus","")
	if target == "" and unit.get("drone_role","") in ["fpv","attack"]: target = unit.get("target","")
	if target == "":
		var drone: Dictionary = forces._combatant(unit.get("drones",{}).get("fpv",""))
		target = drone.get("target","")
	return target

# A red "TARGET" tag over every observed enemy that a selected unit has been ordered to attack.
func _sync_target_marks() -> void:
	var wanted := {}
	if not spectator_mode:
		for id in selected_units():
			var focus_id := attack_target_of(player_units().get(id,{}))
			if focus_id != "" and not forces._combatant(focus_id).is_empty() and (forces._visible.has(focus_id) or forces._visible_buildings.has(focus_id)):
				wanted[focus_id] = true
	for id: String in wanted:
		if not target_marks.has(id):
			target_marks[id] = _label("◎ TARGET",Vector3.ZERO,34,TARGET_COLOR)
			target_marks[id].offset = Vector2(0,40) # Separate the tag from the unit's ID and reticle.
		target_marks[id].position = ground(forces._combatant(id).position,TARGET_MARK_HEIGHT)
	for id: String in target_marks.keys():
		if not wanted.has(id):
			target_marks[id].queue_free()
			target_marks.erase(id)

func _sync_neutrals(delta: float) -> void:
	for id: String in forces._neutrals:
		var truck: Dictionary = forces._neutrals[id]
		if not neutral_nodes.has(id):
			_create_view(truck,false,true)
		var view: Dictionary = neutral_nodes[id]
		var seen: bool = spectator_mode or forces._visible.has(id)
		view.group.visible = seen and altitude < MODEL_CUTOFF
		view.symbol.visible = seen
		if seen:
			_pose(view,truck,delta)
	for id: String in neutral_nodes.keys():
		if not forces._neutrals.has(id):
			_free_view(neutral_nodes[id])
			neutral_nodes.erase(id)

# Friendly sight circles in metres. One view sync shares a single result (oil view and fog both ask, and the
# simulation does not step during a sync); callers only read it. Reads the live roster: a deep snapshot of
# every unit cost about half of each call.
var _sync_revealers: Variant = null

func revealers() -> Dictionary:
	if _sync_revealers != null:
		return _sync_revealers
	var result := {}
	for unit: Dictionary in player_units().values():
		var sight: float = unit.get("sight",forces.base_sight(unit.kind))
		if unit.get("drone_active",false):
			sight = maxf(sight,forces.attached_sight())
		if unit.get("drone_role","") != "":
			sight = unit.sight
		result[unit.id] = {"at":World.to_metres(unit.position),"sight":sight*World.METRES_PER_UNIT}
	_add_building_sight(result,production_view.production)
	return result

func _add_building_sight(result: Dictionary, production) -> void:
	for id: String in production.buildings:
		var building: Dictionary = production.buildings[id]
		if building.hp > 0.0:
			result[id] = {"at":World.to_metres(building.position),
				"sight":maxf(forces.building_sight(),Forces.AntiAir.sight(building) if production.operational(id) else 0.0)*World.METRES_PER_UNIT}

# Tab chooses the economy to manage. Terrain illumination belongs to the whole side.
func _fog_sources() -> Dictionary:
	if registry == null: return revealers()
	var result := revealers().duplicate()
	for site: String in registry.records:
		if site != registry.active and registry.holds(site):
			_add_building_sight(result,registry.records[site].production)
	return result

# revealers() as [positions, sight radii] in metres, for the per-tick oil discovery without its ~100 dictionaries.
# Keep in step with revealers() (test_revealers compares them).
func revealer_points() -> Array:
	var at := PackedVector2Array()
	var sight := PackedFloat64Array()
	for unit: Dictionary in player_units().values():
		var reach: float = unit.get("sight",forces.base_sight(unit.kind))
		if unit.get("drone_active",false):
			reach = maxf(reach,forces.attached_sight())
		if unit.get("drone_role","") != "":
			reach = unit.sight
		at.append(World.to_metres(unit.position))
		sight.append(reach*World.METRES_PER_UNIT)
	for id: String in production_view.production.buildings:
		var building: Dictionary = production_view.production.buildings[id]
		if building.hp > 0.0:
			at.append(World.to_metres(building.position))
			sight.append(maxf(forces.building_sight(),Forces.AntiAir.sight(building) if production_view.production.operational(id) else 0.0)*World.METRES_PER_UNIT)
	return [at,sight]

# A unit whose direct fire gains the downhill range/accuracy bonus, standing on a hill.
func on_high_ground(unit: Dictionary) -> bool:
	return forces.elevation_weapon(unit) and World.on_hill(unit.position)

# Experience, cover and suppression for the status line, e.g. "Lv1 0 XP · Woods cover · suppressed 24%".
func combat_status(unit: Dictionary) -> String:
	var Combat = Forces.Combat
	var parts: Array[String] = []
	if on_high_ground(unit): parts.append("High ground")
	if Combat.has_level(unit):
		parts.append("Lv%d %d XP" % [Combat.unit_level(unit),roundi(float(unit.xp))])
	var cover: String = forces.cover_of(unit)
	if cover != "":
		parts.append("%s cover" % ("Behind Vehicle" if cover == "Vehicle" else cover))
	if forces.is_prone(unit) and cover != "Prone":
		parts.append("Prone")
	elif float(unit.get("prone_down_s",0.0)) > 0.0:
		parts.append("going prone")
	elif float(unit.get("prone_up_s",0.0)) > 0.0:
		parts.append("standing up")
	if unit.has("bound_drill"):
		parts.append("bounding")
	if Combat.suppressible(unit):
		var meter := float(unit.get("suppression",0.0))
		parts.append(("PINNED %d%%" if Combat.is_pinned(unit) else "suppressed %d%%") % roundi(meter) if meter >= 0.5 else "not suppressed")
	return "  ·  ".join(parts)

func alive_members(unit: Dictionary) -> int:
	var count: int = unit.get("members",MEMBERS.get(unit.kind,1))
	return clampi(ceili(count*unit.hp/maxf(unit.max_hp,0.001)),0,count)

func _sync_units(delta: float) -> void:
	_sync_bodies(delta)
	_sync_revealers = null # Never reuse a result from an earlier sync (even one a script error cut short).
	hud_wait += delta
	var hud_due := delta <= 0.0 or hud_wait >= HUD_PERIOD
	if hud_due:
		production_view.plan_trenches()
	if ew_view == null:
		ew_view = EWReports.new(self)
	if hud_due:
		ew_view.sync()
	var mine := player_units()
	var roster: Array = mine.values() # Read only: views never write to the unit dictionaries.
	var picked := _selected_set()
	var present := {}
	for unit: Dictionary in roster:
		present[unit.id] = true
		if not unit_nodes.has(unit.id):
			_create_view(unit)
		var view: Dictionary = unit_nodes[unit.id]
		_pose(view,unit,delta)
		var chosen: bool = unit.id != "" and (unit.id == selected_id or picked.has(unit.id))
		if view.ring.visible != chosen: view.ring.visible = chosen
		var led: bool = unit.has("commander") # A Commander rides inside: gold-shifted symbol and a CDR tag.
		var tag := _player_symbol_text(unit,chosen,altitude < MODEL_CUTOFF)
		if view.symbol.text != tag: view.symbol.text = tag
		var tint := Color(SELECTED if chosen else ((RED if player_side() == "red" else BLUE).lerp(Color("#f2d16b"),0.4) if led else (RED if player_side() == "red" else BLUE)),view.symbol.modulate.a)
		if view.symbol.modulate != tint: view.symbol.modulate = tint # A Label3D rebuilds on every write.
		_sync_commander_badge(view,led or forces.is_commander(unit.id))
		_sync_ammo_badge(view,unit)
		var high_tag: Label3D = view.get("high_ground")
		if high_tag != null:
			var shown: bool = (chosen or ranges_held) and on_high_ground(unit) # Selected or Shift: no clutter on idle hill squads.
			if high_tag.visible != shown: high_tag.visible = shown
		var tac_tag: Label3D = view.get("tactical_tag")
		if tac_tag != null:
			if hud_due or not view.has("vehicle_cover"):
				# cover_of costs ~50 us (it scans every building), so the tag follows it at HUD rate. Only rifles get vehicle cover.
				view["vehicle_cover"] = unit.get("kind","") == "rifle" and forces.cover_of(unit) == "Vehicle"
			var vehicle_cover: bool = view.vehicle_cover
			var tac_text := ""
			var tac_tint := Color("#9be0b0")
			if forces.is_prone(unit):
				tac_text = "▬ PRONE"
			elif float(unit.get("prone_down_s",0.0)) > 0.0:
				tac_text = "▬ PRONE..."
				tac_tint = Color("#f2d16b")
			elif float(unit.get("prone_up_s",0.0)) > 0.0:
				tac_text = "▲ STANDING..."
				tac_tint = Color("#f2d16b")
			elif vehicle_cover:
				tac_text = "⬭ VEHICLE COVER"
				tac_tint = Color("#7fd4e6")
			elif unit.has("bound_drill"):
				tac_text = "⇄ BOUNDING"
				tac_tint = Color("#f2d16b")
			var show_tac := tac_text != "" and (chosen or ranges_held or unit.has("bound_drill") or forces.is_prone(unit) or vehicle_cover)
			if tac_tag.visible != show_tac: tac_tag.visible = show_tac
			if show_tac:
				if tac_tag.text != tac_text: tac_tag.text = tac_text
				if tac_tag.modulate != tac_tint: tac_tag.modulate = tac_tint
	for id: String in unit_nodes.keys():
		if not present.has(id):
			_free_view(unit_nodes[id])
			unit_nodes.erase(id)
			selected_group.erase(id)
			for number: int in control_groups:
				control_groups[number].erase(id)
			if selected_id == id:
				selected_id = selected_group[0] if not selected_group.is_empty() else ""
	_sync_enemies(delta)
	_sync_neutrals(delta)
	_sync_shells()
	var battery: Dictionary = mine.get(selected_id,{})
	smoke_button.visible = battery.has("artillery")
	if not smoke_button.visible:
		targeting_smoke = false
	smoke_button.text = "Pick target..." if targeting_smoke else "Fire smoke"
	# Cosmetic panels refresh ten times a second in real play; an explicit sync (delta 0) always refreshes.
	production_view.sync(delta,hud_due)
	if range_rings != null: range_rings.sync(ranges_held)
	if hud_due or fog_enabled:
		_sync_revealers = revealers()
	if hud_due:
		_check_contacts(hud_wait) # Ten times a second; the time since the last beat keeps the quiet period honest.
		_sync_deposits()
		oil_view.sync()
		rail_view.sync()
	if fog_enabled:
		fog.sync(_fog_sources())
	_sync_revealers = null
	projectiles.size_scale = clampf(altitude/80.0,1.0,16.0)
	projectiles.airborne_lift = DRONE_HEIGHT
	projectiles.fixed_wing_lift = FIXED_WING_HEIGHT
	projectiles.round_budget = clampi(roundi(1200.0/maxf(altitude,1.0)),2,12) # Fewer tracers per volley as the camera rises.
	if show_projectiles:
		projectiles.update(forces.shots,func(shot): return (delta <= 0.0 or _shot_on_screen(shot)) and (spectator_mode or (shot.get("observed",false) if (shot.has("impact") or shot.has("anti_air")) else shot.side == "blue" or forces._visible.has(shot.id))),
			func(point: Vector2, lift: float): return ground(point,lift),camera,delta)
	_apply_detail()
	if map_view != null and map_view.has_method("sync_capture_points"):
		map_view.sync_capture_points(capture_points.points)
	if battlefield_feedback != null and hud_due: battlefield_feedback.sync()
	if is_node_ready() and hud_due:
		hud_wait = 0.0
		_refresh()

# A volley is drawn only when its muzzle or its target is within the (padded) view; fire elsewhere spawns no effects.
func _shot_on_screen(shot: Dictionary) -> bool:
	var located := false
	for key: String in ["from","to"]:
		if shot.has(key):
			located = true
			if not _off_screen(ground(shot[key],projectiles.shot_lift(shot,key == "from"))):
				return true
	return not located

# Selected units, lead first. A lead set directly (no box) is a group of one.
func selected_units() -> Array[String]:
	if selected_id == "":
		return []
	var mine := player_units()
	if not selected_group.has(selected_id):
		var single: Array[String] = []
		if mine.has(selected_id): single.append(selected_id)
		return single
	var alive: Array[String] = []
	for id in selected_group:
		if mine.has(id):
			alive.append(id)
	alive.erase(selected_id)
	if mine.has(selected_id): alive.push_front(selected_id) # A dead lead drops out.
	return alive

func _selected_set() -> Dictionary: # The ids is_selected() accepts through the group, for loops.
	var set := {}
	if selected_group.has(selected_id):
		for id: String in selected_group: set[id] = true
	return set

func is_selected(id: String) -> bool:
	return id != "" and (id == selected_id or (selected_group.has(selected_id) and selected_group.has(id)))

func select_unit(id: String) -> void:
	if spectator_mode: return
	selected_id = id
	selected_group.clear()
	if id != "":
		selected_group.append(id)
		follow_selection()
		if unit_view_id != "" and unit_view_id != id and player_units().has(id):
			unit_view_id = id
			_sync_unit_view()
	if range_rings != null: range_rings.sync(ranges_held)

# Category selection uses deployed friendly units at the active site (north or south),
# independent of camera or visibility. Drone operators intentionally also belong to their ground class.
const CATEGORY_KEYS := {KEY_I:"infantry",KEY_C:"armor",KEY_D:"drones",KEY_R:"artillery",KEY_H:"aviation",KEY_B:"dozers"}

func unit_in_category(unit: Dictionary, category: String) -> bool:
	match category:
		"infantry": return unit.get("kind","") == "rifle"
		"armor": return float(unit.get("armor",0.0)) > 0.0 and not unit.get("aircraft",false) and unit.get("drone_role","") == "" and not unit.has("artillery") and not unit.get("builder",false) and not unit.get("breacher",false) and not unit.get("miner",false) and not unit.get("cargo_truck",false) and unit.get("kind","") != "rifle" and not unit.get("structure",false)
		"drones": return forces.can_operate_drones(unit) or unit.get("drone_role","") != ""
		"artillery": return unit.has("artillery")
		"aviation": return unit.get("aircraft",false)
		"dozers": return unit.get("builder",false)
	return false

func select_category(category: String) -> void:
	if spectator_mode: return
	var chosen: Array[String] = []
	var filtered_group := false
	if category == "infantry":
		var current := selected_units()
		var in_sel: Array[String] = []
		for uid: String in current:
			var u: Dictionary = player_units().get(uid,{})
			if float(u.get("hp",0.0)) > 0.0 and unit_in_category(u,"infantry"): in_sel.append(uid)
		if not in_sel.is_empty() and in_sel.size() < current.size():
			chosen = in_sel
			filtered_group = true
	if not filtered_group:
		var pool: Array = site_units().values() if registry != null else player_snapshot()
		for unit: Dictionary in pool:
			if float(unit.get("hp",0.0)) > 0.0 and unit_in_category(unit,category): chosen.append(unit.id)
	production_view.cancel_placing()
	cancel_order()
	targeting_smoke = false
	box_from = null
	select_box.visible = false
	right_from = null
	right_ctrl = false
	_update_drag_preview(Vector2.ZERO)
	production_view.selected = ""
	# Preserve the lead if it belongs to the new category.
	var lead := selected_id if chosen.has(selected_id) else (chosen[0] if not chosen.is_empty() else "")
	selected_group.assign(chosen)
	selected_id = lead
	_sync_units(0.0)
	_notify(("%d infantry filtered from selection" % chosen.size()) if filtered_group else ("%d %s selected" % [chosen.size(),category] if not chosen.is_empty() else "No %s available" % category))

# Shift-click: toggle one unit in or out of the selection. The lead stays unless it is removed.
func toggle_unit(id: String) -> void:
	if id == "":
		return
	var current := selected_units()
	if current.has(id):
		current.erase(id)
	else:
		current.append(id)
	selected_group.assign(current)
	selected_id = current[0] if not current.is_empty() else ""
	if not current.is_empty():
		production_view.selected = ""
	_sync_units(0.0)

# Ctrl+n stores the selection, n recalls it, and n again within 0.4 s also centres the camera on it.
func set_control_group(number: int) -> void:
	var units := selected_units()
	if units.is_empty():
		return
	var message := ""
	if units.any(func(id): return forces.is_commander(id) or player_units().get(id,{}).has("commander")):
		message = _bind_commander(units) # A Commander in the group embeds and counts its kills.
	var stored: Array[String] = []
	var mine := player_units()
	for id in units:
		if mine.has(id): stored.append(id) # The embedded Commander is no longer a roster unit.
	control_groups[number] = stored
	_notify("Group %d: %d unit%s%s" % [number,stored.size(),"" if stored.size() == 1 else "s",message])

# Ctrl+G: bind the selected Commander to the selected units without using a number slot.
func bind_commander_selection() -> bool:
	var message := _bind_commander(selected_units())
	return message.begins_with(" · Commander")

func _bind_commander(units: Array) -> String:
	var error := forces.bind_commander(units)
	if error != "":
		_notify(error)
		return " · "+error
	_sync_units(0.0)
	return " · Commander bound"

func recall_control_group(number: int) -> bool:
	var alive: Array[String] = []
	var mine := player_units()
	for id: String in control_groups.get(number,[]):
		if mine.has(id):
			alive.append(id)
	control_groups[number] = alive
	if alive.is_empty():
		return false
	var again: bool = _group_tap.get("number",0) == number and Time.get_ticks_msec()-int(_group_tap.get("msec",0)) < 400
	_group_tap = {"number":number,"msec":Time.get_ticks_msec()}
	selected_group.assign(alive)
	selected_id = alive[0]
	production_view.selected = ""
	if again:
		var centre := Vector2.ZERO
		for id in alive:
			centre += mine[id].position
		focus = World.to_metres(centre/alive.size())
		_update_camera()
	_sync_units(0.0)
	return true

# Every friendly unit whose map position projects inside a screen rectangle.
func box_select(rect: Rect2, additive := false) -> Array[String]:
	var chosen: Array[String] = []
	for unit: Dictionary in player_snapshot():
		var world3 := _unit_ground(unit.position,flight_height(unit) if unit.kind == "large_drone" else 0.0)
		if not camera.is_position_behind(world3) and rect.has_point(camera.unproject_position(world3)):
			chosen.append(unit.id)
	if additive:
		var merged := selected_units()
		for id in chosen:
			if not merged.has(id):
				merged.append(id)
		chosen = merged
	selected_group = chosen
	selected_id = chosen[0] if not chosen.is_empty() else ""
	if not chosen.is_empty():
		production_view.selected = ""
	_sync_units(0.0)
	return chosen

# Hide the trees standing on a road piece, or beside it, so a road through a wood reads as a cutting. Render only.
var _tree_road_stamp := Vector2i(-1,-1)
func _clear_road_trees() -> void:
	var roads: Dictionary = forces.field.road_cells
	var stamp := Vector2i(Field.road_revision,roads.size())
	if stamp == _tree_road_stamp: return
	_tree_road_stamp = stamp
	var gone := Transform3D(Basis.from_scale(Vector3.ZERO),Vector3(0,-1000,0))
	for node: Node in get_children():
		if not node is MultiMeshInstance3D or not str(node.name).begins_with("Woods_"): continue
		var trees_here: MultiMesh = (node as MultiMeshInstance3D).multimesh
		for i in trees_here.instance_count:
			var at := trees_here.get_instance_transform(i).origin
			var key: Vector2i = Field.fine_key(World.from_metres(Vector2(at.x,at.z)))
			if [Vector2i.ZERO,Vector2i.LEFT,Vector2i.RIGHT,Vector2i.UP,Vector2i.DOWN].any(func(side: Vector2i) -> bool: return roads.has(key+side)):
				trees_here.set_instance_transform(i,gone)

# Nearest unit to a screen point, measured on screen so it works at any zoom.
func pick_unit(screen: Vector2) -> String:
	return _pick(screen,player_units().values()) # _pick only reads, so no deep snapshot copy.

# Observed enemy under a screen point, or "". visible_targets also lists blue's own buildings (tagged "owner").
func pick_enemy(screen: Vector2) -> String:
	return _pick(screen,forces.visible_targets().filter(func(t): return t.get("owner","") != "blue"))

# An enemy bunker under the cursor (its 15 m pad), as a "bunker:x,y" target id, else "".
func pick_enemy_bunker(screen: Vector2) -> String:
	var at: Variant = screen_to_theatre(screen)
	if at == null: return ""
	for cell: Vector2i in forces.field.structures:
		if forces.field.structures[cell] == "bunker" and forces.field.structure_position(cell).distance_to(at) <= 7.5/World.METRES_PER_UNIT \
				and forces.bunker_hostile(cell,player_side()):
			return Forces.bunker_id(cell)
	return ""

func _pick(screen: Vector2, roster: Array) -> String:
	var best := ""
	var best_distance := INF
	for unit: Dictionary in roster:
		# UAVs can be picked at their airborne model or their ground underlay.
		for lift: float in ([0.0,flight_height(unit)] if unit.kind == "large_drone" else [0.0]):
			var world3 := _unit_ground(unit.position,lift)
			if camera.is_position_behind(world3):
				continue
			var centre := camera.unproject_position(world3)
			var radius := _unit_visual_radius(unit)
			var reach := maxf(PICK_PIXELS,centre.distance_to(camera.unproject_position(world3+camera.global_basis.x*radius)))
			var distance := centre.distance_to(screen)
			if distance <= reach and distance < best_distance:
				best = unit.id
				best_distance = distance
	return best

func screen_position(theatre_point: Vector2) -> Vector2:
	return camera.unproject_position(ground(theatre_point))

# ---------------------------------------------------------------- simulation

# Run `step` for the current economy, or once per site in a fixed order, then return to the active one.
func _each_site(step: Callable, refresh := true) -> void:
	if registry == null:
		step.call(true)
		return
	var shown: String = registry.active
	var first := true
	for site: String in registry.records:
		if not registry.holds(site): continue # An enemy outpost: an empty record until it is taken.
		registry.activate(self,site)
		step.call(first)
		first = false
	registry.activate(self,shown)
	if refresh:
		registry.refresh_buildings()

# The site's first finished Logistics Center arrives with its own Cargo Trucks; a rebuilt one does not.
const FREE_CARGO_TRUCKS := 2
func _grant_logistics_trucks() -> void:
	var production: ProductionView.Production = production_view.production
	for building: Dictionary in production.buildings.values():
		if building.kind != "logistics_center" or production.free_trucks_granted or not production.operational(building.id):
			continue
		production.free_trucks_granted = true
		var door := ProductionView.Production.bay_point(building.kind,building.position)
		for i in FREE_CARGO_TRUCKS:
			var at: Vector2 = door+Vector2((i-0.5)*6.0,0.0)
			forces.add_controlled_product("cargo_truck",at if World.passable(at,"technical") else _free_spawn(at))

var _tick_workers := []
var _tick_side := ""
var _tick_has_build_queue := false

# One economy's work before units move: income, mining, trade, production and builders.
func _step_site(delta: float, first: bool) -> void:
	# The player's sites haul their materials; spectator games, like the enemy commander, stay instant.
	production_view.production.hauled = auto_haul and not spectator_mode
	if first:
		forces.hauling = auto_haul and not spectator_mode
		_clear_road_trees()
	if first or player_side() != _tick_side: # The two-site review fixture steps both factions' sites in one tick.
		_tick_side = player_side()
		_tick_workers = builder_workers()
		_tick_has_build_queue = player_units().values().any(func(u): return not u.get("build_queue",[]).is_empty())
	_apply_player_limits()
	if first or registry == null or not registry.shared_economy: # A shared economy accrues once a tick, at the hub.
		for vehicle in economy.advance_imports(delta,forces.raiding):
			forces.add_unit("armored_car",_free_spawn(Forces.ASSEMBLY_POINTS[1]))
			_notify("Armored car ready at the workshop")
		economy.step(delta,production_view.production)
		if registry != null and registry.shared_economy: economy.step_outposts(delta,registry.held_outposts(),production_view.production)
	mining.step(delta,forces,production_view.production,economy,player_side(),forces.home_site_id if registry != null else "",first)
	for deposit_id: String in (mining.captured if first else []):
		_notify("Gold deposit %s captured: Miners can work it" % deposit_id)
	for deposit_id: String in (mining.mined_out if first else []):
		var gone: Dictionary = mining.deposit_by_id(deposit_id)
		if gone.owner == player_side(): _notify("%s deposit %s is mined out" % [Mining.RESOURCE_NAMES[gone.get("resource","gold")].replace(" Ore",""),deposit_id])
	for message: String in diplomacy.step(delta,forces,economy,production_view.production):
		_notify(message)
	_grant_logistics_trucks()
	for done: Dictionary in production_view.production.step(delta,_tick_workers,economy):
		var bay: Vector2 = done.at if World.passable(done.at,"technical") else _free_spawn(done.at)
		var id := forces.add_controlled_product(done.product,bay)
		if id != "" and Forces.needs_slot(player_units()[id]) and forces.assign_home(id,done.building):
			player_units()[id].position = forces.pad_position(production_view.production.buildings[done.building],player_units()[id].home_slot)
		if id != "" and done.product == "miner":
			player_units()[id]["resource"] = Mining.resource_of_mine(done.get("kind","gold_mine")) # Mined by its Mine's resource.
		var kit: String = done.get("upgrade","")
		if id != "" and kit != "" and not forces.equip_kit(kit,id):
			push_error("Failed to equip %s on newly trained Infantry %s" % [forces.KITS[kit],id])
		if id != "":
			ProductionView.Production.Training.apply(player_units()[id],float(done.get("training",0.0)))
			_commander_unit_built(done.building,id)
		# New units leave the bay for the building's rally point. Miners go straight to work
		# unless the player has set a rally point for their Gold Mine.
		if id != "" and (done.rally_set or not (player_units()[id].get("miner",false) or player_units()[id].get("aircraft",false))): # Aircraft stay on the pad until sent.
			if not forces.submit_move(id,_rally_slot(done.rally,id)):
				forces.submit_move(id,done.rally)
			player_units()[id].erase("haul") # Rolling out to the rally point is not a player's order.
		if id == "":
			production_view.production.refund(done.building,done,economy)
			_notify("No room to deploy %s; refunded" % ProductionView.Data.PRODUCTS[done.product].name)
		else:
			_notify("%s ready: %s" % [ProductionView.Data.PRODUCTS[done.product].name,id])
	if _tick_has_build_queue:
		_advance_build_queues()
	if player_side() == "red":
		for building: Dictionary in production_view.production.buildings.values():
			if not forces._enemies.has(building.id): forces.add_enemy_structure(building)

func _commander_unit_built(building: String, id: String) -> void:
	if spectator_mode or (commander != null and "blue_name" in commander): commander.blue_unit_built(building,id)

func _trade_books() -> Dictionary:
	var books := {"":diplomacy}
	if registry != null:
		for site: String in registry.records: books[site] = registry.records[site].diplomacy
	return books

# The same economy's work after units have moved: training and Fuel.
func _settle_site(delta: float) -> void:
	for kit: String in forces.KITS:
		production_view.production.step_kit_training(kit,delta,forces)
	ProductionView.Production.Training.step_field(delta,forces,production_view.production)
	# Pump/refine Fuel, then charge each formation for moving or idle time.
	var tank: Dictionary = forces.site_fuel[registry.active] if registry != null else {}
	var red := player_side() == "red"
	var had_fuel: bool = not (tank.empty if registry != null else (forces.red_fuel_empty if red else forces.fuel_empty))
	var consumption: float = tank.seconds if registry != null else (forces.red_vehicle_fuel_seconds if red else forces.vehicle_fuel_seconds)
	var empty := not fuel.step(delta,production_view.production,economy,consumption)
	if registry != null:
		tank.empty = empty
		tank.seconds = 0.0
	elif red:
		forces.red_fuel_empty = empty
		forces.red_vehicle_fuel_seconds = 0.0
	else:
		forces.fuel_empty = empty
		forces.vehicle_fuel_seconds = 0.0
	forces.empty_fuel_speed = Fuel.EMPTY_SPEED
	if had_fuel and empty:
		_notify("Out of Fuel: vehicles move at half speed")

# One Commander per site and no Small ISR before UAV imports, for the player only. Not saved, so it is set
# before production steps: a loaded game then matches one that kept running.
func _apply_player_limits() -> void:
	var production: ProductionView.Production = production_view.production
	production.research = forces.research[player_side()]
	var site := forces.home_site_id
	production.commander_check = Callable() if spectator_mode else func(): return forces.commander_in_service(site)
	production.homed_aircraft = forces.homed_aircraft
	production.uav_import_locked = false # Small ISR builds from the start (user, 2026-12-09); the UAS Supplier only sells imports.

func _physics_process(delta: float) -> void:
	if frame_start_usec == 0:
		frame_start_usec = Time.get_ticks_usec()
	if duel_paused:
		if spectator_mode: commander.poll_pending(self)
		_sync_units(0.0)
		return
	if spectator_mode:
		delta *= duel_speed
	notice_time = maxf(0.0,notice_time-delta)
	if commander != null:
		if commander.result != "":
			_sync_units(0.0)
			return
		commander.advance(delta,self)
	if fronts_result() != "": # The fronts match is over: the banner stays and nothing moves.
		_sync_units(0.0)
		return
	site_delta += delta
	var site_step := site_delta >= 1.0/SITE_HZ-0.000001
	var site_elapsed := site_delta
	if site_step:
		site_delta = 0.0
		_each_site(func(first: bool): _step_site(site_elapsed,first))
	forces.pipe_network = production_view.production.oil
	forces.trade_books = _trade_books()
	forces.step(delta)
	if forces.bound_notice != "":
		_notify(forces.bound_notice)
		forces.bound_notice = ""
	if Map.enabled:
		# Discovery is authoritative state and advances even when no cosmetic frame
		# is drawn between physics ticks (headless runs or a rendering backlog).
		var oil = production_view.production.oil
		if oil.reservoirs.any(func(r): return not r.known):
			var points := revealer_points()
			oil.discover_points(points[0],points[1])
		if site_step:
			_step_capture_points(site_elapsed)
			_step_outposts(site_elapsed)
	if site_step: _each_site(func(_first: bool): _settle_site(site_elapsed),false)
	for kind: String in forces.destroyed_buildings:
		_notify("%s destroyed" % ProductionView.Data.BUILDINGS.get(kind,{}).get("name","Building"))
	for tid: String in forces.launched_trains:
		_notify("Train %s ready at station" % tid)
	for tid: String in forces.derailed_trains:
		_notify("Train %s derailed on broken track!" % tid)
	for lost: Dictionary in forces.destroyed_building_events:
		if lost.side == player_side():
			var lost_econ = registry.records[lost.home_site_id].economy if registry != null and registry.records.has(lost.home_site_id) else economy
			lost_econ.population = maxf(float(lost_econ.working_age_count()),lost_econ.population-float(lost.workers))
	# In the real loop the views update once per rendered frame (see _process): when physics falls behind it
	# runs several ticks per frame, and a full view update per tick made a slow battle slower.
	# A direct call (tests, scripted drivers) updates at once.
	if Engine.is_in_physics_frame():
		view_delta += delta
		if capture_dir != "" and spectator_mode and not _capture_done:
			_capture_accum += delta
	elif not sim_only:
		view_snap = true # Scripted drivers expect views exactly in place after the call.
		_sync_units(delta)
		view_snap = false

# The deferred view update for the physics ticks that ran since the last rendered frame: frames with no new
# tick only interpolate, and several ticks in one slow frame share one update (their time sums in view_delta).
# The next frame will likely run no tick: the fraction at this frame's start, plus this frame's time so far (its
# physics), plus the usual tail of a frame that skips the sync (its render), plus a fixed headroom stays short of one tick.
const VIEW_HEADROOM := 0.002 # s of slack for frame-time jitter
static func defers_view(fraction: float, elapsed: float, tail: float, hz: int) -> bool:
	return tail >= 0.0 and fraction+(elapsed+tail+VIEW_HEADROOM)*hz < 1.0

const VEHICLE_TURN_RATE := 4.0 # rad/s a vehicle hull is drawn turning

func _process(delta: float) -> void:
	# Per rendered frame, not per physics step: camera stays smooth and responsive while paused, at any battle speed.
	var typing := get_viewport().gui_get_focus_owner() is LineEdit
	var mods := Input.is_key_pressed(KEY_CTRL) or Input.is_key_pressed(KEY_ALT) or Input.is_key_pressed(KEY_META)
	if not typing and not mods:
		var yaw_dir := float(Input.is_physical_key_pressed(KEY_E))-float(Input.is_physical_key_pressed(KEY_Q))
		if yaw_dir != 0.0:
			rotate_camera(yaw_dir*YAW_RATE*delta)
		var pan := Vector2(float(Input.is_physical_key_pressed(KEY_D))-float(Input.is_physical_key_pressed(KEY_A)),float(Input.is_physical_key_pressed(KEY_S))-float(Input.is_physical_key_pressed(KEY_W)))
		if pan != Vector2.ZERO:
			if unit_view_id != "": exit_unit_view(false)
			focus += pan.rotated(-camera_yaw)*delta*maxf(altitude,45.0)*0.9
			_update_camera()
	# Frame timing for defers_view: a frame starts at its first physics tick, or here when it runs none.
	var now := Time.get_ticks_usec()
	var start := frame_start_usec if frame_start_usec != 0 else now
	frame_start_usec = 0
	if tail_from_usec != 0:
		var sample := minf((start-tail_from_usec)/1e6,0.1) # Clamp: one hitch (window drag, load) must not stop spreading for long.
		render_tail = sample if render_tail < 0.0 else lerpf(render_tail,sample,0.2)
	tail_from_usec = now
	if view_delta > 0.0:
		# Off-tick spreading: a frame that just ran a physics tick leaves the view/HUD update to the next frame when
		# that frame will likely run no tick; never by more than one frame. Meanwhile the views hold the last target
		# (t = 1), since the fraction restarts near 0 after a tick and would ease them backwards.
		if not view_deferred and defers_view(Engine.get_physics_interpolation_fraction(),(now-start)/1e6,render_tail,Engine.physics_ticks_per_second):
			view_deferred = true
			_interpolate_views(1.0)
			return
		view_deferred = false
		var elapsed := view_delta
		view_delta = 0.0
		_sync_units(elapsed)
		tail_from_usec = 0 # A syncing frame's render is heavier: keep it out of the no-sync tail.
	_interpolate_views()
	_sync_unit_view()
	if capture_dir != "" and spectator_mode:
		_step_duel_capture(delta)

func _is_combat_unit(u: Dictionary) -> bool:
	return not u.get("structure",false) and not u.get("builder",false) and not u.get("miner",false) and not u.get("cargo_truck",false) and u.kind != "delivery_truck"

func _update_capture_camera(delta: float) -> void:
	var blue_pos: Array[Vector2] = []
	var red_pos: Array[Vector2] = []
	var firing: Array[Vector2] = []
	for u: Dictionary in forces._units.values():
		if not _is_combat_unit(u): continue
		blue_pos.append(u.position)
		if float(u.get("cooldown",0.0)) > 0.0 or float(u.get("suppression",0.0)) > 0.05: firing.append(u.position)
	for u: Dictionary in forces._enemies.values():
		if not _is_combat_unit(u): continue
		red_pos.append(u.position)
		if float(u.get("cooldown",0.0)) > 0.0 or float(u.get("suppression",0.0)) > 0.05: firing.append(u.position)
	# Pick a tight active-firefight anchor and hold it smoothly so we see 3D units shooting up close.
	_cam_lock_time = maxf(0.0,_cam_lock_time-delta)
	var cur_u := focus/World.METRES_PER_UNIT
	var anchor := Vector2.ZERO
	var has_anchor := false
	if not firing.is_empty():
		# Prefer the hottest cluster near the current lock to avoid jarring cuts across the map.
		var best_score := -INF
		for p: Vector2 in firing:
			var nearby := 0.0
			for q: Vector2 in firing:
				if p.distance_to(q) <= 80.0: nearby += 1.0
			var dist_pen := (p.distance_to(_cam_focus_lock) if _cam_lock_time > 0.0 else p.distance_to(cur_u))*0.015
			var score := nearby-dist_pen
			if score > best_score:
				best_score = score
				anchor = p
				has_anchor = true
	if not has_anchor and not blue_pos.is_empty() and not red_pos.is_empty():
		var best_d := INF
		for bp: Vector2 in blue_pos:
			for rp: Vector2 in red_pos:
				var d := bp.distance_to(rp)
				if d < best_d:
					best_d = d
					anchor = (bp+rp)*0.5
					has_anchor = true
	if not has_anchor: return
	if _cam_lock_time <= 0.0 or anchor.distance_to(_cam_focus_lock) < 90.0:
		_cam_focus_lock = anchor if _cam_focus_lock == Vector2.ZERO else _cam_focus_lock.lerp(anchor,1.0-exp(-delta*1.8))
		_cam_lock_time = 3.5
	# Frame the local engagement cluster within ~75 map units (~310 m) of the firefight anchor.
	var cluster: Array[Vector2] = []
	for p: Vector2 in (firing if not firing.is_empty() else blue_pos+red_pos):
		if p.distance_to(_cam_focus_lock) <= 75.0: cluster.append(p)
	if cluster.is_empty(): cluster.append(_cam_focus_lock)
	var sum := Vector2.ZERO
	var lo := cluster[0]
	var hi := cluster[0]
	for p: Vector2 in cluster:
		sum += p
		lo = Vector2(minf(lo.x,p.x),minf(lo.y,p.y))
		hi = Vector2(maxf(hi.x,p.x),maxf(hi.y,p.y))
	var target_focus := World.to_metres(sum/float(cluster.size()))
	var span_m := World.to_metres(hi-lo).length()
	var target_alt := clampf(span_m*0.55+190.0,210.0,340.0)
	var k := 1.0-exp(-delta*1.6)
	focus = focus.lerp(target_focus,k)
	altitude = lerpf(altitude,target_alt,k)
	_update_camera()

func _duel_breakdown(roster: Dictionary) -> Dictionary:
	var counts := {}
	var total := 0
	var hp := 0.0
	for u: Dictionary in roster.values():
		if not _is_combat_unit(u): continue
		total += 1
		hp += float(u.get("hp",0.0))
		var key := str(u.get("variant","")) if str(u.get("variant","")) != "" else str(u.get("kind","unit"))
		counts[key] = int(counts.get(key,0))+1
	return {"count":total,"hp":snappedf(hp,0.1),"by_kind":counts}

func _write_duel_summary(ended_reason: String) -> void:
	if capture_dir == "" or commander == null: return
	var blue_live := _duel_breakdown(forces._units)
	var red_live := _duel_breakdown(forces._enemies)
	var outposts_out := {}
	if registry != null:
		for site: String in registry.outposts: outposts_out[site] = registry.outposts[site].owner
	var caps_out := {}
	for pt: Dictionary in capture_points.points: caps_out[str(pt.id)] = str(pt.owner)
	var clf_out := {}
	if commander.live_classifier != null:
		clf_out["window"] = commander.live_classifier.WINDOW
		clf_out["startup_error"] = commander.live_classifier.startup_error
		for side: String in ["blue","red"]:
			var st: Dictionary = commander.live_classifier.sides[side]
			clf_out[side] = {"identity":st.identity,"confidence":snappedf(float(st.confidence),0.001),
				"classified_decision":st.classified,"scored":st.scored,"correct_count":int(st.get("correct_count",0)),
				"history_len":st.history.size(),"message":st.message,"error":st.error}
	var res := fronts_result()
	if res == "": res = commander.result
	if res == "": res = ended_reason
	var summary := {
		"template":map_template,
		"start":str(map_options.get("start","start_1")),
		"sim_time_s":snappedf(commander.time(),0.1),
		"result":res,
		"ended_reason":ended_reason,
		"frames":_capture_frame,
		"capture_interval_s":capture_interval,
		"blue":{
			"model":str(commander.blue_provider.helper.get("model","")) if commander.blue_provider is LiveCommander.External else "",
			"decisions":commander.blue_decision,
			"spent_usd":snappedf(float(commander.blue_provider.spent),0.0001) if commander.blue_provider is LiveCommander.External else 0.0,
			"errors":commander.blue_provider.errors if commander.blue_provider is LiveCommander.External else 0,
			"last_error":commander.blue_provider.last_error if commander.blue_provider is LiveCommander.External else "",
			"annotation":commander.blue_annotation,
			"start_units":int(commander._start_counts.get("blue",0)),
			"start_hp":snappedf(float(commander._start_counts.get("blue_hp",0.0)),0.1),
			"end":blue_live,
		},
		"red":{
			"model":str(commander.provider.helper.get("model","")) if commander.provider is LiveCommander.External else "",
			"decisions":commander.decision,
			"spent_usd":snappedf(float(commander.provider.spent),0.0001) if commander.provider is LiveCommander.External else 0.0,
			"errors":commander.provider.errors if commander.provider is LiveCommander.External else 0,
			"last_error":commander.provider.last_error if commander.provider is LiveCommander.External else "",
			"annotation":commander.annotation,
			"start_units":int(commander._start_counts.get("red",0)),
			"start_hp":snappedf(float(commander._start_counts.get("red_hp",0.0)),0.1),
			"end":red_live,
		},
		"outposts":outposts_out,
		"capture_points":caps_out,
		"classifier":clf_out,
	}
	var f := FileAccess.open(capture_dir.path_join("summary.json"),FileAccess.WRITE)
	if f != null:
		f.store_string(JSON.stringify(summary,"\t"))
		f.close()

func _step_duel_capture(delta: float) -> void:
	if not _capture_done:
		_update_capture_camera(delta)
		var budget_hit := duel_paused and commander != null and commander.blue_provider is LiveCommander.External and ("budget limit:" in str(commander.provider.last_error) or "budget limit:" in str(commander.blue_provider.last_error))
		var fr := fronts_result()
		var ended := ""
		if fr != "": ended = fr
		elif commander != null and commander.result != "": ended = commander.result
		elif budget_hit: ended = "budget_limit"
		if ended != "":
			_capture_done = true
			_capture_ended_reason = ended
			_capture_end_frames = 15
			_write_duel_summary(ended)
	var take := (capture_frames and (_capture_frame == 0 or _capture_end_frames > 0 or (not _capture_done and _capture_accum >= capture_interval))) \
		or (not capture_frames and (_capture_frame == 0 or (not _capture_done and _capture_accum >= 10.0)))
	if take:
		var img := get_viewport().get_texture().get_image()
		if img != null:
			img.save_jpg(capture_dir.path_join("frame_%06d.jpg" % _capture_frame),0.88)
			_capture_frame += 1
		if capture_frames and _capture_accum >= capture_interval:
			_capture_accum = fmod(_capture_accum,capture_interval)
		elif not capture_frames and _capture_accum >= 10.0:
			_capture_accum = fmod(_capture_accum,10.0)
	if _capture_end_frames > 0:
		_capture_end_frames -= 1
		if _capture_end_frames == 0:
			_write_duel_summary(_capture_ended_reason)
			if auto_quit:
				if commander != null: commander.close()
				get_tree().quit(0)

# A free spot at a rally point: rings of RALLY_SPACING around it, clear of other units'
# positions and destinations, so units gathering there do not stack.
const RALLY_SPACING := 10.0
func _rally_slot(rally: Vector2, mover: String) -> Vector2:
	return rally_slot(rally,mover,player_units())

# The same for any roster: the fronts commander rallies Red's new units this way too, so neither side stacks on its point.
# mirror_x flips the rings east-west, so Red's slots mirror Blue's on the mirrored map (the first ring slot faces the enemy).
static func rally_slot(rally: Vector2, mover: String, roster: Dictionary, mirror_x := false) -> Vector2:
	var taken: Array = []
	for unit: Dictionary in roster.values():
		if unit.id == mover:
			continue
		taken.append(unit.position)
		if unit.destination != null:
			taken.append(unit.destination)
	for ring in 6:
		var count := maxi(1,ring*6)
		for k in count:
			var offset := Vector2.from_angle(TAU*k/count)*ring*RALLY_SPACING
			var point: Vector2 = rally+(Vector2(-offset.x,offset.y) if mirror_x else offset)
			if World.passable(point,"technical") and taken.all(func(p): return p.distance_to(point) >= RALLY_SPACING*0.8):
				return point
	return rally

func _free_spawn(origin: Vector2) -> Vector2:
	var units := player_snapshot()
	for row in 7:
		for column in 14:
			var point := origin+Vector2(column*34,row*31)
			var free := true
			for unit: Dictionary in units:
				if point.distance_to(unit.position) < 30:
					free = false
					break
			if free and World.passable(point,"technical") and forces.field.structures.get(forces.field.cell_at(point)) != "wall":
				return point
	return origin

func _check_contacts(delta: float) -> void:
	var minimap := hud.get_node_or_null("WorldMinimap")
	if spectator_mode or minimap == null: return
	if contact_alert.check(minimap.visible_enemy_positions(),delta) and notice_time <= 0.0: _notify("Enemy contact") # Never over another message; the flash always shows.

func _build_side_tabs() -> void:
	side_tabs.name = "SideTabs"
	side_tabs.theme = SteelTheme.build()
	hud.add_child(side_tabs)
	side_tabs.set_anchors_preset(Control.PRESET_TOP_RIGHT)
	side_tabs.offset_left = -SIDE_TILE_SIZE.x-12.0
	side_tabs.offset_right = -12.0
	side_tabs.offset_top = SIDE_TILE_TOP
	side_tabs.offset_bottom = SIDE_TILE_TOP
	side_tabs.add_theme_constant_override("separation",SIDE_TILE_GAP)
	side_tabs.mouse_filter = Control.MOUSE_FILTER_IGNORE
	var research_tab := Button.new()
	research_tab.name = "Research"
	_build_side_tile(research_tab,"Research",preload("res://assets/ui/side_tiles/research.png"))
	research_tab.pressed.connect(func(): production_view.open_research())
	contact_tab.name = "TroopsInContact"
	_build_side_tile(contact_tab,"Troops in contact",preload("res://assets/ui/side_tiles/contact.png"),true)
	contact_tab.pressed.connect(_jump_to_contact)
	shortage_tab.name = "ShortageAlerts"
	_build_side_tile(shortage_tab,"Shortage",preload("res://assets/ui/side_tiles/shortage.png"),true)
	shortage_tab.toggle_mode = true
	shortage_tab.toggled.connect(func(open): shortage_panel.visible = open)
	shortage_panel.theme = side_tabs.theme
	hud.add_child(shortage_panel)
	shortage_panel.set_anchors_preset(Control.PRESET_TOP_RIGHT)
	shortage_panel.offset_right = -SIDE_TILE_SIZE.x-18.0
	shortage_panel.offset_left = shortage_panel.offset_right-190.0
	shortage_panel.offset_top = side_tabs.offset_top + 2.0*(SIDE_TILE_SIZE.y+SIDE_TILE_GAP)
	shortage_panel.offset_bottom = shortage_panel.offset_top
	shortage_text.custom_minimum_size.x = 146.0
	shortage_text.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	shortage_text.add_theme_font_size_override("font_size",12)
	shortage_panel.add_child(shortage_text)
	shortage_panel.hide()

func _build_side_tile(button: Button, title: String, texture: Texture2D, alert := false) -> void:
	button.custom_minimum_size = SIDE_TILE_SIZE
	button.focus_mode = Control.FOCUS_NONE
	button.accessibility_name = title
	side_tabs.add_child(button)
	for state: String in ["normal","hover","pressed","disabled"]:
		var border := Color("#bd4a4d") if alert else Color("#647984")
		if state in ["hover","pressed"]: border = border.lightened(0.26)
		var frame := StyleBoxFlat.new()
		frame.bg_color = Color("#171e25") if state == "normal" else Color("#263139")
		frame.border_color = border
		frame.set_border_width_all(2)
		button.add_theme_stylebox_override(state,frame)
	var art := TextureRect.new()
	art.name = "Art"
	art.texture = texture
	art.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	art.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
	art.mouse_filter = Control.MOUSE_FILTER_IGNORE
	button.add_child(art)
	art.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	art.offset_left = 4.0
	art.offset_right = -4.0
	art.offset_top = 18.0
	art.offset_bottom = -4.0
	var caption := Label.new()
	caption.name = "Title"
	caption.text = title
	caption.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	caption.add_theme_font_size_override("font_size",11)
	caption.mouse_filter = Control.MOUSE_FILTER_IGNORE
	button.add_child(caption)
	caption.set_anchors_and_offsets_preset(Control.PRESET_TOP_WIDE)
	caption.offset_top = 3.0

func _troops_in_contact() -> Array:
	var clock: float = forces.combat_clock
	return player_units().values().filter(func(unit):
		return float(unit.hp) > 0.0 and not unit.get("structure",false) and (
			float(unit.get("active_fire_until",-INF)) > clock or float(unit.get("under_fire_until",-INF)) > clock
			or not unit.get("suppression_sources",[]).is_empty()))

func _jump_to_contact() -> void:
	var contacts := _troops_in_contact()
	if contacts.is_empty(): return
	var ids := contacts.map(func(unit): return unit.id)
	var unit: Dictionary = contacts[(ids.find(last_contact_unit)+1)%contacts.size()]
	last_contact_unit = unit.id
	var site := String(unit.get("home_site_id",""))
	if registry != null and registry.records.has(site) and registry.holds(site):
		registry.activate(self,site)
	if unit_view_id != "": exit_unit_view(false)
	production_view.cancel_placing()
	cancel_order()
	production_view.selected = ""
	select_unit(unit.id)
	focus = World.to_metres(unit.position)
	_update_camera()
	_sync_units(0.0)

func _sync_side_tabs() -> void:
	side_tabs.visible = not spectator_mode
	if spectator_mode:
		shortage_panel.hide()
		shortage_tab.set_pressed_no_signal(false)
		return
	var contacts := _troops_in_contact().size()
	contact_tab.tooltip_text = "No troops in contact" if contacts == 0 else "%d unit(s) in contact. Click to jump to the next unit." % contacts
	contact_tab.disabled = contacts == 0
	var shortages := PackedStringArray()
	if site_out_of_fuel(): shortages.append("Fuel exhausted")
	var low_ammo := 0
	var low_uas := 0
	for unit: Dictionary in player_units().values():
		if float(unit.hp) <= 0.0: continue
		if forces.low_ammo(unit): low_ammo += 1
		if unit.get("variant","") == "drone_infantry" and forces.drone_stock_count(unit,"uas_small_attack") <= 0:
			low_uas += 1
	if low_ammo > 0: shortages.append("%d low on ammunition" % low_ammo)
	if low_uas > 0: shortages.append("%d Drone Infantry lack FPV stock" % low_uas)
	shortage_tab.tooltip_text = "No active shortages" if shortages.is_empty() else "%d active shortage types" % shortages.size()
	shortage_text.text = "No active shortages" if shortages.is_empty() else "\n".join(shortages)

func _notify(message: String) -> void:
	notice = message
	notice_time = 6.0

# Bulldozer build queues (user, 2026-11-14): each Bulldozer keeps the ids of the sites it
# was given ("build_queue" in its unit record, so it is saved). It drives to the first;
# when that is finished, cancelled or destroyed, it moves on to the next. A move order
# keeps the queue (user, 2026-11-14): once the Bulldozer stops, it heads back to the next
# site. Explicit repair assignments replace the construction queue.
func queue_build(builder: String, site: String) -> int:
	var unit: Dictionary = player_units().get(builder,{})
	if unit.is_empty():
		return 0
	unit["repair_project"] = ""
	if not unit.has("build_queue"):
		unit["build_queue"] = []
	unit.build_queue.append(site)
	if unit.build_queue.size() == 1:
		send_builder(builder,all_buildings()[site].position)
	return unit.build_queue.size()

# Right-click an unfinished building with a Bulldozer selected: it goes (back) to work there. Ctrl queues it after
# the sites already ordered (user, 2026-11-26).
func build_at_screen(screen: Vector2, queued := false) -> bool:
	var site: String = production_view.pick(screen)
	var building: Dictionary = all_buildings().get(site,{})
	if pick_enemy(screen) not in ["",site]: return false # An enemy under the cursor is still an attack.
	if building.is_empty() or building.build_remaining <= 0.00000001: return false
	var allow_cache: bool = building.get("kind","") == "ammo_cache"
	var builders := selected_units().filter(func(id):
		var unit: Dictionary = player_units().get(id,{})
		return unit.get("builder",false) or (allow_cache and forces.has_method("can_build_ammo_cache") and forces.can_build_ammo_cache(unit)))
	if builders.is_empty(): return false
	for id: String in builders:
		var unit: Dictionary = player_units()[id]
		var queue: Array = unit.get("build_queue",[]) if queued else []
		unit["build_queue"] = queue
		if not queue.has(site): queue_build(id,site)
		if queue[0] == site: send_builder(id,building.position)
	_notify("%s: %s building it" % [ProductionView.Data.BUILDINGS[building.kind].name,", ".join(builders)])
	_sync_units(0.0)
	return true

# Drives a Bulldozer to a site, or, when the site itself cannot be reached (a Rare Earth Mine inside a
# mountain), to the nearest reachable point within build reach of it. Returns false if neither works.
func send_builder(builder: String, site: Vector2) -> bool:
	if forces.submit_move(builder,site):
		return true
	var from: Vector2 = player_units()[builder].position
	var reach: float = ProductionView.Production.BUILD_REACH
	var points: Array[Vector2] = []
	for radius: float in [reach*0.5,reach*0.8]:
		for k in 16:
			var point: Vector2 = site+Vector2.from_angle(TAU*k/16.0)*radius
			if World.passable(point,"technical"):
				points.append(point)
	points.sort_custom(func(a,b): return a.distance_to(from) < b.distance_to(from))
	for point in points:
		if forces.submit_move(builder,point):
			return true
	return false

# 1-based place of `site` in its Bulldozer's queue, 0 if no Bulldozer has it queued.
func build_order_of(site: String) -> int:
	for unit: Dictionary in player_units().values():
		var place: int = unit.get("build_queue",[]).find(site)
		if place >= 0:
			return place+1
	return 0

func _advance_build_queues() -> void:
	var production = production_view.production
	var every: Dictionary = all_buildings() # A queue may hold either site's construction.
	for unit: Dictionary in player_units().values():
		var queue: Array = unit.get("build_queue",[])
		if queue.is_empty():
			continue
		if forces.work_sites.has(unit.get("work_cell",Vector2i(-999,-999))):
			continue
		var moved_on := false
		var completed := {}
		while not queue.is_empty() and (not every.has(queue[0]) or every[queue[0]].build_remaining <= 0.00000001):
			if every.has(queue[0]): completed = every[queue[0]]
			queue.pop_front()
			moved_on = true
		var other_work: bool = not unit.get("pipe_queue",[]).is_empty() or unit.has("rail_site") or not unit.get("rail_queue",[]).is_empty() or unit.has("freight_order") or unit.has("breach_task")
		if queue.is_empty() and not completed.is_empty() and not other_work:
			# Leave the completed footprint through its front, preserving subsequent player orders.
			if unit.destination == null or unit.destination.distance_to(completed.position) <= 0.1:
				var front: Vector2 = ProductionView.Production.bay_point(completed.kind,completed.position)
				forces.submit_move(unit.id,front)
		if queue.is_empty() or not production.buildings.has(queue[0]): # The other site's step handles its own.
			continue
		var site: Vector2 = production.buildings[queue[0]].position
		if moved_on:
			send_builder(unit.id,site)
		elif unit.destination == null and unit.position.distance_to(site) > ProductionView.Production.BUILD_REACH:
			send_builder(unit.id,site)

func builder_positions() -> Array:
	return site_units().values().filter(func(u): return u.get("builder",false)).map(func(u): return u.position)

# Any friendly Bulldozer builds or repairs at either site (user, 2026-11-25); the site whose building it is
# steps the work, and the Bulldozer's home economy pays for a repair.
func builder_workers() -> Array:
	var workers := []
	for unit: Dictionary in player_units().values():
		var queue: Array = unit.get("build_queue",[])
		var is_cache_builder: bool = not queue.is_empty() and str(all_buildings().get(String(queue[0]),{}).get("kind","")) == "ammo_cache"
		if (not unit.get("builder",false) and not is_cache_builder) or unit.destination != null:
			continue
		if forces.work_sites.has(unit.get("work_cell",Vector2i(-999,-999))):
			continue
		var project: String = queue[0] if not queue.is_empty() else unit.get("repair_project","")
		if project != "":
			workers.append({"position":unit.position,"project":project,
				"economy":forces.site_economies.get(unit.get("home_site_id","")) if registry != null else null})
	return workers

# Smoke clouds and HE bursts from the simulation's shell effects (render-only, drawn in the projectile batches).
func _sync_shells() -> void:
	if not show_projectiles: return
	var effects: Array = forces.shell_effects.filter(func(e): return e.has("radius"))
	projectiles.shells(effects,func(at: Vector2, lift: float): return ground(at,lift),World.METRES_PER_UNIT)

func begin_smoke() -> void:
	if not player_units().get(selected_id,{}).has("artillery"):
		return
	targeting_smoke = true
	notify("Right-click a point within %d m for smoke · Esc cancels" % roundi(player_units()[selected_id].fire_range*World.METRES_PER_UNIT))

func smoke_at_screen(screen: Vector2) -> bool:
	targeting_smoke = false
	var target: Variant = screen_to_theatre(screen)
	if target == null:
		return false
	var error: String = forces.fire_smoke(selected_id,target)
	notify("Smoke on the way" if error == "" else error)
	_sync_units(0.0)
	return error == ""

func save_game(path := WorldSave.PATH) -> bool:
	var ok := WorldSave.save(self,path)
	_notify("Game saved" if ok else "Could not write the save")
	return ok

func load_game(path := WorldSave.PATH) -> bool:
	var error := WorldSave.load_into(self,path)
	if error != "":
		_notify("Load failed: "+error)
		return false
	contact_alert.seen.clear()
	_notify("Game loaded")
	return true

# Rebuild every unit view from the restored simulation state.
func refresh_after_load() -> void:
	production_view.production.research = forces.research[player_side()]
	projectiles.reset()
	rail_view.reset()
	_rebuild_geography()
	_rebuild_fog()
	forces.set_world_buildings(all_buildings())
	for views: Dictionary in [unit_nodes,enemy_nodes,neutral_nodes]:
		for id: String in views:
			_free_view(views[id])
		views.clear()
	for body: Array in bodies: body[0].queue_free()
	bodies.clear()
	_update_camera()
	_sync_units(0.0)
	rail_view.sync()

func scenario_state() -> Dictionary:
	return {"id":"two_site_map_dev","revision":MapStart.REVISION,"map_revision":Map.REVISION,"site":map_site_id,"template":map_template} if map_site_id != "" else {"id":"legacy"}

func scenario_error(value: Variant) -> String:
	if not value is Dictionary: return "Save has no scenario definition"
	if value.get("id","") == "legacy":
		return "" if value.get("site","") == "" and value.get("template","") == "" else "Invalid legacy scenario"
	if value.get("id","") != "two_site_map_dev" or value.get("revision",-1) != MapStart.REVISION:
		return "Unsupported map scenario or revision"
	if value.get("map_revision","") != Map.REVISION: return "Unsupported map definition revision"
	return MapStart.error(str(value.get("site","")),str(value.get("template","")))

func restore_scenario(value: Dictionary) -> void:
	map_site_id = str(value.get("site",""))
	map_template = str(value.get("template",""))
	if registry != null or MapStart.paired(map_template): production_view.reset()
	if registry != null:
		# Leaving a pair: keep one site's objects as the single economy the load then overwrites.
		Registry.detach(self)
		registry = null
	Map.configure(value.id == "two_site_map_dev",map_template in ["fronts","ridge_pass"],"ridge_pass" if map_template == "ridge_pass" else "")
	Field.terrain_at(Vector2.ZERO) # Reset definition-dependent road caches before restoring saved roads.
	forces.field.warm_vehicle_solids()
	forces.controlled_side = player_side()
	forces.home_site_id = map_site_id
	diplomacy.side = player_side()
	forces.set_drone_economy(economy)
	forces.red_drone_economy = economy if player_side() == "red" else null
	if MapStart.paired(map_template):
		registry = Registry.blank(self,player_side(),map_template)
	if map_template in ["fronts","ridge_pass"]:
		MapStart.register_main_roads()
	else:
		Field.main_roads.clear()
		Field.paved_cells.clear()
	capture_points.reset(value.id == "two_site_map_dev")

func _build_geography() -> void:
	var before := get_children()
	_build_map_symbols()
	_build_deposits()
	_build_scenery()
	forces.field.set_rock_obstacles(Scenery.rock_footprints(self))
	for node: Node in get_children():
		if node not in before: geography_nodes.append(node)
	geography_scenario = scenario_state()

func _rebuild_geography() -> void:
	if geography_scenario == scenario_state() and deposit_labels.keys() == mining.deposits.map(func(d): return d.id): return
	for node: Node in geography_nodes:
		if is_instance_valid(node):
			remove_child(node)
			node.queue_free()
	geography_nodes.clear()
	map_symbols.clear()
	deposit_labels.clear()
	tree_layers.clear()
	tree_spots.clear()
	buildings.clear()
	map_view = null
	terrain.visible = not Map.enabled
	_build_geography()
	var minimap := hud.get_node_or_null("WorldMinimap")
	if minimap != null: minimap._bake_terrain_texture()

func _rebuild_fog() -> void:
	var enabled := fog_enabled
	remove_child(fog)
	fog.queue_free()
	fog = Fog.new()
	fog.pixels_per_meter = FOG_PIXELS_PER_METRE
	fog.origin_m = World.to_metres(World.BOUNDS.position)
	fog.size_px = Vector2i((World.to_metres(World.BOUNDS.size)*FOG_PIXELS_PER_METRE).ceil())
	fog.max_alpha = 0.45 # ACES darkens shadows; keep known ground readable.
	fog.fog_outside = false
	add_child(fog)
	set_fog(enabled)

func notify(message: String) -> void:
	_notify(message)

# F6: re-read the balance workbook. New orders and newly produced units use the
# new numbers; units already on the map keep the stats they were built with.
func reload_balance() -> bool:
	var ok: bool = Balance.load_workbook()
	_print_balance()
	_notify(Balance.summary()+" (details in the Output log)" if ok or not Balance.loaded else "Workbook unreadable (open in Excel?): previous values kept")
	production_view.refresh()
	return ok

func _print_balance() -> void:
	print(Balance.summary())
	for line in Balance.changes:
		print("  changed: ",line)
	for line in Balance.warnings:
		print("  warning: ",line)
	for line in Balance.not_in_game:
		print("  not in the game yet: ",line)

func _refresh() -> void:
	_sync_side_tabs()
	follow_selection()
	var cmd_text: String = "Map development scenario: one active site · %s / %s" % [map_site_id.replace("_"," ").capitalize(),map_template] if Map.enabled else ""
	if registry != null:
		cmd_text = "Map development scenario: two prepared sites · Stock and orders: %s · Tab switches site" % registry.active.replace("_"," ").capitalize()
		if not registry.outposts.is_empty(): cmd_text = "%s · viewing %s · Tab switches location\n%s" % ["Ridge Pass" if map_template == "ridge_pass" else "Fronts",registry.active.replace("_"," ").capitalize(),_fronts_status()]
	if hud.has_node("ArmoredRaid"): hud.get_node("ArmoredRaid").disabled = Map.enabled
	if commander != null:
		var description: Dictionary = commander.provider.describe()
		var profile: Dictionary = description.personality
		var provider_name := "SCRIPTED"
		if commander.provider is LiveCommander.External:
			provider_name = "EXTERNAL %s %s" % [description.helper.backend,description.helper.model]
		var fronts: bool = registry != null and not registry.outposts.is_empty()
		var clock := "%02d:%02d" % [int(commander.time())/60,int(commander.time())%60]
		var red_line := "RED: %s | %s / %s | %s%s" % [provider_name,str(profile.get("focus","drones")).capitalize(),str(profile.name).capitalize(),
			clock if fronts else clock+" / 20:00",
			" | "+commander.result if commander.result != "" else ("" if fronts else " | Destroy red Construction Center")]
		cmd_text = cmd_text+"\n"+red_line if fronts else red_line
		if spectator_mode:
			var bp = commander.blue_provider
			duel_pause.text = "Resume" if duel_paused else "Pause"
			if bp is LiveCommander.External:
				cmd_text = "SPECTATOR | %s | %s | %s\nBLUE: %s %s | decisions %d | $%.4f | %s\nRED: %s %s | decisions %d | $%.4f | %s" % [
					clock if fronts else clock+" / 20:00","PAUSED" if duel_paused else str(duel_speed)+"x",
					commander.result if commander.result != "" else ("Hold ridge center · destroy enemy base" if map_template == "ridge_pass" else ("Take both enemy outposts" if fronts else "Destroy opposing Construction Center")),
					"LOCAL CLASSIFIER", "",commander.blue_decision,bp.spent,
					bp.last_error.get_slice(": {",0) if bp.last_error != "" else ("thinking" if not commander.blue_request.is_empty() else "ready"),
					"LOCAL CLASSIFIER", "",commander.decision,commander.provider.spent,
					commander.provider.last_error.get_slice(": {",0) if commander.provider.last_error != "" else ("thinking" if not commander._request.is_empty() else "ready")]
			else:
				cmd_text = "SPECTATOR | %s | %s | %s\nBLUE: SCRIPTED (%s) | decisions %d\nRED: SCRIPTED (%s) | decisions %d" % [
					clock,"PAUSED" if duel_paused else str(duel_speed)+"x",
					commander.result if commander.result != "" else "Take both enemy outposts",
					commander.blue_name,commander.blue_decision,commander.fronts_name,commander.decision]
	if commander_label.text != cmd_text: commander_label.text = cmd_text # Built once: each write reshapes the label.
	_update_commander_cards()
	var rates := _resource_rates()
	var treasury_text := "[color=#f2d16b]Gold %d[/color]    Steel %d    [color=%s]Fuel %d%s[/color]\n[font_size=11][color=#aeb8b0]Gold +%.1f/min    ·    Fuel +%.0f / −%.1f per min[/color][/font_size]" % [
		floori(economy.gold),economy.stockpiles.get("steel",0),"#ff8270" if site_out_of_fuel() else "#e5e8df",
		economy.stockpiles.get("fuel",0)," EMPTY" if site_out_of_fuel() else "",rates.gold,rates.supply,rates.burn]
	_update_population(rates)
	var stock: Dictionary = economy.stockpiles
	var drones := 0
	for key: String in stock:
		if key.begins_with("uas_"):
			drones += int(stock[key])
	var dozers := player_bulldozers()
	dozer_button.text = "Bulldozers (%d)  ▸" % dozers.size()
	dozer_button.disabled = dozers.is_empty()
	dozer_button.visible = not spectator_mode
	fog_button.disabled = spectator_mode
	var help_text := "Space pause/resume · Wheel zoom · WASD / middle-drag pan · Ctrl+middle-drag tilt · Minimap navigate" if spectator_mode else "Click/drag select · Right-click move/target · M T F C orders · Hold Shift ranges · Wheel zoom · Middle-drag pan · Ctrl+middle-drag tilt · F6 balance"
	if controls_help.text != help_text:
		controls_help.text = help_text
		status.tooltip_text = help_text.replace(" · ","\n")+"\nSelect all at this site: Ctrl+I Infantry · C Armor · D Drones · R Artillery · H Aviation · B Dozers"
	_update_hover()
	if not stock_labels.is_empty():
		stock_labels.steel.text = str(int(stock.get("steel",0)))
		stock_labels.chips.text = str(int(stock.get("semiconductor_chips",0)))
		stock_labels.munitions.text = str(int(stock.get("advanced_munitions",0)))
		stock_labels.drones.text = str(drones)
		stock_labels.ammo_bullets.text = str(int(stock.get("ammo_bullets",0)))
		stock_labels.ammo_shells.text = str(int(stock.get("ammo_shells",0)))
		stock_labels.ammo_rockets.text = str(int(stock.get("ammo_rockets",0)))
		for count: Label in stock_labels.values():
			var number_size := 13 if count.text.length() <= 5 else 10
			if count.get_theme_font_size("font_size") != number_size:
				count.add_theme_font_size_override("font_size",number_size)
	var scale_text := "%d m" % roundi(altitude) if altitude < 1000 else "%.1f km" % (altitude/1000.0)
	var selection := "Nothing selected"
	var unit: Dictionary = player_units().get(selected_id,{})
	if not unit.is_empty():
		var where := World.locate(unit.position)
		selection = "%s · %s · %d/%d · %s district%s" % [unit.id,ProductionView.Data.PRODUCTS.get(unit.get("variant",""),{}).get("name",unit.kind.replace("_"," ")),alive_members(unit),unit.get("members",MEMBERS.get(unit.kind,1)),
			Atlas.NAMES.get(where.get("district",""),"?"),"  ·  moving" if unit.destination != null else ""]
		selection += "  ·  " + (aircraft_status(unit) if unit.get("aircraft",false) else combat_status(unit))
		if forces.has_method("ammo_summary"):
			var ammo_note: String = forces.ammo_summary(unit)
			if ammo_note != "":
				selection += "  ·  " + ammo_note
		if unit.has("artillery"):
			selection += "  ·  "+forces.gun_status(unit)
			selection += "  ·  %s" % ("HE reloading %ds" % ceili(unit.reload) if unit.reload > 0.000001 else ("HE on observed targets" if unit.destination == null else "must stop to fire"))
		if unit.has("focus"):
			selection += "  ·  target %s" % unit.focus
		if forces.transport_capacity(unit) > 0:
			var ids: Array = unit.get("cargo",[]).map(func(p): return p.id)
			selection += "  ·  carrying %d/%d%s" % [forces.transport_load(unit),forces.transport_capacity(unit),(" (" + ", ".join(ids) + ")") if not ids.is_empty() else ""]
		if unit.has("retro"):
			selection += "  ·  falling back"
		if unit.has("smoke_used") and forces.smoke_left(unit) == 0:
			selection += "  ·  no smoke (stop at its %s)" % smoke_maker_name(unit)
		if unit.has("suppress_at"):
			selection += "  ·  suppressing an area"
		if unit.has("breach_task"):
			selection += "  ·  %s %ds" % [{"river":"bridging river","trench":"bridging trench","mine":"clearing mines"}[unit.breach_task.type],ceili(unit.breach_task.remaining)]
		elif unit.get("breacher",false):
			selection += "  ·  Breach (B) or right-click a river, trench or minefield"
		if unit.has("capture"):
			var deposit: Dictionary = mining.deposit_by_id(unit.capture)
			selection += "  ·  capturing deposit %s %d%%" % [unit.capture,roundi(deposit.get("capture",0.0)/Mining.CAPTURE_SECONDS*100.0)]
		if unit.get("cargo_truck",false):
			var freight: Dictionary = unit.get("freight",{})
			var cars: float = Forces.Rail.freight_boxcars(freight,true)
			selection += "  ·  cargo %.2f/%.0f cars (%s)" % [cars,Forces.Rail.cargo_truck_boxcars(),Forces.Rail.freight_summary(freight)]
			if unit.has("freight_order"):
				var fo: Dictionary = unit.freight_order
				var phase := String(fo.get("phase",""))
				if phase == "load": selection += " · loading %ds" % ceili(float(fo.get("timer",0.0)))
				elif phase == "unload": selection += " · unloading %ds" % ceili(float(fo.get("timer",0.0)))
				elif phase == "move_load": selection += " · to pickup"
				elif phase == "move_unload": selection += " · to deliver"
		var traffic_note: String = forces.traffic_status(unit)
		if traffic_note != "":
			selection += " · " + traffic_note
		var count := selected_units().size()
		if count > 1:
			selection = "%d units selected" % count if production_view.mode() == "group" else "%d units selected  ·  lead %s" % [count,selection]
	elif production_view.selected != "":
		selection = "%s selected" % production_view.selected
	elif production_view.work_selected():
		selection = "%s selected" % production_view.work_name(production_view.work_nodes[production_view.selected_work].kind)
	elif production_view.train_selected():
		var tr: Dictionary = forces.rail.trains.get(production_view.selected_train,{})
		var u_count: int = tr.get("passengers",[]).size()
		selection = "Train %s · %d/%d HP · %.2f/20 cars (%d unit%s)" % [
			production_view.selected_train,roundi(float(tr.get("hp",0.0))),roundi(float(tr.get("max_hp",0.0))),
			Forces.Rail.train_used_boxcars(tr),u_count,"" if u_count == 1 else "s"]
	elif production_view.rail_selected():
		selection = "Rail section %s selected" % production_view.selected_rail
	var carried := 0
	for carrier: Dictionary in player_units().values(): carried += carrier.get("cargo",[]).size()
	status.text = "%s  |  Camera %s  |  %d units%s%s" % [selection,scale_text,player_units().size(),"" if carried == 0 else " (+%d carried)" % carried,
		"  |  "+notice if notice_time > 0 else ""]
	if spectator_mode:
		status.text = "Watching | Camera %s | Blue %d formations / Red %d formations | Commanders control armies" % [scale_text,commander._red_units("blue").size(),commander._red_units().size()]
		treasury_text = "BLUE Gold %d · Fuel %d  |  RED Gold %d · Fuel %d" % [floori(economy.gold),economy.stockpiles.get("fuel",0),floori(commander.red_economy.gold),commander.red_economy.stockpiles.get("fuel",0)]
	# One write, only on change: setting a RichTextLabel re-parses its BBCode (spectators used to pay twice per beat).
	if treasury.text != treasury_text: treasury.text = treasury_text
	title_label.tooltip_text += "\n"+status.text+"\n"+status.tooltip_text
	HUDControls.refresh(self)

# ---------------------------------------------------------------- input

# A selection drag that started on the map finishes here, before the HUD, so
# releasing over the command bar still completes it.
func _input(event: InputEvent) -> void:
	if event is InputEventKey and (event.keycode == KEY_SHIFT or event.physical_keycode == KEY_SHIFT):
		ranges_held = event.pressed
		if range_rings != null: range_rings.sync(ranges_held)
	if spectator_mode: return
	if registry != null and event is InputEventKey and event.keycode == KEY_TAB and not event.ctrl_pressed and not event.alt_pressed:
		if event.pressed and not event.echo: switch_site()
		get_viewport().set_input_as_handled()
		return
	if search_from != null and event is InputEventMouseButton and event.button_index == MOUSE_BUTTON_LEFT and not event.pressed:
		finish_search(event.position)
		get_viewport().set_input_as_handled()
		return
	if search_from != null and event is InputEventMouseMotion:
		var point: Variant = screen_to_theatre(event.position)
		if point != null: search_to = point
		if battlefield_feedback != null: battlefield_feedback.sync()
	if event is InputEventMouseButton and event.button_index == MOUSE_BUTTON_LEFT and not event.pressed and production_view.drag_line:
		production_view.finish_drag(event.position)
		return
	if commander != null: commander.record_input(event)
	if box_from == null:
		return
	if event is InputEventMouseButton and event.button_index == MOUSE_BUTTON_LEFT and not event.pressed:
		var rect := Rect2(box_from,Vector2.ZERO).expand(event.position)
		box_from = null
		select_box.visible = false
		if rect.size.length() > BOX_PIXELS:
			var chosen := box_select(rect,event.shift_pressed)
			if chosen.size() > 1:
				_notify("%d units selected" % chosen.size())
		elif event.shift_pressed:
			toggle_unit(pick_unit(event.position))
		else:
			_click_select(event.position)
			follow_selection()
			_sync_units(0.0)
		get_viewport().set_input_as_handled()
	elif event is InputEventMouseMotion:
		var rect := Rect2(box_from,Vector2.ZERO).expand(event.position)
		select_box.visible = rect.size.length() > BOX_PIXELS
		select_box.position = rect.position
		select_box.size = rect.size

# A plain click: a unit, else a building, else a defensive work. Over a defensive work a unit's wide click area
# does not count (an engineer standing by would swallow every click): only a click on its figures or symbol does.
func _click_select(screen: Vector2) -> void:
	var work: Variant = production_view.pick_work(screen)
	var unit := pick_unit(screen)
	if work != null:
		# pick_unit returns the nearest formation centre, so look for the figure actually under the cursor.
		unit = ""
		var best := PICK_PIXELS*0.5 # Tighter than usual: the click must be on the figure, not just near it.
		for id: String in player_units():
			if not unit_nodes.has(id): continue
			# A bunker's soldiers can only be clicked once its roof is off.
			var roofed: bool = production_view.bunker_of(player_units()[id]) == work and not (production_view.work_selected() and production_view.selected_work == work)
			var distance := _figure_distance(unit_nodes[id],screen,roofed)
			if distance <= best:
				unit = id
				best = distance
	select_unit(unit)
	var train: String = rail_view.pick_train(screen) if selected_id == "" else ""
	var building: String = production_view.pick(screen) if selected_id == "" and train == "" else ""
	if building != "" and work != null and not _on_building_ground(building,screen): building = ""
	production_view.selected_train = train
	production_view.selected = building
	production_view.selected_work = work if selected_id == "" and building == "" and train == "" else null
	production_view.selected_rail = rail_view.pick_section(screen) if selected_id == "" and building == "" and work == null and train == "" else ""

# Screen distance from the cursor to the nearest drawn figure (unless hidden under a roof) or visible symbol.
func _figure_distance(view: Dictionary, screen: Vector2, roofed: bool) -> float:
	var points: Array[Vector3] = []
	if view.symbol.visible and view.symbol.modulate.a > 0.1: points.append(view.symbol.global_position)
	if view.group.visible and not roofed:
		for member: Node3D in view.members:
			if member.visible: points.append(member.global_position+Vector3.UP)
	var nearest := INF
	for point in points:
		if not camera.is_position_behind(point): nearest = minf(nearest,camera.unproject_position(point).distance_to(screen))
	return nearest

func _on_building_ground(id: String, screen: Vector2) -> bool:
	var point: Variant = screen_to_theatre(screen)
	if point == null: return false
	var building: Dictionary = all_buildings()[id]
	if building.kind == "rail_station":
		return forces.rail.station_rect(building.position,building.get("axis",Vector2i.DOWN)).has_point(point)
	var offset: Vector2 = (World.to_metres(point)-World.to_metres(building.position)).abs()
	var half: Vector2 = ProductionView.Data.footprint_m(building.kind,building.get("axis",Vector2i.DOWN))*0.5
	return offset.x <= half.x and offset.y <= half.y

# A left press whose release never arrived must not turn a later release into a box selection.
func clear_box_select() -> void:
	box_from = null
	if select_box != null: select_box.visible = false

func _notification(what: int) -> void:
	if what == NOTIFICATION_WM_WINDOW_FOCUS_OUT:
		clear_box_select()
		ranges_held = false
		if range_rings != null: range_rings.sync(false)

func site_out_of_fuel() -> bool:
	return forces.site_fuel[registry.active].empty if registry != null else forces.fuel_empty

func _step_capture_points(delta: float) -> void:
	var economies := {}
	var productions := {}
	if registry != null:
		for site: String in registry.records:
			economies[site] = registry.records[site].economy
			productions[site] = registry.records[site].production
	elif map_site_id != "":
		economies[map_site_id] = economy
		productions[map_site_id] = production_view.production
	if map_template == "ridge_pass" and commander != null:
		economies["red_hub"] = commander.red_economy
		productions["red_hub"] = commander.red_production
	capture_points.step(delta,forces,economies,productions,map_site_id)
	for event: Dictionary in capture_points.captured_events:
		var taker: String = event.site.replace("_"," ").capitalize() if event.site != "" else event.owner.capitalize()
		_notify("%s captured %s" % [taker,event.id.replace("_"," ")])

# Fronts start (slice 3a): forward outposts are taken by standing in them; holding both enemy ones wins.
func _step_outposts(delta: float) -> void:
	if registry == null or registry.outposts.is_empty(): return
	for site: String in OutpostCapture.step(delta,forces,registry.outposts):
		MapStart.flip_outpost(self,site)
		registry.outposts[site]["taken_on"] = diplomacy.date_text()
		var name: String = site.replace("_"," ").capitalize()
		if registry.outposts[site].owner == player_side(): _notify("%s outpost taken" % name)
		else:
			var left: Array = _own_outposts().filter(func(id): return registry.outposts[id].owner == player_side())
			_notify("%s outpost lost: enemy infantry held it %ds with none of yours there%s" % [name,int(OutpostCapture.CAPTURE_SECONDS),
				" · lose %s too and you are defeated" % _outpost_name(left[0]) if left.size() == 1 and map_template != "ridge_pass" else ""])
	var result := fronts_result()
	if result != "": _notify(_result_text(result))

func _own_outposts() -> Array:
	return registry.outposts.keys().filter(func(id): return id.begins_with(player_side()+"_"))

func _outpost_name(id: String) -> String:
	return id.replace("_"," ").capitalize()

# Why the match ended (user playtest, 2026-12-09): which outposts changed hands, when, and how an outpost falls.
func _result_text(result: String) -> String:
	if map_template == "ridge_pass":
		return "VICTORY: enemy Construction Center destroyed" if result == "victory" else "DEFEAT: your Construction Center was destroyed"
	var ids: Array = registry.outposts.keys().filter(func(id): return not id.begins_with(player_side()+"_")) if result == "victory" else _own_outposts()
	var when: Array = ids.map(func(id): return "%s %s" % [_outpost_name(id),registry.outposts[id].get("taken_on","")])
	if result == "victory": return "VICTORY: both enemy outposts are yours (%s)" % ", ".join(when)
	return "DEFEAT: the enemy took both your outposts (%s).\nAn outpost falls after %ds of enemy infantry inside it with none of your infantry or combat vehicles there." % [", ".join(when),int(OutpostCapture.CAPTURE_SECONDS)]

func fronts_result() -> String:
	if map_template == "ridge_pass" and registry != null:
		var alive: bool = registry.records["blue_hub"].production.buildings.values().any(func(b): return b.kind == "construction_center" and b.hp > 0.0)
		var enemy_alive: bool = forces._enemies.values().any(func(b):
			return b.get("structure",false) and b.kind == "construction_center" and b.get("home_site_id","") == "red_hub" and b.hp > 0.0)
		return "defeat" if not alive else ("victory" if not enemy_alive else "")
	return OutpostCapture.result(registry.outposts,player_side()) if registry != null and not registry.outposts.is_empty() else ""

func _fronts_status() -> String:
	var result := fronts_result()
	if result != "": return _result_text(result)
	if map_template == "ridge_pass": return "Ridge Pass · Hold the central objective for Gold and Population · Destroy enemy Construction Center to win"
	var side := player_side()
	var parts := []
	for site: String in registry.outposts:
		var outpost: Dictionary = registry.outposts[site]
		var label: String = site.replace("_"," ").capitalize()+(" (yours)" if outpost.owner == side else " (enemy)")
		if float(outpost.progress) > 0.0: label += " %s %ds" % ["losing" if outpost.owner == side else "taking",ceili(OutpostCapture.CAPTURE_SECONDS-float(outpost.progress))]
		parts.append(label)
	return "Outposts: "+" · ".join(parts)+" · Take both enemy outposts"

func _resource_rates() -> Dictionary:
	var shared: bool = registry != null and registry.shared_economy
	var held: int = registry.held_outposts() if shared else 0
	var rates := {"gold":economy.income_per_minute+held*economy.outpost_gold_rate(),
		"population":held*float(ProductionView.Data.SETTINGS.get("outpost_population",10.0)),
		"steel":0.0,"supply":0.0,"burn":0.0}
	var sites: Array = registry.records.keys() if shared else [registry.active if registry != null else map_site_id]
	for site: String in sites:
		if shared and not registry.holds(site): continue
		var p = registry.records[site].production if shared else production_view.production
		var tank = registry.records[site].fuel if shared else fuel
		var trade = registry.records[site].diplomacy if shared else diplomacy
		var capture: Dictionary = capture_points.site_rates(site,p)
		rates.gold += mining.baseline_rate(p)*60.0+capture.gold_per_min
		rates.population += capture.population_per_min
		rates.supply += Fuel.production_per_minute(p)
		rates.burn += tank.burn_rate*60.0+trade.standing_quantity("export","fuel")*60.0/Diplomacy.MONTH_SECONDS
		for mill: Dictionary in p.buildings.values():
			if mill.kind != Mining.STEEL_MILL or not p.operational(mill.id): continue
			if mill.get("ore",0.0) < Mining.ORE_PER_STEEL-0.000001: continue
			if p.hauled and Mining.Hauling.output(mill) >= Mining.Hauling.output_cap(): continue
			rates.steel += 60.0*ProductionView.Production.staff_speed(mill)/Mining.STEEL_SECONDS
	return rates

func _update_population(rates := {}) -> void:
	if rates.is_empty(): rates = _resource_rates()
	title_label.text = "SPECTATOR" if spectator_mode else "SKIRMISH" if OS.has_feature("commercial") else "MAP DEVELOPMENT" if Map.enabled else "THEATRE  ·  %s" % diplomacy.date_text()
	title_label.tooltip_text = "Game clock: one minute is one month. Standing imports and exports place one shipment a month."
	title_label.mouse_filter = Control.MOUSE_FILTER_STOP
	hud.get_node("PopulationReadout").visible = not spectator_mode
	treasury.visible = spectator_mode
	var base_rate := float(ProductionView.Data.SETTINGS.get("population_growth",20.0))
	var growth: float = base_rate*(2.0 if economy.subsidize_remaining > economy.TIMER_EPSILON else 1.0)+rates.population
	var sub_note := "  ·  Birthrate 2x (%ds)" % ceili(economy.subsidize_remaining) if economy.subsidize_remaining > economy.TIMER_EPSILON else ""
	population_label.text = "Population %d (+%.0f/min)  ·  Working-Age %d (+%.0f/min)%s" % [
		floori(economy.population+0.000001),growth,economy.working_age_count(),growth*0.5,sub_note]
	population_label.tooltip_text = population_label.text
	var amounts := [str(floori(economy.gold)),str(economy.stockpiles.get("steel",0)),
		"EMPTY" if site_out_of_fuel() else str(economy.stockpiles.get("fuel",0)),
		"%d  /  %d%s" % [floori(economy.population+0.000001),economy.working_age_count()," ×2" if sub_note != "" else ""]]
	var changes := [rates.gold,rates.steel,rates.supply-rates.burn,growth]
	for i in counters.size():
		counters[i].visible = not spectator_mode
		counters[i].text = amounts[i]
		counters[i].tooltip_text = population_label.text if i == 3 else ["Gold","Steel","Fuel"][i]+"\n"+treasury.get_parsed_text()
		var change: float = snappedf(changes[i],0.1)
		rate_labels[i].text = ("+" if change > 0 else "")+String.num(change,1)+"/min"
		rate_labels[i].modulate = Color("#89e6be") if change > 0 else (Color("#ff9485") if change < 0 else Color("#b7c3c9"))
	counters[1].tooltip_text = "Steel · active mill output per minute before hauling"
	counters[2].modulate = Color("#ff8270") if site_out_of_fuel() else Color.WHITE

func _unhandled_input(event: InputEvent) -> void:
	if spectator_mode:
		_spectator_input(event)
		return
	if event is InputEventKey and event.ctrl_pressed and not event.alt_pressed and not event.meta_pressed and CATEGORY_KEYS.has(event.keycode):
		if event.pressed and not event.echo: select_category(CATEGORY_KEYS[event.keycode])
		get_viewport().set_input_as_handled()
		return
	if event is InputEventMouseMotion and right_from != null:
		_update_drag_preview(event.position) # Chain continues: panning and placing hover still work.
	if event is InputEventMouseButton and event.pressed:
		match event.button_index:
			MOUSE_BUTTON_WHEEL_UP:
				zoom_at(event.position,1.0/ZOOM_STEP)
			MOUSE_BUTTON_WHEEL_DOWN:
				zoom_at(event.position,ZOOM_STEP)
			MOUSE_BUTTON_LEFT:
				if production_view.placing != "":
					if event.ctrl_pressed and production_view.lines_by_drag():
						production_view.begin_drag(event.position) # Decided on release: a drag lays a line, a click one piece.
					else:
						production_view.try_place(event.position,event.ctrl_pressed,event.shift_pressed)
				elif pending_order == "search":
					search_from = screen_to_theatre(event.position)
					if search_from != null: search_to = search_from
				elif pending_order != "":
					carry_out_order(event.position)
				elif event.ctrl_pressed:
					# Ctrl+click places; with nothing in hand it must not select whatever is near (playtest 2026-11-27).
					_notify("Nothing to place: pick a building or work first")
				else:
					box_from = event.position # Click or box: decided on release.
			MOUSE_BUTTON_RIGHT:
				if production_view.placing != "":
					production_view.cancel_placing()
				elif pending_order != "":
					cancel_order()
				elif targeting_smoke:
					smoke_at_screen(event.position)
				elif selected_id != "" and build_at_screen(event.position,event.ctrl_pressed):
					pass
				elif event.ctrl_pressed and selected_id != "":
					right_from = event.position
					right_ctrl = true
				elif selected_id != "" and pick_enemy(event.position) != "":
					attack_at_screen(event.position)
				elif selected_id != "" and board_commander_at_screen(event.position):
					pass
				elif selected_id != "" and board_at_screen(event.position):
					pass
				elif selected_id != "" and mine_at_screen(event.position):
					pass
				elif selected_id != "" and breach_at_screen(event.position):
					pass
				elif selected_id != "" and freight_at_screen(event.position):
					pass
				elif selected_id != "" and resupply_at_screen(event.position):
					pass
				elif selected_id != "" and board_train_at_screen(event.position):
					pass
				elif selected_id != "" and capture_at_screen(event.position,true):
					pass
				elif selected_id == "" and production_view.train_selected() and train_at_screen(event.position):
					pass
				elif selected_id == "" and production_view.selected != "":
					production_view.set_rally_at_screen(event.position)
				else:
					right_from = event.position # Click or drag: decided on release.
					right_ctrl = false
			MOUSE_BUTTON_MIDDLE:
				dragging = true
	elif event is InputEventMouseButton and event.button_index == MOUSE_BUTTON_RIGHT and not event.pressed and right_from != null:
		var from: Vector2 = right_from
		var was_ctrl := right_ctrl
		right_from = null
		right_ctrl = false
		_update_drag_preview(from)
		if was_ctrl:
			bound_advance_at_screen(from)
		else:
			var facing := Vector2.ZERO
			if from.distance_to(event.position) > BOX_PIXELS*2.0:
				var start: Variant = screen_to_theatre(from)
				var finish: Variant = screen_to_theatre(event.position)
				if start != null and finish != null and start.distance_to(finish) > 1.0:
					facing = (finish-start).normalized()
			order_to_screen(from,facing,event.shift_pressed and facing == Vector2.ZERO)
	elif event is InputEventMouseButton and event.button_index == MOUSE_BUTTON_MIDDLE:
		dragging = false
	elif event is InputEventKey and event.pressed and not event.echo and event.keycode >= KEY_1 and event.keycode <= KEY_9:
		var tabs: Array = production_view.category_tabs.values()
		if not event.ctrl_pressed and event.keycode <= KEY_3 and not tabs.is_empty() and is_instance_valid(tabs[0]) and tabs[0].is_visible_in_tree():
			production_view.set_build_category(ProductionView.BUILD_CATEGORIES.keys()[event.keycode-KEY_1]) # Bulldozer: 1-3 pick the build tab.
		elif event.ctrl_pressed:
			set_control_group(event.keycode-KEY_0)
		else:
			recall_control_group(event.keycode-KEY_0)
	elif event is InputEventKey and event.pressed and not event.echo and event.ctrl_pressed and not event.alt_pressed and event.keycode == KEY_G:
		bind_commander_selection()
	elif event is InputEventKey and event.pressed and not event.echo and event.keycode == KEY_BACKSPACE:
		right_from = null
		_update_drag_preview(Vector2.ZERO)
		cancel_order()
		forces.end_flank(selected_units())
		for id in selected_units(): forces.submit_stop(id)
	elif event is InputEventKey and event.pressed and event.keycode == KEY_HOME:
		reset_camera_angles()
	elif event is InputEventKey and event.pressed and not event.echo and not event.ctrl_pressed and not event.alt_pressed and (event.keycode == KEY_U or event.keycode == KEY_INSERT):
		toggle_unit_view()
	elif event is InputEventKey and event.pressed and not event.echo and event.keycode == KEY_SPACE:
		set_paused(not duel_paused)
	elif event is InputEventKey and event.pressed and event.keycode == KEY_F5:
		save_game()
	elif event is InputEventKey and event.pressed and event.keycode == KEY_F6:
		reload_balance()
	elif event is InputEventKey and event.pressed and event.keycode == KEY_F9:
		load_game()
	elif event is InputEventKey and event.pressed and not event.echo and event.keycode == KEY_R and production_view.rotate_work():
		pass
	elif event is InputEventKey and event.pressed and event.keycode == KEY_ESCAPE:
		var had_modal: bool = right_from != null or production_view.placing != "" or targeting_smoke or pending_order != ""
		right_from = null
		_update_drag_preview(Vector2.ZERO)
		production_view.cancel_placing()
		targeting_smoke = false
		cancel_order()
		if not had_modal and unit_view_id != "":
			exit_unit_view(true)
	elif event is InputEventKey and event.pressed and not event.echo and not event.ctrl_pressed and ORDER_KEYS.has(event.keycode):
		begin_order(ORDER_KEYS[event.keycode])
	elif event is InputEventMouseMotion and production_view.placing != "" and not dragging:
		production_view.hover(event.position)
	elif event is InputEventMouseMotion and pending_order == "breach" and not dragging:
		production_view.preview_breach(event.position)
	elif event is InputEventMouseMotion and dragging and event.ctrl_pressed:
		rotate_camera(-event.relative.x*0.007)
		tilt_camera(-event.relative.y*0.25)
	elif event is InputEventMouseMotion and dragging:
		if unit_view_id != "":
			rotate_camera(-event.relative.x*0.007)
			tilt_camera(-event.relative.y*0.25)
		else:
			var before: Variant = screen_to_ground(event.position-event.relative)
			var after: Variant = screen_to_ground(event.position)
			if before != null and after != null:
				focus += before-after
			else:
				focus += Vector2(-event.relative.x,-event.relative.y).rotated(-camera_yaw)*maxf(altitude,30.0)*0.003
			_update_camera()

# ---------------------------------------------------------------- action menu
# Move / Attack / Suppress / Capture (user, 2026-11-14): pick an action from the command
# bar or with M / T / F / C, then left-click the map. Right-click or Esc cancels.

func set_paused(value: bool) -> void:
	duel_paused = value
	duel_pause.text = "Resume" if value else "Pause"
	if not spectator_mode: _notify("Paused · Space resumes" if value else "Resumed")

func _spectator_input(event: InputEvent) -> void:
	if event is InputEventMouseButton:
		if event.button_index == MOUSE_BUTTON_MIDDLE:
			dragging = event.pressed
		elif event.pressed and event.button_index == MOUSE_BUTTON_WHEEL_UP:
			zoom_at(event.position,1.0/ZOOM_STEP)
		elif event.pressed and event.button_index == MOUSE_BUTTON_WHEEL_DOWN:
			zoom_at(event.position,ZOOM_STEP)
	elif event is InputEventMouseMotion and dragging:
		if event.ctrl_pressed or unit_view_id != "":
			rotate_camera(-event.relative.x*0.007)
			tilt_camera(-event.relative.y*0.25)
		else:
			var before: Variant = screen_to_ground(event.position-event.relative)
			var after: Variant = screen_to_ground(event.position)
			if before != null and after != null:
				focus += before-after
			else:
				focus += Vector2(-event.relative.x,-event.relative.y).rotated(-camera_yaw)*maxf(altitude,30.0)*0.003
			_update_camera()
	elif event is InputEventKey and event.pressed and not event.echo:
		match event.keycode:
			KEY_SPACE: duel_pause.pressed.emit()
			KEY_HOME: reset_camera_angles()
			KEY_U, KEY_INSERT: toggle_unit_view()
			KEY_F5: save_game()
			KEY_F9: load_game()

func begin_order(kind: String) -> bool:
	if spectator_mode: return false
	if kind in ["train_move","train_pickup","train_deliver"]:
		if not production_view.train_selected():
			_notify("Select a Train")
			return false
		production_view.cancel_placing()
		targeting_smoke = false
		pending_order = kind
		_notify(ORDER_HINTS[kind]+" · right-click or Esc cancels")
		production_view.refresh()
		return true
	var units := selected_units()
	if kind == "fire_at_will":
		var shooters := units.filter(func(id): return forces.can_set_fire_at_will(player_units()[id]))
		if shooters.is_empty(): return false
		var enabled := not shooters.all(func(id):
			var unit: Dictionary = player_units()[id]
			return unit.get("fire_at_will",true) and not unit.get("disengage",false))
		for id: String in shooters:
			var unit: Dictionary = player_units()[id]
			unit["fire_at_will"] = enabled
			if enabled and not unit.has("retro"): unit.erase("disengage")
		_notify("Fire at Will %s" % ("on" if enabled else "off"))
		production_view.refresh()
		return true
	if kind == "get_cover":
		production_view.cancel_placing()
		targeting_smoke = false
		cancel_order()
		var res: Dictionary = forces.seek_cover(units)
		if res.get("error","") != "":
			_notify(res.error)
			return false
		var kinds := PackedStringArray()
		for c: String in res.get("covers",[]):
			var cname := "Behind Vehicle" if c == "Vehicle" else c
			if not kinds.has(cname): kinds.append(cname)
		_notify("Get Cover: %s" % ", ".join(kinds))
		_sync_units(0.0)
		production_view.refresh()
		return true
	if kind == "prone":
		production_view.cancel_placing()
		targeting_smoke = false
		cancel_order()
		var res: Dictionary = forces.toggle_prone(units)
		if res.get("error","") != "":
			_notify(res.error)
			return false
		_notify("Going prone (%.1fs)" % Forces.Combat.PRONE_SECONDS if res.get("down",true) else "Standing up (%.1fs)" % Forces.Combat.PRONE_SECONDS)
		_sync_units(0.0)
		production_view.refresh()
		return true
	if kind in ["lay_guns","recover_guns"]:
		production_view.cancel_placing()
		targeting_smoke = false
		var count := 0
		for id in units:
			if forces.submit_gun_order(id,"lay" if kind == "lay_guns" else "recover") == "": count += 1
		_notify(("Lay Guns" if kind == "lay_guns" else "Recover Guns")+" ordered" if count > 0 else "Select artillery")
		cancel_order()
		_sync_units(0.0)
		return count > 0
	if units.is_empty() or not ORDER_HINTS.has(kind):
		return false
	if kind == "call_fire" and not units.any(func(id): return forces.can_call_fire(player_units().get(id,{}))):
		_notify("Only infantry can call for fire")
		return false
	if kind == "fall_back" and units.filter(func(id): return forces.can_fall_back(player_units().get(id,{}))).size() < 2:
		_notify("Fall Back needs two or more armed ground units")
		return false
	if kind == "bound_advance" and not units.any(func(id): return forces.can_bound_advance(player_units().get(id,{}))):
		_notify("Bounding Advance needs armed ground combat units")
		return false
	if kind == "breach" and (Map.enabled or not player_units().get(selected_id,{}).get("breacher",false)):
		return false
	if kind == "attack" and units.all(func(id): return player_units().get(id,{}).get("variant","") == "mobile_radar"):
		_notify("Mobile Radar is unarmed")
		return false
	if kind == "paradrop" and not units.any(func(id): return forces.paradrop_error(id,player_units().get(id,{}).get("position",Vector2.ZERO)) == ""):
		_notify("Select a C-130 with troops aboard")
		return false
	if kind == "search" and _selected_isr().is_empty():
		_notify("Select an ISR drone")
		return false
	search_from = null
	if kind == "capture" and not units.any(func(id): return player_units().get(id,{}).get("kind","") == "rifle" and player_units()[id].drone_role == ""):
		_notify("Only infantry can capture")
		return false
	if kind in ["freight_pickup","freight_deliver"] and not units.any(func(id): return player_units().get(id,{}).get("cargo_truck",false)):
		_notify("Select a Cargo Truck")
		return false
	production_view.cancel_placing()
	clear_box_select()
	targeting_smoke = false
	pending_order = kind
	_notify(ORDER_HINTS[kind]+" · right-click or Esc cancels")
	production_view.refresh()
	return true

func cancel_order() -> void:
	search_from = null
	if pending_order != "":
		pending_order = ""
		production_view.refresh()

func _selected_isr() -> Array:
	return selected_units().filter(func(id): return player_units().get(id,{}).get("drone_role","") == "isr")

# The release of a search drag: every selected ISR drone sweeps the rectangle. A plain click keeps the order armed.
func finish_search(screen: Vector2) -> bool:
	if search_from == null: return false
	var from: Vector2 = search_from
	search_from = null
	var to: Variant = screen_to_theatre(screen)
	if to == null: to = search_to
	var area := Rect2(from,Vector2.ZERO).expand(to)
	if screen_position(from).distance_to(screen) <= BOX_PIXELS*2.0:
		_notify(ORDER_HINTS.search)
		return false
	var count := 0
	var error := "Select an ISR drone"
	for id: String in _selected_isr():
		error = forces.start_search(id,area)
		if error == "": count += 1
	_notify("Searching the area" if count > 0 else error)
	if count > 0: cancel_order()
	_sync_units(0.0)
	return count > 0

# Left-click while an order is pending. The order stays armed if the click missed.
func carry_out_order(screen: Vector2) -> bool:
	var done := false
	match pending_order:
		"call_fire":
			var enemy := pick_enemy(screen)
			if enemy == "":
				_notify("Click an enemy ground unit your infantry can see")
			else:
				var error := "Only infantry can call for fire"
				for id in selected_units():
					if not forces.can_call_fire(player_units().get(id,{})): continue
					error = forces.submit_call_fire(id,enemy)
					if error == "":
						done = true
						break
				_notify("Fire support assigned to %s" % enemy if done else error)
				_sync_units(0.0)
		"move":
			done = order_to_screen(screen)
		"attack_move":
			var target: Variant = screen_to_theatre(screen)
			if target != null: done = order_to_point(target,Vector2.ZERO,false,true)
		"attack":
			if pick_enemy(screen) == "":
				_notify("Click an observed enemy to attack")
			else:
				done = attack_at_screen(screen)
		"suppress":
			done = suppress_at_screen(screen)
		"fall_back":
			var rally: Variant = screen_to_theatre(screen)
			if rally != null:
				var error: String = forces.start_fall_back(selected_units(),rally)
				done = error == ""
				_notify("Falling back by halves" if done else error)
				_sync_units(0.0)
		"bound_advance":
			done = bound_advance_at_screen(screen)
		"capture":
			done = capture_at_screen(screen)
		"paradrop":
			var zone: Variant = screen_to_theatre(screen)
			if zone != null:
				var error := "Select a C-130 with troops aboard"
				for id in selected_units():
					var result: String = forces.submit_paradrop(id,zone)
					if result == "": done = true
					elif not done: error = result
				_notify("Paradrop ordered" if done else error)
				_sync_units(0.0)
		"breach":
			done = breach_at_screen(screen)
			if not done: _notify("Click a river, trench or minefield")
		"freight_pickup":
			done = freight_at_screen(screen,"pickup")
			if not done: _notify("Click a friendly Logistics Center, Rail Station, producer or Embassy")
		"freight_deliver":
			done = freight_at_screen(screen,"deliver")
			if not done: _notify("Click a friendly Logistics Center or Rail Station")
		"train_move":
			done = train_at_screen(screen,"move")
			if not done: _notify("Click a friendly Rail Station")
		"train_pickup":
			done = train_at_screen(screen,"pickup")
			if not done: _notify("Click a friendly Rail Station")
		"train_deliver":
			done = train_at_screen(screen,"deliver")
			if not done: _notify("Click a friendly Rail Station")
	if done:
		cancel_order()
	return done

func board_train_at_screen(screen: Vector2) -> bool:
	var tid: String = rail_view.pick_train(screen)
	if tid == "":
		return false
	var boarding := 0
	var error := ""
	for id: String in selected_units():
		var err: String = forces.submit_board_train(id,tid)
		if err == "":
			boarding += 1
		elif error == "":
			error = err
	if boarding > 0:
		_notify("%d unit(s) boarding %s" % [boarding,tid])
	elif error != "":
		_notify(error)
	_sync_units(0.0)
	return boarding > 0 or error != ""

func train_at_screen(screen: Vector2, forced_action := "") -> bool:
	if not production_view.train_selected():
		return false
	var point: Variant = screen_to_theatre(screen)
	if point == null:
		return false
	var best := {}
	var best_d := 14.0
	for ep: Dictionary in forces.freight_endpoints():
		if ep.kind != "station":
			continue
		var d := Forces._rect_distance(ep.rect,point)
		if d <= best_d:
			best_d = d
			best = ep
	if best.is_empty():
		return false
	var tid: String = production_view.selected_train
	var tr: Dictionary = forces.rail.trains.get(tid,{})
	var action := forced_action
	if action == "":
		var loaded: bool = not Forces.Rail.clean_freight(tr.get("freight",{})).is_empty() or not tr.get("passengers",[]).is_empty()
		var st_inv: Dictionary = forces.endpoint_inventory(best.id)
		var any_stock := Forces.Rail.CARGO_GOODS.any(func(g): return int(st_inv.get(g,0)) > 0)
		action = "deliver" if loaded else ("pickup" if any_stock else "move")
	var st_id: String = best.building_id
	var err := ""
	if action == "deliver":
		err = forces.order_train_deliver(tid,st_id)
	elif action == "pickup":
		err = forces.order_train_pickup(tid,st_id,production_view.train_manifest())
	else:
		err = forces.order_train_move(tid,st_id)
	_notify("Train %s -> %s (%s)" % [tid,best.label,action] if err == "" else err)
	_sync_units(0.0)
	return true # Review S15: the click is handled whether or not the order was refused.

func freight_at_screen(screen: Vector2, forced_action := "") -> bool:
	var trucks: Array = selected_units().filter(func(id): return player_units().get(id,{}).get("cargo_truck",false))
	if trucks.is_empty():
		return false
	var point: Variant = screen_to_theatre(screen)
	if point == null:
		return false
	var tid: String = rail_view.pick_train(screen)
	var ep: Dictionary = forces.freight_endpoint("train:" + tid) if tid != "" else {}
	var cache: Dictionary = forces.ammo_cache_at(point)
	if not cache.is_empty() and forced_action != "pickup":
		ep = forces.freight_endpoint("building:"+cache.id)
	# A producer, Embassy or UAV Factory under the click: an empty truck picks up what waits there.
	if ep.is_empty() and forced_action != "deliver" and trucks.any(func(id): return Forces.Rail.clean_freight(player_units()[id].get("freight",{})).is_empty()):
		ep = forces.pickup_building_at(point)
	if ep.is_empty():
		ep = forces.freight_endpoint_at(point,12.0)
	if ep.is_empty():
		return false
	var sent := 0
	var error := ""
	var verb := ""
	var manifest: Array = production_view.cargo_manifest()
	for id: String in trucks:
		var u: Dictionary = player_units()[id]
		var action := forced_action if forced_action != "" else ("deliver" if not Forces.Rail.clean_freight(u.get("freight",{})).is_empty() else "pickup")
		if ep.kind == "building" and action == "deliver" and cache.is_empty():
			continue # A loaded truck in a mixed selection keeps its cargo: factories take no deliveries by hand.
		if not cache.is_empty() and ep.id == "building:"+cache.id and action == "pickup": continue
		var err: String = forces.order_freight_deliver(id,ep.id) if action == "deliver" else forces.order_freight_pickup(id,ep.id,[] if ep.kind == "building" else manifest)
		if err == "":
			sent += 1
			if verb == "": verb = "Delivering to" if action == "deliver" else "Picking up at" # Review S15: the first accepted order names it.
		elif error == "":
			error = err
	if sent > 0:
		_notify("%s %s" % [verb,ep.label])
	elif error != "":
		_notify(error)
	_sync_units(0.0)
	return sent > 0 or error != ""

func suppress_at_screen(screen: Vector2) -> bool:
	var point: Variant = screen_to_theatre(screen)
	if point == null:
		return false
	var firing := 0
	var error := ""
	forces.end_flank(selected_units())
	for id in selected_units():
		var result: String = forces.submit_suppress(id,point)
		if result == "":
			player_units()[id].erase("capture")
			firing += 1
		elif error == "":
			error = result
	_notify("%d unit%s suppressing the area" % [firing,"" if firing == 1 else "s"] if firing > 0 else error)
	return firing > 0

func bound_advance_at_screen(screen: Vector2) -> bool:
	var target: Variant = screen_to_theatre(screen)
	if target == null:
		_notify("Outside the theatre")
		return false
	var error: String = forces.start_bounding_advance(selected_units(),target)
	var ok := error == ""
	_notify("Bounding advance ordered" if ok else error)
	_sync_units(0.0)
	production_view.refresh()
	return ok

func capture_at_screen(screen: Vector2, silent_miss := false) -> bool:
	var point: Variant = screen_to_theatre(screen)
	if point == null:
		return false
	for objective: Dictionary in capture_points.points:
		if point.distance_to(objective.position) > float(objective.radius): continue
		if silent_miss and not selected_units().any(func(id): return CapturePoints.is_capturer(player_units().get(id,{}))):
			return false
		var sent := 0
		for id: String in selected_units():
			if not CapturePoints.is_capturer(player_units()[id]): continue
			if forces.submit_move(id,objective.position):
				player_units()[id].erase("capture")
				sent += 1
		_notify("Capturing %s: hold the point unopposed" % objective.id if sent > 0 else "Only infantry squads can capture this point")
		_sync_units(0.0)
		return sent > 0
	var deposit: Dictionary = mining.nearest_deposit(point)
	if deposit.is_empty() or deposit.position.distance_to(point) > Mining.DEPOSIT_SIZE.length()/World.METRES_PER_UNIT+Mining.CAPTURE_REACH:
		if not silent_miss: _notify("Click a gold deposit")
		return false
	if silent_miss:
		if deposit.get("owner","") == player_side(): return false
		if not selected_units().any(func(id):
			var u: Dictionary = player_units().get(id,{})
			return u.get("kind","") == "rifle" and u.get("drone_role","") == "" and not u.get("engineer",false)):
			return false
	var sent := 0
	var error := ""
	for id in selected_units():
		var result: String = mining.order_capture(player_units()[id],deposit,forces)
		if result == "":
			sent += 1
		elif error == "":
			error = result
	_notify("Capturing deposit %s: hold it %ds" % [deposit.id,Mining.CAPTURE_SECONDS] if sent > 0 else error)
	_sync_units(0.0)
	return sent > 0

# Right-click on a friendly APC or Cargo Truck: every selected infantry company boards it while capacity lasts.
func board_at_screen(screen: Vector2) -> bool:
	var apc_id := pick_unit(screen)
	if apc_id == "" or not player_units().has(apc_id) or forces.transport_capacity(player_units()[apc_id]) <= 0:
		return false
	var boarding := 0
	var error := ""
	for id in selected_units():
		if id == apc_id:
			continue
		var result: String = forces.submit_board(id,apc_id)
		if result == "":
			boarding += 1
		elif error == "":
			error = result
	if boarding == 0:
		if error != "":
			_notify(error)
		return error != ""
	_notify("%d compan%s boarding %s" % [boarding,"y" if boarding == 1 else "ies",apc_id])
	_sync_units(0.0)
	return true

# Right-click on a friendly unit with a Commander selected: he walks over and rides in it. A transport keeps
# its own right-click (infantry boarding), so it is left to board_at_screen.
func board_commander_at_screen(screen: Vector2) -> bool:
	var units := selected_units()
	var officers := units.filter(func(id): return forces.is_commander(id))
	if officers.is_empty():
		return false
	var host_id := pick_unit(screen)
	if host_id == "" or not player_units().has(host_id) or forces.is_commander(host_id) or forces.transport_capacity(player_units()[host_id]) > 0:
		return false
	var error: String = forces.submit_board_commander(officers[0],host_id,units)
	_notify("Commander boarding %s" % host_id if error == "" else error)
	_sync_units(0.0)
	return true

# Every selected unit carrying a Commander lets him step out.
func leave_commander_selected() -> void:
	var out := 0
	for id in selected_units():
		if player_units().get(id,{}).has("commander") and forces.leave_commander(id) == "":
			out += 1
	_notify("Commander stepped out" if out > 0 else "No Commander aboard")
	_sync_units(0.0)

func demobilize_selected() -> void:
	var returned := 0
	var count := 0
	var error := ""
	for id: String in selected_units().duplicate():
		var unit: Dictionary = player_units().get(id,{})
		if unit.is_empty(): continue
		var issue: String = forces.demobilize_error(id)
		if issue != "":
			if error == "": error = issue
			continue
		var site: String = unit.get("home_site_id","")
		var target_econ = registry.records[site].economy if registry != null and registry.records.has(site) else economy
		var target_prod = registry.records[site].production if registry != null and registry.records.has(site) else production_view.production
		var refunded: int = forces.demobilize(id,target_econ,target_prod)
		if refunded >= 0:
			returned += refunded
			count += 1
			selected_group.erase(id)
			for number: int in control_groups: control_groups[number].erase(id)
			if selected_id == id: selected_id = ""
	if selected_id == "" and not selected_group.is_empty():
		selected_id = selected_group[0]
		follow_selection()
	_notify("Demobilized %d unit%s · +%d workers" % [count,"" if count == 1 else "s",returned] if count > 0 else (error if error != "" else "Select a unit to demobilize"))
	_sync_units(0.0)

func return_selected_to_base() -> void:
	var sent := 0
	var error := ""
	for id in selected_units():
		var result: String = forces.return_to_base(id)
		if result == "":
			sent += 1
		elif error == "":
			error = result
	_notify("Returning to base" if sent > 0 else error)
	_sync_units(0.0)

func land_selected() -> void:
	var landed := 0
	var error := ""
	for id in selected_units():
		var result: String = forces.land_here(id)
		if result == "":
			landed += 1
		elif error == "":
			error = result
	_notify("Landed" if landed > 0 else error)
	_sync_units(0.0)

func unload_selected(passenger_id := "") -> void:
	var count := 0
	var error := ""
	for id in selected_units():
		var result: String = forces.unload(id,passenger_id)
		if result == "":
			count += 1
		elif error == "":
			error = result
	_notify("Unloaded" if count > 0 else error)
	_sync_units(0.0)

# Right-click on an observed target: every selected armed unit makes it its target.
func resupply_at_screen(screen: Vector2) -> bool:
	var point: Variant = screen_to_theatre(screen)
	if point == null: return false
	var cache: Dictionary = forces.ammo_cache_at(point)
	if cache.is_empty(): return false
	var ammo_units := selected_units().filter(func(id): return forces.has_basic_ammo(player_units()[id]) and not Forces.is_air(player_units()[id]))
	if ammo_units.is_empty(): return false
	var count := 0
	for id: String in ammo_units:
		if forces.resupply_from_cache(id,cache): count += 1
	_notify("%d unit(s) resupplying from Ammo Cache" % count if count > 0 else "No matching ammunition needed or available at this Ammo Cache")
	_sync_units(0.0)
	return true

func attack_at_screen(screen: Vector2) -> bool:
	var enemy := pick_enemy(screen)
	if enemy == "": enemy = pick_enemy_bunker(screen)
	var units := selected_units()
	if units.is_empty() or enemy == "":
		return false
	var armed := 0
	var error := ""
	forces.end_flank(units)
	for id in units:
		var fpv_level: int = forces.drone_spec("fpv",player_units().get(id,{}).get("drone_size","small")).get("level",4)
		var struck: bool = production_view.production.uav_level() >= fpv_level and forces.drone_strike(id,enemy)
		var result: String = "" if struck else forces.submit_attack(id,enemy)
		if result == "":
			armed += 1
		elif error == "":
			error = result
	if armed == 0:
		_notify(error)
	else:
		_notify("%s targeting %s" % [units[0] if units.size() == 1 else "%d units" % armed,enemy])
	_sync_units(0.0)
	return armed > 0

# Right-click on a deposit assigns selected compatible Miners, consuming rejected site orders too.
# A miss falls through to ordinary ground movement. Other selected units keep their current orders.
# Right-click with a Breaching Vehicle leading: a river, trench or minefield is a breach order; other ground is a move.
func breach_at_screen(screen: Vector2) -> bool:
	var unit: Dictionary = player_units().get(selected_id,{})
	var point: Variant = screen_to_theatre(screen)
	if Map.enabled or point == null or not unit.get("breacher",false): return false
	var turn: Vector2i = production_view.breach_axis
	var task: Dictionary = Breaching.plan(forces,unit,point,turn)
	if task.is_empty(): return false
	var error := Breaching.order(forces,selected_id,point,turn)
	_notify(error if error != "" else {"river":"Bridging the river · 20s","trench":"Bridging the trench · 10s","mine":"Clearing a lane · 5s a piece"}[task.type])
	_sync_units(0.0)
	return true

func mine_at_screen(screen: Vector2) -> bool:
	var miners := selected_units().filter(func(id): return player_units().get(id,{}).get("miner",false))
	if miners.is_empty(): return false
	var point: Variant = screen_to_theatre(screen)
	if point == null: return false
	var deposit := {}
	var half := Mining.DEPOSIT_SIZE/(2.0*World.METRES_PER_UNIT)
	for site: Dictionary in mining.deposits:
		if Rect2(site.position-half,half*2.0).has_point(point):
			deposit = site
			break
	if deposit.is_empty(): return false
	var assigned := 0
	var error := ""
	for id: String in miners:
		var result: String = mining.assign_deposit(player_units()[id],deposit,forces,production_view.production)
		if result == "": assigned += 1
		elif error == "": error = result
	_notify("%d Miner%s assigned to deposit %s" % [assigned,"" if assigned == 1 else "s",deposit.id] if assigned > 0 else error)
	_sync_units(0.0)
	return true

# Right-click on ground: the lead goes to the point, the rest to a grid around it.
# Right-drag preview: an arrow along the facing from the press point, and a marker at each slot the
# group will take, so the formation can be judged before releasing. Hidden for a click or no drag.
func _update_drag_preview(screen: Vector2) -> void:
	var units := selected_units()
	var facing := Vector2.ZERO
	var start: Variant = null
	if right_from != null and not units.is_empty() and Vector2(right_from).distance_to(screen) > BOX_PIXELS*2.0:
		start = screen_to_theatre(right_from)
		var finish: Variant = screen_to_theatre(screen)
		if start != null and finish != null and start.distance_to(finish) > 1.0:
			facing = (finish-start).normalized()
	if facing == Vector2.ZERO:
		if drag_preview != null: drag_preview.visible = false
		return
	if drag_preview == null:
		drag_preview = MeshInstance3D.new()
		drag_preview.name = "RightDragPreview"
		drag_preview.mesh = ImmediateMesh.new()
		var material := _flat(Color("#7fe0d0"))
		material.no_depth_test = true
		material.render_priority = 105
		drag_preview.material_override = material
		add_child(drag_preview)
	var lines: ImmediateMesh = drag_preview.mesh
	lines.clear_surfaces()
	lines.surface_begin(Mesh.PRIMITIVE_LINES)
	var tip: Vector2 = start+facing*GROUP_SPACING*2.5
	var side := Vector2(-facing.y,facing.x)
	for pair: Array in [[start,tip],[tip,tip-facing*GROUP_SPACING*0.8+side*GROUP_SPACING*0.5],[tip,tip-facing*GROUP_SPACING*0.8-side*GROUP_SPACING*0.5]]:
		lines.surface_add_vertex(ground(pair[0],1.5))
		lines.surface_add_vertex(ground(pair[1],1.5))
	var half := GROUP_SPACING*0.3
	for offset: Vector2 in formation_slots(units,facing,active_formation(units,false)):
		var centre: Vector2 = start+offset
		var corners: Array[Vector2] = [centre+Vector2(-half,-half),centre+Vector2(half,-half),centre+Vector2(half,half),centre+Vector2(-half,half)]
		for i in 4:
			lines.surface_add_vertex(ground(corners[i],1.5))
			lines.surface_add_vertex(ground(corners[(i+1)%4],1.5))
	lines.surface_end()
	drag_preview.visible = true

# Unlocked formation level from Embassy advisors, the Training Complex and the best Commander (campaign/formations.gd).
func smoke_maker_name(unit: Dictionary) -> String:
	var data := preload("res://campaign/production_data.gd")
	return data.BUILDINGS.get(data.PRODUCTS.get(unit.get("variant",""),{}).get("building",""),{}).get("name","factory")

func formation_level() -> int:
	return Formations.unlocked_level(diplomacy.advisor_level,production_view.production.team_complex_level(),forces.commander_best_kills)

func available_formations() -> Array:
	var shapes := Formations.available(formation_level())
	if formation_level() >= 3:
		for i in trained_formations.size(): shapes.append(Formations.TRAINED[i])
	return shapes

func formation_name(shape: String) -> String:
	if Formations.is_trained(shape):
		var i := Formations.TRAINED.find(shape)
		return trained_formations[i].name if i < trained_formations.size() else "Empty trained slot"
	return Formations.NAMES.get(shape,shape)

const TRAIN_RANGE := 220.0 # Map units: the group must stand at an upgraded Training Complex.
const MAX_TRAINED := 3

# Save the selected group's current arrangement (relative to the lead's facing) as a named Player Trained layout.
func save_trained_formation(label: String) -> String:
	var units := selected_units().filter(func(id): return player_units().has(id))
	if units.size() < 2: return "Select at least two units to train a formation"
	if formation_level() < 3: return formation_requirement("trained_1")
	var centre := Vector2.ZERO
	for id in units: centre += player_units()[id].position
	centre /= units.size()
	var near := false
	for building: Dictionary in all_buildings().values(): # Either site's upgraded Complex (user, 2026-11-25).
		if building.kind == "training_complex" and int(building.get("complex_level",1)) >= 2 and building.build_remaining <= ProductionView.Production.EPSILON and building.position.distance_to(centre) <= TRAIN_RANGE: near = true
	if not near: return "Stand the group at an upgraded Military Training Complex to train a formation"
	label = label.strip_edges().left(18)
	var slot := -1
	for i in trained_formations.size():
		if trained_formations[i].name == label and label != "": slot = i
	if slot < 0:
		if trained_formations.size() >= MAX_TRAINED: return "Three trained formations already: right-click one to delete it, or reuse its name"
		if label == "": label = "Trained %d" % (trained_formations.size()+1)
	var lead: Dictionary = player_units().get(selected_id,player_units()[units[0]])
	var facing: Vector2 = lead.get("watch_direction",Vector2.LEFT)
	var slots := Formations.snapshot_slots(units.map(func(id): return player_units()[id].position),units.map(func(id): return Formations.role_of(player_units()[id])),facing,GROUP_SPACING)
	if slot < 0:
		trained_formations.append({"name":label,"slots":slots})
	else:
		trained_formations[slot] = {"name":label,"slots":slots}
	_notify("Trained formation \"%s\" saved" % label)
	return ""

func delete_trained_formation(index: int) -> void:
	if index < 0 or index >= trained_formations.size(): return
	if formation == Formations.TRAINED[index] or Formations.TRAINED.find(formation) > index: formation = "line"
	_notify("Deleted trained formation \"%s\"" % trained_formations[index].name)
	trained_formations.remove_at(index)

func formation_requirement(shape: String) -> String:
	if Formations.is_trained(shape) and Formations.TRAINED.find(shape) >= trained_formations.size() and formation_level() >= 3: return "No trained formation in that slot"
	return Formations.requirement(shape,diplomacy.advisor_level,production_view.production.team_complex_level(),forces.commander_best_kills)

func set_formation_speed(on: bool) -> void:
	formation_speed = on
	_notify("Formation speed: the group moves at its slowest unit" if on else "Full speed: each unit moves at its own speed")

func set_formation(shape: String) -> void:
	if available_formations().has(shape):
		formation = shape
		var units := selected_units()
		if units.size() >= 2 and not spectator_mode:
			form_up(units)
		else:
			_notify("Right-drag forms a %s" % formation_name(shape))
	elif Formations.LEVELS.has(shape):
		_notify(formation_requirement(shape))

# Choosing a formation forms the selected group up where it stands: around its centre, facing the lead's way.
func form_up(units: Array) -> void:
	var centre := Vector2.ZERO
	var count := 0
	for id in units:
		if player_units().has(id):
			centre += player_units()[id].position
			count += 1
	if count == 0:
		return
	var lead: Dictionary = player_units().get(selected_id,player_units()[units[0]])
	var facing: Vector2 = lead.get("watch_direction",Vector2.LEFT)
	if facing.length() < 0.001: facing = Vector2.LEFT
	var shape := active_formation(units)
	forces.end_flank(units)
	var moved := _place_group(units,centre/count,facing.normalized(),shape,"",Vector2i.ZERO)
	_notify("%s: %d units forming up" % [formation_name(shape),moved] if moved > 0 else "Right-drag forms a %s" % formation_name(formation))
	_sync_units(0.0)

# The formation a right-drag really forms: Level 2-3 shapes need a Commander riding in the group, else a Line.
func active_formation(units: Array, announce := true) -> String:
	if Formations.is_flank(formation): return "line"
	if Formations.is_trained(formation) and Formations.TRAINED.find(formation) >= trained_formations.size(): return "line"
	if Formations.needs_commander(formation) and not units.any(func(id): return player_units().get(id,{}).has("commander")):
		if announce: _notify("%s needs a Commander in the group: forming a Line" % formation_name(formation))
		return "line"
	return formation

# Offsets for the group: role-slot layouts give one per unit in selection order; the rest are in slot order.
func formation_slots(units: Array, facing: Vector2, shape: String) -> Array[Vector2]:
	if Formations.is_flank(shape):
		return Formations.flank_offsets(shape,units.map(func(id): return Formations.role_of(player_units().get(id,{}))),facing)
	if Formations.is_trained(shape):
		var i := Formations.TRAINED.find(shape)
		if i < trained_formations.size(): return Formations.layout_offsets(trained_formations[i].slots,units.map(func(id): return Formations.role_of(player_units().get(id,{}))),facing,GROUP_SPACING)
	if Formations.is_template(shape):
		return Formations.template_offsets(shape,units.map(func(id): return Formations.role_of(player_units().get(id,{}))),facing,GROUP_SPACING)
	return Forces.formation_offsets(units.size(),facing,GROUP_SPACING,8,shape,formation_weights(units))

# Slot-order weights (heavy 0 first, infantry 1) for the group about to form up.
func formation_weights(units: Array) -> Array:
	var weights := units.map(func(id): return Forces.formation_weight(player_units().get(id,{})))
	weights.sort()
	return weights

# Slot index for each unit: heavy units take the front slots; inside a rank, left-to-right by current
# position so paths do not cross. Returns `order` where order[slot] = unit index.
func formation_order(units: Array, facing: Vector2) -> Array:
	var right := Vector2(-facing.y,facing.x)
	var lateral := func(i: int) -> float: return player_units().get(units[i],{}).get("position",Vector2.ZERO).dot(right)
	var weight := func(i: int) -> int: return Forces.formation_weight(player_units().get(units[i],{}))
	var ranked: Array = range(units.size())
	ranked.sort_custom(func(a,b): return weight.call(a) < weight.call(b) or (weight.call(a) == weight.call(b) and a < b))
	var sizes := Forces.formation_ranks(units.size(),formation,formation_weights(units))
	var slots := []
	var start := 0
	for size in sizes:
		var chunk: Array = ranked.slice(start,start+size)
		chunk.sort_custom(func(a,b): return lateral.call(a) < lateral.call(b))
		slots.append_array(chunk)
		start += size
	return slots

# `facing` (a right-drag) lines the group up across that direction and turns it to face it on arrival.
func order_to_screen(screen: Vector2, facing := Vector2.ZERO, queue := false) -> bool:
	if selected_units().is_empty():
		return false
	var target: Variant = screen_to_theatre(screen)
	if facing == Vector2.ZERO and production_view != null:
		var work_cell: Variant = production_view.pick_work(screen)
		if work_cell != null:
			match forces.field.structures.get(work_cell,""):
				"bunker": target = forces.field.structure_position(work_cell)
				"trench":
					if selected_units().any(func(id): return player_units().get(id,{}).get("kind","") == "rifle"):
						target = Field.key_center(work_cell)
	if target == null:
		_notify("No route to that point")
		return false
	return order_to_point(target,facing,queue)

# The same move order to a theatre point (also used by a right-click on the minimap).
func order_to_point(target: Vector2, facing := Vector2.ZERO, queue := false, attack_move := false) -> bool:
	var units := selected_units()
	if units.is_empty():
		return false
	# One infantry company takes the clicked position. The rest form up around it.
	var cell: Vector2i = Field.cell_at(target)
	var work_kind: String = "bunker" if forces.field.structures.get(cell,"") == "bunker" else forces.field.piece_at(target)
	var occupant := ""
	if work_kind == "bunker" or (work_kind == "trench" and not attack_move):
		for id in units:
			if player_units().has(id) and player_units()[id].kind == "rifle" and not player_units()[id].get("engineer",false):
				occupant = id
				break
		if occupant == "":
			for id in units:
				if player_units().has(id) and player_units()[id].kind == "rifle":
					occupant = id
					break
	forces.set_group_script(units,"") # A plain click-move ends any formation script.
	forces.end_flank(units)
	var shape := "line"
	if facing != Vector2.ZERO:
		shape = active_formation(units)
		forces.set_group_script(units,Formations.SCRIPTS.get(shape,""))
		if Formations.SCRIPTS.has(shape): _notify("%s script active" % Formations.NAMES[shape])
	var moved := _place_group(units,target,facing,shape,occupant,cell,queue,attack_move)
	if moved == 0:
		_notify("No route to that point")
		return false
	_notify("Attack move ordered" if attack_move else "%s moving" % (units[0] if units.size() == 1 else "%d units" % moved))
	_sync_units(0.0)
	return true

func _show_occupy_marker(at: Vector2, kind: String) -> void:
	if not is_instance_valid(occupy_marker):
		occupy_marker = _label("",Vector3.ZERO,36,SELECTED)
		occupy_marker.name = "OccupyMarker"
	if occupy_marker_tween != null: occupy_marker_tween.kill()
	occupy_marker.text = "↓ " + kind.capitalize()
	occupy_marker.position = ground(at,8.0)
	_set_label_alpha(occupy_marker,1.0)
	occupy_marker.show()
	occupy_marker_tween = create_tween()
	occupy_marker_tween.tween_interval(1.5)
	occupy_marker_tween.tween_callback(occupy_marker.hide)

# Sends each unit to its slot around `target` (a grid when `facing` is zero, else the formation `shape` turned to
# `facing`). Returns how many accepted the order.
func _place_group(units: Array, target: Vector2, facing: Vector2, shape: String, occupant: String, cell: Vector2i, queue := false, attack_move := false) -> int:
	var columns := ceili(sqrt(units.size()))
	var moved := 0
	var offsets: Array[Vector2] = []
	var order: Array = range(units.size())
	forces.set_group_speed(units,formation_speed)
	if facing != Vector2.ZERO:
		offsets = formation_slots(units,facing,shape)
		if not Formations.is_template(shape) and not Formations.is_flank(shape) and not Formations.is_trained(shape): order = formation_order(units,facing)
	var cohort_id := forces.alloc_move_cohort() if facing != Vector2.ZERO and units.size() > 1 else 0
	var start_center := Vector2.ZERO
	var start_count := 0
	for uid in units:
		if player_units().has(uid):
			start_center += player_units()[uid].position
			start_count += 1
	if start_count > 0:
		start_center /= float(start_count)
	var travel: Vector2 = target - start_center
	var travel_dist: float = travel.length()
	var travel_dir: Vector2 = travel / travel_dist if travel_dist > 0.001 else Vector2.ZERO
	var fwd: Vector2 = facing.normalized() if facing != Vector2.ZERO else Vector2.ZERO
	var right_dir := Vector2(-fwd.y, fwd.x)
	for i in units.size():
		var slot := Vector2(i%columns-(columns-1)*0.5,floori(i/float(columns))-(ceili(units.size()/float(columns))-1)*0.5)*GROUP_SPACING
		if facing != Vector2.ZERO: slot = offsets[order.find(i)] # order[slot] = unit index
		if player_units().has(units[i]):
			player_units()[units[i]].erase("capture") # A move order ends a capture order (a Bulldozer keeps its build queue).
		var takes_cover: bool = units[i] == occupant
		var bunker: bool = takes_cover and forces.field.structures.get(cell,"") == "bunker"
		if takes_cover:
			slot = forces.field.structure_position(cell)-target if bunker else Field.key_center(Field.fine_key(target))-target
		var mover: Dictionary = player_units().get(units[i],{})
		if forces.in_trench(mover) and forces.field.piece_at(target) == "trench" and forces.field.piece_at(target+slot) != "trench":
			slot = Vector2.ZERO # A click on a trench keeps its company in the trench.
		if queue and facing == Vector2.ZERO:
			if forces.submit_waypoint(units[i],target+slot) or forces.submit_waypoint(units[i],target):
				moved += 1
				if takes_cover and not attack_move: _show_occupy_marker(target+slot,"bunker" if bunker else "trench")
		elif forces.submit_move_facing(units[i],target+slot,facing) or forces.submit_move_facing(units[i],target,facing):
			if takes_cover and not attack_move: _show_occupy_marker(target+slot,"bunker" if bunker else "trench")
			if attack_move and forces.can_attack_move(mover): mover["attack_move"] = true
			if cohort_id > 0 and units[i] != occupant:
				var early := Vector2.INF
				if not mover.is_empty() and travel_dist > GROUP_SPACING * 2.0 and absf((mover.position - start_center).dot(right_dir) - slot.dot(right_dir)) > GROUP_SPACING * 0.4:
					early = start_center + travel_dir * minf(travel_dist * 0.35, GROUP_SPACING * 2.0) + slot
				forces.shift_formation_route(units[i], slot, early)
				if player_units().has(units[i]) and player_units()[units[i]].destination != null:
					player_units()[units[i]]["move_cohort"] = cohort_id
			moved += 1
	return moved

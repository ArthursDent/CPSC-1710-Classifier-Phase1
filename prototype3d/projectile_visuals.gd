extends Node3D
const EffectOpacity = preload("res://prototype3d/effect_opacity.gd")

# Render-only gunfire. A shot event with "rounds" (theatre direct fire) draws one
# tracer per simulated projectile, landing where that projectile lands. The trial
# halves visual flight speed: damage resolves on the original simulation clock,
# before the tracer arrives. Older shot
# events without rounds draw TRACERS_PER_VOLLEY tracers with a random spread. Nothing here is read
# back by the model, so hits, timers and AI are unchanged.
# Streaks and gun flashes are one MultiMesh each; smoke, dirt and blasts are a node each.
const DIR := "res://assets/third_party/kenney_particle_pack/"
const MUZZLE := preload(DIR + "muzzle_02.png")
const STREAK_SHADER := preload("res://world/tracer.gdshader")
const DIRT := preload(DIR + "dirt_02.png")
const SMOKE := preload(DIR + "smoke_04.png")
const TRACERS_PER_VOLLEY := 3
const TRACER_SPEED := 140.0 # m/s; visual only, slowed so tracers read at RTS distance.
const STREAK_SECONDS := 0.04 # Streak length is the distance a round covers in this time.
const BATCHED := ["tracer","aa_missile","impact_spark","flash","flash_core"]
const STAGGER := 0.045
const FLASH_LIFE := 0.07
const DIRT_LIFE := 0.35
const SMOKE_LIFE := 1.0
const MAX_EFFECTS := 900
const ROUND_STAGGER := 0.025 # Rounds leave in short bursts with a pause between them.
const BURST_ROUNDS := 4
const BURST_PAUSE := 0.08
const MUZZLE_LIFT := 1.3

var effects: Array[Dictionary] = []
var spawned_volleys := 0
# Shot coordinates per metre: 1 for the metre-based trial, 0.24 for theatre map units.
var spread := 1.0
var tracer_speed := TRACER_SPEED
# Presentation trial only. 1.0 restores the previous travel time; combat never reads this.
var flight_speed_scale := 0.5
# Visual size multiplier; the world raises it with camera altitude for readability.
var size_scale := 1.0
# Tracers drawn per volley. A battle at RTS height cannot show every round of every company; the world
# lowers this with camera height (visual only: the rounds, hits and damage are simulated in full).
var round_budget := 12
var _seen: Array = []
var _rng := RandomNumberGenerator.new()
var _materials := {}
var _billboards := {} # Base material -> its shared billboard copy.
var _quad_mesh := QuadMesh.new()
var _wave_mesh := TorusMesh.new()
var fading := EffectOpacity.new()
var _streaks: MultiMesh
var _flashes: MultiMesh

func _ready() -> void:
	name = "ProjectileVisuals"
	_rng.seed = 1996
	var streak := ShaderMaterial.new()
	streak.shader = STREAK_SHADER
	_streaks = _batch(streak,true)
	var flash := _material(MUZZLE,Color.WHITE,true)
	flash.billboard_mode = BaseMaterial3D.BILLBOARD_ENABLED
	flash.billboard_keep_scale = true
	flash.vertex_color_use_as_albedo = true
	flash.vertex_color_is_srgb = true
	_flashes = _batch(flash,false)
	_materials.flash = _material(MUZZLE,Color("#ffd27a"),true)
	_materials.dirt = _material(DIRT,Color("#c9b48a"),false)
	_materials.smoke = _material(SMOKE,Color("#d8d4cb"),false)
	_materials.blast_smoke = _material(SMOKE,Color("#77726b"),false)
	_materials.fire = _material(SMOKE,Color("#ffbd60"),true)
	_materials.core = _material(MUZZLE,Color("#fff4d2"),true)
	# A soft native gradient gives explosions a readable hot centre; the narrow
	# muzzle texture stays reserved for gun flashes and the outer blast shape.
	var gradient := Gradient.new()
	gradient.offsets = PackedFloat32Array([0.0,0.2,0.65,1.0])
	gradient.colors = PackedColorArray([Color.WHITE,Color(1,1,1,0.95),Color(1,1,1,0.35),Color(1,1,1,0)])
	var glow := GradientTexture2D.new()
	glow.width = 64
	glow.height = 64
	glow.gradient = gradient
	glow.fill = GradientTexture2D.FILL_RADIAL
	glow.fill_from = Vector2(0.5,0.5)
	glow.fill_to = Vector2(1.0,0.5)
	_materials.blast_core = _material(glow,Color("#fff1c8"),true)
	_materials.wave = _material(null,Color(0.72,0.61,0.44,0.3),false)
	_wave_mesh.inner_radius = 0.86
	_wave_mesh.outer_radius = 1.0
	_wave_mesh.rings = 48
	_wave_mesh.ring_segments = 6

func _batch(material: Material, custom: bool) -> MultiMesh:
	var batch := MultiMesh.new()
	batch.transform_format = MultiMesh.TRANSFORM_3D
	batch.use_colors = true
	batch.use_custom_data = custom
	batch.mesh = _quad_mesh
	batch.instance_count = MAX_EFFECTS
	batch.visible_instance_count = 0
	var node := MultiMeshInstance3D.new()
	node.multimesh = batch
	node.material_override = material
	node.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	node.custom_aabb = AABB(Vector3.ONE*-100000.0,Vector3.ONE*200000.0) # Instances move every frame.
	add_child(node)
	return batch

func _material(texture: Texture2D, tint: Color, additive: bool) -> StandardMaterial3D:
	var material := StandardMaterial3D.new()
	material.albedo_texture = texture
	material.albedo_color = tint
	material.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	material.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	material.blend_mode = BaseMaterial3D.BLEND_MODE_ADD if additive else BaseMaterial3D.BLEND_MODE_MIX
	material.cull_mode = BaseMaterial3D.CULL_DISABLED
	material.no_depth_test = false
	return material

func count(kind: String) -> int:
	return effects.filter(func(effect): return effect.kind == kind).size()

# Cosmetic rounds are transient: loading or restarting must discard the old timeline.
func reset() -> void:
	for effect: Dictionary in effects:
		if effect.node != null: effect.node.free()
	effects.clear()
	if _streaks != null:
		_streaks.visible_instance_count = 0
		_flashes.visible_instance_count = 0
	_seen.clear()
	spawned_volleys = 0
	_rng.seed = 1996

func _flight_life(seconds: float) -> float:
	return maxf(seconds,0.05)/maxf(flight_speed_scale,0.001)

# `shots` is the model's live event list; `observed` filters what the player may see.
func update(shots: Array, observed: Callable, ground: Callable, _camera: Camera3D, delta: float) -> void:
	for shot: Dictionary in shots:
		if not _seen.any(func(old): return is_same(old,shot)) and observed.call(shot):
			_spawn_volley(shot,ground)
	_seen = shots.duplicate()
	_advance(delta,ground)

func _spawn_volley(shot: Dictionary, ground: Callable) -> void:
	if shot.get("anti_air",false):
		spawned_volleys += 1
		var start: Vector3 = ground.call(shot.from,4.0)
		var finish: Vector3 = ground.call(shot.to,40.0)
		var flight := _flight_life(0.3)
		_add("aa_missile",null,{"from":start,"to":finish,"life":flight,"size":1.5,"tint":_tint(shot.side)})
		_add("muzzle_smoke",_quad(_materials.smoke,true),{"at":start,"life":0.65,"size":1.2})
		for puff in 5:
			var fraction := (puff+1)/6.0
			_add("trail",_quad(_materials.smoke,true),{"at":start.lerp(finish,fraction),"life":0.5,"age":-flight*fraction,"size":0.65})
		return
	if shot.get("impact","") == "drone":
		_spawn_explosion(ground.call(shot.to,1.0),float(shot.get("visual_radius",10.0)))
		return
	spawned_volleys += 1
	var from: Vector2 = shot.from
	var to: Vector2 = shot.to
	var across := (to-from).orthogonal().normalized()
	_add("flash",null,{"at":ground.call(from,MUZZLE_LIFT),"life":FLASH_LIFE,"size":2.5 if shot.has("shell") else 1.0,"tint":Color("#ffd27a")})
	_add("flash_core",null,{"at":ground.call(from,MUZZLE_LIFT),"life":FLASH_LIFE*0.7,"size":1.3 if shot.has("shell") else 0.55,"tint":Color("#fff4d2")})
	# Shell bursts resolve immediately in the simulation; don't fabricate a rifle
	# volley and a second set of delayed impacts for an artillery event.
	if shot.has("shell"):
		return
	var heavy: bool = shot.get("weapon","light") == "heavy"
	var size := 1.7 if heavy else 0.8
	var direction: Vector3 = (ground.call(to,1.0)-ground.call(from,1.0)).normalized()
	_add("muzzle_smoke",_quad(_materials.smoke,true),{"at":ground.call(from,MUZZLE_LIFT),"life":0.65,"size":size,"drift":direction*3.0})
	var rounds: Array = shot.get("rounds",[])
	var drawn := mini(rounds.size(),round_budget)
	var flight := maxf(float(shot.get("flight",0.0)),0.05)
	# Short flights squeeze the bursts so no round has to fly much faster than the others.
	var last_lag := ROUND_STAGGER*(drawn-1)+BURST_PAUSE*((drawn-1)/BURST_ROUNDS)
	var squeeze := minf(1.0,flight*0.25/maxf(last_lag,0.001))
	for i in drawn:
		var start: Vector3 = ground.call(from+across*_rng.randf_range(-6.0,6.0)*spread,MUZZLE_LIFT)
		var land: Vector2 = rounds[i].to
		var finish: Vector3 = ground.call(land,0.4)
		var lag := (ROUND_STAGGER*i+BURST_PAUSE*(i/BURST_ROUNDS))*squeeze
		# Preserve muzzle stagger, but halve each round's previous visual travel speed.
		var visual_flight := _flight_life(flight-lag)
		_add("tracer",null,{"from":start,"to":finish,"land":land,"life":visual_flight,"age":-lag,"hit":rounds[i].hit,"size":size,"heavy":heavy,"tint":_tint(shot.side)})
		if heavy:
			for puff in 4:
				var fraction := (puff+1)/5.0
				_add("trail",_quad(_materials.smoke,true),{"at":start.lerp(finish,fraction),"life":0.45,"age":-lag-visual_flight*fraction,"size":0.7})
	if not rounds.is_empty():
		return
	for i in TRACERS_PER_VOLLEY:
		var start: Vector3 = ground.call(from+across*_rng.randf_range(-1.6,1.6)*spread,MUZZLE_LIFT)
		var land := to+Vector2(_rng.randf_range(-2.5,2.5),_rng.randf_range(-2.5,2.5))*spread
		var finish: Vector3 = ground.call(land,0.4)
		var travel := _flight_life(start.distance_to(finish)/tracer_speed)
		_add("tracer",null,{"from":start,"to":finish,"land":land,"life":travel,"age":-STAGGER*i,"tint":_tint(shot.side)})

func _tint(side: String) -> Color:
	return Color("#ffd24a") if side == "blue" else Color("#ff4a22")

func _spawn_explosion(at: Vector3, radius: float) -> void:
	_add("explosion",_quad(_materials.flash,true),{"at":at+Vector3.UP*radius*0.55,"life":0.24,"radius":radius})
	_add("blast_core",_quad(_materials.blast_core,true),{"at":at+Vector3.UP*radius*0.6,"life":0.10,"radius":radius})
	_add("fireball",_quad(_materials.fire,true),{"at":at+Vector3.UP*radius*0.55,"life":0.4,"radius":radius})
	_add("blast_dirt",_quad(_materials.dirt,true),{"at":at,"life":0.65,"radius":radius})
	var wave := MeshInstance3D.new()
	wave.mesh = _wave_mesh
	wave.material_override = _materials.wave
	wave.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	_add("blast_wave",wave,{"at":at,"life":0.4,"radius":radius})
	for i in 6:
		var angle := TAU*i/6.0
		var drift := Vector3(cos(angle)*radius*0.8,radius*(0.6+float(i%2)*0.25),sin(angle)*radius*0.8)
		_add("blast_smoke",_quad(_materials.blast_smoke,true),{"at":at+Vector3.UP*radius*0.6,"life":1.8,"radius":radius,"drift":drift})

func _add(kind: String, node: MeshInstance3D, data: Dictionary) -> void:
	if effects.size() >= MAX_EFFECTS:
		if node != null: node.free()
		return
	data.kind = kind
	data.node = node
	data.age = data.get("age",0.0)
	data.variation = _rng.randf_range(0.85,1.15)
	if node != null:
		node.visible = data.age >= 0
		if data.has("at"):
			node.position = data.at
		add_child(node)
	effects.append(data)

func _quad(material: StandardMaterial3D, billboard: bool) -> MeshInstance3D:
	var node := MeshInstance3D.new()
	node.mesh = _quad_mesh
	node.material_override = material
	node.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	if billboard:
		if not _billboards.has(material):
			var own: StandardMaterial3D = material.duplicate()
			own.billboard_mode = BaseMaterial3D.BILLBOARD_ENABLED
			own.billboard_keep_scale = true
			_billboards[material] = own
		node.material_override = _billboards[material]
	return node

func _advance(delta: float, ground: Callable) -> void:
	var streaks := 0
	var flashes := 0
	for i in range(effects.size()-1,-1,-1):
		var effect: Dictionary = effects[i]
		effect.age += delta
		var node: MeshInstance3D = effect.node
		if node != null: node.visible = effect.age >= 0
		if effect.age >= effect.life:
			if effect.kind == "tracer":
				_add("dirt",_quad(_materials.dirt,true),{"at":ground.call(effect.land,0.5),"life":DIRT_LIFE,"size":effect.get("size",1.0)})
				_add("smoke",_quad(_materials.smoke,true),{"at":ground.call(effect.land,0.8),"life":SMOKE_LIFE,"size":float(effect.get("size",1.0))*0.65})
				if effect.get("heavy",false):
					_add("flash",null,{"at":ground.call(effect.land,1.0),"life":0.12,"size":1.5,"tint":Color("#ffbd60")})
					for spark in 3:
						var angle := TAU*spark/3.0+float(effect.variation)
						_add("impact_spark",null,{"at":ground.call(effect.land,0.8),"life":0.18,
							"drift":Vector3(cos(angle)*9,8+spark*2,sin(angle)*9),"tint":Color("#ffcf8d")})
			if node != null: node.queue_free()
			effects.remove_at(i)
			continue
		if effect.age < 0:
			continue
		var t: float = effect.age/effect.life
		if node == null:
			if effect.kind in ["flash","flash_core"]:
				var width: float = lerpf(5.0,2.0,t)*size_scale*float(effect.get("size",1.0))
				_flashes.set_instance_transform(flashes,Transform3D(Basis.from_scale(Vector3.ONE*width),effect.at))
				var glow: Color = effect.tint*1.6 # Above 1 so the bloom picks it up.
				glow.a = 1.0-t*t
				_flashes.set_instance_color(flashes,glow)
				flashes += 1
			elif effect.kind == "impact_spark":
				effect.pos = effect.at+effect.drift*t
				effect.along = effect.drift.normalized()
				_streak(streaks,effect.pos,effect.along*1.5,effect.tint,1.0-t,0.35)
				streaks += 1
			else:
				var path: Vector3 = effect.to-effect.from
				effect.pos = effect.from.lerp(effect.to,t)
				effect.along = path.normalized()
				# Never longer than the distance already flown, so it does not trail behind the muzzle.
				var length := clampf(path.length()*t,1.0,maxf(path.length()/effect.life*STREAK_SECONDS,1.0))
				_streak(streaks,effect.pos,effect.along*length,effect.tint,1.0,float(effect.get("size",1.0)))
				streaks += 1
			continue
		var scale_factor := minf(size_scale,4.0)*float(effect.get("size",1.0))*float(effect.variation)
		match effect.kind:
			"dirt":
				node.position = effect.at+Vector3.UP*1.4*t*scale_factor
				node.scale = Vector3(lerpf(2.5,5.5,t),lerpf(2.0,4.0,t),1)*scale_factor
				node.transparency = t*t
			"smoke":
				node.position = effect.at+Vector3(0.9*t,2.5*t,-0.35*t)*scale_factor
				node.scale = Vector3.ONE*lerpf(3.0,7.0,t)*scale_factor
				node.transparency = lerpf(0.1,1.0,t*t)
			"muzzle_smoke", "trail":
				node.position = effect.at+effect.get("drift",Vector3.ZERO)*t+Vector3.UP*t*2.0
				node.scale = Vector3(lerpf(2.0,5.5,t),lerpf(1.5,4.0,t),1)*scale_factor
				node.transparency = lerpf(0.45,1.0,t)
			"explosion":
				node.scale = Vector3.ONE*float(effect.radius)*lerpf(1.6,2.6,t)
				node.transparency = t*t
			"blast_core":
				node.scale = Vector3.ONE*float(effect.radius)*lerpf(1.15,0.35,t)
				node.transparency = t*t
			"fireball":
				node.position = effect.at+Vector3.UP*float(effect.radius)*t*0.6
				node.scale = Vector3.ONE*float(effect.radius)*lerpf(1.0,2.0,t)
				node.transparency = t
			"blast_wave":
				var extent: float = float(effect.radius)*lerpf(0.3,2.1,t)
				node.scale = Vector3(extent,0.15,extent)
				node.transparency = t
			"blast_dirt":
				node.scale = Vector3.ONE*float(effect.radius)*lerpf(0.6,2.5,t)
				node.transparency = t*t
			"blast_smoke":
				node.position = effect.at+effect.drift*t
				node.scale = Vector3.ONE*float(effect.radius)*lerpf(1.6,3.8,t)*float(effect.variation)
				var opacity := clampf(float(effect.age)/0.18,0,1)*lerpf(0.75,0.0,t*t)
				node.transparency = 1.0-opacity
		fading.apply(node,1.0-node.transparency)
	_streaks.visible_instance_count = streaks
	_flashes.visible_instance_count = flashes

# `head` is the round's position; `streak` points back-to-front along its path.
func _streak(index: int, head: Vector3, streak: Vector3, tint: Color, opacity: float, size: float) -> void:
	var basis := Basis(Vector3.RIGHT,streak,Vector3.BACK) # The shader only reads the Y column and the centre.
	_streaks.set_instance_transform(index,Transform3D(basis,head-streak*0.5))
	tint.a = opacity
	_streaks.set_instance_color(index,tint)
	_streaks.set_instance_custom_data(index,Color(size,0,0,0))

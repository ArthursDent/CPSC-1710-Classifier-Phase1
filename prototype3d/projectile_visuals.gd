extends Node3D

# Render-only gunfire. A shot event with "rounds" (theatre direct fire) draws one
# tracer per simulated projectile, landing where that projectile lands. The trial
# halves visual flight speed: damage resolves on the original simulation clock,
# before the tracer arrives. Older shot
# events without rounds draw TRACERS_PER_VOLLEY tracers with a random spread. Nothing here is read
# back by the model, so hits, timers and AI are unchanged.
# Streaks, smoke/dust (with artillery geysers and smoke screens) and fire (with gun and blast flashes)
# are one MultiMesh each: effects add no nodes and no draw calls.
const STREAK_SHADER := preload("res://world/tracer.gdshader")
const FLIPBOOK := preload("res://world/flipbook.gdshader")
const FIRE_SHEET := preload("res://assets/third_party/unity_labs_vfx/explosion_5x5.png")
const SMOKE_SHEET := preload("res://assets/third_party/unity_labs_vfx/smoke_5x5.png")
const SCORCH := preload("res://world/scorch.gdshader")
const SCORCHES := 160 # Burn marks kept; the oldest is overwritten.
const LIGHTS := 6 # Brief flashes from heavy impacts and explosions; the oldest is reused.
const TRACERS_PER_VOLLEY := 3
const TRACER_SPEED := 140.0 # m/s; visual only, slowed so tracers read at RTS distance.
const STREAK_SECONDS := 0.04 # Streak length is the distance a round covers in this time.
const STAGGER := 0.045
const FLASH_LIFE := 0.07
const DIRT_LIFE := 0.35
const SMOKE_LIFE := 1.0
const MAX_EFFECTS := 900
const ROUND_STAGGER := 0.025 # Rounds leave in short bursts with a pause between them.
const BURST_ROUNDS := 4
const BURST_PAUSE := 0.08
const MUZZLE_LIFT := 1.3
const TRACER_EVERY := 3 # One round in three is a tracer; the rest fly unseen but still kick up their impact.
const SHELL_LIFE := 0.55 # Matches the simulation's HE burst; the visual layers outlast it a little.

var effects: Array[Dictionary] = []
var spawned_volleys := 0
# Shot coordinates per metre: 1 for the metre-based trial, 0.24 for theatre map units.
var spread := 1.0
var tracer_speed := TRACER_SPEED
# Presentation trial only. 1.0 restores the previous travel time; combat never reads this.
var flight_speed_scale := 0.5
# Visual size multiplier; the world raises it with camera altitude for readability.
var size_scale := 1.0
var airborne_lift := 40.0
var fixed_wing_lift := 150.0
# Tracers drawn per volley. A battle at RTS height cannot show every round of every company; the world
# lowers this with camera height (visual only: the rounds, hits and damage are simulated in full).
var round_budget := 12
var _seen: Array = []
var _rng := RandomNumberGenerator.new()
var _quad_mesh := QuadMesh.new()
var _streaks: MultiMesh
var _smoke: MultiMesh
var _fire: MultiMesh
var _lights: Array[Dictionary] = []
var _scorch: MultiMesh
var scorched := 0
var _bursts: Array = [] # Shell effects already marked.
var _clouds: Array = [] # Live smoke screens, drawn each frame from the simulation's remaining time.
var _metres := 1.0

func _ready() -> void:
	name = "ProjectileVisuals"
	_rng.seed = 1996
	var streak := ShaderMaterial.new()
	streak.shader = STREAK_SHADER
	_streaks = _batch(streak,true)
	var drifting := flipbook(SMOKE_SHEET)
	drifting.set_shader_parameter("brightness",1.6) # The sheet is a dark grey on its own.
	_smoke = _batch(drifting,true)
	var burning := flipbook(FIRE_SHEET)
	burning.set_shader_parameter("brightness",0.75) # ACES and bloom wash a fresh blast out to white.
	burning.set_shader_parameter("glow",1.5)
	burning.render_priority = 1 # Fire reads through the smoke around it.
	_fire = _batch(burning,true)
	var burnt := ShaderMaterial.new()
	burnt.shader = SCORCH
	burnt.render_priority = -1 # Under smoke, fire and tracers.
	_scorch = _batch(burnt,false)
	_scorch.instance_count = SCORCHES
	_scorch.visible_instance_count = 0
	for i in LIGHTS:
		var lamp := OmniLight3D.new()
		lamp.visible = false
		add_child(lamp)
		_lights.append({"node":lamp,"left":0.0,"life":1.0,"energy":0.0})

static func flipbook(sheet: Texture2D) -> ShaderMaterial:
	var material := ShaderMaterial.new()
	material.shader = FLIPBOOK
	material.set_shader_parameter("sheet",sheet)
	return material

func _light(at: Vector3, reach: float, energy: float, life: float) -> void:
	var slot: Dictionary = _lights[0]
	for other: Dictionary in _lights:
		if other.left < slot.left: slot = other
	slot.left = life
	slot.life = life
	slot.energy = energy
	var lamp: OmniLight3D = slot.node
	lamp.position = at
	lamp.omni_range = reach
	lamp.light_color = Color("#ffb468")
	lamp.light_energy = energy
	lamp.visible = true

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

func count(kind: String) -> int:
	return effects.filter(func(effect): return effect.kind == kind).size()

# Cosmetic rounds are transient: loading or restarting must discard the old timeline.
func reset() -> void:
	effects.clear()
	if _streaks != null:
		for batch: MultiMesh in [_streaks,_smoke,_fire,_scorch]: batch.visible_instance_count = 0
	scorched = 0
	_bursts.clear()
	_clouds.clear()
	for slot: Dictionary in _lights:
		slot.left = 0.0
		slot.node.visible = false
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

func shot_lift(shot: Dictionary, origin: bool) -> float:
	if not shot.get("airborne" if origin else "air_target",false):
		return MUZZLE_LIFT if origin else 0.4
	var variant: String = shot.get("airframe" if origin else "target_airframe","")
	return fixed_wing_lift if variant in ["f18","c130"] else airborne_lift

func _spawn_volley(shot: Dictionary, ground: Callable) -> void:
	if shot.get("impact","") == "vehicle_death":
		var at: Vector3 = ground.call(shot.to,1.0)
		var radius := float(shot.get("visual_radius",6.0))
		_spawn_explosion(at,radius)
		scorch(shot.to,radius,ground)
		for i in 10:
			_add("blast_smoke",{"at":at+Vector3.UP*radius*0.5,"life":5.0,"age":-float(i)*0.22,"radius":radius*0.65,"drift":Vector3(radius*0.3,radius*2.5,0)})
		return
	if shot.get("anti_air",false):
		spawned_volleys += 1
		var start: Vector3 = ground.call(shot.from,4.0)
		var finish: Vector3 = ground.call(shot.to,40.0)
		var flight := _flight_life(0.3)
		_add("aa_missile",{"from":start,"to":finish,"life":flight,"size":1.5,"tint":_tint(shot.side)})
		_add("muzzle_smoke",{"at":start,"life":0.65,"size":1.2})
		for puff in 5:
			var fraction := (puff+1)/6.0
			_add("trail",{"at":start.lerp(finish,fraction),"life":0.5,"age":-flight*fraction,"size":0.65})
		return
	if shot.get("impact","") == "drone":
		_spawn_explosion(ground.call(shot.to,1.0),float(shot.get("visual_radius",10.0)))
		scorch(shot.to,float(shot.get("visual_radius",10.0))*0.7,ground)
		return
	spawned_volleys += 1
	var from: Vector2 = shot.from
	var to: Vector2 = shot.to
	var muzzle_lift := shot_lift(shot,true)
	var target_lift := shot_lift(shot,false)
	var across := (to-from).orthogonal().normalized()
	_add("flash",{"at":ground.call(from,muzzle_lift),"life":FLASH_LIFE,"size":2.5 if shot.has("shell") else 1.0,"tint":Color("#ffd27a")})
	_add("flash_core",{"at":ground.call(from,muzzle_lift),"life":FLASH_LIFE*0.7,"size":1.3 if shot.has("shell") else 0.55,"tint":Color("#fff4d2")})
	# Shell bursts resolve immediately in the simulation; don't fabricate a rifle
	# volley and a second set of delayed impacts for an artillery event.
	if shot.has("shell"):
		_add("dirt",{"at":ground.call(from,0.5),"life":0.6,"size":2.2}) # The blast kicks dust off the ground at the gun.
		_add("muzzle_smoke",{"at":ground.call(from,MUZZLE_LIFT),"life":1.2,"size":2.0,"drift":Vector3.UP*2.0})
		if shot.shell == "HE" and float(shot.get("flight",0.0)) > 0.0:
			_spawn_shell_round(shot,ground)
		return
	var heavy: bool = shot.get("weapon","light") == "heavy"
	var size := 1.7 if heavy else 0.8
	var direction: Vector3 = (ground.call(to,target_lift)-ground.call(from,muzzle_lift)).normalized()
	_add("muzzle_smoke",{"at":ground.call(from,muzzle_lift),"life":0.65,"size":size,"drift":direction*3.0})
	var rounds: Array = shot.get("rounds",[])
	var drawn := mini(rounds.size(),round_budget)
	var flight := maxf(float(shot.get("flight",0.0)),0.05)
	# Short flights squeeze the bursts so no round has to fly much faster than the others.
	var last_lag := ROUND_STAGGER*(drawn-1)+BURST_PAUSE*((drawn-1)/BURST_ROUNDS)
	var squeeze := minf(1.0,flight*0.25/maxf(last_lag,0.001))
	for i in drawn:
		var start: Vector3 = ground.call(from+across*_rng.randf_range(-6.0,6.0)*spread,muzzle_lift)
		var land: Vector2 = rounds[i].to
		var finish: Vector3 = ground.call(land,target_lift)
		var lag := (ROUND_STAGGER*i+BURST_PAUSE*(i/BURST_ROUNDS))*squeeze
		# Preserve muzzle stagger, but halve each round's previous visual travel speed.
		var visual_flight := _flight_life(flight-lag)
		_add("tracer",{"from":start,"to":finish,"land":land,"life":visual_flight,"age":-lag,"hit":rounds[i].hit,"size":size,"heavy":heavy,"tint":_tint(shot.side),"lit":i%TRACER_EVERY == 0})
		if heavy and i%TRACER_EVERY == 0:
			for puff in 4:
				var fraction := (puff+1)/5.0
				_add("trail",{"at":start.lerp(finish,fraction),"life":0.45,"age":-lag-visual_flight*fraction,"size":0.7})
	if not rounds.is_empty():
		return
	for i in TRACERS_PER_VOLLEY:
		var start: Vector3 = ground.call(from if shot.get("airborne",false) else from+across*_rng.randf_range(-1.6,1.6)*spread,muzzle_lift)
		var land := to+Vector2(_rng.randf_range(-2.5,2.5),_rng.randf_range(-2.5,2.5))*spread
		var finish: Vector3 = ground.call(land,target_lift)
		var travel := _flight_life(start.distance_to(finish)/tracer_speed)
		_add("tracer",{"from":start,"to":finish,"land":land,"life":travel,"age":-STAGGER*i,"tint":_tint(shot.side),"lit":i%TRACER_EVERY == 0})

# A mortar or artillery round lobbed over its whole flight, landing as the simulation's burst appears.
func _spawn_shell_round(shot: Dictionary, ground: Callable) -> void:
	var start: Vector3 = ground.call(shot.from,MUZZLE_LIFT)
	var finish: Vector3 = ground.call(shot.to,0.4)
	var flight := float(shot.flight)
	var lob := clampf(start.distance_to(finish)*0.3,8.0,150.0)
	_add("shell_round",{"from":start,"to":finish,"life":flight,"lob":lob,"size":1.0})
	for puff in 8: # Faint grey vapour along the arc.
		var fraction := (puff+1)/9.0
		var at := start.lerp(finish,fraction)+Vector3.UP*lob*4.0*fraction*(1.0-fraction)
		_add("trail",{"at":at,"life":1.2,"age":-flight*fraction,"size":0.5})

func _tint(side: String) -> Color:
	return Color("#ffd9a8") if side == "blue" else Color("#d8673e") # Incandescent amber-white; muted red-orange.

# Marks the ground under each new HE burst. `radius` of an effect is in map units.
func shells(bursts: Array, ground: Callable, metres: float) -> void:
	for burst: Dictionary in bursts:
		if burst.type != "smoke" and not _bursts.any(func(old): return is_same(old,burst)):
			scorch(burst.position,float(burst.radius)*metres*0.6,ground)
			_spawn_shell_burst(ground.call(burst.position,0.0),float(burst.radius)*metres)
	_bursts = bursts.duplicate()
	_clouds = bursts.filter(func(burst): return burst.type == "smoke")
	_metres = metres

# An HE impact: a brief ground-level flash, a dark earth geyser that rises and collapses, and drifting smoke.
func _spawn_shell_burst(at: Vector3, radius: float) -> void:
	_add("det_flash",{"at":at+Vector3.UP*radius*0.2,"life":0.12,"radius":radius})
	_light(at+Vector3.UP*radius*0.5,radius*3.0,6.0,0.25)
	_add("geyser",{"at":at,"life":SHELL_LIFE*1.6,"radius":radius})
	_add("geyser",{"at":at+Vector3(_rng.randf_range(-0.3,0.3),0,_rng.randf_range(-0.3,0.3))*radius,"life":SHELL_LIFE*1.3,"age":-0.04,"radius":radius*0.65})
	var heading := _rng.randf()*TAU
	for i in 3:
		var angle := heading+i*2.1+_rng.randf_range(-0.5,0.5)
		var reach := radius*_rng.randf_range(0.25,0.7)
		var drift := Vector3(cos(angle)*reach,radius*_rng.randf_range(0.2,0.55),sin(angle)*reach)
		_add("blast_smoke",{"at":at+Vector3.UP*radius*0.3,"life":1.3,"age":-0.06*(i+1),"radius":radius*0.45,"drift":drift,
			"tint":Color("#77736c") if i != 1 else Color("#9a8358")})

# A burn mark of `radius` metres at map point `point`, tilted to the ground there.
func scorch(point: Vector2, radius: float, ground: Callable) -> void:
	var reach := radius*spread
	var east: Vector3 = ground.call(point+Vector2(reach,0),0.0)-ground.call(point-Vector2(reach,0),0.0)
	var south: Vector3 = ground.call(point+Vector2(0,reach),0.0)-ground.call(point-Vector2(0,reach),0.0)
	var up := south.cross(east).normalized()
	var across := east.normalized()
	var index := scorched%SCORCHES
	# The quad stands in XY: its normal is Z.
	_scorch.set_instance_transform(index,Transform3D(Basis(across,up.cross(across),up).scaled_local(Vector3(radius*2.0,radius*2.0,1.0)),ground.call(point,0.35)))
	_scorch.set_instance_color(index,Color(_rng.randf(),0,0))
	scorched += 1
	_scorch.visible_instance_count = mini(scorched,SCORCHES)

func _spawn_explosion(at: Vector3, radius: float) -> void:
	_add("det_flash",{"at":at+Vector3.UP*radius*0.3,"life":0.14,"radius":radius})
	_add("fireball",{"at":at+Vector3.UP*radius*0.55,"life":1.3,"radius":radius})
	_add("blast_dirt",{"at":at,"life":0.65,"radius":radius})
	_light(at+Vector3.UP*radius,radius*7.0,6.0,0.3)
	for i in 6:
		var angle := TAU*i/6.0
		var drift := Vector3(cos(angle)*radius*0.8,radius*(0.6+float(i%2)*0.25),sin(angle)*radius*0.8)
		_add("blast_smoke",{"at":at+Vector3.UP*radius*0.6,"life":1.8,"radius":radius,"drift":drift})

func _add(kind: String, data: Dictionary) -> void:
	if effects.size() >= MAX_EFFECTS:
		return
	data.kind = kind
	data.age = data.get("age",0.0)
	data.variation = _rng.randf_range(0.85,1.15)
	effects.append(data)

func _advance(delta: float, ground: Callable) -> void:
	var streaks := 0
	var puffs := 0
	var fires := 0
	for slot: Dictionary in _lights:
		if slot.left <= 0.0: continue
		slot.left -= delta
		slot.node.visible = slot.left > 0.0
		slot.node.light_energy = slot.energy*clampf(slot.left/slot.life,0.0,1.0)
	for i in range(effects.size()-1,-1,-1):
		var effect: Dictionary = effects[i]
		effect.age += delta
		if effect.age >= effect.life:
			if effect.kind == "tracer":
				_add("dirt",{"at":ground.call(effect.land,0.5),"life":DIRT_LIFE,"size":effect.get("size",1.0)})
				_add("smoke",{"at":ground.call(effect.land,0.8),"life":SMOKE_LIFE,"size":float(effect.get("size",1.0))*0.65})
				if effect.get("heavy",false):
					_add("flash",{"at":ground.call(effect.land,1.0),"life":0.12,"size":1.5,"tint":Color("#ffbd60")})
					_light(ground.call(effect.land,2.5),18.0,3.0,0.12)
					for spark in 3:
						var angle := TAU*spark/3.0+float(effect.variation)
						_add("impact_spark",{"at":ground.call(effect.land,0.8),"life":0.18,
							"drift":Vector3(cos(angle)*9,8+spark*2,sin(angle)*9),"tint":Color("#ffcf8d")})
			effects.remove_at(i)
			continue
		if effect.age < 0:
			continue
		var t: float = effect.age/effect.life
		var scale_factor := minf(size_scale,4.0)*float(effect.get("size",1.0))*float(effect.variation)
		var mirrored := 1.0 if effect.variation > 1.0 else 0.0
		if effect.kind == "fireball":
			var span: float = float(effect.radius)*lerpf(2.6,3.6,t)
			_puff(_fire,fires,effect.at+Vector3.UP*float(effect.radius)*t*0.6,Vector2(span,span),
				t*0.9,Color(1,1,1,1.0-smoothstep(0.6,1.0,t)),mirrored)
			fires += 1
		elif effect.kind in ["flash","flash_core"]:
			# Gun flash: the opening frames of the fire sheet, so it flickers instead of holding a static star.
			var width: float = lerpf(6.5,2.6,t)*size_scale*float(effect.get("size",1.0))
			_puff(_fire,fires,effect.at,Vector2(width,width*0.8),t*0.3,Color(effect.tint,1.0-t*t),mirrored)
			fires += 1
		elif effect.kind == "det_flash":
			var radius: float = effect.radius
			_puff(_fire,fires,effect.at,Vector2(radius*lerpf(1.3,1.9,t),radius*lerpf(0.8,1.2,t)),t*0.35,Color(1,1,1,1.0-t*t),mirrored)
			fires += 1
		elif effect.kind in ["dirt","smoke","muzzle_smoke","trail","blast_dirt","blast_smoke","geyser","shell_round"]:
			var at: Vector3 = effect.get("at",Vector3.ZERO)
			var size := Vector2.ONE
			var progress := t
			var tint := Color("#d8d4cb")
			match effect.kind:
				"dirt":
					at += Vector3.UP*1.4*t*scale_factor
					size = Vector2(lerpf(4.0,8.0,t),lerpf(3.5,6.5,t))*scale_factor
					progress = t*0.6
					tint = Color(Color("#c0a374"),1.0-t*t)
				"smoke":
					at += Vector3(0.9*t,2.5*t,-0.35*t)*scale_factor
					size = Vector2.ONE*lerpf(5.0,10.0,t)*scale_factor
					progress = lerpf(0.2,1.0,t)
					tint.a = lerpf(0.8,0.0,t*t)
				"muzzle_smoke", "trail":
					at += effect.get("drift",Vector3.ZERO)*t+Vector3.UP*t*2.0
					size = Vector2(lerpf(3.5,8.0,t),lerpf(3.0,6.0,t))*scale_factor
					progress = lerpf(0.4,1.0,t)
					tint.a = lerpf(0.55,0.0,t)
				"blast_dirt":
					size = Vector2.ONE*float(effect.radius)*lerpf(1.2,3.4,t)
					progress = t*0.7
					tint = Color(Color("#a98c62"),1.0-t*t)
				"blast_smoke":
					at += effect.drift*t
					size = Vector2.ONE*float(effect.radius)*lerpf(1.8,4.2,t)*float(effect.variation)
					progress = lerpf(0.2,1.0,t)
					tint = Color(effect.get("tint",Color("#8d8780")),clampf(float(effect.age)/0.18,0,1)*lerpf(0.6,0.0,t*t))
				"geyser":
					# Earth and debris thrown straight up: full height in the first third, then it slumps and thins.
					var radius: float = float(effect.radius)*float(effect.variation)
					var height := radius*1.5*sin(minf(t/0.33,1.0)*PI*0.5)*(1.0-0.45*smoothstep(0.35,1.0,t))
					size = Vector2(radius*lerpf(0.45,0.9,t),maxf(height,radius*0.2))*1.4 # The sheet leaves a margin.
					at += Vector3.UP*height*0.5
					progress = lerpf(0.05,0.6,t)
					tint = Color(Color("#6f6455"),0.95*(1.0-smoothstep(0.55,1.0,t)))
				"shell_round":
					# A small dark round, not a glowing streak: too small to bloom.
					at = effect.from.lerp(effect.to,t)+Vector3.UP*float(effect.lob)*4.0*t*(1.0-t)
					size = Vector2.ONE*1.6*scale_factor
					progress = 0.0
					tint = Color("#2e2b27")
			_puff(_smoke,puffs,at,size,progress,tint,mirrored)
			puffs += 1
		elif effect.kind == "impact_spark":
			effect.pos = effect.at+effect.drift*t
			effect.along = effect.drift.normalized()
			_streak(streaks,effect.pos,effect.along*1.5,effect.tint,1.0-t,0.35)
			streaks += 1
		elif effect.get("lit",true): # Tracers (only the lit rounds) and missiles.
			var path: Vector3 = effect.to-effect.from
			effect.pos = effect.from.lerp(effect.to,t)
			effect.along = path.normalized()
			# Never longer than the distance already flown, so it does not trail behind the muzzle.
			var length := clampf(path.length()*t,1.0,maxf(path.length()/effect.life*STREAK_SECONDS,1.0))
			_streak(streaks,effect.pos,effect.along*length,effect.tint,1.0,float(effect.get("size",1.0)))
			streaks += 1
	for cloud: Dictionary in _clouds:
		puffs = _cloud(cloud,ground,puffs)
	_streaks.visible_instance_count = streaks
	_smoke.visible_instance_count = puffs
	_fire.visible_instance_count = fires

# A smoke screen: seven billowing plumes driven by the simulation's remaining time, so it lasts exactly as long.
func _cloud(effect: Dictionary, ground: Callable, puffs: int) -> int:
	var radius: float = float(effect.radius)*_metres
	var age := maxf(0.0,8.0-float(effect.remaining))
	var fade := clampf(float(effect.remaining)/1.5,0.0,1.0)
	var build := clampf(age/0.45,0.0,1.0)
	var centre: Vector3 = ground.call(effect.position,0.5)
	for i in 7:
		if puffs >= MAX_EFFECTS: break
		var angle := float(i)*TAU/6.0
		var spread := 0.0 if i == 6 else radius*0.45*build
		var variation := 0.88+float(i%3)*0.11
		var at := centre+Vector3(cos(angle)*spread+sin(age*0.5+i)*radius*0.025,radius*(0.12+build*(0.2+float(i%3)*0.12)),sin(angle)*spread)
		var size := Vector2(radius*(0.7+build*0.4),radius*(0.65+build*0.65))*variation*1.4 # The sheet leaves a margin.
		var progress := 0.55+0.15*sin(age*0.4+i)
		if effect.remaining < 1.5: progress = lerpf(1.0,progress,fade)
		_puff(_smoke,puffs,at,size,progress,Color(Color("#f2f1e6") if i%2 == 0 else Color("#cfcec4"),fade*0.8),0.0)
		puffs += 1
	return puffs

func _puff(batch: MultiMesh, index: int, at: Vector3, size: Vector2, progress: float, tint: Color, mirrored: float) -> void:
	batch.set_instance_transform(index,Transform3D(Basis.from_scale(Vector3(size.x,size.y,1)),at))
	batch.set_instance_color(index,tint)
	batch.set_instance_custom_data(index,Color(progress,mirrored,0,0))

# `head` is the round's position; `streak` points back-to-front along its path.
func _streak(index: int, head: Vector3, streak: Vector3, tint: Color, opacity: float, size: float) -> void:
	var basis := Basis(Vector3.RIGHT,streak,Vector3.BACK) # The shader only reads the Y column and the centre.
	_streaks.set_instance_transform(index,Transform3D(basis,head-streak*0.5))
	tint.a = opacity
	_streaks.set_instance_color(index,tint)
	_streaks.set_instance_custom_data(index,Color(size,0,0,0))

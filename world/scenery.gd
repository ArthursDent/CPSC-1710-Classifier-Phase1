extends RefCounted

# Authored Blender scenery: mixed conifers/broadleaf trees, rocks, cliffs, grass and shrubs.
# Original procedural/scanned assets remain available for controlled art comparisons. Everything is MultiMesh: one instance per mesh variant, and
# the ground cover is split into chunks with a short visibility range so only nearby tufts draw.
# Rock footprints are exported to the battlefield router; foliage remains render-only.
const World = preload("res://shared/world.gd")
const Map = preload("res://shared/two_site_map.gd")
const Landforms = preload("res://shared/landforms.gd")
const TreeBuilder = preload("res://world/tree_builder.gd")
const Assets = preload("res://world/scenery_assets.gd")
const Ridge = preload("res://world/ridge_outcrops.gd")
# [kind, legacy shape seed, height in metres] for each authored tree variant; a
# placed tree's height varies by the 0.8-1.35 size factor of its spot.
const TREES := [["conifer",1,13.5],["conifer",2,12.5],["conifer",3,10.5],["broadleaf",4,9.5]]
const TREE_NEAR_RANGE := 380.0
const ROCK_DIR := "res://assets/third_party/polyhaven_rocks/"
const ROCKS := ["rock_07","rock_09","stone_01","boulder_01"]
const ROCK_NEAR_RANGE := 700.0
const ROCK_SHADER := "res://world/rock.gdshader"
const COVER := [["grass_large",2.2],["grass",1.8],["plant_bush",2.4],["plant_bushSmall",1.6]]
# Open-ground grass is built from photo sprigs instead of the first two (Kenney) entries; the entries'
# second value is the tuft height in metres. Authored foliage replaces the procedural comparison meshes.
const GRASS_ATLAS := "res://assets/third_party/ambientcg/grass_sprigs.png"
const GRASS_SHADER := "res://world/grass.gdshader"
const GRASS_SIZES := [2.6,1.9]
const GRASS_PER_CANDIDATE := 3 # Tufts per open-ground candidate (density).
const GRASS_CARDS := 12
const FIELD_GRASSES := [
	{"name":"MeadowGrass","sprigs":[0,2,7],"height":0.65,"width":1.6,"spread":0.85,"lean":0.5,"dry":0.0,"cool":0.0},
	{"name":"BlueFescue","sprigs":[3,6,8],"height":0.55,"width":2.0,"spread":0.56,"lean":0.65,"dry":0.0,"cool":0.85},
	{"name":"Bunchgrass","sprigs":[1,4,5],"height":1.12,"width":1.05,"spread":0.40,"lean":0.38,"dry":0.85,"cool":0.0},
]
# Where each sprig's root sits across its atlas cell (0..1), cells in reading order.
const SPRIG_ROOT := [0.53,0.52,0.49,0.72,0.52,0.52,0.50,0.51,0.49]
static var _grass_material: ShaderMaterial
const COVER_SPACING := 9.0 # Metres between ground-cover candidates.
const COVER_CHUNK := 500.0 # Metres per ground-cover chunk.
const COVER_NEAR_RANGE := 180.0
const COVER_RANGE := 420.0 # Metres from the camera at which ground cover disappears.
const ROCK_RANGE := 5000.0
const TREE_RANGE := 2200.0
const FAR_TILE := 2000.0 # Metres per far-layer tile: from far off a whole tile is on screen at once, so finer chunks only add draw calls.

# [chunk, variant] -> transforms regrouped into [FAR_TILE tile, variant] -> transforms, for the far (light-mesh) layers.
static func far_tiles(chunks: Dictionary) -> Dictionary:
	var tiles := {}
	for key: Array in chunks:
		for placed: Transform3D in chunks[key]:
			tiles.get_or_add([Vector2i((Vector2(placed.origin.x,placed.origin.z)/FAR_TILE).floor()),key[1]],[]).append(placed)
	return tiles


static func layer(parent: Node3D, name: String, mesh: Mesh, transforms: Array, range_end: float) -> MultiMeshInstance3D:
	var multi := MultiMesh.new()
	multi.transform_format = MultiMesh.TRANSFORM_3D
	multi.mesh = mesh
	multi.instance_count = transforms.size()
	for i in transforms.size():
		multi.set_instance_transform(i,transforms[i])
	var node := MultiMeshInstance3D.new()
	node.name = name
	node.multimesh = multi
	node.visibility_range_end = range_end
	node.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF if range_end <= COVER_RANGE else GeometryInstance3D.SHADOW_CASTING_SETTING_ON
	parent.add_child(node)
	return node

# Trees for the given ground spots (origin on the terrain, yaw and a 0.8-1.35 size factor in the
# basis); spot i goes to variant i % TREES.size(). Placement is chunked: each chunk draws the full mesh
# up to TREE_NEAR_RANGE and a light one beyond it. Returns the near layers (they hold every spot once).
static func trees(parent: Node3D, spots: Array[Transform3D], prefix := "Woods", authored := true) -> Array[MultiMeshInstance3D]:
	parent.set_meta("scenery_trees_"+prefix,spots)
	var chunks := {} # Vector2i -> Array of per-variant transform arrays
	for i in spots.size():
		var origin := spots[i].origin
		var key := Vector2i(floori(origin.x/COVER_CHUNK),floori(origin.z/COVER_CHUNK))
		if not chunks.has(key):
			chunks[key] = []
			for v in TREES.size():
				chunks[key].append([])
		var variant := i%TREES.size()
		chunks[key][variant].append(Transform3D(spots[i].basis.scaled(Vector3.ONE*TREES[variant][2]),origin))
	var meshes := []
	for v in TREES.size():
		var entry: Array = TREES[v]
		var imported := Assets.tree(v) if authored else {}
		meshes.append([imported.near,imported.far] if authored else [TreeBuilder.build(entry[0],entry[1],0),TreeBuilder.build(entry[0],entry[1],1)])
	var layers: Array[MultiMeshInstance3D] = []
	for key: Vector2i in chunks:
		for v in TREES.size():
			var placed: Array = chunks[key][v]
			if placed.is_empty():
				continue
			var near := layer(parent,"%s_%d_%d_%d_near" % [prefix,key.x,key.y,v],meshes[v][0],placed,TREE_NEAR_RANGE)
			near.visibility_range_end_margin = 60.0
			layers.append(near)
			var far := layer(parent,"%s_%d_%d_%d_far" % [prefix,key.x,key.y,v],meshes[v][1],placed,TREE_RANGE)
			far.visibility_range_begin = TREE_NEAR_RANGE
			far.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
			far.visibility_range_begin_margin = 60.0
	return layers

# Authored boulders; the decimated Poly Haven meshes remain only for performance comparisons.
# Big ones are scattered over the mountains and foothills, a few loose ones in the open. Placement is
# chunked so each chunk draws the detailed mesh up to ROCK_NEAR_RANGE and the light one beyond it.
static var _rock_meshes := {}

static func rock_meshes(id: String, authored := true) -> Dictionary:
	if authored:
		return Assets.pair("boulder_%02d" % (ROCKS.find(id)+1))
	if not _rock_meshes.has(id):
		var near: Mesh = load("%s%s/%s_near.res" % [ROCK_DIR,id,id])
		var far: Mesh = load("%s%s/%s_far.res" % [ROCK_DIR,id,id])
		var size := near.get_aabb().size
		# Re-skin with the stone shader, keeping the scan's own maps.
		var source := near.surface_get_material(0) as BaseMaterial3D
		var material := ShaderMaterial.new()
		material.shader = load(ROCK_SHADER)
		material.set_shader_parameter("albedo_map",source.albedo_texture)
		material.set_shader_parameter("normal_map",source.normal_texture)
		material.set_shader_parameter("arm_map",source.orm_texture if source.orm_texture != null else source.roughness_texture)
		near.surface_set_material(0,material)
		far.surface_set_material(0,material)
		_rock_meshes[id] = {"near":near,"far":far,"extent":maxf(maxf(size.x,size.y),size.z)}
	return _rock_meshes[id]

static func rocks(parent: Node3D, height_at: Callable, rng: RandomNumberGenerator, ridge_trial := true, authored := true) -> int:
	parent.set_meta("rock_footprints",[])
	parent.set_meta("scenery_rock_seed",rng.seed)
	parent.set_meta("scenery_rock_state",rng.state)
	var chunks := {} # Vector2i -> Array of buckets (one per rock variant)
	var count := 0
	var step := 7.0 # Map units between candidates.
	var y := World.BOUNDS.position.y
	while y < World.BOUNDS.end.y:
		var x := World.BOUNDS.position.x
		while x < World.BOUNDS.end.x:
			var spot := Vector2(x,y)+Vector2(rng.randf(),rng.randf())*step
			var ground := World.terrain_at(spot)
			var near_mountain := ground == "Mountain" or World.terrain_at(spot+Vector2(10,0)) == "Mountain" or World.terrain_at(spot-Vector2(10,0)) == "Mountain"
			var hill_str := Landforms.hill_strength(spot) if ground == "Hills" else 0.0
			var hill_chance := 0.38 if hill_str > 0.78 else (0.14 if hill_str > 0.42 else 0.025)
			var chance := 0.62 if ground == "Mountain" else (0.28 if near_mountain else (hill_chance if ground == "Hills" else (0.010 if ground == "Open" else 0.0)))
			if rng.randf() < chance:
				var m := World.to_metres(spot)
				var size := rng.randf_range(9.0,23.0) if near_mountain else (rng.randf_range(7.5,14.5) if hill_str > 0.78 else (rng.randf_range(3.6,8.2) if ground == "Hills" else rng.randf_range(1.5,3.4)))
				var variant := rng.randi()%ROCKS.size()
				# Consume the same random draws in both art variants so all other
				# scenery keeps its existing seeded placement.
				var rotation := Vector3(rng.randf_range(-0.2,0.2),rng.randf()*TAU,rng.randf_range(-0.2,0.2))
				var custom: bool = ridge_trial and Ridge.contains(spot)
				var cliff: bool = custom and authored and (int(spot.x/step)+int(spot.y/step))%3 == 0
				var info := Assets.pair("cliff_%02d" % (variant+1)) if cliff else (Ridge.meshes(variant) if custom else rock_meshes(ROCKS[variant],authored))
				var strike := Ridge.strike_yaw(m,height_at,rotation.x*1.1,PI*0.5) if (near_mountain or hill_str > 0.35) else rotation.y
				var basis := Basis.from_euler(Vector3(rotation.x*0.5,strike,rotation.z*0.5)).scaled(Vector3(1.25 if hill_str > 0.65 else 1.0,1.0,0.85 if hill_str > 0.65 else 1.0)*(size/info.extent))
				var placed := Transform3D(basis,Vector3(m.x,height_at.call(m)-size*0.10,m.y))
				if custom:
					var ridge_yaw := Ridge.strike_yaw(m,height_at,rotation.x*1.1,PI*0.5 if cliff else 0.0)
					placed = Ridge.transform(m,size*2.05,ridge_yaw,info.extent,height_at)
					variant += ROCKS.size()+(Ridge.VARIANTS if cliff else 0)
				var key := Vector2i(floori(m.x/COVER_CHUNK),floori(m.y/COVER_CHUNK))
				if not chunks.has(key):
					chunks[key] = []
					for i in ROCKS.size()+Ridge.VARIANTS*2:
						chunks[key].append([])
				chunks[key][variant].append(placed)
				register_rock(parent,info.near,placed)
				count += 1
			x += step
		y += step
	for key: Vector2i in chunks:
		for i in ROCKS.size()+Ridge.VARIANTS*2:
			var placed: Array = chunks[key][i]
			if placed.is_empty():
				continue
			var custom: bool = i >= ROCKS.size()
			var cliff: bool = i >= ROCKS.size()+Ridge.VARIANTS
			var info := Assets.pair("cliff_%02d" % (i-ROCKS.size()-Ridge.VARIANTS+1)) if cliff else (Ridge.meshes(i-ROCKS.size()) if custom else rock_meshes(ROCKS[i],authored))
			var name := "Ridge_%d_%d_%d" % [key.x,key.y,i-ROCKS.size()] if custom else "Rocks_%d_%d_%s" % [key.x,key.y,ROCKS[i]]
			var near := layer(parent,name+"_near",info.near,placed,ROCK_NEAR_RANGE)
			near.visibility_range_end_margin = 60.0
			var far := layer(parent,name+"_far",info.far,placed,ROCK_RANGE)
			far.visibility_range_begin = ROCK_NEAR_RANGE
			far.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
			far.visibility_range_begin_margin = 60.0
	return count

# Match the drawn mesh's transformed horizontal bounds, including its rotation.
# Navigation uses map units; rendering uses metres.
static func register_rock(parent: Node3D, mesh: Mesh, placed: Transform3D) -> void:
	var box: AABB = placed * mesh.get_aabb()
	var rect := Rect2(Vector2(box.position.x,box.position.z)/World.METRES_PER_UNIT,
		Vector2(box.size.x,box.size.z)/World.METRES_PER_UNIT).grow(0.25)
	var footprints: Array = parent.get_meta("rock_footprints",[])
	footprints.append(rect)
	parent.set_meta("rock_footprints",footprints)

static func rock_footprints(parent: Node) -> Array[Rect2]:
	var result: Array[Rect2] = []
	result.assign(parent.get_meta("rock_footprints",[]))
	for child: Node in parent.get_children():
		result.append_array(rock_footprints(child))
	return result

# A clump of crossed photo-sprig cards, one unit tall with its roots at the origin. Variants differ in
# which sprigs it holds and how they fan out.
static func grass_tuft(variant: int, species := {}) -> ArrayMesh:
	if _grass_material == null:
		_grass_material = ShaderMaterial.new()
		_grass_material.shader = load(GRASS_SHADER)
		_grass_material.set_shader_parameter("sprigs",load(GRASS_ATLAS))
	var rng := RandomNumberGenerator.new()
	rng.seed = 7000+variant
	var tool := SurfaceTool.new()
	tool.begin(Mesh.PRIMITIVE_TRIANGLES)
	var sprigs: Array = species.get("sprigs",[0,1,2,3,4,5,6,7,8])
	var spread: float = species.get("spread",0.45)
	var lean: float = species.get("lean",0.12)
	for card in GRASS_CARDS:
		var cell: int = sprigs[rng.randi()%sprigs.size()]
		var u0 := float(cell%3)/3.0
		var v0 := float(cell/3)/3.0
		var root: float = SPRIG_ROOT[cell]
		var height := rng.randf_range(0.8,1.2)*float(species.get("height",1.0))
		var width := height*rng.randf_range(1.0,1.3)*float(species.get("width",1.0))
		var yaw := (float(card)/GRASS_CARDS)*PI+rng.randf_range(-0.25,0.25)
		var offset := Vector3(rng.randf_range(-spread,spread),0,rng.randf_range(-spread,spread))
		var basis := Basis.from_euler(Vector3(rng.randf_range(-lean,lean),yaw,rng.randf_range(-lean,lean)))
		var left := -width*root
		var right := width*(1.0-root)
		var corners := [Vector3(left,0,0),Vector3(right,0,0),Vector3(right,height,0),Vector3(left,height,0)]
		var uvs := [Vector2(u0,v0+1.0/3.0),Vector2(u0+1.0/3.0,v0+1.0/3.0),Vector2(u0+1.0/3.0,v0),Vector2(u0,v0)]
		for k: int in [0,1,2,0,2,3]:
			tool.set_color(Color(corners[k].y/height,species.get("dry",0.0),species.get("cool",0.0)))
			tool.set_uv(uvs[k])
			tool.add_vertex(offset+basis*corners[k])
	tool.index() # Reuse the two shared corners of each grass card.
	var mesh := tool.commit()
	mesh.surface_set_material(0,_grass_material)
	return mesh

# Patchy meadow and hillside grasses. Short visibility keeps these batches out of the strategic view.
static func theatre_grass(parent: Node3D, height_at: Callable) -> int:
	var rng := RandomNumberGenerator.new()
	rng.seed = 1996
	var patches := FastNoiseLite.new()
	patches.seed = 1996
	patches.frequency = 0.019
	var meshes: Array[ArrayMesh] = []
	for i in FIELD_GRASSES.size():
		meshes.append(grass_tuft(i,FIELD_GRASSES[i]))
	var end := World.to_metres(World.BOUNDS.end)
	var start := World.to_metres(World.BOUNDS.position)
	var total := 0
	const CHUNK := 200
	const SPACING := 14
	for cy in range(int(start.y),ceili(end.y),CHUNK):
		for cx in range(int(start.x),ceili(end.x),CHUNK):
			var buckets := [[],[],[]]
			for y in range(cy,mini(cy+CHUNK,ceili(end.y)),SPACING):
				for x in range(cx,mini(cx+CHUNK,ceili(end.x)),SPACING):
					var metre := Vector2(x+rng.randf()*SPACING,y+rng.randf()*SPACING)
					var at_map := World.from_metres(metre)
					var ground := Map.terrain_at(at_map)
					if ground not in ["Open","Hills","Woods"]: continue
					var woods := ground == "Woods"
					var hill := ground == "Hills" or (woods and Map.on_hill(at_map))
					var patch := patches.get_noise_2dv(metre)
					var density := 0.72 if hill else 0.28
					if woods: density *= 0.30
					if rng.randf() > density+patch*0.45: continue
					var pick := 0
					if hill: pick = 1 if patch < -0.06 else 2
					elif patch < -0.16: pick = 1
					elif patch > 0.28: pick = 2
					for tuft in (3 if hill else 2):
						var at := metre if tuft == 0 else metre+Vector2.from_angle(rng.randf()*TAU)*rng.randf_range(1.0,2.8)
						var size := rng.randf_range(0.75,1.55)
						var basis := Basis(Vector3.UP,rng.randf()*TAU).scaled(Vector3.ONE*size)
						buckets[pick].append(Transform3D(basis,Vector3(at.x,height_at.call(at),at.y)))
			for i in meshes.size():
				if buckets[i].is_empty(): continue
				var name := "%s_%d_%d" % [FIELD_GRASSES[i].name,cx,cy]
				var node := layer(parent,name,meshes[i],buckets[i],320.0)
				node.visibility_range_end_margin = 40.0
				total += buckets[i].size()
	return total

# Grass tufts and bushes on open ground, in chunks that only draw near the camera.
static func ground_cover(parent: Node3D, height_at: Callable, rng: RandomNumberGenerator, authored := true) -> int:
	parent.set_meta("scenery_cover_seed",rng.seed)
	parent.set_meta("scenery_cover_state",rng.state)
	var sources := []
	for index in COVER.size():
		var entry: Array = COVER[index]
		var source: Dictionary = Assets.cover(index).duplicate() if authored else ({"mesh":grass_tuft(index),"height":1.0} if index < GRASS_SIZES.size() else {"mesh":TreeBuilder.build("shrub",index,0),"height":1.0})
		if authored: source["mesh"] = source.near
		source["size"] = GRASS_SIZES[index] if index < GRASS_SIZES.size() else entry[1]
		sources.append(source)
	var bounds := Rect2(World.to_metres(World.BOUNDS.position),World.to_metres(World.BOUNDS.end)-World.to_metres(World.BOUNDS.position))
	var total := 0
	var cy := bounds.position.y
	while cy < bounds.end.y:
		var cx := bounds.position.x
		while cx < bounds.end.x:
			var buckets := []
			for i in sources.size():
				buckets.append([])
			var gy := cy
			while gy < minf(cy+COVER_CHUNK,bounds.end.y):
				var gx := cx
				while gx < minf(cx+COVER_CHUNK,bounds.end.x):
					var m := Vector2(gx,gy)+Vector2(rng.randf(),rng.randf())*COVER_SPACING
					gx += COVER_SPACING
					if rng.randf() > 0.8:
						continue
					var ground := World.terrain_at(World.from_metres(m))
					if ground != "Open" and ground != "Hills" and ground != "Woods":
						continue
					for n in (GRASS_PER_CANDIDATE if ground != "Woods" else 1):
						var at := m+Vector2(rng.randf(),rng.randf())*COVER_SPACING*0.8 if n > 0 else m
						var pick := rng.randi()%2 if ground != "Woods" else 2+rng.randi()%2 # Bushes under the trees.
						var size: float = sources[pick].size*rng.randf_range(0.7,1.4)/sources[pick].height
						buckets[pick].append(Transform3D(Basis.from_euler(Vector3(0,rng.randf()*TAU,0)).scaled(Vector3.ONE*size),Vector3(at.x,height_at.call(at),at.y)))
				gy += COVER_SPACING
			for i in sources.size():
				if not buckets[i].is_empty():
					var name := "Cover_%d_%d_%d" % [int(cx),int(cy),i]
					var node := layer(parent,name,sources[i].mesh,buckets[i],COVER_NEAR_RANGE if authored else COVER_RANGE)
					node.visibility_range_end_margin = 40.0
					if authored:
						var far := layer(parent,name+"_far",sources[i].far,buckets[i],COVER_RANGE)
						far.visibility_range_begin = COVER_NEAR_RANGE
						far.visibility_range_begin_margin = 40.0
					total += buckets[i].size()
			cx += COVER_CHUNK
		cy += COVER_CHUNK
	return total

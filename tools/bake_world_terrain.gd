extends SceneTree

# Explicit authoring command, never called by gameplay. Bakes the theatre's
# native Terrain3D regions from world/theatre_map.png, which tools/bake_world_map.gd
# produced from the simulation's own terrain lookup, so roads, rivers, woods and
# mountains on screen match where units can and cannot go.
#   godot --headless --path . --script res://tools/bake_world_terrain.gd
# Rebaking replaces the saved regions; heights are visual only.
const World = preload("res://shared/world.gd")
const Bake = preload("res://tools/bake_world_map.gd")
const Landforms = preload("res://shared/landforms.gd")
const SURFACES := "res://world/terrain/surfaces.tres"
const OUT := "res://world/terrain"
const REGION := 256
# Surface slots in world/terrain/surfaces.tres (ambientCG + Poly Haven CC0).
const MEADOW := 0
const ROAD := 1
const STONE := 2
const FOREST := 3
const RIVERBED := 4
const HILLSIDE := 5
const FOREST_LEAVES := 6
# Height model (metres). Rolling base land, carved rivers, raised mountains.
const BASE := 6.0
const RIVER_DEPTH := 5.0
const MOUNTAIN_HEIGHT := 130.0
const WOOD_EDGE_BREAKUP := 0.6 # Noise swing at the middle of the wood falloff (blend units).
const ROAD_EDGE_BREAKUP := 0.7
const KINDS := ["Open","Road","Woods","River","Mountain"]

func _initialize() -> void:
	call_deferred("bake")

# Separable box blur on a float field, repeated for a smooth falloff.
func blur(field: PackedFloat32Array, size: Vector2i, radius: int, passes: int) -> PackedFloat32Array:
	var src := field
	var tmp := PackedFloat32Array()
	tmp.resize(field.size())
	var window := float(radius*2+1)
	for pass_index in passes:
		for y in size.y:
			var row := y*size.x
			var sum := 0.0
			for x in range(-radius,radius+1):
				sum += src[row+clampi(x,0,size.x-1)]
			for x in size.x:
				tmp[row+x] = sum/window
				sum += src[row+clampi(x+radius+1,0,size.x-1)]-src[row+clampi(x-radius,0,size.x-1)]
		for x in size.x:
			var sum := 0.0
			for y in range(-radius,radius+1):
				sum += tmp[clampi(y,0,size.y-1)*size.x+x]
			for y in size.y:
				src[y*size.x+x] = sum/window
				sum += tmp[clampi(y+radius+1,0,size.y-1)*size.x+x]-tmp[clampi(y-radius,0,size.y-1)*size.x+x]
	return src

# Chamfer 3-4 distance inside a mask > threshold (in map-unit vertices), so mountains and hills
# rise to sharp medial-axis ridgelines instead of flat-topped blurred pillows.
func interior_depth(field: PackedFloat32Array, size: Vector2i, threshold := 0.5) -> PackedFloat32Array:
	var dist := PackedFloat32Array()
	dist.resize(field.size())
	var big := 1e6
	for y in size.y:
		var row := y*size.x
		for x in size.x:
			var i := row+x
			if field[i] <= threshold:
				dist[i] = 0.0
				continue
			var d := big
			if x > 0: d = minf(d,dist[i-1]+1.0)
			if y > 0:
				d = minf(d,dist[i-size.x]+1.0)
				if x > 0: d = minf(d,dist[i-size.x-1]+1.4142)
				if x+1 < size.x: d = minf(d,dist[i-size.x+1]+1.4142)
			dist[i] = d
	for ry in size.y:
		var y := size.y-1-ry
		var row := y*size.x
		for rx in size.x:
			var x := size.x-1-rx
			var i := row+x
			if dist[i] == 0.0: continue
			var d := dist[i]
			if x+1 < size.x: d = minf(d,dist[i+1]+1.0)
			if y+1 < size.y:
				d = minf(d,dist[i+size.x]+1.0)
				if x+1 < size.x: d = minf(d,dist[i+size.x+1]+1.4142)
				if x > 0: d = minf(d,dist[i+size.x-1]+1.4142)
			dist[i] = d
	return dist

func bake() -> void:
	var started := Time.get_ticks_msec()
	var map := Image.load_from_file(ProjectSettings.globalize_path("res://world/theatre_map.png"))
	var size := Vector2i(map.get_width(),map.get_height())
	var count := size.x*size.y
	var kind := PackedByteArray()
	kind.resize(count)
	var palette := {}
	for i in KINDS.size():
		palette[Bake.color_for(KINDS[i]).to_rgba32()] = i
	var tally := [0,0,0,0,0]
	for y in size.y:
		for x in size.x:
			var id: int = palette.get(map.get_pixel(x,y).to_rgba32(),0)
			kind[y*size.x+x] = id
			tally[id] += 1
	print("classified ",tally," in ",Time.get_ticks_msec()-started," ms")
	var road := PackedFloat32Array(); road.resize(count)
	var water := PackedFloat32Array(); water.resize(count)
	var rock := PackedFloat32Array(); rock.resize(count)
	var wood := PackedFloat32Array(); wood.resize(count)
	var hill_field := PackedFloat32Array(); hill_field.resize(count)
	for y in size.y:
		for x in size.x:
			var i := y*size.x+x
			match kind[i]:
				1: road[i] = 1.0
				2: wood[i] = 1.0
				3: water[i] = 1.0
				4: rock[i] = 1.0
			hill_field[i] = Landforms.hill_strength(World.BOUNDS.position+Vector2(x+0.5,y+0.5))
	var soft_road := blur(road.duplicate(),size,3,3) # Wider falloff: smoother road edges.
	var soft_water := blur(water.duplicate(),size,3,2)
	var wide_rock := blur(rock.duplicate(),size,10,2)
	var soft_rock := blur(rock.duplicate(),size,3,2)
	var soft_wood := blur(wood.duplicate(),size,7,3)
	var rock_depth := interior_depth(rock,size,0.5)
	var hill_depth := interior_depth(hill_field,size,0.001)
	print("blurred in ",Time.get_ticks_msec()-started," ms")
	var noise := FastNoiseLite.new()
	noise.seed = 1996
	noise.frequency = 0.012
	noise.fractal_octaves = 4
	var ridges := FastNoiseLite.new()
	ridges.seed = 7
	ridges.frequency = 0.013
	ridges.fractal_octaves = 4
	ridges.fractal_type = FastNoiseLite.FRACTAL_RIDGED
	var crags := FastNoiseLite.new()
	crags.seed = 91
	crags.frequency = 0.042
	crags.fractal_octaves = 3
	crags.fractal_type = FastNoiseLite.FRACTAL_RIDGED
	# Edge breakup (2026-11-15): fine noise pushes the blurred wood and road falloffs in and out, strongest
	# half-way through the falloff and zero at the core and in open ground, so the forest floor ends in
	# ragged patches instead of a round dark disc and road shoulders are uneven gravel, not straight bands.
	var edges := FastNoiseLite.new()
	edges.seed = 4242
	edges.frequency = 0.09
	edges.fractal_octaves = 3
	var heights := PackedFloat32Array(); heights.resize(count)
	var controls := PackedFloat32Array(); controls.resize(count)
	var colors := PackedByteArray(); colors.resize(count*4)
	var wood_edges := PackedFloat32Array(); wood_edges.resize(count)
	var road_edges := PackedFloat32Array(); road_edges.resize(count)
	var low := INF
	var high := -INF
	for y in size.y:
		for x in size.x:
			var i := y*size.x+x
			wood_edges[i] = clampf(soft_wood[i]+edges.get_noise_2d(x*0.6+300.0,y*0.6)*WOOD_EDGE_BREAKUP*4.0*soft_wood[i]*(1.0-soft_wood[i]),0.0,1.0)
			# Only the shoulder outside the road pixels is broken up; the road itself stays fully gravelled.
			road_edges[i] = soft_road[i] if road[i] > 0.5 else clampf(soft_road[i]+edges.get_noise_2d(x*1.7+900.0,y*1.7)*ROAD_EDGE_BREAKUP*4.0*soft_road[i]*(1.0-soft_road[i]),0.0,1.0)
			var h := BASE+noise.get_noise_2d(x,y)*5.0
			# Roads sit on a gentle graded bed; mountains rise to sharp medial-axis arêtes with ribbed spurs.
			h = lerpf(h,BASE+1.0,soft_road[i]*0.8)
			var apron := smoothstep(0.04,0.55,wide_rock[i])
			var spine := pow(clampf(rock_depth[i]/46.0,0.0,1.0),0.72)
			var ridge_primary := 0.5+0.5*ridges.get_noise_2d(x*0.78+y*0.24,y*1.22-x*0.18)
			var ridge_fine := 0.5+0.5*crags.get_noise_2d(x*1.1,y*1.1)
			var arête := ridge_primary*0.72+ridge_fine*0.28
			h += apron*24.0*(0.65+0.55*arête)+spine*MOUNTAIN_HEIGHT*(0.52+0.68*arête)
			h -= soft_water[i]*RIVER_DEPTH
			# Gameplay hills: medial-axis ridge spine + lateral spur gullies instead of a smooth clamped dome.
			var hd := hill_depth[i]
			if hd > 0.0:
				var hill_ramp := smoothstep(0.0,10.0,hd)*pow(clampf(hd/46.0,0.0,1.0),0.78)
				var hill_spur := 0.78+0.36*(0.5+0.5*ridges.get_noise_2d(x*0.95+520.0,y*1.45))
				var hill_teeth := 0.92+0.16*(0.5+0.5*crags.get_noise_2d(x*0.8+200.0,y*0.9))
				h += hill_ramp*Landforms.HILL_HEIGHT*1.12*hill_spur*hill_teeth
			heights[i] = h
			low = minf(low,h)
			high = maxf(high,h)
	for y in size.y:
		for x in size.x:
			var i := y*size.x+x
			var wood_edge := wood_edges[i]
			var road_edge := road_edges[i]
			var hill := hill_field[i]
			var hd := hill_depth[i]
			var hL := heights[y*size.x+maxi(x-1,0)]
			var hR := heights[y*size.x+mini(x+1,size.x-1)]
			var hU := heights[maxi(y-1,0)*size.x+x]
			var hD := heights[mini(y+1,size.y-1)*size.x+x]
			var slope := Vector2(hR-hL,hD-hU).length()/(2.0*World.METRES_PER_UNIT)
			var convexity := heights[i]-0.25*(hL+hR+hU+hD)
			# Each vertex blends meadow with its strongest other surface; hill ridge crests and steep scarps expose STONE.
			var base_slot := MEADOW
			var overlay := ROAD
			var blend := road_edge
			for pair: Array in [[HILLSIDE,clampf(hill*1.05,0.0,0.94)],[FOREST,wood_edge*0.92],[RIVERBED,soft_water[i]],[STONE,soft_rock[i]]]:
				if pair[1] > blend:
					overlay = pair[0]
					blend = pair[1]
			if overlay == HILLSIDE and road_edge < 0.05 and soft_water[i] < 0.05:
				var exposed_rock := clampf(smoothstep(0.40,0.74,slope)*0.78+smoothstep(33.0,47.0,hd)*0.44+smoothstep(0.20,0.65,convexity)*0.52,0.0,1.0)
				if exposed_rock > 0.24 and hill > 0.45:
					base_slot = HILLSIDE
					overlay = STONE
					blend = exposed_rock
			elif overlay == FOREST and wood_edge > 0.85 and road_edge < 0.05 and soft_water[i] < 0.05 and soft_rock[i] < 0.05:
				base_slot = FOREST
				overlay = FOREST_LEAVES
				var leaf_patch := 0.5+0.5*noise.get_noise_2d(x*1.1+1200.0,y*1.1)
				blend = smoothstep(0.32,0.72,leaf_patch)*smoothstep(0.85,0.98,wood_edge)
			var bits := Terrain3DUtil.enc_base(base_slot)|Terrain3DUtil.enc_overlay(overlay)|Terrain3DUtil.enc_blend(roundi(clampf(blend,0,1)*255))
			controls[i] = Terrain3DUtil.as_float(bits)
			var shade := 0.96+0.035*sin(x*0.19)*cos(y*0.27)
			var patch := 0.5+0.5*noise.get_noise_2d(x*0.6+400.0,y*0.6)
			var tint := Color(shade*(0.92+0.08*patch),shade,shade*(0.9+0.06*patch))
			# Brighten sharp convex ridge spines and shade deep V-gullies so arêtes and spurs read clearly from altitude.
			var relief_weight := clampf(maxf(wide_rock[i],hill),0.0,1.0)
			if relief_weight > 0.05:
				var crest_lit := clampf(convexity*0.22,-0.20,0.18)*relief_weight
				tint = Color(clampf(tint.r+crest_lit*1.05,0.2,1.15),clampf(tint.g+crest_lit,0.2,1.15),clampf(tint.b+crest_lit*0.95,0.2,1.15))
			tint = tint.lerp(Color(0.62,0.7,0.5),wood_edge*0.8) # Shaded, greener forest floor.
			tint = tint.lerp(Color(0.55,0.7,0.85),soft_water[i]*0.8)
			colors[i*4] = roundi(clampf(tint.r,0.0,1.0)*255)
			colors[i*4+1] = roundi(clampf(tint.g,0.0,1.0)*255)
			colors[i*4+2] = roundi(clampf(tint.b,0.0,1.0)*255)
			colors[i*4+3] = 166
	print("height range %.1f .. %.1f m, built maps in %d ms" % [low,high,Time.get_ticks_msec()-started])
	# Pad to whole regions by replicating edge pixels, so the terrain beyond the
	# theatre looks like the map continuing instead of ragged default regions.
	var first := Vector2i(floori(World.BOUNDS.position.x/REGION)*REGION,floori(World.BOUNDS.position.y/REGION)*REGION)
	var last := Vector2i(ceili(World.BOUNDS.end.x/REGION)*REGION,ceili(World.BOUNDS.end.y/REGION)*REGION)
	var wide := last-first
	var padded_heights := PackedFloat32Array(); padded_heights.resize(wide.x*wide.y)
	var padded_controls := PackedFloat32Array(); padded_controls.resize(wide.x*wide.y)
	var padded_colors := PackedByteArray(); padded_colors.resize(wide.x*wide.y*4)
	var shift := Vector2i(World.BOUNDS.position)-first
	var meadow_bits := Terrain3DUtil.as_float(Terrain3DUtil.enc_base(MEADOW))
	for y in wide.y:
		var sy := clampi(y-shift.y,0,size.y-1)
		for x in wide.x:
			var sx := clampi(x-shift.x,0,size.x-1)
			var si := sy*size.x+sx
			var di := y*wide.x+x
			# Beyond the theatre: relief eases down to open meadow within 60 vertices.
			var outside := maxi(absi(x-shift.x-sx),absi(y-shift.y-sy))
			if outside == 0:
				padded_heights[di] = heights[si]
				padded_controls[di] = controls[si]
				for c in 4:
					padded_colors[di*4+c] = colors[si*4+c]
			else:
				padded_heights[di] = lerpf(heights[si],BASE,smoothstep(0.0,60.0,outside))
				padded_controls[di] = meadow_bits
				# The colour darkens from the edge colour toward a dim meadow, so the unmapped margin
				# reads as unexplored ground instead of a bright strip at the horizon.
				var dim := lerpf(1.0,0.45,smoothstep(0.0,6.0,outside))
				for c in 3:
					padded_colors[di*4+c] = roundi(colors[si*4+c]*dim)
				padded_colors[di*4+3] = 166
	var height_image := Image.create_from_data(wide.x,wide.y,false,Image.FORMAT_RF,padded_heights.to_byte_array())
	var control_image := Image.create_from_data(wide.x,wide.y,false,Image.FORMAT_RF,padded_controls.to_byte_array())
	var color_image := Image.create_from_data(wide.x,wide.y,false,Image.FORMAT_RGBA8,padded_colors)
	var terrain := Terrain3D.new()
	terrain.name = "TheatreTerrain"
	terrain.free_editor_textures = false
	root.add_child(terrain)
	terrain.region_size = REGION
	terrain.vertex_spacing = World.METRES_PER_UNIT
	terrain.material.world_background = Terrain3DMaterial.NONE
	terrain.assets = load(SURFACES)
	# Image origin is the theatre's north-west corner, one vertex per map unit.
	var origin := World.to_world3(Vector2(first))
	terrain.data.import_images([height_image,control_image,color_image],origin)
	DirAccess.make_dir_recursive_absolute(OUT+"/data")
	for existing in DirAccess.get_files_at(OUT+"/data"):
		DirAccess.remove_absolute(OUT+"/data/"+existing)
	terrain.data.save_directory(OUT+"/data")
	print("regions: ",terrain.data.get_region_count()," locations ",terrain.data.region_locations)
	print("probe heights: stonecross ",terrain.data.get_height(World.to_world3(Vector2(588,195)))," mountain ",terrain.data.get_height(World.to_world3(Vector2(500,-480))))
	print("BAKED theatre terrain in %d ms" % (Time.get_ticks_msec()-started))
	terrain.free()
	quit()

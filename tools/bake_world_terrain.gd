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
	for i in count:
		match kind[i]:
			1: road[i] = 1.0
			2: wood[i] = 1.0
			3: water[i] = 1.0
			4: rock[i] = 1.0
	var soft_road := blur(road.duplicate(),size,3,3) # Wider falloff: smoother road edges.
	var soft_water := blur(water.duplicate(),size,3,2)
	var wide_rock := blur(rock.duplicate(),size,14,3)
	var soft_rock := blur(rock.duplicate(),size,3,2)
	var soft_wood := blur(wood.duplicate(),size,7,3)
	print("blurred in ",Time.get_ticks_msec()-started," ms")
	var noise := FastNoiseLite.new()
	noise.seed = 1996
	noise.frequency = 0.012
	noise.fractal_octaves = 4
	var ridges := FastNoiseLite.new()
	ridges.seed = 7
	ridges.frequency = 0.03
	ridges.fractal_type = FastNoiseLite.FRACTAL_RIDGED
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
	var low := INF
	var high := -INF
	for y in size.y:
		for x in size.x:
			var i := y*size.x+x
			var wood_edge := clampf(soft_wood[i]+edges.get_noise_2d(x*0.6+300.0,y*0.6)*WOOD_EDGE_BREAKUP*4.0*soft_wood[i]*(1.0-soft_wood[i]),0.0,1.0)
			# Only the shoulder outside the road pixels is broken up; the road itself stays fully gravelled.
			var road_edge := soft_road[i] if road[i] > 0.5 else 				clampf(soft_road[i]+edges.get_noise_2d(x*1.7+900.0,y*1.7)*ROAD_EDGE_BREAKUP*4.0*soft_road[i]*(1.0-soft_road[i]),0.0,1.0)
			var h := BASE+noise.get_noise_2d(x,y)*5.0
			# Roads sit on a gentle graded bed; the mountain is a ridged massif.
			h = lerpf(h,BASE+1.0,soft_road[i]*0.8)
			var massif := smoothstep(0.05,0.9,wide_rock[i])
			h += massif*(MOUNTAIN_HEIGHT*0.55+ridges.get_noise_2d(x,y)*MOUNTAIN_HEIGHT*0.45)
			h -= soft_water[i]*RIVER_DEPTH
			# Gameplay hills (Landforms.HILLS): the same polygons the simulation uses for speed and sight.
			var hill := Landforms.hill_strength(World.BOUNDS.position+Vector2(x+0.5,y+0.5))
			h += hill*Landforms.HILL_HEIGHT
			heights[i] = h
			low = minf(low,h)
			high = maxf(high,h)
			# Each vertex blends meadow with its strongest other surface; deep inside woods, smoothly blend two forest-floor textures.
			var base_slot := MEADOW
			var overlay := ROAD
			var blend := road_edge
			for pair: Array in [[HILLSIDE,hill*0.9],[FOREST,wood_edge*0.92],[RIVERBED,soft_water[i]],[STONE,soft_rock[i]]]:
				if pair[1] > blend:
					overlay = pair[0]
					blend = pair[1]
			if overlay == FOREST and wood_edge > 0.85 and road_edge < 0.05 and soft_water[i] < 0.05 and soft_rock[i] < 0.05:
				base_slot = FOREST
				overlay = FOREST_LEAVES
				var leaf_patch := 0.5+0.5*noise.get_noise_2d(x*1.1+1200.0,y*1.1)
				blend = smoothstep(0.32,0.72,leaf_patch)*smoothstep(0.85,0.98,wood_edge)
			var bits := Terrain3DUtil.enc_base(base_slot)|Terrain3DUtil.enc_overlay(overlay)|Terrain3DUtil.enc_blend(roundi(clampf(blend,0,1)*255))
			controls[i] = Terrain3DUtil.as_float(bits)
			var shade := 0.96+0.035*sin(x*0.19)*cos(y*0.27)
			# The textures carry the colour now; the colour map only adds gentle large-scale variation
			# and a blue cast on water.
			var patch := 0.5+0.5*noise.get_noise_2d(x*0.6+400.0,y*0.6)
			var tint := Color(shade*(0.92+0.08*patch),shade,shade*(0.9+0.06*patch))
			tint = tint.lerp(Color(0.62,0.7,0.5),wood_edge*0.8) # Shaded, greener forest floor.
			tint = tint.lerp(Color(0.55,0.7,0.85),soft_water[i]*0.8)
			colors[i*4] = roundi(tint.r*255)
			colors[i*4+1] = roundi(tint.g*255)
			colors[i*4+2] = roundi(tint.b*255)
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

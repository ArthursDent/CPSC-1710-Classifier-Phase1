extends SceneTree

# Explicit authoring command, never called by gameplay. Packs Poly Haven PBR maps into the two
# textures Terrain3D wants per surface: albedo RGB + height A ("_alb_ht") and normal (OpenGL) RGB +
# roughness A ("_nrm_rgh"), resized to SIZE so every surface matches.
#   godot --headless --path . --script res://tools/pack_polyhaven_terrain.gd -- outputs/polyhaven_terrain_raw
const SIZE := 1024
const IDS := ["forest_floor", "forest_leaves_02", "aerial_grass_rock"]
const OUT := "res://assets/third_party/polyhaven_terrain"

func _initialize() -> void:
	var args := OS.get_cmdline_user_args()
	var folder: String = args[0] if not args.is_empty() else ProjectSettings.globalize_path("res://outputs/polyhaven_terrain_raw")
	DirAccess.make_dir_recursive_absolute(ProjectSettings.globalize_path(OUT))
	for id: String in IDS:
		var color := _load(folder, id, "Color")
		var height := _load(folder, id, "Displacement")
		var normal := _load(folder, id, "NormalGL")
		var rough := _load(folder, id, "Roughness")
		var alb := Image.create(SIZE, SIZE, false, Image.FORMAT_RGBA8)
		var nrm := Image.create(SIZE, SIZE, false, Image.FORMAT_RGBA8)
		for y in SIZE:
			for x in SIZE:
				var c := color.get_pixel(x, y)
				alb.set_pixel(x, y, Color(c.r, c.g, c.b, height.get_pixel(x, y).r))
				var n := normal.get_pixel(x, y)
				nrm.set_pixel(x, y, Color(n.r, n.g, n.b, rough.get_pixel(x, y).r))
		alb.save_png("%s/%s_alb_ht.png" % [ProjectSettings.globalize_path(OUT), id])
		nrm.save_png("%s/%s_nrm_rgh.png" % [ProjectSettings.globalize_path(OUT), id])
		print("packed ", id)
	quit()

func _load(folder: String, id: String, map: String) -> Image:
	for ext in ["png", "jpg"]:
		var path := "%s/%s/%s_%s.%s" % [folder, id, id, map, ext]
		if FileAccess.file_exists(path):
			var image := Image.load_from_file(path)
			image.convert(Image.FORMAT_RGB8)
			if image.get_width() != SIZE or image.get_height() != SIZE:
				image.resize(SIZE, SIZE, Image.INTERPOLATE_LANCZOS)
			return image
	push_error("Missing map %s for %s" % [map, id])
	return Image.create(SIZE, SIZE, false, Image.FORMAT_RGB8)

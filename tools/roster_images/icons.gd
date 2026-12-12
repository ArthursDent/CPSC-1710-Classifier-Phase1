extends SceneTree

# Reuse the reviewed paper roster renders; never edit the source figures.
const SOURCE := "res://outputs/roster-images/"
const OUT := "res://assets/ui/catalogue/"

func _initialize() -> void:
	DirAccess.make_dir_recursive_absolute(ProjectSettings.globalize_path(OUT))
	var manifest: Dictionary = JSON.parse_string(FileAccess.get_file_as_string(SOURCE+"manifest.json"))
	var count := 0
	for group: String in ["units","buildings"]:
		for item: Dictionary in manifest[group]:
			var source := Image.load_from_file(SOURCE+str(item.file))
			assert(source != null,"Missing roster render: "+str(item.id))
			var cropped := source.get_region(source.get_used_rect())
			var factor := 36.0/maxf(cropped.get_width(),cropped.get_height())
			cropped.resize(maxi(1,roundi(cropped.get_width()*factor)),maxi(1,roundi(cropped.get_height()*factor)),Image.INTERPOLATE_LANCZOS)
			var icon := Image.create(40,40,false,Image.FORMAT_RGBA8)
			icon.fill(Color("#20292b"))
			icon.blend_rect(cropped,Rect2i(Vector2i.ZERO,cropped.get_size()),(Vector2i(40,40)-cropped.get_size())/2)
			assert(icon.save_png(OUT+str(item.id)+".png") == OK)
			count += 1
	print("PASS: generated %d catalogue icons from unchanged paper roster thumbnails" % count)
	quit()

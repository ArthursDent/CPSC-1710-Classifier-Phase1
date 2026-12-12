extends SceneTree

# Collect the exact licenses compiled into the installed export engine version.
func _initialize() -> void:
	var args := OS.get_cmdline_user_args()
	if args.size() != 1:
		quit(2)
		return
	var file := FileAccess.open(args[0],FileAccess.WRITE)
	if file == null:
		quit(2)
		return
	file.store_line("Godot Engine " + Engine.get_version_info().string)
	file.store_line(Engine.get_license_text())
	file.store_line("\nBundled components and copyright notices:\n")
	file.store_line(JSON.stringify(Engine.get_copyright_info(),"  "))
	var licenses := Engine.get_license_info()
	for title: String in licenses:
		file.store_line("\n"+title+"\n"+str(licenses[title]))
	file.close()
	quit()

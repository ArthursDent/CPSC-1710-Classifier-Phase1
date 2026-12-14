extends SceneTree

# Every catalogue entry needs a real icon; formerly identical role icons must
# remain distinct after downsampling to the 14px construction-card size.
const Icons = preload("res://world/product_icons.gd")
const Data = preload("res://campaign/production_data.gd")
var failures := 0

func check(ok: bool, message: String) -> void:
	if not ok:
		failures += 1
		printerr(message)

func _initialize() -> void:
	var fallback := Icons.icon("unknown-icon-for-coverage-check").get_image().get_data()
	var ids: Array = Data.PRODUCTS.keys()+Data.BUILDINGS.keys()+Data.WORKS.keys()+["pipeline","sa7_infantry","javelin_infantry","order_move","order_attack","order_suppress","order_capture","order_search"]
	for id: String in ids:
		var texture := Icons.icon(id)
		check(texture.get_size() == Vector2(40,40),"Native icon size retained: "+id)
		check(texture.get_image().get_data() != fallback,"Catalogue entry has a dedicated icon: "+id)
		check(texture == Icons.icon(id),"Icon texture is cached: "+id)
	for group: Array in [["helo_factory","air_factory"],["vehicle_factory","artillery_factory","munitions_foundry","basic_munitions_facility"],["s300","antiair_battery","sa7_infantry"],["apache","chinook","little_bird","f18"],["gold_mine","iron_mine","rare_earth_mine"],["pipeline","oil_well"]]:
		for i in group.size():
			for j in range(i+1,group.size()):
				var a := Icons.icon(group[i]).get_image()
				var b := Icons.icon(group[j]).get_image()
				a.resize(14,14,Image.INTERPOLATE_BILINEAR)
				b.resize(14,14,Image.INTERPOLATE_BILINEAR)
				check(a.get_data() != b.get_data(),"Small role icons differ: %s / %s" % [group[i],group[j]])
	var resource_images := {}
	for resource: String in ["steel","chips","munitions","drones","ammo_bullets","ammo_shells","ammo_rockets"]:
		var tex := Icons.resource_icon(resource)
		check(tex.get_size() == Vector2(40,40),"Resource icon size retained: "+resource)
		resource_images[resource] = tex.get_image().get_data()
	var ammo_keys := ["munitions","ammo_bullets","ammo_shells","ammo_rockets"]
	for i in ammo_keys.size():
		for j in range(i+1,ammo_keys.size()):
			check(resource_images[ammo_keys[i]] != resource_images[ammo_keys[j]],"Resource ammo icons differ: %s / %s" % [ammo_keys[i],ammo_keys[j]])
	# Roster assets ship inside assets/ (outputs/ is excluded from player exports).
	for id: String in ["infantry","cargo_truck","barracks","uav_factory","basic_munitions_facility","ammo_cache","logistics_center","mobile_radar","mortar_technical","drone_small_isr","drone_large_attack","drone_jammer_drone"]:
		check(Icons.icon(id).resource_path == "res://assets/ui/catalogue/"+id+".png","Recruiting portrait uses paper roster render: "+id)
	print("PASS: complete cached 40px catalogue icons and distinct role silhouettes at 14px" if failures == 0 else "FAIL: UI icons (%d)" % failures)
	quit(1 if failures else 0)

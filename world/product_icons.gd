extends RefCounted

# Paper roster model renders for catalogue entries; procedural command/resource icons.
const SIZE := 40
const BG := Color("#20292b")
const EDGE := Color("#101719")
const METAL := Color("#d9e1d7")
const SIGNAL := Color("#f2d16b")
static var _cache := {}
static var _cutouts := {}

# Catalogue thumbnails were composited over BG. Key that matte out once at
# native resolution, before the UI scales or tints the portrait.
static func cutout(texture: Texture2D) -> Texture2D:
	if texture == null: return null
	if not _cutouts.has(texture):
		var pixels := texture.get_image()
		if pixels.is_compressed(): pixels.decompress()
		pixels.convert(Image.FORMAT_RGBA8)
		for y in pixels.get_height():
			for x in pixels.get_width():
				if pixels.get_pixel(x,y).to_rgba32() == BG.to_rgba32():
					pixels.set_pixel(x,y,Color.TRANSPARENT)
		pixels.fix_alpha_edges()
		_cutouts[texture] = ImageTexture.create_from_image(pixels)
	return _cutouts[texture]

static func icon(product: String) -> Texture2D:
	if not _cache.has(product):
		var aliases := {"javelin_infantry":"kit_javelin","sa7_infantry":"kit_sa7","stinger_infantry":"kit_stinger", "machine_gun_infantry":"kit_machine_gun","armoured_infantry":"kit_armour","rail":"rail_track"}
		var key: String = aliases.get(product,product)
		if key.begins_with("uas_") and key != "uas_team_medium" and key != "uas_team_large": key = "drone_"+key.trim_prefix("uas_")
		var path := "res://assets/ui/catalogue/"+key+".png"
		_cache[product] = load(path) if ResourceLoader.exists(path) else ImageTexture.create_from_image(_draw_action(product) if product.begins_with("ui_") else _draw(product))
	return _cache[product]

# Corner actions on the command panel (planning/hud-redesign.md).
static func _draw_action(action: String) -> Image:
	var image := Image.create(SIZE,SIZE,false,Image.FORMAT_RGBA8)
	image.fill(BG)
	var red := Color("#ff8270")
	match action:
		"ui_demolish": # A wrecked house: roof, walls and a red strike through it.
			for i in 12: _rect(image,Rect2i(8+i,16-i,24-2*i,1),METAL)
			_rect(image,Rect2i(10,17,20,17),METAL)
			for i in 28: _rect(image,Rect2i(6+i,6+i,4,4),red)
		"ui_disband": # A soldier leaving: head, body and a down arrow.
			_circle(image,Vector2(13,11),5,METAL)
			_rect(image,Rect2i(8,18,11,16),METAL)
			_rect(image,Rect2i(28,8,4,18),red)
			for i in 7: _rect(image,Rect2i(23+i,26+i,14-2*i,1),red)
		"ui_haul": # A truck.
			_rect(image,Rect2i(4,12,21,15),METAL)
			_rect(image,Rect2i(26,17,10,10),METAL)
			for x in [11,29]: _circle(image,Vector2(x,29),4,SIGNAL)
		"ui_leave": # A star stepping out of a box.
			_rect(image,Rect2i(5,8,3,26),METAL)
			_rect(image,Rect2i(5,8,16,3),METAL)
			_rect(image,Rect2i(5,31,16,3),METAL)
			_rect(image,Rect2i(14,19,18,4),SIGNAL)
			for i in 8: _rect(image,Rect2i(29+i,14+i,1,14-2*i),SIGNAL)
	return image

# Stockpile icons for the HUD: steel, chips, munitions, drones.
# Gold five-point star with a dark rim, shown above the Commander.
static func commander_badge() -> ImageTexture:
	var image := Image.create(32,32,false,Image.FORMAT_RGBA8)
	var outer := PackedVector2Array()
	var inner := PackedVector2Array()
	for i in 10:
		var direction := Vector2.from_angle(-PI/2.0+PI*i/5.0)
		outer.append(Vector2(16,17)+direction*(16.0 if i%2 == 0 else 7.5))
		inner.append(Vector2(16,17)+direction*(12.0 if i%2 == 0 else 5.0))
	for y in 32:
		for x in 32:
			var at := Vector2(x+0.5,y+0.5)
			if Geometry2D.is_point_in_polygon(at,inner): image.set_pixel(x,y,Color("#ffd23f"))
			elif Geometry2D.is_point_in_polygon(at,outer): image.set_pixel(x,y,Color("#1c1a12"))
	return ImageTexture.create_from_image(image)

static func resource_icon(resource: String) -> ImageTexture:
	var key := "resource_"+resource
	if not _cache.has(key):
		_cache[key] = ImageTexture.create_from_image(_draw_resource(resource))
	return _cache[key]

static func _draw_resource(resource: String) -> Image:
	var image := Image.create(SIZE,SIZE,false,Image.FORMAT_RGBA8)
	image.fill(BG)
	match resource:
		"gold":
			for stack: Vector2i in [Vector2i(13,2),Vector2i(26,4)]:
				for i: int in stack.y:
					var y := 31-i*6
					_rect(image,Rect2i(stack.x-9,y-4,18,6),Color("#ac641b"))
					_rect(image,Rect2i(stack.x-9,y-5,18,4),Color("#ffbf32"))
					_rect(image,Rect2i(stack.x-6,y-6,12,2),Color("#fff29e"))
					_rect(image,Rect2i(stack.x-5,y-3,3,4),Color("#ffdf64"))
		"fuel":
			_rect(image,Rect2i(10,5,13,9),Color("#e79653"))
			_rect(image,Rect2i(13,8,7,4),BG)
			_rect(image,Rect2i(26,7,6,6),METAL)
			_rect(image,Rect2i(7,12,26,24),Color("#ac412e"))
			_rect(image,Rect2i(8,12,23,21),Color("#dc623c"))
			for i in 15:
				for x in [13+i,27-i]: _rect(image,Rect2i(x,15+i,2,2),Color("#ffac69"))
		"people":
			for x in [9,31,20]:
				var y := 10 if x == 20 else 14
				var shade := Color("#f1e7c6") if x == 20 else Color("#89b6c1")
				_circle(image,Vector2(x,y),5,shade)
				_rect(image,Rect2i(x-6,y+6,13,13),shade)
				_rect(image,Rect2i(x-4,y+16,9,7),shade)
		"steel": # Stacked ingots.
			for row in 3:
				for col in 3-row:
					var x := 5+col*12+row*6
					var y := 28-row*8
					_rect(image,Rect2i(x,y,11,7),Color("#aeb8c2"))
					_rect(image,Rect2i(x,y,11,2),Color("#d9e1e8"))
		"chips": # A chip with pins.
			_rect(image,Rect2i(10,10,20,20),Color("#2f3b34"))
			_rect(image,Rect2i(14,14,12,12),Color("#4d6a5c"))
			for i in 4:
				var o := 12+i*5
				_rect(image,Rect2i(o,6,2,4),Color("#d4b84a"))
				_rect(image,Rect2i(o,30,2,4),Color("#d4b84a"))
				_rect(image,Rect2i(6,o,4,2),Color("#d4b84a"))
				_rect(image,Rect2i(30,o,4,2),Color("#d4b84a"))
		"munitions": # Three shells.
			for x in [9,18,27]:
				_rect(image,Rect2i(x,16,6,16),Color("#c79a3c"))
				_rect(image,Rect2i(x+1,10,4,6),Color("#8a5a2b"))
				_rect(image,Rect2i(x,30,6,2),Color("#8a6a24"))
		"drones": # A quadcopter from above.
			_rect(image,Rect2i(16,16,8,8),Color("#c9d6d9"))
			for p in [Vector2(9,9),Vector2(31,9),Vector2(9,31),Vector2(31,31)]:
				_rect(image,Rect2i(int(p.x)-1,int(p.y)-1,3,3),Color("#7d8a8d"))
				_circle(image,p,5,Color("#3f8f84"))
			_rect(image,Rect2i(11,11,18,2),Color("#7d8a8d").darkened(0.2))
		"ammo_bullets": # Four upright brass cartridges with copper tips.
			for x in [5,13,21,29]:
				_rect(image,Rect2i(x,15,5,17),Color("#f2d16b"))
				_rect(image,Rect2i(x,30,5,3),Color("#9e7a28"))
				_rect(image,Rect2i(x+1,10,3,5),Color("#d97a3e"))
				_rect(image,Rect2i(x+2,7,1,3),Color("#e89a64"))
		"ammo_shells": # Two artillery/mortar shells with nose cones and brass bands.
			for x in [7,22]:
				_rect(image,Rect2i(x,15,11,18),Color("#63704d"))
				_rect(image,Rect2i(x,28,11,3),SIGNAL)
				_rect(image,Rect2i(x+1,10,9,5),Color("#b8c2b9"))
				_rect(image,Rect2i(x+3,5,5,5),SIGNAL)
		"ammo_rockets": # Finned rocket warhead.
			_rect(image,Rect2i(16,12,8,18),Color("#7d8a8d"))
			_rect(image,Rect2i(17,7,6,5),Color("#d9573e"))
			_rect(image,Rect2i(19,3,2,4),Color("#e87b54"))
			_rect(image,Rect2i(16,13,8,2),SIGNAL)
			_rect(image,Rect2i(10,24,6,8),METAL)
			_rect(image,Rect2i(24,24,6,8),METAL)
			_rect(image,Rect2i(17,30,6,5),Color("#f2a649"))
	return _finish(image)

static func _draw(product: String) -> Image:
	var image := Image.create(SIZE,SIZE,false,Image.FORMAT_RGBA8)
	image.fill(BG)
	match product:
		"order_move", "order_attack_move":
			var ink := Color("#f2d16b") if product == "order_attack_move" else Color("#69dfd0")
			_rect(image,Rect2i(18,18,4,16),ink)
			for y in range(6,21):
				var half := (y-6)*0.8
				_rect(image,Rect2i(20-int(half),y,maxi(1,int(half)*2+1),1),ink)
		"order_attack", "order_fire_at_will", "order_call_fire", "order_lay_guns", "order_recover_guns":
			var ink := Color("#ff8270")
			_circle(image,Vector2(20,20),12,ink)
			_circle(image,Vector2(20,20),9,BG)
			_rect(image,Rect2i(19,4,2,32),ink)
			_rect(image,Rect2i(4,19,32,2),ink)
			_circle(image,Vector2(20,20),3,Color("#f2d16b"))
		"order_suppress":
			for y in [10,19,28]:
				_rect(image,Rect2i(7,y,17,2),Color("#aeb8b0"))
				_circle(image,Vector2(28,y+1),3,Color("#f2d16b"))
			_rect(image,Rect2i(34,7,2,26),Color("#f2d16b"))
		"order_breach":
			_rect(image,Rect2i(4,14,32,5),Color("#c9a45c")) # Deck.
			_rect(image,Rect2i(4,10,32,2),Color("#aeb8b0"))
			for x in [9,19,29]: _rect(image,Rect2i(x,19,3,13),Color("#aeb8b0"))
			_rect(image,Rect2i(4,31,32,3),Color("#4d8fc4"))
		"order_search": # A search box with a zigzag pass through it.
			for edge: Rect2i in [Rect2i(6,8,28,2),Rect2i(6,30,28,2),Rect2i(6,8,2,24),Rect2i(32,8,2,24)]: _rect(image,edge,Color("#aeb8b0"))
			for i in 20:
				_rect(image,Rect2i(10+i,13,2,2),Color("#69dfd0"))
				_rect(image,Rect2i(29-i,13+i/2,2,2),Color("#69dfd0"))
				_rect(image,Rect2i(10+i,24,2,2),Color("#69dfd0"))
		"order_fall_back": # Arrow dropping back, the covering fire above it.
			var ink := Color("#69dfd0")
			_rect(image,Rect2i(18,10,4,16),ink)
			for y in range(22,35):
				var half := (34-y)*0.8
				_rect(image,Rect2i(20-int(half),y,maxi(1,int(half)*2+1),1),ink)
			for x in [7,19,31]: _circle(image,Vector2(x+1,6),3,Color("#f2d16b"))
		"order_bound_advance": # Twin leapfrog arrows: overwatch base and bounding spearhead.
			var overwatch := Color("#f2d16b")
			var bound := Color("#69dfd0")
			_circle(image,Vector2(12,29),4,overwatch)
			_rect(image,Rect2i(10,17,4,9),overwatch)
			for y in range(11,18):
				var half := (y-11)*0.75
				_rect(image,Rect2i(12-int(half),y,maxi(1,int(half)*2+1),1),overwatch)
			_rect(image,Rect2i(25,16,4,17),bound)
			for y in range(6,17):
				var half := (y-6)*0.75
				_rect(image,Rect2i(27-int(half),y,maxi(1,int(half)*2+1),1),bound)
		"order_get_cover": # Parapet shield wall with sheltered chevron behind it.
			var wall := Color("#aeb8b0")
			var crest := Color("#69dfd0")
			_rect(image,Rect2i(6,10,28,5),wall)
			for x in [6,16,26]: _rect(image,Rect2i(x,6,8,5),wall)
			_circle(image,Vector2(20,23),4,crest)
			_rect(image,Rect2i(15,27,10,7),crest)
		"order_prone": # Low prone silhouette on ground baseline with drop arrow.
			var ground_c := Color("#aeb8b0")
			var figure_c := Color("#9be0b0")
			_rect(image,Rect2i(5,31,30,2),ground_c)
			_circle(image,Vector2(29,26),3,figure_c)
			_rect(image,Rect2i(10,25,16,5),figure_c)
			_rect(image,Rect2i(31,26,5,2),Color("#f2d16b"))
			_rect(image,Rect2i(18,7,4,9),Color("#f2d16b"))
			for y in range(15,21):
				var half := (20-y)*0.8
				_rect(image,Rect2i(20-int(half),y,maxi(1,int(half)*2+1),1),Color("#f2d16b"))
		"order_capture":
			_rect(image,Rect2i(11,6,3,28),Color("#e5e8df"))
			_rect(image,Rect2i(14,7,16,11),Color("#f2d16b"))
			_rect(image,Rect2i(7,33,23,2),Color("#aeb8b0"))
		"infantry":
			for x in [9,20,31]:
				_soldier(image,x,30,Color("#596748"))
		"research_facility":
			_rect(image,Rect2i(5,20,30,14),Color("#597d85"))
			_rect(image,Rect2i(11,7,2,14),METAL)
			_circle(image,Vector2(12,9),6,SIGNAL)
			for x in [10,19,28]: _rect(image,Rect2i(x,24,4,5),METAL)
		"sniper_team": # A scoped long rifle over one ghillie soldier.
			_soldier(image,14,33,Color("#5f6b3a"))
			_rect(image,Rect2i(10,15,28,2),METAL)
			_rect(image,Rect2i(19,11,9,3),SIGNAL)
		"javelin_infantry":
			for x in [9,20,31]:
				_soldier(image,x,30,Color("#596748"))
			_rect(image,Rect2i(12,9,21,3),Color("#c9d6d9"))
			_rect(image,Rect2i(30,7,5,7),Color("#d9573e"))
			_rect(image,Rect2i(15,13,3,7),Color("#9aabaf"))
		"commander":
			_soldier(image,20,31,Color("#a99a55"))
			_rect(image,Rect2i(10,6,20,3),SIGNAL)
			_rect(image,Rect2i(18,3,4,9),SIGNAL)
		"engineer":
			for x in [13,27]:
				_soldier(image,x,30,Color("#8a7436"))
			_rect(image,Rect2i(30,6,8,8),Color("#d8c27a"))
			_rect(image,Rect2i(32,8,4,4),BG)
		"drone_infantry":
			_soldier(image,11,31,Color("#46707c"))
			_soldier(image,24,31,Color("#46707c"))
			_rect(image,Rect2i(22,8,14,2),Color("#c9d6d9"))
			_rect(image,Rect2i(28,4,2,10),Color("#c9d6d9"))
			_rect(image,Rect2i(27,7,4,4),Color("#f2d16b"))
		"fpv_drone", "short_range_drone":
			var paint := Color("#e2ba66") if product == "fpv_drone" else Color("#69b2c0")
			for i in range(-10,11):
				_rect(image,Rect2i(19+i,19+i,3,3),paint)
				_rect(image,Rect2i(19+i,19-i,3,3),paint)
			for at in [Vector2(9,9),Vector2(31,9),Vector2(9,31),Vector2(31,31)]:
				_circle(image,at,5,METAL)
				_circle(image,at,3,BG)
			_rect(image,Rect2i(17,15,7,11),paint)
			_rect(image,Rect2i(18,18,5,6),Color("#ff8270") if product == "fpv_drone" else EDGE)
		"technical", "anti_armor":
			var armored := product == "anti_armor"
			_rect(image,Rect2i(4,20,32,8),Color("#8a7d5f") if not armored else Color("#6f7a66"))
			_rect(image,Rect2i(22,13,12,8),Color("#a89c78") if not armored else Color("#86927c"))
			_circle(image,Vector2(11,29),4,Color("#15181a"))
			_circle(image,Vector2(29,29),4,Color("#15181a"))
			_rect(image,Rect2i(8,13,3,7),Color("#3a3d3a"))
			if armored:
				_rect(image,Rect2i(2,10,16,3),Color("#d8d2c0"))
				_rect(image,Rect2i(2,10,3,3),Color("#d9573e"))
			else:
				_rect(image,Rect2i(4,13,9,2),Color("#d8d2c0"))
		"cargo_truck":
			_rect(image,Rect2i(4,22,32,6),Color("#5f6457"))
			_rect(image,Rect2i(4,12,21,11),Color("#b88d4e"))
			_rect(image,Rect2i(26,14,10,9),Color("#7b856b"))
			_rect(image,Rect2i(30,16,5,4),Color("#69b2c0"))
			for cx in [10,18,30]:
				_circle(image,Vector2(cx,29),3.5,Color("#15181a"))
		"train":
			_rect(image,Rect2i(2,30,36,2),METAL)
			_rect(image,Rect2i(4,15,15,12),Color("#3a5942")) # Locomotive hood/cab.
			_rect(image,Rect2i(13,11,5,5),Color("#496e52"))
			_rect(image,Rect2i(4,19,15,2),Color("#f2d16b"))
			_rect(image,Rect2i(21,14,15,13),Color("#944638")) # Boxcar.
			for x in [7,12,17,24,33]:
				_circle(image,Vector2(x,28),2.5,Color("#15181a"))
		"bmp2":
			_tracked(image,Color("#6f7a5a"),Rect2i(14,12,12,6),Rect2i(2,14,14,2))
		"chinook":
			_rect(image,Rect2i(6,17,28,7),Color("#819362"))
			_rect(image,Rect2i(2,12,14,2),Color("#c9c3a8"))
			_rect(image,Rect2i(24,10,14,2),Color("#c9c3a8"))
			_rect(image,Rect2i(9,24,4,3),Color("#15181a"))
			_rect(image,Rect2i(27,24,4,3),Color("#15181a"))
		"apache":
			_rect(image,Rect2i(17,8,7,18),Color("#819362"))
			_rect(image,Rect2i(19,25,3,11),Color("#819362"))
			_rect(image,Rect2i(15,33,11,2),METAL)
			_rect(image,Rect2i(13,19,15,3),Color("#819362"))
			_rect(image,Rect2i(10,17,3,10),Color("#b7bea1"))
			_rect(image,Rect2i(28,17,3,10),Color("#b7bea1"))
			_rect(image,Rect2i(18,9,5,6),Color("#69b2c0"))
			_rect(image,Rect2i(3,16,34,2),METAL)
			_rect(image,Rect2i(20,3,2,29),METAL)
			_circle(image,Vector2(21,17),3,Color("#78866c"))
		"little_bird": # Side view: egg cabin, thin tail boom, skids.
			_circle(image,Vector2(14,21),8,Color("#819362"))
			_circle(image,Vector2(11,19),4,Color("#69b2c0"))
			_rect(image,Rect2i(20,18,17,3),Color("#819362"))
			_rect(image,Rect2i(35,12,2,12),METAL)
			_rect(image,Rect2i(2,9,26,2),METAL)
			_rect(image,Rect2i(14,10,2,4),METAL)
			_rect(image,Rect2i(6,32,18,2),METAL)
		"f18":
			_plane(image,Vector2i(20,20),Color("#b7c5ce"))
		"c130": # Top view: straight high wing, four engines, broad tail.
			_rect(image,Rect2i(17,3,6,34),Color("#8e9690"))
			_rect(image,Rect2i(2,13,36,4),Color("#8e9690"))
			for x in [6,12,26,32]: _rect(image,Rect2i(x,10,3,6),METAL)
			_rect(image,Rect2i(11,32,18,3),Color("#8e9690"))
			_rect(image,Rect2i(18,4,4,3),Color("#69b2c0"))
		"helo_factory", "air_factory":
			_factory(image,Color("#788898"))
			if product == "helo_factory":
				_rect(image,Rect2i(18,4,4,9),METAL)
				_rect(image,Rect2i(9,7,22,2),METAL)
				_circle(image,Vector2(20,8),3,SIGNAL)
			else:
				_rect(image,Rect2i(19,2,2,13),METAL)
				for y in range(7,12):
					var half := y-5
					_rect(image,Rect2i(20-half,y,half*2+1,1),METAL)
		"apc":
			_tracked(image,Color("#56624a"),Rect2i(10,12,18,6),Rect2i(24,14,8,2))
		"bradley":
			_tracked(image,Color("#8a7f62"),Rect2i(13,11,14,7),Rect2i(3,13,12,2))
			_rect(image,Rect2i(26,9,6,4),Color("#3a3d3a")) # Missile box.
		"abrams":
			_tracked(image,Color("#9a8c66"),Rect2i(12,10,16,8),Rect2i(0,12,14,3))
		"mortar_60", "mortar_81", "mortar_120":
			_rect(image,Rect2i(8,30,25,4),METAL)
			for i in 21: _rect(image,Rect2i(21-i/2,29-i,5,2),METAL)
			for i in 14: _rect(image,Rect2i(22+i/2,17+i,2,2),SIGNAL)
		"artillery_105", "artillery_155":
			var heavy := product == "artillery_155"
			for i in (14 if heavy else 11):
				_rect(image,Rect2i(8+i*2,20-i,3,2 if not heavy else 3),Color("#2f342c")) # Raised barrel.
			_rect(image,Rect2i(4,22,22,5),Color("#4f5a43"))
			_rect(image,Rect2i(22,26,14,3),Color("#4f5a43")) # Trail.
			_circle(image,Vector2(12,29),5,Color("#15181a"))
		"breacher":
			_rect(image,Rect2i(9,19,25,9),Color("#566243")) # Hull.
			_rect(image,Rect2i(8,9,28,3),Color("#a6a88a")) # Folded bridge, two layers.
			_rect(image,Rect2i(8,14,28,3),Color("#a6a88a"))
			_rect(image,Rect2i(3,17,4,13),Color("#8e8e86")) # Plough.
			_rect(image,Rect2i(9,27,26,6),Color("#15181a"))
		"bulldozer":
			_rect(image,Rect2i(10,14,22,10),Color("#d1a33a"))
			_rect(image,Rect2i(18,8,9,7),Color("#b98c2c"))
			_rect(image,Rect2i(3,12,4,16),Color("#8e8e86")) # Blade.
			_rect(image,Rect2i(8,24,26,6),Color("#15181a"))
		"miner":
			_rect(image,Rect2i(4,16,32,9),Color("#8a6a4a"))
			_rect(image,Rect2i(24,9,10,8),Color("#a88866"))
			_rect(image,Rect2i(6,10,14,6),Color("#c9a227")) # Ore load.
			_circle(image,Vector2(10,28),4,Color("#15181a"))
			_circle(image,Vector2(30,28),4,Color("#15181a"))
		"engineer_technical":
			_rect(image,Rect2i(4,20,32,8),Color("#8a7436"))
			_rect(image,Rect2i(22,13,12,8),Color("#a48d4a"))
			_circle(image,Vector2(11,29),4,Color("#15181a"))
			_circle(image,Vector2(29,29),4,Color("#15181a"))
			_rect(image,Rect2i(5,12,14,8),Color("#6f664f")) # Barrier blocks in the bed.
			_rect(image,Rect2i(11,12,1,8),Color("#4f4a3a"))
			_rect(image,Rect2i(30,4,8,8),Color("#d8c27a")) # Engineer mark.
			_rect(image,Rect2i(32,6,4,4),BG)
		"s300":
			_rect(image,Rect2i(3,24,34,7),Color("#819362"))
			_rect(image,Rect2i(28,17,9,9),Color("#a1ad81"))
			for x in [9,17,28,34]: _circle(image,Vector2(x,32),3,EDGE)
			for x in [7,13,19]:
				_rect(image,Rect2i(x,5,4,21),METAL)
				_rect(image,Rect2i(x,4,4,3),SIGNAL)
		"antiair_battery":
			_circle(image,Vector2(20,29),15,Color("#727c77"))
			_rect(image,Rect2i(7,27,26,6),Color("#a1ad81"))
			for x in [9,17,25]:
				_rect(image,Rect2i(x,5,5,23),METAL)
				_rect(image,Rect2i(x,4,5,3),SIGNAL)
		"jammer_infantry":
			_soldier(image,12,34,Color("#819362"))
			_soldier(image,27,34,Color("#819362"))
			_rect(image,Rect2i(19,6,2,16),METAL) # Mast.
			for y in [5,9]: _rect(image,Rect2i(13,y,14,2),SIGNAL)
		"sa7_infantry":
			_soldier(image,12,34,Color("#819362"))
			_soldier(image,27,34,Color("#819362"))
			_rect(image,Rect2i(9,9,27,4),METAL)
			_rect(image,Rect2i(32,8,5,6),SIGNAL)
			_rect(image,Rect2i(17,13,3,5),Color("#819362"))
		"ew_vehicle", "mobile_radar":
			_rect(image,Rect2i(4,21,32,8),Color("#657165"))
			_rect(image,Rect2i(23,14,10,8),Color("#737e71"))
			_circle(image,Vector2(11,30),4,Color("#15181a"))
			_circle(image,Vector2(29,30),4,Color("#15181a"))
			_rect(image,Rect2i(13,11,2,10),Color("#c9d6d9"))
			_rect(image,Rect2i(8,8,12,2),Color("#c9d6d9"))
			if product == "mobile_radar":
				_circle(image,Vector2(14,10),8,SIGNAL)
				_circle(image,Vector2(14,10),5,BG)
				_rect(image,Rect2i(13,9,9,2),METAL)
		# Engineer works (engineer build bar).
		"trench":
			_rect(image,Rect2i(3,11,34,20),Color("#796747"))
			_rect(image,Rect2i(5,16,30,9),Color("#29241e"))
			for x in [8,18,28]:
				_rect(image,Rect2i(x,15,2,11),Color("#a28d68"))
		"wall":
			for row in 3:
				for col in 4:
					var shift := 4 if row % 2 == 1 else 0
					_rect(image,Rect2i(2+col*9+shift,12+row*7,8,6),Color("#8b7f63"))
			_rect(image,Rect2i(2,33,36,2),Color("#4a463a"))
		"bunker":
			_rect(image,Rect2i(3,24,34,8),Color("#8d8461")) # Sandbags.
			_rect(image,Rect2i(7,14,26,12),Color("#77776f"))
			_rect(image,Rect2i(5,11,30,4),Color("#66665f"))
			_rect(image,Rect2i(12,18,16,3),Color("#1d1f1c")) # Slit.
		"minefield":
			_rect(image,Rect2i(2,30,36,2),Color("#c0392b")) # Tape.
			for x in [4,20,35]:
				_rect(image,Rect2i(x,22,2,12),Color("#d9d2b5"))
			for i in 7: # Warning triangle.
				_rect(image,Rect2i(20-i,6+i*2,i*2+1,2),Color("#c0392b"))
			_rect(image,Rect2i(19,9,3,6),Color("#f6eed4"))
			_circle(image,Vector2(10,36),2,Color("#3e3a2c"))
			_circle(image,Vector2(28,37),2,Color("#3e3a2c"))
		# Buildings (Bulldozer build bar).
		"barracks":
			_rect(image,Rect2i(4,18,32,14),Color("#7d7a5c"))
			_rect(image,Rect2i(2,14,36,5),Color("#5b5a44")) # Roof.
			for x in [8,16,24]:
				_rect(image,Rect2i(x,22,4,4),Color("#1d211d"))
			_rect(image,Rect2i(31,4,2,11),Color("#c9c3a8"))
			_rect(image,Rect2i(33,4,6,4),Color("#d9573e")) # Flag.
		"vehicle_factory", "artillery_factory", "munitions_foundry":
			_factory(image,Color("#8c9482"))
			if product == "vehicle_factory":
				_rect(image,Rect2i(10,4,20,8),METAL)
				for x in [14,26]: _circle(image,Vector2(x,12),3,EDGE)
			elif product == "artillery_factory":
				for i in 10: _rect(image,Rect2i(10+i*2,13-i,3,2),METAL)
				_rect(image,Rect2i(8,12,17,3),SIGNAL)
			else:
				for x in [10,18,26]:
					_rect(image,Rect2i(x,4,5,10),SIGNAL)
					_rect(image,Rect2i(x+1,2,3,3),METAL)
		"uav_factory":
			_rect(image,Rect2i(3,18,34,14),Color("#5f6f73"))
			_rect(image,Rect2i(3,15,34,4),Color("#4a585b"))
			_rect(image,Rect2i(14,24,12,8),Color("#22292b"))
			_rect(image,Rect2i(10,7,20,2),Color("#c9d6d9")) # Drone above the roof.
			_rect(image,Rect2i(17,5,6,5),Color("#f2d16b"))
		"construction_center":
			_rect(image,Rect2i(3,20,24,12),Color("#8c7a52"))
			_rect(image,Rect2i(3,17,24,4),Color("#6f603f"))
			_rect(image,Rect2i(31,6,3,26),Color("#d1a33a")) # Crane mast.
			_rect(image,Rect2i(14,6,24,3),Color("#d1a33a")) # Jib.
			_rect(image,Rect2i(16,9,1,7),Color("#c9c3a8"))
			_rect(image,Rect2i(14,15,5,3),Color("#5a5f5a"))
		"gold_mine":
			_rect(image,Rect2i(6,14,28,18),Color("#4a3f33"))
			_circle(image,Vector2(20,26),8,Color("#15181a")) # Adit.
			_rect(image,Rect2i(12,26,16,6),Color("#15181a"))
			_circle(image,Vector2(9,31),3,Color("#f2c84b"))
			_circle(image,Vector2(31,30),4,Color("#f2c84b"))
		"iron_mine":
			_rect(image,Rect2i(6,14,28,18),Color("#4a3f33"))
			_circle(image,Vector2(20,26),8,Color("#15181a")) # Adit.
			_rect(image,Rect2i(12,26,16,6),Color("#15181a"))
			_circle(image,Vector2(9,31),3,Color("#9a5f43")) # Rust-red ore.
			_circle(image,Vector2(31,30),4,Color("#9a5f43"))
		"rare_earth_mine":
			_rect(image,Rect2i(0,6,40,10),Color("#6b6a6e")) # Mountain rock behind the adit.
			_rect(image,Rect2i(6,14,28,18),Color("#4a4452"))
			_circle(image,Vector2(20,26),8,Color("#15181a")) # Adit.
			_rect(image,Rect2i(12,26,16,6),Color("#15181a"))
			_circle(image,Vector2(9,31),3,Color("#a58ad6")) # Violet rare-earth ore.
			_circle(image,Vector2(31,30),4,Color("#a58ad6"))
		"chip_factory":
			_rect(image,Rect2i(3,18,34,14),Color("#5d6f6a"))
			_rect(image,Rect2i(3,15,34,4),Color("#46544f"))
			_rect(image,Rect2i(12,4,16,12),Color("#2f3b34")) # A chip on the roof sign.
			_rect(image,Rect2i(15,7,10,6),Color("#4d6a5c"))
			for i in 3:
				_rect(image,Rect2i(14+i*5,2,2,2),Color("#d4b84a"))
			_rect(image,Rect2i(10,22,20,6),Color("#9fd8c8")) # Clean-room windows.
		"oil_well":
			for x in [12,26]:
				_rect(image,Rect2i(x,6,2,28),Color("#3a352d")) # Derrick legs.
			for y in [12,20,28]:
				_rect(image,Rect2i(12,y,16,2),Color("#3a352d"))
			_rect(image,Rect2i(16,2,8,4),Color("#9aa3ab"))
			_rect(image,Rect2i(2,34,36,4),Color("#4d4a44"))
			_circle(image,Vector2(33,30),3,Color("#15181a")) # Crude.
		"refinery":
			_rect(image,Rect2i(3,20,34,14),Color("#6b6152"))
			_circle(image,Vector2(12,18),7,Color("#b9b6aa")) # Tanks.
			_circle(image,Vector2(26,18),7,Color("#b9b6aa"))
			_rect(image,Rect2i(33,4,3,16),Color("#3a3f45")) # Flare stack.
			_rect(image,Rect2i(32,1,5,4),Color("#e0742a"))
		"uas_team_medium", "uas_team_large":
			var long_range := product == "uas_team_large"
			_rect(image,Rect2i(4,24,32,7),Color("#5f7f8a")) # Carrier truck.
			_rect(image,Rect2i(24,18,10,7),Color("#7fa0aa"))
			_circle(image,Vector2(11,32),4,Color("#15181a"))
			_circle(image,Vector2(29,32),4,Color("#15181a"))
			_rect(image,Rect2i(6,10,22 if long_range else 14,2),Color("#c9d6d9")) # Wing: longer for Long Range.
			_rect(image,Rect2i(15 if long_range else 12,5,3,12),Color("#c9d6d9"))
			_rect(image,Rect2i(14 if long_range else 11,9,5,4),Color("#f2d16b"))
		"steel_mill":
			_rect(image,Rect2i(3,18,34,14),Color("#5f6872"))
			_rect(image,Rect2i(3,15,34,4),Color("#464e57"))
			_rect(image,Rect2i(28,4,6,14),Color("#3a3f45")) # Stack.
			_rect(image,Rect2i(10,22,14,10),Color("#e0742a")) # Furnace glow.
		"road":
			_rect(image,Rect2i(4,8,32,26),Color("#6c675b"))
			_rect(image,Rect2i(8,12,24,18),Color("#8f8672"))
			_rect(image,Rect2i(19,12,2,18),Color("#d9d2b5"))
		"rail_track", "rail":
			_rect(image,Rect2i(4,12,32,16),Color("#6c675b"))
			for x in [8,15,22,29]:
				_rect(image,Rect2i(x,11,3,18),Color("#8f8776"))
			_rect(image,Rect2i(4,14,32,3),METAL)
			_rect(image,Rect2i(4,23,32,3),METAL)
		"airstrip":
			_rect(image,Rect2i(4,3,14,34),Color("#2b2c2a"))
			for y in [7,15,23,31]: _rect(image,Rect2i(10,y,2,4),Color("#d9d2b5"))
			_rect(image,Rect2i(20,12,16,18),Color("#4a4c48"))
			_rect(image,Rect2i(28,4,6,6),Color("#5f6a59"))
			_rect(image,Rect2i(27,14,2,14),SIGNAL)
		"rail_station":
			_rect(image,Rect2i(4,25,32,10),Color("#5a5850"))
			_rect(image,Rect2i(4,29,32,2),METAL)
			_rect(image,Rect2i(4,33,32,2),METAL)
			_rect(image,Rect2i(10,12,22,12),Color("#5f6a59"))
			_rect(image,Rect2i(9,10,24,3),Color("#3a403a"))
			_rect(image,Rect2i(6,7,3,20),SIGNAL)
			_rect(image,Rect2i(6,7,14,3),SIGNAL)
		"pipeline":
			_rect(image,Rect2i(5,15,16,9),Color("#d4af75"))
			_rect(image,Rect2i(16,15,9,18),Color("#d4af75"))
			_rect(image,Rect2i(19,25,16,8),Color("#d4af75"))
			for x in [8,28]: _rect(image,Rect2i(x,13 if x == 8 else 23,3,13),METAL)
			_rect(image,Rect2i(6,16,13,2),Color("#f2d16b"))
		"training_complex":
			_rect(image,Rect2i(4,22,32,12),Color("#6f7a55"))
			for x in [9,18,27]:
				_rect(image,Rect2i(x,10,2,12),METAL)
				_rect(image,Rect2i(x-3,8,8,6),Color("#d9573e"))
			_rect(image,Rect2i(4,32,32,2),Color("#5d6648"))
		"logistics_center":
			_factory(image,Color("#7d7a66"))
			for x in [6,15,24]: _rect(image,Rect2i(x,24,7,10),Color("#d4af75"))
		"basic_munitions_facility":
			_factory(image,Color("#6e7358"))
			_rect(image,Rect2i(3,17,34,2),SIGNAL)
			_rect(image,Rect2i(13,23,14,11),Color("#b88d4e"))
			for x in [8,17,26]:
				_rect(image,Rect2i(x,6,5,8),SIGNAL)
				_rect(image,Rect2i(x+1,2,3,4),Color("#d9573e"))
		"ammo_cache":
			_rect(image,Rect2i(4,19,32,15),Color("#596642"))
			_rect(image,Rect2i(3,17,34,3),Color("#444f32"))
			_rect(image,Rect2i(9,19,3,15),SIGNAL)
			_rect(image,Rect2i(28,19,3,15),SIGNAL)
			_rect(image,Rect2i(15,24,10,4),Color("#d4a843"))
			_rect(image,Rect2i(9,8,22,9),Color("#6b7850"))
			_rect(image,Rect2i(8,7,24,2),Color("#4c5738"))
			_rect(image,Rect2i(18,8,4,9),SIGNAL)
		"embassy":
			_rect(image,Rect2i(5,18,30,14),Color("#827b67"))
			_rect(image,Rect2i(3,14,34,5),Color("#615b4d"))
			for x in [9,16,23,30]:
				_rect(image,Rect2i(x,19,2,12),Color("#c9c3a8"))
			_rect(image,Rect2i(32,3,2,12),Color("#c9c3a8"))
			_rect(image,Rect2i(34,3,5,4),Color("#3f8f84"))
		_:
			_rect(image,Rect2i(10,10,20,20),Color("#5a5f5a"))
	return _finish(image)

static func _factory(image: Image, paint: Color) -> void:
	_rect(image,Rect2i(3,17,34,17),paint)
	_rect(image,Rect2i(2,14,36,4),paint.darkened(0.25))
	_rect(image,Rect2i(10,21,20,13),EDGE)
	for y in range(23,34,3): _rect(image,Rect2i(11,y,18,1),paint.darkened(0.25))

static func _plane(image: Image, at: Vector2i, paint: Color) -> void:
	_rect(image,Rect2i(at.x-2,at.y-14,5,29),paint)
	for y in range(-5,7):
		var half := 4+(y+5)
		_rect(image,Rect2i(at.x-half,at.y+y,half*2+1,1),paint)
	_rect(image,Rect2i(at.x-8,at.y+11,17,3),paint)
	_rect(image,Rect2i(at.x-1,at.y-11,3,7),Color("#69b2c0"))
	_rect(image,Rect2i(at.x-1,at.y+8,3,7),paint.darkened(0.25))

static func _finish(image: Image) -> Image:
	# One-pixel edging keeps the hand-drawn silhouettes legible at native HUD sizes.
	var source := image.duplicate() as Image
	for y in range(1,SIZE-1):
		for x in range(1,SIZE-1):
			var color := source.get_pixel(x,y)
			if color.is_equal_approx(BG):
				for delta: Vector2i in [Vector2i.LEFT,Vector2i.RIGHT,Vector2i.UP,Vector2i.DOWN]:
					if not source.get_pixel(x+delta.x,y+delta.y).is_equal_approx(BG):
						image.set_pixel(x,y,EDGE)
						break
			elif color.get_luminance() > 0.2 and source.get_pixel(x,y-1).is_equal_approx(BG):
				image.set_pixel(x,y,color.lightened(0.16))
	return image

static func _rect(image: Image, rect: Rect2i, color: Color) -> void:
	image.fill_rect(rect.intersection(Rect2i(0,0,SIZE,SIZE)),color)

static func _circle(image: Image, centre: Vector2, radius: float, color: Color) -> void:
	for y in range(int(centre.y-radius),int(centre.y+radius)+1):
		for x in range(int(centre.x-radius),int(centre.x+radius)+1):
			if x >= 0 and y >= 0 and x < SIZE and y < SIZE and Vector2(x,y).distance_to(centre) <= radius:
				image.set_pixel(x,y,color)

# Tracked armored vehicle facing left: hull, track band, turret and gun.
static func _tracked(image: Image, hull: Color, turret: Rect2i, gun: Rect2i) -> void:
	_rect(image,Rect2i(4,18,32,8),hull)
	_rect(image,Rect2i(3,25,34,6),Color("#1f221f"))
	for x in range(6,36,6):
		_circle(image,Vector2(x,28),2,Color("#4a4d48"))
	_rect(image,turret,hull.lightened(0.15))
	_rect(image,gun,Color("#2f342c"))

# A figure standing at `foot` (x, y of the boots).
static func _soldier(image: Image, x: int, foot: int, coat: Color) -> void:
	_rect(image,Rect2i(x-3,foot-14,6,10),coat)
	_rect(image,Rect2i(x-3,foot-4,2,4),coat.darkened(0.4))
	_rect(image,Rect2i(x+1,foot-4,2,4),coat.darkened(0.4))
	_circle(image,Vector2(x,foot-18),3.0,Color("#d9b48f"))
	_rect(image,Rect2i(x-3,foot-22,6,2),coat.darkened(0.2))

extends Control

const SITE_POSITIONS := {
	"gold_mine":Vector2(0.16,0.27),
	"oil_well":Vector2(0.15,0.56),
	"refinery":Vector2(0.29,0.70),
	"logistics_center":Vector2(0.40,0.48),
	"steel_mill":Vector2(0.49,0.22),
	"headquarters":Vector2(0.45,0.77),
	"export_hub":Vector2(0.75,0.48),
	"chip_factory":Vector2(0.79,0.25),
}
const SITE_LABELS := {
	"gold_mine":"GOLD MINE",
	"oil_well":"OIL WELL",
	"refinery":"REFINERY",
	"logistics_center":"LOGISTICS",
	"steel_mill":"STEEL MILL",
	"headquarters":"REAR BASE",
	"export_hub":"EXPORT HUB",
	"chip_factory":"CHIP FACTORY",
}
const SITE_COLORS := {
	"gold_mine":Color("d4b35e"),
	"oil_well":Color("846344"),
	"refinery":Color("ad744b"),
	"logistics_center":Color("4c91a5"),
	"steel_mill":Color("8b9b9b"),
	"headquarters":Color("577c99"),
	"export_hub":Color("e3cb82"),
	"chip_factory":Color("9b80b1"),
}
var font: Font


func _ready() -> void:
	font = ThemeDB.fallback_font
	custom_minimum_size = Vector2(580,420)


func _draw() -> void:
	draw_rect(Rect2(Vector2.ZERO,size),Color("101c25"))
	_draw_grid()
	_draw_terrain()
	_draw_roads()
	_draw_outbound_route()
	_draw_sites()
	_draw_trucks()
	_draw_legend()


func _point(id: String) -> Vector2:
	var p: Vector2 = SITE_POSITIONS[id]
	return Vector2(p.x*size.x,p.y*size.y)


func _draw_grid() -> void:
	for x in range(1,8):
		var px := size.x*float(x)/8.0
		draw_line(Vector2(px,0),Vector2(px,size.y),Color(0.30,0.41,0.45,0.14),1.0)
	for y in range(1,6):
		var py := size.y*float(y)/6.0
		draw_line(Vector2(0,py),Vector2(size.x,py),Color(0.30,0.41,0.45,0.14),1.0)


func _draw_terrain() -> void:
	var tree_color := Color("30463f")
	for tree: Vector2 in [
		Vector2(0.09,0.20),Vector2(0.25,0.18),Vector2(0.34,0.29),
		Vector2(0.61,0.17),Vector2(0.91,0.22),Vector2(0.88,0.69),
		Vector2(0.29,0.87),Vector2(0.12,0.80),Vector2(0.62,0.87),
	]:
		draw_circle(Vector2(tree.x*size.x,tree.y*size.y),size.x*0.055,Color(tree_color,0.55))
		draw_arc(Vector2(tree.x*size.x,tree.y*size.y),size.x*0.055,0,TAU,24,Color("58715d",0.48),1.0)
	for hill: Vector2 in [Vector2(0.52,0.39),Vector2(0.89,0.43),Vector2(0.19,0.40)]:
		var center := Vector2(hill.x*size.x,hill.y*size.y)
		draw_arc(center,size.x*0.045,PI,TAU,20,Color("a3a383",0.30),1.0)
		draw_arc(center+Vector2(0,4),size.x*0.055,PI,TAU,20,Color("a3a383",0.24),1.0)


func _draw_road(from: Vector2, to: Vector2) -> void:
	draw_line(from,to,Color("101719"),12.0,true)
	draw_line(from,to,Color("8c8a78"),8.0,true)
	draw_line(from,to,Color("c4b995",0.55),1.0,true)


func _draw_roads() -> void:
	var logistics := _point("logistics_center")
	var hub := _point("export_hub")
	var base := _point("headquarters")
	_draw_road(base,logistics)
	_draw_road(logistics,hub)
	for id: String in ["gold_mine","oil_well","refinery","steel_mill","chip_factory"]:
		_draw_road(logistics,_point(id))
	_draw_road(_point("oil_well"),_point("refinery"))


func _draw_outbound_route() -> void:
	var start := _point("export_hub")+Vector2(size.x*0.035,0)
	var finish := Vector2(size.x*0.96,start.y-size.y*0.08)
	draw_line(start,finish,Color("101719"),12.0,true)
	draw_line(start,finish,Color("8c8a78"),8.0,true)
	draw_line(start,finish,Color("c4b995",0.55),1.0,true)
	draw_string(font,finish-Vector2(78,-20),"TO FRONT",HORIZONTAL_ALIGNMENT_LEFT,-1,11,Color("d7d2bd"))
	draw_colored_polygon(PackedVector2Array([
		finish+Vector2(0,-6),finish+Vector2(12,0),finish+Vector2(0,6),
	]),Color("e3cb82"))


func _draw_sites() -> void:
	draw_string(font,Vector2(16,24),"PLAYER ECONOMIC HUB  /  PROVISIONAL LOCAL MAP",HORIZONTAL_ALIGNMENT_LEFT,-1,12,Color("b8c5c0"))
	for id: String in SITE_POSITIONS:
		var point := _point(id)
		var color: Color = SITE_COLORS[id]
		if id == "headquarters":
			draw_rect(Rect2(point-Vector2(14,11),Vector2(28,22)),color)
			draw_rect(Rect2(point-Vector2(14,11),Vector2(28,22)),Color("d4dfd9"),false,1.0)
		else:
			draw_rect(Rect2(point-Vector2(8,8),Vector2(16,16)),color)
			draw_rect(Rect2(point-Vector2(8,8),Vector2(16,16)),Color("d4dfd9"),false,1.0)
		if id == "export_hub":
			draw_arc(point,15,0,TAU,24,Color("f1d187"),2.0)
			draw_line(point+Vector2(-5,0),point+Vector2(5,0),Color("f1d187"),1.0)
			draw_line(point+Vector2(0,-5),point+Vector2(0,5),Color("f1d187"),1.0)
		draw_string(font,point+Vector2(-34,25),SITE_LABELS[id],HORIZONTAL_ALIGNMENT_LEFT,-1,9,Color("e1e2d9"))


func _draw_trucks() -> void:
	var start := _point("logistics_center")
	var finish := _point("export_hub")
	for t: float in [0.26,0.50,0.74]:
		var p := start.lerp(finish,t)
		draw_rect(Rect2(p-Vector2(4,3),Vector2(8,6)),Color("d7ddd2"))
		draw_circle(p+Vector2(-2,4),1.5,Color("172126"))
		draw_circle(p+Vector2(2,4),1.5,Color("172126"))


func _draw_legend() -> void:
	draw_line(Vector2(17,size.y-22),Vector2(44,size.y-22),Color("8c8a78"),6.0)
	draw_string(font,Vector2(52,size.y-18),"Road / truck access",HORIZONTAL_ALIGNMENT_LEFT,-1,11,Color("cbd4ce"))
	draw_rect(Rect2(Vector2(197,size.y-27),Vector2(10,10)),SITE_COLORS.export_hub)
	draw_string(font,Vector2(214,size.y-18),"Export Hub",HORIZONTAL_ALIGNMENT_LEFT,-1,11,Color("cbd4ce"))
	draw_circle(Vector2(323,size.y-22),4,SITE_COLORS.logistics_center)
	draw_string(font,Vector2(333,size.y-18),"Logistics Center",HORIZONTAL_ALIGNMENT_LEFT,-1,11,Color("cbd4ce"))

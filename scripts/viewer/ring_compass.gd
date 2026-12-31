extends Control
## Camera-relative positive axes. Never put a global X metre value in Vector3.
const Ring := preload("res://scripts/world/ring/ring_world.gd")
const INK := [Color("#ff9984"),Color("#97e5ac"),Color("#7fd2ff")]
var basis := Basis.IDENTITY
var caption := ""
var background := preload("res://scripts/viewer/preview_hud.gd").style(Color("#102937bc"),0,9)
var coords := PackedStringArray()


func _ready() -> void:
	mouse_filter = MOUSE_FILTER_IGNORE
	custom_minimum_size = Vector2(260,110)


func locate(label: String, x: int, y: float, z: int) -> void:
	caption = label
	coords = PackedStringArray(["%.3f km"%(Ring.along(x)*.001),"%.0f m"%y,"%.3f km"%(Ring.across(z)*.001)])
	queue_redraw()


func orient(camera: Camera3D) -> void:
	basis = camera.basis.transposed()
	queue_redraw()


func _draw() -> void:
	if coords.is_empty(): return
	var center := Vector2(56,55)
	var font := get_theme_default_font()
	draw_style_box(background,Rect2(Vector2.ZERO,size))
	draw_arc(center,45.,0,TAU,80,Color("#476473"),1.,true)
	draw_string(font,Vector2(111,22),caption,HORIZONTAL_ALIGNMENT_LEFT,-1,14,Color("#e1ebe8"))
	for i in 3:
		var axis := basis[i]
		var v := Vector2(axis.x,-axis.y)
		var color: Color = INK[i]
		var name_axis := "XYZ"[i]
		var tip := center+v*33.
		if v.length()>.14:
			draw_line(center-v*24.,center,Color(color,.26),1.,true)
			draw_line(center,tip,color,2.,true)
			var f := v.normalized()
			var side := f.orthogonal()*3.
			draw_colored_polygon(PackedVector2Array([tip+f*3.,tip-f*5.+side,tip-f*5.-side]),color)
			tip += f*10.
		else:
			draw_arc(center,5.,0,TAU,16,color,1.5,true)
			tip = center+Vector2(-11,-9)
		draw_string_outline(font,tip+Vector2(-4,5),name_axis,HORIZONTAL_ALIGNMENT_LEFT,-1,13,3,Color("#0b1c29"))
		draw_string(font,tip+Vector2(-4,5),name_axis,HORIZONTAL_ALIGNMENT_LEFT,-1,13,color)
		var y := 45+i*23
		draw_string(font,Vector2(111,y),["X 沿環","Y 高程","Z 跨環"][i],HORIZONTAL_ALIGNMENT_LEFT,-1,13,color)
		var font_size := 11 if coords[i].length()>14 else 13
		draw_string(font,Vector2(153,y),coords[i],HORIZONTAL_ALIGNMENT_RIGHT,100,font_size,color)
	draw_circle(center,2.5,Color.WHITE,true,-1.,true)

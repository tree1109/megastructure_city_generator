extends Control
## One screen-space layer above both terrain and the streamed city viewport.
const Hud := preload("res://scripts/viewer/preview_hud.gd")
const RED := Color("#ff393e")
const INK := Color("#170f18ec")
var panel := PanelContainer.new()
var row := HBoxContainer.new()
var caption := Label.new()
var notice := Label.new()
var tip := Vector2.INF
var arrow := Vector2.ZERO
var expires := 0


func setup() -> void:
	mouse_filter = MOUSE_FILTER_IGNORE
	set_anchors_and_offsets_preset(PRESET_FULL_RECT)
	z_index = 4
	add_child(panel)
	panel.set_anchors_and_offsets_preset(PRESET_CENTER_TOP)
	panel.offset_top = Hud.TOP
	panel.grow_horizontal = GROW_DIRECTION_BOTH
	panel.add_theme_stylebox_override("panel",Hud.style(Color("#102937ed"),7,8))
	panel.add_child(row)
	row.add_theme_constant_override("separation",12)
	row.add_child(caption)
	caption.add_theme_color_override("font_color",Color("#ffe1a6"))
	caption.add_theme_font_size_override("font_size",14)
	add_child(notice)
	notice.set_anchors_and_offsets_preset(PRESET_CENTER_TOP)
	notice.offset_top = Hud.TOP+100.
	notice.grow_horizontal = GROW_DIRECTION_BOTH
	notice.add_theme_stylebox_override("normal",Hud.style(Color("#48212af5"),10,7))
	notice.add_theme_color_override("font_color",Color("#fff1de"))
	notice.mouse_filter = MOUSE_FILTER_IGNORE
	notice.hide()


func warn(message: String) -> void:
	notice.text = message
	notice.reset_size()
	expires = Time.get_ticks_msec()+3500
	notice.show()


func update_pin(message: String, pixel: Vector2, bounds: Rect2) -> void:
	if notice.visible and Time.get_ticks_msec()>=expires: notice.hide()
	if caption.text!=message:
		caption.text = message
		panel.reset_size()
	var target := pixel
	var direction := Vector2.ZERO
	if pixel.is_finite():
		if bounds.size.x<100. or bounds.size.y<160.: bounds = Rect2(Vector2.ZERO,size)
		var low := bounds.position+Vector2(20,56)
		var high := bounds.end-Vector2(20,18)
		target = pixel.clamp(low,high)
		if panel.get_rect().grow_individual(18.,0.,18.,52.).has_point(target):
			target.y = panel.get_rect().end.y+52.
		if target!=pixel: direction = target.direction_to(pixel)
	if target==tip and direction==arrow: return
	tip = target
	arrow = direction
	queue_redraw()


func _draw() -> void:
	if not tip.is_finite(): return
	if arrow!=Vector2.ZERO:
		var side := arrow.orthogonal()*5.
		var base := tip+arrow*6.
		draw_colored_polygon(PackedVector2Array([base-side,tip+arrow*15.,base+side]),RED)
	draw_pin(self,tip)


static func draw_pin(layer: Control, point: Vector2) -> void:
	var centre := point-Vector2(0,32)
	var path := PackedVector2Array([point])
	for i in 37:
		path.append(centre+Vector2.from_angle(lerpf(PI-.42,TAU+.42,i/36.))*13.)
	path.append(point)
	layer.draw_polyline(path,INK,7.,true)
	layer.draw_polyline(path,RED,4.,true)
	layer.draw_circle(centre,7.,INK,true,-1.,true)
	layer.draw_circle(centre,5.5,RED,true,-1.,true)

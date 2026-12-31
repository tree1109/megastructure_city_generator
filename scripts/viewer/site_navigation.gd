extends Control
## Anchor to a flat terrain footprint in camera space. World elevation changes
## between sites must never shift the button underneath the pointer.
const Compass := preload("res://scripts/viewer/ring_compass.gd")
const Volume := preload("res://scripts/world/ring/structure_volume.gd")
const DIRECTIONS := [Vector2i.RIGHT,Vector2i.LEFT,Vector2i.DOWN,Vector2i.UP]
const RADIUS := 32.
signal requested(direction: Vector2i)
var arrows: Dictionary[Vector2i,Arrow] = {}
var edge_distance := float(Volume.HALF+Volume.MARGIN*Volume.BAY)
var camera: Camera3D
var volume: Volume
var area := Rect2()
var pan := Vector3.ZERO
var section_axis := -1


class Arrow extends BaseButton:
	var heading := Vector2.RIGHT
	var ink: Color
	var label: String

	func _init(direction: Vector2i) -> void:
		label = ("+" if direction.x+direction.y>0 else "−")+("X" if direction.x else "Z")
		ink = Compass.INK[0 if direction.x else 2]
		size = Vector2.ONE*RADIUS*2.
		focus_mode = FOCUS_NONE
		mouse_default_cursor_shape = CURSOR_POINTING_HAND
		mouse_entered.connect(queue_redraw)
		mouse_exited.connect(queue_redraw)
		button_down.connect(queue_redraw)
		button_up.connect(queue_redraw)

	func _has_point(point: Vector2) -> bool:
		return point.distance_squared_to(size*.5)<=size.x*size.x*.25

	func _draw() -> void:
		var hover := is_hovered() and not disabled
		var dark := Color("#0b2030")
		var tone := ink if not disabled else Color("#71828b")
		var center := size*.5
		var scale_by := .93 if is_pressed() else (1.08 if hover else 1.)
		var shape := PackedVector2Array()
		for v in [Vector2(-24,-13),Vector2(3,-13),Vector2(3,-21),Vector2(27,0),Vector2(3,21),Vector2(3,13),Vector2(-24,13)]:
			shape.append(center+(heading*v.x+heading.orthogonal()*v.y)*scale_by)
		draw_colored_polygon(shape,tone if hover else dark)
		shape.append(shape[0])
		draw_polyline(shape,Color("#061119bf"),5.,true)
		draw_polyline(shape,tone,2.5,true)
		var pos := center-heading*7.+Vector2(-13,5)
		draw_string(get_theme_default_font(),pos,label,HORIZONTAL_ALIGNMENT_CENTER,26,14,dark if hover else tone)


func _ready() -> void:
	mouse_filter = MOUSE_FILTER_IGNORE
	set_anchors_and_offsets_preset(PRESET_FULL_RECT)
	for d in DIRECTIONS:
		var button := Arrow.new(d)
		button.pressed.connect(requested.emit.bind(d))
		arrows[d] = button
		add_child(button)
	resized.connect(_layout)


func align_to(cam: Camera3D, site: Volume, offset: Vector3, cut_axis: int) -> void:
	camera = cam
	pan = offset
	section_axis = cut_axis
	if volume!=site:
		volume = site
		for d: Vector2i in arrows:
			var button := arrows[d]
			var limit := Volume.Ring.HALF-Volume.HALF
			var dz := clampi(site.z+d.y*Volume.SPAN,-limit,limit)-site.z
			button.disabled = d.y!=0 and dz==0
			button.mouse_default_cursor_shape = CURSOR_ARROW if button.disabled else CURSOR_POINTING_HAND
			var distance := absi(dz) if d.y else Volume.SPAN
			button.tooltip_text = "已到環帶邊界" if button.disabled else "往 %s 移動 %.3f km"%[button.label,distance*.001]
	_layout()


func align_atlas(cam: Camera3D, offset: Vector3, radius: float, region: Rect2) -> void:
	camera = cam
	pan = offset
	edge_distance = radius
	area = region
	_layout()


func _layout() -> void:
	if not camera or size.x<160. or size.y<160.: return
	var radius := RADIUS
	var inset := Vector2.ONE*(radius+5.)
	var used: Array[Vector2] = []
	for d: Vector2i in arrows:
		var button := arrows[d]
		var pos: Vector2
		if section_axis!=-1:
			# The horizontal pair follows the section. The other pair changes depth.
			button.heading = Vector2(d) if section_axis==2 else Vector2(d.y,d.x)
			pos = area.get_center()+button.heading*(area.size*.5-inset)
		else:
			var axis := Vector3(d.x,0,d.y)
			var local := camera.basis.transposed()*axis
			button.heading = Vector2(local.x,-local.y).normalized()
			var edge := camera.basis.transposed()*(axis*edge_distance-pan)
			# The screen normal clears the edge even with a very oblique camera.
			var tangent := camera.basis.transposed()*axis.cross(Vector3.UP)
			var normal := Vector2(tangent.y,tangent.x).normalized()
			if normal.dot(button.heading)<0: normal = -normal
			pos = size*.5+Vector2(edge.x,-edge.y)*(size.y/camera.size)+normal*(radius+24.)
			pos = pos.clamp(area.position+inset,area.end-inset)
		for other in used:
			if pos.distance_to(other)<radius*2.:
				_dock()
				return
		used.append(pos)
		button.position = (pos-button.size*.5).round()
		button.queue_redraw()


# At extreme zoom or pan several projected midpoints can leave the same
# corner. Keep four distinct destinations reachable in camera-relative order.
func _dock() -> void:
	for d: Vector2i in arrows:
		var button := arrows[d]
		var local := camera.basis.transposed()*Vector3(d.x,0,d.y)
		button.heading = Vector2(local.x,-local.y).normalized()
		var bearing := Vector2(d).rotated(atan2(-camera.basis.x.z,camera.basis.x.x))
		var pos := area.get_center()+bearing*(area.size*.5-Vector2.ONE*(RADIUS+6.))
		button.position = (pos-button.size*.5).round()
		button.queue_redraw()

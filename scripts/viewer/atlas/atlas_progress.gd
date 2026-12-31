extends Control
## Project unfinished terrain tiles or megastructure sites into the active map.
const Grid := preload("res://scripts/viewer/atlas/ring_grid.gd")
const Edges := preload("res://scripts/viewer/atlas/atlas_edges.gd")
const Hud := preload("res://scripts/viewer/preview_hud.gd")
const CARD := Vector2(112,35)
const COMPACT := Vector2(53,28)
var obstacles: Array[Control] = []
var _panel := Hud.style(Color("#102937db"),0,7)
var _band: Edges.Band
var _heights: Dictionary[Vector2i,float] = {}
var drawn_cards := 0
var caption := ""
var completion := 0.
var _marks := PackedVector3Array() # screen x, screen y, completed fraction


func _ready() -> void:
	mouse_filter = MOUSE_FILTER_IGNORE
	set_anchors_and_offsets_preset(PRESET_FULL_RECT)
	_panel.set_border_width_all(1)
	_panel.border_color = Color("#badeee48")
	hide()


func update_tiles(camera: Camera3D, reference: Grid, target: Edges.Band, relief: float, action := "") -> void:
	caption = ""
	completion = 0.
	if target!=_band:
		_band = target
		_heights.clear()
	_marks.clear()
	if not target:
		hide()
		return
	if not reference: reference = target.center
	var screen_scale := size/camera.get_viewport().get_visible_rect().size
	# Zoom waits for the target tile only. Other work uses a whole-band count.
	var focus_only := action!="" and not target.meshes.has(Vector2i.ZERO)
	var amount := float(target.meshes.size())
	for d in target.maps:
		if target.meshes.has(d): continue
		var tile := target.maps[d]
		# Evaluate just the centre from the immutable seed. The worker owns
		# the growing vertex buffers, even while the centre row is ready.
		if not _heights.has(d):
			_heights[d] = tile.data.height_at(tile.x,tile.z)*Grid.VERTICAL
		var p := reference.local_xz(tile.x,tile.z)
		var fraction := tile.progress()
		amount += fraction*.99
		_project(camera,screen_scale,Vector3(p.x,_heights[d]*relief,p.y),fraction)
	if focus_only:
		caption = action
		completion = target.center.progress()*.99
	elif target.meshes.size()<target.maps.size():
		caption = "地形取樣" if target.radius==1 else "預載周圍地形"
		caption += "   %d / %d"%[target.meshes.size(),target.maps.size()]
		completion = amount/target.maps.size()
	_refresh()


func update_sites(camera: Camera3D, centers: Dictionary, fractions: Dictionary) -> void:
	caption = ""
	_band = null
	_heights.clear()
	_marks.clear()
	var screen_scale := size/camera.get_viewport().get_visible_rect().size
	for d in centers:
		if fractions.has(d): _project(camera,screen_scale,centers[d],fractions[d])
	_refresh()


func _project(camera: Camera3D, screen_scale: Vector2, at: Vector3, fraction: float) -> void:
	if camera.is_position_behind(at): return
	var pixel := camera.unproject_position(at)*screen_scale
	if Rect2(Vector2.ZERO,size).has_point(pixel):
		_marks.append(Vector3(pixel.x,pixel.y,clampf(fraction,0.,1.)))


func _refresh() -> void:
	drawn_cards = 0
	visible = not _marks.is_empty() or caption!=""
	if visible: queue_redraw()


func _draw() -> void:
	drawn_cards = 0
	var bounds := Rect2(Vector2.ZERO,size).grow(-4.)
	var occupied: Array[Rect2] = []
	for control in obstacles:
		if control.is_visible_in_tree():
			occupied.append(Rect2(control.global_position-global_position,control.size))
	if caption!="":
		# The projected tile centre may be outside the window at high zoom.
		var box := Rect2(roundf((size.x-222.)*.5),minf(76.,size.y*.15),222.,36.)
		for obstacle in occupied:
			if box.intersects(obstacle) and obstacle.end.y+box.size.y+6.<size.y:
				box.position.y = obstacle.end.y+6.
		draw_style_box(_panel,box)
		var font := get_theme_default_font()
		draw_string(font,box.position+Vector2(12,20),caption,HORIZONTAL_ALIGNMENT_LEFT,152.,14,Color("#d3e4ed"))
		draw_string(font,box.position+Vector2(12,20),"%d%%"%floori(completion*100.),HORIZONTAL_ALIGNMENT_RIGHT,198.,14,Color("#74f4dc"))
		draw_rect(Rect2(box.position+Vector2(12,26),Vector2(198,3)),Color("#456472"))
		draw_rect(Rect2(box.position+Vector2(12,26),Vector2(198*completion,3)),Color("#74f4dc"))
		occupied.append(box.grow(4.))
	# A navigation arrow often sits exactly over the next tile's centre.
	# Nudge only covered labels, by the shortest distance to clear the UI.
	for queued in [false,true]:
		for mark in _marks:
			if queued!=(mark.z==0.): continue
			for extent: Vector2 in [CARD,COMPACT]:
				var box := _place(Vector2(mark.x,mark.y),extent,bounds,occupied)
				if not box.has_area(): continue
				drawn_cards += 1
				occupied.append(box.grow(4.))
				_draw_card(box,mark.z)
				break


func _place(at: Vector2,extent: Vector2,bounds: Rect2,occupied: Array[Rect2]) -> Rect2:
	var origin := (at-extent*.5).round().clamp(bounds.position,bounds.end-extent)
	var positions := PackedVector2Array([origin])
	var box := Rect2(origin,extent)
	for obstacle in occupied:
		if not obstacle.intersects(box): continue
		positions.append(Vector2(obstacle.position.x-extent.x-6.,origin.y))
		positions.append(Vector2(obstacle.end.x+6.,origin.y))
		positions.append(Vector2(origin.x,obstacle.position.y-extent.y-6.))
		positions.append(Vector2(origin.x,obstacle.end.y+6.))
	var best := Rect2()
	var nearest := 108.*108.
	for pos in positions:
		var distance := pos.distance_squared_to(origin)
		if distance>=nearest: continue
		box = Rect2(pos,extent)
		if not bounds.encloses(box): continue
		if occupied.any(func(other: Rect2): return other.intersects(box)): continue
		best = box
		nearest = distance
	return best


func _draw_card(box: Rect2, fraction: float) -> void:
	var font := get_theme_default_font()
	var ink := Color("#ffc875") if fraction>=1. else Color("#74f4dc")
	var state := "取樣中" if _band else "生成中"
	if fraction>=1.: state = "上傳中"
	if fraction==0.:
		ink = Color("#9cb6c0")
		state = "等候中"
	var percent := "%d%%"%roundi(fraction*100.)
	draw_style_box(_panel,box)
	if box.size==CARD:
		draw_string(font,box.position+Vector2(10,19),state,HORIZONTAL_ALIGNMENT_LEFT,-1,13,Color("#d3e4ed"))
		draw_string(font,box.position+Vector2(10,19),percent,HORIZONTAL_ALIGNMENT_RIGHT,box.size.x-20.,13,ink)
	else:
		draw_string(font,box.position+Vector2(0,17),state if fraction>=1. else percent,HORIZONTAL_ALIGNMENT_CENTER,box.size.x,12,ink)
	var bar := Rect2(box.position+Vector2(9,box.size.y-8.),Vector2(box.size.x-18.,3.))
	draw_rect(bar,Color("#456472"))
	if fraction>0.:
		bar.size.x *= fraction
		draw_rect(bar,ink)

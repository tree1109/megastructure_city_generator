extends Control
## A plan view of this 4,096 m window. Rotate with the camera's heading
## but keep the 256 m grid readable even at a grazing viewing angle.
const Hud := preload("res://scripts/viewer/preview_hud.gd")
const Overlay := preload("res://scripts/viewer/structure/district_overlay.gd")
const City := preload("res://scripts/world/ring/city_blocks.gd")
const History := preload("res://scripts/world/ring/site_history.gd")
const Volume := City.Volume
const MINT := Color("#73f4da")
const GOLD := Color("#ffd295")
const NONE := Vector3i(-1,-1,-1)
var background := Hud.style(Color("#0e222ed9"),0,9)
var city: City
var level := -1
var cells: Dictionary[Vector2i,Color] = {}
var dots := PackedVector2Array()
var selected := NONE
var marker := Vector2.INF
var window := PackedVector2Array()
var cut := PackedVector2Array()
var heading := 0.
var spatial := false
var region := Rect2()
var projection := Basis.IDENTITY
var depth_scale := 1.
var elevations := PackedInt32Array()


func _ready() -> void:
	custom_minimum_size = Vector2(260,278)
	mouse_filter = MOUSE_FILTER_IGNORE


func populate(data: City, y: int, history: History = null, filter: Array = []) -> void:
	city = data
	level = y
	cells.clear()
	dots.clear()
	selected = NONE
	marker = Vector2.INF
	if not city: return
	var heights := {}
	for p in city.plan.parcels:
		if level!=-1 and p.y!=level: continue
		var cell := Vector2i(p.x,p.z)
		if heights.has(cell) and heights[cell]>p.y: continue
		heights[cell] = p.y
		var tint: Color = Overlay.COLORS[city.plan.parcels[p].primary]
		cells[cell] = Color("#7f423d") if history and history.fallen.has(p) else tint.darkened(.54)
	for site in city.sites:
		if level!=-1 and site.key.y!=level: continue
		if history and history.fallen.has(site.key): continue
		if not filter.is_empty() and not filter[site.kind]: continue
		if level==-1 and heights[Vector2i(site.key.x,site.key.z)]!=site.key.y: continue
		dots.append(_xz(site.bounds.get_center()))
	queue_redraw()


func _xz(point: Vector3) -> Vector2:
	return Vector2(point.x,point.z)


func mark(p: Vector3i, site: City.Site) -> void:
	selected = p
	marker = _xz(site.bounds.get_center()) if site else Vector2.INF
	queue_redraw()


func sync(view: Camera3D, area := PackedVector2Array(), line := PackedVector2Array()) -> void:
	projection = view.basis.transposed()
	heading = atan2(-view.basis.x.z,view.basis.x.x)
	window = area
	cut = line
	queue_redraw()


func _draw() -> void:
	if not city: return
	var font := get_theme_default_font()
	draw_style_box(background,Rect2(Vector2.ZERO,size))
	draw_string(font,Vector2(12,23),"巨構   4.096 km",HORIZONTAL_ALIGNMENT_LEFT,-1,15,GOLD)
	var name_y := "全高程" if level==-1 else "Y %d m"%level
	draw_string(font,Vector2(0,23),name_y,HORIZONTAL_ALIGNMENT_RIGHT,size.x-12,14,Color("#d3e1e8"))
	if spatial and selected!=NONE:
		_depth_map(font)
		return
	var midpoint := Vector2(size.x*.5,139)
	var scale_px := 202./(absf(cos(heading))+absf(sin(heading)))
	var ratio := scale_px/Volume.SPAN
	var origin := midpoint-(Vector2.ONE*scale_px*.5).rotated(heading)
	draw_set_transform(origin,heading)
	var step := scale_px/Volume.SIDE
	for k in Volume.SIDE:
		for i in Volume.SIDE:
			var cell := Vector2i(i,k)
			draw_rect(Rect2(Vector2(cell)*step,Vector2.ONE*(step-.75)),cells.get(cell,Color("#1c3341")))
	for dot in dots: draw_circle(dot*ratio,1.25,Color("#cde3e7"))
	if window.size()>=3:
		var frame := PackedVector2Array()
		for point in window: frame.append(point*ratio)
		frame.append(frame[0])
		draw_polyline(frame,Color("#091a26"),3.,true)
		draw_polyline(frame,GOLD,1.5,true)
	if cut.size()==2: draw_line(cut[0]*ratio,cut[1]*ratio,Color("#ff9984"),2.,true)
	if selected!=NONE:
		var corner := Vector2(selected.x,selected.z)*step
		draw_rect(Rect2(corner,Vector2.ONE*step),MINT,false,2.)
	if marker.is_finite():
		draw_circle(marker*ratio,4.,Color("#0d232f"))
		draw_circle(marker*ratio,2.6,MINT)
	draw_set_transform(Vector2.ZERO)
	var info := "每格 256 m    ·    白點為建築"
	if selected!=NONE: info = "%s%02d    ·    每格 256 m"%[String.chr(65+selected.x),selected.z+1]
	draw_string(font,Vector2(0,262),info,HORIZONTAL_ALIGNMENT_CENTER,size.x,14,MINT if selected!=NONE else Color("#c1d5df"))


# Orthographic projection of world-space vertices, sharing the main camera's
# basis. The map still fits the complete 4096 m area when the user zooms in.
func _project(p: Vector2, y: int) -> Vector2:
	var v := projection*Vector3(p.x-Volume.HALF,y-level,p.y-Volume.HALF)
	return Vector2(size.x*.5,139)+Vector2(v.x,-v.y)*depth_scale


func _quad(r: Rect2, y: int) -> PackedVector2Array:
	return PackedVector2Array([_project(r.position,y),_project(Vector2(r.end.x,r.position.y),y),
		_project(r.end,y),_project(Vector2(r.position.x,r.end.y),y),_project(r.position,y)])


func _depth_map(font: Font) -> void:
	var span := Volume.SPAN*(absf(cos(heading))+absf(sin(heading)))
	depth_scale = 202./span
	var cell := Vector2.ONE*Volume.BAY
	var tile := Rect2(Vector2(selected.x,selected.z)*cell,cell)
	var patch := region if region.has_area() else tile
	var area := Rect2(Vector2.ZERO,Vector2.ONE*Volume.SPAN)
	var center := tile.get_center()
	# Stacked outlines show actual datums. Skip coincident lines in plan view.
	var tilted := absf(projection.y.y)>.12
	if tilted:
		for y in elevations:
			if y==level: continue
			var c := Color("#78abe0") if y>level else Color("#56ac9b")
			draw_polyline(_quad(area,y),Color(c,.32),1.,true)
			draw_polyline(_quad(patch,y),Color(c,.8),1.,true)
			for corner in [patch.position,patch.end]:
				draw_line(_project(corner,level),_project(corner,y),Color(c,.42),1.,true)
			draw_line(_project(center,level),_project(center,y),Color(c,.55),1.,true)
	var base := _quad(area,level)
	for i in 4:
		var edge := PackedVector2Array([base[i],base[i+1],base[i+1]+Vector2.DOWN*3.,base[i]+Vector2.DOWN*3.])
		if absf(base[i+1].x-base[i].x)>.1: draw_colored_polygon(edge,Color("#38596b"))
	draw_polyline(base,Color("#7295a7"),1.,true)
	if absf(projection.z.y)+absf(projection.x.y)>.01:
		for key in cells:
			var r := Rect2(Vector2(key)*cell,cell).grow(-8.)
			var face := _quad(r,level)
			face.resize(4)
			draw_colored_polygon(face,cells[key])
		if absf(projection.y.y)<.92:
			for dot in dots: draw_circle(_project(dot,level),.86,Color("#d4e3ec"))
	if region.has_area(): draw_polyline(_quad(region,level),GOLD,1.6,true)
	if window.size()>=3:
		var trace := PackedVector2Array()
		for point in window: trace.append(_project(point,level))
		trace.append(trace[0])
		draw_polyline(trace,Color("#fff5cf"),1.,true)
	draw_polyline(_quad(tile,level),MINT,1.7,true)
	var selected_at := _project(marker if marker.is_finite() else center,level)
	draw_circle(selected_at,3.8,Color("#0e2638"))
	draw_circle(selected_at,2.4,MINT)
	var scope := "目前高程" if elevations.is_empty() else "區內 %d 層"%elevations.size()
	var info := "%s%02d    ·    %s    ·    3D"%[String.chr(65+selected.x),selected.z+1,scope]
	draw_string(font,Vector2(0,262),info,HORIZONTAL_ALIGNMENT_CENTER,size.x,14,MINT)

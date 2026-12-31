extends Control
## Project the actual perimeter vertices, including the exaggerated terrain.
const Grid := preload("res://scripts/viewer/atlas/ring_grid.gd")
const Volume := preload("res://scripts/world/ring/structure_volume.gd")
const Compass := preload("res://scripts/viewer/ring_compass.gd")
const INK := [Compass.INK[Vector3.AXIS_X],Compass.INK[Vector3.AXIS_Z]]
const SHADOW := Color("#091720ed")
var camera: Camera3D
var atlas: Grid
var site: Volume
var relief := 1.
var level := -1
var grid_m := 0.
var cells := 0
var labels: Array[Rect2] = []
var obstacles: Array[Control] = []
var deck_origin := Vector2i.ZERO
var deck_view := false
var markings: Array[Rect2] = []
var lengths := Vector2i.ZERO


func _ready() -> void:
	mouse_filter = MOUSE_FILTER_IGNORE
	clip_contents = true
	set_anchors_and_offsets_preset(PRESET_FULL_RECT)


func terrain(cam: Camera3D, map: Grid, exaggeration: float) -> void:
	camera = cam
	atlas = map
	relief = exaggeration
	cells = 8
	while cells<64 and cam.size*cells<64.: cells *= 2
	grid_m = float(map.span)/cells
	queue_redraw()


func structure(cam: Camera3D, volume: Volume, floor_y: int) -> void:
	camera = cam
	site = volume
	level = floor_y
	cells = Volume.SIDE
	grid_m = Volume.BAY
	queue_redraw()


func deck(cam: Camera3D, volume: Volume, y: int, corner: Vector2i, count: int) -> void:
	deck_view = true
	camera = cam
	site = volume
	level = y
	deck_origin = corner*Volume.BAY
	cells = count
	grid_m = Volume.BAY
	queue_redraw()


func anchor(axis: int, line: int, index: int) -> Vector2:
	var i := index if axis==0 else line
	var k := line if axis==0 else index
	if atlas:
		var p := atlas.points[(k*Grid.SIDE+i)*(Grid.N/cells)]
		p.y *= relief
		return camera.unproject_position(p)
	var y := float(level) if level!=-1 else site.height_at(i,k)
	return camera.unproject_position(Vector3(deck_origin.x+i*grid_m,y,deck_origin.y+k*grid_m))


func _unit(m: float) -> String:
	return "%d km"%roundi(m*.001) if m>=1000. and fmod(m,1000.)==0. else "%d m"%roundi(m)


func world_tick(axis: int, index: int) -> int:
	var x := atlas.x if atlas else site.x
	var z := atlas.z if atlas else site.z
	var half := (atlas.span>>1) if atlas else Volume.HALF
	var delta := deck_origin[axis]+index*roundi(grid_m)-half
	return Volume.Ring.along(x+delta) if axis==0 else z+delta


func _line(a: Vector2, b: Vector2, color: Color) -> void:
	draw_line(a,b,SHADOW,3.,true)
	draw_line(a,b,color,1.35,true)


func _label(p: Vector2, value: String, color: Color, tag := false) -> bool:
	var font := get_theme_default_font()
	var w := font.get_string_size(value,HORIZONTAL_ALIGNMENT_LEFT,-1,13).x
	var rect := Rect2(p-Vector2(w*.5+5,10),Vector2(w+10,20))
	if not Rect2(Vector2.ZERO,size).encloses(rect): return false
	for used in labels:
		if used.intersects(rect): return false
	labels.append(rect)
	if tag: draw_rect(rect,SHADOW)
	draw_string_outline(font,p+Vector2(-w*.5,5),value,HORIZONTAL_ALIGNMENT_LEFT,-1,13,4,SHADOW)
	draw_string(font,p+Vector2(-w*.5,5),value,HORIZONTAL_ALIGNMENT_LEFT,-1,13,color)
	return true


# Tick labels stay on the current chunk, even with equal-brightness neighbours.
func visible_line(axis: int) -> int:
	var toward := camera.basis.z.z if axis==0 else camera.basis.z.x
	var area := Rect2(Vector2(42,40),size-Vector2(84,80))
	for j in [0,cells]:
		var line: int = cells-j if toward>0 else j
		var seen := 0
		for i in cells+1:
			if area.has_point(anchor(axis,line,i)): seen += 1
			if seen>=2: return line
	return -1


func _perimeter(axis: int, line: int) -> void:
	var outline := PackedVector2Array()
	if atlas:
		var k := line*(Grid.N/cells)
		for j in Grid.SIDE:
			var p := atlas.points[k*Grid.SIDE+j if axis==0 else j*Grid.SIDE+k]
			p.y *= relief
			outline.append(camera.unproject_position(p))
	else:
		for i in cells+1: outline.append(anchor(axis,line,i))
	draw_polyline(outline,SHADOW,3.,true)
	draw_polyline(outline,INK[axis],1.35,true)


func _draw() -> void:
	if not camera or size.y<64: return
	labels.clear()
	for control in obstacles:
		if control.is_visible_in_tree():
			var rect := control.get_global_rect()
			labels.append(Rect2(rect.position-global_position,rect.size))
	if deck_view:
		labels.append_array(markings)
		lengths = Vector2i.ZERO
		for axis in 2:
			for line in [0,cells]:
				_line(anchor(axis,line,0),anchor(axis,line,cells),INK[axis])
		for axis in 2: _deck_edge(axis)
		return
	var tagged := false
	for axis in 2:
		_perimeter(axis,0)
		_perimeter(axis,cells)
		var line := visible_line(axis)
		if line<0: continue
		var a := anchor(axis,line,0)
		var b := anchor(axis,line,cells)
		if a.distance_to(b)<65.: continue
		var normal := a.direction_to(b).orthogonal()
		var inner := anchor(axis,cells>>1,cells if line==0 else 0)
		if normal.dot(inner-a)>0.: normal = -normal
		var color: Color = INK[axis]
		var pitch := a.distance_to(b)/cells
		var step := 1
		while pitch*step<80.: step *= 2
		for i in cells+1:
			var p := anchor(axis,line,i)
			_line(p,p+normal*(9. if i%step==0 else 5.),color)
		if not tagged:
			for i in cells:
				var mid := (anchor(axis,line,i)+anchor(axis,line,i+1))*.5
				if not Rect2(Vector2.ZERO,size).has_point(mid): continue
				var label := "一格  "+_unit(grid_m)+" × "+_unit(grid_m)
				var pos := mid+normal*48.
				if _label(pos,label,color,true):
					_line(mid,mid+normal*8.,color)
					tagged = true
					break
		for i in range(0,cells+1,step):
			var p := anchor(axis,line,i)
			var m := world_tick(axis,i)
			var value := "%d km"%roundi(m*.001) if m%1000==0 else "%.3f km"%(m*.001)
			if i==0 or i==cells: value = ("X " if axis==0 else "Z ")+value
			var pos := p+normal*21.
			if absf(normal.x)>.6: pos.x += signf(normal.x)*16.
			_label(pos,value,color)
	if site and level==-1: _elevation()


func _elevation() -> void:
	var corner := Vector2i.ZERO
	for c in [Vector2i.RIGHT,Vector2i.DOWN,Vector2i.ONE]:
		if anchor(0,c.y*cells,c.x*cells).x<anchor(0,corner.y,corner.x).x:
			corner = c*cells
	var p := Vector3(corner.x*grid_m,site.height_at(corner.x,corner.y),corner.y*grid_m)
	var bottom := camera.unproject_position(p)
	var side := Vector2.LEFT
	# Use the opposite corner when the left y-axis would sit under the HUD.
	for rect in labels:
		if not rect.has_point(bottom+Vector2.LEFT*43.): continue
		corner = Vector2i.ONE*cells-corner
		p = Vector3(corner.x*grid_m,site.height_at(corner.x,corner.y),corner.y*grid_m)
		bottom = camera.unproject_position(p)
		side = Vector2.RIGHT
		break
	var top := camera.unproject_position(Vector3(p.x,site.top,p.z))
	if bottom.y-top.y<85. or bottom.x<70. or bottom.x>size.x: return
	var color: Color = Compass.INK[Vector3.AXIS_Y]
	_line(bottom,top,color)
	var pitch := 100
	while pitch*(bottom.y-top.y)/(site.top-p.y)<39.: pitch *= 2
	for y in range(ceili(p.y/pitch)*pitch,ceili(site.top),pitch):
		var at := camera.unproject_position(Vector3(p.x,y,p.z))
		_line(at,at+side*8,color)
		if not _label(at+side*43,"Y %d m"%y,color):
			_label(at-side*43,"Y %d m"%y,color,true)


# Prefer the near outer edge. If it is out of frame, measure the longest
# visible run of complete bays, then fall back to binary subdivisions.
func _deck_edge(axis: int) -> void:
	var near := camera.basis.z.z if axis==0 else camera.basis.z.x
	var bounds := Rect2(Vector2(32,32),size-Vector2(64,64))
	var color: Color = INK[axis]
	for divisions in [1,2,4,8,16]:
		var n: int = cells*divisions
		for j in n+1:
			var line := float(n-j if near>0 else j)/n
			var a := anchor(axis,0,0).lerp(anchor(axis,cells,0),line)
			var b := anchor(axis,0,cells).lerp(anchor(axis,cells,cells),line)
			if a.distance_to(b)<70.: return
			var first := -1
			var last := -1
			for i in n+1:
				var p := a.lerp(b,float(i)/n)
				if not bounds.has_point(p): continue
				if first<0: first = i
				last = i
			if last<=first: continue
			var start := a.lerp(b,float(first)/n)
			var end := a.lerp(b,float(last)/n)
			if start.distance_to(end)<65.: continue
			var normal := start.direction_to(end).orthogonal()
			if normal.dot(start-size*.5)<0.: normal = -normal
			var length := roundi((last-first)*grid_m/divisions)
			var text := ("X" if axis==0 else "Z")+"  "+("1,024 m" if length==1024 else _unit(length))
			if last-first>1 and divisions>1: text += "  ·  "+_unit(grid_m/divisions)+" / 刻度"
			var half_width := get_theme_default_font().get_string_size(text,HORIZONTAL_ALIGNMENT_LEFT,-1,13).x*.5+5.
			var offset := normal*(normal.abs().dot(Vector2(half_width,10.))+13.)
			var placed := false
			for t: float in [.5,.33,.67,.2,.8]:
				var mid := start.lerp(end,t)
				if _label(mid+offset,text,color,true):
					placed = true
					break
			if not placed: continue
			lengths[axis] = length
			if j>0: _line(start,end,color)
			for i in range(first,last+1):
				var tick := a.lerp(b,float(i)/n)
				_line(tick,tick+normal*(10. if i in [first,last] else 6.),color)
			return

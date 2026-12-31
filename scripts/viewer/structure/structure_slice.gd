extends Control
## True-scale vertical section. The horizontal axis is the one not being cut.
const Volume := preload("res://scripts/world/ring/structure_volume.gd")
const Overlay := preload("res://scripts/viewer/structure/district_overlay.gd")
var overlay: Overlay
const HistoryView := preload("res://scripts/viewer/structure/history_view.gd")
var history: HistoryView
const Routes := preload("res://scripts/viewer/structure/network_view.gd")
var routes: Routes
const Blocks := preload("res://scripts/viewer/structure/building_view.gd")
var blocks: Blocks
const Facilities := preload("res://scripts/viewer/structure/facility_view.gd")
var facilities: Facilities
const Trunks := preload("res://scripts/viewer/structure/trunk_layer.gd")
var trunks: Trunks
const Supports := preload("res://scripts/world/ring/support_frame.gd")
const CORE := Volume.CORE
const TINT := [Color("#c6e3de"),Color("#49b4bb"),Color("#ffbb70"),Color("#ef7557"),Color("#be7952")]
const RAMP := Color("#e5bd6e")
const KINDS := ["樓板","主梁","次承重柱","主承重柱","圓柱核心"]
var cores: Array[Volume.Core] = []
var crowns: Array[Transform3D] = []
var crown_cut := PackedVector2Array()
var ramps: Array[Transform3D] = []
var ramp_cut := PackedVector2Array()
var volume: Volume
var axis := Vector3.AXIS_Z
var offset := 2048.
var density := false
var show_ground := true
var show_frame := true
var ghost := false
var highlight := false
var area := Rect2()
var base := Vector2.ZERO
var ratio := 1.
var hover := Vector2(-1,-1)
var hit_parts: Array[Volume.Member] = []
signal readout(text: String)


func update_cut(data: Volume, cut_axis: int, distance: float, show_density: bool) -> void:
	volume = data
	axis = cut_axis
	offset = distance
	density = show_density
	if history.visible: hit_parts.clear()
	else: hit_parts = volume.intersect_slice(axis,offset)
	_cut_ramps()
	_cut_crowns()
	if facilities: facilities.section(axis,offset)
	if trunks: trunks.section(axis,offset)
	hover = Vector2(-1,-1)
	queue_redraw()


# Intersect the twelve edges of each roof fitting with the section plane.
# Using the actual beams leaves the gaps in the unfinished frame open.
func _cut_crowns() -> void:
	crown_cut.clear()
	for t in crowns:
		var b := t.basis
		if absf(t.origin[axis]-offset)>.5*(absf(b.x[axis])+absf(b.y[axis])+absf(b.z[axis])): continue
		var hits := PackedVector2Array()
		for i in 3:
			var edge := b[i]
			if absf(edge[axis])<.0001: continue
			for j in 4:
				var mid := t.origin+b[(i+1)%3]*((j&1)-.5)+b[(i+2)%3]*((j>>1)-.5)
				var s := (offset-mid[axis])/edge[axis]
				if absf(s)>.5: continue
				var p := mid+edge*s
				hits.append(Vector2(p[2-axis],-p.y))
		if hits.size()<3: continue
		var hull := Geometry2D.convex_hull(hits)
		for i in range(1,hull.size()):
			crown_cut.append(hull[i-1])
			crown_cut.append(hull[i])


# Slice the four edges of each road surface at the real section plane.
# Cache in local metres so hover and resize only redraw the visible strokes.
func _cut_ramps() -> void:
	ramp_cut.clear()
	var along := 2-axis
	for t in ramps:
		var p := t.origin+t.basis.y*.5
		var x := t.basis.x*.5
		var z := t.basis.z*.5
		if absf(p[axis]-offset)>absf(x[axis])+absf(z[axis]): continue
		var a := p+x-z
		for b: Vector3 in [p+x+z,p-x+z,p-x-z,p+x-z]:
			if (a[axis]<offset)!=(b[axis]<offset):
				var hit := a.lerp(b,(offset-a[axis])/(b[axis]-a[axis]))
				ramp_cut.append(Vector2(hit[along],-hit.y))
			a = b


func _gui_input(event: InputEvent) -> void:
	if routes.visible and event is InputEventMouseButton and event.button_index==MOUSE_BUTTON_LEFT and event.pressed:
		routes.pick_slice(event.position)
	if event is InputEventMouseMotion:
		hover = event.position
		queue_redraw()


func _ready() -> void:
	mouse_default_cursor_shape = CURSOR_CROSS
	mouse_exited.connect(func(): hover = Vector2(-1,-1); readout.emit(""); queue_redraw())


func _point(u: float, h: float) -> Vector2:
	return base+Vector2(u,-h)*ratio


func _ground(u: float) -> float:
	if axis==Vector3.AXIS_Z: return overlay.landform.height(u,offset)
	return overlay.landform.height(offset,u)


func _profile(x: int) -> PackedVector2Array:
	var line := PackedVector2Array()
	# A section may cross both triangles within one sample interval.
	var split := Overlay.Terrain.STEP-fmod(offset,Overlay.Terrain.STEP)
	for u in range(x,x+Volume.BAY,Overlay.Terrain.STEP):
		line.append(_point(u,_ground(u)))
		if split<Overlay.Terrain.STEP: line.append(_point(u+split,_ground(u+split)))
	line.append(_point(x+Volume.BAY,_ground(x+Volume.BAY)))
	return line


func _draw() -> void:
	if not volume: return
	draw_rect(Rect2(Vector2.ZERO,size),Color("#0d1e2a"))
	var font := get_theme_default_font()
	var along := Vector3.AXIS_X if axis==Vector3.AXIS_Z else Vector3.AXIS_Z
	var row := floori(offset/Volume.BAY)
	var span := float(Volume.SPAN)
	var high := blocks.data.top if blocks.visible or history.visible else volume.top
	if show_frame and facilities: high = maxf(high,facilities.highest+16.)
	var low := volume.bottom
	if high-low<1400.: high = low+1400.
	# Keep both scales and the graph clear of the four navigation arrows.
	ratio = maxf(.001,minf((area.size.x-204.)/span,(area.size.y-172.)/(high-low)))
	base = area.position+Vector2((area.size.x-span*ratio)*.5+28.,(area.size.y+(high+low)*ratio)*.5-12.)
	var dim := Color("#8faebc")
	draw_string(font,area.position+Vector2(0,20),"樓板格 %d m × %d m    ·    水平每刻度一格   "%[Volume.BAY,Volume.BAY],HORIZONTAL_ALIGNMENT_RIGHT,area.size.x,14,dim)
	var cursor := (hover-base)/ratio
	var reading := ""
	var inspecting_lot := false
	var show_zones := not history.visible and overlay.enabled and not routes.visible and not blocks.visible
	for i in Volume.SIDE:
		var cell := volume.cell_at(i,row) if along==0 else volume.cell_at(row,i)
		var x := i*Volume.BAY
		var ceiling := float(cell.floors[-1]) if not cell.floors.is_empty() else low
		if show_frame and cell.shaft:
			draw_rect(Rect2(_point(x,high),Vector2(Volume.BAY,high-low)*ratio),Color("#325370"))
		elif show_frame and ceiling>low and not history.visible:
			draw_rect(Rect2(_point(x,ceiling),Vector2(Volume.BAY,ceiling-low)*ratio),Color("#1a414d"))
		if density:
			for j in cell.levels.size():
				var y := cell.levels[j]
				var above := (cell.levels[j+1]+y)*.5 if j+1<cell.levels.size() else y+96.
				var below := (cell.levels[j-1]+y)*.5 if j>0 else y-96.
				if below>high: continue
				var strength := cell.density[j]
				var color := Color("#183446").lerp(Color("#36b6b5"),strength*2.) if strength<.5 else Color("#36b6b5").lerp(Color("#ffc26b"),strength*2.-1.)
				draw_rect(Rect2(_point(x,minf(high,above)),Vector2(Volume.BAY,minf(high,above)-below)*ratio),color)
		if show_ground:
			var profile := _profile(x)
			var fill := profile.duplicate()
			fill.append(_point(x+Volume.BAY,low))
			fill.append(_point(x,low))
			draw_colored_polygon(fill,Color("#354952"))
			draw_polyline(profile,Color("#8eab91"),2.,true)
		if cursor.x>=x and cursor.x<x+Volume.BAY and -cursor.y>=low and -cursor.y<=high:
			var level := -cursor.y
			var label := "露天"
			if cell.shaft: label = "預留井道"
			elif level<ceiling: label = "空腔"
			var height := _ground(cursor.x)
			if level<height: label = "地層"
			reading = label
			if density and level>height:
				for j in cell.levels.size():
					var y := cell.levels[j]
					var above := (cell.levels[j+1]+y)*.5 if j+1<cell.levels.size() else y+96.
					var below := (cell.levels[j-1]+y)*.5 if j>0 else y-96.
					if level>=below and level<above:
						reading += "    樓板覆蓋率 %.2f"%cell.density[j]
	for y in range(ceili(low/400.)*400,ceili(high),400):
		var p := _point(0,y)
		draw_line(p,_point(span,y),Color("#799bae45"))
		draw_string(font,p+Vector2(-59,5),str(y)+" m",HORIZONTAL_ALIGNMENT_RIGHT,50,12,dim)
	for x in range(0,Volume.SPAN+1,Volume.BAY):
		var p := _point(x,low)
		draw_line(p,p+Vector2(0,5),dim)
		if x%(2*Volume.BAY)!=0: continue
		draw_line(p,_point(x,high),Color("#799bae38"))
		draw_string(font,p+Vector2(-32,21),str(x)+" m",HORIZONTAL_ALIGNMENT_CENTER,64,12,dim)
	if highlight:
		for part in volume.voids:
			var box := part.box
			if offset<box.position[axis] or offset>=box.end[axis]: continue
			var rect := Rect2(_point(box.position[along],box.end.y),Vector2(box.size[along],box.size.y)*ratio)
			var tint := Color("#76dcfb") if part.kind==Volume.SHAFT else Color("#94f9ba")
			draw_rect(rect,Color(tint,.18))
			draw_rect(rect,tint,false,1.)
			if rect.has_point(hover): reading = "井道" if part.kind==Volume.SHAFT else "大空腔  淨高 %.0f m"%box.size.y
	if show_ground and show_zones and overlay.shown[Overlay.Plan.NATURE]:
		for i in Volume.SIDE:
			var key := Vector2i(i,row) if along==0 else Vector2i(row,i)
			if not overlay.plan.land.has(key): continue
			draw_polyline(_profile(i*Volume.BAY),Overlay.tint(overlay.plan.land[key],overlay.mode),8.)
			if floori(cursor.x/Volume.BAY)==i and absf(cursor.y+_ground(cursor.x))*ratio<6.:
				reading = overlay.describe(overlay.plan.land[key])
				inspecting_lot = true
	for part in hit_parts:
		if not show_frame: break
		var box := part.box
		var tint: Color = TINT[part.kind]
		var label: String = KINDS[part.kind]
		if blocks.visible:
			tint = Color("#526d7b")
		elif routes.visible:
			if part.kind!=Volume.DECK: continue
			tint = Color("#506978")
			if overlay.enabled:
				tint = Overlay.tint(overlay.plan.on_deck(box),overlay.mode)
				box = AABB(box.position-Vector3.UP*14.,box.size+Vector3.UP*14.)
		elif show_zones:
			tint = Overlay.FRAME
			if part.kind==Volume.DECK:
				var lot := overlay.plan.on_deck(box)
				if not overlay.shown[lot.primary]: continue
				box = overlay.band_box(box)
				tint = Overlay.tint(lot,overlay.mode)
				label = overlay.describe(lot)
			elif part.kind==Volume.GIRDER:
				continue
		if part.kind==Volume.DECK:
			var solid := volume.section_span(Vector3i(floori(box.position.x/Volume.BAY),roundi(part.box.end.y),floori(box.position.z/Volume.BAY)),axis,offset)
			if solid==Vector2.ZERO: continue
			box.position[along] = solid.x
			box.size[along] = solid.y-solid.x
		var rect := Rect2(_point(box.position[along],box.end.y),Vector2(box.size[along],box.size.y)*ratio)
		draw_rect(rect,Color(tint,.36) if ghost else tint)
		if rect.has_point(hover):
			reading = label
			inspecting_lot = show_zones and part.kind==Volume.DECK
	for post in cores:
		if not show_frame: break
		var isolated := blocks.visible and blocks.level!=-1
		for key in post.seats:
			if isolated and key.y!=blocks.level: continue
			if history.visible and history.after and history.data.fallen.has(key): continue
			var seat := post.seats[key]
			if offset<seat.position[axis] or offset>=seat.end[axis]: continue
			var bridge := Rect2(_point(seat.position[along],seat.end.y),Vector2(seat.size[along],seat.size.y)*ratio)
			draw_rect(bridge,Color(TINT[CORE],.42 if ghost else .85))
			if bridge.has_point(hover): reading = "核心柱承托板    Y %d m"%key.y
		var delta := offset-post.center[axis]
		var radius := Supports.RADIUS+Supports.THICKNESS*.5
		if absf(delta)>=radius: continue
		var half := sqrt(radius*radius-delta*delta)
		var include_crown := not isolated or blocks.level==post.stops[-1]
		var top := post.shell_top if include_crown else blocks.level+16.
		var bottom := blocks.level-20. if isolated else post.box.position.y
		var rect := Rect2(_point(post.center[along]-half,top),Vector2(half*2.,top-bottom)*ratio)
		draw_rect(rect,Color(TINT[CORE],.14 if ghost else .32))
		draw_line(rect.position,Vector2(rect.position.x,rect.end.y),TINT[CORE])
		draw_line(Vector2(rect.end.x,rect.position.y),rect.end,TINT[CORE])
		if include_crown:
			if post.crown in [Volume.Core.Crown.FLAT,Volume.Core.Crown.TOWER]:
				draw_line(rect.position,Vector2(rect.end.x,rect.position.y),TINT[CORE],2.)
			rect = rect.expand(_point(post.center[along],post.box.end.y))
		if rect.has_point(hover):
			reading = post.crown_info()
			inspecting_lot = true
	if show_frame and not crown_cut.is_empty():
		draw_multiline(Transform2D(Vector2.RIGHT*ratio,Vector2.DOWN*ratio,base)*crown_cut,Color("#e6a663",.5 if ghost else 1.),1.2,true)
	if show_frame and not ramp_cut.is_empty():
		draw_multiline(Transform2D(Vector2.RIGHT*ratio,Vector2.DOWN*ratio,base)*ramp_cut,Color(RAMP,.48 if ghost else 1.),1.5,true)
	if history.visible and show_frame:
		var info := history.draw_slice(self,axis,offset,base,ratio,hover,ghost)
		if info!="":
			reading = info
			inspecting_lot = true
	if blocks.visible:
		var info := blocks.draw_slice(self,base,ratio,hover)
		if info!="":
			reading = info
			inspecting_lot = true
	if show_frame and facilities:
		var info := facilities.draw_cut(self,axis,base,ratio,hover)
		if info!="":
			reading = info
			inspecting_lot = true
	if trunks and trunks.visible:
		var info := trunks.draw_cut(self,base,ratio,hover)
		if info!="":
			reading = info
			inspecting_lot = true
	if routes.visible: routes.draw_slice(self,row,base,ratio)
	if along==Vector3.AXIS_X and volume.wall_x>=0 and volume.wall_x<=Volume.SPAN:
		draw_line(_point(volume.wall_x,low),_point(volume.wall_x,high),Color("#f0ac67"),3.)
		draw_string(font,_point(volume.wall_x,high)+Vector2(-30,-8),"±X 隔牆",HORIZONTAL_ALIGNMENT_CENTER,60,13,Color("#f0ac67"))
	if reading!="":
		draw_line(_point(cursor.x,low),_point(cursor.x,high),Color("#ffffff70"))
		draw_line(_point(0,-cursor.y),_point(span,-cursor.y),Color("#ffffff70"))
		var x := volume.x-Volume.HALF+roundi(cursor.x if along==0 else offset)
		var z := volume.z-Volume.HALF+roundi(cursor.x if along==2 else offset)
		var coords := "X %.3f km     Y %.0f m     Z %.3f km"%[Volume.Ring.along(x)*.001,-cursor.y,z*.001]
		draw_string(font,area.position+Vector2(12,20),coords,HORIZONTAL_ALIGNMENT_LEFT,-1,14,Color("#cfede7"))
		if not inspecting_lot:
			reading = "%s +%.0f m    Y %.0f m    %s"%["X" if along==0 else "Z",cursor.x,-cursor.y,reading]
	readout.emit(reading)

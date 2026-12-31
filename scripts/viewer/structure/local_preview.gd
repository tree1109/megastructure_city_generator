extends ColorRect
## Fourth zoom level. The parent structure and camera remain intact underneath.
const Space := preload("res://scripts/world/ring/local_space.gd")
const Model := preload("res://scripts/viewer/structure/local_mesh.gd")
const Hud := preload("res://scripts/viewer/preview_hud.gd")
const Blocks := preload("res://scripts/viewer/structure/building_view.gd")
const Compass := preload("res://scripts/viewer/ring_compass.gd")
const GOLD := Color("#ffd196")
const DIM := Color("#aec8d2")
const MINT := Color("#75eed9")
const MODES := ["立體","俯視","分層","X–Y 剖面","Z–Y 剖面","跨層"]
const Routes := Model.Routes
var preferred := Routes.STAIR
var connections := OptionButton.new()
var profile := OptionButton.new()
var access := VBoxContainer.new()
var link_label := Label.new()
var journey := Label.new()
var stack_path := PackedVector3Array()
signal closed
var data: Space
var index := 0
var number := 0
var after := false
var _displayed_after := false
var mode := 0
var yaw := .6
var pitch := .7
var pan := Vector3.ZERO
var zoom := 1.
var canvas := SubViewportContainer.new()
var viewport3d := SubViewport.new()
var camera := Camera3D.new()
var model := Model.new()
var notes := Control.new()
var hud := Hud.new()
var compass := Compass.new()
var inset := preload("res://scripts/viewer/structure/city_inset.gd").new()
var decks := OptionButton.new()
var plots := OptionButton.new()
var levels := OptionButton.new()
var cut := HSlider.new()
var distance := Label.new()
var era: Array[Button] = []
var modes: Array[Button] = []
var up: Button
var down: Button
var detail := Label.new()
var readout := Label.new()
var selected := Label.new()
var tower := VBoxContainer.new()
var floor_label := Label.new()


func setup(host, plan: Space, site: Space.City.Site, present: bool) -> void:
	data = plan
	after = present
	color = Color("#0d1e2a")
	set_anchors_and_offsets_preset(PRESET_FULL_RECT)
	add_child(canvas)
	canvas.set_anchors_and_offsets_preset(PRESET_FULL_RECT)
	canvas.stretch = true
	canvas.add_child(viewport3d)
	viewport3d.own_world_3d = true
	viewport3d.msaa_3d = Viewport.MSAA_4X
	var env := Environment.new()
	env.background_mode = Environment.BG_COLOR
	env.background_color = Color("#0d1e2a")
	camera.environment = env
	camera.projection = Camera3D.PROJECTION_ORTHOGONAL
	camera.far = 1800.
	camera.near = 200.
	viewport3d.add_child(camera)
	viewport3d.add_child(model)
	canvas.gui_input.connect(_interact)
	add_child(notes)
	notes.set_anchors_and_offsets_preset(PRESET_FULL_RECT)
	notes.mouse_filter = MOUSE_FILTER_IGNORE
	notes.draw.connect(_annotate)
	var panel := VBoxContainer.new()
	add_child(hud)
	hud.setup(panel)
	var header := hud.header
	var title: Label = host._text(header,"  巨構都市   /   局部建築",20,GOLD)
	header.move_child(title,0)
	title.size_flags_horizontal = SIZE_EXPAND_FILL
	host._text(header,"種子 %s   ·   V%d   "%[Space.Volume.Ring.caption(data.history.city.plan.volume.data.world_seed),Space.VERSION],15,DIM)
	for i in 2:
		var btn: Button = host._button(header,["演化前","演化後"][i],_era.bind(i==1))
		btn.toggle_mode = true
		era.append(btn)
	header.move_child(hud.toggle,-1)
	host._button(header,"返回巨構   Esc",closed.emit)
	panel.add_theme_constant_override("separation",6)
	panel.add_child(selected)
	selected.modulate = MINT
	selected.add_theme_font_size_override("font_size",18)
	panel.add_child(decks)
	panel.add_child(plots)
	var cell := data.history.city.plan.volume.cell_at(data.key.x,data.key.z)
	for y in cell.floors:
		decks.add_item("樓板高程    %d m"%y,y)
		if y==data.key.y: decks.select(decks.item_count-1)
	decks.item_selected.connect(_deck)
	plots.item_selected.connect(_plot)
	panel.add_child(detail)
	detail.add_theme_font_size_override("font_size",14)
	detail.modulate = DIM
	detail.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	detail.custom_minimum_size.x = 185
	panel.add_child(HSeparator.new())
	host._text(panel,"顯示圖層",15,GOLD)
	for i in Model.LABELS.size():
		var toggle := CheckBox.new()
		toggle.text = Model.LABELS[i]
		toggle.modulate = Model.COLORS[i]
		toggle.add_theme_stylebox_override("pressed",Hud.style(Color("#36546755"),5,4))
		toggle.add_theme_stylebox_override("normal",Hud.style(Color("#0c213056"),5,4))
		toggle.button_pressed = true
		toggle.toggled.connect(_layer.bind(i))
		panel.add_child(toggle)
	hud.info.add_child(compass)
	var card := PanelContainer.new()
	card.add_theme_stylebox_override("panel",Hud.style(Color("#112b3ad9"),12,8))
	hud.info.add_child(card)
	card.add_child(tower)
	inset.spatial = true
	hud.info.add_child(inset)
	tower.add_child(floor_label)
	floor_label.modulate = MINT
	floor_label.add_theme_font_size_override("font_size",17)
	var row := HBoxContainer.new()
	tower.add_child(row)
	down = host._button(row,"−",_step.bind(-1))
	row.add_child(levels)
	levels.size_flags_horizontal = SIZE_EXPAND_FILL
	levels.item_selected.connect(_level)
	up = host._button(row,"+",_step.bind(1))
	up.tooltip_text = "上一層"
	down.tooltip_text = "下一層"
	tower.add_child(access)
	access.add_child(HSeparator.new())
	var selectors := HBoxContainer.new()
	access.add_child(selectors)
	selectors.add_child(connections)
	connections.size_flags_horizontal = SIZE_EXPAND_FILL
	connections.item_selected.connect(_select_link)
	selectors.add_child(profile)
	for label in Routes.PROFILES: profile.add_item(label)
	profile.item_selected.connect(func(_i): _refresh())
	for label in [link_label,journey]:
		label.add_theme_font_size_override("font_size",14)
		access.add_child(label)
	for i in MODES.size():
		var btn: Button = host._button(hud.tools,MODES[i],_mode.bind(i))
		btn.size_flags_horizontal = SIZE_EXPAND_FILL
		modes.append(btn)
	host._button(hud.tools,"重置鏡頭",_reset)
	var slider_row := HBoxContainer.new()
	hud.footer.add_child(slider_row)
	slider_row.add_child(distance)
	distance.custom_minimum_size.x = 100.
	slider_row.add_child(cut)
	cut.size_flags_horizontal = SIZE_EXPAND_FILL
	cut.size_flags_vertical = SIZE_SHRINK_CENTER
	cut.step = .1
	cut.value_changed.connect(func(_value): _refresh())
	hud.footer.add_child(readout)
	readout.clip_text = true
	readout.modulate = DIM
	readout.add_theme_font_size_override("font_size",14)
	hud.info.resized.connect(notes.queue_redraw)
	hud.layout_changed.connect(_orbit)
	resized.connect(_orbit)
	_populate(site)


func _populate(site: Space.City.Site) -> void:
	plots.clear()
	var first := 0
	for i in data.plots.size():
		var p := data.plots[i]
		plots.add_item("%s  %s    ·    %d 層"%[Blocks.NAMES[p.site.kind],String.chr(65+i),p.floors.size()])
		if p.site==site: first = i
	selected.text = "%s%02d   /   256 m 格"%[String.chr(65+data.key.x),data.key.z+1]
	_plot(first)


func _deck(i: int) -> void:
	var p := data.key
	p.y = decks.get_item_id(i)
	data = Space.new(data.history,p)
	_populate(null)


func _plot(i: int) -> void:
	index = i
	number = 0
	levels.clear()
	if not data.plots.is_empty():
		plots.select(index)
		var p := data.plots[index]
		model.network = Routes.new(p)
		plots.tooltip_text = p.id
		for j in p.floors.size(): levels.add_item("%02d F   ·   %.1f m"%[j+1,p.floors[j].y])
	_mode(0)


func _mode(i: int) -> void:
	mode = i
	for j in modes.size(): modes[j].modulate = MINT if i==j else DIM
	cut.get_parent().visible = mode in [3,4]
	if mode in [3,4] and not data.plots.is_empty():
		var box := data.plots[index].site.bounds
		var axis := 2 if mode==3 else 0
		cut.set_block_signals(true)
		cut.min_value = box.position[axis]
		cut.max_value = box.end[axis]
		var middle := data.plots[index].floors[0].shaft.get_center()
		if model.inspect_edge and not model.inspect_edge.flights.is_empty():
			var flight := model.inspect_edge.flights[0]
			var at := flight.start.lerp(flight.finish,.5)
			middle = Vector2(at.x,at.z)
		cut.value = middle[1 if axis==2 else 0]
		cut.set_block_signals(false)
	pan = Vector3.ZERO
	zoom = 1.
	_refresh()


func _reset() -> void:
	yaw = .6
	pitch = .7
	if not data.plots.is_empty():
		var d := data.plots[index].direction
		yaw += atan2(d.x,d.y)
		if mode==5: yaw += .40
	pan = Vector3.ZERO
	zoom = 1.
	_orbit()


func _era(current: bool) -> void:
	after = current
	_refresh()


func _step(delta: int) -> void:
	_level(clampi(number+delta,0,levels.item_count-1))


func _level(i: int) -> void:
	number = i
	_refresh()


func _layer(on: bool, i: int) -> void:
	model.shown[i] = on
	_refresh()


func _refresh() -> void:
	stack_path.clear()
	var floors := data.floors_at(index,after)
	var empty := floors.is_empty()
	if inset.level!=data.key.y or inset.city!=data.history.city or _displayed_after!=after:
		inset.populate(data.history.city,data.key.y,data.history if after else null)
		_displayed_after = after
	inset.mark(data.key,null if empty else data.plots[index].site)
	plots.visible = not empty
	tower.get_parent().visible = not empty
	cut.get_parent().visible = mode in [3,4] and not empty
	for i in 2:
		era[i].set_pressed_no_signal(i==int(after))
		era[i].modulate = MINT if i==int(after) else DIM
	for i in modes.size(): modes[i].disabled = empty and i>=2
	if empty:
		detail.text = data.empty_reason(after)
		readout.text = "切換樓板高程或演化年代   ·   Esc 返回原視角"
	else:
		var f := floors[number]
		var plot := data.plots[index]
		levels.select(number)
		up.disabled = number==floors.size()-1
		down.disabled = number==0
		floor_label.text = "第 %02d 層   /   %d 層"%[number+1,floors.size()]
		var face := data.record.after if after else data.record.before
		detail.text = "輪廓   %.1f × %.1f m\n層高   %.1f m    淨高   %.1f m\n主通道   %.1f m\n日照   %.0f%%    雨水   %.0f%%"%[
			f.outline.size.x,f.outline.size.y,f.rise,f.clearance,f.width,face.light*100.,face.rain*100.]
		detail.text += "\n"+("入口接道已中斷" if after and plot.road_cut else ("本層有臨街入口" if number==0 else "臨街入口位於 01 F"))
		distance.text = "%s +%.1f m"%["Z" if mode==3 else "X",cut.value]
		readout.text = "左鍵平移   ·   "+("" if mode==1 else "右鍵旋轉   ·   ")+"滾輪縮放   ·   縮到最遠返回原視角"
		if mode==2 and number>0:
			var path := model.network.route(0,number,profile.selected,after)
			if path.reason=="": stack_path = path.path
			readout.text = "青線為入口至所選樓層的通路   ·   ＋／− 增減樓層" if path.reason=="" else "本層無法從入口抵達   ·   "+path.reason
		if mode in [3,4]: readout.text = "拖動滑桿穿過量體   ·   高亮為選取樓層   ·   剖面位置以巨構區起點計"
		_access()
	model.rebuild(data,index,after,number,mode,cut.value)
	_orbit()

func _orbit() -> void:
	if not data or size.y<1. or not camera.is_inside_tree(): return
	var v := data.history.city.plan.volume
	var focus := Vector3((data.key.x+.5)*256.,data.key.y,(data.key.z+.5)*256.)
	var mark := focus
	var span := 360.
	var floors := data.floors_at(index,after)
	var aspect := maxf(.4,(size.x-(0. if hud.toggle.button_pressed else Hud.LEFT+Hud.RIGHT))/size.y)
	span = maxf(span,Space.Volume.BAY*1.55/aspect)
	camera.rotation = Vector3(-pitch,yaw,0)
	if mode==1: camera.rotation = Vector3(-PI*.5,0,0)
	if mode in [3,4]: camera.rotation = Vector3(0,0 if mode==3 else PI*.5,0)
	if not floors.is_empty():
		var plot := data.plots[index]
		var f := floors[number]
		var bounds := plot.site.bounds
		focus = bounds.get_center()
		mark = Vector3(f.outline.get_center().x,f.y,f.outline.get_center().y)
		if mode<2:
			focus = mark
			var r := f.outline
			if number==0: r = r.merge(plot.approach)
			focus.x = r.get_center().x
			focus.z = r.get_center().y
			var width := absf(camera.basis.x.x)*r.size.x+absf(camera.basis.x.z)*r.size.y
			var height := absf(camera.basis.y.x)*r.size.x+absf(camera.basis.y.z)*r.size.y
			span = maxf(width/aspect*1.15,(height+6.)*1.45)
		elif mode==5:
			var edge := model.inspect_edge
			var center := edge.well.get_center()
			var lo := floors[edge.level].y
			var hi := floors[edge.level+1].y
			focus = Vector3(center.x,(lo+hi)*.5,center.y)
			var depth := edge.well.size.length()+1.6
			span = maxf(depth/aspect*1.18,((hi-lo)*cos(pitch)+depth*sin(pitch))*1.38)
		elif mode==2:
			var h := f.y+f.rise-bounds.position.y
			focus.y = bounds.position.y+h*.5
			var diagonal := Vector2(bounds.size.x,bounds.size.z).length()
			span = maxf(diagonal/aspect*1.12,(h*cos(pitch)+diagonal*sin(pitch))*1.38)
		else:
			span = maxf(bounds.size.y*1.5,bounds.size[0 if mode==3 else 2]*1.5/aspect)
	camera.size = span/zoom
	camera.position = focus+pan+camera.basis.z*1000.
	compass.orient(camera)
	inset.sync(camera)
	compass.locate("選取樓面中心",v.x-Space.Volume.HALF+roundi(mark.x),mark.y,v.z-Space.Volume.HALF+roundi(mark.z))
	compass.coords[1] = "%.1f m"%mark.y
	notes.queue_redraw()


func _interact(event: InputEvent) -> void:
	if event is InputEventMouseMotion:
		if event.button_mask & MOUSE_BUTTON_MASK_RIGHT and mode in [0,2,5]:
			yaw -= event.relative.x*.008
			pitch = clampf(pitch+event.relative.y*.008,.04,PI*.5)
		elif event.button_mask & MOUSE_BUTTON_MASK_LEFT:
			pan += camera.basis*Vector3(-event.relative.x,event.relative.y,0)*camera.size/size.y
		else: return
	elif event is InputEventMouseButton and event.pressed and event.button_index in [MOUSE_BUTTON_WHEEL_UP,MOUSE_BUTTON_WHEEL_DOWN]:
		var closer: bool = event.button_index==MOUSE_BUTTON_WHEEL_UP
		if not closer and zoom<=.55:
			closed.emit()
			return
		var previous := zoom
		zoom = clampf(zoom*(1.2 if closer else 1./1.2),.55,9.)
		var offset: Vector2 = event.position-size*.5
		pan += camera.basis*Vector3(offset.x,-offset.y,0)*camera.size*(1.-previous/zoom)/size.y
	else: return
	_orbit()


func _select_link(i: int) -> void:
	preferred = connections.get_item_id(i)
	_mode(5)


func _access() -> void:
	var net := model.network
	model.inspect_edge = null
	var pair := mini(number,net.links.size()-1)
	access.visible = pair>=0
	modes[5].disabled = pair<0
	connections.clear()
	if pair<0: return
	var options: Array = net.links[pair]
	var choice := 0
	for i in options.size():
		var link: Routes.Link = options[i]
		var status := link.blocked(profile.selected,after)
		var text: String = Routes.NAMES[link.kind]
		connections.add_item(text+("   ×" if status!="" else ""),link.kind)
		if link.kind==preferred: choice = i
	var edge: Routes.Link = options[choice]
	model.profile = profile.selected
	model.inspect_edge = edge
	connections.select(choice)
	connections.modulate = Model.TONES[edge.kind]
	var blocked := edge.blocked(profile.selected,after)
	var status := "可往返" if blocked=="" else blocked
	var info := "%.1f%% 坡度"%(100.*edge.grade)
	if edge.kind!=Routes.RAMP:
		var count := 0
		for flight in edge.flights: count += flight.steps
		info = "%d 階"%count if edge.kind==Routes.STAIR else "%d 踏桿"%count
	link_label.text = "%02d ↔ %02d F    %s    %s\n淨寬 %.2f m    淨高 %.2f m"%[
		pair+1,pair+2,status,info,edge.width,edge.headroom]
	link_label.modulate = MINT if blocked=="" else Model.COLORS[Model.DAMAGE]
	var path := net.route(0,net.links.size(),profile.selected,after)
	journey.text = "入口至頂層   可往返" if path.reason=="" else "受阻   "+path.reason
	journey.modulate = DIM if path.reason=="" else GOLD
	if mode==5:
		readout.text = "選擇通道近看   ·   左鍵平移   ·   右鍵旋轉   ·   滾輪縮放"
		if preferred!=edge.kind: readout.text = "這兩層間沒有運料坡道，改顯示樓梯。"
		if not model.shown[Model.CORE]: readout.text = "請開啟左側「跨層交通」圖層以查看通道。"


func _trace(edge: Routes.Link) -> void:
	if edge.flights.is_empty(): return
	var points := PackedVector2Array()
	# Clip the approach lines to the immediate landing pads.
	var a := edge.flights[0].start
	var b := edge.flights[-1].finish
	var offset := Vector3(model.plot.direction.x,0,model.plot.direction.y)*1.1
	var active := false
	for p in edge.path:
		if p==a:
			points.append(camera.unproject_position(a+offset))
			active = true
		if active: points.append(camera.unproject_position(p))
		if p==b:
			points.append(camera.unproject_position(b+offset))
			break
	if points.size()<2: return
	var color := MINT if edge.blocked(profile.selected,after)=="" else Model.COLORS[Model.DAMAGE]
	notes.draw_polyline(points,Color("#091824ac"),5.,true)
	notes.draw_polyline(points,color,2.,true)
	for p in [points[0],points[-1]]:
		notes.draw_circle(p,6.,Color("#091824"))
		notes.draw_circle(p,4.,color)


func _annotate() -> void:
	if not model.shown[Model.LABEL] or size.y<1: return
	if model.shown[Model.CORE] and model.inspect_edge and not data.floors_at(index,after).is_empty():
		if mode==5:
			_trace(model.inspect_edge)
		elif mode==2 and not stack_path.is_empty():
			var line := PackedVector2Array()
			for p in stack_path: line.append(camera.unproject_position(p))
			notes.draw_polyline(line,Color("#082232dc"),5.,true)
			notes.draw_polyline(line,MINT,2.,true)
			notes.draw_circle(line[0],5.,GOLD)
			notes.draw_circle(line[-1],5.,MINT)
	var font := get_theme_default_font()
	var unit := 10. if camera.size>=50. else 2.
	var length := unit*size.y/camera.size
	var at := Vector2(45,size.y-54) if mode in [3,4] else Vector2(Hud.LEFT+42,size.y-132)
	notes.draw_line(at,at+Vector2(length,0),DIM,2.)
	for x in [0.,length]:
		notes.draw_line(at+Vector2(x,-4),at+Vector2(x,4),DIM,2.)
	notes.draw_string(font,at-Vector2(0,9),"%d m"%unit,HORIZONTAL_ALIGNMENT_LEFT,-1,14,DIM)
	var occupied: Array[Rect2] = []
	if mode in [3,4]:
		var floors := data.floors_at(index,after)
		var last := INF
		for i in floors.size():
			var f := floors[i]
			var center := f.outline.get_center()
			var point := camera.unproject_position(Vector3(center.x,f.y,center.y))
			var half := f.outline.size[0 if mode==3 else 1]*size.y/camera.size*.5
			var x := point.x-half
			if point.y<85 or point.y>size.y-126: continue
			if absf(last-point.y)<19 and i!=number: continue
			var ink := MINT if i==number else DIM
			if f.outline.position[model.axis]>cut.value or f.outline.end[model.axis]<cut.value: continue
			notes.draw_string(font,Vector2(x-118,point.y+5),"%02d F  %.1f m"%[i+1,f.y],HORIZONTAL_ALIGNMENT_RIGHT,105,13,ink)
			last = point.y
	for card in hud.obstacles:
		if card.visible: occupied.append(Rect2(card.position,card.size))
	if hud.info.visible:
		occupied.append(Rect2(size.x-Hud.RIGHT-Hud.EDGE,Hud.TOP,Hud.RIGHT,size.y-Hud.TOP))
	for tag in model.labels:
		var anchor := camera.unproject_position(tag.point)
		if not Rect2(Vector2.ZERO,size).has_point(anchor): continue
		var dims := Vector2(font.get_string_size(tag.text,HORIZONTAL_ALIGNMENT_LEFT,-1,14).x+18.,26.)
		for offset in [tag.offset,-tag.offset,Vector2(-99,42),Vector2(0,-52),Vector2(0,54)]:
			var rect := Rect2(anchor+offset-dims*.5,dims)
			if not Rect2(Vector2.ZERO,size).encloses(rect): continue
			var free := true
			for old in occupied:
				if old.grow(4.).intersects(rect): free = false
			if not free: continue
			occupied.append(rect)
			notes.draw_line(anchor,rect.get_center(),tag.color,1.2,true)
			notes.draw_circle(anchor,3.,tag.color)
			notes.draw_rect(rect,Color("#0c202df7"))
			notes.draw_rect(rect,Color(tag.color,.6),false,1.)
			notes.draw_string(font,rect.position+Vector2(9,18),tag.text,HORIZONTAL_ALIGNMENT_LEFT,-1,14,tag.color)
			break

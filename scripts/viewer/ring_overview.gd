extends Control
signal closed
var quality := preload("res://scripts/world/view/scene_quality.gd").new()
var enter_terrain := Button.new()
const ArrayView := preload("res://scripts/world/view/shade_array.gd")
const Clock := preload("res://scripts/world/climate/world_clock.gd")
const Spots := preload("res://scripts/viewer/spots.gd")
const Hud := preload("res://scripts/viewer/preview_hud.gd")
const GOLD := Color("#ffcc80")
const ICE := Color("#82d8e2")
const RED := Color("#ff9685")
var orbit := ArrayView.new()
var clock := Clock.new()
var camera := Camera3D.new()
var viewport := SubViewport.new()
var play := Button.new()
var status := Label.new()
var local := Label.new()
var longitude := LineEdit.new()
var across := LineEdit.new()
var longitude_error: Label
var across_error: Label
var selected_z := 0
var seed_value: int
const Atlas := preload("res://scripts/viewer/atlas/ring_preview.gd")
var atlas: Atlas
var picked := false
var remembered_deck := Atlas.NO_DECK
var playing := true
var reference: Label
var ruler := HSlider.new()
var speed := preload("res://scripts/viewer/preview_speed.gd").new()
var frame := Button.new()
var scale_mode := Button.new()
var azimuth := 0.
var elevation := .78
var zoom := 1.
var pan := Vector3.ZERO
var dragging := false
var moved := 0.
var overlay := Control.new()


func setup(face: Font, seed: int) -> void:
	seed_value = seed
	set_anchors_and_offsets_preset(PRESET_FULL_RECT)
	theme = Hud.make_theme(face)
	var screen := SubViewportContainer.new()
	screen.mouse_filter = MOUSE_FILTER_IGNORE
	screen.stretch = true
	add_child(screen)
	screen.set_anchors_and_offsets_preset(PRESET_FULL_RECT)
	viewport.own_world_3d = true
	viewport.transparent_bg = true
	viewport.msaa_3d = Viewport.MSAA_4X
	screen.add_child(viewport)
	viewport.add_child(orbit)
	viewport.add_child(camera)
	camera.projection = Camera3D.PROJECTION_ORTHOGONAL
	camera.far = 600.
	add_child(overlay)
	overlay.set_anchors_and_offsets_preset(PRESET_FULL_RECT)
	overlay.mouse_filter = MOUSE_FILTER_IGNORE
	overlay.draw.connect(_mark)
	var header := HBoxContainer.new()
	_card(header,PRESET_TOP_WIDE,Vector2(14,14))
	_label(header," 巨構都市生成器  /  環世界總覽",GOLD,19)
	header.add_spacer(false)
	_add(header,frame,"跟隨環帶",_frame)
	_add(header,scale_mode,"真實比例",_scale)
	var beams := CheckButton.new()
	beams.button_pressed = orbit.beams.visible
	_add(header,beams,"光區",func(): orbit.beams.visible = beams.button_pressed)
	_add(header,Button.new(),"俯視",func(): elevation = 1.569)
	_add(header,Button.new(),"重設",_reset)
	_add(header,Button.new(),"離開",closed.emit)
	var left := VBoxContainer.new()
	_card(left,PRESET_TOP_LEFT,Vector2(14,82))
	reference = _label(left,"恆星參考系",ICE,16)
	status.name = "Calendar"
	left.add_child(status)
	_label(left,"●  恆星      中心固定",GOLD)
	_label(left,"◆  遮光陣列   %.2f 天 / 圈"%(TAU/orbit.model.omega/Clock.DAY),ICE)
	_label(left,"◯  居住環       %.2f 天 / 圈"%(TAU/orbit.model.spin/Clock.DAY),Color("#d8e8f4"))
	_label(left,"金色  日照     藍色  遮蔽",GOLD)
	var right := VBoxContainer.new()
	_card(right,PRESET_TOP_RIGHT,Vector2(-14,82))
	_label(right,"點選外環後向上滾動",ICE,16)
	right.add_child(local)
	longitude.placeholder_text = "輸入 X 公里 ↵"
	longitude.custom_minimum_size.x = 162.
	longitude.text_submitted.connect(_enter_x)
	right.add_child(longitude)
	longitude_error = _error(right,longitude,Clock.Daylight.Ring.LENGTH/1000)
	across.placeholder_text = "輸入 Z 公里 ↵"
	across.text_submitted.connect(_enter_z)
	right.add_child(across)
	across_error = _error(right,across,Clock.Daylight.Ring.HALF/1000)
	_add(right,enter_terrain,"進入地形   ↗",_terrain)
	enter_terrain.modulate = GOLD
	_add(right,Button.new(),"回到 X = 0",func(): orbit.selected_x = 0; picked = true)
	_label(right,"直接進入實景",ICE,16)
	for spot in Spots.LIST:
		var go := Button.new()
		go.tooltip_text = "%s\n種子 %d   ·   X %.3f   Z %.3f km   ·   高程 %d m"%[spot.about,spot.seed,spot.x*.001,spot.z*.001,spot.deck]
		_add(right,go,spot.title,visit.bind(spot))
	_label(right,"畫質",ICE,16)
	var grades := HBoxContainer.new()
	right.add_child(grades)
	var group := ButtonGroup.new()
	for i in 3:
		var grade := Button.new()
		grade.toggle_mode = true
		grade.button_group = group
		grade.button_pressed = quality.preset()==i
		grade.size_flags_horizontal = SIZE_EXPAND_FILL
		_add(grades,grade,["低","中","高"][i],func(): quality.detail = quality.PRESETS[i].duplicate())
	var pixels := CheckButton.new()
	pixels.button_pressed = quality.pixelated
	_add(right,pixels,"像素化材質",func():
		quality.pixelated = pixels.button_pressed
		quality.dithered = pixels.button_pressed
		quality.apply_surface_style())
	var bottom := VBoxContainer.new()
	_card(bottom,PRESET_CENTER_BOTTOM,Vector2(0,-14))
	bottom.custom_minimum_size.x = 650
	var row := HBoxContainer.new()
	bottom.add_child(row)
	_add(row,play,"暫停   P",_pause)
	speed.custom_minimum_size.x = 276
	row.add_child(speed)
	row.add_spacer(false)
	for i in 4:
		_add(row,Button.new(),["冬至","春分","夏至","秋分"][i],_season.bind(i))
	ruler.max_value = Clock.DAY-1.
	ruler.step = 1.
	ruler.focus_mode = FOCUS_NONE
	ruler.value_changed.connect(_seek)
	bottom.add_child(ruler)
	_label(bottom,"X = 0   00 – 24 時   ·   左拖平移   右拖旋轉   滾輪縮放   P 暫停時間   ·   軌道半徑等比",Color("#adcad7"),14)
	clock.seconds = 15.*Clock.DAY+12.*3600.
	_update()


func _card(content: Control, preset: LayoutPreset, shift: Vector2) -> void:
	var box := PanelContainer.new()
	add_child(box)
	box.add_theme_stylebox_override("panel",Hud.style(Color("#102738ee"),10,9))
	box.set_anchors_and_offsets_preset(preset)
	box.grow_horizontal = GROW_DIRECTION_BEGIN if preset==PRESET_TOP_RIGHT else GROW_DIRECTION_BOTH
	if preset==PRESET_TOP_LEFT: box.grow_horizontal = GROW_DIRECTION_END
	if preset==PRESET_CENTER_BOTTOM: box.grow_vertical = GROW_DIRECTION_BEGIN
	box.offset_left += shift.x
	box.offset_right += -shift.x if preset==PRESET_TOP_WIDE else shift.x
	box.offset_top += shift.y
	box.offset_bottom += shift.y
	content.add_theme_constant_override("separation",7)
	box.add_child(content)


func _label(box: Control, value: String, color: Color, font_size := 14) -> Label:
	var label := Label.new()
	label.text = value
	label.modulate = color
	label.add_theme_font_size_override("font_size",font_size)
	box.add_child(label)
	return label


# Explains a rejected entry until the field is edited again.
func _error(box: Control, field: LineEdit, limit_km: int) -> Label:
	var label := _label(box,"請輸入 -%d 至 %d 的數字"%[limit_km,limit_km],RED)
	label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	label.hide()
	field.text_changed.connect(func(_text): label.hide())
	return label


func _add(box: Control, button: Button, value: String, action: Callable) -> void:
	button.text = value
	button.focus_mode = FOCUS_NONE
	button.pressed.connect(action)
	box.add_child(button)


func _frame() -> void:
	orbit.relative_frame = not orbit.relative_frame
	azimuth += (-1. if orbit.relative_frame else 1.)*clock.seconds*orbit.model.spin
	frame.text = "固定恆星" if orbit.relative_frame else "跟隨環帶"
	reference.text = "居住環參考系" if orbit.relative_frame else "恆星參考系"


func _scale() -> void:
	orbit.set_scale_mode(not orbit.exaggerated)
	scale_mode.text = "真實比例" if orbit.exaggerated else "示意比例"


func _pause() -> void:
	playing = not playing
	play.text = "暫停   P" if playing else "播放   P"


func _enter_x(value: String) -> void:
	if not value.is_valid_float() or not is_finite(value.to_float()) or absf(value.to_float())>Clock.Daylight.Ring.LENGTH*.001:
		longitude.select_all()
		longitude_error.visible = not value.is_empty()
		return
	orbit.selected_x = Clock.Daylight.Ring.along(roundi(value.to_float()*1000.))
	picked = true
	longitude.clear()
	longitude.release_focus()


func _enter_z(value: String) -> void:
	if not value.is_valid_float() or not is_finite(value.to_float()) or absf(value.to_float())>Clock.Daylight.Ring.HALF*.001:
		across.select_all()
		across_error.visible = not value.is_empty()
		return
	selected_z = Clock.Daylight.Ring.across(roundi(value.to_float()*1000.))
	across.clear()
	across.release_focus()
	picked = true


func _terrain(cursor := Vector2.INF) -> void:
	if atlas: return
	if not longitude.text.is_empty(): _enter_x(longitude.text)
	if not across.text.is_empty(): _enter_z(across.text)
	if not longitude.text.is_empty() or not across.text.is_empty(): return
	dragging = false
	atlas = Atlas.new()
	atlas.timeline = self
	if not picked: atlas.chosen_deck = remembered_deck
	atlas.has_destination = picked or orbit.selected_x!=0 or selected_z!=0 or atlas.chosen_deck!=Atlas.NO_DECK
	atlas.destination_x = orbit.selected_x
	atlas.destination_z = selected_z
	atlas.entry_cursor = cursor
	hide()
	add_sibling(atlas)
	atlas.setup(seed_value,theme.default_font)
	atlas.closed.connect(back)


## Goes to one of the places in spots.gd, whatever world was shown before.
func visit(spot: Dictionary) -> void:
	if atlas: return
	seed_value = spot.seed
	orbit.selected_x = spot.x
	selected_z = spot.z
	picked = true
	clock.set_ring_position(spot.x,spot.z)
	# The first day of the world has clear weather, so the view carries far.
	clock.seconds = Clock.DAY*.5
	clock.seconds += (Spots.HOUR-clock.hour)*3600.
	_terrain()
	await atlas.travel(spot)


func back() -> void:
	if atlas.structure:
		atlas.close_structure()
		return
	if atlas.grid:
		seed_value = Atlas.Ring.plain(atlas.active)
		remembered_deck = atlas.chosen_deck
		if atlas.has_destination:
			orbit.selected_x = atlas.destination_x
			selected_z = atlas.destination_z
	picked = false
	atlas.hide()
	atlas.queue_free()
	atlas = null
	show()
	_update()


func _season(index: int) -> void:
	clock.seconds = (index*Clock.DAYS_PER_SEASON+Clock.Daylight.WINTER_MID)*Clock.DAY+fposmod(clock.seconds,Clock.DAY)


func _seek(value: float) -> void:
	clock.seconds = floor(clock.seconds/Clock.DAY)*Clock.DAY+value
	if playing: _pause()


func _reset() -> void:
	elevation = .78
	azimuth = 0.
	zoom = 1.
	pan = Vector3.ZERO


func _process(delta: float) -> void:
	if playing:
		clock.seconds += delta*speed.rate
	if not atlas:
		if not dragging:
			var motion := Hud.map_motion(self,delta)
			pan += camera.basis*Vector3(motion.x,-motion.y,0)*camera.size
		_update()


func _update() -> void:
	clock.set_ring_position(orbit.selected_x,selected_z)
	orbit.sync(clock.seconds)
	camera.size = maxf(maxf(220.,315.*absf(sin(elevation))),245.*size.y/size.x)/zoom
	camera.position = pan+Vector3(sin(azimuth)*cos(elevation),sin(elevation),cos(azimuth)*cos(elevation))*300.
	camera.look_at(pan)
	ruler.set_value_no_signal(fposmod(clock.seconds,Clock.DAY))
	status.text = "%s\nX = 0    %s"%[clock.date_label(),Clock.format_time(clock.seconds,true)]
	local.text = "X  %.3f km\nZ  %.3f km\n當地  %s   %s\n透光  %.1f%%\n採光  %s"%[orbit.selected_x*.001,selected_z*.001,clock.display_time(),clock.period(),clock.daylight*100.,clock.daylight_window()]
	overlay.queue_redraw()
	queue_redraw()


func _draw() -> void:
	draw_rect(Rect2(Vector2.ZERO,size),Color("#060f1c"))
	var rng := RandomNumberGenerator.new()
	rng.seed = 61223
	for i in 560:
		draw_circle(Vector2(rng.randf(),rng.randf())*size,rng.randf_range(.35,1.15),Color(.64,.81,1.,rng.randf_range(.16,.64)))
	if not camera.is_inside_tree(): return
	var radius := orbit.star.scale.x*.5*size.y/camera.size
	var sun := camera.unproject_position(orbit.star.global_position)
	for i in 32:
		draw_circle(sun,radius*(1.+i*.12),Color(1.,.55,.16,.06*exp(-i*.13)))


func _mark() -> void:
	if not orbit.exaggerated:
		# Screen-space guides keep both orbits readable below a pixel.
		for i in orbit.model.sectors:
			_guide(i,i+orbit.edges.x,ArrayView.R,Color("#4082bd"))
			_guide(i+orbit.edges.x,i+orbit.edges.y,ArrayView.R,GOLD)
			_guide(i+orbit.edges.y,i+1.,ArrayView.R,Color("#4082bd"))
			_guide(i+orbit.edges.y,i+1.+orbit.edges.x,orbit.orbit,ICE)
	for i in 10:
		var at := orbit.rim.to_global(ArrayView.radial(TAU*i/10.)*104.)
		var p := camera.unproject_position(at)
		overlay.draw_circle(p,2.,Color("#82bdd4"))
	var point := camera.unproject_position(orbit.probe.global_position)
	if picked or orbit.selected_x!=0 or selected_z!=0 or remembered_deck!=Atlas.NO_DECK:
		Atlas.Pin.draw_pin(overlay,point)
	else: overlay.draw_arc(point,10.,0.,TAU,40,Color.WHITE,1.5,true)
	var panel := orbit.shades.to_global(ArrayView.radial(0.)*orbit.orbit)
	var pos := camera.unproject_position(panel)
	overlay.draw_arc(pos,7.,0.,TAU,32,ICE,2.,true)
	overlay.draw_string(get_theme_default_font(),pos+Vector2(10,-7),"01",HORIZONTAL_ALIGNMENT_LEFT,-1,14,ICE)
	var note := "示意比例   ·   恆星與截面放大" if orbit.exaggerated else "真實比例   ·   細線標示軌道與陣列"
	overlay.draw_string(get_theme_default_font(),Vector2(22,size.y-25),note,HORIZONTAL_ALIGNMENT_LEFT,-1,14,ICE)


func _guide(a: float, b: float, radius: float, color: Color) -> void:
	var path := PackedVector2Array()
	for i in 20:
		var theta := TAU*lerpf(a,b,i/19.)/orbit.model.sectors
		path.append(camera.unproject_position(orbit.shades.to_global(ArrayView.radial(theta)*radius)))
	overlay.draw_polyline(path,color,1.25,true)


func _gui_input(event: InputEvent) -> void:
	if event is InputEventMouseButton:
		if event.pressed: longitude.release_focus()
		if event.button_index in [MOUSE_BUTTON_WHEEL_UP,MOUSE_BUTTON_WHEEL_DOWN]:
			if event.pressed and event.button_index==MOUSE_BUTTON_WHEEL_UP and picked:
				_terrain(event.position)
				return
			if event.pressed: zoom = clampf(zoom*(1.15 if event.button_index==MOUSE_BUTTON_WHEEL_UP else 1./1.15),.6,4.)
		elif event.button_index in [MOUSE_BUTTON_LEFT,MOUSE_BUTTON_RIGHT]:
			if event.pressed:
				if event.double_click and event.button_index==MOUSE_BUTTON_LEFT:
					_pick(event.position)
					if picked: _terrain(event.position)
					return
				dragging = true
				moved = 0.
			else:
				if dragging and moved<5. and event.button_index==MOUSE_BUTTON_LEFT: _pick(event.position)
				dragging = false
	elif event is InputEventMouseMotion and dragging:
		moved += event.relative.length()
		if event.button_mask & MOUSE_BUTTON_MASK_LEFT:
			pan += camera.basis*Vector3(-event.relative.x,event.relative.y,0)*camera.size/size.y
		elif event.button_mask & MOUSE_BUTTON_MASK_RIGHT:
			azimuth -= event.relative.x*.006
			elevation = clampf(elevation+event.relative.y*.006,.12,1.569)


func _pick(at: Vector2) -> void:
	picked = false
	var hit = Plane(Vector3.UP).intersects_ray(camera.project_ray_origin(at),camera.project_ray_normal(at))
	if hit==null or absf(hit.length()-ArrayView.R)>13.: return
	var p := orbit.rim.to_local(hit)
	picked = true
	orbit.selected_x = Clock.Daylight.Ring.along(roundi(atan2(-p.z,p.x)*Clock.Daylight.Ring.LENGTH/TAU))


func _unhandled_key_input(event: InputEvent) -> void:
	if event.pressed and not event.echo and event.keycode==KEY_P:
		_pause()
		get_viewport().set_input_as_handled()

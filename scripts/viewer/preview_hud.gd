extends Control
## Only the floating cards intercept pointer input. Empty space belongs to the map.
const EDGE := 14.
const LEFT := 232.
const RIGHT := 264.
const TOP := 76.
var header := HBoxContainer.new()
var tools := HBoxContainer.new()
var footer := VBoxContainer.new()
var side := ScrollContainer.new()
var info := VBoxContainer.new()
var info_scroll := ScrollContainer.new()
var toggle := Button.new()
var cards: Array[PanelContainer] = []
var obstacles: Array[Control] = []
signal layout_changed


static func map_keys_available(view: Control) -> bool:
	var focus := view.get_viewport().gui_get_focus_owner()
	return view.is_visible_in_tree() and not (focus is LineEdit or focus is TextEdit) \
		and not Input.is_key_pressed(KEY_CTRL) and not Input.is_key_pressed(KEY_META) and not Input.is_key_pressed(KEY_ALT)


# Screen heights per frame. Keep the same apparent speed across map LODs.
static func map_motion(view: Control, delta: float) -> Vector2:
	if not map_keys_available(view): return Vector2.ZERO
	var axis := Vector2(
		float(Input.is_physical_key_pressed(KEY_D))-float(Input.is_physical_key_pressed(KEY_A)),
		float(Input.is_physical_key_pressed(KEY_S))-float(Input.is_physical_key_pressed(KEY_W)))
	var speed := 1.4 if Input.is_key_pressed(KEY_SHIFT) else .55
	return axis.normalized()*minf(delta,.1)*speed


static func pan_on_plane(camera: Camera3D, offset: Vector2) -> Vector3:
	var motion := camera.basis*Vector3(offset.x,-offset.y,0)*camera.size
	# Slide along the ray to keep the focus altitude stable on long drags.
	return motion-camera.basis.z*(motion.y/camera.basis.z.y)


static func zoom_at_cursor(camera: Camera3D, event: InputEventMouseButton, step: float, limits: Vector2) -> Vector3:
	var previous := camera.size
	var factor := step if event.button_index==MOUSE_BUTTON_WHEEL_UP else 1./step
	camera.size = clampf(previous*factor,limits.x,limits.y)
	# Both orthographic previews keep height. Offset the focus by the actual change in world units per pixel.
	var viewport_size := camera.get_viewport().get_visible_rect().size
	var offset := event.position-viewport_size*.5
	return camera.basis*Vector3(offset.x,-offset.y,0)*((previous-camera.size)/viewport_size.y)


static func style(bg: Color, pad: int, radius: int) -> StyleBoxFlat:
	var box := StyleBoxFlat.new()
	box.bg_color = bg
	box.set_corner_radius_all(radius)
	box.set_content_margin_all(pad)
	return box


static func make_theme(face: Font) -> Theme:
	var skin := Theme.new()
	skin.default_font = face
	skin.default_font_size = 15
	var shades := {"normal":"#45647270","hover":"#567b8ac9","pressed":"#7899a8aa","disabled":"#334e585e"}
	for state in shades:
		var box := style(Color(shades[state]),6,5)
		box.content_margin_left = 9
		box.content_margin_right = 9
		skin.set_stylebox(state,"Button",box)
	skin.set_stylebox("normal","LineEdit",style(Color("#081922bc"),6,4))
	return skin


func _card(content: Control, pad: int) -> PanelContainer:
	var card := PanelContainer.new()
	var bg := style(Color("#102937bc"),pad,9)
	bg.set_border_width_all(1)
	bg.border_color = Color("#badeee34")
	bg.shadow_size = 5
	bg.shadow_color = Color("#07111933")
	card.add_theme_stylebox_override("panel",bg)
	card.mouse_filter = MOUSE_FILTER_STOP
	add_child(card)
	card.add_child(content)
	return card


func setup(panel: VBoxContainer) -> void:
	set_anchors_and_offsets_preset(PRESET_FULL_RECT)
	mouse_filter = MOUSE_FILTER_IGNORE
	var head := _card(header,8)
	head.set_anchors_preset(PRESET_TOP_WIDE)
	obstacles.append(head)
	head.offset_top = EDGE
	head.offset_bottom = TOP-10.
	head.offset_left = EDGE
	head.offset_right = -EDGE
	header.add_theme_constant_override("separation",7)
	toggle.text = "收起面板"
	toggle.toggle_mode = true
	toggle.toggled.connect(_collapse)
	header.add_child(toggle)
	side.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	side.add_child(panel)
	panel.size_flags_horizontal = SIZE_EXPAND_FILL
	var left := _card(side,11)
	left.position = Vector2(EDGE,TOP)
	cards.append(left)
	panel.minimum_size_changed.connect(_fit_side)
	resized.connect(_fit_side)
	var bottom := VBoxContainer.new()
	bottom.add_theme_constant_override("separation",6)
	bottom.add_child(tools)
	bottom.add_child(footer)
	var bar := _card(bottom,10)
	bar.set_anchors_preset(PRESET_BOTTOM_WIDE)
	bar.grow_vertical = GROW_DIRECTION_BEGIN
	bar.offset_left = LEFT+2*EDGE
	bar.offset_right = -RIGHT-2*EDGE
	bar.offset_top = -EDGE
	bar.offset_bottom = -EDGE
	cards.append(bar)
	obstacles.append_array(cards)
	obstacles.append(info_scroll)
	add_child(info_scroll)
	info_scroll.set_anchors_preset(PRESET_TOP_RIGHT)
	info_scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	info_scroll.follow_focus = true
	info_scroll.add_child(info)
	info.size_flags_horizontal = SIZE_EXPAND_FILL
	info.add_theme_constant_override("separation",10)
	info.minimum_size_changed.connect(_fit_info)
	resized.connect(_fit_info)
	_fit_info()
	_fit_side()


func _fit_info() -> void:
	# Leave room for the cache counter. Do not intercept the map below a short card.
	var height := info.get_combined_minimum_size().y
	var available := maxf(0.,size.y-TOP-54.)
	var width := RIGHT
	if height>available: width += info_scroll.get_v_scroll_bar().get_combined_minimum_size().x
	info_scroll.position = Vector2(size.x-width-EDGE,TOP)
	info_scroll.size = Vector2(width,minf(height,available))


func _fit_side() -> void:
	var height: float = side.get_child(0).get_combined_minimum_size().y+22.
	cards[0].size = Vector2(LEFT,minf(height,size.y-TOP-EDGE))


func _collapse(collapsed: bool) -> void:
	toggle.text = "展開面板" if collapsed else "收起面板"
	for card in cards: card.visible = not collapsed
	info_scroll.visible = not collapsed
	info.visible = not collapsed
	layout_changed.emit()


func map_rect() -> Rect2:
	if toggle.button_pressed: return Rect2(0,TOP,size.x,size.y-TOP)
	return Rect2(LEFT+EDGE,TOP,size.x-LEFT-RIGHT-2*EDGE,size.y-TOP-128.)

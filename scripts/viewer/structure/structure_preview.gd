extends ColorRect
const Parks := preload("res://scripts/world/ring/park_plan.gd")
const Volume := preload("res://scripts/world/ring/structure_volume.gd")
const Ring := preload("res://scripts/world/ring/ring_world.gd")
const Plan := preload("res://scripts/world/ring/district_plan.gd")
const Overlay := preload("res://scripts/viewer/structure/district_overlay.gd")
const Net := preload("res://scripts/world/ring/infrastructure.gd")
const Routes := preload("res://scripts/viewer/structure/network_view.gd")
const Slice := preload("res://scripts/viewer/structure/structure_slice.gd")
const GOLD := Color("#f0c58b")
const DIM := Color("#aac6cc")
const Hud := preload("res://scripts/viewer/preview_hud.gd")
const ZOOM_LIMITS := Vector2(160.,9500.)
const MapView := preload("res://scripts/world/map/map_view.gd")
const ATLAS_HEIGHT := MapView.CITY
var nearby := preload("res://scripts/viewer/structure/nearby_decks.gd").new()
const Local := preload("res://scripts/viewer/structure/local_preview.gd")
const Deck := preload("res://scripts/viewer/structure/deck_patch.gd")
var double_press := false
const Walkthrough := preload("res://scripts/viewer/structure/walkthrough.gd")
var walkthrough: Walkthrough
var _opening := false # A walkthrough waits for its streets.
var local_view: Local
var stage := Control.new()
const Slabs := preload("res://scripts/world/view/deck_surface_batch.gd")
var plate_mesh := MeshInstance3D.new()
var facilities := preload("res://scripts/viewer/structure/facility_view.gd").new()
var pressed_facility := ""
var plate_forms: Array[Slabs.Terrace] = []
var deck_boxes: Array[AABB] = []
var deck_keys: Array[Vector3i] = []
const Stream := preload("res://scripts/viewer/structure/city_stream.gd")
var stream := Stream.new()
var trunks := Stream.Trunks.new()
var trunk_box := CheckBox.new()
var evolved_trunks: Stream.Trunks.Batch
var progress := preload("res://scripts/viewer/atlas/atlas_progress.gd").new()
var follow_drag := false
var volume: Volume
var chunk: Ring.Chunk
var hud := Hud.new()
var inset := preload("res://scripts/viewer/atlas/atlas_inset.gd").new()
var city_inset := preload("res://scripts/viewer/structure/city_inset.gd").new()
var overlay := Overlay.new()
var zoning := CheckButton.new()
var zone_panel := VBoxContainer.new()
var zone_mode := OptionButton.new()
var transition_key := VBoxContainer.new()
var frame_panel := VBoxContainer.new()
var zone_buttons: Array[CheckBox] = []
var drag := 0.
var drag_from := Vector2.ZERO
var drag_pivot := Vector3.ZERO
var pressed_crown: Volume.Core
var pressed_deck := Vector3i(-1,-1,-1)
var pressed_offset := Vector2i.ZERO
var drag_button := MOUSE_BUTTON_NONE
var drag_pixel := Vector2.ZERO
var frame_boxes: Array[AABB] = []
var shells: Array[Transform3D] = []
const Buildings := preload("res://scripts/world/ring/city_blocks.gd")
const Blocks := preload("res://scripts/viewer/structure/building_view.gd")
var evolution := CheckButton.new()
var history := preload("res://scripts/viewer/structure/history_view.gd").new()
var buildings := CheckButton.new()
var blocks := Blocks.new()
var city_panel := VBoxContainer.new()
var level_box := OptionButton.new()
var building_buttons: Array[CheckBox] = []
var networks := CheckButton.new()
var routes := Routes.new()
var context_mat := ShaderMaterial.new()
var services := VBoxContainer.new()
var layer_buttons: Array[Button] = []
var service := 0
var net_stats := Label.new()
var example: Button
var cache := {}
var camera := Camera3D.new()
var viewport3d := SubViewport.new()
var canvas := SubViewportContainer.new()
var frame := MultiMeshInstance3D.new()
var seam := preload("res://scripts/viewer/structure/ring_wall.gd").new()
var surface := MeshInstance3D.new()
var margin: Dictionary[Vector2i,float] = {}
var ground := CheckBox.new()
var floors := OptionButton.new()
var ghost := ShaderMaterial.new()
var navigation := preload("res://scripts/viewer/site_navigation.gd").new()
var ruler := preload("res://scripts/viewer/preview_ruler.gd").new()
var compass := preload("res://scripts/viewer/ring_compass.gd").new()
var pockets := MultiMeshInstance3D.new()
var void_mat := ShaderMaterial.new()
var highlight := CheckBox.new()
var mat := ShaderMaterial.new()
var slice := Slice.new()
var modes: Array[Button] = []
var kind_buttons: Array[CheckBox] = []
var density := CheckBox.new()
var axis_box := OptionButton.new()
var slider := HSlider.new()
var coord := Label.new()
var stats := Label.new()
var title := Label.new()
var help := Label.new()
var where := Label.new()
var mode := 0
var axis := Vector3.AXIS_Z
var yaw := -.55
var tilt := .53
var pan := Vector3.ZERO
signal closed
signal zoom_back(event: InputEventMouseButton)


func setup(host, world: Ring, x: int, z: int, automatic: bool, entry: Stream.Entry = null) -> void:
	set_anchors_and_offsets_preset(PRESET_FULL_RECT)
	color = Color("#142a35")
	var panel := VBoxContainer.new()
	add_child(stage)
	stage.set_anchors_and_offsets_preset(PRESET_FULL_RECT)
	add_child(hud)
	hud.setup(panel)
	var header := hud.header
	var heading: Label = host._text(header,"  都市與巨構   ",21,GOLD)
	header.move_child(heading,0)
	zoning.text = "都市分區"
	zoning.button_pressed = true
	zoning.toggled.connect(_toggle_zoning)
	header.add_child(zoning)
	networks.text = "交通管網"
	networks.toggled.connect(_toggle_networks)
	header.add_child(networks)
	buildings.text = "建築群"
	buildings.toggled.connect(_toggle_buildings)
	header.add_child(buildings)
	evolution.text = "歷史演化"
	evolution.toggled.connect(_toggle_history)
	header.add_child(evolution)
	title.size_flags_horizontal = SIZE_EXPAND_FILL
	title.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	title.modulate = DIM
	title.clip_text = true
	header.add_child(title)
	header.move_child(hud.toggle,-1)
	var back: Button = host._button(header,"返回環帶   Esc",closed.emit)
	back.tooltip_text = "向下滾動可逐漸退回地形，Esc 直接返回。"
	panel.add_theme_constant_override("separation",6)
	host._text(panel,"觀察模式",16,GOLD)
	for option in ["立體結構","立體剖切","垂直切片"]:
		modes.append(host._button(panel,option,_mode.bind(modes.size())))
	panel.add_child(HSeparator.new())
	panel.add_child(history)
	history.hide()
	history.changed.connect(_refresh_history)
	history.focused.connect(_focus_history)
	slice.history = history
	panel.add_child(services)
	services.hide()
	host._text(services,"交通與基礎設施",16,GOLD)
	for i in Routes.LABELS.size():
		var button := host._button(services,Routes.LABELS[i],_service.bind(i)) as Button
		layer_buttons.append(button)
	var actions := HBoxContainer.new()
	services.add_child(actions)
	example = host._button(actions,"示範追蹤",_example)
	example.size_flags_horizontal = SIZE_EXPAND_FILL
	host._button(actions,"清除",routes.clear_path).size_flags_horizontal = SIZE_EXPAND_FILL
	panel.add_child(city_panel)
	city_panel.hide()
	host._text(city_panel,"建築用途    /    一般建築棟數",16,GOLD)
	city_panel.add_child(level_box)
	level_box.item_selected.connect(_level)
	var uses := GridContainer.new()
	uses.columns = 2
	city_panel.add_child(uses)
	for i in Blocks.NAMES.size():
		var button := CheckBox.new()
		button.add_theme_font_size_override("font_size",14)
		button.button_pressed = true
		button.modulate = Blocks.COLORS[i]
		button.toggled.connect(_filter_buildings.bind(i))
		building_buttons.append(button)
		uses.add_child(button)
	host._text(city_panel,"淺灰線    道路與出入口",15,DIM)
	panel.add_child(zone_panel)
	panel.add_child(frame_panel)
	frame_panel.hide()
	host._text(zone_panel,"都市機能   /   256 m 格數",16,GOLD)
	for option in ["主要用途","混合用途","過渡強度"]: zone_mode.add_item(option)
	zone_mode.item_selected.connect(_change_zone_mode)
	zone_panel.add_child(zone_mode)
	zone_panel.add_child(transition_key)
	var ramp := GradientTexture1D.new()
	ramp.gradient = Gradient.new()
	ramp.gradient.offsets = PackedFloat32Array([0.,.5,1.])
	ramp.gradient.colors = PackedColorArray(Overlay.RAMP)
	var strip := TextureRect.new()
	strip.texture = ramp
	strip.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	strip.custom_minimum_size.y = 7.
	transition_key.add_child(strip)
	host._text(transition_key,"單一 0%     次要占比     66%",14,DIM)
	transition_key.hide()
	var legend := GridContainer.new()
	legend.columns = 2
	zone_panel.add_child(legend)
	for i in Overlay.NAMES.size():
		var btn := CheckBox.new()
		btn.button_pressed = true
		btn.add_theme_font_size_override("font_size",14)
		btn.tooltip_text = Overlay.NAMES[i]+"　依主要用途篩選"
		btn.modulate = Overlay.COLORS[i]
		btn.toggled.connect(_filter_zone.bind(i))
		legend.add_child(btn)
		zone_buttons.append(btn)
	host._text(frame_panel,"結構圖層",16,GOLD)
	var keys := GridContainer.new()
	keys.columns = 2
	frame_panel.add_child(keys)
	for i in Slice.KINDS.size():
		var btn := CheckBox.new()
		btn.text = Slice.KINDS[i]
		btn.button_pressed = true
		btn.modulate = Slice.TINT[i]
		btn.toggled.connect(_visibility)
		keys.add_child(btn)
		kind_buttons.append(btn)
	highlight.text = "大空腔與井道"
	highlight.toggled.connect(_highlight)
	frame_panel.add_child(highlight)
	density.text = "切片覆蓋率色帶"
	density.toggled.connect(func(_on): _mode(2))
	frame_panel.add_child(density)
	panel.add_child(HSeparator.new())
	stats.add_theme_font_size_override("font_size",15)
	stats.modulate = DIM
	panel.add_child(stats)
	net_stats.add_theme_font_size_override("font_size",15)
	net_stats.modulate = DIM
	panel.add_child(net_stats)
	net_stats.hide()
	var right := hud.footer
	var bar := hud.tools
	axis_box.add_item("X–Y  沿環剖面")
	axis_box.add_item("Z–Y  橫向剖面")
	axis_box.item_selected.connect(_axis)
	bar.add_child(axis_box)
	ground.text = "地形"
	ground.button_pressed = true
	ground.toggled.connect(_backdrop)
	bar.add_child(ground)
	trunk_box.text = "公路與大橋"
	trunk_box.tooltip_text = "橘黃色為高架公路，青色為運行中的高鐵，褐色為停駛的高鐵，紫紅為跨巨構大橋。被樓板擋住時會透出來。"
	trunk_box.button_pressed = true
	trunk_box.toggled.connect(func(_on): _build_trunks(); _update_cut())
	bar.add_child(trunk_box)
	for option in ["一般樓層","半透明樓層","隱藏樓層"]: floors.add_item(option)
	floors.item_selected.connect(_backdrop)
	bar.add_child(floors)
	slider.min_value = 0
	slider.max_value = Volume.SPAN-1
	slider.step = 1
	slider.value = Volume.HALF
	slider.size_flags_vertical = SIZE_SHRINK_CENTER
	slider.size_flags_horizontal = SIZE_EXPAND_FILL
	slider.value_changed.connect(_slide)
	bar.add_child(slider)
	coord.custom_minimum_size.x = 105
	coord.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	bar.add_child(coord)
	host._button(bar,"重置鏡頭",_reset)
	stage.add_child(canvas)
	canvas.set_anchors_and_offsets_preset(PRESET_FULL_RECT)
	canvas.stretch = true
	canvas.add_child(viewport3d)
	canvas.clip_contents = true
	canvas.add_child(ruler)
	canvas.add_child(progress)
	hud.info.add_child(compass)
	hud.info.add_child(inset)
	hud.info.add_child(city_inset)
	city_inset.hide()
	inset.setup(host.grid,host.terrain.mesh,host.ramp_for(0),host.relief)
	viewport3d.own_world_3d = true
	var env := Environment.new()
	env.background_mode = Environment.BG_COLOR
	env.background_color = Color("#0d1e2a")
	camera.environment = env
	camera.projection = Camera3D.PROJECTION_ORTHOGONAL
	camera.far = 30000.
	viewport3d.add_child(camera)
	viewport3d.add_child(stream)
	viewport3d.add_child(nearby)
	nearby.setup(self,panel)
	viewport3d.add_child(surface)
	viewport3d.add_child(seam)
	viewport3d.add_child(frame)
	viewport3d.add_child(trunks)
	slice.trunks = trunks
	trunks.paint(mat)
	frame.add_child(plate_mesh)
	frame.add_child(facilities)
	slice.facilities = facilities
	viewport3d.add_child(routes)
	routes.hide()
	routes.inspected.connect(_on_trace)
	slice.routes = routes
	viewport3d.add_child(blocks)
	blocks.hide()
	slice.blocks = blocks
	viewport3d.add_child(pockets)
	void_mat.shader = preload("res://shaders/viewer/structure_void.gdshader")
	pockets.material_override = void_mat
	pockets.hide()
	ghost.shader = preload("res://shaders/viewer/structure_ghost.gdshader")
	context_mat.shader = preload("res://shaders/viewer/network_context.gdshader")
	mat.shader = preload("res://shaders/viewer/structure_frame.gdshader")
	frame.material_override = mat
	plate_mesh.material_override = mat
	facilities.paint(mat)
	canvas.gui_input.connect(_interact)
	canvas.visibility_changed.connect(_end_drag)
	get_window().focus_exited.connect(_end_drag)
	nearby.outline.draw.connect(_draw_grip)
	slice.overlay = overlay
	stage.add_child(slice)
	slice.gui_input.connect(_slice_input)
	slice.set_anchors_and_offsets_preset(PRESET_FULL_RECT)
	stage.add_child(navigation)
	navigation.requested.connect(_move)
	ruler.obstacles.append_array(hud.obstacles)
	for arrow in navigation.arrows.values(): ruler.obstacles.append(arrow)
	progress.obstacles = ruler.obstacles.duplicate()
	hud.layout_changed.connect(_guide_area)
	hud.resized.connect(_guide_area)
	_guide_area()
	slice.readout.connect(_readout)
	right.add_child(where)
	where.modulate = GOLD
	where.clip_text = true
	where.custom_minimum_size.y = 24
	right.add_child(help)
	help.modulate = DIM
	help.add_theme_font_size_override("font_size",15)
	_load_site(world,x,z,automatic,false,entry)
	_mode(0)


func _load_site(world: Ring, x: int, z: int, automatic: bool, navigating := false,
		entry: Stream.Entry = null, crossing := Vector2i.ZERO) -> void:
	var continuing := crossing!=Vector2i.ZERO
	var prior_level := nearby.selected
	if not continuing:
		follow_drag = false
		_end_drag()
	# A background detail job can still be reading the previous city's graphs.
	cache = {}
	evolved_trunks = null
	chunk = Ring.Chunk.new(world.world_seed,x,z,Volume.SPAN)
	if not entry:
		entry = Stream.Entry.new()
		entry.volume = Volume.new(world,chunk.center_x(),chunk.center_z())
		entry.margin = Overlay.Terrain.sample_corners(entry.volume)
		entry.landform = Overlay.Terrain.new(entry.volume,entry.margin)
		entry.plan = Plan.new(entry.volume)
	if continuing:
		# XZ are tile-local metres. Y is absolute but pan.y is relative
		# to this volume's vertical centre, which can differ at each seam.
		var offset := Vector3(crossing.x,0,crossing.y)*Volume.SPAN
		pan -= offset
		pan.y += (volume.bottom+volume.top-entry.volume.bottom-entry.volume.top)*.5
		if drag_button!=MOUSE_BUTTON_NONE: drag_pivot -= offset
	volume = entry.volume
	margin = entry.margin
	overlay.landform = entry.landform
	overlay.plan = entry.plan
	stream.display(entry)
	seam.update_wall(volume,overlay.landform,Rect2(0,0,Volume.SPAN,Volume.SPAN))
	blocks.data = null
	history.data = null
	if evolution.button_pressed: _load_history()
	if buildings.button_pressed: _load_blocks()
	for i in zone_buttons.size():
		zone_buttons[i].text = "%s %d"%[Overlay.SHORT[i],overlay.plan.use_counts[i]]
	title.text = "種子 %s  ·  X %.3f  Z %.3f km  ·  %s"%[
		Ring.caption(world.world_seed),volume.x*.001,volume.z*.001,"自動選點" if automatic else "指定位置"]
	if seam.visible: title.text = "±X 隔牆   ·   X %.3f   Z %.3f km"%[volume.x*.001,volume.z*.001]
	stats.text = "範圍    4,096 × 4,096 m\n覆蓋    %.1f %%  /  %d 格\n樓板    %d 片    支撐    %d\n井道    %d 格    大空腔    %d"%[
		100.*volume.covered_count/volume.bays.size(),volume.bays.size(),volume.deck_count,volume.pier_count,volume.shaft_count,volume.cavity_count]
	mat.set_shader_parameter("min_y",volume.bottom)
	mat.set_shader_parameter("range_m",volume.top-volume.bottom)
	_build_surface()
	_build_frame()
	_build_voids()
	if networks.button_pressed: _service(service)
	if navigating: _orbit()
	else: _reset()
	_update_cut()
	if continuing and prior_level!=nearby.NONE: _restore_floor(prior_level.y)


func _toggle_networks(on: bool) -> void:
	if on:
		buildings.set_pressed_no_signal(false)
		evolution.set_pressed_no_signal(false)
	_layers()


func _toggle_buildings(on: bool) -> void:
	if on:
		networks.set_pressed_no_signal(false)
		evolution.set_pressed_no_signal(false)
	_layers()


func _toggle_history(on: bool) -> void:
	if on:
		networks.set_pressed_no_signal(false)
		buildings.set_pressed_no_signal(false)
	_layers()


func _load_history() -> void:
	_ensure_city()
	history.load_city(blocks.data,cache)


func _refresh_history() -> void:
	_build_frame()
	_update_cut()


func _focus_history(p: Vector3i) -> void:
	floors.select(0)
	_backdrop()
	slider.set_value_no_signal((p[axis]+.5)*Volume.BAY)
	_mode(2)


func _layers() -> void:
	var on := networks.button_pressed
	var city := buildings.button_pressed
	history.visible = evolution.button_pressed
	if history.visible: _load_history()
	zoning.disabled = city or history.visible
	zoning.text = "分區底圖" if on else "都市分區"
	zone_panel.visible = not history.visible and not city and not on and overlay.enabled
	frame_panel.visible = not history.visible and not city and not on and not overlay.enabled
	services.visible = on
	net_stats.visible = on
	stats.visible = not history.visible and not city and not on
	routes.visible = on
	city_panel.visible = city
	inset.visible = not city
	city_inset.visible = city
	blocks.visible = city
	pockets.visible = not history.visible and not city and not on and highlight.button_pressed and not overlay.enabled
	slice.highlight = pockets.visible
	mat.set_shader_parameter("dim",pockets.visible)
	if on: _service(service)
	if city: _load_blocks()
	_backdrop()
	_build_frame()
	_build_surface()
	_mode(mode)


func _ensure_city() -> void:
	if blocks.data and blocks.data.plan==overlay.plan: return
	for i in 4:
		if not cache.has(i): cache[i] = Net.new(overlay.plan,i)
	blocks.data = Buildings.new(overlay.plan,cache)


func _load_blocks() -> void:
	_ensure_city()
	if not blocks.data.levels.has(blocks.level): blocks.level = -1
	level_box.clear()
	level_box.add_item("全部樓層")
	for y in blocks.data.levels: level_box.add_item("樓面    Y %d m"%y)
	level_box.select(blocks.data.levels.find(blocks.level)+1)
	level_box.disabled = blocks.data.levels.is_empty()
	if mode==0 and slider.value==Volume.HALF: slider.set_value_no_signal(Volume.HALF+64.)
	_refresh_blocks()


func _level(index: int) -> void:
	blocks.level = -1 if index==0 else blocks.data.levels[index-1]
	_build_frame()
	_refresh_blocks()


func _filter_buildings(on: bool, kind: int) -> void:
	blocks.shown[kind] = on
	nearby.clear_cells()
	_build_facilities()
	_refresh_blocks()


func _refresh_blocks() -> void:
	blocks.rebuild()
	city_inset.populate(blocks.data,blocks.level,null,blocks.shown)
	var counts := PackedInt32Array()
	counts.resize(Blocks.NAMES.size())
	for site in blocks.data.sites:
		if blocks.level==-1 or site.key.y==blocks.level: counts[site.kind] += 1
	for i in counts.size():
		building_buttons[i].text = "%s    %d"%[Blocks.NAMES[i],counts[i]]
	_update_cut()


func _service(id: int) -> void:
	service = id
	if not cache.has(id): cache[id] = Net.new(overlay.plan,id)
	var graph: Net = cache[id]
	routes.display(graph)
	for j in layer_buttons.size():
		var btn := layer_buttons[j]
		btn.text = ("●   " if j==id else "")+Routes.LABELS[j]
		btn.modulate = Routes.COLORS[j] if j==id else DIM
	var disconnected := graph.adjacency.size()-graph.toward.size()-graph.external.size()
	net_stats.text = "%s  %d    節點  %d\n路段  %d    跨層  %d\n接點  %d    區內接通  %d\n待確認  %d    未通  %d"%[
		Routes.FACILITIES[id],graph.sources.size(),graph.adjacency.size(),graph.edges.size(),
		graph.vertical,graph.ports.size(),graph.toward.size(),graph.external.size(),disconnected]
	example.disabled = graph.sources.is_empty()
	_update_cut()


func _example() -> void:
	_mode(0)
	_reset()
	routes.example()


func _on_trace(info: String) -> void:
	_readout(info)
	slice.queue_redraw()


func _toggle_zoning(enabled: bool) -> void:
	overlay.enabled = enabled
	if networks.button_pressed:
		_backdrop()
		_build_frame()
		_update_cut()
		return
	zone_panel.visible = enabled
	frame_panel.visible = not enabled
	_highlight(highlight.button_pressed)
	_build_frame()
	_build_surface()


func _change_zone_mode(id: int) -> void:
	overlay.mode = id as Overlay.Mode
	transition_key.visible = id==Overlay.Mode.TRANSITION
	_build_surface()
	_build_frame(true)
	_update_cut()
	if nearby.selected!=nearby.NONE and overlay.plan.parcels.has(nearby.selected):
		_readout(overlay.describe(overlay.plan.parcels[nearby.selected]))


func _filter_zone(on: bool, kind: int) -> void:
	overlay.shown[kind] = on
	_build_frame()
	if kind==Plan.NATURE: _build_surface()
	_update_cut()


func _backdrop(_value = null) -> void:
	surface.visible = ground.button_pressed
	frame.visible = floors.selected!=2 and (not networks.button_pressed or overlay.enabled)
	frame.material_override = context_mat if networks.button_pressed else (ghost if floors.selected==1 else mat)
	plate_mesh.material_override = frame.material_override
	facilities.paint(frame.material_override)
	trunks.paint(ghost if networks.button_pressed or floors.selected==1 else mat)
	if _value is bool: _build_facilities()
	context_mat.set_shader_parameter("opacity",.035 if floors.selected==1 else .085)
	slice.show_ground = surface.visible
	slice.show_frame = frame.visible
	slice.ghost = floors.selected==1
	_update_cut()


func _build_surface() -> void:
	var zones := overlay.enabled and not history.visible and not networks.button_pressed and not blocks.visible
	var entry := stream.lookup(Vector2i.ZERO)
	surface.mesh = entry.surface(zones and overlay.shown[Plan.NATURE] and overlay.mode!=Overlay.Mode.TRANSITION)
	surface.material_override = entry.material


func _core_shell(post: Volume.Core, fallen: Dictionary, level: int, inks: PackedColorArray) -> void:
	var shell := Slice.Supports.new()
	var ramp: Volume.Ramp = blocks.data.ramps.get(post.cell) if blocks.data else null
	var stops: Array[Vector3i] = []
	if ramp: stops = ramp.active(blocks.data,fallen)
	shell.core(post,fallen,ramp,stops)
	var low := level-20.
	var include_crown := level==-1 or level==post.stops[-1]
	var high := post.box.end.y if include_crown else level+16.
	for part in shell.parts:
		var t := part.t
		if t.origin.y>post.stops[-1] and include_crown:
			# Keep the upper frame intact, including inclined lattice beams.
			slice.crowns.append(t)
		if level!=-1 and (not include_crown or t.origin.y<=level):
			var bottom := maxf(low,t.origin.y-t.basis.y.y*.5)
			var top := minf(high,t.origin.y+t.basis.y.y*.5)
			if top<=bottom: continue
			t.origin.y = (bottom+top)*.5
			t.basis.y.y = top-bottom
		shells.append(t)
		inks.append(Color(part.ink))
	if stops.is_empty() or not (blocks.visible or history.visible): return
	# Use the live centreline and its junctions. Batch them with the shells
	# once on a layer change, so a camera drag needs no new ramp geometry.
	for run in ramp.runs(stops,true):
		for i in range(1,run.size()):
			var a := run[i-1]
			var b := run[i]
			if level!=-1 and (maxf(a.y,b.y)<low or minf(a.y,b.y)>high): continue
			var along := b-a
			var span := Basis.looking_at(along,Vector3.UP).scaled_local(Vector3(Volume.Ramp.HALF*2.,2.4,along.length()+1.5))
			var t := Transform3D(span,(a+b)*.5-Vector3.UP*1.2)
			shells.append(t)
			inks.append(Slice.RAMP)
			slice.ramps.append(t)


func _build_facilities() -> void:
	if networks.button_pressed or (history.visible and history.channel.selected!=history.CITY) \
			or not (overlay.enabled or blocks.visible or history.visible):
		facilities.clear()
		return
	var mask := Stream.ALL_ZONES
	if not blocks.visible and not history.visible:
		for i in overlay.shown.size():
			if not overlay.shown[i]: mask &= ~(1<<i)
	var city := blocks.data if blocks.visible or history.visible or nearby.context_enabled else null
	var past := history.data if history.visible and history.after else null
	var filters: Array[bool] = []
	if blocks.visible: filters = blocks.shown
	facilities.rebuild(overlay.plan,mask,city,past,blocks.level if blocks.visible else -1,filters,ground.button_pressed)


# Broken spans and stranded trains only appear after the evolution.
func _build_trunks() -> void:
	trunks.visible = trunk_box.button_pressed
	if not trunks.visible: return
	var level := blocks.level if blocks.visible else -1
	if history.visible and history.after:
		if not evolved_trunks: evolved_trunks = Stream.Trunks.collect(volume,true)
		trunks.rebuild(evolved_trunks,level)
		return
	var entry := stream.lookup(Vector2i.ZERO)
	if not entry.trunks: entry.trunks = Stream.Trunks.collect(volume,false)
	trunks.rebuild(entry.trunks,level)


func _build_frame(palette_only := false) -> void:
	_build_trunks()
	if not palette_only: nearby.clear_cells()
	_build_facilities()
	deck_boxes.clear()
	deck_keys.clear()
	plate_mesh.mesh = null
	plate_forms.clear()
	var batch := Slabs.new()
	var isolated := blocks.visible and blocks.level!=-1
	slice.cores.clear()
	slice.crowns.clear()
	slice.ramps.clear()
	frame_boxes.clear()
	shells.clear()
	var inks := PackedColorArray()
	var show_cores := kind_buttons[Slice.CORE].button_pressed and not networks.button_pressed
	if blocks.visible: show_cores = true
	if history.visible: show_cores = history.channel.selected==history.CITY
	if show_cores:
		var present := history.visible and history.after
		var fallen: Dictionary = history.data.fallen if present else {}
		for post: Volume.Core in volume.cores.values():
			if isolated and not post.stops.has(blocks.level): continue
			slice.cores.append(post)
			_core_shell(post,fallen,blocks.level if isolated else -1,inks)
	if history.visible:
		frame.multimesh = history.rebuild(shells,batch,inks)
		plate_mesh.mesh = batch.build()
		return
	if volume.pieces.is_empty():
		frame.multimesh = null
		return
	var mesh := MultiMesh.new()
	mesh.transform_format = MultiMesh.TRANSFORM_3D
	mesh.use_colors = true
	mesh.use_custom_data = true
	mesh.mesh = BoxMesh.new()
	mesh.instance_count = volume.pieces.size()+shells.size()
	var count := 0
	for part in volume.pieces:
		var box := part.box
		var tint: Color = Slice.TINT[part.kind]
		if blocks.visible:
			if blocks.level!=-1 and (part.kind!=Volume.DECK or box.end.y!=blocks.level): continue
			tint = Color("#405966") if part.kind==Volume.DECK else Color("#4f6978")
		elif overlay.enabled:
			tint = Overlay.FRAME
			if part.kind==Volume.DECK:
				var lot := overlay.plan.on_deck(box)
				if not networks.button_pressed and not overlay.shown[lot.primary]: continue
				tint = Overlay.tint(lot,overlay.mode)
				if not nearby.context_enabled and not lot.automatic: box = overlay.band_box(box)
			elif networks.button_pressed or part.kind==Volume.GIRDER:
				continue
		elif not kind_buttons[part.kind].button_pressed: continue
		if part.kind==Volume.DECK:
			deck_boxes.append(box)
			deck_keys.append(Vector3i(roundi(box.position.x/Volume.BAY),roundi(part.box.end.y),roundi(box.position.z/Volume.BAY)))
		if blocks.visible and part.kind==Volume.DECK:
			var form := Slabs.Terrace.new(blocks.data,deck_keys[-1],null,false)
			plate_forms.append(form)
			batch.append(form,tint)
			continue
		if part.kind==Volume.DECK and volume.has_cutout(deck_keys[-1]):
			batch.append_plate(volume.deck_outline(deck_keys[-1]),box,tint)
			continue
		if part.kind!=Volume.DECK: frame_boxes.append(box)
		mesh.set_instance_transform(count,Transform3D(Basis.from_scale(box.size),box.get_center()))
		mesh.set_instance_color(count,tint)
		mesh.set_instance_custom_data(count,Color(part.kind,box.position.x,box.position.z,Overlay.BAND))
		count += 1
	Slice.HistoryView.append_cores(mesh,count,shells,inks)
	plate_mesh.mesh = batch.build()
	frame.multimesh = mesh


func _build_voids() -> void:
	if volume.voids.is_empty():
		pockets.multimesh = null
		return
	var mesh := MultiMesh.new()
	mesh.transform_format = MultiMesh.TRANSFORM_3D
	mesh.use_colors = true
	mesh.use_custom_data = true
	mesh.mesh = BoxMesh.new()
	mesh.instance_count = volume.voids.size()
	for i in volume.voids.size():
		var part := volume.voids[i]
		var box := part.box
		mesh.set_instance_transform(i,Transform3D(Basis.from_scale(box.size),box.get_center()))
		mesh.set_instance_color(i,Color("#76dcfb") if part.kind==Volume.SHAFT else Color("#94f9ba"))
		mesh.set_instance_custom_data(i,Color(0,box.position.x,box.position.z,1.))
	pockets.multimesh = mesh


func _highlight(checked: bool) -> void:
	var on := checked and not overlay.enabled
	pockets.visible = on
	slice.highlight = on
	mat.set_shader_parameter("dim",on)
	_mode(mode)


func _visibility(_enabled: bool) -> void:
	_build_frame()
	_update_cut()


func _move(direction: Vector2i) -> void:
	var next := chunk.neighbour(direction)
	if next: _load_site(volume.data,next.center_x(),next.center_z(),false,true,stream.lookup(direction))


func _mode(id: int) -> void:
	mode = id
	if mode!=0: follow_drag = false
	if mode!=0: progress.hide()
	stream.visible = mode==0
	modes[0].text = "立體分區" if overlay.enabled else "立體結構"
	canvas.visible = id!=2
	slice.visible = id==2
	for i in modes.size(): modes[i].modulate = GOLD if id==i else DIM
	mat.set_shader_parameter("cut",mode==1)
	void_mat.set_shader_parameter("cut",mode==1)
	if mode==2:
		help.text = "雙擊聚焦樓板   ·   青色為空腔，藍色為井道。"
		if density.button_pressed: help.text = "覆蓋率  0 深藍（工程開孔或範圍外）   →   0.50 青綠（宏觀邊緣）   →   1 金黃（完整樓板）"
	else:
		help.text = "WASD 或左拖平移  ·  右拖旋轉  ·  點選樓板或柱頂  ·  Q 下層 / E 上層  ·  Shift＋滾輪換層"
		# Floor stepping needs the full volume, see nearby.can_pick().
		if mode==1: help.text = ("點選樓板或柱頂" if overlay.enabled else "點選柱頂")+"  ·  雙擊聚焦樓板  ·  WASD 或左拖平移  ·  右拖旋轉  ·  滑桿調整切面"
	if history.visible:
		modes[0].text = "立體演化"
		help.text = "移入樓板查詢   ·   雙擊聚焦樓板" if mode==2 else "WASD 平移  ·  點選樓板查看歷史  ·  雙擊聚焦  ·  "+("滑桿調整切面" if mode==1 else "Q / E 換層")
	elif blocks.visible:
		modes[0].text = "立體建築群"
		help.text = "雙擊聚焦建築   ·   滑桿調整切面" if mode==2 else "WASD 或左拖平移  ·  右拖旋轉  ·  點選建築  ·  "+("滑桿調整切面" if mode==1 else "Q / E 或 Shift＋滾輪換層")
	elif networks.button_pressed:
		modes[0].text = "立體路線"
		help.text = "點選節點追蹤    ·    白色為設施，紫色為跨區接點或待確認，紅色未通，粉色為追蹤路線"
		if mode==2: help.text = "投影切面所在的 256 m 帶寬    ·    空心圈表示穿越切面    ·    點選節點追蹤"
	elif overlay.enabled:
		if mode==2: help.text = "雙擊聚焦樓板   ·   移動滑桿剖切"
	elif highlight.button_pressed:
		help.text = "淺綠框為淨高至少 300 m 的大空腔，淺藍框為通天井道。"
	_update_cut()


func _axis(id: int) -> void:
	axis = Vector3.AXIS_Z if id==0 else Vector3.AXIS_X
	if mode==0: _mode(1)
	_reset()
	_update_cut()


func _slide(_v: float) -> void:
	if mode==0: _mode(1)
	else: _update_cut()


func _guide_area() -> void:
	navigation.area = hud.map_rect()
	slice.area = hud.map_rect()
	navigation._layout()
	ruler.queue_redraw()
	slice.queue_redraw()


func _align_guides() -> void:
	var level := blocks.level if blocks.visible else -1
	if blocks.visible:
		inset.update_bounds(camera,volume,level,mode,axis,slider.value)
		city_inset.sync(camera,inset.visible_area,inset.cut_line)
	else:
		inset.sync(camera,volume,level,mode,axis,slider.value)
	ruler.structure(camera,volume,level)
	navigation.align_to(camera,volume,pan,axis if mode==2 else -1)


func _update_cut() -> void:
	nearby.follow()
	_align_guides()
	routes.section(mode,axis,slider.value)
	if blocks.visible: blocks.section(mode,axis,slider.value)
	trunks.clip(axis,slider.value+.25 if mode==1 else 1e7,nearby._ceiling)
	ghost.set_shader_parameter("axis",axis)
	ghost.set_shader_parameter("limit",slider.value+.25 if mode==1 else float(Volume.SPAN))
	context_mat.set_shader_parameter("axis",axis)
	context_mat.set_shader_parameter("limit",routes.limit)
	coord.text = "%s +%d m"%["Z" if axis==Vector3.AXIS_Z else "X",slider.value]
	for material in [mat,void_mat]:
		material.set_shader_parameter("axis",axis)
		# Sample just inside the positive cell at shared member boundaries.
		material.set_shader_parameter("offset_m",slider.value+.25)
	if mode==2:
		slice.update_cut(volume,axis,slider.value,density.button_pressed and frame_panel.visible)
		if blocks.visible and blocks.level!=-1:
			slice.hit_parts = slice.hit_parts.filter(func(part): return part.kind==Volume.DECK and part.box.end.y==blocks.level)
		if frame_panel.visible:
			slice.hit_parts = slice.hit_parts.filter(func(part): return kind_buttons[part.kind].button_pressed)
	_readout("")


func _readout(info: String) -> void:
	where.tooltip_text = info
	if history.visible:
		if info!="": where.text = info
		elif volume.deck_count==0: where.text = "本區沒有樓板，可切換至有巨構的區域。"
		elif not frame.visible: where.text = "目前隱藏樓層，選擇一般或半透明樓層可查看演化。"
		elif history.selected!=history.NONE: where.text = history.describe(history.selected)
		else: where.text = "演化後    ·    失修、坍塌與自然回歸" if history.after else "演化前    ·    都市建成，維護仍正常"
	elif blocks.visible:
		if info!="": where.text = info
		elif frame.visible and mode==2 and not facilities.section_kinds.is_empty():
			where.text = "切面    ·    一般建築 %d 棟    ·    %s"%[blocks.section_count,"、".join(facilities.section_kinds)]
		elif frame.visible and mode!=2 and not facilities.kinds.is_empty():
			where.text = "一般建築 %d 棟    ·    %s"%[blocks.selected.size(),"、".join(facilities.kinds)]
		elif blocks.data.sites.is_empty(): where.text = "本區沒有符合臨路與淨空條件的建築用地。"
		elif mode==2: where.text = "切面穿過 %d 棟    ·    移動滑桿查看鄰近建築"%blocks.section_count
		else: where.text = "顯示 %d 棟    ·    本區共 %d 棟    ·    %d 個高程    ·    可選擇單層查看街道配置"%[blocks.selected.size(),blocks.data.sites.size(),blocks.data.levels.size()]
	elif networks.button_pressed and routes.graph:
		if not routes.selection.is_empty(): where.text = routes.selection
		elif routes.graph.adjacency.is_empty(): where.text = "本區沒有符合條件的節點。"
		elif mode==2:
			var start := floori(slider.value/Volume.BAY)*Volume.BAY
			where.text = "%s +%d 至 +%d m    ·    %s    ·    %s"%["Z" if axis==2 else "X",start,start+Volume.BAY,Routes.LABELS[service],info]
		else: where.text = "%s    ·    接通判定只計入本區內的%s。"%[Routes.LABELS[service],Routes.FACILITIES[service]]
	elif info!="":
		where.text = info
	elif zone_panel.visible and volume.deck_count>0 and overlay.mode!=Overlay.Mode.PRIMARY:
		where.text = "依前三種用途比例混色  ·  選取樓板查看占比，勾選依主要用途篩選" if overlay.mode==Overlay.Mode.MIXED else "次要用途合計占比越高越偏黃，深藍代表用途集中  ·  選取樓板查看占比"
	elif overlay.enabled and volume.deck_count==0:
		where.text = "本區無樓板，露天地表保留為自然區。" if not overlay.plan.land.is_empty() else "本區為水域，沒有都市分區。"
	elif overlay.enabled and mode==0:
		where.text = "自然區含 %d 格露天地表    ·    關閉上方「都市分區」可檢查柱梁與空腔"%overlay.plan.land.size()
	elif volume.deck_count==0:
		where.text = "本區沒有樓板。可回環帶圖點選巨構潛勢較高的陸地。"
	elif mode==0:
		where.text = "基準層距 144–224 m    ·    邊界支柱也承接相鄰區域的樓板"
	else:
		var at := slider.value-Volume.HALF
		where.text = "切面位置    "+("Z  %.3f km"%((volume.z+at)*.001) if axis==Vector3.AXIS_Z else "X  %.3f km"%(Ring.along(volume.x+int(at))*.001))


func focus_at_cursor(cursor: Vector2, heading: float, pitch: float, x: int, z: int, elevation: float) -> void:
	# The view snaps to the containing tile. Keep the exact picked point under the pointer, even across X=0.
	var dx := posmod(x-volume.x+(Ring.LENGTH>>1),Ring.LENGTH)-(Ring.LENGTH>>1)
	var point := Vector3(Volume.HALF+dx,elevation,Volume.HALF+z-volume.z)
	if get_parent().timeline and is_nan(elevation):
		var cell := Vector2i(point.x/Volume.BAY,point.z/Volume.BAY).clampi(0,Volume.SIDE-1)
		var floors_here := volume.cell_at(cell.x,cell.y).floors
		if not floors_here.is_empty(): point.y = floors_here[-1]
	if is_nan(point.y): point.y = overlay.landform.height(point.x,point.z)
	yaw = heading
	tilt = pitch
	_orbit()
	pan += point-camera.project_position(cursor,12000.)
	_orbit()


func _reset() -> void:
	follow_drag = false
	_end_drag()
	pan = Vector3.ZERO
	yaw = -.55 if axis==Vector3.AXIS_Z else 1.04
	tilt = .53
	camera.size = maxf(6700.,volume.top-volume.bottom+2500.)
	_orbit()


func _orbit() -> void:
	camera.rotation = Vector3(-tilt,yaw,0)
	var base := Vector3(Volume.HALF,(volume.bottom+volume.top)*.5,Volume.HALF)
	if drag_button!=MOUSE_BUTTON_NONE:
		# Orthographic projection: pin the hit to the press pixel (orbit)
		# or to the current pixel (pan), independently of motion batching.
		var viewport_size := Vector2(viewport3d.size)
		var previous_y := pan.y
		pan = drag_pivot-base-MapView.camera_offset(camera.basis,drag_pixel,viewport_size,camera.size)
		if drag_button==MOUSE_BUTTON_LEFT and mode==0:
			# Keep the same projection without drifting above/below the city.
			pan = MapView.on_plane(pan,camera.basis,previous_y)
			pan.z = clampf(pan.z,-Ring.HALF-volume.z,Ring.HALF-volume.z)
		nearby.outline.queue_redraw()
	var focus := base+pan
	camera.position = focus+camera.basis.z*12000.
	nearby.follow()
	compass.orient(camera)
	_align_guides()
	compass.locate("鏡頭焦點",Ring.along(volume.x+roundi(pan.x)),focus.y,volume.z+roundi(pan.z))


func _restore_floor(elevation: int) -> void:
	if not nearby.enabled: return
	nearby._index()
	var best := INF
	var key := nearby.NONE
	var center := Vector2(viewport3d.size)*.5
	for candidate: Vector3i in nearby._plates:
		if candidate.y!=elevation: continue
		var pixel := camera.unproject_position(nearby._center(candidate))
		if not Rect2(Vector2.ZERO,Vector2(viewport3d.size)).has_point(pixel): continue
		if pixel.distance_squared_to(center)<best:
			key = candidate
			best = pixel.distance_squared_to(center)
	if key!=nearby.NONE: nearby._lock(key)


func pan_by(motion: Vector2) -> void:
	if mode==0:
		pan += Hud.pan_on_plane(camera,motion)
		pan.z = clampf(pan.z,-Ring.HALF-volume.z,Ring.HALF-volume.z)
		follow_drag = true
	else:
		pan += camera.basis*Vector3(motion.x,-motion.y,0)*camera.size
	_orbit()


func step_floor(direction: int) -> bool:
	if nearby.step_height(direction): return true
	# The building overview also has a whole-district floor selector.
	if not blocks.visible or level_box.disabled: return false
	var index := clampi(level_box.selected+direction,0,level_box.item_count-1)
	if level_box.selected==0 and direction<0: index = level_box.item_count-1
	level_box.select(index)
	_level(index)
	return true


func _cross_boundary() -> void:
	var dir := Vector2i(floori(pan.x/Volume.SPAN+.5),floori(pan.z/Volume.SPAN+.5)).clampi(-1,1)
	if not chunk.neighbour(Vector2i(0,dir.y)): dir.y = 0
	if dir==Vector2i.ZERO:
		follow_drag = false
		return
	var entry := stream.lookup(dir)
	if entry:
		_load_site(volume.data,entry.volume.x,entry.volume.z,false,true,entry,dir)
	else:
		stream.request(dir)


func _process(_delta: float) -> void:
	if not volume: return
	# Continue filling the surrounding rings while inspecting an individual
	# building or section. Only the visible 3D map should follow the pointer.
	stream.poll()
	if mode!=0 or not stage.visible or local_view or walkthrough: return
	if follow_drag: _cross_boundary()
	var cap := float(blocks.level)+1. if blocks.visible and blocks.level!=-1 else nearby._ceiling
	var zones := Stream.STRUCTURAL
	if overlay.enabled and not history.visible and not networks.button_pressed and not blocks.visible:
		# Upper bits select the same palette on streamed neighbours.
		zones = overlay.mode<<Plan.USES
		for i in overlay.shown.size():
			if overlay.shown[i]: zones |= 1<<i
	trunks.clip(axis,1e7,cap)
	stream.configure(ground.button_pressed,frame.visible,zones,cap,floors.selected==1,trunk_box.button_pressed)
	var jobs := stream.progress()
	var centers := {}
	for d: Vector2i in jobs:
		centers[d] = Vector3(Volume.HALF+d.x*Volume.SPAN,(volume.bottom+volume.top)*.5,Volume.HALF+d.y*Volume.SPAN)
	progress.update_sites(camera,centers,jobs)


func _slice_input(event: InputEvent) -> void:
	if not event is InputEventMouseButton or not event.pressed or networks.button_pressed: return
	if event.button_index==MOUSE_BUTTON_WHEEL_UP or (event.button_index==MOUSE_BUTTON_LEFT and event.double_click):
		_enter_at(event.position)


func _enter_at(point: Vector2) -> void:
	if local_view or networks.button_pressed: return
	var origin: Vector3
	var ray: Vector3
	var limit := slider.value+.25 if mode==1 else float(Volume.SPAN)
	if mode==2:
		var pos := (point-slice.base)/slice.ratio
		origin[axis] = slider.value
		origin[1] = -pos.y
		origin[2-axis] = pos.x
	else:
		origin = camera.project_ray_origin(point)
		ray = camera.project_ray_normal(point)
	if blocks.visible:
		var site: Buildings.Site
		if mode==2:
			for i in blocks.section_ids:
				if blocks.owners[i] and blocks.boxes[i].has_point(origin):
					site = blocks.owners[i]
					break
		else:
			site = blocks.pick_site(camera,point,frame.visible and floors.selected==0)
		if site:
			focus_deck(site.key,site)
			return
	var nearest := INF
	var picked := -1
	var bounds: Array[AABB] = history.boxes if history.visible else deck_boxes
	if frame.visible:
		for i in bounds.size():
			if history.visible and history.keys[i]==history.NONE: continue
			var form: Slabs.Terrace = history.forms.get(i) if history.visible else (null if plate_forms.is_empty() else plate_forms[i])
			if form and mode!=2:
				var distance := form.hits(origin,ray)
				if distance<nearest and (origin+ray*sqrt(distance))[axis]<=limit:
					nearest = distance
					picked = i
				continue
			var box := bounds[i]
			if box.position[axis]>=limit: continue
			box.size[axis] = minf(box.size[axis],limit-box.position[axis])
			var key: Vector3i = history.keys[i] if history.visible else deck_keys[i]
			if mode==2:
				if box.has_point(origin):
					if volume.has_cutout(key) and not volume.contains_deck_xz(key,origin): continue
					picked = i
					break
			else:
				var hit = box.intersects_ray(origin,ray)
				if hit!=null and origin.distance_squared_to(hit)<nearest:
					if volume.has_cutout(key) and not volume.contains_deck_xz(key,hit): continue
					nearest = origin.distance_squared_to(hit)
					picked = i
	if picked==-1:
		if get_parent().timeline and mode==0 and surface.visible:
			var best := INF
			var cell := Vector2i.ZERO
			for z in Volume.SIDE:
				for x in Volume.SIDE:
					var d := overlay.landform.pick_bay(origin,ray,Vector2i(x,z),best)
					if d<best:
						best = d
						cell = Vector2i(x,z)
			if is_finite(best):
				var ground_y := overlay.landform.height((cell.x+.5)*Volume.BAY,(cell.y+.5)*Volume.BAY)
				focus_deck(Vector3i(cell.x,roundi(ground_y),cell.y),null)
				return
		where.text = "此處沒有可見樓板。請對準建築或樓板放大，也可切換高程。"
		return
	if history.visible:
		focus_deck(history.keys[picked],history.owners.get(picked))
	else:
		focus_deck(deck_keys[picked],null)


# A section or a distant hit moves the existing volume camera. The local
# window is also the source for live exploration, including bare terrain.
func focus_deck(key: Vector3i, site: Buildings.Site) -> void:
	_load_history()
	if not volume.cell_at(key.x,key.z).floors.has(key.y) or (history.visible and history.after and history.data.fallen.has(key)):
		var ground_cell := nearby.load_cell(key)
		explore_nearby(ground_cell,-1)
		return
	if history.visible and history.channel.selected!=history.CITY:
		history.channel.select(history.CITY)
		_refresh_history()
	nearby.toggle.button_pressed = true
	if floors.selected!=0:
		floors.select(0)
		_backdrop()
	if mode!=0: _mode(0)
	camera.size = minf(camera.size,480.)
	pan = nearby._center(key)-Vector3(Volume.HALF,(volume.bottom+volume.top)*.5,Volume.HALF)
	_orbit()
	nearby.focus(key,site)


# Look around in the open, `above` the ground at a world position.
func explore_ground(x: int, z: int, view: Vector3, above: float) -> void:
	var p := Vector2(clampi(Ring.along(x-chunk.start_x),0,Volume.SPAN-1),clampi(z-chunk.start_z,0,Volume.SPAN-1))
	var h := overlay.landform.height(p.x,p.y)
	_load_history()
	await explore_nearby(nearby.load_cell(Vector3i(floori(p.x/Volume.BAY),roundi(h),floori(p.y/Volume.BAY))),-1)
	if walkthrough: walkthrough.look_from(Vector3(p.x,maxf(h,0.)+above,p.y),view)


# The same on a storey of the city as time has left it, see spots.gd.
func explore_deck(spot: Dictionary) -> void:
	evolution.button_pressed = true
	_load_history()
	var p := Vector2(Ring.along(spot.x-chunk.start_x),spot.z-chunk.start_z)
	await explore_nearby(nearby.load_cell(Vector3i(floori(p.x/Volume.BAY),spot.deck,floori(p.y/Volume.BAY))),-1)
	if not walkthrough: return
	walkthrough.look_from(Vector3(p.x,spot.deck+spot.eye,p.y),Vector3(deg_to_rad(spot.pitch),deg_to_rad(spot.yaw),0.))
	walkthrough.fill_button.button_pressed = spot.dark


func explore_nearby(cell: Deck.MeshView, plot: int, bridge: Deck.Routes.Bridge = null, tower: Deck.Routes.Tower = null) -> void:
	if walkthrough or local_view or _opening: return
	# The streets of old quarters around it take a moment, and so do parks.
	var city: Buildings = cell.active.deck.history.city
	var keys: Array[Vector3i] = []
	for bay: Vector2i in Walkthrough.window(cell.active.deck.key): keys.append(Vector3i(bay.x,cell.active.deck.key.y,bay.y))
	_opening = true
	while not city.grown.all_ready(city,keys,true) or not Parks.all_ready(city.plan.volume,keys,true):
		await get_tree().process_frame
		if not is_inside_tree() or not is_instance_valid(cell) or not nearby.cells.values().has(cell):
			_opening = false
			return
	_opening = false
	stage.hide()
	hud.hide()
	_create_walkthrough()
	walkthrough.setup_nearby(cell,overlay.landform,nearby.cells,yaw,plot,get_parent().timeline,bridge,tower)


func _create_walkthrough() -> void:
	walkthrough = Walkthrough.new()
	add_child(walkthrough)
	walkthrough.closed.connect(close_walkthrough)


func close_walkthrough() -> void:
	if not walkthrough: return
	# The avatar can be several metres from its third-person lens. Keep the
	# integer chunk offset separate so even distant ring coordinates stay precise.
	var at := walkthrough.walker.position if walkthrough.walking else walkthrough.fly.position
	var grid := walkthrough.stage.grid
	var step := Walkthrough.Stage.Grid.parent(grid.key_at(at))
	step.y = clampi(step.y,-grid.origin.iz,Ring.WIDTH/Volume.SPAN-1-grid.origin.iz)
	var destination := grid.origin.neighbour(step)
	at -= grid.local_offset(step)
	at.z = clampf(at.z,0.,Volume.SPAN-.001)
	remove_child(walkthrough)
	walkthrough.queue_free()
	walkthrough = null
	follow_drag = false
	_end_drag()
	if destination.key!=chunk.key:
		_load_site(volume.data,destination.center_x(),destination.center_z(),false,true,stream.lookup(step))
	if mode!=0: _mode(0)
	# A high-altitude flight can end well above the entire model.
	at.y = clampf(at.y,volume.bottom,volume.top)
	pan = at-Vector3(Volume.HALF,(volume.bottom+volume.top)*.5,Volume.HALF)
	_resume_volume()
	nearby.follow_position(at)


func _resume_volume() -> void:
	stage.show()
	hud.show()
	_orbit()


func _open_local(plan: Local.Space, site: Buildings.Site, present: bool, floor_id: int) -> void:
	if local_view: return
	local_view = Local.new()
	add_child(local_view)
	local_view.closed.connect(close_local)
	local_view.yaw = yaw
	local_view.pitch = tilt
	local_view.setup(get_parent(),plan,site,present)
	local_view.profile.select(nearby.card.profile.selected)
	local_view._refresh()
	if floor_id>0: local_view._level(floor_id)
	stage.hide()
	hud.hide()


func close_local() -> void:
	if not local_view: return
	local_view.hide()
	local_view.queue_free()
	local_view = null
	_resume_volume()


func _begin_drag(event: InputEventMouseButton) -> void:
	drag_button = event.button_index
	drag = 0.
	drag_from = event.position
	drag_pixel = drag_from
	# Resolve before streaming, floor focus or another pointer event changes the hit.
	var picker := preload("res://scripts/viewer/structure/orbit_pick.gd").new()
	var overview := event.button_index==MOUSE_BUTTON_LEFT and not nearby.enabled and nearby.can_pick()
	drag_pivot = picker.point(self,drag_from,overview)
	pressed_deck = picker.deck_key
	pressed_offset = picker.deck_offset
	pressed_facility = picker.facility
	pressed_crown = null
	if is_finite(picker.best) and picker.best==picker.shell_distance:
		var corner := Vector2i((Vector2(drag_pivot.x,drag_pivot.z)/Volume.BAY).round())
		var post: Volume.Core = volume.cores.get(corner)
		if post and drag_pivot.y>post.stops[-1]+.5: pressed_crown = post
	nearby.outline.queue_redraw()


func _end_drag() -> void:
	if drag_button==MOUSE_BUTTON_NONE: return
	drag_button = MOUSE_BUTTON_NONE
	nearby.outline.queue_redraw()


func _draw_grip() -> void:
	if drag_button==MOUSE_BUTTON_NONE or (drag_button==MOUSE_BUTTON_LEFT and drag<4.): return
	var p := camera.unproject_position(drag_pivot)
	var ink := Color("#74f4dc") if drag_button==MOUSE_BUTTON_RIGHT else GOLD
	nearby.outline.draw_arc(p,7.,0.,TAU,32,Color("#0b202f"),4.,true)
	nearby.outline.draw_arc(p,7.,0.,TAU,32,ink,1.6,true)


func _interact(event: InputEvent) -> void:
	if event is InputEventMouseMotion:
		if drag_button==MOUSE_BUTTON_RIGHT and event.button_mask & MOUSE_BUTTON_MASK_RIGHT:
			var angles := MapView.turn(yaw,tilt,event.relative)
			yaw = angles.x
			tilt = angles.y
		elif drag_button==MOUSE_BUTTON_LEFT and event.button_mask & MOUSE_BUTTON_MASK_LEFT:
			drag_pixel = event.position
			drag = maxf(drag,drag_pixel.distance_to(drag_from))
			if drag<MapView.DRAG: return
			follow_drag = mode==0
		else:
			# Layout changes can send hover motion between two drag events.
			# Only release, focus loss or hiding the view ends the grab.
			if drag_button!=MOUSE_BUTTON_NONE: return
			nearby.point(event.position)
			return
	elif event is InputEventMouseButton and event.button_index==MOUSE_BUTTON_RIGHT:
		if event.pressed: _begin_drag(event)
		elif drag_button==MOUSE_BUTTON_RIGHT: _end_drag()
		return
	elif event is InputEventMouseButton and event.button_index==MOUSE_BUTTON_LEFT:
		if event.pressed:
			double_press = event.double_click
			if double_press:
				_end_drag()
				if not nearby.inspect_at(event.position): _enter_at(event.position)
			else:
				_begin_drag(event)
			return
		if double_press:
			double_press = false
			return
		if drag_button!=MOUSE_BUTTON_LEFT: return
		if drag>=4.:
			drag_pixel = event.position
			_orbit()
			_end_drag()
			return
		_end_drag()
		if pressed_facility!="":
			# A tall roof can project several streets away from its actual deck.
			nearby.follow_position(drag_pivot)
			_readout(pressed_facility)
			return
		if pressed_crown:
			_readout(pressed_crown.crown_info())
			return
		if stage.visible:
			if not nearby.enabled and nearby.can_pick():
				if pressed_offset!=Vector2i.ZERO:
					var entry := stream.lookup(pressed_offset)
					if not entry: return
					_load_site(volume.data,entry.volume.x,entry.volume.z,false,true,entry,pressed_offset)
				nearby.pin_overview(pressed_deck)
			else:
				nearby.point(event.position,true)
			if nearby.selected!=nearby.NONE and nearby.cells.has(nearby.selected):
				nearby._report()
				return
		if history.visible:
			var limit := slider.value+.25 if mode==1 else float(Volume.SPAN)
			if frame.visible: _readout(history.inspect(camera.project_ray_origin(event.position),camera.project_ray_normal(event.position),axis,limit))
		elif blocks.visible:
			var site := blocks.pick_site(camera,event.position,frame.visible and floors.selected==0)
			city_inset.mark(site.key if site else city_inset.NONE,site)
			_readout(blocks.describe(site) if site else "")
		elif networks.button_pressed:
			routes.pick(camera,event.position)
		elif overlay.enabled:
			var limit := slider.value+.25 if mode==1 else float(Volume.SPAN)
			if nearby.enabled and overlay.plan.parcels.has(nearby.target):
				_readout(overlay.describe(overlay.plan.parcels[nearby.target]))
			else:
				_readout(overlay.inspect(camera.project_ray_origin(event.position),camera.project_ray_normal(event.position),axis,limit,frame.visible,surface.visible))
	elif event is InputEventMouseButton and event.pressed and event.button_index in [MOUSE_BUTTON_WHEEL_UP,MOUSE_BUTTON_WHEEL_DOWN]:
		if drag_button!=MOUSE_BUTTON_NONE:
			# While grabbed, zoom without changing levels or leaving this view.
			drag = maxf(4.,drag)
			camera.size = clampf(camera.size*(.83 if event.button_index==MOUSE_BUTTON_WHEEL_UP else 1./.83),ZOOM_LIMITS.x,ZOOM_LIMITS.y)
			_orbit()
			return
		if event.shift_pressed and nearby.step_height(1 if event.button_index==MOUSE_BUTTON_WHEEL_UP else -1):
			return
		# Keep fractional trackpad input and the atlas wheel ratio at the seam.
		var step := MapView.zoom_step(camera.size) if mode==0 else .83
		step = pow(step,event.factor if event.factor>0. else 1.)
		if mode==0 and event.button_index==MOUSE_BUTTON_WHEEL_DOWN and zoom_back.has_connections() \
				and camera.size/step>ATLAS_HEIGHT:
			zoom_back.emit(event)
			return
		if event.button_index==MOUSE_BUTTON_WHEEL_DOWN and camera.size>=ZOOM_LIMITS.y:
			closed.emit()
			return
		if get_parent().timeline and event.button_index==MOUSE_BUTTON_WHEEL_UP and camera.size<=ZOOM_LIMITS.x:
			if nearby.selected!=nearby.NONE and nearby.cells.has(nearby.selected):
				nearby.card._explore()
			else: _enter_at(event.position)
			return
		pan += Hud.zoom_at_cursor(camera,event,step,ZOOM_LIMITS)
		nearby.point(event.position)
	_orbit()

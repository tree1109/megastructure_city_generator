extends "res://scripts/viewer/seed_panel.gd"
const Ring := preload("res://scripts/world/ring/ring_world.gd")
const Grid := preload("res://scripts/viewer/atlas/ring_grid.gd")
# A 5-unit viewport on the 16.384 km tile spans 8.192 km, keeping the
# former hand-off to the megastructure at exactly the same scale.
const ZOOM_LIMITS := Vector2(5.,48.)
const MapView := preload("res://scripts/world/map/map_view.gd")
const LAST_LEVEL := MapView.LAST_LEVEL
const PALETTES := [
	["143250","23577d","4094ae","78c4cd","427d67","95aa69","cabe88","ac8461","dfd6bc","ffffff"],
	["263879","358dc6","c7edf0","fff4c5","f7994c","b72641"],
	["74472b","dfb374","fff2bb","67bea7","1875a4","183771"],
	["142936","365365","4ca9aa","b9da8a","ffcc62","fff4da"],
	["20273d","4a4274","975c9d","dd7990","ffb561","fff6c5"],
	["183846","4a7884","cdc298","eb994d","ce4b3a","751f36"]]
const Hud := preload("res://scripts/viewer/preview_hud.gd")
var hud := Hud.new()
var grid: Grid
const Edges := preload("res://scripts/viewer/atlas/atlas_edges.gd")
var edges := Edges.new()
var side_layers: Array[ShaderMaterial] = []
var navigation := preload("res://scripts/viewer/site_navigation.gd").new()
var band: Edges.Band
var shift_steps: Array[Vector2i] = []
var shifting := false
var pending: Edges.Band
const Cache := preload("res://scripts/viewer/atlas/atlas_cache.gd")
var cache := Cache.new()
# Keep the current neighbourhood responsive even when the next zoom is cold.
var stream := Cache.new()
var progress := preload("res://scripts/viewer/atlas/atlas_progress.gd").new()
var _following := false
var viewport3d := SubViewport.new()
var canvas := SubViewportContainer.new()
var camera := Camera3D.new()
var ruler := preload("res://scripts/viewer/preview_ruler.gd").new()
var compass := preload("res://scripts/viewer/ring_compass.gd").new()
var terrain := MeshInstance3D.new()
var lod := preload("res://scripts/viewer/atlas/atlas_lod.gd").new()
var _goal_m := 0.
var _cursor := Vector2.ZERO
var _boundary := 0
var _anchor: Array[int] = [] # Signed X can exceed 32 bits.
const AtlasStructures := preload("res://scripts/viewer/atlas/atlas_structures.gd")
class MapHit:
	var point: Vector3
	var tower: AtlasStructures.Sample


class ZoomChange:
	var level: int
	var cursor: Vector2
	var point: Vector2


var change: ZoomChange
var _prefetch_cursor := Vector2.ZERO
var _prefetch_delay := -1.
var _prefetch_level := 0
var towers := AtlasStructures.new()
const UrbanAtlas := preload("res://scripts/viewer/atlas/atlas_urban.gd")
var urban: UrbanAtlas
var trunks := preload("res://scripts/viewer/atlas/atlas_trunks.gd").new()
var freight := preload("res://scripts/viewer/atlas/atlas_freight.gd").new()
var power := preload("res://scripts/viewer/atlas/atlas_power.gd").new()
var realms := preload("res://scripts/viewer/atlas/atlas_realms.gd").new()
var quick := CheckButton.new()
var trial := CheckButton.new()
var trial_spots := GridContainer.new()
var legend_card := PanelContainer.new()
var distribution := Label.new()
var selected: AtlasStructures.Sample
var ranges: Array[CheckBox] = []
var locator := Control.new()
var marker := Node3D.new() # Terrain projection anchor for the screen-space pin.
var surface := ShaderMaterial.new()
var palette := GradientTexture1D.new()
var buttons: Array[Button] = []
var location := LineEdit.new()
var across := LineEdit.new()
var low := Label.new()
var high := Label.new()
var layer_id := 0
var yaw := -.38
var tilt := .83
var relief := 1.
var drag := 0.
var pan := Vector3.ZERO
var orbit_pivot := Vector3.INF
var orbit_press := Vector2.ZERO
var probe := PackedFloat32Array()
var probe_at := Vector3.ZERO
const Structure := preload("res://scripts/viewer/structure/structure_preview.gd")
var structure: Structure
const AtlasCity := preload("res://scripts/viewer/atlas/atlas_city.gd")
var bridge := AtlasCity.new()
var _requested_relief := 1.
var _returning := false
var cache_label := Label.new()
var _meter_delay := 0.
var _cache_text := ""
var timeline
var entry_cursor := Vector2.INF
var time_button: Button
var time_bar := HBoxContainer.new()
var speed := preload("res://scripts/viewer/preview_speed.gd").new(true)
var open_structure: Button
var has_destination := false
const Pin := preload("res://scripts/viewer/atlas/map_pin.gd")
const NO_DECK := Vector3i(-1,-1,-1)
var pin := Pin.new()
var chosen_deck := NO_DECK
var destination_x := 0
var destination_z := 0
# Keep 64-bit coordinates separate until the requested grid is ready.
var requested_point: Array[int] = []


func setup(initial: int, face: Font) -> void:
	set_anchors_and_offsets_preset(PRESET_FULL_RECT)
	theme = Hud.make_theme(face)
	stream.recent = cache.recent
	add_child(canvas)
	canvas.set_anchors_and_offsets_preset(PRESET_FULL_RECT)
	add_child(navigation)
	navigation.requested.connect(_shift)
	add_child(hud)
	hud.setup(panel)
	ruler.obstacles = hud.obstacles.duplicate()
	for arrow in navigation.arrows.values(): ruler.obstacles.append(arrow)
	hud.layout_changed.connect(_scale_ruler)
	hud.resized.connect(_scale_ruler)
	add_child(cache_label)
	cache_label.mouse_filter = MOUSE_FILTER_IGNORE
	cache_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	cache_label.set_anchors_preset(PRESET_BOTTOM_RIGHT)
	cache_label.grow_horizontal = GROW_DIRECTION_BEGIN
	cache_label.grow_vertical = GROW_DIRECTION_BEGIN
	cache_label.offset_right = -Hud.EDGE
	cache_label.offset_bottom = -Hud.EDGE
	cache_label.offset_left = -Hud.EDGE
	cache_label.offset_top = -Hud.EDGE
	cache_label.add_theme_stylebox_override("normal",Hud.style(Color("#0e222ed9"),7,7))
	cache_label.add_theme_color_override("font_color",Color("#b6d5da"))
	cache_label.add_theme_font_size_override("font_size",14)
	ruler.obstacles.append(cache_label)
	_seed_inputs(Ring.plain(initial),"世界種子")
	_trial_controls()
	var header := hud.header
	var heading := _text(header,"  環帶地形",21,GOLD)
	header.move_child(heading,0)
	heading.size_flags_horizontal = SIZE_EXPAND_FILL
	quick.text = "巨構快覽"
	quick.tooltip_text = "疊加各取樣點實際生成的樓層數，點選色柱可查詢該處。"
	header.add_child(quick)
	header.move_child(quick,1)
	quick.toggled.connect(_quick_view)
	open_structure = _button(header,"檢視巨構",_open_structure)
	add_child(pin)
	pin.setup()
	ruler.obstacles.append(pin.panel)
	header.add_child(time_bar)
	time_button = _button(time_bar,"",timeline._pause)
	time_button.focus_mode = FOCUS_NONE
	time_button.tooltip_text = "當地時間與陣列透光率，點擊暫停或播放"
	time_bar.add_child(speed)
	timeline.speed.slider.share(speed.slider)
	_button(header,"返回全環  Esc",closed.emit)
	open_structure.add_theme_color_override("font_color",GOLD)
	_text(panel,"分布圖層",16,GOLD)
	panel.add_theme_constant_override("separation",4)
	for i in Ring.FIELDS.size():
		var btn := _button(panel,"  0%d    %s"%[i+1,Ring.FIELDS[i]],_layer.bind(i))
		btn.alignment = HORIZONTAL_ALIGNMENT_LEFT
		buttons.append(btn)
	panel.add_child(HSeparator.new())
	urban = UrbanAtlas.new()
	add_child(urban)
	urban.setup(panel,surface,hud.info)
	urban.neighbours_changed.connect(_side_overlays)
	for toggle in [urban.cities,urban.roads,urban.loss]:
		toggle.toggled.connect(func(_on): lod.finish(); _side_overlays(); _report())
	trunks.setup(panel,hud.info)
	trunks.changed.connect(_scale_ruler)
	var more := HBoxContainer.new()
	panel.add_child(more)
	freight.after = trunks
	freight.setup(more,hud.info)
	freight.changed.connect(_scale_ruler)
	realms.setup(more,hud.info,trunks,ruler)
	realms.changed.connect(_scale_ruler)
	power.after.assign([trunks,freight])
	power.setup(panel,hud.info)
	power.changed.connect(_scale_ruler)
	_text(panel,"世界座標   ±X 沿環 / ±Z 橫向（km）",14,MUTED)
	location.tooltip_text = "X 軸正負兩端於 ±536,870,912 km 接合，交界有一道隔牆。"
	var coords := HBoxContainer.new()
	panel.add_child(coords)
	for edit in [location,across]:
		edit.size_flags_horizontal = SIZE_EXPAND_FILL
		edit.text = "0"
		edit.text_submitted.connect(func(_s): _generate())
		coords.add_child(edit)
	_button(coords,"前往",_generate)
	panel.add_child(summary)
	summary.modulate = MUTED
	summary.add_theme_font_size_override("font_size",14)
	var right := hud.footer
	var bar := hud.tools
	_text(bar,"地形起伏",15,MUTED)
	var slider := HSlider.new()
	slider.min_value = 0.
	slider.max_value = 2.
	slider.step = .05
	slider.value = _requested_relief
	slider.custom_minimum_size.x = 112
	slider.size_flags_vertical = SIZE_SHRINK_CENTER
	slider.size_flags_horizontal = SIZE_EXPAND_FILL
	slider.value_changed.connect(_relief)
	bar.add_child(slider)
	_button(bar,"俯視",_top)
	_button(bar,"重置鏡頭",_reset)
	canvas.stretch = true
	canvas.add_child(viewport3d)
	canvas.clip_contents = true
	canvas.add_child(lod)
	canvas.add_child(realms)
	canvas.add_child(power)
	canvas.add_child(freight)
	canvas.add_child(trunks)
	canvas.add_child(realms.labels)
	canvas.add_child(ruler)
	canvas.add_child(progress)
	progress.obstacles = ruler.obstacles.duplicate()
	canvas.add_child(locator)
	# The city is between the two maps and the controls. Keep text, markers
	# and progress out of its alpha blend, including during a reverse zoom.
	for guide: Control in [ruler,progress,locator]: guide.z_index = 1
	navigation.z_index = 2
	hud.z_index = 2
	cache_label.z_index = 3
	locator.set_anchors_and_offsets_preset(PRESET_FULL_RECT)
	locator.mouse_filter = MOUSE_FILTER_IGNORE
	locator.draw.connect(_draw_locator)
	hud.info.add_child(compass)
	viewport3d.own_world_3d = true
	viewport3d.render_target_update_mode = SubViewport.UPDATE_WHEN_VISIBLE
	var env := Environment.new()
	env.background_mode = Environment.BG_COLOR
	env.background_color = Color("#0c1c26")
	camera.environment = env
	camera.projection = Camera3D.PROJECTION_ORTHOGONAL
	viewport3d.add_child(camera)
	viewport3d.add_child(terrain)
	viewport3d.add_child(edges)
	viewport3d.add_child(towers)
	towers.hide()
	towers.changed.connect(_distribution)
	_build_legend()
	viewport3d.add_child(marker)
	marker.hide()
	surface.shader = preload("res://shaders/viewer/macro_atlas.gdshader")
	surface.set_shader_parameter("palette",palette)
	edges.shade.set_shader_parameter("palette",palette)
	terrain.material_override = surface
	canvas.gui_input.connect(_interact)
	canvas.visibility_changed.connect(_end_orbit)
	get_window().focus_exited.connect(_end_orbit)
	canvas.mouse_default_cursor_shape = CURSOR_CROSS
	_text(right,"單擊定位  ·  雙擊細分  ·  WASD 或左拖平移  ·  右拖旋轉  ·  滾輪縮放",15,MUTED)
	var legend := HBoxContainer.new()
	right.add_child(legend)
	legend.add_child(low)
	var strip := TextureRect.new()
	strip.texture = palette
	strip.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	strip.size_flags_horizontal = SIZE_EXPAND_FILL
	strip.size_flags_vertical = SIZE_SHRINK_CENTER
	strip.custom_minimum_size.y = 12
	legend.add_child(strip)
	legend.add_child(high)
	right.add_child(detail)
	detail.custom_minimum_size.y = 28
	detail.clip_text = true
	_layer(0)
	_reset()
	_relief(1.)
	location.text = "%.3f"%(destination_x*.001)
	across.text = "%.3f"%(destination_z*.001)
	_generate()


# Rivers of the trial land on the height map.
func _show_rivers() -> void:
	var land := grid.data.land
	for shader: ShaderMaterial in [surface,edges.shade]:
		if not land:
			shader.set_shader_parameter("land_frame",Vector3.ZERO)
			continue
		shader.set_shader_parameter("land_water",land.textures()[3])
		shader.set_shader_parameter("land_frame",Vector3(Ring.along(grid.x-land.X),grid.z-land.Z,float(grid.span)/Grid.SIZE)/land.SPAN)


# The world asked for, with the mark of the trial land.
func _wanted() -> int:
	return field.text.to_int()|(Ring.TRIAL if trial.button_pressed else 0)


func _trial_controls() -> void:
	trial.text = "新地形試走區"
	trial.tooltip_text = "X −2,081、Z −1,155 km 附近約 330 km 見方改用新地形，種子會換成 %d。"%Ring.Trial.SEED
	panel.add_child(trial)
	trial.toggled.connect(_switch_trial)
	panel.add_child(trial_spots)
	trial_spots.columns = 2
	trial_spots.hide()
	for spot: Array in Ring.Trial.SPOTS:
		var button := _button(trial_spots,spot[0],_visit.bind(spot))
		button.size_flags_horizontal = SIZE_EXPAND_FILL
		button.tooltip_text = "直接進入實景。返回：Esc"
	var here := _button(trial_spots,"從選點走進去",_visit_selection)
	here.size_flags_horizontal = SIZE_EXPAND_FILL
	here.tooltip_text = "先點選地表，再從那裡進入實景"
	panel.add_child(HSeparator.new())


func _switch_trial(on: bool) -> void:
	trial_spots.visible = on
	if not on:
		_generate()
		return
	field.text = str(Ring.Trial.SEED)
	@warning_ignore("integer_division")
	var half := Ring.Trial.SPAN/2
	location.text = "%.3f"%((Ring.Trial.X+half)*.001)
	across.text = "%.3f"%((Ring.Trial.Z+half)*.001)
	_generate(3)


func _visit_selection() -> void:
	if not has_destination or not _current_point():
		status.text = "請先點選地表"
		return
	_visit(["",destination_x,destination_z,yaw,-.08,30.])


# Straight from the map into the live view: name, X, Z, yaw, pitch, height above ground.
func _visit(spot: Array) -> void:
	if structure or not grid or _loading_map() or _wanted()!=active:
		status.text = "請先重新預覽種子"
		return
	chosen_deck = NO_DECK
	selected = null
	_mark_destination(spot[1],spot[2])
	_report()
	if marker.visible:
		pan = marker.position
		_orbit()
	_open_structure()
	if structure: structure.explore_ground(destination_x,destination_z,Vector3(spot[4],spot[3],0.),spot[5])


## Straight into the live view of a storey, see spots.gd.
func travel(spot: Dictionary) -> void:
	while not grid or _loading_map():
		await get_tree().process_frame
		if not is_inside_tree(): return
	if structure: return
	chosen_deck = NO_DECK
	selected = null
	_mark_destination(spot.x,spot.z)
	_open_structure()
	if structure: await structure.explore_deck(spot)


func _build_legend() -> void:
	hud.info.add_child(legend_card)
	legend_card.add_theme_stylebox_override("panel",Hud.style(Color("#0e222ed9"),12,9))
	legend_card.hide()
	var box := VBoxContainer.new()
	legend_card.add_child(box)
	_text(box,"巨構快覽   /   樓板層數",16,GOLD)
	for i in 3:
		var item := CheckBox.new()
		item.modulate = AtlasStructures.COLORS[i]
		item.button_pressed = true
		item.toggled.connect(towers.filter.bind(i))
		item.toggled.connect(func(_on): lod.finish())
		ranges.append(item)
		box.add_child(item)
	box.add_child(HSeparator.new())
	distribution.add_theme_font_size_override("font_size",14)
	box.add_child(distribution)
	_text(box,"色柱代表取樣點，寬度已放大",14,MUTED)


func _quick_view(on: bool) -> void:
	lod.finish()
	legend_card.visible = on
	towers.display(grid,on)
	_update_marker()


func _distribution() -> void:
	for i in ranges.size():
		var label: String = ["1–2 層","3–5 層","6–10 層"][i]
		ranges[i].text = label+"    ·    "+(str(towers.counts[i])+" 點" if towers.batch else "…")
	if selected and not towers.shown[selected.group]:
		selected = null
		# Filtering a tower only hides its column. Keep the destination on the ground.
		_update_marker()
	for shader in [surface,edges.shade]+side_layers:
		shader.set_shader_parameter("overview",towers.visible and towers.batch!=null)
	if not towers.batch:
		distribution.text = "正在取樣樓板…"
	else:
		var stride := towers.batch.stride
		var side := towers.batch.side/stride
		var count := side*side
		var pitch := grid.span*.001/side
		distribution.text = "取樣間距  %s km%s\n有樓板  %d / %d 點"%[
			str(pitch),"    ·    細化中" if towers.pending else "",towers.batch.samples.size(),count]
	_report()


func _layer(i: int) -> void:
	lod.finish()
	layer_id = i
	for j in buttons.size():
		buttons[j].modulate = GOLD if i==j else MUTED
	palette.gradient = ramp_for(i)
	surface.set_shader_parameter("layer",i)
	edges.shade.set_shader_parameter("layer",i)
	for side in side_layers: side.set_shader_parameter("layer",i)
	low.text = "%d %s  "%[Ring.LOW[i],Ring.UNITS[i]]
	high.text = "  %d %s"%[Ring.HIGH[i],Ring.UNITS[i]]
	_report()


static func ramp_for(i: int) -> Gradient:
	var ramp := Gradient.new()
	ramp.remove_point(1)
	for j in PALETTES[i].size():
		var tint := Color(PALETTES[i][j])
		if j==0: ramp.set_color(0,tint)
		else:
			var t: float = float(j)/(PALETTES[i].size()-1)
			if i==0: t = [0.,.12,.28,.374,.376,.48,.59,.75,.89,1.][j]
			ramp.add_point(t,tint)
	return ramp


func _relief(value: float) -> void:
	_anchor.clear()
	lod.finish()
	_requested_relief = value
	_scale_height()


func _scale_height() -> void:
	var value := _requested_relief
	if grid and grid.chunk.level==LAST_LEVEL:
		# Bring the relief slider's exaggeration to real metres as the
		# two maps overlap. Restore the user's setting on the way back.
		var metres := camera.size*grid.span/Grid.SIZE
		value = lerpf(value,Grid.SIZE/(grid.span*Grid.VERTICAL),AtlasCity.weight(metres))
	if relief==value and grid: return
	relief = value
	_scale_ruler()
	surface.set_shader_parameter("relief",relief)
	edges.set_relief(relief)
	for side in side_layers: side.set_shader_parameter("relief",relief)
	towers.set_relief(value)
	_update_marker()


func _draw_locator() -> void:
	if orbit_pivot.is_finite():
		var anchor := camera.unproject_position(orbit_pivot)
		locator.draw_arc(anchor,7.,0.,TAU,32,Color("#0b202f"),4.,true)
		locator.draw_arc(anchor,7.,0.,TAU,32,Color("#74f4dc"),1.6,true)


func _update_marker() -> void:
	locator.queue_redraw()
	marker.position.y = probe_at.y*relief
	if selected and towers.visible: marker.position.y += selected.height*Grid.VERTICAL


func _reset() -> void:
	_cancel_zoom()
	pan = Vector3.ZERO
	yaw = -.38
	tilt = .83
	camera.size = 16.
	_scale_height()
	_orbit()


func _top() -> void:
	_cancel_zoom()
	pan = Vector3.ZERO
	yaw = 0.
	tilt = PI*.5
	camera.size = 16.8
	_scale_height()
	_orbit()


func _side_overlays() -> void:
	if not band: return
	var tiles: Array[Grid] = []
	for d in band.meshes:
		if d!=Vector2i.ZERO: tiles.append(band.maps[d])
	urban.set_neighbours(tiles)
	side_layers.clear()
	for d in edges.sides:
		var shade := edges.shade
		if band.visible_grid(d): shade = urban.neighbour_layer(band.maps[d],edges.shade)
		edges.sides[d].material_override = shade
		if shade!=edges.shade: side_layers.append(shade)
	for tile in edges.fragments:
		var shade := urban.neighbour_layer(tile,edges.shade)
		edges.fragments[tile].material_override = shade
		if shade!=edges.shade: side_layers.append(shade)


func _scale_ruler() -> void:
	locator.queue_redraw()
	if not grid: return
	ruler.terrain(camera,grid,relief)
	urban.set_scale(camera.size*grid.span/(Grid.SIZE*maxi(1,viewport3d.size.y)))
	surface.set_shader_parameter("cells",float(ruler.cells))
	edges.shade.set_shader_parameter("cells",float(ruler.cells))
	for side in side_layers:
		side.set_shader_parameter("cells",float(ruler.cells))
		side.set_shader_parameter("road_visibility",urban.weights)
	var metres := camera.size*grid.span/(Grid.SIZE*maxi(1,viewport3d.size.y))
	trunks.follow(camera,grid,relief,ground_view(),metres)
	freight.follow(camera,grid,relief,ground_view(),metres)
	power.follow(camera,grid,relief,ground_view(),metres)
	realms.follow(camera,grid,relief,ground_view(),metres)
	navigation.align_atlas(camera,pan,Grid.SIZE*.5,hud.map_rect())


# Size of the terrain in view, in map units. A low view reaches far, yet the
# terrain ends two tiles from the centre.
func ground_view() -> Vector2:
	var ground := camera.size*Vector2(viewport3d.size.x/maxf(1.,viewport3d.size.y),1./maxf(.2,sin(tilt)))
	return ground.min(Vector2.ONE*Grid.SIZE*(2*Edges.RADIUS+1))


func _orbit() -> void:
	camera.rotation = Vector3(-tilt,yaw,0)
	# Constrain the picked surface to the press pixel, even when the
	# orthographic scale changes during a drag. Rebase depth at the hit.
	if orbit_pivot.is_finite():
		var viewport_size := Vector2(viewport3d.size)
		pan = orbit_pivot-MapView.camera_offset(camera.basis,orbit_press,viewport_size,camera.size)
	camera.position = pan+camera.basis.z*24.
	_scale_ruler()
	compass.orient(camera)


func _terrain_hit(origin: Vector3,ray: Vector3) -> Variant:
	if not band: return null
	var nearest = null
	for d in band.maps:
		var map := band.visible_grid(d)
		if not map: continue
		var offset := Vector3(d.x,0,d.y)*Grid.SIZE
		nearest = _hit_grid(map,origin,ray,offset,Vector3.ONE,nearest)
	for child in edges.fragments:
		var patch := edges.fragments[child]
		nearest = _hit_grid(child,origin,ray,patch.position,patch.scale,nearest)
	return nearest


func _hit_grid(map: Grid, origin: Vector3, ray: Vector3, offset: Vector3, scale_by: Vector3, nearest: Variant) -> Variant:
	var local := (origin-offset)/scale_by
	var direction := ray/scale_by
	var point = map.pick(local,direction,relief) if relief>0. else Plane(Vector3.UP,0.).intersects_ray(local,direction)
	if point==null or maxf(absf(point.x),absf(point.z))>Grid.SIZE*.5: return nearest
	point.y *= relief
	point = point*scale_by+offset
	if nearest==null or origin.distance_squared_to(point)<origin.distance_squared_to(nearest): return point
	return nearest


func _orbit_point(cursor: Vector2) -> Vector3:
	var origin := camera.project_ray_origin(cursor)
	var ray := camera.project_ray_normal(cursor)
	var nearest = _terrain_hit(origin,ray)
	if band:
		for wall: MeshInstance3D in [edges.seam,edges.walls[-1],edges.walls[1]]:
			if not wall.visible: continue
			var bounds := wall.transform*wall.get_aabb()
			var hit = bounds.intersects_ray(origin,ray)
			if hit!=null and (nearest==null or origin.distance_squared_to(hit)<origin.distance_squared_to(nearest)):
				nearest = hit
	if towers.visible:
		var index := towers.pick_index(origin,ray,nearest)
		if index>=0: return towers.boxes[index].intersects_ray(origin,ray)
	# Empty space uses the current focus depth so the view never snaps to the centre.
	return nearest if nearest!=null else camera.project_position(cursor,24.)


func _end_orbit() -> void:
	if not orbit_pivot.is_finite(): return
	orbit_pivot = Vector3.INF
	locator.queue_redraw()


func _pan_by(offset: Vector2) -> void:
	# Move the zoom anchor with the image, including during a pending LOD swap.
	if _goal_m<=0.: _anchor.clear()
	_cursor -= offset*canvas.size.y
	if change: change.cursor = _cursor
	pan += Hud.pan_on_plane(camera,offset)
	_following = grid!=null and not _loading_map()


func _navigate(delta: float) -> void:
	if not grid or _loading_map() or _returning or orbit_pivot.is_finite(): return
	if structure and (not structure.stage.visible or structure.mode==2 or structure.drag_button!=MOUSE_BUTTON_NONE): return
	var motion := Hud.map_motion(self,delta)
	if motion==Vector2.ZERO: return
	if structure:
		structure.pan_by(motion)
	elif not Input.is_mouse_button_pressed(MOUSE_BUTTON_LEFT):
		if not zooming(): _cursor = canvas.size*.5
		_pan_by(motion)
		_orbit()
		if not zooming(): _schedule_prefetch(canvas.size*.5)


func _unhandled_key_input(event: InputEvent) -> void:
	if not structure or not structure.stage.visible or structure.mode!=0 or structure.drag_button!=MOUSE_BUTTON_NONE: return
	if not event.pressed or event.echo or not Hud.map_keys_available(self): return
	var code: Key = event.physical_keycode if event.physical_keycode else event.keycode
	if code not in [KEY_Q,KEY_E]: return
	get_viewport().set_input_as_handled()
	if not structure.step_floor(1 if code==KEY_E else -1):
		pin.warn("請先點選樓板，再用 Q 往下、E 往上換層。")


func _interact(event: InputEvent) -> void:
	if event is InputEventMouseMotion:
		if event.button_mask & MOUSE_BUTTON_MASK_RIGHT:
			if orbit_pivot==Vector3.INF: return
			var angles := MapView.turn(yaw,tilt,event.relative,.17)
			yaw = angles.x
			tilt = angles.y
		elif event.button_mask & MOUSE_BUTTON_MASK_LEFT:
			_end_orbit()
			drag += event.relative.length()
			_pan_by(-event.relative/canvas.size.y)
		else:
			_schedule_prefetch(event.position)
			return
		_orbit()
		if _following: _follow_pan()
		if not zooming(): _schedule_prefetch(event.position)
		return
	if event is not InputEventMouseButton: return
	if event.button_index==MOUSE_BUTTON_RIGHT:
		_end_orbit()
		if event.pressed and grid and not _loading_map():
			orbit_press = event.position
			orbit_pivot = _orbit_point(orbit_press)
			_focus_zoom(orbit_press)
			locator.queue_redraw()
		return
	if event.pressed and event.button_index in [MOUSE_BUTTON_WHEEL_UP,MOUSE_BUTTON_WHEEL_DOWN]:
		if orbit_pivot.is_finite():
			var locked := event.duplicate() as InputEventMouseButton
			locked.position = orbit_press
			_wheel(locked)
		else:
			_wheel(event)
		return
	if event.button_index!=MOUSE_BUTTON_LEFT: return
	if event.pressed:
		drag = 0.
		_focus_zoom(event.position)
	if (event.pressed and not event.double_click) or drag>4. or not grid or _loading_map(): return
	_pick_cursor(event.position,event.double_click)


# Only explicit new maps (seed, double-click or arrow navigation) lock the
# current map. Automatic LOD leaves all interaction on the displayed grid.
func _loading_map() -> bool:
	return pending!=null and change==null


func _focus_zoom(cursor: Vector2) -> void:
	_anchor.clear()
	if _goal_m<=0.: return
	_boundary = 0
	_cursor = cursor
	if change: _resample(cursor,_desired_level())


func _cancel_zoom() -> void:
	_returning = false
	_goal_m = 0.
	_boundary = 0
	_anchor.clear()
	lod.finish()
	_prefetch_delay = -1.
	_cancel_change()


func _cancel_change() -> void:
	if change:
		change = null
		pending = null
		status.text = "種子  %d    ·    v%d"%[Ring.plain(active),Ring.VERSION]
	if not pending: cache.cancel()


func _schedule_prefetch(cursor: Vector2, delay := .10, direction := 1) -> void:
	if pending or structure or not grid: return
	if _goal_m>0. and cursor!=_cursor: return
	var level := grid.chunk.level+direction
	if level<0 or level>LAST_LEVEL: return
	_prefetch_level = level
	_prefetch_cursor = cursor
	_prefetch_delay = delay


# The target is the height of the viewport in world metres. Changing the
# active sampling span therefore never changes the requested magnification.
func zooming() -> bool:
	return _goal_m>0. or lod.visible


func _wheel(event: InputEventMouseButton) -> void:
	if not grid or structure or _loading_map(): return
	var closer := event.button_index==MOUSE_BUTTON_WHEEL_UP
	var level := grid.chunk.level
	var near_m := AtlasCity.NEAR
	var far_m := ZOOM_LIMITS.y*Ring.WIDTH/Grid.SIZE
	var displayed := camera.size*grid.span/Grid.SIZE
	var start := _goal_m if _goal_m>0. else displayed
	# A reverse tick brakes a long queued sweep immediately.
	if (closer and start>displayed/.85) or (not closer and start<displayed*.85):
		start = displayed
	var factor := event.factor if event.factor>0. else 1.
	var goal := clampf(start*pow(.85,factor if closer else -factor),Structure.ZOOM_LIMITS.x,far_m)
	# Keep the rest of a wheel burst, including the fraction beyond the
	# terrain boundary. A reversal can still brake before the city is ready.
	_boundary = 1 if goal<=near_m else 0
	if not closer and start>=far_m: _boundary = -1
	if _returning:
		_goal_m = goal
		_cursor = event.position
		return
	if event.position!=_cursor: _anchor.clear()
	_cursor = event.position
	# Keep the first world-space hit through separate wheel ticks. Repeated
	# inverse projections on a steep slope can drift by metres at the last LOD.
	if _anchor.is_empty() and not orbit_pivot.is_finite() and not towers.visible:
		var hit := _hit_at(_cursor)
		if hit:
			_anchor = [grid.x+roundi(hit.point.x*grid.span/Grid.SIZE),grid.z+roundi(hit.point.z*grid.span/Grid.SIZE)]
	_goal_m = goal
	var desired := _desired_level()
	if change and change.level!=desired:
		# Keep a nearly finished intermediate tile during a fast inward
		# sweep. Reversing direction must still discard it immediately.
		if not (level<change.level and change.level<desired and change.cursor==_cursor and pending.center.progress()>=.5):
			_cancel_change()
	elif change and change.cursor!=_cursor:
		_resample(_cursor,desired)
	if not pending:
		_schedule_prefetch(_cursor,0.,desired-level if desired!=level else (1 if closer else -1))


# Aim for one sample every eight vertical pixels. Keep enough of the
# current band around the cursor on very large or very small windows.
func _detail_in() -> float:
	return MapView.detail_in(viewport3d.size.y,Grid.SIZE,Grid.N)


func _detail_out() -> float:
	return MapView.detail_out(_detail_in())


func _desired_level() -> int:
	return MapView.terrain_level(grid.chunk.level,_goal_m*Grid.SIZE/grid.span,_detail_in())


# A fast sweep can skip cold levels. Don't display a small tile before
# its band fills the screen, even when it is already cached.
func _can_publish() -> bool:
	if not change or _returning: return true
	if lod.visible: return false
	var units := camera.size*grid.span/pending.center.span
	if change.level>grid.chunk.level: return units<=_detail_in()*2.+.00001
	return units>=_detail_out()*.5-.00001 or camera.size>=_detail_out()-.00001


func _advance_zoom(delta: float) -> void:
	lod.advance(camera,delta)
	if _goal_m<=0. or (_returning and change): return
	var level := grid.chunk.level
	var target := _goal_m*Grid.SIZE/grid.span
	var refine := level<LAST_LEVEL and target<=_detail_in()
	var coarsen := level>0 and target>=_detail_out()
	# While waiting for a much coarser band, keep the visible 3×3 neighbourhood
	# on screen. Inward zoom always follows the full requested scale.
	var stop := minf(target,maxf(camera.size,_detail_out())) if coarsen else target
	var previous := camera.size
	if previous!=stop:
		camera.size = MapView.advance(previous,stop,delta)
		_scale_height()
		var screen := Vector2(viewport3d.size)
		var offset := _cursor-screen*.5
		var point := grid.local_xz(_anchor[0],_anchor[1]) if not _anchor.is_empty() else Vector2.INF
		var tile := _map_at(point) if point.is_finite() and not towers.visible else null
		if tile:
			var local := tile.local_xz(_anchor[0],_anchor[1])
			var at := Vector3(point.x,tile.height_at(local)*relief,point.y)
			pan = at-camera.basis*Vector3(offset.x,-offset.y,0)*(camera.size/screen.y)
		else:
			pan += camera.basis*Vector3(offset.x,-offset.y,0)*((previous-camera.size)/screen.y)
		_orbit()
		if lod.visible: lod.advance(camera,0.)
	if change: return
	if (refine and camera.size<=_detail_in()+.00001) or (coarsen and camera.size>=_detail_out()-.00001):
		_resample(_cursor,_desired_level())
		return
	if lod.visible or not is_equal_approx(camera.size,target): return
	if _boundary>0:
		if not _enter_city(): return
	elif _boundary<0: closed.emit()
	_goal_m = 0.
	_boundary = 0


func _resample(cursor: Vector2, level: int, ahead := false) -> void:
	_prefetch_delay = -1.
	if not _valid(field.text) or _wanted()!=active:
		if not ahead:
			_cancel_zoom()
			status.text = "請先重新預覽種子"
		return
	var x: int
	var z: int
	if (not ahead or cursor==_cursor) and not _anchor.is_empty():
		x = _anchor[0]
		z = _anchor[1]
	else:
		var hit := _hit_at(cursor)
		var point: Vector3
		if orbit_pivot.is_finite() and cursor==orbit_press:
			point = orbit_pivot
		elif hit:
			point = hit.point
		else:
			# A fling can outpace the rim. Anchor to its base plane until
			# the actual sampled height becomes available.
			var plane_hit = Plane(Vector3.UP,0.).intersects_ray(camera.project_ray_origin(cursor),camera.project_ray_normal(cursor))
			if plane_hit==null or absf(grid.z+plane_hit.z*grid.span/Grid.SIZE)>Ring.HALF:
				if not ahead:
					_cancel_zoom()
					status.text = "游標在環帶外，請移回地形上縮放"
					camera.size = clampf(camera.size,ZOOM_LIMITS.x,ZOOM_LIMITS.y)
					_orbit()
				return
			point = plane_hit
		x = grid.x+roundi(point.x*grid.span/Grid.SIZE)
		z = grid.z+roundi(point.z*grid.span/Grid.SIZE)
		if not ahead: _anchor = [x,z]
	# Reuse any complete intermediate levels under the anchor, but don't
	# queue a series of nine-tile builds for places we'll only fly past.
	if not ahead and not _returning and level!=grid.chunk.level:
		var step := signi(level-grid.chunk.level)
		for i in range(grid.chunk.level+step,level,step):
			var saved: Edges.Band = cache.ready.get(Ring.WIDTH>>i)
			if saved and saved.center.chunk.key==Ring.Chunk.new(active,x,z,saved.center.span).key:
				level = i
				break
	var span := Ring.WIDTH>>level
	var next := Grid.new(active,x,z,span)
	var candidate := cache.find(next)
	if not candidate: candidate = Edges.Band.new(next,cache.ready.get(span),0)
	var cached: bool = candidate==cache.ready.get(span)
	if cached and cache.requested and cache.requested.center.span==span: cache.cancel()
	if ahead:
		if not cached: cache.request(candidate)
		return
	change = ZoomChange.new()
	change.level = level
	change.cursor = cursor
	change.point = candidate.center.local_xz(x,z)
	pending = candidate
	if cached:
		if _can_publish(): _publish()
	else:
		status.text = "背景取樣 %.3f km…"%(span*.001)
		cache.request(candidate)


func _hit_at(cursor: Vector2) -> MapHit:
	var ray := camera.project_ray_normal(cursor)
	var origin := camera.project_ray_origin(cursor)
	var surface_hit = _terrain_hit(origin,ray)
	var target := towers.pick(origin,ray,surface_hit) if towers.visible else null
	if not target and surface_hit==null: return null
	var hit: Vector3 = target.at if target else surface_hit
	if not target and relief>0.: hit.y /= relief
	var result := MapHit.new()
	result.point = hit
	result.tower = target
	return result


func _pick_cursor(cursor: Vector2, refine := false) -> bool:
	var hit := _hit_at(cursor)
	if not hit: return false
	selected = hit.tower
	var point: Vector3 = hit.point
	var x := Ring.along(grid.x+roundi(point.x*grid.span/Grid.SIZE))
	var z := Ring.across(grid.z+roundi(point.z*grid.span/Grid.SIZE))
	chosen_deck = NO_DECK
	pin.notice.hide()
	_mark_destination(x,z)
	_report()
	if refine:
		# Use the same live cache and cursor anchor as the wheel. A double
		# click is a zoom gesture, not a new seed or a coordinate jump.
		_cursor = cursor
		_anchor = [x,z]
		_boundary = 0
		var closest := ZOOM_LIMITS.x*(Ring.WIDTH>>LAST_LEVEL)/Grid.SIZE
		_goal_m = maxf(closest,minf(camera.size*.5,_detail_in()*.97)*grid.span/Grid.SIZE)
		if _goal_m<=closest: _boundary = 1
		var wanted := _desired_level()
		if change and change.level!=wanted: _cancel_change()
		if wanted!=grid.chunk.level: _schedule_prefetch(cursor,0.,wanted-grid.chunk.level)
	return true


func _map_at(p: Vector2) -> Grid:
	# At a shared boundary either mesh has the same height. Prefer the centre.
	for d in band.maps:
		var local := p-Vector2(d)*Grid.SIZE
		if maxf(absf(local.x),absf(local.y))<=Grid.SIZE*.5+.00001 and band.visible_grid(d): return band.visible_grid(d)
	for child in band.fragments:
		var local := p-grid.local_xz(child.x,child.z)
		if maxf(absf(local.x),absf(local.y))<=Grid.SIZE*.5*child.span/grid.span+.00001: return child
	return null


func _mark_destination(x: int, z: int) -> void:
	has_destination = true
	destination_x = Ring.along(x)
	destination_z = Ring.across(z)
	location.text = "%.3f"%(destination_x*.001)
	across.text = "%.3f"%(destination_z*.001)
	var point := grid.local_xz(destination_x,destination_z)
	var tile := _map_at(point)
	if not tile:
		probe.clear()
		marker.hide()
		return
	var local := tile.local_xz(destination_x,destination_z)
	probe_at = Vector3(point.x,tile.height_at(local),point.y)
	probe = grid.data.sample_at(destination_x,destination_z)
	marker.position = probe_at
	marker.show()
	_update_marker()


func _choose_deck(key: Vector3i, site: Structure) -> void:
	if site!=structure: return
	pin.notice.hide()
	chosen_deck = key
	if key!=NO_DECK:
		var centre := site.nearby._center(key)
		selected = null
		_mark_destination(site.chunk.start_x+roundi(centre.x),site.chunk.start_z+roundi(centre.z))
		_report()
	_sync_pin()


func _current_point() -> bool:
	return grid!=null and not _loading_map() and _valid(field.text) and _wanted()==active \
		and (not has_destination or (location.text=="%.3f"%(destination_x*.001) and across.text=="%.3f"%(destination_z*.001)))


func _in_chunk() -> bool:
	var chunk := structure.chunk
	return chunk.seed_value==active and destination_x>=chunk.start_x and destination_x<chunk.start_x+chunk.span \
		and destination_z>=chunk.start_z and destination_z<chunk.start_z+chunk.span


func _sync_pin() -> void:
	pin.visible = not structure or not (structure.local_view or structure.walkthrough)
	if not pin.visible: return
	var tip := Vector2.INF
	var bounds := hud.map_rect()
	var message := "點選地形，再放大到都市與巨構"
	if structure:
		bounds = structure.hud.map_rect()
		message = "點選樓板  ·  Q 下層 / E 上層"
	if not grid:
		message = "正在載入地形…"
	elif has_destination:
		var coords := "X %.3f  Z %.3f km"%[destination_x*.001,destination_z*.001]
		if structure:
			var local := Vector3(Ring.along(destination_x-structure.chunk.start_x),0,destination_z-structure.chunk.start_z)
			if chosen_deck!=NO_DECK:
				local.y = chosen_deck.y
			else:
				if _in_chunk(): local.y = structure.overlay.landform.height(local.x,local.z)
				message = coords+"  ·  點選樓板"
			if structure.mode==2:
				var slice := structure.slice
				tip = slice.base+Vector2(local[2-structure.axis],-local.y)*slice.ratio
			else:
				tip = structure.camera.unproject_position(local)
		else:
			var pos := grid.local_xz(destination_x,destination_z)
			tip = camera.unproject_position(marker.position if marker.visible else Vector3(pos.x,0,pos.y))
			message = coords+"  ·  放大選樓板"
			# Blend the anchor along with the real deck as the city resolves.
			if chosen_deck!=NO_DECK and bridge.city and bridge.city.visible and bridge.opacity>0.:
				var city := bridge.city
				var deck := Vector3(Ring.along(destination_x-city.chunk.start_x),chosen_deck.y,destination_z-city.chunk.start_z)
				tip = tip.lerp(city.camera.unproject_position(deck),bridge.opacity)
		if chosen_deck!=NO_DECK:
			var key := chosen_deck
			message = "%s%02d  ·  Y %d m  ·  "%[String.chr(65+key.x),key.z+1,key.y]+coords
			if structure and _in_chunk() and structure.history.data and structure.history.data.fallen.has(key):
				message = "%s%02d  ·  Y %d m  ·  樓板已坍塌"%[String.chr(65+key.x),key.z+1,key.y]
	if structure and structure.volume.deck_count==0: message = "此分區沒有樓板，請移至其他都市群落"
	elif structure and not structure.nearby.can_pick(): message = "請切回立體視角並顯示樓板，以選擇樓板"
	elif not _current_point() and grid: message = "請確認種子和座標，等待預覽完成"
	pin.update_pin(message,tip,bounds)


func _report() -> void:
	if probe.is_empty():
		if grid: compass.locate("地圖中心",grid.x,grid.data.sample_at(grid.x,grid.z)[0],grid.z)
		detail.text = "點選色柱查詢樓層與高度，按「檢視巨構」檢查該區。" if towers.visible else "點選地表或輸入座標並按「前往」。放大至巨構並點選樓板，再「進入實景」。"
		return
	var x := destination_x
	var z := destination_z
	if selected and towers.visible:
		compass.locate("巨構取樣點",x,probe[0],z)
		detail.text = "樓板 %d 層    ·    最低 Y %d m    ·    最高 Y %d m    ·    距地 %.0f m"%[
			selected.floors.size(),selected.floors[0],selected.floors[-1],selected.height]
		return
	compass.locate("地表選點",x,probe[0],z)
	if urban.cities.button_pressed or urban.roads.button_pressed:
		var region := AtlasStructures.Volume.Routes.Urban.new(grid.data)
		var value := region.sample(x,z,probe)
		var label: String = region.NAMES[int(value.y)] if probe[0]>0. else "水域"
		if urban.loss.visible and urban.loss.button_pressed and value.z>0.: label += " · 斷裂"
		detail.text = "%s    ·    X %.3f   Z %.3f km    ·    群落強度 %.0f%%    ·    高程 %.0f m"%[label,x*.001,z*.001,value.x*100.,probe[0]]
		return
	detail.text = "X %.3f km    Z %.3f km       %s   %.1f %s     ·     高程 %.0f m"%[
		x*.001,z*.001,Ring.FIELDS[layer_id],probe[layer_id],Ring.UNITS[layer_id],probe[0]]


# Only one world has been surveyed.
func _check_trial() -> void:
	if not trial.button_pressed or field.text.to_int()==Ring.Trial.SEED: return
	trial.set_pressed_no_signal(false)
	trial_spots.hide()


func _edited(value: String) -> void:
	_cancel_zoom()
	_check_trial()
	status.text = "請重新預覽" if _valid(value) else "種子範圍 0 – 2147483647"


func _shift(direction: Vector2i) -> void:
	if not grid or not band.maps.has(direction): return
	if change or zooming(): _cancel_zoom()
	if pending:
		if shifting and shift_steps.size()<8: shift_steps.append(direction)
		return
	if not _valid(field.text) or _wanted()!=active:
		status.text = "請先重新預覽種子"
		return
	shifting = true
	var next := band.maps[direction]
	# Never hand the same unfinished grid to a second worker.
	if not band.meshes.has(direction): next = Grid.new(active,next.x,next.z,next.span)
	_request(next)


func _generate(level := -1) -> void:
	if level<0: level = grid.chunk.level if grid else 0
	if change or zooming(): _cancel_zoom()
	if pending: return
	if not _valid(field.text):
		_edited(field.text)
		return
	for edit in [location,across]:
		if not edit.text.is_valid_float() or not is_finite(edit.text.to_float()) or absf(edit.text.to_float())>Ring.LENGTH*.001:
			status.text = "請檢查區內座標"
			return
	_check_trial()
	cache.ready.clear()
	var x := Ring.along(roundi(location.text.to_float()*1000.))
	var z := Ring.across(roundi(across.text.to_float()*1000.))
	if grid or has_destination:
		requested_point = [x,z]
	_request(Grid.new(_wanted(),x,z,Ring.WIDTH>>level))


func _request(next: Grid) -> void:
	_following = false
	stream.cancel()
	_prefetch_delay = -1.
	pending = Edges.Band.new(next,band)
	status.text = "計算分布中…"
	_set_loading(true)
	cache.request(pending)


func _set_loading(loading: bool) -> void:
	for n in panel.find_children("*","Button",true,false):
		if not n in buttons: n.disabled = loading
	for edit in [field,location,across]: edit.editable = not loading
	open_structure.disabled = loading


# A same-scale crossing changes the local origin, not the world point under
# the cursor. Promote a resident side immediately, then fill only the new rim.
func _follow_pan() -> void:
	if not grid or pending or structure: return
	var z := clampf(pan.z,(-Ring.HALF-grid.z)*Grid.SIZE/grid.span,(Ring.HALF-grid.z)*Grid.SIZE/grid.span)
	if z!=pan.z:
		pan.z = z
		_orbit()
	var d := Vector2i(floori(pan.x/Grid.SIZE+.5),floori(pan.z/Grid.SIZE+.5))
	if not grid.chunk.neighbour(Vector2i(0,d.y)): d.y -= 1
	_following = d!=Vector2i.ZERO
	if not _following:
		# A fast fling can skip past the entire halo, then reverse before
		# the destination is ready. Complete the visible rim in that case.
		if stream.requested and stream.requested!=band:
			stream.cancel()
			if band.meshes.size()<band.maps.size():
				band = Edges.Band.new(grid,band,band.radius)
				stream.request(band)
		return
	var chunk := grid.chunk.neighbour(d)
	if not chunk: return
	var next: Edges.Band = stream.requested
	if not next or next.center.chunk.key!=chunk.key:
		if band.maps.has(d) and not band.meshes.has(d) and stream.requested==band and maxi(absi(d.x),absi(d.y))<=1 and band.radius==1:
			return # The next tile will be promoted as soon as its mesh arrives.
		next = cache.ready.get(grid.span)
		if not next or next.center.chunk.key!=chunk.key or next.radius==0:
			next = Edges.Band.new(Grid.new(active,chunk.center_x(),chunk.center_z(),grid.span),band,band.radius)
		stream.cancel()
		if next.meshes.size()<next.maps.size(): stream.request(next)
	if not next.meshes.has(Vector2i.ZERO): return
	_following = false
	_prefetch_delay = -1.
	cache.cancel()
	_publish(next)


func _stream_tiles() -> void:
	var target := stream.requested
	var count := target.meshes.size() if target else 0
	var done := stream.poll()
	if target and target==band and (count!=band.meshes.size() or done==band):
		edges.display(band)
		_side_overlays()
		if has_destination:
			var point := grid.local_xz(destination_x,destination_z)
			if _map_at(point) and location.text=="%.3f"%(destination_x*.001) and across.text=="%.3f"%(destination_z*.001):
				_mark_destination(destination_x,destination_z)
	if done and done.center.data.world_seed==active:
		cache.ready[done.center.span] = done
		stream.ready.clear()
		if done==band and done.radius==1 and _goal_m<=0.: _schedule_prefetch(canvas.size*.5)
	elif target and not stream.requested and not done:
		status.text = "周圍地形取樣失敗，請重新預覽"
	if _following: _follow_pan()
	if band and not pending and not stream.requested and not structure and not _following \
			and band.radius<Edges.RADIUS and band.meshes.size()==band.maps.size():
		# Do not mutate a published cache entry while sampling its outer ring.
		band = Edges.Band.new(grid,band,band.radius+1)
		stream.request(band)
		edges.display(band)
		_side_overlays()
	var work := pending if pending else stream.requested
	var action := ""
	if change:
		action = "細化地形" if change.level>grid.chunk.level else "載入較大範圍"
	elif not pending and grid and _goal_m>0. and cache.requested and _desired_level()!=grid.chunk.level:
		work = cache.requested
		action = "細化地形" if _desired_level()>grid.chunk.level else "載入較大範圍"
	progress.update_tiles(camera,grid,work,relief,action)


func _map_height_m() -> float:
	# These cameras keep the vertical span, regardless of window aspect.
	if structure:
		if structure.mode==2: return structure.slice.size.y/structure.slice.ratio
		return structure.camera.size
	if _returning and bridge.city: return bridge.city.camera.size
	return camera.size*grid.span/Grid.SIZE if grid else 0.


func _update_meter(delta: float) -> void:
	cache_label.visible = not structure or (not structure.local_view and not structure.walkthrough)
	if not cache_label.visible: return
	_meter_delay -= delta
	if _meter_delay<=0.:
		_meter_delay = .4
		var seen := {}
		var total := cache.estimated_bytes(band,stream.requested,seen)+urban.estimated_bytes(seen)
		var city := structure if structure else bridge.city
		if city: total += city.stream.estimated_bytes()
		_cache_text = "快取  約 %.1f MiB"%(total/1048576.)
	# Scale follows the rendered frame, independently of the cache polling interval.
	var metres := _map_height_m()
	if metres<=0.:
		cache_label.text = _cache_text
		return
	var span := "%.3f km"%(metres*.001) if metres>=1000. else "%.1f m"%metres
	var per_pixel := metres/maxi(get_window().size.y,1)
	var scale_text := "%.2f m/px"%per_pixel if per_pixel<1000. else "%.3f km/px"%(per_pixel*.001)
	cache_label.text = "縱向視野  %s\n尺度  %s\n%s"%[span,scale_text,_cache_text]


func _process(delta: float) -> void:
	_navigate(delta)
	_advance_zoom(delta)
	_update_meter(delta)
	_sync_time()
	_sync_pin()
	var count := pending.meshes.size() if pending else 0
	cache.poll()
	if not grid and pending and pending.meshes.size()!=count:
		terrain.mesh = pending.meshes.get(Vector2i.ZERO)
		edges.display(pending)
	_stream_tiles()
	if structure:
		if bridge.city==structure: bridge.sync_ground(self)
	elif grid and not _returning:
		bridge.advance(self,delta)
	if pending and cache.ready.get(pending.center.span)==pending:
		if not _can_publish(): return
		_publish()
		while not shift_steps.is_empty() and not pending:
			_shift(shift_steps.pop_front())
	elif pending and not cache.requested:
		pending = null
		change = null
		_cancel_zoom()
		shifting = false
		shift_steps.clear()
		requested_point.clear()
		_set_loading(false)
		status.text = "取樣失敗，請重新預覽"
	if _prefetch_delay>=0.:
		_prefetch_delay -= delta
		if _prefetch_delay<=0. and not pending and not structure:
			_resample(_prefetch_cursor,_prefetch_level,true)


func _sync_time() -> void:
	if structure and (structure.walkthrough or structure.local_view): return
	var header := hud.header
	var target := canvas
	var x := grid.x if grid and not marker.visible else destination_x
	var z := grid.z if grid and not marker.visible else destination_z
	if structure:
		var volume := structure.volume
		var p := structure.pan+Vector3(volume.HALF,0,volume.HALF)
		header = structure.hud.header
		target = structure.canvas
		x = Ring.along(volume.x-volume.HALF+roundi(p.x))
		z = Ring.across(volume.z-volume.HALF+roundi(p.z))
	if time_bar.get_parent()!=header:
		time_bar.reparent(header,false)
	var clock = timeline.clock
	clock.set_ring_position(x,z)
	time_button.text = "%s  %s  %.0f%%"%["Ⅱ" if timeline.playing else "▶",clock.format_time(clock.local_seconds,true),clock.daylight*100.]
	if structure:
		target.self_modulate = Color("#687fab").lerp(Color.WHITE,sqrt(clock.daylight))
	if grid and canvas.visible:
		var model = clock.array_model
		var center: float = fposmod(clock.seconds+model.phase_seconds(grid.x),clock.DAY)
		var per_unit: float = clock.DAY*model.sectors*grid.span/Ring.LENGTH/Grid.SIZE
		var angle: float = TAU*(fposmod(clock.seconds/clock.DAY,model.YEAR_DAYS)-model.WINTER_MID)/model.YEAR_DAYS
		var schedule := Vector4(angle,TAU/(model.YEAR_DAYS*clock.DAY),model.winter,model.summer)
		for shader in [surface,edges.shade]+side_layers:
			shader.set_shader_parameter("aperture",Vector3(center,per_unit,model.transit))
			shader.set_shader_parameter("schedule",schedule)


func _publish(panned: Edges.Band = null) -> void:
	var ready_band := panned if panned else pending
	var next := ready_band.center
	pending = null
	var zoom := change
	change = null
	if not panned:
		_following = false
		stream.cancel()
		if zoom:
			# The zoom queue only samples the target. A separate, replaceable
			# job owns both rings, so no neighbour can block a scale change.
			cache.ready[grid.span] = band.snapshot()
			ready_band = Edges.Band.new(next,ready_band,Edges.RADIUS)
			stream.request(ready_band)
	if zoom or panned:
		ready_band.cover_gaps(cache.ready,LAST_LEVEL)
	if not zoom: _anchor.clear()
	if not zoom and not panned:
		_end_orbit()
		_set_loading(false)
	if panned:
		lod.begin(band,terrain,edges,towers,camera,1.)
		var delta := grid.local_xz(next.x,next.z)
		var offset := Vector3(delta.x,0,delta.y)
		pan -= offset
		if orbit_pivot.is_finite(): orbit_pivot -= offset
	elif zoom:
		# Both maps span ten local units. Keep metres per pixel constant across the swap.
		lod.begin(band,terrain,edges,towers,camera,float(next.span)/grid.span)
		camera.size *= float(grid.span)/next.span
		var p := zoom.point
		var anchor := Vector3(p.x,next.height_at(p)*relief,p.y)
		if orbit_pivot.is_finite(): orbit_pivot = anchor
		else: pan += anchor-camera.project_position(zoom.cursor,24.)
	elif not shifting and (not grid or grid.x!=next.x or grid.z!=next.z or grid.span!=next.span):
		pan = Vector3.ZERO
	var moved_band := shifting or panned!=null
	shifting = false
	grid = next
	var old_relief := relief
	_scale_height()
	if zoom and relief!=old_relief:
		pan.y += next.height_at(zoom.point)*(relief-old_relief)
	urban.display(grid)
	band = ready_band
	edges.display(band)
	_show_rivers()
	_side_overlays()
	for d: Vector2i in navigation.arrows:
		var button := navigation.arrows[d]
		button.disabled = not band.maps.has(d)
		button.mouse_default_cursor_shape = CURSOR_ARROW if button.disabled else CURSOR_POINTING_HAND
		button.tooltip_text = "已到環帶邊界" if button.disabled else "往 %s 移動 %.3f km"%[button.label,grid.span*.001]
	_orbit()
	if grid.data.world_seed!=active and not requested_point.is_empty(): chosen_deck = NO_DECK
	active = grid.data.world_seed
	terrain.mesh = band.meshes[Vector2i.ZERO]
	marker.hide()
	selected = null
	probe.clear()
	towers.display(grid,quick.button_pressed)
	if _returning:
		_returning = false
		lod.finish()
		bridge.sync_ground(self)
		_anchor.clear()
		var hit := _hit_at(_cursor)
		if hit:
			_anchor = [grid.x+roundi(hit.point.x*grid.span/Grid.SIZE),grid.z+roundi(hit.point.z*grid.span/Grid.SIZE)]
	_report()
	status.text = "種子  %d    ·    v%d"%[Ring.plain(active),Ring.VERSION]
	location.text = "%.3f"%(grid.x*.001)
	if absi(Ring.wall_offset(grid.x))==grid.span>>1: status.text = "沿環接縫   ·   ±X 隔牆"
	across.text = "%.3f"%(grid.z*.001)
	if not requested_point.is_empty():
		if destination_x!=requested_point[0] or destination_z!=requested_point[1]: chosen_deck = NO_DECK
		has_destination = true
		destination_x = requested_point[0]
		destination_z = requested_point[1]
		requested_point.clear()
	if has_destination:
		var point := grid.local_xz(destination_x,destination_z)
		if _map_at(point)!=null:
			_mark_destination(destination_x,destination_z)
		elif panned or zoom or chosen_deck!=NO_DECK:
			location.text = "%.3f"%(destination_x*.001)
			across.text = "%.3f"%(destination_z*.001)
		else:
			has_destination = false
		if marker.visible and not zoom and not moved_band:
			pan = marker.position
			if entry_cursor!=Vector2.INF:
				if not hud.map_rect().has_point(entry_cursor): hud.toggle.button_pressed = true
				pan += camera.basis*Vector3(size.x*.5-entry_cursor.x,entry_cursor.y-size.y*.5,0.)*camera.size/size.y
				entry_cursor = Vector2.INF
			_orbit()
		_report()
	_sync_time()
	summary.text = "L%d   X %d   Z %d\n取樣間距  %.3f km"%[grid.chunk.level,grid.chunk.ix,grid.chunk.iz,grid.span*.001/Grid.N]
	if (zoom or panned) and lod.visible: lod.align(camera)
	var direction := _desired_level()-grid.chunk.level if zoom else 1
	_schedule_prefetch(zoom.cursor if zoom else canvas.size*.5,.05,direction if direction else 1)


func _enter_city() -> bool:
	if _loading_map() or not _valid(field.text) or _wanted()!=active:
		status.text = "請先重新預覽種子"
		return true
	if _anchor.is_empty():
		var hit := _hit_at(_cursor)
		if not hit: return true
		_anchor = [grid.x+roundi(hit.point.x*grid.span/Grid.SIZE),grid.z+roundi(hit.point.z*grid.span/Grid.SIZE)]
	var tile := Ring.Chunk.new(active,_anchor[0],_anchor[1],Structure.Volume.SPAN)
	if not bridge.city or bridge.city.chunk.key!=tile.key or bridge.opacity<1.: return false
	bridge.activate(self)
	return true


func _zoom_back(event: InputEventMouseButton) -> void:
	var site := structure
	if not site: return
	if time_bar.get_parent()!=hud.header: time_bar.reparent(hud.header,false)
	var from_atlas := bridge.city==site
	bridge.stage(self,site)
	bridge.opacity = 1.
	structure = null
	_show_atlas()
	bridge.sync_ground(self)
	_anchor.clear()
	_cursor = event.position
	var pos := site.camera.project_position(_cursor,12000.)
	var x := Ring.along(site.volume.x+roundi(pos.x)-site.volume.HALF)
	var z := Ring.across(site.volume.z+roundi(pos.z)-site.volume.HALF)
	var scale := site.camera.size
	# Direct entry or a long trip can leave the original atlas far behind.
	# Hold the live city over it until its own terrain band is available.
	if grid.chunk.level!=LAST_LEVEL or not _map_at(grid.local_xz(x,z)):
		_anchor = [x,z]
		_returning = true
		_goal_m = scale*pow(.85,-event.factor if event.factor>0. else -1.)
		_resample(_cursor,LAST_LEVEL)
	else:
		_scale_height()
		if from_atlas and marker.visible and camera.unproject_position(marker.position).distance_to(_cursor)<.5:
			_anchor = [destination_x,destination_z]
		_wheel(event)


func _show_atlas() -> void:
	hud.show()
	navigation.show()
	canvas.show()
	ruler.show()
	locator.show()
	progress.modulate.a = 1.


func _open_structure(cursor := Vector2.INF) -> void:
	if not grid or _loading_map() or structure: return
	if not _valid(field.text) or _wanted()!=active:
		status.text = "請先重新預覽種子"
		return
	var on_marker := marker.visible and cursor.distance_to(camera.unproject_position(marker.position))<14.
	if cursor!=Vector2.INF and not on_marker and not _pick_cursor(cursor): return
	_cancel_zoom()
	var point := probe_at
	if probe.is_empty():
		# Prefer high potential near the centre. Do not invent buildings in a barren region.
		var best := 0.
		point = Vector3.ZERO
		var fields: PackedColorArray = grid.arrays[Mesh.ARRAY_COLOR]
		for i in grid.points.size():
			var p := grid.points[i]
			var score := fields[i].g-.12*Vector2(p.x,p.z).length()
			if p.y>0 and score>best:
				best = score
				point = p
	var x := grid.x+roundi(point.x*grid.span/Grid.SIZE)
	var z := grid.z+roundi(point.z*grid.span/Grid.SIZE)
	if has_destination:
		x = destination_x
		z = destination_z
	bridge.clear()
	structure = Structure.new()
	add_child(structure)
	move_child(cache_label,-1)
	move_child(pin,-1)
	hud.hide()
	navigation.hide()
	canvas.hide()
	bridge.connect_view(self,structure)
	structure.setup(self,grid.data,x,z,not has_destination and probe.is_empty())
	if cursor!=Vector2.INF:
		var elevation := float(selected.floors[-1]) if selected else NAN
		structure.focus_at_cursor(cursor,yaw,tilt,x,z,elevation)


func close_structure() -> void:
	if not structure: return
	if time_bar.get_parent()!=hud.header:
		time_bar.reparent(hud.header,false)
	if structure.walkthrough:
		structure.close_walkthrough()
		return
	if structure.local_view:
		structure.close_local()
		return
	if bridge.city==structure:
		# Esc exits directly, retaining the local map, rotation and the
		# last picked location. A second wheel entry can reuse this stream.
		if structure.mode==0:
			bridge.stage(self,structure)
			bridge.opacity = 0.
			structure.hide()
		else:
			bridge.clear()
		_cancel_zoom()
		camera.size = Grid.SIZE
		_scale_height()
		if marker.visible: pan = marker.position
		_orbit()
	else:
		structure.hide()
		structure.queue_free()
	structure = null
	_show_atlas()
	open_structure.grab_focus()
	_schedule_prefetch(canvas.size*.5)


func _exit_tree() -> void:
	bridge.close()
	stream.close()
	cache.close()

extends Node3D
## Street detail inside the volume's existing SubViewport. Coordinates are
## always local to the current 4096 m volume, with absolute deck elevations.
const View := preload("res://scripts/viewer/structure/deck_mesh.gd")
const Overlay := preload("res://scripts/viewer/structure/district_overlay.gd")
const Space := View.Space
const BAY := View.B
const NONE := Vector3i(-1,-1,-1)
const MapView := preload("res://scripts/world/map/map_view.gd")
const ENTER := MapView.STREET
const EXIT := MapView.STREET_EXIT
const SKYLINE_ENTER := MapView.SKYLINE
const SKYLINE_EXIT := MapView.SKYLINE_EXIT
const CAPACITY := 32
signal floor_chosen(key: Vector3i)
var host
var enabled := false
var context_enabled := false
var skyline := MultiMeshInstance3D.new()
var _worker := Thread.new()
var cells: Dictionary[Vector3i,View] = {}
var pending: Array[Vector3i] = []
var _late: Array[Vector3i] = [] # Drawn without their old streets so far.
var selected := NONE
var target := NONE
var _levels: Array[int] = []
var _plates := {}
var _dirty := false
var _cursor := Vector2.INF
var _cooldown := 0.
var card := preload("res://scripts/viewer/structure/deck_inspector.gd").new()
var label := card.label
var tower_mesh := View.new()
var plot := -1
var _pointed_plot := -1
var _upper := ShaderMaterial.new()
var _ceiling := INF
var outline := Control.new()
var toggle := CheckBox.new()


func setup(preview, panel: Control) -> void:
	host = preview
	add_child(skyline)
	add_child(tower_mesh)
	tower_mesh.hide()
	var shader := ShaderMaterial.new()
	shader.shader = preload("res://shaders/viewer/local_space.gdshader")
	skyline.material_override = shader
	toggle.text = "近距離樓板細節"
	toggle.tooltip_text = "拉近時自動顯示街巷與連橋。單擊鎖定樓板，再點一次解除。"
	toggle.button_pressed = true
	toggle.toggled.connect(func(_value): follow())
	panel.add_child(toggle)
	_upper.shader = preload("res://shaders/viewer/upper_decks.gdshader")
	card.setup(self)
	host.hud.info.add_child(card)
	card.clear_route()
	card.minimum_size_changed.connect(_fit_info)
	card.visibility_changed.connect(_fit_info)
	host.hud.resized.connect(_fit_info)
	host.canvas.add_child(outline)
	outline.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	outline.mouse_filter = Control.MOUSE_FILTER_IGNORE
	outline.draw.connect(_draw_selection)
	host.canvas.resized.connect(follow)
	host.canvas.mouse_exited.connect(point.bind(Vector2.INF))
	set_process(false)


func _fit_info() -> void:
	var height: float = host.hud.size.y-host.Hud.TOP-host.Hud.EDGE
	if card.visible: height -= card.get_combined_minimum_size().y+10.
	host.compass.visible = height>=host.compass.custom_minimum_size.y
	if host.compass.visible: height -= host.compass.custom_minimum_size.y+10.
	host.inset.visible = not host.blocks.visible and (not card.visible or height>=host.inset.get_combined_minimum_size().y)
	host.city_inset.visible = host.blocks.visible and (not card.visible or height>=host.city_inset.custom_minimum_size.y)


func clear_cells(clear_context := true) -> void:
	for cell in cells.values():
		cell.hide()
		cell.queue_free()
	cells.clear()
	pending.clear()
	_late.clear()
	if clear_context:
		skyline.multimesh = null
		_levels.clear()
		_plates.clear()
	_lock(NONE)
	card.net = null
	card.links.clear()
	target = NONE
	card.hide()
	outline.queue_redraw()
	_dirty = true
	_cooldown = 0.


func can_pick() -> bool:
	return host.mode==0 and host.frame.visible and not host.networks.button_pressed \
		and (not host.history.visible or host.history.channel.selected==host.history.CITY)


func follow() -> void:
	if not host.volume: return
	var previous := selected
	var wanted := toggle.button_pressed and can_pick()
	var context: bool = wanted and not host.blocks.visible and not host.history.visible
	context = context and host.camera.size<=(SKYLINE_EXIT if context_enabled else SKYLINE_ENTER)
	wanted = wanted and host.camera.size<=(EXIT if enabled else ENTER)
	if context!=context_enabled:
		context_enabled = context
		clear_cells()
		# The zoning annotation is taller than the real slab and would bury streets.
		if host.overlay.enabled and not host.blocks.visible and not host.history.visible:
			host._build_frame()
	if wanted!=enabled:
		enabled = wanted
		clear_cells(not context_enabled)
	# The floor lock belongs to the map, not the lifetime of a street mesh.
	if previous!=NONE and selected==NONE and can_pick():
		if _plates.is_empty(): _index()
		if _plates.has(previous):
			target = previous
			_lock(previous)
	set_process(enabled or context_enabled or _worker.is_started())
	if enabled:
		_dirty = true
		outline.queue_redraw()


func _index() -> void:
	var elevations := {}
	if host.history.visible:
		for i in host.history.forms:
			var key: Vector3i = host.history.keys[i]
			_plates[key] = host.history.forms[i].plan
			elevations[key.y] = true
	else:
		for i in host.deck_keys.size():
			var key: Vector3i = host.deck_keys[i]
			_plates[key] = host.plate_forms[i].plan if host.blocks.visible else null
			if not host.blocks.visible and host.volume.has_cutout(key):
				var shape := PackedVector2Array()
				for p in host.volume.deck_outline(key): shape.append(p+Vector2(key.x,key.z)*BAY)
				_plates[key] = shape
			elevations[key.y] = true
	_levels.assign(elevations.keys())
	_levels.sort()
	_levels.reverse()


# The frontmost top surface along an orthographic ray. Check the real polygon
# so diagonal edges and breaches reveal the next visible deck through the gap.
func _pick(pixel: Vector2) -> Vector3i:
	var camera: Camera3D = host.camera
	var pos := camera.project_ray_origin(pixel)
	var ray := camera.project_ray_normal(pixel)
	return _deck_hit(pos,ray,selected.y if selected!=NONE else INF)


func _deck_hit(pos: Vector3, ray: Vector3, ceiling: float) -> Vector3i:
	for y in _levels:
		if y>ceiling: continue
		var at := pos+ray*((y-pos.y)/ray.y)
		var key := Vector3i(floori(at.x/BAY),y,floori(at.z/BAY))
		if not _plates.has(key): continue
		var p := Vector2(at.x,at.z)
		if _plates[key]!=null:
			if not Geometry2D.is_point_in_polygon(p,_plates[key]): continue
		return key
	return NONE


func _pointer_key(pixel: Vector2) -> Vector3i:
	_pointed_plot = -1
	var key := _pick(pixel)
	# At a shallow angle the roof can project over a neighbouring bay.
	var camera: Camera3D = host.camera
	var pos := camera.project_ray_origin(pixel)
	var ray := camera.project_ray_normal(pixel)
	var best := INF if key==NONE else (key.y-pos.y)/ray.y
	for cell in cells.values():
		if selected!=NONE and cell.active.deck.key.y>selected.y: continue
		for i in cell.active.deck.plots.size():
			var lot: Space.Plot = cell.active.deck.plots[i]
			if host.blocks.visible and not host.blocks.shown[lot.site.kind]: continue
			for part in lot.site.parts:
				var hit = part.intersects_ray(pos,ray)
				if hit==null: continue
				var distance := pos.distance_to(hit)
				if distance<best:
					best = distance
					key = lot.site.key
					_pointed_plot = i
	return key


func _window() -> void:
	var size: Vector2 = host.canvas.size
	var center := size*.5
	var keys := {}
	# Sample projected surfaces rather than a square on an assumed ground plane.
	# This keeps several elevations in view even at oblique angles.
	var steps := Vector2i((size*host.camera.size/size.y/112.).ceil()).clampi(4,24)
	for z in steps.y+1:
		for x in steps.x+1:
			var pixel := size*Vector2(x,z)/Vector2(steps)
			var key := _pick(pixel)
			if key==NONE: continue
			var distance := pixel.distance_squared_to(center)
			keys[key] = minf(distance,keys.get(key,INF))
	var middle := _pick(center)
	if middle!=NONE: keys[middle] = 0.
	if _cursor.is_finite():
		var hovered := _pointer_key(_cursor)
		if hovered!=NONE: keys[hovered] = -1.
	if selected!=NONE:
		var marker: Vector2 = host.camera.unproject_position(_center(selected))
		if keys.has(selected) or Rect2(Vector2.ZERO,size).grow(8.).has_point(marker):
			keys[selected] = -2.
		else:
			_lock(NONE)
			_window()
			return
	var ordered := keys.keys()
	ordered.sort_custom(func(a,b): return keys[a]<keys[b])
	ordered.resize(mini(CAPACITY,ordered.size()))
	for key in cells.keys():
		if key not in ordered:
			cells[key].queue_free()
			cells.erase(key)
	pending.clear()
	for key in ordered:
		if not cells.has(key): pending.append(key)
	target = ordered[0] if not ordered.is_empty() else NONE
	_describe()
	_dirty = false
	_cooldown = .08


# DistrictPlan has already sampled its halo. Read it without modifying the
# parent's graph cache. Only publish finished data for the very same plan.
static func _prepare(plan: Overlay.Plan, city: Space.City) -> Space.History:
	if not city:
		var graphs := {}
		for i in 4: graphs[i] = Space.Net.new(plan,i)
		city = Space.City.new(plan,graphs)
	return Space.History.new(city,city.built_networks)


func _accept(data: Space.History) -> void:
	if data.city.plan!=host.overlay.plan or host.history.data: return
	if host.blocks.data and host.blocks.data!=data.city: return
	if not host.blocks.data:
		host.blocks.data = data.city
		host.cache.merge(data.city.built_networks)
	host.history.load_city(data.city,host.cache,data)
	if context_enabled: host._build_facilities()


func _exit_tree() -> void:
	if _worker.is_started(): _worker.wait_to_finish()
	if host.history.data: host.history.data.city.grown.leave()


func _silhouettes() -> void:
	var batch := MultiMesh.new()
	batch.transform_format = MultiMesh.TRANSFORM_3D
	batch.use_colors = true
	batch.mesh = BoxMesh.new()
	var city: Space.City = host.blocks.data
	var count := 0
	for site in city.sites:
		if _plates.has(site.key): count += site.parts.size()
	batch.instance_count = count
	var i := 0
	for site in city.sites:
		if not _plates.has(site.key): continue
		var ink: Color = View.Blocks.COLORS[site.kind].lerp(Color("#415767"),.65)
		for part in site.parts:
			batch.set_instance_transform(i,Transform3D(Basis.from_scale(part.size),part.get_center()))
			batch.set_instance_color(i,ink)
			i += 1
	skyline.multimesh = batch


func _process(delta: float) -> void:
	if _worker.is_started() and not _worker.is_alive():
		_accept(_worker.wait_to_finish())
		if not enabled and not context_enabled: set_process(false)
	if not host.stage.visible or not is_visible_in_tree() or not (enabled or context_enabled): return
	if _plates.is_empty(): _index()
	if _plates.is_empty():
		_dirty = false
		set_process(_worker.is_started())
		return
	if not host.history.data and not _worker.is_started():
		var task := _prepare.bind(host.overlay.plan,host.blocks.data)
		if _worker.start(task,Thread.PRIORITY_LOW)!=OK: _accept(task.call())
	if context_enabled and not skyline.multimesh and host.blocks.data: _silhouettes()
	if not enabled: return
	_cooldown -= delta
	if _dirty and _cooldown<=0.:
		if host.canvas.size.y<1.: return
		_window()
	if not host.history.data: return
	if pending.is_empty():
		_old_streets()
		return
	var deadline := Time.get_ticks_usec()+3000
	while not pending.is_empty():
		var key: Vector3i = pending.pop_front()
		load_cell(key)
		if key==target: _describe()
		if Time.get_ticks_usec()>=deadline: break


func load_cell(key: Vector3i) -> View:
	if not cells.has(key):
		var view := View.new()
		add_child(view)
		var routes := View.Routes.new(Space.new(host.history.data,key))
		_draw_cell(view,routes)
		cells[key] = view
	return cells[key]


func _draw_cell(view: View, routes: View.Routes) -> void:
	var city: Space.City = host.history.data.city
	var key := routes.deck.key
	var whole := city.grown.ready(city,key)
	view.populate(routes,host.history.visible and host.history.after,host.blocks.shown if host.blocks.visible else [],whole)
	if not whole: _late.append(key)


# Workers find the streets of old quarters. One bay a frame gets them.
func _old_streets() -> void:
	var city: Space.City = host.history.data.city
	for key: Vector3i in _late.duplicate():
		if cells.has(key) and not city.grown.ready(city,key): continue
		_late.erase(key)
		if not cells.has(key): continue
		_draw_cell(cells[key],cells[key].active)
		return


func focus(key: Vector3i, building: Space.City.Site) -> void:
	if _plates.is_empty(): _index()
	if not _plates.has(key): return
	target = key
	var cell := load_cell(key)
	var idx := -1
	if building:
		for i in cell.active.deck.plots.size():
			if cell.active.deck.plots[i].site==building: idx = i
	card.clear_route()
	_lock(key,idx)
	_window()
	floor_chosen.emit(selected)
	_report()


# Pin the floor beneath the traveller without snapping the camera to its centre.
func follow_position(at: Vector3) -> void:
	if not enabled: return
	_cursor = Vector2.INF
	var ceiling := at.y+.25 # Allow a small landing tolerance.
	if host.blocks.visible and host.blocks.level!=-1:
		var bay = host.volume.cell_at(floori(at.x/BAY),floori(at.z/BAY))
		var level := -1
		for y in bay.floors:
			if y<=ceiling and (level==-1 or y>level): level = y
		if level!=host.blocks.level:
			var index: int = host.blocks.data.levels.find(level)+1
			host.level_box.select(index)
			host._level(index)
	if _plates.is_empty(): _index()
	var key := _deck_hit(at,Vector3.DOWN,ceiling)
	if key==selected and key==target: return
	target = key
	_lock(key)
	if key!=NONE:
		_report()
	else:
		if host.blocks.visible: host.city_inset.mark(NONE,null)
		if host.history.visible:
			host.history.selected = NONE
			host.history.details.text = ""
		host._readout("")
	_describe()


func _center(key: Vector3i) -> Vector3:
	return Vector3((key.x+.5)*BAY,key.y,(key.z+.5)*BAY)


func _heights(key: Vector3i) -> Array[int]:
	var list: Array[int] = []
	for y in host.volume.cell_at(key.x,key.z).floors:
		var p := Vector3i(key.x,y,key.z)
		if _plates.has(p) or (host.blocks.visible and host.blocks.level!=-1 and host.blocks.data.levels.has(y)):
			list.append(y)
	list.sort()
	return list


func _lock(key: Vector3i, index := -1) -> void:
	plot = index
	if selected==key: return
	card.clear_route()
	selected = key
	_ceiling = INF
	if key!=NONE:
		for y in _levels:
			if y>key.y: _ceiling = y-View.Volume.UNDERSIDE-1.
		_upper.set_shader_parameter("focus",_center(key))
		_upper.set_shader_parameter("focus_limit",_ceiling if is_finite(_ceiling) else 1e7)
	for material: ShaderMaterial in [host.mat,host.blocks.material,skyline.material_override]:
		material.set_shader_parameter("focus_limit",_ceiling if is_finite(_ceiling) else 1e7)
		material.next_pass = _upper if is_finite(_ceiling) else null
	_dirty = true
	_cooldown = 0.


func release_floor() -> void:
	_lock(NONE)
	floor_chosen.emit(NONE)
	if host.blocks.visible and host.blocks.level!=-1:
		host.level_box.select(0)
		host._level(0)
	if host.blocks.visible: host.city_inset.mark(host.city_inset.NONE,null)
	host._readout("")
	_describe()


# Allow a distant click without loading all streets or moving the camera.
func pin_overview(key: Vector3i) -> void:
	if not can_pick(): return
	if _plates.is_empty(): _index()
	if key==selected or not _plates.has(key): key = NONE
	target = key
	_lock(key)
	floor_chosen.emit(key)
	if key!=NONE: _report()
	else: host._readout("")


func step_height(direction: int) -> bool:
	if not can_pick() or target==NONE: return false
	var heights := _heights(target)
	var current := heights.find(target.y)
	if current<0: return false
	var next := current+direction
	if next>=0 and next<heights.size(): choose_height(heights[next])
	return true


func choose_height(y: int) -> void:
	if not can_pick() or target==NONE or y not in _heights(target): return
	var previous := target
	var key := Vector3i(target.x,y,target.z)
	if host.blocks.visible and host.blocks.level!=-1 and host.blocks.level!=y:
		var i: int = host.blocks.data.levels.find(y)+1
		host.level_box.select(i)
		host._level(i)
		_index()
	if not _plates.has(key): return
	target = key
	_lock(key)
	floor_chosen.emit(key)
	# Keep the orbit fixed unless the destination would leave the viewport.
	var pixel: Vector2 = host.camera.unproject_position(_center(key))
	if pixel.y<64. or pixel.y>host.canvas.size.y-100.:
		host.pan.y += key.y-previous.y
		host._orbit()
	if enabled: _window()
	if selected!=NONE: _report()


func site() -> Space.City.Site:
	if plot<0 or not cells.has(target): return null
	return cells[target].active.deck.plots[plot].site


func pick_plot(index: int, keep_route := false) -> void:
	if not cells.has(target): return
	if not keep_route: card.clear_route()
	_lock(target,index)
	floor_chosen.emit(selected)
	_report()
	_describe()


func _report() -> void:
	if host.blocks.visible: host.city_inset.mark(target,site())
	if host.history.visible: host.history.describe(target)
	if site(): host._readout(host.blocks.describe(site()))
	else: host._readout(host.overlay.describe(host.overlay.plan.parcels[target]))


func inspect_at(pixel: Vector2) -> bool:
	if not enabled: return false
	var key := _pointer_key(pixel)
	if not cells.has(key): return false
	var data := cells[key].active.deck
	var hit := data.plots[_pointed_plot].site if _pointed_plot>=0 else null
	if hit:
		focus(key,hit)
		card._inside()
	else:
		host.focus_deck(key,null)
	return true


# Use the same portal positions and landing pads as the street geometry.
func _pick_link(pixel: Vector2) -> bool:
	if not card.net or card.net.deck.key!=target: return false
	var camera: Camera3D = host.camera
	var tolerance := maxf(5.,View.Routes.WIDTH*.6*host.canvas.size.y/camera.size)
	for i in range(1,card.links.item_count):
		var link = card.links.get_item_metadata(i)
		var a: Vector3
		var b: Vector3
		if link is View.Routes.Bridge:
			a = link.a.door
			b = link.b.door
		else:
			a = link.center
			a.y = target.y
			b = a+Vector3.UP*(4. if target==link.hi else 26.)
		var closest := Geometry2D.get_closest_point_to_segment(pixel,camera.unproject_position(a),camera.unproject_position(b))
		if pixel.distance_to(closest)<=tolerance:
			card._select_route(i)
			return true
	return false


func point(pixel: Vector2, pin := false) -> void:
	if not enabled: return
	_cursor = pixel
	if not pin and selected!=NONE: return
	if pin and selected!=NONE and _pick_link(pixel): return
	if pin:
		card.clear_route()
		if _plates.is_empty(): _index()
	var key := _pointer_key(pixel) if pixel.is_finite() else NONE
	if pin:
		if selected==key and plot==_pointed_plot: _lock(NONE)
		else: _lock(key,_pointed_plot)
		floor_chosen.emit(selected)
	if key==NONE:
		if pin:
			target = NONE
			_describe()
		return
	if key==target and not pin: return
	target = key
	if not cells.has(key):
		_dirty = true
	_describe()


func _describe() -> void:
	outline.queue_redraw()
	card.visible = target!=NONE
	if target==NONE: return
	var net: View.Routes = cells[target].active if cells.has(target) else null
	card.display(target,_heights(target),net,plot)
	label.text = ("鎖定  " if selected!=NONE else "樓板  ")+"Y %d m"%target.y
	if not cells.has(target):
		label.text += "\n正在載入街區…"
		return
	var center := net.deck.history.built_roads.position(target)
	var height: float = target.y-host.overlay.landform.height(center.x,center.z)
	var lot := net.deck.history.city.plan.parcels[target] as Overlay.Plan.Parcel
	label.text += "   ·   離地 %.1f m"%height
	label.text += "\n%s  %d%%"%[Overlay.NAMES[lot.primary],lot.shares[0]]
	if host.volume.atria.has(target): label.text += "   ·   保留中庭"
	if selected!=NONE and is_finite(_ceiling): label.text += "   ·   上層淡化"
	label.text += "\n主樓 %d    連橋 %d    交通塔 %d"%[net.deck.plots.size(),net.bridges.size(),net.towers.size()]


func _draw_selection() -> void:
	if not cells.has(target): return
	var cell := cells[target]
	var form := cell._form(cell.active.deck.history,target)
	var points := PackedVector2Array()
	for p in form.outline: points.append(host.camera.unproject_position(p))
	if points.size()<2: return
	outline.draw_polyline(points,Color("#081723bb"),3.,true)
	outline.draw_polyline(points,View.MINT if selected!=NONE else View.GOLD,1.5,true)
	var building := site()
	if building:
		var corners := PackedVector2Array()
		for i in 8: corners.append(host.camera.unproject_position(building.bounds.get_endpoint(i)))
		outline.draw_polyline(Geometry2D.convex_hull(corners),View.GOLD,2.5,true)

	if selected!=NONE:
		_draw_route()


func _draw_route() -> void:
	if not card.bridge and not card.tower: return
	var camera: Camera3D = host.camera
	var line := PackedVector2Array()
	for p in card.path: line.append(camera.unproject_position(p))
	if line.size()>1:
		outline.draw_polyline(line,Color("#051724ec"),5.,true)
		outline.draw_polyline(line,View.MINT,2.,true)
	var ends := PackedVector3Array()
	var names := PackedStringArray()
	if card.bridge:
		for port in [card.bridge.a,card.bridge.b]:
			ends.append(port.door)
			names.append("%s %02dF"%[String.chr(65+port.plot),port.floor_id+1])
	else:
		for level in [card.tower.lo.y,card.tower.hi.y]:
			var p := card.tower.center
			p.y = level
			ends.append(p)
			names.append("%d m"%level)
	var ink := View.RED if line.is_empty() else View.GOLD
	var font := card.get_theme_default_font()
	for i in 2:
		var at := camera.unproject_position(ends[i])
		outline.draw_circle(at,6.,Color("#081723"))
		outline.draw_circle(at,4.,ink)
		var other := camera.unproject_position(ends[1-i])
		var top := at.y<other.y if absf(other.y-at.y)>2. else i==1
		var offset := Vector2(-32.,-34. if top else 10.)
		outline.draw_rect(Rect2(at+offset,Vector2(64,23)),Color("#081723ec"))
		outline.draw_string(font,at+offset+Vector2(0,16),names[i],HORIZONTAL_ALIGNMENT_CENTER,64,14,ink)

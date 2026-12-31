extends Node
## Snapshot the current terrain first, then fill the surrounding rings.
## Only the main thread binds textures and publishes completed neighbours.
signal neighbours_changed

const Grid := preload("res://scripts/viewer/atlas/ring_grid.gd")
const TerrainCache := preload("res://scripts/viewer/atlas/atlas_edges.gd").Recent
const RECENT_LIMIT := 48
const RECENT_BYTES := 96*1024*1024
const Routes := preload("res://scripts/world/ring/ground_routes.gd")
const Urban := Routes.Urban
const N := 256
const RoadMap := preload("res://scripts/viewer/atlas/atlas_roads.gd")
const MAX_DETAIL := RoadMap.LOCAL_SPAN
# Fade intervals in metres per screen pixel, independent of the tile LOD.
const FADE := [Vector2(1350,2300),Vector2(420,930),Vector2(145,330),Vector2(62,145),Vector2(25,62)]
const LABELS := ["貫穿主軸","城際公路","都市幹道","街道","出入路"]
const INKS := ["ffdf70","ff9e50","f5f3df","d4e6ef","aac3d1"]
var weights := PackedFloat32Array([0.,0.,0.,0.,0.])
var shown_grades := 0
const BLEND_SECONDS := .22
var cities := CheckBox.new()
var roads := CheckBox.new()
var loss := CheckButton.new()
var legend := RichTextLabel.new()
var card := PanelContainer.new()
var status := Label.new()
var material: ShaderMaterial
var grid: Grid
var worker := Thread.new()
var pending: Snapshot
var current: Snapshot
var cache: Array[Snapshot] = []
var previous: Snapshot
var blend := 1.
var _wanted: Dictionary[String,Grid] = {}
var _neighbours: Dictionary[String,Snapshot] = {}
var _prior_level: Dictionary[String,Snapshot] = {}
var _recent: Dictionary[String,Snapshot] = {}
var _recent_bytes := 0
var _neighbour_worker := Thread.new()
var _neighbour_job: Snapshot
var _neighbour_status := Label.new()


class Snapshot:
	var map: Grid
	var stop := Semaphore.new()
	var cover_ready := Semaphore.new()
	var cover: Image
	var roads: RoadMap
	var cover_texture: ImageTexture
	var total := 0
	var lost := 0
	var land := 0
	var highway_count := 0

	func _init(source: Grid) -> void:
		map = source

	func overlaps(target: Grid) -> bool:
		if map.data.world_seed!=target.data.world_seed: return false
		var span_sum := map.span+target.span
		return absi(Grid.Ring.along(map.x-target.x))*2<span_sum and absi(map.z-target.z)*2<span_sum

	# Local UV of the new tile's origin in this snapshot, then the ratio of spans.
	func projection(target: Grid) -> Vector3:
		var origin := map.local_xz(target.chunk.start_x,target.chunk.start_z)/Grid.SIZE+Vector2(.5,.5)
		return Vector3(origin.x,origin.y,float(target.span)/map.span)

	func upload_cover() -> void:
		if not cover_texture: cover_texture = ImageTexture.create_from_image(cover)

	func complete() -> bool:
		return cover!=null and (map.span>RoadMap.MAX_SPAN or (roads and (roads.table or roads.texture)))

	# RGB8 population mask on CPU and GPU, road vectors and the packed
	# RGBA32F road table. Read dimensions only; no texture readback.
	func overlay_bytes() -> int:
		var bytes := 0
		if cover: bytes += cover.get_width()*cover.get_height()*3
		if cover_texture: bytes += cover_texture.get_width()*cover_texture.get_height()*3
		if roads:
			for segments in roads.segments: bytes += segments.size()*16
			if roads.table: bytes += roads.table.get_width()*roads.table.get_height()*16
			if roads.texture: bytes += roads.texture.get_width()*roads.texture.get_height()*16
		return bytes

	func retained_bytes() -> int:
		return overlay_bytes()+map.points.size()*36

	func upload() -> void:
		upload_cover()
		if roads:
			roads.upload()
			# The packed float lookup table is the largest CPU-side object.
			# Keep the small original vectors for inspection after promotion.
			roads.table = null

	func build() -> void:
		var origin := map.chunk
		# The site and street caches are only used during generation.
		var region := Urban.new(map.data)
		var data := PackedByteArray()
		data.resize(N*N*3)
		var step := map.span/N
		var regional := map.span>RoadMap.MAX_SPAN
		var fields: PackedColorArray = map.arrays[Mesh.ARRAY_COLOR]
		var m := PackedFloat32Array([0.,0.,0.,0.,0.,0.])
		for j in N:
			if stop.try_wait(): return
			for i in N:
				var x := origin.start_x+i*step+(step>>1)
				var z := origin.start_z+j*step+(step>>1)
				# Interpolate height and climate on the same triangles as
				# the terrain, retaining the exact settlement noise at x,z.
				var idx := (j>>1)*Grid.SIDE+(i>>1)
				var u := .25 if i%2==0 else .75
				var v := .25 if j%2==0 else .75
				var a := idx if u+v<=1. else idx+Grid.SIDE+1
				var wa := absf(1.-u-v)
				var wb := minf(u,1.-v)
				var wc := minf(v,1.-u)
				m[0] = (map.points[a].y*wa+map.points[idx+1].y*wb+map.points[idx+Grid.SIDE].y*wc)/Grid.VERTICAL
				if m[0]<=0.: continue
				land += 1
				var climate := fields[a]*wa+fields[idx+1]*wb+fields[idx+Grid.SIDE]*wc
				m[3] = climate.g*100.
				m[4] = climate.b*100.
				m[5] = climate.a*100.
				var value := region.sample(x,z,m)
				if regional and value.y<Urban.CITY: continue
				if value.y>0.: total += 1
				if value.z>0.: lost += 1
				var p := (j*N+i)*3
				data[p] = roundi(value.x*255.)
				data[p+1] = int(value.y)*60
				if map.span<=MAX_DETAIL: data[p+2] = int(value.z)*255
		cover = Image.create_from_data(N,N,false,Image.FORMAT_RGB8,data)
		if stop.try_wait() or regional: return
		# From here on the worker only writes road data. The main thread
		# can already display the immutable mask and population counts.
		cover_ready.post()
		roads = RoadMap.new()
		roads.build(map,region,stop)
		highway_count = roads.count


func set_scale(metres_per_pixel: float) -> void:
	var count := 0
	for i in FADE.size():
		var interval: Vector2 = FADE[i]
		weights[i] = 1.-smoothstep(interval.x,interval.y,metres_per_pixel)
		if weights[i]>.05: count += 1
	material.set_shader_parameter("road_visibility",weights)
	if count!=shown_grades:
		shown_grades = count
		if grid and roads.button_pressed:
			_legend()
			if current and not pending: _notes(current)


func _legend() -> void:
	var keys := PackedStringArray()
	if cities.button_pressed:
		if grid.span<=RoadMap.MAX_SPAN:
			keys.append("[color=#47efd7]▧[/color] 小型都市       [color=#57bcff]▧[/color] 一般都市")
		keys.append("[color=#ba96ff]▧[/color] 大型都市       [color=#ff8074]▧[/color] 都市圈")
	if roads.button_pressed:
		var limit := 0 if grid.span>RoadMap.MAX_SPAN else 2 if grid.span>MAX_DETAIL else 5
		var line := ""
		for i in mini(limit,shown_grades):
			var key := "[color=#%s]━[/color] %s"%[INKS[i],LABELS[i]]
			line += key
			if i%2==1:
				keys.append(line)
				line = ""
			else: line += "       "
		if line!="": keys.append(line.strip_edges())
		if not limit or not shown_grades: keys.append("放大以查看主幹路網")
	legend.text = "\n".join(keys)


func setup(panel: VBoxContainer, target: ShaderMaterial, info: VBoxContainer) -> void:
	material = target
	set_process(false)
	var row := HBoxContainer.new()
	panel.add_child(row)
	cities.text = "都市群落"
	roads.text = "地表路網"
	cities.tooltip_text = "描邊及半透明填色標示都市群落。放大後顯示中小型都市。"
	roads.tooltip_text = "放大後依序顯示貫穿主軸、城際公路、都市幹道、街道和出入路。"
	for toggle in [cities,roads]:
		toggle.button_pressed = true
		row.add_child(toggle)
		toggle.toggled.connect(func(_on): display(grid))
	info.add_child(card)
	card.add_theme_stylebox_override("panel",preload("res://scripts/viewer/preview_hud.gd").style(Color("#0e222ee6"),12,9))
	card.hide()
	var contents := VBoxContainer.new()
	card.add_child(contents)
	legend.bbcode_enabled = true
	legend.fit_content = true
	legend.scroll_active = false
	legend.add_theme_font_size_override("normal_font_size",15)
	contents.add_child(legend)
	contents.add_child(HSeparator.new())
	contents.add_child(loss)
	loss.text = "疊加區域缺損"
	loss.tooltip_text = "橘色標出歷史斷裂。局部樓板另受支撐、荷載和侵蝕影響。"
	loss.hide()
	loss.toggled.connect(func(on): material.set_shader_parameter("show_loss",on))
	contents.add_child(status)
	status.add_theme_font_size_override("font_size",14)
	legend.add_theme_color_override("default_color",Color("#bfe4d8"))
	status.modulate = Color("#ffd399")
	contents.add_child(_neighbour_status)
	_neighbour_status.add_theme_font_size_override("font_size",14)
	_neighbour_status.modulate = Color("#aac6cc")
	_neighbour_status.hide()


func display(next: Grid) -> void:
	if grid!=next:
		# The host supplies a new, already resident tile set after display().
		_wanted.clear()
		_neighbour_status.hide()
		_rebase(next)
		# Keep an aligned parent or child live while the worker catches up.
		if previous and (not next or not previous.overlaps(next)): previous = null
		if current and next and current.overlaps(next) and (not previous or blend>=.5):
			previous = current
		if next and not previous and not _cached(next.chunk.key):
			previous = _underlay(next)
		current = null
		blend = 0. if previous else 1.
	grid = next
	var enabled := cities.button_pressed or roads.button_pressed
	card.visible = enabled
	loss.visible = cities.button_pressed and grid!=null and grid.span<=MAX_DETAIL
	if not enabled or not grid:
		_clear_neighbours()
		if pending: pending.stop.post()
		previous = null
		blend = 1.
		_bind_layers()
		return
	_legend()
	if not cities.button_pressed and grid.span>RoadMap.MAX_SPAN:
		# No routes at this extent. Avoid a full regional settlement pass.
		_clear_neighbours(false)
		if pending: pending.stop.post()
		previous = null
		blend = 1.
		_bind_layers()
		status.hide()
		return
	status.show()
	status.text = "正在計算群落與道路…" if grid.span<=RoadMap.MAX_SPAN else "正在計算大型群落…"
	if pending and pending.map!=grid: pending.stop.post()
	var saved := _cached(grid.chunk.key)
	if saved:
		if not cache.has(saved): _remember(saved)
		_unpin(grid.chunk.key)
		_neighbours.erase(grid.chunk.key)
		_show(saved)
		return
	_bind_layers()
	if pending: return
	# Crossing into the tile being generated promotes its existing job. Other
	# obsolete jobs stop cooperatively without delaying the new central tile.
	if _neighbour_job:
		if _neighbour_job.map.chunk.key==grid.chunk.key:
			var idle := worker
			worker = _neighbour_worker
			_neighbour_worker = idle
			pending = _neighbour_job
			_neighbour_job = null
			return
		_neighbour_job.stop.post()
	pending = Snapshot.new(grid)
	if worker.start(pending.build,Thread.PRIORITY_LOW)==OK: set_process(true)
	else:
		pending = null
		set_process(_neighbour_job!=null)
		status.text = "無法啟動背景取樣，請重新開啟圖層"


func _mode(snapshot: Snapshot) -> int:
	if not snapshot: return 0
	return int(cities.button_pressed) | (int(roads.button_pressed and snapshot.roads!=null)<<1)


func _cached(key: String) -> Snapshot:
	for saved in cache:
		if saved.map.chunk.key==key: return saved
	return _neighbours.get(key,_prior_level.get(key,_recent.get(key)))


func _unpin(key: String) -> void:
	if not _recent.has(key): return
	_recent_bytes -= _recent[key].retained_bytes()
	_recent.erase(key)


# Park only completed work that leaves the active and previous footprints.
# Dense road textures vary in size, so limit both payload and entry count.
func _park(saved: Snapshot) -> void:
	if not saved.cover_texture: return
	var key := saved.map.chunk.key
	_unpin(key)
	_recent[key] = saved
	_recent_bytes += saved.retained_bytes()
	while _recent.size()>RECENT_LIMIT or _recent_bytes>RECENT_BYTES:
		_unpin(_recent.keys()[0])


# Pass the terrain cache's identity set to also count grids held solely by
# these overlays. A snapshot promoted from a side can still be in cache.
func estimated_bytes(seen: Variant = null) -> int:
	var unique: Dictionary = {} if seen==null else seen
	var bytes := 0
	for saved: Snapshot in _neighbours.values()+_prior_level.values()+_recent.values()+cache+[current,previous]:
		if not saved or unique.has(saved): continue
		unique[saved] = true
		bytes += saved.overlay_bytes()
		if seen!=null: bytes += TerrainCache.measure(saved.map,null,unique)
	return bytes


# Retain the last completed footprint, not every visited tile. A reverse
# zoom restores the ring before any of its new terrain jobs have finished.
func _rebase(next: Grid) -> void:
	if not grid or not next or grid.data.world_seed!=next.data.world_seed:
		_recent.clear()
		_recent_bytes = 0
		_prior_level.clear()
		_neighbours.clear()
		cache.clear()
		return
	if current: _neighbours[grid.chunk.key] = current
	if grid.span!=next.span:
		var departing := _neighbours
		_neighbours = {}
		if not _prior_level.is_empty() and _prior_level.values()[0].map.span==next.span:
			_neighbours = _prior_level
			_prior_level = {}
		# Intermediate levels crossed while still sampling must not displace
		# the last usable set of textures.
		if not departing.is_empty():
			for saved in _prior_level.values(): _park(saved)
			_prior_level = departing
	for key: String in _neighbours.keys():
		var source := _neighbours[key].map
		if next.local_xz(source.x,source.z).length_squared()>8.*Grid.SIZE*Grid.SIZE:
			_park(_neighbours[key])
			_neighbours.erase(key)


# Prefer the closest complete covering parent. In the absence of one, show
# the largest intersecting child only within its projected UV footprint.
func _underlay(target: Grid) -> Snapshot:
	var best: Snapshot
	for candidate: Snapshot in _prior_level.values()+cache+_recent.values():
		if not candidate.cover_texture or not _mode(candidate): continue
		var span := candidate.map.span
		if span==target.span or not candidate.overlaps(target): continue
		if not best:
			best = candidate
		elif span>target.span:
			if best.map.span<target.span or span<best.map.span: best = candidate
		elif best.map.span<span:
			best = candidate
	return best


func _remember(result: Snapshot) -> void:
	cache.push_front(result)
	if cache.size()>3: cache.pop_back()


func _clear_neighbours(clear_prior := true) -> void:
	_wanted.clear()
	for saved in _neighbours.values(): _park(saved)
	_neighbours.clear()
	if clear_prior:
		for saved in _prior_level.values(): _park(saved)
		_prior_level.clear()
	_neighbour_status.hide()
	if _neighbour_job: _neighbour_job.stop.post()


# Tile geometry can arrive incrementally. A cropped parent preview must never
# be mistaken for full-resolution climate and development samples.
func set_neighbours(tiles: Array[Grid]) -> void:
	if not grid or not (cities.button_pressed or (roads.button_pressed and grid.span<=RoadMap.MAX_SPAN)):
		_clear_neighbours()
		return
	_wanted.clear()
	for tile in tiles:
		if not tile or tile.span!=grid.span or tile.data.world_seed!=grid.data.world_seed: continue
		if tile.resolution!=Grid.N or tile.progress()<1.: continue
		var distance := grid.local_xz(tile.x,tile.z).length_squared()
		if distance==0. or distance>8.*Grid.SIZE*Grid.SIZE: continue
		_wanted[tile.chunk.key] = tile
	# _wanted contains full terrain only. A restored overlay may still be
	# covering a provisional mesh, so prune by footprint in _rebase instead.
	for key in _wanted:
		if _neighbours.has(key): continue
		var saved := _cached(key)
		if saved:
			_unpin(key)
			saved.map = _wanted[key]
			saved.upload()
			_neighbours[key] = saved
	if _neighbour_job and not _wanted.has(_neighbour_job.map.chunk.key):
		_neighbour_job.stop.post()
	_next_neighbour()


func _next_neighbour() -> void:
	var count := 0
	for key in _wanted:
		if _neighbours.has(key): count += 1
	_neighbour_status.visible = count<_wanted.size()
	if not _neighbour_status.visible: return
	_neighbour_status.text = "鄰區圖層  %d / %d"%[count,_wanted.size()]
	if pending or not current or _neighbour_job: return
	var next: Grid
	var nearest := INF
	for key in _wanted:
		if _neighbours.has(key): continue
		var tile := _wanted[key]
		var distance := grid.local_xz(tile.x,tile.z).length_squared()
		if distance<nearest:
			nearest = distance
			next = tile
	if not next: return
	_neighbour_job = Snapshot.new(next)
	if _neighbour_worker.start(_neighbour_job.build,Thread.PRIORITY_LOW)==OK:
		set_process(true)
	else:
		_neighbour_job = null
		_neighbour_status.text = "鄰區圖層暫停"


func _poll_neighbour() -> void:
	if not _neighbour_job or _neighbour_worker.is_alive(): return
	_neighbour_worker.wait_to_finish()
	var result := _neighbour_job
	_neighbour_job = null
	var key := result.map.chunk.key
	if _wanted.has(key) and result.complete():
		result.upload()
		_neighbours[key] = result
		# set_neighbours() only updates demand. Publishing here avoids a
		# recursive callback when the host refreshes its material assignments.
		neighbours_changed.emit()
	_next_neighbour()


func neighbour_layer(map: Grid, base: ShaderMaterial) -> ShaderMaterial:
	if not (cities.button_pressed or roads.button_pressed): return base
	var saved := _cached(map.chunk.key)
	var fallback: Snapshot
	if not saved or not saved.cover_texture or not _mode(saved):
		saved = null
		fallback = _underlay(map)
		if not fallback: return base
	var side: ShaderMaterial = base.duplicate()
	_bind_snapshot(side,map,saved,fallback,0. if fallback else 1.)
	side.set_shader_parameter("road_visibility",weights)
	side.set_shader_parameter("show_loss",loss.button_pressed and map.span<=MAX_DETAIL)
	return side


func _bind_snapshot(target: ShaderMaterial, tile: Grid, active: Snapshot, old: Snapshot, mix_amount: float) -> void:
	target.set_shader_parameter("urban_mode",_mode(active))
	target.set_shader_parameter("prior_mode",_mode(old))
	target.set_shader_parameter("urban_blend",mix_amount)
	target.set_shader_parameter("urban_cover",active.cover_texture if active else null)
	target.set_shader_parameter("urban_roads",active.roads.texture if active and active.roads else null)
	if old: target.set_shader_parameter("prior_uv",old.projection(tile))
	target.set_shader_parameter("prior_cover",old.cover_texture if old else null)
	target.set_shader_parameter("prior_roads",old.roads.texture if old and old.roads else null)


func _bind_layers() -> void:
	_bind_snapshot(material,grid,current,previous,blend)
	if not current and not previous and pending and pending.map==grid and pending.cover_texture and cities.button_pressed:
		material.set_shader_parameter("urban_mode",1)
		material.set_shader_parameter("urban_cover",pending.cover_texture)
		if roads.button_pressed: status.text = "正在計算道路…"
		else: _notes(pending)


func _process(delta: float) -> void:
	if previous and current:
		blend = move_toward(blend,1.,minf(delta,.05)/BLEND_SECONDS)
		material.set_shader_parameter("urban_blend",blend)
		if blend==1.:
			previous = null
			_bind_layers()
	_poll_neighbour()
	if not pending and not previous and not _neighbour_job: set_process(false)
	if not pending: return
	if worker.is_alive():
		# Keep a complete, reprojected parent when changing LOD.
		if not previous and pending.map==grid and cities.button_pressed and pending.cover_ready.try_wait():
			pending.upload_cover()
			_bind_layers()
		return
	worker.wait_to_finish()
	_finish()


func _finish() -> void:
	var result := pending
	pending = null
	if result.complete() and grid and result.map.data.world_seed==grid.data.world_seed: _remember(result)
	if is_inside_tree(): display(grid)


func _show(result: Snapshot) -> void:
	current = result
	current.map = grid
	current.upload()
	if previous==current:
		previous = null
		blend = 1.
	_bind_layers()
	if previous: set_process(true)
	_notes(result)
	_next_neighbour()


func _notes(result: Snapshot) -> void:
	var notes := PackedStringArray()
	if cities.button_pressed:
		var label := "大型群落" if grid.span>RoadMap.MAX_SPAN else "群落"
		notes.append("%s占陸地  %.1f%%"%[label,100.*result.total/result.land] if result.land else "此區沒有陸地")
		if result.total and loss.visible: notes.append("群落內缺損  %.1f%%"%(100.*result.lost/result.total))
	if roads.button_pressed and result.roads and shown_grades:
		var has_lines := false
		for i in shown_grades:
			if not result.roads.segments[i].is_empty(): has_lines = true
		if not has_lines: notes.append("此比例下沒有道路")
	status.text = "\n".join(notes)
	status.visible = not notes.is_empty()


func _exit_tree() -> void:
	if _neighbour_job: _neighbour_job.stop.post()
	if worker.is_started():
		pending.stop.post()
		worker.wait_to_finish()
	if _neighbour_worker.is_started(): _neighbour_worker.wait_to_finish()

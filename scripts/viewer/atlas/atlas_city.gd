extends RefCounted
## The live city viewport doubles as a transparent layer of the atlas.
## Keep the same stream, camera and meshes when control changes hands.
const City := preload("res://scripts/viewer/structure/structure_preview.gd")
const Stream := City.Stream
const Ring := City.Ring
const Grid := preload("res://scripts/viewer/atlas/ring_grid.gd")
const NEAR := City.ATLAS_HEIGHT
const FAR := City.MapView.TERRAIN
const WARM := FAR*1.5
const FADE_SECONDS := .23
var city: City
var job: Stream.Job
var opacity := 0.
var _height_offset := 0.


static func weight(metres: float) -> float:
	return City.MapView.city_weight(metres)


func _cancel() -> void:
	if job: job.cancel()


func close() -> void:
	_cancel()
	if job: WorkerThreadPool.wait_for_task_completion(job.task)
	job = null


func clear() -> void:
	_cancel()
	if city:
		city.hide()
		city.queue_free()
	city = null
	opacity = 0.
	_height_offset = 0.


func connect_view(host, view: City) -> void:
	view.ruler.obstacles.append(host.cache_label)
	view.ruler.obstacles.append(host.pin.panel)
	view.closed.connect(host.close_structure)
	view.zoom_back.connect(host._zoom_back)
	view.nearby.floor_chosen.connect(host._choose_deck.bind(view))


func stage(host, view: City) -> void:
	city = view
	host.move_child(city,host.canvas.get_index()+1)
	host.move_child(host.cache_label,-1)
	city.mouse_behavior_recursive = Control.MOUSE_BEHAVIOR_DISABLED
	city.hud.hide()
	city.navigation.hide()
	city.ruler.hide()
	city.nearby.outline.hide()
	city.progress.modulate.a = 0.
	city.color.a = 0.
	city.viewport3d.transparent_bg = true
	city.follow_drag = false


func activate(host) -> void:
	_align(host,host._anchor[0],host._anchor[1])
	city.inset.rebase(host.grid,host.terrain.mesh,host._requested_relief)
	city.mouse_behavior_recursive = Control.MOUSE_BEHAVIOR_INHERITED
	city.hud.show()
	city.navigation.show()
	city.ruler.show()
	city.nearby.outline.show()
	city.progress.modulate.a = 1.
	host.structure = city
	host.hud.hide()
	host.navigation.hide()
	host.ruler.hide()
	host.locator.hide()
	host.progress.modulate.a = 0.
	host._sync_time()


# Absolute X may span a trillion metres. Only convert the wrapped difference
# to a float. The city's vertical origin is the midpoint of its volume.
func _offset(grid: Grid) -> Vector3:
	var v := city.volume
	return Vector3(Ring.along(v.x-grid.x),(v.bottom+v.top)*.5-_height_offset,v.z-grid.z)


func sync_ground(host) -> void:
	var behind: bool = not host.structure or (city.mode==0 and city.ground.button_pressed and city.stage.visible)
	host.canvas.visible = behind
	city.color.a = 0. if behind else 1.
	if not behind: return
	var grid: Grid = host.grid
	var size := city.camera.size*Grid.SIZE/grid.span
	var pan := (city.pan+_offset(grid))*(Grid.SIZE/grid.span)
	if host.yaw==city.yaw and host.tilt==city.tilt and is_equal_approx(host.camera.size,size) and host.pan==pan: return
	host.yaw = city.yaw
	host.tilt = city.tilt
	host.camera.size = size
	host.pan = pan
	host._orbit()


func _align(host, x: int, z: int) -> void:
	var grid: Grid = host.grid
	var v := city.volume
	var scale_m := grid.span/Grid.SIZE
	var point := grid.local_xz(x,z)
	var tile: Grid = host._map_at(point)
	var sx := Ring.along(x-v.x)+v.HALF
	var sz := z-v.z+v.HALF
	if tile and sx>=0 and sz>=0 and sx<=v.SPAN and sz<=v.SPAN:
		# City grading and the atlas height field have different sampling
		# pitches. Pin the actual surface, including the roadbed, at the hit.
		var altitude := city.overlay.landform.height(sx,sz)
		_height_offset = altitude-tile.height_at(tile.local_xz(x,z))*host.relief*scale_m
	var pan: Vector3 = host.pan*scale_m-_offset(grid)
	var size: float = host.camera.size*scale_m
	if host.yaw==city.yaw and host.tilt==city.tilt and is_equal_approx(city.camera.size,size) and city.pan==pan: return
	city.yaw = host.yaw
	city.tilt = host.tilt
	city.pan = pan
	city.camera.size = size
	city._orbit()


func _load(host, tile: Ring.Chunk, entry: Stream.Entry) -> void:
	if not city:
		var view := City.new()
		host.add_child(view)
		connect_view(host,view)
		view.setup(host,host.grid.data,tile.center_x(),tile.center_z(),false,entry)
		stage(host,view)
	else:
		city._load_site(entry.volume.data,tile.center_x(),tile.center_z(),false,true,entry)


func _prepare(host, tile: Ring.Chunk) -> void:
	if city and city.chunk.key==tile.key: return
	if city:
		var entry := city.stream.cached(tile)
		if entry:
			_load(host,tile,entry)
			return
		var dx := Ring.along(tile.center_x()-city.volume.x)
		var dz := tile.center_z()-city.volume.z
		if maxi(absi(dx),absi(dz))<=tile.span*Stream.RADIUS:
			var d := Vector2i(dx/tile.span,dz/tile.span)
			city.stream.request(d)
			return
	if job:
		if job.tile.key!=tile.key: _cancel()
		return
	job = Stream.Job.new()
	job.tile = tile
	job.task = WorkerThreadPool.add_task(job.build,true,"Atlas city "+tile.key)


func advance(host, delta: float) -> void:
	var grid: Grid = host.grid
	var metres: float = host.camera.size*grid.span/Grid.SIZE
	if city and city.chunk.seed_value!=grid.data.world_seed: clear()
	var enabled: bool = not host._loading_map() and grid.chunk.level==host.LAST_LEVEL and metres<WARM
	var tile: Ring.Chunk
	var x := 0
	var z := 0
	if enabled:
		var anchor: Array[int] = host._anchor
		if not anchor.is_empty():
			x = Ring.along(anchor[0])
			z = Ring.across(anchor[1])
		else:
			# The camera focus is already expressed in the current atlas.
			# No per-frame raycast while waiting or panning.
			x = Ring.along(grid.x+roundi(host.pan.x*grid.span/Grid.SIZE))
			z = Ring.across(grid.z+roundi(host.pan.z*grid.span/Grid.SIZE))
		tile = Ring.Chunk.new(grid.data.world_seed,x,z,City.Volume.SPAN)
	if job and WorkerThreadPool.is_task_completed(job.task):
		WorkerThreadPool.wait_for_task_completion(job.task)
		if tile and job.tile.key==tile.key and not job._cancelled:
			opacity = 0.
			_load(host,tile,job.result)
		job = null
	if not tile:
		_cancel()
		if city:
			city.hide()
			opacity = 0.
		return
	_prepare(host,tile)
	var blend := weight(metres)
	# A retained city may be hundreds of kilometres away. Its previous
	# blend must never count towards the newly requested site's reveal.
	if city and job and city.chunk.key!=tile.key:
		city.hide()
		opacity = 0.
	elif city:
		# Bound the first reveal after a cold build. Once caught up the
		# opacity follows magnification, even if the user stops halfway.
		opacity = move_toward(opacity,blend,minf(delta,.05)/FADE_SECONDS)
		city.visible = opacity>0.
		if city.visible:
			_align(host,x,z)
			var tint := Color("#687fab").lerp(Color.WHITE,sqrt(host.timeline.clock.daylight))
			tint.a = opacity
			city.canvas.self_modulate = tint
	if blend>0. and (not city or city.chunk.key!=tile.key):
		var fraction := job.progress() if job else 0.
		if city and not job:
			var dx := Ring.along(tile.center_x()-city.volume.x)
			var dz := tile.center_z()-city.volume.z
			fraction = city.stream.progress().get(Vector2i(dx/tile.span,dz/tile.span),0.)
		host.progress.caption = "生成巨構"
		host.progress.completion = fraction
		host.progress.show()
		host.progress.queue_redraw()

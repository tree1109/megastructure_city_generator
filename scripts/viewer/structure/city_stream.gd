extends Node3D
## The selected 4.096 km plan and two rings of equally lit neighbours.
## Workers own their inputs until joined. Only the main thread builds GPU objects.
const Volume := preload("res://scripts/world/ring/structure_volume.gd")
const Ring := preload("res://scripts/world/ring/ring_world.gd")
const Plan := preload("res://scripts/world/ring/district_plan.gd")
const Overlay := preload("res://scripts/viewer/structure/district_overlay.gd")
const Slice := preload("res://scripts/viewer/structure/structure_slice.gd")
const Terrain := Overlay.Terrain
const Slabs := preload("res://scripts/world/view/deck_surface_batch.gd")
const Supports := preload("res://scripts/world/ring/support_frame.gd")
const Roads := preload("res://scripts/world/view/road_surface.gd")
const WORKERS := 2
const Trunks := preload("res://scripts/viewer/structure/trunk_layer.gd")
const RADIUS := 2
const CAPACITY := (2*RADIUS+1)*(2*RADIUS+1)
# Four trailing strips, or two diagonal steps, beyond the visible window.
const RECENT_LIMIT := 4*(2*RADIUS+1)
const ALL_ZONES := (1<<Plan.USES)-1
const STRUCTURAL := -1


# Keep the nearer edges ahead of diagonals within each expanding square.
static func offsets() -> Array[Vector2i]:
	var order: Array[Vector2i] = []
	for radius in range(1,RADIUS+1):
		for step in radius+1:
			for d: Vector2i in [Vector2i.RIGHT,Vector2i.DOWN,Vector2i.LEFT,Vector2i.UP]:
				var tangent := Vector2i(-d.y,d.x)*step
				order.append(d*radius+tangent)
				if step>0 and step<radius: order.append(d*radius-tangent)
	return order


class Entry:
	var volume: Volume
	var plan: Plan
	var margin: Dictionary[Vector2i,float] = {}
	var landform: Terrain
	var trunks: Trunks.Batch # Roads and railways before any decay.
	var _base := PackedColorArray()
	var _nature := PackedColorArray()
	var _surfaces: Dictionary[bool,ArrayMesh] = {}
	var material: ShaderMaterial

	func estimated_bytes() -> int:
		# Packed CPU arrays and approximate script records. Count shared terrain
		# only once, including meshes already promoted to the selected site.
		var size := landform.points.size()*12+(landform.offsets.size()+landform.indices.size())*4
		size += (_base.size()+_nature.size())*16+margin.size()*64
		if trunks: size += trunks.estimated_bytes()
		size += volume.ground.size()*4+volume.bays.size()*768
		size += (volume.pieces.size()+volume.voids.size())*512
		size += (plan.parcels.size()+plan.rim.size()+plan.land.size())*640
		# Uploaded ground has XYZ, RGBA8 and six 16-bit indices per owned cell.
		return size+_surfaces.size()*(landform.points.size()*16+Terrain.WIDTH*Terrain.WIDTH*12)

	func shade_ground() -> void:
		_base.resize(landform.points.size())
		_nature.resize(landform.points.size())
		for i in landform.points.size():
			var p := landform.points[i]
			var t := smoothstep(-18.,18.,landform.offsets[i])
			var tint := Color("#284b48").lerp(Color("#a7af86"),t) if p.y>=0. else Color("#174363")
			_base[i] = tint
			if p.y>=0. and plan.land.has(Vector2i(floori(p.x/Volume.BAY),floori(p.z/Volume.BAY))):
				tint = tint.lerp(Overlay.COLORS[Plan.NATURE].darkened(.21),.58)
			_nature[i] = tint

	# Both the selected tile and the streamed previews use this same surface.
	# Promotion reuses the uploaded mesh, road material and exact colours.
	func surface(nature: bool) -> ArrayMesh:
		if _surfaces.has(nature): return _surfaces[nature]
		if not material:
			if _base.is_empty(): shade_ground()
			material = ShaderMaterial.new()
			material.shader = preload("res://shaders/viewer/site_ground.gdshader")
			material.set_shader_parameter("span",float(Volume.SPAN))
			material.set_shader_parameter("bay",float(Volume.BAY))
			Roads.overview(material,volume.routes,Rect2(0,0,Volume.SPAN,Volume.SPAN),volume.trunks.feet())
		var arrays := []
		arrays.resize(Mesh.ARRAY_MAX)
		arrays[Mesh.ARRAY_VERTEX] = landform.points
		arrays[Mesh.ARRAY_COLOR] = _nature if nature else _base
		arrays[Mesh.ARRAY_INDEX] = _ground_indices()
		var mesh := ArrayMesh.new()
		mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES,arrays)
		_surfaces[nature] = mesh
		if nature: _nature.clear()
		else: _base.clear()
		return mesh

	# Terrain retains a one-kilometre sampling margin. Draw only the owned cells.
	func _ground_indices() -> PackedInt32Array:
		var indices := PackedInt32Array()
		for j in Terrain.WIDTH:
			var start := ((j-landform.first_row)*(Terrain.STRIDE-1)+Terrain.BORDER)*6
			indices.append_array(landform.indices.slice(start,start+Terrain.WIDTH*6))
		return indices


class Job:
	var tile: Ring.Chunk
	var task: int
	var result := Entry.new()
	var _gate := Mutex.new()
	var _done := 0.
	var _cancelled := false

	func advance(value: float) -> bool:
		_gate.lock()
		_done = value
		var active := not _cancelled
		_gate.unlock()
		return active

	func cancel() -> void:
		_gate.lock()
		_cancelled = true
		_gate.unlock()

	func progress() -> float:
		_gate.lock()
		var value := _done
		_gate.unlock()
		return value

	func build() -> void:
		if not advance(.01): return
		var world := Ring.new(tile.seed_value)
		result.volume = Volume.new(world,tile.center_x(),tile.center_z())
		if not advance(.35): return
		result.plan = Plan.new(result.volume)
		if not advance(.42): return
		result.margin = Terrain.sample_corners(result.volume)
		if not advance(.48): return
		result.landform = Terrain.new(result.volume,result.margin)
		if not advance(.91): return
		result.shade_ground()
		if not advance(.93): return
		result.trunks = Trunks.collect(result.volume,false)
		# Volume.new borrows this worker's memoized regional planner. Subsequent
		# worker jobs can mutate its dictionaries even after this task returns.
		var private_region := Volume.Routes.Urban.new(world)
		result.volume.routes.region = private_region
		result.volume.sampler.region = private_region
		advance(.97)


class Preview extends Node3D:
	var entry: Entry
	var ground := MeshInstance3D.new()
	var frame := MultiMeshInstance3D.new()
	var plates := MeshInstance3D.new()
	var facilities := preload("res://scripts/viewer/structure/facility_view.gd").new()
	var trunks := Trunks.new()
	var solid := ShaderMaterial.new()
	var translucent := ShaderMaterial.new()
	var mask := STRUCTURAL
	var uploaded_bytes := 0

	func setup(data: Entry) -> void:
		entry = data
		add_child(ground)
		add_child(frame)
		frame.add_child(plates)
		frame.add_child(facilities)
		add_child(trunks)
		if entry.trunks: trunks.rebuild(entry.trunks)
		var v := entry.volume
		solid.shader = preload("res://shaders/viewer/structure_frame.gdshader")
		solid.set_shader_parameter("min_y",v.bottom)
		solid.set_shader_parameter("range_m",v.top-v.bottom)
		translucent.shader = preload("res://shaders/viewer/structure_ghost.gdshader")
		translucent.set_shader_parameter("axis",Vector3.AXIS_Y)

	func layers(show_ground: bool, show_frame: bool, ceiling: float, ghost: bool, show_trunks: bool) -> void:
		var ground_changed := ground.visible!=show_ground
		ground.visible = show_ground
		frame.visible = show_frame
		trunks.visible = show_trunks
		trunks.clip(0,1e7,ceiling)
		var limit := ceiling if is_finite(ceiling) else 1e7
		solid.set_shader_parameter("focus_limit",limit)
		translucent.set_shader_parameter("limit",limit)
		frame.material_override = translucent if ghost else solid
		plates.material_override = frame.material_override
		facilities.paint(frame.material_override)
		trunks.paint(frame.material_override)
		if ground_changed: _facilities()

	func _facilities() -> void:
		if mask==STRUCTURAL:
			facilities.clear()
			return
		facilities.rebuild(entry.plan,mask,null,null,-1,[],ground.visible)

	func recolor(zones: int) -> void:
		if ground.mesh and mask==zones: return
		mask = zones
		ground.mesh = entry.surface(mask!=STRUCTURAL and bool(mask & (1<<Plan.NATURE)) and (mask>>Plan.USES)!=Overlay.Mode.TRANSITION)
		ground.material_override = entry.material
		_facilities()
		if not entry.volume.pieces.is_empty(): _build_frame()

	func _build_frame() -> void:
		var v := entry.volume
		var zoned := mask!=STRUCTURAL
		var shell := Supports.new()
		for post: Volume.Core in v.cores.values(): shell.core(post,{})
		var batch := Slabs.new()
		var mesh := MultiMesh.new()
		mesh.transform_format = MultiMesh.TRANSFORM_3D
		mesh.use_colors = true
		mesh.use_custom_data = true
		mesh.mesh = BoxMesh.new()
		mesh.instance_count = v.deck_count+v.pier_count+shell.parts.size()
		var n := 0
		for part in v.pieces:
			if part.kind==Volume.GIRDER: continue
			var box := part.box
			var tint: Color = Overlay.FRAME if zoned else Slice.TINT[part.kind]
			if part.kind==Volume.DECK:
				var key := Vector3i(roundi(box.position.x/Volume.BAY),roundi(box.end.y),roundi(box.position.z/Volume.BAY))
				if zoned:
					var lot := entry.plan.on_deck(box)
					if not (mask & (1<<lot.primary)): continue
					tint = Overlay.tint(lot,mask>>Plan.USES)
					if not lot.automatic: box.size.y += Overlay.BAND
				if v.has_cutout(key):
					batch.append_plate(v.deck_outline(key),box,tint)
					continue
			else:
				# Keep the primary view's shared columns in front at a seam.
				box = box.grow(-.25)
			mesh.set_instance_transform(n,Transform3D(Basis.from_scale(box.size),box.get_center()))
			mesh.set_instance_color(n,tint)
			mesh.set_instance_custom_data(n,Color(part.kind,0,0))
			n += 1
		for part in shell.parts:
			mesh.set_instance_transform(n,part.t.scaled_local(Vector3.ONE*.99))
			mesh.set_instance_color(n,Color(part.ink).lerp(Overlay.FRAME,.3) if zoned else Color(part.ink))
			mesh.set_instance_custom_data(n,Color(Volume.PRIMARY,0,0))
			n += 1
		mesh.visible_instance_count = n
		frame.multimesh = mesh
		plates.mesh = batch.build()
		# Transform, colour and custom data per instance. Plate vertices
		# carry XYZ, packed normal, packed colour, UV and UV2.
		uploaded_bytes = mesh.instance_count*80+batch.vertices.size()*36


var _tiles: Dictionary[Vector2i,Ring.Chunk] = {}
var _ready_tiles: Dictionary[String,Entry] = {}
var _views: Dictionary[String,Preview] = {}
var _recent: Array[String] = [] # Completed and off-screen, oldest first.
var _jobs: Dictionary[String,Job] = {}
var _queue: Array[String] = []
var _recolor: Array[String] = []
var _ground := true
var _frame := true
var _zones := ALL_ZONES
var _ceiling := INF
var _ghost := false
var _trunks := true


func estimated_bytes() -> int:
	var size := 0
	for entry in _ready_tiles.values(): size += entry.estimated_bytes()
	for preview in _views.values():
		size += preview.uploaded_bytes+preview.facilities.estimated_bytes()
	return size


func _discard(key: String) -> void:
	_ready_tiles.erase(key)
	if _views.has(key):
		_views[key].hide()
		_views[key].queue_free()
		_views.erase(key)


func display(current: Entry) -> void:
	var v := current.volume
	var center := Ring.Chunk.new(v.data.world_seed,v.x,v.z,Volume.SPAN)
	if _tiles.has(Vector2i.ZERO) and _tiles[Vector2i.ZERO].seed_value!=center.seed_value:
		for key: String in _ready_tiles.keys(): _discard(key)
		_recent.clear()
	# A new entry supplied by the host can replace a cached site at the same
	# coordinates. Do not leave its old preview holding the previous data.
	if _ready_tiles.has(center.key) and _ready_tiles[center.key]!=current: _discard(center.key)
	_tiles.clear()
	_queue.clear()
	_recolor.clear()
	_tiles[Vector2i.ZERO] = center
	_ready_tiles[center.key] = current
	var retained := {center.key:true}
	for d in offsets():
		var tile := center.neighbour(d)
		if not tile: continue
		_tiles[d] = tile
		retained[tile.key] = true
		if not _ready_tiles.has(tile.key) and not _jobs.has(tile.key):
			_queue.append(tile.key)
	# Reactivate before eviction, so a reversal at capacity never loses
	# a cached strip to the strip leaving through the opposite edge.
	for key: String in retained: _recent.erase(key)
	for key: String in _ready_tiles:
		if key in retained or key in _recent: continue
		if _views.has(key): _views[key].hide()
		_recent.append(key)
	while _recent.size()>RECENT_LIMIT: _discard(_recent.pop_front())
	for key in _jobs:
		if not retained.has(key) or key==center.key: _jobs[key].cancel()
	if _views.has(center.key): _views[center.key].hide()
	for d in _tiles:
		if d!=Vector2i.ZERO and _ready_tiles.has(_tiles[d].key): _show(d)
	_dispatch()


func configure(show_ground: bool, show_frame: bool, zones: int, ceiling := INF, ghost := false, trunks := true) -> void:
	if _ground==show_ground and _frame==show_frame and _zones==zones and _ceiling==ceiling and _ghost==ghost and _trunks==trunks: return
	_trunks = trunks
	_ground = show_ground
	_frame = show_frame
	if _zones!=zones:
		# Zone colour is baked into the mesh. Refresh from the inside out
		# without rebuilding two dozen tile meshes on a single UI event.
		_zones = zones
		_recolor.clear()
		for d in _tiles:
			var key := _tiles[d].key
			if d!=Vector2i.ZERO and _views.has(key): _recolor.append(key)
	_ceiling = ceiling
	_ghost = ghost
	for preview in _views.values():
		if preview.visible: preview.layers(_ground,_frame,_ceiling,_ghost,_trunks)


func request(direction: Vector2i) -> void:
	var tile: Ring.Chunk = _tiles.get(direction)
	if not tile or not _queue.has(tile.key): return
	_queue.erase(tile.key)
	_queue.push_front(tile.key)
	_dispatch()


func cached(tile: Ring.Chunk) -> Entry:
	return _ready_tiles.get(tile.key)


func lookup(direction: Vector2i) -> Entry:
	var tile: Ring.Chunk = _tiles.get(direction)
	return _ready_tiles.get(tile.key) if tile else null


func progress() -> Dictionary:
	var pending := {}
	for d in _tiles:
		var key := _tiles[d].key
		if _ready_tiles.has(key): continue
		pending[d] = _jobs[key].progress() if _jobs.has(key) else 0.
	return pending


func poll() -> void:
	for key: String in _jobs.keys():
		var job := _jobs[key]
		if not WorkerThreadPool.is_task_completed(job.task): continue
		WorkerThreadPool.wait_for_task_completion(job.task)
		_jobs.erase(key)
		# Resolve the offset again. The camera may have crossed several seams.
		for d in _tiles:
			if d==Vector2i.ZERO or _tiles[d].key!=key: continue
			# A quick return can make a cancelled task relevant again.
			# Never publish an incomplete tile in that case.
			if job._cancelled:
				_queue.push_front(key)
				break
			_ready_tiles[key] = job.result
			_show(d)
			break
		_dispatch()
		return # Upload at most one new mesh group per frame.
	if not _recolor.is_empty(): _views[_recolor.pop_front()].recolor(_zones)
	_dispatch()


func _dispatch() -> void:
	while _jobs.size()<WORKERS and not _queue.is_empty():
		var key: String = _queue.pop_front()
		var job := Job.new()
		for tile in _tiles.values():
			if tile.key==key:
				job.tile = tile
				break
		_jobs[key] = job
		job.task = WorkerThreadPool.add_task(job.build,false,"City preview "+key)


func _show(direction: Vector2i) -> void:
	var key := _tiles[direction].key
	if not _views.has(key):
		var entry := _ready_tiles[key]
		var preview := Preview.new()
		preview.setup(entry)
		add_child(preview)
		# Let newly uploaded sites emerge over the atlas. A cached site
		# returning after a pan is already visible at full strength.
		if get_viewport().transparent_bg and is_visible_in_tree():
			var reveal := preview.create_tween().set_parallel()
			for mesh: GeometryInstance3D in [preview.ground,preview.frame,preview.plates,preview.facilities.boxes,preview.facilities.drums,preview.trunks.boxes,preview.trunks.traces]:
				mesh.transparency = 1.
				reveal.tween_property(mesh,"transparency",0.,.25)
		_views[key] = preview
	var view := _views[key]
	view.position = Vector3(direction.x,0,direction.y)*Volume.SPAN
	if not view.ground.mesh: view.recolor(_zones)
	elif view.mask!=_zones: _recolor.append(key)
	view.layers(_ground,_frame,_ceiling,_ghost,_trunks)
	view.show()


func _exit_tree() -> void:
	for job in _jobs.values(): job.cancel()
	for job in _jobs.values(): WorkerThreadPool.wait_for_task_completion(job.task)
	_jobs.clear()
	_queue.clear()

extends MultiMeshInstance3D
## Sparse samples of the actual structural field. A marker represents one bay,
## not the footprint of every structure in the square between samples.
const Volume := preload("res://scripts/world/ring/structure_volume.gd")
const Grid := preload("res://scripts/viewer/atlas/ring_grid.gd")
const COLORS := [Color("#59e5e5"),Color("#ffc85e"),Color("#ff7856")]
signal changed
var grid: Grid
var relief := 1.
var batch: Batch
var pending: Batch
var worker := Thread.new()
var _discard := false
var boxes: Array[AABB] = []
var shown := [true,true,true]
var counts := [0,0,0]


class Sample:
	var at: Vector3
	var floors: PackedInt32Array
	var height: float
	var group: int


class Batch:
	var map: Grid
	var stride: int
	var side: int
	var samples: Array[Sample] = []
	var stop := Semaphore.new()

	func _init(source: Grid, previous: Batch) -> void:
		map = source
		# Finer terrain samples may fall in the same 256 m structural bay.
		side = mini(Grid.N,map.span/Volume.BAY)
		stride = 1 if previous else 2
		if previous: samples.assign(previous.samples)

	func build() -> void:
		var sampler := Volume.Sampler.new(map.data)
		var step := map.span/side
		for j in range(0,side,stride):
			for i in range(0,side,stride):
				if i%8==0 and stop.try_wait(): return
				if stride==1 and i%2==0 and j%2==0: continue
				# Round to the containing structural bay in integer world metres.
				var x := map.x-(map.span>>1)+i*step+(step>>1)
				var z := map.z-(map.span>>1)+j*step+(step>>1)
				var cell := sampler.cell_at(x>>8,z>>8,true)
				if cell.floors.is_empty(): continue
				var dx := (x>>8)*Volume.BAY+128-map.x
				var dz := (z>>8)*Volume.BAY+128-map.z
				var point := Vector2(dx,dz)*(Grid.SIZE/map.span)
				var sample := Sample.new()
				sample.at = Vector3(point.x,map.height_at(point),point.y)
				sample.floors = cell.floors
				sample.group = 0 if cell.floors.size()<=2 else (1 if cell.floors.size()<=5 else 2)
				sample.height = cell.floors[-1]-cell.terrain
				samples.append(sample)


func _ready() -> void:
	material_override = ShaderMaterial.new()
	material_override.shader = preload("res://shaders/viewer/atlas_structures.gdshader")
	cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	set_process(false)


func display(map: Grid, enabled: bool) -> void:
	if map!=grid:
		# Let an old sample finish its current row without blocking the camera.
		if pending and not _discard:
			_discard = true
			pending.stop.post()
		grid = map
		batch = null
		multimesh = null
		boxes.clear()
	visible = enabled
	if enabled and grid and not pending and (not batch or batch.stride>1): _start()
	changed.emit()


func _start() -> void:
	pending = Batch.new(grid,batch)
	if worker.start(pending.build,Thread.PRIORITY_LOW)==OK:
		set_process(true)
	else:
		pending = null
		push_error("Could not start atlas structure worker")


func _process(_delta: float) -> void:
	if worker.is_alive(): return
	worker.wait_to_finish()
	set_process(false)
	if _discard:
		_discard = false
		pending = null
		if visible and grid: _start()
		return
	_publish()


func _publish() -> void:
	batch = pending
	pending = null
	_rebuild()
	if visible and batch.stride>1: _start()
	changed.emit()


func _exit_tree() -> void:
	if worker.is_started():
		pending.stop.post()
		worker.wait_to_finish()
	pending = null
	set_process(false)



func set_relief(value: float) -> void:
	if value==relief: return
	relief = value
	if batch: _rebuild()


func filter(enabled: bool, group: int) -> void:
	shown[group] = enabled
	if batch: _rebuild()
	changed.emit()


func _rebuild() -> void:
	counts.fill(0)
	boxes.clear()
	var mesh := MultiMesh.new()
	mesh.transform_format = MultiMesh.TRANSFORM_3D
	mesh.use_colors = true
	mesh.use_custom_data = true
	mesh.mesh = BoxMesh.new()
	mesh.instance_count = batch.samples.size()
	var width := Grid.SIZE/batch.side*.76
	var visible_count := 0
	for i in batch.samples.size():
		var sample := batch.samples[i]
		var decks := sample.floors.size()
		var h := sample.height*Grid.VERTICAL
		var base := sample.at
		base.y *= relief
		var box := AABB(base-Vector3(width*.5,.01,width*.5),Vector3(width,h+.01,width))
		boxes.append(box)
		counts[sample.group] += 1
		if not shown[sample.group]: continue
		mesh.set_instance_transform(visible_count,Transform3D(Basis.from_scale(box.size),box.get_center()))
		mesh.set_instance_color(visible_count,COLORS[sample.group])
		mesh.set_instance_custom_data(visible_count,Color(decks,0,0,0))
		visible_count += 1
	mesh.visible_instance_count = visible_count
	multimesh = mesh


func pick(origin: Vector3, ray: Vector3, terrain_hit: Variant) -> Sample:
	var index := pick_index(origin,ray,terrain_hit)
	return batch.samples[index] if index>=0 else null


func pick_index(origin: Vector3, ray: Vector3, terrain_hit: Variant) -> int:
	var best := origin.distance_squared_to(terrain_hit) if terrain_hit!=null else INF
	var selected := -1
	for i in boxes.size():
		if not shown[batch.samples[i].group]: continue
		var hit = boxes[i].intersects_ray(origin,ray)
		if hit==null: continue
		var distance := origin.distance_squared_to(hit)
		if distance<best:
			best = distance
			selected = i
	return selected

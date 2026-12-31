extends StaticBody3D
## What the small buildings of one bay carry close by. There are thousands of
## these parts, so they are put up over the next frames instead of holding up
## the change of a storey. Within the builder thread finish() does it at once.
## Takes the place of the bay for house_trim.gd.
const Lod := preload("res://scripts/world/view/lod.gd")
const Bay := preload("res://scripts/viewer/structure/walkthrough_mesh.gd")
const Finish := Bay.Finish
const BATCH := 3000 # Broad parts of one node, give or take a building.
const BUDGET := 1500 # Microseconds a frame for all bays together.
static var _frame := -1
static var _used := 0


class Batch:
	var places: Array[Transform3D] = []
	var inks := PackedColorArray()
	var surfaces := PackedColorArray()

	func add(place: Transform3D, ink: Color, surface: Color) -> void:
		places.append(place)
		inks.append(ink)
		surfaces.append(surface)

	func node(material: Material) -> MultiMeshInstance3D:
		var batch := MultiMesh.new()
		batch.transform_format = MultiMesh.TRANSFORM_3D
		batch.use_colors = true
		batch.use_custom_data = true
		batch.mesh = BoxMesh.new()
		batch.instance_count = places.size()
		for i in places.size():
			batch.set_instance_transform(i,places[i])
			batch.set_instance_color(i,inks[i])
			batch.set_instance_custom_data(i,surfaces[i])
		var instance := MultiMeshInstance3D.new()
		instance.multimesh = batch
		instance.material_override = material
		return instance


var present := false
var _body: StaticBody3D = self # Takes the next shapes.
var _shapes := 0
var _material: Material
var _weather: Color
var _jobs: Array[Array] = []
var _next := 0
var _broad := Batch.new()
var _thin := {} # Square of Lod.TRIM_TILE to its Batch.


func _init(bay = null) -> void:
	if not bay: return
	_material = bay.surfaces_material
	present = bay.present
	collision_layer = bay.solids.collision_layer
	collision_mask = bay.solids.collision_mask


## `job` takes this node in place of the bay.
func add(job: Callable, weather: Color) -> void:
	_jobs.append([job,weather])
	set_process(true)


func finish() -> void:
	while not _jobs.is_empty(): _step()


func _process(_delta: float) -> void:
	if _jobs.is_empty():
		set_process(false)
		return
	if _frame!=Engine.get_process_frames():
		_frame = Engine.get_process_frames()
		_used = 0
	while _used<BUDGET and not _jobs.is_empty():
		var start := Time.get_ticks_usec()
		_step()
		_used += Time.get_ticks_usec()-start


# One building, or one batch once all of them are done.
func _step() -> void:
	if _next<_jobs.size():
		_weather = _jobs[_next][1]
		_jobs[_next][0].call(self)
		_next += 1
		if _broad.places.size()>=BATCH:
			add_child(_broad.node(_material))
			_broad = Batch.new()
	elif not _thin.is_empty():
		var tile: Vector2i = _thin.keys()[0]
		var batch: Batch = _thin[tile]
		_thin.erase(tile)
		var node := batch.node(_material)
		node.set_instance_shader_parameter("trim",1.)
		# Measured from the middle of the square, by the shader from each part.
		var bounds := AABB(batch.places[0].origin,Vector3.ZERO)
		for place in batch.places: bounds = bounds.expand(place.origin)
		node.visibility_range_end = Lod.FADES.TRIM_FADE.y+bounds.size.length()*.5+1.
		# Their shadows would be thinner than a texel of the cascades.
		node.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		add_child(node)
	else:
		if not _broad.places.is_empty(): add_child(_broad.node(_material))
		_broad = Batch.new()
		_jobs.clear()
		_next = 0


func _surface(finish: int) -> Color:
	return Color(finish+Bay.CLOSE_DETAIL,_weather.g,_weather.b,_weather.a)


func _box(p: Vector3, size: Vector3, tint: String, solid := false, _glow := false, basis3 := Basis.IDENTITY, finish := 0) -> void:
	_broad.add(Transform3D(basis3*Basis.from_scale(size),p),Color(tint),_surface(finish))
	if not solid: return
	var shape := BoxShape3D.new()
	shape.size = size
	var collider := CollisionShape3D.new()
	collider.shape = shape
	collider.transform = Transform3D(basis3,p)
	if _shapes and _shapes%Bay.SHAPES==0: _body = Bay.shelf(self)
	_body.add_child(collider)
	_shapes += 1


## Pipes, bars and frames, too thin to be worth drawing a street away. They
## stay out of the common batch and end on their own, square by square.
func trim(p: Vector3, size: Vector3, tint: String, basis3: Basis, finish: int) -> void:
	var tile := Vector2i((Vector2(p.x,p.z)/Lod.TRIM_TILE).floor())
	if not _thin.has(tile): _thin[tile] = Batch.new()
	_thin[tile].add(Transform3D(basis3*Basis.from_scale(size),p),Color(tint),_surface(finish))

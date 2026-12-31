extends Node3D
## Bushes that came back to an old front, drawn with the leaves of the trees. A
## worker sets their feet, so a bay full of them never holds up the traveller.
const Terrain := preload("res://scripts/world/ring/site_terrain.gd")
const Trees := preload("res://scripts/world/view/flora_mesh.gd")
enum { BUSH, BROOM } # Round and leafy, or upright and grey-green.
const REACH := 330. # The last ones disappear here, before the bay loses its detail.
const SQUARE := 42. # Metres along one,
const CLOSE := 66. # and from its middle to the traveller.
static var _meshes := {}
var buffers: Array[PackedFloat32Array] = [PackedFloat32Array(),PackedFloat32Array()]
var task := -1
var _fine: bool


func _init(terrain: Terrain, bay: Vector2i, fine: bool) -> void:
	_fine = fine
	task = WorkerThreadPool.add_task(_plant.bind(terrain,bay),false,"Scrub")


# Entering the tree switches processing on again, so sort it out there.
func _ready() -> void: set_process(task>=0)


func _plant(terrain: Terrain, bay: Vector2i) -> void:
	var ponds := terrain.ponds(bay)
	for bush in terrain.scrub(bay):
		var y := terrain.height(bush.x,bush.y)
		# Some stand in the shallows, none further out.
		if y<.3: continue # In the sea.
		if ponds.any(func(pond) -> bool: return pond.level-y>.3 and pond.holds(Vector2(bush.x,bush.y))): continue
		if y<2. or terrain.drowned(bush.x,bush.y): continue
		var roll := fposmod(bush.x*.37+bush.y*.61,1.)
		var wide := bush.z*lerpf(.9,1.5,fposmod(roll*7.,1.))
		var c := cos(roll*TAU)*wide
		var s := sin(roll*TAU)*wide
		var tone := .8+.45*fposmod(roll*13.,1.)
		buffers[int(bush.w)].append_array(PackedFloat32Array([c,0,s,bush.x,0,bush.z,0,y,-s,0,c,bush.y,
			tone*lerpf(.92,1.16,roll),tone,tone*.9,1.,0.,0.,REACH*lerpf(.8,1.,roll),0.]))


func _process(_delta: float) -> void:
	if not WorkerThreadPool.is_task_completed(task): return
	finish()
	for kind in buffers.size():
		if buffers[kind].is_empty(): continue
		_place(self,buffers[kind],kind,_fine)
	buffers.clear()


# Single leaves are drawn next to the traveller only, square by square.
static func _place(parent: Node3D, buffer: PackedFloat32Array, kind: int, fine: bool) -> void:
	if not fine or buffer.size()<20*40:
		_batch(parent,buffer,kind,fine)
		return
	var squares := {}
	for i in range(0,buffer.size(),20):
		var row := buffer.slice(i,i+20)
		var square := Vector2i((Vector2(row[3],row[11])/SQUARE).floor())
		if not squares.has(square): squares[square] = [PackedFloat32Array(),PackedFloat32Array()]
		squares[square][0].append_array(row)
		# From further away fewer and larger ones fill the same space.
		if fposmod(row[3]*7.3+row[11]*3.1+row[7],1.)<.45: continue
		for n: int in [0,1,2,4,5,6,8,9,10]: row[n] *= 1.22
		squares[square][1].append_array(row)
	for square: Vector2i in squares:
		var leaves := _batch(parent,squares[square][0],kind,true)
		leaves.visibility_range_end = CLOSE
		if squares[square][1].is_empty(): continue
		_batch(parent,squares[square][1],kind,false).visibility_range_begin = CLOSE
		# Nobody counts the leaves in a shadow.
		leaves.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		var shade := _batch(parent,squares[square][1],kind,false)
		shade.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_SHADOWS_ONLY
		shade.visibility_range_end = CLOSE


static func _batch(parent: Node3D, buffer: PackedFloat32Array, kind: int, fine: bool) -> MultiMeshInstance3D:
	var batch := MultiMesh.new()
	batch.transform_format = MultiMesh.TRANSFORM_3D
	batch.use_colors = true
	batch.use_custom_data = true
	batch.mesh = of(kind,fine)
	batch.instance_count = buffer.size()/20
	batch.buffer = buffer
	var node := MultiMeshInstance3D.new()
	node.multimesh = batch
	node.material_override = Trees.material()
	if not fine: node.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	parent.add_child(node)
	return node


## The same leaves on walls and over edges, in frames a unit high.
static func climbers(parent: Node3D, frames: Array[Transform3D], fine: bool, kind := BUSH) -> void:
	if frames.is_empty(): return
	var buffer := PackedFloat32Array()
	for t in frames:
		var b := t.basis
		var o := t.origin
		var roll := fposmod(o.x*.37+o.z*.61+o.y*.83,1.)
		var tone := lerpf(.62,1.1,roll)
		buffer.append_array(PackedFloat32Array([b.x.x,b.y.x,b.z.x,o.x,b.x.y,b.y.y,b.z.y,o.y,b.x.z,b.y.z,b.z.z,o.z,
			tone*lerpf(.85,1.1,roll),tone,tone*.85,1.,0.,0.,REACH*lerpf(.8,1.,roll),0.]))
	_place(parent,buffer,kind,fine)


func finish() -> void:
	set_process(false)
	if task<0: return
	WorkerThreadPool.wait_for_task_completion(task)
	task = -1


func _notification(what: int) -> void:
	if what==NOTIFICATION_PREDELETE and task>=0: WorkerThreadPool.wait_for_task_completion(task)


## A unit high and about as wide.
static func of(kind: int, fine: bool) -> ArrayMesh:
	var key := kind*2+int(fine)
	if _meshes.has(key): return _meshes[key]
	var made := Trees.new()
	var leaf := Color("#5d7a35") if kind==BUSH else Color("#7c8550")
	var bark := Color(Color("#6a5a45"),0.)
	for i in (5 if kind==BUSH else 7):
		var out := Vector3.RIGHT.rotated(Vector3.UP,i*2.39996)*(.0 if i==0 else (.27 if kind==BUSH else .2))
		var high := (.62 if i==0 else .36+.09*(i%3)) if kind==BUSH else .5+.12*((i*3)%4)/3.
		var size := Vector3(.27,.29,.27)*(1.1 if i==0 else .85) if kind==BUSH else Vector3(.10,.44,.10)
		var ink := leaf.lightened(.07*(i%3)).darkened(.05*(i%2))
		if fine:
			made._foliage(out+Vector3.UP*high,size,26 if kind==BUSH else 18,.17 if kind==BUSH else .2,ink,i+kind*9)
			made._limb(Vector3.DOWN*.12,out*.8+Vector3.UP*high*.8,.018,.008,3,bark)
		elif i<3: made._blob(out+Vector3.UP*high,size*1.12,5,3,ink,i)
	var arrays := []
	arrays.resize(Mesh.ARRAY_MAX)
	arrays[Mesh.ARRAY_VERTEX] = made.points
	arrays[Mesh.ARRAY_NORMAL] = made.normals
	arrays[Mesh.ARRAY_COLOR] = made.colors
	arrays[Mesh.ARRAY_INDEX] = made.indices
	var habits := PackedVector2Array()
	for c in made.colors: habits.append(Vector2(Trees.Flora.EVERGREEN,.9) if c.a>.5 else Vector2(0,1))
	arrays[Mesh.ARRAY_TEX_UV] = habits
	var mesh := ArrayMesh.new()
	mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES,arrays)
	_meshes[key] = mesh
	return mesh

extends Node3D
## Light things of one storey of a bay that give way: cones, cartons and cans.
## They are drawn as one batch per kind. Those near the traveller get a body
## from loose_things.gd, which moves their place in the batch.
const Detail := preload("res://scripts/world/view/street_detail.gd")
const GROUP := &"loose_view"
const UP := Vector3.UP
enum { CONE, CARTON, BOX, OPEN, CAN }
const MASS := [2.6,7.,5.,4.5,.07] # Kilograms.
const SIZES := [Vector3(.36,.625,.36),Vector3(.62,.45,.55),Vector3(.52,.40,.46),Vector3(.50,.36,.50),Vector3(.075,.11,.075)]
const RADII := [.17,.29,.25,.25,.04] # Reach on the ground, for feet.
const SEEN := [180.,180.,180.,180.,45.] # Metres.
const FINISH := 1 | 32 # Steel paint, absent from the middle distance, like the other props.


class Thing:
	var kind: int
	var root: Vector3 # Its place in the plan, which tells it from others.
	var home: Transform3D # Where it stands at first, the middle of its foot.
	var pose: Transform3D
	var ink := Color.WHITE
	var loose := true # Stands on the street and not on another thing.
	var index := 0 # In the batch of its kind.
	var body: RigidBody3D
	var gone := false
	var last := Vector3.ZERO # Speed one step ago.
	var told := false # Its resting place is remembered.
	var slow := 0. # Seconds it hardly moves.
	var quiet := 0. # Seconds until it may sound again.


static var _models := {}
static var _shapes := {}
var things: Array[Thing] = []
var area := AABB()
var known := false # What was moved before has been put in its place.
var _batches := {}


## `foot` is where it stands, in the frame of this node.
func add(kind: int, foot: Transform3D, ink := Color.WHITE, loose := true) -> Thing:
	var thing := Thing.new()
	thing.kind = kind
	thing.root = foot.origin
	thing.home = foot
	thing.pose = foot
	thing.ink = ink
	thing.loose = loose
	area = AABB(foot.origin,Vector3.ZERO) if things.is_empty() else area.expand(foot.origin)
	things.append(thing)
	return thing


## Draws what was added. `wear` goes to the shader of the streets.
func flush(material: Material, wear := Color(0,0,0,0)) -> void:
	add_to_group(GROUP)
	var groups := {}
	for thing in things:
		if not groups.has(thing.kind): groups[thing.kind] = []
		thing.index = groups[thing.kind].size()
		groups[thing.kind].append(thing)
	for kind: int in groups:
		var batch := MultiMesh.new()
		batch.transform_format = MultiMesh.TRANSFORM_3D
		batch.use_colors = true
		batch.use_custom_data = true
		batch.mesh = model(kind)
		batch.instance_count = groups[kind].size()
		for thing: Thing in groups[kind]:
			batch.set_instance_transform(thing.index,thing.pose)
			batch.set_instance_color(thing.index,thing.ink)
			batch.set_instance_custom_data(thing.index,wear)
		var node := MultiMeshInstance3D.new()
		node.multimesh = batch
		node.material_override = material
		node.visibility_range_end = SEEN[kind]
		add_child(node)
		_batches[kind] = batch


func place(thing: Thing, pose: Transform3D) -> void:
	thing.pose = pose
	_batches[thing.kind].set_instance_transform(thing.index,pose)


func vanish(thing: Thing) -> void:
	thing.gone = true
	release(thing)
	place(thing,Transform3D(Basis.from_scale(Vector3.ZERO),thing.pose.origin))


func release(thing: Thing) -> void:
	if thing.body and is_instance_valid(thing.body): thing.body.queue_free()
	thing.body = null


static func model(kind: int) -> ArrayMesh:
	if not _models.has(kind):
		var made := Detail.new()
		made.loose(kind)
		_models[kind] = made._bake()
	return _models[kind]


## Shapes of a body, each with its place above the foot.
static func shapes(kind: int) -> Array:
	if not _shapes.has(kind):
		var size: Vector3 = SIZES[kind]
		if kind==CONE:
			var plate := BoxShape3D.new()
			plate.size = Vector3(.36,.04,.36)
			var hull := ConvexPolygonShape3D.new()
			var points := PackedVector3Array()
			for i in 8:
				var way := Vector3(cos(i*TAU/8.),0.,sin(i*TAU/8.))
				points.append(way*.13+UP*.04)
				points.append(way*.022+UP*.625)
			hull.points = points
			_shapes[kind] = [[plate,UP*.02],[hull,Vector3.ZERO]]
		elif kind==CAN:
			var tin := CylinderShape3D.new()
			tin.radius = size.x*.5
			tin.height = size.y
			_shapes[kind] = [[tin,UP*size.y*.5]]
		else:
			var box := BoxShape3D.new()
			box.size = size
			_shapes[kind] = [[box,UP*size.y*.5]]
	return _shapes[kind]

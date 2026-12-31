extends RefCounted
## Shared geometry builder for instanced street and interior details.
const STEEL := "46555a"
const DARK := "293339"
const IRON := "77807b"
const BONE := "d2c6ae"
const RUST := "a36142"
const OCHRE := "d69d44"
const BLUE := "447288"
const GREEN := "4f8d86"
const WOOD := "a38265"
const SOFT := .8
const X := Vector3.RIGHT
const Y := Vector3.UP
const Z := Vector3.BACK
static var _shapes := {}
var vertices := PackedVector3Array()
var normals := PackedVector3Array()
var colors := PackedColorArray()
var indices := PackedInt32Array()


func _part(shape: String, p: Vector3, size: Vector3, color: String, b := Basis.IDENTITY) -> void:
	if not _shapes.has(shape):
		var mesh: PrimitiveMesh
		if shape=="box":
			mesh = BoxMesh.new()
		elif shape=="can":
			var small := CylinderMesh.new()
			small.height = 1.
			small.top_radius = .5
			small.bottom_radius = .5
			small.radial_segments = 8
			small.rings = 0
			mesh = small
		elif shape=="ring":
			var ring := TorusMesh.new()
			ring.outer_radius = .5
			ring.inner_radius = .39
			ring.rings = 14
			ring.ring_segments = 5
			mesh = ring
		else:
			var drum := CylinderMesh.new()
			drum.height = 1.
			drum.top_radius = .5
			drum.bottom_radius = .5
			drum.radial_segments = 12
			drum.rings = 1
			mesh = drum
		_shapes[shape] = mesh.get_mesh_arrays()
	var data: Array = _shapes[shape]
	var start := vertices.size()
	var ink := Color(color)
	var basis := b*Basis.from_scale(size)
	vertices.append_array(Transform3D(basis,p)*data[Mesh.ARRAY_VERTEX])
	var normal := basis.inverse().transposed()
	for n: Vector3 in data[Mesh.ARRAY_NORMAL]:
		normals.append((normal*n).normalized())
		colors.append(ink)
	for i: int in data[Mesh.ARRAY_INDEX]: indices.append(start+i)


func _box(x: float,y: float,z: float,w: float,h: float,d: float,color: String,b := Basis.IDENTITY) -> void:
	_part("box",Vector3(x,y,z),Vector3(w,h,d),color,b)


func _tube(x: float,y: float,z: float,dia: float,length: float,color: String,axis := Y) -> void:
	_part("pipe",Vector3(x,y,z),Vector3(dia,length,dia),color,Basis(Quaternion(Y,axis)))


# A chipped stone: the solid left inside random cutting planes, with flat faces.
# `paint` picks a colour from the direction of a face and a stable 0..1 roll.
func _chip(p: Vector3, size: Vector3, code: int, cuts: int, paint: Callable) -> void:
	var rng := RandomNumberGenerator.new()
	rng.seed = code
	var planes: Array[Plane] = []
	for i in cuts:
		# Spread evenly, then jitter, so no side stays open or grows a spike.
		var y := 1.-2.*(i+.5)/cuts
		var turn := i*2.39996+rng.randf_range(-.35,.35)
		var ring := sqrt(1.-y*y)
		var n := Vector3(cos(turn)*ring,y+rng.randf_range(-.2,.2),sin(turn)*ring).normalized()
		planes.append(Plane(n,rng.randf_range(.76,.96)))
	var corners := Geometry3D.compute_convex_mesh_points(planes)
	for plane in planes:
		var face: Array[Vector3] = []
		for corner in corners:
			if absf(plane.distance_to(corner))>.0005: continue
			if face.all(func(other): return other.distance_to(corner)>.0005): face.append(corner)
		var ink := Color(paint.call(plane.normal,rng.randf()))
		if face.size()<3: continue
		var middle := Vector3.ZERO
		for corner in face: middle += corner/face.size()
		var side := (face[0]-middle).normalized()
		var up := plane.normal.cross(side)
		face.sort_custom(func(a,b): return atan2((a-middle).dot(up),(a-middle).dot(side))>atan2((b-middle).dot(up),(b-middle).dot(side)))
		var flat := (plane.normal/size).normalized()
		var start := vertices.size()
		for corner in face:
			vertices.append(p+corner*size*.5)
			normals.append(flat)
			colors.append(ink)
		for k in range(1,face.size()-1):
			for i in [0,k,k+1]: indices.append(start+i)


# A smooth root or fruit, dented by a few random planes.
func _lump(p: Vector3, size: Vector3, code: int, cuts: int, color: String) -> void:
	var rng := RandomNumberGenerator.new()
	rng.seed = code
	var planes: Array[Plane] = []
	for i in cuts:
		var n := Vector3(rng.randfn(),rng.randfn(),rng.randfn()).normalized()
		planes.append(Plane(n,rng.randf_range(.66,.86)))
	var ink := Color(color)
	for v in _ball():
		var reach := 1.
		for plane in planes:
			var facing := plane.normal.dot(v)
			if facing>.01: reach = minf(reach,plane.d/facing)
		indices.append(vertices.size())
		vertices.append(p+v*reach*size*.5)
		normals.append((v/size).normalized())
		colors.append(ink)


# Unit icosphere as a clockwise triangle list, 320 faces.
static func _ball() -> PackedVector3Array:
	if not _shapes.has("ball"):
		var g := (1.+sqrt(5.))*.5
		var v := [Vector3(-1,g,0),Vector3(1,g,0),Vector3(-1,-g,0),Vector3(1,-g,0),
			Vector3(0,-1,g),Vector3(0,1,g),Vector3(0,-1,-g),Vector3(0,1,-g),
			Vector3(g,0,-1),Vector3(g,0,1),Vector3(-g,0,-1),Vector3(-g,0,1)]
		var faces := PackedVector3Array()
		for k in [0,11,5,0,5,1,0,1,7,0,7,10,0,10,11,1,5,9,5,11,4,11,10,2,10,7,6,7,1,8,
			3,9,4,3,4,2,3,2,6,3,6,8,3,8,9,4,9,5,2,4,11,6,2,10,8,6,7,9,8,1]:
			faces.append(v[k].normalized())
		for step in 2:
			var finer := PackedVector3Array()
			for i in range(0,faces.size(),3):
				var a := faces[i]
				var c := faces[i+1]
				var e := faces[i+2]
				var ac := (a+c).normalized()
				var ce := (c+e).normalized()
				var ea := (e+a).normalized()
				finer.append_array([a,ac,ea,c,ce,ac,e,ea,ce,ac,ce,ea])
			faces = finer
		# Godot draws clockwise faces.
		for i in range(0,faces.size(),3):
			var swap := faces[i+1]
			faces[i+1] = faces[i+2]
			faces[i+2] = swap
		_shapes.ball = faces
	return _shapes.ball


# A box with rounded edges, for cushions, bags and folded cloth.
func _soft(p: Vector3, size: Vector3, radius: float, color: String, b := Basis.IDENTITY) -> void:
	var inner := (size*.5-Vector3.ONE*radius).max(Vector3.ZERO)
	var steps := [-1.,-SOFT,SOFT,1.]
	var ink := Color(color)
	for axis in 3:
		for side: float in [-1.,1.]:
			var start := vertices.size()
			for u: float in steps:
				for w: float in steps:
					var cube := Vector3.ZERO
					cube[axis] = side
					cube[(axis+1)%3] = u
					cube[(axis+2)%3] = w
					var core := Vector3.ZERO
					# Middle rows sit on the flat part, outer rows wrap half the edge.
					for k in 3: core[k] = signf(cube[k])*inner[k]
					var out := Vector3.ZERO
					out[axis] = side
					for k in [(axis+1)%3,(axis+2)%3]:
						if absf(cube[k])>.9: out[k] = signf(cube[k])
					out = out.normalized()
					vertices.append(p+b*(core+out*radius))
					normals.append(b*out)
					colors.append(ink)
			for i in 3:
				for j in 3:
					var a := start+i*4+j
					var quad := [a,a+5,a+4,a,a+1,a+5] if side>0. else [a,a+4,a+5,a,a+5,a+1]
					for k: int in quad: indices.append(k)


# A cord drawn tight around a rounded parcel, in the plane facing `axis`.
func _cord(p: Vector3, wide: float, tall: float, round: float, axis: Vector3, color: String, thick := .011) -> void:
	var across := Y.cross(axis)
	var path: Array[Vector3] = []
	for i in 16:
		var a := TAU*(i+.5)/16.
		var c := Vector2(signf(cos(a))*(wide*.5-round),signf(sin(a))*(tall*.5-round))+Vector2(cos(a),sin(a))*round
		path.append(p+across*c.x+Y*c.y)
	for i in 16:
		var from := path[i]
		var to := path[(i+1)%16]
		_part("box",(from+to)*.5,Vector3(thick,from.distance_to(to)+thick*.5,thick),color,Basis(Quaternion(Y,(to-from).normalized())))


func _can(x: float,y: float,z: float,dia: float,length: float,color: String,axis := Y) -> void:
	_part("can",Vector3(x,y,z),Vector3(dia,length,dia),color,Basis(Quaternion(Y,axis)))


# `far` holds replacement triangles used once `far_edge` covers under a pixel.
func _bake(far := PackedInt32Array(), far_edge := 0.) -> ArrayMesh:
	var arrays := []
	arrays.resize(Mesh.ARRAY_MAX)
	arrays[Mesh.ARRAY_VERTEX] = vertices
	arrays[Mesh.ARRAY_NORMAL] = normals
	arrays[Mesh.ARRAY_COLOR] = colors
	arrays[Mesh.ARRAY_INDEX] = indices
	var result := ArrayMesh.new()
	result.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES,arrays,[],{far_edge:far} if far else {})
	return result

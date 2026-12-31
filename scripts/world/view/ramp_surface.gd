extends RefCounted
## The road and the collision mesh share the exact same cross sections.
## No overlapping box colliders at the joints between curved spans.
const Ramp := preload("res://scripts/world/ring/core_ramp.gd")
const UP := Vector3.UP
const W := Ramp.HALF
const PAVING := Color("474e51")
const STONE := Color("768588")
const SILL := Color("a85b34")
const PAINT := Color("e8ac53")
var positions := PackedVector3Array()
var normals := PackedVector3Array()
var colors := PackedColorArray()
var indices := PackedInt32Array()
var faces := PackedVector3Array()
var near: bool


func _init(ramp: Ramp, stops: Array[Vector3i], collision: bool) -> void:
	near = collision
	var openings := {0:true}
	for key in stops: openings[ramp.stations[key]] = true
	var runs := ramp.runs(stops)
	for n in runs.size():
		var run := runs[n]
		for i in range(1,run.size()):
			var a := run[i-1]
			var b := run[i]
			var side := UP.cross(b-a).normalized()
			var x := ramp.radial(a) if n==0 else side
			var z := ramp.radial(b) if n==0 else side
			# The straight approach changes direction at a mitred joint.
			if n>1 and i<=2:
				var next := UP.cross(run[2]-run[1]).normalized()
				var prev := UP.cross(run[1]-run[0]).normalized()
				var miter := (next+prev)/(1.+next.dot(prev))
				if i==1: z = miter
				else: x = miter
			var open := n==0 and (openings.has(i-2) or openings.has(i-1))
			var left := a-x*W
			var right := a+x*W
			var far_l := b-z*W
			var far_r := b+z*W
			# Outside the core the roads of the deck and the ground pave the way.
			var bare := (n>1 and i==2) or (n==1 and i==1)
			if not bare: _quad(left,right,far_r,far_l,PAVING,true)
			_quad(left-UP*2.4,far_l-UP*2.4,far_r-UP*2.4,right-UP*2.4,STONE)
			# Omit guard walls along the existing deck centre and across
			# the mouths of the branches. Never block the ground road.
			var rail := n==0 or (n>1 and i<=2)
			if n>1 and i==1:
				# Keep the through lane open across the full T intersection.
				var clear := 9./a.distance_to(b)
				left = left.lerp(far_l,clear)
				right = right.lerp(far_r,clear)
				var axis := ramp.radial(a)
				var turn := TAU/Ramp.STEPS
				var outer := a-axis*Ramp.RADIUS
				var prev := outer+axis.rotated(UP,-turn)*(Ramp.RADIUS+W)
				var next := outer+axis.rotated(UP,turn)*(Ramp.RADIUS+W)
				_edge(prev,left,-axis,x,true,1)
				_edge(right,next,-x,-axis,true,1)
			# The maintenance bridge meets the flat segment after a junction.
			# Keep the inner rail on either side of the pedestrian opening.
			if n==0 and openings.has(i-2):
				var gap := left.lerp(far_l,.60)
				_edge(left,gap,x,x.lerp(z,.60),true,i)
				_edge(gap,far_l,x.lerp(z,.60),z,false,i)
			else:
				_edge(left,far_l,x,z,rail,i)
			_edge(right,far_r,-x,-z,rail and not open,i)
			if near and not open and not bare:
				var lift := UP*.034
				_quad(a-x*.115+lift,a+x*.115+lift,b+z*.115+lift,b-z*.115+lift,PAINT)
		if n==0:
			for index in [0,run.size()-1]:
				var p := run[index]
				var d := ramp.radial(p)*W
				_quad(p-d,p+d,p+d+UP*1.4,p-d+UP*1.4,SILL,true)


func _edge(a: Vector3,b: Vector3,x: Vector3,z: Vector3,guard: bool,i: int) -> void:
	var h := 1.35 if guard else 0.
	_quad(a-UP*2.4,b-UP*2.4,b+UP*h,a+UP*h,STONE,guard)
	if not guard: return
	var l := a+x*.46
	var r := b+z*.46
	_quad(l,l+UP*h,r+UP*h,r,STONE,true)
	_quad(a+UP*h,b+UP*h,r+UP*h,l+UP*h,PAINT if i%4==0 else SILL)
	if not near: return
	_quad(a+UP*.4-x*.015,b+UP*.4-z*.015,b+UP*1.-z*.015,a+UP*1.-x*.015,SILL)
	_quad(a+x*.85+UP*.03,a+x*1.05+UP*.03,b+z*1.05+UP*.03,b+z*.85+UP*.03,Color("cdc6ab"))


func _quad(a: Vector3,b: Vector3,c: Vector3,d: Vector3,ink: Color,solid := false) -> void:
	var start := positions.size()
	var normal := (c-a).cross(b-a).normalized()
	if normal.y<0. and ink!=STONE:
		var swap := b
		b = d
		d = swap
		normal = -normal
	positions.append_array(PackedVector3Array([a,b,c,d]))
	for i in 4:
		normals.append(normal)
		colors.append(ink)
	indices.append_array(PackedInt32Array([start,start+1,start+2,start,start+2,start+3]))
	if solid and near: faces.append_array(PackedVector3Array([a,b,c,a,c,d]))


func install(parent, solid: StaticBody3D) -> void:
	var arrays := []
	arrays.resize(Mesh.ARRAY_MAX)
	arrays[Mesh.ARRAY_VERTEX] = positions
	arrays[Mesh.ARRAY_NORMAL] = normals
	arrays[Mesh.ARRAY_COLOR] = colors
	arrays[Mesh.ARRAY_INDEX] = indices
	var road := MeshInstance3D.new()
	var mesh := ArrayMesh.new()
	mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES,arrays)
	road.mesh = mesh
	road.material_override = parent.coat(preload("res://shaders/viewer/ramp_surface.gdshader"))
	parent.add_child(road)
	if not near: return
	var shape := ConcavePolygonShape3D.new()
	shape.backface_collision = true
	shape.set_faces(faces)
	var collider := CollisionShape3D.new()
	collider.name = "Spiral"
	collider.shape = shape
	solid.add_child(collider)

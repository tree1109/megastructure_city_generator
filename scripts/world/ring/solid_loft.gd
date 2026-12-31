extends RefCounted
## Closed solids lofted through rings with equal point counts. Both ends are
## always capped, so no caller can leave an open shell behind.
var vertices := PackedVector3Array()
var normals := PackedVector3Array()
var uv := PackedVector2Array()
var indices := PackedInt32Array()
var raw := PackedByteArray() # Fracture faces, one flag per vertex.
# The skyline shades by screen derivatives. Its solids share vertices between
# faces and carry no normals or UV, a quarter of the size.
var lean := false
var base := 0 # First vertex number in the surface receiving a lean solid.


# Rings run counter-clockwise from +X towards +Z and climb along Y. `broken`
# holds one flag per ring, or stays empty for sound concrete.
func loft(rings: Array[PackedVector3Array],at: Transform3D,broken := PackedByteArray()) -> void:
	var n := rings[0].size()
	if lean:
		_lean(rings,at,broken)
		return
	for k in rings.size()-1:
		var a := rings[k]
		var b := rings[k+1]
		var mark := 0
		if not broken.is_empty() and broken[k] and broken[k+1]: mark = 1
		var face := PackedVector3Array()
		for i in n:
			var j := (i+1)%n
			var along := a[j]-a[i]+b[j]-b[i]
			var climb := b[i]-a[i]+b[j]-a[j]
			face.append(climb.cross(along).normalized())
		var u := 0.
		for i in n:
			var j := (i+1)%n
			var before := face[i-1]
			var after := face[j]
			var start := vertices.size()
			var na := (face[i]+before).normalized() if face[i].dot(before)>.88 else face[i]
			var nb := (face[i]+after).normalized() if face[i].dot(after)>.88 else face[i]
			var du := a[i].distance_to(a[j])
			_vertex(at,a[i],na,Vector2(10.+u,a[i].y),mark)
			_vertex(at,a[j],nb,Vector2(10.+u+du,a[j].y),mark)
			_vertex(at,b[j],nb,Vector2(10.+u+du,b[j].y),mark)
			_vertex(at,b[i],na,Vector2(10.+u,b[i].y),mark)
			indices.append_array(PackedInt32Array([start,start+1,start+2,start,start+2,start+3]))
			u += du
	for end in 2:
		var ring := rings[-1 if end else 0]
		var mark := 0 if broken.is_empty() else int(broken[-1 if end else 0])
		var start := vertices.size()
		var flat := PackedVector2Array()
		for p in ring:
			flat.append(Vector2(p.x,p.z))
			_vertex(at,p,Vector3.UP if end else Vector3.DOWN,Vector2(10.+p.x,p.z),mark)
		var cap := Geometry2D.triangulate_polygon(flat)
		if cap.is_empty():
			for i in range(1,n-1): cap.append_array(PackedInt32Array([0,i,i+1]))
		for i in range(0,cap.size(),3):
			if end: indices.append_array(PackedInt32Array([start+cap[i],start+cap[i+1],start+cap[i+2]]))
			else: indices.append_array(PackedInt32Array([start+cap[i+2],start+cap[i+1],start+cap[i]]))


func _lean(rings: Array[PackedVector3Array],at: Transform3D,broken: PackedByteArray) -> void:
	var n := rings[0].size()
	var start := vertices.size()
	var w := indices.size()
	indices.resize(w+(rings.size()-1)*n*6)
	for k in rings.size():
		vertices.append_array(at*rings[k])
		if k==0: continue
		var a := base+start+k*n-n
		var before := a+n-1
		for p in range(a,a+n):
			indices[w] = before
			indices[w+1] = p
			indices[w+2] = p+n
			indices[w+3] = before
			indices[w+4] = p+n
			indices[w+5] = before+n
			before = p
			w += 6
	raw.resize(vertices.size())
	if not broken.is_empty():
		for k in rings.size():
			if not broken[k]: continue
			for i in n: raw[start+k*n+i] = 1
	for end in 2:
		var first := base+start+((rings.size()-1)*n if end else 0)
		var flat := PackedVector2Array()
		for p in rings[-1 if end else 0]: flat.append(Vector2(p.x,p.z))
		var cap := Geometry2D.triangulate_polygon(flat)
		if cap.is_empty():
			for i in range(1,n-1): cap.append_array(PackedInt32Array([0,i,i+1]))
		if not end: cap.reverse()
		for i in cap: indices.append(first+i)


func _vertex(at: Transform3D,p: Vector3,n: Vector3,where: Vector2,mark: int) -> void:
	vertices.append(at*p)
	normals.append((at.basis*n).normalized())
	uv.append(where)
	raw.append(mark)


static func flat_ring(points: PackedVector2Array,y: float) -> PackedVector3Array:
	var ring := PackedVector3Array()
	for p in points: ring.append(Vector3(p.x,y,p.y))
	return ring


# Stable noise from 0 to 1.
static func grain(salt: int,i: int) -> float:
	return (hash(Vector2i(salt,i)) & 65535)/65535.


static func rod(a: Vector3,b: Vector3,width: float,height := 0.) -> Transform3D:
	var d := b-a
	var up := Vector3.RIGHT if absf(d.normalized().y)>.99 else Vector3.UP
	return Transform3D(Basis.looking_at(d,up)*Basis.from_scale(Vector3(width,height if height else width,d.length())),(a+b)*.5)

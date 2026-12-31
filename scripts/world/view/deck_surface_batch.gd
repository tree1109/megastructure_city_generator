extends RefCounted
## One flat-shaded surface for all elevations in a patch or preview layer.
const Terrace := preload("res://scripts/world/ring/terrace.gd")
const Section := preload("res://scripts/world/ring/deck_section.gd")
const Soffit := preload("res://scripts/world/ring/deck_soffit.gd")
const TornFrame := preload("res://scripts/world/ring/torn_frame.gd")
var vertices := PackedVector3Array()
var normals := PackedVector3Array()
var colors := PackedColorArray()
var uv := PackedVector2Array()
var exposure := PackedVector2Array()


func append(form: Terrace, tint: Color, weather := Color.TRANSPARENT, cuts: Array[Rect2] = [], dropped: Dictionary[int,bool] = {}, rings: Array[PackedVector2Array] = []) -> void:
	for i in range(0,form.indices.size(),3):
		if dropped.has(i): continue
		var a := form.vertices[form.indices[i]]
		var b := form.vertices[form.indices[i+1]]
		var c := form.vertices[form.indices[i+2]]
		var normal := (c-a).cross(b-a).normalized()
		if (cuts or rings) and normal.y>.99 and _cut(a,b,c,cuts,tint,weather,rings): continue
		var last := maxi(form.indices[i],maxi(form.indices[i+1],form.indices[i+2]))
		var ink := tint.darkened(.32) if last>=form.cap_vertices else tint
		for p: Vector3 in [a,b,c]:
			vertices.append(p)
			normals.append(normal)
			colors.append(ink)
			# Only continuous box sides receive the precast edge profile.
			var side := last<form.cap_vertices and absf(normal.y)<.01
			uv.append(Vector2(1.,form.outline[0].y-p.y) if side else Vector2(.5,.5))
			# UV2.x > 1 distinguishes flat slabs from instanced box surfaces.
			exposure.append(Vector2(2.+weather.g,weather.b))
	for hole in form.openings:
		for sheet in hole.sheets:
			append_plate(sheet.shape,AABB(Vector3(0,sheet.top-sheet.depth,0),Vector3(0,sheet.depth,0)),tint,weather)


# The upper skin around the openings for stairs. Each opening takes one corner
# after the other off a triangle, so that all pieces are convex.
func _cut(a: Vector3,b: Vector3,c: Vector3,cuts: Array[Rect2],tint: Color,weather: Color,rings: Array[PackedVector2Array]) -> bool:
	var whole: Array[PackedVector2Array] = [PackedVector2Array([Vector2(a.x,a.z),Vector2(b.x,b.z),Vector2(c.x,c.z)])]
	var touched := false
	for r in cuts:
		var next: Array[PackedVector2Array] = []
		for shape in whole:
			var box := Rect2(shape[0],Vector2.ZERO)
			for p in shape: box = box.expand(p)
			if not box.intersects(r):
				next.append(shape)
				continue
			touched = true
			var rest := shape
			for edge: Array in [[0,-1.,r.position.x],[0,1.,r.end.x],[1,-1.,r.position.y],[1,1.,r.end.y]]:
				var outside := _half(rest,edge[0],edge[1],edge[2])
				if outside.size()>2: next.append(outside)
				rest = _half(rest,edge[0],-edge[1],edge[2])
				if rest.size()<3: break
		whole = next
	for ring in rings:
		var next: Array[PackedVector2Array] = []
		for shape in whole:
			var pieces := Terrace.Pit.around(shape,ring)
			touched = touched or pieces.size()!=1 or pieces[0]!=shape
			next.append_array(pieces)
		whole = next
	if not touched: return false
	var first := vertices.size()
	for shape in whole:
		for i in range(1,shape.size()-1): _triangle(Vector3(shape[0].x,a.y,shape[0].y),Vector3(shape[i].x,a.y,shape[i].y),Vector3(shape[i+1].x,a.y,shape[i+1].y),tint)
	for i in range(first,vertices.size()): exposure[i] = Vector2(2.+weather.g,weather.b)
	return true


# The part of a convex shape on one side of a line along an axis.
static func _half(shape: PackedVector2Array,axis: int,way: float,limit: float) -> PackedVector2Array:
	var kept := PackedVector2Array()
	for i in shape.size():
		var p := shape[i-1]
		var q := shape[i]
		var from := (p[axis]-limit)*way
		var to := (q[axis]-limit)*way
		if (from>0.)!=(to>0.): kept.append(p.lerp(q,from/(from-to)))
		if to>0.: kept.append(q)
	return kept


# Clears tunnels out of every face since `first`. They have walls of their own,
# which end in the middle of the thickness that is left here.
func bore(first: int,runs: PackedVector3Array,half: float,low: float,high: float) -> void:
	for r in range(0,runs.size(),2):
		var a := runs[r]
		var b := runs[r+1]
		var d := (b-a).normalized()
		var side := Vector3(-d.z,0.,d.x).normalized()
		var up := side.cross(d)
		var planes: Array[Plane] = [Plane(side,side.dot(a)+half),Plane(-side,-side.dot(a)+half),Plane(up,up.dot(a)+high),Plane(-up,-up.dot(a)-low),Plane(d,d.dot(b)),Plane(-d,-d.dot(a))]
		var near := AABB(a,Vector3.ZERO).expand(b).grow(half+high)
		var hit := PackedInt32Array()
		for i in range(first,vertices.size(),3):
			if not near.intersects(AABB(vertices[i],Vector3.ZERO).expand(vertices[i+1]).expand(vertices[i+2])): continue
			if planes.any(func(p: Plane) -> bool: return p.distance_to(vertices[i])>=0. and p.distance_to(vertices[i+1])>=0. and p.distance_to(vertices[i+2])>=0.): continue
			hit.append(i)
		for i in hit:
			# Weights of the corners, so that everything else can follow.
			var rest: Array[Vector3] = [Vector3(1,0,0),Vector3(0,1,0),Vector3(0,0,1)]
			var kept: Array[Array] = []
			for p in planes:
				var away := Vector3(p.distance_to(vertices[i]),p.distance_to(vertices[i+1]),p.distance_to(vertices[i+2]))
				var outside := _side(rest,away)
				if outside.size()>2: kept.append(outside)
				rest = _side(rest,-away)
				if rest.size()<3: break
			if rest.size()<3: continue
			var at := [vertices[i],vertices[i+1],vertices[i+2]]
			var edge := [uv[i],uv[i+1],uv[i+2]]
			var used := 0
			for shape in kept: for n in range(1,shape.size()-1):
				for w: Vector3 in [shape[0],shape[n],shape[n+1]]:
					var p: Vector3 = at[0]*w.x+at[1]*w.y+at[2]*w.z
					var q: Vector2 = edge[0]*w.x+edge[1]*w.y+edge[2]*w.z
					if used<3:
						vertices[i+used] = p
						uv[i+used] = q
					else:
						vertices.append(p)
						normals.append(normals[i])
						colors.append(colors[i])
						uv.append(q)
						exposure.append(exposure[i])
					used += 1
			# Nothing left of it.
			if used==0: for n in 3: vertices[i+n] = at[0]


# The part of a convex shape where the distance, given for three corners, is
# above zero.
static func _side(shape: Array[Vector3],away: Vector3) -> Array[Vector3]:
	var kept: Array[Vector3] = []
	for i in shape.size():
		var p := shape[i-1]
		var q := shape[i]
		var from := p.dot(away)
		var to := q.dot(away)
		if (from>0.)!=(to>0.): kept.append(p.lerp(q,from/(from-to)))
		if to>0.: kept.append(q)
	return kept


# Slabs and walls of an open deck. Its outer strips keep the precast profile.
func append_section(section: Section, tint: Color, weather: Color) -> void:
	var top := section.level()
	for i in range(0,section.faces.size(),3):
		var first := vertices.size()
		var ink := section.inks[i]
		var outer := ink==Color(Section.CONCRETE)
		if outer: ink = tint
		ink.a = weather.a
		_triangle(section.faces[i],section.faces[i+1],section.faces[i+2],ink)
		for j in 3:
			exposure[first+j] = Vector2(2.+weather.g,weather.b)
			if outer: uv[first+j] = Vector2(1.,top-section.faces[i+j].y)


# Distant decks stay solid and only show the shade of their open storeys.
func append_bands(rows: Array[Array], weather: Color) -> void:
	for row in rows:
		var first := vertices.size()
		var a := Vector3(row[0].x,row[2],row[0].y)
		var b := Vector3(row[1].x,row[2],row[1].y)
		var down: Vector3 = Vector3.UP*(row[2]-row[3])
		_triangle(a,b-down,b,Color(Section.SHADE,weather.a))
		_triangle(a,a-down,b-down,Color(Section.SHADE,weather.a))
		for i in range(first,vertices.size()): exposure[i] = Vector2(2.+weather.g,weather.b)


# And the loose sheets of the underside, with the shade behind them.
func append_patches(patches: Array[Soffit.Patch], key: Vector3i, weather: Color) -> void:
	for patch in patches:
		for entry in Soffit.coarse(patch,key):
			var first := vertices.size()
			var q: PackedVector3Array = entry[0]
			var ink := Color(entry[1],weather.a)
			_triangle(q[0],q[1],q[2],ink)
			_triangle(q[0],q[2],q[3],ink)
			for i in range(first,vertices.size()): exposure[i] = Vector2(2.+weather.g,weather.b)


# Strips for the frames that reach out of a break, seen from both sides.
func append_frames(frames: Array[TornFrame.Frame], weather: Color) -> void:
	var ink := Color(Color(TornFrame.AFAR),weather.a)
	for frame in frames:
		for q in TornFrame.coarse(frame):
			var first := vertices.size()
			_triangle(q[0],q[1],q[2],ink)
			_triangle(q[0],q[2],q[3],ink)
			_triangle(q[0],q[2],q[1],ink)
			_triangle(q[0],q[3],q[2],ink)
			for i in range(first,vertices.size()): exposure[i] = Vector2(2.+weather.g,weather.b)
		for q in TornFrame.shell(frame):
			_triangle(q[0],q[1],q[2],Color(Color(TornFrame.STONE),weather.a))
			_triangle(q[0],q[2],q[3],Color(Color(TornFrame.STONE),weather.a))


# Plain extrusion of a surveyed plate for schematic views without history.
func append_plate(shape: PackedVector2Array, box: AABB, tint: Color, weather := Color.TRANSPARENT) -> void:
	var first := vertices.size()
	var low := Vector3(box.position.x,box.position.y,box.position.z)
	var rise := Vector3.UP*box.size.y
	var cap := Geometry2D.triangulate_polygon(shape)
	for i in range(0,cap.size(),3):
		var t: Array[Vector3] = []
		for j in 3: t.append(low+Vector3(shape[cap[i+j]].x,0,shape[cap[i+j]].y))
		_triangle(t[0]+rise,t[1]+rise,t[2]+rise,tint)
		_triangle(t[2],t[1],t[0],tint)
	for i in shape.size():
		var a := low+Vector3(shape[i-1].x,0,shape[i-1].y)
		var b := low+Vector3(shape[i].x,0,shape[i].y)
		_triangle(a+rise,b,b+rise,tint)
		_triangle(a+rise,a,b,tint)
	for i in range(first,vertices.size()): exposure[i] = Vector2(2.+weather.g,weather.b)


func _triangle(a: Vector3,b: Vector3,c: Vector3,tint: Color) -> void:
	var normal := (c-a).cross(b-a).normalized()
	for p: Vector3 in [a,b,c]:
		vertices.append(p)
		normals.append(normal)
		colors.append(tint)
		uv.append(Vector2(.5,.5))
		exposure.append(Vector2(2.,0.))


func build() -> ArrayMesh:
	if vertices.is_empty(): return null
	var arrays := []
	arrays.resize(Mesh.ARRAY_MAX)
	arrays[Mesh.ARRAY_VERTEX] = vertices
	arrays[Mesh.ARRAY_NORMAL] = normals
	arrays[Mesh.ARRAY_COLOR] = colors
	arrays[Mesh.ARRAY_TEX_UV] = uv
	arrays[Mesh.ARRAY_TEX_UV2] = exposure
	var mesh := ArrayMesh.new()
	mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES,arrays)
	return mesh

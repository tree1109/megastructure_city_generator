extends RefCounted
## Draws the bare skeleton of the decks from a few shared pieces: two panels of
## truss at a time, ends whose chords parted at different joints, and blocks of
## the concrete that they were cast into.
const Plan := preload("res://scripts/world/ring/torn_frame.gd")
const UP := Vector3.UP
const ENDS := 2 # Kinds of broken ends.
# Thickness of the chords, webs and struts of each form.
const SIZES := [Vector3(2.2,1.5,.85),Vector3(1.7,1.05,.6),Vector3(2.4,1.2,.8),Vector3(1.1,.58,.35)]
const WEB := .86 # Of the half width of a beam, between its flanges.
enum Cast { BLOCK, CHIP, END } # Shapes of the concrete.
static var _cut: Dictionary[int,ArrayMesh] = {}
static var _made: Dictionary[int,ArrayMesh] = {}
static var _lock := Mutex.new() # Bays are built on several threads.


static func hang(target,frames: Array[Plan.Frame]) -> void:
	if frames.is_empty(): return
	_cast(target,frames)
	var near: bool = target.detail==target.Detail.NEAR
	var rows: Dictionary[int,Array] = {}
	for frame in frames:
		var n := frame.count()
		var step := frame.length/n
		var turn := Basis.looking_at(frame.out,UP)
		var coats := frame.coats()
		for i in n:
			# Nothing shows of a piece that is all inside.
			if coats.any(func(run): return run.x<=i*step+.1 and run.y>=(i+1)*step-.1): continue
			var kind := 1+posmod(frame.salt,ENDS) if frame.ragged and i==n-1 else 0
			rows.get_or_add(frame.form*(ENDS+1)+kind,[]).append([Transform3D(turn*Basis.from_scale(Vector3(frame.wide,frame.high,step)),frame.at(i*step)),frame])
		if not near: continue
		# One can walk out on the upper chords.
		var long := frame.length-(step*.5 if frame.ragged else 0.)
		var parts := maxi(1,ceili(long/34.))
		for i in parts:
			for side: float in [-1.,1.]:
				target._collider(frame.at(long*(i+.5)/parts,side*frame.wide,frame.high),Vector3(frame.chord(),frame.chord(),long/parts),turn)
	for kind in rows: _batch(target,_piece(kind,near),rows[kind],target.Finish.STEEL)


static func _batch(target,mesh: Mesh,row: Array,finish: int) -> void:
	var batch := MultiMesh.new()
	batch.transform_format = MultiMesh.TRANSFORM_3D
	batch.use_colors = true
	batch.use_custom_data = true
	batch.mesh = mesh
	batch.instance_count = row.size()
	for i in row.size():
		batch.set_instance_transform(i,row[i][0])
		batch.set_instance_color(i,Color.WHITE)
		var w: Color = row[i][1].wear
		batch.set_instance_custom_data(i,Color(finish,w.g,w.b,w.a))
	var node := MultiMeshInstance3D.new()
	node.multimesh = batch
	node.material_override = target.surfaces_material
	if target.detail!=target.Detail.NEAR: node.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	target.add_child(node)


# The concrete round the trusses, in blocks between the joists. Some lost a
# corner, and where it ends the steel comes out of a rough face.
static func _cast(target,frames: Array[Plan.Frame]) -> void:
	var rows: Dictionary[Cast,Array] = {}
	for frame in frames:
		var turn := Basis.looking_at(frame.out,UP)
		var half := frame.block()
		var over := Vector3(half.x,half.y,1.)
		for run in frame.coats():
			var a := run.x
			var b := run.y
			if target.detail==target.Detail.NEAR: target._collider(frame.at((a+b)*.5),Vector3(half.x*2.,half.y*2.,b-a),turn)
			if frame.form!=Plan.Form.HUB:
				# Loose ends are not those at a joint or in the wall of a core.
				if a>1.: rows.get_or_add(Cast.END,[]).append([Transform3D(turn*Basis(UP,PI)*Basis.from_scale(over),frame.at(a)),frame])
				if b<frame.length-1. or frame.ragged: rows.get_or_add(Cast.END,[]).append([Transform3D(turn*Basis.from_scale(over),frame.at(b)),frame])
			var n := maxi(1,roundi((b-a)/Plan.CELL)) if frame.form!=Plan.Form.HUB else 1
			var step := (b-a)/n
			for i in n:
				var salt := hash(Vector2i(frame.salt,i))
				# Turned about, the notch is at another corner.
				var back := salt>>9&1
				var flip := Basis(UP,PI*back)*Basis(Vector3.BACK,PI*(salt>>8&1))
				rows.get_or_add(Cast.CHIP if n>1 and posmod(salt,100)<30 else Cast.BLOCK,[]).append([Transform3D(turn*flip*Basis.from_scale(Vector3(half.x,half.y,step)),frame.at(a+(i+back)*step)),frame])
	for kind in rows: _batch(target,_stone(kind),rows[kind],target.Finish.STONE)


static func _stone(kind: Cast) -> ArrayMesh:
	_lock.lock()
	if not _cut.has(kind): _cut[kind] = _shape(kind)
	var mesh := _cut[kind]
	_lock.unlock()
	return mesh


# Half sizes and length are one, except that an end is as long as it looks.
static func _shape(kind: Cast) -> ArrayMesh:
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	var ink := Color(Plan.STONE)
	if kind==Cast.END:
		# The section, broken off at a different length everywhere. The outer
		# points lie on the faces of the beam.
		var rng := RandomNumberGenerator.new()
		rng.seed = 11
		var n := 7
		var tip: Array[PackedVector3Array] = []
		for j in n+1:
			var row := PackedVector3Array()
			for i in n+1:
				var x := -1.+2.*i/n
				var y := -1.+2.*j/n
				if i%n: x += rng.randf_range(-.09,.09)
				if j%n: y += rng.randf_range(-.09,.09)
				var far := rng.randf_range(.6,4.4)+(1.2 if y<0. else 0.)
				if not i%n and not j%n: far = rng.randf_range(.3,1.5)
				row.append(Vector3(x,y,-far))
			tip.append(row)
		for j in n: for i in n:
			var a := tip[j][i]
			var b := tip[j][i+1]
			var c := tip[j+1][i+1]
			var d := tip[j+1][i]
			var tone := ink.darkened(rng.randf_range(0.,.2))
			for t: Array in [[a,b,c],[a,c,d]] if (i+j)%2 else [[a,b,d],[b,c,d]]: _corner(st,t[0],t[1],t[2],Vector3.FORWARD,tone,.62)
		var flat := Vector3(1.,1.,0.)
		for i in n:
			for j: int in [0,n]: _face(st,[tip[j][i]*flat,tip[j][i+1]*flat,tip[j][i+1],tip[j][i]],UP*(1. if j else -1.),ink)
			for j: int in [0,n]: _face(st,[tip[i][j]*flat,tip[i+1][j]*flat,tip[i+1][j],tip[i][j]],Vector3.RIGHT*(1. if j else -1.),ink)
		# Bars between the steel and the faces.
		for i in 22:
			var turn := i*TAU/22.+rng.randf_range(-.1,.1)
			var p := Vector3(clampf(cos(turn)*1.3,-.92,.92),clampf(sin(turn)*1.3,-.92,.92),-1.)
			var q := p+Vector3(rng.randf_range(-.07,.07),rng.randf_range(-.12,.03),-rng.randf_range(4.,8.5))
			_rod(st,p,q,.03,Color(Plan.RUST))
		return st.commit()
	# A deep girder: flanges round the chords, a thinner web, and a rib at the
	# joist. Cross-sections from one end to the other, with a notch in one kind.
	var rings: Array[PackedVector3Array] = []
	var stops: Array[Vector2] = [Vector2.ZERO,Vector2(1.,0.)]
	if kind==Cast.CHIP: stops = [Vector2.ZERO,Vector2(.14,0.),Vector2(.2,.7),Vector2(.46,1.),Vector2(.72,.85),Vector2(.86,0.),Vector2(1.,0.)]
	for cut in stops:
		var d := cut.y
		var ring := PackedVector3Array()
		for q: Vector2 in [Vector2(-1.,-1.),Vector2(1.,-1.),Vector2(1.,-.66),Vector2(WEB,-.54),Vector2(WEB,.54-.1*d),Vector2(1.-.2*d,.66-.12*d),Vector2(1.-.36*d,1.-.24*d),Vector2(1.-.62*d,1.),Vector2(-1.,1.),Vector2(-1.,.66),Vector2(-WEB,.54),Vector2(-WEB,-.54),Vector2(-1.,-.66)]: ring.append(Vector3(q.x,q.y,-cut.x))
		rings.append(ring)
	var count := rings[0].size()
	for k in rings.size()-1:
		var middle := Vector3(0.,0.,(rings[k][0].z+rings[k+1][0].z)*.5)
		for i in count:
			var a := rings[k][i]
			var b := rings[k][(i+1)%count]
			var c := rings[k+1][(i+1)%count]
			var d := rings[k+1][i]
			# The outline runs counterclockwise.
			var out := Vector3(b.y-a.y+c.y-d.y,a.x-b.x+d.x-c.x,0.)
			var rough := kind==Cast.CHIP and k in [1,2,3,4] and i in [4,5,6]
			_corner(st,a,b,c,out,ink.darkened(.24 if rough else 0.))
			_corner(st,a,c,d,out,ink.darkened(.3 if rough else 0.))
	for side: float in [-1.,1.]:
		var x := side*(1.+WEB)*.5
		var half := (1.-WEB)*.5
		for z: Vector2 in [Vector2(0.,-.045),Vector2(-.955,-1.)]:
			for end in 2: _face(st,[Vector3(x-half,-.67,z[end]),Vector3(x+half,-.67,z[end]),Vector3(x+half,.67,z[end]),Vector3(x-half,.67,z[end])],Vector3.FORWARD if end else Vector3.BACK,ink)
			_face(st,[Vector3(side*.985,-.67,z.x),Vector3(side*.985,-.67,z.y),Vector3(side*.985,.67,z.y),Vector3(side*.985,.67,z.x)],Vector3.RIGHT*side,ink)
	for k: int in [0,rings.size()-1]:
		var flat := PackedVector2Array()
		for q in rings[k]: flat.append(Vector2(q.x,q.y))
		var cap := Geometry2D.triangulate_polygon(flat)
		for i in range(0,cap.size(),3): _corner(st,rings[k][cap[i]],rings[k][cap[i+1]],rings[k][cap[i+2]],Vector3.FORWARD if k else Vector3.BACK,ink)
	return st.commit()


# One flat triangle, wound to be seen from the side that `out` points to. A soft
# one is lit partly as if it faced there.
static func _corner(st: SurfaceTool,a: Vector3,b: Vector3,c: Vector3,out: Vector3,ink: Color,soft := 0.) -> void:
	var normal := (c-a).cross(b-a)
	if normal.length_squared()<1e-9: return
	var points: Array[Vector3] = [a,b,c]
	if normal.dot(out)<0.:
		points.reverse()
		normal = -normal
	for p in points:
		st.set_normal(normal.normalized().lerp(out,soft).normalized())
		st.set_color(ink)
		st.set_uv2(Vector2.ZERO)
		st.add_vertex(p)


static func _piece(kind: int,near: bool) -> ArrayMesh:
	var id := kind*2+int(near)
	_lock.lock()
	if not _made.has(id):
		_made[id] = _make(kind/(ENDS+1) as Plan.Form,kind%(ENDS+1),near)
	var mesh := _made[id]
	_lock.unlock()
	return mesh


# In units of the half width, the half height and the length of a piece, but
# as thick as in a frame of the usual size.
static func _make(form: Plan.Form,end: int,near: bool) -> ArrayMesh:
	var half: Vector2 = [Plan.MAIN,Plan.SECOND,Plan.MAIN,Vector2(3.9,3.8)][form]
	var long: float = [Plan.PIECE,Plan.BAY,Plan.MAIN.x*2.,13.3][form]
	var size: Vector3 = SIZES[form]
	var panel := long*.5
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	var ink := Color(Plan.ALLOY)
	var collar := Color(Plan.COLLAR)
	# Chords break off just past a joint, at a quarter of the piece each.
	var over := size.x*.9
	var stops: Array[float] = [long,long,long,long]
	if end: for c in 4: stops[c] = long*[.75,.5,.25,.5,.75,1.,.25,.75][(end-1)*4+c]
	var at := func(s: float,side: float,up: float) -> Vector3: return Vector3(side*half.x,up*half.y,-s)
	var stop := func(side: float,up: float) -> float: return stops[int(side>0.)+(2 if up<0. else 0)]
	for up: float in [1.,-1.]:
		for side: float in [-1.,1.]:
			var last: float = stop.call(side,up)
			_rod(st,at.call(0.,side,up),at.call(last,side,up)+Vector3(0.,0.,-over if end else 0.),size.x,ink,end>0)
			if near and form!=Plan.Form.HUB:
				for i in 5: if i*panel*.5<=last and (i<4 or end): _rod(st,at.call(i*panel*.5,side,up)+Vector3(0.,0.,size.x*.7),at.call(i*panel*.5,side,up)-Vector3(0.,0.,size.x*.7),size.x*1.25,collar,true)
		# Lacing between the two sides.
		var reach := minf(stop.call(-1.,up),stop.call(1.,up))
		var steps := 1 if form==Plan.Form.HUB else 4
		for i in steps+1:
			var s := long*i/steps
			if s>reach: break
			if near or i%2==0: _rod(st,at.call(s,-1.,up),at.call(s,1.,up),size.y if i%2==0 else size.z,ink)
			if i<steps and s+long/steps<=reach:
				var way := 1. if i%2 else -1.
				_rod(st,at.call(s,-way,up),at.call(s+long/steps,way,up),size.z,ink)
				if near and form!=Plan.Form.LATTICE: _rod(st,at.call(s,way,up),at.call(s+long/steps,-way,up),size.z*.7,ink)
	for side: float in [-1.,1.]:
		var top: float = stop.call(side,1.)
		var low: float = stop.call(side,-1.)
		if form==Plan.Form.HUB:
			for s: float in [0.,long]: _rod(st,at.call(s,side,1.),at.call(s,side,-1.),size.x,ink)
			for up: float in [1.,-1.]: _rod(st,at.call(0.,side,up),at.call(long,side,0.),size.z,ink); _rod(st,at.call(0.,side,0.),at.call(long,side,up),size.z,ink)
			continue
		# The joints lie low at both ends of a piece and high in its middle. In a
		# main truss, whatever crosses the line at a low joint fits between.
		var middle: float = size.y*(1. if form==Plan.Form.MAIN else .8)
		if panel<=top:
			_rod(st,at.call(0.,side,-1.),at.call(panel,side,1.),middle,ink)
			if long<=low: _rod(st,at.call(panel,side,1.),at.call(long,side,-1.),middle,ink)
			# This one hangs from its upper joint.
			else: _rod(st,at.call(panel,side,1.),at.call(panel*1.45,side,.1),middle,ink,true)
		else: _rod(st,at.call(0.,side,-1.),at.call(panel*.6,side,.2),middle,ink,true)
		if form==Plan.Form.MAIN:
			for i in 2:
				var s := panel*(.5+i)
				if i and (panel>top or long>low): continue
				if s<=low: _rod(st,at.call(s,side,0.),at.call(s,side,-1.),size.z,ink)
				if near and s<=top: _rod(st,at.call(s,side,0.),at.call(s,side,1.),size.z,ink)
				if near and panel<=low: _rod(st,at.call(s,side,0.),at.call(panel,side,-1.),size.z*.8,ink)
			if panel<=low and panel<=top: _rod(st,at.call(panel,side,1.),at.call(panel,side,-1.),size.z,ink)
		else:
			for i in 2:
				if i*panel<=minf(top,low): _rod(st,at.call(i*panel,side,1.),at.call(i*panel,side,-1.),size.z,ink)
			# The second diagonal is too thin for the middle distance.
			if near and panel<=low: _rod(st,at.call(0.,side,1.),at.call(panel,side,-1.),size.z*.75,ink)
			if near and panel<=low and long<=top: _rod(st,at.call(panel,side,-1.),at.call(long,side,1.),size.z*.75,ink)
	var arrays := st.commit_to_arrays()
	var points: PackedVector3Array = arrays[Mesh.ARRAY_VERTEX]
	var normals: PackedVector3Array = arrays[Mesh.ARRAY_NORMAL]
	var scale := Vector3(half.x,half.y,long)
	for i in points.size():
		points[i] /= scale
		normals[i] = (normals[i]*scale).normalized()
	arrays[Mesh.ARRAY_VERTEX] = points
	arrays[Mesh.ARRAY_NORMAL] = normals
	var mesh := ArrayMesh.new()
	mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES,arrays)
	return mesh


# A square bar. Most ends are inside another one.
static func _rod(st: SurfaceTool,a: Vector3,b: Vector3,size: float,ink: Color,closed := false) -> void:
	var turn := Basis.looking_at(b-a,UP if absf((b-a).normalized().y)<.99 else Vector3.RIGHT)
	var x := turn.x*size*.5
	var y := turn.y*size*.5
	var ring: Array[Vector3] = [-x-y,x-y,x+y,-x+y]
	for i in 4:
		var p := ring[i]
		var q := ring[(i+1)%4]
		_face(st,[a+p,a+q,b+q,b+p],p+q,ink)
	if not closed: return
	_face(st,[a+ring[0],a+ring[1],a+ring[2],a+ring[3]],a-b,ink)
	_face(st,[b+ring[0],b+ring[1],b+ring[2],b+ring[3]],b-a,ink)


static func _face(st: SurfaceTool,p: Array[Vector3],out: Vector3,ink: Color) -> void:
	if (p[2]-p[0]).cross(p[1]-p[0]).dot(out)<0.: p.reverse()
	for i: int in [0,1,2,0,2,3]:
		st.set_normal(out.normalized())
		st.set_color(ink)
		st.set_uv2(Vector2.ZERO)
		st.add_vertex(p[i])
